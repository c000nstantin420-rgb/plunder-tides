extends Node
## Parchment title menu — the entry point of the game (playtest 2, B1).
##
## The playtest found there was no main menu and no loading at all: the scene tree booted
## straight into a fresh sea and a save on disk was ignored. This node is the menu the
## orchestrator adds to `main.tscn` / `main.gd` before the first frame; it is deliberately
## a Node (not a CanvasLayer) because the contract is `show(on, save_summary)` and a
## CanvasLayer already owns `show()` — overriding a native method does not parse. It owns
## its own CanvasLayer (layer 50, above the HUD 10, chart 20, crew 21, settings 22,
## tutorial 30 and port sheet 40) so it can never be covered by a panel.
##
## API (what the parent must call)
##   show(on: bool, save_summary: Dictionary = {})  — show / hide the title.
##         save_summary = {} (or `"exists": false`) means NO save on disk: the menu then
##         publishes NEW VOYAGE / SETTINGS / QUIT and no CONTINUE row.
##         Otherwise the summary carries {gold, day, port, hull, hull_max} and the rows
##         are CONTINUE / NEW VOYAGE / SETTINGS / QUIT.
##   picked(action: String)                          — signal, one per press/confirm:
##         "continue" · "new" · "settings" · "quit".
##   state() -> Dictionary                           — rows (with rects), the save summary
##         (gold, day, port, hull), the row that was pressed, the selection, the safe rect.
##   TitleMenu.summarize(Game.player, Game.day, port_name) — pure helper the parent can
##         feed straight into show(true, ...).
##   press_row(i) / pick(action) / move_selection(dir) — the same paths touch and keyboard
##         use, for the headless suite and the web bridge.
##
## Rules held by tests/test_title_menu.gd: every row is 56 px tall and lives inside the
## 24 px safe rect at every viewport (1280x800, 1024x768, 700x500, 720x1280, 375x667);
## the panel is CLOSE-FREE (this is the entry point: no X, ESC does not close it); rows are
## real Buttons, keyboard UP/DOWN/W/S + ENTER/SPACE, and the parchment is drawn with the
## game's own palette (paper field, edge vignette, double ink rule, baked grain, serif title).
##
## No autoloads: `main` is optional and only ever called through `has_method()`.

signal picked(action: String)

const SAFE := 24.0                 # the safe rect inset: no row may come closer
const ROW_H := 56.0                # every row is a 56 px finger target
const ROW_GAP := 8.0
const ROW_W_MAX := 520.0
const ROW_FONT := 18
const SUB_FONT := 16
const SAVE_FONT := 14
const HINT_FONT := 13
const TITLE_MIN := 26
const TITLE_MAX := 56
const TITLE_RATIO := 0.07
const LAYER := 50                  # above the port sheet (40): the title owns the screen
const TITLE_TEXT := "PLUNDER TIDES"
const SUBTITLE_TEXT := "A CAPTAIN'S LOG"
const HINT_TEXT := "UP / DOWN choose  ·  ENTER or tap to confirm"

const ACTIONS := ["continue", "new", "settings", "quit"]
const LABELS := {
	"continue": "CONTINUE",
	"new": "NEW VOYAGE",
	"settings": "SETTINGS",
	"quit": "QUIT",
}

const C_PAPER := Color(0.90, 0.83, 0.68)
const C_PAPER_DARK := Color(0.78, 0.69, 0.51)
const C_INK := Color(0.17, 0.12, 0.07)
const C_INK_SOFT := Color(0.34, 0.26, 0.15)
const C_GOLD := Color(0.62, 0.47, 0.18)
const C_GOLD_BRIGHT := Color(0.85, 0.69, 0.29)
const C_ROW := Color(0.95, 0.89, 0.76)
const C_ROW_EDGE := Color(0.24, 0.17, 0.09)
const C_ROW_HOVER := Color(0.26, 0.19, 0.09)
const C_ROW_TEXT := Color(0.17, 0.12, 0.07)
const C_ROW_TEXT_HOVER := Color(0.96, 0.91, 0.80)

## Optional: a main node is not required. It is never called from here — the parent acts
## on `picked(action)` — but keeping the seam mirrors the other panels.
var main = null

var _open: bool = false
var _has_save: bool = false
var _save: Dictionary = {}
var _pressed: String = ""
var _pressed_index: int = -1
var _selected: String = ""
var _layer: CanvasLayer
var _root: Control
var _block: Control
var _btns: Array = []
var _font: Font
var _font_bold: Font
var _grain: Texture2D

# ------------------------------------------------------------------------- lifecycle

func _ready() -> void:
	_ensure_fonts()
	_ensure_nodes()
	set_process_unhandled_input(true)

func _ensure_nodes() -> void:
	if _layer != null and is_instance_valid(_layer):
		return
	_layer = CanvasLayer.new()
	_layer.name = "TitleLayer"
	_layer.layer = LAYER
	_layer.visible = false
	add_child(_layer)
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_root)
	_root.draw.connect(_draw_menu)
	_root.resized.connect(_relayout)
	# An opaque stop under the rows: the HUD, the joystick and the sea behind must not
	# receive the taps meant for the title.
	_block = Control.new()
	_block.name = "Block"
	_block.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_block.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_block)

func _ensure_fonts() -> void:
	if _font != null:
		return
	_font = load("res://assets/fonts/DejaVuSans.ttf")
	_font_bold = load("res://assets/fonts/DejaVuSerif-Bold.ttf")
	if _font == null:
		_font = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = _font
	if _font != null:
		_grain = _make_grain()

## The paper grain, baked ONCE into an image (no per-frame noise): a fixed-seed 96 px
## tile drawn with a low-alpha ink tint over the parchment field.
func _make_grain() -> Texture2D:
	var n: int = 96
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20270102
	for y in n:
		for x in n:
			var v: float = 0.72 + 0.28 * rng.randf()
			img.set_pixel(x, y, Color(v, v, v))
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------------------- API

## Show (`on` true) or hide the title. `save_summary` is the save on disk: empty means
## there is none, so the rows are NEW VOYAGE / SETTINGS / QUIT. Pressing a row emits
## `picked(action)`; the menu stays up until the parent hides it (show(false)).
func show(on: bool, save_summary: Dictionary = {}) -> void:
	_open = bool(on)
	if not _open:
		if _layer != null and is_instance_valid(_layer):
			_layer.visible = false
		return
	_has_save = not save_summary.is_empty() and bool(save_summary.get("exists", true))
	_save = normalize_summary(save_summary) if _has_save else {}
	_pressed = ""
	_pressed_index = -1
	_selected = "continue" if _has_save else "new"
	_ensure_fonts()
	_ensure_nodes()
	_layer.visible = true
	_relayout()
	if _root != null and is_instance_valid(_root):
		_root.queue_redraw()

## Alias the parent may prefer: open with a summary.
func open(save_summary: Dictionary = {}) -> void:
	show(true, save_summary)

func close() -> void:
	show(false)

func is_open() -> bool:
	return _open

func row_ids() -> Array:
	var out: Array = []
	for a in ACTIONS:
		if a == "continue" and not _has_save:
			continue
		out.append(a)
	return out

## One row press, exactly what a row Button does. Returns false when the action is not a
## live row right now (e.g. "continue" with no save on disk).
func pick(action: String) -> bool:
	if not _open:
		return false
	var ids: Array = row_ids()
	if not ids.has(action):
		return false
	_pressed = action
	_pressed_index = ids.find(action)
	_selected = action
	_update_button_styles()
	picked.emit(action)
	return true

func press_row(index: int) -> bool:
	var ids: Array = row_ids()
	if index < 0 or index >= ids.size():
		return false
	return pick(String(ids[index]))

func move_selection(dir: int) -> void:
	var ids: Array = row_ids()
	if ids.is_empty():
		return
	var i: int = ids.find(_selected)
	i = 0 if i < 0 else posmod(i + dir, ids.size())
	_selected = String(ids[i])
	_update_button_styles()

## The row Button for an action, or null. Touch input lands on these.
func row_button(action: String) -> Button:
	for b in _btns:
		var btn: Button = b
		if is_instance_valid(btn) and String(btn.get_meta("id", "")) == action:
			return btn
	return null

# ------------------------------------------------------------------------- geometry

func view_size() -> Vector2:
	if _root != null and is_instance_valid(_root) and _root.size.x > 10.0 and _root.size.y > 10.0:
		return _root.size
	return Vector2(1280.0, 800.0)

static func title_font(sz: Vector2) -> int:
	return int(clampf(roundf(sz.y * TITLE_RATIO), float(TITLE_MIN), float(TITLE_MAX)))

## Every rect the title draws or hits, for a viewport. Pure: no nodes, no autoloads.
## The row block is vertically centred (nudged down a little for the title), clamped so
## the whole block stays inside the 24 px safe rect; every row is 56 px tall.
static func layout_for(sz: Vector2, has_save: bool) -> Dictionary:
	var w: float = maxf(sz.x, 320.0)
	var h: float = maxf(sz.y, 240.0)
	var safe := Rect2(SAFE, SAFE, w - 2.0 * SAFE, h - 2.0 * SAFE)
	var ids: Array = []
	for a in ACTIONS:
		if a == "continue" and not has_save:
			continue
		ids.append(a)
	var n: int = ids.size()
	var block_h: float = float(n) * ROW_H + float(maxi(n - 1, 0)) * ROW_GAP
	var row_w: float = minf(ROW_W_MAX, safe.size.x)
	var x: float = safe.position.x + (safe.size.x - row_w) * 0.5
	var tpx: int = title_font(sz)
	var title_rect := Rect2(safe.position.x, safe.position.y + 6.0, safe.size.x, float(tpx) * 1.15)
	var sub_rect := Rect2(safe.position.x, title_rect.end.y + 4.0, safe.size.x, float(SUB_FONT) * 1.4)
	var save_rect := Rect2(safe.position.x, sub_rect.end.y + 6.0, safe.size.x, float(SAVE_FONT) * 1.5)
	var top_floor: float = save_rect.end.y + 24.0
	var y0: float = h * 0.5 - block_h * 0.5 + 30.0
	y0 = clampf(y0, maxf(top_floor, safe.position.y), safe.end.y - block_h)
	if y0 < safe.position.y:
		y0 = safe.position.y
	var rows: Array = []
	for i in n:
		var r := Rect2(x, y0 + float(i) * (ROW_H + ROW_GAP), row_w, ROW_H)
		rows.append({
			"id": String(ids[i]),
			"label": String(LABELS[ids[i]]),
			"rect": r,
			"w": row_w,
			"h": ROW_H,
			"font": ROW_FONT,
		})
	return {
		"size": Vector2(w, h),
		"safe": safe,
		"panel": Rect2(0.0, 0.0, w, h),
		"rows": rows,
		"row_count": n,
		"ids": ids,
		"has_save": has_save,
		"title": TITLE_TEXT,
		"subtitle": SUBTITLE_TEXT,
		"hint": HINT_TEXT,
		"title_rect": title_rect,
		"subtitle_rect": sub_rect,
		"save_rect": save_rect,
		"title_font": tpx,
		"row_h": ROW_H,
		"row_gap": ROW_GAP,
		"row_font": ROW_FONT,
		"safe_inset": SAFE,
		"close_free": true,
	}

# ------------------------------------------------------------------------- save summary

## The save summary the menu displays and publishes. `exists` false (or an empty dict)
## means no save on disk and hides CONTINUE.
static func normalize_summary(d: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"exists": bool(d.get("exists", true)),
		"gold": float(d.get("gold", 0.0)),
		"day": float(d.get("day", 1.0)),
		"port": String(d.get("port", "")),
		"hull": float(d.get("hull", 0.0)),
		"hull_max": float(d.get("hull_max", 0.0)),
	}
	out["line"] = String(d.get("line", save_line(out)))
	return out

## Pure helper for the parent: pull gold / day / port / hull out of Game.player and
## Game.day. `port` is the port the captain is in (or "" at sea); hull comes from
## player["ship"] (the live ShipSim dict) and falls back to player["hull"].
static func summarize(player: Dictionary, day: float, port: String = "") -> Dictionary:
	var p: Dictionary = player
	var ship: Variant = p.get("ship", null)
	var sd: Dictionary = {}
	if ship is Dictionary:
		sd = ship
	var hull: float = float(sd.get("hull", p.get("hull", 0.0)))
	var hull_max: float = float(sd.get("hull_max", p.get("hull_max", 0.0)))
	var d: float = float(p.get("day", day))
	if d <= 0.0:
		d = day
	return {
		"exists": true,
		"gold": float(p.get("gold", 0.0)),
		"day": d,
		"port": port,
		"hull": hull,
		"hull_max": hull_max,
	}

## The one-line save summary: DAY 12 · 999 g · RAVENMOUTH · HULL 48/60.
static func save_line(s: Dictionary) -> String:
	if s.is_empty():
		return ""
	var parts: Array = []
	parts.append("DAY %d" % int(round(float(s.get("day", 1.0)))))
	parts.append("%d g" % int(round(float(s.get("gold", 0.0)))))
	var port: String = String(s.get("port", ""))
	if port != "":
		parts.append(port.to_upper())
	var hull: float = float(s.get("hull", 0.0))
	var hmax: float = float(s.get("hull_max", 0.0))
	if hmax > 0.0:
		parts.append("HULL %d/%d" % [int(round(hull)), int(round(hmax))])
	else:
		parts.append("HULL %d" % int(round(hull)))
	return "  ·  ".join(PackedStringArray(parts))

# ------------------------------------------------------------------------- state

## Rows (with rects, label, font, selection/pressed flags), the save summary
## (gold/day/port/hull + its display line), the row that was pressed, the safe rect and
## the row height — everything the suite and the web bridge need without a renderer.
func state() -> Dictionary:
	var sz: Vector2 = view_size()
	var lay: Dictionary = layout_for(sz, _has_save)
	var rows_out: Array = []
	for r in (lay["rows"] as Array):
		var row: Dictionary = r
		var rr: Rect2 = row["rect"]
		var id: String = String(row["id"])
		rows_out.append({
			"id": id,
			"label": String(row["label"]),
			"rect": [rr.position.x, rr.position.y, rr.size.x, rr.size.y],
			"w": rr.size.x,
			"h": rr.size.y,
			"font": int(row["font"]),
			"enabled": true,
			"selected": id == _selected,
			"pressed": id == _pressed,
		})
	var safe: Rect2 = lay["safe"]
	var tr: Rect2 = lay["title_rect"]
	var sub: Rect2 = lay["subtitle_rect"]
	var sr: Rect2 = lay["save_rect"]
	return {
		"open": _open,
		"visible": _open,
		"title": String(lay["title"]),
		"subtitle": String(lay["subtitle"]),
		"hint": String(lay["hint"]),
		"rows": rows_out,
		"row_count": rows_out.size(),
		"ids": lay["ids"],
		"actions": ACTIONS.duplicate(),
		"panel": [0.0, 0.0, sz.x, sz.y],
		"safe": [safe.position.x, safe.position.y, safe.size.x, safe.size.y],
		"safe_inset": SAFE,
		"row_h": ROW_H,
		"row_gap": ROW_GAP,
		"row_font": ROW_FONT,
		"min_touch": ROW_H,
		"title_font": int(lay["title_font"]),
		"title_rect": [tr.position.x, tr.position.y, tr.size.x, tr.size.y],
		"subtitle_rect": [sub.position.x, sub.position.y, sub.size.x, sub.size.y],
		"save_rect": [sr.position.x, sr.position.y, sr.size.x, sr.size.y],
		"has_save": _has_save,
		"save": _save.duplicate(true),
		"pressed": _pressed,
		"pressed_index": _pressed_index,
		"selected": _selected,
		"close_free": true,
		"size": [sz.x, sz.y],
	}

# ------------------------------------------------------------------------- buttons

func _relayout() -> void:
	if _root == null or not is_instance_valid(_root):
		return
	var lay: Dictionary = layout_for(view_size(), _has_save)
	var rows: Array = lay["rows"]
	if _btns.size() != rows.size():
		_build_buttons(rows)
	else:
		for i in rows.size():
			var b: Button = _btns[i]
			var r: Rect2 = (rows[i] as Dictionary)["rect"]
			b.position = r.position
			b.size = r.size
	_update_button_styles()
	_root.queue_redraw()

func _build_buttons(rows: Array) -> void:
	for b in _btns:
		if is_instance_valid(b):
			if b.get_parent() != null:
				b.get_parent().remove_child(b)
			b.free()
	_btns.clear()
	for r in rows:
		var row: Dictionary = r
		var rect: Rect2 = row["rect"]
		var id: String = String(row["id"])
		var b := Button.new()
		b.name = "Row_" + id
		b.text = String(row["label"])
		b.position = rect.position
		b.size = rect.size
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		b.add_theme_font_size_override("font_size", ROW_FONT)
		b.set_meta("id", id)
		b.pressed.connect(pick.bind(id))
		_root.add_child(b)
		_btns.append(b)

func _paint_btn(b: Button, selected: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(8)
	sb.set_border_width_all(2)
	sb.bg_color = C_ROW_HOVER if selected else C_ROW
	sb.border_color = C_GOLD_BRIGHT if selected else C_ROW_EDGE
	var sbh: StyleBoxFlat = sb.duplicate()
	sbh.bg_color = C_ROW_HOVER
	sbh.border_color = C_GOLD_BRIGHT
	var text_col: Color = C_ROW_TEXT_HOVER if selected else C_ROW_TEXT
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbh)
	b.add_theme_stylebox_override("focus", sb)
	b.add_theme_color_override("font_color", text_col)
	b.add_theme_color_override("font_hover_color", C_ROW_TEXT_HOVER)
	b.add_theme_color_override("font_pressed_color", C_ROW_TEXT_HOVER)
	b.add_theme_color_override("font_focus_color", text_col)

func _update_button_styles() -> void:
	for b in _btns:
		if not is_instance_valid(b):
			continue
		var btn: Button = b
		_paint_btn(btn, String(btn.get_meta("id", "")) == _selected)

# ------------------------------------------------------------------------- input

## Keyboard: UP/DOWN (or W/S, TAB) moves the selection, ENTER/SPACE confirms it. ESC is
## deliberately not handled — this is the entry point, it never closes on a stray key.
func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if not (event is InputEventKey):
		return
	var k: InputEventKey = event
	if not k.pressed or k.echo:
		return
	var vp: Viewport = get_viewport()
	match k.keycode:
		KEY_DOWN, KEY_S, KEY_TAB:
			move_selection(1)
			if vp != null:
				vp.set_input_as_handled()
		KEY_UP, KEY_W:
			move_selection(-1)
			if vp != null:
				vp.set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			pick(_selected)
			if vp != null:
				vp.set_input_as_handled()

# ------------------------------------------------------------------------- drawing

func _draw_menu() -> void:
	if _root == null or not is_instance_valid(_root):
		return
	var sz: Vector2 = _root.size
	if sz.x < 10.0 or sz.y < 10.0:
		sz = Vector2(1280.0, 800.0)
	var lay: Dictionary = layout_for(sz, _has_save)
	# parchment field + edge vignette
	_root.draw_rect(Rect2(Vector2.ZERO, sz), C_PAPER)
	for i in 4:
		var t: float = float(i + 1) * 14.0
		var a: float = 0.07 - float(i) * 0.015
		_root.draw_rect(Rect2(0.0, 0.0, sz.x, t), Color(C_INK, a))
		_root.draw_rect(Rect2(0.0, sz.y - t, sz.x, t), Color(C_INK, a))
		_root.draw_rect(Rect2(0.0, 0.0, t, sz.y), Color(C_INK, a))
		_root.draw_rect(Rect2(sz.x - t, 0.0, t, sz.y), Color(C_INK, a))
	# double ink rule just inside the safe rect
	var outer := Rect2(SAFE - 10.0, SAFE - 10.0, sz.x - 2.0 * (SAFE - 10.0), sz.y - 2.0 * (SAFE - 10.0))
	_root.draw_rect(outer, Color(C_INK, 0.55), false, 2.0)
	_root.draw_rect(outer.grow(-5.0), Color(C_INK, 0.30), false, 1.0)
	if _grain != null:
		_root.draw_texture_rect(_grain, Rect2(Vector2.ZERO, sz), true, Color(0.28, 0.20, 0.08, 0.10))
	# title
	var tpx: int = int(lay["title_font"])
	var tr: Rect2 = lay["title_rect"]
	_root.draw_string(_font_bold, Vector2(tr.position.x, tr.position.y + float(tpx)),
		String(lay["title"]), HORIZONTAL_ALIGNMENT_CENTER, tr.size.x, tpx, C_INK)
	var sub: Rect2 = lay["subtitle_rect"]
	_root.draw_string(_font, Vector2(sub.position.x, sub.position.y + float(SUB_FONT)),
		String(lay["subtitle"]), HORIZONTAL_ALIGNMENT_CENTER, sub.size.x, SUB_FONT, C_INK_SOFT)
	var dy: float = sub.end.y + 3.0
	_root.draw_line(Vector2(sz.x * 0.5 - 140.0, dy), Vector2(sz.x * 0.5 + 140.0, dy),
		Color(C_GOLD, 0.85), 2.0)
	# the save summary (or the honest "no voyage yet")
	var sr: Rect2 = lay["save_rect"]
	var line: String = String(_save.get("line", ""))
	if _has_save and line == "":
		line = save_line(_save)
	if _has_save and line != "":
		_root.draw_string(_font_bold, Vector2(sr.position.x, sr.position.y + float(SAVE_FONT)),
			line, HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, SAVE_FONT, C_INK)
	else:
		_root.draw_string(_font, Vector2(sr.position.x, sr.position.y + float(SAVE_FONT)),
			"No voyage on disk yet — start a new one", HORIZONTAL_ALIGNMENT_CENTER,
			sr.size.x, SAVE_FONT, C_INK_SOFT)
	# compass rose in the bottom-right corner when it fits without touching a row
	var rose_c := Vector2(sz.x - SAFE - 52.0, sz.y - SAFE - 52.0)
	var rose_ok: bool = sz.x >= 640.0 and sz.y >= 460.0
	for r5 in (lay["rows"] as Array):
		if Rect2(rose_c - Vector2(34.0, 34.0), Vector2(68.0, 68.0)).intersects((r5 as Dictionary)["rect"]):
			rose_ok = false
	if rose_ok:
		_root.draw_arc(rose_c, 26.0, 0.0, TAU, 40, Color(C_INK, 0.55), 1.5)
		_root.draw_arc(rose_c, 20.0, 0.0, TAU, 32, Color(C_INK, 0.35), 1.0)
		for i in 8:
			var ang: float = float(i) * TAU / 8.0
			var d: Vector2 = Vector2(sin(ang), -cos(ang))
			_root.draw_line(rose_c + d * 14.0, rose_c + d * (26.0 if i % 2 == 0 else 21.0),
				Color(C_INK, 0.50), 1.5)
		_root.draw_string(_font_bold, rose_c + Vector2(-5.0, -31.0), "N",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_INK)
	# keyboard hint, inside the safe rect along the bottom edge
	_root.draw_string(_font, Vector2(sz.x * 0.5 - 200.0, sz.y - SAFE - 4.0),
		HINT_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 400.0, HINT_FONT, Color(C_INK_SOFT, 0.9))
