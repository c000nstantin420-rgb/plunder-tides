extends SceneTree
## Quest content, rumour system, contract board and region event tests.
## Run: godot --headless --path . --script tests/test_quests.gd

const ItemsDef = preload("res://scripts/data/items.gd")
const RumorsDef = preload("res://scripts/data/rumors.gd")
const ContractsDef = preload("res://scripts/data/contracts.gd")
const RegionEvents = preload("res://scripts/events/region_events.gd")
const QuestRumors = preload("res://scripts/quest/rumors.gd")
const QuestContracts = preload("res://scripts/quest/contracts.gd")

const ITEM_KINDS := ["weapon", "melee_tool", "armor", "gear", "consumable", "legendary"]
const RARITIES := ["common", "fine", "masterwork", "legendary"]
const RUMOR_TAGS := ["treasure", "trap", "nothing", "item", "legend"]
const CONTRACT_KINDS := ["bounty", "escort", "smuggle", "revenge", "hunt"]
const EVENT_KINDS := ["storm", "smuggler", "plague", "wreck", "mutiny", "navy_tip", "merchant_fleet"]
const GATES := [20, 120, 400]
const REQUIRED_ITEMS := [
	"cutlass", "boarding_axe", "boarding_pike", "grapnel", "pistol", "smoke_bomb", "shovel",
	"lantern", "medicine", "spyglass", "chart_case", "wooden_leg", "hook_hand", "glass_eye",
	"liniment", "crown_of_tides", "kraken_eye", "adria_wrath"
]
const LEGENDARY_ITEMS := ["crown_of_tides", "kraken_eye", "adria_wrath"]
const MODULE_FILES := [
	"res://scripts/events/region_events.gd",
	"res://scripts/quest/rumors.gd",
	"res://scripts/quest/contracts.gd"
]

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

func in_range(v, lo: float, hi: float) -> bool:
	return is_num(v) and float(v) >= lo and float(v) <= hi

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

func is_plain(v) -> bool:
	match typeof(v):
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2:
			return true
		TYPE_ARRAY:
			for e in v:
				if not is_plain(e):
					return false
			return true
		TYPE_DICTIONARY:
			for k in v.keys():
				if typeof(k) != TYPE_STRING:
					return false
				if not is_plain(v[k]):
					return false
			return true
		_:
			return false

func ids_of(arr: Array) -> Array:
	var out: Array = []
	for c in arr:
		if typeof(c) == TYPE_DICTIONARY:
			out.append(String(c.get("id", "")))
	return out

func dup_ids(defs: Dictionary) -> Array:
	var seen: Dictionary = {}
	var dups: Array = []
	for key in defs.keys():
		var id: String = String(defs[key].get("id", key))
		if seen.has(id):
			dups.append(id)
		seen[id] = true
	return dups

func _run() -> void:
	var items_i = ItemsDef.new()
	var rumors_i = RumorsDef.new()
	var contracts_i = ContractsDef.new()
	var events_i = RegionEvents.new()
	var qr = QuestRumors.new(600, 0.5, 424242)
	var qc = QuestContracts.new(777)

	var items: Dictionary = items_i.get_defs()
	var rumors: Dictionary = rumors_i.get_defs()
	var contracts: Dictionary = contracts_i.get_defs()

	# --- data file contract ---------------------------------------------------
	ok(items_i.has_method("section") and items_i.section() == "items", "items.gd section() == items", String(items_i.section()))
	ok(rumors_i.has_method("section") and rumors_i.section() == "rumors", "rumors.gd section() == rumors", String(rumors_i.section()))
	ok(contracts_i.has_method("section") and contracts_i.section() == "contracts", "contracts.gd section() == contracts", String(contracts_i.section()))
	ok(items.size() >= 14, "items count >= 14", "count=%d" % items.size())
	ok(rumors.size() >= 18, "rumors count >= 18", "count=%d" % rumors.size())
	ok(contracts.size() >= 12, "contracts count >= 12", "count=%d" % contracts.size())
	ok_list(dup_ids(items), "items: no two entries share an id")
	ok_list(dup_ids(rumors), "rumors: no two entries share an id")
	ok_list(dup_ids(contracts), "contracts: no two entries share an id")
	ok(is_plain(items) and is_plain(rumors) and is_plain(contracts), "data files are plain deep-copyable data")

	var rule_errs: Array = []
	for path in MODULE_FILES:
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
			rule_errs.append(path + " does not begin with extends RefCounted")
	ok_list(rule_errs, "leaf modules obey hard rules (RefCounted, no class_name/print/autoload/global randi)")

	# --- data shapes ----------------------------------------------------------
	_check_items(items)
	_check_rumors(rumors, items)
	_check_contracts(contracts)

	# --- region events --------------------------------------------------------
	_test_region_events(events_i)

	# --- tavern rumours -------------------------------------------------------
	_test_rumors(qr, rumors, items)

	# --- contracts ------------------------------------------------------------
	_test_contracts(qc, contracts)

	print("SECTIONS items=%d rumors=%d contracts=%d events=%d" % [items.size(), rumors.size(), contracts.size(), events_i.event_count()])
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

# ---------------------------------------------------------------------------
# data checks
# ---------------------------------------------------------------------------
func _check_items(items: Dictionary) -> void:
	var missing: Array = []
	for id in REQUIRED_ITEMS:
		if not items.has(id):
			missing.append(id)
	ok_list(missing, "items: all required gear and legendary ids present")

	var errs: Array = []
	var names: Dictionary = {}
	for key in items.keys():
		var it: Dictionary = items[key]
		var id: String = String(key)
		if String(it.get("id", "")) != id:
			errs.append(id + " id/key mismatch")
		var incomplete: bool = false
		for k in ["id", "name", "kind", "cost", "attack", "defense", "range", "weight", "rarity", "desc"]:
			if not it.has(k):
				errs.append(id + " missing " + k)
				incomplete = true
		if incomplete:
			continue
		if not is_ascii_text(it["name"]):
			errs.append(id + " name not ascii text")
		if not is_ascii_text(it["desc"]):
			errs.append(id + " desc not ascii text")
		if not ITEM_KINDS.has(String(it["kind"])):
			errs.append(id + " kind " + String(it["kind"]))
		if not RARITIES.has(String(it["rarity"])):
			errs.append(id + " rarity " + String(it["rarity"]))
		if not is_int(it["cost"]) or not in_range(it["cost"], 8.0, 9000.0):
			errs.append(id + " cost " + str(it["cost"]))
		for k in ["attack", "defense", "range", "weight"]:
			if not is_num(it[k]) or float(it[k]) < 0.0:
				errs.append(id + " " + k + " " + str(it[k]))
		var nm: String = String(it["name"])
		if names.has(nm):
			errs.append("duplicate name " + nm)
		names[nm] = true
	ok_list(errs, "items: schema, kinds, rarities, prices 8..9000 and unique ascii names")

	var leg_errs: Array = []
	for lid in LEGENDARY_ITEMS:
		if not items.has(lid):
			leg_errs.append(lid + " missing")
			continue
		var d: Dictionary = items[lid]
		if not bool(d.get("legendary", false)):
			leg_errs.append(lid + " legendary flag false")
		if not is_ascii_text(String(d.get("perk", ""))):
			leg_errs.append(lid + " perk missing")
		if String(d.get("rarity", "")) != "legendary":
			leg_errs.append(lid + " rarity " + String(d.get("rarity", "")))
	ok_list(leg_errs, "items: crown_of_tides, kraken_eye, adria_wrath are legendary with perks")

	# the item set covers every kind in the frozen list
	var seen_kinds: Dictionary = {}
	for key in items.keys():
		seen_kinds[String(items[key]["kind"])] = true
	var cov: Array = []
	for k in ITEM_KINDS:
		if not seen_kinds.has(k):
			cov.append(k)
	ok_list(cov, "items: every kind in the frozen list is used", str(seen_kinds.keys()))

	var prices: Array = []
	for key in items.keys():
		prices.append(int(items[key]["cost"]))
	prices.sort()
	ok(int(prices[0]) >= 8 and int(prices[prices.size() - 1]) <= 9000,
		"items: price span inside 8..9000", "min=%d max=%d" % [int(prices[0]), int(prices[prices.size() - 1])])

func _check_rumors(rumors: Dictionary, items: Dictionary) -> void:
	var errs: Array = []
	var tag_counts: Dictionary = {}
	var chains: Dictionary = {}
	for key in rumors.keys():
		var r: Dictionary = rumors[key]
		var id: String = String(key)
		if String(r.get("id", "")) != id:
			errs.append(id + " id/key mismatch")
		var incomplete: bool = false
		for k in ["id", "text", "tag", "min_renown", "danger", "repeatable", "leads_to"]:
			if not r.has(k):
				errs.append(id + " missing " + k)
				incomplete = true
		if incomplete or not r.has("leads_to"):
			continue
		var tag: String = String(r.get("tag", ""))
		if not RUMOR_TAGS.has(tag):
			errs.append(id + " tag " + tag)
		else:
			tag_counts[tag] = int(tag_counts.get(tag, 0)) + 1
		if not is_ascii_text(r["text"]):
			errs.append(id + " text not ascii")
		if not is_int(r["min_renown"]) or int(r["min_renown"]) < 0 or int(r["min_renown"]) > 1200:
			errs.append(id + " min_renown " + str(r["min_renown"]))
		if not in_range(r["danger"], 0.0, 1.0):
			errs.append(id + " danger " + str(r["danger"]))
		if typeof(r["repeatable"]) != TYPE_BOOL:
			errs.append(id + " repeatable not bool")
		var leads: Dictionary = r["leads_to"]
		if typeof(leads) != TYPE_DICTIONARY:
			errs.append(id + " leads_to not dict")
			continue
		for k in ["map", "items", "heat", "gold"]:
			if not leads.has(k):
				errs.append(id + " leads_to missing " + k)
		if not leads.has("items"):
			continue
		if typeof(leads["map"]) != TYPE_BOOL:
			errs.append(id + " leads_to.map not bool")
		if typeof(leads["items"]) != TYPE_ARRAY:
			errs.append(id + " leads_to.items not array")
			continue
		for it in leads["items"]:
			if not items.has(String(it)):
				errs.append(id + " unknown item " + String(it))
			if tag == "legend":
				match String(it):
					"adria_wrath":
						chains["saltmouth"] = true
					"crown_of_tides":
						chains["siren_crown"] = true
					"kraken_eye":
						chains["kraken_eye"] = true
		if not in_range(leads["heat"], 0.0, 100.0):
			errs.append(id + " heat " + str(leads["heat"]))
		if not in_range(leads["gold"], 0.0, 100000.0):
			errs.append(id + " gold " + str(leads["gold"]))
	ok_list(errs, "rumors: schema, ascii text, item refs and lead ranges")

	var count_errs: Array = []
	if int(tag_counts.get("treasure", 0)) < 5:
		count_errs.append("treasure %d" % int(tag_counts.get("treasure", 0)))
	if int(tag_counts.get("trap", 0)) < 5:
		count_errs.append("trap %d" % int(tag_counts.get("trap", 0)))
	if int(tag_counts.get("item", 0)) < 4:
		count_errs.append("item %d" % int(tag_counts.get("item", 0)))
	if int(tag_counts.get("nothing", 0)) < 4:
		count_errs.append("nothing %d" % int(tag_counts.get("nothing", 0)))
	if int(tag_counts.get("legend", 0)) != 3:
		count_errs.append("legend %d" % int(tag_counts.get("legend", 0)))
	ok_list(count_errs, "rumors: 5 treasure, 5 trap, 4 item, 4 nothing, 3 legend", str(tag_counts))

	var chain_errs: Array = []
	for c in ["saltmouth", "siren_crown", "kraken_eye"]:
		if not chains.has(c):
			chain_errs.append(c + " chain missing")
	ok_list(chain_errs, "rumors: three legend chains point at the three legendary treasures")

func _check_contracts(contracts: Dictionary) -> void:
	var errs: Array = []
	var titles: Dictionary = {}
	var prog_seen: Dictionary = {}
	var admiral: Dictionary = {}
	for key in contracts.keys():
		var c: Dictionary = contracts[key]
		var id: String = String(key)
		if String(c.get("id", "")) != id:
			errs.append(id + " id/key mismatch")
		var incomplete: bool = false
		for k in ["id", "kind", "title", "desc", "target", "reward", "wanted_delta", "danger_min", "progression"]:
			if not c.has(k):
				errs.append(id + " missing " + k)
				incomplete = true
		if incomplete or not c.has("progression"):
			continue
		if not CONTRACT_KINDS.has(String(c["kind"])):
			errs.append(id + " kind " + String(c["kind"]))
		if not is_ascii_text(c["title"]) or not is_ascii_text(c["desc"]) or not is_ascii_text(c["target"]):
			errs.append(id + " title/desc/target not ascii")
		if not is_int(c["reward"]) or not in_range(c["reward"], 60.0, 900.0):
			errs.append(id + " reward " + str(c["reward"]))
		if not is_int(c["wanted_delta"]) or not in_range(c["wanted_delta"], -10.0, 30.0):
			errs.append(id + " wanted_delta " + str(c["wanted_delta"]))
		if not in_range(c["danger_min"], 0.0, 1.0):
			errs.append(id + " danger_min " + str(c["danger_min"]))
		if not is_int(c["progression"]) or not in_range(c["progression"], 0.0, 3.0):
			errs.append(id + " progression " + str(c["progression"]))
		else:
			prog_seen[int(c["progression"])] = true
		var title: String = String(c["title"])
		if titles.has(title):
			errs.append("duplicate title " + title)
		titles[title] = true
		if String(c["target"]) == "admiral_fleet":
			admiral = c
	ok_list(errs, "contracts: schema, kinds, rewards 60..900, wanted_delta -10..30, progression 0..3")

	var prog_errs: Array = []
	for step in [1, 2, 3]:
		if not prog_seen.has(step):
			prog_errs.append("progression %d missing" % step)
	if admiral.is_empty():
		prog_errs.append("no admiral_fleet contract")
	elif int(admiral.get("progression", 0)) != 3:
		prog_errs.append("admiral progression " + str(admiral.get("progression", 0)))
	elif int(admiral.get("reward", 0)) != 900:
		prog_errs.append("admiral reward " + str(admiral.get("reward", 0)))
	var empress: int = 0
	for title in titles.keys():
		if String(title).contains("The Empress of Saltmouth"):
			empress += 1
	if empress < 3:
		prog_errs.append("empress titles %d" % empress)
	ok_list(prog_errs, "contracts: Saltmouth framework has three fragments and a final admiral hunt")

	var side: int = 0
	for key in contracts.keys():
		if int(contracts[key]["progression"]) == 0:
			side += 1
	ok(side >= 8, "contracts: at least 8 side contracts", "side=%d total=%d" % [side, contracts.size()])

# ---------------------------------------------------------------------------
# region events
# ---------------------------------------------------------------------------
func _check_event(e: Dictionary, errs: Array) -> void:
	for k in ["id", "title", "text", "kind", "options", "applies"]:
		if not e.has(k):
			errs.append("event missing " + k)
			return
	if not is_ascii_text(e["title"]):
		errs.append("event title not ascii")
	if not is_ascii_text(e["text"]):
		errs.append("event text not ascii")
	if not EVENT_KINDS.has(String(e["kind"])):
		errs.append("event kind " + String(e["kind"]))
	var opts = e["options"]
	if typeof(opts) != TYPE_ARRAY or opts.size() < 2 or opts.size() > 3:
		errs.append("event options not 2..3")
	else:
		var opt_ids: Dictionary = {}
		for o in opts:
			if typeof(o) != TYPE_DICTIONARY:
				errs.append("option not a dict")
				continue
			for k in ["id", "label", "cost", "risk"]:
				if not o.has(k):
					errs.append("option missing " + k)
			if not is_ascii_text(String(o.get("label", ""))):
				errs.append("option label not ascii")
			if typeof(o.get("cost")) != TYPE_STRING or String(o.get("cost", "")).strip_edges() == "":
				errs.append("option cost empty")
			elif not is_ascii_text(o.get("cost")):
				errs.append("option cost not ascii")
			if not in_range(o.get("risk"), 0.0, 1.0):
				errs.append("option risk " + str(o.get("risk")))
			var oid: String = String(o.get("id", ""))
			if opt_ids.has(oid):
				errs.append("duplicate option id " + oid)
			opt_ids[oid] = true
	var ap = e["applies"]
	if typeof(ap) != TYPE_DICTIONARY:
		errs.append("applies not a dict")
		return
	for k in ["danger", "heat"]:
		if not ap.has(k):
			errs.append("applies missing " + k)
		elif not in_range(ap[k], 0.0, 100.0):
			errs.append("applies %s=%s outside 0..100" % [k, str(ap[k])])

func _count_kind(ev, seed_value: int, region: Dictionary, ship: Dictionary, rolls: int, kind: String) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var n: int = 0
	for i in rolls:
		var e: Dictionary = ev.roll(rng, region, ship)
		if not e.is_empty() and String(e["kind"]) == kind:
			n += 1
	return n

func _ids_sequence(ev, seed_value: int, region: Dictionary, ship: Dictionary, rolls: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var s: String = ""
	for i in rolls:
		var e: Dictionary = ev.roll(rng, region, ship)
		s += "-" if e.is_empty() else String(e["id"]) + ","
	return s

func _test_region_events(ev) -> void:
	var rich := {"id": "r_rich", "name": "Dead Water", "danger": 0.85, "faction": "crown"}
	var calm := {"id": "r_calm", "name": "Calm Reach", "danger": 0.10, "faction": "neutral"}
	var idle := {"name": "The Black Wake", "morale": 0.80, "cargo": {}, "rations": 12.0, "wanted": 0.0}
	var active := {"name": "The Black Wake", "morale": 0.25, "cargo": {"rum": 4}, "rations": 4.0, "wanted": 55.0}

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261231
	var empty: int = 0
	var ids: Dictionary = {}
	var kinds: Dictionary = {}
	var errs: Array = []
	var seen: int = 0
	for i in 2000:
		var e: Dictionary = ev.roll(rng, rich, active)
		if e.is_empty():
			empty += 1
			continue
		seen += 1
		ids[String(e["id"])] = true
		kinds[String(e["kind"])] = int(kinds.get(String(e["kind"]), 0)) + 1
		_check_event(e, errs)
	var ratio: float = float(empty) / 2000.0
	ok(ratio >= 0.45 and ratio <= 0.75, "region events: about 45..75 percent of 2000 rolls are quiet", "quiet=%.3f" % ratio)
	ok(seen >= 400, "region events: fires often enough to be playable", "events=%d" % seen)
	ok(ids.size() >= 9, "region events: at least 9 distinct event ids", "ids=%d" % ids.size())
	ok_list(errs, "region events: shape, 2..3 options, ascii text, applies inside 0..100")

	var kind_errs: Array = []
	for k in kinds.keys():
		if not EVENT_KINDS.has(String(k)):
			kind_errs.append(String(k))
	ok_list(kind_errs, "region events: every kind is in the frozen enum", str(kinds))

	# calm region: no storm, no plague, no mutiny, no navy tip with idle ship
	var storm: int = _count_kind(ev, 11, calm, idle, 1200, "storm")
	var plague: int = _count_kind(ev, 12, calm, idle, 1200, "plague")
	var mutiny: int = _count_kind(ev, 13, calm, idle, 1200, "mutiny")
	var tip: int = _count_kind(ev, 14, calm, idle, 1200, "navy_tip")
	ok(storm == 0, "region events: never a storm in a danger < 0.4 region", "storm=%d" % storm)
	ok(plague == 0, "region events: no plague without cargo or low rations", "plague=%d" % plague)
	ok(mutiny == 0, "region events: no mutiny when morale is steady", "mutiny=%d" % mutiny)
	ok(tip == 0, "region events: no navy tip without a wanted level", "navy_tip=%d" % tip)

	# storms near the gate
	var storm_low: int = _count_kind(ev, 21, {"id": "r_39", "name": "Low Ground", "danger": 0.39}, idle, 1500, "storm")
	var storm_edge: int = _count_kind(ev, 22, {"id": "r_40", "name": "Edge Water", "danger": 0.40}, idle, 1500, "storm")
	ok(storm_low == 0, "region events: danger 0.39 stays storm free", "storm=%d" % storm_low)
	ok(storm_edge > 0, "region events: danger 0.40 can produce a storm", "storm=%d" % storm_edge)

	# gates that open
	var plague_cargo: int = _count_kind(ev, 23, calm, {"name": "Black Wake", "morale": 0.8, "cargo": {"rum": 3}, "rations": 12.0, "wanted": 0.0}, 1200, "plague")
	var plague_hungry: int = _count_kind(ev, 24, calm, {"name": "Black Wake", "morale": 0.8, "cargo": {}, "rations": 2.0, "wanted": 0.0}, 1200, "plague")
	var mutiny_low: int = _count_kind(ev, 25, rich, {"name": "Black Wake", "morale": 0.2, "cargo": {}, "rations": 12.0, "wanted": 0.0}, 1200, "mutiny")
	var tip_high: int = _count_kind(ev, 26, rich, {"name": "Black Wake", "morale": 0.8, "cargo": {}, "rations": 12.0, "wanted": 60.0}, 1200, "navy_tip")
	ok(plague_cargo > 0, "region events: plague boards a ship with cargo", "plague=%d" % plague_cargo)
	ok(plague_hungry > 0, "region events: plague finds a ship with low rations", "plague=%d" % plague_hungry)
	ok(mutiny_low > 0, "region events: mutiny whispers when morale is low", "mutiny=%d" % mutiny_low)
	ok(tip_high > 0, "region events: navy tips come at high wanted", "navy_tip=%d" % tip_high)

	# every option id is resolvable and keeps applies in range
	var opt_count: int = 0
	var bad_opt: Array = []
	for i in 600:
		var e: Dictionary = ev.roll(rng, rich, idle)
		if e.is_empty():
			continue
		for o in e["options"]:
			opt_count += 1
			var ap: Dictionary = e["applies"]
			var d: float = float(ap.get("danger", 0.0))
			var h: float = float(ap.get("heat", 0.0))
			if d < 0.0 or d > 100.0 or h < 0.0 or h > 100.0:
				bad_opt.append(String(o["id"]))
	ok(opt_count >= 500, "region events: options resolve for every fired event", "options=%d" % opt_count)
	ok_list(bad_opt, "region events: applying any option keeps danger/heat inside 0..100")

	# determinism
	var a: String = _ids_sequence(ev, 5150, rich, idle, 300)
	var b: String = _ids_sequence(ev, 5150, rich, idle, 300)
	ok(a == b, "region events: same seed gives the same 300-roll sequence")
	var c: String = _ids_sequence(ev, 5151, rich, idle, 300)
	ok(c != a, "region events: a different seed gives a different sequence")

# ---------------------------------------------------------------------------
# tavern rumours
# ---------------------------------------------------------------------------
func _test_rumors(qr, rumors: Dictionary, items: Dictionary) -> void:
	var counts: Dictionary = {"treasure": 0, "trap": 0, "item": 0, "nothing": 0, "legend": 0}
	var seen_ids: Dictionary = {}
	var empty: int = 0
	var errs: Array = []
	for i in 300:
		var o: Dictionary = qr.roll()
		if o.is_empty():
			empty += 1
			continue
		for k in ["rumor", "text", "outcome", "hint"]:
			if not o.has(k):
				errs.append("roll missing " + k)
		var outcome: String = String(o.get("outcome", ""))
		if not counts.has(outcome):
			errs.append("bad outcome " + outcome)
			continue
		counts[outcome] = int(counts[outcome]) + 1
		seen_ids[String(o.get("rumor", ""))] = true
		if not is_ascii_text(o.get("text", "")):
			errs.append("text not ascii")
		if not is_ascii_text(o.get("hint", "")):
			errs.append("hint not ascii")
	ok(empty > 0 and empty < 300, "rumors: some rolls return nothing", "quiet=%d/300" % empty)
	ok(seen_ids.size() >= 6, "rumors: 300 rolls spread over several rumours", "distinct=%d" % seen_ids.size())
	ok_list(errs, "rumors: roll shape, outcome enum and ascii text")
	ok(int(counts["treasure"]) >= 5, "rumors: treasure turns up", "n=%d" % int(counts["treasure"]))
	ok(int(counts["trap"]) >= 5, "rumors: traps turn up", "n=%d" % int(counts["trap"]))
	ok(int(counts["item"]) >= 5, "rumors: item leads turn up", "n=%d" % int(counts["item"]))
	ok(int(counts["nothing"]) >= 5, "rumors: drunk and empty-handed happens", "n=%d" % int(counts["nothing"]))
	ok(int(counts["legend"]) >= 1, "rumors: legend chains turn up for a famous captain", "n=%d" % int(counts["legend"]))
	print("RUMOR MIX treasure=%d trap=%d item=%d nothing=%d legend=%d quiet=%d" % [
		int(counts["treasure"]), int(counts["trap"]), int(counts["item"]), int(counts["nothing"]),
		int(counts["legend"]), empty])

	# low renown never sees the gated legends
	var low = QuestRumors.new(0, 0.5, 909)
	var low_legend: int = 0
	for i in 200:
		var o2: Dictionary = low.roll()
		if not o2.is_empty() and String(o2["outcome"]) == "legend":
			low_legend += 1
	ok(low_legend == 0, "rumors: renown 0 never hears a legend chain", "legend=%d" % low_legend)

	# determinism
	var r1 = QuestRumors.new(600, 0.5, 4242)
	var r2 = QuestRumors.new(600, 0.5, 4242)
	var s1: String = ""
	var s2: String = ""
	for i in 200:
		s1 += String(r1.roll().get("rumor", "-"))
		s2 += String(r2.roll().get("rumor", "-"))
	ok(s1 == s2, "rumors: same seed gives the same 200-roll sequence")
	var r3 = QuestRumors.new(600, 0.5, 4243)
	var s3: String = ""
	for i in 200:
		s3 += String(r3.roll().get("rumor", "-"))
	ok(s3 != s1, "rumors: a different seed gives a different sequence")

	# apply: treasure adds a map
	var p_map := {"maps": [], "items": [], "flags": {}, "wanted": 0.0, "gold": 0.0}
	var res_map: Dictionary = qr.apply({"rumor": "rumor_salt_pits", "outcome": "treasure", "text": "x", "hint": "y"}, p_map)
	ok(String(res_map.get("flag", "")) == "map", "rumors: treasure sets flag map", String(res_map.get("flag", "")))
	ok(p_map["maps"].size() == 1, "rumors: treasure adds exactly one map", "maps=%d" % p_map["maps"].size())
	if p_map["maps"].size() == 1:
		var m: Dictionary = p_map["maps"][0]
		var map_errs: Array = []
		for k in ["id", "pos", "label", "chain", "found"]:
			if not m.has(k):
				map_errs.append(k)
		if typeof(m.get("pos")) != TYPE_VECTOR2:
			map_errs.append("pos not Vector2")
		if not is_ascii_text(String(m.get("label", ""))):
			map_errs.append("label not ascii")
		if bool(m.get("found", true)):
			map_errs.append("found must start false")
		ok_list(map_errs, "rumors: treasure map has id/pos/label/chain/found")

	# apply: nothing returns the drunk line
	var p_drink := {"maps": [], "items": [], "flags": {}, "wanted": 0.0}
	var res_drink: Dictionary = qr.apply({"rumor": "rumor_nothing_drunk", "outcome": "nothing"}, p_drink)
	ok(String(res_drink.get("flag", "")) == "drunk", "rumors: nothing sets flag drunk", String(res_drink.get("flag", "")))
	ok(float(res_drink.get("gold", -1.0)) == 0.0, "rumors: nothing pays no gold")
	ok(is_ascii_text(res_drink.get("text", "")), "rumors: nothing still has a joke line", String(res_drink.get("text", "")))
	ok(p_drink["maps"].size() == 0, "rumors: nothing adds no map")

	# apply: trap raises heat and queues an ambush
	var p_trap := {"maps": [], "items": [], "flags": {}, "wanted": 5.0}
	var res_trap: Dictionary = qr.apply({"rumor": "rumor_trap_quiet_cove", "outcome": "trap"}, p_trap)
	ok(String(res_trap.get("flag", "")) == "ambush", "rumors: trap sets flag ambush", String(res_trap.get("flag", "")))
	ok(bool(p_trap["flags"].get("ambush_pending", false)), "rumors: trap queues ambush_pending")
	ok(float(p_trap["wanted"]) > 5.0, "rumors: trap raises wanted", "wanted=%.1f" % float(p_trap["wanted"]))

	# apply: item adds gear
	var p_item := {}
	var res_item: Dictionary = qr.apply({"rumor": "rumor_item_surgeon_kit", "outcome": "item"}, p_item)
	ok(typeof(p_item.get("items")) == TYPE_ARRAY and p_item["items"].has("medicine") and p_item["items"].has("liniment"),
		"rumors: item lead adds the promised gear", str(p_item.get("items")))
	ok(String(res_item.get("flag", "")) == "item", "rumors: item lead sets flag item")

	# apply: legend adds a chained map
	var chains: Array = ["saltmouth", "siren_crown", "kraken_eye"]
	var legend_ids: Array = ["rumor_legend_saltmouth", "rumor_legend_siren_crown", "rumor_legend_kraken_eye"]
	for i in chains.size():
		var p_leg := {}
		var res_leg: Dictionary = qr.apply({"rumor": String(legend_ids[i]), "outcome": "legend"}, p_leg)
		var good: bool = String(res_leg.get("chain", "")) == String(chains[i])
		good = good and typeof(p_leg.get("maps")) == TYPE_ARRAY and p_leg["maps"].size() == 1
		if good:
			good = String(p_leg["maps"][0].get("chain", "")) == String(chains[i])
		ok(good, "rumors: legend %s adds a chained map" % String(chains[i]), String(res_leg.get("chain", "")))

	# no outcome crashes an empty player
	var crash_errs: Array = []
	for tag in RUMOR_TAGS:
		var p_empty := {}
		var res: Dictionary = qr.apply({"rumor": _rumor_id_for_tag(rumors, tag), "outcome": tag}, p_empty)
		if typeof(res) != TYPE_DICTIONARY:
			crash_errs.append(tag)
	ok_list(crash_errs, "rumors: apply() on an empty player works for every outcome")

	var weird: Dictionary = qr.apply({"rumor": "rumor_missing", "outcome": "unknown"}, {})
	ok(String(weird.get("flag", "")) == "drunk", "rumors: unknown outcome degrades to the drunk line", String(weird.get("flag", "")))

func _rumor_id_for_tag(rumors: Dictionary, tag: String) -> String:
	var keys: Array = rumors.keys()
	keys.sort()
	for key in keys:
		if String(rumors[key].get("tag", "")) == tag:
			return String(key)
	return ""

# ---------------------------------------------------------------------------
# contracts
# ---------------------------------------------------------------------------
func _test_contracts(qc, defs: Dictionary) -> void:
	var ports: Array = [
		{"id": "port_calm", "region": "r_calm", "region_name": "Calm Reach", "danger": 0.10},
		{"id": "port_mid", "region": "r_mid", "region_name": "Middle Ground", "danger": 0.40},
		{"id": "port_rough", "region": "r_rough", "region_name": "Dead Water", "danger": 0.75}
	]
	var errs: Array = []
	var seen_prog: bool = false
	var sizes: Dictionary = {}
	for port in ports:
		for ren in [0, 30, 200, 500]:
			var list: Array = qc.board(port, int(ren))
			sizes["%s/%d" % [String(port["id"]), int(ren)]] = list.size()
			if list.size() < 4 or list.size() > 8:
				errs.append("size %d at %s renown %d" % [list.size(), String(port["id"]), int(ren)])
			var local_ids: Dictionary = {}
			var side_count: int = 0
			for c in list:
				var cid: String = String(c.get("id", ""))
				if local_ids.has(cid):
					errs.append("duplicate " + cid)
				local_ids[cid] = true
				if not defs.has(cid):
					errs.append("unknown contract " + cid)
					continue
				var prog: int = int(c.get("progression", 0))
				if prog == 0:
					side_count += 1
				if prog > 0:
					seen_prog = true
					var gate: int = int(GATES[clampi(prog - 1, 0, GATES.size() - 1)])
					if int(ren) < gate:
						errs.append("%s locked at renown %d" % [cid, int(ren)])
				var dm: float = float(c.get("danger_min", 0.0))
				if dm > float(port["danger"]) + 0.36:
					errs.append("%s too hot for %s (%.2f > %.2f)" % [cid, String(port["id"]), dm, float(port["danger"])])
				if not is_ascii_text(c.get("title", "")):
					errs.append("title not ascii")
			if side_count < 2:
				errs.append("only %d side jobs at %s renown %d" % [side_count, String(port["id"]), int(ren)])
	ok_list(errs, "contracts: board 4..8, no duplicates, danger fit, renown gates and side work", str(sizes))
	ok(seen_prog, "contracts: framework steps reach the board at high renown")
	var nested: Array = qc.board({"id": "port_nested", "region": {"id": "r_nested", "danger": 0.70}}, 500)
	ok(nested.size() >= 4 and nested.size() <= 8, "contracts: a port may carry its region dict", "size=%d" % nested.size())

	# the same board is reproduced for the same seed and port
	var again: Array = qc.board(ports[2], 500)
	var first: Array = qc.board(ports[2], 500)
	ok(ids_of(first) == ids_of(again), "contracts: board is deterministic for seed + port + renown",
		str(ids_of(first)))
	var qc2 = QuestContracts.new(777)
	ok(ids_of(qc2.board(ports[2], 500)) == ids_of(first), "contracts: a second instance with the same seed agrees")

	# returned contracts are copies
	if not first.is_empty():
		first[0]["reward"] = -999
	var fresh: Array = qc.board(ports[2], 500)
	var bad_copy: bool = false
	for c in fresh:
		if int(c.get("reward", 1)) < 0:
			bad_copy = true
	ok(not bad_copy, "contracts: board hands out copies, not the data")

	# accept: renown and fragment gates
	var p := {"gold": 0.0, "renown": 0, "wanted": 0.0, "maps": [], "items": [], "flags": {}}
	var f1: Dictionary = defs["saltmouth_fragment_1"]
	var f2: Dictionary = defs["saltmouth_fragment_2"]
	var f3: Dictionary = defs["saltmouth_fragment_3"]
	var admiral: Dictionary = defs["saltmouth_admiral"]
	ok(not qc.accept(p, f1), "contracts: renown 0 cannot accept framework step 1")
	p["renown"] = 500
	ok(qc.accept(p, f1), "contracts: renown 500 accepts framework step 1")
	ok(not qc.accept(p, f1), "contracts: a taken contract cannot be accepted twice")
	ok(not qc.accept(p, f2), "contracts: step 2 needs the first fragment")
	var c1: Dictionary = qc.complete(p, f1)
	ok(float(c1["gold"]) > 0.0, "contracts: step 1 pays", str(c1))
	var fw1: Dictionary = qc.progress_framework(p)
	ok(int(fw1["step"]) == 1 and not bool(fw1["complete"]), "contracts: one fragment is not the framework")
	ok(qc.accept(p, f2), "contracts: step 2 opens after one fragment")
	ok(not qc.accept(p, f3), "contracts: step 3 needs two fragments")
	qc.complete(p, f2)
	ok(qc.accept(p, f3), "contracts: step 3 opens after two fragments")
	ok(not qc.accept(p, admiral), "contracts: the admiral hunt needs all three fragments")
	var before: float = float(p["gold"])
	var c3: Dictionary = qc.complete(p, f3)
	var fw3: Dictionary = qc.progress_framework(p)
	ok(int(fw3["step"]) == 3 and bool(fw3["complete"]), "contracts: three fragments complete the framework", str(fw3))
	ok(float(c3["gold"]) > 0.0 and float(p["gold"]) > before, "contracts: step 3 pays")
	ok(qc.accept(p, admiral), "contracts: the admiral hunt opens after three fragments")
	p["wanted"] = 95.0
	var adm: Dictionary = qc.complete(p, admiral)
	ok(float(adm["gold"]) == 900.0, "contracts: the admiral hunt pays 900", str(adm))
	ok(float(adm["wanted"]) <= 100.0 and float(p["wanted"]) <= 100.0, "contracts: wanted clamps at 100", str(adm["wanted"]))
	var dup: Dictionary = qc.complete(p, f1)
	ok(float(dup["gold"]) == 0.0, "contracts: completing twice pays nothing", str(dup))
	ok(p["maps"].size() >= 3, "contracts: three fragment maps were added", "maps=%d" % p["maps"].size())

	# progress_framework on an empty player
	var empty_player := {}
	var fw_empty: Dictionary = qc.progress_framework(empty_player)
	ok(int(fw_empty["step"]) == 0 and bool(fw_empty["complete"]) == false, "contracts: framework starts at step 0",
		str(fw_empty))

	# negative and empty rewards never produce negative gold
	var poor := {"gold": 0.0, "renown": 0, "wanted": 0.0, "maps": [], "items": [], "flags": {}}
	var neg: Dictionary = qc.complete(poor, {"id": "test_neg", "reward": -50.0, "progression": 0, "danger_min": 0.0})
	ok(float(neg["gold"]) >= 0.0 and float(poor["gold"]) >= 0.0, "contracts: negative reward yields zero gold", str(neg))
	var none: Dictionary = qc.complete(poor, {})
	ok(float(none["gold"]) == 0.0, "contracts: an empty contract pays nothing", str(none))
