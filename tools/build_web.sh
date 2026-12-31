#!/usr/bin/env bash
# Build the Web export into www/ (served by tools/web_server.py behind the token gate).
# Strips the dev MCP bridge autoload for the duration of the export only.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-$HOME/godot/Godot_v4.7.2-stable_linux.arm64}"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
rm -rf build
mkdir -p build www
cp project.godot project.godot.webexport
restore() { [ -f project.godot.webexport ] && mv -f project.godot.webexport project.godot; }
trap restore EXIT
sed -i '/^GodotDevBridge=/d' project.godot
"$GODOT" --headless --path . --export-release "Web" build/index.html 2>&1 | grep -vE "^$" | tail -8
restore
trap - EXIT
echo "bridge strings in pck: $(grep -ac 'godot_dev_bridge' build/index.pck || true)"
rm -f www/index.*
cp build/index.html build/index.js build/index.wasm build/index.pck www/
for f in build/index.icon.png build/index.apple-touch-icon.png build/index.png \
         build/index.audio.worklet.js build/index.audio.position.worklet.js; do
  [ -f "$f" ] && cp "$f" www/
done
echo "--- www/"
ls -la www/
echo "pck sha256: $(sha256sum www/index.pck | cut -d' ' -f1)"
