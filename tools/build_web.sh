#!/usr/bin/env bash
# Check all scripts compile, then export the web build to build/web.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$ROOT/tools/godot/Godot_v4.8-stable_win64_console.exe}"
cd "$ROOT/game"
LOG=$(mktemp)
"$GODOT" --headless --path . --quit-after 30 > "$LOG" 2>&1 || true
if grep -q "SCRIPT ERROR\|Parse Error" "$LOG"; then
  grep -A1 "SCRIPT ERROR" "$LOG" | head -30
  echo "script errors: not exporting"; exit 1
fi
mkdir -p "$ROOT/build/web"
"$GODOT" --headless --path . --export-release "Web" ../build/web/index.html > "$LOG" 2>&1
echo "exported build/web"
