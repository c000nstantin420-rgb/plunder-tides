extends SceneTree
## Clean world shots of the port town: every CanvasLayer (HUD, tutorial, overlays) hidden,
## so the buildings and streets can be judged without UI on top.

func _initialize() -> void:
	call_deferred("_run")


func _aim(main, target: Vector2, dist: float) -> void:
	main.set_process(false)
	main.set_physics_process(false)
	main.cam_rig.dist = dist
	main.cam_rig.set_focus(Vector3(target.x, 0.0, target.y))


func _shot(path: String) -> void:
	await process_frame
	await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path)


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame

	for c in main.get_children():
		if c is CanvasLayer:
			c.visible = false

	var key: String = ""
	for k in main.towns.keys():
		key = String(k)
		break
	var ab: AABB = main.towns[key].mesh.get_aabb()
	var centre := Vector2(ab.position.x + ab.size.x * 0.5, ab.position.z + ab.size.z * 0.5)
	var arr: Array = main.towns[key].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var acc := Vector3.ZERO
	var n := 0
	for v in arr:
		if v.y > 2.0:
			acc += v
			n += 1
	if n > 0:
		centre = Vector2(acc.x / n, acc.z / n)
	print("CLEAN_TOWN ", key, " centre=", centre, " building_verts=", n)

	var shots := [
		{"name": "clean_town_far.png", "dist": 120.0, "off": Vector2.ZERO},
		{"name": "clean_town_mid.png", "dist": 70.0, "off": Vector2.ZERO},
		{"name": "clean_town_close.png", "dist": 34.0, "off": Vector2(18.0, 14.0)},
		{"name": "clean_town_street.png", "dist": 26.0, "off": Vector2(-12.0, 8.0)},
	]
	for s in shots:
		_aim(main, centre + (s["off"] as Vector2), float(s["dist"]))
		for i in 4:
			await process_frame
		await _shot("res://shots/" + String(s["name"]))
	print("CLEAN_DONE")
	quit(0)
