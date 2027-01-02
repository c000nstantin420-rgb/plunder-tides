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


## The first event of a kind, or {} — so one failed cut does not abort the run.
func first_of(ev: Array, kind: String) -> Dictionary:
	for e in ev:
		if str((e as Dictionary)["type"]) == kind:
			return e
	return {}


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


## Walks her until she is sounding with at least one iron still in her.
func to_sound_with_iron(w, limit: float = 200.0) -> bool:
	var t: float = 0.0
	while t < limit:
		if w.state() == "sound" and w.attached() > 0:
			return true
		w.step(DT)
		t += DT
	return false


## Walks her into a named state, or gives up after limit seconds.
func wait_state(w, want: String, limit: float = 240.0) -> bool:
	var t: float = 0.0
	while t < limit:
		if w.state() == want:
			return true
		if w.dead() or w.escaped():
			return false
		w.step(DT)
		t += DT
	return false


## One fixed recipe, so two whales of the same seed are driven identically: two
## irons in her, every line cut at 120 s, one iron again, a single line cut at
## 160 s. Three irons rules out a kill, so both runs stay in the fight.
## Determinism for the cut can only be measured through the same recipe.
func cut_recipe(w, seconds: float = 300.0) -> Array:
	var ev: Array = []
	var cut_all: int = 0
	var cut_single: int = 0
	var t: float = 0.0
	while t < seconds:
		if w.state() == "surface" or w.state() == "harpooned":
			if cut_all == 0 and t >= 120.0 and w.attached() >= 2:
				if bool(w.cut_line()["ok"]):
					cut_all = 1
			elif cut_single == 0 and t >= 160.0 and w.attached() >= 1:
				if bool(w.cut_one()["ok"]):
					cut_single = 1
			elif w.attached() < 2 and w.harpoons() < 3:
				w.harpoon(8.0, 3.0)
		ev.append_array(w.step(DT))
		t += DT
	return ev


func _run() -> void:
	# ------------------------------------------------------------ the contract
	ok((Whaling.STATES as Array).size() == 6, "six whale states")
	var st: Array = Whaling.STATES
	ok(st.has("cruise") and st.has("surface") and st.has("dive")
		and st.has("harpooned") and st.has("sound") and st.has("dead"),
		"state names are cruise/surface/dive/harpooned/sound/dead", str(st))
	ok(int(Whaling.HOLD_FLOOR) == 12, "full whale beats a skiff hold (>= 12)")
	# The pod manager's dead-spook ring is 60 m: an iron has to reach past it, or a
	# boat that parks in range makes her run before it can throw.
	ok(near(float(Whaling.HARPOON_RANGE), 90.0, 0.0001), "harpoon range is 90 m (past the 60 m dead ring)")
	ok(float(Whaling.HARPOON_RANGE) > 60.0, "and so a boat can iron a surfaced whale without spooking her")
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
	ok(bool(g.can_harpoon(float(Whaling.HARPOON_RANGE), 4.0)["ok"]), "the full 90 m is a shot")
	ok(str(g.can_harpoon(float(Whaling.HARPOON_RANGE) + 0.01, 3.0)["reason"]) == "out_of_range",
		"90.01 m is out of range", str(g.can_harpoon(float(Whaling.HARPOON_RANGE) + 0.01, 3.0)))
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

	# ========================================================= cutting the lines
	# --- the gate: can_cut()
	var cg = fresh(101)
	var gate0: Dictionary = cg.can_cut()
	ok(not bool(gate0["ok"]) and str(gate0["reason"]) == "no iron",
		"nothing to cut before the first iron", str(gate0))
	ok(int(gate0["attached"]) == 0 and str(gate0["state"]) == "cruise",
		"the refused gate reports what it saw", str(gate0))
	ok(str(cg.cut_line()["reason"]) == "no iron", "cut_line is refused without an iron")
	ok(str(cg.cut_one()["reason"]) == "no iron", "cut_one is refused without an iron")
	ok(cg.state() == "cruise" and cg.attached() == 0, "a refused cut changes nothing")

	# --- cut_line on one iron: every line out, she sounds
	ok(wait_surface(cg), "she surfaces for the cut")
	cg.harpoon(8.0, 3.0)
	var gate1: Dictionary = cg.can_cut()
	ok(bool(gate1["ok"]) and str(gate1["reason"]) == "ready",
		"an iron in her while she is up: the axe is ready", str(gate1))
	ok(cg.attached() == 1 and cg.state() == "harpooned",
		"one iron fast before the cut", cg.state())
	var hp0: float = cg.hp()
	var irons0: int = cg.harpoons()
	var cl: Dictionary = cg.cut_line()
	ok(bool(cl["ok"]) and int(cl["cut"]) == 1, "cut_line cuts the one iron", str(cl))
	ok(cg.attached() == 0, "no iron is left in her", str(cg.attached()))
	ok(cg.state() == "sound", "she sounds at once", cg.state())
	ok(int(cl["remaining"]) == 0 and int(cl["iron_index"]) == 0,
		"the reply names the iron and what is left in her", str(cl))
	var cev: Array = cg.advance(DT, DT)
	ok(types(cev).has("cut"), "the cut is published as an event")
	var ce: Dictionary = first_of(cev, "cut")
	ok(int(ce.get("iron_index", -1)) == 0 and int(ce.get("remaining", -1)) == 0,
		"the event carries iron_index and remaining", str(ce))
	var snds: Array = of_type(cev, "sound")
	ok(snds.size() == 1 and str((snds[0] as Dictionary)["from"]) == "cut",
		"the sounding follows the cut", str(types(cev)))
	ok(near(cg.hp(), hp0, 0.0001) and cg.harpoons() == irons0,
		"the axe drives nothing home: health and irons unchanged")
	ok(not cg.dead() and cg.hits_to_kill() >= 3, "and she is no nearer death")
	ok(str(cg.can_cut()["reason"]) == "no iron", "there is nothing left to cut")
	ok(str(cg.cut_line()["reason"]) == "no iron", "a second cut_line is refused")

	# --- cut_line takes every line out of a full fastening
	var full = fresh(104)
	ok(wait_surface(full), "she surfaces for the full cut")
	land_n(full, mini(3, full.hits_to_kill() - 1))
	var n_full: int = full.attached()
	ok(n_full >= 2, "more than one iron in her", str(n_full))
	var cf: Dictionary = full.cut_line()
	ok(bool(cf["ok"]) and int(cf["cut"]) == n_full and int(cf["iron_index"]) == n_full - 1,
		"cut_line takes every one of them in a single cut", str(cf))
	var cef: Array = full.advance(DT, DT)
	var cfe: Dictionary = first_of(cef, "cut")
	ok(int(cfe.get("remaining", -1)) == 0 and int(cfe.get("count", -1)) == n_full,
		"the event reports every iron cut and none left", str(cfe))
	ok(full.attached() == 0 and full.state() == "sound",
		"she is free and down", full.state())

	# --- the axe's cost: 0.15 recovering to 1.0 over 4 s
	var pen = fresh(102)
	ok(wait_surface(pen), "she surfaces for the penalty")
	land_n(pen, 3)
	ok(near(pen.tow_factor(), 0.25, 0.001), "three irons: 0.75 of drag",
		"%.2f" % pen.tow_factor())
	pen.cut_line()
	ok(pen.attached() == 0 and near(pen.tow_factor(), 1.0, 0.0001),
		"the tow goes with the irons")
	ok(near(pen.speed_factor(), float(Whaling.CUT_PENALTY_FLOOR), 0.001),
		"speed_factor hits the floor the instant the lines part",
		"%.3f" % pen.speed_factor())
	var pen_floor_ok: bool = true
	var monotone: bool = true
	var prev_c: float = pen.cut_factor()
	for i in 40:
		pen.step(0.1)
		var c: float = pen.cut_factor()
		if c < float(Whaling.CUT_PENALTY_FLOOR) - 0.0001:
			pen_floor_ok = false
		if c + 0.0001 < prev_c:
			monotone = false
		prev_c = c
	ok(pen_floor_ok, "the penalty never bites below 0.15")
	ok(monotone, "it only ever recovers")
	ok(near(prev_c, 1.0, 0.001) and near(pen.speed_factor(), 1.0, 0.001),
		"the speed is back to 1.0 four seconds after the cut",
		"%.3f" % pen.speed_factor())
	var halfway: float = float(Whaling.CUT_PENALTY_FLOOR) \
		+ (1.0 - float(Whaling.CUT_PENALTY_FLOOR)) * 0.5
	var mid = fresh(103)
	ok(wait_surface(mid), "she surfaces for the halfway check")
	mid.harpoon(8.0, 3.0)
	mid.cut_line()
	mid.advance(2.0, 0.05)
	ok(near(mid.cut_factor(), halfway, 0.03),
		"the recovery is linear: half the time is half the speed back",
		"%.3f vs %.3f" % [mid.cut_factor(), halfway])

	# --- cut_one: one iron out, the rest stay in her
	var co = fresh(111)
	ok(wait_surface(co), "she surfaces for a single cut")
	land_n(co, 3)
	ok(co.attached() == 3 and near(co.tow_factor(), 0.25, 0.001),
		"three irons fast before the single cut")
	var c1: Dictionary = co.cut_one()
	ok(bool(c1["ok"]) and co.attached() == 2, "cut_one drops exactly one iron", str(c1))
	ok(int(c1["remaining"]) == 2 and int(c1["iron_index"]) == 2,
		"the reply names iron 2 and the two still in her", str(c1))
	ok(near(co.tow_factor(), 0.5, 0.001),
		"the tow penalty steps back exactly one iron", "%.2f" % co.tow_factor())
	ok(co.state() == "harpooned", "she stays fast, she does not sound", co.state())
	ok(near(co.speed_factor(), 0.5 * float(Whaling.CUT_BURST_MULT), 0.02),
		"she surges at 1.35x while the lines settle", "%.3f" % co.speed_factor())
	var cev1: Array = co.advance(DT, DT)
	var ceo: Dictionary = first_of(cev1, "cut_one")
	ok(int(ceo.get("iron_index", -1)) == 2 and int(ceo.get("remaining", -1)) == 2,
		"the cut_one event carries iron_index and remaining", str(ceo))
	ok(not types(cev1).has("cut"), "a single cut reports cut_one, not cut")
	ok(co.provoked() and near(co.strike_chance(), 0.83, 0.0001),
		"a cut is a cut: one line out still leaves her angry")
	co.advance(0.7, 0.1)
	ok(near(co.burst_factor(), 1.0, 0.0001) and near(co.speed_factor(), 0.5, 0.001),
		"the surge lasts half a second, then the tow stands",
		"%.3f" % co.speed_factor())
	land_n(co, 2)
	var c2: Dictionary = co.cut_one()
	ok(bool(c2["ok"]) and co.attached() == 1,
		"cutting one at a time works down to the last iron", str(c2))
	var c3: Dictionary = co.cut_one()
	ok(bool(c3["ok"]) and co.attached() == 0 and int(c3["remaining"]) == 0,
		"the last single cut leaves her free", str(c3))
	ok(str(co.can_cut()["reason"]) == "no iron", "and then there is nothing to cut")

	# --- can_cut refuses while the line is under her
	var sd2 = fresh(121)
	ok(wait_surface(sd2), "she surfaces for the sounding gate")
	land_n(sd2, 3)
	ok(to_sound_with_iron(sd2), "she sounds with irons still in her")
	var gs: Dictionary = sd2.can_cut()
	ok(not bool(gs["ok"]) and str(gs["reason"]) == "already sounding",
		"a sounding whale cannot be cut", str(gs))
	var att_s: int = sd2.attached()
	ok(str(sd2.cut_line()["reason"]) == "already sounding", "cut_line is refused")
	ok(str(sd2.cut_one()["reason"]) == "already sounding", "cut_one is refused")
	ok(sd2.attached() == att_s and sd2.state() == "sound",
		"she keeps every iron and her dive")

	# --- cutting is not a kill
	var kc = fresh(131)
	ok(wait_surface(kc), "she surfaces for the kill-count check")
	kc.harpoon(8.0, 3.0)
	var khp: float = kc.hp()
	var kirons: int = kc.harpoons()
	var kkill: int = kc.hits_to_kill()
	ok(bool(kc.cut_line()["ok"]), "the line is cut")
	var kev: Array = kc.advance(DT, DT)
	ok(near(kc.hp(), khp, 0.0001) and kc.harpoons() == kirons
		and kc.hits_to_kill() == kkill,
		"the kill count does not advance: health, irons and her count stand")
	ok(not kc.dead() and of_type(kev, "dead").size() == 0,
		"no death is booked and no dead event is published")
	ok(not kc.escaped(), "and cutting her free does not book an escape")
	var after: Dictionary = fire_until_dead(kc, 180.0)
	ok(kc.dead(), "a cut whale can still be killed", kc.state())
	ok(types(after["events"]).has("dead"), "and the landing is reported once")

	# --- provocation: +0.15 for 30 s, then nothing
	var pv = fresh(141)
	ok(wait_surface(pv), "she surfaces for the provocation")
	pv.harpoon(8.0, 3.0)
	ok(not pv.provoked() and near(pv.strike_chance(), float(Whaling.STRIKE_CHANCE), 0.0001),
		"before the cut she strikes at the published chance")
	pv.cut_line()
	ok(pv.provoked(), "a cut whale is provoked")
	ok(near(pv.strike_chance() - float(Whaling.STRIKE_CHANCE), 0.15, 0.0001),
		"the strike chance is up by exactly 0.15",
		"%.2f -> %.2f" % [float(Whaling.STRIKE_CHANCE), pv.strike_chance()])
	ok(near(pv.strike_chance(), 0.68 + 0.15, 0.0001), "0.68 plus 0.15 is 0.83",
		"%.2f" % pv.strike_chance())
	ok(near(pv.provoked_time(), float(Whaling.PROVOKED_TIME), 0.001),
		"the window is 30 s from the cut", "%.1f" % pv.provoked_time())
	pv.advance(29.0, 0.1)
	ok(pv.provoked() and near(pv.strike_chance(), 0.83, 0.0001),
		"still angry 29 s on", "%.2f" % pv.strike_chance())
	pv.advance(2.0, 0.1)
	ok(not pv.provoked() and near(pv.strike_chance(), 0.68, 0.0001),
		"and not at all after 30 s", "%.2f" % pv.strike_chance())
	ok(near(pv.provoked_time(), 0.0, 0.0001), "the window has run out")

	# the bonus is a real threshold shift, checked at its exact boundary
	ok(not Whaling.strike_lands(0.70, false), "0.70 misses a calm whale")
	ok(Whaling.strike_lands(0.70, true), "0.70 lands a provoked one")
	ok(Whaling.strike_lands(0.68, false), "the base chance is inclusive at 0.68")
	ok(Whaling.strike_lands(0.83, true), "and inclusive at 0.83 while provoked")
	ok(not Whaling.strike_lands(0.8301, true), "0.8301 is past even the provoked chance")
	ok(not Whaling.strike_lands(NAN, true), "a NaN roll never lands")

	# a strike inside the window carries the provoked chance
	var ps = fresh(142)
	ok(wait_surface(ps), "she surfaces for a strike in the window")
	land_n(ps, 2)
	ok(ps.attached() == 2, "two irons in her before the single cut", str(ps.attached()))
	var cutp: Dictionary = ps.cut_one()
	ok(bool(cutp["ok"]) and ps.state() == "harpooned", "one line out, she stays fast")
	var sr: Dictionary = ps.strike()
	ok(sr.has("chance") and near(float(sr["chance"]), 0.83, 0.0001),
		"her strike carries the provoked chance", str(sr))
	ok(ps.strikes() == 1, "and she does strike", str(ps.strikes()))

	# --- a cut shortens the next surface clock: 25..55 s instead of 60..180
	var ctrl = fresh(161)
	ok(wait_state(ctrl, "dive", 400.0), "a calm whale dives in her own time")
	var calm_iv: float = ctrl.next_interval()
	ok(calm_iv >= float(Whaling.SURFACE_EVERY_MIN)
		and calm_iv <= float(Whaling.SURFACE_EVERY_MAX),
		"a calm whale is due up 60..180 s later", "%.0f" % calm_iv)
	var ang = fresh(162)
	ok(wait_surface(ang), "she surfaces for the angry clock")
	ang.harpoon(8.0, 3.0)
	ok(bool(ang.cut_line()["ok"]), "the lines are cut")
	ok(wait_state(ang, "dive", 240.0), "she goes down again after the cut")
	var angry_iv: float = ang.next_interval()
	ok(angry_iv >= float(Whaling.PROVOKED_SURFACE_MIN) - 0.001
		and angry_iv <= float(Whaling.PROVOKED_SURFACE_MAX) + 0.001,
		"a provoked whale is back up in 25..55 s", "%.0f" % angry_iv)
	ok(angry_iv < calm_iv, "the cut clock is shorter than a calm one",
		"%.0f < %.0f" % [angry_iv, calm_iv])
	ok(angry_iv < float(Whaling.SURFACE_EVERY_MIN),
		"and shorter than any calm gap")
	ok(wait_state(ang, "surface", 200.0), "she comes up on the angry clock")
	ok(wait_state(ang, "dive", 200.0), "and dives a second time")
	var next_iv: float = ang.next_interval()
	ok(next_iv >= float(Whaling.SURFACE_EVERY_MIN)
		and next_iv <= float(Whaling.SURFACE_EVERY_MAX),
		"the angry clock is spent: the next interval is ordinary", "%.0f" % next_iv)

	# --- NaN: nothing poisons the model
	var nw = fresh(171)
	ok(wait_surface(nw), "she surfaces for the NaN checks")
	var t_nan: float = nw.time()
	var st_nan: String = nw.state()
	nw.step(NAN)
	ok(near(nw.time(), t_nan, 0.0001) and nw.state() == st_nan,
		"a NaN frame moves neither clock nor state")
	nw.step(INF)
	ok(near(nw.time(), t_nan, 0.0001) and nw.state() == st_nan,
		"an infinite frame moves neither either")
	var nav: Array = nw.advance(NAN, DT)
	ok(nav.is_empty() and near(nw.time(), t_nan, 0.0001),
		"advance(NaN) returns nothing and does not hang")
	var nhr: Dictionary = nw.harpoon(NAN, NAN)
	ok(not bool(nhr["ok"]) and str(nhr["reason"]) == "bad_input",
		"a NaN iron is refused", str(nhr))
	ok(nw.attached() == 0 and nw.state() == st_nan, "and it does not fasten her")
	var nln: Dictionary = nw.lance(NAN)
	ok(not bool(nln["ok"]) and str(nln["reason"]) == "bad_input",
		"a NaN lance is refused", str(nln))
	ok(near(nw.effective_speed(NAN), 0.0, 0.0001), "a NaN speed makes good nothing")
	ok(near(float(Whaling.yield_for(NAN, 1)["oil"]),
		float(Whaling.yield_for(16.0, 1)["oil"]), 0.0),
		"a NaN length renders like a 16 m whale")
	ok(bool(Whaling.yield_for(NAN)["ok"]) and int(Whaling.yield_for(NAN)["total"]) > 12,
		"and still a prize")
	var nset = Whaling.new(172)
	nset.setup({"seed": 172, "length": NAN, "speed_kn": NAN})
	ok(is_finite(nset.length()) and nset.length() >= 12.0 and nset.length() <= 22.0,
		"a NaN length falls back inside the band", "%.1f" % nset.length())
	ok(is_finite(nset.hp()) and nset.hp() > 0.0, "and her health is still a number",
		"%.1f" % nset.hp())
	ok(is_finite(nw.strike_chance()) and is_finite(nw.cut_factor()),
		"the readouts stay finite")
	nw.harpoon(8.0, 3.0)
	ok(nw.attached() == 1, "the fight carries on after a NaN frame")
	ok(bool(nw.cut_line()["ok"]) and nw.state() == "sound",
		"a cut after a NaN frame still lands")
	nw.step(NAN)
	ok(nw.state() == "sound" and near(nw.speed_factor(), float(Whaling.CUT_PENALTY_FLOOR), 0.001),
		"and the penalty survives it", "%.3f" % nw.speed_factor())

	# --- the cut is deterministic
	var r1 = fresh(187)
	var r2 = fresh(187)
	var er1: Array = cut_recipe(r1)
	var er2: Array = cut_recipe(r2)
	ok("|".join(types(er1)) == "|".join(types(er2)),
		"same seed and recipe, same event sequence", str(types(er1).size()))
	ok(of_type(er1, "cut").size() == 1 and of_type(er2, "cut").size() == 1,
		"both runs cut every line exactly once")
	ok(of_type(er1, "cut_one").size() >= 1 and of_type(er2, "cut_one").size() >= 1,
		"both runs cut a single line", str(of_type(er1, "cut_one").size()))
	var ka: Dictionary = first_of(er1, "cut")
	var kb: Dictionary = first_of(er2, "cut")
	ok(int(ka.get("iron_index", -1)) == int(kb.get("iron_index", -1))
		and int(ka.get("remaining", -1)) == int(kb.get("remaining", -1)),
		"the cut payloads agree", str(ka))
	ok(near(r1.hp(), r2.hp(), 0.0001) and r1.attached() == r2.attached(),
		"same health and same irons at the end")
	ok(near(r1.speed_factor(), r2.speed_factor(), 0.0001)
		and near(r1.strike_chance(), r2.strike_chance(), 0.0001),
		"same speed factor and the same anger")
	ok(near(r1.time(), r2.time(), 0.0001) and r1.state() == r2.state(),
		"same clock and same state")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
