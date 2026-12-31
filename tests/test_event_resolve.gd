extends SceneTree
## event_resolve.gd tests: the full event matrix, determinism of the branch roll,
## the risk-0 guarantee, every cost phrase, refusals and the purse/crew clamps.
## Run: godot --headless --path . --script tests/test_event_resolve.gd

const RegionEvents = preload("res://scripts/events/region_events.gd")
const EventResolve = preload("res://scripts/events/event_resolve.gd")
const MODULE_PATH := "res://scripts/events/event_resolve.gd"
const DELTA_KEYS := ["gold", "rations", "hull", "crew_lost", "cargo_lost", "morale", "heat", "renown"]
const OUTCOMES := ["good", "mixed", "bad", "disaster"]
const KINDS := ["storm", "smuggler", "plague", "wreck", "mutiny", "navy_tip", "merchant_fleet"]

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

func _run() -> void:
	_test_module_rules()
	var events: Array = _all_events()
	_test_roll_integration()
	_test_matrix(events)
	_test_determinism(events)
	_test_risk_zero(events)
	_test_costs()
	_test_refusals(events)
	_test_clamps(events)
	_test_rewards(events)
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

# ---------------------------------------------------------------------------
# fixtures
# ---------------------------------------------------------------------------

func _ctx(seed_value: int) -> Dictionary:
	var crew: Array = []
	for i in 12:
		crew.append({"id": "hand_%02d" % i, "name": "Hand %d" % (i + 1)})
	return {
		"seed": seed_value,
		"crew": crew,
		"gold": 500.0,
		"rations": 40.0,
		"hull_frac": 1.0,
		"sail_frac": 1.0,
		"cargo": {"rum": 3, "sugar": 2, "cotton": 4},
		"morale": 0.7,
		"renown": 12,
		"wanted": 30.0
	}

func _all_events() -> Array:
	var out: Array = []
	var keys: Array = RegionEvents.EVENTS.keys()
	keys.sort()
	for key in keys:
		var ev: Dictionary = RegionEvents.EVENTS[String(key)]
		var options: Array = []
		for opt in ev["options"]:
			options.append({
				"id": String(opt["id"]),
				"label": String(opt["label"]),
				"cost": String(opt["cost"]),
				"risk": float(opt["risk"])
			})
		var applies: Dictionary = ev["applies"]
		out.append({
			"id": String(key),
			"title": String(ev["title"]),
			"text": String(ev["text"]),
			"kind": String(ev["kind"]),
			"options": options,
			"applies": {"danger": float(applies["danger"]), "heat": float(applies["heat"])}
		})
	return out

func _find_event(events: Array, id: String) -> Dictionary:
	for ev in events:
		if String(ev["id"]) == id:
			return ev
	return {}

func _seed_for(ev: Dictionary, option_id: String, wanted: String) -> int:
	for s in range(1, 500):
		var r: Dictionary = EventResolve.resolve(ev, option_id, _ctx(s))
		if bool(r["ok"]) and String(r["outcome"]) == wanted:
			return s
	return -1

func _all_zero(d: Dictionary) -> bool:
	for k in DELTA_KEYS:
		if not d.has(k):
			return false
		if absf(float(d[k])) > 0.0001:
			return false
	return true

func _zero_except(d: Dictionary, keep: Array) -> bool:
	for k in DELTA_KEYS:
		if keep.has(k):
			continue
		if absf(float(d[k])) > 0.0001:
			return false
	return true

func _is_ascii(s: String) -> bool:
	for i in s.length():
		var c: int = s.unicode_at(i)
		if c < 32 or c > 126:
			return false
	return true

# ---------------------------------------------------------------------------
# sections
# ---------------------------------------------------------------------------

func _test_module_rules() -> void:
	var src: String = FileAccess.get_file_as_string(MODULE_PATH)
	ok(src.length() > 0, "module: event_resolve.gd is readable")
	ok(src.begins_with("extends RefCounted"), "module: extends RefCounted")
	ok(not src.contains("\nclass_name ") and not src.begins_with("class_name"), "module: declares no named class")
	var banned: Array = []
	for token in ["print(", "get_node", "get_tree", "randi(", "randomize", "DB.", "Game.", "Bus.", "Save."]:
		if src.contains(token):
			banned.append(token)
	ok(banned.is_empty(), "module: no prints, no scene nodes, no global random, no singletons", str(banned))
	ok(src.count("\n\tfunc ") == src.count("\n\tstatic func "), "module: every function is static",
		"func=%d static=%d" % [src.count("\n\tfunc "), src.count("\n\tstatic func ")])
	ok(src.find("static func resolve(event: Dictionary, option_id: String, ctx: Dictionary) -> Dictionary") >= 0,
		"module: exposes the exact resolve signature")

func _test_roll_integration() -> void:
	var region := {"id": "r_rich", "name": "Dead Water", "danger": 0.85, "wanted": 40.0}
	var ship := {"name": "The Black Wake", "morale": 0.25, "cargo": {"rum": 4}, "rations": 4.0, "wanted": 55.0}
	var events_script = RegionEvents.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261231
	var seen: Dictionary = {}
	var errs: Array = []
	for i in 4000:
		var ev: Dictionary = events_script.roll(rng, region, ship)
		if ev.is_empty():
			continue
		seen[String(ev["id"])] = true
		for opt in ev["options"]:
			var r: Dictionary = EventResolve.resolve(ev, String(opt["id"]), _ctx(20261231))
			if not bool(r["ok"]) or String(r["text"]).strip_edges() == "":
				errs.append(String(ev["id"]) + "/" + String(opt["id"]))
	ok(seen.size() == RegionEvents.EVENTS.size(), "roll integration: every event id in the table appears in 4000 rolls",
		"ids=%d of %d" % [seen.size(), RegionEvents.EVENTS.size()])
	ok(errs.is_empty(), "roll integration: every option of every rolled event resolves", str(errs.slice(0, 4)))

func _test_matrix(events: Array) -> void:
	ok(events.size() == RegionEvents.EVENTS.size() and events.size() >= 12,
		"matrix: the event table carries every event it declares", "count=%d" % events.size())
	var outcomes_seen: Dictionary = {}
	var kinds_seen: Dictionary = {}
	var shape_errs: Array = []
	var text_errs: Array = []
	for ev in events:
		var ev_errs: Array = []
		kinds_seen[String(ev["kind"])] = true
		for opt in ev["options"]:
			var r: Dictionary = EventResolve.resolve(ev, String(opt["id"]), _ctx(4242))
			if not bool(r["ok"]):
				ev_errs.append(String(opt["id"]) + " refused: " + String(r.get("error", "")))
				continue
			var outcome: String = String(r.get("outcome", ""))
			if not OUTCOMES.has(outcome):
				ev_errs.append(String(opt["id"]) + " outcome " + outcome)
			outcomes_seen[outcome] = true
			var text: String = String(r.get("text", ""))
			if text.strip_edges() == "":
				text_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " empty text")
			if text.find("!") >= 0:
				text_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " exclamation mark")
			if not _is_ascii(text):
				text_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " non-ascii text")
			if text.find(String(opt["label"])) < 0:
				text_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " never names the order")
			var d: Dictionary = r.get("deltas", {})
			if d.size() != DELTA_KEYS.size():
				shape_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " key count " + str(d.size()))
			for k in DELTA_KEYS:
				if not d.has(k):
					shape_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " missing " + k)
			if d.has("crew_lost") and typeof(d["crew_lost"]) != TYPE_INT:
				shape_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " crew_lost not int")
			if d.has("cargo_lost") and typeof(d["cargo_lost"]) != TYPE_INT:
				shape_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " cargo_lost not int")
			if String(r.get("error", "")) != "":
				shape_errs.append(String(ev["id"]) + "/" + String(opt["id"]) + " error on success")
		ok(ev_errs.is_empty(), "matrix: %s resolves all %d options" % [String(ev["id"]), ev["options"].size()],
			str(ev_errs))
	ok(shape_errs.is_empty(), "matrix: every result carries the eight delta keys", str(shape_errs.slice(0, 3)))
	ok(text_errs.is_empty(), "matrix: text is ascii, dry and names the order the player gave", str(text_errs.slice(0, 3)))
	ok(outcomes_seen.size() == OUTCOMES.size(), "matrix: all four outcomes appear", str(outcomes_seen.keys()))
	ok(kinds_seen.size() == KINDS.size(), "matrix: all seven kinds are exercised", "kinds=%d" % kinds_seen.size())

func _test_determinism(events: Array) -> void:
	var same: bool = true
	var off: String = ""
	var moved: int = 0
	var seen: Dictionary = {}
	for ev in events:
		for opt in ev["options"]:
			var a: Dictionary = EventResolve.resolve(ev, String(opt["id"]), _ctx(99))
			var b: Dictionary = EventResolve.resolve(ev, String(opt["id"]), _ctx(99))
			if str(a) != str(b):
				same = false
				off = String(ev["id"]) + "/" + String(opt["id"])
			var other: Dictionary = EventResolve.resolve(ev, String(opt["id"]), _ctx(100))
			if String(a["outcome"]) != String(other["outcome"]):
				moved += 1
			seen[String(a["outcome"])] = true
	ok(same, "determinism: the same event, order and seed resolve to the same dictionary", off)
	ok(moved >= 5, "determinism: shifting the seed moves the outcome around", "moved=%d" % moved)
	ok(EventResolve.roll_seed(7, "storm_squall", "reef_sails") == EventResolve.roll_seed(7, "storm_squall", "reef_sails")
		and EventResolve.roll_seed(7, "storm_squall", "reef_sails") != EventResolve.roll_seed(8, "storm_squall", "reef_sails"),
		"determinism: the roll seed is stable and seed-sensitive")
	ok(seen.size() >= 2, "determinism: one seed alone spreads across outcomes", "outcomes=%d" % seen.size())

func _test_risk_zero(events: Array) -> void:
	var zero_options: Array = []
	for ev in events:
		for opt in ev["options"]:
			if float(opt["risk"]) <= 0.0:
				zero_options.append([ev, opt])
	ok(zero_options.size() >= 3, "risk zero: the content carries options priced at no risk", "count=%d" % zero_options.size())
	var wrong: Array = []
	for pair in zero_options:
		for s in 40:
			var r: Dictionary = EventResolve.resolve(pair[0], String(pair[1]["id"]), _ctx(1000 + s))
			var outcome: String = String(r["outcome"])
			if outcome == "bad" or outcome == "disaster":
				wrong.append(String(pair[0]["id"]) + "/" + String(pair[1]["id"]) + "@" + str(s) + "=" + outcome)
	ok(wrong.is_empty(), "risk zero: 40 seeds per option never land on bad or disaster", str(wrong.slice(0, 3)))

func _test_costs() -> void:
	var rich := _ctx(7)
	var d: Dictionary
	d = EventResolve.cost_delta("None", rich)
	ok(d.size() == 8 and _all_zero(d), "cost \"None\" takes nothing at all")
	d = EventResolve.cost_delta("60 gold", rich)
	ok(is_equal_approx(float(d["gold"]), -60.0), "cost \"60 gold\" takes 60 gold", str(d))
	d = EventResolve.cost_delta("gold", rich)
	ok(is_equal_approx(float(d["gold"]), -40.0), "cost \"gold\" is the flat 40 piece share", str(d))
	d = EventResolve.cost_delta("2 crew", rich)
	ok(int(d["crew_lost"]) == 2, "cost \"2 crew\" loses two men", str(d))
	d = EventResolve.cost_delta("one man", rich)
	ok(int(d["crew_lost"]) == 1, "cost \"one man\" loses one man", str(d))
	d = EventResolve.cost_delta("30 rations", rich)
	ok(is_equal_approx(float(d["rations"]), -30.0), "cost \"30 rations\" eats 30 rations", str(d))
	d = EventResolve.cost_delta("1 day", rich)
	ok(is_equal_approx(float(d["rations"]), -1.44), "cost \"1 day\" is 0.12 rations per man", str(d))
	d = EventResolve.cost_delta("powder", rich)
	ok(int(d["cargo_lost"]) == 1, "cost \"powder\" burns one cargo slot", str(d))
	d = EventResolve.cost_delta("powder", {})
	ok(int(d["cargo_lost"]) == 0, "cost \"powder\" costs nothing with an empty hold")
	d = EventResolve.cost_delta("cargo", rich)
	ok(int(d["cargo_lost"]) == 2, "cost \"cargo\" takes half the hold, rounded up", str(d))
	d = EventResolve.cost_delta("cargo", {"cargo": {"a": 1, "b": 2, "c": 3, "d": 4}})
	ok(int(d["cargo_lost"]) == 2, "cost \"cargo\" halves four slots exactly", str(d))
	d = EventResolve.cost_delta("1 sail", rich)
	ok(is_equal_approx(float(d["hull"]), -4.0), "cost \"1 sail\" is 4 hull points of canvas", str(d))
	d = EventResolve.cost_delta("anchors", rich)
	ok(is_equal_approx(float(d["hull"]), -2.0) and _zero_except(d, ["hull"]), "cost \"anchors\" costs hull, not gold", str(d))
	d = EventResolve.cost_delta("rum", rich)
	ok(is_equal_approx(float(d["rations"]), -2.0) and _zero_except(d, ["rations"]), "cost \"rum\" is two rations of drink", str(d))
	d = EventResolve.cost_delta("pitch", rich)
	ok(is_equal_approx(float(d["heat"]), 1.0) and _zero_except(d, ["heat"]), "cost \"pitch\" buys heat, not stores", str(d))
	d = EventResolve.cost_delta("air in your lungs", rich)
	ok(_all_zero(d), "cost \"air in your lungs\" is paid in the branches, not up front")
	d = EventResolve.cost_delta("a barrel of pickled complaints", rich)
	ok(_all_zero(d), "an unknown cost phrase costs nothing and is not fatal")

func _test_refusals(events: Array) -> void:
	var r: Dictionary = EventResolve.resolve({}, "anything", _ctx(1))
	ok(not bool(r["ok"]) and String(r["error"]) != "" and String(r["outcome"]) == "" and String(r["text"]) == "",
		"refusal: an empty event comes back with an error and nothing else", str(r))
	ok(_all_zero(r["deltas"]) and r["deltas"].size() == DELTA_KEYS.size(),
		"refusal: a refused event returns eight zero deltas")
	var no_options := {"id": "empty_handed", "kind": "storm", "options": []}
	r = EventResolve.resolve(no_options, "x", _ctx(1))
	ok(not bool(r["ok"]) and String(r["error"]) != "", "refusal: an event with no options is refused")
	var ev: Dictionary = events[0]
	r = EventResolve.resolve(ev, "no_such_order", _ctx(1))
	ok(not bool(r["ok"]) and String(r["error"]).find("no_such_order") >= 0 and String(r["error"]).find(String(ev["id"])) >= 0,
		"refusal: an unknown order names both the event and the order", String(r["error"]))
	ok(not bool(EventResolve.resolve(ev, "", _ctx(1))["ok"]), "refusal: an empty order id is refused")

func _test_clamps(events: Array) -> void:
	var broke: Array = []
	for ev in events:
		for opt in ev["options"]:
			for s in 4:
				var ctx := _ctx(s)
				ctx["gold"] = 0.0
				var r: Dictionary = EventResolve.resolve(ev, String(opt["id"]), ctx)
				if float(r["deltas"]["gold"]) < 0.0:
					broke.append(String(ev["id"]) + "/" + String(opt["id"]) + "=" + str(r["deltas"]["gold"]))
	ok(broke.is_empty(), "clamp: an empty purse is never pushed into debt", str(broke.slice(0, 3)))

	var thin_purse := _ctx(3)
	thin_purse["gold"] = 10.0
	var bribe: Dictionary = EventResolve.resolve(_find_event(events, "navy_tip_cutter"), "pay_officer", thin_purse)
	ok(is_equal_approx(float(bribe["deltas"]["gold"]), -10.0),
		"clamp: a 100 gold bribe out of a 10 gold purse takes exactly the purse", str(bribe["deltas"]["gold"]))

	var thin: Array = []
	for ev in events:
		for opt in ev["options"]:
			for s in 3:
				var ctx := _ctx(s)
				ctx["crew"] = [{"id": "only_one"}, {"id": "only_two"}]
				var r: Dictionary = EventResolve.resolve(ev, String(opt["id"]), ctx)
				if int(r["deltas"]["crew_lost"]) > 2:
					thin.append(String(ev["id"]) + "/" + String(opt["id"]) + "=" + str(r["deltas"]["crew_lost"]))
	ok(thin.is_empty(), "clamp: no order buries more men than the crew holds", str(thin.slice(0, 3)))

	var naked: Array = []
	for ev in events:
		for opt in ev["options"]:
			var r: Dictionary = EventResolve.resolve(ev, String(opt["id"]), {"seed": 13, "crew": [], "cargo": {}})
			if int(r["deltas"]["crew_lost"]) != 0 or int(r["deltas"]["cargo_lost"]) != 0:
				naked.append(String(ev["id"]) + "/" + String(opt["id"]))
	ok(naked.is_empty(), "clamp: an empty crew and hold lose nothing at all", str(naked.slice(0, 3)))

	var hold: Array = []
	for ev in events:
		for opt in ev["options"]:
			var r: Dictionary = EventResolve.resolve(ev, String(opt["id"]), _ctx(21))
			if int(r["deltas"]["cargo_lost"]) > 3:
				hold.append(String(ev["id"]) + "/" + String(opt["id"]) + "=" + str(r["deltas"]["cargo_lost"]))
	ok(hold.is_empty(), "clamp: no order takes more cargo slots than the hold holds", str(hold.slice(0, 3)))

func _test_rewards(events: Array) -> void:
	var fleet: Dictionary = _find_event(events, "merchant_fleet_rich")
	var good_seed: int = _seed_for(fleet, "strike_rear", "good")
	ok(good_seed > 0, "rewards: a good branch is reachable on the fleet event", "seed=%d" % good_seed)
	var good: Dictionary = EventResolve.resolve(fleet, "strike_rear", _ctx(good_seed))
	ok(float(good["deltas"]["gold"]) > 25.0, "rewards: a good fleet outcome pays money", str(good["deltas"]["gold"]))
	ok(float(good["deltas"]["renown"]) >= 1.0, "rewards: a good pirate outcome buys renown", str(good["deltas"]["renown"]))

	var bad_seed: int = _seed_for(fleet, "strike_rear", "bad")
	ok(bad_seed > 0, "rewards: a bad branch is reachable on the fleet event", "seed=%d" % bad_seed)
	var bad: Dictionary = EventResolve.resolve(fleet, "strike_rear", _ctx(bad_seed))
	ok(float(bad["deltas"]["gold"]) <= 0.0, "rewards: a bad fleet outcome pays nothing", str(bad["deltas"]["gold"]))
	ok(float(bad["deltas"]["hull"]) < -5.0 and float(bad["deltas"]["morale"]) < 0.0,
		"rewards: a bad outcome costs hull and morale", str(bad["deltas"]))

	var smuggler: Dictionary = _find_event(events, "smuggler_contact")
	var clean_seed: int = _seed_for(smuggler, "buy_crates", "good")
	var clean: Dictionary = EventResolve.resolve(smuggler, "buy_crates", _ctx(clean_seed))
	ok(is_equal_approx(float(clean["deltas"]["heat"]), 6.0), "heat: a clean order applies the event heat once",
		str(clean["deltas"]["heat"]))
	var dirty_seed: int = _seed_for(smuggler, "buy_crates", "bad")
	var dirty: Dictionary = EventResolve.resolve(smuggler, "buy_crates", _ctx(dirty_seed))
	ok(is_equal_approx(float(dirty["deltas"]["heat"]), 9.0), "heat: a bad order adds half the heat again",
		str(dirty["deltas"]["heat"]))

	var quiet: Dictionary = _find_event(events, "navy_tip_prize")
	var quiet_seed: int = _seed_for(quiet, "sail_quiet", "good")
	var calm: Dictionary = EventResolve.resolve(quiet, "sail_quiet", _ctx(quiet_seed))
	ok(quiet_seed > 0 and float(calm["deltas"]["gold"]) == 0.0 and float(calm["deltas"]["renown"]) == 0.0,
		"rewards: a risk-free walk-away brings home no plunder and no renown", str(calm["deltas"]))
