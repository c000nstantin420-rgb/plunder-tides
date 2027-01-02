extends SceneTree
## HUD-free frames of the player ship at the gameplay camera, plus a rendered-pixel census,
## to prove the square sails read (they used to sit edge-on: bracing square, from a heading
## at right angles to the hull axis the whole rig collapsed to a sliver).
##
##   * every CanvasLayer is REMOVED from the tree (visible = false left a tutorial card in an
##     earlier rig's frame);
##   * the ship is parked on open water under full sail and re-pinned every frame (main's own
##     physics owns the node transform, so freezing the sim leaves the camera looking nowhere);
##   * the player's own hull at dist 120 and 30 from headings 0/90/180/270 ->
##     shots/ship3_<dist>_h<hdg>.png, then the same run on square-rigged hulls
##     (brig, galleon) swapped in as the player ship -> shots/ship3_<class>_<dist>_h<hdg>.png;
##   * per frame: ship bbox in px, sail px, sail share, rigging px, hull px, gunport px and
##     the widest horizontal sail run (the "band");
##   * a second, flat "mask" pass re-colours every vertex with a part id (hull grey, sails
##     magenta, rigging green, gunports orange), so each part is counted exactly instead of
##     being guessed from lighting. The mask numbers are the evidence; the lit bands are only
##     a cross-check.
##
## usage: DISPLAY=:98 $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --path . \
##            --script tools/shot_ship3.gd

const DISTS := [120.0, 30.0]
const HEADINGS := [0.0, 90.0, 180.0, 270.0]
const OUT_DIR := "res://shots/"
## The square-rigged hulls the sails have to read on. The brig is the smallest, so its
## numbers are the hard case; the galleon is the ship most players will actually sail.
const SQUARE_HULLS := ["brig_a", "galleon_a"]

const B_NONE := 0
const B_HULL := 1
const B_SAIL := 2
const B_RIG := 3
const B_PORT := 4
const B_COUNT := 5

const ID_COLS := [
	Color(0.10, 0.10, 0.30),   # B_NONE
	Color(0.55, 0.55, 0.58),   # B_HULL
	Color(1.00, 0.10, 0.85),   # B_SAIL
	Color(0.10, 1.00, 0.15),   # B_RIG
	Color(1.00, 0.55, 0.00),   # B_PORT
]

var main = null
var _orphans: Array = []
var _rows: Array = []
var _id_cache: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## Remove every CanvasLayer from the tree. Not visible = false: a hidden layer still drew
## its children in an earlier rig, which is how a "clean" shot came back with a tutorial card.
func _strip_ui() -> void:
	var layers: Array = root.find_children("*", "CanvasLayer", true, false)
	for n in layers:
		var p: Node = n.get_parent()
		if p != null:
			p.remove_child(n)
			_orphans.append(n)


func _open_water(from: Vector2) -> Vector2:
	var world = main.world
	if world == null:
		return from
	var offs: Array = [-60.0, 0.0, 60.0]
	for r in range(0, 801, 40):
		var n: int = 1 if r == 0 else 12
		for i in n:
			var a: float = TAU * float(i) / float(n)
			var p: Vector2 = from + Vector2(cos(a), sin(a)) * float(r)
			var clear: bool = true
			for dx in offs:
				for dz in offs:
					if world.is_land(p.x + float(dx), p.y + float(dz)):
						clear = false
						break
				if not clear:
					break
			if clear:
				return p
	return from


func _parts() -> Dictionary:
	var out: Dictionary = {"hull": null, "sails": null, "flag": null, "node": null}
	var node = main.sim.ship.get("node", null)
	if node == null:
		return out
	out["node"] = node
	for c in node.get_children():
		if not (c is MeshInstance3D):
			continue
		var nm: String = String(c.name)
		if nm == "Sails":
			out["sails"] = c
		elif nm == "PirateFlag":
			out["flag"] = c
		elif nm == "Marker" or nm == "Crew":
			continue
		elif out["hull"] == null:
			out["hull"] = c
	return out


func _ship_aabb(parts: Dictionary) -> AABB:
	var xf: Transform3D = (parts["node"] as Node3D).global_transform
	var box: AABB = AABB()
	var first: bool = true
	for k in ["hull", "sails", "flag"]:
		var mi = parts[k]
		if mi == null or (mi as MeshInstance3D).mesh == null:
			continue
		var local: AABB = (mi as MeshInstance3D).mesh.get_aabb()
		if local.size.length_squared() < 0.0001:
			continue
		var wb: AABB = xf * local
		if first:
			box = wb
			first = false
		else:
			box = box.merge(wb)
	return box


func _aabb_corners(b: AABB) -> Array:
	var out: Array = []
	for i in 8:
		out.append(Vector3(
			b.position.x + (b.size.x if (i & 1) != 0 else 0.0),
			b.position.y + (b.size.y if (i & 2) != 0 else 0.0),
			b.position.z + (b.size.z if (i & 4) != 0 else 0.0)))
	return out


func _proj_rect(parts: Dictionary, cam: Camera3D, img_w: int, img_h: int) -> Array:
	## True silhouette bounds: the mesh vertices themselves, not the AABB corners (the AABB
	## of a 40 m hull projects far past the ship when the camera is close).
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	var xf: Transform3D = (parts["node"] as Node3D).global_transform
	var any: bool = false
	for k in ["hull", "sails", "flag"]:
		var mi = parts[k]
		if mi == null or (mi as MeshInstance3D).mesh == null:
			continue
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var arr: Array = mesh.surface_get_arrays(s)
			if arr.size() <= Mesh.ARRAY_VERTEX:
				continue
			for v in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = xf * v
				if cam.is_position_behind(p):
					continue
				var q: Vector2 = cam.unproject_position(p)
				mn.x = minf(mn.x, q.x)
				mn.y = minf(mn.y, q.y)
				mx.x = maxf(mx.x, q.x)
				mx.y = maxf(mx.y, q.y)
				any = true
	if not any:
		return [0.0, 0.0, float(img_w - 1), float(img_h - 1)]
	return [clampf(mn.x, 0.0, float(img_w - 1)), clampf(mn.y, 0.0, float(img_h - 1)),
		clampf(mx.x, 1.0, float(img_w)), clampf(mx.y, 1.0, float(img_h))]


## The palette, banded, for the flat mask pass. Sail colours are lerped between shades, so
## the nearest palette entry wins inside a generous radius; the flag's own colour (red) is
## left as "none" because it is not one of the parts this rig counts.
func _palette_map() -> Array:
	var SM = load("res://scripts/render/ship_mesh.gd")
	var out: Array = []
	var consts: Dictionary = SM.get_script_constant_map()
	for k in consts.keys():
		if not String(k).begins_with("C_"):
			continue
		var band: int = B_HULL
		if k in ["C_SAIL", "C_SAIL_DARK", "C_SAIL_TORN"]:
			band = B_SAIL
		elif k in ["C_SHROUD", "C_RATLINE", "C_STAY"]:
			band = B_RIG
		elif k == "C_GUNPORT":
			band = B_PORT
		out.append([consts[k], band])
	return out


func _band_of_colour(c: Color, pal: Array) -> int:
	var best: int = B_NONE
	var bd: float = 1e9
	for e in pal:
		var p: Color = e[0]
		var d: float = absf(p.r - c.r) + absf(p.g - c.g) + absf(p.b - c.b)
		if d < bd:
			bd = d
			best = int(e[1])
	return best if bd <= 0.45 else B_NONE


func _id_mesh(mesh: Mesh, pal: Array) -> ArrayMesh:
	if mesh == null:
		return null
	var key: int = mesh.get_instance_id()
	if _id_cache.has(key):
		return _id_cache[key]
	var out := ArrayMesh.new()
	if mesh is ArrayMesh:
		var am: ArrayMesh = mesh
		for s in am.get_surface_count():
			var arr: Array = am.surface_get_arrays(s)
			if arr.size() > Mesh.ARRAY_COLOR:
				var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
				var nc := PackedColorArray()
				nc.resize(cols.size())
				for i in cols.size():
					nc[i] = ID_COLS[_band_of_colour(cols[i], pal)]
				arr[Mesh.ARRAY_COLOR] = nc
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_id_cache[key] = out
	return out


func _set_mask(parts: Dictionary, on: bool, pal: Array) -> void:
	for k in ["hull", "sails", "flag"]:
		var mi = parts[k]
		if mi == null:
			continue
		if on:
			if not mi.has_meta("lit_mesh"):
				mi.set_meta("lit_mesh", mi.mesh)
				mi.set_meta("lit_mat", mi.material_override)
			mi.mesh = _id_mesh(mi.mesh, pal)
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.vertex_color_use_as_albedo = true
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.albedo_color = Color(1, 1, 1, 1)
			mi.material_override = m
		else:
			mi.mesh = mi.get_meta("lit_mesh", mi.mesh)
			mi.material_override = mi.get_meta("lit_mat", null)


## Count the part mask in the crop: exact part ids for every pixel, the ship bbox, the sail
## bbox and the widest contiguous horizontal run of sail pixels (the band).
func _census(key_img: Image, rect: Rect2i) -> Dictionary:
	var w: int = rect.size.x
	var h: int = rect.size.y
	var kd: PackedByteArray = key_img.get_region(rect).get_data()
	var counts: Dictionary = {}
	for i in B_COUNT:
		counts[i] = 0
	var bx0: int = w
	var by0: int = h
	var bx1: int = -1
	var by1: int = -1
	var sx0: int = w
	var sx1: int = -1
	var best_run: int = 0
	for y in h:
		var run: int = 0
		for x in w:
			var i: int = (y * w + x) * 4
			var kr: float = float(kd[i]) / 255.0
			var kg: float = float(kd[i + 1]) / 255.0
			var kb: float = float(kd[i + 2]) / 255.0
			var m: int = B_NONE
			var bd: float = 1e9
			for j in B_COUNT:
				var c: Color = ID_COLS[j]
				var d: float = absf(c.r - kr) + absf(c.g - kg) + absf(c.b - kb)
				if d < bd:
					bd = d
					m = j
			counts[m] = int(counts[m]) + 1
			if m != B_NONE:
				bx0 = mini(bx0, x)
				by0 = mini(by0, y)
				bx1 = maxi(bx1, x)
				by1 = maxi(by1, y)
			if m == B_SAIL:
				sx0 = mini(sx0, x)
				sx1 = maxi(sx1, x)
				run += 1
				best_run = maxi(best_run, run)
			else:
				run = 0
	var ship: int = int(counts[B_HULL]) + int(counts[B_SAIL]) + int(counts[B_RIG]) + int(counts[B_PORT])
	return {
		"counts": counts, "ship": ship,
		"bbox": [bx0, by0, bx1, by1],
		"band": (sx1 - sx0 + 1) if sx1 >= 0 else 0,
		"run": best_run,
	}


func _pin(hdg: float, throttle: float) -> void:
	main.sim.ship.pos = _park
	main.sim.ship.speed = 0.0
	main.sim.ship.heading = deg_to_rad(hdg)
	main.sim.ship.sail_open = throttle
	main.cam_rig.set_focus(Vector3(_park.x, 0.0, _park.y), true)


var _park: Vector2 = Vector2.ZERO


func _capture(dist: float, hdg: float, file: String, pal: Array) -> Dictionary:
	var parts: Dictionary = _parts()
	_strip_ui()
	main.cam_rig.dist = dist
	main.cam_rig.pitch_deg = 56.0
	main.hud.joy_vec = Vector2(0.0, -1.0)
	for i in 5:
		_pin(hdg, 1.0)
		await process_frame
	_strip_ui()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	img.save_png(OUT_DIR + file)

	var cam: Camera3D = main.cam_rig.cam
	var pr: Array = _proj_rect(parts, cam, img.get_width(), img.get_height())
	var pad: int = 2
	var rx0: int = clampi(int(floor(pr[0])) - pad, 0, img.get_width() - 1)
	var ry0: int = clampi(int(floor(pr[1])) - pad, 0, img.get_height() - 1)
	var rx1: int = clampi(int(ceil(pr[2])) + pad, 1, img.get_width())
	var ry1: int = clampi(int(ceil(pr[3])) + pad, 1, img.get_height())
	var rect := Rect2i(rx0, ry0, maxi(rx1 - rx0, 1), maxi(ry1 - ry0, 1))

	# flat mask pass: same camera, part ids instead of lighting
	_set_mask(parts, true, pal)
	for i in 2:
		_pin(hdg, 1.0)
		await process_frame
	await RenderingServer.frame_post_draw
	var kimg: Image = root.get_texture().get_image()
	if kimg.get_format() != Image.FORMAT_RGBA8:
		kimg.convert(Image.FORMAT_RGBA8)
	var cen: Dictionary = _census(kimg, rect)
	_set_mask(parts, false, pal)
	await process_frame

	var counts: Dictionary = cen["counts"]
	var ship: int = int(cen["ship"])
	var sail: int = int(counts[B_SAIL])
	var row: Dictionary = {
		"file": file, "dist": dist, "heading": hdg,
		"bbox_w": float(pr[2] - pr[0]), "bbox_h": float(pr[3] - pr[1]),
		"ship_px": ship, "sail_px": sail,
		"sail_frac": float(sail) / float(maxi(ship, 1)),
		"rig_px": int(counts[B_RIG]), "hull_px": int(counts[B_HULL]),
		"port_px": int(counts[B_PORT]), "band": int(cen["band"]), "run": int(cen["run"]),
	}
	_rows.append(row)
	print("FRAME %-34s dist=%5.0f hdg=%3.0f bbox=%4.0fx%-4.0f  ship=%6d  sail=%6d (%5.1f%%)  rig=%5d  hull=%6d  port=%4d  band=%3dpx run=%3dpx"
		% [file, dist, hdg, row["bbox_w"], row["bbox_h"], ship, sail, row["sail_frac"] * 100.0,
			row["rig_px"], row["hull_px"], row["port_px"], row["band"], row["run"]])
	return row


func _run() -> void:
	var t0: int = Time.get_ticks_msec()
	var scene: PackedScene = load("res://main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(25)
	if main.get("wake") == null or main.get("sim") == null:
		print("ABORT main.tscn did not load (a script is mid-edit): scene root is %s"
			% main.get_class())
		quit(2)
		return

	_strip_ui()
	# crew figures and the map marker are not part of the hull mesh: keep them out of the
	# census so a skin-toned or red pixel cannot be counted as sailcloth.
	if main.get("crew_root") != null:
		main.crew_root.visible = false
	if main.wake != null:
		main.wake.visible = false
	if main.get("marker") != null:
		main.marker.visible = false

	_park = _open_water(main.sim.ship.pos)
	main.sim.ship.pos = _park
	main.sim.ship.speed = 0.0
	main.sim.ship.sail_open = 1.0
	main.sim.ship.heading = 0.0
	main.hud.joy_vec = Vector2(0.0, -1.0)
	var g = root.get_node_or_null("Game")
	if g != null:
		g.player["course_on"] = false
	var pal: Array = _palette_map()
	var db = root.get_node_or_null("DB")
	print("BOOT viewport=%s park=(%.0f,%.0f) hull=%s length=%.2f m" % [
		str(root.size), _park.x, _park.y,
		str((main.shipdef as Dictionary).get("id", "?")),
		float((main.shipdef as Dictionary)["size"]["length"])])

	# 1. the player's own hull, exactly as the game spawns it
	for dist in DISTS:
		for hdg in HEADINGS:
			await _capture(dist, hdg, "ship3_%d_h%03d.png" % [int(dist), int(hdg)], pal)

	# 2. square-rigged hulls swapped in as the player ship: this is the rig the bracing is
	#    for, and the frames that carry the >= 12 % / >= 35 px proof.
	for id in SQUARE_HULLS:
		if db == null:
			print("ABORT no DB autoload under --script; cannot swap in %s" % id)
			break
		var old = main.sim.ship.get("node", null)
		if old != null and old.get_parent() != null:
			old.get_parent().remove_child(old)
		main.shipdef = db.ship(id)
		main._spawn_player_visual()
		if main.get("crew_root") != null:
			main.crew_root.visible = false
		await _frames(3)
		var cls: String = String((main.shipdef as Dictionary).get("id", id))
		print("CONTROL hull=%s length=%.2f m class=%s" % [
			cls, float((main.shipdef as Dictionary)["size"]["length"]),
			str((main.sim.ship.get("built", {}) as Dictionary).get("class", "?"))])
		# a 40 m hull cannot be shot from 30 m (the camera would sit inside her rig), so
		# the close frame is per class: the point is that the cloth reads, not that the
		# camera clips through the masts.
		var near_d: float = 45.0 if String(id).begins_with("brig") else 80.0
		for dist in [120.0, near_d]:
			for hdg in HEADINGS:
				await _capture(dist, hdg,
					"ship3_%s_%d_h%03d.png" % [String(id).trim_suffix("_a"), int(dist), int(hdg)],
					pal)

	# verdict line, the numbers the assertion in tests/test_ship_models.gd mirrors
	var worst_share: float = 1.0
	var worst_band: int = 1000000
	for r in _rows:
		var f: String = String(r["file"])
		if not (f.contains("brig") or f.contains("galleon")) or int(r["dist"]) != 120:
			continue
		worst_share = minf(worst_share, float(r["sail_frac"]))
		worst_band = mini(worst_band, int(r["band"]))
	if worst_share < 1.0:
		print("SQUARE@120 worst sail share=%.1f%% (min 12) worst band=%dpx (min 35) %s"
			% [worst_share * 100.0, worst_band,
				"PASS" if worst_share >= 0.12 and worst_band >= 35 else "FAIL"])

	var out: Dictionary = {"rows": _rows, "ms": Time.get_ticks_msec() - t0}
	var f: FileAccess = FileAccess.open("res://shots/ship3_metrics.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	print("WROTE shots/ship3_metrics.json rows=%d" % _rows.size())
	print("DONE ms=%d" % (Time.get_ticks_msec() - t0))
	quit(0)
