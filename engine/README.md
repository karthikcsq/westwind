# Mullion Lab

This optional Westwind renderer changes the CPU side of Direct3D 12 descriptor copies in [Mullion aaa41972](https://github.com/aaf2tbz/mullion/tree/aaa41972c174813945813c72a7f56af0abf2d8fb). It reduced the time spent in two API calls on the test Mac. UE5 throughput stayed at 15.9 FPS.

## Reproduce

Start with the [Westwind setup](../README.md#install-or-rebuild). Use a recent Python 3 with venv and pip, Git and the Apple Command Line Tools. From the Westwind repository root, run the following commands with Windows Steam closed.

```zsh
./engine/build.sh
./engine/compare.sh
WESTWIND_RENDERER=lab ./westwind probe
```

The installer downloads the pinned source and LLVM-MinGW, uses a temporary Python environment and builds only the Windows x64 core and test programs. It reuses the existing Mullion Metal shader library byte for byte from the SHA-256 checked MetalSharp Wine 17.0 core. This avoids requiring the Xcode Metal compiler. The build omits the native Metal and shader compiler targets. Existing Wine, DXGI and native Metal components stay unchanged. A different input DLL requires a new validation of the build recipe.

The build runs Mullion's [descriptor-range test](https://github.com/aaf2tbz/mullion/blob/aaa41972c174813945813c72a7f56af0abf2d8fb/tests/d3d12/d3d12_descriptor_ranges.cpp) with DXBC and DXIL and Westwind's [pixel benchmark](bench.cpp) before switching the local `Engines/current` symlink. A failed check leaves the previous version selected. Logs for the separate comparison command are under `~/Library/Application Support/Westwind/Logs`.

Reopen Westwind and pick **Mullion Lab** for a title or in the sidebar. Exit Windows Steam completely before switching. Pick **Mullion** to restore the vendor build. **Compare** always uses stock Mullion. The cache tuner runs on D3DMetal. Lab does not apply to those two actions.

## Measurements

M5 Pro, 20 GPU cores, 24 GB, macOS 27.0.1, AC power, Rosetta and MSync. Both local builds used the same compiler and settings. Only [the descriptor patch](descriptor-copy.patch) differed. Timings are median CPU nanoseconds per API call across four processes per build. Each process recorded the median of 21 batches after four warm-ups. The run order was ABBA BAAB, with A as control. See [all 112 measurements](measurements.csv).

| Operation | Control ns | Modified ns |
| --- | ---: | ---: |
| Copy one descriptor | 14.13 | 5.54 |
| Gather 16 separate descriptors | 172.86 | 38.85 |
| Copy 16 contiguous descriptors | 21.73 | 21.25 |
| Draw with changed bindings | 18.31 | 18.25 |

A descriptor tells the GPU which resource to use. A one-range copy now skips the loop over ranges. A single view uses fixed-size copies for both CPU metadata and the GPU argument buffer. The patch keeps the bounds checks and updates diagnostic addresses as before. A separate change to four-word root constants was dropped after it slowed changing values.

The CPU benchmark discards timed command lists. Its independent correctness check seeds incorrect descriptors, overwrites them by four copy paths and submits eight scissored draws. All eight processes matched all 4,096 pixels. The test measures specific operations and cannot predict game FPS.

The same UE5 1920×1080 scene ran once per build with D3D12 forced, windowed, sound and VSync off. The control completed 1,842 frames in 116.07 seconds, the patch 1,850 in 116.07 seconds. The 1% lows were 7.9 and 7.7 FPS respectively. Both logged Metal counter-heap warnings. The small differences do not establish an improvement in gameplay. No Horizon or CrossOver test was run.

## Licensing

The [patch notice](NOTICE) and [LGPL](COPYING.LESSER) cover the Mullion changes. Westwind's own scripts and benchmark are MIT licensed. No compiled runtime or third-party game assets are included. See [the runtime's component licenses](https://github.com/metalsharp/MetalSharp-Wine/blob/v17.0/docs/LICENSES.md).
