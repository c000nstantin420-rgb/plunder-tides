extends CanvasLayer

## Emitted when the player dismisses a panel with the close button. main owns the actual
## `hud.set_dialog({})`, so the HUD stays free of game state.
signal dialog_closed

const PortraitGen = preload("res://scripts/ui/portrait_gen.gd")
## HUD + touch controls. Reads the live game state from `main`, draws panels with canvas
## primitives (no textures, so it stays crisp at any tablet resolution).

const C_BG := Color(0.04, 0.08, 0.11, 0.80)
const C_BG_SOFT := Color(0.04, 0.08, 0.11, 0.55)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_RED := Color(0.78, 0.29, 0.24)
const C_GREEN := Color(0.40, 0.72, 0.45)
const C_BLUE := Color(0.27, 0.55, 0.72)
const C_DANGER := Color(0.85, 0.35, 0.25)

var main = null
var root_ctl: Control
var joy: Control
var joy_vec: Vector2 = Vector2.ZERO
var joy_center: Vector2
var joy_radius: float = 76.0
var fire_flags: Dictionary = {"port": false, "stbd": false, "board": false, "pump": false}
var _touch_btns: Dictionary = {}      # id -> Button, published to the web test bridge
var _bust_cache: Dictionary = {}
var _font: Font
var _font_bold: Font
var dialog: Dictionary = {}
var _dlg_btns: Array = []
var _dlg_extra: Array = []
var _dlg_rect: Rect2 = Rect2()

func _ready() -> void:
	layer = 10
	_font = load("res://assets/fonts/DejaVuSans.ttf")
	_font_bold = load("res://assets/fonts/DejaVuSerif-Bold.ttf")
	if _font == null:
		_font = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = _font
	root_ctl = Control.new()
	root_ctl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_ctl)
	root_ctl.draw.connect(_draw_hud)
	root_ctl.resized.connect(func(): root_ctl.queue_redraw())
	_make_joystick()
	_make_buttons()

func _process(_delta: float) -> void:
	if root_ctl != null:
		root_ctl.queue_redraw()
	if joy != null:
		joy.queue_redraw()

# ---------------------------------------------------------------- widgets

func _make_joystick() -> void:
	joy = Control.new()
	joy.anchor_left = 0.0
	joy.anchor_top = 1.0
	joy.anchor_right = 0.0
	joy.anchor_bottom = 1.0
	joy.offset_left = 26.0
	joy.offset_top = -238.0
	joy.offset_right = 230.0
	joy.offset_bottom = -34.0
	joy.mouse_filter = Control.MOUSE_FILTER_STOP
	joy.gui_input.connect(_on_joy_input)
	joy.draw.connect(_draw_joy)
	add_child(joy)

func _on_joy_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		var pressed: bool = event.pressed
		if pressed:
			_update_joy(event.position)
		else:
			joy_vec = Vector2.ZERO
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		_update_joy(event.position)

func _update_joy(pos: Vector2) -> void:
	joy_center = joy.size * 0.5
	var v: Vector2 = pos - joy_center
	if v.length() > joy_radius:
		v = v.normalized() * joy_radius
	joy_vec = v / joy_radius

func _draw_joy() -> void:
	var c: Vector2 = joy.size * 0.5
	joy.draw_circle(c, joy_radius + 10.0, Color(0.04, 0.08, 0.11, 0.42))
	joy.draw_arc(c, joy_radius + 8.0, 0.0, TAU, 48, Color(0.55, 0.68, 0.72, 0.45), 2.0)
	joy.draw_arc(c, joy_radius * 0.5, 0.0, TAU, 32, Color(0.55, 0.68, 0.72, 0.20), 1.0)
	var knob: Vector2 = c + joy_vec * joy_radius
	joy.draw_circle(knob, 30.0, Color(0.16, 0.32, 0.42, 0.92))
	joy.draw_arc(knob, 30.0, 0.0, TAU, 32, C_GOLD, 2.5)
	joy.draw_circle(c, 4.0, Color(0.55, 0.68, 0.72, 0.5))

func _mk_btn(text: String, l: int, t: int, r: int, b: int, accent: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.anchor_left = 1.0
	btn.anchor_top = 1.0
	btn.anchor_right = 1.0
	btn.anchor_bottom = 1.0
	btn.offset_left = float(l)
	btn.offset_top = float(t)
	btn.offset_right = float(r)
	btn.offset_bottom = float(b)
	btn.focus_mode = Control.FOCUS_NONE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.20, 0.27, 0.86) if not accent else Color(0.30, 0.22, 0.08, 0.92)
	sb.border_color = C_GOLD if accent else Color(0.30, 0.52, 0.62, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	var sbh := sb.duplicate()
	sbh.bg_color = Color(0.35, 0.50, 0.58, 0.95) if not accent else Color(0.55, 0.40, 0.12, 0.95)
	sbh.border_color = C_GOLD
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("pressed", sbh)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_color_override("font_color", C_TEXT)
	btn.add_theme_color_override("font_pressed_color", Color(1, 0.95, 0.8))
	btn.add_theme_font_size_override("font_size", 17)
	add_child(btn)
	return btn

func set_dialog(d: Dictionary) -> void:
	dialog = d
	for b in _dlg_btns:
		if is_instance_valid(b):
			b.queue_free()
	_dlg_btns.clear()
	for b in _dlg_extra:
		if is_instance_valid(b):
			b.queue_free()
	_dlg_extra.clear()
	if dialog.is_empty():
		return
	var sz: Vector2 = root_ctl.size
	var w: float = 760.0
	var opts: Array = dialog.get("options", [])
	var n: int = opts.size()
	var cols: int = mini(n, 4)
	# Long labels (region events carry whole orders) cannot share a row: Godot grows a Button
	# to its text, so three of them overlap. Stack them one per row at full width instead.
	var longest: int = 0
	for o in opts:
		longest = maxi(longest, String((o as Dictionary).get("label", "?")).length())
	if longest > 22:
		cols = 1
	var rows: int = int(ceil(float(n) / float(cols)))
	# 56 px tall options with 64 px rows: the old 46 px targets were below the 48 px that
	# a fingertip hits reliably on an iPad.
	var hgt: float = 122.0 + float(rows) * 64.0 + 14.0
	_dlg_rect = Rect2(sz.x * 0.5 - w * 0.5, sz.y - hgt - 190.0, w, hgt)
	var bw: float = (w - 48.0 - float(cols - 1) * 12.0) / float(cols)
	var y0: float = _dlg_rect.position.y + hgt - 68.0 - float(rows - 1) * 64.0
	# Touch-first: every panel carries a close button of its own. Options are optional (a
	# plain info card has none) and ESC does not exist on the iPad, so a panel without
	# options used to trap the player.
	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.size = Vector2(48.0, 48.0)
	close_btn.position = Vector2(_dlg_rect.position.x + w - 60.0, _dlg_rect.position.y + 8.0)
	close_btn.focus_mode = Control.FOCUS_NONE
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.16, 0.13, 0.08, 0.95)
	csb.border_color = C_GOLD
	csb.set_border_width_all(1)
	csb.set_corner_radius_all(8)
	close_btn.add_theme_stylebox_override("normal", csb)
	close_btn.add_theme_stylebox_override("hover", csb)
	close_btn.add_theme_stylebox_override("pressed", csb)
	close_btn.add_theme_color_override("font_color", C_TEXT)
	close_btn.add_theme_font_size_override("font_size", 20)
	close_btn.pressed.connect(func(): dialog_closed.emit())
	add_child(close_btn)
	_dlg_extra.append(close_btn)
	for i in n:
		var o: Dictionary = opts[i]
		var btn := Button.new()
		btn.text = String(o.get("label", "?"))
		var col: int = i % cols
		var row: int = i / cols
		btn.position = Vector2(_dlg_rect.position.x + 24.0 + col * (bw + 12.0), y0 + row * 64.0)
		btn.size = Vector2(bw, 56.0)
		btn.clip_text = true
		btn.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.16, 0.13, 0.08, 0.95)
		sb.border_color = C_GOLD
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		var sbh := sb.duplicate()
		sbh.bg_color = Color(0.34, 0.26, 0.10, 0.98)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sbh)
		btn.add_theme_stylebox_override("pressed", sbh)
		btn.add_theme_color_override("font_color", C_TEXT)
		btn.add_theme_font_size_override("font_size", 15)
		var cb: Callable = o.get("cb", Callable())
		if cb.is_valid():
			btn.pressed.connect(cb)
		add_child(btn)
		_dlg_btns.append(btn)

func _minimap_ship(c: CanvasItem, p: Vector2, hdg: float, col: Color, r: float, length: float) -> void:
	var dir := Vector2(sin(hdg), -cos(hdg))
	var side := Vector2(-dir.y, dir.x)
	var L: float = clampf(length * 0.09, 3.0, 9.0)
	var B: float = clampf(L * 0.34, 1.2, 3.2)
	var bow: Vector2 = p + dir * L * 0.5
	var stern: Vector2 = p - dir * L * 0.45
	var w1: Vector2 = p + side * B * 0.5
	var w2: Vector2 = p - side * B * 0.5
	c.draw_colored_polygon(PackedVector2Array([bow, w1, stern, w2]), Color(col.r, col.g, col.b, 0.85))
	c.draw_line(bow, stern, col.lightened(0.3), 1.0)
	# a mast tick for each mast, so a 4-master does not read like a cutter
	var masts: int = clampi(int(round(length / 18.0)) + 1, 1, 4)
	for i in masts:
		var t: float = (float(i) + 1.0) / (float(masts) + 1.0) - 0.25
		var mp2: Vector2 = p + dir * (L * t)
		c.draw_line(mp2 - side * B * 0.4, mp2 + side * B * 0.4, Color(0.95, 0.95, 0.85, 0.9), 1.0)

func _make_buttons() -> void:
	var b_port := _mk_btn("PORT", -258, -150, -160, -52, true)
	var b_stbd := _mk_btn("STBD", -146, -150, -48, -52, true)
	var b_board := _mk_btn("BOARD", -258, -256, -160, -158)
	var b_pump := _mk_btn("PUMP", -146, -256, -48, -158)
	var b_dock := _mk_btn("DOCK  [E]", -258, -366, -48, -306)
	var b_crew := _mk_btn("CREW  [C]", -258, -476, -158, -426)
	var b_chart := _mk_btn("CHART  [M]", -146, -476, -48, -426)
	var b_dig := _mk_btn("DIG [F]", -152, -420, -48, -370)
	var b_helm := _mk_btn("AUTO-HELM", -258, -420, -158, -370)
	b_dig.name = "DigBtn"
	b_dig.visible = false
	b_dig.pressed.connect(func():
		if main != null:
			main._dig())
	b_helm.pressed.connect(func():
		if main != null:
			main._toggle_helm())
	b_chart.pressed.connect(func():
		if main != null:
			main._toggle_chart())
	b_dock.name = "DockBtn"
	b_dock.visible = false
	b_dock.button_down.connect(func():
		if main != null:
			main.on_dock_pressed())
	var b_zoom_in := _mk_btn("+", -70, -370, -22, -322)
	var b_zoom_out := _mk_btn("-", -70, -322, -22, -274)
	b_port.button_down.connect(func(): fire_flags["port"] = true)
	b_port.button_up.connect(func(): fire_flags["port"] = false)
	b_stbd.button_down.connect(func(): fire_flags["stbd"] = true)
	b_stbd.button_up.connect(func(): fire_flags["stbd"] = false)
	b_board.button_down.connect(func(): fire_flags["board"] = true)
	b_board.button_up.connect(func(): fire_flags["board"] = false)
	b_pump.button_down.connect(func(): fire_flags["pump"] = true)
	b_pump.button_up.connect(func(): fire_flags["pump"] = false)
	b_zoom_in.pressed.connect(func():
		if main != null:
			main.zoom_camera(0.86))
	b_zoom_out.pressed.connect(func():
		if main != null:
			main.zoom_camera(1.16))
	b_crew.pressed.connect(func():
		if main != null:
			main._toggle_crew())
	_touch_btns = {"port": b_port, "stbd": b_stbd, "board": b_board, "pump": b_pump,
		"dock": b_dock, "crew": b_crew, "chart": b_chart, "dig": b_dig, "helm": b_helm,
		"zoom_in": b_zoom_in, "zoom_out": b_zoom_out}

## Touch rectangle of every live HUD control in viewport (canvas) coordinates, plus the
## joystick and any dialog option buttons, for the web test bridge. Buttons that are
## hidden right now (DOCK out of range, DIG not ready) are simply absent.
func touch_rects() -> Dictionary:
	var out: Dictionary = {}
	for k in _touch_btns:
		var b = _touch_btns[k]
		if b != null and is_instance_valid(b) and b.is_visible_in_tree() and b.size.x > 1.0:
			out[String(k)] = [b.global_position.x, b.global_position.y, b.size.x, b.size.y]
	if joy != null and is_instance_valid(joy) and joy.is_visible_in_tree():
		out["joy"] = [joy.global_position.x, joy.global_position.y, joy.size.x, joy.size.y]
	for i in _dlg_btns.size():
		var db = _dlg_btns[i]
		if db != null and is_instance_valid(db) and db.is_visible_in_tree():
			out["dlg_%d" % i] = [db.global_position.x, db.global_position.y, db.size.x, db.size.y]
	return out

# ---------------------------------------------------------------- drawing

func _bar(ctl: Control, rect: Rect2, frac: float, color: Color, label: String, value: String) -> void:
	ctl.draw_rect(rect, Color(0.10, 0.13, 0.16, 0.92))
	var w: float = maxf(0.0, minf(1.0, frac)) * (rect.size.x - 4.0)
	if w > 1.0:
		ctl.draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(w, rect.size.y - 4.0)), color)
	ctl.draw_rect(rect, Color(0.45, 0.55, 0.58, 0.5), false, 1.0)
	ctl.draw_string(_font, rect.position + Vector2(8, rect.size.y - 6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_TEXT)
	ctl.draw_string(_font, rect.position + Vector2(rect.size.x - 60, rect.size.y - 6), value, HORIZONTAL_ALIGNMENT_RIGHT, 54, 13, C_TEXT)

func _num(v: Variant, dflt: float) -> float:
	## tolerant numeric read: a missing or odd-typed state value falls back, never throws
	if v is float:
		return float(v)
	if v is int:
		return float(v)
	return dflt

func _draw_hud() -> void:
	var c: Control = root_ctl
	var sz: Vector2 = c.size
	var st: Dictionary = main.hud_state() if main != null else {}
	if st.is_empty():
		return
	# --- top bar
	c.draw_rect(Rect2(0, 0, sz.x, 54), C_BG)
	c.draw_rect(Rect2(0, 54, sz.x, 2), Color(0.85, 0.69, 0.29, 0.35))
	c.draw_string(_font_bold, Vector2(20, 35), "PLUNDER TIDES", HORIZONTAL_ALIGNMENT_LEFT, -1, 21, C_GOLD)
	c.draw_rect(Rect2(216, 16, 2, 24), Color(0.85, 0.69, 0.29, 0.35))
	c.draw_string(_font, Vector2(234, 34), "GOLD  %d" % int(st.get("gold", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, C_TEXT)
	c.draw_string(_font, Vector2(392, 34), "RENOWN  %d" % int(st.get("renown", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, C_TEXT)
	# rank beside the renown number; the inline slot ends where the CREW column starts (x 556),
	# so a long rank drops onto the free row under the renown instead of overrunning it.
	var rank: String = String(st.get("title", "Deckhand"))
	if rank != "":
		var rn_x: float = 392.0
		var rn_w: float = _font.get_string_size("RENOWN  %d" % int(_num(st.get("renown", 0), 0.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var rank_txt: String = "· " + rank.to_upper()
		var rank_w: float = _font.get_string_size(rank_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var rx: float = rn_x + rn_w + 10.0
		if rx + rank_w < 548.0:
			c.draw_string(_font, Vector2(rx, 34), rank_txt, HORIZONTAL_ALIGNMENT_LEFT, 548.0 - rx, 12, C_MUTED)
		else:
			c.draw_string(_font, Vector2(rn_x, 48), rank_txt, HORIZONTAL_ALIGNMENT_LEFT, 320.0, 10, Color(0.80, 0.66, 0.32, 0.9))
	c.draw_string(_font, Vector2(556, 34), "CREW  %d/%d" % [int(st.get("crew", 0)), int(st.get("crew_max", 0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, C_TEXT)
	# wind rose + point of sail
	var wf = st.get("wind", {})
	if wf is Dictionary and not (wf as Dictionary).is_empty():
		var wdd: Dictionary = wf
		var kx: float = 726.0
		c.draw_rect(Rect2(kx, 12, 212, 32), Color(0.06, 0.14, 0.19, 0.55))
		c.draw_rect(Rect2(kx, 12, 2, 32), Color(0.85, 0.69, 0.29, 0.4))
		var wdir2: Vector2 = wdd.get("dir", Vector2(1, 0))
		var cpos := Vector2(kx + 18, 28)
		c.draw_arc(cpos, 11.0, 0.0, TAU, 20, Color(0.6, 0.75, 0.8, 0.5), 1.0)
		c.draw_line(cpos - wdir2 * 8.0, cpos + wdir2 * 8.0, C_GOLD, 2.0)
		c.draw_circle(cpos + wdir2 * 8.0, 2.6, C_GOLD, true)
		c.draw_string(_font, Vector2(kx + 36, 26), "%d kn" % int(round(float(wdd.get("speed", 0.0)) * 1.9438)), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, C_TEXT)
		# point of sail on the left of the second line, helm status on the right:
		# "BROAD REACH" at 10 px is ~66 px wide, so the helm column starts past it.
		c.draw_string(_font, Vector2(kx + 36, 40), String(st.get("point", "running")).to_upper().replace("_", " "), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)
		var helm_txt: String = ("AUTO " if bool(st.get("course_on", false)) else "MAN  ") + String(st.get("course", ""))
		c.draw_string(_font, Vector2(kx + 128, 40), helm_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_MUTED)
	# the helm button says what it does: MANUAL is the player steering, AUTO holds the
	# current course. "HELM" alone read as a mystery button in playtesting.
	var hb = _touch_btns.get("helm")
	if hb != null and is_instance_valid(hb):
		var on: bool = bool(st.get("course_on", false))
		hb.text = ("AUTO %s" % String(st.get("course", ""))) if on else "AUTO-HELM"
		hb.add_theme_color_override("font_color", C_GOLD if on else C_TEXT)
	# wanted
	var wx: float = sz.x - 330.0
	c.draw_string(_font, Vector2(wx, 20), "WANTED", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_MUTED)
	_bar(c, Rect2(wx, 27, 200, 18), float(st.get("wanted", 0.0)) / 100.0, C_DANGER, "", "")
	# the number belongs on the bar: an empty meter with no value reads as an input box
	c.draw_string(_font, Vector2(wx + 186, 40), "%d" % int(round(float(st.get("wanted", 0.0)))),
		HORIZONTAL_ALIGNMENT_RIGHT, -1, 12, C_MUTED)
	c.draw_string(_font, Vector2(wx + 210, 34), "D%d  %s" % [int(st.get("day", 1)), String(st.get("clock", "00:00"))], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, C_MUTED)

	# --- ship panel (bottom-left above joystick)
	var px: float = 254.0
	var py: float = sz.y - 250.0
	c.draw_rect(Rect2(px, py, 268, 158), C_BG)
	c.draw_rect(Rect2(px, py, 4, 158), C_GOLD)
	c.draw_string(_font_bold, Vector2(px + 14, py + 24), String(st.get("ship_name", "—")).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, C_GOLD)
	c.draw_string(_font, Vector2(px + 14, py + 42), String(st.get("ship_class", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_MUTED)
	var look = st.get("captain_look", {})
	if look is Dictionary and not (look as Dictionary).is_empty():
		var sig: String = PortraitGen.look_signature(look)
		if not _bust_cache.has(sig):
			if _bust_cache.size() > 6:
				_bust_cache.clear()
			_bust_cache[sig] = PortraitGen.make(look, 96)
		if _bust_cache[sig] != null:
			c.draw_texture_rect(_bust_cache[sig], Rect2(px + 216, py + 2, 42, 42), false, Color(1, 1, 1, 0.95))
	_bar(c, Rect2(px + 12, py + 50, 244, 18), float(st.get("hull", 0.0)) / maxf(1.0, float(st.get("hull_max", 1.0))), C_GREEN, "HULL", "%d" % int(st.get("hull", 0)))
	_bar(c, Rect2(px + 12, py + 72, 244, 18), float(st.get("sail_hp", 1.0)), Color(0.82, 0.80, 0.72), "SAIL", "%d%%" % int(float(st.get("sail_hp", 1.0)) * 100.0))
	_bar(c, Rect2(px + 12, py + 94, 244, 18), float(st.get("water", 0.0)), C_BLUE, "WATER", "%d%%" % int(float(st.get("water", 0.0)) * 100.0))
	if float(st.get("water", 0.0)) > 0.02:
		var n: int = int(st.get("leaks", 0))
		c.draw_string(_font, Vector2(px + 12, py + 128), "%d LEAKS · %d CREW ON PUMP" % [n, int(st.get("pumpers", 0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_DANGER)
	c.draw_string(_font, Vector2(px + 12, py + 148), "HIDDEN RESERVE  %dg" % int(st.get("stash", 0.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.78, 0.70, 0.42))
	if int(st.get("deaths", 0)) > 0:
		c.draw_string(_font, Vector2(px + 176, py + 148), "DEATHS %d" % int(st.get("deaths", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.65, 0.45, 0.42))
	if float(st.get("corpse_dist", -1.0)) >= 0.0:
		c.draw_string(_font, Vector2(sz.x * 0.5 - 90, sz.y - 320), "WRECK  %dm" % int(st.get("corpse_dist", 0.0)), HORIZONTAL_ALIGNMENT_CENTER, 180, 14, Color(0.85, 0.6, 0.4))

	# --- prisoners + active contract: annex strip under the ship panel (same px/width as the
	#     panel; the panel itself is full to its bottom edge, so nothing above is moved)
	var pv = st.get("prisoners", 0)
	var n_prisoners: int = (pv as Array).size() if pv is Array else int(_num(pv, 0.0))
	var cv = st.get("contract", "")
	var contract: String = ""
	if cv is String:
		contract = cv
	elif cv is Dictionary:
		contract = String((cv as Dictionary).get("title", (cv as Dictionary).get("name", "")))
	if n_prisoners > 0 or contract != "":
		var ay: float = py + 158.0
		c.draw_rect(Rect2(px, ay, 268, 40), C_BG)
		c.draw_rect(Rect2(px, ay, 4, 40), Color(0.85, 0.69, 0.29, 0.5))
		if n_prisoners > 0:
			c.draw_string(_font, Vector2(px + 14, ay + 20), "PRISONERS  %d  IRONS" % n_prisoners, HORIZONTAL_ALIGNMENT_LEFT, 244, 12, Color(0.86, 0.80, 0.60))
		if contract != "":
			c.draw_string(_font, Vector2(px + 14, ay + 36), "CONTRACT  " + contract, HORIZONTAL_ALIGNMENT_LEFT, 244, 11, C_MUTED)

	# --- provisions panel (right of the ship panel): what is left, in days
	var qx: float = px + 284.0
	var qy: float = py + 58.0
	var qw: float = 258.0
	c.draw_rect(Rect2(qx, qy, qw, 126), C_BG)
	c.draw_rect(Rect2(qx, qy, 4, 126), Color(0.85, 0.69, 0.29, 0.5))
	c.draw_string(_font_bold, Vector2(qx + 14, qy + 20), "PROVISIONS", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_GOLD)
	var dfood: float = float(st.get("days_food", 0.0))
	var dwater: float = float(st.get("days_water", 0.0))
	var fcol: Color = C_GREEN
	if dfood < 5.0:
		fcol = C_DANGER
	elif dfood < 12.0:
		fcol = C_GOLD
	var wcol: Color = C_BLUE
	if dwater < 5.0:
		wcol = C_DANGER
	elif dwater < 12.0:
		wcol = C_GOLD
	_bar(c, Rect2(qx + 14, qy + 28, qw - 130, 14), clampf(dfood / 30.0, 0.0, 1.0), fcol, "FOOD", "%d" % int(st.get("rations", 0)))
	c.draw_string(_font, Vector2(qx + qw - 112, qy + 41), "%.1f d" % dfood, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, fcol)
	_bar(c, Rect2(qx + 14, qy + 48, qw - 130, 14), clampf(dwater / 30.0, 0.0, 1.0), wcol, "WATER", "%d" % int(st.get("water_store", 0)))
	c.draw_string(_font, Vector2(qx + qw - 112, qy + 61), "%.1f d" % dwater, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, wcol)
	var risk: float = float(st.get("mutiny_risk", 0.0))
	var rcol: Color = C_GREEN
	if risk > 0.6:
		rcol = C_DANGER
	elif risk > 0.35:
		rcol = C_GOLD
	c.draw_string(_font, Vector2(qx + 14, qy + 82), "MUTINY", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_MUTED)
	c.draw_string(_font_bold, Vector2(qx + 74, qy + 82), "%d%%" % int(risk * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, rcol)
	c.draw_string(_font, Vector2(qx + 130, qy + 82), "%d aboard · %.2f/day" % [int(st.get("crew", 0)), 0.12 * float(st.get("crew", 0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)
	# hold: how full, and what the weight costs in knots
	var cr: float = float(st.get("cargo_ratio", 0.0))
	var ccol: Color = C_TEXT
	if cr > 0.95:
		ccol = C_DANGER
	elif cr > 0.7:
		ccol = C_GOLD
	_bar(c, Rect2(qx + 14, qy + 92, qw - 130, 14), cr, ccol, "HOLD", "%d/%d" % [int(st.get("cargo_used", 0)), int(st.get("cargo_cap", 0))])
	c.draw_string(_font, Vector2(qx + qw - 112, qy + 105), "-%.1f kn" % float(st.get("kn_lost", 0.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ccol)
	c.draw_string(_font, Vector2(qx + 14, qy + 120), "G: throw cargo overboard", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_MUTED)

	# --- region strip (top, below bar)
	var rname: String = String(st.get("region", "Open Sea"))
	var danger: float = float(st.get("danger", 0.0))
	c.draw_rect(Rect2(sz.x * 0.5 - 170, 62, 340, 26), C_BG_SOFT)
	c.draw_string(_font, Vector2(sz.x * 0.5 - 160, 80), rname.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, C_TEXT)
	var dc: Color = C_GREEN.lerp(C_DANGER, clampf(danger, 0.0, 1.0))
	c.draw_circle(Vector2(sz.x * 0.5 + 150, 75), 5.0, dc)

	# --- minimap (top-right)
	var ms: float = 132.0
	var mp := Rect2(sz.x - ms - 12, 62, ms, ms)
	c.draw_rect(mp, Color(0.03, 0.09, 0.12, 0.86))
	var blips: Array = st.get("blips", [])
	for bl in blips:
		var p: Vector2 = bl["p"]
		var col: Color = bl["c"]
		var bp: Vector2 = mp.position + Vector2(ms * 0.5, ms * 0.5) + p * (ms * 0.5)
		if bool(bl.get("tri", false)):
			_minimap_ship(c, bp, float(bl.get("hdg", 0.0)), col, float(bl.get("r", 3.0)), float(bl.get("len", 12.0)))
		else:
			c.draw_circle(bp, float(bl.get("r", 3.0)), col)
	c.draw_rect(mp, Color(0.85, 0.69, 0.29, 0.5), false, 1.0)
	c.draw_string(_font, mp.position + Vector2(6, ms - 6), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_MUTED)

	# contacts outside the frame get an edge chevron
	for bl in blips:
		var p: Vector2 = bl["p"]
		if absf(p.x) < 0.60 and absf(p.y) < 0.60:
			continue
		var col: Color = bl["c"]
		var ctr: Vector2 = sz * 0.5
		var screen: Vector2 = ctr + p * Vector2(sz.x * 0.36, sz.y * 0.42)
		var inside: bool = screen.x > 34.0 and screen.x < sz.x - 34.0 and screen.y > 70.0 and screen.y < sz.y - 160.0
		if inside:
			continue
		var dv: Vector2 = (screen - ctr).normalized()
		var edge: Vector2 = ctr + dv * (minf(sz.x, sz.y) * 0.5 - 54.0)
		var perp: Vector2 = Vector2(-dv.y, dv.x)
		c.draw_colored_polygon(PackedVector2Array([edge + dv * 11.0, edge - dv * 5.0 + perp * 8.0, edge - dv * 5.0 - perp * 8.0]), col)

	# --- docked / prompt
	var prompt: String = String(st.get("prompt", ""))
	if prompt != "":
		var w: float = 380.0
		c.draw_rect(Rect2(sz.x * 0.5 - w * 0.5, sz.y - 120, w, 40), Color(0.06, 0.12, 0.16, 0.9))
		c.draw_rect(Rect2(sz.x * 0.5 - w * 0.5, sz.y - 120, w, 40), C_GOLD, false, 1.5)
		c.draw_string(_font, Vector2(sz.x * 0.5 - w * 0.5, sz.y - 95), prompt, HORIZONTAL_ALIGNMENT_CENTER, w, 18, C_TEXT)

	# --- standing with the port you are docked in: a short line under the DOCK prompt text,
	#     inside the same near-port box (its own chip when no prompt is on screen)
	if bool(st.get("at_port", false)):
		var rep: float = _num(st.get("rep_here", -999.0), -999.0)
		if rep > -900.0:
			var ri: int = int(round(rep))
			var s_col: Color = C_MUTED
			if ri > 0:
				s_col = C_GREEN
			elif ri < 0:
				s_col = C_DANGER
			var st_txt: String = "STANDING  %s%d" % ["+" if ri > 0 else "", ri]
			var pn: String = String(st.get("port_name", ""))
			if pn != "":
				st_txt += "  ·  " + pn.to_upper()
			var bwid: float = 380.0
			var bx: float = sz.x * 0.5 - bwid * 0.5
			if prompt == "":
				c.draw_rect(Rect2(bx, sz.y - 120, bwid, 40), Color(0.06, 0.12, 0.16, 0.9))
				c.draw_rect(Rect2(bx, sz.y - 120, bwid, 40), C_GOLD, false, 1.5)
				c.draw_string(_font, Vector2(bx + 8, sz.y - 95), st_txt, HORIZONTAL_ALIGNMENT_CENTER, bwid - 16, 18, s_col)
			else:
				c.draw_string(_font, Vector2(bx + 10, sz.y - 85), st_txt, HORIZONTAL_ALIGNMENT_CENTER, bwid - 20, 11, s_col)

	# --- combat banner
	if bool(st.get("in_combat", false)):
		c.draw_rect(Rect2(0, 54, sz.x, 3), C_DANGER)
		c.draw_string(_font, Vector2(sz.x * 0.5 - 60, 104), "COMBAT", HORIZONTAL_ALIGNMENT_CENTER, 120, 16, C_DANGER)

	# --- log toasts
	var logs: Array = st.get("log", [])
	for i in logs.size():
		c.draw_string(_font, Vector2(16, sz.y - 270 - i * 18), String(logs[i]), HORIZONTAL_ALIGNMENT_LEFT, 620, 14, Color(0.92, 0.9, 0.8, 0.85))

	# --- dock button only while a harbour is in reach and no dialog is open
	var dock_btn := get_node_or_null("DockBtn")
	if dock_btn != null:
		dock_btn.visible = prompt != "" and dialog.is_empty()
	var dig_btn := get_node_or_null("DigBtn")
	if dig_btn != null:
		dig_btn.visible = bool(st.get("dig_ready", false)) and dialog.is_empty()
	if bool(st.get("dig_ready", false)) and dialog.is_empty():
		c.draw_string(_font_bold, Vector2(sz.x * 0.5 - 150, sz.y * 0.5 + 120), "X marks the sand — DIG [F]", HORIZONTAL_ALIGNMENT_CENTER, 300, 16, Color(0.95, 0.85, 0.45))

	# --- dialog box
	if not dialog.is_empty():
		_draw_dialog(c)

func _draw_dialog(c: Control) -> void:
	var r: Rect2 = _dlg_rect
	c.draw_rect(Rect2(r.position + Vector2(6, 6), r.size), Color(0, 0, 0, 0.45))
	c.draw_rect(r, Color(0.08, 0.065, 0.045, 0.95))
	c.draw_rect(r, C_GOLD, false, 2.0)
	c.draw_rect(Rect2(r.position + Vector2(8, 8), Vector2(r.size.x - 16, 2)), Color(0.85, 0.69, 0.29, 0.45))
	var title: String = String(dialog.get("title", ""))
	c.draw_string(_font_bold, r.position + Vector2(24, 40), title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 48, 22, C_GOLD)
	var body: String = String(dialog.get("text", ""))
	c.draw_multiline_string(_font, r.position + Vector2(24, 74), body, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 48, 15, 3, Color(0.89, 0.87, 0.79))
