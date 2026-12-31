extends RefCounted
## Plunder Tides — tavern: crew for hire, wages and the daily grog.
##
## Pure leaf module (no autoloads, no class_name, no prints). The crew pool
## comes from whatever generator object is handed in.
##
## Generator: pass a GDScript resource (it is instantiated in _init), an object
## with a make(rng, archetype, opts) method, or an Array of prebuilt crew
## member dictionaries as a fallback pool. If no generator can be called the
## module synthesises a plain hand from the archetype data so the tavern still
## opens — the caller can tell which happened from member["id"] ("t_..." means
## synthetic, "c_..." means CrewGen).
##
## Who is in the pool
##   * villages hand out deckhands, lookouts, stowaways and the odd cook or
##     fighter; they never field a quartermaster or a surgeon;
##   * trading and naval ports add the specialists as their size grows;
##   * havens add cutthroats, a quartermaster and a foreman; other pirate
##     ports add cutthroats only;
##   * every archetype also has a renown gate, so a nameless captain cannot
##     hire a quartermaster even in a lawless roadstead.
##
## Grog (round 6): one rum unit is two crew-days of rations. A tot raises
## morale by 0.12 but sets drunk up to 0.5, which costs 25 % cannon reload and
## 25 % pump speed at the cap. Drunk decays 0.08 per game hour. When the purse
## is under 30 gold and the rations are short the rum stands in for half the
## ration ("better drunk than mutinous"): rations_saved > 0 and morale decay is
## halved for that day.

class Tavern extends RefCounted:

	const HIRE_MULT: float = 2.0
	const SHARE_BONUS: float = 0.25
	const TOT_MORALE: float = 0.12
	const TOT_DRUNK: float = 0.35
	const DRUNK_CAP: float = 0.5
	const DRUNK_DECAY_PER_HOUR: float = 0.08
	const CREW_DAYS_PER_RUM: float = 2.0
	const BROKE_GOLD: float = 30.0
	const RUM_ID: String = "rum"

	# Who each kind of port can field. Ids are filtered against the archetype
	# data actually supplied, so a missing "lookout" simply never appears.
	const VILLAGE := ["deckhand", "lookout", "stowaway", "cook", "fighter"]
	const TRADING := [
		"deckhand", "stowaway", "fighter", "cook", "gunner", "carpenter",
		"bosun", "navigator", "surgeon", "pilot"
	]
	const NAVAL := [
		"deckhand", "fighter", "cook", "gunner", "carpenter", "bosun",
		"navigator", "pilot", "surgeon", "foreman"
	]
	const HAVEN := [
		"deckhand", "stowaway", "fighter", "cook", "gunner", "carpenter",
		"bosun", "cutthroat", "foreman", "quartermaster", "surgeon", "pilot"
	]

	# A name is needed before the better hands will sign.
	const ARCH_RENOWN := {
		"deckhand": 0, "lookout": 0, "stowaway": 0, "cook": 0, "fighter": 0,
		"cutthroat": 0, "gunner": 20, "carpenter": 20, "bosun": 20, "pilot": 40,
		"navigator": 60, "surgeon": 60, "foreman": 80, "quartermaster": 250
	}

	# Cheaper hands are commoner in the pool.
	const ARCH_WEIGHT := {
		"deckhand": 10.0, "lookout": 8.0, "stowaway": 8.0, "cook": 5.0,
		"fighter": 5.0, "gunner": 4.0, "carpenter": 4.0, "bosun": 3.0,
		"navigator": 3.0, "pilot": 3.0, "cutthroat": 2.0, "surgeon": 2.0,
		"foreman": 2.0, "quartermaster": 1.0
	}

	const TRAITS := [
		"steady", "drunkard", "cutthroat", "coward", "lucky", "superstitious",
		"veteran", "mutineer", "saint", "gambler"
	]

	var archetypes: Dictionary = {}
	var rng_seed: int = 1

	var _gen: Object = null
	var _pool: Array = []
	var _synth_counter: int = 0

	func _init(p_archetypes: Dictionary, crew_gen: Variant, p_seed: int = 1) -> void:
		archetypes = p_archetypes if p_archetypes != null else {}
		rng_seed = p_seed
		_gen = null
		_pool = []
		_synth_counter = 0
		if crew_gen == null:
			return
		if crew_gen is Array:
			_pool = (crew_gen as Array).duplicate()
			return
		if crew_gen is Script:
			# A GDScript resource: instantiate it so make() can be called.
			var instance: Variant = (crew_gen as Script).new()
			if instance != null and is_instance_valid(instance) \
					and instance.has_method("make"):
				_gen = instance
			return
		if crew_gen is Object and (crew_gen as Object).has_method("make"):
			_gen = crew_gen

	# ----------------------------------------------------------------- pool --

	## Archetype ids this port may offer to a captain of this renown.
	func pool_for(port: Dictionary, renown: int) -> Array:
		var ptype: String = String(port.get("type", "trading"))
		var size: int = clampi(int(port.get("size", 1)), 1, 5)
		var ids: Array = []
		match ptype:
			"village":
				ids = VILLAGE.duplicate()
			"haven":
				ids = HAVEN.duplicate()
			"naval":
				ids = NAVAL.duplicate()
			_:
				ids = TRADING.duplicate()
		if ptype == "village" and size >= 2:
			ids.append_array(["cook", "fighter", "gunner"])
		if size >= 4:
			ids.append_array(["navigator", "surgeon", "pilot"])
		if size >= 5:
			ids.append("foreman")
		if is_haven_port(port):
			ids.append_array(["cutthroat", "quartermaster", "foreman"])
		elif is_pirate_port(port):
			ids.append("cutthroat")

		var out: Array = []
		var seen: Dictionary = {}
		for raw_id in ids:
			var key: String = String(raw_id)
			if seen.has(key):
				continue
			seen[key] = true
			if not archetypes.has(key):
				continue
			if int(ARCH_RENOWN.get(key, 0)) > renown:
				continue
			out.append(key)
		if out.is_empty():
			# Never return an empty tavern: a deckhand is always aboard somewhere.
			return ["deckhand"]
		return out

	func is_haven_port(port: Dictionary) -> bool:
		return String(port.get("type", "")) == "haven"

	func is_pirate_port(port: Dictionary) -> bool:
		return String(port.get("faction", "")) == "pirate" or is_haven_port(port)

	func has_tavern(port: Dictionary) -> bool:
		var services: Variant = port.get("services", [])
		if not (services is Array) or (services as Array).is_empty():
			return true
		var list: Array = services
		return list.has("tavern") or list.has("black_market")

	## Hireable crew for this visit. The caller's rng is the only source of
	## randomness, so the same seed hands out the same faces.
	func crew_for_hire(port: Dictionary, renown: int, count: int,
			rng: RandomNumberGenerator) -> Array:
		var out: Array = []
		if not has_tavern(port):
			return out
		var wanted: int = maxi(0, int(port.get("wanted_crew", 0)))
		var n: int = mini(maxi(count, 0), wanted)
		if n <= 0:
			return out
		var pool: Array = pool_for(port, renown)
		if pool.is_empty():
			return out
		var dice: RandomNumberGenerator = rng
		if dice == null:
			dice = RandomNumberGenerator.new()
			dice.seed = rng_seed + string_hash(String(port.get("id", "port")))
		for i in range(n):
			var archetype: String = _pick_archetype(dice, pool)
			var member: Dictionary = _make_one(dice, archetype)
			if not member.is_empty():
				out.append(member)
		return out

	# ---------------------------------------------------------------- costs --

	## Signing fee: two days' wage, and share crews ask a quarter more.
	func hire_cost(member: Dictionary) -> float:
		var wage: float = maxf(0.0, float(member.get("wage", 0.0)))
		var cost: float = wage * HIRE_MULT
		if String(member.get("pay_mode", "wage")) == "share":
			cost *= (1.0 + SHARE_BONUS)
		return snappedf(cost, 0.01)

	## Wages owed for `days` days. Share crews live off the plunder, not the purse.
	func wages_due(crew: Array, days: float) -> float:
		var total: float = 0.0
		var span: float = maxf(0.0, days)
		for raw_member in crew:
			if not (raw_member is Dictionary):
				continue
			var member: Dictionary = raw_member
			if String(member.get("pay_mode", "wage")) == "share":
				continue
			total += maxf(0.0, float(member.get("wage", 0.0))) * span
		return snappedf(total, 0.01)

	## Total cut of the plunder that share crews will claim.
	func shares_total(crew: Array) -> float:
		var total: float = 0.0
		for raw_member in crew:
			if not (raw_member is Dictionary):
				continue
			var member: Dictionary = raw_member
			if String(member.get("pay_mode", "wage")) == "share":
				total += float(member.get("share", 0.0))
		return total

	# ----------------------------------------------------------------- grog --

	func rum_units(player: Dictionary) -> int:
		var ship: Variant = player.get("ship", {})
		if ship is Dictionary:
			var stowed: Variant = (ship as Dictionary).get("cargo_hold", {})
			if not (stowed is Dictionary):
				stowed = (ship as Dictionary).get("cargo", {})
			if stowed is Dictionary and (stowed as Dictionary).has(RUM_ID):
				return maxi(0, int((stowed as Dictionary)[RUM_ID]))
			return 0
		return maxi(0, int(player.get("rum", 0)))

	## One tot all round. Rum is the day's drink and half the ration when the
	## purse is empty.
	func grog_issue(player: Dictionary, crew: Array) -> Dictionary:
		var heads: int = 0
		for raw_member in crew:
			if raw_member is Dictionary and float((raw_member as Dictionary).get("health", 1.0)) > 0.0:
				heads += 1
		var result := {
			"ok": false,
			"units_used": 0,
			"crew_served": 0,
			"crew_days": 0.0,
			"morale_after": 0.0,
			"drunk": 0.0,
			"rations_saved": 0.0,
			"ration_substitute": false,
			"morale_decay_mult": 1.0,
			"error": ""
		}
		if heads <= 0:
			result["error"] = "no crew to drink"
			return result
		var units: int = rum_units(player)
		var needed: int = ceili(float(heads) / CREW_DAYS_PER_RUM)
		var pour: int = mini(needed, units)
		if pour <= 0:
			result["error"] = "no rum in the hold"
			return result

		var served: int = mini(heads, int(round(float(pour) * CREW_DAYS_PER_RUM)))
		var poured: int = 0
		var drunk_max: float = 0.0
		for raw_member in crew:
			if poured >= served:
				break
			if not (raw_member is Dictionary):
				continue
			var member: Dictionary = raw_member
			if float(member.get("health", 1.0)) <= 0.0:
				continue
			member["morale"] = clampf(float(member.get("morale", 0.5)) + TOT_MORALE, 0.0, 1.0)
			member["drunk"] = minf(DRUNK_CAP, float(member.get("drunk", 0.0)) + TOT_DRUNK)
			drunk_max = maxf(drunk_max, float(member["drunk"]))
			poured += 1

		_take_rum(player, pour)

		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var rations: float = maxf(0.0, float(player.get("rations", 0.0)))
		var ration_substitute: bool = gold < BROKE_GOLD and rations < float(served)
		var saved: float = 0.0
		if ration_substitute:
			# The rum covers half the ration; the crew still eats the rest.
			saved = float(served) * 0.5
			player["rations"] = minf(float(served), rations + saved)

		result["ok"] = true
		result["units_used"] = pour
		result["crew_served"] = poured
		result["crew_days"] = float(pour) * CREW_DAYS_PER_RUM
		result["morale_after"] = _mean_morale(crew)
		result["drunk"] = drunk_max
		result["rations_saved"] = saved
		result["ration_substitute"] = ration_substitute
		result["morale_decay_mult"] = 0.5 if ration_substitute else 1.0
		return result

	## Drunk wears off at 0.08 per game hour. Returns the new top drunk value.
	func decay_drunk(crew: Array, hours: float) -> float:
		var drop: float = DRUNK_DECAY_PER_HOUR * maxf(0.0, hours)
		var top: float = 0.0
		for raw_member in crew:
			if not (raw_member is Dictionary):
				continue
			var member: Dictionary = raw_member
			member["drunk"] = clampf(float(member.get("drunk", 0.0)) - drop, 0.0, 1.0)
			top = maxf(top, float(member["drunk"]))
		return top

	## Cannon reload gets slower the drunker the gun crew is.
	func reload_mult(member: Dictionary) -> float:
		return 1.0 + 0.25 * _drunk_frac(member)

	## Pumping the bilge is work a drunk man does badly.
	func pump_mult(member: Dictionary) -> float:
		return 1.0 - 0.25 * _drunk_frac(member)

	# ------------------------------------------------------------- internals --

	func _drunk_frac(member: Dictionary) -> float:
		return clampf(float(member.get("drunk", 0.0)) / DRUNK_CAP, 0.0, 1.0)

	## Stable string hash (djb2 over the code points) for seed derivation.
	static func string_hash(text: String) -> int:
		var h: int = 5381
		for i in range(text.length()):
			h = ((h * 33) ^ text.unicode_at(i)) & 0x7fffffff
		return h

	func _mean_morale(crew: Array) -> float:
		var total: float = 0.0
		var count: int = 0
		for raw_member in crew:
			if raw_member is Dictionary:
				total += float((raw_member as Dictionary).get("morale", 0.5))
				count += 1
		return total / float(count) if count > 0 else 0.0

	func _take_rum(player: Dictionary, units: int) -> void:
		var ship: Variant = player.get("ship", {})
		if ship is Dictionary:
			var state: Dictionary = ship
			var stowed: Variant = state.get("cargo_hold", {})
			if not (stowed is Dictionary):
				stowed = state.get("cargo", {})
			if stowed is Dictionary and (stowed as Dictionary).has(RUM_ID):
				var left: int = int((stowed as Dictionary)[RUM_ID]) - units
				if left <= 0:
					(stowed as Dictionary).erase(RUM_ID)
				else:
					(stowed as Dictionary)[RUM_ID] = left
				return
		if player.has("rum"):
			player["rum"] = maxi(0, int(player["rum"]) - units)

	func _pick_archetype(rng: RandomNumberGenerator, pool: Array) -> String:
		var total: float = 0.0
		for raw_id in pool:
			total += maxf(0.1, float(ARCH_WEIGHT.get(String(raw_id), 1.0)))
		var roll: float = rng.randf() * total
		var acc: float = 0.0
		for raw_id in pool:
			acc += maxf(0.1, float(ARCH_WEIGHT.get(String(raw_id), 1.0)))
			if roll < acc:
				return String(raw_id)
		return String(pool[pool.size() - 1])

	func _make_one(rng: RandomNumberGenerator, archetype: String) -> Dictionary:
		if _gen != null and is_instance_valid(_gen) and _gen.has_method("make"):
			var made: Variant = _gen.call("make", rng, archetype, {})
			if made is Dictionary and not (made as Dictionary).is_empty():
				return made
		if _pool.size() > 0:
			var pick: int = rng.randi_range(0, _pool.size() - 1)
			var prebuilt: Variant = _pool[pick]
			if prebuilt is Dictionary:
				var copy: Dictionary = (prebuilt as Dictionary).duplicate(true)
				if String(copy.get("archetype", "")) == "":
					copy["archetype"] = archetype
				return copy
		return _synthetic(archetype, rng)

	func _archetype_def(archetype: String) -> Dictionary:
		var def: Variant = archetypes.get(archetype, {})
		if def is Dictionary and not (def as Dictionary).is_empty():
			return def
		var fallback: Variant = archetypes.get("deckhand", {})
		return fallback if fallback is Dictionary else {}

	func _synthetic(archetype: String, rng: RandomNumberGenerator) -> Dictionary:
		var def: Dictionary = _archetype_def(archetype)
		var skills: Dictionary = {}
		var raw_skills: Variant = def.get("skills", {})
		if raw_skills is Dictionary:
			skills = (raw_skills as Dictionary).duplicate(true)
		var member_trait: String = String(TRAITS[rng.randi_range(0, TRAITS.size() - 1)])
		_synth_counter += 1
		return {
			"id": "t_%04d" % _synth_counter,
			"name": "Recruit",
			"gender": "m",
			"age": 28,
			"archetype": archetype,
			"skills": skills,
			"look": {
				"gender": "m", "skin": "#c8946a", "hair": "#3a2418", "hair_style": "short",
				"beard": 0.0, "hat": "none", "shirt": "#7a3b2e", "pants": "#2b2b2b",
				"height": 1.0, "build": 1.0
			},
			"wage": float(def.get("wage", 6.0)),
			"pay_mode": "wage",
			"share": 0.0,
			"effort": 0.75,
			"morale": 0.6,
			"hunger": 0.0,
			"thirst": 0.0,
			"health": 1.0,
			"loyalty": 0.5,
			"station": "idle",
			"trait": member_trait,
			"experience": 0.0,
			"mutiny": 0.0,
			"drunk": 0.0
		}
