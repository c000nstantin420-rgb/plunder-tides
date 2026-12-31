extends RefCounted
## Plunder Tides ocean wave field — the single source of truth for the sea surface.
##
## `scripts/render/water.gdshader` mirrors every number in here (the wave table, the
## chop table, the deep-water dispersion, the wind scale, the whitecap slope
## threshold, the shore pulse, the haze range and the palette) and
## `tests/test_ocean.gd` checks both the maths and that the shader still carries the
## same constants. Keep the two in step: change a wavelength here, change it there.
##
## Convention
##   * `pos` is the *undisplaced* world xz position in metres.
##   * The surface point is `displaced(pos, t, wind, dir)` — a 4-component Gerstner
##     swell plus a wind-aligned chop train whose vertical part is `height()` and
##     whose horizontal part is the crest pinch.
##   * `t` is the wave clock in seconds (the shader uses TIME * wave_speed unless
##     water_body.set_wave_time() drives it).
##   * `wind` is m/s at 10 m reference height; the swell amplitude scale is
##     clamp(wind / 10, 0.25, 1.6), so at wind 10 the swell sums to AMP_SUM (1.98 m)
##     and the chop adds up to CHOP_AMP_SUM on top once the wind is up.
##   * `dir` is the direction the wind blows *towards*; only the chop follows it.
##
## Why the swell is twice the height it used to be: at 1.00 m the 62 m octave read
## as a ripple under the chart camera and the wave shape never cleared a hull. The
## wave 7 table (1.10 / 0.55 / 0.24 / 0.09) gives a real 1.98 m crest at wind 10 and
## 3.17 m in a gale, with the same wavelength spacing the art plan asks for.

const TAU_F: float = 6.283185307179586
const GRAV: float = 9.81
const N_WAVES: int = 4
const WIND_REF: float = 10.0
const WIND_MIN_SCALE: float = 0.25
const WIND_MAX_SCALE: float = 1.6
## Sum of the swell amplitudes = the tallest possible swell crest in metres at
## wind 10, before the chop train.
const AMP_SUM: float = 1.98
## Crest foam starts at this fraction of the local maximum height. The slope gate
## (WHITECAP_SLOPE) is what actually decides where a whitecap appears; this only
## keeps the top of the wave from foaming through to its foot.
const CREST_THRESHOLD: float = 0.48
const CREST_FULL: float = 0.76
## Shore foam dies at this water depth (metres) and pulses with this period (seconds).
const SHORE_FOAM_DEPTH: float = 6.0
const SHORE_PULSE_PERIOD: float = 3.4
## Whitecaps are slope-gated: `slope()` below WHITECAP_SLOPE can never foam, and
## WHITECAP_SLOPE_FULL foams as hard as the patch noise allows. Tuned against the
## measured slope distribution (wind 10: median 0.12, p99 0.30; wind 16: p90 0.36).
## The ramp is deliberately narrow (0.13 wide) so a whitecap is a bright patch and
## not a haze: coverage (mask > 0.5) is 1 % at wind 10, 7 % at 13 and 15 % at 16,
## and the foam inside a cap saturates instead of just tinting the water.
const WHITECAP_SLOPE: float = 0.18
const WHITECAP_SLOPE_FULL: float = 0.31

## Large-scale phase warp. Four phase-locked Gerstner components put a crest line
## every 62 m in a perfectly regular rhythm across the whole sheet — from chart
## distance that reads as corduroy painted on the sea, and the per-fragment foam
## mask alone did not hide it. The warp displaces the sample position of every
## octave by up to WARP_AMP metres on two lattices (a 250 m cell for the broad
## drift and a 90 m cell for the shorter chop), so neighbouring crests of the
## same swell sit metres apart instead of lining up edge to edge. Constants
## mirrored in water.gdshader (`warp_field`); the hash differs there (sin-free
## for the software rasteriser), the lattice, amplitude and offsets do not.
const WARP_SCALE: float = 0.0040        # 250 m features
const WARP_SCALE_B: float = 0.0111      # 90 m features
const WARP_AMP: float = 16.0            # metres of horizontal displacement, total
const WARP_AMP_A: float = 12.5          # share of the 250 m octave
const WARP_AMP_B: float = 3.5           # share of the 90 m octave
const WARP_OFF_A: Vector2 = Vector2(11.3, 4.7)
const WARP_OFF_B: Vector2 = Vector2(63.9, -27.4)
const WARP_OFF_C: Vector2 = Vector2(-21.7, 8.9)
const WARP_OFF_D: Vector2 = Vector2(5.4, 51.2)

## Per-octave amplitude gain ("swell groups"). A fixed phase relationship between
## four fixed-amplitude octaves produces an even train of equally bright crest
## lines; real swell comes in groups — sets of tall waves with calmer water
## between them. Each octave's amplitude is scaled by a slowly varying gain in
## [1 - K/2, 1 + K/2] on its own noise offset, and AMP_NORM rescales the sum so
## the tallest possible crest is still exactly AMP_SUM (1.98 m at wind 10): the
## sea gets groups without the marker ring or the foam thresholds moving.
const AMP_MOD_SCALE: float = 0.0032     # ~312 m features
const AMP_MOD_K: float = 0.85           # peak-to-peak gain swing
const AMP_NORM: float = 1.0 / (1.0 + AMP_MOD_K * 0.5)
const AMP_MOD_OFFS: Array = [
	Vector2(3.1, 7.7), Vector2(-19.4, 5.2), Vector2(41.0, -12.3), Vector2(-7.6, -33.1)
]

## Wind-aligned chop: a short train of wind sea that only exists once the wind is
## up. `off` is the direction relative to the wind (degrees, positive = clockwise
## seen from above), `phase` staggers the three components so their crests do not
## stack at the origin. Wavelengths sit above the 3.3 m grid's Nyquist limit
## (6.6 m) so the mesh can actually carry them; shorter texture lives in the
## fragment micro-ripple normal.
## At full chop (wind >= CHOP_WIND_FULL) the train adds CHOP_AMP_SUM metres.
const CHOP_WIND_START: float = 2.0      # below this wind: flat chop, swell only
const CHOP_WIND_FULL: float = 18.0      # chop reaches full amplitude here
const CHOP_AMP_SUM: float = 0.28
const CHOP_WAVES: Array = [
	{"off": -22.0, "wavelength": 14.0, "amp": 0.14, "steep": 0.22, "phase": 0.0},
	{"off": 9.0, "wavelength": 9.5, "amp": 0.09, "steep": 0.22, "phase": 2.1},
	{"off": 38.0, "wavelength": 7.0, "amp": 0.05, "steep": 0.18, "phase": 4.3},
]

## Default wind direction (metres per second blow *towards* 20 degrees east of the
## +x axis). Only the chop reads it; the swell keeps its own four directions.
const DEFAULT_DIR: Vector2 = Vector2(0.9397, 0.3420)

## Palette and light — mirrored as uniforms with the same numbers in
## water.gdshader. Depth colour is the ramp the contract pins: deep 0.02/0.09/0.13,
## shallow 0.10/0.35/0.38.
const DEEP_COLOR: Color = Color(0.02, 0.09, 0.13)
const SHALLOW_COLOR: Color = Color(0.10, 0.35, 0.38)
const REEF_COLOR: Color = Color(0.20, 0.62, 0.58)
const SKY_COLOR: Color = Color(0.26, 0.43, 0.51)
const SUN_COLOR: Color = Color(1.00, 0.93, 0.80)
const FOAM_COLOR: Color = Color(0.78, 0.83, 0.82)
## Sun placement in degrees: azimuth clockwise from north (-z), elevation above the
## horizon. 12 / 30 is the golden-hour rig the shader shipped with (it produces
## light_dir 0.180, 0.500, -0.847 — see sun_vector()).
const SUN_AZIMUTH: float = 12.0
const SUN_ELEVATION: float = 30.0

## Horizon haze: the sea blends into this much haze at HAZE_END metres from the
## camera so the 420 m sheet never ends in a hard line. Quadratic ramp, so the
## water at the charted distances (<= 300 m) keeps its colour: 6 % haze at 320 m,
## 38 % at 380 m, full at the rim.
## Fresnel sheen on the sky colour (the shader caps the sky mix at this) and the
## flat sky bounce the sea keeps even looking straight down: a body of water is lit
## by the whole sky dome, not only at grazing angles, and at 0.0 the 0.02/0.09/0.13
## deep colour rendered as a black void under the golden-hour rig.
const FRESNEL_SHEEN: float = 0.62
const SKY_BOUNCE: float = 0.10
const HAZE_START: float = 280.0
const HAZE_END: float = 420.0
const HAZE_MAX: float = 0.75
const HAZE_COLOR: Color = Color(0.62, 0.66, 0.72)

## Directional Gerstner components, long to short. `steep` is the pinch amount:
## the horizontal displacement of a component is steep / (k * N_WAVES) metres, which
## keeps the Jacobian of the map positive (no loops) while sharpening the crests and
## flattening the troughs.
const WAVES: Array = [
	{"dir": Vector2(0.9397, 0.3420), "wavelength": 62.0, "amp": 1.10, "steep": 0.75},
	{"dir": Vector2(0.8192, -0.5736), "wavelength": 27.0, "amp": 0.55, "steep": 0.62},
	{"dir": Vector2(0.9848, 0.1736), "wavelength": 11.5, "amp": 0.24, "steep": 0.45},
	{"dir": Vector2(0.5736, 0.8192), "wavelength": 4.2, "amp": 0.09, "steep": 0.30},
]


# ------------------------------------------------------------------------- helpers

## Sanitised wind speed: NaN falls back to the reference wind, the rest is clamped to
## [0, 1e6] so an INF or a nonsense reading can never produce NaN downstream.
static func wind_value(wind: float) -> float:
	if is_nan(wind):
		return WIND_REF
	return clampf(wind, 0.0, 1.0e6)


## Amplitude multiplier for a wind speed in m/s (0.25 swell at calm, 1.6 in a gale).
static func wind_scale(wind: float) -> float:
	return clampf(wind_value(wind) / WIND_REF, WIND_MIN_SCALE, WIND_MAX_SCALE)


## Tallest possible swell crest for this wind, in metres (sum of the scaled amplitudes).
static func max_amplitude(wind: float) -> float:
	return AMP_SUM * wind_scale(wind)


## Chop amplitude scale for a wind speed in m/s: 0 below CHOP_WIND_START, 1 at
## CHOP_WIND_FULL and above, on a slightly convex ramp so a fresh breeze already
## roughens the surface.
static func chop_scale(wind: float) -> float:
	var v: float = clampf((wind_value(wind) - CHOP_WIND_START) / (CHOP_WIND_FULL - CHOP_WIND_START),
		0.0, 1.0)
	return pow(v, 1.25)


## Chop amplitude in metres at this wind (CHOP_AMP_SUM at full chop).
static func chop_amplitude(wind: float) -> float:
	return CHOP_AMP_SUM * chop_scale(wind)


## Tallest possible crest including the chop train, in metres.
static func crest_ceiling(wind: float) -> float:
	return max_amplitude(wind) + chop_amplitude(wind)


## Normalised wind direction (or the default when the reading is a zero vector).
static func wind_direction(dir: Vector2) -> Vector2:
	if not (is_finite(dir.x) and is_finite(dir.y)) or dir.length_squared() < 1.0e-6:
		return DEFAULT_DIR
	return dir.normalized()


static func _rot(v: Vector2, deg: float) -> Vector2:
	var a: float = deg_to_rad(deg)
	var c: float = cos(a)
	var s: float = sin(a)
	return Vector2(v.x * c - v.y * s, v.x * s + v.y * c)


## Horizontal pinch amplitude of one swell component, in metres.
static func _pinch(w: Dictionary, scale: float) -> float:
	return float(w["steep"]) / ((TAU_F / float(w["wavelength"])) * float(N_WAVES)) * scale


## Phase of one swell component at an undisplaced position: k * (dir . (pos + warp(pos)))
## - omega * t, with deep-water dispersion omega = sqrt(g k). The warp is a pure
## phase shift: it moves where a crest sits, never how tall it is, so `height`
## stays inside the amplitude bounds.
static func _phase(w: Dictionary, x: float, z: float, t: float) -> float:
	var k: float = TAU_F / float(w["wavelength"])
	var d: Vector2 = w["dir"]
	var off: Vector2 = warp(Vector2(x, z))
	return k * (d.x * x + d.y * z + d.dot(off)) - sqrt(GRAV * k) * t


static func _safe_pos(pos: Vector2) -> Vector2:
	return Vector2(pos.x if is_finite(pos.x) else 0.0, pos.y if is_finite(pos.y) else 0.0)


static func _safe_time(t: float) -> float:
	return t if is_finite(t) else 0.0


## Horizontal phase warp in metres: two independent value-noise fields per lattice,
## centred on zero; the 250 m octave reaches WARP_AMP_A and the 90 m octave
## WARP_AMP_B, so an axis never moves further than WARP_AMP in total. Deterministic
## and time-independent (the sea drifts, the distortion of its shape does not).
static func warp(pos: Vector2) -> Vector2:
	if not (is_finite(pos.x) and is_finite(pos.y)):
		return Vector2.ZERO
	var qa: Vector2 = pos * WARP_SCALE
	var qb: Vector2 = pos * WARP_SCALE_B
	var a: Vector2 = Vector2(noise2(qa + WARP_OFF_A) * 2.0 - 1.0,
		noise2(qa + WARP_OFF_B) * 2.0 - 1.0) * WARP_AMP_A
	var b: Vector2 = Vector2(noise2(qb + WARP_OFF_C) * 2.0 - 1.0,
		noise2(qb + WARP_OFF_D) * 2.0 - 1.0) * WARP_AMP_B
	return a + b


## Per-octave swell-group gain in [1 - AMP_MOD_K/2, 1 + AMP_MOD_K/2]: the same
## value-noise field read at a different offset per octave, so the octaves drop
## in and out of phase instead of marching together. The gradient of this gain
## is ~0.003 m/m — three orders below a crest slope — so the analytic normal
## ignores it without a visible error.
static func amp_mod(pos: Vector2, i: int) -> float:
	if not (is_finite(pos.x) and is_finite(pos.y)):
		return 1.0
	var q: Vector2 = pos * AMP_MOD_SCALE + (AMP_MOD_OFFS[i] as Vector2)
	return 1.0 + AMP_MOD_K * (noise2(q) - 0.5)


## Jacobian of warp() by central differences over a 0.5 m step (the noise cell is
## 250 m, so this sits well inside the linear region): gx = d(warp)/dx,
## gz = d(warp)/dz. normal() needs it — the analytic tangents must carry the warp
## or they disagree with finite differences on the displaced surface.
static func warp_jacobian(pos: Vector2) -> PackedVector2Array:
	var e: float = 0.5
	var gx: Vector2 = (warp(pos + Vector2(e, 0.0)) - warp(pos - Vector2(e, 0.0))) / (2.0 * e)
	var gz: Vector2 = (warp(pos + Vector2(0.0, e)) - warp(pos - Vector2(0.0, e))) / (2.0 * e)
	return PackedVector2Array([gx, gz])


# ------------------------------------------------------------------------- surface

## Summed Gerstner swell height in metres (the vertical part of the displacement).
static func swell_height(pos: Vector2, t: float, wind: float) -> float:
	var s: float = wind_scale(wind) * AMP_NORM
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var h: float = 0.0
	for i in WAVES.size():
		var w: Dictionary = WAVES[i]
		h += float(w["amp"]) * amp_mod(p, i) * sin(_phase(w, p.x, p.y, tt))
	return h * s


## Wind-aligned chop height in metres (zero below CHOP_WIND_START).
static func chop_height(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	var cs: float = chop_scale(wind)
	if cs <= 1.0e-6:
		return 0.0
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var wd: Vector2 = wind_direction(dir)
	var h: float = 0.0
	for c in CHOP_WAVES:
		var wl: float = float(c["wavelength"])
		var k: float = TAU_F / wl
		var d: Vector2 = _rot(wd, float(c["off"]))
		h += float(c["amp"]) * sin(k * d.dot(p) - sqrt(GRAV * k) * tt + float(c["phase"]))
	return h * cs


## Summed surface height in metres: swell + chop.
static func height(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	return swell_height(pos, t, wind) + chop_height(pos, t, wind, dir)


## Pre-warp baseline of the swell: `swell_height()` without the phase warp, chop
## excluded. Diagnostics and tests only — `height()` is the visible surface — but
## it is what makes the warp's effect measurable ("the crest moved 3.4 m, it did
## not just get taller"). Amplitudes, swell-group gain and dispersion are
## identical by construction.
static func height_unwarped(pos: Vector2, t: float, wind: float) -> float:
	var s: float = wind_scale(wind) * AMP_NORM
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var h: float = 0.0
	for i in WAVES.size():
		var w: Dictionary = WAVES[i]
		var k: float = TAU_F / float(w["wavelength"])
		var d: Vector2 = w["dir"]
		h += float(w["amp"]) * amp_mod(p, i) * sin(k * (d.x * p.x + d.y * p.y) - sqrt(GRAV * k) * tt)
	return h * s


## Horizontal crest pinch of the chop train in metres.
static func chop_horizontal(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> Vector2:
	var cs: float = chop_scale(wind)
	if cs <= 1.0e-6:
		return Vector2.ZERO
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var wd: Vector2 = wind_direction(dir)
	var out := Vector2.ZERO
	for c in CHOP_WAVES:
		var wl: float = float(c["wavelength"])
		var k: float = TAU_F / wl
		var d: Vector2 = _rot(wd, float(c["off"]))
		var pinch: float = float(c["steep"]) / (k * float(N_WAVES)) * cs
		out += d * (pinch * cos(k * d.dot(p) - sqrt(GRAV * k) * tt + float(c["phase"])))
	return out


## Full Gerstner surface point: world xz pushed along the wind by the crest pinch,
## y = height(). `displaced(p, t, w).y == height(p, t, w)` exactly.
static func displaced(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> Vector3:
	var s: float = wind_scale(wind) * AMP_NORM
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var ax: float = 0.0
	var ay: float = 0.0
	var az: float = 0.0
	for i in WAVES.size():
		var w: Dictionary = WAVES[i]
		var gain: float = amp_mod(p, i)
		var ph: float = _phase(w, p.x, p.y, tt)
		var d: Vector2 = w["dir"]
		var pinch: float = _pinch(w, s) * gain
		ax += d.x * (pinch * cos(ph))
		az += d.y * (pinch * cos(ph))
		ay += float(w["amp"]) * gain * sin(ph)
	var chop_h: Vector2 = chop_horizontal(p, tt, wind, dir)
	ax += chop_h.x
	az += chop_h.y
	return Vector3(p.x + ax, (ay * s) + chop_height(p, tt, wind, dir), p.y + az)


## Horizontal crest pinch in metres (the xz part of `displaced`).
static func horizontal(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> Vector2:
	var s: float = wind_scale(wind) * AMP_NORM
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var out := Vector2.ZERO
	for i in WAVES.size():
		var w: Dictionary = WAVES[i]
		var ph: float = _phase(w, p.x, p.y, tt)
		var d: Vector2 = w["dir"]
		var pinch: float = _pinch(w, s) * amp_mod(p, i)
		out += d * (pinch * cos(ph))
	return out + chop_horizontal(p, tt, wind, dir)


## Analytic surface normal. Tangents are the partial derivatives of the displaced
## surface, so this is the true normal of the Gerstner mesh, not a heightfield
## approximation: with h_i = pinch_i * sin(phi_i) and phi_i the warped phase, the
## per-axis gradient of phi_i is k_i * g_i where
##   g_i = (dir.x + dir . dwarp/dx, dir.y + dir . dwarp/dz)
## and the tangents are
##   dP/dx = (1 - sum k_i h_i g_i.x^2 cos, sum a_i k_i g_i.x sin, -sum k_i h_i g_i.x g_i.y cos)
##   dP/dz = (-sum k_i h_i g_i.x g_i.y cos, sum a_i k_i g_i.y sin, 1 - sum k_i h_i g_i.y^2 cos)
## and n = dP/dz x dP/dx, which is (0, 1, 0) on flat water. The chop train is added
## with g = its own direction (it is not warped).
static func normal(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> Vector3:
	var s: float = wind_scale(wind) * AMP_NORM
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var jac: PackedVector2Array = warp_jacobian(p)
	var jx: Vector2 = jac[0]
	var jz: Vector2 = jac[1]
	var tx := Vector3(1.0, 0.0, 0.0)
	var tz := Vector3(0.0, 0.0, 1.0)
	for i in WAVES.size():
		var w: Dictionary = WAVES[i]
		var k: float = TAU_F / float(w["wavelength"])
		var d: Vector2 = w["dir"]
		var gain: float = amp_mod(p, i)
		var a: float = float(w["amp"]) * s * gain
		var pinch: float = _pinch(w, s) * gain
		var ph: float = _phase(w, p.x, p.y, tt)
		var sn: float = sin(ph)
		var cs: float = cos(ph)
		var gxw: float = d.x + d.dot(jx)      # d(phi)/dx / k
		var gzw: float = d.y + d.dot(jz)      # d(phi)/dz / k
		# horizontal pinch term: -pinch * k * sin(phi) * (g outer g)
		tx.x -= pinch * k * gxw * gxw * sn
		tx.z -= pinch * k * gxw * gzw * sn
		tz.x -= pinch * k * gzw * gxw * sn
		tz.z -= pinch * k * gzw * gzw * sn
		# height term: a * k * cos(phi) * g
		tx.y += a * k * gxw * cs
		tz.y += a * k * gzw * cs
	# chop: same maths, unwarped, scaled by the chop amplitude factor
	var csc: float = chop_scale(wind)
	if csc > 1.0e-6:
		var wd: Vector2 = wind_direction(dir)
		for c in CHOP_WAVES:
			var kc: float = TAU_F / float(c["wavelength"])
			var dc: Vector2 = _rot(wd, float(c["off"]))
			var a_c: float = float(c["amp"]) * csc
			var pinch_c: float = float(c["steep"]) / (kc * float(N_WAVES)) * csc
			var ph_c: float = kc * dc.dot(p) - sqrt(GRAV * kc) * tt + float(c["phase"])
			var sn_c: float = sin(ph_c)
			var cs_c: float = cos(ph_c)
			tx.x -= pinch_c * kc * dc.x * dc.x * sn_c
			tx.z -= pinch_c * kc * dc.x * dc.y * sn_c
			tz.x -= pinch_c * kc * dc.y * dc.x * sn_c
			tz.z -= pinch_c * kc * dc.y * dc.y * sn_c
			tx.y += a_c * kc * dc.x * cs_c
			tz.y += a_c * kc * dc.y * cs_c
	var n: Vector3 = tz.cross(tx)
	if n.length_squared() < 1.0e-12:
		return Vector3.UP
	return n.normalized()


## Surface slope: the tangent of the angle between the surface and the horizontal,
## i.e. |grad h| of the *displaced* mesh (pinch included). Whitecaps are gated on
## this — a flat trough can never foam, however high the swell group happens to be.
static func slope(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	var n: Vector3 = normal(pos, t, wind, dir)
	var ny: float = maxf(n.y, 0.05)
	return sqrt(n.x * n.x + n.z * n.z) / ny


# ---------------------------------------------------------------------------- foam

## Value noise (smooth, deterministic) — the same break-up the shader uses for foam.
static func hash21(p: Vector2) -> float:
	if not (is_finite(p.x) and is_finite(p.y)):
		return 0.5
	var v: float = sin(p.x * 127.1 + p.y * 311.7) * 43758.5453
	return v - floor(v)


static func noise2(p: Vector2) -> float:
	if not (is_finite(p.x) and is_finite(p.y)):
		return 0.5
	var i: Vector2 = p.floor()
	var f: Vector2 = p - i
	f = f * f * (Vector2(3.0, 3.0) - Vector2(2.0, 2.0) * f)
	var a: float = hash21(i)
	var b: float = hash21(i + Vector2(1.0, 0.0))
	var c: float = hash21(i + Vector2(0.0, 1.0))
	var d: float = hash21(i + Vector2(1.0, 1.0))
	return (a + (b - a) * f.x) * (1.0 - f.y) + (c + (d - c) * f.x) * f.y


## Slope gate for whitecaps in 0..1: 0 at or below WHITECAP_SLOPE, 1 at or above
## WHITECAP_SLOPE_FULL. This is the term that decides where a whitecap can appear;
## everything else only modulates it.
static func whitecap_gate(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	return smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE_FULL, slope(pos, t, wind, dir))


## Slope-gated whitecap / crest foam mask in 0..1. Where the surface is flatter
## than WHITECAP_SLOPE this is exactly zero — the old height-only mask put foam on
## any tall swell group, which is why a calm came out striped. `cover` scales the
## coverage with wind so a calm has little foam and a gale white water.
static func whitecap(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	var gate: float = whitecap_gate(pos, t, wind, dir)
	if gate <= 0.0:
		return 0.0
	var s: float = wind_scale(wind)
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var local_max: float = maxf(0.05, AMP_SUM * s)
	var rel: float = height(p, tt, wind, dir) / local_max
	var raw: float = clampf((rel - CREST_THRESHOLD) / (CREST_FULL - CREST_THRESHOLD), 0.0, 1.0)
	var cover: float = pow(clampf((wind_value(wind) - 1.0) / 10.0, 0.15, 1.0), 0.85)
	var brk: float = noise2(p * 0.42 + Vector2(tt * 0.31, -tt * 0.17))
	var patch: float = noise2(p * 0.13 + Vector2(7.3, -tt * 0.08))
	var mask: float = smoothstep(0.28, 0.78, brk * 0.62 + patch * 0.55 + raw * 0.30)
	return clampf(gate * (0.65 + 0.35 * raw) * (0.55 + 0.45 * mask) * cover, 0.0, 1.0)


## Alias kept for the pre-wave-7 name: crest foam is the slope-gated whitecap.
static func crest(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	return whitecap(pos, t, wind, dir)


## Shore foam band, no pulse: 1 at the waterline (depth 0), 0 at SHORE_FOAM_DEPTH.
## `water_body.gd` bakes this into vertex colour G so the shader draws the 3-6 m
## surf band without a depth probe.
static func shore_band(depth: float) -> float:
	var d: float = depth
	if is_nan(d):
		d = 0.0
	if d >= SHORE_FOAM_DEPTH:
		return 0.0
	if d < 0.0:
		d = 0.0
	var band: float = clampf(1.0 - d / SHORE_FOAM_DEPTH, 0.0, 1.0)
	return band * band * (3.0 - 2.0 * band)


## Shore foam band in 0..1: `shore_band()` pulsing on a 3.4 s period (the wash in
## and out). Depth is metres below the waterline, so a negative depth (land)
## counts as the waterline.
static func shore_foam(depth: float, t: float) -> float:
	var band: float = shore_band(depth)
	if band <= 0.0:
		return 0.0
	var tt: float = _safe_time(t)
	var pulse: float = 0.5 + 0.5 * cos(TAU_F * tt / SHORE_PULSE_PERIOD)
	return clampf(band * (0.45 + 0.55 * pulse), 0.0, 1.0)


# --------------------------------------------------------------------- light / air

## Fresnel reflectance of the sea surface at a view angle: 2 % head-on, 100 % at
## grazing. The shader carries the same formula.
static func fresnel(ndv: float) -> float:
	var c: float = 0.0 if not is_finite(ndv) else clampf(ndv, 0.0, 1.0)
	return 0.02 + 0.98 * pow(1.0 - c, 5.0)


## Depth colour ramp: shallow turquoise at depth 0, deep blue-green by 0.58 of the
## 18 m depth range (the numbers `water_body.gd` bakes into vertex colour R).
static func depth_colour(depth01: float) -> Color:
	var d: float = clampf(depth01, 0.0, 1.0)
	return SHALLOW_COLOR.lerp(DEEP_COLOR, smoothstep(0.03, 0.58, d))


## The sea colour the shader lands on before foam and shading: the depth ramp
## plus the fresnel-weighted sky reflection and the flat sky bounce. Pure, so a
## test can assert that the deepest water never reads as black.
static func surface_colour(depth01: float, ndv: float) -> Color:
	var sheen: float = clampf(fresnel(ndv) * FRESNEL_SHEEN + SKY_BOUNCE, 0.0, 1.0)
	return depth_colour(depth01).lerp(SKY_COLOR, sheen)


## Horizon haze in 0..HAZE_MAX for a view distance in metres: 0 inside HAZE_START,
## quadratic to HAZE_END. `water.gdshader` carries the same range.
static func horizon_haze(view_distance: float) -> float:
	var d: float = view_distance
	if is_nan(d):
		d = 0.0
	var u: float = clampf((d - HAZE_START) / (HAZE_END - HAZE_START), 0.0, 1.0)
	return HAZE_MAX * u * u


## Direction *towards* the sun from a placement in degrees (azimuth clockwise from
## north = -z, elevation above the horizon). 12 / 30 reproduces the shader's
## shipped default light_dir (0.180, 0.500, -0.847). `water_body.set_sun()` pushes
## the result into the `light_dir` uniform.
static func sun_vector(azimuth_deg: float, elevation_deg: float) -> Vector3:
	var az: float = deg_to_rad(azimuth_deg)
	var el: float = deg_to_rad(clampf(elevation_deg, 0.0, 89.0))
	return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)).normalized()
