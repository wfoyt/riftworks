#!/bin/bash
# Run functional tests in a window on the secondary monitor.
cd "$(dirname "$0")/.."
source tools/nofocus.sh
timeout ${TEST_TIMEOUT:-600} tools/godot.sh --path . --screen 1 --resolution 1280x720 -- --test="${1:-all}" --mute "${@:2}"
