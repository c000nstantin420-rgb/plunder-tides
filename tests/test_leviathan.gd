extends SceneTree
## Headless tests for the leviathan renderer (scripts/render/leviathan.gd), wave 11 B.
##
## Everything about the silhouette is MEASURED back out of the committed ArrayMeshes:
## the humps above the surface are counted from the body vertices, the teeth from the
## isolated apex vertices of the bone-coloured rows, the spines from the ridge-tip
## vertices, the jaw opening by rotating the jaw mesh, the fluke beat from its part
## speed. Numbers the builder states are only used as a cross-check.
##
## Run: godot --headless --path . --script tests/test_leviathan.gd

const Lev = preload("res://scripts/render/leviathan.gd")
const MonsterMesh = preload("res://scripts/render/monster_mesh.gd")

const SEEDS: Array = [1, 2, 3, 7, 13, 42, 77, 99, 123, 555, 1234567, -3, 34, 89, 233]
const NORM_TOL := 0.001
const LENGTH_BAND := Vector2(14.0, 26.0)
const HUMPS_BAND := Vector2i(5, 7)
const TEETH_BAND := Vector2i(9, 13)
const SPINES_BAND := Vector2i(6, 9)
const JAW_MAX_DEG := 28.0
const FLUKE_HZ_BAND := Vector2(0.35, 0.60)
const FLIPPERS := 4
const CREST_TOP_BAND := Vector2(0.55, 1.60)
const SURFACE_H_BAND := Vector2(0.55, 2.10)

var passes: int = 0
var fails: int = 0
var t_start: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


# --------------------------------------------------------------------- probing

func arr_of(mesh: ArrayMesh) -> Array:
	return mesh.surface_get_arrays(0)


func verts_of(mesh: ArrayMesh) -> PackedVector3Array:
	return arr_of(mesh)[Mesh.ARRAY_VERTEX]


func normals_of(mesh: ArrayMesh) -> PackedVector3Array:
	return arr_of(mesh)[Mesh.ARRAY_NORMAL]


func cols_of(mesh: ArrayMesh) -> PackedColorArray:
	return arr_of(mesh)[Mesh.ARRAY_COLOR]


## Runs of occupied z bins (0.5 m) among the body vertices above the waterline: each
## run is one hump that actually shows above the surface.
func hump_clusters(vs: PackedVector3Array, bin: float = 0.5, ygate: float = 0.05) -> Array:
	var zlo: float = 1e9
	var zhi: float = -1e9
	for v in vs:
		zlo = minf(zlo, v.z)
		zhi = maxf(zhi, v.z)
	var n: int = int((zhi - zlo) / bin) + 2
	var occ: Array = []
	occ.resize(n)
	for i in n:
		occ[i] = false
	for v in vs:
		if v.y > ygate:
			occ[int((v.z - zlo) / bin)] = true
	var out: Array = []
	var inrun: bool = false
	var start: int = 0
	for i in n:
		if occ[i] and not inrun:
			inrun = true
			start = i
		elif not occ[i] and inrun:
			inrun = false
			out.append([zlo + start * bin, zlo + i * bin])
	if inrun:
		out.append([zlo + start * bin, zlo + n * bin])
	return out


func col_points(mesh: ArrayMesh, col: Color, tol: float) -> Array:
	var vs: PackedVector3Array = verts_of(mesh)
	var cs: PackedColorArray = cols_of(mesh)
	var pts: Array = []
	for i in vs.size():
		var c: Color = cs[i]
		if absf(c.r - col.r) < tol and absf(c.g - col.g) < tol and absf(c.b - col.b) < tol:
			var v: Vector3 = vs[i]
			var dup: bool = false
			for p in pts:
				if (p as Vector3).distance_squared_to(v) < 1e-8:
					dup = true
					break
			if not dup:
				pts.append(v)
	return pts


## Teeth are the isolated apex vertices: every tooth in a row hangs to the same depth.
func apex_counts(pts: Array, want_up: bool) -> Array:
	var ext: float = -1e9 if want_up else 1e9
	for p in pts:
		ext = maxf(ext, (p as Vector3).y) if want_up else minf(ext, (p as Vector3).y)
	var pos: int = 0
	var neg: int = 0
	for p in pts:
		var v: Vector3 = p
		if absf(v.y - ext) < 0.004:
			if v.x > 0.0:
				pos += 1
			else:
				neg += 1
	return [pos, neg]


func part_of(b: Dictionary, kind: String) -> Dictionary:
	for p in b["parts"]:
		if String(p["kind"]) == kind:
			return p
	return {}


func parts_of(b: Dictionary, kind: String) -> Array:
	var out: Array = []
	for p in b["parts"]:
		if String(p["kind"]) == kind:
			out.append(p)
	return out


func world_y_range(part: Dictionary) -> Vector2:
	var off: Vector3 = part["offset"]
	var lo: float = 1e9
	var hi: float = -1e9
	for v in verts_of(part["mesh"]):
		lo = minf(lo, v.y + off.y)
		hi = maxf(hi, v.y + off.y)
	return Vector2(lo, hi)


func rot_x(v: Vector3, a: float) -> Vector3:
	return Vector3(v.x, v.y * cos(a) - v.z * sin(a), v.y * sin(a) + v.z * cos(a))


# ------------------------------------------------------------------- sections

func test_class_contract() -> void:
	var cs: Dictionary = Lev.class_size()
	ok(cs.has("length") and cs.has("humps") and cs.has("teeth_per_side")
		and cs.has("jaw_deg") and cs.has("flippers") and cs.has("fluke_hz")
		and cs.has("dorsal_spines"),
		"class_size() publishes every silhouette knob")
	ok((cs["length"] as Vector2).is_equal_approx(Vector2(14.0, 26.0)),
		"class length band is 14..26 m", str(cs["length"]))
	ok(cs["humps"] == Vector2i(5, 7), "class hump band is 5..7", str(cs["humps"]))
	ok(cs["teeth_per_side"] == Vector2i(9, 13), "class teeth band is 9..13 per side",
		str(cs["teeth_per_side"]))
	ok(is_equal_approx(float((cs["jaw_deg"] as Vector2).y), 28.0)
		and is_equal_approx(float((cs["jaw_deg"] as Vector2).x), 0.0),
		"class jaw opens 0..28 deg", str(cs["jaw_deg"]))
	ok(int(cs["flippers"]) == 4, "class has 4 flippers", str(cs["flippers"]))
	ok((cs["fluke_hz"] as Vector2).is_equal_approx(Vector2(0.35, 0.60)),
		"class fluke beats 0.35..0.6 Hz", str(cs["fluke_hz"]))
	ok(cs["dorsal_spines"] == Vector2i(6, 9), "class dorsal ridge has 6..9 spines",
		str(cs["dorsal_spines"]))
	ok(bool(cs["vertex_colours_only"]) and int(cs["textures"]) == 0,
		"class is vertex-coloured only, no textures")


func test_shape_and_compat() -> void:
	var b: Dictionary = Lev.build("leviathan", 1)
	var need: Array = ["body", "parts", "radius", "tris", "verts", "surface_h", "seed_key"]
	var missing: Array = []
	for k in need:
		if not b.has(k):
			missing.append(k)
	ok(missing.is_empty(), "build() keeps the frozen MonsterMesh result keys", str(missing))
	ok(b["body"] is ArrayMesh, "body is an ArrayMesh")
	var parts: Array = b["parts"]
	ok(parts.size() >= Lev.MIN_PARTS and parts.size() <= Lev.MAX_PARTS,
		"parts stay inside the legacy 3..10 budget", str(parts.size()))
	var p0: Dictionary = parts[0]
	ok(p0.has("mesh") and p0.has("offset") and p0.has("phase") and p0.has("amp")
		and p0.has("speed") and p0["mesh"] is ArrayMesh,
		"parts keep the legacy {mesh, offset, phase, amp, speed} shape")
	# measured stats == reported stats
	var v: int = 0
	var t: int = 0
	var body_v: PackedVector3Array = verts_of(b["body"])
	v += body_v.size()
	t += int(body_v.size() / 3)
	for p in parts:
		var pv: PackedVector3Array = verts_of(p["mesh"])
		v += pv.size()
		t += int(pv.size() / 3)
	ok(v == int(b["verts"]) and t == int(b["tris"]),
		"reported verts/tris match the committed meshes", "%d/%d vs %d/%d" % [v, t, int(b["verts"]), int(b["tris"])])
	ok(v <= Lev.MAX_VERTS, "vertex budget respected", "%d <= %d" % [v, Lev.MAX_VERTS])
	# vertex colours only
	var arr: Array = arr_of(b["body"])
	ok(arr[Mesh.ARRAY_COLOR] != null and (arr[Mesh.ARRAY_COLOR] as PackedColorArray).size() == body_v.size(),
		"body carries a vertex colour for every vertex")
	var uv: Variant = arr[Mesh.ARRAY_TEX_UV] if arr.size() > Mesh.ARRAY_TEX_UV else null
	ok(uv == null or (uv is PackedVector2Array and (uv as PackedVector2Array).is_empty()),
		"body carries no UVs (no textures)")
	# every part is vertex-coloured too, and no part carries UVs
	var part_col_ok: bool = true
	var part_uv_ok: bool = true
	for p in parts:
		var pa: Array = arr_of(p["mesh"])
		var pv: PackedVector3Array = pa[Mesh.ARRAY_VERTEX]
		if pa[Mesh.ARRAY_COLOR] == null or (pa[Mesh.ARRAY_COLOR] as PackedColorArray).size() != pv.size():
			part_col_ok = false
		var puv: Variant = pa[Mesh.ARRAY_TEX_UV] if pa.size() > Mesh.ARRAY_TEX_UV else null
		if not (puv == null or (puv is PackedVector2Array and (puv as PackedVector2Array).is_empty())):
			part_uv_ok = false
	ok(part_col_ok, "every part carries a vertex colour per vertex")
	ok(part_uv_ok, "no part carries UVs (the whole beast is vertex-coloured)")
	var all_opaque: bool = true
	var lo: float = 9.0
	var hi: float = -9.0
	for c in cols_of(b["body"]):
		if not is_equal_approx(c.a, 1.0):
			all_opaque = false
		var lum: float = c.r * 0.3 + c.g * 0.59 + c.b * 0.11
		lo = minf(lo, lum)
		hi = maxf(hi, lum)
	ok(all_opaque, "every vertex colour is opaque")
	ok(hi - lo > 0.18, "body palette spans dark flank to pale belly", "luma %.2f..%.2f" % [lo, hi])


func test_silhouette_bands() -> void:
	var bad_len: int = 0
	var bad_humps: int = 0
	var bad_teeth: int = 0
	var bad_spines: int = 0
	var bad_surface: int = 0
	var bad_crest: int = 0
	var bad_gap: int = 0
	var bad_jaw_pos: int = 0
	var bad_fluke: int = 0
	var bad_flip: int = 0
	for s in SEEDS:
		var b: Dictionary = Lev.build("leviathan", int(s))
		var tag: String = "seed %s" % str(s)
		var humps: int = int(b["humps"])
		var teeth: int = int(b["teeth_per_side"])
		var spines: int = int(b["dorsal_spines"])
		var body_v: PackedVector3Array = verts_of(b["body"])

		# ---- length measured over body + parts
		var lo: float = 1e9
		var hi: float = -1e9
		for v in body_v:
			lo = minf(lo, v.z)
			hi = maxf(hi, v.z)
		for p in b["parts"]:
			var off: Vector3 = p["offset"]
			for v in verts_of(p["mesh"]):
				lo = minf(lo, v.z + off.z)
				hi = maxf(hi, v.z + off.z)
		var length: float = hi - lo
		if length < LENGTH_BAND.x or length > LENGTH_BAND.y or absf(length - float(b["length"])) > 0.01:
			bad_len += 1

		# ---- humps above the surface
		var cl: Array = hump_clusters(body_v)
		if humps < HUMPS_BAND.x or humps > HUMPS_BAND.y or cl.size() != humps:
			bad_humps += 1
		# water between every pair of humps: a trough below -1 m between two clusters
		for i in cl.size() - 1:
			var z_end: float = float((cl[i] as Array)[1])
			var z_start: float = float((cl[i + 1] as Array)[0])
			var deep: bool = false
			for v in body_v:
				if v.z > z_end - 0.1 and v.z < z_start + 0.1 and v.y < -1.0:
					deep = true
					break
			if not deep:
				bad_gap += 1

		# ---- crest tops (spine samples) and the reported surface height
		var crest_lo: float = 1e9
		var crest_hi: float = -1e9
		for sp in b["spine"]:
			crest_lo = minf(crest_lo, float(sp["top"]))
			crest_hi = maxf(crest_hi, float(sp["top"]))
		# every crest sample must be real geometry: a vertex exactly at its top
		for sp in b["spine"]:
			var d: Dictionary = sp
			if float(d["top"]) < 0.5:
				continue
			var target := Vector3(0.0, float(d["top"]), float(d["z"]))
			var found: bool = false
			for v in body_v:
				if v.distance_to(target) < 0.02:
					found = true
					break
			if not found:
				bad_crest += 1
		if crest_hi < CREST_TOP_BAND.x or crest_hi > CREST_TOP_BAND.y:
			bad_surface += 1
		if float(b["surface_h"]) < SURFACE_H_BAND.x or float(b["surface_h"]) > SURFACE_H_BAND.y:
			bad_surface += 1

		# ---- teeth: both rows, `teeth` per side, measured from the apex vertices
		if teeth < TEETH_BAND.x or teeth > TEETH_BAND.y:
			bad_teeth += 1
		var jaw: Dictionary = part_of(b, "jaw")
		if jaw.is_empty():
			bad_jaw_pos += 1
		else:
			var ja: Array = apex_counts(col_points(jaw["mesh"], Lev.C_TOOTH, 0.01), true)
			var ua: Array = apex_counts(col_points(b["body"], Lev.C_TOOTH, 0.01), false)
			if int(ja[0]) != teeth or int(ja[1]) != teeth or int(ua[0]) != teeth or int(ua[1]) != teeth:
				bad_teeth += 1
			var off: Vector3 = jaw["offset"]
			if off.z > off.z + 100.0:
				pass
			if off.y < -0.6 or off.y > 0.6 or off.z > 0.0:
				bad_jaw_pos += 1

		# ---- dorsal spines measured from the ridge-tip coloured vertices
		var tips: Array = col_points(b["body"], Lev.C_SPINE_TIP, 0.02)
		if spines < SPINES_BAND.x or spines > SPINES_BAND.y or tips.size() != spines:
			bad_spines += 1

		# ---- fluke beat reads 0.35..0.6 Hz and the fluke breaks the surface
		var fluke: Dictionary = part_of(b, "fluke")
		if fluke.is_empty():
			bad_fluke += 1
		else:
			var hz: float = float(fluke["speed"]) / TAU
			var yr: Vector2 = world_y_range(fluke)
			if hz < FLUKE_HZ_BAND.x or hz > FLUKE_HZ_BAND.y or yr.y < 0.30 or yr.x > -0.15:
				bad_fluke += 1

		# ---- four flippers, two per side, blades reach out and sit on the waterline
		var flips: Array = parts_of(b, "flipper")
		if flips.size() != FLIPPERS:
			bad_flip += 1
		else:
			var pos_x: int = 0
			var neg_x: int = 0
			for p in flips:
				var off: Vector3 = p["offset"]
				if off.x > 0.0:
					pos_x += 1
				else:
					neg_x += 1
				var yr2: Vector2 = world_y_range(p)
				var reach: float = 0.0
				for v in verts_of(p["mesh"]):
					reach = maxf(reach, absf(v.x + off.x))
				if reach < 2.0 or yr2.y > 0.9 or yr2.x < -1.2:
					bad_flip += 1
			if pos_x != 2 or neg_x != 2:
				bad_flip += 1
		print("MEASURE %-12s len=%5.2f humps=%d clusters=%d teeth=%d spines=%d crest=%.2f surf=%.2f parts=%d" % [
			tag, length, humps, cl.size(), teeth, spines, crest_hi, float(b["surface_h"]),
			(b["parts"] as Array).size()])

	ok(bad_len == 0, "length stays in 14..26 m and matches the stated value (all seeds)")
	ok(bad_humps == 0, "humps above the surface measure 5..7 and equal the stated count")
	ok(bad_gap == 0, "every pair of humps is separated by water below -1 m")
	ok(bad_crest == 0, "every crest sample is backed by a body vertex at that height")
	ok(bad_surface == 0, "crest tops and surface_h stay inside the readable band")
	ok(bad_teeth == 0, "teeth measure 9..13 per side in both rows (jaw and upper)")
	ok(bad_spines == 0, "dorsal ridge measures 6..9 spines on the body mesh")
	ok(bad_jaw_pos == 0, "jaw pivot sits at the head, above the trough depth")
	ok(bad_fluke == 0, "fluke beats 0.35..0.6 Hz and breaks the surface")
	ok(bad_flip == 0, "four flippers, two per side, reaching out at the waterline")

	# the upper teeth must hang clear of the head, and the lower jaw must sit below the
	# upper row: that is what makes the maw readable from the side
	var b2: Dictionary = Lev.build("leviathan", 42)
	var body_mesh2: ArrayMesh = b2["body"]
	var body_v2: PackedVector3Array = verts_of(body_mesh2)
	var body_c2: PackedColorArray = cols_of(body_mesh2)
	var upper: Array = col_points(body_mesh2, Lev.C_TOOTH, 0.01)
	var y_top: float = 9.0
	for p in upper:
		y_top = minf(y_top, (p as Vector3).y)
	var clear: int = 0
	var checked: int = 0
	for p in upper:
		var v: Vector3 = p
		if absf(v.y - y_top) > 0.004:
			continue
		checked += 1
		var near_body: bool = false
		for i in body_v2.size():
			var bc: Color = body_c2[i]
			if absf(bc.r - Lev.C_TOOTH.r) < 0.01 and absf(bc.g - Lev.C_TOOTH.g) < 0.01:
				continue
			if body_v2[i].distance_to(v) < 0.09:
				near_body = true
				break
		if not near_body:
			clear += 1
	ok(checked >= 18, "the upper row has at least 18 tooth vertices to check", str(checked))
	ok(clear == checked, "every upper tooth stands clear of the head (visible fangs)",
		"%d/%d clear" % [clear, checked])
	var jaw2: Dictionary = part_of(b2, "jaw")
	var jaw_up_world: float = 0.0
	for v in verts_of(jaw2["mesh"]):
		jaw_up_world = maxf(jaw_up_world, v.y + (jaw2["offset"] as Vector3).y)
	ok(jaw_up_world > 0.05, "the lower jaw rides at the waterline, not under it",
		"%.2f" % jaw_up_world)
	ok(y_top > -0.35 and y_top < 0.10, "the upper teeth hang in the 0.35 m below the lip",
		"%.2f" % y_top)


func test_jaw_opens() -> void:
	var b: Dictionary = Lev.build("leviathan", 7)
	var jaw: Dictionary = part_of(b, "jaw")
	# fore-most lower-jaw vertex (the tooth tip / jaw tip) must drop when it opens
	var vs: PackedVector3Array = verts_of(jaw["mesh"])
	var off: Vector3 = jaw["offset"]
	var tz: float = 1e9
	var tip := Vector3.ZERO
	for v in vs:
		if v.z < tz:
			tz = v.z
			tip = v
	var closed_y: float = rot_x(tip, 0.0).y + off.y
	var open_y: float = rot_x(tip, deg_to_rad(-JAW_MAX_DEG)).y + off.y
	ok(open_y < closed_y - 0.55, "lower jaw tip drops when the jaw opens 28 deg",
		"%.2f -> %.2f" % [closed_y, open_y])
	var open_back_y: float = rot_x(tip, deg_to_rad(JAW_MAX_DEG)).y + off.y
	ok(open_back_y > closed_y, "the opposite sign raises the jaw (sign convention documented)")
	# phase() drives the same joint
	var peak: float = 0.0
	var trough: float = 99.0
	var ok_range: bool = true
	var ok_sign: bool = true
	for i in 600:
		var t: float = float(i) * 0.01
		var ph: Dictionary = Lev.phase(t, {"fluke_hz": float(b["fluke_hz"]), "humps": int(b["humps"])})
		var d: float = float(ph["jaw_deg"])
		peak = maxf(peak, d)
		trough = minf(trough, d)
		if d < -0.0001 or d > JAW_MAX_DEG + 0.0001:
			ok_range = false
		if float(ph["jaw_angle"]) > 0.0001:
			ok_sign = false
	ok(ok_range, "phase jaw stays inside 0..28 deg over 6 s", "%.2f..%.2f" % [trough, peak])
	ok(peak > 27.5 and trough < 0.5, "phase jaw opens to 28 deg and closes to 0",
		"%.2f..%.2f" % [trough, peak])
	ok(ok_sign, "phase jaw_angle is never positive (never bites upward)")
	var ph0: Dictionary = Lev.phase(1.234, {"humps": 6})
	var ph1: Dictionary = Lev.phase(1.234, {"humps": 6})
	ok(ph0 == ph1, "phase(t) is deterministic for the same arguments")


func test_phase_fluke_and_humps() -> void:
	var hz: float = 0.47
	var a: Dictionary = Lev.phase(0.30, {"fluke_hz": hz, "humps": 5})
	var b: Dictionary = Lev.phase(0.30 + 1.0 / hz, {"fluke_hz": hz, "humps": 5})
	ok(absf(float(a["fluke_angle"]) - float(b["fluke_angle"])) < 1e-6,
		"fluke repeats exactly once per beat period", "%.5f vs %.5f" % [float(a["fluke_angle"]), float(b["fluke_angle"])])
	var c: Dictionary = Lev.phase(0.30 + 0.5 / hz, {"fluke_hz": hz, "humps": 5})
	ok(float(a["fluke_angle"]) * float(c["fluke_angle"]) < 0.0,
		"fluke is at the opposite phase half a beat later")
	ok((a["hump_dy"] as Array).size() == 5, "phase publishes one heave per hump")
	var sum: float = 0.0
	for d in a["hump_dy"]:
		sum += float(d)
	ok(absf(sum) < 1e-6, "hump heave sums to zero (no net bob)", "%.6f" % sum)
	var lo: float = 9.0
	var hi: float = -9.0
	for i in 400:
		var p: Dictionary = Lev.phase(float(i) * 0.05, {"fluke_hz": hz, "humps": 5})
		lo = minf(lo, float(p["fluke_deg"]))
		hi = maxf(hi, float(p["fluke_deg"]))
	ok(lo < -15.0 and hi > 15.0 and absf(hi - 22.0) < 0.5,
		"fluke beats +-22 deg over 20 s", "%.2f..%.2f" % [lo, hi])


func test_determinism_and_variety() -> void:
	var a: Dictionary = Lev.build("leviathan", 42)
	var b: Dictionary = Lev.build("leviathan", 42)
	var va: PackedVector3Array = verts_of(a["body"])
	var vb: PackedVector3Array = verts_of(b["body"])
	var same: bool = va.size() == vb.size()
	if same:
		for i in va.size():
			if va[i].distance_to(vb[i]) > 1e-6:
				same = false
				break
	ok(same, "same seed rebuilds the identical body vertex for vertex")
	ok(is_equal_approx(float(a["length"]), float(b["length"]))
		and is_equal_approx(float(a["fluke_hz"]), float(b["fluke_hz"]))
		and int(a["humps"]) == int(b["humps"]),
		"same seed rebuilds identical measurements")
	ok(String(a["seed_key"]) == "leviathan:42", "seed_key names the kind and seed",
		String(a["seed_key"]))
	var seen: Dictionary = {}
	for s in SEEDS:
		var w: Dictionary = Lev.build("leviathan", int(s))
		seen["%.2f|%d|%d" % [float(w["length"]), int(w["humps"]), int(w["dorsal_spines"])]] = true
	ok(seen.size() >= 5, "different seeds give different bodies", "%d distinct" % seen.size())


func test_normals_and_winding() -> void:
	# every stored normal must agree with the triangle it belongs to, and the body must
	# face outward (a flipped winding would cull the monster from outside)
	var b: Dictionary = Lev.build("leviathan", 42)
	var body: ArrayMesh = b["body"]
	var vs: PackedVector3Array = verts_of(body)
	var ns: PackedVector3Array = normals_of(body)
	var bad: int = 0
	var total: int = 0
	var outward: int = 0
	var spine: Array = b["spine"]
	for i in range(0, vs.size(), 3):
		var p0: Vector3 = vs[i]
		var p1: Vector3 = vs[i + 1]
		var p2: Vector3 = vs[i + 2]
		var fn: Vector3 = (p2 - p0).cross(p1 - p0)
		if fn.length_squared() < 1e-14:
			continue
		fn = fn.normalized()
		total += 1
		if fn.dot(ns[i]) < 1.0 - NORM_TOL:
			bad += 1
		var cen: Vector3 = (p0 + p1 + p2) / 3.0
		var near: Dictionary = spine[0]
		var bd: float = 1e9
		for s in spine:
			var d: float = absf(float(s["z"]) - cen.z)
			if d < bd:
				bd = d
				near = s
		if fn.dot(cen - Vector3(0.0, float(near["y"]), float(near["z"]))) > 0.0:
			outward += 1
	ok(bad == 0, "stored normals match every face normal", "%d/%d bad" % [bad, total])
	ok(float(outward) / float(total) > 0.95, "body triangles face outward",
		"%d/%d" % [outward, total])


func test_legacy_kinds() -> void:
	var k: Dictionary = Lev.build("kraken", 5)
	ok(String(k["kind"]) == "leviathan", "legacy \"kraken\" builds the new leviathan body",
		String(k["kind"]))
	ok(int(k["humps"]) >= 5 and int(k["humps"]) <= 7, "kraken alias still in the class bands")
	var s: Dictionary = Lev.build("siren", 5)
	var ms: Dictionary = MonsterMesh.build("siren", 5)
	ok(String(s["seed_key"]) == String(ms["seed_key"]),
		"siren is delegated to monster_mesh.gd untouched", String(s["seed_key"]))
	ok(is_equal_approx(float(s["radius"]), float(ms["radius"])) and float(s["radius"]) > 2.9
		and float(s["radius"]) < 5.1, "siren keeps its footprint", "%.2f" % float(s["radius"]))
	ok((s["parts"] as Array).size() >= 3, "siren still has its parts")


func _col_box_ok(c: Color) -> bool:
	return c.r >= 0.03 and c.g >= 0.03 and c.b >= 0.03 and c.r <= 0.62 and c.g <= 0.62 and c.b <= 0.62


func test_blood_burst() -> void:
	var bad_cloud: int = 0
	var bad_drops: int = 0
	var bad_wound: int = 0
	var bad_col: int = 0
	var n_seeds: int = 30
	for i in n_seeds:
		var s: int = i * 7 + 1
		var burst: Dictionary = Lev.blood_burst(s, Vector3(float(i), 0.5, -float(i)), Vector3(0.2, 1.1, -2.0))
		var cloud: Dictionary = burst["cloud"]
		var r: float = float(cloud["radius"])
		var a: float = float(cloud["alpha"])
		var life: float = float(cloud["life"])
		if r < 1.2 or r > 2.4 or a < 0.30 or a > 0.55 or life < 4.0 or life > 7.0:
			bad_cloud += 1
		var cc: Color = cloud["colour"]
		if cc.r < 0.35 or cc.r > 0.55 or cc.g < 0.05 or cc.g > 0.10 or cc.b < 0.06 or cc.b > 0.10:
			bad_col += 1
		if not _col_box_ok(cc):
			bad_col += 1
		var drops: Array = burst["droplets"]
		if drops.size() < 15 or drops.size() > 30:
			bad_drops += 1
		for d in drops:
			var dd: Dictionary = d
			var dl: float = float(dd["life"])
			if dl < 0.6 or dl > 1.2:
				bad_drops += 1
			if not _col_box_ok(dd["colour"]):
				bad_col += 1
			if (dd["colour"] as Color).a <= 0.0 or (dd["colour"] as Color).a > 0.86:
				bad_col += 1
		var w: Dictionary = burst["wound"]
		if not is_equal_approx(float(w["life"]), 20.0) or not is_equal_approx(float(w["alpha"]), 0.5):
			bad_wound += 1
		var wc: Color = w["colour"]
		if not _col_box_ok(wc) or wc.r > 0.30 or wc.r < 0.10:
			bad_wound += 1
	ok(bad_cloud == 0, "cloud stays in radius 1.2..2.4 m, alpha 0.30..0.55, life 4..7 s")
	ok(bad_col == 0, "no blood colour leaves the box (min ch >= 0.03, max <= 0.62, no pure red)")
	ok(bad_drops == 0, "15..30 droplets, each living 0.6..1.2 s")
	ok(bad_wound == 0, "wound mark: dark, alpha 0.5, persists 20 s")

	# cloud tint box, separately, so a failure says which knob moved
	var tint_ok: bool = true
	for i in n_seeds:
		var c2: Color = Lev.blood_burst(i * 3 + 2)["cloud"]["colour"]
		if c2.r < 0.35 - 1e-6 or c2.r > 0.55 + 1e-6 or c2.g < 0.05 - 1e-6 or c2.g > 0.10 + 1e-6 \
				or c2.b < 0.06 - 1e-6 or c2.b > 0.10 + 1e-6:
			tint_ok = false
	ok(tint_ok, "cloud tint sits in 0.35/0.05/0.06 .. 0.55/0.10/0.10")

	# clamp_blood really clamps
	var hot: Color = Lev.clamp_blood(Color(1.0, 0.0, 0.0), 1.0)
	ok(is_equal_approx(hot.r, 0.62) and is_equal_approx(hot.g, 0.03) and is_equal_approx(hot.b, 0.03),
		"clamp_blood kills pure red", str(hot))
	ok(hot.r + hot.g + hot.b < 1.0, "no blood colour is saturated")


func test_blood_parabolas_and_life() -> void:
	var burst: Dictionary = Lev.blood_burst(99, Vector3(0.0, 0.6, 0.0), Vector3(0.0, 1.2, 6.0))
	var drops: Array = burst["droplets"]
	var bad_parabola: int = 0
	var bad_apex: int = 0
	for d in drops:
		var dd: Dictionary = d
		var dt: float = 0.05
		var y0: float = Lev.droplet_pos(dd, 0.0).y
		var y1: float = Lev.droplet_pos(dd, dt).y
		var y2: float = Lev.droplet_pos(dd, 2.0 * dt).y
		var acc: float = (y2 - 2.0 * y1 + y0) / (dt * dt)
		if absf(acc + 9.8) > 0.001:
			bad_parabola += 1
		var v: Vector3 = dd["vel"]
		var apex: float = y0 + v.y * v.y / (2.0 * 9.8)
		if apex - y0 < 0.3 or apex - y0 > 2.2:
			bad_apex += 1
		# horizontal motion is linear in t: x(2dt) - x(dt) == x(dt) - x(0)
		var x0: float = Lev.droplet_pos(dd, 0.0).x
		var x1: float = Lev.droplet_pos(dd, dt).x
		var x2: float = Lev.droplet_pos(dd, 2.0 * dt).x
		if absf((x2 - x1) - (x1 - x0)) > 0.001:
			bad_parabola += 1
	ok(bad_parabola == 0, "every droplet flies a true parabola (g = 9.8, linear x)")
	ok(bad_apex == 0, "every droplet arcs 0.3..2.2 m above the wound")

	var s0: Dictionary = Lev.blood_sample(burst, 0.0)
	var s_mid: Dictionary = Lev.blood_sample(burst, 2.0)
	var s_late: Dictionary = Lev.blood_sample(burst, 19.9)
	var s_dead: Dictionary = Lev.blood_sample(burst, 20.1)
	ok(is_equal_approx(float(s0["cloud_alpha"]), 0.0), "cloud fades in from zero")
	ok(float(s_mid["cloud_alpha"]) > 0.15, "cloud is clearly visible at 2 s",
		"%.3f" % float(s_mid["cloud_alpha"]))
	ok(float(s_late["cloud_alpha"]) <= 0.001, "cloud is gone once its life is over")
	ok(float(s_late["wound_alpha"]) == 0.5, "wound still reads at alpha 0.5 after 19.9 s")
	ok(float(s_dead["wound_alpha"]) == 0.0, "wound is gone after its 20 s")
	ok((s0["droplets"] as Array).size() == drops.size(), "all droplets are in the air at age 0")
	var old: Dictionary = Lev.blood_sample(burst, 1.25)
	ok((old["droplets"] as Array).is_empty(), "no droplet outlives its 1.2 s")
	var r_min: float = 9.0
	var r_max: float = 0.0
	var a_prev: float = -1.0
	var mono: bool = true
	for i in 120:
		var smp: Dictionary = Lev.blood_sample(burst, float(i) * 0.06)
		r_min = minf(r_min, float(smp["cloud_radius"]))
		r_max = maxf(r_max, float(smp["cloud_radius"]))
		var ca: float = float(smp["cloud_alpha"])
		if i > 10 and ca > a_prev + 1e-6:
			mono = false
		a_prev = ca
	ok(r_min >= 1.2 * 0.54 and r_max <= 2.4 + 1e-6, "cloud radius never leaves the band",
		"%.2f..%.2f" % [r_min, r_max])
	ok(mono, "cloud alpha only ever fades after the fade-in")
	ok(bool(burst["cloud"].has("spin")) and bool(burst["wound"].has("radius")),
		"burst carries the render knobs (spin, wound radius)")


func test_blood_determinism() -> void:
	var a: Dictionary = Lev.blood_burst(1234, Vector3(1.0, 2.0, 3.0))
	var b: Dictionary = Lev.blood_burst(1234, Vector3(1.0, 2.0, 3.0))
	var same: bool = String(str(a)) == String(str(b))
	ok(same, "same seed rebuilds the identical burst")
	var c: Dictionary = Lev.blood_burst(1235, Vector3(1.0, 2.0, 3.0))
	ok(String(str(a)) != String(str(c)), "a different seed gives a different burst")
	var same_twice: bool = Lev.blood_sample(a, 1.5) == Lev.blood_sample(a, 1.5)
	ok(same_twice, "blood_sample is closed form and repeatable")


func _run() -> void:
	t_start = Time.get_ticks_usec()
	test_class_contract()
	test_shape_and_compat()
	test_silhouette_bands()
	test_jaw_opens()
	test_phase_fluke_and_humps()
	test_determinism_and_variety()
	test_normals_and_winding()
	test_legacy_kinds()
	test_blood_burst()
	test_blood_parabolas_and_life()
	test_blood_determinism()
	var total_us: float = float(Time.get_ticks_usec() - t_start)
	print("MEASURE suite=%.3f s" % (total_us / 1000000.0))
	ok(total_us < 40000000.0, "suite finishes inside 40 s")
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
