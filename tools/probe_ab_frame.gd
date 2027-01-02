extends SceneTree
## A/B frame probe (tools/probe_ab_frame.gd): renders one real gameplay frame with
## the shipped ocean sheet and again with the previous uniform 128-cell grid, then
## saves both so the two can be diffed. The camera is the game's own, focused on the
## same point, and the sea clock is pinned, so the only difference is the sheet.
##
## Usage: DISPLAY=:99 godot --path . --script tools/probe_ab_frame.gd -- tag=coast

var _tag: String = "ab"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		var t: String = s.substr(2) if s.begins_with("--") else s
		if t.begins_with("tag="):
			_tag = t.substr(4)
	call_deferred("_run")


func _shoot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path)


func _run() -> void:
	var dev = root.get_node_or_null("GodotDevBridge")
	if dev != null:
		dev.queue_free()
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	main.hud.set_dialog({})
	# frame the first town, the way the shipped shot rig does
	var key: String = String(main.towns.keys()[0]) if main.towns.size() > 0 else ""
	var target: Vector2 = main.sim.ship.pos
	if key != "":
		var ab: AABB = (main.towns[key] as MeshInstance3D).mesh.get_aabb()
		var arr: Array = (main.towns[key] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var acc := Vector3.ZERO
		var n: int = 0
		for v in arr:
			if v.y > 2.0:
				acc += v
				n += 1
		if n > 0:
			target = Vector2(acc.x / n, acc.z / n)
	main.set_process(false)
	main.set_physics_process(false)
	main.cam_rig.dist = 110.0

	for cell in [88, 128]:
		main.water.setup(main.world, 420.0, cell)
		main.water.set_wind(13.0, Vector2(0.94, 0.34).normalized())
		main.water.set_wave_time(4.0)
		main.water.set_sun(12.0, 30.0)
		main.water.set_focus(target)
		for i in 8:
			main.cam_rig.set_focus(Vector3(target.x, 0.0, target.y), true)
			await process_frame
		await _shoot("res://shots/ab_%s_%d.png" % [_tag, cell])
	print("AB done tag=", _tag)
	quit()
