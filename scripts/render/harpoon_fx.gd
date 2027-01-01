extends RefCounted
## Plunder Tides — harpoon FX: the iron you can see, the line you can watch.
##
## Pure leaf module: no Node, no scene tree, no autoload, no class_name, no
## print, no RandomNumberGenerator. Every function is static, every input it
## needs is in the arguments and every "random" choice is a hash of those
## arguments, so a call with the same numbers returns the same numbers. The
## caller owns the node tree: one MeshInstance3D per harpoon, one ImmediateMesh
## (or a thin cylinder strip) per line, one per splash/blood event.
##
## World convention: +Y up, the water plane at y = 0, metres everywhere.
## whale_pos is the body centre at the waterline; the iron sticks in the near
## flank (the side facing the boat) FLANK_IN metres off that centre. Pass
## opts.whale_radius (Whaling.length() * 0.14) to place it exactly on her skin.
##
## A harpoon state is a plain Dictionary (frozen shape):
##   kind      "harpoon"
##   seed      int        hash of the launch args — feeds mesh(), never an RNG
##   born      float      the t it was launched at
##   boat      Vector3    boat position as passed in (sanitised)
##   whale     Vector3    whale centre as passed in (sanitised)
##   bow       Vector3    launch point: boat + dir * BOW_REACH + UP * BOW_UP
##   impact    Vector3    embedded point: whale - dir * flank + UP * FLANK_UP
##   dist      float      horizontal bow->whale distance
##   flight    float      clamp(dist / FLIGHT_SPEED, FLIGHT_MIN, FLIGHT_MAX) s
##   apex      float      clamp(dist * APEX_FRAC, APEX_MIN, APEX_MAX) m
##   dir       Vector3    unit horizontal direction boat -> whale
##   chord     Vector3    impact - bow
##   phase     String     "launch" (the passed-in phase; use phase_at())
##   age       float      0.0 (use state() / pos_at() for an age)
##   lashed    bool       lashed to the boat (see lashed_flag())
##   lost_at   float      age at which she shook it off, -1 while still in
##   index     int        which iron this is (1-based), for the lashing rule
##
## Flight is a true parabola: horizontal speed is constant (dist / flight) and
## the vertical offset above the chord is 4 * apex * u * (1 - u), u = age /
## flight. That is exactly y(t) = y0 + vy0 * t - 0.5 * g * t^2 with
## g = 8 * apex / flight^2, so pos_at() is closed form and frame-rate free.
##
## Line: line_points() is a catenary-ish sag plus a wave jitter pinned to zero
## at both ends, so the rope always starts exactly at the boat and ends exactly
## at the whale; line_anchor() is where it is made fast on an embedded iron (the
## lashing at her butt), so the rope reaches the shaft and not the whale's skin.
## A sag of 0.0 is the taut line the caller passes while she is sounding: no
## dip, no jitter, every point on the chord. rope_ribbon_points()/rope_ribbon()
## turn those points into a visible cross-section triangle soup.
##
## Nothing here allocates a Node, prints, or touches an autoload, so
## `godot --headless --script tests/test_harpoon_fx.gd` exercises all of it.

const KIND_HARPOON := "harpoon"
const PHASE_LAUNCH := "launch"
const PHASE_EMBEDDED := "embedded"
const PHASE_LOST := "lost"
const PHASES: Array = [PHASE_LAUNCH, PHASE_EMBEDDED, PHASE_LOST]

# --- the iron itself ---------------------------------------------------------
const SHAFT_MIN := 1.9
const SHAFT_MAX := 2.4
const SIDES := 6                       # hexagonal shaft, four forests decided
const HEAD_LEN_MIN := 0.34
const HEAD_LEN_MAX := 0.44
const HEAD_R := 0.046                  # widest point of the iron head
const SOCKET_R := 0.026                # neck between head and shaft
const SHAFT_R_A := 0.024               # shaft radius at the socket
const SHAFT_R_B := 0.020               # shaft radius at the butt
const BARB_COUNT := 2                  # one iron barb each side
const BARB_REACH := 0.125              # outboard tip of a barb, metres
const LASH_FROM_BUTT := 0.25           # lashing centre, metres from the butt
const LASH_BAND := 0.07                # lashing width along the shaft
const LASH_R := 0.031                  # lashing sits proud of the shaft

const C_WOOD := Color(0.42, 0.30, 0.18)     # ash shaft
const C_IRON := Color(0.30, 0.30, 0.32)     # head, socket, barbs
const C_LASH := Color(0.24, 0.18, 0.11)     # tarred hemp lashing (dark on ash)

# --- flight ------------------------------------------------------------------
const FLIGHT_SPEED := 26.0             # m/s, sets the clamp(dist / 26)
const FLIGHT_MIN := 0.35               # s
const FLIGHT_MAX := 0.9                # s
const APEX_FRAC := 0.18                # metres of arc per metre of range
const APEX_MIN := 1.0                  # m
const APEX_MAX := 4.5                  # m
const BOW_REACH := 1.2                 # bow is this far ahead of the hull centre
const BOW_UP := 1.05                   # harpooner stands proud of the gunwale
## A right whale carries radius_max = 0.125..0.145 of her length (whale.gd),
## so a 12..22 m animal is 1.5..3.2 m deep at the flank. Absent a caller-supplied
## whale_radius we assume the 16 m middle of that range and bury the head just
## under the skin: 2.35 - 0.25 = 2.10 m in from the body centre.
const FLANK_RADIUS := 2.35             # assumed body radius at the waterline
const FLANK_PENETRATION := 0.25        # how far the iron head is under the skin
const FLANK_IN := FLANK_RADIUS - FLANK_PENETRATION
const FLANK_UP := 0.15                 # ... and this much above the waterline
const FLANK_MAX := 6.0

# --- trail -------------------------------------------------------------------
const TRAIL_POINTS := 8
const TRAIL_POINTS_MIN := 6
const TRAIL_POINTS_MAX := 10
const TRAIL_SPAN := 0.16               # seconds of history while flying
const TRAIL_EMBED_STEP := 0.16         # metres between points once embedded

# --- tow line ----------------------------------------------------------------
const ROPE_POINTS := 12
const ROPE_POINTS_MIN := 9
const ROPE_POINTS_MAX := 14
const SAG_MIN := 0.15                  # fraction of the distance
const SAG_MAX := 0.35
const SAG_DEFAULT := 0.26
const SAG_DEPTH_MAX := 1.8             # m: keeps a 25 m tow out of the deep
const JITTER := 0.06                   # m, peak wave jitter
const CATENARY_A := 2.1                # cosh() shape: flatter mid, steeper ends
const ROPE_WIDTH := 0.035              # m, ribbon width of the drawn line
const C_ROPE := Color(0.52, 0.42, 0.28)     # tarred hemp

# --- water -------------------------------------------------------------------
const GRAVITY := 9.81

const SPLASH_DROPS_MIN := 8
const SPLASH_DROPS_MAX := 14
const SPLASH_LIFE_MIN := 0.5
const SPLASH_LIFE_MAX := 1.0
const SPLASH_UP_MIN := 2.4
const SPLASH_UP_MAX := 5.8
const SPLASH_OUT_MIN := 0.45
const SPLASH_OUT_MAX := 2.2
const SPLASH_RING_MAX := 1.35

const BLOOD_DROPS_MIN := 12
const BLOOD_DROPS_MAX := 22
const CLOUD_MIN := 1.2
const CLOUD_MAX := 2.6
const CLOUD_FRAC := 0.12               # of the whale's length
const BLOOD_LIFE := 4.0
const COLOR_LO := 0.03
const COLOR_HI := 0.62
const C_BLOOD_DEEP := Color(0.16, 0.05, 0.045)
const C_BLOOD_FRESH := Color(0.46, 0.10, 0.07)
const C_BLOOD_FADE := Color(0.30, 0.14, 0.11)
const C_FOAM := Color(0.86, 0.90, 0.92)

const LASH_EVERY := 3                  # the 3rd, 6th ... iron is lashed


# ------------------------------------------------------------------- sanitation

static func _fin(x: float, fallback: float = 0.0) -> float:
	return x if is_finite(x) else fallback


static func _num(v: Variant, fallback: float = 0.0) -> float:
	if v is float or v is int:
		return _fin(float(v), fallback)
	return fallback


static func _int(v: Variant, fallback: int) -> int:
	if v is int or v is float:
		return int(v)
	return fallback


static func _vec(v: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if v is Vector3:
		var p: Vector3 = v
		return p if p.is_finite() else fallback
	return fallback


static func _of(h: Dictionary, key: String, fallback: Vector3) -> Vector3:
	return _vec(h.get(key, fallback), fallback)


## Deterministic 0..1 hash of two small ints. No RNG, no global state: the same
## pair always yields the same number on every platform.
static func hash01(a: int, b: int = 0) -> float:
	var x: int = ((a & 0xFFFF) * 73856093) ^ ((b & 0xFFFF) * 19349663) ^ 83492791
	x = (x ^ (x >> 13)) & 0xFFFFFFFF
	x = (x * 1274126177) & 0xFFFFFFFF
	x = (x ^ (x >> 16)) & 0xFFFFFFFF
	return float(x) / 4294967295.0


## Smooth deterministic wave in -1..1 for the rope jitter: two incommensurate
## sines, so the line never repeats on a round period.
static func _wave(x: float, t: float) -> float:
	return 0.62 * sin(x * 7.3 + t * 2.1) + 0.38 * sin(x * 13.1 - t * 3.7)


## Seed for a launch: a hash of the clock and both positions, so the same shot
## (same t, same places) always draws the same iron and the same droplets.
static func seed_from(t: float, boat_pos: Vector3, whale_pos: Vector3) -> int:
	var boat: Vector3 = _vec(boat_pos)
	var whale: Vector3 = _vec(whale_pos)
	var q: int = roundi(clampf(_fin(t, 0.0), -1.0e6, 1.0e6) * 1000.0)
	var bq: int = roundi(clampf((boat.x + boat.z) * 37.0, -1.0e6, 1.0e6))
	var wq: int = roundi(clampf((whale.x - whale.z) * 53.0, -1.0e6, 1.0e6))
	var v: int = (q * 31 + bq * 7 + wq * 3) & 0x7FFFFFFF
	return maxi(v, 1)


## True for the 3rd, 6th, ... iron: the one the boat makes fast to the bow.
static func lashed_flag(index: int) -> bool:
	var i: int = maxi(index, 0)
	return i > 0 and i % LASH_EVERY == 0


# ---------------------------------------------------------------------- launch

## Launches one iron. boat_pos is the hull centre, whale_pos the body centre at
## the waterline; t is the clock at the shot (it seeds the iron, nothing else).
## opts: {"lashed": bool, "index": int, "seed": int, "whale_radius": float}.
static func launch(boat_pos: Vector3, whale_pos: Vector3, t: float,
		opts: Dictionary = {}) -> Dictionary:
	var now: float = _fin(t, 0.0)
	var boat: Vector3 = _vec(boat_pos)
	var whale: Vector3 = _vec(whale_pos, boat + Vector3(0.0, 0.0, 10.0))
	var flat: Vector3 = Vector3(whale.x - boat.x, 0.0, whale.z - boat.z)
	var dist: float = flat.length()
	if dist < 0.0001:
		# Coincident points: fall back to a 10 m approach so nothing divides by
		# zero and every published number stays finite.
		whale = boat + Vector3(0.0, 0.0, 10.0)
		flat = Vector3(0.0, 0.0, 10.0)
		dist = 10.0
	var dir: Vector3 = flat / dist
	var bow: Vector3 = boat + dir * BOW_REACH + Vector3.UP * BOW_UP
	var body_r: float = clampf(_num(opts.get("whale_radius", FLANK_RADIUS), FLANK_RADIUS),
		0.0, FLANK_MAX)
	var flank: float = clampf(body_r - FLANK_PENETRATION, 0.15, FLANK_MAX)
	var impact: Vector3 = whale - dir * flank + Vector3.UP * FLANK_UP
	var flight: float = clampf(dist / FLIGHT_SPEED, FLIGHT_MIN, FLIGHT_MAX)
	var apex: float = clampf(dist * APEX_FRAC, APEX_MIN, APEX_MAX)
	var index: int = maxi(_int(opts.get("index", 0), 0), 0)
	var seed_v: int = _int(opts.get("seed", -1), -1)
	if seed_v < 0:
		seed_v = seed_from(now, boat, whale)
	var lashed: bool = lashed_flag(index)
	if opts.has("lashed"):
		lashed = bool(opts["lashed"])
	return {
		"kind": KIND_HARPOON,
		"seed": seed_v,
		"born": now,
		"boat": boat,
		"whale": whale,
		"bow": bow,
		"impact": impact,
		"dist": dist,
		"flight": flight,
		"apex": apex,
		"dir": dir,
		"chord": impact - bow,
		"phase": PHASE_LAUNCH,
		"age": 0.0,
		"lashed": lashed,
		"lost_at": -1.0,
		"index": index,
		"trail_points": TRAIL_POINTS
	}


## Returns a copy with a different point count (clamped 6..10).
static func with_trail_points(h: Dictionary, n: int) -> Dictionary:
	var out: Dictionary = h.duplicate(true)
	out["trail_points"] = clampi(n, TRAIL_POINTS_MIN, TRAIL_POINTS_MAX)
	return out


## Returns a copy with the lashing flag set (the boat made it fast).
static func with_lash(h: Dictionary, lashed: bool = true) -> Dictionary:
	var out: Dictionary = h.duplicate(true)
	out["lashed"] = lashed
	return out


## Returns a copy she has shaken off: the iron stays where it stood in her and
## phase_at() reports "lost" from now on.
static func with_lost(h: Dictionary, age: float) -> Dictionary:
	var out: Dictionary = h.duplicate(true)
	out["lost_at"] = maxf(_fin(age, 0.0), 0.0)
	return out


# ------------------------------------------------------------------ read side

## "launch" before she is in, "embedded" once the iron is home, "lost" once the
## whale has worked it out. Monotone in age.
static func phase_at(h: Dictionary, age: float) -> String:
	var a: float = maxf(_fin(age, 0.0), 0.0)
	var lost_at: float = _fin(_num(h.get("lost_at", -1.0), -1.0), -1.0)
	if lost_at >= 0.0 and a >= lost_at:
		return PHASE_LOST
	var flight: float = maxf(_num(h.get("flight", FLIGHT_MIN), FLIGHT_MIN), 0.0)
	if a >= flight:
		return PHASE_EMBEDDED
	return PHASE_LAUNCH


static func is_embedded(h: Dictionary, age: float) -> bool:
	return phase_at(h, age) == PHASE_EMBEDDED


static func is_lost(h: Dictionary, age: float) -> bool:
	return phase_at(h, age) == PHASE_LOST


## The full per-harpoon readout the HUD and the renderer ask for:
## {"phase", "age", "lashed", "embedded", "lost", "pos", "flight", "apex",
##  "dist", "dir", "lost_at", "seed", "index"}.
static func state(h: Dictionary, age: float) -> Dictionary:
	var a: float = maxf(_fin(age, 0.0), 0.0)
	return {
		"phase": phase_at(h, a),
		"age": a,
		"lashed": bool(h.get("lashed", false)),
		"embedded": is_embedded(h, a),
		"lost": is_lost(h, a),
		"pos": pos_at(h, a),
		"flight": _num(h.get("flight", FLIGHT_MIN), FLIGHT_MIN),
		"apex": _num(h.get("apex", APEX_MIN), APEX_MIN),
		"dist": _num(h.get("dist", 0.0), 0.0),
		"dir": _of(h, "dir", Vector3(0.0, 0.0, 1.0)),
		"lost_at": _num(h.get("lost_at", -1.0), -1.0),
		"seed": _int(h.get("seed", 1), 1),
		"index": _int(h.get("index", 0), 0)
	}


## Where the iron is at `age` seconds after launch. Before impact: the
## ballistic arc (start on the chord, apex above it). After: the flank, dead
## still. A lost iron stays where it stood.
static func pos_at(h: Dictionary, age: float) -> Vector3:
	var a: float = maxf(_fin(age, 0.0), 0.0)
	var start: Vector3 = _of(h, "bow", Vector3.ZERO)
	var end: Vector3 = _of(h, "impact", start)
	if phase_at(h, a) == PHASE_LOST:
		return end
	var flight: float = maxf(_num(h.get("flight", FLIGHT_MIN), FLIGHT_MIN), 0.01)
	var apex: float = maxf(_num(h.get("apex", APEX_MIN), APEX_MIN), 0.0)
	var u: float = clampf(a / flight, 0.0, 1.0)
	var p: Vector3 = start.lerp(end, u)
	p.y += 4.0 * apex * u * (1.0 - u)
	return p


## Unit travel direction at `age`: the tangent while flying, the entry
## direction once the iron is home (so the shaft keeps pointing back at the
## boat). Never the zero vector.
static func forward_at(h: Dictionary, age: float) -> Vector3:
	var a: float = maxf(_fin(age, 0.0), 0.0)
	var start: Vector3 = _of(h, "bow", Vector3.ZERO)
	var end: Vector3 = _of(h, "impact", start)
	var chord: Vector3 = end - start
	if a >= maxf(_num(h.get("flight", FLIGHT_MIN), FLIGHT_MIN), 0.0) \
			or phase_at(h, a) == PHASE_LOST:
		if chord.length_squared() > 1e-9:
			return chord.normalized()
		return Vector3(0.0, 0.0, -1.0)
	var flight: float = maxf(_num(h.get("flight", FLIGHT_MIN), FLIGHT_MIN), 0.01)
	var apex: float = maxf(_num(h.get("apex", APEX_MIN), APEX_MIN), 0.0)
	var u: float = clampf(a / flight, 0.0, 1.0)
	var v: Vector3 = chord / flight
	v.y += 4.0 * apex * (1.0 - 2.0 * u) / flight
	if v.length_squared() < 1e-9:
		return Vector3(0.0, 0.0, -1.0)
	return v.normalized()


## Basis with -Z down the shaft (the mesh is authored that way), ready for
## Transform3D(basis_at(h, age), pos_at(h, age)).
static func basis_at(h: Dictionary, age: float) -> Basis:
	var f: Vector3 = forward_at(h, age)
	var up: Vector3 = Vector3.UP
	if absf(f.dot(up)) > 0.985:
		up = Vector3(0.0, 0.0, -1.0) if absf(f.z) < 0.9 else Vector3(1.0, 0.0, 0.0)
	return Basis.looking_at(f, up)


static func xform_at(h: Dictionary, age: float) -> Transform3D:
	return Transform3D(basis_at(h, age), pos_at(h, age))


## 6..10 points of the iron's recent path, index 0 at the iron and the last
## point the oldest. While embedded the trail runs back along the shaft toward
## the boat, so the visible shaft and the trail agree.
static func trail(h: Dictionary, age: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var n: int = clampi(_int(h.get("trail_points", TRAIL_POINTS), TRAIL_POINTS),
		TRAIL_POINTS_MIN, TRAIL_POINTS_MAX)
	var a: float = maxf(_fin(age, 0.0), 0.0)
	var head: Vector3 = pos_at(h, a)
	var flight: float = maxf(_num(h.get("flight", FLIGHT_MIN), FLIGHT_MIN), 0.01)
	var span: float = minf(TRAIL_SPAN, flight * 0.9)
	var phase: String = phase_at(h, a)
	var back: Vector3 = _of(h, "dir", Vector3(0.0, 0.0, 1.0))
	for i in n:
		var f: float = float(i) / float(n - 1)
		if phase == PHASE_LAUNCH:
			out.append(pos_at(h, maxf(a - span * f, 0.0)))
		else:
			out.append(head - back * (TRAIL_EMBED_STEP * float(i)))
	return out


## Where the tow line is made fast on an embedded iron: the lashing at the butt,
## so the rope runs to the shaft instead of into the whale. Use it as the whale
## end of line_points() once the iron is home.
static func line_anchor(h: Dictionary) -> Vector3:
	var impact: Vector3 = _of(h, "impact", Vector3.ZERO)
	var d: Vector3 = _of(h, "dir", Vector3(0.0, 0.0, 1.0))
	var length: float = shaft_length(_int(h.get("seed", 1), 1))
	return impact - d * maxf(length - LASH_FROM_BUTT, 0.1)


## Convenience: 1-based index -> lashing rule -> state's flag.
static func spawn(boat_pos: Vector3, whale_pos: Vector3, t: float, index: int) -> Dictionary:
	return launch(boat_pos, whale_pos, t, {"index": index})


# ------------------------------------------------------------------ tow line

## The sag fraction the caller should pass: 0.0 (taut) while she is sounding or
## diving under the tow, the default slack fraction at the surface.
static func sag_for(whale_state: String) -> float:
	var s: String = whale_state.to_lower()
	if s == "sound" or s == "dive":
		return 0.0
	return SAG_DEFAULT


static func sag_fraction(sag: float) -> float:
	var s: float = _fin(sag, 0.0)
	if s <= 0.0:
		return 0.0
	return clampf(s, SAG_MIN, SAG_MAX)


## Metres of dip for a sag fraction and a horizontal distance. 0.0 is taut.
static func line_depth(sag: float, dist: float) -> float:
	var f: float = sag_fraction(sag)
	if f <= 0.0:
		return 0.0
	return minf(f * maxf(_fin(dist, 0.0), 0.0), SAG_DEPTH_MAX)


## 9..14 points from the boat to the whale. `sag` is a fraction of the
## horizontal distance (clamped 0.15..0.35, dip capped at SAG_DEPTH_MAX); pass
## 0.0 while she is sounding and the line is dead straight. The first point is
## exactly boat_pos and the last exactly whale_pos: the jitter envelope is zero
## at both ends, so the rope never detaches from either.
static func line_points(boat_pos: Vector3, whale_pos: Vector3, sag: float,
		t: float, count: int = ROPE_POINTS) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var boat: Vector3 = _vec(boat_pos)
	var whale: Vector3 = _vec(whale_pos, boat + Vector3(0.0, 0.0, 10.0))
	var n: int = clampi(count, ROPE_POINTS_MIN, ROPE_POINTS_MAX)
	var dist: float = Vector3(whale.x - boat.x, 0.0, whale.z - boat.z).length()
	var depth: float = line_depth(sag, dist)
	var tt: float = _fin(t, 0.0)
	var side: Vector3 = Vector3(whale.z - boat.z, 0.0, -(whale.x - boat.x))
	if side.length_squared() > 1e-8:
		side = side.normalized()
	var denom: float = 1.0 - cosh(CATENARY_A)
	for i in n:
		var u: float = float(i) / float(n - 1)
		var p: Vector3 = boat.lerp(whale, u)
		if depth > 0.0:
			var w: float = 2.0 * u - 1.0
			# 1 at mid-span, 0 at both ends: a hanging rope, not a sagging arc.
			var shape: float = (cosh(CATENARY_A * w) - cosh(CATENARY_A)) / denom
			p.y -= depth * shape
			var env: float = sin(PI * u)
			var j: float = JITTER * env * _wave(u * 3.4, tt)
			p += side * j + Vector3.UP * (j * 0.35)
		out.append(p)
	return out


## Per-frame call: derives the sag from the whaling model's state name.
static func line_for(boat_pos: Vector3, whale_pos: Vector3, whale_state: String,
		t: float) -> Array[Vector3]:
	return line_points(boat_pos, whale_pos, sag_for(whale_state), t)


## A rope you can actually see: the line as a triangle soup, every segment
## drawn as a cross (a vertical band plus a horizontal band) so it reads from
## any camera angle, double sided so the caller needs no cull tweak. Feed it to
##   im.clear_surfaces(); im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
##   for p in HarpoonFX.rope_ribbon_points(...): im.surface_add_vertex(p)
##   im.surface_end()
static func rope_ribbon_points(boat_pos: Vector3, whale_pos: Vector3, sag: float,
		t: float, width: float = ROPE_WIDTH) -> PackedVector3Array:
	var out := PackedVector3Array()
	var pts: Array[Vector3] = line_points(boat_pos, whale_pos, sag, t)
	var w: float = maxf(_fin(width, ROPE_WIDTH), 0.001)
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d: Vector3 = b - a
		if d.length_squared() < 1e-10:
			continue
		var flat := Vector3(-d.z, 0.0, d.x)
		if flat.length_squared() < 1e-10:
			flat = Vector3(1.0, 0.0, 0.0)
		out.append_array(_band(a, b, Vector3.UP * (w * 0.5)))
		out.append_array(_band(a, b, flat.normalized() * (w * 0.5)))
	return out


## Same ribbon as a ready-made ArrayMesh (hemp colour, flat normals) for a
## MeshInstance3D that is rebuilt every frame.
static func rope_ribbon(boat_pos: Vector3, whale_pos: Vector3, sag: float,
		t: float, width: float = ROPE_WIDTH) -> ArrayMesh:
	var pts: PackedVector3Array = rope_ribbon_points(boat_pos, whale_pos, sag, t, width)
	var buf: Array = _new_buf()
	var i: int = 0
	while i + 2 < pts.size():
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var c: Vector3 = pts[i + 2]
		var nrm: Vector3 = (b - a).cross(c - a)
		if nrm.length_squared() > 1e-14:
			nrm = nrm.normalized()
			_push(buf, a, nrm, C_ROPE)
			_push(buf, b, nrm, C_ROPE)
			_push(buf, c, nrm, C_ROPE)
		i += 3
	return _mesh_of(buf)


## Per-frame rope mesh with the sag already picked from the whale's state.
static func rope_for(boat_pos: Vector3, whale_pos: Vector3, whale_state: String,
		t: float, width: float = ROPE_WIDTH) -> ArrayMesh:
	return rope_ribbon(boat_pos, whale_pos, sag_for(whale_state), t, width)


## Two double-sided triangles spanning a..b with a +half / -half offset: one
## face of the cross-section.
static func _band(a: Vector3, b: Vector3, half: Vector3) -> PackedVector3Array:
	var a0: Vector3 = a - half
	var a1: Vector3 = a + half
	var b0: Vector3 = b - half
	var b1: Vector3 = b + half
	var out := PackedVector3Array()
	out.append(a0)
	out.append(b0)
	out.append(b1)
	out.append(a0)
	out.append(b1)
	out.append(a1)
	out.append(a0)
	out.append(b1)
	out.append(b0)
	out.append(a0)
	out.append(a1)
	out.append(b1)
	return out


# -------------------------------------------------------------------- splashes

## 8..14 droplets thrown off a parabola each, 0.5..1.0 s of life, plus the
## expanding foam ring the old splash used. The count and every angle come
## from a hash of t, so a re-draw at the same instant is identical.
static func splash(pos: Vector3, t: float) -> Dictionary:
	var at: Vector3 = _vec(pos)
	var tt: float = _fin(t, 0.0)
	var n: int = clampi(SPLASH_DROPS_MIN + int(floor(
		hash01(roundi(tt * 1000.0), 17) * float(SPLASH_DROPS_MAX - SPLASH_DROPS_MIN + 1))),
		SPLASH_DROPS_MIN, SPLASH_DROPS_MAX)
	var drops: Array = []
	var life_max: float = 0.0
	for i in n:
		var a: float = TAU * hash01(i * 37 + 1, 3)
		var r: float = 0.05 + 0.30 * hash01(i * 13 + 2, 5)
		var start: Vector3 = at + Vector3(cos(a) * r, 0.0, sin(a) * r)
		var up: float = SPLASH_UP_MIN + (SPLASH_UP_MAX - SPLASH_UP_MIN) \
			* hash01(i * 19 + 3, 11)
		var out: float = SPLASH_OUT_MIN + (SPLASH_OUT_MAX - SPLASH_OUT_MIN) \
			* hash01(i * 23 + 4, 23)
		var life: float = SPLASH_LIFE_MIN + (SPLASH_LIFE_MAX - SPLASH_LIFE_MIN) \
			* hash01(i * 29 + 5, 31)
		life_max = maxf(life_max, life)
		drops.append({
			"kind": "droplet",
			"start": start,
			"vel": Vector3(cos(a) * out, up, sin(a) * out),
			"life": life,
			"size": 0.05 + 0.09 * hash01(i * 31 + 6, 43),
			"colour": C_FOAM
		})
	return {
		"kind": "splash",
		"pos": at,
		"t0": tt,
		"count": n,
		"life": life_max,
		"droplets": drops,
		"ring": {
			"pos": at,
			"radius0": 0.06,
			"radius1": 0.55 + 0.80 * hash01(roundi(tt * 1000.0), 53),
			"life": life_max,
			"colour": C_FOAM
		}
	}


## One droplet's position `age` seconds after the splash. Parabola, then it
## stops at the water it came out of.
static func droplet_pos(d: Dictionary, age: float) -> Vector3:
	var a: float = maxf(_fin(age, 0.0), 0.0)
	var start: Vector3 = _vec(d.get("start", Vector3.ZERO))
	var vel: Vector3 = _vec(d.get("vel", Vector3.ZERO))
	var p: Vector3 = start + vel * a
	p.y -= 0.5 * GRAVITY * a * a
	if p.y < start.y:
		p.y = start.y
	return p


# ----------------------------------------------------------------------- blood

## She is hit: a dark cloud that scales with her length and 12..22 droplets.
## Every colour channel is clamped into COLOR_LO..COLOR_HI so a cloud can never
## read as pink or black.
static func blood_in_water(pos: Vector3, size: float, t: float) -> Dictionary:
	var at: Vector3 = _vec(pos)
	var tt: float = _fin(t, 0.0)
	var whale_len: float = clampf(_num(size, 16.0), 8.0, 26.0)
	var radius: float = clampf(whale_len * CLOUD_FRAC, CLOUD_MIN, CLOUD_MAX)
	var base: Color = _blood_colour(C_BLOOD_DEEP, C_BLOOD_FRESH,
		hash01(roundi(tt * 1000.0), 71))
	var n: int = clampi(BLOOD_DROPS_MIN + int(floor(
		hash01(roundi(tt * 1000.0), 73) * float(BLOOD_DROPS_MAX - BLOOD_DROPS_MIN + 1))),
		BLOOD_DROPS_MIN, BLOOD_DROPS_MAX)
	var drops: Array = []
	for i in n:
		var a: float = TAU * hash01(i * 41 + 7, 13)
		var r: float = 0.10 + 0.70 * hash01(i * 43 + 8, 19)
		var start: Vector3 = at + Vector3(cos(a) * r, 0.0, sin(a) * r)
		var up: float = 0.9 + 2.0 * hash01(i * 47 + 9, 37)
		var out: float = 0.35 + 1.5 * hash01(i * 53 + 10, 41)
		var life: float = SPLASH_LIFE_MIN + (SPLASH_LIFE_MAX - SPLASH_LIFE_MIN) \
			* hash01(i * 59 + 11, 47)
		drops.append({
			"kind": "droplet",
			"start": start,
			"vel": Vector3(cos(a) * out, up, sin(a) * out),
			"life": life,
			"size": 0.06 + 0.14 * hash01(i * 61 + 12, 59),
			"colour": _blood_colour(C_BLOOD_FRESH, C_BLOOD_DEEP,
				hash01(i * 67 + 13, 61))
		})
	var cloud: Dictionary = {
		"pos": at + Vector3(0.0, -0.25, 0.0),
		"radius": radius,
		"radius_min": CLOUD_MIN,
		"radius_max": CLOUD_MAX,
		"life": BLOOD_LIFE,
		"t0": tt,
		"colour": base,
		"alpha": 0.55,
		"size": whale_len
	}
	return {
		"kind": "blood",
		"pos": at,
		"t0": tt,
		"size": whale_len,
		"count": n,
		"life": BLOOD_LIFE,
		"colour": base,
		"cloud": cloud,
		"droplets": drops
	}


## Mix two blood colours and clamp every channel into the published band.
static func _blood_colour(a: Color, b: Color, u: float) -> Color:
	var t: float = clampf(_fin(u, 0.0), 0.0, 1.0)
	return Color(
		clampf(a.r + (b.r - a.r) * t, COLOR_LO, COLOR_HI),
		clampf(a.g + (b.g - a.g) * t, COLOR_LO, COLOR_HI),
		clampf(a.b + (b.b - a.b) * t, COLOR_LO, COLOR_HI),
		1.0)


# ----------------------------------------------------------------- iron mesh

## Overall length of the iron this seed draws, 1.9..2.4 m.
static func shaft_length(seed_value: int = 1) -> float:
	return SHAFT_MIN + (SHAFT_MAX - SHAFT_MIN) * hash01(seed_value & 0x7FFFFFFF, 101)


## A harpoon you can see: 6-sided ash shaft, 2.15 m-ish overall, barbed iron
## head with two barbs, and a tarred lashing 0.25 m from the butt. Vertex
## colours only (the caller sets vertex_color_use_as_albedo). Authored with the
## iron head at the origin and the shaft running to +Z, so the head sits on
## pos_at() and -Z is straight down the shaft toward the boat — exactly what
## Basis.looking_at() produces.
static func mesh(seed_value: int = 1) -> ArrayMesh:
	var s: int = seed_value & 0x7FFFFFFF
	var length: float = shaft_length(s)
	var head: float = clampf(length * 0.19, HEAD_LEN_MIN, HEAD_LEN_MAX)
	var z_cone: float = head * 0.62
	var z_neck: float = head * 1.10
	var out: Array = _new_buf()

	# --- iron head: 6-sided cone from the point to the widest ring ------------
	var base: Array = _ring(HEAD_R, z_cone, SIDES)
	var tip: Vector3 = Vector3(0.0, 0.0, 0.0)
	for i in SIDES:
		var j: int = (i + 1) % SIDES
		var a: Vector3 = base[i]
		var b: Vector3 = base[j]
		_tri(out, tip, a, b, C_IRON, (a + b) * 0.5 - Vector3(0.0, 0.0, z_cone))

	# --- socket: neck from the widest ring down to the shaft ------------------
	var neck: Array = _ring(SOCKET_R, z_neck, SIDES)
	_tube(out, base, neck, C_IRON, C_IRON)

	# --- two barbs, one each side, swept back toward the butt -----------------
	# A spike, not a flat fin: a fin is edge-on and vanishes from a side-on
	# camera, and the whaler sees her flank from the side.
	for side in [-1.0, 1.0]:
		var root_f: float = z_cone * 0.95
		var apex: Vector3 = Vector3(BARB_REACH * side, 0.0, root_f + 0.11)
		var base_c: Vector3 = Vector3(0.008 * side, 0.0, root_f + 0.015)
		_cone(out, apex, base_c, 0.030, 5, C_IRON)

	# --- shaft: tapered hexagonal ash, socket to butt ------------------------
	var shaft_a: Array = _ring(SHAFT_R_A, z_neck, SIDES, PI / 6.0)
	var shaft_b: Array = _ring(SHAFT_R_B, length, SIDES, PI / 6.0)
	_tube(out, shaft_a, shaft_b, C_WOOD, C_WOOD)

	# --- butt: flat hexagon, wood -------------------------------------------
	for i in SIDES:
		var j: int = (i + 1) % SIDES
		_tri(out, Vector3(0.0, 0.0, length), shaft_b[i], shaft_b[j], C_WOOD,
			Vector3(0.0, 0.0, 1.0))

	# --- lashing: a proud band 0.25 m from the butt -------------------------
	var z_lash: float = length - LASH_FROM_BUTT
	var lash_a: Array = _ring(LASH_R, z_lash - LASH_BAND * 0.5, SIDES, PI / 6.0)
	var lash_b: Array = _ring(LASH_R, z_lash + LASH_BAND * 0.5, SIDES, PI / 6.0)
	_tube(out, lash_a, lash_b, C_LASH, C_LASH)

	return _mesh_of(out)


static func mesh_for(h: Dictionary) -> ArrayMesh:
	return mesh(_int(h.get("seed", 1), 1))


# ---------------------------------------------------------------- mesh plumbing

static func _new_buf() -> Array:
	return [[], [], []]


static func _push(out: Array, v: Vector3, n: Vector3, c: Color) -> void:
	(out[0] as Array).append(v)
	(out[1] as Array).append(n)
	(out[2] as Array).append(c)


static func _ring(radius: float, z: float, sides: int, phase: float = 0.0) -> Array:
	var pts: Array = []
	for i in sides:
		var a: float = TAU * float(i) / float(sides) + phase
		pts.append(Vector3(cos(a) * radius, sin(a) * radius, z))
	return pts


## Flat-shaded triangle with a per-vertex colour triplet. The winding flips
## when the derived normal points away from `want`, so the caller never has to
## reason about handedness.
static func _tri(out: Array, a: Vector3, b: Vector3, c: Vector3, col: Color,
		want: Vector3) -> void:
	_tri3(out, a, b, c, col, col, col, want)


static func _tri3(out: Array, a: Vector3, b: Vector3, c: Vector3,
		ca: Color, cb: Color, cc: Color, want: Vector3) -> void:
	var nrm: Vector3 = (b - a).cross(c - a)
	if nrm.length_squared() < 1e-14:
		return
	nrm = nrm.normalized()
	var p1: Vector3 = b
	var p2: Vector3 = c
	var c1: Color = cb
	var c2: Color = cc
	if nrm.dot(want) < 0.0:
		p1 = c
		p2 = b
		c1 = cc
		c2 = cb
		nrm = -nrm
	_push(out, a, nrm, ca)
	_push(out, p1, nrm, c1)
	_push(out, p2, nrm, c2)


static func _quad(out: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ca: Color, cb: Color, cc: Color, cd: Color, want: Vector3) -> void:
	_tri3(out, a, b, c, ca, cb, cc, want)
	_tri3(out, a, c, d, ca, cc, cd, want)


## A band between two rings of the same count, normals radially outward from
## the Z axis the rings are centred on.
static func _tube(out: Array, ra: Array, rb: Array, ca: Color, cb: Color) -> void:
	var n: int = mini(ra.size(), rb.size())
	for i in n:
		var j: int = (i + 1) % n
		var a: Vector3 = ra[i]
		var b: Vector3 = ra[j]
		var c: Vector3 = rb[j]
		var d: Vector3 = rb[i]
		var mid: Vector3 = (a + b + c + d) * 0.25
		_quad(out, a, b, c, d, ca, ca, cb, cb, Vector3(mid.x, mid.y, 0.0))


## A cone (spike) from an apex to a base ring. Used for the barbs: they must
## read from a side-on camera, so they are round spikes, not flat fins.
static func _cone(out: Array, apex: Vector3, base_centre: Vector3, radius: float,
		sides: int, col: Color) -> void:
	var axis: Vector3 = base_centre - apex
	if axis.length_squared() < 1e-12:
		return
	axis = axis.normalized()
	var u: Vector3 = axis.cross(Vector3.UP)
	if u.length_squared() < 1e-6:
		u = axis.cross(Vector3.FORWARD)
	u = u.normalized()
	var v: Vector3 = axis.cross(u)
	if v.length_squared() < 1e-9:
		v = axis.cross(Vector3.RIGHT)
	v = v.normalized()
	var ring: Array = []
	for i in sides:
		var a: float = TAU * float(i) / float(sides)
		ring.append(base_centre + (u * cos(a) + v * sin(a)) * radius)
	for i in sides:
		var j: int = (i + 1) % sides
		_tri(out, apex, ring[i], ring[j], col, (ring[i] + ring[j]) * 0.5 - base_centre)


static func _mesh_of(buf: Array) -> ArrayMesh:
	var verts := PackedVector3Array(buf[0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(buf[1])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(buf[2])
	var n: int = verts.size()
	var indices := PackedInt32Array()
	indices.resize(n)
	for i in n:
		indices[i] = i
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
