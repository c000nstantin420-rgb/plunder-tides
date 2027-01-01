extends SceneTree
## Geometry sanity probe for the town mesh: NaNs, degenerate quads, upside-down faces,
## and where the new detail actually landed. Not part of the suite: run by hand.
##   godot --headless --path . --script tools/probe_town_sanity.gd

const PortTown = preload("res://scripts/render/port_town.gd")
const Buildings = preload("res://scripts/render/buildings.gd")


class Island extends RefCounted:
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
		return radius * (1.0 - 0.15 / peak)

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


func _col_close(a: Color, b: Color, tol: float = 0.008) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


func _initialize() -> void:
	var island := Island.new(Vector2(0, 0), 260.0, 18.0)
	var shore_r: float = island.shore_radius()
	var ports: Array = [
		{"id": "port_small", "pos": Vector2(-shore_r - 40.0, 0), "type": "village", "size": 1},
		{"id": "port_big", "pos": Vector2(0, shore_r + 46.0), "type": "trading", "size": 3},
		{"id": "port_haven", "pos": Vector2(shore_r + 42.0, 0), "type": "haven", "size": 5},
	]
	for p in ports:
		p["name"] = p["id"]
		p["faction"] = "neutral"
		p["services"] = ["market"]
		var info: Dictionary = PortTown.build_info(island, p)
		var mesh: ArrayMesh = info["mesh"]
		var vs: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var cs: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var nan: int = 0
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for v in vs:
			if is_nan(v.x) or is_nan(v.y) or is_nan(v.z) or is_inf(v.x) or is_inf(v.y) or is_inf(v.z):
				nan += 1
			lo = lo.min(v)
			hi = hi.max(v)
		# degenerate triangles: all three corners within 1 mm
		var degen: int = 0
		for i in range(0, vs.size() - 2, 3):
			if vs[i].distance_to(vs[i + 1]) < 0.001 and vs[i + 1].distance_to(vs[i + 2]) < 0.001:
				degen += 1
		# how the vertex budget is spent, by colour family
		var fam: Dictionary = {}
		for c in cs:
			var key: String = c.to_html(false)
			fam[key] = int(fam.get(key, 0)) + 1
		var timber_n: int = _family(cs, Buildings.C_WOOD_DARK) + _family(cs, Buildings.C_WOOD)
		var glass_n: int = _family(cs, Buildings.C_GLASS) + _family(cs, Buildings.C_GLASS_DIM)
		print("--- %s verts=%d nan=%d degen=%d aabb=(%.0f,%.0f,%.0f)" % [p["id"], vs.size(), nan,
			degen, hi.x - lo.x, hi.y - lo.y, hi.z - lo.z])
		print("    kerb=%d road=%d step=%d path=%d timber=%d glass=%d bollard=%d lamp=%d sign=%d rock=%d" % [
			_family(cs, PortTown.KERB_COL), _family(cs, Buildings.ROAD_COL_A),
			_family(cs, PortTown.STEP_COL), _family(cs, PortTown.PATH_COL), timber_n, glass_n,
			_family(cs, PortTown.BOLLARD_COL), _family(cs, PortTown.LAMP_COL),
			_family(cs, PortTown.SIGN_COL), _family(cs, PortTown.ROCK_COL)])
		print("    distinct colours: %d" % fam.size())
	quit(0)


func _family(cs: PackedColorArray, col: Color) -> int:
	var n: int = 0
	for c in cs:
		if _col_close(c, col):
			n += 1
	return n
