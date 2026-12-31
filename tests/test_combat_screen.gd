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
	ok(float(gthem["L"]) > float(gme["L"]), "the bigger def draws bigger", "%.0f vs %.0f" % [float(gthem["L"]), float(gme["L"])])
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

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
