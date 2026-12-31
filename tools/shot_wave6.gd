extends SceneTree

## Offline screenshots for the wave-6 features: helm/course panel with the route preview,
## and the side-view battle screen. Same rig as tools/shot_town.gd.
## usage: godot --path . --script tools/shot_wave6.gd


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 25:
		await process_frame

	# --- 1. helm panel + route preview: plot a course at the nearest port
	main.hud.set_dialog({})
	if main.course != null and not main.ports.is_empty():
		var best: Dictionary = {}
		var bd: float = 1e9
		for p in main.ports:
			var d: float = main.sim.ship.pos.distance_to(p["pos"])
			if d < bd:
				bd = d
				best = p
		if not best.is_empty():
			main.course.set_target(best["pos"])
			main.course.set_autopilot(true)
			var g = root.get_node_or_null("Game")
			if g != null:
				g.player["course_on"] = true
			print("TARGET ", best.get("name", "?"), " dist=", int(bd))
	main.hud.joy_vec = Vector2(0, -0.8)
	for i in 40:
		await process_frame
	print("COURSE has_target=", main.course.has_target(), " target=", main.course.target(),
		" route=", main.course.route_points(main.sim.ship.pos, 24).size())
	var st: Dictionary = main.hud_state()
	var rt = st.get("route", null)
	print("ROUTE ", typeof(rt), " ", (rt.get("points", []).size() if rt is Dictionary else -1), " pts=", (rt.get("points", []) if rt is Dictionary else []))
	await _shot("res://shots/w6_helm.png")

	# --- 2. side-view battle: spawn a cutter 180 m off and engage
	var e_pos: Vector2 = main.sim.ship.pos + Vector2(180.0, -40.0)
	main._spawn_ship("naval", "fisher", e_pos)
	var foe = null
	for e in main.enemies:
		if not bool(e.get("dead", false)):
			foe = e
	if foe != null:
		print("PRE hull=", main.sim.ship.hull, " foe=", foe.get("def_id", "?"), " foe_hull=", foe.sim.ship.hull)
		main._open_duel(foe)
		print("POST duel=", main.duel != null, " range=", main.duel.range_m() if main.duel != null else -1.0)
		if main.duel != null:
			print("POST state ended=", main.duel.state().get("ended", ""), " me=", main.duel.state().get("me", {}).get("hull", -1), " them=", main.duel.state().get("them", {}).get("hull", -1))
	for i in 22:
		await process_frame
		if i % 15 == 0 and main.duel != null:
			var s: Dictionary = main.duel.state()
			print("T", i, " me.hull=", s.get("me", {}).get("hull", -1), " them.hull=", s.get("them", {}).get("hull", -1),
				" range=", int(s.get("range", -1)), " ended=", s.get("ended", ""))
	await _shot("res://shots/w6_combat1.png")

	# let the guns run a while so balls are in the air
	for i in 30:
		await process_frame
	await _shot("res://shots/w6_combat2.png")

	# --- 3. close-up on the player ship: the black flag at the stern
	if main.combat != null:
		main.combat.close()
	main.set_process(false)
	main.set_physics_process(false)
	main.cam_rig.dist = 26.0
	for i in 25:
		main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
		await process_frame
	await _shot("res://shots/w6_flag.png")

	if main.duel != null:
		print("DUEL state=", main.duel.state())
	print("DONE")
	quit(0)
