extends RefCounted
## Course — helm, course holding, autopilot, ETA and route preview (wave 6, section B).
##
## Pure leaf module: extends RefCounted, no autoloads, no class_name, no prints, no nodes.
## Everything is derived from the arguments, so the same inputs give the same outputs.
##
## Conventions (same as scripts/sea/wind.gd)
##   * headings are radians, 0 = north, clockwise; hull vector Vector2(sin(h), -cos(h)).
##     course_deg() reports the same bearing in compass degrees 0..360;
##   * a wind vector is the direction the wind BLOWS TOWARD (wind.field(...).dir). "Off the
##     wind" is the angle to the wind's ORIGIN, so a ship pointing downwind is "running"
##     and one pointing straight into the wind is "in_irons";
##   * steer is an angular RATE in rad/s, capped at MAX_STEER (0.35 rad/s, ~20 deg/s); the
##     caller integrates it into the heading. It is exactly 0 while the autopilot is off,
##     so a player with the joystick is never fought by the helm;
##   * off_course is signed: positive means the course lies to starboard (clockwise) of the
##     heading, negative means to port;
##   * eta_s is 0.0 once inside ARRIVE_M, and -1.0 when there is no target or the ship makes
##     too little way for an estimate (see step());
##   * wind may be a WindSys-like instance (anything with field(pos, t) -> Dictionary), a
##     plain {"dir": Vector2, "speed": float} Dictionary, or null (pure pursuit, no wind);
##   * land_probe is func(Vector2) -> bool. A float > 0 also counts as land, like wind.gd.
##     Callable() is legal and the route then stays a straight leg;
##   * best_heading() returns compass DEGREES 0..360 (the API is the degree counterpart of
##     course_deg()), while step()["course"] is radians like every other heading here.

const KN_MS := 0.514444
const MAX_STEER := 0.35
const STEER_GAIN := 1.6
const DEADBAND := 0.012
const NO_GO_DEG := 35.0
const TACK_DEG := 42.0
const ARRIVE_M := 12.0
const ETA_STALL_KN := 0.05
const TRIM_MIN_GAIN := 0.3

const IRONS_DEG := 32.0
const CLOSE_DEG := 62.0
const BEAM_DEG := 105.0
const BROAD_DEG := 150.0
const ANG_EPS := 0.0001

const ROUTE_STEP_M := 20.0
const ROUTE_SAMPLES := 96
const ROUTE_BISECT := 32
const DETOUR_RADII := [40.0, 80.0, 160.0, 320.0, 640.0, 1280.0, 2560.0]
const MAX_DETOURS := 24
## How far the mark has to cross the wind axis before the helm gives up a tack it is already on.
const TACK_SWITCH := 0.14

var wind = null

var _land_probe: Callable = Callable()
var _target: Vector2 = Vector2.ZERO
var _has_target: bool = false
var _course_rad: float = 0.0
var _autopilot: bool = false
var _sail: float = 1.0
var _last_pos: Vector2 = Vector2.ZERO
var _t: float = 0.0
var _tack_side: float = 0.0        # +1 starboard tack, -1 port, 0 none chosen yet


func _init(p_wind = null, p_land_probe: Callable = Callable()) -> void:
	wind = p_wind
	_land_probe = p_land_probe


# ------------------------------------------------------------------------------- target API

## Mark a destination. The helm then pursues a straight leg to it, and the course reported by
## step() is the bearing from the last known position to this point.
func set_target(pos: Vector2) -> void:
	if not _vec_ok(pos):
		return
	_target = pos
	_has_target = true
	_tack_side = 0.0


## Drop the destination but keep the helm where it is: the held course becomes the bearing to
## the target that was just released, so clearing a target never snaps the ship round.
func clear_target() -> void:
	var held: float = _commanded_rad()
	_has_target = false
	_course_rad = held
	_tack_side = 0.0


func target() -> Vector2:
	return _target


func has_target() -> bool:
	return _has_target


# ------------------------------------------------------------------------------- course API

## Manual course in compass degrees. Takes the target away: this is the player steering.
func set_course_deg(deg: float) -> void:
	_has_target = false
	_tack_side = 0.0
	_course_rad = _wrap_rad(deg_to_rad(_num(deg, 0.0)))


## Turn the helm by delta_deg (negative = to port, positive = to starboard). Nudging while a
## target is set keeps the bearing that was being steered and drops the target, so the jog is
## not undone by the next step().
func nudge_course(delta_deg: float) -> void:
	var cur: float = _commanded_rad()
	_has_target = false
	_tack_side = 0.0
	_course_rad = _wrap_rad(cur + deg_to_rad(_num(delta_deg, 0.0)))


## Commanded course in compass degrees 0..360: the bearing to the target when one is set,
## else the held manual course.
func course_deg() -> float:
	return fposmod(rad_to_deg(_commanded_rad()), 360.0)


func autopilot() -> bool:
	return _autopilot


func set_autopilot(on: bool) -> void:
	_autopilot = on


func set_sail(trim: float) -> void:
	_sail = clampf(_num(trim, _sail), 0.0, 1.0)


func sail() -> float:
	return _sail


## Autopilot throttle target in 0..1 for a point of sail: how much canvas the helm
## opens when a course is SET and the player has not touched the stick. This is the
## half of the autopilot that steering alone never had — the helm has always held a
## course, but a set course left the throttle shut, so the player had to push the
## stick to get way on, and pushing the stick changes the heading they just dialled.
##
## It is a fraction of HULL SPEED, not a steer: a ship close-hauled cannot carry full
## canvas without luffing, and one in irons keeps the minimum way she needs to steer
## (without it she cannot come about at all).
const THROTTLE_OFF_WIND: float = 1.0
const THROTTLE_CLOSE_HAULED: float = 0.8
const THROTTLE_IN_IRONS: float = 0.45


func autopilot_throttle(pos_name: String) -> float:
	match pos_name:
		"in_irons":
			return THROTTLE_IN_IRONS
		"close_hauled":
			return THROTTLE_CLOSE_HAULED
		_:
			return THROTTLE_OFF_WIND


# ----------------------------------------------------------------------------------- frame

## One helm frame. `dt` seconds, ship position in metres, heading in radians, speed in knots.
## Returns
##   {"steer": float rad/s (+-MAX_STEER, 0 with the autopilot off),
##    "course": float rad (the course actually steered, after any tack),
##    "eta_s": float s (0 arrived, -1 no estimate),
##    "vmg": float knots made good along the commanded course,
##    "off_course": float rad signed (positive = course to starboard)}
func step(dt: float, pos: Vector2, heading: float, speed_kn: float) -> Dictionary:
	var dtc: float = clampf(_num(dt, 0.0), 0.0, 0.5)
	_t += dtc
	var p: Vector2 = _safe_pos(pos)
	_last_pos = p
	var hdg: float = _wrap_rad(_num(heading, 0.0))
	var kn: float = maxf(0.0, _num(speed_kn, 0.0))
	var cmd: float = _tack_course(_commanded_rad(), p)
	var off: float = _wrap_rad(cmd - hdg)
	var steer: float = 0.0
	if _autopilot and absf(off) > DEADBAND:
		steer = clampf(off * STEER_GAIN, -MAX_STEER, MAX_STEER)
	# sails let out make more of the speed the caller reports; a reefed ship keeps steerage way
	var v: float = kn * lerpf(TRIM_MIN_GAIN, 1.0, _sail)
	var dist: float = 0.0
	var eta: float = -1.0
	if _has_target:
		dist = p.distance_to(_target)
		if dist <= ARRIVE_M:
			eta = 0.0
		elif v * KN_MS > ETA_STALL_KN:
			eta = dist / (v * KN_MS)
	return {
		"steer": steer,
		"course": cmd,
		"eta_s": eta,
		"vmg": v * cos(off),
		"off_course": off
	}


# ------------------------------------------------------------------------------------ route

## Polyline from `pos` to the target, at most `max_points` vertices, in metres. Empty when no
## target is set. A straight leg first; where the leg crosses land the route takes a jog
## square to it, alternating to the other side when one side is walled in.
func route_points(pos: Vector2, max_points: int = 24) -> Array:
	var out: Array = []
	if not _has_target:
		return out
	var cap: int = clampi(max_points, 2, 512)
	var start: Vector2 = _safe_pos(pos)
	var goal: Vector2 = _safe_pos(_target)
	out.append(start)
	if start.distance_to(goal) < 0.01:
		return out
	# A mark standing on land has no water route to it: the straight leg is the honest answer,
	# and it keeps the detour search from spiralling around a target it can never reach.
	if _is_land(goal):
		out.append(goal)
		return out
	var cur: Vector2 = start
	var side: float = 1.0
	var guard: int = 0
	while out.size() < cap - 1 and guard < MAX_DETOURS:
		guard += 1
		if not _leg_blocked(cur, goal):
			break
		var wp: Variant = _detour_wp(cur, goal, side)
		if wp == null:
			side = -side
			wp = _detour_wp(cur, goal, side)
		if wp == null:
			break
		var p2: Vector2 = wp
		out.append(p2)
		cur = p2
	if out.size() < cap:
		out.append(goal)
	return out


# ------------------------------------------------------------------------------------- wind

## Best heading toward the current target (or the fastest point of sail with no target), in
## compass degrees 0..360. Never closer than NO_GO_DEG to the wind's origin: no ship sails
## into the eye. A mark upwind is fetched on the nearer tack, a mark dead astern is gybed onto
## a broad reach, and heavier air pushes the tack a little further off the wind.
func best_heading(wind_speed: float, wind_dir: Vector2) -> float:
	var w: Vector2 = _unit_vec(wind_dir)
	if w == Vector2.ZERO:
		return course_deg()
	var ws: float = clampf(_num(wind_speed, 8.0), 0.0, 40.0)
	var from_rad: float = _wind_from_rad(w)
	var no_go: float = deg_to_rad(clampf(NO_GO_DEG + (ws - 8.0) * 0.5, NO_GO_DEG, 44.0))
	var goal: float = _commanded_rad()
	var d: float = _wrap_rad(goal - from_rad)
	var side: float = _pick_side(d, _tack_side)
	if not _has_target:
		# No mark to make good to: report the fastest point of sail, a true beam reach, on the
		# side nearest the course being steered so the advice does not flip the helm round.
		return fposmod(rad_to_deg(_wrap_rad(from_rad + side * PI * 0.5)), 360.0)
	# Dead before the wind a broad reach makes better VMG than running, so gybe off.
	if absf(d) >= deg_to_rad(160.0):
		return fposmod(rad_to_deg(_wrap_rad(from_rad + side * deg_to_rad(BROAD_DEG))), 360.0)
	if _off_wind_rad(goal, w) < no_go:
		var tack: float = maxf(deg_to_rad(TACK_DEG), no_go + deg_to_rad(2.0))
		return fposmod(rad_to_deg(_wrap_rad(from_rad + side * tack)), 360.0)
	return fposmod(rad_to_deg(goal), 360.0)


## Point of sail for a heading (radians) against the vector the wind blows toward. One of
## in_irons, close_hauled, beam_reach, broad_reach, running — the same bands wind.gd uses, so
## the panel and the sailing model never disagree. A useless wind vector reads as beam reach.
func point_of_sail(heading: float, wind_dir: Vector2) -> String:
	var w: Vector2 = _unit_vec(wind_dir)
	if w == Vector2.ZERO:
		return "beam_reach"
	return _band(_off_wind_rad(_wrap_rad(_num(heading, 0.0)), w))


# -------------------------------------------------------------------------------- internals

## Bearing the helm is asked for right now: the target if there is one, else the held course.
func _commanded_rad() -> float:
	if not _has_target:
		return _course_rad
	var d: Vector2 = _target - _last_pos
	if d.length() < 0.0001:
		return _course_rad
	return atan2(d.x, -d.y)


## Climb out of the no-go cone when the commanded course points into the eye. The tack is
## sticky: once the helm is on one side it holds it until the mark has clearly crossed the
## wind axis, so a ship beating to windward does not shimmy round the meridian.
func _tack_course(cmd: float, pos: Vector2) -> float:
	var w: Vector2 = _wind_dir(pos)
	if w == Vector2.ZERO:
		return cmd
	var from_rad: float = _wind_from_rad(w)
	if _off_wind_rad(cmd, w) >= deg_to_rad(NO_GO_DEG):
		_tack_side = 0.0
		return cmd
	_tack_side = _pick_side(_wrap_rad(cmd - from_rad), _tack_side)
	return _wrap_rad(from_rad + _tack_side * deg_to_rad(TACK_DEG))


## Which side of the wind a course on the wind axis belongs to. `mem` keeps a committed tack
## alive until the offset has swung more than TACK_SWITCH radians past the axis.
func _pick_side(d: float, mem: float) -> float:
	if mem != 0.0 and d * mem >= -TACK_SWITCH:
		return mem
	if d >= 0.0:
		return 1.0
	return -1.0


func _band(ang_rad: float) -> String:
	var ang: float = rad_to_deg(ang_rad)
	if ang <= IRONS_DEG + ANG_EPS:
		return "in_irons"
	if ang <= CLOSE_DEG + ANG_EPS:
		return "close_hauled"
	if ang <= BEAM_DEG + ANG_EPS:
		return "beam_reach"
	if ang <= BROAD_DEG + ANG_EPS:
		return "broad_reach"
	return "running"


## Angle between a heading and the wind's origin in radians 0..PI, -1 when the wind is dead.
func _off_wind_rad(heading: float, w: Vector2) -> float:
	if w == Vector2.ZERO:
		return -1.0
	var hv := Vector2(sin(heading), -cos(heading))
	return absf(wrapf((-w).angle_to(hv), -PI, PI))


## Compass bearing the wind comes FROM, as a heading in radians (0 = north, clockwise).
func _wind_from_rad(w: Vector2) -> float:
	return atan2(-w.x, w.y)


func _wind_dir(pos: Vector2) -> Vector2:
	if wind == null:
		return Vector2.ZERO
	if wind is Dictionary:
		var d: Dictionary = wind
		return _unit_vec(d.get("dir", Vector2.ZERO))
	if wind is Object and (wind as Object).has_method("field"):
		var r: Variant = (wind as Object).call("field", pos, _t)
		if r is Dictionary:
			return _unit_vec((r as Dictionary).get("dir", Vector2.ZERO))
	return Vector2.ZERO


func _leg_blocked(a: Vector2, b: Vector2) -> bool:
	var dist: float = a.distance_to(b)
	if dist < 0.001:
		return _is_land(a)
	var n: int = clampi(int(ceil(dist / ROUTE_STEP_M)), 2, ROUTE_SAMPLES)
	for i in range(1, n + 1):
		var t: float = float(i) / float(n)
		if _is_land(a.lerp(b, t)):
			return true
	return false


## First land point along a leg, or null when the whole leg is clear.
func _first_land(a: Vector2, b: Vector2) -> Variant:
	var n: int = ROUTE_BISECT
	var prev: float = 0.0
	for i in range(1, n + 1):
		var t: float = float(i) / float(n)
		if _is_land(a.lerp(b, t)):
			var lo: float = prev
			var hi: float = t
			for k in 12:
				var mid: float = 0.5 * (lo + hi)
				if _is_land(a.lerp(b, mid)):
					hi = mid
				else:
					lo = mid
			return a.lerp(b, hi)
		prev = t
	return null


## A waypoint `side` of the leg that leaves the water clear and keeps the ship moving to the
## goal. Grows the offset until it fits, so an island 40 m wide and one 3 km wide both work.
func _detour_wp(cur: Vector2, goal: Vector2, side: float) -> Variant:
	var dv: Vector2 = goal - cur
	if dv.length() < 1.0:
		return null
	var d: Vector2 = dv.normalized()
	var perp := Vector2(-d.y, d.x)
	var hit: Variant = _first_land(cur, goal)
	var base: Vector2 = hit if hit != null else cur.lerp(goal, 0.5)
	var here: float = cur.distance_to(goal)
	for r in DETOUR_RADII:
		var rr: float = float(r)
		var cand: Vector2 = base + perp * (side * rr)
		if _is_land(cand):
			continue
		if _leg_blocked(cur, cand):
			continue
		if cand.distance_to(goal) > here + rr:
			continue
		return cand
	return null


func _is_land(p: Vector2) -> bool:
	if not _land_probe.is_valid():
		return false
	var r: Variant = _land_probe.call(p)
	if r is bool:
		return r
	if r is float:
		return r > 0.0
	if r is int:
		return r > 0
	return false


func _unit_vec(v: Variant) -> Vector2:
	var out := Vector2.ZERO
	if v is Vector2:
		out = v
	if not is_finite(out.x) or not is_finite(out.y):
		return Vector2.ZERO
	if out.length() < 0.000000001:
		return Vector2.ZERO
	return out.normalized()


func _vec_ok(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)


func _safe_pos(p: Vector2) -> Vector2:
	var x: float = p.x if is_finite(p.x) else 0.0
	var y: float = p.y if is_finite(p.y) else 0.0
	return Vector2(x, y)


func _num(v: Variant, dflt: float) -> float:
	var out: float = dflt
	if v is float:
		out = v
	elif v is int:
		out = float(v)
	else:
		return dflt
	if not is_finite(out):
		return dflt
	return out


func _wrap_rad(a: float) -> float:
	return fposmod(a + PI, TAU) - PI
