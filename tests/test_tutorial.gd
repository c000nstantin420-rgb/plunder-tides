extends SceneTree
## Headless tests for the tutorial mission (scripts/quest/tutorial.gd) and its card
## (scripts/ui/tutorial_screen.gd).
##
## tutorial.gd is pure, so every check is driven with synthetic live state. The screen is
## instantiated headless: its geometry, touch sizes, state and source contract are checked
## without a rendered frame.
## Run: godot --headless --path . --script tests/test_tutorial.gd

const Tutorial = preload("res://scripts/quest/tutorial.gd")
const Screen = preload("res://scripts/ui/tutorial_screen.gd")

const IDS := ["throttle", "helm_course", "wind_rose", "chart_course", "provisions",
	"engage", "broadside", "escape", "grapple", "prize"]
const TOTAL := 10
const EXPECT_TOTAL := {"gold": 135, "renown": 40, "rations": 6, "water": 4}
## The eight original rewards, unchanged: the two new lessons pay their own.
const BASE_REWARDS := {
	"throttle": {"gold": 10}, "helm_course": {"gold": 15}, "wind_rose": {"rations": 2},
	"chart_course": {"gold": 20}, "provisions": {"rations": 4, "water": 4},
	"engage": {"gold": 25}, "broadside": {"renown": 10}, "prize": {"gold": 50, "renown": 20},
}
const REWARD_KEYS := ["gold", "rations", "water", "renown"]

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


func near(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps


## Drives a tutorial to the given 0-based step index with real ctx dictionaries only.
## Collects the ids passed through poll() into log["adv"] / log["rewards"] when asked.
func drive(t, upto: int, log: Dictionary = {}) -> Dictionary:
	if not log.has("adv"):
		log["adv"] = []
	if not log.has("rewards"):
		log["rewards"] = []
	var ctx: Dictionary = {}
	var opened: bool = false
	var prov_polled: bool = false
	var guard: int = 0
	while t.index() < upto and guard < 400:
		guard += 1
		var id: String = String(t.current().get("id", ""))
		match id:
			"throttle":
				ctx["throttle"] = 0.8
				ctx["speed_kn"] = 3.0
			"helm_course":
				ctx["course_on"] = true
				ctx["helm_err_deg"] = 4.0
			"wind_rose":
				ctx["point_of_sail"] = "broad_reach"
				ctx["speed_kn"] = 3.0
				ctx["dt"] = 0.5
			"chart_course":
				if not opened:
					ctx["chart_open"] = true
					ctx["course_port"] = ""
					opened = true
				else:
					ctx["chart_open"] = false
					ctx["course_port"] = "port_tortuga"
					# a plotted course is not arrival: the live arrival signal is required
					ctx["at_port"] = true
					ctx["arrived_port"] = "port_tortuga"
			"provisions":
				ctx["crew_open"] = true
				ctx["crew_living"] = 3
				ctx["cargo_used"] = 0
				ctx["water"] = 10.0
				# the first poll at the step latches the store baseline (and must fail);
				# the second one loads a unit, so a number really moved
				ctx["rations"] = 10.0 if not prov_polled else 11.0
			"engage":
				ctx["enemy_id"] = "merchant_1"
				ctx["enemy_dist_m"] = 300.0
				ctx["engaged"] = true
				ctx["boarding"] = true
				if not ctx.has("shots_fired"):
					ctx["shots_fired"] = 0
			"broadside":
				ctx["shots_fired"] = int(ctx.get("shots_fired", 0)) + 1
			"escape":
				# the player presses BREAK OFF: the action shuts, the hulls part 180..260 m
				# and the 12 s gun clock starts
				ctx["engaged"] = false
				ctx["boarding"] = false
				ctx["enemy_dist_m"] = 220.0
				ctx["reload_s"] = 12.0
			"grapple":
				# she closes again inside 25 m and the rail locks
				ctx["reload_s"] = 0.0
				ctx["enemy_id"] = "merchant_1"
				ctx["enemy_dist_m"] = 20.0
				ctx["engaged"] = true
				ctx["boarding"] = true
			"prize":
				ctx["prize_taken"] = true
				ctx["boarding_won"] = true
				ctx["boarding"] = false
			_:
				break
		var res: Dictionary = t.poll(ctx)
		if id == "provisions":
			prov_polled = true
		for a in res.get("advanced", []):
			log["adv"].append(String(a))
		for r in res.get("rewards", []):
			log["rewards"].append(String((r as Dictionary).get("id", "")))
	return ctx


func _run() -> void:
	_test_source()
	_test_definition()
	_test_initial_and_idle()
	_test_step_checks()
	_test_latches_and_wind()
	_test_broadside_baseline()
	_test_step_guards()
	_test_full_run()
	_test_rewards_and_replay()
	_test_robustness()
	_test_screen()
	_test_card_text_matches_check()
	_test_combat_rules_taught()
	await _test_main_wiring()
	print("")
	print("RESULT tutorial: %d passed, %d failed" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------- source contract

func _test_source() -> void:
	var ts: String = FileAccess.get_file_as_string("res://scripts/quest/tutorial.gd")
	var ss: String = FileAccess.get_file_as_string("res://scripts/ui/tutorial_screen.gd")
	ok(ts.length() > 2000, "tutorial.gd readable", "len=%d" % ts.length())
	ok(ss.length() > 2000, "tutorial_screen.gd readable", "len=%d" % ss.length())
	ok(ts.begins_with("extends RefCounted"), "tutorial.gd extends RefCounted")
	for tok in ["Game.", "DB.", "print(", "class_name", "get_node", "add_child", "preload"]:
		ok(ts.find(tok) == -1, "tutorial.gd free of '%s'" % tok)
	for tok in ["Game.", "DB.section", "DB.ship", "print(", "class_name", "preload"]:
		ok(ss.replace("ThemeDB.", "ThemeDB").find(tok) == -1, "tutorial_screen.gd free of '%s'" % tok)
	for fn in ["func open(", "func close(", "func is_open(", "func state(", "func refresh(",
			"func sync(", "func layout_for(", "func font_sizes(", "func reward_text("]:
		ok(ss.find(fn) != -1, "tutorial_screen.gd has %s" % fn)
	ok(ss.find("draw_multiline_string") != -1, "screen wraps the explanation")
	ok(ss.find(".poll(") == -1, "screen never polls the mission")
	ok(ss.find("tut.poll") == -1, "screen never advances the mission")
	ok(ts.find("RandomNumberGenerator") == -1 and ts.find("randi") == -1,
		"tutorial.gd uses no rng (deterministic)")


# ---------------------------------------------------------------- definition

func _test_definition() -> void:
	var t = Tutorial.new()
	ok(t is RefCounted, "Tutorial.new() is RefCounted")
	ok(t.total() == TOTAL, "total() is 10", "total=%d" % t.total())
	var steps: Array = t.steps()
	ok(steps.size() == TOTAL, "steps() returns 10 definitions")
	var ids: Array = []
	var titles: Dictionary = {}
	var ok_fields: int = 0
	var ok_text: int = 0
	var ok_reward: int = 0
	for s in steps:
		ids.append(String(s.get("id", "")))
		titles[String(s.get("title", ""))] = true
		if s.has("id") and s.has("title") and s.has("text") and s.has("target") \
				and s.has("reward") and String(s.get("id", "")) != "" \
				and String(s.get("title", "")) != "" and String(s.get("target", "")) != "":
			ok_fields += 1
		var txt: String = String(s.get("text", ""))
		# 1-2 sentences, long enough to teach, short enough for a 3-line card
		if txt.count(".") >= 1 and txt.count(".") <= 2 and txt.length() >= 80 \
				and txt.length() <= 170 and String(s.get("target", "")).length() <= 34:
			ok_text += 1
		var rw = s.get("reward", {})
		if typeof(rw) == TYPE_DICTIONARY and (rw as Dictionary).size() >= 1:
			var clean: bool = true
			for k in (rw as Dictionary).keys():
				if not REWARD_KEYS.has(String(k)) or float((rw as Dictionary)[k]) <= 0.0:
					clean = false
			if clean:
				ok_reward += 1
	ok(ids == IDS, "step ids in contract order", str(ids))
	ok(titles.size() == TOTAL, "titles are unique", "unique=%d" % titles.size())
	ok(ok_fields == TOTAL, "every step has id/title/text/target/reward", "%d/%d" % [ok_fields, TOTAL])
	ok(ok_text == TOTAL, "every explanation is 1-2 sentences and fits the card", "%d/%d" % [ok_text, TOTAL])
	ok(ok_reward == TOTAL, "every step carries a positive reward", "%d/%d" % [ok_reward, TOTAL])
	ok(t.step_ids() == IDS, "step_ids() matches the order")
	# steps() must be a copy: editing it cannot corrupt the mission
	var copy: Array = t.steps()
	copy[0]["title"] = "HACKED"
	copy.clear()
	ok(String(t.steps()[0]["title"]) == "Set the sail" and t.total() == TOTAL,
		"steps() hands out deep copies")


# ---------------------------------------------------------------- initial state / idle

func _test_initial_and_idle() -> void:
	var t = Tutorial.new()
	var st: Dictionary = t.state()
	for key in ["step", "total", "text", "target", "id", "title", "reward", "done"]:
		ok(st.has(key), "state() publishes '%s'" % key)
	ok(int(st.get("step", 0)) == 1, "starts at step 1")
	ok(int(st.get("total", 0)) == TOTAL, "state total is 10")
	ok(String(st.get("id", "")) == "throttle", "first step is throttle")
	ok(String(st.get("text", "")) == String(t.steps()[0]["text"]), "state text is the step text")
	ok(String(st.get("target", "")) == String(t.steps()[0]["target"]), "state target is the step target")
	ok(bool(st.get("done", true)) == false, "not done at start")
	ok(t.index() == 0 and not t.done(), "index 0 and done false")
	ok(t.rewards_claimed().is_empty() and t.reward_total().is_empty(), "no rewards at start")
	ok(not t.check({}), "check({}) is false on a fresh mission")
	ok(t.meter({}) == 0.0, "meter({}) is 0 on a fresh mission")

	# empty ctx fails every step's check, one assertion per step
	for id in IDS:
		ok(not t.check_step(String(id), {}), "step '%s' fails on empty state" % String(id))
	# odd-but-empty ctx: zeros, wrong types, NaN
	var junk: Dictionary = {"throttle": 0.0, "speed_kn": 0.0, "course_on": false,
		"helm_err_deg": 180.0, "point_of_sail": "", "chart_open": false, "course_port": "",
		"crew_open": false, "rations": 0.0, "water": 0.0, "crew_living": 0,
		"enemy_id": "", "enemy_dist_m": -1.0, "engaged": false, "shots_fired": 0,
		"boarding": false, "boarding_won": false, "prize_taken": false, "struck": false, "dt": 0.0,
		"reload_s": 0.0, "break_off": false}
	for id in IDS:
		ok(not t.check_step(String(id), junk), "step '%s' fails on zeroed state" % String(id))
		ok(not t.check_step(String(id), {"throttle": NAN, "speed_kn": NAN, "helm_err_deg": NAN,
			"enemy_dist_m": NAN, "rations": NAN}), "step '%s' survives NaN state" % String(id))
	# doing nothing for a long time never advances
	var advanced: Array = []
	for i in 40:
		var res: Dictionary = t.poll({"dt": 5.0})
		for a in res.get("advanced", []):
			advanced.append(a)
	ok(advanced.is_empty() and t.index() == 0, "40 empty polls advance nothing")
	ok(t.rewards_claimed().is_empty(), "40 empty polls grant no reward")
	var res2: Dictionary = t.poll({})
	ok(int(res2.get("step", 0)) == 1 and bool(res2.get("done", true)) == false,
		"poll({}) result reports step 1, not done")


# ---------------------------------------------------------------- per-step checks

func _test_step_checks() -> void:
	# ---- step 1: throttle
	var t = Tutorial.new()
	ok(not t.check({"throttle": 0.59, "speed_kn": 3.0}), "throttle: 59% fails")
	ok(not t.check({"throttle": 0.9, "speed_kn": 1.99}), "throttle: under 2 kn fails")
	ok(not t.check({"throttle": 0.9}), "throttle: missing speed fails")
	ok(not t.check({"speed_kn": 4.0}), "throttle: missing throttle fails")
	ok(t.check({"throttle": 0.6, "speed_kn": 2.0}), "throttle: 60% and 2.0 kn passes (boundary)")
	ok(t.check({"throttle": 1.0, "speed_kn": 5.0}), "throttle: full sail passes")
	ok(t.meter({"throttle": 0.3, "speed_kn": 1.0}) > 0.0 and t.meter({"throttle": 0.3, "speed_kn": 1.0}) < 1.0,
		"throttle meter is partial mid-way")
	ok(near(t.meter({"throttle": 0.6, "speed_kn": 2.0}), 1.0), "throttle meter reaches 1 at target")
	var r1: Dictionary = t.poll({"throttle": 0.8, "speed_kn": 3.0})
	ok(r1.get("advanced", []) == ["throttle"], "poll advances step 1 when check passes")
	ok(t.index() == 1, "index is 1 after step 1")
	ok(r1.get("rewards", []).size() == 1, "step 1 emits one reward")
	var ev1: Dictionary = r1.get("rewards", [])[0]
	ok(String(ev1.get("id", "")) == "throttle" and int((ev1.get("reward", {}) as Dictionary).get("gold", 0)) == 10,
		"step 1 reward is 10 gold")

	# ---- step 2: helm + course AUTO
	var t2 = Tutorial.new()
	drive(t2, 1)
	ok(not t2.check({"course_on": false, "helm_err_deg": 2.0}), "helm: AUTO off fails")
	ok(not t2.check({"course_on": true, "helm_err_deg": 20.1}), "helm: 20.1 deg error fails")
	ok(not t2.check({"course_on": true}), "helm: missing error fails")
	ok(not t2.check({"helm_err_deg": 0.0}), "helm: missing AUTO fails")
	ok(t2.check({"course_on": true, "helm_err_deg": 20.0}), "helm: AUTO within 20 deg passes (boundary)")
	ok(not t2.check({"course_on": 1, "helm_err_deg": 0.0}), "helm: truthy int is not a bool AUTO")
	ok(near(t2.meter({"course_on": true, "helm_err_deg": 0.0}), 1.0), "helm meter 1 when on course")
	ok(t2.meter({"course_on": false, "helm_err_deg": 0.0}) == 0.0, "helm meter 0 with AUTO off")
	var r2: Dictionary = t2.poll({"course_on": true, "helm_err_deg": 3.0})
	ok(r2.get("advanced", []) == ["helm_course"], "poll advances step 2 when check passes")
	ok(t2.index() == 2, "index is 2 after step 2")

	# ---- step 4: the chart step counts REAL ARRIVAL, not a set course
	# BUG 3: the old check passed on chart-open + course-set, so the step completed while
	# the player was still at sea. Every proxy below must fail; only the live harbour
	# signal (main._near_port) closes the lesson.
	var t4 = Tutorial.new()
	drive(t4, 3)
	ok(not t4.check({"course_port": "port_tortuga"}), "chart: course port without opening chart fails")
	var r4a: Dictionary = t4.poll({"course_port": "port_tortuga"})
	ok(r4a.get("advanced", []).is_empty() and t4.index() == 3, "chart: never opened, no advance")
	var r4b: Dictionary = t4.poll({"chart_open": true})
	ok(r4b.get("advanced", []).is_empty() and t4.index() == 3, "chart: open without a course does not advance")
	ok(t4.meter({"chart_open": true}) > 0.0 and t4.meter({"chart_open": true}) < 1.0,
		"chart meter half after opening the chart")
	var r4c: Dictionary = t4.poll({"chart_open": false, "course_port": "port_tortuga"})
	ok(r4c.get("advanced", []).is_empty() and t4.index() == 3,
		"chart: a course merely set never passes (no arrival)")
	ok(not t4.check({"course_port": "port_tortuga"}), "chart: course set, no harbour, no pass")
	ok(not t4.check({"chart_open": true, "course_port": "port_tortuga"}),
		"chart: the chart being open over a set course is not arrival")
	var r4d: Dictionary = t4.poll({"at_port": true, "arrived_port": "port_tortuga"})
	ok(r4d.get("advanced", []).is_empty() and t4.index() == 3,
		"chart: arriving with no plotted course does not pass")
	ok(not t4.check({"course_port": "port_tortuga", "at_port": true, "arrived_port": "port_otter"}),
		"chart: arriving at another port than the course is not the lesson")
	ok(t4.check({"course_port": "port_tortuga", "at_port": true}),
		"chart: the harbour signal alone closes the lesson")
	var r4e: Dictionary = t4.poll({"chart_open": false, "course_port": "port_tortuga",
		"at_port": true, "arrived_port": "port_tortuga"})
	ok(r4e.get("advanced", []) == ["chart_course"],
		"chart: real arrival inside the plotted harbour passes")
	ok(t4.index() == 4, "index is 4 after chart step")

	# ---- step 5: provisions / crew
	var t5 = Tutorial.new()
	drive(t5, 4)
	ok(not t5.check_step("provisions", {"rations": 10.0, "water": 10.0, "crew_living": 3}),
		"provisions: stores alone fail without opening the crew screen")
	var r5a: Dictionary = t5.poll({"crew_open": true, "rations": 3.0, "water": 10.0, "crew_living": 3})
	ok(r5a.get("advanced", []).is_empty() and t5.index() == 4, "provisions: 3 rations fails")
	var r5b: Dictionary = t5.poll({"crew_open": true, "rations": 10.0, "water": 3.0, "crew_living": 3})
	ok(r5b.get("advanced", []).is_empty() and t5.index() == 4, "provisions: 3 water fails")
	var r5c: Dictionary = t5.poll({"crew_open": true, "rations": 10.0, "water": 10.0, "crew_living": 2})
	ok(r5c.get("advanced", []).is_empty() and t5.index() == 4, "provisions: 2 hands fails")
	var r5d: Dictionary = t5.poll({"crew_open": false, "rations": 10.0, "water": 10.0, "crew_living": 3})
	ok(r5d.get("advanced", []) == ["provisions"], "provisions: crew screen seen + stores passes")
	ok(t5.index() == 5, "index is 5 after provisions step")

	# BUG 3 guard: full stores that never move are NOT the lesson. The panel may be open
	# and the numbers healthy; without a move the step stays open (the old proxy passed).
	var tg = Tutorial.new()
	drive(tg, 4)
	tg.poll({"crew_open": true, "rations": 10.0, "water": 10.0, "crew_living": 3, "cargo_used": 2})
	var still: Dictionary = tg.poll({"crew_open": false, "rations": 10.0, "water": 10.0,
		"crew_living": 3, "cargo_used": 2})
	ok(still.get("advanced", []).is_empty() and tg.index() == 4,
		"provisions: full stores that never move never pass")
	ok(not tg.check({"crew_open": true, "rations": 10.0, "water": 10.0, "crew_living": 3, "cargo_used": 2}),
		"provisions: a static healthy store count is not the act")
	ok(not tg.check({"crew_open": false, "rations": 10.0, "water": 10.0, "crew_living": 3,
		"cargo_used": 2, "pumped": true}),
		"provisions: the bilge pump moving water is not a store change")
	tg.poll({"rations": 9.0, "water": 10.0, "crew_living": 3, "cargo_used": 2})
	ok(tg.index() == 5, "provisions: one unit loaded or consumed closes the step")

	# ---- step 6: a fight that was actually joined, inside 400 m
	var t6 = Tutorial.new()
	drive(t6, 5)
	ok(not t6.check({"enemy_id": "", "enemy_dist_m": 100.0, "boarding": true}), "engage: no enemy fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 400.0, "boarding": true}), "engage: 400 m fails (strict)")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 450.0, "boarding": true}), "engage: 450 m fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": -1.0, "boarding": true}), "engage: -1 m fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 300.0, "engaged": true}),
		"engage: a duel merely being open is not a joined fight")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 300.0}), "engage: range alone fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 300.0, "boarding": 1}),
		"engage: int is not a bool grapple")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 300.0, "engaged": "yes"}),
		"engage: string is not a bool")
	ok(t6.check({"enemy_id": "m1", "enemy_dist_m": 399.9, "boarding": true}), "engage: grapple at 399.9 m passes")
	ok(t6.check({"enemy_id": "m1", "enemy_dist_m": 70.0, "boarding": true}), "engage: grapple at 70 m passes")
	ok(t6.check({"enemy_id": "m1", "enemy_dist_m": 250.0, "boarding_won": true}), "engage: a won boarding passes")
	ok(t6.check({"enemy_id": "m1", "enemy_dist_m": 250.0, "prize_taken": true}), "engage: a taken prize passes")
	ok(t6.check({"enemy_id": "m1", "enemy_dist_m": 250.0, "struck": true}), "engage: colours struck passes")
	ok(t6.meter({"enemy_id": "m1", "enemy_dist_m": 200.0, "boarding": false}) < 1.0,
		"engage meter below 1 before the fight is joined")
	ok(near(t6.meter({"enemy_id": "m1", "enemy_dist_m": 200.0, "boarding": true}), 1.0),
		"engage meter 1 once the fight is joined in range")
	var r6: Dictionary = t6.poll({"enemy_id": "m1", "enemy_dist_m": 350.0, "boarding": true, "shots_fired": 0})
	ok(r6.get("advanced", []) == ["engage"], "poll advances step 6 when check passes")
	ok(t6.index() == 6, "index is 6 after engage step")

	# ---- step 8: BREAK OFF — the escape that costs 12 s of reload
	var t7 = Tutorial.new()
	drive(t7, 7)
	ok(t7.index() == 7 and String(t7.current().get("id", "")) == "escape",
		"escape: reached at index 7")
	ok(not t7.check({}), "escape: empty ctx fails")
	ok(not t7.check({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": true, "shots_fired": 1}),
		"escape: a fight still running never passes, however far off")
	ok(not t7.check({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": true, "reload_s": 9.0, "shots_fired": 1}),
		"escape: the gun clock running while the action is still open fails")
	ok(t7.check({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": false, "reload_s": 12.0, "shots_fired": 1}),
		"escape: the BREAK OFF gun clock (reload_s) passes")
	ok(t7.check({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": false, "break_off": true, "shots_fired": 1}),
		"escape: a break_off latch passes too")
	ok(t7.check({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": false, "shots_fired": 1}),
		"escape: 220 m apart with a shot fired passes on the legacy keys alone")
	ok(not t7.check({"enemy_id": "m1", "enemy_dist_m": 300.0, "engaged": false, "shots_fired": 1}),
		"escape: 300 m apart is not the separation BREAK OFF leaves")
	ok(not t7.check({"enemy_id": "m1", "enemy_dist_m": 177.0, "engaged": false, "shots_fired": 1}),
		"escape: 177 m fails (BREAK OFF leaves 180..260)")
	ok(not t7.check({"enemy_id": "m1", "enemy_dist_m": 276.0, "engaged": false, "shots_fired": 1}),
		"escape: 276 m fails")
	ok(t7.check({"enemy_id": "m1", "enemy_dist_m": 700.0, "engaged": false, "reload_s": 8.0, "shots_fired": 1}),
		"escape: the gun clock proves the BREAK OFF wherever the hulls drifted to")
	ok(not t7.check({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": false, "reload_s": 0.0, "shots_fired": 1}),
		"escape: a wired reload_s at 0 with no skip is not a break off")
	ok(t7.check({"enemy_id": "m1", "enemy_dist_m": 180.0, "engaged": false, "shots_fired": 1}),
		"escape: 180 m passes (boundary)")
	ok(t7.check({"enemy_id": "m1", "enemy_dist_m": 260.0, "engaged": false, "shots_fired": 1}),
		"escape: 260 m passes (boundary)")
	ok(not t7.check({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": false, "shots_fired": 0}),
		"escape: no shot fired this fight, no proof the fight was left")
	ok(not t7.check({"enemy_id": "", "enemy_dist_m": 220.0, "engaged": false, "shots_fired": 1}),
		"escape: no enemy in sight")
	ok(t7.meter({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": true, "shots_fired": 1}) > 0.0
		and t7.meter({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": true, "shots_fired": 1}) < 1.0,
		"escape: meter is partial while the fight is still on")
	ok(near(t7.meter({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": false, "reload_s": 12.0, "shots_fired": 1}), 1.0),
		"escape: meter 1 once clear")
	var r7: Dictionary = t7.poll({"enemy_id": "m1", "enemy_dist_m": 220.0, "engaged": false, "reload_s": 12.0, "shots_fired": 1})
	ok(r7.get("advanced", []) == ["escape"], "poll advances the escape step")
	ok(t7.index() == 8, "index is 8 after the escape step")

	# ---- step 9: GRAPPLE under 25 m, the fast way to a deck fight
	var t9 = Tutorial.new()
	drive(t9, 8)
	ok(t9.index() == 8 and String(t9.current().get("id", "")) == "grapple",
		"grapple: reached at index 8")
	ok(not t9.check({}), "grapple: empty ctx fails")
	ok(not t9.check({"enemy_id": "m1", "enemy_dist_m": 30.0, "boarding": true}),
		"grapple: a lock at 30 m breaks the 25 m rule")
	ok(not t9.check({"enemy_id": "m1", "enemy_dist_m": 25.0, "boarding": true}),
		"grapple: 25 m is the edge, not inside it")
	ok(t9.check({"enemy_id": "m1", "enemy_dist_m": 24.9, "boarding": true}),
		"grapple: 24.9 m passes")
	ok(not t9.check({"enemy_id": "", "enemy_dist_m": 20.0, "boarding": true}),
		"grapple: a lock with no enemy named fails")
	ok(t9.check({"boarding_won": true}), "grapple: a won boarding proves the grapple")
	ok(not t9.check({"prize_taken": true}), "grapple: a prize taken by gunfire is not a locked rail")
	ok(not t9.check({"prize": true}), "grapple: the 'prize' alias alone proves no grapple either")
	ok(not t9.check({"struck": true}), "grapple: colours struck by gunfire is not a grapple")
	ok(not t9.check({"engaged": true, "enemy_id": "m1", "enemy_dist_m": 20.0}),
		"grapple: a duel open at 20 m is not a locked rail")
	ok(near(t9.meter({"enemy_id": "m1", "enemy_dist_m": 20.0, "boarding": true}), 1.0),
		"grapple meter 1 when the rail is locked")
	ok(t9.meter({"enemy_id": "m1", "enemy_dist_m": 300.0, "engaged": true}) > 0.0
		and t9.meter({"enemy_id": "m1", "enemy_dist_m": 300.0, "engaged": true}) < 1.0,
		"grapple meter is partial inside the duel")
	var r9: Dictionary = t9.poll({"enemy_id": "m1", "enemy_dist_m": 20.0, "boarding": true})
	ok(r9.get("advanced", []) == ["grapple"], "poll advances the grapple step")
	ok(t9.index() == 9, "index is 9 after the grapple step")

	# ---- step 10: the deck fight has to be FINISHED, not merely grappled
	var t8 = Tutorial.new()
	drive(t8, 9)
	ok(not t8.check({}), "prize: empty fails")
	ok(not t8.check({"engaged": true, "enemy_dist_m": 50.0}), "prize: being engaged fails")
	ok(not t8.check({"boarding": 1}), "prize: int is not a bool boarding")
	ok(not t8.check({"boarding": true}), "prize: a grapple in progress does NOT pass")
	ok(not t8.check({"boarding": true, "prize_taken": false, "struck": false, "boarding_won": false}),
		"prize: an unfinished boarding is not a prize")
	ok(near(t8.meter({"boarding": true}), 0.6), "prize: a live grapple shows 0.6, never 1.0",
		"meter=%s" % t8.meter({"boarding": true}))
	ok(t8.check({"boarding_won": true}), "prize: a won boarding passes")
	ok(t8.check({"prize_taken": true}), "prize: prize taken passes")
	ok(t8.check({"prize": true}), "prize: the 'prize' alias is read too")
	ok(t8.check({"struck": true}), "prize: colours struck passes")
	ok(near(t8.meter({"prize_taken": true}), 1.0), "prize meter 1 when satisfied")
	var stuck: Dictionary = t8.poll({"boarding": true})
	ok(stuck.get("advanced", []).is_empty() and t8.index() == 9,
		"poll does not advance on an unfinished boarding")
	var repulse: Dictionary = t8.poll({"boarding": true, "boarding_won": false, "prize_taken": false, "struck": false})
	ok(repulse.get("advanced", []).is_empty() and t8.index() == 9,
		"a repulsed board never passes the prize step")
	var r8: Dictionary = t8.poll({"boarding_won": true})
	ok(r8.get("advanced", []) == ["prize"] and bool(r8.get("done", false)),
		"step 10 completes the mission on a won boarding")
	ok(t8.done() and t8.index() == TOTAL, "done() and index 10 after the last step")
	ok(t8.current().is_empty(), "current() is {} when done")
	ok(not t8.check({"prize_taken": true}), "check() is false once done")


# ---------------------------------------------------------------- wind step latches

func _test_latches_and_wind() -> void:
	var t = Tutorial.new()
	drive(t, 2)
	ok(t.index() == 2, "wind: reached step 3")
	ok(not t.check({"point_of_sail": "beam_reach", "speed_kn": 3.0}),
		"wind: good point fails before any time is held")
	ok(t.meter({"point_of_sail": "beam_reach", "speed_kn": 3.0}) == 0.0,
		"wind: meter 0 before the hold starts")
	var res: Dictionary = t.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 0.0})
	ok(res.get("advanced", []).is_empty() and t.index() == 2, "wind: zero dt does not advance")
	# a single huge dt is capped at 1 s, so a hitch cannot buy the hold
	t.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 50.0})
	ok(t.index() == 2, "wind: one 50 s poll only counts 1 s")
	ok(near(t.meter({"point_of_sail": "beam_reach", "speed_kn": 3.0}), 1.0 / 3.0, 0.01),
		"wind: meter shows exactly the capped second")
	# a bad point clears the timer, then five 0.5 s polls: hold 2.5 s
	t.poll({"point_of_sail": "in_irons", "speed_kn": 3.0, "dt": 0.5})
	ok(t.meter({"point_of_sail": "beam_reach", "speed_kn": 3.0}) == 0.0,
		"wind: in irons resets the hold to zero")
	for i in 5:
		t.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 0.5})
	ok(t.index() == 2, "wind: 2.5 s held is not enough")
	ok(t.meter({"point_of_sail": "beam_reach", "speed_kn": 3.0}) > 0.0
		and t.meter({"point_of_sail": "beam_reach", "speed_kn": 3.0}) < 1.0,
		"wind: meter shows the partial hold")
	var last: Dictionary = t.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 0.5})
	ok(last.get("advanced", []) == ["wind_rose"] and t.index() == 3,
		"wind: 3.0 s on a beam reach advances")

	# close hauled and in irons are not fast points; the timer resets on a bad point
	var tw = Tutorial.new()
	drive(tw, 2)
	for i in 8:
		tw.poll({"point_of_sail": "in_irons", "speed_kn": 3.0, "dt": 1.0})
	ok(tw.index() == 2, "wind: in irons never advances")
	for i in 8:
		tw.poll({"point_of_sail": "close_hauled", "speed_kn": 3.0, "dt": 1.0})
	ok(tw.index() == 2, "wind: close hauled never advances")
	for i in 8:
		tw.poll({"point_of_sail": "running", "speed_kn": 2.0, "dt": 1.0})
	ok(tw.index() == 2, "wind: running under 2.5 kn never advances")
	tw.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 1.0})
	tw.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 1.0})
	ok(tw.index() == 2, "wind: 2 s held, not yet")
	tw.poll({"point_of_sail": "in_irons", "speed_kn": 3.0, "dt": 1.0})
	tw.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 1.0})
	tw.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 1.0})
	ok(tw.index() == 2, "wind: a bad point resets the hold (back to 2 s)")
	tw.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 1.0})
	ok(tw.index() == 3, "wind: three clean seconds after the reset advance")

	# running counts at 2.5 kn exactly (boundary)
	var tr = Tutorial.new()
	drive(tr, 2)
	for i in 3:
		tr.poll({"point_of_sail": "running", "speed_kn": 2.5, "dt": 1.0})
	ok(tr.index() == 3, "wind: running at 2.5 kn for 3 s passes (boundary)")
	var tr2 = Tutorial.new()
	drive(tr2, 2)
	for i in 3:
		tr2.poll({"point_of_sail": "broad_reach", "speed_kn": 2.5, "dt": 1.0})
	ok(tr2.index() == 3, "wind: broad reach at 2.5 kn for 3 s passes")


# ---------------------------------------------------------------- broadside baseline

func _test_broadside_baseline() -> void:
	# fresh tutorial at the broadside step: 0 shots is not a broadside
	var t = Tutorial.new()
	drive(t, 6)
	ok(t.index() == 6, "broadside: reached step 7")
	ok(not t.check({"shots_fired": 0}), "broadside: 0 shots fails")
	var res: Dictionary = t.poll({"shots_fired": 0, "dt": 1.0})
	ok(res.get("advanced", []).is_empty() and t.index() == 6, "broadside: polls with 0 shots do not advance")
	ok(not t.check({"shots_fired": true}), "broadside: bool is not a shot count")
	ok(t.check({"shots": 1}), "broadside: the short 'shots' alias is read too")
	t.poll({"shots_fired": 1})
	ok(t.index() == 7, "broadside: one shot fired advances")

	# shots fired BEFORE engaging do not count
	var t2 = Tutorial.new()
	var ctx: Dictionary = drive(t2, 5)
	ctx["enemy_id"] = "merchant_1"
	ctx["enemy_dist_m"] = 300.0
	ctx["engaged"] = true
	ctx["boarding"] = true
	ctx["shots_fired"] = 4
	var re: Dictionary = t2.poll(ctx)
	ok(re.get("advanced", []) == ["engage"] and t2.index() == 6, "baseline: engaged with 4 old shots")
	ok(not t2.check({"shots_fired": 4}), "baseline: the 4 old shots do not count")
	ok(not t2.check({"shots_fired": 3}), "baseline: fewer shots than baseline never count")
	t2.poll({"shots_fired": 4})
	ok(t2.index() == 6, "baseline: polling the same shot count does not advance")
	t2.poll({"shots_fired": 5})
	ok(t2.index() == 7, "baseline: the 5th shot advances")
	# only one reward per step even if the poll is repeated
	var grants: Array = []
	for i in 5:
		var rr: Dictionary = t2.poll({"shots_fired": 99})
		for g in rr.get("rewards", []):
			grants.append(g)
	ok(grants.is_empty(), "no reward is re-emitted for an already completed step")


# ---------------------------------------------------------------- full run

func _test_full_run() -> void:
	var t = Tutorial.new()
	var log: Dictionary = {}
	drive(t, TOTAL, log)
	ok(t.done(), "full run: done()")
	ok(t.index() == TOTAL, "full run: index 10")
	ok(log["adv"] == IDS, "full run: steps advanced in order", str(log["adv"]))
	ok(log["rewards"] == IDS, "full run: one reward event per step, in order", str(log["rewards"]))
	var st: Dictionary = t.state()
	ok(bool(st.get("done", false)) == true, "full run: state done true")
	ok(int(st.get("step", 0)) == TOTAL and int(st.get("total", 0)) == TOTAL,
		"full run: state step clamps to total 10")
	ok(String(st.get("id", "")) == "complete", "full run: state id complete")
	ok(String(st.get("text", "")).length() > 20, "full run: completion text is published")
	ok(String(st.get("target", "")) == "Mission complete", "full run: completion target")
	ok((st.get("reward", {}) as Dictionary).is_empty(), "full run: no reward on the completion card")
	ok(t.reward_total() == EXPECT_TOTAL, "full run: reward total is 135g/40 renown/6 rations/4 water", str(t.reward_total()))
	var claims: Array = t.rewards_claimed()
	ok(claims.size() == TOTAL, "full run: exactly 10 reward log entries")
	var seen: Dictionary = {}
	for c in claims:
		seen[String((c as Dictionary).get("id", ""))] = int(seen.get(String((c as Dictionary).get("id", "")), 0)) + 1
	var all_once: bool = true
	for id in IDS:
		if int(seen.get(id, 0)) != 1:
			all_once = false
	ok(all_once, "full run: every step id rewarded exactly once")
	ok(near(t.meter({}), 1.0), "full run: meter is 1 when done")
	# polling after completion changes nothing and emits nothing
	var after: Dictionary = t.poll({"throttle": 1.0, "speed_kn": 5.0, "prize_taken": true})
	ok(after.get("advanced", []).is_empty() and after.get("rewards", []).is_empty(),
		"full run: polls after completion are inert")
	ok(t.reward_total() == EXPECT_TOTAL and t.rewards_claimed().size() == TOTAL,
		"full run: rewards unchanged after extra polls")


# ---------------------------------------------------------------- rewards, replay, determinism

func _test_rewards_and_replay() -> void:
	# determinism: two runs of the same ctx script agree
	var ta = Tutorial.new()
	var tb = Tutorial.new()
	var la: Dictionary = {}
	var lb: Dictionary = {}
	drive(ta, TOTAL, la)
	drive(tb, TOTAL, lb)
	ok(la["adv"] == lb["adv"] and la["rewards"] == lb["rewards"],
		"determinism: identical scripts produce identical events")
	ok(ta.state() == tb.state(), "determinism: identical final state()")
	ok(ta.reward_total() == tb.reward_total(), "determinism: identical reward totals")
	# replay
	ta.reset()
	ok(ta.index() == 0 and not ta.done(), "reset returns to step 1")
	ok(ta.rewards_claimed().is_empty() and ta.reward_total().is_empty(), "reset clears the reward log")
	ok(ta.state() == Tutorial.new().state(), "reset state equals a fresh tutorial")
	ok(not ta.check_step("throttle", {}) and ta.check({"throttle": 1.0, "speed_kn": 5.0}),
		"reset keeps the checks working")
	ta.poll({"throttle": 0.8, "speed_kn": 3.0})
	ok(ta.rewards_claimed().size() == 1, "replayed mission grants step 1 reward again once")
	var re: Dictionary = ta.poll({"throttle": 0.8, "speed_kn": 3.0})
	ok(re.get("rewards", []).is_empty(), "replayed mission grants it only once")

	# apply_reward: the orchestrator's half
	var p: Dictionary = {"gold": 60.0, "renown": 3, "rations": 10.0, "water": 10.0}
	var rw: Dictionary = {"gold": 10, "renown": 20, "rations": 4, "water": 4, "junk": 99}
	var applied: Dictionary = Tutorial.apply_reward(p, rw)
	ok(near(float(p["gold"]), 70.0), "apply_reward adds gold")
	ok(int(p["renown"]) == 23, "apply_reward adds renown as int")
	ok(near(float(p["rations"]), 14.0), "apply_reward adds rations")
	ok(near(float(p["water"]), 14.0), "apply_reward adds water")
	ok(not p.has("junk") and not applied.has("junk"), "apply_reward ignores unknown keys")
	ok(applied.size() == 4, "apply_reward reports 4 applied keys")
	ok(rw.size() == 5 and int(rw["junk"]) == 99, "apply_reward does not mutate the reward")
	ok(near(float(p["gold"]), 70.0) == false or int(rw["gold"]) == 10,
		"reward dict keeps its original values")
	var p2: Dictionary = {}
	var ap2: Dictionary = Tutorial.apply_reward(p2, {"gold": "lots", "renown": true})
	ok(ap2.is_empty() and p2.is_empty(), "apply_reward ignores non-numeric rewards")
	var ap3: Dictionary = Tutorial.apply_reward({}, {})
	ok(ap3.is_empty(), "apply_reward on empty dicts is a no-op")
	var p3: Dictionary = {"gold": 5.0}
	Tutorial.apply_reward(p3, {"renown": 7})
	ok(int(p3["renown"]) == 7, "apply_reward creates missing player keys")
	# sum of every step's reward equals the advertised total
	var sum: Dictionary = {}
	for s in Tutorial.new().steps():
		var w: Dictionary = s["reward"]
		for k in w.keys():
			sum[String(k)] = int(sum.get(String(k), 0)) + int(w[k])
	ok(sum == EXPECT_TOTAL, "step rewards sum to the expected total", str(sum))
	# the eight original rewards are untouched; only the two new lessons add to the total
	var rew: Dictionary = {}
	for s in Tutorial.new().steps():
		rew[String(s["id"])] = s["reward"]
	var same: int = 0
	for id in BASE_REWARDS.keys():
		if rew.get(id, {}) == BASE_REWARDS[id]:
			same += 1
	ok(same == BASE_REWARDS.size(), "the eight original rewards are unchanged", "%d/%d" % [same, BASE_REWARDS.size()])
	ok(int((rew.get("escape", {}) as Dictionary).get("renown", 0)) == 10, "the escape lesson pays renown")
	ok(int((rew.get("grapple", {}) as Dictionary).get("gold", 0)) == 15, "the grapple lesson pays gold")


# ---------------------------------------------------------------- robustness

func _test_robustness() -> void:
	var t = Tutorial.new()
	ok(not t.check({"throttle": "0.9", "speed_kn": "4"}), "string numbers are not accepted")
	ok(not t.check({"throttle": true, "speed_kn": true}), "bool is not a number")
	ok(not t.check({"throttle": INF, "speed_kn": INF}), "INF does not pass")
	ok(t.check({"throttle": 1, "speed_kn": 3}), "int numbers are accepted")
	ok(t.meter({}) == 0.0 and t.meter({"throttle": NAN}) == 0.0, "meter handles empty and NaN")
	var res: Dictionary = t.poll({"throttle": 0.8, "speed_kn": 3.0, "extra": {"nested": 1}})
	ok(res.get("advanced", []) == ["throttle"], "poll ignores unknown ctx keys")
	ok(res.has("state") and res.has("rewards") and res.has("done") and res.has("step"),
		"poll result publishes advanced/rewards/done/step/state")
	# meter stays in 0..1 on every step for a range of odd states
	var ctxs: Array = [{}, {"throttle": 9.0, "speed_kn": 99.0}, {"course_on": true, "helm_err_deg": -40.0},
		{"point_of_sail": "running", "speed_kn": 80.0, "dt": 99.0},
		{"chart_open": true, "course_port": "x"}, {"rations": 999.0, "water": 999.0, "crew_living": 99, "crew_open": true},
		{"enemy_id": "e", "enemy_dist_m": 0.0, "engaged": true}, {"shots_fired": 999},
		{"prize_taken": true}]
	var tm = Tutorial.new()
	var in_range: bool = true
	var guard: int = 0
	while not tm.done() and guard < 80:
		guard += 1
		for cx in ctxs:
			var m: float = tm.meter(cx)
			if m < 0.0 or m > 1.0 or is_nan(m):
				in_range = false
		tm.poll(ctxs[mini(guard, ctxs.size() - 1)])
	ok(in_range, "meter stays within 0..1 on every step")


# ---------------------------------------------------------------- screen

func _test_screen() -> void:
	var s = Screen.new()
	ok(s is CanvasLayer, "screen is a CanvasLayer")
	root.add_child(s)
	ok(s.root != null, "screen builds its canvas in _ready")
	ok(not s.is_open() and not s.visible, "screen starts hidden")
	s.root.size = Vector2(1280.0, 720.0)

	# state() works on a screen that was never opened
	var s0 = Screen.new()
	var st0: Dictionary = s0.state()
	ok(bool(st0.get("open", true)) == false, "state() reports closed before open")
	ok(int(st0.get("total", 0)) == TOTAL, "state() defaults total to 8")
	ok(float(st0.get("panel_rect", [0.0, 0.0, 0.0, 0.0])[2]) > 200.0, "layout_for works before _ready")

	# a real mission state
	var t = Tutorial.new()
	drive(t, 2)
	ok(t.index() == 2, "screen fixture: tutorial at step 3")
	var ts: Dictionary = t.state()
	s.open(ts, 0.5)
	ok(s.is_open() and s.visible, "open() shows the screen")
	var ss: Dictionary = s.state()
	ok(int(ss.get("step", 0)) == 3 and int(ss.get("total", 0)) == TOTAL, "state() publishes step/total")
	ok(String(ss.get("id", "")) == "wind_rose", "state() publishes the step id")
	ok(String(ss.get("title", "")) == "Read the wind", "state() publishes the title")
	ok(String(ss.get("text", "")) == String(ts.get("text", "")), "state() publishes the explanation text")
	ok(String(ss.get("target", "")) == String(ts.get("target", "")), "state() publishes the target")
	# the ten-step card is a card, not an arrow: it publishes no rect to point at, so it
	# can never repeat the PUMP / empty-sea mis-point the onboarding overlay used to make
	ok(not ss.has("target_rect") and not ss.has("arrow"),
		"the mission card publishes no target rect and no arrow")
	ok(near(float(ss.get("meter", -1.0)), 0.5), "state() publishes the meter")
	ok(bool(ss.get("done", true)) == false, "state() publishes done")
	var cr: Array = ss.get("close_rect", [0.0, 0.0, 0.0, 0.0])
	ok(float(cr[2]) >= 56.0 and float(cr[3]) >= 56.0, "HIDE touch target is at least 56x56", "%sx%s" % [cr[2], cr[3]])
	var pr: Array = ss.get("panel_rect", [0.0, 0.0, 0.0, 0.0])
	ok(float(pr[0]) >= 0.0 and float(pr[1]) >= 54.0, "card sits below the top bar")
	ok(float(pr[0]) + float(pr[2]) <= 1280.0, "card fits the 1280 wide viewport")
	ok(float(pr[1]) + float(pr[3]) <= 470.0, "card clears the ship panel at 720 high",
		"bottom=%s" % (float(pr[1]) + float(pr[3])))

	# layout: 1280x720
	var L: Dictionary = s.layout_for(Vector2(1280.0, 720.0))
	var P: Rect2 = L["panel"]
	var C: Rect2 = L["close"]
	var Hd: Rect2 = L["header"]
	var Bd: Rect2 = L["body"]
	var Mt: Rect2 = L["meter"]
	ok(P.size.x <= 460.0 and P.size.x >= 300.0, "card is 300..460 wide on desktop", "w=%s" % P.size.x)
	ok(P.position.x >= 16.0 and P.position.y >= 54.0 and P.end.x <= 1280.0 and P.end.y <= 720.0,
		"card stays inside 1280x720")
	ok(C.position.x >= P.position.x and C.position.y >= P.position.y and C.end.x <= P.end.x and C.end.y <= P.end.y,
		"HIDE button sits inside the card")
	ok(Hd.end.x <= C.position.x, "header text does not run under HIDE")
	ok(Bd.position.y >= C.end.y - 6.0, "body starts below the HIDE button")
	ok(Bd.size.x >= 250.0, "body column is at least 250 wide")
	ok(Mt.size.x == Bd.size.x and Mt.size.y >= 10.0, "meter spans the body column")
	ok(int(L["lines"]) >= 1 and int(L["lines"]) <= 3, "explanation wraps to 1..3 lines", "lines=%d" % int(L["lines"]))

	# layout: phone 700x500 — the card must not cover the bottom-left ship panel
	var L2: Dictionary = s.layout_for(Vector2(700.0, 500.0))
	var P2: Rect2 = L2["panel"]
	var C2: Rect2 = L2["close"]
	ok(P2.end.x <= 700.0 and P2.position.y >= 54.0, "700x500 card stays in the viewport")
	ok(P2.end.y <= 250.0, "700x500 card clears the ship panel (top at y=250)", "bottom=%s" % P2.end.y)
	ok(C2.size.x >= 56.0 and C2.size.y >= 56.0, "700x500 HIDE target >= 56x56")
	ok(C2.end.x <= P2.end.x and C2.end.y <= P2.end.y, "700x500 HIDE inside the card")
	ok((L2["header"] as Rect2).end.x <= C2.position.x, "700x500 header clears HIDE")
	ok(int(L2["lines"]) <= 3, "700x500 explanation is capped at 3 lines")

	# layout: portrait phone 420x700 and narrow 300x500
	var L3: Dictionary = s.layout_for(Vector2(420.0, 700.0))
	var P3: Rect2 = L3["panel"]
	ok(P3.end.x <= 420.0 and P3.position.x >= 0.0, "420 wide: card inside the viewport")
	ok(P3.size.x <= 420.0 - 32.0 + 0.01, "420 wide: 16 px margins respected", "w=%s" % P3.size.x)
	ok((L3["close"] as Rect2).end.x <= P3.end.x, "420 wide: HIDE inside the card")
	ok((L3["header"] as Rect2).end.x <= (L3["close"] as Rect2).position.x, "420 wide: header clears HIDE")
	var L4: Dictionary = s.layout_for(Vector2(300.0, 500.0))
	var P4: Rect2 = L4["panel"]
	ok(P4.size.x >= 220.0 and P4.end.x <= 300.0, "300 wide: card keeps a readable minimum width")

	# typography: nothing below 13 px
	var fs: Dictionary = s.font_sizes()
	var min_fs: int = 999
	for k in fs.keys():
		min_fs = mini(min_fs, int(fs[k]))
	ok(min_fs >= 13, "every font size is at least 13 px", "min=%d" % min_fs)
	ok(int(fs.get("body", 0)) >= 15, "explanation body is at least 15 px")
	ok(int(fs.get("title", 0)) >= 20, "step title is at least 20 px")

	# reward chip text
	ok(Screen.reward_text({"gold": 10}) == "+10 GOLD", "reward_text formats gold")
	ok(Screen.reward_text({"gold": 50, "renown": 20}) == "+50 GOLD +20 RENOWN", "reward_text formats two keys")
	ok(Screen.reward_text({}) == "" and Screen.reward_text(null) == "", "reward_text empty for none")
	ok(Screen.reward_text({"junk": 5, "gold": 0}) == "", "reward_text skips unknown and zero rewards")

	# sync follows the mission without advancing it
	var before: int = t.index()
	s.sync(t, {"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 0.5})
	ok(t.index() == before, "sync() never advances the mission")
	ok(int(s.state().get("step", 0)) == 3, "sync() redraws the current step")
	ok(near(float(s.state().get("meter", -1.0)), 0.0), "sync() shows the live meter from the mission")
	for i in 6:
		t.poll({"point_of_sail": "beam_reach", "speed_kn": 3.0, "dt": 0.5})
	ok(t.index() == 3, "fixture: tutorial advanced to step 4")
	s.sync(t, {"point_of_sail": "beam_reach", "speed_kn": 3.0})
	var s4: Dictionary = s.state()
	ok(int(s4.get("step", 0)) == 4 and String(s4.get("id", "")) == "chart_course",
		"sync() follows an advanced step")

	# refresh while hidden must not reopen the card
	s.close()
	ok(not s.is_open() and not s.visible, "close() hides the card")
	s.refresh(t.state(), 0.25)
	ok(not s.is_open() and not s.visible, "refresh() does not reopen a closed card")
	ok(near(float(s.state().get("meter", -1.0)), 0.25), "refresh() updates the meter in place")

	# done card
	var t2 = Tutorial.new()
	drive(t2, TOTAL)
	s.open(t2.state(), t2.meter({}))
	var sd: Dictionary = s.state()
	ok(bool(sd.get("done", false)) == true, "done card publishes done")
	ok(String(sd.get("target", "")) == "Mission complete", "done card target")
	ok(near(float(sd.get("meter", 0.0)), 1.0), "done card meter is full")
	ok(int(sd.get("step", 0)) == TOTAL, "done card step is 10 / 10")

	# defensive inputs
	s.open({})
	var se: Dictionary = s.state()
	ok(se.has("text") and String(se.get("text", "x")) == "", "open({}) is safe")
	ok(bool(se.get("ack", true)) == false, "a plain state carries no ack flash")
	s.refresh({}, 5.0)
	ok(near(float(s.state().get("meter", 0.0)), 1.0), "meter is clamped to 0..1")
	# the completed-step flash the game shows for 0.8 s
	s.open({"step": 3, "total": 8, "title": "Read the wind", "text": "x", "target": "y",
		"ack": true, "done": false, "reward": {}}, 1.0)
	ok(bool(s.state().get("ack", false)), "state() publishes the ack flag")
	ok(Screen.header_text(s.state()) == "STEP 3 COMPLETE", "ack header names the finished step",
		Screen.header_text(s.state()))
	ok(Screen.header_text({"step": 3, "total": 8}) == "TUTORIAL 3 / 8", "no ack header is the step counter")
	ok(Screen.header_text({"done": true}) == "TUTORIAL COMPLETE", "done header")
	ok(Screen.header_text({}) == "TUTORIAL 1 / 10", "header_text is safe on an empty state")
	root.remove_child(s)


# ---------------------------------------------------------------- card text vs check
# HIGH 3: the card has to say what the check wants. Step 6 used to promise "BOARD or your
# guns" while `engaged` could only ever come from a duel, and the sea guns could not open
# one; the card now names the button that really opens the fight (ENGAGE inside 400 m) and
# step 8 asks for a decided deck fight, which is what its check reads.

func _test_card_text_matches_check() -> void:
	var steps: Array = Tutorial.new().steps()
	var e6: Dictionary = steps[5]
	var txt6: String = String(e6["text"])
	var tgt6: String = String(e6["target"])
	ok(txt6.find("ENGAGE") != -1, "step 6 card names ENGAGE, the label under 400 m")
	ok(txt6.find("400") != -1, "step 6 card names the 400 m the check uses")
	ok(txt6.find("70") == -1, "step 6 card no longer speaks the dead 70 m grapple range")
	ok(txt6.to_lower().find("side view") != -1, "step 6 card says the fight moves to the side view")
	ok(txt6.to_lower().find("your guns") == -1, "step 6 card no longer promises the guns as the engagement")
	ok(txt6.to_lower().find("port") == -1 and txt6.find("STBD") == -1,
		"step 6 card does not send the player to the removed sea guns")
	ok(tgt6.to_lower().find("auto-helm") != -1, "step 6 target names the AUTO-HELM hand-off")
	ok(tgt6.find("400") != -1, "step 6 target names the 400 m range")
	ok(txt6.to_lower().find("auto-helm") != -1, "step 6 text names the AUTO-HELM hand-off")
	ok(txt6.to_lower().find("faster") != -1, "step 6 tells the player she is the slower hull")
	var e7: Dictionary = steps[6]
	ok(String(e7["text"]).to_lower().find("fire") != -1,
		"step 7 card names FIRE, the control the broadside check reads")
	ok(String(e7["text"]).to_lower().find("port") == -1 and String(e7["text"]).find("STBD") == -1,
		"step 7 card does not mention PORT/STBD, which no longer fire")
	var e10: Dictionary = steps[9]
	ok(String(e10["text"]).to_lower().find("repulsed") != -1, "step 10 card says a repulsed board takes nothing")
	ok(String(e10["text"]).to_lower().find("win") != -1, "step 10 card asks for a won deck fight")
	ok(String(e10["text"]).find("TAKE") != -1, "step 10 card names the TAKE control")
	ok(String(e10["target"]).to_lower().find("win") != -1, "step 10 target asks for the win, not the grapple")
	# the check agrees with the text: a grapple under way is progress, a win is the pass
	var t = Tutorial.new()
	drive(t, 9)
	ok(not t.check({"boarding": true}), "text/check agree: a grapple in progress is not the win")
	ok(t.check({"boarding_won": true}), "text/check agree: the won deck fight is the win")
	ok(near(t.meter({"boarding": true}), 0.6), "text/check agree: the grapple shows as progress, not done")
	# no tap, no timer, no Next button can move the mission (the card is read-only)
	var src: String = FileAccess.get_file_as_string("res://scripts/ui/tutorial_screen.gd")
	ok(src.find("pressed.connect(close)") != -1, "the card's only control is HIDE")
	ok(src.find("func advance") == -1 and src.find("func next_step") == -1, "the card has no advance control at all")


# ---------------------------------------------------------------- the combat rules
# The player cannot discover the combat rules alone, so each rule is a lesson of its own,
# stated when it becomes relevant, and each is paired with a check that only passes on
# real ctx. These assertions pin text to check, rule by rule, and fail if a card drifts
# back to the removed sea guns (PORT / STBD), to the dead 70 m grapple, or to a rule
# whose escape hatch has no check behind it.

func count_of(hay: String, needle: String) -> int:
	var n: int = 0
	var at: int = hay.find(needle)
	while at != -1:
		n += 1
		at = hay.find(needle, at + needle.length())
	return n


func _test_combat_rules_taught() -> void:
	var steps: Array = Tutorial.new().steps()
	var ids: Array = []
	var txt: Array = []
	var tgt: Array = []
	for s in steps:
		ids.append(String(s["id"]))
		txt.append(String(s["text"]))
		tgt.append(String(s["target"]))
	var i_eng: int = ids.find("engage")
	var i_shots: int = ids.find("broadside")
	var i_esc: int = ids.find("escape")
	var i_gra: int = ids.find("grapple")
	var i_pri: int = ids.find("prize")

	# --- the rules arrive in the order they become relevant
	ok(i_eng == 5 and i_shots == 6 and i_esc == 7 and i_gra == 8 and i_pri == 9,
		"the combat rules are taught in the order they matter", str(ids))
	ok(i_esc < i_gra and i_gra < i_pri, "break off is taught before the grapple and the prize")
	ok(i_eng < i_shots, "ENGAGE (under 400 m) is taught before the shots")

	# --- (a) approach + ENGAGE under 400 m, (g) the merchant stays neutral until struck
	ok(txt[i_eng].find("merchant") != -1, "step 6 says the target is a merchant")
	ok(txt[i_eng].to_lower().find("neutral") != -1, "step 6 says a merchant stays neutral until struck")
	ok(txt[i_eng].find("ENGAGE") != -1 and tgt[i_eng].find("ENGAGE") != -1,
		"step 6 names ENGAGE in both the body and the target")
	ok(tgt[i_eng].find("400") != -1, "step 6 target carries the 400 m ENGAGE range")
	ok(Tutorial.ENGAGE_RANGE_M == 400.0, "ENGAGE_RANGE_M is the 400 m the card names")

	# --- (c) FIRE / CHAIN / GRAPE and what each one is for
	ok(txt[i_shots].find("FIRE") != -1 and txt[i_shots].find("CHAIN") != -1
		and txt[i_shots].find("GRAPE") != -1, "step 7 names all three shot types")
	ok(txt[i_shots].to_lower().find("hull") != -1, "step 7 says FIRE hulls her")
	ok(txt[i_shots].to_lower().find("sail") != -1, "step 7 says CHAIN cuts her sails")
	ok(txt[i_shots].to_lower().find("deck") != -1, "step 7 says GRAPE sweeps her deck")
	ok(txt[i_shots].to_lower().find("one screen") != -1,
		"step 7 places all three inside the one battle screen")
	ok(tgt[i_shots].find("FIRE") != -1, "step 7 target is the FIRE press the check counts")

	# --- (d) BREAK OFF costs 12 s, (e) 3 s telegraph, (f) outgunned and running is allowed
	ok(txt[i_esc].find("3 s") != -1, "step 8 carries the 3 s telegraph")
	ok(txt[i_esc].to_lower().find("bears down") != -1, "step 8 says the hostile bears down")
	ok(txt[i_esc].find("RUN") != -1, "step 8 says running is allowed (RUN)")
	ok(txt[i_esc].to_lower().find("outgunned") != -1, "step 8 carries the outgunned warning")
	ok(txt[i_esc].find("BREAK OFF") != -1, "step 8 names BREAK OFF")
	ok(txt[i_esc].find("12 s") != -1, "step 8 says BREAK OFF costs 12 s of reload")
	ok(tgt[i_esc].find("BREAK OFF") != -1, "step 8 target is the BREAK OFF press")
	ok(tgt[i_esc].find("180") != -1 and tgt[i_esc].find("260") != -1,
		"step 8 target names the 180-260 m separation BREAK OFF leaves")
	ok(Tutorial.BREAK_MIN_M <= 180.0 and Tutorial.BREAK_MAX_M >= 260.0,
		"the escape check brackets the 180..260 m BREAK OFF separation")

	# --- (b) GRAPPLE under 25 m
	ok(txt[i_gra].find("GRAPPLE") != -1, "step 9 names GRAPPLE")
	ok(txt[i_gra].find("25 m") != -1, "step 9 names the 25 m grapple range")
	ok(tgt[i_gra].find("GRAPPLE") != -1 and tgt[i_gra].find("25") != -1,
		"step 9 target is a grapple inside 25 m")
	ok(txt[i_gra].to_lower().find("deck fight") != -1, "step 9 says a grapple starts a deck fight")
	ok(Tutorial.GRAPPLE_RANGE_M == 25.0, "GRAPPLE_RANGE_M is the 25 m the card names")
	ok(txt[i_pri].find("TAKE") != -1, "step 10 names TAKE")

	# --- no combat card may contradict the battle screen
	var combat_idx: Array = [i_eng, i_shots, i_esc, i_gra, i_pri]
	for i in combat_idx:
		var card: String = String(txt[i])
		ok(card.to_lower().find("port") == -1 and card.find("STBD") == -1,
			"step %d card does not send the player to PORT/STBD" % (i + 1))
		ok(card.to_lower().find("next sail") == -1,
			"step %d card has no leftover about another sail" % (i + 1))
		ok(card.find("BOARD reads") == -1, "step %d card has no stale 'BOARD reads' text" % (i + 1))
	# CHAIN is only ever taught inside the battle screen, never as the sea button
	ok(count_of(String(txt[i_shots]), "CHAIN") >= 1, "CHAIN is taught in the battle-screen step")
	var chain_elsewhere: int = 0
	for i in txt.size():
		if i != i_shots and String(txt[i]).find("CHAIN") != -1:
			chain_elsewhere += 1
	ok(chain_elsewhere == 0, "no other step mentions CHAIN", str(chain_elsewhere))

	# --- every rule's step only advances on the ctx that proves it
	var prover: Dictionary = {
		"engage": {"enemy_id": "m", "enemy_dist_m": 300.0, "boarding": true},
		"broadside": {"shots_fired": 1},
		"escape": {"enemy_id": "m", "enemy_dist_m": 220.0, "engaged": false, "reload_s": 12.0, "shots_fired": 1},
		"grapple": {"enemy_id": "m", "enemy_dist_m": 20.0, "boarding": true},
		"prize": {"boarding_won": true},
	}
	for id in ["engage", "broadside", "escape", "grapple", "prize"]:
		var tt = Tutorial.new()
		drive(tt, IDS.find(String(id)))
		ok(String(tt.current().get("id", "")) == String(id), "reached the '%s' lesson" % String(id))
		ok(not tt.check({}), "'%s' never advances on an empty ctx" % String(id))
		ok(tt.check(prover[id]), "'%s' advances on the ctx that proves it" % String(id))
	# and the escape step refuses a ctx that only looks like an escape
	var te = Tutorial.new()
	drive(te, 7)
	ok(not te.check({"enemy_id": "m", "enemy_dist_m": 220.0, "engaged": true, "reload_s": 12.0, "shots_fired": 1}),
		"escape refuses a fight that is still open")
	ok(not te.check({"enemy_id": "m", "enemy_dist_m": 220.0, "engaged": false, "shots_fired": 0}),
		"escape refuses a separation this fight never earned")

	# --- every combat card fits the three-line card at 1280x720
	var scr = Screen.new()
	for i in combat_idx:
		scr.open({"step": i + 1, "total": TOTAL, "title": String(steps[i]["title"]),
			"text": txt[i], "target": tgt[i], "reward": {}, "done": false}, 0.5)
		var L: Dictionary = scr.layout_for(Vector2(1280.0, 720.0))
		ok(int(L["lines"]) <= 3, "step %d card text wraps to at most 3 lines" % (i + 1),
			"lines=%d" % int(L["lines"]))

	# --- the module has a check branch for every id it teaches
	var src: String = FileAccess.get_file_as_string("res://scripts/quest/tutorial.gd")
	for id in IDS:
		ok(count_of(src, "\"%s\":" % String(id)) >= 2,
			"tutorial.gd checks and meters '%s'" % String(id))
	ok(src.find("func _check_never") == -1 and src.find("func skip") == -1,
		"no bypass function exists in the mission module")


# ---------------------------------------------------------------- step guards
# One near-miss ctx per lesson: each looks like the step it names but is missing the one
# event the check proves. Every one must fail, both on a fresh mission and after the
# step's latches are set — this is the guard that keeps a proxy (a flag that is already
# true, a full store count, an open chart) from ever closing a lesson again.

func _test_step_guards() -> void:
	var near_miss: Dictionary = {
		"throttle": {"throttle": 1.0},
		"helm_course": {"course_on": true},
		"wind_rose": {"point_of_sail": "broad_reach", "speed_kn": 3.0},
		"chart_course": {"chart_open": true, "course_port": "port_tortuga"},
		"provisions": {"crew_open": true, "rations": 10.0, "water": 10.0, "crew_living": 3},
		"engage": {"enemy_id": "m", "enemy_dist_m": 200.0, "engaged": true},
		"broadside": {"shots_fired": 0},
		"escape": {"enemy_id": "m", "enemy_dist_m": 220.0, "engaged": true, "shots_fired": 1},
		"grapple": {"enemy_id": "m", "enemy_dist_m": 20.0, "engaged": true},
		"prize": {"boarding": true},
	}
	var t = Tutorial.new()
	for id in IDS:
		ok(not t.check_step(String(id), {}), "guard: '%s' refuses an empty ctx" % String(id))
		ok(not t.check_step(String(id), near_miss[String(id)] as Dictionary),
			"guard: '%s' refuses a ctx without the act it teaches" % String(id))
	# the same near-misses once the latches exist: an open panel and a full store count
	# still do not close provisions, and an open chart with a course still is not arrival
	var tg = Tutorial.new()
	drive(tg, 4)
	tg.poll({"crew_open": true, "rations": 10.0, "water": 10.0, "crew_living": 3, "cargo_used": 1})
	ok(not tg.check_step("provisions", {"crew_open": true, "rations": 10.0, "water": 10.0,
		"crew_living": 3, "cargo_used": 1}),
		"guard: provisions after the panel opened and the stores stayed put")
	var tc = Tutorial.new()
	drive(tc, 3)
	tc.poll({"chart_open": true})
	ok(not tc.check_step("chart_course", {"chart_open": true, "course_port": "port_tortuga"}),
		"guard: chart_course after the chart was opened and a course set")


# ---------------------------------------------------------------- main wiring
# The four fixes that live in scripts/main.gd: the lesson hull the step-6 chase needs,
# the boarding result the step-8 check reads, the replay that must spawn it again, and
# the two things a player had no way to see (in irons, the AUTO-HELM fight).

var main = null
var game = null


func _boot_main() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.set_physics_process(false)
	game = root.get_node_or_null("Game")


func _living_tutorial_foes() -> Array:
	var out: Array = []
	for e in main.enemies:
		var d: Dictionary = e
		if bool(d.get("tutorial_foe", false)) and not bool(d.get("dead", false)):
			out.append(d)
	return out


## Advances world_time and polls the mission against the live state (the real path).
func _live_tick(dt: float) -> void:
	main.world_time += dt
	main._tutorial_step(dt)


func _test_main_wiring() -> void:
	await _boot_main()
	ok(main != null and main._tut != null, "wiring: the scene and the mission boot")
	var hull_speed: float = float(main.shipdef.get("speed", 5.0))
	var foes: Array = _living_tutorial_foes()
	ok(foes.size() == 1, "wiring: exactly one lesson hull at boot", "%d" % foes.size())
	# HIGH 2 — the foe has to be catchable: slower than the player's own hull
	if foes.size() > 0:
		var foe: Dictionary = foes[0]
		ok(float(foe.get("speed", 0.0)) < hull_speed,
			"wiring: the lesson hull is slower than the player's hull",
			"%.2f < %.2f m/s" % [float(foe.get("speed", 0.0)), hull_speed])
		ok(float(foe.get("speed", 0.0)) <= 1.6,
			"wiring: she holds course at a speed the player can reach", "%.2f m/s" % float(foe.get("speed", 0.0)))
		ok((foe.sim.crew_alive() as Array).size() < (main.sim.crew_alive() as Array).size(),
			"wiring: the lesson hull carries fewer hands than the player",
			"%d vs %d" % [(foe.sim.crew_alive() as Array).size(), (main.sim.crew_alive() as Array).size()])
		ok(float(foe.sim.ship.get("hull", 99.0)) <= 45.0, "wiring: she is a weak hull",
			"%.0f" % float(foe.sim.ship.get("hull", 99.0)))
	# HIGH 1 — the ctx the check reads carries the boarding result
	var c0: Dictionary = main._tutorial_ctx(0.1)
	ok(c0.has("boarding_won"), "wiring: the live ctx publishes boarding_won")
	ok(typeof(c0.get("boarding_won", null)) == TYPE_BOOL, "wiring: boarding_won is a bool")
	ok(bool(c0.get("boarding_won", true)) == false, "wiring: no deck fight won at boot")
	# the deck is carried inside the side-view duel now (there is no sea-side boarding),
	# so both outcomes are driven through duel.boarding_round + main._watch_duel —
	# which is exactly what the frame loop calls while the action is open.
	var foe0 = _living_tutorial_foes()[0] if _living_tutorial_foes().size() > 0 else null
	ok(foe0 != null, "wiring: there is a lesson hull to grapple")
	if foe0 != null:
		# While the tutorial card is up the lesson hull is SCENERY by design (she is not
		# a fight before the engage step), so _open_duel() refuses her. Dismiss the card
		# first — the same thing the player does — and the probe becomes deterministic.
		if main.tutorial_screen != null and main.tutorial_screen.is_open():
			main.tutorial_screen.close()
		main.sim.ship.pos = (foe0.sim.ship.pos as Vector2) + Vector2(20.0, 0.0)
		main._open_duel(foe0)
		ok(main.duel != null, "wiring: ENGAGE opens the side-view duel")
		ok(float(main.duel.state().get("range", 0.0)) <= 25.0 + 0.001,
			"wiring: a 20 m ENGAGE arrives at point-blank range",
			"%.1f m" % float(main.duel.state().get("range", 0.0)))
		var g: Dictionary = main.duel.grapple()
		ok(bool(g.get("ok", false)) and main.duel.grappled(), "wiring: the grapple locks the hulls")
		# an empty deck cannot carry anything: nothing latches
		var crew_bak: Array = main.sim.ship["crew"]
		main.sim.ship["crew"] = []
		main.duel.boarding_round(0.25)
		main._watch_duel(main.duel.state())
		ok(not main._tut_boarding_won, "wiring: a repulsed board does not set boarding_won")
		ok(not bool(main._tutorial_ctx(0.1).get("boarding_won", true)), "wiring: the ctx still reads false after a repulse")
		# a carried deck does
		main.sim.ship["crew"] = crew_bak
		(foe0.sim.ship as Dictionary)["crew"] = []
		var carried: Dictionary = main.duel.boarding_round(0.25)
		main._watch_duel(main.duel.state())
		ok(String(carried.get("winner", "")) == "me" or main._tut_boarding_won,
			"wiring: the duel carries the deck against an empty one", String(carried.get("winner", "")))
		ok(main._tut_boarding_won, "wiring: a won deck fight sets boarding_won")
		main.duel = null
		if main.combat != null:
			main.combat.close()
		# the rest of this suite reads the chase from ~300 m (the tip test needs her
		# outside 120 m), so put the ship back where the engage test left her
		main.sim.ship.pos = (foe0.sim.ship.pos as Vector2) + Vector2(300.0, 0.0)
	ok(bool(main._tutorial_ctx(0.1).get("boarding_won", false)), "wiring: the ctx publishes the won boarding")
	# and that same ctx is what closes step 8 in the mission module
	var t8 = Tutorial.new()
	drive(t8, 9)
	ok(t8.poll(main._tutorial_ctx(0.1)).get("advanced", []) == ["prize"],
		"wiring: the live ctx closes the prize step once the boarding is won")
	# a fresh lesson: the deck fight above was a probe, not this session's boarding
	main._tut_boarding_won = false

	# MEDIUM (b) — the pass frame holds the COMPLETED step for 0.8 s
	game.player["course_on"] = false
	main._tut_ack_i = -1
	main._tut_card_step = 1
	main.sim.ship["sail_open"] = 1.0
	main.sim.ship["speed"] = 3.0
	main.tutorial_screen.open(main._tut.state(), 0.0)
	# The lesson pays for a HAND on the controls: the autopilot's own canvas and way
	# close nothing (W6). Drive the real throttle path, then tick the mission.
	main.hud.joy_vec = Vector2(0.0, -1.0)
	main._drive_player(0.05)
	main.hud.joy_vec = Vector2.ZERO
	_live_tick(0.05)
	ok(main._tut.index() == 1, "wiring: a live sailing state advances step 1", "index=%d" % main._tut.index())
	var ack_st: Dictionary = main.tutorial_screen.state()
	ok(bool(ack_st.get("ack", false)), "wiring: the pass frame shows an acknowledged card")
	ok(int(ack_st.get("step", 0)) == 1, "wiring: the acknowledged card holds the step just completed",
		"step=%d" % int(ack_st.get("step", 0)))
	ok(Screen.header_text(ack_st) == "STEP 1 COMPLETE", "wiring: the card names the earned step",
		Screen.header_text(ack_st))
	ok(near(float(ack_st.get("meter", 0.0)), 1.0), "wiring: the acknowledged card shows a full meter")
	_live_tick(0.3)
	ok(bool(main.tutorial_screen.state().get("ack", false)), "wiring: the flash is still up at 0.3 s")
	_live_tick(0.6)
	var next_st: Dictionary = main.tutorial_screen.state()
	ok(not bool(next_st.get("ack", false)), "wiring: the flash expires after 0.8 s")
	ok(int(next_st.get("step", 0)) == 2, "wiring: the next step opens after the flash",
		"step=%d" % int(next_st.get("step", 0)))

	# MEDIUM (a) — the step-6 card and the on-screen tip name the AUTO-HELM hand-off
	var e6: Dictionary = Tutorial.new().steps()[5]
	ok(String(e6["target"]).to_lower().find("auto-helm") != -1, "wiring: the step-6 target names AUTO-HELM",
		String(e6["target"]))
	ok(String(e6["text"]).to_lower().find("auto-helm") != -1, "wiring: the step-6 card says to let the helm go")
	# drive 2..5 through the real loop so the tip is read on the real step 6
	# Step 2 needs a course the player TRIMMED (AUTO-HELM alone is not an act) and
	# step 3 a hand on the helm while she is on a fast point of sail (W6).
	game.player["course_on"] = true
	game.player["course"] = float(main.sim.ship.heading)
	main._course_nudge(0.0)
	_live_tick(0.1)
	game.player["point_of_sail"] = "broad_reach"
	for i in 12:
		main._course_nudge(0.0)
		game.player["point_of_sail"] = "broad_reach"
		_live_tick(0.5)
	ok(main._tut.index() == 3, "wiring: steps 1-3 pass against live state", "index=%d" % main._tut.index())
	# BUG 3 — the chart step only closes on REAL arrival. main.hud_state() publishes that
	# signal from main._near_port as "at_port" / "port_name"; main._tutorial_ctx() does NOT
	# publish it yet (REQUIRED WIRING, see the report), so this test proves both halves:
	# the mission refuses the live ctx as it stands, and closes the step the moment that
	# same harbour fact is present in the ctx.
	main.chart.show_chart()
	_live_tick(0.1)
	main.chart.hide_chart()
	main.course.set_target(main.ports[0]["pos"])
	var live4: Dictionary = main._tutorial_ctx(0.1)
	ok(live4.has("chart_open") and bool(live4.get("chart_open", true)) == false,
		"wiring: the live ctx carries the chart state")
	var refused: Dictionary = main._tut.poll(live4)
	ok(refused.get("advanced", []).is_empty() and main._tut.index() == 3,
		"wiring: a plotted course alone never closes the chart step (live ctx, no arrival)",
		"index=%d" % main._tut.index())
	var arrived: Dictionary = main._tutorial_ctx(0.1)
	arrived["at_port"] = true
	arrived["arrived_port"] = String(main._course_port_id())
	var closed4: Dictionary = main._tut.poll(arrived)
	ok(closed4.get("advanced", []) == ["chart_course"] and main._tut.index() == 4,
		"wiring: real arrival in the plotted harbour closes the chart step",
		str(closed4.get("advanced", [])))
	# provisions: the panel has to OPEN and a store number has to MOVE. Opening it on
	# healthy stores is the proxy the old check passed; it must not close the step.
	game.player["rations"] = 12.0
	game.player["water"] = 12.0
	main.crew_screen.open(game.player.get("crew", []), main.sim.ship, main._crew_state())
	_live_tick(0.1)
	ok(main._tut.index() == 4 and not main._tut.check(main._tutorial_ctx(0.1)),
		"wiring: an open crew screen on full stores does not close the provisions step",
		"index=%d" % main._tut.index())
	game.player["rations"] = 13.0
	_live_tick(0.1)
	main.crew_screen.close()
	ok(main._tut.index() == 5, "wiring: a store count that really moved closes the step",
		"index=%d" % main._tut.index())
	game.player["course_on"] = true
	game.player["point_of_sail"] = "broad_reach"
	main._update_tip()
	ok(String(main._tip).find("AUTO-HELM") != -1, "wiring: a lashed helm on step 6 raises the tip",
		main._tip)
	ok(main._tip.length() <= 52, "wiring: the tip fits the 440 px chip at 14 px", "%d chars" % main._tip.length())
	ok(String(main.hud_state().get("tip", "")).find("AUTO-HELM") != -1, "wiring: hud_state publishes the tip")
	game.player["course_on"] = false
	main._update_tip()
	ok(main._tip == "", "wiring: the tip clears once the helm is freed")

	# MEDIUM (a) — in irons now says why
	game.player["point_of_sail"] = "in_irons"
	main._update_tip()
	ok(String(main._tip).find("IN IRONS") != -1, "wiring: in irons raises a prompt", main._tip)
	ok(String(main.hud_state().get("tip", "")).find("IN IRONS") != -1, "wiring: hud_state carries the irons prompt")
	var msrc: String = FileAccess.get_file_as_string("res://scripts/main.gd")
	ok(msrc.find("In irons — the wind is dead ahead") != -1, "wiring: in irons writes a log line")
	ok(msrc.find("IRONS_LOG_GAP") != -1, "wiring: the irons log line is rate-limited")
	ok(msrc.find("In irons — the wind is dead ahead") != -1, "wiring: the irons message is in main.gd")

	# MEDIUM 5 — REPLAY TUTORIAL re-arms the whole lesson, foe included
	main.clear_onboarded()
	ok(main._tut.index() == 0 and not main._tut.done(), "wiring: replay puts the mission back on step 1")
	ok(main._tut_foe_spawned, "wiring: replay re-arms the lesson-hull flag")
	ok(not main._tut_prize and not main._tut_boarding_won, "wiring: replay clears the prize latches")
	var fresh: Array = _living_tutorial_foes()
	ok(fresh.size() == 1, "wiring: replay leaves exactly one lesson hull", "%d" % fresh.size())
	if fresh.size() > 0:
		var f2: Dictionary = fresh[0]
		var d2: float = main.sim.ship.pos.distance_to(f2.sim.ship.pos)
		ok(d2 > 290.0 and d2 < 430.0, "wiring: the replayed lesson hull waits ~350 m off", "%.0f m" % d2)
		ok(float(f2.get("speed", 0.0)) < hull_speed, "wiring: the replayed foe is slower than the player too")
		ok(f2 != null and not bool(f2.get("dead", false)), "wiring: the replayed foe is alive")
	ok(main._tut_card_step == -1, "wiring: replay re-opens the card from step 1")
