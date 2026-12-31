extends CanvasLayer
## Side-view battle screen for the wave-6 duel (scripts/combat/duel.gd).
##
## Canvas primitives only: no textures, no Sprite2D, no nodes other than the
## touch buttons. Ships are silhouettes from the ship def size (length, beam,
## masts); cannonballs are dots on a parabola with a splash or impact flash and
## a floating damage number; the HUD carries hull bars, a range ribbon, reload
## pips and a 3-line event log.
##
## The screen owns the duel clock while it is open: _process() calls tick(dt)
## which steps the duel. Tests drive tick() directly so they do not depend on
## real frame times.

const C_BG := Color(0.04, 0.08, 0.11, 0.92)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.91, 0.89, 0.82)
const C_MUTED := Color(0.58, 0.62, 0.62)
const C_RED := Color(0.78, 0.29, 0.24)
const C_GREEN := Color(0.40, 0.72, 0.45)
const C_BLUE := Color(0.27, 0.55, 0.72)

const C_SKY_TOP := Color(0.11, 0.17, 0.26)
const C_SKY_LOW := Color(0.58, 0.46, 0.34)
const C_SEA := Color(0.07, 0.18, 0.24)
const C_SEA_LOW := Color(0.04, 0.11, 0.16)
const C_HULL_ME := Color(0.24, 0.17, 0.11)
const C_HULL_THEM := Color(0.20, 0.12, 0.12)
const C_DECK := Color(0.42, 0.32, 0.20)
const C_MAST := Color(0.30, 0.23, 0.15)
const C_SAIL := Color(0.86, 0.83, 0.74)
const C_SAIL_SHADE := Color(0.70, 0.67, 0.58)
const C_BALL := Color(0.09, 0.09, 0.11)

const BTN_H: float = 64.0
const BTN_GAP: float = 10.0
const BTN_PAD: float = 20.0
const MIN_TOUCH: float = 48.0

var main = null
var duel = null

var root: Control
var _btns: Dictionary = {}
var _rects: Dictionary = {}
var _font: Font
var _font_bold: Font

var _open: bool = false
var _clock: float = 0.0
var _fx: Array = []
var _pops: Array = []
# muzzle smoke: one puff per ball, a bright flash only when a new salvo starts
var _smoke: Array = []
var _salvo_t: Dictionary = {"me": -9.0, "them": -9.0}
var _recoil: Dictionary = {"me": 0.0, "them": 0.0}
var _log_lines: Array = []
var _result: String = ""
var _view: Vector2 = Vector2(1280.0, 800.0)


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
	_make_buttons()
	_relayout()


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
	_salvo_t = {"me": -9.0, "them": -9.0}
	_recoil = {"me": 0.0, "them": 0.0}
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
	if duel == null or not _open:
		if root != null:
			root.queue_redraw()
		return {}
	var res: Dictionary = duel.step(dt)
	for s in (res.get("shots", []) as Array):
		_spawn_fx(s)
	_refresh_log()
	_result = String(duel.state().get("ended", ""))
	_visible_buttons()
	if root != null:
		root.queue_redraw()
	return res


## { "open": bool, "buttons": { ID: [x, y, w, h] } } — only the controls that
## are on screen right now. Ids are upper case: FIRE, CHAIN, GRAPE, BOARD,
## CEASE, X.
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
	return {"open": _open, "buttons": buttons}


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


## Bottom-band layout. Every control is at least BTN_H tall.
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


func _relayout() -> void:
	if root != null and root.size.x > 10.0:
		_view = root.size
	_rects = _layout(_view)
	for id in _btns:
		var b: Button = _btns[id]
		if b == null or not is_instance_valid(b):
			continue
		var r: Rect2 = _rects[id]
		b.position = r.position
		b.size = r.size
	_visible_buttons()


func _visible_buttons() -> void:
	var has_duel: bool = duel != null
	for id in ["fire", "chain", "grape", "cease"]:
		var b: Button = _btns.get(id, null)
		if b != null:
			b.visible = has_duel
	var board: Button = _btns.get("board", null)
	if board != null:
		board.visible = has_duel and _can_board()
	var xbtn: Button = _btns.get("x", null)
	if xbtn != null:
		xbtn.visible = true
	if has_duel:
		var ended: bool = String(duel.state().get("ended", "")) != ""
		for id in ["fire", "chain", "grape", "board"]:
			var b2: Button = _btns.get(id, null)
			if b2 != null:
				b2.disabled = ended
	else:
		for id in ["fire", "chain", "grape", "board"]:
			var b3: Button = _btns.get(id, null)
			if b3 != null:
				b3.disabled = true


func _can_board() -> bool:
	if duel == null:
		return false
	return bool(duel.can_board())


func _act(id: String) -> void:
	match id:
		"fire":
			_shoot("round")
		"chain":
			_shoot("chain")
		"grape":
			_shoot("grape")
		"board":
			if duel != null:
				duel.board()
				_refresh_log()
				_result = String(duel.state().get("ended", ""))
				_visible_buttons()
		"cease":
			if duel != null:
				duel.cease()
			close()
		"x":
			close()
		_:
			pass


func _shoot(kind: String) -> void:
	if duel == null or not _open:
		return
	var res: Dictionary = duel.fire("me", kind)
	_recoil["me"] = 1.0
	if bool(res.get("ok", false)):
		for s in (res.get("shots", []) as Array):
			_spawn_fx(s)
	_refresh_log()
	_result = String(duel.state().get("ended", ""))
	_visible_buttons()


# ----------------------------------------------------------------- visuals --

func _spawn_fx(shot: Dictionary) -> void:
	var side: String = String(shot.get("side", "me"))
	var target: String = "them" if side == "me" else "me"
	var from: Vector2 = _muzzle(side)
	# each ball leaves its own gunport: spread along the port band (-0.34L..+0.38L)
	var gg: Dictionary = _ship_geom(side)
	var slot: float = float(_fx.size() % 8) / 7.0
	var facing_px: float = 1.0 if side == "me" else -1.0
	from += Vector2((slot * 0.72 - 0.34) * float(gg["L"]) * facing_px, 0.0)
	var to: Vector2 = _impact_point(target, shot)
	var dist: float = from.distance_to(to)
	# the ball carries its own arc from duel._ball (9..40 px): the old
	# dist*0.20 clamp peaked at 110 px, which lobbed rounds like mortars.
	var ball_d: Dictionary = shot.get("ball", {})
	var arc_v: float = clampf(float(ball_d.get("arc", 26.0)), 9.0, 44.0)
	# A broadside does not leave all guns at once: staggering the balls along the
	# hull turns the clump of 13 identical arcs into a rolling volley.
	var delay_v: float = 0.055 * float(_fx.size() % 13)
	_fx.append({
		"from": from,
		"to": to,
		"t": 0.0,
		"dur": clampf(dist / 700.0, 0.18, 0.9),
		"delay": delay_v,
		"arc": arc_v,
		"side": side,
		"hits": int(shot.get("hits", 0)),
		"damage": float(shot.get("damage", 0.0)),
		"crit": bool(shot.get("crit", false)),
		"done": false,
		"fade": 0.0
	})
	_recoil[side] = 1.0
	# Muzzle smoke: one puff per ball, so a broadside reads as a line of guns rather
	# than one white blob; a bright flash only when this side starts a new salvo.
	var flare: bool = _clock - float(_salvo_t.get(side, -9.0)) > 0.22
	if flare:
		_salvo_t[side] = _clock
	var jitter: float = float(_fx.size() % 5) * 4.0 - 8.0
	_smoke.append({
		"pos": from + Vector2(jitter, 1.0),
		"t": 0.0,
		"life": 1.05 + 0.12 * float(_fx.size() % 4),
		"r0": 3.0,
		"r1": 19.0 + 4.0 * float(_fx.size() % 3),
		"flash": flare
	})


func _step_fx(dt: float) -> void:
	for i in range(_fx.size() - 1, -1, -1):
		var f: Dictionary = _fx[i]
		if not bool(f["done"]):
			f["t"] = float(f["t"]) + dt
			if float(f["t"]) >= float(f["dur"]) + float(f.get("delay", 0.0)):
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
	_recoil["me"] = maxf(0.0, float(_recoil["me"]) - dt * 3.2)
	_recoil["them"] = maxf(0.0, float(_recoil["them"]) - dt * 3.2)


func _land(f: Dictionary) -> void:
	var to: Vector2 = f["to"]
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
	else:
		_pops.append({
			"pos": to,
			"t": 0.0,
			"life": 0.45,
			"text": "",
			"col": Color(0.80, 0.90, 0.95, 0.7),
			"big": false,
			"splash": true
		})


## Gunport line, not the deck: smoke and balls must leave the hull where the
## black squares are, or the puff reads as floating above the ship.
func _muzzle(side: String) -> Vector2:
	var g: Dictionary = _ship_geom(side)
	var ctr: Vector2 = g["center"]
	return ctr + Vector2(0.0, -g["B"] * 0.04)


func _impact_point(side: String, shot: Dictionary) -> Vector2:
	var g: Dictionary = _ship_geom(side)
	var ctr: Vector2 = g["center"]
	var ball: Dictionary = shot.get("ball", {})
	var y: float = 3.0
	if ball is Dictionary and (ball as Dictionary).has("to"):
		var tv: Vector2 = (ball as Dictionary)["to"]
		y = clampf(tv.y, 0.0, 9.0)
	var spread: float = (float(g["L"]) * 0.30) * (0.5 - fmod(y, 3.0) / 6.0)
	return ctr + Vector2(spread, -g["B"] * 0.10 - y * 1.4)


func _refresh_log() -> void:
	if duel == null:
		_log_lines = []
		return
	var lines: Array = duel.state().get("log", [])
	var n: int = lines.size()
	_log_lines = []
	for i in range(maxi(0, n - 3), n):
		_log_lines.append(String(lines[i]))


# --------------------------------------------------------------- geometry ---

func _view_size() -> Vector2:
	if root != null and root.size.x > 10.0:
		return root.size
	return Vector2(1280.0, 800.0)


func _horizon(sz: Vector2) -> float:
	return sz.y * 0.46


func _water_y(sz: Vector2) -> float:
	return _horizon(sz) + sz.y * 0.075


## Ship silhouette block for one side: pixel length, beam, mast count, centre.
func _ship_geom(side: String) -> Dictionary:
	var sz: Vector2 = _view_size()
	var def: Dictionary = {}
	if duel != null and duel.has_method("def_for"):
		def = duel.def_for(side)
	var sd: Dictionary = def.get("size", {})
	var length: float = clampf(float(sd.get("length", 16.0)), 6.0, 42.0)
	var beam: float = clampf(float(sd.get("beam", 4.6)), 2.0, 14.0)
	var masts: int = clampi(int(sd.get("masts", 2)), 1, 4)
	var px: float = clampf(minf(sz.x * 0.30, 430.0) / length, 5.0, 22.0)
	var l_px: float = length * px
	var b_px: float = clampf(beam * px * 0.55, 18.0, 74.0)
	var phase: float = 0.0 if side == "me" else 1.9
	var bob: float = sin(_clock * 1.15 + phase) * 2.4
	var tilt: float = sin(_clock * 0.9 + phase) * 0.012
	var x: float = sz.x * (0.245 if side == "me" else 0.755)
	var rec: float = float(_recoil[side]) * 6.0
	var facing: float = 1.0 if side == "me" else -1.0
	var center: Vector2 = Vector2(x - rec * facing, _water_y(sz) + bob)
	return {"center": center, "L": l_px, "B": b_px, "masts": masts, "px": px, "tilt": tilt, "facing": facing}


## Closed hull outline, bow at +x before the facing flip.
func hull_points(center: Vector2, length_px: float, beam_px: float, facing: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n: int = 9
	for i in range(n + 1):
		var t: float = float(i) / float(n)
		var lx: float = lerpf(-0.44, 0.50, t)
		var ly: float = -0.26 * beam_px - 0.16 * beam_px * sin(PI * t)
		pts.append(center + Vector2(lx * length_px * facing, ly))
	for i in range(n + 1):
		var t2: float = 1.0 - float(i) / float(n)
		var lx2: float = lerpf(-0.44, 0.50, t2)
		var ly2: float = 0.10 * beam_px + 0.55 * beam_px * pow(sin(PI * t2), 0.7)
		pts.append(center + Vector2(lx2 * length_px * facing, ly2))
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


# ---------------------------------------------------------------- drawing ---

func _draw_screen() -> void:
	var c: Control = root
	if c == null:
		return
	var sz: Vector2 = c.size
	if sz.x < 10.0 or sz.y < 10.0:
		return
	_draw_sky(c, sz)
	_draw_sea(c, sz)
	if duel == null:
		_draw_no_enemy(c, sz)
		return
	var st: Dictionary = duel.state()
	_draw_ship(c, "them", st)
	_draw_ship(c, "me", st)
	_draw_smoke(c)
	_draw_shots(c)
	_draw_pops(c)
	_draw_hud(c, sz, st)


func _draw_sky(c: Control, sz: Vector2) -> void:
	var hy: float = _horizon(sz)
	var bands: int = 26
	for i in range(bands):
		var t: float = float(i) / float(bands - 1)
		var col: Color = C_SKY_TOP.lerp(C_SKY_LOW, pow(t, 1.35))
		c.draw_rect(Rect2(0.0, hy * float(i) / float(bands), sz.x, hy / float(bands) + 1.0), col)
	# low sun
	var sun := Vector2(sz.x * 0.62, hy - sz.y * 0.03)
	for k in range(5, 0, -1):
		c.draw_circle(sun, 16.0 + float(k) * 22.0, Color(0.95, 0.72, 0.38, 0.035))
	c.draw_circle(sun, 15.0, Color(0.98, 0.86, 0.55, 0.85))
	# horizon line
	c.draw_line(Vector2(0.0, hy), Vector2(sz.x, hy), Color(0.85, 0.69, 0.29, 0.30), 1.5)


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
	# wave strokes: short dashes that drift with the clock
	var rows: int = 13
	for row in range(rows):
		var y2: float = hy + 10.0 + pow(float(row) / float(rows - 1), 1.5) * (sz.y - hy - 16.0)
		var speed: float = 12.0 + float(row) * 2.5
		var alpha: float = 0.05 + 0.012 * float(row)
		var dash: float = 16.0 + float(row) * 4.0
		var offset: float = fmod(_clock * speed + float(row) * 97.0, sz.x + 200.0) - 100.0
		var k: float = 0.0
		while k < 9.0:
			var x0: float = offset + k * 143.0
			if x0 > -80.0 and x0 < sz.x + 60.0:
				c.draw_line(Vector2(x0, y2), Vector2(x0 + dash, y2), Color(0.85, 0.92, 0.95, alpha), 1.4)
			k += 1.0


func _draw_ship(c: Control, side: String, st: Dictionary) -> void:
	var g: Dictionary = _ship_geom(side)
	var ctr: Vector2 = g["center"]
	var l_px: float = g["L"]
	var b_px: float = g["B"]
	var facing: int = 1 if side == "me" else -1
	var tint: Color = C_HULL_ME if side == "me" else C_HULL_THEM
	if String(st.get("ended", "")) == "lose" and side == "me":
		tint = tint.lerp(Color(0.10, 0.10, 0.10), 0.5)
	var pts: PackedVector2Array = hull_points(ctr, l_px, b_px, facing)
	c.draw_colored_polygon(pts, tint)
	var outline := pts.duplicate()
	outline.append(pts[0])
	c.draw_polyline(outline, tint.lightened(0.45), 2.0)
	# deck line + bulwark
	var deck_l: Vector2 = ctr + Vector2(-0.44 * l_px * facing, -0.26 * b_px)
	var deck_r: Vector2 = ctr + Vector2(0.50 * l_px * facing, -0.26 * b_px)
	c.draw_line(deck_l, deck_r, C_DECK, 2.0)
	c.draw_line(deck_l + Vector2(0, -3), deck_r + Vector2(0, -3), Color(0.55, 0.44, 0.28, 0.75), 1.0)
	# gunports along the side
	var ports: int = clampi(int(round(l_px / 46.0)), 3, 8)
	for i in range(ports):
		var t: float = (float(i) + 0.5) / float(ports)
		var px: float = lerpf(-0.34, 0.38, t) * l_px * facing
		var py: float = ctr.y - b_px * 0.02
		c.draw_rect(Rect2(ctr.x + px - 3.5, py - 3.5, 7.0, 7.0), Color(0.05, 0.05, 0.06, 0.95))
	# masts, yards and square sails
	var masts: int = int(g["masts"])
	for i in range(masts):
		var t2: float = (float(i) + 1.0) / (float(masts) + 1.0)
		var base: Vector2 = ctr + Vector2(lerpf(-0.30, 0.34, t2) * l_px * facing, -0.24 * b_px)
		var mast_h: float = b_px * (1.55 + 0.55 * (1.0 - absf(t2 - 0.55) * 1.6))
		var top: Vector2 = base + Vector2(0.0, -mast_h)
		c.draw_line(base, top, C_MAST, 3.0)
		# rigging to bow and stern
		c.draw_line(top, ctr + Vector2(0.48 * l_px * facing, -0.20 * b_px), Color(0.75, 0.72, 0.62, 0.30), 1.0)
		c.draw_line(top, ctr + Vector2(-0.42 * l_px * facing, -0.20 * b_px), Color(0.75, 0.72, 0.62, 0.30), 1.0)
		for s in range(2):
			var sy: float = base.y - mast_h * (0.42 + 0.46 * float(s))
			var yard_w: float = l_px * (0.30 - 0.06 * float(s))
			var yard_l: Vector2 = Vector2(base.x - yard_w * 0.5, sy)
			var yard_r: Vector2 = Vector2(base.x + yard_w * 0.5, sy)
			c.draw_line(yard_l, yard_r, C_MAST, 2.0)
			var sh: float = mast_h * 0.30
			var sp: PackedVector2Array = sail_points(Vector2(base.x, sy + 2.0), yard_w * 0.92, sh, facing)
			c.draw_colored_polygon(sp, C_SAIL if s == 0 else C_SAIL_SHADE)
			var loop := sp.duplicate()
			loop.append(sp[0])
			c.draw_polyline(loop, Color(0.55, 0.52, 0.44, 0.65), 1.0)
		# pennant on the aftermost mast
		if i == masts - 1:
			var tip: Vector2 = top + Vector2(-0.09 * l_px * facing, -0.16 * b_px)
			c.draw_colored_polygon(
				PackedVector2Array([top, top + Vector2(0.09 * l_px * facing, 0.03 * b_px), tip]),
				C_RED if side == "them" else C_GOLD)
	# name
	var label: String = String((st[side] as Dictionary).get("name", side)).to_upper()
	c.draw_string(_font, ctr + Vector2(-120.0, -b_px * 2.35), label, HORIZONTAL_ALIGNMENT_CENTER, 240, 12,
		Color(0.92, 0.90, 0.82, 0.85))


## Muzzle smoke: bright flash for the first 0.12 s of a puff, then an expanding
## grey cloud that rises and thins. Drawn above the hulls, below the balls.
func _draw_smoke(c: Control) -> void:
	for sm in _smoke:
		var t: float = clampf(float(sm["t"]) / maxf(float(sm["life"]), 0.001), 0.0, 1.0)
		var a: float = (1.0 - t) * (1.0 - t)
		var pos: Vector2 = sm["pos"] + Vector2(6.0 * t, -26.0 * t)
		if bool(sm["flash"]) and t < 0.30:
			var ft: float = 1.0 - t / 0.30
			c.draw_circle(pos, 5.0 + 26.0 * (1.0 - ft), Color(1.0, 0.86, 0.52, 0.85 * ft))
			c.draw_circle(pos, 3.0 + 12.0 * (1.0 - ft), Color(1.0, 0.97, 0.80, 0.9 * ft))
		var r: float = lerpf(float(sm["r0"]), float(sm["r1"]), pow(t, 0.55))
		c.draw_circle(pos, r, Color(0.88, 0.88, 0.84, 0.30 * a))
		c.draw_circle(pos, r * 0.62, Color(0.94, 0.94, 0.92, 0.34 * a))


func _draw_shots(c: Control) -> void:
	for f in _fx:
		var from: Vector2 = f["from"]
		var to: Vector2 = f["to"]
		var tt: float = float(f["t"]) - float(f.get("delay", 0.0))
		if tt < 0.0:
			continue
		var t: float = clampf(tt / maxf(float(f["dur"]), 0.001), 0.0, 1.0)
		var arc: float = float(f["arc"])
		var pos: Vector2 = from.lerp(to, t) + Vector2(0.0, -4.0 * arc * t * (1.0 - t))
		# trail
		var prev_t: float = maxf(0.0, t - 0.12)
		var prev: Vector2 = from.lerp(to, prev_t) + Vector2(0.0, -4.0 * arc * prev_t * (1.0 - prev_t))
		c.draw_line(prev, pos, Color(0.95, 0.90, 0.75, 0.35), 1.6)
		c.draw_circle(pos, 3.2, C_BALL)
		c.draw_circle(pos + Vector2(-0.8, -0.8), 1.2, Color(0.75, 0.75, 0.70, 0.7))
		if bool(f["done"]):
			var a: float = clampf(float(f["fade"]) / 0.45, 0.0, 1.0)
			var r: float = 4.0 + (1.0 - a) * 16.0
			if int(f["hits"]) > 0:
				c.draw_circle(to, r * 0.5, Color(1.0, 0.75, 0.35, 0.5 * a))
			else:
				c.draw_arc(to, r, PI + 0.4, TAU - 0.4, 12, Color(0.85, 0.92, 0.95, 0.55 * a), 2.0)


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


func _draw_hud(c: Control, sz: Vector2, st: Dictionary) -> void:
	var me: Dictionary = st["me"]
	var them: Dictionary = st["them"]
	_draw_side_panel(c, Rect2(20.0, 16.0, 330.0, 84.0), me, true)
	# the enemy panel stops short of the X button in the top-right corner
	_draw_side_panel(c, Rect2(sz.x - 430.0, 16.0, 330.0, 84.0), them, false)
	_draw_range_ribbon(c, sz, float(st["range"]))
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
		var bw: float = 380.0
		c.draw_rect(Rect2(sz.x * 0.5 - bw * 0.5, 150.0, bw, 44.0), Color(0.04, 0.07, 0.10, 0.88))
		c.draw_rect(Rect2(sz.x * 0.5 - bw * 0.5, 150.0, bw, 44.0), col, false, 2.0)
		c.draw_string(_font_bold, Vector2(sz.x * 0.5 - bw * 0.5, 178.0), txt, HORIZONTAL_ALIGNMENT_CENTER, bw, 22, col)
	# event log (3 lines above the button band)
	var ly: float = sz.y - 108.0
	for i in range(_log_lines.size()):
		c.draw_string(_font, Vector2(22.0, ly - float(2 - i) * 17.0), String(_log_lines[i]),
			HORIZONTAL_ALIGNMENT_LEFT, sz.x - 60.0, 13, Color(0.92, 0.90, 0.80, 0.88))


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
