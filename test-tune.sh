#!/bin/bash
# Synthetic boundary and malformed-input tests. No Windows runtime needed.
set -eu
cd "$(dirname "$0")"
mkdir -p "$HOME/scratch/agents"
work=$(mktemp -d "$HOME/scratch/agents/task.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work"
swiftc tune.swift -o "$work/tune"
cd "$work"

fixture() {
    awk -v fps="$1" -v low="$2" 'BEGIN {
        n = int(fps * 116 + 0.5)
        printf "D3D12 1920x1080 | %.1f fps | 1%% low %.1f fps | p99 15.0 ms\n", fps, low
        printf "frames=%d time=116.00s reported_mean=%.2f csv_mean=%.2f min=5.00 max=225.00 slowest1pct_frames=%d gpu=Test GPU\n", n, fps+3, fps+3, int((n+99)/100)
    }'
}
fixture 100 50 > base
check() {
    fixture "$1" "$2" > trial
    ./tune base trial > output
    test "$(head -1 output)" = "$3"
    grep -q "$4" output
    awk 'length >= 48 {exit 1}' output
}
check 105 47.5 candidate 'wins on effective FPS'
check 105 47.4 baseline 'hurts 1% lows'
check 104.9 50 baseline 'No clear gain'
check 98 55 candidate 'wins on 1% lows'
check 97.9 55 baseline 'reduces FPS'
check 100 54.9 baseline 'No clear gain'
check 100 50 baseline 'No clear gain'

reject() {
    if ./tune "$@" > output 2> error; then
        echo 'Unexpected tuning success' >&2
        exit 1
    fi
    test ! -s output && test -s error
}
reject base
reject base missing
for mutation in 's/D3D12/D3D11/' 's/1920x1080/1280x720/' 's/Test GPU/Other GPU/' \
                's/time=116/time=110/' 's/100.0 fps/nan fps/' 's/50.0 fps/0.0 fps/' \
                's/frames=11600/frames=12000/' 's/100.0 fps/20.0 fps/' \
                's/csv_mean=103/csv_mean=145/' 's/p99 15.0/p99 0.0/' '2d'; do
    sed "$mutation" base > trial
    reject base trial
    reject trial base
done
echo "Tuning tests passed."
