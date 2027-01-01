extends RefCounted
## Plunder Tides — hull pose on the swell. Pure and deterministic, no state, no
## RNG: the same (water_height, wind_speed, t, length) always gives the same pose.
##
## The ship used to be drawn at a fixed height while the water moved under it, so
## in a gale the hull dropped out of sight ("das Schiff ist einfach unter Wasser
## verschwunden"). A hull that rides the swell needs three numbers per frame:
##
##   heave  the water height under the hull centre, in metres — not an estimate,
##          the sampled surface itself, so the waterline of the hull sits ON the
##          water instead of somewhere near it.
##   pitch  the slope along the hull axis from the bow and stern samples,
##          atan((h_bow - h_stern) / length) in degrees, clamped to +-7 deg.
##   roll   the cross slope from the port and starboard samples, clamped to
##          +-9 deg, plus a small gust term so a beam sea jitters a little instead
##          of holding a perfectly constant heel.
##
## The water field is injected as a Callable so this module never depends on
## ocean.gd and can be tested on a synthetic plane (a known slope) as well as on
## the Gerstner field:
##
##   water_height.call(offset: Vector2, t: float, wind: float) -> float
##
## `offset` is in the hull's own frame, in metres: +x towards the bow, +y towards
## starboard, (0, 0) the hull centre. The caller adds its world position:
##
##   var w := func(off: Vector2, tt: float, ww: float) -> float: \
##       return Ocean.height(ship_pos + off, tt, ww)
##   var p: Dictionary = ShipRide.pose(w, wind_speed, t, 14.0)
##
## A one-argument callable `func(offset) -> float` is also accepted (the caller
## closed over t and wind itself); the arity is read from the Callable.
##
## Nothing here is wired into main.gd or the ship visual: the orchestrator owns
## those files and calls pose() itself.

const PITCH_LIMIT_DEG: float = 7.0
const ROLL_LIMIT_DEG: float = 9.0
## Beam as a fraction of hull length, with a floor for very short hulls: the pose
## signature carries only the length, and a roll needs a cross-hull baseline.
const BEAM_RATIO: float = 0.30
const BEAM_MIN: float = 1.6
## Hull length used when the caller passes nonsense.
const LENGTH_DEFAULT: float = 12.0
const LENGTH_MIN: float = 1.0
const LENGTH_MAX: float = 400.0
## Forward and aft sample offsets as a fraction of the hull length: sample the
## bow and the stern at the ends of the hull, so the difference over `length`
## metres is exactly the slope the hull sits on.
const END_FRACTION: float = 0.5
const SIDE_FRACTION: float = 0.5
## Small gust term on the roll: 0 below GUST_WIND_LO m/s, GUST_DEG at
## GUST_WIND_HI and above, one slow sine so it never reads as a random shake.
const GUST_DEG: float = 0.9
const GUST_WIND_LO: float = 4.0
const GUST_WIND_HI: float = 18.0
const GUST_PERIOD: float = 5.7
const GUST_PHASE: float = 1.1
const TAU_F: float = 6.283185307179586
## Tolerance the contract pins for heave (metres) and the depth a hull may sit
## below the surface (metres). The pose itself is exact at the centre; these are
## published so the tests and the caller agree on the same numbers.
const HEAVE_TOLERANCE: float = 0.05
const SUBMERGE_LIMIT: float = 0.12


static func _safe_float(v: float, fallback: float) -> float:
	return v if is_finite(v) else fallback


static func _hull_length(length: float) -> float:
	return clampf(_safe_float(length, LENGTH_DEFAULT), LENGTH_MIN, LENGTH_MAX)


static func _beam(length: float) -> float:
	return maxf(BEAM_MIN, _hull_length(length) * BEAM_RATIO)


static func _wind(wind_speed: float) -> float:
	return clampf(_safe_float(wind_speed, 0.0), 0.0, 1.0e6)


## The five offsets the pose is built from, in the hull frame: centre, bow,
## stern, port, starboard. Published so a test can hold the pose to the very
## points it was sampled at.
static func hull_points(length: float) -> Array:
	var l: float = _hull_length(length)
	var half: float = l * END_FRACTION
	var side: float = _beam(l) * SIDE_FRACTION
	return [
		Vector2(0.0, 0.0),
		Vector2(half, 0.0),
		Vector2(-half, 0.0),
		Vector2(0.0, -side),
		Vector2(0.0, side),
	]


## Sample the injected water field at a hull offset. Accepts a 3-argument
## callable (offset, t, wind) or a 1-argument one (offset); anything else, or a
## non-finite reading, falls back to 0.0 rather than poisoning the pose.
static func sample(water_height: Callable, offset: Vector2, t: float, wind_speed: float) -> float:
	if not water_height.is_valid():
		return 0.0
	var ac: int = water_height.get_argument_count()
	var h: float
	if ac >= 3:
		h = float(water_height.call(offset, t, _wind(wind_speed)))
	elif ac == 2:
		h = float(water_height.call(offset, t))
	else:
		h = float(water_height.call(offset))
	return h if is_finite(h) else 0.0


## Gust heel in degrees: a slow deterministic sine that only exists once the wind
## is up. Published so a test can subtract it and get the pure cross slope back.
static func gust_deg(wind_speed: float, t: float) -> float:
	var wd: float = smoothstep(GUST_WIND_LO, GUST_WIND_HI, _wind(wind_speed))
	var tt: float = _safe_float(t, 0.0)
	return GUST_DEG * wd * sin(TAU_F * tt / GUST_PERIOD + GUST_PHASE)


## Hull pose on the swell.
##   heave  water height at the hull centre, metres (exact sample).
##   pitch  bow/stern slope in degrees, +bow up, clamped +-PITCH_LIMIT_DEG.
##   roll   port/starboard slope in degrees, +starboard up, clamped
##          +-ROLL_LIMIT_DEG, plus the gust term, held inside the clamp.
static func pose(water_height: Callable, wind_speed: float, t: float, length: float) -> Dictionary:
	var l: float = _hull_length(length)
	var half: float = l * END_FRACTION
	var side: float = _beam(l) * SIDE_FRACTION
	var tt: float = _safe_float(t, 0.0)
	var h_c: float = sample(water_height, Vector2.ZERO, tt, wind_speed)
	var h_bow: float = sample(water_height, Vector2(half, 0.0), tt, wind_speed)
	var h_stern: float = sample(water_height, Vector2(-half, 0.0), tt, wind_speed)
	var h_stb: float = sample(water_height, Vector2(0.0, side), tt, wind_speed)
	var h_port: float = sample(water_height, Vector2(0.0, -side), tt, wind_speed)
	# slope over the bow/stern baseline (which is exactly `length` long) and over
	# the port/starboard baseline
	var pitch: float = rad_to_deg(atan2(h_bow - h_stern, l))
	var cross: float = rad_to_deg(atan2(h_stb - h_port, 2.0 * side))
	pitch = clampf(pitch, -PITCH_LIMIT_DEG, PITCH_LIMIT_DEG)
	var roll: float = clampf(cross, -ROLL_LIMIT_DEG, ROLL_LIMIT_DEG) + gust_deg(wind_speed, tt)
	roll = clampf(roll, -ROLL_LIMIT_DEG, ROLL_LIMIT_DEG)
	return {"heave": h_c, "pitch": pitch, "roll": roll}


## Height of the hull's own reference plane at an offset, given a pose — the
## small-angle plane through the hull centre with the pose's pitch and roll.
## Used to check that the hull never sinks under the sampled surface:
##   y(off) = heave + off.x * tan(pitch) + off.y * tan(roll)
static func hull_y(pose_result: Dictionary, offset: Vector2) -> float:
	var heave: float = float(pose_result.get("heave", 0.0))
	var pitch: float = deg_to_rad(float(pose_result.get("pitch", 0.0)))
	var roll: float = deg_to_rad(float(pose_result.get("roll", 0.0)))
	return heave + offset.x * tan(pitch) + offset.y * tan(roll)


## Smallest clearance (hull plane minus water surface) over `points`, in metres:
## negative means the hull is under the water there. The pose is built so the
## centre is exact and the sampled ends match; this is the number the tests hold
## to SUBMERGE_LIMIT.
static func min_clearance(pose_result: Dictionary, water_height: Callable,
		wind_speed: float, t: float, points: Array) -> float:
	var worst: float = INF
	for off in points:
		var o: Vector2 = off
		var c: float = hull_y(pose_result, o) - sample(water_height, o, t, wind_speed)
		worst = minf(worst, c)
	return worst if is_finite(worst) else 0.0
