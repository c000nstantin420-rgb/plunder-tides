extends SceneTree
## Landing parties: fit, dispatch, step (ambushes, wounds, deaths, returns and loot).
## Run: godot --headless --path . --script tests/test_expedition.gd

const Expedition = preload("res://scripts/quest/expedition.gd")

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

func is_ascii_text(v) -> bool:
	if typeof(v) != TYPE_STRING:
		return false
	var s: String = v
	if s.strip_edges() == "":
		return false
	for i in s.length():
		var c: int = s.unicode_at(i)
		if c < 32 or c > 126:
			return false
	return true

func rng_with(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r

func uses_global_rng(src: String) -> bool:
	var re := RegEx.new()
	re.compile("(^|[^.\\w])(randf|randi|randf_range|randi_range|rand_from_seed|randomize)\\s*\\(")
	return re.search(src) != null

func make_crew(n: int, fighter: float = 0.4) -> Array:
	var out: Array = []
	for i in n:
		out.append({
			"id": "c_%04d" % (i + 1),
			"name": "Hand %d" % (i + 1),
			"archetype": "deckhand",
			"skills": {"sailor": 0.5, "gunner": 0.2, "carpenter": 0.2, "fighter": fighter, "cook": 0.1, "charisma": 0.2},
			"health": 1.0,
			"dead": false,
			"trait": "steady"
		})
	return out

func ship_full() -> Dictionary:
	return {"def_id": "sloop", "hull": 140.0, "hull_max": 140.0, "crew_berths": 5}

func sig(exp: Dictionary) -> String:
	var r: Dictionary = exp.get("result", {})
	return "%s|%.3f|%d|%s|%d|%d|%d|%s" % [
		str(exp.get("state", "")), float(exp.get("eta_hours", 0.0)), int(exp.get("result", {}).get("gold", -1)),
		str(r.get("goods", {})), int(r.get("prisoners", 0)), int(r.get("wounded", 0)),
		int(r.get("slain", 0)), str(r.get("revealed", []))
	]

func rng_ctx(danger: float, ammo: bool = false, traits: Array = []) -> Dictionary:
	return {"danger": danger, "has_ammo": ammo, "traits": traits}

func _run() -> void:
	var E = Expedition.new()
	var crew := make_crew(8)

	# --- fit ----------------------------------------------------------------
	var f1: Dictionary = E.fit(crew, ship_full())
	ok(f1.has("ok") and f1.has("reason") and f1.has("allowed"), "fit has contract keys")
	ok(bool(f1["ok"]) == true, "fit ok with a healthy crew and hull", str(f1))
	ok(int(f1["allowed"]) == 5, "fit allowed = min(6, 8, 5 berths)", str(f1["allowed"]))
	ok(f1["reason"] == "", "fit reason empty when ok", str(f1["reason"]))

	var big_berths := ship_full()
	big_berths["crew_berths"] = 20
	var f_cap: Dictionary = E.fit(make_crew(20), big_berths)
	ok(int(f_cap["allowed"]) == 6, "fit caps the party at 6", str(f_cap["allowed"]))
	ok(bool(f_cap["ok"]) == true, "fit ok with 20 hands and 20 berths")

	var small := ship_full()
	small["crew_berths"] = 3
	var f_small: Dictionary = E.fit(crew, small)
	ok(int(f_small["allowed"]) == 3, "fit obeys 3 berths", str(f_small["allowed"]))
	ok(bool(f_small["ok"]) == true, "fit ok with 3 berths")

	var one_berth := ship_full()
	one_berth["crew_berths"] = 1
	var f_one: Dictionary = E.fit(crew, one_berth)
	ok(bool(f_one["ok"]) == false, "fit refuses with one berth")
	ok(f_one["reason"] == "no_berths", "fit reason no_berths", str(f_one["reason"]))
	ok(int(f_one["allowed"]) == 1, "fit allowed reports the real cap 1", str(f_one["allowed"]))

	var zero_berth := ship_full()
	zero_berth["crew_berths"] = 0
	ok(bool(E.fit(crew, zero_berth)["ok"]) == false, "fit refuses with zero berths")

	# empty / dead / barely alive crews
	var f_empty: Dictionary = E.fit([], ship_full())
	ok(bool(f_empty["ok"]) == false, "fit refuses empty crew")
	ok(f_empty["reason"] == "need_two_hands", "fit reason need_two_hands", str(f_empty["reason"]))
	ok(int(f_empty["allowed"]) == 0, "fit allowed 0 with empty crew")

	var dead_crew := make_crew(4)
	for m in dead_crew:
		m["dead"] = true
		m["health"] = 0.0
	var f_dead: Dictionary = E.fit(dead_crew, ship_full())
	ok(bool(f_dead["ok"]) == false, "fit refuses an all-dead crew")
	ok(int(f_dead["allowed"]) == 0, "fit counts no dead men", str(f_dead["allowed"]))

	var hurt_crew := make_crew(4)
	for m in hurt_crew:
		m["health"] = 0.0
	var f_hurt: Dictionary = E.fit(hurt_crew, ship_full())
	ok(bool(f_hurt["ok"]) == false, "fit ignores men at zero health without the dead flag")
	ok(int(f_hurt["allowed"]) == 0, "zero-health men do not count", str(f_hurt["allowed"]))

	var single := make_crew(1)
	var f_single: Dictionary = E.fit(single, ship_full())
	ok(bool(f_single["ok"]) == false, "fit refuses a single hand")
	ok(int(f_single["allowed"]) == 1, "fit reports allowed 1 for a single hand", str(f_single["allowed"]))
	var two := make_crew(2)
	var f_two: Dictionary = E.fit(two, ship_full())
	ok(bool(f_two["ok"]) == true and int(f_two["allowed"]) == 2, "fit allows exactly two hands")
	var mixed := make_crew(4)
	mixed[0]["dead"] = true
	mixed[0]["health"] = 0.0
	var f_mixed: Dictionary = E.fit(mixed, ship_full())
	ok(int(f_mixed["allowed"]) == 3, "fit skips the dead man", str(f_mixed["allowed"]))
	ok(bool(f_mixed["ok"]) == true, "fit still ok with three living hands")

	# hull thresholds
	var hull_exact := {"hull": 28.0, "hull_max": 140.0, "crew_berths": 5}
	var f_hull_ok: Dictionary = E.fit(crew, hull_exact)
	ok(bool(f_hull_ok["ok"]) == true, "fit allows a landing party at exactly 20 % hull")
	var hull_low := {"hull": 27.0, "hull_max": 140.0, "crew_berths": 5}
	var f_hull_low: Dictionary = E.fit(crew, hull_low)
	ok(bool(f_hull_low["ok"]) == false, "fit refuses at 19 % hull")
	ok(f_hull_low["reason"] == "hull_fractured", "fit reason hull_fractured", str(f_hull_low["reason"]))
	ok(is_ascii_text(f_hull_low["reason"]), "fit reason is ASCII", str(f_hull_low["reason"]))
	ok(bool(E.fit(crew, {"hull": 140.0, "hull_max": 0.0, "crew_berths": 5})["ok"]) == false, "fit refuses when hull_max is 0")
	ok(bool(E.fit(crew, {"hull": NAN, "hull_max": NAN, "crew_berths": 5})["ok"]) == false, "fit refuses NaN hull")
	ok(bool(E.fit(crew, {"hull": 140.0, "hull_max": 140.0, "crew_berths": NAN})["ok"]) == false, "fit refuses NaN berths")
	# berths derived from crew_max when crew_berths is absent (sloop crew_max 14 -> 5)
	var no_berth_key := {"hull": 140.0, "hull_max": 140.0, "crew_max": 14}
	ok(int(E.fit(crew, no_berth_key)["allowed"]) == 5, "fit derives berths from crew_max", str(E.fit(crew, no_berth_key)["allowed"]))
	ok(int(E.fit(crew, {"hull": 140.0, "hull_max": 140.0})["allowed"]) == 6, "fit defaults to 6 berths with no ship fit data")
	ok(bool(E.fit(crew, {})["ok"]) == false, "fit refuses a ship with no hull data")
	ok(bool(E.fit(crew, {"hull": 140.0, "hull_max": 140.0, "crew_berths": 5, "hull_frac": 0.1})["ok"]) == true, "fit ignores stray hull_frac keys")
	ok(int(E.fit(make_crew(3), ship_full())["allowed"]) == 3, "fit allowed follows living count when berths are plenty")
	ok(bool(E.fit([{"id": "x"}], ship_full())["ok"]) == false, "fit tolerates crew members without health fields")
	ok(int(E.fit([{"id": "x"}, {"id": "y"}], ship_full())["allowed"]) == 2, "fit treats members without health as alive")

	# --- dispatch -----------------------------------------------------------
	var rng := rng_with(555)
	var exp: Dictionary = E.dispatch(crew, [0, 1, 2], Vector2(300.0, 400.0), [], rng)
	for key in ["id", "members", "left_day", "eta_hours", "state", "pos", "gear"]:
		ok(exp.has(key), "dispatch has key " + key)
	ok(exp["state"] == "out", "dispatch state is 'out'")
	ok(exp["members"].size() == 3, "dispatch keeps three members", str(exp["members"].size()))
	ok(exp["pos"] == Vector2(300.0, 400.0), "dispatch keeps the landing pos")
	ok(is_ascii_text(str(exp["id"])), "dispatch id is text", str(exp["id"]))
	ok(str(exp["id"]).begins_with("exp_"), "dispatch id prefix exp_")
	ok(str(exp["id"]).length() == 8, "dispatch id zero padded to exp_0000", str(exp["id"]))
	ok(str(exp["id"]).substr(4).is_valid_int(), "dispatch id digits parse", str(exp["id"]))
	ok(float(exp["eta_hours"]) >= 2.0 and float(exp["eta_hours"]) <= 8.0, "dispatch eta in 2..8", str(exp["eta_hours"]))
	ok(absf(float(exp["left_day"])) < 0.0001, "dispatch left_day defaults to 0")
	var exp_day: Dictionary = E.dispatch(crew, [0, 1], Vector2.ZERO, [], rng_with(1), 12.5)
	ok(absf(float(exp_day["left_day"]) - 12.5) < 0.0001, "dispatch records the day when given", str(exp_day["left_day"]))
	ok(exp["members"][0].has("health") and exp["members"][0].has("dead"), "dispatched members carry health and dead flags")
	ok(exp["members"][0]["health"] == 1.0 and exp["members"][0]["dead"] == false, "dispatched members start healthy and alive")
	ok(exp["members"][0]["id"] == "c_0001", "dispatch keeps member ids", str(exp["members"][0]["id"]))

	# copies, not aliases
	exp["members"][0]["health"] = 0.1
	ok(float(crew[0]["health"]) == 1.0, "dispatch hands out copies, not aliases")

	# duplicate and invalid indices
	var dup: Dictionary = E.dispatch(crew, [1, 1, 1, 2], Vector2.ZERO, [], rng_with(9))
	ok(dup["members"].size() == 2, "duplicate index dispatched once", str(dup["members"].size()))
	ok(dup["members"][0]["id"] == "c_0002" and dup["members"][1]["id"] == "c_0003", "duplicate keeps the first occurrence")
	var bad: Dictionary = E.dispatch(crew, [-1, 99, 1000, 0], Vector2.ZERO, [], rng_with(9))
	ok(bad["members"].size() == 1, "out-of-range indices are dropped", str(bad["members"].size()))
	ok(bad["members"][0]["id"] == "c_0001", "surviving valid index survives")
	var none: Dictionary = E.dispatch(crew, [], Vector2.ZERO, [], rng_with(9))
	ok(none["members"].size() == 0, "empty index list gives an empty party")
	ok(bool(none["ok"]) == false, "empty party is flagged ok=false")
	ok(none["state"] == "out" and none.has("id"), "empty party still has the dispatch shape")
	var dead_src := make_crew(3)
	dead_src[1]["dead"] = true
	dead_src[1]["health"] = 0.0
	var skip_dead: Dictionary = E.dispatch(dead_src, [0, 1, 2], Vector2.ZERO, [], rng_with(9))
	ok(skip_dead["members"].size() == 2, "dead crew index is not dispatched", str(skip_dead["members"].size()))
	ok(skip_dead["members"][1]["id"] == "c_0003", "dead index skipped, later index kept")
	var junk: Dictionary = E.dispatch(crew, [0, "x", null, 1], Vector2.ZERO, [], rng_with(9))
	ok(junk["members"].size() == 2, "non-numeric indices dropped", str(junk["members"].size()))
	var dup2: Dictionary = E.dispatch(crew, [0, 0], Vector2.ZERO, [], rng_with(9))
	ok(dup2["indices"].size() == 1, "indices list records no duplicates", str(dup2["indices"].size()))

	# eta: bounds, distance, gear, determinism
	var eta_all_ok := true
	var eta_lo := 99.0
	var eta_hi := -1.0
	for i in 60:
		var p := Vector2(float(i) * 40.0, float(i) * -25.0)
		var e: Dictionary = E.dispatch(crew, [0, 1, 2, 3], p, ["rope", "lantern"], rng_with(1000 + i))
		var eta: float = float(e["eta_hours"])
		if eta < 2.0 or eta > 8.0:
			eta_all_ok = false
		eta_lo = minf(eta_lo, eta)
		eta_hi = maxf(eta_hi, eta)
	ok(eta_all_ok, "60 dispatches: eta inside 2..8", "lo=%.2f hi=%.2f" % [eta_lo, eta_hi])
	ok(eta_lo <= 2.3 and eta_hi >= 7.5, "60 dispatches: eta spans the range", "lo=%.2f hi=%.2f" % [eta_lo, eta_hi])
	var eta_nan: Dictionary = E.dispatch(crew, [0, 1], Vector2(NAN, NAN), [], rng_with(3))
	ok(float(eta_nan["eta_hours"]) >= 2.0 and float(eta_nan["eta_hours"]) <= 8.0, "NaN land_pos still gives a sane eta", str(eta_nan["eta_hours"]))
	ok(eta_nan["pos"] == Vector2.ZERO, "NaN land_pos sanitised")
	var eta_inf: Dictionary = E.dispatch(crew, [0, 1], Vector2(INF, 0.0), [], rng_with(3))
	ok(float(eta_inf["eta_hours"]) <= 8.0, "INF land_pos clamps eta to 8", str(eta_inf["eta_hours"]))
	var near: Dictionary = E.dispatch(crew, [0, 1], Vector2(50.0, 0.0), [], rng_with(77))
	var far: Dictionary = E.dispatch(crew, [0, 1], Vector2(1400.0, 0.0), [], rng_with(77))
	ok(float(far["eta_hours"]) > float(near["eta_hours"]), "farther landing takes longer", "near=%.2f far=%.2f" % [float(near["eta_hours"]), float(far["eta_hours"])])
	var plain: Dictionary = E.dispatch(crew, [0, 1], Vector2(500.0, 300.0), [], rng_with(88))
	var roped: Dictionary = E.dispatch(crew, [0, 1], Vector2(500.0, 300.0), ["rope"], rng_with(88))
	ok(float(roped["eta_hours"]) < float(plain["eta_hours"]), "rope shortens the trip", "%.2f vs %.2f" % [float(roped["eta_hours"]), float(plain["eta_hours"])])
	var grapnel: Dictionary = E.dispatch(crew, [0, 1], Vector2(500.0, 300.0), ["grapnel"], rng_with(88))
	ok(float(grapnel["eta_hours"]) < float(plain["eta_hours"]), "grapnel shortens the trip")
	var shovel: Dictionary = E.dispatch(crew, [0, 1], Vector2(500.0, 300.0), ["shovel"], rng_with(88))
	ok(float(shovel["eta_hours"]) > float(plain["eta_hours"]), "shovel lengthens the trip (digging takes time)")
	var e_a: Dictionary = E.dispatch(crew, [0, 2], Vector2(200.0, -100.0), ["rope", "shovel"], rng_with(1234))
	var e_b: Dictionary = E.dispatch(crew, [0, 2], Vector2(200.0, -100.0), ["rope", "shovel"], rng_with(1234))
	ok(float(e_a["eta_hours"]) == float(e_b["eta_hours"]), "eta deterministic for the same seed")
	ok(e_a["members"][1]["id"] == e_b["members"][1]["id"], "member order deterministic")
	var gear_in: Array = ["rope", "rope", "shovel", 7, "lantern"]
	var gear_exp: Dictionary = E.dispatch(crew, [0, 1], Vector2.ZERO, gear_in, rng_with(1))
	ok(gear_exp["gear"].size() == 3, "gear de-duplicated and cleaned", str(gear_exp["gear"]))
	ok(gear_exp["gear"].has("rope") and gear_exp["gear"].has("shovel") and gear_exp["gear"].has("lantern"), "gear ids preserved")
	ok(gear_in.size() == 5, "dispatch does not mutate the gear input")

	# 200 dispatches: unique ids
	var ids: Dictionary = {}
	for i in 200:
		var e2: Dictionary = E.dispatch(crew, [0, 1], Vector2(float(i), 0.0), [], rng_with(i))
		ids[str(e2["id"])] = true
	ok(ids.size() == 200, "200 dispatches produce 200 unique ids", str(ids.size()))

	# --- step: encounter chances -------------------------------------------
	ok(absf(E.ambush_chance(0.0, false, false) - 0.10) < 0.0005, "ambush chance at danger 0 = 0.10", str(E.ambush_chance(0.0, false, false)))
	ok(absf(E.ambush_chance(0.5, false, false) - 0.275) < 0.0005, "ambush chance at danger 0.5 = 0.275", str(E.ambush_chance(0.5, false, false)))
	ok(absf(E.ambush_chance(1.0, false, false) - 0.45) < 0.0005, "ambush chance at danger 1.0 = 0.45", str(E.ambush_chance(1.0, false, false)))
	ok(absf(E.ambush_chance(1.0, true, true) - 0.35) < 0.0005, "ammo and armed gear cut ambush chance by 0.10", str(E.ambush_chance(1.0, true, true)))
	ok(absf(E.ambush_chance(0.0, true, true) - 0.0) < 0.0005, "ammo relief floors at zero at danger 0", str(E.ambush_chance(0.0, true, true)))
	ok(absf(E.ambush_chance(1.0, true, false) - 0.45) < 0.0005, "ammo without armed gear gives no relief", str(E.ambush_chance(1.0, true, false)))
	ok(absf(E.ambush_chance(NAN, false, false) - 0.10) < 0.0005, "NaN danger is treated as 0", str(E.ambush_chance(NAN, false, false)))
	ok(absf(E.ambush_chance(5.0, false, false) - 0.45) < 0.0005, "danger above 1 clamps", str(E.ambush_chance(5.0, false, false)))
	ok(absf(E.beast_chance(0.0) - 0.05) < 0.0005, "beast chance at danger 0 = 0.05", str(E.beast_chance(0.0)))
	ok(absf(E.beast_chance(0.5) - 0.125) < 0.0005, "beast chance at danger 0.5 = 0.125", str(E.beast_chance(0.5)))
	ok(absf(E.beast_chance(1.0) - 0.20) < 0.0005, "beast chance at danger 1.0 = 0.20", str(E.beast_chance(1.0)))
	ok(absf(E.beast_chance(-3.0) - 0.05) < 0.0005, "negative danger clamps to 0", str(E.beast_chance(-3.0)))

	# --- step: time and state ----------------------------------------------
	var party: Dictionary = E.dispatch(crew, [0, 1, 2, 3], Vector2(100.0, 0.0), ["cutlass", "rope"], rng_with(61))
	var eta: float = float(party["eta_hours"])
	var s1: Dictionary = E.step(party, 1.0, rng_ctx(0.0), rng_with(600))
	ok(s1["state"] == "out", "after 1 h the party is still out")
	ok(absf(float(s1["hours_out"]) - 1.0) < 0.0001, "step tracks hours_out", str(s1["hours_out"]))
	ok(absf(float(party["hours_out"])) < 0.0001, "step does not mutate the input expedition", str(party["hours_out"]))
	ok(s1["members"].size() == 4, "step keeps the party intact unless someone is hurt")
	var s0: Dictionary = E.step(party, 0.0, rng_ctx(0.0), rng_with(600))
	ok(absf(float(s0["hours_out"])) < 0.0001 and s0["state"] == "out", "step with 0 hours does nothing")
	var sneg: Dictionary = E.step(party, -5.0, rng_ctx(0.0), rng_with(600))
	ok(absf(float(sneg["hours_out"])) < 0.0001, "step with negative hours does nothing")
	var snan: Dictionary = E.step(party, NAN, rng_ctx(0.0), rng_with(600))
	ok(snan.has("state"), "step survives NaN hours")

	var done: Dictionary = E.step(party, 24.0, rng_ctx(0.0), rng_with(601))
	ok(done["state"] == "home", "a long step brings the party home", str(done["state"]))
	ok(absf(float(done["hours_out"]) - eta) < 0.002, "the party returns exactly at eta", "%.3f vs %.3f" % [float(done["hours_out"]), eta])
	ok(done.has("result"), "returned party has a result")
	var res: Dictionary = done["result"]
	for key in ["gold", "goods", "prisoners", "revealed", "slain", "wounded"]:
		ok(res.has(key), "result has key " + key)
	var after_home: Dictionary = E.step(done, 10.0, rng_ctx(1.0), rng_with(602))
	ok(sig(after_home) == sig(done), "stepping a party at home changes nothing")
	ok(sig(done) == sig(E.step(party, 24.0, rng_ctx(0.0), rng_with(601))), "same seed + same ctx -> same return")

	# ctx edge cases
	ok(E.step(party, 24.0, {}, rng_with(603)).has("result"), "step works with an empty ctx")
	ok(E.step(party, 24.0, {"danger": NAN, "has_ammo": "yes", "traits": null}, rng_with(603)).has("result"), "step survives junk ctx values")
	var nan_exp: Dictionary = party.duplicate(true)
	nan_exp["pos"] = Vector2(NAN, NAN)
	nan_exp["eta_hours"] = 3.0
	ok(E.step(nan_exp, 5.0, rng_ctx(0.3), rng_with(604))["state"] == "home", "step sanitises a NaN pos")
	var zero_party: Dictionary = E.dispatch(crew, [], Vector2.ZERO, [], rng_with(5))
	var zp_done: Dictionary = E.step(zero_party, 10.0, rng_ctx(1.0), rng_with(605))
	ok(zp_done["state"] == "home", "an empty party still comes home")
	ok(int(zp_done["result"]["gold"]) >= 40 and int(zp_done["result"]["gold"]) <= 900, "empty party gold still in range", str(zp_done["result"]["gold"]))
	ok(int(zp_done["result"]["wounded"]) == 0, "empty party takes no wounds")

	# --- step: ambush rates (MEASURE) --------------------------------------
	var sweep: Array = [0.0, 0.5, 1.0]
	for d in sweep:
		var amb := 0
		var beast := 0
		var r := rng_with(9001 + int(float(d) * 100.0))
		for i in 1000:
			var e: Dictionary = E.dispatch(crew, [0, 1, 2, 3, 4], Vector2(200.0, 0.0), ["rope"], r)
			e["eta_hours"] = 8.0
			e["hours_out"] = 0.0
			var r1: Dictionary = E.step(e, 1.0, rng_ctx(float(d)), r)
			amb += int(r1["ambushes"])
			beast += int(r1["beasts"])
		print("MEASURE ambush sweep danger=%.1f hours=1000 ambushes=%d beasts=%d (expected ambush %.0f, beast %.0f)" % [float(d), amb, beast, (0.10 + 0.35 * float(d)) * 1000.0, (0.05 + 0.15 * float(d)) * 1000.0])
		ok(amb >= int((0.10 + 0.35 * float(d)) * 1000.0 * 0.75) and amb <= int((0.10 + 0.35 * float(d)) * 1000.0 * 1.25) + 1, "ambush rate near formula at danger %.1f" % float(d), str(amb))
		ok(beast >= int((0.05 + 0.15 * float(d)) * 1000.0 * 0.6) and beast <= int((0.05 + 0.15 * float(d)) * 1000.0 * 1.4) + 2, "beast rate near formula at danger %.1f" % float(d), str(beast))

	# ammo + armed gear lowers the ambush rate at danger 1.0
	var amb_armed := 0
	var r_armed := rng_with(4711)
	for i in 1000:
		var e3: Dictionary = E.dispatch(crew, [0, 1, 2, 3, 4], Vector2(200.0, 0.0), ["cutlass", "pistol"], r_armed)
		e3["eta_hours"] = 8.0
		var r3: Dictionary = E.step(e3, 1.0, rng_ctx(1.0, true), r_armed)
		amb_armed += int(r3["ambushes"])
	print("MEASURE ambush armed danger=1.0 hours=1000 ambushes=%d (expected 350)" % amb_armed)
	ok(amb_armed < 420, "ammo + armed gear lowers the ambush rate at danger 1.0", str(amb_armed))
	ok(amb_armed > 250, "ammo + armed gear does not remove ambushes entirely", str(amb_armed))

	# --- step: danger 1.0 many runs (kill / wound paths, results) ---------
	var runs := 0
	var wounded_runs := 0
	var death_runs := 0
	var home_runs := 0
	var gold_min := 999999
	var gold_max := -1
	var gold_ok := true
	var goods_ok := true
	var goods_key_ok := true
	var prisoner_ok := true
	var members_ok := true
	var dead_flag_ok := true
	var revealed_ok := true
	var revealed_seen := 0
	var prisoners_seen := 0
	var total_wounds := 0
	var total_deaths := 0
	var wounded_flag_ok := true
	var slain_ok := true
	for i in 300:
		var r4 := rng_with(20000 + i)
		var e4: Dictionary = E.dispatch(crew, [0, 1, 2, 3, 4], Vector2(300.0, 120.0), ["cutlass"], r4)
		var ctx4: Dictionary = rng_ctx(1.0, false, ["brave"])
		var cur: Dictionary = e4
		for h in 20:
			cur = E.step(cur, 1.0, ctx4, r4)
			if cur["state"] == "home":
				break
		runs += 1
		if cur["state"] != "home":
			home_runs -= 1000
			continue
		home_runs += 1
		var rr: Dictionary = cur["result"]
		var g: int = int(rr["gold"])
		gold_min = mini(gold_min, g)
		gold_max = maxi(gold_max, g)
		if g < 40 or g > 900 or g < 0:
			gold_ok = false
		var goods: Dictionary = rr["goods"]
		if goods.size() < 1 or goods.size() > 4:
			goods_ok = false
		for kk in goods.keys():
			if typeof(kk) != TYPE_STRING or str(kk) == "":
				goods_key_ok = false
			if int(goods[kk]) < 1:
				goods_ok = false
		var pr: int = int(rr["prisoners"])
		if pr < 0 or pr > 2:
			prisoner_ok = false
		prisoners_seen += pr
		if int(rr["wounded"]) > 0:
			wounded_runs += 1
		if int(rr["wounded"]) < 0:
			wounded_flag_ok = false
		if int(rr["slain"]) < 0:
			slain_ok = false
		for m in cur["members"]:
			if not m.has("health") or not m.has("dead"):
				members_ok = false
			elif typeof(m["health"]) != TYPE_FLOAT and typeof(m["health"]) != TYPE_INT:
				members_ok = false
			elif bool(m["dead"]) and float(m["health"]) > 0.0001:
				dead_flag_ok = false
			elif not bool(m["dead"]) and float(m["health"]) <= 0.0:
				dead_flag_ok = false
			if bool(m["dead"]):
				total_deaths += 1
		total_wounds += int(rr["wounded"])
		if int(rr["deaths"]) > 0:
			death_runs += 1
		for mp in rr["revealed"]:
			revealed_seen += 1
			if typeof(mp) != TYPE_DICTIONARY:
				revealed_ok = false
				continue
			for key in ["pos", "value", "made_day", "name", "bearing", "distance_m", "found", "dug"]:
				if not mp.has(key):
					revealed_ok = false
			if bool(mp.get("dug", false)) or bool(mp.get("found", false)):
				revealed_ok = false
			if typeof(mp.get("pos", null)) != TYPE_VECTOR2:
				revealed_ok = false
	ok(runs == 300 and home_runs == 300, "300 danger-1.0 runs all come home", str(home_runs))
	ok(gold_ok, "gold inside 40..900 on all 300 runs", "min=%d max=%d" % [gold_min, gold_max])
	ok(gold_min >= 40 and gold_min < 700, "gold floor respected at danger 1.0", str(gold_min))
	ok(gold_max > 500 and gold_max <= 900, "high-gold end of the range is reached", str(gold_max))
	ok(goods_ok, "goods: 1..4 entries with positive counts")
	ok(goods_key_ok, "goods ids are non-empty strings")
	ok(prisoner_ok, "prisoners always 0..2")
	ok(prisoners_seen > 0, "prisoners actually appear when fights are won cleanly", str(prisoners_seen))
	ok(members_ok, "returned members carry numeric health and dead flags")
	ok(dead_flag_ok, "dead flag and zero health always agree")
	ok(wounded_flag_ok and slain_ok, "wounded and slain never negative")
	ok(revealed_ok and revealed_seen > 0, "revealed maps are well-formed charts", "maps=%d" % revealed_seen)
	ok(wounded_runs > 30, "wounds happen at danger 1.0", "wounded_runs=%d wounds=%d" % [wounded_runs, total_wounds])
	ok(death_runs > 3, "deaths happen at danger 1.0", "death_runs=%d deaths=%d" % [death_runs, total_deaths])
	print("MEASURE danger=1.0 runs=300 gold min=%d max=%d wounded_runs=%d death_runs=%d deaths=%d maps=%d prisoners=%d" % [gold_min, gold_max, wounded_runs, death_runs, total_deaths, revealed_seen, prisoners_seen])
	ok(total_deaths >= 3, "kill path is actually reached", str(total_deaths))
	ok(total_wounds >= 30, "wound path is actually reached", str(total_wounds))

	# --- step: danger 0 safety, traits, fight skill ------------------------
	var calm_deaths := 0
	for i in 120:
		var r5 := rng_with(50000 + i)
		var e5: Dictionary = E.dispatch(crew, [0, 1, 2, 3], Vector2(100.0, 0.0), ["cutlass", "pistol", "boarding_axe"], r5)
		var c5: Dictionary = rng_ctx(0.0, true)
		var cur5: Dictionary = e5
		for h in 12:
			cur5 = E.step(cur5, 1.0, c5, r5)
			if cur5["state"] == "home":
				break
		if cur5["state"] == "home":
			calm_deaths += int(cur5["result"]["deaths"])
	ok(calm_deaths <= 6, "danger 0 with weapons and ammo rarely loses a man", str(calm_deaths))

	# brute strength vs no gear: winner takes fewer losses
	var strong_crew := make_crew(5, 0.9)
	var weak_crew := make_crew(5, 0.0)
	var strong_losses := 0
	var weak_losses := 0
	for i in 120:
		var rs := rng_with(70000 + i)
		var es: Dictionary = E.dispatch(strong_crew, [0, 1, 2, 3, 4], Vector2(300.0, 0.0), ["cutlass", "cutlass", "cutlass"], rs)
		var cur_s: Dictionary = es
		for h in 12:
			cur_s = E.step(cur_s, 1.0, rng_ctx(1.0), rs)
			if cur_s["state"] == "home":
				break
		strong_losses += int(cur_s["result"]["deaths"])
		var rw := rng_with(70000 + i)
		var ew: Dictionary = E.dispatch(weak_crew, [0, 1, 2, 3, 4], Vector2(300.0, 0.0), [], rw)
		var cur_w: Dictionary = ew
		for h in 12:
			cur_w = E.step(cur_w, 1.0, rng_ctx(1.0), rw)
			if cur_w["state"] == "home":
				break
		weak_losses += int(cur_w["result"]["deaths"])
	print("MEASURE fight deaths strong(fighter 0.9, 3 weapons)=%d weak(fighter 0.0, no gear)=%d over 120 runs" % [strong_losses, weak_losses])
	ok(strong_losses < weak_losses, "fighter skill and weapons save lives", "%d vs %d" % [strong_losses, weak_losses])

	# navigator's_eye raises average success
	var suc_with := 0.0
	var suc_without := 0.0
	for i in 60:
		var rn := rng_with(81000 + i)
		var en: Dictionary = E.dispatch(crew, [0, 1, 2, 3], Vector2(250.0, 0.0), ["shovel"], rn)
		var dn: Dictionary = E.step(en, 12.0, rng_ctx(0.2), rn)
		var rn2 := rng_with(81000 + i)
		var en2: Dictionary = E.dispatch(crew, [0, 1, 2, 3], Vector2(250.0, 0.0), ["shovel"], rn2)
		var dn2: Dictionary = E.step(en2, 12.0, rng_ctx(0.2, false, ["navigator's_eye"]), rn2)
		suc_without += float(dn["result"]["success"])
		suc_with += float(dn2["result"]["success"])
	ok(suc_with > suc_without, "navigator's_eye raises average success", "%.3f vs %.3f" % [suc_with, suc_without])

	# --- outcome_line -------------------------------------------------------
	var line_full: String = E.outcome_line({"gold": 312, "goods": {"rum": 2, "sugar": 1}, "prisoners": 2, "wounded": 1, "slain": 4, "revealed": []})
	ok(is_ascii_text(line_full), "outcome_line is ASCII", line_full)
	ok(line_full.find("312") >= 0, "outcome_line carries the gold", line_full)
	ok(line_full.find("gold") >= 0, "outcome_line names the gold", line_full)
	ok(line_full.find("prisoners") >= 0, "outcome_line names prisoners", line_full)
	ok(line_full.find("wounded") >= 0 or line_full.find("nursing") >= 0, "outcome_line names the wounded", line_full)
	ok(line_full.ends_with("."), "outcome_line ends with a full stop", line_full)
	ok(line_full.length() <= 140, "outcome_line stays short", str(line_full.length()))
	var line_empty: String = E.outcome_line({})
	ok(is_ascii_text(line_empty) and line_empty.ends_with("."), "outcome_line handles an empty result", line_empty)
	ok(line_empty != line_full, "outcome_line differs for an empty result")
	var line_zero: String = E.outcome_line({"gold": 0, "goods": {}, "prisoners": 0, "wounded": 0, "slain": 0})
	ok(is_ascii_text(line_zero), "outcome_line handles an all-zero result", line_zero)
	ok(line_zero.find("gold") < 0 or line_zero.find("0 gold") < 0, "outcome_line does not brag about zero gold", line_zero)
	var line_neg: String = E.outcome_line({"gold": -50, "goods": {"rum": -3}, "prisoners": -1, "wounded": -2, "slain": -4})
	ok(is_ascii_text(line_neg), "outcome_line survives negative numbers", line_neg)
	ok(line_neg == line_zero, "negative numbers are treated as nothing to report")
	var line_nan: String = E.outcome_line({"gold": NAN, "goods": "nope", "prisoners": NAN, "wounded": NAN, "slain": NAN})
	ok(is_ascii_text(line_nan), "outcome_line survives NaN and junk", line_nan)
	var line_goods: String = E.outcome_line({"gold": 0, "goods": {"rum": 2}})
	ok(is_ascii_text(line_goods) and line_goods.find("goods") >= 0, "outcome_line mentions goods alone", line_goods)
	var line_wounded: String = E.outcome_line({"wounded": 3})
	ok(is_ascii_text(line_wounded) and (line_wounded.find("wound") >= 0), "outcome_line mentions the wounded", line_wounded)

	# --- gold range sweep (MEASURE) ----------------------------------------
	var sweep_gold_min := 999999
	var sweep_gold_max := -1
	var sweep_gold_ok := true
	for i in 400:
		var rg := rng_with(30000 + i)
		var eg: Dictionary = E.dispatch(crew, [0, 1, 2, 3, 4], Vector2(float(i % 7) * 90.0, 60.0), ["shovel", "rope", "cutlass"], rg)
		var danger_g: float = float(i % 5) / 4.0
		var dg: Dictionary = E.step(eg, 12.0, rng_ctx(danger_g, i % 2 == 1, ["brave"]), rg)
		var g_val: int = int(dg["result"]["gold"])
		if g_val < 40 or g_val > 900 or g_val < 0:
			sweep_gold_ok = false
		sweep_gold_min = mini(sweep_gold_min, g_val)
		sweep_gold_max = maxi(sweep_gold_max, g_val)
	print("MEASURE gold sweep runs=400 min=%d max=%d" % [sweep_gold_min, sweep_gold_max])
	ok(sweep_gold_ok, "400 mixed-danger runs: gold inside 40..900", "min=%d max=%d" % [sweep_gold_min, sweep_gold_max])
	ok(sweep_gold_min >= 40 and sweep_gold_min < 500, "gold range reaches the low end", str(sweep_gold_min))
	ok(sweep_gold_max > 600 and sweep_gold_max <= 900, "gold range reaches the high end", str(sweep_gold_max))

	# low end: one survivor out of five, no gear, calm coast
	var thin_min := 999999
	var thin_success := 0.0
	for i in 24:
		var thin: Dictionary = E.dispatch(crew, [0, 1, 2, 3, 4], Vector2(80.0, 40.0), [], rng_with(31337 + i))
		for k in 4:
			thin["members"][k + 1]["dead"] = true
			thin["members"][k + 1]["health"] = 0.0
		var thin_done: Dictionary = E.step(thin, 12.0, rng_ctx(0.0), rng_with(31338 + i))
		thin_min = mini(thin_min, int(thin_done["result"]["gold"]))
		thin_success = float(thin_done["result"]["success"])
	ok(thin_min >= 40 and thin_min < 150, "one survivor of five brings back a thin purse", str(thin_min))
	ok(thin_success <= 0.3, "a thin party scores low success", str(thin_success))
	print("MEASURE low-end gold one-survivor-of-five min=%d over 24 seeds (success=%.3f)" % [thin_min, thin_success])

	# a wiped-out party brings back next to nothing but never a negative purse
	var wiped: Dictionary = E.dispatch(crew, [0, 1, 2], Vector2(120.0, 0.0), [], rng_with(4242))
	for m in wiped["members"]:
		m["dead"] = true
		m["health"] = 0.0
	var wiped_done: Dictionary = E.step(wiped, 12.0, rng_ctx(0.0), rng_with(4243))
	ok(int(wiped_done["result"]["gold"]) >= 40 and int(wiped_done["result"]["gold"]) < 300, "a wiped party brings back only scraps", str(wiped_done["result"]["gold"]))
	ok(int(wiped_done["result"]["gold"]) >= 0, "a wiped party never yields negative gold")
	ok(wiped_done["result"]["revealed"].size() == 0, "no charts are revealed with nobody left to carry them")
	ok(is_ascii_text(E.outcome_line(wiped_done["result"])), "a wiped party still narrates", E.outcome_line(wiped_done["result"]))

	# --- consistency: every real result can be narrated ---------------------
	var narrate_ok := true
	for i in 40:
		var r6 := rng_with(91000 + i)
		var e6: Dictionary = E.dispatch(crew, [0, 1, 2, 3], Vector2(420.0, 90.0), ["shovel", "rope", "cutlass"], r6)
		var d6: Dictionary = E.step(e6, 12.0, rng_ctx(0.7, true, ["brave", "greedy"]), r6)
		if d6["state"] != "home":
			narrate_ok = false
			continue
		var l6: String = E.outcome_line(d6["result"])
		if not is_ascii_text(l6) or l6.length() > 140:
			narrate_ok = false
	ok(narrate_ok, "40 real results narrate cleanly")

	# --- purity guard -------------------------------------------------------
	var src: String = FileAccess.get_file_as_string("res://scripts/quest/expedition.gd")
	ok(not uses_global_rng(src), "expedition.gd never calls global randomness")
	ok(src.find("print(") < 0, "expedition.gd has no prints")
	ok(src.find("\nclass_name") < 0 and not src.begins_with("class_name"), "expedition.gd declares no class_name")
	ok(src.find("extends RefCounted") >= 0, "expedition.gd extends RefCounted")
	ok(src.find("DB.") < 0 and src.find("Game.") < 0 and src.find("Bus.") < 0, "expedition.gd touches no autoload")
	ok(src.find("get_node") < 0, "expedition.gd builds no nodes")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
