extends SceneTree
## Headless art tests for the terrain look:
## colour bands, shoreline subdivision, the surf band, merged palm/rock/bush props,
## the per-chunk vertex budget and the mesh cache.
##
## Run: godot --headless --path . --script tests/test_terrain_art.gd
## Prints PASS/FAIL lines, a MEASURE line and a RESULT line.

const WorldGen = preload("res://scripts/world/world_gen.gd")
const TerrainChunks = preload("res://scripts/render/terrain_chunks.gd")
const Props = preload("res://scripts/render/props.gd")

const BANDS := ["wet", "beach", "grass", "jungle", "rock"]
const MAX_VERTS := 12000
const PROP_MAX := 90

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


func _run() -> void:
	var t_all: int = Time.get_ticks_usec()
	_test_props()
	_test_palette()
	var wg = WorldGen.new(1)
	var host := Node3D.new()
	root.add_child(host)
	var tc = TerrainChunks.new()
	host.add_child(tc)
	tc.setup(wg)
	var isl: Dictionary = _find_island_chunk(wg)
	ok(not isl.is_empty(), "found a tall island chunk to test", str(isl))
	if isl.is_empty():
		_finish(t_all)
		return
	var ci: int = isl["ci"]
	var cj: int = isl["cj"]
	var stats: Dictionary = {}
	var chunks: Array = []
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var s: Dictionary = tc.build_chunk(ci + di, cj + dj)
			chunks.append({"ci": ci + di, "cj": cj + dj, "stats": s})
	stats = tc.build_chunk(ci, cj)
	_test_bands(stats)
	_test_shore(tc, chunks)
	_test_surf(tc, ci, cj, stats)
	_test_watertight(tc, ci, cj, stats)
	_test_props_in_chunk(wg, chunks)
	_test_cache(tc, ci, cj)
	_measure_spawn(wg, tc)
	_finish(t_all)


func _finish(t_all: int) -> void:
	var ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("RESULT passes=%d fails=%d  (%.0f ms)" % [passes, fails, ms])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------------- props

func _test_props() -> void:
	for kind in ["palm", "rock", "bush"]:
		var verts: Array = []
		var size_x: Array = []
		var size_y: Array = []
		var mean_ny: Array = []
		var mesh0: ArrayMesh = null
		var verts0: PackedVector3Array = PackedVector3Array()
		var same := true
		for s in 12:
			var rng := RandomNumberGenerator.new()
			rng.seed = 4242 + s * 13
			var mesh: ArrayMesh = _build_prop(kind, rng)
			var arr: Array = mesh.surface_get_arrays(0)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			verts.append(v.size())
			var bb: AABB = mesh.get_aabb()
			size_x.append(bb.size.x)
			size_y.append(bb.size.y)
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var ny := 0.0
			for i in n.size():
				ny += n[i].y
			mean_ny.append(ny / float(n.size()))
			if s == 0:
				mesh0 = mesh
				verts0 = v
			elif s == 1:
				# determinism: same seed reproduces the same shape
				var rng2 := RandomNumberGenerator.new()
				rng2.seed = 4242
				var mesh2: ArrayMesh = _build_prop(kind, rng2)
				var v2: PackedVector3Array = mesh2.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				same = v2.size() == verts0.size() and _checksum(v2) == _checksum(verts0)
		ok(int(verts.min()) >= 60, "%s meshes have >= 60 verts" % kind, "min=%d max=%d" % [int(verts.min()), int(verts.max())])
		ok(same, "%s is deterministic for the same rng seed" % kind)
		ok(mesh0 != null and mesh0.surface_get_arrays(0)[Mesh.ARRAY_COLOR] != null, "%s carries vertex colours" % kind)
		match kind:
			"palm":
				ok(size_y.min() >= 6.95 and size_y.max() <= 12.05, "palm height 7..12 m", "%.2f..%.2f" % [size_y.min(), size_y.max()])
				ok(_frond_tris(mesh0) >= 42 and _trunk_tris(mesh0) >= 32, "palm has a trunk and 6+ fronds of 3-4 quads", "trunk_tris=%d frond_tris=%d" % [_trunk_tris(mesh0), _frond_tris(mesh0)])
			"rock":
				ok(size_x.min() / 2.0 >= 0.85 and size_x.max() / 2.0 <= 3.15, "rock radius 1..3 m", "r=%.2f..%.2f" % [size_x.min() / 2.0, size_x.max() / 2.0])
			"bush":
				ok(size_y.min() >= 0.55 and size_y.max() <= 1.65, "bush height 0.6..1.6 m", "%.2f..%.2f" % [size_y.min(), size_y.max()])
		ok(mean_ny.min() > 0.15, "%s normals point out of the ground" % kind, "mean normal.y=%.2f..%.2f" % [mean_ny.min(), mean_ny.max()])


func _build_prop(kind: String, rng: RandomNumberGenerator) -> ArrayMesh:
	if kind == "palm":
		return Props.palm(rng)
	if kind == "rock":
		return Props.rock(rng)
	return Props.bush(rng)


func _checksum(v: PackedVector3Array) -> float:
	var acc := 0.0
	for i in range(0, v.size(), 7):
		acc += v[i].x * 7.13 + v[i].y * 3.71 + v[i].z * 1.37
	return acc


func _frond_tris(mesh: ArrayMesh) -> int:
	var col: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var n := 0
	for i in col.size():
		if col[i].g > col[i].r and col[i].g > col[i].b:
			n += 1
	return int(n / 3)


func _trunk_tris(mesh: ArrayMesh) -> int:
	var col: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var n := 0
	for i in col.size():
		if col[i].r > col[i].g and col[i].g >= col[i].b:
			n += 1
	return int(n / 3)


# ----------------------------------------------------------------- palette

func _test_palette() -> void:
	ok(TerrainChunks.band_of(0.0, 1.0) == "wet", "band_of 0.00 -> wet")
	ok(TerrainChunks.band_of(0.349, 1.0) == "wet", "band_of 0.349 -> wet")
	ok(TerrainChunks.band_of(0.35, 1.0) == "beach", "band_of 0.35 -> beach")
	ok(TerrainChunks.band_of(1.19, 1.0) == "beach", "band_of 1.19 -> beach")
	ok(TerrainChunks.band_of(1.2, 1.0) == "grass", "band_of 1.20 -> grass")
	ok(TerrainChunks.band_of(7.99, 1.0) == "grass", "band_of 7.99 -> grass")
	ok(TerrainChunks.band_of(8.0, 1.0) == "jungle", "band_of 8.0 -> jungle")
	ok(TerrainChunks.band_of(17.9, 1.0) == "jungle", "band_of 17.9 -> jungle")
	ok(TerrainChunks.band_of(18.0, 1.0) == "rock", "band_of 18.0 -> rock")
	ok(TerrainChunks.band_of(2.0, 0.61) == "rock", "slope below normal.y 0.62 -> rock")
	ok(TerrainChunks.band_of(2.0, 0.63) == "grass", "slope above normal.y 0.62 keeps its height band")

	var lo := 9.0
	var hi := -9.0
	var pos := 0
	var neg := 0
	for i in 400:
		var x: float = float(i) * 12.37 - 2400.0
		var z: float = float(i) * 7.11 + 900.0
		var j: float = TerrainChunks.colour_jitter(x, z)
		lo = minf(lo, j)
		hi = maxf(hi, j)
		if j > 0.0:
			pos += 1
		elif j < 0.0:
			neg += 1
	ok(lo >= -0.0201 and hi <= 0.0201, "colour jitter stays within +-0.02", "%.4f..%.4f" % [lo, hi])
	ok(pos > 50 and neg > 50, "colour jitter has both signs", "pos=%d neg=%d" % [pos, neg])
	ok(TerrainChunks.C_BEACH.r > TerrainChunks.C_WET.r, "beach sand is lighter than wet sand")
	ok(TerrainChunks.C_GRASS.g > TerrainChunks.C_JUNGLE.g, "grass is lighter than the jungle floor")
	ok(TerrainChunks.C_FOAM.r > TerrainChunks.C_BEACH.r, "foam is the brightest coastal colour")


# ------------------------------------------------------------------- island

func _find_island_chunk(wg) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -1.0
	for cj in range(-9, 10):
		for ci in range(-9, 10):
			for isl in wg.chunk_features(ci, cj)["islands"]:
				var c: Vector2 = isl["center"]
				if floori(c.x / 256.0) != ci or floori(c.y / 256.0) != cj:
					continue
				if float(isl["height"]) < 24.0 or float(isl["radius"]) < 110.0:
					continue
				var score: float = float(isl["height"]) + float(isl["radius"])
				if score > best_score:
					best_score = score
					best = {"ci": ci, "cj": cj, "peak": float(isl["height"]), "radius": float(isl["radius"]), "center": c}
	return best


func _test_bands(stats: Dictionary) -> void:
	var bands: Dictionary = stats["bands"]
	var hist := ""
	var total := 0
	for b in BANDS:
		hist += "%s=%d " % [b, int(bands[b])]
		total += int(bands[b])
	print("BAND HISTOGRAM  " + hist + "(total=%d)" % total)
	for b in ["wet", "beach", "grass", "jungle"]:
		ok(int(bands[b]) > 0, "island chunk has %s vertices" % b, "%d" % int(bands[b]))
	ok(int(bands["rock"]) > 0, "island chunk reaches the rock band (peak above 18 m)", "%d" % int(bands["rock"]))
	ok(int(stats["vert_count"]) <= MAX_VERTS, "island chunk within the 12000 vertex budget", "%d" % int(stats["vert_count"]))
	ok(int(stats["terrain_verts"]) > 100, "island chunk emits terrain geometry", "%d verts" % int(stats["terrain_verts"]))
	ok(int(stats["prop_verts"]) > 0, "island chunk carries merged prop geometry", "%d verts" % int(stats["prop_verts"]))
	ok(int(stats["vert_count"]) == int(stats["terrain_verts"]) + int(stats["prop_verts"]), "vertex split adds up")


# -------------------------------------------------------------------- shore

func _test_shore(tc, chunks: Array) -> void:
	var shore_tris := 0
	var min_edge := 999.0
	var bad_normals := 0
	var worst_straddle := 0.0
	var straddle_tris := 0
	var subdiv := 0
	for c in chunks:
		var s: Dictionary = c["stats"]
		shore_tris += int(s["shore_tris"])
		subdiv = maxi(subdiv, int(s["subdiv_levels"]))
		if float(s["shore_min_edge"]) > 0.0:
			min_edge = minf(min_edge, float(s["shore_min_edge"]))
		var node = tc._chunks["%d:%d" % [c["ci"], c["cj"]]]["node"]
		if node == null:
			continue
		var arr: Array = node.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var tv: int = mini(int(s["terrain_verts"]), v.size())
		for i in tv:
			if n[i].y < 0.0:
				bad_normals += 1
		for i in range(0, v.size() - 2, 3):
			var lo: float = minf(v[i].y, minf(v[i + 1].y, v[i + 2].y))
			var hi: float = maxf(v[i].y, maxf(v[i + 1].y, v[i + 2].y))
			if lo <= 0.0 and hi >= 0.0:
				straddle_tris += 1
				var e: float = maxf(v[i].distance_to(v[i + 1]), maxf(v[i + 1].distance_to(v[i + 2]), v[i + 2].distance_to(v[i])))
				worst_straddle = maxf(worst_straddle, e)
	ok(bad_normals == 0, "every terrain normal points up (no inverted faces)", "%d flipped" % bad_normals)
	ok(subdiv >= 2, "shoreline is subdivided twice", "%d levels" % subdiv)
	ok(shore_tris >= 20, "shore triangles exist in the 3x3 ring", "%d" % shore_tris)
	ok(min_edge <= 3.6, "shore triangles are down to ~3 m edges", "min=%.2f m" % min_edge)
	ok(straddle_tris >= 20, "the waterline is crossed by many small triangles", "%d" % straddle_tris)
	ok(worst_straddle <= 6.5, "no straight 12 m segment crosses the waterline", "worst=%.2f m" % worst_straddle)


func _test_surf(tc, ci: int, cj: int, stats: Dictionary) -> void:
	ok(int(stats["surf_verts"]) > 0, "surf band vertices exist at the waterline", "%d" % int(stats["surf_verts"]))
	var node = tc._chunks["%d:%d" % [ci, cj]]["node"]
	if node == null:
		ok(false, "surf band is coloured into the chunk mesh")
		return
	var arr: Array = node.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var tv: int = mini(int(stats["terrain_verts"]), v.size())
	var foam := 0
	var lums: Array = []
	for i in tv:
		var c: Color = col[i]
		if c.r > 0.72 and c.g > 0.72 and c.b > 0.66 and v[i].y < 1.0:
			foam += 1
			lums.append(c.r)
	ok(foam >= 3, "the surf ring is white in the vertex colours", "%d near-white verts" % foam)
	var sd := 0.0
	if lums.size() > 1:
		var avg := 0.0
		for x in lums:
			avg += x
		avg /= float(lums.size())
		var acc := 0.0
		for x in lums:
			acc += (x - avg) * (x - avg)
		sd = sqrt(acc / float(lums.size()))
	ok(sd > 0.005, "surf colour varies with static noise, not a flat outline", "sd=%.3f over %d verts" % [sd, lums.size()])


## A subdivided cell next to a coarse one must not leave a slit along their shared
## edge: every point on a cell boundary has to sit on one surface, however many
## triangles cover it. This is the check that stands in for "no harsh seams".
func _test_watertight(tc, ci: int, cj: int, stats: Dictionary) -> void:
	var node = tc._chunks["%d:%d" % [ci, cj]]["node"]
	if node == null:
		ok(false, "terrain surface is watertight along cell borders")
		return
	var arr: Array = node.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var tv: int = mini(int(stats["terrain_verts"]), v.size())
	var tris: Array = []
	for i in range(0, tv - 2, 3):
		var a: Vector3 = v[i]
		var b: Vector3 = v[i + 1]
		var c: Vector3 = v[i + 2]
		tris.append([a, b, c,
			Vector2(minf(a.x, minf(b.x, c.x)), minf(a.z, minf(b.z, c.z))),
			Vector2(maxf(a.x, maxf(b.x, c.x)), maxf(a.z, maxf(b.z, c.z)))])
	var origin := Vector2(float(ci) * 256.0, float(cj) * 256.0)
	var samples := 0
	var worst := 0.0
	var bad := 0
	for k in range(1, 20):
		var x: float = origin.x + float(k) * 12.8
		var z: float = origin.y + 1.3
		while z < origin.y + 255.0:
			var p := Vector2(x, z)
			var lo := INF
			var hi := -INF
			for t in tris:
				if p.x < t[3].x - 0.001 or p.x > t[4].x + 0.001 or p.y < t[3].y - 0.001 or p.y > t[4].y + 0.001:
					continue
				var y = _surface_y(t[0], t[1], t[2], p)
				if y == null:
					continue
				lo = minf(lo, y)
				hi = maxf(hi, y)
			if lo < INF:
				var spread: float = hi - lo
				samples += 1
				worst = maxf(worst, spread)
				if spread > 0.02:
					bad += 1
			z += 2.4
	ok(samples > 50, "watertight sampling found coverage along the cell borders", "%d samples" % samples)
	ok(bad == 0 and worst <= 0.02, "no height slit along subdivision borders", "worst=%.4f m over %d samples" % [worst, samples])


## Height of triangle (a, b, c) above the XZ point p, or null when p is outside.
func _surface_y(a: Vector3, b: Vector3, c: Vector3, p: Vector2):
	var v0 := Vector2(b.x - a.x, b.z - a.z)
	var v1 := Vector2(c.x - a.x, c.z - a.z)
	var v2 := Vector2(p.x - a.x, p.y - a.z)
	var den: float = v0.x * v1.y - v1.x * v0.y
	if absf(den) < 1e-9:
		return null
	var u: float = (v2.x * v1.y - v1.x * v2.y) / den
	var w: float = (v0.x * v2.y - v2.x * v0.y) / den
	if u < -0.001 or w < -0.001 or u + w > 1.001:
		return null
	return a.y + u * (b.y - a.y) + w * (c.y - a.y)


# ------------------------------------------------------- props in the chunk

func _test_props_in_chunk(wg, chunks: Array) -> void:
	var worst_total := 0
	var over_water := 0
	var too_close := 0
	var placed := 0
	var min_gap := 99.0
	var min_h := 99.0
	var kinds := {"palm": 0, "rock": 0, "bush": 0}
	var area := 0.0
	var area_props := 0
	var leans: Array = []
	var bad_lean := 0
	for c in chunks:
		var s: Dictionary = c["stats"]
		var props: Dictionary = s["props"]
		worst_total = maxi(worst_total, int(props["total"]))
		placed += int(props["total"])
		area_props += int(props["total"])
		for k in kinds.keys():
			kinds[k] += int(props[k])
		# independent grass/jungle area estimate: 24 m samples inside the chunk
		var est := 0.0
		for gj in 10:
			for gi in 10:
				var x: float = float(c["ci"]) * 256.0 + 12.8 + float(gi) * 25.6
				var z: float = float(c["cj"]) * 256.0 + 12.8 + float(gj) * 25.6
				if wg.height(x, z) > 1.4:
					est += 655.36
		area += est
		for p in props["positions"]:
			var x: float = p[0]
			var z: float = p[1]
			var h: float = p[2]
			var coast: float = p[3]
			min_h = minf(min_h, h)
			if h <= 1.4:
				over_water += 1
			if coast < 2.0:
				too_close += 1
			var gap: float = _water_distance(wg, x, z)
			min_gap = minf(min_gap, gap)
			if gap < 2.0:
				too_close += 1
			if p.size() > 6 and p[4] == "palm":
				var lean: float = p[5]
				var inland := Vector2(p[6], p[7])
				leans.append(lean)
				# the recorded inland vector must point uphill, i.e. away from the sea
				var gx: float = (wg.height(x + 3.0, z) - wg.height(x - 3.0, z)) / 6.0
				var gz: float = (wg.height(x, z + 3.0) - wg.height(x, z - 3.0)) / 6.0
				var uphill := Vector2(gx, gz).normalized()
				if lean < 0.0 or lean > 0.2501 or inland.dot(uphill) < 0.8:
					bad_lean += 1
	ok(worst_total <= PROP_MAX, "no chunk exceeds the 90 prop cap", "max=%d" % worst_total)
	ok(placed > 0, "props were merged into the 3x3 ring", "%d" % placed)
	ok(kinds["palm"] > 0 and kinds["bush"] > 0, "both palms and bushes are placed", "palm=%d rock=%d bush=%d" % [kinds["palm"], kinds["rock"], kinds["bush"]])
	ok(over_water == 0, "no prop is planted on water", "%d on water, min ground h=%.2f" % [over_water, min_h])
	ok(bad_lean == 0, "palms lean 0..0.25 rad uphill, away from the sea", "%d bad of %d" % [bad_lean, leans.size()])
	ok(too_close == 0, "no prop is within 2 m of the waterline", "min gap=%.2f m" % min_gap)
	print("PROP COUNTS  total=%d  per-kind=%s  area=%.0f m2  density=1 per %.0f m2" % [placed, str(kinds), area, (area / float(maxi(area_props, 1)))])
	ok(area_props <= 90 * 9, "prop budget across the ring is bounded", "%d" % area_props)
	var density: float = float(area_props) / maxf(area, 1.0)
	ok(density >= 1.0 / 1400.0 and density <= 1.0 / 450.0, "prop density is ~1 per 900 m2 of dry ground", "1 per %.0f m2" % (1.0 / maxf(density, 0.000001)))


func _water_distance(wg, x: float, z: float) -> float:
	var best := 99.0
	for k in 12:
		var ang: float = TAU * float(k) / 12.0
		var d := Vector2(cos(ang), sin(ang))
		var s := 0.5
		while s <= 9.0:
			if wg.height(x + d.x * s, z + d.y * s) <= 0.0:
				best = minf(best, s)
				break
			s += 0.5
	return best


# -------------------------------------------------------------------- cache

func _test_cache(tc, ci: int, cj: int) -> void:
	var a: Dictionary = tc.build_chunk(ci, cj)
	var box_a: AABB = a["aabb"]
	var verts_a: int = int(a["vert_count"])
	tc.drop_chunk(ci, cj)
	var b: Dictionary = tc.build_chunk(ci, cj)
	var box_b: AABB = b["aabb"]
	ok(box_a == box_b, "rebuilding a dropped chunk reuses the cached mesh (same AABB)", str(box_b))
	ok(int(b["vert_count"]) == verts_a, "cached rebuild keeps the vertex count", "%d" % verts_a)
	ok(tc.cache_hits >= 1, "mesh cache hit was recorded", "hits=%d misses=%d" % [tc.cache_hits, tc.cache_misses])


# ------------------------------------------------------------------- measure

func _measure_spawn(wg, tc) -> void:
	var spawn: Vector2 = wg.spawn_point()
	var ci: int = int(floor(spawn.x / 256.0))
	var cj: int = int(floor(spawn.y / 256.0))
	var verts := 0
	var tris := 0
	var props := 0
	var chunks := 0
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var s: Dictionary = tc.build_chunk(ci + di, cj + dj)
			chunks += 1
			verts += int(s["vert_count"])
			tris += int(s["tris"])
			props += int(s["props"]["total"])
	print("MEASURE spawn=(%.1f, %.1f) chunk=%d,%d  3x3 chunks=%d verts=%d tris=%d props=%d" % [spawn.x, spawn.y, ci, cj, chunks, verts, tris, props])
	ok(tris > 0, "spawn 3x3 ring produced terrain triangles", "%d" % tris)
	ok(verts <= MAX_VERTS * 9, "spawn 3x3 ring within the per-chunk vertex budget", "%d" % verts)
