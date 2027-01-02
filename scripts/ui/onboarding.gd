extends CanvasLayer
## Six-step onboarding overlay — wave 11 contract §C.2.
##
## It teaches, in order: throttle, helm & course, chart, the ActionBtn (one board:
## BOARD over 400 m, ENGAGE under 400 m, GRAPPLE under 25 m), provisions and the
## side-view combat — FIRE/CHAIN/GRAPE, BREAK OFF costs 12 s of reload, and hostiles
## bear down on their own inside 180-220 m (3 s to run). Each step is one title, a short
## wrapped body, and a gold arrow from the card to the control it explains, with a
## spotlight: the taught control stays at full brightness and everything else is dimmed
## by a scrim drawn AROUND it (four rects, not one overlay), so the joystick is never
## covered or dimmed while it is being explained.
##
## Arrow rules (wave 14): a step may only draw its arrow when every control it names is
## a LIVE, VISIBLE rect published by hud.touch_rects() at the moment the card is shown.
## No default geometry is ever used as a target: a step whose control is missing (the
## duel's FIRE/CHAIN/GRAPE row only exists with the side screen open) publishes NO target
## and no arrow, and carries an illustrative inset instead. Two defects this closes:
## the BOARD step used to point at the PUMP button (a stale hand-written rect), and the
## combat step used to point at empty sea HUD under the provisions panel.
##
## It shows once per save — `Game.player["onboarded"]` — and can be re-opened from the
## pause/help control: the HUD emits `onboarding_requested`, which the orchestrator (or
## the HUD's own button) routes to open(). state() publishes step/total/target_rect so
## the headless suite can check the geometry without a renderer.
##
## One teacher at a time (playtest 2, W7 / U17): while ANY modal panel owns the screen —
## crew, the dock/market sheet, the chart, the settings panel or the side-view combat —
## the overlay is HIDDEN (`suppressed`) and comes back the frame the last modal closes;
## it never paints its arrow over a modal rect even if one opens on the draw frame, and
## while the overlay is open the mission card is hidden so the six-card tutorial and the
## ten-step mission cannot sit on top of each other. state() publishes `suppressed`,
## `visible`, `modals`, `arrow_drawn` and `mission_hidden`.
##
## Like chart.gd this file never names Game in code: autoloads are not registered in a
## `--script` SceneTree run and naming one would fail at parse time. The save is reached
## through /root/Game (or `game_override`, which the tests set).

signal completed
signal skipped
signal closed

const TOTAL := 6
const CARD_W := 460.0
const CARD_H := 246.0
## The combat lesson has no control on the sea HUD to point at (FIRE/CHAIN/GRAPE live in
## the side-view screen, which is not open when the card is shown), so it is a full-card
## explanation: wider and taller, with the three shot types drawn as an inset.
const COMBAT_CARD_W := 620.0
const COMBAT_CARD_H := 350.0
const INSET_H := 96.0
const INSET_TOP := 148.0
const TEXT_PAD := 24.0
const TEXT_W := 412.0
const COMBAT_TEXT_W := 572.0
const TEXT_Y := 62.0
const TEXT_LINE_H := 18.0
const TEXT_MAX_LINES := 4
const DOTS_Y := 150.0
const ESC_Y := 170.0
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
## `STEP_CONTROLS` is the authoritative map from step id to the live HUD control ids it
## may highlight: `joy` is the joystick, `board` is the one ActionBtn (BOARD/ENGAGE/
## GRAPPLE), `auto`/`set_course`/`course_*` are the helm-strip buttons, `chart`/`crew`
## are the buttons of that name. A step with an EMPTY list is a full-card explanation and
## publishes no target at all.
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
		"text": "The helm strip steers: -1, +1 or SET nudges the course, AUTO keeps it.",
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
		"text": "One board: BOARD over 400 m, ENGAGE under 400 m, GRAPPLE under 25 m.",
		"target": "board_button",
	},
	{
		"id": "provisions",
		"title": "PROVISIONS",
		"text": "CREW counts every hand and the stores. Take stores on at a port: a number must move.",
		"target": "crew_button",
	},
	{
		"id": "combat",
		"title": "SIDE-VIEW COMBAT",
		"text": "One board: ENGAGE under 400 m, GRAPPLE under 25 m. FIRE, CHAIN, GRAPE. BREAK OFF costs 12 s of reload; enemies bear down on their own inside 180-220 m, 3 s to run.",
		"target": "",
	},
]

## Step id -> live HUD control ids it is allowed to point at. Sourced from hud.gd's own
## touch_rects() names. A step whose list is empty (or whose controls are not on the
## sea HUD right now) draws NO arrow: never a fallback rect.
const STEP_CONTROLS := {
	"throttle": ["joy"],
	"helm": ["auto", "set_course", "course_left5", "course_left1", "course_right1",
		"course_right5"],
	"chart": ["chart"],
	"board": ["board"],
	"provisions": ["crew"],
	"combat": [],
}

var main = null
var game_override = null          # test seam: a node carrying `player`
## Test seam for the modal rule: a Callable returning {name: Rect2} (or an Array of
## names) for the modals open right now. Empty / invalid means "ask main's own panels".
var modal_probe: Callable = Callable()
## Test seam for the mission card: normally `main.tutorial_screen`. A node carrying
## `visible` (and optionally `is_open()`) is enough.
var mission_node = null
var root_ctl: Control
var step_index: int = 0
var _open: bool = false
var _font: Font
var _font_bold: Font
var _btn_next: Button
var _btn_skip: Button
var _last_size := Vector2.ZERO
var _events: Array = []
## Modal rule state: `_suppressed` is true while a modal hides the overlay, `_modals` is
## the {name: rect} snapshot behind it, `_mission_hidden` says this overlay is the reason
## the mission card is invisible and `_mission_was_open` whether to bring it back.
var _suppressed: bool = false
var _modals: Dictionary = {}
var _mission_hidden: bool = false
var _mission_was_open: bool = false
var _mission_hooked = null

func _ready() -> void:
	layer = 30
	visible = false
	set_process(true)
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

# ---------------------------------------------------------------------- modal rule

## Every rendered frame while open: the modals that own the screen right now decide
## whether the overlay is visible. Cheap (a handful of `is_open()` calls), and the rule
## has to hold without anyone remembering to call it.
func _process(_delta: float) -> void:
	if _open:
		sync_modals()

## Re-read the modal probe and apply the rule. Returns true when the overlay is hidden by
## a modal. Public so a step change or a caller can flush the state without waiting a frame.
func sync_modals() -> bool:
	_modals = modal_rects()
	_suppressed = _open and not _modals.is_empty()
	if _open:
		if _suppressed:
			if visible:
				visible = false
		else:
			if not visible:
				visible = true
				_relayout()
			else:
				if root_ctl != null:
					root_ctl.queue_redraw()
		_hide_mission(true)
	return _suppressed

func is_suppressed() -> bool:
	return _suppressed

## The modals open right now, as {name: rect}: "settings", "crew", "chart", "combat",
## "title" (the parchment title menu, `main.title_menu`), "dock" (the port sheet) and
## "market" (the same sheet while its dialog is the market).
func modal_rects() -> Dictionary:
	if modal_probe.is_valid():
		var got: Variant = modal_probe.call()
		if got is Dictionary:
			return _clean_modals(got)
		if got is Array:
			var names: Dictionary = {}
			for n in got:
				names[String(n)] = Rect2()
			return names
		return {}
	var out: Dictionary = {}
	var m = main
	if m == null or not is_instance_valid(m):
		return out
	for pair in [["settings", "settings_screen"], ["crew", "crew_screen"],
			["chart", "chart"], ["combat", "combat"], ["title", "title_menu"]]:
		var n: Variant = m.get(String(pair[1]))
		if n != null and is_instance_valid(n) and n.has_method("is_open") and bool(n.call("is_open")):
			out[String(pair[0])] = _panel_rect(n)
	var h: Variant = m.get("hud")
	if h != null and is_instance_valid(h):
		var pm: Variant = h.get("port_menu")
		var sheet_open: bool = bool(h.get("modal_open"))
		if pm != null and is_instance_valid(pm) and pm.has_method("is_open"):
			sheet_open = sheet_open or bool(pm.call("is_open"))
		var dlg: Variant = h.get("dialog")
		if sheet_open:
			out["dock"] = _sheet_rect(pm)
		if dlg is Dictionary and not (dlg as Dictionary).is_empty():
			var title: String = String((dlg as Dictionary).get("title", "")).to_lower()
			if title.find("market") != -1 or not sheet_open:
				out["market"] = _sheet_rect(pm)
	return out

func _clean_modals(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in d.keys():
		var v: Variant = d[k]
		if v is Rect2:
			out[String(k)] = v
		else:
			out[String(k)] = Rect2()
	return out

## A modal's own published panel rect, or the whole viewport when it publishes none.
func _panel_rect(n: Variant) -> Rect2:
	if n != null and is_instance_valid(n) and n.has_method("state"):
		var st: Variant = n.call("state")
		if st is Dictionary:
			for key in ["panel", "plate", "rect"]:
				var v: Variant = (st as Dictionary).get(key, null)
				if v is Rect2:
					return v
				if v is Array and (v as Array).size() == 4:
					var a: Array = v
					return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	if is_inside_tree() and get_viewport() != null:
		return Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	return Rect2(0.0, 0.0, 1280.0, 800.0)

func _sheet_rect(pm: Variant) -> Rect2:
	if pm != null and is_instance_valid(pm):
		var p: Variant = pm.get("plate")
		if p is Rect2 and (p as Rect2).size.x > 0.0:
			return p
	return _panel_rect(pm)

## The arrow's drawn box against the open modal rects. A modal with no published rect
## still counts through `suppressed`; this is the second guard for a modal that opens on
## the same frame an arrow would be painted.
func _arrow_hits_modals(arrow: Dictionary, mods: Dictionary) -> bool:
	if arrow.is_empty():
		return false
	var r: Rect2 = arrow.get("rect", Rect2())
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return false
	for k in mods.keys():
		var m: Rect2 = mods[k]
		if m.size.x > 0.0 and m.size.y > 0.0 and r.intersects(m):
			return true
	return false

## The mission card: the ten-step mission's own overlay, hidden while this overlay is up.
func mission_card():
	if mission_node != null and is_instance_valid(mission_node):
		return mission_node
	var m = main
	if m != null and is_instance_valid(m):
		var t: Variant = m.get("tutorial_screen")
		if t != null and is_instance_valid(t):
			return t
	return null

## Watch the mission card's visibility while this overlay is open: main opens the card
## again on every new step, and a one-frame flash of it over the six-card tutorial is the
## defect (W7). The signal re-hides it the instant it is shown.
func _bind_mission(card) -> void:
	if _mission_hooked == card:
		return
	if _mission_hooked != null and is_instance_valid(_mission_hooked):
		if _mission_hooked.is_connected("visibility_changed", Callable(self, "_on_mission_visibility")):
			_mission_hooked.disconnect("visibility_changed", Callable(self, "_on_mission_visibility"))
	_mission_hooked = card
	if card != null and is_instance_valid(card) and card.has_signal("visibility_changed"):
		if not card.is_connected("visibility_changed", Callable(self, "_on_mission_visibility")):
			card.connect("visibility_changed", Callable(self, "_on_mission_visibility"))

func _on_mission_visibility() -> void:
	if not _open:
		return
	if _mission_hooked == null or not is_instance_valid(_mission_hooked):
		return
	if _mission_hooked.visible:
		_mission_hooked.visible = false

func _hide_mission(hide: bool) -> void:
	var card = mission_card()
	if card == null:
		_mission_hidden = false
		_mission_was_open = false
		return
	_bind_mission(card)
	if hide:
		if not _mission_hidden:
			_mission_was_open = _card_open(card)
			_mission_hidden = true
		if card.visible:
			card.visible = false
		return
	if _mission_hidden:
		_mission_hidden = false
		if _mission_was_open or _card_open(card):
			card.visible = true
	_mission_was_open = false

func _card_open(card) -> bool:
	if card.has_method("is_open"):
		return bool(card.call("is_open"))
	return card.visible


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

## Live touch rects of the HUD, in canvas coordinates. `touch_rects()` only publishes
## controls that exist and are visible right now, which is exactly the rule: a hidden
## DOCK/DIG/HARPOON button cannot become an arrow target. The overlay reads them from
## main.hud (the HUD that owns it); `hud_rects` is the headless test seam.
var hud_rects: Dictionary = {}

func live_hud_rects() -> Dictionary:
	if not hud_rects.is_empty():
		return hud_rects
	var m = main
	if m != null and is_instance_valid(m):
		var h = m.get("hud")
		if h != null and is_instance_valid(h) and h.has_method("touch_rects"):
			var got = h.call("touch_rects")
			if typeof(got) == TYPE_DICTIONARY:
				return got
	return {}

## The rect of one published control, or Rect2() when the HUD has no such live rect.
func control_rect(live: Dictionary, name: String) -> Rect2:
	if not live.has(name):
		return Rect2()
	var raw = live[name]
	if not (raw is Array) or (raw as Array).size() != 4:
		return Rect2()
	var a: Array = raw
	var r := Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	if r.size.x <= 1.0 or r.size.y <= 1.0:
		return Rect2()
	return r

## Resolve a step's target from LIVE HUD rects. Returns
## {"rect": Rect2, "controls": [names]} or {} when the control it names is not on screen.
## The rect is the union of the step's controls (one button, or the whole helm strip).
## Callers must treat {} as "draw no arrow"; there is no default target.
func resolve_target(id: String, live: Dictionary) -> Dictionary:
	var names: Array = (STEP_CONTROLS.get(id, []) as Array)
	if names.is_empty():
		return {}
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var found: Array = []
	for n in names:
		var r: Rect2 = control_rect(live, String(n))
		if r.size.x <= 0.0:
			continue
		found.append(String(n))
		lo = Vector2(minf(lo.x, r.position.x), minf(lo.y, r.position.y))
		hi = Vector2(maxf(hi.x, r.end.x), maxf(hi.y, r.end.y))
	if found.is_empty():
		return {}
	return {"rect": Rect2(lo, hi - lo), "controls": found}

## True when the step is the arrowless full-card explanation with the shot inset.
func is_explainer(id: String) -> bool:
	return (STEP_CONTROLS.get(id, []) as Array).is_empty()

func card_size_for(id: String, sz: Vector2) -> Vector2:
	var w: float = minf(CARD_W, sz.x - 32.0)
	var h: float = CARD_H
	if id == "combat":
		w = minf(COMBAT_CARD_W, sz.x - 32.0)
		h = COMBAT_CARD_H
	h = minf(h, maxf(CARD_H, sz.y - 2.0 * 56.0))
	return Vector2(maxf(PANEL_MIN_FLOOR, w), h)

## The inset the combat lesson draws in its card: the three shot types and what each one
## does. Rect only; the drawing lives in _draw_inset.
func combat_inset_rect(card: Rect2) -> Rect2:
	return Rect2(card.position.x + TEXT_PAD, card.position.y + INSET_TOP,
		card.size.x - 2.0 * TEXT_PAD, INSET_H)

const PANEL_MIN_FLOOR := 220.0


## Lines the card's body wraps to at the card's own width, measured with the font the card
## draws with. The headless suite asserts every step stays inside TEXT_MAX_LINES, so a
## longer lesson can never be clipped on screen. `width` 0 means the default text column.
func body_lines(txt: String, width: float = 0.0) -> int:
	if _font == null:
		_font = load("res://assets/fonts/DejaVuSans.ttf")
		if _font == null:
			_font = ThemeDB.fallback_font
	if _font == null or txt == "":
		return 1
	var w: float = TEXT_W if width <= 0.0 else width
	var measured: Vector2 = _font.get_multiline_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT,
		w, 14)
	return maxi(1, int(ceil(measured.y / maxf(1.0, _font.get_height(14)))))


## True when the body fits the card (dots and ESC line sit below it).
func body_fits(txt: String, width: float = 0.0) -> bool:
	return body_lines(txt, width) <= TEXT_MAX_LINES


## The card sits in the top band, shifted left of the helm panel when that panel would
## clip it. It is never placed near the joystick (bottom-left) at any viewport size.
## The combat lesson is a full-card explanation, so it is wider and taller than the rest.
func card_rect(sz: Vector2, id: String = "") -> Rect2:
	var dim: Vector2 = card_size_for(id, sz)
	var w: float = dim.x
	var h: float = dim.y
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
## and the state dictionary need. The target comes from live HUD rects only; a step whose
## control is absent gets an empty target, an empty arrow and (for the combat explainer)
## an inset.
func layout(sz: Vector2 = Vector2.ZERO) -> Dictionary:
	if sz.x < 10.0:
		sz = view_size()
	var step: Dictionary = STEPS[clampi(step_index, 0, TOTAL - 1)]
	var id: String = String(step["id"])
	var resolved: Dictionary = resolve_target(id, live_hud_rects())
	var has_target: bool = not resolved.is_empty()
	var target: Rect2 = resolved.get("rect", Rect2())
	var card: Rect2 = card_rect(sz, id)
	var arrow: Dictionary = arrow_geometry(card, target) if has_target else {}
	var inset: Rect2 = combat_inset_rect(card) if id == "combat" else Rect2()
	var next_pos := Vector2(card.end.x - 24.0 - NEXT_W, card.end.y - 14.0 - NEXT_H)
	var skip_pos := Vector2(next_pos.x - 12.0 - SKIP_W, card.end.y - 14.0 - SKIP_H)
	return {
		"size": sz, "target": target, "card": card, "arrow": arrow,
		"has_target": has_target, "target_controls": resolved.get("controls", []),
		"inset": inset, "has_inset": id == "combat",
		"next": Rect2(next_pos, Vector2(NEXT_W, NEXT_H)),
		"skip": Rect2(skip_pos, Vector2(SKIP_W, SKIP_H)),
		"step": clampi(step_index, 0, TOTAL - 1) + 1, "total": TOTAL,
		"id": id, "title": String(step["title"]), "text": String(step["text"]),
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
	sync_modals()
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
	_suppressed = false
	_modals = {}
	_hide_mission(false)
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
	sync_modals()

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
	_suppressed = false
	_modals = {}
	_hide_mission(false)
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
	var has_target: bool = bool(L["has_target"])
	var tr: Rect2 = L["target"]
	var cr: Rect2 = L["card"]
	var nr: Rect2 = L["next"]
	var sr: Rect2 = L["skip"]
	var ir: Rect2 = L["inset"]
	# The joystick is published from the LIVE HUD rect when one exists (the same rect the
	# cards are audited against); the fallback is only for a headless layout call with no
	# HUD, and it is a probe rect, never a target.
	var joy_r: Rect2 = control_rect(live_hud_rects(), "joy")
	if joy_r.size.x <= 0.0:
		joy_r = Rect2(26.0, sz.y - 238.0, 204.0, 204.0)
	# One teacher at a time: the arrow is only DRAWN when the step resolved a target, the
	# overlay is not hidden by a modal and the arrow does not cross a modal rect. The
	# published "arrow" is [] whenever nothing is drawn.
	var mods: Dictionary = modal_rects()
	var arrow_blocked: bool = (not mods.is_empty()) or _arrow_hits_modals(L["arrow"], mods)
	var arrow_drawn: bool = has_target and not arrow_blocked
	var modal_names: Array = []
	for k in mods.keys():
		modal_names.append(String(k))
	modal_names.sort()
	var out: Dictionary = {
		"open": _open,
		"step": int(L["step"]),
		"index": clampi(step_index, 0, TOTAL - 1),
		"total": int(L["total"]),
		"id": String(L["id"]),
		"title": String(L["title"]),
		"text": String(L["text"]),
		"target_id": String((STEPS[clampi(step_index, 0, TOTAL - 1)] as Dictionary)["target"]),
		"target_controls": L["target_controls"],
		"has_target": has_target,
		"has_arrow": arrow_drawn,
		"arrow_drawn": arrow_drawn,
		"arrow_blocked": arrow_blocked,
		"has_inset": bool(L["has_inset"]),
		"inset": [ir.position.x, ir.position.y, ir.size.x, ir.size.y] if bool(L["has_inset"]) else [],
		"card": [cr.position.x, cr.position.y, cr.size.x, cr.size.y],
		"next": [nr.position.x, nr.position.y, nr.size.x, nr.size.y],
		"skip": [sr.position.x, sr.position.y, sr.size.x, sr.size.y],
		"joystick": [joy_r.position.x, joy_r.position.y, joy_r.size.x, joy_r.size.y],
		"onboarded": is_onboarded(),
		"size": [sz.x, sz.y],
		"visible": visible,
		"suppressed": _suppressed,
		"modals": modal_names,
		"mission_hidden": _mission_hidden,
	}
	# No target rect is published at all when the step cannot resolve one: an empty array
	# is the contract that says "no arrow", never a fallback rectangle.
	out["target_rect"] = [tr.position.x, tr.position.y, tr.size.x, tr.size.y] if has_target else []
	if arrow_drawn:
		var a: Dictionary = L["arrow"]
		var ar: Rect2 = a["rect"]
		var ae: Vector2 = a["end"]
		out["arrow"] = [ar.position.x, ar.position.y, ar.size.x, ar.size.y]
		out["arrow_end"] = [ae.x, ae.y]
	else:
		out["arrow"] = []
		out["arrow_end"] = []
	return out

# ------------------------------------------------------------------------- drawing

func _draw_overlay() -> void:
	var c: Control = root_ctl
	if c == null or not _open or _suppressed:
		return
	var sz: Vector2 = c.size
	var L: Dictionary = layout(sz)
	var target: Rect2 = L["target"]
	var card: Rect2 = L["card"]
	var has_target: bool = bool(L["has_target"])
	# Never paint an arrow (or its target highlight) over an open modal panel: the overlay
	# is normally hidden while a modal is up (sync_modals), and this guard covers the same
	# frame a modal opens. With a modal up the scrim is a plain full-screen dim instead of
	# a hole around the taught control.
	var mods: Dictionary = modal_rects()
	var blocked: bool = (not mods.is_empty()) or _arrow_hits_modals(L["arrow"], mods)
	var arrow_ok: bool = has_target and not blocked
	var hole: Rect2 = Rect2()
	if arrow_ok:
		hole = target.grow(8.0).intersection(Rect2(Vector2.ZERO, sz))
		if hole.size.x <= 0.0:
			hole = Rect2()
	_draw_scrim(c, sz, hole)
	if arrow_ok:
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
	if arrow.is_empty():
		return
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
	c.draw_string(_font_bold, card.position + Vector2(TEXT_PAD, 38), String(L["title"]).to_upper(),
		HORIZONTAL_ALIGNMENT_LEFT, card.size.x - 48, 19, C_GOLD)
	# The body wraps: the combat steps carry three facts each (ENGAGE/GRAPPLE, BREAK OFF's
	# 12 s, the 180-220 m enemy attack) and one unwrapped line would clip them.
	var text_w: float = COMBAT_TEXT_W if bool(L["has_inset"]) else TEXT_W
	c.draw_multiline_string(_font, card.position + Vector2(TEXT_PAD, TEXT_Y + 14.0),
		String(L["text"]), HORIZONTAL_ALIGNMENT_LEFT, text_w, 14, TEXT_MAX_LINES,
		Color(0.90, 0.88, 0.80))
	if bool(L["has_inset"]):
		_draw_inset(c, L["inset"])
	# progress dots: where you are in the six. They sit at the card's own bottom so the
	# taller combat card does not drag them over its inset.
	var dots_y: float = card.end.y - (CARD_H - DOTS_Y)
	var esc_y: float = card.end.y - (CARD_H - ESC_Y)
	var n: int = int(L["total"])
	for i in n:
		var x: float = card.position.x + TEXT_PAD + float(i) * 16.0
		if i + 1 == int(L["step"]):
			c.draw_circle(Vector2(x + 5.0, dots_y), 5.0, C_GOLD)
		else:
			c.draw_arc(Vector2(x + 5.0, dots_y), 4.5, 0.0, TAU, 12, Color(0.55, 0.60, 0.60, 0.8), 1.2)
	c.draw_string(_font, card.position + Vector2(TEXT_PAD + float(n) * 16.0 + 8.0, dots_y - card.position.y + 5.0),
		"%d / %d" % [int(L["step"]), n], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_MUTED)
	c.draw_string(_font, card.position + Vector2(TEXT_PAD, esc_y - card.position.y), "ESC closes",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.55, 0.58, 0.58, 0.85))

## The combat lesson has no sea-HUD control to highlight, so it explains itself: the three
## shot types and what each one does, drawn as an inset inside the card. This is the
## replacement for the arrow that used to point at empty water below the provisions panel.
func _draw_inset(c: Control, r: Rect2) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	c.draw_rect(r, Color(0.03, 0.05, 0.06, 0.92))
	c.draw_rect(r, Color(0.85, 0.69, 0.29, 0.45), false, 1.0)
	c.draw_string(_font_bold, r.position + Vector2(12, 18), "THE THREE SHOTS — FIRED FROM THE SIDE VIEW",
		HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 24, 12, C_GOLD)
	var rows := [
		["FIRE", "hulls her — round shot into the hull"],
		["CHAIN", "cuts her sails — she cannot run"],
		["GRAPE", "sweeps her deck — crew and morale"],
	]
	for i in rows.size():
		var row: Array = rows[i]
		var y: float = r.position.y + 42.0 + float(i) * 20.0
		c.draw_string(_font_bold, Vector2(r.position.x + 12.0, y), String(row[0]),
			HORIZONTAL_ALIGNMENT_LEFT, 64.0, 13, C_GOLD)
		c.draw_string(_font, Vector2(r.position.x + 80.0, y), String(row[1]),
			HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 92.0, 13, C_TEXT)
