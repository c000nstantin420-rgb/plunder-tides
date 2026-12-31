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

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
