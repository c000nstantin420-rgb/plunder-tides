extends SceneTree
## Art-pass frames for scripts/ui/battle_ships.gd: the skiff alone, the galleon
## alone, and the two of them in the battle screen's two-waterline composition.
##
## 1280x800, sky gradient + sea band, no HUD. Every frame prints its own census
## (rigging lines and how many are >= 8 px, sail shading bands, gunports, hull
## zone colours) and the duel frame prints the measured skiff:galleon height
## ratio: the galleon is 2.2x the skiff's height on screen, not 20 % smaller.
##
##   DISPLAY=:99 $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --path . \
##       --script tools/shot_battle2.gd

const BS = preload("res://scripts/ui/battle_ships.gd")
const W: int = 1280
const H: int = 800
const OUT_DIR := "res://shots/"
const HAZE := Color(0.70, 0.63, 0.54)
const HAZE_THEM: float = 0.21
const SKIFF_L: float = 260.0
const GALLEON_L: float = 590.0
const DIAG_DEG: float = 16.0

var _canvas: Control
var _viewport: SubViewport
var _font: Font
var _mode: String = "skiff"
var _shots: int = 0
var _ratio: float = 0.0

## Measurements of the last frame, filled by the draw code and printed once the
## image is saved.
var _last: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	_font = ThemeDB.fallback_font
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(W, H)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.transparent_bg = false
	_viewport.disable_3d = true
	root.add_child(_viewport)
	var c := Control.new()
	c.name = "BattleShips2Frame"
	c.position = Vector2.ZERO
	c.size = Vector2(W, H)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.add_child(c)
	c.draw.connect(_on_draw)
	_canvas = c
	await _frames(3)
	# the height ratio is a property of the two silhouettes, measured once
	var sk: Dictionary = BS.silhouette("skiff", SKIFF_L, true, 7)
	var ga: Dictionary = BS.silhouette("galleon", GALLEON_L, false, 11)
	_ratio = float(ga["bbox"].size.y) / maxf(float(sk["bbox"].size.y), 0.001)
	for mode in ["skiff", "galleon", "duel"]:
		_mode = String(mode)
		_canvas.queue_redraw()
		await _frames(4)
		await _shot("battle2_%s.png" % _mode)
		_report(_mode)
	print("RESULT shots=%d skiff_galleon_height_ratio=%.3f" % [_shots, _ratio])
	quit(0)


func _report(mode: String) -> void:
	var m: Dictionary = _last
	if m.is_empty():
		print("FRAME %s no census" % mode)
		return
	var pct: float = 100.0 * float(m["rig_long"]) / maxf(float(m["rig"]), 1.0)
	print("FRAME %s %dx%d hull=%.0fpx | rigging=%d segs, >=8px=%d (%.0f%%) | sail_shading_bands=%d (%d sails x 3) | gunports=%d | hull_zones=%s | sail_bands=%s | height=%.1fpx | galleon:skiff_height=%.3f" % [
		mode, W, H, float(m["hull"]), int(m["rig"]), int(m["rig_long"]), pct,
		int(m["bands"]), int(m["sails"]), int(m["ports"]), String(m["zones"]),
		String(m["sail_shades"]), float(m["height"]), _ratio
	])
	if mode == "duel":
		print("DUEL skiff=%.0fpx galleon=%.0fpx skiff:galleon height = 1:%.3f  (galleon is %.0fx the skiff, >= 2.2x required) waterline_near=%.0f waterline_far=%.0f diag=%.2f deg haze_far=%.2f" % [
			float(m["skiff_h"]), float(m["galleon_h"]), float(m["galleon_h"]) / maxf(float(m["skiff_h"]), 0.001),
			float(m["galleon_h"]) / maxf(float(m["skiff_h"]), 0.001),
			float(m["wl_near"]), float(m["wl_far"]), float(m["diag"]), HAZE_THEM
		])


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = _viewport.get_texture().get_image()
	if img == null:
		print("SHOT FAIL ", file, " null image")
		return
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var err: int = img.save_png(OUT_DIR + file)
	_shots += 1
	print("SHOT ", OUT_DIR + file, " ", img.get_width(), "x", img.get_height(), " save=", err)


func _on_draw() -> void:
	if _canvas == null:
		return
	var sz: Vector2 = _canvas.size
	if _mode == "duel":
		_draw_duel(_canvas, sz)
	elif _mode == "galleon":
		_draw_class(_canvas, sz, "galleon", GALLEON_L, sz.y * 0.88)
	else:
		_draw_class(_canvas, sz, "skiff", SKIFF_L, sz.y * 0.80)


# ------------------------------------------------------------------- backdrop --

func _backdrop(c: Control, sz: Vector2, horizon: float) -> void:
	var top := Color(0.075, 0.120, 0.205)
	var mid := Color(0.310, 0.330, 0.395)
	var warm := Color(0.700, 0.520, 0.350)
	var bands: int = 88
	for i in range(bands):
		var u: float = float(i) / float(bands - 1)
		var col: Color
		if u < 0.60:
			col = top.lerp(mid, u / 0.60)
		else:
			col = mid.lerp(warm, (u - 0.60) / 0.40)
		c.draw_rect(Rect2(0.0, u * horizon, sz.x, horizon / float(bands) + 2.0), col)
	c.draw_circle(Vector2(sz.x * 0.70, horizon - 44.0), 74.0, Color(0.88, 0.70, 0.46, 0.10))
	c.draw_circle(Vector2(sz.x * 0.70, horizon - 44.0), 46.0, Color(0.90, 0.73, 0.48, 0.18))
	c.draw_circle(Vector2(sz.x * 0.70, horizon - 44.0), 25.0, Color(0.94, 0.79, 0.55, 0.72))
	for i in range(6):
		var cx: float = sz.x * (0.08 + 0.17 * float(i)) + 23.0 * sin(float(i) * 2.1)
		var cy: float = horizon * (0.14 + 0.09 * float((i * 3) % 5))
		var rx: float = sz.x * (0.055 + 0.018 * float(i % 3))
		c.draw_colored_polygon(_ellipse(Vector2(cx, cy), rx, rx * 0.26, 22),
			Color(0.56, 0.52, 0.53, 0.16))
		c.draw_colored_polygon(_ellipse(Vector2(cx + rx * 0.20, cy + rx * 0.06),
			rx * 0.65, rx * 0.16, 20), Color(0.66, 0.58, 0.54, 0.12))
	for i in range(10):
		var u: float = float(i) / 9.0
		c.draw_rect(Rect2(0.0, horizon - 26.0 + u * 26.0, sz.x, 3.0),
			Color(0.78, 0.66, 0.53, 0.05 + 0.05 * u))
	var sea_far := Color(0.215, 0.320, 0.345)
	var sea_low := Color(0.045, 0.105, 0.145)
	var rows: int = 42
	var span: float = maxf(sz.y - horizon, 1.0)
	for i in range(rows):
		var u2: float = float(i) / float(rows - 1)
		var d0: float = pow(float(i) / float(rows), 2.0)
		var d1: float = pow(float(i + 1) / float(rows), 2.0)
		var y0: float = horizon + span * d0
		var y1: float = horizon + span * d1
		var col2: Color = sea_far.lerp(sea_low, pow(u2, 0.78))
		c.draw_rect(Rect2(0.0, y0, sz.x, maxf(y1 - y0 + 1.0, 1.0)), col2)
		c.draw_line(Vector2(0.0, y0), Vector2(sz.x, y0),
			Color(0.60, 0.74, 0.76, 0.05 + 0.10 * u2), 1.0, true)
	for i in range(0, rows, 3):
		var u3: float = float(i) / float(rows - 1)
		var y: float = horizon + span * pow(u3, 2.0)
		var dash: float = sz.x * (0.022 + 0.050 * u3)
		var x: float = -dash + (dash * 0.5 if (i % 2 == 0) else 0.0)
		while x < sz.x:
			c.draw_line(Vector2(x, y), Vector2(minf(x + dash, sz.x), y),
				Color(0.66, 0.78, 0.78, 0.06 + 0.14 * u3), 1.4, true)
			x += dash * 2.3


# --------------------------------------------------------------------- frames --

func _draw_class(c: Control, sz: Vector2, cls: String, length_px: float, wl_y: float) -> void:
	var horizon: float = sz.y * 0.56
	_backdrop(c, sz, horizon)
	var wl := Vector2(sz.x * 0.5, wl_y)
	var s: Dictionary = BS.silhouette(cls, length_px, true, 7)
	_foam(c, wl, length_px)
	c.draw_set_transform(wl, 0.0, Vector2.ONE)
	BS.draw(c, s)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_census(s)
	_label(c, Vector2(28.0, 46.0), cls.to_upper(), 24, Color(0.93, 0.89, 0.78))
	_label(c, Vector2(28.0, 70.0),
		"%.0f px hull · %d rigging lines · %d sail shading bands · %.0f px tall" % [
			length_px, int(s["rigging_total"]), int(s["sail_bands"]), float(s["bbox"].size.y)
		], 15, Color(0.72, 0.74, 0.70))
	_label(c, Vector2(28.0, sz.y - 28.0),
		"battle_ships.gd art pass · 1280x800 · sky gradient + sea band · no HUD",
		13, Color(0.58, 0.62, 0.60))


func _draw_duel(c: Control, sz: Vector2) -> void:
	var near_cd: Dictionary = BS.class_def("skiff")
	var far_cd: Dictionary = BS.class_def("galleon")
	var near_wl := Vector2(sz.x * 0.24, sz.y * 0.944)
	var far_x: float = sz.x * 0.70
	var dx: float = far_x - near_wl.x
	var near_keel_y: float = near_wl.y + SKIFF_L * float(near_cd["draft"])
	# the far deck sits on a 16 deg diagonal up from our keel
	var far_deck_y: float = near_keel_y - tan(deg_to_rad(DIAG_DEG)) * dx
	var far_wl := Vector2(far_x, far_deck_y + GALLEON_L * float(far_cd["freeboard"]))
	_backdrop(c, sz, far_wl.y)
	var far: Dictionary = BS.silhouette("galleon", GALLEON_L, false, 11)
	_foam(c, far_wl, GALLEON_L * 0.94)
	c.draw_set_transform(far_wl, 0.0, Vector2.ONE)
	BS.draw(c, far, HAZE, HAZE_THEM)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var near: Dictionary = BS.silhouette("skiff", SKIFF_L, true, 7)
	_foam(c, near_wl, SKIFF_L * 0.94)
	c.draw_set_transform(near_wl, 0.0, Vector2.ONE)
	BS.draw(c, near)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var ang: float = rad_to_deg(atan2(near_keel_y - far_deck_y, dx))
	_census(far, near, ang, near_wl.y, far_wl.y)
	_label(c, Vector2(28.0, 46.0), "SKIFF vs GALLEON — galleon %.2fx the skiff's height" % _ratio,
		24, Color(0.93, 0.89, 0.78))
	_label(c, Vector2(28.0, 70.0),
		"skiff %.0f px, galleon %.0f px · far haze %.2f · %.1f deg diagonal · two waterlines" % [
			SKIFF_L, GALLEON_L, HAZE_THEM, ang
		], 15, Color(0.72, 0.74, 0.70))
	_label(c, Vector2(28.0, sz.y - 28.0), "COASTAL SKIFF — near, full contrast",
		14, Color(0.84, 0.80, 0.68))
	_label(c, Vector2(sz.x - 460.0, sz.y - 28.0), "TREASURE GALLEON — far, haze 0.21",
		14, Color(0.78, 0.72, 0.62))


# -------------------------------------------------------------------- census --

func _census(s: Dictionary, near: Dictionary = Dictionary(), diag: float = 0.0,
		wl_near: float = 0.0, wl_far: float = 0.0) -> void:
	var pal: Dictionary = BS.palette()
	_last = {
		"hull": float(s["length_px"]),
		"rig": int(s["rigging_total"]),
		"rig_long": int(s["rigging_long_total"]),
		"sails": int(s["sail_count"]),
		"bands": int(s["sail_bands"]),
		"ports": int(s["gunport_count"]),
		"height": float(s["bbox"].size.y),
		"zones": _zones_text(pal),
		"sail_shades": _shades_text(pal)
	}
	if not near.is_empty():
		_last["skiff_h"] = float(near["bbox"].size.y)
		_last["galleon_h"] = float(s["bbox"].size.y)
		_last["diag"] = diag
		_last["wl_near"] = wl_near
		_last["wl_far"] = wl_far


func _zones_text(pal: Dictionary) -> String:
	var out: Array = []
	for k in ["hull_upper", "hull_mid", "hull_under", "waterline_shadow", "rail_rim"]:
		var c: Color = pal[k]
		out.append("%s %s l=%.2f" % [String(k), c.to_html(false), _l(c)])
	return ", ".join(out)


func _shades_text(pal: Dictionary) -> String:
	var out: Array = []
	for k in ["sail_sun", "sail", "sail_lee", "sail_reef", "boltrope"]:
		var c: Color = pal[k]
		out.append("%s %s l=%.2f" % [String(k), c.to_html(false), _l(c)])
	return ", ".join(out)


func _l(c: Color) -> float:
	return (maxf(c.r, maxf(c.g, c.b)) + minf(c.r, minf(c.g, c.b))) * 0.5


# --------------------------------------------------------------------- helpers --

func _foam(c: Control, wl: Vector2, length_px: float) -> void:
	var half: float = length_px * 0.55
	for i in range(15):
		var u: float = float(i) / 14.0
		var x: float = wl.x - half + length_px * 1.10 * u
		var y: float = wl.y + 2.0 + sin(u * PI) * 3.0
		var w: float = length_px * 0.030 + 5.0
		c.draw_line(Vector2(x, y), Vector2(minf(x + w, wl.x + half), y),
			Color(0.82, 0.88, 0.88, 0.24), 1.6, true)
	for i in range(9):
		var u2: float = float(i) / 8.0
		var x2: float = wl.x - half * 0.9 + length_px * 0.95 * u2
		c.draw_line(Vector2(x2, wl.y + 8.0), Vector2(minf(x2 + 12.0, wl.x + half), wl.y + 8.0),
			Color(0.74, 0.84, 0.86, 0.14), 1.2, true)


func _label(c: Control, pos: Vector2, text: String, size_px: int, col: Color) -> void:
	c.draw_string(_font, pos + Vector2(1.5, 1.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		size_px, Color(0.02, 0.03, 0.04, 0.65))
	c.draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, col)


func _ellipse(center: Vector2, rx: float, ry: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(n):
		var a: float = TAU * float(i) / float(n)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts
