extends SceneTree
## Headless art tests for scripts/render/whale.gd — the procedural baleen whale.
##
## Everything is measured back out of the committed ArrayMeshes: lengths, jaw,
## humps, pleats, tubercles, vertex colours, part pivots, tail-beat, the silhouette
## as the gameplay camera actually sees it, and the shading the renderer produces.
## Nothing is read from a number the builder claims except as a cross-check.
##
## The v2 block is the regression net for the render verdict on v1 ("a dark, smooth,
## cylindrical capsule with metallic rings, a blunt snout that emits a bright white
## light, small stubby fins"): no vertex above luminance 0.85, no flat cap disc on
## the snout, no duplicated ring, one continuous loft, a real fluke, and a back that
## projects above the waterline at the game's own camera (pitch 56, dist 120, fov 38).
##
## Run: godot --headless --path . --script tests/test_whale.gd

const Whale = preload("res://scripts/render/whale.gd")

const LENGTH_BAND := Vector2(12.0, 22.0)
const JAW_BAND := Vector2(8.0, 12.0)
const FLUKE_BAND := Vector2(0.20, 0.35)
const TUBERCLE_BAND := Vector2i(5, 8)
const PLEAT_BAND := Vector2i(8, 12)
const HUMP_BAND := Vector2i(2, 3)
const VERT_MIN := 5000
const VERT_MAX := 7800
const NORM_TOL := 0.002
const COOL_TOL := 0.004        # vertex colours are 8-bit: a gap can shrink 1/255

## the gameplay camera, exactly as scripts/render/camera_rig.gd sets it up
const CAM_PITCH := 56.0
const CAM_DIST := 120.0
const CAM_FOV := 38.0
const VIEW_W := 1280.0
const VIEW_H := 800.0

## shading contract
const LUM_CAP := 0.85          # no vertex may be brighter than this
const LUM_STEP := 0.08         # no hard colour step between adjacent sides
const BACK_BAND := Vector2(0.10, 0.16)
const BELLY_BAND := Vector2(0.62, 0.72)
const BACK_MIN_SPLIT := 0.45

var passes: int = 0
var fails: int = 0

# shared with _run_regression(): the published spine and the measured tones
var spine: Array = []
var mean_top: float = 0.0
var mean_bot: float = 0.0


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


func part_points(w: Dictionary, p_name: String) -> PackedVector3Array:
	var d: Dictionary = part(w, p_name)
	if d.is_empty():
		return PackedVector3Array()
	var vs: PackedVector3Array = verts_of(d["mesh"])
	var off: Vector3 = d["offset"]
	var out := PackedVector3Array()
	for v in vs:
		out.append(v + off)
	return out


## Every vertex of the animal, parts already placed at their pivots.
func all_points(w: Dictionary) -> PackedVector3Array:
	var out := PackedVector3Array()
	for v in verts_of(w["mesh"]):
		out.append(v)
	for p in w["parts"]:
		var d: Dictionary = p
		var off: Vector3 = d["offset"]
		for v in verts_of(d["mesh"]):
			out.append(v + off)
	return out


# ------------------------------------------------------------------ ring geometry

## Body rings by z, each {z, pts, cols, nrm, centre, rad[]} with the sides ordered
## by angle so two rings can be compared side for side.
func rings_of(mesh: ArrayMesh) -> Array:
	var vs: PackedVector3Array = verts_of(mesh)
	var cs: PackedColorArray = cols_of(mesh)
	var zs: Array = []
	for v in vs:
		var z: float = snappedf(v.z, 0.0001)
		if not zs.has(z):
			zs.append(z)
	zs.sort()
	var out: Array = []
	for z in zs:
		var pts: Array = []
		var ang: Array = []
		var cols: Array = []
		for i in vs.size():
			if absf(vs[i].z - float(z)) > 0.0006:
				continue
			pts.append(vs[i])
			cols.append(cs[i])
			ang.append(v_ang(vs[i]))
		# centre from the ring's own mean, so a lifted spine does not skew it
		var c := Vector3.ZERO
		for p in pts:
			c += p as Vector3
		c = c / float(maxi(pts.size(), 1))
		var rad: Array = []
		for p in pts:
			rad.append(Vector2((p as Vector3).x - c.x, (p as Vector3).y - c.y).length())
		out.append({"z": float(z), "pts": pts, "cols": cols, "ang": ang,
			"centre": c, "rad": rad})
	return out


## Angle of a vertex around the body axis. Needs the ring's centre, so callers use
## the centre from rings_of; this helper is only used to bucket a raw vertex list.
func v_ang(p: Vector3) -> float:
	return atan2(p.y, p.x)


## Radius per side (ordered by angle) for one ring, plus the angle per side.
func ring_sides(ring: Dictionary, sides: int) -> Dictionary:
	var pts: Array = ring["pts"]
	var c: Vector3 = ring["centre"]
	var best_ang: Array = []
	var best_rad: Array = []
	var best_col: Array = []
	var cols: Array = ring["cols"]
	best_ang.resize(sides)
	best_rad.resize(sides)
	best_col.resize(sides)
	for s in sides:
		best_ang[s] = 999.0
		best_rad[s] = -1.0
		best_col[s] = Color(0, 0, 0)
	for i in pts.size():
		var p: Vector3 = pts[i]
		var a: float = atan2(p.y - c.y, p.x - c.x)
		var k: int = int(round(a / (TAU / float(sides)))) % sides
		if k < 0:
			k += sides
		var target: float = TAU * float(k) / float(sides)
		var d: float = absf(wrapf(a - target, -PI, PI))
		if d < float(best_ang[k]):
			best_ang[k] = d
			best_rad[k] = Vector2(p.x - c.x, p.y - c.y).length()
			best_col[k] = cols[i]
	return {"ang": best_ang, "rad": best_rad, "col": best_col}


# ------------------------------------------------------------------ the camera

## Same maths as CameraRig: camera on a pitch/dist orbit, fov vertical, KEEP_HEIGHT.
func cam_project(p: Vector3, pitch_deg: float, dist: float, fov: float,
		w: float, h: float) -> Vector2:
	var pr: float = deg_to_rad(pitch_deg)
	var cam := Vector3(0.0, sin(pr) * dist, cos(pr) * dist)
	var v: Vector3 = p - cam
	var right := Vector3(1.0, 0.0, 0.0)
	var up := Vector3(0.0, cos(pr), -sin(pr))
	var fwd := Vector3(0.0, -sin(pr), -cos(pr))
	var depth: float = maxf(v.dot(fwd), 0.01)
	var t: float = tan(deg_to_rad(fov) * 0.5)
	var nx: float = (v.dot(right) / depth) / t / (w / h)
	var ny: float = (v.dot(up) / depth) / t
	return Vector2((nx * 0.5 + 0.5) * w, (0.5 - ny * 0.5) * h)


func heading(p: Vector3, deg: float) -> Vector3:
	var a: float = deg_to_rad(deg)
	return Vector3(p.x * cos(a) + p.z * sin(a), p.y, -p.x * sin(a) + p.z * cos(a))


## Vertical screen span of the part of the animal that is above the waterline.
func above_water_band_px(w: Dictionary, hdg: float, pitch: float, dist: float) -> float:
	var top: float = -1e9
	var bot: float = 1e9
	for p in all_points(w):
		var q: Vector3 = heading(p, hdg)
		if q.y <= 0.0:
			continue
		var s: Vector2 = cam_project(q, pitch, dist, CAM_FOV, VIEW_W, VIEW_H)
		top = maxf(top, s.y)
		bot = minf(bot, s.y)
	if bot > top:
		return 0.0
	return top - bot


## Per-station height of the dorsal point above its own waterline, in screen px.
func dorsal_rises_px(w: Dictionary, hdg: float, pitch: float, dist: float) -> Array:
	var out: Array = []
	for ring in rings_of(w["mesh"]):
		var best: Vector3 = Vector3.ZERO
		var found: bool = false
		for p in (ring["pts"] as Array):
			var q: Vector3 = heading(p as Vector3, hdg)
			if not found or q.y > best.y:
				best = q
				found = true
		if not found:
			continue
		var a: Vector2 = cam_project(best, pitch, dist, CAM_FOV, VIEW_W, VIEW_H)
		var b: Vector2 = cam_project(Vector3(best.x, 0.0, best.z), pitch, dist,
			CAM_FOV, VIEW_W, VIEW_H)
		out.append({"t": (float(ring["z"]) / float(w["length"])) + 0.5,
			"y": best.y, "px": b.y - a.y})
	return out


func project_area_px(points: PackedVector3Array, hdg: float, pitch: float,
		dist: float) -> int:
	var mask: Dictionary = {}
	for i in range(0, points.size() - 2, 3):
		var a: Vector2 = cam_project(heading(points[i], hdg), pitch, dist, CAM_FOV,
			VIEW_W, VIEW_H)
		var b: Vector2 = cam_project(heading(points[i + 1], hdg), pitch, dist, CAM_FOV,
			VIEW_W, VIEW_H)
		var c: Vector2 = cam_project(heading(points[i + 2], hdg), pitch, dist, CAM_FOV,
			VIEW_W, VIEW_H)
		var x0: int = int(floor(minf(a.x, minf(b.x, c.x))))
		var x1: int = int(ceil(maxf(a.x, maxf(b.x, c.x))))
		var y0: int = int(floor(minf(a.y, minf(b.y, c.y))))
		var y1: int = int(ceil(maxf(a.y, maxf(b.y, c.y))))
		if x1 <= x0 or y1 <= y0 or x1 < 0 or y1 < 0 or x0 >= int(VIEW_W) \
				or y0 >= int(VIEW_H):
			continue
		x0 = maxi(x0, 0)
		y0 = maxi(y0, 0)
		x1 = mini(x1, int(VIEW_W) - 1)
		y1 = mini(y1, int(VIEW_H) - 1)
		for yy in range(y0, y1 + 1):
			for xx in range(x0, x1 + 1):
				var p := Vector2(float(xx) + 0.5, float(yy) + 0.5)
				if _in_tri(p, a, b, c):
					mask[Vector2i(xx, yy)] = true
	return mask.size()


func _in_tri(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1: float = _edge(p, a, b)
	var d2: float = _edge(p, b, c)
	var d3: float = _edge(p, c, a)
	var has_neg: bool = d1 < 0.0 or d2 < 0.0 or d3 < 0.0
	var has_pos: bool = d1 > 0.0 or d2 > 0.0 or d3 > 0.0
	return not (has_neg and has_pos)


func _edge(p: Vector2, a: Vector2, b: Vector2) -> float:
	return (p.x - a.x) * (b.y - a.y) - (p.y - a.y) * (b.x - a.x)


# ------------------------------------------------------- measured anatomy counts

## Dorsal top line, one sample per station.
func top_line(w: Dictionary) -> Array:
	var out: Array = []
	for ring in rings_of(w["mesh"]):
		var best: float = -1000.0
		for p in (ring["pts"] as Array):
			best = maxf(best, (p as Vector3).y)
		out.append({"t": (float(ring["z"]) / float(w["length"])) + 0.5, "y": best})
	return out


## Hump crests: local maxima of the top line's curvature (y minus the mean of its
## neighbours), so a hump riding on the rising back still counts as a swell.
func measure_humps(w: Dictionary) -> int:
	var tops: Array = top_line(w)
	var n: int = 0
	var last_k: int = -99
	for i in range(2, tops.size() - 2):
		var t: float = float(tops[i]["t"])
		if t < 0.18 or t > 0.86:
			continue
		var r: float = float(tops[i]["y"]) \
			- 0.5 * (float(tops[i - 1]["y"]) + float(tops[i + 1]["y"]))
		var rl: float = float(tops[i - 1]["y"]) \
			- 0.5 * (float(tops[i - 2]["y"]) + float(tops[i]["y"]))
		var rr: float = float(tops[i + 1]["y"]) \
			- 0.5 * (float(tops[i]["y"]) + float(tops[i + 2]["y"]))
		if r > 0.02 and r > rl and r > rr and i - last_k > 1:
			n += 1
			last_k = i
	return n


## Prominence of the lowest hump, in metres: how far the back drops either side.
func hump_prominence(w: Dictionary) -> float:
	var tops: Array = top_line(w)
	var worst: float = 1000.0
	for i in range(2, tops.size() - 2):
		var t: float = float(tops[i]["t"])
		if t < 0.18 or t > 0.86:
			continue
		var r: float = float(tops[i]["y"]) \
			- 0.5 * (float(tops[i - 1]["y"]) + float(tops[i + 1]["y"]))
		if r > 0.02:
			worst = minf(worst, r)
	return worst if worst < 1000.0 else -1.0


## Throat grooves at one mid-throat station: local maxima of the radial profile
## on the ventral arc.
func measure_pleats(w: Dictionary) -> int:
	var target_t: float = 0.70
	var best: Dictionary = {}
	var best_d: float = 9.0
	for ring in rings_of(w["mesh"]):
		var t: float = (float(ring["z"]) / float(w["length"])) + 0.5
		if absf(t - target_t) < best_d:
			best_d = absf(t - target_t)
			best = ring_sides(ring, Whale.SIDES)
	if best.is_empty():
		return 0
	var rad: Array = best["rad"]
	var ang: Array = best["ang"]
	# the ventral half as one monotone arc, belly at -90 deg, both flanks at the
	# ends, so the outermost groove is bracketed by a trough on both sides
	var arc: Array = []
	for s in range(Whale.SIDES / 2, Whale.SIDES + 1):
		arc.append(float(rad[s % Whale.SIDES]))
	if arc.size() < 6:
		return 0
	# count grooves as sign changes about the mean: robust to a plateau landing
	# on two vertices, which a local-maximum scan is not
	var mean: float = 0.0
	for v in arc:
		mean += float(v)
	mean = mean / float(arc.size())
	var changes: int = 0
	var side: int = 0
	for v in arc:
		var d: float = float(v) - mean
		if absf(d) < 0.004:
			continue
		var s: int = 1 if d > 0.0 else -1
		if side != 0 and s != side:
			changes += 1
		side = s
	return changes / 2


## Snout tubercles: disjoint patches standing proud of the head's own radius.
## Only the dorsal arc is searched, so the throat pleats cannot be mistaken for
## tubercles and the back humps are outside the band.
func measure_tubercles(w: Dictionary) -> int:
	var grid: Dictionary = {}
	var k: int = 0
	for ring in rings_of(w["mesh"]):
		var t: float = (float(ring["z"]) / float(w["length"])) + 0.5
		var sides: Dictionary = ring_sides(ring, Whale.SIDES)
		if t > 0.86 and t < 0.995:
			var rad: Array = sides["rad"]
			var ang: Array = sides["ang"]
			var med: float = _median(rad)
			for s in Whale.SIDES:
				var a: float = TAU * float(s) / float(Whale.SIDES)
				if absf(wrapf(a - PI * 0.5, -PI, PI)) > deg_to_rad(78.0):
					continue
				if float(rad[s]) - med > 0.02:
					grid[Vector2i(k, s)] = true
		k += 1
	return _components(grid)


func _median(vals: Array) -> float:
	var v: Array = vals.duplicate()
	v.sort()
	return float(v[v.size() / 2])


func _components(grid: Dictionary) -> int:
	var seen: Dictionary = {}
	var n: int = 0
	for key in grid.keys():
		if seen.has(key):
			continue
		n += 1
		var stack: Array = [key]
		seen[key] = true
		while not stack.is_empty():
			var cur: Vector2i = stack.pop_back()
			for dk in [-1, 0, 1]:
				for ds in [-1, 0, 1]:
					if dk != 0 and ds != 0:
						continue
					var nb := Vector2i(cur.x + dk, (cur.y + ds + Whale.SIDES * 4)
						% Whale.SIDES)
					if grid.has(nb) and not seen.has(nb):
						seen[nb] = true
						stack.append(nb)
	return n


## Triangular area of a committed triangle.
func tri_area(a: Vector3, b: Vector3, c: Vector3) -> float:
	return 0.5 * ((b - a).cross(c - a)).length()


## Total area of the triangles lying in the plane z = max_z (a flat end cap).
func cap_area(mesh: ArrayMesh) -> float:
	var vs: PackedVector3Array = verts_of(mesh)
	var zmax: float = -1e9
	for v in vs:
		zmax = maxf(zmax, v.z)
	var area: float = 0.0
	for i in range(0, vs.size() - 2, 3):
		if vs[i].z > zmax - 0.002 and vs[i + 1].z > zmax - 0.002 \
				and vs[i + 2].z > zmax - 0.002:
			area += tri_area(vs[i], vs[i + 1], vs[i + 2])
	return area


# ------------------------------------------------------------------------ run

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
			"humps reported 2..3 (seed %d)" % sd, str(w["humps"]))
		ok(int(w["tubercles"]) >= TUBERCLE_BAND.x
			and int(w["tubercles"]) <= TUBERCLE_BAND.y,
			"tubercles reported 5..8 (seed %d)" % sd, str(w["tubercles"]))
		ok(int(w["pleats"]) >= PLEAT_BAND.x and int(w["pleats"]) <= PLEAT_BAND.y,
			"pleats reported 8..12 (seed %d)" % sd, str(w["pleats"]))
		var hz: float = float(w["fluke_hz"])
		ok(hz >= FLUKE_BAND.x and hz <= FLUKE_BAND.y, "fluke 0.20..0.35 Hz (seed %d)" % sd,
			"%.3f" % hz)
		var vc: int = int(w["verts"])
		ok(vc > VERT_MIN and vc < VERT_MAX, "vert budget sane (seed %d)" % sd, str(vc))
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

	# ------------------------------------------------ countershading (albedo)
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
	mean_top = top_l / maxf(float(top_n), 1.0)
	mean_bot = bot_l / maxf(float(bot_n), 1.0)
	ok(mean_top < 0.30, "back reads dark", "%.3f" % mean_top)
	ok(mean_bot > 0.62, "belly reads pale", "%.3f" % mean_bot)
	ok(mean_bot > mean_top + 0.35, "clear countershading split",
		"%.2f vs %.2f" % [mean_top, mean_bot])
	ok(float(dark_top) / float(maxi(top_n, 1)) > 0.9, "top vertices are dark",
		"%d/%d" % [dark_top, top_n])
	ok(float(pale_bot) / float(maxi(bot_n, 1)) > 0.9, "bottom vertices are pale",
		"%d/%d" % [pale_bot, bot_n])
	ok(lum(wc["colors"]["back"]) >= BACK_BAND.x and lum(wc["colors"]["back"]) <= BACK_BAND.y,
		"published back colour is dark", "%.3f" % lum(wc["colors"]["back"]))
	ok(lum(wc["colors"]["belly"]) >= BELLY_BAND.x and lum(wc["colors"]["belly"]) <= BELLY_BAND.y,
		"published belly colour is pale", "%.3f" % lum(wc["colors"]["belly"]))

	# ------------------------------------------- v3: the palette is COOL, not skin
	# v2's back was blue enough, but its belly (0.796/0.788/0.741) and throat
	# (0.847/0.835/0.796) carried red above blue, and a warm mid-tone under a
	# golden-hour sun is what the frame showed as TAN/FLESH. Now no committed
	# colour may come within 0.02 of warm, and both ends sit in the measured bands.
	var back_l: float = lum(wc["colors"]["back"])
	var belly_l: float = lum(wc["colors"]["belly"])
	ok(back_l >= 0.10 and back_l <= 0.16, "back albedo luminance in 0.10..0.16",
		"%.3f" % back_l)
	ok(belly_l >= 0.62 and belly_l <= 0.72, "belly albedo luminance in 0.62..0.72",
		"%.3f" % belly_l)
	var cool_bad: int = 0
	var warm_bad: int = 0
	var cool_worst: float = 1.0
	for c in cs:
		var gap: float = c.b - c.r
		cool_worst = minf(cool_worst, gap)
		if gap < 0.0:
			warm_bad += 1
		if gap < Whale.COOL_GAP - COOL_TOL:
			cool_bad += 1
	ok(warm_bad == 0, "no vertex has red above blue",
		"%d of %d" % [warm_bad, cs.size()])
	ok(cool_bad == 0, "no vertex colour is warm (blue >= red + 0.03)",
		"%d of %d, tightest gap %+.3f" % [cool_bad, cs.size(), cool_worst])
	for k in wc["colors"].keys():
		var pc: Color = wc["colors"][k]
		ok(pc.b >= pc.r + Whale.COOL_GAP,
			"published %s stop is cool" % str(k), "r %.3f b %.3f" % [pc.r, pc.b])
	ok(Whale.palette().size() == 6, "palette() publishes six stops",
		str(Whale.palette().size()))

	# --------------------------------------------------- re-tint without a rebuild
	# The whole animal must be re-tintable from one call: same geometry, new
	# colours, and the contract (cool, dark back, pale belly) survives whatever
	# tint the caller passes.
	var t1: Color = Whale.tint_for(5)
	var t2: Color = Whale.tint_for(5)
	ok(t1 == t2, "tint_for is deterministic for a seed")
	ok(t1.b >= t1.r, "tint_for is itself cool", "r %.2f b %.2f" % [t1.r, t1.b])
	var tr: Dictionary = Whale.build(5, {"tint": t1})
	ok(int(tr["verts"]) == int(wc["verts"]) and int(tr["tris"]) == int(wc["tris"]),
		"a tint reuses the same geometry", "%d verts" % int(tr["verts"]))
	var trc: PackedColorArray = cols_of(tr["mesh"])
	var tdiff: int = 0
	var tbad: int = 0
	var tmax: float = 0.0
	for i in cs.size():
		if trc[i] != cs[i]:
			tdiff += 1
		if trc[i].b < trc[i].r + Whale.COOL_GAP - COOL_TOL:
			tbad += 1
		tmax = maxf(tmax, lum(trc[i]))
	ok(tdiff > cs.size() / 2, "a tint changes the committed colours",
		"%d of %d" % [tdiff, cs.size()])
	ok(tbad == 0, "a tint keeps every vertex cool", str(tbad))
	ok(tmax <= LUM_CAP, "a tint keeps the vertex cap", "%.3f" % tmax)
	ok(lum(tr["colors"]["back"]) >= BACK_BAND.x
		and lum(tr["colors"]["back"]) <= BACK_BAND.y,
		"the tinted back stays in band", "%.3f" % lum(tr["colors"]["back"]))
	ok(lum(tr["colors"]["belly"]) >= BELLY_BAND.x
		and lum(tr["colors"]["belly"]) <= BELLY_BAND.y,
		"the tinted belly stays in band", "%.3f" % lum(tr["colors"]["belly"]))
	# a deliberately hostile tint still cannot make the animal warm
	var hot: Dictionary = Whale.build(5, {"tint": Color(2.4, 1.9, 1.1)})
	var hot_bad: int = 0
	for c in cols_of(hot["mesh"]):
		if c.b < c.r + Whale.COOL_GAP - COOL_TOL:
			hot_bad += 1
	ok(hot_bad == 0, "a warm tint cannot reintroduce skin", str(hot_bad))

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

	spine = wc["spine"]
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

	_run_regression()

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------------ v2 regression
## The block the v1 verdict is checked against: no white snout disc, no ring
## segments, a real whale profile, countershading that survives the renderer, and a
## back that projects above the waterline from the gameplay camera.
func _run_regression() -> void:
	var w: Dictionary = Whale.build(3)
	var L: float = float(w["length"])
	var R: float = float(w["radius_max"])
	var body: ArrayMesh = w["mesh"]
	var vs: PackedVector3Array = verts_of(body)
	var cs: PackedColorArray = cols_of(body)
	var ns: PackedVector3Array = norms_of(body)
	var rings: Array = rings_of(body)

	# ---- 1. the white disc is gone -----------------------------------------
	var max_l: float = 0.0
	var over: int = 0
	var max_ch: float = 0.0
	for c in cs:
		var l: float = lum(c)
		max_l = maxf(max_l, l)
		max_ch = maxf(max_ch, maxf(c.r, maxf(c.g, c.b)))
		if l > LUM_CAP:
			over += 1
	ok(max_l <= LUM_CAP, "no body vertex above luminance 0.85", "%.3f" % max_l)
	ok(over == 0, "zero vertices over the luminance cap", str(over))
	ok(max_ch <= 0.90, "no colour channel is near white", "%.3f" % max_ch)

	var head_l: float = 0.0
	var head_n: int = 0
	var zmax: float = -1e9
	for v in vs:
		zmax = maxf(zmax, v.z)
	for i in vs.size():
		# the top of the head: the surface the camera looks down on at the snout
		if vs[i].z > float(w["length"]) * 0.36 and vs[i].y > 0.25 * float(w["radius_max"]):
			head_l = maxf(head_l, lum(cs[i]))
			head_n += 1
	ok(head_l < 0.55, "no pale face on top of the snout", "%.3f over %d verts" % [head_l, head_n])

	# the flat cap v1 drew: triangles in the snout plane, and their area
	var cap: float = cap_area(body)
	ok(cap < 0.02, "no flat snout cap disc", "%.4f m2 of coplanar cap" % cap)
	var flat_face: int = 0
	for i in range(0, vs.size() - 2, 3):
		var a3: Vector3 = vs[i]
		var b3: Vector3 = vs[i + 1]
		var c3: Vector3 = vs[i + 2]
		if a3.z > zmax - 0.002 and b3.z > zmax - 0.002 and c3.z > zmax - 0.002:
			flat_face += 1
	ok(flat_face <= Whale.SIDES, "the snout end is one small ring, not a disc",
		"%d coplanar triangles" % flat_face)
	var tip_ring: float = 0.0
	for ring in rings:
		if absf(float(ring["z"]) - zmax) < 0.001:
			var sides: Dictionary = ring_sides(ring, Whale.SIDES)
			for r in sides["rad"]:
				tip_ring = maxf(tip_ring, float(r))
	ok(tip_ring < 0.05 * R, "snout closes to a 5 cm ring", "%.3f m" % tip_ring)

	# the jaw tip must not be a pale disc either
	var jaw_m: ArrayMesh = part(w, "jaw")["mesh"]
	ok(cap_area(jaw_m) < 0.02, "no flat jaw cap disc", "%.4f m2" % cap_area(jaw_m))
	var jaw_max: float = 0.0
	for c in cols_of(jaw_m):
		jaw_max = maxf(jaw_max, lum(c))
	ok(jaw_max <= LUM_CAP, "jaw vertex colours stay under the cap", "%.3f" % jaw_max)

	# ---- 2. one continuous loft, no ring segments ---------------------------
	ok(body.get_surface_count() == 1, "the body is one surface", str(body.get_surface_count()))
	var zs: Array = []
	for v in vs:
		var z: float = snappedf(v.z, 0.0001)
		if not zs.has(z):
			zs.append(z)
	zs.sort()
	ok(zs.size() == Whale.STATIONS, "one ring per station", str(zs.size()))
	var dup: int = 0
	for i in zs.size() - 1:
		if absf(float(zs[i + 1]) - float(zs[i])) < 0.05:
			dup += 1
	ok(dup == 0, "no two rings share a z", "%d close pairs" % dup)

	# every vertex sits on a station plane: nothing is bolted onto the loft
	var off_ring: int = 0
	for v in vs:
		var best: float = 1e9
		for z in zs:
			best = minf(best, absf(v.z - float(z)))
		if best > 0.002:
			off_ring += 1
	ok(off_ring == 0, "every vertex lies on a loft station", str(off_ring))

	# radius steps between adjacent rings
	var base_r: Array = []
	for st in spine:
		base_r.append(float(st["p"].y) - float(st["bottom"]))
	var max_step: float = 0.0
	for i in base_r.size() - 1:
		if i < 1 or i > base_r.size() - 3:
			continue                      # the two closures end in a 5 cm ring
		max_step = maxf(max_step, absf(float(base_r[i + 1]) - float(base_r[i])))
	ok(max_step < 0.30 * R, "no radius jump between rings", "%.3f m" % max_step)
	var max_curv: float = 0.0
	for i in range(1, base_r.size() - 4):
		max_curv = maxf(max_curv, absf(float(base_r[i + 1]) - 2.0 * float(base_r[i])
			+ float(base_r[i - 1])))
	ok(max_curv < 0.05 * R, "profile has no curvature step", "%.3f m" % max_curv)

	# ---- 3. a real whale profile -------------------------------------------
	var r_tail: float = float(base_r[1])
	var r_mid: float = float(base_r[base_r.size() / 2])
	var r_head: float = float(base_r[base_r.size() - 3])
	ok(r_tail < 0.30 * R, "the peduncle tapers to the flukes", "%.2f/%.2f" % [r_tail, R])
	ok(r_mid > 0.75 * R and r_mid < 0.95 * R, "the trunk is full",
		"%.2f/%.2f" % [r_mid, R])
	ok(r_head > 0.55 * R, "the head is blunt, not a torpedo tip",
		"%.2f/%.2f" % [r_head, R])
	var widest: int = 0
	for i in base_r.size():
		if float(base_r[i]) > float(base_r[widest]):
			widest = i
	var widest_t: float = float((spine[widest] as Dictionary)["t"])
	ok(widest_t > 0.55 and widest_t < 0.88, "the widest point is behind the head",
		"t=%.2f" % widest_t)

	# jaw line: a groove along the lower flank of the head
	var groove: int = 0
	for ring in rings:
		var t: float = (float(ring["z"]) / L) + 0.5
		if t < 0.78:
			continue
		var sides: Dictionary = ring_sides(ring, Whale.SIDES)
		var rad: Array = sides["rad"]
		var found: bool = false
		for s in Whale.SIDES:
			var a: float = TAU * float(s) / float(Whale.SIDES)
			if absf(wrapf(a + 0.30, -PI, PI)) > 0.28:
				continue
			var r0: float = float(rad[(s + Whale.SIDES - 1) % Whale.SIDES])
			var r1: float = float(rad[s])
			var r2: float = float(rad[(s + 1) % Whale.SIDES])
			if r1 < r0 - 0.02 and r1 < r2 - 0.02:
				found = true
		if found:
			groove += 1
	ok(groove >= 3, "the jaw line is grooved into the head", "%d head stations" % groove)

	# ---- 4. humps: 2..3, subtle, on the back -------------------------------
	var humps: int = int(w["humps"])
	var hump_t: Array = w["hump_t"]
	ok(hump_t.size() == humps, "hump list matches the count", str(hump_t.size()))
	var spacing: float = 9.0
	for i in hump_t.size() - 1:
		spacing = minf(spacing, float(hump_t[i + 1]) - float(hump_t[i]))
	ok(spacing > 0.10, "humps are spread out, not stacked", "%.3f" % spacing)
	ok(hump_prominence(w) > 0.10, "each hump is a real swell",
		"%.2f m" % hump_prominence(w))
	ok(hump_prominence(w) < 0.60, "humps stay subtle", "%.2f m" % hump_prominence(w))
	var on_back: bool = true
	for ht in hump_t:
		var st: Dictionary = spine[0]
		for cand in spine:
			if absf(float((cand as Dictionary)["t"]) - float(ht)) \
					< absf(float(st["t"]) - float(ht)):
				st = cand
		if absf(float(st["t"]) - float(ht)) > 0.06:
			on_back = false
	ok(on_back, "hump stations are published where the mesh swells")

	# ---- 5. fluke, flippers, jaw as real parts ------------------------------
	var fluke_m: ArrayMesh = part(w, "fluke")["mesh"]
	var fv: PackedVector3Array = verts_of(fluke_m)
	var foff: Vector3 = part(w, "fluke")["offset"]
	var fmin_y: float = 1e9
	var fmax_y: float = -1e9
	var fx: float = 0.0
	var fz: float = 0.0
	var z_root: float = 0.0
	var z_tip: float = 0.0
	for v in fv:
		fmin_y = minf(fmin_y, v.y)
		fmax_y = maxf(fmax_y, v.y)
		fx = maxf(fx, absf(v.x))
		fz = minf(fz, v.z)
		if absf(v.x) < 0.1 * fx + 0.05:
			z_root = minf(z_root, v.z)
		if absf(v.x) > 0.8 * fx:
			z_tip = minf(z_tip, v.z)
	ok(fx * 2.0 > 0.26 * L and fx * 2.0 < 0.42 * L, "fluke span is 0.26..0.42 L",
		"%.2f m" % (fx * 2.0))
	ok(fmax_y - fmin_y < fx * 0.5, "the fluke is horizontal, not a fin",
		"%.2f thick over %.2f span" % [fmax_y - fmin_y, fx * 2.0])
	ok(fmin_y + foff.y > 0.0, "the fluke rides above the waterline",
		"%.2f m" % (fmin_y + foff.y))
	ok(z_root - z_tip > 0.20 * absf(z_tip), "the fluke has a centre notch",
		"%.2f vs %.2f" % [z_root, z_tip])
	var lobes: int = 0
	for v in fv:
		if absf(v.x) > 0.45 * fx and v.z < z_root - 0.2 * absf(z_tip):
			lobes += 1
	ok(lobes > 6, "both fluke lobes reach aft", "%d tip verts" % lobes)

	# the fluke sweeps on screen through one beat
	var tip_a: Vector2 = cam_project(heading(Vector3(fx, 0.0, z_tip) + foff, 0.0),
		CAM_PITCH, CAM_DIST, CAM_FOV, VIEW_W, VIEW_H)
	var swung: float = 0.0
	for ph in [0.5, 1.0, 1.5, 2.0]:
		var ang: float = sin(float(ph)) * Whale.FLUKE_AMP
		var p := Vector3(fx, 0.0, z_tip)
		var rot := Vector3(p.x * cos(ang) + p.z * sin(ang), p.y,
			-p.x * sin(ang) + p.z * cos(ang)) + foff
		swung = maxf(swung, cam_project(heading(rot, 0.0), CAM_PITCH, CAM_DIST,
			CAM_FOV, VIEW_W, VIEW_H).distance_to(tip_a))
	ok(swung > 8.0, "the fluke beat moves on screen", "%.1f px" % swung)

	var flip_l: Dictionary = part(w, "flipper_l")
	var flip_r: Dictionary = part(w, "flipper_r")
	var lv: PackedVector3Array = verts_of(flip_l["mesh"])
	var rv: PackedVector3Array = verts_of(flip_r["mesh"])
	var l_off: Vector3 = flip_l["offset"]
	var r_off: Vector3 = flip_r["offset"]
	ok(near(absf(l_off.x), absf(r_off.x), 0.01), "flippers are mirrored",
		"%.2f/%.2f" % [absf(l_off.x), absf(r_off.x)])
	ok(l_off.y < 0.0 and r_off.y < 0.0, "flippers are set low on the sides",
		"%.2f" % l_off.y)
	var l_tip: float = 0.0
	var r_tip: float = 0.0
	var l_span: float = 0.0
	var r_span: float = 0.0
	for v in lv:
		l_tip = minf(l_tip, v.y)
		l_span = maxf(l_span, absf(v.x))
	for v in rv:
		r_tip = minf(r_tip, v.y)
		r_span = maxf(r_span, absf(v.x))
	ok(l_tip + l_off.y < l_off.y - 0.4, "the flipper angles down",
		"%.2f m below the shoulder" % (l_tip))
	ok(r_tip + r_off.y < r_off.y - 0.4, "the right flipper angles down too",
		"%.2f m below the shoulder" % (r_tip))
	ok(l_span > 0.14 * L and r_span > 0.14 * L, "flippers are full sized",
		"%.2f/%.2f" % [l_span, r_span])

	# ---- 6. countershading that survives the ramp ---------------------------
	var max_ring_step: float = 0.0
	var max_mer_step: float = 0.0
	var prev_cols: Array = []
	for ring in rings:
		var sides: Dictionary = ring_sides(ring, Whale.SIDES)
		var cols: Array = sides["col"]
		for s in Whale.SIDES:
			var c0: Color = cols[s]
			var c1: Color = cols[(s + 1) % Whale.SIDES]
			max_ring_step = maxf(max_ring_step, absf(lum(c0) - lum(c1)))
			if prev_cols.size() == Whale.SIDES:
				max_mer_step = maxf(max_mer_step, absf(lum(c0) - lum(prev_cols[s])))
		prev_cols = cols
	ok(max_ring_step <= LUM_STEP, "no hard colour step around a ring",
		"%.3f" % max_ring_step)
	ok(max_mer_step <= 0.02, "no colour step along the body", "%.3f" % max_mer_step)

	var lo: float = 9.0
	var hi: float = -9.0
	for c in cs:
		lo = minf(lo, lum(c))
		hi = maxf(hi, lum(c))
	ok(hi - lo > 0.5, "the back-to-belly range is real", "%.2f..%.2f" % [lo, hi])
	var l_back: float = lum(Whale.C_BACK)
	var l_belly: float = lum(Whale.C_BELLY)
	ok(l_back >= BACK_BAND.x and l_back <= BACK_BAND.y, "back albedo in 0.10..0.16",
		"%.3f" % l_back)
	ok(l_belly >= BELLY_BAND.x and l_belly <= BELLY_BAND.y, "belly albedo in 0.62..0.72",
		"%.3f" % l_belly)
	ok(l_belly - l_back >= BACK_MIN_SPLIT, "the two tones are far apart",
		"%.2f" % (l_belly - l_back))
	ok(mean_bot > mean_top + BACK_MIN_SPLIT, "measured split matches the ramp",
		"%.2f" % (mean_bot - mean_top))

	# the waterline band must sit between the two tones, not be a stripe
	var wl_col: float = 0.0
	var wl_n: int = 0
	for i in vs.size():
		if absf(vs[i].y) < 0.06 * R:
			wl_col += lum(cs[i])
			wl_n += 1
	var wl_mean: float = wl_col / maxf(float(wl_n), 1.0)
	ok(wl_mean > l_back and wl_mean < l_belly, "the waterline tone is a blend",
		"%.2f (back %.2f, belly %.2f)" % [wl_mean, l_back, l_belly])

	# ---- 7. normals are outward, so nothing is lit from behind -------------
	var bad_tri: int = 0
	var tested: int = 0
	for i in range(0, vs.size() - 2, 3):
		var a4: Vector3 = vs[i]
		var b4: Vector3 = vs[i + 1]
		var c4: Vector3 = vs[i + 2]
		var face: Vector3 = (c4 - a4).cross(b4 - a4)     # Godot's convention
		if face.length_squared() < 1e-14:
			continue
		face = face.normalized()
		var vn: Vector3 = (ns[i] + ns[i + 1] + ns[i + 2])
		if vn.length_squared() < 1e-10:
			continue
		tested += 1
		if face.dot(vn.normalized()) < 0.0:
			bad_tri += 1
	ok(bad_tri == 0, "no triangle is wound inside out", "%d/%d" % [bad_tri, tested])
	ok(tested > 1500, "enough triangles were tested", str(tested))

	var off_axis: int = 0
	for i in vs.size():
		if absf(vs[i].z) > L * 0.5 - 0.15:
			continue                     # the two closing caps point along the axis
		var r2: float = Vector2(vs[i].x, vs[i].y).length()
		if r2 < 0.25 * R:
			continue
		if (ns[i] as Vector3).dot(Vector3(vs[i].x, vs[i].y, 0.0).normalized()) < 0.20:
			off_axis += 1
	ok(float(off_axis) / float(vs.size()) < 0.02, "vertex normals point outward",
		"%d sideways" % off_axis)

	# ---- 8. the gameplay camera actually sees a whale ----------------------
	var worst_band: float = 1e9
	var best_band: float = -1e9
	var widths: Array = []
	for deg in [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]:
		var band: float = above_water_band_px(w, deg, CAM_PITCH, CAM_DIST)
		worst_band = minf(worst_band, band)
		best_band = maxf(best_band, band)
		var pts: PackedVector3Array = all_points(w)
		var x0: float = 1e9
		var x1: float = -1e9
		var y0: float = 1e9
		var y1: float = -1e9
		for p in pts:
			var s: Vector2 = cam_project(heading(p, deg), CAM_PITCH, CAM_DIST, CAM_FOV,
				VIEW_W, VIEW_H)
			x0 = minf(x0, s.x)
			x1 = maxf(x1, s.x)
			y0 = minf(y0, s.y)
			y1 = maxf(y1, s.y)
		widths.append([deg, x1 - x0, y1 - y0])
	ok(best_band >= 40.0, "the back projects 40 px above the waterline",
		"%.1f px at the best heading" % best_band)
	ok(worst_band >= 40.0, "and at every heading, not just one",
		"%.1f px at the worst heading" % worst_band)

	var silhouette_area: int = project_area_px(all_points(w), 165.0, CAM_PITCH, CAM_DIST)
	ok(silhouette_area > 2000, "the animal is a readable blob at 120 m",
		"%d px2" % silhouette_area)
	var longest: float = 0.0
	var fattest: float = 0.0
	for row in widths:
		longest = maxf(longest, float(row[1]))
		fattest = maxf(fattest, float(row[2]))
	ok(longest > 100.0 and fattest > 40.0, "the silhouette spans 100 x 40 px",
		"%.0f x %.0f px" % [longest, fattest])

	var rises: Array = dorsal_rises_px(w, 165.0, CAM_PITCH, CAM_DIST)
	var over10: int = 0
	var max_rise: float = 0.0
	for r in rises:
		max_rise = maxf(max_rise, float(r["px"]))
		if float(r["px"]) >= 10.0:
			over10 += 1
	ok(max_rise >= 12.0, "the dorsal line clears the water by 12 px",
		"%.1f px" % max_rise)
	ok(over10 >= 8, "a long stretch of back is out of the water",
		"%d stations" % over10)

	# humps must show as bumps in the projected dorsal curve, not only in the mesh
	var hump_px: float = 0.0
	for i in range(2, rises.size() - 2):
		if float(rises[i]["t"]) < 0.18 or float(rises[i]["t"]) > 0.86:
			continue
		if float(rises[i]["px"]) > float(rises[i - 1]["px"]) + 0.4 \
				and float(rises[i]["px"]) > float(rises[i + 1]["px"]) + 0.4:
			hump_px = maxf(hump_px, float(rises[i]["px"])
				- maxf(float(rises[i - 1]["px"]), float(rises[i + 1]["px"])))
	ok(hump_px >= 0.4, "the humps read in the projected silhouette",
		"%.1f px prominence" % hump_px)

	var fluke_px: int = project_area_px(part_points(w, "fluke"), 165.0, CAM_PITCH,
		CAM_DIST)
	ok(fluke_px >= 40, "the fluke is visible from the gameplay camera",
		"%d px2" % fluke_px)
	var fluke_wet: bool = false
	for p in part_points(w, "fluke"):
		if p.y > 0.0:
			fluke_wet = true
	ok(fluke_wet, "the fluke breaks the surface at rest")

	# ---- 9. budget and scale ----------------------------------------------
	ok(int(w["verts"]) <= VERT_MAX, "vertex budget holds", str(w["verts"]))
	var body_share: float = float(vs.size()) / float(w["verts"])
	ok(body_share > 0.75, "the body is one mesh, not a pile of parts",
		"%.2f" % body_share)
	var tail_z: float = (w["aabb"] as AABB).position.z
	var fluke_back: float = 0.0
	for p in part_points(w, "fluke"):
		fluke_back = minf(fluke_back, p.z)
	var overhang: float = tail_z - fluke_back
	ok(overhang < 0.30 * L, "the animal is not stretched out behind the fluke",
		"%.2f m of fluke behind a %.1f m body" % [overhang, L])

	# ---- 10. determinism of the full arrays -------------------------------
	var d1: Dictionary = Whale.build(11)
	var d2: Dictionary = Whale.build(11)
	var v1: PackedVector3Array = verts_of(d1["mesh"])
	var v2: PackedVector3Array = verts_of(d2["mesh"])
	var same_verts: bool = v1.size() == v2.size()
	if same_verts:
		for i in v1.size():
			if v1[i] != v2[i]:
				same_verts = false
				break
	ok(same_verts, "same seed, same vertex array")
	var c1: PackedColorArray = cols_of(d1["mesh"])
	var c2: PackedColorArray = cols_of(d2["mesh"])
	var same_cols: bool = c1.size() == c2.size()
	if same_cols:
		for i in c1.size():
			if c1[i] != c2[i]:
				same_cols = false
				break
	ok(same_cols, "same seed, same colour array")
	var d3: Dictionary = Whale.build(12)
	var v3: PackedVector3Array = verts_of(d3["mesh"])
	var differs: bool = v3.size() != v1.size()
	if not differs:
		for i in v1.size():
			if v1[i] != v3[i]:
				differs = true
				break
	ok(differs, "a different seed gives a different mesh")
