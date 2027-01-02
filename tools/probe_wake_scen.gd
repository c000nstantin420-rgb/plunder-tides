extends SceneTree
## Wake visibility probe: drives the real game loop to the gameplay camera, shoots the
## frame with the wake on and again with it hidden, and prints the per-row difference —
## the objective "is the wake on screen, and how far does it reach" measurement behind
## shots/wake_under_way.png.
##
## usage: DISPLAY=:99 godot --path . --script tools/probe_wake_scen.gd

const DT: float = 1.0 / 60.0


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _advance(main, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		main._physics_process(DT)


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(25)
	main.cam_rig.dist = 120.0
	main.cam_rig.pitch_deg = 56.0
	main.set_physics_process(false)
	main.sim.ship.pos = Vector2(347.0, -24.0)
	main.sim.ship.heading = 0.0
	main.wake.clear()
	main.hud.joy_vec = Vector2(0.0, -1.0)
	var game = root.get_node_or_null("Game")
	game.player["speed_mult"] = 0.643
	_advance(main, 16.0)
	var mi = main.wake
	main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y), true)
	await _frames(3)
	await _shot("res://shots/probe_a_shader.png")
	mi.visible = false
	await _frames(2)
	await _shot("res://shots/probe_c_hidden.png")
	# the numbers: how bright the foam is against the water, row by row
	var a: Image = Image.load_from_file("res://shots/probe_a_shader.png")
	var c: Image = Image.load_from_file("res://shots/probe_c_hidden.png")
	var w: int = a.get_width()
	var h: int = a.get_height()
	var best: float = 0.0
	var rows: int = 0
	for y in range(400, h, 4):
		var peak: float = 0.0
		for x in range(400, mini(w, 900), 2):
			var pa: Color = a.get_pixel(x, y)
			var pc: Color = c.get_pixel(x, y)
			var d: float = absf(pa.r - pc.r) + absf(pa.g - pc.g) + absf(pa.b - pc.b)
			peak = maxf(peak, d / 3.0)
		if peak > 0.02:
			rows += 1
		best = maxf(best, peak)
		print("row %4d  peak %.3f" % [y, peak])
	print("PROBE peak %.3f  rows with foam %d" % [best, rows])
	quit(0)
