#!/bin/bash
# Builds metrics.swift and checks it against synthetic fixtures.
set -u
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/scratch/agents"
work=$(mktemp -d "$HOME/scratch/agents/task.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work"
export CLANG_MODULE_CACHE_PATH="$work/modcache"
swiftc "$here/metrics.swift" -o "$work/metrics" || { echo "build failed"; exit 1; }
m="$work/metrics"
pass=0; failn=0
ok()  { pass=$((pass+1)); }
bad() { failn=$((failn+1)); echo "FAIL: $1"; }

# csv <file> <count> <fps> [<slow-index> <slow-fps>]
csv() {
  { echo "Time,FPS"; for ((i=0;i<$2;i++)); do
      if [ "${4:-}" = "$i" ]; then echo "$i,$5"; else echo "$i,$3"; fi
    done; } > "$1"
}
txt() { printf '%s\n%s' "$2" "$3" > "$1"; }   # file mean "gpu - rhi - res"

# fixture A: 99 frames at 100 fps (10 ms) + one at 20 fps (50 ms)
csv "$work/a.csv" 100 100.00 99 20.00
txt "$work/a.txt" 99.20 "NVIDIA GeForce RTX 4090 - D3D12 - 1280x720"
out=$("$m" "$work/a.txt" "$work/a.csv" 1280x720); rc=$?
[ $rc -eq 0 ] && ok || bad "A exit $rc"
[ "$(sed -n 1p <<<"$out")" = "D3D12 1280x720 | 96.2 fps | 1% low 20.0 fps | p99 10.0 ms" ] && ok || bad "A line1: $out"
sed -n 2p <<<"$out" | grep -q '^frames=100 time=1.04s reported_mean=99.20 ' && ok || bad "A line2: $out"
[ "$(sed -n 1p <<<"$out" | awk '{print length($0)}')" -le 95 ] && ok || bad "A line1 too long"

# fixture B: constant 50 fps, CRLF txt, GPU name containing " - "
csv "$work/b.csv" 200 50.00
printf '50.00\r\nAMD Radeon - Test GPU - D3D12 - 1920x1080' > "$work/b.txt"
out=$("$m" "$work/b.txt" "$work/b.csv" 1920X1080); rc=$?
[ $rc -eq 0 ] && ok || bad "B exit $rc"
[ "$(sed -n 1p <<<"$out")" = "D3D12 1920x1080 | 50.0 fps | 1% low 50.0 fps | p99 20.0 ms" ] && ok || bad "B line1: $out"
sed -n 2p <<<"$out" | grep -q 'time=4.00s .*gpu=AMD Radeon - Test GPU$' && ok || bad "B line2: $out"

# failure cases (must exit nonzero)
expect_fail() { local name=$1; shift; "$m" "$@" >/dev/null 2>"$work/err"; local rc=$?
  { [ $rc -ne 0 ] && [ -s "$work/err" ]; } && ok || bad "$name should fail (rc=$rc)"; }

txt "$work/vk.txt" 99.20 "GPU - Vulkan - 1280x720";  expect_fail "vulkan" "$work/vk.txt" "$work/a.csv" 1280x720
txt "$work/d11.txt" 99.20 "GPU - D3D11 - 1280x720";  expect_fail "d3d11" "$work/d11.txt" "$work/a.csv" 1280x720
expect_fail "resolution" "$work/a.txt" "$work/a.csv" 1920x1080
expect_fail "missing txt" "$work/none.txt" "$work/a.csv" 1280x720
expect_fail "missing csv" "$work/a.txt" "$work/none.csv" 1280x720
expect_fail "usage" "$work/a.txt" "$work/a.csv"
expect_fail "bad expected res" "$work/a.txt" "$work/a.csv" 720p
txt "$work/mean.txt" 60.00 "GPU - D3D12 - 1280x720"; expect_fail "mean mismatch" "$work/mean.txt" "$work/a.csv" 1280x720
txt "$work/nan.txt" abc "GPU - D3D12 - 1280x720";   expect_fail "bad mean" "$work/nan.txt" "$work/a.csv" 1280x720
printf '99.2\nno separators' > "$work/set.txt";      expect_fail "bad settings" "$work/set.txt" "$work/a.csv" 1280x720
csv "$work/few.csv" 5 60.00;                         expect_fail "too few frames" "$work/a.txt" "$work/few.csv" 1280x720
csv "$work/zero.csv" 100 100.00 50 0.00;             expect_fail "zero fps" "$work/a.txt" "$work/zero.csv" 1280x720
csv "$work/nanf.csv" 100 100.00 50 nan;              expect_fail "nan fps" "$work/a.txt" "$work/nanf.csv" 1280x720
csv "$work/neg.csv" 100 100.00 50 -5.00;             expect_fail "negative fps" "$work/a.txt" "$work/neg.csv" 1280x720
sed 's/^Time,FPS/Frame,FPS/' "$work/a.csv" > "$work/hdr.csv"; expect_fail "header" "$work/a.txt" "$work/hdr.csv" 1280x720
sed '10d' "$work/a.csv" > "$work/gap.csv";           expect_fail "index gap" "$work/a.txt" "$work/gap.csv" 1280x720
sed '10s/.*/10,1,2/' "$work/a.csv" > "$work/cols.csv"; expect_fail "extra column" "$work/a.txt" "$work/cols.csv" 1280x720
: > "$work/empty.txt";                               expect_fail "empty txt" "$work/empty.txt" "$work/a.csv" 1280x720

echo "passed=$pass failed=$failn"
[ $failn -eq 0 ]
