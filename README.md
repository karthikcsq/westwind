# Westwind

Measure how well Windows games render on your Apple silicon Mac. Westwind launches Windows Steam and local EXEs through MetalSharp Wine. The built-in tests check rendered pixels and compare two DirectX 12 renderers at the same resolution.

**Experimental.** Tested on an M5 Pro with macOS 27. The Black Myth: Wukong benchmark completed through Windows Steam. Horizon Forbidden West remains untested. See [measurements and limits](results.md).

## Experimental D3D12 engine

[Mullion Lab](engine/README.md) builds a modified Direct3D 12 core locally. It specializes descriptor copies. It is optional and keeps the stock Wine bundle intact. Run `./engine/build.sh` after setup, then reopen Westwind to see **Mullion Lab**. Select **Mullion** to go back. Exit Windows Steam completely before switching. **Compare** still tests stock Mullion against D3DMetal.

## Compare renderers

After [setup](#install-or-rebuild), open **DX12 benchmarks**, choose 720p or 1080p and click **Compare**. Leave both windows running until they close. Allow about five minutes. D3DMetal runs first, then Mullion. Each must pass a GPU readback check and finish the UE5 scene at the requested resolution. Westwind reports effective FPS, 1% lows and the 99th percentile frame time. A higher average can still come with more stutter.

Use **Show chart in Finder** for a shareable SVG of frames completed each second. It excludes usernames, paths and Steam data. The comparison preserves both CSVs under **Logs** and leaves your renderer selection alone. Repeat on the same power source with other games closed. Caches and run order can affect small differences. The 5% threshold is a display convention, not a statistical test. Check your game separately before depending on a result.

![Example 1080p comparison on an M5 Pro](comparison.svg)

## Tune UE5

Click **Tune UE5** to measure standard D3DMetal against [MetalSharp's experimental pipeline cache](https://github.com/metalsharp/MetalSharp-Wine/blob/v17.0/docs/OPTIONS.md#pipeline-cache). This always uses D3DMetal, regardless of the sidebar. Keep the Mac on the same power source. Both passes must finish the same scene and pass the pixel check. **Run tuned** repeats the saved choice at this resolution.

Westwind selects caching when effective FPS improves by at least 5% and 1% lows drop by at most 5%, or when 1% lows improve by at least 10% and effective FPS drops by at most 2%. Otherwise it keeps standard settings. See `Logs/tune-1080.txt` or `Logs/tune-720.txt` for the decision. Interrupted tests leave the previous choice intact.

The first cache run may spend time creating archives. Repeat before drawing conclusions. Each pair runs standard first. The thresholds are rules of thumb. Retest after OS or runtime changes. This profile applies only to the UE5 test. A separate game's shaders and bottlenecks can differ.

## Game profiles

Pick a renderer for each Steam ID or local EXE, or choose **Follow sidebar**. D3DMetal users can opt into pipeline caching per title. This can use additional disk space. Turning it off keeps the archives on disk.

Exit Windows Steam completely before changing settings, then use **Play** on the desired title. Steam passes its launch environment to games it starts. A game started from an already running Steam session can inherit the previous game's settings. **Open Steam** uses the sidebar defaults.

[Share a game profile or browse measured results](community.md). Reports are voluntary and public. Westwind never uploads your measurements.

## Play

Open `~/Applications/Westwind.app`. After installing the free [Black Myth benchmark](https://store.steampowered.com/app/3132990/) in Windows Steam, choose **Black Myth: Wukong** and **Play**, press a key at the title screen, then choose **Benchmark** and confirm. Shader compilation can take a minute. Use the standard launch mode. The saved run on the test machine is a local screenshot.

After you own [Horizon Forbidden West Complete Edition](https://store.steampowered.com/app/2420110/), choose it and click **Install**. Confirm the download inside Windows Steam. Steam lists 150 GB of SSD space. While Steam is installing the game, choose **Downloads** to see live progress or resume a paused transfer. **Play** appears once the default library reports a complete installation. Start at a low preset with frame generation off and check motion and audio in gameplay before raising settings. Westwind has no checkout flow.

**Show Steam** opens the Windows client. Under Wine, Steam and its web helper can each show a Dock icon. Leave both running during downloads. Westwind reads the install state from Steam’s default library and leaves progress percentages to Steam because saved byte counts can lag behind.

**Other App ID** accepts numeric IDs. **Windows Program** starts a trusted EXE from its own directory. Arguments are saved per title and passed without shell expansion. Quote values containing spaces and use single quotes around Windows paths. Never put credentials in launch arguments. Choose **Logs** for results, timing files and startup errors.

**DX12 benchmarks** runs UE5 or GravityMark locally, without Steam. Keep the benchmark running through its results screen. A forced 1080p window can extend past the visible desktop on a scaled display. UE5 exits automatically. Use 720p if you want the whole window visible. **Check DX12 rendering** verifies the colors of all 4,096 pixels drawn by a Windows program.

## Install or rebuild

Requires an Apple silicon Mac with macOS 27, Rosetta and Apple Command Line Tools. If needed, install the tools with `xcode-select --install` and Rosetta with `softwareupdate --install-rosetta`.

```zsh
git clone https://github.com/karthikcsq/westwind.git
cd westwind
./setup.sh
open "$HOME/Applications/Westwind.app"
```

Setup verifies pinned downloads, creates a separate Windows drive, installs Valve's Steam bootstrapper and the local benchmarks, builds the pixel test with LLVM-MinGW and signs the launcher locally. Run it again to restore missing components. For UI or CLI changes only, quit Westwind and run `./build.sh`. Windows Steam downloads updates at first launch. Sign in directly there. Black Myth is an optional separate download through Steam.

Everything except app preferences and the application bundle lives under `~/Library/Application Support/Westwind`. The Wine prefix contains games, saves and Steam account data. Back it up before removing it. Wine can access Mac files through its Z: drive. Use trusted programs. The macOS Steam library is separate.

## Graphics

The tested default is Apple's D3DMetal 4 beta 4 for game evaluation. [Apple's license](https://github.com/Sikarugir-App/Sikarugir/blob/main/D3DMetal/4.0/License.pdf) limits use to developing, testing or evaluating games on Apple hardware. The installed license is in the runtime under `Contents/share/metalsharp/runtime/d3dmetal-gptk4-beta4/License.rtf`. Choose **Mullion** for the alternative open-source Metal translation path. **Exit Windows Steam completely before changing renderers**, then reopen it through Westwind. An already running Steam process keeps its original settings.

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
for script in westwind build.sh setup.sh test-launcher.sh; do zsh -n "$script" || exit 1; done
bash -n test-metrics.sh
bash -n test-tune.sh
plutil -lint Info.plist
swiftc -parse-as-library -typecheck Westwind.swift SteamState.swift
./test-launcher.sh
./test-metrics.sh
./test-tune.sh
codesign --verify --strict --deep "$HOME/Applications/Westwind.app"
```

The launcher tests use synthetic Steam manifests and a fake Wine process in private scratch. They cover a Steam client that stays open after the request. The metrics tests use synthetic frame data. Use the installed app for the hardware checks.


## License and contributions

[MIT](LICENSE) covers Westwind’s original source. The [Mullion patch](engine/NOTICE) is LGPL-2.1-or-later. The launcher starts Wine as a separate process. Setup downloads third-party packages directly from their hosts. [MetalSharp Wine and its included components](https://github.com/metalsharp/MetalSharp-Wine/blob/v17.0/docs/LICENSES.md) retain their licenses. The runtime download includes proprietary Apple components and a Steam installer. Review the terms above before setup. Choosing Mullion changes the active renderer, not the contents of the download.

For performance reports, include the chip, memory, OS and runtime versions, power source, resolution and exact settings. Include failed runs. Share only redacted measurements. Keep Steam data, full logs, game files and runtime binaries private.
