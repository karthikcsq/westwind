# Westwind

A native macOS launcher for Windows Steam games on Apple silicon. Westwind runs Steam and Windows executables in a dedicated Wine prefix. You can choose a Metal renderer per game and check DirectX 12 rendering with a pixel test or a repeatable benchmark.

**Horizon Forbidden West** reached the opening cinematic at 1728 × 1080 on an M5 Pro using the [D3DMetal 3 profile](#horizon-forbidden-west). The default D3DMetal 4 beta 4 crashed twice at startup. Gameplay and in-game FPS are still unverified. [Read the test report](results.md).

## Install or rebuild

You need an Apple silicon Mac running macOS 27, Rosetta and Apple Command Line Tools. If needed, run `xcode-select --install` and `softwareupdate --install-rosetta` first. Review the [runtime licenses](#graphics) before setup.

```zsh
git clone https://github.com/karthikcsq/westwind.git
cd westwind
./setup.sh
open "$HOME/Applications/Westwind.app"
```

Setup verifies pinned downloads, creates the Windows drive, installs Steam and the benchmarks, builds the pixel test and signs Westwind locally. Choose **Show Steam** and sign in to Windows Steam. The first launch may take a few minutes while Steam updates.

Run `./setup.sh` again to restore missing components. For launcher changes alone, quit Westwind and run `./build.sh`. To check the installation, run `./westwind doctor`.

## Horizon Forbidden West

1. Choose **Horizon Forbidden West** in Westwind and click **Install**. Confirm in Windows Steam. You need a [Steam copy](https://store.steampowered.com/app/2420110/) and 150 GB of free space. Use the default Windows Steam library.
2. Click **Downloads** for progress. Wait until Westwind shows **Installed** and **Play**.
3. In the cloned `westwind` folder, run `./horizon.sh` once before launching the game.
4. Keep **D3DMetal 4** selected in the sidebar and **Follow sidebar** for Horizon. Click **Play** in Westwind, then **Play** in the game's launcher. The profile selects D3DMetal 3 for Horizon even though the sidebar shows the default version.

The test Mac displayed an NVIDIA driver warning. Clicking **OK** continued to the launcher. The adapter name comes from the translation layer. You don't need to install an NVIDIA driver on your Mac.

### What the profile changes

[`horizon.sh`](horizon.sh) writes one setting, `D3DMETAL_RUNTIME_DIR`, to [`.metalsharp/launch.env`](https://github.com/metalsharp/MetalSharp-Wine/blob/v17.0/docs/OPTIONS.md#settings-for-one-game) next to `HorizonForbiddenWest.exe`. It points to the GPTK 3 runtime already included in MetalSharp Wine 17.0. It leaves game binaries and other titles alone. The script refuses to overwrite a different profile.

Run `./horizon.sh --remove` to remove the override. It checks that the file still contains just the original setting. The change takes effect on the next launch.

## Using Westwind

- **Show Steam** brings up the Windows client. Wine can show a Dock icon for each of Steam and its web helper. If the helper crashes, check **Downloads** before restarting Steam. The client can keep downloading while the helper restarts.
- **Other App ID** launches or installs another Steam title by numeric ID. **Windows Program** runs a trusted EXE from its own directory. Quote arguments containing spaces and use single quotes around Windows paths. Westwind saves arguments per title, so keep credentials out of them.
- **Logs** opens startup diagnostics and benchmark results. Westwind stores its prefix, games and logs under `~/Library/Application Support/Westwind`. The Windows Steam library is separate from the macOS library. Back up saves before removing the prefix. Wine can access Mac files through its Z: drive.

## Game profiles

Pick a renderer for each Steam ID or local EXE, or choose **Follow sidebar**. D3DMetal users can opt into pipeline caching per title. This can use additional disk space. Turning it off keeps the archives on disk.

Exit Windows Steam completely before changing settings, then use **Play** on the desired title. Steam passes its launch environment to games it starts. A game started from an already running Steam session can inherit the previous game's settings. **Show Steam** uses the sidebar defaults.

[Share a game profile or browse measured results](community.md). Reports are voluntary and public. Westwind never uploads your measurements.

## Check rendering

**DX12 benchmarks** runs UE5 or GravityMark locally. **Check DX12 rendering** draws a triangle and checks all 4,096 pixels read back from the render target. Use 720p if the 1080p window extends past the desktop.

For a Steam test, install the free [Black Myth: Wukong Benchmark Tool](https://store.steampowered.com/app/3132990/) in Windows Steam, choose **Black Myth: Wukong** in Westwind and click **Play**. Use the standard launch mode. Press a key at the title screen, then choose **Benchmark** and confirm.

### Compare renderers

Open **DX12 benchmarks**, choose 720p or 1080p and click **Compare**. Leave both windows running until they close. Allow about five minutes. D3DMetal runs first, then Mullion. Each must pass a GPU readback check and finish the UE5 scene at the requested resolution. Westwind reports effective FPS, 1% lows and the 99th percentile frame time. A higher average can still come with more stutter.

Use **Show chart in Finder** for a shareable SVG of frames completed each second. It excludes usernames, paths and Steam data. The comparison preserves both CSVs under **Logs** and leaves your renderer selection alone. Repeat on the same power source with other games closed. Caches and run order can affect small differences. The display uses a 5% threshold. Check your game separately before depending on a result.

![Example 1080p comparison on an M5 Pro](comparison.svg)

### Tune UE5

Click **Tune UE5** to measure standard D3DMetal against [MetalSharp's experimental pipeline cache](https://github.com/metalsharp/MetalSharp-Wine/blob/v17.0/docs/OPTIONS.md#pipeline-cache). This always uses D3DMetal, regardless of the sidebar. Keep the Mac on the same power source. Both passes must finish the same scene and pass the pixel check. **Run tuned** repeats the saved choice at this resolution.

Westwind selects caching when effective FPS improves by at least 5% and 1% lows drop by at most 5%, or when 1% lows improve by at least 10% and effective FPS drops by at most 2%. Otherwise it keeps standard settings. See `Logs/tune-1080.txt` or `Logs/tune-720.txt` for the decision. Interrupted tests leave the previous choice intact.

The first cache run may spend time creating archives. Repeat before drawing conclusions. Each pair runs standard first. The thresholds are rules of thumb. Retest after OS or runtime changes. This profile applies only to the UE5 test. A separate game's shaders and bottlenecks can differ.

## Experimental D3D12 engine

[Mullion Lab](engine/README.md) builds a modified Direct3D 12 core locally. It specializes descriptor copies. It is optional and keeps the stock Wine bundle intact. Run `./engine/build.sh` after setup, then reopen Westwind to see **Mullion Lab**. Select **Mullion** to go back. Exit Windows Steam completely before switching. **Compare** still tests stock Mullion against D3DMetal.

## Graphics

The tested default is Apple's D3DMetal 4 beta 4 for game evaluation. [Apple's license](https://github.com/Sikarugir-App/Sikarugir/blob/main/D3DMetal/4.0/License.pdf) limits use to developing, testing or evaluating games on Apple hardware. Review the `License.rtf` in the selected runtime folder under `Contents/share/metalsharp/runtime/` (`d3dmetal-gptk4-beta4` or `d3dmetal-gptk3`). Choose **Mullion** for the alternative open-source Metal translation path. **Exit Windows Steam completely before changing renderers**, then reopen it through Westwind. An already running Steam process keeps its original settings.

Westwind uses [MetalSharp Wine 17.0 for x86-64](https://github.com/metalsharp/MetalSharp-Wine/releases/tag/v17.0) with Rosetta and MSync. See [renderer options](https://github.com/metalsharp/MetalSharp-Wine/blob/main/docs/USAGE.md) and [Steam integration](https://github.com/metalsharp/MetalSharp-Wine/blob/main/docs/stores/steam.md). The bundled [Steam installer](https://store.steampowered.com/about/) matched Valve's download byte for byte. Other dependencies are [UE5 Benchmark](https://ue5benchmark.musicgen.net/), [GravityMark](https://gravitymark.tellusim.com/) and [LLVM-MinGW](https://github.com/mstorsjo/llvm-mingw/releases/tag/20261215). No third-party binaries are committed here.

## Terminal

```zsh
ww="$HOME/Applications/Westwind.app/Contents/Resources/westwind"
"$ww" doctor
"$ww" steam
"$ww" downloads
"$ww" install 3132990
"$ww" play 3132990 -dx12 -windowed -ResX=1440 -ResY=900 -nosound -NoVSync
"$ww" tune 1080
"$ww" tuned 1080
"$ww" compare 1080
"$ww" benchmark 720
"$ww" gravity 720
"$ww" probe
WESTWIND_RENDERER=dxmt "$ww" probe
"$ww" logs
```

The CLI defaults to D3DMetal independently of the GUI preference. Steam requests wait up to about two seconds for immediate startup errors. Check Windows Steam for the outcome. Other EXEs and benchmarks run to completion. The doctor command lists optional tests separately so you can remove large benchmarks after testing. To open a local program, use `"$ww" run "/path/to/game.exe" -windowed`.

## Validation

```zsh
for script in westwind build.sh setup.sh horizon.sh test-launcher.sh; do zsh -n "$script" || exit 1; done
bash -n test-metrics.sh
bash -n test-tune.sh
plutil -lint Info.plist
swiftc -parse-as-library -typecheck Westwind.swift SteamState.swift
./test-launcher.sh
./test-metrics.sh
./test-tune.sh
codesign --verify --strict --deep "$HOME/Applications/Westwind.app"
```

The launcher tests use synthetic Steam manifests and a fake Wine process in private scratch. They check the Horizon profile against a mock install and cover a Steam client that stays open after the request. The metrics tests use synthetic frame data. Use the installed app for the hardware checks.

## License and contributions

[MIT](LICENSE) covers Westwind’s original source. The [Mullion patch](engine/NOTICE) is LGPL-2.1-or-later. The launcher starts Wine as a separate process. Setup downloads third-party packages directly from their hosts. [MetalSharp Wine and its included components](https://github.com/metalsharp/MetalSharp-Wine/blob/v17.0/docs/LICENSES.md) retain their licenses. The runtime download includes proprietary Apple components and a Steam installer. Review the terms above before setup. Both renderers use the same runtime download.

For performance reports, include the chip, memory, OS and runtime versions, power source, resolution and exact settings. Include failed runs. Share only redacted measurements. Keep Steam data, full logs, game files and runtime binaries private.
