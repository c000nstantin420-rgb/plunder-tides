extends SceneTree
## Headless tests for scripts/ui/combat_screen.gd — the side-view battle screen.
##
## The screen draws with canvas primitives, so this suite checks the contract
## surface (open/close/state/buttons), the touch sizes, the button wiring and
## the geometry helpers. It never depends on a rendered frame.
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_combat_screen.gd

const Screen = preload("res://scripts/ui/combat_screen.gd")
const Duel = preload("res://scripts/combat/duel.gd")
const ShipSim = preload("res://scripts/combat/ship_sim.gd")

const MIN_TOUCH: float = 48.0
const MIN_BTN_H: float = 56.0

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


# ---------------------------------------------------------------- fixtures --

func crew(n: int, fighter: float = 0.4) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({
			"id": "c%d" % i, "name": "Tester %d" % i, "gender": "m", "age": 30,
			"archetype": "deckhand",
			"skills": {"sailor": 0.5, "gunner": 0.3, "carpenter": 0.6,
				"fighter": fighter, "cook": 0.1, "charisma": 0.2},
			"look": {}, "wage": 6.0, "morale": 0.7, "hunger": 0.0, "thirst": 0.0,
			"health": 1.0, "loyalty": 0.6, "station": "idle", "trait": "steady",
			"experience": 0.0, "effort": 1.0
		})
	return out


func gun(dmg: float, rng: float, reload: float) -> Dictionary:
	return {
		"id": "cannon_12_round", "name": "12-pdr", "kind": "round", "caliber": 12,
		"damage": dmg, "sail_damage": 0.0, "crew_damage": 0.0, "range": rng,
		"reload": reload, "spread": 3.0, "speed": 90.0, "cost": 40
	}


func ship_def(id: String, hull: float, guns: Array, crew_max: int, length: float, beam: float, masts: int) -> Dictionary:
	return {
		"id": id, "name": id, "tier": 1, "hull": hull, "crew_max": crew_max,
		"crew_min": 3, "cargo": 24, "sail": 1.0, "speed": 7.5, "turn": 1.1,
		"cannon_slots": guns.size(), "cannon_max": 12, "cost": 450, "renown": 20,
		"size": {"length": length, "beam": beam, "masts": masts}, "desc": "fixture",
		"cannons": guns
	}


func build_duel(seed_v: int = 4711, me_hull: float = 4000.0, them_hull: float = 200.0) -> Dictionary:
	var guns: Array = []
	for i in range(4):
		guns.append(gun(9.0, 260.0, 4.0))
	var me_def: Dictionary = ship_def("sloop", me_hull, guns, 14, 16.0, 4.6, 2)
	var them_def: Dictionary = ship_def("brig", them_hull, guns, 14, 22.0, 6.2, 3)
	var me_sim = ShipSim.new(11)
	me_sim.setup(me_def, "Black Wake", crew(14))
	var them_sim = ShipSim.new(22)
	them_sim.setup(them_def, "Red Wake", crew(14))
	var d = Duel.new(seed_v)
	d.setup(me_def, me_sim, them_def, them_sim)
	return {"duel": d, "me_def": me_def, "them_def": them_def}


## The ship the measured log-plate defect was taken with: the live skiff
## (length 7.5 m, beam 2.6 m, one mast) draws a 211.9 x 109.5 hull rect at
## 1280x800 — the rect the wave-9 contract quotes.
func build_skiff_duel(seed_v: int = 5150) -> Dictionary:
	var guns: Array = []
	for i in range(4):
		guns.append(gun(9.0, 260.0, 4.0))
	var me_def: Dictionary = ship_def("skiff", 160.0, guns, 8, 7.5, 2.6, 1)
	var them_def: Dictionary = ship_def("brig", 200.0, guns, 14, 22.0, 6.2, 3)
	var me_sim = ShipSim.new(31)
	me_sim.setup(me_def, "Black Wake", crew(8))
	var them_sim = ShipSim.new(32)
	them_sim.setup(them_def, "Red Wake", crew(14))
	var d = Duel.new(seed_v)
	d.setup(me_def, me_sim, them_def, them_sim)
	return {"duel": d, "me_def": me_def, "them_def": them_def}


func find_btn(s, id: String) -> Button:
	var node = s.get_node_or_null("%s_btn" % id.capitalize())
	if node is Button:
		return node
	return null


## Duck-typed stand-in for child B's extended duel (volley delays, grapple,
## boarding rounds, surrender, prize). The screen only needs the surface it
## calls through has_method(), so the new paths can be tested before the real
## module lands.
class StubDuel:
	var shots: Array = []
	var step_shots: Array = []
	var strikes: bool = false
	var grappled_flag: bool = false
	var take_calls: int = 0
	var grapple_calls: int = 0
	var board_rounds: int = 0
	var ended: String = ""
	var hull_them: float = 200.0

	func state() -> Dictionary:
		return {
			"range": 30.0,
			"me": {"name": "Stub Me", "hull": 400.0, "hull_max": 400.0, "sail": 1.0,
				"reload": 0.0, "reload_max": 4.0, "guns": 4, "morale": 1.0, "crew": 10, "crew_max": 10},
			"them": {"name": "Stub Them", "hull": hull_them, "hull_max": 200.0, "sail": 1.0,
				"reload": 0.0, "reload_max": 4.0, "guns": 4, "morale": 0.2, "crew": 8, "crew_max": 10},
			"ended": ended,
			"log": ["stub log line"]
		}

	func step(_dt: float) -> Dictionary:
		var out: Dictionary = {"shots": step_shots, "events": [], "ended": ended}
		step_shots = []
		return out

	func fire(side: String, kind: String = "round") -> Dictionary:
		var out: Array = []
		for i in range(4):
			out.append({"side": side, "kind": kind, "gun": i, "delay": 0.10 * float(i),
				"hits": 0, "damage": 0.0, "crit": false, "range": 30.0, "ball": {"arc": 20.0}})
		return {"ok": true, "shots": out, "hits": 0, "damage": 0.0}

	func can_board() -> bool:
		return true

	func board() -> Dictionary:
		return {"ok": true, "reason": "", "winner": ""}

	func cease() -> void:
		ended = "fled"

	func can_grapple() -> bool:
		return true

	func grapple() -> Dictionary:
		grapple_calls += 1
		grappled_flag = true
		return {"ok": true, "reason": ""}

	func grappled() -> bool:
		return grappled_flag

	func boarding_round(_dt: float) -> Dictionary:
		board_rounds += 1
		return {"active": true, "me": {"crew": 6, "strength": 1.4},
			"them": {"crew": 4, "strength": 0.8}, "winner": "",
			"casualties": {"me": 0, "them": 0}}

	func enemy_strikes() -> bool:
		return strikes

	func take_prize() -> Dictionary:
		take_calls += 1
		ended = "prize"
		return {"ok": true, "gold": 250.0, "goods": [], "crew_taken": [],
			"ship_def": "brig_a", "text": "prize"}

	func def_for(_side: String) -> Dictionary:
		return {"id": "stub", "tier": 4, "size": {"length": 30.0, "beam": 8.0, "masts": 3}}

	func range_m() -> float:
		return 30.0



# -------------------------------------------------------------------- run --

func _run() -> void:
	var s = Screen.new()
	root.add_child(s)
	await process_frame

	# ============ A. closed by default ============
	ok(not s.is_open(), "the screen starts closed")
	ok(not s.visible, "and is not drawn")
	var st0: Dictionary = s.state()
	ok(bool(st0["open"]) == false, "state().open is false")
	ok(st0.has("buttons") and (st0["buttons"] as Dictionary).has("X"),
		"the close button is published even while closed")

	# ============ B. no enemy ============
	s.open(null)
	await process_frame
	ok(s.is_open(), "open(null) opens the panel")
	var stn: Dictionary = s.state()
	ok(bool(stn["open"]), "state().open is true")
	var bn: Dictionary = stn["buttons"]
	ok(bn.has("X"), "the close button is there with no enemy")
	ok(not bn.has("FIRE"), "FIRE is hidden with no enemy")
	ok(not bn.has("CHAIN") and not bn.has("GRAPE") and not bn.has("BOARD") and not bn.has("CEASE"),
		"only the close control exists with no enemy", str(bn.keys()))
	var xr: Array = bn["X"]
	ok(xr.size() == 4, "a rect is [x, y, w, h]", str(xr))
	ok(float(xr[2]) >= MIN_TOUCH and float(xr[3]) >= MIN_TOUCH, "the close target is finger sized",
		"%.0fx%.0f" % [float(xr[2]), float(xr[3])])
	ok(xr[0] > 400.0 and xr[1] < 120.0, "the close button sits top-right",
		"%.0f,%.0f" % [float(xr[0]), float(xr[1])])
	s.tick(0.5)
	ok(not s.is_open() or s.duel == null, "ticking a null duel does not crash")
	s.press("fire")
	ok(true, "pressing FIRE with no enemy is safe")
	s.close()
	ok(not s.is_open(), "close() hides the panel")
	ok(not s.visible, "the layer is hidden after close()")

	# ============ C. open with a duel ============
	var b: Dictionary = build_duel()
	var d = b["duel"]
	s.open(d)
	await process_frame
	ok(s.is_open(), "open(duel) opens the panel")
	var st: Dictionary = s.state()
	ok(bool(st["open"]), "state().open tracks the panel")
	var btns: Dictionary = st["buttons"]
	for id in ["FIRE", "CHAIN", "GRAPE", "CEASE", "X"]:
		ok(btns.has(id), "the %s button is published" % id, str(btns.keys()))
	ok(not btns.has("BOARD"), "BOARD is hidden outside 25 m")

	var min_w: float = 1e9
	var min_h: float = 1e9
	for id in btns:
		var r: Array = btns[id]
		min_w = minf(min_w, float(r[2]))
		min_h = minf(min_h, float(r[3]))
	ok(min_w >= MIN_TOUCH, "every control is at least 48 px wide", "%.0f" % min_w)
	ok(min_h >= MIN_BTN_H, "every control is at least 56 px tall", "%.0f" % min_h)
	var sb: Array = btns["FIRE"]
	var sy: float = float(sb[1])
	var on_band: bool = sy > 400.0
	ok(on_band, "FIRE sits in the bottom band", "%.0f" % sy)

	# every published rect comes from the layout function too
	var lay: Dictionary = s._layout(Vector2(1280.0, 800.0))
	ok(lay.size() == 6, "the layout knows six controls", str(lay.size()))
	var lay_h: float = 1e9
	for id in lay:
		lay_h = minf(lay_h, (lay[id] as Rect2).size.y)
	ok(lay_h >= MIN_BTN_H, "the layout is never below 56 px tall", "%.0f" % lay_h)
	var small: Dictionary = s._layout(Vector2(700.0, 500.0))
	ok((small["fire"] as Rect2).size.x >= MIN_TOUCH, "narrow viewports keep finger-sized buttons",
		"%.0f" % (small["fire"] as Rect2).size.x)

	# ============ D. boarding button follows can_board ============
	ok(not d.can_board(), "200 m is out of boarding range")
	d.set_range_m(20.0)
	s.tick(0.05)
	await process_frame
	var stb: Dictionary = s.state()
	ok((stb["buttons"] as Dictionary).has("BOARD"), "BOARD appears at grappling range",
		str((stb["buttons"] as Dictionary).keys()))
	var br2: Array = (stb["buttons"] as Dictionary)["BOARD"]
	ok(float(br2[3]) >= MIN_BTN_H, "BOARD is still a finger target", "%.0f" % float(br2[3]))
	d.set_range_m(120.0)
	s.tick(0.05)
	await process_frame
	ok(not (s.state()["buttons"] as Dictionary).has("BOARD"), "BOARD hides again past 25 m")

	# ============ E. FIRE lands damage ============
	d.set_range_m(120.0)
	var hull0: float = float(d.state()["them"]["hull"])
	var fired: int = 0
	for i in range(24):
		if find_btn(s, "fire") != null:
			(find_btn(s, "fire") as Button).pressed.emit()
		fired += 1
		for k in range(4):
			s.tick(0.3)
	var hull1: float = float(d.state()["them"]["hull"])
	ok(hull1 < hull0, "FIRE brings the enemy hull down", "%.1f -> %.1f" % [hull0, hull1])
	ok(fired == 24, "the fire button kept emitting")

	# press() drives the same action
	var before: float = float(d.state()["them"]["hull"])
	d.set_range_m(60.0)
	s.press("grape")
	s.tick(0.3)
	ok(s.duel != null, "press() keeps the duel alive")

	# ============ F. the duel clock advances through tick() ============
	var t0: float = d.time()
	s.tick(0.5)
	ok(d.time() >= t0 + 0.49, "tick() advances the duel clock", "%.2f" % d.time())
	var closed_t: float = d.time()
	s.close()
	s.tick(1.0)
	ok(absf(d.time() - closed_t) < 0.001, "a closed screen leaves the duel alone")
	s.open(d)
	await process_frame
	ok(s.is_open(), "reopening works")

	# ============ G. visuals: geometry helpers ============
	var hull_pts: PackedVector2Array = s.hull_points(Vector2(400.0, 300.0), 300.0, 60.0, 1)
	ok(hull_pts.size() >= 16, "the hull outline is smooth enough", str(hull_pts.size()))
	var min_x: float = 1e9
	var max_x: float = -1e9
	var min_y: float = 1e9
	var max_y: float = -1e9
	for p in hull_pts:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
	ok(absf((max_x - min_x) - 282.0) < 3.0, "hull length follows the def length", "%.1f" % (max_x - min_x))
	ok(max_y - min_y > 40.0, "the hull has a real depth", "%.1f" % (max_y - min_y))
	var mirror: PackedVector2Array = s.hull_points(Vector2(400.0, 300.0), 300.0, 60.0, -1)
	ok(mirror[0].x > Vector2(400.0, 300.0).x, "the mirrored hull points the other way")
	var sail: PackedVector2Array = s.sail_points(Vector2(400.0, 200.0), 90.0, 40.0, 1)
	ok(sail.size() == 5, "a square sail is a five point shape", str(sail.size()))

	var gme: Dictionary = s._ship_geom("me")
	var gthem: Dictionary = s._ship_geom("them")
	ok(float(gme["L"]) > 0.0 and float(gthem["L"]) > 0.0, "both ships get a pixel size")
	ok(int(gthem["masts"]) == 3, "the enemy silhouette uses the def mast count", str(gthem["masts"]))
	ok(float(gthem["base_L"]) > float(gme["base_L"]), "the bigger def draws bigger", "%.0f vs %.0f" % [float(gthem["base_L"]), float(gme["base_L"])])
	ok(absf(float(gme["center"].x) - float(gthem["center"].x)) > 100.0, "the ships face each other from both sides")
	ok(float(gme["center"].x) < float(gthem["center"].x), "we are on the left, they are on the right")

	# ============ H. the log and the result banner ============
	ok(s._log_lines.size() <= 3, "the event log keeps three lines", str(s._log_lines.size()))
	var d2b: Dictionary = build_duel(999, 4000.0, 20.0)
	var d2 = d2b["duel"]
	d2.set_range_m(40.0)
	s.open(d2)
	await process_frame
	var ended: String = ""
	for i in range(30):
		s.press("fire")
		s.tick(0.4)
		ended = String(d2.state()["ended"])
		if ended != "":
			break
	ok(ended == "win", "sinking the enemy ends the duel on screen", ended)
	ok(String(s._result) == "win", "the screen remembers the result", String(s._result))
	ok(not bool(find_btn(s, "fire").disabled) or String(d2.state()["ended"]) != "",
		"FIRE is disabled once the duel is over")
	ok(bool(find_btn(s, "fire").disabled), "the FIRE button is greyed out when ended")

	# ============ I. CEASE and X close the panel ============
	var xbtn: Button = find_btn(s, "x")
	ok(xbtn != null, "the close button exists")
	xbtn.pressed.emit()
	ok(not s.is_open(), "X closes the panel")

	var d3b: Dictionary = build_duel(1234)
	var d3 = d3b["duel"]
	s.open(d3)
	await process_frame
	ok(s.is_open(), "open again")
	(find_btn(s, "cease") as Button).pressed.emit()
	ok(not s.is_open(), "CEASE closes the panel")
	ok(String(d3.state()["ended"]) == "fled", "CEASE breaks the action off", String(d3.state()["ended"]))

	# ============ J. null again ============
	s.open(null)
	await process_frame
	ok((s.state()["buttons"] as Dictionary).size() == 1, "with no enemy only X is published",
		str((s.state()["buttons"] as Dictionary).keys()))
	s.close()

	# ============ K. muzzle smoke ============
	# One puff per ball on the gunport line, with a flash on the first of a salvo.
	var d4b: Dictionary = build_duel(4242)
	var d4 = d4b["duel"]
	s.open(d4)
	await process_frame
	var gm2: Dictionary = s._ship_geom("me")
	var port_y: float = float(gm2["center"].y) - float(gm2["B"]) * 0.04
	s._shoot("round")
	ok(s._smoke.size() == s._fx.size(), "every ball gets a muzzle puff",
		"%d puffs / %d balls" % [s._smoke.size(), s._fx.size()])
	var on_ports: bool = true
	for sm in s._smoke:
		if absf(float(sm["pos"].y) - port_y) > 2.0:
			on_ports = false
	ok(on_ports, "the puffs sit on the gunport line, not above the deck")
	var any_flash: bool = false
	for sm2 in s._smoke:
		if bool(sm2["flash"]):
			any_flash = true
	ok(any_flash, "the first puff of a salvo carries the muzzle flash")
	for i in range(40):
		s._step_fx(0.25)
	ok(s._smoke.is_empty(), "smoke clears itself", str(s._smoke.size()))
	s.close()

	# ============ L. a four-gun volley is four effects, not one dot ============
	var d5b: Dictionary = build_duel(777)
	var d5 = d5b["duel"]
	s.open(d5)
	await process_frame
	s._shoot("round")
	var vs: Dictionary = s.state()
	ok(int(vs["ball_count"]) == 4, "a four-gun volley leaves four balls", str(vs["ball_count"]))
	ok(int(vs["fx_count"]) >= 4, "a volley spawns at least four effects", str(vs["fx_count"]))
	ok(int(vs["smoke_count"]) == 4, "every gun gets its own muzzle puff", str(vs["smoke_count"]))
	var flashes: int = 0
	for sm0 in s._smoke:
		if bool(sm0["flash"]):
			flashes += 1
	ok(flashes == 4, "every gunport carries a muzzle flash", str(flashes))
	ok((vs["fx"] as Array).size() == 4, "state() exposes the effect array", str((vs["fx"] as Array).size()))
	var ports: Dictionary = {}
	for f0 in s._fx:
		ports[int(round(float((f0["from"] as Vector2).x)))] = true
	ok(ports.size() >= 4, "the balls leave different gunports", str(ports.size()))
	var max_wait: float = 0.0
	var min_wait: float = 99.0
	for f1 in s._fx:
		max_wait = maxf(max_wait, float(f1["wait"]))
		min_wait = minf(min_wait, float(f1["wait"]))
	ok(max_wait > 0.05 and max_wait <= 0.43, "the volley is staggered inside 0.42 s", "%.3f" % max_wait)
	ok(min_wait < max_wait, "the guns do not all leave at once", "%.3f..%.3f" % [min_wait, max_wait])
	s._step_fx(0.02)
	var flying: int = 0
	for f2 in s._fx:
		if float(f2["wait"]) <= 0.0:
			flying += 1
	ok(flying >= 1 and flying < 4, "only the first gun is in the air after 20 ms", str(flying))
	s.close()

	# ============ M. a miss splashes, a hit splinters, chain punches holes ====
	s.open(d5)
	await process_frame
	var splashes_before: int = int(s.state()["splash_count"])
	s._spawn_fx({"side": "me", "gun": 0, "hits": 0, "damage": 0.0, "kind": "round", "ball": {"arc": 20.0}})
	ok(int(s.state()["ball_count"]) == 1, "a crafted miss is a single ball")
	for i in range(30):
		s._step_fx(0.05)
	ok(int(s.state()["splash_count"]) > splashes_before, "a miss raises a water column",
		str(s.state()["splash_count"]))
	ok(int(s.state()["splinter_count"]) == 0, "a miss does not splinter a hull",
		str(s.state()["splinter_count"]))
	ok(s._splash.size() > 0, "the splash is still on screen", str(s._splash.size()))
	if s._splash.size() > 0:
		var sp_pos: Vector2 = s._splash[0]["pos"]
		ok(absf(sp_pos.y - s._water_y(s._view_size())) < 14.0,
			"the splash sits on the waterline, not on the deck", "%.0f" % sp_pos.y)
	var splinters_before: int = int(s.state()["splinter_count"])
	s._spawn_fx({"side": "them", "gun": 2, "hits": 1, "damage": 11.0, "kind": "round", "ball": {"arc": 22.0}})
	for i2 in range(24):
		s._step_fx(0.06)
	ok(int(s.state()["splinter_count"]) > splinters_before, "a hit bursts splinters",
		str(s.state()["splinter_count"]))
	ok(s._pops.size() > 0, "a hit raises a damage number", str(s._pops.size()))
	s._spawn_fx({"side": "me", "gun": 1, "hits": 1, "damage": 4.0, "kind": "chain", "ball": {"arc": 18.0}})
	for i3 in range(24):
		s._step_fx(0.06)
	ok(int(s.state()["hole_count"]) >= 1, "chain shot punches a sail hole", str(s.state()["hole_count"]))
	for i4 in range(40):
		s._step_fx(0.2)
	ok(s._splash.is_empty() and s._splinter.is_empty(), "splashes and splinters clean themselves",
		"%d/%d" % [s._splash.size(), s._splinter.size()])
	s.close()

	# ============ N. GRAPPLE / TAKE with child B's surface ============
	var stub = StubDuel.new()
	s.open(stub)
	await process_frame
	var sbt: Dictionary = s.state()["buttons"]
	ok(sbt.has("GRAPPLE"), "GRAPPLE is published inside grappling range", str(sbt.keys()))
	ok(float(sbt["GRAPPLE"][2]) >= MIN_TOUCH and float(sbt["GRAPPLE"][3]) >= MIN_BTN_H,
		"GRAPPLE is a finger target", "%.0fx%.0f" % [float(sbt["GRAPPLE"][2]), float(sbt["GRAPPLE"][3])])
	ok(not sbt.has("TAKE"), "TAKE is hidden before the enemy strikes", str(sbt.keys()))
	var mw: float = 1e9
	var mh: float = 1e9
	for id4 in sbt:
		mw = minf(mw, float((sbt[id4] as Array)[2]))
		mh = minf(mh, float((sbt[id4] as Array)[3]))
	ok(mw >= MIN_TOUCH, "every published control is at least 48 px wide", "%.0f" % mw)
	ok(mh >= MIN_BTN_H, "every published control is at least 56 px tall", "%.0f" % mh)
	s.press("grapple")
	ok(stub.grapple_calls == 1, "GRAPPLE grapples the ships", str(stub.grapple_calls))
	ok(bool(s.state()["boarding"]), "the screen reports the boarding state")
	ok(int(s.state()["grapple_lines"]) >= 3, "three grapple lines span the gap",
		str(s.state()["grapple_lines"]))
	var crew_n: int = int(s.state()["crew_count"])
	ok(crew_n >= 5 and crew_n <= 9, "five to nine crew figures cross", str(crew_n))
	s.tick(0.3)
	ok(stub.board_rounds >= 1, "boarding rounds are driven by the screen clock", str(stub.board_rounds))
	ok(s._board_res.has("me"), "the melee marker has a strength report", str(s._board_res.keys()))
	ok(not (s.state()["buttons"] as Dictionary).has("GRAPPLE"), "GRAPPLE hides once the ships are locked")
	stub.strikes = true
	s._visible_buttons()
	ok((s.state()["buttons"] as Dictionary).has("TAKE"), "TAKE appears when the enemy strikes")
	var take_rect: Array = (s.state()["buttons"] as Dictionary)["TAKE"]
	ok(float(take_rect[2]) >= MIN_TOUCH and float(take_rect[3]) >= MIN_BTN_H,
		"TAKE is a finger target", "%.0fx%.0f" % [float(take_rect[2]), float(take_rect[3])])
	s.press("take")
	ok(stub.take_calls == 1, "TAKE hands the prize to the duel", str(stub.take_calls))
	ok(String(s._result) == "prize", "the screen shows the prize ending", String(s._result))
	ok(not (s.state()["buttons"] as Dictionary).has("TAKE"), "TAKE goes away once the prize is taken",
		str((s.state()["buttons"] as Dictionary).keys()))
	ok(int(s._pops.size()) > 0, "the haul floats up as gold", str(s._pops.size()))
	s.close()

	# ============ O. the duel's own delay survives, sinking animates ============
	var stub2 = StubDuel.new()
	s.open(stub2)
	await process_frame
	for i5 in range(4):
		stub2.step_shots.append({"side": "me", "gun": i5, "delay": 0.42 * float(i5) / 3.0,
			"hits": 0, "damage": 0.0})
	s.tick(0.05)
	ok(int(s.state()["ball_count"]) == 4, "a ticked volley spawns every shot",
		str(s.state()["ball_count"]))
	ok(absf(float(s._fx[3]["wait"]) - 0.42) < 0.01, "the duel's 0.42 s stagger is kept",
		"%.3f" % float(s._fx[3]["wait"]))
	ok(float(s._fx[0]["wait"]) <= 0.06, "the first gun fires at once", "%.3f" % float(s._fx[0]["wait"]))
	s.close()

	var stub3 = StubDuel.new()
	stub3.hull_them = 0.0
	s.open(stub3)
	await process_frame
	ok(bool(s.state()["sinking_them"]), "a zero hull starts the sinking animation")
	var sink0: float = float(s._sink["them"])
	s.tick(0.5)
	ok(float(s._sink["them"]) > sink0, "the sinking clock advances",
		"%.2f -> %.2f" % [sink0, float(s._sink["them"])])
	ok(not bool(s.state()["sinking_me"]), "our own hull is still afloat")
	s.close()

	# ============ P. layout: extra buttons, null duel, clean state ============
	var ex: Dictionary = s._extra_layout(Vector2(1280.0, 800.0))
	ok(ex.size() == 2, "the extra layout knows GRAPPLE and TAKE", str(ex.keys()))
	var exn: Dictionary = s._extra_layout(Vector2(700.0, 500.0))
	ok((exn["grapple"] as Rect2).size.x >= MIN_TOUCH and (exn["grapple"] as Rect2).size.y >= MIN_BTN_H,
		"narrow viewports keep the extra buttons finger sized",
		"%.0fx%.0f" % [(exn["grapple"] as Rect2).size.x, (exn["grapple"] as Rect2).size.y])
	var band: Dictionary = s._layout(Vector2(1280.0, 800.0))
	ok((ex["grapple"] as Rect2).position.x > (band["cease"] as Rect2).position.x,
		"the extra buttons sit right of the action band")
	s.open(null)
	await process_frame
	ok(int(s.state()["fx_count"]) == 0, "reopening with no enemy clears the effects",
		str(s.state()["fx_count"]))
	ok(int(s.state()["grapple_lines"]) == 0, "no grapple lines without a duel")
	ok(not bool(s.state()["boarding"]), "no boarding state without a duel")
	s.press("grapple")
	s.press("take")
	ok(true, "pressing GRAPPLE and TAKE with no enemy is safe")
	s.tick(0.2)
	ok(s.is_open(), "the null panel stays open")
	s.close()

	# ============ Q. the composition (wave 7b) ============
	# Two waterlines, an offset diagonal, a hazed far ship and perspective
	# water. Everything is published, so the frame is checkable without pixels.
	var d6b: Dictionary = build_duel(31337)
	var d6 = d6b["duel"]
	s.open(d6)
	await process_frame
	# The game and the offline rig run at 1280x800; a headless viewport is
	# square, so pin the canvas to the game's size before reading the numbers.
	var old7: Vector2 = s.root.size
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	var vw: float = s._view_size().x
	var vh: float = s._view_size().y
	var lay7: Dictionary = s.layout()
	var me7: Dictionary = lay7["me"]
	var th7: Dictionary = lay7["them"]
	ok(absf(float(me7["x"]) - 0.26 * vw) <= 4.0, "we hold the 0.26 W anchor", "%.1f" % float(me7["x"]))
	ok(absf(float(th7["x"]) - 0.77 * vw) <= 4.0, "she holds the 0.77 W anchor", "%.1f" % float(th7["x"]))
	ok(absf(float(me7["y"]) - 0.79 * vh) <= 4.0, "our waterline is the low one at 0.79 H", "%.1f" % float(me7["y"]))
	ok(absf(float(th7["y"]) - 0.58 * vh) <= 4.0, "her waterline is the high one at 0.58 H", "%.1f" % float(th7["y"]))
	ok(float(me7["y"]) - float(th7["y"]) > 0.10 * vh, "two waterlines: ours is 0.21 H below hers",
		"%.0f" % (float(me7["y"]) - float(th7["y"])))
	ok(absf(float(me7["scale"]) - 1.20) < 0.001, "our depth scale is 1.20", "%.2f" % float(me7["scale"]))
	ok(absf(float(th7["scale"]) - 0.86) < 0.001, "her depth scale is 0.86", "%.2f" % float(th7["scale"]))
	ok(float(me7["scale"]) / float(th7["scale"]) >= 1.3, "we are at least 1.3x her scale",
		"%.3f" % (float(me7["scale"]) / float(th7["scale"])))
	ok(float(me7["hull_w"]) > float(th7["hull_w"]), "the near hull draws longer than the far one",
		"%.0f vs %.0f" % [float(me7["hull_w"]), float(th7["hull_w"])])
	var diag7: float = float(lay7["diag_deg"])
	ok(diag7 >= 15.0 and diag7 <= 25.0, "the composition diagonal sits in 15..25 deg", "%.2f" % diag7)
	ok(absf(float(lay7["horizon"]) - float(th7["y"])) <= 1.0, "the horizon sits on her waterline",
		"%.1f" % float(lay7["horizon"]))
	ok(float(lay7["haze_mix_them"]) >= 0.18 and float(lay7["haze_mix_them"]) <= 0.24,
		"her haze mix is 18..24 %", "%.2f" % float(lay7["haze_mix_them"]))
	ok(float(lay7["haze_mix_me"]) == 0.0, "our haze mix is 0 (full contrast)",
		"%.2f" % float(lay7["haze_mix_me"]))
	var st7: Dictionary = s.state()
	ok(st7.has("layout") and (st7["layout"] is Dictionary), "state() publishes layout")
	ok(st7.has("draw_order") and (st7["draw_order"] is Array), "state() publishes draw_order")
	var gme7: Dictionary = s._ship_geom("me")
	var gth7: Dictionary = s._ship_geom("them")
	ok(absf(float(gme7["L"]) - float(me7["hull_w"])) < 0.01,
		"the published hull_w is the drawn hull length", "%.1f" % float(gme7["L"]))
	ok(absf(float(gme7["waterline"].x) - float(me7["x"])) < 0.01,
		"the drawn waterline anchor is the published one", "%.1f" % float(gme7["waterline"].x))
	var recomputed7: float = rad_to_deg(atan2(
		(float(me7["y"]) + 0.56 * float(gme7["B"])) - (float(th7["y"]) - 0.32 * float(gth7["B"])),
		float(th7["x"]) - float(me7["x"])))
	ok(absf(recomputed7 - diag7) < 0.01, "diag_deg follows from the published layout", "%.2f" % recomputed7)
	# painter's algorithm: the far ship is drawn first, we over her
	var order7: Array = st7["draw_order"]
	ok(order7.size() == 2 and String(order7[0]) == "them" and String(order7[1]) == "me",
		"the enemy is drawn before us", str(order7))
	var layers7: Array = st7["layers"]
	ok(layers7.find("them") >= 0 and layers7.find("them") < layers7.find("me"),
		"the painter stack runs far ship then near ship", str(layers7))
	# the haze is really applied to her colours and not to ours
	s._haze = 0.21
	var hz_col: Color = s._col(Color(0.21, 0.12, 0.11), 1.0)
	s._haze = 0.0
	ok(hz_col.r > 0.21 and hz_col.r < 0.70, "her hull colour is mixed toward the haze", "%.3f" % hz_col.r)
	ok(s._col(Color(0.26, 0.18, 0.11), 1.0).r < 0.27, "our hull colour is untouched",
		"%.3f" % s._col(Color(0.26, 0.18, 0.11), 1.0).r)
	# nothing leaves the frame, and her hull never crosses ours
	var frames7: Array = [Vector2(1280.0, 800.0), Vector2(700.0, 500.0)]
	for f7 in frames7:
		var fsz: Vector2 = f7
		var fme: Dictionary = s._geom_for(fsz, "me")
		var fth: Dictionary = s._geom_for(fsz, "them")
		var rme: Rect2 = s._ship_rect(fme)
		var rth: Rect2 = s._ship_rect(fth)
		var frame7 := Rect2(Vector2.ZERO, fsz)
		var tag: String = "%dx%d" % [int(fsz.x), int(fsz.y)]
		ok(frame7.encloses(rme), "our hull and rig stay inside the frame at " + tag,
			"%.0f..%.0f x %.0f..%.0f" % [rme.position.x, rme.end.x, rme.position.y, rme.end.y])
		ok(frame7.encloses(rth), "her hull and rig stay inside the frame at " + tag,
			"%.0f..%.0f x %.0f..%.0f" % [rth.position.x, rth.end.x, rth.position.y, rth.end.y])
		ok(not rme.intersects(rth), "her hull never crosses ours at " + tag)
		ok(float(fme["waterline"].y) > float(fth["waterline"].y), "our waterline stays below hers at " + tag)
	# perspective water: packed at the horizon, wide at the bottom edge
	var rows7: Array = s._water_rows(Vector2(1280.0, 800.0))
	var hy7: float = s._horizon(Vector2(1280.0, 800.0))
	var band7: float = 800.0 - hy7
	var bottom_n: int = 0
	var horizon_n: int = 0
	var in_band: bool = true
	for r7 in rows7:
		var ry: float = float(r7["y"])
		if ry >= 800.0 - 0.20 * band7:
			bottom_n += 1
		if ry <= hy7 + 0.25 * band7:
			horizon_n += 1
		if ry < hy7 - 0.5 or ry > 800.5:
			in_band = false
	ok(rows7.size() >= 20, "the sea carries a full set of swell rows", str(rows7.size()))
	ok(bottom_n >= 2, "at least two rows sit near the bottom edge", str(bottom_n))
	ok(horizon_n >= 5, "at least five rows are packed at the horizon", str(horizon_n))
	ok(in_band, "every row stays inside the sea band")
	var gaps7: Array = []
	for i7 in range(1, rows7.size()):
		gaps7.append(float(rows7[i7]["y"]) - float(rows7[i7 - 1]["y"]))
	var mono7: bool = true
	for i8 in range(1, gaps7.size()):
		if float(gaps7[i8]) < float(gaps7[i8 - 1]) - 0.001:
			mono7 = false
	ok(mono7, "row spacing widens toward the viewer (dense at the horizon)",
		"%.1f..%.1f" % [float(gaps7[0]), float(gaps7[gaps7.size() - 1])])
	ok(float(rows7[rows7.size() - 1]["h"]) > float(rows7[0]["h"]) * 2.0,
		"near rows are thicker than horizon rows",
		"%.1f vs %.1f" % [float(rows7[rows7.size() - 1]["h"]), float(rows7[0]["h"])])
	ok(float(rows7[rows7.size() - 1]["dash"]) > float(rows7[0]["dash"]),
		"near rows are longer than horizon rows")
	var rows7b: Array = s._water_rows(Vector2(1280.0, 800.0))
	ok(float(rows7b[7]["y"]) == float(rows7[7]["y"]), "the row curve is deterministic")
	# sky: gradient, three cloud bands, a sun with a five-ring glow
	var spec7: Dictionary = s._sky_spec(Vector2(1280.0, 800.0))
	ok((spec7["clouds"] as Array).size() == 3, "three cloud bands", str((spec7["clouds"] as Array).size()))
	ok((spec7["rings"] as Array).size() == 5, "the sun carries a five-ring glow",
		str((spec7["rings"] as Array).size()))
	ok(float(spec7["sun"].y) < s._horizon(Vector2(1280.0, 800.0)), "the sun sits above the horizon",
		"%.0f" % float(spec7["sun"].y))
	# depth dressing: shadow, reflection, foam, splash layers, smoke drift
	ok(absf(s._shadow_len("me", gme7) - 1.15 * float(gme7["L"])) < 0.01,
		"our shadow is 1.15 hull lengths long", "%.0f" % s._shadow_len("me", gme7))
	ok(s._shadow_len("them", gth7) < float(gth7["L"]), "her shadow is shorter than her hull",
		"%.0f vs %.0f" % [s._shadow_len("them", gth7), float(gth7["L"])])
	ok(s._shadow_off("them", gth7) < s._shadow_off("me", gme7), "her shadow offset is the shorter one",
		"%.1f vs %.1f" % [s._shadow_off("them", gth7), s._shadow_off("me", gme7)])
	ok(absf(s._foam_scale("them") - 0.7) < 0.001, "her foam and wake are 0.7x", "%.2f" % s._foam_scale("them"))
	ok(absf(s._foam_scale("me") - 1.0) < 0.001, "our foam collar is full size")
	ok(absf(float(Screen.REFLECT_ALPHA) - 0.35) < 0.0001, "the reflection is 35 % alpha",
		"%.2f" % float(Screen.REFLECT_ALPHA))
	ok(int(Screen.REFLECT_COPIES) == 3, "the reflection is blurred by three copies", str(Screen.REFLECT_COPIES))
	ok(int(Screen.SPLASH_LAYERS) == 3, "a splash is three layers: core, outer, foam ring",
		str(Screen.SPLASH_LAYERS))
	var drift7: Vector2 = s._smoke_drift()
	ok(drift7.y < 0.0 and drift7.x != 0.0, "smoke drifts up and up-wind", str(drift7))
	# the palette clamp: parse the draw code and check every colour literal
	var src7: String = FileAccess.get_file_as_string("res://scripts/ui/combat_screen.gd")
	ok(src7.length() > 20000, "the screen source is readable for the palette scan", str(src7.length()))
	var re7 := RegEx.new()
	re7.compile("Color\\(([^()]*)\\)")
	var hits7: Array = re7.search_all(src7)
	var chans7: int = 0
	var bad7: String = ""
	for m7 in hits7:
		var parts7: PackedStringArray = String((m7 as RegExMatch).get_string(1)).split(",")
		for ci in range(mini(3, parts7.size())):
			var tok7: String = parts7[ci].strip_edges()
			if not tok7.is_valid_float():
				continue
			chans7 += 1
			var v7: float = tok7.to_float()
			if v7 < 0.055 or v7 > 0.945:
				bad7 = String((m7 as RegExMatch).get_string(0))
	ok(chans7 >= 120, "the palette scan reads every colour channel", str(chans7))
	ok(bad7 == "", "no colour literal is crushed to black or blown to white (6..94 %)", bad7)
	ok(not src7.contains("Color(0, 0, 0)") and not src7.contains("Color(1, 1, 1)"),
		"no literal pure black and no literal pure white")
	ok(s._col(Color(0.0, 0.0, 0.0), 1.0).r >= 0.059, "a black fill is clamped at draw time",
		"%.2f" % s._col(Color(0.0, 0.0, 0.0), 1.0).r)
	ok(s._col(Color(1.0, 1.0, 1.0), 1.0).b <= 0.941, "a white fill is clamped at draw time",
		"%.2f" % s._col(Color(1.0, 1.0, 1.0), 1.0).b)
	# and the whole thing recomputes when the canvas changes
	s.root.size = Vector2(700.0, 500.0)
	s._relayout()
	var lay700: Dictionary = s.layout()
	ok(absf(float(lay700["me"]["x"]) - 0.26 * 700.0) <= 4.0, "the anchors follow a resize to 700x500",
		"%.1f" % float(lay700["me"]["x"]))
	ok(absf(float(lay700["them"]["y"]) - 0.58 * 500.0) <= 4.0, "the waterlines follow the resize",
		"%.1f" % float(lay700["them"]["y"]))
	ok(float(lay700["me"]["hull_w"]) < float(me7["hull_w"]), "the near hull shrinks with the canvas",
		"%.0f" % float(lay700["me"]["hull_w"]))
	# the diagonal holds its range across the sizes the game actually runs at
	var diags: Array = []
	for sz7 in [Vector2(1280.0, 800.0), Vector2(700.0, 500.0), Vector2(1920.0, 1080.0),
			Vector2(1024.0, 768.0)]:
		var lz: Dictionary = s.layout_at(sz7)
		var dz: float = float(lz["diag_deg"])
		diags.append("%.1f" % dz)
		ok(dz >= 15.0 and dz <= 25.0, "diagonal stays 15..25 deg at %dx%d" % [int((sz7 as Vector2).x),
			int((sz7 as Vector2).y)], "%.2f" % dz)
	ok(diags.size() == 4, "the sweep covered four canvas sizes", str(diags))
	s.root.size = old7
	s._relayout()
	var lay_back: Dictionary = s.layout()
	ok(absf(float(lay_back["me"]["x"]) - 0.26 * 1280.0) <= 4.0, "and returns when the canvas grows back",
		"%.1f" % float(lay_back["me"]["x"]))
	# the fit guard: a big hull on a small canvas shrinks rather than running off
	var stubF = StubDuel.new()
	s.open(stubF)
	await process_frame
	var tiny7: Array = [Vector2(420.0, 300.0), Vector2(700.0, 500.0)]
	for f9 in tiny7:
		var fs9: Vector2 = f9
		var r9: Rect2 = s._ship_rect(s._geom_for(fs9, "me"))
		ok(Rect2(Vector2.ZERO, fs9).encloses(r9), "a 30 m hull stays inside a %dx%d canvas" % [int(fs9.x), int(fs9.y)],
			"%.0f..%.0f x %.0f..%.0f" % [r9.position.x, r9.end.x, r9.position.y, r9.end.y])
	s.close()

	# ============ R. ballistics: a real screen-space parabola (wave 8) =====
	# The shot used to be a flat line from the gunport to a fixed y. Now every
	# ball is a parabola whose apex and flight time come off the range in
	# metres, and its far end is a real point on the target's hull (a hit) or
	# on HER waterline (a miss).
	var d7b: Dictionary = build_duel(20260101)
	var d7 = d7b["duel"]
	s.open(d7)
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	d7.set_range_m(200.0)
	s._shoot("round")
	ok(s._fx.size() == 4, "R1 a four-gun volley leaves four balls", str(s._fx.size()))
	var tr: Dictionary = s.state()["traj"]
	ok(tr.has("arc_h") and tr.has("flight_s") and tr.has("dashes"),
		"R2 state() publishes arc_h, flight_s and dashes", str(tr.keys()))
	ok(absf(float(tr["arc_h"]) - 44.0) < 0.01, "R3 a 200 m shot lifts its apex 44 px",
		"%.2f" % float(tr["arc_h"]))
	ok(absf(float(tr["flight_s"]) - 200.0 / 220.0) < 0.01, "R4 and flies for 0.909 s",
		"%.3f" % float(tr["flight_s"]))
	ok(int(tr["dashes"]) >= 6, "R5 the trail carries at least six dashes", str(tr["dashes"]))
	ok(is_equal_approx(s.arc_height_for(10.0), 18.0), "R6 the apex never drops below 18 px",
		"%.1f" % s.arc_height_for(10.0))
	ok(is_equal_approx(s.arc_height_for(4000.0), 90.0), "R7 and never rises above 90 px",
		"%.1f" % s.arc_height_for(4000.0))
	ok(is_equal_approx(s.arc_height_for(300.0), 66.0), "R8 300 m lifts 66 px (0.22 * d)",
		"%.1f" % s.arc_height_for(300.0))
	ok(s.arc_height_for(300.0) > s.arc_height_for(100.0) and s.arc_height_for(100.0) > s.arc_height_for(50.0),
		"R9 the apex grows with distance", "%.0f > %.0f > %.0f" % [s.arc_height_for(300.0), s.arc_height_for(100.0), s.arc_height_for(50.0)])
	ok(is_equal_approx(s.flight_time_for(10.0), 0.45) and is_equal_approx(s.flight_time_for(100000.0), 1.5),
		"R10 flight is clamped to 0.45..1.5 s",
		"%.2f..%.2f" % [s.flight_time_for(10.0), s.flight_time_for(100000.0)])
	ok(is_equal_approx(s.flight_time_for(220.0), 1.0), "R11 220 m flies for exactly one second",
		"%.3f" % s.flight_time_for(220.0))
	ok(s.flight_time_for(330.0) > s.flight_time_for(110.0), "R12 the flight grows with distance",
		"%.2f > %.2f" % [s.flight_time_for(330.0), s.flight_time_for(110.0)])
	var f0: Dictionary = s._fx[0]
	var from0: Vector2 = f0["from"]
	var to0: Vector2 = f0["to"]
	var mid0: Vector2 = from0.lerp(to0, 0.5)
	var apex0: Vector2 = s.ball_at(f0, 0.5)
	ok(absf(apex0.x - mid0.x) < 0.001, "R13 the apex keeps the chord's x", "%.3f" % (apex0.x - mid0.x))
	ok(absf((mid0.y - apex0.y) - float(f0["arc"])) < 0.001,
		"R14 the apex is exactly `arc` px above the chord", "%.2f" % (mid0.y - apex0.y))
	ok(float(f0["arc"]) >= 18.0 and float(f0["arc"]) <= 90.0, "R15 the drawn arc sits in 18..90 px",
		"%.1f" % float(f0["arc"]))
	ok(apex0.y < mid0.y - 10.0,
		"R16 the ball leaves the straight line", "%.0f vs %.0f" % [apex0.y, mid0.y])
	var max_err: float = 0.0
	for k in range(11):
		var tt: float = float(k) / 10.0
		var expect: Vector2 = from0.lerp(to0, tt) + Vector2(0.0, -4.0 * float(f0["arc"]) * tt * (1.0 - tt))
		max_err = maxf(max_err, s.ball_at(f0, tt).distance_to(expect))
	ok(max_err < 0.001, "R17 eleven samples sit on the analytic parabola", "%.4f px" % max_err)
	ok(absf(float(f0["dur"]) - float(tr["flight_s"])) < 0.001,
		"R18 the ball's flight is state()['traj'].flight_s", "%.3f" % float(f0["dur"]))
	var trail: Array = s.trail_points(f0, 0.8)
	ok(trail.size() == int(Screen.TRAIL_DASHES) and trail.size() >= 6,
		"R19 the trail carries 8 dashes", str(trail.size()))
	var tr0: Dictionary = trail[0]
	var trN: Dictionary = trail[trail.size() - 1]
	ok(float(tr0["alpha"]) > float(trN["alpha"]) and float(trN["alpha"]) > 0.05,
		"R20 the dashes fade with age but stay visible", "%.2f..%.2f" % [float(tr0["alpha"]), float(trN["alpha"])])
	ok(float(tr0["alpha"]) <= 0.60, "R21 a dash is never brighter than the ball", "%.2f" % float(tr0["alpha"]))
	var near_dash: Vector2 = tr0["pos"]
	var dash_gap: float = near_dash.distance_to(s.ball_at(f0, 0.8))
	ok(dash_gap < 0.12 * from0.distance_to(to0),
		"R22 the nearest dash sits just behind the ball", "%.1f of %.0f px" % [dash_gap, from0.distance_to(to0)])
	var trail_on: bool = true
	var dash_above: int = 0
	for di in range(trail.size()):
		var p0: Vector2 = (trail[di] as Dictionary)["pos"]
		var u0: float = 0.8 - minf(0.8, 0.55) * float(di + 1) / float(trail.size())
		if s.ball_at(f0, u0).distance_to(p0) > 0.01:
			trail_on = false
		# and the trail rides the arc, not the chord
		var frac0: float = clampf((p0.x - from0.x) / maxf(to0.x - from0.x, 0.001), 0.0, 1.0)
		var chord0: Vector2 = from0.lerp(to0, frac0)
		if p0.y < chord0.y - 1.0:
			dash_above += 1
	ok(trail_on, "R23 every dash lies on the same parabola", str(trail.size()))
	ok(dash_above >= 6, "R24 at least six dashes ride above the chord", str(dash_above))
	var layR: Dictionary = s.state()["layout"]
	ok(layR.has("gunport_me") and layR.has("gunport_them") and layR.has("impact_them"),
		"R25 layout publishes both gunports and impact_them", str(layR.keys()))
	var gpR: Dictionary = layR["gunport_me"]
	var gptR: Dictionary = layR["gunport_them"]
	ok(float(gptR["y"]) < float(gpR["y"]), "R26 her gunport is the high one, ours the low one",
		"%.0f vs %.0f" % [float(gptR["y"]), float(gpR["y"])])
	ok(absf(float(gpR["y"]) - float(s._muzzle("me").y)) < 0.01,
		"R27 the published gunport is the muzzle line", "%.1f" % float(gpR["y"]))
	ok(absf(from0.y - float(gpR["y"])) < 0.01, "R28 the ball leaves exactly on the gunport line",
		"%.1f" % from0.y)
	var gun_l: float = float(s._ship_geom("me")["L"])
	ok(absf(from0.x - float(gpR["x"])) <= 0.4 * gun_l, "R29 and from a gunport along her deck",
		"%.0f px of %.0f" % [absf(from0.x - float(gpR["x"])), gun_l])
	var hr: Array = (layR["them"] as Dictionary)["hull_rect"]
	var hull_r := Rect2(float(hr[0]), float(hr[1]), float(hr[2]), float(hr[3]))
	var impR: Dictionary = layR["impact_them"]
	ok(hull_r.has_point(Vector2(float(impR["x"]), float(impR["y"]))),
		"R30 the published impact point is inside her hull rect",
		"%.0f,%.0f in %.0f..%.0f x %.0f..%.0f" % [float(impR["x"]), float(impR["y"]),
			hull_r.position.x, hull_r.end.x, hull_r.position.y, hull_r.end.y])
	var inside_all: bool = true
	for gi in range(9):
		var pg: Vector2 = s._impact_point("them", {"gun": gi, "ball": {"to": Vector2(120.0, 5.0)}})
		if not hull_r.has_point(pg):
			inside_all = false
	ok(inside_all, "R31 every gun aims inside her hull rect", str(inside_all))
	var imp_h: Vector2 = s._impact_point("them", {"gun": 0, "ball": {"to": Vector2(120.0, 0.0)}})
	var imp_v: Vector2 = s._impact_point("them", {"gun": 0, "ball": {"to": Vector2(120.0, 9.0)}})
	ok(absf(imp_h.y - imp_v.y) > 0.5 and imp_h.y > imp_v.y,
		"R32 the impact height follows the shot's aim, not a fixed y",
		"%.1f vs %.1f" % [imp_h.y, imp_v.y])
	s._spawn_fx({"side": "me", "gun": 3, "hits": 1, "damage": 7.0, "kind": "round",
		"range": 260.0, "ball": {"to": Vector2(260.0, 5.0)}})
	var fh: Dictionary = s._fx[s._fx.size() - 1]
	ok(hull_r.has_point(fh["to"]), "R33 a hit ends inside the target hull")
	ok(is_equal_approx(float(fh["arc"]), 57.2), "R34 its arc is 0.22 * 260 = 57.2 px",
		"%.2f" % float(fh["arc"]))
	ok(absf(float(fh["dur"]) - 260.0 / 220.0) < 0.001, "R35 with a 1.18 s flight",
		"%.3f" % float(fh["dur"]))
	s._spawn_fx({"side": "me", "gun": 4, "hits": 0, "damage": 0.0, "kind": "round",
		"range": 120.0, "ball": {"to": Vector2(120.0, 3.0)}})
	var fm: Dictionary = s._fx[s._fx.size() - 1]
	var her_wl: float = float(s._waterline("them", s._view_size())) + 6.0
	var our_wl: float = float(s._waterline("me", s._view_size()))
	ok(absf(float(fm["to"].y) - her_wl) < 0.01, "R36 a miss ends on HER waterline",
		"%.1f vs %.1f" % [float(fm["to"].y), her_wl])
	ok(float(fm["to"].y) < our_wl - 80.0, "R37 never on our own waterline for a far miss",
		"%.1f vs %.1f" % [float(fm["to"].y), our_wl])
	ok(float(fm["to"].x) > float(fh["to"].x), "R38 the miss lands past the impact, out over the water",
		"%.0f > %.0f" % [float(fm["to"].x), float(fh["to"].x)])
	ok(float(fm["to"].x) > hull_r.end.x, "R39 the miss comes down beyond her hull, in open water",
		"%.0f > %.0f" % [float(fm["to"].x), hull_r.end.x])
	var guard: int = 0
	while guard < 200 and not bool(fm["done"]):
		s._step_fx(0.05)
		guard += 1
	ok(bool(fm["done"]), "R40 the ball reaches the end of its arc", str(guard))
	var at_end: bool = false
	for spx in s._splash:
		if (spx["pos"] as Vector2).distance_to(fm["to"]) < 0.01:
			at_end = true
	ok(at_end and s._splash.size() > 0, "R41 the splash is drawn at the parabola's far end",
		str(s._splash.size()))
	s.close()

	# ============ S. the combat log gets its own plate (wave 8) =============
	# Three lines on a dark rounded plate, bottom-left, 16 px above the FIRE
	# row, 14 px text with a shadow, never touching a control.
	s.open(d7)
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	s._log_lines = ["Oldest: the plate lifts the log off the water.",
		"Middle: sixteen pixels clear of the button row.",
		"Newest: three lines, alpha one point oh."]
	var stS: Dictionary = s.state()
	var lr: Array = stS["log_rect"]
	ok(lr.size() == 4, "S1 state() publishes log_rect as [x, y, w, h]", str(lr))
	var lrect := Rect2(float(lr[0]), float(lr[1]), float(lr[2]), float(lr[3]))
	ok(lrect.size.x > 100.0 and lrect.size.y > 20.0, "S2 the plate is a real panel",
		"%.0fx%.0f" % [lrect.size.x, lrect.size.y])
	ok(float(stS["log_plate_alpha"]) >= 0.72, "S3 the plate is at least 0.72 alpha",
		"%.2f" % float(stS["log_plate_alpha"]))
	var lsb: StyleBoxFlat = s._log_style()
	ok(lsb.bg_color.a >= 0.72, "S4 the drawn panel carries that alpha", "%.2f" % lsb.bg_color.a)
	ok(lsb.border_width_top == 1 and lsb.border_width_left == 1, "S5 a hairline 1 px border",
		"%d" % lsb.border_width_top)
	ok(lsb.corner_radius_top_left >= 8 and lsb.corner_radius_bottom_right >= 8,
		"S6 the corners are rounded", "%d" % lsb.corner_radius_top_left)
	ok(int(stS["log_font_px"]) == 14, "S7 the log text is 14 px", str(stS["log_font_px"]))
	ok(absf(float(Screen.LOG_SHADOW_PX) - 2.0) < 0.001, "S8 and carries a 2 px shadow",
		"%.1f" % float(Screen.LOG_SHADOW_PX))
	var longest_w: float = 0.0
	for line_s in s._log_lines:
		longest_w = maxf(longest_w, s._font.get_string_size(String(line_s), HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	ok(lrect.size.x >= longest_w + 2.0 * float(Screen.LOG_PAD_X) - 0.5,
		"S9 the plate is sized to the longest line", "%.0f >= %.0f" % [lrect.size.x, longest_w])
	var fire_r: Array = (stS["buttons"] as Dictionary)["FIRE"]
	ok(absf(lrect.end.y - (float(fire_r[1]) - float(Screen.LOG_GAP_ABOVE_BTNS))) < 0.01,
		"S10 the plate sits 16 px above the FIRE row",
		"%.1f -> %.1f" % [lrect.end.y, float(fire_r[1])])
	var touch: String = ""
	for id_s in (stS["buttons"] as Dictionary):
		var br_a: Array = (stS["buttons"] as Dictionary)[id_s]
		var brr := Rect2(float(br_a[0]), float(br_a[1]), float(br_a[2]), float(br_a[3]))
		if lrect.intersects(brr):
			touch = String(id_s)
	ok(touch == "", "S11 the plate intersects no button rect", touch)
	ok(Rect2(Vector2.ZERO, s._view_size()).encloses(lrect), "S12 the plate is inside the viewport",
		"%.0f..%.0f x %.0f..%.0f" % [lrect.position.x, lrect.end.x, lrect.position.y, lrect.end.y])
	var rows: Array = stS["log_rows"]
	ok(rows.size() == 3, "S13 exactly three rows are drawn", str(rows.size()))
	ok(String((rows[0] as Dictionary)["text"]) == String(s._log_lines[2]),
		"S14 the newest line is on top")
	ok(String((rows[2] as Dictionary)["text"]) == String(s._log_lines[0]),
		"S15 the oldest line is last")
	ok(absf(float((rows[0] as Dictionary)["alpha"]) - 1.0) < 0.001
		and absf(float((rows[1] as Dictionary)["alpha"]) - 0.8) < 0.001
		and absf(float((rows[2] as Dictionary)["alpha"]) - 0.6) < 0.001,
		"S16 the alpha runs 1.0 / 0.8 / 0.6 by age",
		"%.1f/%.1f/%.1f" % [float((rows[0] as Dictionary)["alpha"]),
			float((rows[1] as Dictionary)["alpha"]), float((rows[2] as Dictionary)["alpha"])])
	var stacked: bool = true
	for ri in range(1, rows.size()):
		if float((rows[ri] as Dictionary)["y"]) <= float((rows[ri - 1] as Dictionary)["y"]):
			stacked = false
	ok(stacked, "S17 the rows stack downward", str(rows.size()))
	var first_y: float = float((rows[0] as Dictionary)["y"])
	ok(first_y > lrect.position.y and float((rows[2] as Dictionary)["y"]) < lrect.end.y,
		"S18 every row baseline sits inside the plate",
		"%.0f..%.0f in %.0f..%.0f" % [first_y, float((rows[2] as Dictionary)["y"]),
			lrect.position.y, lrect.end.y])
	s._log_lines = ["a", "b", "c", "d", "e"]
	ok(s.log_rows().size() == 3, "S19 the plate never draws more than three rows",
		str(s.log_rows().size()))
	s._log_lines = ["Oldest: the plate lifts the log off the water.",
		"Middle: sixteen pixels clear of the button row.",
		"Newest: three lines, alpha one point oh."]
	for fS in [Vector2(700.0, 500.0), Vector2(1920.0, 1080.0), Vector2(1024.0, 768.0)]:
		var szS: Vector2 = fS
		var lrs: Rect2 = s.log_rect_at(szS)
		var clear_of: bool = true
		var ctl: Dictionary = s._extra_layout(szS)
		for idS2 in ctl:
			if lrs.intersects(ctl[idS2]):
				clear_of = false
		var bandS: Dictionary = s._layout(szS)
		for idS3 in bandS:
			if lrs.intersects(bandS[idS3]):
				clear_of = false
		ok(clear_of, "S20 the plate clears every control at %dx%d" % [int(szS.x), int(szS.y)],
			"%.0f..%.0f x %.0f..%.0f" % [lrs.position.x, lrs.end.x, lrs.position.y, lrs.end.y])
		ok(Rect2(Vector2.ZERO, szS).encloses(lrs),
			"S21 the plate stays inside a %dx%d viewport" % [int(szS.x), int(szS.y)])
	s.close()

	# ============ T. wave 9 §1 — hull and sail volume ============
	# Three vertical light zones per hull, sail craft that scallops when the
	# cloth is gone, masts with a light edge and elliptical tops, and the warm
	# bounce a burning ship throws back onto its own hull.
	var w1b: Dictionary = build_duel(20260101)
	var w1d = w1b["duel"]
	s.open(w1d)
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	var w1st: Dictionary = s.state()
	ok(w1st.has("lighting") and (w1st["lighting"] is Dictionary), "T1 state() publishes the lighting block")
	var w1lig: Dictionary = w1st["lighting"]
	var w1hz: Dictionary = (w1lig["me"] as Dictionary)["hull"]
	var w1cols: Array = w1hz["colors"]
	ok(int(w1hz["zones"]) == 3 and w1cols.size() == 3, "T2 a hull is filled from three zone colours",
		str(w1cols.size()))
	var w1up: Color = w1cols[0]
	var w1mid: Color = w1cols[1]
	var w1lo: Color = w1cols[2]
	ok(w1up.r > w1mid.r and w1mid.r > w1lo.r,
		"T3 the sunlit strake is lightest, the underside darkest",
		"%.3f / %.3f / %.3f" % [w1up.r, w1mid.r, w1lo.r])
	ok(absf((w1up.r - w1mid.r) - 0.12 * (1.0 - w1mid.r)) < 0.002,
		"T4 the upper strake is exactly 12 % lighter", "%.4f" % (w1up.r - w1mid.r))
	ok(absf((w1mid.r - w1lo.r) - 0.22 * w1mid.r) < 0.002,
		"T5 the underside is exactly 22 % darker toward the water", "%.4f" % (w1mid.r - w1lo.r))
	ok(w1up.is_equal_approx(s._zone_color(Screen.C_HULL_ME.lightened(0.12), "me")),
		"T6 the published upper fill is the draw code's own function")
	var w1thz: Dictionary = (w1lig["them"] as Dictionary)["hull"]
	var w1tcols: Array = w1thz["colors"]
	ok(w1tcols.size() == 3 and w1tcols[0].r > w1tcols[2].r, "T7 the enemy hull has the same three zones")
	ok(w1tcols[1].r > w1mid.r, "T8 her zones sit back in the haze", "%.3f vs %.3f" % [w1tcols[1].r, w1mid.r])
	var w1zp: Array = s.hull_zone_polys(300.0, 60.0, 1)
	ok(w1zp.size() == 3, "T9 the hull is cut into three zone polygons", str(w1zp.size()))
	var w1ok: bool = true
	for w1p in w1zp:
		var w1pp: PackedVector2Array = w1p
		var w1miny: float = 1e9
		var w1maxy: float = -1e9
		var w1minx: float = 1e9
		var w1maxx: float = -1e9
		for w1q in w1pp:
			w1miny = minf(w1miny, w1q.y)
			w1maxy = maxf(w1maxy, w1q.y)
			w1minx = minf(w1minx, w1q.x)
			w1maxx = maxf(w1maxx, w1q.x)
		if w1pp.size() < 20 or (w1maxy - w1miny) < 1.0:
			w1ok = false
		# the hull spans -0.44..0.50 L and -0.35 B..0.56 B: nothing may leave it
		if w1minx < -133.0 or w1maxx > 151.0 or w1miny < -22.0 or w1maxy > 34.0:
			w1ok = false
	ok(w1ok, "T10 each zone is a real strip inside the hull outline")
	# every sample of the silhouette is cut sheer -> boundary -> boundary -> keel
	var w1stack: bool = true
	var w1zu: PackedVector2Array = w1zp[0]
	var w1zm: PackedVector2Array = w1zp[1]
	var w1zl: PackedVector2Array = w1zp[2]
	for w1j in range(11):
		if w1zu[w1j].y > w1zm[w1j].y + 0.01 or w1zm[21 - w1j].y > w1zl[21 - w1j].y + 0.01:
			w1stack = false
	ok(w1stack, "T11 upper sits on mid, mid sits on the underside",
		"%.1f / %.1f / %.1f" % [w1zu[10].y, w1zm[10].y, w1zl[10].y])
	var w1fire: Dictionary = s.hull_zone_spec("me")
	ok(not bool(w1fire["bounce_on"]) and float(w1fire["bounce_alpha"]) == 0.0,
		"T12 a hull at rest throws no bounce light")
	w1d.me_sim.ship["fire"] = 12.0
	var w1hot: Dictionary = s.hull_zone_spec("me")
	ok(bool(w1hot["bounce_on"]), "T13 a burning hull lights itself")
	ok(absf(float(w1hot["bounce_alpha"]) - 0.35) < 0.001, "T14 the bounce tops out at 0.35 alpha",
		"%.3f" % float(w1hot["bounce_alpha"]))
	w1d.me_sim.ship["fire"] = 3.0
	var w1warm: Dictionary = s.hull_zone_spec("me")
	ok(float(w1warm["bounce_alpha"]) >= 0.10 and float(w1warm["bounce_alpha"]) < 0.35,
		"T15 the bounce runs 0.10..0.35 with fire", "%.3f" % float(w1warm["bounce_alpha"]))
	w1d.me_sim.ship["fire"] = 1.0
	ok(float(s.hull_zone_spec("me")["bounce_alpha"]) < float(w1warm["bounce_alpha"]),
		"T16 less fire, less bounce")
	w1d.me_sim.ship["fire"] = 0.0
	var w1sail: Dictionary = s.sail_spec("me", Screen.C_SAIL)
	ok(bool(w1sail["highlight"]) and not bool(w1sail["scallop"]),
		"T17 a full sail carries the belly highlight")
	var w1base: Color = w1sail["base"]
	var w1hi: Color = w1sail["highlight_color"]
	ok(absf((w1hi.r - w1base.r) - 0.18 * (1.0 - w1base.r)) < 0.002,
		"T18 the belly is 18 % lighter than the cloth", "%.4f" % (w1hi.r - w1base.r))
	var w1lobe: Color = w1sail["lobe_color"]
	ok(bool(w1sail["reef"]) and absf(float(w1sail["edge_px"]) - 1.0) < 0.001,
		"T19 the sail carries a reef band and a 1 px sunward edge")
	ok(w1lobe.r < w1base.r, "T20 and a trailing shadow lobe on the lee edge")
	var w1f5: PackedVector2Array = s.sail_fill_points(Vector2.ZERO, 100.0, 40.0, 1, 1.0, false)
	var w1f2: PackedVector2Array = s.sail_fill_points(Vector2.ZERO, 100.0, 40.0, 1, 0.2, false)
	ok(w1f5.size() == 5 and w1f5[3].y > w1f2[3].y,
		"T21 a full sail bellies out past a half-set one",
		"%.2f vs %.2f" % [w1f5[3].y, w1f2[3].y])
	var w1sc: PackedVector2Array = s.sail_fill_points(Vector2.ZERO, 100.0, 40.0, 1, 0.2, true)
	ok(w1sc.size() >= 9 and w1sc[w1sc.size() - 1].y < 40.0,
		"T22 a spent sail is cut into scallops, not a belly", str(w1sc.size()))
	w1d.them_sim.ship["sail_hp"] = 0.2
	var w1low: Dictionary = s.sail_spec("them", Screen.C_SAIL)
	ok(not bool(w1low["highlight"]) and bool(w1low["scallop"]),
		"T23 below 0.35 the sail scallops and loses the highlight")
	ok(float(w1low["billow"]) < 0.4, "T24 and hangs limp", "%.3f" % float(w1low["billow"]))
	w1d.them_sim.ship["sail_hp"] = 0.35
	ok(bool(s.sail_spec("them", Screen.C_SAIL)["highlight"]), "T25 at 0.35 the highlight is back")
	w1d.them_sim.ship["sail_hp"] = 0.34
	ok(not bool(s.sail_spec("them", Screen.C_SAIL)["highlight"]), "T26 at 0.34 it is gone again")
	w1d.them_sim.ship["sail_hp"] = 1.0
	ok(float(s.sail_spec("them", Screen.C_SAIL)["sail_fill"]) == 1.0,
		"T27 the cloth is read from ship.sail")
	var w1ms: Dictionary = w1lig["mast"]
	ok(absf(float(w1ms["dark_px"]) - 2.0) < 0.001 and absf(float(w1ms["light_px"]) - 1.0) < 0.001,
		"T28 a mast is a 2 px dark line with a 1 px light edge")
	ok(String(w1ms["top"]) == "ellipse", "T29 the fighting tops are ellipses")
	var w1el: PackedVector2Array = s._ellipse_points(Vector2.ZERO, 10.0, 4.0, 12)
	ok(w1el.size() == 12 and absf(w1el[0].x - 10.0) < 0.01, "T30 an ellipse is a real perimeter",
		str(w1el.size()))
	var w1src: String = FileAccess.get_file_as_string("res://scripts/ui/combat_screen.gd")
	# wave 14: the hull is no longer painted by this file. The ship art moved
	# to battle_ships.gd (silhouette + palette + draw order) and the old
	# hand-rolled hull / mast painters are gone, so these two assertions pin
	# the wiring instead of the deleted function names.
	ok(w1src.contains("const BattleShips = preload(\"res://scripts/ui/battle_ships.gd\")")
		and w1src.contains("BattleShips.draw(c, sil, C_HAZE") and w1src.contains("_bs_sil(side, g)"),
		"T31 the ship is drawn by battle_ships.gd (silhouette + palette + draw order)")
	ok(w1src.contains("BattleShips.silhouette(cls, l_px")
		and w1src.contains("func _bs_class_for(side: String)")
		and not w1src.contains("func _draw_hull_local")
		and not w1src.contains("func _draw_masts_local"),
		"T32 and the screen's own hull / sail / mast painters are gone")

	# ============ T. wave 9 §2 — the smoke bank and the muzzle star =========
	var w2b: Dictionary = build_duel(909)
	var w2d = w2b["duel"]
	s.open(w2d)
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	s._shoot("round")
	var w2st: Dictionary = s.state()
	ok(int(w2st["smoke_count"]) == 4 and int(w2st["smoke_circles"]) >= 12,
		"T33 a four-gun salvo spawns at least twelve smoke circles",
		"%d circles / %d puffs" % [int(w2st["smoke_circles"]), int(w2st["smoke_count"])])
	ok(int(Screen.SMOKE_CIRCLES) == 3 and is_equal_approx(float(Screen.SMOKE_R0), 6.0)
		and is_equal_approx(float(Screen.SMOKE_R1), 26.0), "T34 a puff is three circles, 6 -> 26 px")
	var w2puff: Dictionary = s._smoke[0]
	ok(s.smoke_circles(w2puff).size() == 3, "T35 one puff is three overlapping circles")
	var w2cc: Array = s.smoke_circles(w2puff)
	var w2kinds: Array = []
	for w2c in w2cc:
		w2kinds.append(String((w2c as Dictionary)["kind"]))
	ok(w2kinds == ["core", "mid", "outer"], "T36 core, mid, thin outer", str(w2kinds))
	ok(float((w2cc[2] as Dictionary)["r"]) > float((w2cc[1] as Dictionary)["r"])
		and float((w2cc[1] as Dictionary)["r"]) > float((w2cc[0] as Dictionary)["r"]),
		"T37 the three circles are nested core, mid and wide outer")
	ok(absf(float(w2puff["life"]) - 1.1) < 0.001, "T38 a puff lives 1.1 s", "%.3f" % float(w2puff["life"]))
	ok((w2puff["drift"] as Vector2).is_equal_approx(Vector2(-13.0, -34.0)),
		"T39 every puff drifts on the wind (-13, -34)", str(w2puff["drift"]))
	ok(is_equal_approx(s.smoke_puff_radius(0.0), 6.0) and is_equal_approx(s.smoke_puff_radius(1.0), 26.0),
		"T40 a puff expands from 6 to 26 px")
	ok(s.smoke_puff_radius(0.2) < s.smoke_puff_radius(0.5)
		and s.smoke_puff_radius(0.5) < s.smoke_puff_radius(0.9), "T41 and its radius grows monotonically")
	var w2r0: float = float((s.smoke_circles(w2puff)[2] as Dictionary)["r"])
	var w2a0: float = float((s.smoke_circles(w2puff)[2] as Dictionary)["alpha"])
	s._step_fx(0.2)
	var w2r1: float = float((s.smoke_circles(w2puff)[2] as Dictionary)["r"])
	var w2a1: float = float((s.smoke_circles(w2puff)[2] as Dictionary)["alpha"])
	ok(w2r1 > w2r0 and w2a1 < w2a0, "T42 the live puff grows and thins",
		"r %.1f -> %.1f, a %.2f -> %.2f" % [w2r0, w2r1, w2a0, w2a1])
	var w2d2: Vector2 = (s.smoke_circles(w2puff)[0] as Dictionary)["pos"] - (w2puff["pos"] as Vector2)
	ok(w2d2.x < 0.0 and w2d2.y < 0.0 and absf(w2d2.x / w2d2.y - 13.0 / 34.0) < 0.02,
		"T43 the drift is exactly on the wind vector", str(w2d2))
	ok(is_equal_approx(s.smoke_puff_alpha(0.0), 0.55) and is_equal_approx(s.smoke_puff_alpha(1.0), 0.0),
		"T44 a puff fades 0.55 -> 0.0")
	ok(s.smoke_puff_alpha(0.25) > s.smoke_puff_alpha(0.5)
		and s.smoke_puff_alpha(0.5) > s.smoke_puff_alpha(0.8), "T45 the fade is monotonic")
	s._step_fx(0.1)
	ok(s.smoke_total_alpha() >= 1.2
		and absf(float(s.state()["smoke_alpha"]) - s.smoke_total_alpha()) < 0.001,
		"T46 the salvo's cloud alpha is at least 1.2", "%.2f" % s.smoke_total_alpha())
	var w2spec: Dictionary = s.muzzle_star_spec(12.0)
	var w2lay: Array = w2spec["layers"]
	ok(int(w2spec["frames"]) == 3 and w2lay.size() == 3,
		"T47 the muzzle flash is a three-frame, three-layer star")
	var w2c_core: Color = (w2lay[2] as Dictionary)["color"]
	var w2c_mid: Color = (w2lay[1] as Dictionary)["color"]
	var w2c_out: Color = (w2lay[0] as Dictionary)["color"]
	ok(String((w2lay[2] as Dictionary)["name"]) == "core" and w2c_core.b > w2c_mid.b and w2c_mid.b > w2c_out.b,
		"T48 white core, yellow mid, orange outer",
		"%.2f / %.2f / %.2f" % [w2c_core.b, w2c_mid.b, w2c_out.b])
	ok(s.muzzle_star_frame({"t": 0.0}) == 0 and s.muzzle_star_frame({"t": 0.05}) == 1
		and s.muzzle_star_frame({"t": 0.09}) == 2 and s.muzzle_star_frame({"t": 0.13}) == -1,
		"T49 the star burns frames 0, 1, 2 and then stops")
	var w2spec24: Dictionary = s.muzzle_star_spec(24.0)
	ok(float(w2spec24["scale"]) > float(w2spec["scale"])
		and float(((w2spec24["layers"] as Array)[0] as Dictionary)["radius"])
			> float((w2lay[0] as Dictionary)["radius"]),
		"T50 the star is scaled by the gun's caliber")
	ok(int(Screen.STAR_FRAMES) == 3 and is_equal_approx(float(Screen.STAR_STAGE_S) * 3.0, 0.12),
		"T51 three star frames at 0.04 s each", "%.3f" % (float(Screen.STAR_STAGE_S) * 3.0))
	ok(s.star_points(Vector2.ZERO, 10.0, 3.4, 4, 0.0).size() == 8,
		"T52 a muzzle star is an eight point polygon")
	ok(absf(float(s._smoke[0].get("caliber", 0.0)) - 12.0) < 0.001,
		"T53 the puff carries its gun's caliber", "%.1f" % float(s._smoke[0].get("caliber", 0.0)))
	for w2i in range(40):
		s._step_fx(0.1)
	ok(s._smoke.is_empty() and is_equal_approx(s.smoke_total_alpha(), 0.0),
		"T54 the smoke clears itself and its alpha reaches zero")

	# ============ T. wave 9 §2 — screen shake and the hit flash ============
	var w3b: Dictionary = build_duel(1618)
	var w3d = w3b["duel"]
	s.open(w3d)
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	ok(is_equal_approx(s.shake_for(0.0), 6.0) and is_equal_approx(s.shake_for(13.0), 6.0),
		"T55 a light hit shakes at least 6 px")
	ok(is_equal_approx(s.shake_for(100.0), 14.0) and is_equal_approx(s.shake_for(1000.0), 14.0),
		"T56 a heavy hit tops out at 14 px")
	ok(is_equal_approx(s.shake_for(20.0), 9.0) and is_equal_approx(s.shake_for(30.0), 13.5),
		"T57 shake_px = damage * 0.45 inside the clamp",
		"%.2f / %.2f" % [s.shake_for(20.0), s.shake_for(30.0)])
	ok(s.shake_for(14.0) < s.shake_for(20.0) and s.shake_for(20.0) < s.shake_for(30.0)
		and s.shake_for(30.0) < s.shake_for(40.0), "T58 and grows with damage until the clamp")
	var w3range: bool = true
	for w3dmg in [1.0, 5.0, 20.0, 50.0, 200.0]:
		var w3sv: float = s.shake_for(w3dmg)
		if w3sv < 6.0 or w3sv > 14.0:
			w3range = false
	ok(w3range, "T59 every shake sits in 6..14 px")
	s._spawn_fx({"side": "me", "gun": 0, "hits": 1, "damage": 20.0, "kind": "round",
		"range": 100.0, "ball": {"to": Vector2(0.0, 3.0)}})
	var w3f: Dictionary = s._fx[s._fx.size() - 1]
	var w3guard: int = 0
	while w3guard < 200 and not bool(w3f["done"]):
		s._step_fx(0.05)
		w3guard += 1
	var w3hit: Dictionary = s.state()
	ok(bool(w3f["done"]), "T60 the crafted hit lands", str(w3guard))
	ok(absf(float(w3hit["shake"]) - 9.0) < 0.01, "T61 the hit shakes the screen by clamp(dmg*0.45, 6, 14)",
		"%.2f" % float(w3hit["shake"]))
	ok(absf(float(w3hit["flash"]) - 0.35) < 0.001 and String(w3hit["flash_side"]) == "them",
		"T62 the struck hull flashes 0.35 white for this frame", str(w3hit["flash"]))
	ok(s.shake_offset().length() <= float(w3hit["shake"]) + 0.001 and s.shake_offset() != Vector2.ZERO,
		"T63 the world offset is inside the shake amplitude", str(s.shake_offset()))
	s._step_fx(0.05)
	ok(is_equal_approx(float(s.state()["flash"]), 0.0), "T64 the flash lasts exactly one frame")
	ok(float(s.state()["shake"]) < 9.0 and float(s.state()["shake"]) > 0.0,
		"T65 and the shake is already decaying", "%.2f" % float(s.state()["shake"]))
	for w3i in range(8):
		s._step_fx(0.05)
	ok(is_equal_approx(s.shake_value(), 0.0) and s.shake_offset() == Vector2.ZERO,
		"T66 the shake decays to zero inside 0.4 s")
	s._step_fx(0.05)
	s._spawn_fx({"side": "them", "gun": 1, "hits": 1, "damage": 40.0, "kind": "round",
		"range": 100.0, "ball": {"to": Vector2(0.0, 3.0)}})
	var w3f2: Dictionary = s._fx[s._fx.size() - 1]
	var w3g2: int = 0
	while w3g2 < 200 and not bool(w3f2["done"]):
		s._step_fx(0.05)
		w3g2 += 1
	var w3hit2: Dictionary = s.state()
	ok(is_equal_approx(float(w3hit2["shake"]), 14.0) and String(w3hit2["flash_side"]) == "me",
		"T67 a 40 damage hit on us shakes 14 and flashes our hull",
		"%.2f on %s" % [float(w3hit2["shake"]), String(w3hit2["flash_side"])])

	# ============ T. wave 9 §2 — the wreck: planks, foam, submersion ========
	var w4b: Dictionary = build_duel(2718)
	var w4d = w4b["duel"]
	w4d.them_sim.ship["hull"] = 0.0
	s.open(w4d)
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	s.tick(0.05)
	var w4st: Dictionary = s.state()
	ok(bool(w4st["sinking_them"]), "T68 the sink has started")
	var w4pc: int = int(w4st["plank_count"])
	ok(w4pc >= 12 and w4pc <= 18, "T69 a sinking throws 12..18 planks", str(w4pc))
	ok(w4pc == s._planks.size() and w4pc == s.plank_count_for(s._ship_geom("them")),
		"T70 the plank count is the published one", str(w4pc))
	ok((w4st["foam_bursts"] as Array).size() == 1, "T71 a foam burst goes up at the waterline")
	ok(is_equal_approx(float(Screen.SINK_TIME_S), 3.5)
		and is_equal_approx(float(Screen.SINK_SUBMERGE_BEAMS), 1.4),
		"T72 the hull submerges 1.4 x her beam over 3.5 s")
	var w4g: Dictionary = s._ship_geom("them")
	var w4target: float = 1.4 * float(w4g["B"])
	ok(float(w4st["submerge_px"]["them"]) < w4target * 0.05,
		"T73 she has barely gone down on the first frame", "%.2f" % float(w4st["submerge_px"]["them"]))
	var w4vy0: float = float((s._planks[0] as Dictionary)["vel"].y)
	var w4y0: float = float((s._planks[0] as Dictionary)["pos"].y)
	var w4pull: bool = true
	for w4pl in s._planks:
		if float(((w4pl as Dictionary)["vel"] as Vector2).y) > 0.0:
			w4pull = false
	ok(w4pull, "T74 the planks are thrown up off the deck")
	s._step_fx(0.2)
	ok(float((s._planks[0] as Dictionary)["vel"].y) > w4vy0, "T75 gravity pulls every plank down")
	var w4peak: float = -1e9
	for w4i in range(25):
		s._step_fx(0.05)
		for w4pl2 in s._planks:
			w4peak = maxf(w4peak, float(((w4pl2 as Dictionary)["pos"] as Vector2).y))
	ok(w4peak > w4y0 and s._planks.size() <= w4pc, "T76 the planks fall back past the deck",
		"%.0f -> %.0f" % [w4y0, w4peak])
	ok((s.state()["foam_bursts"] as Array).size() <= 1, "T77 the foam burst is emitted once")
	for w4i2 in range(70):
		s._step_fx(0.05)
	var w4end: Dictionary = s.state()
	ok(is_equal_approx(float(w4end["submerge_px"]["them"]), w4target),
		"T78 at 3.5 s she is down 1.4 x her beam",
		"%.2f vs %.2f" % [float(w4end["submerge_px"]["them"]), w4target])
	ok(is_equal_approx(float(s._sink["them"]), 3.5), "T79 the sinking clock stops at 3.5 s",
		"%.3f" % float(s._sink["them"]))
	ok(s._planks.is_empty() and s._foam_bursts.is_empty(), "T80 the wreck debris clears itself")
	ok(w4end.has("planks") and w4end.has("foam_bursts") and w4end.has("submerge_px"),
		"T81 the wreck is published in state()")

	# ============ T. wave 9 §3 — the log plate out of the near hull ========
	var w5b: Dictionary = build_duel(3141)
	var w5d = w5b["duel"]
	s.open(w5d)
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	s._log_lines = ["Oldest: the plate lifts the log off the water.",
		"Middle: sixteen pixels clear of the button row.",
		"Newest: three lines, alpha one point oh."]
	var w5st: Dictionary = s.state()
	var w5lr: Array = w5st["log_rect"]
	var w5r := Rect2(float(w5lr[0]), float(w5lr[1]), float(w5lr[2]), float(w5lr[3]))
	var w5hull: Rect2 = s._ship_rect(s._geom_for(Vector2(1280.0, 800.0), "me"))
	ok(not w5r.intersects(w5hull), "T82 the plate does not touch our hull at 1280x800",
		"%s vs hull %s" % [s._rect4(w5r), s._rect4(w5hull)])
	ok(w5hull.end.x < w5r.position.x, "T83 the plate moved right of the hull",
		"plate x %.1f, hull ends %.1f" % [w5r.position.x, w5hull.end.x])
	var w5old := Rect2(22.0, 621.0, 279.0, 71.0)
	var w5old_hull := Rect2(245.7, 545.6, 211.9, 109.5)
	ok(w5old.intersects(w5old_hull), "T84 the measured 34 px overlap was real",
		"%.1f px" % w5old.intersection(w5old_hull).size.y)
	ok(not w5r.intersects(w5old_hull), "T85 the new plate misses the measured hull rect too")
	var w5fire: Array = (w5st["buttons"] as Dictionary)["FIRE"]
	ok(absf(w5r.end.y - (float(w5fire[1]) - 16.0)) < 0.01,
		"T86 the plate keeps its 16 px gap to the button row",
		"%.1f -> %.1f" % [w5r.end.y, float(w5fire[1])])
	ok(Rect2(Vector2.ZERO, Vector2(1280.0, 800.0)).encloses(w5r), "T87 the plate is inside the viewport")
	ok(s.log_rows().size() == 3, "T88 the plate still draws three rows", str(s.log_rows().size()))
	var w5clr: Dictionary = w5st["log_clear"]
	ok(bool(w5clr["hull_clear"]) and bool(w5clr["controls_clear"]) and bool(w5clr["inside"]),
		"T89 and state() publishes the clearance report")
	ok(is_equal_approx(float(w5clr["gap"]), 16.0), "T90 the reported gap is 16 px",
		"%.2f" % float(w5clr["gap"]))
	for w5sz in [Vector2(1280.0, 800.0), Vector2(700.0, 500.0), Vector2(1920.0, 1080.0),
			Vector2(1024.0, 768.0)]:
		var w5s: Vector2 = w5sz
		var w5rr: Rect2 = s.log_rect_at(w5s)
		var w5hh: Rect2 = s._ship_rect(s._geom_for(w5s, "me"))
		var w5et: Rect2 = s._ship_rect(s._geom_for(w5s, "them"))
		var w5tag: String = "%dx%d" % [int(w5s.x), int(w5s.y)]
		ok(not w5rr.intersects(w5hh), "T91 the plate misses our hull at " + w5tag,
			"%s vs %s" % [s._rect4(w5rr), s._rect4(w5hh)])
		ok(not w5rr.intersects(w5et), "T92 and misses her hull at " + w5tag)
		ok(Rect2(Vector2.ZERO, w5s).encloses(w5rr), "T93 and stays inside a " + w5tag + " viewport")
		var w5band: Dictionary = s._layout(w5s)
		var w5ex: Dictionary = s._extra_layout(w5s)
		var w5hitc: String = ""
		for w5id in w5band:
			if w5rr.intersects(w5band[w5id]):
				w5hitc += String(w5id) + " "
		for w5id2 in w5ex:
			if w5rr.intersects(w5ex[w5id2]):
				w5hitc += String(w5id2) + " "
		ok(w5hitc == "", "T94 the plate clears every control at " + w5tag, w5hitc)
		ok(float((w5band["fire"] as Rect2).position.y) - w5rr.end.y >= 16.0 - 0.01,
			"T95 the gap to the button row is at least 16 px at " + w5tag,
			"%.1f" % (float((w5band["fire"] as Rect2).position.y) - w5rr.end.y))
	s._log_lines = ["one line"]
	var w5one: Rect2 = s.log_rect_at(Vector2(1280.0, 800.0))
	ok(not w5one.intersects(s._ship_rect(s._geom_for(Vector2(1280.0, 800.0), "me")))
		and Rect2(Vector2.ZERO, Vector2(1280.0, 800.0)).encloses(w5one),
		"T96 a one-row plate is clear too")
	ok(s.log_rect_at(Vector2(1280.0, 800.0)) == w5one, "T97 the plate is deterministic")
	# the measured defect itself: the live skiff's hull rect at 1280x800
	var w5sb: Dictionary = build_skiff_duel()
	s.open(w5sb["duel"])
	await process_frame
	s.root.size = Vector2(1280.0, 800.0)
	s._relayout()
	s._log_lines = ["Oldest: the plate lifts the log off the water.",
		"Middle: sixteen pixels clear of the button row.",
		"Newest: three lines, alpha one point oh."]
	var w5sk: Dictionary = s.state()
	var w5skl: Array = w5sk["log_rect"]
	var w5skr := Rect2(float(w5skl[0]), float(w5skl[1]), float(w5skl[2]), float(w5skl[3]))
	var w5skh: Rect2 = s._ship_rect(s._geom_for(Vector2(1280.0, 800.0), "me"))
	ok(absf(w5skh.size.x - 211.9) < 2.0 and absf(w5skh.size.y - 109.5) < 2.0,
		"T97b the measured hull rect is the live skiff's", str(s._rect4(w5skh)))
	ok(w5old.intersects(w5skh) and absf(w5old.intersection(w5skh).size.y - 34.0) < 2.0,
		"T97c the old [22, 621, 279, 71] plate overlapped it by 34 px",
		"%.1f px" % w5old.intersection(w5skh).size.y)
	ok(not w5skr.intersects(w5skh), "T97d the new plate clears the measured hull rect",
		"%s vs %s" % [s._rect4(w5skr), s._rect4(w5skh)])
	ok(w5skh.end.x + 16.0 <= w5skr.position.x + 0.01
		or w5skh.end.y + 16.0 <= w5skr.position.y + 0.01,
		"T97e and keeps 16 px of air off it",
		"hull ends %.1f, plate starts %.1f" % [w5skh.end.x, w5skr.position.x])
	ok(bool((w5sk["log_clear"] as Dictionary)["hull_clear"])
		and not w5skr.intersects(s._ship_rect(s._geom_for(Vector2(1280.0, 800.0), "them"))),
		"T97f the report agrees, and she is clear of it too")
	s._log_lines = ["Oldest: the plate lifts the log off the water.",
		"Middle: sixteen pixels clear of the button row.",
		"Newest: three lines, alpha one point oh."]

	# ============ T. wave 9 §4 — ghost bar, pips, range marker, columns ====
	ok(absf(s._hull_frac("them") - 1.0) < 0.001, "T98 the ghost starts level with the hull")
	s.duel.them_sim.ship["hull"] = float(s.duel.them_sim.ship["hull_max"]) - 50.0
	s.tick(0.05)
	var w6g0: float = s.ghost_frac("them")
	var w6hf: float = s._hull_frac("them")
	ok(w6g0 > w6hf + 0.1 and w6g0 <= 1.0, "T99 a hit leaves a ghost chunk on the bar",
		"%.3f over %.3f" % [w6g0, w6hf])
	ok(absf(float(s.state()["last_hit_frac"]["them"]) - 1.0) < 0.001,
		"T100 the tick marks where the hull was")
	ok(bool(s.state()["ghost_animating"]["them"]), "T101 the ghost is draining")
	s.tick(0.3)
	var w6g1: float = s.ghost_frac("them")
	ok(w6g1 < w6g0 and w6g1 > w6hf and absf(w6g1 - (1.0 - 0.25 * (0.35 / 0.6))) < 0.02,
		"T102 the chunk drains toward the hull", "%.3f" % w6g1)
	s.tick(0.4)
	ok(absf(s.ghost_frac("them") - s._hull_frac("them")) < 0.001,
		"T103 and has caught the hull after 0.6 s", "%.3f" % s.ghost_frac("them"))
	ok(not bool(s.state()["ghost_animating"]["them"]), "T104 the ghost settles")
	ok(is_equal_approx(float(s.state()["ghost_drain_s"]), 0.6), "T105 the drain is published as 0.6 s")
	ok(s.hull_label("them") == "75%" and s.hull_value("them") == "150/200",
		"T106 the bar carries numeric labels", "%s %s" % [s.hull_label("them"), s.hull_value("them")])
	var w6p0: Array = s.pips_from(4, 0.0, 4.0)
	var w6p75: Array = s.pips_from(4, 1.0, 4.0)
	var w6p80: Array = s.pips_from(4, 0.8, 4.0)
	var w6p100: Array = s.pips_from(4, 4.0, 4.0)
	var w6r0: int = 0
	for w6p in w6p0:
		if bool((w6p as Dictionary)["ready"]):
			w6r0 += 1
	var w6r75: int = 0
	for w6p in w6p75:
		if bool((w6p as Dictionary)["ready"]):
			w6r75 += 1
	var w6r100: int = 0
	for w6p in w6p100:
		if bool((w6p as Dictionary)["ready"]):
			w6r100 += 1
	ok(w6p0.size() == 4 and w6r0 == 4, "T107 four guns, four pips, all loaded")
	ok(w6r75 == 3 and not bool((w6p75[3] as Dictionary)["ready"]),
		"T108 at 75 % of the cycle three of four guns are ready", str(w6r75))
	ok(float((w6p80[3] as Dictionary)["sweep"]) > 0.0
		and float((w6p80[3] as Dictionary)["sweep"]) < 1.0, "T109 the gun still loading sweeps",
		"%.2f" % float((w6p80[3] as Dictionary)["sweep"]))
	ok(w6r100 == 0 and float((w6p100[0] as Dictionary)["sweep"]) == 0.0,
		"T110 nothing is ready on a full reload")
	ok((s.state()["pips"]["me"] as Array).size() == int(s.duel.state()["me"]["guns"]),
		"T111 state() publishes one pip per gun", str((s.state()["pips"]["me"] as Array).size()))
	var w6mk: Dictionary = s.range_marker(180.0)
	ok(String(w6mk["text"]) == "180 m" and bool(w6mk["marker"]), "T112 the marker carries the number",
		String(w6mk["text"]))
	ok(absf(float(w6mk["frac"]) - (180.0 - 25.0) / 375.0) < 0.0001,
		"T113 the marker sits at its range on the band")
	ok(is_equal_approx(s.range_frac(25.0), 0.0) and is_equal_approx(s.range_frac(400.0), 1.0),
		"T114 the band runs 25..400 m")
	ok(s.range_frac(60.0) < s.range_frac(120.0) and s.range_frac(120.0) < s.range_frac(240.0),
		"T115 the marker grows with the range")
	ok(int(w6mk["hatch_lines"]) >= 4 and bool(w6mk["hatched"])
		and float(w6mk["zone_from"]) == 25.0 and float(w6mk["zone_to"]) == 40.0,
		"T116 the boarding zone is hatched 25..40 m", str(w6mk["hatch_lines"]))
	ok(is_equal_approx(float(w6mk["zone_frac1"]) - float(w6mk["zone_frac0"]), 15.0 / 375.0),
		"T117 the hatched band is 15 m wide")
	ok(String((s.state()["range_marker"] as Dictionary)["text"])
		.contains("%d" % int(round(float(s.duel.state()["range"])))),
		"T118 state() publishes the marker for the live range")
	ok(w1src.contains("hatch_lines") and w1src.contains("RANGE %s"),
		"T119 the ribbon draws the hatch and the number")
	ok(s.state()["smoke_columns"] == 0, "T120 no column while the ship is not burning")
	s.duel.them_sim.ship["fire"] = 6.0
	s.tick(0.05)
	ok(s.state()["smoke_columns"] == 0, "T121 fire at 0.5 of full still draws no column")
	s.duel.them_sim.ship["fire"] = 7.5
	s.tick(0.05)
	ok(s.state()["smoke_columns"] == 1, "T122 fire above 0.6 lights the smoke column")
	ok(is_equal_approx(float((s._columns[0] as Dictionary)["life"]), 3.0)
		and is_equal_approx(float(s.state()["column_life"]), 3.0), "T123 the column lives 3 s")
	ok(int((s._columns[0] as Dictionary)["n"]) == 10, "T124 the column is ten rolling puffs")
	var w6col: Dictionary = (s._columns[0] as Dictionary).duplicate()
	w6col["t"] = 2.0
	var w6gp: Dictionary = s._ship_geom("them")
	var w6puffs: Array = s.column_puffs(w6col, w6gp)
	var w6ctr: Vector2 = w6gp["center"]
	ok(w6puffs.size() == 10
		and float(((w6puffs[0] as Dictionary)["pos"] as Vector2).y) < float(w6ctr.y) - float(w6gp["B"]),
		"T125 the column climbs off the hull")
	ok(float(((w6puffs[0] as Dictionary)["pos"] as Vector2).y)
		< float(((w6puffs[9] as Dictionary)["pos"] as Vector2).y),
		"T126 the young puffs lead, the old ones trail below")
	s.duel.them_sim.ship["fire"] = 12.0
	for w6i in range(57):
		s.duel.them_sim.ship["fire"] = 12.0
		s.tick(0.05)
	ok(int(s.state()["smoke_columns"]) == 1, "T127 the column is still up at 2.9 s")
	s.duel.them_sim.ship["fire"] = 0.0
	for w6i2 in range(4):
		s.tick(0.05)
	ok(int(s.state()["smoke_columns"]) == 0, "T128 and gone three seconds after it was lit")

	# ============ T. state surface and determinism =========================
	var w7st: Dictionary = s.state()
	var w7need: Array = ["shake", "flash", "flash_side", "smoke_circles", "smoke_alpha",
		"planks", "plank_count", "foam_bursts", "submerge_px", "lighting", "ghost",
		"ghost_drain_s", "ghost_animating", "last_hit_frac", "hull_label", "hull_value",
		"pips", "range_marker", "smoke_columns", "column_life", "log_clear"]
	var w7missing: String = ""
	for w7k in w7need:
		if not w7st.has(w7k):
			w7missing += String(w7k) + " "
	ok(w7missing == "", "T129 state() publishes every wave-9 key", w7missing)
	var w7b2: Dictionary = build_duel(4242)
	var w7s2 = Screen.new()
	root.add_child(w7s2)
	await process_frame
	w7s2.open(w7b2["duel"])
	await process_frame
	w7s2.root.size = Vector2(1280.0, 800.0)
	w7s2._relayout()
	w7s2._log_lines = ["Oldest: the plate lifts the log off the water.",
		"Middle: sixteen pixels clear of the button row.",
		"Newest: three lines, alpha one point oh."]
	var w7sa: Dictionary = w7s2.state()
	var w7sb: Dictionary = w7s2.state()
	ok(w7sa["shake"] == w7sb["shake"] and w7sa["flash"] == w7sb["flash"],
		"T130 two reads of one state agree")
	ok(w7sa["log_rect"] == w7sb["log_rect"] and w7sa["layout"] == w7sb["layout"],
		"T131 the plate and the layout are deterministic")
	ok(w7sa["lighting"] == w7sb["lighting"] and w7sa["pips"] == w7sb["pips"],
		"T132 the lighting and the pips are deterministic")
	ok(w7s2.log_rows() == w7s2.log_rows() and w7s2.log_rows().size() == 3,
		"T133 the three log rows repeat for equal state")
	ok(w7s2.hull_zone_polys(300.0, 60.0, 1) == w7s2.hull_zone_polys(300.0, 60.0, 1),
		"T134 the zone polygons are deterministic")
	ok(w7s2.log_rect_at(Vector2(700.0, 500.0)) == w7s2.log_rect_at(Vector2(700.0, 500.0)),
		"T135 and so is the plate at 700x500")
	ok(w7s2.column_puffs({"t": 0.5, "life": 3.0, "n": 10}, w7s2._ship_geom("them"))
		== w7s2.column_puffs({"t": 0.5, "life": 3.0, "n": 10}, w7s2._ship_geom("them")),
		"T136 the column puffs are deterministic")
	w7s2.close()
	root.remove_child(w7s2)
	w7s2.queue_free()

	# ============ W. wave 10: contour and line craft ==========================
	var w10sz := Vector2(1280.0, 800.0)
	var w10gm: Dictionary = s._geom_for(w10sz, "me")
	var w10gt: Dictionary = s._geom_for(w10sz, "them")
	var w10st: Dictionary = s.state()
	ok(w10st["strokes"] == {"hull": 2.5, "sail": 1.5, "mast": 1.0},
		"T137 state().strokes is the frozen table", str(w10st["strokes"]))
	ok(float(w10st["strokes"]["hull"]) == 2.5 and float(w10st["strokes"]["sail"]) == 1.5
		and float(w10st["strokes"]["mast"]) == 1.0,
		"T138 hull 2.5 px, sail 1.5 px, mast 1 px")
	ok(s.stroke_spec() == w10st["strokes"] and is_equal_approx(s.stroke_width("hull"), 2.5),
		"T139 stroke_spec() agrees with state() and with stroke_width()")
	ok(s.stroke_width("sail") == 1.5 and s.stroke_width("mast") == 1.0
		and s.stroke_width("nonsense") == 0.0, "T140 stroke_width() reads the table")
	var w10lc: float = s.color_lightness(s.hull_stroke_color())
	ok(w10lc >= 0.10 and w10lc <= 0.16, "T141 the hull stroke sits in lightness 0.10..0.16",
		"%.3f" % w10lc)
	var w10hcol: Color = s.hull_stroke_color()
	ok(w10hcol.r > w10hcol.g and w10hcol.g > w10hcol.b,
		"T142 the hull stroke is a warm brown (r > g > b)")
	var w10ls: float = s.color_lightness(s.sail_stroke_color())
	ok(w10ls > w10lc and w10ls < 0.5,
		"T143 the sail stroke is a shadowed canvas, lighter than the hull", "%.3f" % w10ls)
	ok(s.color_lightness(s.mast_stroke_color()) < 0.2,
		"T144 the mast stroke is dark line work", "%.3f" % s.color_lightness(s.mast_stroke_color()))
	# contours follow the polygon, not a box
	var w10hp: PackedVector2Array = s.hull_points(Vector2.ZERO, float(w10gm["L"]),
		float(w10gm["B"]), int(w10gm["facing"]))
	var w10ho: PackedVector2Array = s.hull_outline(w10gm)
	var w10hs: PackedVector2Array = s.hull_stroke_path(w10gm)
	ok(w10ho.size() == w10hp.size() and w10ho == w10hp,
		"T145 the hull contour path is the hull polygon, point for point", "%d" % w10ho.size())
	ok(w10hs.size() == w10hp.size() + 1 and w10hs[0] == w10hs[w10hs.size() - 1],
		"T146 the closed hull stroke path repeats its first point", "%d" % w10hs.size())
	var w10ys: Dictionary = {}
	for w10p in w10ho:
		w10ys[int(round(w10p.y))] = true
	ok(w10ys.size() >= 8, "T147 the contour walks the sheer and keel, not four box corners",
		"%d y values" % w10ys.size())
	# sail contour
	var w10top := Vector2(120.0, 240.0)
	var w10fill: PackedVector2Array = s.sail_fill_points(w10top, 80.0, 40.0, 1, 0.7, false)
	var w10so: PackedVector2Array = s.sail_outline(w10top, 80.0, 40.0, 1, 0.7, false)
	var w10ss: PackedVector2Array = s.sail_stroke_path(w10top, 80.0, 40.0, 1, 0.7, false)
	ok(w10so.size() == w10fill.size() and w10so == w10fill,
		"T148 the sail contour is the filled sail polygon", "%d" % w10so.size())
	ok(w10ss.size() == w10fill.size() + 1 and w10ss[0] == w10ss[w10ss.size() - 1],
		"T149 the closed sail stroke path repeats its first point")
	var w10scallop: PackedVector2Array = s.sail_fill_points(w10top, 80.0, 40.0, 1, 0.2, true)
	ok(s.sail_outline(w10top, 80.0, 40.0, 1, 0.2, true).size() == w10scallop.size(),
		"T150 a scalloped sail carries the scalloped contour", "%d" % w10scallop.size())
	ok(w10fill.size() >= 5 and w10so[3].y > w10so[2].y and w10so[3].y > w10so[4].y,
		"T151 the sail contour dips at the belly instead of closing a box")
	# sail seams
	ok(s.sail_seam_count() >= 3 and s.sail_seam_count() <= 5 and s.sail_seam_count() == 4,
		"T152 four seams per sail sit inside the stated 3..5", str(s.sail_seam_count()))
	var w10seam: PackedVector2Array = s.sail_seam_points(w10top, 80.0, 40.0, 1, 0.9, false, 1)
	ok(w10seam.size() == 9 and w10seam[0].y < w10seam[4].y and w10seam[4].y < w10seam[8].y,
		"T153 every seam runs from the head to the foot of the cloth", "%d" % w10seam.size())
	ok(absf(w10seam[4].x - (w10seam[0].x + w10seam[8].x) * 0.5) > 0.5,
		"T154 the seam bows toward the belly instead of running straight",
		"%.2f" % absf(w10seam[4].x - (w10seam[0].x + w10seam[8].x) * 0.5))
	var w10mx: float = -1e9
	for k10 in range(s.sail_seam_count()):
		var w10sk: PackedVector2Array = s.sail_seam_points(w10top, 80.0, 40.0, -1, 0.9, false, k10)
		w10mx = maxf(w10mx, w10sk[4].x - (w10sk[0].x + w10sk[8].x) * 0.5)
	ok(w10mx < 0.0, "T155 mirrored seams bow the other way, still inside the cloth",
		"%.2f" % w10mx)
	ok(is_equal_approx(float(w10st["craft"]["sail_seam_alpha"]), 0.25),
		"T156 the seams are drawn at alpha 0.25")
	var w10rope: Dictionary = s.sail_bolt_rope(w10top, 80.0, 40.0, 1, 0.9, false)
	ok((w10rope["foot"] as PackedVector2Array).size() == 3
		and (w10rope["leech"] as PackedVector2Array).size() == 3,
		"T157 the bolt-rope runs around the foot and the lee edge")
	ok(is_equal_approx(float(w10st["craft"]["bolt_rope_px"]), 1.0)
		and s.color_lightness(Screen.C_BOLT_ROPE) < s.color_lightness(Screen.C_SAIL),
		"T158 the bolt-rope is 1 px and darker than the cloth")
	# hull planking
	var w10pl: Array = s.hull_plank_lines(float(w10gm["L"]), float(w10gm["B"]), int(w10gm["facing"]))
	ok(w10pl.size() >= 4 and w10pl.size() <= 7 and w10pl.size() == 5,
		"T159 five plank seams sit inside the stated 4..7", str(w10pl.size()))
	ok(s.plank_count() == 5 and int(w10st["craft"]["plank_seams"]) == 5
		and is_equal_approx(float(w10st["craft"]["plank_alpha"]), 0.18),
		"T160 plank_count() and state() agree, alpha 0.18")
	var w10fr: Array = s.plank_fractions(5)
	var w10gaps: Array = []
	for i10 in range(w10fr.size() - 1):
		w10gaps.append(float(w10fr[i10 + 1]) - float(w10fr[i10]))
	var w10shrinks: bool = true
	for i11 in range(1, w10gaps.size()):
		if float(w10gaps[i11]) >= float(w10gaps[i11 - 1]):
			w10shrinks = false
	ok(w10shrinks, "T161 the plank spacing shrinks toward the keel", str(w10gaps))
	var w10p0: PackedVector2Array = w10pl[0]
	var w10ends: float = (w10p0[0].y + w10p0[w10p0.size() - 1].y) * 0.5
	ok(w10p0.size() == 7 and w10p0[3].y > w10ends,
		"T162 each plank follows the sheer curve down to the keel", "%d" % w10p0.size())
	# waterline
	var w10wlm: Dictionary = s.waterline_spec("me", w10gm)
	var w10wlt: Dictionary = s.waterline_spec("them", w10gt)
	ok(is_equal_approx(float(w10wlm["px"]), 2.0) and is_equal_approx(float(w10wlt["px"]), 2.0),
		"T163 the waterline is a crisp 2 px stroke at both hulls")
	ok(is_equal_approx(float(w10st["craft"]["waterline_px"]), 2.0),
		"T164 state() publishes the 2 px waterline")
	ok((w10wlm["points"] as PackedVector2Array).size() == 7
		and (w10wlt["points"] as PackedVector2Array).size() == 7,
		"T165 both waterlines are drawn from their own hull's path")
	ok(is_equal_approx(float((w10wlm["points"] as PackedVector2Array)[0].y), float(w10gm["B"]) * 0.14),
		"T166 the waterline sits on the hull's waterline (0.14 B)",
		"%.2f" % float((w10wlm["points"] as PackedVector2Array)[0].y))
	ok(s.waterline_path(300.0, 60.0, 1) == s.waterline_path(300.0, 60.0, 1),
		"T167 the waterline path is deterministic")
	# foam collar
	var w10fom: Array = s.foam_collar_segments("me", w10gm)
	var w10fot: Array = s.foam_collar_segments("them", w10gt)
	var w10thm: float = float((w10fom[0] as Dictionary)["thickness"])
	var w10tht: float = float((w10fot[0] as Dictionary)["thickness"])
	ok(w10thm >= 3.0 and w10thm <= 5.0 and w10tht >= 3.0 and w10tht <= 5.0,
		"T168 the foam collar is 3..5 px thick on both hulls", "%.1f/%.1f" % [w10thm, w10tht])
	ok(w10fom.size() >= 2 and w10fot.size() >= 2, "T169 the collar is broken, not one bar",
		str(w10fom.size()))
	var w10fp: PackedVector2Array = (w10fom[0] as Dictionary)["points"]
	var w10fmean: float = 0.0
	for w10q in w10fp:
		w10fmean += w10q.y
	w10fmean /= float(w10fp.size())
	var w10fdev: float = 0.0
	for w10q2 in w10fp:
		w10fdev = maxf(w10fdev, absf(w10q2.y - w10fmean))
	ok(w10fdev > 0.8, "T170 the collar's top edge is irregular, not a straight bar",
		"%.2f" % w10fdev)
	ok(float(((w10fom[0] as Dictionary)["points"] as PackedVector2Array)[8].x)
		< float(((w10fom[1] as Dictionary)["points"] as PackedVector2Array)[0].x),
		"T171 the collar runs are separated by real gaps")
	ok(is_equal_approx(s.foam_collar_thickness("them"), 3.0),
		"T172 the far ship's collar is still 3 px")
	# gunports: a fresh screen on a stub duel, so the clock is ours
	var w10stub = StubDuel.new()
	var w10s = Screen.new()
	root.add_child(w10s)
	await process_frame
	w10s.open(w10stub)
	await process_frame
	w10s._clock = 0.0
	w10s._ports_t = {"me": -99.0, "them": -99.0}
	ok(not w10s.port_window_open("me", 0.0), "T173 the ports are shut before anyone fires")
	w10s.press("FIRE")
	ok(w10s.port_window_open("me", 0.0), "T174 the firing side's ports open at the volley")
	ok(not w10s.port_window_open("them", 0.0), "T175 the other side's ports stay shut")
	ok(w10s.ports_open("me"), "T176 ports_open() reads the live clock")
	ok(w10s.port_window_open("me", 0.39), "T177 the ports are still open at 0.39 s")
	ok(not w10s.port_window_open("me", 0.40), "T178 the port closes at 0.40 s")
	ok(not w10s.port_window_open("me", 0.41), "T179 the port is shut after the 0.4 s beat")
	ok(is_equal_approx(float(w10s.state()["craft"]["port_open_s"]), 0.4),
		"T180 state() publishes the 0.4 s port window")
	var w10lid_c: Array = w10s.gunport_lid_segments(8.0, false)
	var w10lid_o: Array = w10s.gunport_lid_segments(8.0, true)
	ok(w10lid_c.size() == 1, "T181 a closed port has one unbroken lid line")
	ok(w10lid_o.size() == 2, "T182 an open port has a broken lid line in two pieces")
	var w10lgap: float = float((w10lid_o[1][0] as Vector2).x) - float((w10lid_o[0][1] as Vector2).x)
	ok(w10lgap > 1.0, "T183 the broken lid leaves a real gap for the bore", "%.2f" % w10lgap)
	ok(is_equal_approx(float(w10s.state()["craft"]["port_lid_px"]), 1.0)
		and is_equal_approx(float(w10s.state()["craft"]["port_interior_px"]), 2.0),
		"T184 the lid line is 1 px and the port interior 2 px")
	w10s.tick(0.41)
	ok(not w10s.ports_open("me"), "T185 the ports close after 0.4 s of screen clock")
	# birds
	var w10b0: Array = w10s.birds(w10sz, 0.0)
	ok(w10b0.size() >= 2 and w10b0.size() <= 3 and w10b0.size() == 3,
		"T186 three birds sit inside the stated 2..3", str(w10b0.size()))
	var w10spd_ok: bool = true
	for w10b in w10b0:
		var w10s0: float = float((w10b as Dictionary)["speed"])
		if w10s0 < 8.0 or w10s0 > 14.0:
			w10spd_ok = false
	ok(w10spd_ok, "T187 every bird flies at 8..14 px/s")
	var w10b1: Array = w10s.birds(w10sz, 1.0)
	var w10dx: float = float((w10b1[0] as Dictionary)["x"]) - float((w10b0[0] as Dictionary)["x"])
	ok(absf(w10dx - float((w10b0[0] as Dictionary)["speed"])) < 0.001,
		"T188 the birds move at their own speed, px per second", "%.2f" % w10dx)
	var w10b2: Array = w10s.birds(w10sz, 5000.0)
	var w10in: bool = true
	for w10bb in w10b2:
		var w10bx: float = float((w10bb as Dictionary)["x"])
		if w10bx < -21.0 or w10bx > w10sz.x + 21.0:
			w10in = false
	ok(w10in, "T189 the birds wrap at the frame edges instead of leaving")
	ok(w10s.birds(w10sz, 12.5) == w10s.birds(w10sz, 12.5),
		"T190 the bird positions are deterministic for equal t")
	ok(float((w10b0[0] as Dictionary)["y"]) < w10sz.y * 0.58,
		"T191 the birds fly in the sky, above the horizon")
	# pennant
	ok(w10s.pennant_phases() == 3 and int(w10s.state()["craft"]["pennant_phases"]) == 3,
		"T192 the pennant ripples in three phases")
	var w10pp0: PackedVector2Array = w10s.pennant_points(Vector2(100.0, 200.0), "me", 1, 0.0)
	var w10pp1: PackedVector2Array = w10s.pennant_points(Vector2(100.0, 200.0), "me", 1, 0.4)
	var w10pp2: PackedVector2Array = w10s.pennant_points(Vector2(100.0, 200.0), "me", 1, 0.75)
	ok(w10pp0 != w10pp1 and w10pp1 != w10pp2 and w10pp0 != w10pp2,
		"T193 the three phases draw three different pennants")
	ok(w10s.pennant_phase(0.0) == 0 and w10s.pennant_phase(0.4) == 1
		and w10s.pennant_phase(0.75) == 2,
		"T194 the phases run 0, 1, 2 over the clock")
	ok(w10s.pennant_phase(1.0) == 0 and w10s.pennant_phase(0.75) == w10s.pennant_phase(0.9),
		"T195 the ripple cycles back to the first phase")
	ok(w10s.pennant_points(Vector2(10.0, 20.0), "them", -1, 1.5)
		== w10s.pennant_points(Vector2(10.0, 20.0), "them", -1, 1.5),
		"T196 the flag is deterministic for equal t")
	ok(w10pp0.size() == 3 and w10pp2.size() == 3,
		"T197 each phase is still a pennant, not a blob")
	# state surface
	ok(w10st.has("strokes") and w10st.has("craft"),
		"T198 state() publishes the strokes table and the craft block")
	var w10sa: Dictionary = w10s.state()
	var w10sb: Dictionary = w10s.state()
	ok(w10sa["strokes"] == w10sb["strokes"] and w10sa["craft"] == w10sb["craft"],
		"T199 the strokes and craft blocks are deterministic")
	w10s.close()
	root.remove_child(w10s)
	w10s.queue_free()

	s.close()

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
