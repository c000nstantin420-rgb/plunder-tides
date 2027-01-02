extends RefCounted
## WakeModel — the ship's foam wake as pure numbers.
##
## Pure leaf module: extends RefCounted, no autoloads, no class_name, no prints, no
## nodes, no scene. Everything derives from the seed and the push history, so the same
## heading history gives the same wake on every machine.
##
## Shape
##   * the ship lays foam at her stern. Every sample (a "station") carries the stern
##     position, the heading it was laid with, the speed and the age. The newest point
##     is the live stern, so the V always closes on the hull.
##   * the churned centre lane is a ribbon on the track, LANE_BEAMS_MIN..LANE_BEAMS_MAX
##     beam widths wide (0.6..1.2), widening with age and with speed.
##   * the V is two arms. A station's arm is laid at half_angle_rad(speed) — 17..24 deg,
##     widening with speed — from THAT station's heading, so a turn bends the arms with
##     it and the foam laid before the turn is crossed by the foam laid after it.
##   * each arm is broken into 2..5 patches with gaps by a seeded cell pattern along the
##     wake: PATCH_FRACTION of every cell is foam, the rest is a gap. Patch membership is
##     frozen into the water when the foam is laid, so a gap does not slide along the
##     ribbon as the ship moves.
##   * alpha = alpha_peak(speed) * (1 - age/life)^FADE_POWER with life 9..14 s by speed;
##     exactly 0 below GATE_KN (1.5 kn), so a ship making less than that leaves nothing.
##   * foam colour is COLOUR (0.89, 0.93, 0.93): near-white but not pure white — every
##     channel stays inside COLOUR_MIN..COLOUR_MAX (0.72..0.95), the same clamp the sea's
##     own foam colour obeys.
##
## Conventions
##   * world xz metres; headings radians, 0 = north, clockwise, hull vector
##     dir(h) = (sin h, -cos h) — the same convention as scripts/sea/course.gd;
##   * speeds are m/s (the sim's unit; ShipSim stores speed in m/s). KN() converts;
##   * the mesh is built in 2D: y is 0 unless build() is handed a height sampler, which
##     is how the renderer lays the foam on Ocean.height().

const KN_MS: float = 0.514444
const KN_PER_MS: float = 1.943844

## No wake below 1.5 kn: below the gate strength() is 0 and nothing is emitted.
const GATE_KN: float = 1.5
const GATE_MS: float = GATE_KN * KN_MS
## Full strength (alpha_peak, 24 deg arms, 1.2-beam lane) at this speed and above.
const SPEED_KN_REF: float = 10.0
## The V reaches its full 24 deg half-angle at this speed (a slower ship has a narrower V).
const ANGLE_KN_REF: float = 8.0

const LIFETIME_MIN_S: float = 9.0
const LIFETIME_MAX_S: float = 14.0
const FADE_POWER: float = 1.15
const ALPHA_PEAK_MIN: float = 0.42
const ALPHA_PEAK_MAX: float = 0.98

const HALF_ANGLE_MIN_DEG: float = 17.0
const HALF_ANGLE_MAX_DEG: float = 24.0

const LANE_BEAMS_MIN: float = 0.6
const LANE_BEAMS_MAX: float = 1.2
const LANE_ALPHA_GAIN: float = 1.0

const ARM_W_MIN_M: float = 1.8
const ARM_W_MAX_M: float = 4.6
const ARM_ALPHA_GAIN: float = 1.0
## Cross-sections carry three vertices (inner edge, centre, outer edge); the edges
## are this fraction of the centre alpha, so a ribbon never shows a hard border.
const EDGE_ALPHA_GAIN: float = 0.3
## The cross-section carries a zero-alpha skirt this much wider than the foam edge, so
## the ribbon fades into the water instead of ending on a hard line.
const SKIRT_WIDEN: float = 1.4

const BEAM_DEFAULT_M: float = 3.6
const BEAM_SCALE_MIN: float = 0.6
const BEAM_SCALE_MAX: float = 1.8

const PATCHES_MIN: int = 2
const PATCHES_MAX: int = 5
## Cells per full-length wake: a wake spans PATCH_SPAN patch/gap cells, which puts the
## visible patch count inside PATCHES_MIN..PATCHES_MAX at any steady speed.
const PATCH_SPAN: float = 4.2
const PATCH_FRACTION_MIN: float = 0.74
const PATCH_FRACTION_MAX: float = 0.88
const PATCH_SHADE_MIN: float = 0.94
const PATCH_MIN_SPAN_M: float = 0.2

const SAMPLE_STEP_M: float = 0.8
const MAX_STATIONS: int = 220
## Stations between height samples in build(): the sea's height field costs ~0.15 ms a
## sample, so the foam samples every other station and interpolates between them.
const HEIGHT_STRIDE: int = 3

const COLOUR: Color = Color(0.89, 0.93, 0.93)
const COLOUR_MIN: float = 0.72
const COLOUR_MAX: float = 0.95

## Gameplay camera (camera_rig.gd): pitch 56, dist 120, fov 38, 1280x800.
const CAM_PITCH_DEG: float = 56.0
const CAM_DIST_M: float = 120.0
const CAM_FOV_DEG: float = 38.0
const CAM_HEIGHT_PX: float = 800.0
const CAM_WIDTH_PX: float = 1280.0

var _seed: int = 0
var _stations: Array = []
var _has_last: bool = false
var _last_p: Vector2 = Vector2.ZERO
var _head_p: Vector2 = Vector2.ZERO
var _head_h: float = 0.0
var _head_v: float = 0.0
var _has_head: bool = false
var _phase: float = 0.0
var _beam: float = BEAM_DEFAULT_M
var _skipped: int = 0


func _init(seed_value: int = 0) -> void:
	reset(seed_value)


# ------------------------------------------------------------------------- pure numbers

static func kn_to_ms(kn: float) -> float:
	return kn * KN_MS


static func ms_to_kn(v_ms: float) -> float:
	return v_ms * KN_PER_MS


## 0..1 wake strength for a speed in m/s. Exactly 0 below GATE_KN (1.5 kn), 1 at
## SPEED_KN_REF (10 kn) and above.
static func strength(speed_ms: float) -> float:
	if not is_finite(speed_ms):
		return 0.0
	var kn: float = speed_ms * KN_PER_MS
	if kn < GATE_KN:
		return 0.0
	return clampf((kn - GATE_KN) / (SPEED_KN_REF - GATE_KN), 0.0, 1.0)


## Foam lifetime in seconds for a speed in m/s: 9 s at the gate, 14 s at 10 kn.
static func lifetime_s(speed_ms: float) -> float:
	return LIFETIME_MIN_S + (LIFETIME_MAX_S - LIFETIME_MIN_S) * strength(speed_ms)


## Alpha of fresh foam at a speed in m/s: 0 below the gate, ALPHA_PEAK_MAX at 10 kn.
static func alpha_peak(speed_ms: float) -> float:
	var s: float = strength(speed_ms)
	if s <= 0.0:
		return 0.0
	return ALPHA_PEAK_MIN + (ALPHA_PEAK_MAX - ALPHA_PEAK_MIN) * s


## Alpha of foam of a given age (seconds) laid at a given speed (m/s): 1 at age 0,
## 0 at age = lifetime_s(speed), monotonic in between.
static func alpha_at(age_s: float, speed_ms: float) -> float:
	if not is_finite(age_s) or not is_finite(speed_ms):
		return 0.0
	var life: float = lifetime_s(speed_ms)
	var u: float = clampf(age_s / life, 0.0, 1.0)
	return alpha_peak(speed_ms) * pow(1.0 - u, FADE_POWER)


## V half-angle in radians for a speed in m/s: 17 deg at the gate, 24 deg at 8 kn.
static func half_angle_rad(speed_ms: float) -> float:
	var kn: float = GATE_KN
	if is_finite(speed_ms):
		kn = speed_ms * KN_PER_MS
	var t: float = clampf((kn - GATE_KN) / (ANGLE_KN_REF - GATE_KN), 0.0, 1.0)
	return deg_to_rad(lerpf(HALF_ANGLE_MIN_DEG, HALF_ANGLE_MAX_DEG, t))


static func half_angle_deg(speed_ms: float) -> float:
	return rad_to_deg(half_angle_rad(speed_ms))


## Churned lane width in beam widths for an age (s) and a speed (m/s): always inside
## LANE_BEAMS_MIN..LANE_BEAMS_MAX, wider with age and with speed.
static func lane_beams(age_s: float, speed_ms: float) -> float:
	var s: float = strength(speed_ms)
	var life: float = lifetime_s(speed_ms)
	var u: float = 0.0
	if is_finite(age_s) and life > 0.0:
		u = clampf(age_s / life, 0.0, 1.0)
	var f: float = clampf(0.45 * s + 0.55 * u, 0.0, 1.0)
	return lerpf(LANE_BEAMS_MIN, LANE_BEAMS_MAX, f)


static func lane_width_m(age_s: float, speed_ms: float, beam_m: float = BEAM_DEFAULT_M) -> float:
	var b: float = beam_m if (is_finite(beam_m) and beam_m > 0.1) else BEAM_DEFAULT_M
	return b * lane_beams(age_s, speed_ms)


## Width of one arm's foam band in metres: 1.0 m at birth, 3.2 m at the end of its life,
## scaled by beam / BEAM_DEFAULT_M (clamped so a sloop and a galleon stay believable).
static func arm_width_m(age_s: float, speed_ms: float, beam_m: float = BEAM_DEFAULT_M) -> float:
	var life: float = lifetime_s(speed_ms)
	var u: float = 0.0
	if is_finite(age_s) and life > 0.0:
		u = clampf(age_s / life, 0.0, 1.0)
	var b: float = beam_m if (is_finite(beam_m) and beam_m > 0.1) else BEAM_DEFAULT_M
	var bs: float = clampf(b / BEAM_DEFAULT_M, BEAM_SCALE_MIN, BEAM_SCALE_MAX)
	return lerpf(ARM_W_MIN_M, ARM_W_MAX_M, u) * bs


## Metres of wake behind the stern at the end of the life for a steady speed in m/s.
static func wake_length_m(speed_ms: float) -> float:
	return maxf(speed_ms, 0.0) * lifetime_s(speed_ms)


# ------------------------------------------------------------------------- seeded cells

## Deterministic 0..1 hash of a seed and two integers. No RNG instance, no global state.
static func hash01(seed_value: int, a: int, b: int) -> float:
	var h: int = (seed_value * 73856093) ^ (a * 19349663) ^ (b * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


## Fraction of a cell that is foam for one arm: 0.64..0.80, so a gap is always present.
static func patch_fraction(seed_value: int, side: int, cell: int) -> float:
	return lerpf(PATCH_FRACTION_MIN, PATCH_FRACTION_MAX, hash01(seed_value, side + 11, cell * 2 + 1))


## Brightness of one patch (0.94..1.0): every channel stays inside the colour clamp.
static func patch_shade(seed_value: int, side: int, cell: int) -> float:
	return lerpf(PATCH_SHADE_MIN, 1.0, hash01(seed_value, side + 29, cell * 2 + 7))


## Phase shift of one arm inside the cell grid, so the two arms do not mirror exactly.
static func side_phase_offset(seed_value: int, side: int) -> float:
	return hash01(seed_value, side + 3, 101)


## Is this stretch of wake (phase, in cells) inside a foam patch for one arm?
static func patch_on(seed_value: int, side: int, phase: float) -> bool:
	if not is_finite(phase):
		return false
	var ph: float = phase + side_phase_offset(seed_value, side)
	var cell: int = int(floor(ph))
	var x: float = ph - float(cell)
	return x < patch_fraction(seed_value, side, cell)


# ------------------------------------------------------------------------- projection

## Camera position for the gameplay rig (camera_rig.gd: +y up, +z toward the viewer).
static func camera_position(focus: Vector2, pitch_deg: float = CAM_PITCH_DEG,
		dist_m: float = CAM_DIST_M) -> Vector3:
	var p: float = deg_to_rad(pitch_deg if is_finite(pitch_deg) else CAM_PITCH_DEG)
	var d: float = dist_m if is_finite(dist_m) else CAM_DIST_M
	return Vector3(focus.x, sin(p) * d, focus.y + cos(p) * d)


## Where a world xz point lands on screen, in pixels, for the gameplay camera.
## Same camera as CameraRig._apply(): pitch about x, north up, vertical fov.
static func screen_of(pos: Vector2, focus: Vector2, pitch_deg: float = CAM_PITCH_DEG,
		dist_m: float = CAM_DIST_M, fov_deg: float = CAM_FOV_DEG,
		height_px: float = CAM_HEIGHT_PX, width_px: float = CAM_WIDTH_PX,
		y: float = 0.0) -> Vector2:
	var pitch: float = deg_to_rad(pitch_deg if is_finite(pitch_deg) else CAM_PITCH_DEG)
	var fov: float = fov_deg if is_finite(fov_deg) else CAM_FOV_DEG
	var hp: float = height_px if is_finite(height_px) else CAM_HEIGHT_PX
	var wp: float = width_px if is_finite(width_px) else CAM_WIDTH_PX
	if not (is_finite(pos.x) and is_finite(pos.y) and is_finite(focus.x) and is_finite(focus.y)) \
			or not is_finite(y):
		return Vector2(-1.0e6, -1.0e6)
	var cam: Vector3 = camera_position(focus, pitch_deg, dist_m)
	var rel: Vector3 = Vector3(pos.x, y, pos.y) - cam
	var fwd := Vector3(0.0, -sin(pitch), -cos(pitch))
	var up := Vector3(0.0, cos(pitch), -sin(pitch))
	var depth: float = rel.dot(fwd)
	if depth < 0.05:
		return Vector2(-1.0e6, -1.0e6)
	var focal: float = (hp * 0.5) / tan(deg_to_rad(fov) * 0.5)
	return Vector2(wp * 0.5 + focal * rel.x / depth, hp * 0.5 - focal * rel.dot(up) / depth)


# ------------------------------------------------------------------------- history

func reset(seed_value: int = -1) -> void:
	if seed_value >= 0:
		_seed = seed_value
	_stations.clear()
	_has_last = false
	_last_p = Vector2.ZERO
	_head_p = Vector2.ZERO
	_head_h = 0.0
	_head_v = 0.0
	_has_head = false
	_phase = 0.0
	_beam = BEAM_DEFAULT_M
	_skipped = 0


func seed_value() -> int:
	return _seed


## Stations refused because a value was not finite (NaN/INF safety counter).
func skipped() -> int:
	return _skipped


func alive_count() -> int:
	return _stations.size()


## Lay one sample at the stern. `heading` in radians (NAN = derive from the step),
## `beam_m` in metres (negative = keep the last beam). Returns true when a station was
## written. Anything non-finite is refused and counted, never stored.
func push(pos: Vector2, speed_ms: float, heading: float = NAN, beam_m: float = -1.0) -> bool:
	if not (is_finite(pos.x) and is_finite(pos.y)) or not is_finite(speed_ms):
		_skipped += 1
		return false
	var v: float = clampf(speed_ms, 0.0, 60.0)
	var h: float = heading
	if not is_finite(h):
		h = _heading_from(pos)
	if not is_finite(h):
		h = _head_h if _has_head else 0.0
	var b: float = beam_m
	if not (is_finite(b) and b > 0.5):
		b = _beam
	_beam = b
	_head_p = pos
	_head_h = h
	_head_v = v
	_has_head = true
	if v < GATE_MS:
		return false
	if _has_last:
		var d: float = _last_p.distance_to(pos)
		if d < SAMPLE_STEP_M:
			return false
		_phase += d * PATCH_SPAN / wake_length_m(v)
	_last_p = pos
	_has_last = true
	_stations.append({
		"p": pos, "h": h, "v": v, "age": 0.0, "life": lifetime_s(v),
		"phase": _phase, "beam": b, "str": strength(v),
	})
	if _stations.size() > MAX_STATIONS:
		_stations.pop_front()
	return true


func _heading_from(pos: Vector2) -> float:
	if not _has_head:
		return NAN
	var d: Vector2 = pos - _head_p
	if d.length() < 1.0e-4:
		return NAN
	return atan2(d.x, -d.y)


## Age every station by delta seconds and drop the foam whose life is over.
## A NaN or negative delta is treated as 0.
func tick(delta: float) -> void:
	var dt: float = delta if is_finite(delta) else 0.0
	if dt <= 0.0:
		return
	var alive: Array = []
	for st in _stations:
		var d: Dictionary = st
		var age: float = float(d["age"]) + dt
		if age < float(d["life"]):
			d["age"] = age
			alive.append(d)
	_stations = alive


## Live track, oldest first: the stations plus the live stern point (which is what keeps
## the V closed on the hull between two samples).
func track() -> Array:
	var out: Array = []
	for st in _stations:
		var d: Dictionary = st
		if float(d["str"]) > 0.0:
			out.append(d)
	if _has_head and strength(_head_v) > 0.0:
		var last_p: Vector2 = _head_p
		var close: bool = false
		if out.size() > 0:
			var lp: Vector2 = (out[out.size() - 1] as Dictionary)["p"]
			close = lp.distance_to(last_p) < 1.0e-4
		if not close:
			var hp: float = _phase
			if _has_last and _head_v > 0.0:
				hp = _phase + _last_p.distance_to(_head_p) * PATCH_SPAN / wake_length_m(_head_v)
			out.append({
				"p": _head_p, "h": _head_h, "v": _head_v, "age": 0.0,
				"life": lifetime_s(_head_v), "phase": hp, "beam": _beam,
				"str": strength(_head_v),
			})
	return out


func _behind(track: Array) -> PackedFloat32Array:
	var n: int = track.size()
	var s := PackedFloat32Array()
	s.resize(n)
	if n == 0:
		return s
	s[n - 1] = 0.0
	for i in range(n - 2, -1, -1):
		var p0: Vector2 = (track[i] as Dictionary)["p"]
		var p1: Vector2 = (track[i + 1] as Dictionary)["p"]
		s[i] = s[i + 1] + p0.distance_to(p1)
	return s


static func _seg_cross(p1: Vector2, p2: Vector2, p3: Vector2, p4: Vector2) -> bool:
	var d1: Vector2 = p2 - p1
	var d2: Vector2 = p4 - p3
	var den: float = d1.x * d2.y - d1.y * d2.x
	if absf(den) < 1.0e-9:
		return false
	var t: float = ((p3.x - p1.x) * d2.y - (p3.y - p1.y) * d2.x) / den
	var u: float = ((p3.x - p1.x) * d1.y - (p3.y - p1.y) * d1.x) / den
	return t > 0.0 and t < 1.0 and u > 0.0 and u < 1.0


static func _poly_cross(a: PackedVector2Array, b: PackedVector2Array, skip: int) -> int:
	var n: int = 0
	for i in range(0, a.size() - 1):
		for j in range(0, b.size() - 1):
			if absi(i - j) <= skip:
				continue
			if _seg_cross(a[i], a[i + 1], b[j], b[j + 1]):
				n += 1
	return n


static func _poly_self(a: PackedVector2Array, skip: int) -> int:
	var n: int = 0
	for i in range(0, a.size() - 1):
		for j in range(i + skip, a.size() - 1):
			if _seg_cross(a[i], a[i + 1], a[j], a[j + 1]):
				n += 1
	return n


## How many times the wake's own foam lines cross: the port arm against the starboard
## arm, either arm against the churned lane's centreline (the track), and each arm
## against itself (the spiral a hard turn winds up). Segments fewer than `skip`
## stations apart are neighbours and are not counted. Exactly 0 on a straight run.
func crossings(skip: int = 2) -> int:
	var tr: Array = track()
	var n: int = tr.size()
	if n < 4:
		return 0
	var lane := PackedVector2Array()
	for d in tr:
		lane.append((d as Dictionary)["p"])
	var p0: PackedVector2Array = arm_centerline(0)
	var p1: PackedVector2Array = arm_centerline(1)
	var count: int = 0
	count += _poly_cross(p0, p1, skip)
	count += _poly_cross(p0, lane, skip)
	count += _poly_cross(p1, lane, skip)
	count += _poly_self(p0, skip + 2)
	count += _poly_self(p1, skip + 2)
	return count


## Centreline of one arm (0 = port, 1 = starboard) through every live station, oldest
## first, patches and gaps alike: the polyline a curvature or crossing test measures.
func arm_centerline(side: int) -> PackedVector2Array:
	var tr: Array = track()
	var n: int = tr.size()
	var out := PackedVector2Array()
	if n < 2:
		return out
	var s: PackedFloat32Array = _behind(tr)
	var sign_s: float = -1.0 if side == 0 else 1.0
	for i in n:
		var d: Dictionary = tr[i]
		var p: Vector2 = d["p"]
		var h: float = float(d["h"])
		var perp := Vector2(cos(h), sin(h))
		out.append(p + perp * (sign_s * s[i] * tan(half_angle_rad(float(d["v"])))))
	return out


# ------------------------------------------------------------------------- mesh

## One cross-section as five surface points — skirt, edge, centre, edge, skirt — with
## the edge alpha at EDGE_ALPHA_GAIN of the centre and the skirts fully transparent. The
## caller reads the base index as verts.size() before the call; the section occupies
## base..base + 4.
static func _pent(verts: PackedVector3Array, cols: PackedColorArray, e1: Vector3, c: Vector3,
		e2: Vector3, a_centre: float, a_edge: float, shade: float) -> void:
	var sh: float = shade if is_finite(shade) else 1.0
	var cr: float = clampf(COLOUR.r * sh, 0.0, 1.0)
	var cg: float = clampf(COLOUR.g * sh, 0.0, 1.0)
	var cb: float = clampf(COLOUR.b * sh, 0.0, 1.0)
	var ac: float = a_centre if is_finite(a_centre) else 0.0
	ac = clampf(ac, 0.0, 1.0)
	var ae: float = a_edge if is_finite(a_edge) else 0.0
	ae = clampf(ae, 0.0, 1.0)
	# skirt, edge, centre, edge, skirt: the outer pair is fully transparent, so the
	# ribbon dissolves into the water instead of ending on a hard edge
	verts.append(c + (e1 - c) * SKIRT_WIDEN)
	verts.append(e1)
	verts.append(c)
	verts.append(e2)
	verts.append(c + (e2 - c) * SKIRT_WIDEN)
	cols.append(Color(cr, cg, cb, 0.0))
	cols.append(Color(cr, cg, cb, ae))
	cols.append(Color(cr, cg, cb, ac))
	cols.append(Color(cr, cg, cb, ae))
	cols.append(Color(cr, cg, cb, 0.0))


## Four triangles between two cross-sections (two strips of one quad each).
static func _strip(idx: PackedInt32Array, a: int, b: int) -> void:
	for k in 4:
		idx.append(a + k); idx.append(b + k); idx.append(b + k + 1)
		idx.append(a + k); idx.append(b + k + 1); idx.append(a + k + 1)


## Fill surface[] for every station from samples at idxs, linear in between (flat past
## the last sample). `fn` may answer a Vector3 (the surface point: xz already pushed by
## the swell's crest pinch, y the height) or a float (a height, xz left alone).
static func _fill_surface(out: PackedVector3Array, src: PackedVector2Array, idxs: Array,
		fn: Callable) -> void:
	var last_i: int = -1
	var last_p: Vector3 = Vector3.ZERO
	var two_args: bool = fn.get_argument_count() >= 2
	for k in idxs.size():
		var i: int = int(idxs[k])
		# a two-argument sampler also gets the station index, so a renderer can cache
		# per-station work (the swell's crest pinch) instead of redoing it per vertex
		var rv = fn.call(src[i], i) if two_args else fn.call(src[i])
		var v: Vector3 = Vector3(src[i].x, 0.0, src[i].y)
		if rv is Vector3:
			v = rv
		elif rv is float or rv is int:
			var f: float = float(rv)
			if is_finite(f):
				v = Vector3(src[i].x, f, src[i].y)
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			v = Vector3(src[i].x, 0.0, src[i].y)
		if last_i >= 0 and i > last_i + 1:
			var span: float = float(i - last_i)
			for m in range(last_i + 1, i):
				out[m] = last_p.lerp(v, float(m - last_i) / span)
		out[i] = v
		last_i = i
		last_p = v
	if last_i >= 0:
		for m in range(last_i + 1, out.size()):
			out[m] = last_p


## Build the wake mesh. `surface_fn` (optional) is sampled once per HEIGHT_STRIDE stations
## at every vertex of every cross-section (lane centre and edges, both arm centres and
## edges) and interpolated between the samples: the sea's surface field costs ~0.1 ms a
## sample, so a rebuild stays inside a frame while the foam still rides the swell. A
## sampler may answer a Vector3 (Ocean.displaced: the point on the crest-pinched surface)
## or a float (a height).
## Returns
##   verts / colors / indices   the triangle mesh (xz + height from `surface_fn`, or y = 0)
##   lane_stations, lane_quads  the churned centre lane (one segment per station pair)
##   arm_quads                  [port, starboard] segments actually drawn (4 tris each)
##   arm_patches                [port, starboard] runs of foam: {i0, i1, near_m, far_m, len_m}
##   arm_gaps                   [port, starboard] runs with no foam: same shape
##   arm_centers                [port, starboard] arm centrelines through the live stations
##   s_behind                   metres of track between each station and the live stern
##   station_count, max_age, max_alpha
func build(surface_fn: Callable = Callable()) -> Dictionary:
	var tr: Array = track()
	var n: int = tr.size()
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var arm_patches: Array = [[], []]
	var arm_gaps: Array = [[], []]
	var arm_quads: Array = [0, 0]
	var arm_centers: Array = [PackedVector2Array(), PackedVector2Array()]
	var out := {
		"verts": verts, "colors": cols, "indices": idx,
		"lane_stations": 0, "lane_quads": 0,
		"arm_quads": arm_quads, "arm_patches": arm_patches, "arm_gaps": arm_gaps,
		"arm_centers": arm_centers,
		"s_behind": PackedFloat32Array(),
		"station_count": n, "max_age": 0.0, "max_alpha": 0.0,
	}
	if n < 2:
		return out
	# --- one flat pass over the stations: no dictionary lookups inside the loops
	var pos := PackedVector2Array()
	var perp := PackedVector2Array()
	var spd := PackedFloat32Array()
	var bm := PackedFloat32Array()
	var age := PackedFloat32Array()
	var phase := PackedFloat32Array()
	var alpha := PackedFloat32Array()
	pos.resize(n); perp.resize(n); spd.resize(n); bm.resize(n)
	age.resize(n); phase.resize(n); alpha.resize(n)
	var max_alpha: float = 0.0
	var max_age: float = 0.0
	for i in n:
		var d: Dictionary = tr[i]
		var p: Vector2 = d["p"]
		var h: float = float(d["h"])
		pos[i] = p
		perp[i] = Vector2(cos(h), sin(h))          # starboard: dir = (sin h, -cos h)
		spd[i] = float(d["v"])
		bm[i] = float(d["beam"])
		age[i] = maxf(float(d["age"]), 0.0)
		phase[i] = float(d["phase"])
		alpha[i] = alpha_at(age[i], spd[i])
		max_alpha = maxf(max_alpha, alpha[i])
		max_age = maxf(max_age, age[i])
	# --- metres of track between each station and the live stern
	var s := PackedFloat32Array()
	s.resize(n)
	s[n - 1] = 0.0
	for i in range(n - 2, -1, -1):
		s[i] = s[i + 1] + pos[i].distance_to(pos[i + 1])
	# --- the nine points of the three cross-sections, in the flat plane
	var c0 := PackedVector2Array()
	var c1 := PackedVector2Array()
	var lane_l := PackedVector2Array()
	var lane_r := PackedVector2Array()
	var a0_in := PackedVector2Array()
	var a0_out := PackedVector2Array()
	var a1_in := PackedVector2Array()
	var a1_out := PackedVector2Array()
	c0.resize(n); c1.resize(n); lane_l.resize(n); lane_r.resize(n)
	a0_in.resize(n); a0_out.resize(n); a1_in.resize(n); a1_out.resize(n)
	for i in n:
		var pv: Vector2 = perp[i]
		var off: float = s[i] * tan(half_angle_rad(spd[i]))
		c0[i] = pos[i] - pv * off
		c1[i] = pos[i] + pv * off
		var lh: float = 0.5 * lane_width_m(age[i], spd[i], bm[i])
		lane_l[i] = pos[i] - pv * lh
		lane_r[i] = pos[i] + pv * lh
		var ah: float = 0.5 * arm_width_m(age[i], spd[i], bm[i])
		a0_in[i] = c0[i] - pv * ah
		a0_out[i] = c0[i] + pv * ah
		a1_in[i] = c1[i] - pv * ah
		a1_out[i] = c1[i] + pv * ah
	# --- surface points: sample every HEIGHT_STRIDE stations, interpolate between them
	var sl := PackedVector3Array()
	var sr := PackedVector3Array()
	var sc := PackedVector3Array()
	var q0i := PackedVector3Array()
	var q0c := PackedVector3Array()
	var q0o := PackedVector3Array()
	var q1i := PackedVector3Array()
	var q1c := PackedVector3Array()
	var q1o := PackedVector3Array()
	sl.resize(n); sr.resize(n); sc.resize(n)
	q0i.resize(n); q0c.resize(n); q0o.resize(n)
	q1i.resize(n); q1c.resize(n); q1o.resize(n)
	if surface_fn.is_valid():
		var idxs: Array = []
		var i: int = 0
		while i < n:
			idxs.append(i)
			i += HEIGHT_STRIDE
		_fill_surface(sc, pos, idxs, surface_fn)
		_fill_surface(sl, lane_l, idxs, surface_fn)
		_fill_surface(sr, lane_r, idxs, surface_fn)
		_fill_surface(q0c, c0, idxs, surface_fn)
		_fill_surface(q0i, a0_in, idxs, surface_fn)
		_fill_surface(q0o, a0_out, idxs, surface_fn)
		_fill_surface(q1c, c1, idxs, surface_fn)
		_fill_surface(q1i, a1_in, idxs, surface_fn)
		_fill_surface(q1o, a1_out, idxs, surface_fn)
	else:
		for i in n:
			sc[i] = Vector3(pos[i].x, 0.0, pos[i].y)
			sl[i] = Vector3(lane_l[i].x, 0.0, lane_l[i].y)
			sr[i] = Vector3(lane_r[i].x, 0.0, lane_r[i].y)
			q0c[i] = Vector3(c0[i].x, 0.0, c0[i].y)
			q0i[i] = Vector3(a0_in[i].x, 0.0, a0_in[i].y)
			q0o[i] = Vector3(a0_out[i].x, 0.0, a0_out[i].y)
			q1c[i] = Vector3(c1[i].x, 0.0, c1[i].y)
			q1i[i] = Vector3(a1_in[i].x, 0.0, a1_in[i].y)
			q1o[i] = Vector3(a1_out[i].x, 0.0, a1_out[i].y)
	# --- churned centre lane: a continuous ribbon on the track
	var lane_i := PackedInt32Array()
	lane_i.resize(n)
	for i in n:
		var la: float = alpha[i] * LANE_ALPHA_GAIN
		lane_i[i] = verts.size()
		_pent(verts, cols, sl[i], sc[i], sr[i], la, la * EDGE_ALPHA_GAIN, 1.0)
	var lane_quads: int = n - 1
	for i in n - 1:
		_strip(idx, lane_i[i], lane_i[i + 1])
	# --- the two arms
	for side in 2:
		var off_side: float = side_phase_offset(_seed, side)
		# patch membership first, so the foam can be feathered at the ends of every run
		var on := PackedByteArray()
		on.resize(n)
		var prev_ph: float = -1.0
		for i in n:
			var ph: float = phase[i] + off_side
			var cell: int = int(floor(ph))
			var fr: float = ph - float(cell)
			on[i] = 1 if (fr < patch_fraction(_seed, side, cell)) else 0
			# every cell boundary keeps one station clear, so two patches are always
			# separated by a real gap even when the gap is narrower than a station
			var step: float = (ph - prev_ph) if prev_ph >= 0.0 else 0.0
			if step > 0.0 and (fr < step * 0.5 or fr > 1.0 - step * 0.5):
				on[i] = 0
			prev_ph = ph
		var taper := PackedFloat32Array()
		taper.resize(n)
		for i in n:
			taper[i] = 1.0
		var i: int = 0
		while i < n:
			if on[i] == 0:
				i += 1
				continue
			var j: int = i
			while j + 1 < n and on[j + 1] == 1:
				j += 1
			if j > i:
				taper[i] = 0.45
				taper[j] = 0.45
				if j - i >= 2:
					taper[i + 1] = 0.8
					taper[j - 1] = 0.8
			else:
				taper[i] = 0.6
			i = j + 1
		var ai := PackedInt32Array()
		ai.resize(n)
		var centers := PackedVector2Array()
		centers.resize(n)
		for k in n:
			centers[k] = c0[k] if side == 0 else c1[k]
			ai[k] = -1
			if on[k] == 0:
				continue
			var phk: float = phase[k] + off_side
			var cellk: int = int(floor(phk))
			var shade: float = patch_shade(_seed, side, cellk)
			var aa: float = alpha[k] * ARM_ALPHA_GAIN * taper[k]
			ai[k] = verts.size()
			if side == 0:
				_pent(verts, cols, q0i[k], q0c[k], q0o[k], aa, aa * EDGE_ALPHA_GAIN, shade)
			else:
				_pent(verts, cols, q1i[k], q1c[k], q1o[k], aa, aa * EDGE_ALPHA_GAIN, shade)
		arm_centers[side] = centers
		var quads: int = 0
		for q in n - 1:
			if ai[q] >= 0 and ai[q + 1] >= 0:
				_strip(idx, ai[q], ai[q + 1])
				quads += 1
		arm_quads[side] = quads
		# patch / gap runs along the arm
		var r: int = 0
		while r < n:
			var on_run: bool = on[r] == 1
			var r2: int = r
			while r2 + 1 < n and (on[r2 + 1] == 1) == on_run:
				r2 += 1
			var len_m: float = s[r] - s[r2]
			var entry := {"i0": r, "i1": r2, "near_m": s[r2], "far_m": s[r], "len_m": len_m}
			if on_run:
				if r2 > r and len_m >= PATCH_MIN_SPAN_M:
					arm_patches[side].append(entry)
			elif len_m >= PATCH_MIN_SPAN_M:
				arm_gaps[side].append(entry)
			r = r2 + 1
		# a hole between two patches that the run scan could not name (narrower than a
		# station) is still a gap in the mesh: record it, so the pattern along an arm is
		# always patch, gap, patch, never two patches touching
		var ps: Array = arm_patches[side]
		var holes: Array = []
		for k in range(1, ps.size()):
			var h_near: float = float(ps[k]["far_m"])
			var h_far: float = float(ps[k - 1]["near_m"])
			if h_far - h_near > 0.05:
				holes.append({"i0": int(ps[k]["i1"]), "i1": int(ps[k - 1]["i0"]),
					"near_m": h_near, "far_m": h_far, "len_m": h_far - h_near})
		if holes.size() > 0:
			# the hole is the real gap in the mesh; any run the scan named inside it is
			# a subset of it, so the hole replaces it
			var kept: Array = []
			for g in arm_gaps[side]:
				var inside: bool = false
				for h in holes:
					if float(g["near_m"]) >= float(h["near_m"]) - 0.01 \
							and float(g["far_m"]) <= float(h["far_m"]) + 0.01:
						inside = true
				if not inside:
					kept.append(g)
			for h in holes:
				kept.append(h)
			arm_gaps[side] = kept
	out["verts"] = verts
	out["colors"] = cols
	out["indices"] = idx
	out["lane_stations"] = n
	out["lane_quads"] = lane_quads
	out["s_behind"] = s
	out["max_age"] = max_age
	out["max_alpha"] = max_alpha
	return out
