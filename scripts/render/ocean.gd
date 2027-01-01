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
## The ramp is deliberately narrow (0.11 wide) so a whitecap is a bright patch and
## not a haze. Wave 8 hardened the gate from 0.18 / 0.31 to the values below: at
## 0.18 the mask covered 7.8 % of the sea at wind 13 and 15.7 % at wind 16 — a
## quarter of the frame turned into a white blanket once the foam colour was
## finally bright enough to read. The hardened gate lands 2..6 % at wind 13 and
## 6..12 % at wind 16 (`coverage()`, asserted in tests/test_ocean.gd).
const WHITECAP_SLOPE: float = 0.275
const WHITECAP_SLOPE_FULL: float = 0.385
## Ramp width of the slope gate: FULL - SLOPE. Published so the shader and the
## tests can derive one from the other instead of carrying two numbers.
const WHITECAP_SLOPE_RAMP: float = 0.11
## The gate is raised to this power before it is used. A whitecap is not "any
## steep face": it is where the swell is at its steepest. A linear gate let the
## whole upper face of a crest foam, so the covered area sat at the gate's own
## area (~22 % of the sea at wind 16) instead of the 6..12 % the contract pins,
## and the caps read as a wash rather than as patches. Squaring it moves the
## boundary from "slope > threshold" to "slope near the top of the distribution"
## without moving the threshold: the constant still means "foam can start here".
const WHITECAP_GATE_POWER: float = 2.5

## Crest foam (ocean.crest_foam, mirrored in water.gdshader). Wave 11 killed the
## old crest *streak*: a ridge that ran the whole length of a crest along the
## swell direction, drawn wherever the 62 m phase was above 0.70, independent of
## the actual crest shape. On a 420 m sheet that read as long straight white
## scratches across the sea ("diese langen weißen Linien … sind Scheiße").
##
## What replaces it is foam that only exists where the surface is steep enough to
## break (the same WHITECAP_SLOPE gate the whitecaps use), inside the top 22 % of
## the dominant crest, in a narrow ribbon along the crest apex, and broken along
## the *local* crest tangent into 2..7 m segments with 1..3 m gaps. No segment can
## be longer than CREST_FOAM_SEG_MAX (7 m), which is under the 9 m on-screen limit
## at the 120 m gameplay camera, and the alpha stays in 0.20..0.45, so the crest
## reads as broken white water on the crest instead of a ruled line.
const CREST_FOAM_REL: float = 0.78        # top 22 % of the crest height range
const CREST_FOAM_REL_SOFT: float = 0.05   # feather of the height gate
## The ribbon sits on the crest apex: |cos(phase)| < CREST_FOAM_RIDGE (0.34 is
## 6.9 m across the crest, sin >= 0.94, i.e. strictly inside the top 22 % band),
## full strength inside CREST_FOAM_RIDGE_IN (5.2 m across).
const CREST_FOAM_RIDGE: float = 0.34
const CREST_FOAM_RIDGE_IN: float = 0.26
## One layout cell along the crest tangent is 13 m: two segments of 2..7 m and
## two gaps of 1..3 m (see crest_foam_layout), so every gap is 1..3 m and no
## segment is longer than 7 m.
const CREST_FOAM_CELL: float = 13.0
const CREST_FOAM_SEG_MIN: float = 2.0
const CREST_FOAM_SEG_MAX: float = 7.0
const CREST_FOAM_GAP_MIN: float = 1.0
const CREST_FOAM_GAP_MAX: float = 3.0
## Soft ends: a segment feathers over this many metres at each tip.
const CREST_FOAM_FEATHER: float = 0.45
## Alpha of the foam segments (contract: 0.20..0.45), from mask 0 to mask 1.
const CREST_FOAM_ALPHA_LO: float = 0.20
const CREST_FOAM_ALPHA_HI: float = 0.45
## Slow drift of the segment pattern along the tangent (metres per second).
const CREST_FOAM_DRIFT: float = 0.35
const CREST_FOAM_SALT: float = 27.3
## Break-up of the crest sets: a ~22 m value-noise patch so whole crests carry
## foam and their neighbours stay clean, instead of every crest carrying some.
const CREST_FOAM_PATCH: float = 0.045
## Noise window of the crest-set patch: 1 above PATCH_HI, 0 below PATCH_LO.
const CREST_FOAM_PATCH_LO: float = 0.18
const CREST_FOAM_PATCH_HI: float = 0.50
## Slope gate ramp above WHITECAP_SLOPE: foam needs slope > WHITECAP_SLOPE.
const CREST_FOAM_SLOPE_RAMP: float = 0.05
## Longest a foam segment may ever appear on screen at the gameplay camera, in
## metres (contract). CREST_FOAM_SEG_MAX is the hard bound.
const CREST_FOAM_MAX_SCREEN: float = 9.0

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
## Whitecap foam. Wave 8: this used to be 0.78 / 0.83 / 0.82 *and* the fragment
## mixed it in at `foam * 0.85`, so the brightest possible cap landed at 0.66 of
## its own colour — a grey smear that never crossed the eye's threshold against
## the 0.02..0.13 water. Now every channel is above FOAM_MIN_CHANNEL (0.80) and
## the top channel stays under FOAM_MAX_CHANNEL (0.94) so the foam never reaches
## pure white and never clips: a whitecap reads as white water, not as a hole in
## the frame.
const FOAM_COLOR: Color = Color(0.890, 0.930, 0.930)
## Hard bounds on the foam colour: every channel > 0.80 (it reads as white) and
## the brightest channel <= 0.94 (6..94 % lightness, never a pure-white pixel).
const FOAM_MIN_CHANNEL: float = 0.80
const FOAM_MAX_CHANNEL: float = 0.94
## Alpha remap for the foam mask. The mask is a soft field (gate x height x
## break-up) whose cores sit around 0.6..0.9; mixing it straight into the water
## leaves every cap translucent. This smoothstep puts a hard white core under the
## mask's top third and feathers the edge, which is what makes a cap read as a
## patch of white water instead of a pale smudge. Mirrored in water.gdshader.
const FOAM_ALPHA_LO: float = 0.14
const FOAM_ALPHA_HI: float = 0.52
## Foam also emits a little of its own colour: a whitecap is a volume of
## fragmented water lit by the whole sky dome, so it is never as dark as the
## lambertian sea under the same light. Without this the caps in the golden-hour
## rig still rendered at ~0.55 and the frame read as foam-free.
## Foam also emits most of its own colour: a whitecap is a volume of fragmented
## water lit by the whole sky dome, so it is never as dark as the lambertian sea
## under the same light — and under the golden-hour rig a purely lit cap rendered
## at ~0.55, i.e. foam-free. 0.90 puts the cap at its own albedo.
const FOAM_EMIT: float = 0.90
## How much of the sun's specular is removed on foam. White water scatters light;
## it is not a mirror. Without this the widened glint painted straight over the
## caps and the foam read as just another sun streak (measured: the "white"
## pixels on a 16 m/s sea were 70 % warm-tinted glint and 30 % neutral foam).
const FOAM_SPEC_KILL: float = 0.85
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


## Slope gate for whitecaps in 0..1 over an explicit ramp: 0 at or below
## `slope_lo`, 1 at or above `slope_full`. The ramp is a parameter (not only the
## shipped constants) so a test can sweep the threshold against the measured
## coverage instead of trusting one tuned pair of numbers.
static func whitecap_gate_at(pos: Vector2, t: float, wind: float, dir: Vector2,
		slope_lo: float, slope_full: float) -> float:
	var lo: float = minf(slope_lo, slope_full)
	var hi: float = maxf(slope_lo, slope_full)
	return smoothstep(lo, hi, slope(pos, t, wind, dir))


## Shipped gate: `whitecap_gate_at()` on WHITECAP_SLOPE / WHITECAP_SLOPE_FULL.
## This is the term that decides where a whitecap can appear; everything else
## only modulates it.
static func whitecap_gate(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	return whitecap_gate_at(pos, t, wind, dir, WHITECAP_SLOPE, WHITECAP_SLOPE_FULL)


## Slope-gated whitecap / crest foam mask in 0..1 on an explicit gate ramp. Where
## the surface is flatter than `slope_lo` this is exactly zero — the old
## height-only mask put foam on any tall swell group, which is why a calm came
## out striped. `cover` scales the coverage with wind so a calm has little foam
## and a gale white water; the height window keeps a cap on the top of the wave
## instead of down its whole face. The core saturates: with the gate open and the
## break-up favourable the mask reaches 1.0, which is what lets
## `foam_alpha()` paint an opaque white centre.
static func whitecap_at(pos: Vector2, t: float, wind: float, dir: Vector2,
		slope_lo: float, slope_full: float, gate_pow: float = WHITECAP_GATE_POWER) -> float:
	var gate: float = pow(whitecap_gate_at(pos, t, wind, dir, slope_lo, slope_full), gate_pow)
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
	var mask: float = smoothstep(0.28, 0.74, brk * 0.62 + patch * 0.55 + raw * 0.30)
	return clampf(gate * (0.70 + 0.30 * raw) * (0.72 + 0.28 * mask) * cover, 0.0, 1.0)


## The shipped whitecap mask: `whitecap_at()` on the tuned gate.
static func whitecap(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	return whitecap_at(pos, t, wind, dir, WHITECAP_SLOPE, WHITECAP_SLOPE_FULL)


## Alias kept for the pre-wave-7 name: crest foam is the slope-gated whitecap.
static func crest(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	return whitecap(pos, t, wind, dir)


## Relative height of the dominant swell crest at a point: 1 on the crest of the
## 62 m component, 0 at sea level, -1 in its trough — the same warped phase the
## surface itself uses, so crest foam sits exactly on the visible crest. Normalising
## by the summed surface instead (height / AMP_SUM) puts a "top of a crest" gate
## above every crest the field actually makes: the four octaves with their swell
## groups almost never peak together, so the summed surface tops out near 0.8 of
## AMP_SUM and a 0.78 gate on it would never open. sin(phase) > 0.78 is exactly
## the top 22 % of the dominant crest's height range (phase within 0.9 rad of the
## apex, 13.4 m of the 62 m wavelength).
static func crest_rel(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	var w: Dictionary = WAVES[0]
	var p: Vector2 = _safe_pos(pos)
	var k: float = TAU_F / float(w["wavelength"])
	var d: Vector2 = w["dir"]
	return sin(k * (d.dot(p + warp(p))) - sqrt(GRAV * k) * _safe_time(t))


## Local crest tangent: the direction a crest line runs at `pos`, i.e. the unit
## vector perpendicular to the gradient of the dominant swell phase, with the
## phase warp's Jacobian folded in (the same grad the analytic normal uses), so
## the foam segments follow the wave's own tangent where the warp bends it instead
## of a fixed ruler direction.
static func crest_tangent(pos: Vector2) -> Vector2:
	var d: Vector2 = WAVES[0]["dir"]
	var p: Vector2 = _safe_pos(pos)
	var jac: PackedVector2Array = warp_jacobian(p)
	var g := Vector2(d.x + d.dot(jac[0]), d.y + d.dot(jac[1]))
	if g.length_squared() < 1.0e-12:
		return Vector2(-d.y, d.x)
	var gn: Vector2 = g.normalized()
	return Vector2(-gn.y, gn.x)


## The 1D break-up of the crest foam along the crest tangent: `s` is metres along
## the tangent, the result is 0..1 (0 in a gap, 1 in the middle of a segment).
## One 13 m cell carries two segments and two gaps:
##   [segment len1][gap g1][segment len2][gap g2] with len1 + len2 + g1 + g2 = 13
## g1, g2 are hashed into 1..3 m, the two lengths are hashed inside 2..7 m and
## sum to 13 - g1 - g2 (7..11 m). Because a cell starts with a segment and ends
## with a gap, neighbouring cells never merge: every gap is 1..3 m, every segment
## 2..7 m. Pure function of s, no state, mirrored in water.gdshader.
static func crest_foam_layout(s: float) -> float:
	if not is_finite(s):
		return 0.0
	var c: float = s / CREST_FOAM_CELL
	var i: float = floor(c)
	var x: float = (c - i) * CREST_FOAM_CELL
	var h1: float = hash21(Vector2(i, CREST_FOAM_SALT))
	var h2: float = hash21(Vector2(i + 0.37, CREST_FOAM_SALT + 1.7))
	var h3: float = hash21(Vector2(i - 0.71, CREST_FOAM_SALT + 3.1))
	var g1: float = CREST_FOAM_GAP_MIN + (CREST_FOAM_GAP_MAX - CREST_FOAM_GAP_MIN) * h1
	var g2: float = CREST_FOAM_GAP_MIN + (CREST_FOAM_GAP_MAX - CREST_FOAM_GAP_MIN) * h2
	var sumlen: float = CREST_FOAM_CELL - g1 - g2
	var lo: float = maxf(CREST_FOAM_SEG_MIN, sumlen - CREST_FOAM_SEG_MAX)
	var hi: float = minf(CREST_FOAM_SEG_MAX, sumlen - CREST_FOAM_SEG_MIN)
	var len1: float = lo + (hi - lo) * h3
	var len2: float = sumlen - len1
	var d: float
	if x <= len1:
		d = minf(x, len1 - x)
	elif x >= len1 + g1:
		var end: float = len1 + g1 + len2
		d = minf(x - (len1 + g1), end - x)
	else:
		return 0.0
	if d <= 0.0:
		return 0.0
	return smoothstep(0.0, CREST_FOAM_FEATHER, d)


## Crest foam: broken white water on the crest top, 0..1 mask. Four conditions
## must hold together, so no foam can appear where the sea is flat or off a crest:
##   1. the surface is steep enough to break: slope > WHITECAP_SLOPE (the same
##      gate the whitecaps use, on the same per-pixel slope);
##   2. the dominant swell is inside the top 22 % of its crest height range
##      (crest_rel > CREST_FOAM_REL), and the ribbon hugs the apex
##      (|cos(phase)| < CREST_FOAM_RIDGE, which is strictly inside that band);
##   3. a segment of crest_foam_layout() covers this point along the local crest
##      tangent;
##   4. the crest-set patch noise is favourable, so whole crests carry foam and
##      their neighbours stay clean.
## Pure function of (pos, t, wind): deterministic, no per-frame randomness.
## Mirrored in water.gdshader.
static func crest_foam(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	var p: Vector2 = _safe_pos(pos)
	var tt: float = _safe_time(t)
	var rel: float = crest_rel(p, tt, wind, dir)
	if rel < CREST_FOAM_REL:
		return 0.0
	var sl: float = slope(p, tt, wind, dir)
	if sl <= WHITECAP_SLOPE:
		return 0.0
	var sgate: float = smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE + CREST_FOAM_SLOPE_RAMP, sl)
	# |cos(phase)| from sin(phase): the apex ribbon
	var cs: float = sqrt(maxf(0.0, 1.0 - rel * rel))
	var ridge: float = 1.0 - smoothstep(CREST_FOAM_RIDGE_IN, CREST_FOAM_RIDGE, cs)
	if ridge <= 0.0:
		return 0.0
	var tang: Vector2 = crest_tangent(p)
	var across_dir := Vector2(tang.y, -tang.x)
	var s: float = p.dot(tang) + tt * CREST_FOAM_DRIFT
	var seg: float = crest_foam_layout(s)
	if seg <= 0.0:
		return 0.0
	var across: float = p.dot(across_dir)
	var patch: float = smoothstep(CREST_FOAM_PATCH_LO, CREST_FOAM_PATCH_HI,
			noise2(Vector2(s * CREST_FOAM_PATCH, across * CREST_FOAM_PATCH * 1.3)
			+ Vector2(tt * 0.021, CREST_FOAM_SALT)))
	if patch <= 0.0:
		return 0.0
	var top: float = smoothstep(CREST_FOAM_REL, CREST_FOAM_REL + CREST_FOAM_REL_SOFT, rel)
	var wind_gain: float = 0.55 + 0.45 * smoothstep(2.0, 12.0, wind_value(wind))
	return clampf(top * ridge * sgate * seg * patch * wind_gain, 0.0, 1.0)


## Alpha of the crest foam segments for a mask in 0..1: exactly 0 where there is no
## segment, otherwise CREST_FOAM_ALPHA_LO..CREST_FOAM_ALPHA_HI (0.20..0.45). The
## shader uses the same pair as its `crest_foam_alpha`.
static func crest_foam_alpha(mask: float) -> float:
	if not is_finite(mask) or mask <= 0.0:
		return 0.0
	return CREST_FOAM_ALPHA_LO + (CREST_FOAM_ALPHA_HI - CREST_FOAM_ALPHA_LO) * clampf(mask, 0.0, 1.0)


## On-screen length of the longest possible crest-foam segment in pixels at the
## gameplay camera: CREST_FOAM_SEG_MAX metres at px_per_metre(). 7 m is 67.8 px at
## 120 m / 38 deg / 800 px and stays under the 9 m (87 px) the contract allows.
static func crest_foam_max_px(dist: float = GAMEPLAY_CAM_DIST) -> float:
	return CREST_FOAM_SEG_MAX * px_per_metre(dist, GAMEPLAY_CAM_FOV, GAMEPLAY_CAM_HEIGHT)


## Foam alpha for a mask value: the remap that turns the soft mask into a patch
## with an opaque white core and a feathered edge. 0 at or below FOAM_ALPHA_LO,
## 1 at or above FOAM_ALPHA_HI, smooth in between, never outside 0..1.
static func foam_alpha(mask: float) -> float:
	var m: float = 0.0 if is_nan(mask) else clampf(mask, 0.0, 1.0)
	return smoothstep(FOAM_ALPHA_LO, FOAM_ALPHA_HI, m)


## The colour a fragment lands on: the water colour with the foam mask as alpha.
## At mask 1 this is exactly FOAM_COLOR, whose every channel is above
## FOAM_MIN_CHANNEL — the property the frame needs and the tests assert.
static func foam_over(water: Color, mask: float) -> Color:
	return water.lerp(FOAM_COLOR, foam_alpha(mask))


## Lightness of the foam colour, (max + min) / 2, i.e. 0 at black and 1 at pure
## white. Published so a test can hold it inside 6..94 %: foam has to read as
## white without ever clipping to a pure-white hole in the frame.
static func foam_lightness() -> float:
	var mx: float = maxf(FOAM_COLOR.r, maxf(FOAM_COLOR.g, FOAM_COLOR.b))
	var mn: float = minf(FOAM_COLOR.r, minf(FOAM_COLOR.g, FOAM_COLOR.b))
	return (mx + mn) * 0.5


## Sampled whitecap coverage in per cent: the share of the sea where the mask is
## above COVERAGE_THRESHOLD. Deterministic: a 2D low-discrepancy (R2 / plastic
## constant) point set over an 813.7 m square, so the sample cannot phase-lock to
## the 62 m / 27 m / 11.5 m wave lattices the way a regular grid does — an earlier
## 48 x 48 grid over a 320 m square reported 17.5 % where an unbiased random
## sample of the same field said 15.7 %, pure aliasing. tests/test_ocean.gd prints
## these numbers at wind 10 / 13 / 16 and asserts the bands the contract pins:
## 2..6 % at 13, 6..12 % at 16.
const COVERAGE_SPAN: float = 813.7
const COVERAGE_SAMPLES: int = 1600
const COVERAGE_THRESHOLD: float = 0.5
const COVERAGE_CLOCK: float = 2.0
## A second clock, so a test can prove the number is a property of the wind and
## not of one frozen wave phase.
const COVERAGE_CLOCK_B: float = 9.0
## R2 sequence constants (the plastic constant's two irrational rotations).
const COVERAGE_ALPHA_X: float = 0.7548776662466927
const COVERAGE_ALPHA_Z: float = 0.5698402909980532


static func coverage(wind: float, t: float = COVERAGE_CLOCK) -> float:
	var n: int = COVERAGE_SAMPLES
	var hits: int = 0
	var tt: float = _safe_time(t)
	for i in n:
		var fx: float = fposmod(0.5 + float(i) * COVERAGE_ALPHA_X, 1.0)
		var fz: float = fposmod(0.5 + float(i) * COVERAGE_ALPHA_Z, 1.0)
		var p := Vector2((fx - 0.5) * COVERAGE_SPAN, (fz - 0.5) * COVERAGE_SPAN)
		if whitecap(p, tt, wind) > COVERAGE_THRESHOLD:
			hits += 1
	return 100.0 * float(hits) / float(n)


## Coverage averaged over the two published wave clocks. The number the contract
## pins the bands to.
static func coverage_mean(wind: float) -> float:
	return 0.5 * (coverage(wind, COVERAGE_CLOCK) + coverage(wind, COVERAGE_CLOCK_B))


## All the foam the frame draws at a point, as a mask: the whitecap mask or the
## crest-foam mask, whichever is stronger. This is what the contract's 2..12 %
## band at wind 13..16 is measured on — the whitecap term alone is asserted in
## 2..6 / 6..12 (see coverage()), so the broken crest foam has to fit inside the
## remaining headroom instead of pushing the sea over 12 %.
static func foam_mask_at(pos: Vector2, t: float, wind: float, dir: Vector2 = DEFAULT_DIR) -> float:
	return maxf(whitecap(pos, t, wind, dir), crest_foam(pos, t, wind, dir))


## Sampled total foam coverage in per cent (whitecap OR crest foam above
## COVERAGE_THRESHOLD), on the same low-discrepancy point set as coverage(), so it
## cannot phase-lock to the swell lattice.
static func coverage_total(wind: float, t: float = COVERAGE_CLOCK) -> float:
	var n: int = COVERAGE_SAMPLES
	var hits: int = 0
	var tt: float = _safe_time(t)
	for i in n:
		var fx: float = fposmod(0.5 + float(i) * COVERAGE_ALPHA_X, 1.0)
		var fz: float = fposmod(0.5 + float(i) * COVERAGE_ALPHA_Z, 1.0)
		var p := Vector2((fx - 0.5) * COVERAGE_SPAN, (fz - 0.5) * COVERAGE_SPAN)
		if foam_mask_at(p, tt, wind) > COVERAGE_THRESHOLD:
			hits += 1
	return 100.0 * float(hits) / float(n)


## Crest-foam-only coverage in per cent (the share of the sea the broken segments
## cover), same sampler.
static func coverage_crest_foam(wind: float, t: float = COVERAGE_CLOCK) -> float:
	var n: int = COVERAGE_SAMPLES
	var hits: int = 0
	var tt: float = _safe_time(t)
	for i in n:
		var fx: float = fposmod(0.5 + float(i) * COVERAGE_ALPHA_X, 1.0)
		var fz: float = fposmod(0.5 + float(i) * COVERAGE_ALPHA_Z, 1.0)
		var p := Vector2((fx - 0.5) * COVERAGE_SPAN, (fz - 0.5) * COVERAGE_SPAN)
		if crest_foam(p, tt, wind) > COVERAGE_THRESHOLD:
			hits += 1
	return 100.0 * float(hits) / float(n)


## Pixels per metre at a camera: the vertical extent of the frame at `dist`
## metres divided into `height_px` pixels. fov is Godot's vertical field of view
## (Camera3D defaults to KEEP_HEIGHT), so this is the scale a whitecap is judged
## at. 120 m / 38 deg / 800 px gives 9.68 px per metre.
const GAMEPLAY_CAM_DIST: float = 120.0
const GAMEPLAY_CAM_FOV: float = 38.0
const GAMEPLAY_CAM_HEIGHT: float = 800.0


static func px_per_metre(dist: float, fov_deg: float, height_px: float) -> float:
	var d: float = dist if is_finite(dist) else GAMEPLAY_CAM_DIST
	var f: float = fov_deg if is_finite(fov_deg) else GAMEPLAY_CAM_FOV
	var hp: float = height_px if is_finite(height_px) else GAMEPLAY_CAM_HEIGHT
	d = clampf(d, 1.0, 1.0e6)
	f = clampf(f, 1.0, 170.0)
	hp = clampf(hp, 1.0, 1.0e5)
	return hp / (2.0 * d * tan(deg_to_rad(f) * 0.5))


## On-screen width of one whitecap, in metres, for a wind speed. The cap is the
## part of a crest where the slope gate is open; measured on the field itself by
## walking across the dominant swell direction in 0.2 m steps and taking the
## median run above 0.5 mask: 2.0 m at wind 13, 2.8 m at 16, 2.6 m at 22 — a cap
## is a patch on the crest face, not a speck. The model is anchored to that
## measurement and held at 1.9 .. 2.8 m; tests/test_ocean.gd re-measures the
## median and asserts it sits within 0.6..1.6x of foam_px_estimate().
const FOAM_PATCH_MIN: float = 1.90
const FOAM_PATCH_MAX: float = 2.80
const FOAM_PATCH_WIND_LO: float = 8.0
const FOAM_PATCH_WIND_HI: float = 22.0


static func foam_patch_metres(wind: float) -> float:
	var u: float = clampf((wind_value(wind) - FOAM_PATCH_WIND_LO) / (FOAM_PATCH_WIND_HI - FOAM_PATCH_WIND_LO), 0.0, 1.0)
	return FOAM_PATCH_MIN + (FOAM_PATCH_MAX - FOAM_PATCH_MIN) * u


## Expected on-screen size of a whitecap in pixels at the gameplay camera
## (120 m, 38 deg, 1280 x 800). A cap below ~6 px is a speck: this is the number
## the contract asserts >= 6 for wind >= 13, and the same number the shader's
## break-up noise is sized against.
static func foam_px_estimate(wind: float) -> float:
	return foam_patch_metres(wind) * px_per_metre(GAMEPLAY_CAM_DIST, GAMEPLAY_CAM_FOV, GAMEPLAY_CAM_HEIGHT)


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


## Sun glint. The specular lobe is `pow(N.H, exponent)`; the full width at half
## maximum of that lobe is 2 * acos(0.5 ** (1 / exponent)) degrees. Wave 8 widened
## the broad lobe from 96 (13.8 deg FWHM, and dimmed to 0.32 of the sun colour) to
## 42 (20.8 deg) at 0.42, because at the gameplay camera — 120 m of water, 38 deg
## of view — a narrow lobe lands on one or two pixels of water per frame and reads
## as a sparkle, not as a sun path. The 900-exponent core is kept for glitter.
const GLINT_BROAD_EXP: float = 42.0
const GLINT_CORE_EXP: float = 900.0
const GLINT_BROAD_WEIGHT: float = 0.42
const GLINT_CORE_WEIGHT: float = 0.95
## The glitter gate never takes more than this fraction of the broad lobe away,
## so the sun path survives between the noise bright spots.
const GLINT_FLOOR: float = 0.55


## Full width at half maximum of the specular lobe, in degrees. This is the
## number that decides whether the glint is visible at 120 m: the tests assert it
## is >= 8 deg, which is 21 m of water at the gameplay camera — a band the eye
## resolves, not a pixel.
static func glint_width_deg(spec_exp: float = GLINT_BROAD_EXP) -> float:
	var n: float = spec_exp if is_finite(spec_exp) else GLINT_BROAD_EXP
	n = clampf(n, 1.0, 8192.0)
	return rad_to_deg(2.0 * acos(pow(0.5, 1.0 / n)))


## Width of the glint in pixels at the gameplay camera: the lobe's angular width
## projected onto the water at GAMEPLAY_CAM_DIST and measured with px_per_metre().
## Published so a test can hold the glint to more than a couple of pixels.
static func glint_width_px(dist: float = GAMEPLAY_CAM_DIST, fov_deg: float = GAMEPLAY_CAM_FOV,
		height_px: float = GAMEPLAY_CAM_HEIGHT, spec_exp: float = GLINT_BROAD_EXP) -> float:
	var half_deg: float = glint_width_deg(spec_exp) * 0.5
	return 2.0 * dist * tan(deg_to_rad(half_deg)) * px_per_metre(dist, fov_deg, height_px)
