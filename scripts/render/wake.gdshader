shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Foam wake. The geometry (two V arms + a churned centre lane, laid on the swell) and
// the vertex colour/alpha (the age fade, the speed gate, the patch/gap pattern) are
// built in scripts/render/wake_model.gd; this shader breaks the ribbon up so the foam is
// not a solid ribbon, and nudges it toward the camera so the coarse water grid cannot
// swallow it. The noise is in world metres, so it does not stretch with the ribbon width.

// How far the foam moves toward the camera, in metres. The water sheet is a 3.28 m grid
// whose vertex shader evaluates the swell AND shears it with the crest pinch, so the
// surface it draws can sit up to ~0.5 m above the analytic swell the foam samples; this
// keeps the foam in front of it. It is a metric shift, so it does not change with zoom.
uniform float depth_bias_m = 0.6;

varying vec2 v_w;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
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

void vertex() {
	v_w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	view.z += depth_bias_m;
	POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
	// three octaves: 0.45 m, 0.18 m and 0.09 m cells, drifting at different rates. The
	// cells are deliberately small: at the gameplay camera one metre is ~10 px, so a
	// 1.3 m cell would read as a blocky rectangle instead of foam texture.
	float n = vnoise(v_w * 2.20 + vec2(TIME * 0.21, -TIME * 0.17));
	float n2 = vnoise(v_w * 5.50 - vec2(TIME * 0.37, TIME * 0.29));
	float n3 = vnoise(v_w * 11.0 + vec2(-TIME * 0.55, TIME * 0.41));
	float m = n * 0.55 + n2 * 0.30 + n3 * 0.15;
	// the threshold leaves thin spots in the foam (m < 0.15) and softens the rest; the
	// high floor keeps the ribbon readable against the dark water along its whole life
	float broken = smoothstep(0.15, 0.55, m);
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * (0.75 + 0.25 * broken) * (0.90 + 0.10 * n2);
}
