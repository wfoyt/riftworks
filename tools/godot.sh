#!/bin/bash
# Godot 4.8 launcher: $GODOT if set, else `godot` on PATH, else the local Steam install.
# On a fresh clone (no .godot/ cache yet) it runs a one-time headless import first, so
# class names, shaders and the gun model are available when the game starts.
if [ -n "$GODOT" ]; then
	BIN="$GODOT"
elif command -v godot >/dev/null 2>&1; then
	BIN="godot"
else
	BIN="$HOME/.local/share/Steam/steamapps/common/Godot Engine/godot.x11.opt.tools.64"
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ ! -f "$ROOT/.godot/global_script_class_cache.cfg" ] || [ ! -d "$ROOT/.godot/imported" ]; then
	echo "First run: importing project assets..."
	"$BIN" --path "$ROOT" --headless --import >/dev/null 2>&1
fi
exec "$BIN" "$@"
