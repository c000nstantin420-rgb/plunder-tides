extends SceneTree
## HUD-free frames of the player ship at the gameplay camera, plus a rendered-pixel census.
##
## Why this exists: w7_ship_center.png (an older build) showed a boat that read as a flat
## cardboard cutout. This rig answers that with numbers and with frames:
##   * every CanvasLayer is REMOVED from the tree (visible = false left the tutorial card in
##     the frame in an earlier rig), so a frame is the 3D world and nothing else;
##   * the ship is parked on open water under full sail and pinned there (main._physics_process
##     owns the node transform, so the ship is re-pinned every frame instead of freezing the
##     sim — freezing it left the hull at its spawn point while the camera looked elsewhere);
##   * 4 distances x 4 headings go to shots/ship2_<dist>_h<hdg>.png, plus an idle/furled frame
##     and a 16 m sloop control at 120 m;
##   * per shot it prints the projected AABB, the hull's projected length, the waterline-to-
##     masthead height, the pixels in the hull / sail / rigging / gunport colour bands and the
##     number of gunport-dark pixels on the visible side;
##   * a second, flat "mask" pass re-colours every vertex with a part id (hull grey, sails
##     magenta, rigging green, gunports orange) so each part can be counted exactly. The lit
##     bands are then checked against that ground truth in a confusion matrix, so a band that
##     swallows the deck or misses the shrouds shows up instead of flattering the model.
##
## usage: DISPLAY=:98 $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --path . \
##            --script tools/shot_ship2.gd

const DISTS := [120.0, 60.0, 30.0, 12.0]
const HEADINGS := [0.0, 90.0, 180.0, 270.0]
const OUT_DIR := "res://shots/"

## --- rendered-pixel bands (sRGB 0..1, read back from the framebuffer) --------------------
## The ladder this scene's golden-hour sun produces, measured in shots/ship2_metrics.json:
## sailcloth ~0.95, deck ~0.73, hull planking ~0.47, tarred rigging ~0.35, gunport ~0.20.
## Strongly cool pixels are the sea, its foam and the sky at every time of day, so "cool"
## leaves the census before lightness splits the ship into its parts.
const SAIL_V := 0.82
const SAIL_V_SOFT := 0.62
const SAIL_SAT_SOFT := 0.28
const HULL_LO := 0.46
const HULL_SAT := 0.28
const RIG_LO := 0.20
const PORT_V := 0.20
const COOL := 0.06

const B_NONE := 0
const B_HULL := 1
const B_SAIL := 2
const B_RIG := 3
const B_PORT := 4
const B_COUNT := 5

## Part ids for the flat mask pass: maximally distinct from each other and from the sea.
const ID_COLS := [
	Color(0.10, 0.10, 0.30),   # B_NONE  (background / unknown)
	Color(0.55, 0.55, 0.58),   # B_HULL
	Color(1.00, 0.10, 0.85),   # B_SAIL
	Color(0.10, 1.00, 0.15),   # B_RIG
	Color(1.00, 0.55, 0.00),   # B_PORT
]

var main = null
var _orphans: Array = []
var _rows: Array = []
var _cal_done: bool = false
var _park: Vector2 = Vector2.ZERO
var _pal: Dictionary = {}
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


## Ship AABB in world space, union of the meshes actually on screen.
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


## Screen-space bounding box of a world AABB, [minx, miny, maxx, maxy].
func _proj_rect(b: AABB, cam: Camera3D) -> Array:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for p in _aabb_corners(b):
		var s: Vector2 = cam.unproject_position(p)
		mn.x = minf(mn.x, s.x)
		mn.y = minf(mn.y, s.y)
		mx.x = maxf(mx.x, s.x)
		mx.y = maxf(mx.y, s.y)
	return [mn.x, mn.y, mx.x, mx.y]


# --------------------------------------------------------------- colour bands

func _band_lit(r: float, g: float, b: float) -> int:
	var mx: float = maxf(r, maxf(g, b))
	var mn: float = minf(r, minf(g, b))
	var v: float = mx
	var s: float = 0.0 if mx <= 0.0005 else (mx - mn) / mx
	if b > r + COOL:
		return B_NONE
	if v >= SAIL_V:
		return B_SAIL
	if v >= SAIL_V_SOFT and s <= SAIL_SAT_SOFT:
		return B_SAIL
	if v >= HULL_LO and s >= HULL_SAT:
		return B_HULL
	if v >= RIG_LO:
		return B_RIG
	return B_PORT


## The palette, banded, for the flat mask pass. Sail colours are lerped between two shades in
## the cloth builder, so an exact match would drop every sail vertex; the nearest palette
## entry wins inside a generous radius and anything further away (the flag's own colour) is
## left as "none".
func _palette_map() -> Dictionary:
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
	return {"list": out}


func _band_of_colour(c: Color) -> int:
	var best: int = B_NONE
	var bd: float = 1e9
	for e in _pal["list"]:
		var p: Color = e[0]
		var d: float = absf(p.r - c.r) + absf(p.g - c.g) + absf(p.b - c.b)
		if d < bd:
			bd = d
			best = int(e[1])
	return best if bd <= 0.45 else B_NONE


## Rewrite a mesh's vertex colours into flat part ids. This is a diagnostic pass: it proves a
## part is on screen without trusting the lighting, and it is what the lit bands are checked
## against.
func _id_mesh(mesh: Mesh) -> ArrayMesh:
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
					nc[i] = ID_COLS[_band_of_colour(cols[i])]
				arr[Mesh.ARRAY_COLOR] = nc
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_id_cache[key] = out
	return out


func _set_mask(parts: Dictionary, on: bool) -> void:
	for k in ["hull", "sails", "flag"]:
		var mi = parts[k]
		if mi == null:
			continue
		if on:
			if not mi.has_meta("lit_mesh"):
				mi.set_meta("lit_mesh", mi.mesh)
				mi.set_meta("lit_mat", mi.material_override)
			mi.mesh = _id_mesh(mi.mesh)
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.vertex_color_use_as_albedo = true
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.albedo_color = Color(1, 1, 1, 1)
			mi.material_override = m
		else:
			mi.mesh = mi.get_meta("lit_mesh", mi.mesh)
			mi.material_override = mi.get_meta("lit_mat", null)


## One pass over the crop to find the part mask, then a second over its eroded core to read
## the lit colour bands. Eroding by one pixel matters: the silhouette's anti-aliased rim is a
## blend of ship and sea, and those pixels land in the dark bands and inflate the gunports.
func _census(lit_img: Image, key_img: Image, rect: Rect2i) -> Dictionary:
	var w: int = rect.size.x
	var h: int = rect.size.y
	var ld: PackedByteArray = lit_img.get_region(rect).get_data()
	var kd: PackedByteArray = key_img.get_region(rect).get_data()
	var mb: PackedByteArray = PackedByteArray()
	mb.resize(w * h)
	var counts: Dictionary = {}
	var kcounts: Dictionary = {}
	var lum: Dictionary = {}
	for i in B_COUNT:
		counts[i] = 0
		kcounts[i] = 0
		lum[i] = 0.0
	var conf: Array = []
	var vh: Array = []
	for i in B_COUNT:
		var row: Array = []
		var hrow: Array = []
		for j in B_COUNT:
			row.append(0)
		for j in 16:
			hrow.append(0)
		conf.append(row)
		vh.append(hrow)
	var bx0: int = w
	var by0: int = h
	var bx1: int = -1
	var by1: int = -1
	var hist: Dictionary = {}
	var total: int = w * h
	# pass A: exact part mask
	for y in h:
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
			mb[y * w + x] = m
			kcounts[m] = int(kcounts[m]) + 1
			if m != B_NONE:
				bx0 = mini(bx0, x)
				by0 = mini(by0, y)
				bx1 = maxi(bx1, x)
				by1 = maxi(by1, y)
	# pass B: lit bands on the eroded core of the mask
	var core: int = 0
	var col_port: PackedByteArray = PackedByteArray()
	col_port.resize(w)
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var idx: int = y * w + x
			if mb[idx] == B_NONE:
				continue
			if mb[idx - 1] == B_NONE or mb[idx + 1] == B_NONE \
					or mb[idx - w] == B_NONE or mb[idx + w] == B_NONE:
				continue
			core += 1
			var i: int = idx * 4
			var r: float = float(ld[i]) / 255.0
			var g: float = float(ld[i + 1]) / 255.0
			var b: float = float(ld[i + 2]) / 255.0
			var lb: int = _band_lit(r, g, b)
			counts[lb] = int(counts[lb]) + 1
			lum[lb] = float(lum[lb]) + (0.2126 * r + 0.7152 * g + 0.0722 * b)
			var bin: int = clampi(int(maxf(r, maxf(g, b)) * 16.0), 0, 15)
			vh[mb[idx]][bin] = int(vh[mb[idx]][bin]) + 1
			conf[mb[idx]][lb] = int(conf[mb[idx]][lb]) + 1
			if mb[idx] == B_PORT:
				col_port[x] = 1
			if total <= 90000:
				var q: int = (int(r * 255.0) >> 4) << 8 | (int(g * 255.0) >> 4) << 4 \
					| (int(b * 255.0) >> 4)
				hist[q] = int(hist.get(q, 0)) + 1
	var runs: int = 0
	var in_run: bool = false
	var gap: int = 0
	for x in w:
		if col_port[x] == 1:
			if not in_run or gap > 1:
				runs += 1
			in_run = true
			gap = 0
		elif in_run:
			gap += 1
			if gap > 1:
				in_run = false
	var mean_lum: Dictionary = {}
	for k in [B_HULL, B_SAIL, B_RIG, B_PORT]:
		var n: int = int(counts[k])
		mean_lum[k] = (float(lum[k]) / float(n)) if n > 0 else -1.0
	return {
		"w": w, "h": h, "counts": counts, "kcounts": kcounts, "conf": conf, "vh": vh,
		"lum": mean_lum, "ports": runs, "hist": hist, "core": core,
		"mask": [bx0, by0, bx1, by1],
	}


func _sea_lum(img: Image, rect: Rect2i) -> float:
	var reg: Image = img.get_region(rect)
	var d: PackedByteArray = reg.get_data()
	var w: int = reg.get_width()
	var h: int = reg.get_height()
	var vals: Array = []
	var step: int = 3
	var y: int = 0
	while y < h:
		var x: int = 0
		while x < w:
			var i: int = (y * w + x) * 4
			var r: float = float(d[i]) / 255.0
			var g: float = float(d[i + 1]) / 255.0
			var b: float = float(d[i + 2]) / 255.0
			if b > r + 0.01 and (0.2126 * r + 0.7152 * g + 0.0722 * b) < 0.45:
				vals.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
			x += step
		y += step
	if vals.is_empty():
		return -1.0
	vals.sort()
	return float(vals[vals.size() / 2])


func _pin(hdg: float, throttle: float) -> void:
	main.sim.ship.pos = _park
	main.sim.ship.speed = 0.0
	main.sim.ship.heading = deg_to_rad(hdg)
	main.sim.ship.sail_open = throttle
	main.cam_rig.set_focus(Vector3(_park.x, 0.0, _park.y), true)


func _capture(dist: float, hdg: float, tag: String, save_name: String,
		throttle: float = 1.0, save_mask: bool = false) -> Dictionary:
	var parts: Dictionary = _parts()
	_strip_ui()
	main.cam_rig.dist = dist
	main.cam_rig.pitch_deg = 56.0
	main.hud.joy_vec = Vector2(0.0, -throttle)
	for i in 5:
		_pin(hdg, throttle)
		await process_frame
	_strip_ui()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	if save_name != "":
		img.save_png(OUT_DIR + save_name)

	var cam: Camera3D = main.cam_rig.cam
	var ship_box: AABB = _ship_aabb(parts)
	var pr: Array = _proj_rect(ship_box, cam)
	var pad: int = 2
	var rx0: int = clampi(int(floor(pr[0])) - pad, 0, img.get_width() - 1)
	var ry0: int = clampi(int(floor(pr[1])) - pad, 0, img.get_height() - 1)
	var rx1: int = clampi(int(ceil(pr[2])) + pad, 1, img.get_width())
	var ry1: int = clampi(int(ceil(pr[3])) + pad, 1, img.get_height())
	var rect := Rect2i(rx0, ry0, maxi(rx1 - rx0, 1), maxi(ry1 - ry0, 1))
	var sea_l: float = _sea_lum(img, rect)

	# flat mask pass: same camera, part ids instead of lighting
	_set_mask(parts, true)
	for i in 2:
		_pin(hdg, throttle)
		await process_frame
	await RenderingServer.frame_post_draw
	var kimg: Image = root.get_texture().get_image()
	if kimg.get_format() != Image.FORMAT_RGBA8:
		kimg.convert(Image.FORMAT_RGBA8)
	if save_mask:
		kimg.save_png(OUT_DIR + save_name.replace(".png", "_mask.png"))
	var cen: Dictionary = _census(img, kimg, rect)
	_set_mask(parts, false)
	await process_frame

	var built: Dictionary = main.sim.ship.get("built", {})
	var deck_y: float = float(built.get("deck_y", 0.0))
	var hull_mi: MeshInstance3D = parts["hull"]
	var hb: AABB = (hull_mi.mesh as Mesh).get_aabb()
	var xf: Transform3D = (parts["node"] as Node3D).global_transform
	var p_tail: Vector3 = xf * Vector3(hb.position.x, deck_y, 0.0)
	var p_tip: Vector3 = xf * Vector3(hb.end.x, deck_y, 0.0)
	var hull_len: float = cam.unproject_position(p_tail).distance_to(cam.unproject_position(p_tip))
	var mt: Vector3 = Vector3(built.get("mast_top", Vector3.ZERO))
	var p_top: Vector3 = xf * mt
	var p_wl: Vector3 = xf * Vector3(mt.x, 0.0, mt.z)
	var h_px: float = absf(cam.unproject_position(p_top).y - cam.unproject_position(p_wl).y)

	var row: Dictionary = {
		"tag": tag, "dist": dist, "heading": hdg, "file": save_name,
		"aabb_w": pr[2] - pr[0], "aabb_h": pr[3] - pr[1],
		"hull_px": hull_len, "height_px": h_px,
		"ship_px": int(cen["kcounts"][B_HULL]) + int(cen["kcounts"][B_SAIL])
			+ int(cen["kcounts"][B_RIG]) + int(cen["kcounts"][B_PORT]),
		"lit_ship": int(cen["core"]),
		"sail_px": int(cen["counts"][B_SAIL]), "hull_band": int(cen["counts"][B_HULL]),
		"rig_px": int(cen["counts"][B_RIG]), "port_px": int(cen["counts"][B_PORT]),
		"port_runs": int(cen["ports"]),
		"k_sail": int(cen["kcounts"][B_SAIL]), "k_hull": int(cen["kcounts"][B_HULL]),
		"k_rig": int(cen["kcounts"][B_RIG]), "k_port": int(cen["kcounts"][B_PORT]),
		"mask_w": int(cen["mask"][2]) - int(cen["mask"][0]) + 1,
		"mask_h": int(cen["mask"][3]) - int(cen["mask"][1]) + 1,
		"sail_l": float(cen["lum"][B_SAIL]), "hull_l": float(cen["lum"][B_HULL]),
		"rig_l": float(cen["lum"][B_RIG]), "port_l": float(cen["lum"][B_PORT]),
		"sea_l": sea_l,
	}
	row["sail_frac"] = float(row["k_sail"]) / float(maxi(int(row["ship_px"]), 1))
	row["lit_sail_frac"] = float(row["sail_px"]) / float(maxi(int(row["lit_ship"]), 1))
	_rows.append(row)
	print("SHOT %-32s dist=%5.0f hdg=%3.0f  aabb=%4.0fx%-4.0f hull=%6.1fpx h=%6.1fpx mask=%dx%d" \
		% [save_name, dist, hdg, row["aabb_w"], row["aabb_h"], row["hull_px"], row["height_px"],
			row["mask_w"], row["mask_h"]])
	print("     mask  ship=%7d  hull=%7d  sail=%6d (%5.1f%%)  rig=%5d  port=%4d (runs %d)" \
		% [row["ship_px"], row["k_hull"], row["k_sail"], row["sail_frac"] * 100.0,
			row["k_rig"], row["k_port"], row["port_runs"]])
	print("     lit   ship=%7d  hull=%7d  sail=%6d (%5.1f%%)  rig=%5d  port=%4d" \
		% [row["lit_ship"], row["hull_band"], row["sail_px"], row["lit_sail_frac"] * 100.0,
			row["rig_px"], row["port_px"]])
	print("     lum   sail=%.3f hull=%.3f rig=%.3f port=%.3f sea=%.3f   sail-sea=%.3f" \
		% [row["sail_l"], row["hull_l"], row["rig_l"], row["port_l"], row["sea_l"],
			row["sail_l"] - row["sea_l"]])
	if not _cal_done:
		_cal_done = true
		var names := ["none", "hull", "sail", "rig", "port"]
		var conf: Array = cen["conf"]
		var vh: Array = cen["vh"]
		for i in B_COUNT:
			var mode_bin: int = 0
			for b in 16:
				if int(vh[i][b]) > int(vh[i][mode_bin]):
					mode_bin = b
			print("     vhist mask=%-4s mode=%.3f  %s" \
				% [names[i], float(mode_bin) / 16.0, _vbar(vh[i])])
		for i in B_COUNT:
			print("     conf  mask=%-4s -> lit none=%d hull=%d sail=%d rig=%d port=%d" \
				% [names[i], int(conf[i][0]), int(conf[i][1]), int(conf[i][2]),
					int(conf[i][3]), int(conf[i][4])])
		_print_hist(cen["hist"], "hist-lit", 12)
	return row


## 16 lightness bins as a compact string, for the band calibration.
func _vbar(row: Array) -> String:
	var total: int = 0
	for b in 16:
		total += int(row[b])
	if total <= 0:
		return "-"
	var out: String = ""
	for b in 16:
		var f: float = float(row[b]) / float(total)
		var ch: String = "."
		if f > 0.02:
			ch = ":"
		if f > 0.08:
			ch = "o"
		if f > 0.20:
			ch = "#"
		out += ch
	return out


func _print_hist(hist: Dictionary, label: String, limit: int) -> void:
	var keys: Array = hist.keys()
	keys.sort_custom(func(a, b): return int(hist[a]) > int(hist[b]))
	var shown: int = 0
	for k in keys:
		var q: int = int(k)
		var r: float = float((q >> 8) & 15) / 15.0
		var g: float = float((q >> 4) & 15) / 15.0
		var b: float = float(q & 15) / 15.0
		print("     %-8s #%02x%02x%02x n=%d band=%d" \
			% [label, int(r * 255.0), int(g * 255.0), int(b * 255.0), int(hist[k]),
				_band_lit(r, g, b)])
		shown += 1
		if shown >= limit:
			break


func _summary(title: String, tag: String) -> void:
	var best_hull: float = 0.0
	var best_h: float = 0.0
	var best_rig: int = 0
	var min_sail: float = 1.0
	var max_sail: float = 0.0
	var n: int = 0
	for r in _rows:
		if String(r["tag"]) != tag:
			continue
		n += 1
		best_hull = maxf(best_hull, float(r["hull_px"]))
		best_h = maxf(best_h, float(r["height_px"]))
		best_rig = maxi(best_rig, int(r["k_rig"]))
		min_sail = minf(min_sail, float(r["sail_frac"]))
		max_sail = maxf(max_sail, float(r["sail_frac"]))
	print("BAND %-8s n=%d  hull_max=%.1fpx  height_max=%.1fpx  rig_max=%dpx  sail%%=%.1f..%.1f" \
		% [title, n, best_hull, best_h, best_rig, min_sail * 100.0, max_sail * 100.0])


func _run() -> void:
	var t0: int = Time.get_ticks_msec()
	var scene: PackedScene = load("res://main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(25)
	# A sibling writing main.gd or hud.gd mid-edit makes the scene come up as a bare Node3D:
	# say so and stop, instead of tripping over a missing property fifty frames later.
	if main.get("wake") == null or main.get("sim") == null:
		print("ABORT main.tscn did not load (a script is mid-edit): scene root is %s" \
			% main.get_class())
		quit(2)
		return

	_strip_ui()
	# the crew figures and the map marker are not part of the hull mesh: keep them out of the
	# census so a skin-toned pixel cannot be counted as sailcloth.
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
	_pal = _palette_map()
	print("BOOT viewport=%s win=%s park=(%.0f,%.0f) hull=%s length=%.2f m" % [
		str(root.size), str(DisplayServer.window_get_size()), _park.x, _park.y,
		str((main.shipdef as Dictionary).get("id", "?")),
		float((main.shipdef as Dictionary)["size"]["length"])])

	for dist in DISTS:
		for hdg in HEADINGS:
			var nm: String = "ship2_%d_h%03d.png" % [int(dist), int(hdg)]
			await _capture(dist, hdg, "player", nm, 1.0, dist == 120.0)
	_summary("skiff", "player")

	# The idle state, on purpose: main scales the sail node by sail_open from the waterline,
	# so at rest the cloth is squashed to 15 % and sinks behind the bulwark. This frame is the
	# "no sails" defect the old build showed, measured instead of guessed.
	await _capture(120.0, 90.0, "furled", "ship2_furled_120_h090.png", 0.0, true)
	_summary("furled", "furled")

	# The player's first hull is 7.5 m: at 120 m it projects to ~73 px, below the 90 px bar.
	# The same mesh code on the next hull class (16 m sloop) is the control: it proves whether
	# the bar is a ship-size question or a mesh defect.
	var db = root.get_node_or_null("DB")
	if db != null:
		var old = main.sim.ship.get("node", null)
		if old != null and old.get_parent() != null:
			old.get_parent().remove_child(old)
		main.shipdef = db.ship("sloop_a")
		main._spawn_player_visual()
		if main.get("crew_root") != null:
			main.crew_root.visible = false
		await _frames(3)
		print("CONTROL hull=%s length=%.2f m" % [String((main.shipdef as Dictionary).get("id", "?")),
			float((main.shipdef as Dictionary)["size"]["length"])])
		for dist in [120.0, 30.0]:
			for hdg in HEADINGS:
				var nm: String = "ship2_ref_sloop_%d_h%03d.png" % [int(dist), int(hdg)]
				var save: String = nm if dist == 120.0 else ""
				await _capture(dist, hdg, "sloop", save, 1.0, false)
		_summary("sloop", "sloop")

	var out: Dictionary = {"rows": _rows, "ms": Time.get_ticks_msec() - t0}
	var f: FileAccess = FileAccess.open("res://shots/ship2_metrics.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	print("WROTE shots/ship2_metrics.json rows=%d" % _rows.size())
	print("DONE ms=%d" % (Time.get_ticks_msec() - t0))
	quit(0)
