extends SceneTree

## Offline screenshot rig: boots the real scene, aims the camera at a target and writes
## PNGs to shots/. Used when the MCP runtime session keeps dying; the game itself renders
## fine under DISPLAY=:99, only the bridge does not survive.
## usage: godot --path . --script tools/shot_town.gd


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


## Point the camera at `target` (world x/z) with the given orbit distance. main._process
## is stopped first, otherwise _refresh_focus yanks the camera back to the ship each frame.
func _aim(main, target: Vector2, dist: float) -> void:
	main.set_process(false)
	main.set_physics_process(false)
	main.cam_rig.dist = dist
	main.cam_rig.set_focus(Vector3(target.x, 0.0, target.y))


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 25:
		await process_frame

	var ab: AABB = main.towns["port_0_0"].mesh.get_aabb()
	var centre := Vector2(ab.position.x + ab.size.x * 0.5, ab.position.z + ab.size.z * 0.5)
	# The AABB spans the whole port including the pier and the breakwater, so its centre
	# can sit in open water. Average the vertices that stand above 2 m instead: that is
	# where the buildings actually are.
	var arr: Array = main.towns["port_0_0"].mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var acc := Vector3.ZERO
	var n := 0
	for v in arr:
		if v.y > 2.0:
			acc += v
			n += 1
	if n > 0:
		centre = Vector2(acc.x / n, acc.z / n)
	print("TOWN centre=", centre, " aabb=", ab, " building_verts=", n)

	var sm: Array = main.towns["port_0_0"].mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := Vector3(-1e9, -1e9, -1e9)
	for v in sm:
		lo = Vector3(minf(lo.x, v.x), minf(lo.y, v.y), minf(lo.z, v.z))
		hi = Vector3(maxf(hi.x, v.x), maxf(hi.y, v.y), maxf(hi.z, v.z))
	print("SMOKE verts=", sm.size(), " min=", lo, " max=", hi)

	var shots := [
		{"name": "off_town_110.png", "dist": 110.0, "offset": Vector2(0.0, 0.0)},
		{"name": "off_town_60.png", "dist": 60.0, "offset": Vector2(0.0, 0.0)},
		{"name": "off_smoke.png", "dist": 32.0, "offset": Vector2(26.0, 28.0)},
		{"name": "off_town_edge.png", "dist": 60.0, "offset": Vector2(-45.0, 25.0)},
	]
	for s in shots:
		_aim(main, centre + s["offset"], float(s["dist"]))
		for i in 20:
			main.cam_rig.set_focus(Vector3(centre.x + s["offset"].x, 0.0, centre.y + s["offset"].y))
			await process_frame
		await _shot("res://shots/" + str(s["name"]))

	# coastline with surf, camera on the shore itself
	_aim(main, Vector2(176.0, 88.0), 90.0)
	for i in 20:
		main.cam_rig.set_focus(Vector3(176.0, 0.0, 88.0))
		await process_frame
	await _shot("res://shots/off_coast.png")

	print("DONE")
	quit(0)
