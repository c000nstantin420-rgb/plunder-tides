extends SceneTree
## Crew roster + muster screen tests: scripts/crew/roster.gd and scripts/ui/crew_screen.gd.
##
## Run:
##   cd /home/constantin/Documents/plunder-tides
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_roster.gd
##
## The roster maths is checked exactly (whole numbers and quarters), the mutiny risk is
## checked for monotonicity and range, share_cut for the "never pays out more than the
## pot" invariant, and the crew screen for the API and canvas conventions it must keep
## (a CanvasLayer cannot be drawn headless, so the drawing itself is judged by the boot
## check: `godot --headless --path . --quit-after 20` must load main.tscn clean).

const Roster = preload("res://scripts/crew/roster.gd")
const CrewGen = preload("res://scripts/crew/crew_gen.gd")
const CrewScreen = preload("res://scripts/ui/crew_screen.gd")

const MAX_ROWS_LOOK := 10

const SKILLS := ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]
const STATIONS := ["idle", "helm", "guns", "pump", "lookout", "cook", "carpenter", "board"]
const EPS := 0.000001

var passes: int = 0
var fails: int = 0
var roster = null

func _initialize() -> void:
	call_deferred("_run")

func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))

func ok_list(errs: Array, name: String, extra: String = "") -> void:
	if errs.is_empty():
		ok(true, name, extra)
	else:
		ok(false, name, "errors=%d %s %s" % [errs.size(), str(errs.slice(0, 4)), extra])

func near(a: float, b: float, eps: float = EPS) -> bool:
	return absf(a - b) <= eps

# ---------------------------------------------------------------------------
# fixtures
# ---------------------------------------------------------------------------

func flat_skills(value: float = 0.5) -> Dictionary:
	var s: Dictionary = {}
	for k in SKILLS:
		s[k] = value
	return s

func member(id: String = "c_0001", opts: Dictionary = {}) -> Dictionary:
	var m := {
		"id": id, "name": "Maren Voss", "gender": "f", "age": 26,
		"archetype": "gunner", "skills": flat_skills(0.5),
		"look": {
			"gender": "f", "skin": "#c8946a", "hair": "#3a2418", "hair_style": "braid",
			"beard": 0.0, "hat": "bandana", "shirt": "#7a3b2e", "pants": "#2b2b2b",
			"height": 1.03, "build": 0.95
		},
		"wage": 10.0, "pay_mode": "wage", "share": 0.0, "effort": 0.8,
		"morale": 0.7, "hunger": 0.0, "thirst": 0.0, "health": 1.0,
		"loyalty": 0.6, "station": "idle", "trait": "steady",
		"experience": 0.0, "mutiny": 0.0, "injury": "none", "drunk": 0.0
	}
	for k in opts.keys():
		m[k] = opts[k]
	return m

func crew_of(count: int, opts: Dictionary = {}) -> Array:
	var crew: Array = []
	for i in count:
		crew.append(member("c_%04d" % (i + 1), opts))
	return crew

func _run() -> void:
	roster = Roster.new()
	_check_module_rules()
	_check_stations()
	_check_assign()
	_check_effective_skill()
	_check_injury_math_exact()
	_check_drunk_and_traits()
	_check_wound_summary()
	_check_mutiny()
	_check_mutiny_monotonic()
	_check_mutiny_traits()
	_check_rations()
	_check_share_cut()
	_check_share_cut_sweep()
	_check_captain_cut()
	_check_crew_screen_source()
	_check_crew_screen_layout()
	await _check_crew_screen_draw()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

# ---------------------------------------------------------------------------
# module rules
# ---------------------------------------------------------------------------
func _autoload_hits(src: String) -> Array:
	var hits: Array = []
	for name in ["DB", "Game", "Bus", "Save"]:
		var re := RegEx.new()
		# a token boundary, so ThemeDB.fallback_font is not mistaken for the DB autoload
		re.compile("(?<![A-Za-z0-9_])" + name + "\\.")
		if re.search(src) != null:
			hits.append(name + ".")
	return hits

func _check_module_rules() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/crew/roster.gd")
	ok(src != "", "roster.gd source readable")
	ok(src.begins_with("extends RefCounted"), "roster.gd extends RefCounted")
	var decl := RegEx.new()
	decl.compile("(?m)^\\s*class_name\\s+")
	ok(decl.search(src) == null, "roster.gd has no class_name")
	ok(src.find("print(") == -1, "roster.gd has no print()")
	ok_list(_autoload_hits(src), "roster.gd touches no autoloads")
	ok(src.find("get_node(") == -1, "roster.gd touches no scene nodes")
	var funcs: Array = ["assign(", "station_counts(", "effective_skill(", "mutiny_risk(",
		"rations_days(", "wound_penalty_summary(", "share_cut("]
	var missing: Array = []
	for f in funcs:
		if src.find("func " + f) == -1:
			missing.append(f)
	ok_list(missing, "roster.gd exposes every contract function")
	ok(str(roster.STATIONS) == str(STATIONS), "roster.STATIONS is the frozen list",
		str(roster.STATIONS))
	var is_ref: bool = roster is RefCounted
	ok(is_ref, "roster instance is a RefCounted (no engine node)")

# ---------------------------------------------------------------------------
# stations
# ---------------------------------------------------------------------------
func _check_stations() -> void:
	var empty: Dictionary = roster.station_counts([])
	var miss: Array = []
	for s in STATIONS:
		if not empty.has(s):
			miss.append(s)
		elif int(empty[s]) != 0:
			miss.append(s + "=" + str(empty[s]))
	ok_list(miss, "station_counts(empty) has every station at 0")

	var crew: Array = crew_of(8)
	for i in STATIONS.size():
		roster.assign(crew, i, STATIONS[i])
	var counts: Dictionary = roster.station_counts(crew)
	var bad: Array = []
	for s in STATIONS:
		if int(counts.get(s, -1)) != 1:
			bad.append(s + "=" + str(counts.get(s, -1)))
	ok_list(bad, "station_counts: one crew per station reads 1 everywhere")

	# dead crew are not on watch
	crew[3]["health"] = 0.0
	var after_dead: Dictionary = roster.station_counts(crew)
	ok(int(after_dead["pump"]) == 0, "station_counts ignores the dead",
		"pump=%d" % int(after_dead["pump"]))
	var total: int = 0
	for s in STATIONS:
		total += int(after_dead[s])
	ok(total == 7, "station_counts sums to the living crew", "total=%d" % total)

	# unknown station strings are bucketed as idle instead of disappearing
	var odd: Array = crew_of(2)
	odd[0]["station"] = "galley"
	odd[1]["station"] = ""
	var odd_counts: Dictionary = roster.station_counts(odd)
	ok(int(odd_counts["idle"]) == 2, "station_counts folds unknown stations into idle",
		"idle=%d" % int(odd_counts["idle"]))

func _check_assign() -> void:
	var crew: Array = crew_of(3)
	var r: Dictionary = roster.assign(crew, 1, "helm")
	ok(bool(r.get("ok", false)), "assign() accepts a legal order")
	ok(String(r.get("error", "x")) == "", "assign() success has an empty error")
	ok(typeof(r.get("member", null)) == TYPE_DICTIONARY, "assign() returns the member dict")
	ok(String(crew[1]["station"]) == "helm", "assign() writes the station on the member")
	ok(String(r["member"]["station"]) == "helm", "assign() result carries the new station")

	var before: String = String(crew[0]["station"])
	var bad_station: Dictionary = roster.assign(crew, 0, "crow")
	ok(not bool(bad_station.get("ok", true)), "assign() rejects an unknown station")
	ok(String(bad_station.get("error", "")) != "", "assign() explains the bad station")
	ok(bad_station.get("member", null) is Dictionary and (bad_station["member"] as Dictionary).is_empty(),
		"assign() returns an empty member on failure")
	ok(String(crew[0]["station"]) == before, "a rejected station leaves the member untouched")

	var neg: Dictionary = roster.assign(crew, -1, "helm")
	var high: Dictionary = roster.assign(crew, 3, "helm")
	var size_exact: Dictionary = roster.assign(crew, crew.size(), "helm")
	ok(not bool(neg.get("ok", true)), "assign() rejects index -1")
	ok(not bool(high.get("ok", true)), "assign() rejects index == size")
	ok(not bool(size_exact.get("ok", true)), "assign() rejects the index past the end")
	ok(String(crew[0]["station"]) == before and String(crew[2]["station"]) == "idle",
		"rejected indices changed no member")

	var empty_crew: Array = []
	var e: Dictionary = roster.assign(empty_crew, 0, "helm")
	ok(not bool(e.get("ok", true)), "assign() rejects every index on an empty crew")

	var junk: Array = ["not a member"]
	var j: Dictionary = roster.assign(junk, 0, "helm")
	ok(not bool(j.get("ok", true)), "assign() rejects a crew entry that is not a dictionary")

	# the dead hold no station, and 0.05 is the line
	var dead: Array = crew_of(2)
	dead[0]["health"] = 0.05
	var d1: Dictionary = roster.assign(dead, 0, "guns")
	ok(not bool(d1.get("ok", true)), "assign() rejects a member at health 0.05")
	ok(String(dead[0]["station"]) == "idle", "a dead member keeps station idle")
	dead[0]["health"] = 0.051
	var d2: Dictionary = roster.assign(dead, 0, "guns")
	ok(bool(d2.get("ok", false)), "assign() accepts a member just above 0.05",
		"health=%.3f" % float(dead[0]["health"]))
	dead[0]["health"] = 0.0
	dead[0]["station"] = "helm"
	var d3: Dictionary = roster.assign(dead, 0, "cook")
	ok(not bool(d3.get("ok", true)) and String(dead[0]["station"]) == "helm",
		"assign() never moves the dead from their old station")

	# the order is case and padding tolerant
	var cased: Array = crew_of(1)
	var c1: Dictionary = roster.assign(cased, 0, "  HELM ")
	ok(bool(c1.get("ok", false)) and String(cased[0]["station"]) == "helm",
		"assign() trims and lowercases the station")
	# re-assigning the same member moves them, it does not duplicate
	var counts: Dictionary = roster.station_counts(cased)
	ok(int(counts["helm"]) == 1 and int(counts["idle"]) == 0,
		"re-assigning moves the headcount")

# ---------------------------------------------------------------------------
# effective_skill: exact injury maths
# ---------------------------------------------------------------------------
func _check_effective_skill() -> void:
	var healthy: Dictionary = member()
	ok(near(float(roster.effective_skill(healthy, "sailor")), 0.5), "healthy sailor = base 0.5")
	ok(near(float(roster.effective_skill(healthy, "gunner")), 0.5), "healthy gunner = base 0.5")

	var unknown_skill: float = float(roster.effective_skill(healthy, "aim"))
	ok(near(unknown_skill, 0.0), "unknown skills read 0", str(unknown_skill))

	var no_skills: Dictionary = member()
	no_skills.erase("skills")
	ok(near(float(roster.effective_skill(no_skills, "sailor")), 0.0), "a member with no skills reads 0")

	# a base of 0 stays 0 under every multiplier
	var flat_zero: Dictionary = member("", {"skills": flat_skills(0.0), "injury": "lost_leg", "drunk": 1.0})
	ok(near(float(roster.effective_skill(flat_zero, "fighter")), 0.0), "zero skill stays zero")

	# injuries never raise a skill
	var errs: Array = []
	for injury in roster.INJURIES:
		var m: Dictionary = member("", {"injury": injury})
		for s in SKILLS:
			var v: float = float(roster.effective_skill(m, s))
			if v > 0.5 + EPS:
				errs.append("%s/%s=%s" % [injury, s, str(v)])
	ok_list(errs, "no injury ever raises a skill")

func _check_injury_math_exact() -> void:
	# base 0.5 -> the multiplier is readable straight off the result
	var table := {
		"none": {"sailor": 0.5, "gunner": 0.5, "carpenter": 0.5, "fighter": 0.5, "cook": 0.5, "charisma": 0.5},
		"wound": {"sailor": 0.4, "gunner": 0.4, "carpenter": 0.4, "fighter": 0.4, "cook": 0.4, "charisma": 0.4},
		"lost_leg": {"sailor": 0.275, "gunner": 0.5, "carpenter": 0.325, "fighter": 0.275, "cook": 0.375, "charisma": 0.5},
		"lost_hand": {"sailor": 0.4, "gunner": 0.25, "carpenter": 0.3, "fighter": 0.375, "cook": 0.35, "charisma": 0.5},
		"lost_eye": {"sailor": 0.5, "gunner": 0.375, "carpenter": 0.5, "fighter": 0.375, "cook": 0.5, "charisma": 0.5},
		"crippled": {"sailor": 0.225, "gunner": 0.225, "carpenter": 0.225, "fighter": 0.225, "cook": 0.225, "charisma": 0.425}
	}
	for injury in table.keys():
		var m: Dictionary = member("", {"injury": String(injury)})
		var want: Dictionary = table[injury]
		var errs: Array = []
		for s in SKILLS:
			var got: float = float(roster.effective_skill(m, s))
			if not near(got, float(want[s])):
				errs.append("%s %s got %.4f want %.4f" % [injury, s, got, float(want[s])])
		ok_list(errs, "injury maths: %s matches the table exactly" % injury)

	# the headline numbers from the contract, one by one
	var leg: Dictionary = member("", {"injury": "lost_leg"})
	ok(near(float(roster.effective_skill(leg, "sailor")), 0.5 * 0.55), "lost_leg: sailor -45 %")
	ok(near(float(roster.effective_skill(leg, "fighter")), 0.5 * 0.55), "lost_leg: fighter -45 %")
	ok(near(float(roster.effective_skill(leg, "gunner")), 0.5), "lost_leg: gunner untouched")
	var hand: Dictionary = member("", {"injury": "lost_hand"})
	ok(near(float(roster.effective_skill(hand, "gunner")), 0.5 * 0.50), "lost_hand: gunner -50 %")
	var eye: Dictionary = member("", {"injury": "lost_eye"})
	ok(near(float(roster.effective_skill(eye, "gunner")), 0.5 * 0.75), "lost_eye: gunner -25 %")
	ok(near(float(roster.effective_skill(eye, "fighter")), 0.5 * 0.75), "lost_eye: fighter -25 %")
	ok(near(float(roster.effective_skill(eye, "sailor")), 0.5), "lost_eye: sailing untouched")
	var wound: Dictionary = member("", {"injury": "wound"})
	ok(near(float(roster.effective_skill(wound, "cook")), 0.5 * 0.80), "wound: all skills -20 %")

	# an unreadable injury id is treated as healthy, not as crippled
	var bogus: Dictionary = member("", {"injury": "disembowelled"})
	ok(near(float(roster.effective_skill(bogus, "sailor")), 0.5), "unknown injury id is treated as none")
	var empty_injury: Dictionary = member("", {"injury": ""})
	ok(near(float(roster.effective_skill(empty_injury, "sailor")), 0.5), "empty injury id is treated as none")

	# a skill on a base of 1.0 still clamps to 1.0
	var maxed: Dictionary = member("", {"skills": flat_skills(1.0), "trait": "brave"})
	ok(near(float(roster.effective_skill(maxed, "fighter")), 1.0), "brave fighter clamps at 1.0",
		str(roster.effective_skill(maxed, "fighter")))

func _check_drunk_and_traits() -> void:
	var sober: Dictionary = member()
	sober["drunk"] = 1.0
	ok(near(float(roster.effective_skill(sober, "gunner")), 0.375), "drunk 1.0: gunner -25 %")
	ok(near(float(roster.effective_skill(sober, "sailor")), 0.375), "drunk 1.0: sailor -25 % (pumps)")
	ok(near(float(roster.effective_skill(sober, "carpenter")), 0.375), "drunk 1.0: carpenter -25 %")
	ok(near(float(roster.effective_skill(sober, "cook")), 0.5), "drunk does not spoil the cook")
	ok(near(float(roster.effective_skill(sober, "fighter")), 0.5), "drunk does not spoil the fighter")
	ok(near(float(roster.effective_skill(sober, "charisma")), 0.5), "drunk does not spoil the singer")

	var tipsy: Dictionary = member()
	tipsy["drunk"] = 0.4
	ok(near(float(roster.effective_skill(tipsy, "gunner")), 0.5 * 0.90), "drunk 0.4: gunner -10 %",
		str(roster.effective_skill(tipsy, "gunner")))
	var scarcely: Dictionary = member()
	scarcely["drunk"] = 0.2
	ok(near(float(roster.effective_skill(scarcely, "gunner")), 0.5 * 0.95), "drunk 0.2: gunner -5 %")

	var drunkard: Dictionary = member("", {"trait": "drunkard"})
	ok(near(float(roster.effective_skill(drunkard, "gunner")), 0.375), "drunkard pays the pump penalty dry")

	var brave: Dictionary = member("", {"trait": "brave"})
	ok(near(float(roster.effective_skill(brave, "fighter")), 0.5 * 1.15), "brave: fighter +15 %",
		str(roster.effective_skill(brave, "fighter")))
	ok(near(float(roster.effective_skill(brave, "sailor")), 0.5), "brave leaves sailing alone")

	# brave and an injury stack instead of cancelling
	var brave_leg: Dictionary = member("", {"trait": "brave", "injury": "lost_leg"})
	ok(near(float(roster.effective_skill(brave_leg, "fighter")), 0.5 * 0.55 * 1.15),
		"brave + lost_leg stack multiplicatively")

	var iron: Dictionary = member("", {"trait": "iron_constitution", "injury": "lost_hand"})
	ok(near(float(roster.effective_skill(iron, "gunner")), 0.5 * 0.75),
		"iron constitution halves the lost-hand gunnery loss (0.50 -> 0.75)")
	var iron_leg: Dictionary = member("", {"trait": "iron_constitution", "injury": "lost_leg"})
	ok(near(float(roster.effective_skill(iron_leg, "sailor")), 0.5 * 0.775),
		"iron constitution halves the lost-leg sailing loss (0.55 -> 0.775)")
	ok(near(float(roster.effective_skill(iron, "charisma")), 0.5), "iron constitution keeps a whole charisma")

	# injury * drink together
	var both: Dictionary = member("", {"injury": "lost_hand", "drunk": 1.0})
	ok(near(float(roster.effective_skill(both, "gunner")), 0.5 * 0.50 * 0.75),
		"lost hand and drunk multiply (gunner 0.1875)", str(roster.effective_skill(both, "gunner")))

	# determinism
	var a: float = float(roster.effective_skill(both, "gunner"))
	var b: float = float(roster.effective_skill(both, "gunner"))
	ok(a == b, "effective_skill is deterministic")

func _check_wound_summary() -> void:
	var fit: Dictionary = member()
	ok(String(roster.wound_penalty_summary(fit)) == "Fit for duty.", "healthy line is 'Fit for duty.'")
	var hand: String = String(roster.wound_penalty_summary(member("", {"injury": "lost_hand"})))
	ok(hand.begins_with("Lost hand:"), "lost hand line starts with 'Lost hand:'", hand)
	ok(hand.find("gunnery -50 %") != -1, "lost hand line carries gunnery -50 %", hand)
	ok(hand.find("carpentry -40 %") != -1, "lost hand line carries carpentry -40 %", hand)
	var leg: String = String(roster.wound_penalty_summary(member("", {"injury": "lost_leg"})))
	ok(leg.find("sailing -45 %") != -1, "lost leg line carries sailing -45 %", leg)
	ok(leg.find("fighting -45 %") != -1, "lost leg line carries fighting -45 %", leg)
	ok(leg.find("gunnery") == -1, "lost leg line leaves gunnery out", leg)
	var iron: String = String(roster.wound_penalty_summary(member("", {"injury": "lost_hand", "trait": "iron_constitution"})))
	ok(iron.find("gunnery -25 %") != -1, "iron constitution halves the printed gunnery loss", iron)
	var crip: String = String(roster.wound_penalty_summary(member("", {"injury": "crippled"})))
	ok(crip.find("sailing -55 %") != -1 and crip.find("gunnery -55 %") != -1, "crippled line lists the losses", crip)
	var unknown: Dictionary = member("", {"injury": "nonsense"})
	ok(String(roster.wound_penalty_summary(unknown)) == "Fit for duty.", "unknown injury prints as fit")
	var single: String = String(roster.wound_penalty_summary(member("", {"injury": "lost_eye"})))
	ok(single.find("%") != -1 and single.find("-") != -1, "the line is human readable", single)

# ---------------------------------------------------------------------------
# mutiny risk
# ---------------------------------------------------------------------------
func _check_mutiny() -> void:
	var crew: Array = crew_of(4, {"morale": 0.9, "loyalty": 0.8, "trait": "steady"})
	var calm: float = float(roster.mutiny_risk(crew, 0.0, 1.0, 0.0))
	ok(calm >= 0.0 and calm <= 1.0, "risk is in 0..1", "%.4f" % calm)
	ok(calm < 0.12, "a content crew sits under 12 % risk", "%.4f" % calm)

	var sullen: Array = crew_of(4, {"morale": 0.2, "loyalty": 0.6, "trait": "steady"})
	var angry: float = float(roster.mutiny_risk(sullen, 0.0, 1.0, 0.0))
	ok(angry > 0.1, "low morale alone pushes the risk up", "%.4f" % angry)

	# no crew, no mutiny
	ok(near(float(roster.mutiny_risk([], 500.0, 0.0, 0.0)), 0.0), "empty crew has no mutiny risk")
	var dead_crew: Array = crew_of(3, {"health": 0.0})
	ok(near(float(roster.mutiny_risk(dead_crew, 500.0, 0.0, 0.0)), 0.0), "a crew of corpses cannot mutiny")
	var mixed: Array = crew_of(3)
	mixed[0]["health"] = 0.0
	var only_two: float = float(roster.mutiny_risk(mixed, 0.0, 0.0, 0.0))
	var exactly_two: float = float(roster.mutiny_risk([mixed[1], mixed[2]], 0.0, 0.0, 0.0))
	ok(near(only_two, exactly_two), "dead crew are left out of the average", "%.4f vs %.4f" % [only_two, exactly_two])

	# clamp under hostile numbers
	var hostiles: Array = []
	for gold in [0.0, 10.0, 500.0, 100000.0, -50.0]:
		for rations in [-1.0, 0.0, 1.0, 2.0]:
			for morale in [-0.5, 0.0, 1.0]:
				for loyalty in [-1.0, 0.0, 1.0]:
					var c: Array = crew_of(3, {"morale": morale, "loyalty": loyalty, "trait": "mutineer"})
					var v: float = float(roster.mutiny_risk(c, gold, rations, -20.0))
					if v < 0.0 or v > 1.0:
						hostiles.append("gold=%.1f r=%.1f m=%.1f l=%.1f -> %.4f" % [gold, rations, morale, loyalty, v])
	ok_list(hostiles, "mutiny_risk clamps to 0..1 for hostile inputs")

	# unpaid share crews are a powder keg
	var paid: Array = crew_of(3, {"pay_mode": "share", "share": 0.03, "morale": 0.5, "loyalty": 0.5})
	var unpaid: Array = crew_of(3, {"pay_mode": "share", "share": 0.0, "morale": 0.5, "loyalty": 0.5})
	var p_paid: float = float(roster.mutiny_risk(paid, 200.0, 0.5, 0.0))
	var p_unpaid: float = float(roster.mutiny_risk(unpaid, 200.0, 0.5, 0.0))
	ok(p_unpaid > p_paid, "share crews on zero share are likelier to mutiny",
		"%.4f vs %.4f" % [p_unpaid, p_paid])

	# loot in hand is what pays them
	var poor: float = float(roster.mutiny_risk(crew_of(4, {"morale": 0.4, "loyalty": 0.4}), 40.0, 0.3, 0.0))
	var rich: float = float(roster.mutiny_risk(crew_of(4, {"morale": 0.4, "loyalty": 0.4}), 40.0, 0.3, 400.0))
	ok(rich < poor, "a fresh prize lowers the risk", "%.4f vs %.4f" % [rich, poor])

	# determinism
	ok(float(roster.mutiny_risk(paid, 200.0, 0.5, 10.0)) == float(roster.mutiny_risk(paid, 200.0, 0.5, 10.0)),
		"mutiny_risk is deterministic")

func _check_mutiny_monotonic() -> void:
	var errs: Array = []
	# morale: 0.9 vs 0.2, and a full sweep
	var high: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.9, "loyalty": 0.5}), 100.0, 0.5, 0.0))
	var low: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.2, "loyalty": 0.5}), 100.0, 0.5, 0.0))
	ok(low > high, "morale 0.9 vs 0.2: the sullen crew is riskier", "%.4f < %.4f" % [high, low])
	var prev: float = 1e9
	for i in range(0, 21):
		var m: float = float(i) / 20.0
		var v: float = float(roster.mutiny_risk(crew_of(5, {"morale": m}), 100.0, 0.5, 0.0))
		if v > prev + 1e-9:
			errs.append("morale %.2f raised risk %.5f > %.5f" % [m, v, prev])
		prev = v

	# rations: 1.0 vs 0.0, and a full sweep
	var fed: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.5}), 100.0, 1.0, 0.0))
	var starving: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.5}), 100.0, 0.0, 0.0))
	ok(starving > fed, "rations 1.0 vs 0.0: an empty belly is riskier", "%.4f < %.4f" % [fed, starving])
	prev = 1e9
	for i in range(0, 21):
		var r: float = float(i) / 20.0
		var v: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.5}), 100.0, r, 0.0))
		if v > prev + 1e-9:
			errs.append("rations %.2f raised risk %.5f > %.5f" % [r, v, prev])
		prev = v

	# gold: 500 vs 0, and a full sweep
	var broke: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.5}), 0.0, 0.5, 0.0))
	var hoarded: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.5}), 500.0, 0.5, 0.0))
	ok(hoarded > broke, "gold 500 vs 0: a fat purse is riskier than an empty one",
		"%.4f < %.4f" % [broke, hoarded])
	prev = -1e9
	for i in range(0, 26):
		var g: float = float(i) * 40.0
		var v: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.5}), g, 0.5, 0.0))
		if v < prev - 1e-9:
			errs.append("gold %.0f lowered risk %.5f < %.5f" % [g, v, prev])
		prev = v

	# loyalty falls monotonically with risk
	prev = 1e9
	for i in range(0, 21):
		var l: float = float(i) / 20.0
		var v: float = float(roster.mutiny_risk(crew_of(5, {"loyalty": l, "morale": 0.5}), 100.0, 0.5, 0.0))
		if v > prev + 1e-9:
			errs.append("loyalty %.2f raised risk %.5f > %.5f" % [l, v, prev])
		prev = v

	# loot only calms them
	prev = 1e9
	for i in range(0, 21):
		var loot: float = float(i) * 50.0
		var v: float = float(roster.mutiny_risk(crew_of(5, {"morale": 0.5}), 60.0, 0.5, loot))
		if v > prev + 1e-9:
			errs.append("loot %.0f raised risk %.5f > %.5f" % [loot, v, prev])
		prev = v
	ok_list(errs, "mutiny_risk is monotone in morale, loyalty, rations, gold and loot")

func _check_mutiny_traits() -> void:
	var base: float = float(roster.mutiny_risk(crew_of(4, {"trait": "steady"}), 80.0, 0.4, 0.0))
	var brave: float = float(roster.mutiny_risk(crew_of(4, {"trait": "brave"}), 80.0, 0.4, 0.0))
	var loyal: float = float(roster.mutiny_risk(crew_of(4, {"trait": "loyal"}), 80.0, 0.4, 0.0))
	var mutineer: float = float(roster.mutiny_risk(crew_of(4, {"trait": "mutineer"}), 80.0, 0.4, 0.0))
	var greedy: float = float(roster.mutiny_risk(crew_of(4, {"trait": "greedy"}), 80.0, 0.4, 0.0))
	ok(brave < base, "brave crews are less mutinous", "%.4f < %.4f" % [brave, base])
	ok(loyal < base, "loyal crews are less mutinous", "%.4f < %.4f" % [loyal, base])
	ok(mutineer > base, "mutineers are more mutinous", "%.4f > %.4f" % [mutineer, base])
	ok(greedy > base, "greedy crews are more mutinous", "%.4f > %.4f" % [greedy, base])
	ok(mutineer > greedy, "a mutineer outweighs a greedy man", "%.4f > %.4f" % [mutineer, greedy])
	ok(near(brave, loyal), "brave and loyal weigh the same", "%.5f vs %.5f" % [brave, loyal])
	# one mutineer in a calm crew still moves the number
	var mixed: Array = crew_of(4, {"trait": "steady"})
	mixed[2]["trait"] = "mutineer"
	ok(float(roster.mutiny_risk(mixed, 80.0, 0.4, 0.0)) > base, "a single mutineer raises the risk")
	# an unknown trait is neutral
	var odd: float = float(roster.mutiny_risk(crew_of(4, {"trait": "fortune_cook"}), 80.0, 0.4, 0.0))
	ok(near(odd, base), "an unknown trait is neutral", "%.5f vs %.5f" % [odd, base])

# ---------------------------------------------------------------------------
# rations
# ---------------------------------------------------------------------------
func _check_rations() -> void:
	# 10 heads: 1.2 rations and 1.56 water per day
	var crew: Array = crew_of(10)
	var r: Dictionary = roster.rations_days(crew, 6.0, 15.6)
	ok(near(float(r["days"]), 5.0), "rations 6 / 1.2 a day = 5.0 days", str(r["days"]))
	ok(near(float(r["short_in"]), 5.0), "the cook's store empties on day 5", str(r["short_in"]))
	ok(near(float(r["ration_days"]), 5.0), "ration_days is 5.0", str(r["ration_days"]))
	ok(near(float(r["water_days"]), 10.0), "water_days is 10.0", str(r["water_days"]))
	ok(near(float(r["crew_days"]), 10.0), "crew_days counts the living crew", str(r["crew_days"]))
	ok(near(float(r["rum_substitute"]), 0.25 * 10.0 * 5.0), "rum bill: half rations for 5 days at 2 crew-days a unit",
		str(r["rum_substitute"]))

	# water is the harder limit: days follows water, short_in follows the cook
	var wet: Dictionary = roster.rations_days(crew, 12.0, 3.12)
	ok(near(float(wet["days"]), 2.0), "water at 3.12 = 2.0 days", str(wet["days"]))
	ok(near(float(wet["short_in"]), 10.0), "the cook still has 10 days in him", str(wet["short_in"]))
	ok(float(wet["short_in"]) > float(wet["days"]), "short_in sits after days when water binds")
	ok(near(float(wet["rum_substitute"]), 0.25 * 10.0 * 2.0), "the rum bill follows the horizon",
		str(wet["rum_substitute"]))

	# boundaries
	var none: Dictionary = roster.rations_days(crew, 0.0, 0.0)
	ok(near(float(none["days"]), 0.0), "no stores means 0 days", str(none["days"]))
	ok(near(float(none["rum_substitute"]), 0.0), "no stores means no rum bill")
	var neg: Dictionary = roster.rations_days(crew, -5.0, -2.0)
	ok(near(float(neg["days"]), 0.0) and near(float(neg["short_in"]), 0.0), "negative stores clamp to 0")
	var no_crew: Dictionary = roster.rations_days([], 100.0, 100.0)
	ok(near(float(no_crew["days"]), 0.0) and near(float(no_crew["rum_substitute"]), 0.0),
		"an empty ship has nothing to provision")
	ok(near(float(no_crew["crew_days"]), 0.0), "empty crew reports 0 crew-days")

	# dead heads do not eat
	var with_dead: Array = crew_of(4)
	with_dead[0]["health"] = 0.0
	var four: Dictionary = roster.rations_days(crew_of(4), 2.4, 3.12)
	var three: Dictionary = roster.rations_days(with_dead, 2.4, 3.12)
	ok(near(float(four["days"]) * 4.0, float(three["days"]) * 3.0),
		"dead crew do not draw rations", "%.4f vs %.4f" % [four["days"], three["days"]])
	ok(near(float(four["days"]), 5.0), "4 heads, 2.4 rations = 5.0 days", str(four["days"]))

	# monotone: more food never shortens the horizon, more mouths never lengthen it
	var errs: Array = []
	var prev: float = -1.0
	for i in range(0, 21):
		var v: float = float(roster.rations_days(crew, float(i) * 0.5, 40.0)["days"])
		if v < prev - 1e-9:
			errs.append("rations %.1f shortened days" % (float(i) * 0.5))
		prev = v
	prev = 1e9
	for heads in range(1, 16):
		var v: float = float(roster.rations_days(crew_of(heads), 6.0, 15.6)["days"])
		if v > prev + 1e-9:
			errs.append("%d heads lengthened days" % heads)
		prev = v
	ok_list(errs, "rations_days is monotone in stores and mouths")

	# determinism
	ok(str(roster.rations_days(crew, 6.0, 15.6)) == str(roster.rations_days(crew, 6.0, 15.6)),
		"rations_days is deterministic")

# ---------------------------------------------------------------------------
# share_cut
# ---------------------------------------------------------------------------
func _check_share_cut() -> void:
	# wages only
	var wages: Array = [
		member("c_1", {"wage": 10.0}),
		member("c_2", {"wage": 20.0})
	]
	var cut: Array = roster.share_cut(wages, 100.0)
	ok(cut.size() == 2, "share_cut returns one row per living member", str(cut.size()))
	ok(near(float(cut[0]["pay"]), 10.0), "wage crew is paid its wage", str(cut[0]["pay"]))
	ok(near(float(cut[1]["pay"]), 20.0), "the second wage is paid in full", str(cut[1]["pay"]))
	ok(near(float(roster.captain_cut(wages, 100.0)), 70.0), "the captain keeps the rest")

	# shares only
	var shares: Array = [
		member("c_1", {"pay_mode": "share", "share": 0.10}),
		member("c_2", {"pay_mode": "share", "share": 0.05})
	]
	var share_rows: Array = roster.share_cut(shares, 200.0)
	ok(near(float(share_rows[0]["pay"]), 20.0), "a 0.10 share of 200 pays 20", str(share_rows[0]["pay"]))
	ok(near(float(share_rows[1]["pay"]), 10.0), "a 0.05 share of 200 pays 10", str(share_rows[1]["pay"]))
	ok(near(float(roster.captain_cut(shares, 200.0)), 170.0), "shares leave the captain 170")

	# shares can never exceed the pot, even when they are promised more than 100 %
	var greedy: Array = [
		member("c_1", {"pay_mode": "share", "share": 0.60}),
		member("c_2", {"pay_mode": "share", "share": 0.60}),
		member("c_3", {"pay_mode": "share", "share": 0.60})
	]
	var greedy_cut: Array = roster.share_cut(greedy, 100.0)
	var g_sum: float = 0.0
	for row in greedy_cut:
		g_sum += float(row["pay"])
	ok(g_sum <= 100.0 + 1e-9, "180 % promised never pays out more than 100", "sum=%.3f" % g_sum)
	ok(near(g_sum, 100.0), "an over-promised split still spends the pot", "sum=%.3f" % g_sum)
	var equal: bool = near(float(greedy_cut[0]["pay"]), float(greedy_cut[1]["pay"]), 0.002) \
		and near(float(greedy_cut[1]["pay"]), float(greedy_cut[2]["pay"]), 0.002)
	ok(equal, "an over-promised split divides evenly", str(greedy_cut))
	ok(near(float(roster.captain_cut(greedy, 100.0)), 0.0), "the captain gets nothing from an over-promised pot")

	# a short purse: wages are cut proportionally, nobody goes into debt
	var short: Array = [member("c_1", {"wage": 20.0}), member("c_2", {"wage": 30.0})]
	var short_cut: Array = roster.share_cut(short, 10.0)
	var s_sum: float = 0.0
	for row in short_cut:
		s_sum += float(row["pay"])
	ok(s_sum <= 10.0 + 1e-9, "a 10-gold purse pays at most 10", "sum=%.3f" % s_sum)
	ok(near(float(short_cut[0]["pay"]), 4.0), "the short purse is shared pro rata (20/50 of 10)",
		str(short_cut[0]["pay"]))
	ok(float(short_cut[0]["short"]) > 0.0, "the unpaid part is reported as short")
	ok(near(float(roster.captain_cut(short, 10.0)), 0.0), "the captain is paid last and gets 0 here")

	# zero and junk purses
	var zero_cut: Array = roster.share_cut(wages, 0.0)
	var z_sum: float = 0.0
	for row in zero_cut:
		z_sum += float(row["pay"])
	ok(near(z_sum, 0.0), "an empty purse pays nobody")
	ok(near(float(roster.captain_cut(wages, 0.0)), 0.0), "captain_cut of an empty purse is 0")
	var nan_cut: Array = roster.share_cut(wages, NAN)
	var n_sum: float = 0.0
	for row in nan_cut:
		n_sum += float(row["pay"])
	ok(near(n_sum, 0.0), "a NAN purse pays nobody")
	var neg_cut: Array = roster.share_cut(wages, -100.0)
	var neg_sum: float = 0.0
	for row in neg_cut:
		neg_sum += float(row["pay"])
	ok(near(neg_sum, 0.0) and near(float(roster.captain_cut(wages, -100.0)), 0.0),
		"a negative purse is treated as empty")

	# edges
	ok(roster.share_cut([], 100.0).is_empty(), "an empty crew gets an empty payout")
	var dead: Array = [member("c_1", {"health": 0.0}), member("c_2", {"wage": 10.0})]
	var dead_cut: Array = roster.share_cut(dead, 50.0)
	ok(dead_cut.size() == 1, "the dead draw no pay", str(dead_cut.size()))
	ok(near(float(dead_cut[0]["pay"]), 10.0), "the living still draw their wage")
	var junk: Array = ["x", member("c_2", {"wage": 10.0})]
	ok(roster.share_cut(junk, 50.0).size() == 1, "corrupt entries are skipped")

	# shares and wages in the same crew: shares come out of what the wages leave
	var mixed: Array = [
		member("c_1", {"wage": 10.0}),
		member("c_2", {"pay_mode": "share", "share": 0.20})
	]
	var mixed_cut: Array = roster.share_cut(mixed, 100.0)
	ok(near(float(mixed_cut[0]["pay"]), 10.0), "the wage is paid first", str(mixed_cut[0]["pay"]))
	ok(near(float(mixed_cut[1]["pay"]), 20.0), "the share is 20 % of the whole pot", str(mixed_cut[1]["pay"]))
	ok(near(float(roster.captain_cut(mixed, 100.0)), 70.0), "captain keeps 70 of 100")

	# determinism
	ok(str(roster.share_cut(mixed, 77.0)) == str(roster.share_cut(mixed, 77.0)),
		"share_cut is deterministic")

func _check_share_cut_sweep() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20241231
	var errs: Array = []
	var worst: float = 0.0
	for trial in 400:
		var n: int = rng.randi_range(0, 12)
		var crew: Array = []
		for i in n:
			var mode: String = "share" if rng.randf() < 0.4 else "wage"
			crew.append(member("c_%d" % i, {
				"pay_mode": mode,
				"wage": rng.randf_range(0.0, 30.0),
				"share": rng.randf_range(0.0, 0.2) if mode == "share" else 0.0
			}))
		var pot: float = rng.randf_range(0.0, 2000.0)
		var rows: Array = roster.share_cut(crew, pot)
		var sum: float = 0.0
		for row in rows:
			var pay: float = float(row["pay"])
			if pay < -1e-9:
				errs.append("trial %d: negative pay %.3f" % [trial, pay])
			sum += pay
		worst = maxf(worst, sum - pot)
		if sum > pot + 1e-6:
			errs.append("trial %d: paid %.3f of %.3f" % [trial, sum, pot])
		if rows.size() != crew.size():
			errs.append("trial %d: %d rows for %d crew" % [trial, rows.size(), crew.size()])
		var cap: float = float(roster.captain_cut(crew, pot))
		if cap < -1e-9:
			errs.append("trial %d: captain cut %.3f" % [trial, cap])
		if sum + cap > pot + 1e-6:
			errs.append("trial %d: crew+captain %.3f > pot %.3f" % [trial, sum + cap, pot])
	ok_list(errs, "share_cut sweep: 400 random splits never pay out more than the pot",
		"worst overpay=%.6f" % worst)

	# the pot is spent when the claims are smaller than it: no dust left in the till
	var dust: Array = roster.share_cut([member("c_1", {"wage": 7.0}), member("c_2", {"wage": 13.0})], 20.0)
	var d_sum: float = 0.0
	for row in dust:
		d_sum += float(row["pay"])
	ok(near(d_sum, 20.0, 0.002), "exact claims spend the pot to the last copper", "sum=%.4f" % d_sum)

	# a big crew with tiny shares still balances: the shares are only 1.3 % in total,
	# so they take 1.3 % of the pot and the rest stays with the captain
	var many: Array = crew_of(10, {"pay_mode": "share", "share": 0.0013})
	var many_cut: Array = roster.share_cut(many, 1000.0)
	var m_sum: float = 0.0
	for row in many_cut:
		m_sum += float(row["pay"])
	ok(near(m_sum, 13.0, 0.002), "10 small shares take 13 g of 1000, no more", "sum=%.3f" % m_sum)
	ok(near(float(roster.captain_cut(many, 1000.0)), 987.0, 0.002), "the rest stays with the captain")

func _check_captain_cut() -> void:
	var crew: Array = [
		member("c_1", {"wage": 10.0}),
		member("c_2", {"pay_mode": "share", "share": 0.25}),
		member("c_3", {"pay_mode": "share", "share": 0.15})
	]
	var cap: float = float(roster.captain_cut(crew, 200.0))
	ok(near(cap, 110.0), "captain keeps 200 - 10 wage - 50 - 30 shares = 110", "%.3f" % cap)
	ok(near(float(roster.captain_cut(crew, 0.0)), 0.0), "captain_cut of an empty pot is 0")
	var all_share: Array = [member("c_1", {"pay_mode": "share", "share": 0.5})]
	ok(near(float(roster.captain_cut(all_share, 40.0)), 20.0), "a 50 % share leaves the captain 20")
	var all_wage: Array = [member("c_1", {"wage": 60.0})]
	ok(near(float(roster.captain_cut(all_wage, 40.0)), 0.0), "wages above the pot leave the captain 0")
	ok(near(float(roster.captain_cut([], 40.0)), 40.0), "no crew means the whole pot is the captain's")

# ---------------------------------------------------------------------------
# crew screen: API and canvas conventions (drawing needs a window; the boot check
# covers parsing, so here we pin the contract and the source conventions)
# ---------------------------------------------------------------------------
func _check_crew_screen_source() -> void:
	var path := "res://scripts/ui/crew_screen.gd"
	ok(FileAccess.file_exists(path), "crew_screen.gd exists")
	var src: String = FileAccess.get_file_as_string(path)
	if src == "":
		ok(false, "crew_screen.gd is readable")
		return
	ok(src.begins_with("extends CanvasLayer"), "crew_screen.gd extends CanvasLayer")
	ok(src.find("layer = 21") != -1 or src.find("layer=21") != -1, "crew_screen sits on layer 21")
	ok(src.find("print(") == -1, "crew_screen has no print()")
	ok_list(_autoload_hits(src), "crew_screen reads no autoloads")
	ok(src.find("get_node(") == -1, "crew_screen reads no scene nodes (everything is passed in)")
	var needs: Array = ["func open(", "func close(", "func is_open(", "func refresh(", "func stations_of("]
	var missing: Array = []
	for f in needs:
		if src.find(f) == -1:
			missing.append(f)
	ok_list(missing, "crew_screen exposes open/close/is_open/refresh/stations_of")
	ok(src.find("stations_of") != -1 and src.find("station_counts") != -1,
		"stations_of() passes through to roster.station_counts()")
	ok(src.find("roster.gd") != -1, "crew_screen preloads roster.gd (all maths in one place)")
	for token in ["draw_rect", "draw_string", "draw_circle", "draw_line"]:
		ok(src.find(token) != -1, "crew_screen draws with %s (no textures)" % token)
	ok(src.find("DejaVuSerif-Bold.ttf") != -1 and src.find("DejaVuSans.ttf") != -1,
		"crew_screen uses the two project fonts")
	ok(src.find("CREW") != -1, "crew_screen titles the panel CREW")
	ok(src.find("Muster stations") != -1, "crew_screen lists the muster stations")
	ok(src.find("ESC") != -1, "crew_screen hints the ESC close key")
	ok(src.find("MUTINY") != -1 or src.find("mutiny") != -1, "crew_screen draws the mutiny risk")
	ok(src.find("_draw_bust(") != -1 and src.find("_draw_hair(") != -1 and src.find("_draw_hat(") != -1,
		"crew_screen draws procedural busts (head, hair, hat)")

# ---------------------------------------------------------------------------
# crew screen layout: ten rows of 64 px, columns that do not collide
# ---------------------------------------------------------------------------
func _check_crew_screen_layout() -> void:
	var screen = CrewScreen.new()
	var sz := Vector2(1280, 800)
	var lay: Dictionary = screen.layout_for(sz)
	var roster: Rect2 = lay["roster"]
	var side: Rect2 = lay["side"]
	var muster: Rect2 = lay["muster"]

	ok(is_equal_approx(roster.size.y, 640.0), "ten rows of 64 px are 640 px tall", str(roster.size.y))
	ok(is_equal_approx(roster.size.y / float(MAX_ROWS_LOOK), 64.0),
		"each roster row is 64 px", str(roster.size.y / float(MAX_ROWS_LOOK)))
	ok(roster.position.y >= 54.0, "the roster starts below the header bar", str(roster.position.y))
	ok(roster.end.x <= side.position.x - 8.0, "the roster and the side column do not overlap",
		"roster ends %.0f, side starts %.0f" % [roster.end.x, side.position.x])
	ok(side.end.x <= sz.x, "the side column stays inside the viewport", str(side.end.x))
	ok(muster.position.y >= roster.end.y, "the muster strip sits below the roster",
		"muster y %.0f, roster bottom %.0f" % [muster.position.y, roster.end.y])
	ok(muster.end.y <= sz.y, "the muster strip stays inside the viewport", str(muster.end.y))
	ok(side.position.y >= 54.0 and side.end.y <= muster.position.y,
		"the side column fits between header and muster strip")

	# the strip follows the roster, not the window: more space never stretches a row
	var tall: Dictionary = screen.layout_for(Vector2(1280, 1200))
	var tall_muster: Rect2 = tall["muster"]
	ok(is_equal_approx(tall_muster.position.y, muster.position.y),
		"extra height does not move the muster strip", str(tall_muster.position.y))
	ok(int(tall["visible"]) == MAX_ROWS_LOOK, "a tall window still shows ten rows")
	ok(is_equal_approx((tall["roster"] as Rect2).size.y, 640.0), "row height does not stretch")
	var narrow: Dictionary = screen.layout_for(Vector2(960, 540))
	var narrow_roster: Rect2 = narrow["roster"]
	var narrow_muster: Rect2 = narrow["muster"]
	ok(narrow_roster.size.x > 400.0, "a narrow window still leaves a usable roster", str(narrow_roster.size.x))
	ok(int(narrow["visible"]) < MAX_ROWS_LOOK and int(narrow["visible"]) >= 3,
		"a short window drops rows instead of the strip", str(narrow["visible"]))
	ok(narrow_muster.end.y <= 540.0 and narrow_muster.position.y >= narrow_roster.end.y,
		"the muster strip stays on screen at 960x540")
	screen.free()

# ---------------------------------------------------------------------------
# crew screen: open/close and one full draw pass over a messy crew
# ---------------------------------------------------------------------------
func _check_crew_screen_draw() -> void:
	var screen = CrewScreen.new()
	root.add_child(screen)
	var crew: Array = []
	var looks: Array = ["bandana", "cap", "tricorn", "captain", "hood", "none", "bandana", "tricorn",
		"none", "cap", "bandana", "hood"]
	var hairs: Array = ["braid", "short", "long", "bun", "shaved", "dreads", "topknot", "short",
		"braid", "long", "short", "bun"]
	var injuries: Array = ["none", "wound", "lost_leg", "lost_hand", "lost_eye", "crippled",
		"none", "none", "wound", "none", "none", "none"]
	for i in 12:
		var m: Dictionary = member("c_%03d" % i, {
			"name": "Sailor %d" % i,
			"look": {
				"gender": "m" if i % 2 == 0 else "f", "skin": "#c8946a", "hair": "#3a2418",
				"hair_style": String(hairs[i]), "beard": 0.6 if i % 3 == 0 else 0.0,
				"hat": String(looks[i]), "shirt": "#7a3b2e", "pants": "#2b2b2b",
				"height": 1.0, "build": 1.0
			},
			"injury": String(injuries[i]),
			"drunk": 0.0 if i % 4 != 0 else 0.6,
			"morale": 0.35 + 0.05 * float(i % 5),
			"loyalty": 0.5,
			"pay_mode": "share" if i % 3 == 0 else "wage",
			"share": 0.04 if i % 3 == 0 else 0.0,
			"wage": 8.0 + float(i),
			"station": String(STATIONS[i % STATIONS.size()])
		})
		crew.append(m)
	crew[5]["health"] = 0.0
	crew[7]["skills"] = {}
	crew[8] = "corrupt entry"
	var ship: Dictionary = {
		"def_id": "sloop", "name": "Black Wake", "gold": 1200.0,
		"rations": 6.0, "water_store": 15.6, "crew_max": 14
	}
	var state: Dictionary = {"gold": 1200.0, "recent_loot": 40.0, "day": 3, "clock": "07:20"}

	ok(not screen.is_open(), "the muster screen starts closed")
	screen.open(crew, ship, state)
	ok(screen.is_open(), "open() reports the screen open")
	ok(screen.visible, "open() makes the CanvasLayer visible")
	ok(screen.get_layer() == 21, "the screen sits on layer 21", str(screen.get_layer()))
	var counts: Dictionary = screen.stations_of(crew)
	var total: int = 0
	for s in STATIONS:
		total += int(counts.get(s, 0))
	ok(total == 10, "stations_of() counts the ten living entries", str(total))

	await process_frame
	await process_frame
	var draws: Array = [0]
	var canvas: Control = screen.get_child(0)
	if canvas is Control:
		(canvas as Control).draw.connect(func(): draws[0] = int(draws[0]) + 1)
	screen.refresh(crew, ship, state)
	await process_frame
	await process_frame
	ok(int(draws[0]) > 0, "the muster screen's canvas actually redrew (draw pass ran)", "draws=%d" % int(draws[0]))
	ok(screen.is_open(), "refresh() keeps the screen open")
	await _maybe_capture("CREW_SHOT")
	screen.refresh([], {"name": "", "rations": 0.0, "water_store": 0.0}, {})
	await process_frame
	await process_frame
	await _maybe_capture("CREW_SHOT_EMPTY")
	ok(int(draws[0]) > 1, "an empty crew redraws the panel too", "draws=%d" % int(draws[0]))
	screen.close()
	ok(not screen.is_open() and not screen.visible, "close() hides the screen")
	screen.queue_free()
	await process_frame
	ok(true, "the muster screen drew corrupt rows, a dead man and an empty crew without a crash")

## Dev hook: with CREW_SHOT=/path/file.png set, the next frames are written out so the
## panel can be eyeballed off a real (xvfb) display. No effect on a plain headless run.
func _maybe_capture(env_key: String) -> void:
	var path := OS.get_environment(env_key)
	if path == "":
		return
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png(path)
		print("SHOT  %s -> %s" % [env_key, path])
