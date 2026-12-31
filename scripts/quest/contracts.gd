extends RefCounted
## Tavern contract board and "The Empress of Saltmouth" framework (contract rounds 3-4).
## board(port, renown) hands out 4..8 contracts, side work always available.
## Framework steps unlock at renown 20 / 120 / 400 and pay out three map fragments.
## The admiral hunt opens only once all three fragments are in hand.
## progress_framework() step is the number of fragments collected (0..3).
## Everything is deterministic for a given seed + port + renown.

const ContractData = preload("res://scripts/data/contracts.gd")

const GATES := [20, 120, 400]
const FRAGMENT_STEPS := 3
const FINAL_TARGET := "admiral_fleet"
const FRAMEWORK_CHAIN := "saltmouth"
const DANGER_MARGIN := 0.35
const MIN_BOARD := 4
const MAX_BOARD := 8

var _seed: int = 1
var _defs: Dictionary = {}

func _init(seed: int) -> void:
	_seed = seed
	_defs = ContractData.new().get_defs()

func board(port: Dictionary, renown: int) -> Array:
	var danger: float = _port_danger(port)
	var port_key: String = _port_key(port)
	var rng := RandomNumberGenerator.new()
	rng.seed = (_seed & 0x7fffffff) + int(port_key.hash() & 0x7fffffff) * 31 + int(renown) * 7
	var pool: Array = []
	var keys: Array = _defs.keys()
	keys.sort()
	for key in keys:
		var id: String = String(key)
		if _unlocked(_defs[id], renown):
			pool.append(id)
	if pool.is_empty():
		return []
	var candidates: Array = []
	for id in pool:
		if float(_defs[id].get("danger_min", 0.0)) <= danger + DANGER_MARGIN:
			candidates.append(id)
	if candidates.size() < MIN_BOARD:
		var rest: Array = []
		for id in pool:
			if not candidates.has(id):
				rest.append(id)
		var extra: Array = _ranked(rest, danger)
		_shuffle(extra, rng)
		extra.sort_custom(_fit_less)
		for pair in extra:
			if candidates.size() >= MIN_BOARD:
				break
			candidates.append(String(pair["id"]))
	if candidates.is_empty():
		return []
	var ranked: Array = _ranked(candidates, danger)
	_shuffle(ranked, rng)
	ranked.sort_custom(_fit_less)
	var want: int = MIN_BOARD + rng.randi_range(0, MAX_BOARD - MIN_BOARD)
	if want > ranked.size():
		want = ranked.size()
	var out: Array = []
	for i in want:
		out.append(_defs[String(ranked[i]["id"])].duplicate(true))
	_ensure_side_work(out, candidates, danger, rng)
	return out

func accept(player: Dictionary, contract: Dictionary) -> bool:
	if contract.is_empty() or not contract.has("id"):
		return false
	_ensure(player)
	var id: String = String(contract["id"])
	var taken = player["flags"].get("contracts_taken", [])
	if typeof(taken) != TYPE_ARRAY:
		taken = []
	if taken.has(id):
		return false
	var progression: int = int(contract.get("progression", 0))
	if progression > 0:
		var gate: int = int(GATES[clampi(progression - 1, 0, GATES.size() - 1)])
		if int(player.get("renown", 0)) < gate:
			return false
		var fragments: Array = _fragments(player)
		if is_final(contract):
			if fragments.size() < FRAGMENT_STEPS:
				return false
		elif fragments.size() < progression - 1:
			return false
	taken.append(id)
	player["flags"]["contracts_taken"] = taken
	return true

func complete(player: Dictionary, contract: Dictionary) -> Dictionary:
	_ensure(player)
	var out := {"gold": 0.0, "renown": 0, "wanted": 0.0, "text": ""}
	if contract.is_empty():
		out["text"] = "No contract, no pay."
		return out
	var id: String = String(contract.get("id", ""))
	var done = player["flags"].get("contracts_done", [])
	if typeof(done) != TYPE_ARRAY:
		done = []
	if done.has(id):
		out["text"] = "That bill is settled already."
		return out
	var reward: float = maxf(0.0, float(contract.get("reward", 0.0)))
	var gain: int = 1 + int(round(float(contract.get("danger_min", 0.0)) * 5.0))
	player["gold"] = maxf(0.0, float(player.get("gold", 0.0)) + reward)
	player["renown"] = int(player.get("renown", 0)) + gain
	var wanted: float = clampf(
		float(player.get("wanted", 0.0)) + float(contract.get("wanted_delta", 0.0)), 0.0, 100.0)
	player["wanted"] = wanted
	done.append(id)
	player["flags"]["contracts_done"] = done
	out["gold"] = reward
	out["renown"] = gain
	out["wanted"] = wanted
	out["text"] = "Paid %d gold for %s. The tavern keeper writes it in the book and does not look up." % [
		int(reward), String(contract.get("title", id))]
	var progression: int = int(contract.get("progression", 0))
	if progression > 0 and not is_final(contract):
		var step: int = clampi(progression, 1, FRAGMENT_STEPS)
		var fragments: Array = _fragments(player)
		if not fragments.has(step):
			fragments.append(step)
			fragments.sort()
		player["flags"]["saltmouth_fragments"] = fragments
		_add_fragment_map(player, step)
		var framework: Dictionary = progress_framework(player)
		if bool(framework.get("complete", false)):
			out["text"] = "The three fragments fit. The Empress's flagship is on the chart, and the admiral is looking for you."
	return out

func progress_framework(player: Dictionary) -> Dictionary:
	_ensure(player)
	var fragments: Array = _fragments(player)
	var complete: bool = fragments.size() >= FRAGMENT_STEPS
	if complete:
		player["flags"]["saltmouth_complete"] = true
	return {"step": fragments.size(), "fragments": fragments, "complete": complete}

func is_final(contract: Dictionary) -> bool:
	return String(contract.get("target", "")) == FINAL_TARGET

# ------------------------------------------------------------------------- internals

func _unlocked(contract: Dictionary, renown: int) -> bool:
	var progression: int = int(contract.get("progression", 0))
	if progression <= 0:
		return true
	var gate: int = int(GATES[clampi(progression - 1, 0, GATES.size() - 1)])
	return renown >= gate

func _port_danger(port: Dictionary) -> float:
	for key in ["danger", "region_danger"]:
		if port.has(key):
			var v = port[key]
			if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
				return clampf(float(v), 0.0, 1.0)
	var region_ref = port.get("region", {})
	if typeof(region_ref) == TYPE_DICTIONARY and region_ref.has("danger"):
		return clampf(float(region_ref["danger"]), 0.0, 1.0)
	return 0.4

func _port_key(port: Dictionary) -> String:
	var region_ref = port.get("region", "")
	if typeof(region_ref) == TYPE_DICTIONARY:
		region_ref = region_ref.get("id", "region")
	return String(region_ref) if typeof(region_ref) == TYPE_STRING else String(port.get("id", "port"))

func _fragments(player: Dictionary) -> Array:
	var raw = player["flags"].get("saltmouth_fragments", [])
	var out: Array = []
	if typeof(raw) == TYPE_ARRAY:
		for v in raw:
			var n: int = -1
			if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
				n = int(v)
			elif typeof(v) == TYPE_STRING:
				n = int(String(v))
			if n >= 1 and n <= FRAGMENT_STEPS and not out.has(n):
				out.append(n)
	out.sort()
	return out

func _add_fragment_map(player: Dictionary, step: int) -> void:
	var map := {
		"id": "map_saltmouth_fragment_%d" % step,
		"pos": Vector2(4200.0 + float(step) * 130.0, -3600.0 - float(step) * 90.0),
		"label": "Fragment %d of the Empress's Chart" % step,
		"chain": FRAMEWORK_CHAIN,
		"found": false
	}
	for m in player["maps"]:
		if typeof(m) == TYPE_DICTIONARY and String(m.get("id", "")) == String(map["id"]):
			return
	player["maps"].append(map)

func _ranked(ids: Array, danger: float) -> Array:
	var pairs: Array = []
	for id in ids:
		var c: Dictionary = _defs[String(id)]
		pairs.append({"id": String(id), "fit": absf(float(c.get("danger_min", 0.0)) - danger)})
	return pairs

func _ensure_side_work(out: Array, candidates: Array, danger: float, rng: RandomNumberGenerator) -> void:
	var side: int = 0
	for c in out:
		if int(c.get("progression", 0)) == 0:
			side += 1
	if side >= 2:
		return
	var have: Dictionary = {}
	for c in out:
		have[String(c.get("id", ""))] = true
	var pool_side: Array = []
	for id in candidates:
		if int(_defs[String(id)].get("progression", 0)) == 0 and not have.has(String(id)):
			pool_side.append(String(id))
	var ranked: Array = _ranked(pool_side, danger)
	_shuffle(ranked, rng)
	ranked.sort_custom(_fit_less)
	for pair in ranked:
		if side >= 2:
			return
		for i in range(out.size() - 1, -1, -1):
			if int(out[i].get("progression", 0)) > 0:
				out[i] = _defs[String(pair["id"])].duplicate(true)
				side += 1
				break

func _fit_less(a: Dictionary, b: Dictionary) -> bool:
	return float(a["fit"]) < float(b["fit"])

func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

func _ensure(player: Dictionary) -> void:
	if not player.has("flags") or typeof(player["flags"]) != TYPE_DICTIONARY:
		player["flags"] = {}
	if not player.has("maps") or typeof(player["maps"]) != TYPE_ARRAY:
		player["maps"] = []
	if not player.has("items") or typeof(player["items"]) != TYPE_ARRAY:
		player["items"] = []
	if not player.has("gold"):
		player["gold"] = 0.0
	if not player.has("renown"):
		player["renown"] = 0
	if not player.has("wanted"):
		player["wanted"] = 0.0
