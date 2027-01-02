extends CanvasLayer
## Side-view battle screen for the wave-7 duel (scripts/combat/duel.gd).
##
## COMPOSITION (wave 7b — "die sollen versetzt nebeneinander sein"): the two
## ships are NOT a mirrored lineup on one horizon. We fight from the NEAR
## waterline — low and left, 1.20x, full contrast, a foam collar and a shadow
## 1.15 hull lengths long — while the enemy lies FURTHER UP the canvas on her
## own waterline, 0.86x, drawn first and mixed 18-24 % toward the horizon
## haze, with a shorter shadow and a 0.7x wake. Two different waterlines, so
## the sea reads as a plane receding: the swell rows pack toward the horizon
## and widen toward the bottom edge. Both hulls cast a flipped reflection
## (35 % alpha over three offset copies) and a shadow on it.
## state()["layout"] publishes the numbers, state()["draw_order"] names the
## painter's order, so the composition can be checked without a renderer.
##
## A broadside is a volley: every gun gets its own muzzle flash and a smoke
## puff that drifts up-wind and expands, the balls leave on their own stagger
## (duel shots may carry a "delay" of 0..0.42 s, otherwise the screen staggers
## them itself), every miss raises a three-layer water column (white core,
## grey outer, foam ring), every hit bursts splinters, and chain shot punches
## holes in the sails. Ships are built from a hull with wales, a wale stripe,
## square gunports with lids, a bowsprit with a jib, a stern castle on tier >= 4
## hulls, masts with yards and square sails (belly shading, reef bands),
## shrouds, stays, a pennant and the enemy's colours. A 2.5 px rim light runs
## along the sunward gunwale and the underside below the waterline is darker.
## Damage reads: sail holes, deck fires that grow with sim.ship.fire, a heel
## that grows as the hull fails, recoil roll toward the firing side, a sinking
## animation at hull 0 and a struck flag with a white pennant on surrender.
## Boarding draws three grapple lines, crew figures crossing the gap and a
## clashing melee marker with a strength bar.
##
## WAVE 9 — craft. §1 lighting and volume: every hull is three vertical zones
## (sunlit upper strake +12 %, mid body, shadowed underside -22 % toward the
## water) cut at a fixed fraction of the local depth, so no fill can leave the
## silhouette; every square sail carries an elliptical belly highlight (+18 %),
## a trailing shadow lobe, a reef band at the foot and a 1 px sunward edge, and
## below `ship.sail` 0.35 it scallops and loses the highlight; masts and yards
## are a 2 px dark line with a 1 px light edge and the fighting tops are small
## ellipses; a burning ship throws a warm bounce light back onto its own hull
## (alpha 0.10..0.35 with fire). §2 a broadside: each gun's puff is a bank of
## three overlapping circles expanding 6 -> 26 px over 1.1 s on the wind
## (-13, -34) and fading 0.55 -> 0.0, the muzzle flash is a three-frame star
## (white core, yellow mid, orange outer) scaled by the gun's caliber, every
## hit shakes the world 6..14 px for 0.35 s and puts one frame of 0.35 white
## on the hull that was struck, and a sinking throws 12..18 planks under
## gravity while the hull submerges 1.4 x her beam over 3.5 s behind a foam
## burst. §3 the log plate keeps its 14 px text and three rows; it is the X
## that moves out of the near hull (the measured 34 px defect) into the open
## water and, on a narrow viewport, above the hull. §4 readability: a ghost
## damage chunk that drains over 0.6 s with a tick at the last hit and a
## numeric label, one reload pip per gun with a sweep on the gun still
## loading, a hatched boarding band with the range number riding the marker,
## and a rising smoke column for 3 s once fire passes 0.6.
## state() publishes "shake", "flash", "lighting", "smoke_circles", "planks",
## "ghost", "pips", "range_marker", "smoke_columns" and "log_clear" so none of
## this needs a renderer to be checked.
##
## Public surface (frozen by the wave-7 contract, section A):
##   open(p_duel) / close() / is_open() / tick(dt) / state()
##   press(id) for tests and the web bridge.
##
## The screen owns the duel clock while open: _process() calls tick(dt).
## Child B's duel extension is read defensively: every new method is gated on
## has_method() and every new shot key on has(), so the screen still works
## with the wave-6 duel.

const C_BG := Color(0.06, 0.09, 0.12, 0.92)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_RED := Color(0.78, 0.29, 0.24)
const C_GREEN := Color(0.40, 0.72, 0.45)
const C_BLUE := Color(0.27, 0.55, 0.72)

const C_SKY_TOP := Color(0.10, 0.16, 0.25)
const C_SKY_MID := Color(0.34, 0.32, 0.37)
const C_SKY_LOW := Color(0.62, 0.47, 0.33)
const C_HAZE := Color(0.70, 0.63, 0.54)
const C_CLOUD := Color(0.46, 0.40, 0.42)
const C_CLOUD_HI := Color(0.66, 0.55, 0.50)
const C_SEA := Color(0.10, 0.22, 0.28)
const C_SEA_FAR := Color(0.20, 0.30, 0.35)
const C_SEA_LOW := Color(0.06, 0.13, 0.18)
const C_FOAM := Color(0.86, 0.91, 0.92)
const C_RIM := Color(0.93, 0.80, 0.55)
const C_SHADOW := Color(0.07, 0.11, 0.14)
const C_REFLECT := Color(0.16, 0.24, 0.28)
const C_SPLASH_CORE := Color(0.92, 0.94, 0.94)
const C_SPLASH_GREY := Color(0.60, 0.66, 0.68)
const C_HULL_ME := Color(0.26, 0.18, 0.11)
const C_HULL_THEM := Color(0.21, 0.12, 0.11)
const C_DECK := Color(0.46, 0.35, 0.22)
const C_MAST := Color(0.32, 0.24, 0.15)
const C_SAIL := Color(0.88, 0.85, 0.76)
const C_SAIL_SHADE := Color(0.72, 0.69, 0.60)
const C_BALL := Color(0.08, 0.08, 0.10)
const C_RIG := Color(0.78, 0.75, 0.65, 0.34)
const C_TRAIL := Color(0.94, 0.90, 0.74)
const C_LOG_PLATE := Color(0.07, 0.09, 0.11, 0.82)
const C_LOG_EDGE := Color(0.36, 0.42, 0.45)
const C_LOG_SHADOW := Color(0.06, 0.06, 0.06)

# --- composition (contract §1): two waterlines, not one --------------------
const ME_ANCHOR_X: float = 0.26
const ME_ANCHOR_Y: float = 0.79
const ME_SCALE: float = 1.20
const THEM_ANCHOR_X: float = 0.77
const THEM_ANCHOR_Y: float = 0.58
const THEM_SCALE: float = 0.86
## The horizon sits on the enemy waterline: above it is sky, below it is sea.
const HORIZON_FRAC: float = 0.58
## Haze mix of the far ship toward C_HAZE; the near ship is full contrast.
const HAZE_MIX_THEM: float = 0.21
const HAZE_MIX_ME: float = 0.0

# --- depth dressing (contract §3) -----------------------------------------
const FOAM_SCALE_THEM: float = 0.7      # enemy wake/foam is smaller
const SHADOW_ME: float = 1.15           # shadow length = 1.15 hull lengths
const SHADOW_THEM: float = 0.72
const SHADOW_OFF_ME: float = 0.16
const SHADOW_OFF_THEM: float = 0.10     # shorter shadow offset for the far ship
const REFLECT_ALPHA: float = 0.35       # flipped hull reflection
const REFLECT_COPIES: int = 3           # blurred by three offset copies
const RIM_PX: float = 2.5               # sunward rim light
const SPLASH_LAYERS: int = 3            # core, outer, foam ring
const WIND_DRIFT := Vector2(-13.0, -34.0)   # smoke goes up and up-wind
const WATER_ROWS: int = 26              # perspective swell rows
const CLOUD_BANDS: int = 3
const SUN_RINGS: int = 5
const SUN_X_FRAC: float = 0.62           # the low sun, right of the near ship

const BTN_H: float = 64.0
const BTN_GAP: float = 10.0
const BTN_PAD: float = 20.0
const MIN_TOUCH: float = 48.0

const OCEAN_BAND_PATH := "res://scripts/render/ocean_band.gd"
const DELAY_MAX: float = 0.60
const LOCAL_STAGGER: float = 0.055

# --- ballistics (wave 8, contract §A1) -------------------------------------
## A ball is a parabola in SCREEN space: the chord from the firing gunport to
## the impact point, its middle lifted by `arc_h`. Both numbers come off the
## shot's range in metres, so a close action arcs tight and quick, a long one
## arcs high and slow.
const ARC_MIN: float = 18.0
const ARC_MAX: float = 90.0
const ARC_PER_M: float = 0.22
const FLIGHT_PER_M: float = 220.0
const FLIGHT_MIN: float = 0.45
const FLIGHT_MAX: float = 1.5
const TRAIL_DASHES: int = 8
const DEFAULT_RANGE_M: float = 200.0

# --- combat log plate (wave 8, contract §A2) -------------------------------
const LOG_MAX_LINES: int = 3
const LOG_FONT_PX: int = 14
const LOG_LINE_H: float = 19.0
const LOG_PAD_X: float = 10.0
const LOG_PAD_Y: float = 7.0
const LOG_PLATE_ALPHA: float = 0.82
const LOG_PLATE_RADIUS: int = 9
const LOG_BORDER_PX: int = 1
const LOG_SHADOW_PX: float = 2.0
const LOG_GAP_ABOVE_BTNS: float = 16.0
const LOG_MIN_W: float = 260.0
const LOG_X: float = 22.0
const LOG_CLEAR_MARGIN: float = 10.0   # wave 9: air around hull and controls

# --- wave 9 §1: lighting and volume ----------------------------------------
const HULL_ZONES: int = 3
const STRAKE_FRAC: float = 0.30        # sunlit upper strake: top 30 % of local depth
const UNDERSIDE_FRAC: float = 0.24     # shadowed underside: bottom 24 %
const STRAKE_LIGHTEN: float = 0.12     # +12 %
const UNDERSIDE_DARKEN: float = 0.22   # -22 % toward the water
const SAIL_BELLY_LIGHTEN: float = 0.18 # belly highlight: +18 %
const SAIL_LOW: float = 0.35           # below this a sail scallops, no highlight
const SAIL_EDGE_PX: float = 1.0
const MAST_DARK_PX: float = 2.0
const MAST_LIGHT_PX: float = 1.0
const BOUNCE_MIN: float = 0.10
const BOUNCE_MAX: float = 0.35
const BOUNCE_COLOR := Color(0.92, 0.46, 0.16)

# --- wave 9 §2: broadside feel ---------------------------------------------
const SMOKE_CIRCLES: int = 3           # core, mid, thin outer per puff
const SMOKE_R0: float = 6.0
const SMOKE_R1: float = 26.0
const SMOKE_LIFE: float = 1.1
const SMOKE_ALPHA0: float = 0.55
const STAR_FRAMES: int = 3             # the muzzle star burns three frames
const STAR_STAGE_S: float = 0.04       # 0.04 s per frame -> 0.12 s of flash
const SHAKE_MIN: float = 6.0
const SHAKE_MAX: float = 14.0
const SHAKE_PER_DMG: float = 0.45
const SHAKE_DECAY_S: float = 0.35
const FLASH_ALPHA: float = 0.35
const PLANKS_MIN: int = 12
const PLANKS_MAX: int = 18
const SINK_TIME_S: float = 3.5
const SINK_SUBMERGE_BEAMS: float = 1.4
const PLANK_LIFE: float = 1.9
const PLANK_GRAVITY: float = 520.0

# --- wave 9 §4: readability -------------------------------------------------
const GHOST_DRAIN_S: float = 0.6
const FIRE_COLUMN_AT: float = 0.6
const COLUMN_LIFE_S: float = 3.0
const COLUMN_PUFFS: int = 10
const BOARD_ZONE_FROM: float = 25.0
const BOARD_ZONE_TO: float = 40.0
const RANGE_MAX: float = 400.0

var main = null
var duel = null

var root: Control
var _btns: Dictionary = {}
var _rects: Dictionary = {}
var _font: Font
var _font_bold: Font

var _open: bool = false
var _clock: float = 0.0
var _fx: Array = []          # balls in flight / fading out
var _pops: Array = []        # damage numbers, flashes
var _smoke: Array = []       # one puff per ball, may wait out the stagger
var _splash: Array = []      # white water columns
var _splinter: Array = []    # wood chips off the hull
var _holes: Array = []       # chain-shot sail holes
var _salvo_t: Dictionary = {"me": -9.0, "them": -9.0}
var _recoil: Dictionary = {"me": 0.0, "them": 0.0}
var _sink: Dictionary = {"me": 0.0, "them": 0.0}
var _grapple_t: float = -1.0
var _board_res: Dictionary = {}
var _hint: String = ""
var _hint_t: float = 0.0
var _log_lines: Array = []
var _result: String = ""
var _view: Vector2 = Vector2(1280.0, 800.0)
## Ballistics of the last shot fired: {arc_h, flight_s, dashes, range_m, ...}.
## Published as state()["traj"] so the arc can be checked without pixels.
var _traj: Dictionary = {"arc_h": 0.0, "flight_s": 0.0, "dashes": TRAIL_DASHES}
## The log plate's StyleBoxFlat, built once: rounded, dark, 1 px border.
var _log_sb: StyleBoxFlat = null
var _ocean_band = null
var _ocean_ok: bool = false
var _ocean_horizon: float = -1.0
## > 0 while the enemy ship is being drawn: every colour went through _col()
## is mixed this far toward C_HAZE, so she sits back in the weather.
var _haze: float = 0.0
# --- wave 9 §2: broadside feel ---------------------------------------------
var _planks: Array = []                 # wreck planks under gravity
var _foam_bursts: Array = []            # one foam burst per sinking
var _wreck_once: Dictionary = {"me": false, "them": false}
var _shake_amp: float = 0.0             # px at the moment of the hit
var _shake_t: float = 0.0               # seconds since the hit
var _flash: float = 0.0                 # one frame of white on the struck hull
var _flash_side: String = ""
var _shake_off: Vector2 = Vector2.ZERO  # the current frame's world offset
# --- wave 9 §4: readability -------------------------------------------------
var _ghost: Dictionary = {"me": 1.0, "them": 1.0}
var _ghost_start: Dictionary = {"me": 1.0, "them": 1.0}
var _ghost_target: Dictionary = {"me": 1.0, "them": 1.0}
var _ghost_t: Dictionary = {"me": GHOST_DRAIN_S, "them": GHOST_DRAIN_S}
var _last_hit_frac: Dictionary = {"me": -1.0, "them": -1.0}
var _last_hull: Dictionary = {"me": -1.0, "them": -1.0}
var _columns: Array = []                # fire smoke columns


func _ready() -> void:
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
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.draw.connect(_draw_screen)
	root.resized.connect(_relayout)
	_load_ocean_band()
	_make_buttons()
	_relayout()


## Child C's ocean backdrop is optional: use it when the file exists and
## really exposes draw(), fall back to the built-in sky/sea bands otherwise.
func _load_ocean_band() -> void:
	if not ResourceLoader.exists(OCEAN_BAND_PATH):
		return
	var script = load(OCEAN_BAND_PATH)
	if script == null or not (script is GDScript):
		return
	var names: Array = []
	for m in (script as GDScript).get_method_list():
		names.append(String((m as Dictionary).get("name", "")))
	if not names.has("draw"):
		for m2 in (script as GDScript).get_script_method_list():
			names.append(String((m2 as Dictionary).get("name", "")))
	if not names.has("draw"):
		return
	_ocean_band = script
	_ocean_ok = true
	# ocean_band carries its horizon as a constant; read it so _draw_backdrop
	# can decide whether the helper's sea matches this composition.
	var cm: Dictionary = (script as GDScript).get_script_constant_map()
	if cm.has("HORIZON_AT"):
		_ocean_horizon = float(cm["HORIZON_AT"])


func _process(delta: float) -> void:
	tick(delta)


# ------------------------------------------------------------- public API ---

func open(p_duel) -> void:
	duel = p_duel
	_open = true
	visible = true
	_clock = 0.0
	_fx.clear()
	_pops.clear()
	_smoke.clear()
	_splash.clear()
	_splinter.clear()
	_holes.clear()
	_salvo_t = {"me": -9.0, "them": -9.0}
	_recoil = {"me": 0.0, "them": 0.0}
	_sink = {"me": 0.0, "them": 0.0}
	_grapple_t = -1.0
	_board_res = {}
	_hint = ""
	_hint_t = 0.0
	_log_lines = []
	_result = ""
	_planks.clear()
	_foam_bursts.clear()
	_wreck_once = {"me": false, "them": false}
	_shake_amp = 0.0
	_shake_t = 0.0
	_flash = 0.0
	_flash_side = ""
	_shake_off = Vector2.ZERO
	_ghost = {"me": 1.0, "them": 1.0}
	_ghost_start = {"me": 1.0, "them": 1.0}
	_ghost_target = {"me": 1.0, "them": 1.0}
	_ghost_t = {"me": GHOST_DRAIN_S, "them": GHOST_DRAIN_S}
	_last_hit_frac = {"me": -1.0, "them": -1.0}
	_last_hull = {"me": -1.0, "them": -1.0}
	_columns.clear()
	_ports_t = {"me": -99.0, "them": -99.0}
	_refresh_log()
	_relayout()
	set_process(true)
	if root != null:
		root.queue_redraw()


func close() -> void:
	_open = false
	visible = false


func is_open() -> bool:
	return _open


## One duel tick plus the visual bookkeeping. Public so tests (and a web
## bridge) can drive the screen without real frames.
func tick(dt: float) -> Dictionary:
	_clock += dt
	_step_fx(dt)
	_hint_t = maxf(0.0, _hint_t - dt)
	if duel == null or not _open:
		if root != null:
			root.queue_redraw()
		return {}
	var res: Dictionary = duel.step(dt)
	for s in (res.get("shots", []) as Array):
		if s is Dictionary:
			_spawn_fx(s)
	_update_ghost(dt)
	_update_columns(dt)
	_grapple_tick(dt)
	_refresh_log()
	_result = String(_dst().get("ended", ""))
	_visible_buttons()
	if root != null:
		root.queue_redraw()
	return res


## { "open": bool, "buttons": { ID: [x, y, w, h] }, ... } — the controls on
## screen right now (FIRE, CHAIN, GRAPE, BOARD, GRAPPLE, TAKE, BREAK OFF, X) plus
## the effect counters the tests read.
func state() -> Dictionary:
	var buttons: Dictionary = {}
	for id in _btns:
		var b: Button = _btns[id]
		if b == null or not is_instance_valid(b) or not b.visible:
			continue
		var r: Rect2 = _rects.get(id, Rect2())
		var key: String = String(id).to_upper()
		if b.size.x > 1.0:
			buttons[key] = [b.global_position.x, b.global_position.y, b.size.x, b.size.y]
		elif r.size.x > 1.0:
			buttons[key] = [r.position.x, r.position.y, r.size.x, r.size.y]
	var st: Dictionary = _dst()
	var boarding: bool = _grapple_active()
	return {
		"open": _open,
		"buttons": buttons,
		"fx": _fx.duplicate(),
		"fx_count": _fx.size() + _smoke.size() + _splash.size() + _splinter.size() + _holes.size(),
		"ball_count": _fx.size(),
		"smoke_count": _smoke.size(),
		"splash_count": _splash.size(),
		"splinter_count": _splinter.size(),
		"hole_count": _holes.size(),
		"grapple_lines": 3 if boarding else 0,
		"crew_count": _crew_count() if boarding else 0,
		"boarding": boarding,
		"struck": _struck("them", st),
		"sinking_me": _is_sinking("me", st),
		"sinking_them": _is_sinking("them", st),
		"take_ready": _can_take(),
		"result": _result,
		# Ballistics of the last shot fired (contract §A1): apex lift above the
		# chord in px, time of flight in s and the number of trail dashes.
		"traj": _traj.duplicate(),
		# The combat log plate (contract §A2): [x, y, w, h], plus the rows it
		# actually draws and the constants behind them.
		"log_rect": _rect4(log_rect()),
		"log_rows": log_rows(),
		"log_font_px": LOG_FONT_PX,
		"log_plate_alpha": LOG_PLATE_ALPHA,
		# The composition, in screen pixels at the current size (contract §4):
		# both waterline anchors, their depth scales, the horizon, the angle of
		# the composition diagonal and the haze mix of each side.
		"layout": layout(),
		# Painter's order of the two hulls: the far ship first, we over her.
		"draw_order": _draw_order(),
		"layers": _layers(),
		# wave 9 §2 — the broadside feel: current screen-shake amplitude in px,
		# the one-frame white hit flash and the hull it lands on, the count of
		# smoke-bank circles and the smoke alpha still on screen, the number of
		# the muzzle star's frames, the wreck planks and the foam bursts, and
		# how far each hull has sunk in px.
		"shake": shake_value(),
		"flash": _flash,
		"flash_side": _flash_side,
		"smoke_circles": _smoke.size() * SMOKE_CIRCLES,
		"smoke_alpha": smoke_total_alpha(),
		"star_frames": STAR_FRAMES,
		"planks": _planks.duplicate(true),
		"plank_count": _planks.size(),
		"foam_bursts": _foam_bursts.duplicate(true),
		"submerge_px": {"me": submerge_px("me"), "them": submerge_px("them")},
		# wave 9 §1 — the lighting the draw code builds: three hull zones with
		# their colours and the warm bounce, the sail craft and the mast spec.
		"lighting": lighting_spec(),
		# wave 9 §4 — readability: ghost hull chunks and their 0.6 s drain, the
		# tick at the last hit, per-gun reload pips, the range marker, the
		# burning smoke columns and the hull's numeric labels.
		"ghost": {"me": ghost_frac("me"), "them": ghost_frac("them")},
		"ghost_drain_s": GHOST_DRAIN_S,
		"ghost_animating": {"me": ghost_animating("me"), "them": ghost_animating("them")},
		"last_hit_frac": {"me": float(_last_hit_frac["me"]), "them": float(_last_hit_frac["them"])},
		"hull_label": {"me": hull_label("me"), "them": hull_label("them")},
		"hull_value": {"me": hull_value("me"), "them": hull_value("them")},
		"pips": {"me": pips_for("me"), "them": pips_for("them")},
		"range_marker": range_marker(float(st.get("range", 0.0))),
		"smoke_columns": _columns.size(),
		"column_life": COLUMN_LIFE_S,
		# wave 9 §3 — the log plate's clearance report, so the measured hull
		# overlap can be checked without a renderer.
		"log_clear": log_clear_report(),
		# wave 10 — the contour and line craft: the frozen stroke table and
		# every line-craft number (seams, planks, waterline, foam, ports,
		# birds, pennant).
		"strokes": stroke_spec(),
		"craft": craft_spec()
	}


## Painter's order for the two hulls. The enemy is BEHIND (drawn first), the
## player is in front — so a shared pixel ends up as our hull, not hers.
func _draw_order() -> Array:
	if duel == null:
		return ["me"]
	return ["them", "me"]


## The full painter's stack, background first — the same order _draw_screen
## actually draws in.
func _layers() -> Array:
	var out: Array = ["sky", "sea"]
	out.append_array(_draw_order())
	out.append_array(["grapple", "debris", "columns", "smoke", "shots", "splashes",
		"splinters", "flash", "pops", "hud"])
	return out


## Fire the same action a button would. Used by the tests and the web bridge.
## Accepts "fire" or "FIRE".
func press(id: String) -> void:
	_act(String(id).to_lower())


# ---------------------------------------------------------------- buttons ---

func _mk_btn(text: String, accent: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_text = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.30, 0.22, 0.08, 0.94) if accent else Color(0.10, 0.20, 0.27, 0.90)
	sb.border_color = C_GOLD if accent else Color(0.30, 0.52, 0.62, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	var sbh := sb.duplicate()
	sbh.bg_color = Color(0.55, 0.40, 0.12, 0.98) if accent else Color(0.35, 0.50, 0.58, 0.98)
	sbh.border_color = C_GOLD
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_stylebox_override("pressed", sbh)
	btn.add_theme_stylebox_override("disabled", sb)
	btn.add_theme_color_override("font_color", C_TEXT)
	btn.add_theme_color_override("font_pressed_color", Color(0.94, 0.94, 0.8))
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.55, 0.52))
	btn.add_theme_font_size_override("font_size", 19)
	add_child(btn)
	return btn


func _make_buttons() -> void:
	var specs := [
		["fire", "FIRE", true],
		["chain", "CHAIN", false],
		["grape", "GRAPE", false],
		["board", "BOARD", true],
		["grapple", "GRAPPLE", true],
		["take", "TAKE", true],
		# The way out of a fight you are losing. The id stays "cease" (the tests and the
		# web bridge address the control by id), but it is labelled with what it does:
		# main's `_break_off` then separates the two hulls 180..260 m and starts the
		# 12 s gun reload, so the loss of the fight is survivable.
		["cease", "BREAK OFF", false],
		["x", "X", false]
	]
	for s in specs:
		var id: String = String(s[0])
		var btn := _mk_btn(String(s[1]), bool(s[2]))
		if id == "cease":
			# the longest label in the band: 15 px keeps "BREAK OFF" whole on an 88 px
			# phone button while the rest of the band stays at 19.
			btn.add_theme_font_size_override("font_size", 15)
		btn.name = "%s_btn" % id.capitalize()
		btn.pressed.connect(_act.bind(id))
		_btns[id] = btn
	_visible_buttons()


## Bottom-band layout. Every control is at least BTN_H tall. These six core
## rects only: the two contextual actions (GRAPPLE, TAKE) come from
## _extra_layout(), so the action band keeps its shape.
func _layout(sz: Vector2) -> Dictionary:
	var out: Dictionary = {}
	var h: float = BTN_H
	var bottom: float = sz.y - 28.0 - h
	var ids: Array = ["fire", "chain", "grape", "board", "cease"]
	var bw: float = clampf((sz.x - BTN_PAD * 2.0 - BTN_GAP * 4.0) / 5.0, 88.0, 176.0)
	var x: float = BTN_PAD
	for id in ids:
		out[id] = Rect2(x, bottom, bw, h)
		x += bw + BTN_GAP
	out["x"] = Rect2(sz.x - 24.0 - 64.0, 20.0, 64.0, 64.0)
	return out


## GRAPPLE and TAKE: a column beside the action band when there is room,
## stacked above it on narrow viewports.
func _extra_layout(sz: Vector2) -> Dictionary:
	var out: Dictionary = {}
	var h: float = BTN_H
	var w: float = clampf(sz.x * 0.16, 132.0, 176.0)
	var bottom: float = sz.y - 28.0 - h
	var col_x: float = sz.x - BTN_PAD - w
	var bw: float = clampf((sz.x - BTN_PAD * 2.0 - BTN_GAP * 4.0) / 5.0, 88.0, 176.0)
	var band_end: float = BTN_PAD + 5.0 * bw + 4.0 * BTN_GAP
	var base_y: float = bottom
	if col_x < band_end + BTN_GAP:
		base_y = bottom - h - BTN_GAP
	out["take"] = Rect2(col_x, base_y, w, h)
	out["grapple"] = Rect2(col_x, base_y - h - BTN_GAP, w, h)
	return out


func _relayout() -> void:
	if root != null and root.size.x > 10.0:
		_view = root.size
	_rects = _layout(_view)
	var extra: Dictionary = _extra_layout(_view)
	for id in extra:
		_rects[id] = extra[id]
	for id in _btns:
		var b: Button = _btns[id]
		if b == null or not is_instance_valid(b):
			continue
		var r: Rect2 = _rects[id]
		b.position = r.position
		b.size = r.size
	_visible_buttons()


func _show_btn(id: String, on: bool) -> void:
	var b: Button = _btns.get(id, null)
	if b != null:
		b.visible = on


func _visible_buttons() -> void:
	var has_duel: bool = duel != null
	var ended: bool = false
	if has_duel:
		ended = String(_dst().get("ended", "")) != ""
	var live: bool = has_duel and not ended
	for id in ["fire", "chain", "grape", "cease"]:
		_show_btn(id, live)
	_show_btn("board", live and _can_board())
	_show_btn("grapple", live and _can_grapple() and not _grapple_active())
	_show_btn("take", _can_take())
	_show_btn("x", true)
	for id2 in _btns:
		var b2: Button = _btns[id2]
		if b2 != null:
			b2.disabled = not b2.visible


func _can_board() -> bool:
	if duel == null or not duel.has_method("can_board"):
		return false
	return bool(duel.can_board())


func _can_grapple() -> bool:
	if duel == null:
		return false
	if _grapple_active():
		return false
	if duel.has_method("can_grapple"):
		return bool(duel.can_grapple())
	return _can_board()


## TAKE only exists once the enemy has struck her colours (child B's
## enemy_strikes()); the fallback covers a duel that only reports the ending.
func _can_take() -> bool:
	if duel == null or not _open:
		return false
	if not duel.has_method("take_prize"):
		return false
	if duel.has_method("enemy_strikes"):
		if not bool(duel.enemy_strikes()):
			return false
		var st: Dictionary = _dst()
		# she is ours once the prize is taken (ended == "prize") and there is
		# no prize at all if she went down
		if String(st.get("ended", "")) == "prize":
			return false
		return float((_side(st, "them")).get("hull", 0.0)) > 0.0
	var st2: Dictionary = _dst()
	if String(st2.get("ended", "")) != "win":
		return false
	return float((_side(st2, "them")).get("hull", 0.0)) > 0.0


func _act(id: String) -> void:
	match id:
		"fire":
			_shoot("round")
		"chain":
			_shoot("chain")
		"grape":
			_shoot("grape")
		"board":
			if duel != null and duel.has_method("board"):
				duel.board()
				_refresh_log()
				_result = String(_dst().get("ended", ""))
				_visible_buttons()
		"grapple":
			_do_grapple()
		"take":
			_do_take()
		"cease":
			if duel != null and duel.has_method("cease"):
				duel.cease()
			close()
		"x":
			close()
		_:
			pass


func _shoot(kind: String) -> void:
	if duel == null or not _open or not duel.has_method("fire"):
		return
	var res: Dictionary = duel.fire("me", kind)
	_recoil["me"] = 1.0
	if bool(res.get("ok", false)):
		for s in (res.get("shots", []) as Array):
			if s is Dictionary:
				_spawn_fx(s)
	_refresh_log()
	_result = String(_dst().get("ended", ""))
	_visible_buttons()


func _do_grapple() -> void:
	if duel == null or not _open:
		return
	if duel.has_method("can_grapple") and not bool(duel.can_grapple()):
		_set_hint("Out of grappling range — close to 35 m")
		return
	if duel.has_method("grapple"):
		var res: Dictionary = duel.grapple()
		if not bool(res.get("ok", false)):
			_set_hint(String(res.get("reason", "no_grapple")))
			return
		_grapple_t = 0.0
	elif duel.has_method("board"):
		duel.board()
		_grapple_t = 0.0
	_refresh_log()
	_result = String(_dst().get("ended", ""))
	_visible_buttons()


func _do_take() -> void:
	if not _can_take():
		return
	var res: Dictionary = duel.take_prize()
	if not bool(res.get("ok", false)):
		_set_hint(String(res.get("reason", "no_prize")))
		return
	_result = "prize"
	var gold: float = float(res.get("gold", 0.0))
	if gold > 0.0:
		_pops.append({
			"pos": _view * Vector2(0.5, 0.42),
			"t": 0.0,
			"life": 2.2,
			"text": "+%d GOLD" % int(round(gold)),
			"col": C_GOLD,
			"big": true
		})
	_refresh_log()
	_visible_buttons()


func _set_hint(text: String) -> void:
	_hint = text
	_hint_t = 2.2


# ----------------------------------------------------------------- visuals --

func _spawn_fx(shot: Dictionary) -> void:
	var side: String = String(shot.get("side", "me"))
	# wave 10 §5: the ports of the firing side open for PORT_OPEN_S — a
	# visible beat around the muzzle flash, the lid line breaks meanwhile.
	_ports_t[side] = _clock
	var target: String = "them" if side == "me" else "me"
	var gg: Dictionary = _ship_geom(side)
	var facing_px: float = 1.0 if side == "me" else -1.0
	# Each ball leaves its own gunport: the gun index walks the port band.
	var gun: int = int(shot.get("gun", _fx.size()))
	var slot: float = float(posmod(gun, 9)) / 8.0
	var from: Vector2 = _muzzle(side) + Vector2((slot * 0.72 - 0.34) * float(gg["L"]) * facing_px, 0.0)
	var range_m: float = _shot_range_m(shot)
	var flight: float = flight_time_for(range_m)
	var arc_h: float = arc_height_for(range_m)
	var hit: bool = int(shot.get("hits", 0)) > 0
	var to: Vector2 = _impact_point(target, shot)
	if not hit:
		# A miss flies over her hull and comes down on HER waterline, on the
		# far side of the impact — never on our own waterline.
		to = _miss_point(target, to, gun)
	# The duel staggers its own volley (delay key). The screen keeps a minimum
	# stagger of its own on top, so even a duel that reports 0.0 for every gun
	# still rolls the broadside out instead of drawing one clumped dot.
	var delay: float = minf(LOCAL_STAGGER * float(posmod(gun, 13)), 0.42)
	if shot.has("delay"):
		delay = maxf(delay, clampf(float(shot["delay"]), 0.0, DELAY_MAX))
	var kind: String = String(shot.get("kind", "round"))
	_fx.append({
		"from": from,
		"to": to,
		"t": 0.0,
		"wait": delay,
		"delay": delay,
		"dur": flight,
		"arc": arc_h,
		"range_m": range_m,
		"side": side,
		"kind": kind,
		"gun": gun,
		"hits": int(shot.get("hits", 0)),
		"damage": float(shot.get("damage", 0.0)),
		"crit": bool(shot.get("crit", false)),
		"done": false,
		"fade": 0.0
	})
	# Publish the ballistic pair of this shot: state()["traj"] is the last one.
	_traj = {
		"arc_h": arc_h,
		"flight_s": flight,
		"dashes": TRAIL_DASHES,
		"range_m": range_m,
		"side": side,
		"hit": hit,
		"from": from,
		"to": to
	}
	_recoil[side] = 1.0
	# wave 9 §2: every gunport fires a muzzle star scaled by its gun's caliber,
	# then leaves a smoke BANK — three overlapping circles that expand 6 -> 26
	# px over 1.1 s, drift on the wind (-13, -34) and fade 0.55 -> 0.0.
	var flare: bool = _clock - float(_salvo_t.get(side, -9.0)) > 0.22
	if flare:
		_salvo_t[side] = _clock
	_smoke.append({
		"pos": from + Vector2(_jit(gun, 3) * 5.0, 1.0),
		"t": -delay,
		"life": SMOKE_LIFE,
		"r0": SMOKE_R0,
		"r1": SMOKE_R1,
		"alpha0": SMOKE_ALPHA0,
		"circles": SMOKE_CIRCLES,
		"caliber": _muzzle_caliber(side, gun),
		"gun": gun,
		"flash": true,
		"lead": flare,
		"drift": _smoke_drift()
	})
	# Chain shot that connects leaves a hole in the target's sails.
	if kind == "chain" and int(shot.get("hits", 0)) > 0:
		var ggn: Dictionary = _ship_geom(target)
		_holes.append({
			"side": target,
			"off": Vector2(_jit(gun, 5) * 0.42 * float(ggn["L"]), -float(ggn["B"]) * (1.0 + 0.45 * _jit(gun, 6))),
			"t": 0.0,
			"life": 45.0,
			"size": 4.0 + 3.5 * absf(_jit(gun, 7))
		})


## Splinter burst off a hull hit: chips fly out of the impact with gravity.
func _spawn_splinter(at: Vector2, side: String, seed_i: int) -> void:
	_splinter.append({
		"pos": at,
		"t": 0.0,
		"life": 0.85,
		"dir": -1.0 if side == "me" else 1.0,
		"seed": seed_i,
		"n": 7
	})


## White water column where a ball misses: rises fast, hangs, falls away.
func _spawn_splash(at: Vector2, scale: float) -> void:
	_splash.append({
		"pos": at,
		"t": 0.0,
		"life": 1.05,
		"scale": clampf(scale, 0.6, 1.6)
	})


func _step_fx(dt: float) -> void:
	# wave 9 §2: the white hit flash lives for exactly ONE frame — this call
	# consumes the previous frame's before any landing in this one can raise it.
	_flash = 0.0
	_shake_t = minf(_shake_t + dt, SHAKE_DECAY_S)
	for i in range(_fx.size() - 1, -1, -1):
		var f: Dictionary = _fx[i]
		if float(f["wait"]) > 0.0:
			f["wait"] = maxf(0.0, float(f["wait"]) - dt)
			continue
		if not bool(f["done"]):
			f["t"] = float(f["t"]) + dt
			if float(f["t"]) >= float(f["dur"]):
				f["done"] = true
				f["fade"] = 0.45
				_land(f)
		else:
			f["fade"] = float(f["fade"]) - dt
			if float(f["fade"]) <= 0.0:
				_fx.remove_at(i)
	for i in range(_pops.size() - 1, -1, -1):
		var p: Dictionary = _pops[i]
		p["t"] = float(p["t"]) + dt
		if float(p["t"]) >= float(p["life"]):
			_pops.remove_at(i)
	for i in range(_smoke.size() - 1, -1, -1):
		var sm: Dictionary = _smoke[i]
		sm["t"] = float(sm["t"]) + dt
		if float(sm["t"]) >= float(sm["life"]):
			_smoke.remove_at(i)
	for i in range(_splash.size() - 1, -1, -1):
		var sp: Dictionary = _splash[i]
		sp["t"] = float(sp["t"]) + dt
		if float(sp["t"]) >= float(sp["life"]):
			_splash.remove_at(i)
	for i in range(_splinter.size() - 1, -1, -1):
		var spl: Dictionary = _splinter[i]
		spl["t"] = float(spl["t"]) + dt
		if float(spl["t"]) >= float(spl["life"]):
			_splinter.remove_at(i)
	for i in range(_holes.size() - 1, -1, -1):
		var h: Dictionary = _holes[i]
		h["t"] = float(h["t"]) + dt
		if float(h["t"]) >= float(h["life"]):
			_holes.remove_at(i)
	# wave 9 §2: wreck debris — planks fall under gravity, the foam burst at
	# the waterline spreads and fades
	for i in range(_planks.size() - 1, -1, -1):
		var pl: Dictionary = _planks[i]
		pl["t"] = float(pl["t"]) + dt
		var v: Vector2 = pl["vel"]
		v.y += PLANK_GRAVITY * dt
		pl["vel"] = v
		pl["pos"] = (pl["pos"] as Vector2) + v * dt
		pl["rot"] = float(pl["rot"]) + float(pl["spin"]) * dt
		if float(pl["t"]) >= float(pl["life"]):
			_planks.remove_at(i)
	for i in range(_foam_bursts.size() - 1, -1, -1):
		var fb: Dictionary = _foam_bursts[i]
		fb["t"] = float(fb["t"]) + dt
		if float(fb["t"]) >= float(fb["life"]):
			_foam_bursts.remove_at(i)
	_recoil["me"] = maxf(0.0, float(_recoil["me"]) - dt * 3.2)
	_recoil["them"] = maxf(0.0, float(_recoil["them"]) - dt * 3.2)
	var st: Dictionary = _dst()
	for side in ["me", "them"]:
		if _is_sinking(side, st):
			_sink[side] = minf(float(_sink[side]) + dt, SINK_TIME_S)
			# the wreck goes over the side once per sinking, not every frame
			if _open and not bool(_wreck_once[side]):
				_wreck_once[side] = true
				_spawn_wreck(side, st)
		elif float(_sink[side]) > 0.0:
			_sink[side] = maxf(0.0, float(_sink[side]) - dt * 2.0)
			if float(_sink[side]) <= 0.0:
				_wreck_once[side] = false


func _land(f: Dictionary) -> void:
	var to: Vector2 = f["to"]
	var side: String = String(f["side"])
	var gun: int = int(f.get("gun", 0))
	if int(f["hits"]) > 0:
		var col: Color = C_GOLD
		if bool(f["crit"]):
			col = Color(0.94, 0.72, 0.28)
		_pops.append({
			"pos": to + Vector2(0, -14),
			"t": 0.0,
			"life": 1.15,
			"text": "-%d" % int(round(float(f["damage"]))),
			"col": col,
			"big": bool(f["crit"])
		})
		_pops.append({
			"pos": to,
			"t": 0.0,
			"life": 0.30,
			"text": "",
			"col": Color(0.94, 0.80, 0.45, 0.85),
			"big": true,
			"flash": true
		})
		_spawn_splinter(to, "them" if side == "me" else "me", gun)
		# wave 9 §2: the impact lands as screen shake and one frame of white
		_register_hit(side, float(f["damage"]))
	else:
		# A miss lands at the parabola's far end: the water plane of the
		# TARGET's waterline (her line for a far miss, ours for a short one),
		# never at the wrong side's line.
		var splash_at: Vector2 = f.get("to", to)
		_spawn_splash(splash_at, 0.85 + 0.45 * absf(_jit(gun, 11)))
		_pops.append({
			"pos": splash_at,
			"t": 0.0,
			"life": 0.45,
			"text": "",
			"col": Color(0.80, 0.90, 0.94, 0.7),
			"big": false,
			"splash": true
		})


func _grapple_tick(dt: float) -> void:
	if duel == null:
		return
	if _grapple_t < 0.0:
		# The ships can be locked by the duel itself (enemy boarding, main.gd
		# driving a grapple): start the crossing clock either way.
		if not _grapple_active():
			return
		_grapple_t = 0.0
	_grapple_t += dt
	if duel.has_method("boarding_round"):
		var br = duel.boarding_round(dt)
		if br is Dictionary:
			_board_res = br


## True while the ships are locked. Prefers the duel's own grappled(); falls
## back to the local timer when the duel has no grapple state yet.
func _grapple_active() -> bool:
	if duel == null or not _open:
		return false
	if duel.has_method("grappled"):
		return bool(duel.grappled())
	return _grapple_t >= 0.0


func _crew_count() -> int:
	var me_c: int = int((_board_res.get("me", {}) as Dictionary).get("crew", 0))
	var them_c: int = int((_board_res.get("them", {}) as Dictionary).get("crew", 0))
	if me_c <= 0:
		me_c = 6
	if them_c <= 0:
		them_c = 4
	return mini(clampi(me_c, 3, 6) + clampi(them_c, 2, 4), 9)


func _struck(side: String, st: Dictionary) -> bool:
	var ended: String = String(st.get("ended", ""))
	if ended == "":
		return false
	if float((_side(st, side)).get("hull", 0.0)) <= 0.0:
		return false
	if side == "them":
		return ended == "win" or ended == "prize"
	return ended == "lose"


func _side(st: Dictionary, name: String) -> Dictionary:
	var s = st.get(name, {})
	if s is Dictionary:
		return s
	return {}


func _ship_dict(side: String) -> Dictionary:
	if duel == null:
		return {}
	var key: String = "me_sim" if side == "me" else "them_sim"
	var sim = duel.get(key)
	if sim == null:
		return {}
	var ship = sim.get("ship")
	if ship is Dictionary:
		return ship
	return {}


func _fire_level(side: String) -> float:
	var ship: Dictionary = _ship_dict(side)
	if ship.is_empty():
		return 0.0
	return clampf(float(ship.get("fire", 0.0)) / 12.0, 0.0, 1.0)


func _sunk(side: String) -> bool:
	return bool(_ship_dict(side).get("sunk", false))


func _is_sinking(side: String, st: Dictionary) -> bool:
	if _sunk(side):
		return true
	var s: Dictionary = _side(st, side)
	if s.is_empty():
		return false
	return float(s.get("hull", 1.0)) <= 0.0


func _sink_frac(side: String, st: Dictionary) -> float:
	if _is_sinking(side, st):
		return clampf(float(_sink.get(side, 0.0)) / SINK_TIME_S, 0.0, 1.0)
	return 0.0


## Gunport line, not the deck: smoke and balls must leave the hull where the
## black squares are, or the puff reads as floating above the ship.
func _muzzle(side: String) -> Vector2:
	return _muzzle_for(_view_size(), side)


func _muzzle_for(sz: Vector2, side: String) -> Vector2:
	var g: Dictionary = _geom_for(sz, side)
	return g["center"] + Vector2(0.0, -float(g["B"]) * 0.04)


## The point a shot is aimed at: a real point on the hull of `side`, on the
## band between her gunwale and her keel, always inside her published
## `_ship_rect`. It follows the hull's beam and the shot's own vertical aim,
## so it is never a fixed y.
func _impact_point(side: String, shot: Dictionary) -> Vector2:
	return _impact_point_for(_view_size(), side, shot)


func _impact_point_for(sz: Vector2, side: String, shot: Dictionary) -> Vector2:
	var g: Dictionary = _geom_for(sz, side)
	var r: Rect2 = _ship_rect(g)
	var b: float = float(g["B"])
	var l: float = float(g["L"])
	var ctr: Vector2 = g["center"]
	var aim_y: float = 3.0
	var ball = shot.get("ball", {})
	if ball is Dictionary and (ball as Dictionary).has("to"):
		var tv = (ball as Dictionary)["to"]
		if tv is Vector2:
			aim_y = clampf(float((tv as Vector2).y), 0.0, 9.0)
	var gun: int = int(shot.get("gun", 0))
	var spread: float = 0.30 * l * (_jit(gun, 13) * 0.40)
	var u: float = clampf(0.50 - 0.045 * aim_y + 0.05 * _jit(gun, 17), 0.12, 0.88)
	var p := Vector2(ctr.x + spread, lerpf(ctr.y - 0.46 * b, ctr.y + 0.50 * b, u))
	return Vector2(clampf(p.x, r.position.x + 6.0, r.end.x - 6.0),
		clampf(p.y, r.position.y + 6.0, r.end.y - 6.0))


## Where a MISS comes down: on the target's waterline, past the hull — the
## ball flew over her and landed beyond her. Never on our own waterline when
## the shot was fired at her.
func _miss_point(target: String, impact: Vector2, gun: int) -> Vector2:
	var g: Dictionary = _ship_geom(target)
	var sz: Vector2 = _view_size()
	var r: Rect2 = _ship_rect(g)
	var away: float = 1.0 if target == "them" else -1.0
	var over: float = 10.0 + 26.0 * absf(_jit(gun, 9))
	var edge: float = r.end.x if away > 0.0 else r.position.x
	var x: float = edge + away * over
	# never land short of the impact point on the way out
	x = maxf(x, impact.x + 4.0) if away > 0.0 else minf(x, impact.x - 4.0)
	return Vector2(clampf(x, sz.x * 0.08, sz.x * 0.92), _waterline(target, sz) + 6.0)


## The ballistic pair for the last shot, the stub duel and the panel: the
## shot carries its own range in metres; the fallbacks read the live duel.
func _shot_range_m(shot: Dictionary) -> float:
	var r: float = -1.0
	if shot.has("range"):
		r = float(shot["range"])
	elif duel != null and duel.has_method("range_m"):
		r = float(duel.range_m())
	else:
		r = float(_dst().get("range", DEFAULT_RANGE_M))
	return clampf(r, 10.0, 600.0)


## Apex lift above the straight chord, in px: 0.22 px per metre, 18..90.
func arc_height_for(dist_m: float) -> float:
	return clampf(dist_m * ARC_PER_M, ARC_MIN, ARC_MAX)


## Time of flight in seconds: dist_m / 220, 0.45..1.5.
func flight_time_for(dist_m: float) -> float:
	return clampf(dist_m / FLIGHT_PER_M, FLIGHT_MIN, FLIGHT_MAX)


## The analytic parabola: the chord from muzzle to impact, lifted in the
## middle. t = 0 is the muzzle, t = 1 the impact; t = 0.5 is exactly `arc`
## px above the chord, so the shape is checkable against this function.
func ball_at(f: Dictionary, t: float) -> Vector2:
	var u: float = clampf(t, 0.0, 1.0)
	var a: Vector2 = f["from"]
	var b: Vector2 = f["to"]
	return a.lerp(b, u) + Vector2(0.0, -4.0 * float(f.get("arc", 0.0)) * u * (1.0 - u))


## The dotted trail: TRAIL_DASHES points along the arc behind the ball, the
## nearest first, each further back and dimmer than the last.
func trail_points(f: Dictionary, t: float) -> Array:
	var out: Array = []
	var u: float = clampf(t, 0.0, 1.0)
	var span: float = minf(u, 0.55)
	for i in range(TRAIL_DASHES):
		var age: float = float(i + 1) / float(TRAIL_DASHES)
		out.append({
			"pos": ball_at(f, u - span * age),
			"age": age,
			"alpha": 0.55 * (1.0 - 0.80 * age)
		})
	return out


## The canonical shot used only to publish a representative impact point.
func _canon_shot() -> Dictionary:
	return {"gun": 0, "ball": {"to": Vector2(0.0, 3.0)}}


func _rect4(r: Rect2) -> Array:
	return [r.position.x, r.position.y, r.size.x, r.size.y]


## Deterministic visual jitter in -1..1, so a repeated test run draws the
## same frame and no RNG state is shared with the duel.
func _jit(i: int, salt: int) -> float:
	var v: float = sin(float(i) * 12.9898 + float(salt) * 78.233) * 43758.5453
	return (v - floor(v)) * 2.0 - 1.0


func _refresh_log() -> void:
	if duel == null or not duel.has_method("state"):
		_log_lines = []
		return
	var lines: Array = _dst().get("log", [])
	var n: int = lines.size()
	_log_lines = []
	for i in range(maxi(0, n - LOG_MAX_LINES), n):
		_log_lines.append(String(lines[i]))


# -------------------------------------------------------------- log plate ---
## The log plate at the current canvas: [x, y, w, h] in the state() convention.
func log_rect() -> Rect2:
	return log_rect_at(_view_size())


## The combat log's own dark plate (wave 9 §3). Wave 8 had it bottom-left at
## [22, 621, 279, 71], which sat 34 px into the near hull's
## [245.7, 545.6, 211.9, 109.5] rect at 1280x800. The plate keeps its three rows
## and 14 px text; it is the X that moves. It is placed on the row a full
## LOG_GAP_ABOVE_BTNS above the FIRE band, right-aligned against the CEASE
## button when the row is free, otherwise at the nearest free slot clear of the
## near hull (grown by LOG_CLEAR_MARGIN) and of every laid-out control. When no
## slot exists at all — a 700x500 canvas is too narrow between the hull and the
## extra action column — the plate is lifted above the blockers it would hit and
## the slot is searched again.
func log_rect_at(sz: Vector2) -> Rect2:
	var n: int = maxi(1, mini(_log_lines.size(), LOG_MAX_LINES))
	var longest: float = 0.0
	for line in _log_lines:
		var tw: float = _font.get_string_size(String(line), HORIZONTAL_ALIGNMENT_LEFT, -1, LOG_FONT_PX).x
		longest = maxf(longest, tw)
	var extras: Dictionary = _extra_layout(sz)
	var right_max: float = sz.x - LOG_X
	for id in ["grapple", "take"]:
		var er: Rect2 = extras.get(id, Rect2())
		if er.size.x > 1.0:
			right_max = minf(right_max, er.position.x - 12.0)
	var w: float = clampf(longest + LOG_PAD_X * 2.0, LOG_MIN_W,
		maxf(LOG_MIN_W, right_max - LOG_X))
	var h: float = LOG_PAD_Y * 2.0 + LOG_LINE_H * float(n)
	var band: Dictionary = _layout(sz)
	var fire_r: Rect2 = band.get("fire", Rect2(0.0, sz.y - 28.0 - BTN_H, 1.0, BTN_H))
	var y: float = fire_r.position.y - LOG_GAP_ABOVE_BTNS - h
	# blockers: BOTH hulls (the near one is the measured defect) and every
	# laid-out control, so the plate never sits on a ship or a button
	var blockers: Array = [_ship_rect(_geom_for(sz, "me")), _ship_rect(_geom_for(sz, "them"))]
	for id2 in band:
		blockers.append(band[id2])
	for id3 in extras:
		blockers.append(extras[id3])
	var cease: Rect2 = band.get("cease", Rect2())
	var x_pref: float = (cease.position.x + cease.size.x - w) if cease.size.x > 1.0 else LOG_X
	var x: float = _log_slot(blockers, sz, w, h, y, x_pref)
	for _try in range(5):
		if x >= 0.0:
			break
		# no slot on this row: lift above the topmost blocker the plate would hit
		var lift_to: float = y
		var hit: bool = false
		for b in blockers:
			var br: Rect2 = (b as Rect2).grow(LOG_CLEAR_MARGIN)
			if br.intersects(Rect2(x_pref, y, w, h)):
				lift_to = minf(lift_to, br.position.y - LOG_GAP_ABOVE_BTNS - h)
				hit = true
		if not hit:
			break
		y = maxf(8.0, lift_to)
		x = _log_slot(blockers, sz, w, h, y, x_pref)
	if x < 0.0:
		x = x_pref
	x = clampf(x, LOG_X, maxf(LOG_X, sz.x - 8.0 - w))
	return Rect2(x, maxf(8.0, y), w, h)


## The free x for a w-wide plate on row [y, y + h], closest to x_pref, clearing
## every blocker (grown by LOG_CLEAR_MARGIN) inside the viewport margins.
## -1 when the row cannot hold the plate at all.
func _log_slot(blockers: Array, sz: Vector2, w: float, h: float, y: float, x_pref: float) -> float:
	var lo: float = LOG_X
	var hi: float = sz.x - LOG_X - w
	if hi < lo:
		return -1.0
	var band_y0: float = y
	var band_y1: float = y + h
	var free: Array = [[lo, hi]]
	for b in blockers:
		var br: Rect2 = (b as Rect2).grow(LOG_CLEAR_MARGIN)
		if br.end.y <= band_y0 or br.position.y >= band_y1:
			continue
		# a plate at x spans [x, x + w]; it meets this blocker when
		# x + w > br.position.x and x < br.end.x
		var cut_lo: float = br.position.x - w
		var cut_hi: float = br.end.x
		var next: Array = []
		for iv in free:
			var a: float = float(iv[0])
			var c: float = float(iv[1])
			if c <= cut_lo or a >= cut_hi:
				next.append([a, c])
				continue
			if a < cut_lo:
				next.append([a, minf(c, cut_lo)])
			if c > cut_hi:
				next.append([maxf(a, cut_hi), c])
		free = next
	if free.is_empty():
		return -1.0
	var best: float = -1.0
	var best_d: float = 1e12
	for iv2 in free:
		var a2: float = float(iv2[0])
		var c2: float = float(iv2[1])
		if c2 < a2 - 0.001:
			continue
		var cand: float = clampf(x_pref, a2, c2)
		var d: float = absf(cand - x_pref)
		if d < best_d - 0.0001:
			best_d = d
			best = cand
	return best


## The rows the plate actually draws: three lines max, NEWEST ON TOP, oldest
## last, alpha 1.0 / 0.8 / 0.6 by age. Each row carries its baseline y, so the
## draw code and the tests read the same numbers.
func log_rows() -> Array:
	return log_rows_in(log_rect())


## The same rows inside a rect we already know, so the plate and its baselines
## can never disagree by a pixel.
func log_rows_in(r: Rect2) -> Array:
	var n: int = mini(_log_lines.size(), LOG_MAX_LINES)
	var out: Array = []
	if n <= 0:
		return out
	for i in range(n):
		out.append({
			"text": String(_log_lines[n - 1 - i]),
			"age": i,
			"alpha": maxf(0.6, 1.0 - 0.2 * float(i)),
			"y": r.position.y + LOG_PAD_Y + float(LOG_FONT_PX) - 1.0 + LOG_LINE_H * float(i)
		})
	return out


## Rounded dark panel, 0.82 alpha, one hairline border in the panel colour.
func _log_style() -> StyleBoxFlat:
	if _log_sb == null:
		var sb := StyleBoxFlat.new()
		sb.bg_color = C_LOG_PLATE
		sb.border_color = C_LOG_EDGE
		sb.set_border_width_all(LOG_BORDER_PX)
		sb.set_corner_radius_all(LOG_PLATE_RADIUS)
		sb.anti_aliasing = true
		_log_sb = sb
	return _log_sb


## The plate, then the text on it: 14 px, a 2 px shadow, alpha by age.
func _draw_log(c: Control, sz: Vector2) -> void:
	var r: Rect2 = log_rect_at(sz)
	var rows: Array = log_rows_in(r)
	if rows.is_empty():
		return
	c.draw_style_box(_log_style(), r)
	var tw: float = maxf(40.0, r.size.x - LOG_PAD_X * 2.0)
	for row in rows:
		var text: String = String(row["text"])
		var a: float = float(row["alpha"])
		var y: float = float(row["y"])
		var x: float = r.position.x + LOG_PAD_X
		c.draw_string(_font, Vector2(x + LOG_SHADOW_PX, y + LOG_SHADOW_PX), text,
			HORIZONTAL_ALIGNMENT_LEFT, tw, LOG_FONT_PX,
			Color(C_LOG_SHADOW.r, C_LOG_SHADOW.g, C_LOG_SHADOW.b, 0.70 * a))
		c.draw_string(_font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, tw,
			LOG_FONT_PX, Color(C_TEXT.r, C_TEXT.g, C_TEXT.b, a))


func _dst() -> Dictionary:
	if duel == null or not duel.has_method("state"):
		return {}
	var s = duel.state()
	if s is Dictionary:
		return s
	return {}


# --------------------------------------------------------------- geometry ---

func _view_size() -> Vector2:
	if root != null and root.size.x > 10.0:
		return root.size
	return Vector2(1280.0, 800.0)


## Horizon = the enemy's waterline (contract §1): the sea starts there, the
## haze band sits on it — not on our waterline.
func _horizon(sz: Vector2) -> float:
	return sz.y * HORIZON_FRAC


## The water a miss lands in. Both waterlines agree at the horizon, which is
## what _land() uses; _waterline() gives the per-ship line.
func _water_y(sz: Vector2) -> float:
	return _horizon(sz)


## Waterline of one side. Two different lines — that is the whole composition.
func _waterline(side: String, sz: Vector2) -> float:
	return sz.y * (ME_ANCHOR_Y if side == "me" else THEM_ANCHOR_Y)


## Clamp a fill into 6 %..94 % lightness: no crushed blacks, no blown whites.
func _lit(col: Color) -> Color:
	return Color(clampf(col.r, 0.06, 0.94), clampf(col.g, 0.06, 0.94),
		clampf(col.b, 0.06, 0.94), col.a)


## Perspective swell rows for the sea band. Spacing is a 1/d-ish curve: rows
## pile up on the horizon and open out toward the bottom edge, where they are
## also thicker and longer. Deterministic for a given sz.
func _water_rows(sz: Vector2) -> Array:
	var hy: float = _horizon(sz)
	var band: float = maxf(sz.y - hy, 1.0)
	var rows: Array = []
	for i in range(WATER_ROWS):
		var u: float = float(i) / float(WATER_ROWS - 1)   # 0 = horizon, 1 = bottom
		var d: float = pow(u, 2.1)                        # compressed with distance
		rows.append({
			"y": hy + band * d,
			"u": u,
			"depth": 1.0 - u,                              # 1 at the horizon
			"h": band * (0.0025 + 0.0120 * pow(u, 1.6)),
			"dash": sz.x * (0.030 + 0.075 * u),
			"alpha": 0.14 + 0.30 * u
		})
	return rows


## Bounding rect of a drawn ship (hull, bowsprit, rig and pennant), for the
## keep-inside-the-frame checks. center.x is the hull centre.
func _ship_rect(g: Dictionary) -> Rect2:
	var c: Vector2 = g["center"]
	var l: float = float(g["L"])
	var b: float = float(g["B"])
	var f: float = float(g["facing"])
	var x0: float = c.x + minf(-0.44 * l * f, 0.63 * l * f)
	var x1: float = c.x + maxf(-0.44 * l * f, 0.63 * l * f)
	return Rect2(x0, c.y - 2.30 * b, x1 - x0, 2.30 * b + 0.60 * b)


func _foam_scale(side: String) -> float:
	return 1.0 if side == "me" else FOAM_SCALE_THEM


func _shadow_len(side: String, g: Dictionary) -> float:
	return float(g["L"]) * (SHADOW_ME if side == "me" else SHADOW_THEM)


func _shadow_off(side: String, g: Dictionary) -> float:
	return float(g["B"]) * (SHADOW_OFF_ME if side == "me" else SHADOW_OFF_THEM)


## Smoke goes up and up-wind (the same vector for every puff: no per-frame RNG).
func _smoke_drift() -> Vector2:
	return WIND_DRIFT


## Deck sheer line in ship-local space: high stern, low waist, raised bow.
## 0 = stern, 1 = bow; always negative (above the waterline).
func _sheer(t: float, beam_px: float) -> float:
	var bow: float = pow(maxf(0.0, (t - 0.80) / 0.20), 2.0) * 0.13
	var stern: float = pow(maxf(0.0, (0.14 - t) / 0.14), 2.0) * 0.07
	return -(0.22 + 0.10 * sin(PI * t) + bow + stern) * beam_px


## Keel line: 0.10 B at the ends, 0.56 B amidships.
func _keel(t: float, beam_px: float) -> float:
	return (0.10 + 0.46 * pow(sin(PI * t), 0.7)) * beam_px


## Ship silhouette block for one side: waterline anchor, pixel length/beam
## after the depth scale, mast count, haze mix, centre.
func _ship_geom(side: String, st: Dictionary = {}) -> Dictionary:
	return _geom_for(_view_size(), side, st)


## Everything the composition needs for one ship at an arbitrary canvas size.
## The published layout and the draw code both come from here, so the numbers
## in state()["layout"] cannot drift from the frame.
func _geom_for(sz: Vector2, side: String, st: Dictionary = {}) -> Dictionary:
	var mine: bool = side == "me"
	var def: Dictionary = {}
	if duel != null and duel.has_method("def_for"):
		var d = duel.def_for(side)
		if d is Dictionary:
			def = d
	var sd: Dictionary = def.get("size", {})
	if not (sd is Dictionary):
		sd = {}
	var length: float = clampf(float(sd.get("length", 16.0)), 6.0, 42.0)
	var beam: float = clampf(float(sd.get("beam", 4.6)), 2.0, 14.0)
	var masts: int = clampi(int(sd.get("masts", 2)), 1, 4)
	var tier: int = clampi(int(def.get("tier", 1)), 0, 6)
	# Depth scale: we are 1.20 of our class, the enemy 0.86 of hers. Both hug
	# the same class fit, so base_L still orders the hulls by def size while
	# the drawn L orders them by depth — the near sloop out-draws the far brig.
	var scale: float = ME_SCALE if mine else THEM_SCALE
	var px: float = clampf(minf(sz.x * 0.30, 430.0) / length, 5.0, 22.0)
	var base_l: float = length * px
	var l_px: float = base_l * scale
	var b_px: float = clampf(beam * px * 0.55, 18.0, 74.0) * scale
	var ax: float = sz.x * (ME_ANCHOR_X if mine else THEM_ANCHOR_X)
	var ay: float = sz.y * (ME_ANCHOR_Y if mine else THEM_ANCHOR_Y)
	# Fit guard: the silhouette runs 0.63 L forward of its centre, so a big hull
	# on a narrow canvas would run off the edge. Shrink uniformly if it would.
	var room: float = minf(ax, sz.x - ax) - sz.x * 0.02
	var fit: float = clampf(room / (0.66 * maxf(l_px, 1.0)), 0.05, 1.0)
	l_px *= fit
	b_px *= fit
	var phase: float = 0.0 if mine else 1.9
	var bob: float = sin(_clock * 1.15 + phase) * 2.4 * scale
	var s: Dictionary = _side(st, side) if not st.is_empty() else _side(_dst(), side)
	var hull_f: float = 1.0
	if not s.is_empty():
		hull_f = clampf(float(s.get("hull", 0.0)) / maxf(float(s.get("hull_max", 1.0)), 0.001), 0.0, 1.0)
	# heel grows as the hull fails; recoil rolls her toward the firing side
	var heel: float = (1.0 - hull_f) * 0.14 * (1.0 if mine else -1.0)
	var roll: float = float(_recoil.get(side, 0.0)) * 0.030 * (1.0 if mine else -1.0)
	var tilt: float = sin(_clock * 0.9 + phase) * 0.010
	var rec: float = float(_recoil[side]) * 6.0 * scale
	var facing: float = 1.0 if mine else -1.0
	var center: Vector2 = Vector2(ax - rec * facing, ay + bob)
	return {
		"center": center,
		"waterline": Vector2(ax, ay),
		"L": l_px,
		"base_L": base_l,
		"B": b_px,
		"masts": masts,
		"px": px,
		"scale": scale,
		"haze": HAZE_MIX_ME if mine else HAZE_MIX_THEM,
		"tilt": tilt,
		"ang": tilt + heel + roll,
		"facing": facing,
		"tier": tier,
		"hull_f": hull_f,
		"length": length,
		"beam": beam
	}


## The composition in screen pixels at an arbitrary size (contract §4).
func layout_at(sz: Vector2) -> Dictionary:
	var gm: Dictionary = _geom_for(sz, "me")
	var gt: Dictionary = _geom_for(sz, "them")
	var rectm: Rect2 = _ship_rect(gm)
	var rectt: Rect2 = _ship_rect(gt)
	var imp_m: Vector2 = _impact_point_for(sz, "me", _canon_shot())
	var imp_t: Vector2 = _impact_point_for(sz, "them", _canon_shot())
	return {
		"me": {
			"x": float(gm["waterline"].x),
			"y": float(gm["waterline"].y),
			"scale": float(gm["scale"]),
			"hull_w": float(gm["L"]),
			"hull_rect": _rect4(rectm)
		},
		"them": {
			"x": float(gt["waterline"].x),
			"y": float(gt["waterline"].y),
			"scale": float(gt["scale"]),
			"hull_w": float(gt["L"]),
			"hull_rect": _rect4(rectt)
		},
		# Where the balls actually leave from and where they are aimed: the
		# gunport line of each ship and a real point on the other hull.
		"gunport_me": {"x": float(_muzzle_for(sz, "me").x), "y": float(_muzzle_for(sz, "me").y)},
		"gunport_them": {"x": float(_muzzle_for(sz, "them").x), "y": float(_muzzle_for(sz, "them").y)},
		"impact_me": {"x": float(imp_m.x), "y": float(imp_m.y)},
		"impact_them": {"x": float(imp_t.x), "y": float(imp_t.y)},
		"horizon": _horizon(sz),
		"diag_deg": _diag_deg(gm, gt),
		"haze_mix_them": HAZE_MIX_THEM,
		"haze_mix_me": HAZE_MIX_ME
	}


func layout() -> Dictionary:
	return layout_at(_view_size())


## Angle of the composition diagonal in screen degrees. The eye's diagonal
## runs from the near hull's keel (the bottom of our silhouette) up to the far
## hull's deck line (the top of her body); the bare waterline anchors are a
## flatter 14.4 deg at 16:10, which is exactly the lineup that was rejected.
func _diag_deg(gm: Dictionary, gt: Dictionary) -> float:
	var near_pt := Vector2(float(gm["waterline"].x), float(gm["waterline"].y) + 0.56 * float(gm["B"]))
	var far_pt := Vector2(float(gt["waterline"].x), float(gt["waterline"].y) - 0.32 * float(gt["B"]))
	var dx: float = far_pt.x - near_pt.x
	if absf(dx) < 0.001:
		return 90.0
	return rad_to_deg(atan2(near_pt.y - far_pt.y, dx))


## Closed hull outline, bow at +x before the facing flip. Sheer deck edge from
## stern (-0.44 L) to bow (+0.50 L), then the keel back — the same 0.94 L span
## the wave-6 silhouette had, so the geometry contract does not move.
func hull_points(center: Vector2, length_px: float, beam_px: float, facing: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n: int = 10
	for i in range(n + 1):
		var t: float = float(i) / float(n)
		pts.append(center + Vector2(lerpf(-0.44, 0.50, t) * length_px * float(facing), _sheer(t, beam_px)))
	for i in range(n + 1):
		var t2: float = 1.0 - float(i) / float(n)
		pts.append(center + Vector2(lerpf(-0.44, 0.50, t2) * length_px * float(facing), _keel(t2, beam_px)))
	return pts


## Square sail hanging from a yard, bulging toward `facing`. The perimeter is
## walked in facing order so the polygon stays simple when the ship is mirrored.
func sail_points(top: Vector2, width: float, height: float, facing: int) -> PackedVector2Array:
	var fwd: float = width * 0.5 * float(facing)
	var aft: float = -width * 0.5 * float(facing)
	var tl: Vector2 = top + Vector2(aft, 0.0)
	var tr: Vector2 = top + Vector2(fwd, 0.0)
	var br: Vector2 = top + Vector2(fwd * 0.92, height)
	var mid: Vector2 = top + Vector2(0.0, height * 1.08)
	var bl: Vector2 = top + Vector2(aft * 0.92, height)
	return PackedVector2Array([tl, tr, br, mid, bl])


# ============================================================ wave 9 craft ====
# Everything below is pure data the draw code builds AND the tests read, so the
# lighting, the broadside, the wreck and the HUD can be checked without pixels.


## Every hull colour goes through the same haze mix the weather gives the far
## ship, whether it is asked for on a live frame or from a test.
func _zone_color(base: Color, side: String, a: float = 1.0) -> Color:
	var c: Color = _lit(base)
	c = c.lerp(C_HAZE, HAZE_MIX_THEM if side == "them" else HAZE_MIX_ME)
	return Color(c.r, c.g, c.b, c.a * clampf(a, 0.0, 1.0))


## §1 — the three hull zone fills: sunlit upper strake (+12 %), mid body and
## shadowed underside (-22 % toward the water), plus the warm bounce the flames
## throw back onto the hull.
## { "zones", "colors": [upper, mid, lower], "upper", "mid", "lower",
##   "strake_frac", "underside_frac", "bounce", "bounce_alpha", "bounce_on" }
func hull_zone_spec(side: String) -> Dictionary:
	var tint: Color = C_HULL_ME if side == "me" else C_HULL_THEM
	var upper: Color = _zone_color(tint.lightened(STRAKE_LIGHTEN), side, 1.0)
	var mid: Color = _zone_color(tint, side, 1.0)
	var lower: Color = _zone_color(tint.darkened(UNDERSIDE_DARKEN), side, 1.0)
	var lvl: float = _fire_level(side)
	return {
		"zones": HULL_ZONES,
		"colors": [upper, mid, lower],
		"upper": upper,
		"mid": mid,
		"lower": lower,
		"strake_frac": STRAKE_FRAC,
		"underside_frac": UNDERSIDE_FRAC,
		"bounce": _zone_color(BOUNCE_COLOR, side, 1.0),
		"bounce_alpha": (clampf(BOUNCE_MIN + (BOUNCE_MAX - BOUNCE_MIN) * lvl, BOUNCE_MIN, BOUNCE_MAX)
			if lvl > 0.0 else 0.0),
		"bounce_on": lvl > 0.0
	}


## §1 — the hull silhouette cut into three vertical bands at STRAKE_FRAC and
## UNDERSIDE_FRAC of the LOCAL depth. Each band is a strip between two curves
## sampled at the same local x, so no fill can ever spill off the hull. Returns
## [upper, mid, lower] in hull-local space, +x toward the bow.
func hull_zone_polys(l_px: float, b_px: float, facing: int) -> Array:
	var n: int = 10
	var upper := PackedVector2Array()
	var mid := PackedVector2Array()
	var lower := PackedVector2Array()
	for i in range(n + 1):
		var t: float = float(i) / float(n)
		var x: float = lerpf(-0.44, 0.50, t) * l_px * float(facing)
		var sh: float = _sheer(t, b_px)
		var kl: float = _keel(t, b_px)
		upper.append(Vector2(x, sh))
		lower.append(Vector2(x, kl - (kl - sh) * UNDERSIDE_FRAC))
		mid.append(Vector2(x, sh + (kl - sh) * STRAKE_FRAC))
	for i in range(n, -1, -1):
		var t2: float = float(i) / float(n)
		var x2: float = lerpf(-0.44, 0.50, t2) * l_px * float(facing)
		var sh2: float = _sheer(t2, b_px)
		var kl2: float = _keel(t2, b_px)
		upper.append(Vector2(x2, sh2 + (kl2 - sh2) * STRAKE_FRAC))
		mid.append(Vector2(x2, kl2 - (kl2 - sh2) * UNDERSIDE_FRAC))
		lower.append(Vector2(x2, kl2))
	return [upper, mid, lower]


## The square sail's belly: five points, deepening with the cloth that is set.
## Below SAIL_LOW the foot is cut into scallops instead of a belly.
func sail_fill_points(top: Vector2, width: float, height: float, facing: int,
		billow: float, scallop: bool = false) -> PackedVector2Array:
	var fwd: float = width * 0.5 * float(facing)
	var aft: float = -width * 0.5 * float(facing)
	var tl: Vector2 = top + Vector2(aft, 0.0)
	var tr: Vector2 = top + Vector2(fwd, 0.0)
	if scallop:
		var pts := PackedVector2Array([tl, tr])
		var steps: int = 8
		for k in range(steps + 1):
			var u: float = float(k) / float(steps)
			var x: float = top.x + lerpf(fwd, aft, u) * 0.92
			var dip: float = 0.86 + 0.10 * absf(sin(float(k) * PI / 2.0))
			pts.append(Vector2(x, top.y + height * dip))
		return pts
	var br: Vector2 = top + Vector2(fwd * 0.92, height * 0.96)
	var mid: Vector2 = top + Vector2(0.0, height * (0.98 + 0.14 * clampf(billow, 0.0, 1.0)))
	var bl: Vector2 = top + Vector2(aft * 0.92, height * 0.96)
	return PackedVector2Array([tl, tr, br, mid, bl])


## The cloth set on a ship: `ship.sail` (or sail_hp in the sim), 0..1.
func _sail_level(side: String) -> float:
	var ship: Dictionary = _ship_dict(side)
	if ship.is_empty():
		return 1.0
	return clampf(float(ship.get("sail", ship.get("sail_hp", 1.0))), 0.0, 1.0)


## §1 — one square sail's craft as data: a belly highlight 18 % lighter than
## the cloth, a trailing shadow lobe on the lee edge, a reef band at the foot
## and a 1 px light edge on the sunward side. Below SAIL_LOW (0.35) the sail
## scallops and loses the highlight.
## { "sail_fill", "billow", "highlight", "scallop", "reef", "edge_px",
##   "highlight_color", "lobe_color", "reef_color", "edge_color", "base" }
func sail_spec(side: String, base: Color = C_SAIL) -> Dictionary:
	var fill: float = _sail_level(side)
	var low: bool = fill < SAIL_LOW
	return {
		"sail_fill": fill,
		"billow": (0.55 + 0.45 * fill) if not low else clampf(fill / SAIL_LOW, 0.0, 1.0) * 0.35,
		"highlight": not low,
		"scallop": low,
		"reef": true,
		"edge_px": SAIL_EDGE_PX,
		"highlight_color": _zone_color(base.lightened(SAIL_BELLY_LIGHTEN), side, 0.85),
		"lobe_color": _zone_color(base.darkened(0.24), side, 0.55),
		"reef_color": _zone_color(base.darkened(0.16), side, 0.82),
		"edge_color": _zone_color(C_RIM.lightened(0.25), side, 0.85),
		"base": _zone_color(base, side, 1.0)
	}


## §1 — masts and yards: a 2 px dark line with a 1 px light edge on the sunward
## side, fighting tops drawn as small ellipses.
func mast_spec() -> Dictionary:
	return {
		"dark_px": MAST_DARK_PX,
		"light_px": MAST_LIGHT_PX,
		"top": "ellipse",
		"tops_per_mast": 1,
		"dark_color": C_MAST.darkened(0.25),
		"light_color": C_MAST.lightened(0.28)
	}


## The whole lighting block, published in state()["lighting"].
func lighting_spec() -> Dictionary:
	return {
		"zones": HULL_ZONES,
		"me": {"hull": hull_zone_spec("me"), "sail": sail_spec("me", C_SAIL)},
		"them": {"hull": hull_zone_spec("them"), "sail": sail_spec("them", C_SAIL)},
		"sail_level": {"me": _sail_level("me"), "them": _sail_level("them")},
		"mast": mast_spec()
	}


## Ellipse perimeter (Godot has no draw_ellipse): n points around a centre.
func _ellipse_points(center: Vector2, rx: float, ry: float, n: int = 14) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(n):
		var ang: float = TAU * float(i) / float(n)
		pts.append(center + Vector2(cos(ang) * rx, sin(ang) * ry))
	return pts


## A four-point star for the muzzle flash: 8 vertices, outer/inner radius.
func star_points(center: Vector2, r_out: float, r_in: float, points: int = 4,
		rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(points * 2):
		var ang: float = rot + TAU * float(i) / float(points * 2)
		var rr: float = r_out if i % 2 == 0 else r_in
		pts.append(center + Vector2(cos(ang), sin(ang)) * rr)
	return pts


# --------------------------------------------------------- §2 broadside feel --

## The gun's caliber for the muzzle star: the ship def's cannon list, falling
## back to a 12-pdr when a duel does not expose one.
func _muzzle_caliber(side: String, gun: int) -> float:
	if duel != null and duel.has_method("def_for"):
		var d = duel.def_for(side)
		if d is Dictionary:
			var guns = (d as Dictionary).get("cannons", [])
			if guns is Array and (guns as Array).size() > 0:
				var idx: int = clampi(gun, 0, (guns as Array).size() - 1)
				var g0 = (guns as Array)[idx]
				if g0 is Dictionary:
					return clampf(float((g0 as Dictionary).get("caliber", 12.0)), 3.0, 64.0)
	return 12.0


## §2 — the three-frame muzzle star, scaled by caliber.
## { "frames", "stage_s", "caliber", "scale", "layers": [{name, color, scale, radius}] }
func muzzle_star_spec(caliber: float = 12.0) -> Dictionary:
	var scale: float = clampf(caliber / 12.0, 0.7, 1.6)
	return {
		"frames": STAR_FRAMES,
		"stage_s": STAR_STAGE_S,
		"caliber": caliber,
		"scale": scale,
		"layers": [
			{"name": "outer", "color": Color(0.92, 0.52, 0.18), "scale": 1.0, "radius": 22.0 * scale},
			{"name": "mid", "color": Color(0.94, 0.84, 0.42), "scale": 0.66, "radius": 15.0 * scale},
			{"name": "core", "color": Color(0.94, 0.94, 0.86), "scale": 0.36, "radius": 8.0 * scale}
		]
	}


## Which of the three star frames a puff is burning: 0, 1, 2, then -1.
func muzzle_star_frame(sm: Dictionary) -> int:
	var age: float = float(sm.get("t", -1.0))
	if age < 0.0 or age >= STAR_STAGE_S * float(STAR_FRAMES):
		return -1
	return clampi(int(age / STAR_STAGE_S), 0, STAR_FRAMES - 1)


## A smoke puff's radius at age t in 0..1: 6 px -> 26 px, monotonic.
func smoke_puff_radius(t: float) -> float:
	return lerpf(SMOKE_R0, SMOKE_R1, pow(clampf(t, 0.0, 1.0), 0.55))


## A smoke puff's peak alpha at age t: 0.55 -> 0.0.
func smoke_puff_alpha(t: float) -> float:
	return SMOKE_ALPHA0 * clampf(1.0 - t, 0.0, 1.0)


## §2 — a puff is three overlapping circles: core, mid, thin outer. Each circle
## carries its own radius and alpha, so the bank can be counted and faded
## without a renderer.
func smoke_circles(sm: Dictionary) -> Array:
	var u: float = clampf(float(sm.get("t", 0.0)) / maxf(float(sm.get("life", SMOKE_LIFE)), 0.001), 0.0, 1.0)
	var drift: Vector2 = sm.get("drift", WIND_DRIFT)
	var pos: Vector2 = (sm["pos"] as Vector2) + drift * u
	var r: float = smoke_puff_radius(u)
	var a: float = smoke_puff_alpha(u)
	return [
		{"kind": "core", "pos": pos, "r": r * 0.62, "alpha": a},
		{"kind": "mid", "pos": pos + Vector2(r * 0.26, -r * 0.18), "r": r * 0.84, "alpha": a * 0.78},
		{"kind": "outer", "pos": pos + Vector2(-r * 0.24, r * 0.14), "r": r, "alpha": a * 0.58}
	]


## The smoke alpha still on screen: the salvo's cloud density, summed.
func smoke_total_alpha() -> float:
	var total: float = 0.0
	for sm in _smoke:
		if float(sm.get("t", -1.0)) < 0.0:
			continue
		for circ in smoke_circles(sm):
			total += float((circ as Dictionary)["alpha"])
	return total


## §2 — the screen shake a hit of `damage` throws: clamp(damage * 0.45, 6, 14).
func shake_for(damage: float) -> float:
	return clampf(damage * SHAKE_PER_DMG, SHAKE_MIN, SHAKE_MAX)


## The shake still running: full at the hit, zero once SHAKE_DECAY_S has passed.
func shake_value() -> float:
	if _shake_t >= SHAKE_DECAY_S:
		return 0.0
	return _shake_amp * (1.0 - _shake_t / SHAKE_DECAY_S)


## The world-space offset of this frame, in px, at most the shake amplitude.
func shake_offset() -> Vector2:
	var s: float = shake_value()
	if s <= 0.001:
		return Vector2.ZERO
	var ph: float = _clock * 61.0
	return Vector2(sin(ph) * s * 0.62, cos(ph * 1.63) * s * 0.42)


## One hit = one shake of clamp(damage * 0.45, 6, 14) px decaying over 0.35 s
## and a one-frame white flash at 0.35 on the hull that was struck.
func _register_hit(from_side: String, damage: float) -> void:
	_shake_amp = shake_for(damage)
	_shake_t = 0.0
	_flash = FLASH_ALPHA
	_flash_side = "them" if from_side == "me" else "me"


## How far a hull has sunk: 1.4 x her beam over SINK_TIME_S (3.5 s).
func submerge_px(side: String) -> float:
	var g: Dictionary = _ship_geom(side)
	return SINK_SUBMERGE_BEAMS * float(g["B"]) * pow(_sink_frac(side, _dst()), 1.3)


## The ship's screen transform: centre (with the sink offset), rotation and
## alpha. Shared by the hull, the hit flash and the label so they cannot drift.
func _ship_xform(side: String, g: Dictionary, st: Dictionary) -> Dictionary:
	var b_px: float = float(g["B"])
	var l_px: float = float(g["L"])
	var facing: float = 1.0 if side == "me" else -1.0
	var sink_f: float = _sink_frac(side, st)
	var alpha: float = 1.0
	var off := Vector2.ZERO
	var extra_ang: float = 0.0
	if sink_f > 0.0:
		off.y += SINK_SUBMERGE_BEAMS * b_px * pow(sink_f, 1.3)
		off.x -= facing * sink_f * l_px * 0.08
		extra_ang = -facing * sink_f * 0.20
		alpha = clampf(1.0 - maxf(0.0, sink_f - 0.5) / 0.5, 0.0, 1.0)
	return {"center": (g["center"] as Vector2) + off, "ang": float(g["ang"]) + extra_ang,
		"alpha": alpha, "off": off, "sink_f": sink_f}


## §2 — how many planks a wreck throws: 12..18, derived from the hull's size so
## the same ship always breaks the same way.
func plank_count_for(g: Dictionary) -> int:
	var span: int = PLANKS_MAX - PLANKS_MIN + 1
	var k: int = int(round(float(g["L"]) + float(g["B"]) * 3.0)) % span
	return PLANKS_MIN + k


## §2 — the wreck goes over the side once: planks under gravity plus one foam
## burst at the waterline.
func _spawn_wreck(side: String, st: Dictionary) -> void:
	var g: Dictionary = _ship_geom(side, st)
	var n: int = plank_count_for(g)
	var ctr: Vector2 = g["center"]
	var l_px: float = float(g["L"])
	var b_px: float = float(g["B"])
	var facing: float = 1.0 if side == "me" else -1.0
	for i in range(n):
		var t: float = float(i) / float(maxi(n - 1, 1))
		var px: float = ctr.x + (t - 0.5) * l_px * 0.80
		var py: float = ctr.y - b_px * (0.10 + 0.35 * absf(_jit(i, 61)))
		var vx: float = facing * (30.0 + 90.0 * absf(_jit(i, 62))) + _jit(i, 63) * 30.0
		var vy: float = -(120.0 + 180.0 * absf(_jit(i, 64)))
		_planks.append({
			"side": side,
			"pos": Vector2(px, py),
			"vel": Vector2(vx, vy),
			"t": 0.0,
			"life": PLANK_LIFE + 0.35 * absf(_jit(i, 65)),
			"len": 8.0 + 7.0 * absf(_jit(i, 66)),
			"wid": 2.4 + 1.6 * absf(_jit(i, 67)),
			"rot": _jit(i, 68) * 3.0,
			"spin": _jit(i, 69) * 6.0,
			"seed": i
		})
	var wl: Vector2 = g["waterline"]
	_foam_bursts.append({
		"side": side,
		"pos": Vector2(wl.x, wl.y + b_px * 0.16),
		"t": 0.0,
		"life": 1.6,
		"r0": 8.0,
		"r1": l_px * 0.42,
		"seed": 0 if side == "me" else 17
	})


# ---------------------------------------------------------- §4 readability ----

## The hull fraction of a side, 0..1.
func _hull_frac(side: String) -> float:
	var s: Dictionary = _side(_dst(), side)
	if s.is_empty():
		return 0.0
	return clampf(float(s.get("hull", 0.0)) / maxf(float(s.get("hull_max", 1.0)), 0.001), 0.0, 1.0)


## The ghost hull chunk: when a hit lands the lost chunk is held at the old
## fraction and drains to the new one over GHOST_DRAIN_S (0.6 s).
func _update_ghost(dt: float) -> void:
	var st: Dictionary = _dst()
	for side in ["me", "them"]:
		var s: Dictionary = _side(st, side)
		if s.is_empty():
			continue
		var hf: float = _hull_frac(side)
		var prev: float = float(_last_hull[side])
		if prev < 0.0:
			_last_hull[side] = hf
			_ghost[side] = hf
			_ghost_start[side] = hf
			_ghost_target[side] = hf
			_ghost_t[side] = GHOST_DRAIN_S
			continue
		if hf < prev - 0.0005:
			# a hit landed: the drain starts from wherever the ghost is now
			_ghost_start[side] = maxf(float(_ghost[side]), prev)
			_ghost_target[side] = hf
			_ghost_t[side] = 0.0
			_last_hit_frac[side] = prev
		elif hf > prev + 0.0005:
			_last_hull[side] = hf
			_ghost[side] = hf
			_ghost_start[side] = hf
			_ghost_target[side] = hf
			_ghost_t[side] = GHOST_DRAIN_S
			_last_hit_frac[side] = -1.0
		_last_hull[side] = hf
		var t: float = float(_ghost_t[side])
		if t < GHOST_DRAIN_S:
			t = minf(t + dt, GHOST_DRAIN_S)
			_ghost_t[side] = t
			_ghost[side] = lerpf(float(_ghost_start[side]), float(_ghost_target[side]), t / GHOST_DRAIN_S)
			if t >= GHOST_DRAIN_S:
				_ghost[side] = hf
		else:
			_ghost[side] = hf


func ghost_frac(side: String) -> float:
	return clampf(float(_ghost.get(side, 0.0)), 0.0, 1.0)


func ghost_animating(side: String) -> bool:
	return float(_ghost_t.get(side, GHOST_DRAIN_S)) < GHOST_DRAIN_S - 0.0001 \
		and ghost_frac(side) > _hull_frac(side) + 0.0005


## The hull bar's numeric labels: the percent and the raw count.
func hull_label(side: String) -> String:
	return "%d%%" % int(round(_hull_frac(side) * 100.0))


func hull_value(side: String) -> String:
	var s: Dictionary = _side(_dst(), side)
	if s.is_empty():
		return "0/0"
	return "%d/%d" % [int(round(float(s.get("hull", 0.0)))), int(round(float(s.get("hull_max", 0.0))))]


## §4 — one reload pip per gun: ready when the gun's share of the cycle has run
## out, sweeping while its share sits between 0 and 1. At 75 % of a 4-gun
## cycle that is three ready and one still loading.
## [{ "index", "gun", "ready": bool, "sweep": float }]
func pips_from(guns: int, reload: float, reload_max: float) -> Array:
	var n: int = clampi(guns, 0, 12)
	var frac: float = 1.0 if reload <= 0.0 else clampf(1.0 - reload / maxf(reload_max, 0.01), 0.0, 1.0)
	var out: Array = []
	for i in range(n):
		var sweep: float = clampf(frac * float(n) - float(i), 0.0, 1.0)
		out.append({"index": i, "gun": i, "ready": sweep >= 0.999, "sweep": sweep})
	return out


func pips_for(side: String) -> Array:
	var s: Dictionary = _side(_dst(), side)
	if s.is_empty():
		return []
	return pips_from(int(s.get("guns", 0)), float(s.get("reload", 0.0)),
		float(s.get("reload_max", 1.0)))


## §4 — the range marker as data: where the current range sits on the 25..400 m
## band, the boarding zone and the number that rides with the marker.
func range_frac(range_m: float) -> float:
	return clampf((clampf(range_m, BOARD_ZONE_FROM, RANGE_MAX) - BOARD_ZONE_FROM)
		/ (RANGE_MAX - BOARD_ZONE_FROM), 0.0, 1.0)


func range_marker(range_m: float) -> Dictionary:
	return {
		"value_m": range_m,
		"text": "%d m" % int(round(range_m)),
		"frac": range_frac(range_m),
		"zone_from": BOARD_ZONE_FROM,
		"zone_to": BOARD_ZONE_TO,
		"zone_frac0": range_frac(BOARD_ZONE_FROM),
		"zone_frac1": range_frac(BOARD_ZONE_TO),
		"hatched": true,
		"hatch_lines": 5,
		"marker": true
	}


## §4 — the fire smoke column: when fire passes 0.6 one column of rolling puffs
## climbs off the hull for COLUMN_LIFE_S (3 s).
func _update_columns(dt: float) -> void:
	var st: Dictionary = _dst()
	for side in ["me", "them"]:
		for col in _columns:
			if String((col as Dictionary)["side"]) == side:
				(col as Dictionary)["t"] = float((col as Dictionary)["t"]) + dt
		var live: bool = false
		for i in range(_columns.size() - 1, -1, -1):
			var c: Dictionary = _columns[i]
			if float(c["t"]) >= float(c["life"]):
				_columns.remove_at(i)
		for c2 in _columns:
			if String((c2 as Dictionary)["side"]) == side:
				live = true
		if _fire_level(side) > FIRE_COLUMN_AT and not live:
			_columns.append({"side": side, "t": 0.0, "life": COLUMN_LIFE_S,
				"n": COLUMN_PUFFS, "seed": 0 if side == "me" else 23})


## The column's puffs at the column's current age: born low on the hull, each
## one climbing and thinning as it goes. [{ "pos", "r", "alpha", "u" }]
func column_puffs(col: Dictionary, g: Dictionary) -> Array:
	var t: float = clampf(float(col.get("t", 0.0)) / maxf(float(col.get("life", COLUMN_LIFE_S)), 0.001), 0.0, 1.0)
	var ctr: Vector2 = g["center"]
	var b_px: float = float(g["B"])
	var n: int = int(col.get("n", COLUMN_PUFFS))
	var out: Array = []
	for i in range(n):
		var u: float = float(i) / float(maxi(n - 1, 1))
		var age: float = clampf(t * 1.4 - u * 0.45, 0.0, 1.0)
		var y: float = ctr.y - b_px * (0.20 + (1.55 + 0.45 * absf(_jit(i, 71))) * age)
		var x: float = ctr.x + (u - 0.5) * float(g["L"]) * 0.42 \
			+ sin(age * 4.0 + float(i)) * b_px * 0.10 + WIND_DRIFT.x * age * 0.08
		var r: float = b_px * (0.10 + 0.34 * age) * (0.8 + 0.3 * absf(_jit(i, 72)))
		out.append({"pos": Vector2(x, y), "r": r,
			"alpha": (1.0 - age) * 0.55 * minf(1.0, 3.0 * t), "u": u})
	return out


## §3 — the clearance report for the log plate: hull, controls, viewport and
## the gap to the button row, so the measured overlap can be tested.
func log_clear_report() -> Dictionary:
	var sz: Vector2 = _view_size()
	var r: Rect2 = log_rect_at(sz)
	var hull_r: Rect2 = _ship_rect(_geom_for(sz, "me"))
	var band: Dictionary = _layout(sz)
	var controls: Array = []
	for id in band:
		controls.append(band[id])
	for id2 in _extra_layout(sz):
		controls.append(_extra_layout(sz)[id2])
	var hit_ctl: bool = false
	for ctl in controls:
		if r.intersects(ctl):
			hit_ctl = true
	var fire_r: Rect2 = band.get("fire", Rect2(0.0, sz.y - 28.0 - BTN_H, 1.0, BTN_H))
	return {
		"hull_clear": not r.intersects(hull_r),
		"controls_clear": not hit_ctl,
		"inside": Rect2(Vector2.ZERO, sz).encloses(r),
		"gap": fire_r.position.y - r.end.y,
		"hull_rect": _rect4(hull_r),
		"rect": _rect4(r)
	}


## Every ship colour goes through here: clamped to the 6..94 % lightness band
## and, while the enemy is being drawn, mixed toward the horizon haze.
func _col(base: Color, a: float) -> Color:
	var c: Color = _lit(base)
	if _haze > 0.0:
		c = c.lerp(C_HAZE, clampf(_haze, 0.0, 1.0))
	return Color(c.r, c.g, c.b, c.a * clampf(a, 0.0, 1.0))


# ---------------------------------------------------------------- drawing ---

func _draw_screen() -> void:
	var c: Control = root
	if c == null:
		return
	var sz: Vector2 = c.size
	if sz.x < 10.0 or sz.y < 10.0:
		return
	_draw_backdrop(c, sz)
	if duel == null:
		_draw_no_enemy(c, sz)
		return
	var st: Dictionary = _dst()
	# wave 9 §2: the world shakes on every hit; the HUD is drawn unshaken
	_shake_off = shake_offset()
	c.draw_set_transform(_shake_off, 0.0, Vector2.ONE)
	_draw_ship(c, "them", st)
	_draw_ship(c, "me", st)
	if _grapple_active():
		_draw_grapple(c, st)
	_draw_wreck(c, st)
	_draw_columns(c, st)
	_draw_smoke(c)
	_draw_shots(c)
	_draw_splashes(c)
	_draw_splinters(c)
	_draw_hit_flash(c, st)
	_draw_pops(c)
	_draw_hud(c, sz, st)


func _draw_backdrop(c: Control, sz: Vector2) -> void:
	if _ocean_band_agrees():
		_ocean_band.draw(c, sz, _clock)
	else:
		_draw_sky(c, sz)
		_draw_sea(c, sz)
	# wave 10 §6: the birds fly over whichever sky was drawn — the ocean band
	# draws its own backdrop, so they cannot live inside _draw_sky alone.
	_draw_birds(c, sz)


## Child C's 2D sea is only usable when its horizon agrees with ours:
## ocean_band hardcodes HORIZON_AT 0.60 while the enemy waterline — and so the
## horizon — is at 0.58. Rather than float the far hull in the sky we draw the
## sky and sea ourselves; the helper keeps its own suite.
func _ocean_band_agrees() -> bool:
	return _ocean_ok and _ocean_band != null and absf(_ocean_horizon - HORIZON_FRAC) <= 0.005


## Sun column: one place for the x the sky, the glow and the sea path agree on.
func _sun_x(sz: Vector2) -> float:
	return sz.x * SUN_X_FRAC


## Sky, sun and haze laid out once, so _draw_sky draws what the tests count.
func _sky_spec(sz: Vector2) -> Dictionary:
	var hy: float = _horizon(sz)
	var clouds: Array = []
	for i in range(CLOUD_BANDS):
		var t: float = float(i) / float(maxi(CLOUD_BANDS - 1, 1))
		var w: float = sz.x * (0.30 + 0.15 * float(i))
		var y: float = hy * (0.12 + 0.20 * t)
		var drift: float = _clock * (4.0 + 2.0 * float(i))
		var x: float = fmod(sz.x * 0.05 + float(i) * 317.0 + drift, sz.x + w * 2.0) - w
		clouds.append({"rect": Rect2(x, y, w, 4.0 + 2.4 * float(i)), "t": t})
	var sun := Vector2(_sun_x(sz), hy - sz.y * 0.10)
	var rings: Array = []
	for k in range(SUN_RINGS):
		var f: float = float(k + 1) / float(SUN_RINGS)
		rings.append({"pos": sun, "r": 15.0 + 34.0 * f, "a": 0.075 * (1.0 - 0.55 * f)})
	return {"clouds": clouds, "rings": rings, "sun": sun, "horizon": hy}


func _draw_sky(c: Control, sz: Vector2) -> void:
	var spec: Dictionary = _sky_spec(sz)
	var hy: float = float(spec["horizon"])
	# vertical gradient, three stops, so the sky warms toward the water
	var bands: int = 20
	for i in range(bands):
		var t: float = float(i) / float(bands - 1)
		var col: Color = C_SKY_TOP.lerp(C_SKY_MID, t / 0.55) if t < 0.55 \
			else C_SKY_MID.lerp(C_SKY_LOW, (t - 0.55) / 0.45)
		c.draw_rect(Rect2(0.0, hy * float(i) / float(bands), sz.x, hy / float(bands) + 1.0), _lit(col))
	# three cloud bands: a soft bar with a lit top edge and rounded ends
	for cl in (spec["clouds"] as Array):
		var r: Rect2 = cl["rect"]
		c.draw_rect(r, Color(C_CLOUD.r, C_CLOUD.g, C_CLOUD.b, 0.34))
		c.draw_rect(Rect2(r.position + Vector2(r.size.x * 0.06, 0.0),
			Vector2(r.size.x * 0.88, maxf(1.0, r.size.y * 0.34))),
			Color(C_CLOUD_HI.r, C_CLOUD_HI.g, C_CLOUD_HI.b, 0.30))
		c.draw_circle(r.position + Vector2(0.0, r.size.y * 0.5), r.size.y * 0.5,
			Color(C_CLOUD.r, C_CLOUD.g, C_CLOUD.b, 0.28))
		c.draw_circle(r.position + Vector2(r.size.x, r.size.y * 0.5), r.size.y * 0.5,
			Color(C_CLOUD.r, C_CLOUD.g, C_CLOUD.b, 0.28))
	# low sun: disc plus a five-ring glow
	for ring in (spec["rings"] as Array):
		c.draw_circle(ring["pos"], float(ring["r"]),
			Color(C_RIM.r, C_RIM.g, C_RIM.b, float(ring["a"])))
	c.draw_circle(spec["sun"], 13.0, Color(0.94, 0.82, 0.50, 0.86))
	c.draw_circle(spec["sun"], 7.0, Color(0.94, 0.90, 0.66, 0.92))
	# horizon haze band, on the enemy waterline: three strips, densest at the line
	for k in range(3):
		var hgt: float = 9.0 + 7.0 * float(k)
		c.draw_rect(Rect2(0.0, hy - hgt, sz.x, hgt),
			Color(C_HAZE.r, C_HAZE.g, C_HAZE.b, 0.09 + 0.055 * float(k)))
	c.draw_line(Vector2(0.0, hy), Vector2(sz.x, hy), Color(C_HAZE.r, C_HAZE.g, C_HAZE.b, 0.42), 1.5)


## wave 10 §6: three birds drift across the sky at 8..14 px/s, a pure function
## of the clock — they wrap at the edge and never share RNG.
func _draw_birds(c: Control, sz: Vector2) -> void:
	for bd in birds(sz):
		var b: Dictionary = bd
		var bp := Vector2(float(b["x"]), float(b["y"]))
		var flap: float = float(b["flap"]) * 2.0
		c.draw_line(bp + Vector2(-5.0, -1.0 + flap), bp + Vector2(0.0, 1.0),
			Color(C_BIRD.r, C_BIRD.g, C_BIRD.b, 0.62), 1.2)
		c.draw_line(bp + Vector2(5.0, -1.0 + flap), bp + Vector2(0.0, 1.0),
			Color(C_BIRD.r, C_BIRD.g, C_BIRD.b, 0.62), 1.2)


func _draw_sea(c: Control, sz: Vector2) -> void:
	var hy: float = _horizon(sz)
	var sea_h: float = sz.y - hy
	# base water, darker as it comes toward the viewer
	c.draw_rect(Rect2(0.0, hy, sz.x, sea_h), _lit(C_SEA))
	# the water right under the horizon is the palest it gets
	c.draw_rect(Rect2(0.0, hy, sz.x, sea_h * 0.14), _lit(C_SEA_FAR))
	for i in range(1, 8):
		var u: float = float(i) / 7.0
		c.draw_rect(Rect2(0.0, hy + sea_h * u, sz.x, sea_h * (1.0 - u) + 1.0),
			_lit(C_SEA.lerp(C_SEA_LOW, 0.75 * u)))
	# the far water is hazier than the near water
	c.draw_rect(Rect2(0.0, hy, sz.x, sea_h * 0.12), Color(C_HAZE.r, C_HAZE.g, C_HAZE.b, 0.20))
	# and the haze band straddles the line: a little of it spills onto the sea
	c.draw_rect(Rect2(0.0, hy, sz.x, 7.0), Color(C_HAZE.r, C_HAZE.g, C_HAZE.b, 0.16))
	# sun path: a widening column of broken light from the sun toward us
	var sun_x: float = _sun_x(sz)
	for i in range(14):
		var u2: float = float(i) / 13.0
		var y2: float = hy + sea_h * pow(u2, 1.7)
		var w: float = sz.x * (0.015 + 0.095 * u2)
		c.draw_line(Vector2(sun_x - w * 0.5, y2), Vector2(sun_x + w * 0.5, y2),
			Color(C_RIM.r, C_RIM.g, C_RIM.b, 0.13 * (1.0 - 0.55 * u2)), 2.0)
	# perspective swell rows: thin and packed at the horizon, thick and wide low
	var rows: Array = _water_rows(sz)
	for i2 in range(rows.size()):
		var row: Dictionary = rows[i2]
		var y3: float = float(row["y"])
		var h3: float = float(row["h"])
		var dash: float = float(row["dash"])
		var a3: float = float(row["alpha"])
		var u3: float = float(row["u"])
		var speed: float = 7.0 + 26.0 * u3
		var off: float = fmod(_clock * speed + float(i2) * 53.0, sz.x + dash * 2.0) - dash
		var step: float = dash * 2.6
		var k2: float = 0.0
		while k2 < 7.0:
			var x0: float = off + k2 * step
			if x0 > -dash and x0 < sz.x + dash:
				c.draw_line(Vector2(x0, y3), Vector2(x0 + dash, y3),
					Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, a3 * 0.55), maxf(1.0, h3 * 0.30))
				c.draw_line(Vector2(x0 + dash * 0.30, y3 - h3 * 0.45),
					Vector2(x0 + dash * 0.78, y3 - h3 * 0.45),
					Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, a3 * 0.32), maxf(1.0, h3 * 0.18))
			k2 += 1.0


## One hull, back to front: shadow on the water, reflection, the ship in its
## own local space, then the foam collar and the name plaque. The enemy is
## drawn with _haze set, so every colour she uses is mixed toward the horizon.
func _draw_ship(c: Control, side: String, st: Dictionary) -> void:
	var g: Dictionary = _ship_geom(side, st)
	var xf: Dictionary = _ship_xform(side, g, st)
	var ctr: Vector2 = xf["center"]
	var off: Vector2 = xf["off"]
	var b_px: float = g["B"]
	var facing: int = 1 if side == "me" else -1
	var tint: Color = C_HULL_ME if side == "me" else C_HULL_THEM
	var alpha: float = float(xf["alpha"])
	_draw_shadow(c, side, g, alpha)
	_draw_reflection(c, side, g, tint, alpha)
	_haze = float(g["haze"])
	c.draw_set_transform(ctr + _shake_off, float(xf["ang"]))
	_draw_hull_local(c, g, facing, tint, alpha, side)
	_draw_bowsprit_local(c, g, facing, alpha)
	_draw_masts_local(c, g, facing, alpha, side, st)
	_draw_deck_crew(c, g, facing, side, alpha)
	_draw_fire_local(c, g, facing, alpha, side)
	_draw_holes_local(c, g, facing, alpha, side)
	c.draw_set_transform(_shake_off, 0.0, Vector2.ONE)
	_haze = 0.0
	# foam collar on our waterline; hers is 0.7x, the wake of a further ship
	_draw_foam(c, side, g, alpha)
	# wave 10 §4: the crisp 2 px dark waterline is stroked last, over the foam
	# collar, so it stays a clean line at each hull's own waterline.
	_haze = float(g["haze"])
	c.draw_set_transform(ctr + _shake_off, float(xf["ang"]))
	c.draw_polyline(waterline_path(float(g["L"]), float(g["B"]), facing),
		_col(C_WATERLINE, alpha), WATERLINE_PX)
	c.draw_set_transform(_shake_off, 0.0, Vector2.ONE)
	_haze = 0.0
	var label: String = String((_side(st, side)).get("name", side)).to_upper()
	var label_y: float = ctr.y - b_px * 2.45
	c.draw_string(_font, Vector2(ctr.x - 120.0, label_y), label, HORIZONTAL_ALIGNMENT_CENTER, 240, 12,
		Color(0.92, 0.90, 0.82, 0.85 * alpha))


## Flat shadow on the water under the hull: the depth cue is its length
## (1.15 L for us, 0.72 L for her) and its offset (shorter for the far ship).
func _draw_shadow(c: Control, side: String, g: Dictionary, a: float) -> void:
	if a <= 0.01:
		return
	var wl: Vector2 = g["waterline"]
	var l: float = _shadow_len(side, g)
	var b: float = float(g["B"])
	var cy: float = wl.y + b * 0.60 + _shadow_off(side, g)
	var pts := PackedVector2Array()
	var n: int = 16
	for i in range(n):
		var ang: float = TAU * float(i) / float(n)
		pts.append(Vector2(wl.x + cos(ang) * l * 0.5, cy + sin(ang) * b * 0.20))
	var strength: float = 0.30 if side == "me" else 0.20
	c.draw_colored_polygon(pts, Color(C_SHADOW.r, C_SHADOW.g, C_SHADOW.b, strength * a))


## Flipped hull under the waterline at 35 % alpha, blurred by three offset
## copies. The mirror is done on the points (and the ring reversed) so the fill
## keeps a valid winding; the flip is about the keel line, so it reads as a
## smear on the sea rather than a double of the hull.
func _draw_reflection(c: Control, side: String, g: Dictionary, tint: Color, a: float) -> void:
	if a <= 0.01:
		return
	var wl: Vector2 = g["waterline"]
	var l: float = float(g["L"])
	var b: float = float(g["B"])
	var facing: int = int(g["facing"])
	var ang: float = float(g["ang"])
	var water: Color = C_REFLECT.lerp(tint, 0.32).lerp(C_HAZE, float(g["haze"]))
	var step_a: float = REFLECT_ALPHA / float(REFLECT_COPIES)
	var hull: PackedVector2Array = hull_points(Vector2.ZERO, l, b, facing)
	var origin := Vector2(wl.x, wl.y + b * 0.60)
	for k in range(REFLECT_COPIES):
		var dx: float = (float(k) - float(REFLECT_COPIES - 1) * 0.5) * b * 0.12
		var pts := PackedVector2Array()
		pts.resize(hull.size())
		for i in range(hull.size()):
			var lp: Vector2 = hull[hull.size() - 1 - i].rotated(ang)
			pts[i] = origin + Vector2(lp.x + dx, -lp.y)
		c.draw_colored_polygon(pts, Color(water.r, water.g, water.b, step_a * a))


## Foam collar at the waterline: a solid line hugging the hull, a broken outer
## line a little wider than her, and a hanging patch at the bow.
func _draw_foam(c: Control, side: String, g: Dictionary, a: float) -> void:
	if a <= 0.01:
		return
	var wl: Vector2 = g["waterline"]
	var l: float = float(g["L"])
	var b: float = float(g["B"])
	var f: float = float(g["facing"])
	var s: float = _foam_scale(side)
	var y: float = wl.y + b * 0.16
	var x0: float = wl.x - 0.46 * l
	var x1: float = wl.x + 0.48 * l
	# wave 10 §4: the collar is a 3..5 px band of broken runs with an
	# irregular top edge — never one straight bar.
	for seg in foam_collar_segments(side, g):
		var sd: Dictionary = seg
		c.draw_polyline(sd["points"], Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.60 * a),
			float(sd["thickness"]))
	for k in range(5):
		var t: float = (float(k) + 0.5) / 5.0
		var cx: float = lerpf(x0 - l * 0.05 * s, x1 + l * 0.05 * s, t)
		var w: float = l * 0.13 * s
		c.draw_line(Vector2(cx - w * 0.5, y + 3.5 * s), Vector2(cx + w * 0.5, y + 3.5 * s),
			Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.24 * a), maxf(1.0, 2.2 * s))
	c.draw_circle(Vector2(wl.x + 0.43 * l * f, y + 2.0 * s), b * 0.11 * s,
		Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.22 * a))
	# wake: three strokes trailing from the stern, widening as they run out —
	# the far ship's whole collar is 0.7x, so her wake is shorter too
	var stern: float = wl.x - 0.46 * l * f
	for k2 in range(3):
		var yy: float = y + 2.0 + float(k2) * 3.2 * s
		var w2: float = l * (0.09 + 0.07 * float(k2)) * s
		c.draw_line(Vector2(stern - w2 * 0.15, yy), Vector2(stern - w2, yy + 1.6 * float(k2)),
			Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.22 * a), maxf(1.0, 1.6 * s))


## Hull, deck, wales, wale stripe, gunports and stern castle, in ship-local
## space (origin on the waterline amidships, +x toward the enemy). Wave 9 §1:
## the hull is filled with THREE vertical zones — sunlit upper strake (+12 %),
## mid body, shadowed underside (-22 % toward the water) — cut at a fixed
## fraction of the local depth, then washed with the warm bounce of its own
## flames when it is burning.
func _draw_hull_local(c: Control, g: Dictionary, facing: int, tint: Color, a: float,
		side: String = "me") -> void:
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	var tier: int = int(g["tier"])
	var hull: PackedVector2Array = hull_points(Vector2.ZERO, l_px, b_px, facing)
	# the three light zones: the colour list the tests read from hull_zone_spec
	var zs: Dictionary = hull_zone_spec(side)
	var zones: Array = hull_zone_polys(l_px, b_px, facing)
	var fills: Array = zs["colors"]
	for k in range(HULL_ZONES):
		var fill: Color = fills[k]
		c.draw_colored_polygon(zones[k], Color(fill.r, fill.g, fill.b, a))
	# wave 10 §3: plank seams follow the sheer curve, 5 of them, alpha 0.18,
	# spaced so the gaps shrink toward the keel.
	for pline in hull_plank_lines(l_px, b_px, facing):
		c.draw_polyline(pline, _col(C_PLANK_SEAM, a * PLANK_SEAM_ALPHA), 1.0)
	# rim light on the sunward gunwale: a 2.5 px lighter edge along the sheer
	var rim := PackedVector2Array()
	for i in range(11):
		rim.append(hull[i])
	c.draw_polyline(rim, _col(C_RIM.lerp(tint, 0.18), a * 0.92), RIM_PX)
	# deck: a lighter strip under the sheer, with plank seams
	var deck := PackedVector2Array()
	var n: int = 8
	for i in range(n + 1):
		var t: float = float(i) / float(n)
		deck.append(Vector2(lerpf(-0.44, 0.50, t) * l_px * float(facing), _sheer(t, b_px) + b_px * 0.02))
	for i in range(n + 1):
		var t2: float = 1.0 - float(i) / float(n)
		deck.append(Vector2(lerpf(-0.44, 0.50, t2) * l_px * float(facing), _sheer(t2, b_px) + b_px * 0.115))
	c.draw_colored_polygon(deck, _col(C_DECK, a))
	for k in range(3):
		var py: float = b_px * (0.045 + 0.022 * float(k))
		c.draw_line(Vector2(-0.38 * l_px * float(facing), py), Vector2(0.44 * l_px * float(facing), py),
			_col(C_DECK.darkened(0.22), a * 0.55), 1.0)
	# waterline where the hull meets the sea is stroked in _draw_ship, after the
	# foam collar, so the 2 px dark line stays crisp on top of the foam.
	# wales: two thick strakes following the sheer, plus the gold wale stripe
	for k2 in range(2):
		var wy: float = b_px * (-0.01 + 0.075 * float(k2))
		var line := PackedVector2Array()
		for i2 in range(7):
			var t4: float = float(i2) / 6.0
			line.append(Vector2(lerpf(-0.41, 0.46, t4) * l_px * float(facing), wy + sin(PI * t4) * b_px * 0.02))
		c.draw_polyline(line, _col(tint.lightened(0.22), a), maxf(2.0, b_px * 0.045))
	var stripe := PackedVector2Array()
	for i3 in range(7):
		var t5: float = float(i3) / 6.0
		stripe.append(Vector2(lerpf(-0.40, 0.45, t5) * l_px * float(facing), b_px * 0.055 + sin(PI * t5) * b_px * 0.02))
	c.draw_polyline(stripe, _col(Color(0.58, 0.44, 0.18), a), maxf(2.0, b_px * 0.035))
	# gunports: one row, two on tier >= 3 hulls, each with a 1 px lid line and
	# a 2 px dark interior. On the firing side the lid line breaks for
	# PORT_OPEN_S (wave 10 §3/§5): the port visibly opens before the flash.
	var rows: int = 2 if tier >= 3 else 1
	var ports: int = clampi(int(round(l_px / 38.0)), 4, 11)
	var port: float = clampf(b_px * 0.11, 6.0, 9.0)
	var lid_open: bool = port_window_open(side)
	var lid_segs: Array = gunport_lid_segments(port, lid_open)
	for row in range(rows):
		var py2: float = b_px * (-0.055 + 0.085 * float(row))
		for i4 in range(ports):
			var t6: float = (float(i4) + 0.5) / float(ports)
			var px2: float = lerpf(-0.36, 0.42, t6) * l_px * float(facing)
			var prec := Rect2(px2 - port * 0.5, py2 - port * 0.5, port, port)
			c.draw_rect(prec, _col(Color(0.06, 0.06, 0.06, 0.96), a))
			# 2 px dark interior: an inner frame around the bore
			c.draw_rect(prec.grow(-GUNPORT_INTERIOR_PX * 0.5), _col(C_STROKE_MAST, a), false, GUNPORT_INTERIOR_PX)
			# 1 px gold lid line; broken in two pieces while the port is open
			for seg in lid_segs:
				var sd: Array = seg
				c.draw_line(Vector2(px2 + (sd[0] as Vector2).x, py2 + (sd[0] as Vector2).y),
					Vector2(px2 + (sd[1] as Vector2).x, py2 + (sd[1] as Vector2).y),
					_col(C_GOLD.darkened(0.35), a * 0.8), GUNPORT_LID_PX)
	# stern castle on tier >= 4: a raised quarterdeck block with lit windows
	if tier >= 4:
		var x0: float = -0.46 * l_px * float(facing)
		var x1: float = -0.20 * l_px * float(facing)
		var top: float = _sheer(0.02, b_px) - b_px * 0.34
		var base: float = _sheer(0.14, b_px)
		var castle := PackedVector2Array([
			Vector2(x0, base), Vector2(x1, base),
			Vector2(x1, top + b_px * 0.06), Vector2(lerpf(x0, x1, 0.5), top),
			Vector2(x0, top + b_px * 0.10)
		])
		c.draw_colored_polygon(castle, _col(tint.lightened(0.10), a))
		var cl := castle.duplicate()
		cl.append(castle[0])
		c.draw_polyline(cl, _col(tint.lightened(0.45), a), 1.5)
		for w in range(4):
			var wx: float = lerpf(x0, x1, 0.18 + 0.21 * float(w))
			c.draw_rect(Rect2(wx - 3.0, top + b_px * 0.10, 6.0, 5.0), _col(Color(0.94, 0.78, 0.42, 0.85), a))
	# rudder head at the stern
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(-0.44 * l_px * float(facing), b_px * 0.02),
		Vector2(-0.50 * l_px * float(facing), b_px * 0.10),
		Vector2(-0.44 * l_px * float(facing), b_px * 0.22)
	]), _col(tint.darkened(0.15), a))
	# wave 9 §1: a burning ship lights itself — a warm bounce wash over the hull
	if bool(zs["bounce_on"]):
		var bl: Color = zs["bounce"]
		c.draw_colored_polygon(hull, Color(bl.r, bl.g, bl.b, float(zs["bounce_alpha"]) * a))
	# wave 10 §1: the hull contour is drawn LAST, so it reads over the deck, the
	# wales and the gunports — 2.5 px of dark warm brown along the hull polygon.
	c.draw_polyline(hull_stroke_path(g), _col(C_STROKE_HULL, a), STROKE_HULL_PX)


## Bowsprit plus the jib that sets between it and the foremast.
func _draw_bowsprit_local(c: Control, g: Dictionary, facing: int, a: float) -> void:
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	var masts: int = int(g["masts"])
	var bow := Vector2(0.49 * l_px * float(facing), _sheer(0.92, b_px))
	var tip := Vector2(0.63 * l_px * float(facing), _sheer(0.92, b_px) - b_px * 0.40)
	c.draw_line(bow, tip, _col(C_MAST.darkened(0.10), a), maxf(2.0, b_px * 0.06))
	var fore_t: float = 1.0 / (float(masts) + 1.0)
	var fore_base := Vector2(lerpf(-0.30, 0.34, fore_t) * l_px * float(facing), _sheer(fore_t, b_px))
	var fore_top := fore_base + Vector2(0, -b_px * 1.55)
	var jib := PackedVector2Array([tip, fore_top, fore_base + Vector2(0.02 * l_px * float(facing), -b_px * 0.06)])
	c.draw_colored_polygon(jib, _col(C_SAIL_SHADE, a * 0.9))
	# wave 10 §1: the jib carries the same 1.5 px sail contour
	c.draw_polyline(PackedVector2Array([tip, fore_top, fore_base, tip]), _col(C_STROKE_SAIL, a), STROKE_SAIL_PX)
	c.draw_polyline(PackedVector2Array([tip, fore_top, fore_base]), _col(C_RIG, a), 1.0)


func _draw_masts_local(c: Control, g: Dictionary, facing: int, a: float, side: String, st: Dictionary) -> void:
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	var masts: int = int(g["masts"])
	var struck: bool = _struck(side, st)
	var ms: Dictionary = mast_spec()
	var tops: Array = []
	for i in range(masts):
		var t2: float = (float(i) + 1.0) / (float(masts) + 1.0)
		var bx: float = lerpf(-0.30, 0.34, t2) * l_px * float(facing)
		var by: float = _sheer(t2, b_px)
		var mast_h: float = maxf(b_px * (1.35 + 0.45 * (1.0 - absf(t2 - 0.55) * 1.5)), b_px * 1.15)
		var top := Vector2(bx, by - mast_h)
		# wave 9 §1: 2 px dark mast with a 1 px light edge on the sunward side
		c.draw_line(Vector2(bx, by + b_px * 0.06), top,
			_col(C_MAST.darkened(0.25), a), float(ms["dark_px"]))
		c.draw_line(Vector2(bx + float(facing) * float(ms["light_px"]), by + b_px * 0.06),
			top + Vector2(float(facing) * float(ms["light_px"]), 0.0),
			_col(C_MAST.lightened(0.28), a * 0.85), float(ms["light_px"]))
		# wave 10 §1: a 1 px dark contour down the lee edge of the mast
		c.draw_line(Vector2(bx - float(facing) * 1.5, by + b_px * 0.06),
			top + Vector2(-float(facing) * 1.5, 0.0),
			_col(C_STROKE_MAST, a), STROKE_MAST_PX)
		c.draw_line(top + Vector2(0, mast_h * 0.06), top + Vector2(0, -mast_h * 0.20),
			_col(C_MAST.darkened(0.25), a), 2.0)
		# fighting top: a small ellipse, lit on its sunward rim
		var top_pos := Vector2(bx, top.y + mast_h * 0.36)
		var top_e: PackedVector2Array = _ellipse_points(top_pos, b_px * 0.085, b_px * 0.030, 14)
		c.draw_colored_polygon(top_e, _col(C_MAST.lightened(0.14), a))
		c.draw_polyline(top_e, _col(C_RIM.lerp(C_MAST, 0.35), a * 0.70), 1.0)
		tops.append({"x": bx, "y": top.y, "base": by, "top": top_pos})
		# shrouds to both rails
		for s in range(-1, 2):
			var anchor := Vector2(bx + float(s) * l_px * 0.062 * float(facing), by + b_px * 0.03)
			c.draw_line(top + Vector2(0, mast_h * 0.10), anchor, _col(C_RIG, a * 0.55), 1.0)
		# three square sails on yards: belly highlight, trailing shadow lobe,
		# reef band at the foot, 1 px sunward edge. Below SAIL_LOW the cloth is
		# gone: it scallops and loses the highlight.
		var ss: Dictionary = sail_spec(side, C_SAIL)
		var low: bool = bool(ss["scallop"])
		var billow: float = float(ss["billow"])
		for s2 in range(3):
			var sy: float = by - mast_h * (0.30 + 0.235 * float(s2))
			if sy < top.y + mast_h * 0.07:
				continue
			var yard_w: float = l_px * (0.32 - 0.055 * float(s2))
			# yard: 2 px dark, 1 px light edge above it
			c.draw_line(Vector2(bx - yard_w * 0.5, sy), Vector2(bx + yard_w * 0.5, sy),
				_col(C_MAST.darkened(0.25), a), float(ms["dark_px"]))
			c.draw_line(Vector2(bx - yard_w * 0.5, sy - float(ms["light_px"])),
				Vector2(bx + yard_w * 0.5, sy - float(ms["light_px"])),
				_col(C_MAST.lightened(0.28), a * 0.85), float(ms["light_px"]))
			var sh: float = mast_h * 0.155
			var sail_col: Color = C_SAIL if s2 < 2 else C_SAIL_SHADE
			var sp: PackedVector2Array = sail_fill_points(Vector2(bx, sy + 1.5),
				yard_w * 0.94, sh, facing, billow, low)
			c.draw_colored_polygon(sp, _col(sail_col, a))
			# wave 10 §2: four curved seams following the belly of the cloth at
			# alpha 0.25 — the sail reads as woven cloth, not a filled shape.
			for k in range(SAIL_SEAMS):
				c.draw_polyline(sail_seam_points(Vector2(bx, sy + 1.5), yard_w * 0.94, sh,
					facing, billow, low, k), _col(C_SAIL_SEAM, a * SAIL_SEAM_ALPHA), 1.0)
			# the belly, 18 % lighter: an ellipse set toward the sunward side
			var hc: Color = ss["highlight_color"]
			if not low:
				c.draw_colored_polygon(_ellipse_points(
					Vector2(bx + yard_w * 0.10 * float(facing), sy + sh * (0.50 + 0.06 * billow)),
					yard_w * 0.27 * (0.70 + 0.30 * billow), sh * 0.30 * (0.70 + 0.30 * billow), 16),
					Color(hc.r, hc.g, hc.b, a * 0.85))
			# trailing shadow lobe: the lee edge of the cloth turns away from the light
			var lc: Color = ss["lobe_color"]
			var lee: float = -float(facing)
			c.draw_colored_polygon(PackedVector2Array([
				Vector2(bx + lee * yard_w * 0.47, sy + sh * 0.06),
				Vector2(bx + lee * yard_w * 0.44, sy + sh * 0.86),
				Vector2(bx + lee * yard_w * 0.16, sy + sh * 0.92),
				Vector2(bx + lee * yard_w * 0.10, sy + sh * 0.34)
			]), Color(lc.r, lc.g, lc.b, a * 0.55))
			# reef band at the foot
			var rc: Color = ss["reef_color"]
			c.draw_colored_polygon(PackedVector2Array([
				Vector2(bx - yard_w * 0.45, sy + sh * 0.80),
				Vector2(bx + yard_w * 0.45, sy + sh * 0.80),
				Vector2(bx + yard_w * 0.45, sy + sh * 0.94),
				Vector2(bx - yard_w * 0.45, sy + sh * 0.94)
			]), Color(rc.r, rc.g, rc.b, a * 0.82))
			# wave 10 §1: 1.5 px sail contour along the same polygon the cloth
			# was filled with, and §2 the 1 px bolt-rope around foot and leech.
			var spath: PackedVector2Array = sail_stroke_path(Vector2(bx, sy + 1.5),
				yard_w * 0.94, sh, facing, billow, low)
			c.draw_polyline(spath, _col(C_STROKE_SAIL, a), STROKE_SAIL_PX)
			var rope: Dictionary = sail_bolt_rope(Vector2(bx, sy + 1.5), yard_w * 0.94, sh,
				facing, billow, low)
			c.draw_polyline(rope["foot"], _col(C_BOLT_ROPE, a), BOLT_ROPE_PX)
			c.draw_polyline(rope["leech"], _col(C_BOLT_ROPE, a), BOLT_ROPE_PX)
			# 1 px light edge down the sunward edge of the cloth
			var ec: Color = ss["edge_color"]
			c.draw_line(Vector2(bx + yard_w * 0.47, sy + 1.5),
				Vector2(bx + yard_w * 0.43, sy + sh * (0.90 + 0.06 * billow)),
				Color(ec.r, ec.g, ec.b, a * 0.90), float(ss["edge_px"]))
		# the colours fly from the main mast
		if i == clampi(masts / 2, 0, masts - 1):
			_draw_colours(c, top + Vector2(0, -mast_h * 0.19), side, struck, a, facing)
	# stays: masthead to masthead and to the bowsprit
	for i2 in range(tops.size() - 1):
		c.draw_line(Vector2(float(tops[i2]["x"]), float(tops[i2]["y"])),
			Vector2(float(tops[i2 + 1]["x"]), float(tops[i2 + 1]["base"])), _col(C_RIG, a), 1.0)
	if tops.size() > 0:
		c.draw_line(Vector2(float(tops[0]["x"]), float(tops[0]["y"])),
			Vector2(0.60 * l_px * float(facing), _sheer(0.92, b_px) - b_px * 0.38), _col(C_RIG, a), 1.0)


## Pennant for us, the black flag for them; both come down and a white pennant
## goes up when the side has struck.
func _draw_colours(c: Control, pos: Vector2, side: String, struck: bool, a: float, facing: int) -> void:
	# wave 10 §6: the pennant is not a static triangle — it ripples through
	# three phases (dip, hop, curl) driven by the screen clock. The struck
	# colours keep their white pennant and the enemy keeps her black flag.
	var f: float = float(facing)
	if struck:
		var phs: int = pennant_phase()
		var dips: float = float(PENNANT_DIPS[phs])
		c.draw_line(pos, pos + Vector2(0, 11.0 * 1.4), _col(C_MAST, a), 1.5)
		c.draw_colored_polygon(PackedVector2Array([
			pos, pos + Vector2(15.3 * f, 2.0 + dips * 0.4),
			pos + Vector2(9.35 * f, 6.05 + dips * 0.5)
		]), _col(Color(0.94, 0.94, 0.94), a))
		c.draw_colored_polygon(PackedVector2Array([
			pos + Vector2(0, 14.3), pos + Vector2(11.9 * f, 15.95 + dips * 0.5),
			pos + Vector2(6.8 * f, 19.25 + dips * 0.5)
		]), _col(Color(0.85, 0.85, 0.82, 0.9), a * 0.85))
		return
	var pts: PackedVector2Array = pennant_points(pos, side, facing)
	if side == "them":
		c.draw_colored_polygon(pts, _col(Color(0.07, 0.07, 0.08), a))
		var loop: PackedVector2Array = pts.duplicate()
		loop.append(pts[0])
		c.draw_polyline(loop, _col(C_STROKE_MAST, a), STROKE_MAST_PX)
		var ph2: int = pennant_phase()
		var w: float = 17.0
		var h: float = 11.0
		var sx: float = pos.x + w * 0.44 * f
		var sy: float = pos.y + 1.0 + float(PENNANT_DIPS[ph2])
		c.draw_circle(Vector2(sx, sy + h * 0.45), 2.2, _col(Color(0.94, 0.94, 0.90), a))
		c.draw_line(Vector2(sx - 4.5, sy + h * 0.78), Vector2(sx + 4.5, sy + h * 0.16),
			_col(Color(0.94, 0.94, 0.90), a * 0.9), 1.2)
		c.draw_line(Vector2(sx - 4.5, sy + h * 0.16), Vector2(sx + 4.5, sy + h * 0.78),
			_col(Color(0.94, 0.94, 0.90), a * 0.9), 1.2)
	else:
		c.draw_colored_polygon(pts, _col(C_GOLD, a))
		var loop2: PackedVector2Array = pts.duplicate()
		loop2.append(pts[0])
		c.draw_polyline(loop2, _col(Color(0.36, 0.27, 0.10), a), STROKE_MAST_PX)


func _draw_deck_crew(c: Control, g: Dictionary, facing: int, side: String, a: float) -> void:
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	for i in range(3):
		var t: float = 0.26 + 0.22 * float(i)
		var x: float = lerpf(-0.30, 0.36, t) * l_px * float(facing)
		_draw_crew_figure(c, Vector2(x, _sheer(t, b_px) + b_px * 0.02), b_px * 0.26,
			float(i) * 1.9 + (0.0 if side == "me" else 2.3), side == "me", a)


## Same silhouette as scripts/render/crew_figure.gd: legs, torso, arms, head,
## hat — sized in pixels instead of metres.
func _draw_crew_figure(c: Control, base: Vector2, s: float, phase: float, mine: bool, a: float) -> void:
	var sway: float = sin(_clock * 7.0 + phase) * s * 0.05
	var p: Vector2 = base + Vector2(sway, 0.0)
	var skin := Color(0.78, 0.58, 0.42)
	var shirt := Color(0.66, 0.32, 0.24) if mine else Color(0.34, 0.29, 0.34)
	var pants := Color(0.18, 0.17, 0.18)
	var hat := Color(0.12, 0.10, 0.09)
	c.draw_line(p, p + Vector2(-s * 0.14, -s * 0.34), _col(pants, a), maxf(2.0, s * 0.13))
	c.draw_line(p, p + Vector2(s * 0.14, -s * 0.34), _col(pants, a), maxf(2.0, s * 0.13))
	c.draw_line(p + Vector2(0, -s * 0.33), p + Vector2(0, -s * 0.66), _col(shirt, a), maxf(2.5, s * 0.20))
	c.draw_line(p + Vector2(0, -s * 0.62), p + Vector2(-s * 0.20, -s * 0.45), _col(shirt, a), maxf(1.5, s * 0.09))
	c.draw_line(p + Vector2(0, -s * 0.62), p + Vector2(s * 0.20, -s * 0.45), _col(shirt, a), maxf(1.5, s * 0.09))
	c.draw_circle(p + Vector2(0, -s * 0.76), maxf(1.5, s * 0.10), _col(skin, a))
	c.draw_rect(Rect2(p + Vector2(-s * 0.13, -s * 0.88), Vector2(s * 0.26, s * 0.06)), _col(hat, a))


func _draw_fire_local(c: Control, g: Dictionary, facing: int, a: float, side: String) -> void:
	var lvl: float = _fire_level(side)
	if lvl <= 0.01 or a <= 0.01:
		return
	var b_px: float = g["B"]
	var base := Vector2(-0.10 * float(g["L"]) * float(facing), _sheer(0.35, b_px) + b_px * 0.02)
	for i in range(5):
		var ph: float = _clock * 11.0 + float(i) * 1.7
		var hgt: float = b_px * (0.35 + 0.55 * lvl) * (0.6 + 0.4 * absf(sin(ph)))
		var w: float = b_px * 0.12 * (1.0 - 0.12 * float(i))
		var bx: float = base.x + float(i - 2) * b_px * 0.10
		var tip := Vector2(bx + sin(ph * 0.7) * b_px * 0.05, base.y - hgt)
		c.draw_colored_polygon(PackedVector2Array([
			Vector2(bx - w, base.y), Vector2(bx + w, base.y), tip
		]), _col(Color(0.94, 0.46 + 0.12 * lvl, 0.12, 0.72), a))
		c.draw_circle(Vector2(bx, base.y - hgt * 0.28), maxf(1.5, w * 0.55),
			_col(Color(0.94, 0.84, 0.36, 0.85), a))


func _draw_holes_local(c: Control, g: Dictionary, facing: int, a: float, side: String) -> void:
	for h in _holes:
		if String(h["side"]) != side:
			continue
		var off: Vector2 = h["off"]
		var p := Vector2(off.x * float(facing), off.y)
		var r: float = float(h["size"])
		var pts := PackedVector2Array()
		for i in range(6):
			var ang: float = TAU * float(i) / 6.0 + float(h["t"]) * 0.1
			var rr: float = r * (0.75 + 0.35 * sin(float(i) * 2.3 + float(h["t"])))
			pts.append(p + Vector2(cos(ang) * rr, sin(ang) * rr * 0.8))
		c.draw_colored_polygon(pts, _col(Color(0.06, 0.06, 0.06, 0.85), a))
		c.draw_polyline(pts, _col(Color(0.55, 0.52, 0.45, 0.6), a), 1.0)


## Muzzle smoke (wave 9 §2): each puff is a BANK of three overlapping circles
## (core, mid, thin outer) that expand from SMOKE_R0 to SMOKE_R1 over SMOKE_LIFE,
## drift on the wind (-13, -34) and fade 0.55 -> 0.0, so a four-gun salvo reads
## as one rolling cloud. The first STAR_FRAMES frames of the flash draw a
## three-layer muzzle star (white core, yellow mid, orange outer) scaled by the
## gun's caliber. A puff waits out its gun's stagger before it appears.
func _draw_smoke(c: Control) -> void:
	for sm in _smoke:
		if float(sm["t"]) < 0.0:
			continue
		for circ in smoke_circles(sm):
			var cd: Dictionary = circ
			var kind: String = String(cd["kind"])
			var col := Color(0.90, 0.90, 0.86)
			if kind == "mid":
				col = Color(0.86, 0.86, 0.83)
			elif kind == "outer":
				col = Color(0.80, 0.80, 0.78)
			c.draw_circle(cd["pos"], float(cd["r"]), Color(col.r, col.g, col.b, float(cd["alpha"])))
		# the muzzle star burns IN FRONT of its own bank, for three frames
		var frame: int = muzzle_star_frame(sm)
		if frame >= 0:
			var spec: Dictionary = muzzle_star_spec(float(sm.get("caliber", 12.0)))
			var pos0: Vector2 = sm["pos"]
			var fade: float = 1.0 - 0.26 * float(frame)
			var rot: float = float(frame) * 0.42 + float(int(sm.get("gun", 0))) * 0.61
			for layer in (spec["layers"] as Array):
				var ld: Dictionary = layer
				var lc: Color = ld["color"]
				var rr: float = float(ld["radius"]) * fade
				c.draw_colored_polygon(star_points(pos0, rr, rr * 0.34, 4, rot),
					Color(lc.r, lc.g, lc.b, 0.92))


## Wreck debris (wave 9 §2): the foam burst at the waterline when she goes down,
## then the planks — 12..18 shards thrown off the hull, spinning as they fall
## under gravity, each one leaving a small ripple where it hits the water.
func _draw_wreck(c: Control, _st: Dictionary) -> void:
	for fb in _foam_bursts:
		var t: float = clampf(float(fb["t"]) / maxf(float(fb["life"]), 0.001), 0.0, 1.0)
		var p: Vector2 = fb["pos"]
		var r: float = lerpf(float(fb["r0"]), float(fb["r1"]), pow(t, 0.45))
		var fade: float = 1.0 - t
		c.draw_arc(p, r, PI + 0.08, TAU - 0.08, 22, Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.78 * fade), 3.2)
		c.draw_arc(p, r * 0.66, PI + 0.20, TAU - 0.20, 18, Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.55 * fade), 2.0)
		c.draw_line(p + Vector2(-r, 2.0), p + Vector2(r, 2.0), Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.60 * fade), 2.4)
		for k in range(8):
			var ang: float = PI + PI * (float(k) + 0.5) / 8.0
			var rr: float = r * (0.55 + 0.55 * absf(_jit(k, 81)))
			c.draw_circle(p + Vector2(cos(ang) * rr, sin(ang) * rr * 0.55 - 10.0 * t), 2.2,
				Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.65 * fade))
	for pl in _planks:
		var t2: float = clampf(float(pl["t"]) / maxf(float(pl["life"]), 0.001), 0.0, 1.0)
		var pa: float = 1.0 - t2 * t2
		var p2: Vector2 = pl["pos"]
		var wl_y: float = _waterline(String(pl["side"]), _view_size()) + 6.0
		if p2.y > wl_y:
			c.draw_arc(Vector2(p2.x, wl_y), 5.0 + 16.0 * t2, PI + 0.2, TAU - 0.2, 10,
				Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.55 * pa), 1.6)
		c.draw_set_transform(p2 + _shake_off, float(pl["rot"]), Vector2.ONE)
		c.draw_rect(Rect2(-float(pl["len"]) * 0.5, -float(pl["wid"]) * 0.5,
			float(pl["len"]), float(pl["wid"])), Color(0.48, 0.34, 0.19, pa))
		c.draw_line(Vector2(-float(pl["len"]) * 0.5, -float(pl["wid"]) * 0.5),
			Vector2(float(pl["len"]) * 0.5, -float(pl["wid"]) * 0.5),
			Color(0.62, 0.47, 0.28, pa), 1.0)
		c.draw_set_transform(_shake_off, 0.0, Vector2.ONE)


## Fire smoke columns (wave 9 §4): once fire passes 0.6 a column of rolling
## puffs climbs off the hull for COLUMN_LIFE_S (3 s).
func _draw_columns(c: Control, st: Dictionary) -> void:
	for col in _columns:
		var side: String = String((col as Dictionary)["side"])
		var g: Dictionary = _ship_geom(side, st)
		var fade: float = 1.0 - clampf(float((col as Dictionary)["t"])
			/ maxf(float((col as Dictionary)["life"]), 0.001), 0.0, 1.0)
		for puff in column_puffs(col, g):
			var pd: Dictionary = puff
			var al: float = float(pd["alpha"]) * fade
			if al <= 0.01:
				continue
			var pr: float = float(pd["r"])
			c.draw_circle(pd["pos"], pr, Color(0.42, 0.42, 0.43, al))
			c.draw_circle((pd["pos"] as Vector2) + Vector2(-pr * 0.25, -pr * 0.20),
				pr * 0.62, Color(0.56, 0.56, 0.56, al * 0.8))


## One frame of white on the hull that took the hit (wave 9 §2): the flash is
## published as state()["flash"] and drawn over the struck hull at 0.35 alpha.
func _draw_hit_flash(c: Control, st: Dictionary) -> void:
	if _flash <= 0.0 or _flash_side == "":
		return
	var g: Dictionary = _ship_geom(_flash_side, st)
	var xf: Dictionary = _ship_xform(_flash_side, g, st)
	c.draw_set_transform((xf["center"] as Vector2) + _shake_off, float(xf["ang"]), Vector2.ONE)
	var hull: PackedVector2Array = hull_points(Vector2.ZERO, float(g["L"]), float(g["B"]), int(g["facing"]))
	c.draw_colored_polygon(hull, Color(0.94, 0.94, 0.92, _flash * float(xf["alpha"])))
	c.draw_polyline(PackedVector2Array([hull[0], hull[5], hull[10]]),
		Color(0.94, 0.94, 0.92, _flash * 1.2 * float(xf["alpha"])), 2.0)
	c.draw_set_transform(_shake_off, 0.0, Vector2.ONE)


func _draw_shots(c: Control) -> void:
	for f in _fx:
		if float(f["wait"]) > 0.0:
			continue
		var t: float = clampf(float(f["t"]) / maxf(float(f["dur"]), 0.001), 0.0, 1.0)
		var to: Vector2 = f["to"]
		var pos: Vector2 = ball_at(f, t)
		var fade_a: float = 1.0
		if bool(f["done"]):
			fade_a = clampf(float(f["fade"]) / 0.45, 0.0, 1.0)
		# dotted trail: TRAIL_DASHES dots along the arc behind the ball, each
		# one further back and dimmer than the last
		for d in trail_points(f, t):
			var da: float = float((d as Dictionary)["alpha"]) * fade_a
			if da <= 0.01:
				continue
			var dp: Vector2 = (d as Dictionary)["pos"]
			var dr: float = 2.2 - 1.0 * float((d as Dictionary)["age"])
			c.draw_circle(dp, maxf(1.0, dr), Color(C_TRAIL.r, C_TRAIL.g, C_TRAIL.b, da))
		var kind: String = String(f.get("kind", "round"))
		if kind == "grape":
			for i in range(5):
				c.draw_circle(pos + Vector2(_jit(i, 21) * 5.0, _jit(i, 22) * 4.0), 1.8, C_BALL)
		elif kind == "chain":
			var d := Vector2(5.0, 1.5)
			c.draw_circle(pos - d, 1.9, C_BALL)
			c.draw_circle(pos + d, 1.9, C_BALL)
			c.draw_line(pos - d, pos + d, Color(0.45, 0.44, 0.40, 0.9), 1.0)
		else:
			c.draw_circle(pos, 3.2, C_BALL)
			c.draw_circle(pos + Vector2(-0.8, -0.8), 1.2, Color(0.75, 0.75, 0.70, 0.7))
		if bool(f["done"]):
			var a: float = fade_a
			var r: float = 4.0 + (1.0 - a) * 16.0
			if int(f["hits"]) > 0:
				c.draw_circle(to, r * 0.5, Color(0.94, 0.75, 0.35, 0.5 * a))
			else:
				c.draw_arc(to, r, PI + 0.4, TAU - 0.4, 12, Color(0.85, 0.92, 0.94, 0.55 * a), 2.0)


## Three-layer water column (contract §3): grey outer sheet, white core, and a
## foam ring spreading at the base. Rises fast, hangs, falls away.
func _draw_splashes(c: Control) -> void:
	for sp in _splash:
		var t: float = clampf(float(sp["t"]) / maxf(float(sp["life"]), 0.001), 0.0, 1.0)
		var sc: float = float(sp["scale"])
		var p: Vector2 = sp["pos"]
		var h: float = 62.0 * sc * sin(PI * minf(t * 1.25, 1.0)) * (1.0 - t * 0.35)
		var w: float = (5.0 + 7.0 * t) * sc
		var fade: float = 1.0 - t * t
		var rr: float = (8.0 + 26.0 * t) * sc
		for layer in range(SPLASH_LAYERS):
			if layer == 0:
				# grey outer sheet, wider and a little flatter than the core
				var wo: float = w * 1.55
				c.draw_colored_polygon(PackedVector2Array([
					p + Vector2(-wo, 4.0), p + Vector2(wo, 4.0),
					p + Vector2(wo * 0.30, -h * 0.94), p + Vector2(-wo * 0.30, -h * 0.86)
				]), Color(C_SPLASH_GREY.r, C_SPLASH_GREY.g, C_SPLASH_GREY.b, 0.55 * fade))
				for i in range(5):
					var dx: float = _jit(i, 31) * wo * 1.4
					var dy: float = -h * (0.70 + 0.32 * absf(_jit(i, 32)))
					c.draw_circle(p + Vector2(dx, dy + 4.0), 1.8 * sc,
						Color(C_SPLASH_GREY.r, C_SPLASH_GREY.g, C_SPLASH_GREY.b, 0.55 * (1.0 - t)))
			elif layer == 1:
				# white core
				var wc: float = w * 0.78
				c.draw_colored_polygon(PackedVector2Array([
					p + Vector2(-wc, 4.0), p + Vector2(wc, 4.0),
					p + Vector2(wc * 0.34, -h), p + Vector2(-wc * 0.26, -h * 0.92)
				]), Color(C_SPLASH_CORE.r, C_SPLASH_CORE.g, C_SPLASH_CORE.b, 0.88 * fade))
				c.draw_line(p + Vector2(0.0, 2.0), p + Vector2(0.0, -h * 0.86),
					Color(C_SPLASH_CORE.r, C_SPLASH_CORE.g, C_SPLASH_CORE.b, 0.55 * fade), 1.6 * sc)
			else:
				# foam ring at the base, plus the ripple it leaves
				c.draw_arc(p, rr, PI + 0.22, TAU - 0.22, 16,
					Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.60 * (1.0 - t)), 2.2)
				c.draw_arc(p, rr * 0.62, PI + 0.32, TAU - 0.32, 14,
					Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.38 * (1.0 - t)), 1.4)
				c.draw_line(p + Vector2(-rr * 0.72, 2.0), p + Vector2(rr * 0.72, 2.0),
					Color(C_FOAM.r, C_FOAM.g, C_FOAM.b, 0.48 * (1.0 - t)), 1.5)


## Splinter burst: chips leaving the hull with gravity, plus a dust puff.
func _draw_splinters(c: Control) -> void:
	for spl in _splinter:
		var t: float = clampf(float(spl["t"]) / maxf(float(spl["life"]), 0.001), 0.0, 1.0)
		var p: Vector2 = spl["pos"]
		var dir: float = float(spl["dir"])
		var seed_i: int = int(spl["seed"])
		var a: float = 1.0 - t
		for i in range(int(spl["n"])):
			var vx: float = dir * (30.0 + 60.0 * absf(_jit(i + seed_i, 41)))
			var vy: float = -60.0 - 55.0 * absf(_jit(i + seed_i, 42))
			var x: float = p.x + vx * t * 0.5
			var y: float = p.y + vy * t * 0.5 + 130.0 * t * t
			var ang: float = t * 12.0 + float(i)
			c.draw_line(Vector2(x, y), Vector2(x + cos(ang) * 6.0, y + sin(ang) * 3.0),
				Color(0.55, 0.40, 0.22, 0.9 * a), 2.0)
		c.draw_circle(p, 8.0 + 18.0 * t, Color(0.78, 0.72, 0.60, 0.30 * a))


func _draw_pops(c: Control) -> void:
	for p in _pops:
		var t: float = float(p["t"]) / maxf(float(p["life"]), 0.001)
		var col: Color = p["col"]
		if bool(p.get("flash", false)):
			c.draw_circle(p["pos"], 10.0 * (1.0 - t) + 2.0, Color(col.r, col.g, col.b, (1.0 - t) * 0.55))
		elif bool(p.get("splash", false)):
			c.draw_arc(p["pos"], 4.0 + t * 16.0, PI + 0.5, TAU - 0.5, 10,
				Color(col.r, col.g, col.b, (1.0 - t) * 0.8), 2.0)
		else:
			var rise: Vector2 = p["pos"] + Vector2(0.0, -26.0 * t)
			c.draw_string(_font_bold if bool(p.get("big", false)) else _font, rise, String(p["text"]),
				HORIZONTAL_ALIGNMENT_CENTER, 80, 20 if bool(p.get("big", false)) else 16,
				Color(col.r, col.g, col.b, 1.0 - t * t))


## Three grapple lines arcing between the bows, then crew figures crossing the
## gap and a clashing melee marker with the strength bar.
func _draw_grapple(c: Control, st: Dictionary) -> void:
	var gm: Dictionary = _ship_geom("me", st)
	var gt: Dictionary = _ship_geom("them", st)
	var a := Vector2(float(gm["center"].x) + 0.46 * float(gm["L"]),
		float(gm["center"].y) - 0.26 * float(gm["B"]))
	var b := Vector2(float(gt["center"].x) - 0.46 * float(gt["L"]),
		float(gt["center"].y) - 0.30 * float(gt["B"]))
	var mid := Vector2((a.x + b.x) * 0.5, minf(a.y, b.y) - 10.0)
	# lines: sag plus a taut vibration, each one a little higher
	for k in range(3):
		var sag: float = 26.0 + 12.0 * float(k)
		var vib: float = sin(_clock * 28.0 + float(k) * 2.0) * 1.6
		var pts := PackedVector2Array()
		for i in range(11):
			var u: float = float(i) / 10.0
			var p: Vector2 = a.lerp(b, u)
			p.y += sag * 4.0 * u * (1.0 - u) - float(k) * 6.0 + vib * sin(PI * u)
			pts.append(p)
		c.draw_polyline(pts, Color(0.72, 0.65, 0.48, 0.85), 2.0)
		c.draw_circle(a + Vector2(0, -float(k) * 3.0), 2.6, Color(0.55, 0.48, 0.34, 0.95))
		c.draw_circle(b + Vector2(0, -float(k) * 3.0), 2.6, Color(0.55, 0.48, 0.34, 0.95))
	# crew crossing: five of ours, three of theirs, then a melee strung along
	# the gap instead of a single dot in the water
	var t: float = maxf(0.0, _grapple_t)
	var spread: float = absf(b.x - a.x) * 0.30
	for i2 in range(8):
		var mine: bool = i2 < 5
		var prog: float = clampf((t - 0.20 * float(i2)) / 1.6, 0.0, 1.0)
		var from: Vector2 = a if mine else b
		var to: Vector2 = b if mine else a
		var p2: Vector2
		if prog >= 1.0:
			p2 = mid + Vector2(_jit(i2, 51) * spread, 4.0 + _jit(i2, 52) * 7.0)
		else:
			p2 = from.lerp(to, prog)
			p2.y -= 16.0 * sin(PI * prog) + 2.0
		_draw_crew_figure(c, p2, 21.0, float(i2) * 1.3, mine, 1.0)
	# clashing sparks at the melee point
	for i3 in range(8):
		var ang2: float = TAU * float(i3) / 8.0 + _clock * 3.0
		var rr2: float = 8.0 + 7.0 * absf(sin(_clock * 9.0 + float(i3)))
		c.draw_circle(mid + Vector2(cos(ang2), sin(ang2) * 0.6) * rr2, 2.4, Color(0.94, 0.85, 0.42, 0.9))
	# strength bar above the melee
	var me_s: float = float((_board_res.get("me", {}) as Dictionary).get("strength", 1.0))
	var them_s: float = float((_board_res.get("them", {}) as Dictionary).get("strength", 1.0))
	var total: float = maxf(me_s + them_s, 0.001)
	var bar := Rect2(mid.x - 90.0, mid.y - 40.0, 180.0, 10.0)
	c.draw_rect(bar, Color(0.06, 0.07, 0.09, 0.85))
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * me_s / total, bar.size.y)), C_GOLD)
	c.draw_rect(Rect2(bar.position + Vector2(bar.size.x * me_s / total, 0),
		Vector2(bar.size.x * them_s / total, bar.size.y)), C_RED)
	c.draw_rect(bar, Color(0.55, 0.52, 0.42, 0.7), false, 1.0)
	c.draw_string(_font, Vector2(bar.position.x, bar.position.y - 4.0), "BOARDING",
		HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, 10, C_TEXT)


func _draw_hud(c: Control, sz: Vector2, st: Dictionary) -> void:
	# the HUD never shakes: the world shake was reset here
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var me: Dictionary = _side(st, "me")
	var them: Dictionary = _side(st, "them")
	_draw_side_panel(c, Rect2(20.0, 16.0, 330.0, 84.0), me, true, "me")
	# the enemy panel stops short of the X button in the top-right corner
	_draw_side_panel(c, Rect2(sz.x - 430.0, 16.0, 330.0, 84.0), them, false, "them")
	_draw_range_ribbon(c, sz, float(st.get("range", 0.0)))
	# result banner
	var ended: String = String(st.get("ended", ""))
	if ended != "":
		var txt: String = "PRIZE TAKEN"
		var col: Color = C_GOLD
		if ended == "lose":
			txt = "WE ARE SUNK"
			col = C_RED
		elif ended == "fled":
			txt = "ACTION BROKEN OFF"
			col = C_MUTED
		elif ended == "win":
			txt = "ENEMY SUNK" if float(them.get("hull", 1.0)) <= 0.0 else "ENEMY STRIKES"
		var bw: float = 380.0
		c.draw_rect(Rect2(sz.x * 0.5 - bw * 0.5, 150.0, bw, 44.0), Color(0.06, 0.07, 0.10, 0.88))
		c.draw_rect(Rect2(sz.x * 0.5 - bw * 0.5, 150.0, bw, 44.0), col, false, 2.0)
		c.draw_string(_font_bold, Vector2(sz.x * 0.5 - bw * 0.5, 178.0), txt, HORIZONTAL_ALIGNMENT_CENTER, bw, 22, col)
	# event log: its own dark plate above the action band, three lines max,
	# newest on top, alpha by age (contract §A2)
	_draw_log(c, sz)
	if _hint_t > 0.0 and _hint != "":
		c.draw_string(_font_bold, Vector2(0.0, sz.y * 0.5 - 40.0), _hint,
			HORIZONTAL_ALIGNMENT_CENTER, sz.x, 16, Color(0.94, 0.72, 0.35, minf(1.0, _hint_t)))


func _draw_side_panel(c: Control, r: Rect2, s: Dictionary, mine: bool, side: String = "me") -> void:
	c.draw_rect(r, C_BG)
	c.draw_rect(Rect2(r.position, Vector2(4.0, r.size.y)), C_GOLD if mine else C_RED)
	var name: String = String(s.get("name", "?")).to_upper()
	c.draw_string(_font_bold, r.position + Vector2(14.0, 20.0), name,
		HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 120.0, 15, C_GOLD if mine else Color(0.88, 0.55, 0.48))
	var reload: float = float(s.get("reload", 0.0))
	if reload > 0.0:
		c.draw_string(_font, r.position + Vector2(r.size.x - 110.0, 20.0), "%.1fs" % reload,
			HORIZONTAL_ALIGNMENT_RIGHT, 96, 12, C_MUTED)
	var bar_w: float = r.size.x - 28.0
	var hull_f: float = clampf(float(s.get("hull", 0.0)) / maxf(float(s.get("hull_max", 1.0)), 0.001), 0.0, 1.0)
	# wave 9 §4: the hull bar is current + ghost chunk + a tick at the last hit,
	# with the numeric label on it. The ghost chunk drains over GHOST_DRAIN_S.
	_hull_bar(c, Rect2(r.position + Vector2(14.0, 26.0), Vector2(bar_w, 16.0)), hull_f,
		ghost_frac(side), float(_last_hit_frac.get(side, -1.0)),
		C_GREEN if mine else C_RED, "HULL", hull_label(side), hull_value(side))
	_bar(c, Rect2(r.position + Vector2(14.0, 46.0), Vector2(bar_w, 12.0)),
		clampf(float(s.get("sail", 0.0)), 0.0, 1.0), Color(0.82, 0.80, 0.72), "SAIL",
		"%d%%" % int(float(s.get("sail", 0.0)) * 100.0))
	# morale sliver + crew
	var morale_f: float = clampf(float(s.get("morale", 1.0)), 0.0, 1.0)
	c.draw_rect(Rect2(r.position + Vector2(14.0, 64.0), Vector2(70.0, 6.0)), Color(0.10, 0.13, 0.16, 0.9))
	c.draw_rect(Rect2(r.position + Vector2(14.0, 64.0), Vector2(70.0 * morale_f, 6.0)),
		C_GOLD if morale_f > 0.35 else C_RED)
	c.draw_string(_font, r.position + Vector2(90.0, 71.0), "CREW %d" % int(s.get("crew", 0)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_MUTED)
	# wave 9 §4: one reload pip per gun under the bars — filled when the gun is
	# loaded, a sweep on the one still loading — plus the ready count
	var pips: Array = pips_from(int(s.get("guns", 0)), reload, float(s.get("reload_max", 1.0)))
	var pip_w: float = 12.0
	var pip_h: float = 10.0
	var ready_n: int = 0
	for pip in pips:
		var pd: Dictionary = pip
		var i: int = int(pd["index"])
		var sw: float = float(pd["sweep"])
		if bool(pd["ready"]):
			ready_n += 1
		var px: float = r.position.x + r.size.x - 14.0 - float(pips.size() - i) * (pip_w + 3.0)
		var py: float = r.position.y + 60.0
		c.draw_rect(Rect2(px, py, pip_w, pip_h), Color(0.08, 0.11, 0.14, 0.95))
		if sw > 0.01:
			if bool(pd["ready"]):
				c.draw_rect(Rect2(px + 1.0, py + 1.0, pip_w - 2.0, pip_h - 2.0), C_GOLD)
			else:
				# the gun still loading: the fill sweeps in from the left
				var fw: float = (pip_w - 2.0) * sw
				c.draw_rect(Rect2(px + 1.0, py + 1.0, fw, pip_h - 2.0), Color(0.80, 0.62, 0.28))
				c.draw_line(Vector2(px + 1.0 + fw, py + 1.0), Vector2(px + 1.0 + fw, py + pip_h - 1.0),
					Color(0.94, 0.90, 0.76, 0.95), 1.0)
		else:
			c.draw_rect(Rect2(px + 1.0, py + 1.0, pip_w - 2.0, pip_h - 2.0), Color(0.30, 0.34, 0.36))
	var pips_w: float = float(pips.size()) * (pip_w + 3.0)
	c.draw_string(_font, Vector2(r.position.x + r.size.x - 14.0 - pips_w - 4.0 - 92.0, r.position.y + 69.0),
		"GUNS %d/%d" % [ready_n, pips.size()], HORIZONTAL_ALIGNMENT_RIGHT, 92, 9, C_MUTED)


## The hull bar: current fill, the ghost chunk still draining to it, a tick at
## the fraction the hull had before the last hit, and two numeric labels.
func _hull_bar(c: Control, rect: Rect2, frac: float, ghost_f: float, tick_f: float,
		color: Color, label: String, value: String, raw: String = "") -> void:
	c.draw_rect(rect, Color(0.10, 0.13, 0.16, 0.92))
	var inner: float = rect.size.x - 4.0
	var w: float = clampf(frac, 0.0, 1.0) * inner
	var gw: float = clampf(ghost_f, 0.0, 1.0) * inner
	# the lost chunk, held at the old hull fraction while it drains
	if gw > w + 0.5:
		c.draw_rect(Rect2(rect.position + Vector2(2.0 + w, 2.0), Vector2(gw - w, rect.size.y - 4.0)),
			Color(0.94, 0.72, 0.42, 0.62))
	if w > 1.0:
		c.draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(w, rect.size.y - 4.0)), color)
	# the tick at the last hit: where the hull was before the shot landed
	if tick_f >= 0.0:
		var tx: float = rect.position.x + 2.0 + clampf(tick_f, 0.0, 1.0) * inner
		c.draw_line(Vector2(tx, rect.position.y + 1.0), Vector2(tx, rect.end.y - 1.0),
			Color(0.94, 0.90, 0.76, 0.95), 2.0)
	c.draw_rect(rect, Color(0.45, 0.55, 0.58, 0.5), false, 1.0)
	c.draw_string(_font, rect.position + Vector2(6.0, rect.size.y - 4.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_TEXT)
	if raw != "":
		c.draw_string(_font, rect.position + Vector2(32.0, rect.size.y - 4.0), raw,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_MUTED)
	c.draw_string(_font, rect.position + Vector2(rect.size.x - 62.0, rect.size.y - 4.0), value,
		HORIZONTAL_ALIGNMENT_RIGHT, 56, 10, C_TEXT)


func _bar(c: Control, rect: Rect2, frac: float, color: Color, label: String, value: String) -> void:
	c.draw_rect(rect, Color(0.10, 0.13, 0.16, 0.92))
	var w: float = clampf(frac, 0.0, 1.0) * (rect.size.x - 4.0)
	if w > 1.0:
		c.draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(w, rect.size.y - 4.0)), color)
	c.draw_rect(rect, Color(0.45, 0.55, 0.58, 0.5), false, 1.0)
	c.draw_string(_font, rect.position + Vector2(6.0, rect.size.y - 4.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_TEXT)
	c.draw_string(_font, rect.position + Vector2(rect.size.x - 54.0, rect.size.y - 4.0), value,
		HORIZONTAL_ALIGNMENT_RIGHT, 48, 10, C_TEXT)


func _draw_range_ribbon(c: Control, sz: Vector2, range_m: float) -> void:
	var w: float = 360.0
	var r := Rect2(sz.x * 0.5 - w * 0.5, 106.0, w, 34.0)
	c.draw_rect(r, Color(0.06, 0.08, 0.11, 0.80))
	c.draw_rect(r, Color(0.85, 0.69, 0.29, 0.35), false, 1.0)
	var mk: Dictionary = range_marker(range_m)
	var x0: float = r.position.x + 12.0
	var x1: float = r.position.x + r.size.x - 12.0
	var y: float = r.position.y + 18.0
	c.draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.55, 0.68, 0.72, 0.55), 2.0)
	# boarding zone (wave 9 §4): a hatched red band, not a red tick
	var zx0: float = x0 + float(mk["zone_frac0"]) * (x1 - x0)
	var zx1: float = x0 + float(mk["zone_frac1"]) * (x1 - x0)
	var zr := Rect2(zx0, y - 7.0, maxf(zx1 - zx0, 3.0), 14.0)
	c.draw_rect(zr, Color(0.78, 0.29, 0.24, 0.30))
	c.draw_rect(zr, Color(0.78, 0.29, 0.24, 0.80), false, 1.0)
	var hatches: int = int(mk["hatch_lines"])
	for k in range(hatches):
		var u: float = (float(k) + 0.5) / float(hatches)
		var hx: float = lerpf(zr.position.x + 1.0, zr.end.x - 1.0, u)
		c.draw_line(Vector2(hx - 3.0, zr.end.y - 1.0), Vector2(hx + 3.0, zr.position.y + 1.0),
			Color(0.88, 0.42, 0.34, 0.85), 1.2)
	c.draw_string(_font, Vector2(zr.position.x - 6.0, zr.position.y - 2.0), "BOARD",
		HORIZONTAL_ALIGNMENT_CENTER, maxf(zr.size.x + 12.0, 40.0), 8, Color(0.88, 0.52, 0.44, 0.9))
	for tick in [25.0, 100.0, 200.0, 300.0, 400.0]:
		var tx: float = _range_x(tick, x0, x1)
		c.draw_line(Vector2(tx, y - 3.0), Vector2(tx, y + 3.0), Color(0.75, 0.72, 0.62, 0.7), 1.0)
		c.draw_string(_font, Vector2(tx - 14.0, y + 14.0), "%d" % int(tick),
			HORIZONTAL_ALIGNMENT_CENTER, 28, 8, C_MUTED)
	# the current range: a triangle with its number riding beside it
	var mx: float = x0 + float(mk["frac"]) * (x1 - x0)
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(mx, y - 4.0), Vector2(mx - 6.0, y - 13.0), Vector2(mx + 6.0, y - 13.0)
	]), C_GOLD)
	var label: String = String(mk["text"])
	var lx: float = clampf(mx + 8.0, r.position.x + 4.0, r.end.x - 44.0)
	c.draw_string(_font_bold, Vector2(lx, y - 5.0), label, HORIZONTAL_ALIGNMENT_LEFT, 40, 10, C_GOLD)
	c.draw_string(_font_bold, Vector2(r.position.x, r.position.y + 12.0), "RANGE %s" % label,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 11, C_GOLD)


func _range_x(v: float, x0: float, x1: float) -> float:
	return x0 + (clampf(v, 25.0, 400.0) - 25.0) / 375.0 * (x1 - x0)


func _draw_no_enemy(c: Control, sz: Vector2) -> void:
	c.draw_rect(Rect2(0, 0, sz.x, sz.y), Color(0.06, 0.06, 0.06, 0.86))
	c.draw_string(_font_bold, Vector2(0, sz.y * 0.5 - 10.0), "NO ENEMY", HORIZONTAL_ALIGNMENT_CENTER, sz.x, 34, C_GOLD)
	c.draw_string(_font, Vector2(0, sz.y * 0.5 + 26.0), "Close this panel and sail on.",
		HORIZONTAL_ALIGNMENT_CENTER, sz.x, 16, C_MUTED)


# ============================================================ wave 10 craft ====
# Contour and line craft: the wave-9 screen filled every shape but drew none.
# Every hull, sail, mast and top now carries its own stroke, the sails carry
# seams and bolt-ropes, the hulls carry planking, the waterline is a crisp 2 px
# line under a broken foam collar, the firing side's gunports open before the
# flash, birds cross the sky and the pennant ripples in three phases.
# state() publishes "strokes" (the frozen table) and "craft" (every number
# below), so none of it needs a renderer to be checked.

const STROKE_HULL_PX: float = 2.5
const STROKE_SAIL_PX: float = 1.5
const STROKE_MAST_PX: float = 1.0
## Dark warm brown contour: lightness (max + min) / 2 = 0.115, inside 0.10..0.16.
const C_STROKE_HULL := Color(0.16, 0.11, 0.07)
## Shadowed canvas for the sail outline: a little darker than the cloth.
const C_STROKE_SAIL := Color(0.40, 0.37, 0.31)
const C_STROKE_MAST := Color(0.14, 0.10, 0.07)
const C_SAIL_SEAM := Color(0.52, 0.49, 0.42)
const C_BOLT_ROPE := Color(0.36, 0.33, 0.27)
const C_PLANK_SEAM := Color(0.16, 0.12, 0.09)
const C_WATERLINE := Color(0.06, 0.09, 0.12)
const C_BIRD := Color(0.09, 0.11, 0.14)

const SAIL_SEAMS: int = 4
const SAIL_SEAM_ALPHA: float = 0.25
const BOLT_ROPE_PX: float = 1.0
const PLANK_SEAMS: int = 5
const PLANK_SEAM_ALPHA: float = 0.18
const WATERLINE_PX: float = 2.0
const FOAM_COLLAR_PX: float = 4.0
const FOAM_COLLAR_MIN: float = 3.0
const FOAM_COLLAR_MAX: float = 5.0
const GUNPORT_LID_PX: float = 1.0
const GUNPORT_INTERIOR_PX: float = 2.0
const PORT_OPEN_S: float = 0.4
const PORT_GAP_FRAC: float = 0.44
const BIRDS: int = 3
const BIRD_SPEED: Array = [9.0, 11.0, 13.0]
const BIRD_SPEED_MIN: float = 8.0
const BIRD_SPEED_MAX: float = 14.0
const BIRD_Y_FRAC: Array = [0.14, 0.21, 0.09]
const BIRD_FLAP_HZ: float = 3.5
const PENNANT_PHASES: int = 3
const PENNANT_HZ: float = 3.2
const PENNANT_DIPS: Array = [-1.8, 0.4, 2.0]
const PENNANT_LENS: Array = [1.0, 0.94, 0.88]

## The port-open timestamps, per side, in screen clock seconds. A side that
## fires opens its ports for PORT_OPEN_S; -99.0 means never fired.
var _ports_t: Dictionary = {"me": -99.0, "them": -99.0}


## §1 — the stroke table, frozen: hull 2.5 px, sail 1.5 px, mast 1 px.
func stroke_spec() -> Dictionary:
	return {"hull": STROKE_HULL_PX, "sail": STROKE_SAIL_PX, "mast": STROKE_MAST_PX}


func stroke_width(kind: String) -> float:
	return float(stroke_spec().get(kind, 0.0))


func hull_stroke_color() -> Color:
	return C_STROKE_HULL


func sail_stroke_color() -> Color:
	return C_STROKE_SAIL


func mast_stroke_color() -> Color:
	return C_STROKE_MAST


func color_lightness(col: Color) -> float:
	return (maxf(col.r, maxf(col.g, col.b)) + minf(col.r, minf(col.g, col.b))) * 0.5


## §1 — the hull contour is the hull polygon itself, not a bounding box: the
## closed path is those points plus the first one again.
func hull_outline(g: Dictionary) -> PackedVector2Array:
	return hull_points(Vector2.ZERO, float(g["L"]), float(g["B"]), int(g["facing"]))


func hull_stroke_path(g: Dictionary) -> PackedVector2Array:
	var p: PackedVector2Array = hull_outline(g)
	var out: PackedVector2Array = p.duplicate()
	out.append(p[0])
	return out


## The sail contour follows the same polygon the cloth is filled with — the
## scalloped outline when the canvas is gone, the belly polygon otherwise.
func sail_outline(top: Vector2, width: float, height: float, facing: int,
		billow: float, scallop: bool) -> PackedVector2Array:
	return sail_fill_points(top, width, height, facing, billow, scallop)


func sail_stroke_path(top: Vector2, width: float, height: float, facing: int,
		billow: float, scallop: bool) -> PackedVector2Array:
	var p: PackedVector2Array = sail_outline(top, width, height, facing, billow, scallop)
	var out: PackedVector2Array = p.duplicate()
	out.append(p[0])
	return out


## §2 — one seam of the cloth: a curved line from head to foot that bows toward
## the belly by the same amount the sail itself bows.
func sail_seam_points(top: Vector2, width: float, height: float, facing: int,
		billow: float, scallop: bool, k: int) -> PackedVector2Array:
	var f: float = float(facing)
	var u: float = (float(k) + 1.0) / float(SAIL_SEAMS + 1)
	var steps: int = 8
	var pts := PackedVector2Array()
	for i in range(steps + 1):
		var v: float = float(i) / float(steps)
		var depth: float = height * (0.96 + 0.14 * clampf(billow, 0.0, 1.0) * sin(PI * u))
		if scallop:
			depth = height * (0.86 + 0.10 * absf(sin(PI * u)))
		var x: float = (u - 0.5) * width * f * (1.0 - 0.08 * v)
		var bulge: float = width * 0.06 * clampf(billow, 0.0, 1.0) * sin(PI * v)
		pts.append(Vector2(top.x + x + f * bulge, top.y + depth * v))
	return pts


func sail_seam_count() -> int:
	return SAIL_SEAMS


## The bolt-rope around the foot and the lee edge, taken from the same polygon
## so the rope always lies on the cloth's edge.
func sail_bolt_rope(top: Vector2, width: float, height: float, facing: int,
		billow: float, scallop: bool) -> Dictionary:
	var poly: PackedVector2Array = sail_outline(top, width, height, facing, billow, scallop)
	var foot := PackedVector2Array()
	for i in range(2, poly.size()):
		foot.append(poly[i])
	var lee_mid := Vector2(
		(poly[0].x + poly[poly.size() - 1].x) * 0.5
			+ float(facing) * width * 0.05 * clampf(billow, 0.0, 1.0),
		(poly[0].y + poly[poly.size() - 1].y) * 0.5)
	var leech := PackedVector2Array([poly[0], lee_mid, poly[poly.size() - 1]])
	return {"foot": foot, "leech": leech}


## §3 — hull planking: five horizontal seams following the sheer curve, spaced
## so the gaps shrink toward the keel (fractions of the local depth).
func plank_fractions(n: int = PLANK_SEAMS) -> Array:
	var out: Array = []
	for i in range(n):
		var u: float = float(i + 1) / float(n + 1)
		out.append(pow(u, 0.7))
	return out


func plank_count() -> int:
	return PLANK_SEAMS


func hull_plank_lines(l_px: float, b_px: float, facing: int, n: int = PLANK_SEAMS) -> Array:
	var fr: Array = plank_fractions(n)
	var f: float = float(facing)
	var out: Array = []
	for fi in fr:
		var frac: float = float(fi)
		var pts := PackedVector2Array()
		var steps: int = 6
		for i in range(steps + 1):
			var t: float = float(i) / float(steps)
			var x: float = lerpf(-0.42, 0.46, t) * l_px * f
			var sh: float = _sheer(t, b_px)
			var kl: float = _keel(t, b_px)
			pts.append(Vector2(x, sh + (kl - sh) * frac + sin(PI * t) * b_px * 0.015))
		out.append(pts)
	return out


## §4 — the crisp waterline: seven points straddling the hull's own waterline.
func waterline_path(l_px: float, b_px: float, facing: int) -> PackedVector2Array:
	var f: float = float(facing)
	var wl := PackedVector2Array()
	for i in range(7):
		var t: float = float(i) / 6.0
		wl.append(Vector2(lerpf(-0.42, 0.47, t) * l_px * f, b_px * 0.14 + sin(PI * t) * b_px * 0.02))
	return wl


func waterline_spec(side: String, g: Dictionary) -> Dictionary:
	return {
		"side": side,
		"px": WATERLINE_PX,
		"color": C_WATERLINE,
		"points": waterline_path(float(g["L"]), float(g["B"]), int(g["facing"]))
	}


## §4 — the foam collar: 3..5 px thick, three broken runs with a wobbly top
## edge instead of one straight bar.
func foam_collar_thickness(side: String) -> float:
	return clampf(FOAM_COLLAR_PX * _foam_scale(side), FOAM_COLLAR_MIN, FOAM_COLLAR_MAX)


func foam_collar_segments(side: String, g: Dictionary) -> Array:
	var wl: Vector2 = g["waterline"]
	var l: float = float(g["L"])
	var b: float = float(g["B"])
	var s: float = _foam_scale(side)
	var thick: float = foam_collar_thickness(side)
	var y0: float = wl.y + b * 0.21
	var x0: float = wl.x - 0.46 * l
	var x1: float = wl.x + 0.48 * l
	var span: float = x1 - x0
	var out: Array = []
	for k in range(3):
		var a: float = x0 + span * (float(k) * 0.34 + 0.02)
		var bb: float = x0 + span * (float(k) * 0.34 + 0.30)
		var pts := PackedVector2Array()
		for i in range(9):
			var u: float = float(i) / 8.0
			var x: float = lerpf(a, bb, u)
			var bump: float = _jit(k * 17 + i, 91) * 1.7 + sin(u * PI * 2.0 + float(k)) * 0.9 * s
			pts.append(Vector2(x, y0 - 1.5 + bump))
		out.append({"points": pts, "thickness": thick})
	return out


## §5 — the gunports of the firing side open for PORT_OPEN_S. The lid line is
## drawn in two pieces with a gap while the port is open.
func port_window_open(side: String, t: float = -1.0) -> bool:
	var now: float = _clock if t < 0.0 else t
	var since: float = now - float(_ports_t.get(side, -99.0))
	return since >= 0.0 and since < PORT_OPEN_S


func ports_open(side: String) -> bool:
	return port_window_open(side)


func gunport_lid_segments(port: float, open: bool) -> Array:
	var half: float = port * 0.5
	if not open:
		return [[Vector2(-half, -half), Vector2(half, -half)]]
	var gap: float = port * PORT_GAP_FRAC
	var inner: float = half - gap * 0.5
	return [
		[Vector2(-half, -half), Vector2(-inner, -half)],
		[Vector2(inner, -half), Vector2(half, -half)]
	]


func gunport_spec() -> Dictionary:
	return {
		"lid_px": GUNPORT_LID_PX,
		"interior_px": GUNPORT_INTERIOR_PX,
		"open_s": PORT_OPEN_S,
		"gap_frac": PORT_GAP_FRAC
	}


## §6 — birds: BIRDS small silhouettes drifting across the sky at 8..14 px/s,
## a pure function of the screen size and t (deterministic, wraps at the edge).
func bird_state(i: int, sz: Vector2, t: float = -1.0) -> Dictionary:
	var now: float = _clock if t < 0.0 else t
	var idx: int = posmod(i, BIRDS)
	var spd: float = float(BIRD_SPEED[idx])
	var span: float = sz.x + 40.0
	var x: float = fposmod(sz.x * (0.10 + 0.33 * float(idx)) + spd * now, span) - 20.0
	var y: float = sz.y * float(BIRD_Y_FRAC[idx]) + sin(now * 0.9 + float(idx) * 1.7) * 4.0
	return {
		"index": idx, "x": x, "y": y, "speed": spd,
		"flap": sin(now * BIRD_FLAP_HZ * TAU + float(idx))
	}


func birds(sz: Vector2, t: float = -1.0) -> Array:
	var out: Array = []
	for i in range(BIRDS):
		out.append(bird_state(i, sz, t))
	return out


## §6 — the pennant ripples in three phases: the fly edge dips, hops and curls
## as the clock runs, so it is never a static triangle.
func pennant_phases() -> int:
	return PENNANT_PHASES


func pennant_phase(t: float = -1.0) -> int:
	var now: float = _clock if t < 0.0 else t
	return posmod(int(floor(now * PENNANT_HZ)), PENNANT_PHASES)


func pennant_points(pos: Vector2, side: String, facing: int, t: float = -1.0) -> PackedVector2Array:
	var ph: int = pennant_phase(t)
	var f: float = float(facing)
	var dip: float = float(PENNANT_DIPS[ph])
	var next_dip: float = float(PENNANT_DIPS[(ph + 1) % PENNANT_PHASES])
	if side == "them":
		var w: float = 17.0
		var h: float = 11.0
		return PackedVector2Array([
			pos,
			pos + Vector2(w * f, 1.0 + dip),
			pos + Vector2(w * 0.86 * f, h + dip * 1.4),
			pos + Vector2(0.0, h)
		])
	var w2: float = 17.0
	var h2: float = 11.0
	return PackedVector2Array([
		pos,
		pos + Vector2(w2 * float(PENNANT_LENS[ph]) * f, h2 * 0.22 + dip),
		pos + Vector2(w2 * 0.55 * f, h2 * 0.62 + next_dip)
	])


## Every wave-10 number in one block, published as state()["craft"].
func craft_spec() -> Dictionary:
	return {
		"sail_seams": SAIL_SEAMS,
		"sail_seam_alpha": SAIL_SEAM_ALPHA,
		"bolt_rope_px": BOLT_ROPE_PX,
		"plank_seams": PLANK_SEAMS,
		"plank_alpha": PLANK_SEAM_ALPHA,
		"waterline_px": WATERLINE_PX,
		"foam_px": FOAM_COLLAR_PX,
		"foam_min_px": FOAM_COLLAR_MIN,
		"foam_max_px": FOAM_COLLAR_MAX,
		"port_open_s": PORT_OPEN_S,
		"port_lid_px": GUNPORT_LID_PX,
		"port_interior_px": GUNPORT_INTERIOR_PX,
		"birds": BIRDS,
		"bird_speed_min": BIRD_SPEED_MIN,
		"bird_speed_max": BIRD_SPEED_MAX,
		"pennant_phases": PENNANT_PHASES,
		"hull_stroke": C_STROKE_HULL,
		"hull_stroke_lightness": color_lightness(C_STROKE_HULL)
	}
