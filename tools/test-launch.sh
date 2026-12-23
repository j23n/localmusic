#!/bin/bash
# Starts the Mac app and checks that it opens its library, with the Keychain:
#   tools/test-launch.sh <LocalMusic.app> <folder for a picture>
# It uses this account's own library, so it's for CI.
set -euo pipefail

app=$1 folder=$2 log=$(mktemp)
mkdir -p "$folder"
/usr/bin/log stream --level info --predicate 'subsystem == "localmusic"' > "$log" &
logging=$!
sleep 2
"$app/Contents/MacOS/LocalMusic" &
running=$!
trap 'kill "$running" "$logging" 2>/dev/null || true; rm -f "$log"' EXIT
sleep 10
screencapture -x "$folder/app.png" || true
cat "$log"
grep "Opened the library" "$log"
