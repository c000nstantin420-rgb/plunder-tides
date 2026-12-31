extends RefCounted
## Plunder Tides — cannon combat FX simulation (wave 4, contract section B).
##
## Pure leaf module: no Node, no scene tree, no autoload, no class_name, no
## prints. The caller owns every pool Array and passes it in, then reads
## hint(particle) to build one MeshInstance3D per kind. Same pattern as
## ship_sim.gd: "No scene nodes, the caller animates."
##
## Particle dictionary (frozen, exactly these eight keys):
##   {"kind": String, "pos": Vector2, "vel": Vector2, "t": float, "life": float,
##    "size": float, "seed": float, "rise": float}
##
## world convention matches main.gd: pos is the sea-plane position, 0 deg is
## north (-y), so dir = Vector2(sin(deg), -cos(deg)). pos3.y is the display
## height in metres above the water, derived in hint() from "rise" so the pool
## never has to carry a third spatial axis.
##
## Integration: each kind has a linear drag k and a constant acceleration a
## (gravity for ballistic kinds, buoyancy for risers). Both are integrated in
## closed form --
##     v(t) = v_term + (v0 - v_term) * exp(-k*t)
##     x(t) = x0 + v_term*t + (v0 - v_term) * (1 - exp(-k*t)) / k
## with v_term = a / k. That flow composes exactly, so 10 steps of 0.1 s and a
## single step of 1.0 s land on the same point (floating point only). Size
## growth is linear in dt for the same reason: no exponential shape term ever
## multiplies dt directly, so a big dt cannot overshoot.
##
## hint().colour is RGB with alpha 1.0 (all channels 0..1, no HDR); the caller
## multiplies albedo by hint().alpha. hint().flat tells the caller to lay the
## mesh on the water plane (spray / foam) instead of billboarding it.
##
## Additions beyond the frozen section B text (reported upstream):
##   set_seed()       re-seed helper for save-scum / replay, same as ship_sim.
##   decal dict shape {"pos": Vector2, "kind": String, "size": float,
##                     "t": float, "alpha": float, "seed": float}
##   the exact numbers (counts, speeds, colours) are not frozen; they are the
##   values the old inline main.gd _splash/_hit_fx/_spawn_tracer stood for.

const MAX_PARTICLES := 260
const MAX_TEARS := 12
const MAX_DECALS := 24

const KIND_SMOKE := "smoke"
const KIND_SPARK := "spark"
const KIND_SPRAY := "spray"
const KIND_SPLINTER := "splinter"
const KIND_BUBBLE := "bubble"
const KIND_FOAM := "foam"
const KIND_BLOOD := "blood"
const KIND_EMBER := "ember"

const MIN_SIZE := 0.02
const DECAL_MIN_SIZE := 0.55
const DECAL_MAX_SIZE := 1.35

var _rng := RandomNumberGenerator.new()


func _init(seed_value: int = 1) -> void:
	_rng.seed = seed_value


## Re-seed the internal RNG (muzzle jitter, sink bubbles, tear placement).
func set_seed(seed_value: int) -> void:
	_rng.seed = seed_value


# --------------------------------------------------------------------- spawns

## Cannon bark: 4-7 particles, everything within 3 m of the muzzle, most of the
## velocity along dir_deg. Smoke is slow and long-lived, sparks fast and short.
func muzzle(pool: Array, at: Vector2, dir_deg: float, power: float = 1.0) -> int:
	var pw: float = clampf(_num(power, 1.0), 0.5, 2.0)
	var dir: Vector2 = _dir_from_deg(dir_deg)
	var total: int = 4 + _rng.randi_range(0, 3)
	var sparks: int = 1 + int(floor(float(total) / 3.0))
	var smoke: int = total - sparks
	for _i in range(smoke):
		var d: Vector2 = _spread(dir, 0.34)
		var pos: Vector2 = at + d * _rng.randf_range(0.0, 0.55) + _perp(d) * _rng.randf_range(-0.4, 0.4)
		var vel: Vector2 = d * (_rng.randf_range(1.4, 3.2) * pw) + _perp(d) * _rng.randf_range(-0.35, 0.35)
		_add(pool, KIND_SMOKE, pos, vel,
			_rng.randf_range(2.4, 3.8), _rng.randf_range(0.85, 1.35), _rng.randf_range(2.7, 3.2))
	for _i in range(sparks):
		var d: Vector2 = _spread(dir, 0.18)
		var pos: Vector2 = at + d * _rng.randf_range(0.0, 0.35)
		var speed: float = _rng.randf_range(13.0, 21.0) * sqrt(pw)
		_add(pool, KIND_SPARK, pos, d * speed,
			_rng.randf_range(0.25, 0.5), _rng.randf_range(0.18, 0.28), _rng.randf_range(2.8, 3.1))
	return total


## Cannonball hitting a hull. "round" = spray + splinters + smoke, "grape"
## adds blood, "heated" adds embers. Never more than 14 particles.
func impact(pool: Array, at: Vector2, kind: String = "round") -> int:
	var k: String = _norm_impact(kind)
	var total: int = 0
	for _i in range(4):
		var d: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU))
		_add(pool, KIND_SPRAY,
			at + d * _rng.randf_range(0.0, 0.8),
			d * _rng.randf_range(3.0, 8.0),
			_rng.randf_range(0.6, 1.0), _rng.randf_range(0.5, 0.9), _rng.randf_range(0.6, 1.1))
		total += 1
	for _i in range(4):
		var d: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU))
		_add(pool, KIND_SPLINTER,
			at + d * _rng.randf_range(0.0, 1.0),
			d * _rng.randf_range(4.0, 9.0),
			1.2, _rng.randf_range(0.28, 0.55), _rng.randf_range(1.6, 2.4))
		total += 1
	for _i in range(2):
		var d: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU))
		_add(pool, KIND_SMOKE,
			at + d * _rng.randf_range(0.0, 0.6),
			d * _rng.randf_range(0.8, 2.2),
			_rng.randf_range(1.4, 2.0), _rng.randf_range(0.7, 1.1), _rng.randf_range(1.2, 2.0))
		total += 1
	if k == "grape":
		for _i in range(2):
			var d: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU))
			_add(pool, KIND_BLOOD,
				at + d * _rng.randf_range(0.0, 0.7),
				d * _rng.randf_range(5.0, 9.0),
				0.8, _rng.randf_range(0.18, 0.3), _rng.randf_range(1.4, 2.2))
			total += 1
	if k == "heated":
		for _i in range(3):
			var d: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU))
			_add(pool, KIND_EMBER,
				at + d * _rng.randf_range(0.0, 0.5),
				d * _rng.randf_range(0.6, 2.0),
				_rng.randf_range(0.6, 1.1), _rng.randf_range(0.14, 0.22), _rng.randf_range(1.8, 2.6))
			total += 1
	return total


## Shell falling into the water: one expanding foam ring plus a spray column
## (the ring replaces main.gd's TorusMesh splash).
func splash(pool: Array, at: Vector2) -> int:
	_add(pool, KIND_FOAM, at, Vector2.ZERO, 1.35, 0.9, 0.06)
	for _i in range(4):
		var d: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU))
		_add(pool, KIND_SPRAY,
			at + d * _rng.randf_range(0.0, 0.5),
			d * _rng.randf_range(2.5, 5.0),
			_rng.randf_range(0.7, 1.0), _rng.randf_range(0.5, 0.8), _rng.randf_range(0.3, 0.6))
	return 5


## Ship going down: foam ring, bubbles and a little smoke, drifting along the
## hull heading (degrees, same convention as dir_deg; a radian value only
## changes the drift direction, never the shape).
func sinking(pool: Array, at: Vector2, heading: float) -> int:
	var drift: Vector2 = _dir_from_deg(heading)
	for _i in range(2):
		_add(pool, KIND_FOAM,
			at + _unit_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, 2.0),
			drift * _rng.randf_range(0.0, 0.6),
			_rng.randf_range(1.2, 2.0), _rng.randf_range(1.0, 1.8), 0.05)
	for _i in range(6):
		var offset: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, 3.0)
		_add(pool, KIND_BUBBLE,
			at + offset,
			drift * _rng.randf_range(0.2, 1.2) + _perp(drift) * _rng.randf_range(-0.5, 0.5),
			_rng.randf_range(1.5, 3.0), _rng.randf_range(0.16, 0.3), _rng.randf_range(0.05, 0.3))
	for _i in range(1):
		_add(pool, KIND_SMOKE,
			at + _unit_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, 1.5),
			drift * _rng.randf_range(0.1, 0.5),
			_rng.randf_range(1.6, 2.2), _rng.randf_range(0.6, 1.0), _rng.randf_range(0.3, 0.9))
	return 9


## The last seconds of a sunk ship: foam ring + bubbles + splinters, <= 20.
## hull_frac (0..1) is how much timber is left to throw around.
func disintegrate(pool: Array, at: Vector2, hull_frac: float) -> int:
	var hf: float = clampf(_num(hull_frac, 1.0), 0.0, 1.0)
	var splinters: int = 4 + int(round(6.0 * hf))
	for _i in range(3):
		_add(pool, KIND_FOAM,
			at + _unit_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, 3.0),
			Vector2.ZERO,
			_rng.randf_range(1.1, 1.8), _rng.randf_range(1.0, 2.0), 0.05)
	for _i in range(5):
		_add(pool, KIND_BUBBLE,
			at + _unit_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.0, 4.0),
			_unit_angle(_rng.randf_range(0.0, TAU)) * _rng.randf_range(0.3, 1.4),
			_rng.randf_range(1.6, 3.0), _rng.randf_range(0.16, 0.32), _rng.randf_range(0.05, 0.3))
	for _i in range(splinters):
		var d: Vector2 = _unit_angle(_rng.randf_range(0.0, TAU))
		_add(pool, KIND_SPLINTER,
			at + d * _rng.randf_range(0.0, 2.0),
			d * _rng.randf_range(3.0, 8.0),
			1.2, _rng.randf_range(0.3, 0.6), _rng.randf_range(0.5, 2.0))
	return 3 + 5 + splinters


## Punch a hole in the sail plan. side -1/1 is port/starboard, forward is the
## 0..1 along-sail coordinate. Keeps at most MAX_TEARS, dropping the oldest.
func sail_tear(tears: Array, side: float, forward: float) -> int:
	var s: int = -1 if _num(side, 1.0) < 0.0 else 1
	while tears.size() >= MAX_TEARS:
		tears.remove_at(0)
	tears.append({
		"side": s,
		"u": clampf(_num(forward, 0.5), 0.0, 1.0),
		"v": clampf(_rng.randf_range(0.1, 0.9), 0.0, 1.0),
		"r": clampf(_rng.randf_range(0.4, 1.6), 0.4, 1.6),
		"t": 0.0
	})
	return 1


## Stamp a blood/hole decal on the deck plane. Keeps at most MAX_DECALS,
## dropping the oldest.
func decal_push(decals: Array, at: Vector2, kind: String = "hole") -> int:
	while decals.size() >= MAX_DECALS:
		decals.remove_at(0)
	decals.append({
		"pos": at,
		"kind": kind,
		"size": _rng.randf_range(DECAL_MIN_SIZE, DECAL_MAX_SIZE),
		"t": 0.0,
		"alpha": 1.0,
		"seed": _rng.randf()
	})
	return 1


# -------------------------------------------------------------------- update

## Advance every live particle, drop the dead and keep the budget. Order is
## preserved, so index 0 stays the oldest particle in the pool.
func update(pool: Array, dt: float) -> void:
	if dt <= 0.0:
		return
	var keep: Array = []
	for entry in pool:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var p: Dictionary = entry
		var t: float = _num(p.get("t", 0.0), 0.0) + dt
		var life: float = maxf(_num(p.get("life", 0.0), 0.0), 0.05)
		if t >= life:
			continue
		p["t"] = t
		_step_motion(p, dt)
		var kind: String = String(p.get("kind", KIND_SMOKE))
		p["size"] = maxf(MIN_SIZE, _num(p.get("size", 0.5), 0.5) + _growth(kind) * dt)
		keep.append(p)
	pool.clear()
	pool.append_array(keep)
	while pool.size() > MAX_PARTICLES:
		pool.remove_at(0)


# ---------------------------------------------------------------------- read

## Everything main.gd needs to draw one particle. Finite numbers only.
func hint(p: Dictionary) -> Dictionary:
	var kind: String = String(p.get("kind", KIND_SMOKE))
	var life: float = maxf(_num(p.get("life", 1.0), 1.0), 0.05)
	var u: float = clampf(_num(p.get("t", 0.0), 0.0) / life, 0.0, 1.0)
	var pos: Vector2 = _vec_or(p.get("pos", Vector2.ZERO), Vector2.ZERO)
	var rise: float = maxf(_num(p.get("rise", 1.0), 1.0), 0.0)
	var pseed: float = _num(p.get("seed", 0.5), 0.5)
	var height: float = _height(kind, rise, u, pseed)
	return {
		"kind": kind,
		"pos3": Vector3(pos.x, maxf(height, 0.0), pos.y),
		"size": maxf(_num(p.get("size", 0.5), 0.5), MIN_SIZE),
		"alpha": _alpha(kind, u),
		"colour": _colour(kind),
		"spin": _spin(kind, pseed, u),
		"flat": _is_flat(kind)
	}


func count(pool: Array) -> int:
	return pool.size()


func alive_kinds(pool: Array) -> Dictionary:
	var out: Dictionary = {}
	for entry in pool:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var kind: String = String((entry as Dictionary).get("kind", ""))
		out[kind] = int(out.get(kind, 0)) + 1
	return out


# ------------------------------------------------------------------ internals

## Append one particle, evicting the OLDEST entry (index 0) first so a burst
## never silently drops its newest spawn and the pool can never exceed
## MAX_PARTICLES.
func _add(pool: Array, kind: String, pos: Vector2, vel: Vector2, life: float,
		size: float, rise: float) -> void:
	while pool.size() >= MAX_PARTICLES:
		pool.remove_at(0)
	pool.append({
		"kind": kind,
		"pos": _vec_or(pos, Vector2.ZERO),
		"vel": _vec_or(vel, Vector2.ZERO),
		"t": 0.0,
		"life": maxf(life, 0.05),
		"size": maxf(size, MIN_SIZE),
		"seed": _rng.randf(),
		"rise": maxf(rise, 0.0)
	})


## Closed-form linear drag + constant acceleration (see the file header).
func _step_motion(p: Dictionary, dt: float) -> void:
	var kind: String = String(p.get("kind", KIND_SMOKE))
	var k: float = _drag(kind)
	var acc: Vector2 = _accel(kind)
	var v0: Vector2 = _vec_or(p.get("vel", Vector2.ZERO), Vector2.ZERO)
	var pos: Vector2 = _vec_or(p.get("pos", Vector2.ZERO), Vector2.ZERO)
	var v_term: Vector2 = acc / k
	var decay: float = exp(-k * dt)
	var travel: float = (1.0 - decay) / k
	p["vel"] = v_term + (v0 - v_term) * decay
	p["pos"] = pos + v_term * dt + (v0 - v_term) * travel


func _dir_from_deg(deg: float) -> Vector2:
	if not is_finite(deg):
		return Vector2(0.0, -1.0)
	var rad: float = deg_to_rad(deg)
	return Vector2(sin(rad), -cos(rad))


func _spread(dir: Vector2, half_angle: float) -> Vector2:
	var d: Vector2 = dir.normalized()
	if d == Vector2.ZERO:
		d = Vector2(0.0, -1.0)
	return d.rotated(_rng.randf_range(-half_angle, half_angle))


func _perp(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)


func _unit_angle(rad: float) -> Vector2:
	return Vector2(cos(rad), sin(rad))


func _norm_impact(kind: String) -> String:
	if kind == "grape" or kind == "heated":
		return kind
	return "round"


func _is_flat(kind: String) -> bool:
	return kind == KIND_SPRAY or kind == KIND_FOAM


## Linear drag coefficient per second. Mild on purpose: the pool has to read
## the same at 1x and at a 10x catch-up frame.
func _drag(kind: String) -> float:
	match kind:
		KIND_SMOKE:
			return 0.85
		KIND_SPARK:
			return 1.7
		KIND_SPRAY:
			return 1.15
		KIND_SPLINTER:
			return 0.55
		KIND_BUBBLE:
			return 0.9
		KIND_FOAM:
			return 2.4
		KIND_BLOOD:
			return 0.7
		KIND_EMBER:
			return 1.1
	return 1.0


## Constant acceleration in the sea plane. Positive y is downward, so gravity
## pulls ballistic kinds toward +y and buoyancy pulls risers toward -y.
func _accel(kind: String) -> Vector2:
	match kind:
		KIND_SMOKE:
			return Vector2(0.0, -0.7)
		KIND_SPARK:
			return Vector2(0.0, 13.0)
		KIND_SPRAY:
			return Vector2(0.0, 8.0)
		KIND_SPLINTER:
			return Vector2(0.0, 15.0)
		KIND_BUBBLE:
			return Vector2(0.0, -1.4)
		KIND_FOAM:
			return Vector2.ZERO
		KIND_BLOOD:
			return Vector2(0.0, 17.0)
		KIND_EMBER:
			return Vector2(0.0, -2.6)
	return Vector2.ZERO


## Metres of radius change per second. Positive expands, negative shrinks.
func _growth(kind: String) -> float:
	match kind:
		KIND_SMOKE:
			return 0.9
		KIND_FOAM:
			return 1.9
		KIND_SPRAY:
			return 0.45
		KIND_BUBBLE:
			return 0.06
		KIND_SPARK:
			return -0.25
		KIND_SPLINTER:
			return -0.12
		KIND_BLOOD:
			return -0.15
		KIND_EMBER:
			return -0.1
	return 0.0


func _alpha(kind: String, u: float) -> float:
	var fade: float = 1.0
	match kind:
		KIND_SMOKE:
			fade = 0.55
		KIND_SPARK:
			fade = 1.25
		KIND_SPRAY:
			fade = 0.9
		KIND_SPLINTER:
			fade = 0.5
		KIND_BUBBLE:
			fade = 0.8
		KIND_FOAM:
			fade = 1.6
		KIND_BLOOD:
			fade = 0.6
		KIND_EMBER:
			fade = 1.0
	return clampf(pow(maxf(1.0 - u, 0.0), maxf(fade, 0.1)), 0.0, 1.0)


func _colour(kind: String) -> Color:
	match kind:
		KIND_SMOKE:
			return Color(0.32, 0.31, 0.30, 1.0)
		KIND_SPARK:
			return Color(1.0, 0.62, 0.22, 1.0)
		KIND_SPRAY:
			return Color(0.88, 0.95, 0.95, 1.0)
		KIND_SPLINTER:
			return Color(0.46, 0.33, 0.20, 1.0)
		KIND_BUBBLE:
			return Color(0.78, 0.90, 0.96, 1.0)
		KIND_FOAM:
			return Color(0.90, 0.96, 0.96, 1.0)
		KIND_BLOOD:
			return Color(0.42, 0.07, 0.08, 1.0)
		KIND_EMBER:
			return Color(1.0, 0.44, 0.10, 1.0)
	return Color(0.8, 0.8, 0.8, 1.0)


## Metres above the water for display. Ballistic kinds start high and fall,
## risers climb, spray arcs, foam sits flat on the surface.
func _height(kind: String, rise: float, u: float, pseed: float) -> float:
	match kind:
		KIND_SMOKE:
			return rise * (1.0 + 1.35 * u) + 0.15 * sin(pseed * TAU + u * 9.0)
		KIND_BUBBLE:
			return rise * (1.0 + 1.6 * u)
		KIND_EMBER:
			return rise * (1.0 + 1.1 * u)
		KIND_SPRAY:
			return rise + 2.1 * (4.0 * u * (1.0 - u))
		KIND_FOAM:
			return rise
	return rise * (1.0 - u * u)


func _spin(kind: String, pseed: float, u: float) -> float:
	var rate: float = 0.0
	match kind:
		KIND_SPLINTER:
			rate = 7.5
		KIND_BLOOD:
			rate = 4.0
		KIND_SPARK:
			rate = 2.5
		KIND_EMBER:
			rate = 3.0
		KIND_SMOKE:
			rate = 0.8
	return pseed * TAU + u * rate


# --- defensive numeric helpers (caller may hand us a half-built dict) ---------

func _num(v: Variant, fallback: float) -> float:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return fallback
	var f: float = float(v)
	if not is_finite(f):
		return fallback
	return f


func _vec_or(v: Variant, fallback: Vector2) -> Vector2:
	if typeof(v) != TYPE_VECTOR2:
		return fallback
	var out: Vector2 = v
	if not is_finite(out.x) or not is_finite(out.y):
		return fallback
	return out


# ----------------------------------------------------------------- ring meshes

## Flat annulus for the waterline foam: the mesh that replaces the old
## QuadMesh card (which read as a taped-on white square from above).
##
## One closed quad strip lying in the XZ plane at y = 0, centred on the origin,
## running from `inner` to `outer` metres at scale 1. Defaults put the outer
## edge at 0.5 m, so the caller scaling the node by the particle size gets a
## 1 m ring radius for a size of 2.0.
##
## Layout (2 * segs vertices, 6 * segs indices, 2 * segs triangles):
##     vertex 2*i      inner edge of segment i
##     vertex 2*i + 1  outer edge of segment i
##     triangles 2*i, 2*i+1 connect segment i to segment (i + 1) % segs, so the
##     loop closes seams-free with no duplicated seam vertex.
##
## Winding: every triangle is ordered so its right-hand normal points +Y (see
## _ring_* probes in tests/test_foam_ring.gd). main.gd draws the FX material
## with CULL_DISABLED, so the ring is visible from the top-down camera either
## way, but the +Y normals keep it lit consistently with the water plane.
## Vertex colour is opaque white: the material uses it as albedo and the
## caller modulates alpha per particle, so the mesh carries no alpha of its
## own. Nothing here is random -- same arguments, same vertex data.
##
## `holes` (0..0.85) drops that fraction of the segments, which turns the clean
## annulus into broken arcs: a perfect geometric ring around a kraken read as a
## tactical HUD circle in a live shot, and a broken one reads as churn. The gaps
## follow a golden-ratio sequence so they are not periodic with the segment count,
## at least three segments always survive, and holes = 0 keeps the plain ring.
static func foam_ring(inner: float = 0.22, outer: float = 0.5, segs: int = 28,
		holes: float = 0.0) -> ArrayMesh:
	var s: int = clampi(segs, 8, 96)
	var hole_frac: float = clampf(holes if is_finite(holes) else 0.0, 0.0, 0.85)
	var r_outer: float = outer if is_finite(outer) else 0.5
	if r_outer <= 0.0:
		r_outer = 0.5
	var r_inner: float = inner if is_finite(inner) else r_outer * 0.22
	# Inner radius is held inside 0.95 * outer (never an inverted ring) and off
	# the exact centre (a ring collapsed onto a point would give zero-area tris).
	r_inner = clampf(r_inner, r_outer * 0.02, r_outer * 0.95)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.resize(2 * s)
	norms.resize(2 * s)
	cols.resize(2 * s)
	idx.resize(6 * s)

	var white := Color(1.0, 1.0, 1.0, 1.0)
	for i in s:
		var a: float = TAU * float(i) / float(s)
		var ca: float = cos(a)
		var sa: float = sin(a)
		verts[2 * i] = Vector3(ca * r_inner, 0.0, sa * r_inner)
		verts[2 * i + 1] = Vector3(ca * r_outer, 0.0, sa * r_outer)
		norms[2 * i] = Vector3.UP
		norms[2 * i + 1] = Vector3.UP
		cols[2 * i] = white
		cols[2 * i + 1] = white

	var keep := PackedByteArray()
	keep.resize(s)
	# clustered, not scattered: three low-frequency arcs. Scattering single dropped
	# segments turned the ring into a radial "selector" widget (many thin wedges);
	# wide arcs read as foam breaking in patches.
	for i in s:
		var a: float = TAU * float(i) / float(s)
		var h: float = 0.5 + 0.5 * sin(a * 3.0 + 0.7)
		keep[i] = 1 if h >= hole_frac else 0
	# every quad connects segment i to i + 1, so a dropped segment simply leaves
	# the arc ending there: the gaps read as separate strokes
	var order: Array[int] = []
	for i in s:
		if keep[i] == 1:
			order.append(i)
	# never drop every segment: an empty ring would vanish without an error
	if order.size() < 3:
		order.clear()
		for i in s:
			order.append(i)
	var kept: int = order.size()
	idx.resize(6 * kept)
	var w: int = 0
	for i in order:
		var a_in: int = 2 * i
		var a_out: int = a_in + 1
		var b_in: int = 2 * ((i + 1) % s)
		var b_out: int = b_in + 1
		# (inner_a, outer_b, outer_a) and (inner_a, inner_b, outer_b): both
		# wind counter-clockwise seen from +Y, hence normal +Y.
		idx[w] = a_in
		idx[w + 1] = b_out
		idx[w + 2] = a_out
		idx[w + 3] = a_in
		idx[w + 4] = b_in
		idx[w + 5] = b_out
		w += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
