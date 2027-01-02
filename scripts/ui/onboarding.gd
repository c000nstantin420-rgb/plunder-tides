extends CanvasLayer
## Six-step onboarding overlay — wave 11 contract §C.2.
##
## It teaches, in order: throttle, helm & course, chart, board/engage, provisions and the
## side-view combat. Each step is one title, one line of text, and a gold arrow from the
## card to the control it explains, with a spotlight: the taught control stays at full
## brightness and everything else is dimmed by a scrim drawn AROUND it (four rects, not
## one overlay), so the joystick is never covered or dimmed while it is being explained.
##
## It shows once per save — `Game.player["onboarded"]` — and can be re-opened from the
## pause/help control: the HUD emits `onboarding_requested`, which the orchestrator (or
## the HUD's own button) routes to open(). state() publishes step/total/target_rect so
## the headless suite can check the geometry without a renderer.
##
## Like chart.gd this file never names Game in code: autoloads are not registered in a
## `--script` SceneTree run and naming one would fail at parse time. The save is reached
## through /root/Game (or `game_override`, which the tests set).

signal completed
signal skipped
signal closed

const TOTAL := 6
const CARD_W := 460.0
const CARD_H := 182.0
const NEXT_W := 132.0
const NEXT_H := 56.0
const SKIP_W := 96.0
const SKIP_H := 48.0
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_PANEL := Color(0.07, 0.06, 0.04, 0.97)
const C_SCRIM := Color(0.01, 0.03, 0.04, 0.58)

## The six steps, in teaching order. `target` names the control the arrow points at.
const STEPS := [
	{
		"id": "throttle",
		"title": "THROTTLE",
		"text": "Stick up makes sail, stick down shortens it.",
		"target": "joystick",
	},
	{
		"id": "helm",
		"title": "HELM & COURSE",
		"text": "The stick steers; the buttons nudge the course.",
		"target": "helm_strip",
	},
	{
		"id": "chart",
		"title": "CHART",
		"text": "M opens the chart: ports, routes, danger.",
		"target": "chart_button",
	},
	{
		"id": "board",
		"title": "BOARD & ENGAGE",
		"text": "Inside 400 m BOARD reads ENGAGE and opens the side fight.",
		"target": "board_button",
	},
	{
		"id": "provisions",
		"title": "PROVISIONS",
		"text": "Food and water burn down in days.",
		"target": "provisions_panel",
	},
	{
		"id": "combat",
		"title": "SIDE-VIEW COMBAT",
		"text": "A duel is broadside: FIRE, CHAIN, GRAPE.",
		"target": "combat_band",
	},
]

var main = null
var game_override = null          # test seam: a node carrying `player`
var root_ctl: Control
var step_index: int = 0
var _open: bool = false
var _font: Font
var _font_bold: Font
var _btn_next: Button
var _btn_skip: Button
var _last_size := Vector2.ZERO
var _events: Array = []

func _ready() -> void:
	layer = 30
	visible = false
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
	root_ctl.draw.connect(_draw_overlay)
	root_ctl.resized.connect(_relayout)
	_btn_skip = _mk_button("SKIP", SKIP_W, SKIP_H, false)
	_btn_skip.pressed.connect(skip)
	_btn_next = _mk_button("NEXT", NEXT_W, NEXT_H, true)
	_btn_next.pressed.connect(next_step)

## ESC dismisses the overlay. It is consumed here so `main`'s own ESC handler does not
## also close a chart or a dialog underneath; dismissing counts as a skip, so the same
## save is not taught twice.
func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		skip()

func _mk_button(text: String, w: float, h: float, accent: bool) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.size = Vector2(w, h)
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_text = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.30, 0.22, 0.08, 0.98) if accent else Color(0.10, 0.13, 0.14, 0.96)
	sb.border_color = C_GOLD if accent else Color(0.45, 0.50, 0.50, 0.9)
	sb.set_border_width_all(2 if accent else 1)
	sb.set_corner_radius_all(10)
	var sbh := sb.duplicate()
	sbh.bg_color = Color(0.52, 0.38, 0.12, 1.0) if accent else Color(0.20, 0.24, 0.25, 1.0)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_stylebox_override("pressed", sbh)
	btn.add_theme_color_override("font_color", C_TEXT)
	btn.add_theme_font_size_override("font_size", 18)
	add_child(btn)
	return btn

# ------------------------------------------------------------------------- geometry

func view_size() -> Vector2:
	if root_ctl != null and root_ctl.size.x > 10.0:
		return root_ctl.size
	return Vector2(1280, 800)

## The joystick exactly as hud.gd places it (offsets 26 / -238 / 230 / -34). Kept here as
## a function so a step can never be laid out over the ship's controls.
func joystick_rect(sz: Vector2) -> Rect2:
	return Rect2(26.0, sz.y - 238.0, 204.0, 204.0)

func helm_rect(sz: Vector2) -> Rect2:
	return Rect2(sz.x - 268.0, sz.y - 599.0, 248.0, 56.0)

func chart_rect(sz: Vector2) -> Rect2:
	return Rect2(sz.x - 146.0, sz.y - 476.0, 98.0, 50.0)

func board_rect(sz: Vector2) -> Rect2:
	return Rect2(sz.x - 258.0, sz.y - 256.0, 98.0, 98.0)

func provisions_rect(sz: Vector2) -> Rect2:
	return Rect2(254.0 + 284.0, sz.y - 250.0 + 58.0, 258.0, 126.0)

## Middle of the duel's action band: the FIRE/CHAIN/GRAPE/BOARD row the combat screen
## lays out at sz.y - 28 - 64 with five 10 px gaps.
func combat_rect(sz: Vector2) -> Rect2:
	var bw: float = clampf((sz.x - 20.0 * 2.0 - 10.0 * 4.0) / 5.0, 88.0, 176.0)
	return Rect2(20.0 + 3.0 * (bw + 10.0), sz.y - 28.0 - 64.0, bw, 64.0)

func target_rect_for(sz: Vector2, id: String) -> Rect2:
	match id:
		"joystick":
			return joystick_rect(sz)
		"helm_strip":
			return helm_rect(sz)
		"chart_button":
			return chart_rect(sz)
		"board_button":
			return board_rect(sz)
		"provisions_panel":
			return provisions_rect(sz)
		"combat_band":
			return combat_rect(sz)
	return Rect2()

## The card sits in the top band, shifted left of the helm panel when that panel would
## clip it. It is never placed near the joystick (bottom-left) at any viewport size.
func card_rect(sz: Vector2) -> Rect2:
	var w: float = minf(CARD_W, sz.x - 32.0)
	var h: float = CARD_H
	var x: float = sz.x * 0.5 - w * 0.5
	x = clampf(x, 16.0, maxf(16.0, sz.x - w - 16.0))
	var r := Rect2(x, 92.0, w, h)
	# the wind + helm panel, exactly as hud.gd draws it
	var helm := Rect2(sz.x - 546.0, sz.y - 604.0, 534.0, 126.0)
	if r.intersects(helm):
		var nx: float = helm.position.x - 12.0 - w
		if nx >= 16.0:
			r.position.x = nx
		else:
			r.position.y = maxf(16.0, helm.position.y - 12.0 - h)
	r.position.x = clampf(r.position.x, 8.0, maxf(8.0, sz.x - r.size.x - 8.0))
	r.position.y = clampf(r.position.y, 56.0, maxf(56.0, sz.y - r.size.y - 8.0))
	return r

## Point on the card's rim nearest the target: the arrow leaves the card on the side it
## is going, never through the card.
func card_edge_point(card: Rect2, point: Vector2) -> Vector2:
	var cc: Vector2 = card.position + card.size * 0.5
	var d: Vector2 = point - cc
	if absf(d.x) * card.size.y >= absf(d.y) * card.size.x:
		var x: float = card.end.x if d.x >= 0.0 else card.position.x
		return Vector2(x, clampf(point.y, card.position.y + 12.0, card.end.y - 12.0))
	var y: float = card.end.y if d.y >= 0.0 else card.position.y
	return Vector2(clampf(point.x, card.position.x + 12.0, card.end.x - 12.0), y)

## Where the segment start→rect first crosses the rect's rim (t in 0..1, -1 = misses).
func segment_rect_entry(start: Vector2, d: Vector2, rect: Rect2) -> float:
	var t0: float = 0.0
	var t1: float = 1.0
	for axis in 2:
		var s: float = start.x if axis == 0 else start.y
		var dd: float = d.x if axis == 0 else d.y
		var lo: float = rect.position.x if axis == 0 else rect.position.y
		var hi: float = rect.end.x if axis == 0 else rect.end.y
		if absf(dd) < 0.00001:
			if s < lo or s > hi:
				return -1.0
			continue
		var ta: float = (lo - s) / dd
		var tb: float = (hi - s) / dd
		if ta > tb:
			var tmp: float = ta
			ta = tb
			tb = tmp
		t0 = maxf(t0, ta)
		t1 = minf(t1, tb)
		if t0 > t1:
			return -1.0
	return t0

func arrow_geometry(card: Rect2, target: Rect2) -> Dictionary:
	var tc: Vector2 = target.position + target.size * 0.5
	var start: Vector2 = card_edge_point(card, tc)
	var d: Vector2 = tc - start
	var end: Vector2 = tc
	if d.length() < 0.5:
		end = tc
	else:
		var t: float = segment_rect_entry(start, d, target)
		if t > 0.0 and t < 1.0:
			var back: float = 6.0 / maxf(d.length(), 0.001)
			end = start + d * maxf(t - back, 0.0)
	var lo := Vector2(minf(start.x, end.x), minf(start.y, end.y))
	var hi := Vector2(maxf(start.x, end.x), maxf(start.y, end.y))
	var box := Rect2(lo, hi - lo)
	if box.size.x < 6.0 or box.size.y < 6.0:
		box = box.grow(6.0)
	return {
		"start": start, "end": end, "target": tc,
		"dir": (end - start).normalized() if end.distance_to(start) > 0.001 else Vector2.DOWN,
		"rect": box.grow(5.0),
	}

## Layout of the current step. Pure: given a viewport it returns every rect the drawing
## and the state dictionary need.
func layout(sz: Vector2 = Vector2.ZERO) -> Dictionary:
	if sz.x < 10.0:
		sz = view_size()
	var step: Dictionary = STEPS[clampi(step_index, 0, TOTAL - 1)]
	var target: Rect2 = target_rect_for(sz, String(step["target"]))
	var card: Rect2 = card_rect(sz)
	var arrow: Dictionary = arrow_geometry(card, target)
	var next_pos := Vector2(card.end.x - 24.0 - NEXT_W, card.end.y - 14.0 - NEXT_H)
	var skip_pos := Vector2(next_pos.x - 12.0 - SKIP_W, card.end.y - 14.0 - SKIP_H)
	return {
		"size": sz, "target": target, "card": card, "arrow": arrow,
		"next": Rect2(next_pos, Vector2(NEXT_W, NEXT_H)),
		"skip": Rect2(skip_pos, Vector2(SKIP_W, SKIP_H)),
		"step": clampi(step_index, 0, TOTAL - 1) + 1, "total": TOTAL,
		"id": String(step["id"]), "title": String(step["title"]), "text": String(step["text"]),
	}

# ------------------------------------------------------------------------- save glue

func _game() -> Node:
	if game_override != null and is_instance_valid(game_override):
		return game_override
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/Game")

func _player_dict() -> Dictionary:
	var g: Node = _game()
	if g == null:
		return {}
	var p: Variant = g.get("player")
	if p is Dictionary:
		return p
	return {}

## True when this save has never been through the tutorial.
func should_show() -> bool:
	var p: Dictionary = _player_dict()
	if p.is_empty():
		return true
	return not bool(p.get("onboarded", false))

func is_onboarded() -> bool:
	return bool(_player_dict().get("onboarded", false))

func _mark_onboarded() -> void:
	var g: Node = _game()
	if g == null:
		return
	var p: Variant = g.get("player")
	if p is Dictionary:
		# dictionaries are shared by reference, so this writes through to the save
		(p as Dictionary)["onboarded"] = true
	else:
		g.set("player", {"onboarded": true})

# ------------------------------------------------------------------------- flow

func open() -> void:
	step_index = 0
	_open = true
	visible = true
	_relayout()
	if root_ctl != null:
		root_ctl.queue_redraw()

## Called once per save. Returns true when it actually opened.
func show_if_needed() -> bool:
	if _open or not should_show():
		return false
	open()
	return true

func close() -> void:
	_open = false
	visible = false
	closed.emit()

func is_open() -> bool:
	return _open

func total_steps() -> int:
	return TOTAL

func next_step() -> void:
	if not _open:
		return
	if step_index >= TOTAL - 1:
		finish(false)
		return
	step_index += 1
	_relayout()

func skip() -> void:
	if not _open:
		return
	finish(true)

## Completing the last step and skipping both count as taught: the overlay must not come
## back every session just because the player waved it away.
func finish(was_skipped: bool) -> void:
	_mark_onboarded()
	_open = false
	visible = false
	_events.append("skip" if was_skipped else "done")
	if was_skipped:
		skipped.emit()
	else:
		completed.emit()
	closed.emit()

func _relayout() -> void:
	if root_ctl == null:
		return
	var sz: Vector2 = view_size()
	_last_size = sz
	var L: Dictionary = layout(sz)
	var nr: Rect2 = L["next"]
	var sr: Rect2 = L["skip"]
	if _btn_next != null:
		_btn_next.position = nr.position
		_btn_next.size = nr.size
		_btn_next.text = "FINISH" if step_index >= TOTAL - 1 else "NEXT"
	if _btn_skip != null:
		_btn_skip.position = sr.position
		_btn_skip.size = sr.size
	if root_ctl != null:
		root_ctl.queue_redraw()

func state() -> Dictionary:
	var sz: Vector2 = _last_size if _last_size.x > 10.0 else view_size()
	var L: Dictionary = layout(sz)
	var arrow: Dictionary = L["arrow"]
	var ar: Rect2 = arrow["rect"]
	var tr: Rect2 = L["target"]
	var cr: Rect2 = L["card"]
	var nr: Rect2 = L["next"]
	var sr: Rect2 = L["skip"]
	return {
		"open": _open,
		"step": int(L["step"]),
		"index": clampi(step_index, 0, TOTAL - 1),
		"total": int(L["total"]),
		"id": String(L["id"]),
		"title": String(L["title"]),
		"text": String(L["text"]),
		"target_rect": [tr.position.x, tr.position.y, tr.size.x, tr.size.y],
		"target_id": String((STEPS[clampi(step_index, 0, TOTAL - 1)] as Dictionary)["target"]),
		"card": [cr.position.x, cr.position.y, cr.size.x, cr.size.y],
		"arrow": [ar.position.x, ar.position.y, ar.size.x, ar.size.y],
		"arrow_end": [arrow["end"].x, arrow["end"].y],
		"next": [nr.position.x, nr.position.y, nr.size.x, nr.size.y],
		"skip": [sr.position.x, sr.position.y, sr.size.x, sr.size.y],
		"joystick": [26.0, sz.y - 238.0, 204.0, 204.0],
		"onboarded": is_onboarded(),
		"size": [sz.x, sz.y],
	}

# ------------------------------------------------------------------------- drawing

func _draw_overlay() -> void:
	var c: Control = root_ctl
	if c == null:
		return
	var sz: Vector2 = c.size
	var L: Dictionary = layout(sz)
	var target: Rect2 = L["target"]
	var card: Rect2 = L["card"]
	var hole: Rect2 = target.grow(8.0).intersection(Rect2(Vector2.ZERO, sz))
	if hole.size.x <= 0.0:
		hole = Rect2()
	_draw_scrim(c, sz, hole)
	_draw_target(c, target)
	_draw_arrow(c, L["arrow"])
	_draw_card(c, card, L)
	c.draw_rect(Rect2(0, sz.y - 2, sz.x, 2), Color(0.85, 0.69, 0.29, 0.35))

## Four rects around the taught control: everything is dimmed except the control being
## explained, which is why the joystick stays visible and usable on step 1.
func _draw_scrim(c: Control, sz: Vector2, hole: Rect2) -> void:
	if hole.size.x <= 0.0 or hole.size.y <= 0.0:
		c.draw_rect(Rect2(Vector2.ZERO, sz), C_SCRIM)
		return
	c.draw_rect(Rect2(0.0, 0.0, sz.x, hole.position.y), C_SCRIM)
	c.draw_rect(Rect2(0.0, hole.end.y, sz.x, sz.y - hole.end.y), C_SCRIM)
	c.draw_rect(Rect2(0.0, hole.position.y, hole.position.x, hole.size.y), C_SCRIM)
	c.draw_rect(Rect2(hole.end.x, hole.position.y, sz.x - hole.end.x, hole.size.y), C_SCRIM)

func _draw_target(c: Control, target: Rect2) -> void:
	var r: Rect2 = target.grow(3.0)
	c.draw_rect(r, Color(0.95, 0.82, 0.40, 0.10))
	c.draw_rect(r, Color(0.96, 0.84, 0.42, 0.95), false, 2.0)
	# corner ticks make the highlighted control read as "this" at a glance
	var t: float = 10.0
	for corner in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var p: Vector2 = corner
		var sx: float = 1.0 if p.x <= r.position.x + 0.5 else -1.0
		var sy: float = 1.0 if p.y <= r.position.y + 0.5 else -1.0
		c.draw_line(p, p + Vector2(t * sx, 0.0), Color(1, 0.95, 0.72, 0.9), 3.0)
		c.draw_line(p, p + Vector2(0.0, t * sy), Color(1, 0.95, 0.72, 0.9), 3.0)

func _draw_arrow(c: Control, arrow: Dictionary) -> void:
	var a: Vector2 = arrow["start"]
	var b: Vector2 = arrow["end"]
	var dir: Vector2 = arrow["dir"]
	if a.distance_to(b) < 1.0:
		return
	var side := Vector2(-dir.y, dir.x)
	var head: float = 16.0
	# shaft stops at the head so the arrow tip stays crisp
	var shaft_end: Vector2 = b - dir * (head * 0.85)
	c.draw_line(a, shaft_end, Color(0.02, 0.03, 0.03, 0.55), 7.0, true)
	c.draw_line(a, shaft_end, Color(0.97, 0.84, 0.36, 0.95), 4.0, true)
	c.draw_colored_polygon(PackedVector2Array([
		b, b - dir * head + side * head * 0.55, b - dir * head - side * head * 0.55,
	]), Color(0.99, 0.87, 0.42, 0.98))
	c.draw_arc(b, head * 0.95, 0.0, TAU, 20, Color(0.99, 0.87, 0.42, 0.35), 1.5)

func _draw_card(c: Control, card: Rect2, L: Dictionary) -> void:
	c.draw_rect(Rect2(card.position + Vector2(7, 7), card.size), Color(0, 0, 0, 0.45))
	c.draw_rect(card, C_PANEL)
	c.draw_rect(card, C_GOLD, false, 2.0)
	c.draw_rect(Rect2(card.position + Vector2(10, 10), Vector2(card.size.x - 20, 2)), Color(0.85, 0.69, 0.29, 0.45))
	c.draw_string(_font_bold, card.position + Vector2(24, 38), String(L["title"]).to_upper(),
		HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 48, 19, C_GOLD)
	c.draw_string(_font, card.position + Vector2(24, 72), String(L["text"]),
		HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 48, 14, Color(0.90, 0.88, 0.80))
	# progress dots: where you are in the six
	var n: int = int(L["total"])
	for i in n:
		var x: float = card.position.x + 24.0 + float(i) * 16.0
		var y: float = card.position.y + 100.0
		if i + 1 == int(L["step"]):
			c.draw_circle(Vector2(x + 5.0, y), 5.0, C_GOLD)
		else:
			c.draw_arc(Vector2(x + 5.0, y), 4.5, 0.0, TAU, 12, Color(0.55, 0.60, 0.60, 0.8), 1.2)
	c.draw_string(_font, card.position + Vector2(24 + float(n) * 16.0 + 8.0, 105.0),
		"%d / %d" % [int(L["step"]), n], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_MUTED)
	c.draw_string(_font, card.position + Vector2(24, 132), "ESC closes",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.55, 0.58, 0.58, 0.85))
