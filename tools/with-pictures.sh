#!/bin/bash
# Runs tests that ask for pictures of the screen, which they may not take themselves:
#   tools/with-pictures.sh mac|<simulator> <folder> <command>...
# WindowTests asks for a window of this Mac with <name>.window, which holds the window's number.
# ScreenTests asks for the simulator's screen with <name>.upright or <name>.turned. The picture of a
# turned iPad is upright, so it's turned here. Removing the request says that the picture is there.
set -euo pipefail

device=$1 folder=$2
shift 2
mkdir -p "$folder"
rm -f "$folder"/*.png "$folder"/*.window "$folder"/*.upright "$folder"/*.turned

answer() {
  while sleep 0.2; do
    for request in "$folder"/*.window "$folder"/*.upright "$folder"/*.turned; do
      [ -e "$request" ] || continue
      picture="${request%.*}.png"
      case "$request" in
        *.window) screencapture -x -o -l"$(cat "$request")" "$picture" || true ;;
        *) xcrun simctl io "$device" screenshot "$picture" || true ;;
      esac
      case "$request" in *.turned) sips -r 270 "$picture" || true ;; esac
      rm -f "$request"
    done
  done
}

answer > /dev/null 2>&1 &
answering=$!
trap 'kill "$answering" 2>/dev/null || true' EXIT
TEST_RUNNER_SCREENSHOTS="$folder" "$@"
