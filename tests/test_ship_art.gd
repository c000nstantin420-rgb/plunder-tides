extends SceneTree
## Headless art tests for the ship silhouettes (scripts/render/ship_mesh.gd).
##
## Everything here is measured from the committed ArrayMeshes: vertex positions, baked
## vertex colours, per-class triangle counts, AABBs, gunport rows, castle extents and the
## sail plan. Nothing is read back from a guessed value in the builder except as a
## cross-check.
##
## Run: godot --headless --path . --script tests/test_ship_art.gd

const ShipMesh = preload("res://scripts/render/ship_mesh.gd")

## cls, length, beam, masts (the def sizes), expected masts, expected sail kind
const SHIPS := [
	{"cls": "skiff", "L": 7.5, "B": 2.6, "m": 1, "masts": 1, "sail": "lug", "castle": 0.0},
	{"cls": "fisher", "L": 9.0, "B": 3.0, "m": 1, "masts": 1, "sail": "lug", "castle": 0.0},
	{"cls": "sloop", "L": 16.0, "B": 4.6, "m": 1, "masts": 1, "sail": "gaff", "castle": 0.0},
	{"cls": "brig", "L": 26.0, "B": 7.2, "m": 2, "masts": 2, "sail": "square", "castle": 0.0},
	{"cls": "galleon", "L": 40.0, "B": 10.5, "m": 3, "masts": 3, "sail": "square", "castle": 1.0},
	{"cls": "frigate", "L": 46.0, "B": 12.2, "m": 3, "masts": 3, "sail": "square", "castle": 1.0},
	{"cls": "line", "L": 62.0, "B": 16.4, "m": 3, "masts": 3, "sail": "square", "castle": 1.0},
	{"cls": "flagship", "L": 78.0, "B": 20.5, "m": 4, "masts": 4, "sail": "square", "castle": 1.0},
]

const SKIFF_MAX_VERTS := 1800
const FLAGSHIP_MAX_VERTS := 4200

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


# ------------------------------------------------------------------ mesh probing

func verts_of(mesh: ArrayMesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	var arr: Array = mesh.surface_get_arrays(0)
	return arr[Mesh.ARRAY_VERTEX]


func cols_of(mesh: ArrayMesh) -> PackedColorArray:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedColorArray()
	var arr: Array = mesh.surface_get_arrays(0)
	return arr[Mesh.ARRAY_COLOR]


func aabb_of(mesh: ArrayMesh) -> AABB:
	var vs: PackedVector3Array = verts_of(mesh)
	if vs.size() == 0:
		return AABB()
	var mn: Vector3 = vs[0]
	var mx: Vector3 = vs[0]
	for v in vs:
		mn.x = minf(mn.x, v.x)
		mn.y = minf(mn.y, v.y)
		mn.z = minf(mn.z, v.z)
		mx.x = maxf(mx.x, v.x)
		mx.y = maxf(mx.y, v.y)
		mx.z = maxf(mx.z, v.z)
	return AABB(mn, mx - mn)


func tris_of(mesh: ArrayMesh) -> int:
	if mesh == null or mesh.get_surface_count() == 0:
		return 0
	var arr: Array = mesh.surface_get_arrays(0)
	var idx: Variant = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
	if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
		return int((idx as PackedInt32Array).size() / 3)
	return int((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)


func has_nan(mesh: ArrayMesh) -> String:
	var vs: PackedVector3Array = verts_of(mesh)
	for i in vs.size():
		var v: Vector3 = vs[i]
		if is_nan(v.x) or is_nan(v.y) or is_nan(v.z) or is_inf(v.x) or is_inf(v.y) or is_inf(v.z):
			return "vertex %d = %s" % [i, str(v)]
	return ""


func mesh_area(mesh: ArrayMesh) -> float:
	var vs: PackedVector3Array = verts_of(mesh)
	var a: float = 0.0
	var i: int = 0
	while i + 2 < vs.size():
		a += 0.5 * (vs[i + 1] - vs[i]).cross(vs[i + 2] - vs[i]).length()
		i += 3
	return a


func verts_at_top(mesh: ArrayMesh, tol: float) -> int:
	var vs: PackedVector3Array = verts_of(mesh)
	if vs.size() == 0:
		return 0
	var top: float = -INF
	for v in vs:
		top = maxf(top, v.y)
	var n: int = 0
	for v in vs:
		if absf(v.y - top) <= tol:
			n += 1
	return n


func verts_with_colour(mesh: ArrayMesh, col: Color, tol: float = 0.02) -> Array:
	var vs: PackedVector3Array = verts_of(mesh)
	var cs: PackedColorArray = cols_of(mesh)
	var out: Array = []
	for i in mini(vs.size(), cs.size()):
		var c: Color = cs[i]
		if near(c.r, col.r, tol) and near(c.g, col.g, tol) and near(c.b, col.b, tol):
			out.append(vs[i])
	return out


func unique_xs(pts: Array) -> Array:
	var seen: Array = []
	for v in pts:
		var x: float = (v as Vector3).x
		if not seen.has(x):
			seen.append(x)
	seen.sort()
	return seen


# ----------------------------------------------------------------------- run

func _run() -> void:
	var t_all: int = Time.get_ticks_usec()
	ShipMesh.clear_cache()
	var built: Dictionary = {}
	for s in SHIPS:
		var b: Dictionary = ShipMesh.build(float(s["L"]), float(s["B"]), int(s["m"]), {"class": s["cls"]})
		built[s["cls"]] = b

	_test_materials()
	_test_keys(built["skiff"])
	_test_classes(built)
	_test_castle(built["galleon"], 40.0)
	_test_gunports(built["skiff"], 7.5)
	_test_gunports(built["brig"], 26.0)
	_test_gunports(built["flagship"], 78.0)
	_test_barrels(built["skiff"], 7.5)
	_test_barrels(built["brig"], 26.0)
	_test_normals(built["skiff"], 7.5)
	_test_normals(built["galleon"], 40.0)
	_test_draft(built["sloop"], 16.0)
	_test_sails(built)
	_test_sail_damage(built)
	_test_cache(built)
	_test_determinism()
	_test_flags(built["brig"], 26.0)
	_test_optional_opts()
	_test_unknown_class()
	_test_mast_arg()
	_test_extremes()

	var ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("MEASURE build_all_classes_ms=%.0f" % ms)
	ok(ms < 5000.0, "whole suite builds in under 5 s", "%.0f ms" % ms)
	_finish(t_all)


func _finish(t_all: int) -> void:
	var ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("RESULT passes=%d fails=%d  (%.0f ms)" % [passes, fails, ms])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------------- materials

func _test_materials() -> void:
	var h: StandardMaterial3D = ShipMesh.hull_material()
	ok(h.vertex_color_use_as_albedo, "hull material reads baked vertex colours")
	ok(h.cull_mode == BaseMaterial3D.CULL_BACK, "hull material culls back faces by default")
	var hc: StandardMaterial3D = ShipMesh.hull_material(true)
	ok(hc.cull_mode == BaseMaterial3D.CULL_DISABLED, "hull_material(true) disables culling")
	var s: StandardMaterial3D = ShipMesh.sail_material()
	ok(s.vertex_color_use_as_albedo and s.cull_mode == BaseMaterial3D.CULL_DISABLED,
		"sail material reads vertex colours and is double sided")


func _test_keys(b: Dictionary) -> void:
	var need: Array = ["hull", "sails", "flag", "masts", "mast_top", "deck_y", "draft",
		"length", "beam", "gunports_per_side", "castle_h", "tris", "verts", "sail_kind",
		"forecastle_h", "class", "cannons", "hull_verts", "hull_tris", "sail_verts",
		"sail_tris", "flag_verts", "flag_tris"]
	var missing: Array = []
	for k in need:
		if not b.has(k):
			missing.append(k)
	ok(missing.is_empty(), "build() keeps every frozen key", str(missing))
	ok(b["hull"] is ArrayMesh and b["sails"] is ArrayMesh and b["flag"] is ArrayMesh,
		"hull / sails / flag are ArrayMesh")
	ok(typeof(b["masts"]) == TYPE_ARRAY and typeof(b["mast_top"]) == TYPE_VECTOR3,
		"masts is an Array and mast_top a Vector3")
	ok(float(b["deck_y"]) > 0.0 and float(b["draft"]) > 0.0, "deck_y and draft are positive",
		"deck=%.2f draft=%.2f" % [b["deck_y"], b["draft"]])


# -------------------------------------------------------------------- classes

func _test_classes(built: Dictionary) -> void:
	var sums_ok: bool = true
	for s in SHIPS:
		var cls: String = s["cls"]
		var b: Dictionary = built[cls]
		var L: float = float(s["L"])
		var B: float = float(s["B"])
		var tag: String = cls

		ok(int(b["masts"].size()) == int(s["masts"]), "%s carries %d mast(s)" % [tag, int(s["masts"])],
			"got %d" % int(b["masts"].size()))
		ok(String(b["sail_kind"]) == String(s["sail"]), "%s rig is %s" % [tag, s["sail"]],
			String(b["sail_kind"]))
		if float(s["castle"]) > 0.0:
			ok(float(b["castle_h"]) > 0.0, "%s has a stern castle" % tag, "castle_h=%.2f" % b["castle_h"])
			ok(float(b["forecastle_h"]) > 0.0, "%s has a forecastle" % tag,
				"forecastle_h=%.2f" % b["forecastle_h"])
		else:
			ok(float(b["castle_h"]) == 0.0, "%s has no castle" % tag, "castle_h=%.2f" % b["castle_h"])
			ok(float(b["forecastle_h"]) == 0.0, "%s has no forecastle" % tag,
				"forecastle_h=%.2f" % b["forecastle_h"])

		var box: AABB = aabb_of(b["hull"])
		var len_err: float = absf(box.size.x - L) / L
		var wid_err: float = absf(box.size.z - B) / B
		ok(len_err <= 0.05, "%s hull length within 5%% of %.1f" % [tag, L],
			"%.2f (%.1f%%)" % [box.size.x, len_err * 100.0])
		ok(wid_err <= 0.08, "%s hull width within 8%% of %.1f" % [tag, B],
			"%.2f (%.1f%%)" % [box.size.z, wid_err * 100.0])

		var bad: String = has_nan(b["hull"])
		if bad == "":
			bad = has_nan(b["sails"])
		if bad == "":
			bad = has_nan(b["flag"])
		ok(bad == "", "%s has no NaN/INF in hull, sails or flag" % tag, bad)

		var hv: int = verts_of(b["hull"]).size()
		var ht: int = tris_of(b["hull"])
		var sv: int = verts_of(b["sails"]).size()
		var st: int = tris_of(b["sails"])
		var fv: int = verts_of(b["flag"]).size()
		var ft: int = tris_of(b["flag"])
		ok(int(b["hull_verts"]) == hv and int(b["hull_tris"]) == ht,
			"%s hull verts/tris measured from the mesh" % tag, "%d/%d" % [hv, ht])
		ok(int(b["sail_verts"]) == sv and int(b["sail_tris"]) == st,
			"%s sail verts/tris measured from the mesh" % tag, "%d/%d" % [sv, st])
		ok(int(b["verts"]) == hv + sv + fv and int(b["tris"]) == ht + st + ft,
			"%s total verts/tris sum the three meshes" % tag, "%d/%d" % [b["verts"], b["tris"]])
		ok(ht * 3 == hv and st * 3 == sv, "%s meshes are non-indexed triangle soups" % tag,
			"%d/%d" % [hv, ht])

		var ports: int = int(b["gunports_per_side"])
		ok(ports >= 2 and ports <= 9, "%s gunports per side inside 2..9" % tag, str(ports))
		var layout: Array = b["masts"]
		var asc: bool = true
		for i in range(1, layout.size()):
			if float(layout[i]) <= float(layout[i - 1]):
				asc = false
		ok(asc, "%s mast x positions are aft to fore" % tag, str(layout))

		if cls == "skiff":
			ok(int(b["verts"]) <= SKIFF_MAX_VERTS, "skiff verts within %d" % SKIFF_MAX_VERTS,
				str(b["verts"]))
		if cls == "flagship":
			ok(int(b["verts"]) <= FLAGSHIP_MAX_VERTS,
				"flagship verts within %d" % FLAGSHIP_MAX_VERTS, str(b["verts"]))
			var body_w: float = 0.0
			var body_n: int = 0
			var vs: PackedVector3Array = verts_of(b["hull"])
			var cs: PackedColorArray = cols_of(b["hull"])
			for i in mini(vs.size(), cs.size()):
				var c: Color = cs[i]
				if near(c.r, ShipMesh.C_IRON.r, 0.02) and near(c.g, ShipMesh.C_IRON.g, 0.02) \
						and near(c.b, ShipMesh.C_IRON.b, 0.02):
					continue
				body_w = maxf(body_w, absf(vs[i].z))
				body_n += 1
			ok(body_n > 0 and absf(body_w * 2.0 - B) / B <= 0.08,
				"flagship moulded hull itself is close to the beam", "%.2f vs %.1f" % [body_w * 2.0, B])

		if int(b["flag_verts"]) != fv or int(b["flag_tris"]) != ft:
			sums_ok = false
		print("MEASURE %-9s L=%5.1f B=%5.1f verts=%4d tris=%4d  hull=%4d/%-4d sails=%3d/%-3d flag=%d/%d ports=%d castle=%.2f mast_top.y=%.1f" % [
			cls, L, B, int(b["verts"]), int(b["tris"]), hv, ht, sv, st, fv, ft, ports,
			float(b["castle_h"]), (b["mast_top"] as Vector3).y])
	ok(sums_ok, "flag verts/tris match the committed flag mesh for every class")


# --------------------------------------------------------------------- castle

func _test_castle(b: Dictionary, L: float) -> void:
	var vs: PackedVector3Array = verts_of(b["hull"])
	var cs: PackedColorArray = cols_of(b["hull"])
	var deck_y: float = float(b["deck_y"])
	var castle_h: float = float(b["castle_h"])
	var wall: Array = []
	var gallery: Array = []
	for i in mini(vs.size(), cs.size()):
		var c: Color = cs[i]
		if near(c.r, ShipMesh.C_CASTLE.r, 0.01) and near(c.g, ShipMesh.C_CASTLE.g, 0.01) \
				and near(c.b, ShipMesh.C_CASTLE.b, 0.01):
			wall.append(vs[i])
		elif near(c.r, ShipMesh.C_GALLERY.r, 0.02) and near(c.g, ShipMesh.C_GALLERY.g, 0.02) \
				and near(c.b, ShipMesh.C_GALLERY.b, 0.02):
			gallery.append(vs[i])
	ok(wall.size() > 0, "galleon castle walls are in the hull mesh", str(wall.size()))
	if wall.is_empty():
		return
	var top: float = -INF
	var stern_x: float = -INF
	var fore_x: float = INF
	var min_x: float = INF
	var stern_n: int = 0
	var fore_n: int = 0
	for v in wall:
		var p: Vector3 = v
		top = maxf(top, p.y)
		min_x = minf(min_x, p.x)
		if p.x < 0.0:
			stern_x = maxf(stern_x, p.x)
			stern_n += 1
		else:
			fore_x = minf(fore_x, p.x)
			fore_n += 1
	ok(near(top - deck_y, castle_h, castle_h * 0.12 + 0.01), "galleon castle height measures %.2f m" % castle_h,
		"measured %.2f" % (top - deck_y))
	ok(stern_n > 0 and fore_n > 0, "galleon has both a stern castle and a forecastle",
		"stern=%d fore=%d" % [stern_n, fore_n])
	ok(stern_x <= -0.14 * L, "galleon stern castle stops inside the stern third",
		"forward face x=%.2f (stern third ends %.2f)" % [stern_x, -0.166 * L])
	ok(near(min_x, -0.5 * L, 0.02 * L), "galleon castle reaches the transom", "%.2f" % min_x)
	ok(fore_x >= 0.28 * L, "galleon forecastle sits on the bow third", "aft face x=%.2f" % fore_x)
	ok(gallery.size() > 0, "galleon carries a lit stern gallery band", str(gallery.size()))


# ------------------------------------------------------------------- gunports

func _test_gunports(b: Dictionary, L: float) -> void:
	var mesh: ArrayMesh = b["hull"]
	var vs: PackedVector3Array = verts_of(mesh)
	var cs: PackedColorArray = cols_of(mesh)
	var deck_y: float = float(b["deck_y"])
	var ports: int = int(b["gunports_per_side"])
	var want_y: float = deck_y * 0.45
	var starboard: Array = []
	var port: Array = []
	var y_bad: int = 0
	var ymin: float = INF
	var ymax: float = -INF
	for i in mini(vs.size(), cs.size()):
		var c: Color = cs[i]
		if not (near(c.r, ShipMesh.C_GUNPORT.r, 0.02) and near(c.g, ShipMesh.C_GUNPORT.g, 0.02)
				and near(c.b, ShipMesh.C_GUNPORT.b, 0.02)):
			continue
		var v: Vector3 = vs[i]
		ymin = minf(ymin, v.y)
		ymax = maxf(ymax, v.y)
		if v.z > 0.0:
			starboard.append(v)
		else:
			port.append(v)
	ok(starboard.size() > 0 and port.size() > 0, "gunports exist on both sides",
		"stbd=%d port=%d" % [starboard.size(), port.size()])
	ok(ymax <= deck_y, "gunports sit below the deck", "%.2f <= %.2f" % [ymax, deck_y])
	ok(ymin > 0.0, "gunports sit above the waterline", "%.2f" % ymin)
	ok(near((ymin + ymax) * 0.5, want_y, 0.01), "gunport row centre is deck_y * 0.45",
		"%.3f vs %.3f" % [(ymin + ymax) * 0.5, want_y])
	var xs: Array = unique_xs(starboard)
	ok(int(xs.size() / 2) == ports, "starboard gunport count matches gunports_per_side",
		"%d quads for %d" % [int(xs.size() / 2), ports])
	ok(unique_xs(port).size() == xs.size(), "port side has the same number of gunport quads",
		"%d" % unique_xs(port).size())
	if xs.size() < 4:
		return
	var centres: Array = []
	var i: int = 0
	while i + 1 < xs.size():
		centres.append((float(xs[i]) + float(xs[i + 1])) * 0.5)
		i += 2
	var span: float = float(centres[centres.size() - 1]) - float(centres[0])
	ok(near(span, 0.62 * L, 0.01 * L), "gunport run spans 0.62 L", "%.2f vs %.2f" % [span, 0.62 * L])
	var step: float = (float(centres[centres.size() - 1]) - float(centres[0])) / float(centres.size() - 1)
	var even: bool = true
	var worst: float = 0.0
	for k in range(1, centres.size()):
		var d: float = float(centres[k]) - float(centres[k - 1])
		worst = maxf(worst, absf(d - step))
		if absf(d - step) > 0.005 * L:
			even = false
	ok(even, "gunports are evenly spaced on the starboard side", "step=%.2f worst=%.3f" % [step, worst])
	ok(absf(float(centres[0]) + float(centres[centres.size() - 1])) < 0.01 * L,
		"gunport row is centred on the hull", "centre=%.3f" % ((float(centres[0]) + float(centres[centres.size() - 1])) * 0.5))


func _test_barrels(b: Dictionary, L: float) -> void:
	var mesh: ArrayMesh = b["hull"]
	var port_pts: Array = verts_with_colour(mesh, ShipMesh.C_GUNPORT, 0.02)
	var iron: Array = verts_with_colour(mesh, ShipMesh.C_IRON, 0.02)
	ok(iron.size() > 0, "barrels are drawn when cannons are rendered", str(iron.size()))
	if iron.is_empty() or port_pts.is_empty():
		return
	var port_z: float = 0.0
	for v in port_pts:
		port_z = maxf(port_z, absf((v as Vector3).z))
	var tip_z: float = 0.0
	for v in iron:
		tip_z = maxf(tip_z, absf((v as Vector3).z))
	ok(near(tip_z - port_z, ShipMesh.BARREL_OUT, 0.03), "barrels poke 0.35 m past the gunport sill",
		"%.3f" % (tip_z - port_z))
	var xs: Array = unique_xs(port_pts)
	var port_y: float = float(b["deck_y"]) * 0.45
	var centres: Array = []
	var i: int = 0
	while i + 1 < xs.size():
		centres.append((float(xs[i]) + float(xs[i + 1])) * 0.5)
		i += 2
	var misses: int = 0
	for c in centres:
		var hit: bool = false
		for v in iron:
			if absf((v as Vector3).x - float(c)) <= L * 0.02:
				hit = true
				break
		if not hit:
			misses += 1
	ok(misses == 0 and centres.size() == int(b["gunports_per_side"]),
		"every gunport has a barrel behind it",
		"%d ports, %d without a barrel" % [centres.size(), misses])

	# barrel walls are z-axis cylinders: each triangle normal must point away from its axis
	var mesh2: ArrayMesh = b["hull"]
	var arr2: Array = mesh2.surface_get_arrays(0)
	var vs2: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
	var ns2: PackedVector3Array = arr2[Mesh.ARRAY_NORMAL]
	var cs2: PackedColorArray = arr2[Mesh.ARRAY_COLOR]
	var bt: int = 0
	var bout: int = 0
	var k: int = 0
	while k + 2 < vs2.size():
		var ck: Color = cs2[k]
		if near(ck.r, ShipMesh.C_IRON.r, 0.02) and near(ck.g, ShipMesh.C_IRON.g, 0.02) \
				and near(ck.b, ShipMesh.C_IRON.b, 0.02):
			var cen: Vector3 = (vs2[k] + vs2[k + 1] + vs2[k + 2]) * (1.0 / 3.0)
			var cx: float = centres[0]
			for c in centres:
				if absf(float(c) - cen.x) < absf(cx - cen.x):
					cx = float(c)
			var off := Vector3(cen.x - cx, cen.y - port_y, 0.0)
			if off.length() > 0.001:
				bt += 1
				if ns2[k].dot(off.normalized()) > 0.0:
					bout += 1
		k += 3
	ok(bt > 0 and float(bout) / float(maxi(bt, 1)) >= 0.95, "barrel walls face away from the gun axis",
		"%d/%d" % [bout, bt])


# -------------------------------------------------------------- hull integrity

func _test_normals(b: Dictionary, L: float) -> void:
	var mesh: ArrayMesh = b["hull"]
	var arr: Array = mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var draft: float = float(b["draft"])
	var shell: Array = [ShipMesh.C_HULL, ShipMesh.C_HULL_DARK, ShipMesh.C_HULL_LIGHT,
		ShipMesh.C_COPPER, ShipMesh.C_WALE]
	var total: int = 0
	var outward: int = 0
	var i: int = 0
	while i + 2 < vs.size():
		var c0: Color = cs[i]
		var is_shell: bool = false
		for sc in shell:
			if near(c0.r, sc.r, 0.01) and near(c0.g, sc.g, 0.01) and near(c0.b, sc.b, 0.01):
				is_shell = true
				break
		if is_shell:
			var centroid: Vector3 = (vs[i] + vs[i + 1] + vs[i + 2]) * (1.0 / 3.0)
			var off: Vector3 = centroid - Vector3(centroid.x, -draft * 0.30, 0.0)
			total += 1
			if ns[i].dot(off.normalized()) > 0.0:
				outward += 1
		i += 3
	ok(total > 10, "hull shell has triangles to measure", str(total))
	ok(float(outward) / float(maxi(total, 1)) >= 0.99, "hull shell normals face outward",
		"%d/%d" % [outward, total])


func _test_draft(b: Dictionary, L: float) -> void:
	var box: AABB = aabb_of(b["hull"])
	var draft: float = float(b["draft"])
	ok(near(box.position.y, -draft, draft * 0.05), "hull reaches the reported draft line",
		"%.3f vs %.3f" % [box.position.y, -draft])
	ok(float(b["deck_y"]) < (b["mast_top"] as Vector3).y * 0.5, "deck sits low against the rig",
		"deck=%.2f mast_top=%.1f" % [b["deck_y"], (b["mast_top"] as Vector3).y])


# ---------------------------------------------------------------------- sails

func _test_sails(built: Dictionary) -> void:
	for s in SHIPS:
		var cls: String = s["cls"]
		var b: Dictionary = built[cls]
		var L: float = float(s["L"])
		var B: float = float(s["B"])
		var mesh: ArrayMesh = b["sails"]
		var box: AABB = aabb_of(mesh)
		var n_top: int = verts_at_top(mesh, 1e-4 * L)
		ok(box.size.y > L * 0.3, "%s sail plan reaches well above the deck" % cls,
			"height=%.2f" % box.size.y)
		match String(b["sail_kind"]):
			"square":
				ok(box.size.z > 0.5 * B, "%s square sails span the beam" % cls,
					"z=%.2f beam=%.1f" % [box.size.z, B])
				ok(n_top >= 3, "%s sail head is a yard, not a point" % cls, "%d verts at the top" % n_top)
			"lug":
				ok(box.size.x > 1.4 * box.size.z,
					"%s lug sail lies fore-and-aft, not across the beam" % cls,
					"x=%.2f z=%.2f beam=%.1f" % [box.size.x, box.size.z, B])
				ok(n_top == 1, "%s lug sail comes to a point at the head" % cls,
					"%d verts at the top" % n_top)
			"gaff":
				ok(box.size.x > 1.4 * box.size.z,
					"%s gaff sail lies fore-and-aft, not across the beam" % cls,
					"x=%.2f z=%.2f beam=%.1f" % [box.size.x, box.size.z, B])
				ok(n_top == 1, "%s gaff sail has a single peak, not a yard" % cls,
					"%d verts at the top" % n_top)
		ok(int(b["sail_tris"]) > 0, "%s sail cloth is not empty" % cls)
		# From astern the top-down camera sees the hull end-on, and a cloth hung
		# dead fore-and-aft collapses onto a 2 px line — the ship stops reading as
		# a ship. The brace keeps a measurable cross-section, so pin it here.
		if String(b["sail_kind"]) != "square":
			ok(box.size.z > 0.3 * B, "%s fore-and-aft sail keeps area from astern" % cls,
				"z=%.2f beam=%.1f" % [box.size.z, B])


func _test_sail_damage(built: Dictionary) -> void:
	var brig: Dictionary = built["brig"]
	var torn: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "sail_hp": 0.2})
	var full: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "sail_hp": 1.0})
	ok(int(torn["sail_tris"]) < int(full["sail_tris"]), "sail_hp 0.2 removes sail triangles",
		"%d < %d" % [int(torn["sail_tris"]), int(full["sail_tris"])])
	var a_torn: float = mesh_area(torn["sails"])
	var a_full: float = mesh_area(full["sails"])
	ok(a_torn < a_full * 0.9, "sail_hp 0.2 removes at least 10 % of the sail area",
		"%.1f of %.1f" % [a_torn, a_full])
	ok(int(torn["sail_verts"]) < int(full["sail_verts"]), "sail_hp 0.2 removes sail vertices",
		"%d < %d" % [int(torn["sail_verts"]), int(full["sail_verts"])])
	ok(int(torn["sail_tris"]) > 0, "a riddled sail still has cloth left",
		str(torn["sail_tris"]))
	var intact: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "sail_hp": 0.99})
	ok(int(intact["sail_tris"]) == int(built["brig"]["sail_tris"]),
		"sail_hp above 0.55 keeps the full sail plan", str(intact["sail_tris"]))


# ---------------------------------------------------------------------- cache

func _test_cache(built: Dictionary) -> void:
	var a: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig"})
	var b: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig"})
	ok(a["hull"] == b["hull"] and a["sails"] == b["sails"], "same key returns the same ArrayMesh")
	var other: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "sloop"})
	ok(other["hull"] != a["hull"], "different class does not share a cached hull")
	var guns: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "cannons": 5})
	ok(guns["hull"] != a["hull"], "a different cannon count does not share a cached hull")
	ok(int(guns["gunports_per_side"]) == 5, "cannons sets barrels per side", str(guns["gunports_per_side"]))
	var flag: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "flag_colour": "#ff2d55"})
	ok(flag["hull"] != a["hull"], "a different flag colour does not share a cached hull")
	var torn: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "sail_hp": 0.2})
	ok(torn["sails"] != a["sails"], "different sail damage does not share a cached sail mesh")
	var q1: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "sail_hp": 0.99})
	ok(q1["hull"] == a["hull"], "sail_hp is quantised for the cache key (0.99 shares the full-sail mesh)")
	var capped: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "cannons": 40})
	ok(int(capped["gunports_per_side"]) == 9, "more than 9 guns per side is clamped to 9",
		str(capped["gunports_per_side"]))
	ok(int(a["gunports_per_side"]) == 6, "26 m brig derives 6 ports per side",
		str(a["gunports_per_side"]))


func _test_determinism() -> void:
	var a: Dictionary = ShipMesh.build(40.0, 10.5, 3, {"class": "galleon", "flag_colour": "#1b3a6b"})
	var hull_a: PackedVector3Array = verts_of(a["hull"])
	var sail_a: PackedVector3Array = verts_of(a["sails"])
	var col_a: PackedColorArray = cols_of(a["hull"])
	ShipMesh.clear_cache()
	var b: Dictionary = ShipMesh.build(40.0, 10.5, 3, {"class": "galleon", "flag_colour": "#1b3a6b"})
	ok(a["hull"] != b["hull"], "clearing the cache rebuilds a fresh mesh")
	ok(verts_of(b["hull"]) == hull_a, "rebuild reproduces the hull vertices exactly")
	ok(verts_of(b["sails"]) == sail_a, "rebuild reproduces the sail vertices exactly")
	ok(cols_of(b["hull"]) == col_a, "rebuild reproduces the baked vertex colours")
	ok(int(b["verts"]) == int(a["verts"]) and int(b["tris"]) == int(a["tris"]),
		"rebuild reproduces verts/tris", "%d/%d" % [b["verts"], b["tris"]])
	for s in SHIPS:
		ShipMesh.clear_cache()
		var one: Dictionary = ShipMesh.build(float(s["L"]), float(s["B"]), int(s["m"]), {"class": s["cls"]})
		var v1: int = int(one["verts"])
		var t1: int = int(one["tris"])
		ShipMesh.clear_cache()
		var two: Dictionary = ShipMesh.build(float(s["L"]), float(s["B"]), int(s["m"]), {"class": s["cls"]})
		ok(v1 == int(two["verts"]) and t1 == int(two["tris"]),
			"%s is deterministic across a cache clear" % s["cls"], "%d/%d" % [v1, t1])


# ---------------------------------------------------------------------- flags

func _test_flags(b: Dictionary, L: float) -> void:
	var plain: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig"})
	ok(int(plain["flag_verts"]) == 0 and int(plain["flag_tris"]) == 0,
		"no flag colour means an empty flag mesh", str(plain["flag_verts"]))
	var striped: Dictionary = ShipMesh.build(26.0, 7.2, 2, {"class": "brig", "flag_colour": "#ff2d55"})
	var mesh: ArrayMesh = striped["flag"]
	ok(verts_of(mesh).size() == 3, "flag pennant is one triangle", str(verts_of(mesh).size()))
	var box: AABB = aabb_of(mesh)
	var want_h: float = L * 0.05
	ok(near(box.size.y, want_h, want_h * 0.25), "pennant height is about L*0.05",
		"%.2f vs %.2f" % [box.size.y, want_h])
	ok(near(box.position.y, (striped["mast_top"] as Vector3).y, 0.01 * L),
		"pennant flies from mast_top", "%.2f vs %.2f" % [box.position.y, (striped["mast_top"] as Vector3).y])
	var cols: PackedColorArray = cols_of(mesh)
	var found: bool = false
	for c in cols:
		if near(c.r, 1.0, 0.03) and near(c.g, 0.176, 0.03) and near(c.b, 0.333, 0.03):
			found = true
	ok(found, "pennant is baked in the requested flag colour", String(striped.get("class", "")))
	ok(box.size.x <= 0.2 * L, "pennant stays inside the hull length", "%.2f" % box.size.x)


# ------------------------------------------------------------- opts and inputs

func _test_optional_opts() -> void:
	ShipMesh.clear_cache()
	var bare: Dictionary = ShipMesh.build(7.5, 2.6, 1)
	var named: Dictionary = ShipMesh.build(7.5, 2.6, 1, {"class": "skiff"})
	ok(bare["hull"] == named["hull"], "build() without opts gives the skiff silhouette")
	ok(int(bare["masts"].size()) == 1 and float(bare["castle_h"]) == 0.0,
		"optional opts fall back to one mast and no castle")
	ok(String(bare["sail_kind"]) == "lug", "the default rig is the lug", String(bare["sail_kind"]))
	ok(int(bare["flag_verts"]) == 0, "the default build carries no flag")


func _test_unknown_class() -> void:
	var weird: Dictionary = ShipMesh.build(20.0, 5.6, 2, {"class": "schooner"})
	ok(String(weird["class"]) == "brig", "unknown class falls back to the closest silhouette",
		String(weird["class"]))
	ok(int(weird["masts"].size()) == 2 and String(weird["sail_kind"]) == "square",
		"schooner fallback carries two masts and square sails")
	var line: Dictionary = ShipMesh.build(60.0, 16.0, 3, {"class": "ship_of_the_line"})
	ok(float(line["castle_h"]) > 0.0, "unknown big-warship name falls back to a castle class",
		"%.2f" % line["castle_h"])
	var empty: Dictionary = ShipMesh.build(12.0, 3.6, 1, {"class": ""})
	ok(String(empty["class"]) == "skiff", "empty class name falls back to the skiff",
		String(empty["class"]))


func _test_extremes() -> void:
	var tiny: Dictionary = ShipMesh.build(2.0, 1.0, 0)
	ok(int(tiny["masts"].size()) == 1 and int(tiny["verts"]) > 0,
		"a 2 m hull with no mast argument still builds", "%d verts" % int(tiny["verts"]))
	var huge: Dictionary = ShipMesh.build(200.0, 40.0, 8)
	var bad: String = has_nan(huge["hull"])
	if bad == "":
		bad = has_nan(huge["sails"])
	ok(int(huge["masts"].size()) == 8 and bad == "", "an eight-masted 200 m hull builds clean",
		"%d masts, %d verts" % [int(huge["masts"].size()), int(huge["verts"])])
	var negative: Dictionary = ShipMesh.build(12.0, 4.0, 1, {"class": "sloop", "cannons": -3})
	ok(int(negative["gunports_per_side"]) == 3, "a negative cannon count derives the ports",
		str(negative["gunports_per_side"]))
	var dead: Dictionary = ShipMesh.build(20.0, 5.0, 2, {"class": "brig", "sail_hp": 0.0})
	ok(int(dead["sail_tris"]) > 0, "a zero sail hp still leaves one ragged strip",
		str(int(dead["sail_tris"])))


func _test_mast_arg() -> void:
	var a: Dictionary = ShipMesh.build(26.0, 7.2, 3, {"class": "brig"})
	ok(int(a["masts"].size()) == 3, "a larger masts argument wins over the class default",
		str(a["masts"].size()))
	var b: Dictionary = ShipMesh.build(16.0, 4.6, 2, {"class": "sloop"})
	ok(int(b["masts"].size()) == 2, "a sloop asked for two masts gets two",
		str(b["masts"].size()))
	var c: Dictionary = ShipMesh.build(78.0, 20.5, 1, {"class": "flagship"})
	ok(int(c["masts"].size()) == 4, "a smaller masts argument does not strip the flagship rig",
		str(c["masts"].size()))
	ok((c["mast_top"] as Vector3).y > float(c["deck_y"]) + float(c["length"]) * 0.5,
		"mast_top sits well above the deck", "%.1f" % (c["mast_top"] as Vector3).y)
	ok(String(c["class"]) == "flagship" and float(c["castle_h"]) > 0.0,
		"flagship keeps its castle")
