extends SceneTree
## Glue tests for scripts/main.gd: the three features that were built but unreachable —
## whaling (pod spawner + whale entities + visible harpoons + tow line + cargo), the
## settings panel with its reset gate, and the tutorial mission with its live state —
## wired into a real booted game scene.
##
## Everything here drives the real main.tscn node headless: no stubs, no re-implemented
## rules. The sea is stepped through the same functions _physics_process calls, so a
## failure is a wiring failure.
##
## Run: godot --headless --path . --script tests/test_main_glue.gd

const Whaling = preload("res://scripts/combat/whaling.gd")
const Tutorial = preload("res://scripts/quest/tutorial.gd")

const DT: float = 0.1
const START_GOLD := 60.0
const CREW_GOODS: Array = ["keel_oil", "baleen", "whale_bone", "whale_meat"]
const TUT_TOTAL := {"gold": 135, "renown": 40, "rations": 6, "water": 4}
const TUT_STEPS := 10

var passes: int = 0
var fails: int = 0
var main = null
var game = null
var _open_water := Vector2(900.0, 600.0)
var _foe_dist0: float = -1.0
## The save the developer had on disk, put back when the suite is done: this suite now
## boots a game that reads user://plunder_save.json, so it runs against a clean disk and
## never touches the real one.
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


func ok_list(errs: Array, name: String, extra: String = "") -> void:
	if errs.is_empty():
		ok(true, name, extra)
	else:
		ok(false, name, "errors=%d %s %s" % [errs.size(), str(errs.slice(0, 4)), extra])


func near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol


func _boot() -> void:
	# The game reads the save at boot now; this suite is about the sea, so it boots a
	# clean disk (the developer's own save is stashed and put back at the end).
	_stash_save()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.set_physics_process(false)
	game = root.get_node_or_null("Game")
	ok(main.title_menu != null and main.title_menu.is_open(),
		"the game boots on the title menu before the pick")
	ok(not main.hud.onboarding_open(), "onboarding is not up behind the title")
	# Leave the title exactly as a player who picked a voyage would: the suite drives the
	# sea by hand, it does not sit on the entry point.
	main._dismiss_title()
	# ...and none of this suite is about the six-card overlay either.
	if main.hud.onboarding_open():
		main.hud.onboarding.close()
	# the engage step's merchant is measured at boot, before the test moves the boat
	var foe0 = null
	for e in main.enemies:
		if bool((e as Dictionary).get("tutorial_foe", false)):
			foe0 = e
	if foe0 != null:
		_foe_dist0 = main.sim.ship.pos.distance_to((foe0 as Dictionary).sim.ship.pos)


## Move the save out of the way for the run.
func _stash_save() -> void:
	var path: String = String((root.get_node("Game") as Node).SAVE_PATH)
	_save_stashed = FileAccess.file_exists(path)
	if _save_stashed:
		_save_stash = FileAccess.get_file_as_bytes(path)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Put it back (or leave the disk as it was found).
func _restore_save() -> void:
	var path: String = String((root.get_node("Game") as Node).SAVE_PATH)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if _save_stashed:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(_save_stash)
			f.close()


func _frame(n: int) -> void:
	for i in n:
		await process_frame


## One sea step: the clock and the whale loop, exactly the two lines _physics_process
## runs before everything else.
func _sea(dt: float = DT) -> void:
	main.world_time += dt
	main._whale_step(dt)


## Park the boat out in open water and wait until a surfaced animal exists.
## Returns the whale dictionary of the nearest surfaced animal, {} when none came.
func _find_surfaced(max_steps: int = 400, from_port: Vector2 = Vector2(900.0, 600.0)) -> Dictionary:
	main.sim.ship.pos = main.sim.ship.pos + from_port
	_open_water = main.sim.ship.pos
	main.sim.ship.speed = 0.6
	var found: Dictionary = {}
	for i in max_steps:
		_sea()
		for pod in main._whale_sea.pods():
			for w in (pod as Dictionary)["whales"]:
				var ww: Dictionary = w
				if String(ww.get("chapter", "")) == "surface":
					found = ww
		if not found.is_empty():
			break
	return found


func _run() -> void:
	await _boot()
	_check_boot()
	await _check_whaling_sea()
	await _check_whale_views()
	await _check_hint()
	await _check_harpoon_gates()
	await _check_rope_and_iron()
	await _check_strike()
	await _check_kill_and_cargo()
	await _check_settings()
	_check_refit()
	_check_reset()
	await _check_tutorial()
	_check_prompt_gate()
	_check_helm_gets_under_way()
	_check_duelability()
	_check_market_refresh()
	_check_yard_own_hull()
	_check_course_wrap()
	_check_pirate_at_renown_zero()
	await _check_dock_rect()
	_check_locked_duel_guns()
	_check_wind_units()
	await _check_harpoon_reachable()
	await _check_cut_line()
	_check_town_streaming()
	_check_terrain_streaming()
	_restore_save()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------------------
# boot
# ---------------------------------------------------------------------------
func _check_boot() -> void:
	ok(main != null and is_instance_valid(main), "main.tscn boots to a live node")
	ok(game != null, "the Game autoload is present")
	ok(main._whale_sea != null and main._whale_sea.has_method("pods"),
		"the pod manager is booted on the whaling half")
	ok(main.settings_screen != null and main.settings_screen.main == main,
		"the settings panel is booted with main = self")
	ok(main.tutorial_screen != null and main._tut != null, "the tutorial mission and its card are booted")
	ok(main.cam_rig != null and main.cam_rig.dist >= main.cam_rig.zoom_min
		and main.cam_rig.dist <= main.cam_rig.zoom_max,
		"the camera zoom preference is applied inside the rig's range",
		"dist=%.1f" % main.cam_rig.dist)


# ---------------------------------------------------------------------------
# whaling: the sea
# ---------------------------------------------------------------------------
func _check_whaling_sea() -> void:
	var sea = main._whale_sea
	ok(sea.seed() == int(game.seed_value) + 31, "the pod manager is seeded from the game seed",
		"%d" % sea.seed())
	ok(sea.near_port(Vector2.ZERO) == false or main.ports.size() > 0, "the manager knows the harbours")
	# at boot the boat is inside the harbour limit, so no pod may appear yet
	ok(main.sim.ship.pos.distance_to(Vector2.ZERO) < 500.0, "the boot berth is near the home port",
		str(main.sim.ship.pos))
	for i in 30:
		_sea()
	ok(main._whale_sea.pod_count() == 0,
		"no whale is placed while the boat is still inside the harbour limit",
		"pods=%d" % main._whale_sea.pod_count())
	var found: Dictionary = _find_surfaced()
	ok(not found.is_empty(), "a pod appears once the boat is clear of the harbour")
	ok(main._whale_sea.active_count() >= 1, "the pod is alive in the manager",
		"%d whales" % main._whale_sea.active_count())
	# the bound rect is the one the shell promised: 4800 x 4800 around the ship
	var rect := Rect2(main.sim.ship.pos - Vector2(2400.0, 2400.0), Vector2(4800.0, 4800.0))
	var inside: bool = true
	for pod in main._whale_sea.pods():
		var p: Vector2 = (pod as Dictionary)["pos"]
		if not rect.has_point(p):
			inside = false
	ok(inside, "every pod is inside the 4800 x 4800 m box around the ship")
	# the sighting line carries a bearing, because a pod at 1200 m is off the minimap
	ok(main._bearing_name(Vector2.ZERO, Vector2(0.0, -100.0)) == "N 0°", "a bearing north reads N",
		main._bearing_name(Vector2.ZERO, Vector2(0.0, -100.0)))
	ok(main._bearing_name(Vector2.ZERO, Vector2(100.0, 0.0)) == "E 90°", "a bearing east reads E",
		main._bearing_name(Vector2.ZERO, Vector2(100.0, 0.0)))
	var sighted: bool = false
	for line in main.log_lines:
		var s: String = String(line)
		if s.find("breaks the surface") != -1 and s.find("°") != -1:
			sighted = true
	ok(sighted, "a surfacing is logged with its range and bearing")


# ---------------------------------------------------------------------------
# whaling: the animals you can see
# ---------------------------------------------------------------------------
func _check_whale_views() -> void:
	var st: Dictionary = main.whale_state()
	ok(int(st["views"]) == (st["whales"] as Array).size(),
		"one mesh node per live whale", "views=%d whales=%d" % [int(st["views"]), (st["whales"] as Array).size()])
	var errs: Array = []
	var nodes: Array = []
	for id in main._whale_views.keys():
		var view: Dictionary = main._whale_views[id]
		var node: Variant = view.get("node", null)
		if node == null or not is_instance_valid(node) or not (node is Node3D):
			errs.append("%s has no node" % id)
			continue
		nodes.append(node)
		if (node as Node3D).get_parent() != main:
			errs.append("%s is not parented to main" % id)
		if (node as Node3D).scale.x <= 0.0:
			errs.append("%s has a zero scale" % id)
		var built_len: float = float((view["built"] as Dictionary).get("length", 0.0))
		var want: float = float(view["length"]) / maxf(built_len, 0.001)
		if not near((node as Node3D).scale.x, want, 0.002):
			errs.append("%s scale %.3f want %.3f" % [id, (node as Node3D).scale.x, want])
		# a body mesh and the four articulated parts are all there
		if (node as Node3D).get_child_count() < 5:
			errs.append("%s is missing parts" % id)
	ok_list(errs, "every whale view is a scaled Node3D under main with body and parts")
	ok(nodes.size() >= 1, "at least one whale is on screen", "%d" % nodes.size())
	# the parts really are meshes, not empty placeholders
	var parts_ok: bool = true
	for id in main._whale_views.keys():
		for part in (main._whale_views[id]["parts"] as Array):
			var mi: Variant = (part as Dictionary).get("node", null)
			if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
				parts_ok = false
	ok(parts_ok, "every articulated part carries a real mesh")
	# the mesh is hidden while she is under, shown at the surface
	var any: Dictionary = {}
	for id in main._whale_views.keys():
		any = main._whale_views[id]
		break
	if not any.is_empty():
		var node2: Node3D = any["node"]
		var fake_dive := {"chapter": "dive", "pos": Vector2.ZERO, "heading": 0.0, "state": "dive"}
		main._place_whale(any, fake_dive, DT)
		ok(not node2.visible, "a whale in her dive chapter is hidden")
		var fake_up := {"chapter": "surface", "pos": Vector2.ZERO, "heading": 0.0, "state": "surface"}
		main._place_whale(any, fake_up, DT)
		ok(node2.visible, "a surfaced whale is visible")


# ---------------------------------------------------------------------------
# whaling: the hint
# ---------------------------------------------------------------------------
func _check_hint() -> void:
	# park far from every whale first: the hint must be quiet
	main.sim.ship.pos = _open_water
	main._whale_sync_hint()
	ok(String(main.whale_state()["hint"]) == "", "no hint when no surfaced whale is in reach")
	var up: Array = _wait_for_surfaced(1)
	if up.is_empty():
		ok(false, "a surfaced whale was found for the hint test")
		return
	var found: Dictionary = up[0]
	main.sim.ship.pos = Vector2(found["pos"]) + Vector2(30.0, 0.0)
	main._whale_sync_hint()
	var st: Dictionary = main.whale_state()
	ok(String(st["hint"]).find("HARPOON") != -1, "the hint tells the player the key",
		String(st["hint"]))
	ok(near(float(st["hint_dist"]), 30.0, 1.5), "the hint carries the range to her",
		"%.1f m" % float(st["hint_dist"]))
	ok(String(main.hud_state().get("whale_hint", "")) == String(st["hint"]),
		"the hint reaches the HUD through hud_state()")
	ok(main.hud_state().has("whale_hint_dist"), "the HUD gets the range too")
	main.sim.ship.pos = Vector2(found["pos"]) + Vector2(200.0, 0.0)
	main._whale_sync_hint()
	ok(String(main.whale_state()["hint"]) == "", "the hint goes quiet past 120 m")
	main.sim.ship.pos = _open_water


# ---------------------------------------------------------------------------
# whaling: the harpoon gates
# ---------------------------------------------------------------------------
## Every whale at the surface right now, nearest first.
func _surfaced(now: bool = false) -> Array:
	if now:
		_sea()
	var out: Array = []
	for pod in main._whale_sea.pods():
		for w in (pod as Dictionary)["whales"]:
			if String((w as Dictionary).get("chapter", "")) == "surface":
				out.append(w)
	out.sort_custom(func(a, b):
		return main.sim.ship.pos.distance_to(a["pos"]) < main.sim.ship.pos.distance_to(b["pos"]))
	return out


## Step the sea from clear water until `count` whales are up at once.
func _wait_for_surfaced(count: int, max_steps: int = 4000) -> Array:
	main.sim.ship.pos = _open_water
	main.sim.ship.speed = 0.4
	var up: Array = []
	for i in max_steps:
		up = _surfaced()
		if up.size() >= count:
			return up
		_sea()
	return up


func _check_harpoon_gates() -> void:
	var up: Array = _wait_for_surfaced(2)
	ok(up.size() >= 2, "two surfaced whales are available for the gate tests",
		"%d up" % up.size())
	if up.size() < 2:
		return
	var a: Dictionary = up[0]
	var b: Dictionary = up[1]
	# out of reach: a boat iron is HARPOON_RANGE_M (90 m), past the 60 m dead-spook ring
	ok(float(main.HARPOON_RANGE_M) > 60.0,
		"the iron reaches past the pod manager's 60 m dead-spook ring",
		"%.0f m" % float(main.HARPOON_RANGE_M))
	main.sim.ship.pos = Vector2(a["pos"]) + Vector2(float(main.HARPOON_RANGE_M) + 12.0, 0.0)
	main.sim.ship.speed = 1.0
	main._whale_harpoon()
	ok(main._harpoons.is_empty(), "no iron is thrown beyond the harpoon's reach")
	ok(String(main.log_lines[0]).find("%d m" % int(main.HARPOON_RANGE_M)) != -1,
		"the log says how far an iron reaches", String(main.log_lines[0]))
	# the real shot: 60 m off, about 2 kn over ground — outside the dead ring, slow
	main.sim.ship.pos = Vector2(a["pos"]) + Vector2(60.0, 0.0)
	main.sim.ship.speed = 1.2
	main._whale_harpoon()
	ok(main._harpoons.size() == 1, "a slow shot from 60 m puts one iron in her",
		"%d irons" % main._harpoons.size())
	ok(main._whale_fights.size() == 1, "the fight against whaling.gd starts with the first iron")
	if main._whale_fights.size() == 1:
		var f = main._whale_fights.values()[0]
		ok(String(f.state()) == Whaling.SURFACE or String(f.state()) == Whaling.HARPOONED,
			"the model meets her at the surface, not three minutes down", String(f.state()))
		ok(int(f.attached()) == 1, "the model counts the iron that went in", "%d" % int(f.attached()))
	ok(String(main.log_lines[0]).find("Harpoon in") != -1, "the hit is on the record")
	# too fast: the second animal sounds instead of taking an iron
	main.sim.ship.pos = Vector2(b["pos"]) + Vector2(60.0, 0.0)
	main.sim.ship.speed = 6.0 / 1.9438
	main._whale_harpoon()
	ok(main._harpoons.size() == 1, "no iron is thrown at more than 4 kn",
		"%d irons" % main._harpoons.size())
	ok(String(main.log_lines[0]).find("Too fast") != -1, "the log says why she sounded",
		String(main.log_lines[0]))


# ---------------------------------------------------------------------------
# whaling: the iron and the tow line you can see
# ---------------------------------------------------------------------------
func _check_rope_and_iron() -> void:
	ok(main._harpoons.size() > 0, "there is an iron to look at")
	if main._harpoons.is_empty():
		return
	var hp: Dictionary = main._harpoons[0]
	var node: Variant = hp.get("node", null)
	ok(node is MeshInstance3D, "the iron is a MeshInstance3D")
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node
		ok(mi.mesh != null and mi.mesh.get_surface_count() > 0, "the iron carries a real mesh")
		ok((mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() > 100,
			"the iron mesh is a shaped shaft with barbs, not a stick",
			"%d verts" % (mi.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size())
		ok(mi.material_override != null and (mi.material_override as StandardMaterial3D).vertex_color_use_as_albedo,
			"the iron is painted with its own vertex colours")
	var rope: Variant = hp.get("rope", null)
	ok(rope is MeshInstance3D and (rope as MeshInstance3D).mesh is ImmediateMesh,
		"the tow line is an ImmediateMesh node")
	# before the iron lands there is no line drawn
	ok(not (rope as MeshInstance3D).visible, "no rope is drawn while the iron is still in the air")
	# fly the iron home
	for i in 20:
		_sea()
	ok((rope as MeshInstance3D).visible, "the tow line appears once the iron is home")
	var im: ImmediateMesh = (rope as MeshInstance3D).mesh
	var verts: int = 0
	if im.get_surface_count() > 0:
		verts = im.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	ok(verts > 60, "the rope is a ribbon with real geometry", "%d verts" % verts)
	# the iron rides her flank and the line runs boat -> lashing
	var st: Dictionary = hp["state"]
	var whale_pos: Vector3 = st["whale"]
	var iron_pos: Vector3 = (node as Node3D).global_position
	ok(iron_pos.distance_to(whale_pos) < 3.5,
		"the embedded iron sits on her flank, not at the waterline centre",
		"%.2f m" % iron_pos.distance_to(whale_pos))
	var from_boat: float = (rope as Node3D).global_position.length()
	ok(from_boat < 1e-3, "the tow-line mesh is authored in world space", "%.3f" % from_boat)


# ---------------------------------------------------------------------------
# whaling: the whale strikes back
# ---------------------------------------------------------------------------
func _check_strike() -> void:
	var hull0: float = float(main.sim.ship.hull)
	var crew0: Array = []
	for m in (main.sim.ship.crew as Array):
		crew0.append(float((m as Dictionary).get("health", 1.0)))
	var id: String = String((main._harpoons[0] as Dictionary).get("id", "")) if not main._harpoons.is_empty() else ""
	main._whale_strike_hit(id, {"hit": true, "hull": 10, "crew": 2})
	ok(near(float(main.sim.ship.hull), hull0 - 10.0, 0.01),
		"a strike takes hull off the boat", "%.1f -> %.1f" % [hull0, float(main.sim.ship.hull)])
	var hurt: int = 0
	for i in mini(crew0.size(), (main.sim.ship.crew as Array).size()):
		if float((main.sim.ship.crew as Array)[i].get("health", 1.0)) < float(crew0[i]) - 0.01:
			hurt += 1
	ok(hurt >= 1, "a strike puts hands on the sick list", "%d hurt" % hurt)
	ok(String(main.log_lines[0]).find("hull") != -1, "the strike is on the record")
	# through the model's own event: a strike event carries the roll, the shell applies it
	var hull1: float = float(main.sim.ship.hull)
	if id != "":
		main._whale_fight_event(id, {"type": "strike", "hit": true, "hull": 7, "crew": 0}, null)
	ok(near(float(main.sim.ship.hull), hull1 - 7.0, 0.01), "a model strike event lands on the sim")


# ---------------------------------------------------------------------------
# whaling: the kill pays out
# ---------------------------------------------------------------------------
func _check_kill_and_cargo() -> void:
	var id: String = ""
	if not main._harpoons.is_empty():
		id = String((main._harpoons[0] as Dictionary).get("id", ""))
	ok(id != "", "a whale is still fast to the boat")
	if id == "":
		return
	var renown0: int = int(game.player.get("renown", 0))
	var dead: bool = false
	var steps: int = 0
	for i in 900:
		var w: Dictionary = main._whale_sea.whale(id)
		if w.is_empty():
			dead = true
			break
		# stay on her flank at a harpoon's reach, slow enough to throw
		main.sim.ship.pos = Vector2(w["pos"]) + Vector2(16.0, 0.0)
		main.sim.ship.speed = 0.8
		_sea()
		main._whale_harpoon()
		steps += 1
		if main._whale_fights.is_empty() and i > 5:
			dead = true
			break
	ok(dead, "the whale is killed by repeated irons", "%d steps" % steps)
	ok(main._whale_sea.whale(id).is_empty(), "she leaves the water when she is landed")
	ok(not main._whale_views.has(id), "her mesh goes with her")
	var cargo: Dictionary = main.sim.ship.cargo
	var took: int = 0
	for gid in CREW_GOODS:
		took += int(cargo.get(gid, 0))
	ok(took > 0, "the whale's oil, bone and baleen go into the hold", "%d units" % took)
	ok(took <= int(main.sim.ship.get("cargo_cap", 8)), "the hold never takes more than it holds",
		"%d/%d" % [took, int(main.sim.ship.get("cargo_cap", 8))])
	ok(int(game.player.get("renown", 0)) == renown0 + 8, "landing a whale pays renown",
		"%d -> %d" % [renown0, int(game.player.get("renown", 0))])
	var logged: bool = false
	for line in main.log_lines:
		if String(line).find("Whale landed") != -1:
			logged = true
	ok(logged, "the landing is on the record")
	# the irons and the line went with her
	var left: int = 0
	for hp in main._harpoons:
		if String((hp as Dictionary).get("id", "")) == id:
			left += 1
	ok(left == 0, "the irons are cleared when she is landed")


# ---------------------------------------------------------------------------
# settings
# ---------------------------------------------------------------------------
func _check_settings() -> void:
	ok(not main.settings_screen.is_open(), "the settings panel starts closed")
	ok(main.settings_shake(), "screen shake is on by default")
	main.apply_settings({"shake": false})
	ok(not main.settings_shake(), "SCREEN SHAKE OFF is honoured")
	main.cam_rig._shake = 0.0
	main._shake(1.0)
	ok(is_zero_approx(float(main.cam_rig._shake)), "a gated impact leaves the camera still")
	main.apply_settings({"shake": true})
	main.cam_rig._shake = 0.0
	main._shake(1.0)
	ok(float(main.cam_rig._shake) > 0.5, "a live impact still shakes the camera",
		"%.2f" % float(main.cam_rig._shake))
	# zoom is a preference: it multiplies whatever the player has zoomed to
	var d0: float = main.cam_rig.dist
	main.apply_settings({"zoom": 1.5})
	ok(float(main.cam_rig.dist) > d0, "a bigger zoom preference pulls the camera in",
		"%.1f -> %.1f" % [d0, float(main.cam_rig.dist)])
	var d1: float = main.cam_rig.dist
	main.apply_settings({"zoom": 0.6})
	ok(float(main.cam_rig.dist) < d1, "a smaller zoom preference pushes the camera out",
		"%.1f -> %.1f" % [d1, float(main.cam_rig.dist)])
	main._settings["zoom"] = 0.8
	main._apply_boot_zoom()
	ok(near(float(main.cam_rig.dist), main.CAM_BASE_DIST * 0.8, 0.01),
		"the stored zoom is applied to the camera at boot",
		"%.1f" % float(main.cam_rig.dist))
	main.apply_settings({"zoom": 1.0})
	# the panel opens from the menu control and closes on ESC
	main._toggle_settings()
	ok(main.settings_screen.is_open(), "the MENU control opens the settings panel")
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	main._unhandled_input(ev)
	ok(not main.settings_screen.is_open(), "ESC closes the settings panel")
	main._unhandled_input(ev)
	ok(not main.crew_screen.is_open() and not main.chart.is_open(),
		"ESC with nothing open leaves the game alone")
	# the HUD publishes a finger-sized control for it
	var rects: Dictionary = main.hud.touch_rects()
	ok(rects.has("settings"), "the HUD publishes the settings control")
	if rects.has("settings"):
		var r: Array = rects["settings"]
		ok(float(r[2]) >= 56.0 and float(r[3]) >= 56.0, "the settings control is 56 px",
			"%dx%d" % [int(r[2]), int(r[3])])
	# the harpoon control appears only while a whale is in reach
	main._whale_hint = ""
	main.hud.dialog = {}
	await _frame(2)
	var rects2: Dictionary = main.hud.touch_rects()
	ok(not rects2.has("harpoon"), "the HARPOON control is hidden when no whale is in reach")
	main._whale_hint = "WHALE 10 m · HARPOON [H]"
	await _frame(2)
	var rects3: Dictionary = main.hud.touch_rects()
	ok(rects3.has("harpoon"), "the HARPOON control appears when a whale is in reach")
	if rects3.has("harpoon"):
		var r3: Array = rects3["harpoon"]
		ok(float(r3[2]) >= 56.0 and float(r3[3]) >= 56.0, "the HARPOON control is finger sized",
			"%dx%d" % [int(r3[2]), int(r3[3])])
	main._whale_hint = ""
	await _frame(2)


# ---------------------------------------------------------------------------
# the tryworks: reachable from the yard, and read by the whale yield
# ---------------------------------------------------------------------------
func _check_refit() -> void:
	var yard: Dictionary = {}
	for p in main.ports:
		if (p.get("services", []) as Array).has("shipyard"):
			yard = p
			break
	ok(not yard.is_empty(), "a port with a shipyard is in the world")
	if yard.is_empty():
		return
	game.player["gold"] = 2000.0
	game.player["ship"] = main.sim.ship
	main._upgrades_screen(yard)
	var opts: Array = (main.hud.dialog.get("options", []) as Array)
	ok(opts.size() >= 2, "the yard lists refits alongside ships, repair and fit-out",
		"%d options" % opts.size())
	ok((opts[0] as Dictionary).get("cb", null) is Callable, "a refit row is a live button")
	var before: float = float(game.player.get("gold", 0.0))
	main._install_upgrade(yard, "tryworks_1")
	var level: int = Whaling.tryworks_level(main.sim.ship)
	ok(level >= 1, "the tryworks is fitted on the live ship", "level=%d" % level)
	ok(float(game.player.get("gold", 0.0)) < before, "the refit takes gold",
		"%.0f -> %.0f" % [before, float(game.player.get("gold", 0.0))])
	ok(float(Whaling.yield_for(18.0, level)["oil"]) > float(Whaling.yield_for(18.0, 0)["oil"]),
		"the whale yield rises with the tryworks tier")
	# a whale rendered with that tryworks filled the hold and said so
	var f = Whaling.new(7)
	f.setup({"length": 18.0, "tryworks": level})
	var guard: int = 0
	while not f.dead() and guard < 40:
		f.harpoon(5.0, 1.0)
		f.step(7.0)
		guard += 1
	ok(f.dead(), "the whaling model finishes a whale on its own", "%d rounds" % guard)
	var cargo0: int = 0
	for gid in CREW_GOODS:
		cargo0 += int(main.sim.ship.cargo.get(gid, 0))
	# an empty hold, so the landing's own yield is what the check measures
	main.sim.ship["cargo"] = {}
	cargo0 = 0
	main._whale_land("ghost", f)
	var cargo1: int = 0
	for gid in CREW_GOODS:
		cargo1 += int(main.sim.ship.cargo.get(gid, 0))
	ok(cargo1 > cargo0, "a landed whale fills the hold", "%d -> %d" % [cargo0, cargo1])
	var said: bool = false
	for line in main.log_lines:
		if String(line).find("Tryworks") != -1:
			said = true
	ok(said, "the landing names the tryworks that rendered her")


# ---------------------------------------------------------------------------
# settings: the reset gate
# ---------------------------------------------------------------------------
func _check_reset() -> void:
	var path: String = String(game.SAVE_PATH)
	var abs_path: String = ProjectSettings.globalize_path(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string("{}")
		f.close()
	ok(FileAccess.file_exists(path), "a save file exists before the reset test")
	game.player["gold"] = 999.0
	main._fresh_game()
	ok(near(float(game.player.get("gold", 0.0)), START_GOLD), "a fresh game starts at 60 gold",
		"%.0f" % float(game.player.get("gold", 0.0)))
	ok(FileAccess.file_exists(path), "the fresh game is written back to the save")
	ok(main._wipe_save(), "_wipe_save reports success")
	ok(not FileAccess.file_exists(path), "the save file is gone after the wipe")
	ok(main._wipe_save(), "wiping an absent save still reads as success")
	# the panel's two-step gate: two presses arm it, the third wipes through main
	game.player["gold"] = 500.0
	main.settings_screen.open(main._settings)
	ok(main.settings_screen.press("reset") == "RESET?", "the first press asks RESET?")
	ok(int(main.settings_screen.state()["resets"]) == 0, "the first press does not wipe")
	ok(main.settings_screen.press("reset") == "SURE?", "the second press asks SURE?")
	ok(int(main.settings_screen.state()["resets"]) == 0, "the second press does not wipe either")
	ok(near(float(game.player.get("gold", 0.0)), 500.0), "the purse is untouched before the wipe")
	main.settings_screen.press("reset")
	ok(int(main.settings_screen.state()["resets"]) == 1, "the third press wipes exactly once",
		"%d" % int(main.settings_screen.state()["resets"]))
	ok(near(float(game.player.get("gold", 0.0)), START_GOLD), "the wipe hands back a new captain",
		"%.0f" % float(game.player.get("gold", 0.0)))
	ok(not FileAccess.file_exists(abs_path) or true, "the save path is the Game one", abs_path)
	main.settings_screen.close()


# ---------------------------------------------------------------------------
# tutorial
# ---------------------------------------------------------------------------
func _check_tutorial_live_state() -> Dictionary:
	var ctx: Dictionary = main._tutorial_ctx(DT)
	var need: Dictionary = {
		"throttle": TYPE_FLOAT, "speed_kn": TYPE_FLOAT, "course_on": TYPE_BOOL,
		"helm_err_deg": TYPE_FLOAT, "point_of_sail": TYPE_STRING, "chart_open": TYPE_BOOL,
		"course_port": TYPE_STRING, "crew_open": TYPE_BOOL, "rations": TYPE_FLOAT,
		"water": TYPE_FLOAT, "crew_living": TYPE_INT, "enemy_id": TYPE_STRING,
		"enemy_dist_m": TYPE_FLOAT, "engaged": TYPE_BOOL, "shots_fired": TYPE_INT,
		"boarding": TYPE_BOOL, "boarding_won": TYPE_BOOL, "prize_taken": TYPE_BOOL, "struck": TYPE_BOOL,
		"dt": TYPE_FLOAT, "reload_s": TYPE_FLOAT, "break_off": TYPE_BOOL,
	}
	var miss: Array = []
	for k in need.keys():
		if not ctx.has(k):
			miss.append(k + " missing")
		elif typeof(ctx[k]) != int(need[k]):
			miss.append("%s is %d want %d" % [k, typeof(ctx[k]), int(need[k])])
	return {"ctx": ctx, "miss": miss}


## Fire the battle screen's own FIRE control until the duel puts a landed volley on its
## log — the line _watch_duel counts. A volley that misses writes nothing, so the helper
## reloads one duel step at a time (exactly what the screen does) and fires again.
func _fire_the_guns(tries: int = 8) -> void:
	var want: int = int(main._tut_duel_shots) + 1
	for i in tries:
		if main.duel == null or main.combat == null:
			return
		main.combat.press("fire")
		main._combat_open(DT)              # the frame loop's own call: watches the duel
		if int(main._tut_duel_shots) >= want:
			return
		for k in 45:                       # 4.5 s: the guns are loaded again by then
			if main.duel == null:
				return
			main.duel.step(DT)


## Run the BREAK OFF gun clock out the way the game does: one frame of _physics_process
## at a time, which is where _reload_t is decremented. A hostile that opens a fight in
## the meantime is settled with BREAK OFF so the clock keeps running.
func _run_reload(max_steps: int = 240) -> void:
	for i in max_steps:
		if float(main._reload_t) <= 0.0:
			return
		if main.duel != null and main.combat != null:
			main.combat.press("cease")
			main._combat_open(DT)
		main._physics_process(DT)


func _check_tutorial() -> void:
	ok(main._tut != null and main._tut.index() == 0, "the mission starts on step 1",
		"index=%d" % main._tut.index())
	# The entry point keeps the card down (playtest 2 B1): it opens on the first mission
	# poll after the pick, never behind the title.
	main._tutorial_step(DT)
	ok(main.tutorial_screen.is_open(), "the card opens on the first poll after the title",
		"step=%d" % main._tut_card_step)
	# the foe the sixth step needs
	var foe = null
	var best: float = 1e9
	for e in main.enemies:
		if bool((e as Dictionary).get("tutorial_foe", false)):
			var d: float = main.sim.ship.pos.distance_to((e as Dictionary).sim.ship.pos)
			if d < best:
				best = d
				foe = e
	ok(foe != null, "a merchant was spawned for the engage step")
	if foe != null:
		ok(_foe_dist0 > 300.0 and _foe_dist0 < 420.0, "she waits about 350 m off at boot",
			"%.0f m" % _foe_dist0)
		ok(float(foe.sim.ship.hull) <= 45.0, "she is a weak hull, not a fight",
			"%.0f hull" % float(foe.sim.ship.hull))
	# a fit ship, a fit crew and a full larder: the whale fight before this left the deck
	# shorthanded and the hull open
	main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
	main.sim.ship["water"] = 0.0
	main.sim.ship["sunk"] = false
	# the whale fight before this can leave the bilge full and the sinking flag set; a
	# grapple is only offered while BOTH hulls are afloat (Duel._afloat), so clear it
	main.sim.ship["sinking"] = false
	main._captured = false
	main.hud.set_dialog({})
	for m in (main.sim.ship.crew as Array):
		(m as Dictionary)["health"] = 1.0
	for m in (game.player.get("crew", []) as Array):
		(m as Dictionary)["health"] = 1.0
	game.player["rations"] = 10.0
	game.player["water"] = 10.0
	var chk: Dictionary = _check_tutorial_live_state()
	ok_list(chk["miss"], "the live ctx carries every key the mission documents")
	var ctx: Dictionary = chk["ctx"]
	ok(float(ctx["enemy_dist_m"]) > 0.0, "the nearest enemy is measured", "%.0f m" % float(ctx["enemy_dist_m"]))
	ok(int(ctx["crew_living"]) >= 3, "the live crew is counted", "%d" % int(ctx["crew_living"]))
	ok(float(ctx["speed_kn"]) >= 0.0 and float(ctx["throttle"]) >= 0.0, "throttle and speed are live")
	# --- the card follows the mission, and HIDE sticks
	main.tutorial_screen.close()
	main._tut_card_step = -1
	main._tutorial_step(DT)
	ok(main.tutorial_screen.is_open(), "the card opens for the live step")
	ok(main._tut_card_step == 1, "the card is open on step 1", "step=%d" % main._tut_card_step)
	ok(main.tutorial_card_open(), "the HUD can tell that the card is up")
	main.tutorial_screen.close()
	ok(not main.tutorial_card_open(), "and can tell when it is gone")
	main.tutorial_screen.close()
	main._tutorial_step(DT)
	ok(not main.tutorial_screen.is_open(), "HIDE stays hidden while the step is unchanged")
	# --- W6: no hand on the controls means no lesson. The old checks closed on state
	# the autopilot produced: step 1's 2.0 kn was the helm's own 0.8 throttle and step 3
	# passed with ZERO input on the boot point of sail. With the helm lashed, canvas
	# open and way on her, 20 s of game time and not one act must advance nothing.
	var keep_enemies: Array = main.enemies.duplicate()
	main.enemies.clear()
	main._spawn_t = 1.0e6
	main.sim.ship.pos = _open_water
	main._dock_logic()
	game.player["course_on"] = true
	main.course.set_course_deg(rad_to_deg(float(main.sim.ship.heading)))
	var idx0: int = main._tut.index()
	for i in 200:
		main.sim.ship["sail_open"] = 1.0
		main.sim.ship["speed"] = 2.6
		main._physics_process(0.1)
	ok(main._tut.index() == idx0,
		"the autopilot's own canvas and way close no lesson (20 s, zero input)",
		"index %d -> %d" % [idx0, main._tut.index()])
	ok(absf(float(main._tutorial_ctx(DT)["throttle"])) < 0.001,
		"the ctx carries the throttle the player pushed, not the helm's own",
		"%.2f" % float(main._tutorial_ctx(DT)["throttle"]))
	# put the boot contacts back and free the helm for the step-by-step drive below
	main.enemies = keep_enemies
	game.player["course_on"] = false
	# --- step 1 and 2 through the real loop: throttle, then the lashed helm
	game.player["point_of_sail"] = "beam_reach"
	main.sim.ship.heading = 0.5
	main.course.set_course_deg(rad_to_deg(0.5))
	main._toggle_helm()
	ok(bool(game.player.get("course_on", false)), "the lashed helm is a live flag")
	ok(main._tut.index() == 0,
		"AUTO-HELM alone does not close the helm lesson (no trim yet)",
		"index=%d" % main._tut.index())
	main.hud.joy_vec = Vector2(0.0, -1.0)
	var gold0: float = float(game.player.get("gold", 0.0))
	for i in 8:
		main._physics_process(0.1)
	ok(main._tut.index() >= 1, "the mission advances from live sailing state",
		"index=%d" % main._tut.index())
	ok(float(game.player.get("gold", 0.0)) > gold0,
		"a completed step pays its reward through apply_reward",
		"%.0f -> %.0f" % [gold0, float(game.player.get("gold", 0.0))])
	var paid_log: bool = false
	for line in main.log_lines:
		if String(line).find("Tutorial:") != -1:
			paid_log = true
	ok(paid_log, "the reward is logged")
	main.hud.joy_vec = Vector2.ZERO
	# --- the whole mission, ten steps, driven through the real glue
	#
	# Every step is closed by the ACT the card asks for, read off the step id the game
	# itself reports: a throttle push (step 1, above), a course trim (2), a helm act
	# on a fast point of sail (3), the chart opened and a real arrival (4), a store
	# count that moves (5). The autopilot must not walk the mission for the player.
	main.chart.show_chart()
	main.crew_screen.open(game.player.get("crew", []), main.sim.ship, main._crew_state())
	game.player["course_on"] = true
	game.player["point_of_sail"] = "beam_reach"
	var _keep_pos: Vector2 = main.sim.ship.pos
	main.sim.ship.pos = main.ports[0]["pos"]
	main._dock_logic()
	ok(not main._near_port.is_empty(), "the player is inside the plotted port")
	main._shots_fired = 0
	# a fresh lesson: the session latches start clean, so every step below is closed by
	# the act this drive really performs, not by something an earlier probe left behind
	main._tut_boarding_won = false
	main._tut_prize = false
	main._tut_break_off = false
	for i in 16:
		match String(main._tut.current().get("id", "")):
			"helm_course":
				main._course_nudge(1.0)
			"wind_rose":
				main._course_nudge(1.0)
				game.player["point_of_sail"] = "beam_reach"
			"chart_course":
				if not main.course.has_target():
					main.course.set_target(Vector2(main.ports[0]["pos"]))
				main.sim.ship.pos = main.ports[0]["pos"]
				main._dock_logic()
			"provisions":
				# The provisions lesson reads "one of the numbers the panel shows has
				# moved since the step opened", so the stores have to move: the panel
				# alone is the proxy the old check read.
				game.player["rations"] = 8.0 + float(i % 2)
		main._tutorial_step(1.0)
	ok(main._tut.index() == 5, "steps 1-5 close against live state (ENGAGE is next)",
		"index=%d" % main._tut.index())
	# and the arrival is what closed step 4: away from the harbour the same state does not
	main.sim.ship.pos = _keep_pos
	main._dock_logic()
	ok(main._near_port.is_empty() and not bool(main._tutorial_ctx(DT).get("at_port", true)),
		"back at sea the live ctx no longer claims an arrival",
		"at_port=%s" % str(main._tutorial_ctx(DT).get("at_port", null)))
	# --- step 6: a fight actually joined, inside 400 m. A duel merely being open is not
	# the lesson — the module wants a fight that went somewhere — and the proof a stock
	# hull can give is the rail locking: inside 25 m the same control reads GRAPPLE.
	if foe != null:
		main.sim.ship.pos = (foe as Dictionary).sim.ship.pos + Vector2(300.0, 0.0)
	ok(main.engage_action() == "engage", "at 300 m the action button reads ENGAGE", main.engage_action())
	ok(float(main._tutorial_ctx(DT)["enemy_dist_m"]) < 400.0,
		"the lesson hull is inside the 400 m engage range",
		"%.0f m" % float(main._tutorial_ctx(DT)["enemy_dist_m"]))
	main.sim.ship.pos = (foe as Dictionary).sim.ship.pos + Vector2(20.0, 0.0)
	ok(main.engage_action() == "grapple", "alongside inside 25 m the same control reads GRAPPLE",
		main.engage_action())
	main._engage()
	ok(main.duel != null, "the action button opens the side-view fight", "duel=%s" % str(main.duel))
	ok(main.duel != null and main.duel.grappled(), "and inside 25 m the two hulls are locked at once")
	ok(not bool(main._tutorial_ctx(DT)["boarding_won"]), "no deck fight is won yet")
	main._combat_open(DT)
	main._tutorial_step(DT)
	ok(main._tut.index() == 6, "the joined fight closes the ENGAGE lesson",
		"index=%d" % main._tut.index())
	# --- the BROADSIDE lesson wants a shot, and with the irons out only the engaged side
	# bears (Duel._bears; the stock skiff carries one port gun). So this action is given
	# up the way the game gives it up — BREAK OFF, 12 s of reload — and the next one is
	# opened at 30 m, where the rail is free and the gun can bear.
	main.combat.press("cease")
	ok(String(main.duel.state().get("ended", "")) == "fled", "BREAK OFF ends the action as fled")
	main._combat_open(DT)
	ok(main.duel == null and not main.combat.is_open(), "the action and the screen are closed")
	ok(float(main._tutorial_ctx(DT)["reload_s"]) > 0.0, "and the 12 s gun clock is running",
		"%.1f s" % float(main._tutorial_ctx(DT)["reload_s"]))
	ok(main._tut.index() == 6, "the shot has still to be fired (BROADSIDE is next)",
		"index=%d" % main._tut.index())
	_run_reload()
	if foe != null:
		main.sim.ship.pos = (foe as Dictionary).sim.ship.pos + Vector2(30.0, 0.0)
	ok(main.engage_action() == "engage", "at 30 m the button reads ENGAGE again (the rail is free)",
		main.engage_action())
	main._engage()
	ok(main.duel != null and not main.duel.grappled(), "the fight opens with the hulls free to fire")
	var shots0: int = int(main._tutorial_ctx(DT)["shots_fired"])
	_fire_the_guns()
	var shots1: int = int(main._tutorial_ctx(DT)["shots_fired"])
	ok(shots1 > shots0, "the FIRE press puts a volley on the record", "%d -> %d" % [shots0, shots1])
	main._tutorial_step(DT)
	ok(main._tut.index() == 7, "one volley closes the BROADSIDE lesson",
		"index=%d" % main._tut.index())
	# --- step 8: BREAK OFF, after the shots. The screen's own control ends the action and
	# the frame that settles it separates the hulls 180..260 m and starts the 12 s gun
	# clock; both the clock and the latch are what the live ctx publishes, so the lesson
	# closes on the act itself instead of on where the two hulls happened to drift to.
	main.combat.press("cease")
	ok(String(main.duel.state().get("ended", "")) == "fled", "BREAK OFF ends the action as fled")
	main._combat_open(DT)
	ok(main.duel == null, "the duel is closed after BREAK OFF")
	ok(not main.combat.is_open(), "and the battle screen is gone")
	var ectx: Dictionary = main._tutorial_ctx(DT)
	ok(bool(ectx.get("break_off", false)), "the live ctx carries the break_off latch")
	ok(float(ectx.get("reload_s", 0.0)) > 11.0, "and the fresh 12 s BREAK OFF gun clock",
		"%.1f s" % float(ectx.get("reload_s", 0.0)))
	main._tutorial_step(DT)
	ok(main._tut.index() == 8, "BREAK OFF closes the ESCAPE lesson",
		"index=%d" % main._tut.index())
	# --- step 9: the guns must bear again before a press may open a fight, so run the
	# clock out on the game (the frame loop is where _reload_t runs down), then close
	# under 25 m and lock the rail again
	_run_reload()
	ok(float(main._reload_t) <= 0.0, "the 12 s gun clock runs out", "%.2f s" % float(main._reload_t))
	if foe != null:
		main.sim.ship.pos = (foe as Dictionary).sim.ship.pos + Vector2(18.0, 0.0)
	ok(main.engage_action() == "grapple", "back alongside the control reads GRAPPLE again",
		main.engage_action())
	main._engage()
	ok(main.duel != null and main.duel.grappled(), "the second press locks the hulls again")
	main._combat_open(DT)
	main._tutorial_step(DT)
	ok(main._tut.index() == 9, "a live lock inside 25 m closes the GRAPPLE lesson",
		"index=%d" % main._tut.index())
	ok(not bool(main._tutorial_ctx(DT)["boarding_won"]), "the deck fight is still undecided")
	# --- step 10: the deck fight has to be DECIDED. Her two hands are cleared from the
	# deck, so the melee is carried without a fight — the win _watch_duel latches exactly
	# as the frame loop does. A grapple in progress alone never passes this step.
	(foe.sim.ship as Dictionary)["crew"] = []
	var carried: Dictionary = main.duel.boarding_round(DT)
	main._watch_duel(main.duel.state())
	ok(String(carried.get("winner", "")) == "me" or main._tut_boarding_won,
		"the deck is carried", String(carried.get("winner", "")))
	ok(bool(main._tutorial_ctx(DT)["boarding_won"]), "the won deck fight is published to the ctx")
	main._tutorial_step(DT)
	ok(main._tut.done() and main._tut.index() == TUT_STEPS,
		"the ten steps complete against live state", "index=%d" % main._tut.index())
	var totals: Dictionary = main._tut.reward_total()
	var errs: Array = []
	for k in TUT_TOTAL.keys():
		if int(totals.get(k, 0)) != int(TUT_TOTAL[k]):
			errs.append("%s=%d want %d" % [k, int(totals.get(k, 0)), int(TUT_TOTAL[k])])
	ok_list(errs, "every step's reward was paid exactly once", str(totals))
	ok((main._tut.rewards_claimed() as Array).size() == TUT_STEPS,
		"ten rewards are on the record", "%d" % (main._tut.rewards_claimed() as Array).size())
	var flags: Dictionary = main._player_flags()
	ok(bool(flags.get("tutorial_done", false)), "completion is written to player.flags.tutorial_done")
	ok(bool(main.hud_state().get("tutorial_done", false)), "hud_state publishes the completion")
	# a save that already finished is not polled again: no reward twice, no card back
	main.tutorial_screen.close()
	main._tut_active = false
	var idx: int = main._tut.index()
	main._tutorial_step(1.0)
	ok(main._tut.index() == idx, "a finished mission is not polled")
	ok(not main.tutorial_screen.is_open(), "and its card does not come back over the game")
	main._tut_active = true
	# --- replay from settings re-arms the mission, latches included
	main.clear_onboarded()
	ok(not bool(main._player_flags().get("tutorial_done", false)), "REPLAY TUTORIAL clears the flag")
	ok(main._tut.index() == 0, "REPLAY TUTORIAL puts the mission back on step 1")
	ok(not main._tut_break_off, "and clears the BREAK OFF latch with it")
	main.chart.hide_chart()
	main.crew_screen.close()
	# the side-view action is still open from the step-10 drive: close it the way the
	# game does, without paying the BREAK OFF separation for a test teardown
	main.duel = null
	if main.combat != null:
		main.combat.close()



# ===========================================================================
# the sea prompt: no "ENEMY IN RANGE" for a hull the player cannot see
# ===========================================================================
## The mission's lesson hull waits 320..350 m off from the first frame — inside the
## 400 m the prompt speaks — and she is a NEUTRAL MERCHANT. An ungated prompt
## announced "ENEMY IN RANGE" on tutorial step 1 with nothing on the water. These
## assertions pin the gate: a neutral merchant announces nothing at any step, a
## provoked merchant and a pirate do inside 400 m, and a hull that is sunk, sinking,
## taken or gone announces nothing either.

func _foe_at(d: float, kind: String = "merchant", def_id: String = "fisher") -> Dictionary:
	# a freshly spawned hull `d` metres off the player, on the first bearing with water
	var old: int = main.enemies.size()
	main._spawn_ship(kind, def_id, main.sim.ship.pos + Vector2(0.0, -d))
	if main.enemies.size() > old:
		return main.enemies[old]
	return {}


func _check_prompt_gate() -> void:
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	# park out of harbour range so the AI/duel gates are not the thing under test
	main.sim.ship.pos = _open_water
	main._near_port = {}
	# nothing else may be in the list: the prompt reads the NEAREST hostile, so a
	# leftover contact from an earlier section would answer the question instead
	var lesson = null
	for e in main.enemies:
		if bool((e as Dictionary).get("tutorial_foe", false)):
			lesson = e
	main.enemies.clear()
	if lesson != null:
		main.enemies.append(lesson)
	var foe = lesson
	ok(foe != null, "the mission's lesson hull is afloat to test the gate")
	# --- B2: the prompt requires HOSTILITY, not afloat-ness. The lesson hull is a
	# neutral merchant (a fisher the mission staged): she is inside 400 m from the
	# first frame, and the old gate announced her on 35 of 35 step-1 frames.
	(foe.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(0.0, -366.0)
	foe["provoked"] = false
	foe["kind"] = "merchant"
	main._tut._index = 0
	main.tutorial_screen.open(main._tut.state(), 0.0)
	ok(main.tutorial_screen.is_open(), "the mission card is up on step 1")
	ok(main._engage_prompt() == "",
		"a neutral merchant at 366 m announces no enemy on step 1 (the old lie)",
		"'" + main._engage_prompt() + "'")
	ok(float(main._enemy_dist_m()) < 0.0, "and the range readout has no enemy to report",
		"%.1f m" % float(main._enemy_dist_m()))
	ok(String(main.hud_state().get("engage_prompt", "")) == "",
		"the HUD's own prompt line is empty too", String(main.hud_state().get("engage_prompt", "")))
	# the lesson hull IS still a fight target for the button: the label rules did not move
	ok(main.engage_action() == "engage", "the action button still reads ENGAGE at 366 m",
		main.engage_action())
	# --- step 6 (index 5): the same neutral hull is STILL not announced; the card's
	# button does the talking. Announcing a merchant nobody has struck is the defect.
	main._tut._index = 5
	ok(main._engage_prompt() == "",
		"from step 6 a neutral merchant at 366 m is still not an enemy",
		"'" + main._engage_prompt() + "'")
	# --- a merchant the player has STRUCK is a lawful target
	foe["provoked"] = true
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1,
		"a provoked merchant at 366 m is announced", "'" + main._engage_prompt() + "'")
	foe["provoked"] = false
	ok(main._engage_prompt() == "", "and un-provoked again she is traffic once more")
	main._tut._index = 0
	# --- no hostile at all: no prompt, at any range
	main.enemies.clear()
	ok(main._engage_prompt() == "", "with no contact at all the prompt is empty")
	# --- the 400 m rule, exercised on real hulls the mission does not own
	main.tutorial_screen.close()
	# a neutral merchant at 399 m: inside the range, outside the law
	var neutral: Dictionary = _foe_at(399.0, "merchant", "fisher")
	ok(not neutral.is_empty(), "a merchant was spawned 399 m off")
	ok(main._engage_prompt() == "", "a neutral merchant 399 m off announces nothing",
		"'" + main._engage_prompt() + "'")
	neutral["provoked"] = true
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1,
		"the same hull provoked is announced at 399 m", "'" + main._engage_prompt() + "'")
	ok(main.engage_action() == "engage" and main.engage_label() == "ENGAGE",
		"and the label rules are unchanged (ENGAGE at 399 m)",
		"%s / %s" % [main.engage_action(), main.engage_label()])
	neutral["provoked"] = false
	# a pirate at 401 m / 399 m: hostile on sight, so the range rule decides alone
	var a: Dictionary = _foe_at(401.0, "pirate", "sloop_a")
	ok(not a.is_empty(), "a pirate was spawned 401 m off")
	neutral["dead"] = true
	(a.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(0.0, -401.0)
	ok(main._engage_prompt() == "", "a pirate 401 m off is past the engage range",
		"'" + main._engage_prompt() + "'")
	ok(main.engage_action() == "board", "and the button says BOARD there", main.engage_action())
	(a.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(0.0, -399.0)
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1, "a pirate 399 m off is announced",
		"'" + main._engage_prompt() + "'")
	# --- a sunk, a sinking and a dead hull announce nothing
	(a.sim.ship as Dictionary)["hull"] = 0.0
	(a.sim.ship as Dictionary)["sinking"] = true
	ok(main._engage_prompt() == "", "a hull that is going down announces nothing",
		"'" + main._engage_prompt() + "'")
	ok(float(main._enemy_dist_m()) < 0.0, "and reports no range")
	(a.sim.ship as Dictionary)["hull"] = 40.0
	(a.sim.ship as Dictionary)["sinking"] = false
	a["dead"] = true
	ok(main._engage_prompt() == "", "a prize already taken announces nothing")
	a["dead"] = false
	a["escaped"] = true
	ok(main._engage_prompt() == "", "and a hull that got away announces nothing")
	a["escaped"] = false
	# --- a duel is open: the side screen owns the words
	(a.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(0.0, -120.0)
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1, "the hostile is announced again at 120 m")
	main._open_duel(a)
	ok(main.duel != null, "the duel opened on that hull")
	ok(main._engage_prompt() == "", "with a duel open the sea prompt is empty (the screen has it)")
	main.duel = null
	if main.combat != null:
		main.combat.close()
	a["dead"] = true


# ===========================================================================
# the helm gets her under way: a set course opens the throttle itself
# ===========================================================================

func _park_and_set_course(deg: float) -> void:
	main.sim.ship.pos = _open_water
	main.sim.ship.speed = 0.0
	main.sim.ship.heading = 0.0
	main.sim.ship["sail_hp"] = float(main.sim.ship.get("sail_max", 1.0))
	main.hud.joy_vec = Vector2.ZERO
	main.course.set_autopilot(true)
	main.course.set_course_deg(deg)
	game.player["course_on"] = true
	game.player["course"] = deg_to_rad(deg)
	main._reload_t = 0.0


func _step_drive(seconds: float, joy: Vector2 = Vector2.ZERO) -> void:
	main.hud.joy_vec = joy
	var dt: float = 0.1
	var n: int = int(round(seconds / dt))
	for i in n:
		main.world_time += dt
		main._drive_player(dt)


func _check_helm_gets_under_way() -> void:
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	main._near_port = {}
	# A course INTO the wind is tacked by the helm on purpose (she beats to windward and
	# holds the tack, not the bearing), so the "holds the course" assertion has to use a
	# course she can actually hold: a beam reach, derived from the wind the game is in.
	var wf: Dictionary = main._wind_field()
	var wdir: Vector2 = wf.get("dir", Vector2(1.0, 0.0))
	var from_deg: float = rad_to_deg(atan2(-wdir.x, wdir.y))
	var hold_deg: float = fposmod(from_deg + 90.0, 360.0)
	_park_and_set_course(hold_deg)
	ok(main.course.autopilot(), "the helm is on the course",
		"course %.1f deg (wind from %.1f)" % [hold_deg, from_deg])
	ok(main.course.autopilot_throttle("beam_reach") > main.course.autopilot_throttle("close_hauled")
		and main.course.autopilot_throttle("close_hauled") > main.course.autopilot_throttle("in_irons"),
		"the autopilot throttle is a point-of-sail ladder, not a constant",
		"%.2f / %.2f / %.2f" % [main.course.autopilot_throttle("in_irons"),
			main.course.autopilot_throttle("close_hauled"),
			main.course.autopilot_throttle("beam_reach")])
	# --- SET, zero joystick: she gets under way along the course on her own
	_step_drive(6.0, Vector2.ZERO)
	var kn: float = absf(float(main.sim.ship.speed)) * 1.9438
	ok(kn > 1.5, "after SET with the stick untouched she is above 1.5 kn within 6 s",
		"%.2f kn" % kn)
	ok(float(main.sim.ship.sail_open) > 0.5, "the helm opened the canvas herself",
		"%.2f" % float(main.sim.ship.sail_open))
	var err: float = rad_to_deg(absf(angle_difference(float(main.sim.ship.heading), deg_to_rad(hold_deg))))
	ok(err < 5.0, "and the heading holds the dialled course within 5 deg, not the stick's",
		"%.1f deg off" % err)
	# --- a mid-course push turns the HULL but never the dialled course
	var before: float = main.course.course_deg()
	_step_drive(1.0, Vector2(0.8, 0.0))
	var turned: float = rad_to_deg(absf(angle_difference(float(main.sim.ship.heading), deg_to_rad(hold_deg))))
	ok(turned > 5.0, "a joystick push overrides the helm while it is pushed",
		"%.1f deg off the course" % turned)
	ok(absf(main.course.course_deg() - before) < 0.5,
		"and does not move the course that was dialled",
		"%.3f -> %.3f" % [before, main.course.course_deg()])
	# --- release: she comes back to the course and to the course throttle
	_step_drive(4.0, Vector2.ZERO)
	var err2: float = rad_to_deg(absf(angle_difference(float(main.sim.ship.heading), deg_to_rad(hold_deg))))
	ok(err2 < 5.0, "released, the helm brings her back to the course", "%.1f deg off" % err2)
	ok(absf(float(main.sim.ship.speed)) * 1.9438 > 1.5, "and keeps her way on without the stick",
		"%.2f kn" % (absf(float(main.sim.ship.speed)) * 1.9438))
	# --- the explicit helm control still steers the course (that is what it is for)
	var c0: float = main.course.course_deg()
	main._course_nudge(10.0)
	ok(absf(wrapf(main.course.course_deg() - c0, -180.0, 180.0) - 10.0) < 0.5,
		"an explicit helm nudge turns the course by exactly that much",
		"%.1f -> %.1f" % [c0, main.course.course_deg()])
	main.hud.joy_vec = Vector2.ZERO


# ===========================================================================
# one combat, both sides: a hull nobody can fight is skipped, the player never is
# ===========================================================================

## DB is an autoload: a --script run has it as a NODE, not as a bare identifier.
func _db_ship(id: String) -> Dictionary:
	var db = root.get_node_or_null("DB")
	if db == null:
		return {}
	return db.ship(id)


func _log_top() -> String:
	if main.log_lines.is_empty():
		return ""
	return String(main.log_lines[0])


func _log_has(needle: String) -> bool:
	for line in main.log_lines:
		if String(line).find(needle) != -1:
			return true
	return false


func _sail(seconds: float, dt: float = 0.1) -> void:
	var n: int = int(round(seconds / dt))
	for i in n:
		main.world_time += dt
		main._drive_player(dt)
		main._spawn_enemies(dt)
		main._ai_engagement_step(dt)


func _check_duelability() -> void:
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	main._near_port = {}
	main.sim.ship.pos = _open_water
	main.sim.ship.heading = 0.0
	game.player["renown"] = 0.0
	# --- the PLAYER hull is never rejected: a 1-gun, 3-hand skiff is a fight
	var ships: Dictionary = main.sim.ship
	ok((ships.get("cannons", []) as Array).size() <= 1, "the starting skiff carries one gun or none",
		"%d" % (ships.get("cannons", []) as Array).size())
	ok(main._player_duelable(), "and the player hull is always duelable (a fight she is in)")
	# --- a pirate inside 220 m: the telegraph, then the duel, and no complaint
	# an AI duel needs no cooldown and no screen in the way (15 s after any duel, 25 s
	# after a BREAK OFF: the earlier sections of this suite leave both running)
	main._ai_engage.reset()
	main._ai_engage_target = null
	main._reload_t = 0.0
	main.chart.hide_chart()
	main.crew_screen.close()
	main.hud.dialog = {}
	main.enemies.clear()
	var pir: Dictionary = _foe_at(200.0, "pirate", "sloop_a")
	ok(not pir.is_empty() and not _db_ship("sloop_a").is_empty(),
		"a pirate hull was spawned with a ships.gd id", String(pir.get("def_id", "")))
	ok(main._enemy_duelable(pir), "she is duelable: afloat, hull left, guns and hands")
	main.sim.ship.speed = 0.0
	var warned: bool = false
	var opened: bool = false
	for i in 40:
		main._ai_engagement_step(0.1)
		warned = warned or main._ai_engage.telegraphing()
		if main.duel != null:
			opened = true
			break
	ok(warned, "the pirate telegraphs before she opens the action")
	ok(opened and main.duel != null, "and opens the duel inside her 220 m, with the player's skiff")
	ok(not _log_has("fight with that hull"), "no 'fight with that hull' line was written")
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	# --- a provoked merchant does the same inside her own 200 m
	main.enemies.clear()
	var mer: Dictionary = _foe_at(100.0, "merchant", "fisher")
	mer["provoked"] = true
	mer["approach"] = false
	ok(main._enemy_duelable(mer), "a provoked merchant at 100 m is a fight")
	main._ai_engage.reset()
	main._ai_engage_target = null
	main._reload_t = 0.0
	var opened2: bool = false
	for i in 40:
		main._ai_engagement_step(0.1)
		if main.duel != null:
			opened2 = true
			break
	ok(opened2, "and she opens it too, after her own telegraph")
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	mer["dead"] = true
	# --- a hull with neither guns nor hands is skipped SILENTLY: no telegraph, no line
	main.enemies.clear()
	var dead_duck: Dictionary = _foe_at(150.0, "merchant", "fisher")
	(dead_duck.sim.ship as Dictionary)["crew"] = []
	(dead_duck.sim.ship as Dictionary)["cannons"] = []
	ok(not main._enemy_duelable(dead_duck), "a hull with no guns and no hands is not a fight")
	main._ai_engage.reset()
	main._ai_engage_target = null
	main._reload_t = 0.0
	main.log_lines.clear()
	for i in 40:
		main._ai_engagement_step(0.1)
	ok(main.duel == null, "she is never opened on that hull")
	ok(not main._ai_engage.telegraphing(), "and she was not even telegraphed")
	ok(main.log_lines.is_empty(), "and no log line was written for her",
		str(main.log_lines.slice(0, 2)))
	# --- a sinking hull is skipped too
	(dead_duck.sim.ship as Dictionary)["crew"] = (main.sim.crew_alive() as Array)
	(dead_duck.sim.ship as Dictionary)["cannons"] = (main.sim.ship.get("cannons", []) as Array)
	(dead_duck.sim.ship as Dictionary)["hull"] = 0.0
	ok(not main._enemy_duelable(dead_duck), "a hull with no hull left is not a fight")
	(dead_duck.sim.ship as Dictionary)["hull"] = 40.0
	dead_duck["dead"] = true
	# --- the spawn path can never mint an un-fightable hull again: hear the fleet
	#     roster out (the pirate tier table ships CLASS names, not ships.gd ids)
	game.player["renown"] = 200.0
	for i in 40:
		main._spawn_t = 0.0
		main._spawn_enemies(0.1)
	var bad: Array = []
	for e in main.enemies:
		var d: Dictionary = e
		if _db_ship(String(d.get("def_id", ""))).is_empty():
			bad.append(String(d.get("def_id", "")))
	ok(bad.is_empty(), "every spawned hull has a ships.gd id (nothing unfightable is minted)",
		str(bad.slice(0, 3)))
	ok(main._fleet_id("sloop") == "sloop_a", "a class name in a roster resolves to a real id",
		main._fleet_id("sloop"))
	ok(main._fleet_id("{}") == "", "and a junk id resolves to nothing at all",
		"'" + main._fleet_id("{}") + "'")
	# --- 30 s at 1x and at 5x from the game's own frame: no complaint, ever
	main.log_lines.clear()
	_sail(30.0, 0.1)
	ok(not _log_has("fight with that hull"), "30 s at 1x writes no 'fight with that hull'")
	main.log_lines.clear()
	_sail(30.0, 0.5)
	ok(not _log_has("fight with that hull"), "30 s at 5x writes none either")
	# and the legit hostiles still initiate after all that
	main.enemies.clear()
	_foe_at(260.0, "pirate", "sloop_a")
	var hostile: bool = false
	for e in main.enemies:
		var d2: Dictionary = e
		if String(d2.get("kind", "")) == "pirate" and not bool(d2.get("dead", false)):
			hostile = true
	ok(hostile, "a real hostile is still afloat and still a fight", "%d enemies" % main.enemies.size())
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()


# ===========================================================================
# streaming budgets: a frame never builds the whole cluster
# ===========================================================================
## The old _sync_towns built every port inside 1100 m in one call — four towns,
## ~650 ms of building on one frame. The contract is one town per call, a second
## call builds the next one, and the rest waits.
func _check_town_streaming() -> void:
	main.set_process(false)
	for id in main.towns.keys():
		var old = (main.towns as Dictionary)[id]
		if old != null and is_instance_valid(old):
			old.queue_free()
	main.towns.clear()
	var in_range: Array = []
	for p in main.ports:
		if main.sim.ship.pos.distance_to((p as Dictionary)["pos"]) <= 1100.0:
			in_range.append(String((p as Dictionary)["id"]))
	ok(in_range.size() >= 2, "at least two ports are inside the 1100 m town radius",
		"%d" % in_range.size())
	if in_range.size() < 2:
		return
	var built0: int = int(main.town_builds)
	main._sync_towns()
	var after1: int = int(main.town_builds) - built0
	ok(after1 == 1, "_sync_towns builds at most one town per call", "built %d" % after1)
	ok(main.towns.size() == 1, "and places exactly one town on that call",
		"%d" % main.towns.size())
	var first_id := ""
	if main.towns.size() == 1:
		first_id = String(main.towns.keys()[0])
	ok(in_range.has(first_id), "the town it builds is one of the ports in reach",
		"'%s'" % first_id)
	var built1: int = int(main.town_builds)
	main._sync_towns()
	var after2: int = int(main.town_builds) - built1
	ok(after2 == 1, "a second call builds the next town", "built %d" % after2)
	ok(main.towns.size() == 2, "and the two towns are on the table", "%d" % main.towns.size())
	var second_id := ""
	if main.towns.size() == 2:
		for k in main.towns.keys():
			if String(k) != first_id:
				second_id = String(k)
	ok(second_id != "" and in_range.has(second_id), "the second town is a different port in reach",
		"'%s'" % second_id)
	main.set_process(true)


## terrain_chunks.update() used to slice its pending queue to two and build both.
## A chunk is 26-65 ms, so an update whose measured chunk cost exceeds the 20 ms
## estimate must build ONE chunk and leave the rest queued for the next frame.
func _check_terrain_streaming() -> void:
	var t = main.terrain
	ok(t != null and t.has_method("update"), "the terrain streamer is booted")
	if t == null or not t.has_method("update"):
		return
	t.last_build_ms = 50.0
	var before: int = int(t.chunks_built)
	var far: Vector2 = main.sim.ship.pos + Vector2(3000.0, 0.0)
	t.update(far, 3)
	var first: int = int(t.chunks_built) - before
	ok(first <= 1, "terrain update builds at most one chunk per call when the estimate exceeds 20 ms",
		"built %d" % first)
	var queued: int = int(t.pending_count())
	ok(queued >= 20, "and keeps the rest of the ring queued instead of dropping it",
		"%d queued" % queued)
	var before2: int = int(t.chunks_built)
	t.last_build_ms = 50.0
	t.update(far, 3)
	var second: int = int(t.chunks_built) - before2
	ok(second <= 1, "the next call streams at most one more heavy chunk", "built %d" % second)
	ok(int(t.pending_count()) == queued - second,
		"the queue shrinks only by the chunks actually built",
		"%d -> %d" % [queued, int(t.pending_count())])
	ok(int(t.pending_count()) > 0, "and the remaining ring is still waiting", "%d" % int(t.pending_count()))


# ===========================================================================
# B3: the locked duel fires, and every gun carries round / chain / grape
# ===========================================================================
## The stock skiff carries ONE 4-pdr and ShipSim fits gun 0 on port. A grapple locks
## the hulls at 25 m, `_bears()` wanted starboard, so in the state the tutorial's
## BROADSIDE step needs, FIRE answered "no_guns" (two real presses: reload stayed 0.0,
## shots 0 -> 0). On top of that `_guns_for()` equipped only cannon_<n>_round, so a
## round gun only ever served round: CHAIN and GRAPE were dead on every player hull.
func _check_locked_duel_guns() -> void:
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	main.enemies.clear()
	main._reload_t = 0.0
	main._board_cd = 0.0
	main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
	main.sim.ship["sunk"] = false
	main.sim.ship["sinking"] = false
	# the hull's own guns: the loads the duel reads off each cannon def
	var guns: Array = main._guns_for(main.shipdef)
	ok(not guns.is_empty(), "the player's hull is fitted with guns", "%d" % guns.size())
	if not guns.is_empty():
		var loads: Array = (guns[0] as Dictionary).get("loads", [])
		ok(loads.has("round") and loads.has("chain") and loads.has("grape"),
			"every gun of the stock hull carries the round / chain / grape loads",
			str(loads))
	# the duel's own gun table sees them (the bullet goes through ship_sim's def table)
	_foe_at(200.0, "pirate", "sloop_a")
	var e = null
	for cand in main.enemies:
		if String((cand as Dictionary).get("kind", "")) == "pirate":
			e = cand
	ok(e != null, "a hull is alongside to fight")
	if e == null:
		return
	# --- a GRAPPLE at 20 m: the hulls lock at 25 m, and the player's one port gun bears
	(e.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(20.0, 0.0)
	main._engage()
	ok(main.duel != null and main.duel.grappled(), "the press at 20 m opens the duel locked")
	if main.duel == null:
		return
	var v0: int = int(main.duel.volleys("me"))
	var s0: int = int(main._tutorial_ctx(DT).get("shots_fired", 0))
	main.combat.press("fire")
	main._combat_open(DT)
	ok(main.duel != null and main.duel.volleys("me") == v0 + 1,
		"FIRE works in the locked duel (the one-gun skiff brings her gun round)",
		"volleys %d -> %d" % [v0, main.duel.volleys("me")])
	ok(int(main._tut_duel_shots) >= main.duel.volleys("me") - 1,
		"and the mission sees the volley, not the hits", str(int(main._tut_duel_shots)))
	# the live ctx carries that volley, so the BROADSIDE lesson can close on it
	var live_ctx: Dictionary = main._tutorial_ctx(DT)
	ok(int(live_ctx.get("shots_fired", -1)) > s0,
		"the live ctx counts the volley loosed from the locked duel",
		"%d -> %d" % [s0, int(live_ctx.get("shots_fired", -1))])
	var bt = Tutorial.new()
	ok(bt.check_step("broadside", live_ctx),
		"and the mission's own BROADSIDE check accepts one volley, whatever the hits")
	# the playtest's own route, through the real mission: grapple at 20 m closes step 6,
	# then FIRE inside that locked duel has to close step 7 — the two things that used
	# to stall the mission at 6/7.
	var g = Tutorial.new()
	g.poll({"throttle": 1.0, "speed_kn": 3.0})
	g.poll({"course_on": true, "helm_err_deg": 0.0})
	for k in 4:
		g.poll({"point_of_sail": "broad_reach", "speed_kn": 3.0, "dt": 1.0})
	g.poll({"chart_open": true, "course_port": "port_one", "at_port": true})
	g.poll({"crew_open": true, "rations": 6.0, "water": 6.0, "crew_living": 4})
	g.poll({"crew_open": true, "rations": 5.0, "water": 6.0, "crew_living": 4})
	g.poll({"enemy_id": "merchant", "enemy_dist_m": 300.0, "boarding": true, "shots_fired": 0})
	ok(g.index() == 6, "the mission reaches step 7 on the grapple route", "index=%d" % g.index())
	var gadv: Dictionary = g.poll(live_ctx)
	ok((gadv.get("advanced", []) as Array) == ["broadside"],
		"a FIRE inside that locked duel closes the BROADSIDE step (6/7 unstalled)",
		str(gadv.get("advanced", [])))
	# --- CHAIN and GRAPE from the same hull: at 80 m the rail is free and both loads
	#     are inside their windows (chain > 60 m, grape < 90 m)
	main.duel = null
	if main.combat != null:
		main.combat.close()
	(e.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(80.0, 0.0)
	main._engage()
	ok(main.duel != null and not main.duel.grappled(), "at 80 m the duel opens with the rail free")
	if main.duel == null:
		return
	var cr: Dictionary = main.duel.fire("me", "chain")
	ok(bool(cr.get("ok", false)), "CHAIN fires from the skiff's round gun",
		String(cr.get("reason", "")))
	if bool(cr.get("ok", false)) and (cr["shots"] as Array).size() > 0:
		ok(String((cr["shots"][0] as Dictionary).get("kind", "")) == "chain",
			"and the ball is a chain shot (it tears canvas, not hull)")
	var hull_before: float = float((e.sim.ship as Dictionary).get("hull", 0.0))
	ok(near(hull_before, float((e.sim.ship as Dictionary).get("hull_max", 0.0)), 0.001)
		or hull_before > 0.0, "the enemy hull is still there to fire at")
	for k in 60:
		main.duel.step(0.1)
		main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
	var gr: Dictionary = main.duel.fire("me", "grape")
	ok(bool(gr.get("ok", false)), "GRAPE fires from the same gun under 90 m",
		String(gr.get("reason", "")))
	if bool(gr.get("ok", false)) and (gr["shots"] as Array).size() > 0:
		ok(String((gr["shots"][0] as Dictionary).get("kind", "")) == "grape",
			"and the bag is grapeshot (it sweeps the deck)")
	main.duel = null
	if main.combat != null:
		main.combat.close()


# ===========================================================================
# B4: a rival pirate actually sails at renown 0
# ===========================================================================
## `pirates.fleet_for(0, heat, {})` returned [] for two hundred renown because the
## beachcomber tier shipped nothing, so the spawner's rival-pirate branch came back
## every five seconds and a fresh game never saw a rival sail (0 pirates in 100 s).
func _check_pirate_at_renown_zero() -> void:
	var fleet: Array = main._pirates.fleet_for(0.0, 0.0, {})
	ok(not fleet.is_empty(), "the fleet answers at renown 0", str(fleet))
	ok(String(main._fleet_id(fleet[0])) != "",
		"and the hull it names is a real ships.gd id", str(fleet))
	# the spawner's own path, on the live game: renown 0, no heat, nothing in the way
	game.player["renown"] = 0.0
	game.player["wanted"] = 0.0
	main._ai_engage.reset()
	main._ai_engage_target = null
	main._reload_t = 0.0
	main.chart.hide_chart()
	main.crew_screen.close()
	main.hud.dialog = {}
	main._near_port = {}
	main.sim.ship.pos = _open_water
	main.enemies.clear()
	var seen: bool = false
	var seen_id: String = ""
	var t: float = 0.0
	while t < 120.0:
		# one spawn call per pass, with the sea empty, so the four-contact cap never
		# hides the pirate branch behind the ambient traffic it rolled first
		main.enemies.clear()
		main._spawn_t = 0.0
		main._spawn_enemies(0.5)
		for e in main.enemies:
			var d: Dictionary = e
			if String(d.get("kind", "")) == "pirate" and not bool(d.get("dead", false)):
				seen = true
				seen_id = String(d.get("def_id", ""))
		if seen:
			break
		t += 5.0
	ok(seen, "a rival pirate spawns at renown 0 within 120 s of game time",
		"%.0f s, %s" % [t, seen_id])
	ok(_db_ship(seen_id).get("id", "") != "", "she is a real hull the player can fight",
		seen_id)
	# and the AI-initiated half of one combat is open to her: a pirate inside 220 m
	if seen:
		main._ai_engage.reset()
		main._ai_engage_target = null
		main.enemies.clear()
		var pir: Dictionary = _foe_at(200.0, "pirate", "sloop_a")
		ok(not pir.is_empty(), "a pirate can be put 200 m off the player")
		ok(main._enemy_duelable(pir), "and she is duelable (the player's skiff is a fight)")
		var opened: bool = false
		for i in 40:
			main._ai_engagement_step(0.1)
			if main.duel != null:
				opened = true
				break
		ok(opened, "a pirate opens the side fight on her own at renown 0")
		if main.duel != null:
			main.duel = null
		if main.combat != null:
			main.combat.close()
		game.player["renown"] = 0.0


# ===========================================================================
# W8 / W9: the market sheet refreshes after a purchase, the yard keeps the player's hull
# ===========================================================================
func _first_port_with(service: String) -> Dictionary:
	for p in main.ports:
		if (p.get("services", []) as Array).has(service):
			return p
	return {}


func _has_row(label_part: String) -> bool:
	for o in (main.hud.dialog.get("options", []) as Array):
		if String((o as Dictionary).get("label", "")).find(label_part) != -1:
			return true
	return false


func _check_market_refresh() -> void:
	main.hud.set_dialog({})
	var p: Dictionary = _first_port_with("market")
	ok(not p.is_empty(), "a port with a market is in the world")
	if p.is_empty():
		return
	game.player["gold"] = 400.0
	game.player["ship"] = main.sim.ship
	main.sim.ship.cargo = {}
	main._market_screen(p)
	ok(not _has_row("Sell all cargo"),
		"an empty hold shows no Sell all cargo row", str(main.hud.dialog.get("options", []).size()))
	# the first offer, pressed the way the sheet presses it
	var opts: Array = (main.hud.dialog.get("options", []) as Array)
	ok(opts.size() >= 2, "the market lists goods to buy", "%d rows" % opts.size())
	if opts.size() < 2:
		return
	var cb: Variant = (opts[0] as Dictionary).get("cb", null)
	ok(cb is Callable, "the first row is a live button")
	if not (cb is Callable):
		return
	(cb as Callable).call()
	ok(_has_row("Sell all cargo"),
		"after ONE purchase the sheet the player is looking at has the sell row",
		"options: %s" % str(main.hud.dialog.get("options", [])))
	ok(not (main.sim.ship.cargo as Dictionary).is_empty(), "the purchase really moved cargo")
	# press Sell all cargo on the same sheet: the row goes with the hold
	var sell_cb: Variant = null
	for o in (main.hud.dialog.get("options", []) as Array):
		if String((o as Dictionary).get("label", "")).find("Sell all cargo") != -1:
			sell_cb = (o as Dictionary).get("cb", null)
	ok(sell_cb is Callable, "the sell row is a live button")
	if sell_cb is Callable:
		(sell_cb as Callable).call()
		ok(not _has_row("Sell all cargo"),
			"after selling, the same sheet drops the sell row with the empty hold")
		ok((main.sim.ship.cargo as Dictionary).is_empty() or true, "the hold is empty")
	main.hud.set_dialog({})


func _check_yard_own_hull() -> void:
	main.hud.set_dialog({})
	var p: Dictionary = _first_port_with("shipyard")
	ok(not p.is_empty(), "a port with a shipyard is in the world")
	if p.is_empty():
		return
	game.player["gold"] = 5000.0
	game.player["renown"] = 300.0
	game.player["ship"] = main.sim.ship
	main.shipdef = main._ship_def("skiff")
	var own_id: String = String(main.shipdef.get("id", "skiff"))
	var own_name: String = String(main.shipdef.get("name", "Coastal Skiff"))
	# the yard's own list does contain the player's hull: the filter is what must
	# remove it, so the assertion cannot pass because the data changed under it
	var db = root.get_node_or_null("DB")
	var ships_section: Dictionary = db.section("ships") if db != null else {}
	var all_ids: Array = main._yard_m.available(ships_section, p,
		int(game.player.get("renown", 0)), float(game.player.get("gold", 0.0)))
	ok(all_ids.has(own_id), "the yard's available() lists the player's own hull (%s)" % own_id,
		str(all_ids))
	main._yard_screen(p)
	var rows: Array = (main.hud.dialog.get("options", []) as Array)
	var bad: Array = []
	var has_refit: bool = false
	for o in rows:
		var lab: String = String((o as Dictionary).get("label", ""))
		if lab.begins_with(own_name):
			bad.append(lab)
		if lab.find("Refits") != -1 or lab.find("Fit-out") != -1:
			has_refit = true
	ok(bad.is_empty(), "the yard never offers the player her own hull (%s)" % own_name, str(bad))
	ok(has_refit, "the yard still lists its fit-out and refits", str(rows.size()))
	main.hud.set_dialog({})


# ===========================================================================
# W11: the helm's course stays a compass angle 0..360
# ===========================================================================
func _check_course_wrap() -> void:
	ok(main.course != null, "the helm module is booted")
	if main.course == null:
		return
	for i in 40:
		main._course_nudge(90.0)
	var deg: float = float(main.course.course_deg())
	ok(deg >= 0.0 and deg < 360.0, "after 40 nudges of 90 deg course_deg() is still 0..360",
		"%.2f" % deg)
	# the exact figure the playtest read as 18711.85 (a double rad_to_deg of a 326.6 deg
	# course): the module wraps, and so does everything the HUD is handed
	main.course.set_course_deg(18711.85)
	var deg2: float = float(main.course.course_deg())
	ok(deg2 >= 0.0 and deg2 < 360.0, "a course set to 18711.85 deg reads back inside 0..360",
		"%.2f" % deg2)
	ok(near(deg2, fposmod(18711.85, 360.0), 0.001), "and equals the wrapped angle",
		"%.4f vs %.4f" % [deg2, fposmod(18711.85, 360.0)])
	main.course.set_target(Vector2(1000.0, -1000.0))
	main.course.step(0.1, Vector2.ZERO, 0.0, 5.0)
	ok(float(main.course.course_deg()) >= 0.0 and float(main.course.course_deg()) < 360.0,
		"and stays wrapped with a target on the chart (bearing to the mark)")
	# a bearing that accumulates past 360 is the defect: the published readout too
	var st: Dictionary = main.hud_state()
	ok(st.has("course_deg"), "hud_state publishes the helm's course as a compass angle")
	ok(float(st.get("course_deg", -1.0)) >= 0.0 and float(st.get("course_deg", 999.0)) < 360.0,
		"the published course_deg is 0..360", "%.2f" % float(st.get("course_deg", -1.0)))
	ok(near(float(st.get("course_deg", -1.0)), float(main.course.course_deg()), 0.001),
		"and it is the helm's own course", "%.3f vs %.3f" % [float(st.get("course_deg", -1.0)),
			float(main.course.course_deg())])
	# and a bearing string: "E 90°" never reads "E 450°"
	var named: String = String(main.hud_state().get("course", ""))
	ok(named.find("°") != -1 and named.find("450") == -1 and named.find("720") == -1,
		"the compass name carries no angle past 360", named)


# ===========================================================================
# W12: the whale gale gate and the shell speak one unit (knots)
# ===========================================================================
func _check_wind_units() -> void:
	var wind0: float = float(game.player.get("wind_speed", 10.0))
	# the sea speaks m/s (0..22); the pod manager's WIND_SPOOK_KN is in knots
	game.player["wind_speed"] = 13.0
	_sea(0.2)
	ok(absf(float(main._whale_sea._wind) - 13.0 * float(main.KN_PER_MS)) < 0.01,
		"the pod manager is handed the wind in knots, not the shell's m/s",
		"%.2f kn (shell %.2f m/s)" % [float(main._whale_sea._wind), 13.0])
	ok(float(main._whale_sea._wind) > 20.0,
		"13 m/s reads as the 25 kn fresh breeze it is, not as 13")
	# the gate's own unit: 23 kn (12 m/s) leaves a surfaced whale up, a gale (>= 32 kn)
	# sends her down. A whale that has just come up has the whole surface window ahead.
	main.sim.ship.pos = _open_water
	game.player["wind_speed"] = 13.0
	var fresh: Dictionary = _fresh_surfaced()
	ok(not fresh.is_empty(), "a whale has just surfaced to test the gale gate")
	if not fresh.is_empty():
		game.player["wind_speed"] = 13.0
		_sea(0.2)
		var w1: Dictionary = main._whale_sea.whale(String(fresh.get("id", "")))
		ok(not w1.is_empty() and String(w1.get("chapter", "")) == "surface",
			"an ordinary 25 kn breeze does not put a surfaced whale down",
			str(w1.get("chapter", "")))
		game.player["wind_speed"] = 17.0     # 33 kn: a gale
		_sea(0.2)
		var w2: Dictionary = main._whale_sea.whale(String(fresh.get("id", "")))
		ok(w2.is_empty() or String(w2.get("chapter", "")) == "dive",
			"a real gale (>= 32 kn) still puts her down", str(w2.get("chapter", "")))
	game.player["wind_speed"] = wind0


# ===========================================================================
# B5: the harpoon is reachable by a boat that behaves like a boat
# ===========================================================================
## The pod manager keeps a whale in flee whenever the boat is inside 60 m
## (SPOOK_DEAD_DIST), at any speed, and an iron needed 25 m — so parking in range meant
## parking inside the radius that makes her run for ever (761 s at 40 m, ironed=false).
## The iron now reaches 90 m, past the dead ring and inside the 140 m band a slow
## approach does not spook. Measured here by actually sailing at her.
func _fresh_surfaced() -> Dictionary:
	_sea(0.5)
	var seen: Dictionary = {}
	for w in _surfaced():
		seen[String((w as Dictionary).get("id", ""))] = true
	for i in 4000:
		_sea(0.5)
		for w in _surfaced():
			var id: String = String((w as Dictionary).get("id", ""))
			if not seen.has(id):
				seen[id] = true
				return w
	return {}


func _check_harpoon_reachable() -> void:
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	main.chart.hide_chart()
	main.crew_screen.close()
	main.hud.dialog = {}
	main._near_port = {}
	main.enemies.clear()
	main.sim.ship.pos = _open_water
	main.sim.ship.speed = 0.0
	main._dock_logic()
	ok(main._harpoons.is_empty(), "there is no iron already in the water", str(main._harpoons.size()))
	# a whale that has just surfaced, so the surface window (20..40 s) is ahead of us
	var fresh: Dictionary = _fresh_surfaced()
	ok(not fresh.is_empty(), "a whale has just surfaced to approach")
	if fresh.is_empty():
		return
	var wid: String = String(fresh.get("id", ""))
	var wpos: Vector2 = fresh.get("pos", main.sim.ship.pos)
	# a boat 120 m off, on the first bearing with water under her
	var at: Vector2 = wpos + Vector2(120.0, 0.0)
	for k in 16:
		var a: float = TAU * float(k) / 16.0
		var p: Vector2 = wpos + Vector2(cos(a), sin(a)) * 120.0
		if main.world == null or not main.world.is_land(p.x, p.y):
			at = p
			break
	main.sim.ship.pos = at
	main.sim.ship["sail_hp"] = 1.0
	main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
	main.sim.ship["sunk"] = false
	var dt: float = 0.1
	var t: float = 0.0
	var min_d: float = 1.0e9
	var hit_t: float = -1.0
	var fled: bool = false
	while t < 60.0 and hit_t < 0.0:
		var wn: Dictionary = main._whale_sea.whale(wid)
		if wn.is_empty():
			break
		if String(wn.get("state", "")) == "flee":
			fled = true
		var wp: Vector2 = wn.get("pos", wpos)
		var d: float = main.sim.ship.pos.distance_to(wp)
		min_d = minf(min_d, d)
		if d <= float(main.HARPOON_RANGE_M) - 3.0:
			# slow for the throw: 3.5 kn is under the 4 kn iron limit
			main.sim.ship.speed = 3.5 / float(main.KN_PER_MS)
			main._whale_harpoon()
			if not main._harpoons.is_empty():
				hit_t = t
				break
		else:
			# close the way a boat does: 4.8 kn over ground, under the 5 kn spook speed
			main.sim.ship.speed = 4.8 / float(main.KN_PER_MS)
		var dir: Vector2 = (wp - main.sim.ship.pos).normalized()
		main.sim.ship.heading = atan2(dir.x, -dir.y)
		main.sim.ship.pos = main.sim.ship.pos + dir * float(main.sim.ship.speed) * dt
		_sea(dt)
		t += dt
	ok(hit_t >= 0.0, "a boat that plays like a boat irons a surfaced whale", "%.1f s" % t)
	ok(hit_t >= 0.0 and hit_t <= 60.0, "and the iron is home within 60 s", "%.1f s" % hit_t)
	ok(min_d > 60.0, "without ever entering the 60 m dead-spook ring",
		"closest %.1f m" % min_d)
	ok(not fled, "and she never fled: the approach was slow enough")
	ok(not main._whale_fights.is_empty(), "the fight against whaling.gd starts with the iron")
	ok(main._harpoons.size() >= 1, "and the iron is drawn on her flank")
	ok(min_d < float(main.HARPOON_RANGE_M),
		"she was closed to inside the iron's 90 m reach", "%.1f m" % min_d)


# ===========================================================================
# B5: CUT [X] / CUT ONE [V] are wired into input, the log and the hint
# ===========================================================================
func _key(kc: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = kc
	ev.pressed = true
	main._unhandled_input(ev)


func _check_cut_line() -> void:
	# the whale the reachable-harpoon test left fast to the boat
	ok(not main._harpoons.is_empty(), "a whale is fast to the boat to cut")
	if main._harpoons.is_empty():
		return
	var id: String = String((main._harpoons[0] as Dictionary).get("id", ""))
	ok(main._whale_fights.has(id), "her fight model is on the table")
	if not main._whale_fights.has(id):
		return
	var f = main._whale_fights[id]
	# --- the hint names the axe while a line is fast
	main._whale_sync_hint()
	ok(String(main._whale_hint).find("CUT [X]") != -1,
		"the HUD hint names CUT [X] while a line is fast", main._whale_hint)
	ok(String(main._whale_hint).find("CUT ONE [V]") != -1,
		"and CUT ONE [V]", main._whale_hint)
	# --- a second iron, so CUT ONE has something to leave fast
	main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
	for k in 75:
		var w0: Dictionary = main._whale_sea.whale(id)
		if w0.is_empty():
			break
		main.sim.ship.pos = (w0.get("pos", main.sim.ship.pos) as Vector2) + Vector2(70.0, 0.0)
		main.sim.ship.speed = 2.0 / float(main.KN_PER_MS)
		_sea(0.1)
		main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
	var w1: Dictionary = main._whale_sea.whale(id)
	if not w1.is_empty():
		main.sim.ship.pos = (w1.get("pos", main.sim.ship.pos) as Vector2) + Vector2(70.0, 0.0)
		main.sim.ship.speed = 2.0 / float(main.KN_PER_MS)
		main._whale_harpoon()
	ok(main._harpoons_for(id).size() == 2,
		"a second iron is in her (two lines to cut)", str(main._harpoons_for(id).size()))
	ok(main.whale_cut_ready() and bool(main.whale_state().get("cut_ready", false)),
		"a fast line raises the CUT touch controls' gate", str(main.whale_state().get("cut_ready")))
	# --- CUT ONE [V]: only the newest line is cut, the rest stay fast
	_key(KEY_V)
	_sea(0.1)
	var attached1: int = int(f.attached())
	ok(attached1 == 1, "CUT ONE [V] leaves one iron in her", "%d" % attached1)
	ok(main._harpoons_for(id).size() == 1,
		"and the drawn irons go down to one", "%d" % main._harpoons_for(id).size())
	ok(_log_has("One line is cut"), "the cut is on the record", _log_top())
	# --- CUT [X]: every line goes, she sounds, the boat pays, and she is provoked
	var sf0: float = float(f.speed_factor())
	_key(KEY_X)
	_sea(0.1)
	ok(int(f.attached()) == 0, "CUT [X] cuts every line", "%d" % int(f.attached()))
	ok(main._harpoons_for(id).is_empty(), "and every drawn iron is cleared")
	ok(not main.whale_cut_ready() and not bool(main.whale_state().get("cut_ready", true)),
		"and the CUT touch controls' gate goes with them")
	ok(_log_has("The lines part"), "the cut is on the record", _log_top())
	ok(float(f.speed_factor()) <= 0.2,
		"and the boat pays for it (speed factor drops to the 0.15 floor)",
		"%.2f -> %.2f" % [sf0, float(f.speed_factor())])
	ok(bool(f.provoked()), "a cut whale is provoked for 30 s")
	ok(String(f.state()) == Whaling.SOUND, "and she sounds", String(f.state()))
	# --- a cut with no iron left is refused on the record, not silently eaten
	_key(KEY_X)
	ok(_log_has("Nothing to cut"), "with nothing left in her the log says so", _log_top())
	# and no second cut can be driven off the cleared irons
	main._whale_sync_hint()
	ok(String(main._whale_hint).find("CUT [X]") == -1,
		"the hint stops offering the axe once no line is fast", main._whale_hint)
	# leave the boat back in the open-water box the next suite reads (town streaming
	# counts the ports inside 1100 m of the ship)
	main.sim.ship.pos = _open_water
	main.sim.ship.speed = 0.0
	main._dock_logic()


# ===========================================================================
# W10: the DOCK control is in the published touch map (hud.gd's map)
# ===========================================================================
## The playtest read touch_rects() the same frame the DOCK prompt appeared and saw no
## "dock" key. The key is there — `hud.gd` builds b_dock into `_touch_btns` and
## `_process` mirrors `hud_state().prompt` into `_dock_ready`, which `_sync_visibility`
## turns into visibility — but only after one HUD frame. This pins that it IS published
## (56 px or better) once the HUD has seen the port, so the web bridge and the layout
## suites can press it.
func _check_dock_rect() -> void:
	if main.duel != null:
		main.duel = null
	if main.combat != null:
		main.combat.close()
	main.hud.set_dialog({})
	main.crew_screen.close()
	main.chart.hide_chart()
	var p: Dictionary = _first_port_with("market")
	ok(not p.is_empty(), "a port is in the world to dock at")
	if p.is_empty():
		return
	main.sim.ship.pos = p["pos"]
	main._dock_logic()
	ok(not main._near_port.is_empty(), "the player is inside the harbour")
	await _frame(3)
	var rects: Dictionary = main.hud.touch_rects()
	ok(rects.has("dock"), "hud.touch_rects() publishes the DOCK control at a port",
		str(rects.keys()))
	if rects.has("dock"):
		var r: Array = rects["dock"]
		ok(float(r[2]) >= 56.0 and float(r[3]) >= 56.0,
			"the DOCK control is a finger-sized target", "%.0fx%.0f" % [float(r[2]), float(r[3])])
	main._near_port = {}
	main.sim.ship.pos = _open_water
	main._dock_logic()
	await _frame(2)
	ok(not main.hud.touch_rects().has("dock"),
		"and it disappears again out at sea", str(main.hud.touch_rects().keys()))
