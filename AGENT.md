# AGENT.md — Plunder Tides

- Godot 4.7.2, GL Compatibility, 1280x800 base, landscape, touch-first (iPad/mobile).
- Headless tests: `bash tests/run_all.sh`. Single suite:
  `$HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_x.gd`
- MCP: godot-dev-mcp; bridge autoload is added by `godot_run action=start`, never ship it.
- Leaf modules are pure (no autoloads, no class_name, preload only). See STATUS.md.
- Data files `scripts/data/*.gd`: `func section()`, `func get_defs()`; DB loads them all.
- UI and code comments in English. Player-facing polish matters more than extra features.
