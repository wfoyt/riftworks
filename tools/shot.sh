#!/bin/bash
# usage: tools/shot.sh out.png [extra user args...]
cd "$(dirname "$0")/.."
source tools/nofocus.sh
OUT="$1"; shift
timeout 120 tools/godot.sh --path . --screen 1 --resolution 1600x900 -- --shot=1 --mute --out="$OUT" "$@" 2>&1 | grep -v -E '^\s*$|Godot Engine v|^Vulkan' | head -40
