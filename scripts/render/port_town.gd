extends RefCounted
## PortTown — one merged ArrayMesh per harbour town.
##
## build(world, port) is the entry point main.gd calls (_sync_towns). It plans the town
## from city_gen.gd (quay along the coast, spine road, plots, lighthouse, walls), builds
## every building with buildings.gd straight into ONE SurfaceTool and commits a single
## vertex-coloured ArrayMesh, so a whole town costs one draw call for the town plus one
## for the additive chimney smoke.
##
## The mesh is built in WORLD space (same convention as the old implementation and as
## terrain_chunks), so main.gd can hang it off a node at the origin. Per port it is built
## once and cached; `build_count()` exposes how many meshes were actually generated, which
## the test uses to prove the rebuild guard works.
##
## Smoke: 8-14 puffs, one baked quad each, in a second surface with an additive unshaded
## shader. UV carries the quad corner (soft edge), UV2 carries (phase, radius), so the puffs
## rise 7 m over 7.5 s and are carried 2.8 m downwind (+X in port space) before they fade —
## from TIME alone, zero CPU per frame, zero allocation, one extra draw call. main.gd only
## receives a mesh, so a node-driven MultiMesh or a 10 Hz CPU rebuild is impossible without
## touching it, and both would cost more; this path is one extra draw call and nothing else.

const CityGen = preload("res://scripts/render/city_gen.gd")
const Buildings = preload("res://scripts/render/buildings.gd")

## Smoke: 8..14 puffs in total, split over 1..3 chimneys as staggered columns. Each puff is
## ONE horizontal quad (6 verts) in a second surface with an additive unshaded shader. UV
## carries the quad corner (soft edge), UV2 carries (phase, radius), so the puffs rise,
## drift downwind and fade from TIME alone — zero CPU per frame, zero allocation, one extra
## draw call. main.gd only receives a mesh, so a node-driven MultiMesh or a 10 Hz CPU
## rebuild is impossible without touching it, and both would cost more.
const SMOKE_LIFE := 7.5
const SMOKE_RISE := 7.0          # metres over one lifetime: slower than the old 12 m/6 s
const SMOKE_DRIFT := 2.8         # metres of downwind drift per lifetime
const SMOKE_MIN_PUFFS := 8
const SMOKE_MAX_PUFFS := 22
const SMOKE_R_MIN := 2.6
const SMOKE_R_MAX := 4.2
const QUAY_DECK_Y := 1.05
const GROUND_SINK := 0.25

## Wind direction baked into the smoke shader, in port-local space (= world space here,
## because the town mesh is built in world coordinates). +X is "downwind": every puff is
## pushed along +X as it ages, so the smoke trails off the chimneys in one direction.
const SMOKE_WIND := Vector3(1.0, 0.0, 0.0)

const SMOKE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;

uniform float rise_amount = 11.0;
uniform float life_time = 7.5;
uniform float drift = 3.6;
uniform vec3 wind_dir = vec3(1.0, 0.0, 0.0);
uniform vec3 smoke_tint : source_color = vec3(0.34, 0.32, 0.30);

void vertex() {
	// the phase and radius come baked in UV2, so every puff keeps its own rhythm
	float ph = fract(TIME / max(life_time, 0.001) + UV2.x);
	float sway = UV2.x * 6.28318530718;
	// the quad is baked as centre + corner * radius, so the centre is recoverable and the
	// puff can grow around itself instead of sliding away from its chimney
	vec2 corner = UV * 2.0 - 1.0;
	float rad = max(UV2.y, 0.05);
	vec2 centre = VERTEX.xz - corner * rad;
	vec2 xz = centre + corner * rad * (1.0 + ph * 0.6);
	xz += vec2(sin(sway) * ph * 1.6, cos(sway * 0.7) * ph * 0.8);
	// downwind drift: every puff is carried along +X of port space as it climbs
	xz += wind_dir.xz * (ph * drift);
	VERTEX = vec3(xz.x, VERTEX.y + ph * rise_amount, xz.y);
	float fade = (1.0 - ph) * smoothstep(0.0, 0.10, ph);
	COLOR = vec4(smoke_tint, fade * 0.85);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r2 = dot(d, d);
	ALBEDO = smoke_tint;
	ALPHA = clamp(COLOR.a * (1.0 - smoothstep(0.0, 1.0, r2)) * 1.35, 0.0, 1.0);
}
"""

static var _cache: Dictionary = {}
static var _builds: int = 0
static var _last: Dictionary = {}
static var _world = null
static var _town_mat: StandardMaterial3D
static var _smoke_mat: ShaderMaterial


# --------------------------------------------------------------------- public API

## Optional pre-warm hook: remembers the world so a later build() on a different world
## does not reuse meshes, and drops the cache. main.gd does not need to call it.
static func setup(world) -> void:
	_world = world
	_cache.clear()


## Build (or fetch) the merged town mesh for one port.
static func build(world, port: Dictionary) -> ArrayMesh:
	return build_info(world, port)["mesh"]


## Same as build() but returns the numbers the tests and STATUS notes care about:
## {mesh, verts, plots, smoke, quay_points, tier, builds, key}.
static func build_info(world, port: Dictionary) -> Dictionary:
	var key: String = _key(world, port)
	if _cache.has(key):
		var hit: Dictionary = _cache[key]
		hit["cached"] = true
		return hit
	var info: Dictionary = _build(world, port)
	info["key"] = key
	info["cached"] = false
	_builds += 1
	info["builds"] = _builds
	_cache[key] = info
	_last = info
	return info


static func build_count() -> int:
	return _builds


static func cached_count() -> int:
	return _cache.size()


static func last_info() -> Dictionary:
	return _last


## Drop every cached town; the next build() regenerates it (a new world, a save reload).
static func reset_cache() -> void:
	_cache.clear()
	_builds = 0
	_last = {}


# ------------------------------------------------------------------------- building

static func _key(world, port: Dictionary) -> String:
	var id: int = 0
	if world != null and is_instance_valid(world):
		id = int(world.get_instance_id())
	var pos: Vector2 = Vector2.ZERO
	var pv = port.get("pos", Vector2.ZERO)
	if pv is Vector2:
		pos = pv
	return "%d|%s|%d|%d" % [id, String(port.get("id", "port")), int(round(pos.x)), int(round(pos.y))]


static func _build(world, port: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(port.get("id", "port"))) + 7717
	var pos: Vector2 = Vector2.ZERO
	var pv = port.get("pos", Vector2.ZERO)
	if pv is Vector2:
		pos = pv

	# anchor the town to the shore, not to the anchorage
	var land: Vector2 = pos
	if world != null and world.has_method("nearest_land"):
		land = world.nearest_land(pos.x, pos.y, 700.0)
	var shore_dir: Vector2 = land - pos
	if shore_dir.length() < 1.0:
		shore_dir = Vector2(0.0, -1.0)

	var land_at := func(p: Vector2) -> float:
		if world == null or not world.has_method("height"):
			return 1.0
		return float(world.height(p.x, p.y))

	var plan: Dictionary = CityGen.plan(rng, port, shore_dir, land_at)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# --- quay: wall, deck, proud cap and mooring posts along the waterline
	var quay_line: Array = plan.get("quay_line", [])
	var inland: Vector2 = plan.get("inland", Vector2(0.0, 1.0))
	var quay_mid: Vector2 = plan.get("mid", land)
	if quay_line.size() >= 2:
		Buildings.quay_into(st, Transform3D.IDENTITY, rng, quay_line,
			float(plan.get("quay_depth", 9.0)), inland, QUAY_DECK_Y)
		# --- jetty out towards the anchorage, so the harbour reads as a harbour
		var sea_dir: Vector2 = -inland
		var reach: float = (pos - quay_mid).dot(sea_dir)
		var plen: float = clampf(reach * 0.72, 12.0, 64.0)
		var root: Vector2 = quay_mid + sea_dir * 0.6
		var jetty := Transform3D(Basis(Vector3.UP, atan2(sea_dir.x, sea_dir.y)),
			Vector3(root.x, 0.0, root.y))
		Buildings.pier_into(st, jetty, rng, plen, 3.4, QUAY_DECK_Y - 0.05)

	# --- breakwater: the rock mole that closes the harbour mouth
	var breakwater: Array = plan.get("breakwater", [])
	if breakwater.size() >= 2:
		Buildings.breakwater_into(st, Transform3D.IDENTITY, rng, breakwater, 5.4, 0.9)

	# --- streets: a ribbon lifted off the ground and a shade darker than the terrain, so a
	# road still reads as a road from the game camera
	var road_verts: int = 0
	var roads: Array = plan.get("roads", [])
	for road in roads:
		var edges: Array = _road_edges(land_at, road, 5.0)
		if edges[0].size() >= 2:
			road_verts += (mini(edges[0].size(), edges[1].size()) - 1) * 18
			Buildings.road_into(st, Transform3D.IDENTITY, rng, edges[0], edges[1], 5.0)

	# --- harbour crane, standing on the quay deck with its jib over the water
	var crane_p: Vector2 = plan.get("crane", Vector2(INF, INF))
	var has_crane: bool = not is_inf(crane_p.x)
	if has_crane:
		var crane_xf := Transform3D(Basis(Vector3.UP, float(plan.get("sea_rot", 0.0))),
			Vector3(crane_p.x, QUAY_DECK_Y - 0.14, crane_p.y))
		Buildings.crane_into(st, crane_xf, rng, rng.randf_range(7.2, 8.6))

	# --- buildings
	var smoke_anchors: Array = []
	var plots: Array = plan.get("plots", [])
	var built: int = 0
	# house-variance bookkeeping: what this town actually built, so the histogram the test
	# reads is measured from the same parameters the meshes were made with
	var hist: Dictionary = {"houses": 0, "pitch_classes": {}, "pitch_deg": [], "roofs": {},
		"storeys": {}, "widths": [], "depths": []}
	var house_i: int = 0
	var salt_pitch: int = rng.randi_range(0, 11)
	var salt_roof: int = rng.randi_range(0, 11)
	for plot in plots:
		var p: Vector2 = plot["pos"]
		var size: Vector2 = plot["size"]
		var rot: float = float(plot.get("rot", 0.0))
		var kind: String = String(plot.get("kind", "house"))
		# stand the building on its highest footprint corner and fill the slope underneath
		# with masonry, so nothing floats on a hillside and nothing is half buried
		var gs: Vector3 = _ground_stats(land_at, p, size, rot)
		var gy: float = gs.y - GROUND_SINK
		var xf := Transform3D(Basis(Vector3.UP, rot), Vector3(p.x, gy, p.y))
		var slope: float = gs.y - gs.x
		if slope > 0.45 and kind != "wall":
			Buildings.box(st, xf, Vector3(0.0, -slope * 0.5 - 0.35, 0.0),
				Vector3(size.x * 0.98, slope + 0.9, size.y * 0.98), Buildings.C_STONE_DARK)
		var top: float = 0.0
		match kind:
			"warehouse":
				top = rng.randf_range(7.2, 10.2)
				Buildings.warehouse_into(st, xf, rng, size.x, size.y, top)
			"tavern":
				top = rng.randf_range(4.9, 6.2)
				Buildings.house_into(st, xf, rng, size.x, size.y, top, 2)
				var roof_xf := xf * Transform3D(Basis(), Vector3(0.0, top - 0.05, 0.0))
				Buildings.palm_roof_into(st, roof_xf, rng, size.x * 1.04, size.y * 1.04, 2.35)
				top += 2.3
			"church":
				top = rng.randf_range(8.6, 10.4)
				Buildings.church_into(st, xf, rng, size.x, size.y, top)
			"lighthouse":
				top = rng.randf_range(13.0, 18.5)
				Buildings.lighthouse_into(st, xf, rng, top)
			"market":
				Buildings.market_stalls_into(st, xf, rng, rng.randi_range(3, 5))
				Buildings.market_well_into(st, xf * Transform3D(Basis(), Vector3(0, 0, -0.6)),
					rng, 2.2)
				top = 3.0
			"guard":
				top = rng.randf_range(4.6, 5.6)
				Buildings.guard_post_into(st, xf, rng, size.x, size.y, top)
			"wall":
				Buildings.wall_segment_into(st, xf, rng, size.x, 3.2)
				top = 3.2
			_:
				# one street, many silhouettes: the pitch class, the roof palette and the
				# storey count advance on strides coprime with their palette size, so they
				# cycle through the whole palette instead of repeating, and the histogram
				# below records exactly what was built
				var storeys: int = 1 if (house_i % 2 == 0) else 2
				var pitch_i: int = posmod(house_i * 2 + salt_pitch, Buildings.PITCH_CLASSES.size())
				var roof_i: int = posmod(house_i * 5 + salt_roof, Buildings.ROOF_COLS.size())
				# gabled, hipped and gabled-X in rotation: one style alone made the
				# streets read as identical boxes in the screenshot pass
				var style_i: int = posmod(house_i * 3 + salt_pitch, 3)
				var hw: float = size.x * rng.randf_range(0.94, 1.06)
				var hd: float = size.y * rng.randf_range(0.94, 1.06)
				top = rng.randf_range(7.4, 9.0) if storeys >= 2 else rng.randf_range(4.5, 6.0)
				var roof_c: Color = Buildings.roof_colour_at(roof_i, rng)
				Buildings.house_into(st, xf, rng, hw, hd, top, style_i,
					{"storeys": storeys, "pitch": pitch_i, "roof": roof_c})
				hist["houses"] = int(hist["houses"]) + 1
				var pk: String = str(pitch_i)
				hist["pitch_classes"][pk] = int(hist["pitch_classes"].get(pk, 0)) + 1
				hist["pitch_deg"].append(snappedf(
					Buildings.pitch_degrees(hw, top, 0, pitch_i, storeys), 0.1))
				var pal: Color = Buildings.ROOF_COLS[roof_i]
				var rk: String = pal.to_html(false)
				hist["roofs"][rk] = int(hist["roofs"].get(rk, 0)) + 1
				var sk: String = str(storeys)
				hist["storeys"][sk] = int(hist["storeys"].get(sk, 0)) + 1
				hist["widths"].append(hw)
				hist["depths"].append(hd)
				house_i += 1
		if kind == "house" or kind == "tavern" or kind == "warehouse":
			# doorstep apron: a stone pad from the front wall out to the street, so the
			# houses do not read as pasted onto the grass beside a road they never touch
			var inland_dir: Vector2 = Vector2(plan.get("inland", Vector2(0.0, -1.0)))
			if inland_dir.length() < 0.01:
				inland_dir = Vector2(0.0, -1.0)
			var front: Vector2 = p - inland_dir.normalized() * (size.y * 0.5 + 0.85)
			var pad_xf := Transform3D(Basis(Vector3.UP, rot),
				Vector3(front.x, gy + 0.02, front.y))
			Buildings.box(st, pad_xf, Vector3.ZERO,
				Vector3(minf(size.x * 0.45, 3.4), 0.16, 1.9), Buildings.C_STONE_DARK)
		built += 1
		if kind == "house" or kind == "tavern" or kind == "warehouse" or kind == "church":
			if smoke_anchors.size() < SMOKE_MAX_PUFFS:
				smoke_anchors.append(Vector3(p.x, gy + top + 0.6, p.y))

	hist["width_var"] = _variance(hist["widths"])
	hist["depth_var"] = _variance(hist["depths"])

	# --- smoke anchors fall back to the quay centre so there is always some smoke
	if smoke_anchors.is_empty():
		smoke_anchors.append(Vector3(quay_mid.x, 3.0, quay_mid.y))

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	if mesh == null:
		mesh = ArrayMesh.new()
	mesh.surface_set_material(0, _town_material())

	# --- additive chimney smoke: one quad per puff, staggered into columns per chimney so a
	# stack reads at 240 m, animated from TIME in the shader
	var puffs: int = clampi(SMOKE_MIN_PUFFS + int(float(built) * 0.08),
		SMOKE_MIN_PUFFS, SMOKE_MAX_PUFFS)
	var cols: int = clampi(1 + built / 18, 1, 3)
	cols = mini(cols, smoke_anchors.size())
	var phases: Array = []
	for c in cols:
		phases.append(_chimney_phase(smoke_anchors, c))
	var smoke_st := SurfaceTool.new()
	smoke_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var smoke_rng := RandomNumberGenerator.new()
	smoke_rng.seed = rng.seed + 4242
	var r_min: float = 999.0
	var r_max: float = 0.0
	for i in puffs:
		var ci: int = i % cols
		var stack: int = int(i / cols)
		var phase: float = fposmod(float(phases[ci]) + float(stack) * 0.21, 1.0)
		var rad: float = smoke_rng.randf_range(SMOKE_R_MIN, SMOKE_R_MAX)
		r_min = minf(r_min, rad)
		r_max = maxf(r_max, rad)
		var anchor: Vector3 = smoke_anchors[ci]
		anchor += Vector3(smoke_rng.randf_range(-0.35, 0.35), float(stack) * 0.28,
			smoke_rng.randf_range(-0.35, 0.35))
		Buildings.smoke_puff(smoke_st, anchor, phase, rad, 1.0)
	var smoke_verts: int = 0
	var smoke_mesh: ArrayMesh = smoke_st.commit()
	if smoke_mesh.get_surface_count() > 0:
		var arrays: Array = smoke_mesh.surface_get_arrays(0)
		smoke_verts = arrays[Mesh.ARRAY_VERTEX].size()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _smoke_material())

	var verts: int = _vertex_count(mesh)
	return {
		"mesh": mesh,
		"verts": verts,
		"tris": int(verts / 3),
		"town_verts": verts - smoke_verts,
		"smoke_verts": smoke_verts,
		"plots": plots.size(),
		"built": built,
		"smoke": puffs,
		"smoke_cols": cols,
		"smoke_r_min": r_min,
		"smoke_r_max": r_max,
		"quay_points": quay_line.size(),
		"road_verts": road_verts,
		"road_lift": Buildings.ROAD_LIFT,
		"crane": has_crane,
		"warehouses": int(plan.get("warehouses", 0)),
		"breakwater_points": breakwater.size(),
		"hist": hist,
		"tier": int(plan.get("tier", 1)),
		"plan": plan,
		"land": land,
		"shore_dir": shore_dir,
	}


## Deterministic per-chimney phase offset, derived from the chimney's own position so the
## same town always starts its columns at the same point in the cycle.
static func _chimney_phase(anchors: Array, index: int) -> float:
	if anchors.is_empty():
		return 0.0
	var a: Vector3 = anchors[posmod(index, anchors.size())]
	return fposmod(a.x * 0.017 + a.z * 0.031, 1.0)


## (max - min) / mean of a numeric array: the percentage spread the tests read.
static func _variance(values: Array) -> float:
	if values.size() < 2:
		return 0.0
	var lo: float = INF
	var hi: float = -INF
	var sum: float = 0.0
	for v in values:
		var f: float = float(v)
		lo = minf(lo, f)
		hi = maxf(hi, f)
		sum += f
	var mean: float = sum / float(values.size())
	if mean <= 0.0001:
		return 0.0
	return (hi - lo) / mean


## Street edges: each side of the ribbon gets its own terrain height plus the lift, so a
## street running across a slope is cut into the hill instead of levelling it, and it still
## floats clear of the ground at the camera's distance.
static func _road_edges(land_at: Callable, road: Array, width: float) -> Array:
	var left: Array = []
	var right: Array = []
	var pts: Array = []
	for p in road:
		if p is Vector2:
			pts.append(p)
	if pts.size() < 2:
		return [left, right]
	var hw: float = width * 0.5
	var lift: float = Buildings.ROAD_LIFT
	for i in pts.size():
		var p: Vector2 = pts[i]
		var tangent: Vector2 = Vector2.RIGHT
		if i == 0:
			tangent = (pts[1] - p)
		elif i == pts.size() - 1:
			tangent = (p - pts[pts.size() - 2])
		else:
			tangent = (pts[i + 1] - pts[i - 1])
		if tangent.length() < 0.001:
			continue
		var n := Vector2(-tangent.y, tangent.x).normalized() * hw
		var pl: Vector2 = p + n
		var pr: Vector2 = p - n
		left.append(Vector3(pl.x, float(land_at.call(pl)) + lift, pl.y))
		right.append(Vector3(pr.x, float(land_at.call(pr)) + lift, pr.y))
	return [left, right]


## Lowest, highest and centre terrain height over a footprint (Vector3 x=min y=max z=centre).
static func _ground_stats(land_at: Callable, p: Vector2, size: Vector2, rot: float) -> Vector3:
	var ax := Vector2(cos(rot), -sin(rot)) * (size.x * 0.5)
	var az := Vector2(sin(rot), cos(rot)) * (size.y * 0.5)
	var centre_h: float = float(land_at.call(p))
	var lo: float = centre_h
	var hi: float = centre_h
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var h: float = float(land_at.call(p + ax * sx + az * sz))
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return Vector3(lo, hi, centre_h)


static func _vertex_count(mesh: ArrayMesh) -> int:
	var total: int = 0
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		total += arrays[Mesh.ARRAY_VERTEX].size()
	return total


# ------------------------------------------------------------------------ materials

static func _town_material() -> StandardMaterial3D:
	if _town_mat == null:
		_town_mat = StandardMaterial3D.new()
		_town_mat.vertex_color_use_as_albedo = true
		_town_mat.roughness = 0.92
		_town_mat.metallic = 0.0
		_town_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_town_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return _town_mat


static func _smoke_material() -> ShaderMaterial:
	if _smoke_mat == null:
		var sh := Shader.new()
		sh.code = SMOKE_SHADER
		_smoke_mat = ShaderMaterial.new()
		_smoke_mat.shader = sh
		# the GLSL defaults are a fallback; the constants below are what actually ships, so
		# the rise, the drift and the wind direction have exactly one source of truth
		_smoke_mat.set_shader_parameter("rise_amount", SMOKE_RISE)
		_smoke_mat.set_shader_parameter("life_time", SMOKE_LIFE)
		_smoke_mat.set_shader_parameter("drift", SMOKE_DRIFT)
		_smoke_mat.set_shader_parameter("wind_dir", SMOKE_WIND)
	return _smoke_mat
