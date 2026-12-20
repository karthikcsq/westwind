#!/bin/zsh -f
# Local-only Mullion build. Keep the vendor runtime and the user's games untouched.
set -eu
umask 077
here=${0:A:h}
base="$HOME/Library/Application Support/Westwind"
rt="$base/Runtime/MetalSharp-Wine-x86_64.app/Contents"
dx="$rt/lib/dxmt"
rev=aaa41972c174813945813c72a7f56af0abf2d8fb
[[ -x "$rt/MacOS/wine" ]] || { print -u2 'Run setup.sh first.'; exit 1; }
mkdir -p "$HOME/scratch/agents" "$base/Engines"
w=$(mktemp -d "$HOME/scratch/agents/task.XXXXXXXX")
trap 'rm -rf "$w"' EXIT
export TMPDIR="$w"
cd "$w"
python3 -m venv env
env/bin/python -m pip install --disable-pip-version-check meson==1.12.1 ninja==1.13.2
curl --fail --location --proto '=https' --retry 3 https://github.com/mstorsjo/llvm-mingw/releases/download/20261215/llvm-mingw-20261215-ucrt-macos-universal.tar.xz -o llvm.tar.xz
echo 'b4351e7d29b9b0a706802a29e9006b0c617e06608d8d781d521d463c783bf46c  llvm.tar.xz' | shasum -a 256 -c -
mkdir llvm
tar xf llvm.tar.xz --strip-components=1 -C llvm
git init -q mullion
git -C mullion fetch --depth=1 https://github.com/aaf2tbz/mullion.git "$rev"
git -C mullion checkout -q --detach "$rev"
git -C mullion submodule update --init --depth 1 include/native/directx
export PATH="$w/env/bin:$w/shims:$PATH"
mkdir -p "$w/shims"
for f in "$w"/llvm/bin/x86_64-w64-mingw32-*; do ln -sf "$f" "$w/shims/"; done
cd "$w/mullion"
python3 - "$dx/x86_64-windows/d3d12core.dll" <<'PY'
from pathlib import Path
from hashlib import sha256
import sys
data=Path(sys.argv[1]).read_bytes()
if sha256(data).hexdigest() != '345d86d79fa44ea9c7bd7fadb6e4cbfd0bdf298ea6ba2b43f643391e80cd800e':
    sys.exit('Unexpected d3d12core.dll. This recipe requires MetalSharp Wine 17.0.')
i=3641360
if data[i:i+4] != b"MTLB" or int.from_bytes(data[i+16:i+24],"little") != 376878:
    sys.exit('Unexpected Mullion shader library layout.')
Path('command.metallib').write_bytes(data[i:i+376878])
p=Path("src/mullion/meson.build")
s=p.read_text();p.write_text(s[:s.index("mullion_shaders =")]+"mullion_shaders_header = []\n"+s[s.index("mullion_lib ="):])
PY
xxd -n mullion_command -i command.metallib src/mullion/mullion_command.h
sed -i '' "/subdir('darwin')/d" src/airconv/meson.build
sed -i '' "/subdir('unix')/d" src/winemetal/meson.build
meson setup out --cross-file build-win64.txt --buildtype release --strip -Dwine_install_path="$rt" -Dwine_builtin_dll=false > "$w/configlog" 2>&1 || { tail -15 "$w/configlog"; exit 1; }
build_core() {
    ninja -C out -j8 src/d3d12/d3d12core.dll > "$w/ninjalog" 2>&1 || { tail -50 "$w/ninjalog"; return 1; }
    cp out/src/d3d12/d3d12core.dll "$w/$1.dll"
    "$rt/bin/winebuild" --builtin "$w/$1.dll"
}
build_core control
git apply "$here/descriptor-copy.patch"
build_core optimized
cd "$w"
x86_64-w64-mingw32-clang++ -std=c++17 -O2 -Wall -static "$here/bench.cpp" -o bench.exe -ld3d12 -ldxgi -ld3dcompiler
x86_64-w64-mingw32-clang++ -std=c++20 -O2 -static -Imullion/include -Imullion/src/util \
    mullion/tests/d3d12/d3d12_descriptor_ranges.cpp -o ranges.exe -ld3d12 -ld3dcompiler -ldxgi -ldxguid -lole32
mkdir bundle
cp "$dx/LICENSE" bench.exe bundle/
for version in control optimized; do
    cp -R "$dx" "bundle/$version"
    cp "$version.dll" "bundle/$version/x86_64-windows/d3d12core.dll"
    echo "Westwind $version, Mullion $rev" > "bundle/$version/VERSION"
done
export WINEPREFIX="$w/prefix" WINEMSYNC=1 WINEDEBUG=-all GRAPHICS_BACKEND=dxmt WINEDLLOVERRIDES='winemenubuilder.exe='
"$rt/MacOS/wine" wineboot -i
for version in control optimized; do
    export DXMT_RUNTIME_DIR="$w/bundle/$version"
    for compiler in dxbc dxil; do
        "$rt/MacOS/wine" ranges.exe "$compiler" > "ranges-$version-$compiler.log" 2>&1 || {
            tail "ranges-$version-$compiler.log"; exit 1
        }
        print "$version passed descriptor ranges ($compiler)"
    done
    "$rt/MacOS/wine" bench.exe > "$version.log" 2>&1 || { tail "$version.log"; exit 1; }
    grep '^PASS d3d12 hardware render' "$version.log"
done
"$rt/MacOS/wineserver" -w
dest="$base/Engines"
id="mullion-$(date -u +%Y%m%dT%H%M%SZ)-$$"
mv bundle "$dest/$id"
ln -s "$id" "$dest/.$id"
mv -fh "$dest/.$id" "$dest/current"
print "Installed $id. Select Mullion Lab in Westwind."
