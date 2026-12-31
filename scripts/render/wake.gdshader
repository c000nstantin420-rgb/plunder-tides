shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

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
}

void fragment() {
	float n = vnoise(v_w * 1.4 + vec2(TIME * 0.35, -TIME * 0.22));
	float n2 = vnoise(v_w * 3.1 - vec2(TIME * 0.5, TIME * 0.3));
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * (0.35 + 0.65 * n) * (0.55 + 0.45 * n2);
}
