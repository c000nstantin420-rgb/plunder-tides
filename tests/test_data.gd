extends SceneTree
## Schema, content and balance validation for the scripts/data/*.gd definition files.
## Run: godot --headless --path . --script tests/test_data.gd

const ShipsDef = preload("res://scripts/data/ships.gd")
const CannonsDef = preload("res://scripts/data/cannons.gd")
const GoodsDef = preload("res://scripts/data/goods.gd")
const CrewArchDef = preload("res://scripts/data/crew_archetypes.gd")
const UpgradesDef = preload("res://scripts/data/upgrades.gd")
const NavyTiersDef = preload("res://scripts/data/navy_tiers.gd")

const SHIP_MIN := 14
const CANNON_MIN := 11
const GOOD_MIN := 16
const CREW_MIN := 10
const UPGRADE_MIN := 10
const NAVY_MIN := 5

const TIER_RENOWN := [0, 20, 80, 250, 700, 1600, 3200]
const TIER_CANNON_MAX := [4, 12, 18, 24, 24, 32, 32]
const TIER_LENGTH := [[6.0, 12.0], [12.0, 22.0], [20.0, 30.0], [30.0, 45.0], [40.0, 56.0], [50.0, 70.0], [65.0, 90.0]]
const TIER_MASTS := [[1, 1], [1, 2], [2, 2], [2, 3], [3, 3], [3, 4], [3, 4]]

const CANNON_KINDS := ["round", "chain", "grape", "heated", "mortar", "swivel"]
const ROUND_CALIBERS := [4, 6, 12, 18, 24, 32]
const CHAIN_CALIBERS := [8, 16]
const GRAPE_CALIBERS := [8, 12]
const GOOD_CATS := ["food", "stock", "property", "contraband", "luxury"]
const SKILLS := ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]
const ARCHETYPES := ["deckhand", "gunner", "navigator", "carpenter", "cook", "surgeon", "bosun", "pilot", "fighter", "quartermaster", "stowaway", "foreman"]
const APPLIES := ["ship", "ship_cannon", "crew"]
const SHIP_EFFECTS := {
	"hull": [1.0, 400.0], "speed": [0.05, 3.0], "turn": [0.02, 0.5], "sail": [0.01, 0.3],
	"cargo": [1.0, 40.0], "crew_max": [1.0, 24.0], "cannon_slots": [1.0, 12.0],
	"pump": [0.02, 0.5], "leak_resist": [0.02, 0.5], "board_bonus": [0.02, 0.5], "repair": [0.02, 0.5]
}
const CANNON_EFFECTS := {
	"damage": [0.5, 10.0], "reload": [-2.0, -0.05], "range": [5.0, 100.0], "spread": [-2.0, -0.05]
}
const CREW_EFFECTS := {
	"morale": [0.01, 0.3], "heal_rate": [0.02, 0.5], "wage": [-4.0, -0.1]
}
const NAVY_WANTED := {"watch": 20.0, "cutter_patrol": 45.0, "hunter_fleet": 60.0, "squadron": 80.0, "admiral": 100.0}
const DATA_FILES := [
	"res://scripts/data/ships.gd",
	"res://scripts/data/cannons.gd",
	"res://scripts/data/goods.gd",
	"res://scripts/data/crew_archetypes.gd",
	"res://scripts/data/upgrades.gd",
	"res://scripts/data/navy_tiers.gd"
]

var passes: int = 0
var fails: int = 0
var _re_snake: RegEx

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

func is_num(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT

func is_int(v) -> bool:
	return typeof(v) == TYPE_INT

func is_text(v) -> bool:
	return typeof(v) == TYPE_STRING and String(v).strip_edges() != ""

func in_range(v, lo: float, hi: float) -> bool:
	return is_num(v) and float(v) >= lo and float(v) <= hi

func is_snake(s: String) -> bool:
	if _re_snake == null:
		_re_snake = RegEx.new()
		_re_snake.compile("^[a-z][a-z0-9]*(_[a-z0-9]+)*$")
	return _re_snake.search(s) != null

func _run() -> void:
	var ships_i = ShipsDef.new()
	var cannons_i = CannonsDef.new()
	var goods_i = GoodsDef.new()
	var crew_i = CrewArchDef.new()
	var upgrades_i = UpgradesDef.new()
	var navy_i = NavyTiersDef.new()

	var ships: Dictionary = ships_i.get_defs()
	var cannons: Dictionary = cannons_i.get_defs()
	var goods: Dictionary = goods_i.get_defs()
	var crew: Dictionary = crew_i.get_defs()
	var upgrades: Dictionary = upgrades_i.get_defs()
	var navy: Dictionary = navy_i.get_defs()

	# --- module contract -----------------------------------------------------
	var defs: Array = [ships_i, cannons_i, goods_i, crew_i, upgrades_i, navy_i]
	var want_sections: Array = ["ships", "cannons", "goods", "crew_archetypes", "upgrades", "navy_tiers"]
	for i in defs.size():
		var inst = defs[i]
		var has_api: bool = inst.has_method("section") and inst.has_method("get_defs")
		ok(has_api and inst.section() == want_sections[i], "data file %d section() == %s" % [i, want_sections[i]], str(inst.section()) if inst.has_method("section") else "no section()")
		var d = inst.get_defs() if inst.has_method("get_defs") else null
		ok(typeof(d) == TYPE_DICTIONARY and d.size() > 0, "data file %d get_defs() non-empty dict" % i, "count=%d" % (d.size() if typeof(d) == TYPE_DICTIONARY else -1))
		ok(typeof(d) == TYPE_DICTIONARY and _values_plain(d), "data file %d values are plain data" % i)

	# get_defs must hand out copies, not shared references
	var probe: Dictionary = ships_i.get_defs()
	probe["skiff"]["hull"] = -999.0
	ok(float(ships_i.get_defs()["skiff"]["hull"]) > 0.0, "get_defs() returns a fresh deep copy")

	# hard rules: no class_name, no print, no autoload access in data files
	var rule_errs: Array = []
	for path in DATA_FILES:
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			rule_errs.append(path + " unreadable")
			continue
		var src: String = f.get_as_text()
		f.close()
		for bad in ["class_name", "print(", "get_node", "get_tree", "autoload", "randi(", "randomize"]:
			if src.find(bad) >= 0:
				rule_errs.append(path + " contains " + bad)
		if not src.begins_with("extends RefCounted"):
			rule_errs.append(path + " does not start with extends RefCounted")
		if src.find("func section() -> String") < 0 or src.find("func get_defs() -> Dictionary") < 0:
			rule_errs.append(path + " missing section()/get_defs() signatures")
	ok_list(rule_errs, "data files obey hard rules (RefCounted, no class_name/print/autoload)")

	# --- ships ---------------------------------------------------------------
	ok(ships.size() >= SHIP_MIN, "ships count >= %d" % SHIP_MIN, "count=%d" % ships.size())
	_check_ships(ships, cannons)
	_check_ship_progression(ships)
	_check_balance(ships, cannons)

	# --- cannons -------------------------------------------------------------
	ok(cannons.size() >= CANNON_MIN, "cannons count >= %d" % CANNON_MIN, "count=%d" % cannons.size())
	_check_cannons(cannons)
	_check_cannon_coverage(cannons)

	# --- goods ---------------------------------------------------------------
	ok(goods.size() >= GOOD_MIN, "goods count >= %d" % GOOD_MIN, "count=%d" % goods.size())
	_check_goods(goods)

	# --- crew archetypes -----------------------------------------------------
	ok(crew.size() >= CREW_MIN, "crew_archetypes count >= %d" % CREW_MIN, "count=%d" % crew.size())
	_check_crew(crew)

	# --- upgrades ------------------------------------------------------------
	ok(upgrades.size() >= UPGRADE_MIN, "upgrades count >= %d" % UPGRADE_MIN, "count=%d" % upgrades.size())
	_check_upgrades(upgrades)

	# --- navy tiers ----------------------------------------------------------
	ok(navy.size() >= NAVY_MIN, "navy_tiers count >= %d" % NAVY_MIN, "count=%d" % navy.size())
	_check_navy(navy, ships)

	# --- prices --------------------------------------------------------------
	_check_prices(ships, cannons, goods, upgrades, navy)

	print("SECTIONS ships=%d cannons=%d goods=%d crew_archetypes=%d upgrades=%d navy_tiers=%d" % [ships.size(), cannons.size(), goods.size(), crew.size(), upgrades.size(), navy.size()])
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

func _values_plain(v) -> bool:
	match typeof(v):
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return true
		TYPE_VECTOR2:
			return true
		TYPE_ARRAY:
			for e in v:
				if not _values_plain(e):
					return false
			return true
		TYPE_DICTIONARY:
			for k in v.keys():
				if typeof(k) != TYPE_STRING:
					return false
				if not _values_plain(v[k]):
					return false
			return true
		_:
			return false

# ---------------------------------------------------------------------------
# ships
# ---------------------------------------------------------------------------
func _check_ships(ships: Dictionary, cannons: Dictionary) -> void:
	var round_cals: Dictionary = {}
	for cid in cannons.keys():
		var c: Dictionary = cannons[cid]
		if String(c.get("kind", "")) == "round":
			round_cals[int(c.get("caliber", -1))] = true

	var id_errs: Array = []
	var key_errs: Array = []
	var range_errs: Array = []
	var name_seen: Dictionary = {}
	var dup_names: Array = []
	var tiers_seen: Dictionary = {}
	var tier_counts: Dictionary = {}
	var bad_cannon_max: Array = []

	for sid in ships.keys():
		var s: Dictionary = ships[sid]
		var id: String = String(sid)
		if not is_snake(id) or not String(s.get("id", "")) == id:
			id_errs.append(id + " id/key mismatch")
		var nm: String = String(s.get("name", ""))
		if nm == "":
			name_seen["__empty__" + id] = true
		else:
			if name_seen.has(nm):
				dup_names.append(nm)
			name_seen[nm] = true

		for k in ["id", "name", "tier", "hull", "crew_max", "crew_min", "cargo", "sail", "speed", "turn", "cannon_slots", "cannon_max", "cost", "renown", "size", "desc"]:
			if not s.has(k):
				key_errs.append(id + " missing " + k)
		if not key_errs.is_empty() and key_errs[key_errs.size() - 1].begins_with(id + " missing"):
			continue
		if not is_text(s["name"]) or not is_text(s["desc"]):
			key_errs.append(id + " empty name/desc")
		if not is_int(s["tier"]) or not is_int(s["crew_max"]) or not is_int(s["crew_min"]) or not is_int(s["cargo"]):
			key_errs.append(id + " int fields wrong type")
		if not is_int(s["cannon_slots"]) or not is_int(s["cannon_max"]) or not is_int(s["cost"]) or not is_int(s["renown"]):
			key_errs.append(id + " int fields wrong type")
		if not is_num(s["hull"]) or not is_num(s["sail"]) or not is_num(s["speed"]) or not is_num(s["turn"]):
			key_errs.append(id + " float fields wrong type")
		if typeof(s["size"]) != TYPE_DICTIONARY or not s["size"].has("length") or not s["size"].has("beam") or not s["size"].has("masts"):
			key_errs.append(id + " size dict incomplete")
			continue

		var tier: int = int(s["tier"])
		tiers_seen[tier] = true
		tier_counts[tier] = int(tier_counts.get(tier, 0)) + 1
		if tier < 0 or tier > 6:
			range_errs.append(id + " tier out of range")
		if not in_range(s["hull"], 20.0, 3000.0):
			range_errs.append(id + " hull " + str(s["hull"]))
		if not in_range(s["crew_max"], 1.0, 200.0):
			range_errs.append(id + " crew_max " + str(s["crew_max"]))
		if not in_range(s["crew_min"], 1.0, float(s["crew_max"])):
			range_errs.append(id + " crew_min " + str(s["crew_min"]))
		if not in_range(s["cargo"], 1.0, 400.0):
			range_errs.append(id + " cargo " + str(s["cargo"]))
		if not in_range(s["sail"], 0.8, 1.4):
			range_errs.append(id + " sail " + str(s["sail"]))
		if not in_range(s["speed"], 3.0, 12.0):
			range_errs.append(id + " speed " + str(s["speed"]))
		if not in_range(s["turn"], 0.3, 2.0):
			range_errs.append(id + " turn " + str(s["turn"]))
		if not in_range(s["cannon_slots"], 1.0, 60.0):
			range_errs.append(id + " cannon_slots " + str(s["cannon_slots"]))
		if not in_range(s["cannon_max"], 4.0, 32.0):
			range_errs.append(id + " cannon_max " + str(s["cannon_max"]))
		if not in_range(s["cost"], 0.0, 500000.0):
			range_errs.append(id + " cost " + str(s["cost"]))
		if not in_range(s["renown"], 0.0, 10000.0):
			range_errs.append(id + " renown " + str(s["renown"]))
		if int(s["renown"]) != int(TIER_RENOWN[tier]):
			range_errs.append(id + " renown != tier gate " + str(TIER_RENOWN[tier]))
		if int(s["cannon_max"]) != int(TIER_CANNON_MAX[tier]):
			range_errs.append(id + " cannon_max != tier value " + str(TIER_CANNON_MAX[tier]))
		if not round_cals.has(int(s["cannon_max"])):
			bad_cannon_max.append(id + " cannon_max=" + str(s["cannon_max"]))

		var size: Dictionary = s["size"]
		if not is_num(size["length"]) or not is_num(size["beam"]) or not is_int(size["masts"]):
			range_errs.append(id + " size types")
		else:
			if not in_range(size["length"], 6.0, 90.0):
				range_errs.append(id + " length " + str(size["length"]))
			if not in_range(size["beam"], 1.0, 30.0):
				range_errs.append(id + " beam " + str(size["beam"]))
			if not in_range(size["masts"], 1.0, 4.0):
				range_errs.append(id + " masts " + str(size["masts"]))
			if float(size["length"]) < float(TIER_LENGTH[tier][0]) or float(size["length"]) > float(TIER_LENGTH[tier][1]):
				range_errs.append(id + " length %s outside tier band %s" % [str(size["length"]), str(TIER_LENGTH[tier])])
			if int(size["masts"]) < int(TIER_MASTS[tier][0]) or int(size["masts"]) > int(TIER_MASTS[tier][1]):
				range_errs.append(id + " masts %s outside tier band %s" % [str(size["masts"]), str(TIER_MASTS[tier])])
			if float(size["beam"]) >= float(size["length"]):
				range_errs.append(id + " beam >= length")

	ok_list(id_errs, "ships: ids lowercase snake_case and match key")
	ok_list(key_errs, "ships: required keys present with correct types")
	ok_list(range_errs, "ships: field ranges, renown gates and tier-consistent size")
	ok_list(dup_names, "ships: names unique", "count=%d" % ships.size())
	ok_list(bad_cannon_max, "ships: cannon_max exists as a round cannon caliber")

	var tier_errs: Array = []
	for t in range(0, 7):
		if not tiers_seen.has(t):
			tier_errs.append("tier %d missing" % t)
		elif int(tier_counts[t]) < 2:
			tier_errs.append("tier %d has %d ships" % [t, int(tier_counts[t])])
	ok_list(tier_errs, "ships: tiers 0..6 present with at least 2 ships each", str(tier_counts))

	# skiff must be the tier-0 starter ship
	var skiff_errs: Array = []
	if not ships.has("skiff"):
		skiff_errs.append("no skiff")
	else:
		var sk: Dictionary = ships["skiff"]
		if int(sk["tier"]) != 0:
			skiff_errs.append("tier " + str(sk["tier"]))
		if absf(float(sk["hull"]) - 60.0) > 4.0:
			skiff_errs.append("hull " + str(sk["hull"]))
		if int(sk["crew_max"]) != 4:
			skiff_errs.append("crew_max " + str(sk["crew_max"]))
		if int(sk["cannon_slots"]) != 1:
			skiff_errs.append("cannon_slots " + str(sk["cannon_slots"]))
		if int(sk["cannon_max"]) != 4:
			skiff_errs.append("cannon_max " + str(sk["cannon_max"]))
		if int(sk["cost"]) != 0:
			skiff_errs.append("cost " + str(sk["cost"]))
		if int(sk["renown"]) != 0:
			skiff_errs.append("renown " + str(sk["renown"]))
	ok_list(skiff_errs, "ships: skiff is the free tier-0 starter (60 hull, 4 crew, 1 slot, 4-pdr)")

func _check_ship_progression(ships: Dictionary) -> void:
	# per-tier min/max for the stats that must scale with tier
	var stats: Array = ["hull", "crew_max", "cargo", "speed", "cannon_slots", "cost"]
	for stat in stats:
		var lo: Array = []
		var hi: Array = []
		for t in range(0, 7):
			lo.append(INF)
			hi.append(-INF)
		for sid in ships.keys():
			var s: Dictionary = ships[sid]
			var t: int = int(s["tier"])
			var v: float = float(s[stat])
			if v < float(lo[t]):
				lo[t] = v
			if v > float(hi[t]):
				hi[t] = v
		var errs: Array = []
		for t in range(0, 6):
			if float(hi[t]) >= float(lo[t + 1]):
				errs.append("%s tier %d max %.1f >= tier %d min %.1f" % [stat, t, float(hi[t]), t + 1, float(lo[t + 1])])
		ok_list(errs, "ships: %s strictly increases with tier" % stat, "tier mins=%s" % str(lo))

	# cannon_max is non-decreasing (equal at tiers 3/4 and 5/6)
	var cm: Array = []
	for t in range(0, 7):
		var m: int = -1
		for sid in ships.keys():
			if int(ships[sid]["tier"]) == t:
				m = maxi(m, int(ships[sid]["cannon_max"]))
		cm.append(m)
	var cm_errs: Array = []
	for t in range(0, 6):
		if int(cm[t]) > int(cm[t + 1]):
			cm_errs.append("tier %d %d > tier %d %d" % [t, int(cm[t]), t + 1, int(cm[t + 1])])
	ok_list(cm_errs, "ships: cannon_max non-decreasing with tier", str(cm))

	# cost growth roughly x2.5 per tier (documented band x1.6..x4.0 between tier means)
	var mean_cost: Array = []
	for t in range(0, 7):
		var sum: float = 0.0
		var n: int = 0
		for sid in ships.keys():
			if int(ships[sid]["tier"]) == t:
				sum += float(ships[sid]["cost"])
				n += 1
		mean_cost.append(sum / float(maxi(n, 1)))
	# tier 0 is the free starter tier (skiff costs 0), so the x2.5 band is measured from tier 1 up
	var growth_errs: Array = []
	for t in range(2, 7):
		var ratio: float = float(mean_cost[t]) / maxf(float(mean_cost[t - 1]), 1.0)
		if ratio < 1.6 or ratio > 4.0:
			growth_errs.append("tier %d/%d = x%.2f" % [t, t - 1, ratio])
	ok_list(growth_errs, "ships: mean cost grows x1.6..x4.0 per tier (tiers 1..6)", "means=%s" % str(mean_cost))

	# every ship family (id prefix before the first underscore) is monotonic in cost by tier
	var fams: Dictionary = {}
	for sid in ships.keys():
		var id: String = String(sid)
		var fam: String = id.get_slice("_", 0)
		if not fams.has(fam):
			fams[fam] = []
		fams[fam].append(id)
	var fam_errs: Array = []
	for fam in fams.keys():
		var ids: Array = fams[fam]
		for a in ids:
			for b in ids:
				var ta: int = int(ships[a]["tier"])
				var tb: int = int(ships[b]["tier"])
				if ta < tb and int(ships[a]["cost"]) >= int(ships[b]["cost"]):
					fam_errs.append("family %s: %s(t%d,%d) >= %s(t%d,%d)" % [fam, a, ta, int(ships[a]["cost"]), b, tb, int(ships[b]["cost"])])
	ok_list(fam_errs, "ships: cost monotonic across tiers within each family", "families=%s" % str(fams.keys()))

# ---------------------------------------------------------------------------
# balance: skiff vs sloop exchange using the cannon defs
# ---------------------------------------------------------------------------
func best_round(cannons: Dictionary, cannon_max: int) -> Dictionary:
	var best: Dictionary = {}
	for cid in cannons.keys():
		var c: Dictionary = cannons[cid]
		if String(c["kind"]) != "round":
			continue
		if int(c["caliber"]) > cannon_max:
			continue
		if best.is_empty() or float(c["damage"]) > float(best["damage"]):
			best = c
	return best

func hits_to_sink(hull: float, dmg: float) -> int:
	if dmg <= 0.0:
		return 9999
	return int(ceil(hull / dmg))

func _check_balance(ships: Dictionary, cannons: Dictionary) -> void:
	if not ships.has("skiff") or not ships.has("sloop_a") or not ships.has("sloop_b"):
		ok(false, "balance: skiff and sloop present")
		return
	var skiff: Dictionary = ships["skiff"]
	var skiff_gun: Dictionary = best_round(cannons, int(skiff["cannon_max"]))
	ok(not skiff_gun.is_empty(), "balance: skiff has a permitted round gun", str(skiff_gun.get("id", "none")))

	for sloop_id in ["sloop_a", "sloop_b"]:
		var sloop: Dictionary = ships[sloop_id]
		var sloop_gun: Dictionary = best_round(cannons, int(sloop["cannon_max"]))
		if sloop_gun.is_empty() or skiff_gun.is_empty():
			ok(false, "balance: %s round guns resolvable" % sloop_id)
			continue
		var sd: float = float(sloop_gun["damage"])
		var kd: float = float(skiff_gun["damage"])
		var h_sloop_sinks_skiff: int = hits_to_sink(float(skiff["hull"]), sd)
		var h_skiff_sinks_sloop: int = hits_to_sink(float(sloop["hull"]), kd)

		# volleys/time: all slots fire together once per reload
		var sloop_slots: int = int(sloop["cannon_slots"])
		var skiff_slots: int = int(skiff["cannon_slots"])
		var volleys_sloop: int = int(ceil(float(h_sloop_sinks_skiff) / float(maxi(sloop_slots, 1))))
		var volleys_skiff: int = int(ceil(float(h_skiff_sinks_sloop) / float(maxi(skiff_slots, 1))))
		var t_sloop: float = float(volleys_sloop) * float(sloop_gun["reload"])
		var t_skiff: float = float(volleys_skiff) * float(skiff_gun["reload"])

		ok(h_sloop_sinks_skiff >= 6 and h_sloop_sinks_skiff <= 10,
			"balance: %s sinks skiff in 6..10 hits" % sloop_id,
			"hits=%d gun=%s dmg=%.1f hull=%.0f volleys=%d t=%.1fs" % [h_sloop_sinks_skiff, String(sloop_gun["id"]), sd, float(skiff["hull"]), volleys_sloop, t_sloop])
		ok(h_skiff_sinks_sloop >= 20,
			"balance: skiff cannot sink %s in a fair fight (>=20 hits)" % sloop_id,
			"hits=%d gun=%s dmg=%.1f hull=%.0f volleys=%d t=%.1fs" % [h_skiff_sinks_sloop, String(skiff_gun["id"]), kd, float(sloop["hull"]), volleys_skiff, t_skiff])
		ok(h_skiff_sinks_sloop >= h_sloop_sinks_skiff * 3,
			"balance: %s exchange is lopsided in the sloop's favour" % sloop_id,
			"skiff_needs=%d sloop_needs=%d ratio=%.1f" % [h_skiff_sinks_sloop, h_sloop_sinks_skiff, float(h_skiff_sinks_sloop) / float(maxi(h_sloop_sinks_skiff, 1))])
		ok(t_sloop <= 30.0,
			"balance: %s sinks skiff inside 30 s of sustained fire" % sloop_id,
			"t=%.1fs" % t_sloop)
		print("BALANCE  skiff_vs_%s  hits_to_sink_skiff=%d  hits_to_sink_sloop=%d  sloop_dps_time=%.1fs  skiff_dps_time=%.1fs" % [sloop_id, h_sloop_sinks_skiff, h_skiff_sinks_sloop, t_sloop, t_skiff])

	# the same skiff-vs-skiff mirror is a long, survivable fight (no one-shot)
	var mirror: int = hits_to_sink(float(skiff["hull"]), float(skiff_gun["damage"]))
	ok(mirror >= 12, "balance: skiff vs skiff is not a one-broadside kill", "hits=%d" % mirror)

# ---------------------------------------------------------------------------
# cannons
# ---------------------------------------------------------------------------
func _check_cannons(cannons: Dictionary) -> void:
	var id_errs: Array = []
	var key_errs: Array = []
	var range_errs: Array = []
	var kind_errs: Array = []
	var sem_errs: Array = []
	var names: Dictionary = {}
	var dup_names: Array = []
	var by_cal: Dictionary = {}

	for cid in cannons.keys():
		var c: Dictionary = cannons[cid]
		var id: String = String(cid)
		if not is_snake(id) or String(c.get("id", "")) != id:
			id_errs.append(id + " id/key mismatch")
		var nm: String = String(c.get("name", ""))
		if nm == "":
			key_errs.append(id + " empty name")
		elif names.has(nm):
			dup_names.append(nm)
		names[nm] = true

		for k in ["id", "name", "kind", "caliber", "damage", "sail_damage", "crew_damage", "range", "reload", "spread", "speed", "cost", "desc"]:
			if not c.has(k):
				key_errs.append(id + " missing " + k)
		if c.size() > 0 and not c.has("damage"):
			continue
		if not is_text(c["name"]) or not is_text(c["desc"]):
			key_errs.append(id + " empty name/desc")
		if not is_int(c["caliber"]) or not is_int(c["cost"]):
			key_errs.append(id + " caliber/cost not int")
		for k in ["damage", "sail_damage", "crew_damage", "range", "reload", "spread", "speed"]:
			if not is_num(c[k]):
				key_errs.append(id + " " + k + " not numeric")

		var kind: String = String(c["kind"])
		if not CANNON_KINDS.has(kind):
			kind_errs.append(id + " kind=" + kind)
		if not in_range(c["caliber"], 1.0, 32.0):
			range_errs.append(id + " caliber " + str(c["caliber"]))
		if not in_range(c["damage"], 0.5, 100.0):
			range_errs.append(id + " damage " + str(c["damage"]))
		if not in_range(c["sail_damage"], 0.0, 1.0):
			range_errs.append(id + " sail_damage " + str(c["sail_damage"]))
		if not in_range(c["crew_damage"], 0.0, 1.0):
			range_errs.append(id + " crew_damage " + str(c["crew_damage"]))
		if not in_range(c["range"], 80.0, 420.0):
			range_errs.append(id + " range " + str(c["range"]))
		if not in_range(c["reload"], 2.0, 14.0):
			range_errs.append(id + " reload " + str(c["reload"]))
		if not in_range(c["spread"], 0.5, 10.0):
			range_errs.append(id + " spread " + str(c["spread"]))
		if not in_range(c["speed"], 30.0, 200.0):
			range_errs.append(id + " speed " + str(c["speed"]))
		if not in_range(c["cost"], 1.0, 5000.0):
			range_errs.append(id + " cost " + str(c["cost"]))

		match kind:
			"round":
				if float(c["sail_damage"]) != 0.0 or float(c["crew_damage"]) != 0.0:
					sem_errs.append(id + " round with sail/crew damage")
				by_cal[int(c["caliber"])] = c
			"chain":
				if float(c["sail_damage"]) <= 0.0:
					sem_errs.append(id + " chain without sail_damage")
				if float(c["damage"]) >= float(c["sail_damage"]) * 100.0:
					pass
			"grape":
				if float(c["crew_damage"]) <= 0.0:
					sem_errs.append(id + " grape without crew_damage")
			"heated":
				if not c.has("fire") or not in_range(c["fire"], 0.05, 0.9):
					sem_errs.append(id + " heated without fire 0.05..0.9")
			"mortar":
				if not c.has("splash") or not in_range(c["splash"], 5.0, 40.0):
					sem_errs.append(id + " mortar without splash 5..40")
				if float(c["speed"]) >= 80.0:
					sem_errs.append(id + " mortar speed " + str(c["speed"]) + " not lobbed (<80)")
				if float(c["reload"]) < 10.0:
					sem_errs.append(id + " mortar reload " + str(c["reload"]) + " < 10")
			"swivel":
				if float(c["range"]) > 120.0:
					sem_errs.append(id + " swivel range " + str(c["range"]) + " > 120")
				if float(c["reload"]) > 3.0:
					sem_errs.append(id + " swivel reload " + str(c["reload"]) + " > 3")
				if int(c["cost"]) > 40:
					sem_errs.append(id + " swivel cost " + str(c["cost"]) + " > 40")

	ok_list(id_errs, "cannons: ids lowercase snake_case and match key")
	ok_list(key_errs, "cannons: required keys present with correct types")
	ok_list(range_errs, "cannons: caliber/damage/range/reload/spread/speed/cost in range")
	ok_list(kind_errs, "cannons: kind in allowed set")
	ok_list(sem_errs, "cannons: kind semantics (chain sails, grape crew, heated fire, mortar splash, swivel cheap)")
	ok_list(dup_names, "cannons: names unique")

	# round damage and cost scale with caliber
	var cals: Array = by_cal.keys()
	cals.sort()
	var dmg_errs: Array = []
	var cost_errs: Array = []
	for i in range(1, cals.size()):
		var lo: Dictionary = by_cal[cals[i - 1]]
		var hi: Dictionary = by_cal[cals[i]]
		if float(hi["damage"]) <= float(lo["damage"]):
			dmg_errs.append("%s dmg %.1f <= %s dmg %.1f" % [String(hi["id"]), float(hi["damage"]), String(lo["id"]), float(lo["damage"])])
		if int(hi["cost"]) <= int(lo["cost"]):
			cost_errs.append("%s cost %d <= %s cost %d" % [String(hi["id"]), int(hi["cost"]), String(lo["id"]), int(lo["cost"])])
		if float(hi["range"]) < float(lo["range"]) or float(hi["reload"]) <= float(lo["reload"]):
			dmg_errs.append("%s range/reload not scaling" % String(hi["id"]))
	ok_list(dmg_errs, "cannons: round damage/range/reload scale with caliber", "calibers=%s" % str(cals))
	ok_list(cost_errs, "cannons: round cost scales with caliber")

func _check_cannon_coverage(cannons: Dictionary) -> void:
	var round_cals: Dictionary = {}
	var chain_cals: Dictionary = {}
	var grape_cals: Dictionary = {}
	var heated_cals: Dictionary = {}
	var counts: Dictionary = {"round": 0, "chain": 0, "grape": 0, "heated": 0, "mortar": 0, "swivel": 0}
	for cid in cannons.keys():
		var c: Dictionary = cannons[cid]
		var k: String = String(c["kind"])
		counts[k] = int(counts.get(k, 0)) + 1
		match k:
			"round":
				round_cals[int(c["caliber"])] = true
			"chain":
				chain_cals[int(c["caliber"])] = true
			"grape":
				grape_cals[int(c["caliber"])] = true
			"heated":
				heated_cals[int(c["caliber"])] = true

	var errs: Array = []
	for cal in ROUND_CALIBERS:
		if not round_cals.has(cal):
			errs.append("round %d missing" % cal)
	for cal in CHAIN_CALIBERS:
		if not chain_cals.has(cal):
			errs.append("chain %d missing" % cal)
	for cal in GRAPE_CALIBERS:
		if not grape_cals.has(cal):
			errs.append("grape %d missing" % cal)
	if not heated_cals.has(12):
		errs.append("heated 12 missing")
	for k in ["round", "chain", "grape", "heated", "mortar", "swivel"]:
		if int(counts[k]) < 1:
			errs.append(k + " count 0")
	ok_list(errs, "cannons: coverage round 4/6/12/18/24/32, chain 8/16, grape 8/12, heated 12, mortar, swivel", str(counts))

# ---------------------------------------------------------------------------
# goods
# ---------------------------------------------------------------------------
func _check_goods(goods: Dictionary) -> void:
	var id_errs: Array = []
	var key_errs: Array = []
	var range_errs: Array = []
	var names: Dictionary = {}
	var dup_names: Array = []
	var cat_counts: Dictionary = {}

	for gid in goods.keys():
		var g: Dictionary = goods[gid]
		var id: String = String(gid)
		if not is_snake(id) or String(g.get("id", "")) != id:
			id_errs.append(id + " id/key mismatch")
		var nm: String = String(g.get("name", ""))
		if nm == "":
			key_errs.append(id + " empty name")
		elif names.has(nm):
			dup_names.append(nm)
		names[nm] = true
		for k in ["id", "name", "base_price", "category", "value", "desc"]:
			if not g.has(k):
				key_errs.append(id + " missing " + k)
		if not g.has("base_price") or not g.has("category") or not g.has("value"):
			continue
		if not is_text(g["name"]) or not is_text(g["desc"]):
			key_errs.append(id + " empty name/desc")
		if not is_num(g["base_price"]) or not is_num(g["value"]):
			key_errs.append(id + " price/value not numeric")
		if not in_range(g["base_price"], 4.0, 120.0):
			range_errs.append(id + " base_price " + str(g["base_price"]))
		if not in_range(g["value"], 0.05, 3.0):
			range_errs.append(id + " value " + str(g["value"]))
		var cat: String = String(g["category"])
		if not GOOD_CATS.has(cat):
			range_errs.append(id + " category " + cat)
		else:
			cat_counts[cat] = int(cat_counts.get(cat, 0)) + 1
		if is_num(g["base_price"]) and float(g["base_price"]) <= 0.0:
			range_errs.append(id + " non-positive price")

	ok_list(id_errs, "goods: ids lowercase snake_case and match key")
	ok_list(key_errs, "goods: required keys present with correct types")
	ok_list(range_errs, "goods: base_price 4..120, category and value in range")
	ok_list(dup_names, "goods: names unique")

	var cat_errs: Array = []
	for cat in GOOD_CATS:
		if int(cat_counts.get(cat, 0)) < 2:
			cat_errs.append("%s only %d goods" % [cat, int(cat_counts.get(cat, 0))])
	if int(cat_counts.get("food", 0)) < 5:
		cat_errs.append("food < 5")
	if int(cat_counts.get("stock", 0)) < 4:
		cat_errs.append("stock < 4")
	ok_list(cat_errs, "goods: all five categories stocked (food/stock/property/contraband/luxury)", str(cat_counts))

# ---------------------------------------------------------------------------
# crew archetypes
# ---------------------------------------------------------------------------
func _check_crew(crew: Dictionary) -> void:
	var id_errs: Array = []
	var key_errs: Array = []
	var range_errs: Array = []
	var names: Dictionary = {}
	var dup_names: Array = []
	var missing_arch: Array = []
	var wage_sum: float = 0.0

	for aid in crew.keys():
		var a: Dictionary = crew[aid]
		var id: String = String(aid)
		if not is_snake(id) or String(a.get("id", "")) != id:
			id_errs.append(id + " id/key mismatch")
		var nm: String = String(a.get("name", ""))
		if nm == "":
			key_errs.append(id + " empty name")
		elif names.has(nm):
			dup_names.append(nm)
		names[nm] = true
		for k in ["id", "name", "wage", "skills", "desc"]:
			if not a.has(k):
				key_errs.append(id + " missing " + k)
		if not a.has("skills") or not a.has("wage"):
			continue
		if not is_text(a["name"]) or not is_text(a["desc"]):
			key_errs.append(id + " empty name/desc")
		if not in_range(a["wage"], 4.0, 24.0):
			range_errs.append(id + " wage " + str(a["wage"]))
		wage_sum += float(a["wage"])
		if typeof(a["skills"]) != TYPE_DICTIONARY:
			key_errs.append(id + " skills not dict")
			continue
		var sk: Dictionary = a["skills"]
		for s in SKILLS:
			if not sk.has(s):
				key_errs.append(id + " missing skill " + s)
			elif not in_range(sk[s], 0.0, 1.0):
				range_errs.append(id + " " + s + " " + str(sk[s]))
		for s in sk.keys():
			if not SKILLS.has(String(s)):
				key_errs.append(id + " unknown skill " + String(s))
		var best: float = -1.0
		for s in SKILLS:
			if sk.has(s) and is_num(sk[s]):
				best = maxf(best, float(sk[s]))
		if best < 0.25:
			range_errs.append(id + " no skill >= 0.25")

	for a in ARCHETYPES:
		if not crew.has(a):
			missing_arch.append(a)

	ok_list(id_errs, "crew_archetypes: ids lowercase snake_case and match key")
	ok_list(key_errs, "crew_archetypes: required keys and six skills present")
	ok_list(range_errs, "crew_archetypes: wage 4..24 and all skills within 0..1")
	ok_list(dup_names, "crew_archetypes: names unique")
	ok_list(missing_arch, "crew_archetypes: contract archetypes present", "count=%d avg_wage=%.1f" % [crew.size(), wage_sum / float(maxi(crew.size(), 1))])

# ---------------------------------------------------------------------------
# upgrades
# ---------------------------------------------------------------------------
func _check_upgrades(upgrades: Dictionary) -> void:
	var id_errs: Array = []
	var key_errs: Array = []
	var eff_errs: Array = []
	var names: Dictionary = {}
	var dup_names: Array = []
	var applies_counts: Dictionary = {}
	var table: Dictionary = {"ship": SHIP_EFFECTS, "ship_cannon": CANNON_EFFECTS, "crew": CREW_EFFECTS}

	for uid in upgrades.keys():
		var u: Dictionary = upgrades[uid]
		var id: String = String(uid)
		if not is_snake(id) or String(u.get("id", "")) != id:
			id_errs.append(id + " id/key mismatch")
		var nm: String = String(u.get("name", ""))
		if nm == "":
			key_errs.append(id + " empty name")
		elif names.has(nm):
			dup_names.append(nm)
		names[nm] = true
		for k in ["id", "name", "cost", "applies", "effect", "tier_max", "desc"]:
			if not u.has(k):
				key_errs.append(id + " missing " + k)
		if not u.has("applies") or not u.has("effect") or not u.has("cost") or not u.has("tier_max"):
			continue
		if not is_text(u["name"]) or not is_text(u["desc"]):
			key_errs.append(id + " empty name/desc")
		if not is_int(u["cost"]) or not in_range(u["cost"], 1.0, 100000.0):
			key_errs.append(id + " cost " + str(u["cost"]))
		if not is_int(u["tier_max"]) or not in_range(u["tier_max"], 0.0, 6.0):
			key_errs.append(id + " tier_max " + str(u["tier_max"]))
		var applies: String = String(u["applies"])
		if not APPLIES.has(applies):
			key_errs.append(id + " applies " + applies)
			continue
		applies_counts[applies] = int(applies_counts.get(applies, 0)) + 1
		if typeof(u["effect"]) != TYPE_DICTIONARY or u["effect"].is_empty():
			eff_errs.append(id + " effect not a non-empty dict")
			continue
		var allowed: Dictionary = table[applies]
		for key in u["effect"].keys():
			var ks: String = String(key)
			if not allowed.has(ks):
				eff_errs.append(id + " effect key '%s' not allowed for %s" % [ks, applies])
				continue
			var rng: Array = allowed[ks]
			var v = u["effect"][key]
			if not is_num(v):
				eff_errs.append(id + " effect %s not numeric" % ks)
			elif float(v) == 0.0:
				eff_errs.append(id + " effect %s is zero" % ks)
			elif float(v) < float(rng[0]) or float(v) > float(rng[1]):
				eff_errs.append(id + " effect %s=%s outside [%s,%s]" % [ks, str(v), str(rng[0]), str(rng[1])])

	ok_list(id_errs, "upgrades: ids lowercase snake_case and match key")
	ok_list(key_errs, "upgrades: required keys, applies in allowed set, cost/tier_max types")
	ok_list(eff_errs, "upgrades: effect keys valid for applies, values in range and non-zero")
	ok_list(dup_names, "upgrades: names unique")

	var cov_errs: Array = []
	for a in APPLIES:
		if int(applies_counts.get(a, 0)) < 1:
			cov_errs.append(a + " has no upgrades")
	ok_list(cov_errs, "upgrades: covers ship, ship_cannon and crew", str(applies_counts))

# ---------------------------------------------------------------------------
# navy tiers
# ---------------------------------------------------------------------------
func _check_navy(navy: Dictionary, ships: Dictionary) -> void:
	var id_errs: Array = []
	var ref_errs: Array = []
	var key_errs: Array = []
	var labels: Dictionary = {}
	var prev_wanted: float = -1.0
	var prev_reward: int = -1
	var order_errs: Array = []

	for tid in navy.keys():
		var t: Dictionary = navy[tid]
		var id: String = String(tid)
		if not is_snake(id) or String(t.get("id", "")) != id:
			id_errs.append(id + " id/key mismatch")
		for k in ["id", "wanted_min", "ships", "count", "label", "reward"]:
			if not t.has(k):
				key_errs.append(id + " missing " + k)
		if not t.has("ships") or not t.has("wanted_min") or not t.has("count") or not t.has("reward"):
			continue
		if not is_text(t["label"]):
			key_errs.append(id + " empty label")
		elif labels.has(String(t["label"])):
			key_errs.append(id + " duplicate label")
		labels[String(t["label"])] = true
		if not in_range(t["wanted_min"], 0.0, 100.0):
			key_errs.append(id + " wanted_min " + str(t["wanted_min"]))
		if not is_int(t["count"]) or int(t["count"]) < 1 or int(t["count"]) > 8:
			key_errs.append(id + " count " + str(t["count"]))
		if not is_int(t["reward"]) or int(t["reward"]) < 1:
			key_errs.append(id + " reward " + str(t["reward"]))
		if typeof(t["ships"]) != TYPE_ARRAY or t["ships"].is_empty():
			ref_errs.append(id + " ships not a non-empty array")
			continue
		for sid in t["ships"]:
			if not ships.has(String(sid)):
				ref_errs.append(id + " unknown ship " + String(sid))
		if int(t["count"]) < 1:
			ref_errs.append(id + " count < 1")
		if float(t["wanted_min"]) <= prev_wanted:
			order_errs.append("%s wanted_min %.0f <= previous %.0f" % [id, float(t["wanted_min"]), prev_wanted])
		if int(t["reward"]) <= prev_reward:
			order_errs.append("%s reward %d <= previous %d" % [id, int(t["reward"]), prev_reward])
		prev_wanted = float(t["wanted_min"])
		prev_reward = int(t["reward"])

	ok_list(id_errs, "navy_tiers: ids lowercase snake_case and match key")
	ok_list(key_errs, "navy_tiers: required keys and label uniqueness")
	ok_list(ref_errs, "navy_tiers: ship ids exist in ships.gd")
	ok_list(order_errs, "navy_tiers: wanted_min and reward increase with severity")

	var gate_errs: Array = []
	for tid in NAVY_WANTED.keys():
		if not navy.has(tid):
			gate_errs.append(tid + " missing")
		elif absf(float(navy[tid]["wanted_min"]) - float(NAVY_WANTED[tid])) > 0.001:
			gate_errs.append("%s wanted_min %s != %s" % [tid, str(navy[tid]["wanted_min"]), str(NAVY_WANTED[tid])])
	ok_list(gate_errs, "navy_tiers: watch 20, cutter patrol 45, hunter fleet 60, squadron 80, admiral 100")

# ---------------------------------------------------------------------------
# prices
# ---------------------------------------------------------------------------
func _check_prices(ships: Dictionary, cannons: Dictionary, goods: Dictionary, upgrades: Dictionary, navy: Dictionary) -> void:
	var total: int = 0
	var positive: int = 0
	var bad: Array = []
	var free_ships: Array = []

	for sid in ships.keys():
		total += 1
		var c: int = int(ships[sid]["cost"])
		if c > 0:
			positive += 1
		elif c == 0:
			free_ships.append(String(sid))
		else:
			bad.append(String(sid))
	for cid in cannons.keys():
		total += 1
		if int(cannons[cid]["cost"]) > 0:
			positive += 1
		else:
			bad.append(String(cid))
	for gid in goods.keys():
		total += 1
		if float(goods[gid]["base_price"]) > 0.0:
			positive += 1
		else:
			bad.append(String(gid))
	for uid in upgrades.keys():
		total += 1
		if int(upgrades[uid]["cost"]) > 0:
			positive += 1
		else:
			bad.append(String(uid))
	for tid in navy.keys():
		total += 1
		if int(navy[tid]["reward"]) > 0:
			positive += 1
		else:
			bad.append(String(tid))

	ok_list(bad, "prices: no negative or zero prices", "checked=%d" % total)
	# the only free item is the tier-0 starter skiff
	ok(free_ships.size() == 1 and String(free_ships[0]) == "skiff" and int(ships["skiff"]["tier"]) == 0,
		"prices: every price positive except the free tier-0 starter skiff",
		"free=%s positive=%d/%d" % [str(free_ships), positive, total])
