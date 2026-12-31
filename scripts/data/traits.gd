extends RefCounted
## Crew personality traits (contract round 8). Section "traits", keyed by trait id.
##
## One row per trait: an English display name, a one-line flavour line in pirate voice,
## and a `weights` dict of mechanical modifiers. The frozen crew state carries `trait`;
## every system that needs a personality number reads it from here, so the project keeps
## exactly one trait table. Unknown ids and keys read 0.0, which keeps a save full of
## made-up trait ids playable instead of fatal.
##
## Weight keys (12), sorted:
##   bad_omen      morale effect in an omen context (sirens, monsters, wrecks, cursed water)
##   boarding      additive to the boarding push             (positive = pushes harder)
##   discipline    order on deck                             (positive = steadier crew)
##   drink         share of the daily tot drunk / drink penalty on sailor, gunner, carpenter
##   flee          shift of the individual flee threshold    (positive = breaks sooner)
##   iron          fraction of injury and illness loss kept  (0.5 halves it, 1.0 is normal)
##   morale        daily morale drift                        (positive = steadier)
##   mutiny        scales the chance to join a mutiny        (positive = more mutinous)
##   pump          additive to bilge pumping                 (positive = more water out)
##   reload        additive to gun drill                     (positive = faster reload)
##   seal          additive to leak sealing                  (positive = faster patch)
##   share_bonus   raises the share a member demands         (fraction of the prize)
##
## Every weight except `iron` is held to -0.40..+0.40 by tests/test_traits.gd. `iron` is
## a 0..1 fraction instead: "halves the injury loss" is a multiplier on the loss, not a
## bonus, so it lives on its own scale. `scripts/crew/roster.gd` preloads this file for
## mutiny, drink, iron and boarding, so a trait added here works in the roster without a
## second table being edited by hand.
##
## Pure leaf module: no autoloads, no class_name, no prints. The table is built once and
## cached in a static var; treat defs()/all() as read-only (duplicate(true) before you
## write into a row). Values are only strings, floats and dictionaries, so a row is
## deep-copyable and safe to save.

const SECTION := "traits"

static var _table: Dictionary = {}

func section() -> String:
	return SECTION

func get_defs() -> Dictionary:
	return defs()

## Every trait row, keyed by trait id. Built once, then shared.
static func defs() -> Dictionary:
	if _table.is_empty():
		_table = _build()
	return _table

## Every trait row as a list, sorted by id: the shape DB-style consumers expect.
static func all() -> Array[Dictionary]:
	var table: Dictionary = defs()
	var out: Array[Dictionary] = []
	for id in _sorted_ids(table):
		var row: Variant = table[id]
		if row is Dictionary:
			out.append(row as Dictionary)
	return out

## Sorted trait ids.
static func ids() -> Array:
	return _sorted_ids(defs())

## English display name, or "" for an unknown or empty id.
static func display(id: String) -> String:
	var row: Dictionary = _row(id)
	return String(row.get("name", ""))

## One mechanical weight. 0.0 for an unknown id, an unknown key or a broken value, so a
## caller never needs to know which traits exist or which keys a trait uses.
static func weight(id: String, key: String) -> float:
	var row: Dictionary = _row(id)
	var weights: Variant = row.get("weights", {})
	if typeof(weights) != TYPE_DICTIONARY:
		return 0.0
	var value: Variant = (weights as Dictionary).get(_key(key), 0.0)
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return 0.0
	return float(value)

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

static func _row(id: String) -> Dictionary:
	var key := _key(id)
	if key == "":
		return {}
	var row: Variant = defs().get(key, {})
	return row if row is Dictionary else {}

static func _key(id: String) -> String:
	return String(id).strip_edges().to_lower()

static func _sorted_ids(table: Dictionary) -> Array:
	var out: Array = table.keys()
	out.sort()
	return out

static func _build() -> Dictionary:
	return {
		"brave": {
			"id": "brave", "name": "Brave",
			"desc": "First over the rail and the last to leave; the sea has never once impressed him.",
			"weights": {"boarding": 0.15, "flee": -0.25, "mutiny": -0.30, "morale": 0.05}
		},
		"coward": {
			"id": "coward", "name": "Coward",
			"desc": "Counts the guns before the fight and the boats after; cautious, and proud of it.",
			"weights": {"boarding": -0.20, "flee": 0.30, "morale": -0.05}
		},
		"greedy": {
			"id": "greedy", "name": "Greedy",
			"desc": "Counts the chest twice and the crew once, and swears every prize was under-shared.",
			"weights": {"mutiny": 0.20, "share_bonus": 0.20}
		},
		"loyal": {
			"id": "loyal", "name": "Loyal",
			"desc": "Would follow you up the gallows steps and complain about the weather on the way.",
			"weights": {"flee": -0.10, "mutiny": -0.30, "morale": 0.05}
		},
		"drunkard": {
			"id": "drunkard", "name": "Drunkard",
			"desc": "Drinks the daily tot at dawn and calls it breakfast; the pump misses him anyway.",
			"weights": {"mutiny": 0.05, "drink": 0.25, "discipline": -0.25}
		},
		"gambler": {
			"id": "gambler", "name": "Gambler",
			"desc": "Bets on the wind, the tack and his captain's mood, and loses at all three with style.",
			"weights": {"mutiny": 0.05, "morale": 0.08}
		},
		"superstitious": {
			"id": "superstitious", "name": "Superstitious",
			"desc": "Will not sail on a Friday, and swears the last ship that did is still out there.",
			"weights": {"mutiny": 0.05, "bad_omen": -0.15}
		},
		"mutineer": {
			"id": "mutineer", "name": "Mutineer",
			"desc": "Keeps one list of grievances and a second of the men who agree with him.",
			"weights": {"mutiny": 0.40, "discipline": -0.15}
		},
		"religious": {
			"id": "religious", "name": "Religious",
			"desc": "Prays before the broadside and swears it makes the shot fly straighter.",
			"weights": {"mutiny": -0.20, "morale": 0.15, "discipline": 0.10}
		},
		"surgeon_mate": {
			"id": "surgeon_mate", "name": "Surgeon's Mate",
			"desc": "Can stitch a gut with fishing line and a steady hand, and charges extra for the lint.",
			"weights": {"seal": 0.20, "morale": 0.05}
		},
		"navigators_eye": {
			"id": "navigators_eye", "name": "Navigator's Eye",
			"desc": "Reads a horizon like a ledger and finds the reef before the lookout does.",
			"weights": {"reload": 0.10, "flee": -0.10}
		},
		"iron_constitution": {
			"id": "iron_constitution", "name": "Iron Constitution",
			"desc": "Drowned once, shot twice and drunk through the lot, and still on his feet.",
			"weights": {"iron": 0.50}
		},
		"simpleton": {
			"id": "simpleton", "name": "Simpleton",
			"desc": "Cannot tell a topsail from a topgallant, but works hard at whichever is handy.",
			"weights": {"reload": -0.15, "pump": -0.10, "discipline": -0.20}
		},
		"cutthroat": {
			"id": "cutthroat", "name": "Cutthroat",
			"desc": "Boards with a grin and a blade, and shares the prize as he sees fit, which is most of it.",
			"weights": {"boarding": 0.10, "mutiny": 0.10}
		},
		"homesick": {
			"id": "homesick", "name": "Homesick",
			"desc": "Sings the same shore song every night and swears the port he left was better.",
			"weights": {"flee": 0.20, "mutiny": 0.05, "morale": -0.15}
		},
		"contractor": {
			"id": "contractor", "name": "Contractor",
			"desc": "Talks shares like a merchant and smiles like a man who has already counted.",
			"weights": {"share_bonus": 0.10, "morale": 0.05}
		}
	}
