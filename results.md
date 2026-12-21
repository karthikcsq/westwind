# Westwind test report

December 19, 2026 Pacific time. Apple M5 Pro, 20 GPU cores, 24 GiB unified memory, macOS 27.0.1 (26A434), Metal 4. Original runs used battery power. All finished scenes used the same Wine prefix with Rosetta, MetalSharp Wine 17.0 (Wine 12.0-rc1) and MSync. D3DMetal 4 beta 4 was used unless specified.

## Horizon Forbidden West Complete Edition

December 20, 2026. Windows Steam installed build 14835813 (game version 1.5.80.0) in the default Westwind library. The download was 104.1 GB and the installed files took 131.6 GB. [Steam](https://store.steampowered.com/app/2420110/) lists 150 GB of SSD space.

| Configuration | Observed startup |
| --- | --- |
| D3DMetal 4 beta 4, default | Two runs exited with code 1 before the launcher appeared. Both logged `LLVM ERROR: MMapOstream: failed to allocate mmap'd buffer`. |
| [D3DMetal 3 profile](README.md#horizon-forbidden-west) | The launcher opened after an emulated NVIDIA driver warning. The game rendered the startup animation, language and accessibility menus, and opening cinematic. |

The game process loaded GPTK 3's D3DMetal framework and `d3d12.dll`. Its log reported a 1728 × 1080 back buffer. Window captures confirmed visible, changing frames. The test stopped during the opening cinematic. Main-menu navigation, gameplay, audio, long-session stability and FPS remain unverified.

## Westwind 1.1 tuning on AC power

The same M5 Pro ran the same UE5 scene at 1920×1080 on AC power. These runs are separate from the battery tests below. The standard and cache passes ran from **Tune UE5** in the installed app. Each used a 116-second scene with D3D12, windowed output, MSync, sound off and VSync off. No changes to resolution scale or quality presets. Window captures showed moving scenery and the D3DMetal framework was loaded for each measured variant.

| Run in execution order | Effective FPS | 1% low FPS | p99 ms |
| --- | ---: | ---: | ---: |
| Cache warm-up | 27.9 | 10.4 | 63.1 |
| Standard | 28.4 | 10.8 | 61.3 |
| Warm pipeline cache | 28.7 | 11.1 | 59.3 |
| Requested Metal 3 with `D3DM_MTL4=0` | 28.8 | 11.2 | 58.9 |
| Requested `-norhithread` | 28.9 | 11.0 | 60.4 |

MetalSharp reported reusing 327 classic pipelines during the cache test. Both passes matched every expected pixel. The improvement was below the selection thresholds, so Westwind saved Standard for 1080p. Westwind automates the Standard and Cache pair. The last two rows were independent experiments with the indicated flags. The benchmark confirms D3D12 and resolution, but does not report whether it honored each internal switch.

Each configuration ran once. Small differences can reflect run order, background work and warm caches. No CrossOver run was performed. These UE5 numbers do not measure Horizon Forbidden West.

## Comparing renderers at 1080p

![Westwind frame rates on the M5 Pro](comparison.svg)

In one paired run, D3DMetal completed more frames in 115 of the first 116 one-second intervals. It reached at least 30 frames in 43 intervals. Mullion did so in 0. Intervals use reconstructed completion times, so frames near a boundary can move by a second.

The installed app ran **Compare** at 1920×1080 with D3D12, VSync and sound off, default UE5 scene settings and no other benchmark running. Both renderers passed the 4,096-pixel test. Loaded libraries and changing window captures confirmed the renderer and visible scene on each pass. Both had previous runs in their shader caches. D3DMetal ran first. Battery level fell during the test. The Metal driver logged counter heap warnings on Mullion and a UAV barrier warning on D3DMetal.

Earlier separate runs measured 28.9 FPS with D3DMetal and 16.1 FPS with Mullion. Setting `MULLION_D3D12_METAL4=0` produced 15.7 FPS with a 7.8 FPS 1% low, so Westwind leaves the default unchanged. The tests compare renderers inside Westwind. They cannot establish a speed difference against another launcher or predict a specific game's performance.

## Steam

The [Black Myth: Wukong Benchmark Tool](https://store.steampowered.com/app/3132990/) version 1.0.3.14649 ran twice to its result screen. The repeat started from the installed Westwind window using Play. Both runs used DX12, Low, windowed mode, FSR at 100, motion blur off, full ray tracing off, frame generation off, VSync off and sound disabled. Both rendered moving water and forest scenery. The process loaded the D3DMetal framework and D3D12Core. A native sample during the first run recorded a D3D12 graphics command operating inside D3DMetal.

| Display resolution reported by the tool | Average FPS | Low 5th | Minimum | Maximum |
| --- | ---: | ---: | ---: | ---: |
| 1168×730 | 96 | 71 | 3 | 120 |
| 1440×900 | 82 | 55 | 19 | 117 |

The first window and menu showed 1280×720. The results page instead showed 1168×730. Sampling may have affected the minimum. For the repeat, I chose 1440×900 in the tool, quit, reopened from Westwind and confirmed 1440×900 on the result page without a profiler. The 16:9 scene had black bars in the 16:10 window. The adapter label “AMD Compatibility Mode” comes from translation. Ignore the reported zero VRAM use.

The first attempt crashed in the render thread before a score. I changed several options together, so the cause remains unknown. Both successful runs used Low, frame generation disabled and `-nosound`. After each completed run Steam recorded exit code 0xc0000409 when quitting via the game's menu. Relaunch worked. No crash-free or long-session claim follows from these scores.

## Standalone checks

[UE5 Benchmark](https://github.com/flyingllama87/UE5-Benchmark) ran its default scene in a window with D3D12 forced, VSync and sound off. Captures show distinct frames. The first run overlapped setup and Steam updates. The 1080p run used `-ForceRes` because Unreal initially chose 1440×900 on the scaled desktop. That incorrect run was stopped and excluded.

| Resolution | Frames | Time | Effective FPS | 1% low | p99 frame time | Tool mean |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1280×720 | 3,805 | 116.05 s | 32.8 | 10.1 | 56.3 ms | 35.18 |
| 1920×1080 | 3,353 | 116.03 s | 28.9 | 11.5 | 60.1 ms | 30.52 |

The [benchmark source](https://github.com/flyingllama87/UE5-Benchmark/blob/main/Source/Benchmark/BenchmarkManager.cpp) averages instantaneous FPS. [metrics.swift](metrics.swift) reconstructs frame durations from its rounded FPS CSV. Effective FPS is frame count divided by total duration. The 1% low is the reciprocal of the mean duration of the slowest 1% of frames, rounded up to a whole frame count. This differs from Wukong’s “Low 5th” label. D3DMetal logged a missing UAV barrier warning. The low figures reflect real pauses, including startup.

[GravityMark](https://gravitymark.tellusim.com/) 1.89 rendered 200,000 asteroids in Direct3D 12 at 1280×720, rasterization, temporal antialiasing, ray tracing off and VSync off. It reported 146.0 FPS. The timing export has 24,384 frames over 167.04 seconds, or 145.97 FPS. D3DMetal warned about unsupported query operations. Treat this as application throughput, not physical display refresh or GPU timing. No leaderboard submission was made.

[probe.cpp](probe.cpp) drew a triangle on a 64×64 Direct3D 12 hardware target. The program waited on a fence, read back 512 green and 3,584 red pixels, and matched every location. Both D3DMetal and the optional Mullion renderer passed. They exposed feature level 12.1 and shader model 6.8 within the tested ranges. The two renderers were compared in UE5. Only D3DMetal was tested in Wukong and GravityMark.

## Local evidence

Open **Logs** in [Westwind](README.md). The screenshots and frame data stay on the Mac in `~/Library/Application Support/Westwind/Logs`. The repository excludes account data and binaries.

| Folder or file | Contents |
| --- | --- |
| `wukong-900` | Confirmed run, Steam launch line, settings, frames and result.png |
| `wukong-first` | First completed run, active command sample and result.png |
| `first-720` | UE5 frames, CSV and metrics |
| `20261220T063541Z-49326-benchmark-1080p` | UE5 1080p result, CSV and metrics |
| `gravity-720` | GravityMark captures, timing export and log |
| `probe.log` and `mullion-probe.log` | Hardware checks |
