extends SceneTree
## Renders scripts/ui/battle_ships.gd: one frame per class plus a two-ship duel.
##
## Every class is drawn at 200 px hull length on a neutral sky gradient and a
## perspective sea band (never a white background), at 1280x800:
##   shots/bs_<class>.png for the eight classes, shots/bs_duel.png for the
##   two-waterline composition (skiff near-left, galleon far-right, 16 deg).
##
##   DISPLAY=:99 $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --path . \
##       --script tools/shot_battle_ships.gd

const BS = preload("res://scripts/ui/battle_ships.gd")
const W: int = 1280
const H: int = 800
const OUT_DIR := "res://shots/"
const HULL_PX: float = 200.0
const HAZE := Color(0.70, 0.63, 0.54)

var _canvas: Control
var _viewport: SubViewport
var _font: Font
var _mode: String = "class"
var _cls: String = "skiff"
var _frames_total: int = 0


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
	c.name = "BattleShipsFrame"
	c.position = Vector2.ZERO
	c.size = Vector2(W, H)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.add_child(c)
	c.draw.connect(_on_draw)
	_canvas = c
	await _frames(3)
	for cid in BS.class_ids():
		_cls = String(cid)
		_mode = "class"
		_canvas.queue_redraw()
		await _frames(4)
		await _shot("bs_%s.png" % _cls)
	_mode = "duel"
	_canvas.queue_redraw()
	await _frames(4)
	await _shot("bs_duel.png")
	print("RESULT shots=%d" % _frames_total)
	quit(0)


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = _viewport.get_texture().get_image()
	if img == null:
		print("SHOT FAIL ", file, " null image")
		return
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var err: int = img.save_png(OUT_DIR + file)
	_frames_total += 1
	print("SHOT ", OUT_DIR + file, " ", img.get_width(), "x", img.get_height(), " save=", err)


func _on_draw() -> void:
	if _canvas == null:
		return
	var sz: Vector2 = _canvas.size
	if _mode == "duel":
		_draw_duel(_canvas, sz)
	else:
		_draw_class(_canvas, sz)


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
	# a low sun right of the near waterline
	c.draw_circle(Vector2(sz.x * 0.70, horizon - 44.0), 74.0, Color(0.88, 0.70, 0.46, 0.10))
	c.draw_circle(Vector2(sz.x * 0.70, horizon - 44.0), 46.0, Color(0.90, 0.73, 0.48, 0.18))
	c.draw_circle(Vector2(sz.x * 0.70, horizon - 44.0), 25.0, Color(0.94, 0.79, 0.55, 0.72))
	# cloud banks: deterministic ellipses, no texture and no RNG
	for i in range(6):
		var cx: float = sz.x * (0.08 + 0.17 * float(i)) + 23.0 * sin(float(i) * 2.1)
		var cy: float = horizon * (0.14 + 0.09 * float((i * 3) % 5))
		var rx: float = sz.x * (0.055 + 0.018 * float(i % 3))
		c.draw_colored_polygon(_ellipse(Vector2(cx, cy), rx, rx * 0.26, 22),
			Color(0.56, 0.52, 0.53, 0.16))
		c.draw_colored_polygon(_ellipse(Vector2(cx + rx * 0.20, cy + rx * 0.06),
			rx * 0.65, rx * 0.16, 20), Color(0.66, 0.58, 0.54, 0.12))
	# horizon haze: a warm band that sits on the waterline
	for i in range(10):
		var u: float = float(i) / 9.0
		c.draw_rect(Rect2(0.0, horizon - 26.0 + u * 26.0, sz.x, 3.0),
			Color(0.78, 0.66, 0.53, 0.05 + 0.05 * u))
	# sea: perspective rows, compressed at the horizon and opening toward the eye
	var sea_far := Color(0.215, 0.320, 0.345)
	var sea_low := Color(0.045, 0.105, 0.145)
	var rows: int = 42
	var span: float = maxf(sz.y - horizon, 1.0)
	for i in range(rows):
		var u: float = float(i) / float(rows - 1)
		var d0: float = pow(float(i) / float(rows), 2.0)
		var d1: float = pow(float(i + 1) / float(rows), 2.0)
		var y0: float = horizon + span * d0
		var y1: float = horizon + span * d1
		var col: Color = sea_far.lerp(sea_low, pow(u, 0.78))
		c.draw_rect(Rect2(0.0, y0, sz.x, maxf(y1 - y0 + 1.0, 1.0)), col)
		c.draw_line(Vector2(0.0, y0), Vector2(sz.x, y0),
			Color(0.60, 0.74, 0.76, 0.05 + 0.10 * u), 1.0, true)
	for i in range(0, rows, 3):
		var u2: float = float(i) / float(rows - 1)
		var y: float = horizon + span * pow(u2, 2.0)
		var dash: float = sz.x * (0.022 + 0.050 * u2)
		var x: float = -dash + (dash * 0.5 if (i % 2 == 0) else 0.0)
		while x < sz.x:
			c.draw_line(Vector2(x, y), Vector2(minf(x + dash, sz.x), y),
				Color(0.66, 0.78, 0.78, 0.06 + 0.14 * u2), 1.4, true)
			x += dash * 2.3


# --------------------------------------------------------------------- frames --

func _draw_class(c: Control, sz: Vector2) -> void:
	var horizon: float = sz.y * 0.58
	_backdrop(c, sz, horizon)
	var wl := Vector2(sz.x * 0.5, sz.y * 0.79)
	var s: Dictionary = BS.silhouette(_cls, HULL_PX, true, 7)
	_foam(c, wl, HULL_PX)
	c.draw_set_transform(wl, 0.0, Vector2.ONE)
	BS.draw(c, s)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_label(c, Vector2(28.0, 46.0), _cls.to_upper(), 24, Color(0.93, 0.89, 0.78))
	var cd: Dictionary = BS.class_def(_cls)
	var sub: String = "%.1f m hull · %d mast%s · %d sails · %d gunports/side · %.0f px drawn" % [
		float(cd["length_m"]), int(cd["masts"]), "" if int(cd["masts"]) == 1 else "s",
		int(s["sail_count"]), int(cd["ports"]), HULL_PX
	]
	_label(c, Vector2(28.0, 70.0), sub, 15, Color(0.72, 0.74, 0.70))
	_label(c, Vector2(28.0, sz.y - 28.0),
		"battle_ships.gd · side-view silhouette · sky/sea backdrop 1280x800",
		13, Color(0.58, 0.62, 0.60))


func _draw_duel(c: Control, sz: Vector2) -> void:
	var near_len: float = 260.0
	var far_len: float = 210.0
	var near_wl := Vector2(sz.x * 0.24, sz.y * 0.80)
	var far_x: float = sz.x * 0.78
	var dx: float = far_x - near_wl.x
	var near_cd: Dictionary = BS.class_def("skiff")
	var far_cd: Dictionary = BS.class_def("galleon")
	var near_keel_y: float = near_wl.y + near_len * float(near_cd["draft"])
	var far_deck_y: float = near_keel_y - tan(deg_to_rad(16.0)) * dx
	var far_wl := Vector2(far_x, far_deck_y + far_len * float(far_cd["freeboard"]))
	_backdrop(c, sz, far_wl.y)
	# far ship first: galleon on her own, higher waterline, mixed toward the haze
	var far: Dictionary = BS.silhouette("galleon", far_len, false, 11)
	_foam(c, far_wl, far_len * 0.82)
	c.draw_set_transform(far_wl, 0.0, Vector2.ONE)
	BS.draw(c, far, HAZE, 0.21)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# near ship over her: skiff, full contrast, low and left
	var near: Dictionary = BS.silhouette("skiff", near_len, true, 7)
	_foam(c, near_wl, near_len * 0.9)
	c.draw_set_transform(near_wl, 0.0, Vector2.ONE)
	BS.draw(c, near)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# labels in open water, clear of both hulls
	_label(c, Vector2(28.0, 46.0), "SKIFF vs GALLEON", 24, Color(0.93, 0.89, 0.78))
	var ang: float = rad_to_deg(atan2(near_keel_y - far_deck_y, dx))
	_label(c, Vector2(28.0, 70.0),
		"near waterline %.2f H · far waterline %.2f H · %.1f deg diagonal · %.0f px vs %.0f px" % [
			near_wl.y / sz.y, far_wl.y / sz.y, ang, near_len, far_len
		], 15, Color(0.72, 0.74, 0.70))
	_label(c, Vector2(28.0, sz.y - 28.0), "COASTAL SKIFF — near, full contrast, 260 px",
		14, Color(0.84, 0.80, 0.68))
	_label(c, Vector2(sz.x - 460.0, sz.y - 28.0), "TREASURE GALLEON — far, haze 0.21, 210 px",
		14, Color(0.78, 0.72, 0.62))
	print("DUEL near_keel_y=%.1f far_deck_y=%.1f dx=%.1f diag=%.3f far_wl_y=%.1f" % [
		near_keel_y, far_deck_y, dx, ang, far_wl.y
	])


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
