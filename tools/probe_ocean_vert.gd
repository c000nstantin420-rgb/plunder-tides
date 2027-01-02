extends SceneTree
## Ocean cost split, part 2 (tools/probe_ocean_vert.gd): is the water sheet's cost
## its VERTEX SHADER or its vertex COUNT?
##
##   full         shipped sheet + shipped shader
##   cheap_vert   same 16641-vert mesh + the same fragment body, but vertex() is a
##                passthrough (varyings pinned to plausible constants). Times the
##                vertex stage alone.
##   cheap_frag   same mesh + shipped vertex(), trivial fragment. Times the fragment.
##   coarse       shipped shader, cell 48. Times the vertex count.
##
## Usage: DISPLAY=:99 godot --path . --script tools/probe_ocean_vert.gd -- frames=20

const REAL_SHADER_PATH := "res://scripts/render/water.gdshader"

# The shipped shader with vertex() replaced by a passthrough. Varyings are given
# constant values so the fragment stage still runs all of its work.
const CHEAP_VERT := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;

uniform vec3 deep_color : source_color = vec3(0.020, 0.090, 0.130);
uniform vec3 shallow_color : source_color = vec3(0.100, 0.350, 0.380);
uniform vec3 reef_color : source_color = vec3(0.200, 0.620, 0.580);
uniform vec3 sky_color : source_color = vec3(0.260, 0.430, 0.510);
uniform vec3 sun_color : source_color = vec3(1.000, 0.930, 0.800);
uniform vec3 foam_color : source_color = vec3(0.890, 0.930, 0.930);
uniform vec3 haze_color : source_color = vec3(0.620, 0.660, 0.720);
uniform float wave_amp = 1.0;
uniform float wave_speed = 1.0;
uniform float foam_amount = 1.0;
uniform vec3 light_dir = vec3(0.180, 0.500, -0.847);
uniform float wind_speed = 10.0;
uniform vec2 wind_dir = vec2(0.940, 0.342);
uniform float time = 0.0;

const float TAU_F = 6.283185307;
const float GRAV = 9.81;
const float AMP_SUM = 1.98;
const float AMP_NORM = 0.7018;
const float CREST_THRESHOLD = 0.48;
const float CREST_FULL = 0.76;
const float WHITECAP_SLOPE = 0.275;
const float WHITECAP_SLOPE_FULL = 0.385;
const float WHITECAP_GATE_POWER = 2.5;
const float FOAM_ALPHA_LO = 0.14;
const float FOAM_ALPHA_HI = 0.52;
const float FOAM_EMIT = 0.90;
const float FOAM_SPEC_KILL = 0.85;
const float CREST_FOAM_REL = 0.78;
const float CREST_FOAM_REL_SOFT = 0.05;
const float CREST_FOAM_RIDGE = 0.34;
const float CREST_FOAM_RIDGE_IN = 0.26;
const float CREST_FOAM_CELL = 13.0;
const float CREST_FOAM_SEG_MIN = 2.0;
const float CREST_FOAM_SEG_MAX = 7.0;
const float CREST_FOAM_GAP_MIN = 1.0;
const float CREST_FOAM_GAP_MAX = 3.0;
const float CREST_FOAM_FEATHER = 0.45;
const float CREST_FOAM_ALPHA_LO = 0.20;
const float CREST_FOAM_ALPHA_HI = 0.45;
const float CREST_FOAM_DRIFT = 0.35;
const float CREST_FOAM_SALT = 27.3;
const float CREST_FOAM_PATCH = 0.045;
const float CREST_FOAM_PATCH_LO = 0.18;
const float CREST_FOAM_PATCH_HI = 0.50;
const float CREST_FOAM_SLOPE_RAMP = 0.05;
const float GLINT_BROAD_EXP = 42.0;
const float GLINT_CORE_EXP = 900.0;
const float GLINT_BROAD_WEIGHT = 0.42;
const float GLINT_CORE_WEIGHT = 0.95;
const float GLINT_FLOOR = 0.55;
const float CHOP_WIND_START = 2.0;
const float CHOP_WIND_FULL = 18.0;
const float CHOP_AMP_SUM = 0.28;
const float FRESNEL_SHEEN = 0.62;
const float SKY_BOUNCE = 0.10;
const float HAZE_START = 280.0;
const float HAZE_END = 420.0;
const float HAZE_MAX = 0.75;

varying float v_rel;
varying float v_depth;
varying float v_shore;
varying float v_seed;
varying vec2 v_world;
varying float v_rel0;
varying vec2 v_wp;
varying vec4 v_gain;
varying vec2 v_jx;
varying vec2 v_jz;
varying vec3 v_nrm;
varying float v_dist;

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
float wind_scale() { return clamp(wind_speed / 10.0, 0.25, 1.6); }
float chop_scale() {
	return pow(clamp((wind_speed - CHOP_WIND_START) / (CHOP_WIND_FULL - CHOP_WIND_START), 0.0, 1.0), 1.25);
}
float wave_clock() { return (time > 0.0 ? time : TIME) * wave_speed; }

void vertex() {
	// passthrough: the fragment stage is the only thing being timed here
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world = w.xz;
	v_wp = w.xz;
	v_rel = 0.1;
	v_rel0 = 0.0;
	v_depth = clamp(COLOR.r, 0.0, 1.0);
	v_shore = clamp(COLOR.g, 0.0, 1.0);
	v_seed = clamp(COLOR.b, 0.0, 1.0);
	v_gain = vec4(1.0);
	v_jx = vec2(0.0);
	v_jz = vec2(0.0);
	v_nrm = vec3(0.0, 1.0, 0.0);
	v_dist = length((VIEW_MATRIX * vec4(w, 1.0)).xyz);
}

void jac_add(vec2 dir, float wl, float amp, float steep, float gain, float scale, vec2 q,
		float t, vec2 gxgz, inout vec3 tx, inout vec3 tz) {
	float k = TAU_F / wl;
	float ph = k * dot(dir, q) - sqrt(GRAV * k) * t;
	float s = sin(ph);
	float c = cos(ph);
	float a = amp * scale * gain;
	float hd = steep / (k * 4.0) * scale * gain;
	float gx = gxgz.x;
	float gz = gxgz.y;
	tx.x -= hd * k * gx * gx * s;
	tx.z -= hd * k * gx * gz * s;
	tz.x -= hd * k * gz * gx * s;
	tz.z -= hd * k * gz * gz * s;
	tx.y += a * k * gx * c;
	tz.y += a * k * gz * c;
}

float surface_slope(vec2 p, vec2 wp, float t, vec4 gain, vec2 jx, vec2 jz, bool short_bands) {
	float scale = wave_amp * wind_scale() * AMP_NORM;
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
	float cs = chop_scale() * wave_amp;
	if (short_bands && cs > 0.0001) {
		vec2 wd = wind_vec();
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

float crest_foam_field(vec2 p, float t, float rel, vec2 jx, vec2 jz, float slope) {
	if (rel < CREST_FOAM_REL || slope <= WHITECAP_SLOPE) {
		return 0.0;
	}
	float sgate = smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE + CREST_FOAM_SLOPE_RAMP, slope);
	float cs = sqrt(max(0.0, 1.0 - rel * rel));
	float ridge = 1.0 - smoothstep(CREST_FOAM_RIDGE_IN, CREST_FOAM_RIDGE, cs);
	if (ridge <= 0.0) {
		return 0.0;
	}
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

void fragment() {
	float t = wave_clock();
	vec2 wdir = wind_vec();
	vec2 wperp = vec2(-wdir.y, wdir.x);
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
	float slope = surface_slope(v_world, v_wp, t, v_gain, v_jx, v_jz, true);
	float wgate = pow(smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE_FULL, slope), WHITECAP_GATE_POWER);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	float d = clamp(v_depth, 0.0, 1.0);
	vec3 base = mix(shallow_color, deep_color, smoothstep(0.03, 0.58, d));
	float reef = 1.0 - smoothstep(0.0, 0.55, d);
	base = mix(base, reef_color, reef * 0.40);
	vec3 col = mix(base, sky_color, clamp(fres * FRESNEL_SHEEN + SKY_BOUNCE, 0.0, 1.0));
	float swell = smoothstep(-0.40, 0.32, v_rel);
	col *= mix(vec3(0.62, 0.71, 1.08), vec3(1.24, 1.27, 1.05), swell);
	vec3 L = normalize(light_dir);
	vec3 Lv = normalize((VIEW_MATRIX * vec4(L, 0.0)).xyz);
	vec3 H = normalize(Lv + vd);
	float ndl = clamp(dot(nv, Lv), 0.0, 1.0);
	float ndh = clamp(dot(nv, H), 0.0, 1.0);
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
	float cover = pow(clamp((wind_speed - 1.0) / 10.0, 0.15, 1.0), 0.85);
	float raw = clamp((v_rel - CREST_THRESHOLD) / (CREST_FULL - CREST_THRESHOLD), 0.0, 1.0);
	float fn = vnoise(v_world * 0.92 + vec2(t * 0.55, -t * 0.40));
	float dash_n = vnoise(vec2(along * 0.30, across * 0.075) + vec2(t * 0.22, -t * 0.17));
	float mask_n = smoothstep(0.34, 0.84, fn * 0.52 + dash_n * 0.48 + raw * 0.22);
	float crest = wgate * (0.70 + 0.30 * raw) * (0.72 + 0.28 * mask_n) * cover * foam_amount;
	float swell_patch = vnoise(v_world * 0.0035 + vec2(t * 0.018, -t * 0.012));
	float lane_patch = vnoise(v_world * 0.011 + vec2(-t * 0.035, t * 0.028));
	float patch = clamp(smoothstep(0.30, 0.66, swell_patch) * 0.55
			+ smoothstep(0.25, 0.75, lane_patch) * 0.65, 0.0, 1.0);
	crest *= mix(0.78, 1.0, patch);
	float crest_foam = crest_foam_field(v_world, t, v_rel0, v_jx, v_jz, slope);
	float crest_foam_a = crest_foam > 0.0
			? mix(CREST_FOAM_ALPHA_LO, CREST_FOAM_ALPHA_HI, crest_foam) : 0.0;
	float wob = 0.5 + 0.25 * sin(v_world.x * 0.19 + t * 0.07)
			+ 0.25 * sin(v_world.y * 0.17 - v_world.x * 0.08 + t * 0.11);
	float gw = clamp(v_shore + (wob - 0.5) * 0.13, 0.0, 1.0);
	float shore = smoothstep(0.10, 0.62, gw);
	float pulse = 0.5 + 0.5 * cos(TAU_F * t / 3.4);
	shore *= (0.55 + 0.45 * pulse) * (0.40 + 0.60 * smoothstep(-0.25, 0.55, v_rel))
			* smoothstep(0.15, 0.65, fn);
	float streak_foam = smoothstep(0.70, 0.96, streak_n) * smoothstep(4.5, 13.0, wind_speed)
			* patch * smoothstep(0.30, 0.65, crest) * 0.35;
	float foam_mask = clamp(crest + shore * 0.60 + streak_foam, 0.0, 1.0);
	float foam_a = max(smoothstep(FOAM_ALPHA_LO, FOAM_ALPHA_HI, foam_mask), crest_foam_a);
	col = mix(col, foam_color, foam_a);
	emis *= 1.0 - FOAM_SPEC_KILL * foam_a;
	emis += foam_color * foam_a * FOAM_EMIT;
	float sss = smoothstep(0.15, 0.95, v_rel) * (0.18 + 0.82 * pow(ndl, 1.2)) * (0.30 + 0.70 * (1.0 - ndv));
	emis += vec3(0.10, 0.52, 0.40) * sss * (0.35 + 0.45 * smoothstep(0.30, 0.66, dash_n)) * (1.0 - foam_a);
	float haze = HAZE_MAX * pow(clamp((v_dist - HAZE_START) / (HAZE_END - HAZE_START), 0.0, 1.0), 2.0);
	col = mix(col, haze_color, haze);
	ALBEDO = col;
	EMISSION = emis;
	SPECULAR = 0.5;
	ROUGHNESS = mix(0.055, 0.30, clamp(foam_a, 0.0, 1.0));
	METALLIC = 0.0;
}
"""

const CHEAP_FRAG := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;
uniform float wind_speed = 10.0;
uniform vec2 wind_dir = vec2(0.940, 0.342);
uniform float time = 0.0;
uniform float wave_speed = 1.0;
void fragment() {
	ALBEDO = vec3(0.03, 0.11, 0.16);
	ROUGHNESS = 0.25;
}
"""

var _frames: int = 20


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		var t: String = s.substr(2) if s.begins_with("--") else s
		if t.begins_with("frames="):
			_frames = int(t.substr(7))
	call_deferred("_run")


func _measure(label: String) -> void:
	var times: Array = []
	var last: int = Time.get_ticks_usec()
	for i in _frames:
		await process_frame
		var now: int = Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
	var sorted: Array = times.duplicate()
	sorted.sort()
	var total: float = 0.0
	for v in times:
		total += float(v)
	print("VERT %-12s avg %8.1f ms  med %8.1f  p95 %8.1f" % [
		label, total / float(times.size()), float(sorted[int(sorted.size() * 0.5)]),
		float(sorted[int(sorted.size() * 0.95)])])


func _run() -> void:
	var dev = root.get_node_or_null("GodotDevBridge")
	if dev != null:
		dev.queue_free()
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 8:
		await process_frame
	main.hud.set_dialog({})
	for i in 10:
		await process_frame
	var water = main.water
	var real_mat: ShaderMaterial = water.material_override

	await _measure("full")

	var cv := ShaderMaterial.new()
	cv.shader = Shader.new()
	(cv.shader as Shader).code = CHEAP_VERT
	water.material_override = cv
	await _measure("cheap_vert")
	water.material_override = real_mat

	var cf := ShaderMaterial.new()
	cf.shader = Shader.new()
	(cf.shader as Shader).code = CHEAP_FRAG
	water.material_override = cf
	await _measure("cheap_frag")
	water.material_override = real_mat

	water.cell = 48
	water.rebuild(Vector2(main.sim.ship.pos.x, main.sim.ship.pos.y))
	await _measure("coarse")
	water.cell = 128
	water.rebuild(Vector2(main.sim.ship.pos.x, main.sim.ship.pos.y))

	# the fragment body with a 2x lower resolution viewport: if the frame time
	# scales with pixel count, the fragment stage is raster-bound.
	water.material_override = real_mat
	water.visible = false
	await _measure("hidden")
	water.visible = true
	await _measure("full_again")
	quit()
