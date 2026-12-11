#!/usr/bin/env bash
# openui-godot — one-click demo launcher
set -euo pipefail
cd "$(dirname "$0")"

GODOT=""
for cand in /Applications/Godot.app/Contents/MacOS/Godot "$HOME/Applications/Godot.app/Contents/MacOS/Godot"; do
  if [[ -x "$cand" ]]; then GODOT="$cand"; break; fi
done
if [[ -z "$GODOT" ]]; then
  GODOT="$(command -v godot || true)"
fi
if [[ -z "$GODOT" ]]; then
  echo "Godot 4.8 not found. Install Godot 4.8-stable or add 'godot' to PATH." >&2
  exit 1
fi

echo "Using: $GODOT ($("$GODOT" --version 2>/dev/null | head -1))"
exec "$GODOT" --path . "$@"
