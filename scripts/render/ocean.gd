extends RefCounted
## Plunder Tides ocean wave field — the single source of truth for the sea surface.
##
## `scripts/render/water.gdshader` mirrors every number in here (the wave table, the
## deep-water dispersion, the wind scale, the crest threshold and the shore pulse) and
## `tests/test_ocean.gd` checks both the maths and that the shader still carries the
## same constants. Keep the two in step: change a wavelength here, change it there.
##
## Convention
##   * `pos` is the *undisplaced* world xz position in metres.
##   * The surface point is `displaced(pos, t, wind)` — a Gerstner sum whose vertical
##     part is exactly `height()` and whose horizontal part is the crest pinch.
##   * `t` is the wave clock in seconds (the shader uses TIME * wave_speed unless
##     water_body.set_wave_time() drives it).
##   * `wind` is m/s at 10 m reference height; the amplitude scale is
##     clamp(wind / 10, 0.25, 1.6), so at wind 10 the summed amplitude is 1.0 m.

const TAU_F: float = 6.283185307179586
const GRAV: float = 9.81
const N_WAVES: int = 4
const WIND_REF: float = 10.0
const WIND_MIN_SCALE: float = 0.25
const WIND_MAX_SCALE: float = 1.6
## Sum of the wave amplitudes = the tallest possible crest in metres at wind 10.
const AMP_SUM: float = 1.00
## Crest foam starts at this fraction of the local maximum height and is solid by
## CREST_FULL: 0.48 / 0.76 of the summed amplitude. At 0.55 / 0.85 a wind-10 sea
## measured 0.6 % foam coverage (no whitecaps at chart distance at all); at
## 0.42 / 0.68 it was 11 % and the crests read as continuous painted ribbons.
const CREST_THRESHOLD: float = 0.48
const CREST_FULL: float = 0.76
## Shore foam dies at this water depth (metres) and pulses with this period (seconds).
const SHORE_FOAM_DEPTH: float = 6.0
const SHORE_PULSE_PERIOD: float = 3.4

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
## the tallest possible crest is still exactly AMP_SUM (1.00 m at wind 10): the
## sea gets groups without the marker ring or the foam thresholds moving.
const AMP_MOD_SCALE: float = 0.0032     # ~312 m features
const AMP_MOD_K: float = 0.85           # peak-to-peak gain swing
const AMP_NORM: float = 1.0 / (1.0 + AMP_MOD_K * 0.5)
const AMP_MOD_OFFS: Array = [
	Vector2(3.1, 7.7), Vector2(-19.4, 5.2), Vector2(41.0, -12.3), Vector2(-7.6, -33.1)
]

## Directional Gerstner components, long to short. `steep` is the pinch amount:
## the horizontal displacement of a component is steep / (k * N_WAVES) metres, which
## keeps the Jacobian of the map positive (no loops) while sharpening the crests and
## flattening the troughs.
const WAVES: Array = [
	{"dir": Vector2(0.9397, 0.3420), "wavelength": 62.0, "amp": 0.42, "steep": 0.55},
	{"dir": Vector2(0.8192, -0.5736), "wavelength": 27.0, "amp": 0.28, "steep": 0.50},
	{"dir": Vector2(0.9848, 0.1736), "wavelength": 11.5, "amp": 0.20, "steep": 0.45},
	{"dir": Vector2(0.5736, 0.8192), "wavelength": 4.2, "amp": 0.10, "steep": 0.30},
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


## Tallest possible crest for this wind, in metres (sum of the scaled amplitudes).
static func max_amplitude(wind: float) -> float:
	return AMP_SUM * wind_scale(wind)


## Horizontal pinch amplitude of one component, in metres.
static func _pinch(w: Dictionary, scale: float) -> float:
	return float(w["steep"]) / ((TAU_F / float(w["wavelength"])) * float(N_WAVES)) * scale


## Phase of one component at an undisplaced position: k * (dir . (pos + warp(pos)))
## - omega * t, with deep-water dispersion omega = sqrt(g k). The warp is a pure
## phase shift: it moves where a crest sits, never how tall it is, so `height`
## stays inside +/- AMP_SUM * wind_scale.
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

## Summed Gerstner height in metres (the vertical part of the displacement).
static func height(pos: Vector2, t: float, wind: float) -> float:
	var s: float = wind_scale(wind) * AMP_NORM
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var h: float = 0.0
	for i in WAVES.size():
		var w: Dictionary = WAVES[i]
		h += float(w["amp"]) * amp_mod(p, i) * sin(_phase(w, p.x, p.y, tt))
	return h * s


## Pre-warp baseline of the same four components: `height()` without the phase
## warp. Diagnostics and tests only — `height()` is the visible surface — but it
## is what makes the warp's effect measurable ("the crest moved 3.4 m, it did not
## just get taller"). Amplitudes, swell-group gain and dispersion are identical by
## construction.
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

## Full Gerstner surface point: world xz pushed along the wind by the crest pinch,
## y = height(). `displaced(p, t, w).y == height(p, t, w)` exactly.
static func displaced(pos: Vector2, t: float, wind: float) -> Vector3:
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
	return Vector3(p.x + ax, ay * s, p.y + az)


## Horizontal crest pinch in metres (the xz part of `displaced`).
static func horizontal(pos: Vector2, t: float, wind: float) -> Vector2:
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
	return out


## Analytic surface normal. Tangents are the partial derivatives of the displaced
## surface, so this is the true normal of the Gerstner mesh, not a heightfield
## approximation: with h_i = pinch_i * sin(phi_i) and phi_i the warped phase, the
## per-axis gradient of phi_i is k_i * g_i where
##   g_i = (dir.x + dir . dwarp/dx, dir.y + dir . dwarp/dz)
## and the tangents are
##   dP/dx = (1 - sum k_i h_i g_i.x^2 cos, sum a_i k_i g_i.x sin, -sum k_i h_i g_i.x g_i.y cos)
##   dP/dz = (-sum k_i h_i g_i.x g_i.y cos, sum a_i k_i g_i.y sin, 1 - sum k_i h_i g_i.y^2 cos)
## and n = dP/dz x dP/dx, which is (0, 1, 0) on flat water.
static func normal(pos: Vector2, t: float, wind: float) -> Vector3:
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
	var n: Vector3 = tz.cross(tx)
	if n.length_squared() < 1.0e-12:
		return Vector3.UP
	return n.normalized()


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


## Whitecap / crest foam mask in 0..1: how far above 0.55 of the local maximum this
## point sits, broken up by hash noise so crests foam in patches instead of as a band.
## `cover` scales the coverage with wind (little foam in a calm, white water in a gale).
static func crest(pos: Vector2, t: float, wind: float) -> float:
	var s: float = wind_scale(wind)
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var local_max: float = maxf(0.05, AMP_SUM * s)
	var rel: float = height(p, tt, wind) / local_max
	var raw: float = clampf((rel - CREST_THRESHOLD) / (CREST_FULL - CREST_THRESHOLD), 0.0, 1.0)
	if raw <= 0.0:
		return 0.0
	var cover: float = clampf((wind_value(wind) - 1.0) / 16.0, 0.12, 1.0)
	var brk: float = noise2(p * 0.42 + Vector2(tt * 0.31, -tt * 0.17))
	var patch: float = noise2(p * 0.13 + Vector2(7.3, -tt * 0.08))
	var mask: float = smoothstep(0.28, 0.78, brk * 0.62 + patch * 0.55 + raw * 0.30)
	return clampf(pow(raw, 0.55) * mask * cover, 0.0, 1.0)


## Shore foam band in 0..1: strongest at the waterline (depth ~0 m), gone by 6 m of
## water, pulsing on a 3.4 s period (the wash in and out). Depth is metres below the
## waterline, so a negative depth (land) counts as the waterline.
static func shore_foam(depth: float, t: float) -> float:
	var d: float = depth
	if is_nan(d):
		d = 0.0
	if d >= SHORE_FOAM_DEPTH:
		return 0.0
	if d < 0.0:
		d = 0.0
	var tt: float = _safe_time(t)
	var band: float = clampf(1.0 - d / SHORE_FOAM_DEPTH, 0.0, 1.0)
	band = band * band * (3.0 - 2.0 * band)
	var pulse: float = 0.5 + 0.5 * cos(TAU_F * tt / SHORE_PULSE_PERIOD)
	return clampf(band * (0.45 + 0.55 * pulse), 0.0, 1.0)
