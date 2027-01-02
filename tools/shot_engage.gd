extends SceneTree

## Frames for the one-combat change:
##   1. the sea view with a hostile inside 400 m — the muted ENEMY IN RANGE · ENGAGE
##      prompt, the ENEMY nnn m readout and the action button relabelled ENGAGE;
##   2. the side-view battle screen that the same press opens (BREAK OFF in the band).
##
## usage: DISPLAY=:99 godot --path . --script tools/shot_engage.gd
##
## The sea view is frozen the way the skill prescribes: main.set_physics_process(false)
## stops _refresh_focus, so the camera is re-aimed by hand every awaited frame and the
## ocean is fed the wind once (otherwise the water falls back to shader TIME and the
## frame reads as dead calm).

var main = null
var foe = null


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


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 25:
		await process_frame

	foe = main._closest_enemy(1.0e9)
	if foe == null:
		main._spawn_ship("merchant", "fisher", main.sim.ship.pos + Vector2(0.0, -300.0))
		for i in 3:
			await process_frame
		foe = main._closest_enemy(1.0e9)
	if foe == null:
		print("SHOT no enemy to frame")
		quit(1)
		return
	# a fit player and a lesson hull that will not shoot the frame away
	main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
	main.sim.ship["sunk"] = false
	foe.sim.ship["hull"] = float(foe.sim.ship.get("hull_max", 42.0))

	# 350 m off, on open water, so the HUD reads ENEMY IN RANGE and the button ENGAGE
	var placed: bool = false
	for i in 24:
		var a: float = TAU * float(i) / 24.0
		var p: Vector2 = foe.sim.ship.pos + Vector2(cos(a), sin(a)) * 350.0
		if main.world == null or not main.world.is_land(p.x, p.y):
			main.sim.ship.pos = p
			placed = true
			break
	print("SHOT placed=", placed, " dist=", int(main.sim.ship.pos.distance_to(foe.sim.ship.pos)))
	main.sim.ship["sail_open"] = 0.8
	main.hud.set_dialog({})
	main.hud.joy_vec = Vector2.ZERO
	if main.tutorial_screen != null:
		main.tutorial_screen.close()
	if main.hud.onboarding != null:
		main.hud.onboarding.close()
	main._tip = ""

	# freeze the sea: keep the camera where the player is, feed the ocean the wind once
	main.set_physics_process(false)
	var cam = main.cam_rig
	var wf: Dictionary = main._wind_cache
	main.water.set_wind(float(wf.get("speed", 8.0)), wf.get("dir", Vector2(1, 0)))
	for i in 8:
		cam.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
		await process_frame
	main.water.set_wave_time(main.world_time)
	cam.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
	await process_frame
	print("SHOT action=", main.engage_action(), " label=", main.engage_label(),
		" prompt=[", main._engage_prompt(), "]", " dist=", int(main._enemy_dist_m()),
		" btn=", String(main.hud.get_node_or_null("ActionBtn").text))
	await _shot("res://shots/x2_engage_prompt.png")

	# the same press, through the game's own path: the side screen opens
	main._engage()
	for i in 10:
		cam.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
		await process_frame
	var st: Dictionary = main.combat.state() if main.combat != null else {}
	var btns: Dictionary = st.get("buttons", {})
	var labels: Array = []
	for k in btns:
		labels.append(String(k))
	labels.sort()
	print("SHOT duel_open=", main.combat.is_open(), " range=", int(main.duel.state().get("range")),
		" buttons=", str(labels), " layout=", str(st.get("layout", {}).get("horizon", -1.0)))
	await _shot("res://shots/x2_side_duel.png")

	# and the BREAK OFF path actually returns to the sea 180..260 m apart
	if main.combat != null and main.combat.is_open():
		main.combat.press("cease")
		main._combat_open(0.016)
		print("SHOT broke_off dist=", int(main.sim.ship.pos.distance_to(foe.sim.ship.pos)),
			" reload=", "%.1f" % main._reload_t, " duel=", main.duel, " open=", main.combat.is_open())
	print("DONE")
	quit(0)
