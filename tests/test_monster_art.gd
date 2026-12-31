extends SceneTree
## Headless art tests for the leviathan / siren meshes (scripts/render/monster_mesh.gd).
##
## Everything here is measured back out of the committed ArrayMeshes: vertex counts,
## triangle counts, AABBs, normals, baked vertex colours, per-part pivots and phases.
## Nothing is read from a number the builder claims except as a cross-check.
##
## Run: godot --headless --path . --script tests/test_monster_art.gd

const MonsterMesh = preload("res://scripts/render/monster_mesh.gd")

const KRAKEN_MAX_VERTS := 6000
const SIREN_MAX_VERTS := 3000
const KRAKEN_RADIUS := Vector2(7.0, 12.0)
const SIREN_RADIUS := Vector2(3.0, 5.0)
const SURFACE_BAND := Vector2(0.5, 1.6)
const NORM_TOL := 0.001
const AMP_BAND := Vector2(0.08, 0.40)
const SPEED_BAND := Vector2(0.30, 1.60)

var passes: int = 0
var fails: int = 0
var builds: int = 0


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


func _build(kind: String, seed_value: int = 1) -> Dictionary:
	builds += 1
	return MonsterMesh.build(kind, seed_value)


# ------------------------------------------------------------------ mesh probing

func verts_of(mesh: ArrayMesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	var arr: Array = mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	return vs


func norms_of(mesh: ArrayMesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	var arr: Array = mesh.surface_get_arrays(0)
	if arr.size() <= Mesh.ARRAY_NORMAL or arr[Mesh.ARRAY_NORMAL] == null:
		return PackedVector3Array()
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	return ns


func cols_of(mesh: ArrayMesh) -> PackedColorArray:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedColorArray()
	var arr: Array = mesh.surface_get_arrays(0)
	if arr.size() <= Mesh.ARRAY_COLOR or arr[Mesh.ARRAY_COLOR] == null:
		return PackedColorArray()
	var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	return cs


func tris_of(mesh: ArrayMesh) -> int:
	if mesh == null or mesh.get_surface_count() == 0:
		return 0
	var arr: Array = mesh.surface_get_arrays(0)
	var idx: Variant = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
	if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
		return int((idx as PackedInt32Array).size() / 3)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	return int(vs.size() / 3)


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


func total_verts(b: Dictionary) -> int:
	var n: int = verts_of(b["body"]).size()
	for p in b["parts"]:
		n += verts_of((p as Dictionary)["mesh"]).size()
	return n


func total_tris(b: Dictionary) -> int:
	var n: int = tris_of(b["body"])
	for p in b["parts"]:
		n += tris_of((p as Dictionary)["mesh"])
	return n


func bad_positions(mesh: ArrayMesh) -> String:
	var vs: PackedVector3Array = verts_of(mesh)
	for i in vs.size():
		var v: Vector3 = vs[i]
		if is_nan(v.x) or is_nan(v.y) or is_nan(v.z) or is_inf(v.x) or is_inf(v.y) or is_inf(v.z):
			return "vertex %d = %s" % [i, str(v)]
	var ns: PackedVector3Array = norms_of(mesh)
	for i in ns.size():
		var n: Vector3 = ns[i]
		if is_nan(n.x) or is_nan(n.y) or is_nan(n.z) or is_inf(n.x) or is_inf(n.y) or is_inf(n.z):
			return "normal %d = %s" % [i, str(n)]
	return ""


func norm_range(meshes: Array) -> Vector2:
	var lo: float = INF
	var hi: float = -INF
	for m in meshes:
		var ns: PackedVector3Array = norms_of(m)
		for n in ns:
			var l: float = (n as Vector3).length()
			lo = minf(lo, l)
			hi = maxf(hi, l)
	return Vector2(lo, hi)


func alpha_bad(meshes: Array) -> int:
	var bad: int = 0
	for m in meshes:
		var cs: PackedColorArray = cols_of(m)
		for c in cs:
			if (c as Color).a != 1.0:
				bad += 1
	return bad


func vhash(vs: PackedVector3Array) -> int:
	var arr: Array = []
	for v in vs:
		arr.append(v)
	return hash(var_to_bytes(arr))


func all_meshes(b: Dictionary) -> Array:
	var out: Array = [b["body"]]
	for p in b["parts"]:
		out.append((p as Dictionary)["mesh"])
	return out


func colours_present(mesh: ArrayMesh, col: Color, tol: float) -> int:
	var vs: PackedVector3Array = verts_of(mesh)
	var cs: PackedColorArray = cols_of(mesh)
	var n: int = 0
	for i in mini(vs.size(), cs.size()):
		var c: Color = cs[i]
		if near(c.r, col.r, tol) and near(c.g, col.g, tol) and near(c.b, col.b, tol):
			n += 1
	return n


func part_top_world(p: Dictionary) -> float:
	var mesh: ArrayMesh = p["mesh"]
	var box: AABB = aabb_of(mesh)
	return box.end.y + (p["offset"] as Vector3).y


func part_reach_world(p: Dictionary) -> float:
	var mesh: ArrayMesh = p["mesh"]
	var vs: PackedVector3Array = verts_of(mesh)
	var off: Vector3 = p["offset"]
	var r: float = 0.0
	for v in vs:
		var w: Vector3 = v + off
		r = maxf(r, sqrt(w.x * w.x + w.z * w.z))
	return r


func measured_footprint(b: Dictionary) -> float:
	var r: float = 0.0
	var vs: PackedVector3Array = verts_of(b["body"])
	for v in vs:
		r = maxf(r, sqrt(v.x * v.x + v.z * v.z))
	for p in b["parts"]:
		r = maxf(r, part_reach_world(p))
	return r


func min_offset_gap(b: Dictionary) -> float:
	var parts: Array = b["parts"]
	var best: float = INF
	for i in parts.size():
		for j in range(i + 1, parts.size()):
			var a: Vector3 = (parts[i] as Dictionary)["offset"]
			var c: Vector3 = (parts[j] as Dictionary)["offset"]
			best = minf(best, a.distance_to(c))
	return best


# ----------------------------------------------------------------------- run

func _run() -> void:
	var t_all: int = Time.get_ticks_usec()
	var kraken: Dictionary = _build("kraken", 7)
	var siren: Dictionary = _build("siren", 7)
	var kraken_again: Dictionary = _build("kraken", 7)
	var siren_again: Dictionary = _build("siren", 7)
	var kraken13: Dictionary = _build("kraken", 13)
	var siren13: Dictionary = _build("siren", 13)
	var fallback: Dictionary = _build("leviathan", 7)
	var upper: Dictionary = _build(" SIREN ", 7)
	var defaulted: Dictionary = _build("kraken")

	_test_keys(kraken, "kraken")
	_test_keys(siren, "siren")
	_test_budget(kraken, "kraken", KRAKEN_MAX_VERTS)
	_test_budget(siren, "siren", SIREN_MAX_VERTS)
	_test_parts(kraken, "kraken")
	_test_parts(siren, "siren")
	_test_integrity(kraken, "kraken")
	_test_integrity(siren, "siren")
	_test_normals(kraken, "kraken")
	_test_normals(siren, "siren")
	_test_alpha(kraken, "kraken")
	_test_alpha(siren, "siren")
	_test_radius(kraken, "kraken", KRAKEN_RADIUS)
	_test_radius(siren, "siren", SIREN_RADIUS)
	_test_surface(kraken, "kraken")
	_test_surface(siren, "siren")
	_test_determinism(kraken, kraken_again, "kraken")
	_test_determinism(siren, siren_again, "siren")
	_test_seeds(kraken, kraken13, "kraken")
	_test_seeds(siren, siren13, "siren")
	_test_kind(kraken, siren, fallback, upper, defaulted)
	_test_parts_numbers(kraken, "kraken")
	_test_parts_numbers(siren, "siren")
	_test_colours(kraken, "kraken")
	_test_colours(siren, "siren")
	_test_style(kraken, "kraken")
	_test_style(siren, "siren")
	_test_seed_bands()

	var ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("MEASURE build_calls=%d total_ms=%.0f" % [builds, ms])
	ok(builds >= 6, "the suite calls build at least 6 times", str(builds))
	ok(ms < 4000.0, "the whole suite finishes in under 4 s", "%.0f ms" % ms)
	print("RESULT passes=%d fails=%d  (%.0f ms, %d builds)" % [passes, fails, ms, builds])
	quit(0 if fails == 0 else 1)


# --------------------------------------------------------------------- shape

func _test_keys(b: Dictionary, tag: String) -> void:
	var need: Array = ["body", "parts", "radius", "tris", "verts", "surface_h", "seed_key"]
	var missing: Array = []
	for k in need:
		if not b.has(k):
			missing.append(k)
	ok(missing.is_empty(), "%s build() keeps every frozen key" % tag, str(missing))
	ok(b["body"] is ArrayMesh, "%s body is an ArrayMesh" % tag)
	ok(typeof(b["parts"]) == TYPE_ARRAY, "%s parts is an Array" % tag)
	ok(typeof(b["radius"]) == TYPE_FLOAT, "%s radius is a float" % tag)
	ok(typeof(b["tris"]) == TYPE_INT and typeof(b["verts"]) == TYPE_INT,
		"%s tris/verts are ints" % tag)
	ok(typeof(b["surface_h"]) == TYPE_FLOAT, "%s surface_h is a float" % tag)
	ok(typeof(b["seed_key"]) == TYPE_STRING, "%s seed_key is a String" % tag)
	ok(String(b["seed_key"]) == "%s:7" % tag, "%s seed_key names kind and seed" % tag,
		String(b["seed_key"]))


func _test_budget(b: Dictionary, tag: String, cap: int) -> void:
	var v: int = total_verts(b)
	var t: int = total_tris(b)
	var bv: int = verts_of(b["body"]).size()
	var bt: int = tris_of(b["body"])
	print("MEASURE %-7s verts=%d tris=%d body=%d/%d parts=%d radius=%.3f surface_h=%.3f" % [
		tag, v, t, bv, bt, (b["parts"] as Array).size(), float(b["radius"]), float(b["surface_h"])])
	ok(v > 0, "%s mesh is not empty" % tag, str(v))
	ok(v <= cap, "%s verts within budget %d" % [tag, cap], str(v))
	ok(int(b["verts"]) == v, "%s reported verts match the meshes" % tag,
		"%d vs %d" % [int(b["verts"]), v])
	ok(int(b["tris"]) == t, "%s reported tris match the meshes" % tag,
		"%d vs %d" % [int(b["tris"]), t])
	ok(absf(float(t) - float(v) / 3.0) <= 2.0, "%s tris == verts/3 within 2" % tag,
		"%d vs %.2f" % [t, float(v) / 3.0])
	var idx_ok: bool = true
	for m in all_meshes(b):
		var arr: Array = (m as ArrayMesh).surface_get_arrays(0)
		var idx: Variant = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
		if not (idx is PackedInt32Array) or (idx as PackedInt32Array).size() != verts_of(m).size():
			idx_ok = false
	ok(idx_ok, "%s every mesh carries one index entry per vertex" % tag)


func _test_parts(b: Dictionary, tag: String) -> void:
	var parts: Array = b["parts"]
	ok(parts.size() >= 3 and parts.size() <= 10, "%s has 3..10 animated parts" % tag,
		str(parts.size()))
	var need: Array = ["mesh", "offset", "phase", "amp", "speed"]
	var missing: Array = []
	for p in parts:
		var d: Dictionary = p
		for k in need:
			if not d.has(k):
				missing.append(String(k))
	ok(missing.is_empty(), "%s every part carries mesh/offset/phase/amp/speed" % tag,
		str(missing))
	var types_ok: bool = true
	var small: Array = []
	for p in parts:
		var d: Dictionary = p
		types_ok = types_ok and (d["mesh"] is ArrayMesh)
		types_ok = types_ok and typeof(d["offset"]) == TYPE_VECTOR3
		types_ok = types_ok and typeof(d["phase"]) == TYPE_FLOAT
		types_ok = types_ok and typeof(d["amp"]) == TYPE_FLOAT
		types_ok = types_ok and typeof(d["speed"]) == TYPE_FLOAT
		var pv: int = verts_of(d["mesh"]).size()
		if pv <= 0 or pv % 3 != 0:
			small.append(pv)
	ok(types_ok, "%s part fields have the frozen types" % tag)
	ok(small.is_empty(), "%s every part mesh is a non-empty triangle soup" % tag, str(small))
	var own: int = 0
	for p in parts:
		if (p as Dictionary)["mesh"] != b["body"]:
			own += 1
	ok(own == parts.size(), "%s no part reuses the body mesh" % tag, "%d" % own)


# ------------------------------------------------------------------ integrity

func _test_integrity(b: Dictionary, tag: String) -> void:
	var bad: String = bad_positions(b["body"])
	ok(bad == "", "%s body has no NaN/INF in vertices or normals" % tag, bad)
	var bad_parts: Array = []
	for p in b["parts"]:
		var d: Dictionary = p
		var s: String = bad_positions(d["mesh"])
		if s != "":
			bad_parts.append(s)
	ok(bad_parts.is_empty(), "%s parts have no NaN/INF in vertices or normals" % tag,
		str(bad_parts))
	var meshes: Array = all_meshes(b)
	ok(meshes.size() == (b["parts"] as Array).size() + 1, "%s probing every mesh" % tag,
		str(meshes.size()))


func _test_normals(b: Dictionary, tag: String) -> void:
	var r: Vector2 = norm_range(all_meshes(b))
	ok(r.x >= 1.0 - NORM_TOL and r.y <= 1.0 + NORM_TOL,
		"%s every normal is unit length within 1e-3" % tag,
		"min=%.6f max=%.6f" % [r.x, r.y])


func _test_alpha(b: Dictionary, tag: String) -> void:
	var bad: int = alpha_bad(all_meshes(b))
	ok(bad == 0, "%s every vertex colour has alpha 1" % tag, str(bad))


# --------------------------------------------------------------- footprint

func _test_radius(b: Dictionary, tag: String, band: Vector2) -> void:
	var r: float = float(b["radius"])
	var measured: float = measured_footprint(b)
	ok(r >= band.x and r <= band.y, "%s radius inside %.0f..%.0f m" % [tag, band.x, band.y],
		"%.3f" % r)
	ok(near(r, measured, 0.02), "%s radius is the measured footprint" % tag,
		"%.3f vs %.3f" % [r, measured])
	ok(r > float(b["surface_h"]), "%s footprint is wider than the mound is tall" % tag,
		"%.2f > %.2f" % [r, float(b["surface_h"])])


func _test_surface(b: Dictionary, tag: String) -> void:
	var sh: float = float(b["surface_h"])
	var box: AABB = aabb_of(b["body"])
	ok(sh >= SURFACE_BAND.x and sh <= SURFACE_BAND.y,
		"%s surface_h inside %.1f..%.1f m" % [tag, SURFACE_BAND.x, SURFACE_BAND.y],
		"%.3f" % sh)
	ok(near(sh, box.end.y, 0.0001), "%s surface_h is the body crest" % tag,
		"%.4f vs %.4f" % [sh, box.end.y])
	print("MEASURE %-7s body_size=(%.2f, %.2f, %.2f) bottom=%.2f crest=%.2f" % [
		tag, box.size.x, box.size.y, box.size.z, box.position.y, box.end.y])
	ok(box.position.y <= 0.05, "%s body sits at or below the waterline" % tag,
		"min y=%.3f" % box.position.y)
	ok(box.position.y < -0.2, "%s body dips below the water" % tag, "%.2f" % box.position.y)
	ok(box.end.y >= sh - 0.1, "%s body crest reaches surface_h" % tag,
		"%.3f >= %.3f" % [box.end.y, sh - 0.1])


# ------------------------------------------------------------- determinism

func _test_determinism(a: Dictionary, b: Dictionary, tag: String) -> void:
	var va: PackedVector3Array = verts_of(a["body"])
	var vb: PackedVector3Array = verts_of(b["body"])
	print("MEASURE %-7s vertex_hash=%d verts=%d radius=%.3f" % [tag, vhash(va), va.size(), float(a["radius"])])
	ok(va.size() == vb.size(), "%s rebuild keeps the vert count" % tag, str(va.size()))
	ok(vhash(va) == vhash(vb), "%s rebuild hashes the same vertex array" % tag,
		str(vhash(va)))
	ok(va == vb, "%s rebuild reproduces every vertex" % tag)
	ok(int(b["verts"]) == int(a["verts"]) and int(b["tris"]) == int(a["tris"]),
		"%s rebuild keeps verts/tris" % tag, "%d/%d" % [int(b["verts"]), int(b["tris"])])
	ok(float(b["radius"]) == float(a["radius"]), "%s rebuild keeps radius" % tag)
	var parts_a: Array = a["parts"]
	var parts_b: Array = b["parts"]
	var same: bool = true
	var hash_same: bool = true
	for i in mini(parts_a.size(), parts_b.size()):
		var pa: Dictionary = parts_a[i]
		var pb: Dictionary = parts_b[i]
		same = same and (pa["offset"] == pb["offset"]) and (pa["phase"] == pb["phase"]) \
			and (pa["amp"] == pb["amp"]) and (pa["speed"] == pb["speed"])
		hash_same = hash_same and vhash(verts_of(pa["mesh"])) == vhash(verts_of(pb["mesh"]))
	ok(same, "%s rebuild keeps every part pivot/phase/amp/speed" % tag)
	ok(hash_same, "%s rebuild hashes the same part vertices" % tag)


func _test_seeds(a: Dictionary, b: Dictionary, tag: String) -> void:
	var va: PackedVector3Array = verts_of(a["body"])
	var vb: PackedVector3Array = verts_of(b["body"])
	print("MEASURE %-7s hash_seed7=%d hash_seed13=%d" % [tag, vhash(va), vhash(vb)])
	ok(vhash(va) != vhash(vb), "%s seeds 7 and 13 give different vertex hashes" % tag)
	ok(String(b["seed_key"]) == "%s:13" % tag, "%s seed_key follows the seed" % tag,
		String(b["seed_key"]))
	var oa: Array = []
	var ob: Array = []
	for p in a["parts"]:
		oa.append((p as Dictionary)["offset"])
	for p in b["parts"]:
		ob.append((p as Dictionary)["offset"])
	ok(str(oa) != str(ob), "%s a new seed moves the part pivots" % tag)


func _test_kind(kraken: Dictionary, siren: Dictionary, fallback: Dictionary,
		upper: Dictionary, defaulted: Dictionary) -> void:
	ok(kraken["parts"].size() != siren["parts"].size(), "kinds differ in part count",
		"%d vs %d" % [kraken["parts"].size(), siren["parts"].size()])
	ok(float(kraken["radius"]) > float(siren["radius"]) + 2.0,
		"kraken footprint band is far above the siren band",
		"%.2f vs %.2f" % [float(kraken["radius"]), float(siren["radius"])])
	ok(int(kraken["verts"]) != int(siren["verts"]), "kinds differ in vertex count",
		"%d vs %d" % [int(kraken["verts"]), int(siren["verts"])])
	ok(String(fallback["seed_key"]) == "kraken:7",
		"an unknown kind falls back to the kraken", String(fallback["seed_key"]))
	ok(vhash(verts_of(fallback["body"])) == vhash(verts_of(kraken["body"])),
		"the unknown-kind fallback is the same kraken mesh")
	ok(String(upper["seed_key"]) == "siren:7", "kind names are trimmed and lowercased",
		String(upper["seed_key"]))
	ok(String(defaulted["seed_key"]) == "kraken:1", "the default seed is 1",
		String(defaulted["seed_key"]))
	ok(vhash(verts_of(defaulted["body"])) != vhash(verts_of(kraken["body"])),
		"the default seed is not seed 7")


# ------------------------------------------------------------- part numbers

func _test_parts_numbers(b: Dictionary, tag: String) -> void:
	var parts: Array = b["parts"]
	var phases: Array = []
	var phase_ok: bool = true
	var amp_bad: Array = []
	var speed_bad: Array = []
	var off_bad: Array = []
	for p in parts:
		var d: Dictionary = p
		var ph: float = float(d["phase"])
		phases.append(ph)
		if ph < 0.0 or ph >= TAU:
			phase_ok = false
		var amp: float = float(d["amp"])
		var spd: float = float(d["speed"])
		if amp < AMP_BAND.x or amp > AMP_BAND.y:
			amp_bad.append(amp)
		if spd < SPEED_BAND.x or spd > SPEED_BAND.y:
			speed_bad.append(spd)
		var off: Vector3 = d["offset"]
		if off.length() > float(b["radius"]):
			off_bad.append(off.length())
	ok(phase_ok, "%s part phases sit inside one turn" % tag, str(phases.size()))
	var unique: Array = []
	for ph in phases:
		if not unique.has(ph):
			unique.append(ph)
	ok(unique.size() == phases.size(), "%s part phases are distinct (no lockstep pulse)" % tag,
		"%d of %d" % [unique.size(), phases.size()])
	ok(amp_bad.is_empty(), "%s amp inside 0.08..0.40" % tag, str(amp_bad))
	ok(speed_bad.is_empty(), "%s speed inside 0.30..1.60" % tag, str(speed_bad))
	ok(off_bad.is_empty(), "%s offsets sit inside the footprint" % tag, str(off_bad))
	ok(min_offset_gap(b) > 0.05, "%s part pivots are distinct points" % tag,
		"%.3f" % min_offset_gap(b))


# ------------------------------------------------------------------ colours

func _test_colours(b: Dictionary, tag: String) -> void:
	var body: ArrayMesh = b["body"]
	if tag == "kraken":
		var dark: int = colours_present(body, MonsterMesh.C_KRAKEN_DARK, 0.02)
		var light: int = colours_present(body, MonsterMesh.C_KRAKEN_LIGHT, 0.02)
		ok(dark > 0, "kraken mound carries the #1d2b26 dark body colour", str(dark))
		ok(light > 0, "kraken mound carries the #2f4436 upper body colour", str(light))
		var tip: int = 0
		for p in b["parts"]:
			tip += colours_present((p as Dictionary)["mesh"], MonsterMesh.C_KRAKEN_TIP, 0.01)
		ok(tip > 0, "kraken tentacle tips carry the #3d5c4a tip colour", str(tip))
	else:
		var skin: int = colours_present(body, MonsterMesh.C_SIREN_SKIN, 0.02)
		var tail: int = colours_present(body, MonsterMesh.C_SIREN_TAIL, 0.02)
		ok(skin > 0, "siren torso carries the #c8b6a4 skin colour", str(skin))
		ok(tail > 0, "siren tail coil carries the #2b4a56 tail colour", str(tail))
		var arms: int = 0
		for p in b["parts"]:
			arms += colours_present((p as Dictionary)["mesh"], MonsterMesh.C_SIREN_SKIN, 0.02)
		ok(arms > 0, "siren arms are skinned in the body colour", str(arms))


# -------------------------------------------------------------------- style

func _test_style(b: Dictionary, tag: String) -> void:
	var parts: Array = b["parts"]
	var top: float = -INF
	for p in parts:
		top = maxf(top, part_top_world(p))
	ok(top > float(b["surface_h"]), "%s animated parts rise above the body crest" % tag,
		"%.2f > %.2f" % [top, float(b["surface_h"])])
	if tag == "kraken":
		ok(parts.size() == 7, "kraken carries seven curling tentacles", str(parts.size()))
		var angs: Array = []
		for p in parts:
			var off: Vector3 = p["offset"]
			angs.append(atan2(off.z, off.x))
		angs.sort()
		var max_gap: float = 0.0
		for i in angs.size():
			var a0: float = float(angs[i])
			var a1: float = float(angs[(i + 1) % angs.size()])
			if i == angs.size() - 1:
				a1 += TAU
			max_gap = maxf(max_gap, a1 - a0)
		ok(max_gap < 1.6, "kraken tips are spread all round the mound",
			"max angular gap %.2f rad" % max_gap)
	else:
		ok(parts.size() == 4, "siren carries four animated pieces", str(parts.size()))
		var raised: int = 0
		for p in parts:
			var off: Vector3 = p["offset"]
			if absf(off.x) > 0.2 and off.y > float(b["surface_h"]) * 0.5:
				raised += 1
		ok(raised == 2, "siren has exactly two raised arms", str(raised))
		var fin: int = 0
		var tail: int = 0
		for p in parts:
			var d: Dictionary = p
			var off: Vector3 = d["offset"]
			if off.z < -0.2 and off.length() < 1.5:
				fin += 1
			if off.length() > 2.0:
				tail += 1
		ok(fin == 1, "siren has one dorsal fin behind the torso", str(fin))
		ok(tail == 1, "siren has one tail tip at the end of the coil", str(tail))
		ok(top > float(b["surface_h"]) + 0.05,
			"siren arms are raised above the head", "%.2f" % top)
	var reach: float = 0.0
	for p in parts:
		reach = maxf(reach, part_reach_world(p))
	print("MEASURE %-7s parts_top=%.2f part_world_reach=%.2f radius=%.2f offset_gap=%.2f" % [
		tag, top, reach, float(b["radius"]), min_offset_gap(b)])
	ok(reach <= float(b["radius"]) + 0.001, "%s every part stays inside the footprint" % tag,
		"%.3f <= %.3f" % [reach, float(b["radius"])])


# ------------------------------------------------------- bands across seeds

func _test_seed_bands() -> void:
	var seeds: Array = [0, 1, 13, 99, -3, 1234567]
	var k_parts: int = 0
	var s_parts: int = 0
	for s in seeds:
		var k: Dictionary = _build("kraken", int(s))
		var si: Dictionary = _build("siren", int(s))
		if k_parts == 0:
			k_parts = k["parts"].size()
			s_parts = si["parts"].size()
		print("MEASURE seed %-8d kraken v=%d r=%.2f h=%.2f | siren v=%d r=%.2f h=%.2f" % [
			int(s), int(k["verts"]), float(k["radius"]), float(k["surface_h"]),
			int(si["verts"]), float(si["radius"]), float(si["surface_h"])])
		var kr: float = float(k["radius"])
		var sr: float = float(si["radius"])
		ok(kr >= KRAKEN_RADIUS.x and kr <= KRAKEN_RADIUS.y,
			"seed %d kraken radius stays in band" % int(s), "%.2f" % kr)
		ok(sr >= SIREN_RADIUS.x and sr <= SIREN_RADIUS.y,
			"seed %d siren radius stays in band" % int(s), "%.2f" % sr)
		ok(float(k["surface_h"]) >= SURFACE_BAND.x and float(k["surface_h"]) <= SURFACE_BAND.y
			and float(si["surface_h"]) >= SURFACE_BAND.x and float(si["surface_h"]) <= SURFACE_BAND.y,
			"seed %d surface_h stays in band for both kinds" % int(s),
			"%.2f / %.2f" % [float(k["surface_h"]), float(si["surface_h"])])
		ok(int(k["verts"]) <= KRAKEN_MAX_VERTS and int(si["verts"]) <= SIREN_MAX_VERTS,
			"seed %d keeps both vert budgets" % int(s),
			"%d / %d" % [int(k["verts"]), int(si["verts"])])
		ok(k["parts"].size() == k_parts and si["parts"].size() == s_parts,
			"seed %d keeps the part counts" % int(s),
			"%d / %d" % [k["parts"].size(), si["parts"].size()])
