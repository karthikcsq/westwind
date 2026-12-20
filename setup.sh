#!/bin/zsh -f
# Install only missing components. All downloads are pinned and verified before use.
set -eu
umask 077
cd "${0:A:h}"
[[ $(uname -m) == arm64 ]] && (( ${$(sw_vers -productVersion)%%.*} >= 27 )) || { print -u2 'Requires Apple silicon and macOS 27.'; exit 1; }
arch -x86_64 /usr/bin/true || { print -u2 'Install Rosetta with softwareupdate --install-rosetta'; exit 1; }
xcrun -f swiftc >/dev/null
mkdir -p "$HOME/scratch/agents"
work=$(mktemp -d "$HOME/scratch/agents/task.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work"
base="$HOME/Library/Application Support/Westwind"
export WINEPREFIX="$base/Prefix" WINEMSYNC=1 GRAPHICS_BACKEND=d3dmetal WINEDEBUG=-all WINEDLLOVERRIDES='winemenubuilder.exe='
runtime="$base/Runtime/MetalSharp-Wine-x86_64.app"
wine="$runtime/Contents/MacOS/wine"
bench="$base/Benchmarks"
mkdir -p "$base/Runtime" "$bench" "$base/Logs"
zmodload zsh/system
touch "$base/.setup.lock"
zsystem flock -t 0 -f lockfd "$base/.setup.lock" || { print -u2 'Another installer is running.'; exit 1; }
fetch() {
    print -r -- "Downloading ${2:t}"
    curl --fail --location --proto '=https' --retry 3 --progress-bar "$2" -o "$work/$1"
    (cd "$work"; print -r -- "$3  $1" | shasum -a 256 -c -)
}
if [[ ! -x "$wine" ]]; then
    fetch runtime.zip https://github.com/metalsharp/MetalSharp-Wine/releases/download/v17.0/MetalSharp-Wine-17.0-x86_64.zip 90d4d326346b6c9e8c1d094860b0e2b20d32c6ca48a918bf9761c71550833801
    ditto -xk "$work/runtime.zip" "$work/engine"
    [[ ! -e "$runtime" ]] || { print -u2 'Incomplete Wine installation. Move it aside first.'; exit 1; }
    mv "$work/engine/${runtime:t}" "$runtime"
fi
if [[ ! -f "$WINEPREFIX/system.reg" || ! -f "$WINEPREFIX/drive_c/windows/system32/cmd.exe" ]]; then
    "$wine" wineboot -i
    # Keep Windows installers and saves off the Mac desktop and personal folders.
    for name in Desktop Documents Music Pictures Videos Downloads; do
        dir="$WINEPREFIX/drive_c/users/$USER/$name"
        if [[ -L "$dir" && "$(readlink "$dir")" == "$HOME/"* ]]; then
            unlink "$dir"
            mkdir -m 700 "$dir"
        fi
    done
fi
if [[ ! -f "$WINEPREFIX/drive_c/Program Files (x86)/Steam/steam.exe" ]]; then
    # This copy in the pinned engine is identical to Valve's installer at testing time.
    installer="$runtime/Contents/share/metalsharp/steam/SteamSetup.exe"
    print -r -- "7d3654531c32d941b8cae81c4137fc542172bfa9635f169cb392f245a0a12bcb  $installer" | shasum -a 256 -c -
    "$wine" "$installer" /S
fi
if [[ ! -f "$bench/UE5Benchmark-Windows/Benchmark/Binaries/Win64/Benchmark-Win64-Shipping.exe" ]]; then
    fetch ue.zip https://ue5benchmark.musicgen.net/UE5Benchmark-Windows.zip 1a2c1ce090751ee67c463d089585677e304666cbf93f96aeffbe6150b28dc753
    unzip -q "$work/ue.zip" -d "$work"
    [[ ! -e "$bench/UE5Benchmark-Windows" ]] || { print -u2 'Incomplete UE5 installation. Move it aside first.'; exit 1; }
    mv "$work/UE5Benchmark-Windows" "$bench/"
fi
if [[ ! -f "$WINEPREFIX/drive_c/Program Files/GravityMark/bin/GravityMark.exe" ]]; then
    fetch GravityMark.msi https://tellusim.com/download/GravityMark_1.89.msi 38e32b475cf93eca2085334f7421fc738fb605c5b37f35e90e06d73a54169c8f
    "$wine" msiexec /i "Z:${work//\//\\}\\GravityMark.msi" /qn /norestart
fi
if [[ ! -f "$bench/probe.exe" || probe.cpp -nt "$bench/probe.exe" ]]; then
    fetch llvm.tar.xz https://github.com/mstorsjo/llvm-mingw/releases/download/20261215/llvm-mingw-20261215-ucrt-macos-universal.tar.xz b4351e7d29b9b0a706802a29e9006b0c617e06608d8d781d521d463c783bf46c
    /usr/bin/tar xf "$work/llvm.tar.xz" -C "$work"
    "$work"/llvm-mingw-*/bin/x86_64-w64-mingw32-clang++ -std=c++17 -O2 -Wall -static probe.cpp -o "$work/probe.exe" -ld3d12 -ldxgi -ld3dcompiler
    mv "$work/probe.exe" "$bench/"
fi
./westwind doctor
./westwind probe
./build.sh
