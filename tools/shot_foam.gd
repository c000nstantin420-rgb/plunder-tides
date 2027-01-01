extends SceneTree
## Foam shots (wave 8): the same gameplay camera (dist 120, pitch 38, fov 38,
## 1280x800) at a calm and at a stiff breeze, so the frames can be diffed for
## whitecap pixels. usage:
##   DISPLAY=:99 godot --path . --script tools/shot_foam.gd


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
	main.cam_rig.dist = 120.0
	main.cam_rig.pitch_deg = 38.0
	for pair in [[6.0, "res://shots/w8_foam_calm.png"], [16.0, "res://shots/w8_foam_gale.png"],
			[16.0, "res://shots/w8_foam_noglint.png"]]:
		var wind: float = pair[0]
		main.water.set_wind(wind, Vector2(1, 0.25).normalized())
		# the third shot puts the sun behind the camera, so the foam cannot hide
		# inside the glint
		if String(pair[1]).find("noglint") >= 0:
			main.water.set_sun(200.0, 25.0)
		else:
			main.water.set_sun(12.0, 30.0)
		for i in 24:
			main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y))
			main.water.set_wave_time(main.world_time + float(i) * 0.05)
			await process_frame
		await _shot(String(pair[1]))
	print("DONE")
	quit(0)
