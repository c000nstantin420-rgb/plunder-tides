extends SceneTree
## Tests for scripts/loop/fate.gd (contract round 11: souls-like death loop).

const Fate = preload("res://scripts/loop/fate.gd")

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

func approx(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps

func rng_for(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r

func member(skill: float, health: float = 1.0) -> Dictionary:
	## Crew member whose six skills are all `skill`, so mean skill == skill.
	var skills: Dictionary = {}
	for k in ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]:
		skills[k] = skill
	return {"id": "c", "health": health, "skills": skills}

func member_id(id: String, skill: float, health: float) -> Dictionary:
	var m: Dictionary = member(skill, health)
	m["id"] = id
	return m

func crew_of(skill: float, count: int, health: float = 1.0) -> Array:
	var out: Array = []
	for i in count:
		out.append(member_id("c%d" % i, skill, health))
	return out

func text_ok(s: String) -> bool:
	return s.length() > 0 and not s.contains("!") and s.ends_with(".")

func _run() -> void:
	_section_source()
	_section_escape()
	_section_stash()
	_section_corpse()
	_section_capture()
	_section_restart()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _section_source() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/loop/fate.gd")
	ok(src.length() > 0, "fate.gd readable")
	ok(src.begins_with("extends RefCounted"), "fate.gd extends RefCounted")
	ok(not src.contains("\nclass_name ") and not src.begins_with("class_name "), "fate.gd declares no class_name")
	ok(not src.contains("print("), "fate.gd has no print()")
	ok(not src.contains("Game.") and not src.contains("DB.") and not src.contains("Bus.") and not src.contains("Save."), "fate.gd touches no autoload")
	ok(src.count(".randf(") == 1 and not src.contains("randi(") and not src.contains("randomize("), "fate.gd draws randomness only from the passed rng")
	ok(not src.contains("get_node") and not src.contains("$"), "fate.gd touches no scene nodes")


func _section_escape() -> void:
	# Empty crew (or nobody alive): chance 0.05, survivors 1, with and without a lifeboat.
	for boat in [false, true]:
		var r0: Dictionary = Fate.escape_roll([], boat, rng_for(1))
		ok(r0.keys().size() == 4 and r0.has("escaped"), "escape_roll shape (lifeboat=%s)" % str(boat))
		ok(approx(r0["chance"], 0.05), "empty crew chance 0.05 (lifeboat=%s)" % str(boat), str(r0["chance"]))
		ok(r0["survivors"] == 1, "empty crew survivors 1 (lifeboat=%s)" % str(boat))
		ok(text_ok(r0["reason"]), "empty crew reason is a short sentence (lifeboat=%s)" % str(boat), r0["reason"])
		ok(r0["escaped"] is bool and is_finite(r0["chance"]), "empty crew result types")
	var dead_only: Array = [member(0.9, 0.0), member(0.9, 0.05)]
	var rd: Dictionary = Fate.escape_roll(dead_only, true, rng_for(1))
	ok(approx(rd["chance"], 0.05) and rd["survivors"] == 1, "all-dead crew behaves as empty", str(rd))

	# Measured chance formula: sailor 0.0 / 0.5 / 1.0 with and without a lifeboat.
	for s in [0.0, 0.5, 1.0]:
		for boat in [false, true]:
			var r: Dictionary = Fate.escape_roll(crew_of(s, 3), boat, rng_for(9))
			var exp: float = clampf(0.22 + 0.35 * s + (0.15 if boat else 0.0), 0.05, 0.9)
			print("MEASURE  sailor=%.1f lifeboat=%-5s chance=%.4f expected=%.4f" % [s, str(boat), r["chance"], exp])
			ok(approx(r["chance"], exp), "chance formula sailor=%.1f boat=%s" % [s, str(boat)], "%.4f vs %.4f" % [r["chance"], exp])

	# Clamps and broken skills.
	var hi: Dictionary = Fate.escape_roll([{"health": 1.0, "skills": {"sailor": 10.0}}], false, rng_for(4))
	ok(approx(hi["chance"], 0.9), "chance clamped at 0.9", str(hi["chance"]))
	var hi_boat: Dictionary = Fate.escape_roll([{"health": 1.0, "skills": {"sailor": 10.0}}], true, rng_for(4))
	ok(approx(hi_boat["chance"], 0.9), "chance clamped at 0.9 with lifeboat", str(hi_boat["chance"]))
	var lo: Dictionary = Fate.escape_roll([{"health": 1.0, "skills": {"sailor": -5.0}}], true, rng_for(4))
	ok(approx(lo["chance"], 0.22 + 0.15), "negative sailor skill floors at 0", str(lo["chance"]))
	var nanm: Dictionary = Fate.escape_roll([{"health": 1.0, "skills": {"sailor": NAN}}], false, rng_for(4))
	ok(is_finite(nanm["chance"]) and approx(nanm["chance"], 0.22), "NAN sailor skill -> 0", str(nanm["chance"]))
	var infm: Dictionary = Fate.escape_roll([{"health": 1.0, "skills": {"sailor": INF}}], false, rng_for(4))
	ok(is_finite(infm["chance"]) and approx(infm["chance"], 0.22), "INF sailor skill -> 0", str(infm["chance"]))
	var nanh: Dictionary = Fate.escape_roll([{"health": NAN, "skills": {"sailor": 0.5}}], false, rng_for(4))
	ok(is_finite(nanh["chance"]) and nanh["survivors"] == 1, "NAN health counts as alive with a finite chance", str(nanh))
	var noskills: Dictionary = Fate.escape_roll([{"health": 1.0}], false, rng_for(4))
	ok(approx(noskills["chance"], 0.22), "missing skills dict -> 0 sailor", str(noskills["chance"]))

	# Survivor counts by living head count.
	var table: Dictionary = {1: 1, 2: 2, 3: 2, 4: 3, 5: 3, 6: 4, 7: 4, 8: 5}
	for n in [1, 2, 3, 4, 5, 6, 7, 8]:
		var rs: Dictionary = Fate.escape_roll(crew_of(0.3, n), false, rng_for(3))
		ok(rs["survivors"] == table[n], "survivors for %d alive" % n, "%d (expected %d)" % [rs["survivors"], table[n]])

	# Dead members: out of the mean, out of the survivors.
	var mix: Array = [member(0.0, 1.0), member(1.0, 0.05)]
	var rm: Dictionary = Fate.escape_roll(mix, false, rng_for(11))
	ok(approx(rm["chance"], 0.22), "health 0.05 is dead for the sailor mean", str(rm["chance"]))
	ok(rm["survivors"] == 1, "dead member is not a survivor", str(rm["survivors"]))
	var mix2: Array = [member(0.0, 1.0), member(1.0, 0.0501), member(1.0, 0.0), member(1.0, -2.0)]
	var rm2: Dictionary = Fate.escape_roll(mix2, false, rng_for(11))
	ok(approx(rm2["chance"], 0.22 + 0.35 * 0.5), "health 0.0501 counts as alive", str(rm2["chance"]))
	ok(rm2["survivors"] == 2, "two living members -> two survivors", str(rm2["survivors"]))
	var junk: Dictionary = Fate.escape_roll([null, {}, "x", 42], false, rng_for(2))
	ok(is_finite(junk["chance"]) and junk["chance"] >= 0.05 and junk["chance"] <= 0.9, "junk crew entries stay finite", str(junk["chance"]))
	ok(junk["survivors"] == 1, "junk crew counts only the empty dict as alive", str(junk["survivors"]))

	# Determinism: 200 seeded rolls, same seed twice.
	var crew4: Array = crew_of(0.5, 4)
	var rng_a := rng_for(20261231)
	var rng_b := rng_for(20261231)
	var same: bool = true
	var escaped_count: int = 0
	for i in 200:
		var a: Dictionary = Fate.escape_roll(crew4, true, rng_a)
		var b: Dictionary = Fate.escape_roll(crew4, true, rng_b)
		if a["escaped"] != b["escaped"] or a["chance"] != b["chance"] or a["survivors"] != b["survivors"] or a["reason"] != b["reason"]:
			same = false
		if a["escaped"]:
			escaped_count += 1
	ok(same, "200 seeded rolls identical for the same seed")
	print("MEASURE  seed 20261231, chance %.4f, escaped %d of 200" % [Fate.escape_roll(crew4, true, rng_for(1))["chance"], escaped_count])
	ok(escaped_count > 50 and escaped_count < 200, "escape rate plausible for chance 0.545", str(escaped_count))

	# The roll is exactly rng.randf() < chance, consuming one number.
	var ra := rng_for(77)
	var rb := rng_for(77)
	var match_roll: bool = true
	for i in 50:
		var res: Dictionary = Fate.escape_roll(crew4, false, ra)
		var raw: float = rb.randf()
		if res["escaped"] != (raw < res["chance"]):
			match_roll = false
	ok(match_roll, "escaped == (rng.randf() < chance) over 50 rolls")
	var rc := rng_for(5)
	Fate.escape_roll(crew4, true, rc)
	var rd2 := rng_for(5)
	rd2.randf()
	ok(rc.randf() == rd2.randf(), "escape_roll consumes exactly one randf()")
	var rnull: Dictionary = Fate.escape_roll(crew4, false, null)
	ok(rnull["escaped"] == false and is_finite(rnull["chance"]), "null rng fails safe without crashing")
	# Empty crew with a known roll: escaped tracks randf() < 0.05.
	var re := rng_for(123)
	var rnull_check: Dictionary = Fate.escape_roll([], false, re)
	var rchk := rng_for(123)
	ok(rnull_check["escaped"] == (rchk.randf() < 0.05), "empty crew rolls against 0.05")


func _section_stash() -> void:
	var s1: Dictionary = Fate.stash_share(100.0)
	ok(s1.keys().size() == 2, "stash_share shape", str(s1.keys()))
	ok(approx(s1["to_stash"], 25.0) and approx(s1["to_purse"], 75.0), "default rate 0.25 splits 100 into 25/75", str(s1))
	for rate in [-2.0, -0.01, 0.0, 0.25, 0.5, 0.99, 1.0, 1.5, 5.0, NAN]:
		var split: Dictionary = Fate.stash_share(317.77, rate)
		var clamped: float = 0.0 if is_nan(rate) else clampf(rate, 0.0, 1.0)
		ok(approx(float(split["to_stash"]) + float(split["to_purse"]), 317.77, 0.001), "parts sum to the purse (rate %s)" % str(rate), str(float(split["to_stash"]) + float(split["to_purse"])))
		ok(approx(float(split["to_stash"]), 317.77 * clamped) and split["to_stash"] >= 0.0 and split["to_purse"] >= 0.0, "rate %s clamped and split" % str(rate), str(split))
	for purse in [0.0, -50.0, 0.01, 33.3333, 1.0e9]:
		var split: Dictionary = Fate.stash_share(purse, 0.25)
		var total: float = maxf(purse, 0.0)
		ok(approx(float(split["to_stash"]) + float(split["to_purse"]), total, 0.001), "purse %s sums to %s" % [str(purse), str(total)], str(split))
		ok(split["to_stash"] >= 0.0 and split["to_purse"] >= 0.0, "purse %s split non-negative" % str(purse))
	var zero: Dictionary = Fate.stash_share(-50.0)
	ok(zero["to_stash"] == 0.0 and zero["to_purse"] == 0.0, "negative purse -> zeros")
	var nanp: Dictionary = Fate.stash_share(NAN)
	ok(is_finite(nanp["to_stash"]) and is_finite(nanp["to_purse"]) and nanp["to_stash"] == 0.0 and nanp["to_purse"] == 0.0, "NAN purse -> zeros", str(nanp))
	var infp: Dictionary = Fate.stash_share(INF)
	ok(is_finite(infp["to_stash"]) and is_finite(infp["to_purse"]), "INF purse -> finite", str(infp))
	var infr: Dictionary = Fate.stash_share(100.0, INF)
	ok(is_finite(infr["to_stash"]) and approx(float(infr["to_stash"]) + float(infr["to_purse"]), 100.0, 0.001), "INF rate -> finite split", str(infr))


func _section_corpse() -> void:
	var cargo: Dictionary = {"rum": 3, "nested": {"a": [1, 2]}, "spot": Vector2(1.0, 2.0)}
	var m: Dictionary = Fate.corpse_marker(Vector2(120.0, -45.5), 250.0, cargo, 10.0)
	ok(m.keys().size() == 6, "corpse_marker shape", str(m.keys()))
	ok(m["pos"] == Vector2(120.0, -45.5), "marker keeps pos")
	ok(approx(m["gold"], 250.0), "marker keeps gold")
	ok(approx(m["day"], 10.0) and approx(m["stale_after"], 13.0), "stale_after = day + 3", str([m["day"], m["stale_after"]]))
	ok(m["cargo"]["spot"] == Vector2(1.0, 2.0), "Vector2 inside cargo survives the copy")
	ok(m["label"] is String and m["label"].contains("purse") and not m["label"].contains("!"), "label names the sunken purse", m["label"])
	ok(not is_same(m["cargo"], cargo), "cargo is a copy, not the same dict")
	m["cargo"]["rum"] = 99
	m["cargo"]["nested"]["a"].append(77)
	ok(cargo["rum"] == 3 and cargo["nested"]["a"].size() == 2, "mutating the marker leaves the source cargo alone", str(cargo))
	cargo["rum"] = 5
	cargo["nested"]["a"].append(55)
	ok(m["cargo"]["rum"] == 99 and m["cargo"]["nested"]["a"].size() == 3, "mutating the source cargo leaves the marker alone", str(m["cargo"]["nested"]["a"]))
	var empty_cargo: Dictionary = {}
	var neg: Dictionary = Fate.corpse_marker(Vector2.ZERO, -80.0, empty_cargo, 4.0)
	ok(neg["gold"] == 0.0, "negative purse -> 0 gold")
	ok(neg["cargo"] is Dictionary and neg["cargo"].size() == 0 and not is_same(neg["cargo"], empty_cargo), "empty cargo copied into a fresh dict")
	neg["cargo"]["x"] = 1
	ok(empty_cargo.size() == 0, "empty source cargo untouched")
	ok(approx(neg["stale_after"], 7.0), "stale_after from negative-free day", str(neg["stale_after"]))
	var nan_m: Dictionary = Fate.corpse_marker(Vector2(1.0, 1.0), NAN, {}, NAN)
	ok(is_finite(nan_m["gold"]) and is_finite(nan_m["day"]) and is_finite(nan_m["stale_after"]) and approx(nan_m["stale_after"], 3.0) and nan_m["gold"] == 0.0, "NAN purse/day stay finite", str(nan_m))
	var inf_m: Dictionary = Fate.corpse_marker(Vector2(1.0, 1.0), INF, {}, INF)
	ok(is_finite(inf_m["gold"]) and is_finite(inf_m["day"]) and is_finite(inf_m["stale_after"]), "INF purse/day stay finite", str(inf_m))

	# can_recover: distance boundaries.
	var mk: Dictionary = Fate.corpse_marker(Vector2(100.0, 200.0), 500.0, {"rum": 2}, 10.0)
	var r_in: Dictionary = Fate.can_recover(mk, Vector2(100.0 + 39.9, 200.0), 10.0)
	ok(r_in.keys().size() == 5, "can_recover shape", str(r_in.keys()))
	ok(r_in["within"] and not r_in["stale"] and r_in["recoverable"], "39.9 m is recoverable", str(r_in))
	ok(approx(r_in["distance"], 39.9, 0.001), "distance measured 39.9", str(r_in["distance"]))
	var r_edge: Dictionary = Fate.can_recover(mk, Vector2(100.0, 200.0 + 40.0), 10.0)
	ok(r_edge["within"] and r_edge["recoverable"] and approx(r_edge["distance"], 40.0, 0.001), "exactly 40.0 m is within", str(r_edge))
	var r_out: Dictionary = Fate.can_recover(mk, Vector2(100.0, 200.0 - 40.1), 10.0)
	ok(not r_out["within"] and not r_out["recoverable"] and not r_out["stale"], "40.1 m is out of reach", str(r_out))
	ok(text_ok(r_out["reason"]), "out-of-reach reason text", r_out["reason"])
	ok(approx(r_out["distance"], 40.1, 0.001), "distance measured 40.1", str(r_out["distance"]))
	var r_same: Dictionary = Fate.can_recover(mk, Vector2(100.0, 200.0), 10.0)
	ok(r_same["recoverable"] and r_same["distance"] == 0.0 and text_ok(r_same["reason"]), "standing on the marker recovers it", r_same["reason"])

	# can_recover: time boundaries.
	var r_early: Dictionary = Fate.can_recover(mk, Vector2(100.0, 200.0), 12.999)
	ok(not r_early["stale"] and r_early["recoverable"], "day stale_after - 0.001 is not stale", str(r_early))
	var r_exact: Dictionary = Fate.can_recover(mk, Vector2(100.0, 200.0), 13.0)
	ok(r_exact["stale"] and not r_exact["recoverable"], "day == stale_after is stale", str(r_exact))
	var r_late: Dictionary = Fate.can_recover(mk, Vector2(100.0, 200.0), 13.001)
	ok(r_late["stale"] and not r_late["recoverable"], "day past stale_after is stale", str(r_late))
	var taken: Dictionary = mk.duplicate(true)
	taken["taken"] = true
	var r_taken: Dictionary = Fate.can_recover(taken, Vector2(100.0, 200.0), 10.0)
	ok(r_taken["stale"] and not r_taken["recoverable"] and r_taken["within"], "taken marker is stale even within reach", str(r_taken))
	ok(not mk.has("taken"), "can_recover does not mutate the marker")
	var r_far_stale: Dictionary = Fate.can_recover(mk, Vector2(900.0, 900.0), 20.0)
	ok(r_far_stale["stale"] and not r_far_stale["within"] and not r_far_stale["recoverable"], "far and stale stays unrecoverable", str(r_far_stale))
	var empty_mk: Dictionary = Fate.can_recover({}, Vector2.ZERO, 0.0)
	ok(not empty_mk["recoverable"] and empty_mk["stale"] and text_ok(empty_mk["reason"]), "empty marker recovers nothing", str(empty_mk))
	var nan_day: Dictionary = Fate.can_recover(mk, Vector2(100.0, 200.0), NAN)
	ok(is_finite(nan_day["distance"]) and nan_day["recoverable"], "NAN day folds to 0 and stays recoverable", str(nan_day))
	var nan_pos: Dictionary = Fate.can_recover(mk, Vector2(NAN, NAN), 10.0)
	ok(is_finite(nan_pos["distance"]) and not nan_pos["within"] and not nan_pos["recoverable"], "NAN player pos is unreachable but finite", str(nan_pos))
	var bad_mk: Dictionary = {"pos": "here"}
	var r_bad: Dictionary = Fate.can_recover(bad_mk, Vector2.ZERO, 0.0)
	ok(not r_bad["recoverable"] and r_bad["stale"], "malformed marker recovers nothing", str(r_bad))
	var day_only: Dictionary = {"pos": Vector2(10.0, 10.0), "day": 5.0}
	var r_do: Dictionary = Fate.can_recover(day_only, Vector2(10.0, 10.0), 8.0)
	ok(r_do["stale"] and not r_do["recoverable"], "marker without stale_after derives it from day", str(r_do))
	var r_do2: Dictionary = Fate.can_recover(day_only, Vector2(10.0, 10.0), 7.999)
	ok(r_do2["recoverable"], "derived stale_after leaves day 7.999 recoverable")


func _section_capture() -> void:
	var renowns: Array = [0, 399, 400, 699, 700]
	var skills: Array = [0.0, 0.49, 0.5, 1.0]
	var stashes: Array = [0.0, 500.0, 5000.0]
	print("MATRIX  capture_outcome  renown | crew skill | stash -> fate, ransom")
	for renown in renowns:
		for skill in skills:
			for stash in stashes:
				var out: Dictionary = Fate.capture_outcome(int(renown), crew_of(skill, 3), float(stash))
				var exp_fate: String = "gallows"
				if stash > 0.0 and renown >= 700:
					exp_fate = "fled"
				elif renown >= 400 and skill >= 0.5:
					exp_fate = "ransom"
				var exp_ransom: float = 0.0
				if exp_fate == "ransom":
					exp_ransom = minf(stash * 0.8, 400.0 + renown)
				print("MATRIX  %5d | %6.2f | %5.0f -> %-7s ransom=%.2f" % [renown, skill, stash, out["fate"], out["ransom"]])
				ok(out.keys().size() == 3 and out.has("reason") and text_ok(out["reason"]), "capture shape and text (r=%d s=%.2f st=%.0f)" % [renown, skill, stash])
				ok(out["fate"] == exp_fate and approx(float(out["ransom"]), exp_ransom), "capture matrix r=%d s=%.2f st=%.0f" % [renown, skill, stash], "%s %.2f (expected %s %.2f)" % [out["fate"], out["ransom"], exp_fate, exp_ransom])

	# Ransom cap when the stash is huge.
	var cap: Dictionary = Fate.capture_outcome(400, crew_of(1.0, 3), 1.0e9)
	ok(cap["fate"] == "ransom" and approx(float(cap["ransom"]), 800.0), "ransom capped at 400 + renown", str(cap))
	var cap2: Dictionary = Fate.capture_outcome(699, crew_of(1.0, 3), 5000.0)
	ok(cap2["fate"] == "ransom" and approx(float(cap2["ransom"]), 1099.0), "ransom 699 -> min(4000, 1099)", str(cap2))
	var no_reserve: Dictionary = Fate.capture_outcome(700, crew_of(1.0, 3), 0.0)
	ok(no_reserve["fate"] == "ransom" and no_reserve["ransom"] == 0.0, "renown 700 with empty stash is ransomed for nothing", str(no_reserve))
	var tiny_reserve: Dictionary = Fate.capture_outcome(700, crew_of(0.0, 3), 0.01)
	ok(tiny_reserve["fate"] == "fled" and tiny_reserve["ransom"] == 0.0, "a single coin of reserve lets a corsair walk", str(tiny_reserve))
	var big_name: Dictionary = Fate.capture_outcome(100000, crew_of(0.0, 3), 1.0e9)
	ok(big_name["fate"] == "fled", "fled outranks ransom for a legendary name", str(big_name))
	var just_short: Dictionary = Fate.capture_outcome(399, crew_of(1.0, 3), 1.0e9)
	ok(just_short["fate"] == "gallows" and just_short["ransom"] == 0.0, "renown 399 hangs even with a full stash and good crew", str(just_short))
	var low_skill: Dictionary = Fate.capture_outcome(500, crew_of(0.49, 3), 5000.0)
	ok(low_skill["fate"] == "gallows" and low_skill["ransom"] == 0.0, "crew skill 0.49 hangs", str(low_skill))
	var exact_skill: Dictionary = Fate.capture_outcome(400, crew_of(0.5, 1), 100.0)
	ok(exact_skill["fate"] == "ransom" and approx(float(exact_skill["ransom"]), 80.0), "skill 0.5 exactly qualifies; stash 100 -> 80", str(exact_skill))

	# Mean of all six skills, not sailor alone.
	var sailor_only: Array = [{"health": 1.0, "skills": {"sailor": 0.6}}]
	var so: Dictionary = Fate.capture_outcome(500, sailor_only, 100.0)
	ok(so["fate"] == "gallows", "one skill of 0.6 is a mean of 0.1 -> gallows", str(so))
	var six_half: Array = [{"health": 1.0, "skills": {"sailor": 0.5, "gunner": 0.5, "carpenter": 0.5, "fighter": 0.5, "cook": 0.5, "charisma": 0.5}}]
	var sh: Dictionary = Fate.capture_outcome(400, six_half, 100.0)
	ok(sh["fate"] == "ransom" and approx(float(sh["ransom"]), 80.0), "six skills of 0.5 mean 0.5 -> ransom", str(sh))
	var five_high: Array = [{"health": 1.0, "skills": {"sailor": 1.0, "gunner": 1.0, "carpenter": 1.0, "fighter": 1.0, "charisma": 0.0}}]
	var fh: Dictionary = Fate.capture_outcome(400, five_high, 100.0)
	ok(fh["fate"] == "ransom" and approx(float(fh["ransom"]), 80.0), "missing cook skill counts 0 (mean 4/6)", str(fh))
	var mixed: Array = [member(1.0, 1.0), member(0.0, 0.6)]
	var mx: Dictionary = Fate.capture_outcome(400, mixed, 100.0)
	ok(mx["fate"] == "ransom", "crew mean averages members (0.5 exactly)", str(mx))

	# Dead members never count for the capture mean.
	var dead_high: Array = [member(1.0, 0.05), member(0.0, 1.0)]
	var dh: Dictionary = Fate.capture_outcome(500, dead_high, 100.0)
	ok(dh["fate"] == "gallows", "dead hero cannot vouch for the crew", str(dh))
	var dead_low: Array = [member(0.0, 0.0), member(0.6, 1.0)]
	var dl: Dictionary = Fate.capture_outcome(500, dead_low, 100.0)
	ok(dl["fate"] == "ransom" and approx(float(dl["ransom"]), 80.0), "living 0.6 crew earns ransom despite dead weight", str(dl))
	var no_crew: Dictionary = Fate.capture_outcome(500, [], 100.0)
	ok(no_crew["fate"] == "gallows", "empty crew at renown 500 hangs", str(no_crew))
	var no_crew_fled: Dictionary = Fate.capture_outcome(800, [], 100.0)
	ok(no_crew_fled["fate"] == "fled", "empty crew at renown 800 with reserve still flees", str(no_crew_fled))

	# Broken numbers.
	var neg_stash: Dictionary = Fate.capture_outcome(800, crew_of(0.0, 2), -100.0)
	ok(neg_stash["fate"] == "gallows", "negative stash is no reserve", str(neg_stash))
	var nan_stash: Dictionary = Fate.capture_outcome(800, crew_of(0.0, 2), NAN)
	ok(nan_stash["fate"] == "gallows" and is_finite(nan_stash["ransom"]) and nan_stash["ransom"] == 0.0, "NAN stash is no reserve", str(nan_stash))
	var nan_stash2: Dictionary = Fate.capture_outcome(800, crew_of(1.0, 2), NAN)
	ok(nan_stash2["fate"] == "ransom" and nan_stash2["ransom"] == 0.0, "NAN stash ransoms for nothing", str(nan_stash2))
	var neg_renown: Dictionary = Fate.capture_outcome(-500, crew_of(1.0, 2), 5000.0)
	ok(neg_renown["fate"] == "gallows", "negative renown hangs", str(neg_renown))
	var junk_crew: Dictionary = Fate.capture_outcome(500, [null, "x", {}], 100.0)
	ok(junk_crew["fate"] == "gallows", "junk crew does not ransom", str(junk_crew))
	var inf_stash: Dictionary = Fate.capture_outcome(400, crew_of(1.0, 1), INF)
	ok(inf_stash["fate"] == "ransom" and is_finite(inf_stash["ransom"]) and inf_stash["ransom"] == 0.0, "INF stash folds to 0 -> ransom 0", str(inf_stash))


func _section_restart() -> void:
	var crew: Array = [
		member_id("c0", 0.2, 1.0),
		member_id("c1", 1.0, 1.0),
		member_id("c2", 1.0, 0.05),
		member_id("c3", 0.9, 1.0),
		member_id("c4", 0.6, 0.0),
		member_id("c5", 0.4, 0.5)
	]
	var player: Dictionary = {
		"renown": 801,
		"gold": 1234.5,
		"wanted": 42.0,
		"deaths": 2,
		"stash": 600.0,
		"ship_id": "frigate",
		"corpse": {"pos": Vector2(10.0, 20.0), "gold": 50.0, "cargo": {"rum": 1}, "day": 4.0, "stale_after": 7.0},
		"crew": crew,
		"extra": {"keep": true},
		"rep": {"port_1": 10}
	}
	var before: String = str(player.duplicate(true))
	var res: Dictionary = Fate.restart_penalty(player)
	ok(str(player) == before, "restart_penalty never mutates the input")
	ok(res.keys().size() == 2 and res["lost"].keys().size() == 4, "restart shape", str(res.keys()))
	var p: Dictionary = res["player"]
	var lost: Dictionary = res["lost"]
	ok(p["renown"] == 400, "renown 801 halved and truncated to 400", str(p["renown"]))
	ok(p["gold"] == 0.0 and p["wanted"] == 0.0, "gold and wanted zeroed", str([p["gold"], p["wanted"]]))
	ok(p["deaths"] == 3, "deaths incremented", str(p["deaths"]))
	ok(approx(p["stash"], 300.0), "stash halved", str(p["stash"]))
	ok(p["ship_id"] == "fisher", "ship becomes a fisher", str(p["ship_id"]))
	ok(p["corpse"] == player["corpse"] and p["corpse"]["pos"] == Vector2(10.0, 20.0), "corpse untouched", str(p["corpse"]))
	ok(not is_same(p["corpse"], player["corpse"]), "corpse is a copy, not the input dict")
	ok(p["crew"].size() == 2, "crew reduced to two", str(p["crew"].size()))
	ok(p["crew"][0]["id"] == "c1" and p["crew"][1]["id"] == "c3", "the two best living members survive", str([p["crew"][0]["id"], p["crew"][1]["id"]]))
	ok(p["crew"][0].has("health") and approx(p["crew"][0]["health"], 1.0), "best survivor keeps health")
	ok(p["crew"][1].has("health") and approx(p["crew"][1]["health"], 1.0), "second survivor keeps health")
	ok(p["crew"][0].has("skills") and p["crew"][0]["skills"]["sailor"] == 1.0, "survivors keep their skills")
	ok(p["extra"]["keep"] == true and p["rep"]["port_1"] == 10, "unrelated player fields survive")
	ok(approx(float(lost["gold"]), 1234.5) and lost["renown"] == 401, "lost reports gold and renown", str(lost))
	ok(lost["crew"] == 4, "lost reports 4 crew", str(lost["crew"]))
	ok(approx(float(lost["stash"]), 300.0), "lost reports half the stash", str(lost["stash"]))
	ok(lost["gold"] is float and lost["stash"] is float and lost["renown"] is int and lost["crew"] is int, "lost types", str([typeof(lost["gold"]), typeof(lost["renown"]), typeof(lost["crew"]), typeof(lost["stash"])]))
	# Result isolation from the input.
	p["corpse"]["pos"] = Vector2.ZERO
	p["crew"].clear()
	ok(player["corpse"]["pos"] == Vector2(10.0, 20.0) and player["crew"].size() == 6, "mutating the result leaves the input intact")

	# A second death halves again.
	var r2: Dictionary = Fate.restart_penalty(p)
	ok(r2["player"]["renown"] == 200 and r2["player"]["deaths"] == 4 and approx(float(r2["player"]["stash"]), 150.0), "second death halves again", str([r2["player"]["renown"], r2["player"]["deaths"], r2["player"]["stash"]]))
	ok(r2["player"]["crew"].size() == 0 and r2["lost"]["crew"] == 0, "second death keeps nobody new", str(r2["player"]["crew"].size()))
	ok(r2["lost"]["renown"] == 200, "second death loses 200 renown", str(r2["lost"]["renown"]))

	# Ties keep the earlier members; missing fields default.
	var tie: Dictionary = {"crew": [member_id("a", 0.5, 1.0), member_id("b", 0.5, 1.0), member_id("c", 0.5, 1.0)], "renown": 0, "gold": 10.0}
	var tie_before: String = str(tie.duplicate(true))
	var tie_res: Dictionary = Fate.restart_penalty(tie)
	ok(tie_res["player"]["crew"][0]["id"] == "a" and tie_res["player"]["crew"][1]["id"] == "b", "ties keep the earlier crew members", str([tie_res["player"]["crew"][0]["id"], tie_res["player"]["crew"][1]["id"]]))
	ok(tie_res["player"]["renown"] == 0 and tie_res["lost"]["renown"] == 0, "zero renown stays zero")
	ok(approx(float(tie_res["lost"]["gold"]), 10.0) and tie_res["player"]["deaths"] == 1, "missing deaths starts at one", str(tie_res["player"]["deaths"]))
	ok(tie_res["player"]["wanted"] == 0.0 and tie_res["player"]["stash"] == 0.0 and tie_res["player"]["ship_id"] == "fisher", "missing fields get defaults", str(tie_res["player"]))
	ok(str(tie) == tie_before, "tie input untouched")

	# Empty and all-dead players.
	var empty_res: Dictionary = Fate.restart_penalty({})
	var ep: Dictionary = empty_res["player"]
	ok(ep["renown"] == 0 and ep["gold"] == 0.0 and ep["wanted"] == 0.0 and ep["deaths"] == 1 and ep["stash"] == 0.0 and ep["crew"].size() == 0 and ep["ship_id"] == "fisher", "empty player gets safe defaults", str(ep))
	ok(empty_res["lost"]["gold"] == 0.0 and empty_res["lost"]["renown"] == 0 and empty_res["lost"]["crew"] == 0 and empty_res["lost"]["stash"] == 0.0, "empty player loses nothing", str(empty_res["lost"]))
	ok(not ep.has("corpse"), "empty player gains no corpse key")
	var dead_p: Dictionary = {"renown": 50, "gold": 5.0, "stash": 4.0, "crew": [member_id("d1", 1.0, 0.0), member_id("d2", 1.0, 0.05)]}
	var dead_res: Dictionary = Fate.restart_penalty(dead_p)
	ok(dead_res["player"]["crew"].size() == 0 and dead_res["lost"]["crew"] == 2, "all-dead crew leaves nobody", str(dead_res["lost"]["crew"]))
	ok(dead_res["player"]["renown"] == 25 and approx(float(dead_res["player"]["stash"]), 2.0), "renown 50 -> 25, stash 4 -> 2", str([dead_res["player"]["renown"], dead_res["player"]["stash"]]))
	ok(dead_p["crew"].size() == 2, "dead crew input untouched")

	# Broken and negative numbers.
	var weird: Dictionary = {"renown": NAN, "gold": NAN, "wanted": INF, "stash": INF, "deaths": NAN, "crew": "not an array"}
	var wr: Dictionary = Fate.restart_penalty(weird)
	var wp: Dictionary = wr["player"]
	ok(wp["renown"] == 0 and wp["gold"] == 0.0 and wp["wanted"] == 0.0 and wp["deaths"] == 1, "NAN/INF player fields stay finite", str(wp))
	ok(is_finite(wp["stash"]) and wp["stash"] == 0.0 and wp["crew"].size() == 0, "INF stash and junk crew fold to zero", str([wp["stash"], wp["crew"]]))
	ok(wr["lost"]["gold"] == 0.0 and wr["lost"]["renown"] == 0 and wr["lost"]["crew"] == 0 and wr["lost"]["stash"] == 0.0, "NAN player loses nothing reportable", str(wr["lost"]))
	var neg: Dictionary = {"renown": -200, "gold": -30.0, "stash": -10.0, "deaths": -3, "crew": []}
	var nr: Dictionary = Fate.restart_penalty(neg)
	ok(nr["player"]["renown"] == -100, "negative renown halves toward zero", str(nr["player"]["renown"]))
	ok(nr["lost"]["renown"] == 0 and nr["lost"]["gold"] == 0.0 and nr["player"]["deaths"] == 1, "negative inputs report no loss", str(nr["lost"]))
	ok(nr["player"]["stash"] == 0.0 and nr["player"]["gold"] == 0.0, "negative gold and stash zeroed", str([nr["player"]["gold"], nr["player"]["stash"]]))
	ok(approx(neg["gold"], -30.0) and neg["renown"] == -200, "negative input untouched")
	# The module also works called on an instance (both call styles of the contract API).
	var inst = Fate.new()
	ok(inst.restart_penalty({"renown": 10})["player"]["renown"] == 5, "instance call gives the same answer as the static call")
	ok(inst.escape_roll(crew_of(0.5, 2), false, rng_for(9))["chance"] == Fate.escape_roll(crew_of(0.5, 2), false, rng_for(9))["chance"], "instance escape_roll matches static")
