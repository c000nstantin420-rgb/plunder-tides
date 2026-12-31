extends RefCounted
## Plunder Tides — governor: bribes, pardons, licences and the heat ledger.
##
## Pure leaf module (no autoloads, no class_name, no prints). The navy tiers
## are supplied in the constructor so the module stays a leaf; the seed drives
## the one random number in it (the size of a bribe's cut) and nothing else.
##
## Numbers (frozen contract):
##   bribe cost   = wanted * 22 + 50, halved for a captain with renown >= 700
##   bribe effect = wanted -30..45 and the region's heat -20
##   heat decay   = 0.35 wanted per minute, and none at all in a pirate haven
##   wanted       = 0.4 * the sum of the region heats, capped at 100
##   pardon       = 150 + renown * 0.35, wipes wanted and every region heat
##   licence      = (40 + 25 * port size) * good factor, free in a pirate haven
##
## A bribe needs a place to be paid in: pass the region id, or put "region" (or
## "region_id") on the player. The heat ledger is player["heat"], a
## region_id -> heat dictionary.

class Governor extends RefCounted:

	const BRIBE_PER_WANTED: float = 22.0
	const BRIBE_FLAT: float = 50.0
	const BRIBE_FAMOUS: int = 700
	const BRIBE_FAMOUS_CUT: float = 0.5
	const BRIBE_CUT_MIN: float = 30.0
	const BRIBE_CUT_SPAN: float = 15.0
	const BRIBE_HEAT: float = 20.0
	const COOL_PER_MIN: float = 0.35
	const HEAT_WEIGHT: float = 0.4
	const WANTED_CAP: float = 100.0
	const PARDON_BASE: float = 150.0
	const PARDON_PER_RENOWN: float = 0.35
	const LICENSE_BASE: float = 40.0
	const LICENSE_PER_SIZE: float = 25.0

	# How much a licence costs per good, as a multiple of the port base.
	const LICENSE_FACTOR := {
		"rum": 0.6,
		"wine": 0.7,
		"tobacco": 0.8,
		"gunpowder": 1.8,
		"ivory": 1.8
	}

	var navy_tiers: Dictionary = {}
	var rng_seed: int = 1

	func _init(p_tiers: Dictionary, p_seed: int = 1) -> void:
		navy_tiers = p_tiers if p_tiers != null else {}
		rng_seed = p_seed

	# --------------------------------------------------------------- bribes --

	func bribe_cost(wanted: float, renown: int = 0) -> float:
		var level: float = clampf(wanted, 0.0, WANTED_CAP)
		var cost: float = BRIBE_FLAT + level * BRIBE_PER_WANTED
		if renown >= BRIBE_FAMOUS:
			cost *= BRIBE_FAMOUS_CUT
		return snappedf(cost, 0.01)

	## Pay the officer. Returns the cut that came off the wanted level and the
	## heat that went with it.
	func bribe(player: Dictionary, wanted: float, region: String = "") -> Dictionary:
		var level: float = clampf(wanted, 0.0, WANTED_CAP)
		var renown: int = int(player.get("renown", 0))
		var cost: float = bribe_cost(level, renown)
		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var result := {
			"ok": false,
			"error": "",
			"cost": cost,
			"gold_after": gold,
			"wanted_before": level,
			"wanted_after": level,
			"cut": 0.0,
			"region": "",
			"heat_before": 0.0,
			"heat_after": 0.0
		}
		if gold + 0.001 < cost:
			result["error"] = "not enough gold"
			return result

		var rng := RandomNumberGenerator.new()
		rng.seed = _seed_for(level)
		var cut: float = rng.randf_range(BRIBE_CUT_MIN, BRIBE_CUT_MIN + BRIBE_CUT_SPAN)
		var after: float = clampf(level - cut, 0.0, WANTED_CAP)

		player["gold"] = maxf(0.0, gold - cost)
		player["wanted"] = after

		var rid: String = region
		if rid == "":
			rid = String(player.get("region", player.get("region_id", "")))
		var heat_before: float = 0.0
		var heat_after: float = 0.0
		if rid != "":
			var ledger: Dictionary = _heat_ledger(player)
			heat_before = maxf(0.0, float(ledger.get(rid, 0.0)))
			heat_after = maxf(0.0, heat_before - BRIBE_HEAT)
			ledger[rid] = heat_after

		result["ok"] = true
		result["gold_after"] = float(player["gold"])
		result["wanted_after"] = after
		result["cut"] = level - after
		result["region"] = rid
		result["heat_before"] = heat_before
		result["heat_after"] = heat_after
		return result

	# --------------------------------------------------------------- pardon --

	## A pardon buys the slate clean: wanted and every region heat go to zero.
	func pardon_cost(renown: int) -> float:
		return snappedf(PARDON_BASE + maxf(0.0, float(renown)) * PARDON_PER_RENOWN, 0.01)

	func pardon(player: Dictionary) -> Dictionary:
		var cost: float = pardon_cost(int(player.get("renown", 0)))
		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var result := {
			"ok": false,
			"error": "",
			"cost": cost,
			"gold_after": gold,
			"wanted_after": float(player.get("wanted", 0.0)),
			"heat_total": _heat_total(player)
		}
		if gold + 0.001 < cost:
			result["error"] = "not enough gold"
			return result
		player["gold"] = maxf(0.0, gold - cost)
		player["wanted"] = 0.0
		var ledger: Dictionary = _heat_ledger(player)
		for key in ledger.keys():
			ledger[key] = 0.0
		result["ok"] = true
		result["gold_after"] = float(player["gold"])
		result["wanted_after"] = 0.0
		result["heat_total"] = 0.0
		return result

	# ------------------------------------------------------------- licences --

	## Price of a licence to trade one good at this port. Havens and pirate
	## ports do not sell licences because nobody needs one.
	func license_cost(good_id: String, port: Dictionary) -> float:
		if _is_free_port(port):
			return 0.0
		var size: int = clampi(int(port.get("size", 1)), 1, 5)
		var factor: float = float(LICENSE_FACTOR.get(good_id, 1.0))
		return snappedf((LICENSE_BASE + LICENSE_PER_SIZE * float(size)) * factor, 0.01)

	## The heat a port's governor would need to notice: licences only matter
	## where a crown governor keeps an office.
	func is_crown_governor(port: Dictionary) -> bool:
		if String(port.get("faction", "")) != "crown":
			return false
		var services: Variant = port.get("services", [])
		return services is Array and (services as Array).has("governor")

	# ----------------------------------------------------------------- heat --

	## Wanted decays 0.35 per minute. In a haven it does not decay at all.
	func cool(heat: float, dt: float, haven: bool = false) -> float:
		var level: float = maxf(0.0, heat)
		if haven or dt <= 0.0:
			return level
		return maxf(0.0, level - COOL_PER_MIN * dt)

	## Summing the region heats with a 0.4 weight, capped at 100.
	func wanted_from_heat(region_heats: Dictionary) -> float:
		var total: float = 0.0
		for key in region_heats.keys():
			total += maxf(0.0, float(region_heats[key]))
		return minf(WANTED_CAP, total * HEAT_WEIGHT)

	## The navy tier that answers a wanted level, or {} when nothing stirs.
	func active_tier(wanted: float) -> Dictionary:
		var best: Dictionary = {}
		var best_min: float = -1.0
		for key in navy_tiers.keys():
			var def: Variant = navy_tiers[key]
			if not (def is Dictionary):
				continue
			var threshold: float = float((def as Dictionary).get("wanted_min", 0.0))
			if threshold <= wanted and threshold > best_min:
				best_min = threshold
				best = def
		return best

	# ------------------------------------------------------------- internals --

	func _heat_ledger(player: Dictionary) -> Dictionary:
		var ledger: Variant = player.get("heat", {})
		if ledger is Dictionary:
			return ledger
		player["heat"] = {}
		return player["heat"]

	func _heat_total(player: Dictionary) -> float:
		var ledger: Dictionary = _heat_ledger(player)
		var total: float = 0.0
		for key in ledger.keys():
			total += maxf(0.0, float(ledger[key]))
		return total

	func _is_free_port(port: Dictionary) -> bool:
		return String(port.get("faction", "")) == "pirate" \
			or String(port.get("type", "")) == "haven"

	func _seed_for(wanted: float) -> int:
		return (rng_seed * 6151 + int(round(wanted * 100.0)) * 7919) & 0x7fffffff
