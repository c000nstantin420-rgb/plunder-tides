extends MeshInstance3D
## Foam wake renderer: the V, the churned lane, the patch pattern and every number live
## in scripts/render/wake_model.gd (pure, no nodes); this node only feeds the model the
## stern position each frame and lays the resulting mesh on the swell.
##
## The game calls push(stern_pos, speed_m_s) and tick(delta) from main.gd's physics step;
## heading and beam are read from the ship when the caller does not pass them.
##
## The foam samples Ocean.height() — the same surface the hull rides — so it stays on the
## ship's centreline and follows the swell. The water sheet is a 3.28 m grid whose vertex
## shader evaluates the swell and shears it with the crest pinch, so the surface it DRAWS
## can sit up to ~0.5 m above the analytic swell at the same xz; the shader therefore
## pushes the foam a fixed distance toward the camera (wake.gdshader, DEPTH_BIAS_M) so it
## always wins that depth test, while anything solid in front of it (the hull, a
## headland) still hides it.

const WakeModel = preload("res://scripts/render/wake_model.gd")
const Ocean = preload("res://scripts/render/ocean.gd")

## Foam floats this far above the sampled surface (metres) so it never z-fights.
const LIFT_M: float = 0.06
const SEA_WIND_DEFAULT: float = 10.0
const BEAM_DEFAULT_M: float = WakeModel.BEAM_DEFAULT_M
## The mesh is rebuilt at this cadence (seconds), not every physics tick: ageing the foam
## is cheap, but re-sampling the sea and rebuilding the arrays is not (~5 ms on the Pi),
## and 8 Hz is well above the eye for foam on the water.
const REBUILD_S: float = 0.12

var model = WakeModel.new(20261231)
## func(Vector2) -> float (a height) or -> Vector3 (a whole surface point). Callable()
## means the default: Ocean.height() + LIFT_M.
var height_fn: Callable = Callable()
var sea_time: float = 0.0
var sea_wind: float = SEA_WIND_DEFAULT
var sea_wind_dir: Vector2 = Ocean.DEFAULT_DIR
var beam_m: float = BEAM_DEFAULT_M
var last_stats: Dictionary = {}

var _mesh: ArrayMesh = null
var _dirty: bool = false
var _game: Node = null
var _since_rebuild: float = 0.0


func _ready() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/render/wake.gdshader")
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4096.0
	# the vertices are world-space xz; the node itself never moves
	position = Vector3.ZERO


func _process(_delta: float) -> void:
	if _dirty:
		_rebuild()


## Lay one sample at the stern. `heading` radians (NAN = take the ship's heading, then
## the step), `beam_m` metres (negative = the ship's beam). Returns true when a station
## was written.
func push(pos: Vector2, speed: float, heading: float = NAN, beam_m: float = -1.0) -> bool:
	var h: float = heading
	if not is_finite(h):
		h = _ship_heading()
	var b: float = beam_m
	if not (is_finite(b) and b > 0.5):
		b = _ship_beam()
	var wrote: bool = model.push(pos, speed, h, b)
	_sync_sea()
	_dirty = true
	return wrote


## Age the foam by delta seconds; the mesh is rebuilt on the current swell at REBUILD_S.
func tick(delta: float) -> void:
	_sync_sea()
	model.tick(delta)
	var dt: float = delta if is_finite(delta) else 0.0
	if dt > 0.0:
		_since_rebuild += dt
	if _dirty or _since_rebuild >= REBUILD_S:
		_rebuild()


## Force a rebuild now (tools and tests that moved the sea clock by hand).
func rebuild_now() -> void:
	_rebuild()


func clear() -> void:
	model.reset()
	last_stats = {}
	_mesh = null
	mesh = null
	_dirty = false
	_since_rebuild = 0.0


func set_seed(seed_value: int) -> void:
	model.reset(seed_value)
	_dirty = true


## Override the surface the foam sits on (tests and tools): a callable answering a float
## (a height) or a Vector3 (a whole surface point). Callable() restores the default.
func set_height_fn(fn: Callable) -> void:
	height_fn = fn
	_dirty = true


func stats() -> Dictionary:
	return last_stats


# ------------------------------------------------------------------ sea + ship state

func _sync_sea() -> void:
	if not is_inside_tree():
		return
	var p = get_parent()
	if p != null:
		var wt = p.get("world_time")
		if wt != null and is_finite(float(wt)):
			sea_time = float(wt)
		var sd = p.get("shipdef")
		if sd is Dictionary:
			var size = (sd as Dictionary).get("size", {})
			if size is Dictionary:
				var b: float = float((size as Dictionary).get("beam", beam_m))
				if is_finite(b) and b > 0.5:
					beam_m = b
		if p.has_method("_wind_field"):
			var wf = p.call("_wind_field")
			if wf is Dictionary:
				var d = (wf as Dictionary).get("dir", sea_wind_dir)
				if d is Vector2 and is_finite((d as Vector2).x) and is_finite((d as Vector2).y):
					sea_wind_dir = d
	if _game == null or not is_instance_valid(_game):
		_game = get_node_or_null("/root/Game")
	var g = _game
	if g != null:
		var pl = g.get("player")
		if pl is Dictionary:
			var w: float = float((pl as Dictionary).get("wind_speed", SEA_WIND_DEFAULT))
			if is_finite(w):
				sea_wind = w


func _ship_heading() -> float:
	var p = get_parent()
	if p == null:
		return NAN
	var sim = p.get("sim")
	if sim == null:
		return NAN
	var sh = sim.get("ship")
	if sh is Dictionary and (sh as Dictionary).has("heading"):
		var h: float = float((sh as Dictionary)["heading"])
		if is_finite(h):
			return h
	return NAN


func _ship_beam() -> float:
	var p = get_parent()
	if p != null:
		var sd = p.get("shipdef")
		if sd is Dictionary:
			var size = (sd as Dictionary).get("size", {})
			if size is Dictionary:
				var b: float = float((size as Dictionary).get("beam", beam_m))
				if is_finite(b) and b > 0.5:
					return b
	return beam_m


# ------------------------------------------------------------------ mesh

func _rebuild() -> void:
	_dirty = false
	_since_rebuild = 0.0
	var fn: Callable = height_fn
	if not fn.is_valid():
		var t: float = sea_time
		var w: float = sea_wind
		var wd: Vector2 = sea_wind_dir
		fn = func(p: Vector2) -> float:
			return Ocean.height(p, t, w, wd) + LIFT_M
	var res: Dictionary = model.build(fn)
	last_stats = res
	var verts: PackedVector3Array = res["verts"]
	var cols: PackedColorArray = res["colors"]
	var idx: PackedInt32Array = res["indices"]
	if verts.size() < 3 or idx.size() < 3:
		_mesh = null
		mesh = null
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	if _mesh == null:
		_mesh = ArrayMesh.new()
	else:
		_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = _mesh
