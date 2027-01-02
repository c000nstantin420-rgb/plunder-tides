extends CanvasLayer
## Settings panel (wave 12 §2): volume, graphics quality, default camera zoom, screen
## shake, tutorial replay and a two-step RESET GAME that wipes the save.
##
## House style: one full-screen Control draws everything with canvas primitives, every
## interactive thing is a real Button (or a full-height row Control for the sliders), and
## `state()` publishes every row rect so the web test bridge can hit-test it. There are no
## autoloads here: `main` is optional and is only ever called through `has_method()`.
##
## API
##   open(settings = {})   show the panel (reads user://plunder_settings.json when empty)
##   close()               hide it (persists the settings)
##   is_open() -> bool
##   state() -> Dictionary {"open", "rows", "reset_phase", "reset_label", "settings", ...}
##   layout_for(sz)        static, pure: every row rect for a viewport, no autoloads
##   set_value(id, v)      set one setting, clamped, commit flag decides the disk write
##   set_frac(id, frac)    slider input by track fraction (drag and tests share it)
##   press(id)             one row press - the same path the Buttons call
##
## `main` hooks, all optional:
##   main.reset_game()      full reset: wipe the save and restart the game
##   main.apply_settings(d) live apply (shake gate, camera zoom, ...)
##   main.clear_onboarded() re-arm the tutorial
##   main.player            Dictionary fallback used when clear_onboarded() is missing
## Without a `main` the panel wipes `save_path` itself and reports it in state()["resets"].

const SaveLib = preload("res://scripts/save_lib.gd")

## Every value the panel stores. No audio engine yet: the three volumes are numbers only.
const DEFAULTS := {
	"master": 0.8,
	"music": 0.6,
	"sfx": 0.9,
	"quality": "high",
	"zoom": 1.0,
	"shake": true,
}
const SETTINGS_PATH := "user://plunder_settings.json"
const SAVE_PATH := "user://plunder_save.json"

const MIN_ROW := 56.0        # a fingertip target, and the contract for every row
const CLOSE_PX := 64.0       # the panel's own X
const ROW_H := 56.0
const QUALITY_H := 96.0      # label line + a row of three 56 px buttons
const GAP := 8.0
const PAD := 16.0
const HEADER_H := 100.0
const MAX_COL_W := 760.0
const MIN_COL_W := 204.0     # below this three quality buttons cannot stay 56 px wide
const BTN_GAP := 6.0
const VOL_STEP := 0.05
const ZOOM_MIN := 0.6
const ZOOM_MAX := 1.6
const ZOOM_STEP := 0.1
const QUALITIES := ["low", "med", "high"]

## Row order is the reading order of the panel. `h` is the touch height, never below 56.
const ROW_DEFS := [
	{"id": "master", "kind": "slider", "label": "MASTER VOLUME", "h": ROW_H},
	{"id": "music", "kind": "slider", "label": "MUSIC VOLUME", "h": ROW_H},
	{"id": "sfx", "kind": "slider", "label": "EFFECTS VOLUME", "h": ROW_H},
	{"id": "quality", "kind": "quality", "label": "GRAPHICS QUALITY", "h": QUALITY_H},
	{"id": "zoom", "kind": "zoom", "label": "DEFAULT CAMERA ZOOM", "h": ROW_H},
	{"id": "shake", "kind": "shake", "label": "SCREEN SHAKE", "h": ROW_H},
	{"id": "replay", "kind": "action", "label": "REPLAY TUTORIAL", "h": ROW_H},
	{"id": "reset", "kind": "reset", "label": "RESET GAME", "h": ROW_H},
]

const C_BG := Color(0.03, 0.07, 0.10, 0.95)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_GOLD_DIM := Color(0.85, 0.69, 0.29, 0.35)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_DIM := Color(0.42, 0.47, 0.47)
const C_BLUE := Color(0.27, 0.55, 0.72)
const C_DANGER := Color(0.85, 0.35, 0.25)
const C_PLATE := Color(0.02, 0.05, 0.07, 0.98)

## The reset warning sits in its own band INSIDE the panel plate, at a readable size.
## Playtest 2 (U18): it used to be drawn 28 px under the last row at 11 px, which put it
## over the game HUD on a short window and made it a 11 px footnote. It is now a plate
## band from the last row to the 16 px inset, 14 px, and state() publishes its rect and
## font size so the layout suite can assert both.
const FOOTER_FONT := 14
const FOOTER_MIN_H := 36.0
const FOOTER_PAD := 10.0
const WARNING_TEXT := "RESET GAME erases the save and starts a new captain. Sliders are stored on this device."

signal settings_changed(settings: Dictionary)
signal tutorial_replay
signal reset_done
signal closed

var main = null
var settings_path: String = SETTINGS_PATH
var save_path: String = SAVE_PATH

var settings: Dictionary = {}
var _open: bool = false
var _reset_phase: int = 0          # 0 idle · 1 "RESET?" · 2 "SURE?" · 3 wipes
var _resets: int = 0
var _replayed: int = 0
var _onboarded_cleared: bool = false
var _drag: String = ""
var _layout_sz := Vector2.ZERO

var _root: Control
var _block: Control
var _font: Font
var _font_bold: Font
var _lay: Dictionary = {}
var _widgets: Array = []
var _btns: Dictionary = {}         # id -> Button | Array[Button]
var _row_ctls: Dictionary = {}     # slider id -> Control (the touch target)

# ---------------------------------------------------------------------------
# lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	layer = 22  # above the chart (20), the crew screen (21) and the HUD (10)
	visible = _open
	_font = load("res://assets/fonts/DejaVuSans.ttf")
	_font_bold = load("res://assets/fonts/DejaVuSerif-Bold.ttf")
	if _font == null:
		_font = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = _font
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_root.draw.connect(_draw_panel)
	_root.resized.connect(_on_resized)
	# the panel covers the sea: an invisible full-screen stop keeps the HUD buttons behind
	# it from being pressed while it is open
	_block = Control.new()
	_block.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_block.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_block)
	settings = load_settings(settings_path)
	layout(_canvas_size())

func _on_resized() -> void:
	if _root == null:
		return
	var sz: Vector2 = _root.size
	if absf(sz.x - _layout_sz.x) < 0.5 and absf(sz.y - _layout_sz.y) < 0.5:
		return
	layout(sz)

func _canvas_size() -> Vector2:
	if _root != null and _root.size.x >= 200.0 and _root.size.y >= 200.0:
		return _root.size
	return Vector2(1280.0, 800.0)

# ---------------------------------------------------------------------------
# API
# ---------------------------------------------------------------------------

func open(p_settings: Dictionary = {}) -> void:
	if p_settings != null and not p_settings.is_empty():
		settings = normalize(p_settings)
	else:
		settings = load_settings(settings_path)
	_open = true
	visible = true
	_reset_phase = 0
	_drag = ""
	layout(_canvas_size())

func close() -> void:
	_open = false
	visible = false
	_reset_phase = 0
	_drag = ""
	_persist()

func is_open() -> bool:
	return _open

## Row rects, the confirm phase and the stored values. `rows` carries one entry per row
## (plus "close") as {"id", "kind", "label", "value", "rect": [x, y, w, h], "w", "h"}.
func state() -> Dictionary:
	var out: Array = []
	var rows: Array = _lay.get("rows", [])
	for r in rows:
		var row: Dictionary = r
		var rect: Rect2 = row["rect"]
		out.append({
			"id": String(row["id"]),
			"kind": String(row["kind"]),
			"label": String(row["label"]),
			"value": _value_text(String(row["id"])),
			"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
			"w": rect.size.x,
			"h": rect.size.y,
		})
	var close_rect: Rect2 = _lay.get("close", Rect2())
	out.append({
		"id": "close",
		"kind": "close",
		"label": "CLOSE",
		"value": "X",
		"rect": [close_rect.position.x, close_rect.position.y, close_rect.size.x, close_rect.size.y],
		"w": close_rect.size.x,
		"h": close_rect.size.y,
	})
	return {
		"open": _open,
		"rows": out,
		"row_count": out.size(),
		"panel": _rect4(_lay.get("panel", Rect2())),
		"close": _rect4(close_rect),
		"columns": int(_lay.get("columns", 0)),
		"size": _rect4(_lay.get("size", Vector2.ZERO)),
		"settings": settings.duplicate(true),
		"reset_phase": _reset_phase,
		"reset_label": reset_label(),
		"resets": _resets,
		"replays": _replayed,
		"onboarded_cleared": _onboarded_cleared,
		"min_row": MIN_ROW,
		"warning": warning_state(),
	}

## The reset warning's own rect (inside the panel plate) and its font size, so the suite
## and the web bridge can check the band the panel draws. `rect` is [] when the panel is
## too short for the band at all (the panel then draws no warning rather than one outside
## the plate).
func warning_state() -> Dictionary:
	var sz: Vector2 = _lay.get("size", Vector2.ZERO)
	if sz.x < 100.0:
		sz = _canvas_size()
	var r: Rect2 = footer_rect(sz, _lay.get("rows", []))
	var panel: Rect2 = Rect2(Vector2.ZERO, sz)
	return {
		"rect": [r.position.x, r.position.y, r.size.x, r.size.y] if r.size.x > 0.0 else [],
		"font": FOOTER_FONT,
		"text": WARNING_TEXT,
		"inside_panel": r.size.x > 0.0 and panel.encloses(r),
		"min_font": FOOTER_FONT,
	}

func reset_label() -> String:
	match _reset_phase:
		1:
			return "RESET?"
		2:
			return "SURE?"
	return "RESET GAME"

func reset_phase() -> int:
	return _reset_phase

## One press on a row, exactly what the buttons do. Returns the resulting label for the
## reset row ("RESET?", "SURE?", "wiped") and a short tag for the other rows.
func press(id: String) -> String:
	match id:
		"shake":
			set_value("shake", not bool(settings.get("shake", true)))
			return "shake"
		"quality":
			var i: int = QUALITIES.find(String(settings.get("quality", "high")))
			i = (maxi(i, 0) + 1) % QUALITIES.size()
			set_value("quality", QUALITIES[i])
			return String(QUALITIES[i])
		"replay":
			replay_tutorial()
			return "replay"
		"reset":
			return _press_reset()
		"close":
			close()
			return "close"
		"master", "music", "sfx", "zoom":
			return "slider"
	return ""

func set_value(id: String, v: Variant, commit: bool = true) -> bool:
	match id:
		"master", "music", "sfx":
			settings[id] = clampf(float(v), 0.0, 1.0)
		"zoom":
			settings["zoom"] = clampf(snappedf(float(v), ZOOM_STEP), ZOOM_MIN, ZOOM_MAX)
		"quality":
			var q: String = String(v).to_lower()
			if not QUALITIES.has(q):
				return false
			settings["quality"] = q
		"shake":
			settings["shake"] = bool(v)
		_:
			return false
	# touching any other control throws the reset gate away: an armed reset must not
	# survive an unrelated tap
	_disarm()
	# only a discrete control changes a painted label; a slider drag would otherwise
	# rebuild six style boxes per mouse motion
	if not (id == "master" or id == "music" or id == "sfx" or id == "zoom"):
		_update_button_labels()
	if _root != null:
		_root.queue_redraw()
	if commit:
		_persist()
		settings_changed.emit(settings.duplicate(true))
		_apply_to_main()
	return true

## Slider entry point: `frac` is 0..1 across the track. Drag and tests share this path.
func set_frac(id: String, frac: float, commit: bool = true) -> bool:
	var f: float = clampf(frac, 0.0, 1.0)
	return set_value(id, _frac_to_value(id, f), commit)

func replay_tutorial() -> void:
	_replayed += 1
	_disarm()
	_onboarded_cleared = false
	if main != null and main.has_method("clear_onboarded"):
		main.call("clear_onboarded")
		_onboarded_cleared = true
	else:
		var p: Variant = _main_player()
		if p is Dictionary:
			_onboarded_cleared = clear_onboarded(p)
	_update_button_labels()
	if _root != null:
		_root.queue_redraw()
	tutorial_replay.emit()

## The wipe itself. With a `main` the orchestrator owns it (it has to rebuild the world);
## without one the save file is removed here and now.
func reset_game() -> void:
	_resets += 1
	_reset_phase = 0
	var handled: bool = false
	if main != null:
		if main.has_method("reset_game"):
			main.call("reset_game")
			handled = true
		elif main.has_method("new_game"):
			main.call("new_game")
			handled = true
	if not handled:
		wipe_save(save_path)
	if _root != null:
		_root.queue_redraw()
	reset_done.emit()

# ---------------------------------------------------------------------------
# layout (pure: callable without an instance, no autoloads)
# ---------------------------------------------------------------------------

## Every row rect for a viewport. One column while nine rows fit the height, two columns
## on a short window (a phone held sideways is 500 px tall), and never a column so narrow
## that three quality buttons would drop below 56 px.
## The warning band: directly under the last row, panel width minus the pad, and only as
## tall as the warning needs (one or two 14 px lines) — never a stretched void and never
## outside the panel. Pure: no nodes.
static func footer_rect(sz: Vector2, rows: Array) -> Rect2:
	if sz.x < 100.0 or sz.y < 100.0:
		return Rect2()
	var bottom: float = HEADER_H
	for r in rows:
		if r is Dictionary and (r as Dictionary).get("rect", null) is Rect2:
			bottom = maxf(bottom, (r as Dictionary)["rect"].end.y)
	var top: float = bottom + 8.0
	var w: float = sz.x - PAD * 2.0
	if w < 120.0:
		return Rect2()
	var inner: float = w - 2.0 * FOOTER_PAD
	var chars: int = int(inner / 7.0)
	var lines: int = 1
	if chars > 0 and WARNING_TEXT.length() > chars:
		lines = 2
	var h: float = maxf(FOOTER_PAD * 2.0 + float(FOOTER_FONT) * 1.35 * float(lines), FOOTER_MIN_H)
	if (sz.y - PAD) - top < h:
		# a short window: one line is still better than a warning outside the plate
		h = maxf(FOOTER_PAD * 2.0 + float(FOOTER_FONT) * 1.35, FOOTER_MIN_H)
		if (sz.y - PAD) - top < h:
			return Rect2()
	return Rect2(PAD, top, w, h)

static func layout_for(sz: Vector2) -> Dictionary:
	var n: int = ROW_DEFS.size()
	var bottom: float = sz.y - PAD
	var avail: float = maxf(bottom - HEADER_H, MIN_ROW)
	var single_w: float = minf(MAX_COL_W, sz.x - PAD * 2.0)
	var total1: float = float(n - 1) * GAP
	for d in ROW_DEFS:
		total1 += float((d as Dictionary)["h"])
	var cols: int = 1
	var col_w: float = single_w
	if total1 > avail:
		var two: float = (sz.x - PAD * 2.0 - GAP) * 0.5
		if two >= MIN_COL_W:
			cols = 2
			col_w = two
	var split: int = int(ceil(float(n) / float(cols)))
	var out: Array = []
	for i in n:
		var d: Dictionary = ROW_DEFS[i]
		var ci: int = 0
		var ri: int = i
		if cols > 1:
			ci = int(floor(float(i) / float(split)))
			ri = i - ci * split
		var y: float = HEADER_H
		for k in ri:
			var prev_i: int = ci * split + k
			if prev_i >= 0 and prev_i < n:
				y += float((ROW_DEFS[prev_i] as Dictionary)["h"]) + GAP
		var x: float = PAD + float(ci) * (col_w + GAP)
		if cols == 1:
			x = (sz.x - col_w) * 0.5
		out.append({
			"id": String(d["id"]),
			"kind": String(d["kind"]),
			"label": String(d["label"]),
			"rect": Rect2(x, y, col_w, float(d["h"])),
		})
	var content_h: float = 0.0
	for i in n:
		var ci2: int = 0
		var ri2: int = i
		if cols > 1:
			ci2 = int(floor(float(i) / float(split)))
			ri2 = i - ci2 * split
		var y2: float = HEADER_H
		for k2 in ri2:
			var prev2: int = ci2 * split + k2
			if prev2 >= 0 and prev2 < n:
				y2 += float((ROW_DEFS[prev2] as Dictionary)["h"]) + GAP
		content_h = maxf(content_h, y2 + float((ROW_DEFS[i] as Dictionary)["h"]))
	return {
		"size": sz,
		"panel": Rect2(Vector2.ZERO, sz),
		"close": Rect2(sz.x - PAD - CLOSE_PX - 8.0, 24.0, CLOSE_PX, CLOSE_PX),
		"rows": out,
		"columns": cols,
		"col_w": col_w,
		"content_h": content_h,
	}

func layout(sz: Vector2) -> void:
	if sz.x < 200.0 or sz.y < 200.0:
		sz = Vector2(1280.0, 800.0)
	_layout_sz = sz
	_lay = layout_for(sz)
	_build_widgets()

## Re-lay out for an arbitrary size - tests and the web bridge use it to check a phone
## window without resizing the real one.
func layout_at(sz: Vector2) -> Dictionary:
	layout(sz)
	return _lay

# ---------------------------------------------------------------------------
# widgets
# ---------------------------------------------------------------------------

func _clear_widgets() -> void:
	for w in _widgets:
		if is_instance_valid(w):
			if w.get_parent() != null:
				w.get_parent().remove_child(w)
			w.free()
	_widgets.clear()
	_btns.clear()
	_row_ctls.clear()

func _build_widgets() -> void:
	_clear_widgets()
	if _lay.is_empty():
		return
	var rows: Array = _lay.get("rows", [])
	for r in rows:
		_build_row(r)
	_build_close()
	_update_button_labels()

func _build_close() -> void:
	var rect: Rect2 = _lay.get("close", Rect2())
	var b := _mk_btn("X", rect, 24)
	b.name = "Close"
	b.pressed.connect(close)
	_btns["close"] = b

func _build_row(r: Dictionary) -> void:
	match String(r["kind"]):
		"slider", "zoom":
			_build_slider(r)
		"quality":
			_build_quality(r)
		"shake":
			_build_shake(r)
		"action":
			_build_action(r)
		"reset":
			_build_reset(r)

func _build_slider(r: Dictionary) -> void:
	var id: String = String(r["id"])
	var rect: Rect2 = r["rect"]
	# the whole row is the touch target: 56 px tall and as wide as the panel column, so
	# the finger does not have to find a 12 px track
	var ctl := Control.new()
	ctl.name = "Row_" + id
	ctl.position = rect.position
	ctl.size = rect.size
	ctl.mouse_filter = Control.MOUSE_FILTER_STOP
	ctl.gui_input.connect(_on_slider_input.bind(id))
	_root.add_child(ctl)
	_widgets.append(ctl)
	_row_ctls[id] = ctl

func _build_quality(r: Dictionary) -> void:
	var rect: Rect2 = r["rect"]
	var n: int = QUALITIES.size()
	var bw: float = (rect.size.x - 24.0 - BTN_GAP * float(n - 1)) / float(n)
	var arr: Array = []
	for i in n:
		var q: String = String(QUALITIES[i])
		var br := Rect2(rect.position + Vector2(12.0 + float(i) * (bw + BTN_GAP), 28.0), Vector2(bw, MIN_ROW))
		var b := _mk_btn(q.to_upper(), br, 13)
		b.name = "Quality_" + q
		b.pressed.connect(_on_quality_pressed.bind(q))
		arr.append(b)
	_btns["quality"] = arr

func _build_shake(r: Dictionary) -> void:
	var rect: Rect2 = r["rect"]
	var br := Rect2(Vector2(rect.end.x - 12.0 - 96.0, rect.position.y + (rect.size.y - MIN_ROW) * 0.5), Vector2(96.0, MIN_ROW))
	var b := _mk_btn("ON", br, 16)
	b.name = "ShakeBtn"
	b.pressed.connect(_on_press.bind("shake"))
	_btns["shake"] = b

func _build_action(r: Dictionary) -> void:
	var b := _mk_btn(String(r["label"]), r["rect"], 15)
	b.name = "ReplayBtn"
	b.pressed.connect(_on_press.bind("replay"))
	_btns["replay"] = b

func _build_reset(r: Dictionary) -> void:
	var b := _mk_btn("RESET GAME", r["rect"], 16)
	b.name = "ResetBtn"
	b.pressed.connect(_on_press.bind("reset"))
	_btns["reset"] = b
	_style_reset_button()

func _on_press(id: String) -> void:
	press(id)

func _on_quality_pressed(q: String) -> void:
	set_value("quality", q)

# ---------------------------------------------------------------------------
# slider input
# ---------------------------------------------------------------------------

func _on_slider_input(ev: InputEvent, id: String) -> void:
	var pos := Vector2.ZERO
	var pressed: bool = false
	var released: bool = false
	var moved: bool = false
	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev
		pos = mb.position
		pressed = mb.pressed
		released = not mb.pressed
	elif ev is InputEventScreenTouch:
		var st: InputEventScreenTouch = ev
		pos = st.position
		pressed = st.pressed
		released = not st.pressed
	elif ev is InputEventMouseMotion and _drag == id:
		# Godot does not capture the mouse: a release outside the row never reaches this
		# control, so a motion without the button held must drop the drag instead of
		# following the pointer.
		var mm: InputEventMouseMotion = ev
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_drag = ""
			return
		pos = mm.position
		moved = true
	elif ev is InputEventScreenDrag and _drag == id:
		pos = (ev as InputEventScreenDrag).position
		moved = true
	if pressed:
		_drag = id
		_set_from_local(id, pos)
	elif moved and _drag == id:
		_set_from_local(id, pos)
	elif released and _drag == id:
		_drag = ""
		_persist()
		_apply_to_main()

func _set_from_local(id: String, local: Vector2) -> void:
	var ctl: Control = _row_ctls.get(id, null)
	if ctl == null:
		return
	var track_w: float = maxf(ctl.size.x - 24.0, 1.0)
	var frac: float = clampf((local.x - 12.0) / track_w, 0.0, 1.0)
	set_frac(id, frac, false)

func _frac_to_value(id: String, frac: float) -> float:
	if id == "zoom":
		return clampf(snappedf(ZOOM_MIN + frac * (ZOOM_MAX - ZOOM_MIN), ZOOM_STEP), ZOOM_MIN, ZOOM_MAX)
	return clampf(snappedf(frac, VOL_STEP), 0.0, 1.0)

func _value_to_frac(id: String) -> float:
	match id:
		"master", "music", "sfx":
			return clampf(float(settings.get(id, 0.0)), 0.0, 1.0)
		"zoom":
			var span: float = maxf(ZOOM_MAX - ZOOM_MIN, 0.001)
			return clampf((float(settings.get("zoom", 1.0)) - ZOOM_MIN) / span, 0.0, 1.0)
	return 0.0

# ---------------------------------------------------------------------------
# persistence + main hooks
# ---------------------------------------------------------------------------

func _persist() -> void:
	if settings_path == "":
		return
	save_settings(settings_path, settings)

func _apply_to_main() -> void:
	if main != null and main.has_method("apply_settings"):
		main.call("apply_settings", settings.duplicate(true))

func _main_player() -> Variant:
	if main == null:
		return null
	var p: Variant = main.get("player")
	if p is Dictionary:
		return p
	if main.has_method("get_player"):
		var q: Variant = main.call("get_player")
		if q is Dictionary:
			return q
	return null

func _disarm() -> void:
	if _reset_phase != 0:
		_reset_phase = 0
		_update_button_labels()
		if _root != null:
			_root.queue_redraw()

func _press_reset() -> String:
	_reset_phase += 1
	if _reset_phase >= 3:
		# two confirmations in, this press is the wipe
		_reset_phase = 0
		reset_game()
		_update_button_labels()
		return "wiped"
	_update_button_labels()
	if _root != null:
		_root.queue_redraw()
	return reset_label()

# ---------------------------------------------------------------------------
# drawing
# ---------------------------------------------------------------------------

func _draw_panel() -> void:
	if _root == null:
		return
	var sz: Vector2 = _lay.get("size", _root.size)
	if sz.x < 100.0:
		return
	_root.draw_rect(Rect2(Vector2.ZERO, sz), C_BG)
	_root.draw_rect(Rect2(0, 0, sz.x, HEADER_H - 10.0), Color(0.03, 0.06, 0.09, 0.98))
	_root.draw_rect(Rect2(0, HEADER_H - 10.0, sz.x, 2.0), C_GOLD_DIM)
	_root.draw_string(_font_bold, Vector2(PAD + 2.0, 58.0), "SETTINGS", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, C_GOLD)
	_root.draw_string(_font, Vector2(PAD + 196.0, 56.0), "audio · graphics · camera · save",
		HORIZONTAL_ALIGNMENT_LEFT, sz.x - PAD - 196.0 - 96.0, 13, C_MUTED)
	var rows: Array = _lay.get("rows", [])
	var idx: int = 0
	for r in rows:
		_draw_row(r, idx)
		idx += 1
	_draw_footer(sz, rows)

func _draw_row(r: Dictionary, idx: int) -> void:
	match String(r["kind"]):
		"slider", "zoom":
			_draw_slider_row(r, idx)
		"quality":
			_draw_quality_row(r, idx)
		"shake":
			_draw_shake_row(r, idx)
		_:
			pass  # "action" and "reset" are painted by their own Button

func _row_bg(rect: Rect2, idx: int) -> void:
	var shade: Color = Color(0.05, 0.09, 0.12, 0.90) if idx % 2 == 0 else Color(0.045, 0.08, 0.11, 0.90)
	_root.draw_rect(rect, shade)
	_root.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 1.0)), Color(0.85, 0.69, 0.29, 0.10))
	_root.draw_rect(Rect2(rect.position + Vector2(0, rect.size.y - 1.0), Vector2(rect.size.x, 1.0)), Color(0.85, 0.69, 0.29, 0.10))
	_root.draw_rect(Rect2(rect.position, Vector2(3.0, rect.size.y)), Color(0.85, 0.69, 0.29, 0.18))

func _draw_slider_row(r: Dictionary, idx: int) -> void:
	var rect: Rect2 = r["rect"]
	var id: String = String(r["id"])
	_row_bg(rect, idx)
	_root.draw_string(_font, rect.position + Vector2(12.0, 18.0), String(r["label"]),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)
	_root.draw_string(_font_bold, Vector2(rect.end.x - 86.0, rect.position.y + 18.0), _value_text(id),
		HORIZONTAL_ALIGNMENT_RIGHT, 74.0, 12, C_TEXT)
	var frac: float = _value_to_frac(id)
	var track := Rect2(rect.position + Vector2(12.0, 32.0), Vector2(rect.size.x - 24.0, 12.0))
	_root.draw_rect(track, Color(0.07, 0.10, 0.13, 0.95))
	var fill_w: float = clampf(frac, 0.0, 1.0) * (track.size.x - 2.0)
	if fill_w > 0.5:
		_root.draw_rect(Rect2(track.position + Vector2(1.0, 1.0), Vector2(fill_w, track.size.y - 2.0)),
			C_BLUE if id != "zoom" else Color(0.62, 0.55, 0.30))
	_root.draw_rect(track, Color(0.45, 0.55, 0.58, 0.45), false, 1.0)
	var kx: float = clampf(track.position.x + clampf(frac, 0.0, 1.0) * track.size.x, track.position.x, track.end.x)
	var cy: float = track.position.y + track.size.y * 0.5
	_root.draw_circle(Vector2(kx, cy), 6.0, C_GOLD)
	_root.draw_circle(Vector2(kx, cy), 3.0, Color(0.15, 0.12, 0.06))

func _draw_quality_row(r: Dictionary, idx: int) -> void:
	var rect: Rect2 = r["rect"]
	_row_bg(rect, idx)
	_root.draw_string(_font, rect.position + Vector2(12.0, 18.0), String(r["label"]),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)

func _draw_shake_row(r: Dictionary, idx: int) -> void:
	var rect: Rect2 = r["rect"]
	_row_bg(rect, idx)
	_root.draw_string(_font_bold, rect.position + Vector2(12.0, 26.0), "SCREEN SHAKE",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_TEXT)
	_root.draw_string(_font, rect.position + Vector2(12.0, 43.0), "camera kick on impact",
		HORIZONTAL_ALIGNMENT_LEFT, maxf(rect.size.x - 140.0, 40.0), 10, C_MUTED)

func _draw_footer(sz: Vector2, rows: Array) -> void:
	var r: Rect2 = footer_rect(sz, rows)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	# the band is painted as a plate of its own INSIDE the panel: never over the game HUD,
	# never outside the panel rect, and at a size that can be read at arm's length
	_root.draw_rect(r, C_PLATE)
	_root.draw_rect(Rect2(r.position, Vector2(r.size.x, 1.0)), C_GOLD_DIM)
	_root.draw_rect(Rect2(r.position + Vector2(0.0, r.size.y - 1.0), Vector2(r.size.x, 1.0)),
		C_GOLD_DIM)
	_root.draw_rect(Rect2(r.position, Vector2(3.0, r.size.y)), Color(0.85, 0.69, 0.29, 0.18))
	_root.draw_multiline_string(_font, r.position + Vector2(FOOTER_PAD, FOOTER_PAD + FOOTER_FONT),
		WARNING_TEXT, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 2.0 * FOOTER_PAD, FOOTER_FONT, 2,
		Color(0.64, 0.68, 0.68))

func _value_text(id: String) -> String:
	match id:
		"master", "music", "sfx":
			return "%d%%" % int(round(float(settings.get(id, 0.0)) * 100.0))
		"zoom":
			return "%.1f×" % float(settings.get("zoom", 1.0))
		"quality":
			return String(settings.get("quality", "high")).to_upper()
		"shake":
			return "ON" if bool(settings.get("shake", true)) else "OFF"
		"reset":
			return reset_label()
		"replay":
			return "TAP"
	return ""

# ---------------------------------------------------------------------------
# button painting
# ---------------------------------------------------------------------------

func _mk_btn(text: String, rect: Rect2, font_px: int) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.focus_mode = Control.FOCUS_NONE
	b.clip_text = true
	b.add_theme_font_size_override("font_size", font_px)
	b.add_theme_color_override("font_color", C_TEXT)
	b.add_theme_color_override("font_pressed_color", Color(1.0, 0.95, 0.8))
	_root.add_child(b)
	_widgets.append(b)
	return b

func _paint_btn(b: Button, accent: bool, danger: bool = false) -> void:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	if danger:
		sb.bg_color = Color(0.42, 0.11, 0.08, 0.96)
		sb.border_color = C_DANGER
	elif accent:
		sb.bg_color = Color(0.30, 0.22, 0.08, 0.94)
		sb.border_color = C_GOLD
	else:
		sb.bg_color = Color(0.10, 0.20, 0.27, 0.90)
		sb.border_color = Color(0.30, 0.52, 0.62, 0.9)
	var sbh: StyleBoxFlat = sb.duplicate()
	sbh.bg_color = sb.bg_color.lightened(0.14)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbh)
	b.add_theme_stylebox_override("focus", sb)

func _update_button_labels() -> void:
	if _btns.is_empty():
		return
	var qbtns: Variant = _btns.get("quality", null)
	if qbtns is Array:
		var arr: Array = qbtns
		for i in arr.size():
			var b: Button = arr[i]
			if b == null or not is_instance_valid(b):
				continue
			var q: String = String(QUALITIES[i])
			b.text = q.to_upper()
			_paint_btn(b, q == String(settings.get("quality", "high")))
	var sb: Variant = _btns.get("shake", null)
	if sb is Button and is_instance_valid(sb):
		var on: bool = bool(settings.get("shake", true))
		(sb as Button).text = "ON" if on else "OFF"
		_paint_btn(sb, on)
	var rb: Variant = _btns.get("replay", null)
	if rb is Button and is_instance_valid(rb):
		_paint_btn(rb, _replayed > 0)
	_style_reset_button()

func _style_reset_button() -> void:
	var rb: Variant = _btns.get("reset", null)
	if not (rb is Button) or not is_instance_valid(rb):
		return
	var b: Button = rb
	b.text = reset_label()
	_paint_btn(b, _reset_phase == 1, _reset_phase >= 2)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _rect4(r: Variant) -> Array:
	if r is Rect2:
		var rr: Rect2 = r
		return [rr.position.x, rr.position.y, rr.size.x, rr.size.y]
	if r is Vector2:
		return [(r as Vector2).x, (r as Vector2).y, 0.0, 0.0]
	return [0.0, 0.0, 0.0, 0.0]

# ---------------------------------------------------------------------------
# static model + save helpers (testable without autoloads)
# ---------------------------------------------------------------------------

## Fill every default in and clamp what is there. Unknown keys are dropped so a corrupt
## file can never push an option the panel does not have.
static func normalize(d: Variant) -> Dictionary:
	var src: Dictionary = d if d is Dictionary else {}
	var out: Dictionary = {}
	for k in DEFAULTS:
		var dv: Variant = DEFAULTS[k]
		var v: Variant = src.get(k, dv)
		match String(k):
			"master", "music", "sfx":
				out[k] = clampf(_num(v, float(dv)), 0.0, 1.0)
			"zoom":
				out[k] = clampf(_num(v, float(dv)), ZOOM_MIN, ZOOM_MAX)
			"quality":
				var q: String = String(v).to_lower()
				out[k] = q if QUALITIES.has(q) else String(dv)
			"shake":
				out[k] = bool(v) if (v is bool) else bool(dv)
	return out

static func defaults() -> Dictionary:
	return normalize({})

static func load_settings(path: String) -> Dictionary:
	if path == "":
		return defaults()
	return normalize(SaveLib.read_json(path))

static func save_settings(path: String, d: Variant) -> bool:
	if path == "":
		return false
	return SaveLib.write_json(path, normalize(d))

## Delete the game save. A missing file is already wiped, so that reads as success.
static func wipe_save(path: String) -> bool:
	if path == "" or not FileAccess.file_exists(path):
		return true
	var abs_path: String = path
	if path.begins_with("res://") or path.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(path)
	return DirAccess.remove_absolute(abs_path) == OK

## Clear the tutorial flag on a player dictionary (player.flags and player itself).
static func clear_onboarded(player: Variant) -> bool:
	if not (player is Dictionary):
		return false
	var p: Dictionary = player
	var cleared: bool = false
	if p.has("onboarded"):
		p.erase("onboarded")
		cleared = true
	var flags_v: Variant = p.get("flags", null)
	if flags_v is Dictionary:
		var flags: Dictionary = flags_v
		if flags.has("onboarded"):
			flags.erase("onboarded")
			cleared = true
	return cleared

static func _num(v: Variant, dflt: float) -> float:
	if v is float:
		return float(v)
	if v is int:
		return float(v)
	return dflt
