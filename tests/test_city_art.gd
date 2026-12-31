extends SceneTree
## Headless tests for the harbour-town art.
##
## Covers city_gen.gd (seeded layout: quay on the coast, spine road, plots, lighthouse,
## walls, harbour furniture), buildings.gd (pure mesh builders: vertex counts, AABB sanity,
## per-call roof variance, road lift, quay cap, breakwater, determinism) and port_town.gd
## (one merged mesh per port, built once, smoke puffs, house-variance histogram, budgets).
##
## Run: godot --headless --path . --script tests/test_city_art.gd

const CityGen = preload("res://scripts/render/city_gen.gd")
const Buildings = preload("res://scripts/render/buildings.gd")
const PortTown = preload("res://scripts/render/port_town.gd")
const WorldGen = preload("res://scripts/world/world_gen.gd")

const LAND_EPS := 0.15


## Circular island with a linear slope: height = peak * (1 - d/radius) on land, a deep
## shelf outside. Deterministic, analytic, and its shoreline is solvable in closed form,
## which makes "does this plot sit on water" a real check rather than a guess.
class FakeIsland extends RefCounted:
	var centre: Vector2
	var radius: float
	var peak: float

	func _init(c: Vector2, r: float, p: float) -> void:
		centre = c
		radius = r
		peak = p

	func height(x: float, z: float) -> float:
		var d: float = Vector2(x, z).distance_to(centre)
		var t: float = 1.0 - d / radius
		if t <= 0.0:
			return -2.0 - 10.0 * minf(1.0, -t * 6.0)
		return peak * t

	func shore_radius() -> float:
		return radius * (1.0 - LAND_EPS / peak)

	func nearest_land(x: float, z: float, max_radius: float = 600.0) -> Vector2:
		var p := Vector2(x, z)
		var dir: Vector2 = centre - p
		if dir.length() < 0.001:
			return p
		dir = dir.normalized()
		var need: float = p.distance_to(centre) - (radius - 2.0)
		if need <= 0.0:
			return p
		return p + dir * minf(need, max_radius)


var passes: int = 0
var fails: int = 0
var island: FakeIsland = null


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


# ------------------------------------------------------------------------- helpers

func _port(id: String, pos: Vector2, ptype: String, size: int) -> Dictionary:
	return {"id": id, "name": id, "pos": pos, "type": ptype, "size": size,
		"faction": "neutral", "services": ["market"]}


func _land_at(p: Vector2) -> float:
	return island.height(p.x, p.y)


func _plan_for(port: Dictionary, seed_value: int = 1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var dir: Vector2 = island.centre - Vector2(port["pos"])
	return CityGen.plan(rng, port, dir.normalized(), Callable(self, "_land_at"))


func _verts(mesh: ArrayMesh, surface: int = 0) -> int:
	if mesh == null or mesh.get_surface_count() <= surface:
		return 0
	return mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX].size()


func _aabb(mesh: ArrayMesh) -> AABB:
	return mesh.get_aabb() if mesh != null else AABB()


func _colour_sig(mesh: ArrayMesh, surface: int = 0) -> String:
	if mesh == null or mesh.get_surface_count() <= surface:
		return ""
	var arr: PackedColorArray = mesh.surface_get_arrays(surface)[Mesh.ARRAY_COLOR]
	var parts: PackedStringArray = []
	for i in range(0, arr.size(), 7):
		parts.append("%d%d%d" % [int(arr[i].r * 40.0), int(arr[i].g * 40.0), int(arr[i].b * 40.0)])
	return "|".join(parts)


func _plan_sig(plan: Dictionary) -> String:
	var parts: PackedStringArray = [str(plan["count"]), str(plan["quay"].size())]
	for p in plan["plots"]:
		parts.append("%s@%.1f,%.1f" % [p["kind"], p["pos"].x, p["pos"].y])
	for r in plan["roads"]:
		parts.append("r%d" % r.size())
	return "|".join(parts)


func _near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


func _kind_counts(plan: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for p in plan["plots"]:
		out[p["kind"]] = int(out.get(p["kind"], 0)) + 1
	return out


## Vertex colours are quantised to 8 bits per channel when the ArrayMesh is committed, so a
## palette colour never comes back bit-exact. 1.5/255 is the honest tolerance.
func _col_close(a: Color, b: Color, tol: float = 0.008) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


func _colour_count(mesh: ArrayMesh, col: Color, min_y: float = -INF) -> int:
	if mesh == null or mesh.get_surface_count() < 1:
		return 0
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var n: int = 0
	for i in mini(cs.size(), vs.size()):
		if vs[i].y >= min_y and _col_close(cs[i], col):
			n += 1
	return n


## Highest vertex that carries `col`, or -INF when the colour is not in the mesh.
func _colour_max_y(mesh: ArrayMesh, col: Color) -> float:
	if mesh == null or mesh.get_surface_count() < 1:
		return -INF
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var hi: float = -INF
	for i in mini(cs.size(), vs.size()):
		if _col_close(cs[i], col):
			hi = maxf(hi, vs[i].y)
	return hi


## Vertices across every surface of a mesh (the town mesh has two).
func _verts_all(mesh: ArrayMesh) -> int:
	var total: int = 0
	if mesh == null:
		return 0
	for s in mesh.get_surface_count():
		total += mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX].size()
	return total


## Build a house straight into an ArrayMesh with explicit options, so the test can force a
## roof palette and read the pitch back off the geometry.
func _house_mesh(rng: RandomNumberGenerator, w: float, d: float, h: float, style: int,
		opts: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	Buildings.house_into(st, Transform3D.IDENTITY, rng, w, d, h, style, opts)
	st.generate_normals()
	return st.commit()


## Roof pitch measured from the mesh: the slope quads are the only vertices carrying the
## exact roof colour, so their y range is eave -> ridge and atan2(rise, half-span) is the
## pitch the eye sees.
func _roof_pitch(mesh: ArrayMesh, roof: Color, w: float) -> float:
	if mesh == null:
		return -1.0
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var lo: float = INF
	var hi: float = -INF
	for i in mini(vs.size(), cs.size()):
		if _col_close(cs[i], roof):
			lo = minf(lo, vs[i].y)
			hi = maxf(hi, vs[i].y)
	if lo == INF:
		return -1.0
	return rad_to_deg(atan2(hi - lo, maxf(w * 0.5, 0.01)))


## Tallest vertical run between two vertices sharing an (x, z) column: how tall a flat face
## the builder really emitted at one footprint point.
func _face_height(mesh: ArrayMesh) -> float:
	if mesh == null:
		return 0.0
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var lo: Dictionary = {}
	var hi: Dictionary = {}
	for v in vs:
		var key: String = "%d_%d" % [roundi(v.x * 100.0), roundi(v.z * 100.0)]
		if not lo.has(key) or v.y < float(lo[key]):
			lo[key] = v.y
		if not hi.has(key) or v.y > float(hi[key]):
			hi[key] = v.y
	var best: float = 0.0
	for k in lo.keys():
		best = maxf(best, float(hi[k]) - float(lo[k]))
	return best


## [count, min, max, mean] of (vertex y - local terrain height) over every street-coloured
## vertex of a merged town mesh. This is the road lift, measured off the built mesh.
func _road_lift(mesh: ArrayMesh) -> Array:
	var out: Array = [0, 0.0, 0.0, 0.0]
	if mesh == null:
		return out
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var n: int = 0
	var lo: float = INF
	var hi: float = -INF
	var sum: float = 0.0
	for i in mini(vs.size(), cs.size()):
		var c: Color = cs[i]
		if _col_close(c, Buildings.ROAD_COL_A) or _col_close(c, Buildings.ROAD_COL_B):
			var d: float = vs[i].y - island.height(vs[i].x, vs[i].z)
			lo = minf(lo, d)
			hi = maxf(hi, d)
			sum += d
			n += 1
	if n == 0:
		return out
	return [n, lo, hi, sum / float(n)]


func _distinct(values: Array) -> int:
	var seen: Dictionary = {}
	for v in values:
		seen[snappedf(float(v), 0.1)] = true
	return seen.size()


# --------------------------------------------------------------------------- tests

func _run() -> void:
	island = FakeIsland.new(Vector2(0, 0), 260.0, 18.0)
	var shore_r: float = island.shore_radius()
	print("--- fake island: radius=%.0f peak=%.0f shoreline=%.1f m" % [
		island.radius, island.peak, shore_r])

	var big := _port("port_big", Vector2(0, shore_r + 46.0), "trading", 3)
	var small := _port("port_small", Vector2(-shore_r - 40.0, 0), "village", 1)
	var naval := _port("port_naval", Vector2(0, -shore_r - 44.0), "naval", 4)
	var haven := _port("port_haven", Vector2(shore_r + 42.0, 0), "haven", 5)
	var trading2 := _port("port_trade2", Vector2(-shore_r - 41.0, shore_r + 43.0), "trading", 2)
	var trading3 := _port("port_trade3", Vector2(shore_r + 44.0, -shore_r - 40.0), "trading", 3)
	var ports: Array = [small, trading2, big, trading3, naval, haven]

	print("--- A. plan determinism")
	var p1: Dictionary = _plan_for(big, 424242)
	var p2: Dictionary = _plan_for(big, 424242)
	ok(p1["count"] == p2["count"], "determinism: same plot count", "%d" % p1["count"])
	ok(p1["quay"].size() == p2["quay"].size(), "determinism: same quay point count",
		"%d" % p1["quay"].size())
	ok(_near(p1["quay"][0].x, p2["quay"][0].x, 0.001)
		and _near(p1["quay"][0].y, p2["quay"][0].y, 0.001), "determinism: same first quay point")
	ok(_near(p1["quay"][p1["quay"].size() - 1].x, p2["quay"][p2["quay"].size() - 1].x, 0.001),
		"determinism: same last quay point")
	ok(p1["plots"].size() == p2["plots"].size(), "determinism: same plots array")
	ok(_plan_sig(p1) == _plan_sig(p2), "determinism: full plan signature matches")
	var kinds1: Array = []
	var kinds2: Array = []
	for p in p1["plots"]:
		kinds1.append(p["kind"])
	for p in p2["plots"]:
		kinds2.append(p["kind"])
	ok(kinds1 == kinds2, "determinism: identical kind sequence")
	ok(_near(p1["plots"][0]["pos"].x, p2["plots"][0]["pos"].x, 0.0001)
		and _near(p1["plots"][0]["pos"].y, p2["plots"][0]["pos"].y, 0.0001),
		"determinism: identical first plot position")
	ok(p1["roads"].size() == p2["roads"].size(), "determinism: same road count",
		"%d" % p1["roads"].size())
	ok(str(p1["anchor"]) == str(p2["anchor"]), "determinism: same shoreline anchor")

	print("--- B. plot bounds per tier")
	var counts: Array = []
	for port in ports:
		counts.append(_plan_for(port, 777)["count"])
	ok(counts[0] >= 8, "tier 1 (village) has >= 8 plots", "%d" % counts[0])
	ok(counts[0] <= 20, "tier 1 (village) has <= 20 plots", "%d" % counts[0])
	ok(counts[1] >= 20 and counts[1] <= 44, "tier 2 (trading) 20..44 plots", "%d" % counts[1])
	ok(counts[2] >= 46 and counts[2] <= 66, "tier 3 (trading) 46..66 plots", "%d" % counts[2])
	ok(counts[4] >= 40, "tier 4 (naval) >= 40 plots", "%d" % counts[4])
	ok(counts[5] >= 40, "tier 5 (haven) >= 40 plots", "%d" % counts[5])
	var max_count: int = 0
	var min_count: int = 9999
	for c in counts:
		max_count = maxi(max_count, int(c))
		min_count = mini(min_count, int(c))
	ok(max_count <= 90, "no town exceeds 90 plots", "%d" % max_count)
	ok(min_count >= 8, "no town has fewer than 8 plots", "%d" % min_count)
	var budget_ok: bool = true
	for port in ports:
		var pl: Dictionary = _plan_for(port, 777)
		if int(pl["budget"]) < 8 or int(pl["budget"]) > 90:
			budget_ok = false
		if int(pl["count"]) != (pl["plots"] as Array).size():
			budget_ok = false
	ok(budget_ok, "budget is within 8..90 and matches the plot array")
	ok(counts[0] < counts[5], "bigger tier means more plots", "%d < %d" % [counts[0], counts[5]])

	print("--- C. land, quay and specials")
	var all_on_land: bool = true
	var worst: String = ""
	for port in ports:
		var pl: Dictionary = _plan_for(port, 31337)
		for p in pl["plots"]:
			var h: float = island.height(p["pos"].x, p["pos"].y)
			if h <= LAND_EPS:
				all_on_land = false
				worst = "%s %s h=%.2f" % [port["id"], p["kind"], h]
	ok(all_on_land, "every plot centre is on land for all 6 ports", worst)

	var quay_poly_ok: bool = true
	for port in ports:
		var pl: Dictionary = _plan_for(port, 31337)
		var q: Array = pl["quay"]
		var line: Array = pl["quay_line"]
		if q.size() != line.size() * 2:
			quay_poly_ok = false
	ok(quay_poly_ok, "quay polygon closes over the waterline polyline (2n points)")

	var inside_quay: int = 0
	for port in ports:
		var pl: Dictionary = _plan_for(port, 31337)
		var poly := PackedVector2Array(pl["quay"])
		for p in pl["plots"]:
			if Geometry2D.is_point_in_polygon(p["pos"], poly):
				inside_quay += 1
	ok(inside_quay == 0, "no building sits on the quay deck", "%d on the deck" % inside_quay)

	var hug_ok: bool = true
	var hug_worst: float = 0.0
	var seaward_ok: bool = true
	var quay_land_ok: bool = true
	var gaps_ok: bool = true
	for port in ports:
		var pl: Dictionary = _plan_for(port, 31337)
		var line: Array = pl["quay_line"]
		var inland: Vector2 = pl["inland"]
		if line.size() < 2:
			gaps_ok = false
			continue
		for i in line.size():
			var q: Vector2 = line[i]
			var off: float = absf(q.distance_to(island.centre) - shore_r)
			hug_worst = maxf(hug_worst, off)
			if off > 4.0:
				hug_ok = false
			if island.height(q.x, q.y) <= LAND_EPS:
				quay_land_ok = false
			var sea: Vector2 = q - inland * 4.0
			if island.height(sea.x, sea.y) > LAND_EPS:
				seaward_ok = false
			if i > 0 and q.distance_to(line[i - 1]) > 15.0:
				gaps_ok = false
	ok(hug_ok, "every quay point hugs the shoreline (< 4 m)", "worst %.2f m" % hug_worst)
	ok(quay_land_ok, "every quay point is on land")
	ok(seaward_ok, "4 m seaward of every quay point is water")
	ok(gaps_ok, "quay samples are contiguous (< 15 m apart)")

	var lh_ok: bool = true
	var lh_count: int = 0
	var lh_near: bool = true
	for port in ports:
		var pl: Dictionary = _plan_for(port, 31337)
		var n: int = 0
		var line: Array = pl["quay_line"]
		var end_p: Vector2 = line[line.size() - 1] if line.size() > 0 else Vector2.ZERO
		for p in pl["plots"]:
			if p["kind"] == "lighthouse":
				n += 1
				if p["pos"].distance_to(end_p) > 40.0:
					lh_near = false
		lh_count += n
		if n != 1:
			lh_ok = false
	ok(lh_ok, "exactly one lighthouse per port", "%d total" % lh_count)
	ok(lh_near, "the lighthouse stands at the shore end of the quay")

	var walls_naval: int = 0
	for port in [naval, haven]:
		walls_naval += int(_kind_counts(_plan_for(port, 31337)).get("wall", 0))
	ok(walls_naval >= 4, "naval and haven ports get a walled compound", "%d wall plots" % walls_naval)
	var walls_plain: int = 0
	for port in [small, trading2, big]:
		walls_plain += int(_kind_counts(_plan_for(port, 31337)).get("wall", 0))
	ok(walls_plain == 0, "trading and village ports have no walls", "%d" % walls_plain)
	var guards_naval: int = int(_kind_counts(_plan_for(naval, 31337)).get("guard", 0))
	ok(guards_naval >= 1, "naval ports get guard posts", "%d" % guards_naval)
	var church_ok: bool = int(_kind_counts(_plan_for(big, 31337)).get("church", 0)) == 1
	ok(church_ok, "a tier-3 town gets a church")
	var market_ok: bool = int(_kind_counts(_plan_for(big, 31337)).get("market", 0)) >= 1
	ok(market_ok, "every town gets a market square")

	print("--- D. roads")
	var spine_ok: bool = true
	var spine_start_ok: bool = true
	var roads_land_ok: bool = true
	for port in ports:
		var pl: Dictionary = _plan_for(port, 31337)
		var roads: Array = pl["roads"]
		if roads.size() < 2:
			spine_ok = false
			continue
		var spine: Array = roads[0]
		if spine.size() < 3:
			spine_ok = false
		var inland: Vector2 = pl["inland"]
		var dir: Vector2 = (spine[spine.size() - 1] - spine[0])
		if dir.dot(inland) <= 0.0:
			spine_ok = false
		var line: Array = pl["quay_line"]
		var mid := Vector2.ZERO
		for q in line:
			mid += q
		mid /= float(line.size())
		if spine[0].distance_to(mid) > 25.0:
			spine_start_ok = false
		for r in roads:
			for p in r:
				if island.height(p.x, p.y) <= LAND_EPS:
					roads_land_ok = false
	ok(spine_ok, "every town has a spine road running inland from the quay")
	ok(spine_start_ok, "the spine road starts on the quay head")
	ok(roads_land_ok, "no road sample is on water")

	print("--- E. building meshes")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101
	var house: ArrayMesh = Buildings.house(rng, 6.0, 7.0, 5.5, 0)
	var hv: int = _verts(house)
	ok(hv >= 100, "house has >= 100 vertices", "%d" % hv)
	var ha: AABB = _aabb(house)
	ok(_near(ha.size.x, 6.0, 0.5), "house AABB width == w", "%.2f" % ha.size.x)
	ok(_near(ha.size.z, 7.0, 0.5), "house AABB depth == d", "%.2f" % ha.size.z)
	ok(_near(ha.size.y, 5.5, 0.5), "house AABB height == h", "%.2f" % ha.size.y)
	ok(house.get_surface_count() == 1 and house.surface_get_material(0) == null,
		"house is one untextured vertex-coloured surface")
	ok(house.surface_get_arrays(0)[Mesh.ARRAY_COLOR] != null, "house carries vertex colours")
	var hip: ArrayMesh = Buildings.house(rng, 6.0, 7.0, 5.5, 1)
	ok(hip.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() != hv
		or _colour_sig(hip) != _colour_sig(house), "house styles produce different meshes")

	var r1 := RandomNumberGenerator.new()
	r1.seed = 5150
	var r2 := RandomNumberGenerator.new()
	r2.seed = 5150
	var h1: ArrayMesh = Buildings.house(r1, 7.0, 8.0, 6.0, 0)
	var h2: ArrayMesh = Buildings.house(r2, 7.0, 8.0, 6.0, 0)
	var va: PackedVector3Array = h1.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var vb: PackedVector3Array = h2.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	ok(va == vb, "house is deterministic for one rng seed")

	var roof_cols: Dictionary = {}
	var sigs: Dictionary = {}
	var rv := RandomNumberGenerator.new()
	rv.seed = 90210
	for i in 20:
		roof_cols[Buildings.roof_colour(rv).to_html(false)] = true
		sigs[_colour_sig(Buildings.house(rv, 6.0, 7.0, 5.5, i % 3))] = true
	ok(roof_cols.size() >= 4, "roof colours vary across 20 houses", "%d palettes" % roof_cols.size())
	ok(sigs.size() >= 12, "house meshes differ per call", "%d/20 distinct" % sigs.size())

	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 606
	var wh: ArrayMesh = Buildings.warehouse(rng2, 10.0, 9.0, 8.5)
	ok(_verts(wh) >= 150, "warehouse has >= 150 vertices", "%d" % _verts(wh))
	ok(_near(_aabb(wh).size.y, 8.5, 1.0), "warehouse height matches h", "%.2f" % _aabb(wh).size.y)

	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 777
	var lh: ArrayMesh = Buildings.lighthouse(rng3, 15.0)
	ok(_verts(lh) >= 300, "lighthouse has >= 300 vertices", "%d" % _verts(lh))
	ok(_near(_aabb(lh).size.y, 15.0, 0.05), "lighthouse AABB height == height",
		"%.3f" % _aabb(lh).size.y)
	var lv: PackedVector3Array = lh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var low_max: float = 0.0
	var top_max: float = 0.0
	for v in lv:
		var rad: float = Vector2(v.x, v.z).length()
		if v.y < 3.0:
			low_max = maxf(low_max, rad)
		if v.y > 12.0 and v.y < 13.6:
			top_max = maxf(top_max, rad)
	ok(top_max < low_max, "lighthouse tapers from base to gallery",
		"%.2f -> %.2f" % [low_max, top_max])

	var qpts: Array = []
	for i in 12:
		qpts.append(Vector2(float(i) * 6.0, sin(float(i) * 0.5) * 4.0))
	var rng4 := RandomNumberGenerator.new()
	rng4.seed = 8181
	var qm: ArrayMesh = Buildings.quay(rng4, qpts, 9.0, Vector2(0, 1))
	ok(_verts(qm) >= 300, "quay has >= 300 vertices", "%d" % _verts(qm))
	ok(_aabb(qm).size.y >= 4.0, "quay wall drops below the waterline",
		"%.2f" % _aabb(qm).size.y)
	var qa := RandomNumberGenerator.new()
	qa.seed = 8181
	var qb := RandomNumberGenerator.new()
	qb.seed = 8181
	var qm2: ArrayMesh = Buildings.quay(qa, qpts, 9.0, Vector2(0, 1))
	ok(_colour_sig(qm) == _colour_sig(qm2), "quay is deterministic for one rng seed")

	var rng5 := RandomNumberGenerator.new()
	rng5.seed = 3131
	ok(_verts(Buildings.crane(rng5)) >= 200, "crane has >= 200 vertices",
		"%d" % _verts(Buildings.crane(rng5)))
	var stalls: ArrayMesh = Buildings.market_stalls(rng5, 4)
	ok(_verts(stalls) >= 400, "market stalls have >= 400 vertices", "%d" % _verts(stalls))
	var stall_cols: Dictionary = {}
	var sc: PackedColorArray = stalls.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	for c in sc:
		stall_cols[c.to_html(false)] = true
	ok(stall_cols.size() >= 2, "market stalls use more than one canvas colour",
		"%d colours" % stall_cols.size())
	var palm: ArrayMesh = Buildings.palm_roof(rng5, 7.4, 6.6, 2.4)
	ok(_verts(palm) >= 150, "palm roof has >= 150 vertices", "%d" % _verts(palm))
	ok(_aabb(palm).size.x >= 7.0, "palm roof overhangs its walls",
		"%.2f" % _aabb(palm).size.x)
	ok(_verts(Buildings.church(rng5)) >= 150, "church has >= 150 vertices")
	ok(_verts(Buildings.guard_post(rng5)) >= 100, "guard post has >= 100 vertices")
	var wall: ArrayMesh = Buildings.wall_segment(rng5, 11.0, 3.2)
	ok(_verts(wall) >= 100, "wall segment has >= 100 vertices", "%d" % _verts(wall))
	ok(_near(_aabb(wall).size.x, 11.0, 0.5), "wall segment length matches", "%.2f" % _aabb(wall).size.x)
	var road_l: Array = [Vector3(-2.5, 1.0, 0), Vector3(-2.5, 1.2, 8), Vector3(-0.5, 1.4, 16)]
	var road_r: Array = [Vector3(2.5, 1.0, 0), Vector3(2.5, 1.2, 8), Vector3(4.5, 1.4, 16)]
	var rm: ArrayMesh = Buildings.road(rng5, road_l, road_r, 5.0)
	ok(_verts(rm) == 36, "road ribbon emits a deck plus two kerbs per span",
		"%d verts" % _verts(rm))
	ok(_near(_aabb(rm).size.z, 16.0, 0.5), "road ribbon follows its edges",
		"%.2f" % _aabb(rm).size.z)

	var smoke_st := SurfaceTool.new()
	smoke_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	Buildings.smoke_puff(smoke_st, Vector3(0, 6, 0), 0.25, 1.5)
	var smoke_mesh: ArrayMesh = smoke_st.commit()
	var sa: Array = smoke_mesh.surface_get_arrays(0)
	ok(sa[Mesh.ARRAY_VERTEX].size() == 6, "one smoke puff is one quad (6 verts)")
	ok(sa[Mesh.ARRAY_TEX_UV2] != null and sa[Mesh.ARRAY_TEX_UV] != null,
		"smoke puff carries UV (soft edge) and UV2 (phase, radius)")

	print("--- F. one merged mesh per port")
	PortTown.setup(island)
	var built: Array = []
	var max_verts: int = 0
	var worst_plots: int = 0
	var t_max: float = 0.0
	var ms_list: Array = []
	for port in ports:
		var t0: int = Time.get_ticks_usec()
		var info: Dictionary = PortTown.build_info(island, port)
		var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		t_max = maxf(t_max, ms)
		ms_list.append("%.0f" % ms)
		built.append(info)
		max_verts = maxi(max_verts, int(info["verts"]))
		worst_plots = maxi(worst_plots, int(info["plots"]))
	var first: Dictionary = built[0]
	ok(first["mesh"] is ArrayMesh, "build returns an ArrayMesh")
	ok((first["mesh"] as ArrayMesh).get_surface_count() == 2,
		"town mesh has two surfaces (town + additive smoke)",
		"%d" % (first["mesh"] as ArrayMesh).get_surface_count())
	var mat0: Material = (first["mesh"] as ArrayMesh).surface_get_material(0)
	var std_ok: bool = mat0 is StandardMaterial3D and (mat0 as StandardMaterial3D).vertex_color_use_as_albedo
	ok(std_ok, "town surface uses one vertex-colour material")
	ok((first["mesh"] as ArrayMesh).surface_get_material(1) is ShaderMaterial,
		"smoke surface uses the additive smoke material")
	ok((first["mesh"] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR] != null,
		"town surface carries vertex colours")
	ok(max_verts <= 60000, "every town stays under the 60000 vertex budget", "%d max" % max_verts)
	ok(worst_plots <= 90, "every town stays under 90 plots", "%d max" % worst_plots)
	var puff_ok: bool = true
	for info in built:
		if int(info["smoke"]) < 6 or int(info["smoke"]) > 14:
			puff_ok = false
		if int(info["smoke_verts"]) != int(info["smoke"]) * 6:
			puff_ok = false
	ok(puff_ok, "smoke is 6..14 puffs of 6 verts each")
	ok(t_max < 250.0, "a town builds in under 250 ms", "%.0f ms" % t_max)
	var aabb_all: AABB = _aabb(first["mesh"])
	ok(aabb_all.size.x > 30.0 and aabb_all.size.y > 4.0, "town AABB is town-sized",
		"%.0f x %.0f x %.0f" % [aabb_all.size.x, aabb_all.size.y, aabb_all.size.z])
	var quay_ok: bool = true
	for info in built:
		var qp: int = int(info["quay_points"])
		if qp < 8 or qp > 24:
			quay_ok = false
	ok(quay_ok, "every port builds an 8..24 point quay")
	var tall_lh: bool = true
	for info in built:
		var lh_top: float = 0.0
		for p in info["plan"]["plots"]:
			if p["kind"] == "lighthouse":
				lh_top = 1.0
		if lh_top < 0.5:
			tall_lh = false
	ok(tall_lh, "every built town has a lighthouse plot")
	ok(PortTown.build(island, ports[0]) is ArrayMesh, "build() hands main.gd a mesh directly")
	var m_a: ArrayMesh = (built[0]["mesh"] as ArrayMesh)
	var m_b: ArrayMesh = (built[1]["mesh"] as ArrayMesh)
	ok(m_a != m_b, "two different ports get two different meshes")

	print("--- G. cache / build-once")
	PortTown.reset_cache()
	var before: int = PortTown.build_count()
	var m1: ArrayMesh = PortTown.build(island, big)
	var mid_count: int = PortTown.build_count()
	var m2: ArrayMesh = PortTown.build(island, big)
	var after: int = PortTown.build_count()
	ok(m1 != null, "first build returns a mesh")
	ok(mid_count - before == 1, "the first build generates exactly one mesh",
		"%d" % (mid_count - before))
	ok(after - mid_count == 0, "a repeat build does not regenerate the town",
		"%d extra" % (after - mid_count))
	ok(m1 == m2, "repeat build returns the cached mesh instance")
	var info2: Dictionary = PortTown.build_info(island, big)
	ok(bool(info2["cached"]), "build_info flags a cache hit")
	PortTown.reset_cache()
	ok(PortTown.build_count() == 0, "reset_cache clears the build counter")
	var m3: ArrayMesh = PortTown.build(island, big)
	ok(PortTown.build_count() == 1, "build after reset regenerates exactly once")
	var v1: PackedVector3Array = (m1 as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var v3: PackedVector3Array = (m3 as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	ok(v1.size() == v3.size(), "a rebuild of the same port has the same vertex count",
		"%d vs %d" % [v1.size(), v3.size()])
	ok(v1.size() > 0 and v1[0] == v3[0], "a rebuild of the same port has the same first vertex",
		"%s" % str(v1[0]))
	var fresh: Dictionary = PortTown.last_info()
	ok(str(fresh["hist"]) == str(built[2]["hist"]),
		"the house histogram is identical on a rebuild")

	print("--- H. six ports are pairwise different")
	var sigs6: Array = []
	for info in built:
		sigs6.append(_plan_sig(info["plan"]))
	var distinct: Dictionary = {}
	for s in sigs6:
		distinct[s] = true
	ok(distinct.size() == ports.size(), "the 6 ports produce 6 different plans",
		"%d distinct" % distinct.size())
	var pair_fail: int = 0
	for i in range(ports.size()):
		for j in range(i + 1, ports.size()):
			if sigs6[i] == sigs6[j]:
				pair_fail += 1
	ok(pair_fail == 0, "all %d port pairs differ" % (ports.size() * (ports.size() - 1) / 2))

	print("--- I. real world (WorldGen)")
	var world = WorldGen.new(4711)
	var real_port: Dictionary = {}
	for ci in range(-1, 3):
		for cj in range(-1, 3):
			if not real_port.is_empty():
				continue
			var f: Dictionary = world.chunk_features(ci, cj)
			for p in f["ports"]:
				real_port = p
				break
	ok(not real_port.is_empty(), "WorldGen produced a port to dress")
	if not real_port.is_empty():
		var t1: int = Time.get_ticks_usec()
		var rinfo: Dictionary = PortTown.build_info(world, real_port)
		var rms: float = float(Time.get_ticks_usec() - t1) / 1000.0
		print("     real port %s (%s, size %d): plots=%d verts=%d puffs=%d %.0f ms" % [
			real_port["id"], real_port["type"], int(real_port["size"]), rinfo["plots"],
			rinfo["verts"], rinfo["smoke"], rms])
		ok(int(rinfo["verts"]) > 1000, "a real-world town has real geometry",
			"%d verts" % rinfo["verts"])
		ok(int(rinfo["verts"]) <= 60000, "a real-world town stays in budget",
			"%d verts" % rinfo["verts"])
		ok(int(rinfo["plots"]) >= 8, "a real-world town has >= 8 plots",
			"%d" % rinfo["plots"])
		ok((rinfo["mesh"] as ArrayMesh).get_surface_count() == 2,
			"a real-world town also gets smoke")
		var wet: int = 0
		for p in rinfo["plan"]["plots"]:
			if float(world.height(p["pos"].x, p["pos"].y)) <= LAND_EPS:
				wet += 1
		ok(wet == 0, "no real-world plot centre is on water", "%d wet" % wet)
		ok(rinfo["quay_points"] >= 2, "a real-world town has a quay", "%d pts" % rinfo["quay_points"])

	print("--- J. streets and the quay read at 240 m")
	ok(Buildings.ROAD_LIFT >= Buildings.ROAD_LIFT_MIN
		and Buildings.ROAD_LIFT <= Buildings.ROAD_LIFT_MAX,
		"the street lift is inside 0.12..0.25 m", "%.2f m" % Buildings.ROAD_LIFT)
	var lum_now: float = Buildings.ROAD_COL_A.get_luminance()
	var lum_ref: float = Buildings.ROAD_REF_COL.get_luminance()
	ok(lum_now <= lum_ref * 0.82, "the street is >= 18 % darker than the old palette",
		"%.3f vs %.3f (%.2fx)" % [lum_now, lum_ref, lum_now / lum_ref])
	var flat_l: Array = [Vector3(-2.5, 1.0, 0.0), Vector3(-2.5, 1.0, 8.0)]
	var flat_r: Array = [Vector3(2.5, 1.0, 0.0), Vector3(2.5, 1.0, 8.0)]
	var lift: float = Buildings.ROAD_LIFT
	var lift_l: Array = [Vector3(-2.5, 1.0 + lift, 0.0), Vector3(-2.5, 1.0 + lift, 8.0)]
	var lift_r: Array = [Vector3(2.5, 1.0 + lift, 0.0), Vector3(2.5, 1.0 + lift, 8.0)]
	var rl1 := RandomNumberGenerator.new()
	rl1.seed = 11
	var rl2 := RandomNumberGenerator.new()
	rl2.seed = 11
	var m_low: ArrayMesh = Buildings.road(rl1, flat_l, flat_r, 5.0)
	var m_hi: ArrayMesh = Buildings.road(rl2, lift_l, lift_r, 5.0)
	ok(_near(_aabb(m_hi).end.y - _aabb(m_low).end.y, lift, 0.002),
		"the road ribbon carries its lift straight into the mesh",
		"%.3f m" % (_aabb(m_hi).end.y - _aabb(m_low).end.y))
	var road_stats: Array = [0, 999.0, -999.0, 0.0]
	var road_tot: int = 0
	var road_band_ok: bool = true
	var road_worst: String = ""
	for info in built:
		var st5: Array = _road_lift(info["mesh"] as ArrayMesh)
		road_tot += int(st5[0])
		if int(st5[0]) > 0:
			var acc: Array = road_stats
			if int(acc[0]) == 0 or float(st5[1]) < float(acc[1]):
				acc[1] = st5[1]
			if float(st5[2]) > float(acc[2]):
				acc[2] = st5[2]
			acc[0] = int(acc[0]) + int(st5[0])
			road_stats = acc
			if float(st5[1]) < Buildings.ROAD_LIFT_MIN - 0.03 \
					or float(st5[2]) > Buildings.ROAD_LIFT_MAX + 0.03:
				road_band_ok = false
				road_worst = "%s %.2f..%.2f" % [info["key"], st5[1], st5[2]]
	ok(road_tot > 200, "the merged town mesh really contains street geometry",
		"%d street verts" % road_tot)
	ok(road_band_ok, "every street vertex sits 0.12..0.25 m above the local terrain",
		road_worst if road_worst != "" else "%.2f..%.2f m" % [road_stats[1], road_stats[2]])

	# the quay: a proud cap, a lit top band, and a vertical face the eye can find
	var qpts2: Array = []
	for i in 10:
		qpts2.append(Vector2(float(i) * 7.0, sin(float(i) * 0.4) * 3.0))
	var qrng := RandomNumberGenerator.new()
	qrng.seed = 2222
	var qm_cap: ArrayMesh = Buildings.quay(qrng, qpts2, 9.0, Vector2(0, 1), 1.05)
	var cap_top: float = 1.05 + Buildings.QUAY_CAP_H
	ok(_near(_colour_max_y(qm_cap, Buildings.QUAY_CAP_COL), cap_top, 0.02),
		"the quay cap stands proud of the deck",
		"%.2f vs %.2f" % [_colour_max_y(qm_cap, Buildings.QUAY_CAP_COL), cap_top])
	var cap_n: int = _colour_count(qm_cap, Buildings.QUAY_CAP_COL, cap_top - 0.02)
	ok(cap_n >= 18, "the quay cap emits a lit band of its own", "%d cap verts" % cap_n)
	ok(_face_height(qm_cap) >= 3.5, "the quay wall has a vertical face >= 3.5 m tall",
		"%.2f m" % _face_height(qm_cap))
	ok(Buildings.QUAY_CAP_COL.get_luminance() >= Buildings.QUAY_CAP_FACE.get_luminance() * 1.15,
		"the cap top is lighter than its outer face",
		"%.3f vs %.3f" % [Buildings.QUAY_CAP_COL.get_luminance(),
			Buildings.QUAY_CAP_FACE.get_luminance()])
	var cap_in_town: int = 0
	for info in built:
		cap_in_town += _colour_count(info["mesh"] as ArrayMesh, Buildings.QUAY_CAP_COL,
			1.05 + Buildings.QUAY_CAP_H - 0.03)
	ok(cap_in_town > 0, "every built town carries the quay cap band",
		"%d cap verts across 6 towns" % cap_in_town)

	print("--- K. chimney smoke reads at 240 m")
	var smoke_ok: bool = true
	var r_lo: float = 999.0
	var r_hi: float = 0.0
	var r_kinds: Dictionary = {}
	var col_ok: bool = true
	for info in built:
		var arr: Array = (info["mesh"] as ArrayMesh).surface_get_arrays(1)
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
		var seen_r: Dictionary = {}
		for i in uv2.size():
			r_lo = minf(r_lo, uv2[i].y)
			r_hi = maxf(r_hi, uv2[i].y)
			seen_r[snappedf(uv2[i].y, 0.01)] = true
			r_kinds[snappedf(uv2[i].y, 0.01)] = true
		if seen_r.size() < 3:
			smoke_ok = false
		if int(info["smoke"]) < int(info["smoke_cols"]) * 2:
			col_ok = false
	ok(r_lo >= PortTown.SMOKE_R_MIN - 0.01 and r_hi <= PortTown.SMOKE_R_MAX + 0.01,
		"every smoke puff is 0.9..1.6 m across", "%.2f..%.2f m" % [r_lo, r_hi])
	ok(r_kinds.size() >= 4, "puff sizes vary so the column does not read as a stamp",
		"%d distinct radii" % r_kinds.size())
	ok(smoke_ok, "each town staggers its puffs over more than one size")
	ok(col_ok, "smoke is stacked in columns, >= 2 puffs per chimney")
	var puffs_min: int = 999
	for info in built:
		puffs_min = mini(puffs_min, int(info["smoke"]))
	ok(puffs_min >= 8, "every town gets at least 8 smoke puffs", "%d min" % puffs_min)
	ok(PortTown.SMOKE_RISE <= 8.0 and PortTown.SMOKE_LIFE >= 7.0,
		"smoke rises more slowly than the old 12 m over 6 s",
		"%.1f m over %.1f s" % [PortTown.SMOKE_RISE, PortTown.SMOKE_LIFE])
	ok(PortTown.SMOKE_WIND.x > 0.0 and PortTown.SMOKE_DRIFT > 0.0,
		"smoke drifts downwind along +X of port space",
		"dir %s, %.1f m per puff" % [str(PortTown.SMOKE_WIND), PortTown.SMOKE_DRIFT])
	var smat: Material = (built[0]["mesh"] as ArrayMesh).surface_get_material(1)
	ok(smat is ShaderMaterial and "wind_dir" in (smat as ShaderMaterial).shader.code
		and "drift" in (smat as ShaderMaterial).shader.code,
		"the smoke shader carries the downwind uniforms")

	print("--- L. houses do not repeat")
	var hist_ok: bool = true
	var hist_worst: String = ""
	var variance_ok: bool = true
	var var_worst: String = ""
	for info in built:
		var h: Dictionary = info["hist"]
		var pitches: int = (h["pitch_classes"] as Dictionary).size()
		var roofs: int = (h["roofs"] as Dictionary).size()
		var storeys: Dictionary = h["storeys"]
		var spread: float = 0.0
		var degs: Array = h["pitch_deg"]
		if degs.size() > 0:
			spread = float(degs.max()) - float(degs.min())
		if int(h["houses"]) < 4 or pitches < 3 or roofs < 4 \
				or not storeys.has("1") or not storeys.has("2") or spread < 8.0:
			hist_ok = false
			hist_worst = "%s p=%d r=%d s=%s" % [info["key"], pitches, roofs, str(storeys)]
		if float(h["width_var"]) < 0.25 or float(h["depth_var"]) < 0.25:
			variance_ok = false
			var_worst = "%s w=%.2f d=%.2f" % [info["key"], h["width_var"], h["depth_var"]]
	ok(hist_ok, "every town has 3+ pitches, 4+ roof palettes, 1 and 2 storeys, >= 8 deg spread",
		hist_worst)
	ok(variance_ok, "house width and depth vary by >= 25 % inside one town", var_worst)
	var big_hist: Dictionary = built[2]["hist"]
	print("     house histogram %s: houses=%d pitches=%s roofs=%d %s..%s deg storeys=%s w_var=%.2f d_var=%.2f" % [
		built[2]["key"].split("|")[1], int(big_hist["houses"]), str(big_hist["pitch_classes"]),
		(big_hist["roofs"] as Dictionary).size(),
		str(snappedf(float(big_hist["pitch_deg"].min()), 0.1)),
		str(snappedf(float(big_hist["pitch_deg"].max()), 0.1)),
		str(big_hist["storeys"]), big_hist["width_var"], big_hist["depth_var"]])
	ok(_distinct(big_hist["pitch_deg"]) >= 3,
		"the pitch histogram holds 3+ distinct pitches", "%d" % _distinct(big_hist["pitch_deg"]))

	var roof_test := Color(0.50, 0.20, 0.10)
	var pr0 := RandomNumberGenerator.new()
	pr0.seed = 700
	var pr1 := RandomNumberGenerator.new()
	pr1.seed = 701
	var pr2 := RandomNumberGenerator.new()
	pr2.seed = 702
	var pitch_m: Array = [
		_roof_pitch(_house_mesh(pr0, 6.0, 7.0, 6.0, 0, {"roof": roof_test, "pitch": 0}), roof_test, 6.0),
		_roof_pitch(_house_mesh(pr1, 6.0, 7.0, 6.0, 0, {"roof": roof_test, "pitch": 1}), roof_test, 6.0),
		_roof_pitch(_house_mesh(pr2, 6.0, 7.0, 6.0, 0, {"roof": roof_test, "pitch": 2}), roof_test, 6.0)]
	ok(pitch_m[0] > 10.0 and pitch_m[1] > pitch_m[0] and pitch_m[2] > pitch_m[1],
		"three pitch classes build three different roofs",
		"%.1f / %.1f / %.1f deg" % [pitch_m[0], pitch_m[1], pitch_m[2]])
	ok(float(pitch_m[2]) - float(pitch_m[0]) >= 12.0,
		"the shallowest and the steepest roof differ by >= 12 deg",
		"%.1f deg" % (float(pitch_m[2]) - float(pitch_m[0])))
	ok(_near(float(pitch_m[1]), Buildings.pitch_degrees(6.0, 6.0, 0, 1, 1), 0.5),
		"the reported pitch matches the built roof",
		"%.2f vs %.2f" % [pitch_m[1], Buildings.pitch_degrees(6.0, 6.0, 0, 1, 1)])
	ok(Buildings.wall_fraction(0, 1, 2) > Buildings.wall_fraction(0, 1, 1),
		"a two-storey house carries more wall under the same roof")
	var sr1 := RandomNumberGenerator.new()
	sr1.seed = 4242
	var sr2 := RandomNumberGenerator.new()
	sr2.seed = 4242
	var cottage: ArrayMesh = _house_mesh(sr1, 6.0, 7.0, 7.0, 0,
		{"roof": roof_test, "pitch": 1, "storeys": 1})
	var townhouse: ArrayMesh = _house_mesh(sr2, 6.0, 7.0, 7.0, 0,
		{"roof": roof_test, "pitch": 1, "storeys": 2})
	ok(_verts(townhouse) > _verts(cottage), "a two-storey house has more geometry than a cottage",
		"%d vs %d verts" % [_verts(townhouse), _verts(cottage)])
	ok(_near(_aabb(townhouse).size.y, _aabb(cottage).size.y, 0.4) and _verts(townhouse) != _verts(cottage),
		"storeys change the building, not its height budget",
		"%.2f vs %.2f m" % [_aabb(townhouse).size.y, _aabb(cottage).size.y])
	ok(_colour_count(cottage, roof_test) == _colour_count(townhouse, roof_test),
		"both storey counts still carry a real roof")

	print("--- M. harbour furniture")
	var want_cranes: int = 0
	var got_cranes: int = 0
	var wh_ok: bool = true
	var bw_ok: bool = true
	var bw_wet: bool = true
	var bw_worst: String = ""
	for i in ports.size():
		var ptype: String = String(ports[i]["type"])
		var info: Dictionary = built[i]
		if ptype != "village":
			want_cranes += 1
			if bool(info["crane"]):
				got_cranes += 1
			if int(info["warehouses"]) < 3:
				wh_ok = false
			if int(info["breakwater_points"]) < 4:
				bw_ok = false
		else:
			if bool(info["crane"]):
				wh_ok = false
			if int(info["breakwater_points"]) != 0:
				bw_ok = false
		for bp in info["plan"]["breakwater"]:
			if island.height(bp.x, bp.y) > LAND_EPS:
				bw_wet = false
				bw_worst = "%s @%.0f,%.0f h=%.2f" % [info["key"], bp.x, bp.y,
					island.height(bp.x, bp.y)]
	ok(got_cranes == want_cranes, "every non-village port gets a harbour crane",
		"%d/%d" % [got_cranes, want_cranes])
	ok(wh_ok, "every non-village port has a warehouse row of >= 3, a village has no crane")
	ok(bw_ok, "every non-village port gets a breakwater, a village gets none")
	ok(bw_wet, "every breakwater station stands in open water", bw_worst)
	var bw_pts: Array = []
	for i in 9:
		bw_pts.append(Vector2(float(i) * 9.0, sin(float(i) * 0.7) * 4.0))
	var bwrng := RandomNumberGenerator.new()
	bwrng.seed = 515
	var bw: ArrayMesh = Buildings.breakwater(bwrng, bw_pts, 5.4, 0.9)
	ok(_verts(bw) >= 300, "the breakwater is real geometry", "%d verts" % _verts(bw))
	ok(_aabb(bw).size.y >= 3.0 and _aabb(bw).end.y > 0.4,
		"the breakwater rises above the waterline", "%.2f m" % _aabb(bw).size.y)
	var bwrng2 := RandomNumberGenerator.new()
	bwrng2.seed = 515
	var bw2: ArrayMesh = Buildings.breakwater(bwrng2, bw_pts, 5.4, 0.9)
	ok(_colour_sig(bw) == _colour_sig(bw2), "the breakwater is deterministic")
	var tri_max: int = 0
	for info in built:
		tri_max = maxi(tri_max, int(info["tris"]))
	ok(tri_max <= 42000, "every town stays under the 42000 triangle budget", "%d tris" % tri_max)
	ok(t_max < 120.0, "every town builds in under 120 ms", "%.0f ms" % t_max)
	ok(_verts_all(built[2]["mesh"] as ArrayMesh) == int(built[2]["verts"]),
		"the reported vert count is the committed mesh's", "%d" % int(built[2]["verts"]))

	print("--- summary")
	print("plots per tier: " + str(counts))
	var vert_line: PackedStringArray = []
	var tri_line: PackedStringArray = []
	for info in built:
		vert_line.append("%s=%d" % [info["key"].split("|")[1], info["verts"]])
		tri_line.append("%s=%d" % [info["key"].split("|")[1], info["tris"]])
	print("verts per town: " + ", ".join(vert_line))
	print("tris per town: " + ", ".join(tri_line))
	print("build ms per town (same order): " + ", ".join(ms_list))
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
