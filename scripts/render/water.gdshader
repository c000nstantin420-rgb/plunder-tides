shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

// ---------------------------------------------------------------------------
// Plunder Tides ocean.
//
// The wave field is defined in scripts/render/ocean.gd; every number in the
// WAVES / CHOP blocks below is mirrored there and checked by tests/test_ocean.gd:
//
//   swell      dir (x, z)          wavelength   amp    steep
//   0          ( 0.9397,  0.3420)  62.0 m       1.10   0.75
//   1          ( 0.8192, -0.5736)  27.0 m       0.55   0.62
//   2          ( 0.9848,  0.1736)  11.5 m       0.24   0.45
//   3          ( 0.5736,  0.8192)   4.2 m       0.09   0.30
//
//   chop (wind aligned)  off     wavelength  amp    steep
//   0                    -22 deg  14.0 m     0.14   0.22
//   1                     +9 deg   9.5 m     0.09   0.22
//   2                    +38 deg   7.0 m     0.05   0.18
//
// Swell amplitudes sum to 1.98 m at wind 10 m/s and are scaled by
// clamp(wind_speed / 10, 0.25, 1.6) exactly like ocean.gd's wind_scale(); the
// chop train adds up to 0.28 m once the wind is up (CHOP_WIND_START 2 m/s,
// CHOP_WIND_FULL 18 m/s, convex ramp). Phase uses deep-water dispersion
// (omega = sqrt(9.81 * k)) so the octaves travel at the speeds their wavelengths
// imply, and the horizontal pinch of a component is steep / (k * 4) metres —
// crest sharpening without loops.
//
// Vertex colour (baked by scripts/render/water_body.gd):
//   R = depth       0 at the waterline .. 1 at 18 m of water
//   G = shore band  1 at the waterline, 0 by 6 m of water (ocean.shore_band)
//   B = streak seed 0..1 so wind foam lanes vary along the coast
// ---------------------------------------------------------------------------

// ----- palette (ocean.gd: DEEP_COLOR / SHALLOW_COLOR / REEF_COLOR / SKY_COLOR) --
uniform vec3 deep_color : source_color = vec3(0.020, 0.090, 0.130);
uniform vec3 shallow_color : source_color = vec3(0.100, 0.350, 0.380);
uniform vec3 reef_color : source_color = vec3(0.200, 0.620, 0.580);
uniform vec3 sky_color : source_color = vec3(0.260, 0.430, 0.510);
uniform vec3 sun_color : source_color = vec3(1.000, 0.930, 0.800);
// ocean.FOAM_COLOR: every channel above 0.80, the brightest under 0.94
uniform vec3 foam_color : source_color = vec3(0.890, 0.930, 0.930);
// the far rim of the sheet fades to this so the sea never ends in a hard line
uniform vec3 haze_color : source_color = vec3(0.620, 0.660, 0.720);

// ----- wave / weather --------------------------------------------------------
uniform float wave_amp = 1.0;       // multiplier on the ocean.gd amplitude sum
uniform float wave_speed = 1.0;     // wave clock multiplier while `time` is 0
uniform float foam_amount = 1.0;    // foam intensity (1.0 = the tuned mask)
// Direction *towards* the sun. Set by water_body.set_sun(azimuth, elevation);
// 12 deg east of north at 30 deg up reproduces the shipped golden-hour vector.
uniform vec3 light_dir = vec3(0.180, 0.500, -0.847);
uniform float wind_speed = 10.0;    // m/s
uniform vec2 wind_dir = vec2(0.940, 0.342);
uniform float time = 0.0;           // > 0: drives the wave clock (set_wave_time)

// ----- numbers mirrored from ocean.gd -----------------------------------------
const float TAU_F = 6.283185307;
const float GRAV = 9.81;
const float AMP_SUM = 1.98;         // ocean.AMP_SUM
const float AMP_NORM = 0.7018;      // 1 / (1 + AMP_MOD_K * 0.5), AMP_MOD_K = 0.85
const float CREST_THRESHOLD = 0.48; // ocean.CREST_THRESHOLD
const float CREST_FULL = 0.76;      // ocean.CREST_FULL
const float WHITECAP_SLOPE = 0.275;  // ocean.WHITECAP_SLOPE (hardened in wave 8)
const float WHITECAP_SLOPE_FULL = 0.385; // ocean.WHITECAP_SLOPE_FULL
const float WHITECAP_GATE_POWER = 2.5;   // ocean.WHITECAP_GATE_POWER
const float FOAM_ALPHA_LO = 0.14;   // ocean.FOAM_ALPHA_LO
const float FOAM_ALPHA_HI = 0.52;   // ocean.FOAM_ALPHA_HI
const float FOAM_EMIT = 0.90;       // ocean.FOAM_EMIT — foam lights itself
const float FOAM_SPEC_KILL = 0.85;  // ocean.FOAM_SPEC_KILL — foam is not a mirror
// ocean.gd: crest_foam() — broken white water on the crest top. Wave 11 replaced
// the old long crest *streak* (a ridge drawn along the whole crest) with foam
// that only exists where the surface breaks AND inside the top 22 % of a crest,
// cut into 2..7 m segments with 1..3 m gaps along the local crest tangent:
//
//   CREST_FOAM_REL      0.78   crest_rel gate (top 22 % of the crest)
//   CREST_FOAM_RIDGE    0.34   |cos(phase)| at the ribbon edge (6.9 m across)
//   CREST_FOAM_RIDGE_IN 0.26   full strength inside (5.2 m across)
//   CREST_FOAM_CELL     13.0   metres per layout cell (2 segments, 2 gaps)
//   CREST_FOAM_SEG_MIN/MAX  2.0 / 7.0
//   CREST_FOAM_GAP_MIN/MAX  1.0 / 3.0
//   CREST_FOAM_FEATHER  0.45   soft tips, metres
//   CREST_FOAM_ALPHA_LO/HI  0.20 / 0.45
//   CREST_FOAM_MAX_SCREEN   9.0   metres (SEG_MAX is the hard bound)
const float CREST_FOAM_REL = 0.78;       // ocean.CREST_FOAM_REL
const float CREST_FOAM_REL_SOFT = 0.05;  // ocean.CREST_FOAM_REL_SOFT
const float CREST_FOAM_RIDGE = 0.34;     // ocean.CREST_FOAM_RIDGE
const float CREST_FOAM_RIDGE_IN = 0.26;  // ocean.CREST_FOAM_RIDGE_IN
const float CREST_FOAM_CELL = 13.0;      // ocean.CREST_FOAM_CELL
const float CREST_FOAM_SEG_MIN = 2.0;    // ocean.CREST_FOAM_SEG_MIN
const float CREST_FOAM_SEG_MAX = 7.0;    // ocean.CREST_FOAM_SEG_MAX
const float CREST_FOAM_GAP_MIN = 1.0;    // ocean.CREST_FOAM_GAP_MIN
const float CREST_FOAM_GAP_MAX = 3.0;    // ocean.CREST_FOAM_GAP_MAX
const float CREST_FOAM_FEATHER = 0.45;   // ocean.CREST_FOAM_FEATHER
const float CREST_FOAM_ALPHA_LO = 0.20;  // ocean.CREST_FOAM_ALPHA_LO
const float CREST_FOAM_ALPHA_HI = 0.45;  // ocean.CREST_FOAM_ALPHA_HI
const float CREST_FOAM_DRIFT = 0.35;     // ocean.CREST_FOAM_DRIFT
const float CREST_FOAM_SALT = 27.3;      // ocean.CREST_FOAM_SALT
const float CREST_FOAM_PATCH = 0.045;    // ocean.CREST_FOAM_PATCH
const float CREST_FOAM_PATCH_LO = 0.18;  // ocean.CREST_FOAM_PATCH_LO
const float CREST_FOAM_PATCH_HI = 0.50;  // ocean.CREST_FOAM_PATCH_HI
const float CREST_FOAM_SLOPE_RAMP = 0.05; // ocean.CREST_FOAM_SLOPE_RAMP
const float CREST_FOAM_MAX_SCREEN = 9.0; // ocean.CREST_FOAM_MAX_SCREEN
const float GLINT_BROAD_EXP = 42.0;     // ocean.GLINT_BROAD_EXP — 20.8 deg FWHM
const float GLINT_CORE_EXP = 900.0;     // ocean.GLINT_CORE_EXP — glitter
const float GLINT_BROAD_WEIGHT = 0.42;  // ocean.GLINT_BROAD_WEIGHT
const float GLINT_CORE_WEIGHT = 0.95;   // ocean.GLINT_CORE_WEIGHT
const float GLINT_FLOOR = 0.55;         // ocean.GLINT_FLOOR
const float CHOP_WIND_START = 2.0;  // ocean.CHOP_WIND_START
const float CHOP_WIND_FULL = 18.0;  // ocean.CHOP_WIND_FULL
const float CHOP_AMP_SUM = 0.28;    // ocean.CHOP_AMP_SUM
const float SHORE_DEPTH = 6.0;      // ocean.SHORE_FOAM_DEPTH
const float FRESNEL_SHEEN = 0.62;   // ocean.FRESNEL_SHEEN — sky mix cap
const float SKY_BOUNCE = 0.10;      // ocean.SKY_BOUNCE — flat sky dome lift
const float HAZE_START = 280.0;     // ocean.HAZE_START
const float HAZE_END = 420.0;       // ocean.HAZE_END
const float HAZE_MAX = 0.75;        // ocean.HAZE_MAX

varying float v_rel;      // crest height / ceiling, roughly -1 .. 1
varying float v_depth;    // vertex colour R
varying float v_shore;    // vertex colour G
varying float v_seed;     // vertex colour B
varying vec2 v_world;
varying float v_rel0;   // sin(phase) of the 62 m swell: the crest the foam sits on
varying vec2 v_wp;      // warped sample position (smooth: 90 / 250 m cells)
varying vec4 v_gain;    // the four swell-group gains (smooth: 312 m cells)
varying vec2 v_jx;      // d(warp)/dx (the phase gradient the warp adds)
varying vec2 v_jz;      // d(warp)/dz
varying vec3 v_nrm;
varying float v_dist;     // camera distance in metres (horizon haze)
// --- per-frame constants, hoisted out of the fragment stage --------------------
// Each of these depended only on a uniform (wind_speed / wind_dir / light_dir /
// wave_amp / the wave clock), never on the fragment, and the fragment stage
// re-derived them for all ~450k water pixels: two pow(), a cos() and two
// length()/divide pairs per pixel, all on a software rasteriser. They are constant
// across the whole sheet, so the interpolated varying is the same value the pixel
// used to compute (barycentric weights sum to 1).
varying vec4 v_windp;   // xy = wind_vec(), zw = its perpendicular
varying vec4 v_par;     // x = chop_scale()*wave_amp, y = foam cover,
						// z = the 3.4 s shore pulse, w = the swell scale
varying vec3 v_sun_v;   // the sun direction in view space (was normalize+VIEW_MATRIX)
varying vec2 v_patch;   // x = swell_patch, y = lane_patch: 280 m / 90 m noise, exact
						// to interpolate across a 3.3 m cell

// --------------------------------------------------------------------------- noise

// Cheap hash (no sin): 20+ of these per pixel on a software rasteriser adds up.
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec2 wind_vec() {
	float l = length(wind_dir);
	return l > 1.0e-4 ? wind_dir / l : vec2(0.94, 0.34);
}

// ocean.gd: wind_scale()
float wind_scale() {
	return clamp(wind_speed / 10.0, 0.25, 1.6);
}

// ocean.gd: chop_scale() — 0 below 2 m/s, 1 at 18 m/s, convex ramp
float chop_scale() {
	return pow(clamp((wind_speed - CHOP_WIND_START) / (CHOP_WIND_FULL - CHOP_WIND_START), 0.0, 1.0), 1.25);
}

// ---------------------------------------------------------------------------
// Large-scale phase warp (ocean.gd: warp(), WARP_SCALE / WARP_SCALE_B /
// WARP_AMP_A / WARP_AMP_B / WARP_OFF_A..D). Two value-noise lattices displace
// the *sample position* of every swell octave — a 250 m cell for the broad drift
// (12.5 m) and a 90 m cell for the short chop (3.5 m) — so crests of the same
// swell sit metres apart instead of lining up. Phase only: the amplitude sum,
// the local maximum and v_rel are untouched. The tangents below stay analytic
// in the unwarped direction (the warp's own gradient is < 0.1 of a crest slope,
// ~1 deg of normal tilt); ocean.gd carries the full Jacobian because its
// analytic normal is asserted against finite differences there.
// ---------------------------------------------------------------------------
vec2 warp_field(vec2 p) {
	vec2 qa = p * 0.0040;
	vec2 qb = p * 0.0111;
	vec2 a = vec2(vnoise(qa + vec2(11.3, 4.7)) * 2.0 - 1.0,
			vnoise(qa + vec2(63.9, -27.4)) * 2.0 - 1.0) * 12.5;
	vec2 b = vec2(vnoise(qb + vec2(-21.7, 8.9)) * 2.0 - 1.0,
			vnoise(qb + vec2(5.4, 51.2)) * 2.0 - 1.0) * 3.5;
	return a + b;
}

// ---------------------------------------------------------------------------
// Swell-group gain (ocean.gd: amp_mod(), AMP_MOD_SCALE / AMP_MOD_K /
// AMP_MOD_OFFS). Four fixed amplitudes with a fixed phase relationship give an
// even train of equally bright crest lines; real swell arrives in groups — sets
// of tall waves with calmer water between. Each octave reads the same noise
// field at its own offset and gets a gain in [1 - K/2, 1 + K/2]. AMP_NORM
// rescales the sum so the tallest possible crest stays at AMP_SUM * wind_scale.
// ---------------------------------------------------------------------------
float amp_mod(vec2 p, vec2 off) {
	return 1.0 + 0.85 * (vnoise(p * 0.0032 + off) - 0.5);
}

// water_body.set_wave_time() pushes game time; until it is called (time == 0) the
// sea animates from TIME so it is never frozen.
float wave_clock() {
	return (time > 0.0 ? time : TIME) * wave_speed;
}

// --------------------------------------------------------------------------- waves

// One Gerstner component. `scale` carries wind_scale * wave_amp * AMP_NORM for
// the *position*, `nscale` the same for the *tangents* only, `gain` the local
// swell-group multiplier. The split exists because the mesh under-samples the
// short octaves: their geometry is LOD-faded (they would shimmer), but the
// whitecap gate reads the slope, so the shading normal keeps them at full
// amplitude. Dropping them from the normal cost the shader two thirds of its
// whitecaps at gameplay distance (3 % of the frame passed the gate where the
// field's own slope said 10 %).
void gerstner(vec2 dir, float wl, float amp, float steep, vec2 p, float t, float scale,
		float nscale, float gain, inout vec3 pos, inout vec3 tx, inout vec3 tz) {
	float k = TAU_F / wl;
	float omega = sqrt(GRAV * k);
	float ph = k * dot(dir, p) - omega * t;
	float s = sin(ph);
	float c = cos(ph);
	float a = amp * scale * gain;
	float an = amp * scale * nscale * gain;
	float hd = steep / (k * 4.0) * scale * gain;   // horizontal pinch, metres
	float hn = steep / (k * 4.0) * scale * nscale * gain;
	pos.x += hd * dir.x * c;
	pos.z += hd * dir.y * c;
	pos.y += a * s;
	// d/dx and d/dz of the displaced surface (see ocean.gd normal())
	tx.x -= hn * k * dir.x * dir.x * s;
	tx.z -= hn * k * dir.x * dir.y * s;
	tz.x -= hn * k * dir.x * dir.y * s;
	tz.z -= hn * k * dir.y * dir.y * s;
	tx.y += an * k * dir.x * c;
	tz.y += an * k * dir.y * c;
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = w.xz;
	float t = wave_clock();
	float scale = wave_amp * wind_scale() * AMP_NORM;

	// The 420 m grid samples every 3.3 m, so the 4.2 m octave is under-sampled
	// past ~120 m of camera distance; fade it instead of letting it shimmer.
	float cam_dist = length((VIEW_MATRIX * vec4(w, 1.0)).xyz);
	float lod = mix(0.18, 1.0, 1.0 - smoothstep(90.0, 210.0, cam_dist));
	// the chop train is short: its geometry lives in the near field only (the
	// normal keeps it — see gerstner())
	float clod = 1.0 - smoothstep(95.0, 175.0, cam_dist);

	vec3 pos = vec3(p.x, 0.0, p.y);
	vec3 tx = vec3(1.0, 0.0, 0.0);
	vec3 tz = vec3(0.0, 0.0, 1.0);
	// warped sample position: shifts the phase (where a crest sits), not the height
	vec2 wp = p + warp_field(p);
	float g0 = amp_mod(p, vec2(3.1, 7.7));
	float g1 = amp_mod(p, vec2(-19.4, 5.2));
	float g2 = amp_mod(p, vec2(41.0, -12.3));
	float g3 = amp_mod(p, vec2(-7.6, -33.1));
	gerstner(vec2(0.9397, 0.3420), 62.0, 1.10, 0.75, wp, t, scale, 1.0, g0, pos, tx, tz);
	gerstner(vec2(0.8192, -0.5736), 27.0, 0.55, 0.62, wp, t, scale, 1.0, g1, pos, tx, tz);
	gerstner(vec2(0.9848, 0.1736), 11.5, 0.24, 0.45, wp, t, scale, 1.0, g2, pos, tx, tz);
	gerstner(vec2(0.5736, 0.8192), 4.2, 0.09, 0.30, wp, t, scale * lod, 1.0 / max(lod, 0.02), g3,
			pos, tx, tz);

	// wind-aligned chop: ocean.CHOP_WAVES — short wind sea, no phase warp
	float cs = chop_scale() * wave_amp * clod;
	// the per-frame constants the fragment stage used to re-derive per pixel: they
	// depend only on uniforms, so derive them once here instead. `cs_full` is the
	// un-faded chop scale the gate reads (ocean.gd: chop_scale() * wave_amp), `scale`
	// is the swell scale ocean.gd's normal() uses.
	float cs_full = chop_scale() * wave_amp;
	if (cs > 0.0001) {
		vec2 wd = wind_vec();
		float cn = 1.0 / max(clod, 0.02);
		gerstner(vec2(wd.x * cos(-0.384) - wd.y * sin(-0.384),
				wd.x * sin(-0.384) + wd.y * cos(-0.384)), 14.0, 0.14, 0.22, p, t, cs, cn, 1.0, pos, tx, tz);
		gerstner(vec2(wd.x * cos(0.157) - wd.y * sin(0.157),
				wd.x * sin(0.157) + wd.y * cos(0.157)), 9.5, 0.09, 0.22, p, t, cs, cn, 1.0, pos, tx, tz);
		gerstner(vec2(wd.x * cos(0.663) - wd.y * sin(0.663),
				wd.x * sin(0.663) + wd.y * cos(0.663)), 7.0, 0.05, 0.18, p, t, cs, cn, 1.0, pos, tx, tz);
	}

	// ceiling with the group gain at its theoretical peak, so v_rel stays
	// "fraction of the tallest crest this wind can make" and the foam thresholds
	// below keep the same meaning they had before the gain existed.
	float maxh = max(0.001, (AMP_SUM + CHOP_AMP_SUM * cs) * wave_amp * wind_scale());
	v_rel = pos.y / maxh;
	// The 62 m component's own phase (ocean.crest_rel): 1 on its crest, -1 in its
	// trough. The crest foam is gated on this rather than on v_rel, because
	// the summed surface tops out near 0.8 of the theoretical ceiling and a
	// "top 22 % of a crest" gate on v_rel would never open.
	v_rel0 = sin((TAU_F / 62.0) * dot(vec2(0.9397, 0.3420), wp)
			- sqrt(GRAV * (TAU_F / 62.0)) * t);
	v_depth = clamp(COLOR.r, 0.0, 1.0);
	v_shore = clamp(COLOR.g, 0.0, 1.0);
	v_seed = clamp(COLOR.b, 0.0, 1.0);
	v_world = p;
	v_wp = wp;
	v_gain = vec4(g0, g1, g2, g3);
	// d(warp)/d(x), d(warp)/d(z) by central differences, 0.5 m step (ocean.gd:
	// warp_jacobian). The warp cell is 90-250 m, so this is well inside its linear
	// region and interpolates without error.
	const float WE = 0.5;
	v_jx = (warp_field(p + vec2(WE, 0.0)) - warp_field(p - vec2(WE, 0.0))) / (2.0 * WE);
	v_jz = (warp_field(p + vec2(0.0, WE)) - warp_field(p - vec2(0.0, WE))) / (2.0 * WE);
	v_nrm = normalize(cross(tz, tx));
	v_dist = cam_dist;
	// ---- per-frame constants (see the varying block) ---------------------------
	vec2 wdv = wind_vec();
	v_windp = vec4(wdv, -wdv.y, wdv.x);
	v_par = vec4(cs_full,
			pow(clamp((wind_speed - 1.0) / 10.0, 0.15, 1.0), 0.85),
			0.5 + 0.5 * cos(TAU_F * t / 3.4),
			scale);
	v_sun_v = normalize((VIEW_MATRIX * vec4(normalize(light_dir), 0.0)).xyz);
	v_patch = vec2(vnoise(p * 0.0035 + vec2(t * 0.018, -t * 0.012)),
			vnoise(p * 0.011 + vec2(-t * 0.035, t * 0.028)));

	// The grid is baked in world space with an identity node transform, so the
	// world-space delta applies straight to VERTEX (same assumption as before).
	VERTEX.x += pos.x - w.x;
	VERTEX.y += pos.y - w.y;
	VERTEX.z += pos.z - w.z;
}

// ocean.gd: crest_foam_layout() — the 1D break-up of the crest foam along the
// crest tangent. `s` is metres along the tangent, the result 0..1 (0 in a gap, 1
// in the middle of a segment). One 13 m cell carries two segments and two gaps:
//   [seg len1][gap g1][seg len2][gap g2], len1 + len2 + g1 + g2 = 13
// g1, g2 hashed into 1..3 m, the lengths hashed inside 2..7 m and summing to
// 13 - g1 - g2 (7..11 m). A cell starts with a segment and ends with a gap, so
// neighbouring cells never merge: every gap is 1..3 m, every segment 2..7 m. The
// hash is this shader's own (sin-free) so the cells differ by a phase from the
// GDScript, exactly like warp_field; the cell size, the length/gap bounds and the
// feather are the same numbers.
float crest_foam_layout(float s) {
	float c = s / CREST_FOAM_CELL;
	float i = floor(c);
	float x = (c - i) * CREST_FOAM_CELL;
	float h1 = hash21(vec2(i, CREST_FOAM_SALT));
	float h2 = hash21(vec2(i + 0.37, CREST_FOAM_SALT + 1.7));
	float h3 = hash21(vec2(i - 0.71, CREST_FOAM_SALT + 3.1));
	float g1 = CREST_FOAM_GAP_MIN + (CREST_FOAM_GAP_MAX - CREST_FOAM_GAP_MIN) * h1;
	float g2 = CREST_FOAM_GAP_MIN + (CREST_FOAM_GAP_MAX - CREST_FOAM_GAP_MIN) * h2;
	float sumlen = CREST_FOAM_CELL - g1 - g2;
	float lo = max(CREST_FOAM_SEG_MIN, sumlen - CREST_FOAM_SEG_MAX);
	float hi = min(CREST_FOAM_SEG_MAX, sumlen - CREST_FOAM_SEG_MIN);
	float len1 = lo + (hi - lo) * h3;
	float len2 = sumlen - len1;
	float d;
	if (x <= len1) {
		d = min(x, len1 - x);
	} else if (x >= len1 + g1) {
		float e = len1 + g1 + len2;
		d = min(x - (len1 + g1), e - x);
	} else {
		return 0.0;
	}
	if (d <= 0.0) {
		return 0.0;
	}
	return smoothstep(0.0, CREST_FOAM_FEATHER, d);
}

// ocean.gd: crest_foam() — broken white water on the crest top. `rel` is v_rel0
// (the 62 m component's own sin(phase)), `slope` is the per-pixel surface slope
// the whitecap gate already computed, jx/jz are the varyings of warp_field's
// Jacobian (so the tangent follows the bent crest). Four conditions must hold:
// slope > WHITECAP_SLOPE, rel > CREST_FOAM_REL (top 22 % of the crest) with the
// ribbon hugging the apex (|cos| = sqrt(1 - rel^2) < CREST_FOAM_RIDGE), a layout
// segment under the point along the local crest tangent, and a favourable
// crest-set patch. Alpha is CREST_FOAM_ALPHA_LO..HI, never the whitecap alpha.
float crest_foam_field(vec2 p, float t, float rel, vec2 jx, vec2 jz, float slope) {
	if (rel < CREST_FOAM_REL || slope <= WHITECAP_SLOPE) {
		return 0.0;
	}
	float sgate = smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE + CREST_FOAM_SLOPE_RAMP, slope);
	float cs = sqrt(max(0.0, 1.0 - rel * rel));         // |cos(phase)| at the crest
	float ridge = 1.0 - smoothstep(CREST_FOAM_RIDGE_IN, CREST_FOAM_RIDGE, cs);
	if (ridge <= 0.0) {
		return 0.0;
	}
	// local crest tangent: perpendicular to the gradient of the dominant swell
	// phase with the warp Jacobian folded in (ocean.crest_tangent)
	vec2 d0 = vec2(0.9397, 0.3420);
	vec2 g = vec2(d0.x + dot(d0, jx), d0.y + dot(d0, jz));
	float gl = length(g);
	g = gl > 1.0e-5 ? g / gl : d0;
	vec2 tang = vec2(-g.y, g.x);
	float s = dot(p, tang) + t * CREST_FOAM_DRIFT;
	float seg = crest_foam_layout(s);
	if (seg <= 0.0) {
		return 0.0;
	}
	float across = dot(p, g);
	float patch = smoothstep(CREST_FOAM_PATCH_LO, CREST_FOAM_PATCH_HI,
			vnoise(vec2(s * CREST_FOAM_PATCH, across * CREST_FOAM_PATCH * 1.3)
			+ vec2(t * 0.021, CREST_FOAM_SALT)));
	if (patch <= 0.0) {
		return 0.0;
	}
	float top = smoothstep(CREST_FOAM_REL, CREST_FOAM_REL + CREST_FOAM_REL_SOFT, rel);
	float wind_gain = 0.55 + 0.45 * smoothstep(2.0, 12.0, wind_speed);
	return clamp(top * ridge * sgate * seg * patch * wind_gain, 0.0, 1.0);
}

// ocean.gd: slope() evaluated per pixel. The interpolated vertex normal is fatal
// for the whitecap gate: a crest is 11.5 m long and the grid cell is 3.3 m, so the
// average of the four corner normals at a cell centre is far too flat. Measured at
// wind 16, 22 % of the water is steep enough to foam but only 5.8 % of cell centres
// kept that slope after averaging — the 4x loss that left the frame foam-free while
// the mask covered 10 % of the sea. The warp and the group gains arrive as varyings
// (smooth at 90-312 m), so this costs seven sin/cos pairs and no extra noise.
// One wave component's contribution to the two surface tangents (ocean.gd
// normal()): the horizontal pinch enters tx.x / tx.z / tz.x / tz.z, the height
// enters tx.y / tz.y. gx / gz are d(phi)/d(x), d(phi)/d(z) over k, i.e. the wave
// direction with the warp Jacobian folded in.
void jac_add(vec2 dir, float wl, float amp, float steep, float gain, float scale, vec2 q,
		float t, vec2 gxgz, inout vec3 tx, inout vec3 tz) {
	float k = TAU_F / wl;
	float ph = k * dot(dir, q) - sqrt(GRAV * k) * t;
	float s = sin(ph);
	float c = cos(ph);
	float a = amp * scale * gain;
	float hd = steep / (k * 4.0) * scale * gain;   // horizontal pinch, metres
	float gx = gxgz.x;
	float gz = gxgz.y;
	tx.x -= hd * k * gx * gx * s;
	tx.z -= hd * k * gx * gz * s;
	tz.x -= hd * k * gz * gx * s;
	tz.z -= hd * k * gz * gz * s;
	tx.y += a * k * gx * c;
	tz.y += a * k * gz * c;
}

// ocean.gd: slope() evaluated per pixel — the tangent of the angle between the
// displaced surface and the horizontal. The interpolated vertex normal cannot do
// this: a crest is 11.5 m long, the grid cell is 3.3 m, and averaging four corner
// normals at a cell centre is fatal (measured at wind 16: 22 % of the water is
// steep enough to foam, only 5.8 % of cell centres kept that slope). The pinch
// matters twice over — it drops n_y on the crest face and its off-diagonal terms
// tilt the tangents, which is what makes a cap sit on the crest. The warp and the
// group gains arrive as varyings (smooth at 90-312 m), so this costs seven
// sin/cos pairs and no extra noise per pixel.
float surface_slope(vec2 p, vec2 wp, float t, vec4 gain, vec2 jx, vec2 jz, bool short_bands) {
	float scale = v_par.w;
	vec3 tx = vec3(1.0, 0.0, 0.0);
	vec3 tz = vec3(0.0, 0.0, 1.0);
	vec2 d0 = vec2(0.9397, 0.3420);
	vec2 d1 = vec2(0.8192, -0.5736);
	vec2 d2 = vec2(0.9848, 0.1736);
	vec2 d3 = vec2(0.5736, 0.8192);
	jac_add(d0, 62.0, 1.10, 0.75, gain.x, scale, wp, t, vec2(d0.x + dot(d0, jx), d0.y + dot(d0, jz)), tx, tz);
	jac_add(d1, 27.0, 0.55, 0.62, gain.y, scale, wp, t, vec2(d1.x + dot(d1, jx), d1.y + dot(d1, jz)), tx, tz);
	jac_add(d2, 11.5, 0.24, 0.45, gain.z, scale, wp, t, vec2(d2.x + dot(d2, jx), d2.y + dot(d2, jz)), tx, tz);
	if (short_bands) {
		jac_add(d3, 4.2, 0.09, 0.30, gain.w, scale, wp, t, vec2(d3.x + dot(d3, jx), d3.y + dot(d3, jz)), tx, tz);
	}
	float cs = v_par.x;
	if (short_bands && cs > 0.0001) {
		vec2 wd = v_windp.xy;
		vec2 c0 = vec2(wd.x * cos(-0.384) - wd.y * sin(-0.384), wd.x * sin(-0.384) + wd.y * cos(-0.384));
		vec2 c1 = vec2(wd.x * cos(0.157) - wd.y * sin(0.157), wd.x * sin(0.157) + wd.y * cos(0.157));
		vec2 c2 = vec2(wd.x * cos(0.663) - wd.y * sin(0.663), wd.x * sin(0.663) + wd.y * cos(0.663));
		jac_add(c0, 14.0, 0.14, 0.22, cs, 1.0, p, t, c0, tx, tz);
		jac_add(c1, 9.5, 0.09, 0.22, cs, 1.0, p, t, c1, tx, tz);
		jac_add(c2, 7.0, 0.05, 0.18, cs, 1.0, p, t, c2, tx, tz);
	}
	vec3 n = cross(tz, tx);
	return length(n.xz) / max(abs(n.y), 0.05);
}

// ------------------------------------------------------------------------ fragment

void fragment() {
	float t = wave_clock();
	vec2 wdir = v_windp.xy;
	vec2 wperp = v_windp.zw;

	// --- micro ripple normal: 3-tap value-noise derivative, world space --------
	vec2 q = v_world * 1.6 + wdir * (t * 0.45);
	const float DE = 0.30;
	float n0 = vnoise(q);
	float gx = (vnoise(q + vec2(DE, 0.0)) - n0) / DE;
	float gz = (vnoise(q + vec2(0.0, DE)) - n0) / DE;
	vec3 n = normalize(v_nrm);
	n.x -= gx * 0.055;
	n.z -= gz * 0.055;
	n = normalize(n);
	vec3 nv = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	NORMAL = nv;
	vec3 vd = normalize(VIEW);
	float ndv = clamp(dot(nv, vd), 0.0, 1.0);

	// --- slope: the whitecap gate (ocean.gd: slope()) ---------------------------
	// slope = |n.xz| / n.y of the displaced vertex normal — the tangent of the
	// angle between the surface and the horizontal.
	vec3 vn = normalize(v_nrm);
	// The gate reads the *swell's* slope (62 / 27 / 11.5 m): a whitecap sits on the
	// face of a swell crest, and gating on the short chop as well made the covered
	// area a fractal crust of 1-2 px specks that never read as foam. The short
	// bands still tilt the shading normal; they just do not decide where a cap is.
	// The gate is raised to WHITECAP_GATE_POWER (ocean.gd): a whitecap is where the
	// swell is at its steepest, not any steep face. Linear, the gate covered the
	// whole upper face of every crest and the sea read as a wash.
	float slope = surface_slope(v_world, v_wp, t, v_gain, v_jx, v_jz, true);
	float wgate = pow(smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE_FULL, slope), WHITECAP_GATE_POWER);

	// --- fresnel reflection of the sky colour ----------------------------------
	// 0.02 head-on .. 1.0 at grazing. The sheen is capped at FRESNEL_SHEEN: a
	// full-strength sheen desaturates the sea to charcoal at the game's grazing pitch.
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// --- depth colour ramp + pale turquoise over the last ~6 m ---------------
	float d = clamp(v_depth, 0.0, 1.0);
	vec3 base = mix(shallow_color, deep_color, smoothstep(0.03, 0.58, d));
	float reef = 1.0 - smoothstep(0.0, 0.55, d);
	base = mix(base, reef_color, reef * 0.40);
	// fresnel sheen + the flat sky bounce the water keeps looking straight down
	vec3 col = mix(base, sky_color, clamp(fres * FRESNEL_SHEEN + SKY_BOUNCE, 0.0, 1.0));

	// swell shading: troughs sit in their own shadow and go deeper blue, crests
	// pick up green from the light coming through them, so the 62 m swell reads
	// as a shape even where the lighting is flat.
	// The swing is now 1.75x (it used to be 1.36x): the phase warp and the swell
	// groups break the crest lines up, so the wider range no longer reads as paint.
	float swell = smoothstep(-0.40, 0.32, v_rel);
	col *= mix(vec3(0.62, 0.71, 1.08), vec3(1.24, 1.27, 1.05), swell);

	// --- sun: wide Schlick lobe + a tight glitter core ---------------------------
	// The broad lobe is GLINT_BROAD_EXP = 42 -> 20.8 deg full width at half
	// maximum (ocean.gd: glint_width_deg()), about 21 m of water at the gameplay
	// camera: a sun path the eye resolves instead of a sparkle on one pixel. The
	// 900 exponent core adds glitter on top. The two noise gates modulate it but
	// never below GLINT_FLOOR, so the path survives between the bright spots.
	vec3 Lv = v_sun_v;
	vec3 H = normalize(Lv + vd);
	float ndl = clamp(dot(nv, Lv), 0.0, 1.0);
	float ndh = clamp(dot(nv, H), 0.0, 1.0);

	// wind lanes: stretched along the wind, seeded per vertex so they do not
	// repeat, drifting with the weather
	float along = dot(v_world, wdir);
	float across = dot(v_world, wperp);
	float streak_n = vnoise(vec2(across * 0.42, along * 0.05)
			+ vec2(v_seed * 11.0 - t * 0.30, -t * 0.55));
	float sparkle = smoothstep(0.35, 0.85, streak_n);
	float glint_n = vnoise(vec2(along * 0.075, across * 0.062) + vec2(-t * 0.42, t * 0.31));
	float glint_gate = smoothstep(0.22, 0.60, glint_n);
	float spec = pow(ndh, GLINT_BROAD_EXP) * GLINT_BROAD_WEIGHT
			+ pow(ndh, GLINT_CORE_EXP) * GLINT_CORE_WEIGHT;
	spec *= mix(0.55, 1.30, sparkle);
	spec *= mix(GLINT_FLOOR, 1.15, glint_gate);
	vec3 emis = sun_color * spec;
	// (the foam term below multiplies this down: white water scatters the sun
	// instead of mirroring it, and a glint painted over a whitecap is what made
	// the foam read as another sun streak)

	// --- foam: bright white water with the mask as alpha -------------------------
	// Wave 8. The mask was always computed; the frame was foam-free because the
	// colour (0.78/0.83/0.82) was then mixed in at 85 % strength and dimmed
	// again, so the brightest cap ever reached 0.66 of its own colour against a
	// 0.02..0.13 sea.
	// Now the mask drives alpha through FOAM_ALPHA_LO/HI and the colour is
	// ocean.FOAM_COLOR (every channel > 0.80), with a little self-emission so the
	// foam is lit by the whole sky dome and not only by the sun.
	float cover = v_par.y;
	// crest foam: the slope gate above decides WHERE, the height gate how much of
	// the wave face shows white (ocean.gd: whitecap()). Same 0.48 / 0.76 height
	// window. The break-up runs at ~1.1 m cells (v_world * 0.92): at the gameplay
	// camera one cell is ~10 px, so a cap is a patch, not a speck.
	float raw = clamp((v_rel - CREST_THRESHOLD) / (CREST_FULL - CREST_THRESHOLD), 0.0, 1.0);
	float fn = vnoise(v_world * 0.92 + vec2(t * 0.55, -t * 0.40));
	// stretched along the crest (0.075/m across, 0.30/m along): a cap is a short
	// dash on the crest, not a ribbon running the whole length of it
	float dash_n = vnoise(vec2(along * 0.30, across * 0.075) + vec2(t * 0.22, -t * 0.17));
	float mask_n = smoothstep(0.34, 0.84, fn * 0.52 + dash_n * 0.48 + raw * 0.22);
	// The same window ocean.whitecap() uses: 0.70/0.30 on the height gate and
	// 0.72/0.28 on the break-up. A lower pair left the shader's mask topping out
	// at 0.53, i.e. never opaque, while the CPU mask saturated — the two halves
	// have to saturate together or the published coverage and the frame disagree.
	float crest = wgate * (0.70 + 0.30 * raw) * (0.72 + 0.28 * mask_n) * cover * foam_amount;
	// a ~280 m noise mask breaks the 62 m crest lines into drift patches; both are
	// smooth at 90 m and 280 m, so they arrive from the vertex stage (v_patch)
	float swell_patch = v_patch.x;
	float lane_patch = v_patch.y;
	float patch = clamp(smoothstep(0.30, 0.66, swell_patch) * 0.55
			+ smoothstep(0.25, 0.75, lane_patch) * 0.65, 0.0, 1.0);
	crest *= mix(0.78, 1.0, patch);
	// crest foam (ocean.crest_foam): broken white water on the crest top — only
	// where the slope gate is open, inside the top 22 % of a crest, in 2..7 m
	// segments along the local crest tangent. Kept out of the whitecap mask on
	// purpose: it is a softer, feathered alpha (0.20..0.45), not a breaking cap.
	float crest_foam = crest_foam_field(v_world, t, v_rel0, v_jx, v_jz, slope);
	float crest_foam_a = crest_foam > 0.0
			? mix(CREST_FOAM_ALPHA_LO, CREST_FOAM_ALPHA_HI, crest_foam) : 0.0;

	// shore band: G channel (ocean.shore_band), wobbled so it never reads as an
	// outline. 6 m of water fades to nothing, the visible band is 3-6 m wide.
	float wob = 0.5 + 0.25 * sin(v_world.x * 0.19 + t * 0.07)
			+ 0.25 * sin(v_world.y * 0.17 - v_world.x * 0.08 + t * 0.11);
	float gw = clamp(v_shore + (wob - 0.5) * 0.13, 0.0, 1.0);
	float shore = smoothstep(0.10, 0.62, gw);
	float pulse = v_par.z;                                              // ocean.gd: 3.4 s
	shore *= (0.55 + 0.45 * pulse) * (0.40 + 0.60 * smoothstep(-0.25, 0.55, v_rel))
			* smoothstep(0.15, 0.65, fn);

	// foam lanes aligned with the wind (spindrift): white water dragged along the
	// wind *inside* a breaking cap. Multiplied by the crest so the lanes never
	// become a foam field of their own — that inflated the covered area and made
	// the sea read as pale streaks instead of caps.
	float streak_foam = smoothstep(0.70, 0.96, streak_n) * smoothstep(4.5, 13.0, wind_speed)
			* patch * smoothstep(0.30, 0.65, crest) * 0.35;

	// one alpha for every foam source; the remap gives the caps an opaque core
	float foam_mask = clamp(crest + shore * 0.60 + streak_foam, 0.0, 1.0);
	float foam_a = max(smoothstep(FOAM_ALPHA_LO, FOAM_ALPHA_HI, foam_mask), crest_foam_a);
	col = mix(col, foam_color, foam_a);
	emis *= 1.0 - FOAM_SPEC_KILL * foam_a;
	emis += foam_color * foam_a * FOAM_EMIT;

	// --- subsurface scatter: thin crests glow emerald when lit -------------------
	// faded out under the foam, so a whitecap stays white instead of going green
	float sss = smoothstep(0.15, 0.95, v_rel) * (0.18 + 0.82 * pow(ndl, 1.2)) * (0.30 + 0.70 * (1.0 - ndv));
	emis += vec3(0.10, 0.52, 0.40) * sss * (0.35 + 0.45 * smoothstep(0.30, 0.66, dash_n)) * (1.0 - foam_a);

	// --- horizon haze: the far rim blends into the sky band ----------------------
	float haze = HAZE_MAX * pow(clamp((v_dist - HAZE_START) / (HAZE_END - HAZE_START), 0.0, 1.0), 2.0);
	col = mix(col, haze_color, haze);

	ALBEDO = col;
	EMISSION = emis;
	SPECULAR = 0.5;
	ROUGHNESS = mix(0.055, 0.30, clamp(foam_a, 0.0, 1.0));
	METALLIC = 0.0;
}
