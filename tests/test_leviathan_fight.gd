extends SceneTree
## Headless tests for the scripted leviathan fight (scripts/combat/leviathan_fight.gd).
## Wave 11 B.3: five states with durations, a 1.2 s telegraph before every ram/bite,
## hull and crew damage on a landed strike, crew and grapeshot mitigation, the tier-1
## warranty (>= 25 s running, <= 12 s dead still) and determinism for seed + dt sequence.
##
## Run: godot --headless --path . --script tests/test_leviathan_fight.gd

const Fight = preload("res://scripts/combat/leviathan_fight.gd")

const DT: float = 1.0 / 30.0
const SEEDS: Array = [1, 2, 3, 7, 13, 42, 77, 99, 123, 555]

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


## Run a fight and return every event with its absolute time.
func collect(f, seed_value: int, ctx: Dictionary, seconds: float = 30.0,
		dt: float = DT) -> Array:
	var st: Dictionary = f.setup(seed_value)
	var out: Array = []
	var steps: int = int(ceil(seconds / dt))
	for i in steps:
		var rep: Dictionary = f.tick(st, dt, ctx)
		for e in rep["events"]:
			var ev: Dictionary = e
			var rec: Dictionary = ev.duplicate()
			rec["state_after"] = String(st["state"])
			out.append(rec)
		if bool(st["sunk"]):
			break
	return out


## First event of the given type for a given attack (ram/bite), or {}.
func first_event(events: Array, type: String, attack: String = "") -> Dictionary:
	for e in events:
		var ev: Dictionary = e
		if String(ev["type"]) != type:
			continue
		if attack != "" and String(ev.get("attack", "")) != attack:
			continue
		return ev
	return {}


func test_states_and_durations() -> void:
	ok(Fight.STATES.size() == 5, "five states are published", str(Fight.STATES))
	var want: Array = ["surface", "circle", "ram", "bite", "sound"]
	var same: bool = true
	for s in want:
		if not Fight.STATES.has(s):
			same = false
	ok(same, "the five states are surface/circle/ram/bite/sound")
	ok(near(Fight.TELEGRAPH, 1.2, 1e-9), "the telegraph constant is 1.2 s")

	var f = Fight.new()
	var st: Dictionary = f.setup(1)
	ok(String(st["state"]) == "surface", "a fight opens on the surface")
	ok(float(st["duration"]) > 0.0, "the opening state already has a duration",
		"%.2f" % float(st["duration"]))
	ok(float(st["telegraph_total"]) == 0.0, "surface has no telegraph")
	ok(not f.telegraphing(st), "telegraphing() is false on the surface")

	# walk a long running fight (it never sinks) and record the duration and telegraph
	# each state was entered with, plus the states visited
	var seen: Dictionary = {}
	var dur: Dictionary = {}
	var tele: Dictionary = {}
	var ctx: Dictionary = f.tier1_ctx(Fight.TIER1_SPEED)
	var st2: Dictionary = f.setup(7)
	for i in int(60.0 / DT):
		var rep: Dictionary = f.tick(st2, DT, ctx)
		var cur: String = String(st2["state"])
		if float(st2["state_t"]) < DT * 1.5:
			dur[cur] = float(st2["duration"])
			tele[cur] = float(st2["telegraph_total"])
		seen[cur] = true
		for e in rep["events"]:
			if String((e as Dictionary)["type"]) == "state":
				seen[String((e as Dictionary)["state"])] = true
		if bool(st2["sunk"]):
			break
	ok(seen.size() == 5, "a long fight visits all five states", str(seen.keys()))
	var all_dur: bool = true
	for k in seen.keys():
		if not dur.has(k) or float(dur[k]) <= 0.0:
			all_dur = false
	ok(all_dur, "every state carries a positive duration",
		str(dur))
	ok(near(float(tele.get("ram", 0.0)), 1.2, 1e-9), "ram telegraph is 1.2 s",
		str(tele.get("ram", -1.0)))
	ok(near(float(tele.get("bite", 0.0)), 1.2, 1e-9), "bite telegraph is 1.2 s",
		str(tele.get("bite", -1.0)))
	ok(float(tele.get("surface", 9.0)) == 0.0 and float(tele.get("circle", 9.0)) == 0.0
		and float(tele.get("sound", 9.0)) == 0.0,
		"surface, circle and sound carry no telegraph")
	ok(float(dur.get("ram", 0.0)) >= 1.2 and float(dur.get("bite", 0.0)) >= 1.2,
		"ram and bite last at least their telegraph", "%.2f / %.2f" % [
			float(dur.get("ram", 0.0)), float(dur.get("bite", 0.0))])


func test_telegraph_precedes_strike() -> void:
	var f = Fight.new()
	var events: Array = collect(f, 1, f.tier1_ctx(0.0), 12.0)
	var bad: int = 0
	var checked: int = 0
	var strikes: Array = []
	for e in events:
		var ev: Dictionary = e
		if String(ev["type"]) == "telegraph":
			continue
		if String(ev["type"]) == "hit" or String(ev["type"]) == "miss" \
				or String(ev["type"]) == "spoiled":
			strikes.append(ev)
			checked += 1
			var ait: float = float(ev["t"])
			var attack: String = String(ev["attack"])
			var found: bool = false
			for t in events:
				var tv: Dictionary = t
				if String(tv["type"]) == "telegraph" and String(tv["attack"]) == attack \
						and absf((ait - float(tv["t"])) - Fight.TELEGRAPH) <= DT + 1e-6 \
						and float(tv["seconds"]) == Fight.TELEGRAPH:
					found = true
					break
			if not found:
				bad += 1
	ok(checked >= 3, "a still ship is struck at least three times in 12 s", "%d strikes" % checked)
	ok(bad == 0, "every ram/bite strike lands exactly 1.2 s after its telegraph",
		"%d/%d bad" % [bad, checked])

	# during the telegraph the warning is visible and counts down
	var st: Dictionary = f.setup(3)
	var ctx: Dictionary = f.tier1_ctx(0.0)
	var saw_warn: bool = false
	var left_hi: float = 0.0
	var left_lo: float = 9.0
	var text_ok: bool = true
	var warned_ticks: int = 0
	var run_ticks: int = 0
	var run_short: int = 9999
	var run_long: int = 0
	var runs: int = 0
	var down_monotone: bool = true
	var prev_left: float = 9.0
	for i in int(10.0 / DT):
		f.tick(st, DT, ctx)
		if f.telegraphing(st):
			warned_ticks += 1
			run_ticks += 1
			var snap: Dictionary = f.snapshot(st)
			var left: float = float(snap["telegraph_left"])
			left_hi = maxf(left_hi, left)
			left_lo = minf(left_lo, left)
			if String(snap["warning"]) == "":
				text_ok = false
			if left > prev_left + 1e-6:
				down_monotone = false
			prev_left = left
			saw_warn = true
		else:
			if run_ticks > 0:
				runs += 1
				run_short = mini(run_short, run_ticks)
				run_long = maxi(run_long, run_ticks)
				run_ticks = 0
			prev_left = 9.0
		if bool(st["sunk"]):
			break
	ok(saw_warn, "telegraphing() is true during a warning window")
	ok(runs >= 2, "the trace shows several warnings", "%d warnings" % runs)
	ok(run_short >= int(1.2 / DT) - 1 and run_long <= int(1.2 / DT) + 1,
		"every warning lasts 1.2 s of ticks", "%d..%d ticks each" % [run_short, run_long])
	ok(warned_ticks >= int(1.2 / DT), "warnings cover real time", "%d ticks" % warned_ticks)
	ok(left_hi > 1.1 and left_lo >= 0.0, "telegraph_left counts down from 1.2 to 0",
		"%.2f..%.2f" % [left_hi, left_lo])
	ok(text_ok, "snapshot exposes a non-empty warning text while telegraphing")
	ok(down_monotone, "telegraph_left never runs backwards inside a warning")


func test_damage_and_mitigation() -> void:
	var f = Fight.new()
	# --- landed ram, no crew: raw damage
	var ctx0: Dictionary = {"ship_speed": 0.0, "crew": 0, "crew_skill": 0.0, "grapeshot": 0.0}
	var ev_ram: Dictionary = first_event(collect(f, 1, ctx0, 10.0), "hit", "ram")
	ok(not ev_ram.is_empty(), "a still ship takes a ram")
	ok(near(float(ev_ram.get("hull_dmg", 0.0)), Fight.RAM_HULL_DMG, 0.01),
		"a landed ram costs the base hull damage", "%.2f" % float(ev_ram.get("hull_dmg", 0.0)))
	ok(int(ev_ram.get("crew_dmg", 0)) >= 1, "a landed ram takes a hand or two",
		str(ev_ram.get("crew_dmg", -1)))
	var ev_bite: Dictionary = first_event(collect(f, 1, ctx0, 12.0), "hit", "bite")
	ok(not ev_bite.is_empty(), "a still ship takes a bite")
	ok(near(float(ev_bite.get("hull_dmg", 0.0)), Fight.BITE_HULL_DMG, 0.01),
		"a landed bite costs the base hull damage", "%.2f" % float(ev_bite.get("hull_dmg", 0.0)))
	ok(int(ev_bite.get("crew_dmg", 0)) == Fight.BITE_CREW_DMG,
		"a landed bite takes two hands with no crew on deck", str(ev_bite.get("crew_dmg", -1)))

	# --- crew mitigation: full crew at full skill soaks exactly 35 %
	var ctx_crew: Dictionary = {"ship_speed": 0.0, "crew": 8, "crew_skill": 1.0, "grapeshot": 0.0}
	var ev_crew: Dictionary = first_event(collect(f, 1, ctx_crew, 10.0), "hit", "ram")
	ok(not ev_crew.is_empty(), "a crewed ship still takes the hit")
	var mit: float = float(ev_crew.get("hull_dmg", 0.0))
	ok(mit < Fight.RAM_HULL_DMG, "crew on deck reduces the ram damage", "%.2f" % mit)
	ok(near(mit, Fight.RAM_HULL_DMG * (1.0 - Fight.CREW_MITIGATION), 0.05),
		"a full crew soaks exactly the crew mitigation share", "%.2f" % mit)
	var ev_crew_bite: Dictionary = first_event(collect(f, 1, ctx_crew, 12.0), "hit", "bite")
	ok(int(ev_crew_bite.get("crew_dmg", 9)) < Fight.BITE_CREW_DMG,
		"a ready crew loses fewer men to a bite", str(ev_crew_bite.get("crew_dmg", -1)))

	# --- grapeshot mitigation: half readiness soaks part of the damage
	var ctx_g05: Dictionary = {"ship_speed": 0.0, "crew": 0, "crew_skill": 0.0, "grapeshot": 0.5}
	var ev_g05: Dictionary = first_event(collect(f, 1, ctx_g05, 10.0), "hit", "ram")
	ok(not ev_g05.is_empty(), "a half volley still lets the ram land")
	var gd: float = float(ev_g05.get("hull_dmg", 0.0))
	ok(gd < Fight.RAM_HULL_DMG - 0.5, "grapeshot fire cuts the hull damage", "%.2f" % gd)
	ok(near(gd, Fight.RAM_HULL_DMG * (1.0 - Fight.GRAPES_MITIGATION * 0.5), 0.05),
		"grapeshot mitigation scales with readiness", "%.2f" % gd)

	# --- a full volley turns the beast aside: no damage at all
	var ctx_g1: Dictionary = {"ship_speed": 0.0, "crew": 0, "crew_skill": 0.0, "grapeshot": 1.0}
	var ev_g1: Dictionary = first_event(collect(f, 1, ctx_g1, 10.0), "spoiled", "ram")
	ok(not ev_g1.is_empty(), "a full volley spoils the ram")
	ok(float(ev_g1.get("hull_dmg", 1.0)) == 0.0 and int(ev_g1.get("crew_dmg", 1)) == 0,
		"a spoiled strike costs neither hull nor crew")
	ok(float(ev_g1.get("monster_dmg", 0.0)) > 0.0, "grapeshot makes the beast bleed",
		"%.1f" % float(ev_g1.get("monster_dmg", 0.0)))

	# --- damage really lands in the ship state
	var st: Dictionary = f.setup(1)
	var hull0: float = float(st["ship_hull"])
	var crew0: int = int(st["ship_crew"])
	var ctx_still: Dictionary = f.tier1_ctx(0.0)
	var first_hit: Dictionary = {}
	var rep: Dictionary = {"hit": false, "event": {}, "hull_dmg": 0.0, "crew_dmg": 0}
	for i in int(10.0 / DT):
		rep = f.tick(st, DT, ctx_still)
		if bool(rep["hit"]):
			first_hit = rep["event"]
			break
	ok(not first_hit.is_empty(), "the tick report flags the landed hit")
	ok(float(st["ship_hull"]) < hull0, "a landed hit lowers the hull in the fight state",
		"%.1f -> %.1f" % [hull0, float(st["ship_hull"])])
	ok(int(st["ship_crew"]) <= crew0, "a landed hit never raises the crew count",
		"%d -> %d" % [crew0, int(st["ship_crew"])])
	ok(near(float(rep["hull_dmg"]), hull0 - float(st["ship_hull"]), 0.05),
		"reported hull damage equals the hull actually lost")
	ok(int(rep["crew_dmg"]) == crew0 - int(st["ship_crew"]),
		"reported crew loss equals the crew actually lost")

	# --- a miss costs nothing
	var events: Array = collect(f, 7, f.tier1_ctx(Fight.TIER1_SPEED), 40.0)
	var miss: Dictionary = first_event(events, "miss")
	ok(not miss.is_empty(), "a running ship sees misses")
	ok(float(miss.get("hull_dmg", 1.0)) == 0.0 and int(miss.get("crew_dmg", 1)) == 0,
		"a miss costs neither hull nor crew")


func test_mitigation_is_mechanical() -> void:
	# the same seed, the same clock: only the ship's own speed differs. Sitting still
	# it is struck, running it is not -> the speed rule is in the maths, not a script.
	var f = Fight.new()
	var still_events: Array = collect(f, 5, f.tier1_ctx(0.0), 20.0)
	var slow_events: Array = collect(f, 5, f.tier1_ctx(1.5), 20.0)
	var run_events: Array = collect(f, 5, f.tier1_ctx(Fight.TIER1_SPEED), 20.0)
	var still_hits: int = 0
	var slow_hits: int = 0
	var run_hits: int = 0
	for e in still_events:
		if String((e as Dictionary)["type"]) == "hit":
			still_hits += 1
	for e in slow_events:
		if String((e as Dictionary)["type"]) == "hit":
			slow_hits += 1
	for e in run_events:
		if String((e as Dictionary)["type"]) == "hit":
			run_hits += 1
	ok(still_hits >= 2, "a still ship is struck repeatedly", "%d hits" % still_hits)
	ok(slow_hits >= 1, "a crawling ship is still caught", "%d hits" % slow_hits)
	ok(run_hits == 0, "a ship making hull speed is never touched", "%d hits" % run_hits)
	var brisk_events: Array = collect(f, 5, f.tier1_ctx(3.0), 20.0)
	var brisk_first: Dictionary = {}
	for e in brisk_events:
		var ev2: Dictionary = e
		if String(ev2["type"]) == "miss" or String(ev2["type"]) == "hit":
			brisk_first = ev2
			break
	var still_first: Dictionary = first_event(still_events, "hit")
	ok(String(still_first.get("type", "")) == "hit", "a still ship is hit on the first charge")
	ok(String(brisk_first.get("type", "")) == "miss",
		"a ship at 3 m/s makes the first charge fall short", String(brisk_first.get("type", "")))
	ok(absf(float(brisk_first.get("t", 0.0)) - float(still_first.get("t", 0.0))) <= 2.0 * DT,
		"the first charge comes at the same beat whatever the speed",
		"%.2f vs %.2f" % [float(still_first.get("t", 0.0)), float(brisk_first.get("t", 0.0))])
	ok(float(still_first.get("t", 0.0)) > Fight.TELEGRAPH,
		"even the first strike gets its full telegraph first",
		"%.2f s" % float(still_first.get("t", 0.0)))


func test_warranty() -> void:
	var f = Fight.new()
	var worst_still: float = 0.0
	var best_run: float = 999.0
	var still_sunk: int = 0
	var run_sunk: int = 0
	var run_hits: int = 0
	var run_misses: int = 0
	var still_states: Dictionary = {}
	for s in SEEDS:
		var still: Dictionary = f.warranty(int(s), false)
		var run: Dictionary = f.warranty(int(s), true, 40.0)
		worst_still = maxf(worst_still, float(still["survived"]))
		best_run = minf(best_run, float(run["survived"]))
		if bool(still["sunk"]):
			still_sunk += 1
		if bool(run["sunk"]):
			run_sunk += 1
		run_hits += int(run["hits"])
		run_misses += int(run["misses"])
		for k in (still["states"] as Dictionary).keys():
			still_states[k] = true
		print("MEASURE seed=%-4d still sunk=%s at %.2fs (%d hits) | running sunk=%s at %.1fs (%d hits, %d misses)" % [
			int(s), str(still["sunk"]), float(still["survived"]), int(still["hits"]),
			str(run["sunk"]), float(run["survived"]), int(run["hits"]), int(run["misses"])])
	ok(still_sunk == SEEDS.size(), "sitting still sinks the tier-1 skiff on every seed",
		"%d/%d" % [still_sunk, SEEDS.size()])
	ok(worst_still <= 12.0, "sitting still never outlives 12 s", "worst %.2f s" % worst_still)
	ok(worst_still > 3.0, "the sinking is not instant (the fight has a shape)",
		"worst %.2f s" % worst_still)
	ok(run_sunk == 0, "running survives the whole window on every seed",
		"%d sunk" % run_sunk)
	ok(best_run >= 25.0, "running survives at least 25 s on every seed",
		"shortest %.2f s" % best_run)
	ok(run_misses > 0, "the monster still attacks the running ship (it just misses)",
		"%d misses" % run_misses)
	ok(run_hits == 0, "not one ram or bite lands on the running skiff", "%d hits" % run_hits)
	ok(still_states.has("surface") and still_states.has("circle")
		and still_states.has("ram") and still_states.has("bite"),
		"the still fight goes through surface, circle, ram and bite")
	# the warranty holds at other tick sizes too
	var dt_ok: bool = true
	var dt_detail: String = ""
	for dt in [0.05, 0.1, DT]:
		var a: Dictionary = f.warranty(11, false, 30.0, float(dt))
		var b: Dictionary = f.warranty(11, true, 40.0, float(dt))
		if not bool(a["sunk"]) or float(a["survived"]) > 12.0 or bool(b["sunk"]) \
				or float(b["survived"]) < 25.0:
			dt_ok = false
			dt_detail += "dt=%.3f: still %.2f run %.2f; " % [float(dt), float(a["survived"]), float(b["survived"])]
	ok(dt_ok, "the warranty holds at dt 0.05, 0.1 and 1/30", dt_detail)
	# and with the ship's own real top speed (a tier-1 sloop does 6.2 m/s)
	var fast: Dictionary = f.warranty(3, true, 40.0)
	ok(float(fast["survived"]) >= 25.0 and not bool(fast["sunk"]),
		"the warranty uses the ship's real speed, not a cheat", "%.2f s" % float(fast["survived"]))


func test_determinism() -> void:
	var f = Fight.new()
	var ctx: Dictionary = f.tier1_ctx(2.0)
	var a: Array = collect(f, 21, ctx, 30.0)
	var b: Array = collect(f, 21, ctx, 30.0)
	var same: bool = a.size() == b.size()
	if same:
		for i in a.size():
			var x: Dictionary = a[i]
			var y: Dictionary = b[i]
			if String(x["type"]) != String(y["type"]) or absf(float(x["t"]) - float(y["t"])) > 1e-9:
				same = false
				break
			if not near(float(x.get("hull_dmg", 0.0)), float(y.get("hull_dmg", 0.0)), 1e-9):
				same = false
				break
	ok(same, "same seed and dt sequence replay the identical event stream",
		"%d events" % a.size())
	ok(a.size() > 5, "the replay has events to compare")
	var c: Array = collect(f, 22, ctx, 30.0)
	var differs: bool = c.size() != a.size()
	if not differs:
		for i in a.size():
			if absf(float((a[i] as Dictionary)["t"]) - float((c[i] as Dictionary)["t"])) > 1e-6:
				differs = true
				break
	ok(differs, "a different seed schedules a different fight")

	# snapshots are plain data and repeatable
	var st1: Dictionary = f.setup(5)
	var st2: Dictionary = f.setup(5)
	for i in 400:
		f.tick(st1, DT, ctx)
		f.tick(st2, DT, ctx)
	var s1: String = str(f.snapshot(st1))
	var s2: String = str(f.snapshot(st2))
	ok(s1 == s2, "two fights with the same seed stay identical tick for tick")
	ok(str(f.snapshot(st1)) == str(f.snapshot(st1)), "snapshot() is repeatable")
	var snap: Dictionary = f.snapshot(st1)
	var need: Array = ["state", "state_t", "duration", "telegraph", "telegraph_left",
		"warning", "gap", "ship_hull", "ship_crew", "monster_hull", "t", "seed",
		"hits", "misses", "attacks", "sunk"]
	var missing: Array = []
	for k in need:
		if not snap.has(k):
			missing.append(k)
	ok(missing.is_empty(), "snapshot publishes the whole fight state", str(missing))
	ok(not snap.has("rng") and not snap.has("events"),
		"snapshot carries no live rng and no event log")
	ok(float(snap["t"]) > 0.0 and int(snap["attacks"]) >= 0, "snapshot numbers are live")
	ok(float(st1["ship_hull"]) <= float(st1["ship_hull_max"]), "hull never exceeds its maximum")


func test_edge_cases() -> void:
	var f = Fight.new()
	var st: Dictionary = f.setup(9)
	var ctx: Dictionary = f.tier1_ctx(0.0)
	var t0: float = float(st["t"])
	var rep: Dictionary = f.tick(st, 0.0, ctx)
	ok(float(st["t"]) == t0 and (rep["events"] as Array).is_empty(),
		"a zero dt tick does nothing")
	f.tick(st, -0.5, ctx)
	ok(float(st["t"]) == t0, "a negative dt tick does nothing")
	for i in int(20.0 / DT):
		f.tick(st, DT, ctx)
		if bool(st["sunk"]):
			break
	ok(bool(st["sunk"]), "the skiff sinks inside 20 s of sitting still")
	var hull_sunk: float = float(st["ship_hull"])
	var t_sunk: float = float(st["t"])
	var rep_sunk: Dictionary = f.tick(st, DT, ctx)
	ok(float(st["t"]) == t_sunk and float(st["ship_hull"]) == hull_sunk,
		"a sunk ship's fight stops advancing")
	ok(bool(rep_sunk["sunk"]), "the tick report keeps reporting the sinking")
	ok(float(st["ship_hull"]) >= 0.0, "hull never goes negative", "%.2f" % float(st["ship_hull"]))
	ok(int(st["ship_crew"]) >= 0, "crew never goes negative", str(st["ship_crew"]))
	# a huge hull never sinks in 60 s of sitting still, so the damage loop is bounded
	var tank: Dictionary = f.setup(9, {"hull": 100000.0})
	var ctx_still: Dictionary = f.tier1_ctx(0.0)
	for i in int(60.0 / DT):
		f.tick(tank, DT, ctx_still)
	ok(not bool(tank["sunk"]) and float(tank["ship_hull"]) < 100000.0,
		"damage accumulates without ever ending the fight on a huge hull")
	ok(float(tank["ship_hull"]) > 99000.0, "damage per landed strike stays in the tens",
		"%.0f lost in 60 s" % (100000.0 - float(tank["ship_hull"])))
	# warn text helpers
	ok(String(f._warn_text("ram")).to_lower().contains("ram"), "the ram warning names the ram")
	ok(String(f._warn_text("bite")).to_lower().contains("bite"), "the bite warning names the bite")
	ok(String(f._warn_text("circle")) == "", "non-attack states have no warning text")
	# a fight closed with the default options is a tier-1 skiff
	var dflt: Dictionary = f.setup(1)
	ok(near(float(dflt["ship_hull"]), Fight.TIER1_HULL, 1e-9),
		"the default fight is the tier-1 skiff", "%.0f hull" % float(dflt["ship_hull"]))
	ok(int(dflt["ship_crew"]) == Fight.TIER1_CREW, "the default fight crews the skiff",
		str(dflt["ship_crew"]))
	var custom: Dictionary = f.setup(1, {"hull": 300.0, "crew": 9, "crew_skill": 0.6})
	ok(near(float(custom["ship_hull"]), 300.0, 1e-9) and int(custom["ship_crew"]) == 9
		and near(float(custom["crew_skill"]), 0.6, 1e-9),
		"setup() honours the hull/crew/skill overrides")


func _run() -> void:
	var t0: int = Time.get_ticks_usec()
	test_states_and_durations()
	test_telegraph_precedes_strike()
	test_damage_and_mitigation()
	test_mitigation_is_mechanical()
	test_warranty()
	test_determinism()
	test_edge_cases()
	var us: float = float(Time.get_ticks_usec() - t0)
	print("MEASURE suite=%.3f s" % (us / 1000000.0))
	ok(us < 30000000.0, "suite finishes inside 30 s")
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
