extends SceneTree

## Probe: does the side-view duel actually draw cannonballs in flight, and do
## impacts/pops land? Drives the game's own input path (duel.fire -> screen._shoot)
## and captures consecutive frames while the fx list is non-empty.
## usage: godot --path . --script tools/shot_wave6_duel.gd

var main = null


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await process_frame

	var foe = null
	for e in main.enemies:
		if not bool(e.get("dead", false)):
			foe = e
	if foe == null:
		var e_pos: Vector2 = main.sim.ship.pos + Vector2(180.0, -40.0)
		main._spawn_ship("naval", "fisher", e_pos)
		for e2 in main.enemies:
			if not bool(e2.get("dead", false)):
				foe = e2
	if foe == null:
		print("PROBE no enemy")
		quit(1)
		return

	main._open_duel(foe)
	if main.duel == null or main.combat == null:
		print("PROBE duel did not open ", main.duel, " ", main.combat)
		quit(1)
		return
	for i in 10:
		await process_frame
	print("DUEL open range=", int(main.duel.state()["range"]))

	# Fire a full broadside through the screen's own button path.
	main.combat._shoot("round")
	print("FX after me-fire ", main.combat._fx.size())
	var gme: Dictionary = main.combat._ship_geom("me")
	print("SHIP me center=", gme["center"], " L=", int(gme["L"]), " B=", int(gme["B"]),
		" muzzle=", main.combat._muzzle("me"))
	var xs: Array = []
	for sm in main.combat._smoke:
		xs.append(int(sm["pos"].x))
	xs.sort()
	print("SMOKE n=", xs.size(), " x=", xs)
	var f0: Dictionary = main.combat._fx[0]
	print("BALL0 from=", f0["from"], " to=", f0["to"], " dur=", f0["dur"], " arc=", f0["arc"])
	for i in 12:
		await process_frame
		var fx: Array = main.combat._fx
		var mid: int = 0
		for f in fx:
			if not bool(f["done"]):
				mid += 1
		print("F", i, " fx=", fx.size(), " inflight=", mid,
			" me_hull=", int(main.duel.state()["me"]["hull"]),
			" them_hull=", int(main.duel.state()["them"]["hull"]))
		if mid >= 2 and i < 10:
			await _shot("res://shots/w6_fx_%d.png" % i)

	# enemy broadside too: step the duel until the enemy shoots on its own
	for i in 60:
		await process_frame
		var mid2: int = 0
		for f2 in main.combat._fx:
			if not bool(f2["done"]):
				mid2 += 1
		if mid2 >= 2:
			print("ENEMY-FX at frame ", i, " inflight=", mid2)
			await _shot("res://shots/w6_fx_enemy.png")
			break
	print("LOG ", main.combat._log_lines)
	print("DONE")
	quit(0)
