#!/bin/zsh -f
# Opt in to the D3DMetal build used for the Horizon startup test.
set -eu
setopt noclobber
umask 077
fail() { print -ru2 -- "$*"; exit 1; }
(( $# == 0 )) || [[ $# == 1 && "$1" == --remove ]] || fail 'Usage: ./horizon.sh [--remove]'

base="$HOME/Library/Application Support/Westwind"
runtime="$base/Runtime/MetalSharp-Wine-x86_64.app/Contents/share/metalsharp/runtime/d3dmetal-gptk3"
game="$base/Prefix/drive_c/Program Files (x86)/Steam/steamapps/common/Horizon Forbidden West Complete Edition"
folder="$game/.metalsharp"
config="$folder/launch.env"
profile() { print -r -- "D3DMETAL_RUNTIME_DIR=$runtime"; }

[[ ! -L "$game" && ! -L "$folder" && ! -L "$config" ]] || fail 'Refusing to change a linked game or profile.'
if [[ -e "$config" ]]; then
    [[ -f "$config" ]] && cmp -s "$config" <(profile) || fail 'Existing launch.env differs. Left it unchanged.'
    if (( $# )); then
        rm "$config"
        print 'Removed the Horizon D3DMetal 3 profile.'
    else
        print 'Horizon already has the D3DMetal 3 profile.'
    fi
    exit 0
fi
if (( $# )); then
    print 'No Horizon profile to remove.'
    exit 0
fi
[[ -f "$game/HorizonForbiddenWest.exe" ]] || fail 'Install Horizon in Westwind’s default Steam library first.'
[[ -f "$runtime/external/D3DMetal.framework/Versions/A/D3DMetal" && -f "$runtime/wine/x86_64-windows/d3d12.dll" ]] ||
    fail 'D3DMetal 3 is missing. Check the MetalSharp Wine 17.0 installation.'
[[ ! -e "$folder/launch.local.env" && ! -L "$folder/launch.local.env" ]] ||
    fail 'Found launch.local.env. Review your existing MetalSharp settings first.'
mkdir -p "$folder"
profile > "$config"
print 'Horizon will use D3DMetal 3 the next time it launches with D3DMetal.'
