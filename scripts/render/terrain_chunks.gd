extends Node3D
## Streams terrain chunks around the focus. Each chunk is one ArrayMesh sampled from
## WorldGen.height, coloured by altitude band, subdivided along the waterline and
## dressed with palms / rocks / bushes merged straight into the same mesh.
##
## Land and a shallow ring under the waterline are emitted; deeper cells are skipped,
## the water sheet covers them. One material per chunk, colours in vertex data.

const CHUNK := 256.0
const RES := 20  # samples per chunk edge (12.8 m cells)
const STEP: float = 12.8

# --- look bands (metres above sea level) -------------------------------------
const FOAM_Y := 0.12
const WET_Y := 0.35
const BEACH_Y := 1.2
const GRASS_Y := 8.0
const JUNGLE_Y := 18.0
const ROCK_SLOPE := 0.62      # normal.y below this is rock, whatever the height

# --- geometry budget ---------------------------------------------------------
const MAX_VERTS := 12000      # hard cap per chunk, props included
const MAX_LEVEL := 2          # 12.8 m -> 3.2 m edges on the shore
const SHORE_BAND := 0.6       # subdivide cells whose corners straddle this band
const CELL_SKIP := -1.2       # stop emitting below this height (water hides it)
const SURF_DIST := 6.0        # foam band width measured along the ground

# --- props -------------------------------------------------------------------
const Props = preload("res://scripts/render/props.gd")
const PROP_MIN_Y := 1.4
const PROP_COAST := 2.5       # metres inside the waterline, with a safety margin
const PROP_MAX := 90
const PROP_DENSITY := 900.0   # m2 of grass/jungle ground per prop
const PROP_SPACING := 20.0    # candidate grid; the density target trims it

# --- palette -----------------------------------------------------------------
const C_FOAM := Color(0.96, 0.97, 0.94)
const C_WET := Color(0.47, 0.41, 0.29)
const C_BEACH := Color(0.87, 0.80, 0.61)
const C_GRASS := Color(0.33, 0.48, 0.21)
const C_JUNGLE := Color(0.15, 0.29, 0.13)
const C_ROCK := Color(0.40, 0.39, 0.36)
const C_SLOPE := Color(0.31, 0.30, 0.27)
const C_DAMP := Color(0.66, 0.60, 0.45)
# Beach sand has to carry a little past BEACH_Y: on these islands the 0.85 m of
# elevation between the wet sand and the grass is only 1-2 m of ground, thinner
# than one 3.2 m shore vertex, so a hard join would paint the beach away.
const BEACH_TOP := 3.0

var world = null
var _chunks: Dictionary = {}
static var _variant_cache: Dictionary = {}
var _mat: StandardMaterial3D
var _pending: Array = []
var _mesh_cache: Dictionary = {}
var _cache_order: Array = []

## One chunk costs 26-65 ms. Building two per update() was fine at 60 fps and a
## 50-130 ms freeze at the 2 fps this box renders; worse, update() used to slice the
## pending queue to two entries, so a crossing threw the rest away and a teleport
## left the destination in open water for seconds. The queue now survives, the ring
## streams nearest-first and a heavy chunk ends the call after one build.
const CHUNK_BUDGET_MS := 20.0

# instrumentation the art test and test_main_glue read
var cache_hits: int = 0
var cache_misses: int = 0
var build_ms: float = 0.0
## Measured cost of the last chunk build. update() consults it so a ring that is
## already expensive is not charged a second heavy chunk in the same frame.
var last_build_ms: float = 0.0
## Chunks built (or placed from the mesh cache) since boot.
var chunks_built: int = 0
## Entries still waiting in the streaming queue after the last update().
var last_build_count: int = 0

# per-chunk scratch
var _ci: int = 0
var _cj: int = 0
var _origin: Vector2 = Vector2.ZERO
var _grid_origin: Vector2 = Vector2.ZERO
var _grid_h: Array = []
var _grid_d: Array = []
var _hcache: Dictionary = {}
var _verts: int = 0
var _tris: int = 0
var _shore_tris: int = 0
var _shore_min_edge: float = INF
var _surf_verts: int = 0
var _bands: Dictionary = {}
## band counters indexed like _BANDS_ORDER (see _count_band)
var _band_n: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0])
var _ccache: Dictionary = {}
var _pcache: Dictionary = {}
var _level: Dictionary = {}
var _max_level: int = 0


func setup(p_world) -> void:
	world = p_world
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.roughness = 0.95
	_mat.metallic = 0.0
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# keep the low-poly facets readable in the top-down light
	_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED


func update(center: Vector2, radius: int = 3) -> void:
	if world == null:
		return
	var ci: int = int(floor(center.x / CHUNK))
	var cj: int = int(floor(center.y / CHUNK))
	var want: Dictionary = {}
	for dj in range(-radius, radius + 1):
		for di in range(-radius, radius + 1):
			if di * di + dj * dj > radius * radius + 1:
				continue
			want["%d:%d" % [ci + di, cj + dj]] = [ci + di, cj + dj]
	# Stickiness: free only chunks more than one ring outside the wanted one. A
	# crossing keeps the ring that is already drawn until the replacement is built,
	# so the sea never shows a hole mid-crossing.
	for k in _chunks.keys():
		var c: Array = _chunks[k]["coord"]
		if absi(c[0] - ci) > radius + 1 or absi(c[1] - cj) > radius + 1:
			var node = _chunks[k]["node"]
			if is_instance_valid(node):
				node.queue_free()
			_chunks.erase(k)
	# Rebuild the pending queue in place: never sliced away. Entries already built
	# or duplicated are dropped, wanted entries from a previous centre are kept,
	# and everything still missing is added. The queue is sorted nearest-first so
	# the ring around the hull fills before its corners.
	var kept: Array = []
	var queued: Dictionary = {}
	for c2 in _pending:
		var k2: String = "%d:%d" % [int(c2[0]), int(c2[1])]
		if _chunks.has(k2) or queued.has(k2):
			continue
		if absi(int(c2[0]) - ci) > radius + 1 or absi(int(c2[1]) - cj) > radius + 1:
			continue
		queued[k2] = true
		kept.append(c2)
	for k in want.keys():
		if _chunks.has(k) or queued.has(k):
			continue
		queued[k] = true
		kept.append(want[k])
	kept.sort_custom(func(a, b) -> bool:
		var da: int = (int(a[0]) - ci) * (int(a[0]) - ci) + (int(a[1]) - cj) * (int(a[1]) - cj)
		var db: int = (int(b[0]) - ci) * (int(b[0]) - ci) + (int(b[1]) - cj) * (int(b[1]) - cj)
		return da < db)
	_pending = kept
	# Build: a heavy chunk (> 20 ms, the measured norm) ends the call after ONE build;
	# a cheap ring may build two while the 20 ms frame budget lasts. The rest stays
	# queued for the next call.
	var max_builds: int = 1 if last_build_ms > CHUNK_BUDGET_MS else 2
	var built: int = 0
	var spent: float = 0.0
	while built < max_builds and spent < CHUNK_BUDGET_MS and not _pending.is_empty():
		var c3: Array = _pending.pop_front()
		var key: String = "%d:%d" % [int(c3[0]), int(c3[1])]
		if _chunks.has(key):
			continue
		var t0: int = Time.get_ticks_usec()
		_build_chunk(int(c3[0]), int(c3[1]), key)
		var dt: float = float(Time.get_ticks_usec() - t0) / 1000.0
		spent += dt
		last_build_ms = dt
		built += 1
		# a chunk over budget is the whole frame's terrain work
		if dt > CHUNK_BUDGET_MS:
			break
	last_build_count = built


func pending_count() -> int:
	return _pending.size()


## Public build entry point for the headless art test (update() is the streaming one).
func build_chunk(ci: int, cj: int) -> Dictionary:
	var key: String = "%d:%d" % [ci, cj]
	if not _chunks.has(key):
		_build_chunk(ci, cj, key)
	return _chunk_stats(key)


## Free a chunk so the next update()/build_chunk() rebuilds it (the mesh cache
## still hands back the same geometry). Useful for tests and for unloading.
func drop_chunk(ci: int, cj: int) -> void:
	var key: String = "%d:%d" % [ci, cj]
	if not _chunks.has(key):
		return
	var node = _chunks[key]["node"]
	if is_instance_valid(node):
		node.queue_free()
	_chunks.erase(key)


func _chunk_stats(key: String) -> Dictionary:
	if not _chunks.has(key):
		return {}
	var e: Dictionary = _chunks[key]
	if e.has("stats"):
		return e["stats"]
	return {"verts": 0, "tris": 0, "empty": true}


# ------------------------------------------------------------------ streaming

func _build_chunk(ci: int, cj: int, key: String) -> void:
	chunks_built += 1
	var ckey: String = "%d:%d:%d" % [_seed(), ci, cj]
	if _mesh_cache.has(ckey):
		cache_hits += 1
		var hit: Dictionary = _mesh_cache[ckey]
		_place(ci, cj, key, hit["mesh"], hit["stats"])
		return
	cache_misses += 1
	var t0: int = Time.get_ticks_usec()
	_begin_chunk(ci, cj)
	var t_grid: int = Time.get_ticks_usec()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in RES:
		for i in RES:
			_emit_cell(st, i, j)
	var t_mesh: int = Time.get_ticks_usec()
	var terrain_verts: int = _verts
	var props_stats: Dictionary = _scatter_props(st)
	var t_props: int = Time.get_ticks_usec()
	if _verts > 0:
		st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	var t_commit: int = Time.get_ticks_usec()
	var stats: Dictionary = {
		"vert_count": _verts,
		"terrain_verts": terrain_verts,
		"prop_verts": _verts - terrain_verts,
		"tris": _tris,
		"bands": _fold_bands(),
		"surf_verts": _surf_verts,
		"shore_tris": _shore_tris,
		"shore_min_edge": (0.0 if _shore_min_edge == INF else _shore_min_edge),
		"subdiv_levels": _max_level,
		"props": props_stats,
		"empty": _tris == 0,
		"build_ms": float(Time.get_ticks_usec() - t0) / 1000.0,
		"phase_ms": {
			"grid": float(t_grid - t0) / 1000.0,
			"mesh": float(t_mesh - t_grid) / 1000.0,
			"props": float(t_props - t_mesh) / 1000.0,
			"commit": float(t_commit - t_props) / 1000.0
		}
	}
	if mesh != null and mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, _mat)
		stats["aabb"] = mesh.get_aabb()
	else:
		mesh = null
	build_ms += float(stats["build_ms"])
	_cache_put(ckey, mesh, stats)
	_place(ci, cj, key, mesh, stats)


func _place(ci: int, cj: int, key: String, mesh: ArrayMesh, stats: Dictionary) -> void:
	var mi: MeshInstance3D = null
	if mesh != null and mesh.get_surface_count() > 0:
		mi = MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
	_chunks[key] = {"coord": [ci, cj], "node": mi, "stats": stats}


func _cache_put(ckey: String, mesh: ArrayMesh, stats: Dictionary) -> void:
	_mesh_cache[ckey] = {"mesh": mesh, "stats": stats}
	_cache_order.append(ckey)
	while _cache_order.size() > 96:
		var old: String = _cache_order.pop_front()
		if _mesh_cache.has(old):
			_mesh_cache.erase(old)


func _seed() -> int:
	return int(world.seed_value) if world != null else 0


# ------------------------------------------------------------- sampling fields

func _hkey(x: float, z: float) -> Vector2i:
	return Vector2i(roundi(x * 8.0), roundi(z * 8.0))


func _begin_chunk(ci: int, cj: int) -> void:
	_ci = ci
	_cj = cj
	_origin = Vector2(float(ci) * CHUNK, float(cj) * CHUNK)
	_grid_origin = _origin - Vector2(STEP, STEP)
	_verts = 0
	_tris = 0
	_shore_tris = 0
	_shore_min_edge = INF
	_surf_verts = 0
	_band_n = PackedInt32Array([0, 0, 0, 0, 0])
	_bands = {"wet": 0, "beach": 0, "grass": 0, "jungle": 0, "rock": 0}
	_hcache.clear()
	_ccache.clear()
	_pcache.clear()
	_grid_h = []
	_grid_d = []
	var n: int = RES + 3
	for j in n:
		var row: Array = []
		var drow: Array = []
		for i in n:
			var x: float = _grid_origin.x + float(i) * STEP
			var z: float = _grid_origin.y + float(j) * STEP
			var h: float = world.height(x, z)
			row.append(h)
			drow.append(0.0)
			_hcache[_hkey(x, z)] = h
		_grid_h.append(row)
		_grid_d.append(drow)
	# distance to the waterline and slope, from the padded grid: no extra
	# world.height() calls, and it interpolates smoothly over subdivided vertices.
	for j in n:
		for i in n:
			var i0: int = maxi(i - 1, 0)
			var i1: int = mini(i + 1, n - 1)
			var j0: int = maxi(j - 1, 0)
			var j1: int = mini(j + 1, n - 1)
			var gx: float = (float(_grid_h[j][i1]) - float(_grid_h[j][i0])) / (float(i1 - i0) * STEP)
			var gz: float = (float(_grid_h[j1][i]) - float(_grid_h[j0][i])) / (float(j1 - j0) * STEP)
			var h2: float = float(_grid_h[j][i])
			var g: float = sqrt(gx * gx + gz * gz)
			_grid_d[j][i] = clampf(absf(h2) / maxf(g, 0.02), 0.0, 16.0)
	_max_level = 0
	_build_levels()


## Height from the padded grid (bilinear). Cheap: no world lookups.
func _grid_at(arr: Array, x: float, z: float) -> float:
	var fx: float = (x - _grid_origin.x) / STEP
	var fz: float = (z - _grid_origin.y) / STEP
	var i0: int = clampi(floori(fx), 0, RES + 1)
	var j0: int = clampi(floori(fz), 0, RES + 1)
	var tx: float = clampf(fx - float(i0), 0.0, 1.0)
	var tz: float = clampf(fz - float(j0), 0.0, 1.0)
	var a: float = lerpf(float(arr[j0][i0]), float(arr[j0][i0 + 1]), tx)
	var b: float = lerpf(float(arr[j0 + 1][i0]), float(arr[j0 + 1][i0 + 1]), tx)
	return lerpf(a, b, tz)


func _grad_at(x: float, z: float) -> Vector2:
	var e: float = 4.0
	var gx: float = (_grid_at(_grid_h, x + e, z) - _grid_at(_grid_h, x - e, z)) / (2.0 * e)
	var gz: float = (_grid_at(_grid_h, x, z + e) - _grid_at(_grid_h, x, z - e)) / (2.0 * e)
	return Vector2(gx, gz)


## Exact height, memoised per chunk at 1/8 m precision.
func _h(x: float, z: float) -> float:
	var k: Vector2i = _hkey(x, z)
	if _hcache.has(k):
		return _hcache[k]
	var h: float = world.height(x, z)
	_hcache[k] = h
	return h


# ------------------------------------------------------------------ geometry

## Decide one tessellation level per cell before emitting anything, so that two
## neighbouring cells always agree on what their shared edge looks like.
## level 0 = 12.8 m, 1 = 6.4 m, 2 = 3.2 m, applied to the whole cell. Levels are
## only raised where the waterline crosses, and only inside the vertex budget.
func _build_levels() -> void:
	_level.clear()
	var base := 0
	var l1 := 0
	var l2 := 0
	for j in range(-1, RES + 1):
		for i in range(-1, RES + 1):
			var cx: int = _ci * RES + i
			var cz: int = _cj * RES + j
			var gi: int = i + 1
			var gj: int = j + 1
			var h00: float = float(_grid_h[gj][gi])
			var h10: float = float(_grid_h[gj][gi + 1])
			var h01: float = float(_grid_h[gj + 1][gi])
			var h11: float = float(_grid_h[gj + 1][gi + 1])
			var lo: float = minf(minf(h00, h10), minf(h01, h11))
			var hi: float = maxf(maxf(h00, h10), maxf(h01, h11))
			if hi <= CELL_SKIP:
				continue
			base += 1
			if lo < SHORE_BAND and hi > -SHORE_BAND:
				# Band cells get one level; cells that actually straddle the waterline
				# get two, so the clipped shore edges stay near 3 m instead of 12.8 m.
				_level[Vector2i(cx, cz)] = 2 if (lo < 0.0 and hi > 0.0) else 1
				l1 += 1
	# (level 2 below only runs when MAX_LEVEL allows it)
	# level 2: cells whose 6.4 m sub-quads still carry the waterline
	if MAX_LEVEL < 2:
		if base * 6 + l1 * 18 + 1600 > MAX_VERTS:
			_shed(0)
		return
	for key in _level.keys():
		if int(_level[key]) != 1:
			continue
		var cx: int = key.x
		var cz: int = key.y
		var x0: float = float(cx) * STEP
		var z0: float = float(cz) * STEP
		var half: float = STEP * 0.5
		var c00: float = _h(x0, z0)
		var c10: float = _h(x0 + STEP, z0)
		var c01: float = _h(x0, z0 + STEP)
		var c11: float = _h(x0 + STEP, z0 + STEP)
		var w: float = _h(x0 + half, z0)
		var s: float = _h(x0, z0 + half)
		var c: float = _h(x0 + half, z0 + half)
		var e: float = _h(x0 + STEP, z0 + half)
		var so: float = _h(x0 + half, z0 + STEP)
		var quads := [[c00, w, s, c], [w, c10, c, e], [s, c, c01, so], [c, e, so, c11]]
		for q in quads:
			var qlo: float = minf(minf(float(q[0]), float(q[1])), minf(float(q[2]), float(q[3])))
			var qhi: float = maxf(maxf(float(q[0]), float(q[1])), maxf(float(q[2]), float(q[3])))
			if qlo < SHORE_BAND and qhi > -SHORE_BAND:
				_level[key] = 2
				l2 += 1
				break
	# budget: leave room for the props, shed the finer level first
	if base * 6 + l1 * 18 + l2 * 72 + 3600 > MAX_VERTS:
		_shed(1)
		l2 = 0
	if base * 6 + l1 * 18 + 1600 > MAX_VERTS:
		_shed(0)


func _shed(level: int) -> void:
	for key in _level.keys():
		if int(_level[key]) > level:
			_level.erase(key)


func _cell_level(cx: int, cz: int) -> int:
	return int(_level.get(Vector2i(cx, cz), 0))


## Pin a vertex that sits on a cell edge to the chord of the coarsest cell touching
## it. Without this, a fine cell next to a coarse one leaves a slit of up to ~0.7 m
## along every subdivision border, which is exactly the "seam" look.
func _pin(x: float, z: float, h: float) -> float:
	var k := Vector3i(roundi(x * 8.0), roundi(z * 8.0), 0)
	if _pcache.has(k):
		return _pcache[k]
	var v: float = _pin_raw(x, z, h)
	_pcache[k] = v
	return v


func _pin_raw(x: float, z: float, h: float) -> float:
	var gx: float = x / STEP
	var gz: float = z / STEP
	var bx: int = roundi(gx)
	var bz: int = roundi(gz)
	var on_x: bool = absf(gx - float(bx)) < 0.002
	var on_z: bool = absf(gz - float(bz)) < 0.002
	if not on_x and not on_z:
		return h
	var cxa: int = (bx - 1) if on_x else floori(gx)
	var cxb: int = bx if on_x else floori(gx)
	var cza: int = (bz - 1) if on_z else floori(gz)
	var czb: int = bz if on_z else floori(gz)
	var lvl: int = maxi(_cell_level(cxa, cza), maxi(_cell_level(cxa, czb), maxi(_cell_level(cxb, cza), _cell_level(cxb, czb))))
	var want: int = mini(_cell_level(cxa, cza), mini(_cell_level(cxa, czb), mini(_cell_level(cxb, cza), _cell_level(cxb, czb))))
	if want >= lvl:
		return h
	return _lattice_height(x, z, want)


func _lattice_height(x: float, z: float, lvl: int) -> float:
	var s: float = STEP / float(1 << lvl)
	var gx: float = x / STEP
	if absf(gx - roundf(gx)) < 0.002:
		var z0: float = floorf(z / s + 0.0001) * s
		var t: float = clampf((z - z0) / s, 0.0, 1.0)
		return lerpf(_h(x, z0), _h(x, z0 + s), t)
	var x0: float = floorf(x / s + 0.0001) * s
	var t2: float = clampf((x - x0) / s, 0.0, 1.0)
	return lerpf(_h(x0, z), _h(x0 + s, z), t2)


func _emit_cell(st: SurfaceTool, i: int, j: int) -> void:
	var cx: int = _ci * RES + i
	var cz: int = _cj * RES + j
	var x0: float = float(cx) * STEP
	var z0: float = float(cz) * STEP
	var h00: float = _h(x0, z0)
	var h10: float = _h(x0 + STEP, z0)
	var h01: float = _h(x0, z0 + STEP)
	var h11: float = _h(x0 + STEP, z0 + STEP)
	# A cell is dropped only when it is entirely below the waterline. Using the
	# minimum here threw away every cell that touched deep water, which deleted
	# small islands whole (measured: an island at (120,128) rendered no geometry).
	if maxf(maxf(h00, h10), maxf(h01, h11)) <= CELL_SKIP:
		return
	_emit_cell_quads(st, x0, z0, STEP, h00, h10, h01, h11, _cell_level(cx, cz), 0)


## A cell at `level`; subdivided uniformly until it reaches `target`.
func _emit_cell_quads(st: SurfaceTool, x0: float, z0: float, size: float, h00: float, h10: float, h01: float, h11: float, target: int, level: int) -> void:
	if level >= target:
		_emit_quad_tris(st, x0, z0, size, h00, h10, h01, h11)
		return
	_max_level = maxi(_max_level, level + 1)
	var half: float = size * 0.5
	var w: float = _h(x0 + half, z0)
	var s: float = _h(x0, z0 + half)
	var c: float = _h(x0 + half, z0 + half)
	var e: float = _h(x0 + size, z0 + half)
	var so: float = _h(x0 + half, z0 + size)
	_emit_cell_quads(st, x0, z0, half, h00, w, s, c, target, level + 1)
	_emit_cell_quads(st, x0 + half, z0, half, w, h10, c, e, target, level + 1)
	_emit_cell_quads(st, x0, z0 + half, half, s, c, h01, so, target, level + 1)
	_emit_cell_quads(st, x0 + half, z0 + half, half, c, e, so, h11, target, level + 1)


func _emit_quad_tris(st: SurfaceTool, x0: float, z0: float, size: float, h00: float, h10: float, h01: float, h11: float) -> void:
	# counter-clockwise from above, so generate_normals() points up
	var a := Vector3(x0, h00, z0)
	var b := Vector3(x0, h01, z0 + size)
	var c2 := Vector3(x0 + size, h10, z0)
	var d := Vector3(x0 + size, h11, z0 + size)
	_emit_tri(st, a, c2, b)
	_emit_tri(st, c2, d, b)


func _emit_tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3) -> void:
	# Clip the triangle against the waterline (y = 0) before pinning it: a coarse
	# cell then still ends exactly at the shore instead of bridging the water with
	# a 12.8 m edge. Measured worst crossing before this: 27.52 m.
	var y0: float = _pin(p0.x, p0.z, p0.y)
	var y1: float = _pin(p1.x, p1.z, p1.y)
	var y2: float = _pin(p2.x, p2.z, p2.y)
	var q0 := Vector3(p0.x, y0, p0.z)
	var q1 := Vector3(p1.x, y1, p1.z)
	var q2 := Vector3(p2.x, y2, p2.z)
	if y0 < 0.0 or y1 < 0.0 or y2 < 0.0:
		# The clip only runs on the shore band; the other 99 % of triangles take the
		# branch below. Building the three-element vertex array up front cost an
		# Array allocation (and a copy) per emitted triangle — ~1000 per chunk.
		var poly: Array = []
		var a: Vector3 = q0
		var b: Vector3 = q1
		var a_in: bool = a.y >= 0.0
		var b_in: bool = b.y >= 0.0
		if a_in:
			poly.append(a)
		if a_in != b_in:
			poly.append(a.lerp(b, a.y / (a.y - b.y)))
		a = q1
		b = q2
		a_in = a.y >= 0.0
		b_in = b.y >= 0.0
		if a_in:
			poly.append(a)
		if a_in != b_in:
			poly.append(a.lerp(b, a.y / (a.y - b.y)))
		a = q2
		b = q0
		a_in = a.y >= 0.0
		b_in = b.y >= 0.0
		if a_in:
			poly.append(a)
		if a_in != b_in:
			poly.append(a.lerp(b, a.y / (a.y - b.y)))
		if poly.size() < 3:
			return
		for k in range(1, poly.size() - 1):
			_emit_tri_raw(st, poly[0], poly[k], poly[k + 1])
		return
	_emit_tri_raw(st, q0, q1, q2)


func _emit_tri_raw(st: SurfaceTool, q0: Vector3, q1: Vector3, q2: Vector3, depth: int = 0) -> void:
	# A triangle that touches the waterline must not keep a 12.8 m edge: the surf
	# band and the foam line need vertices there. Split it 4-way until the shore
	# edges are under 4.5 m (max 3 recursions, so at most 64 sub-triangles).
	if depth < 3 and minf(q0.y, minf(q1.y, q2.y)) <= 0.02:
		var e_max: float = maxf(q0.distance_to(q1), maxf(q1.distance_to(q2), q2.distance_to(q0)))
		if e_max > 4.5:
			var m01: Vector3 = (q0 + q1) * 0.5
			var m12: Vector3 = (q1 + q2) * 0.5
			var m20: Vector3 = (q2 + q0) * 0.5
			_emit_tri_raw(st, q0, m01, m20, depth + 1)
			_emit_tri_raw(st, m01, q1, m12, depth + 1)
			_emit_tri_raw(st, m20, m12, q2, depth + 1)
			_emit_tri_raw(st, m01, m12, m20, depth + 1)
			return
	var nrm: Vector3 = (q2 - q0).cross(q1 - q0)
	if nrm.length_squared() < 1e-10:
		return
	var ny: float = clampf(nrm.normalized().y, 0.0, 1.0)
	st.set_color(_colour_for(q0.y, ny, q0.x, q0.z))
	st.add_vertex(q0)
	st.set_color(_colour_for(q1.y, ny, q1.x, q1.z))
	st.add_vertex(q1)
	st.set_color(_colour_for(q2.y, ny, q2.x, q2.z))
	st.add_vertex(q2)
	_verts += 3
	_tris += 1
	_count_band(q0.y, ny)
	_count_band(q1.y, ny)
	_count_band(q2.y, ny)
	# surf accounting: a vertex at the waterline with the surf ring active
	if q0.y <= FOAM_Y and _coast_dist(q0.x, q0.z) <= SURF_DIST:
		_surf_verts += 1
	if q1.y <= FOAM_Y and _coast_dist(q1.x, q1.z) <= SURF_DIST:
		_surf_verts += 1
	if q2.y <= FOAM_Y and _coast_dist(q2.x, q2.z) <= SURF_DIST:
		_surf_verts += 1
	var e0: float = q0.distance_to(q1)
	var e1: float = q1.distance_to(q2)
	var e2: float = q2.distance_to(q0)
	var longest: float = maxf(e0, maxf(e1, e2))
	if longest < 6.0 and _in_shore(q0.y) and _in_shore(q1.y) and _in_shore(q2.y):
		_shore_tris += 1
		_shore_min_edge = minf(_shore_min_edge, minf(e0, minf(e1, e2)))


func _count_band(h: float, ny: float) -> void:
	# Counted into a plain int array and folded into the published Dictionary once at
	# the end: `band_of()` returns a String, so the old per-vertex `_bands[b] = int(..)`
	# did a string compare, a String hash and a Dictionary store three times per
	# emitted triangle (~3000 per chunk) for a number nobody reads until build ends.
	var id: int
	if ny < ROCK_SLOPE or h >= JUNGLE_Y:
		id = 4
	elif h < WET_Y:
		id = 0
	elif h < BEACH_Y:
		id = 1
	elif h < GRASS_Y:
		id = 2
	else:
		id = 3
	_band_n[id] += 1


func _fold_bands() -> Dictionary:
	return {
		"wet": _band_n[0], "beach": _band_n[1], "grass": _band_n[2],
		"jungle": _band_n[3], "rock": _band_n[4],
	}


func _in_shore(h: float) -> bool:
	return h > -1.6 and h < 2.6


func _coast_dist(x: float, z: float) -> float:
	return _grid_at(_grid_d, x, z)


# -------------------------------------------------------------------- colour

## Band name for a height / slope pair. Used by the mesh and by the art test.
static func band_of(h: float, ny: float) -> String:
	if ny < ROCK_SLOPE or h >= JUNGLE_Y:
		return "rock"
	if h < WET_Y:
		return "wet"
	if h < BEACH_Y:
		return "beach"
	if h < GRASS_Y:
		return "grass"
	return "jungle"


static func _hash01(ix: int, iz: int) -> float:
	var h: int = ix * 374761393 + iz * 668265263
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / 16777215.0


static func value_noise(x: float, z: float, freq: float) -> float:
	var fx: float = x * freq
	var fz: float = z * freq
	var ix: int = floori(fx)
	var iz: int = floori(fz)
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	tx = tx * tx * (3.0 - 2.0 * tx)
	tz = tz * tz * (3.0 - 2.0 * tz)
	var a: float = _hash01(ix, iz)
	var b: float = _hash01(ix + 1, iz)
	var c: float = _hash01(ix, iz + 1)
	var d: float = _hash01(ix + 1, iz + 1)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


## Static per-vertex colour jitter, strictly within +-0.02. White noise at the
## sampling lattice, so neighbouring bands never read as one flat stripe.
static func colour_jitter(x: float, z: float) -> float:
	var n: float = _hash01(roundi(x * 8.0) + 7919, roundi(z * 8.0) + 104729)
	return (n * 2.0 - 1.0) * 0.02


static func _surf_noise(x: float, z: float) -> float:
	return 0.62 * value_noise(x, z, 0.33) + 0.38 * value_noise(x + 11.0, z + 5.0, 1.15)


func _colour_for(h: float, ny: float, x: float, z: float) -> Color:
	# One colour per lattice point and rock/not-rock bucket: the same vertex is
	# emitted by up to six triangles, and the band colours do not depend on the
	# individual face. Only the slope darkening stays per-face.
	var bucket: int = 1 if ny < ROCK_SLOPE else 0
	var key := Vector3i(roundi(x * 8.0), roundi(z * 8.0), bucket)
	var base = _ccache.get(key)
	if base == null:
		base = _base_colour(h, bucket == 1, x, z)
		_ccache[key] = base
	return base.darkened(clampf(1.0 - ny, 0.0, 1.0) * 0.38)


func _base_colour(h: float, slope_rock: bool, x: float, z: float) -> Color:
	var col: Color
	if slope_rock:
		col = C_SLOPE
	elif h >= JUNGLE_Y:
		col = C_ROCK
	else:
		col = _band_colour(h)
	if h < 0.95:
		col = _surf_tint(col, h, x, z)
	var j: float = colour_jitter(x, z)
	return Color(clampf(col.r + j, 0.0, 1.0), clampf(col.g + j, 0.0, 1.0), clampf(col.b + j, 0.0, 1.0), 1.0)


## The colour at a height. Band membership itself is band_of(); the joins are short
## ramps so a band never reads as a painted stripe.
func _band_colour(h: float) -> Color:
	if h < WET_Y:
		return C_WET
	if h < BEACH_Y:
		return C_WET.lerp(C_BEACH, smoothstep(WET_Y - 0.08, WET_Y + 0.08, h))
	if h < BEACH_TOP:
		return C_BEACH.lerp(C_GRASS, smoothstep(BEACH_Y, BEACH_TOP, h))
	if h < GRASS_Y + 1.2:
		return C_GRASS.lerp(C_JUNGLE, smoothstep(GRASS_Y - 0.9, GRASS_Y + 1.2, h))
	return C_JUNGLE


func _surf_tint(col: Color, h: float, x: float, z: float) -> Color:
	var d: float = _coast_dist(x, z)
	if d > SURF_DIST:
		return col
	var shore: float = clampf(1.0 - d / SURF_DIST, 0.0, 1.0)
	# damp sheen: the raw wet band is only ~0.4 m of ground, so wet the lower
	# beach as well and let the white foam sit inside it
	var sheen: float = clampf(1.0 - h / 1.15, 0.0, 1.0) * shore
	if sheen > 0.0:
		col = col.lerp(C_DAMP, 0.45 * sheen)
	# strongest at / below the waterline, gone by ~0.35 m of dry sand
	var depth: float = clampf(smoothstep(0.85, 0.0, h), 0.0, 1.0)
	if depth <= 0.001:
		return col
	var n: float = _surf_noise(x, z)
	# broken patches: the noise mask makes it read as foam, not as an outline
	var mask: float = smoothstep(0.34, 0.62, n)
	var s: float = (0.12 + 0.88 * mask) * depth * shore * 1.25
	if s <= 0.004:
		return col
	return col.lerp(C_FOAM, clampf(s, 0.0, 0.94))


# --------------------------------------------------------------------- props

## Scatter palms / rocks / bushes on grass and jungle, merged into the chunk mesh.
func _scatter_props(st: SurfaceTool) -> Dictionary:
	var out := {"total": 0, "palm": 0, "rock": 0, "bush": 0, "dropped": 0, "target": 0, "ground_area": 0.0, "positions": []}
	if _tris == 0:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed() * 7919 + _ci * 104729 + _cj * 1299709
	var feats: Dictionary = world.chunk_features(_ci, _cj)
	var ports: Array = []
	for p in feats.get("ports", []):
		ports.append(p["pos"])
	# density target: one prop per 900 m2 of ground above the coast, capped at 90
	var cell_area: float = STEP * STEP
	var ground_area: float = 0.0
	for j in RES:
		for i in RES:
			var avg: float = (float(_grid_h[j + 1][i + 1]) + float(_grid_h[j + 1][i + 2]) + float(_grid_h[j + 2][i + 1]) + float(_grid_h[j + 2][i + 2])) * 0.25
			if avg > PROP_MIN_Y:
				ground_area += cell_area
	var target: int = mini(PROP_MAX, int(round(ground_area / PROP_DENSITY)))
	out["target"] = target
	out["ground_area"] = ground_area
	var n: int = int(ceil(CHUNK / PROP_SPACING))
	var cand: Array = []
	for gj in n:
		for gi in n:
			cand.append(Vector2(
				_origin.x + (float(gi) + 0.5) * PROP_SPACING + rng.randf_range(-9.0, 9.0),
				_origin.y + (float(gj) + 0.5) * PROP_SPACING + rng.randf_range(-9.0, 9.0)))
	# deterministic shuffle, so a full vertex budget trims evenly instead of
	# leaving the north-west corner bare.
	for k in range(cand.size() - 1, 0, -1):
		var m: int = rng.randi_range(0, k)
		var tmp = cand[k]
		cand[k] = cand[m]
		cand[m] = tmp
	for p in cand:
		if int(out["total"]) >= target:
			break
		if _verts + 400 > MAX_VERTS:
			out["dropped"] = int(out["dropped"]) + 1
			continue
		if _grid_at(_grid_h, p.x, p.y) <= PROP_MIN_Y:
			continue
		# exact ground height: the emitted surface is finer than the 12.8 m grid,
		# so a prop planted on the bilinear value can float by ~0.5 m
		var h: float = _h(p.x, p.y)
		if h <= PROP_MIN_Y:
			continue
		var coast: float = _coast_dist(p.x, p.y)
		if coast < PROP_COAST:
			continue
		var g: Vector2 = _grad_at(p.x, p.y)
		var ny: float = 1.0 / sqrt(1.0 + g.length_squared())
		var near_port := false
		for pp in ports:
			if p.distance_to(pp) < 14.0:
				near_port = true
				break
		if near_port:
			continue
		var kind: String = _prop_kind(h, rng)
		if kind == "palm" and ny < 0.74:
			kind = "bush"
		elif kind == "bush" and ny < 0.55:
			kind = "rock"
		var rot: float = rng.randf() * TAU
		var scl: float = rng.randf_range(0.8, 1.3)
		var basis := Basis(Vector3.UP, rot).scaled(Vector3(scl, scl, scl))
		var y: float = h - 0.12
		var lean := 0.0
		var inland := Vector2.ZERO
		if kind == "palm":
			inland = g
			if inland.length() < 0.0001:
				inland = Vector2(cos(rot), sin(rot))
			inland = inland.normalized()
			var axis: Vector3 = Vector3.UP.cross(Vector3(inland.x, 0.0, inland.y)).normalized()
			# lean 0..0.25 rad away from the sea (uphill = inland)
			lean = rng.randf_range(0.0, 0.25)
			basis = Basis(axis, lean) * basis
			y = h - 0.25
		elif kind == "rock":
			y = h - rng.randf_range(0.2, 0.55) * scl
		var pool: Array = _variant_pool(kind)
		if pool.is_empty():
			continue
		var mesh: ArrayMesh = pool[rng.randi_range(0, pool.size() - 1)]
		_append_mesh(st, mesh, Transform3D(basis, Vector3(p.x, y, p.y)))
		out[kind] = int(out[kind]) + 1
		out["total"] = int(out["total"]) + 1
		out["positions"].append([p.x, p.y, h, coast, kind, lean, inland.x, inland.y])
	return out


func _prop_kind(h: float, rng: RandomNumberGenerator) -> String:
	var r: float = rng.randf()
	if h < GRASS_Y:
		if r < 0.52:
			return "palm"
		if r < 0.84:
			return "bush"
		return "rock"
	if h < JUNGLE_Y:
		if r < 0.34:
			return "palm"
		if r < 0.78:
			return "bush"
		return "rock"
	if r < 0.55:
		return "rock"
	return "bush"


func _append_mesh(st: SurfaceTool, mesh: ArrayMesh, xform: Transform3D = Transform3D()) -> void:
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var cols = arr[Mesh.ARRAY_COLOR] if arr.size() > Mesh.ARRAY_COLOR else null
		for i in verts.size():
			st.set_color(cols[i] if cols != null else Color(0.5, 0.5, 0.5, 1.0))
			st.add_vertex(xform * verts[i])
		_verts += verts.size()
		_tris += int(verts.size() / 3)


## A small pool of prop shapes, generated once per kind. Chunks then merge a
## variant with a transform instead of rebuilding every palm from scratch.
func _variant_pool(kind: String) -> Array:
	if _variant_cache.has(kind):
		return _variant_cache[kind]
	var out: Array = []
	var base: int = 101 if kind == "palm" else (202 if kind == "rock" else 303)
	var count: int = 10 if kind == "palm" else 8
	for i in count:
		var rng := RandomNumberGenerator.new()
		rng.seed = base + i * 7919
		match kind:
			"palm":
				out.append(Props.palm(rng))
			"rock":
				out.append(Props.rock(rng))
			_:
				out.append(Props.bush(rng))
	_variant_cache[kind] = out
	return out
