extends SceneTree
## Crew trait data tests: scripts/data/traits.gd, plus the parity check that proves
## scripts/crew/roster.gd reads the very same weights instead of a private copy.
##
## Run:
##   cd /home/constantin/Documents/plunder-tides
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_traits.gd
##
## What is checked: the table shape (16 unique ids, sorted ids(), one row per id with a
## name, a one-line description and a weights dict), the value contract (every weight key
## inside the allowed 12, every value finite and inside -0.40..+0.40, iron the one
## fraction), ASCII-only English text, the sign of each of the 16 mechanical rules, the
## helpers (weight/display fallbacks, determinism), the DB grouping, and a per-trait
## parity sweep against roster.effective_skill() and roster.mutiny_risk().

const Traits = preload("res://scripts/data/traits.gd")
const Roster = preload("res://scripts/crew/roster.gd")

## The frozen list, in contract order (deliberately not alphabetical).
const EXPECTED_IDS := [
	"brave", "coward", "greedy", "loyal", "drunkard", "gambler", "superstitious",
	"mutineer", "religious", "surgeon_mate", "navigators_eye", "iron_constitution",
	"simpleton", "cutthroat", "homesick", "contractor"
]

## The 12 keys a weight may use. `iron` is the 12th: a 0..1 fraction, not a -0.40..0.40
## bonus, because "halves the injury loss" multiplies the loss rather than adding to it.
const WEIGHT_KEYS := [
	"bad_omen", "boarding", "discipline", "drink", "flee", "iron",
	"morale", "mutiny", "pump", "reload", "seal", "share_bonus"
]
const WEIGHT_MIN := -0.40
const WEIGHT_MAX := 0.40
const IRON_MAX := 1.0

const SKILLS := ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]
const EPS := 0.000001
const MUTINY_STEP := 0.02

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

func is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT

func is_ascii(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) > 126:
			return false
	return true

## Minimal but complete crew member state (contract schema), flat 0.5 skills, so the
## roster's multipliers are readable straight off effective_skill().
func member(trait_id: String, opts: Dictionary = {}) -> Dictionary:
	var skills: Dictionary = {}
	for s in SKILLS:
		skills[s] = 0.5
	var m := {
		"id": "c_0001", "name": "Maren Voss", "gender": "f", "age": 26,
		"archetype": "gunner", "skills": skills,
		"look": {
			"gender": "f", "skin": "#c8946a", "hair": "#3a2418", "hair_style": "braid",
			"beard": 0.0, "hat": "bandana", "shirt": "#7a3b2e", "pants": "#2b2b2b",
			"height": 1.03, "build": 0.95
		},
		"wage": 10.0, "pay_mode": "wage", "share": 0.0, "effort": 0.8,
		"morale": 0.5, "hunger": 0.0, "thirst": 0.0, "health": 1.0,
		"loyalty": 0.5, "station": "idle", "trait": trait_id,
		"experience": 0.0, "mutiny": 0.0, "injury": "none", "drunk": 0.0
	}
	for k in opts.keys():
		m[k] = opts[k]
	return m

func _run() -> void:
	roster = Roster.new()
	_check_module_rules()
	_check_shape()
	_check_rows()
	_check_ascii_text()
	_check_rule_signs()
	_check_helpers()
	_check_determinism()
	await _check_db_wiring()
	_check_roster_source()
	_check_roster_skill_parity()
	_check_roster_iron_parity()
	_check_roster_mutiny_parity()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

# ---------------------------------------------------------------------------
# module rules
# ---------------------------------------------------------------------------
func _autoload_hits(src: String) -> Array:
	var hits: Array = []
	for name in ["DB", "Game", "Bus", "Save"]:
		var re := RegEx.new()
		# a token boundary, so `DB-style` prose is not mistaken for the DB autoload
		re.compile("(?<![A-Za-z0-9_])" + name + "\\.")
		if re.search(src) != null:
			hits.append(name + ".")
	return hits

func _check_module_rules() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/data/traits.gd")
	ok(src != "", "traits.gd is readable")
	ok(src.begins_with("extends RefCounted"), "traits.gd extends RefCounted")
	var decl := RegEx.new()
	decl.compile("(?m)^\\s*class_name\\s+")
	ok(decl.search(src) == null, "traits.gd has no class_name")
	ok(src.find("print(") == -1, "traits.gd has no print()")
	ok_list(_autoload_hits(src), "traits.gd touches no autoloads")
	ok(src.find("get_node(") == -1, "traits.gd touches no scene nodes")
	var inst = Traits.new()
	ok(inst is RefCounted, "a traits instance is a RefCounted (no engine node)")
	ok(inst.has_method("section") and inst.has_method("get_defs"),
		"the file exposes the section()/get_defs() pair the DB loader needs")
	var funcs: Array = ["all(", "ids(", "display(", "weight("]
	var missing: Array = []
	for f in funcs:
		if src.find("static func " + f) == -1:
			missing.append(f)
	ok_list(missing, "traits.gd exposes all()/ids()/display()/weight() as statics")

# ---------------------------------------------------------------------------
# shape: 16 ids, one row each, the frozen section
# ---------------------------------------------------------------------------
func _check_shape() -> void:
	var ids: Array = Traits.ids()
	ok(ids.size() == 16, "there are exactly 16 traits", "size=%d" % ids.size())
	var unique: Dictionary = {}
	for id in ids:
		unique[String(id)] = true
	ok(unique.size() == 16, "every trait id is unique", "unique=%d" % unique.size())

	var want: Array = EXPECTED_IDS.duplicate()
	want.sort()
	ok(str(ids) == str(want), "ids() returns the 16 frozen ids, sorted", str(ids))
	var sorted_copy: Array = ids.duplicate()
	sorted_copy.sort()
	ok(str(ids) == str(sorted_copy), "ids() is sorted ascending")
	var missing: Array = []
	for id in EXPECTED_IDS:
		if not ids.has(id):
			missing.append(id)
	ok_list(missing, "the ids() list carries every id from the contract")

	var rows: Array = Traits.all()
	ok(rows.size() == 16, "all() returns 16 rows", "size=%d" % rows.size())
	ok(typeof(rows) == TYPE_ARRAY and rows[0] is Dictionary, "all() returns an array of dictionaries")
	var defs: Dictionary = Traits.defs()
	ok(defs.size() == 16, "defs() is keyed by 16 ids", "size=%d" % defs.size())
	var keyed: Array = defs.keys()
	keyed.sort()
	ok(str(keyed) == str(ids), "defs() and ids() agree on the id set")
	var inst = Traits.new()
	ok(String(inst.section()) == "traits", "section() is the traits section",
		String(inst.section()))
	ok(inst.get_defs() == defs, "get_defs() hands the DB the same table as defs()")

	var sorted_rows: Array = []
	for row in rows:
		sorted_rows.append(String(row.get("id", "")))
	ok(str(sorted_rows) == str(ids), "all() is sorted by id, matching ids()")
	ok(not defs.has(""), "defs() carries no empty-id row")
	ok(near(float(defs.get("brave", {}).get("weights", {}).get("boarding", -9.0)), Traits.weight("brave", "boarding")),
		"the rows DB sees carry the same weights the helper returns")

# ---------------------------------------------------------------------------
# rows: name, description, weights
# ---------------------------------------------------------------------------
func _check_rows() -> void:
	var defs: Dictionary = Traits.defs()
	var bad_ids: Array = []
	var bad_names: Array = []
	var bad_desc: Array = []
	var bad_weights: Array = []
	var empty_weight_rows: Array = []
	for id in defs.keys():
		var row: Variant = defs[id]
		if not (row is Dictionary):
			bad_ids.append(str(id))
			continue
		var d: Dictionary = row
		if String(d.get("id", "")) != String(id):
			bad_ids.append("%s -> id '%s'" % [id, String(d.get("id", ""))])
		var name := String(d.get("name", ""))
		if name.strip_edges() == "":
			bad_names.append("%s: empty name" % id)
		elif name.find("_") != -1:
			bad_names.append("%s: '%s' is not a display name" % [id, name])
		var desc := String(d.get("desc", ""))
		if desc.strip_edges() == "":
			bad_desc.append("%s: empty desc" % id)
		elif desc.find("\n") != -1:
			bad_desc.append("%s: desc is not one line" % id)
		elif desc.length() > 140:
			bad_desc.append("%s: desc is %d chars" % [id, desc.length()])
		elif not desc.ends_with("."):
			bad_desc.append("%s: desc does not end in a full stop" % id)
		elif desc.find("!") != -1:
			bad_desc.append("%s: desc exclaims" % id)
		var w: Variant = d.get("weights", null)
		if not (w is Dictionary):
			bad_weights.append("%s: weights is not a dict" % id)
			continue
		if (w as Dictionary).is_empty():
			empty_weight_rows.append(String(id))
	ok_list(bad_ids, "every row carries the id it is keyed by")
	ok_list(bad_names, "every row has an English display name, not an id")
	ok_list(bad_desc, "every row has a one-line description ending in a full stop")
	ok_list(bad_weights, "every row has a weights dict")
	ok_list(empty_weight_rows, "no row is a flavour-only trait with zero weights")

	# at least two mechanical weights per trait, except the iron fraction which is one
	var thin: Array = []
	for id in defs.keys():
		var w: Dictionary = defs[id]["weights"]
		var need: int = 1 if String(id) == "iron_constitution" else 2
		if w.size() < need:
			thin.append("%s=%d" % [id, w.size()])
	ok_list(thin, "every trait carries real mechanical weight (2 keys, iron being one)")

	# every key is legal, every value is finite and inside its own range
	var bad_keys: Array = []
	var bad_values: Array = []
	var zeros: Array = []
	for id in defs.keys():
		var w: Dictionary = defs[id]["weights"]
		for k in w.keys():
			if not WEIGHT_KEYS.has(String(k)):
				bad_keys.append("%s.%s" % [id, k])
				continue
			var v: Variant = w[k]
			if not is_num(v):
				bad_values.append("%s.%s is not a number" % [id, k])
				continue
			var f: float = float(v)
			if is_nan(f) or is_inf(f):
				bad_values.append("%s.%s is %s" % [id, k, str(f)])
			elif String(k) == "iron":
				if f <= 0.0 or f > IRON_MAX:
					bad_values.append("%s.iron=%.3f outside 0..1" % [id, f])
			elif f < WEIGHT_MIN - EPS or f > WEIGHT_MAX + EPS:
				bad_values.append("%s.%s=%.3f outside %.2f..%.2f" % [id, k, f, WEIGHT_MIN, WEIGHT_MAX])
			if is_num(v) and absf(float(v)) < EPS:
				zeros.append("%s.%s" % [id, k])
	ok_list(bad_keys, "every weight key is one of the allowed 12")
	ok_list(bad_values, "every weight is finite and inside -0.40..+0.40 (iron: 0..1)")
	ok_list(zeros, "no weight is stored as an explicit zero")

	# the iron fraction is the iron_constitution trait and nothing else
	var iron_ids: Array = []
	for id in defs.keys():
		if (defs[id]["weights"] as Dictionary).has("iron"):
			iron_ids.append(String(id))
	ok(str(iron_ids) == str(["iron_constitution"]), "only iron_constitution carries an iron weight",
		str(iron_ids))
	ok(near(float(Traits.weight("iron_constitution", "iron")), 0.50), "iron_constitution halves the injury loss (iron 0.5)",
		str(Traits.weight("iron_constitution", "iron")))
	ok(is_num(Traits.weight("brave", "boarding")), "ordinary weights are numbers, not strings")

	# every trait id is spelled the way the crew state stores it (snake, lowercase)
	var re := RegEx.new()
	re.compile("^[a-z][a-z0-9]*(_[a-z0-9]+)*$")
	var bad_snake: Array = []
	for id in defs.keys():
		if re.search(String(id)) == null:
			bad_snake.append(String(id))
	ok_list(bad_snake, "every trait id is lower_snake_case")

# ---------------------------------------------------------------------------
# text: English, plain ASCII, no typographic furniture
# ---------------------------------------------------------------------------
func _check_ascii_text() -> void:
	var defs: Dictionary = Traits.defs()
	var bad: Array = []
	var bad_chars: Array = []
	for id in defs.keys():
		var row: Dictionary = defs[id]
		var fields: Array = [String(row.get("name", "")), String(row.get("desc", ""))]
		for field in fields:
			if not is_ascii(field):
				bad.append("%s: %s" % [id, field])
			if field.find("  ") != -1:
				bad_chars.append("%s: double space" % id)
			if field.find("\t") != -1:
				bad_chars.append("%s: tab in text" % id)
	ok_list(bad, "every name and description is plain ASCII")
	ok_list(bad_chars, "no padded or tabbed text in the trait strings")
	var apostrophe := String(Traits.display("surgeon_mate"))
	ok(apostrophe.find("'") != -1, "Surgeon's Mate keeps a plain ASCII apostrophe", apostrophe)
	ok(String(Traits.display("navigators_eye")) == "Navigator's Eye", "Navigator's Eye reads as English",
		String(Traits.display("navigators_eye")))

# ---------------------------------------------------------------------------
# the 16 mechanical rules, one assertion each, plus cross-checks
# ---------------------------------------------------------------------------
func _check_rule_signs() -> void:
	var w := Traits.weight
	# brave / coward
	ok(w.call("brave", "boarding") > 0.0, "brave raises boarding",
		"boarding=%.2f" % w.call("brave", "boarding"))
	ok(w.call("brave", "flee") < 0.0, "brave lowers the flee threshold",
		"flee=%.2f" % w.call("brave", "flee"))
	ok(w.call("brave", "mutiny") < 0.0, "brave lowers mutiny",
		"mutiny=%.2f" % w.call("brave", "mutiny"))
	ok(w.call("coward", "boarding") < 0.0, "coward lowers boarding",
		"boarding=%.2f" % w.call("coward", "boarding"))
	ok(w.call("coward", "flee") > 0.0, "coward raises the flee threshold",
		"flee=%.2f" % w.call("coward", "flee"))
	ok(w.call("coward", "boarding") < w.call("brave", "boarding"),
		"coward boards worse than brave does")
	ok(w.call("coward", "flee") > w.call("brave", "flee"),
		"coward breaks sooner than brave")

	# greedy / loyal
	ok(w.call("greedy", "mutiny") > 0.0, "greedy raises mutiny",
		"mutiny=%.2f" % w.call("greedy", "mutiny"))
	ok(w.call("greedy", "share_bonus") > 0.0, "greedy demands a bigger share",
		"share_bonus=%.2f" % w.call("greedy", "share_bonus"))
	ok(w.call("loyal", "mutiny") < 0.0, "loyal lowers mutiny",
		"mutiny=%.2f" % w.call("loyal", "mutiny"))
	ok(w.call("loyal", "mutiny") < 0.0 and w.call("loyal", "flee") < 0.0,
		"loyal neither mutinies nor deserts",
		"mutiny=%.2f flee=%.2f" % [w.call("loyal", "mutiny"), w.call("loyal", "flee")])

	# drunkard / gambler
	ok(w.call("drunkard", "drink") > 0.0, "drunkard drinks the tot himself",
		"drink=%.2f" % w.call("drunkard", "drink"))
	ok(w.call("drunkard", "discipline") < 0.0, "drunkard lowers discipline",
		"discipline=%.2f" % w.call("drunkard", "discipline"))
	ok(w.call("gambler", "mutiny") > 0.0, "gambler raises mutiny",
		"mutiny=%.2f" % w.call("gambler", "mutiny"))
	ok(w.call("gambler", "mutiny") <= 0.10, "the gambler's mutiny weight is slight",
		"mutiny=%.2f" % w.call("gambler", "mutiny"))
	ok(w.call("gambler", "morale") > 0.0, "gambler lifts morale",
		"morale=%.2f" % w.call("gambler", "morale"))

	# superstitious / mutineer / religious
	ok(w.call("superstitious", "bad_omen") < 0.0, "superstitious loses morale to an omen",
		"bad_omen=%.2f" % w.call("superstitious", "bad_omen"))
	ok(w.call("superstitious", "mutiny") > 0.0, "superstitious raises mutiny",
		"mutiny=%.2f" % w.call("superstitious", "mutiny"))
	ok(near(w.call("mutineer", "mutiny"), 0.40), "mutineer mutiny is exactly +0.40",
		"mutiny=%.2f" % w.call("mutineer", "mutiny"))
	ok(w.call("religious", "morale") > 0.0, "religious raises morale",
		"morale=%.2f" % w.call("religious", "morale"))
	ok(w.call("religious", "mutiny") < 0.0, "religious lowers mutiny",
		"mutiny=%.2f" % w.call("religious", "mutiny"))

	# trades and temperaments
	ok(w.call("surgeon_mate", "seal") > 0.0, "surgeon_mate seals leaks faster",
		"seal=%.2f" % w.call("surgeon_mate", "seal"))
	ok(w.call("navigators_eye", "reload") > 0.0, "navigators_eye reloads faster",
		"reload=%.2f" % w.call("navigators_eye", "reload"))
	ok(w.call("navigators_eye", "flee") < 0.0, "navigators_eye lowers the flee threshold",
		"flee=%.2f" % w.call("navigators_eye", "flee"))
	ok(w.call("simpleton", "discipline") < 0.0, "simpleton lowers discipline",
		"discipline=%.2f" % w.call("simpleton", "discipline"))
	ok(w.call("simpleton", "reload") < 0.0, "simpleton reloads slower",
		"reload=%.2f" % w.call("simpleton", "reload"))
	ok(w.call("cutthroat", "boarding") > 0.0, "cutthroat raises boarding",
		"boarding=%.2f" % w.call("cutthroat", "boarding"))
	ok(w.call("cutthroat", "mutiny") > 0.0, "cutthroat raises mutiny",
		"mutiny=%.2f" % w.call("cutthroat", "mutiny"))
	ok(w.call("homesick", "morale") < 0.0, "homesick lowers morale",
		"morale=%.2f" % w.call("homesick", "morale"))
	ok(w.call("homesick", "flee") > 0.0, "homesick raises the flee threshold",
		"flee=%.2f" % w.call("homesick", "flee"))
	ok(w.call("contractor", "share_bonus") > 0.0, "contractor raises the share bonus",
		"share_bonus=%.2f" % w.call("contractor", "share_bonus"))
	ok(w.call("contractor", "morale") > 0.0, "contractor lifts morale slightly",
		"morale=%.2f" % w.call("contractor", "morale"))

	# cross-checks: the hierarchy the contract asks for
	var most: float = -1.0
	var most_id := ""
	for id in Traits.ids():
		var v: float = w.call(String(id), "mutiny")
		if v > most:
			most = v
			most_id = String(id)
	ok(most_id == "mutineer", "mutineer owns the highest mutiny weight in the table", most_id)
	ok(near(most, 0.40), "the highest mutiny weight is +0.40", "%.2f" % most)
	var no_deserters: Array = []
	for id in ["brave", "loyal", "religious"]:
		if w.call(String(id), "mutiny") >= 0.0:
			no_deserters.append(String(id))
	ok_list(no_deserters, "brave, loyal and religious are the anti-mutiny traits")
	ok(w.call("greedy", "mutiny") < w.call("mutineer", "mutiny"),
		"a greedy man is less dangerous than a mutineer")

# ---------------------------------------------------------------------------
# helpers: weight(), ids(), display()
# ---------------------------------------------------------------------------
func _check_helpers() -> void:
	var w := Traits.weight
	# unknown, empty and junk read 0.0 rather than throwing
	ok(near(w.call("nonsense", "boarding"), 0.0), "weight() of an unknown id is 0.0")
	ok(near(w.call("", "boarding"), 0.0), "weight() of an empty id is 0.0")
	ok(near(w.call("brave", "nonsense"), 0.0), "weight() of an unknown key is 0.0")
	ok(near(w.call("brave", ""), 0.0), "weight() of an empty key is 0.0")
	ok(near(w.call("Brave", "Boarding"), 0.15), "weight() tolerates case and padding",
		str(w.call("  BRAVE  ", "  boarding  ")))
	ok(near(w.call("steady", "mutiny"), 0.0), "a pre-round-8 trait id such as steady is neutral")
	ok(near(w.call("lucky", "morale"), 0.0), "a pre-round-8 trait id such as lucky is neutral")
	ok(near(w.call("brave", "iron"), 0.0), "brave has no iron fraction")
	ok(near(w.call("iron_constitution", "boarding"), 0.0), "iron_constitution boards like anyone else")

	# display names
	var pairs := {
		"brave": "Brave", "mutineer": "Mutineer", "iron_constitution": "Iron Constitution",
		"surgeon_mate": "Surgeon's Mate", "navigators_eye": "Navigator's Eye",
		"contractor": "Contractor"
	}
	var wrong: Array = []
	for id in pairs.keys():
		if String(Traits.display(String(id))) != String(pairs[id]):
			wrong.append("%s -> '%s' want '%s'" % [id, Traits.display(String(id)), pairs[id]])
	ok_list(wrong, "display() returns the English name of every trait")
	ok(String(Traits.display("nonsense")) == "", "display() of an unknown id is empty")
	ok(String(Traits.display("")) == "", "display() of an empty id is empty")
	ok(String(Traits.display("  BRAVE ")) == "Brave", "display() tolerates case and padding")
	var no_ids: Array = []
	for id in Traits.ids():
		var name := String(Traits.display(String(id)))
		if name == "" or name == String(id):
			no_ids.append(String(id))
	ok_list(no_ids, "no trait displays its own id as its name")

# ---------------------------------------------------------------------------
# determinism
# ---------------------------------------------------------------------------
func _check_determinism() -> void:
	var first: Array = Traits.ids()
	var second: Array = Traits.ids()
	ok(str(first) == str(second), "ids() is deterministic")
	var w1: float = Traits.weight("mutineer", "mutiny")
	var w2: float = Traits.weight("mutineer", "mutiny")
	ok(w1 == w2, "weight() is deterministic")
	var d1: String = String(Traits.display("surgeon_mate"))
	var d2: String = String(Traits.display("surgeon_mate"))
	ok(d1 == d2, "display() is deterministic")
	var a: Array = Traits.all()
	var b: Array = Traits.all()
	var same: bool = a.size() == b.size()
	for i in mini(a.size(), b.size()):
		if str(a[i]) != str(b[i]):
			same = false
	ok(same, "all() returns identical rows on every call")
	ok(Traits.defs() == Traits.defs(), "defs() returns an identical table on every call")

# ---------------------------------------------------------------------------
# DB wiring: the file lands in the "traits" section by filename
# ---------------------------------------------------------------------------
func _check_db_wiring() -> void:
	await process_frame
	var db: Node = root.get_node_or_null("DB")
	ok(db != null, "the DB autoload is present in a script run")
	if db == null:
		return
	ok(db.has_method("section"), "DB exposes section()")
	var sec: Dictionary = db.call("section", "traits")
	ok(sec.size() == 16, "DB groups traits.gd into the traits section", "size=%d" % sec.size())
	ok(sec.has("brave") and sec.has("contractor"), "DB carries brave and contractor")
	ok(str(db.call("all_ids", "traits")) == str(Traits.ids()),
		"DB.all_ids('traits') matches ids()")

# ---------------------------------------------------------------------------
# roster parity: the local table is the data table
# ---------------------------------------------------------------------------
func _check_roster_source() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/crew/roster.gd")
	ok(src.find("res://scripts/data/traits.gd") != -1, "roster.gd preloads data/traits.gd")
	ok(src.find("TRAIT_MUTINY") == -1, "roster.gd no longer keeps a private mutiny table")
	ok(src.find("BRAVE_FIGHTER_BONUS") == -1, "roster.gd no longer hardcodes the brave bonus")
	ok(src.find("DRUNKARD_PENALTY") == -1, "roster.gd no longer hardcodes the drunkard penalty")
	ok(src.find("IRON_CONSTITUTION") == -1, "roster.gd no longer hardcodes the iron fraction")

func _check_roster_skill_parity() -> void:
	# fighter = 0.5 * (1 + boarding weight); gunner = 0.5 * (1 - drink weight)
	var fight_errs: Array = []
	var drink_errs: Array = []
	for id in Traits.ids():
		var m: Dictionary = member(String(id))
		var got_f: float = float(roster.effective_skill(m, "fighter"))
		var want_f: float = 0.5 * (1.0 + Traits.weight(String(id), "boarding"))
		if not near(got_f, want_f):
			fight_errs.append("%s fighter %.4f want %.4f" % [id, got_f, want_f])
		var got_d: float = float(roster.effective_skill(m, "gunner"))
		var want_d: float = 0.5 * (1.0 - clampf(Traits.weight(String(id), "drink"), 0.0, 1.0))
		if not near(got_d, want_d):
			drink_errs.append("%s gunner %.4f want %.4f" % [id, got_d, want_d])
	ok_list(fight_errs, "roster fighter matches the data boarding weight for all 16 traits")
	ok_list(drink_errs, "roster gunner matches the data drink weight for all 16 traits")

	# the headline numbers, so a change to the table shows up as a number, not a shrug
	ok(near(float(roster.effective_skill(member("brave"), "fighter")), 0.5 * 1.15),
		"brave fighter is 0.5 * 1.15 through the roster")
	ok(near(float(roster.effective_skill(member("cutthroat"), "fighter")), 0.5 * 1.10),
		"cutthroat fighter is 0.5 * 1.10 through the roster")
	ok(near(float(roster.effective_skill(member("coward"), "fighter")), 0.5 * 0.80),
		"coward fighter is 0.5 * 0.80 through the roster")
	ok(near(float(roster.effective_skill(member("drunkard"), "gunner")), 0.375),
		"drunkard gunner is 0.375 through the roster")
	ok(near(float(roster.effective_skill(member("steady"), "fighter")), 0.5),
		"an unknown trait leaves the fighter alone")

func _check_roster_iron_parity() -> void:
	var errs: Array = []
	for id in Traits.ids():
		var iron: float = Traits.weight(String(id), "iron")
		var frac: float = iron if iron > 0.0 else 1.0
		# the drink weight lands on gunner too, so a drunkard with a lost hand is
		# 0.5 (base) * 0.50 (injury) * 0.75 (drink) = 0.1875
		var drink: float = clampf(Traits.weight(String(id), "drink"), 0.0, 1.0)
		var m: Dictionary = member(String(id), {"injury": "lost_hand"})
		var got: float = float(roster.effective_skill(m, "gunner"))
		var want: float = 0.5 * (1.0 - (1.0 - 0.50) * frac) * (1.0 - drink)
		if not near(got, want):
			errs.append("%s gunner/lost_hand %.4f want %.4f" % [id, got, want])
	ok_list(errs, "roster injury loss matches the data iron fraction for all 16 traits")
	ok(near(float(roster.effective_skill(member("iron_constitution", {"injury": "lost_hand"}), "gunner")), 0.375),
		"iron_constitution turns a 0.50 gunner into 0.375")
	ok(near(float(roster.effective_skill(member("drunkard", {"injury": "lost_hand"}), "gunner")), 0.1875),
		"a drunkard with a lost hand keeps 0.1875, drink and iron multiplying, not adding")

func _check_roster_mutiny_parity() -> void:
	# One head, no gold, full rations: the only difference between two runs is the trait
	# weight, so risk(trait) - risk(steady) must equal 0.02 * weight(trait, "mutiny").
	var base: float = float(roster.mutiny_risk([member("steady")], 0.0, 1.0, 0.0))
	var errs: Array = []
	var ordered: Array = []
	for id in Traits.ids():
		var risk: float = float(roster.mutiny_risk([member(String(id))], 0.0, 1.0, 0.0))
		var want: float = base + MUTINY_STEP * Traits.weight(String(id), "mutiny")
		if not near(risk, want, 0.000000001):
			errs.append("%s risk %.6f want %.6f" % [id, risk, want])
		ordered.append([risk, String(id)])
	ok_list(errs, "roster mutiny risk moves by 0.02 * the data mutiny weight for all 16 traits")
	ordered.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	ok(String(ordered[0][1]) == "mutineer", "the riskiest trait in the roster is mutineer",
		"%s %.6f" % [String(ordered[0][1]), float(ordered[0][0])])
	ok(String(ordered[ordered.size() - 1][1]) == "loyal" or String(ordered[ordered.size() - 1][1]) == "brave",
		"the calmest traits in the roster are loyal and brave",
		String(ordered[ordered.size() - 1][1]))
	# and a mixed crew: one mutineer among four still counts at 0.02 * 0.40 / 4
	var crew: Array = []
	for i in 4:
		crew.append(member("steady" if i < 3 else "mutineer"))
	var mixed: float = float(roster.mutiny_risk(crew, 0.0, 1.0, 0.0))
	ok(near(mixed, base + MUTINY_STEP * Traits.weight("mutineer", "mutiny") / 4.0, 0.000000001),
		"a single mutineer in four moves the risk by a quarter of his weight",
		"%.6f" % mixed)
