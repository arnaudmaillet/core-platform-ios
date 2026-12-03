#!/bin/zsh
# Writes Config/Mapbox.local.xcconfig (git-ignored) from the owner's public
# Mapbox token in ~/.config/core-platform-ios/mapbox-token (#2612): what the
# app's Info.plist reads for the map, Debug and Release (#2675). The token is
# never printed.
set -euo pipefail
root=${0:A:h:h}
token_file=${MAPBOX_TOKEN_FILE:-$HOME/.config/core-platform-ios/mapbox-token}
[[ -r $token_file ]] || { echo "No token file at $token_file" >&2; exit 1; }
token=$(tr -d '[:space:]' < "$token_file")
[[ $token == pk.* ]] || { echo "The token file does not hold a public (pk.) token" >&2; exit 1; }
umask 077
print -r -- "MAPBOX_ACCESS_TOKEN = $token" > "$root/Config/Mapbox.local.xcconfig"
echo "Wrote Config/Mapbox.local.xcconfig"
