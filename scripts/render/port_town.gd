extends RefCounted
## PortTown — one merged ArrayMesh per harbour town.
##
## build(world, port) is the entry point main.gd calls (_sync_towns). It plans the town
## from city_gen.gd (quay along the coast, spine road, plots, lighthouse, walls), then
## builds every building, street, prop and harbour fixture straight into ONE SurfaceTool
## and commits a single vertex-coloured ArrayMesh — a whole town is one draw call for the
## town plus one for the additive chimney smoke.
##
## The mesh is built in WORLD space (same convention as the old implementation and as
## terrain_chunks), so main.gd can hang it off a node at the origin. Per port it is built
## once and cached; `build_count()` exposes how many meshes were actually generated, which
## the test uses to prove the rebuild guard works.
##
## -------------------------------------------------------------------- art rules
## Everything below is a measured rule, not a taste:
##
##  * BUILDINGS — every house, warehouse and tavern is a two-part body: a stone plinth, a
##    vertical plaster wall band 2.4..4.2 m tall (WALL_H_MIN..WALL_H_MAX) in one of seven
##    published plaster colours, and a two-slope gable roof whose eave line sits exactly on
##    the wall top (0.42..0.68 m overhang, hanging fascia, pale ridge cap line along the
##    ridge). Recessed window openings (the pane sits WIN_RECESS behind the wall plane, so
##    the reveals are real geometry), a door and a doorstep. Three silhouettes: a tall
##    narrow house, a wide warehouse and a tavern with a sign bracket. Framing is a tier of
##    the detail ladder: the shell tier is 96 verts, the richest 348. The roof colour is
##    picked so its luminance is at least ROOF_WALL_LUM_GAP away from the wall, and the
##    palette as a whole holds >= 5 hue families and 3 lightness bands.
##  * STREETS — the town's runs are simplified, stitched into one connected ribbon (no run
##    may end in grass) and laid STREET_W = 6.4 m wide with a KERB_H proud kerb in a cool
##    pale stone (KERB_COL), not a tint of the warm cobbles. Every building's doorstep
##    lands on the kerb line.
##  * HARBOUR — the stone quay keeps its coping; on top of it stand 3..6 bollards, 2..4
##    cargo stacks that follow the quay line and (on every non-village port) the crane; the
##    breakwater is 8..14 rocks.
##  * PROPS — 3 lamp posts on the spine, 6..10 barrels/crates along the streets, 2..4
##    striped market awnings (two alternating canvas colours) and a well in the square.
##  * BUDGET — every town is built under VERT_BUDGET vertices. Buildings are built last and
##    their detail tier is chosen from what is actually left, so the budget holds for any
##    town size instead of for the towns the tests happen to use.
##
## Smoke: 8..10 puffs, one baked quad each, in a second surface with an additive unshaded
## shader. UV carries the quad corner (soft edge), UV2 carries (phase, radius), so the puffs
## rise SMOKE_RISE metres over SMOKE_LIFE seconds and are carried SMOKE_DRIFT metres
## downwind (+X in port space) while their alpha ramps SMOKE_ALPHA -> 0.0 — from TIME
## alone, zero CPU per frame, zero allocation, one extra draw call.

const CityGen = preload("res://scripts/render/city_gen.gd")
const Buildings = preload("res://scripts/render/buildings.gd")

# ---------------------------------------------------------------- measurable art rules

## Hard ceilings. A town that grew past these would stutter on a Pi 5, so the detail tier
## of every building is chosen from the vertices actually left when the town is built.
const VERT_BUDGET := 30000
const TRI_BUDGET := 14000
const BUILD_MS_BUDGET := 600

## Roof overhang, measured from the wall face to the eave. Below 0.4 m the roof reads as a
## lid; above 0.8 m it reads as a mushroom. The top is held at 0.68 m so the eave never
## shades more than a third of the plaster band at the game's 56 degree pitch.
const OV_MIN := 0.42
const OV_MAX := 0.68
const FASCIA_H := 0.26            # how far the fascia hangs below the eave
## Stone plinth under every building: proud of the wall by PLINTH_PROUD, PLINTH_H tall.
const PLINTH_H := 0.55
const PLINTH_PROUD := 0.14

## ---------------------------------------------------------------- wall / roof contract
## Every building is a real two-part body: a vertical plaster wall band of WALL_H_MIN ..
## WALL_H_MAX metres above the plinth, with the gable roof sitting exactly on the wall top
## (the eave line and the wall top are the same number, not merely close). The old spec
## derived the wall height from a fraction of a tall building, which left 6 m of blank wall
## under a small roof or, when the fraction dropped, a roof floating over nothing. The wall
## band is now chosen directly and the ridge rise comes out of the roof pitch.
const WALL_H_MIN := 2.4
const WALL_H_MAX := 4.2
## Three roof pitches, in degrees, spread wide enough that a street reads as a row of
## gables instead of repeated triangles. The rise is tan(pitch) * half-span, so the roof
## always lands on the spec height.
const ROOF_PITCH_DEG := [42.0, 47.0, 52.0]
## The roof must be readable as a roof, not as a flat wash of the wall colour: the
## luminance gap between the two is asserted for every building.
const ROOF_WALL_LUM_GAP := 0.12
## Ridge cap: a pale mortar line laid along the ridge, one quad wide, so the roofline has
## a bright edge from 120 m instead of dissolving into the roof colour.
const RIDGE_CAP_COL := Color(0.84, 0.80, 0.72)
const RIDGE_CAP_W := 0.36
## Window openings are real holes: the pane sits WIN_RECESS behind the wall plane and the
## four reveals are emitted, so the recess survives the merge.
const WIN_RECESS := 0.16
## Timber framing member widths (verticals are a little fatter than the braces).
const TIMBER_V := 0.20
const TIMBER_D := 0.17
const TIMBER_PROUD := 0.035

## --------------------------------------------------------------------- town palette
## The published palette the tests read. Six plaster colours (chalk, limewash, ochre,
## dusty rose, harbour blue, sage, mauve) and six roof colours (terracotta, slate, thatch,
## weathered timber, blue-grey tile, crimson) give a town five or more hue families and
## three lightness bands instead of one grey-green wash. Streets, quay and props are listed
## too so the whole town has one published address book.
const WALL_PALETTE := [
	Color(0.93, 0.91, 0.85),  # 0 chalk white
	Color(0.92, 0.84, 0.62),  # 1 warm limewash
	Color(0.86, 0.70, 0.36),  # 2 ochre
	Color(0.84, 0.63, 0.55),  # 3 dusty rose
	Color(0.58, 0.75, 0.76),  # 4 harbour blue
	Color(0.64, 0.74, 0.56),  # 5 sage
	Color(0.70, 0.58, 0.66),  # 6 faded mauve
]
const ROOF_PALETTE := [
	Color(0.72, 0.34, 0.22),  # 0 terracotta
	Color(0.30, 0.33, 0.38),  # 1 slate
	Color(0.66, 0.54, 0.30),  # 2 thatch
	Color(0.42, 0.32, 0.22),  # 3 weathered timber
	Color(0.36, 0.44, 0.50),  # 4 blue-grey tile
	Color(0.55, 0.20, 0.18),  # 5 crimson tile
]

## Street ribbon. The kerb stands KERB_H proud of the deck and is KERB_W wide; both are
## asserted off the merged mesh. The deck is wide enough to read as a road from 120 m and
## the kerb is a cool pale stone, not a tinted copy of the warm cobbles, so the edge reads as a
## kerb line instead of paint on grass.
const STREET_W := 6.4
const KERB_H := 0.20
const KERB_W := 0.50
const KERB_COL := Color(0.58, 0.60, 0.61)
const KERB_FACE := Color(0.40, 0.42, 0.43)
const STEP_COL := Color(0.50, 0.48, 0.43)
const PATH_COL := Color(0.46, 0.44, 0.39)
## The kerb's inner face is the shadow line between the carriageway and the raised stone:
## a 0.20 m vertical band in a dark warm grey, so the street edge is a line at 34 m instead
## of a colour change.
const KERB_SHADOW := Color(0.26, 0.25, 0.24)
## A building is never pushed into the carriageway. Every building is shifted off its street
## until its front wall stands at STREET_W/2 + KERB_W + SHIFT_MARGIN from the centreline,
## and no building is deeper than BUILD_D_MAX so that a two-sided row fits between the
## 12.5 m block pitch (the roof overhang is inside w/d, so w/d is the true footprint).
const SHIFT_MARGIN := 0.22
const BUILD_D_MIN := 3.1
const BUILD_D_MAX := 4.4
## Height stagger between overlapping ribbons at junctions: the quads are coplanar without
## it and the crossing reads as moire in the frame.
const RUN_LIFT_STEP := 0.004
## A street that meets the quay stops this far back from the stone edge and a ramp of quay
## paving carries it down/up to the deck, so the two share an edge instead of snapping.
const QUAY_APRON := 2.2
const MARKET_PAVE_LIFT := 0.06
## A row street runs this far past its last house so the cross street at the block end has
## a clear corridor: 3.2 m of deck + the widest gable (2.35 m) + a margin.
const ROW_END_EXT := 6.5
## A door lane: narrow enough to stop at one house's front wall without clipping the
## neighbours' gables (2.6 m is a gate, not a carriageway).
const SPUR_W := 2.6
const SPUR_MAX := 26.0
## Roof tiles: every slope is 3 stepped rows; each row down from the ridge is 2 % darker.
const ROOF_ROWS := 3
const ROOF_ROW_DARKEN := 0.02
const ROOF_ROW_STEP := 0.035
## Street stitching: a run endpoint is joined to the nearest street vertex or terminator
## within LINK_MAX; a run may never end further from anything than that. A run that runs out
## of the town ends at a building's footprint edge instead, within LINK_DOOR_MAX.
const LINK_MAX := 34.0
const LINK_DOOR_MAX := 26.0
const LINK_TOL := 0.75
const SIMPLIFY_TOL := 0.30
## A doorstep reaches the kerb on its own up to this far; beyond it a flagged path does.
const DOOR_DIRECT_MAX := 2.8
const STEP_H := 0.30
const STEP_W := 1.7

## Harbour furniture counts (the ranges the test pins).
const LAMP_COUNT := 3
const BOLLARD_MIN := 3
const BOLLARD_MAX := 6
const QUAY_STACK_MIN := 2
const QUAY_STACK_MAX := 4
const PROP_MIN := 6
const PROP_MAX := 10
const AWNING_MIN := 2
const AWNING_MAX := 4
const ROCK_MIN := 8
const ROCK_MAX := 14
const AWNING_COL_A := Color(0.74, 0.26, 0.20)
const AWNING_COL_B := Color(0.88, 0.83, 0.66)
const BOLLARD_COL := Color(0.17, 0.18, 0.20)
const SIGN_COL := Color(0.86, 0.79, 0.42)
const LAMP_COL := Color(1.00, 0.72, 0.28)
const CARGO_A := Color(0.46, 0.34, 0.20)
const CARGO_B := Color(0.38, 0.28, 0.17)
const ROCK_COL := Color(0.40, 0.39, 0.36)
const ROCK_DARK := Color(0.30, 0.30, 0.28)

## Building detail tiers, cheapest first, and what each one costs in vertices. The town
## hands every building the richest tier that fits the budget it has left. The numbers are
## the measured worst case per silhouette (see tests/test_city_art.gd), so a town can never
## overspend: a house is cheaper than a tavern at every tier.
const COST_DETAIL := {
	"house": [120, 168, 240, 348],
	"warehouse": [120, 180, 252, 360],
	"tavern": [120, 192, 264, 372],
}
## The most any building costs at a tier, whichever silhouette it is.
const COST_MAX := [120, 192, 264, 372]
const DETAIL_SHELL := 0      # plinth, four walls, gable roof, door
const DETAIL_WINDOW := 1     # + a punched street facade with one recessed window
const DETAIL_TIMBER := 2     # + timber framing on both long facades, chimney
const DETAIL_FULL := 3       # + flank framing, a second window and flat flank panes

## Smoke: 8..10 puffs in total, split over 1..3 chimneys as staggered columns. Each puff is
## ONE horizontal quad (6 verts) in a second surface with an additive unshaded shader. UV
## carries the quad corner (soft edge), UV2 carries (phase, radius), so the puffs rise,
## drift downwind and fade from TIME alone — zero CPU per frame, zero allocation, one extra
## draw call. main.gd only receives a mesh, so a node-driven MultiMesh or a 10 Hz CPU
## rebuild is impossible without touching it, and both would cost more.
const SMOKE_LIFE := 7.5
const SMOKE_RISE := 7.0          # metres over one lifetime
const SMOKE_DRIFT := 2.8         # metres of downwind drift per lifetime
const SMOKE_MIN_PUFFS := 8
const SMOKE_MAX_PUFFS := 10
const SMOKE_R_MIN := 2.6
const SMOKE_R_MAX := 4.2
## The puffs used to fade in from zero and peak at 0.85 — a grey ghost. They now start at
## half strength the moment they leave the chimney and ramp down to nothing, so a column
## reads as a column instead of a smudge.
const SMOKE_ALPHA := 0.5
const QUAY_DECK_Y := 1.05
const GROUND_SINK := 0.25

## Wind direction baked into the smoke shader, in port-local space (= world space here,
## because the town mesh is built in world coordinates). +X is "downwind": every puff is
## pushed along +X as it ages, so the smoke trails off the chimneys in one direction.
const SMOKE_WIND := Vector3(1.0, 0.0, 0.0)

const SMOKE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;

uniform float rise_amount = 7.0;
uniform float life_time = 7.5;
uniform float drift = 2.8;
uniform float alpha_start = 0.5;
uniform vec3 wind_dir = vec3(1.0, 0.0, 0.0);
uniform vec3 smoke_tint : source_color = vec3(0.62, 0.62, 0.64);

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
	// alpha ramps from alpha_start at the chimney mouth to 0.0 when the puff is spent
	float fade = alpha_start * (1.0 - ph);
	COLOR = vec4(smoke_tint, fade);
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r2 = dot(d, d);
	// a firm core with a soft rim, so the puff holds its shape at 240 m instead of washing
	// out into the sky
	float core = 1.0 - smoothstep(0.18, 0.95, r2);
	ALBEDO = smoke_tint;
	ALPHA = clamp(COLOR.a * core, 0.0, 1.0);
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
## {mesh, verts, plots, smoke, quay_points, tier, builds, key, streets, doors, props, ...}.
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


## Commit one section and merge it into the town SurfaceTool, returning exactly how many
## vertices it added. The section cost is what the building budget is spent from, so it has
## to be measured rather than guessed.
static func _add_section(st: SurfaceTool, fn: Callable) -> int:
	var sub := SurfaceTool.new()
	sub.begin(Mesh.PRIMITIVE_TRIANGLES)
	fn.call(sub)
	var m: ArrayMesh = sub.commit()
	if m == null or m.get_surface_count() < 1:
		return 0
	var n: int = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	if n > 0:
		st.append_from(m, 0, Transform3D.IDENTITY)
	return n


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
	var used: int = 0

	# --- quay: wall, deck, proud coping and mooring posts along the waterline
	var quay_line: Array = plan.get("quay_line", [])
	var inland: Vector2 = plan.get("inland", Vector2(0.0, 1.0))
	var quay_mid: Vector2 = plan.get("mid", land)
	if quay_line.size() >= 2:
		used += _add_section(st, func(s: SurfaceTool) -> void:
			Buildings.quay_into(s, Transform3D.IDENTITY, rng, quay_line,
				float(plan.get("quay_depth", 9.0)), inland, QUAY_DECK_Y))
		# --- jetty out towards the anchorage, so the harbour reads as a harbour. It is
		# clamped short: a 60 m boardwalk ate a tenth of the vertex budget for nothing.
		var sea_dir: Vector2 = -inland
		var reach: float = (pos - quay_mid).dot(sea_dir)
		var plen: float = clampf(reach * 0.55, 10.0, 26.0)
		var root: Vector2 = quay_mid + sea_dir * 0.6
		var jetty := Transform3D(Basis(Vector3.UP, atan2(sea_dir.x, sea_dir.y)),
			Vector3(root.x, 0.0, root.y))
		used += _add_section(st, func(s: SurfaceTool) -> void:
			Buildings.pier_into(s, jetty, rng, plen, 3.4, QUAY_DECK_Y - 0.05))

	# --- breakwater: the rock mole that closes the harbour mouth, 8..14 stones
	var breakwater: Array = plan.get("breakwater", [])
	var rocks: int = 0
	if breakwater.size() >= 2:
		rocks = clampi(breakwater.size(), ROCK_MIN, ROCK_MAX)
		used += _add_section(st, func(s: SurfaceTool) -> void:
			_rocks_into(s, rng, breakwater, rocks))

	# --- harbour crane, standing on the quay deck with its jib over the water
	var crane_p: Vector2 = plan.get("crane", Vector2(INF, INF))
	var has_crane: bool = not is_inf(crane_p.x)
	if has_crane:
		var crane_xf := Transform3D(Basis(Vector3.UP, float(plan.get("sea_rot", 0.0))),
			Vector3(crane_p.x, QUAY_DECK_Y - 0.14, crane_p.y))
		used += _add_section(st, func(s: SurfaceTool) -> void:
			Buildings.crane_into(s, crane_xf, rng, rng.randf_range(7.2, 8.6)))

	# --- plot walk: ground stats and the building specs are fixed before anything is built,
	# so the town knows how deep every building is (the street layout needs the footprint)
	var plots: Array = plan.get("plots", [])
	var hist: Dictionary = {"houses": 0, "pitch_classes": {}, "pitch_deg": [], "roofs": {},
		"storeys": {}, "widths": [], "depths": [], "kinds": {}}
	var specs: Array = []
	var spec_by_plot: Dictionary = {}
	var b_plots: Array = []
	var house_i: int = 0
	var salt_pitch: int = rng.randi_range(0, 11)
	var salt_roof: int = rng.randi_range(0, 11)
	var salt_wall: int = rng.randi_range(0, 11)
	var gys: Array = []
	for i in plots.size():
		var plot: Dictionary = plots[i]
		var p: Vector2 = plot["pos"]
		var size: Vector2 = plot["size"]
		var rot: float = float(plot.get("rot", 0.0))
		var gs: Vector3 = _ground_stats(land_at, p, size, rot)
		gys.append(gs)
		var kind: String = String(plot.get("kind", "house"))
		if kind == "house" or kind == "tavern" or kind == "warehouse":
			var spec: Dictionary = spec_for(plot, rng, house_i, salt_pitch, salt_roof,
				gs.y - GROUND_SINK, salt_wall)
			spec["slope"] = gs.y - gs.x
			spec["plot_index"] = i
			var bp: Dictionary = plot.duplicate()
			bp["plot_index"] = i
			b_plots.append(bp)
			specs.append(spec)
			spec_by_plot[i] = specs.size() - 1
			house_i += 1

	# --- placement: every building is moved off its street before a wall is built. A street
	# is 6.4 m wide with a 0.5 m kerb; a building whose centre sat on the street centreline
	# had 3-5 m of its depth inside the carriageway, which is exactly the "streets clip into
	# building sides" defect in the rendered frame. Each building is shifted along the normal
	# of the road it stands on until its front wall is at the kerb, and its front (+local z,
	# where the door is) looks at that road.
	var placed: Array = []
	for i in plots.size():
		var plot: Dictionary = plots[i]
		placed.append({"pos": plot["pos"], "rot": float(plot.get("rot", 0.0)),
			"size": plot["size"], "kind": String(plot.get("kind", "house"))})
	var structs: Array = _structures(plan, specs, b_plots, placed)
	_shift_off_roads(structs, plan.get("roads", []), plan.get("inland", Vector2(0.0, 1.0)))
	_separate_structs(structs)
	_shift_off_roads(structs, plan.get("roads", []), plan.get("inland", Vector2(0.0, 1.0)))
	for s in structs:
		if bool(s["shift"]):
			placed[int(s["plot"])]["pos"] = s["pos"]
			placed[int(s["plot"])]["rot"] = float(s["rot"])
	for i in b_plots.size():
		b_plots[i]["pos"] = placed[int(b_plots[i]["plot_index"])]["pos"]
		b_plots[i]["rot"] = placed[int(b_plots[i]["plot_index"])]["rot"]

	# --- streets: one connected ribbon with a kerb. Laid on the town's road plan, with every
	# free end walked into the nearest wall or onto the quay, so no street ends in grass.
	var streets: Dictionary = _streets_into(st, plan, land_at, structs, placed)
	used += int(streets["verts"])

	var smoke_anchors: Array = []
	var built: int = 0
	for i in plots.size():
		var plot: Dictionary = placed[i]
		var p: Vector2 = plot["pos"]
		var size: Vector2 = plot["size"]
		var rot: float = float(plot.get("rot", 0.0))
		var kind: String = String(plot.get("kind", "house"))
		var gs: Vector3 = gys[i]
		var gy: float = gs.y - GROUND_SINK
		var xf := Transform3D(Basis(Vector3.UP, rot), Vector3(p.x, gy, p.y))
		match kind:
			"lighthouse":
				used += _add_section(st, func(s: SurfaceTool) -> void:
					Buildings.lighthouse_into(s, xf, rng, rng.randf_range(13.0, 18.5)))
			"church":
				# a 15 m deep nave cannot fit between two streets 12.5 m apart; the church is
				# built as a wide hall, 4.4 m deep, so it clears both kerbs
				used += _add_section(st, func(s: SurfaceTool) -> void:
					Buildings.church_into(s, xf, rng, minf(size.x, 10.0),
						minf(size.y, 4.2), rng.randf_range(5.6, 6.7)))
			"market":
				used += _add_section(st, func(s: SurfaceTool) -> void:
					Buildings.market_well_into(s, xf * Transform3D(Basis(),
						Vector3(0, Buildings.ROAD_LIFT + 0.04, -0.6)), rng, 2.2))
			"guard":
				used += _guard_into(st, xf, rng, size.x, size.y)
			"wall":
				used += _wall_into(st, xf, rng, size.x)
			_:
				pass
		hist["kinds"][kind] = int(hist["kinds"].get(kind, 0)) + 1
		if kind == "house" or kind == "tavern" or kind == "warehouse" or kind == "church":
			# the smoke leaves the top of the chimney, so the anchor is measured off the
			# building's own spec instead of its footprint
			var top: float = 9.0
			var ch := Vector3.ZERO
			if spec_by_plot.has(i):
				var bs: Dictionary = specs[int(spec_by_plot[i])]
				top = float(bs["h"])
				ch = bs["chimney"]
			smoke_anchors.append(Vector3(p.x + ch.x, gy + top + 0.75, p.y + ch.z))

	# --- doorsteps: where every building's step lands on the kerb, fixed before the props
	# are emitted (the props pay for them)
	var chains: Array = door_chains(b_plots, specs, streets, land_at)
	var props: Dictionary = _props_into(st, plan, streets, chains, land_at, rng)
	used += int(props["verts"])

	# --- buildings: every one of them gets the richest detail tier the budget still holds
	var smoke_puffs: int = clampi(SMOKE_MIN_PUFFS + int(float(b_plots.size()) * 0.03),
		SMOKE_MIN_PUFFS, SMOKE_MAX_PUFFS)
	var budget: int = VERT_BUDGET - used - smoke_puffs * 6 - 64
	var details: Array = _detail_plan(specs, budget, rng)
	var detail_hist: Dictionary = {"0": 0, "1": 0, "2": 0, "3": 0}
	for i in b_plots.size():
		var plot: Dictionary = b_plots[i]
		var spec: Dictionary = specs[i]
		var p: Vector2 = plot["pos"]
		var size: Vector2 = plot["size"]
		var rot: float = float(plot.get("rot", 0.0))
		var kind: String = String(plot.get("kind", "house"))
		var xf := Transform3D(Basis(Vector3.UP, rot), Vector3(p.x, float(spec["gy"]), p.y))
		var n: int = 0
		if float(spec["slope"]) > 0.45:
			# masonry under the BUILDING footprint (not the bigger plot), so the skirt does
			# not reach into the street the building was moved off
			n += _fill_into(st, xf, Vector2(float(spec["w"]), float(spec["d"])),
				float(spec["slope"]))
		var d: int = int(details[i])
		n += timber_building(st, xf, spec, {"detail": d})
		used += n
		detail_hist[str(d)] = int(detail_hist.get(str(d), 0)) + 1
		built += 1
		# house-variance bookkeeping: what this town actually built, so the histogram the
		# test reads is measured from the same parameters the meshes were made with
		hist["houses"] = int(hist["houses"]) + 1
		var pk: String = str(int(spec["pitch"]))
		hist["pitch_classes"][pk] = int(hist["pitch_classes"].get(pk, 0)) + 1
		hist["pitch_deg"].append(snappedf(float(spec["pitch_deg"]), 0.1))
		var rk: String = (spec["roof"] as Color).to_html(false)
		hist["roofs"][rk] = int(hist["roofs"].get(rk, 0)) + 1
		var sk: String = str(int(spec["storeys"]))
		hist["storeys"][sk] = int(hist["storeys"].get(sk, 0)) + 1
		hist["widths"].append(float(spec["w"]))
		hist["depths"].append(float(spec["d"]))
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
	var puffs: int = smoke_puffs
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
		"smoke_alpha": SMOKE_ALPHA,
		"quay_points": quay_line.size(),
		"road_verts": int(streets["verts"]),
		"road_lift": Buildings.ROAD_LIFT,
		"crane": has_crane,
		"warehouses": int(plan.get("warehouses", 0)),
		"breakwater_points": breakwater.size(),
		"rocks": rocks,
		"hist": hist,
		"tier": int(plan.get("tier", 1)),
		"plan": plan,
		"land": land,
		"shore_dir": shore_dir,
		"streets": streets,
		"placed": placed,
		"doors": {"chains": chains, "direct": int(props.get("direct", 0)),
			"paths": int(props.get("paths", 0))},
		"props": props,
		"buildings": {"details": details, "detail_hist": detail_hist,
			"budget": budget, "specs": specs, "b_plots": b_plots},
	}


## Every building starts at the shell tier and the town buys detail upwards while it fits:
## first every house gets a window, then the timber framing, then the flank framing. The
## order is rotated by a salted offset so the rich tier does not always land on the quay end.
static func _detail_plan(specs: Array, budget: int, rng: RandomNumberGenerator) -> Array:
	var n: int = specs.size()
	var out: Array = []
	var total: int = 0
	for i in n:
		out.append(DETAIL_SHELL)
		total += _cost_of(specs[i], DETAIL_SHELL)
	if n == 0:
		return out
	var off: int = rng.randi_range(0, n - 1)
	for tier in [DETAIL_WINDOW, DETAIL_TIMBER, DETAIL_FULL]:
		for k in n:
			var i: int = (k + off) % n
			if int(out[i]) != tier - 1:
				continue
			var cost: int = _cost_of(specs[i], tier)
			var cur: int = _cost_of(specs[i], int(out[i]))
			if total - cur + cost <= budget:
				out[i] = tier
				total += cost - cur
	return out


## What one building costs at a tier: the tier's own geometry plus the masonry skirt a
## building on a slope needs.
static func _cost_of(spec: Dictionary, tier: int) -> int:
	var table: Array = COST_DETAIL.get(String(spec.get("kind", "house")), COST_MAX)
	return int(table[tier]) + (24 if float(spec.get("slope", 0.0)) > 0.45 else 0)


# ------------------------------------------------------------------- building specs

## Everything random about one building, fixed before a single vertex is emitted. Keeping
## the spec separate from the builder is what lets the town know how big each building will
## be (for the doorstep chains) before it commits to building it.
static func spec_for(plot: Dictionary, rng: RandomNumberGenerator, house_i: int,
		salt_pitch: int, salt_roof: int, gy: float, salt_wall: int = 0) -> Dictionary:
	var kind: String = String(plot.get("kind", "house"))
	var size: Vector2 = plot["size"]
	var storeys: int = 1 if (house_i % 2 == 0) else 2
	var pitch_i: int = posmod(house_i * 2 + salt_pitch, ROOF_PITCH_DEG.size())
	# walk the palette by five: five is coprime with both the seven wall colours and the six
	# roof colours, so consecutive houses on a street never share a wall or a roof, and a
	# town of eight buildings already shows five different plaster hues.
	var wall_i: int = posmod(house_i * 5 + salt_wall, WALL_PALETTE.size())
	var wall: Color = WALL_PALETTE[wall_i]
	var roof: Color = ROOF_PALETTE[0]
	var roof_i: int = 0
	for k in ROOF_PALETTE.size():
		var idx: int = posmod(house_i * 5 + salt_roof + k, ROOF_PALETTE.size())
		var cand: Color = ROOF_PALETTE[idx]
		if absf(cand.get_luminance() - wall.get_luminance()) >= ROOF_WALL_LUM_GAP:
			roof = cand
			roof_i = idx
			break
	var timber: Color = Buildings.C_WOOD_DARK.lerp(Buildings.C_WOOD, rng.randf() * 0.35)
	var stone: Color = Buildings.C_STONE_DARK.lerp(Buildings.C_STONE_MID, rng.randf() * 0.5)
	var ov: float = rng.randf_range(OV_MIN, OV_MAX)
	# depth: a low-discrepancy walk across a band that FITS the block pitch. The old 5.2..9.2 m
	# depths straddled the 12.5 m rows, so every street ran through the middle of a row of
	# houses; the depth is now 3.3..4.4 m and a two-sided row fits between two streets with
	# 0.4 m to spare. The walk is still low-discrepancy, so a town shows the whole band.
	var u: float = fposmod(float(house_i) * 0.38196601125, 1.0)
	var w: float = 4.8
	var d: float = lerpf(BUILD_D_MIN, BUILD_D_MAX, u)
	var wall_h: float = 3.4
	match kind:
		"warehouse":
			w = clampf(size.x * 1.05, 8.5, 13.5)
			d = lerpf(BUILD_D_MIN + 0.35, BUILD_D_MAX, u)
			wall_h = rng.randf_range(3.4, 4.0)
		"tavern":
			w = clampf(size.x * 1.0, 7.2, 9.8)
			d = lerpf(BUILD_D_MIN + 0.15, BUILD_D_MAX, u)
			wall_h = rng.randf_range(3.4, 4.2)
		_:
			# tall and narrow: the plaster band is 3.2..3.5 m for a cottage and 3.8..4.2 m
			# for a two-storey house, so the street reads as a row of gable ends
			w = clampf(size.x * 0.76, 4.4, 4.7)
			d = lerpf(BUILD_D_MIN, BUILD_D_MAX, u)
			wall_h = rng.randf_range(3.8, 4.2) if storeys >= 2 else rng.randf_range(3.2, 3.5)
	d = clampf(d, BUILD_D_MIN, BUILD_D_MAX)
	wall_h = clampf(wall_h, WALL_H_MIN, WALL_H_MAX)
	var pitch_deg: float = float(ROOF_PITCH_DEG[pitch_i])
	var rise: float = maxf(tan(deg_to_rad(pitch_deg)) * (w * 0.5), 0.10)
	var h: float = PLINTH_H + wall_h + rise
	# a warehouse is WIDE: never taller than w / 1.35, so the three silhouettes keep their
	# stacking (slender house, mid tavern, wide warehouse)
	if kind == "warehouse":
		h = minf(h, w / 1.35)
		rise = maxf(h - PLINTH_H - wall_h, 0.10)
		pitch_deg = rad_to_deg(atan2(rise, maxf(w * 0.5, 0.05)))
	var wall_w: float = w - ov * 2.0
	var wall_d: float = d - ov * 2.0
	return {
		"kind": kind,
		"w": w, "d": d, "h": h, "overhang": ov,
		"storeys": storeys, "pitch": pitch_i,
		"pitch_deg": pitch_deg,
		"roof": roof, "wall": wall, "timber": timber, "stone": stone,
		"wall_w": wall_w, "wall_d": wall_d, "wall_h": wall_h, "rise": rise,
		"eave": PLINTH_H + wall_h, "ridge": RIDGE_CAP_COL,
		"wall_i": wall_i, "roof_i": roof_i, "roof_gap": absf(roof.get_luminance() - wall.get_luminance()),
		"chimney": Vector3(rng.randf_range(-0.3, 0.3) * wall_w, 0.0,
			rng.randf_range(-0.24, 0.24) * wall_d),
		"gy": gy,
		"slope": 0.0,
		"sign": kind == "tavern",
	}


## The published town palette: walls, roofs, streets, quay and props. One dictionary with
## five named groups, so the art contract and the tests read the same address book.
static func palette() -> Dictionary:
	return {
		"walls": WALL_PALETTE,
		"roofs": ROOF_PALETTE,
		"streets": [Buildings.ROAD_COL_A, Buildings.ROAD_COL_B, KERB_COL, KERB_FACE,
			STEP_COL, PATH_COL],
		"quay": [Color(0.41, 0.40, 0.37), Color(0.35, 0.34, 0.31),
			Buildings.QUAY_CAP_COL, Buildings.QUAY_CAP_FACE, Color(0.30, 0.29, 0.27)],
		"props": [AWNING_COL_A, AWNING_COL_B, BOLLARD_COL, SIGN_COL, LAMP_COL,
			CARGO_A, CARGO_B, ROCK_COL, ROCK_DARK],
	}


static func _wall_colour(rng: RandomNumberGenerator) -> Color:
	return WALL_PALETTE[rng.randi_range(0, WALL_PALETTE.size() - 1)]


# ------------------------------------------------------------------ cheap primitives

static func _q(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		col: Color) -> int:
	st.set_color(col); st.add_vertex(a)
	st.set_color(col); st.add_vertex(b)
	st.set_color(col); st.add_vertex(c)
	st.set_color(col); st.add_vertex(a)
	st.set_color(col); st.add_vertex(c)
	st.set_color(col); st.add_vertex(d)
	return 6


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> int:
	st.set_color(col); st.add_vertex(a)
	st.set_color(col); st.add_vertex(b)
	st.set_color(col); st.add_vertex(c)
	return 3


## A quad whose normal is turned towards `want`: the town material is double sided, but a
## flipped winding still makes the face light from behind, which is why every horizontal
## face goes through here instead of being wound by hand.
static func _q_want(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		want: Vector3, col: Color) -> int:
	if (b - a).cross(c - a).dot(want) < 0.0:
		return _q(st, a, d, c, b, col)
	return _q(st, a, b, c, d, col)


## Deterministic per-face colour jitter: +-WALL_JITTER of the base colour, keyed by the
## face's own world position so the same building always gets the same variation. This is
## the surface variation that replaces a texture on the plaster.
const WALL_JITTER := 0.04


static func _jitter_face(col: Color, at: Vector3) -> Color:
	var h: float = fposmod(sin(at.x * 12.9898 + at.y * 78.233 + at.z * 37.719) * 43758.5453, 1.0)
	var f: float = 1.0 + (h * 2.0 - 1.0) * WALL_JITTER
	return Color(clampf(col.r * f, 0.0, 1.0), clampf(col.g * f, 0.0, 1.0),
		clampf(col.b * f, 0.0, 1.0))


## A quad with a colour per corner, turned towards `want`. The plinth uses it to fade from a
## darker stone at the ground to the plaster stone at the top: a plinth ROW, not a flat box.
static func _q_want_grad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		want: Vector3, ca: Color, cb: Color, cc: Color, cd: Color) -> int:
	if (b - a).cross(c - a).dot(want) < 0.0:
		return _q4(st, a, d, c, b, ca, cd, cc, cb)
	return _q4(st, a, b, c, d, ca, cb, cc, cd)


static func _q4(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ca: Color, cb: Color, cc: Color, cd: Color) -> int:
	st.set_color(ca); st.add_vertex(a)
	st.set_color(cb); st.add_vertex(b)
	st.set_color(cc); st.add_vertex(c)
	st.set_color(ca); st.add_vertex(a)
	st.set_color(cc); st.add_vertex(c)
	st.set_color(cd); st.add_vertex(d)
	return 6


static func _face_z(st: SurfaceTool, xf: Transform3D, z: float, x0: float, x1: float,
		y0: float, y1: float, nz: float, col: Color) -> int:
	return _q_want(st, xf * Vector3(x0, y0, z), xf * Vector3(x1, y0, z),
		xf * Vector3(x1, y1, z), xf * Vector3(x0, y1, z), Vector3(0, 0, nz), col)


static func _face_x(st: SurfaceTool, xf: Transform3D, x: float, z0: float, z1: float,
		y0: float, y1: float, nx: float, col: Color) -> int:
	return _q_want(st, xf * Vector3(x, y0, z0), xf * Vector3(x, y0, z1),
		xf * Vector3(x, y1, z1), xf * Vector3(x, y1, z0), Vector3(nx, 0, 0), col)


static func _face_y(st: SurfaceTool, xf: Transform3D, y: float, x0: float, x1: float,
		z0: float, z1: float, ny: float, col: Color) -> int:
	return _q_want(st, xf * Vector3(x0, y, z0), xf * Vector3(x1, y, z0),
		xf * Vector3(x1, y, z1), xf * Vector3(x0, y, z1), Vector3(0, ny, 0), col)


## A timber member laid on a vertical facade: a single quad, `width` thick, from a to b.
## `axis` 0 puts the member on the plane z = plane (a and b are x/y), axis 1 on x = plane
## (a and b are z/y).
static func _plank(st: SurfaceTool, xf: Transform3D, axis: int, plane: float, nz: float,
		a: Vector2, b: Vector2, width: float, col: Color) -> int:
	var dv: Vector2 = b - a
	if dv.length() < 0.0001:
		return 0
	var nv: Vector2 = Vector2(-dv.y, dv.x).normalized() * (width * 0.5)
	var want := Vector3(0, 0, nz) if axis == 0 else Vector3(nz, 0, 0)
	var p0: Vector3
	var p1: Vector3
	var p2: Vector3
	var p3: Vector3
	if axis == 0:
		p0 = xf * Vector3(a.x + nv.x, a.y + nv.y, plane)
		p1 = xf * Vector3(b.x + nv.x, b.y + nv.y, plane)
		p2 = xf * Vector3(b.x - nv.x, b.y - nv.y, plane)
		p3 = xf * Vector3(a.x - nv.x, a.y - nv.y, plane)
	else:
		p0 = xf * Vector3(plane, a.y + nv.y, a.x + nv.x)
		p1 = xf * Vector3(plane, b.y + nv.y, b.x + nv.x)
		p2 = xf * Vector3(plane, b.y - nv.y, b.x - nv.x)
		p3 = xf * Vector3(plane, a.y - nv.y, a.x - nv.x)
	return _q_want(st, p0, p1, p2, p3, want, col)


## A tapered n-gon post (no bottom cap): `seg` side quads plus an n-gon top.
static func _post(st: SurfaceTool, xf: Transform3D, base: Vector3, r0: float, r1: float,
		h: float, seg: int, col: Color, cap_col: Color = Color(0, 0, 0, 0)) -> int:
	var n: int = 0
	var top: Color = col if cap_col.a <= 0.0 else cap_col
	for i in seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var p0: Vector3 = base + Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var p1: Vector3 = base + Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
		var q0: Vector3 = base + Vector3(cos(a0) * r1, h, sin(a0) * r1)
		var q1: Vector3 = base + Vector3(cos(a1) * r1, h, sin(a1) * r1)
		n += _q_want(st, xf * p0, xf * p1, xf * q1, xf * q0,
			Vector3(p0.x + p1.x, 0.0, p0.z + p1.z), col)
	for i in seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		n += _tri(st, xf * (base + Vector3(0.0, h, 0.0)),
			xf * (base + Vector3(cos(a0) * r1, h, sin(a0) * r1)),
			xf * (base + Vector3(cos(a1) * r1, h, sin(a1) * r1)), top)
	return n


## A slab (a box without a bottom face): four sides plus a top.
static func _slab(st: SurfaceTool, xf: Transform3D, c: Vector3, sx: float, sy: float,
		sz: float, col: Color, top_col: Color) -> int:
	var n: int = 0
	var hx: float = sx * 0.5
	var hy: float = sy * 0.5
	var hz: float = sz * 0.5
	n += _face_z(st, xf, c.z + hz, c.x - hx, c.x + hx, c.y - hy, c.y + hy, 1.0, col)
	n += _face_z(st, xf, c.z - hz, c.x - hx, c.x + hx, c.y - hy, c.y + hy, -1.0, col)
	n += _face_x(st, xf, c.x + hx, c.z - hz, c.z + hz, c.y - hy, c.y + hy, 1.0, col)
	n += _face_x(st, xf, c.x - hx, c.z - hz, c.z + hz, c.y - hy, c.y + hy, -1.0, col)
	n += _face_y(st, xf, c.y + hy, c.x - hx, c.x + hx, c.z - hz, c.z + hz, 1.0, top_col)
	return n


# -------------------------------------------------------------------- facades

## One long facade in the plane z = zf (local), facing nz, with a row of window openings.
## `wins` is an Array of [x0, x1, y0, y1, lit]; the openings are real holes (the wall is
## emitted as bands and piers around them) with four reveals and a pane WIN_RECESS back.
## Returns {verts, piers}.
static func _facade_z(st: SurfaceTool, xf: Transform3D, zf: float, nz: float, hw: float,
		y0: float, y1: float, wins: Array, wall: Color, glass_lit: Color, glass_dim: Color,
		recess: float, stone: Color) -> Dictionary:
	var jq := func(xa: float, xb: float, ya: float, yb: float) -> Color:
		return _jitter_face(wall, xf * Vector3((xa + xb) * 0.5, (ya + yb) * 0.5, zf))
	if wins.is_empty():
		return {"verts": _face_z(st, xf, zf, -hw, hw, y0, y1, nz, jq.call(-hw, hw, y0, y1)),
			"piers": [[-hw, hw]]}
	var n: int = 0
	var zin: float = zf - nz * recess
	var wy0: float = INF
	var wy1: float = -INF
	for wv in wins:
		wy0 = minf(wy0, float(wv[2]))
		wy1 = maxf(wy1, float(wv[3]))
	n += _face_z(st, xf, zf, -hw, hw, y0, wy0, nz, jq.call(-hw, hw, y0, wy0))
	n += _face_z(st, xf, zf, -hw, hw, wy1, y1, nz, jq.call(-hw, hw, wy1, y1))
	var xs: Array = []
	for wv in wins:
		xs.append([float(wv[0]), float(wv[1]), bool(wv[4])])
	xs.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var piers: Array = []
	var cursor: float = -hw
	for wv in xs:
		if float(wv[0]) > cursor + 0.02:
			n += _face_z(st, xf, zf, cursor, float(wv[0]), wy0, wy1, nz,
				jq.call(cursor, float(wv[0]), wy0, wy1))
			piers.append([cursor, float(wv[0])])
		cursor = float(wv[1])
	if cursor < hw - 0.02:
		n += _face_z(st, xf, zf, cursor, hw, wy0, wy1, nz, jq.call(cursor, hw, wy0, wy1))
		piers.append([cursor, hw])
	var jamb: Color = stone.darkened(0.10)
	var sill: Color = stone.lightened(0.22)
	for wv in xs:
		var x0: float = float(wv[0])
		var x1: float = float(wv[1])
		var col: Color = glass_lit if bool(wv[2]) else glass_dim
		n += _face_x(st, xf, x0, zin, zf, wy0, wy1, 1.0, jamb)
		n += _face_x(st, xf, x1, zin, zf, wy0, wy1, -1.0, jamb)
		n += _face_y(st, xf, wy0, x0, x1, minf(zf, zin), maxf(zf, zin), 1.0, sill)
		n += _face_y(st, xf, wy1, x0, x1, minf(zf, zin), maxf(zf, zin), -1.0, sill)
		n += _face_z(st, xf, zin, x0, x1, wy0, wy1, nz, col)
	return {"verts": n, "piers": piers}


## Timber framing on a facade that has no openings: n_v verticals spread across it and n_d
## braces in the outer bays.
static func _timber_plain(st: SurfaceTool, xf: Transform3D, axis: int, plane: float,
		nz: float, a0: float, a1: float, y0: float, y1: float, n_v: int, n_d: int,
		col: Color) -> int:
	var n: int = 0
	var span: float = a1 - a0
	for i in n_v:
		var t: float = (float(i) + 0.5) / float(n_v)
		var x: float = a0 + span * t
		n += _plank(st, xf, axis, plane, nz, Vector2(x, y0 + 0.06), Vector2(x, y1 - 0.06),
			TIMBER_V, col)
	for i in n_d:
		var x0: float = a0 + span * 0.06
		var x1: float = a0 + span * 0.30
		var x2: float = a1 - span * 0.30
		var x3: float = a1 - span * 0.06
		if i % 2 == 0:
			n += _plank(st, xf, axis, plane, nz, Vector2(x0, y0 + 0.10),
				Vector2(x1, y0 + (y1 - y0) * 0.58), TIMBER_D, col)
		else:
			n += _plank(st, xf, axis, plane, nz, Vector2(x3, y0 + 0.10),
				Vector2(x2, y0 + (y1 - y0) * 0.58), TIMBER_D, col)
	return n


# ------------------------------------------------------------------ buildings

## Build one timber-framed building straight into the town SurfaceTool. `spec` comes from
## spec_for(); `opts` may force a detail tier and any colour, which is what the test uses to
## isolate one member type.
static func timber_building(st: SurfaceTool, xf: Transform3D, spec: Dictionary,
		opts: Dictionary = {}) -> int:
	var n: int = 0
	var kind: String = String(spec.get("kind", "house"))
	var detail: int = clampi(int(opts.get("detail", DETAIL_FULL)), 0, DETAIL_FULL)
	var w: float = float(spec["w"])
	var d: float = float(spec["d"])
	var h: float = float(spec["h"])
	var ov: float = clampf(float(opts.get("overhang", spec["overhang"])), OV_MIN, OV_MAX)
	var wall: Color = opts.get("wall", spec["wall"])
	var timber: Color = opts.get("timber", spec["timber"])
	var roof: Color = opts.get("roof", spec["roof"])
	var stone: Color = opts.get("stone", spec["stone"])
	var ridge: Color = opts.get("ridge", spec.get("ridge", RIDGE_CAP_COL))
	var glass_lit: Color = opts.get("glass_lit", Buildings.C_GLASS)
	var glass_dim: Color = opts.get("glass_dim", Buildings.C_GLASS_DIM)
	var along_z: bool = kind != "warehouse"

	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var hww: float = (w - ov * 2.0) * 0.5
	var hdd: float = (d - ov * 2.0) * 0.5
	var footing: float = PLINTH_H
	var wall_h: float = float(spec["wall_h"])
	var rise: float = maxf(h - footing - wall_h, 0.10)
	var eave_y: float = footing + wall_h

	# --- plinth: four faces proud of the wall, fading from a darker course at the ground to
	# the stone at the top — a plinth ROW, readable as a band without a second quad.
	var pw: float = hww + PLINTH_PROUD
	var pd: float = hdd + PLINTH_PROUD
	var stone_lo: Color = stone.darkened(0.30)
	n += _q_want_grad(st, xf * Vector3(-pw, 0.0, pd), xf * Vector3(pw, 0.0, pd),
		xf * Vector3(pw, footing, pd), xf * Vector3(-pw, footing, pd), Vector3(0, 0, 1),
		stone_lo, stone_lo, stone, stone)
	n += _q_want_grad(st, xf * Vector3(pw, 0.0, -pd), xf * Vector3(-pw, 0.0, -pd),
		xf * Vector3(-pw, footing, -pd), xf * Vector3(pw, footing, -pd), Vector3(0, 0, -1),
		stone_lo, stone_lo, stone, stone)
	n += _q_want_grad(st, xf * Vector3(pw, 0.0, pd), xf * Vector3(pw, 0.0, -pd),
		xf * Vector3(pw, footing, -pd), xf * Vector3(pw, footing, pd), Vector3(1, 0, 0),
		stone_lo, stone_lo, stone, stone)
	n += _q_want_grad(st, xf * Vector3(-pw, 0.0, -pd), xf * Vector3(-pw, 0.0, pd),
		xf * Vector3(-pw, footing, pd), xf * Vector3(-pw, footing, -pd), Vector3(-1, 0, 0),
		stone_lo, stone_lo, stone, stone)

	# --- the street facade: recessed openings when the tier allows one
	var n_win: int = 1
	if detail >= DETAIL_FULL and hww * 2.0 >= 3.5:
		n_win = 2
	var win_w: float = clampf(hww * 0.42, 0.62, 1.02)
	var win_y0: float = footing + wall_h * 0.52
	var win_y1: float = win_y0 + minf(1.15, wall_h * 0.28)
	var wins: Array = []
	if detail >= DETAIL_WINDOW:
		if n_win == 1:
			wins.append([-win_w * 0.5, win_w * 0.5, win_y0, win_y1, true])
		else:
			var c: float = hww * 0.48
			wins.append([-c - win_w * 0.5, -c + win_w * 0.5, win_y0, win_y1, true])
			wins.append([c - win_w * 0.5, c + win_w * 0.5, win_y0, win_y1, false])
	var front: Dictionary = _facade_z(st, xf, hdd, 1.0, hww, footing, eave_y, wins, wall,
		glass_lit, glass_dim, WIN_RECESS, stone)
	n += int(front["verts"])
	# --- back and flanks: plain walls; the flat panes wait for the richest tier, where they
	# still buy a lit window on the far side of the building for six vertices
	var wall_mid: float = (footing + eave_y) * 0.5
	n += _face_z(st, xf, -hdd, -hww, hww, footing, eave_y, -1.0,
		_jitter_face(wall, xf * Vector3(0.0, wall_mid, -hdd)))
	n += _face_x(st, xf, hww, -hdd, hdd, footing, eave_y, 1.0,
		_jitter_face(wall, xf * Vector3(hww, wall_mid, 0.0)))
	n += _face_x(st, xf, -hww, -hdd, hdd, footing, eave_y, -1.0,
		_jitter_face(wall, xf * Vector3(-hww, wall_mid, 0.0)))
	if detail >= DETAIL_FULL:
		var by: float = footing + wall_h * 0.52
		var bh: float = minf(1.05, wall_h * 0.26)
		n += _face_z(st, xf, -hdd - 0.03, -win_w * 0.5, win_w * 0.5, by, by + bh, -1.0,
			glass_dim if n_win == 1 else glass_lit)
		for sx in [-1.0, 1.0]:
			n += _face_x(st, xf, sx * (hww + 0.03), -hdd * 0.20, hdd * 0.20, by, by + bh,
				sx, glass_dim)

	# --- gable roof: two slopes, an overhang past the wall, a hanging fascia and a ridge cap
	n += _gable_into(st, xf, eave_y, h, hw, hd, hww, hdd, roof, wall, along_z, ridge)

	# --- timber framing: 2..4 verticals and 2..3 braces per facade
	if detail >= DETAIL_TIMBER:
		var piers: Array = front["piers"]
		if piers.is_empty():
			n += _timber_plain(st, xf, 0, hdd + TIMBER_PROUD, 1.0, -hww, hww, footing, eave_y,
				3, 2, timber)
		else:
			var nv: int = clampi(piers.size(), 2, 4)
			for i in nv:
				var pc: float = (float(piers[i][0]) + float(piers[i][1])) * 0.5
				n += _plank(st, xf, 0, hdd + TIMBER_PROUD, 1.0,
					Vector2(pc, footing + 0.06), Vector2(pc, eave_y - 0.06), TIMBER_V, timber)
			var d0: Array = piers[0]
			var d1: Array = piers[piers.size() - 1]
			n += _plank(st, xf, 0, hdd + TIMBER_PROUD, 1.0,
				Vector2(float(d0[0]) + 0.12, footing + 0.10),
				Vector2(float(d0[1]) - 0.12, footing + wall_h * 0.58), TIMBER_D, timber)
			n += _plank(st, xf, 0, hdd + TIMBER_PROUD, 1.0,
				Vector2(float(d1[1]) - 0.12, footing + 0.10),
				Vector2(float(d1[0]) + 0.12, footing + wall_h * 0.58), TIMBER_D, timber)
		n += _timber_plain(st, xf, 0, -hdd - TIMBER_PROUD, -1.0, -hww, hww, footing, eave_y,
			3, 2, timber)
	if detail >= DETAIL_FULL:
		for sx in [-1.0, 1.0]:
			n += _timber_plain(st, xf, 1, sx * (hww + TIMBER_PROUD), sx, -hdd, hdd,
				footing, eave_y, 2, 2, timber)

	# --- door: a dark leaf on the street facade
	var door_w: float = minf(1.15, hww * 0.55)
	var door_h: float = minf(2.10, wall_h * 0.70)
	n += _face_z(st, xf, hdd + 0.02, -door_w, door_w, footing, footing + door_h, 1.0,
		Buildings.C_DOOR)
	n += _face_z(st, xf, hdd + 0.03, -door_w - 0.10, door_w + 0.10, footing + door_h,
		footing + door_h + 0.16, 1.0, timber)

	# --- chimney: two faces and a cap, just past the ridge
	if detail >= DETAIL_TIMBER:
		var ch: Vector3 = spec["chimney"]
		var cy0: float = h - 0.35
		var cy1: float = h + 0.72
		n += _face_z(st, xf, ch.z + 0.31, ch.x - 0.31, ch.x + 0.31, cy0, cy1, 1.0,
			Buildings.C_STONE_MID)
		n += _face_x(st, xf, ch.x + 0.31, ch.z - 0.31, ch.z + 0.31, cy0, cy1, 1.0,
			Buildings.C_STONE_MID)
		n += _face_y(st, xf, cy1, ch.x - 0.36, ch.x + 0.36, ch.z - 0.36, ch.z + 0.36, 1.0,
			Buildings.C_STONE_LIGHT)

	# --- tavern sign bracket: a post, an arm and a hanging board
	if kind == "tavern" and detail >= DETAIL_WINDOW:
		var sy: float = footing + wall_h * 0.70
		var sx: float = hww * 0.70
		var reach: float = 1.15
		n += _plank(st, xf, 0, hdd + 0.03, 1.0, Vector2(sx, sy - 1.30), Vector2(sx, sy),
			TIMBER_V, timber)
		n += _face_y(st, xf, sy, sx - 0.07, sx + 0.07, hdd, hdd + reach, 1.0, timber)
		n += _face_x(st, xf, sx, hdd + reach - 0.62, hdd + reach - 0.04, sy - 1.02, sy - 0.16,
			1.0, SIGN_COL)
		n += _face_x(st, xf, sx, hdd + reach - 0.62, hdd + reach - 0.04, sy - 0.10, sy,
			1.0, timber)

	# --- warehouse hoist beam over the cargo door
	if kind == "warehouse" and detail >= DETAIL_WINDOW:
		n += _face_y(st, xf, footing + wall_h + 0.12, -0.17, 0.17, hdd, hdd + 1.5, 1.0, timber)
		n += _face_z(st, xf, hdd + 1.5, -0.10, 0.10, footing + wall_h - 1.1,
			footing + wall_h + 0.12, 1.0, Buildings.C_ROPE)
	return n


## One roof slope in ROOF_ROWS stepped tile rows. The rows are a shallow staircase that
## starts and ends exactly on the slope line (so the eave stays on the wall top and the
## ridge on the spec height), and each row down from the ridge is 2 % darker — a tiled roof
## read from 34 m without a texture.
static func _slope_into(st: SurfaceTool, xf: Transform3D, e0: Vector3, e1: Vector3,
		r0: Vector3, r1: Vector3, roof: Color, want: Vector3) -> int:
	var n: int = 0
	var step: float = 0.05
	var rows: int = ROOF_ROWS
	for row in rows:
		var t0: float = float(row) / float(rows)
		var t1: float = float(row + 1) / float(rows)
		var o0: float = step * (float(row) - float(rows - 1) * t0)
		var o1: float = step * (float(row) - float(rows - 1) * t1)
		var a: Vector3 = e0.lerp(r0, t0) + Vector3.UP * o0
		var b: Vector3 = e1.lerp(r1, t0) + Vector3.UP * o0
		var c: Vector3 = e1.lerp(r1, t1) + Vector3.UP * o1
		var d: Vector3 = e0.lerp(r0, t1) + Vector3.UP * o1
		var dk: float = ROOF_ROW_DARKEN * float(rows - 1 - row)
		var col := Color(roof.r * (1.0 - dk), roof.g * (1.0 - dk), roof.b * (1.0 - dk))
		n += _q_want(st, xf * a, xf * b, xf * c, xf * d, want, col)
	return n


## The gable roof: two slopes from the eave line to the ridge, a gable triangle at each end,
## a fascia hanging off both eaves and a pale ridge cap quad laid along the ridge. `ov` is
## the visible overhang past the wall face; the eave line is `eave_y`, the wall top.
static func _gable_into(st: SurfaceTool, xf: Transform3D, eave_y: float, ridge_y: float,
		hw: float, hd: float, hww: float, hdd: float, roof: Color, wall: Color,
		along_z: bool, ridge: Color) -> int:
	var n: int = 0
	var fascia: Color = roof.darkened(0.34)
	if along_z:
		n += _slope_into(st, xf, Vector3(-hw, eave_y, -hd), Vector3(-hw, eave_y, hd),
			Vector3(0.0, ridge_y, -hd), Vector3(0.0, ridge_y, hd), roof, Vector3(-1.0, 1.0, 0.0))
		n += _slope_into(st, xf, Vector3(hw, eave_y, hd), Vector3(hw, eave_y, -hd),
			Vector3(0.0, ridge_y, hd), Vector3(0.0, ridge_y, -hd), roof, Vector3(1.0, 1.0, 0.0))
		n += _tri(st, xf * Vector3(-hww, eave_y, -hdd), xf * Vector3(hww, eave_y, -hdd),
			xf * Vector3(0.0, ridge_y, -hdd), wall)
		n += _tri(st, xf * Vector3(hww, eave_y, hdd), xf * Vector3(-hww, eave_y, hdd),
			xf * Vector3(0.0, ridge_y, hdd), wall)
		n += _q_want(st, xf * Vector3(-hw, eave_y, -hd), xf * Vector3(-hw, eave_y, hd),
			xf * Vector3(-hw, eave_y - FASCIA_H, hd), xf * Vector3(-hw, eave_y - FASCIA_H, -hd),
			Vector3(-1.0, 0.0, 0.0), fascia)
		n += _q_want(st, xf * Vector3(hw, eave_y, hd), xf * Vector3(hw, eave_y, -hd),
			xf * Vector3(hw, eave_y - FASCIA_H, -hd), xf * Vector3(hw, eave_y - FASCIA_H, hd),
			Vector3(1.0, 0.0, 0.0), fascia)
		# ridge cap: one bright quad along the ridge, so the roofline reads as a line from 120 m
		var cy: float = ridge_y + 0.012
		var cw: float = RIDGE_CAP_W * 0.5
		n += _q_want(st, xf * Vector3(-cw, cy, -hd), xf * Vector3(cw, cy, -hd),
			xf * Vector3(cw, cy, hd), xf * Vector3(-cw, cy, hd), Vector3.UP, ridge)
	else:
		n += _slope_into(st, xf, Vector3(-hw, eave_y, -hd), Vector3(hw, eave_y, -hd),
			Vector3(-hw, ridge_y, 0.0), Vector3(hw, ridge_y, 0.0), roof, Vector3(0.0, 1.0, -1.0))
		n += _slope_into(st, xf, Vector3(hw, eave_y, hd), Vector3(-hw, eave_y, hd),
			Vector3(hw, ridge_y, 0.0), Vector3(-hw, ridge_y, 0.0), roof, Vector3(0.0, 1.0, 1.0))
		n += _tri(st, xf * Vector3(-hww, eave_y, -hdd), xf * Vector3(-hww, eave_y, hdd),
			xf * Vector3(-hww, ridge_y, 0.0), wall)
		n += _tri(st, xf * Vector3(hww, eave_y, hdd), xf * Vector3(hww, eave_y, -hdd),
			xf * Vector3(hww, ridge_y, 0.0), wall)
		n += _q_want(st, xf * Vector3(-hw, eave_y, -hd), xf * Vector3(hw, eave_y, -hd),
			xf * Vector3(hw, eave_y - FASCIA_H, -hd), xf * Vector3(-hw, eave_y - FASCIA_H, -hd),
			Vector3(0.0, 0.0, -1.0), fascia)
		n += _q_want(st, xf * Vector3(hw, eave_y, hd), xf * Vector3(-hw, eave_y, hd),
			xf * Vector3(-hw, eave_y - FASCIA_H, hd), xf * Vector3(hw, eave_y - FASCIA_H, hd),
			Vector3(0.0, 0.0, 1.0), fascia)
		var cy2: float = ridge_y + 0.012
		var cw2: float = RIDGE_CAP_W * 0.5
		n += _q_want(st, xf * Vector3(-hw, cy2, -cw2), xf * Vector3(hw, cy2, -cw2),
			xf * Vector3(hw, cy2, cw2), xf * Vector3(-hw, cy2, cw2), Vector3.UP, ridge)
	return n


## Masonry skirt under a building standing on a slope, so nothing floats. Four side faces
## only: the top is under the building and the bottom is under the ground.
static func _fill_into(st: SurfaceTool, xf: Transform3D, size: Vector2, slope: float) -> int:
	var h: float = slope + 0.9
	var sx: float = size.x * 0.98
	var sz: float = size.y * 0.98
	var y0: float = -slope - 0.80
	var y1: float = y0 + h
	var n: int = 0
	n += _face_z(st, xf, sz * 0.5, -sx * 0.5, sx * 0.5, y0, y1, 1.0, Buildings.C_STONE_DARK)
	n += _face_z(st, xf, -sz * 0.5, -sx * 0.5, sx * 0.5, y0, y1, -1.0, Buildings.C_STONE_DARK)
	n += _face_x(st, xf, sx * 0.5, -sz * 0.5, sz * 0.5, y0, y1, 1.0, Buildings.C_STONE_DARK)
	n += _face_x(st, xf, -sx * 0.5, -sz * 0.5, sz * 0.5, y0, y1, -1.0, Buildings.C_STONE_DARK)
	return n


## Curtain wall: body, walkway and merlons, a third of the cost of the old segment.
static func _wall_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		length: float) -> int:
	var n: int = 0
	var hl: float = length * 0.5
	var h: float = 3.2
	var thick: float = 1.5
	var wall: Color = Buildings.C_STONE.lerp(Buildings.C_STONE_MID, rng.randf() * 0.6)
	n += _face_z(st, xf, thick * 0.5, -hl, hl, 0.0, h, 1.0, wall)
	n += _face_z(st, xf, -thick * 0.5, -hl, hl, 0.0, h, -1.0, wall)
	n += _face_x(st, xf, hl, -thick * 0.5, thick * 0.5, 0.0, h, 1.0, wall)
	n += _face_x(st, xf, -hl, -thick * 0.5, thick * 0.5, 0.0, h, -1.0, wall)
	n += _face_y(st, xf, h, -hl, hl, -thick * 0.5, thick * 0.5, 1.0, Buildings.C_STONE_LIGHT)
	var merlons: int = maxi(2, int(length / 2.0))
	for i in merlons:
		var t: float = (float(i) + 0.5) / float(merlons)
		var x: float = -hl + length * t
		for sz in [-1.0, 1.0]:
			var z: float = sz * (thick * 0.5 + 0.05)
			n += _face_z(st, xf, z + sz * 0.18, x - 0.42, x + 0.42, h, h + 0.70, sz, wall)
			n += _face_y(st, xf, h + 0.70, x - 0.42, x + 0.42, z - 0.18, z + 0.18, 1.0,
				Buildings.C_STONE_LIGHT)
	return n


## Guard post: a stone blockhouse with a parapet, merlons and a lean-to.
static func _guard_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		w: float, d: float) -> int:
	var n: int = 0
	var wall: Color = Buildings.C_STONE.lerp(Buildings.C_STONE_LIGHT, rng.randf() * 0.5)
	var h: float = rng.randf_range(4.6, 5.6)
	var hx: float = w * 0.5
	var hz: float = d * 0.5
	n += _face_z(st, xf, hz, -hx, hx, 0.0, h, 1.0, wall)
	n += _face_z(st, xf, -hz, -hx, hx, 0.0, h, -1.0, wall)
	n += _face_x(st, xf, hx, -hz, hz, 0.0, h, 1.0, wall)
	n += _face_x(st, xf, -hx, -hz, hz, 0.0, h, -1.0, wall)
	n += _face_y(st, xf, h, -hx, hx, -hz, hz, 1.0, Buildings.C_STONE_MID)
	# parapet ring and merlons on the two long sides
	for sz in [-1.0, 1.0]:
		n += _face_z(st, xf, sz * (hz + 0.18), -hx - 0.18, hx + 0.18, h, h + 0.36, sz,
			Buildings.C_STONE_MID)
		var merlons: int = maxi(3, int(w / 1.7))
		for i in merlons:
			var t: float = (float(i) + 0.5) / float(merlons)
			var x: float = -hx + w * t
			n += _face_z(st, xf, sz * (hz + 0.18), x - 0.45, x + 0.45, h + 0.36, h + 0.86, sz,
				wall)
	n += _face_z(st, xf, hz + 0.03, -0.75, 0.75, 0.0, 2.0, 1.0, Buildings.C_DOOR)
	for sx in [-1.0, 1.0]:
		n += _face_x(st, xf, sx * (hx + 0.03), -0.22, 0.22, h * 0.55, h * 0.55 + 0.4, sx,
			Buildings.C_DOOR)
	# lean-to store against one flank
	var lx: float = -hx - 0.9
	n += _face_z(st, xf, hz, lx - 0.9, lx + 0.9, 0.0, 2.6, 1.0, Buildings.C_WOOD)
	n += _face_x(st, xf, lx - 0.9, -1.6, 1.6, 0.0, 2.6, -1.0, Buildings.C_WOOD)
	n += _face_y(st, xf, 2.6, lx - 0.9, lx + 0.9, -1.6, 1.6, 1.0, Buildings.C_WOOD_DARK)
	return n


# ------------------------------------------------------------------- streets

## Simplify a polyline (Douglas-Peucker). A row street is sampled every 6 m along a nearly
## straight coast; dropping the collinear samples halves the ribbon for free.
static func _simplify(pts: Array, tol: float) -> Array:
	var n: int = pts.size()
	if n < 3:
		return pts.duplicate()
	var keep: Array = []
	keep.resize(n)
	for i in n:
		keep[i] = false
	keep[0] = true
	keep[n - 1] = true
	_simplify_rec(pts, 0, n - 1, tol, keep)
	var out: Array = []
	for i in n:
		if bool(keep[i]):
			out.append(pts[i])
	return out


static func _simplify_rec(pts: Array, i0: int, i1: int, tol: float, keep: Array) -> void:
	var a: Vector2 = pts[i0]
	var b: Vector2 = pts[i1]
	var best: float = -1.0
	var best_i: int = -1
	for i in range(i0 + 1, i1):
		var d: float = _seg_dist(pts[i], a, b)
		if d > best:
			best = d
			best_i = i
	if best > tol and best_i > 0:
		keep[best_i] = true
		_simplify_rec(pts, i0, best_i, tol, keep)
		_simplify_rec(pts, best_i, i1, tol, keep)


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Nearest point on a list of polylines to p: [point, distance, polyline index].
static func _nearest_on(polylines: Array, p: Vector2) -> Array:
	var best: Vector2 = Vector2.ZERO
	var best_d: float = INF
	var best_i: int = -1
	for pi in polylines.size():
		var line: Array = polylines[pi]
		for i in maxi(0, line.size() - 1):
			var a: Vector2 = line[i]
			var b: Vector2 = line[i + 1]
			var ab: Vector2 = b - a
			var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			var q: Vector2 = a + ab * t
			var d: float = p.distance_to(q)
			if d < best_d:
				best_d = d
				best = q
				best_i = pi
	return [best, best_d, best_i]


## Nearest point on a polyline to p, measured on the polyline itself.
static func _nearest_pt(line: Array, p: Vector2) -> Array:
	return _nearest_on([line], p)


## Point at a fraction of a polyline's arc length.
static func _along(line: Array, t: float) -> Vector2:
	if line.is_empty():
		return Vector2.ZERO
	var total: float = 0.0
	for i in maxi(0, line.size() - 1):
		total += (line[i + 1] as Vector2).distance_to(line[i])
	if total <= 0.0001:
		return line[0]
	var want: float = clampf(t, 0.0, 1.0) * total
	var run: float = 0.0
	for i in maxi(0, line.size() - 1):
		var a: Vector2 = line[i]
		var b: Vector2 = line[i + 1]
		var seg: float = a.distance_to(b)
		if run + seg >= want:
			return a.lerp(b, (want - run) / maxf(seg, 0.0001))
		run += seg
	return line[line.size() - 1]


## Left/right edge polylines of a ribbon, each carrying its own ground height plus the lift.
static func _road_edges(land_at: Callable, road: Array, width: float,
		lift: float = Buildings.ROAD_LIFT) -> Array:
	var left: Array = []
	var right: Array = []
	var pts: Array = []
	for p in road:
		if p is Vector2:
			pts.append(p)
	if pts.size() < 2:
		return [left, right]
	var hw: float = width * 0.5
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


## The street ribbon: one deck quad per span (wide enough to run under both kerbs) plus a
## kerb strip on each edge, KERB_H proud of the deck and KERB_W wide, with a dark inner face
## that is the shadow line along the carriageway. Returns the vertex count and the deck
## corners at both ends, which the quay apron needs to share an edge exactly.
static func _ribbon_into(st: SurfaceTool, road: Array, width: float, land_at: Callable,
		kerb_lines: Array, lift: float = Buildings.ROAD_LIFT,
		structs: Array = []) -> Dictionary:
	var edges: Array = _road_edges(land_at, road, width, lift)
	var left: Array = edges[0]
	var right: Array = edges[1]
	var n: int = mini(left.size(), right.size())
	var out: Dictionary = {"verts": 0, "start": [], "end": []}
	if n < 2:
		return out
	var verts: int = 0
	var kerb_l: Array = []
	var kerb_r: Array = []
	var first_pair: Array = []
	var last_pair: Array = []
	for i in n - 1:
		var a: Vector3 = left[i]
		var b: Vector3 = left[i + 1]
		var c: Vector3 = right[i + 1]
		var dd: Vector3 = right[i]
		if Vector2(b.x - a.x, b.z - a.z).length() < 0.01:
			continue
		var col: Color = Buildings.ROAD_COL_A if (i % 2 == 0) else Buildings.ROAD_COL_B
		var wv := Vector2(dd.x - a.x, dd.z - a.z)
		if wv.length() < 0.001:
			wv = Vector2(0.0, 1.0)
		wv = wv.normalized()
		# the deck runs under both kerbs, so the ribbon has no slot in it
		var lo0: Vector3 = a - Vector3(wv.x, 0.0, wv.y) * KERB_W
		var lo1: Vector3 = b - Vector3(wv.x, 0.0, wv.y) * KERB_W
		var ro0: Vector3 = dd + Vector3(wv.x, 0.0, wv.y) * KERB_W
		var ro1: Vector3 = c + Vector3(wv.x, 0.0, wv.y) * KERB_W
		if not structs.is_empty():
			lo0 = _clamp_ribbon_pt(lo0, structs, land_at, lift)
			lo1 = _clamp_ribbon_pt(lo1, structs, land_at, lift)
			ro0 = _clamp_ribbon_pt(ro0, structs, land_at, lift)
			ro1 = _clamp_ribbon_pt(ro1, structs, land_at, lift)
			a = _clamp_ribbon_pt(a, structs, land_at, lift)
			b = _clamp_ribbon_pt(b, structs, land_at, lift)
			dd = _clamp_ribbon_pt(dd, structs, land_at, lift)
			c = _clamp_ribbon_pt(c, structs, land_at, lift)
		verts += _q_want(st, lo0, lo1, ro1, ro0, Vector3.UP, col)
		verts += _kerb_into(st, a, b, -wv, kerb_l, lift)
		verts += _kerb_into(st, dd, c, wv, kerb_r, lift)
		if first_pair.is_empty():
			first_pair = [lo0, ro0]
		last_pair = [lo1, ro1]
	kerb_lines.append(kerb_l)
	kerb_lines.append(kerb_r)
	out["verts"] = verts
	out["start"] = first_pair
	out["end"] = last_pair
	return out


## Clamp a ribbon point that has ended up inside a footprint back to the wall. The corner
## of a street that grazes a gable is pulled out by at most a few centimetres; the street
## never enters the building, which is what the frame measurement is about.
static func _clamp_ribbon_pt(p: Vector3, structs: Array, land_at: Callable,
		lift: float) -> Vector3:
	var q := Vector2(p.x, p.z)
	for pass_i in 3:
		var worst: float = 0.0
		var wi: int = -1
		for i in structs.size():
			var d: float = _struct_depth(q, structs[i])
			if d > worst:
				worst = d
				wi = i
		if wi < 0:
			break
		q = _push_out(q, structs[wi], 0.04)
	return Vector3(q.x, float(land_at.call(q)) + lift, q.y)


## One kerb run: the top strip KERB_H above the deck, the outer face down to the ground and
## the inner face that reads as a shadow line on the carriageway side.
static func _kerb_into(st: SurfaceTool, p0: Vector3, p1: Vector3, out: Vector2,
		kerb_line: Array, lift: float = Buildings.ROAD_LIFT) -> int:
	var n: int = 0
	var off := Vector3(out.x * KERB_W, 0.0, out.y * KERB_W)
	n += _q_want(st, Vector3(p0.x, p0.y + KERB_H, p0.z), Vector3(p0.x + off.x, p0.y + KERB_H, p0.z + off.z),
		Vector3(p1.x + off.x, p1.y + KERB_H, p1.z + off.z), Vector3(p1.x, p1.y + KERB_H, p1.z),
		Vector3.UP, KERB_COL)
	var g0: float = p0.y - lift + 0.02
	var g1: float = p1.y - lift + 0.02
	n += _q_want(st, Vector3(p0.x + off.x, p0.y + KERB_H, p0.z + off.z),
		Vector3(p1.x + off.x, p1.y + KERB_H, p1.z + off.z),
		Vector3(p1.x + off.x, g1, p1.z + off.z), Vector3(p0.x + off.x, g0, p0.z + off.z),
		Vector3(out.x, 0.0, out.y), KERB_FACE)
	n += _q_want(st, Vector3(p0.x, p0.y, p0.z), Vector3(p1.x, p1.y, p1.z),
		Vector3(p1.x, p1.y + KERB_H, p1.z), Vector3(p0.x, p0.y + KERB_H, p0.z),
		Vector3(-out.x, 0.0, -out.y), KERB_SHADOW)
	kerb_line.append(Vector2(p0.x + off.x, p0.z + off.z))
	kerb_line.append(Vector2(p1.x + off.x, p1.z + off.z))
	return n


## A stone ramp from the quay deck edge to the street deck, so the road and the quay share
## an edge at the same height instead of snapping. The street end has already been pulled
## QUAY_APRON inland, so the ramp is a real 2.2 m of paving, not a zero-width seam.
static func _apron_into(st: SurfaceTool, edge_l: Vector3, edge_r: Vector3,
		quay_l: Vector3, quay_r: Vector3, col: Color) -> int:
	return _q_want(st, quay_l, quay_r, edge_r, edge_l, Vector3.UP, col)


## The market square: a paved flagstone floor that follows the terrain, so a street that
## reaches the square meets paving at the same height instead of a road that stops on grass.
## It is laid in 3 x 2 cells, each at its own ground height + the road lift.
static func _market_paving_into(st: SurfaceTool, plot: Dictionary, land_at: Callable,
		lift: float) -> int:
	var p: Vector2 = plot["pos"]
	var size: Vector2 = plot["size"]
	var rot: float = float(plot.get("rot", 0.0))
	var ax := Vector2(cos(rot), -sin(rot))
	var az := Vector2(sin(rot), cos(rot))
	var nx: int = 3
	var nz: int = 2
	var n: int = 0
	for i in nx:
		for j in nz:
			var u0: float = (float(i) / float(nx) - 0.5) * size.x
			var u1: float = (float(i + 1) / float(nx) - 0.5) * size.x
			var v0: float = (float(j) / float(nz) - 0.5) * size.y
			var v1: float = (float(j + 1) / float(nz) - 0.5) * size.y
			var c00: Vector2 = p + ax * u0 + az * v0
			var c10: Vector2 = p + ax * u1 + az * v0
			var c11: Vector2 = p + ax * u1 + az * v1
			var c01: Vector2 = p + ax * u0 + az * v1
			var y00: float = float(land_at.call(c00)) + lift
			var y10: float = float(land_at.call(c10)) + lift
			var y11: float = float(land_at.call(c11)) + lift
			var y01: float = float(land_at.call(c01)) + lift
			var col: Color = Buildings.ROAD_COL_A if ((i + j) % 2 == 0) else Buildings.ROAD_COL_B
			n += _q_want(st, Vector3(c00.x, y00, c00.y), Vector3(c10.x, y10, c10.y),
				Vector3(c11.x, y11, c11.y), Vector3(c01.x, y01, c01.y), Vector3.UP, col)
	return n


## Signed depth of p inside a structure's rotated footprint: > 0 means inside.
static func _struct_depth(p: Vector2, s: Dictionary) -> float:
	var d: Vector2 = p - (s["pos"] as Vector2)
	var rot: float = float(s["rot"])
	var lx: float = d.dot(Vector2(cos(rot), -sin(rot)))
	var lz: float = d.dot(Vector2(sin(rot), cos(rot)))
	var dx: float = float(s["hw"]) - absf(lx)
	var dz: float = float(s["hd"]) - absf(lz)
	return minf(dx, dz)


## Nearest point on a structure's footprint boundary (p is normally outside it).
static func _struct_point(p: Vector2, s: Dictionary) -> Vector2:
	var d: Vector2 = p - (s["pos"] as Vector2)
	var rot: float = float(s["rot"])
	var ax := Vector2(cos(rot), -sin(rot))
	var az := Vector2(sin(rot), cos(rot))
	var lx: float = clampf(d.dot(ax), -float(s["hw"]), float(s["hw"]))
	var lz: float = clampf(d.dot(az), -float(s["hd"]), float(s["hd"]))
	return (s["pos"] as Vector2) + ax * lx + az * lz


## Push a point out of a footprint to its boundary + margin, along the shallowest axis.
## A street that grazes a corner is pulled back to the wall instead of clipping it.
static func _push_out(q: Vector2, s: Dictionary, margin: float) -> Vector2:
	var d: Vector2 = q - (s["pos"] as Vector2)
	var rot: float = float(s["rot"])
	var ax := Vector2(cos(rot), -sin(rot))
	var az := Vector2(sin(rot), cos(rot))
	var lx: float = d.dot(ax)
	var lz: float = d.dot(az)
	var dx: float = float(s["hw"]) - absf(lx)
	var dz: float = float(s["hd"]) - absf(lz)
	if dx <= 0.0 or dz <= 0.0:
		return q
	if dx < dz:
		var px: float = signf(lx) * (float(s["hw"]) + margin)
		return (s["pos"] as Vector2) + ax * px + az * lz
	var pz: float = signf(lz) * (float(s["hd"]) + margin)
	return (s["pos"] as Vector2) + ax * lx + az * pz


## Nearest structure footprint to p within `max_d`; returns [point, index] or [].
static func _nearest_struct(structs: Array, p: Vector2, max_d: float) -> Array:
	var best: Array = []
	var best_d: float = max_d
	for i in structs.size():
		var q: Vector2 = _struct_point(p, structs[i])
		var d: float = p.distance_to(q)
		if d < best_d and d > 0.05:
			best_d = d
			best = [q, i]
	return best


## A straight street link may not cut through a building. Sampling every metre is enough:
## the links are short and the footprints are at least 3 m across.
static func _path_clear(a: Vector2, b: Vector2, structs: Array, tol: float,
		ignore: int = -1) -> bool:
	var steps: int = maxi(2, int(a.distance_to(b)))
	for i in steps + 1:
		var p: Vector2 = a.lerp(b, float(i) / float(steps))
		for si in structs.size():
			if si == ignore:
				continue
			if _struct_depth(p, structs[si]) > tol:
				return false
	return true


## A link is not just a centreline: the ribbon is 7.4 m wide, so the whole corridor has to
## be clear. Five offsets across the ribbon catch a cross street that would clip the last
## house's gable. Structs outside the link's expanded AABB are skipped, which is what keeps
## this out of the build budget.
static func _corridor_clear(a: Vector2, b: Vector2, structs: Array, half_w: float,
		ignore: int = -1) -> bool:
	var dir: Vector2 = b - a
	var n: float = dir.length()
	if n < 0.01:
		return true
	dir = dir / n
	var perp := Vector2(-dir.y, dir.x)
	var lo: Vector2 = a.min(b) - Vector2(half_w, half_w)
	var hi: Vector2 = a.max(b) + Vector2(half_w, half_w)
	var near: Array = []
	for si in structs.size():
		if si == ignore:
			continue
		var s: Dictionary = structs[si]
		var rot: float = float(s["rot"])
		var ax := Vector2(cos(rot), -sin(rot))
		var az := Vector2(sin(rot), cos(rot))
		var ex: float = absf(ax.x) * float(s["hw"]) + absf(az.x) * float(s["hd"])
		var ez: float = absf(ax.y) * float(s["hw"]) + absf(az.y) * float(s["hd"])
		var c: Vector2 = s["pos"]
		if c.x + ex < lo.x or c.x - ex > hi.x or c.y + ez < lo.y or c.y - ez > hi.y:
			continue
		near.append(si)
	if near.is_empty():
		return true
	var steps: int = maxi(2, int(n / 2.2))
	for i in steps + 1:
		var p: Vector2 = a + dir * (n * float(i) / float(steps))
		for off in [-half_w, 0.0, half_w]:
			var q: Vector2 = p + perp * off
			for si in near:
				if _struct_depth(q, structs[si]) > 0.05:
					return false
	return true


## The real footprints of everything that stands on the ground, in build order.## The real footprints of everything that stands on the ground, in build order. Buildings
## come from their specs (w/d include the roof overhang, so w/d is the true footprint); the
## civic plots are approximated from the geometry they actually build.
static func _structures(plan: Dictionary, specs: Array, b_plots: Array,
		placed: Array) -> Array:
	var out: Array = []
	for i in b_plots.size():
		var spec: Dictionary = specs[i]
		var plot: Dictionary = b_plots[i]
		out.append({
			"pos": plot["pos"], "rot": float(plot.get("rot", 0.0)),
			"hw": float(spec["w"]) * 0.5, "hd": float(spec["d"]) * 0.5,
			"kind": String(spec["kind"]), "plot": int(spec.get("plot_index", i)),
			"shift": true,
		})
	for i in placed.size():
		var pl: Dictionary = placed[i]
		var kind: String = String(pl["kind"])
		if kind == "house" or kind == "tavern" or kind == "warehouse":
			continue
		var size: Vector2 = pl["size"]
		var hw: float = size.x * 0.5
		var hd: float = size.y * 0.5
		var shift: bool = false
		match kind:
			"church":
				# 4.2 m deep leaves 0.26 m either side of the 12.5 m block pitch
				hw = minf(size.x, 10.0) * 0.5
				hd = minf(size.y, 4.2) * 0.5 + 0.15
				shift = true
			"market":
				# the square is 9 m deep and cannot fit between two streets; the street is
				# allowed to run over it, and the paving extends under the ribbon instead
				shift = false
			"lighthouse":
				hw = 3.1
				hd = 3.1
				shift = true
			"wall":
				hd = 0.85
			"guard":
				pass
			_:
				continue
		out.append({"pos": pl["pos"], "rot": float(pl.get("rot", 0.0)),
			"hw": hw, "hd": hd, "kind": kind, "plot": i, "shift": shift})
	return out


## Push every shiftable structure off the street it is standing in. A building's front
## (+local z) is turned to face the street it was moved away from, so the door ends up on
## the kerb instead of the flank. Six passes: a building between two streets can need one
## nudge per street, and each nudge can reveal the other.
static func _shift_off_roads(structs: Array, roads: Array, inland: Vector2) -> void:
	var segs: Array = []
	for ri in roads.size():
		var road: Array = roads[ri]
		var pts: Array = []
		for p in road:
			if p is Vector2:
				pts.append(p)
		# the plan's 2-point cross-links are not built (see _streets_into); a building must
		# not be pushed along them either
		if pts.size() == 2 and ri > 0:
			continue
		for i in maxi(0, pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			if a.distance_to(b) < 0.05:
				continue
			segs.append([a, b, (b - a).normalized()])
	if segs.is_empty():
		return
	for s in structs:
		if not bool(s["shift"]):
			continue
		var pos: Vector2 = s["pos"]
		var rot: float = float(s["rot"])
		for pass_i in 8:
			# pick the ONE segment this footprint penetrates most; moving for all of them in
			# one pass is how a building between two streets ping-pongs hundreds of metres.
			var pick: int = -1
			var pick_pen: float = 0.002
			var pick_need: float = 0.0
			var pick_n: Vector2 = Vector2.ZERO
			var pick_q: Vector2 = Vector2.ZERO
			for si in segs.size():
				var seg: Array = segs[si]
				var q: Vector2 = _seg_point(pos, seg[0], seg[1])
				var d: float = maxf(pos.distance_to(q), 0.001)
				var n: Vector2 = Vector2(-float(seg[2].y), float(seg[2].x))
				var ax0 := Vector2(cos(rot), -sin(rot))
				var az0 := Vector2(sin(rot), cos(rot))
				var h: float = absf(ax0.dot(n)) * float(s["hw"]) + absf(az0.dot(n)) * float(s["hd"])
				var need: float = STREET_W * 0.5 + KERB_W + SHIFT_MARGIN + h
				var pen: float = need - d
				if pen > pick_pen:
					pick_pen = pen
					pick = si
					pick_need = need
					pick_n = n
					pick_q = q
			if pick < 0:
				break
			var signed: float = (pos - pick_q).dot(pick_n)
			# push the building AWAY from the road on the side it already stands on. A
			# building can never be pushed across a road to "face" it: that is a 12 m jump
			# that lands it on the next street. A building standing on the centreline goes
			# to the inland side, so its front (+local z, where the door is) looks at the
			# street it was standing in.
			var side: float = 1.0 if signed >= 0.0 else -1.0
			if absf(signed) < 0.6:
				side = 1.0 if pick_n.dot(inland) >= 0.0 else -1.0
			# Turn the building to face the street. A warehouse is 11 m wide and the coast
			# road wiggles 18 degrees; left at its plot angle its width projected onto the
			# street normal is 1.8 m deeper, and no two-sided row fits. Facing the street
			# makes the footprint's depth (3.3..4.4 m) the only thing across the road.
			var az_target: Vector2 = pick_n * -side
			rot = atan2(az_target.x, az_target.y)
			s["rot"] = rot
			var ax := Vector2(cos(rot), -sin(rot))
			var az := Vector2(sin(rot), cos(rot))
			var h2: float = absf(ax.dot(pick_n)) * float(s["hw"]) + absf(az.dot(pick_n)) * float(s["hd"])
			var need2: float = STREET_W * 0.5 + KERB_W + SHIFT_MARGIN + h2
			var shift: float = need2 - absf(signed)
			pos += pick_n * side * (shift + 0.01)
			s["pos"] = pos
		s["pos"] = pos


## Push overlapping footprints apart. The per-building street shift turns each building to
## face its own local road segment, and two neighbours can then sweep into each other; a
## town with houses inside houses is worse than either defect alone. AABBs are used because
## they can only over-separate, never under-separate, and the shift is at most a metre.
static func _separate_structs(structs: Array) -> void:
	for iter in 4:
		var moved: bool = false
		for i in structs.size():
			var a: Dictionary = structs[i]
			if not bool(a["shift"]):
				continue
			for j in range(i + 1, structs.size()):
				var b: Dictionary = structs[j]
				var pa: Vector2 = a["pos"]
				var pb: Vector2 = b["pos"]
				var ea: Vector2 = _struct_extent(a)
				var eb: Vector2 = _struct_extent(b)
				var dx: float = pb.x - pa.x
				var dz: float = pb.y - pa.y
				var ox: float = (ea.x + eb.x) - absf(dx)
				var oz: float = (ea.y + eb.y) - absf(dz)
				if ox <= 0.02 or oz <= 0.02:
					continue
				moved = true
				var wa: float = 1.0 if bool(b["shift"]) else 0.0
				var wb: float = 1.0 - wa
				var push: Vector2 = Vector2.ZERO
				if ox < oz:
					push = Vector2(signf(dx) * ox, 0.0)
				else:
					push = Vector2(0.0, signf(dz) * oz)
				if wa > 0.0:
					a["pos"] = pa - push * (0.5 if wb > 0.0 else 1.0)
				if wb > 0.0:
					b["pos"] = pb + push * (0.5 if wa > 0.0 else 1.0)
		if not moved:
			break


static func _struct_extent(s: Dictionary) -> Vector2:
	var rot: float = float(s["rot"])
	var ax := Vector2(cos(rot), -sin(rot))
	var az := Vector2(sin(rot), cos(rot))
	return Vector2(absf(ax.x) * float(s["hw"]) + absf(az.x) * float(s["hd"]),
		absf(ax.y) * float(s["hw"]) + absf(az.y) * float(s["hd"]))


## Distance from a footprint to the nearest road centreline, minus the ribbon's half width:
## negative means a building is standing in the carriageway. Nine sample points per
## footprint (centre, corners, edge midpoints) is enough for the straight run test.
static func _min_struct_clearance(structs: Array, roads: Array) -> float:
	var segs: Array = []
	for road in roads:
		var pts: Array = []
		for p in road:
			if p is Vector2:
				pts.append(p)
		for i in maxi(0, pts.size() - 1):
			segs.append([pts[i], pts[i + 1]])
	if segs.is_empty():
		return 999.0
	var worst: float = 999.0
	for s in structs:
		var rot: float = float(s["rot"])
		var ax := Vector2(cos(rot), -sin(rot))
		var az := Vector2(sin(rot), cos(rot))
		var samples: Array = []
		for u in [-1.0, 0.0, 1.0]:
			for v in [-1.0, 0.0, 1.0]:
				samples.append((s["pos"] as Vector2) + ax * (u * float(s["hw"]))
					+ az * (v * float(s["hd"])))
		for p in samples:
			var best: float = INF
			for seg in segs:
				var q: Vector2 = _seg_point(p, seg[0], seg[1])
				best = minf(best, p.distance_to(q))
			worst = minf(worst, best - (STREET_W * 0.5 + KERB_W))
	return worst


static func _seg_point(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return a + ab * t


## Build every street of the town: simplify, stitch into one connected network, walk every
## free end into the nearest wall or onto the quay, lay the ribbon with its kerbs, and add
## the quay ramps and the market paving. Returns the polylines, the kerb edges, the
## terminator report and the measured clearances.
static func _streets_into(st: SurfaceTool, plan: Dictionary, land_at: Callable,
		structs: Array, placed: Array) -> Dictionary:
	var inland: Vector2 = plan.get("inland", Vector2(0.0, 1.0))
	var quay_line: Array = plan.get("quay_line", [])
	var quay_depth: float = float(plan.get("quay_depth", 9.0))
	var lift: float = Buildings.ROAD_LIFT
	var roads_in: Array = plan.get("roads", [])

	var along: Vector2 = Vector2(-inland.y, inland.x)
	var runs: Array = []
	var plan_roads: Array = plan.get("roads", [])
	for ri in plan_roads.size():
		var road: Array = plan_roads[ri]
		var pts: Array = []
		for p in road:
			if p is Vector2:
				pts.append(p)
		if pts.size() < 2:
			continue
		# the plan's short cross-links are dropped: they run past the last house of each row,
		# where there is no 7.4 m corridor. The stitcher rebuilds them at the extended row
		# ends, where there is.
		if pts.size() == 2 and ri > 0:
			continue
		var s: Array = _simplify(pts, SIMPLIFY_TOL)
		if s.size() < 2:
			continue
		# a lane stops at the last house it passes instead of running on into the field
		var t: Array = _trim_to_plots(s, plan.get("plots", []), 6.0)
		if t.size() >= 2:
			s = t
		s = _trim_tail(s, plan.get("plots", []), 12.0)
		if s.size() < 2:
			continue
		# a coast-parallel row gets a short stub past its last house, so the cross street
		# at the end of the block has a clear corridor. The buildings are shifted off the
		# row, so the stub runs where the row already runs; the check only rejects a house
		# standing straight beyond the end.
		var d0: Vector2 = (s[0] - s[1]).normalized()
		if absf(d0.dot(along)) > 0.75 and s.size() >= 3:
			var e0: Vector2 = s[0] + d0 * ROW_END_EXT
			if _path_clear(s[0], e0, structs, 0.10):
				s.insert(0, e0)
			var d1: Vector2 = (s[s.size() - 1] - s[s.size() - 2]).normalized()
			var e1: Vector2 = s[s.size() - 1] + d1 * ROW_END_EXT
			if _path_clear(s[s.size() - 1], e1, structs, 0.10):
				s.append(e1)
		runs.append(s)

	# terminators: the quay deck edge, the market square and the walled compound's gate
	var quay_edge: Array = []
	for p in quay_line:
		if p is Vector2:
			quay_edge.append(p + inland * quay_depth)
	var market_plot: Dictionary = {}
	var walls: Array = []
	for plot in plan.get("plots", []):
		var k: String = String(plot.get("kind", ""))
		if k == "market":
			market_plot = plot
		elif k == "wall":
			walls.append(plot)
	# the market paving follows the SHIFTED square (a street has to meet the paving that is
	# actually built, not the plot the city planned)
	for pl in placed:
		if String(pl["kind"]) == "market":
			market_plot = pl
			break
	var gate := Vector2(INF, INF)
	if walls.size() >= 2:
		var best: float = INF
		for i in walls.size():
			for j in range(i + 1, walls.size()):
				var di: float = (walls[i]["pos"] as Vector2).distance_to(walls[j]["pos"])
				if di < best:
					best = di
					gate = ((walls[i]["pos"] as Vector2) + (walls[j]["pos"] as Vector2)) * 0.5
	var market_pt: Vector2 = market_plot.get("pos", Vector2(INF, INF))

	# stitch: the street runs are joined into ONE network first (a minimum spanning tree
	# over the run endpoints, so no run can be an island), then every endpoint that is
	# still free is tied to whatever it stands next to — the quay, the market, the gate or
	# a building's doorstep. Every candidate link has to be clear of every building.
	var plot_lines: Array = []
	for plot in plan.get("plots", []):
		plot_lines.append(_rect_outline(plot))
	var links: Array = []
	var dangling: Array = []

	var cand: Array = []
	for ri in runs.size():
		var crun: Array = runs[ri]
		for end_i in [0, crun.size() - 1]:
			var ce: Vector2 = crun[end_i]
			for rj in runs.size():
				if rj == ri:
					continue
				# the three nearest vertices of each other run: enough alternatives when the
				# closest one is blocked by a building, without checking every vertex of every
				# run (which is what blew the build budget up on an 84-plot town).
				var near3: Array = []
				for v in runs[rj]:
					var cd: float = ce.distance_to(v)
					if cd > LINK_MAX:
						continue
					near3.append([cd, v])
				near3.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
				for k in mini(3, near3.size()):
					cand.append({"d": float(near3[k][0]), "ri": ri, "rj": rj, "e": ce,
						"v": near3[k][1]})
	cand.sort_custom(func(a, b): return float(a["d"]) < float(b["d"]))
	var uf: Array = []
	for i in runs.size():
		uf.append(i)
	for c in cand:
		var ra: int = _uf_root(uf, int(c["ri"]))
		var rb: int = _uf_root(uf, int(c["rj"]))
		if ra == rb:
			continue
		if not _corridor_clear(c["e"], c["v"], structs, STREET_W * 0.5 + KERB_W):
			continue
		uf[rb] = ra
		if float(c["d"]) > 0.02:
			var lk: Array = [c["e"], c["v"]]
			links.append({"run": lk, "kind": "street", "len": float(c["d"])})
			runs.append(lk)

	for ri in runs.size():
		var run: Array = runs[ri]
		for end_i in [0, run.size() - 1]:
			var e: Vector2 = run[end_i]
			# already part of the network: within touching distance of another run's vertex
			var joined: bool = false
			for rj in runs.size():
				if rj == ri:
					continue
				for v in runs[rj]:
					if e.distance_to(v) <= LINK_TOL:
						joined = true
						break
				if joined:
					break
			if joined:
				continue
			var best_kind: String = "street"
			var best_p: Vector2 = Vector2.ZERO
			var best_d: float = INF
			if quay_edge.size() >= 2:
				var hq: Array = _nearest_on([quay_edge], e)
				if float(hq[1]) < best_d:
					best_d = float(hq[1])
					best_p = hq[0]
					best_kind = "quay"
			if market_pt.x != INF:
				var hm: Array = _nearest_pt(_rect_outline(market_plot), e)
				if float(hm[1]) < best_d:
					best_d = float(hm[1])
					best_p = hm[0]
					best_kind = "market"
			if gate.x != INF:
				var dg: float = e.distance_to(gate)
				if dg < best_d:
					best_d = dg
					best_p = gate
					best_kind = "gate"
			# a street that runs out of town ends at a doorstep, not in a field
			if not plot_lines.is_empty():
				var hd: Array = _nearest_on(plot_lines, e)
				if float(hd[1]) < best_d and float(hd[1]) <= LINK_DOOR_MAX:
					best_d = float(hd[1])
					best_p = hd[0]
					best_kind = "door"
			if best_d > LINK_MAX or best_d == INF:
				dangling.append({"p": e, "run": ri, "d": best_d})
				continue
			if not _on_land(land_at, e, best_p):
				dangling.append({"p": e, "run": ri, "d": best_d, "wet": true})
				continue
			if not _corridor_clear(e, best_p, structs, STREET_W * 0.5 + KERB_W):
				dangling.append({"p": e, "run": ri, "d": best_d, "blocked": true})
				continue
			var link: Array = [e, best_p]
			links.append({"run": link, "kind": best_kind, "len": best_d})
			runs.append(link)

	# the network has to touch the quay and (in a walled town) the gate: if the stitching
	# above did not put a link there, push one out from the nearest street vertex
	var has_quay: bool = false
	var has_gate: bool = false
	for l in links:
		if String(l["kind"]) == "quay":
			has_quay = true
		elif String(l["kind"]) == "gate":
			has_gate = true
	if not has_quay and quay_edge.size() >= 2:
		var bq: Array = _closest_to(quay_edge, runs, 34.0)
		if bq.size() == 2 and _path_clear(bq[0], bq[1], structs, 0.12):
			runs.append([bq[0], bq[1]])
			links.append({"run": [bq[0], bq[1]], "kind": "quay", "len": (bq[0] as Vector2).distance_to(bq[1])})
	if not has_gate and gate.x != INF:
		# a single point is not a polyline, so the gate is passed as a two-point run
		var bg: Array = _closest_to([gate, gate], runs, 44.0)
		if bg.size() == 2 and _path_clear(bg[0], bg[1], structs, 0.12):
			runs.append([bg[0], bg[1]])
			links.append({"run": [bg[0], bg[1]], "kind": "gate", "len": (bg[0] as Vector2).distance_to(bg[1])})

	# --- every free end walks into a wall. A street is 6.4 m wide and a house is 4.5, so a
	# full-width ribbon driven into a front wall would eat the neighbours' corners: the free
	# end gets a NARROW spur (2.6 m, a door-width lane) that runs to the nearest wall, while
	# the main carriageway ends at the cross street. The spur shares its start vertex with
	# the run, so the network stays one piece, and its far end is the door.
	var spurs: Array = []
	var quay_ends: Array = []
	for ri in runs.size():
		var run: Array = runs[ri]
		if run.size() < 2:
			continue
		for end_i in [0, run.size() - 1]:
			var e: Vector2 = run[end_i]
			var shared: bool = false
			for rj in runs.size():
				if rj == ri:
					continue
				for v in runs[rj]:
					if e.distance_to(v) <= LINK_TOL:
						shared = true
						break
				if shared:
					break
			if shared:
				continue
			# already at a wall: nothing to walk
			var at_wall: bool = false
			for s in structs:
				if _struct_depth(e, s) > -0.15:
					at_wall = true
					break
			if at_wall:
				continue
			# the quay is checked FIRST: a quay-side street end is 2-4 m from both the deck
			# edge and the waterfront warehouses, and it must land on the stone, not walk
			# inland into a door.
			if quay_edge.size() >= 2:
				var hq2: Array = _nearest_on([quay_edge], e)
				if float(hq2[1]) <= 4.0:
					var q2: Vector2 = hq2[0] + inland * QUAY_APRON
					if _path_clear(e, q2, structs, 0.12):
						quay_ends.append({"run": ri, "end": end_i, "q": hq2[0]})
						run[end_i] = q2
						continue
			var hit: Array = _nearest_struct(structs, e, SPUR_MAX)
			if hit.size() == 2:
				var q: Vector2 = hit[0]
				var dir: Vector2 = (q - e).normalized()
				var tgt: Vector2 = q + dir * 0.03
				if e.distance_to(q) <= 0.9 or _path_clear(e, q, structs, 0.05, int(hit[1])):
					spurs.append({"run": [e, tgt], "width": SPUR_W})
					continue

	# lay the ribbon
	var kerb_lines: Array = []
	var verts: int = 0
	var spans: int = 0
	var aprons: int = 0
	var quay_by_run: Dictionary = {}
	for qe in quay_ends:
		quay_by_run["%d_%d" % [int(qe["run"]), int(qe["end"])]] = qe
	for ri in runs.size():
		var run: Array = runs[ri]
		if run.size() < 2:
			continue
		var run_lift: float = lift + RUN_LIFT_STEP * float((ri * 3) % 8)
		var rinfo: Dictionary = _ribbon_into(st, run, STREET_W, land_at, kerb_lines, run_lift,
			structs)
		verts += int(rinfo["verts"])
		spans += run.size() - 1
		for end_i in [0, 1]:
			var key: String = "%d_%d" % [ri, end_i]
			if not quay_by_run.has(key):
				continue
			var pair: Array = rinfo["start"] if end_i == 0 else rinfo["end"]
			if pair.size() < 2:
				continue
			var qpt: Vector2 = quay_by_run[key]["q"]
			var q_l: Vector3 = Vector3((pair[0] as Vector3).x - inland.x * QUAY_APRON,
				QUAY_DECK_Y, (pair[0] as Vector3).z - inland.y * QUAY_APRON)
			var q_r: Vector3 = Vector3((pair[1] as Vector3).x - inland.x * QUAY_APRON,
				QUAY_DECK_Y, (pair[1] as Vector3).z - inland.y * QUAY_APRON)
			verts += _apron_into(st, pair[0], pair[1], q_l, q_r,
				Color(0.41, 0.40, 0.37))
			aprons += 1
	var all_kerb: Array = []
	for kl in kerb_lines:
		all_kerb.append(kl)

	# the narrow door lanes: full kerbs, a third of the width, one lift step above the run
	for sp in spurs:
		var srun: Array = sp["run"]
		var sinfo: Dictionary = _ribbon_into(st, srun, float(sp["width"]), land_at,
			kerb_lines, lift + RUN_LIFT_STEP * 3.0, structs)
		verts += int(sinfo["verts"])
		spans += 1

	# --- the market square is paved, so a street that reaches it meets stone at its own
	# height instead of stopping on grass
	var pave_verts: int = 0
	if not market_plot.is_empty():
		pave_verts += _market_paving_into(st, market_plot, land_at, lift - 0.02)
		verts += pave_verts

	# the spine: the longest of the first few runs (city_gen puts the spine first)
	var spine: Array = []
	for i in mini(3, runs.size()):
		var r: Array = runs[i]
		if r.size() > spine.size():
			spine = r
	return {
		"runs": runs,
		"spurs": spurs,
		"links": links,
		"dangling": dangling,
		"kerb_edges": all_kerb,
		"quay_edge": quay_edge,
		"gate": gate,
		"market": market_pt,
		"market_plot": market_plot,
		"spine": spine,
		"verts": verts,
		"pave_verts": pave_verts,
		"aprons": aprons,
		"spans": spans,
		"lift": lift,
		"width": STREET_W,
		"kerb_h": KERB_H,
		"kerb_w": KERB_W,
		"clearance": _min_struct_clearance(structs, roads_in),
	}


## Union-find root over a plain Array (index -> parent index).
static func _uf_root(uf: Array, x: int) -> int:
	var r: int = x
	while int(uf[r]) != r:
		r = int(uf[r])
	while int(uf[x]) != r:
		var nxt: int = int(uf[x])
		uf[x] = r
		x = nxt
	return r


## Nearest street vertex to a target polyline, with the matching point on the target.
## Returns [street_vertex, target_point] or [] when nothing is within `max_d`.
static func _closest_to(target: Array, runs: Array, max_d: float) -> Array:
	var best_p: Vector2 = Vector2.ZERO
	var best_q: Vector2 = Vector2.ZERO
	var best_d: float = INF
	for run in runs:
		for v in run:
			var h: Array = _nearest_on([target], v)
			if float(h[1]) < best_d:
				best_d = float(h[1])
				best_p = v
				best_q = h[0]
	if best_d > max_d:
		return []
	return [best_p, best_q]


static func _on_land(land_at: Callable, a: Vector2, b: Vector2) -> bool:
	var steps: int = maxi(2, int(a.distance_to(b) / 2.0))
	for i in steps + 1:
		var p: Vector2 = a.lerp(b, float(i) / float(steps))
		if float(land_at.call(p)) <= 0.15:
			return false
	return true


## Cut the ends off a street run until it starts and ends near a plot, so a lane stops at a
## doorstep instead of in a field. `run` is left untouched.
static func _trim_to_plots(run: Array, plots: Array, margin: float) -> Array:
	if run.size() < 2 or plots.is_empty():
		return run
	var first: int = -1
	var last: int = -1
	for i in run.size():
		var p: Vector2 = run[i]
		var hit: bool = false
		for pl in plots:
			var reach: float = margin + float((pl["size"] as Vector2).x) * 0.5
			if p.distance_to(pl["pos"]) <= reach:
				hit = true
				break
		if hit:
			if first < 0:
				first = i
			last = i
	if first < 0 or last - first < 1:
		return run
	return run.slice(first, last + 1)


## Shortest distance from p to any plot's footprint centre (a circle test, like city_gen).
static func _nearest_plot(p: Vector2, plots: Array) -> float:
	var best: float = INF
	for pl in plots:
		best = minf(best, p.distance_to(pl["pos"]))
	return best


## Shorten the far end of a run while it is still further from every plot than `max_d`: a
## street that wanders out of the town is cut back to the last house it passed.
static func _trim_tail(run: Array, plots: Array, max_d: float) -> Array:
	if plots.is_empty():
		return run
	var out: Array = run.duplicate()
	while out.size() > 2 and _nearest_plot(out[out.size() - 1], plots) > max_d:
		out.pop_back()
	return out


static func _rect_outline(plot: Dictionary) -> Array:
	var p: Vector2 = plot["pos"]
	var size: Vector2 = plot["size"]
	var rot: float = float(plot.get("rot", 0.0))
	var ax := Vector2(cos(rot), -sin(rot)) * (size.x * 0.5)
	var az := Vector2(sin(rot), cos(rot)) * (size.y * 0.5)
	return [p + ax + az, p + ax - az, p - ax - az, p - ax + az, p + ax + az]


# --------------------------------------------------------------- doorsteps

## For every building: where its doorstep lands on the kerb. Computed before anything is
## emitted, because the building's own depth decides where the front wall stands.
static func door_chains(b_plots: Array, specs: Array, streets: Dictionary,
		land_at: Callable) -> Array:
	var kerb: Array = streets["kerb_edges"]
	var out: Array = []
	for i in b_plots.size():
		if kerb.is_empty():
			break
		var plot: Dictionary = b_plots[i]
		var spec: Dictionary = specs[i]
		var p: Vector2 = plot["pos"]
		var rot: float = float(plot.get("rot", 0.0))
		var fwd := Vector2(sin(rot), cos(rot))
		var hdd: float = (float(spec["d"]) - float(spec["overhang"]) * 2.0) * 0.5
		var front: Vector2 = p + fwd * hdd
		var hit: Array = _nearest_on(kerb, front)
		var k: Vector2 = hit[0]
		var vec: Vector2 = k - front
		var dist: float = vec.length()
		# the step runs straight at the kerb point, so its far edge lands on the kerb line
		# instead of at the same distance along the wall normal
		var dir: Vector2 = fwd
		if dist > 0.001:
			dir = vec / dist
		var direct: bool = dist <= DOOR_DIRECT_MAX
		var step_len: float = dist if direct else 1.5
		var step_end: Vector2 = front + dir * step_len
		var ty: float = maxf(float(land_at.call(k)), float(land_at.call(front))) + STEP_H
		out.append({
			"i": i, "front": front, "k": k, "dist": dist, "direct": direct,
			"step_len": step_len, "step_end": step_end, "y": ty, "fwd": fwd, "dir": dir,
			"path": not direct,
		})
	return out


## Emit every doorstep: a slab from the wall out to the kerb (or to the path end) and, when
## the building stands back, a flagged path from the step onto the kerb line.
static func _steps_into(st: SurfaceTool, chains: Array, land_at: Callable) -> Dictionary:
	var n: int = 0
	var direct: int = 0
	var paths: int = 0
	for ch in chains:
		var fwd: Vector2 = ch.get("dir", ch["fwd"])
		var side := Vector2(-fwd.y, fwd.x)
		var front: Vector2 = ch["front"]
		var end: Vector2 = ch["step_end"]
		var y: float = float(ch["y"])
		var w: float = STEP_W * 0.5
		# the pad starts a little inside the wall, so even a building standing on the kerb
		# gets a doorstep with real depth
		var near: Vector2 = front - fwd * 0.25
		n += _q_want(st, Vector3(near.x - side.x * w, y, near.y - side.y * w),
			Vector3(end.x - side.x * w, y, end.y - side.y * w),
			Vector3(end.x + side.x * w, y, end.y + side.y * w),
			Vector3(near.x + side.x * w, y, near.y + side.y * w), Vector3.UP, STEP_COL)
		n += _q_want(st, Vector3(end.x - side.x * w, y, end.y - side.y * w),
			Vector3(end.x - side.x * w, y - STEP_H, end.y - side.y * w),
			Vector3(end.x + side.x * w, y - STEP_H, end.y + side.y * w),
			Vector3(end.x + side.x * w, y, end.y + side.y * w),
			Vector3(fwd.x, 0.0, fwd.y), STEP_COL.darkened(0.28))
		# a doorstep on a slope must reach the ground, so the riser drops past its own
		# height when the street falls away under it
		var gy: float = float(land_at.call(end)) + 0.02
		if gy < y - STEP_H:
			n += _q_want(st, Vector3(end.x - side.x * w, y - STEP_H, end.y - side.y * w),
				Vector3(end.x - side.x * w, gy, end.y - side.y * w),
				Vector3(end.x + side.x * w, gy, end.y + side.y * w),
				Vector3(end.x + side.x * w, y - STEP_H, end.y + side.y * w),
				Vector3(fwd.x, 0.0, fwd.y), STEP_COL.darkened(0.40))
		if bool(ch["direct"]):
			direct += 1
			continue
		# a flagged path from the step out onto the kerb
		var k: Vector2 = ch["k"]
		var pf: Vector2 = end
		var dir: Vector2 = (k - pf)
		if dir.length() < 0.05:
			continue
		dir = dir.normalized()
		var ps := Vector2(-dir.y, dir.x)
		var py: float = maxf(y - 0.12, float(land_at.call(pf)) + 0.10)
		var ky: float = maxf(y - 0.12, float(land_at.call(k)) + 0.10)
		var pw: float = 0.85
		n += _q_want(st, Vector3(pf.x - ps.x * pw, py, pf.y - ps.y * pw),
			Vector3(k.x - ps.x * pw, ky, k.y - ps.y * pw),
			Vector3(k.x + ps.x * pw, ky, k.y + ps.y * pw),
			Vector3(pf.x + ps.x * pw, py, pf.y + ps.y * pw), Vector3.UP, PATH_COL)
		paths += 1
	return {"verts": n, "direct": direct, "paths": paths}


# ---------------------------------------------------------------------- props

static func _lamp_into(st: SurfaceTool, xf: Transform3D) -> int:
	var n: int = 0
	n += _post(st, xf, Vector3.ZERO, 0.26, 0.20, 0.35, 4, Buildings.C_STONE_MID,
		Buildings.C_STONE_LIGHT)
	n += _post(st, xf, Vector3(0.0, 0.35, 0.0), 0.09, 0.07, 3.15, 4, Buildings.C_IRON)
	n += _face_z(st, xf, 0.26, -0.26, 0.26, 3.5, 4.05, 1.0, LAMP_COL)
	n += _face_z(st, xf, -0.26, -0.26, 0.26, 3.5, 4.05, -1.0, LAMP_COL)
	n += _face_x(st, xf, 0.26, -0.26, 0.26, 3.5, 4.05, 1.0, LAMP_COL)
	n += _face_x(st, xf, -0.26, -0.26, 0.26, 3.5, 4.05, -1.0, LAMP_COL)
	n += _face_y(st, xf, 4.05, -0.32, 0.32, -0.32, 0.32, 1.0, Buildings.C_IRON)
	return n


static func _bollard_into(st: SurfaceTool, xf: Transform3D, h: float) -> int:
	return _post(st, xf, Vector3.ZERO, 0.30, 0.24, h, 4, BOLLARD_COL, BOLLARD_COL.lightened(0.22))


static func _barrel_into(st: SurfaceTool, xf: Transform3D, r: float, h: float) -> int:
	return _post(st, xf, Vector3.ZERO, r, r * 0.92, h, 5, CARGO_B, CARGO_A)


static func _crate_into(st: SurfaceTool, xf: Transform3D, s: float) -> int:
	return _slab(st, xf, Vector3(0.0, s * 0.5, 0.0), s, s, s,
		CARGO_B.lerp(CARGO_A, 0.4), CARGO_A)


## Every prop in the town, measured exactly (the buildings spend what this leaves).
static func _props_into(st: SurfaceTool, plan: Dictionary, streets: Dictionary,
		chains: Array, land_at: Callable, rng: RandomNumberGenerator) -> Dictionary:
	var n: int = 0
	var lamps: Array = []
	var bollards: Array = []
	var stacks: Array = []
	var props: Array = []
	var awnings: Array = []

	# --- doorsteps first: they are geometry every building owns
	var step_stats: Dictionary = _steps_into(st, chains, land_at)
	n += int(step_stats["verts"])

	# --- 3 lamp posts along the main street, alternating sides of the kerb
	var spine: Array = streets.get("spine", [])
	if spine.size() >= 2:
		for i in LAMP_COUNT:
			var t: float = (float(i) + 0.75) / float(LAMP_COUNT + 0.5)
			var p: Vector2 = _along(spine, t)
			var dir: Vector2 = _along(spine, minf(t + 0.05, 1.0)) - _along(spine, maxf(t - 0.05, 0.0))
			if dir.length() < 0.001:
				dir = Vector2.RIGHT
			dir = dir.normalized()
			var side := Vector2(-dir.y, dir.x) * (1.0 if i % 2 == 0 else -1.0)
			var q: Vector2 = p + side * (STREET_W * 0.5 + 0.45)
			var gy: float = float(land_at.call(q))
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), Vector3(q.x, gy, q.y))
			n += _lamp_into(st, xf)
			lamps.append({"pos": q, "t": t})

	# --- bollards along the quay, seated on the deck behind the coping
	var quay_line: Array = plan.get("quay_line", [])
	var inland: Vector2 = plan.get("inland", Vector2(0.0, 1.0))
	var n_boll: int = BOLLARD_MAX
	if quay_line.size() >= 2:
		for i in n_boll:
			var t: float = (float(i) + 0.6) / float(n_boll + 0.2)
			var q: Vector2 = _along(quay_line, t) + inland * 0.95
			var gy: float = QUAY_DECK_Y + Buildings.QUAY_CAP_H - 0.02
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), Vector3(q.x, gy, q.y))
			n += _bollard_into(st, xf, rng.randf_range(0.85, 1.15))
			bollards.append({"pos": q, "t": t})

	# --- cargo stacks that follow the quay line
	var n_stacks: int = QUAY_STACK_MAX
	if quay_line.size() >= 2:
		for i in n_stacks:
			var t: float = (float(i) + 0.5) / float(n_stacks)
			var base: Vector2 = _along(quay_line, t) + inland * rng.randf_range(1.9, 3.0)
			var side := Vector2(-inland.y, inland.x)
			var slots: int = rng.randi_range(2, 3)
			for s in slots:
				var off: Vector2 = side * (float(s) - float(slots - 1) * 0.5) * 1.05
				var q: Vector2 = base + off
				var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)),
					Vector3(q.x, QUAY_DECK_Y, q.y))
				if rng.randf() < 0.62:
					n += _crate_into(st, xf, rng.randf_range(0.85, 1.15))
				else:
					n += _barrel_into(st, xf, rng.randf_range(0.34, 0.42), rng.randf_range(0.9, 1.15))
			stacks.append({"pos": base, "t": t, "slots": slots})

	# --- barrels and crates along the streets
	var n_props: int = PROP_MAX
	for i in n_props:
		var run: Array = []
		if streets["runs"].size() > 0:
			run = streets["runs"][i % streets["runs"].size()]
		if run.size() < 2:
			continue
		var t: float = 0.18 + 0.64 * (float(i) / float(maxi(n_props - 1, 1)))
		var p: Vector2 = _along(run, t)
		var dir: Vector2 = _along(run, minf(t + 0.05, 1.0)) - _along(run, maxf(t - 0.05, 0.0))
		if dir.length() < 0.001:
			dir = Vector2.RIGHT
		dir = dir.normalized()
		var side := Vector2(-dir.y, dir.x) * (1.0 if i % 2 == 0 else -1.0)
		var q: Vector2 = p + side * (STREET_W * 0.5 + 0.55)
		var gy: float = float(land_at.call(q))
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), Vector3(q.x, gy, q.y))
		if rng.randf() < 0.55:
			n += _crate_into(st, xf, rng.randf_range(0.7, 1.0))
		else:
			n += _barrel_into(st, xf, rng.randf_range(0.3, 0.4), rng.randf_range(0.8, 1.05))
		props.append({"pos": q, "t": t})

	# --- market awnings: 2..4 striped canopies with a counter, in a row on the square
	var market_plot: Dictionary = streets.get("market_plot", {})
	if not market_plot.is_empty():
		var cnt: int = AWNING_MAX
		var mp: Vector2 = market_plot["pos"]
		var mrot: float = float(market_plot.get("rot", 0.0))
		var msize: Vector2 = market_plot["size"]
		var ax := Vector2(cos(mrot), -sin(mrot))
		var az := Vector2(sin(mrot), cos(mrot))
		for i in cnt:
			var t: float = (float(i) + 0.5) / float(cnt) - 0.5
			var q: Vector2 = mp + ax * (t * msize.x * 0.82) + az * (msize.y * 0.5 - 1.5)
			var gy: float = float(land_at.call(q))
			var xf := Transform3D(Basis(Vector3.UP, mrot), Vector3(q.x, gy, q.y))
			n += _awning_into(st, xf, rng)
			awnings.append({"pos": q, "rot": mrot})
	return {
		"verts": n, "lamps": lamps, "bollards": bollards, "stacks": stacks,
		"props": props, "awnings": awnings, "direct": int(step_stats["direct"]),
		"paths": int(step_stats["paths"]), "well": not market_plot.is_empty(),
	}


## One striped market awning: four posts, a counter and a canopy of alternating canvas
## stripes (two colours only, so the striping reads from 240 m).
static func _awning_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator) -> int:
	var n: int = 0
	var w: float = rng.randf_range(3.0, 3.6)
	var d: float = rng.randf_range(1.9, 2.3)
	var ph: float = rng.randf_range(2.1, 2.4)
	var wood: Color = Buildings.C_WOOD
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			n += _slab(st, xf, Vector3(sx * w * 0.5, ph * 0.5, sz * d * 0.5), 0.12, ph, 0.12,
				wood, wood.lightened(0.1))
	# counter
	n += _face_y(st, xf, 0.86, -w * 0.48, w * 0.48, d * 0.16, d * 0.42, 1.0,
		Buildings.C_WOOD_LIGHT)
	n += _face_z(st, xf, d * 0.42, -w * 0.48, w * 0.48, 0.0, 0.86, 1.0, wood)
	# striped canopy: 6 alternating stripes down the slope
	var stripes: int = 6
	var rise: float = 0.55
	for s in stripes:
		var t0: float = -w * 0.56 + (w * 1.12) * (float(s) / float(stripes))
		var t1: float = -w * 0.56 + (w * 1.12) * (float(s + 1) / float(stripes))
		var col: Color = AWNING_COL_A if (s % 2 == 0) else AWNING_COL_B
		n += _q_want(st, xf * Vector3(t0, ph + rise, -d * 0.62), xf * Vector3(t1, ph + rise, -d * 0.62),
			xf * Vector3(t1, ph, d * 0.62), xf * Vector3(t0, ph, d * 0.62), Vector3.UP, col)
	return n


# -------------------------------------------------------------------- harbour

## The breakwater as a line of rocks: `count` stones spread by arc length along the mole,
## each a squat irregular block that breaks the water.
static func _rocks_into(st: SurfaceTool, rng: RandomNumberGenerator, stations: Array,
		count: int) -> int:
	var pts: Array = []
	for p in stations:
		if p is Vector2:
			pts.append(p)
	if pts.size() < 2 or count < 1:
		return 0
	var n: int = 0
	for i in count:
		var t: float = (float(i) + 0.5) / float(count)
		var p: Vector2 = _along(pts, t)
		var dir: Vector2 = _along(pts, minf(t + 0.05, 1.0)) - _along(pts, maxf(t - 0.05, 0.0))
		if dir.length() < 0.001:
			dir = Vector2.RIGHT
		dir = dir.normalized()
		var r: float = rng.randf_range(2.0, 3.2)
		var h: float = rng.randf_range(1.4, 2.6)
		var xf := Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y) + rng.randf_range(-0.4, 0.4)),
			Vector3(p.x, 0.0, p.y))
		n += _rock_into(st, xf, rng, r, h)
	return n


## One rock: a four-sided prism with a canted top, so it reads as a boulder and not a post.
static func _rock_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		r: float, h: float) -> int:
	var n: int = 0
	var seg: int = 4
	var r_top: float = r * rng.randf_range(0.55, 0.8)
	var lean := Vector3(rng.randf_range(-0.25, 0.25) * r, 0.0, rng.randf_range(-0.25, 0.25) * r)
	var base := Vector3(0.0, -1.2, 0.0)
	for i in seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var p0: Vector3 = base + Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var p1: Vector3 = base + Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		var q0: Vector3 = Vector3(cos(a0) * r_top, h, sin(a0) * r_top) + lean
		var q1: Vector3 = Vector3(cos(a1) * r_top, h, sin(a1) * r_top) + lean
		var col: Color = ROCK_COL.lerp(ROCK_DARK, rng.randf() * 0.7)
		n += _q_want(st, xf * p0, xf * p1, xf * q1, xf * q0,
			Vector3(p0.x + p1.x, 0.0, p0.z + p1.z), col)
		n += _tri(st, xf * (Vector3(0.0, h, 0.0) + lean), xf * q0, xf * q1,
			ROCK_COL.lightened(0.12))
	return n


# ------------------------------------------------------------------- deterministic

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
		_smoke_mat.set_shader_parameter("alpha_start", SMOKE_ALPHA)
		_smoke_mat.set_shader_parameter("wind_dir", SMOKE_WIND)
	return _smoke_mat
