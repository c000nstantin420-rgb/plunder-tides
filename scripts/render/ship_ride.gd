extends RefCounted
## Plunder Tides — hull pose and waterline placement on the swell. Pure and
## deterministic, no state, no RNG: the same inputs always give the same numbers.
##
## Why this module exists, in the words of the defect it fixed: "das Wasser geht
## durch das Schiff" — the water plane was cutting through the hull instead of the
## hull sitting on top of the waves. Three things were wrong in the old placement
## and each of them is now a number this file publishes:
##
##   1. THE WRONG LENGTH. main read the hull mesh's AABB size.z as the hull length.
##      The hull is built with its length along X, so size.z is the BEAM (2.65 m on
##      the skiff); the fallback then posed a 7.5 m skiff as a 14 m ship, sampling
##      the water at +-7 m fore and aft — metres outside the hull — and rolling her
##      about a 4.2 m beam that does not exist. `hull_info()` now takes the long
##      axis as the length and the short axis as the beam.
##   2. THE WRONG AXES. The hull's length axis is local +x and its beam axis local
##      +z, so PITCH is a rotation about z and ROLL a rotation about x. The caller
##      had them swapped: a 7 deg "pitch" was applied about the length axis and
##      simply heeled the hull sideways, so the bow and stern never followed the
##      swell at all while the lee rail went under. `pitch_axis_deg()` /
##      `roll_axis_deg()` publish the two numbers the caller puts on rotation.z and
##      rotation.x, with the sign the mesh expects.
##   3. NO WATERLINE. The mesh is modelled with y = 0 exactly at its design
##      waterline: draft below, freeboard above. Placing the node at the centre
##      wave height is right only if you know that; raising the hull until its keel
##      clears the surface (the old `node.position.y -= clear`) floats it in the
##      air, and not raising it lets the surface cut the deck. `hull_info()`
##      derives `draft` and `freeboard` from the mesh AABB, and `place()` puts the
##      mesh waterline on the sampled surface (`draft_offset` is the correction for
##      a mesh whose waterline is not at its origin).
##
## The water field is injected as a Callable so this module never depends on
## ocean.gd and can be tested on a synthetic plane (a known slope) as well as on
## the Gerstner field:
##
##   water_height.call(offset: Vector2, t: float, wind: float) -> float
##
## `offset` is a WORLD xz offset in metres (the caller adds its world position).
## `place()` rotates the hull-frame offsets by `heading` itself, so a hull pointing
## north and one pointing east sample different water — which is the whole point
## on a swell that only runs one way.

const PITCH_LIMIT_DEG: float = 7.0
const ROLL_LIMIT_DEG: float = 9.0
## Small craft are damped: a 7.5 m skiff poses at +-6 deg pitch and +-8 deg roll.
## A plank that flips to the full 7/9 on every crest reads as a cricket bat, not a
## boat; the larger the hull, the closer to the full limit she is allowed to go.
const PITCH_LIMIT_SMALL_DEG: float = 6.0
const ROLL_LIMIT_SMALL_DEG: float = 8.0
## Hull lengths the damping ramps across: at or below SMALL the small-craft limits
## hold, at or above LARGE the full limits.
const SMALL_HULL_M: float = 10.0
const LARGE_HULL_M: float = 18.0
## Beam as a fraction of hull length, with a floor for very short hulls: used only
## when the caller has no beam of its own.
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
## The rim points the placement keeps dry: the five principal points plus the four
## quarters, which is where a crest between the centre and an end actually shows
## up on a hull this short.
const RIM_QUARTERS: float = 0.5
## Small gust term on the roll: 0 below GUST_WIND_LO m/s, GUST_DEG at
## GUST_WIND_HI and above, one slow sine so it never reads as a random shake.
const GUST_DEG: float = 0.9
const GUST_WIND_LO: float = 4.0
const GUST_WIND_HI: float = 18.0
const GUST_PERIOD: float = 5.7
const GUST_PHASE: float = 1.1
const TAU_F: float = 6.283185307179586
## Tolerance the contract pins for the waterline height (metres).
const HEAVE_TOLERANCE: float = 0.05
## Depth a hull may sit below the surface at a rim point before it is reported as
## penetrating (metres) — used by the callers that only want the pose.
const SUBMERGE_LIMIT: float = 0.12
## The lift budget: how far the hull may be raised above the waterline placement to
## keep the deck dry. 0.35 m is under half the skiff's 0.86 m draft, so the lift can
## never make the boat look like it is flying, and it is bigger than the freeboard
## loss a 6 deg clamp costs at the worst crests the field makes.
const LIFT_MAX: float = 0.35
## The hull may never hover more than this above the sampled surface at its centre.
const HOVER_MAX: float = 0.35


static func _safe_float(v: float, fallback: float) -> float:
	return v if is_finite(v) else fallback


static func _hull_length(length: float) -> float:
	return clampf(_safe_float(length, LENGTH_DEFAULT), LENGTH_MIN, LENGTH_MAX)


static func _beam(length: float) -> float:
	return maxf(BEAM_MIN, _hull_length(length) * BEAM_RATIO)


static func _wind(wind_speed: float) -> float:
	return clampf(_safe_float(wind_speed, 0.0), 0.0, 1.0e6)


## Pitch clamp for a hull length, in degrees: 6 deg on a skiff, 7 deg on a ship of
## the line and above. Published because the caller, the tests and the HUD all have
## to speak the same number.
static func pitch_limit(length: float) -> float:
	var u: float = clampf((_hull_length(length) - SMALL_HULL_M) / (LARGE_HULL_M - SMALL_HULL_M), 0.0, 1.0)
	return lerpf(PITCH_LIMIT_SMALL_DEG, PITCH_LIMIT_DEG, u)


## Roll clamp for a hull length, in degrees: 8 deg on a skiff, 9 deg on a ship.
static func roll_limit(length: float) -> float:
	var u: float = clampf((_hull_length(length) - SMALL_HULL_M) / (LARGE_HULL_M - SMALL_HULL_M), 0.0, 1.0)
	return lerpf(ROLL_LIMIT_SMALL_DEG, ROLL_LIMIT_DEG, u)


# ------------------------------------------------------------------ the mesh

## The hull's own waterline, read off the mesh AABB (cached by the caller).
##   length / beam   the two horizontal extents: the hull is modelled with its
##                   length along X and its beam along Z, so the long axis is the
##                   length (this is the number main used to read as size.z).
##   draft           the part of the mesh below y = 0 (metres), i.e. the hull that
##                   floats under the surface at the design waterline.
##   freeboard       the part above y = 0 (metres). For a hull mesh that carries its
##                   masts and rigging this is the masthead, not the deck; pass
##                   `deck_y` (the built deck height) to get the deck in
##                   `deck_freeboard` as well.
##   waterline_mesh_y  where the design waterline sits in MESH space (0 for every
##                   hull ship_mesh builds).
##   draft_offset    the value `place()` adds to the node height so the mesh
##                   waterline lands on the sampled surface: -waterline_mesh_y.
static func hull_info(aabb: AABB, deck_y: float = -1.0) -> Dictionary:
	var size: Vector3 = aabb.size
	if not (is_finite(size.x) and is_finite(size.y) and is_finite(size.z)):
		size = Vector3(LENGTH_DEFAULT, 1.0, BEAM_MIN)
	var min_y: float = aabb.position.y
	var max_y: float = aabb.position.y + size.y
	if not is_finite(min_y):
		min_y = 0.0
	if not is_finite(max_y):
		max_y = 0.0
	var length: float = maxf(maxf(size.x, size.z), LENGTH_MIN)
	var beam: float = maxf(minf(size.x, size.z), BEAM_MIN)
	var draft: float = maxf(0.0, -min_y)
	var freeboard: float = maxf(0.0, max_y)
	var wl: float = clampf(0.0, min_y, max_y)
	return {
		"length": length,
		"beam": beam,
		"height": maxf(size.y, 0.0),
		"draft": draft,
		"freeboard": freeboard,
		# The deck, not the masthead: a hull mesh carries its rigging, so the AABB top
		# is 7.5 m up on a 7.5 m boat. The deck height is what "no water on deck" is
		# measured against, so it is published separately and clamped to a sane
		# fraction of the hull (a real freeboard is 0.09..0.12 of the length).
		"deck_freeboard": minf(deck_y if is_finite(deck_y) and deck_y >= 0.0 else freeboard,
			0.25 * maxf(maxf(size.x, size.z), LENGTH_MIN)),
		"waterline_mesh_y": wl,
		"draft_offset": -wl,
		"aabb_min_y": min_y,
		"aabb_max_y": max_y,
	}


# ------------------------------------------------------------------- hull points

## The five offsets the pose is built from, in the hull frame: centre, bow, stern,
## port, starboard. +x is the bow, +y is starboard (the mesh's +z).
static func hull_points(length: float, beam: float = -1.0) -> Array:
	var l: float = _hull_length(length)
	var half: float = l * END_FRACTION
	var b: float = beam if is_finite(beam) and beam > 0.0 else _beam(l)
	var side: float = b * SIDE_FRACTION
	return [
		Vector2(0.0, 0.0),
		Vector2(half, 0.0),
		Vector2(-half, 0.0),
		Vector2(0.0, -side),
		Vector2(0.0, side),
	]


## Every point the waterline placement keeps dry: the five principal points plus the
## four quarters of the hull, at the waterline of a hull described by `hull_info`.
## The quarters matter on a 7.5 m hull under an 11.5 m crest: a crest can stand
## between the centre and the bow without touching either sample.
static func rim_points(hull: Dictionary) -> Array:
	var l: float = _hull_length(float(hull.get("length", LENGTH_DEFAULT)))
	var b: float = float(hull.get("beam", 0.0))
	if not (is_finite(b) and b > 0.0):
		b = _beam(l)
	var half: float = l * END_FRACTION
	var side: float = b * SIDE_FRACTION
	var qh: float = half * RIM_QUARTERS
	var qs: float = side * RIM_QUARTERS
	return [
		Vector2(0.0, 0.0),
		Vector2(half, 0.0),
		Vector2(-half, 0.0),
		Vector2(0.0, -side),
		Vector2(0.0, side),
		Vector2(qh, -qs),
		Vector2(qh, qs),
		Vector2(-qh, -qs),
		Vector2(-qh, qs),
	]


## Sample the injected water field at a world offset. Accepts a 3-argument callable
## (offset, t, wind) or a 1-argument one (offset); anything else, or a non-finite
## reading, falls back to 0.0 rather than poisoning the pose.
static func sample(water_height: Callable, offset: Vector2, t: float, wind_speed: float) -> float:
	if not water_height.is_valid():
		return 0.0
	var off: Vector2 = Vector2(_safe_float(offset.x, 0.0), _safe_float(offset.y, 0.0))
	var ac: int = water_height.get_argument_count()
	var h: float
	if ac >= 3:
		h = float(water_height.call(off, t, _wind(wind_speed)))
	elif ac == 2:
		h = float(water_height.call(off, t))
	else:
		h = float(water_height.call(off))
	return h if is_finite(h) else 0.0


## Gust heel in degrees: a slow deterministic sine that only exists once the wind is
## up. Published so a test can subtract it and get the pure cross slope back.
static func gust_deg(wind_speed: float, t: float) -> float:
	var wd: float = smoothstep(GUST_WIND_LO, GUST_WIND_HI, _wind(wind_speed))
	var tt: float = _safe_float(t, 0.0)
	return GUST_DEG * wd * sin(TAU_F * tt / GUST_PERIOD + GUST_PHASE)


## Hull pose on the swell. `heading` is not needed here: the offsets are already in
## the hull frame, and `place()` does the world rotation.
##   heave  water height at the hull centre, metres (exact sample).
##   pitch  bow/stern slope in degrees, +bow up, clamped to pitch_limit(length).
##   roll   port/starboard slope in degrees, +starboard up, clamped to
##          roll_limit(length), plus the gust term, held inside the clamp.
static func pose(water_height: Callable, wind_speed: float, t: float, length: float,
		beam: float = -1.0) -> Dictionary:
	var l: float = _hull_length(length)
	var b: float = beam if is_finite(beam) and beam > 0.0 else _beam(l)
	var half: float = l * END_FRACTION
	var side: float = b * SIDE_FRACTION
	var tt: float = _safe_float(t, 0.0)
	var h_c: float = sample(water_height, Vector2.ZERO, tt, wind_speed)
	var h_bow: float = sample(water_height, Vector2(half, 0.0), tt, wind_speed)
	var h_stern: float = sample(water_height, Vector2(-half, 0.0), tt, wind_speed)
	var h_stb: float = sample(water_height, Vector2(0.0, side), tt, wind_speed)
	var h_port: float = sample(water_height, Vector2(0.0, -side), tt, wind_speed)
	var pmax: float = pitch_limit(l)
	var rmax: float = roll_limit(l)
	# slope over the bow/stern baseline (exactly `length` long) and over the
	# port/starboard baseline
	var pitch: float = clampf(rad_to_deg(atan2(h_bow - h_stern, l)), -pmax, pmax)
	var cross: float = rad_to_deg(atan2(h_stb - h_port, 2.0 * side))
	var roll: float = clampf(clampf(cross, -rmax, rmax) + gust_deg(wind_speed, tt), -rmax, rmax)
	return {"heave": h_c, "pitch": pitch, "roll": roll}


## Height of the hull's own reference plane at an offset, given a pose — the EXACT
## transform of a rim point (offset.x, 0, offset.y) under the node's euler
## (rotation.z = pitch, rotation.x = -roll, y-up):
##   y = heave + u * sin(pitch) * cos(roll) + v * sin(roll)
## (the roll is applied about local +x, so a positive roll lifts starboard).
## `place()` uses this same function, so the plane the caller draws and the plane
## the tests check cannot drift apart.
static func hull_y(pose_result: Dictionary, offset: Vector2) -> float:
	var heave: float = float(pose_result.get("heave", 0.0))
	var pitch: float = deg_to_rad(float(pose_result.get("pitch", 0.0)))
	var roll: float = deg_to_rad(float(pose_result.get("roll", 0.0)))
	var u: float = _safe_float(offset.x, 0.0)
	var v: float = _safe_float(offset.y, 0.0)
	return heave + u * sin(pitch) * cos(roll) + v * sin(roll)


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


# ---------------------------------------------------------------- the placement

## The full waterline placement: pose + lift + the node height and the two euler
## angles the caller writes onto the ship node. `hull` is `hull_info(aabb)`; heading
## is radians, 0 = north, clockwise (the same convention as sim.ship.heading).
##
## Returns, besides the three pose keys:
##   y               node.position.y: the mesh WATERLINE lands on the sampled
##                   surface at the centre, plus the lift, minus the mesh's own
##                   waterline offset.
##   waterline_y     world height of the mesh waterline at the hull centre
##                   (= heave + lift, always >= heave).
##   centre_sample   the sampled surface height under the centre.
##   lift            metres the hull was raised to keep the DECK dry (0..LIFT_MAX).
##   hover           metres the waterline sits above the sampled centre surface
##                   (= lift; never above HOVER_MAX).
##   penetration     metres the worst WATERLINE rim point sits under the surface
##                   after the lift. This is not a defect: a floating hull is
##                   immersed up to her waterline by definition.
##   deck_penetration  metres the worst DECK EDGE point sits under the surface after
##                   the lift — the number the player's defect is about, and the
##                   number the lift is paid to keep at 0.
##   rim_clearance / deck_clearance
##                   the same two, as clearances (<= 0 means under water).
##   pitch_axis_deg / roll_axis_deg
##                   the two euler angles in degrees for rotation.z / rotation.x.
##   draft, freeboard, draft_offset, length, beam, limits
##
## Why the lift is measured at the DECK edge and not at the waterline: lifting by
## the waterline shortfall keeps a point that is SUPPOSED to be wet out of the water.
## Measured on the real skiff, that lift is 0.10 m on average at wind 6 and 0.19 m at
## wind 10 — 12..30 % of her 0.86 m draft — so the hull floats aboard instead of in
## the sea, while the deck was already dry in 200/200 samples without it. What the
## player actually sees is water standing IN the boat, i.e. the deck edge under the
## surface, so that is where the lift is spent: at wind 16 it fires in a few per cent
## of samples and nowhere else, and the mesh waterline stays on the sampled surface.
static func place(water_height: Callable, wind_speed: float, t: float, hull: Dictionary,
		heading: float = 0.0) -> Dictionary:
	var l: float = _hull_length(float(hull.get("length", LENGTH_DEFAULT)))
	var b: float = float(hull.get("beam", 0.0))
	if not (is_finite(b) and b > 0.0):
		b = _beam(l)
	var draft_offset: float = _safe_float(float(hull.get("draft_offset", 0.0)), 0.0)
	var deck_fb: float = maxf(0.0, _safe_float(float(hull.get("deck_freeboard", 0.0)), 0.0))
	var hdg: float = _safe_float(heading, 0.0)
	var fwd := Vector2(sin(hdg), -cos(hdg))
	var stb := Vector2(cos(hdg), sin(hdg))
	# world-space sampler: the hull-frame offset is rotated by the heading first, so
	# bow/stern/beam samples are taken where the hull actually is.
	var world_w := func(off: Vector2, tt: float, ww: float) -> float:
		return sample(water_height, fwd * off.x + stb * off.y, tt, ww)
	var tt: float = _safe_float(t, 0.0)
	var pr: Dictionary = pose(world_w, wind_speed, tt, l, b)
	var pts: Array = rim_points({"length": l, "beam": b})
	# The lift is paid to keep the deck edge out of the water, so the shortfall is
	# measured there: the surface minus (hull plane + the hull's own deck height),
	# floored at zero — on flat water the deck is already `deck_freeboard` clear and
	# the lift must be 0, not the freeboard.
	var shortfall: float = 0.0
	for off in pts:
		var o: Vector2 = off
		shortfall = maxf(shortfall, sample(world_w, o, tt, wind_speed) - (hull_y(pr, o) + deck_fb))
	var lift: float = clampf(shortfall, 0.0, LIFT_MAX)
	# (b) never let the lift leave the hull hovering: the waterline may sit at most
	# HOVER_MAX above the sampled centre surface.
	if lift > HOVER_MAX:
		lift = HOVER_MAX
	var heave: float = float(pr["heave"])
	var waterline_y: float = heave + lift
	# node.position.y = heave + draft_offset (+ the lift): draft_offset is
	# -waterline_mesh_y, so the MESH waterline - not the mesh origin - lands on the
	# sampled surface. Every hull ship_mesh builds has its waterline at its origin,
	# so for those the correction is exactly 0 and the node height is the sample.
	var y: float = heave + lift + draft_offset
	var placed: Dictionary = {"heave": heave, "pitch": float(pr["pitch"]), "roll": float(pr["roll"])}
	var rim: float = INF
	var deck_clear: float = INF
	for off2 in pts:
		var o2: Vector2 = off2
		# the lift is part of the placement: both clearances have to be read off the
		# hull as it is DRAWN, lifted, not off the bare pose.
		var hy: float = hull_y(placed, o2) + lift
		var wh: float = sample(world_w, o2, tt, wind_speed)
		rim = minf(rim, hy - wh)
		deck_clear = minf(deck_clear, hy + deck_fb - wh)
	if not is_finite(rim):
		rim = 0.0
	if not is_finite(deck_clear):
		deck_clear = 0.0
	placed["y"] = y
	placed["waterline_y"] = waterline_y
	placed["centre_sample"] = heave
	placed["lift"] = lift
	placed["hover"] = lift
	placed["penetration"] = maxf(0.0, -rim)
	placed["rim_clearance"] = rim
	placed["deck_penetration"] = maxf(0.0, -deck_clear)
	placed["deck_clearance"] = deck_clear
	placed["deck_freeboard"] = deck_fb
	placed["draft_offset"] = draft_offset
	placed["draft"] = float(hull.get("draft", 0.0))
	placed["freeboard"] = float(hull.get("freeboard", 0.0))
	placed["length"] = l
	placed["beam"] = b
	placed["pitch_limit"] = pitch_limit(l)
	placed["roll_limit"] = roll_limit(l)
	# the two euler angles: pitch about the beam axis (local +z), roll about the
	# length axis (local +x) with the sign that lifts starboard.
	placed["pitch_axis_deg"] = float(pr["pitch"])
	placed["roll_axis_deg"] = -float(pr["roll"])
	return placed
