extends RefCounted
## Landing parties: who can go ashore, how long they will be gone, and what the hour
## brings them. Contract round 4 ("anchoring and exploration parties") + round 8 traits.
## Pure leaf module: no autoloads, no class_name, no prints, no nodes.
##
## Every function taking rng uses only that generator. Features of the step model:
##   * one roll per hour while the party is out (fractional hours scale the odds),
##   * ambush  p = 0.10 + 0.35 * danger (- 0.10 when the party has ammo and armed gear),
##   * beast   p = 0.05 + 0.15 * danger,
##   * an ambush or a beast can wound (-0.2..-0.6 health) or kill (health 0, dead true),
##   * the party fights back with a roll weighted by fighter skill, weapons (+0.15 each,
##     max 3) and traits,
##   * at eta the party is 'home' with a result {gold, goods, prisoners, revealed, slain, wounded}.

const Treasure = preload("res://scripts/quest/treasure.gd")
const GoodsDef = preload("res://scripts/data/goods.gd")

const MAX_PARTY := 6
const MIN_PARTY := 2
const MIN_BERTHS := 2
const HULL_MIN_FRAC := 0.2
const ETA_MIN := 2.0
const ETA_MAX := 8.0
const ETA_UNIT_M := 250.0

const AMBUSH_BASE := 0.10
const AMBUSH_PER_DANGER := 0.35
const AMBUSH_AMMO_RELIEF := 0.10
const BEAST_BASE := 0.05
const BEAST_PER_DANGER := 0.15

const WEAPON_IDS := ["cutlass", "boarding_axe", "boarding_pike", "pistol"]
const ARMED_IDS := ["cutlass", "boarding_axe", "boarding_pike", "pistol", "smoke_bomb"]
const GOODS_FALLBACK := ["rum", "sugar", "tobacco", "coffee", "spice", "silk", "gunpowder", "ivory"]
const TRAIT_FIGHT_MOD := {"brave": 0.10, "cutthroat": 0.10, "coward": -0.10}
const TRAIT_LOOT_MOD := {"navigator's_eye": 0.10, "lucky": 0.05, "greedy": 0.05}
const TRAIT_SUCCESS_MOD := {"navigator's_eye": 0.10}

const GOLD_MIN := 40
const GOLD_MAX := 900

static var _seq: int = 0

# ------------------------------------------------------------------------- fit

## Can a landing party go ashore? allowed is the crew cap (min(6, living crew, berths/1)).
func fit(crew: Array, ship: Dictionary) -> Dictionary:
	var living: int = _living_count(crew)
	var berths: int = _berths(ship)
	var allowed: int = mini(MAX_PARTY, mini(living, berths))
	if living < MIN_PARTY:
		return {"ok": false, "reason": "need_two_hands", "allowed": allowed}
	if _hull_frac(ship) < HULL_MIN_FRAC:
		return {"ok": false, "reason": "hull_fractured", "allowed": allowed}
	if berths < MIN_BERTHS or allowed < MIN_PARTY:
		return {"ok": false, "reason": "no_berths", "allowed": allowed}
	return {"ok": true, "reason": "", "allowed": allowed}

# ------------------------------------------------------------------------- dispatch

## Send indices from crew ashore at land_pos. Duplicate, dead or out-of-range indices are
## dropped, so the same man is never sent twice. ids are unique per call ('exp_0001').
func dispatch(crew: Array, indices: Array, land_pos: Vector2, gear: Array, rng: RandomNumberGenerator, day: float = 0.0) -> Dictionary:
	rng = _rng_or(rng, 3)
	_seq += 1
	var exp_id: String = "exp_%04d" % _seq
	var seen: Dictionary = {}
	var members: Array = []
	var used_indices: Array = []
	var source: Array = crew if typeof(crew) == TYPE_ARRAY else []
	var wanted: Array = indices if typeof(indices) == TYPE_ARRAY else []
	for raw in wanted:
		if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
			continue
		var idx: int = int(raw)
		if idx < 0 or idx >= source.size():
			continue
		if seen.has(idx):
			continue
		var entry = source[idx]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if bool(entry.get("dead", false)):
			continue
		if _health_of(entry) <= 0.0:
			continue
		seen[idx] = true
		var copy: Dictionary = entry.duplicate(true)
		_ensure_flags(copy)
		members.append(copy)
		used_indices.append(idx)

	var clean_gear: Array = _unique_gear(gear)
	var pos: Vector2 = land_pos
	var dist: float = 0.0
	if _vec_finite(pos):
		dist = pos.length()
	else:
		pos = Vector2.ZERO
	var eta: float = ETA_MIN + clampf(dist / ETA_UNIT_M, 0.0, ETA_MAX - ETA_MIN)
	for g in clean_gear:
		match String(g):
			"rope":
				eta -= 0.4
			"grapnel":
				eta -= 0.5
			"lantern":
				eta -= 0.3
			"shovel":
				eta += 0.3
	eta += rng.randf_range(-0.2, 0.2)
	eta = snappedf(clampf(eta, ETA_MIN, ETA_MAX), 0.01)

	return {
		"id": exp_id,
		"members": members,
		"left_day": _safe_float(day, 0.0),
		"eta_hours": eta,
		"state": "out",
		"pos": pos,
		"gear": clean_gear,
		"ok": members.size() > 0,
		"hours_out": 0.0,
		"indices": used_indices,
		"ambushes": 0,
		"beasts": 0,
		"fought_off": 0,
		"lost_fights": 0,
		"slain": 0,
		"wounded": 0,
		"deaths": 0
	}

# ------------------------------------------------------------------------- step

## Advance the party by hours. Returns a new exp dict (the input is not mutated).
## ctx: {"danger": 0..1, "has_ammo": bool, "traits": Array of trait ids or member dicts}.
func step(exp: Dictionary, hours: float, ctx: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	rng = _rng_or(rng, 4)
	var out: Dictionary = exp.duplicate(true)
	_ensure_exp(out)
	if String(out.get("state", "out")) != "out":
		return out
	if not _vec_finite(out["pos"]):
		out["pos"] = Vector2.ZERO
	var h: float = _safe_float(hours, 0.0)
	if h <= 0.0:
		return out
	var c: Dictionary = ctx if typeof(ctx) == TYPE_DICTIONARY else {}
	var danger: float = clampf(_safe_float(c.get("danger", 0.0), 0.0), 0.0, 1.0)
	var has_ammo: bool = _truthy(c.get("has_ammo", false))
	var traits: Array = _collect_traits(c.get("traits", []), out["members"])
	var eta: float = maxf(ETA_MIN, _safe_float(out.get("eta_hours", ETA_MIN), ETA_MIN))
	out["eta_hours"] = eta

	var remaining: float = h
	var guard: int = 0
	while remaining > 0.0001 and String(out.get("state", "out")) == "out" and guard < 4096:
		guard += 1
		var to_eta: float = eta - float(out.get("hours_out", 0.0))
		if to_eta <= 0.0:
			_return_home(out, c, danger, traits, rng)
			break
		var chunk: float = minf(1.0, minf(remaining, to_eta))
		out["hours_out"] = float(out.get("hours_out", 0.0)) + chunk
		remaining -= chunk
		_roll_chunk(out, chunk, danger, has_ammo, traits, rng)
		if float(out.get("hours_out", 0.0)) >= eta - 0.0001 and String(out.get("state", "out")) == "out":
			_return_home(out, c, danger, traits, rng)
			break
	return out

## Per-hour ambush chance: 0.10 + 0.35 * danger, less 0.10 with ammo and armed gear.
func ambush_chance(danger: float, has_ammo: bool, armed: bool) -> float:
	var d: float = clampf(_safe_float(danger, 0.0), 0.0, 1.0)
	var p: float = AMBUSH_BASE + AMBUSH_PER_DANGER * d
	if has_ammo and armed:
		p -= AMBUSH_AMMO_RELIEF
	return clampf(p, 0.0, 1.0)

## Per-hour beast chance: 0.05 + 0.15 * danger.
func beast_chance(danger: float) -> float:
	var d: float = clampf(_safe_float(danger, 0.0), 0.0, 1.0)
	return clampf(BEAST_BASE + BEAST_PER_DANGER * d, 0.0, 1.0)

## One short pirate-voice English line for a result dict. ASCII only.
func outcome_line(result: Dictionary) -> String:
	var res: Dictionary = result if typeof(result) == TYPE_DICTIONARY else {}
	var gold: int = maxi(0, _safe_int(res.get("gold", 0), 0))
	var goods: int = _goods_count(res.get("goods", {}))
	var prisoners: int = maxi(0, _safe_int(res.get("prisoners", 0), 0))
	var wounded: int = maxi(0, _safe_int(res.get("wounded", 0), 0))
	var slain: int = maxi(0, _safe_int(res.get("slain", 0), 0))
	var parts: Array = []
	if gold > 0:
		parts.append("%d gold" % gold)
	if goods > 0:
		parts.append("%d crates of goods" % goods)
	if prisoners > 0:
		parts.append("%d prisoners in ropes" % prisoners)
	if wounded > 0:
		parts.append("%d nursing a wound" % wounded)
	if slain > 0:
		parts.append("%d cut down" % slain)
	if parts.is_empty():
		return "The landing party is back with muddy boots and nothing worth selling."
	return "The landing party is back: %s." % ", ".join(PackedStringArray(parts))

# ------------------------------------------------------------------------- internals: fit

func _living_count(crew: Array) -> int:
	if typeof(crew) != TYPE_ARRAY:
		return 0
	var n: int = 0
	for m in crew:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if bool(m.get("dead", false)):
			continue
		if _health_of(m) <= 0.0:
			continue
		n += 1
	return n

func _health_of(member: Dictionary) -> float:
	var raw = member.get("health", 1.0)
	if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
		return 1.0
	var f: float = float(raw)
	if not is_finite(f):
		return 0.0
	return f

func _berths(ship: Dictionary) -> int:
	if typeof(ship) != TYPE_DICTIONARY:
		return MAX_PARTY
	if ship.has("crew_berths"):
		var raw = ship["crew_berths"]
		if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
			var f: float = float(raw)
			if not is_finite(f):
				return 0
			return maxi(0, int(floor(f)))
	if ship.has("crew_max"):
		var raw2 = ship["crew_max"]
		if typeof(raw2) == TYPE_INT or typeof(raw2) == TYPE_FLOAT:
			var f2: float = float(raw2)
			if not is_finite(f2):
				return 0
			return maxi(0, int(ceil(f2 / 3.0)))
	return MAX_PARTY

func _hull_frac(ship: Dictionary) -> float:
	if typeof(ship) != TYPE_DICTIONARY:
		return 0.0
	var hull: float = _safe_float(ship.get("hull", 0.0), 0.0)
	var hull_max: float = _safe_float(ship.get("hull_max", 0.0), 0.0)
	if hull_max <= 0.0:
		return 0.0
	return clampf(hull / hull_max, 0.0, 1.0)

# ------------------------------------------------------------------------- internals: step

func _ensure_flags(member: Dictionary) -> void:
	if not member.has("health"):
		member["health"] = 1.0
	if not member.has("dead"):
		member["dead"] = false

func _ensure_exp(out: Dictionary) -> void:
	if not out.has("state"):
		out["state"] = "out"
	if not out.has("eta_hours"):
		out["eta_hours"] = ETA_MIN
	if not out.has("hours_out"):
		out["hours_out"] = 0.0
	if typeof(out.get("members")) != TYPE_ARRAY:
		out["members"] = []
	for m in out["members"]:
		if typeof(m) == TYPE_DICTIONARY:
			_ensure_flags(m)
	if typeof(out.get("gear")) != TYPE_ARRAY:
		out["gear"] = []
	for key in ["ambushes", "beasts", "fought_off", "lost_fights", "slain", "wounded", "deaths"]:
		if not out.has(key):
			out[key] = 0
	if not out.has("pos") or typeof(out["pos"]) != TYPE_VECTOR2:
		out["pos"] = Vector2.ZERO

func _unique_gear(gear: Array) -> Array:
	var out: Array = []
	if typeof(gear) != TYPE_ARRAY:
		return out
	for g in gear:
		if typeof(g) != TYPE_STRING and typeof(g) != TYPE_STRING_NAME:
			continue
		var gid: String = String(g)
		if gid == "":
			continue
		if not out.has(gid):
			out.append(gid)
	return out

func _collect_traits(raw_traits, members: Array) -> Array:
	var out: Array = []
	if typeof(raw_traits) == TYPE_ARRAY:
		for t in raw_traits:
			var tid: String = ""
			if typeof(t) == TYPE_STRING or typeof(t) == TYPE_STRING_NAME:
				tid = String(t)
			elif typeof(t) == TYPE_DICTIONARY:
				tid = String(t.get("trait", ""))
			if tid != "" and not out.has(tid):
				out.append(tid)
	elif typeof(raw_traits) == TYPE_DICTIONARY:
		for key in raw_traits.keys():
			out.append(String(key))
	# Members carry their own trait; count those too.
	for m in members:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var mt: String = String(m.get("trait", ""))
		if mt != "" and not out.has(mt):
			out.append(mt)
	return out

func _has_any(ids: Array, pool: Array) -> bool:
	for i in ids:
		if pool.has(String(i)):
			return true
	return false

func _armed(out: Dictionary) -> bool:
	return _has_any(out.get("gear", []), ARMED_IDS)

func _weapon_count(out: Dictionary) -> int:
	var n: int = 0
	for g in out.get("gear", []):
		if WEAPON_IDS.has(String(g)):
			n += 1
	return n

func _mean_fighter(out: Dictionary) -> float:
	var total: float = 0.0
	var n: int = 0
	for m in out.get("members", []):
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if bool(m.get("dead", false)) or _health_of(m) <= 0.0:
			continue
		var skills = m.get("skills", {})
		var f: float = 0.0
		if typeof(skills) == TYPE_DICTIONARY:
			f = _safe_float(skills.get("fighter", 0.0), 0.0)
		else:
			f = _safe_float(m.get("fighter", 0.0), 0.0)
		total += clampf(f, 0.0, 1.0)
		n += 1
	if n == 0:
		return 0.0
	return total / float(n)

func _trait_mod(traits: Array, table: Dictionary) -> float:
	var mod: float = 0.0
	for t in traits:
		var tid: String = String(t)
		if table.has(tid):
			mod += float(table[tid])
	return mod

func _fight_power(out: Dictionary, traits: Array) -> float:
	var power: float = 0.24 + 0.45 * _mean_fighter(out)
	power += 0.15 * float(mini(3, _weapon_count(out)))
	power += _trait_mod(traits, TRAIT_FIGHT_MOD)
	if out.get("gear", []).has("rope"):
		power += 0.02
	return clampf(power, 0.0, 1.0)

func _roll_chunk(out: Dictionary, chunk: float, danger: float, has_ammo: bool, traits: Array, rng: RandomNumberGenerator) -> void:
	if _living_members(out) == 0:
		return
	var p_amb: float = ambush_chance(danger, has_ammo, _armed(out))
	var p_beast: float = beast_chance(danger)
	var roll: float = rng.randf()
	if roll < p_amb * chunk:
		_ambush(out, traits, rng)
	elif roll < (p_amb + p_beast) * chunk:
		_beast(out, traits, rng)

func _ambush(out: Dictionary, traits: Array, rng: RandomNumberGenerator) -> void:
	out["ambushes"] = int(out.get("ambushes", 0)) + 1
	if _roll_fight(out, traits, rng):
		out["fought_off"] = int(out.get("fought_off", 0)) + 1
		out["slain"] = int(out.get("slain", 0)) + rng.randi_range(0, 2)
		# A won fight can still cost a graze.
		if rng.randf() < 0.22:
			_hurt(out, rng.randf_range(0.2, 0.3), false, rng)
		return
	out["lost_fights"] = int(out.get("lost_fights", 0)) + 1
	if rng.randf() < 0.35:
		_hurt(out, 1.0, true, rng)
	else:
		_hurt(out, rng.randf_range(0.2, 0.6), false, rng)

func _beast(out: Dictionary, traits: Array, rng: RandomNumberGenerator) -> void:
	out["beasts"] = int(out.get("beasts", 0)) + 1
	if _roll_fight(out, traits, rng):
		out["fought_off"] = int(out.get("fought_off", 0)) + 1
		out["slain"] = int(out.get("slain", 0)) + rng.randi_range(1, 1)
		if rng.randf() < 0.15:
			_hurt(out, rng.randf_range(0.2, 0.3), false, rng)
		return
	out["lost_fights"] = int(out.get("lost_fights", 0)) + 1
	if rng.randf() < 0.30:
		_hurt(out, 1.0, true, rng)
	else:
		_hurt(out, rng.randf_range(0.2, 0.6), false, rng)

func _roll_fight(out: Dictionary, traits: Array, rng: RandomNumberGenerator) -> bool:
	if _living_members(out) == 0:
		return true
	var power: float = _fight_power(out, traits)
	var roll: float = clampf(power + rng.randf_range(-0.2, 0.2), 0.0, 1.0)
	return roll >= 0.5

func _living_members(out: Dictionary) -> int:
	var n: int = 0
	for m in out.get("members", []):
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if bool(m.get("dead", false)):
			continue
		if _health_of(m) <= 0.0:
			continue
		n += 1
	return n

func _hurt(out: Dictionary, amount: float, kill: bool, rng: RandomNumberGenerator) -> void:
	var members: Array = out.get("members", [])
	var alive: Array = []
	for i in members.size():
		var m = members[i]
		if typeof(m) != TYPE_DICTIONARY:
			continue
		if bool(m.get("dead", false)) or _health_of(m) <= 0.0:
			continue
		alive.append(i)
	if alive.is_empty():
		return
	var pick: int = int(alive[rng.randi_range(0, alive.size() - 1)])
	var target: Dictionary = members[pick]
	var before: float = _health_of(target)
	if kill:
		target["health"] = 0.0
		target["dead"] = true
		target["injury"] = "dead"
		out["deaths"] = int(out.get("deaths", 0)) + 1
		out["wounded"] = int(out.get("wounded", 0)) + 1
		return
	var drop: float = clampf(amount, 0.2, 0.6)
	var after: float = before - drop
	out["wounded"] = int(out.get("wounded", 0)) + 1
	if after <= 0.0001:
		target["health"] = 0.0
		target["dead"] = true
		target["injury"] = "dead"
		out["deaths"] = int(out.get("deaths", 0)) + 1
	else:
		target["health"] = snappedf(after, 0.001)
		if not target.has("injury") or String(target.get("injury", "none")) == "none":
			target["injury"] = "wound"

func _return_home(out: Dictionary, ctx: Dictionary, danger: float, traits: Array, rng: RandomNumberGenerator) -> void:
	out["state"] = "home"
	out["result"] = _make_result(out, ctx, danger, traits, rng)

func _make_result(out: Dictionary, ctx: Dictionary, danger: float, traits: Array, rng: RandomNumberGenerator) -> Dictionary:
	var total: int = 0
	var living: int = 0
	var dead: int = 0
	for m in out.get("members", []):
		if typeof(m) != TYPE_DICTIONARY:
			continue
		total += 1
		if bool(m.get("dead", false)) or _health_of(m) <= 0.0:
			dead += 1
		else:
			living += 1
	var living_frac: float = 0.0 if total == 0 else float(living) / float(total)
	var gear: Array = out.get("gear", [])
	var success: float = 0.15 + 0.25 * living_frac + 0.25 * danger
	if gear.has("shovel"):
		success += 0.10
	if gear.has("lantern"):
		success += 0.06
	if gear.has("rope"):
		success += 0.03
	if gear.has("grapnel"):
		success += 0.03
	success += _trait_mod(traits, TRAIT_SUCCESS_MOD)
	var fights: int = int(out.get("ambushes", 0)) + int(out.get("beasts", 0))
	if fights > 0:
		success += 0.08 * float(int(out.get("fought_off", 0))) / float(fights)
	if total == 0:
		success = 0.05
	success = clampf(success, 0.05, 1.0)

	var roll: float = clampf(success + rng.randf_range(-0.15, 0.15), 0.0, 1.0)
	var gold: int = int(round(lerpf(float(GOLD_MIN), float(GOLD_MAX), roll)))
	gold = clampi(gold, GOLD_MIN, GOLD_MAX)

	var goods: Dictionary = _roll_goods(roll, rng)

	var prisoners: int = 0
	var clean: bool = int(out.get("ambushes", 0)) > 0 and int(out.get("lost_fights", 0)) == 0 and dead == 0
	if clean:
		prisoners = mini(2, mini(int(out.get("ambushes", 0)), rng.randi_range(0, 2)))
		prisoners = clampi(prisoners, 0, 2)

	var revealed: Array = []
	var treasure = Treasure.new()
	var map_pos: Vector2 = out.get("pos", Vector2.ZERO)
	var map_roll: float = clampf(success + rng.randf_range(-0.2, 0.2), 0.0, 1.0)
	if living > 0 and map_roll > 0.55:
		revealed.append(treasure.make_map(map_pos, rng.randi_range(120, 600), float(out.get("left_day", 0.0)), rng))
		if map_roll > 0.85:
			revealed.append(treasure.make_map(map_pos + Vector2(rng.randf_range(-80.0, 80.0), rng.randf_range(-80.0, 80.0)), rng.randi_range(150, 800), float(out.get("left_day", 0.0)), rng))

	return {
		"gold": gold,
		"goods": goods,
		"prisoners": prisoners,
		"revealed": revealed,
		"slain": int(out.get("slain", 0)),
		"wounded": int(out.get("wounded", 0)),
		"deaths": dead,
		"success": snappedf(success, 0.001)
	}

func _roll_goods(roll: float, rng: RandomNumberGenerator) -> Dictionary:
	var ids: Array = _goods_ids()
	var out: Dictionary = {}
	if ids.is_empty():
		return out
	var slots: int = clampi(1 + int(floor(roll * 4.0)), 1, 4)
	if slots > ids.size():
		slots = ids.size()
	for i in slots:
		var pick_idx: int = rng.randi_range(0, ids.size() - 1)
		var gid: String = String(ids[pick_idx])
		var qty: int = clampi(1 + int(round(roll * 4.0)) + rng.randi_range(0, 2), 1, 9)
		out[gid] = int(out.get(gid, 0)) + qty
	# Contract: goods ids are strings, 1..4 entries.
	while out.size() > 4:
		var keys: Array = out.keys()
		out.erase(keys[keys.size() - 1])
	return out

func _goods_ids() -> Array:
	var ids: Array = []
	var defs: Dictionary = {}
	var data = GoodsDef.new()
	if data != null and data.has_method("get_defs"):
		defs = data.get_defs()
	for key in defs.keys():
		ids.append(String(key))
	if ids.is_empty():
		for g in GOODS_FALLBACK:
			ids.append(String(g))
	ids.sort()
	return ids

func _goods_count(goods) -> int:
	if typeof(goods) != TYPE_DICTIONARY:
		return 0
	var n: int = 0
	for key in goods.keys():
		var qty: int = _safe_int(goods[key], 0)
		if qty > 0:
			n += 1
	return n

func _truthy(v) -> bool:
	return typeof(v) == TYPE_BOOL and bool(v)

func _rng_or(rng: RandomNumberGenerator, fallback_seed: int) -> RandomNumberGenerator:
	if rng != null:
		return rng
	var r := RandomNumberGenerator.new()
	r.seed = fallback_seed
	return r

func _vec_finite(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)

func _safe_float(v, fallback: float) -> float:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return fallback
	var f: float = float(v)
	if not is_finite(f):
		return fallback
	return f

func _safe_int(v, fallback: int) -> int:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return fallback
	var f: float = float(v)
	if not is_finite(f):
		return fallback
	return int(round(f))
