extends SceneTree
## Wake frames at the gameplay camera (pitch 56, dist 120, fov 38, 1280x800):
##   shots/wake_under_way.png  the ship under way at 6 kn from astern, wake behind her
##   shots/wake_turn.png       the same ship in a hard turn, the wake curving with her
##
## Every CanvasLayer in the tree is removed (not hidden) before the frames are taken, so
## the shots are the sea, the ship and the wake only. The ship is driven through the real
## main._physics_process() at a fixed 1/60 s step, so the wake is fed exactly the way the
## game feeds it (stern position + speed each step) and the sea clock, the wind and the
## ship's ride on the swell are the game's own.
##
## usage: DISPLAY=:99 godot --path . --script tools/shot_wake.gd

const KN_MS: float = 0.514444
const TARGET_KN: float = 6.0
const DT: float = 1.0 / 60.0
## Open water 280 m in every direction, a broad reach off the wind: the wake trails
## straight down-screen toward the camera and no island is in the frame.
const START_POS: Vector2 = Vector2(347.0, -24.0)
const HEADING_DEG: float = 0.0
const STRAIGHT_S: float = 14.0           # long enough for the foam to reach its 9..14 s life
## A hard sustained turn: at 6 kn the turning circle is ~5 m across and the 30 m wake
## wraps it more than once, so the arms cross the foam laid before the turn.
const TURN_DEG_S: float = 27.0
const TURN_S: float = 6.0

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


## Remove every CanvasLayer in the tree (the HUD, the screens, the tooltip, the fade).
func _strip_canvas_layers(node: Node) -> int:
	var removed: int = 0
	var kids: Array = node.get_children()
	for c in kids:
		if c is CanvasLayer:
			node.remove_child(c)
			removed += 1
		else:
			removed += _strip_canvas_layers(c)
	return removed


## Advance the game by `seconds` at a fixed 1/60 s step without rendering every step.
func _advance(main, seconds: float) -> void:
	var steps: int = int(round(seconds / DT))
	for i in steps:
		main._physics_process(DT)


func _speed_kn(main) -> float:
	return absf(float(main.sim.ship.speed)) / KN_MS


## Tune the throttle multiplier so the ship holds TARGET_KN on this heading. The wind
## gusts, so the speed wanders a little; the loop lands it inside 0.1 kn.
func _tune_speed(main, game) -> float:
	var mult: float = float(game.player.get("speed_mult", 1.0))
	var kn: float = 0.0
	for attempt in 8:
		game.player["speed_mult"] = mult
		_advance(main, 2.0)
		kn = _speed_kn(main)
		if absf(kn - TARGET_KN) < 0.1:
			return kn
		mult = clampf(mult * TARGET_KN / maxf(kn, 0.2), 0.02, 6.0)
	game.player["speed_mult"] = mult
	_advance(main, 2.0)
	return _speed_kn(main)


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(25)
	var game = root.get_node_or_null("Game")
	var vp: Vector2 = root.get_viewport().get_visible_rect().size
	print("viewport ", vp, "  ship ", main.shipdef.get("id", "?"), "  beam ",
		float((main.shipdef.get("size", {}) as Dictionary).get("beam", 0.0)))

	# 1. every CanvasLayer out of the tree
	var removed: int = _strip_canvas_layers(root)
	ok(removed > 0, "every CanvasLayer was removed from the tree", "%d removed" % removed)
	var left: int = 0
	var stack: Array = [root]
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		for c in n.get_children():
			if c is CanvasLayer:
				left += 1
			stack.append(c)
	ok(left == 0, "no CanvasLayer is left in the tree", "%d" % left)

	# 2. the gameplay camera
	main.cam_rig.dist = 120.0
	main.cam_rig.pitch_deg = 56.0
	ok(absf(main.cam_rig.dist - 120.0) < 0.01 and absf(main.cam_rig.pitch_deg - 56.0) < 0.01
		and absf(main.cam_rig.cam.fov - 38.0) < 0.01, "the camera is at the gameplay numbers",
		"dist %.0f pitch %.0f fov %.0f" % [main.cam_rig.dist, main.cam_rig.pitch_deg, main.cam_rig.cam.fov])

	# 3. drive the real loop: open water, heading, throttle, speed
	main.set_physics_process(false)
	main.sim.ship.pos = START_POS
	main.sim.ship.heading = deg_to_rad(HEADING_DEG)
	main.wake.clear()
	main.cam_rig.set_focus(Vector3(START_POS.x, 0.0, START_POS.y), true)
	main.hud.joy_vec = Vector2(0.0, -1.0)
	var kn: float = _tune_speed(main, game)
	ok(absf(kn - TARGET_KN) < 0.15, "the ship holds 6 kn", "%.2f kn" % kn)

	# 4. straight leg: the foam reaches its full life
	_advance(main, STRAIGHT_S)
	var st: Dictionary = main.wake.stats()
	var patches: Array = st.get("arm_patches", [[], []])
	ok(int(st.get("station_count", 0)) > 10, "the wake is laid along the leg", "%d stations" % int(st.get("station_count", 0)))
	ok((patches[0] as Array).size() >= 2 and (patches[0] as Array).size() <= 5
		and (patches[1] as Array).size() >= 2 and (patches[1] as Array).size() <= 5,
		"both arms break into 2..5 patches", "%d / %d" % [(patches[0] as Array).size(), (patches[1] as Array).size()])
	ok(main.wake.mesh != null, "the wake mesh is built")

	# 5. frame 1: under way at 6 kn, from astern
	main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y), true)
	await _frames(3)
	await _shot("res://shots/wake_under_way.png")
	var cam: Camera3D = main.cam_rig.cam
	var wv: PackedVector3Array = (main.wake.mesh.surface_get_arrays(0) as Array)[Mesh.ARRAY_VERTEX]
	var lo := Vector2(1.0e9, 1.0e9)
	var hi := Vector2(-1.0e9, -1.0e9)
	for v in wv:
		var sp: Vector2 = cam.unproject_position(Vector3(v.x, v.y, v.z))
		lo = Vector2(minf(lo.x, sp.x), minf(lo.y, sp.y))
		hi = Vector2(maxf(hi.x, sp.x), maxf(hi.y, sp.y))
	print("UNDER WAY  kn=%.2f  heading=%.1f  stations=%d  verts=%d  screen bbox %.0f x %.0f px" % [
		_speed_kn(main), rad_to_deg(float(main.sim.ship.heading)), int(st.get("station_count", 0)),
		wv.size(), hi.x - lo.x, hi.y - lo.y])

	# 6. a hard turn to port and back: the wind is off the starboard quarter, so she keeps
	# her way through the turn, and the wake laid on the way out is crossed by the arms
	# laid on the way back
	var turn_joy: float = clampf(TURN_DEG_S / (float(main.shipdef.get("turn", 1.8)) * 57.2958), 0.0, 1.0)
	var h0: float = float(main.sim.ship.heading)
	var h_last: float = h0
	var swept: float = 0.0
	main.hud.joy_vec = Vector2(-turn_joy, -1.0)
	for i in int(round(TURN_S / DT)):
		main._physics_process(DT)
		var h: float = float(main.sim.ship.heading)
		swept += absf(angle_difference(h_last, h))
		h_last = h
	main.hud.joy_vec = Vector2(turn_joy, -1.0)
	for i in int(round(TURN_S / DT)):
		main._physics_process(DT)
		var h: float = float(main.sim.ship.heading)
		swept += absf(angle_difference(h_last, h))
		h_last = h
	var rate: float = rad_to_deg(swept) / (2.0 * TURN_S)
	var turned: float = rad_to_deg(angle_difference(h0, float(main.sim.ship.heading)))
	ok(rate > 4.0, "the turn is harder than 4 deg/s", "%.1f deg/s, %.0f deg swept" % [rate, rad_to_deg(swept)])
	var st2: Dictionary = main.wake.stats()
	var cr: int = main.wake.model.crossings()
	ok(cr >= 1, "the turning wake leaves a crossing pattern", "%d crossings" % cr)
	main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y), true)
	await _frames(3)
	await _shot("res://shots/wake_turn.png")
	print("TURN  kn=%.2f  heading=%.1f  rate=%.1f deg/s  crossings=%d  stations=%d" % [_speed_kn(main),
		rad_to_deg(float(main.sim.ship.heading)), rate, cr, int(st2.get("station_count", 0))])

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
