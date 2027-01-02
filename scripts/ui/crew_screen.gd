extends CanvasLayer
## Crew muster screen (TAB / crew key). Canvas-drawn overlay on layer 21, above the
## chart (20) and the HUD (10).
##
## Everything here is a pure function of what the caller passes in: the crew array,
## the ship state and a small state dict (purse, loot, rations_ratio...). No autoloads,
## no prints, no input handling - the orchestrator owns the key and calls open()/close().
##
## All arithmetic comes from scripts/crew/roster.gd; this file only lays the numbers out.
##
## API
##   open(crew, ship, state)     show the panel and fill it
##   close()                     hide it
##   is_open() -> bool
##   refresh(crew, ship, state)  refill while visible
##   stations_of(crew) -> Dictionary   station -> headcount (roster passthrough)
##
## State keys the panel reads (all optional, sensible fallbacks):
##   "gold"            purse to split (falls back to ship.gold)
##   "recent_loot"     gold taken in the last days, calms a mutiny (default 0)
##   "rations_ratio"   0..1 of the food store; when absent it is derived from
##                     rations_days() against a seven-day target

const Roster = preload("res://scripts/crew/roster.gd")

const C_BG := Color(0.03, 0.07, 0.10, 0.94)
const C_BG_SOFT := Color(0.04, 0.08, 0.11, 0.55)
const C_ROW_A := Color(0.06, 0.10, 0.13, 0.90)
const C_ROW_B := Color(0.05, 0.09, 0.12, 0.90)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_GOLD_DIM := Color(0.85, 0.69, 0.29, 0.35)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_DIM := Color(0.40, 0.45, 0.46)
const C_RED := Color(0.78, 0.29, 0.24)
const C_GREEN := Color(0.40, 0.72, 0.45)
const C_BLUE := Color(0.27, 0.55, 0.72)
const C_DANGER := Color(0.85, 0.35, 0.25)

const ROW_H := 64.0
const MAX_ROWS := 10
const MARGIN := 16.0
const SIDE_W := 284.0
## 64 px close target 24 px in from the corner. The body starts at the button's
## bottom edge (24 + 64 = 88): 10 rows of 64 px then still fit a 1280x800 canvas
## with the muster strip below them (88 + 640 + 8 + 58 = 794).
const CLOSE_PX := 64.0
const CLOSE_INSET := 24.0
const BODY_TOP := 88.0
const MUSTER_H := 58.0
const GAP := 8.0
const BOTTOM := 4.0
const SKILL_KEYS := ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]
const SKILL_MARKS := ["SAI", "GUN", "CAR", "FIG", "COO", "CHA"]

var _roster = Roster.new()
var crew: Array = []
var ship: Dictionary = {}
var state: Dictionary = {}
var _open: bool = false
var _root: Control
var _block: Control
var _font: Font
var _font_bold: Font

func _ready() -> void:
	layer = 21
	# keep the state if open() was called before the node entered the tree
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
	_root.draw.connect(_draw_screen)
	# The crew screen is a modal: an invisible full-screen STOP under its own drawing
	# keeps the HUD buttons behind it (layer 10) from being pressed while it is open.
	# Without this a tap on the panel's empty water hit the CREW / CHART / ZOOM row
	# underneath and opened whatever was there.
	_block = Control.new()
	_block.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_block.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_block)
	# Touch-first: the screen could only be left with ESC or the CREW toggle. Add a real
	# 64 px close target so it always has a visible way out.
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
	close_btn.pressed.connect(close)
	add_child(close_btn)

# ---------------------------------------------------------------------------
# API
# ---------------------------------------------------------------------------

func open(p_crew: Array, p_ship: Dictionary, p_state: Dictionary) -> void:
	refresh(p_crew, p_ship, p_state)
	_open = true
	visible = true
	_redraw()

func close() -> void:
	_open = false
	visible = false

func is_open() -> bool:
	return _open

func refresh(p_crew: Array, p_ship: Dictionary, p_state: Dictionary) -> void:
	crew = p_crew if p_crew != null else []
	ship = p_ship if p_ship != null else {}
	state = p_state if p_state != null else {}
	_redraw()

## Station -> headcount, straight from the roster module so the key handler and the
## panel can never disagree.
func stations_of(p_crew: Array) -> Dictionary:
	return _roster.station_counts(p_crew)

func _redraw() -> void:
	if _root != null:
		_root.queue_redraw()

# ---------------------------------------------------------------------------
# layout
# ---------------------------------------------------------------------------

func _living() -> Array:
	var out: Array = []
	for entry in crew:
		if typeof(entry) == TYPE_DICTIONARY:
			if float(entry.get("health", 1.0)) > Roster.DEAD_HEALTH:
				out.append(entry)
	return out

func _draw_screen() -> void:
	var c: Control = _root
	if c == null:
		return
	var sz: Vector2 = c.size
	if sz.x < 640.0 or sz.y < 480.0:
		return

	# --- backdrop
	c.draw_rect(Rect2(0, 0, sz.x, sz.y), C_BG)
	c.draw_rect(Rect2(0, 0, sz.x, 54), Color(0.04, 0.08, 0.11, 0.98))
	c.draw_rect(Rect2(0, 54, sz.x, 2), C_GOLD_DIM)

	var lay: Dictionary = layout_for(sz)
	_draw_header(c, sz, int(lay["visible"]))
	_draw_roster(c, lay["roster"])
	_draw_side(c, lay["side"])
	_draw_muster(c, lay["muster"])

## Panel geometry for a viewport. One source of truth for the drawing and for anything
## that wants to hit-test a row: 64 px rows, at most ten of them, the side column on the
## right and the muster strip pinned under the roster. A short window shows fewer rows
## instead of pushing the muster strip off screen.
func layout_for(sz: Vector2) -> Dictionary:
	var rows_fit: int = int(floor((sz.y - BODY_TOP - GAP - MUSTER_H - BOTTOM) / ROW_H))
	var visible: int = clampi(rows_fit, 1, MAX_ROWS)
	var roster := Rect2(MARGIN, BODY_TOP, sz.x - MARGIN * 2.0 - SIDE_W - MARGIN, ROW_H * float(visible))
	var muster_y: float = minf(roster.position.y + roster.size.y + GAP, sz.y - MUSTER_H - BOTTOM)
	# the side column stops above the muster strip: ending it at the screen bottom put
	# its last 20 px under the muster plate
	var side := Rect2(sz.x - MARGIN - SIDE_W + 4.0, BODY_TOP, SIDE_W - 8.0, maxf(120.0, muster_y - GAP - BODY_TOP))
	return {
		"roster": roster,
		"side": side,
		"muster": Rect2(MARGIN, muster_y, sz.x - MARGIN * 2.0, MUSTER_H),
		# 64 px close target, 24 px in from the top-right corner — the chart's numbers.
		"close": Rect2(sz.x - CLOSE_INSET - CLOSE_PX, CLOSE_INSET, CLOSE_PX, CLOSE_PX),
		"visible": visible
	}

# ---------------------------------------------------------------------------
# header
# ---------------------------------------------------------------------------

func _draw_header(c: Control, sz: Vector2, visible_rows: int) -> void:
	c.draw_string(_font_bold, Vector2(MARGIN + 4, 36), "CREW", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, C_GOLD)
	var ship_name := String(ship.get("name", ""))
	var hull_class := String(ship.get("def_id", "")).capitalize()
	var living: int = _living().size()
	var line := "no ship"
	if ship_name != "":
		line = ship_name
		if hull_class != "":
			line += " · " + hull_class
	c.draw_string(_font, Vector2(MARGIN + 108, 34), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, C_TEXT)
	var shown := ""
	if crew.size() > visible_rows:
		shown = " · first %d shown" % visible_rows
	c.draw_string(_font, Vector2(MARGIN + 108, 48),
		"%d aboard · %d berths · %d dead%s" % [living, int(ship.get("crew_max", 0)), crew.size() - living, shown],
		HORIZONTAL_ALIGNMENT_LEFT, 420, 10, C_MUTED)
	var clock := String(state.get("clock", ""))
	if clock != "":
		# right-aligned into the slot that ends left of the close button, so the button
		# never sits on the day/clock line
		var slot_w: float = 220.0
		var slot_x: float = sz.x - CLOSE_INSET - CLOSE_PX - 24.0 - slot_w
		c.draw_string(_font, Vector2(slot_x, 34), "DAY %d · %s" % [int(state.get("day", 1)), clock],
			HORIZONTAL_ALIGNMENT_RIGHT, slot_w, 14, C_MUTED)

# ---------------------------------------------------------------------------
# roster rows
# ---------------------------------------------------------------------------

func _draw_roster(c: Control, r: Rect2) -> void:
	var x: float = r.position.x
	var y: float = r.position.y
	var w: float = r.size.x
	var h: float = r.size.y
	c.draw_rect(r, Color(0.03, 0.06, 0.09, 0.55))
	c.draw_rect(r, Color(0.85, 0.69, 0.29, 0.20), false, 1.0)

	var shown: int = mini(crew.size(), mini(MAX_ROWS, int(round(h / ROW_H))))
	for i in shown:
		var row: Dictionary = crew[i] if typeof(crew[i]) == TYPE_DICTIONARY else {}
		_draw_row(c, row, Rect2(x, y + float(i) * ROW_H, w, ROW_H), i)
	if shown < MAX_ROWS:
		var rest_y: float = y + float(shown) * ROW_H + 28.0
		if crew.is_empty():
			c.draw_string(_font, Vector2(x + 24.0, rest_y), "No crew aboard. A captain alone is a target.",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 14, C_MUTED)
		else:
			c.draw_string(_font, Vector2(x + 24.0, rest_y), "%d more below the hatch - the list shows ten." % (crew.size() - shown),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_DIM)

func _draw_row(c: Control, row: Dictionary, r: Rect2, index: int) -> void:
	var base: Color = C_ROW_A if index % 2 == 0 else C_ROW_B
	var dead: bool = float(row.get("health", 1.0)) <= Roster.DEAD_HEALTH
	if dead:
		base = Color(0.10, 0.05, 0.05, 0.92)
	c.draw_rect(r, base)
	c.draw_line(r.position + Vector2(0, r.size.y), r.position + Vector2(r.size.x, r.size.y), Color(0.85, 0.69, 0.29, 0.10), 1.0)
	c.draw_line(r.position + Vector2(0, 0), r.position + Vector2(0, r.size.y), Color(0.85, 0.69, 0.29, 0.25), 2.0)

	# --- portrait
	_draw_bust(c, Rect2(r.position + Vector2(6, 6), Vector2(52, 52)), row.get("look", {}),
		clampf(float(row.get("drunk", 0.0)), 0.0, 1.0))

	var name_pos := r.position + Vector2(68, 20)
	c.draw_string(_font_bold, name_pos, String(row.get("name", "Nameless")),
		HORIZONTAL_ALIGNMENT_LEFT, 176, 15, C_DIM if dead else C_TEXT)
	var sub := "%s · %s" % [String(row.get("archetype", "sailor")).capitalize(), _trait_name(row)]
	c.draw_string(_font, r.position + Vector2(68, 34), sub, HORIZONTAL_ALIGNMENT_LEFT, 180, 10, C_MUTED)

	# injury line, or the drunk marker, or nothing
	var injury := String(row.get("injury", "none"))
	var drunk: float = float(row.get("drunk", 0.0))
	var foot := ""
	var foot_col: Color = C_MUTED
	if dead:
		foot = "DEAD · %s" % _injury_name(injury)
		foot_col = C_RED
	elif injury != "none" and injury != "":
		foot = _roster.wound_penalty_summary(row)
		foot_col = C_DANGER
	elif drunk > Roster.DRUNK_VISIBLE:
		foot = "DRUNK %d %%" % int(round(drunk * 100.0))
		foot_col = C_GOLD
	elif String(row.get("trait", "")) == "drunkard":
		foot = "drunkard · cask always open"
		foot_col = C_DIM
	if foot != "":
		c.draw_string(_font, r.position + Vector2(68, 48), foot, HORIZONTAL_ALIGNMENT_LEFT, 186, 10, foot_col)

	# --- six skill bars
	var sx: float = r.position.x + 258.0
	for i in SKILL_KEYS.size():
		var key: String = String(SKILL_KEYS[i])
		var bx: float = sx + float(i) * 46.0
		c.draw_string(_font, Vector2(bx, r.position.y + 16), String(SKILL_MARKS[i]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 8, C_DIM)
		var value: float = 0.0
		if not dead:
			value = float(_roster.effective_skill(row, key))
		_bar(c, Rect2(bx, r.position.y + 20, 40, 10), value, _skill_colour(value))

	# --- morale / health / loyalty
	var vx: float = sx + 282.0
	_mini_bar(c, Rect2(vx, r.position.y + 12, 92, 8), float(row.get("morale", 0.0)), C_GOLD, "MOR")
	_mini_bar(c, Rect2(vx, r.position.y + 28, 92, 8), float(row.get("health", 0.0)), C_GREEN, "HPT")
	_mini_bar(c, Rect2(vx, r.position.y + 44, 92, 8), float(row.get("loyalty", 0.0)), C_BLUE, "LOY")

	# --- station + pay
	var stx: float = vx + 108.0
	var station := String(row.get("station", "idle")).to_upper()
	if dead:
		station = "—"
	c.draw_string(_font_bold, Vector2(stx, r.position.y + 24), station,
		HORIZONTAL_ALIGNMENT_LEFT, 118, 13, C_GOLD if not dead else C_RED)
	var pay := _pay_line(row)
	c.draw_string(_font, Vector2(stx, r.position.y + 40), pay,
		HORIZONTAL_ALIGNMENT_LEFT, 130, 9, C_MUTED)
	var share_frac: float = float(row.get("share", 0.0))
	if share_frac > 0.0:
		c.draw_string(_font, Vector2(stx, r.position.y + 52), "share %d.%d %%" % [int(share_frac * 100.0), int(round(fmod(share_frac * 1000.0, 10.0)))],
			HORIZONTAL_ALIGNMENT_LEFT, 130, 9, C_DIM)

func _pay_line(row: Dictionary) -> String:
	var mode := String(row.get("pay_mode", "wage"))
	if mode == "share":
		return "no wage"
	return "%d g / day" % int(round(float(row.get("wage", 0.0))))

# ---------------------------------------------------------------------------
# side column: provisions, purse, mutiny, split
# ---------------------------------------------------------------------------

func _draw_side(c: Control, r: Rect2) -> void:
	var x: float = r.position.x
	var y: float = r.position.y
	var w: float = r.size.x
	c.draw_rect(r, C_BG_SOFT)
	c.draw_rect(Rect2(x, y, 3, r.size.y), C_GOLD_DIM)

	var living: Array = _living()
	var rations: Dictionary = _roster.rations_days(living, float(ship.get("rations", 0.0)), float(ship.get("water_store", 0.0)))
	var days: float = float(rations["days"])
	var water_days: float = float(rations["water_days"])
	var ratio: float = _rations_ratio(days)

	var ty: float = y + 24.0
	c.draw_string(_font_bold, Vector2(x + 16, ty), "PROVISIONS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_GOLD)
	_side_line(c, x, ty + 20.0, "Rations left", "%s days" % _one_dec(days), _store_colour(days, 7.0))
	_side_line(c, x, ty + 36.0, "Water left", "%s days" % _one_dec(water_days), _store_colour(water_days, 7.0))
	_side_line(c, x, ty + 52.0, "Rum to issue", "%s units" % _one_dec(float(rations["rum_substitute"])), C_TEXT)
	var wage_bill: float = _wage_bill(living)
	_side_line(c, x, ty + 68.0, "Wage bill", "%d g / day" % int(round(wage_bill)), C_TEXT)
	_side_line(c, x, ty + 84.0, "In the purse", "%d g" % int(round(_purse())), C_GOLD)

	# --- mutiny
	var my: float = ty + 108.0
	c.draw_rect(Rect2(x + 12, my - 14.0, w - 24.0, 1), Color(0.85, 0.69, 0.29, 0.18))
	c.draw_string(_font_bold, Vector2(x + 16, my + 4.0), "MUTINY RISK", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_GOLD)
	var risk: float = float(_roster.mutiny_risk(crew, _purse(), ratio, float(state.get("recent_loot", 0.0))))
	_bar(c, Rect2(x + 16, my + 12.0, w - 60.0, 16), risk, _risk_colour(risk))
	c.draw_string(_font_bold, Vector2(x + w - 58.0, my + 25.0), "%d %%" % int(round(risk * 100.0)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, _risk_colour(risk))
	var whisper := _risk_word(risk)
	c.draw_string(_font, Vector2(x + 16, my + 40.0), whisper, HORIZONTAL_ALIGNMENT_LEFT, w - 32.0, 10, C_MUTED)

	# --- split
	var py: float = my + 56.0
	c.draw_rect(Rect2(x + 12, py - 14.0, w - 24.0, 1), Color(0.85, 0.69, 0.29, 0.18))
	c.draw_string(_font_bold, Vector2(x + 16, py + 4.0), "SHARES AND WAGES", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_GOLD)
	var split: Array = _roster.share_cut(crew, _purse())
	var wage_count: int = 0
	var share_count: int = 0
	var wage_paid: float = 0.0
	var share_paid: float = 0.0
	for row in split:
		if String(row["pay_mode"]) == "share":
			share_count += 1
			share_paid += float(row["pay"])
		else:
			wage_count += 1
			wage_paid += float(row["pay"])
	var cap: float = float(_roster.captain_cut(crew, _purse()))
	_side_line(c, x, py + 22.0, "Wage %d" % wage_count, "%d g" % int(round(wage_paid)), C_TEXT)
	_side_line(c, x, py + 38.0, "Share %d" % share_count, "%d g" % int(round(share_paid)), C_TEXT)
	_side_line(c, x, py + 54.0, "Captain", "%d g" % int(round(cap)), C_GOLD)
	_side_line(c, x, py + 70.0, "Crew total", "%d g" % int(round(wage_paid + share_paid)), C_TEXT)
	c.draw_string(_font, Vector2(x + 16, py + 88.0), "Shares are cut from the prize, wages from the purse.",
		HORIZONTAL_ALIGNMENT_LEFT, w - 32.0, 9, C_DIM)

	# --- foot of the column
	var fy: float = py + 112.0
	c.draw_rect(Rect2(x + 12, fy - 14.0, w - 24.0, 1), Color(0.85, 0.69, 0.29, 0.18))
	c.draw_string(_font, Vector2(x + 16, fy), "%d living · %d off pay" % [_living().size(), _off_pay(crew)],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)
	c.draw_string(_font, Vector2(x + 16, fy + 16.0), "Healthy: %d   wounded: %d   drunk: %d" % [_count_healthy(crew), _count_injured(crew), _count_drunk(crew)],
		HORIZONTAL_ALIGNMENT_LEFT, w - 32.0, 10, C_MUTED)

func _side_line(c: Control, x: float, y: float, label: String, value: String, col: Color) -> void:
	c.draw_string(_font, Vector2(x + 16, y), label, HORIZONTAL_ALIGNMENT_LEFT, 140, 11, C_MUTED)
	c.draw_string(_font, Vector2(x + 120, y), value, HORIZONTAL_ALIGNMENT_RIGHT, 128, 11, col)

func _store_colour(days: float, target: float) -> Color:
	if days >= target:
		return C_GREEN
	if days >= target * 0.4:
		return C_GOLD
	return C_DANGER

func _risk_colour(risk: float) -> Color:
	if risk < 0.25:
		return C_GREEN
	if risk < 0.5:
		return C_GOLD
	if risk < 0.75:
		return C_DANGER
	return C_RED

func _risk_word(risk: float) -> String:
	if risk < 0.12:
		return "Steady hands. They sing at the capstan."
	if risk < 0.3:
		return "Grumbling in the fo'c'sle, nothing more."
	if risk < 0.5:
		return "Eyes on the captain's cabin. Watch the rum."
	if risk < 0.75:
		return "Knives are being whetted below decks."
	return "One more empty belly and the ship changes hands."

# ---------------------------------------------------------------------------
# bottom strip: muster stations + hint
# ---------------------------------------------------------------------------

func _draw_muster(c: Control, r: Rect2) -> void:
	var y: float = r.position.y
	var x: float = r.position.x
	var w: float = r.size.x
	c.draw_rect(r, Color(0.05, 0.09, 0.12, 0.92))
	c.draw_rect(Rect2(x, y, 3, r.size.y), C_GOLD_DIM)
	c.draw_string(_font_bold, Vector2(x + 16, y + 20), "Muster stations", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_GOLD)
	var counts: Dictionary = stations_of(crew)
	var cx: float = x + 16.0
	for station in Roster.STATIONS:
		var n: int = int(counts.get(station, 0))
		var chip := "%s %d" % [String(station).to_upper(), n]
		var col: Color = C_TEXT if n > 0 else C_DIM
		c.draw_string(_font, Vector2(cx, y + 42.0), chip, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
		cx += 86.0
	c.draw_string(_font, Vector2(x + w - 320.0, y + 42.0), "crew screen closes with ESC",
		HORIZONTAL_ALIGNMENT_RIGHT, 304, 11, C_MUTED)

# ---------------------------------------------------------------------------
# procedural bust (2D, canvas primitives, no textures)
# ---------------------------------------------------------------------------

func _draw_bust(c: Control, r: Rect2, look_v: Variant, drunk: float = 0.0) -> void:
	var look: Dictionary = look_v if typeof(look_v) == TYPE_DICTIONARY else {}
	var skin: Color = _col(look.get("skin", "#c8946a"), Color(0.78, 0.58, 0.42))
	var hair: Color = _col(look.get("hair", "#3a2418"), Color(0.23, 0.14, 0.09))
	var shirt: Color = _col(look.get("shirt", "#7a3b2e"), Color(0.48, 0.23, 0.18))
	var style := String(look.get("hair_style", "short"))
	var hat := String(look.get("hat", "none"))
	var beard: float = clampf(float(look.get("beard", 0.0)), 0.0, 1.0)
	var cx: float = r.position.x + r.size.x * 0.5
	var cy: float = r.position.y

	# frame + backdrop
	c.draw_rect(r, Color(0.09, 0.13, 0.16, 0.95))
	c.draw_rect(r, Color(0.85, 0.69, 0.29, 0.18), false, 1.0)

	# hood sits behind the head
	if hat == "hood":
		c.draw_circle(Vector2(cx, cy + 24.0), 17.0, shirt.darkened(0.35))
		c.draw_circle(Vector2(cx, cy + 26.0), 14.0, Color(0.12, 0.14, 0.16, 0.9))

	# shoulders
	c.draw_circle(Vector2(r.position.x + 10.0, cy + 46.0), 9.0, shirt)
	c.draw_circle(Vector2(r.position.x + 42.0, cy + 46.0), 9.0, shirt)
	c.draw_rect(Rect2(r.position.x + 6.0, cy + 38.0, 40.0, 12.0), shirt)
	c.draw_line(Vector2(cx, cy + 40.0), Vector2(cx, cy + 50.0), shirt.darkened(0.25), 1.5)

	# neck and head
	c.draw_rect(Rect2(cx - 4.0, cy + 31.0, 8.0, 9.0), skin.darkened(0.14))
	c.draw_circle(Vector2(cx, cy + 22.0), 11.0, skin)
	c.draw_rect(Rect2(cx - 7.5, cy + 22.0, 15.0, 8.0), skin)
	c.draw_circle(Vector2(cx - 11.0, cy + 23.0), 2.2, skin.darkened(0.10))
	c.draw_circle(Vector2(cx + 11.0, cy + 23.0), 2.2, skin.darkened(0.10))

	# hair
	_draw_hair(c, style, Vector2(cx, cy + 21.0), hair)

	# beard over the jaw, under the mouth
	if beard > 0.04:
		var bh: float = 5.0 + 4.0 * beard
		c.draw_rect(Rect2(cx - 8.5, cy + 26.0, 17.0, bh), hair.darkened(0.08))
		c.draw_circle(Vector2(cx, cy + 26.0 + bh), 6.0, hair.darkened(0.08))

	# face, forward: two symmetric eyes, a brow each, a mouth
	c.draw_circle(Vector2(cx - 4.0, cy + 21.0), 1.7, Color(0.12, 0.10, 0.08))
	c.draw_circle(Vector2(cx + 4.0, cy + 21.0), 1.7, Color(0.12, 0.10, 0.08))
	c.draw_line(Vector2(cx - 7.0, cy + 18.0), Vector2(cx - 2.0, cy + 18.4), hair.darkened(0.3), 1.2)
	c.draw_line(Vector2(cx + 2.0, cy + 18.4), Vector2(cx + 7.0, cy + 18.0), hair.darkened(0.3), 1.2)
	c.draw_line(Vector2(cx - 2.6, cy + 29.5), Vector2(cx + 2.6, cy + 29.5), Color(0.22, 0.10, 0.08), 1.4)

	# hat on top
	_draw_hat(c, hat, Vector2(cx, cy), shirt, hair)

	# drunk wash: the eyes go glassy, the panel says it anyway
	if drunk > Roster.DRUNK_VISIBLE:
		c.draw_rect(r, Color(0.85, 0.55, 0.20, 0.12))
		c.draw_circle(Vector2(cx - 4.0, cy + 21.0), 2.6, Color(0.85, 0.55, 0.20, 0.55))
		c.draw_circle(Vector2(cx + 4.0, cy + 21.0), 2.6, Color(0.85, 0.55, 0.20, 0.55))

func _draw_hair(c: Control, style: String, head: Vector2, hair: Color) -> void:
	match style:
		"shaved":
			c.draw_arc(head + Vector2(0, -1), 10.6, PI * 1.08, PI * 1.92, 14, hair, 2.5)
		"long":
			c.draw_arc(head, 10.8, PI * 0.95, PI * 2.05, 18, hair, 6.0)
			c.draw_rect(Rect2(head.x - 13.5, head.y + 2.0, 5.0, 20.0), hair)
			c.draw_rect(Rect2(head.x + 8.5, head.y + 2.0, 5.0, 20.0), hair)
		"braid":
			c.draw_arc(head, 10.8, PI * 0.95, PI * 2.05, 18, hair, 6.0)
			c.draw_line(Vector2(head.x + 10.0, head.y + 6.0), Vector2(head.x + 12.0, head.y + 19.0), hair, 4.0)
			c.draw_circle(Vector2(head.x + 12.0, head.y + 20.0), 2.8, hair)
		"bun":
			c.draw_arc(head, 10.8, PI * 0.95, PI * 2.05, 18, hair, 5.5)
			c.draw_circle(Vector2(head.x, head.y - 12.0), 5.0, hair)
		"dreads":
			c.draw_arc(head, 10.8, PI * 0.95, PI * 2.05, 18, hair, 5.0)
			for i in 5:
				var dx: float = -8.0 + float(i) * 4.0
				c.draw_line(Vector2(head.x + dx, head.y - 6.0), Vector2(head.x + dx, head.y + 8.0), hair, 2.4)
		"topknot":
			c.draw_arc(head, 10.8, PI * 0.95, PI * 2.05, 18, hair, 5.0)
			c.draw_circle(Vector2(head.x, head.y - 13.0), 3.4, hair)
			c.draw_line(Vector2(head.x, head.y - 10.0), Vector2(head.x, head.y - 6.0), hair, 2.0)
		_:
			c.draw_arc(head, 10.8, PI * 1.0, PI * 2.0, 16, hair, 5.5)

func _draw_hat(c: Control, hat: String, origin: Vector2, shirt: Color, hair: Color) -> void:
	var cx: float = origin.x
	var top: float = origin.y + 11.0
	match hat:
		"bandana":
			c.draw_rect(Rect2(cx - 11.0, top + 1.0, 22.0, 6.0), shirt.darkened(0.20))
			c.draw_circle(Vector2(cx + 11.5, top + 4.0), 2.6, shirt.darkened(0.20))
			c.draw_line(Vector2(cx - 11.0, top + 6.2), Vector2(cx + 11.0, top + 6.2), shirt.darkened(0.45), 1.0)
		"cap":
			c.draw_arc(Vector2(cx, top + 3.0), 11.0, PI, TAU, 16, shirt.darkened(0.30), 5.0)
			c.draw_rect(Rect2(cx - 13.0, top + 2.0, 26.0, 3.0), Color(0.20, 0.18, 0.14))
		"tricorn":
			c.draw_colored_polygon(PackedVector2Array([
				Vector2(cx - 15.0, top + 5.0), Vector2(cx, top - 7.0),
				Vector2(cx + 15.0, top + 5.0), Vector2(cx, top + 1.5)
			]), Color(0.14, 0.13, 0.11))
			c.draw_line(Vector2(cx - 15.0, top + 5.0), Vector2(cx + 15.0, top + 5.0), Color(0.62, 0.55, 0.34), 1.0)
		"captain":
			c.draw_colored_polygon(PackedVector2Array([
				Vector2(cx - 16.0, top + 6.0), Vector2(cx, top - 9.0),
				Vector2(cx + 16.0, top + 6.0), Vector2(cx, top + 2.0)
			]), Color(0.11, 0.12, 0.14))
			c.draw_line(Vector2(cx - 16.0, top + 6.0), Vector2(cx + 16.0, top + 6.0), C_GOLD, 1.6)
			c.draw_circle(Vector2(cx, top - 4.0), 2.0, C_GOLD)
		"hood":
			c.draw_arc(Vector2(cx, origin.y + 22.0), 15.5, PI * 1.02, PI * 1.98, 18, shirt.darkened(0.45), 6.0)
			c.draw_rect(Rect2(cx - 15.0, origin.y + 20.0, 4.0, 12.0), shirt.darkened(0.45))
			c.draw_rect(Rect2(cx + 11.0, origin.y + 20.0, 4.0, 12.0), shirt.darkened(0.45))
		_:
			# no hat: a darker hairline keeps the crown from looking bald
			c.draw_arc(Vector2(cx, origin.y + 21.0), 10.6, PI * 1.1, PI * 1.9, 12, hair.darkened(0.15), 2.0)

# ---------------------------------------------------------------------------
# small widgets
# ---------------------------------------------------------------------------

func _bar(c: Control, r: Rect2, frac: float, col: Color) -> void:
	c.draw_rect(r, Color(0.08, 0.10, 0.12, 0.95))
	var w: float = maxf(0.0, minf(1.0, frac)) * (r.size.x - 2.0)
	if w > 0.5:
		c.draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(w, r.size.y - 2.0)), col)
	c.draw_rect(r, Color(0.45, 0.55, 0.58, 0.35), false, 1.0)

func _mini_bar(c: Control, r: Rect2, frac: float, col: Color, label: String) -> void:
	c.draw_string(_font, Vector2(r.position.x, r.position.y + 7.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, C_DIM)
	var bar_rect := Rect2(r.position + Vector2(24.0, 0.0), Vector2(r.size.x - 24.0, r.size.y))
	_bar(c, bar_rect, frac, col)

func _skill_colour(value: float) -> Color:
	if value >= 0.66:
		return C_GREEN
	if value >= 0.33:
		return C_GOLD
	return C_DANGER

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _col(value: Variant, fallback: Color) -> Color:
	if value is String:
		var s: String = String(value)
		if Color.html_is_valid(s):
			return Color(s)
	return fallback

func _trait_name(row: Dictionary) -> String:
	var trait_id := String(row.get("trait", ""))
	if trait_id == "":
		return "no trait"
	return trait_id.capitalize()

func _injury_name(injury: String) -> String:
	match injury:
		"wound":
			return "wounded"
		"lost_leg":
			return "lost a leg"
		"lost_hand":
			return "lost a hand"
		"lost_eye":
			return "lost an eye"
		"crippled":
			return "crippled"
	return "no injury"

func _one_dec(value: float) -> String:
	return "%.1f" % value

func _purse() -> float:
	if state.has("gold"):
		return maxf(0.0, float(state["gold"]))
	return maxf(0.0, float(ship.get("gold", 0.0)))

## Food store as a fraction of a seven-day full-ration target. The caller may pass
## state.rations_ratio; otherwise it is derived from the roster's own day count.
func _rations_ratio(days: float) -> float:
	if state.has("rations_ratio"):
		return clampf(float(state["rations_ratio"]), 0.0, 1.0)
	return clampf(days / 7.0, 0.0, 1.0)

func _wage_bill(living: Array) -> float:
	var bill: float = 0.0
	for entry in living:
		if String(entry.get("pay_mode", "wage")) != "share":
			bill += maxf(0.0, float(entry.get("wage", 0.0)))
	return bill

func _off_pay(crew_list: Array) -> int:
	var n: int = 0
	for entry in crew_list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if float(entry.get("health", 1.0)) <= Roster.DEAD_HEALTH:
			continue
		var mode := String(entry.get("pay_mode", "wage"))
		if mode == "share" and float(entry.get("share", 0.0)) <= 0.0:
			n += 1
	return n

func _count_healthy(crew_list: Array) -> int:
	var n: int = 0
	for entry in crew_list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if float(entry.get("health", 1.0)) <= Roster.DEAD_HEALTH:
			continue
		if String(entry.get("injury", "none")) == "none" or String(entry.get("injury", "")) == "":
			n += 1
	return n

func _count_injured(crew_list: Array) -> int:
	var n: int = 0
	for entry in crew_list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if float(entry.get("health", 1.0)) <= Roster.DEAD_HEALTH:
			continue
		var injury := String(entry.get("injury", "none"))
		if injury != "none" and injury != "":
			n += 1
	return n

func _count_drunk(crew_list: Array) -> int:
	var n: int = 0
	for entry in crew_list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if float(entry.get("drunk", 0.0)) > Roster.DRUNK_VISIBLE:
			n += 1
	return n
