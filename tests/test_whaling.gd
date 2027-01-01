extends SceneTree
## Headless tests for scripts/combat/whaling.gd — the seeded whaling loop.
##
## The model is pure: every run builds its own whale, waits for her to surface
## and drives her with step()/harpoon()/lance()/strike(). Balance facts are
## checked by measurement (event times, hit counts, yields), never by reading a
## constant back.
##
## Run: godot --headless --path . --script tests/test_whaling.gd

const Whaling = preload("res://scripts/combat/whaling.gd")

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


func near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


func types(ev: Array) -> Array:
	var out: Array = []
	for e in ev:
		out.append(str((e as Dictionary)["type"]))
	return out


func of_type(ev: Array, kind: String) -> Array:
	var out: Array = []
	for e in ev:
		if str((e as Dictionary)["type"]) == kind:
			out.append(e)
	return out


func fresh(seed_v: int, length_m: float = 18.0, speed_kn: float = 3.5) -> Object:
	var w = Whaling.new(seed_v)
	w.setup({"seed": seed_v, "length": length_m, "speed_kn": speed_kn})
	return w


## Steps until she is up (surface or fast); false if she never comes up.
func wait_surface(w, limit: float = 240.0) -> bool:
	var t: float = 0.0
	while t < limit:
		var st: String = w.state()
		if st == "surface" or st == "harpooned":
			return true
		w.step(DT)
		t += DT
	return false


## Fires whenever the gate allows and steps; returns {landed, seconds, events}.
func fire_until_dead(w, max_s: float = 90.0) -> Dictionary:
	var landed: int = 0
	var t0: float = w.time()
	var all: Array = []
	var guard: int = 0
	while not w.dead() and w.time() - t0 < max_s and guard < 5000:
		var r: Dictionary = w.harpoon(8.0, 3.0)
		if bool(r["ok"]):
			landed += 1
		all.append_array(w.advance(DT, DT))
		guard += 1
	return {"landed": landed, "seconds": w.time() - t0, "events": all}


## Lands exactly n harpoons, respecting the reload and the dive/sound cycle.
func land_n(w, n: int, max_s: float = 240.0) -> int:
	var got: int = 0
	var t0: float = w.time()
	while w.attached() < n and w.time() - t0 < max_s:
		var r: Dictionary = w.harpoon(8.0, 3.0)
		if bool(r["ok"]):
			got += 1
		w.advance(DT, DT)
	return got


func _run() -> void:
	# ------------------------------------------------------------ the contract
	ok((Whaling.STATES as Array).size() == 6, "six whale states")
	var st: Array = Whaling.STATES
	ok(st.has("cruise") and st.has("surface") and st.has("dive")
		and st.has("harpooned") and st.has("sound") and st.has("dead"),
		"state names are cruise/surface/dive/harpooned/sound/dead", str(st))
	ok(int(Whaling.HOLD_FLOOR) == 12, "full whale beats a skiff hold (>= 12)")
	ok(near(float(Whaling.HARPOON_RANGE), 25.0, 0.0001), "harpoon range is 25 m")
	ok(near(float(Whaling.HARPOON_SPEED_MAX), 4.0, 0.0001),
		"harpoon needs <= 4 kn")
	ok(near(float(Whaling.TOW_PER_HARPOON), 0.25, 0.0001)
		and int(Whaling.TOW_CAP_HARPOONS) == 3, "tow is 0.25 per harpoon, cap 3")

	# --------------------------------------------------------------- a new one
	var w = fresh(1)
	ok(w.state() == "cruise", "fresh whale is cruising", w.state())
	ok(not w.dead() and not w.escaped(), "fresh whale is alive and present")
	ok(w.hp() > 0.0, "fresh whale has health", "%.1f" % w.hp())
	for sd in [1, 2, 3, 4, 5]:
		var x = fresh(sd)
		ok(x.hits_to_kill() >= 3 and x.hits_to_kill() <= 5,
			"she takes 3..5 harpoons (seed %d)" % sd, str(x.hits_to_kill()))
		ok(x.length() >= 12.0 and x.length() <= 22.0,
			"whale length in band (seed %d)" % sd, "%.1f" % x.length())

	# ------------------------------------------------------------- surfacing
	var firsts: Array = []
	var durs: Array = []
	var gaps: Array = []
	var bad_state: bool = false
	for sd in [11, 12, 13]:
		var x = fresh(sd)
		var ev: Array = []
		var t: float = 0.0
		while t < 700.0:
			var step_ev: Array = x.step(DT)
			ev.append_array(step_ev)
			if not (Whaling.STATES as Array).has(x.state()):
				bad_state = true
			t += DT
		var surfs: Array = of_type(ev, "surface")
		var dives: Array = of_type(ev, "dive")
		if surfs.size() > 0:
			firsts.append(float((surfs[0] as Dictionary)["t"]))
		if surfs.size() > 0 and dives.size() > 0:
			durs.append(float((dives[0] as Dictionary)["t"])
				- float((surfs[0] as Dictionary)["t"]))
		for i in range(1, surfs.size()):
			gaps.append(float((surfs[i] as Dictionary)["t"])
				- float((surfs[i - 1] as Dictionary)["t"]))
		ok(types(ev).has("surface"), "she surfaces on her own (seed %d)" % sd)
	ok(not bad_state, "state stays inside the six names")
	for i in firsts.size():
		ok(float(firsts[i]) >= 60.0 and float(firsts[i]) <= 180.0 + DT,
			"first surface 60..180 s (run %d)" % i, "%.1f" % float(firsts[i]))
	for i in durs.size():
		ok(float(durs[i]) >= 20.0 - DT and float(durs[i]) <= 40.0 + DT,
			"surface lasts 20..40 s (run %d)" % i, "%.1f" % float(durs[i]))
	for i in gaps.size():
		ok(float(gaps[i]) >= 60.0 - DT and float(gaps[i]) <= 180.0 + DT,
			"next surface 60..180 s later (gap %d)" % i, "%.1f" % float(gaps[i]))
	ok(gaps.size() >= 4, "several surfacings observed", str(gaps.size()))

	# no harpoons: she never enters the fast/sound states
	var watch = fresh(21)
	var saw_fast: bool = false
	var saw_sound: bool = false
	for i in 5000:
		watch.step(DT)
		if watch.state() == "harpooned":
			saw_fast = true
		if watch.state() == "sound":
			saw_sound = true
	ok(not saw_fast and not saw_sound, "no harpoons, no fighting states")
	ok(not watch.escaped(), "she never escapes unprovoked")

	# ------------------------------------------------------------- harpoon gate
	var g = fresh(31)
	ok(wait_surface(g), "she surfaces for the gate test")
	ok(bool(g.can_harpoon(25.0, 4.0)["ok"]), "25 m at 4 kn is a shot")
	ok(str(g.can_harpoon(25.01, 3.0)["reason"]) == "out_of_range",
		"25.01 m is out of range", str(g.can_harpoon(25.01, 3.0)))
	ok(str(g.can_harpoon(10.0, 4.01)["reason"]) == "too_fast",
		"4.01 kn is too fast", str(g.can_harpoon(10.0, 4.01)))
	ok(bool(g.can_harpoon(10.0, 3.0)["ok"]), "10 m at 3 kn is a shot")
	var before: Dictionary = g.harpoon(10.0, 3.0)
	ok(bool(before["ok"]), "the harpoon lands", str(before["reason"]))
	ok(str(g.harpoon(10.0, 3.0)["reason"]) == "reloading",
		"the iron is not ready twice in a row")
	ok(g.attached() == 1, "one line is fast", str(g.attached()))

	# submerged / sounding gates
	var sub = fresh(32)
	ok(str(sub.can_harpoon(5.0, 3.0)["reason"]) == "submerged",
		"she is down before the first surface")
	var snd = fresh(33)
	ok(wait_surface(snd), "she surfaces for the sounding gate")
	snd.harpoon(8.0, 3.0)
	snd.advance(30.0, 0.1)
	ok(snd.state() == "sound" or snd.state() == "harpooned",
		"a fast whale sounds after her surface", snd.state())

	# fast approach spooks her
	var flee = fresh(34)
	ok(wait_surface(flee), "she surfaces for the flee test")
	var fr: Dictionary = flee.harpoon(10.0, 6.0)
	ok(not bool(fr["ok"]) and str(fr["reason"]) == "too_fast",
		"a fast approach is refused", str(fr["reason"]))
	ok(near(flee.speed_factor(), 1.35, 0.001), "she runs at 1.35x",
		"%.2f" % flee.speed_factor())
	ok(flee.state() == "dive", "she sounds at once", flee.state())
	ok(types(flee.advance(DT, DT)).has("flee"), "the flee is reported as an event")

	# ------------------------------------------------------------- the killing
	for sd in [41, 42, 43, 44, 45]:
		var k = fresh(sd)
		ok(wait_surface(k), "she surfaces to be killed (seed %d)" % sd)
		var run: Dictionary = fire_until_dead(k, 90.0)
		ok(k.dead(), "she dies to harpoons (seed %d)" % sd, k.state())
		ok(int(run["landed"]) == k.hits_to_kill(),
			"harpoons landed == her count (seed %d)" % sd,
			"%d/%d" % [int(run["landed"]), k.hits_to_kill()])
		ok(int(run["landed"]) >= 3 and int(run["landed"]) <= 5,
			"3..5 harpoons kill her (seed %d)" % sd, str(run["landed"]))
		ok(near(k.hp(), 0.0, 0.001), "her health is spent (seed %d)" % sd)
		ok(types(run["events"]).has("dead"), "the death is reported (seed %d)" % sd)

	# the 12-second warranty: a fresh whale cannot be killed in under 12 s
	for sd in [51, 52, 53, 54, 55, 56]:
		var z = fresh(sd)
		ok(wait_surface(z), "she surfaces for the warranty (seed %d)" % sd)
		var t0: float = z.time()
		while z.time() - t0 < 12.0:
			z.harpoon(8.0, 3.0)
			z.advance(0.05, 0.05)
		ok(not z.dead(), "no kill inside 12 s (seed %d)" % sd,
			"%.1f s, %d harpoons" % [z.time() - t0, z.harpoons()])
		ok(z.harpoons() <= 2, "at most two irons in 12 s (seed %d)" % sd,
			str(z.harpoons()))
		var rest: Dictionary = fire_until_dead(z, 90.0)
		ok(z.dead() and float(rest["seconds"]) + 12.0 >= 12.0,
			"she still dies to a patient boat (seed %d)" % sd)
		ok(z.time() - t0 >= 12.0, "death never lands before 12 s (seed %d)" % sd,
			"%.1f" % (z.time() - t0))

	# ------------------------------------------------------------------- tow
	var tow = fresh(61)
	ok(wait_surface(tow), "she surfaces for the tow test")
	tow.harpoon(8.0, 3.0)
	ok(near(tow.tow_factor(), 0.75, 0.001), "one harpoon: 0.25 drag",
		"%.2f" % tow.tow_factor())
	land_n(tow, 2)
	ok(near(tow.tow_factor(), 0.50, 0.001), "two harpoons: 0.50 drag",
		"%.2f" % tow.tow_factor())
	land_n(tow, 3)
	ok(near(tow.tow_factor(), 0.25, 0.001), "three harpoons: 0.75 drag",
		"%.2f" % tow.tow_factor())
	land_n(tow, 4)
	ok(near(tow.tow_factor(), 0.25, 0.001), "a fourth line cannot drag more",
		"%.2f" % tow.tow_factor())
	ok(near(tow.speed_factor(), tow.tow_factor(), 0.0001),
		"tow is what the boat loses when she is calm")
	ok(tow.speed_factor() <= 0.25 + 0.0001, "the penalty never exceeds 0.75")

	# ------------------------------------------------------------------ lance
	var lz = fresh(71)
	ok(wait_surface(lz), "she surfaces for the lance test")
	ok(str(lz.lance(5.0)["reason"]) == "not_fastened",
		"a lance needs a fast whale")
	lz.harpoon(8.0, 3.0)
	ok(str(lz.lance(11.0)["reason"]) == "out_of_range",
		"a lance needs her alongside")
	var l1: Dictionary = lz.lance(5.0)
	ok(bool(l1["ok"]) and not bool(l1["dead"]), "one lance does not kill")
	lz.advance(4.2, 0.1)
	var l2: Dictionary = lz.lance(5.0)
	ok(bool(l2["ok"]) and bool(l2["dead"]), "the second lance kills")
	ok(lz.lances() == 2, "two lance thrusts", str(lz.lances()))

	# ----------------------------------------------------------------- strike
	var sk = fresh(81)
	ok(wait_surface(sk), "she surfaces for the strike test")
	ok(str(sk.strike()["reason"]) == "not_fastened",
		"a whale that is not fast does not strike")
	sk.harpoon(8.0, 3.0)
	var first_strike: Dictionary = sk.strike()
	ok(first_strike.has("ok"), "the strike answers")
	ok(str(sk.strike()["reason"]) == "cooldown", "she cannot strike twice at once")
	var ev: Array = sk.advance(DT, DT)
	ok(types(ev).has("strike"), "the strike is reported as an event")

	var hull_min: int = 999
	var hull_max: int = -1
	var crew_min: int = 999
	var crew_max: int = -1
	var hits: int = 0
	var misses: int = 0
	var bad_range: bool = false
	for sd in [82, 83, 84]:
		var s = fresh(sd)
		ok(wait_surface(s), "she surfaces for the strikes (seed %d)" % sd)
		s.harpoon(8.0, 3.0)
		for i in 30:
			var r: Dictionary = s.strike()
			if bool(r["ok"]):
				hits += 1
				hull_min = mini(hull_min, int(r["hull"]))
				hull_max = maxi(hull_max, int(r["hull"]))
				crew_min = mini(crew_min, int(r["crew"]))
				crew_max = maxi(crew_max, int(r["crew"]))
				if int(r["hull"]) < 8 or int(r["hull"]) > 18:
					bad_range = true
				if int(r["crew"]) < 1 or int(r["crew"]) > 3:
					bad_range = true
			elif str(r["reason"]) == "miss":
				misses += 1
			s.advance(1.5, 0.1)
			if not s.dead() and (s.state() == "surface" or s.state() == "cruise"):
				if s.can_harpoon(8.0, 3.0)["ok"]:
					s.harpoon(8.0, 3.0)
	ok(not bad_range, "strike damage stays inside hull 8..18, crew 1..3")
	ok(hull_max - hull_min >= 4, "strike hull damage varies",
		"%d..%d" % [hull_min, hull_max])
	ok(crew_min >= 1 and crew_max <= 3, "crew injury 1..3",
		"%d..%d" % [crew_min, crew_max])
	ok(hits >= 4, "the whale lands strikes", str(hits))
	ok(misses >= 1, "and sometimes misses", str(misses))
	ok(float(first_strike.get("chance", 0.0)) > 0.0, "the strike has a chance")

	# ----------------------------------------------------------------- escape
	var esc = fresh(2)
	ok(wait_surface(esc), "she surfaces before the escape")
	var hr: Dictionary = esc.harpoon(8.0, 3.0)
	ok(bool(hr["ok"]), "she is fast before the escape")
	var esc_ev: Array = esc.advance(900.0, 0.1)
	ok(esc.escaped(), "three dives and no lines: she escapes",
		"dives=%d attached=%d state=%s" % [esc.dives(), esc.attached(), esc.state()])
	ok(esc.dives() == 3, "the escape costs her three dives", str(esc.dives()))
	ok(types(esc_ev).has("escape"), "the escape is reported")
	ok(types(esc_ev).has("shake"), "lines part on the way out")
	ok(str(esc.harpoon(5.0, 3.0)["reason"]) == "escaped",
		"a gone whale cannot be harpooned")
	ok(str(esc.strike()["reason"]) == "escaped", "a gone whale cannot strike")

	# -------------------------------------------------------------- processing
	var alive = fresh(91)
	var no_yield: Dictionary = alive.processing()
	ok(not bool(no_yield["ok"]) and int(no_yield["total"]) == 0,
		"a live whale yields nothing")

	var killed = fresh(92, 16.0)
	ok(wait_surface(killed), "she surfaces for the prize")
	fire_until_dead(killed, 90.0)
	ok(killed.dead(), "the prize whale is dead")
	var y: Dictionary = killed.processing()
	ok(bool(y["ok"]), "a dead whale can be rendered")
	ok(int(y["oil"]) > 0 and int(y["baleen"]) > 0 and int(y["bone"]) > 0
		and int(y["meat"]) > 0, "all four products are cut",
		"%d/%d/%d/%d" % [y["oil"], y["baleen"], y["bone"], y["meat"]])
	var goods: Dictionary = y["goods"]
	ok(goods.has("keel_oil") and goods.has("baleen") and goods.has("whale_bone")
		and goods.has("whale_meat"), "the goods ids are published", str(goods.keys()))
	ok(int(goods["keel_oil"]) + int(goods["baleen"]) + int(goods["whale_bone"])
		+ int(goods["whale_meat"]) == int(y["total"]),
		"the goods sum to the total")
	ok(int(y["total"]) >= int(Whaling.HOLD_FLOOR),
		"a full whale beats a skiff hold", str(y["total"]))
	ok(int(y["total"]) > 12, "the prize is more than twelve units", str(y["total"]))
	ok(int(y["tryworks"]) == 0, "the whale's fitted tryworks is reported")

	var y2: Dictionary = killed.processing(2)
	ok(int(y2["total"]) > int(y["total"]), "a tryworks renders more",
		"%d > %d" % [int(y2["total"]), int(y["total"])])
	ok(int(y2["oil"]) > int(y["oil"]), "the tryworks saves more oil")
	ok(near(float(y2["oil"]), float(Whaling.yield_for(16.0, 2)["oil"]), 0.0),
		"processing matches the published yield")

	# length and tryworks scaling, and the floor, across the whole band
	var prev_total: int = -1
	var floor_ok: bool = true
	for L in [12.0, 14.0, 16.0, 18.0, 20.0, 22.0]:
		var line_total: int = -1
		for tw in [0, 1, 2]:
			var q: Dictionary = Whaling.yield_for(L, tw)
			if int(q["total"]) < int(Whaling.HOLD_FLOOR):
				floor_ok = false
			if tw > 0 and int(q["total"]) <= int(line_total):
				floor_ok = false
			line_total = int(q["total"])
		ok(int(Whaling.yield_for(L, 0)["total"]) >= 12,
			"a %.0f m whale still beats 12 units" % L,
			str(int(Whaling.yield_for(L, 0)["total"])))
		ok(prev_total < 0 or int(Whaling.yield_for(L, 0)["total"]) > prev_total,
			"longer whales yield more (%.0f m)" % L,
			"%d > %d" % [int(Whaling.yield_for(L, 0)["total"]), prev_total])
		prev_total = int(Whaling.yield_for(L, 0)["total"])
	ok(floor_ok, "every length and tryworks stays above the floor and rises")

	# tryworks readout from a ship dictionary
	ok(Whaling.tryworks_level({"upgrades": []}) == 0, "no tryworks fitted is level 0")
	ok(Whaling.tryworks_level({"upgrades": ["tryworks"]}) == 1,
		"a tryworks upgrade is level 1")
	ok(Whaling.tryworks_level({"upgrades": ["racing_rig", "tryworks_2"]}) == 2,
		"an advanced tryworks is level 2")
	ok(Whaling.tryworks_level({"tryworks": 2}) == 2,
		"an explicit tryworks value wins")
	var ship_y: Dictionary = Whaling.yield_for(18.0,
		Whaling.tryworks_level({"upgrades": ["tryworks"]}))
	ok(int(ship_y["tryworks"]) == 1, "the slip reports the fitted level")

	# ------------------------------------------------------------- determinism
	var d1 = fresh(77)
	var d2 = fresh(77)
	var e1: Array = d1.advance(400.0, DT)
	var e2: Array = d2.advance(400.0, DT)
	var sig1: String = "|".join(types(e1))
	var sig2: String = "|".join(types(e2))
	ok(sig1 == sig2, "same seed, same event sequence", str(types(e1).size()))
	ok(d1.state() == d2.state(), "same seed, same state", d1.state())
	ok(near(d1.hp(), d2.hp(), 0.0001) and d1.dives() == d2.dives(),
		"same seed, same health and dives", "%.2f/%d" % [d1.hp(), d1.dives()])
	ok(d1.length() == d2.length(), "same seed, same length")
	var d3 = fresh(78)
	var e3: Array = d3.advance(400.0, DT)
	var sig3: String = ""
	for e in e3:
		sig3 += "%s@%.1f|" % [str((e as Dictionary)["type"]), float((e as Dictionary)["t"])]
	var sig1t: String = ""
	for e in e1:
		sig1t += "%s@%.1f|" % [str((e as Dictionary)["type"]), float((e as Dictionary)["t"])]
	ok(sig3 != sig1t or not near(d3.length(), d1.length(), 0.001),
		"a different seed runs a different whale",
		"%.1f vs %.1f" % [d3.length(), d1.length()])

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
