#!/bin/zsh -f
# Same executable, Wine, prefix and shaders. Only the DX12 core differs.
set -eu
umask 077
base="$HOME/Library/Application Support/Westwind"
engines="$base/Engines/current"
engines=${engines:A}
[[ -f "$engines/bench.exe" ]] || { print -u2 'Run engine/build.sh first.'; exit 1; }
wine="$base/Runtime/MetalSharp-Wine-x86_64.app/Contents/MacOS/wine"
export WINEPREFIX="$base/Prefix" GRAPHICS_BACKEND=dxmt WINEMSYNC=1 WINEDEBUG=-all WINEDLLOVERRIDES='winemenubuilder.exe='
cd "$engines"
zmodload zsh/system
touch "$base/Logs/.benchmark.lock"
zsystem flock -t 0 -f lockfd "$base/Logs/.benchmark.lock" 2>/dev/null || { print -u2 'Another benchmark is running.'; exit 1; }
out="$base/Logs/$(date -u +%Y%m%dT%H%M%SZ)-$$-descriptors"
mkdir "$out"
power=$(pmset -g batt | head -1)
shasum -a 256 {control,optimized}/x86_64-windows/d3d12core.dll bench.exe > "$out/builds.txt"
i=0
for kind in control optimized optimized control optimized control control optimized; do
    i=$((i+1))
    print "Pass $i/8  $kind"
    log="$out/$i-$kind.log"
    DXMT_RUNTIME_DIR="$engines/$kind" "$wine" bench.exe > "$log" 2>&1 || { tail "$log" >&2; exit 1; }
    grep -q '^PASS d3d12 hardware render' "$log" || { print -u2 'Pixel readback failed.'; exit 1; }
    [[ "$(pmset -g batt | head -1)" == "$power" ]] || { print -u2 'Power source changed.'; exit 1; }
done
python3 - "$out" <<'PY'
import re, statistics, sys
from pathlib import Path
root = Path(sys.argv[1])
runs = {}
for kind in ('control','optimized'):
    reports = sorted(root.glob('*-' + kind + '.log'))
    runs[kind] = [dict(re.findall(r'^phase=(\w+).*?median_ns=([0-9.]+)', p.read_text(errors='replace'), re.M)) for p in reports]
keys = runs['control'][0].keys()
if not {'copy_1', 'copy_gather_16', 'draw_change'} <= keys or any(
        len(group) != 4 or any(row.keys() != keys for row in group) for group in runs.values()):
    sys.exit('Incomplete timing data')
lines = ['CPU ns per call        control   optimized   time saved']
for key in keys:
    a,b = [statistics.median(float(row[key]) for row in group) for group in runs.values()]
    if min(a,b) <= 0:
        sys.exit('Invalid duration')
    lines.append(f'{key:20s} {a:9.2f} {b:11.2f} {1-b/a:11.1%}')
summary = '\n'.join(lines)
(root/'report.txt').write_text(summary+'\n')
print(summary)
print(root)
PY
