extends SceneTree

## Clean sea shots: open water, rising wind, no combat. usage: DISPLAY=:99 godot --path . --script tools/shot_sea.gd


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
	main.set_process(false)
	main.set_physics_process(false)
	main.hud.set_dialog({})
	# a stiff breeze: whitecaps need slope, and slope needs wind
	# the rig freezes main, which is what feeds the wind to the water: push it by hand
	main.water.set_wind(16.0, Vector2(1, 0.25).normalized())
	main.cam_rig.dist = 190.0
	main.cam_rig.pitch_deg = 38.0
	for i in 24:
		main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
		main.water.set_wave_time(main.world_time + i * 0.05)
		await process_frame
	await _shot("res://shots/w7_sea_wide.png")
	main.cam_rig.dist = 70.0
	main.cam_rig.pitch_deg = 30.0
	for i in 20:
		main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
		main.water.set_wave_time(main.world_time + i * 0.05)
		await process_frame
	await _shot("res://shots/w7_sea_close.png")
	print("DONE")
	quit(0)
