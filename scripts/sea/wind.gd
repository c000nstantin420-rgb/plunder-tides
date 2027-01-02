extends RefCounted
## WindSys — seeded wind field, sea currents and the sailing model (contract round 12).
##
## Pure leaf module: extends RefCounted, no autoloads, no class_name, no prints, no scene.
## Everything derives from the seed given to _init(); the value noise below is a hand-rolled
## integer-lattice noise with quintic interpolation, so results are bit-identical on every
## machine and need no FastNoiseLite instance.
##
## Conventions
##   * positions are metres, speeds m/s, angles radians unless the name says _deg;
##   * heading 0 = north, clockwise, hull vector Vector2(sin(h), -cos(h));
##   * field(...).dir is the direction the wind BLOWS TOWARD, field(...).deg is the compass
##     bearing the wind COMES FROM (so deg = bearing of -dir);
##   * point_of_sail / tack_cost / leeway_angle measure the angle to the wind's ORIGIN, so a
##     ship pointing downwind is "running" and one pointing straight into the wind is
##     "in_irons" — wind_dir stays the vector the wind blows toward;
##   * t is the game clock. The contract periods are expressed in units of t: 24 for the
##     diurnal swing (one day when t is game hours) and 4..9 for the gusts. Pass t in seconds
##     when you want to watch individual gusts at real-time speed.
##
## Regions: the world is split into 768 m cells, the same size WorldGen uses for one region
## (3 x 256 m chunks), so a region base can be selected from a bare position without loading
## world_gen. Each cell gets a trade-wind base from the hash of its region string; adjacent
## cells are blended smoothly so there is no seam at a region border. Pass
## set_region_namer(Callable) — func(Vector2) -> String, or one returning WorldGen's region
## Dictionary — to hash the real region name ("Moon Channel") instead of the synthetic id.

const REGION_SIZE := 768.0
const WIND_GRID := 900.0
const WIND_COARSE_GRID := 2600.0
const SPEED_GRID := 640.0
const DIURNAL_PERIOD := 24.0
const DIURNAL_SWING := 12.0
const GUST_PERIODS := [4.7, 6.9, 8.3]
const GUST_GAIN := 0.35
const TIDE_PERIOD := 6.0
const TIDE_MAX := 0.6
const COASTAL_MAX := 1.6
const CURRENT_MAX := 2.2
const CURRENT_FLOOR := 0.2
const SHORE_REACH := 135.0
const SHORE_PROBE_R := 90.0
const COAST_SIGN_GRID := 4200.0
const TACK_LOSS := 0.77
const IRONS_DEG := 32.0
const CLOSE_DEG := 62.0
const BEAM_DEG := 105.0
const BROAD_DEG := 150.0
const ANG_EPS := 0.0001
const SPEED_MIN := 0.0
const SPEED_MAX := 22.0

const COMPASS_16 := [
	"N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
	"S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"
]

# Fixed rotation applied before latticing, so no octave lines up with the world axes.
const NOISE_ROT_COS := 0.8191520442889918   # cos(0.61)
const NOISE_ROT_SIN := 0.5735764363510460   # sin(0.61)

# Noise salt slots (index into _salts, which is derived from the seed).
const S_CELL_ANGLE := 1
const S_CELL_SPEED := 2
const S_DIR_COARSE := 3
const S_DIR := 4
const S_SPEED := 5
const S_GUST1 := 6
const S_GUST2 := 7
const S_GUST3 := 8
const S_DIURNAL := 9
const S_GYRE_A := 10
const S_GYRE_B := 11
const S_GYRE_M := 12
const S_SET := 13
const S_TIDE_DIR := 14
const S_TIDE_PHASE := 15
const S_COAST_SIGN := 16

var seed_value: int = 0

var _salts: Array = []
var _land_probe: Callable = Callable()
var _region_namer: Callable = Callable()
var _cell_cache: Dictionary = {}


func _init(p_seed: int = 0) -> void:
	seed_value = p_seed
	_salts = []
	for k in range(24):
		_salts.append(_str_hash("%d#%d" % [p_seed, k]))


# ----------------------------------------------------------------------------- public hooks

## Ground truth for "is there land here". The Callable must accept a Vector2 and return a
## bool (a float > 0 is also accepted). Pass Callable() to drop back to open-water gyre.
func set_land_probe(probe: Callable) -> void:
	_land_probe = probe


## Optional: map a position to its region label. Give it either func(Vector2) -> String or
## func(Vector2) -> Dictionary with a "name" key (WorldGen.region has that shape).
func set_region_namer(namer: Callable) -> void:
	_region_namer = namer
	_cell_cache.clear()


## Region label used for the wind base, exposed so callers can match it to a chart label.
func region_id(pos: Vector2) -> String:
	return _region_label(_region_cell(_safe_pos(pos)))


# ----------------------------------------------------------------------------------- wind

## Wind sample. Returns
##   {"dir": Vector2 unit (blows toward), "speed": float m/s 0..22, "gust": float 0..1,
##    "deg": float compass bearing the wind comes FROM, "name": String 16-point compass}
func field(pos: Vector2, t: float) -> Dictionary:
	var p: Vector2 = _safe_pos(pos)
	var tt: float = t if is_finite(t) else 0.0
	var base: Dictionary = _region_base(p)
	var from_deg: float = float(base["angle"])
	# Noise (+-23) plus diurnal swing (+-12) keeps the trade wind inside +-35 deg of its base.
	var off: float = _value_noise(p.x, p.y, WIND_COARSE_GRID, _salts[S_DIR_COARSE]) * 4.0
	off += _value_noise(p.x, p.y, WIND_GRID, _salts[S_DIR]) * 19.0
	off += sin(TAU * tt / DIURNAL_PERIOD + _diurnal_phase()) * DIURNAL_SWING
	from_deg += clampf(off, -35.0, 35.0)
	from_deg = fposmod(from_deg, 360.0)
	var rad: float = deg_to_rad(from_deg)
	var dir := Vector2(-sin(rad), cos(rad))
	var speed: float = float(base["speed"])
	speed += _value_noise(p.x, p.y, SPEED_GRID, _salts[S_SPEED]) * 1.5
	speed = clampf(speed, 2.0, 19.0)
	var gust: float = gust_at(p, tt)
	speed = clampf(speed * (1.0 + GUST_GAIN * gust), SPEED_MIN, SPEED_MAX)
	return {
		"dir": dir,
		"speed": speed,
		"gust": gust,
		"deg": from_deg,
		"name": compass_name(from_deg)
	}


## Gust envelope at a point: three smooth waves (4.7 / 6.9 / 8.3 t-units) with position
## dependent phase, clamped to 0..1. Constant in position over short distances, so the
## spatial gradient of the wind stays inside the 40 m smoothness budget.
func gust_at(pos: Vector2, t: float) -> float:
	var p: Vector2 = _safe_pos(pos)
	var tt: float = t if is_finite(t) else 0.0
	var ph1: float = _value_noise(p.x, p.y, 1700.0, _salts[S_GUST1]) * 3.0
	var ph2: float = _value_noise(p.x, p.y, 1300.0, _salts[S_GUST2]) * 2.2
	var ph3: float = _value_noise(p.x, p.y, 2100.0, _salts[S_GUST3]) * 1.6
	var g: float = 0.5
	g += 0.29 * sin(TAU * tt / GUST_PERIODS[0] + ph1)
	g += 0.14 * sin(TAU * tt / GUST_PERIODS[1] + ph2)
	g += 0.07 * sin(TAU * tt / GUST_PERIODS[2] + ph3)
	return clampf(g, 0.0, 1.0)


# -------------------------------------------------------------------------------- current

## Surface drift in m/s. Open water is a slow gyre (0.2..1.2), near a shore the flow turns
## tangent to the coast (up to 1.6), and the tide swings +-0.6 on a 6 t-unit cycle along the
## coast when a shore is present, else along a seeded basin axis. Never exactly zero, never
## NaN: degenerate input returns Vector2.ZERO.
func current(pos: Vector2, t: float) -> Vector2:
	if not is_finite(pos.x) or not is_finite(pos.y) or not is_finite(t):
		return Vector2.ZERO
	var p: Vector2 = pos
	var gyre: Vector2 = _gyre(p)
	var flow: Vector2 = gyre
	var basin_tide: Vector2 = _tide_dir()
	var tide_dir: Vector2 = basin_tide
	var tide_scalar: float = TIDE_MAX * sin(TAU * t / TIDE_PERIOD + _tide_phase())
	var shore: Dictionary = _shore(p)
	if not shore.is_empty():
		var w: float = float(shore["weight"])
		var tang: Vector2 = shore["tangent"]
		flow = gyre.lerp(tang * COASTAL_MAX * w, w)
		tide_dir = basin_tide.lerp(tang, w)
	var tide: Vector2 = tide_dir * tide_scalar
	var out: Vector2 = flow + tide
	if out.length() > CURRENT_MAX:
		out = out.normalized() * CURRENT_MAX
	# Open water must always push: cancel-out between gyre and tide is lifted to a floor.
	if out.length() < CURRENT_FLOOR:
		var s: Vector2 = _set_dir(p)
		if out.length() < 0.001:
			out = s * CURRENT_FLOOR
		else:
			out = out.normalized().lerp(s, 0.5).normalized() * CURRENT_FLOOR
	return out


# ------------------------------------------------------------------------------- sailing

## Point of sail for a heading (radians, 0 = north, clockwise) against the vector the wind
## blows toward. Boundaries are inclusive on the lower band: 32.0 -> in_irons, 32.1 ->
## close_hauled.
func point_of_sail(wind_dir: Vector2, heading: float) -> String:
	var ang: float = _off_wind_deg(wind_dir, heading)
	if ang < 0.0:
		return "beam_reach"
	if ang <= IRONS_DEG + ANG_EPS:
		return "in_irons"
	if ang <= CLOSE_DEG + ANG_EPS:
		return "close_hauled"
	if ang <= BEAM_DEG + ANG_EPS:
		return "beam_reach"
	if ang <= BROAD_DEG + ANG_EPS:
		return "broad_reach"
	return "running"


## Speed the sail makes good as a multiple of hull speed: point-of-sail base, scaled by the
## wind strength (clamped 0.15..1.35) and by how far the sails are let out (0..1). An unknown
## point name falls back to "running" so a bad label never stops a ship dead.
func speed_factor(wind_speed: float, point: String, sail_open: float) -> float:
	var base: float = _point_base(point)
	var ws: float = wind_speed if is_finite(wind_speed) else 0.0
	ws = clampf(ws, 0.0, 1000.0)
	var wind_f: float = clampf(ws / 10.0, 0.15, 1.35)
	var so: float = sail_open if is_finite(sail_open) else 0.0
	so = clampf(so, 0.0, 1.0)
	return base * wind_f * so


## Speed lost crossing the wind: 0.77 m/s (1.5 kn) when the new heading lies within 32 deg of
## the wind's origin, else 0.0. No cost when the heading does not change. The contract names
## the unit "radians of speed loss" but fixes the value in m/s; this returns the m/s figure.
func tack_cost(current_heading: float, new_heading: float, wind_dir: Vector2) -> float:
	if _angle_delta(_heading_rad(current_heading), _heading_rad(new_heading)) < 0.000001:
		return 0.0
	var ang: float = _off_wind_deg(wind_dir, new_heading)
	if ang < 0.0:
		return 0.0
	if ang <= IRONS_DEG + ANG_EPS:
		return TACK_LOSS
	return 0.0


## Sideways slide in degrees, 0..18, positive to starboard (the ship is pushed downwind, so
## the sign is the starboard component of the wind vector). Largest close-hauled and slow,
## zero running before the wind.
func leeway_angle(heading: float, wind_dir: Vector2, speed: float) -> float:
	var w: Vector2 = _unit(wind_dir)
	if w == Vector2.ZERO:
		return 0.0
	var h: float = _heading_rad(heading)
	var hv := Vector2(sin(h), -cos(h))
	var off: float = rad_to_deg(abs((-w).angle_to(hv)))
	var f_ang: float = clampf((BROAD_DEG - off) / (BROAD_DEG - CLOSE_DEG), 0.0, 1.0)
	var sp: float = speed if is_finite(speed) else 0.0
	var f_spd: float = clampf(1.0 - maxf(sp, 0.0) / 9.0, 0.15, 1.0)
	var mag: float = 18.0 * f_ang * f_spd
	var starboard := Vector2(-hv.y, hv.x)
	if w.dot(starboard) < 0.0:
		return -mag
	return mag


## 16-point compass name, wrapping for any input (negative, > 360, NaN).
func compass_name(deg: float) -> String:
	var d: float = deg if is_finite(deg) else 0.0
	d = fposmod(d, 360.0)
	var idx: int = int(round(d / 22.5)) % 16
	if idx < 0:
		idx += 16
	return COMPASS_16[idx]


# -------------------------------------------------------------------------------- internals

func _point_base(point: String) -> float:
	match point:
		"in_irons":
			return 0.10
		"close_hauled":
			return 0.62
		"beam_reach":
			return 1.00
		"broad_reach":
			return 0.92
		"running":
			return 0.74
		_:
			return 0.74


func _region_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / REGION_SIZE), floori(p.y / REGION_SIZE))


func _region_label(cell: Vector2i) -> String:
	if _region_namer.is_valid():
		var p := Vector2((float(cell.x) + 0.5) * REGION_SIZE, (float(cell.y) + 0.5) * REGION_SIZE)
		var r: Variant = _region_namer.call(p)
		if r is String and (r as String) != "":
			return r
		if r is Dictionary:
			var nm: Variant = (r as Dictionary).get("name", "")
			if nm is String and (nm as String) != "":
				return nm
	return "r_%d_%d" % [cell.x, cell.y]


## Trade-wind base for one region cell: a bearing in 100..115 deg (the trades' quadrant) and
## a base speed in 8.4..12.6 m/s, both hashed from the region string plus the seed.
func _cell_base(cell: Vector2i) -> Dictionary:
	var cached: Variant = _cell_cache.get(cell)
	if cached is Dictionary:
		return cached
	var label: String = _region_label(cell)
	var ha: int = _str_hash(label) ^ int(_salts[S_CELL_ANGLE])
	var hs: int = _str_hash("s" + label) ^ int(_salts[S_CELL_SPEED])
	var angle: float = 100.0 + 15.0 * (float(ha % 10007) / 10006.0)
	var spd: float = lerpf(8.4, 12.6, float(hs % 10007) / 10006.0)
	var d := {"angle": angle, "speed": spd}
	_cell_cache[cell] = d
	return d


## Bilinear blend of the four surrounding region bases, so a cell boundary is not a seam.
func _region_base(p: Vector2) -> Dictionary:
	var gx: float = p.x / REGION_SIZE - 0.5
	var gz: float = p.y / REGION_SIZE - 0.5
	var ix: int = floori(gx)
	var iz: int = floori(gz)
	var sx: float = _quintic(gx - float(ix))
	var sz: float = _quintic(gz - float(iz))
	var acc := Vector2.ZERO
	var spd: float = 0.0
	for dz in range(2):
		for dx in range(2):
			var cell := Vector2i(ix + dx, iz + dz)
			var b: Dictionary = _cell_base(cell)
			var w: float = (sx if dx == 1 else 1.0 - sx) * (sz if dz == 1 else 1.0 - sz)
			var a: float = deg_to_rad(float(b["angle"]))
			acc += Vector2(sin(a), -cos(a)) * w
			spd += float(b["speed"]) * w
	if acc.length() < 0.000001:
		acc = Vector2(0.0, -1.0)
	var ang: float = rad_to_deg(atan2(acc.x, -acc.y))
	return {"angle": fposmod(ang, 360.0), "speed": spd}


func _diurnal_phase() -> float:
	return float(int(_salts[S_DIURNAL]) % 6283) / 1000.0


func _gyre(p: Vector2) -> Vector2:
	var nx: float = _value_noise(p.x, p.y, 1800.0, _salts[S_GYRE_A]) + 0.6
	var ny: float = _value_noise(p.x, p.y, 1800.0, _salts[S_GYRE_B])
	var v := Vector2(nx, ny)
	if v.length() < 0.000001:
		v = Vector2(1.0, 0.0)
	v = v.normalized()
	v = Vector2(-v.y, v.x)
	var f: float = 0.5 + 0.5 * _value_noise(p.x, p.y, 1400.0, _salts[S_GYRE_M])
	var gmag: float = 0.32 + 0.70 * f
	var out: Vector2 = v * gmag
	out += _set_dir(p) * 0.18
	return out


## Basin-wide drift direction: a slowly rotating field, so the "never exactly zero" floor
## has no seam at a region border.
func _set_dir(p: Vector2) -> Vector2:
	var a: float = TAU * (0.5 + 0.5 * _value_noise(p.x, p.y, 5200.0, _salts[S_SET]))
	return Vector2(cos(a), sin(a))


func _tide_dir() -> Vector2:
	var h: int = int(_salts[S_TIDE_DIR])
	var a: float = float(h % 3600) * (TAU / 3600.0)
	return Vector2(cos(a), sin(a))


func _tide_phase() -> float:
	return float(int(_salts[S_TIDE_PHASE]) % 6283) / 1000.0


func _land_at(p: Vector2) -> bool:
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


## Land gradient, distance to the shore and the coast tangent. {} when no shore is near.
func _shore(p: Vector2) -> Dictionary:
	if not _land_probe.is_valid():
		return {}
	var r: float = SHORE_PROBE_R
	var e: float = 1.0 if _land_at(p + Vector2(r, 0.0)) else 0.0
	var w0: float = 1.0 if _land_at(p - Vector2(r, 0.0)) else 0.0
	var s: float = 1.0 if _land_at(p + Vector2(0.0, r)) else 0.0
	var n: float = 1.0 if _land_at(p - Vector2(0.0, r)) else 0.0
	var g := Vector2(e - w0, s - n)
	if g.length() < 0.001:
		return {}
	var to_land: Vector2 = g.normalized()
	var dist: float = _shore_distance(p, to_land)
	var w: float = clampf(1.0 - dist / SHORE_REACH, 0.0, 1.0)
	if w <= 0.0:
		return {}
	# Handedness comes from a very low frequency field, so the current ramps through zero
	# at a slack line instead of snapping 180 deg wherever the ambient gyre turns.
	var tang := Vector2(-to_land.y, to_land.x)
	var sgn: float = clampf(_value_noise(p.x, p.y, COAST_SIGN_GRID, _salts[S_COAST_SIGN]) * 3.0, -1.0, 1.0)
	tang *= sgn
	return {"tangent": tang, "weight": w, "to_land": to_land, "distance": dist}


func _shore_distance(p: Vector2, dir: Vector2) -> float:
	if _land_at(p):
		return 0.0
	var lo: float = 0.0
	var hi: float = SHORE_REACH
	if not _land_at(p + dir * hi):
		return hi
	for i in range(8):
		var mid: float = 0.5 * (lo + hi)
		if _land_at(p + dir * mid):
			hi = mid
		else:
			lo = mid
	return hi


## Angle between a heading and the wind's origin in degrees, 0..180; -1 when wind_dir is
## unusable (zero or not finite).
func _off_wind_deg(wind_dir: Vector2, heading: float) -> float:
	var w: Vector2 = _unit(wind_dir)
	if w == Vector2.ZERO:
		return -1.0
	var hv := Vector2(sin(_heading_rad(heading)), -cos(_heading_rad(heading)))
	return rad_to_deg(abs((-w).angle_to(hv)))


func _heading_rad(h: float) -> float:
	if not is_finite(h):
		return 0.0
	return fposmod(h, TAU)


func _angle_delta(a: float, b: float) -> float:
	var d: float = fposmod(a - b, TAU)
	return absf(d if d <= PI else d - TAU)


func _unit(v: Vector2) -> Vector2:
	if not is_finite(v.x) or not is_finite(v.y):
		return Vector2.ZERO
	if v.length() < 0.000000001:
		return Vector2.ZERO
	return v.normalized()


func _safe_pos(p: Vector2) -> Vector2:
	var x: float = p.x if is_finite(p.x) else 0.0
	var z: float = p.y if is_finite(p.y) else 0.0
	return Vector2(x, z)


func _quintic(t: float) -> float:
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


## Value noise in -1..1 on a lattice of `grid` metres, quintic interpolation, rotated a
## fixed angle so no octave is axis aligned. Deterministic from the integer hash alone.
func _value_noise(x: float, z: float, grid: float, salt: int) -> float:
	var rx: float = x * NOISE_ROT_COS - z * NOISE_ROT_SIN
	var rz: float = x * NOISE_ROT_SIN + z * NOISE_ROT_COS
	var gx: float = rx / grid
	var gz: float = rz / grid
	var ix: int = floori(gx)
	var iz: int = floori(gz)
	var sx: float = _quintic(gx - float(ix))
	var sz: float = _quintic(gz - float(iz))
	var v00: float = _hash01(ix, iz, salt)
	var v10: float = _hash01(ix + 1, iz, salt)
	var v01: float = _hash01(ix, iz + 1, salt)
	var v11: float = _hash01(ix + 1, iz + 1, salt)
	var a: float = lerpf(v00, v10, sx)
	var b: float = lerpf(v01, v11, sx)
	return lerpf(a, b, sz) * 2.0 - 1.0


func _hash01(ix: int, iz: int, salt: int) -> float:
	var h: int = (ix * 73856093) ^ (iz * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) & 0x7FFFFFFF
	h = (h * 1274126177) & 0x7FFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0x7FFFFFFF) / 2147483647.0


func _str_hash(s: String) -> int:
	var h: int = 5381
	for i in range(s.length()):
		h = ((h * 33) ^ s.unicode_at(i)) & 0x7FFFFFFF
	return h
