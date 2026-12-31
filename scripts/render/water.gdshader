shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

// ---------------------------------------------------------------------------
// Plunder Tides ocean.
//
// The wave field is defined in scripts/render/ocean.gd; every number in the
// WAVES block below is mirrored there and checked by tests/test_ocean.gd:
//
//   component  dir (x, z)          wavelength   amp    steep
//   0          ( 0.9397,  0.3420)  62.0 m       0.42   0.55
//   1          ( 0.8192, -0.5736)  27.0 m       0.28   0.50
//   2          ( 0.9848,  0.1736)  11.5 m       0.20   0.45
//   3          ( 0.5736,  0.8192)   4.2 m       0.10   0.30
//
// Amplitudes sum to 1.00 m at wind 10 m/s and are scaled by
// clamp(wind_speed / 10, 0.25, 1.6) exactly like ocean.gd's wind_scale().
// Phase uses deep-water dispersion (omega = sqrt(9.81 * k)) so the four octaves
// travel at the speeds their wavelengths imply, and the horizontal pinch of a
// component is steep / (k * 4) metres — crest sharpening without loops.
//
// Vertex colour (baked by scripts/render/water_body.gd):
//   R = depth       0 at the waterline .. 1 at 18 m of water
//   G = shore band  1 within 1 m of the waterline, 0 by 25 m
//   B = streak seed 0..1 so wind foam lanes vary along the coast
// ---------------------------------------------------------------------------

// ----- palette ---------------------------------------------------------------
// Deep water used to sit at (0.014, 0.078, 0.140): the troughs rendered at 10 %
// luminance and the sea read as a black void under a few white glints (measured
// luma_med 24.8 / 255 at dist 120). The ramp is lifted so the troughs keep their
// hue but stay above the toe of the curve; the *relative* swell shading carries
// the shape instead of sheer darkness.
uniform vec3 deep_color : source_color = vec3(0.032, 0.108, 0.170);
uniform vec3 shallow_color : source_color = vec3(0.072, 0.300, 0.292);
uniform vec3 reef_color : source_color = vec3(0.200, 0.620, 0.575);
uniform vec3 sky_color : source_color = vec3(0.260, 0.430, 0.510);
uniform vec3 sun_color : source_color = vec3(1.000, 0.930, 0.800);
uniform vec3 foam_color : source_color = vec3(0.780, 0.830, 0.820);

// ----- wave / weather --------------------------------------------------------
uniform float wave_amp = 1.0;       // multiplier on the ocean.gd amplitude sum
uniform float wave_speed = 1.0;     // wave clock multiplier while `time` is 0
uniform float foam_amount = 0.70;
// Direction *towards* the sun. Stylised for the top-down camera: 30 deg up and a
// little west of north, so the specular band lands in the upper half of the frame
// and the flat sea sits ~15 deg off the peak (a glitter path, not a white sheet).
// The shadow-casting DirectionalLight3D in main.gd is behind the camera at 62 deg;
// a highlight from there can never be seen from a 56 deg pitch camera.
uniform vec3 light_dir = vec3(0.180, 0.500, -0.847);
uniform float wind_speed = 10.0;    // m/s
uniform vec2 wind_dir = vec2(0.940, 0.342);
uniform float time = 0.0;           // > 0: drives the wave clock (set_wave_time)

const float TAU_F = 6.283185307;
const float GRAV = 9.81;

varying float v_rel;      // crest height / local maximum, -1 .. 1
varying float v_depth;    // vertex colour R
varying float v_shore;    // vertex colour G
varying float v_seed;     // vertex colour B
varying vec2 v_world;
varying vec3 v_nrm;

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

// ---------------------------------------------------------------------------
// Large-scale phase warp (ocean.gd: warp(), WARP_SCALE / WARP_SCALE_B /
// WARP_AMP_A / WARP_AMP_B / WARP_OFF_A..D). The four phase-locked Gerstner
// components put a crest line every 62 m with no variation, which reads as
// corduroy from chart distance; the per-fragment foam mask did not hide it.
// Two value-noise lattices displace the *sample position* of every octave — a
// 250 m cell for the broad drift (12.5 m) and a 90 m cell for the short chop
// (3.5 m) — so crests of the same swell sit metres apart instead of lining up.
// Phase only: the amplitude sum, the local maximum and v_rel are untouched. The
// tangents below stay analytic in the unwarped direction (the warp's own
// gradient is <0.1 of a crest slope, ~1 deg of normal tilt); ocean.gd carries
// the full Jacobian because its analytic normal is asserted against finite
// differences there.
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
// rescales the sum so the tallest possible crest stays at AMP_SUM * wind_scale:
// groups, not a higher sea (the map marker sits just above that height).
// ---------------------------------------------------------------------------
const float AMP_NORM = 0.7018;

float amp_mod(vec2 p, vec2 off) {
	return 1.0 + 0.85 * (vnoise(p * 0.0032 + off) - 0.5);
}

// water_body.set_wave_time() pushes game time; until it is called (time == 0) the
// sea animates from TIME so it is never frozen.
float wave_clock() {
	return (time > 0.0 ? time : TIME) * wave_speed;
}

// --------------------------------------------------------------------------- waves

// One Gerstner component. Adds to the displaced position and to both surface
// tangents; `scale` carries wind_scale * wave_amp * AMP_NORM, `gain` the local
// swell-group multiplier and the LOD fade.
void gerstner(vec2 dir, float wl, float amp, float steep, vec2 p, float t, float scale,
		float gain, inout vec3 pos, inout vec3 tx, inout vec3 tz) {
	float k = TAU_F / wl;
	float omega = sqrt(GRAV * k);
	float ph = k * dot(dir, p) - omega * t;
	float s = sin(ph);
	float c = cos(ph);
	float a = amp * scale * gain;
	float hd = steep / (k * 4.0) * scale * gain;   // horizontal pinch, metres
	pos.x += hd * dir.x * c;
	pos.z += hd * dir.y * c;
	pos.y += a * s;
	// d/dx and d/dz of the displaced surface (see ocean.gd normal())
	tx.x -= hd * k * dir.x * dir.x * s;
	tx.z -= hd * k * dir.x * dir.y * s;
	tz.x -= hd * k * dir.x * dir.y * s;
	tz.z -= hd * k * dir.y * dir.y * s;
	tx.y += a * k * dir.x * c;
	tz.y += a * k * dir.y * c;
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

	vec3 pos = vec3(p.x, 0.0, p.y);
	vec3 tx = vec3(1.0, 0.0, 0.0);
	vec3 tz = vec3(0.0, 0.0, 1.0);
	// warped sample position: shifts the phase (where a crest sits), not the height
	vec2 wp = p + warp_field(p);
	float g0 = amp_mod(p, vec2(3.1, 7.7));
	float g1 = amp_mod(p, vec2(-19.4, 5.2));
	float g2 = amp_mod(p, vec2(41.0, -12.3));
	float g3 = amp_mod(p, vec2(-7.6, -33.1));
	gerstner(vec2(0.9397, 0.3420), 62.0, 0.42, 0.55, wp, t, scale, g0, pos, tx, tz);
	gerstner(vec2(0.8192, -0.5736), 27.0, 0.28, 0.50, wp, t, scale, g1, pos, tx, tz);
	gerstner(vec2(0.9848, 0.1736), 11.5, 0.20, 0.45, wp, t, scale, g2, pos, tx, tz);
	gerstner(vec2(0.5736, 0.8192), 4.2, 0.10, 0.30, wp, t, scale * lod, g3, pos, tx, tz);

	// local maximum with the group gain at its theoretical peak, so v_rel stays
	// "fraction of the tallest crest this wind can make" and the foam thresholds
	// below keep the same meaning they had before the gain existed.
	float maxh = (0.42 + 0.28 + 0.20 + 0.10 * lod) * scale / AMP_NORM;
	v_rel = pos.y / max(maxh, 0.001);
	v_depth = clamp(COLOR.r, 0.0, 1.0);
	v_shore = clamp(COLOR.g, 0.0, 1.0);
	v_seed = clamp(COLOR.b, 0.0, 1.0);
	v_world = p;
	v_nrm = normalize(cross(tz, tx));

	// The grid is baked in world space with an identity node transform, so the
	// world-space delta applies straight to VERTEX (same assumption as before).
	VERTEX.x += pos.x - w.x;
	VERTEX.y += pos.y - w.y;
	VERTEX.z += pos.z - w.z;
}

// ------------------------------------------------------------------------ fragment

void fragment() {
	float t = wave_clock();
	vec2 wdir = wind_vec();
	vec2 wperp = vec2(-wdir.y, wdir.x);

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
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// --- depth colour ramp + pale turquoise over the last ~6 m (6 / 18 = 0.33) ---
	float d = clamp(v_depth, 0.0, 1.0);
	vec3 base = mix(shallow_color, deep_color, smoothstep(0.03, 0.58, d));
	// The reef ring used to be `1 - smoothstep(0, 0.30, d)`, i.e. 5.4 m of water --
	// roughly one vertex on the 3.3 m grid, so the turquoise shelf ended on a hard
	// stepped edge. At 0.55 (9.9 m) the band spans three grid cells and reads as a
	// shelf fading into the deep instead of a glowing outline.
	float reef = 1.0 - smoothstep(0.0, 0.55, d);
	base = mix(base, reef_color, reef * 0.45);
	// fresnel-weighted sky sheen on top of the depth mix. Kept under half: a full-strength
	// sheen desaturates the sea to charcoal at the game's grazing pitch (measured 0.08 HSV
	// saturation before the tune) and the white strokes read as paint on grey.
	vec3 col = mix(base, sky_color, clamp(fres, 0.0, 1.0) * 0.52);
	// swell shading: troughs sit in their own shadow and go deeper blue, crests pick
	// up green from the light coming through them, so the 62 m swell reads as a
	// shape even where the lighting is flat. The swing is deliberately narrow: at
	// 0.72..1.20 luminance the sea striped into white brush strokes.
	float swell = smoothstep(-0.55, 0.35, v_rel);
	col *= mix(vec3(0.80, 0.87, 1.06), vec3(1.09, 1.13, 1.02), swell);

	// --- sun: hard Schlick highlight + glitter break-up --------------------------
	vec3 L = normalize(light_dir);
	vec3 Lv = normalize((VIEW_MATRIX * vec4(L, 0.0)).xyz);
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
	float spec = pow(ndh, 96.0) * 0.32 + pow(ndh, 900.0) * 1.15;
	spec *= 0.55 + 0.75 * sparkle;
	// A smooth normal along a crest makes the highlight a continuous ribbon painted
	// over the whole swell; the mid-scale glint gate breaks it into sun glitter.
	float glint = vnoise(vec2(along * 0.075, across * 0.062) + vec2(-t * 0.42, t * 0.31));
	spec *= 0.30 + 0.90 * smoothstep(0.22, 0.60, glint);
	vec3 emis = sun_color * spec;

	// --- foam -------------------------------------------------------------------
	float cover = clamp((wind_speed - 1.0) / 16.0, 0.12, 1.0);
	// crest foam: same relative height thresholds as ocean.gd crest() (0.48 / 0.76).
	// At 0.55 / 0.85 the sea measured 0.6 % foam coverage at wind 10 -- no whitecap
	// detail at all at chart distance, the water read as a flat sheet. At 0.42 the
	// opposite happened: 11 % coverage of continuous ribbons. The threshold alone
	// cannot fix it, because the break-up noise was 0.7 m -- sub-pixel at dist 120,
	// so a whole 62 m crest foamed as one unbroken line. `dash` adds the missing
	// mid-scale (12 m along the wind, 20 m across) so crests foam in dashes.
	float raw = clamp((v_rel - 0.48) / 0.28, 0.0, 1.0);
	float fn = vnoise(v_world * 1.45 + vec2(t * 0.55, -t * 0.40));
	float dash_n = vnoise(vec2(along * 0.16, across * 0.10) + vec2(t * 0.22, -t * 0.17));
	// The gate is deliberately steep and dash-dominated: `fn` alone is 0.7 m (sub-pixel
	// at chart distance) so a whole crest used to foam as one unbroken ribbon.
	float crest = pow(raw, 0.55)
			* smoothstep(0.46, 0.64, fn * 0.22 + dash_n * 0.58 + raw * 0.28) * cover;
	// The 62 m swell puts a crest line every 62 m in a perfectly regular rhythm
	// across the whole sheet, and from chart distance that reads as diagonal stripes
	// painted on the sea. A ~280 m noise mask breaks the lines into drift patches.
	float swell_patch = vnoise(v_world * 0.0035 + vec2(t * 0.018, -t * 0.012));
	// ... and the wind lanes varied only ALONG their length, so at wind 10 they ran
	// for hundreds of metres as unbroken parallel ribbons -- the "corduroy" reading
	// (measured: turning foam_amount to 0 removes every parallel light line). One
	// patch field now cuts all three open-water terms into drifting patches. The
	// shore band is deliberately not masked: surf stays continuous along the beach.
	float lane_patch = vnoise(v_world * 0.011 + vec2(-t * 0.035, t * 0.028));
	float patch = clamp(smoothstep(0.30, 0.66, swell_patch) * 0.55
			+ smoothstep(0.25, 0.75, lane_patch) * 0.65, 0.0, 1.0);
	crest *= mix(0.25, 1.0, patch);

	// whitecaps: intermittent patches above 8 m/s, density grows with the wind
	float wc_gate = smoothstep(7.5, 10.0, wind_speed) * clamp((wind_speed - 7.5) / 7.0, 0.0, 1.0);
	float wc_n = vnoise(vec2(across * 0.16, along * 0.055) + vec2(3.1, -t * 0.16));
	float wc = wc_gate * smoothstep(0.52, 0.78, wc_n) * mix(0.35, 1.0, smoothstep(-0.05, 0.45, v_rel))
			* mix(0.22, 1.0, patch);

	// shore band: G channel, wobbled so it never reads as an outline
	float wob = 0.5 + 0.25 * sin(v_world.x * 0.19 + t * 0.07)
			+ 0.25 * sin(v_world.y * 0.17 - v_world.x * 0.08 + t * 0.11);
	float gw = clamp(v_shore + (wob - 0.5) * 0.13, 0.0, 1.0);
	float shore = smoothstep(0.945, 0.997, gw);
	float pulse = 0.5 + 0.5 * cos(TAU_F * t / 3.4);          // ocean.gd: 3.4 s
	// the wash breathes with the swell and breaks into patches along the coast
	shore *= (0.50 + 0.50 * pulse) * (0.45 + 0.55 * smoothstep(-0.25, 0.55, v_rel))
			* smoothstep(0.20, 0.70, wc_n);

	// foam lanes aligned with the wind (spindrift), stronger as it blows
	float streak_foam = smoothstep(0.66, 0.94, streak_n) * smoothstep(4.5, 13.0, wind_speed) * patch;

	float foam = clamp(crest + wc + shore + streak_foam, 0.0, 1.0) * foam_amount;
	col = mix(col, foam_color, clamp(foam, 0.0, 1.0) * 0.85);

	// --- subsurface scatter: thin crests glow emerald when lit -------------------
	float sss = smoothstep(0.10, 0.95, v_rel) * pow(ndl, 1.4) * (0.30 + 0.70 * (1.0 - ndv));
	emis += vec3(0.08, 0.44, 0.33) * sss * (0.10 + 0.18 * smoothstep(0.30, 0.66, dash_n));

	ALBEDO = col;
	EMISSION = emis;
	SPECULAR = 0.5;
	ROUGHNESS = mix(0.055, 0.30, clamp(foam, 0.0, 1.0));
	METALLIC = 0.0;
}