extends SceneTree
## World-only port-town shots: the town at 120 m, 60 m, 34 m and 14 m with every HUD,
## tutorial card and overlay removed from the tree.
##
## Hiding a CanvasLayer by setting `visible = false` is not enough here: the tutorial
## screen opens itself from its own `_process`, so it paints straight back over the frame.
## This tool removes every CanvasLayer from the scene tree instead (remove_child stops
## its processing and takes it and everything under it out of the canvas), then proves it
## by counting the CanvasLayers still in the tree before shooting.
##
## Run: DISPLAY=:99 godot --path . --script tools/shot_town2.gd

const SHOT_DIST := [120.0, 60.0, 34.0, 14.0]


func _initialize() -> void:
	call_deferred("_run")


## Remove every CanvasLayer below `node` (and every CanvasLayer the removal would leave
## behind, recursively). Returns how many were removed.
func _remove_canvas_layers(node: Node) -> int:
	var removed: int = 0
	for child in node.get_children():
		if child is CanvasLayer:
			node.remove_child(child)
			removed += 1
			continue
		removed += _remove_canvas_layers(child)
	return removed


## Count the CanvasLayers still in the live tree under `node`.
func _count_canvas_layers(node: Node) -> int:
	var total: int = 0
	for child in node.get_children():
		if child is CanvasLayer:
			total += 1
		total += _count_canvas_layers(child)
	return total


## The floating port-name labels are world-space Label3D nodes, not CanvasLayers, but they
## are still UI ink over the town; remove them too so the frame is the world and nothing else.
func _remove_labels(node: Node) -> int:
	var removed: int = 0
	for child in node.get_children():
		if child is Label3D:
			node.remove_child(child)
			removed += 1
			continue
		removed += _remove_labels(child)
	return removed


func _aim(main, target: Vector2, focus_y: float, dist: float) -> void:
	main.set_process(false)
	main.set_physics_process(false)
	main.cam_rig.dist = dist
	main.cam_rig.set_focus(Vector3(target.x, focus_y, target.y), true)


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png(path)
	print("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame

	# the world has to exist before the shot; wait until at least one town is built
	for i in 240:
		if not main.towns.is_empty():
			break
		await process_frame
	if main.towns.is_empty():
		print("SHOT_TOWN2_ERROR no town was built")
		quit(1)
		return

	# stop the game and the tutorial clock first, then take every CanvasLayer out of the
	# tree. remove_child() makes the node unparented, so it is no longer in the tree and
	# cannot be drawn or process itself.
	main.set_process(false)
	main.set_physics_process(false)
	if main.cam_rig != null:
		main.cam_rig.set_process(false)
	var removed: int = _remove_canvas_layers(main)
	var labels: int = _remove_labels(main)
	var left: int = _count_canvas_layers(root)
	print("SHOT_TOWN2 canvas_layers_removed=%d canvas_layers_left=%d labels_removed=%d" % [
		removed, left, labels])

	var key: String = ""
	for k in main.towns.keys():
		key = String(k)
		break
	var mesh: ArrayMesh = main.towns[key].mesh
	var arr: Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var acc := Vector3.ZERO
	var n: int = 0
	for v in arr:
		if v.y > 2.0:
			acc += v
			n += 1
	if n == 0:
		for v in arr:
			acc += v
		n = arr.size()
	var centre := Vector3(acc.x / float(maxi(n, 1)), acc.y / float(maxi(n, 1)),
		acc.z / float(maxi(n, 1)))
	var ground_y: float = 0.0
	if main.world != null and main.world.has_method("height"):
		ground_y = float(main.world.height(centre.x, centre.z))
	var focus_y: float = maxf(ground_y, centre.y) + 1.5
	print("SHOT_TOWN2 town=%s centre=(%.1f, %.1f, %.1f) ground_y=%.1f focus_y=%.1f building_verts=%d" % [
		key, centre.x, centre.y, centre.z, ground_y, focus_y, n])

	for d in SHOT_DIST:
		var dist: float = float(d)
		_aim(main, Vector2(centre.x, centre.z), focus_y, dist)
		# let the (now unparented) UI nodes stop touching the tree and let the camera settle
		for i in 6:
			main.cam_rig.set_focus(Vector3(centre.x, focus_y, centre.z), true)
			await process_frame
		if _count_canvas_layers(root) != 0:
			_remove_canvas_layers(main)
		await _shot("res://shots/town2_%d.png" % int(dist))

	print("SHOT_TOWN2_DONE")
	quit(0)
