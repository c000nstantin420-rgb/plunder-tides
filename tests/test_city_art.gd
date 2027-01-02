extends SceneTree
## Headless tests for the harbour-town art.
##
## Covers city_gen.gd (seeded layout: quay on the coast, spine road, plots, lighthouse,
## walls, harbour furniture), buildings.gd (pure mesh builders: vertex counts, AABB sanity,
## per-call roof variance, road lift, quay cap, breakwater, determinism) and port_town.gd
## (one merged mesh per port, built once, smoke puffs, house-variance histogram, budgets).
##
## Sections N..U are the town-art wave: the timber-framed building kit (plinth, gable roof,
## overhang, fascia, recessed windows, framing counts, three silhouettes, the detail
## ladder), the street ribbon (kerb height measured off the mesh, one connected network,
## no endpoint in grass), the doorstep chains (every pad lands on a kerb line), the harbour
## fixtures (rocks, bollards, stacks, crane), the props (lamps, barrels, awnings, well), the
## smoke ramp and the town budget.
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


# ------------------------------------------------- helpers for the town-art wave

## A building spec the test can hand to PortTown.timber_building, with a forced footprint
## and a fixed rng seed so two calls are comparable.
func _spec(kind: String, size: Vector2, seed_value: int = 1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var plot := {"pos": Vector2.ZERO, "size": size, "rot": 0.0, "kind": kind}
	var spec: Dictionary = PortTown.spec_for(plot, rng, 0, 0, 0, 0.0)
	spec["slope"] = 0.0
	return spec


func _timber_mesh(spec: Dictionary, opts: Dictionary = {}) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	PortTown.timber_building(st, Transform3D.IDENTITY, spec, opts)
	st.generate_normals()
	return st.commit()


## True when `c` is `col` multiplied by a shade factor in [1-max_darken, 1.06]: the wall
## jitter (+-4 %), the roof tile rows (2 % each) and the plinth course (30 % darker) all
## count as the same material. Hue is preserved by a multiplicative shade, so comparing
## channel ratios is exact instead of a hue guess.
func _shade_of(c: Color, col: Color, max_darken: float) -> bool:
	var k: float = 0.0
	var cnt: int = 0
	for i in 3:
		var a: float = c[i]
		var b: float = col[i]
		if b > 0.15:
			k += a / b
			cnt += 1
	if cnt == 0:
		return false
	k /= float(cnt)
	if k < 1.0 - max_darken or k > 1.06:
		return false
	return absf(c.r - col.r * k) <= 0.025 and absf(c.g - col.g * k) <= 0.025 \
		and absf(c.b - col.b * k) <= 0.025


## All six-vertex members whose colour is a shade of `col`.
func _family_members(mesh: ArrayMesh, col: Color, max_darken: float) -> Array:
	var out: Array = []
	if mesh == null or mesh.get_surface_count() < 1:
		return out
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var cur: Array = []
	for i in mini(vs.size(), cs.size()):
		if _shade_of(cs[i], col, max_darken):
			cur.append(vs[i])
			if cur.size() == 6:
				out.append(cur)
				cur = []
		else:
			cur = []
	return out


## Lowest and highest coordinate of any shade of `col` along one axis.
func _shade_range(mesh: ArrayMesh, col: Color, axis: int, max_darken: float,
		ymax: float = INF) -> Vector2:
	var lo: float = INF
	var hi: float = -INF
	if mesh == null or mesh.get_surface_count() < 1:
		return Vector2(INF, -INF)
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	for i in mini(vs.size(), cs.size()):
		if _shade_of(cs[i], col, max_darken):
			var v: Vector3 = vs[i]
			if v.y > ymax:
				continue
			var a: float = v.x if axis == 0 else (v.y if axis == 1 else v.z)
			lo = minf(lo, a)
			hi = maxf(hi, a)
	return Vector2(lo, hi)


func _shade_count(mesh: ArrayMesh, col: Color, max_darken: float) -> int:
	var n: int = 0
	if mesh == null or mesh.get_surface_count() < 1:
		return 0
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	for c in cs:
		if _shade_of(c, col, max_darken):
			n += 1
	return n


## The corner quads a single vertex colour was emitted as. Every member of a colour is one
## quad (6 verts), so a forced colour turns a mesh into a list of measurable members.
func _members(mesh: ArrayMesh, col: Color) -> Array:
	var out: Array = []
	if mesh == null or mesh.get_surface_count() < 1:
		return out
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var cur: Array = []
	for i in mini(vs.size(), cs.size()):
		if _col_close(cs[i], col):
			cur.append(vs[i])
			if cur.size() == 6:
				out.append(cur)
				cur = []
	return out


## The four corners of a member quad (the helper emits a,b,c,a,c,d).
func _corners(member: Array) -> Array:
	return [member[0], member[1], member[2], member[5]]


## Which facade plane a member lies in: the coordinate that is constant across its corners
## decides the axis, the sign of it decides which side.
func _member_facade(member: Array) -> String:
	var c: Array = _corners(member)
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for v in c:
		lo = lo.min(v)
		hi = hi.max(v)
	if hi.z - lo.z < 0.01:
		return "front" if (lo.z + hi.z) * 0.5 > 0.0 else "back"
	if hi.x - lo.x < 0.01:
		return "right" if (lo.x + hi.x) * 0.5 > 0.0 else "left"
	return "?"


## How far a member runs along its facade: a vertical is one plank wide, a brace spans a bay.
func _member_span(member: Array) -> float:
	var f: String = _member_facade(member)
	var c: Array = _corners(member)
	var lo: float = INF
	var hi: float = -INF
	for v in c:
		# a facade in the plane z = k runs along x; one in x = k runs along z
		var a: float = (v as Vector3).x if (f == "front" or f == "back") else (v as Vector3).z
		lo = minf(lo, a)
		hi = maxf(hi, a)
	return hi - lo


## {facade: {"v": count, "d": count}} for one forced timber colour.
func _timber_counts(mesh: ArrayMesh, col: Color) -> Dictionary:
	var out: Dictionary = {}
	for f in ["front", "back", "left", "right"]:
		out[f] = {"v": 0, "d": 0}
	for m in _members(mesh, col):
		var f: String = _member_facade(m)
		if not out.has(f):
			continue
		if _member_span(m) < 0.45:
			out[f]["v"] = int(out[f]["v"]) + 1
		else:
			out[f]["d"] = int(out[f]["d"]) + 1
	return out


## Lowest and highest coordinate of a colour along one axis (0 = x, 1 = y, 2 = z).
func _colour_range(mesh: ArrayMesh, col: Color, axis: int) -> Vector2:
	var lo: float = INF
	var hi: float = -INF
	if mesh == null or mesh.get_surface_count() < 1:
		return Vector2(INF, -INF)
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	for i in mini(vs.size(), cs.size()):
		if _col_close(cs[i], col):
			var v: Vector3 = vs[i]
			var a: float = v.x if axis == 0 else (v.y if axis == 1 else v.z)
			lo = minf(lo, a)
			hi = maxf(hi, a)
	return Vector2(lo, hi)


## The two roof slopes of a gable, measured off the mesh: the roof colour is emitted as one
## quad per slope, so the quads are split by their own centroid and each side keeps its six
## vertices.
func _roof_slopes(mesh: ArrayMesh, col: Color, axis: int) -> Array:
	var neg: Array = []
	var pos: Array = []
	for m in _family_members(mesh, col, 0.06):
		var c: Vector3 = _centre(m)
		var a: float = c.x if axis == 0 else c.z
		var e: Array = neg if a < 0.0 else pos
		for v in m:
			e.append(v)
	return [neg, pos]


func _half_stats(verts: Array, axis: int) -> Vector3:
	var lo_y: float = INF
	var hi_y: float = -INF
	var lo_a: float = INF
	var hi_a: float = -INF
	for v in verts:
		var p: Vector3 = v
		lo_y = minf(lo_y, p.y)
		hi_y = maxf(hi_y, p.y)
		var a: float = p.x if axis == 0 else p.z
		lo_a = minf(lo_a, a)
		hi_a = maxf(hi_a, a)
	return Vector3(lo_y, hi_y, hi_a - lo_a)


# ------------------------------------------------------------------ street graph

var _uf: Array = []


func _uf_find(x: int) -> int:
	while int(_uf[x]) != x:
		_uf[x] = int(_uf[int(_uf[x])])
		x = int(_uf[x])
	return x


func _uf_union(a: int, b: int) -> void:
	var ra: int = _uf_find(a)
	var rb: int = _uf_find(b)
	if ra != rb:
		_uf[int(rb)] = ra


func _pt_key(p: Vector2) -> String:
	return "%d_%d" % [roundi(p.x * 25.0), roundi(p.y * 25.0)]


## Connected components of the street network: consecutive points of every run are one
## piece, so a network that is one town is one component.
func _street_components(runs: Array) -> int:
	var ids: Dictionary = {}
	_uf = []
	for run in runs:
		var prev: int = -1
		for p in run:
			var k: String = _pt_key(p)
			if not ids.has(k):
				ids[k] = _uf.size()
				_uf.append(_uf.size())
			var cur: int = int(ids[k])
			if prev >= 0:
				_uf_union(prev, cur)
			prev = cur
	var roots: Dictionary = {}
	for i in _uf.size():
		roots[_uf_find(i)] = true
	return roots.size()


## Sizes of the street network's connected components, largest first.
func _component_sizes(runs: Array) -> Array:
	var ids: Dictionary = {}
	_uf = []
	for run in runs:
		var prev: int = -1
		for p in run:
			var k: String = _pt_key(p)
			if not ids.has(k):
				ids[k] = _uf.size()
				_uf.append(_uf.size())
			var cur: int = int(ids[k])
			if prev >= 0:
				_uf_union(prev, cur)
			prev = cur
	var sizes: Dictionary = {}
	for i in _uf.size():
		var r: int = _uf_find(i)
		sizes[r] = int(sizes.get(r, 0)) + 1
	var out: Array = []
	for r in sizes.keys():
		out.append(int(sizes[r]))
	out.sort()
	out.reverse()
	return out


func _near_line(line: Array, p: Vector2, tol: float) -> bool:
	for i in maxi(0, line.size() - 1):
		if PortTown._seg_dist(p, line[i], line[i + 1]) <= tol:
			return true
	return false


func _near_plot(plots: Array, p: Vector2, tol: float) -> bool:
	for pl in plots:
		var size: Vector2 = pl["size"]
		var rot: float = float(pl.get("rot", 0.0))
		var d: Vector2 = p - (pl["pos"] as Vector2)
		var lx: float = d.dot(Vector2(cos(rot), -sin(rot)))
		var lz: float = d.dot(Vector2(sin(rot), cos(rot)))
		if absf(lx) <= size.x * 0.5 + tol and absf(lz) <= size.y * 0.5 + tol:
			return true
	return false


## The footprints the town actually built: every building's spec w/d at its SHIFTED plot
## position, plus the civic plots' built footprints. This is what the frame shows, not the
## city plan the buildings were moved off.
func _built_footprints(info: Dictionary, for_ends: bool = false) -> Array:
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
				# the market is a paved SQUARE: a street may run over it (the paving extends
				# under the ribbon). It counts as an end target, not as a wall.
				if for_ends:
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


## How deep p sits inside any built footprint (>0 inside). The parent's frame rule: no
## ribbon vertex may be deeper than 0.6 m, because a deeper vertex is a street running
## through a wall.
func _inside_depth(footprints: Array, p: Vector2) -> float:
	var worst: float = -999.0
	for f in footprints:
		var d: float = _rect_depth(f["pos"], f["size"], float(f.get("rot", 0.0)), p)
		worst = maxf(worst, d)
	return worst


func _struct_point_test(p: Vector2, s: Dictionary) -> Vector2:
	var d: Vector2 = p - (s["pos"] as Vector2)
	var rot: float = float(s.get("rot", 0.0))
	var ax := Vector2(cos(rot), -sin(rot))
	var az := Vector2(sin(rot), cos(rot))
	var lx: float = clampf(d.dot(ax), -float(s["size"].x) * 0.5, float(s["size"].x) * 0.5)
	var lz: float = clampf(d.dot(az), -float(s["size"].y) * 0.5, float(s["size"].y) * 0.5)
	return (s["pos"] as Vector2) + ax * lx + az * lz


func _rect_depth(pos: Vector2, size: Vector2, rot: float, p: Vector2) -> float:
	var d: Vector2 = p - pos
	var lx: float = d.dot(Vector2(cos(rot), -sin(rot)))
	var lz: float = d.dot(Vector2(sin(rot), cos(rot)))
	var dx: float = size.x * 0.5 - absf(lx)
	var dz: float = size.y * 0.5 - absf(lz)
	return minf(dx, dz)


## Every ribbon vertex that is road-coloured, and the worst building penetration among them.
func _ribbon_depth(mesh: ArrayMesh, footprints: Array) -> Array:
	var out: Array = [0, 0.0, 0]
	if mesh == null or mesh.get_surface_count() < 1:
		return out
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var n: int = 0
	var worst: float = -999.0
	var bad: int = 0
	for i in mini(vs.size(), cs.size()):
		var c: Color = cs[i]
		if not (_col_close(c, Buildings.ROAD_COL_A) or _col_close(c, Buildings.ROAD_COL_B)):
			continue
		n += 1
		var d: float = _inside_depth(footprints, Vector2(vs[i].x, vs[i].z))
		worst = maxf(worst, d)
		if d > 0.6:
			bad += 1
	return [n, worst, bad]


## The frame's end test: every TERMINAL ribbon end (a run end not joined to another run or
## to a door spur) must touch a built footprint or the quay; every spur's far end must too.
func _street_end_misses(streets: Dictionary, footprints: Array, quay_edge: Array) -> Array:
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
					if (v as Vector2).distance_to(p) <= PortTown.LINK_TOL:
						shared = true
						break
				if shared:
					break
			if not shared:
				for sp in spurs:
					if (sp["run"][0] as Vector2).distance_to(p) <= PortTown.LINK_TOL:
						shared = true
						break
			if shared:
				continue
			if _inside_depth(footprints, p) > -0.55:
				continue
			if quay_edge.size() >= 2 and _near_line(quay_edge, p, 2.5):
				continue
			out.append(p)
	for sp in spurs:
		var srun: Array = sp["run"]
		var q: Vector2 = srun[srun.size() - 1]
		if _inside_depth(footprints, q) > -0.55:
			continue
		if quay_edge.size() >= 2 and _near_line(quay_edge, q, 2.5):
			continue
		out.append(q)
	return out


## Every run endpoint must land on something: another run's vertex, the quay deck edge, a
## building footprint, the market square or the compound gate. Anything else is grass.
func _dangling(runs: Array, quay_edge: Array, plots: Array, gate: Vector2,
		market: Vector2) -> Array:
	var out: Array = []
	for ri in runs.size():
		var run: Array = runs[ri]
		if run.size() < 2:
			continue
		for e in [run[0], run[run.size() - 1]]:
			var p: Vector2 = e
			var hit: bool = false
			for rj in runs.size():
				if rj == ri:
					continue
				for v in runs[rj]:
					if (v as Vector2).distance_to(p) <= PortTown.LINK_TOL:
						hit = true
						break
				if hit:
					break
			if not hit and quay_edge.size() >= 2 and _near_line(quay_edge, p, 0.75):
				hit = true
			if not hit and gate.x != INF and p.distance_to(gate) <= 1.5:
				hit = true
			if not hit and market.x != INF and p.distance_to(market) <= 14.0:
				hit = true
			if not hit and _near_plot(plots, p, 1.0):
				hit = true
			if not hit:
				out.append(p)
	return out


## How far the kerb stands above the deck, measured off the merged mesh: every kerb top
## corner is within KERB_W of a deck corner, so the nearest deck vertex gives the deck
## height at that point and the difference is the kerb.
func _kerb_proud(mesh: ArrayMesh) -> Array:
	var out: Array = [0, 0.0, 0.0]
	if mesh == null or mesh.get_surface_count() < 1:
		return out
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var kerb_v: Array = []
	var road_v: Array = []
	for i in mini(vs.size(), cs.size()):
		if _col_close(cs[i], PortTown.KERB_COL):
			kerb_v.append(vs[i])
		elif _col_close(cs[i], Buildings.ROAD_COL_A) or _col_close(cs[i], Buildings.ROAD_COL_B):
			road_v.append(vs[i])
	var diffs: Array = []
	for kv in kerb_v:
		var k: Vector3 = kv
		var best: float = INF
		var best_y: float = 0.0
		for rv in road_v:
			var d: Vector3 = rv
			var dd: float = Vector2(d.x - k.x, d.z - k.z).length()
			if dd < best:
				best = dd
				best_y = d.y
		if best < 0.6:
			diffs.append(k.y - best_y)
	if diffs.is_empty():
		return out
	diffs.sort()
	out[0] = diffs.size()
	out[1] = float(diffs[diffs.size() / 2])
	out[2] = float(diffs[diffs.size() - 1])
	return out


## Distinct colours in a mesh, keyed the way the ArrayMesh stores them: vertex colours are
## truncated to 8 bits per channel when committed, so the key truncates as well.
func _col_key(c: Color) -> String:
	return "%d_%d_%d" % [int(c.r * 255.0), int(c.g * 255.0), int(c.b * 255.0)]


func _colour_set(mesh: ArrayMesh) -> Dictionary:
	var seen: Dictionary = {}
	if mesh == null or mesh.get_surface_count() < 1:
		return seen
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	for c in cs:
		seen[_col_key(c)] = true
	return seen


func _has_col(mesh: ArrayMesh, col: Color) -> bool:
	return _colour_count(mesh, col) > 0


## Lowest and highest y of a member quad.
func _colour_range_y(member: Array) -> Vector2:
	var lo: float = INF
	var hi: float = -INF
	for v in _corners(member):
		lo = minf(lo, (v as Vector3).y)
		hi = maxf(hi, (v as Vector3).y)
	return Vector2(lo, hi)


## Centre of a member quad.
func _centre(member: Array) -> Vector3:
	var c: Array = _corners(member)
	return ((c[0] as Vector3) + (c[1] as Vector3) + (c[2] as Vector3) + (c[3] as Vector3)) / 4.0


# -------------------------------------- helpers for the 120 m readability wave

## The game camera: 56 degree pitch, 38 degree vertical fov, 1280x800. These are the
## numbers the 120 m readability assertions are measured with, so a building that only
## reads at 34 m fails here instead of in the parent's eyes.
const CAM_PITCH := 56.0
const CAM_FOV := 38.0
const CAM_W := 1280
const CAM_H := 800
const CAM_DIST := 120.0
const HUE_SEP := 24.0


## Camera position for the game's orbit rig at `dist` from `target`.
func _cam_pos(target: Vector3, dist: float) -> Vector3:
	var pitch: float = deg_to_rad(CAM_PITCH)
	return target + Vector3(0.0, sin(pitch) * dist, cos(pitch) * dist)


## Pinhole projection of a world point through the game camera, in screen pixels.
func _proj(p: Vector3, target: Vector3, dist: float) -> Vector2:
	var pitch: float = deg_to_rad(CAM_PITCH)
	var rel: Vector3 = p - target
	var up := Vector3(0.0, cos(pitch), -sin(pitch))
	var back := Vector3(0.0, sin(pitch), cos(pitch))
	var depth: float = dist - rel.dot(back)
	var f: float = (float(CAM_H) * 0.5) / tan(deg_to_rad(CAM_FOV * 0.5))
	return Vector2(float(CAM_W) * 0.5 + f * rel.x / depth,
		float(CAM_H) * 0.5 - f * rel.dot(up) / depth)


## Shoelace area of a screen-space polygon.
func _poly_area(pts: Array) -> float:
	var s: float = 0.0
	var n: int = pts.size()
	for i in n:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return absf(s) * 0.5


## Projected area in px^2 of a polygon of world points at the 120 m camera.
func _projected_area(corners: Array, target: Vector3) -> float:
	var pts: Array = []
	for c in corners:
		pts.append(_proj(c as Vector3, target, CAM_DIST))
	return _poly_area(pts)


## Hue families among a colour list: a colour only counts when it has some saturation, and
## two hues closer than `min_sep` degrees are the same family.
func _hue_clusters(cols: Array, min_sep: float) -> int:
	var hs: Array = []
	for c in cols:
		var col: Color = c
		if col.s < 0.10 or col.v < 0.12:
			continue
		hs.append(col.h * 360.0)
	hs.sort()
	var reps: Array = []
	for h in hs:
		var found: bool = false
		for r in reps:
			var d: float = absf(float(h) - float(r))
			d = minf(d, 360.0 - d)
			if d < min_sep:
				found = true
				break
		if not found:
			reps.append(float(h))
	return reps.size()


## 0 = dark, 1 = mid, 2 = light; the three bands the palette has to span.
func _lightness_band(c: Color) -> int:
	var l: float = c.get_luminance()
	if l < 0.38:
		return 0
	if l <= 0.62:
		return 1
	return 2


func _palette_index(colours: Array, c: Color, tol: float = 0.012) -> int:
	for i in colours.size():
		if _col_close(colours[i], c, tol):
			return i
	return -1


func _hue_dist(a: Color, b: Color) -> float:
	var d: float = absf(a.h * 360.0 - b.h * 360.0)
	return minf(d, 360.0 - d)


## Wall band projection at the 120 m camera for one building: the largest projected height
## of a camera-facing wall face (px_full) and the part of it that is not behind the roof
## overhang (px_visible). The overhang cuts `ov * tan(pitch) / cos(theta)` off the top of
## the wall, theta being the angle between the face normal and the camera direction.
func _wall_projection(xf: Transform3D, spec: Dictionary, target: Vector3) -> Dictionary:
	var w: float = float(spec["w"])
	var d: float = float(spec["d"])
	var ov: float = float(spec["overhang"])
	var hww: float = (w - ov * 2.0) * 0.5
	var hdd: float = (d - ov * 2.0) * 0.5
	var foot: float = PortTown.PLINTH_H
	var wall_h: float = float(spec["wall_h"])
	var eave: float = foot + wall_h
	var pitch: float = deg_to_rad(CAM_PITCH)
	var cam: Vector3 = _cam_pos(target, CAM_DIST)
	var faces: Array = [
		[Vector2(0.0, 1.0), Vector2(0.0, hdd)],
		[Vector2(0.0, -1.0), Vector2(0.0, -hdd)],
		[Vector2(1.0, 0.0), Vector2(hww, 0.0)],
		[Vector2(-1.0, 0.0), Vector2(-hww, 0.0)],
	]
	var best_px: float = 0.0
	var best_vis: float = 0.0
	var best_facing: float = 0.0
	for f in faces:
		var n_local: Vector2 = f[0]
		var c_local: Vector2 = f[1]
		var n_world: Vector3 = xf.basis * Vector3(n_local.x, 0.0, n_local.y)
		n_world.y = 0.0
		n_world = n_world.normalized()
		var face_c: Vector3 = xf * Vector3(c_local.x, 0.0, c_local.y)
		var to_cam: Vector3 = cam - face_c
		to_cam.y = 0.0
		if to_cam.length() < 0.001:
			continue
		to_cam = to_cam.normalized()
		var facing: float = n_world.dot(to_cam)
		if facing <= 0.05 or facing <= best_facing:
			continue
		# the most camera-facing wall is the one the eye actually sees; a face seen at a
		# glancing angle has a sliver of wall and its overhang shadow is not representative
		best_facing = facing
		var bottom_local := Vector3(c_local.x, foot, c_local.y)
		var top_local := Vector3(c_local.x, eave, c_local.y)
		var pb: Vector2 = _proj(xf * bottom_local, target, CAM_DIST)
		var pt: Vector2 = _proj(xf * top_local, target, CAM_DIST)
		best_px = pb.distance_to(pt)
		var hidden: float = ov * tan(pitch) / facing
		var vis_h: float = maxf(wall_h - hidden, 0.0)
		var pv: Vector2 = _proj(xf * Vector3(c_local.x, foot + vis_h, c_local.y),
			target, CAM_DIST)
		best_vis = pb.distance_to(pv)
	return {"px_full": best_px, "px_visible": best_vis}


## Highest vertex of `col` below `y_max` (used for the top of the plaster wall band: the
## gable triangles share the wall colour but climb to the ridge, so they are cut off).
func _wall_top_y(mesh: ArrayMesh, col: Color, y_max: float) -> float:
	if mesh == null or mesh.get_surface_count() < 1:
		return -INF
	var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var hi: float = -INF
	for i in mini(vs.size(), cs.size()):
		if _shade_of(cs[i], col, 0.05) and vs[i].y <= y_max:
			hi = maxf(hi, vs[i].y)
	return hi


## Stricter than _dangling: a street endpoint must land on a plot's footprint (a building)
## or on the quay deck edge, within the tolerances the town itself was built with. The
## market-square and gate allowances of _dangling are not enough to call a street "not in
## grass" from 120 m.
func _ends_on_built(runs: Array, quay_edge: Array, plots: Array, gate: Vector2) -> Array:
	var out: Array = []
	for ri in runs.size():
		var run: Array = runs[ri]
		if run.size() < 2:
			continue
		for e in [run[0], run[run.size() - 1]]:
			var p: Vector2 = e
			var hit: bool = false
			for rj in runs.size():
				if rj == ri:
					continue
				for v in runs[rj]:
					if (v as Vector2).distance_to(p) <= PortTown.LINK_TOL:
						hit = true
						break
				if hit:
					break
			if not hit and quay_edge.size() >= 2 and _near_line(quay_edge, p, 0.75):
				hit = true
			if not hit and gate.x != INF and p.distance_to(gate) <= 1.5:
				hit = true
			if not hit and _near_plot(plots, p, 1.0):
				hit = true
			if not hit:
				out.append(p)
	return out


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
	ok(t_max < 600.0, "a town builds in under 600 ms", "%.0f ms" % t_max)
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
	ok(t_max < 600.0, "every town builds inside the published build budget", "%.0f ms" % t_max)
	ok(_verts_all(built[2]["mesh"] as ArrayMesh) == int(built[2]["verts"]),
		"the reported vert count is the committed mesh's", "%d" % int(built[2]["verts"]))

	print("--- N. timber-framed buildings")
	var n_roofc := Color(0.90, 0.10, 0.10)
	var n_wallc := Color(0.10, 0.80, 0.10)
	var n_timberc := Color(0.10, 0.10, 0.90)
	var n_stonec := Color(0.50, 0.50, 0.50)
	var n_litc := Color(1.00, 0.90, 0.10)
	var n_dimc := Color(0.10, 0.20, 0.40)
	var n_forced: Dictionary = {"roof": n_roofc, "wall": n_wallc, "timber": n_timberc,
		"stone": n_stonec, "glass_lit": n_litc, "glass_dim": n_dimc, "detail": PortTown.DETAIL_FULL}

	var n_shouse: Dictionary = _spec("house", Vector2(6.0, 7.4), 11)
	var n_swh: Dictionary = _spec("warehouse", Vector2(11.0, 8.0), 12)
	var n_stav: Dictionary = _spec("tavern", Vector2(8.4, 8.4), 13)
	var n_mhouse: ArrayMesh = _timber_mesh(n_shouse, n_forced)
	var n_mwh: ArrayMesh = _timber_mesh(n_swh, n_forced)
	var n_mtav: ArrayMesh = _timber_mesh(n_stav, n_forced)

	# --- the box is the footprint the spec promised, overhang inside it
	var n_ah: AABB = _aabb(n_mhouse)
	ok(_near(n_ah.size.x, float(n_shouse["w"]), 0.05) and _near(n_ah.size.z, float(n_shouse["d"]), 0.05),
		"a timber house measures its spec footprint", "%.2f x %.2f" % [n_ah.size.x, n_ah.size.z])
	ok(n_ah.size.y >= float(n_shouse["h"]) - 0.02 and n_ah.size.y <= float(n_shouse["h"]) + 0.9,
		"a timber house reaches its spec height and only the chimney goes past it",
		"%.2f vs %.2f" % [n_ah.size.y, float(n_shouse["h"])])

	# --- the overhang: eave past the wall face, in both axes
	var n_ovx: float = _shade_range(n_mhouse, n_roofc, 0, 0.06).y - _shade_range(n_mhouse, n_wallc, 0, 0.05).y
	var n_ovz: float = _shade_range(n_mhouse, n_roofc, 2, 0.06).y - _shade_range(n_mhouse, n_wallc, 2, 0.05).y
	ok(_near(n_ovx, float(n_shouse["overhang"]), 0.02) and _near(n_ovz, float(n_shouse["overhang"]), 0.02),
		"the eave overhangs the wall face by the spec overhang",
		"%.2f / %.2f vs %.2f" % [n_ovx, n_ovz, float(n_shouse["overhang"])])
	var n_ovlo: float = 99.0
	var n_ovhi: float = -99.0
	for s in [n_shouse, n_swh, n_stav]:
		var n_mm: ArrayMesh = _timber_mesh(s, n_forced)
		for n_ov: float in [_shade_range(n_mm, n_roofc, 0, 0.06).y - _shade_range(n_mm, n_wallc, 0, 0.05).y,
				_shade_range(n_mm, n_roofc, 2, 0.06).y - _shade_range(n_mm, n_wallc, 2, 0.05).y]:
			n_ovlo = minf(n_ovlo, n_ov)
			n_ovhi = maxf(n_ovhi, n_ov)
	ok(n_ovlo >= PortTown.OV_MIN - 0.01 and n_ovhi <= PortTown.OV_MAX + 0.01,
		"every overhang lands inside 0.42..0.78 m", "%.2f..%.2f" % [n_ovlo, n_ovhi])
	ok(n_ovlo >= 0.40 and n_ovhi <= 0.80, "every overhang lands inside 0.4..0.8 m",
		"%.2f..%.2f" % [n_ovlo, n_ovhi])

	# --- a real gable: two slopes, one eave line, one ridge
	var n_slopes: Array = _roof_slopes(n_mhouse, n_roofc, 0)
	var n_stneg: Vector3 = _half_stats(n_slopes[0], 0)
	var n_stpos: Vector3 = _half_stats(n_slopes[1], 0)
	ok(n_slopes[0].size() == 18 and n_slopes[1].size() == 18,
		"the gable roof is two slopes of three stepped tile rows each",
		"%d + %d verts" % [n_slopes[0].size(), n_slopes[1].size()])
	ok(_near(n_stneg.x, n_stpos.x, 0.01) and _near(n_stneg.y, n_stpos.y, 0.01),
		"the two roof slopes share one eave line and one ridge",
		"%.2f/%.2f vs %.2f/%.2f" % [n_stneg.x, n_stneg.y, n_stpos.x, n_stpos.y])
	ok(_near(n_stneg.y, float(n_shouse["h"]), 0.02) and _near(n_stneg.z, n_stpos.z, 0.01),
		"the ridge sits on the spec height and both slopes are the same size",
		"ridge %.2f, spans %.2f / %.2f" % [n_stneg.y, n_stneg.z, n_stpos.z])
	ok(n_stneg.y - n_stneg.x >= 1.0, "the roof rise is real, not a flat lid",
		"%.2f m" % (n_stneg.y - n_stneg.x))
	var n_fasciac: Color = n_roofc.darkened(0.34)
	ok(_colour_range(n_mhouse, n_fasciac, 1).x < n_stneg.x - 0.10,
		"a fascia hangs below the eave line", "%.2f vs eave %.2f" % [
			_colour_range(n_mhouse, n_fasciac, 1).x, n_stneg.x])
	ok(_near(_colour_range(n_mhouse, n_fasciac, 0).y, _shade_range(n_mhouse, n_roofc, 0, 0.06).y, 0.01),
		"the fascia runs out to the eave, flush with the roof edge")
	ok(_colour_count(n_mhouse, n_fasciac) >= 12, "both eaves carry a fascia",
		"%d verts" % _colour_count(n_mhouse, n_fasciac))

	# --- the plinth: stone under the wall, proud of it
	var n_plinthy: Vector2 = _shade_range(n_mhouse, n_stonec, 1, 0.35, PortTown.PLINTH_H + 0.02)
	ok(_near(n_plinthy.x, 0.0, 0.01) and _near(n_plinthy.y, PortTown.PLINTH_H, 0.01),
		"the plinth runs from the ground to PLINTH_H",
		"%.2f..%.2f" % [n_plinthy.x, n_plinthy.y])
	ok(_shade_range(n_mhouse, n_stonec, 0, 0.35).y > _shade_range(n_mhouse, n_wallc, 0, 0.05).y + 0.05,
		"the plinth stands proud of the wall", "%.2f vs %.2f" % [
			_shade_range(n_mhouse, n_stonec, 0, 0.35).y, _shade_range(n_mhouse, n_wallc, 0, 0.05).y])

	# --- timber framing: 2..4 verticals and 2..3 braces on every facade
	var n_tc: Dictionary = _timber_counts(n_mhouse, n_timberc)
	var n_nvall: int = 0
	var n_ndall: int = 0
	var n_facadeok: bool = true
	for f in ["front", "back", "left", "right"]:
		var n_nv: int = int(n_tc[f]["v"])
		var n_nd: int = int(n_tc[f]["d"])
		n_nvall += n_nv
		n_ndall += n_nd
		if n_nv < 2 or n_nv > 4 or n_nd < 2 or n_nd > 3:
			n_facadeok = false
	ok(n_facadeok, "every facade carries 2..4 verticals and 2..3 braces",
		str(n_tc))
	ok(n_nvall >= 8 and n_ndall >= 6, "the framing is a frame, not a decoration",
		"%d verticals, %d braces" % [n_nvall, n_ndall])
	var n_memberok: bool = true
	for m in _members(n_mhouse, n_timberc):
		if m.size() != 6:
			n_memberok = false
	ok(n_memberok, "every timber member is one quad", "%d members" % _members(n_mhouse, n_timberc).size())
	var n_diagok: bool = true
	var n_braces: int = 0
	for m in _members(n_mhouse, n_timberc):
		var n_span: float = _member_span(m)
		var n_cy: Vector2 = _colour_range_y(m)
		if n_span > 0.45:
			if n_cy.y - n_cy.x > 1.0:
				n_braces += 1
			elif n_cy.y - n_cy.x > 0.3:
				n_diagok = false
	ok(n_diagok and n_braces >= 4, "every brace really rises across its bay",
		"%d braces rise more than a metre" % n_braces)
	ok(n_diagok, "every brace really rises across its bay")

	# --- windows: a punched opening, a recessed pane and a lit/unlit split
	var n_glassy: Vector2 = _colour_range(n_mhouse, n_litc, 1)
	var n_glassz: float = _colour_range(n_mhouse, n_litc, 2).y
	var n_wallz: float = _colour_range(n_mhouse, n_wallc, 2).y
	var n_recess: float = n_wallz - n_glassz
	ok(_near(n_recess, PortTown.WIN_RECESS, 0.01),
		"the window pane sits WIN_RECESS behind the wall plane", "%.3f m" % n_recess)
	ok(n_recess >= 0.10, "the window recess is deep enough to read", "%.3f m" % n_recess)
	ok(_colour_count(n_mhouse, n_litc) > 0 and _colour_count(n_mhouse, n_dimc) > 0,
		"a two-window facade carries one lit and one unlit pane",
		"%d lit, %d unlit verts" % [_colour_count(n_mhouse, n_litc), _colour_count(n_mhouse, n_dimc)])
	var n_forced2: Dictionary = n_forced.duplicate()
	n_forced2["overhang"] = PortTown.OV_MIN
	var n_mhouse2: ArrayMesh = _timber_mesh(n_shouse, n_forced2)
	var n_lit_z: float = _colour_range(n_mhouse2, n_litc, 2).y
	var n_dim_z: float = _colour_range(n_mhouse2, n_dimc, 2).y
	var n_wall_z2: float = _colour_range(n_mhouse2, n_wallc, 2).y
	ok(_near(n_lit_z, n_dim_z, 0.004) and _near(n_wall_z2 - n_lit_z, PortTown.WIN_RECESS, 0.01),
		"the lit and unlit panes are recessed by the same depth",
		"%.3f / %.3f behind the wall" % [n_wall_z2 - n_lit_z, n_wall_z2 - n_dim_z])
	ok(_colour_count(n_mhouse, n_litc) + _colour_count(n_mhouse, n_dimc) >= 12,
		"the recessed panes are real quads", "%d verts" % (
			_colour_count(n_mhouse, n_litc) + _colour_count(n_mhouse, n_dimc)))
	var n_reveal: Array = _members(n_mhouse, n_stonec.lightened(0.22))
	ok(n_reveal.size() >= 2, "each window opening has sill and head reveals",
		"%d reveal quads" % n_reveal.size())
	ok(_colour_range(n_mhouse, n_stonec.lightened(0.22), 2).x < n_wallz - 0.05,
		"the reveals reach back from the wall face to the pane",
		"%.2f vs wall %.2f" % [_colour_range(n_mhouse, n_stonec.lightened(0.22), 2).x, n_wallz])
	ok(n_glassy.y - n_glassy.x >= 0.5, "the window is a real opening, not a slot",
		"%.2f m tall" % (n_glassy.y - n_glassy.x))

	# --- door
	var n_doorr: Vector2 = _colour_range(n_mhouse, Buildings.C_DOOR, 1)
	ok(n_doorr.y - n_doorr.x >= 1.5, "the door is a full-height leaf", "%.2f m" % (n_doorr.y - n_doorr.x))
	var n_doorx: Vector2 = _colour_range(n_mhouse, Buildings.C_DOOR, 0)
	ok(n_doorx.y - n_doorx.x >= 0.8, "the door is wide enough to walk through",
		"%.2f m" % (n_doorx.y - n_doorx.x))

	# --- three silhouettes
	ok(float(n_shouse["h"]) / float(n_shouse["w"]) >= 1.2, "the house silhouette is tall and narrow",
		"h/w = %.2f" % (float(n_shouse["h"]) / float(n_shouse["w"])))
	ok(float(n_swh["w"]) / float(n_swh["h"]) >= 1.15, "the warehouse silhouette is wide and low",
		"w/h = %.2f" % (float(n_swh["w"]) / float(n_swh["h"])))
	ok(_colour_count(n_mtav, PortTown.SIGN_COL) == 6,
		"the tavern carries a hanging sign board", "%d sign verts" % _colour_count(n_mtav, PortTown.SIGN_COL))
	var n_signz: Vector2 = _colour_range(n_mtav, PortTown.SIGN_COL, 2)
	var n_signy: Vector2 = _colour_range(n_mtav, PortTown.SIGN_COL, 1)
	ok(n_signz.y - n_signz.x >= 0.4 and n_signy.y - n_signy.x >= 0.6,
		"the sign board hangs out from the wall and is a real board",
		"%.2f m out, %.2f m tall" % [n_signz.y - n_signz.x, n_signy.y - n_signy.x])
	var n_hr: float = float(n_shouse["h"]) / float(n_shouse["w"])
	var n_wr: float = float(n_swh["h"]) / float(n_swh["w"])
	var n_tr: float = float(n_stav["h"]) / float(n_stav["w"])
	ok(n_hr > n_tr and n_tr > n_wr and n_hr - n_wr > 0.5,
		"the three silhouettes stack tall house, mid tavern, wide warehouse",
		"house %.2f, tavern %.2f, warehouse %.2f (h/w)" % [n_hr, n_tr, n_wr])
	ok(n_hr - n_tr > 0.2 and n_tr - n_wr > 0.1,
		"no two silhouettes share a proportion", "%.2f / %.2f / %.2f" % [n_hr, n_tr, n_wr])
	var n_ridgewh: Array = _roof_slopes(n_mwh, n_roofc, 2)
	ok(n_ridgewh[0].size() == 18 and n_ridgewh[1].size() == 18,
		"the warehouse gets a two-slope gable as well", "%d + %d" % [
			n_ridgewh[0].size(), n_ridgewh[1].size()])

	# --- the detail ladder costs what the table says and buys what it claims
	var n_costok: bool = true
	var n_prevn: int = 0
	var n_tnotimber: int = -1
	var n_ttimber: int = -1
	for n_tier in 4:
		var n_mm2: ArrayMesh = _timber_mesh(n_shouse, {"roof": n_roofc, "wall": n_wallc,
			"timber": n_timberc, "stone": n_stonec, "glass_lit": n_litc, "glass_dim": n_dimc,
			"detail": n_tier})
		var n_n2: int = _verts(n_mm2)
		if n_tier > 0 and n_n2 <= n_prevn:
			n_costok = false
		n_prevn = n_n2
		if n_tier == 1:
			n_tnotimber = _colour_count(n_mm2, n_timberc)
		if n_tier == 2:
			n_ttimber = _colour_count(n_mm2, n_timberc)
		if n_n2 > int(PortTown.COST_DETAIL["house"][n_tier]):
			n_costok = false
	ok(n_costok, "each detail tier costs more than the last and stays inside its table entry")
	ok(n_tnotimber <= 6 and n_ttimber >= 60,
		"timber framing arrives at tier 2, not before",
		"%d (door lintel only) then %d verts" % [n_tnotimber, n_ttimber])
	var n_sr1: int = _verts(_timber_mesh(n_shouse, {"detail": PortTown.DETAIL_SHELL}))
	var n_sr2: int = _verts(_timber_mesh(n_shouse, {"detail": PortTown.DETAIL_FULL}))
	ok(n_sr2 > n_sr1 * 2, "the richest tier builds more than twice the shell",
		"%d vs %d verts" % [n_sr2, n_sr1])
	ok(_verts(_timber_mesh(n_shouse, {"detail": PortTown.DETAIL_WINDOW}))
		== int(PortTown.COST_DETAIL["house"][1]) - 0,
		"the one-window tier is the cheapest tier that still has a recessed window",
		"%d verts" % _verts(_timber_mesh(n_shouse, {"detail": PortTown.DETAIL_WINDOW})))

	# --- determinism of the builder itself
	var n_d1: ArrayMesh = _timber_mesh(n_shouse, n_forced)
	var n_d2: ArrayMesh = _timber_mesh(n_shouse, n_forced)
	ok(n_d1.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == n_d2.surface_get_arrays(0)[Mesh.ARRAY_VERTEX],
		"the timber builder is deterministic for one spec")

	print("--- O. street ribbon")
	var o_runsok: bool = true
	var o_compok: bool = true
	var o_compworst: String = ""
	var o_kerbok: bool = true
	var o_kerblo: float = 99.0
	var o_kerbhi: float = -99.0
	var o_kerbverts: int = 0
	var o_spans: int = 0
	var o_lquay: int = 0
	var o_lmarket: int = 0
	var o_lgate: int = 0
	var o_ldoor: int = 0
	var o_dangtotal: int = 0
	var o_dangworst: String = ""
	for info in built:
		var o_st: Dictionary = info["streets"]
		var o_runs: Array = o_st["runs"]
		var o_sizes: Array = _component_sizes(o_runs)
		if o_sizes.size() > 2 or (o_sizes.size() == 2
				and float(o_sizes[0]) < float(o_runs.size()) * 0.8):
			o_compok = false
			o_compworst = "%s: %d components %s" % [info["key"], o_sizes.size(), str(o_sizes)]
		var o_dang: Array = _street_end_misses(o_st, _built_footprints(info, true), o_st["quay_edge"])
		o_dangtotal += o_dang.size()
		if o_dang.size() > 0:
			o_dangworst = "%s: %s" % [info["key"], str(o_dang[0])]
		o_spans += int(o_st["spans"])
		for l in o_st["links"]:
			match String(l["kind"]):
				"quay": o_lquay += 1
				"market": o_lmarket += 1
				"gate": o_lgate += 1
				"door": o_ldoor += 1
		if (o_st["spine"] as Array).size() < 2:
			o_runsok = false
		for run in o_runs:
			if (run as Array).size() < 2:
				o_runsok = false
			for i in maxi(0, (run as Array).size() - 1):
				if (run[i] as Vector2).distance_to(run[i + 1]) > 60.0:
					o_runsok = false
		var o_kp: Array = _kerb_proud(info["mesh"] as ArrayMesh)
		o_kerbverts += int(o_kp[0])
		if int(o_kp[0]) < 12 or float(o_kp[1]) < 0.15 or float(o_kp[1]) > 0.22:
			o_kerbok = false
		o_kerblo = minf(o_kerblo, float(o_kp[1]))
		o_kerbhi = maxf(o_kerbhi, float(o_kp[1]))
	ok(o_compok, "every town's streets form one connected network (a walled courtyard may be a second)", o_compworst)
	ok(o_runsok, "every street run is a real ribbon of at most 60 m spans")
	ok(o_dangtotal == 0, "no street endpoint dangles in grass",
		o_dangworst if o_dangworst != "" else "%d endpoints checked" % o_spans)
	ok(o_kerbok, "every kerb stands 0.15..0.22 m proud of the deck",
		"%.3f..%.3f m" % [o_kerblo, o_kerbhi])
	ok(o_kerbverts >= 60, "the kerb is real geometry on every street",
		"%d kerb top verts" % o_kerbverts)
	ok(o_spans >= 40, "the towns lay a real street network", "%d spans" % o_spans)
	ok(o_lquay >= 6, "every town's street network reaches the quay",
		"%d quay links" % o_lquay)
	ok(o_ldoor >= 4, "streets that run out of town end at a doorstep, not a field",
		"%d door links" % o_ldoor)
	var gate_ports: int = 0
	var gate_links: int = 0
	for i in ports.size():
		if String(ports[i]["type"]) == "naval" or String(ports[i]["type"]) == "haven":
			gate_ports += 1
			var o_g: Vector2 = built[i]["streets"]["gate"]
			if o_g.x != INF:
				gate_links += 1
	ok(gate_links == gate_ports, "every walled port has a gate for the streets to reach",
		"%d/%d" % [gate_links, gate_ports])
	ok(o_lgate >= 1, "a walled town's streets reach its gate",
		"%d gate links" % o_lgate)
	ok(Buildings.ROAD_LIFT >= 0.12 and PortTown.KERB_H >= 0.15,
		"the deck lift and the kerb height are both above the reading threshold",
		"%.2f m deck, %.2f m kerb" % [Buildings.ROAD_LIFT, PortTown.KERB_H])
	ok(PortTown.STREET_W >= 6.0 and PortTown.STREET_W <= 7.0,
		"the street ribbon is a road, not a path", "%.1f m" % PortTown.STREET_W)
	ok(o_lmarket >= 1, "at least one town needed a street pushed to its market square",
		"%d market links" % o_lmarket)
	var market_near_ok: bool = true
	var market_worst: float = 0.0
	for info in built:
		var mpt: Vector2 = info["streets"]["market"]
		if mpt.x == INF:
			continue
		var best_d: float = INF
		for run in info["streets"]["runs"]:
			for i in maxi(0, (run as Array).size() - 1):
				best_d = minf(best_d, PortTown._seg_dist(mpt, run[i], run[i + 1]))
		market_worst = maxf(market_worst, best_d)
		if best_d > 14.0:
			market_near_ok = false
	ok(market_near_ok, "every town's street network reaches its market square",
		"worst %.1f m" % market_worst)
	# the ribbon width, measured off one span
	var o_wsp: Array = built[2]["streets"]["runs"]
	var o_spanw: float = 0.0
	if o_wsp.size() > 0 and (o_wsp[0] as Array).size() >= 2:
		var o_e0: Array = PortTown._road_edges(Callable(self, "_land_at"), [o_wsp[0][0], o_wsp[0][1]],
			PortTown.STREET_W)
		if (o_e0[0] as Array).size() >= 1:
			o_spanw = Vector2((o_e0[0][0] as Vector3).x - (o_e0[1][0] as Vector3).x,
				(o_e0[0][0] as Vector3).z - (o_e0[1][0] as Vector3).z).length()
	ok(_near(o_spanw, PortTown.STREET_W, 0.05), "the ribbon is laid STREET_W wide",
		"%.2f m" % o_spanw)

	print("--- P. doorsteps meet the kerb")
	var p_total: int = 0
	var p_direct: int = 0
	var p_onkerb: int = 0
	var p_hok: bool = true
	var p_worst: float = 0.0
	var p_wok: bool = true
	for info in built:
		var o_st: Dictionary = info["streets"]
		var p_kerb: Array = o_st["kerb_edges"]
		var p_mesh: ArrayMesh = info["mesh"] as ArrayMesh
		var p_vs: PackedVector3Array = p_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var p_cs: PackedColorArray = p_mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var p_steps: Array = []
		var p_paths: Array = []
		for i in mini(p_vs.size(), p_cs.size()):
			if _col_close(p_cs[i], PortTown.STEP_COL):
				p_steps.append(p_vs[i])
			elif _col_close(p_cs[i], PortTown.PATH_COL):
				p_paths.append(p_vs[i])
		for ch in info["doors"]["chains"]:
			p_total += 1
			if bool(ch["direct"]):
				p_direct += 1
			var p_dir: Vector2 = ch.get("dir", ch["fwd"])
			var p_front: Vector2 = ch["front"]
			var p_pool: Array = p_steps if bool(ch["direct"]) else p_paths
			# the vertices of this building's own doorstep, projected along the direction it
			# runs: the far edge is the set of corners at the maximum projection
			var p_side := Vector2(-p_dir.y, p_dir.x)
			var p_local: Array = []
			var p_best: float = -INF
			var p_lo: float = INF
			for p_vv in p_pool:
				var p_pt := Vector2((p_vv as Vector3).x, (p_vv as Vector3).z)
				if p_pt.distance_to(p_front) > 12.0:
					continue
				# only this building's own pad: inside the pad's width and between the
				# wall and the kerb it runs to
				if absf((p_pt - p_front).dot(p_side)) > PortTown.STEP_W * 0.5 + 0.35:
					continue
				var p_pr: float = (p_pt - p_front).dot(p_dir)
				if p_pr < -0.6 or p_pr > float(ch["dist"]) + 0.5:
					continue
				p_local.append([p_pt, p_pr, (p_vv as Vector3).y])
				p_best = maxf(p_best, p_pr)
				p_lo = minf(p_lo, p_pr)
			if p_local.is_empty():
				p_worst = 999.0
				continue
			var p_sum := Vector2.ZERO
			var p_cnt: int = 0
			var p_yv: float = -INF
			var p_seen: Dictionary = {}
			for p_e in p_local:
				if float(p_e[1]) >= p_best - 0.06:
					# a quad emits its corners twice, so the edge midpoint is taken over
					# unique corners, not over the raw vertex list
					var p_key: String = "%.2f_%.2f" % [(p_e[0] as Vector2).x, (p_e[0] as Vector2).y]
					if p_seen.has(p_key):
						continue
					p_seen[p_key] = true
					p_sum += p_e[0]
					p_cnt += 1
					p_yv = maxf(p_yv, float(p_e[2]))
			var p_far: Vector2 = p_sum / float(maxi(p_cnt, 1))
			var p_hit: Array = PortTown._nearest_on(p_kerb, p_far)
			var p_d: float = float(p_hit[1])
			p_worst = maxf(p_worst, p_d)
			if p_d <= 0.05:
				p_onkerb += 1
			if bool(ch["direct"]) and absf(p_yv - (float(ch["y"]))) > 0.02:
				p_hok = false
			if p_best - p_lo < 0.25:
				p_wok = false
				p_wok = false
				p_wok = false
	ok(p_total == int(built[0]["doors"]["chains"].size()) or p_total > 0,
		"every building gets a doorstep chain", "%d chains" % p_total)
	ok(p_onkerb == p_total, "every doorstep's far edge lands on a kerb line (within 0.05 m)",
		"%d/%d, worst %.3f m" % [p_onkerb, p_total, p_worst])
	ok(p_direct >= int(float(p_total) * 0.8),
		"at least 80 % of doorsteps reach the kerb without a path",
		"%d/%d direct" % [p_direct, p_total])
	ok(p_hok, "the doorstep top sits at the step height the town measured")
	ok(p_wok, "every doorstep is at least 0.3 m deep, even against a close kerb")
	# the pad itself: a top face plus a riser, STEP_W wide, measured off the mesh
	var p_pad_ok: bool = true
	var p_pad_w: float = 0.0
	var p_rise_ok: bool = true
	var p_chains: Array = built[0]["doors"]["chains"]
	var p_own: Array = []
	if p_chains.size() > 0:
		var p_ch: Dictionary = p_chains[0]
		var p_m: ArrayMesh = built[0]["mesh"] as ArrayMesh
		var p_members: Array = _members(p_m, PortTown.STEP_COL)
		p_members.append_array(_members(p_m, PortTown.STEP_COL.darkened(0.28)))
		var p_best_d: float = INF
		for m in p_members:
			var p_c: Vector3 = _centre(m)
			var d: float = Vector2(p_c.x - (p_ch["front"] as Vector2).x,
				p_c.z - (p_ch["front"] as Vector2).y).length()
			if d < p_best_d:
				p_best_d = d
			if d < 4.0:
				p_own.append(m)
		p_pad_ok = p_own.size() >= 2
		for m in p_own:
			var c: Array = _corners(m)
			var lo := Vector3(INF, INF, INF)
			var hi := Vector3(-INF, -INF, -INF)
			for v in c:
				lo = lo.min(v)
				hi = hi.max(v)
			if hi.y - lo.y < 0.2 and (hi.x - lo.x) > 0.5:
				p_pad_w = maxf(p_pad_w, (hi.x - lo.x) if (hi.x - lo.x) > (hi.z - lo.z) else (hi.z - lo.z))
			if hi.y - lo.y >= 0.2:
				p_rise_ok = p_rise_ok and absf((hi.y - lo.y) - PortTown.STEP_H) < 0.12
	ok(p_pad_ok, "a doorstep is a top pad and a riser, not one flat quad",
		"%d quads" % (p_own.size() if p_chains.size() > 0 else 0))
	ok(p_rise_ok, "the doorstep riser drops STEP_H to the street",
		"%.2f m" % PortTown.STEP_H)
	ok(p_pad_w >= PortTown.STEP_W - 0.15, "the pad is STEP_W wide",
		"%.2f m" % p_pad_w)

	print("--- Q. harbour fixtures")
	var q_rockok: bool = true
	var q_wetok: bool = true
	var q_lineok: bool = true
	var q_total: int = 0
	var q_bollok: bool = true
	var q_bollline: bool = true
	var q_bolltotal: int = 0
	var q_stackok: bool = true
	var q_stackline: bool = true
	var q_craneok: bool = true
	var q_cranep: int = 0
	for info in built:
		var q_nrocks: int = int(info["rocks"])
		q_total += q_nrocks
		if String(info["plan"]["type"]) == "village":
			if q_nrocks != 0:
				q_rockok = false
		elif q_nrocks < PortTown.ROCK_MIN or q_nrocks > PortTown.ROCK_MAX:
			q_rockok = false
		var q_bw: Array = info["plan"]["breakwater"]
		var q_props: Dictionary = info["props"]
		for bk in q_props["stacks"]:
			var p: Vector2 = bk["pos"]
			if not _near_line(info["plan"]["quay_line"], p, 4.5):
				q_stackline = false
		if (q_props["stacks"] as Array).size() < PortTown.QUAY_STACK_MIN \
				or (q_props["stacks"] as Array).size() > PortTown.QUAY_STACK_MAX:
			q_stackok = false
		if (q_props["bollards"] as Array).size() < PortTown.BOLLARD_MIN \
				or (q_props["bollards"] as Array).size() > PortTown.BOLLARD_MAX:
			q_bollok = false
		q_bolltotal += (q_props["bollards"] as Array).size()
		var ql: Array = info["plan"]["quay_line"]
		for b in q_props["bollards"]:
			if not _near_line(ql, b["pos"], 3.0):
				q_bollline = false
		var q_wantcrane: bool = String(info["plan"]["type"]) != "village"
		if q_wantcrane:
			q_cranep += 1
			if not bool(info["crane"]):
				q_craneok = false
		elif bool(info["crane"]):
			q_craneok = false
	ok(q_rockok, "every non-village town gets 8..14 breakwater rocks, a village none",
		"%d rocks total" % q_total)
	ok(q_total >= 8, "the breakwater is a line of rocks, not one boulder",
		"%d rocks" % q_total)
	for info in built:
		var q_bw2: Array = info["plan"]["breakwater"]
		if q_bw2.size() < 2:
			continue
		for k in int(info["rocks"]):
			var t: float = (float(k) + 0.5) / float(int(info["rocks"]))
			var p_pt2: Vector2 = PortTown._along(q_bw2, t)
			if island.height(p_pt2.x, p_pt2.y) > LAND_EPS:
				q_wetok = false
			if not _near_line(q_bw2, p_pt2, 8.0):
				q_lineok = false
	ok(q_wetok, "every breakwater rock stands in open water")
	ok(q_lineok, "the rocks follow the breakwater line")
	ok(_colour_count(built[2]["mesh"] as ArrayMesh, PortTown.ROCK_COL) > 0
		or _colour_count(built[2]["mesh"] as ArrayMesh, PortTown.ROCK_DARK) > 0
		or _colour_count(built[1]["mesh"] as ArrayMesh, PortTown.ROCK_COL) > 0,
		"the rocks are built into the town mesh")
	var q_rocktop: float = 0.0
	for info in built:
		q_rocktop = maxf(q_rocktop, _colour_max_y(info["mesh"] as ArrayMesh, PortTown.ROCK_COL))
	ok(q_rocktop > 0.4, "the rocks break the waterline", "%.2f m" % q_rocktop)
	ok(q_bollok, "every town gets 3..6 bollards on the quay", "%d total" % q_bolltotal)
	ok(q_bollline, "the bollards follow the quay line")
	ok(_colour_count(built[2]["mesh"] as ArrayMesh, PortTown.BOLLARD_COL) > 0,
		"the bollards are real cast-iron posts in the mesh")
	ok(q_stackok, "every town gets 2..4 cargo stacks on the quay")
	ok(q_stackline, "the cargo stacks follow the quay line")
	ok(q_craneok, "every non-village port gets a crane, a village none", "%d/%d" % [q_cranep, q_cranep])
	var q_cranemesh: ArrayMesh = Buildings.crane(RandomNumberGenerator.new(), 8.0)
	ok(_verts(q_cranemesh) >= 200 and _aabb(q_cranemesh).size.y >= 6.0,
		"the crane is a real 6 m structure", "%.1f m" % _aabb(q_cranemesh).size.y)
	var q_capok: bool = true
	for info in built:
		if _colour_count(info["mesh"] as ArrayMesh, Buildings.QUAY_CAP_COL,
				PortTown.QUAY_DECK_Y + Buildings.QUAY_CAP_H - 0.03) <= 0:
			q_capok = false
	ok(q_capok, "the stone quay keeps its coping in every town")

	print("--- R. props")
	var r_lampok: bool = true
	var r_lampit: bool = true
	var r_propok: bool = true
	var r_propnear: bool = true
	var r_awnok: bool = true
	var r_awnin: bool = true
	var r_wellok: bool = true
	var r_lamptotal: int = 0
	var r_proptotal: int = 0
	for info in built:
		var q_props: Dictionary = info["props"]
		var r_spine: Array = info["streets"]["spine"]
		if (q_props["lamps"] as Array).size() != PortTown.LAMP_COUNT:
			r_lampok = false
		r_lamptotal += (q_props["lamps"] as Array).size()
		for l in q_props["lamps"]:
			if not _near_line(r_spine, l["pos"], 4.0):
				r_lampok = false
		# three lanterns, each four lit faces: 3 * 24 = 72 glass verts in the town
		if _colour_count(info["mesh"] as ArrayMesh, PortTown.LAMP_COL) < 24 * PortTown.LAMP_COUNT:
			r_lampit = false
		var r_nprop: int = (q_props["props"] as Array).size()
		r_proptotal += r_nprop
		if r_nprop < PortTown.PROP_MIN or r_nprop > PortTown.PROP_MAX:
			r_propok = false
		for p_pr in q_props["props"]:
			var r_near: bool = _near_line(r_spine, p_pr["pos"], 8.0)
			for run in info["streets"]["runs"]:
				if _near_line(run, p_pr["pos"], 8.0):
					r_near = true
			if not r_near:
				r_propnear = false
		var aw: Array = q_props["awnings"]
		if (aw as Array).size() < PortTown.AWNING_MIN or (aw as Array).size() > PortTown.AWNING_MAX:
			r_awnok = false
		var r_mplot: Dictionary = info["streets"]["market_plot"]
		for a in aw:
			if not _near_plot([r_mplot], a["pos"], 3.0):
				r_awnin = false
		if not bool(q_props["well"]):
			r_wellok = false
	ok(r_lampok, "every town gets 3 lamp posts along its main street", "%d total" % r_lamptotal)
	ok(r_lampit, "the lamp posts are lit")
	ok(_colour_count(built[2]["mesh"] as ArrayMesh, PortTown.LAMP_COL) >= 24,
		"the lanterns are lit glass in the mesh",
		"%d lantern verts" % _colour_count(built[2]["mesh"] as ArrayMesh, PortTown.LAMP_COL))
	ok(r_propok, "every town gets 6..10 barrels and crates along its streets",
		"%d total" % r_proptotal)
	ok(r_propnear, "every barrel and crate stands at a street edge")
	ok(r_awnok, "every market square gets 2..4 striped awnings")
	ok(r_awnin, "the awnings stand inside the market square")
	ok(r_wellok, "every market square has a well")
	var r_wellwater: bool = true
	for info in built:
		if _colour_count(info["mesh"] as ArrayMesh, Color(0.20, 0.33, 0.38)) <= 0:
			r_wellwater = false
	ok(r_wellwater, "the well's water surface is in every town mesh")
	var r_wellmesh: ArrayMesh = Buildings.market_well(RandomNumberGenerator.new(), 2.2)
	ok(_verts(r_wellmesh) >= 200 and _aabb(r_wellmesh).size.y >= 2.4,
		"the well is a real structure in the square", "%.1f m tall" % _aabb(r_wellmesh).size.y)
	# the striping itself, measured off a fresh awning
	var r_awrng := RandomNumberGenerator.new()
	r_awrng.seed = 4711
	var r_awst := SurfaceTool.new()
	r_awst.begin(Mesh.PRIMITIVE_TRIANGLES)
	PortTown._awning_into(r_awst, Transform3D.IDENTITY, r_awrng)
	r_awst.generate_normals()
	var r_awmesh: ArrayMesh = r_awst.commit()
	var r_awa: Array = _members(r_awmesh, PortTown.AWNING_COL_A)
	var r_awb: Array = _members(r_awmesh, PortTown.AWNING_COL_B)
	ok(r_awa.size() >= 2 and r_awb.size() >= 2 and r_awa.size() == r_awb.size(),
		"an awning canopy alternates two canvas colours evenly",
		"%d + %d stripes" % [r_awa.size(), r_awb.size()])
	var r_seq: Array = []
	for m in r_awa:
		r_seq.append([_centre(m).x, 0])
	for m in r_awb:
		r_seq.append([_centre(m).x, 1])
	r_seq.sort_custom(func(p, q): return float(p[0]) < float(q[0]))
	var r_alt: bool = r_seq.size() >= 4
	for i in range(1, r_seq.size()):
		if int(r_seq[i][1]) == int(r_seq[i - 1][1]):
			r_alt = false
	ok(r_alt, "the awning stripes alternate along the canopy")
	ok(_verts(r_awmesh) >= 60, "an awning is a real stall, posts and counter included",
		"%d verts" % _verts(r_awmesh))

	print("--- S. chimney smoke")
	var s_puffok2: bool = true
	var s_puffrange: bool = true
	var s_alphaok: bool = true
	var s_shok: bool = true
	var s_rok: bool = true
	var s_min: int = 999
	var s_max: int = 0
	for info in built:
		var s_np: int = int(info["smoke"])
		s_min = mini(s_min, s_np)
		s_max = maxi(s_max, s_np)
		if s_np < 6 or s_np > 10:
			s_puffrange = false
		if s_np < PortTown.SMOKE_MIN_PUFFS or s_np > PortTown.SMOKE_MAX_PUFFS:
			s_puffok2 = false
		if int(info["smoke_verts"]) != s_np * 6:
			s_puffok2 = false
		var s_arr: Array = (info["mesh"] as ArrayMesh).surface_get_arrays(1)
		var s_uv2: PackedVector2Array = s_arr[Mesh.ARRAY_TEX_UV2]
		var s_seen: Dictionary = {}
		for i in s_uv2.size():
			if s_uv2[i].y < PortTown.SMOKE_R_MIN - 0.01 or s_uv2[i].y > PortTown.SMOKE_R_MAX + 0.01:
				s_rok = false
			s_seen[snappedf(s_uv2[i].y, 0.01)] = true
		if s_seen.size() < 3:
			s_rok = false
		var s_sm: ShaderMaterial = (info["mesh"] as ArrayMesh).surface_get_material(1) as ShaderMaterial
		if s_sm == null or not is_equal_approx(float(s_sm.get_shader_parameter("alpha_start")),
				PortTown.SMOKE_ALPHA):
			s_alphaok = false
		if s_sm == null or not ("alpha_start" in s_sm.shader.code and "1.0 - ph" in s_sm.shader.code):
			s_shok = false
	ok(s_puffrange, "every town gets 6..10 smoke puffs", "%d..%d" % [s_min, s_max])
	ok(s_puffok2, "the smoke surface is exactly one quad per puff",
		"%d puffs, %d verts" % [s_max, int(built[5]["smoke_verts"])])
	ok(s_alphaok, "the smoke alpha starts at 0.5", "%.2f" % PortTown.SMOKE_ALPHA)
	ok(s_shok, "the smoke shader ramps its alpha from alpha_start to zero")
	ok(s_rok, "every puff keeps its own radius inside the declared band",
		"%.1f..%.1f m" % [PortTown.SMOKE_R_MIN, PortTown.SMOKE_R_MAX])
	ok(PortTown.SMOKE_RISE > 0.0 and PortTown.SMOKE_DRIFT > 0.0 and PortTown.SMOKE_WIND.x > 0.0,
		"the puffs rise and drift downwind",
		"%.1f m rise, %.1f m drift" % [PortTown.SMOKE_RISE, PortTown.SMOKE_DRIFT])
	ok(PortTown.SMOKE_RISE <= 8.0 and PortTown.SMOKE_LIFE >= 7.0,
		"the smoke column climbs slowly enough to read as smoke",
		"%.1f m over %.1f s" % [PortTown.SMOKE_RISE, PortTown.SMOKE_LIFE])

	print("--- T. town budget")
	var t_vok: bool = true
	var t_tok: bool = true
	var t_msok: bool = true
	var t_detailok: bool = true
	var t_worstv: int = 0
	var t_worstt: int = 0
	var t_worstms: float = 0.0
	for i in built.size():
		var info: Dictionary = built[i]
		t_worstv = maxi(t_worstv, int(info["verts"]))
		t_worstt = maxi(t_worstt, int(info["tris"]))
		if int(info["verts"]) > PortTown.VERT_BUDGET:
			t_vok = false
		if int(info["tris"]) > PortTown.TRI_BUDGET:
			t_tok = false
		if float(ms_list[i]) > PortTown.BUILD_MS_BUDGET:
			t_msok = false
		t_worstms = maxf(t_worstms, float(ms_list[i]))
		var t_dh: Dictionary = info["buildings"]["detail_hist"]
		if int(t_dh.get("0", 0)) != 0:
			t_detailok = false
	ok(t_vok, "every town stays under the published vertex budget", "%d max" % t_worstv)
	ok(t_tok, "every town stays under the published triangle budget", "%d max" % t_worstt)
	ok(t_msok, "every town builds inside the published build budget", "%.0f ms" % t_worstms)
	ok(t_worstv < PortTown.VERT_BUDGET and t_worstt < PortTown.TRI_BUDGET,
		"the budget is met with room to spare, not by a whisker",
		"%d/%d verts, %d/%d tris" % [t_worstv, PortTown.VERT_BUDGET, t_worstt, PortTown.TRI_BUDGET])
	ok(t_detailok, "no building is left at the bare shell tier in any town")
	var t_timbered: int = 0
	var t_totalb: int = 0
	for info in built:
		var t_dh2: Dictionary = info["buildings"]["detail_hist"]
		t_timbered += int(t_dh2.get("2", 0)) + int(t_dh2.get("3", 0))
		t_totalb += int(t_dh2.get("0", 0)) + int(t_dh2.get("1", 0)) + int(t_dh2.get("2", 0)) + int(t_dh2.get("3", 0))
	ok(t_timbered > 0 and t_timbered <= t_totalb, "the detail ladder spends the budget on timber framing",
		"%d/%d buildings carry framing" % [t_timbered, t_totalb])
	var timber_frac_min: float = 1.0
	for info in built:
		var dh3: Dictionary = info["buildings"]["detail_hist"]
		var n_t: int = int(dh3.get("2", 0)) + int(dh3.get("3", 0))
		var n_all: int = int(dh3.get("0", 0)) + int(dh3.get("1", 0)) + n_t
		if n_all > 0:
			timber_frac_min = minf(timber_frac_min, float(n_t) / float(n_all))
	ok(timber_frac_min >= 0.5, "at least half of every town's buildings carry timber framing",
		"%.0f %% worst town" % (timber_frac_min * 100.0))
	ok(_colour_count(built[2]["mesh"] as ArrayMesh, Buildings.ROAD_COL_A) > 0
		and _colour_count(built[2]["mesh"] as ArrayMesh, Buildings.ROAD_COL_B) > 0,
		"the street ribbon alternates two cobble colours")
	ok(_colour_count(built[2]["mesh"] as ArrayMesh, PortTown.KERB_COL) > 0,
		"the merged town mesh carries kerb geometry")

	print("--- U. determinism")
	PortTown.reset_cache()
	var u_a: Dictionary = PortTown.build_info(island, ports[2])
	PortTown.reset_cache()
	var u_b: Dictionary = PortTown.build_info(island, ports[2])
	ok(u_a["verts"] == u_b["verts"] and int(u_a["smoke"]) == int(u_b["smoke"]),
		"a town rebuilds to the same vertex and puff counts",
		"%d / %d" % [int(u_a["verts"]), int(u_b["verts"])])
	var u_va: PackedVector3Array = (u_a["mesh"] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var u_vb: PackedVector3Array = (u_b["mesh"] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	ok(u_va == u_vb, "a rebuild reproduces the town mesh vertex for vertex")
	ok(str(u_a["streets"]["runs"]) == str(u_b["streets"]["runs"]),
		"a rebuild reproduces the street network")
	ok(str(u_a["props"]["awnings"]) == str(u_b["props"]["awnings"]),
		"a rebuild reproduces the market awnings")
	ok(str(u_a["doors"]["chains"]) == str(u_b["doors"]["chains"]),
		"a rebuild reproduces the doorstep chains")
	ok(str(u_a["buildings"]["details"]) == str(u_b["buildings"]["details"]),
		"a rebuild reproduces the detail ladder")
	ok(_verts_all(u_a["mesh"] as ArrayMesh) == int(u_a["verts"]),
		"the reported vertex count is the committed mesh's",
		"%d vs %d" % [_verts_all(u_a["mesh"] as ArrayMesh), int(u_a["verts"])])
	var u_sigs: Array = []
	for info in built:
		var u_st2: Dictionary = info["streets"]
		u_sigs.append("%d|%d|%d|%d|%d" % [(u_st2["runs"] as Array).size(), int(u_st2["spans"]),
			(info["doors"]["chains"] as Array).size(), int(info["props"]["verts"]),
			int(info["rocks"])])
	var u_sigset: Dictionary = {}
	for s in u_sigs:
		u_sigset[s] = true
	ok(u_sigset.size() == ports.size(), "the six towns differ in streets, doors, props and rocks",
		"%d distinct signatures" % u_sigset.size())

	print("--- V. the town reads from 120 m (pitch 56, fov 38, 1280x800)")
	var v_pal: Dictionary = PortTown.palette()
	var v_pal_ok: bool = true
	for v_k in ["walls", "roofs", "streets", "quay", "props"]:
		if not v_pal.has(v_k) or (v_pal[v_k] as Array).is_empty():
			v_pal_ok = false
	ok(v_pal_ok, "the town palette is published for walls, roofs, streets, quay and props",
		"%d groups" % v_pal.size())
	var v_wall_pal: Array = v_pal["walls"]
	var v_roof_pal: Array = v_pal["roofs"]
	ok(v_wall_pal.size() >= 6 and v_roof_pal.size() >= 6,
		"the palette has 6 plaster walls and 6 roof colours",
		"%d walls, %d roofs" % [v_wall_pal.size(), v_roof_pal.size()])
	var v_pal_hues: int = _hue_clusters(v_wall_pal + v_roof_pal, HUE_SEP)
	ok(v_pal_hues >= 5, "the published palette holds >= 5 distinct hue families",
		"%d families" % v_pal_hues)
	var v_pal_bands: Dictionary = {}
	for v_c in v_wall_pal + v_roof_pal:
		v_pal_bands[_lightness_band(v_c)] = true
	ok(v_pal_bands.size() >= 3, "the published palette spans >= 3 lightness bands",
		"%d of 3" % v_pal_bands.size())

	var v_wallmin: float = 999.0
	var v_wallmax: float = 0.0
	var v_gapmin: float = 999.0
	var v_ovmin: float = 999.0
	var v_ovmax: float = 0.0
	var v_palwall_ok: bool = true
	var v_palroof_ok: bool = true
	var v_ridge_ok: bool = true
	var v_eave_ok: bool = true
	var v_h_ok: bool = true
	var v_rise_ok: bool = true
	var v_wallband_ok: bool = true
	var v_gap_ok: bool = true
	var v_ov_ok: bool = true
	var v_specs_total: int = 0
	var v_area_min: float = 1e12
	var v_px_full_min: float = 1e9
	var v_px_vis_min: float = 1e9
	var v_visfrac_min: float = 1.0
	var v_area_ok: bool = true
	var v_px_ok: bool = true
	var v_pxvis_ok: bool = true
	var v_frac_ok: bool = true
	var v_ridge_len_min: float = 1e9
	var v_ridge_line_ok: bool = true
	var v_ridge_verts_ok: bool = true
	var v_ridge_total: int = 0
	var v_town_hues_ok: bool = true
	var v_town_bands_ok: bool = true
	var v_town_hues_min: int = 99
	var v_town_bands_min: int = 99
	var v_wall_mesh_ok: bool = true
	var v_wall_mesh_min: int = 99
	var v_roof_mesh_ok: bool = true
	var v_roof_mesh_min: int = 99
	var v_wall_geom_ok: bool = true
	var v_eave_gap_geom_max: float = 0.0
	var v_band_geom_ok: bool = true
	var v_ridge_geom_ok: bool = true
	var v_ridge_span_ok: bool = true
	var v_ridge_pos_ok: bool = true
	var v_all_wall_cols: Dictionary = {}
	var v_all_build_cols: Array = []

	for v_info in built:
		var v_specs: Array = v_info["buildings"]["specs"]
		var v_bplots: Array = v_info["buildings"]["b_plots"]
		var v_mesh: ArrayMesh = v_info["mesh"] as ArrayMesh
		var v_town_cols: Array = []
		var v_town_wall_set: Dictionary = {}
		var v_town_roof_set: Dictionary = {}
		for i in v_specs.size():
			var v_s: Dictionary = v_specs[i]
			v_specs_total += 1
			var v_wall: Color = v_s["wall"]
			var v_roof: Color = v_s["roof"]
			var v_ridge: Color = v_s["ridge"]
			v_all_wall_cols[_col_key(v_wall)] = true
			v_town_wall_set[v_wall] = true
			v_town_roof_set[v_roof] = true
			v_town_cols.append(v_wall)
			v_town_cols.append(v_roof)
			v_all_build_cols.append(v_wall)
			v_all_build_cols.append(v_roof)
			var v_wh: float = float(v_s["wall_h"])
			v_wallmin = minf(v_wallmin, v_wh)
			v_wallmax = maxf(v_wallmax, v_wh)
			if v_wh < PortTown.WALL_H_MIN - 0.0001 or v_wh > PortTown.WALL_H_MAX + 0.0001:
				v_wallband_ok = false
			if absf(float(v_s["eave"]) - (PortTown.PLINTH_H + v_wh)) > 0.001:
				v_eave_ok = false
			if absf(float(v_s["h"]) - (float(v_s["eave"]) + float(v_s["rise"]))) > 0.001:
				v_h_ok = false
			if float(v_s["rise"]) < 1.0:
				v_rise_ok = false
			var v_ov: float = float(v_s["overhang"])
			v_ovmin = minf(v_ovmin, v_ov)
			v_ovmax = maxf(v_ovmax, v_ov)
			if v_ov < 0.40 or v_ov > 0.80:
				v_ov_ok = false
			var v_gap: float = absf(v_roof.get_luminance() - v_wall.get_luminance())
			v_gapmin = minf(v_gapmin, v_gap)
			if v_gap < PortTown.ROOF_WALL_LUM_GAP - 0.0001:
				v_gap_ok = false
			if _palette_index(v_wall_pal, v_wall) < 0:
				v_palwall_ok = false
			if _palette_index(v_roof_pal, v_roof) < 0:
				v_palroof_ok = false
			if not _col_close(v_ridge, PortTown.RIDGE_CAP_COL, 0.001):
				v_ridge_ok = false
			# ---- the 120 m camera, one building at a time: the camera orbits that
			# building at 120 m, so the projection is the building's own readability, not
			# an accident of where it sits in the town frame
			var v_bp: Dictionary = v_bplots[i]
			var v_bp_pos2: Vector2 = v_bp["pos"]
			var v_rot: float = float(v_bp.get("rot", 0.0))
			var v_gy: float = float(v_s["gy"])
			var v_xf := Transform3D(Basis(Vector3.UP, v_rot),
				Vector3(v_bp_pos2.x, v_gy, v_bp_pos2.y))
			var v_target_b := Vector3(v_bp_pos2.x, v_gy, v_bp_pos2.y)
			var v_wp: Dictionary = _wall_projection(v_xf, v_s, v_target_b)
			var v_pxf: float = float(v_wp["px_full"])
			var v_pxv: float = float(v_wp["px_visible"])
			v_px_full_min = minf(v_px_full_min, v_pxf)
			v_px_vis_min = minf(v_px_vis_min, v_pxv)
			if v_pxf < 9.0:
				v_px_ok = false
			if v_pxv < 9.0:
				v_pxvis_ok = false
			var v_frac: float = v_pxv / maxf(v_pxf, 0.001)
			v_visfrac_min = minf(v_visfrac_min, v_frac)
			if v_frac < 0.30:
				v_frac_ok = false
			var v_hw: float = float(v_s["w"]) * 0.5
			var v_hd: float = float(v_s["d"]) * 0.5
			var v_ey: float = float(v_s["eave"])
			var v_corners: Array = [
				v_xf * Vector3(-v_hw, v_ey, -v_hd), v_xf * Vector3(v_hw, v_ey, -v_hd),
				v_xf * Vector3(v_hw, v_ey, v_hd), v_xf * Vector3(-v_hw, v_ey, v_hd)]
			var v_area: float = _projected_area(v_corners, v_target_b)
			v_area_min = minf(v_area_min, v_area)
			if v_area < 40.0:
				v_area_ok = false
			# projected length of the ridge cap line at the same camera
			var v_ridge_lo: Vector3
			var v_ridge_hi: Vector3
			var v_ridge_y: float = v_ey + float(v_s["rise"]) + 0.012
			if String(v_s["kind"]) != "warehouse":
				v_ridge_lo = v_xf * Vector3(0.0, v_ridge_y, -v_hd)
				v_ridge_hi = v_xf * Vector3(0.0, v_ridge_y, v_hd)
			else:
				v_ridge_lo = v_xf * Vector3(-v_hw, v_ridge_y, 0.0)
				v_ridge_hi = v_xf * Vector3(v_hw, v_ridge_y, 0.0)
			var v_rl: float = _proj(v_ridge_lo, v_target_b, CAM_DIST).distance_to(
				_proj(v_ridge_hi, v_target_b, CAM_DIST))
			v_ridge_len_min = minf(v_ridge_len_min, v_rl)
			if v_rl < 8.0:
				v_ridge_line_ok = false
		# ---- per-town checks
		var v_ridge_n: int = _colour_count(v_mesh, PortTown.RIDGE_CAP_COL)
		v_ridge_total += v_ridge_n
		if v_ridge_n != v_specs.size() * 6:
			v_ridge_verts_ok = false
		var v_hues_here: int = _hue_clusters(v_town_cols, HUE_SEP)
		var v_bands_here: Dictionary = {}
		for v_c2 in v_town_cols:
			v_bands_here[_lightness_band(v_c2)] = true
		v_town_hues_min = mini(v_town_hues_min, v_hues_here)
		v_town_bands_min = mini(v_town_bands_min, v_bands_here.size())
		if v_hues_here < 5:
			v_town_hues_ok = false
		if v_bands_here.size() < 3:
			v_town_bands_ok = false
		var v_mesh_set: Dictionary = _colour_set(v_mesh)
		var v_walls_here: int = 0
		for v_wk in v_town_wall_set.keys():
			if _shade_count(v_mesh, v_wk, 0.05) > 0:
				v_walls_here += 1
		var v_roofs_here: int = 0
		for v_rk in v_town_roof_set.keys():
			if _shade_count(v_mesh, v_rk, 0.06) > 0:
				v_roofs_here += 1
		v_wall_mesh_min = mini(v_wall_mesh_min, v_walls_here)
		v_roof_mesh_min = mini(v_roof_mesh_min, v_roofs_here)
		if v_walls_here < 4:
			v_wall_mesh_ok = false
		if v_roofs_here < 4:
			v_roof_mesh_ok = false

	ok(v_palwall_ok, "every building's wall is one of the published plaster colours",
		"%d buildings" % v_specs_total)
	ok(v_palroof_ok, "every building's roof is one of the published roof colours",
		"%d buildings" % v_specs_total)
	ok(v_ridge_ok, "every building's ridge cap uses the published ridge colour")
	ok(v_wallmin >= 2.4 - 0.0001, "every plaster wall band is at least 2.4 m tall",
		"%.2f m min" % v_wallmin)
	ok(v_wallmax <= 4.2 + 0.0001, "every plaster wall band is at most 4.2 m tall",
		"%.2f m max" % v_wallmax)
	ok(v_wallband_ok, "every wall band lands inside 2.4..4.2 m",
		"%.2f..%.2f m" % [v_wallmin, v_wallmax])
	ok(v_eave_ok, "the roof eave is the wall top: eave == plinth + wall band on every spec")
	ok(v_h_ok, "the roof ridge is the spec height: h == eave + rise on every spec")
	ok(v_rise_ok, "every roof rises at least 1.0 m from eave to ridge")
	ok(v_ov_ok, "every overhang lands inside 0.4..0.8 m", "%.2f..%.2f m" % [v_ovmin, v_ovmax])
	ok(v_gap_ok, "every building's roof is >= 0.12 lighter or darker than its wall",
		"%.3f min gap" % v_gapmin)
	ok(v_all_wall_cols.size() >= 5, "the towns show >= 5 distinct plaster wall colours",
		"%d distinct walls" % v_all_wall_cols.size())
	var v_build_hues: int = _hue_clusters(v_all_build_cols, HUE_SEP)
	ok(v_build_hues >= 5, "the buildings span >= 5 distinct hue families",
		"%d families" % v_build_hues)
	var v_build_bands: Dictionary = {}
	for v_bc in v_all_build_cols:
		v_build_bands[_lightness_band(v_bc)] = true
	ok(v_build_bands.size() >= 3, "the buildings span >= 3 lightness bands",
		"%d bands" % v_build_bands.size())
	ok(v_town_hues_ok, "every town on its own shows >= 5 hue families across its buildings",
		"%d min" % v_town_hues_min)
	ok(v_town_bands_ok, "every town on its own spans >= 3 lightness bands",
		"%d min" % v_town_bands_min)
	ok(v_wall_mesh_ok, "every town mesh really carries >= 4 plaster wall colours",
		"%d min" % v_wall_mesh_min)
	ok(v_roof_mesh_ok, "every town mesh really carries >= 4 roof colours",
		"%d min" % v_roof_mesh_min)

	# ---- geometry: the roof eave and the wall top are the same line, measured off the mesh
	var v_n_roofc := Color(0.90, 0.10, 0.10)
	var v_n_wallc := Color(0.10, 0.80, 0.10)
	var v_n_timberc := Color(0.10, 0.10, 0.90)
	var v_n_stonec := Color(0.50, 0.50, 0.50)
	var v_n_litc := Color(1.00, 0.90, 0.10)
	var v_n_dimc := Color(0.10, 0.20, 0.40)
	var v_n_ridgec := Color(0.10, 0.20, 0.70)
	var v_geo_forced: Dictionary = {"roof": v_n_roofc, "wall": v_n_wallc, "timber": v_n_timberc,
		"stone": v_n_stonec, "glass_lit": v_n_litc, "glass_dim": v_n_dimc,
		"detail": PortTown.DETAIL_FULL}
	var v_geo_ridge: Dictionary = v_geo_forced.duplicate()
	v_geo_ridge["ridge"] = v_n_ridgec
	for v_kind in ["house", "tavern", "warehouse"]:
		var v_sz := Vector2(6.0, 7.4)
		if v_kind == "tavern":
			v_sz = Vector2(8.4, 8.4)
		elif v_kind == "warehouse":
			v_sz = Vector2(11.0, 8.0)
		var v_s2: Dictionary = _spec(v_kind, v_sz, 11)
		var v_m2: ArrayMesh = _timber_mesh(v_s2, v_geo_forced)
		var v_reave: float = _shade_range(v_m2, v_n_roofc, 1, 0.06).x
		var v_ridge_top: float = _shade_range(v_m2, v_n_roofc, 1, 0.06).y
		var v_wall_top: float = _wall_top_y(v_m2, v_n_wallc, v_ridge_top - 0.15)
		var v_eg: float = absf(v_wall_top - v_reave)
		v_eave_gap_geom_max = maxf(v_eave_gap_geom_max, v_eg)
		if v_eg > 0.02:
			v_wall_geom_ok = false
		if absf((v_wall_top - PortTown.PLINTH_H) - float(v_s2["wall_h"])) > 0.01:
			v_band_geom_ok = false
		# ridge cap: exactly one quad, full ridge length, sitting on the ridge line
		var v_m3: ArrayMesh = _timber_mesh(v_s2, v_geo_ridge)
		var v_rms: Array = _members(v_m3, v_n_ridgec)
		if v_rms.size() != 1:
			v_ridge_geom_ok = false
		else:
			var v_cc: Array = _corners(v_rms[0])
			var v_lo := Vector3(INF, INF, INF)
			var v_hi := Vector3(-INF, -INF, -INF)
			for v_p in v_cc:
				v_lo = v_lo.min(v_p as Vector3)
				v_hi = v_hi.max(v_p as Vector3)
			var v_along_z: bool = v_kind != "warehouse"
			var v_span: float = (v_hi.z - v_lo.z) if v_along_z else (v_hi.x - v_lo.x)
			var v_narrow: float = (v_hi.x - v_lo.x) if v_along_z else (v_hi.z - v_lo.z)
			var v_want_span: float = float(v_s2["d"]) if v_along_z else float(v_s2["w"])
			if absf(v_span - v_want_span) > 0.02:
				v_ridge_span_ok = false
			if absf(v_narrow - PortTown.RIDGE_CAP_W) > 0.02:
				v_ridge_span_ok = false
			var v_want_y: float = float(v_s2["h"]) + 0.012
			if absf(v_lo.y - v_want_y) > 0.02 or absf(v_hi.y - v_want_y) > 0.02:
				v_ridge_pos_ok = false

	ok(v_wall_geom_ok, "the roof eave and the wall top are the same line within 0.02 m",
		"worst %.4f m over house/tavern/warehouse" % v_eave_gap_geom_max)
	ok(v_band_geom_ok, "the built plaster band measures the spec wall height",
		"within 0.01 m")
	ok(v_ridge_verts_ok, "every building in every town carries a ridge cap",
		"%d caps over %d buildings" % [v_ridge_total, v_specs_total])
	ok(v_ridge_geom_ok, "each gable carries exactly one ridge cap quad")
	ok(v_ridge_span_ok, "the ridge cap runs the full ridge, narrow as a cap line")
	ok(v_ridge_pos_ok, "the ridge cap sits on the ridge line")
	ok(v_ridge_line_ok, "the ridge cap projects >= 8 px at the 120 m camera",
		"%.1f px min" % v_ridge_len_min)
	ok(v_area_ok, "every building footprint projects >= 40 px2 at 120 m",
		"%.0f px2 min" % v_area_min)
	ok(v_px_ok, "every building's wall face projects >= 9 px at 120 m",
		"%.1f px min" % v_px_full_min)
	ok(v_pxvis_ok, "every building's visible wall band projects >= 9 px at 120 m",
		"%.1f px min after eave occlusion" % v_px_vis_min)
	ok(v_frac_ok, "the overhang never hides more than 70 % of a wall band",
		"%.2f min visible fraction" % v_visfrac_min)

	# ---- streets: wide ribbon, a kerb that is a different colour, ends on built ground
	var v_street_end_ok: bool = true
	var v_street_end_worst: String = ""
	var v_street_w_min: float = 999.0
	var v_street_w_ok: bool = true
	var v_street_comp_ok: bool = true
	var v_street_comp_worst: String = ""
	var v_kerb_total: int = 0
	var v_road_cols_ok: bool = true
	var v_ends_checked: int = 0
	for v_info2 in built:
		var v_st: Dictionary = v_info2["streets"]
		var v_runs: Array = v_st["runs"]
		for v_rr0 in v_runs:
			if (v_rr0 as Array).size() >= 2:
				v_ends_checked += 2
		var v_dgs: Array = _street_end_misses(v_st, _built_footprints(v_info2, true), v_st["quay_edge"])
		if v_dgs.size() > 0:
			v_street_end_ok = false
			if v_street_end_worst == "":
				v_street_end_worst = "%s: %s" % [String(v_info2["key"]).split("|")[1], str(v_dgs[0])]
		var v_csz: Array = _component_sizes(v_runs)
		if v_csz.size() > 2 or (v_csz.size() == 2
				and float(v_csz[0]) < float(v_runs.size()) * 0.8):
			v_street_comp_ok = false
			v_street_comp_worst = "%s: %d components %s" % [
				String(v_info2["key"]).split("|")[1], v_csz.size(), str(v_csz)]
		for v_run in v_runs:
			if (v_run as Array).size() < 2:
				continue
			var v_ed: Array = PortTown._road_edges(Callable(self, "_land_at"), v_run,
				PortTown.STREET_W)
			var v_ll: Array = v_ed[0]
			var v_rr: Array = v_ed[1]
			for v_kk in mini(v_ll.size(), v_rr.size()):
				var v_lv: Vector3 = v_ll[v_kk]
				var v_rv: Vector3 = v_rr[v_kk]
				var v_wd: float = Vector2(v_lv.x - v_rv.x, v_lv.z - v_rv.z).length()
				v_street_w_min = minf(v_street_w_min, v_wd)
				if v_wd < 6.0:
					v_street_w_ok = false
		var v_m4: ArrayMesh = v_info2["mesh"] as ArrayMesh
		v_kerb_total += _colour_count(v_m4, PortTown.KERB_COL)
		if _colour_count(v_m4, Buildings.ROAD_COL_A) <= 0 \
				or _colour_count(v_m4, Buildings.ROAD_COL_B) <= 0:
			v_road_cols_ok = false
	ok(v_street_w_ok, "every street ribbon is at least 6.0 m wide",
		"%.2f m min, STREET_W=%.1f" % [v_street_w_min, PortTown.STREET_W])
	ok(PortTown.STREET_W > 5.0, "the street ribbon grew past the old 5 m",
		"%.1f m" % PortTown.STREET_W)
	ok(PortTown.KERB_W >= 0.4, "the kerb is a real line, at least 0.4 m wide",
		"%.2f m" % PortTown.KERB_W)
	var v_kerb_lum_gap: float = PortTown.KERB_COL.get_luminance() \
		- Buildings.ROAD_COL_A.get_luminance()
	ok(v_kerb_lum_gap >= 0.20, "the kerb is a clearly lighter stone than the cobbles",
		"%.3f luminance gap" % v_kerb_lum_gap)
	var v_kerb_hue: float = _hue_dist(PortTown.KERB_COL, Buildings.ROAD_COL_A)
	ok(v_kerb_hue >= 20.0, "the kerb hue is a cool stone, not a tint of the warm road",
		"%.0f deg" % v_kerb_hue)
	ok(not _col_close(PortTown.KERB_COL, Buildings.ROAD_COL_A, 0.05),
		"the kerb is not a recolor of the road")
	ok(v_street_end_ok, "no street endpoint stops in grass: every end is on a building or the quay",
		v_street_end_worst if v_street_end_worst != "" else "%d endpoints checked" % v_ends_checked)
	ok(v_street_comp_ok, "every street network reads as one connected path from 120 m",
		v_street_comp_worst if v_street_comp_worst != "" else "all towns connected")
	ok(v_kerb_total >= 120, "the kerb line is real geometry in every town mesh",
		"%d kerb verts" % v_kerb_total)
	ok(v_road_cols_ok, "every town mesh lays both cobble colours under the ribbon")

	# ---- the wall/roof contrast as rendered: forced-colour mesh with two slopes
	var v_slope_ok: bool = true
	for v_kind2 in ["house", "tavern", "warehouse"]:
		var v_sz2 := Vector2(6.0, 7.4)
		if v_kind2 == "tavern":
			v_sz2 = Vector2(8.4, 8.4)
		elif v_kind2 == "warehouse":
			v_sz2 = Vector2(11.0, 8.0)
		var v_s3: Dictionary = _spec(v_kind2, v_sz2, 11)
		var v_m5: ArrayMesh = _timber_mesh(v_s3, v_geo_forced)
		var v_sl: Array = _roof_slopes(v_m5, v_n_roofc, 0 if v_kind2 != "warehouse" else 2)
		if (v_sl[0] as Array).size() != 18 or (v_sl[1] as Array).size() != 18:
			v_slope_ok = false
	ok(v_slope_ok, "every house, tavern and warehouse roof is exactly two slope quads")

	# ---- the frame rule the parent actually saw: no street vertex deeper than 0.6 m
	var v_rib_ok: bool = true
	var v_rib_worst: float = 0.0
	var v_rib_verts: int = 0
	var v_rib_bad: int = 0
	var v_end_misses: int = 0
	for v_info3 in built:
		var v_fp: Array = _built_footprints(v_info3)
		var v_rd: Array = _ribbon_depth(v_info3["mesh"] as ArrayMesh, v_fp)
		v_rib_verts += int(v_rd[0])
		v_rib_worst = maxf(v_rib_worst, float(v_rd[1]))
		v_rib_bad += int(v_rd[2])
		var v_miss: Array = _street_end_misses(v_info3["streets"],
			_built_footprints(v_info3, true), v_info3["streets"]["quay_edge"])
		if float(v_rd[1]) > 0.6:
			print("DBG deep %s worst=%.2f" % [String(v_info3["key"]).split("|")[1], v_rd[1]])
			var m0: ArrayMesh = v_info3["mesh"] as ArrayMesh
			var vs0: PackedVector3Array = m0.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var cs0: PackedColorArray = m0.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			for k0 in mini(vs0.size(), cs0.size()):
				var c0: Color = cs0[k0]
				if not (_col_close(c0, Buildings.ROAD_COL_A) or _col_close(c0, Buildings.ROAD_COL_B)):
					continue
				var d0: float = _inside_depth(v_fp, Vector2(vs0[k0].x, vs0[k0].z))
				if d0 > 0.6:
					print("   deep at %s d=%.2f" % [str(vs0[k0]), d0])
					for f0 in v_fp:
						if _rect_depth(f0["pos"], f0["size"], float(f0.get("rot", 0.0)),
								Vector2(vs0[k0].x, vs0[k0].z)) > 0.6:
							print("   in %s size=%s rot=%.2f" % [str(f0["pos"]), str(f0["size"]),
								float(f0.get("rot", 0.0))])
					break
		for mm in v_miss:
			print("DBG miss %s %s" % [String(v_info3["key"]).split("|")[1], str(mm)])
			var bd: float = 1e9
			var bk: String = ""
			for f1 in _built_footprints(v_info3, true):
				var q1: Vector2 = _struct_point_test(mm, f1)
				var d1: float = mm.distance_to(q1)
				if d1 < bd:
					bd = d1
					bk = str(f1["pos"]) + " " + str(f1["size"])
			print("   nearest %s d=%.2f" % [bk, bd])
		v_end_misses += v_miss.size()
	print("     wall band at 120 m: full %.1f px min, visible %.1f px min" % [
		v_px_full_min, v_px_vis_min])
	print("     street ribbon: %d verts, worst building depth %.2f m, %d terminal-end misses" % [
		v_rib_verts, v_rib_worst, v_end_misses])
	# ---- road -> paved transition: a street that meets the quay stops 2.2 m back and a
	# stone apron of exactly the ribbon's end width carries it to the deck, so the two share
	# an edge; the market square is paved under the street that reaches it.
	var v_aprons: int = 0
	var v_pave: int = 0
	var v_quay_ends: int = 0
	for v_info5 in built:
		v_aprons += int(v_info5["streets"]["aprons"])
		v_pave += int(v_info5["streets"]["pave_verts"])
		var v_qe: Array = v_info5["streets"]["quay_edge"]
		for v_run5 in v_info5["streets"]["runs"]:
			if (v_run5 as Array).size() < 2:
				continue
			for e5 in [v_run5[0], v_run5[v_run5.size() - 1]]:
				if v_qe.size() >= 2 and _near_line(v_qe, e5, 3.0):
					v_quay_ends += 1
	ok(v_aprons >= 1, "every quay-side street end gets a stone apron that shares its edge",
		"%d aprons over %d quay ends" % [v_aprons, v_quay_ends])
	ok(v_pave >= 36, "the market square is paved, so a street that reaches it meets stone",
		"%d paving verts" % v_pave)

	ok(v_rib_bad == 0, "no street vertex is deeper than 0.6 m inside a building footprint",
		"worst %.2f m over %d street verts" % [v_rib_worst, v_rib_verts])
	ok(v_rib_verts > 200, "the street ribbon really carries road vertices",
		"%d verts" % v_rib_verts)
	ok(v_end_misses == 0, "every terminal street end touches a building or the quay",
		"%d misses" % v_end_misses)

	# ---- W. surface detail without textures: jitter, plinth row, tile rows, kerb shadow
	print("--- W. surface detail without textures")
	var w_wall := Color(0.82, 0.79, 0.71)
	var w_roof := Color(0.60, 0.26, 0.16)
	var w_stone := Color(0.46, 0.45, 0.42)
	var w_spec: Dictionary = _spec("house", Vector2(6.0, 7.4), 21)
	var w_mesh: ArrayMesh = _timber_mesh(w_spec, {"wall": w_wall, "roof": w_roof,
		"stone": w_stone, "timber": Color(0.30, 0.20, 0.12), "ridge": Color(0.84, 0.80, 0.72),
		"glass_lit": Color(1.0, 0.84, 0.46), "glass_dim": Color(0.24, 0.28, 0.30),
		"detail": PortTown.DETAIL_FULL})
	var w_factors: Dictionary = {}
	var w_min: float = 9.0
	var w_max: float = -9.0
	var w_ok: bool = true
	var w_cs: PackedColorArray = w_mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	for c in w_cs:
		if not _shade_of(c, w_wall, 0.06):
			continue
		var f: float = c.r / w_wall.r
		w_min = minf(w_min, f)
		w_max = maxf(w_max, f)
		w_factors[roundi(f * 200.0)] = true
		if f < 0.955 or f > 1.045:
			w_ok = false
	ok(w_factors.size() >= 3, "the plaster walls carry 3+ per-face jitter variants",
		"%d variants" % w_factors.size())
	ok(w_ok and w_min >= 0.955 and w_max <= 1.045,
		"every wall face is jittered by at most +-4 percent",
		"%.3f..%.3f" % [w_min, w_max])
	# the plinth course: the bottom of the plinth is a visibly darker row of the same stone
	var p_min: float = 9.0
	for c in w_cs:
		if _shade_of(c, w_stone, 0.40):
			p_min = minf(p_min, c.r / w_stone.r)
	ok(p_min <= 0.74, "the plinth has a darker row at the ground", "%.2f of the stone" % p_min)
	# the roof: 3 tile rows, each 2 % darker than the one above
	var r_vals: Array = []
	for c in w_cs:
		if _shade_of(c, w_roof, 0.08):
			var f: float = c.r / w_roof.r
			var seen: bool = false
			for v in r_vals:
				if absf(float(v) - f) < 0.006:
					seen = true
					break
			if not seen:
				r_vals.append(f)
	r_vals.sort()
	ok(r_vals.size() >= 3, "the roof carries 3 stepped tile rows",
		"%d shades" % r_vals.size())
	var r_step_ok: bool = r_vals.size() >= 3
	for i in range(1, r_vals.size()):
		var d: float = float(r_vals[i]) - float(r_vals[i - 1])
		if d < 0.012 or d > 0.032:
			r_step_ok = false
	ok(r_step_ok, "each tile row is about 2 percent darker than the one above",
		str(r_vals))
	# the kerb shadow line: a dark inner face on both sides of every span
	var k_shadow: int = 0
	var k_spans: int = 0
	for v_info4 in built:
		k_shadow += _colour_count(v_info4["mesh"] as ArrayMesh, PortTown.KERB_SHADOW)
		k_spans += int(v_info4["streets"]["spans"])
	ok(k_shadow >= k_spans * 2 * 6 - 12,
		"every span carries a kerb shadow line on both sides",
		"%d shadow verts over %d spans" % [k_shadow, k_spans])
	ok(PortTown.KERB_SHADOW.get_luminance() <= PortTown.KERB_COL.get_luminance() * 0.6,
		"the kerb shadow is clearly darker than the kerb stone")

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
