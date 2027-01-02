#!/usr/bin/env bash
# Headless test runner for Plunder Tides. Fails on any suite failure.
#
# Each suite runs with its own user:// (XDG_DATA_HOME). The game reads
# user://plunder_save.json at boot and writes it on every day tick, so without this a
# save left by one suite (or by the developer's own playthrough) would load into the
# next one and make the tree order-dependent. The developer's real save is never read
# or overwritten by the suite.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-$HOME/godot/Godot_v4.7.2-stable_linux.arm64}"
RUN_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/pt-suites.XXXXXX")"
trap 'rm -rf "$RUN_ROOT"' EXIT
FAIL=0
for t in tests/test_*.gd; do
	[ -e "$t" ] || continue
	name=$(basename "$t")
	mkdir -p "$RUN_ROOT/$name"
	out=$(XDG_DATA_HOME="$RUN_ROOT/$name" timeout 300 "$GODOT" --headless --path . --script "$t" 2>&1)
	echo "--- $name"
	echo "$out" | grep -E "RESULT|FAIL |SCRIPT ERROR|Parse Error" | tail -25
	if echo "$out" | grep -qE "SCRIPT ERROR|Parse Error|^FAIL |FAIL "; then FAIL=1; fi
done
if [ "$FAIL" -eq 0 ]; then echo "ALL SUITES OK"; else echo "SUITE FAILURES"; fi
exit "$FAIL"
