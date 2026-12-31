extends RefCounted
## Tavern rumours with outcomes (contract round 5).
## _init(rep, danger, rng_seed); roll() returns {} when the tavern has nothing worth
## repeating, else {"rumor", "text", "outcome", "hint"}. apply(outcome, player) mutates
## the player and returns a small summary. Same seed always gives the same sequence.

const RumorData = preload("res://scripts/data/rumors.gd")
const ItemData = preload("res://scripts/data/items.gd")

const TALK_CHANCE := 0.72
const CHAIN_OF := {
	"rumor_legend_saltmouth": "saltmouth",
	"rumor_legend_siren_crown": "siren_crown",
	"rumor_legend_kraken_eye": "kraken_eye"
}
const CHAIN_LABEL := {
	"saltmouth": "The Empress of Saltmouth",
	"siren_crown": "The Siren Crown",
	"kraken_eye": "The Kraken Eye"
}
const JOKES := [
	"You are certain the story was worth the walk, and you cannot remember it.",
	"The tavern keeper refills your cup and says the treasure is in the next one.",
	"You wake with sand in your boots and somebody else's hat on your head.",
	"A parrot on the bar says the same three words, and none of them are directions.",
	"The mermaid was a rumour, and the rumour was a mermaid."
]

var _rep: int = 0
var _danger: float = 0.4
var _rng: RandomNumberGenerator
var _defs: Dictionary = {}
var _item_defs: Dictionary = {}

func _init(rep: int, danger: float, rng_seed: int) -> void:
	_rep = rep
	_danger = clampf(danger, 0.0, 1.0)
	_rng = RandomNumberGenerator.new()
	_rng.seed = rng_seed
	_defs = RumorData.new().get_defs()
	_item_defs = ItemData.new().get_defs()

func roll() -> Dictionary:
	if _defs.is_empty():
		return {}
	if _rng.randf() > TALK_CHANCE:
		return {}
	var ids: Array = _candidates()
	if ids.is_empty():
		return {}
	var pick: String = _pick(ids)
	var def: Dictionary = _defs[pick]
	var tag: String = String(def.get("tag", "nothing"))
	return {
		"rumor": pick,
		"text": String(def.get("text", "")),
		"outcome": tag,
		"hint": _hint(pick, def)
	}

func apply(outcome: Dictionary, player: Dictionary) -> Dictionary:
	_ensure(player)
	var id: String = String(outcome.get("rumor", ""))
	var tag: String = String(outcome.get("outcome", "nothing"))
	var def: Dictionary = _defs.get(id, {})
	var leads: Dictionary = def.get("leads_to", {})
	match tag:
		"treasure":
			return _apply_treasure(id, leads, player)
		"item":
			return _apply_item(id, leads, player)
		"trap":
			return _apply_trap(id, leads, player)
		"legend":
			return _apply_legend(id, leads, player)
		_:
			return {
				"gold": 0.0,
				"flag": "drunk",
				"text": _joke(id),
				"rumor": id
			}

# ------------------------------------------------------------------------- internals

func _candidates() -> Array:
	var ids: Array = []
	var keys: Array = _defs.keys()
	keys.sort()
	for key in keys:
		var id: String = String(key)
		var def: Dictionary = _defs[id]
		if _rep >= int(def.get("min_renown", 0)):
			ids.append(id)
	return ids

func _pick(ids: Array) -> String:
	var weights: Array = []
	var total: float = 0.0
	for id in ids:
		var w: float = _weight(_defs[id])
		weights.append(w)
		total += w
	if total <= 0.0:
		return String(ids[_rng.randi_range(0, ids.size() - 1)])
	var roll: float = _rng.randf() * total
	for i in ids.size():
		roll -= float(weights[i])
		if roll <= 0.0:
			return String(ids[i])
	return String(ids[ids.size() - 1])

func _weight(def: Dictionary) -> float:
	var tag: String = String(def.get("tag", "nothing"))
	var w: float = 2.0
	match tag:
		"treasure":
			w = 3.0
		"trap":
			w = 2.2
		"item":
			w = 1.6
		"nothing":
			w = 2.0
		"legend":
			w = 1.2
	var dd: float = absf(float(def.get("danger", 0.3)) - _danger)
	w *= clampf(1.15 - dd * 0.9, 0.35, 1.15)
	if not bool(def.get("repeatable", false)):
		w *= 0.8
	return w

func _hint(id: String, def: Dictionary) -> String:
	var tag: String = String(def.get("tag", "nothing"))
	var leads: Dictionary = def.get("leads_to", {})
	match tag:
		"legend":
			var chain: String = _chain_for(id, leads)
			return "That tale has a beginning and an end, and the end is a-cold. Follow it to %s." % String(CHAIN_LABEL.get(chain, "an old grave"))
		"treasure":
			if bool(leads.get("map", false)):
				return "There is a chart in it somewhere. Take a shovel and a grapnel, and a crew you can trust."
			return "Coin, if the tale is true, and a long walk for it."
		"item":
			var items: Array = leads.get("items", [])
			var names: Array = []
			for it in items:
				var iid: String = String(it)
				if _item_defs.has(iid):
					names.append(String(_item_defs[iid].get("name", iid)))
				else:
					names.append(iid)
			if names.is_empty():
				return "Someone in this port has the thing, and will sell it for drink."
			return "Word is that %s is for sale in this port, and the seller is in the bar now." % ", ".join(PackedStringArray(names))
		"trap":
			return "The tale is too clean. Keep the crew armed and the boats ready."
		_:
			return "You will hear the rest of it from a drunker man, and pay for the next round."

func _joke(id: String) -> String:
	var idx: int = int((id.hash() & 0x7fffffff) % JOKES.size())
	return String(JOKES[idx])

func _apply_treasure(id: String, leads: Dictionary, player: Dictionary) -> Dictionary:
	var map: Dictionary = _make_map(id, "treasure")
	if not _has_map(player, String(map["id"])):
		player["maps"].append(map)
	var gold: float = maxf(0.0, float(leads.get("gold", 0.0)))
	var heat: float = maxf(0.0, float(leads.get("heat", 0.0)))
	if gold > 0.0:
		player["gold"] = float(player.get("gold", 0.0)) + gold
	if heat > 0.0:
		player["wanted"] = clampf(float(player.get("wanted", 0.0)) + heat, 0.0, 100.0)
	return {
		"gold": gold,
		"flag": "map",
		"map": map,
		"text": "The chart is wet, torn and probably honest. You have a bearing now."
	}

func _apply_item(id: String, leads: Dictionary, player: Dictionary) -> Dictionary:
	var granted: Array = []
	var items: Array = leads.get("items", [])
	for it in items:
		var iid: String = String(it)
		if not granted.has(iid):
			granted.append(iid)
		if not player["items"].has(iid):
			player["items"].append(iid)
	if granted.is_empty():
		granted.append("rope")
		if not player["items"].has("rope"):
			player["items"].append("rope")
	return {
		"gold": 0.0,
		"flag": "item",
		"items": granted,
		"text": "The seller takes your coin, progress and a little of your dignity. The gear is good."
	}

func _apply_trap(id: String, leads: Dictionary, player: Dictionary) -> Dictionary:
	var heat: float = float(leads.get("heat", 8.0))
	if heat <= 0.0:
		heat = 8.0
	player["wanted"] = clampf(float(player.get("wanted", 0.0)) + heat, 0.0, 100.0)
	player["flags"]["ambush_pending"] = true
	return {
		"gold": 0.0,
		"flag": "ambush",
		"heat": heat,
		"text": "The room goes quiet at the wrong moment. There are too many men by the door, and one of them has your chart."
	}

func _apply_legend(id: String, leads: Dictionary, player: Dictionary) -> Dictionary:
	var chain: String = _chain_for(id, leads)
	var map: Dictionary = _make_map(id, chain)
	if not _has_map(player, String(map["id"])):
		player["maps"].append(map)
	return {
		"gold": 0.0,
		"flag": "legend",
		"chain": chain,
		"map": map,
		"text": "That is no tavern tale. Somewhere out there the sea is holding its breath, and so are you."
	}

func _chain_for(id: String, leads: Dictionary) -> String:
	if CHAIN_OF.has(id):
		return String(CHAIN_OF[id])
	var items: Array = leads.get("items", [])
	if items.has("crown_of_tides"):
		return "siren_crown"
	if items.has("kraken_eye"):
		return "kraken_eye"
	if items.has("adria_wrath"):
		return "saltmouth"
	return "saltmouth"

func _make_map(id: String, chain: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(id.hash() & 0x7fffffff) + 17
	var pos := Vector2(rng.randf_range(-9000.0, 9000.0), rng.randf_range(-9000.0, 9000.0))
	return {
		"id": "map_" + id,
		"pos": pos,
		"label": _map_label(id, chain),
		"chain": chain,
		"found": false
	}

func _map_label(id: String, chain: String) -> String:
	if chain == "saltmouth":
		return "The Empress of Saltmouth"
	if chain == "siren_crown":
		return "The Siren Crown"
	if chain == "kraken_eye":
		return "The Kraken Eye"
	var base: String = id.replace("rumor_", "")
	var words: PackedStringArray = base.split("_", false)
	var out: String = ""
	for w in words:
		var word: String = String(w)
		if word.length() > 0:
			out += word.substr(0, 1).to_upper() + word.substr(1) + " "
	return out.strip_edges()

func _has_map(player: Dictionary, map_id: String) -> bool:
	var maps: Array = player["maps"]
	for m in maps:
		if typeof(m) == TYPE_DICTIONARY and String(m.get("id", "")) == map_id:
			return true
	return false

func _ensure(player: Dictionary) -> void:
	if not player.has("maps") or typeof(player["maps"]) != TYPE_ARRAY:
		player["maps"] = []
	if not player.has("items") or typeof(player["items"]) != TYPE_ARRAY:
		player["items"] = []
	if not player.has("flags") or typeof(player["flags"]) != TYPE_DICTIONARY:
		player["flags"] = {}
	if not player.has("wanted"):
		player["wanted"] = 0.0
	elif typeof(player["wanted"]) != TYPE_INT and typeof(player["wanted"]) != TYPE_FLOAT:
		player["wanted"] = 0.0
