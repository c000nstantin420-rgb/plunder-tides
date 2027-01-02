extends SceneTree
## Title wiring (playtest 2, B1): the entry point is part of the game, not a panel.
##
## These are the tests that were impossible while the title menu existed but was never
## wired: the game booted straight into a fresh sea and a save on disk was ignored.
## Everything here drives the real main.tscn through the same paths a player uses —
## the title's own `picked` signal (and its keyboard), main's `_physics_process`, the
## settings panel's own `close()`, the day tick, the port transition and the quit save.
##
## Run: godot --headless --path . --script tests/test_title_wiring.gd

const DT: float = 0.1
const START_GOLD := 60.0
const START_DAY := 1.0

var passes: int = 0
var fails: int = 0
var main = null
var game = null
var _save_stash: PackedByteArray = PackedByteArray()
var _save_stashed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol


func _save_path() -> String:
	return String((root.get_node("Game") as Node).SAVE_PATH)


func _remove_save() -> void:
	var path: String = _save_path()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _read_save() -> Dictionary:
	var SaveAutoload = root.get_node_or_null("Save")
	if SaveAutoload == null:
		return {}
	return SaveAutoload.read_json(_save_path())


func _stash_save() -> void:
	var path: String = _save_path()
	_save_stashed = FileAccess.file_exists(path)
	if _save_stashed:
		_save_stash = FileAccess.get_file_as_bytes(path)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _restore_save() -> void:
	var path: String = _save_path()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if _save_stashed:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(_save_stash)
			f.close()


## Boot the real scene the way the game does, with the title menu alive.
func _boot() -> void:
	if main != null and is_instance_valid(main):
		main.queue_free()
		await process_frame
		await process_frame
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	game = root.get_node("Game")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)


## Write a save straight to disk, without a running scene (the same bytes Game writes).
func _write_save(gold: float, day: float, ship: Dictionary = {}) -> void:
	var g = root.get_node("Game")
	g.new_game(1337)
	g.player["gold"] = gold
	g.day = day
	if not ship.is_empty():
		g.player["ship"] = ship
	g.save_game()


## A spot with water under it, near `from`.
func _open_water_near(from: Vector2) -> Vector2:
	for r in [60.0, 120.0, 200.0]:
		for i in 16:
			var a: float = TAU * float(i) / 16.0
			var p: Vector2 = from + Vector2(cos(a), sin(a)) * r
			if main.world == null or not main.world.is_land(p.x, p.y):
				return p
	return from


# --------------------------------------------------------------------------- run

func _run() -> void:
	_stash_save()
	await _check_boot_no_save()
	await _check_sailing_is_dead_at_the_title()
	await _check_boot_with_save()
	await _check_continue_restores_ship()
	await _check_new_voyage()
	await _check_settings_round_trip()
	await _check_checkpoints()
	await _check_keyboard()
	_restore_save()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# --------------------------------------------------------------------------- boot

func _check_boot_no_save() -> void:
	_remove_save()
	await _boot()
	ok(main.title_menu != null and is_instance_valid(main.title_menu),
		"main.title_menu exists (the name the onboarding probe reads)")
	ok(main.title_menu.is_open(), "boot shows the title with no save on disk")
	var st: Dictionary = main.title_menu.state()
	ok(bool(st["open"]) and bool(st["visible"]), "the title state says open and visible")
	ok((st["ids"] as Array) == ["new", "settings", "quit"],
		"no save: NEW / SETTINGS / QUIT and no CONTINUE row", str(st["ids"]))
	ok(not bool(st["has_save"]), "the title knows there is no save")
	ok(not FileAccess.file_exists(_save_path()), "booting the menu writes no save")
	ok(not bool(main._loaded_save), "_loaded_save is false without a save")
	ok(near(float(game.player.get("gold", 0.0)), START_GOLD),
		"a fresh captain at 60 gold waits behind the title",
		"%.0f" % float(game.player.get("gold", 0.0)))
	ok(not main.hud.onboarding_open(), "onboarding is not open before the pick")
	ok(not main.tutorial_screen.is_open(), "the mission card is not up before the pick")
	ok(not bool(main._voyage_started), "the voyage has not started")
	var mods: Dictionary = main.hud.onboarding.modal_rects()
	ok(mods.has("title"), "the onboarding modal probe sees main.title_menu as a modal")
	ok(main.title_menu.is_open() and main.hud.onboarding_open() == false,
		"the title stays the only thing on screen before the pick")


func _check_sailing_is_dead_at_the_title() -> void:
	var p0: Vector2 = main.sim.ship.pos
	var t0: float = main.world_time
	main.hud.joy_vec = Vector2(0.0, -1.0)   # a held throttle, exactly what the stick sets
	for i in 30:
		main._physics_process(DT)
	ok(main.sim.ship.pos.distance_to(p0) < 0.001,
		"a held throttle does not move the ship while the title is open",
		"%.3f m" % main.sim.ship.pos.distance_to(p0))
	ok(near(float(main.sim.ship.speed), 0.0, 0.001), "and she keeps no way on",
		"%.3f m/s" % float(main.sim.ship.speed))
	ok(near(main.world_time, t0, 0.001), "the clock does not tick under the title",
		"%.3f -> %.3f" % [t0, main.world_time])
	ok(near(float(game.day), START_DAY, 0.0001), "the day does not advance either",
		"%.4f" % float(game.day))
	ok(not FileAccess.file_exists(_save_path()), "the frozen frames write no save")
	main.hud.joy_vec = Vector2.ZERO
	# The hull is alive: after the pick the same throttle really puts her under way, so
	# the dead input above is the title and not a broken simulation.
	main.title_menu.pick("new")
	await process_frame
	ok(not main.title_menu.is_open(), "picking NEW closes the title")
	var p1: Vector2 = main.sim.ship.pos
	main.hud.joy_vec = Vector2(0.0, -1.0)
	for i in 60:
		main._physics_process(DT)
	ok(main.sim.ship.pos.distance_to(p1) > 0.1,
		"after the pick the same held throttle puts her under way",
		"%.2f m" % main.sim.ship.pos.distance_to(p1))
	ok(float(main.sim.ship.speed) > 0.1, "and she has way on",
		"%.2f m/s" % float(main.sim.ship.speed))
	main.hud.joy_vec = Vector2.ZERO


func _check_boot_with_save() -> void:
	_write_save(999.0, 7.5)
	ok(FileAccess.file_exists(_save_path()), "a 999 gold save is on disk before boot")
	await _boot()
	ok(bool(main._loaded_save), "boot read the save")
	var st: Dictionary = main.title_menu.state()
	ok((st["ids"] as Array) == ["continue", "new", "settings", "quit"],
		"a save adds the CONTINUE row", str(st["ids"]))
	ok(bool(st["has_save"]), "the title says a save exists")
	var sv: Dictionary = st["save"]
	ok(near(float(sv.get("gold", 0.0)), 999.0), "the summary shows 999 gold", str(sv))
	ok(near(float(sv.get("day", 0.0)), 7.5), "and day 7.5", str(sv))
	ok(String(sv.get("line", "")).find("999") != -1,
		"the one-line summary names the purse", String(sv.get("line", "")))
	ok(near(float(game.player.get("gold", 0.0)), 999.0),
		"the restored player holds 999 gold before the pick",
		"%.0f" % float(game.player.get("gold", 0.0)))
	ok(near(game.day, 7.5), "and the restored day", "%.2f" % game.day)
	ok(main.title_menu.pick("continue"), "CONTINUE is a live row")
	ok(not main.title_menu.is_open(), "CONTINUE hides the title")
	var hs: Dictionary = main.hud_state()
	ok(near(float(hs.get("gold", 0.0)), 999.0),
		"the first frame after CONTINUE shows 999 gold", str(hs.get("gold")))
	ok(bool(main._voyage_started), "the voyage has started")
	ok(main.hud.onboarding_open(), "onboarding opens for a captain who has never seen it")


func _check_continue_restores_ship() -> void:
	# A voyage in progress: 777 gold, day 4.25, a scuffed hull, 60 m off the berth.
	_remove_save()
	await _boot()
	main.title_menu.pick("new")
	await process_frame
	var spot: Vector2 = _open_water_near(main.sim.ship.pos)
	main.sim.ship.pos = spot
	main.sim.ship["hull"] = 33.0
	game.player["gold"] = 777.0
	game.day = 4.25
	main.save_checkpoint()
	ok(FileAccess.file_exists(_save_path()), "the checkpoint wrote a save")
	await _boot()
	var st: Dictionary = main.title_menu.state()
	var sv: Dictionary = st["save"]
	ok(near(float(sv.get("gold", 0.0)), 777.0), "the summary reads back 777 gold", str(sv))
	ok(near(float(sv.get("hull", 0.0)), 33.0), "and the scuffed hull 33", str(sv))
	ok(near(float(sv.get("day", 0.0)), 4.25), "and day 4.25", str(sv))
	ok(main.title_menu.pick("continue"), "CONTINUE is offered")
	ok(near(float(game.player.get("gold", 0.0)), 777.0), "the purse is 777 after the pick",
		"%.0f" % float(game.player.get("gold", 0.0)))
	ok(near(float(main.sim.ship.hull), 33.0), "the live hull is the restored 33",
		"%.1f" % float(main.sim.ship.hull))
	ok(main.sim.ship.pos.distance_to(spot) < 1.0, "and she is back at the saved berth",
		"%.1f m off" % main.sim.ship.pos.distance_to(spot))
	ok(String(main.sim.ship.get("def_id", "")) == "skiff", "on the saved hull class",
		String(main.sim.ship.get("def_id", "")))
	ok(near(float(main.hud_state().get("gold", 0.0)), 777.0), "the HUD shows 777 first frame")


func _check_new_voyage() -> void:
	# A save on disk, a player who picks NEW VOYAGE: the save goes, the captain is fresh,
	# and nothing is written back (NEW must not save).
	ok(FileAccess.file_exists(_save_path()), "a save is on disk before NEW VOYAGE")
	await _boot()
	ok(main.title_menu.pick("new"), "NEW VOYAGE is a live row")
	ok(not main.title_menu.is_open(), "NEW VOYAGE hides the title")
	ok(near(float(game.player.get("gold", 0.0)), START_GOLD),
		"a new voyage starts at 60 gold", "%.0f" % float(game.player.get("gold", 0.0)))
	ok(near(game.day, START_DAY, 0.0001), "and day 1", "%.2f" % game.day)
	ok(not FileAccess.file_exists(_save_path()), "NEW VOYAGE wipes the save and does not write one")
	ok(bool(main._voyage_started), "the voyage has started")
	ok((main.sim.ship.get("crew", []) as Array).size() == 3, "with three hands signed on",
		"%d" % (main.sim.ship.get("crew", []) as Array).size())
	var node = main.sim.ship.get("node", null)
	ok(node != null and is_instance_valid(node) and (node is Node3D),
		"the new captain's hull is a real PlayerShip in the tree")
	var hulls: int = 0
	for c in main.get_children():
		if String(c.name) == "PlayerShip":
			hulls += 1
	ok(hulls == 1, "and there is exactly one of them", "%d" % hulls)
	ok(main.hud.onboarding_open(), "onboarding opens after NEW VOYAGE too")


func _check_settings_round_trip() -> void:
	_remove_save()
	await _boot()
	ok(main.title_menu.pick("settings"), "SETTINGS is a live row")
	ok(main.settings_screen.is_open(), "the settings panel opens")
	ok(not main.title_menu.is_open(), "and the title steps aside")
	ok(not bool(main._voyage_started), "no voyage has started yet")
	# The sea is frozen behind the settings panel too, and the mission card stays down.
	var p0: Vector2 = main.sim.ship.pos
	main.hud.joy_vec = Vector2(0.0, -1.0)
	for i in 10:
		main._physics_process(DT)
	ok(main.sim.ship.pos.distance_to(p0) < 0.001,
		"the sea stays frozen while the title's settings panel is open",
		"%.3f m" % main.sim.ship.pos.distance_to(p0))
	ok(not main.tutorial_screen.is_open(), "and the mission card does not open behind it")
	main.hud.joy_vec = Vector2.ZERO
	main.settings_screen.set_value("zoom", 1.3)
	main.settings_screen.press("close")
	await _frames(3)
	ok(not main.settings_screen.is_open(), "closing the panel leaves settings")
	ok(main.title_menu.is_open(), "and the title comes back")
	ok(not FileAccess.file_exists(_save_path()), "the round trip wrote no save")
	ok((main.title_menu.state()["ids"] as Array) == ["new", "settings", "quit"],
		"the menu is back on its no-save rows", str(main.title_menu.state()["ids"]))
	ok(not bool(main._voyage_started), "and the voyage is still not started")
	ok(String(main.title_menu.state()["selected"]) == "new", "the selection is reset to the first row")
	ok(main.title_menu.pick("new"), "and a voyage can still be started from it")
	ok(not main.title_menu.is_open(), "which closes the title for good")
	ok(bool(main._voyage_started), "the voyage starts only now")


func _check_checkpoints() -> void:
	# quit from the entry point writes nothing
	_remove_save()
	await _boot()
	main.save_on_quit()
	ok(not FileAccess.file_exists(_save_path()), "quitting from the title writes no save")
	main.title_menu.pick("new")
	await process_frame
	# day tick
	game.player["gold"] = 500.0
	main._day_t = 59.9
	main._tick_days(0.2)
	ok(game.day > START_DAY, "the day tick moves the day", "%.3f" % game.day)
	ok(FileAccess.file_exists(_save_path()), "the day tick writes a save")
	var d: Dictionary = _read_save()
	ok(near(float((d.get("player", {}) as Dictionary).get("gold", 0.0)), 500.0),
		"and the save carries the purse", str((d.get("player", {}) as Dictionary).get("gold", 0.0)))
	var txt: String = FileAccess.get_file_as_string(_save_path())
	ok(txt.find("Node3D") == -1, "the save carries no live node reference")
	ok(txt.find("\"built\"") == -1, "and no mesh dump")
	# leaving a port
	game.player["gold"] = 432.0
	var port: Dictionary = {}
	for p in main.ports:
		if not (p as Dictionary).get("pos", Vector2.ZERO) == Vector2.ZERO:
			port = p
			break
	ok(not port.is_empty(), "a port exists to leave")
	main.sim.ship.pos = (port["pos"] as Vector2) + Vector2(10.0, 0.0)
	main._dock_logic()
	ok(not main._near_port.is_empty(), "the ship is in the port")
	main.sim.ship.pos = (port["pos"] as Vector2) + Vector2(600.0, 600.0)
	main._dock_logic()
	ok(main._near_port.is_empty(), "and then out of it")
	var d2: Dictionary = _read_save()
	ok(near(float((d2.get("player", {}) as Dictionary).get("gold", 0.0)), 432.0),
		"leaving the port writes the checkpoint",
		str((d2.get("player", {}) as Dictionary).get("gold", 0.0)))
	# quit during a voyage
	game.player["gold"] = 654.0
	main.save_on_quit()
	var d3: Dictionary = _read_save()
	ok(near(float((d3.get("player", {}) as Dictionary).get("gold", 0.0)), 654.0),
		"quitting a started voyage writes the checkpoint",
		str((d3.get("player", {}) as Dictionary).get("gold", 0.0)))


func _check_keyboard() -> void:
	_remove_save()
	await _boot()
	var st: Dictionary = main.title_menu.state()
	ok(String(st["selected"]) == "new", "the first row is selected for the keyboard")
	_key(KEY_DOWN)
	await _frames(2)
	ok(String(main.title_menu.state()["selected"]) == "settings",
		"DOWN moves the selection to SETTINGS", String(main.title_menu.state()["selected"]))
	_key(KEY_DOWN)
	await _frames(2)
	ok(String(main.title_menu.state()["selected"]) == "quit",
		"DOWN moves on to QUIT", String(main.title_menu.state()["selected"]))
	_key(KEY_UP)
	await _frames(2)
	ok(String(main.title_menu.state()["selected"]) == "settings",
		"UP moves back to SETTINGS", String(main.title_menu.state()["selected"]))
	_key(KEY_UP)
	await _frames(2)
	ok(String(main.title_menu.state()["selected"]) == "new",
		"UP moves back to NEW VOYAGE", String(main.title_menu.state()["selected"]))
	# ESC is not a way out: this is the entry point.
	_key(KEY_ESCAPE)
	await _frames(2)
	ok(main.title_menu.is_open(), "ESC does not close the entry point")
	_key(KEY_ENTER)
	await _frames(3)
	ok(not main.title_menu.is_open(), "ENTER confirms the selected row")
	ok(near(float(game.player.get("gold", 0.0)), START_GOLD),
		"and it was NEW VOYAGE: 60 gold", "%.0f" % float(game.player.get("gold", 0.0)))
	ok(bool(main._voyage_started), "the voyage started from the keyboard")
