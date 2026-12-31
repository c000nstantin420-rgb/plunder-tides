extends CanvasLayer
## Side-view battle screen for the wave-7 duel (scripts/combat/duel.gd).
##
## A broadside is a volley: every gun gets its own muzzle flash and a smoke
## puff that drifts and thins, the balls leave on their own stagger (duel
## shots may carry a "delay" of 0..0.42 s, otherwise the screen staggers them
## itself), every miss raises a white water column that rises and falls, every
## hit bursts splinters, and chain shot punches holes in the sails. Ships are
## built from a hull with wales, a wale stripe, square gunports with lids, a
## bowsprit with a jib, a stern castle on tier >= 4 hulls, masts with yards
## and square sails (belly shading, reef bands), shrouds, stays, a pennant and
## the enemy's colours. Damage reads: sail holes, deck fires that grow with
## sim.ship.fire, a heel that grows as the hull fails, recoil roll toward the
## firing side, a sinking animation at hull 0 and a struck flag with a white
## pennant on surrender. Boarding draws three grapple lines, crew figures
## crossing the gap and a clashing melee marker with a strength bar.
##
## Public surface (frozen by the wave-7 contract, section A):
##   open(p_duel) / close() / is_open() / tick(dt) / state()
##   press(id) for tests and the web bridge.
##
## The screen owns the duel clock while open: _process() calls tick(dt).
## Child B's duel extension is read defensively: every new method is gated on
## has_method() and every new shot key on has(), so the screen still works
## with the wave-6 duel.

const C_BG := Color(0.04, 0.08, 0.11, 0.92)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_RED := Color(0.78, 0.29, 0.24)
const C_GREEN := Color(0.40, 0.72, 0.45)
const C_BLUE := Color(0.27, 0.55, 0.72)

const C_SKY_TOP := Color(0.10, 0.16, 0.25)
const C_SKY_LOW := Color(0.62, 0.47, 0.33)
const C_SEA := Color(0.06, 0.19, 0.26)
const C_SEA_LOW := Color(0.03, 0.10, 0.15)
const C_HULL_ME := Color(0.26, 0.18, 0.11)
const C_HULL_THEM := Color(0.21, 0.12, 0.11)
const C_DECK := Color(0.46, 0.35, 0.22)
const C_MAST := Color(0.32, 0.24, 0.15)
const C_SAIL := Color(0.88, 0.85, 0.76)
const C_SAIL_SHADE := Color(0.72, 0.69, 0.60)
const C_BALL := Color(0.08, 0.08, 0.10)
const C_RIG := Color(0.78, 0.75, 0.65, 0.34)

const BTN_H: float = 64.0
const BTN_GAP: float = 10.0
const BTN_PAD: float = 20.0
const MIN_TOUCH: float = 48.0

const OCEAN_BAND_PATH := "res://scripts/render/ocean_band.gd"
const DELAY_MAX: float = 0.60
const LOCAL_STAGGER: float = 0.055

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
var _ocean_band = null
var _ocean_ok: bool = false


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
	_grapple_tick(dt)
	_refresh_log()
	_result = String(_dst().get("ended", ""))
	_visible_buttons()
	if root != null:
		root.queue_redraw()
	return res


## { "open": bool, "buttons": { ID: [x, y, w, h] }, ... } — the controls on
## screen right now (FIRE, CHAIN, GRAPE, BOARD, GRAPPLE, TAKE, CEASE, X) plus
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
		"result": _result
	}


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
	btn.add_theme_color_override("font_pressed_color", Color(1, 0.95, 0.8))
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
		["cease", "CEASE", false],
		["x", "X", false]
	]
	for s in specs:
		var id: String = String(s[0])
		var btn := _mk_btn(String(s[1]), bool(s[2]))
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
	var target: String = "them" if side == "me" else "me"
	var gg: Dictionary = _ship_geom(side)
	var facing_px: float = 1.0 if side == "me" else -1.0
	# Each ball leaves its own gunport: the gun index walks the port band.
	var gun: int = int(shot.get("gun", _fx.size()))
	var slot: float = float(posmod(gun, 9)) / 8.0
	var from: Vector2 = _muzzle(side) + Vector2((slot * 0.72 - 0.34) * float(gg["L"]) * facing_px, 0.0)
	var to: Vector2 = _impact_point(target, shot)
	var dist: float = from.distance_to(to)
	var ball_d: Dictionary = shot.get("ball", {})
	var arc_v: float = clampf(float(ball_d.get("arc", 26.0)), 9.0, 48.0)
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
		"dur": clampf(dist / 700.0, 0.18, 0.9),
		"arc": arc_v,
		"side": side,
		"kind": kind,
		"gun": gun,
		"hits": int(shot.get("hits", 0)),
		"damage": float(shot.get("damage", 0.0)),
		"crit": bool(shot.get("crit", false)),
		"done": false,
		"fade": 0.0
	})
	_recoil[side] = 1.0
	# Every gunport flashes; the first gun of a salvo gets the bigger blast.
	var flare: bool = _clock - float(_salvo_t.get(side, -9.0)) > 0.22
	if flare:
		_salvo_t[side] = _clock
	_smoke.append({
		"pos": from + Vector2(_jit(gun, 3) * 5.0, 1.0),
		"t": -delay,
		"life": 1.15 + 0.14 * float(posmod(gun, 4)),
		"r0": 3.0,
		"r1": 22.0 + 5.0 * float(posmod(gun, 3)),
		"flash": true,
		"lead": flare,
		"drift": Vector2(facing_px * 14.0, -30.0)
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
	_recoil["me"] = maxf(0.0, float(_recoil["me"]) - dt * 3.2)
	_recoil["them"] = maxf(0.0, float(_recoil["them"]) - dt * 3.2)
	var st: Dictionary = _dst()
	for side in ["me", "them"]:
		if _is_sinking(side, st):
			_sink[side] = minf(float(_sink[side]) + dt, 4.0)
		elif float(_sink[side]) > 0.0:
			_sink[side] = maxf(0.0, float(_sink[side]) - dt * 2.0)


func _land(f: Dictionary) -> void:
	var to: Vector2 = f["to"]
	var side: String = String(f["side"])
	var gun: int = int(f.get("gun", 0))
	if int(f["hits"]) > 0:
		var col: Color = C_GOLD
		if bool(f["crit"]):
			col = Color(1.0, 0.72, 0.28)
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
			"col": Color(1.0, 0.80, 0.45, 0.85),
			"big": true,
			"flash": true
		})
		_spawn_splinter(to, "them" if side == "me" else "me", gun)
	else:
		# A miss lands in the water beside the target, not on her hull.
		var away: float = 1.0 if side == "me" else -1.0
		var sy: float = _water_y(_view_size()) + 6.0
		var sx: float = to.x + away * (16.0 + 42.0 * absf(_jit(gun, 9)))
		_spawn_splash(Vector2(sx, sy), 0.85 + 0.45 * absf(_jit(gun, 11)))
		_pops.append({
			"pos": Vector2(sx, sy),
			"t": 0.0,
			"life": 0.45,
			"text": "",
			"col": Color(0.80, 0.90, 0.95, 0.7),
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
		return clampf(float(_sink.get(side, 0.0)) / 4.0, 0.0, 1.0)
	return 0.0


## Gunport line, not the deck: smoke and balls must leave the hull where the
## black squares are, or the puff reads as floating above the ship.
func _muzzle(side: String) -> Vector2:
	var g: Dictionary = _ship_geom(side)
	return g["center"] + Vector2(0.0, -float(g["B"]) * 0.04)


func _impact_point(side: String, shot: Dictionary) -> Vector2:
	var g: Dictionary = _ship_geom(side)
	var ctr: Vector2 = g["center"]
	var ball: Dictionary = shot.get("ball", {})
	var y: float = 3.0
	if ball is Dictionary and (ball as Dictionary).has("to"):
		var tv: Vector2 = (ball as Dictionary)["to"]
		y = clampf(tv.y, 0.0, 9.0)
	var gun: int = int(shot.get("gun", 0))
	var spread: float = (float(g["L"]) * 0.30) * (_jit(gun, 13) * 0.5 + 0.15)
	return ctr + Vector2(spread, -float(g["B"]) * 0.10 - y * 1.4)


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
	for i in range(maxi(0, n - 3), n):
		_log_lines.append(String(lines[i]))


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


func _horizon(sz: Vector2) -> float:
	return sz.y * 0.46


func _water_y(sz: Vector2) -> float:
	return _horizon(sz) + sz.y * 0.075


## Deck sheer line in ship-local space: high stern, low waist, raised bow.
## 0 = stern, 1 = bow; always negative (above the waterline).
func _sheer(t: float, beam_px: float) -> float:
	var bow: float = pow(maxf(0.0, (t - 0.80) / 0.20), 2.0) * 0.13
	var stern: float = pow(maxf(0.0, (0.14 - t) / 0.14), 2.0) * 0.07
	return -(0.22 + 0.10 * sin(PI * t) + bow + stern) * beam_px


## Keel line: 0.10 B at the ends, 0.56 B amidships.
func _keel(t: float, beam_px: float) -> float:
	return (0.10 + 0.46 * pow(sin(PI * t), 0.7)) * beam_px


## Ship silhouette block for one side: pixel length, beam, mast count, centre.
func _ship_geom(side: String, st: Dictionary = {}) -> Dictionary:
	var sz: Vector2 = _view_size()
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
	var px: float = clampf(minf(sz.x * 0.30, 430.0) / length, 5.0, 22.0)
	var l_px: float = length * px
	var b_px: float = clampf(beam * px * 0.55, 18.0, 74.0)
	var phase: float = 0.0 if side == "me" else 1.9
	var bob: float = sin(_clock * 1.15 + phase) * 2.4
	var s: Dictionary = _side(st, side) if not st.is_empty() else _side(_dst(), side)
	var hull_f: float = 1.0
	if not s.is_empty():
		hull_f = clampf(float(s.get("hull", 0.0)) / maxf(float(s.get("hull_max", 1.0)), 0.001), 0.0, 1.0)
	# heel grows as the hull fails; recoil rolls her toward the firing side
	var heel: float = (1.0 - hull_f) * 0.14 * (1.0 if side == "me" else -1.0)
	var roll: float = float(_recoil.get(side, 0.0)) * 0.030 * (1.0 if side == "me" else -1.0)
	var tilt: float = sin(_clock * 0.9 + phase) * 0.010
	var x: float = sz.x * (0.215 if side == "me" else 0.785)
	var rec: float = float(_recoil[side]) * 6.0
	var facing: float = 1.0 if side == "me" else -1.0
	var center: Vector2 = Vector2(x - rec * facing, _water_y(sz) + bob)
	return {
		"center": center,
		"L": l_px,
		"B": b_px,
		"masts": masts,
		"px": px,
		"tilt": tilt,
		"ang": tilt + heel + roll,
		"facing": facing,
		"tier": tier,
		"hull_f": hull_f,
		"length": length,
		"beam": beam
	}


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


func _col(base: Color, a: float) -> Color:
	return Color(base.r, base.g, base.b, base.a * clampf(a, 0.0, 1.0))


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
	_draw_ship(c, "them", st)
	_draw_ship(c, "me", st)
	if _grapple_active():
		_draw_grapple(c, st)
	_draw_smoke(c)
	_draw_shots(c)
	_draw_splashes(c)
	_draw_splinters(c)
	_draw_pops(c)
	_draw_hud(c, sz, st)


func _draw_backdrop(c: Control, sz: Vector2) -> void:
	if _ocean_ok and _ocean_band != null:
		_ocean_band.draw(c, sz, _clock)
		return
	_draw_sky(c, sz)
	_draw_sea(c, sz)


func _draw_sky(c: Control, sz: Vector2) -> void:
	var hy: float = _horizon(sz)
	var bands: int = 26
	for i in range(bands):
		var t: float = float(i) / float(bands - 1)
		var col: Color = C_SKY_TOP.lerp(C_SKY_LOW, pow(t, 1.35))
		c.draw_rect(Rect2(0.0, hy * float(i) / float(bands), sz.x, hy / float(bands) + 1.0), col)
	# high cloud streaks: long soft bars, one per altitude band
	for i in range(5):
		var y: float = hy * (0.10 + 0.13 * float(i))
		var w: float = sz.x * (0.35 + 0.11 * float(i))
		var x: float = fmod(sz.x * 0.15 + float(i) * 271.0, sz.x) - w * 0.25
		c.draw_rect(Rect2(x, y, w, 3.0 + float(i)), Color(0.95, 0.80, 0.62, 0.05))
	# low sun
	var sun := Vector2(sz.x * 0.62, hy - sz.y * 0.03)
	for k in range(5, 0, -1):
		c.draw_circle(sun, 16.0 + float(k) * 22.0, Color(0.95, 0.72, 0.38, 0.035))
	c.draw_circle(sun, 15.0, Color(0.98, 0.86, 0.55, 0.85))
	# horizon line and haze
	c.draw_line(Vector2(0.0, hy), Vector2(sz.x, hy), Color(0.85, 0.69, 0.29, 0.30), 1.5)
	c.draw_rect(Rect2(0.0, hy - 8.0, sz.x, 8.0), Color(0.72, 0.56, 0.40, 0.10))


func _draw_sea(c: Control, sz: Vector2) -> void:
	var hy: float = _horizon(sz)
	c.draw_rect(Rect2(0.0, hy, sz.x, sz.y - hy), C_SEA)
	var band_h: float = (sz.y - hy) / 12.0
	for i in range(12):
		var t: float = float(i) / 11.0
		c.draw_rect(Rect2(0.0, hy + band_h * float(i), sz.x, band_h + 1.0), C_SEA.lerp(C_SEA_LOW, t))
	# sun path on the water
	for i in range(10):
		var y: float = hy + 6.0 + float(i) * 9.0
		var w: float = 60.0 + float(i) * 26.0
		c.draw_line(Vector2(sz.x * 0.62 - w * 0.5, y), Vector2(sz.x * 0.62 + w * 0.5, y),
			Color(0.95, 0.78, 0.45, 0.10 - float(i) * 0.008), 2.0)
	# swell crests: long bars that scroll with the clock
	var rows: int = 12
	for row in range(rows):
		var y2: float = hy + 10.0 + pow(float(row) / float(rows - 1), 1.4) * (sz.y - hy - 16.0)
		var speed: float = 12.0 + float(row) * 2.5
		var alpha: float = 0.028 + 0.007 * float(row)
		var dash: float = 22.0 + float(row) * 5.0
		var offset: float = fmod(_clock * speed + float(row) * 97.0, sz.x + 240.0) - 120.0
		var k: float = 0.0
		while k < 8.0:
			var x0: float = offset + k * 158.0
			if x0 > -90.0 and x0 < sz.x + 60.0:
				c.draw_line(Vector2(x0, y2), Vector2(x0 + dash, y2), Color(0.85, 0.92, 0.95, alpha), 1.2)
				c.draw_line(Vector2(x0 + dash * 0.4, y2 - 2.0), Vector2(x0 + dash * 0.9, y2 - 2.0),
					Color(0.88, 0.94, 0.97, alpha * 0.7), 1.0)
			k += 1.0


func _draw_ship(c: Control, side: String, st: Dictionary) -> void:
	var g: Dictionary = _ship_geom(side, st)
	var ctr: Vector2 = g["center"]
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	var facing: int = 1 if side == "me" else -1
	var tint: Color = C_HULL_ME if side == "me" else C_HULL_THEM
	var sink_f: float = _sink_frac(side, st)
	var alpha: float = 1.0
	var off := Vector2.ZERO
	var extra_ang: float = 0.0
	if sink_f > 0.0:
		off.y += pow(sink_f, 1.3) * b_px * 2.7
		off.x -= float(facing) * sink_f * l_px * 0.08
		extra_ang = -float(facing) * sink_f * 0.20
		alpha = clampf(1.0 - maxf(0.0, sink_f - 0.5) / 0.5, 0.0, 1.0)
	c.draw_set_transform(ctr + off, float(g["ang"]) + extra_ang)
	_draw_hull_local(c, g, facing, tint, alpha)
	_draw_bowsprit_local(c, g, facing, alpha)
	_draw_masts_local(c, g, facing, alpha, side, st)
	_draw_deck_crew(c, g, facing, side, alpha)
	_draw_fire_local(c, g, facing, alpha, side)
	_draw_holes_local(c, g, facing, alpha, side)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# foam at the waterline, and the name plaque above the rig
	var foam_y: float = ctr.y + off.y + b_px * 0.16
	c.draw_line(Vector2(ctr.x - l_px * 0.46, foam_y), Vector2(ctr.x + l_px * 0.48, foam_y),
		Color(0.82, 0.90, 0.92, 0.28 * alpha), 2.0)
	var label: String = String((_side(st, side)).get("name", side)).to_upper()
	var label_y: float = ctr.y + off.y - b_px * 2.45
	c.draw_string(_font, Vector2(ctr.x - 120.0, label_y), label, HORIZONTAL_ALIGNMENT_CENTER, 240, 12,
		Color(0.92, 0.90, 0.82, 0.85 * alpha))


## Hull, deck, wales, wale stripe, gunports and stern castle, in ship-local
## space (origin on the waterline amidships, +x toward the enemy).
func _draw_hull_local(c: Control, g: Dictionary, facing: int, tint: Color, a: float) -> void:
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	var tier: int = int(g["tier"])
	var hull: PackedVector2Array = hull_points(Vector2.ZERO, l_px, b_px, facing)
	c.draw_colored_polygon(hull, _col(tint, a))
	var outline := hull.duplicate()
	outline.append(hull[0])
	c.draw_polyline(outline, _col(tint.lightened(0.50), a), 2.0)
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
	# waterline where the hull meets the sea
	var wl := PackedVector2Array()
	for i in range(7):
		var t3: float = float(i) / 6.0
		wl.append(Vector2(lerpf(-0.42, 0.47, t3) * l_px * float(facing), b_px * 0.14 + sin(PI * t3) * b_px * 0.02))
	c.draw_polyline(wl, _col(tint.darkened(0.45), a), maxf(2.0, b_px * 0.05))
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
	# gunports: one row, two on tier >= 3 hulls, each with a lid
	var rows: int = 2 if tier >= 3 else 1
	var ports: int = clampi(int(round(l_px / 38.0)), 4, 11)
	var port: float = clampf(b_px * 0.11, 6.0, 9.0)
	for row in range(rows):
		var py2: float = b_px * (-0.055 + 0.085 * float(row))
		for i4 in range(ports):
			var t6: float = (float(i4) + 0.5) / float(ports)
			var px2: float = lerpf(-0.36, 0.42, t6) * l_px * float(facing)
			c.draw_rect(Rect2(px2 - port * 0.5, py2 - port * 0.5, port, port),
				_col(Color(0.05, 0.05, 0.06, 0.96), a))
			c.draw_line(Vector2(px2 - port * 0.5, py2 - port * 0.5),
				Vector2(px2 + port * 0.5, py2 - port * 0.5), _col(C_GOLD.darkened(0.35), a * 0.8), 1.0)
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
			c.draw_rect(Rect2(wx - 3.0, top + b_px * 0.10, 6.0, 5.0), _col(Color(0.95, 0.78, 0.42, 0.85), a))
	# rudder head at the stern
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(-0.44 * l_px * float(facing), b_px * 0.02),
		Vector2(-0.50 * l_px * float(facing), b_px * 0.10),
		Vector2(-0.44 * l_px * float(facing), b_px * 0.22)
	]), _col(tint.darkened(0.15), a))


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
	c.draw_polyline(PackedVector2Array([tip, fore_top, fore_base]), _col(C_RIG, a), 1.0)


func _draw_masts_local(c: Control, g: Dictionary, facing: int, a: float, side: String, st: Dictionary) -> void:
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	var masts: int = int(g["masts"])
	var struck: bool = _struck(side, st)
	var tops: Array = []
	for i in range(masts):
		var t2: float = (float(i) + 1.0) / (float(masts) + 1.0)
		var bx: float = lerpf(-0.30, 0.34, t2) * l_px * float(facing)
		var by: float = _sheer(t2, b_px)
		var mast_h: float = maxf(b_px * (1.35 + 0.45 * (1.0 - absf(t2 - 0.55) * 1.5)), b_px * 1.15)
		var top := Vector2(bx, by - mast_h)
		c.draw_line(Vector2(bx, by + b_px * 0.06), top, _col(C_MAST, a), maxf(2.0, b_px * 0.055))
		c.draw_line(top + Vector2(0, mast_h * 0.06), top + Vector2(0, -mast_h * 0.20),
			_col(C_MAST.darkened(0.12), a), maxf(1.5, b_px * 0.030))
		# fighting top
		c.draw_rect(Rect2(bx - b_px * 0.075, top.y + mast_h * 0.34, b_px * 0.15, b_px * 0.045),
			_col(C_MAST.lightened(0.14), a))
		tops.append({"x": bx, "y": top.y, "base": by})
		# shrouds to both rails
		for s in range(-1, 2):
			var anchor := Vector2(bx + float(s) * l_px * 0.062 * float(facing), by + b_px * 0.03)
			c.draw_line(top + Vector2(0, mast_h * 0.10), anchor, _col(C_RIG, a * 0.55), 1.0)
		# three square sails on yards, belly shading and reef bands
		for s2 in range(3):
			var sy: float = by - mast_h * (0.30 + 0.235 * float(s2))
			if sy < top.y + mast_h * 0.07:
				continue
			var yard_w: float = l_px * (0.32 - 0.055 * float(s2))
			c.draw_line(Vector2(bx - yard_w * 0.5, sy), Vector2(bx + yard_w * 0.5, sy), _col(C_MAST, a), 2.0)
			var sh: float = mast_h * 0.155
			var sp: PackedVector2Array = sail_points(Vector2(bx, sy + 1.5), yard_w * 0.94, sh, facing)
			var sail_col: Color = C_SAIL if s2 < 2 else C_SAIL_SHADE
			c.draw_colored_polygon(sp, _col(sail_col, a))
			var hi: PackedVector2Array = sail_points(Vector2(bx - 2.0 * float(facing), sy + 3.5),
				yard_w * 0.52, sh * 0.70, facing)
			c.draw_colored_polygon(hi, _col(sail_col.lightened(0.13), a * 0.85))
			var lo := PackedVector2Array([sp[3], sp[4], sp[4] + Vector2(0, -sh * 0.16)])
			c.draw_colored_polygon(lo, _col(sail_col.darkened(0.20), a * 0.75))
			var loop := sp.duplicate()
			loop.append(sp[0])
			c.draw_polyline(loop, _col(Color(0.45, 0.43, 0.38, 0.70), a), 1.0)
			c.draw_line(Vector2(bx - yard_w * 0.40, sy + sh * 0.52),
				Vector2(bx + yard_w * 0.40, sy + sh * 0.52), _col(sail_col.darkened(0.12), a * 0.65), 1.0)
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
	var wave: float = sin(_clock * 3.2) * 2.4
	var w: float = 17.0
	var h: float = 11.0
	var f: float = float(facing)
	if struck:
		c.draw_line(pos, pos + Vector2(0, h * 1.4), _col(C_MAST, a), 1.5)
		c.draw_colored_polygon(PackedVector2Array([
			pos, pos + Vector2(w * 0.9 * f, h * 0.18 + wave * 0.3),
			pos + Vector2(w * 0.55 * f, h * 0.55 + wave * 0.3)
		]), _col(Color(0.97, 0.97, 0.94), a))
		c.draw_colored_polygon(PackedVector2Array([
			pos + Vector2(0, h * 1.3), pos + Vector2(w * 0.7 * f, h * 1.45 + wave * 0.4),
			pos + Vector2(w * 0.4 * f, h * 1.75 + wave * 0.4)
		]), _col(Color(0.85, 0.85, 0.82, 0.9), a * 0.85))
		return
	if side == "them":
		c.draw_colored_polygon(PackedVector2Array([
			pos, pos + Vector2(w * f, 1.0 + wave),
			pos + Vector2(w * 0.86 * f, h + wave), pos + Vector2(0, h)
		]), _col(Color(0.07, 0.07, 0.08), a))
		var sx: float = pos.x + w * 0.44 * f
		c.draw_circle(Vector2(sx, pos.y + h * 0.45 + wave * 0.4), 2.2, _col(Color(0.95, 0.95, 0.90), a))
		c.draw_line(Vector2(sx - 4.5, pos.y + h * 0.78), Vector2(sx + 4.5, pos.y + h * 0.16),
			_col(Color(0.95, 0.95, 0.90), a * 0.9), 1.2)
		c.draw_line(Vector2(sx - 4.5, pos.y + h * 0.16), Vector2(sx + 4.5, pos.y + h * 0.78),
			_col(Color(0.95, 0.95, 0.90), a * 0.9), 1.2)
	else:
		c.draw_colored_polygon(PackedVector2Array([
			pos, pos + Vector2(w * f, h * 0.22 + wave), pos + Vector2(w * 0.55 * f, h * 0.62 + wave)
		]), _col(C_GOLD, a))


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
		]), _col(Color(1.0, 0.46 + 0.12 * lvl, 0.12, 0.72), a))
		c.draw_circle(Vector2(bx, base.y - hgt * 0.28), maxf(1.5, w * 0.55),
			_col(Color(1.0, 0.84, 0.36, 0.85), a))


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
		c.draw_colored_polygon(pts, _col(Color(0.06, 0.05, 0.05, 0.85), a))
		c.draw_polyline(pts, _col(Color(0.55, 0.52, 0.45, 0.6), a), 1.0)


## Muzzle smoke: bright flash for the first 0.12 s of a puff, then an expanding
## grey cloud that drifts with the wind, rises and thins. It waits out the
## volley stagger before it appears.
func _draw_smoke(c: Control) -> void:
	for sm in _smoke:
		if float(sm["t"]) < 0.0:
			continue
		var t: float = clampf(float(sm["t"]) / maxf(float(sm["life"]), 0.001), 0.0, 1.0)
		var a: float = (1.0 - t) * (1.0 - t)
		var drift: Vector2 = sm.get("drift", Vector2(10.0, -26.0))
		var pos: Vector2 = sm["pos"] + drift * (t * 1.6) + Vector2(0, -6.0 * t)
		if bool(sm["flash"]) and t < 0.30:
			var ft: float = 1.0 - t / 0.30
			var lead: float = 1.25 if bool(sm.get("lead", false)) else 0.75
			c.draw_circle(pos, (5.0 + 30.0 * (1.0 - ft)) * lead, Color(1.0, 0.86, 0.52, 0.85 * ft))
			c.draw_circle(pos, (3.0 + 14.0 * (1.0 - ft)) * lead, Color(1.0, 0.97, 0.80, 0.9 * ft))
		var r: float = lerpf(float(sm["r0"]), float(sm["r1"]), pow(t, 0.55))
		c.draw_circle(pos, r, Color(0.88, 0.88, 0.84, 0.32 * a))
		c.draw_circle(pos + Vector2(r * 0.35, -r * 0.20), r * 0.62, Color(0.94, 0.94, 0.92, 0.36 * a))
		c.draw_circle(pos + Vector2(-r * 0.30, r * 0.18), r * 0.46, Color(0.82, 0.82, 0.80, 0.24 * a))


func _draw_shots(c: Control) -> void:
	for f in _fx:
		if float(f["wait"]) > 0.0:
			continue
		var from: Vector2 = f["from"]
		var to: Vector2 = f["to"]
		var t: float = clampf(float(f["t"]) / maxf(float(f["dur"]), 0.001), 0.0, 1.0)
		var arc: float = float(f["arc"])
		var pos: Vector2 = from.lerp(to, t) + Vector2(0.0, -4.0 * arc * t * (1.0 - t))
		var prev_t: float = maxf(0.0, t - 0.12)
		var prev: Vector2 = from.lerp(to, prev_t) + Vector2(0.0, -4.0 * arc * prev_t * (1.0 - prev_t))
		var kind: String = String(f.get("kind", "round"))
		c.draw_line(prev, pos, Color(0.95, 0.90, 0.75, 0.35), 1.6)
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
			var a: float = clampf(float(f["fade"]) / 0.45, 0.0, 1.0)
			var r: float = 4.0 + (1.0 - a) * 16.0
			if int(f["hits"]) > 0:
				c.draw_circle(to, r * 0.5, Color(1.0, 0.75, 0.35, 0.5 * a))
			else:
				c.draw_arc(to, r, PI + 0.4, TAU - 0.4, 12, Color(0.85, 0.92, 0.95, 0.55 * a), 2.0)


## Splash columns: a white column that rises fast, hangs for a beat and falls
## back, with a foam ring spreading at the base.
func _draw_splashes(c: Control) -> void:
	for sp in _splash:
		var t: float = clampf(float(sp["t"]) / maxf(float(sp["life"]), 0.001), 0.0, 1.0)
		var sc: float = float(sp["scale"])
		var p: Vector2 = sp["pos"]
		var h: float = 62.0 * sc * sin(PI * minf(t * 1.25, 1.0)) * (1.0 - t * 0.35)
		var w: float = (5.0 + 7.0 * t) * sc
		if h > 1.0:
			c.draw_colored_polygon(PackedVector2Array([
				p + Vector2(-w, 4.0), p + Vector2(w, 4.0),
				p + Vector2(w * 0.35, -h), p + Vector2(-w * 0.25, -h * 0.92)
			]), Color(0.92, 0.97, 0.99, 0.85 * (1.0 - t * t)))
			for i in range(5):
				var dx: float = _jit(i, 31) * w * 1.6
				var dy: float = -h * (0.75 + 0.35 * absf(_jit(i, 32)))
				c.draw_circle(p + Vector2(dx, dy + 4.0), 1.6 * sc, Color(0.95, 0.98, 1.0, 0.7 * (1.0 - t)))
		var rr: float = (8.0 + 26.0 * t) * sc
		c.draw_arc(p, rr, PI + 0.25, TAU - 0.25, 14, Color(0.90, 0.95, 0.97, 0.55 * (1.0 - t)), 2.0)
		c.draw_line(p + Vector2(-rr * 0.7, 2.0), p + Vector2(rr * 0.7, 2.0),
			Color(0.92, 0.96, 0.98, 0.45 * (1.0 - t)), 1.5)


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
		c.draw_circle(mid + Vector2(cos(ang2), sin(ang2) * 0.6) * rr2, 2.4, Color(1.0, 0.85, 0.42, 0.9))
	# strength bar above the melee
	var me_s: float = float((_board_res.get("me", {}) as Dictionary).get("strength", 1.0))
	var them_s: float = float((_board_res.get("them", {}) as Dictionary).get("strength", 1.0))
	var total: float = maxf(me_s + them_s, 0.001)
	var bar := Rect2(mid.x - 90.0, mid.y - 40.0, 180.0, 10.0)
	c.draw_rect(bar, Color(0.05, 0.07, 0.09, 0.85))
	c.draw_rect(Rect2(bar.position, Vector2(bar.size.x * me_s / total, bar.size.y)), C_GOLD)
	c.draw_rect(Rect2(bar.position + Vector2(bar.size.x * me_s / total, 0),
		Vector2(bar.size.x * them_s / total, bar.size.y)), C_RED)
	c.draw_rect(bar, Color(0.55, 0.52, 0.42, 0.7), false, 1.0)
	c.draw_string(_font, Vector2(bar.position.x, bar.position.y - 4.0), "BOARDING",
		HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, 10, C_TEXT)


func _draw_hud(c: Control, sz: Vector2, st: Dictionary) -> void:
	var me: Dictionary = _side(st, "me")
	var them: Dictionary = _side(st, "them")
	_draw_side_panel(c, Rect2(20.0, 16.0, 330.0, 84.0), me, true)
	# the enemy panel stops short of the X button in the top-right corner
	_draw_side_panel(c, Rect2(sz.x - 430.0, 16.0, 330.0, 84.0), them, false)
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
		c.draw_rect(Rect2(sz.x * 0.5 - bw * 0.5, 150.0, bw, 44.0), Color(0.04, 0.07, 0.10, 0.88))
		c.draw_rect(Rect2(sz.x * 0.5 - bw * 0.5, 150.0, bw, 44.0), col, false, 2.0)
		c.draw_string(_font_bold, Vector2(sz.x * 0.5 - bw * 0.5, 178.0), txt, HORIZONTAL_ALIGNMENT_CENTER, bw, 22, col)
	# event log: three lines above the action band, left of the extra buttons
	var lx: float = 22.0
	var lw: float = sz.x * 0.52
	var ly: float = sz.y - 28.0 - BTN_H - BTN_GAP - 12.0
	for i in range(_log_lines.size()):
		c.draw_string(_font, Vector2(lx, ly - float(2 - i) * 17.0), String(_log_lines[i]),
			HORIZONTAL_ALIGNMENT_LEFT, lw, 13, Color(0.92, 0.90, 0.80, 0.88))
	if _hint_t > 0.0 and _hint != "":
		c.draw_string(_font_bold, Vector2(0.0, sz.y * 0.5 - 40.0), _hint,
			HORIZONTAL_ALIGNMENT_CENTER, sz.x, 16, Color(1.0, 0.72, 0.35, minf(1.0, _hint_t)))


func _draw_side_panel(c: Control, r: Rect2, s: Dictionary, mine: bool) -> void:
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
	_bar(c, Rect2(r.position + Vector2(14.0, 26.0), Vector2(bar_w, 16.0)), hull_f,
		C_GREEN if mine else C_RED, "HULL", "%d" % int(s.get("hull", 0)))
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
	# reload pips: one per gun, filling from the left as the cycle runs down
	var guns: int = mini(int(s.get("guns", 0)), 10)
	var reload_max: float = maxf(float(s.get("reload_max", 1.0)), 0.01)
	var frac: float = 1.0 if reload <= 0.0 else clampf(1.0 - reload / reload_max, 0.0, 1.0)
	var pip_w: float = 12.0
	var pip_h: float = 10.0
	for i in range(guns):
		var ready: bool = float(i) < float(guns) * frac - 0.01
		var col: Color = C_GOLD if ready else Color(0.30, 0.34, 0.36)
		var px: float = r.position.x + r.size.x - 14.0 - float(guns - i) * (pip_w + 3.0)
		c.draw_rect(Rect2(px, r.position.y + 60.0, pip_w, pip_h), Color(0.08, 0.11, 0.14, 0.95))
		c.draw_rect(Rect2(px + 1.0, r.position.y + 61.0, pip_w - 2.0, pip_h - 2.0), col)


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
	c.draw_rect(r, Color(0.04, 0.08, 0.11, 0.80))
	c.draw_rect(r, Color(0.85, 0.69, 0.29, 0.35), false, 1.0)
	var x0: float = r.position.x + 12.0
	var x1: float = r.position.x + r.size.x - 12.0
	var y: float = r.position.y + 18.0
	c.draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.55, 0.68, 0.72, 0.55), 2.0)
	# boarding zone
	var bx: float = _range_x(25.0, x0, x1)
	var gx: float = _range_x(40.0, x0, x1)
	c.draw_line(Vector2(bx, y - 5.0), Vector2(gx, y - 5.0), Color(0.85, 0.35, 0.25, 0.75), 4.0)
	for tick in [25.0, 100.0, 200.0, 300.0, 400.0]:
		var tx: float = _range_x(tick, x0, x1)
		c.draw_line(Vector2(tx, y - 3.0), Vector2(tx, y + 3.0), Color(0.75, 0.72, 0.62, 0.7), 1.0)
		c.draw_string(_font, Vector2(tx - 14.0, y + 14.0), "%d" % int(tick),
			HORIZONTAL_ALIGNMENT_CENTER, 28, 8, C_MUTED)
	var mx: float = _range_x(clampf(range_m, 25.0, 400.0), x0, x1)
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(mx, y - 4.0), Vector2(mx - 6.0, y - 12.0), Vector2(mx + 6.0, y - 12.0)
	]), C_GOLD)
	c.draw_string(_font_bold, Vector2(r.position.x, r.position.y + 12.0), "%d m" % int(round(range_m)),
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, C_GOLD)


func _range_x(v: float, x0: float, x1: float) -> float:
	return x0 + (clampf(v, 25.0, 400.0) - 25.0) / 375.0 * (x1 - x0)


func _draw_no_enemy(c: Control, sz: Vector2) -> void:
	c.draw_rect(Rect2(0, 0, sz.x, sz.y), Color(0.02, 0.04, 0.06, 0.86))
	c.draw_string(_font_bold, Vector2(0, sz.y * 0.5 - 10.0), "NO ENEMY", HORIZONTAL_ALIGNMENT_CENTER, sz.x, 34, C_GOLD)
	c.draw_string(_font, Vector2(0, sz.y * 0.5 + 26.0), "Close this panel and sail on.",
		HORIZONTAL_ALIGNMENT_CENTER, sz.x, 16, C_MUTED)
