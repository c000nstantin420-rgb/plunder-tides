extends SceneTree
## Deck-space fit-out tests: scripts/ship/layout.gd against scripts/data/ships.gd.
## Run: godot --headless --path . --script tests/test_layout.gd

const ShipsDef = preload("res://scripts/data/ships.gd")
const Layout = preload("res://scripts/ship/layout.gd")

const CATS: Array = ["cannon_bays", "crew_berths", "cargo_holds", "cabins", "sail_deck"]
const STAT_KEYS: Array = ["cannon_slots", "crew_max", "cargo", "morale", "speed_mult", "turn_mult", "ration_cap", "prisoner_cap"]
## Contract tier budgets are approximate ("skiff ~5 ... flagship ~38"); the stock fit-out
## has to reproduce the hull's existing crew_max / cargo / cannon_slots, which pins a
## minimum. Bands are [nominal, 2 * nominal] and strictly increasing by tier.
const TIER_NOMINAL: Array = [5, 9, 13, 18, 24, 30, 38]
const TIER_CANNON_CALIBER: Array = [4, 12, 18, 24, 24, 32, 32]

const CREW_PER_BERTH := 3
const CARGO_PER_HOLD := 8
const CANNONS_PER_BAY := 2
const RATIONS_PER_CABIN := 12
const PRISONERS_PER_CABIN := 2
const MORALE_PER_CABIN := 0.03
const MORALE_CAP := 0.15
const SPEED_PER_SAIL := 0.08
const TURN_PER_SAIL := 0.06
const RATION_BASE := 24

var passes: int = 0
var fails: int = 0
var _num_re: RegEx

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
		var shown: Array = errs.slice(0, 4)
		ok(false, name, "errors=%d %s %s" % [errs.size(), str(shown), extra])

func is_int(v) -> bool:
	return typeof(v) == TYPE_INT

func near(a: float, b: float) -> bool:
	return absf(a - b) <= 0.000001

func _run() -> void:
	var ships_i = ShipsDef.new()
	ok(ships_i.has_method("section") and ships_i.has_method("get_defs"), "ships.gd keeps section()/get_defs()")
	ok(String(ships_i.section()) == "ships", "ships.gd section is 'ships'")
	var ships: Dictionary = ships_i.get_defs()
	ok(ships.size() >= 14, "ships loaded", "count=%d" % ships.size())

	_check_module_rules()
	_check_data(ships)
	_check_defaults(ships)
	_check_categories(ships)
	_check_apply(ships)
	_check_can_afford(ships)
	_check_monotonic_sweep(ships)
	_check_skiff_balance(ships)
	_check_edge_defs()
	_print_measured(ships)

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

# ---------------------------------------------------------------------------
# module rules: pure leaf, no autoloads / class_name / prints
# ---------------------------------------------------------------------------
func _check_module_rules() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/ship/layout.gd")
	ok(src != "", "layout.gd source readable")
	ok(src.begins_with("extends RefCounted"), "layout.gd extends RefCounted")
	var decl_errs: Array = []
	var decl_re := RegEx.new()
	decl_re.compile("(?m)^\\s*class_name\\s+")
	if decl_re.search(src) != null:
		decl_errs.append("class_name declaration")
	if src.find("print(") != -1:
		decl_errs.append("print()")
	ok_list(decl_errs, "layout.gd has no class_name and no print()")
	var autoload_hits: Array = []
	for token in ["DB.", "Game.", "Bus.", "Save.", "get_node("]:
		if src.find(token) != -1:
			autoload_hits.append(token)
	ok_list(autoload_hits, "layout.gd touches no autoloads or scene nodes")
	for m in ["_init", "space_total", "used", "apply", "stats", "default_alloc", "can_afford"]:
		ok(src.find("func " + m + "(") != -1, "layout.gd exposes %s()" % m)

# ---------------------------------------------------------------------------
# data: every ship has spaces + space_total, sum matches, tier sized
# ---------------------------------------------------------------------------
func _check_data(ships: Dictionary) -> void:
	var shape_errs: Array = []
	var sum_errs: Array = []
	var budget_errs: Array = []
	var tier_totals: Dictionary = {}
	var tier_ships: Dictionary = {}
	for sid in ships.keys():
		var id: String = String(sid)
		var s: Dictionary = ships[sid]
		if not s.has("spaces") or typeof(s["spaces"]) != TYPE_DICTIONARY:
			shape_errs.append(id + " missing spaces dict")
			continue
		if not s.has("space_total") or typeof(s["space_total"]) != TYPE_INT:
			shape_errs.append(id + " missing int space_total")
			continue
		var sp: Dictionary = s["spaces"]
		if sp.size() != CATS.size():
			shape_errs.append(id + " spaces has %d keys (want %d)" % [sp.size(), CATS.size()])
		var sum: int = 0
		for c in CATS:
			if not sp.has(c):
				shape_errs.append(id + " spaces missing " + c)
				continue
			if typeof(sp[c]) != TYPE_INT or int(sp[c]) < 0:
				shape_errs.append(id + " spaces.%s is %s" % [c, str(sp[c])])
				continue
			sum += int(sp[c])
		var total: int = int(s["space_total"])
		if sum != total:
			sum_errs.append(id + " sum=%d space_total=%d" % [sum, total])
		if total <= 0:
			sum_errs.append(id + " space_total <= 0")
		var tier: int = int(s.get("tier", -1))
		if tier < 0 or tier > 6:
			budget_errs.append(id + " tier out of range")
			continue
		var lo: int = int(TIER_NOMINAL[tier])
		var hi: int = lo * 2
		if total < lo or total > hi:
			budget_errs.append(id + " tier %d spaces=%d outside band %d..%d" % [tier, total, lo, hi])
		if not tier_totals.has(tier):
			tier_totals[tier] = total
		elif int(tier_totals[tier]) != total:
			budget_errs.append(id + " tier %d spaces=%d differs from tier total %d" % [tier, total, int(tier_totals[tier])])
		if not tier_ships.has(tier):
			tier_ships[tier] = []
		tier_ships[tier].append(id)
	ok_list(shape_errs, "ships: spaces dict with all 5 categories as non-negative ints")
	ok_list(sum_errs, "ships: spaces sum equals space_total")
	# same tier = same deck budget, strictly growing by tier
	for t in range(1, 7):
		if tier_totals.has(t - 1) and tier_totals.has(t):
			if int(tier_totals[t]) <= int(tier_totals[t - 1]):
				budget_errs.append("tier %d (%d) not bigger than tier %d (%d)" % [t, int(tier_totals[t]), t - 1, int(tier_totals[t - 1])])
	ok_list(budget_errs, "ships: space_total fits the tier budget and grows by tier", str(tier_totals))

	# layout mirrors the def budget
	var mirror_errs: Array = []
	for sid in ships.keys():
		var s: Dictionary = ships[sid]
		var lay = Layout.new(s)
		if int(lay.space_total()) != int(s.get("space_total", -1)):
			mirror_errs.append("%s space_total()=%d def=%s" % [String(sid), int(lay.space_total()), str(s.get("space_total"))])
		var d: Dictionary = lay.default_alloc()
		if not _dict_same(d, s.get("spaces", {})):
			mirror_errs.append(String(sid) + " default_alloc differs from def spaces")
	ok_list(mirror_errs, "layout: space_total() and default_alloc() mirror the ship def")

func _dict_same(a: Dictionary, b: Dictionary) -> bool:
	if typeof(b) != TYPE_DICTIONARY or a.size() != b.size():
		return false
	for k in a.keys():
		if not b.has(k) or typeof(a[k]) != typeof(b[k]) or a[k] != b[k]:
			return false
	return true

# ---------------------------------------------------------------------------
# default allocation: legal, full, reproduces the hull's old stats
# ---------------------------------------------------------------------------
func _check_defaults(ships: Dictionary) -> void:
	var legal_errs: Array = []
	var stat_errs: Array = []
	var copy_errs: Array = []
	for sid in ships.keys():
		var id: String = String(sid)
		var s: Dictionary = ships[sid]
		var lay = Layout.new(s)
		var total: int = int(lay.space_total())
		var d: Dictionary = lay.default_alloc()
		if not lay.is_legal(d):
			legal_errs.append(id + " default not legal")
		if int(lay.used(d)) != total:
			legal_errs.append(id + " used(default)=%d total=%d" % [int(lay.used(d)), total])
		if not lay.can_afford(d, total):
			legal_errs.append(id + " default not affordable with total")
		if lay.can_afford(d, total - 1):
			legal_errs.append(id + " default affordable with total-1")
		# default_alloc hands out a copy
		var before: Dictionary = lay.default_alloc()
		before["cannon_bays"] = 999
		if not _dict_same(lay.default_alloc(), d):
			copy_errs.append(id + " default_alloc shares state")

		var st: Dictionary = lay.stats(d)
		for k in STAT_KEYS:
			if not st.has(k):
				stat_errs.append(id + " stats missing " + k)
		if stat_errs.size() > 0:
			continue
		var bays: int = int(d["cannon_bays"])
		var berths: int = int(d["crew_berths"])
		var holds: int = int(d["cargo_holds"])
		var cabins: int = int(d["cabins"])
		var old_crew: int = int(s["crew_max"])
		var old_cargo: int = int(s["cargo"])
		var old_slots: int = int(s["cannon_slots"])
		var want_slots: int = mini(bays * CANNONS_PER_BAY, old_slots)
		if int(st["crew_max"]) != berths * CREW_PER_BERTH:
			stat_errs.append(id + " crew_max %s != berths*3" % str(st["crew_max"]))
		if int(st["crew_max"]) < old_crew:
			stat_errs.append(id + " crew_max %d < old %d" % [int(st["crew_max"]), old_crew])
		if int(st["cargo"]) != holds * CARGO_PER_HOLD:
			stat_errs.append(id + " cargo %s != holds*8" % str(st["cargo"]))
		if int(st["cargo"]) < old_cargo:
			stat_errs.append(id + " cargo %d < old %d" % [int(st["cargo"]), old_cargo])
		if int(st["cannon_slots"]) != want_slots:
			stat_errs.append(id + " cannon_slots %s != min(bays*2, %d)" % [str(st["cannon_slots"]), old_slots])
		if int(st["cannon_slots"]) < old_slots:
			stat_errs.append(id + " cannon_slots %d < old %d" % [int(st["cannon_slots"]), old_slots])
		if int(st["cannon_slots"]) > old_slots:
			stat_errs.append(id + " cannon_slots %d > hull cap %d" % [int(st["cannon_slots"]), old_slots])
		if bays * CANNONS_PER_BAY < old_slots:
			stat_errs.append(id + " cannon_bays*2 < old cannon_slots")
		if berths * CREW_PER_BERTH < old_crew:
			stat_errs.append(id + " crew_berths*3 < old crew_max")
		if holds * CARGO_PER_HOLD < old_cargo:
			stat_errs.append(id + " cargo_holds*8 < old cargo")
		if not near(float(st["speed_mult"]), 1.0):
			stat_errs.append(id + " default speed_mult %s != 1.0" % str(st["speed_mult"]))
		if not near(float(st["turn_mult"]), 1.0):
			stat_errs.append(id + " default turn_mult %s != 1.0" % str(st["turn_mult"]))
		if not is_int(st["morale"]) and not (typeof(st["morale"]) == TYPE_FLOAT and float(st["morale"]) >= 0.0 and float(st["morale"]) <= MORALE_CAP + 0.0001):
			stat_errs.append(id + " default morale out of range " + str(st["morale"]))
		if int(st["ration_cap"]) != RATION_BASE + cabins * RATIONS_PER_CABIN:
			stat_errs.append(id + " ration_cap " + str(st["ration_cap"]))
		if int(st["prisoner_cap"]) != cabins * PRISONERS_PER_CABIN:
			stat_errs.append(id + " prisoner_cap " + str(st["prisoner_cap"]))
		# the def's own frozen fields must still be there and unchanged in type
		for k in ["hull", "crew_max", "cargo", "speed", "turn", "cannon_slots", "cannon_max", "cost", "renown"]:
			if not s.has(k):
				stat_errs.append(id + " def lost field " + k)
	ok_list(legal_errs, "default alloc: sums to space_total, legal, exactly affordable")
	ok_list(copy_errs, "default_alloc() returns a fresh copy each call")
	ok_list(stat_errs, "stats(default): crew_max/cargo/cannon_slots follow the formulas and cover the old hull values")

# ---------------------------------------------------------------------------
# every category at its max
# ---------------------------------------------------------------------------
func _check_categories(ships: Dictionary) -> void:
	var errs: Array = []
	var hull_errs: Array = []
	for sid in ships.keys():
		var id: String = String(sid)
		var s: Dictionary = ships[sid]
		var lay = Layout.new(s)
		var total: int = int(lay.space_total())
		var old_slots: int = int(s["cannon_slots"])

		# all spaces on one category, for every category
		for c in CATS:
			var alloc: Dictionary = _blank_alloc()
			alloc[c] = total
			if int(lay.used(alloc)) != total:
				errs.append(id + " max " + c + " used mismatch")
			if not lay.is_legal(alloc):
				errs.append(id + " max " + c + " illegal")
			var applied: Dictionary = lay.apply(alloc)
			if not _dict_same(applied, alloc):
				errs.append(id + " max " + c + " not kept by apply")
			var st: Dictionary = lay.stats(alloc)
			match c:
				"cannon_bays":
					if int(st["cannon_slots"]) != mini(total * CANNONS_PER_BAY, old_slots):
						errs.append(id + " all cannon_bays slots=%s" % str(st["cannon_slots"]))
					if int(st["crew_max"]) != 0 or int(st["cargo"]) != 0:
						errs.append(id + " all cannon_bays leaks other stats")
					if float(st["speed_mult"]) != 1.0:
						errs.append(id + " all cannon_bays speed_mult")
				"crew_berths":
					if int(st["crew_max"]) != total * CREW_PER_BERTH:
						errs.append(id + " all crew_berths crew_max=%s" % str(st["crew_max"]))
					if int(st["cargo"]) != 0 or int(st["cannon_slots"]) != 0:
						errs.append(id + " all crew_berths leaks other stats")
				"cargo_holds":
					if int(st["cargo"]) != total * CARGO_PER_HOLD:
						errs.append(id + " all cargo_holds cargo=%s" % str(st["cargo"]))
					if int(st["crew_max"]) != 0 or int(st["cannon_slots"]) != 0:
						errs.append(id + " all cargo_holds leaks other stats")
				"cabins":
					if not near(float(st["morale"]), minf(MORALE_CAP, float(total) * MORALE_PER_CABIN)):
						errs.append(id + " all cabins morale=%s" % str(st["morale"]))
					if int(st["ration_cap"]) != RATION_BASE + total * RATIONS_PER_CABIN:
						errs.append(id + " all cabins ration_cap=%s" % str(st["ration_cap"]))
					if int(st["prisoner_cap"]) != total * PRISONERS_PER_CABIN:
						errs.append(id + " all cabins prisoner_cap=%s" % str(st["prisoner_cap"]))
					if int(st["crew_max"]) != 0 or int(st["cargo"]) != 0:
						errs.append(id + " all cabins leaks other stats")
				"sail_deck":
					if not near(float(st["speed_mult"]), 1.0 + float(total) * SPEED_PER_SAIL):
						errs.append(id + " all sail_deck speed_mult=%s" % str(st["speed_mult"]))
					if not near(float(st["turn_mult"]), 1.0 + float(total) * TURN_PER_SAIL):
						errs.append(id + " all sail_deck turn_mult=%s" % str(st["turn_mult"]))
					if int(st["crew_max"]) != 0 or int(st["cargo"]) != 0 or int(st["cannon_slots"]) != 0:
						errs.append(id + " all sail_deck leaks other stats")

		# hull hard limits hold for every allocation
		var rng := RandomNumberGenerator.new()
		rng.seed = 4200 + total * 31
		for i in 60:
			var alloc: Dictionary = _blank_alloc()
			var left: int = total
			for c in CATS:
				var n: int = rng.randi_range(0, left)
				alloc[c] = n
				left -= n
			if rng.randf() < 0.5 and total > 0:
				alloc[CATS[rng.randi_range(0, CATS.size() - 1)]] += rng.randi_range(1, 3)
			var st2: Dictionary = lay.stats(alloc)
			if int(st2["cannon_slots"]) > old_slots:
				hull_errs.append(id + " allocation %s gives cannon_slots %d > hull %d" % [str(alloc), int(st2["cannon_slots"]), old_slots])
			if int(st2["cannon_slots"]) > total * CANNONS_PER_BAY:
				hull_errs.append(id + " cannon_slots above bays*2")
			if float(st2["morale"]) > MORALE_CAP + 0.0001:
				hull_errs.append(id + " morale above cap " + str(st2["morale"]))
			if int(st2["crew_max"]) > total * CREW_PER_BERTH:
				hull_errs.append(id + " crew_max above budget")
			if int(st2["cargo"]) > total * CARGO_PER_HOLD:
				hull_errs.append(id + " cargo above budget")
			if float(st2["speed_mult"]) < 1.0 or float(st2["turn_mult"]) < 1.0:
				hull_errs.append(id + " speed/turn mult below 1.0")
			if not _dict_same(lay.apply(alloc), lay.apply(lay.apply(alloc))):
				hull_errs.append(id + " apply not idempotent on " + str(alloc))
	ok_list(errs, "category maxima: all spaces in one category produce the expected stats")
	ok_list(hull_errs, "hull caps: cannon_slots/cannon_bays/morale limits hold for random allocations")

# ---------------------------------------------------------------------------
# apply(): rejects or clamps illegal input, never returns an illegal dict
# ---------------------------------------------------------------------------
func _check_apply(ships: Dictionary) -> void:
	var reject_errs: Array = []
	var clamp_errs: Array = []
	for sid in ships.keys():
		var id: String = String(sid)
		var s: Dictionary = ships[sid]
		var lay = Layout.new(s)
		var total: int = int(lay.space_total())
		var d: Dictionary = lay.default_alloc()

		# over budget in one category
		var over: Dictionary = _blank_alloc()
		over["cannon_bays"] = total + 5
		var r_over: Dictionary = _check_result(lay.apply(over), total, id, "over", reject_errs)
		if int(r_over.get("cannon_bays", -1)) != total:
			clamp_errs.append(id + " over total clamped cannon_bays=%s total=%d" % [str(r_over.get("cannon_bays")), total])

		# over budget spread across categories, later categories get clamped to 0
		var spread: Dictionary = _blank_alloc()
		spread["cannon_bays"] = total
		spread["crew_berths"] = 2
		spread["cabins"] = 3
		var r_spread: Dictionary = _check_result(lay.apply(spread), total, id, "spread", reject_errs)
		if int(r_spread.get("cannon_bays", -1)) != total or int(r_spread.get("crew_berths", -1)) != 0 or int(r_spread.get("cabins", -1)) != 0:
			clamp_errs.append(id + " spread clamp wrong " + str(r_spread))

		# partial budget: keep only what fits in category order
		if total >= 4:
			var part: Dictionary = _blank_alloc()
			part["crew_berths"] = total - 2
			part["cargo_holds"] = 5
			part["cabins"] = 1
			var r_part: Dictionary = _check_result(lay.apply(part), total, id, "partial", reject_errs)
			if int(r_part.get("crew_berths", -1)) != total - 2 or int(r_part.get("cargo_holds", -1)) != 2 or int(r_part.get("cabins", -1)) != 0:
				clamp_errs.append(id + " partial clamp wrong " + str(r_part))

		# negatives and junk types are dropped
		var junk: Dictionary = {
			"cannon_bays": -3,
			"crew_berths": "4",
			"cargo_holds": true,
			"cabins": null,
			"sail_deck": [1, 2]
		}
		var r_junk: Dictionary = _check_result(lay.apply(junk), total, id, "junk", reject_errs)
		for c in CATS:
			if int(r_junk.get(c, -1)) != 0:
				clamp_errs.append(id + " junk kept %s=%s" % [c, str(r_junk.get(c))])

		# non-integral float is floored, integral float accepted as an int
		var fl: Dictionary = {"cannon_bays": 1.9, "crew_berths": 2.0, "cargo_holds": -0.5}
		var r_fl: Dictionary = _check_result(lay.apply(fl), total, id, "float", reject_errs)
		if int(r_fl.get("cannon_bays", -1)) > 1 or int(r_fl.get("cargo_holds", -1)) != 0:
			clamp_errs.append(id + " float clamp wrong " + str(r_fl))
		if int(r_fl.get("crew_berths", -1)) != (2 if total >= 2 else total):
			clamp_errs.append(id + " integral float not accepted " + str(r_fl))

		# unknown keys are dropped, known ones kept
		var unk: Dictionary = {"gold": 7, "spaces": 3, "cannon_bays": 1, "crew_berths": 1}
		var r_unk: Dictionary = _check_result(lay.apply(unk), total, id, "unknown", reject_errs)
		if r_unk.has("gold") or r_unk.has("spaces"):
			clamp_errs.append(id + " unknown keys survived " + str(r_unk))
		if int(r_unk.get("cannon_bays", -1)) != 1:
			clamp_errs.append(id + " known key lost next to unknown " + str(r_unk))

		# default goes through apply() untouched
		if not _dict_same(lay.apply(d), d):
			clamp_errs.append(id + " apply(default) changed the default")

		# empty allocation is legal and zero
		var r_empty: Dictionary = _check_result(lay.apply({}), total, id, "empty", reject_errs)
		if int(lay.used(r_empty)) != 0:
			clamp_errs.append(id + " empty alloc used != 0")

		# apply is idempotent and used() agrees with the result
		for probe in [over, spread, junk, fl, unk, d, _blank_alloc()]:
			var once: Dictionary = lay.apply(probe)
			var twice: Dictionary = lay.apply(once)
			if not _dict_same(once, twice):
				clamp_errs.append(id + " apply not idempotent for " + str(probe))
			if int(lay.used(once)) != _sum_cats(once):
				clamp_errs.append(id + " used() disagrees with apply() for " + str(probe))
			if int(lay.used(once)) > total:
				clamp_errs.append(id + " apply over budget for " + str(probe))

	ok_list(reject_errs, "apply(): always returns exactly the 5 categories as non-negative ints within the budget")
	ok_list(clamp_errs, "apply(): clamps over-budget sums and rejects negatives, non-ints and unknown keys")

	# deterministic fuzz over junk shapes on the skiff and the flagship
	var fuzz_errs: Array = []
	var fuzz_targets: Array = ["skiff", "flagship"]
	for sid in fuzz_targets:
		var s: Dictionary = ships.get(sid, {})
		var lay = Layout.new(s)
		var total: int = int(lay.space_total())
		var rng := RandomNumberGenerator.new()
		rng.seed = 9001
		var keys_pool: Array = CATS + ["gold", "hull", "", "cannon_bay", "SPACES", "spaces"]
		var vals_pool: Array = [-9, -1, 0, 1, 2, 3, 7, 999, total + 4, 1.5, 2.0, -0.5, 0.0, 1e9, NAN, INF, "3", "x", true, false, null, [1], {"a": 1}]
		for i in 300:
			var probe: Dictionary = {}
			var count: int = rng.randi_range(0, 6)
			for j in count:
				probe[keys_pool[rng.randi_range(0, keys_pool.size() - 1)]] = vals_pool[rng.randi_range(0, vals_pool.size() - 1)]
			var res: Dictionary = lay.apply(probe)
			if res.size() != CATS.size():
				fuzz_errs.append(sid + " fuzz size " + str(res))
			var sum: int = 0
			for c in CATS:
				if not res.has(c):
					fuzz_errs.append(sid + " fuzz missing " + c)
					continue
				if typeof(res[c]) != TYPE_INT or int(res[c]) < 0:
					fuzz_errs.append(sid + " fuzz bad value %s=%s" % [c, str(res[c])])
					continue
				sum += int(res[c])
			if sum > total:
				fuzz_errs.append(sid + " fuzz sum %d > %d" % [sum, total])
			if not lay.is_legal(res):
				fuzz_errs.append(sid + " fuzz result not legal " + str(res) + " from " + str(probe))
			var st: Dictionary = lay.stats(res)
			for k in STAT_KEYS:
				if not st.has(k):
					fuzz_errs.append(sid + " fuzz stats missing " + k)
			if int(st.get("cannon_slots", 999)) > int(s.get("cannon_slots", 0)):
				fuzz_errs.append(sid + " fuzz cannon_slots above hull cap")
	ok_list(fuzz_errs, "apply()/stats(): 600 junk allocations never produce an illegal dict", "targets=%s" % str(fuzz_targets))

func _check_result(res: Dictionary, total: int, id: String, tag: String, errs: Array) -> Dictionary:
	if typeof(res) != TYPE_DICTIONARY:
		errs.append(id + " " + tag + " result not a dict")
		return {}
	if res.size() != CATS.size():
		errs.append(id + " " + tag + " result has %d keys" % res.size())
	var sum: int = 0
	for c in CATS:
		if not res.has(c):
			errs.append(id + " " + tag + " missing " + c)
			continue
		if typeof(res[c]) != TYPE_INT or int(res[c]) < 0:
			errs.append(id + " " + tag + " bad " + c + "=" + str(res[c]))
			continue
		sum += int(res[c])
	for k in res.keys():
		if not CATS.has(k):
			errs.append(id + " " + tag + " stray key " + String(k))
	if sum > total:
		errs.append(id + " " + tag + " sum %d > %d" % [sum, total])
	return res

func _blank_alloc() -> Dictionary:
	return {"cannon_bays": 0, "crew_berths": 0, "cargo_holds": 0, "cabins": 0, "sail_deck": 0}

func _sum_cats(alloc: Dictionary) -> int:
	var n: int = 0
	for c in CATS:
		n += int(alloc.get(c, 0))
	return n

# ---------------------------------------------------------------------------
# can_afford()
# ---------------------------------------------------------------------------
func _check_can_afford(ships: Dictionary) -> void:
	var errs: Array = []
	for sid in ships.keys():
		var id: String = String(sid)
		var s: Dictionary = ships[sid]
		var lay = Layout.new(s)
		var total: int = int(lay.space_total())
		var d: Dictionary = lay.default_alloc()
		if not lay.can_afford(d, total):
			errs.append(id + " full default not affordable at total")
		if lay.can_afford(d, total - 1):
			errs.append(id + " full default affordable at total-1")
		if not lay.can_afford(d, total + 10):
			errs.append(id + " full default not affordable at total+10")
		var empty: Dictionary = {}
		if not lay.can_afford(empty, 0):
			errs.append(id + " empty alloc not affordable at 0")
		if lay.can_afford(d, 0):
			errs.append(id + " full default affordable at 0")
		if not lay.can_afford(empty, total):
			errs.append(id + " empty alloc not affordable at total")
		if lay.can_afford(d, -1):
			errs.append(id + " full default affordable with -1 spaces")
		# used() > hull_spaces must be false even when the raw alloc is over budget
		var over: Dictionary = _blank_alloc()
		over["cannon_bays"] = total + 1
		if lay.can_afford(over, total):
			errs.append(id + " over-budget alloc reported affordable")
		if not lay.can_afford(over, total + 1):
			errs.append(id + " over-budget alloc not affordable at total+1")
		# junk inflating the dict must not make a legal allocation unaffordable
		var junk: Dictionary = {"gold": 999, "cabins": -4, "cannon_bays": 1}
		if not lay.can_afford(junk, 1):
			errs.append(id + " junk keys inflated used()")
		if int(lay.used(junk)) != 1:
			errs.append(id + " used() over junk = %d" % int(lay.used(junk)))
		# every prefix of the default allocation is affordable at its own size
		var partial: Dictionary = _blank_alloc()
		var acc: int = 0
		for c in CATS:
			partial[c] = int(d[c])
			acc += int(d[c])
			if not lay.can_afford(partial, acc):
				errs.append(id + " prefix through %s not affordable at %d" % [c, acc])
			if acc > 0 and lay.can_afford(partial, acc - 1):
				errs.append(id + " prefix through %s affordable below its own use %d" % [c, acc])
	ok_list(errs, "can_afford(): true exactly when used(alloc) <= hull_spaces")

# ---------------------------------------------------------------------------
# monotonicity sweeps: one more space of a category never lowers its stat
# ---------------------------------------------------------------------------
func _check_monotonic_sweep(ships: Dictionary) -> void:
	var errs: Array = []
	for sid in ships.keys():
		var id: String = String(sid)
		var s: Dictionary = ships[sid]
		var lay = Layout.new(s)
		var total: int = int(lay.space_total())
		var old_slots: int = int(s["cannon_slots"])
		var prev_slots: int = -1
		var prev_crew: int = -1
		var prev_cargo: int = -1
		var prev_morale: float = -1.0
		var prev_speed: float = -1.0
		var prev_turn: float = -1.0
		var prev_ration: int = -1
		var prev_prison: int = -1
		for k in range(0, total + 1):
			var a_guns: Dictionary = _blank_alloc()
			a_guns["cannon_bays"] = k
			var a_crew: Dictionary = _blank_alloc()
			a_crew["crew_berths"] = k
			var a_cargo: Dictionary = _blank_alloc()
			a_cargo["cargo_holds"] = k
			var a_cabin: Dictionary = _blank_alloc()
			a_cabin["cabins"] = k
			var a_sail: Dictionary = _blank_alloc()
			a_sail["sail_deck"] = k
			for probe in [a_guns, a_crew, a_cargo, a_cabin, a_sail]:
				if not lay.is_legal(probe):
					errs.append(id + " sweep alloc illegal at k=%d %s" % [k, str(probe)])
			var g: Dictionary = lay.stats(a_guns)
			var c: Dictionary = lay.stats(a_crew)
			var h: Dictionary = lay.stats(a_cargo)
			var ca: Dictionary = lay.stats(a_cabin)
			var sa: Dictionary = lay.stats(a_sail)
			var cur_slots: int = int(g["cannon_slots"])
			var cur_crew: int = int(c["crew_max"])
			var cur_cargo: int = int(h["cargo"])
			var cur_morale: float = float(ca["morale"])
			var cur_speed: float = float(sa["speed_mult"])
			var cur_turn: float = float(sa["turn_mult"])
			var cur_ration: int = int(ca["ration_cap"])
			var cur_prison: int = int(ca["prisoner_cap"])
			if cur_slots < prev_slots:
				errs.append(id + " cannon_slots dropped at bays=%d" % k)
			if cur_slots > old_slots:
				errs.append(id + " cannon_slots above hull cap at bays=%d" % k)
			if cur_crew < prev_crew or cur_crew != k * CREW_PER_BERTH:
				errs.append(id + " crew_max not monotone at berths=%d (%d)" % [k, cur_crew])
			if cur_cargo < prev_cargo or cur_cargo != k * CARGO_PER_HOLD:
				errs.append(id + " cargo not monotone at holds=%d (%d)" % [k, cur_cargo])
			if cur_morale < prev_morale - 0.0001:
				errs.append(id + " morale dropped at cabins=%d" % k)
			if cur_ration < prev_ration or cur_ration != RATION_BASE + k * RATIONS_PER_CABIN:
				errs.append(id + " ration_cap not monotone at cabins=%d" % k)
			if cur_prison < prev_prison or cur_prison != k * PRISONERS_PER_CABIN:
				errs.append(id + " prisoner_cap not monotone at cabins=%d" % k)
			if cur_speed < prev_speed - 0.0001 or not near(cur_speed, 1.0 + float(k) * SPEED_PER_SAIL):
				errs.append(id + " speed_mult not monotone at sail=%d (%s)" % [k, str(cur_speed)])
			if cur_turn < prev_turn - 0.0001 or not near(cur_turn, 1.0 + float(k) * TURN_PER_SAIL):
				errs.append(id + " turn_mult not monotone at sail=%d (%s)" % [k, str(cur_turn)])
			prev_slots = cur_slots
			prev_crew = cur_crew
			prev_cargo = cur_cargo
			prev_morale = cur_morale
			prev_speed = cur_speed
			prev_turn = cur_turn
			prev_ration = cur_ration
			prev_prison = cur_prison

		# trading one hold for one space of another category: the raised stat never falls
		var base: Dictionary = lay.default_alloc()
		var base_st: Dictionary = lay.stats(base)
		for c in ["cannon_bays", "crew_berths", "cabins", "sail_deck"]:
			if int(base["cargo_holds"]) < 1:
				continue
			var moved: Dictionary = base.duplicate(true)
			moved["cargo_holds"] = int(moved["cargo_holds"]) - 1
			moved[c] = int(moved[c]) + 1
			if not lay.is_legal(moved):
				errs.append(id + " trade to %s illegal" % c)
				continue
			var mst: Dictionary = lay.stats(moved)
			match c:
				"cannon_bays":
					if int(mst["cannon_slots"]) < int(base_st["cannon_slots"]):
						errs.append(id + " more cannon_bays lowered cannon_slots")
				"crew_berths":
					if int(mst["crew_max"]) < int(base_st["crew_max"]):
						errs.append(id + " more crew_berths lowered crew_max")
				"cabins":
					if float(mst["morale"]) < float(base_st["morale"]) - 0.0001:
						errs.append(id + " more cabins lowered morale")
					if int(mst["ration_cap"]) < int(base_st["ration_cap"]):
						errs.append(id + " more cabins lowered ration_cap")
					if int(mst["prisoner_cap"]) < int(base_st["prisoner_cap"]):
						errs.append(id + " more cabins lowered prisoner_cap")
				"sail_deck":
					if float(mst["speed_mult"]) < float(base_st["speed_mult"]) - 0.0001:
						errs.append(id + " more sail_deck lowered speed_mult")
					if float(mst["turn_mult"]) < float(base_st["turn_mult"]) - 0.0001:
						errs.append(id + " more sail_deck lowered turn_mult")
	ok_list(errs, "monotonicity: each extra space never lowers its own stat, hull caps hold at every k")

# ---------------------------------------------------------------------------
# balance: a tier-0 skiff cannot buy its way past its caliber ceiling
# ---------------------------------------------------------------------------
func _check_skiff_balance(ships: Dictionary) -> void:
	ok(ships.has("skiff"), "ships has a skiff")
	if not ships.has("skiff"):
		return
	var sk: Dictionary = ships["skiff"]
	var lay = Layout.new(sk)
	var total: int = int(lay.space_total())
	var old_slots: int = int(sk["cannon_slots"])
	var caliber_cap: int = int(sk["cannon_max"])
	var errs: Array = []

	if int(sk["tier"]) != 0:
		errs.append("skiff tier %s" % str(sk["tier"]))
	if caliber_cap != int(TIER_CANNON_CALIBER[0]):
		errs.append("skiff cannon_max %d != %d" % [caliber_cap, int(TIER_CANNON_CALIBER[0])])

	# every last space on gun bays
	var guns: Dictionary = _blank_alloc()
	guns["cannon_bays"] = total
	var st: Dictionary = lay.stats(guns)
	if not lay.is_legal(guns):
		errs.append("all-bay skiff alloc illegal")
	if int(lay.used(guns)) != total:
		errs.append("all-bay skiff used %d != %d" % [int(lay.used(guns)), total])
	if int(st["cannon_slots"]) > old_slots:
		errs.append("gun-platform skiff fits %d cannons, hull cap is %d" % [int(st["cannon_slots"]), old_slots])
	if int(st["cannon_slots"]) != mini(total * CANNONS_PER_BAY, old_slots):
		errs.append("gun-platform skiff slots %d != min(%d, %d)" % [int(st["cannon_slots"]), total * CANNONS_PER_BAY, old_slots])
	if int(st["cannon_slots"]) > 1:
		errs.append("skiff can mount %d cannons" % int(st["cannon_slots"]))
	# and there is no fit-out path to a bigger gun: stats() exposes no caliber, the hull's
	# cannon_max is the ceiling, and a gun-platform skiff still trails a sloop broadside
	if int(st["crew_max"]) != 0 or int(st["cargo"]) != 0:
		errs.append("gun-platform skiff still carries crew/cargo")
	if ships.has("sloop_a"):
		var sl: Dictionary = ships["sloop_a"]
		var sl_st: Dictionary = Layout.new(sl).stats(Layout.new(sl).default_alloc())
		if int(st["cannon_slots"]) >= int(sl_st["cannon_slots"]):
			errs.append("gun-platform skiff (%d) matches a sloop broadside (%d)" % [int(st["cannon_slots"]), int(sl_st["cannon_slots"])])
		if caliber_cap >= int(sl["cannon_max"]):
			errs.append("skiff caliber %d not below sloop %d" % [caliber_cap, int(sl["cannon_max"])])
	# a skiff fit for hauling or boarding is still a skiff: max crew < sloop stock crew
	var full_crew: Dictionary = _blank_alloc()
	full_crew["crew_berths"] = total
	var fst: Dictionary = lay.stats(full_crew)
	if int(fst["crew_max"]) >= int(sk["crew_max"]) * 4:
		errs.append("skiff crew_max %d grows out of proportion" % int(fst["crew_max"]))
	# tier ladder of calibers stays frozen
	for t in range(0, 7):
		var seen: Array = []
		for sid in ships.keys():
			var s: Dictionary = ships[sid]
			if int(s.get("tier", -1)) == t:
				seen.append(int(s.get("cannon_max", -1)))
		if seen.size() < 2:
			errs.append("tier %d has %d ships" % [t, seen.size()])
		for cm in seen:
			if cm != int(TIER_CANNON_CALIBER[t]):
				errs.append("tier %d cannon_max %d != %d" % [t, int(cm), int(TIER_CANNON_CALIBER[t])])
	ok_list(errs, "balance: tier-0 skiff on all cannon_bays stays at 1 gun of at most a %d-pdr" % caliber_cap, "skiff_max_slots=%d caliber_cap=%d" % [int(st["cannon_slots"]), caliber_cap])

# ---------------------------------------------------------------------------
# odd defs: missing spaces, junk spaces, inconsistent space_total
# ---------------------------------------------------------------------------
func _check_edge_defs() -> void:
	var errs: Array = []
	# no spaces at all
	var bare = Layout.new({"id": "bare", "cannon_slots": 4})
	if int(bare.space_total()) != 0:
		errs.append("bare space_total=%d" % int(bare.space_total()))
	var d0: Dictionary = bare.default_alloc()
	if not _dict_same(d0, _blank_alloc()):
		errs.append("bare default not zeros " + str(d0))
	var st0: Dictionary = bare.stats(d0)
	if int(st0["cannon_slots"]) != 0 or int(st0["crew_max"]) != 0 or int(st0["cargo"]) != 0:
		errs.append("bare stats not zero " + str(st0))
	if not near(float(st0["speed_mult"]), 1.0) or not near(float(st0["turn_mult"]), 1.0):
		errs.append("bare multipliers not 1.0")
	if int(st0["ration_cap"]) != RATION_BASE or int(st0["prisoner_cap"]) != 0 or float(st0["morale"]) != 0.0:
		errs.append("bare cabin stats wrong " + str(st0))
	if not bare.can_afford({}, 0) or not bare.can_afford(_blank_alloc(), 0):
		errs.append("bare can_afford rejected an empty allocation at 0 spaces")
	if bare.can_afford({"cannon_bays": 1}, 0):
		errs.append("bare can_afford accepted a space it does not have")
	# space_total derived from spaces when the key is absent
	var derived = Layout.new({"spaces": {"cannon_bays": 2, "crew_berths": 1, "cargo_holds": 1}})
	if int(derived.space_total()) != 4:
		errs.append("derived space_total=%d" % int(derived.space_total()))
	# junk values inside spaces become 0 (floats floored)
	var messy = Layout.new({"spaces": {"cannon_bays": -3, "crew_berths": "2", "cargo_holds": 2.9, "cabins": null, "sail_deck": true}})
	if int(messy.space_total()) != 2:
		errs.append("messy space_total=%d" % int(messy.space_total()))
	var md: Dictionary = messy.default_alloc()
	if int(md["cannon_bays"]) != 0 or int(md["crew_berths"]) != 0 or int(md["cargo_holds"]) != 2 or int(md["cabins"]) != 0 or int(md["sail_deck"]) != 0:
		errs.append("messy default " + str(md))
	if not messy.is_legal(md):
		errs.append("messy default illegal")
	# def with space_total smaller than its stock fit-out: budget grows so the stock is legal
	var skew = Layout.new({"space_total": 2, "spaces": {"cannon_bays": 2, "crew_berths": 2}})
	if int(skew.space_total()) < 4:
		errs.append("skew budget %d < stock sum 4" % int(skew.space_total()))
	var sd: Dictionary = skew.default_alloc()
	if not skew.is_legal(sd) or int(skew.used(sd)) != int(skew.space_total()):
		errs.append("skew default not a full legal allocation")
	# spaces handed out as a non-dict
	var weird = Layout.new({"spaces": 5, "space_total": 5})
	if int(weird.space_total()) != 5:
		errs.append("weird space_total=%d" % int(weird.space_total()))
	if int(weird.used(weird.default_alloc())) != 0:
		errs.append("weird default not empty")
	# layout must not keep a reference to the caller's def
	var src: Dictionary = {"spaces": {"cannon_bays": 2, "crew_berths": 1, "cargo_holds": 1}, "space_total": 4}
	var keep = Layout.new(src)
	src["spaces"]["cannon_bays"] = 99
	src["cannon_slots"] = 0
	if int(keep.default_alloc()["cannon_bays"]) != 2 or int(keep.space_total()) != 4:
		errs.append("layout keeps a live reference to the def")
	ok_list(errs, "edge defs: missing/junk spaces and inconsistent space_total degrade safely")

# ---------------------------------------------------------------------------
# measured numbers, printed per tier
# ---------------------------------------------------------------------------
func _print_measured(ships: Dictionary) -> void:
	var by_tier: Dictionary = {}
	for sid in ships.keys():
		var s: Dictionary = ships[sid]
		var t: int = int(s.get("tier", -1))
		if not by_tier.has(t):
			by_tier[t] = []
		by_tier[t].append(String(sid))
	print("MEASURED ship           tier spaces crew_max( old) cargo( old) cannon_slots( old)")
	var totals_ok: bool = true
	for t in range(0, 7):
		if not by_tier.has(t):
			totals_ok = false
			continue
		var ids: Array = by_tier[t]
		ids.sort()
		for sid in ids:
			var s: Dictionary = ships[sid]
			var lay = Layout.new(s)
			var st: Dictionary = lay.stats(lay.default_alloc())
			print("MEASURED %-16s %d    %2d     %2d (%2d)     %3d (%3d)     %2d (%2d)" % [
				sid, t, int(lay.space_total()),
				int(st["crew_max"]), int(s["crew_max"]),
				int(st["cargo"]), int(s["cargo"]),
				int(st["cannon_slots"]), int(s["cannon_slots"])])
		var first: Dictionary = ships[ids[0]]
		print("TIER %d  ships=%d  spaces=%d  (nominal ~%d)  armament_ceiling=%d-pdr" % [
			t, ids.size(), int(Layout.new(first).space_total()), int(TIER_NOMINAL[t]), int(first["cannon_max"])])
	ok(totals_ok, "measured: tiers 0..6 all present in the output table")
