extends CanvasLayer
## Tutorial card: presents the current step of scripts/quest/tutorial.gd.
## Read-only overlay — there is no button that advances or completes a step. The mission
## advances in tutorial.gd only when its live check passes; open()/refresh()/sync() just
## draw whatever state() publishes. No autoloads: state is passed in, so the screen can be
## driven and tested headless. The only control is HIDE (>= 56 px) which dismisses the
## card; the mission keeps running underneath.

const C_CARD := Color(0.05, 0.08, 0.11, 0.93)
const C_EDGE := Color(0.85, 0.69, 0.29, 0.85)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_DONE := Color(0.40, 0.72, 0.45)
const C_BAR_BG := Color(0.12, 0.18, 0.22, 0.95)
const C_BTN_BG := Color(0.14, 0.11, 0.07, 0.96)

const PAD := 12.0
const MARGIN := 16.0
const PANEL_TOP := 60.0
const PANEL_MAX_W := 460.0
const PANEL_MIN_W := 220.0
const CLOSE_W := 64.0
const CLOSE_H := 56.0
const CLOSE_INSET := 8.0
const MIN_TOUCH := 56.0
const HEADER_H := 26.0
const TITLE_H := 26.0
const TARGET_H := 22.0
const TARGET_LABEL_W := 56.0
const METER_H := 12.0
const LINE_BODY := 20.0
const MAX_BODY_LINES := 3
const REWARD_MIN_HEADER_W := 240.0
const REWARD_KEYS := ["gold", "rations", "water", "renown"]

const FS_HEADER := 13
const FS_TITLE := 21
const FS_BODY := 15
const FS_TARGET := 15
const FS_REWARD := 13
const FS_BUTTON := 14

var root: Control
var _font: Font
var _font_bold: Font
var _close_btn: Button
var _state: Dictionary = {}
var _meter: float = 0.0
var _open: bool = false


func _ready() -> void:
	layer = 18
	visible = false
	_ensure_fonts()
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.draw.connect(_draw_card)
	root.resized.connect(_place_button)
	var b := Button.new()
	b.text = "HIDE"
	b.focus_mode = Control.FOCUS_NONE
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_BTN_BG
	sb.border_color = C_GOLD
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	for s in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(s, sb)
	b.add_theme_color_override("font_color", C_TEXT)
	b.add_theme_font_size_override("font_size", FS_BUTTON)
	b.pressed.connect(close)
	add_child(b)
	_close_btn = b
	_place_button()


# ------------------------------------------------------------------------- API

## Show the card for a published state (tutorial.state()), with its 0..1 meter.
func open(st: Dictionary, meter: float = 0.0) -> void:
	_apply(st, meter)
	_open = true
	visible = true


## Redraw in place. Never changes whether the card is open and never touches the mission.
func refresh(st: Dictionary, meter: float = 0.0) -> void:
	_apply(st, meter)


## Follow a tutorial object: draws tut.state() and tut.meter(ctx). Read-only.
func sync(tut, ctx: Dictionary) -> void:
	if tut == null or not tut.has_method("state"):
		return
	var m: float = 0.0
	if tut.has_method("meter"):
		m = float(tut.meter(ctx))
	refresh(tut.state(), m)


func close() -> void:
	_open = false
	visible = false


func is_open() -> bool:
	return _open


func font_sizes() -> Dictionary:
	return {"header": FS_HEADER, "title": FS_TITLE, "body": FS_BODY,
		"target": FS_TARGET, "reward": FS_REWARD, "button": FS_BUTTON}


## " +10 GOLD +20 RENOWN" for a reward dict, "" when there is nothing to show.
static func reward_text(rw) -> String:
	if typeof(rw) != TYPE_DICTIONARY:
		return ""
	var d: Dictionary = rw
	var parts: Array = []
	for k in REWARD_KEYS:
		if not d.has(k):
			continue
		var v = d[k]
		if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
			continue
		var n: int = int(round(float(v)))
		if n > 0:
			parts.append("+%d %s" % [n, String(k).to_upper()])
	return " ".join(PackedStringArray(parts))


## Header line the card draws for a state. `ack` is the flash the game shows for
## HOLD_ACK_S after a step is earned, so the player sees the step they just finished
## instead of the next one.
static func header_text(st) -> String:
	if typeof(st) != TYPE_DICTIONARY:
		return "TUTORIAL"
	var d: Dictionary = st
	if bool(d.get("ack", false)):
		return "STEP %d COMPLETE" % int(d.get("step", 1))
	if bool(d.get("done", false)):
		return "TUTORIAL COMPLETE"
	return "TUTORIAL %d / %d" % [int(d.get("step", 1)), int(d.get("total", 10))]


## Screen-space layout for a viewport size. Pure geometry so tests can check touch sizes
## and safe placement without a rendered frame.
func layout_for(sz: Vector2) -> Dictionary:
	_ensure_fonts()
	var w: float = minf(PANEL_MAX_W, maxf(PANEL_MIN_W, sz.x - 2.0 * MARGIN))
	var px: float = MARGIN
	var py: float = PANEL_TOP
	var content_w: float = w - 2.0 * PAD
	var body_txt: String = String(_state.get("text", ""))
	var lines: int = _body_lines(body_txt, content_w)
	var body_h: float = float(lines) * LINE_BODY
	var header_w: float = maxf(80.0, w - CLOSE_W - PAD - 18.0)
	var header := Rect2(px + PAD, py + PAD, header_w, HEADER_H)
	var title := Rect2(px + PAD, header.end.y + 2.0, header_w, TITLE_H)
	var body := Rect2(px + PAD, title.end.y + 4.0, content_w, body_h)
	var target := Rect2(px + PAD, body.end.y + 6.0, content_w, TARGET_H)
	var meter := Rect2(px + PAD, target.end.y + 6.0, content_w, METER_H)
	var close_r := Rect2(px + w - CLOSE_W - CLOSE_INSET, py + CLOSE_INSET, CLOSE_W, CLOSE_H)
	var total_h: float = PAD + HEADER_H + 2.0 + TITLE_H + 4.0 + body_h + 6.0 + TARGET_H \
		+ 6.0 + METER_H + PAD
	var panel := Rect2(px, py, w, total_h)
	return {
		"panel": panel,
		"close": close_r,
		"header": header,
		"title": title,
		"body": body,
		"target": target,
		"meter": meter,
		"lines": lines,
	}


## Published snapshot of the card, including the rects it drew last.
func state() -> Dictionary:
	var sz: Vector2 = Vector2(1280.0, 720.0)
	if root != null and root.size.x >= 2.0 and root.size.y >= 2.0:
		sz = root.size
	var L: Dictionary = layout_for(sz)
	var panel: Rect2 = L["panel"]
	var close_r: Rect2 = L["close"]
	var rw: Dictionary = {}
	var raw_rw = _state.get("reward", {})
	if typeof(raw_rw) == TYPE_DICTIONARY:
		rw = (raw_rw as Dictionary).duplicate(true)
	return {
		"open": _open,
		"step": int(_state.get("step", 0)),
		"total": int(_state.get("total", 10)),
		"id": String(_state.get("id", "")),
		"title": String(_state.get("title", "")),
		"text": String(_state.get("text", "")),
		"target": String(_state.get("target", "")),
		"reward": rw,
		"done": bool(_state.get("done", false)),
		"ack": bool(_state.get("ack", false)),
		"meter": _meter,
		"close_rect": [close_r.position.x, close_r.position.y, close_r.size.x, close_r.size.y],
		"panel_rect": [panel.position.x, panel.position.y, panel.size.x, panel.size.y],
	}


# ------------------------------------------------------------------------- internals

func _ensure_fonts() -> void:
	if _font == null:
		_font = load("res://assets/fonts/DejaVuSans.ttf")
		if _font == null:
			_font = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = load("res://assets/fonts/DejaVuSerif-Bold.ttf")
		if _font_bold == null:
			_font_bold = _font


func _apply(st: Dictionary, meter: float) -> void:
	_state = st.duplicate(true) if typeof(st) == TYPE_DICTIONARY else {}
	_meter = clampf(meter, 0.0, 1.0)
	_place_button()
	_redraw()


func _redraw() -> void:
	if root != null:
		root.queue_redraw()


func _place_button() -> void:
	if _close_btn == null or root == null:
		return
	if root.size.x < 2.0 or root.size.y < 2.0:
		return
	var L: Dictionary = layout_for(root.size)
	var r: Rect2 = L["close"]
	_close_btn.position = r.position
	_close_btn.size = r.size


func _body_lines(txt: String, width: float) -> int:
	if txt == "":
		return 1
	if _font != null:
		var measured: Vector2 = _font.get_multiline_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT,
			width, FS_BODY)
		var lh: float = maxf(1.0, _font.get_height(FS_BODY))
		return clampi(int(ceil(measured.y / lh)), 1, MAX_BODY_LINES)
	var cpl: int = maxi(1, int(width / (float(FS_BODY) * 0.55)))
	return clampi(int(ceil(float(txt.length()) / float(cpl))), 1, MAX_BODY_LINES)


func _draw_card() -> void:
	if root == null:
		return
	var c: Control = root
	var sz: Vector2 = c.size
	if sz.x < 2.0 or sz.y < 2.0:
		return
	_ensure_fonts()
	var L: Dictionary = layout_for(sz)
	var panel: Rect2 = L["panel"]
	var header: Rect2 = L["header"]
	var title: Rect2 = L["title"]
	var body: Rect2 = L["body"]
	var target: Rect2 = L["target"]
	var meter: Rect2 = L["meter"]
	var done: bool = bool(_state.get("done", false))
	var ack: bool = bool(_state.get("ack", false))
	# card: drop shadow, plate, gold edge, gold spine
	c.draw_rect(Rect2(panel.position + Vector2(3.0, 4.0), panel.size), Color(0, 0, 0, 0.35))
	c.draw_rect(panel, C_CARD)
	c.draw_rect(panel, C_EDGE, false, 1.5)
	c.draw_rect(Rect2(panel.position, Vector2(4.0, panel.size.y)), C_GOLD)
	# header: "TUTORIAL n / 8" left, " +10 GOLD" right, inside the space left of HIDE
	var head_x: float = header.position.x + 8.0
	var head_w: float = header.size.x - 8.0
	var head_txt: String = header_text(_state)
	c.draw_string(_font_bold, Vector2(head_x, header.position.y + 18.0), head_txt,
		HORIZONTAL_ALIGNMENT_LEFT, head_w, FS_HEADER, C_DONE if (done or ack) else C_GOLD)
	var rw_txt: String = "" if done else reward_text(_state.get("reward", {}))
	if rw_txt != "" and head_w >= REWARD_MIN_HEADER_W:
		c.draw_string(_font, Vector2(head_x, header.position.y + 18.0), rw_txt,
			HORIZONTAL_ALIGNMENT_RIGHT, head_w, FS_REWARD, C_GOLD)
	# title
	var title_txt: String = String(_state.get("title", ""))
	if title_txt == "":
		title_txt = "Tutorial complete" if done else "Tutorial"
	c.draw_string(_font_bold, Vector2(title.position.x, title.position.y + 20.0), title_txt,
		HORIZONTAL_ALIGNMENT_LEFT, title.size.x, FS_TITLE, C_TEXT)
	# explanation, wrapped and capped so the card never grows into the ship panel
	var body_txt: String = String(_state.get("text", ""))
	if body_txt != "":
		c.draw_multiline_string(_font, Vector2(body.position.x, body.position.y + 15.0),
			body_txt, HORIZONTAL_ALIGNMENT_LEFT, body.size.x, FS_BODY, MAX_BODY_LINES, C_TEXT)
	# target line: muted label, gold requirement
	var tgt_txt: String = String(_state.get("target", ""))
	c.draw_string(_font, Vector2(target.position.x, target.position.y + 16.0), "TARGET",
		HORIZONTAL_ALIGNMENT_LEFT, TARGET_LABEL_W - 4.0, FS_HEADER, C_MUTED)
	if tgt_txt != "":
		c.draw_string(_font, Vector2(target.position.x + TARGET_LABEL_W, target.position.y + 16.0),
			tgt_txt, HORIZONTAL_ALIGNMENT_LEFT, target.size.x - TARGET_LABEL_W, FS_TARGET,
			C_DONE if done else C_GOLD)
	# meter: live progress towards the target, filled by the caller's 0..1 value
	c.draw_rect(meter, C_BAR_BG)
	var frac: float = clampf(_meter, 0.0, 1.0)
	if frac > 0.0:
		c.draw_rect(Rect2(meter.position, Vector2(meter.size.x * frac, meter.size.y)),
			C_DONE if done else C_GOLD)
	c.draw_rect(meter, Color(0.85, 0.69, 0.29, 0.45), false, 1.0)
