extends CanvasLayer
## Chart overlay (M) — wave 11: a chart you can actually read.
##
## The wave-11 contract (§C.1) asks for six things the old chart did not have: a legend
## plate, port names that do not pile on top of each other, danger as a tinted BAND
## rather than scattered tint, a "you are here" marker that shows the heading, a scale
## bar in metres, and a routes layer that joins known ports with dashed lines.
##
## Playability pass (wave 13): the chart is a modal the player can act on, not a picture.
##
##   * `state()["safe_rect"]` / `["interactive_rect"]` — the box the chart is allowed to use:
##     >= 24 px from every screen edge and below the 56 px HUD top bar. `["hud_overlap"]` is
##     empty, because the chart hides the HUD layer and the tutorial card while it is open
##     (the two documented hooks: `hud.visible`, `tutorial_screen.close()/open()`), and the
##     card is put back with its own state when the chart closes.
##   * `tap_at(p)` / `port_at(p)` — a tap on a port sets the course and publishes
##     `state()["course"]` = {name, dist_m, bearing "NE 040", eta_text, row rect}.
##   * `state()["marker_labels"]` — 14 px labels for ship, enemy and wreck, shown on hover/tap.
##   * `state()["marker"]["heading_line"]` — a 2 px, 60 px line along the bow.
##
## Everything the drawing needs is computed once in layout() and published by state(),
## so the whole chart can be checked headless — no renderer, no world, no autoload:
##   state()["legend"]   >= 5 entries, each {label, swatch, kind}
##   state()["labels"]   port names with their box and font size (>= 13 px, no overlap)
##   state()["bands"]    merged danger bands
##   state()["routes"]   known ports joined by dashed lines (segments <= dash length)
##   state()["marker"]   own position, heading in degrees, the heading vector + line
##   state()["scale"]    metre scale bar {m, px, label}
##
## The script deliberately does not name DB or Game: both are autoloads and a
## `--script` SceneTree run does not register autoloads, which would make this file
## fail to compile in the test runner. They are resolved lazily through /root instead,
## which is the same node in game.

const C_INK := Color(0.09, 0.12, 0.13)
const C_PARCH := Color(0.10, 0.13, 0.14, 0.96)
const C_LAND := Color(0.30, 0.29, 0.22)
const C_SHORE := Color(0.45, 0.42, 0.30)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.90, 0.88, 0.80)
const C_MUTED := Color(0.55, 0.60, 0.60)
const C_DANGER := Color(0.62, 0.22, 0.18)
const C_ROUTE := Color(0.55, 0.48, 0.30, 0.55)
const C_SHIP := Color(0.92, 0.95, 0.88)
const C_NAVAL := Color(0.80, 0.26, 0.22)
const C_BLACK := Color(0.72, 0.36, 0.58)
const C_ENEMY := Color(0.78, 0.34, 0.30)
const C_WRECK := Color(0.85, 0.60, 0.45)
const C_SCRIM := Color(0.02, 0.04, 0.05, 0.55)
## Opaque backdrop: the chart is a modal, and a translucent one showed the HUD through it.
const C_BACKDROP := Color(0.04, 0.06, 0.07, 1.0)

## Port labels are 13 px: 12 px was the old size and it read as noise at 1280x800.
const FONT_LABEL := 13
const FONT_TINY := 12
## Marker labels (ship, enemy, wreck) are one step bigger: at 12 px the contact names
## read as chips, at 14 they read as names.
const FONT_MARK := 14
const LABEL_BOX_H := 16.0
const LABEL_MAX := 14
const DASH_PX := 7.0
const GAP_PX := 5.0
const DANGER_GATE := 0.30

## --- safe area ------------------------------------------------------------------
## The HUD top bar is 54 px of plate plus a 2 px rule; nothing the chart owns may sit
## under it, and nothing interactive may come within 24 px of any screen edge.
const HUD_TOP := 56.0
const EDGE_MARGIN := 24.0
## 56 (top bar) + 24 (margin). The chart header lives in this band, above the plate.
const SAFE_TOP := HUD_TOP + EDGE_MARGIN
## 64 px close button, 24 px in from the top-right corner: the minimum margin the safe
## area allows, and the widest thumb target the corner can take.
const CLOSE_INSET := 24.0
const CLOSE_SIZE := 64.0
## The plate starts below the close button (24 + 64 = 88) plus a gap, and above the
## header band; 96 clears both at every screen size.
const PLATE_TOP := 96.0
## The legend/scale strip: 24 % of the safe height, clamped so it stays readable on a
## 500 px tall phone and does not eat the map on a 1280 px tall portrait screen.
const STRIP_MIN := 118.0
const STRIP_MAX := 190.0
const STRIP_GAP := 12.0

## --- interaction ----------------------------------------------------------------
## A finger is ~44 px wide; a port dot is 8 px. 30 px around the dot is a fair tap.
const TAP_RADIUS := 30.0
## Published heading line: 2 px wide, 60 px long, from the bow tip forward.
const HEADING_LEN := 60.0
const HEADING_W := 2.0
## ETA fallback when the caller has no ship speed to hand (2.5 m/s ~ 4.9 kn).
const DEFAULT_SPEED_MS := 2.5

var main = null
var root: Control
var world = null
var player_pos := Vector2.ZERO
var player_heading := 0.0
var range_m: float = 3000.0
var enemies: Array = []
var routes: Array = []
var ports: Array = []
## Test seam: danger cells as [{"rect": Rect2, "danger": float}] in chart pixels, used
## when there is no world to sample regions from (the headless suite has none).
var danger_cells_override: Array = []
## Wrecks as [{"pos": Vector2, "gold": int, "name": String}]: the test seam for the
## corpse/active-map markers, which in game come from the save's player dict.
var wrecks_override: Array = []
## The tutorial card the chart has to get out of its way: any node with the documented
## tutorial_screen API (is_open/state/close/open). Wired by the orchestrator or read
## from `main.tutorial_screen`; the chart never edits the card's own file.
var tutorial_card = null
## Test seam + introspection: the HUD rects the chart had to keep clear of, as
## [{"name": String, "rect": [x, y, w, h], "hidden": bool}].
var hud_rects_override: Array = []
## Test seam: m/s used for the ETA when there is no ship to ask.
var speed_ms_override: float = -1.0
## The course the player set from the chart: {id, name, dist_m, bearing_deg, bearing,
## eta_s, eta_text, speed_ms}. Empty until a port is tapped.
var course_summary: Dictionary = {}
## Last hover/tap hit: {"kind": "port"|"enemy"|"wreck"|"ship", "id": String}.
var hover: Dictionary = {}
var _font: Font
var _font_bold: Font
var hud_node = null
var _hud_was_visible: bool = true
var _card_state: Dictionary = {}
var _card_meter: float = 0.0
var _card_was_open: bool = false

func _ready() -> void:
	layer = 20
	visible = false
	_font = load("res://assets/fonts/DejaVuSans.ttf")
	_font_bold = load("res://assets/fonts/DejaVuSerif-Bold.ttf")
	if _font == null:
		_font = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = _font
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# IGNORE while closed: a closed chart must not eat the joystick or the HUD buttons.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.draw.connect(_draw_chart)
	root.gui_input.connect(_on_gui_input)
	# Touch-first: the chart used to close on ESC only, which does not exist on the iPad.
	# 64 px target 24 px in from the top-right corner, above everything the chart draws.
	# The four offsets are literals on purpose: test_touch_ui greps them for the 64 px size.
	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.anchor_left = 1.0
	close_btn.anchor_right = 1.0
	close_btn.offset_left = -88.0
	close_btn.offset_right = -24.0
	close_btn.offset_top = 24.0
	close_btn.offset_bottom = 88.0
	close_btn.focus_mode = Control.FOCUS_NONE
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.16, 0.13, 0.08, 0.96)
	csb.border_color = C_GOLD
	csb.set_border_width_all(1)
	csb.set_corner_radius_all(8)
	for s in ["normal", "hover", "pressed"]:
		close_btn.add_theme_stylebox_override(s, csb)
	close_btn.add_theme_color_override("font_color", C_TEXT)
	close_btn.add_theme_font_size_override("font_size", 22)
	close_btn.pressed.connect(hide_chart)
	add_child(close_btn)

# --------------------------------------------------------------- autoload-free access

## DB and Game are autoloads; a `--script` run does not register them, so they are looked
## up by node path instead of being named in this file (naming them would not compile).
func _db_node() -> Node:
	var r: Node = get_node_or_null("/root/DB")
	return r

func _player() -> Dictionary:
	var g: Node = get_node_or_null("/root/Game")
	if g == null:
		return {}
	var p: Variant = g.get("player")
	if p is Dictionary:
		return p
	return {}

## Hull definition with a built-in fallback, so the chart still draws if the
## database autoload is unavailable.
func _ship_def(def_id: String) -> Dictionary:
	var db: Node = _db_node()
	if db != null and db.has_method("ship"):
		var d: Variant = db.call("ship", def_id)
		if d is Dictionary and not (d as Dictionary).is_empty():
			return d
	return {"tier": 1, "size": {"length": 12.0, "beam": 3.6, "masts": 2}}

func _draw_hull(c: CanvasItem, p: Vector2, heading: float, def_id: String, col: Color, sc: float) -> void:
	var def: Dictionary = _ship_def(def_id)
	var size: Dictionary = def.get("size", {"length": 12.0, "beam": 3.6, "masts": 1})
	var L: float = clampf(float(size.get("length", 12.0)) * sc * 2.0, 5.0, 18.0)
	var B: float = clampf(float(size.get("beam", 3.6)) * sc * 2.0, 1.6, 7.0)
	var masts: int = int(size.get("masts", 1))
	var dir := Vector2(sin(heading), -cos(heading))
	var side := Vector2(-dir.y, dir.x)
	var bow: Vector2 = p + dir * L * 0.5
	var stern: Vector2 = p - dir * L * 0.45
	var q1: Vector2 = p + dir * L * 0.12 + side * B * 0.5
	var q2: Vector2 = p + dir * L * 0.12 - side * B * 0.5
	var q3: Vector2 = p - dir * L * 0.4 + side * B * 0.34
	var q4: Vector2 = p - dir * L * 0.4 - side * B * 0.34
	var pts := PackedVector2Array([bow, q1, q3, stern, q4, q2])
	c.draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.55))
	pts.append(bow)
	c.draw_polyline(pts, col, 1.4)
	# masts read as ticks across the hull, one per mast
	for i in masts:
		var t: float = (float(i) + 1.0) / (float(masts) + 0.6) - 0.42
		var mp: Vector2 = p + dir * (L * t)
		c.draw_line(mp - side * B * 0.42, mp + side * B * 0.42, col.lightened(0.4), 1.0)
	# size badge: number of pips = deck class (1..4) from the tier
	var tier: int = clampi(int(def.get("tier", 0)), 0, 5)
	if L > 6.0:
		c.draw_string(_font, p + dir * (L * 0.5 + 9.0) + Vector2(-3, 4), "%d" % (tier + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(col.r, col.g, col.b, 0.8))

func refresh(p_world, p_pos: Vector2, p_heading: float, p_enemies: Array) -> void:
	world = p_world
	player_pos = p_pos
	player_heading = p_heading
	enemies = p_enemies
	if world != null:
		ports = world.ports()
		routes = world.trade_routes()
	# a course set to a port that has just moved with the ship is re-derived on the next
	# tap; keep the summary but recompute its numbers against the new own position
	if not course_summary.is_empty():
		var wpos := Vector2(float(course_summary["wpos"][0]), float(course_summary["wpos"][1]))
		course_summary = course_summary_for(Vector2.ZERO, wpos, String(course_summary.get("id", "")),
			String(course_summary.get("name", "")), false)
	if root != null:
		root.queue_redraw()

## The chart is modal: it takes the pointer, hides the HUD layer and gets the tutorial
## card out of its way. `show_chart()` is the only way in, so nothing else can leave the
## chart under a card or under a live HUD button.
func show_chart() -> void:
	visible = true
	if root != null:
		root.mouse_filter = Control.MOUSE_FILTER_STOP
		root.queue_redraw()
	_hide_hud()
	_hide_tutorial_card()

func hide_chart() -> void:
	visible = false
	hover = {}
	if root != null:
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.queue_redraw()
	_restore_hud()
	_restore_tutorial_card()

func is_open() -> bool:
	return visible

func set_range(m: float) -> void:
	range_m = clampf(m, 1200.0, 12000.0)
	if root != null:
		root.queue_redraw()

# ------------------------------------------------------------ modal: HUD + tutorial card

## Hand the chart the tutorial card so it can clear it while open. Any node with the
## documented tutorial_screen API works (is_open/state/close/open).
func set_tutorial_card(card) -> void:
	tutorial_card = card

func _card() -> Variant:
	if tutorial_card != null and is_instance_valid(tutorial_card):
		return tutorial_card
	if main != null:
		var c: Variant = main.get("tutorial_screen")
		if c != null and is_instance_valid(c):
			tutorial_card = c
			return c
	return null

func _hud() -> Variant:
	if hud_node != null and is_instance_valid(hud_node):
		return hud_node
	if main != null:
		var h: Variant = main.get("hud")
		if h != null and is_instance_valid(h):
			hud_node = h
			return h
	return null

## Close the card (documented `close()`), keeping the state it published so the chart can
## put the exact same card back when the player closes the chart. If the mission advances
## while the chart is open, main opens the new card and `_process` closes it again.
func _hide_tutorial_card() -> void:
	var card: Variant = _card()
	if card == null or not card.has_method("is_open"):
		return
	if not bool(card.call("is_open")):
		return
	if card.has_method("state"):
		var st: Variant = card.call("state")
		if st is Dictionary:
			_card_state = (st as Dictionary).duplicate(true)
			_card_meter = float(_card_state.get("meter", 0.0))
	_card_was_open = true
	if card.has_method("close"):
		card.call("close")

func _restore_tutorial_card() -> void:
	if not _card_was_open:
		return
	_card_was_open = false
	var card: Variant = _card()
	if card == null or not card.has_method("open"):
		return
	card.call("open", _card_state, _card_meter)

func _hide_hud() -> void:
	var h: Variant = _hud()
	if h == null:
		return
	_hud_was_visible = bool(h.get("visible"))
	h.set("visible", false)

func _restore_hud() -> void:
	var h: Variant = _hud()
	if h == null:
		return
	h.set("visible", _hud_was_visible)

## A card opened by main between two chart frames (a step change) is closed again here,
## and the fresh state is captured for the restore.
func _process(_delta: float) -> void:
	if not visible:
		return
	_hide_tutorial_card()

# ------------------------------------------------------------------------- input

func _on_gui_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventMouseMotion:
		var hit: Dictionary = hit_test((event as InputEventMouseMotion).position)
		hover = hit
		if root != null:
			root.queue_redraw()
		return
	var p := Vector2.INF
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		p = (event as InputEventScreenTouch).position
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			p = mb.position
	if p != Vector2.INF:
		tap_at(p)

## What is under a point: the close button, a port, a contact, the own marker, or nothing.
func hit_test(p: Vector2) -> Dictionary:
	var sz: Vector2 = view_size()
	if close_rect(sz).grow(2.0).has_point(p):
		return {"kind": "close", "id": "close"}
	var L: Dictionary = layout(sz)
	var area: Rect2 = L["area"]
	if not area.grow(6.0).has_point(p):
		return {}
	var best: Dictionary = {}
	var best_d: float = TAP_RADIUS
	for item in L["ports"]:
		var pd: Dictionary = item
		var d: float = p.distance_to(pd["pos"])
		if d <= best_d:
			best_d = d
			best = {"kind": "port", "id": String(pd["id"]), "index": L["ports"].find(pd), "port": pd}
	for e in enemy_points(area):
		var ed: Dictionary = e
		var d2: float = p.distance_to(ed["pos"])
		if d2 <= best_d:
			best_d = d2
			best = {"kind": "enemy", "id": String(ed["id"]), "contact": ed}
	for w in wreck_points(area):
		var wd: Dictionary = w
		var d3: float = p.distance_to(wd["pos"])
		if d3 <= best_d:
			best_d = d3
			best = {"kind": "wreck", "id": String(wd["id"]), "contact": wd}
	var mpos: Vector2 = L["marker"]["pos"]
	if best.is_empty() and p.distance_to(mpos) <= 26.0:
		best = {"kind": "ship", "id": "you"}
	return best

## The one entry point a finger (or a test, or the shot rig) uses. Returns what it did.
func tap_at(p: Vector2) -> Dictionary:
	var hit: Dictionary = hit_test(p)
	if hit.is_empty():
		hover = {}
		if root != null:
			root.queue_redraw()
		return {}
	var kind: String = String(hit.get("kind", ""))
	if kind == "close":
		hide_chart()
		return hit
	if kind == "port":
		hover = {"kind": "port", "id": String(hit.get("id", ""))}
		var pd: Dictionary = hit.get("port", {})
		set_course_to_port(pd)
		if root != null:
			root.queue_redraw()
		return {"kind": "course", "course": course_summary}
	hover = {"kind": kind, "id": String(hit.get("id", ""))}
	if root != null:
		root.queue_redraw()
	return hit

# ----------------------------------------------------------------------- course

func bearing_deg(wpos: Vector2) -> float:
	var d: Vector2 = wpos - player_pos
	if d.length() < 0.001:
		return 0.0
	return fposmod(rad_to_deg(atan2(d.x, -d.y)), 360.0)

func speed_ms() -> float:
	if speed_ms_override > 0.0:
		return speed_ms_override
	var raw: float = ship_speed_ms()
	# A ship at anchor would give an infinite ETA; the row plans at a cruising 2.5 m/s
	# (~4.9 kn) instead, and says so by publishing the speed it used.
	return raw if raw >= 1.0 else DEFAULT_SPEED_MS

## What the ship is doing right now, m/s, with no planning fallback.
func ship_speed_ms() -> float:
	if main != null:
		var sim: Variant = main.get("sim")
		if sim != null:
			var ship: Variant = sim.get("ship")
			if ship is Dictionary:
				return maxf(float((ship as Dictionary).get("speed", 0.0)), 0.0)
	return 0.0

## "8 min" / "1 h 04 min" / "42 s": the ETA a sailor reads off a chart.
func fmt_eta(sec: float) -> String:
	if sec <= 0.0:
		return "--"
	if sec < 60.0:
		return "%d s" % int(round(sec))
	if sec < 3600.0:
		return "%d min" % int(round(sec / 60.0))
	var h: int = int(sec / 3600.0)
	var m: int = int(round((sec - float(h) * 3600.0) / 60.0))
	return "%d h %02d min" % [h, m]

## Pure: the row the chart shows for a port, from a position, a heading and a speed.
## `apply` is false for the recompute in refresh().
func course_summary_for(_unused: Vector2, wpos: Vector2, pid: String, pname: String,
		apply: bool = true) -> Dictionary:
	var dist: float = player_pos.distance_to(wpos)
	var brg: float = bearing_deg(wpos)
	var spd: float = maxf(speed_ms(), 0.4)
	var eta: float = dist / spd
	var out := {
		"id": pid, "name": pname, "wpos": [wpos.x, wpos.y],
		"dist_m": dist, "bearing_deg": brg,
		"bearing": "%s %03d" % [_compass_point(brg), int(round(brg)) % 360],
		"speed_ms": spd, "eta_s": eta, "eta_text": fmt_eta(eta),
	}
	if apply:
		_apply_course_to_game(wpos, brg)
		course_summary = out
	return out

## A tap on a port sets the course. The chart hands the target to the game's own course
## module (set_target + autopilot, exactly what SET does) and to the player dict, so the helm
## and the route preview follow the tap; the summary row is the chart's own record.
func set_course_to_port(port: Dictionary) -> Dictionary:
	var wpos: Vector2 = port.get("wpos", player_pos)
	var pid: String = String(port.get("id", ""))
	var pname: String = String(port.get("name", "port"))
	return course_summary_for(player_pos, wpos, pid, pname, true)

func _apply_course_to_game(wpos: Vector2, brg: float) -> void:
	var pl: Dictionary = _player()
	if not pl.is_empty():
		pl["course_target"] = wpos
		pl["course"] = deg_to_rad(brg)
		pl["course_on"] = true
	if main == null:
		return
	var cm: Variant = main.get("course")
	if cm == null:
		return
	if cm.has_method("set_target"):
		cm.call("set_target", wpos)
	if cm.has_method("set_autopilot"):
		cm.call("set_autopilot", true)


# ------------------------------------------------------------------------- pure layout

func view_size() -> Vector2:
	if root != null and root.size.x > 10.0:
		return root.size
	return Vector2(1280, 800)

## The box the chart may use: 24 px off every edge, and below the HUD top bar. The chart
## hides the HUD while it is open, but the safe box is what the plate is built from, so
## the chart still works if a HUD layer above it (settings, onboarding) starts drawing.
func safe_rect(sz: Vector2) -> Rect2:
	return Rect2(EDGE_MARGIN, SAFE_TOP, maxf(200.0, sz.x - 2.0 * EDGE_MARGIN),
		maxf(200.0, sz.y - SAFE_TOP - EDGE_MARGIN))

## 64 px close button, 28 px in from the top-right corner.
func close_rect(sz: Vector2) -> Rect2:
	return Rect2(sz.x - CLOSE_INSET - CLOSE_SIZE, CLOSE_INSET, CLOSE_SIZE, CLOSE_SIZE)

## Chart plate: starts below the close button, ends above the legend strip.
func chart_area(sz: Vector2) -> Rect2:
	var safe: Rect2 = safe_rect(sz)
	var strip_h: float = clampf(safe.size.y * 0.24, STRIP_MIN, STRIP_MAX)
	var top: float = maxf(safe.position.y + 8.0, PLATE_TOP)
	var h: float = safe.end.y - top - strip_h - STRIP_GAP
	return Rect2(safe.position.x, top, safe.size.x, maxf(120.0, h))

func chart_strip(sz: Vector2) -> Rect2:
	var area: Rect2 = chart_area(sz)
	var safe: Rect2 = safe_rect(sz)
	var y: float = area.end.y + STRIP_GAP
	return Rect2(safe.position.x, y, safe.size.x, maxf(STRIP_MIN * 0.8, safe.end.y - y))

## The HUD rects the chart has to keep clear of, with the flag that says whether the chart
## left them on screen. In game the button/joystick rects come from the HUD itself; the
## top bar, the help button and the minimap are the HUD's own fixed geometry.
func hud_rects(sz: Vector2) -> Array:
	if not hud_rects_override.is_empty():
		return hud_rects_override.duplicate(true)
	var hud_on: bool = false
	var h: Variant = _hud()
	if h != null:
		hud_on = bool(h.get("visible"))
	var out: Array = [
		{"name": "top_bar", "rect": [0.0, 0.0, sz.x, HUD_TOP], "hidden": not hud_on},
		{"name": "help", "rect": [16.0, 62.0, 56.0, 56.0], "hidden": not hud_on},
		{"name": "minimap", "rect": [sz.x - 144.0, 62.0, 132.0, 132.0], "hidden": not hud_on},
	]
	if h != null and h.has_method("touch_rects"):
		var tr: Variant = h.call("touch_rects")
		if tr is Dictionary:
			for k in (tr as Dictionary).keys():
				var r: Variant = (tr as Dictionary)[k]
				if not (r is Array) or (r as Array).size() < 4:
					continue
				var a: Array = r
				out.append({"name": String(k),
					"rect": [float(a[0]), float(a[1]), float(a[2]), float(a[3])],
					"hidden": not hud_on})
	var card: Variant = _card()
	if card != null and card.has_method("state"):
		var cst: Variant = card.call("state")
		if cst is Dictionary and (cst as Dictionary).has("panel_rect"):
			var pr: Array = (cst as Dictionary)["panel_rect"]
			if pr.size() >= 4:
				out.append({"name": "tutorial_card",
					"rect": [float(pr[0]), float(pr[1]), float(pr[2]), float(pr[3])],
					"hidden": not bool(card.call("is_open"))})
	return out

## Names of the HUD rects that would sit on the chart's interactive plate.
func hud_overlap(sz: Vector2 = Vector2.ZERO) -> Array:
	if sz.x < 10.0:
		sz = view_size()
	var plate: Rect2 = chart_area(sz)
	var out: Array = []
	for h in hud_rects(sz):
		var hd: Dictionary = h
		if bool(hd.get("hidden", false)):
			continue
		var r := Rect2(float(hd["rect"][0]), float(hd["rect"][1]), float(hd["rect"][2]), float(hd["rect"][3]))
		if r.intersects(plate):
			out.append(String(hd.get("name", "?")))
	return out


func legend_rect(strip: Rect2) -> Rect2:
	return Rect2(strip.position.x, strip.position.y, minf(720.0, strip.size.x * 0.62), strip.size.y)

func scale_rect(strip: Rect2) -> Rect2:
	var lg: Rect2 = legend_rect(strip)
	return Rect2(lg.end.x + 12.0, strip.position.y, maxf(140.0, strip.end.x - lg.end.x - 12.0), strip.size.y)

## The chart's own vocabulary. Every entry is a label plus the colour it is drawn in;
## state()["legend"] publishes exactly this list, laid out.
func legend_entries() -> Array:
	return [
		{"label": "Harbour", "swatch": C_GOLD, "kind": "dot"},
		{"label": "Naval port", "swatch": C_NAVAL, "kind": "dot"},
		{"label": "Black market", "swatch": C_BLACK, "kind": "dot"},
		{"label": "Trade route", "swatch": C_ROUTE, "kind": "dash"},
		{"label": "Danger band", "swatch": C_DANGER, "kind": "band"},
		{"label": "Your ship + heading", "swatch": C_SHIP, "kind": "tri"},
		{"label": "Enemy sail", "swatch": C_ENEMY, "kind": "tri"},
		{"label": "Wreck / cargo", "swatch": C_WRECK, "kind": "cross"},
	]

func legend_layout(panel: Rect2, cols: int = 2) -> Array:
	var entries: Array = legend_entries()
	var n: int = entries.size()
	var rows: int = maxi(1, int(ceil(float(n) / float(cols))))
	var col_w: float = (panel.size.x - 32.0) / float(cols)
	# the first row starts under the LEGEND title, so the heading never sits on an entry
	var top: float = panel.position.y + 38.0
	var row_h: float = (panel.size.y - 46.0) / float(rows)
	var out: Array = []
	for i in n:
		var e: Dictionary = entries[i]
		var col: int = i % cols
		var row: int = i / cols
		var x: float = panel.position.x + 16.0 + float(col) * col_w
		var y: float = top + float(row) * row_h
		var sw := Rect2(x, y, 13.0, 13.0)
		out.append({
			"label": String(e["label"]), "swatch": e["swatch"], "kind": String(e["kind"]),
			"swatch_rect": [sw.position.x, sw.position.y, sw.size.x, sw.size.y],
			"text": [x + 21.0, y + 11.0],
		})
	return out

func _text_w(s: String, px: int) -> float:
	if _font != null:
		return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	# fallback metric so layout() still works without a font resource (headless)
	return float(s.length()) * float(px) * 0.56

func px_per_m(area: Rect2) -> float:
	return minf(area.size.x, area.size.y) / maxf(range_m, 1.0)

func chart_centre(area: Rect2) -> Vector2:
	return area.position + area.size * 0.5

## Ports inside the plate, nearest first, with their chart position.
func port_points(area: Rect2) -> Array:
	var out: Array = []
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	for p in ports:
		var pd: Dictionary = p
		var wpos: Vector2 = pd.get("pos", Vector2.ZERO)
		var sp: Vector2 = centre + (wpos - player_pos) * sc
		if not area.grow(2.0).has_point(sp):
			continue
		var col: Color = C_GOLD
		var svc: Array = pd.get("services", [])
		if svc.has("black_market"):
			col = C_BLACK
		elif String(pd.get("type", "")) == "naval":
			col = C_NAVAL
		out.append({
			"id": String(pd.get("id", "")), "name": String(pd.get("name", "?")),
			"pos": sp, "wpos": wpos, "colour": col, "dist": player_pos.distance_to(wpos),
			"type": String(pd.get("type", "port")),
		})
	out.sort_custom(func(a, b): return float(a["dist"]) < float(b["dist"]))
	return out

## Greedy label placement: eight candidate offsets per port, nearest port first, first
## free box wins. A label is only dropped when every candidate collides, which is what
## keeps 13 px names readable at 1280x800 instead of overprinting each other.
func place_labels(pts: Array, area: Rect2, max_labels: int = LABEL_MAX) -> Array:
	var out: Array = []
	var boxes: Array = []
	var inner: Rect2 = area.grow(-2.0)
	for item in pts:
		if out.size() >= max_labels:
			break
		var d: Dictionary = item
		var name: String = String(d["name"])
		var sp: Vector2 = d["pos"]
		var tw: float = _text_w(name, FONT_LABEL) + 4.0
		var h: float = LABEL_BOX_H
		var cands: Array = [
			Vector2(9.0, -h * 0.5),
			Vector2(-9.0 - tw, -h * 0.5),
			Vector2(-tw * 0.5, -h - 5.0),
			Vector2(-tw * 0.5, 5.0),
			Vector2(9.0, -h - 3.0),
			Vector2(-9.0 - tw, -h - 3.0),
			Vector2(9.0, 4.0),
			Vector2(-9.0 - tw, 4.0),
		]
		var box := Rect2()
		var found: bool = false
		for off in cands:
			var r := Rect2(sp + (off as Vector2), Vector2(tw, h))
			if not inner.encloses(r):
				continue
			var bad: bool = false
			for b in boxes:
				if r.intersects((b as Rect2).grow(2.0)):
					bad = true
					break
			if bad:
				continue
			box = r
			found = true
			break
		if not found:
			continue
		boxes.append(box)
		out.append({
			"name": name, "id": String(d["id"]), "pos": sp, "colour": d["colour"],
			"rect": [box.position.x, box.position.y, box.size.x, box.size.y],
			"font": FONT_LABEL,
		})
	return out

## Danger cells in chart pixels. With a world they come from its region grid; in the
## headless suite they come from the override seam.
func danger_cells(area: Rect2) -> Array:
	var out: Array = []
	if not danger_cells_override.is_empty():
		for e in danger_cells_override:
			var d: Dictionary = e
			var r: Rect2 = d.get("rect", Rect2())
			out.append({"rect": r, "danger": clampf(float(d.get("danger", 0.5)), 0.0, 1.0)})
		return out
	if world == null:
		return out
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	var b: float = 768.0
	var bci0: int = int(floor((player_pos.x - range_m * 0.5) / b))
	var bcj0: int = int(floor((player_pos.y - range_m * 0.5) / b))
	var bci1: int = int(floor((player_pos.x + range_m * 0.5) / b))
	var bcj1: int = int(floor((player_pos.y + range_m * 0.5) / b))
	for bcj in range(bcj0, bcj1 + 1):
		for bci in range(bci0, bci1 + 1):
			var reg: Dictionary = world.region(bci * b + b * 0.5, bcj * b + b * 0.5)
			var danger: float = float(reg.get("danger", 0.0))
			if danger < DANGER_GATE:
				continue
			var p0: Vector2 = centre + (Vector2(bci * b, bcj * b) - player_pos) * sc
			out.append({"rect": Rect2(p0, Vector2(b * sc, b * sc)), "danger": clampf(danger, 0.0, 1.0)})
	return out

## Cells on one row merge into a single tinted band. That is the whole point of this
## function: the old chart tinted every cell separately with its own border, which read
## as a grid of muddy squares rather than a stretch of bad water.
func merge_bands(cells: Array) -> Array:
	var rows: Dictionary = {}
	for c in cells:
		var d: Dictionary = c
		var r: Rect2 = d["rect"]
		if r.size.x < 1.0:
			continue
		var key: int = int(round(r.position.y * 10.0))
		if not rows.has(key):
			rows[key] = []
		(rows[key] as Array).append(d)
	var out: Array = []
	for key in rows.keys():
		var list: Array = rows[key]
		list.sort_custom(func(a, b): return (a["rect"] as Rect2).position.x < (b["rect"] as Rect2).position.x)
		var run: Dictionary = {}
		for item in list:
			var r: Rect2 = item["rect"]
			if run.is_empty():
				run = {"x0": r.position.x, "x1": r.end.x, "y": r.position.y,
					"h": r.size.y, "sum": float(item["danger"]), "n": 1}
				continue
			if r.position.x <= float(run["x1"]) + 1.0:
				run["x1"] = maxf(float(run["x1"]), r.end.x)
				run["sum"] = float(run["sum"]) + float(item["danger"])
				run["n"] = int(run["n"]) + 1
			else:
				out.append(_band_from_run(run))
				run = {"x0": r.position.x, "x1": r.end.x, "y": r.position.y,
					"h": r.size.y, "sum": float(item["danger"]), "n": 1}
		if not run.is_empty():
			out.append(_band_from_run(run))
	out.sort_custom(func(a, b): return (a["rect"] as Rect2).position.y < (b["rect"] as Rect2).position.y)
	return out

func _band_from_run(run: Dictionary) -> Dictionary:
	var r := Rect2(float(run["x0"]), float(run["y"]), float(run["x1"]) - float(run["x0"]), float(run["h"]))
	var dg: float = float(run["sum"]) / float(maxi(1, int(run["n"])))
	return {"rect": r, "danger": dg, "label": "DANGER %d%%" % int(round(dg * 100.0))}

## Liang–Barsky: the part of a→b that lies inside the plate.
func clip_segment(a: Vector2, b: Vector2, rect: Rect2) -> Array:
	var d: Vector2 = b - a
	var t0: float = 0.0
	var t1: float = 1.0
	for axis in 2:
		var s: float = a.x if axis == 0 else a.y
		var dd: float = d.x if axis == 0 else d.y
		var lo: float = rect.position.x if axis == 0 else rect.position.y
		var hi: float = rect.end.x if axis == 0 else rect.end.y
		if absf(dd) < 0.00001:
			if s < lo or s > hi:
				return []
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
			return []
	return [a + d * t0, a + d * t1]

## Route layer: only routes whose two ends are known ports, clipped to the plate, split
## into the dashes that are actually drawn.
func route_lines(area: Rect2) -> Array:
	var out: Array = []
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	var known: Dictionary = {}
	for p in ports:
		var pd: Dictionary = p
		known[String(pd.get("id", ""))] = pd.get("pos", Vector2.ZERO)
	for r in routes:
		var rd: Dictionary = r
		var from_id: String = String(rd.get("from", ""))
		var to_id: String = String(rd.get("to", ""))
		if not known.has(from_id) or not known.has(to_id):
			continue
		var a: Vector2 = centre + ((known[from_id] as Vector2) - player_pos) * sc
		var b: Vector2 = centre + ((known[to_id] as Vector2) - player_pos) * sc
		var clipped: Array = clip_segment(a, b, area.grow(-1.0))
		if clipped.size() < 2:
			continue
		var seg: Array = clipped_segments(clipped, DASH_PX, GAP_PX)
		if seg.is_empty():
			continue
		var danger_r: float = clampf(float(rd.get("danger", 0.0)), 0.0, 1.0)
		out.append({
			"from": from_id, "to": to_id, "points": clipped, "segments": seg,
			"dash": DASH_PX, "gap": GAP_PX, "danger": danger_r,
			"colour": C_ROUTE.lerp(C_DANGER, danger_r),
		})
	return out

## Split a polyline into dash segments of `dash`/`gap`, measured along the path so the
## rhythm does not restart on every vertex.
func clipped_segments(pts: Array, dash: float, gap: float) -> Array:
	var out: Array = []
	var d: float = maxf(dash, 0.5)
	var g: float = maxf(gap, 0.5)
	var period: float = d + g
	var walked: float = 0.0
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var seg: float = a.distance_to(b)
		if seg < 0.001:
			continue
		var dirv: Vector2 = (b - a) / seg
		var t: float = 0.0
		while t < seg - 0.001:
			var pat: float = fposmod(walked + t, period)
			if pat < d:
				var take: float = minf(d - pat, seg - t)
				# a sub-pixel stub at a clip boundary reads as noise, not as a dash
				if take >= 1.0:
					out.append([a + dirv * t, a + dirv * (t + take)])
				t += take
			else:
				t += minf(period - pat, seg - t)
		walked += seg
	return out

## Metre scale bar: the round distance whose bar lands in 90..190 px at this range.
func scale_bar(area: Rect2, m_range: float) -> Dictionary:
	var sc: float = minf(area.size.x, area.size.y) / maxf(m_range, 1.0)
	var raw_m: float = 150.0 / maxf(sc, 0.00001)
	var m: float = _nice_distance(raw_m)
	var px: float = m * sc
	var label: String = ("%.1f km" % (m / 1000.0)) if m >= 1000.0 else ("%d m" % int(round(m)))
	return {"m": m, "px": px, "label": label, "px_per_m": sc}

func _nice_distance(raw_m: float) -> float:
	if raw_m <= 0.0:
		return 100.0
	var exp: float = floor(log(raw_m) / log(10.0))
	var base: float = pow(10.0, exp)
	var f: float = raw_m / base
	var mult: float = 1.0
	if f >= 5.0:
		mult = 5.0
	elif f >= 2.0:
		mult = 2.0
	return mult * base

## "You are here": a needle that points where the bow points, a heading ring, and the
## published heading line — 2 px wide, 60 px long, running forward from the bow tip.
func marker_geometry(centre: Vector2, heading: float) -> Dictionary:
	var dir := Vector2(sin(heading), -cos(heading))
	var side := Vector2(-dir.y, dir.x)
	var tip: Vector2 = centre + dir * 19.0
	var tail_l: Vector2 = centre - dir * 10.0 + side * 9.0
	var tail_r: Vector2 = centre - dir * 10.0 - side * 9.0
	var notch: Vector2 = centre - dir * 4.0
	var hull := PackedVector2Array([tip, tail_l, notch, tail_r])
	var box := Rect2(centre - Vector2(20.0, 20.0), Vector2(40.0, 40.0))
	var deg: float = fposmod(rad_to_deg(heading), 360.0)
	var line_a: Vector2 = tip
	var line_b: Vector2 = tip + dir * HEADING_LEN
	return {
		"pos": centre, "dir": dir, "tip": tip, "hull": hull, "box": box,
		"heading": heading, "heading_deg": deg,
		"heading_line": [line_a.x, line_a.y, line_b.x, line_b.y],
		"heading_line_w": HEADING_W, "heading_line_len": HEADING_LEN,
		"compass": "%s %03d°" % [_compass_point(deg), int(round(deg)) % 360],
	}

func _compass_point(deg: float) -> String:
	var names: Array = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var idx: int = int(round(fposmod(deg, 360.0) / 45.0)) % 8
	return String(names[idx])

## Contacts on the plate: ships that are not ours, with the payload the label needs.
func enemy_points(area: Rect2) -> Array:
	var out: Array = []
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	for i in enemies.size():
		var ed: Dictionary = enemies[i]
		var wpos: Vector2 = ed.get("pos", Vector2.ZERO)
		var sp: Vector2 = centre + (wpos - player_pos) * sc
		if not area.grow(8.0).has_point(sp):
			continue
		var kind: String = String(ed.get("kind", "sail"))
		var nm: String = String(ed.get("name", ""))
		if nm == "":
			nm = "Naval sail" if bool(ed.get("naval", false)) else ("Pirate sail" if kind == "pirate" else "Sail")
		out.append({
			"id": String(ed.get("id", "e%d" % i)), "name": nm, "kind": kind,
			"pos": sp, "wpos": wpos, "heading": float(ed.get("heading", 0.0)),
			"def_id": String(ed.get("def_id", "sloop")), "naval": bool(ed.get("naval", false)),
		})
	return out

## Wrecks and abandoned cargo: the corpse marker and the active treasure chart both draw
## here, so the two never disagree about where the player's stuff is.
func wreck_points(area: Rect2) -> Array:
	var out: Array = []
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	var list: Array = wrecks_override.duplicate()
	if list.is_empty():
		var pl: Dictionary = _player()
		var corpse: Variant = pl.get("corpse", null)
		if corpse is Dictionary:
			list.append({"pos": (corpse as Dictionary).get("pos", Vector2.ZERO),
				"gold": int((corpse as Dictionary).get("gold", 0)), "name": "wreck", "kind": "wreck"})
		var amap: Variant = pl.get("active_map", null)
		if amap is Dictionary and not bool((amap as Dictionary).get("dug", false)):
			list.append({"pos": (amap as Dictionary).get("pos", Vector2.ZERO),
				"gold": 0, "name": "cargo", "kind": "cargo"})
	for i in list.size():
		var wd: Dictionary = list[i]
		var wpos: Vector2 = wd.get("pos", Vector2.ZERO)
		var sp: Vector2 = centre + (wpos - player_pos) * sc
		if not area.grow(8.0).has_point(sp):
			continue
		var gold: int = int(wd.get("gold", 0))
		var wkind: String = String(wd.get("kind", "wreck"))
		out.append({
			"id": String(wd.get("id", "w%d" % i)), "pos": sp, "wpos": wpos, "kind": wkind,
			"name": String(wd.get("name", wkind)), "gold": gold,
			"text": ("wreck %dg" % gold) if wkind == "wreck" and gold > 0 else wkind,
		})
	return out

## 14 px labels for every marker on the plate. They are computed for all contacts and
## drawn for the one under the finger, so a tap turns a 6 px icon into a name.
func marker_labels(area: Rect2, mk: Dictionary) -> Array:
	var out: Array = []
	var labels: Array = [
		{"kind": "ship", "id": "you", "pos": mk["pos"], "wpos": player_pos,
			"text": "YOU  " + String(mk["compass"]), "tint": Color(0.96, 0.88, 0.55)},
	]
	for e in enemy_points(area):
		var ed: Dictionary = e
		labels.append({"kind": "enemy", "id": String(ed["id"]), "pos": ed["pos"],
			"wpos": ed["wpos"], "text": String(ed["name"]).to_upper(), "tint": C_ENEMY})
	for w in wreck_points(area):
		var wd: Dictionary = w
		labels.append({"kind": "wreck", "id": String(wd["id"]), "pos": wd["pos"],
			"wpos": wd["wpos"], "text": String(wd["text"]).to_upper(), "tint": C_WRECK})
	for item in labels:
		var d: Dictionary = item
		var tw: float = _text_w(String(d["text"]), FONT_MARK) + 12.0
		var h: float = float(FONT_MARK) + 6.0
		var r := Rect2((d["pos"] as Vector2) + Vector2(11.0, -h * 0.5), Vector2(tw, h))
		var inner: Rect2 = area.grow(-2.0)
		if not inner.encloses(r):
			r.position = (inner.end - r.size).clamp(inner.position, inner.end - r.size)
		var shown: bool = hover.get("kind", "") == String(d["kind"]) and hover.get("id", "") == String(d["id"])
		out.append({
			"kind": String(d["kind"]), "id": String(d["id"]), "text": String(d["text"]),
			"font": FONT_MARK, "rect": [r.position.x, r.position.y, r.size.x, r.size.y],
			"shown": shown, "pos": [(d["pos"] as Vector2).x, (d["pos"] as Vector2).y],
			"tint": d["tint"],
		})
	return out

## The row that reports the course the player just set: port name, metres, bearing, ETA.
func summary_rect(area: Rect2) -> Rect2:
	var w: float = minf(520.0, area.size.x - 24.0)
	return Rect2(area.position + Vector2(12.0, area.size.y - 46.0), Vector2(w, 34.0))

## Everything the chart needs, computed once per draw and published by state().
func layout(sz: Vector2 = Vector2.ZERO) -> Dictionary:
	if sz.x < 10.0:
		sz = view_size()
	var area: Rect2 = chart_area(sz)
	var strip: Rect2 = chart_strip(sz)
	var lg: Rect2 = legend_rect(strip)
	var sp: Rect2 = scale_rect(strip)
	var pts: Array = port_points(area)
	var labels: Array = place_labels(pts, area, LABEL_MAX)
	var bands: Array = merge_bands(danger_cells(area))
	var route_out: Array = route_lines(area)
	var marker: Dictionary = marker_geometry(chart_centre(area), player_heading)
	var scale: Dictionary = scale_bar(area, range_m)
	var legend: Array = legend_layout(lg)
	var marks: Array = marker_labels(area, marker)
	var min_font: int = 99
	for l in labels:
		min_font = mini(min_font, int((l as Dictionary)["font"]))
	if labels.is_empty():
		min_font = FONT_LABEL
	return {
		"size": sz, "area": area, "strip": strip, "safe": safe_rect(sz),
		"legend_panel": lg, "scale_panel": sp,
		"legend": legend, "labels": labels, "bands": bands,
		"routes": route_out, "marker": marker, "scale": scale,
		"ports": pts, "font_min": min_font,
		"marker_labels": marks, "summary": summary_rect(area),
	}

## Published for the test bridge and the headless suite. Pass a size to describe a
## viewport other than the current one (the suite checks the 1280x800 target).
func state(sz: Vector2 = Vector2.ZERO) -> Dictionary:
	var L: Dictionary = layout(sz)
	var labels_out: Array = []
	for l in L["labels"]:
		var ld: Dictionary = l
		labels_out.append({
			"name": String(ld["name"]), "rect": ld["rect"], "font": int(ld["font"]),
			"pos": [ld["pos"].x, ld["pos"].y],
		})
	var bands_out: Array = []
	for b in L["bands"]:
		var bd: Dictionary = b
		var r: Rect2 = bd["rect"]
		bands_out.append({
			"rect": [r.position.x, r.position.y, r.size.x, r.size.y],
			"danger": float(bd["danger"]), "label": String(bd["label"]),
		})
	var routes_out: Array = []
	for r in L["routes"]:
		var rd: Dictionary = r
		var segs: Array = []
		for s in rd["segments"]:
			var sa: Array = s
			var a: Vector2 = sa[0]
			var b: Vector2 = sa[1]
			segs.append([a.x, a.y, b.x, b.y])
		routes_out.append({
			"from": String(rd["from"]), "to": String(rd["to"]),
			"segments": segs, "dash": float(rd["dash"]), "gap": float(rd["gap"]),
			"danger": float(rd["danger"]),
		})
	var mk: Dictionary = L["marker"]
	var sc: Dictionary = L["scale"]
	var pts_out: Array = []
	for p in L["ports"]:
		var pd: Dictionary = p
		pts_out.append({"id": String(pd["id"]), "name": String(pd["name"]),
			"pos": [pd["pos"].x, pd["pos"].y],
			"wpos": [pd["wpos"].x, pd["wpos"].y], "dist": float(pd["dist"]),
			"type": String(pd["type"])})
	var marks_out: Array = []
	for m in L["marker_labels"]:
		var md: Dictionary = m
		marks_out.append({"kind": String(md["kind"]), "id": String(md["id"]),
			"text": String(md["text"]), "font": int(md["font"]), "rect": md["rect"],
			"shown": bool(md["shown"]), "pos": md["pos"]})
	var area: Rect2 = L["area"]
	var safe: Rect2 = L["safe"]
	var summ: Rect2 = L["summary"]
	var close_r: Rect2 = close_rect(L["size"])
	var card_info: Dictionary = {"attached": false, "open": false, "hidden": false, "rect": []}
	var card: Variant = _card()
	if card != null and card.has_method("state"):
		var cst: Variant = card.call("state")
		if cst is Dictionary:
			card_info = {
				"attached": true,
				"open": bool(card.call("is_open")),
				"hidden": _card_was_open,
				"rect": (cst as Dictionary).get("panel_rect", []),
			}
	return {
		"open": is_open(),
		"size": [L["size"].x, L["size"].y],
		"area": [area.position.x, area.position.y, area.size.x, area.size.y],
		"safe_rect": [safe.position.x, safe.position.y, safe.size.x, safe.size.y],
		"interactive_rect": [area.position.x, area.position.y, area.size.x, area.size.y],
		"strip": [L["strip"].position.x, L["strip"].position.y, L["strip"].size.x, L["strip"].size.y],
		"close": [close_r.position.x, close_r.position.y, close_r.size.x, close_r.size.y],
		"edge_margin": EDGE_MARGIN,
		"hud_rects": hud_rects(L["size"]),
		"hud_overlap": hud_overlap(L["size"]),
		"modal": {
			"hud_hidden": not _hud_visible_now(),
			"card_hidden": not bool(card_info.get("open", false)) and bool(card_info.get("hidden", false)),
			"card_attached": bool(card_info.get("attached", false)),
			"takes_input": root != null and root.mouse_filter == Control.MOUSE_FILTER_STOP,
		},
		"tutorial_card": card_info,
		"range_m": range_m,
		"legend": L["legend"],
		"labels": labels_out,
		"label_font_min": int(L["font_min"]),
		"bands": bands_out,
		"routes": routes_out,
		"ports": pts_out,
		"marker_labels": marks_out,
		"marker_font_min": FONT_MARK,
		"summary_rect": [summ.position.x, summ.position.y, summ.size.x, summ.size.y],
		"course": course_summary.duplicate(true),
		"hover": hover.duplicate(true),
		"marker": {
			"pos": [mk["pos"].x, mk["pos"].y],
			"heading": float(mk["heading"]),
			"heading_deg": float(mk["heading_deg"]),
			"compass": String(mk["compass"]),
			"tip": [mk["tip"].x, mk["tip"].y],
			"rect": [mk["box"].position.x, mk["box"].position.y, mk["box"].size.x, mk["box"].size.y],
			"heading_line": mk["heading_line"],
			"heading_line_w": float(mk["heading_line_w"]),
			"heading_line_len": float(mk["heading_line_len"]),
		},
		"scale": {
			"m": float(sc["m"]), "px": float(sc["px"]),
			"label": String(sc["label"]), "px_per_m": float(sc["px_per_m"]),
		},
	}

func _hud_visible_now() -> bool:
	var h: Variant = _hud()
	if h == null:
		return true
	return bool(h.get("visible"))


# ------------------------------------------------------------------------- drawing

func _draw_chart() -> void:
	var c: Control = root
	if c == null:
		return
	var L: Dictionary = layout(c.size)
	var sz: Vector2 = L["size"]
	var area: Rect2 = L["area"]
	# Opaque: the old parchment was 96 % alpha, so the top bar and the tutorial card
	# ghosted through the chart and read as if they were on top of it.
	c.draw_rect(Rect2(Vector2.ZERO, sz), C_BACKDROP)
	c.draw_rect(area, Color(0.06, 0.09, 0.10, 1.0))
	_draw_grid(c, area, L["scale"]["px_per_m"])
	if world != null:
		_draw_land(c, area)
	_draw_bands(c, L["bands"])
	_draw_routes(c, L["routes"])
	_draw_ports(c, L["ports"], L["labels"])
	_draw_enemies(c, area, L["scale"]["px_per_m"])
	_draw_marker(c, L["marker"])
	_draw_marker_labels(c, L["marker_labels"])
	_draw_gold(c, area, L["scale"]["px_per_m"])
	_draw_north(c, area)
	c.draw_rect(area, C_GOLD, false, 1.5)
	_draw_course_row(c, L)
	_draw_scale_bar(c, L["scale_panel"], L["scale"])
	_draw_header(c, L)
	_draw_legend(c, L["legend_panel"], L["legend"])

## Faint 100 px graticule: the chart reads as a chart rather than a dark rectangle, and it
## is 12 draw_line calls at any range.
func _draw_grid(c: CanvasItem, area: Rect2, _ppm: float) -> void:
	var step: float = 100.0
	var x: float = area.position.x
	var i: int = 0
	while x < area.end.x:
		var a: float = 0.07 if i % 5 == 0 else 0.035
		c.draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), Color(0.55, 0.68, 0.72, a), 1.0)
		x += step
		i += 1
	var y: float = area.position.y
	i = 0
	while y < area.end.y:
		var a2: float = 0.07 if i % 5 == 0 else 0.035
		c.draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(0.55, 0.68, 0.72, a2), 1.0)
		y += step
		i += 1

## Two passes over every island in view. The shore pass runs first and the land pass
## covers it, so overlapping islands merge into one coastline instead of showing a ring
## around every islet. Shapes are seeded per island, so the coastline is identical on
## every redraw.
func _draw_land(c: CanvasItem, area: Rect2) -> void:
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	var isles: Array = []
	var ci0: int = int(floor((player_pos.x - range_m * 0.5) / 256.0))
	var cj0: int = int(floor((player_pos.y - range_m * 0.5) / 256.0))
	var ci1: int = int(floor((player_pos.x + range_m * 0.5) / 256.0))
	var cj1: int = int(floor((player_pos.y + range_m * 0.5) / 256.0))
	for cj in range(cj0, cj1 + 1):
		for ci in range(ci0, ci1 + 1):
			var feats: Dictionary = world.chunk_features(ci, cj)
			for isl in feats.get("islands", []):
				var r_m: float = float(isl["radius"])
				if r_m < 20.0:
					continue
				var ctr: Vector2 = centre + (isl["center"] - player_pos) * sc
				var r: float = r_m * sc
				if not area.grow(r * 1.2).has_point(ctr):
					continue
				var pts := PackedVector2Array()
				var iseed: int = absi(hash(String(isl.get("id", "isl"))))
				for k in 20:
					var ang: float = TAU * float(k) / 20.0
					var j: float = float((iseed + k * 7919) % 1000) / 1000.0
					pts.append(ctr + Vector2(cos(ang), sin(ang)) * r * (0.98 + 0.14 * j))
				isles.append({"ctr": ctr, "pts": pts})
	for item in isles:
		c.draw_colored_polygon(item["pts"], C_SHORE)
	for item in isles:
		var ctr: Vector2 = item["ctr"]
		var inner := PackedVector2Array()
		for v in item["pts"]:
			inner.append(ctr + (v - ctr) * 0.93)
		c.draw_colored_polygon(inner, C_LAND)

## One tinted band per merged run of dangerous water: a fill that grows with danger, a
## solid upper edge and a label. No per-cell borders — that was the "noise" the contract
## names.
func _draw_bands(c: CanvasItem, bands: Array) -> void:
	for b in bands:
		var bd: Dictionary = b
		var r: Rect2 = bd["rect"]
		var dg: float = float(bd["danger"])
		var a: float = clampf(0.05 + dg * 0.13, 0.0, 0.18)
		c.draw_rect(r, Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, a))
		# a soft top edge and a hard bottom rule: the band reads as a stretch of water
		c.draw_rect(Rect2(r.position, Vector2(r.size.x, 3.0)), Color(0.90, 0.40, 0.28, 0.45))
		c.draw_rect(Rect2(r.position + Vector2(0, r.size.y - 1.0), Vector2(r.size.x, 1.0)),
			Color(0.90, 0.40, 0.28, 0.30))
		c.draw_string(_font, r.position + Vector2(8.0, 17.0), String(bd["label"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, Color(0.92, 0.55, 0.42, 0.95))

func _draw_routes(c: CanvasItem, route_out: Array) -> void:
	for r in route_out:
		var rd: Dictionary = r
		var col: Color = rd["colour"]
		col.a = 0.55
		for s in rd["segments"]:
			var sa: Array = s
			c.draw_line(sa[0], sa[1], col, 1.6, true)
		var pts: Array = rd["points"]
		var a: Vector2 = pts[0]
		var b: Vector2 = pts[pts.size() - 1]
		c.draw_circle(a, 2.4, col)
		c.draw_circle(b, 2.4, col)

func _draw_ports(c: CanvasItem, pts: Array, labels: Array) -> void:
	for p in pts:
		var pd: Dictionary = p
		var sp: Vector2 = pd["pos"]
		var col: Color = pd["colour"]
		c.draw_circle(sp, 4.0, col)
		c.draw_circle(sp, 6.5, Color(col.r, col.g, col.b, 0.35))
	for l in labels:
		var ld: Dictionary = l
		var box := Rect2(ld["rect"][0], ld["rect"][1], ld["rect"][2], ld["rect"][3])
		var col: Color = ld["colour"]
		# a plate behind the name so it stays readable over land, a grid line and a band
		c.draw_rect(box, Color(0.04, 0.07, 0.08, 0.72))
		c.draw_rect(box, Color(col.r, col.g, col.b, 0.30), false, 1.0)
		c.draw_string(_font, box.position + Vector2(2, 12), String(ld["name"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, int(ld["font"]), C_TEXT)

func _draw_enemies(c: CanvasItem, area: Rect2, _sc: float) -> void:
	for e in enemy_points(area):
		var ed: Dictionary = e
		var col2: Color = C_NAVAL if bool(ed.get("naval", false)) else Color(0.78, 0.62, 0.34)
		if String(ed.get("kind", "")) == "pirate":
			col2 = C_ENEMY
		_draw_hull(c, ed["pos"], float(ed.get("heading", 0.0)), String(ed.get("def_id", "sloop")), col2, _sc)

## Own marker: the hull arrow, the 19 px needle and the 60 px heading line (2 px), plus
## the 14 px "YOU N 000°" plate under it.
func _draw_marker(c: CanvasItem, mk: Dictionary) -> void:
	var centre: Vector2 = mk["pos"]
	var dir: Vector2 = mk["dir"]
	var side := Vector2(-dir.y, dir.x)
	# heading ribbon: a soft wedge in front of the bow, 26 px long
	var wedge := PackedVector2Array([
		centre + dir * 15.0,
		centre + dir * 41.0 + side * 11.0,
		centre + dir * 41.0 - side * 11.0,
	])
	c.draw_colored_polygon(wedge, Color(0.95, 0.82, 0.40, 0.18))
	c.draw_arc(centre, 15.0, 0.0, TAU, 28, Color(0.95, 0.82, 0.40, 0.55), 1.5)
	c.draw_colored_polygon(mk["hull"], C_SHIP)
	var outline := PackedVector2Array(mk["hull"])
	outline.append(outline[0])
	c.draw_polyline(outline, C_GOLD, 1.6)
	c.draw_line(centre, mk["tip"], C_GOLD, 1.4)
	# the heading itself, as a line the eye can follow: 2 px wide, 60 px long
	var hl: Array = mk["heading_line"]
	c.draw_line(Vector2(float(hl[0]), float(hl[1])), Vector2(float(hl[2]), float(hl[3])),
		Color(0.98, 0.86, 0.42, 0.9), float(mk["heading_line_w"]))
	# no permanent "YOU" plate here: it collided with the wreck/contact labels around the
	# marker. The 14 px name plate is drawn on hover, and the compass reads in the header.

## The 14 px name plate for whichever marker the finger is on.
func _draw_marker_labels(c: CanvasItem, marks: Array) -> void:
	for m in marks:
		var md: Dictionary = m
		if not bool(md.get("shown", false)):
			continue
		var r := Rect2(float(md["rect"][0]), float(md["rect"][1]), float(md["rect"][2]), float(md["rect"][3]))
		c.draw_rect(r, Color(0.03, 0.05, 0.06, 0.9))
		c.draw_rect(r, Color(0.95, 0.82, 0.40, 0.45), false, 1.0)
		c.draw_string(_font, r.position + Vector2(6, r.size.y - 5.0), String(md["text"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, int(md["font"]), md["tint"])

## The course row: what a tap on a port produced, or the hint that a tap does something.
func _draw_course_row(c: CanvasItem, L: Dictionary) -> void:
	var r: Rect2 = L["summary"]
	c.draw_rect(Rect2(r.position + Vector2(2.0, 2.0), r.size), Color(0, 0, 0, 0.35))
	c.draw_rect(r, Color(0.05, 0.08, 0.09, 0.94))
	c.draw_rect(r, Color(0.85, 0.69, 0.29, 0.55), false, 1.0)
	if course_summary.is_empty():
		c.draw_string(_font, r.position + Vector2(12, 23), "TAP A PORT TO SET A COURSE",
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, Color(0.95, 0.82, 0.40, 0.95))
		return
	var line: String = "%s   ·   %s m   ·   %s   ·   ETA %s" % [
		String(course_summary.get("name", "")),
		_thousands(float(course_summary.get("dist_m", 0.0))),
		String(course_summary.get("bearing", "")),
		String(course_summary.get("eta_text", "")),
	]
	c.draw_string(_font, r.position + Vector2(12, 23), "COURSE", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_GOLD)
	c.draw_string(_font_bold, r.position + Vector2(74, 23), line, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_TEXT)

## 1240 -> "1 240": metres read faster with the thousands split.
func _thousands(v: float) -> String:
	var n: int = int(round(v))
	var s: String = str(absi(n))
	var out: String = ""
	var count: int = 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = " " + out
	return ("-" if n < 0 else "") + out


func _draw_gold(c: CanvasItem, area: Rect2, _sc: float) -> void:
	# treasure chart = ringed X, wreck = crossed sticks, both 14 px labelled
	for w in wreck_points(area):
		var wd: Dictionary = w
		var wp: Vector2 = wd["pos"]
		if String(wd.get("kind", "wreck")) == "cargo":
			var pr: float = 9.0
			c.draw_arc(wp, pr, 0.0, TAU, 20, Color(0.95, 0.8, 0.3), 2.0)
			c.draw_line(wp + Vector2(-pr - 4, 0), wp + Vector2(pr + 4, 0), Color(0.95, 0.8, 0.3), 1.5)
			c.draw_line(wp + Vector2(0, -pr - 4), wp + Vector2(0, pr + 4), Color(0.95, 0.8, 0.3), 1.5)
			c.draw_string(_font, wp + Vector2(13, 5), "X  %dm" % int(player_pos.distance_to(wd["wpos"])),
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_MARK, Color(0.95, 0.85, 0.5))
		else:
			c.draw_line(wp + Vector2(-6, -6), wp + Vector2(6, 6), C_WRECK, 2.5)
			c.draw_line(wp + Vector2(6, -6), wp + Vector2(-6, 6), C_WRECK, 2.5)
			c.draw_string(_font, wp + Vector2(10, 5), String(wd["text"]),
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_MARK, Color(0.85, 0.6, 0.45))

## A metre bar: ticks at both ends and at the middle, the distance written above it.
func _draw_scale_bar(c: CanvasItem, panel: Rect2, sc: Dictionary) -> void:
	c.draw_rect(panel, Color(0.05, 0.08, 0.09, 0.9))
	c.draw_rect(panel, Color(0.85, 0.69, 0.29, 0.35), false, 1.0)
	c.draw_string(_font_bold, panel.position + Vector2(16, 26), "SCALE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_GOLD)
	var px: float = float(sc["px"])
	var bar_y: float = panel.position.y + 66.0
	var x0: float = panel.position.x + 16.0
	var x1: float = x0 + px
	c.draw_rect(Rect2(x0, bar_y - 4.0, px, 4.0), Color(0.90, 0.88, 0.80, 0.85))
	for t in [0.0, 0.5, 1.0]:
		var tx: float = lerpf(x0, x1, float(t))
		c.draw_line(Vector2(tx, bar_y - 10.0), Vector2(tx, bar_y + 2.0), Color(0.90, 0.88, 0.80, 0.85), 1.5)
	c.draw_string(_font, Vector2(x0, bar_y + 22.0), String(sc["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_TEXT)
	c.draw_string(_font, Vector2(panel.position.x + 16, panel.position.y + 106), "%d m across the plate" % int(round(range_m)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, C_MUTED)

func _draw_north(c: CanvasItem, area: Rect2) -> void:
	var p := Vector2(area.end.x - 34.0, area.position.y + 34.0)
	c.draw_circle(p, 15.0, Color(0.06, 0.14, 0.19, 0.65))
	c.draw_arc(p, 15.0, 0.0, TAU, 24, Color(0.55, 0.68, 0.72, 0.45), 1.0)
	c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -11), p + Vector2(5, 5), p + Vector2(0, 1), p + Vector2(-5, 5)]), C_TEXT)
	c.draw_string(_font, p + Vector2(-4, 26), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, C_MUTED)

func _draw_header(c: CanvasItem, L: Dictionary) -> void:
	var area: Rect2 = L["area"]
	var sz: Vector2 = L["size"]
	var region: String = "Open Sea"
	if world != null:
		region = String(world.region(player_pos.x, player_pos.y).get("name", "Open Sea"))
	# the header band sits between the HUD top bar (56) and the plate (96)
	var base: float = area.position.y - 12.0
	c.draw_string(_font_bold, Vector2(area.position.x, base), "CHART", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_GOLD)
	var sub: String = "%s   ·   %0.0f m across   ·   YOU %s" % [region, range_m, String(L["marker"]["compass"])]
	c.draw_string(_font, Vector2(area.position.x + 100, base - 2), sub,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, C_MUTED)
	# stops left of the 64 px close button (which ends 28 px in from the right edge)
	var hint_w: float = 190.0
	var hint_x: float = sz.x - CLOSE_INSET - CLOSE_SIZE - hint_w - 12.0
	c.draw_string(_font, Vector2(hint_x, base - 2), "M / ESC to close", HORIZONTAL_ALIGNMENT_RIGHT,
		hint_w, 13, C_MUTED)

func _draw_legend(c: CanvasItem, panel: Rect2, legend: Array) -> void:
	c.draw_rect(panel, Color(0.05, 0.08, 0.09, 0.9))
	c.draw_rect(panel, Color(0.85, 0.69, 0.29, 0.35), false, 1.0)
	c.draw_string(_font_bold, panel.position + Vector2(16, 20), "LEGEND", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_GOLD)
	for e in legend:
		var ed: Dictionary = e
		var sr := Rect2(ed["swatch_rect"][0], ed["swatch_rect"][1], ed["swatch_rect"][2], ed["swatch_rect"][3])
		var col: Color = ed["swatch"]
		match String(ed["kind"]):
			"dot":
				c.draw_circle(sr.position + Vector2(6.5, 6.5), 4.0, col)
				c.draw_circle(sr.position + Vector2(6.5, 6.5), 6.5, Color(col.r, col.g, col.b, 0.35))
			"dash":
				var y: float = sr.position.y + 6.5
				c.draw_line(Vector2(sr.position.x, y), Vector2(sr.position.x + 11.0, y), col, 2.0, true)
			"band":
				c.draw_rect(sr, Color(col.r, col.g, col.b, 0.22))
				c.draw_rect(Rect2(sr.position, Vector2(sr.size.x, 2.0)), Color(0.90, 0.40, 0.28, 0.8))
			"tri":
				c.draw_colored_polygon(PackedVector2Array([
					sr.position + Vector2(6.5, 0.5), sr.position + Vector2(12.5, 12.5),
					sr.position + Vector2(0.5, 12.5)]), col)
			"cross":
				c.draw_line(sr.position + Vector2(1, 1), sr.position + Vector2(12, 12), col, 2.0)
				c.draw_line(sr.position + Vector2(12, 1), sr.position + Vector2(1, 12), col, 2.0)
		var tp: Array = ed["text"]
		c.draw_string(_font, Vector2(tp[0], tp[1]), String(ed["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_TEXT)
