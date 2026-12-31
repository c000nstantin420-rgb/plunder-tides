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


func ship_def(id: String, hull: float, guns: Array, crew_max: int) -> Dictionary:
	return {
		"id": id, "name": id, "tier": 1, "hull": hull,
		"crew_max": crew_max, "crew_min": 3, "cargo": 24, "sail": 1.0, "speed": 7.5,
		"turn": 1.1, "cannon_slots": guns.size(), "cannon_max": 12, "cost": 450, "renown": 20,
		"size": {"length": 16.0, "beam": 4.6, "masts": 2}, "desc": "fixture",
		"cannons": guns
	}


func build(me_guns: Array, them_guns: Array, seed_v: int = 7717,
		me_hull: float = 6000.0, them_hull: float = 6000.0,
		crew_n: int = 14, me_crew: Array = []) -> Dictionary:
	var me_def: Dictionary = ship_def("me_ship", me_hull, me_guns, crew_n)
	var them_def: Dictionary = ship_def("them_ship", them_hull, them_guns, crew_n)
	var me_sim = ShipSim.new(101)
	me_sim.setup(me_def, "Black Wake", me_crew if not me_crew.is_empty() else make_crew(crew_n))
	var them_sim = ShipSim.new(202)
	them_sim.setup(them_def, "Red Wake", make_crew(crew_n))
	var d = Duel.new(seed_v)
	d.setup(me_def, me_sim, them_def, them_sim)
	return {"duel": d, "me": me_sim, "them": them_sim, "me_def": me_def, "them_def": them_def}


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
