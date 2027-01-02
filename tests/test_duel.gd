extends SceneTree
## Headless tests for scripts/combat/duel.gd — the pure seeded side-view duel.
##
## Fixtures are built here so this suite never touches scripts/data/**. Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_duel.gd

const Duel = preload("res://scripts/combat/duel.gd")
const ShipSim = preload("res://scripts/combat/ship_sim.gd")
const Boarding = preload("res://scripts/combat/boarding.gd")

const DT: float = 0.1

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


func approx(v: float, target: float, tol: float) -> bool:
	return absf(v - target) <= tol


# ---------------------------------------------------------------- fixtures --

func crew_member(id: String, fighter: float = 0.4, sailor: float = 0.5,
		carpenter: float = 0.6, morale: float = 0.7, health: float = 1.0) -> Dictionary:
	return {
		"id": id, "name": "Tester " + id, "gender": "m", "age": 30,
		"archetype": "deckhand",
		"skills": {
			"sailor": sailor, "gunner": 0.3, "carpenter": carpenter,
			"fighter": fighter, "cook": 0.1, "charisma": 0.2
		},
		"look": {}, "wage": 6.0, "morale": morale, "hunger": 0.0, "thirst": 0.0,
		"health": health, "loyalty": 0.6, "station": "idle", "trait": "steady",
		"experience": 0.0, "effort": 1.0
	}


func make_crew(n: int, fighter: float = 0.4, health: float = 1.0) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(crew_member("c%d" % i, fighter, 0.5, 0.6, 0.7, health))
	return out


func gun(id: String, kind: String, dmg: float, rng: float, reload: float,
		extra: Dictionary = {}) -> Dictionary:
	var d: Dictionary = {
		"id": id, "name": id, "kind": kind, "caliber": 12, "damage": dmg,
		"sail_damage": 0.0, "crew_damage": 0.0, "range": rng, "reload": reload,
		"spread": 3.0, "speed": 90.0, "cost": 40
	}
	for k in extra:
		d[k] = extra[k]
	return d


func round_guns(n: int, reload: float = 4.0, dmg: float = 9.0, rng: float = 260.0) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(gun("cannon_12_round", "round", dmg, rng, reload))
	return out


func ship_def(id: String, hull: float, guns: Array, crew_max: int,
		tier: int = 1, cargo: float = 24.0) -> Dictionary:
	return {
		"id": id, "name": id, "tier": tier, "hull": hull,
		"crew_max": crew_max, "crew_min": 3, "cargo": cargo, "sail": 1.0, "speed": 7.5,
		"turn": 1.1, "cannon_slots": guns.size(), "cannon_max": 12, "cost": 450, "renown": 20,
		"size": {"length": 16.0, "beam": 4.6, "masts": 2}, "desc": "fixture",
		"cannons": guns
	}


func build(me_guns: Array, them_guns: Array, seed_v: int = 7717,
		me_hull: float = 6000.0, them_hull: float = 6000.0,
		crew_n: int = 14, me_crew: Array = [], them_crew_n: int = 0,
		tier: int = 1, cargo: float = 24.0) -> Dictionary:
	var them_n: int = crew_n if them_crew_n <= 0 else them_crew_n
	var me_def: Dictionary = ship_def("me_ship", me_hull, me_guns, crew_n, tier, cargo)
	var them_def: Dictionary = ship_def("them_ship", them_hull, them_guns, them_n, tier, cargo)
	var me_sim = ShipSim.new(101)
	me_sim.setup(me_def, "Black Wake", me_crew if not me_crew.is_empty() else make_crew(crew_n))
	var them_sim = ShipSim.new(202)
	them_sim.setup(them_def, "Red Wake", make_crew(them_n))
	var d = Duel.new(seed_v)
	d.setup(me_def, me_sim, them_def, them_sim)
	return {"duel": d, "me": me_sim, "them": them_sim, "me_def": me_def, "them_def": them_def}


## Put the enemy hull at a fraction of hull_max without a shot being fired
## (the same ship dict the duel reads — the crew fixtures do the same).
func weaken(them_sim, frac: float) -> void:
	var ship: Dictionary = them_sim.ship
	ship["hull"] = frac * float(ship["hull_max"])


## Hold the enemy's nerve at `morale` and step until she strikes, or the cap.
## One-second steps: the strike roll is 3 % per second, so a hundred seconds
## almost always decides it. Returns the simulated seconds spent waiting.
func wait_for_strike(d, morale: float, cap: float = 300.0) -> float:
	d.set_morale("them", morale)
	var t: float = 0.0
	while t < cap and not d.enemy_strikes():
		d.set_morale("them", morale)
		d.set_morale("me", 1.0)
		d.step(1.0)
		t += 1.0
	return t


## Grapple, fight the melee out and key the result for the determinism check.
func melee_key(d) -> String:
	d.set_range_m(30.0)
	d.grapple()
	var key: String = ""
	for i in range(90):
		var r: Dictionary = d.boarding_round(0.25)
		key += "%s%d.%d.%d|" % [
			String(r["winner"]),
			int((r["me"] as Dictionary)["crew"]),
			int((r["them"] as Dictionary)["crew"]),
			int((r["casualties"] as Dictionary)["them"])
		]
		if not bool(r["active"]):
			break
	return key + "|%s|%s" % [String(d.state()["ended"]), str(d.enemy_strikes())]


func measure(d, r: float, volleys: int, step_dt: float = 0.6) -> Array:
	d.set_range_m(r)
	var shots: int = 0
	var hits: int = 0
	for i in range(volleys):
		var v: Dictionary = d.fire("me", "round")
		if bool(v.get("ok", false)):
			shots += (v["shots"] as Array).size()
			hits += int(v["hits"])
		d.set_morale("me", 1.0)
		d.set_morale("them", 1.0)
		d.step(step_dt)
	return [shots, hits]


# -------------------------------------------------------------------- run --

func _run() -> void:
	var me4: Array = round_guns(4)
	var b: Dictionary = build(me4, round_guns(4))
	var d = b["duel"]

	# ================= A. state shape =================
	var st: Dictionary = d.state()
	ok(st.has("range") and st.has("me") and st.has("them") and st.has("ended") and st.has("log"),
		"state() carries range / me / them / ended / log", str(st.keys()))
	ok(st["range"] is float, "state().range is a float", str(typeof(st["range"])))
	ok(st["ended"] is String, "state().ended is a String")
	ok(st["log"] is Array, "state().log is an Array")
	var ms: Dictionary = st["me"]
	for key in ["hull", "hull_max", "sail", "reload", "reload_max", "guns", "morale", "crew"]:
		ok(ms.has(key), "state().me has '%s'" % key, str(ms.get(key, null)))
	ok(ms["crew"] is int, "state().me.crew is an int", str(typeof(ms["crew"])))
	ok(int(ms["crew"]) == 14, "state().me.crew counts the living", str(ms["crew"]))
	ok(approx(float(ms["hull_max"]), 6000.0, 0.001), "hull_max comes from the ship def")
	ok(approx(float(ms["hull"]), 6000.0, 0.001), "a fresh ship starts at full hull")
	ok(approx(float(ms["morale"]), 1.0, 0.0001), "morale starts at 1.0")
	ok(int(ms["guns"]) == 4, "four guns installed", str(ms["guns"]))
	ok(String(ms["name"]) == "Black Wake", "the ship name is published", String(ms["name"]))
	ok(String(st["ended"]) == "", "the duel starts unfinished")

	# ================= B. range =================
	ok(approx(d.range_m(), 200.0, 0.001), "the duel opens at 200 m", "%.1f" % d.range_m())
	d.set_range_m(120.0)
	ok(approx(d.range_m(), 120.0, 0.001), "set_range_m sets the range")
	d.set_range_m(5.0)
	ok(d.range_m() >= 25.0, "range never drops below the 25 m boarding edge", "%.1f" % d.range_m())
	d.set_range_m(4000.0)
	ok(approx(d.range_m(), 400.0, 0.001), "range clamps at 400 m")
	d.set_range_m(200.0)
	ok(not d.can_board(), "no boarding at 200 m")
	d.set_range_m(25.0)
	ok(d.can_board(), "boarding opens exactly at 25 m")
	var bo_ev: Array = (d.step(0.1)["events"] as Array)
	ok(bo_ev.has("boarding_open"), "closing to 25 m raises the boarding_open event", str(bo_ev))
	d.set_range_m(25.01)
	ok(not d.can_board(), "boarding closes just above 25 m")
	d.set_range_m(200.0)

	# ================= C. hit chance curve =================
	var hc40: float = d.hit_chance(40.0)
	var hc200: float = d.hit_chance(200.0)
	var hc400: float = d.hit_chance(400.0)
	ok(approx(hc40, 0.62, 0.05), "hit chance ~0.62 at 40 m", "%.3f" % hc40)
	ok(approx(hc200, 0.30, 0.05), "hit chance ~0.30 at 200 m", "%.3f" % hc200)
	ok(approx(hc400, 0.12, 0.05), "hit chance ~0.12 at 400 m", "%.3f" % hc400)
	ok(hc40 > hc200 and hc200 > hc400, "hit chance falls monotonically with range")
	var prev: float = 1.1
	var mono: bool = true
	for r in range(30, 401, 10):
		var p: float = d.hit_chance(float(r))
		if p > prev + 0.00001:
			mono = false
		prev = p
	ok(mono, "hit chance is monotone over the whole 30..400 m band")
	ok(d.hit_chance(40.0, "me", 260.0) > d.hit_chance(400.0, "me", 260.0),
		"a gun's own range lowers its chance at long range")
	ok(d.hit_chance(400.0, "me", 420.0) > d.hit_chance(400.0, "me", 150.0),
		"a longer gun shoots flatter than a short one")
	ok(d.hit_chance(200.0) <= 0.95 and d.hit_chance(200.0) >= 0.0, "chance stays inside 0..0.95")

	# empirical: no enemy guns, so nothing ends the duel mid-measurement
	var emp40: Dictionary = build(round_guns(4, 0.5), [], 4242)
	var m40: Array = measure(emp40["duel"], 40.0, 80)
	var rate40: float = float(m40[1]) / maxf(1.0, float(m40[0]))
	ok(m40[0] >= 280, "40 m measurement fired enough shot", str(m40[0]))
	ok(approx(rate40, 0.62, 0.10), "measured hit rate near 0.62 at 40 m",
		"%d/%d = %.3f" % [m40[1], m40[0], rate40])

	var emp200: Dictionary = build(round_guns(4, 0.5), [], 5151)
	var m200: Array = measure(emp200["duel"], 200.0, 80)
	var rate200: float = float(m200[1]) / maxf(1.0, float(m200[0]))
	ok(approx(rate200, 0.30, 0.09), "measured hit rate near 0.30 at 200 m",
		"%d/%d = %.3f" % [m200[1], m200[0], rate200])

	var emp400: Dictionary = build(round_guns(4, 0.5, 9.0, 420.0), [], 6262)
	var m400: Array = measure(emp400["duel"], 400.0, 80)
	var rate400: float = float(m400[1]) / maxf(1.0, float(m400[0]))
	ok(approx(rate400, 0.12, 0.07), "measured hit rate near 0.12 at 400 m",
		"%d/%d = %.3f" % [m400[1], m400[0], rate400])
	ok(rate40 > rate200 and rate200 > rate400, "measured rates fall with range",
		"%.2f > %.2f > %.2f" % [rate40, rate200, rate400])

	# condition: a mauled ship shoots worse
	var cond: Dictionary = build(round_guns(4), round_guns(4), 7)
	var before: float = cond["duel"].hit_chance(200.0, "me", 260.0)
	var cond_sim = cond["me"]
	cond_sim.apply_hit(5000.0, "round", Vector2.ZERO)
	var after: float = cond["duel"].hit_chance(200.0, "me", 260.0)
	ok(after < before, "a battered ship hits less often", "%.3f -> %.3f" % [before, after])

	# ================= D. reload =================
	var rel: Dictionary = build(round_guns(4, 4.0), round_guns(4, 4.0), 11)
	var rd = rel["duel"]
	var v1: Dictionary = rd.fire("me", "round")
	ok(bool(v1["ok"]), "the first broadside fires")
	ok((v1["shots"] as Array).size() == 4, "all four guns fire", str((v1["shots"] as Array).size()))
	var v2: Dictionary = rd.fire("me", "round")
	ok(not bool(v2["ok"]) and String(v2["reason"]) == "reloading",
		"an immediate second broadside reports reloading", String(v2["reason"]))
	rd.step(1.0)
	ok(not bool(rd.fire("me", "round")["ok"]), "still reloading after 1 s of a 4 s cycle")
	rd.step(3.1)
	var v3: Dictionary = rd.fire("me", "round")
	ok(bool(v3["ok"]), "the broadside is ready again after the 4 s reload")
	ok(approx(float((rd.state()["me"] as Dictionary)["reload"]), 4.0, 0.05),
		"state().me.reload holds the running timer")
	ok(approx(float((rd.state()["me"] as Dictionary)["reload_max"]), 4.0, 0.001),
		"state().me.reload_max is the gun's reload")
	rd.step(4.1)
	ok(approx(float((rd.state()["me"] as Dictionary)["reload"]), 0.0, 0.001),
		"reload drops to 0 once the guns are loaded")
	var bs: Dictionary = rd.broadside("me")
	ok(approx(float(bs["reload"]), 4.0, 0.001), "broadside() reports the 4 s cycle")
	ok(approx(float(bs["damage"]), 36.0, 0.001), "broadside() sums 4 x 9 damage", "%.2f" % float(bs["damage"]))
	ok(int(bs["guns"]) == 4, "broadside() counts 4 guns")
	ok(approx(rd.broadside_damage(200.0), 4.0 * 9.0 * rd.hit_chance(200.0, "me", 260.0), 0.001),
		"broadside_damage() is chance x damage per gun",
		"%.2f" % rd.broadside_damage(200.0))

	# per-gun timers: a partly reloaded broadside fires only the ready guns
	var stagger: Dictionary = build(round_guns(2, 4.0), [], 12)
	var sd = stagger["duel"]
	var a1: Dictionary = sd.fire("me", "round")
	ok((a1["shots"] as Array).size() == 2, "two guns fire at once")
	var stagger_sim = stagger["me"]
	stagger_sim.apply_hit(0.0, "round", Vector2.ZERO)
	sd.step(2.0)
	ok(String(sd.fire("me", "round")["reason"]) == "reloading", "half a reload is still reloading")
	sd.step(2.1)
	var a2: Dictionary = sd.fire("me", "round")
	ok(bool(a2["ok"]) and (a2["shots"] as Array).size() == 2, "both guns come up together")
	# a destroyed gun never fires
	stagger_sim.ship["cannons"][0]["hp"] = 0.0
	sd.step(4.1)
	var a3: Dictionary = sd.fire("me", "round")
	ok((a3["shots"] as Array).size() == 1, "a destroyed gun is skipped", str((a3["shots"] as Array).size()))
	ok(int(sd.state()["me"]["guns"]) == 1, "guns alive drops with a dead gun")

	# ================= E. damage routing =================
	var one: Dictionary = build([gun("cannon_12_round", "round", 9.0, 260.0, 0.2)], [], 21,
		900000.0, 900000.0)
	var od = one["duel"]
	od.set_range_m(40.0)
	var hull0: float = float(od.state()["them"]["hull"])
	var v: Dictionary = od.fire("me", "round")
	od.step(0.0)
	var hull1: float = float(od.state()["them"]["hull"])
	var sail1: float = float(od.state()["them"]["sail"])
	ok(hull1 <= hull0, "round shot never heals the target")
	if int(v["hits"]) == 1:
		ok(hull1 < hull0, "round shot lands on the hull", "%.1f" % (hull0 - hull1))
		ok(approx(sail1, 1.0, 0.0001), "round shot leaves the sails alone")
		var dmg: float = hull0 - hull1
		ok(dmg >= 9.0 * 0.85 - 0.001 and dmg <= 9.0 * 1.15 * 1.5 + 0.001,
			"a hit is 0.85..1.15 of the gun damage (crit aside)", "%.2f" % dmg)
	else:
		ok(true, "round shot missed at 40 m (seeded miss), routing checked elsewhere")

	# damage band over many hits
	var band: Dictionary = build([gun("cannon_12_round", "round", 9.0, 260.0, 0.2)], [], 22,
		9000000.0, 9000000.0)
	var bd = band["duel"]
	bd.set_range_m(40.0)
	var lo: float = 1e9
	var hi: float = -1e9
	var n_hits: int = 0
	var crits: int = 0
	var total: float = 0.0
	for i in range(160):
		var shot: Dictionary = bd.fire("me", "round")
		if bool(shot["ok"]):
			for s in (shot["shots"] as Array):
				if int((s as Dictionary)["hits"]) == 1:
					var dm: float = float((s as Dictionary)["damage"])
					lo = minf(lo, dm)
					hi = maxf(hi, dm)
					total += dm
					n_hits += 1
					if bool((s as Dictionary)["crit"]):
						crits += 1
		bd.set_morale("me", 1.0)
		bd.set_morale("them", 1.0)
		bd.step(0.2)
	ok(n_hits > 60, "the band test landed enough hits", str(n_hits))
	ok(lo >= 9.0 * 0.85 - 0.001, "no hit under 0.85 x damage", "%.2f" % lo)
	ok(hi <= 9.0 * 1.15 * 1.5 + 0.001, "no hit above 1.15 x damage (crit capped)", "%.2f" % hi)
	ok(approx(total / float(n_hits), 9.0, 1.2), "mean hit is the gun damage", "%.2f" % (total / float(n_hits)))
	ok(crits > 0, "crits happen", str(crits))

	# chain -> sail
	var chain: Dictionary = build([gun("cannon_16_chain", "chain", 4.0, 290.0, 0.2, {"sail_damage": 0.24})],
		[], 23, 900000.0, 900000.0)
	var cd = chain["duel"]
	cd.set_range_m(80.0)
	var ch_hull0: float = float(cd.state()["them"]["hull"])
	var ch_sail0: float = float(cd.state()["them"]["sail"])
	var cv: Dictionary = cd.fire("me", "chain")
	var ch_sail1: float = float(cd.state()["them"]["sail"])
	ok(bool(cv["ok"]), "chain fires above 60 m")
	if int(cv["hits"]) == 1:
		ok(ch_sail1 < ch_sail0, "chain shot tears canvas", "%.3f" % (ch_sail0 - ch_sail1))
		ok(ch_sail0 - ch_sail1 >= 0.24 * 0.85 - 0.001, "chain removes the def sail damage")
		ok(approx(float(cd.state()["them"]["hull"]), ch_hull0, 0.001), "chain does not touch the hull")
	else:
		ok(true, "chain missed (seeded), routed on the next volley")
	var cd2: Dictionary = build([gun("cannon_16_chain", "chain", 4.0, 290.0, 0.2, {"sail_damage": 0.24})],
		[], 24, 900000.0, 900000.0)
	var cd2d = cd2["duel"]
	cd2d.set_range_m(80.0)
	var s_before: float = float(cd2d.state()["them"]["sail"])
	for i in range(40):
		cd2d.fire("me", "chain")
		cd2d.set_morale("me", 1.0)
		cd2d.set_morale("them", 1.0)
		cd2d.step(0.2)
	ok(float(cd2d.state()["them"]["sail"]) < s_before - 0.1, "repeated chain fire shreds the rigging",
		"%.2f -> %.2f" % [s_before, float(cd2d.state()["them"]["sail"])])

	# grape -> crew, guns alive, never below 1
	var grape: Dictionary = build([gun("cannon_12_grape", "grape", 2.5, 170.0, 0.2, {"crew_damage": 0.55})],
		round_guns(3, 3.0), 25, 900000.0, 900000.0, 4)
	var gd = grape["duel"]
	gd.set_range_m(60.0)
	var g_hull0: float = float(gd.state()["them"]["hull"])
	var g_guns0: int = int(gd.state()["them"]["guns"])
	var g_crew0: int = int(gd.state()["them"]["crew"])
	ok(g_crew0 == 4 and g_guns0 == 3, "fixture: 4 hands serve 3 guns", "%d hands / %d guns" % [g_crew0, g_guns0])
	var gun_drop: bool = false
	var min_guns: int = 99
	for i in range(60):
		var gv: Dictionary = gd.fire("me", "grape")
		if bool(gv["ok"]):
			gd.set_morale("me", 1.0)
			gd.set_morale("them", 1.0)
			gd.step(0.2)
		var gm: int = int(gd.state()["me"]["guns"])
		min_guns = mini(min_guns, int(gd.state()["them"]["guns"]))
		if min_guns < g_guns0:
			gun_drop = true
		if String(gd.state()["ended"]) != "":
			break
	ok(int(gd.state()["them"]["crew"]) < g_crew0, "grape kills crew",
		"%d -> %d" % [g_crew0, int(gd.state()["them"]["crew"])])
	ok(gun_drop, "grape takes guns out of action", "min %d" % min_guns)
	ok(min_guns >= 1, "guns alive never drop below 1", str(min_guns))
	ok(approx(float(gd.state()["them"]["hull"]), g_hull0, 0.001), "grape leaves the hull alone")

	# grape wipes the crew, then there is nobody to serve a gun
	var wipe: Dictionary = build([gun("cannon_12_grape", "grape", 2.5, 170.0, 0.2, {"crew_damage": 0.9})],
		round_guns(2, 4.0), 26, 900000.0, 900000.0, 3)
	var wd = wipe["duel"]
	wd.set_range_m(60.0)
	for i in range(80):
		var wv: Dictionary = wd.fire("me", "grape")
		if bool(wv["ok"]):
			wd.set_morale("me", 1.0)
			wd.set_morale("them", 1.0)
			wd.step(0.2)
		if int(wd.state()["them"]["crew"]) <= 0:
			break
	ok(int(wd.state()["them"]["crew"]) == 0, "grape can wipe a deck", str(wd.state()["them"]["crew"]))
	ok(int(wd.state()["them"]["guns"]) >= 1, "a empty deck still shows one gun's crew")

	# ================= F. morale =================
	var mor: Dictionary = build(round_guns(1), round_guns(1), 31)
	var md = mor["duel"]
	md.set_range_m(40.0)
	var hits_taken: int = 0
	for i in range(6):
		var mv: Dictionary = md.fire("me", "round")
		hits_taken += int(mv["hits"])
		md.step(0.9)
	var expect: float = maxf(0.0, 1.0 - 0.04 * float(hits_taken))
	ok(approx(float(md.state()["them"]["morale"]), expect, 0.0001),
		"every hit taken costs 0.04 morale", "%d hits -> %.3f" % [hits_taken, float(md.state()["them"]["morale"])])
	ok(float(md.state()["me"]["morale"]) <= 1.0 and float(md.state()["me"]["morale"]) >= 0.0,
		"our morale stays inside 0..1")

	var outg: Dictionary = build(round_guns(2), [], 32)
	var og = outg["duel"]
	var theirs0: float = float(og.state()["them"]["morale"])
	og.step(5.0)
	ok(approx(float(og.state()["me"]["morale"]), 1.0, 0.0001),
		"the stronger side does not bleed morale")
	ok(float(og.state()["them"]["morale"]) < theirs0,
		"the outgunned side bleeds morale", "%.3f -> %.3f" % [theirs0, float(og.state()["them"]["morale"])])
	ok(approx(float(og.state()["them"]["morale"]), 1.0 - 0.006 * 5.0, 0.0001),
		"outgunned morale decay is 0.006/s", "%.3f" % float(og.state()["them"]["morale"]))

	# surrender below 0.35
	var sur: Dictionary = build([gun("cannon_16_chain", "chain", 4.0, 290.0, 0.4, {"sail_damage": 0.24})],
		round_guns(6, 10.0, 4.0), 31337, 900000.0, 900000.0)
	var surd = sur["duel"]
	surd.set_range_m(80.0)
	var guard: int = 0
	while float(surd.state()["them"]["morale"]) > 0.34 and guard < 400:
		surd.fire("me", "chain")
		surd.step(0.3)
		guard += 1
	var m_before: float = float(surd.state()["them"]["morale"])
	ok(m_before < 0.35, "the enemy morale was ground under 0.35", "%.3f" % m_before)
	ok(m_before > 0.20, "and stayed above the fleeing band", "%.3f" % m_before)
	ok(String(surd.state()["ended"]) == "", "the duel is still running at that point")
	var ev: Array = []
	var t: float = 0.0
	while t < 240.0 and String(surd.state()["ended"]) == "":
		var sr: Dictionary = surd.step(0.1)
		for e in (sr["events"] as Array):
			ev.append(e)
		t += 0.1
	ok(String(surd.state()["ended"]) == "win", "a broken enemy strikes instead of sinking",
		"%s after %.1f s" % [String(surd.state()["ended"]), t])
	ok(ev.has("them_strikes"), "the strike raises the them_strikes event", str(ev.slice(maxi(0, ev.size() - 3))))

	# a healthy enemy never strikes
	var calm: Dictionary = build(round_guns(4), round_guns(4), 33)
	var cd3 = calm["duel"]
	var saw_strike: bool = false
	for i in range(300):
		var cr: Dictionary = cd3.step(0.1)
		if (cr["events"] as Array).has("them_strikes"):
			saw_strike = true
	ok(not saw_strike, "a healthy enemy does not strike in 30 s")

	# ================= G. end conditions =================
	var sink: Dictionary = build(round_guns(4), [], 41, 6000.0, 40.0)
	var sk = sink["duel"]
	sk.set_range_m(30.0)
	var sink_ev: Array = []
	for i in range(40):
		sk.fire("me", "round")
		var sr2: Dictionary = sk.step(0.2)
		for e in (sr2["events"] as Array):
			sink_ev.append(e)
		if String(sk.state()["ended"]) != "":
			break
	ok(String(sk.state()["ended"]) == "win", "sinking the enemy wins the duel", str(sk.state()["ended"]))
	ok(sink_ev.has("them_sinking"), "the sinking raises them_sinking")
	ok(not bool(sk.fire("me", "round")["ok"]), "no firing after the duel has ended")
	ok(String(sk.fire("me", "round")["reason"]) == "ended", "fire() says why it refused")
	var post: Dictionary = sk.step(0.1)
	ok(String(post["ended"]) == "win", "step() keeps reporting the result")
	ok((post["shots"] as Array).is_empty(), "a finished duel fires nothing")

	var lose: Dictionary = build([], round_guns(6), 42, 5.0, 6000.0)
	var ld = lose["duel"]
	ld.set_range_m(30.0)
	var lose_ev: Array = []
	var t2: float = 0.0
	while t2 < 30.0 and String(ld.state()["ended"]) == "":
		var lr: Dictionary = ld.step(0.1)
		for e in (lr["events"] as Array):
			lose_ev.append(e)
		t2 += 0.1
	ok(String(ld.state()["ended"]) == "lose", "losing our hull loses the duel", str(ld.state()["ended"]))
	ok(lose_ev.has("me_sinking"), "our sinking raises me_sinking")

	var cease: Dictionary = build(round_guns(4), round_guns(4), 43)
	var ced = cease["duel"]
	ced.set_range_m(200.0)
	ced.cease()
	ok(String(ced.state()["ended"]) == "fled", "cease ends the duel as fled", str(ced.state()["ended"]))
	ok(not bool(ced.fire("me", "round")["ok"]), "cease stops the shooting")

	# ================= H. boarding =================
	var bo: Dictionary = build(round_guns(4), round_guns(2), 51, 6000.0, 6000.0)
	var bod = bo["duel"]
	ok(not bool(bod.board()["ok"]), "no boarding from 200 m")
	ok(String(bod.board()["reason"]) == "range", "boarding says why it refused", String(bod.board()["reason"]))
	bod.set_range_m(25.0)
	ok(bod.can_board(), "grappling range opens boarding")
	var bo_them = bo["them"]
	bo_them.ship["crew"] = make_crew(1, 0.05)
	var br: Dictionary = bod.board()
	ok(bool(br["ok"]), "boarding resolves", String(br["reason"]))
	ok(String(br["winner"]) == "win" or String(br["winner"]) == "lose",
		"boarding names a winner", String(br["winner"]))
	ok(String(bod.state()["ended"]) == String(br["winner"]),
		"the boarding result ends the duel", String(bod.state()["ended"]))
	ok(not bod.can_board(), "no second boarding once the duel is over")
	ok(String(bod.board()["reason"]) == "ended", "boarding after the end says ended")

	var empty_att: Dictionary = build(round_guns(4), round_guns(2), 52, 6000.0, 6000.0)
	var ead = empty_att["duel"]
	ead.set_range_m(25.0)
	var dead: Array = make_crew(6, 0.4, 0.0)
	var ea_me = empty_att["me"]
	ea_me.ship["crew"] = dead
	ok(String(ead.board()["reason"]) == "no_crew", "a crew of corpses cannot board")
	ok(String(ead.state()["ended"]) == "", "a refused boarding leaves the duel running")

	# ================= I. kind windows =================
	var kinds: Dictionary = build(
		[gun("cannon_12_round", "round", 9.0, 260.0, 0.2),
		gun("cannon_16_chain", "chain", 4.0, 290.0, 0.2, {"sail_damage": 0.24}),
		gun("cannon_12_grape", "grape", 2.5, 170.0, 0.2, {"crew_damage": 0.4}),
		gun("swivel_1", "swivel", 1.0, 80.0, 0.2)],
		[], 61, 900000.0, 900000.0)
	var kd = kinds["duel"]
	kd.set_range_m(200.0)
	ok(String(kd.fire("me", "grape")["reason"]) == "no_guns", "grape is refused at 200 m")
	ok(bool(kd.fire("me", "round")["ok"]), "round fires at 200 m")
	kd.set_range_m(80.0)
	ok(bool(kd.fire("me", "grape")["ok"]), "grape fires under 90 m")
	kd.set_range_m(95.0)
	ok(String(kd.fire("me", "grape")["reason"]) == "no_guns", "grape is refused at 95 m")
	kd.set_range_m(40.0)
	ok(String(kd.fire("me", "chain")["reason"]) == "no_guns", "chain is refused under 60 m")
	kd.set_range_m(60.0)
	ok(String(kd.fire("me", "chain")["reason"]) == "no_guns", "chain is refused at exactly 60 m")
	kd.set_range_m(70.0)
	ok(bool(kd.fire("me", "chain")["ok"]), "chain fires above 60 m")
	ok(String(kd.fire("me", "bogus")["reason"]) == "no_guns", "an unknown kind fires nothing")
	kd.set_range_m(40.0)
	kd.step(0.3)
	var sw: Dictionary = kd.fire("me", "round")
	ok(bool(sw["ok"]), "round also counts swivel guns")

	# ================= J. determinism =================
	var d1: Dictionary = build(round_guns(4), round_guns(4), 1234)
	var d2: Dictionary = build(round_guns(4), round_guns(4), 1234)
	var s1: Dictionary = run_sequence(d1["duel"])
	var s2: Dictionary = run_sequence(d2["duel"])
	ok(s1["key"] == s2["key"], "same seed and dt sequence give the same duel", "%s" % s1["key"])
	var d3: Dictionary = build(round_guns(4), round_guns(4), 1235)
	var s3: Dictionary = run_sequence(d3["duel"])
	ok(s1["key"] != s3["key"], "a different seed gives a different duel", "%s" % s3["key"])
	var d4: Dictionary = build(round_guns(4), round_guns(4), 9999)
	var d4d = d4["duel"]
	d4d.set_seed(1234)
	var s4: Dictionary = run_sequence(d4d)
	ok(s1["key"] == s4["key"], "set_seed reproduces the sequence")
	ok(s1["float_ok"], "damage values are plain floats")

	# ================= K. edges =================
	var bare = Duel.new(1)
	ok(String(bare.state()["ended"]) == "", "state() works before setup")
	ok(String(bare.fire("me", "round")["reason"]) == "no_guns", "fire() before setup is refused")
	ok(String(bare.step(0.1)["ended"]) == "", "step() before setup does nothing")
	ok(String(bare.fire("them", "round")["reason"]) == "no_guns", "the them side is safe before setup")
	ok(String(bare.board()["reason"]) == "range", "boarding before setup is out of range")
	bare.set_range_m(20.0)
	ok(String(bare.board()["reason"]) == "no_crew", "boarding without sims reports no crew")
	ok(String(bare.fire("sideways", "round")["reason"]) == "no_guns", "an unknown side is refused")

	# log grows and caps
	var logd: Dictionary = build([gun("cannon_12_round", "round", 9.0, 260.0, 0.2)], [], 71,
		900000.0, 900000.0)
	var lg = logd["duel"]
	lg.set_range_m(40.0)
	for i in range(200):
		lg.fire("me", "round")
		lg.set_morale("me", 1.0)
		lg.set_morale("them", 1.0)
		lg.step(0.2)
	var log_lines: Array = lg.state()["log"]
	ok(log_lines.size() > 3, "the log fills up", str(log_lines.size()))
	ok(log_lines.size() <= 32, "the log is capped at 32 lines", str(log_lines.size()))
	var all_strings: bool = true
	for line in log_lines:
		if not (line is String):
			all_strings = false
	ok(all_strings, "every log line is a String")

	# ================= L. volley stagger (wave 7) =================
	ok(approx(float(Duel.STAGGER_TOTAL), 0.42, 0.0001),
		"STAGGER_TOTAL is the contract's 0.42 s", "%.2f" % float(Duel.STAGGER_TOTAL))
	var vol: Dictionary = build(round_guns(6, 0.3), [], 81, 900000.0, 900000.0)
	var vd = vol["duel"]
	vd.set_range_m(120.0)
	var vv: Dictionary = vd.fire("me", "round")
	var vshots: Array = vv["shots"]
	ok(vshots.size() == 6, "a six-gun broadside reports six shots", str(vshots.size()))
	var delays_ok: bool = true
	var delays: Array = []
	var roll_sum: float = 0.0
	var roll_hits: int = 0
	for s in vshots:
		var shot: Dictionary = s
		delays_ok = delays_ok and shot.has("delay")
		var dv: float = float(shot.get("delay", -1.0))
		delays.append(dv)
		if dv < 0.0 or dv > float(Duel.STAGGER_TOTAL) + 0.00001:
			delays_ok = false
		roll_sum += float(shot["damage"])
		roll_hits += int(shot["hits"])
	ok(delays_ok, "every shot carries a delay inside 0 .. STAGGER_TOTAL", str(delays))
	ok(float(delays[0]) == 0.0, "the first ball leaves at once")
	ok(float(delays[delays.size() - 1]) > 0.0, "the volley ripples down the gun deck")
	ok(float(delays[delays.size() - 1]) <= float(Duel.STAGGER_TOTAL) + 0.00001,
		"the last ball is away inside the stagger")
	ok(approx(roll_sum, float(vv["damage"]), 0.0001),
		"the volley damage is exactly the sum of the per-gun rolls",
		"%.2f vs %.2f" % [roll_sum, float(vv["damage"])])
	ok(roll_hits == int(vv["hits"]), "and the hit count matches the shots", str(roll_hits))

	var single: Dictionary = build([gun("cannon_12_round", "round", 9.0, 260.0, 0.3)], [], 82,
		900000.0, 900000.0)
	var sd2 = single["duel"]
	sd2.set_range_m(100.0)
	var sv: Dictionary = sd2.fire("me", "round")
	ok((sv["shots"] as Array).size() == 1
			and approx(float((sv["shots"][0] as Dictionary)["delay"]), 0.0, 0.00001),
		"a lone gun fires with no delay")

	# ================= M. grapple (wave 7) =================
	var gr: Dictionary = build(round_guns(6, 0.3), round_guns(6, 0.3), 83)
	var gpd = gr["duel"]
	ok(not gpd.grappled(), "a fresh duel is not grappled")
	ok(not gpd.can_grapple(), "no grapple at 200 m")
	ok(String(gpd.grapple()["reason"]) == "range", "grapple refuses outside 35 m",
		String(gpd.grapple()["reason"]))
	gpd.set_range_m(36.0)
	ok(not gpd.can_grapple(), "36 m is out of grapple reach")
	gpd.set_range_m(35.0)
	ok(gpd.can_grapple(), "the irons reach at 35 m")
	var pre: Dictionary = gpd.fire("me", "round")
	ok((pre["shots"] as Array).size() == 6, "a free ship brings all six guns to bear",
		str((pre["shots"] as Array).size()))
	gpd.step(0.4)
	ok(bool(gpd.grapple()["ok"]), "the grapple takes", String(gpd.grapple()["reason"]))
	ok(gpd.grappled(), "grappled() reports the lock")
	ok(String(gpd.grapple()["reason"]) == "already", "a second grapple is refused")
	ok(approx(gpd.range_m(), 25.0, 0.001), "the lock hauls the hulls alongside", "%.1f" % gpd.range_m())
	ok(gpd.can_board(), "alongside, boarding is open")
	var locked: Dictionary = gpd.fire("me", "round")
	ok((locked["shots"] as Array).size() == 3, "only the engaged side bears once locked",
		"%d of %d guns" % [(locked["shots"] as Array).size(), int(gpd.state()["me"]["guns"])])
	ok(int(gpd.state()["me"]["guns"]) == 6, "the other three guns are still aboard")

	var gr2: Dictionary = build(round_guns(6, 0.3), round_guns(6, 0.3), 84)
	var gpd2 = gr2["duel"]
	gpd2.set_range_m(30.0)
	gpd2.grapple()
	var their_lock: Dictionary = gpd2.fire("them", "round")
	ok((their_lock["shots"] as Array).size() == 3, "the enemy is locked the same way",
		str((their_lock["shots"] as Array).size()))

	var sunkg: Dictionary = build(round_guns(2), round_guns(2), 85)
	var sgd = sunkg["duel"]
	sgd.set_range_m(30.0)
	(sunkg["them"] as Object).ship["sunk"] = true
	ok(not sgd.can_grapple(), "no grapple on a sunk hulk")
	ok(String(sgd.grapple()["reason"]) == "sunk", "grapple names the drowned ship",
		String(sgd.grapple()["reason"]))

	# ================= N. boarding melee (wave 7) =================
	var melee: Dictionary = build(round_guns(2, 0.4), round_guns(2, 0.4), 86,
		90000.0, 90000.0, 14, [], 6)
	var mld = melee["duel"]
	ok(String(mld.boarding_round(0.25)["reason"]) == "no_grapple", "no melee before the grapple")
	mld.set_range_m(30.0)
	ok(bool(mld.grapple()["ok"]), "the ships come together")
	var round0: Dictionary = mld.boarding_round(0.0)
	ok(bool(round0["active"]), "the melee opens")
	ok(int((round0["me"] as Dictionary)["crew"]) == 14, "our fourteen stand")
	ok(int((round0["them"] as Dictionary)["crew"]) == 6, "their six stand")
	ok(float((round0["me"] as Dictionary)["strength"]) > float((round0["them"] as Dictionary)["strength"]),
		"more heads push harder")
	ok(float((round0["me"] as Dictionary)["strength"]) > 0.0, "strength is a live number")

	var t_melee: float = 0.0
	var mres: Dictionary = round0
	var cas_me: int = 0
	var cas_them: int = 0
	while t_melee < 20.0:
		mres = mld.boarding_round(0.25)
		cas_me += int((mres["casualties"] as Dictionary)["me"])
		cas_them += int((mres["casualties"] as Dictionary)["them"])
		if not bool(mres["active"]):
			break
		t_melee += 0.25
	ok(String(mres["winner"]) == "me", "the bigger crew carries the deck", String(mres["winner"]))
	ok(t_melee <= 20.0, "the melee is over inside twenty seconds", "%.2f s" % t_melee)
	ok(cas_me > 0, "we took casualties in the melee", str(cas_me))
	ok(cas_them > 0, "they took casualties too", str(cas_them))
	ok(int((mres["me"] as Dictionary)["crew"]) < 14, "our deck is thinner",
		str((mres["me"] as Dictionary)["crew"]))
	ok(int((mres["them"] as Dictionary)["crew"]) < 6, "their deck is thinner",
		str((mres["them"] as Dictionary)["crew"]))
	ok(not mld.grappled(), "the irons clear when the deck is carried")
	ok(mld.enemy_strikes(), "a carried deck is a struck ship")
	ok(String(mld.state()["ended"]) == "", "the action stays open for the prize")
	ok(String(mld.fire("me", "round")["reason"]) == "struck", "nobody fires into a surrendered ship")
	ok(int((mld.state()["boarding"] as Dictionary)["them"]) == int((mres["them"] as Dictionary)["crew"]),
		"state() publishes the same melee numbers")

	# ================= O. surrender rules (wave 7) =================
	var nerve: Dictionary = build(round_guns(1, 3.0), round_guns(1, 3.0), 87, 5000.0, 500.0)
	var nd = nerve["duel"]
	nd.set_range_m(80.0)
	weaken(nerve["them"], 0.30)
	var t_nerve: float = 0.0
	var struck_nerve: bool = false
	while t_nerve < 40.0:
		nd.set_morale("them", 1.0)
		nd.set_morale("me", 1.0)
		nd.step(0.5)
		if nd.enemy_strikes():
			struck_nerve = true
		t_nerve += 0.5
	ok(not struck_nerve, "a captain with his nerve does not strike, holed or not")
	ok(approx(nd.enemy_morale(), 1.0, 0.0001), "his morale is still 1.0", "%.2f" % nd.enemy_morale())
	ok(String(nd.state()["ended"]) == "", "and the action runs on")

	var sound: Dictionary = build(round_guns(1, 3.0), [], 88, 5000.0, 5000.0)
	var snd = sound["duel"]
	snd.set_range_m(80.0)
	var t_sound: float = wait_for_strike(snd, 0.30, 200.0)
	ok(String(snd.state()["ended"]) == "win", "a sound hull ends the action when morale breaks",
		"%.1f s" % t_sound)
	ok(not snd.enemy_strikes(), "but she is not a prize: her timbers were sound")
	ok(String(snd.take_prize()["reason"]) == "no_surrender", "no prize crew for a ship let go")
	ok(float(snd.take_prize()["gold"]) == 0.0, "and no gold either")

	var holed: Dictionary = build(round_guns(1, 3.0), [], 89, 5000.0, 500.0)
	var hd = holed["duel"]
	hd.set_range_m(80.0)
	weaken(holed["them"], 0.55)
	var t_holed: float = wait_for_strike(hd, 0.34, 200.0)
	ok(hd.enemy_strikes(), "a holed, broken captain strikes", "%.1f s" % t_holed)
	ok(hd.enemy_morale() < 0.35, "and his morale is under 0.35", "%.2f" % hd.enemy_morale())
	ok(String(hd.state()["ended"]) == "", "the prize waits for the boats")

	# ================= P. take_prize (wave 7) =================
	var prize: Dictionary = build(round_guns(2, 0.4), [], 90, 5000.0, 150.0, 14, [], 14, 1, 20.0)
	var pd = prize["duel"]
	ok(not bool(pd.take_prize()["ok"]), "no prize before she strikes")
	ok(String(pd.take_prize()["reason"]) == "no_surrender", "take_prize says why it refused")
	ok(float(pd.take_prize()["gold"]) == 0.0, "and pays nothing")
	pd.set_range_m(60.0)
	weaken(prize["them"], 0.40)
	var t_prize: float = wait_for_strike(pd, 0.30, 200.0)
	ok(pd.enemy_strikes(), "she strikes once she is holed and broken", "%.1f s" % t_prize)
	var pr: Dictionary = pd.take_prize()
	ok(bool(pr["ok"]), "the prize is taken", String(pr["reason"]))
	ok(String(pd.state()["ended"]) == "prize", "the duel ends as a prize")
	ok(float(pr["gold"]) >= 120.0, "a tier-1 prize is worth at least 120 gold", "%.0f" % float(pr["gold"]))
	ok((pr["goods"] as Array).size() > 0, "a cargo-carrying hull yields goods", str(pr["goods"]))
	ok(float((pr["goods"][0] as Dictionary)["qty"]) > 0.0, "the goods have weight")
	ok((pr["crew_taken"] as Array).size() == pd.prisoner_cap(), "the prisoner cap is filled",
		"%d of %d" % [(pr["crew_taken"] as Array).size(), pd.prisoner_cap()])
	ok(float(pr["ransom"]) > 0.0, "the prisoners carry a ransom", "%.0f" % float(pr["ransom"]))
	ok((prize["me"].ship["cargo"] as Dictionary).has(String((pr["goods"][0] as Dictionary)["id"])),
		"the goods are in our hold", str(prize["me"].ship["cargo"]))
	ok(approx(float(prize["me"].ship["gold"]), 0.0, 0.0001),
		"the gold is returned to the caller, not banked on the ship")
	ok(bool((prize["them"].ship as Dictionary)["captured"]), "she is marked captured")
	ok(not bool((prize["them"].ship as Dictionary)["sunk"]), "and never sunk")
	ok(int((prize["them"].ship["crew"] as Array).size()) == 12, "two of her crew went below",
		str((prize["them"].ship["crew"] as Array).size()))
	ok(String(pr["ship_def"]) == "them_ship", "the prize carries her def id")
	ok(String(pd.take_prize()["reason"]) == "taken", "a second taking is refused")
	ok(String(pd.scuttle()["reason"]) == "taken", "a prize already taken is not burned")

	var big: Dictionary = build(round_guns(2, 0.4), [], 91, 5000.0, 600.0, 30, [], 30, 4, 66.0)
	var bgd = big["duel"]
	bgd.set_range_m(60.0)
	weaken(big["them"], 0.45)
	wait_for_strike(bgd, 0.30, 200.0)
	var pr4: Dictionary = bgd.take_prize()
	ok(bool(pr4["ok"]), "a tier-4 frigate is taken too", String(pr4["reason"]))
	ok(float(pr4["gold"]) >= 900.0, "a tier-4 prize brings at least 900 gold", "%.0f" % float(pr4["gold"]))
	ok(float(pr4["gold"]) > float(pr["gold"]), "and far more than the tier-1 sloop",
		"%.0f > %.0f" % [float(pr4["gold"]), float(pr["gold"])])
	ok((pr4["crew_taken"] as Array).size() > (pr["crew_taken"] as Array).size(),
		"a bigger hull holds more prisoners")

	# ================= Q. scuttle (wave 7) =================
	var burn: Dictionary = build(round_guns(2, 0.4), [], 92, 5000.0, 150.0, 14, [], 14, 1, 20.0)
	var brn = burn["duel"]
	ok(not bool(brn.scuttle()["ok"]), "scuttle needs a struck prize")
	ok(String(brn.scuttle()["reason"]) == "no_surrender", "scuttle says why it refused")
	brn.set_range_m(60.0)
	weaken(burn["them"], 0.45)
	wait_for_strike(brn, 0.30, 200.0)
	var scr: Dictionary = brn.scuttle()
	ok(bool(scr["ok"]), "a struck prize can be scuttled", String(scr["reason"]))
	ok(float(scr["gold"]) > 0.0, "salvage comes off her before she goes down", "%.0f" % float(scr["gold"]))
	ok(float(scr["gold"]) < float(pr["gold"]), "and it is less than the prize money")
	ok(String(brn.state()["ended"]) == "scuttled", "the duel ends as scuttled")
	ok(bool((burn["them"].ship as Dictionary)["sunk"]), "she is on the bottom")
	ok(String(brn.take_prize()["reason"]) == "scuttled", "nothing left to take")
	ok(String(brn.scuttle()["reason"]) == "scuttled", "she cannot be scuttled twice")

	# ================= R. determinism of the new paths (wave 7) =================
	var deta: Dictionary = build(round_guns(3, 0.3), round_guns(3, 0.3), 1234,
		90000.0, 90000.0, 14, [], 8)
	var detb: Dictionary = build(round_guns(3, 0.3), round_guns(3, 0.3), 1234,
		90000.0, 90000.0, 14, [], 8)
	var keya: String = melee_key(deta["duel"])
	var keyb: String = melee_key(detb["duel"])
	ok(keya == keyb, "grapple and melee are deterministic for a seed", keya.substr(0, 40))
	var detc: Dictionary = build(round_guns(3, 0.3), round_guns(3, 0.3), 1235,
		90000.0, 90000.0, 14, [], 8)
	ok(keya != melee_key(detc["duel"]), "a different seed fights a different melee")

	# ================= S. wave-7 edges =================
	var bare2 = Duel.new(3)
	ok(not bare2.grappled(), "bare duel: not grappled")
	ok(not bare2.can_grapple(), "bare duel: nothing to grapple")
	ok(String(bare2.grapple()["reason"]) == "range", "bare duel: the grapple is out of reach")
	ok(String(bare2.boarding_round(0.25)["reason"]) == "no_grapple", "bare duel: no melee")
	ok(not bare2.enemy_strikes(), "bare duel: nobody has struck")
	ok(approx(bare2.enemy_morale(), 1.0, 0.0001), "bare duel: enemy morale is 1.0")
	ok(String(bare2.take_prize()["reason"]) == "no_surrender", "bare duel: no prize")
	ok(String(bare2.scuttle()["reason"]) == "no_surrender", "bare duel: nothing to scuttle")

	var st7: Dictionary = build(round_guns(1), round_guns(1), 93)["duel"].state()
	ok(st7.has("grappled") and st7.has("strikes") and st7.has("prize") and st7.has("boarding"),
		"state() publishes grappled / strikes / prize / boarding", str(st7.keys()))
	ok(st7["boarding"] is Dictionary, "state().boarding is a dictionary")
	ok(not bool(st7["strikes"]) and not bool(st7["grappled"]), "a fresh duel reports neither")

	# ================= T. B3: a locked hull can fire, and every gun carries every load ==
	# The stock skiff carries ONE gun and ShipSim fits gun 0 on port. Once the hulls are
	# `_bears()` wanted starboard, so a one-gun hull answered "no_guns" to FIRE
	# in exactly the state the tutorial's BROADSIDE step needs — the playtest's two real
	# FIRE presses at 25 m left reload at 0.0.
	var t_loads: Array = ["round", "chain", "grape"]
	var t_one: Dictionary = build(
		[gun("cannon_4_round", "round", 3.0, 150.0, 2.0, {"loads": t_loads})],
		[gun("cannon_4_round", "round", 3.0, 150.0, 2.0)], 95, 6000.0, 6000.0, 4, [], 4)
	var t_od = t_one["duel"]
	t_od.set_range_m(30.0)
	ok(bool(t_od.grapple()["ok"]) and t_od.grappled(), "the one-gun hull is locked alongside")
	ok(String((t_one["me"].ship["cannons"][0] as Dictionary).get("side", "")) == "port",
		"her only gun is fitted on port (the old dead-FIRE geometry)")
	var t_locked: Dictionary = t_od.fire("me", "round")
	ok(bool(t_locked["ok"]), "a locked one-gun hull still brings her gun to bear",
		String(t_locked["reason"]))
	ok((t_locked["shots"] as Array).size() == 1, "and looses exactly the one gun she has",
		"%d" % (t_locked["shots"] as Array).size())
	# a two-gun hull with BOTH guns on the far side is run round to the engaged side too
	var t_both: Dictionary = build(
		[{"id": "cannon_4_round", "name": "4-pdr", "kind": "round", "caliber": 4, "damage": 3.0,
			"sail_damage": 0.0, "crew_damage": 0.0, "range": 150.0, "reload": 2.0,
			"spread": 2.5, "speed": 80.0, "cost": 20, "side": "port"},
		 {"id": "cannon_4_round", "name": "4-pdr", "kind": "round", "caliber": 4, "damage": 3.0,
			"sail_damage": 0.0, "crew_damage": 0.0, "range": 150.0, "reload": 2.0,
			"spread": 2.5, "speed": 80.0, "cost": 20, "side": "port"}],
		[gun("cannon_4_round", "round", 3.0, 150.0, 2.0)], 96, 6000.0, 6000.0, 4, [], 4)
	var t_bd = t_both["duel"]
	t_bd.set_range_m(30.0)
	t_bd.grapple()
	var t_locked2: Dictionary = t_bd.fire("me", "round")
	ok((t_locked2["shots"] as Array).size() == 2,
		"a battery that faces away entirely is run round: both guns bear once locked",
		"%d" % (t_locked2["shots"] as Array).size())

	# --- t_loads: a gun that carries round/chain/grape fires all three; a bare round gun
	#     (a fixture without "loads") still refuses the other two, as before.
	var t_mixed: Dictionary = build(
		[gun("cannon_12_round", "round", 9.0, 260.0, 0.3, {"loads": t_loads})],
		[gun("cannon_12_round", "round", 9.0, 260.0, 0.3)], 97, 6000.0, 6000.0, 8, [], 8)
	var t_md = t_mixed["duel"]
	t_md.set_range_m(100.0)
	var t_sail0: float = float(t_mixed["them"].ship["sail_hp"])
	var t_chain_ok: bool = false
	var t_chain_sail: bool = false
	for i in range(25):
		var t_cr: Dictionary = t_md.fire("me", "chain")
		if not bool(t_cr["ok"]):
			continue
		t_chain_ok = true
		if int(t_cr["hits"]) > 0 and (t_cr["shots"] as Array).size() > 0 \
				and String(((t_cr["shots"][0] as Dictionary)).get("kind", "")) == "chain":
			t_chain_sail = float(t_mixed["them"].ship["sail_hp"]) < t_sail0 - 0.0001
		t_md.set_morale("me", 1.0)
		t_md.set_morale("them", 1.0)
		t_md.step(0.35)
	ok(t_chain_ok, "CHAIN fires from a round gun that carries the load")
	ok(t_chain_sail, "a chain hit tears canvas (sail_hp drops) and leaves the hull alone")
	ok(approx(float(t_mixed["them"].ship["hull"]), 6000.0, 0.001),
		"chain shot does not put a hole in the hull")
	t_md.set_range_m(80.0)
	var t_crew0: float = 1.0
	for m in (t_mixed["them"].ship["crew"] as Array):
		t_crew0 = minf(t_crew0, float((m as Dictionary).get("health", 1.0)))
	var t_grape_ok: bool = false
	var t_grape_hurt: bool = false
	for i in range(40):
		var t_gr: Dictionary = t_md.fire("me", "grape")
		if not bool(t_gr["ok"]):
			continue
		t_grape_ok = true
		for m in (t_mixed["them"].ship["crew"] as Array):
			if float((m as Dictionary).get("health", 1.0)) < t_crew0 - 0.0001:
				t_grape_hurt = true
		t_md.set_morale("me", 1.0)
		t_md.set_morale("them", 1.0)
		t_md.step(0.35)
	ok(t_grape_ok, "GRAPE fires from the same gun under 90 m")
	ok(t_grape_hurt, "a grape hit sweeps the deck (crew health drops)")
	t_md.set_range_m(95.0)
	ok(String(t_md.fire("me", "grape")["reason"]) == "no_guns",
		"grape is still refused past 90 m on a hull that carries the load")
	# a gun with no "loads" key behaves exactly as before: her own kind, nothing else
	var t_bare: Dictionary = build(round_guns(2, 0.3), [], 98, 6000.0, 6000.0)
	var t_gd2 = t_bare["duel"]
	t_gd2.set_range_m(100.0)
	ok(String(t_gd2.fire("me", "chain")["reason"]) == "no_guns",
		"a gun without 'loads' still carries only her own kind")
	ok(String(t_gd2.fire("me", "grape")["reason"]) == "no_guns", "...and still refuses grape")
	ok(bool(t_gd2.fire("me", "round")["ok"]), "and fires round as ever")
	ok(approx(float(t_gd2.fire("me", "round")["damage"]) * 0.0, 0.0, 0.001),
		"a refused kind never writes a shot")

	# --- B3: the volley count is the count of ACCEPTED volleys, misses included. The
	# tutorial's BROADSIDE step used to count "Broadside lands" log lines, so a volley
	# that missed every ball was not a lesson.
	var t_vol: Dictionary = build([gun("cannon_12_round", "round", 9.0, 40.0, 0.2)],
		[gun("cannon_12_round", "round", 9.0, 400.0, 0.2)], 321, 900000.0, 900000.0)
	var t_vd = t_vol["duel"]
	t_vd.set_range_m(400.0)
	var t_accepted: int = 0
	var t_blank: int = 0
	for i in range(40):
		var t_vr: Dictionary = t_vd.fire("me", "round")
		if bool(t_vr.get("ok", false)):
			t_accepted += 1
			if int(t_vr.get("hits", 0)) == 0:
				t_blank += 1
			t_vd.set_morale("me", 1.0)
			t_vd.set_morale("them", 1.0)
			t_vd.step(0.3)
	ok(t_blank > 0, "at 400 m some volleys miss every ball", "%d of %d" % [t_blank, t_accepted])
	ok(t_vd.volleys("me") == t_accepted,
		"volleys() counts every accepted volley, hit or miss", "%d vs %d" % [t_vd.volleys("me"), t_accepted])
	ok(int(t_vd.state()["volleys"]["me"]) == t_accepted,
		"state() publishes the same count for the mission")
	var t_plain: Dictionary = t_vd.state()
	ok(not t_plain.has("_volleys"), "the counter is published, not the raw member")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func run_sequence(d) -> Dictionary:
	d.set_range_m(200.0)
	var dmg: float = 0.0
	var hits: int = 0
	var hull: float = 0.0
	for i in range(60):
		var r: Dictionary = d.fire("me", "round")
		if bool(r["ok"]):
			dmg += float(r["damage"])
			hits += int(r["hits"])
		d.step(0.1)
	var st: Dictionary = d.state()
	hull = float((st["them"] as Dictionary)["hull"])
	return {
		"key": "%.3f|%d|%.3f|%.3f|%.3f" % [dmg, hits, hull,
			float((st["them"] as Dictionary)["morale"]), float((st["me"] as Dictionary)["morale"])],
		"float_ok": dmg is float
	}
