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
	"engage", "broadside", "prize"]
const TOTAL := 8
const EXPECT_TOTAL := {"gold": 120, "renown": 30, "rations": 6, "water": 4}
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
			"provisions":
				ctx["crew_open"] = true
				ctx["rations"] = 10.0
				ctx["water"] = 10.0
				ctx["crew_living"] = 3
			"engage":
				ctx["enemy_id"] = "merchant_1"
				ctx["enemy_dist_m"] = 300.0
				ctx["engaged"] = true
				if not ctx.has("shots_fired"):
					ctx["shots_fired"] = 0
			"broadside":
				ctx["shots_fired"] = int(ctx.get("shots_fired", 0)) + 1
			"prize":
				ctx["prize_taken"] = true
			_:
				break
		var res: Dictionary = t.poll(ctx)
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
	_test_full_run()
	_test_rewards_and_replay()
	_test_robustness()
	_test_screen()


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
	ok(t.total() == TOTAL, "total() is 8", "total=%d" % t.total())
	var steps: Array = t.steps()
	ok(steps.size() == TOTAL, "steps() returns 8 definitions")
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
	ok(int(st.get("total", 0)) == TOTAL, "state total is 8")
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
		"boarding": false, "prize_taken": false, "struck": false, "dt": 0.0}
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

	# ---- step 4: chart + set course to a port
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
	ok(r4c.get("advanced", []) == ["chart_course"], "chart: course to a port after opening passes")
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

	# ---- step 6: approach < 400 m and engage
	var t6 = Tutorial.new()
	drive(t6, 5)
	ok(not t6.check({"enemy_id": "", "enemy_dist_m": 100.0, "engaged": true}), "engage: no enemy fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 400.0, "engaged": true}), "engage: 400 m fails (strict)")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 450.0, "engaged": true}), "engage: 450 m fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 300.0, "engaged": false}), "engage: not engaged fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 300.0}), "engage: missing engaged flag fails")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": -1.0, "engaged": true}), "engage: -1 m fails")
	ok(t6.check({"enemy_id": "m1", "enemy_dist_m": 399.9, "engaged": true}), "engage: 399.9 m engaged passes")
	ok(t6.check({"enemy_id": "m1", "enemy_dist_m": 80.0, "engaged": true}), "engage: 80 m engaged passes")
	ok(not t6.check({"enemy_id": "m1", "enemy_dist_m": 300.0, "engaged": "yes"}),
		"engage: string is not a bool engaged")
	ok(t6.meter({"enemy_id": "m1", "enemy_dist_m": 200.0, "engaged": false}) < 1.0,
		"engage meter below 1 before engaging")
	ok(near(t6.meter({"enemy_id": "m1", "enemy_dist_m": 200.0, "engaged": true}), 1.0),
		"engage meter 1 once engaged in range")
	var r6: Dictionary = t6.poll({"enemy_id": "m1", "enemy_dist_m": 350.0, "engaged": true, "shots_fired": 0})
	ok(r6.get("advanced", []) == ["engage"], "poll advances step 6 when check passes")
	ok(t6.index() == 6, "index is 6 after engage step")

	# ---- step 8: grapple + board or take the prize
	var t8 = Tutorial.new()
	drive(t8, 7)
	ok(not t8.check({}), "prize: empty fails")
	ok(not t8.check({"engaged": true, "enemy_dist_m": 50.0}), "prize: being engaged fails")
	ok(not t8.check({"boarding": 1}), "prize: int is not a bool boarding")
	ok(t8.check({"boarding": true}), "prize: boarding in progress passes")
	ok(t8.check({"prize_taken": true}), "prize: prize taken passes")
	ok(t8.check({"struck": true}), "prize: colours struck passes")
	ok(near(t8.meter({"prize_taken": true}), 1.0), "prize meter 1 when satisfied")
	var r8: Dictionary = t8.poll({"boarding": true})
	ok(r8.get("advanced", []) == ["prize"] and bool(r8.get("done", false)),
		"step 8 completes the mission")
	ok(t8.done() and t8.index() == TOTAL, "done() and index 8 after step 8")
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
	t.poll({"shots_fired": 1})
	ok(t.index() == 7, "broadside: one shot fired advances")

	# shots fired BEFORE engaging do not count
	var t2 = Tutorial.new()
	var ctx: Dictionary = drive(t2, 5)
	ctx["enemy_id"] = "merchant_1"
	ctx["enemy_dist_m"] = 300.0
	ctx["engaged"] = true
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
	drive(t, 8, log)
	ok(t.done(), "full run: done()")
	ok(t.index() == TOTAL, "full run: index 8")
	ok(log["adv"] == IDS, "full run: steps advanced in order", str(log["adv"]))
	ok(log["rewards"] == IDS, "full run: one reward event per step, in order", str(log["rewards"]))
	var st: Dictionary = t.state()
	ok(bool(st.get("done", false)) == true, "full run: state done true")
	ok(int(st.get("step", 0)) == TOTAL and int(st.get("total", 0)) == TOTAL,
		"full run: state step clamps to total 8")
	ok(String(st.get("id", "")) == "complete", "full run: state id complete")
	ok(String(st.get("text", "")).length() > 20, "full run: completion text is published")
	ok(String(st.get("target", "")) == "Mission complete", "full run: completion target")
	ok((st.get("reward", {}) as Dictionary).is_empty(), "full run: no reward on the completion card")
	ok(t.reward_total() == EXPECT_TOTAL, "full run: reward total is 120g/30 renown/6 rations/4 water", str(t.reward_total()))
	var claims: Array = t.rewards_claimed()
	ok(claims.size() == TOTAL, "full run: exactly 8 reward log entries")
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
	drive(ta, 8, la)
	drive(tb, 8, lb)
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
	drive(t2, 8)
	s.open(t2.state(), t2.meter({}))
	var sd: Dictionary = s.state()
	ok(bool(sd.get("done", false)) == true, "done card publishes done")
	ok(String(sd.get("target", "")) == "Mission complete", "done card target")
	ok(near(float(sd.get("meter", 0.0)), 1.0), "done card meter is full")
	ok(int(sd.get("step", 0)) == TOTAL, "done card step is 8 / 8")

	# defensive inputs
	s.open({})
	var se: Dictionary = s.state()
	ok(se.has("text") and String(se.get("text", "x")) == "", "open({}) is safe")
	s.refresh({}, 5.0)
	ok(near(float(s.state().get("meter", 0.0)), 1.0), "meter is clamped to 0..1")
	root.remove_child(s)

	print("")
	print("RESULT tutorial: %d passed, %d failed" % [passes, fails])
	quit(0 if fails == 0 else 1)
