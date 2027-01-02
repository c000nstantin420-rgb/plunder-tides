extends CanvasLayer

## Emitted when the player dismisses a panel with the close button. main owns the actual
## `hud.set_dialog({})`, so the HUD stays free of game state.
signal dialog_closed
## Emitted when a helm control is pressed and `main` does not offer a matching method. The
## orchestrator can wire either side: `main._course_nudge(deg)`, `main._course_autopilot(on)`,
## `main._course_set()`, or these signals.
signal course_nudge(delta_deg)
signal course_autopilot(on)
signal course_set_course
## Emitted when the help/pause control asks for the tutorial. The overlay itself is built
## here, so the HUD opens it on its own too — the signal is for `main` to pause the sim.
signal onboarding_requested

const PortraitGen = preload("res://scripts/ui/portrait_gen.gd")
const Onboarding = preload("res://scripts/ui/onboarding.gd")
const PortMenu = preload("res://scripts/ui/port_menu.gd")
## HUD + touch controls. Reads the live game state from `main`, draws panels with canvas
## primitives (no textures, so it stays crisp at any tablet resolution).
##
## Wave 14 (layout pass): every panel rect now comes out of `layout_for(sz)`, one pure
## function, so the drawing, the button placement and the headless layout suite all read
## the same numbers. Three layouts: `wide` (the iPad target), `compact` (narrow/tall
## canvas, e.g. a portrait phone) and `tiny` (short canvas). Panels never overlap; every
## interactive control is at least 56 px tall and sits inside the screen.
##
## The dock/port menu is no longer a plate drawn by this file: it is `port_menu.gd`, a
## modal layer above every other panel. `set_dialog()` only forwards to it.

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
var fire_flags: Dictionary = {"board": false, "pump": false}
var _touch_btns: Dictionary = {}      # id -> Button, published to the web test bridge
var _bust_cache: Dictionary = {}
var _font: Font
var _font_bold: Font
var dialog: Dictionary = {}
var _dlg_btns: Array = []
var _dlg_extra: Array = []
var _dlg_rect: Rect2 = Rect2()
var _course_on: bool = false          # last autopilot state seen, drives the AUTO label
var _helm_panel: Rect2 = Rect2()      # where the wind + helm panel sits this frame
var onboarding = null                 # the 6-step tutorial overlay (wave 11)
var port_menu = null                  # the dock/port sheet (layer 30)
var modal_open: bool = false          # true while the dock sheet owns the screen
## The rect of every panel this frame, from layout_for(). Published so a test can check
## the same numbers the drawing used instead of re-deriving them.
var panels: Dictionary = {}
var _panel_sz: Vector2 = Vector2.ZERO
## live state flags for the conditional controls
var _dock_ready: bool = false
var _dig_ready: bool = false
var _harpoon_ready: bool = false
var _cut_ready: bool = false          # a line is fast: CUT [X] / CUT ONE [V] are offered
## hud_state() for this frame: _process reads it once, _draw_hud reuses it.
var _state_cache: Dictionary = {}
var _hud_visible_before_modal: bool = true

## Screen margin every HUD panel keeps (the chart uses 24 for its own modal).
const HUD_MARGIN := 16.0
## Every interactive control is at least this tall.
const TOUCH_MIN := 56.0
## Horizontal chrome a Button adds around its text (8 px margin per side plus the 2 px
## border). Measured on a real button: an 85 px "AUTO-HELM" at 14 px gave a 102 px minimum
## size, so a label needs `text width + BTN_CHROME_W` px of rect or it clips.
const BTN_CHROME_W := 17.0
## The helm toggle's labels. "AUTO-HELM" measured 85 px at 14 px (102 px with chrome) and
## the tiny layout's helm cell is 61 px wide, which is the "AUTO-HEL" the playtest saw on
## screen. The short pair fits every layout (40 px + 17 = 57 <= 61) and the AUTO state is
## carried by the gold font colour and the wind rose's "AUTO nnn" readout.
const HELM_LABEL_OFF := "HELM"
const HELM_LABEL_ON := "AUTO"
## The HUD top bar: chrome, not a panel. Nothing else may draw in this band.
const TOPBAR_H := 54.0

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
	# Wave 14: the dock/port sheet is its own modal layer (port_menu.gd) so it can hide
	# every HUD panel and take the pointer while it is open, exactly like the chart does.
	port_menu = PortMenu.new()
	add_child(port_menu)
	port_menu.opened.connect(func(): _set_modal(true))
	port_menu.closed.connect(func():
		# The sheet owns the dialog it was given: closing it clears the state main reads
		# (`hud.dialog.is_empty()` gates the DOCK prompt, the tutorial card and the AI).
		dialog = {}
		_dlg_btns.clear()
		_dlg_extra.clear()
		_dlg_rect = Rect2()
		_set_modal(false)
		dialog_closed.emit())
	# Wave 11: the tutorial overlay lives under the HUD so the help control can always
	# reach it and a new save is taught without anyone else having to remember the call.
	onboarding = Onboarding.new()
	onboarding.main = main
	add_child(onboarding)
	root_ctl.resized.connect(_apply_layout)
	_apply_layout()
	_auto_onboarding()

func _process(_delta: float) -> void:
	# Button visibility is state, not paint: a headless or occluded frame still has to
	# put the HARPOON control where the whale is. Reading one string is cheap enough to
	# do every frame instead of inside the draw pass.
	var st: Dictionary = main.hud_state() if main != null else {}
	_state_cache = st
	_dock_ready = String(st.get("prompt", "")) != ""
	_dig_ready = bool(st.get("dig_ready", false))
	_harpoon_ready = main != null and main.has_method("whale_hint") and String(main.whale_hint()) != ""
	# The axe: both cut controls appear only while a line is fast, read from the model's
	# own predicate (main.whale_cut_ready(), or whale_state()["cut_ready"] as a fallback)
	# so the HUD never offers a cut the model would refuse.
	_cut_ready = false
	if main != null:
		if main.has_method("whale_cut_ready"):
			_cut_ready = bool(main.call("whale_cut_ready"))
		elif main.has_method("whale_state"):
			var ws: Variant = main.call("whale_state")
			if ws is Dictionary:
				_cut_ready = bool((ws as Dictionary).get("cut_ready", false))
	# The action control says what a press WILL do — BOARD when she is out of range,
	# ENGAGE inside 400 m, GRAPPLE alongside. The label comes from the same function the
	# press uses (main.engage_label), so a test can hold the HUD to the game's own rule
	# without the button ever lying. It is state, not paint, hence here and not in _draw.
	var act_btn := get_node_or_null("ActionBtn")
	if act_btn is Button and main != null and main.has_method("engage_label"):
		var lab: String = String(main.call("engage_label"))
		if String((act_btn as Button).text) != lab:
			(act_btn as Button).text = lab
	_sync_visibility()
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

func _mk_btn(text: String, accent: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	# clip_text keeps a long label from inflating the button's minimum size: the rects
	# below are the contract, and a Button that grows to its text would break them.
	btn.clip_text = true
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
	# The dock/port menu is a modal sheet now (port_menu.gd). This function is the seam
	# main.gd already calls: an empty dict closes, anything else opens the sheet. The
	# sheet owns the pointer and the HUD's panels are hidden while it is up, so nothing
	# can sit on top of it or under a finger that thinks it is tapping a row.
	dialog = d
	if port_menu == null:
		return
	for b in _dlg_btns:
		if is_instance_valid(b):
			b.queue_free()
	_dlg_btns.clear()
	for b in _dlg_extra:
		if is_instance_valid(b):
			b.queue_free()
	_dlg_extra.clear()
	if dialog.is_empty():
		_dlg_rect = Rect2()
		port_menu.close()
		return
	port_menu.open(dialog)
	# Mirror the sheet's own nodes into the names the web bridge and the touch suite
	# already read (_dlg_btns / _dlg_extra / _dlg_rect), so one panel has one set of
	# numbers and no second copy of the layout.
	_dlg_rect = port_menu.plate
	for b in port_menu.row_buttons:
		_dlg_btns.append(b)
	if port_menu.close_btn != null:
		_dlg_extra.append(port_menu.close_btn)

# ------------------------------------------------------------------ layout (wave 14)
#
# One pure function owns every rect the HUD draws or hits. The drawing reads it, the
# buttons are placed from it, and tests/test_hud_layout.gd asserts against it, so a
# panel cannot drift away from the numbers the suite checked.
#
# Three layouts:
#   wide     the iPad target (>= 1100 x 800) - the geometry the game shipped with
#   compact  narrow or short canvas (a portrait phone, a small window)
#   tiny     a short canvas (< 730) - the minimap is dropped, the helm strip goes bare
#
# Every panel keeps HUD_MARGIN from the screen edge, no two panels intersect, and every
# control is at least TOUCH_MIN tall.

func layout_for(sz: Vector2) -> Dictionary:
	var m: float = HUD_MARGIN
	var mode: String = "wide"
	if sz.x < 1100.0 or sz.y < 800.0:
		mode = "compact"
	if sz.y < 730.0:
		mode = "tiny"
	var p: Dictionary = {}
	var c: Dictionary = {}
	if mode == "wide":
		p["region"] = Rect2(sz.x * 0.5 - 170.0, 62.0, 340.0, 26.0)
		p["minimap"] = Rect2(sz.x - m - 132.0, 62.0, 132.0, 132.0)
		p["enemy"] = Rect2(sz.x - 312.0, 62.0, 156.0, 26.0)
		# Pinned by test_course.gd: origin (734, 196) and size 534 x 126 at 1280x800.
		p["helm"] = Rect2(sz.x - 546.0, sz.y - 604.0, 534.0, 126.0)
		p["ship"] = Rect2(254.0, sz.y - 250.0, 268.0, 158.0)
		p["annex"] = Rect2(254.0, sz.y - 92.0, 268.0, 40.0)
		p["provisions"] = Rect2(538.0, sz.y - 192.0, 258.0, 126.0)
		p["joystick"] = Rect2(26.0, sz.y - 238.0, 204.0, 204.0)
		# The DOCK / standing line: it used to sit at sz.y-120, on top of the provisions
		# panel and the ship panel. It lives in the free band under the helm plate now.
		p["prompt"] = Rect2(sz.x * 0.5 - 190.0, sz.y - 360.0, 380.0, 40.0)
		p["tip"] = Rect2(sz.x * 0.5 - 220.0, 132.0, 440.0, 24.0)
		p["whale"] = Rect2(sz.x * 0.5 - 190.0, 96.0, 380.0, 26.0)
		c["board"] = Rect2(sz.x - 258.0, sz.y - 150.0, 210.0, 98.0)
		c["pump"] = Rect2(sz.x - 258.0, sz.y - 256.0, 98.0, 98.0)
		c["dock"] = Rect2(sz.x - 152.0, sz.y - 256.0, 104.0, 98.0)
		# two 56 px rows of three: the old 50/48 px cells were under the finger contract
		c["crew"] = Rect2(sz.x - 264.0, sz.y - 384.0, 76.0, 56.0)
		c["chart"] = Rect2(sz.x - 180.0, sz.y - 384.0, 76.0, 56.0)
		c["zoom_in"] = Rect2(sz.x - 96.0, sz.y - 384.0, 76.0, 56.0)
		c["helm"] = Rect2(sz.x - 264.0, sz.y - 320.0, 76.0, 56.0)
		c["dig"] = Rect2(sz.x - 180.0, sz.y - 320.0, 76.0, 56.0)
		c["zoom_out"] = Rect2(sz.x - 96.0, sz.y - 320.0, 76.0, 56.0)
		c["course_left5"] = Rect2(sz.x - 268.0, sz.y - 599.0, 56.0, 56.0)
		c["course_left1"] = Rect2(sz.x - 204.0, sz.y - 599.0, 56.0, 56.0)
		c["course_right1"] = Rect2(sz.x - 140.0, sz.y - 599.0, 56.0, 56.0)
		c["course_right5"] = Rect2(sz.x - 76.0, sz.y - 599.0, 56.0, 56.0)
		c["auto"] = Rect2(sz.x - 268.0, sz.y - 539.0, 116.0, 56.0)
		c["set_course"] = Rect2(sz.x - 144.0, sz.y - 539.0, 124.0, 56.0)
		c["help"] = Rect2(16.0, 62.0, 56.0, 56.0)
		c["settings"] = Rect2(sz.x - 208.0, 126.0, 56.0, 56.0)
		# the iron: a transient control, parked left of the action column and clear of the
		# helm plate and the DOCK line
		c["harpoon"] = Rect2(sz.x - 360.0, sz.y - 448.0, 120.0, 56.0)
		# the axe: two more transient controls in the same bottom-anchored band, so the
		# helm plate (sz.y-604..sz.y-478) never moves into them on a tall canvas
		c["cut"] = Rect2(sz.x - 488.0, sz.y - 448.0, 120.0, 56.0)
		c["cut_one"] = Rect2(sz.x - 616.0, sz.y - 448.0, 120.0, 56.0)
	elif mode == "compact":
		# portrait phone / small window: everything on the left rail, one right column
		var tw: float = sz.x - 2.0 * m - 140.0
		p["region"] = Rect2(m, 58.0, tw, 26.0)
		p["minimap"] = Rect2(sz.x - m - 132.0, 58.0, 132.0, 132.0)
		p["tip"] = Rect2(144.0, 92.0, maxf(120.0, sz.x - 308.0), 24.0)
		p["whale"] = Rect2(144.0, 124.0, maxf(120.0, sz.x - 308.0), 26.0)
		p["helm"] = Rect2(m, 198.0, sz.x - 2.0 * m, 144.0)
		p["prompt"] = Rect2(m, 350.0, sz.x - 2.0 * m, 40.0)
		p["ship"] = Rect2(m, sz.y - m - 158.0, 240.0, 158.0)
		p["provisions"] = Rect2(m + 248.0, sz.y - m - 158.0,
			minf(240.0, sz.x - 2.0 * m - 216.0 - (m + 248.0)), 158.0)
		p["joystick"] = Rect2(m, sz.y - m - 330.0, 164.0, 164.0)
		c["help"] = Rect2(16.0, 92.0, 56.0, 56.0)
		c["settings"] = Rect2(80.0, 92.0, 56.0, 56.0)
		c["harpoon"] = Rect2(m + 180.0, 390.0, 132.0, 56.0)
		c["cut"] = Rect2(m + 320.0, 396.0, 132.0, 56.0)
		c["cut_one"] = Rect2(m + 460.0, 396.0, 132.0, 56.0)
		var cw: float = (sz.x - 2.0 * m - 32.0) / 3.0
		var helm_ids: Array = ["course_left5", "course_left1", "course_right1",
			"course_right5", "auto", "set_course"]
		for i in helm_ids.size():
			c[helm_ids[i]] = Rect2(m + 8.0 + float(i % 3) * (cw + 8.0), 210.0 + float(i / 3) * 64.0, cw, 56.0)
		var x0: float = sz.x - m - 200.0
		var yb: float = sz.y - m
		c["board"] = Rect2(x0, yb - 98.0, 200.0, 98.0)
		c["pump"] = Rect2(x0, yb - 162.0, 96.0, 56.0)
		c["dock"] = Rect2(x0 + 104.0, yb - 162.0, 96.0, 56.0)
		c["crew"] = Rect2(x0, yb - 226.0, 96.0, 56.0)
		c["chart"] = Rect2(x0 + 104.0, yb - 226.0, 96.0, 56.0)
		c["helm"] = Rect2(x0, yb - 290.0, 96.0, 56.0)
		c["dig"] = Rect2(x0 + 104.0, yb - 290.0, 96.0, 56.0)
		c["zoom_in"] = Rect2(x0, yb - 352.0, 56.0, 56.0)
		c["zoom_out"] = Rect2(x0 + 64.0, yb - 352.0, 56.0, 56.0)
	else:
		# tiny: a short canvas. The minimap goes, the helm strip runs bare across the top.
		p["region"] = Rect2(m, 58.0, sz.x - 2.0 * m - 140.0, 26.0)
		p["prompt"] = Rect2(196.0, 260.0, maxf(120.0, sz.x - 2.0 * m - 392.0), 40.0)
		p["ship"] = Rect2(m, sz.y - m - 158.0, 240.0, 158.0)
		p["provisions"] = Rect2(m + 248.0, sz.y - m - 158.0,
			minf(212.0, sz.x - 2.0 * m - 216.0 - (m + 248.0)), 158.0)
		p["joystick"] = Rect2(m, 156.0, 164.0, 164.0)
		var row_w: float = sz.x - 2.0 * m
		var ids: Array = ["course_left5", "course_left1", "course_right1", "course_right5",
			"auto", "set_course", "zoom_in", "zoom_out", "help", "settings"]
		var bwid: float = (row_w - 9.0 * 6.0) / 10.0
		for i in ids.size():
			c[ids[i]] = Rect2(m + float(i) * (bwid + 6.0), 92.0, bwid, 56.0)
		# The helm toggle had no cell in this 10-across row, so it was never placed in the
		# tiny layout at all (it sat at the origin under the top bar). It gets the free
		# pocket right of the iron row, 76 px wide: the HELM/AUTO label needs 57 px.
		c["helm"] = Rect2(sz.x - m - 76.0, 156.0, 76.0, 56.0)
		c["harpoon"] = Rect2(m + 172.0, 156.0, 132.0, 56.0)
		c["cut"] = Rect2(m + 312.0, 156.0, 132.0, 56.0)
		c["cut_one"] = Rect2(m + 452.0, 156.0, 132.0, 56.0)
		var x0b: float = sz.x - m - 200.0
		var ybb: float = sz.y - m
		c["board"] = Rect2(x0b, ybb - 98.0, 200.0, 98.0)
		c["pump"] = Rect2(x0b, ybb - 162.0, 96.0, 56.0)
		c["dock"] = Rect2(x0b + 104.0, ybb - 162.0, 96.0, 56.0)
		c["crew"] = Rect2(x0b, ybb - 226.0, 96.0, 56.0)
		c["chart"] = Rect2(x0b + 104.0, ybb - 226.0, 96.0, 56.0)
	return {
		"size": sz,
		"mode": mode,
		"margin": m,
		"topbar": Rect2(0, 0, sz.x, TOPBAR_H),
		"panels": p,
		"controls": c,
		"helm": p.get("helm", Rect2()),
		"joystick": p.get("joystick", Rect2()),
	}

## Place every HUD control and the joystick from layout_for(). Runs on ready and on
## every resize, so a window dragged to a phone shape re-lays the HUD out instead of
## pushing the right-hand controls off the screen.
func _apply_layout() -> void:
	if root_ctl == null:
		return
	var sz: Vector2 = root_ctl.size
	if sz.x < 200.0 or sz.y < 200.0:
		sz = Vector2(1280.0, 800.0)
	_panel_sz = sz
	var lay: Dictionary = layout_for(sz)
	panels = lay["panels"]
	var ctrl: Dictionary = lay["controls"]
	for id in _touch_btns:
		var b = _touch_btns[id]
		if b == null or not is_instance_valid(b):
			continue
		if not ctrl.has(String(id)):
			continue
		var r: Rect2 = ctrl[String(id)]
		b.position = r.position
		b.size = r.size
	if joy != null and is_instance_valid(joy):
		var jr: Rect2 = lay["joystick"]
		joy.position = jr.position
		joy.size = jr.size
	if port_menu != null and is_instance_valid(port_menu):
		port_menu.relayout(sz)

## Hide the whole HUD layer while the dock sheet is open, and put it back after. The
## sheet is the modal; a panel that draws through a modal is the defect this fixes.
func _set_modal(on: bool) -> void:
	# The sheet is a child of this CanvasLayer, so the layer itself has to be visible for
	# the sheet to draw. If another modal (the chart) hid the HUD first, remember that and
	# put it back when the sheet closes: the sheet never leaves the HUD showing over a
	# chart it did not close.
	if on:
		_hud_visible_before_modal = visible
		visible = true
	else:
		visible = _hud_visible_before_modal
	modal_open = on
	_sync_visibility()

func _sync_visibility() -> void:
	if root_ctl == null:
		return
	root_ctl.visible = not modal_open
	if joy != null and is_instance_valid(joy):
		joy.visible = not modal_open
	for k in _touch_btns:
		var b = _touch_btns[k]
		if b == null or not is_instance_valid(b):
			continue
		var vis: bool = not modal_open
		if not modal_open:
			match String(k):
				"dock":
					vis = _dock_ready
				"dig":
					vis = _dig_ready
				"harpoon":
					vis = _harpoon_ready
				"cut", "cut_one":
					vis = _cut_ready
		b.visible = vis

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
	# ONE action control. The PORT/STBD pair that used to sit here loosed the sea guns
	# (round shot from the sailing map) and is gone with them: the sea view decides a
	# fight, it does not fight one. This button is BOARD / ENGAGE / GRAPPLE, painted
	# from main.engage_action() every frame, and it is the widest target on the screen
	# because it is the one that starts the side-view action.
	var b_board := _mk_btn("BOARD", true)
	b_board.name = "ActionBtn"
	b_board.add_theme_font_size_override("font_size", 19)
	var b_pump := _mk_btn("PUMP")
	var b_dock := _mk_btn("DOCK [E]")
	b_dock.add_theme_font_size_override("font_size", 14)
	var b_crew := _mk_btn("CREW")
	var b_chart := _mk_btn("CHART")
	var b_dig := _mk_btn("DIG [F]")
	b_dig.add_theme_font_size_override("font_size", 14)
	var b_helm := _mk_btn(HELM_LABEL_OFF)
	b_helm.add_theme_font_size_override("font_size", 14)
	# --- helm strip (wave 6): four 56 px course nudges plus AUTO and SET, in the wind panel
	# that sits above CREW. Two rows of 56 px targets; nothing here is smaller than 56 px.
	var b_cl5 := _mk_btn("-5")
	var b_cl1 := _mk_btn("-1")
	var b_cr1 := _mk_btn("+1")
	var b_cr5 := _mk_btn("+5")
	var b_auto := _mk_btn("AUTO")
	var b_set := _mk_btn("SET")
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
	# The dock control opens the port sheet on press-down, the same input path the FIRE
	# button uses in combat: a finger that lands on it acts, it does not wait for the
	# release to travel back over the same rect.
	b_dock.button_down.connect(func():
		if main != null and main.has_method("on_dock_pressed"):
			main.on_dock_pressed())
	var b_zoom_in := _mk_btn("+")
	var b_zoom_out := _mk_btn("-")
	# Wave 11: the pause/help control. There is no ESC on a tablet, so the tutorial has to
	# be reachable with a finger — 56 px in the free corner under the top bar.
	var b_help := Button.new()
	b_help.text = "?"
	b_help.name = "HelpBtn"
	b_help.clip_text = true
	b_help.focus_mode = Control.FOCUS_NONE
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0.06, 0.13, 0.17, 0.9)
	hsb.border_color = C_GOLD
	hsb.set_border_width_all(2)
	hsb.set_corner_radius_all(28)
	var hsbh := hsb.duplicate()
	hsbh.bg_color = Color(0.30, 0.22, 0.08, 0.98)
	b_help.add_theme_stylebox_override("normal", hsb)
	b_help.add_theme_stylebox_override("hover", hsbh)
	b_help.add_theme_stylebox_override("pressed", hsbh)
	b_help.add_theme_color_override("font_color", C_GOLD)
	b_help.add_theme_font_size_override("font_size", 26)
	b_help.tooltip_text = "How to play"
	b_help.pressed.connect(_on_help_pressed)
	add_child(b_help)
	# Wave 12: the settings panel gets the same finger-sized control as the help card.
	# It sits under the region strip and left of the minimap, where nothing else draws.
	var b_settings := Button.new()
	b_settings.text = "MENU"
	b_settings.name = "SettingsBtn"
	b_settings.clip_text = true
	b_settings.focus_mode = Control.FOCUS_NONE
	b_settings.add_theme_stylebox_override("normal", hsb)
	b_settings.add_theme_stylebox_override("hover", hsbh)
	b_settings.add_theme_stylebox_override("pressed", hsbh)
	b_settings.add_theme_color_override("font_color", C_GOLD)
	b_settings.add_theme_font_size_override("font_size", 15)
	b_settings.tooltip_text = "Settings and save"
	b_settings.pressed.connect(func():
		if main != null and main.has_method("_toggle_settings"):
			main.call("_toggle_settings"))
	add_child(b_settings)
	# Whaling: the iron is thrown with H on a keyboard, but there is no keyboard on a
	# tablet — this appears only while a whale is close enough to reach, and it is as
	# big as every other action button.
	var b_harpoon := _mk_btn("IRON [H]", true)
	b_harpoon.name = "HarpoonBtn"
	b_harpoon.visible = false
	b_harpoon.add_theme_font_size_override("font_size", 14)
	b_harpoon.pressed.connect(func():
		if main != null and main.has_method("_whale_harpoon"):
			main.call("_whale_harpoon"))
	# The axe, playtest 2: both cut verbs were keyboard-only (there is no X or V on a
	# tablet). They appear only while a line is fast — the same predicate main gates
	# _whale_cut() with — and call it with the same argument the key would pass.
	var b_cut := _mk_btn("CUT [X]", true)
	b_cut.name = "CutBtn"
	b_cut.visible = false
	b_cut.add_theme_font_size_override("font_size", 14)
	b_cut.pressed.connect(func():
		if main != null and main.has_method("_whale_cut"):
			main.call("_whale_cut", false))
	var b_cut_one := _mk_btn("CUT ONE [V]", true)
	b_cut_one.name = "CutOneBtn"
	b_cut_one.visible = false
	b_cut_one.add_theme_font_size_override("font_size", 14)
	b_cut_one.pressed.connect(func():
		if main != null and main.has_method("_whale_cut"):
			main.call("_whale_cut", true))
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
	b_cl5.pressed.connect(func(): _course_act("nudge", -5.0))
	b_cl1.pressed.connect(func(): _course_act("nudge", -1.0))
	b_cr1.pressed.connect(func(): _course_act("nudge", 1.0))
	b_cr5.pressed.connect(func(): _course_act("nudge", 5.0))
	b_auto.pressed.connect(func(): _course_act("auto", not _course_on))
	b_set.pressed.connect(func(): _course_act("set"))
	_touch_btns = {"board": b_board, "pump": b_pump,
		"dock": b_dock, "crew": b_crew, "chart": b_chart, "dig": b_dig, "helm": b_helm,
		"zoom_in": b_zoom_in, "zoom_out": b_zoom_out, "help": b_help,
		"settings": b_settings, "harpoon": b_harpoon, "cut": b_cut, "cut_one": b_cut_one,
		"course_left5": b_cl5, "course_left1": b_cl1, "course_right1": b_cr1,
		"course_right5": b_cr5, "auto": b_auto, "set_course": b_set}

# --------------------------------------------------------------- onboarding trigger

## One shot, a beat after the scene settles: a brand-new save gets the six steps without
## anyone else having to remember the call. A save that already carries `onboarded` is
## left alone, and a dialog on screen (a first-launch card, say) wins. `main` can still
## call show_onboarding_if_needed() explicitly after a load.
func _auto_onboarding() -> void:
	await get_tree().create_timer(0.75).timeout
	if not is_inside_tree() or not dialog.is_empty():
		return
	show_onboarding_if_needed()

## The pause/help control re-opens the tutorial from any point in a save.
func _on_help_pressed() -> void:
	onboarding_requested.emit()
	if onboarding != null and is_instance_valid(onboarding):
		onboarding.open()

## Called by `main` once per session, after a new game or a load: opens the six steps for
## a save that has never seen them. Returns true when the overlay opened.
func show_onboarding_if_needed() -> bool:
	if onboarding == null or not is_instance_valid(onboarding):
		return false
	return bool(onboarding.show_if_needed())

func onboarding_open() -> bool:
	return onboarding != null and is_instance_valid(onboarding) and bool(onboarding.is_open())

func onboarding_state() -> Dictionary:
	if onboarding == null or not is_instance_valid(onboarding):
		return {}
	return onboarding.state()

## The label the helm toggle shows: HELM while the player steers, AUTO while the helm
## holds a course. Published so the layout suite measures the same string the button draws;
## "AUTO-HELM" needed 102 px of rect (85 px of text + 17 of chrome) and clipped to
## "AUTO-HEL" in the 76 px wide cell (61 px in tiny) — see constants at the top of the file.
func helm_label(on: bool) -> String:
	return HELM_LABEL_ON if on else HELM_LABEL_OFF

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
	for b in _dlg_extra:
		if b != null and is_instance_valid(b) and b.is_visible_in_tree():
			out["dlg_close"] = [b.global_position.x, b.global_position.y, b.size.x, b.size.y]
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
	var st: Dictionary = _state_cache
	if st.is_empty():
		st = main.hud_state() if main != null else {}
	if st.is_empty():
		return
	# Every panel rect comes from layout_for(), the same table the buttons are placed
	# from and the layout suite asserts against. Nothing below computes its own rect.
	var L: Dictionary = layout_for(sz)
	var PL: Dictionary = L["panels"]
	panels = PL
	var topbar: Rect2 = L["topbar"]
	# --- top bar
	c.draw_rect(topbar, C_BG)
	c.draw_rect(Rect2(0, topbar.size.y, sz.x, 2), Color(0.85, 0.69, 0.29, 0.35))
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
		c.draw_string(_font, Vector2(kx + 36, 26), "WIND %d kn" % int(round(float(wdd.get("speed", 0.0)) * 1.9438)), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, C_TEXT)
		# point of sail on the left of the second line, helm status on the right:
		# "BROAD REACH" at 10 px is ~66 px wide, so the helm column starts past it.
		c.draw_string(_font, Vector2(kx + 36, 40), String(st.get("point", "running")).to_upper().replace("_", " "), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)
		var helm_txt: String = ("AUTO " if bool(st.get("course_on", false)) else "MAN  ") + String(st.get("course", ""))
		c.draw_string(_font, Vector2(kx + 128, 40), helm_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_MUTED)
	# the helm button says what it does: HELM is the player steering, AUTO holds the
	# course. The short pair is what fits the 76 px cell — the old "AUTO-HELM" clipped.
	var hb = _touch_btns.get("helm")
	if hb != null and is_instance_valid(hb):
		var on: bool = bool(st.get("course_on", false))
		hb.text = helm_label(on)
		hb.add_theme_color_override("font_color", C_GOLD if on else C_TEXT)
	# the panel's own AUTO button shows the state it is in; "AUTO" alone would not say
	# whether the helm is already lashed.
	_course_on = bool(st.get("course_on", false))
	var ab = _touch_btns.get("auto")
	if ab != null and is_instance_valid(ab):
		ab.text = "AUTO ON" if _course_on else "AUTO"
		ab.add_theme_color_override("font_color", C_GOLD if _course_on else C_TEXT)
	# wanted
	var wx: float = sz.x - 330.0
	c.draw_string(_font, Vector2(wx, 20), "WANTED", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_MUTED)
	_bar(c, Rect2(wx, 27, 200, 18), float(st.get("wanted", 0.0)) / 100.0, C_DANGER, "", "")
	# the number belongs on the bar: an empty meter with no value reads as an input box
	c.draw_string(_font, Vector2(wx + 186, 40), "%d" % int(round(float(st.get("wanted", 0.0)))),
		HORIZONTAL_ALIGNMENT_RIGHT, -1, 12, C_MUTED)
	c.draw_string(_font, Vector2(wx + 210, 34), "D%d  %s" % [int(st.get("day", 1)), String(st.get("clock", "00:00"))], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, C_MUTED)

	# --- route preview (wave 6): the parent publishes the polyline in screen space, so the
	#     HUD only styles it. Drawn before every panel: a panel may cover the line, never the
	#     other way round.
	_draw_route_line(c, _route_screen(st, sz), Color(0.96, 0.79, 0.32, 0.85), 2.0, 7.0, 5.0)

	# --- ship panel (bottom-left above joystick)
	var ship_r: Rect2 = PL["ship"]
	var px: float = ship_r.position.x
	var py: float = ship_r.position.y
	c.draw_rect(ship_r, C_BG)
	c.draw_rect(Rect2(px, py, 4, ship_r.size.y), C_GOLD)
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
	# "FLOOD" not "WATER": the provisions panel one line lower also says WATER and means
	# drinking water, so two identical labels on one screen read as a contradiction.
	_bar(c, Rect2(px + 12, py + 94, 244, 18), float(st.get("water", 0.0)), C_BLUE, "FLOOD", "%d%%" % int(float(st.get("water", 0.0)) * 100.0))
	if float(st.get("water", 0.0)) > 0.02:
		var n: int = int(st.get("leaks", 0))
		c.draw_string(_font, Vector2(px + 12, py + 128), "%d LEAKS · %d CREW ON PUMP" % [n, int(st.get("pumpers", 0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_DANGER)
	c.draw_string(_font, Vector2(px + 12, py + 148), "HIDDEN RESERVE  %dg" % int(st.get("stash", 0.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.78, 0.70, 0.42))
	if int(st.get("deaths", 0)) > 0:
		c.draw_string(_font, Vector2(px + 176, py + 148), "DEATHS %d" % int(st.get("deaths", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.65, 0.45, 0.42))
	if float(st.get("corpse_dist", -1.0)) >= 0.0:
		c.draw_string(_font, Vector2(sz.x * 0.5 - 90, sz.y - 378), "WRECK  %dm" % int(st.get("corpse_dist", 0.0)), HORIZONTAL_ALIGNMENT_CENTER, 180, 14, Color(0.85, 0.6, 0.4))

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
	if (n_prisoners > 0 or contract != "") and PL.get("annex", Rect2()).size.x > 1.0:
		var annex_r: Rect2 = PL["annex"]
		var ay: float = annex_r.position.y
		c.draw_rect(annex_r, C_BG)
		c.draw_rect(Rect2(annex_r.position.x, ay, 4, annex_r.size.y), Color(0.85, 0.69, 0.29, 0.5))
		if n_prisoners > 0:
			c.draw_string(_font, Vector2(px + 14, ay + 20), "PRISONERS  %d  IRONS" % n_prisoners, HORIZONTAL_ALIGNMENT_LEFT, 244, 12, Color(0.86, 0.80, 0.60))
		if contract != "":
			c.draw_string(_font, Vector2(px + 14, ay + 36), "CONTRACT  " + contract, HORIZONTAL_ALIGNMENT_LEFT, 244, 11, C_MUTED)

	# --- provisions panel (right of the ship panel): what is left, in days
	var prov: Rect2 = PL["provisions"]
	var qx: float = prov.position.x
	var qy: float = prov.position.y
	var qw: float = prov.size.x
	c.draw_rect(prov, C_BG)
	c.draw_rect(Rect2(qx, qy, 4, prov.size.y), Color(0.85, 0.69, 0.29, 0.5))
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
	var region_r: Rect2 = PL.get("region", Rect2())
	if region_r.size.x > 1.0:
		c.draw_rect(region_r, C_BG_SOFT)
		c.draw_string(_font, Vector2(region_r.position.x + 10, region_r.position.y + 18), rname.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, C_TEXT)
		var dc: Color = C_GREEN.lerp(C_DANGER, clampf(danger, 0.0, 1.0))
		c.draw_circle(Vector2(region_r.end.x - 20, region_r.position.y + 13), 5.0, dc)

	# --- minimap (top-right). A short canvas drops it rather than stacking it on the
	#     region strip; the panel table says so and this only draws what the table has.
	var ms: float = 132.0
	var mp: Rect2 = PL.get("minimap", Rect2())
	var blips: Array = st.get("blips", [])
	if mp.size.x > 1.0:
		c.draw_rect(mp, Color(0.03, 0.09, 0.12, 0.86))
		for bl in blips:
			if _blip_is_self(bl):
				continue
			_minimap_blip(c, mp, ms, bl)
		# route preview on the chart: above the contacts, under your own marker
		_draw_route_line(c, _route_minimap(st, sz, mp, ms), Color(0.96, 0.80, 0.34, 0.92), 1.6, 5.0, 3.5)
		for bl in blips:
			if not _blip_is_self(bl):
				continue
			_minimap_blip(c, mp, ms, bl)
		c.draw_rect(mp, Color(0.85, 0.69, 0.29, 0.5), false, 1.0)
		c.draw_string(_font, mp.position + Vector2(6, ms - 6), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_MUTED)

	# --- wind + helm panel, above the CREW row. A short canvas has no plate for it: the
	#     six helm controls then run bare across the top (see layout_for).
	_helm_panel = PL.get("helm", Rect2())
	if _helm_panel.size.x > 1.0:
		_draw_helm_panel(c, _helm_panel, st)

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

	# --- log toasts. Drawn before the DOCK line on purpose: the prompt plate is opaque
	#     and a log line must never be painted over it. The last four lines only, so the
	#     block cannot run up into the helm panel on a short window.
	var logs: Array = st.get("log", [])
	var log_n: int = mini(4, logs.size())
	for i in log_n:
		c.draw_string(_font, Vector2(16, sz.y - 268 - i * 18), String(logs[logs.size() - log_n + i]),
			HORIZONTAL_ALIGNMENT_LEFT, 420, 14, Color(0.92, 0.9, 0.8, 0.85))

	# --- docked / prompt
	var prompt: String = String(st.get("prompt", ""))
	var prompt_r: Rect2 = PL.get("prompt", Rect2())
	if prompt != "" and prompt_r.size.x > 1.0:
		c.draw_rect(prompt_r, Color(0.06, 0.12, 0.16, 0.9))
		c.draw_rect(prompt_r, C_GOLD, false, 1.5)
		c.draw_string(_font, Vector2(prompt_r.position.x, prompt_r.position.y + 25), prompt, HORIZONTAL_ALIGNMENT_CENTER, prompt_r.size.x, 18, C_TEXT)

	# --- standing with the port you are docked in: a short line under the DOCK prompt text,
	#     inside the same near-port box (its own chip when no prompt is on screen)
	if bool(st.get("at_port", false)) and prompt_r.size.x > 1.0:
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
			var bwid: float = prompt_r.size.x
			var bx: float = prompt_r.position.x
			if prompt == "":
				c.draw_rect(prompt_r, Color(0.06, 0.12, 0.16, 0.9))
				c.draw_rect(prompt_r, C_GOLD, false, 1.5)
				c.draw_string(_font, Vector2(bx + 8, prompt_r.position.y + 25), st_txt, HORIZONTAL_ALIGNMENT_CENTER, bwid - 16, 18, s_col)
			else:
				c.draw_string(_font, Vector2(bx + 10, prompt_r.position.y + 38), st_txt, HORIZONTAL_ALIGNMENT_CENTER, bwid - 20, 11, s_col)

	# --- combat banner
	if bool(st.get("in_combat", false)):
		c.draw_rect(Rect2(0, 54, sz.x, 3), C_DANGER)
		c.draw_string(_font, Vector2(sz.x * 0.5 - 60, 104), "COMBAT", HORIZONTAL_ALIGNMENT_CENTER, 120, 16, C_DANGER)

	# --- ONE COMBAT, and the sea view says so.
	#     (a) the action button's colour: gold when a press opens a fight
	var act: String = String(st.get("action", "none"))
	var actb = _touch_btns.get("board")
	if actb != null and is_instance_valid(actb):
		var live: bool = act == "engage" or act == "grapple"
		actb.add_theme_color_override("font_color", C_GOLD if live else C_TEXT)
	# (b) the range readout: the number the ENGAGE rule and the step-6 card both speak.
	#     Sits in the free band between the region strip and the minimap.
	var edist: float = _num(st.get("enemy_dist_m", -1.0), -1.0)
	var erange: float = _num(st.get("engage_range", 400.0), 400.0)
	if edist >= 0.0 and erange > 0.0:
		var in_r: bool = edist < erange
		var chip: Rect2 = PL.get("enemy", Rect2())
		var xr: float = chip.position.x
		if chip.size.x > 1.0:
			c.draw_rect(chip, C_BG_SOFT)
			c.draw_string(_font, Vector2(xr, chip.position.y + 18), "ENEMY  %d m" % int(round(edist)),
				HORIZONTAL_ALIGNMENT_RIGHT, 144, 14, C_GOLD if in_r else C_MUTED)
	# (c) the muted prompt: inside 400 m the water itself says ENGAGE, so the player
	#     learns that the fight moved to the side view without reading a button.
	var ep: String = String(st.get("engage_prompt", ""))
	if ep != "" and dialog.is_empty():
		var pw: float = clampf(sz.x - 810.0, 180.0, 460.0)
		var px0: float = maxf(8.0, sz.x - 270.0 - pw)
		var py0: float = sz.y - 216.0
		c.draw_rect(Rect2(px0, py0, pw, 36), Color(0.05, 0.11, 0.15, 0.55))
		c.draw_rect(Rect2(px0, py0, pw, 36), Color(C_MUTED.r, C_MUTED.g, C_MUTED.b, 0.45), false, 1.0)
		c.draw_string(_font, Vector2(px0, py0 + 24), ep, HORIZONTAL_ALIGNMENT_CENTER, pw, 15,
			Color(C_MUTED.r + 0.10, C_MUTED.g + 0.10, C_MUTED.b + 0.08, 0.95))
	# (d) the one line under the action button: why BOARD does nothing, or what ENGAGE
	#     will do, or how long the BREAK OFF reload has left.
	var ehint: String = String(st.get("action_hint", ""))
	if ehint != "":
		c.draw_string(_font, Vector2(sz.x - 258.0, sz.y - 34.0), ehint,
			HORIZONTAL_ALIGNMENT_RIGHT, 210, 11, C_MUTED)

	# --- one-line tip (14 px): in irons, or AUTO-HELM fighting the step-6 chase. Parent
	#     publishes hud_state()["tip"]; it is drawn under the top bar, or under the tutorial
	#     card when the card owns that corner.
	var tip_txt: String = String(st.get("tip", ""))
	if tip_txt != "" and dialog.is_empty() and PL.get("tip", Rect2()).size.x > 1.0:
		var tip_r: Rect2 = PL["tip"]
		var tw: float = tip_r.size.x
		var tx: float = tip_r.position.x
		var ty: float = tip_r.position.y
		if main != null and main.has_method("tutorial_card_open") and bool(main.call("tutorial_card_open")):
			tx = 12.0
			ty = 306.0
		c.draw_rect(Rect2(tx, ty, tw, 24.0), Color(0.10, 0.07, 0.05, 0.92))
		c.draw_rect(Rect2(tx, ty, 3.0, 24.0), C_DANGER)
		c.draw_rect(Rect2(tx, ty, tw, 24.0), Color(0.85, 0.45, 0.3, 0.6), false, 1.0)
		c.draw_string(_font_bold, Vector2(tx + 10, ty + 17.0), tip_txt,
			HORIZONTAL_ALIGNMENT_LEFT, tw - 20.0, 14, Color(0.95, 0.86, 0.62))

	# Dock / DIG visibility is state, so it is synced in _process() by _sync_visibility(),
	# not here: a drawing pass must never be what decides whether a control is tappable.
	if bool(st.get("dig_ready", false)) and dialog.is_empty():
		c.draw_string(_font_bold, Vector2(sz.x * 0.5 - 150, sz.y * 0.5 + 120), "X marks the sand — DIG [F]", HORIZONTAL_ALIGNMENT_CENTER, 300, 16, Color(0.95, 0.85, 0.45))

	# --- whaling: a surfaced whale in reach, the range she is at, and the iron. The
	#     button and the strip appear together and vanish when she sounds.
	var whale_txt: String = String(st.get("whale_hint", ""))
	if whale_txt != "" and dialog.is_empty() and not bool(st.get("in_combat", false)) and PL.get("whale", Rect2()).size.x > 1.0:
		var whale_r: Rect2 = PL["whale"]
		var hw: float = whale_r.size.x
		var hx: float = whale_r.position.x
		# just under the top bar, where the sea is far from the ship; while the tutorial
		# card owns the top-left the cue steps under the card, clear of every panel
		var hy: float = whale_r.position.y
		if main != null and main.has_method("tutorial_card_open") and bool(main.call("tutorial_card_open")):
			hx = 12.0
			hy = 278.0
		c.draw_rect(Rect2(hx, hy, hw, 26.0), Color(0.05, 0.11, 0.14, 0.9))
		c.draw_rect(Rect2(hx, hy, 3.0, 26.0), C_GOLD)
		c.draw_rect(Rect2(hx, hy, hw, 26.0), Color(0.85, 0.69, 0.29, 0.5), false, 1.0)
		c.draw_string(_font_bold, Vector2(hx + 10, hy + 18.0), whale_txt,
			HORIZONTAL_ALIGNMENT_CENTER, hw - 20.0, 15, C_GOLD)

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

# ------------------------------------------------------- wave 6: helm, course and route preview

func _course_act(kind: String, arg: Variant = null) -> void:
	match kind:
		"nudge":
			if main != null and main.has_method("_course_nudge"):
				main.call("_course_nudge", float(arg))
			else:
				course_nudge.emit(float(arg))
		"auto":
			var on: bool = bool(arg)
			if main != null and main.has_method("_course_autopilot"):
				main.call("_course_autopilot", on)
			else:
				course_autopilot.emit(on)
		"set":
			if main != null and main.has_method("_course_set"):
				main.call("_course_set")
			else:
				course_set_course.emit()


## Route preview. The parent publishes `hud_state()["route"]` in one of two shapes:
##   {"points": [Vector2 ...] screen space, "rel": [Vector2 ...] blip units (metres / 700)}
##   [Vector2 ...]  screen space only — the minimap then derives its own copy
## Any entry may also be a {"p": Vector2} Dictionary. Missing or odd shapes read as "no
## route", so the HUD never crashes on a half-wired state.
func _route_raw(st: Dictionary, key: String) -> Array:
	var raw: Variant = st.get("route", null)
	if raw is Dictionary:
		raw = (raw as Dictionary).get(key, (raw as Dictionary).get("pts", []))
	var out: Array = []
	if not (raw is Array):
		return out
	for e in (raw as Array):
		if e is Vector2:
			out.append(e)
		elif e is Dictionary and (e as Dictionary).get("p", null) is Vector2:
			out.append((e as Dictionary)["p"])
	return out


## Screen-space polyline, clamped inside the viewport so a mark at the edge stays visible.
func _route_screen(st: Dictionary, sz: Vector2) -> Array:
	var out: Array = []
	var pad: float = 8.0
	for e in _route_raw(st, "points"):
		var p: Vector2 = e
		out.append(Vector2(clampf(p.x, pad, maxf(pad, sz.x - pad)), clampf(p.y, pad, maxf(pad, sz.y - pad))))
	return _dedupe(out)


## The same polyline in minimap pixels. Blip units win when the parent supplies them; without
## them the viewport half-width stands in for the minimap's 700 m radius.
func _route_minimap(st: Dictionary, sz: Vector2, mp: Rect2, ms: float) -> Array:
	var world: Array = []
	var rv: Variant = st.get("route", null)
	if rv is Dictionary and (rv as Dictionary).get("rel", null) is Array:
		for e in ((rv as Dictionary)["rel"] as Array):
			if e is Vector2:
				world.append(mp.position + Vector2(ms * 0.5, ms * 0.5) + (e as Vector2) * (ms * 0.5))
	else:
		var half: float = maxf(sz.x * 0.5, 1.0)
		for e in _route_screen(st, sz):
			var rel: Vector2 = ((e as Vector2) - sz * 0.5) / half
			world.append(mp.position + Vector2(ms * 0.5, ms * 0.5) + rel * (ms * 0.5))
	var out: Array = []
	for e in world:
		var p: Vector2 = e
		out.append(Vector2(clampf(p.x, mp.position.x + 2.0, mp.end.x - 2.0),
			clampf(p.y, mp.position.y + 2.0, mp.end.y - 2.0)))
	return _dedupe(out)


func _dedupe(pts: Array) -> Array:
	var out: Array = []
	for e in pts:
		var p: Vector2 = e
		if out.is_empty() or (out[out.size() - 1] as Vector2).distance_to(p) > 0.75:
			out.append(p)
	return out


## Split a polyline into the dash segments of a `dash`/`gap` pattern, measured along the path
## so the rhythm does not restart on every vertex.
func _dashed_segments(pts: Array, dash: float, gap: float) -> Array:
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
				out.append([a + dirv * t, a + dirv * (t + take)])
				t += take
			else:
				t += minf(period - pat, seg - t)
		walked += seg
	return out


## A flat arrow head of the given size pointing along `dir`, tip at `tip`.
func _arrow_head(tip: Vector2, dir: Vector2, size: float) -> PackedVector2Array:
	var d: Vector2 = dir
	if d.length() < 0.0001:
		d = Vector2.RIGHT
	else:
		d = d.normalized()
	var side := Vector2(-d.y, d.x)
	return PackedVector2Array([tip, tip - d * size + side * size * 0.55, tip - d * size - side * size * 0.55])


func _draw_route_line(c: CanvasItem, pts: Array, col: Color, width: float, dash: float, gap: float) -> void:
	if pts.size() < 2:
		return
	for s in _dashed_segments(pts, dash, gap):
		c.draw_line(s[0], s[1], col, width, true)
	var tip: Vector2 = pts[pts.size() - 1]
	var prev: Vector2 = pts[pts.size() - 2]
	c.draw_colored_polygon(_arrow_head(tip, tip - prev, 11.0), col)
	c.draw_circle(pts[0], 2.6, col)
	c.draw_arc(tip, 7.0, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.55), 1.2)


# --------------------------------------------------------------- wind + helm panel (above CREW)

## 534 x 126, right-anchored, ending 2 px above the CREW row (y 322 on the 1280x800 target).
## It sits between the minimap (bottom edge 194) and CREW (top edge 324), so it covers water
## only, never another panel.
func _helm_panel_rect(sz: Vector2) -> Rect2:
	# Delegates to the layout table so the drawn panel, the published rect and the suite
	# cannot disagree. (At 1280x800 that is still 734, 196, 534 x 126.)
	return layout_for(sz)["helm"]


func _helm_values(st: Dictionary) -> Dictionary:
	var wf: Variant = st.get("wind", {})
	var wind_dir := Vector2(1, 0)
	var wind_speed: float = 0.0
	if wf is Dictionary:
		var wd: Dictionary = wf
		if wd.get("dir", null) is Vector2:
			wind_dir = wd["dir"]
		wind_speed = _num(wd.get("speed", 0.0), 0.0)
	var kn: float = _num(st.get("speed_kn", -1.0), -1.0)
	if kn < 0.0:
		kn = _num(st.get("speed", 0.0), 0.0) * 1.9438
	var v := {
		"heading": _heading_from_state(st),
		"kn": kn,
		"point": String(st.get("point", "running")),
		"course": String(st.get("course", "")),
		"course_deg": _num(st.get("course_deg", -1.0), -1.0),
		"eta": _num(st.get("eta_s", -1.0), -1.0),
		"vmg": _num(st.get("vmg", 0.0), 0.0),
		"dist": _num(st.get("target_dist", -1.0), -1.0),
		"wind_dir": wind_dir,
		"wind_speed": wind_speed,
		"autopilot": bool(st.get("course_on", false))
	}
	return v


## Own heading: `heading` (rad) when the parent publishes it, else `course_deg`, else the
## player's own minimap blip, which main.gd already sends with p == 0.
func _heading_from_state(st: Dictionary) -> float:
	if st.get("heading", null) is float or st.get("heading", null) is int:
		return _num(st.get("heading", 0.0), 0.0)
	if st.get("course_deg", null) is float or st.get("course_deg", null) is int:
		return deg_to_rad(_num(st.get("course_deg", 0.0), 0.0))
	for e in st.get("blips", []):
		if e is Dictionary and _blip_is_self(e):
			return _num((e as Dictionary).get("hdg", 0.0), 0.0)
	return 0.0


func _blip_is_self(bl: Dictionary) -> bool:
	if bool(bl.get("self", false)):
		return true
	var p: Variant = bl.get("p", null)
	return p is Vector2 and (p as Vector2).is_zero_approx()


func _minimap_blip(c: CanvasItem, mp: Rect2, ms: float, bl: Dictionary) -> void:
	var p: Vector2 = bl.get("p", Vector2.ZERO)
	var col: Color = bl.get("c", C_TEXT)
	var bp: Vector2 = mp.position + Vector2(ms * 0.5, ms * 0.5) + p * (ms * 0.5)
	if bool(bl.get("tri", false)):
		_minimap_ship(c, bp, float(bl.get("hdg", 0.0)), col, float(bl.get("r", 3.0)), float(bl.get("len", 12.0)))
	else:
		c.draw_circle(bp, float(bl.get("r", 3.0)), col)


func _draw_helm_panel(c: CanvasItem, r: Rect2, st: Dictionary) -> void:
	var v: Dictionary = _helm_values(st)
	c.draw_rect(r, C_BG)
	c.draw_rect(Rect2(r.position, Vector2(4, r.size.y)), C_GOLD)
	c.draw_rect(r, Color(0.85, 0.69, 0.29, 0.4), false, 1.0)
	var rose := Vector2(r.position.x + 52.0, r.position.y + 63.0)
	_draw_compass(c, rose, 40.0, float(v["heading"]), v["wind_dir"], float(v["wind_speed"]))
	var tx: float = rose.x + 52.0
	c.draw_string(_font_bold, Vector2(tx, r.position.y + 26), String(v["point"]).to_upper().replace("_", " "),
		HORIZONTAL_ALIGNMENT_LEFT, 160, 13, C_GOLD)
	c.draw_string(_font, Vector2(tx, r.position.y + 46), "%.1f kn   %s" % [float(v["kn"]), _fmt_course(v)],
		HORIZONTAL_ALIGNMENT_LEFT, 160, 12, C_TEXT)
	c.draw_string(_font, Vector2(tx, r.position.y + 64), "ETA %s   VMG %.1f" % [_fmt_eta(float(v["eta"])), float(v["vmg"])],
		HORIZONTAL_ALIGNMENT_LEFT, 160, 11, C_MUTED)
	var dist_txt: String = _fmt_dist(float(v["dist"]))
	if dist_txt != "":
		c.draw_string(_font, Vector2(tx, r.position.y + 82), "TARGET  " + dist_txt,
			HORIZONTAL_ALIGNMENT_LEFT, 160, 10, Color(0.80, 0.72, 0.50))
	c.draw_string(_font, Vector2(tx, r.position.y + 102), "helm " + ("AUTO" if bool(v["autopilot"]) else "MAN"),
		HORIZONTAL_ALIGNMENT_LEFT, 160, 10, C_MUTED)


## Compass rose: the true wind arrow comes in from the rim on the bearing it blows FROM, your
## own heading runs out to the rim, and the no-go cone around the wind is outlined so the
## player can see why the helm will not point any closer.
func _draw_compass(c: CanvasItem, centre: Vector2, radius: float, heading: float, wind_dir: Vector2, wind_speed: float) -> void:
	c.draw_circle(centre, radius, Color(0.06, 0.14, 0.19, 0.62))
	c.draw_arc(centre, radius, 0.0, TAU, 40, Color(0.55, 0.68, 0.72, 0.45), 1.0)
	for i in 8:
		var a: float = TAU * float(i) / 8.0
		var d := Vector2(sin(a), -cos(a))
		c.draw_line(centre + d * (radius - 5.0), centre + d * (radius - 1.0), Color(0.55, 0.68, 0.72, 0.45), 1.0)
	for pair in [["N", 0.0], ["E", 90.0], ["S", 180.0], ["W", 270.0]]:
		var ang: float = deg_to_rad(float(pair[1]))
		var p: Vector2 = centre + Vector2(sin(ang), -cos(ang)) * (radius - 13.0)
		c.draw_string(_font, p + Vector2(-8, 4), String(pair[0]), HORIZONTAL_ALIGNMENT_CENTER, 16, 9, C_MUTED)
	var w: Vector2 = wind_dir
	if w.length() > 0.001:
		w = w.normalized()
		var from_dir: Vector2 = -w
		var cone: float = deg_to_rad(35.0)
		for sgn in [1.0, -1.0]:
			var a2: float = atan2(from_dir.x, -from_dir.y) + sgn * cone
			c.draw_line(centre + Vector2(sin(a2), -cos(a2)) * 12.0, centre + Vector2(sin(a2), -cos(a2)) * (radius - 2.0),
				Color(0.85, 0.35, 0.25, 0.45), 1.0)
		var tail: Vector2 = centre + from_dir * (radius - 7.0)
		var tip: Vector2 = centre + from_dir * (radius * 0.16)
		c.draw_line(tail, tip, C_BLUE, 2.0, true)
		var perp := Vector2(-from_dir.y, from_dir.x)
		c.draw_colored_polygon(PackedVector2Array([tip - from_dir * 8.0, tip + perp * 4.5, tip - perp * 4.5]), C_BLUE)
		c.draw_circle(tail, 2.4, C_BLUE)
		var kn: float = wind_speed * 1.9438
		c.draw_string(_font, centre + Vector2(-20, radius + 11), "%d kn" % int(round(kn)), HORIZONTAL_ALIGNMENT_CENTER, 40, 9, Color(0.55, 0.70, 0.80))
	var hd := Vector2(sin(heading), -cos(heading))
	c.draw_line(centre, centre + hd * (radius - 6.0), C_GOLD, 2.5, true)
	c.draw_circle(centre + hd * (radius - 4.0), 3.0, C_GOLD)
	c.draw_circle(centre, 2.2, Color(0.92, 0.90, 0.82))


func _fmt_course(v: Dictionary) -> String:
	var s: String = String(v.get("course", ""))
	if s != "":
		return s
	var cd: float = float(v.get("course_deg", -1.0))
	if cd >= 0.0:
		return "%d°" % int(round(fposmod(cd, 360.0)))
	return "—"


func _fmt_eta(eta: float) -> String:
	if eta < 0.0:
		return "—"
	var total: int = int(round(eta))
	if total < 60:
		return "%d s" % total
	var m: int = total / 60
	if m < 60:
		return "%d:%02d" % [m, total % 60]
	return "%dh%02d" % [m / 60, m % 60]


func _fmt_dist(d: float) -> String:
	if d < 0.0:
		return ""
	if d >= 1000.0:
		return "%.1f km" % (d / 1000.0)
	return "%d m" % int(round(d))
