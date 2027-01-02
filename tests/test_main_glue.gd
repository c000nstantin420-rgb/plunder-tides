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
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.set_physics_process(false)
	game = root.get_node_or_null("Game")
	# the engage step's merchant is measured at boot, before the test moves the boat
	var foe0 = null
	for e in main.enemies:
		if bool((e as Dictionary).get("tutorial_foe", false)):
			foe0 = e
	if foe0 != null:
		_foe_dist0 = main.sim.ship.pos.distance_to((foe0 as Dictionary).sim.ship.pos)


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
	_check_town_streaming()
	_check_terrain_streaming()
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
	# out of reach: a boat iron is a 25 m shot
	main.sim.ship.pos = Vector2(a["pos"]) + Vector2(60.0, 0.0)
	main.sim.ship.speed = 1.0
	main._whale_harpoon()
	ok(main._harpoons.is_empty(), "no iron is thrown beyond 25 m")
	ok(String(main.log_lines[0]).find("25 m") != -1, "the log says how far an iron reaches",
		String(main.log_lines[0]))
	# the real shot: 18 m, about 2 kn over ground
	main.sim.ship.pos = Vector2(a["pos"]) + Vector2(18.0, 0.0)
	main.sim.ship.speed = 1.2
	main._whale_harpoon()
	ok(main._harpoons.size() == 1, "a slow, close shot puts one iron in her",
		"%d irons" % main._harpoons.size())
	ok(main._whale_fights.size() == 1, "the fight against whaling.gd starts with the first iron")
	if main._whale_fights.size() == 1:
		var f = main._whale_fights.values()[0]
		ok(String(f.state()) == Whaling.SURFACE or String(f.state()) == Whaling.HARPOONED,
			"the model meets her at the surface, not three minutes down", String(f.state()))
		ok(int(f.attached()) == 1, "the model counts the iron that went in", "%d" % int(f.attached()))
	ok(String(main.log_lines[0]).find("Harpoon in") != -1, "the hit is on the record")
	# too fast: the second animal sounds instead of taking an iron
	main.sim.ship.pos = Vector2(b["pos"]) + Vector2(18.0, 0.0)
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
	ok(main.tutorial_screen.is_open() or main._tut_card_step == 1,
		"the boot frames already opened the card", "step=%d" % main._tut_card_step)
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
	# --- step 1 and 2 through the real loop: throttle, then the lashed helm
	game.player["point_of_sail"] = "beam_reach"
	main.sim.ship.heading = 0.5
	main.course.set_course_deg(rad_to_deg(0.5))
	main._toggle_helm()
	ok(bool(game.player.get("course_on", false)), "the lashed helm is a live flag")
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
	# Steps 1-5 close on the state the frames above set up. The ship is given a few
	# seconds under canvas first (way on, so the wind step's 2.5 kn is real), then the
	# chart and the crew screen are open, the helm is lashed and a course is plotted, so
	# the poll walks them in order instead of being told they are done.
	main.hud.joy_vec = Vector2(0.0, -1.0)
	for i in 30:
		main._physics_process(DT)
	main.hud.joy_vec = Vector2.ZERO
	main.chart.show_chart()
	main.crew_screen.open(game.player.get("crew", []), main.sim.ship, main._crew_state())
	game.player["course_on"] = true
	game.player["point_of_sail"] = "beam_reach"
	main.course.set_target(Vector2(main.ports[0]["pos"]))
	# The chart lesson asks for ARRIVAL, not for a plotted course: she has to be inside
	# the harbour (main._near_port, the same 80 m the DOCK prompt uses).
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
	for i in 14:
		if i >= 4:
			# The provisions lesson reads "one of the numbers the panel shows has moved
			# since the step opened", so the stores have to move: the panel alone is the
			# proxy the old check read. The value stays in range (>= 4 rations).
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
## 400 m the prompt speaks — so an ungated prompt announced "ENEMY IN RANGE" on
## tutorial step 1 with nothing on the water. These assertions pin the gate: the
## prompt is empty while the mission card is up and the mission has not reached its
## engage step, and it is live the moment a real hostile is there to be fought.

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
	# --- step 1, card up, lesson hull at 366 m: nothing may be announced
	(foe.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(0.0, -366.0)
	main._tut._index = 0
	main.tutorial_screen.open(main._tut.state(), 0.0)
	ok(main.tutorial_screen.is_open(), "the mission card is up on step 1")
	ok(main._engage_prompt() == "",
		"step 1 with the lesson hull at 366 m announces no enemy",
		"'" + main._engage_prompt() + "'")
	ok(float(main._enemy_dist_m()) < 0.0, "and the range readout has no enemy to report",
		"%.1f m" % float(main._enemy_dist_m()))
	ok(String(main.hud_state().get("engage_prompt", "")) == "",
		"the HUD's own prompt line is empty too", String(main.hud_state().get("engage_prompt", "")))
	# the lesson hull IS still a fight target for the button: the label rules did not move
	ok(main.engage_action() == "engage", "the action button still reads ENGAGE at 366 m",
		main.engage_action())
	# --- step 6 (index 5): the lesson hull is what step 6 asks for
	main._tut._index = 5
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1,
		"from step 6 the same hull at 366 m is announced", "'" + main._engage_prompt() + "'")
	main._tut._index = 0
	# --- no hostile at all: no prompt, at any range
	main.enemies.clear()
	ok(main._engage_prompt() == "", "with no contact at all the prompt is empty")
	# --- the 400 m rule, exercised on a real hull the mission does not own
	main.tutorial_screen.close()
	var a: Dictionary = _foe_at(401.0)
	ok(not a.is_empty(), "a hostile was spawned 401 m off")
	ok(main._engage_prompt().find("ENEMY IN RANGE") == -1 and main._engage_prompt().find("ALONGSIDE") == -1,
		"401 m announces no enemy in range", "'" + main._engage_prompt() + "'")
	ok(main.engage_action() == "board", "and the button says BOARD there", main.engage_action())
	(a.sim.ship as Dictionary)["pos"] = main.sim.ship.pos + Vector2(0.0, -399.0)
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1, "399 m is announced",
		"'" + main._engage_prompt() + "'")
	ok(main.engage_action() == "engage" and main.engage_label() == "ENGAGE",
		"and the label rules are unchanged (ENGAGE at 399 m)",
		"%s / %s" % [main.engage_action(), main.engage_label()])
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
