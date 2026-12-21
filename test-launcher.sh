#!/bin/zsh -f
# Exercise the installed command contract without touching Steam or the real prefix.
set -eu
cd "${0:A:h}"
mkdir -p "$HOME/scratch/agents"
work=$(mktemp -d "$HOME/scratch/agents/task.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work"
export HOME="$work/test home" CAPTURE="$work/args"
base="$HOME/Library/Application Support/Westwind"
bin="$base/Runtime/MetalSharp-Wine-x86_64.app/Contents/MacOS"
steam="$base/Prefix/drive_c/Program Files (x86)/Steam"
ue="$base/Benchmarks/UE5Benchmark-Windows"
mkdir -p "$bin" "$steam" "$ue" "$HOME/My App" "$base/Prefix/drive_c/Program Files/GravityMark/bin"
touch "$base/Prefix/system.reg" "$steam/steam.exe" "$HOME/My App/Play.EXE"
# The profile must only write the tested override for this game.
game="$steam/steamapps/common/Horizon Forbidden West Complete Edition"
runtime="$bin/../share/metalsharp/runtime/d3dmetal-gptk3"
profile="$game/.metalsharp/launch.env"
reject_profile() { if zsh ./horizon.sh "$@" > "$work/output" 2>&1; then exit 1; fi }
reject_profile
mkdir -p "$game"
touch "$game/HorizonForbiddenWest.exe"
reject_profile
mkdir -p "$runtime/external/D3DMetal.framework/Versions/A" "$runtime/wine/x86_64-windows"
touch "$runtime/external/D3DMetal.framework/Versions/A/D3DMetal" "$runtime/wine/x86_64-windows/d3d12.dll"
reject_profile --unknown
zsh ./horizon.sh
zsh ./horizon.sh
diff -u <(print -r -- "D3DMETAL_RUNTIME_DIR=${runtime:A}") "$profile"
print 'CUSTOM=1' >> "$profile"
reject_profile
reject_profile --remove
grep -q '^CUSTOM=1$' "$profile"
rm "$profile"
ln -s "$work/link-target" "$profile"
reject_profile
[[ ! -e "$work/link-target" ]]
unlink "$profile"
zsh ./horizon.sh
zsh ./horizon.sh --remove
[[ ! -e "$profile" ]]

cp westwind "$work/"
swiftc tune.swift -o "$work/tune"
swiftc metrics.swift -o "$work/metrics"
cli="$work/westwind"
cat > "$work/main.swift" <<'SWIFT'
let fixtures: [(String?, SteamState, SteamState.Action)] = [
    (nil, .missing, .install), ("1", .missing, .install),
    ("4", .installed, .play), ("20", .installed, .play),
    ("6", .attention, .downloads), ("132", .attention, .downloads),
    ("10", .queued, .downloads), ("1026", .installing, .downloads),
    ("1048578", .installing, .downloads), ("1030", .updating, .downloads),
    ("1538", .paused, .downloads), ("131076", .verifying, .downloads),
    ("-4", .attention, .downloads), ("4broken", .attention, .downloads)
]
for (flags, state, action) in fixtures {
    let text = flags.map { "\"AppState\"\r\n{\r\n\t\"StateFlags\"\t\t\"\($0)\"\r\n}\r\n" }
    let result = SteamState(manifest: text)
    precondition(result == state && result.action == action, "Bad Steam state for \(flags ?? "absent")")
}
precondition(SteamState(manifest: "\"name\" \"StateFlags 4\"") == .attention)
print("Steam state tests passed.")
SWIFT
swiftc SteamState.swift "$work/main.swift" -o "$work/test-state"
"$work/test-state"
cat > "$bin/wine" <<'SH'
#!/bin/zsh -f
set -eu
[[ "$WINEPREFIX" == "$HOME/Library/Application Support/Westwind/Prefix" && ( "$GRAPHICS_BACKEND" == d3dmetal || "$GRAPHICS_BACKEND" == dxmt ) ]]
if [[ -n "${CHECK_LAB:-}" ]]; then
    [[ "$GRAPHICS_BACKEND" == dxmt && "$DXMT_RUNTIME_DIR" == "$HOME/Library/Application Support/Westwind/Engines/test/optimized" ]]
else
    [[ -z "${DXMT_RUNTIME_DIR:-}" ]]
fi
print -rl -- "$PWD" "$@" > "$CAPTURE"
case "$1" in
    *probe.exe)
        [[ "$GRAPHICS_BACKEND" != "${FAIL_PROBE:-}" ]] || exit 1
        print 'metalsharp: pipeline cache: classic only'
        print 'PASS d3d12 hardware render' ;;
    GravityMark.exe)
        print 'Creating 1280x720 Direct3D12 Window'
        print 'Benchmark Finished'
        while (( $# )); do
            case "$1" in
                -image) print 'fixture' > "$WINEPREFIX/drive_c/${2:t}" ;;
                -times) printf '0: 5 0 0\n1: 5.1 0.1 0\n2: 5.2 0.1 0\n' > "$WINEPREFIX/drive_c/${2:t}" ;;
            esac
            shift
        done ;;
    steam.exe)
        if [[ -n "${COLD_START:-}" ]]; then
            # Hold the fake client open until the test releases it. A synchronous
            # launcher would block here and fail at the fixture deadline.
            for (( n=0; n<80; n++ )); do
                if [[ -e "$TMPDIR/release" ]]; then
                    print 'still running' > "$TMPDIR/ack"
                    exit 0
                fi
                sleep 0.1
            done
            exit 15
        fi
        if [[ -n "${UPDATING:-}" ]]; then
            if [[ "$UPDATING" == success ]]; then print 'Update complete, launching Steam...'; fi
            exit 42
        fi ;;
    *Benchmark-Win64-Shipping.exe)
        if [[ "${METALSHARP_PIPELINE_CACHE:-}" == 1 && -z "${NO_CACHE:-}" ]]; then
            print 'metalsharp: pipeline cache: classic only'
        fi
        [[ -z "${SKIP_RESULTS:-}" ]] || exit 0
        print -r -- 50.0 > BenchmarkResults.txt
        print -r -- 'Hardware - D3D12 - 1920x1080' >> BenchmarkResults.txt
        print -r -- 'Time,FPS' > BenchmarkResultsPerFrame.csv
        if [[ "$GRAPHICS_BACKEND" == dxmt ]]; then
            sed -i '' '1s/50/40/' BenchmarkResults.txt
            awk 'BEGIN {for(i=0;i<4640;i++) print i ",40"}' >> BenchmarkResultsPerFrame.csv
        else
            awk 'BEGIN {for(i=0;i<5800;i++) print i ",50"}' >> BenchmarkResultsPerFrame.csv
        fi ;;
esac
SH
chmod +x "$bin/wine"
reject() { if "$cli" "$@" > "$work/output" 2>&1; then print -u2 "Unexpected success: $*"; exit 1; fi }
for id in 0 -1 '3;echo' 4294967296 3132990x '1 2' ''; do reject play "$id"; done
reject run "$HOME/no.exe"
reject run "$steam"
reject install 3132990 extra
reject downloads extra
reject steam extra
reject benchmark 900
[[ ! -e "$CAPTURE" ]]
WESTWIND_RENDERER=lab reject run "$HOME/My App/Play.EXE"
mkdir -p "$base/Engines/test/optimized/x86_64-windows"
ln -s test "$base/Engines/current"
touch "$base/Engines/test/optimized/x86_64-windows/d3d12core.dll"
WESTWIND_RENDERER=lab CHECK_LAB=1 "$cli" run "$HOME/My App/Play.EXE"
WESTWIND_RENDERER=dxmt DXMT_RUNTIME_DIR=bogus "$cli" run "$HOME/My App/Play.EXE"
"$cli" steam
diff -u <(print -rl -- "$steam" steam.exe steam://open/main) "$CAPTURE"
"$cli" downloads
diff -u <(print -rl -- "$steam" steam.exe steam://open/downloads) "$CAPTURE"
COLD_START=1 "$cli" install 3132990
touch "$work/release"
for (( n=0; n<30; n++ )); do
    [[ -f "$work/ack" ]] && break
    sleep 0.1
done
grep -q 'still running' "$work/ack"
diff -u <(print -rl -- "$steam" steam.exe steam://install/3132990) "$CAPTURE"
"$cli" play 2420110 -dx12 'value with spaces' '$(false)'
diff -u <(print -rl -- "$steam" steam.exe -applaunch 2420110 -dx12 'value with spaces' '$(false)') "$CAPTURE"
"$cli" run "$HOME/My App/Play.EXE" 'arg one'
diff -u <(print -rl -- "$HOME/My App" "$HOME/My App/Play.EXE" 'arg one') "$CAPTURE"
UPDATING=success "$cli" steam
UPDATING=failed reject steam
grep -q 'Wine exited with code 42' "$work/output"
UPDATING=failed reject install 2420110
UPDATING=failed reject downloads
UPDATING=failed reject play 2420110
"$cli" doctor > "$work/doctor"
grep -q 'Found steam.exe' "$work/doctor"
grep -q 'Optional test missing: Benchmark-Win64-Shipping.exe' "$work/doctor"
mv "$steam/steam.exe" "$steam/steam.bak"
reject doctor
reject install 2420110
mv "$steam/steam.bak" "$steam/steam.exe"
"$cli" gravity 720
grep -q '10.0 fps' "$base/Logs/gravity.txt"
"$cli" benchmark 1080
grep -q '1920x1080' "$base/Logs/latest.txt"
grep -q -- '-ForceRes' "$CAPTURE"
grep -q -- '-d3d12' "$CAPTURE"
WESTWIND_RENDERER=lab "$cli" compare 1080
grep -q 'D3DMetal 25% faster' "$base/Logs/latest.txt"
grep -q 'p99 25.0 ms' "$base/Logs/latest.txt"
grep -q '<polyline' "$base/Logs/comparison.svg"
if grep -q 'Hardware' "$base/Logs/comparison.svg"; then exit 1; fi
FAIL_PROBE=dxmt reject compare 1080
grep -q 'D3DMetal 25% faster' "$base/Logs/latest.txt"
reject tuned 1080
WESTWIND_RENDERER=dxmt "$cli" tune 1080
grep -q '^baseline$' "$base/Logs/tune-1080.txt"
NO_CACHE=1 reject tune 1080
grep -q '^baseline$' "$base/Logs/tune-1080.txt"
"$cli" tuned 1080
grep -q 'D3DMetal (Standard)' "$base/Logs/latest.txt"
print candidate > "$base/Logs/tune-1080.txt"
"$cli" tuned 1080
grep -q 'D3DMetal (Cache)' "$base/Logs/latest.txt"
reject tuned 720
reject benchmark 720
touch "$ue/BenchmarkResults.txt" "$ue/BenchmarkResultsPerFrame.csv"
export SKIP_RESULTS=1
reject benchmark 1080
grep -q 'No complete results' "$work/output"
grep -q '1920x1080' "$base/Logs/latest.txt"
print 'Launcher tests passed.'
