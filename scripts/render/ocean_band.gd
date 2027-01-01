extends RefCounted
## Plunder Tides combat-screen sea: pure canvas drawing for the 2D side view.
## `draw(canvas, size, t, horizon_frac)` paints sky, sun, haze, wave strokes,
## whitecaps and sparkles with draw_rect / draw_polyline / draw_line / draw_circle
## only — no textures, no nodes, no state — and every number comes from `sz`, `t`,
## `horizon_frac` and a salted hash. Wave 8: caps are near-white foam (> 0.80 per
## channel) core rects, not the 1.5 px hairline that vanished against the water.
const SKY_TOP: Color = Color(0.075, 0.125, 0.265)
const SKY_MID: Color = Color(0.235, 0.310, 0.470)
const SKY_HORIZON: Color = Color(0.820, 0.585, 0.400)
const SUN_CORE: Color = Color(1.000, 0.930, 0.760)
const SUN_GLOW: Color = Color(1.000, 0.720, 0.420)
const HAZE_COLOR: Color = Color(0.880, 0.760, 0.640)
const SEA_FAR: Color = Color(0.115, 0.245, 0.320)
const SEA_NEAR: Color = Color(0.045, 0.150, 0.215)
const CREST_TINT: Color = Color(0.330, 0.520, 0.560)
const FOAM_COLOR: Color = Color(0.890, 0.930, 0.930)  # near-white: > 0.80 per channel
const SKY_BANDS: int = 14
const WAVE_LAYERS: int = 6
const WAVE_SEGMENTS: int = 44
const CAPS_PER_LAYER: int = 14
const SPARKLES: int = 36
## Horizon as a fraction of the height: `draw()`'s default; the battle screen
## overrides it to drop the waterline onto the enemy ship.
const HORIZON_AT: float = 0.58
const HORIZON_MIN: float = 0.20
const HORIZON_MAX: float = 0.85

## Salted integer hash in 0..1 — no RandomNumberGenerator, no global state.
static func _hash(i: int, salt: int) -> float:
	var v: int = (i * 374761393 + salt * 668265263) & 0x7FFFFFFF
	v = ((v ^ (v >> 13)) * 1274126177) & 0x7FFFFFFF
	return float((v ^ (v >> 16)) & 0xFFFF) / 65536.0

## The whole frame as plain arrays, deterministic for equal (sz, t, horizon).
static func layout(sz: Vector2, t: float, horizon_frac: float = HORIZON_AT) -> Dictionary:
	var out: Dictionary = {"sky": [], "glow": [], "sun": [], "haze": [], "waves": [],
		"caps": [], "sparkles": [], "horizon_y": 0.0, "horizon_frac": 0.0}
	if sz.x < 4.0 or sz.y < 4.0:
		return out
	var w: float = sz.x
	var h: float = sz.y
	var hf: float = clampf(horizon_frac if is_finite(horizon_frac) else HORIZON_AT, HORIZON_MIN, HORIZON_MAX)
	var hy: float = h * hf
	var sea_h: float = h - hy
	out["horizon_y"] = hy
	out["horizon_frac"] = hf
	for i in SKY_BANDS:
		var f0: float = float(i) / float(SKY_BANDS)
		var c: Color = SKY_TOP.lerp(SKY_MID, f0 * 2.0) if f0 < 0.5 \
				else SKY_MID.lerp(SKY_HORIZON, (f0 - 0.5) * 2.0)
		out["sky"].append([Rect2(0.0, hy * f0, w, hy / float(SKY_BANDS) + 1.0), c])
	var sun_pos := Vector2(w * 0.68, hy - h * 0.11)
	var sr: float = clampf(minf(w, h) * 0.048, 6.0, 30.0)
	out["sun"] = [sun_pos, sr, SUN_CORE]
	for k in 5:
		var fr: float = float(k + 1) / 5.0
		out["glow"].append([sun_pos, sr * (1.0 + 3.6 * fr),
			Color(SUN_GLOW.r, SUN_GLOW.g, SUN_GLOW.b, 0.22 * (1.0 - fr) * (1.0 - fr) + 0.02)])
	for band in [[Rect2(0.0, hy - 6.0, w, 12.0), 0.34], [Rect2(0.0, hy - 2.0, w, 4.0), 0.62]]:
		out["haze"].append([band[0], Color(HAZE_COLOR.r, HAZE_COLOR.g, HAZE_COLOR.b, band[1])])
	for layer in WAVE_LAYERS:
		var f: float = float(layer + 1) / float(WAVE_LAYERS)
		var amp: float = h * (0.004 + 0.030 * f * f)
		var base_y: float = hy + maxf(0.0, sea_h - amp * 1.45) * pow(f, 1.55)
		var wl: float = maxf(24.0, w * (0.20 + 0.26 * f))
		var speed: float = 0.55 + 0.95 * f          # cycles per second, shoreward
		var phase: float = float(layer) * 1.93 + _hash(layer, 17) * 1.5
		var pts := PackedVector2Array()
		pts.resize(WAVE_SEGMENTS + 1)
		for s in WAVE_SEGMENTS + 1:
			var a: float = TAU * w * float(s) / float(WAVE_SEGMENTS) / wl - TAU * speed * t + phase
			pts[s] = Vector2(w * float(s) / float(WAVE_SEGMENTS), base_y + amp * sin(a) + amp * 0.35 * sin(a * 2.3 + 1.1))
		out["waves"].append({"points": pts, "width": 1.0 + 2.2 * f,
			"colour": SEA_FAR.lerp(SEA_NEAR, f).lerp(CREST_TINT, 0.10 + 0.20 * f)})
		# whitecaps: fixed sites, alpha follows the crest phase; [pos, w, alpha, core]
		for cap in CAPS_PER_LAYER:
			var x2: float = w * _hash(cap + layer * 31, 91)
			var a2: float = TAU * x2 / wl - TAU * speed * t + phase
			var lift: float = sin(a2)
			var cw: float = w * (0.010 + 0.018 * _hash(cap + layer * 7, 33))
			out["caps"].append([Vector2(x2 - cw * 0.5, base_y + amp * lift + amp * 0.35 * sin(a2 * 2.3 + 1.1)),
				cw, smoothstep(0.55, 0.95, lift) * (0.45 + 0.55 * f),
				clampf(h * 0.004, 1.6, 3.4) * (0.6 + 0.4 * f)])
	for i in SPARKLES:
		var tw: float = 0.55 * (0.5 + 0.5 * sin(t * (0.8 + 1.6 * _hash(i, 41)) + _hash(i, 67) * TAU))
		out["sparkles"].append([Vector2(w * _hash(i, 5), hy + sea_h * _hash(i, 29)), 1.0 + _hash(i, 73), tw])
	return out

## Paint `layout(sz, t, horizon_frac)` onto a CanvasItem. Call from _draw() only.
## `horizon_frac` defaults to HORIZON_AT; the battle screen passes the waterline.
static func draw(c: CanvasItem, sz: Vector2, t: float, horizon_frac: float = HORIZON_AT) -> void:
	if c == null:
		return
	var g: Dictionary = layout(sz, t, horizon_frac)
	var hy: float = float(g["horizon_y"])
	if hy > 0.0:
		c.draw_rect(Rect2(0.0, hy, sz.x, sz.y - hy), SEA_NEAR.lerp(SEA_FAR, 0.25))
	for band in g["sky"]:
		c.draw_rect(band[0], band[1])
	for ring in g["glow"]:
		c.draw_circle(ring[0], ring[1], ring[2])
	if (g["sun"] as Array).size() == 3:
		c.draw_circle(g["sun"][0], g["sun"][1], g["sun"][2])
	for hz in g["haze"]:
		c.draw_rect(hz[0], hz[1])
	for layer in g["waves"]:
		c.draw_polyline(layer["points"], layer["colour"], layer["width"], true)
	for cap in g["caps"]:
		var alpha: float = float(cap[2])
		if alpha > 0.04:
			var p: Vector2 = cap[0]
			var cw: float = float(cap[1])
			var ch: float = float(cap[3])
			c.draw_rect(Rect2(p.x, p.y - ch * 0.5, cw, ch),
				Color(FOAM_COLOR.r, FOAM_COLOR.g, FOAM_COLOR.b, minf(alpha, 1.0)))
			c.draw_line(p, p + Vector2(cw, 0.0), Color(0.940, 0.960, 0.960, minf(alpha * 1.1, 1.0)), 1.2, true)
	for sp in g["sparkles"]:
		if float(sp[2]) > 0.04:
			c.draw_circle(sp[0], float(sp[1]) * 0.5, Color(1.0, 0.96, 0.86, float(sp[2])))
