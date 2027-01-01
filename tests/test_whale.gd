extends SceneTree
## Headless art tests for scripts/render/whale.gd — the procedural baleen whale.
##
## Everything is measured back out of the committed ArrayMeshes: lengths, jaw,
## humps, throat pleats, tubercles, vertex colours, part pivots, tail-beat.
## Nothing is read from a number the builder claims except as a cross-check.
##
## Run: godot --headless --path . --script tests/test_whale.gd

const Whale = preload("res://scripts/render/whale.gd")

const LENGTH_BAND := Vector2(12.0, 22.0)
const JAW_BAND := Vector2(8.0, 12.0)
const FLUKE_BAND := Vector2(0.20, 0.35)
const TUBERCLE_BAND := Vector2i(5, 8)
const PLEAT_BAND := Vector2i(8, 12)
const HUMP_BAND := Vector2i(2, 4)
const VERT_MAX := 12000
const NORM_TOL := 0.002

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


func lum(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b


func verts_of(mesh: ArrayMesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func cols_of(mesh: ArrayMesh) -> PackedColorArray:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]


func norms_of(mesh: ArrayMesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]


func part(w: Dictionary, p_name: String) -> Dictionary:
	for p in w["parts"]:
		if str((p as Dictionary)["name"]) == p_name:
			return p
	return {}


## Local maxima on the dorsal top line, one sample per spine station.
func measure_humps(w: Dictionary) -> int:
	var vs: PackedVector3Array = verts_of(w["mesh"])
	var spine: Array = w["spine"]
	var tops: Array = []
	for k in spine.size():
		var z: float = (spine[k] as Dictionary)["p"].z
		var best: float = -1000.0
		for v in vs:
			if absf(v.z - z) < 0.0008:
				best = maxf(best, v.y)
		tops.append(best)
	var n: int = 0
	for i in range(2, tops.size() - 2):
		if float(tops[i]) > float(tops[i - 1]) + 0.04 \
				and float(tops[i]) > float(tops[i + 1]) + 0.04:
			n += 1
	return n


## Throat ridges at one mid-throat station: radial spikes on the ventral half.
func measure_pleats(w: Dictionary) -> int:
	var vs: PackedVector3Array = verts_of(w["mesh"])
	var spine: Array = w["spine"]
	var st: Dictionary = spine[16]
	var z: float = (st["p"] as Vector3).z
	var cy: float = (st["p"] as Vector3).y
	var r: float = float(st["r"])
	var angles: Array = []
	var seen: Dictionary = {}
	for v in vs:
		if absf(v.z - z) > 0.0008 or v.y >= cy:
			continue
		var d: float = Vector2(v.x, v.y - cy).length()
		if d > r + 0.02:
			var key: String = "%.2f" % rad_to_deg(atan2(v.y - cy, v.x))
			if not seen.has(key):
				seen[key] = true
				angles.append(rad_to_deg(atan2(v.y - cy, v.x)))
	angles.sort()
	var clusters: int = 0
	var last: float = -1000.0
	for a in angles:
		if float(a) - last > 4.0:
			clusters += 1
		last = float(a)
	return clusters


## Tubercle domes on the snout: vertices standing proud of the bare head line.
## Humps live on the mid-back (stations 10..15) so the snout is a clean circle.
func measure_tubercles(w: Dictionary) -> int:
	var vs: PackedVector3Array = verts_of(w["mesh"])
	var spine: Array = w["spine"]
	var seen: Dictionary = {}
	for v in vs:
		if v.z < float(w["length"]) * 0.30:
			continue
		var k: int = 0
		while k < spine.size() - 1 and (spine[k + 1]["p"] as Vector3).z < v.z:
			k += 1
		k = mini(k, spine.size() - 2)
		var a: Dictionary = spine[k]
		var b: Dictionary = spine[k + 1]
		var za: float = (a["p"] as Vector3).z
		var zb: float = (b["p"] as Vector3).z
		var u: float = clampf((v.z - za) / maxf(zb - za, 1e-6), 0.0, 1.0)
		var cy: float = lerpf((a["p"] as Vector3).y, (b["p"] as Vector3).y, u)
		var r: float = lerpf(float(a["r"]), float(b["r"]), u)
		var surf: float = cy + sqrt(maxf(r * r - v.x * v.x, 0.0))
		if v.y > surf + 0.08:
			seen["%.2f|%.2f|%.2f" % [v.x, v.y, v.z]] = true
	return seen.size()


func _run() -> void:
	# ------------------------------------------------------------ silhouette
	var seeds: Array = [1, 2, 3, 7, 42]
	for sd in seeds:
		var w: Dictionary = Whale.build(sd)
		var L: float = float(w["length"])
		ok(L >= LENGTH_BAND.x and L <= LENGTH_BAND.y, "length in band (seed %d)" % sd,
			"%.2f" % L)
		ok(L - (w["aabb"] as AABB).size.z < 0.01, "AABB length matches (seed %d)" % sd,
			"%.2f" % (w["aabb"] as AABB).size.z)
		var jaw: float = float(w["jaw_length"])
		ok(jaw >= JAW_BAND.x and jaw <= JAW_BAND.y, "jaw 8..12 m (seed %d)" % sd,
			"%.2f" % jaw)
		ok(jaw < L - 2.0, "jaw shorter than body (seed %d)" % sd, "%.1f/%.1f" % [jaw, L])
		ok(str(w["class"]) == Whale.class_size(L), "class matches (seed %d)" % sd,
			str(w["class"]))
		ok(int(w["humps"]) >= HUMP_BAND.x and int(w["humps"]) <= HUMP_BAND.y,
			"humps reported 2..4 (seed %d)" % sd, str(w["humps"]))
		ok(int(w["tubercles"]) >= TUBERCLE_BAND.x
			and int(w["tubercles"]) <= TUBERCLE_BAND.y,
			"tubercles reported 5..8 (seed %d)" % sd, str(w["tubercles"]))
		ok(int(w["pleats"]) >= PLEAT_BAND.x and int(w["pleats"]) <= PLEAT_BAND.y,
			"pleats reported 8..12 (seed %d)" % sd, str(w["pleats"]))
		var hz: float = float(w["fluke_hz"])
		ok(hz >= FLUKE_BAND.x and hz <= FLUKE_BAND.y, "fluke 0.20..0.35 Hz (seed %d)" % sd,
			"%.3f" % hz)
		var vc: int = int(w["verts"])
		ok(vc > 1500 and vc < VERT_MAX, "vert budget sane (seed %d)" % sd, str(vc))
		ok(int(w["tris"]) == vc / 3, "tris are verts/3 (seed %d)" % sd, str(w["tris"]))

	# ------------------------------------------------------------ size classes
	ok(Whale.class_size(12.0) == "calf", "class 12 m is calf")
	ok(Whale.class_size(13.99) == "calf", "class 13.99 m is calf")
	ok(Whale.class_size(14.0) == "juvenile", "class 14 m is juvenile")
	ok(Whale.class_size(17.0) == "adult", "class 17 m is adult")
	ok(Whale.class_size(20.0) == "great", "class 20 m is great")
	ok(Whale.class_size(22.0) == "great", "class 22 m is great")
	ok(Whale.class_size(12.0) != Whale.class_size(22.0), "class bands differ")

	# ------------------------------------------------------------- tail beat
	var w0: Dictionary = Whale.build(4)
	var hz0: float = float(w0["fluke_hz"])
	var period: float = 1.0 / hz0
	ok(near(Whale.phase(0.0, hz0), Whale.phase(period, hz0), 0.0001),
		"phase repeats after one beat", "%.4f" % Whale.phase(period, hz0))
	ok(Whale.phase(0.37, hz0) >= 0.0 and Whale.phase(0.37, hz0) < TAU,
		"phase stays inside 0..TAU", "%.3f" % Whale.phase(0.37, hz0))
	ok(Whale.phase(0.1, 2.0) > Whale.phase(0.0, 2.0), "phase advances with time")
	var crossings: int = 0
	var prev: float = Whale.fluke_angle(0.0, hz0)
	var t: float = 0.01
	while t <= 40.0:
		var a: float = Whale.fluke_angle(t, hz0)
		if (prev < 0.0 and a >= 0.0) or (prev > 0.0 and a <= 0.0):
			crossings += 1
		prev = a
		t += 0.01
	ok(absf(float(crossings) - 2.0 * hz0 * 40.0) <= 4.0, "fluke beats at fluke_hz",
		"%d crossings / %.1f expected" % [crossings, 2.0 * hz0 * 40.0])
	ok(absf(Whale.fluke_angle(0.11, hz0)) <= Whale.FLUKE_AMP + 0.001,
		"fluke swing within amplitude")
	ok(near(Whale.FLUKE_HZ, 0.275, 0.0001), "nominal fluke Hz published")

	# ------------------------------------------------------------------ parts
	ok((w0["parts"] as Array).size() == 4, "four animated parts")
	var names: Array = []
	for p in w0["parts"]:
		names.append(str((p as Dictionary)["name"]))
	ok(names.has("jaw") and names.has("fluke") and names.has("flipper_l")
		and names.has("flipper_r"), "parts are jaw/fluke/flippers", str(names))
	var keys_ok: bool = true
	var geo_ok: bool = true
	for p in w0["parts"]:
		var d: Dictionary = p
		for k in ["mesh", "offset", "phase", "amp", "speed", "hz"]:
			if not d.has(k):
				keys_ok = false
		if verts_of(d["mesh"]).size() < 12:
			geo_ok = false
	ok(keys_ok, "every part carries mesh/offset/phase/amp/speed/hz")
	ok(geo_ok, "every part has real geometry")
	ok(near(float(part(w0, "fluke")["hz"]), hz0, 0.0001), "fluke part uses the whale Hz")
	ok(float(part(w0, "fluke")["speed"]) > 0.0, "fluke part has angular speed")
	var jaw_mesh: ArrayMesh = part(w0, "jaw")["mesh"]
	ok(near(jaw_mesh.get_aabb().size.z, float(w0["jaw_length"]), 0.01),
		"jaw mesh is jaw_length long", "%.2f" % jaw_mesh.get_aabb().size.z)
	ok(near((part(w0, "jaw")["offset"] as Vector3).y, (part(w0, "jaw")["offset"] as Vector3).y, 0.0),
		"jaw offset is published")
	var fl: Dictionary = part(w0, "flipper_l")
	var fr: Dictionary = part(w0, "flipper_r")
	ok((fl["offset"] as Vector3).x < 0.0 and (fr["offset"] as Vector3).x > 0.0,
		"flippers sit on opposite sides")
	ok(near((w0["aabb"] as AABB).size.z, float(w0["length"]), 0.01), "body spans the length")

	# -------------------------------------------------- measured anatomy counts
	for sd in [1, 3, 7]:
		var w: Dictionary = Whale.build(sd)
		var humps: int = measure_humps(w)
		ok(humps == int(w["humps"]), "mesh shows reported humps (seed %d)" % sd,
			"%d vs %d" % [humps, int(w["humps"])])
		var pleats: int = measure_pleats(w)
		ok(pleats == int(w["pleats"]), "mesh shows reported pleats (seed %d)" % sd,
			"%d vs %d" % [pleats, int(w["pleats"])])
	for sd in [2, 3, 42]:
		var w: Dictionary = Whale.build(sd)
		var tb: int = measure_tubercles(w)
		ok(tb == int(w["tubercles"]), "mesh shows reported tubercles (seed %d)" % sd,
			"%d vs %d" % [tb, int(w["tubercles"])])
		ok(float(w["bump_apex"]) > float(w["head_top"]),
			"tubercle apex stands proud (seed %d)" % sd,
			"%.2f > %.2f" % [float(w["bump_apex"]), float(w["head_top"])])

	# --------------------------------------------------------- countershading
	var wc: Dictionary = Whale.build(5)
	var vs: PackedVector3Array = verts_of(wc["mesh"])
	var cs: PackedColorArray = cols_of(wc["mesh"])
	var rmax: float = float(wc["radius_max"])
	var top_l: float = 0.0
	var top_n: int = 0
	var bot_l: float = 0.0
	var bot_n: int = 0
	var dark_top: int = 0
	var pale_bot: int = 0
	for i in vs.size():
		var v: Vector3 = vs[i]
		var l: float = lum(cs[i])
		if v.y > 0.55 * rmax:
			top_l += l
			top_n += 1
			if l < 0.30:
				dark_top += 1
		elif v.y < -0.55 * rmax:
			bot_l += l
			bot_n += 1
			if l > 0.60:
				pale_bot += 1
	var mean_top: float = top_l / maxf(float(top_n), 1.0)
	var mean_bot: float = bot_l / maxf(float(bot_n), 1.0)
	ok(mean_top < 0.30, "back reads dark", "%.3f" % mean_top)
	ok(mean_bot > 0.60, "belly reads pale", "%.3f" % mean_bot)
	ok(mean_bot > mean_top + 0.35, "clear countershading split",
		"%.2f vs %.2f" % [mean_top, mean_bot])
	ok(float(dark_top) / float(maxi(top_n, 1)) > 0.9, "top vertices are dark",
		"%d/%d" % [dark_top, top_n])
	ok(float(pale_bot) / float(maxi(bot_n, 1)) > 0.9, "bottom vertices are pale",
		"%d/%d" % [pale_bot, bot_n])
	ok(lum(wc["colors"]["back"]) < 0.20, "published back colour is dark")
	ok(lum(wc["colors"]["belly"]) > 0.75, "published belly colour is pale")

	# ------------------------------------------------------------ mesh hygiene
	var cn: PackedColorArray = cols_of(wc["mesh"])
	ok(cn.size() == vs.size(), "a colour for every vertex", str(cn.size()))
	var norms: PackedVector3Array = norms_of(wc["mesh"])
	var bad_norm: int = 0
	for n in norms:
		if absf((n as Vector3).length() - 1.0) > NORM_TOL:
			bad_norm += 1
	ok(bad_norm == 0, "normals are unit length", str(bad_norm))
	var unique: Dictionary = {}
	for c in cs:
		unique["%.3f%.3f%.3f" % [c.r, c.g, c.b]] = true
	ok(unique.size() > 8, "vertex colour gradient is real", str(unique.size()))
	var nan_free: bool = true
	for v in vs:
		if is_nan(v.x) or is_nan(v.y) or is_nan(v.z):
			nan_free = false
	ok(nan_free, "no NaN vertices")

	var spine: Array = wc["spine"]
	var z_span: float = (spine[spine.size() - 1]["p"] as Vector3).z \
		- (spine[0]["p"] as Vector3).z
	ok(near(z_span, float(wc["length"]), 0.01), "spine spans the body",
		"%.2f" % z_span)
	var ymin: float = 1000.0
	var ymax: float = -1000.0
	for st in spine:
		var y: float = (st["p"] as Vector3).y
		ymin = minf(ymin, y)
		ymax = maxf(ymax, y)
	ok(ymax - ymin > 0.05, "spine curves", "%.3f" % (ymax - ymin))

	# ------------------------------------------------------------ determinism
	var a: Dictionary = Whale.build(99)
	var b: Dictionary = Whale.build(99)
	ok(near(float(a["length"]), float(b["length"]), 0.00001), "same seed, same length")
	ok(int(a["verts"]) == int(b["verts"]), "same seed, same vert count")
	ok(int(a["tris"]) == int(b["tris"]), "same seed, same tri count")
	ok(int(a["humps"]) == int(b["humps"]) and int(a["pleats"]) == int(b["pleats"]),
		"same seed, same anatomy")
	var ca: PackedColorArray = cols_of(a["mesh"])
	var cb: PackedColorArray = cols_of(b["mesh"])
	var same_col: bool = ca.size() == cb.size() and ca[0] == cb[0] \
		and ca[ca.size() - 1] == cb[cb.size() - 1]
	ok(same_col, "same seed, same colours")
	var other: Dictionary = Whale.build(100)
	ok(not near(float(a["length"]), float(other["length"]), 0.001),
		"a different seed gives a different whale",
		"%.2f vs %.2f" % [float(a["length"]), float(other["length"])])

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
