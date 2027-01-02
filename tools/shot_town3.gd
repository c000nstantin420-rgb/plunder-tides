extends SceneTree
## World-only port-town frames for the street/art wave, plus the frame measurements the
## parent asked for:
##
##   shots/town3_34.png, shots/town3_14.png   beauty frames, every CanvasLayer removed
##   shots/town3_34_measure.png ...            unshaded albedo frames used to classify
##                                             street pixels against wall pixels exactly
##
## The measurement is on the rendered image: street pixels (the road ribbon's two cobble
## colours) that have a building-wall pixel within one pixel, as a percentage of all street
## pixels. Under 8 % is the gate. The ribbon-end count is geometric (a rendered end has no
## pixels of its own): every terminal run end and every door-spur end must touch a built
## footprint or the quay.
##
## Run: DISPLAY=:99 godot --path . --script tools/shot_town3.gd

const PortTown = preload("res://scripts/render/port_town.gd")

const SHOT_DIST := [34.0, 14.0]


func _initialize() -> void:
	call_deferred("_run")


func _remove_canvas_layers(node: Node) -> int:
	var removed: int = 0
	for child in node.get_children():
		if child is CanvasLayer:
			node.remove_child(child)
			removed += 1
			continue
		removed += _remove_canvas_layers(child)
	return removed


func _count_canvas_layers(node: Node) -> int:
	var total: int = 0
	for child in node.get_children():
		if child is CanvasLayer:
			total += 1
		total += _count_canvas_layers(child)
	return total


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


# ------------------------------------------------------------------ image measurement

## Least-squares shade fit: is `c` a lighting-scaled version of `col`? Lighting and shadow
## multiply the albedo, so the channel RATIOS survive; the absolute level does not.
func _shade_fit(c: Color, col: Color, tol: float) -> bool:
	var den: float = col.r * col.r + col.g * col.g + col.b * col.b
	if den < 0.0001:
		return false
	var k: float = (c.r * col.r + c.g * col.g + c.b * col.b) / den
	if k < 0.15 or k > 1.6:
		return false
	var er: float = absf(c.r - col.r * k)
	var eg: float = absf(c.g - col.g * k)
	var eb: float = absf(c.b - col.b * k)
	return er <= tol and eg <= tol and eb <= tol


func _classify(img: Image, tol: float) -> Array:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var street := PackedByteArray()
	var wall := PackedByteArray()
	street.resize(w * h)
	wall.resize(w * h)
	var streets: Array = [Color(0.376, 0.336, 0.272), Color(0.336, 0.304, 0.248)]
	var walls: Array = PortTown.WALL_PALETTE
	var data: PackedByteArray = img.get_data()
	for y in h:
		for x in w:
			var i: int = (y * w + x) * 4
			var c := Color(data[i] / 255.0, data[i + 1] / 255.0, data[i + 2] / 255.0)
			# The unshaded pass renders every albedo at about half scale, so a shade fit
			# alone lets a bright plaster match a dark road. The luminance window splits
			# the warm town pixels into the carriageway band (<0.39) and the wall/roof band
			# (>=0.39), which is what makes the two classes disjoint.
			var lum: float = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			var is_street: bool = false
			if lum < 0.39:
				for sc in streets:
					if _shade_fit(c, sc, tol):
						is_street = true
						break
			if is_street:
				street[y * w + x] = 1
				continue
			if lum >= 0.39:
				for wc in walls:
					if _shade_fit(c, wc, tol):
						wall[y * w + x] = 1
						break
	return [w, h, street, wall]


func _adjacency(cls: Array) -> Array:
	var w: int = cls[0]
	var h: int = cls[1]
	var street: PackedByteArray = cls[2]
	var wall: PackedByteArray = cls[3]
	var total: int = 0
	var adj: int = 0
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var idx: int = y * w + x
			if street[idx] == 0:
				continue
			total += 1
			var hit: bool = false
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					if wall[(y + dy) * w + (x + dx)] == 1:
						hit = true
						break
				if hit:
					break
			if hit:
				adj += 1
	return [total, adj]


# ------------------------------------------------------------------ geometric ends

func _footprints(info: Dictionary) -> Array:
	var out: Array = []
	var specs: Array = info["buildings"]["specs"]
	var b_plots: Array = info["buildings"]["b_plots"]
	for i in mini(specs.size(), b_plots.size()):
		out.append({"pos": b_plots[i]["pos"],
			"size": Vector2(float(specs[i]["w"]), float(specs[i]["d"])),
			"rot": float(b_plots[i].get("rot", 0.0))})
	for pl in info.get("placed", []):
		var kind: String = String(pl["kind"])
		var size: Vector2 = pl["size"]
		match kind:
			"church":
				out.append({"pos": pl["pos"], "size": Vector2(minf(size.x, 10.0), 4.2),
					"rot": float(pl.get("rot", 0.0))})
			"market":
				out.append({"pos": pl["pos"], "size": size, "rot": float(pl.get("rot", 0.0))})
			"lighthouse":
				out.append({"pos": pl["pos"], "size": Vector2(5.2, 5.2),
					"rot": float(pl.get("rot", 0.0))})
			"wall":
				out.append({"pos": pl["pos"], "size": Vector2(size.x, 1.7),
					"rot": float(pl.get("rot", 0.0))})
			"guard":
				out.append({"pos": pl["pos"], "size": size, "rot": float(pl.get("rot", 0.0))})
	return out


func _rect_depth(pos: Vector2, size: Vector2, rot: float, p: Vector2) -> float:
	var d: Vector2 = p - pos
	var lx: float = d.dot(Vector2(cos(rot), -sin(rot)))
	var lz: float = d.dot(Vector2(sin(rot), cos(rot)))
	return minf(size.x * 0.5 - absf(lx), size.y * 0.5 - absf(lz))


func _inside(footprints: Array, p: Vector2) -> float:
	var worst: float = -999.0
	for f in footprints:
		worst = maxf(worst, _rect_depth(f["pos"], f["size"], float(f.get("rot", 0.0)), p))
	return worst


func _near_line(line: Array, p: Vector2, tol: float) -> bool:
	for i in maxi(0, line.size() - 1):
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var ab: Vector2 = b - a
		var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		if p.distance_to(a + ab * t) <= tol:
			return true
	return false


## Every terminal end (run end not shared with another run or a door spur, plus every spur
## end) must touch a footprint or the quay. Returns the misses.
func _end_misses(streets: Dictionary, footprints: Array, quay_edge: Array) -> Array:
	var out: Array = []
	var runs: Array = streets["runs"]
	var spurs: Array = streets.get("spurs", [])
	for ri in runs.size():
		var run: Array = runs[ri]
		if run.size() < 2:
			continue
		for e in [run[0], run[run.size() - 1]]:
			var p: Vector2 = e
			var shared: bool = false
			for rj in runs.size():
				if rj == ri:
					continue
				for v in runs[rj]:
					if (v as Vector2).distance_to(p) <= 0.75:
						shared = true
						break
				if shared:
					break
			if not shared:
				for sp in spurs:
					if (sp["run"][0] as Vector2).distance_to(p) <= 0.75:
						shared = true
						break
			if shared:
				continue
			if _inside(footprints, p) > -0.55:
				continue
			if quay_edge.size() >= 2 and _near_line(quay_edge, p, 2.5):
				continue
			out.append(p)
	for sp in spurs:
		var srun: Array = sp["run"]
		var q: Vector2 = srun[srun.size() - 1]
		if _inside(footprints, q) > -0.55:
			continue
		if quay_edge.size() >= 2 and _near_line(quay_edge, q, 2.5):
			continue
		out.append(q)
	return out


# ------------------------------------------------------------------ run

func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	for i in 240:
		if not main.towns.is_empty():
			break
		await process_frame
	if main.towns.is_empty():
		print("SHOT_TOWN3_ERROR no town was built")
		quit(1)
		return

	var key: String = ""
	for k in main.towns.keys():
		key = String(k)
		break
	var port: Dictionary = {}
	for p in main.ports:
		if String(p["id"]) == key:
			port = p
			break
	var info: Dictionary = PortTown.build_info(main.world, port)

	main.set_process(false)
	main.set_physics_process(false)
	if main.cam_rig != null:
		main.cam_rig.set_process(false)
	var removed: int = _remove_canvas_layers(main)
	var labels: int = _remove_labels(main)
	var left: int = _count_canvas_layers(root)
	print("SHOT_TOWN3 canvas_layers_removed=%d canvas_layers_left=%d labels_removed=%d" % [
		removed, left, labels])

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
	print("SHOT_TOWN3 town=%s centre=(%.1f, %.1f, %.1f) verts=%d" % [key, centre.x, centre.y,
		centre.z, int(info["verts"])])

	# --- beauty frames
	for d in SHOT_DIST:
		var dist: float = float(d)
		_aim(main, Vector2(centre.x, centre.z), focus_y, dist)
		for i in 6:
			main.cam_rig.set_focus(Vector3(centre.x, focus_y, centre.z), true)
			await process_frame
		if _count_canvas_layers(root) != 0:
			_remove_canvas_layers(main)
		var path: String = "res://shots/town3_%d.png" % int(dist)
		await _shot(path)

	# --- unshaded albedo pass: exact palette classification, same camera
	var unshaded := StandardMaterial3D.new()
	unshaded.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	unshaded.vertex_color_use_as_albedo = true
	unshaded.cull_mode = BaseMaterial3D.CULL_DISABLED
	var town_mi: MeshInstance3D = main.towns[key] as MeshInstance3D
	var old_mat: Material = town_mi.mesh.surface_get_material(0)
	town_mi.mesh.surface_set_material(0, unshaded)
	var env: Environment = root.world_3d.environment
	var old_bg: int = env.background_mode
	var old_bgcol: Color = env.background_color
	var old_tonemap: int = env.tonemap_mode
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var hidden: Array = []
	for node in _all_nodes(main):
		if node is MeshInstance3D and node != town_mi:
			if (node as MeshInstance3D).visible:
				(node as MeshInstance3D).visible = false
				hidden.append(node)
	for d in SHOT_DIST:
		var dist: float = float(d)
		_aim(main, Vector2(centre.x, centre.z), focus_y, dist)
		for i in 6:
			main.cam_rig.set_focus(Vector3(centre.x, focus_y, centre.z), true)
			await process_frame
		var mpath: String = "res://shots/town3_%d_measure.png" % int(dist)
		await _shot(mpath)
		var mimg: Image = root.get_texture().get_image()
		var mcls: Array = _classify(mimg, 0.035)
		var mad: Array = _adjacency(mcls)
		var mpct: float = 0.0
		if int(mad[0]) > 0:
			mpct = 100.0 * float(mad[1]) / float(mad[0])
		print("MEASURE_DIAG %s street_px=%d adjacent_to_wall=%d pct=%.2f" % [mpath, mad[0],
			mad[1], mpct])

	# --- restore and report the geometric ends
	town_mi.mesh.surface_set_material(0, old_mat)
	for node in hidden:
		(node as MeshInstance3D).visible = true
	env.background_mode = old_bg
	env.background_color = old_bgcol
	env.tonemap_mode = old_tonemap
	var misses: Array = _end_misses(info["streets"], _footprints(info),
		info["streets"]["quay_edge"])
	print("MEASURE_ENDS runs=%d spurs=%d misses=%d" % [
		(info["streets"]["runs"] as Array).size(),
		(info["streets"].get("spurs", []) as Array).size(), misses.size()])
	for m in misses:
		print("  END_MISS %s" % str(m))
	print("SHOT_TOWN3_DONE")
	quit(0)


func _all_nodes(node: Node) -> Array:
	var out: Array = [node]
	for c in node.get_children():
		out.append_array(_all_nodes(c))
	return out
