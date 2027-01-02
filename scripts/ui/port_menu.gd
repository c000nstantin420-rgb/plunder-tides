extends CanvasLayer
## Dock / port sheet — the modal the player gets when she ties up at a harbour.
##
## This is the file the old "dock menu" lived in: a plate drawn by the HUD at a
## bottom-anchored y, under the helm panel, the ship panel and the provisions panel,
## with rows that were plain Controls nobody could hit. It is now a real modal, built
## the same way the chart builds one:
##
##   * an opaque full-screen backdrop, so nothing on the sea shows through;
##   * the HUD layer hidden while the sheet is open (the HUD connects `opened`/`closed`
##     and hides its panels, joystick and buttons), and the pointer taken with a
##     MOUSE_FILTER_STOP backdrop, then given back on close;
##   * one 64 px close button, 24 px in from the plate's own corner, added LAST so it is
##     the top-most control of the sheet;
##   * every row a real 56 px Button with a press handler, and the plate laid out inside
##     a 24 px safe rect at any viewport, so it can never run off a phone screen.
##
## It sits on layer 40, above the HUD (10), the chart (20), the crew screen (21), the
## settings panel (22) and the tutorial card (30): a sheet opened while one of those is
## up wins the screen and the pointer instead of being buried under it.
##
## API
##   open(dialog)            build + show the sheet from a main.gd dialog dict
##   close()                 free it and give the HUD back
##   is_open() -> bool
##   layout_for(sz, n, th)   pure: plate, close and row rects for any viewport
##   row_rects() / row_labels() / press_row(i)   the headless + web-bridge seam
##
## Signals
##   opened / closed          the HUD uses these to hide and restore its own panels
##   row_pressed(index, id)   fired by a row Button, before the caller's callback runs

signal opened
signal closed
signal row_pressed(index: int, id: String)

## 24 px from every screen edge: the sheet's plate may not come closer.
const SAFE := 24.0
## 64 px close button, 24 px in from the plate's corner — the same numbers as the chart.
const CLOSE_PX := 64.0
const CLOSE_INSET := 24.0
## Every row is a 56 px target with 8 px between rows.
const ROW_H := 56.0
const ROW_GAP := 8.0
## Title band: 24 px inset + 64 px close button + 8 px breathing room.
const HEADER := 96.0
const PAD := 24.0
const MAX_PLATE_W := 760.0
const FONT_TITLE := 22
const FONT_BODY := 15
const FONT_ROW := 17
const FONT_CLOSE := 22

const C_BACKDROP := Color(0.03, 0.05, 0.06, 0.97)
const C_PLATE := Color(0.08, 0.065, 0.045, 0.99)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)

var data: Dictionary = {}
var plate: Rect2 = Rect2()
var close_rect: Rect2 = Rect2()
## [{id, label, rect}] — published for the tests and the web bridge.
var rows: Array = []
var row_buttons: Array = []
var close_btn: Button
var root: Control
var _font: Font
var _font_bold: Font

func _ready() -> void:
	# above the tutorial card (30) too: the sheet is the top of the stack, always
	layer = 40
	visible = false
	_font = load("res://assets/fonts/DejaVuSans.ttf")
	_font_bold = load("res://assets/fonts/DejaVuSerif-Bold.ttf")
	if _font == null:
		_font = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = _font
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# IGNORE while closed: a closed sheet must not eat the joystick or the HUD buttons.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.draw.connect(_draw_sheet)

# ------------------------------------------------------------------ layout

## Plate, close button and row rects for a viewport. Pure: no nodes, no autoloads, so the
## suite can check every resolution without a window. `n` rows, `th` pixels of body text.
func layout_for(sz: Vector2, n: int, th: float) -> Dictionary:
	var plate_w: float = minf(MAX_PLATE_W, maxf(240.0, sz.x - 2.0 * SAFE))
	var avail_h: float = maxf(160.0, sz.y - 2.0 * SAFE)
	var cols: int = 1
	var rows_n: int = maxi(1, n)
	for c in [1, 2, 3, 4]:
		cols = c
		rows_n = int(ceil(float(n) / float(c)))
		var h: float = HEADER + th + float(rows_n) * ROW_H + float(rows_n - 1) * ROW_GAP + PAD
		if h <= avail_h or c == 4:
			break
	var plate_h: float = HEADER + th + float(rows_n) * ROW_H + float(rows_n - 1) * ROW_GAP + PAD
	plate_h = minf(plate_h, avail_h)
	var px: float = (sz.x - plate_w) * 0.5
	var py: float = clampf((sz.y - plate_h) * 0.5, SAFE, maxf(SAFE, sz.y - SAFE - plate_h))
	var out_plate := Rect2(px, py, plate_w, plate_h)
	var out_close := Rect2(px + plate_w - CLOSE_INSET - CLOSE_PX, py + CLOSE_INSET, CLOSE_PX, CLOSE_PX)
	var col_w: float = (plate_w - 2.0 * PAD - float(cols - 1) * ROW_GAP) / float(cols)
	var y0: float = py + HEADER + th
	var out_rows: Array = []
	for i in n:
		var ci: int = i % cols
		var ri: int = i / cols
		out_rows.append(Rect2(px + PAD + float(ci) * (col_w + ROW_GAP), y0 + float(ri) * (ROW_H + ROW_GAP),
			col_w, ROW_H))
	return {
		"size": sz,
		"plate": out_plate,
		"close": out_close,
		"rows": out_rows,
		"cols": cols,
		"row_h": ROW_H,
		"text_h": th,
	}

func view_size() -> Vector2:
	if root != null and root.size.x > 64.0 and root.size.y > 64.0:
		return root.size
	return Vector2(1280.0, 800.0)

# ------------------------------------------------------------------ API

func is_open() -> bool:
	return visible

func open(d: Dictionary) -> void:
	data = d.duplicate(true)
	_build()
	visible = true
	if root != null:
		root.mouse_filter = Control.MOUSE_FILTER_STOP
		root.queue_redraw()
	opened.emit()

func close() -> void:
	if not visible:
		return
	_clear_rows()
	visible = false
	data = {}
	if root != null:
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.queue_redraw()
	closed.emit()

## Re-lay the sheet out for a new viewport (the HUD calls this on resize). The rows keep
## their handlers: only position and size change.
func relayout(sz: Vector2 = Vector2.ZERO) -> void:
	if not visible:
		return
	var s: Vector2 = view_size() if sz.x < 64.0 else sz
	_apply_layout(layout_for(s, rows.size(), float(data.get("text_h", 0.0))))

func row_rects() -> Array:
	var out: Array = []
	for r in rows:
		var q: Rect2 = (r as Dictionary)["rect"]
		out.append([q.position.x, q.position.y, q.size.x, q.size.y])
	return out

func row_labels() -> Array:
	var out: Array = []
	for r in rows:
		out.append(String((r as Dictionary)["label"]))
	return out

func row_at(p: Vector2) -> int:
	for i in rows.size():
		if (rows[i] as Dictionary)["rect"].has_point(p):
			return i
	return -1

## Fire a row the way a finger would: the same signal path the Button uses, so a test
## pressing row 0 exercises the handler rather than a parallel function.
func press_row(i: int) -> bool:
	if i < 0 or i >= row_buttons.size():
		return false
	var b: Button = row_buttons[i]
	if b == null or not is_instance_valid(b):
		return false
	b.pressed.emit()
	return true

# ------------------------------------------------------------------ build

func _clear_rows() -> void:
	for b in row_buttons:
		if b != null and is_instance_valid(b):
			b.queue_free()
	row_buttons.clear()
	if close_btn != null and is_instance_valid(close_btn):
		close_btn.queue_free()
	close_btn = null
	rows.clear()

func _body_text() -> String:
	return String(data.get("text", ""))

func _text_height(sz: Vector2, n: int) -> float:
	var txt: String = _body_text()
	if txt == "":
		return 0.0
	var lay: Dictionary = layout_for(sz, n, 0.0)
	var plate_w: float = (lay["plate"] as Rect2).size.x
	var width: float = maxf(120.0, plate_w - 2.0 * PAD)
	var m: Vector2 = _font.get_multiline_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, width, FONT_BODY)
	return m.y

func _build() -> void:
	_clear_rows()
	var sz: Vector2 = view_size()
	var opts: Array = data.get("options", []) if data.get("options", []) is Array else []
	var n: int = opts.size()
	var th: float = _text_height(sz, n)
	data["text_h"] = th
	var lay: Dictionary = layout_for(sz, n, th)
	_apply_layout(lay)
	var ids: Array = []
	for i in n:
		var o: Dictionary = opts[i] if opts[i] is Dictionary else {}
		var label: String = String(o.get("label", "?"))
		var id: String = String(o.get("id", "row%d" % i))
		ids.append(id)
		var b := Button.new()
		b.text = label
		b.name = "SheetRow%d" % i
		b.clip_text = true
		b.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.16, 0.13, 0.08, 0.98)
		sb.border_color = C_GOLD
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		var sbh := sb.duplicate()
		sbh.bg_color = Color(0.34, 0.26, 0.10, 1.0)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sbh)
		b.add_theme_stylebox_override("pressed", sbh)
		b.add_theme_color_override("font_color", C_TEXT)
		b.add_theme_color_override("font_pressed_color", Color(1.0, 0.95, 0.8))
		b.add_theme_font_size_override("font_size", FONT_ROW)
		# One handler per row, always: a row without a callback still logs the press
		# instead of silently doing nothing.
		b.pressed.connect(_on_row_pressed.bind(i, id, o.get("cb", Callable())))
		add_child(b)
		row_buttons.append(b)
		rows.append({"id": id, "label": label, "rect": (lay["rows"][i] as Rect2)})
	# The close button is added after the rows on purpose: last child = top-most control.
	close_btn = Button.new()
	close_btn.text = "X"
	close_btn.name = "SheetClose"
	close_btn.focus_mode = Control.FOCUS_NONE
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.16, 0.13, 0.08, 0.98)
	csb.border_color = C_GOLD
	csb.set_border_width_all(1)
	csb.set_corner_radius_all(8)
	close_btn.add_theme_stylebox_override("normal", csb)
	close_btn.add_theme_stylebox_override("hover", csb)
	close_btn.add_theme_stylebox_override("pressed", csb)
	close_btn.add_theme_color_override("font_color", C_TEXT)
	close_btn.add_theme_font_size_override("font_size", FONT_CLOSE)
	close_btn.pressed.connect(close)
	add_child(close_btn)
	# place the rows and the close button now that they exist
	_apply_layout(lay)
	if root != null:
		root.queue_redraw()

func _apply_layout(lay: Dictionary) -> void:
	plate = lay["plate"]
	close_rect = lay["close"]
	for i in row_buttons.size():
		if i >= (lay["rows"] as Array).size():
			break
		var b: Button = row_buttons[i]
		if b == null or not is_instance_valid(b):
			continue
		var r: Rect2 = lay["rows"][i]
		b.position = r.position
		b.size = r.size
		if i < rows.size():
			(rows[i] as Dictionary)["rect"] = r
	if close_btn != null and is_instance_valid(close_btn):
		close_btn.position = close_rect.position
		close_btn.size = close_rect.size

func _on_row_pressed(index: int, id: String, cb: Variant) -> void:
	row_pressed.emit(index, id)
	if cb is Callable and (cb as Callable).is_valid():
		(cb as Callable).call()

# ------------------------------------------------------------------ drawing

func _draw_sheet() -> void:
	if root == null:
		return
	var sz: Vector2 = root.size
	root.draw_rect(Rect2(Vector2.ZERO, sz), C_BACKDROP)
	if plate.size.x < 8.0:
		return
	root.draw_rect(Rect2(plate.position + Vector2(8, 8), plate.size), Color(0, 0, 0, 0.5))
	root.draw_rect(plate, C_PLATE)
	root.draw_rect(plate, C_GOLD, false, 2.0)
	root.draw_rect(Rect2(plate.position + Vector2(8, 8), Vector2(plate.size.x - 16, 2)),
		Color(0.85, 0.69, 0.29, 0.45))
	var title: String = String(data.get("title", ""))
	root.draw_string(_font_bold, plate.position + Vector2(PAD, 42), title.to_upper(),
		HORIZONTAL_ALIGNMENT_LEFT, plate.size.x - PAD * 2.0 - CLOSE_PX - CLOSE_INSET, FONT_TITLE, C_GOLD)
	var body: String = _body_text()
	if body != "":
		root.draw_multiline_string(_font, plate.position + Vector2(PAD, 74), body,
			HORIZONTAL_ALIGNMENT_LEFT, plate.size.x - 2.0 * PAD, FONT_BODY, 3, Color(0.89, 0.87, 0.79))
	# a hairline above the rows so the body and the choices never read as one block
	if not rows.is_empty():
		var r0: Rect2 = rows[0]["rect"]
		root.draw_rect(Rect2(plate.position.x + PAD, r0.position.y - 10.0, plate.size.x - 2.0 * PAD, 1.0),
			Color(0.85, 0.69, 0.29, 0.22))
