#!/bin/zsh -f
set -eu
cd "${0:A:h}"
mkdir -p "$HOME/scratch/agents" "$HOME/Applications"
work=$(mktemp -d "$HOME/scratch/agents/task.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export TMPDIR="$work"
app="$work/Westwind.app"
dest="$HOME/Applications/Westwind.app"
res="$app/Contents/Resources"
icons="$work/Westwind.iconset"
if [[ -e "$dest" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" != local.karth.Westwind ]]; then
    print -u2 'Another app already uses the Westwind name.'
    exit 1
fi
mkdir -p "$res" "$icons" "$app/Contents/MacOS"
plutil -lint Info.plist
zsh -n westwind
cp Info.plist "$app/Contents/"
install -m 755 westwind "$res/"
swiftc -O tune.swift -o "$res/tune"
swiftc -O metrics.swift -o "$res/metrics"
swiftc -O -parse-as-library Westwind.swift SteamState.swift -o "$app/Contents/MacOS/Westwind"
swift icon.swift "$work/icon.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$work/icon.png" --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size*2))" "$((size*2))" "$work/icon.png" --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$res/Westwind.icns"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
if [[ -e "$dest" ]]; then mv "$dest" "$work/previous.app"; fi
if ! mv "$app" "$dest"; then
    if [[ -d "$work/previous.app" ]]; then mv "$work/previous.app" "$dest"; fi
    exit 1
fi
print -r -- "$dest"
