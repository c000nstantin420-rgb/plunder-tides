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
## Art pass 2 (after a vision review called the map "an eyesore" of Cheerios circles):
##   * ORGANIC COASTS  `island_ring` is a fixed-seed sum of 3-4 angular harmonics
##     (k 2..5, amplitude 0.12..0.22 r, 28..40 vertices, normalised on the polygon's own
##     vertices) instead of a jittered circle. The land is filled back to front as a
##     union, and `_coast_runs` drops every edge whose midpoint lies inside a neighbour
##     island, so overlapping islands share one outer coastline. The shoal band is the
##     same harmonic outline scaled, one per island.
##   * DECLUTTER       labels are dropped unless they keep an 8 px gap from every other
##     chip, clear the plate furniture (rose, zoom stack, legend, scale) and miss every
##     trade route; the plate carries at most one name per 90 px of width. What was
##     placed and why the rest was dropped is published in `state()["label_stats"]`.
##   * PARCHMENT       legend, scale, prompt banner and the top strip are chips: C_PARCH
##     or C_CREAM fill, 1 px ink rule, luma >= 0.55 — no stark-black box on the chart.
##     The top strip keeps its 14 px labels.
##   * ROUTES          trade routes are painted before the labels, mixed back toward the
##     paper so their contrast is exactly 60 % of the full route ink, and every label
##     sits on a 1.5 px parchment halo.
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

## --- palette: a LIGHT parchment plate with dark ink on it ---------------------------
## The first pass had this backwards: a near-black plate with pale ink. That reads as a
## screen, not as a chart, and every "depth wash" had to fight the ink it carried. The
## plate is now paper (luminance ~0.83) and everything drawn on it is ink (luminance
## 0.13..0.45). `tests/test_chart.gd` measures those luminances, not the intent.
const C_PARCH := Color(0.878, 0.827, 0.706, 1.0)      # the plate
const C_PARCH_DEEP := Color(0.796, 0.737, 0.604)      # wash shadow / mottle low
const C_PARCH_HI := Color(0.945, 0.914, 0.812)        # wash highlight
const C_WATER := Color(0.843, 0.855, 0.784)           # open-sea wash on the plate
const C_LAND := Color(0.749, 0.698, 0.529)            # land fill (ochre wash)
const C_SHORE := Color(0.616, 0.545, 0.376)           # shoal ring / beach band
const C_INK := Color(0.157, 0.133, 0.102)             # outline ink
const C_GOLD := Color(0.545, 0.396, 0.145)            # brass ink: accent, still dark
const C_TEXT := Color(0.145, 0.122, 0.094)            # body ink on the plate
const C_MUTED := Color(0.376, 0.318, 0.239)           # secondary ink
const C_DANGER := Color(0.502, 0.184, 0.153)          # red ink
const C_ROUTE := Color(0.380, 0.290, 0.196)           # route dashes
const C_SHIP := Color(0.110, 0.098, 0.078)            # own marker hull
const C_NAVAL := Color(0.180, 0.239, 0.400)           # navy ink
const C_BLACK := Color(0.365, 0.180, 0.400)           # black-market violet ink
const C_ENEMY := Color(0.549, 0.176, 0.145)           # pirate ink
const C_WRECK := Color(0.451, 0.286, 0.145)           # wreck ink
const C_CREAM := Color(0.960, 0.933, 0.855)           # light ink, for dark bands only
const C_SCRIM := Color(0.05, 0.04, 0.03, 0.35)
## Opaque backdrop: the desk the chart lies on. Still dark, and still opaque — a
## translucent modal showed the HUD through it.
const C_BACKDROP := Color(0.055, 0.047, 0.039, 1.0)

## Port labels are 13 px: 12 px was the old size and it read as noise at 1280x800.
const FONT_LABEL := 13
const FONT_TINY := 12
## Marker labels (ship, enemy, wreck) are one step bigger: at 12 px the contact names
## read as chips, at 14 they read as names.
const FONT_MARK := 14
const LABEL_BOX_H := 16.0
const LABEL_MAX := 14
## Art pass 2: names stop being wallpaper. Two chips keep 8 px of paper between them, a
## plate carries at most one name per 90 px of width, and every chip sits on a 1.5 px
## parchment halo so a route dash never runs through the lettering.
const LABEL_GAP := 8.0
const LABEL_SPACING_PX := 90.0
const LABEL_HALO_PX := 1.5
const LABEL_CANDIDATES := 16
const DASH_PX := 7.0
const GAP_PX := 5.0
const DANGER_GATE := 0.30
## Routes: the same ink as before, mixed back toward the paper until its contrast against
## the plate is 60 % of the full route ink's. Under the labels, not through them.
const ROUTE_CONTRAST := 0.60
const ROUTE_W := 1.4
const ROUTE_ALPHA := 1.0
## Parchment furniture: legend, scale, prompt banner and the top strip are chips on the
## paper, never a dark plate. 1 px ink rule, fill luminance >= 0.55 measured by the suite.
const CHIP_BORDER_PX := 1.0
const HEADER_FONT := 24
const HEADER_SUB_FONT := 14
const HEADER_HINT_FONT := 13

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

## --- zoom + pan -------------------------------------------------------------------
## The chart is a sheet of paper you can lean over, not a fixed picture. Zoom is
## multiplicative in 1.25 steps and anchored on the finger, so the metre under the
## pointer stays under the pointer. Zoom 1 is the whole sheet: every wave-11/12
## position assertion still holds because at 1.0 the mapping is the old one exactly.
const ZOOM_MIN := 1.0
const ZOOM_MAX := 4.0
const ZOOM_STEP := 1.25
## A one-finger drag is a tap until the accumulated PATH (not the straight line) passes
## this; a straight-line test lets a wobbly tap turn into a pan, which killed every
## tap-a-port course set.
const PAN_DEAD := 16.0
## Double tap: within 380 ms and 40 px of the previous tap.
const DOUBLE_TAP_MS := 380
const DOUBLE_TAP_PX := 40.0
## The +/- buttons: 56 px square is the thumb floor, drawn and hit-tested BEFORE ports
## so a button never loses to a port dot underneath it.
const ZOOM_BTN := 56.0
const ZOOM_BTN_GAP := 8.0
const ZOOM_BTN_INSET := 12.0

## --- chart furniture ---------------------------------------------------------------
## A 24 px graticule reads as a chart at any zoom and costs ~70 lines, not a texture.
const GRAT_PX := 24.0
## Coast: 2 px stroke plus a 1 px inner highlight, so the shore is a drawn line and not
## a filled polygon edge.
const COAST_PX := 2.0
const COAST_HI_PX := 1.0
## The 16-spoke rose sits in the top-left corner of the plate, and the 16 rhumb rays run
## from it across the sheet.
const ROSE_R := 40.0
const ROSE_SPOKES := 16
const RAY_DASH := 9.0
const RAY_GAP := 17.0
## 45° hatching for the danger bands.
const HATCH_PX := 14.0
const HATCH_ANGLE := 45.0
## Baked once: grain, vignette and the parchment mottle. Never per frame.
const GRAIN_PX := 160
const GRAIN_SPECKS := 1700
const VIGNETTE_PX := 96
const MOTTLE_PX := 64
## Shoal contours, in metres of island height, inverted from the world's own height
## model. A depth IMAGE over 150 islands costs 90 us/texel; four analytic rings cost
## one bisection per island and are exact.
const SHOAL_CONTOURS := [3.0, 6.0, 12.0, 18.0]
## world_gen's floor at its lowest: SEA_FLOOR_MEAN - SEA_FLOOR_AMP * 0.5.
const MODEL_BASE := -23.5
## Organic coasts: 28..40 vertices per island, radius perturbed by a fixed-seed sum of
## 3-4 angular harmonics (k in COAST_HARM_K) at 0.12..0.22 of the island radius. The old
## 22-gon with per-vertex jitter still read as a circle because the jitter was white noise
## around a mean radius; a harmonic sum has real bays and headlands.
const COAST_PTS_MIN := 28
const COAST_PTS_MAX := 40
const COAST_HARM_K := [2, 3, 4, 5]
const COAST_AMP_MIN := 0.12
const COAST_AMP_MAX := 0.22
const ISL_SEG := COAST_PTS_MIN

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

## --- zoom / pan state -------------------------------------------------------------
## `chart_origin` is the metre the sheet is centred on: the ship, frozen when the chart
## opens. `view_centre` is where the player has pushed the sheet, in world metres.
var zoom: float = 1.0
var chart_origin: Vector2 = Vector2.ZERO
var _origin_pinned: bool = false
var view_centre: Vector2 = Vector2.ZERO
var _view_pinned: bool = false
## One finger: a drag is a tap until the accumulated path leaves the 16 px dead zone.
var _drag_active: bool = false
var _drag_travel: float = 0.0
var _drag_last: Vector2 = Vector2.ZERO
var _drag_start: Vector2 = Vector2.ZERO
var _drag_prev: Vector2 = Vector2.ZERO
var _panned: bool = false
## Two fingers: pinch about the midpoint.
var _fingers: Dictionary = {}
var _pinch_dist: float = 0.0
## Double tap.
var _last_tap_ms: int = -100000
var _last_tap_p: Vector2 = Vector2(-99999, -99999)
var _taps_seen: int = 0
## Baked textures + their cost, published for the rig and the suite.
var bake_ms: Dictionary = {}
var _grain: ImageTexture
var _vignette: ImageTexture
var _mottle: ImageTexture
var _bake_stats: Dictionary = {}
## Chart open time: show_chart() to the first frame that actually drew the sheet.
var open_ms: float = -1.0
var _open_t0: int = -1
## Caches. The island list is keyed by the view rectangle, and only the newest entry is
## kept: one sheet, one list, no growth over a session.
var _land_cache: Dictionary = {}
var _shoal_cache: Dictionary = {}
## Per-island angular harmonics, keyed by seed: built once, reused by fill, shoal and
## highlight so the three outlines are literally the same curve.
var _coast_cache: Dictionary = {}
## What the last place_labels() call did: placed / dropped / capacity / candidates.
var label_report: Dictionary = {}
## The route ink solved once per colour: 150 routes over two or three colours used to
## pay for 150 bisections.
var _route_ink_cache: Dictionary = {}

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
	close_btn.add_theme_color_override("font_color", C_CREAM)
	close_btn.add_theme_font_size_override("font_size", 22)
	close_btn.pressed.connect(hide_chart)
	add_child(close_btn)
	# Three textures, baked once. Nothing here depends on the world, so the chart can be
	# opened on a world-less screen (the suite) and still pay the same one-off cost.
	_bake_textures()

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
	# The sheet is centred on the ship. Pinning it here (not in the draw) means the
	# chart does not slide under the finger while it is open and the ship sails on.
	chart_origin = p_pos
	_origin_pinned = true
	_view_pinned = false
	view_centre = p_pos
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
	# Every open starts on the whole sheet: the zoom is a reading aid, not a place to
	# leave the chart for the next time. The timer under it is the "chart open time"
	# the shot rig prints — show_chart() to the first frame that drew the sheet.
	_open_t0 = Time.get_ticks_usec()
	open_ms = -1.0
	_open_sheet_reset()
	if root != null:
		root.mouse_filter = Control.MOUSE_FILTER_STOP
		root.queue_redraw()
	_hide_hud()
	_hide_tutorial_card()

## Back to the sheet: zoom 1, view centred on the origin, gesture state cleared.
func _open_sheet_reset() -> void:
	zoom = ZOOM_MIN
	_view_pinned = false
	view_centre = origin()
	_fingers.clear()
	_pinch_dist = 0.0
	_drag_active = false
	_drag_travel = 0.0
	_panned = false
	_last_tap_ms = -100000
	_taps_seen = 0

func hide_chart() -> void:
	visible = false
	hover = {}
	_open_t0 = -1
	if root != null:
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.queue_redraw()
	_restore_hud()
	_restore_tutorial_card()

func is_open() -> bool:
	return visible

func set_range(m: float) -> void:
	range_m = clampf(m, 1200.0, 12000.0)
	_land_cache = {}
	if root != null:
		root.queue_redraw()

# --------------------------------------------------------------- sheet + view transform

## The metre the sheet is centred on. Until a world pins it (refresh()), it follows the
## ship, which is what keeps a test that only sets `player_pos` honest.
func origin() -> Vector2:
	if _origin_pinned:
		return chart_origin
	return player_pos

## Pixels per metre of the whole sheet (zoom 1). Exactly the wave-11 formula.
func base_ppm(area: Rect2) -> float:
	return minf(area.size.x, area.size.y) / maxf(range_m, 1.0)

## Pixels per metre on screen right now, zoom included.
func px_per_m(area: Rect2) -> float:
	return base_ppm(area) * clampf(zoom, ZOOM_MIN, ZOOM_MAX)

## The sheet in world metres: exactly what the plate shows at zoom 1, so the paper has
## the plate's shape and no corner of the canvas is wasted or letterboxed.
func sheet_size_m(area: Rect2) -> Vector2:
	return area.size / maxf(base_ppm(area), 0.000001)

## The sheet as a world rect, centred on the origin.
func sheet_rect(area: Rect2) -> Rect2:
	var m: Vector2 = sheet_size_m(area)
	return Rect2(origin() - m * 0.5, m)

## What the view shows right now, in world metres.
func view_size_m(area: Rect2) -> Vector2:
	return sheet_size_m(area) / clampf(zoom, ZOOM_MIN, ZOOM_MAX)

func plate_centre(area: Rect2) -> Vector2:
	return area.position + area.size * 0.5

## Keep the view rect inside the sheet. At zoom 1 the interval collapses to a single
## point, which is precisely why every wave-11 position assertion still passes: the
## view IS the sheet and the mapping is the old one.
func clamp_centre(c: Vector2, area: Rect2) -> Vector2:
	var sh: Rect2 = sheet_rect(area)
	var half: Vector2 = view_size_m(area) * 0.5
	var lo: Vector2 = sh.position + half
	var hi: Vector2 = sh.end - half
	return Vector2(clampf(c.x, minf(lo.x, hi.x), maxf(lo.x, hi.x)),
		clampf(c.y, minf(lo.y, hi.y), maxf(lo.y, hi.y)))

func centre_now() -> Vector2:
	return view_centre if _view_pinned else origin()

func centre_clamped(area: Rect2) -> Vector2:
	return clamp_centre(centre_now(), area)

## The world rect the plate shows. Published as `state()["view"]`.
func view_rect_world(area: Rect2) -> Rect2:
	var v: Vector2 = view_size_m(area)
	var c: Vector2 = centre_clamped(area)
	return Rect2(c - v * 0.5, v)

## The same rect in screen pixels. At zoom 1 it is the plate itself.
func view_rect_px(area: Rect2) -> Rect2:
	return Rect2(plate_centre(area) - area.size * 0.5, area.size)

## World metres -> screen pixels.
func w2s(w: Vector2, area: Rect2) -> Vector2:
	return plate_centre(area) + (w - centre_clamped(area)) * px_per_m(area)

## Screen pixels -> world metres.
func s2w(p: Vector2, area: Rect2) -> Vector2:
	return centre_clamped(area) + (p - plate_centre(area)) / maxf(px_per_m(area), 0.000001)

## --- zoom levels -------------------------------------------------------------------

## 1.0, 1.25, 1.5625 ... 4.0: the same levels the wheel, the buttons and a pinch all
## snap to, so a pinch cannot leave the chart on a zoom no button can name.
func zoom_levels() -> Array:
	var out: Array = []
	var z: float = ZOOM_MIN
	while z < ZOOM_MAX - 0.0005:
		out.append(snappedf(z, 0.0001))
		z *= ZOOM_STEP
	out.append(ZOOM_MAX)
	return out

## The next level in the grid, without moving anything.
func next_level(dir: int) -> float:
	var lv: Array = zoom_levels()
	if dir > 0:
		for z in lv:
			if float(z) > zoom + 0.0005:
				return float(z)
		return ZOOM_MAX
	var i: int = lv.size() - 1
	while i >= 0:
		if float(lv[i]) < zoom - 0.0005:
			return float(lv[i])
		i -= 1
	return ZOOM_MIN

## Absolute zoom, clamped and snapped at the ends. Stepping back to 1.0 unpins the view
## so the sheet follows the ship again instead of staying where it was panned.
func set_zoom(z: float) -> float:
	var nz: float = clampf(z, ZOOM_MIN, ZOOM_MAX)
	if nz >= ZOOM_MAX - 0.0005:
		nz = ZOOM_MAX
	elif nz <= ZOOM_MIN + 0.0005:
		nz = ZOOM_MIN
	zoom = nz
	if zoom <= ZOOM_MIN + 0.0005:
		_view_pinned = false
		view_centre = origin()
	if root != null:
		root.queue_redraw()
	return zoom

## Zoom about a screen point. The metre under the pointer stays under the pointer, which
## is the whole reason the anchor is the finger and not the plate centre. Clamping wins
## at the sheet edge — there is no honest alternative there, and the point under the
## finger is only lost when the sheet would otherwise have run off its own edge.
func zoom_at(p: Vector2, factor: float, area: Rect2 = Rect2()) -> float:
	var a: Rect2 = area if area.size.x > 1.0 else chart_area(view_size())
	var under: Vector2 = s2w(p, a)
	set_zoom(zoom * factor)
	if zoom <= ZOOM_MIN + 0.0005:
		return zoom
	_view_pinned = true
	view_centre = under - (p - plate_centre(a)) / maxf(px_per_m(a), 0.000001)
	view_centre = clamp_centre(view_centre, a)
	if root != null:
		root.queue_redraw()
	return zoom

## One 1.25 step, anchored on `at` (the pointer for the wheel, the plate centre for the
## +/- buttons).
func zoom_step(dir: int, at: Vector2 = Vector2.INF, area: Rect2 = Rect2()) -> float:
	var a: Rect2 = area if area.size.x > 1.0 else chart_area(view_size())
	var anchor: Vector2 = plate_centre(a) if at == Vector2.INF else at
	var target: float = next_level(dir)
	if absf(target - zoom) < 0.0005:
		return zoom
	return zoom_at(anchor, target / zoom, a)

## Double tap / reopen: whole sheet, centred on the ship.
func reset_view() -> float:
	set_zoom(ZOOM_MIN)
	_view_pinned = false
	view_centre = origin()
	_drag_active = false
	_drag_travel = 0.0
	_panned = false
	_last_tap_ms = -100000
	if root != null:
		root.queue_redraw()
	return zoom

## Drag the sheet by a screen delta. Pixels, not metres: the caller has a finger.
func pan_by(dpx: Vector2, area: Rect2 = Rect2()) -> Vector2:
	var a: Rect2 = area if area.size.x > 1.0 else chart_area(view_size())
	view_centre -= dpx / maxf(px_per_m(a), 0.000001)
	_view_pinned = true
	view_centre = clamp_centre(view_centre, a)
	if root != null:
		root.queue_redraw()
	return view_centre

# -------------------------------------------------------------------------- gestures

func begin_drag(p: Vector2) -> void:
	_drag_active = true
	_drag_travel = 0.0
	_drag_last = p
	_drag_start = p
	_drag_prev = p
	_panned = false

## Accumulated PATH, not displacement: a finger that wobbles left and right has
## travelled the sum, while a straight short drag is still a tap. Until the path passes
## `PAN_DEAD` nothing moves at all, so a tap that lands on a port still sets a course.
func drag_to(p: Vector2, area: Rect2 = Rect2()) -> bool:
	if not _drag_active:
		return false
	var a: Rect2 = area if area.size.x > 1.0 else chart_area(view_size())
	_drag_travel += p.distance_to(_drag_last)
	_drag_last = p
	if not _panned:
		if _drag_travel < PAN_DEAD:
			return false
		# arm the pan and drop the 16 px that armed it, or the sheet jumps by the dead
		# zone on the first frame a pan starts
		_panned = true
		_drag_prev = p
		return true
	var d: Vector2 = p - _drag_prev
	_drag_prev = p
	if d.length() > 0.001:
		pan_by(d, a)
	return true

## Release. A drag that never left the dead zone IS a tap, which is the only way the
## dead zone can coexist with tap-a-port.
func end_drag() -> Dictionary:
	if not _drag_active:
		return {}
	_drag_active = false
	if _panned:
		_panned = false
		return {"kind": "pan", "travel_px": _drag_travel}
	var out: Dictionary = press_at(_drag_start)
	return {"kind": "tap", "travel_px": _drag_travel, "result": out}

## One finger, one entry point, with the double tap on top. `t_ms` exists so a test can
## space two taps by a number instead of by sleeping.
func press_at(p: Vector2, t_ms: int = -1) -> Dictionary:
	var now: int = t_ms if t_ms >= 0 else Time.get_ticks_msec()
	_taps_seen += 1
	var is_double: bool = (now - _last_tap_ms) <= DOUBLE_TAP_MS \
		and p.distance_to(_last_tap_p) <= DOUBLE_TAP_PX
	_last_tap_ms = now
	_last_tap_p = p
	if is_double and zoom > ZOOM_MIN + 0.0005:
		reset_view()
		return {"kind": "reset", "zoom": zoom}
	return tap_at(p)

## Two fingers. The factor is the finger separation ratio, applied about the midpoint.
func pinch_at(mid: Vector2, d0: float, d1: float, area: Rect2 = Rect2()) -> float:
	if d0 < 1.0 or d1 < 1.0:
		return zoom
	return zoom_at(mid, d1 / d0, area)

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
	var area: Rect2 = chart_area(view_size())
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _drag_active:
			drag_to(mm.position, area)
		else:
			hover = hit_test(mm.position)
			if root != null:
				root.queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT and _drag_active:
				end_drag()
			return
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				# the wheel is a step, anchored on the pointer
				zoom_at(mb.position, ZOOM_STEP, area)
				_last_tap_ms = -100000
			MOUSE_BUTTON_WHEEL_DOWN:
				zoom_at(mb.position, 1.0 / ZOOM_STEP, area)
				_last_tap_ms = -100000
			MOUSE_BUTTON_LEFT:
				begin_drag(mb.position)
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_fingers[st.index] = st.position
			if _fingers.size() >= 2:
				# two fingers: pinch, and never let the release below become a tap
				_drag_active = false
				_panned = false
				_pinch_dist = _finger_span()
			elif _fingers.size() == 1:
				begin_drag(st.position)
		else:
			_fingers.erase(st.index)
			if _fingers.size() < 2:
				_pinch_dist = 0.0
			if _fingers.is_empty():
				end_drag()
		return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if _fingers.has(sd.index):
			_fingers[sd.index] = sd.position
		if _fingers.size() >= 2:
			var span: float = _finger_span()
			if _pinch_dist > 1.0 and span > 1.0 and absf(span - _pinch_dist) > 0.5:
				pinch_at(_finger_mid(), _pinch_dist, span, area)
			_pinch_dist = span
			return
		drag_to(sd.position, area)
		return

func _finger_span() -> float:
	var keys: Array = _fingers.keys()
	if keys.size() < 2:
		return 0.0
	return (_fingers[keys[0]] as Vector2).distance_to(_fingers[keys[1]] as Vector2)

func _finger_mid() -> Vector2:
	var keys: Array = _fingers.keys()
	if keys.size() < 2:
		return Vector2.ZERO
	return ((_fingers[keys[0]] as Vector2) + (_fingers[keys[1]] as Vector2)) * 0.5

## What is under a point: the close button, a zoom button, a port, a contact, the own
## marker, or nothing. Buttons are tested BEFORE ports on purpose: a 56 px control that
## loses to an 8 px dot under it is a control the player cannot press.
func hit_test(p: Vector2) -> Dictionary:
	var sz: Vector2 = view_size()
	if close_rect(sz).grow(2.0).has_point(p):
		return {"kind": "close", "id": "close"}
	var L: Dictionary = layout(sz)
	var area: Rect2 = L["area"]
	for b in zoom_buttons(area):
		var bd: Dictionary = b
		var br := Rect2(bd["rect"][0], bd["rect"][1], bd["rect"][2], bd["rect"][3])
		if br.grow(2.0).has_point(p):
			return {"kind": "zoom", "id": String(bd["id"]), "rect": bd["rect"]}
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
	if kind == "zoom":
		var id: String = String(hit.get("id", ""))
		var z: float = zoom_step(-1 if id == "zoom_out" else 1, p)
		hover = {"kind": "zoom", "id": id}
		if root != null:
			root.queue_redraw()
		return {"kind": "zoom", "id": id, "zoom": z, "label": zoom_label()}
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

## "×1.00" / "×2.50": the readout under the +/- stack, so the zoom is never a rumour.
func zoom_label() -> String:
	return "×%.2f" % zoom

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


# ------------------------------------------------------- chart furniture + beauty pass

## The +/- stack: 56 px square, 12 px in from the plate's right edge, centred vertically
## so it can never sit on the course row (bottom-left) or the rose (top-left).
func zoom_buttons(area: Rect2) -> Array:
	var s: float = ZOOM_BTN
	var x: float = area.end.x - ZOOM_BTN_INSET - s
	var mid_y: float = area.position.y + area.size.y * 0.5
	var y1: float = mid_y + ZOOM_BTN_GAP * 0.5
	var y0: float = y1 - s - ZOOM_BTN_GAP
	return [
		{"id": "zoom_in", "label": "+", "rect": [x, y0, s, s]},
		{"id": "zoom_out", "label": "−", "rect": [x, y1, s, s]},
		{"id": "zoom_readout", "label": zoom_label(), "rect": [x, y1 + s + 2.0, s, 16.0]},
	]

## The compass rose lives in the top-LEFT corner of the plate: the top-right corner is
## the close button, and the right edge carries the zoom stack.
func rose_centre(area: Rect2) -> Vector2:
	return Vector2(area.position.x + 14.0 + ROSE_R, area.position.y + 14.0 + ROSE_R)

func rose_rect(area: Rect2) -> Rect2:
	var c: Vector2 = rose_centre(area)
	var r: float = ROSE_R + 8.0
	return Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0))

## Everything a port name must not be printed over: the rose and the zoom stack. The
## header and the course row live outside the plate, so they need no entry.
func obstacles(area: Rect2) -> Array:
	var out: Array = [rose_rect(area)]
	for b in zoom_buttons(area):
		var bd: Dictionary = b
		var br: Array = bd["rect"]
		out.append(Rect2(float(br[0]), float(br[1]), float(br[2]), float(br[3])))
	return out

func _hits_obstacle(r: Rect2, obstacles_list: Array) -> bool:
	for o in obstacles_list:
		var rect: Rect2 = o if o is Rect2 else Rect2()
		if r.intersects(rect.grow(2.0)):
			return true
	return false

## The graticule is anchored in WORLD metres (24 px at zoom 1), not to the screen, so
## zooming in coarsens it instead of sliding it: the lines belong to the map.
func graticule_step_m(area: Rect2) -> float:
	return GRAT_PX / maxf(base_ppm(area), 0.000001)

func graticule_lines(area: Rect2) -> Array:
	var out: Array = []
	var s: float = graticule_step_m(area)
	var vr: Rect2 = view_rect_world(area)
	var x: float = ceilf(vr.position.x / s) * s
	while x < vr.end.x:
		out.append({
			"a": w2s(Vector2(x, vr.position.y), area),
			"b": w2s(Vector2(x, vr.end.y), area),
			"major": int(round(x / s)) % 5 == 0,
			"axis": "x",
		})
		x += s
	var y: float = ceilf(vr.position.y / s) * s
	while y < vr.end.y:
		out.append({
			"a": w2s(Vector2(vr.position.x, y), area),
			"b": w2s(Vector2(vr.end.x, y), area),
			"major": int(round(y / s)) % 5 == 0,
			"axis": "y",
		})
		y += s
	return out

## 16 spokes, every other one long: the star you actually see on a portolan chart.
func rose_geometry(centre: Vector2, r: float = ROSE_R) -> Dictionary:
	var spokes: Array = []
	for i in ROSE_SPOKES:
		var ang: float = TAU * float(i) / float(ROSE_SPOKES) - PI * 0.5
		var dir := Vector2(cos(ang), sin(ang))
		var main: bool = i % 2 == 0
		var rr: float = r if main else r * 0.58
		spokes.append({"angle": ang, "dir": dir, "tip": centre + dir * rr,
			"main": main, "len": rr})
	var star := PackedVector2Array()
	for i in 8:
		var a2: float = TAU * float(i) / 8.0 - PI * 0.5
		star.append(centre + Vector2(cos(a2), sin(a2)) * r * (0.40 if i % 2 == 0 else 0.17))
	return {"centre": centre, "radius": r, "spokes": spokes, "star": star, "n": ROSE_SPOKES}

## 16 dashed rhumb rays from the rose across the whole plate, clipped to the paper.
func rhumb_rays(centre: Vector2, area: Rect2) -> Array:
	var out: Array = []
	var clip_r: Rect2 = area.grow(-3.0)
	var diag: float = clip_r.size.length()
	for i in ROSE_SPOKES:
		var ang: float = TAU * float(i) / float(ROSE_SPOKES) - PI * 0.5
		var dir := Vector2(cos(ang), sin(ang))
		var clipped: Array = clip_segment(centre, centre + dir * diag, clip_r)
		if clipped.size() < 2:
			continue
		var segs: Array = clipped_segments(clipped, RAY_DASH, RAY_GAP)
		if segs.is_empty():
			continue
		out.append({"angle": ang, "dir": dir, "segments": segs,
			"from": clipped[0], "to": clipped[1], "dash": RAY_DASH, "gap": RAY_GAP})
	return out

## 45° hatching, clipped to a band. Spacing is measured perpendicular to the strokes.
func hatch_lines(r: Rect2, spacing: float = HATCH_PX, angle_deg: float = HATCH_ANGLE) -> Array:
	var ang: float = deg_to_rad(angle_deg)
	var dir := Vector2(cos(ang), sin(ang))
	var nrm := Vector2(-dir.y, dir.x)
	var diag: float = r.size.length()
	var corners: Array = [r.position, Vector2(r.end.x, r.position.y), r.end,
		Vector2(r.position.x, r.end.y)]
	var cmin: float = 1e12
	var cmax: float = -1e12
	for c in corners:
		var d: float = (c as Vector2).dot(nrm)
		cmin = minf(cmin, d)
		cmax = maxf(cmax, d)
	var out: Array = []
	var step: float = maxf(spacing, 2.0)
	var k: float = ceilf(cmin / step) * step
	while k <= cmax:
		var p0: Vector2 = nrm * k - dir * diag
		var clipped: Array = clip_segment(p0, p0 + dir * (2.0 * diag), r)
		if clipped.size() == 2:
			out.append({"a": clipped[0], "b": clipped[1], "offset": k})
		k += step
	return out

## --- the world's own height model, analytically -----------------------------------
## world_gen.height() is base + (peak - base) * smoothstep(t), with the last 12 % of the
## radius faded out, base at its floor (-23.5). `world.height()` costs 16.9 us a call
## and a depth IMAGE over 150 islands costs 90 us/texel, so the chart evaluates the same
## shape in closed form: a bisection per contour ring, once per island.

## t = 1 - d/r (1 at the peak, 0 at the shore).
func island_model_h(t: float, peak: float) -> float:
	var tt: float = clampf(t, 0.0, 1.0)
	var m: float = tt * tt * (3.0 - 2.0 * tt)
	if tt < 0.12:
		m *= tt / 0.12
	return MODEL_BASE + (peak - MODEL_BASE) * m

## The same model at a world point.
func model_height(w: Vector2, ctr: Vector2, peak: float, r: float) -> float:
	var d: float = w.distance_to(ctr)
	return island_model_h(1.0 - d / maxf(r, 1.0), peak)

## Bisection for the radius at which the island stands exactly `depth` metres high.
func _solve_t(peak: float, depth: float) -> float:
	var lo: float = 0.0
	var hi: float = 1.0
	for i in 26:
		var mid: float = (lo + hi) * 0.5
		if island_model_h(mid, peak) < depth:
			lo = mid
		else:
			hi = mid
	return (lo + hi) * 0.5

## The exact contour radii for one island, smallest first, cached per (peak, radius).
func shoal_radii(peak: float, r: float) -> Array:
	var key: String = "%d_%d" % [int(round(peak * 10.0)), int(round(r * 10.0))]
	var hit: Variant = _shoal_cache.get(key)
	if hit is Array:
		return hit
	var out: Array = []
	for depth in SHOAL_CONTOURS:
		if float(depth) >= peak - 1.0:
			continue
		out.append(_solve_t(peak, float(depth)) * r)
	_shoal_cache[key] = out
	return out

## A deterministic unit float from an island seed and a salt: no RNG object, no global
## state, identical on every redraw and in the headless suite.
func _seed_unit(iseed: int, salt: int) -> float:
	var h: int = (absi(iseed) * 2654435761 + salt * 40503 + 12345) & 0x7fffffff
	h = ((h >> 13) ^ h) * 1274126177
	h = (h >> 16) ^ h
	return float(absi(h) % 100003) / 100003.0

## How many vertices an island's coast gets: 28..40, seeded.
func coast_point_count(iseed: int) -> int:
	var span: int = COAST_PTS_MAX - COAST_PTS_MIN + 1
	return COAST_PTS_MIN + (int(_seed_unit(iseed, 1) * float(span)) % span)

## The island's angular noise: 3 or 4 harmonics (k in COAST_HARM_K), fixed-seed phases and
## weights, normalised so the peak radius deviation is exactly `amp` (0.12..0.22) of r.
## The waves live in packed arrays, not dictionaries: this is called once per island per
## draw and a Dictionary lookup inside the sample loop cost 100 ms of the open budget.
func coast_harmonics(iseed: int) -> Dictionary:
	var key: String = str(iseed)
	var hit: Variant = _coast_cache.get(key)
	if hit is Dictionary:
		return hit
	var n: int = 3 + (int(_seed_unit(iseed, 2) * 2.0) % 2)
	var ks := PackedInt32Array()
	var ws := PackedFloat32Array()
	var phs := PackedFloat32Array()
	for i in n:
		ks.append(int(COAST_HARM_K[i]))
		ws.append(0.35 + 0.65 * _seed_unit(iseed, 10 + i))
		phs.append(TAU * _seed_unit(iseed, 20 + i))
	var amp: float = COAST_AMP_MIN + (COAST_AMP_MAX - COAST_AMP_MIN) * _seed_unit(iseed, 3)
	if _coast_cache.size() > 600:
		_coast_cache = {}
	var out: Dictionary = {"amp": amp, "n": n, "k": ks, "w": ws, "ph": phs, "peak": 1.0}
	_coast_cache[key] = out
	return out

## Unit direction per angle for an n-gon, shared by every island with n vertices.
var _dir_cache: Dictionary = {}

func coast_dirs(n: int) -> PackedVector2Array:
	var hit: Variant = _dir_cache.get(n)
	if hit is PackedVector2Array:
		return hit
	var out := PackedVector2Array()
	for k in n:
		var a: float = TAU * float(k) / float(n)
		out.append(Vector2(cos(a), sin(a)))
	_dir_cache[n] = out
	return out

## The island's radius table: n radius factors, one per angle, normalised so the peak
## vertex deviation is exactly `amp` (0.12..0.22) of the radius. Normalising on the
## polygon's own vertices — not on a 96-sample scan of the continuous sum — is both
## honest (the outline IS those vertices) and three times cheaper: 128 sin per island
## instead of 400, which is what keeps the open under its 120 ms budget with 200 islands.
## Cached per seed, so fill, shoal rings and repeat draws read the same numbers.
func coast_table(iseed: int) -> PackedFloat32Array:
	var h: Dictionary = coast_harmonics(iseed)
	var hit: Variant = h.get("rad", null)
	if hit is PackedFloat32Array:
		return hit
	var n: int = coast_point_count(iseed)
	var ks: PackedInt32Array = h["k"]
	var ws: PackedFloat32Array = h["w"]
	var phs: PackedFloat32Array = h["ph"]
	var amp: float = float(h["amp"])
	var nw: int = ks.size()
	# Unrolled rotation instead of a sin() per vertex per wave: 16 trig calls per island
	# instead of 128, and no array/dictionary lookup in the loop.
	var k0: int = int(ks[0]) if nw > 0 else 0
	var k1: int = int(ks[1]) if nw > 1 else 0
	var k2: int = int(ks[2]) if nw > 2 else 0
	var k3: int = int(ks[3]) if nw > 3 else 0
	var w0: float = float(ws[0]) if nw > 0 else 0.0
	var w1: float = float(ws[1]) if nw > 1 else 0.0
	var w2: float = float(ws[2]) if nw > 2 else 0.0
	var w3: float = float(ws[3]) if nw > 3 else 0.0
	var p0: float = float(phs[0]) if nw > 0 else 0.0
	var p1: float = float(phs[1]) if nw > 1 else 0.0
	var p2: float = float(phs[2]) if nw > 2 else 0.0
	var p3: float = float(phs[3]) if nw > 3 else 0.0
	var d: float = TAU / float(n)
	var kd0: float = float(k0) * d
	var kd1: float = float(k1) * d
	var kd2: float = float(k2) * d
	var kd3: float = float(k3) * d
	var s0: float = sin(p0)
	var c0: float = cos(p0)
	var s1: float = sin(p1)
	var c1: float = cos(p1)
	var s2: float = sin(p2)
	var c2: float = cos(p2)
	var s3: float = sin(p3)
	var c3: float = cos(p3)
	var sk0: float = sin(kd0)
	var ck0: float = cos(kd0)
	var sk1: float = sin(kd1)
	var ck1: float = cos(kd1)
	var sk2: float = sin(kd2)
	var ck2: float = cos(kd2)
	var sk3: float = sin(kd3)
	var ck3: float = cos(kd3)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var pmax: float = 0.0
	for i in n:
		var v: float = w0 * s0 + w1 * s1 + w2 * s2 + w3 * s3
		raw[i] = v
		pmax = maxf(pmax, absf(v))
		var t0: float = s0 * ck0 + c0 * sk0
		c0 = c0 * ck0 - s0 * sk0
		s0 = t0
		var t1: float = s1 * ck1 + c1 * sk1
		c1 = c1 * ck1 - s1 * sk1
		s1 = t1
		var t2: float = s2 * ck2 + c2 * sk2
		c2 = c2 * ck2 - s2 * sk2
		s2 = t2
		var t3: float = s3 * ck3 + c3 * sk3
		c3 = c3 * ck3 - s3 * sk3
		s3 = t3
	var inv: float = amp / maxf(pmax, 0.0001)
	for i in n:
		raw[i] = 1.0 + raw[i] * inv
	h["rad"] = raw
	return raw

## Radius factor of the coast at one angle: 1.0 + amp * sum_k w_k sin(k a + phase_k).
func coast_radius_factor(ang: float, iseed: int) -> float:
	var h: Dictionary = coast_harmonics(iseed)
	var ks: PackedInt32Array = h["k"]
	var ws: PackedFloat32Array = h["w"]
	var phs: PackedFloat32Array = h["ph"]
	var v: float = 0.0
	for i in ks.size():
		v += ws[i] * sin(float(ks[i]) * ang + phs[i])
	return 1.0 + float(h["amp"]) * v

## The island's outline, seeded per island so it is identical on every redraw. Both the
## fill and the contour rings use it, so a ring never cuts across its own beach. Every
## radius around the centre is a harmonic of the same seed: a closed organic coast, not
## a jittered circle.
func island_ring(ctr: Vector2, r: float, iseed: int, scale: float = 1.0) -> PackedVector2Array:
	var n: int = coast_point_count(iseed)
	var table: PackedFloat32Array = coast_table(iseed)
	var dirs: PackedVector2Array = coast_dirs(n)
	var rs: float = r * scale
	var pts := PackedVector2Array()
	pts.resize(n)
	for k in n:
		pts[k] = ctr + dirs[k] * (rs * table[k])
	return pts

## The same outline with the closing vertex appended: the polyline a coast stroke draws.
func island_ring_closed(ctr: Vector2, r: float, iseed: int, scale: float = 1.0) -> PackedVector2Array:
	var ring: PackedVector2Array = island_ring(ctr, r, iseed, scale)
	var out := PackedVector2Array(ring)
	if ring.size() > 0:
		out.append(ring[0])
	return out

## Signed area of a closed polygon (shoelace), absolute value.
func poly_area(p: PackedVector2Array) -> float:
	var n: int = p.size()
	if n < 3:
		return 0.0
	var s: float = 0.0
	for i in n:
		var a: Vector2 = p[i]
		var b: Vector2 = p[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return absf(s) * 0.5

## Area covered by the UNION of several closed polygons, by horizontal scanline: each band
## is cut into x-intervals per polygon and overlapping intervals merge. This is what makes
## "the land is drawn as one filled union" checkable — the fill of overlapping islands
## covers the union, which is <= the sum and equal to it when the islands are apart.
func union_area(polys: Array, bands: int = 96) -> float:
	var ymin: float = 1.0e12
	var ymax: float = -1.0e12
	for p in polys:
		for v in (p as PackedVector2Array):
			ymin = minf(ymin, (v as Vector2).y)
			ymax = maxf(ymax, (v as Vector2).y)
	if ymax - ymin < 0.0001:
		return 0.0
	var dy: float = (ymax - ymin) / float(bands)
	var total: float = 0.0
	for bi in bands:
		var y: float = ymin + (float(bi) + 0.5) * dy
		var ivs: Array = []
		for p in polys:
			var poly: PackedVector2Array = p
			var n: int = poly.size()
			var xs: Array = []
			for i in n:
				var a: Vector2 = poly[i]
				var b: Vector2 = poly[(i + 1) % n]
				if (a.y <= y and b.y > y) or (b.y <= y and a.y > y):
					xs.append(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x))
			xs.sort()
			for j in range(0, xs.size() - 1, 2):
				ivs.append([float(xs[j]), float(xs[j + 1])])
		ivs.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var c0: float = 0.0
		var c1: float = 0.0
		var have: bool = false
		for iv in ivs:
			if not have:
				c0 = float(iv[0])
				c1 = float(iv[1])
				have = true
			elif float(iv[0]) <= c1:
				c1 = maxf(c1, float(iv[1]))
			else:
				total += (c1 - c0) * dy
				c0 = float(iv[0])
				c1 = float(iv[1])
		if have:
			total += (c1 - c0) * dy
	return total

## Per-vertex hillshade from the same model, lit from the north-west: the NW flank of a
## hill is bright, the SE flank is in shadow. A number in 0.65..1.20, no texture.
func hillshade(w: Vector2, ctr: Vector2, peak: float, r: float) -> float:
	var e: float = 5.0
	var gx: float = model_height(w + Vector2(e, 0.0), ctr, peak, r) \
		- model_height(w - Vector2(e, 0.0), ctr, peak, r)
	var gz: float = model_height(w + Vector2(0.0, e), ctr, peak, r) \
		- model_height(w - Vector2(0.0, e), ctr, peak, r)
	gx /= 2.0 * e
	gz /= 2.0 * e
	# the surface normal tilts away from the gradient, so a gradient toward the light is
	# a lit face: lit = g . (0.62, 0.78) with the light from the NW
	var lit: float = gx * 0.62 + gz * 0.78
	return clampf(1.0 + lit * 0.9, 0.65, 1.20)

## The same number `hillshade()` returns, without the six model evaluations: the model is
## radially symmetric, so the gradient is purely radial and its magnitude is one
## difference along the radius. 2 evaluations per island instead of 6 per vertex, which is
## the difference between 44 ms and 12 ms of ring building at zoom 1. `tests/test_chart.gd`
## pins the two against each other at 24 points around a synthetic island.
func hillshade_ring(radial: Vector2, dist: float, peak: float, r: float) -> float:
	var e: float = 5.0
	var d0: float = clampf(dist - e, 0.0, maxf(r, 1.0))
	var d1: float = clampf(dist + e, 0.0, maxf(r, 1.0))
	var g: float = absf(island_model_h(1.0 - d1 / maxf(r, 1.0), peak)
		- island_model_h(1.0 - d0 / maxf(r, 1.0), peak)) / maxf(d1 - d0, 0.0001)
	var u: Vector2 = radial.normalized() if radial.length() > 0.0001 else Vector2.ZERO
	return clampf(1.0 - u.dot(Vector2(0.62, 0.78)) * g * 0.9, 0.65, 1.20)

## --- the paper itself, baked once --------------------------------------------------

func _bake_textures() -> void:
	var t0: int = Time.get_ticks_usec()
	_mottle = _bake_mottle()
	var t1: int = Time.get_ticks_usec()
	_grain = _bake_grain()
	var t2: int = Time.get_ticks_usec()
	_vignette = _bake_vignette()
	var t3: int = Time.get_ticks_usec()
	bake_ms = {
		"mottle": float(t1 - t0) / 1000.0,
		"grain": float(t2 - t1) / 1000.0,
		"vignette": float(t3 - t2) / 1000.0,
		"total": float(t3 - t0) / 1000.0,
	}

## Low-frequency wash: the blotchy tone a sheet of paper gets from its sizing.
func _bake_mottle() -> ImageTexture:
	var n: int = MOTTLE_PX
	var img: Image = Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u: float = (float(x) + 0.5) / float(n)
			var v: float = (float(y) + 0.5) / float(n)
			var a: float = 0.5 + 0.5 * sin(u * TAU + 0.7) * sin(v * TAU - 0.4)
			var b: float = 0.5 + 0.5 * sin((u + v) * TAU * 1.5 + 1.1)
			var c: float = 0.5 + 0.5 * sin(u * TAU * 2.0 - v * TAU)
			var col: Color = C_PARCH_DEEP.lerp(C_PARCH_HI, 0.55 * a + 0.25 * b + 0.20 * c)
			col.a = 1.0
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)

## Paper grain: dark flecks with a light fleck beside each, alpha only. Tiled at
## 1:1 over the plate, so it costs one texture and no per-frame noise.
func _bake_grain() -> ImageTexture:
	var n: int = GRAIN_PX
	var img: Image = Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var ink: int = 0
	for i in GRAIN_SPECKS:
		var h: int = (i * 2654435761) & 0x7fffffff
		var x: int = h % n
		var y: int = (h >> 9) % n
		var a: float = 0.04 + 0.10 * float((h >> 17) % 100) / 100.0
		img.set_pixel(x, y, Color(0.24, 0.18, 0.11, a))
		img.set_pixel((x + 1) % n, y, Color(0.98, 0.96, 0.90, a * 0.8))
		ink += 2
	_bake_stats["grain_ink_px"] = ink
	return ImageTexture.create_from_image(img)

## Edge vignette: the paper darkens toward its cut edge, 96 px, alpha only.
func _bake_vignette() -> ImageTexture:
	var n: int = VIGNETTE_PX
	var img: Image = Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u: float = (float(x) + 0.5) / float(n) * 2.0 - 1.0
			var v: float = (float(y) + 0.5) / float(n) * 2.0 - 1.0
			var rr: float = sqrt(u * u + v * v) / 1.41421356
			var a: float = pow(clampf((rr - 0.40) / 0.60, 0.0, 1.0), 2.0) * 0.50
			img.set_pixel(x, y, Color(0.26, 0.18, 0.10, a))
	return ImageTexture.create_from_image(img)

## What was baked, and how big: the rig prints these and the suite pins the sizes.
func texture_info() -> Dictionary:
	var out: Dictionary = {"bake_ms": bake_ms.duplicate()}
	out["grain"] = [GRAIN_PX, GRAIN_PX]
	out["vignette"] = [VIGNETTE_PX, VIGNETTE_PX]
	out["mottle"] = [MOTTLE_PX, MOTTLE_PX]
	out["grain_ink_px"] = int(_bake_stats.get("grain_ink_px", 0))
	return out

## --- islands in view ---------------------------------------------------------------

## The islands the plate can currently show. Cached by the view rect, one entry.
##
## The cold cost used to be world.chunk_features: 0.31 ms a cell over 169 cells is 68 ms
## of the opening budget, because chunk_features also builds every island's prop spots
## and places a port. The chart needs none of that — it needs centre, radius and peak —
## and the world's own island list has exactly those for 0.01 ms a cell. `_islands` is
## that list (the same one chunk_features reads), so the chart pays 2 ms and warms the
## cache the terrain would have paid for anyway.
func land_islands(area: Rect2) -> Array:
	if world == null:
		return []
	var vr: Rect2 = view_rect_world(area)
	var key: String = "%d_%d_%d_%d_%d" % [
		int(round(vr.position.x * 10.0)), int(round(vr.position.y * 10.0)),
		int(round(vr.size.x * 10.0)), int(round(vr.size.y * 10.0)),
		int(round(range_m))]
	var hit: Variant = _land_cache.get(key)
	if hit is Array:
		return hit
	var pad: float = 160.0
	var b: float = 256.0
	# The survey area is a range_m square around the origin, as it has always been: the
	# plate shows more water than that on its long side, and the old chart drew no
	# island out there either.
	var survey: Rect2 = Rect2(origin() - Vector2(range_m, range_m) * 0.5, Vector2(range_m, range_m))
	var scan: Rect2 = survey.intersection(vr).grow(pad)
	var ci0: int = int(floor(scan.position.x / b))
	var cj0: int = int(floor(scan.position.y / b))
	var ci1: int = int(floor(scan.end.x / b))
	var cj1: int = int(floor(scan.end.y / b))
	var fast: bool = world.has_method("_islands")
	var out: Array = []
	var seen: Dictionary = {}
	for cj in range(cj0, cj1 + 1):
		for ci in range(ci0, ci1 + 1):
			var raw: Array = []
			if fast:
				var got: Variant = world.call("_islands", ci, cj)
				if got is Array:
					raw = got
			else:
				var feats: Dictionary = world.chunk_features(ci, cj)
				raw = feats.get("islands", [])
			for isl in raw:
				var centre: Vector2 = isl.get("center", Vector2.ZERO)
				var id: String = "%d_%d" % [int(round(centre.x)), int(round(centre.y))]
				if seen.has(id):
					continue
				seen[id] = true
				out.append({
					"id": id, "center": centre,
					"radius": float(isl.get("radius", 0.0)),
					"peak": float(isl.get("height", isl.get("peak", 0.0))),
					"seed": absi(hash(id)),
				})
	_land_cache = {key: out}
	return out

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

## Ports inside the plate, nearest first, with their chart position.
func port_points(area: Rect2) -> Array:
	var out: Array = []
	for p in ports:
		var pd: Dictionary = p
		var wpos: Vector2 = pd.get("pos", Vector2.ZERO)
		var sp: Vector2 = w2s(wpos, area)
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

## How many names a plate may carry: at most one per 90 px of plate width.
func label_capacity(area: Rect2) -> int:
	return clampi(int(floor(area.size.x / LABEL_SPACING_PX)), 1, LABEL_MAX)

## Does a route segment run through (or within `pad` of) this box?
func _seg_hits_rect(a: Vector2, b: Vector2, r: Rect2, pad: float = 3.0) -> bool:
	var rr: Rect2 = r.grow(pad)
	if rr.has_point(a) or rr.has_point(b):
		return true
	return clip_segment(a, b, rr).size() >= 2

## Greedy label placement: sixteen candidate offsets per port, nearest port first, first
## free box wins. A label is DROPPED unless it keeps 8 px from every other label, clears
## the plate furniture (rose, zoom stack, legend, scale) and does not sit on a trade route;
## the plate also carries at most one name per 90 px of width. What was placed and what was
## dropped is published in label_report and by state().
func place_labels(pts: Array, area: Rect2, max_labels: int = LABEL_MAX, obstacles: Array = [],
		route_segs: Array = []) -> Array:
	var out: Array = []
	var boxes: Array = []
	var dropped_cap: int = 0
	var dropped_clash: int = 0
	var dropped_dense: int = 0
	var dropped_route: int = 0
	var dropped_furn: int = 0
	var inner: Rect2 = area.grow(-2.0)
	var cap: int = mini(max_labels, label_capacity(area))
	for item in pts:
		if out.size() >= cap:
			dropped_cap += 1
			continue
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
			Vector2(13.0, -h - 11.0),
			Vector2(-13.0 - tw, -h - 11.0),
			Vector2(13.0, 11.0),
			Vector2(-13.0 - tw, 11.0),
			Vector2(15.0, -h * 0.5),
			Vector2(-15.0 - tw, -h * 0.5),
			Vector2(-tw * 0.5, -h - 15.0),
			Vector2(-tw * 0.5, 15.0),
		]
		# the candidate union box: a route that does not come near this port can never
		# block one of its sixteen slots, so the segment list is filtered ONCE per port
		var ub := Rect2(sp.x - 15.0 - tw - 4.0, sp.y - h - 19.0,
			tw * 2.0 + 38.0, h * 2.0 + 38.0)
		var near: Array = []
		for seg in route_segs:
			var sd0: Dictionary = seg
			if ub.intersects((sd0["box"] as Rect2).grow(6.0)):
				near.append(seg)
		var box := Rect2()
		var found: bool = false
		for off in cands:
			var r := Rect2(sp + (off as Vector2), Vector2(tw, h))
			if not inner.encloses(r):
				continue
			if _hits_obstacle(r, obstacles):
				dropped_furn += 1
				continue
			var bad: bool = false
			var too_dense: bool = false
			for b in boxes:
				var br: Rect2 = b
				if r.intersects(br.grow(LABEL_GAP)):
					bad = true
					break
				# one name per 90 px of plate: a second chip inside the same 90 px slot
				# is dropped even when it would technically clear the 8 px gap
				if r.intersects(br.grow(LABEL_SPACING_PX)):
					too_dense = true
			if bad:
				dropped_clash += 1
				continue
			if too_dense:
				dropped_dense += 1
				continue
			# the route test is the expensive one (segment clips), so it runs last: a
			# slot already lost to a neighbour never pays for it
			var on_route: bool = false
			for seg in near:
				var sd: Dictionary = seg
				if not r.intersects((sd["box"] as Rect2).grow(4.0)):
					continue
				if _seg_hits_rect(sd["a"], sd["b"], r, 3.0):
					on_route = true
					break
			if on_route:
				dropped_route += 1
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
	label_report = {
		"placed": out.size(), "dropped": pts.size() - out.size(),
		"dropped_capacity": dropped_cap, "dropped_collision": dropped_clash,
		"dropped_density": dropped_dense,
		"dropped_route": dropped_route, "dropped_furniture": dropped_furn,
		"capacity": cap, "candidates": LABEL_CANDIDATES,
		"gap": LABEL_GAP, "spacing_px": LABEL_SPACING_PX, "halo_px": LABEL_HALO_PX,
	}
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
	var vr: Rect2 = view_rect_world(area)
	var b: float = 768.0
	var bci0: int = int(floor(vr.position.x / b))
	var bcj0: int = int(floor(vr.position.y / b))
	var bci1: int = int(floor(vr.end.x / b))
	var bcj1: int = int(floor(vr.end.y / b))
	for bcj in range(bcj0, bcj1 + 1):
		for bci in range(bci0, bci1 + 1):
			var reg: Dictionary = world.region(bci * b + b * 0.5, bcj * b + b * 0.5)
			var danger: float = float(reg.get("danger", 0.0))
			if danger < DANGER_GATE:
				continue
			var p0: Vector2 = w2s(Vector2(bci * b, bcj * b), area)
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

## sRGB relative luminance, the number a colour contrast is built from. Public so the
## suite measures the same value the chart uses to dim the routes.
func color_luma(c: Color) -> float:
	var f := func(v: float) -> float:
		return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * float(f.call(c.r)) + 0.7152 * float(f.call(c.g)) + 0.0722 * float(f.call(c.b))

func contrast_ratio(a: Color, b: Color) -> float:
	var la: float = color_luma(a)
	var lb: float = color_luma(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## The ink a trade route is drawn in: the old route ink mixed back toward the paper until
## its contrast against the plate is `factor` (0.60) of the full ink's contrast. Solved by
## bisection on the mix, so "60 % of the current ink contrast" is a measured number and not
## a guessed alpha.
func route_ink(ink: Color, factor: float = ROUTE_CONTRAST) -> Color:
	var key: String = "%.4f_%.4f_%.4f_%.3f" % [ink.r, ink.g, ink.b, factor]
	var hit: Variant = _route_ink_cache.get(key)
	if hit is Color:
		return hit
	var want: float = contrast_ratio(C_PARCH, ink) * factor
	var lo: float = 0.0
	var hi: float = 1.0
	for i in 12:
		var mid: float = (lo + hi) * 0.5
		if contrast_ratio(C_PARCH, C_PARCH.lerp(ink, mid)) < want:
			lo = mid
		else:
			hi = mid
	var out: Color = C_PARCH.lerp(ink, (lo + hi) * 0.5)
	_route_ink_cache[key] = out
	return out

## Route layer: only routes whose two ends are known ports, clipped to the plate, split
## into the dashes that are actually drawn.
func route_lines(area: Rect2) -> Array:
	var out: Array = []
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
		var a: Vector2 = w2s(known[from_id] as Vector2, area)
		var b: Vector2 = w2s(known[to_id] as Vector2, area)
		var clipped: Array = clip_segment(a, b, area.grow(-1.0))
		if clipped.size() < 2:
			continue
		var seg: Array = clipped_segments(clipped, DASH_PX, GAP_PX)
		if seg.is_empty():
			continue
		var danger_r: float = clampf(float(rd.get("danger", 0.0)), 0.0, 1.0)
		var raw: Color = C_ROUTE.lerp(C_DANGER, danger_r)
		var ink: Color = route_ink(raw)
		out.append({
			"from": from_id, "to": to_id, "points": clipped, "segments": seg,
			"dash": DASH_PX, "gap": GAP_PX, "danger": danger_r,
			"colour": raw,
			"ink": ink, "contrast": contrast_ratio(C_PARCH, ink),
			"contrast_scale": ROUTE_CONTRAST,
			"base_contrast": contrast_ratio(C_PARCH, raw),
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
	for i in enemies.size():
		var ed: Dictionary = enemies[i]
		var wpos: Vector2 = ed.get("pos", Vector2.ZERO)
		var sp: Vector2 = w2s(wpos, area)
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
		var sp: Vector2 = w2s(wpos, area)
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
			"text": "YOU  " + String(mk["compass"]), "tint": C_INK},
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

## The top strip: one parchment chip in the band between the HUD bar and the plate. It
## used to be cream type floating on the dark backdrop, which is the "stark black top bar"
## of the art review.
func header_rect(area: Rect2) -> Rect2:
	var top: float = HUD_TOP + 4.0
	return Rect2(area.position.x, top, area.size.x, maxf(28.0, area.position.y - top - 4.0))

## The four chips that must be paper: legend, scale, the prompt banner and the top strip.
## C_PARCH or C_CREAM fill, 1 px ink rule, published so the suite measures them.
func furniture_chips(L: Dictionary) -> Dictionary:
	return {
		"legend": {"rect": L["legend_panel"], "fill": C_PARCH, "border_px": CHIP_BORDER_PX},
		"scale": {"rect": L["scale_panel"], "fill": C_PARCH, "border_px": CHIP_BORDER_PX},
		"banner": {"rect": L["summary"], "fill": C_CREAM, "border_px": CHIP_BORDER_PX},
		"top_strip": {"rect": L["header_rect"], "fill": C_CREAM, "border_px": CHIP_BORDER_PX},
	}

## Land area proof for the suite: the outline polygons the plate actually fills, the sum
## of their own areas, and the area of their union. No drawing here — layout() stays cheap;
## only state() (the rig and the suite) pays for the scanline.
func land_fill_report(area: Rect2) -> Dictionary:
	var ppm: float = px_per_m(area)
	var polys: Array = []
	var sum_a: float = 0.0
	var points: int = 0
	var min_pts: int = 999
	for isl in land_islands(area):
		var id: Dictionary = isl
		var r_m: float = float(id.get("radius", 0.0))
		if r_m < 20.0 or float(id.get("peak", 0.0)) < 0.5:
			continue
		var ctr: Vector2 = w2s(id["center"], area)
		var r: float = r_m * ppm
		if not area.grow(r * 1.4).has_point(ctr):
			continue
		var shape: PackedVector2Array = island_ring(ctr, r, int(id.get("seed", 0)))
		polys.append(shape)
		sum_a += poly_area(shape)
		points += shape.size()
		min_pts = mini(min_pts, shape.size())
	return {
		"count": polys.size(),
		"sum_area": sum_a,
		"union_area": union_area(polys),
		"points_total": points,
		"points_min": (min_pts if polys.size() > 0 else 0),
	}

## Everything the chart needs, computed once per draw and published by state().
func layout(sz: Vector2 = Vector2.ZERO) -> Dictionary:
	if sz.x < 10.0:
		sz = view_size()
	var area: Rect2 = chart_area(sz)
	var strip: Rect2 = chart_strip(sz)
	var lg: Rect2 = legend_rect(strip)
	var sp: Rect2 = scale_rect(strip)
	var obs: Array = obstacles(area)
	var pts: Array = port_points(area)
	var route_out: Array = route_lines(area)
	# Routes are label obstacles: one entry per route centre line, carrying its own box so
	# the pre-filter is a rect test and not a segment clip against every dash on the sheet.
	var rsegs: Array = []
	for rr0 in route_out:
		var rp: Array = (rr0 as Dictionary)["points"]
		var ra: Vector2 = rp[0]
		var rb: Vector2 = rp[rp.size() - 1]
		rsegs.append({"a": ra, "b": rb, "box": Rect2(ra, Vector2.ZERO).expand(rb)})
	# the legend and scale panels are furniture too, even though they sit below the plate
	var fobs: Array = obs.duplicate()
	fobs.append(lg)
	fobs.append(sp)
	var labels: Array = place_labels(pts, area, LABEL_MAX, fobs, rsegs)
	var label_stats: Dictionary = label_report.duplicate(true)
	var bands: Array = merge_bands(danger_cells(area))
	var marker: Dictionary = marker_geometry(w2s(player_pos, area), player_heading)
	var scale: Dictionary = scale_bar(area, range_m / maxf(zoom, 0.0001))
	var legend: Array = legend_layout(lg)
	var marks: Array = marker_labels(area, marker)
	var grat: Array = graticule_lines(area)
	var rc: Vector2 = rose_centre(area)
	var rose: Dictionary = rose_geometry(rc)
	var rays: Array = rhumb_rays(rc, area)
	var hatch: Array = []
	for b in bands:
		var bd: Dictionary = b
		hatch.append(hatch_lines(bd["rect"]))
	var min_font: int = 99
	for l in labels:
		min_font = mini(min_font, int((l as Dictionary)["font"]))
	if labels.is_empty():
		min_font = FONT_LABEL
	return {
		"size": sz, "area": area, "strip": strip, "safe": safe_rect(sz),
		"legend_panel": lg, "scale_panel": sp,
		"legend": legend, "labels": labels, "bands": bands,
		"label_stats": label_stats, "header_rect": header_rect(area),
		"routes": route_out, "marker": marker, "scale": scale,
		"ports": pts, "font_min": min_font,
		"marker_labels": marks, "summary": summary_rect(area),
		"obstacles": obs, "graticule": grat, "rose": rose, "rays": rays,
		"hatch": hatch, "zoom_buttons": zoom_buttons(area),
		"sheet": sheet_rect(area), "view": view_rect_world(area),
		"view_px": view_rect_px(area), "px_per_m": px_per_m(area),
		"islands": land_islands(area),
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
			"contrast": float(rd["contrast"]), "contrast_scale": float(rd["contrast_scale"]),
			"base_contrast": float(rd["base_contrast"]),
			"ink": [rd["ink"].r, rd["ink"].g, rd["ink"].b, rd["ink"].a],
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
	var sheet_r: Rect2 = L["sheet"]
	var view_r: Rect2 = L["view"]
	var view_px: Rect2 = L["view_px"]
	var ob_out: Array = []
	for o in L["obstacles"]:
		var orc: Rect2 = o
		ob_out.append([orc.position.x, orc.position.y, orc.size.x, orc.size.y])
	var zb_out: Array = []
	for b in L["zoom_buttons"]:
		var bd: Dictionary = b
		zb_out.append({"id": String(bd["id"]), "label": String(bd["label"]),
			"rect": bd["rect"]})
	var rose: Dictionary = L["rose"]
	var rays_out: Array = []
	for rr in L["rays"]:
		var rd: Dictionary = rr
		rays_out.append({"angle": float(rd["angle"]), "dashes": (rd["segments"] as Array).size(),
			"from": [rr["from"].x, rr["from"].y], "to": [rr["to"].x, rr["to"].y],
			"dash": float(rd["dash"]), "gap": float(rd["gap"])})
	var hatch_counts: Array = []
	for h in L["hatch"]:
		hatch_counts.append((h as Array).size())
	var rays: Array = L["rays"]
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
	# the four paper chips: rect, fill colour, fill luminance, 1 px rule
	var furn_out: Dictionary = {}
	var chips: Dictionary = furniture_chips(L)
	for ck in chips.keys():
		var cd: Dictionary = chips[ck]
		var fr: Rect2 = cd["rect"]
		var fcol: Color = cd["fill"]
		furn_out[String(ck)] = {
			"rect": [fr.position.x, fr.position.y, fr.size.x, fr.size.y],
			"fill": [fcol.r, fcol.g, fcol.b, fcol.a],
			"fill_luma": color_luma(fcol),
			"border_px": float(cd["border_px"]),
			"border_luma": color_luma(C_INK),
		}
	var lstat: Dictionary = L["label_stats"]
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
		"label_stats": lstat,
		"labels_drawn": int(lstat.get("placed", 0)),
		"labels_dropped": int(lstat.get("dropped", 0)),
		"label_capacity": label_capacity(area),
		"label_gap": LABEL_GAP,
		"label_halo_px": LABEL_HALO_PX,
		"legend_panel": [L["legend_panel"].position.x, L["legend_panel"].position.y,
			L["legend_panel"].size.x, L["legend_panel"].size.y],
		"scale_panel": [L["scale_panel"].position.x, L["scale_panel"].position.y,
			L["scale_panel"].size.x, L["scale_panel"].size.y],
		"header_rect": [L["header_rect"].position.x, L["header_rect"].position.y,
			L["header_rect"].size.x, L["header_rect"].size.y],
		"furniture": furn_out,
		"header_fonts": {"title": HEADER_FONT, "sub": HEADER_SUB_FONT, "hint": HEADER_HINT_FONT},
		"route_style": {"contrast": ROUTE_CONTRAST, "alpha": ROUTE_ALPHA, "width": ROUTE_W},
		"draw_order": ["plate", "graticule", "rays", "land", "bands", "routes", "ports",
			"labels", "markers", "rose", "zoom", "furniture"],
		"land_fill": land_fill_report(area) if world != null else {},
		"bands": bands_out,
		"routes": routes_out,
		"ports": pts_out,
		"marker_labels": marks_out,
		"marker_font_min": FONT_MARK,
		"zoom": zoom,
		"zoom_min": ZOOM_MIN,
		"zoom_max": ZOOM_MAX,
		"zoom_step": ZOOM_STEP,
		"zoom_levels": zoom_levels(),
		"zoom_label": zoom_label(),
		"zoom_buttons": zb_out,
		"sheet": [sheet_r.position.x, sheet_r.position.y, sheet_r.size.x, sheet_r.size.y],
		"view": [view_r.position.x, view_r.position.y, view_r.size.x, view_r.size.y],
		"view_px": [view_px.position.x, view_px.position.y, view_px.size.x, view_px.size.y],
		"px_per_m": float(L["px_per_m"]),
		"pan": {
			"dead_px": PAN_DEAD, "travel_px": _drag_travel, "panning": _panned,
			"finger_down": _drag_active, "double_tap_ms": DOUBLE_TAP_MS,
			"double_tap_px": DOUBLE_TAP_PX, "taps": _taps_seen,
		},
		"graticule": {"step": GRAT_PX, "lines": (L["graticule"] as Array).size()},
		"rose": {
			"centre": [rose["centre"].x, rose["centre"].y], "radius": ROSE_R,
			"spokes": (rose["spokes"] as Array).size(), "rays": rays.size(),
		},
		"rays": rays_out,
		"hatch": {"spacing": HATCH_PX, "angle_deg": HATCH_ANGLE, "lines": hatch_counts},
		"strokes": {"coast": COAST_PX, "highlight": COAST_HI_PX},
		"textures": texture_info(),
		"bake_ms": bake_ms.duplicate(),
		"open_ms": open_ms,
		"obstacles": ob_out,
		"islands": (L["islands"] as Array).size(),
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
	c.draw_rect(Rect2(Vector2.ZERO, sz), C_BACKDROP)
	_draw_plate(c, area)
	_draw_graticule(c, L["graticule"])
	_draw_rays(c, L["rays"])
	_draw_land(c, area, L["islands"])
	_draw_bands(c, L["bands"], L["hatch"])
	_draw_routes(c, L["routes"])
	_draw_ports(c, L["ports"], L["labels"])
	_draw_enemies(c, area, float(L["px_per_m"]))
	_draw_marker(c, L["marker"])
	_draw_marker_labels(c, L["marker_labels"])
	_draw_gold(c, area, float(L["px_per_m"]))
	_draw_rose(c, L["rose"])
	_draw_zoom_buttons(c, L["zoom_buttons"])
	# double rule: a 2 px ink border and a hairline 5 px inside it, which is what makes
	# the paper read as a printed plate instead of a rectangle of colour
	c.draw_rect(area, C_INK, false, 2.0)
	c.draw_rect(area.grow(-5.0), Color(C_INK.r, C_INK.g, C_INK.b, 0.55), false, 1.0)
	_draw_course_row(c, L)
	_draw_scale_bar(c, L["scale_panel"], L["scale"])
	_draw_header(c, L)
	_draw_legend(c, L["legend_panel"], L["legend"])
	# The chart's own open cost: show_chart() to the last draw command of the first
	# frame. Measured here, at the END of the draw, so it includes the land collection,
	# the island cache and the text layout — the parts a player waits for. Rasterisation
	# is the renderer's, not the chart's, and is reported separately by the shot rig.
	if _open_t0 > 0:
		open_ms = float(Time.get_ticks_usec() - _open_t0) / 1000.0
		_open_t0 = -1

## The sheet: parchment, then three baked textures and no per-frame noise. The mottle
## and the vignette stretch with the plate; the grain tiles at 1:1 so it stays paper
## sized instead of smearing when the plate is wider than it is tall.
func _draw_plate(c: CanvasItem, area: Rect2) -> void:
	c.draw_rect(area, C_PARCH)
	if _mottle != null:
		c.draw_texture_rect(_mottle, area, false, Color(1, 1, 1, 0.5))
	if _grain != null:
		c.draw_texture_rect(_grain, area, true, Color(1, 1, 1, 0.9))
	if _vignette != null:
		c.draw_texture_rect(_vignette, area, false, Color(1, 1, 1, 0.9))

## The 24 px graticule, drawn from the world-anchored lines layout() publishes.
func _draw_graticule(c: CanvasItem, lines: Array) -> void:
	for g in lines:
		var gd: Dictionary = g
		var col := Color(C_INK.r, C_INK.g, C_INK.b, 0.17 if bool(gd["major"]) else 0.09)
		c.draw_line(gd["a"], gd["b"], col, 1.0)

## The 16 rhumb rays, one dash per primitive: they read as a portolan's construction
## lines, faint enough to sit under the land and the routes.
func _draw_rays(c: CanvasItem, rays: Array) -> void:
	for r in rays:
		var rd: Dictionary = r
		for s in rd["segments"]:
			var sa: Array = s
			c.draw_line(sa[0], sa[1], Color(C_INK.r, C_INK.g, C_INK.b, 0.14), 1.0, true)

## Land: shoal rings from the world's own height model (3/6/12/18 m contours, exact via
## bisection), then the hillshaded land fill, then a 2 px coast stroke and a 1 px inner
## highlight. Everything here is analytic — no depth texture, no world.height() call.
## The ring vertices are built once per island and scaled for the contours, and the
## hillshade comes from the radial form of the same model: 3 passes, ~12 ms at zoom 1
## instead of the 44 ms of six model evaluations per vertex.
func _draw_land(c: CanvasItem, area: Rect2, islands: Array) -> void:
	var ppm: float = px_per_m(area)
	var isles: Array = []
	for isl in islands:
		var r_m: float = float(isl.get("radius", 0.0))
		var peak: float = float(isl.get("peak", 0.0))
		if r_m < 20.0 or peak < 0.5:
			continue
		var ctr_w: Vector2 = isl["center"]
		var ctr: Vector2 = w2s(ctr_w, area)
		var r: float = r_m * ppm
		if not area.grow(r * 1.4).has_point(ctr):
			continue
		var seed: int = int(isl.get("seed", 0))
		var shape: PackedVector2Array = island_ring(ctr, r, seed)
		var box := Rect2(ctr, Vector2.ZERO).expand(shape[0])
		for v in shape:
			box = box.expand(v as Vector2)
		isles.append({"ctr": ctr, "r": r, "r_m": r_m, "peak": peak, "shape": shape,
			"ppm": ppm, "seed": seed, "box": box, "table": coast_table(seed)})
	# Painter order, back to front: the broad islands first, so a small islet is filled on
	# top of the big one and the fills cover exactly the union of the polygons.
	isles.sort_custom(func(a, b): return float(a["r"]) > float(b["r"]))
	# Neighbours for the coast merge, found by an x-sweep: an O(n^2) box scan over 200
	# islands cost 15 ms of the open budget for lists that are almost always empty.
	var order_idx: Array = []
	for k in isles.size():
		order_idx.append(k)
	order_idx.sort_custom(func(a, b): return (isles[a]["box"] as Rect2).position.x < (isles[b]["box"] as Rect2).position.x)
	var nbs: Array = []
	for k in isles.size():
		nbs.append([])
	for oi in order_idx.size():
		var i0: int = order_idx[oi]
		var b0: Rect2 = isles[i0]["box"]
		for oj in range(oi + 1, order_idx.size()):
			var j0: int = order_idx[oj]
			var b1: Rect2 = isles[j0]["box"]
			if b1.position.x > b0.end.x:
				break
			if b0.intersects(b1):
				(nbs[i0] as Array).append(isles[j0])
				(nbs[j0] as Array).append(isles[i0])
	# shoals: outer ring first, so each ring prints on top of the wider one. The ring is
	# the SAME harmonic outline scaled, so the shoal has the island's bays, not a circle.
	for item in isles:
		var it: Dictionary = item
		var rings: Array = shoal_radii(float(it["peak"]), float(it["r_m"]))
		# one shallow band, the 3 m contour: four concentric rings per island is what the
		# art review called "Cheerios", and the two innermost ones are a smear at any
		# zoom, so the plate draws one shoal outline per island and spends the time on
		# the coast instead
		var wanted: int = mini(1, rings.size())
		var shape: PackedVector2Array = it["shape"]
		var ctr_s: Vector2 = it["ctr"]
		for i in range(wanted - 1, -1, -1):
			var rr_px: float = float(rings[i]) * ppm
			if rr_px < 3.0:
				continue
			var f: float = float(rings[i]) / maxf(float(it["r_m"]), 0.001)
			var pts := PackedVector2Array()
			pts.resize(shape.size())
			for k in shape.size():
				pts[k] = ctr_s + (shape[k] - ctr_s) * f
			c.draw_colored_polygon(pts, Color(C_SHORE.r, C_SHORE.g, C_SHORE.b, 0.46 + 0.10 * float(i)))
	# the island itself, one colour per vertex from the same height model. Everything
	# read out of the dictionary is hoisted: a per-vertex Dictionary lookup cost 8 ms of
	# the open for 6 000 vertices.
	for item in isles:
		var it2: Dictionary = item
		var shape2: PackedVector2Array = it2["shape"]
		var ctr2: Vector2 = it2["ctr"]
		var peak2: float = float(it2["peak"])
		var rm2: float = float(it2["r_m"])
		var cols := PackedColorArray()
		cols.resize(shape2.size())
		for k in shape2.size():
			var off: Vector2 = (shape2[k] as Vector2) - ctr2
			var d_m: float = off.length() / ppm
			cols[k] = _shade_colour(hillshade_ring(off, d_m, peak2, rm2))
		c.draw_polygon(shape2, cols)
	# coast: 2 px ink, then 1 px paper highlight inside it (only where a highlight can be
	# seen at all — a 1 px line inside a 12 px island is noise). Overlapping islands merge:
	# an edge whose midpoint lies inside a neighbour's polygon is interior and is skipped,
	# so the ink coast is the union's outer coastline and not a pile of intersecting rings.
	for idx in isles.size():
		var it3: Dictionary = isles[idx]
		var shape3: PackedVector2Array = it3["shape"]
		var runs: Array = _coast_runs(shape3, nbs[idx])
		for run in runs:
			c.draw_polyline(run as PackedVector2Array, C_INK, COAST_PX, true)
		if float(it3["r"]) < 16.0:
			continue
		for run in runs:
			var hi := PackedVector2Array()
			for v in (run as PackedVector2Array):
				hi.append((it3["ctr"] as Vector2) + ((v as Vector2) - (it3["ctr"] as Vector2)) * 0.93)
			c.draw_polyline(hi, Color(C_PARCH_HI.r, C_PARCH_HI.g, C_PARCH_HI.b, 0.75), COAST_HI_PX, true)

## Point in polygon (ray casting). The coast merge asks this once per edge midpoint.
func _pt_in_poly(p: Vector2, poly: PackedVector2Array) -> bool:
	var inside: bool = false
	var n: int = poly.size()
	if n < 3:
		return false
	var py: float = p.y
	var px: float = p.x
	var prev: Vector2 = poly[n - 1]
	var by: float = prev.y
	var bx: float = prev.x
	for i in n:
		var cur: Vector2 = poly[i]
		var ay: float = cur.y
		var ax: float = cur.x
		if ((ay > py) != (by > py)) and (px < (bx - ax) * (py - ay) / (by - ay) + ax):
			inside = not inside
		bx = ax
		by = ay
	return inside

## The outline split into runs that are on the OUTER coast: an edge whose midpoint sits
## inside another island's polygon is dropped, so two overlapping islands share one merged
## coastline instead of each drawing a ring across the other. Entries in `others` may be
## polygon arrays or island dicts {shape, box}: the box is checked before the ray cast,
## which is what keeps the open budget honest with 200 islands in view.
func _coast_runs(shape: PackedVector2Array, others: Array) -> Array:
	var runs: Array = []
	var cur := PackedVector2Array()
	var n: int = shape.size()
	if n < 3 or others.is_empty():
		var all := PackedVector2Array(shape)
		all.append(shape[0])
		return [all]
	var opolys: Array = []
	var oboxes: Array = []
	var otype: Array = []
	var oparams: Array = []
	var sbox := Rect2(shape[0], Vector2.ZERO)
	for v in shape:
		sbox = sbox.expand(v as Vector2)
	for o in others:
		var ox: Rect2
		var op: PackedVector2Array
		var ot: int = 0
		var oprm: Dictionary = {}
		if o is Dictionary:
			op = (o as Dictionary)["shape"]
			ox = (o as Dictionary)["box"]
			if (o as Dictionary).has("table"):
				ot = 1
				oprm = o
		else:
			op = o
			ox = Rect2(op[0], Vector2.ZERO)
			for v2 in op:
				ox = ox.expand(v2 as Vector2)
		# only edges inside the overlap of the two boxes can possibly be interior
		var ib: Rect2 = sbox.intersection(ox)
		if ib.size.x <= 0.0 or ib.size.y <= 0.0:
			continue
		opolys.append(op)
		oboxes.append(ib)
		otype.append(ot)
		oparams.append(oprm)
	if opolys.is_empty():
		var all0 := PackedVector2Array(shape)
		all0.append(shape[0])
		return [all0]
	for i in n:
		var a: Vector2 = shape[i]
		var b: Vector2 = shape[(i + 1) % n]
		var mid: Vector2 = (a + b) * 0.5
		var hidden: bool = false
		for oi in opolys.size():
			if not (oboxes[oi] as Rect2).has_point(mid):
				continue
			if otype[oi] == 1:
				# polar islands: the same radius table the fill was built from, one
				# atan2 instead of a 32-edge ray cast
				var ice: Dictionary = oparams[oi]
				var dv: Vector2 = mid - (ice["ctr"] as Vector2)
				var itab: PackedFloat32Array = ice["table"]
				var in_n: int = itab.size()
				var f: float = atan2(dv.y, dv.x) / TAU * float(in_n)
				var i0: int = posmod(int(floor(f)), in_n)
				var i1: int = (i0 + 1) % in_n
				var rf: float = lerpf(itab[i0], itab[i1], f - floor(f))
				var lim: float = float(ice["r"]) * rf
				if dv.length_squared() < lim * lim:
					hidden = true
					break
				continue
			if _pt_in_poly(mid, opolys[oi] as PackedVector2Array):
				hidden = true
				break
		if hidden:
			if cur.size() >= 2:
				runs.append(cur)
			cur = PackedVector2Array()
			continue
		if cur.size() == 0:
			cur.append(a)
		cur.append(b)
	if cur.size() >= 2:
		runs.append(cur)
	return runs

## Hillshade factor -> a land colour: lit faces bleach toward the paper, shadowed faces
## deepen toward the wash. Clamped both ways, so a steep island cannot blow out.
func _shade_colour(sh: float) -> Color:
	if sh >= 1.0:
		return C_LAND.lerp(C_PARCH_HI, clampf((sh - 1.0) * 1.15, 0.0, 0.55))
	return C_LAND.lerp(C_PARCH_DEEP, clampf((1.0 - sh) * 1.4, 0.0, 0.72))

## One hatched band per merged run of dangerous water: a faint red wash, 45° hatching,
## a rule at each edge and the label. No per-cell borders — that was the "noise" the
## contract names.
func _draw_bands(c: CanvasItem, bands: Array, hatch: Array) -> void:
	for i in bands.size():
		var bd: Dictionary = bands[i]
		var r: Rect2 = bd["rect"]
		var dg: float = float(bd["danger"])
		var a: float = clampf(0.05 + dg * 0.10, 0.0, 0.15)
		c.draw_rect(r, Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, a))
		if i < hatch.size():
			for s in hatch[i]:
				var sd: Dictionary = s
				c.draw_line(sd["a"], sd["b"],
					Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, 0.10 + 0.16 * dg), 1.0, true)
		c.draw_rect(Rect2(r.position, Vector2(r.size.x, 1.5)),
			Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, 0.55))
		c.draw_rect(Rect2(r.position + Vector2(0, r.size.y - 1.0), Vector2(r.size.x, 1.0)),
			Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, 0.38))
		c.draw_string(_font, r.position + Vector2(8.0, 17.0), String(bd["label"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, C_DANGER)

func _draw_routes(c: CanvasItem, route_out: Array) -> void:
	for r in route_out:
		var rd: Dictionary = r
		var ink: Color = rd.get("ink", C_PARCH.lerp(rd["colour"], ROUTE_CONTRAST))
		var col := Color(ink.r, ink.g, ink.b, ROUTE_ALPHA)
		for s in rd["segments"]:
			var sa: Array = s
			c.draw_line(sa[0], sa[1], col, ROUTE_W, true)
		var pts: Array = rd["points"]
		var a: Vector2 = pts[0]
		var b: Vector2 = pts[pts.size() - 1]
		c.draw_circle(a, 2.2, col)
		c.draw_circle(b, 2.2, col)

func _draw_ports(c: CanvasItem, pts: Array, labels: Array) -> void:
	for p in pts:
		var pd: Dictionary = p
		var sp: Vector2 = pd["pos"]
		var col: Color = pd["colour"]
		# paper halo, ink dot, ink ring: a harbour mark has to survive the shoal wash
		c.draw_circle(sp, 6.0, Color(C_PARCH_HI.r, C_PARCH_HI.g, C_PARCH_HI.b, 0.8))
		c.draw_circle(sp, 3.4, col)
		c.draw_arc(sp, 6.2, 0.0, TAU, 16, col, 1.0)
	# Names last, over the routes: a 1.5 px parchment halo, then an opaque paper chip and a
	# 1 px ink rule, so a route dash never shows through the lettering.
	for l in labels:
		var ld: Dictionary = l
		var box := Rect2(ld["rect"][0], ld["rect"][1], ld["rect"][2], ld["rect"][3])
		var col: Color = ld["colour"]
		c.draw_rect(box.grow(LABEL_HALO_PX), Color(C_PARCH.r, C_PARCH.g, C_PARCH.b, 1.0))
		c.draw_rect(box, Color(C_PARCH_HI.r, C_PARCH_HI.g, C_PARCH_HI.b, 1.0))
		c.draw_rect(box, Color(col.r, col.g, col.b, 0.55), false, 1.0)
		c.draw_string(_font, box.position + Vector2(2, 12), String(ld["name"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, int(ld["font"]), C_TEXT)

func _draw_enemies(c: CanvasItem, area: Rect2, _sc: float) -> void:
	for e in enemy_points(area):
		var ed: Dictionary = e
		var col2: Color = C_NAVAL if bool(ed.get("naval", false)) else C_ROUTE
		if String(ed.get("kind", "")) == "pirate":
			col2 = C_ENEMY
		_draw_hull(c, ed["pos"], float(ed.get("heading", 0.0)), String(ed.get("def_id", "sloop")), col2, _sc)

## Own marker: the hull arrow, the 19 px needle and the 60 px heading line (2 px). Ink on
## paper, with a paper halo so the arrow survives on top of a dark island.
func _draw_marker(c: CanvasItem, mk: Dictionary) -> void:
	var centre: Vector2 = mk["pos"]
	var dir: Vector2 = mk["dir"]
	var side := Vector2(-dir.y, dir.x)
	# heading ribbon: a soft red wedge in front of the bow, 26 px long
	var wedge := PackedVector2Array([
		centre + dir * 15.0,
		centre + dir * 41.0 + side * 11.0,
		centre + dir * 41.0 - side * 11.0,
	])
	c.draw_colored_polygon(wedge, Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, 0.20))
	c.draw_arc(centre, 15.0, 0.0, TAU, 28, Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, 0.7), 1.5)
	c.draw_colored_polygon(mk["hull"], C_PARCH_HI)
	var outline := PackedVector2Array(mk["hull"])
	outline.append(outline[0])
	c.draw_polyline(outline, C_SHIP, 1.8)
	c.draw_line(centre, mk["tip"], C_SHIP, 1.4)
	# the heading itself, as a line the eye can follow: 2 px wide, 60 px long
	var hl: Array = mk["heading_line"]
	c.draw_line(Vector2(float(hl[0]), float(hl[1])), Vector2(float(hl[2]), float(hl[3])),
		Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, 0.95), float(mk["heading_line_w"]))
	# no permanent "YOU" plate here: it collided with the wreck/contact labels around the
	# marker. The 14 px name plate is drawn on hover, and the compass reads in the header.

## The 14 px name plate for whichever marker the finger is on.
func _draw_marker_labels(c: CanvasItem, marks: Array) -> void:
	for m in marks:
		var md: Dictionary = m
		if not bool(md.get("shown", false)):
			continue
		var r := Rect2(float(md["rect"][0]), float(md["rect"][1]), float(md["rect"][2]), float(md["rect"][3]))
		c.draw_rect(r, Color(C_PARCH_HI.r, C_PARCH_HI.g, C_PARCH_HI.b, 0.96))
		c.draw_rect(r, Color(C_INK.r, C_INK.g, C_INK.b, 0.75), false, 1.0)
		var tint: Color = md["tint"]
		c.draw_string(_font, r.position + Vector2(6, r.size.y - 5.0), String(md["text"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, int(md["font"]), tint)

## The course row: what a tap on a port produced, or the hint that a tap does something.
func _draw_course_row(c: CanvasItem, L: Dictionary) -> void:
	var r: Rect2 = L["summary"]
	c.draw_rect(Rect2(r.position + Vector2(2.0, 2.0), r.size), Color(C_INK.r, C_INK.g, C_INK.b, 0.18))
	_draw_chip(c, r, C_CREAM)
	if course_summary.is_empty():
		c.draw_string(_font, r.position + Vector2(12, 23), "TAP A PORT TO SET A COURSE",
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_DANGER)
		return
	var line: String = "%s   ·   %s m   ·   %s   ·   ETA %s" % [
		String(course_summary.get("name", "")),
		_thousands(float(course_summary.get("dist_m", 0.0))),
		String(course_summary.get("bearing", "")),
		String(course_summary.get("eta_text", "")),
	]
	c.draw_string(_font, r.position + Vector2(12, 23), "COURSE", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_MUTED)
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
			c.draw_arc(wp, pr, 0.0, TAU, 20, C_GOLD, 2.0)
			c.draw_line(wp + Vector2(-pr - 4, 0), wp + Vector2(pr + 4, 0), C_GOLD, 1.5)
			c.draw_line(wp + Vector2(0, -pr - 4), wp + Vector2(0, pr + 4), C_GOLD, 1.5)
			c.draw_string(_font, wp + Vector2(13, 5), "X  %dm" % int(player_pos.distance_to(wd["wpos"])),
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_MARK, C_GOLD)
		else:
			c.draw_line(wp + Vector2(-6, -6), wp + Vector2(6, 6), C_WRECK, 2.5)
			c.draw_line(wp + Vector2(6, -6), wp + Vector2(-6, 6), C_WRECK, 2.5)
			c.draw_string(_font, wp + Vector2(10, 5), String(wd["text"]),
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_MARK, C_WRECK)

## One parchment chip: paper fill, 1 px ink rule. Legend, scale, banner and the top strip
## all go through this so no stark-black box can reappear on the plate.
func _draw_chip(c: CanvasItem, r: Rect2, fill: Color) -> void:
	c.draw_rect(r, fill)
	c.draw_rect(r, Color(C_INK.r, C_INK.g, C_INK.b, 0.85), false, CHIP_BORDER_PX)

## A metre bar: ticks at both ends and at the middle, the distance written above it. The
## bar is drawn at the live zoom, so a zoomed plate never publishes a scale it is not
## actually drawing.
func _draw_scale_bar(c: CanvasItem, panel: Rect2, sc: Dictionary) -> void:
	_draw_chip(c, panel, C_PARCH)
	c.draw_string(_font_bold, panel.position + Vector2(16, 26), "SCALE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_MUTED)
	var px: float = float(sc["px"])
	var bar_y: float = panel.position.y + 66.0
	var x0: float = panel.position.x + 16.0
	var x1: float = x0 + px
	c.draw_rect(Rect2(x0, bar_y - 4.0, px, 4.0), Color(C_INK.r, C_INK.g, C_INK.b, 0.9))
	for t in [0.0, 0.5, 1.0]:
		var tx: float = lerpf(x0, x1, float(t))
		c.draw_line(Vector2(tx, bar_y - 10.0), Vector2(tx, bar_y + 2.0), Color(C_INK.r, C_INK.g, C_INK.b, 0.9), 1.5)
	c.draw_string(_font, Vector2(x0, bar_y + 22.0), String(sc["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_TEXT)
	c.draw_string(_font, Vector2(panel.position.x + 16, panel.position.y + 106), "%d m across the plate" % int(round(range_m)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, C_MUTED)

## The 16-spoke compass rose: paper disc, an 8-point star, every other spoke long, and
## the N at the top. It is the anchor the 16 rhumb rays run from.
func _draw_rose(c: CanvasItem, rose: Dictionary) -> void:
	var ctr: Vector2 = rose["centre"]
	var r: float = float(rose["radius"])
	c.draw_circle(ctr, r + 3.0, Color(C_PARCH_HI.r, C_PARCH_HI.g, C_PARCH_HI.b, 0.9))
	c.draw_arc(ctr, r + 3.0, 0.0, TAU, 44, Color(C_INK.r, C_INK.g, C_INK.b, 0.6), 1.0)
	c.draw_colored_polygon(rose["star"], Color(C_PARCH_DEEP.r, C_PARCH_DEEP.g, C_PARCH_DEEP.b, 0.6))
	var star: PackedVector2Array = rose["star"]
	var star_closed := PackedVector2Array(star)
	star_closed.append(star[0])
	c.draw_polyline(star_closed, Color(C_INK.r, C_INK.g, C_INK.b, 0.45), 1.0, true)
	for s in rose["spokes"]:
		var sd: Dictionary = s
		var main: bool = bool(sd["main"])
		var col := C_INK if main else Color(C_INK.r, C_INK.g, C_INK.b, 0.55)
		c.draw_line(ctr, sd["tip"], col, 1.3 if main else 0.8, true)
	c.draw_circle(ctr, 2.0, C_INK)
	c.draw_string(_font_bold, ctr + Vector2(-5.0, -r - 6.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, C_INK)

## The +/- stack and its readout. A disabled button is drawn but still hit-tests: a tap at
## the end of the range is a no-op, not a hole in the sheet.
func _draw_zoom_buttons(c: CanvasItem, list: Array) -> void:
	for b in list:
		var bd: Dictionary = b
		var r := Rect2(float(bd["rect"][0]), float(bd["rect"][1]), float(bd["rect"][2]), float(bd["rect"][3]))
		var id: String = String(bd["id"])
		if id == "zoom_readout":
			c.draw_string(_font, r.position + Vector2(0, 12), String(bd["label"]),
				HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 13, C_MUTED)
			continue
		var enabled: bool = true
		if id == "zoom_in" and zoom >= ZOOM_MAX - 0.001:
			enabled = false
		if id == "zoom_out" and zoom <= ZOOM_MIN + 0.001:
			enabled = false
		c.draw_rect(r, Color(C_PARCH_HI.r, C_PARCH_HI.g, C_PARCH_HI.b, 0.95 if enabled else 0.6))
		c.draw_rect(r, Color(C_INK.r, C_INK.g, C_INK.b, 0.85 if enabled else 0.4), false, 1.5)
		var mid: Vector2 = r.position + r.size * 0.5
		var ink: Color = C_INK if enabled else Color(C_INK.r, C_INK.g, C_INK.b, 0.35)
		c.draw_line(mid - Vector2(10.0, 0.0), mid + Vector2(10.0, 0.0), ink, 3.0)
		if id == "zoom_in":
			c.draw_line(mid - Vector2(0.0, 10.0), mid + Vector2(0.0, 10.0), ink, 3.0)

func _draw_header(c: CanvasItem, L: Dictionary) -> void:
	var area: Rect2 = L["area"]
	var sz: Vector2 = L["size"]
	var hr: Rect2 = L["header_rect"]
	var region: String = "Open Sea"
	if world != null:
		region = String(world.region(player_pos.x, player_pos.y).get("name", "Open Sea"))
	# the top strip is a parchment chip like the legend, not cream type floating on the
	# dark backdrop: ink on paper, 1 px rule, and the 14 px sub-label kept exactly 14 px
	_draw_chip(c, hr, C_CREAM)
	var base: float = area.position.y - 12.0
	c.draw_string(_font_bold, Vector2(area.position.x + 12.0, base), "CHART",
		HORIZONTAL_ALIGNMENT_LEFT, -1, HEADER_FONT, C_INK)
	var sub: String = "%s   ·   %0.0f m across   ·   YOU %s   ·   ×%.2f" % [
		region, range_m, String(L["marker"]["compass"]), zoom]
	c.draw_string(_font, Vector2(area.position.x + 112, base - 2), sub,
		HORIZONTAL_ALIGNMENT_LEFT, -1, HEADER_SUB_FONT, C_MUTED)
	# stops left of the 64 px close button (which ends 24 px in from the right edge)
	var hint_w: float = 190.0
	var hint_x: float = sz.x - CLOSE_INSET - CLOSE_SIZE - hint_w - 12.0
	c.draw_string(_font, Vector2(hint_x, base - 2), "M / ESC to close", HORIZONTAL_ALIGNMENT_RIGHT,
		hint_w, HEADER_HINT_FONT, C_GOLD)

func _draw_legend(c: CanvasItem, panel: Rect2, legend: Array) -> void:
	_draw_chip(c, panel, C_PARCH)
	c.draw_string(_font_bold, panel.position + Vector2(16, 20), "LEGEND", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_MUTED)
	for e in legend:
		var ed: Dictionary = e
		var sr := Rect2(ed["swatch_rect"][0], ed["swatch_rect"][1], ed["swatch_rect"][2], ed["swatch_rect"][3])
		var col: Color = ed["swatch"]
		match String(ed["kind"]):
			"dot":
				c.draw_circle(sr.position + Vector2(6.5, 6.5), 4.0, col)
				c.draw_arc(sr.position + Vector2(6.5, 6.5), 6.2, 0.0, TAU, 16, col, 1.0)
			"dash":
				var y: float = sr.position.y + 6.5
				c.draw_line(Vector2(sr.position.x, y), Vector2(sr.position.x + 11.0, y), col, 2.0, true)
			"band":
				c.draw_rect(sr, Color(col.r, col.g, col.b, 0.20))
				c.draw_rect(Rect2(sr.position, Vector2(sr.size.x, 1.5)), Color(col.r, col.g, col.b, 0.85))
			"tri":
				c.draw_colored_polygon(PackedVector2Array([
					sr.position + Vector2(6.5, 0.5), sr.position + Vector2(12.5, 12.5),
					sr.position + Vector2(0.5, 12.5)]), col)
			"cross":
				c.draw_line(sr.position + Vector2(1, 1), sr.position + Vector2(12, 12), col, 2.0)
				c.draw_line(sr.position + Vector2(12, 1), sr.position + Vector2(1, 12), col, 2.0)
		var tp: Array = ed["text"]
		c.draw_string(_font, Vector2(tp[0], tp[1]), String(ed["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_TEXT)
