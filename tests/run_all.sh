#!/usr/bin/env bash
# Headless test runner for Plunder Tides. Fails on any suite failure.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-$HOME/godot/Godot_v4.7.2-stable_linux.arm64}"
FAIL=0
for t in tests/test_*.gd; do
	[ -e "$t" ] || continue
	name=$(basename "$t")
	out=$(timeout 300 "$GODOT" --headless --path . --script "$t" 2>&1)
	echo "--- $name"
	echo "$out" | grep -E "RESULT|FAIL |SCRIPT ERROR|Parse Error" | tail -25
	if echo "$out" | grep -qE "SCRIPT ERROR|Parse Error|^FAIL |FAIL "; then FAIL=1; fi
done
if [ "$FAIL" -eq 0 ]; then echo "ALL SUITES OK"; else echo "SUITE FAILURES"; fi
exit "$FAIL"
