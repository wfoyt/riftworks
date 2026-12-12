#!/bin/bash
# Godot 4.8 launcher: $GODOT if set, else `godot` on PATH, else the local Steam install.
if [ -n "$GODOT" ]; then
	exec "$GODOT" "$@"
elif command -v godot >/dev/null 2>&1; then
	exec godot "$@"
else
	exec "$HOME/.local/share/Steam/steamapps/common/Godot Engine/godot.x11.opt.tools.64" "$@"
fi
