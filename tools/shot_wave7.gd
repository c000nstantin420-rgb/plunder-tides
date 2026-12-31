extends SceneTree

## Wave-7 shots: a real broadside, the grapple/boarding pass, a taken prize, and the ocean.
## usage: DISPLAY=:99 godot --path . --script tools/shot_wave7.gd


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _spawn_foe(main, id: String, off: Vector2):
	main._spawn_ship("naval", id, main.sim.ship.pos + off)
	var foe = null
	for e in main.enemies:
		if not bool(e.get("dead", false)) and not bool(e.get("captured", false)):
			foe = e
	return foe


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(25)

	var foe = null
	main._spawn_ship("naval", "fisher", main.sim.ship.pos + Vector2(150.0, -30.0))
	for e in main.enemies:
		if not bool(e.get("dead", false)):
			foe = e
	if foe == null:
		print("NO FOE")
		quit(1)
		return
	main._open_duel(foe)
	if main.duel == null:
		print("NO DUEL")
		quit(1)
		return

	# --- 1. broadside: fire both sides by hand, catch the smoke while it is up
	main.duel.set_range_m(120.0)
	main.combat.press("FIRE")
	await _frames(1)
	await _shot("res://shots/w7_volley_a.png")
	main.duel.fire("them", "round")
	await _frames(2)
	await _shot("res://shots/w7_volley.png")

	# --- 2. prize: a holed captain strikes; TAKE books the haul
	main.combat.close()
	main.duel = null
	var foe_p = _spawn_foe(main, "fisher", Vector2(90.0, 10.0))
	main._open_duel(foe_p)
	main.duel.set_range_m(80.0)
	main.duel.them_sim.ship["hull"] = 20.0
	main.duel.set_morale("them", 0.05)
	for i in 900:
		main.duel.step(0.05)
		if main.duel.enemy_strikes():
			break
	print("STRIKES ", main.duel.enemy_strikes(), " morale=", main.duel.enemy_morale(),
		" them_hull=", main.duel.state().get("them", {}).get("hull", -1))
	main.combat.press("TAKE")
	await _frames(6)
	var st: Dictionary = main.duel.state() if main.duel != null else {}
	var g2 = root.get_node_or_null("Game")
	print("AFTER prize ended=", st.get("ended", "-"), " gold=", int(g2.player.get("gold", 0)) if g2 != null else -1)
	await _shot("res://shots/w7_prize.png")

	# --- 3. boarding: fresh foe, grapple, melee
	main.combat.close()
	main.duel = null
	var foe_b = _spawn_foe(main, "sloop_a", Vector2(-120.0, 25.0))
	main._open_duel(foe_b)
	main.duel.set_range_m(25.0)
	var g: Dictionary = main.duel.grapple()
	print("GRAPPLE ", g)
	for i in 40:
		main.duel.boarding_round(0.1)
		if i % 8 == 0:
			await process_frame
	print("BOARDING ", main.duel.state().get("boarding", {}))
	await _shot("res://shots/w7_boarding.png")

	# --- 4. ocean: high and wide over open water, wind up
	main.set_process(false)
	main.set_physics_process(false)
	main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
	await _frames(2)
	main.cam_rig.dist = 190.0
	main.cam_rig.pitch_deg = 42.0
	for i in 30:
		main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
		await process_frame
	await _shot("res://shots/w7_ocean.png")

	print("DONE")
	quit(0)
