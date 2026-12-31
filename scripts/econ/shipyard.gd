extends RefCounted
## Plunder Tides — shipyard: hulls for sale, repairs, upgrades, refit check.
##
## Pure leaf module (no autoloads, no class_name, no prints). Hull defs,
## upgrade defs and item defs all arrive in the constructor.
##
## What a port sells
##   * a hull is offered when its tier fits the port (tier <= port.size), the
##     captain's renown reaches the hull's gate and the price is in the purse;
##   * pirate havens (faction "pirate" or type "haven") sell every tier, so a
##     name with no reputation can still buy a frigate in a lawless roadstead;
##   * prices carry a size markup (+7 % per step above size 1) and havens
##     undercut everyone by 10 %.
##
## Repairs
##   repair_cost() is a pure quote: 1.4 gold per missing hull point, halved at a
##   port with a dock, less any discount (master carpenter, upgrade).
##   repair() applies it: hull to full, gold deducted, and a docked ship also
##   gets its water pumped out and its leaks cleared.
##
## Ship state shape: ships carry player.ship.cargo as the slot capacity (int)
## and player.ship.cargo_hold as the stowage, which is the shape market.gd
## reads. Both are set on a freshly bought hull.

class Yard extends RefCounted:

	const MARKUP_PER_SIZE: float = 0.07
	const HAVEN_DISCOUNT: float = 0.10
	const REPAIR_PER_HP: float = 1.4
	const DOCK_HALF: float = 0.5
	const MAX_TIER: int = 6

	var ships: Dictionary = {}
	var upgrades: Dictionary = {}
	var items: Dictionary = {}

	func _init(p_ships: Dictionary, p_upgrades: Dictionary, p_items: Dictionary = {}) -> void:
		ships = p_ships if p_ships != null else {}
		upgrades = p_upgrades if p_upgrades != null else {}
		items = p_items if p_items != null else {}

	# ------------------------------------------------------------- service --

	func has_service(port: Dictionary, service: String) -> bool:
		var services: Variant = port.get("services", [])
		return services is Array and (services as Array).has(service)

	func is_haven(port: Dictionary) -> bool:
		if String(port.get("type", "")) == "haven":
			return true
		# WorldGen also drops pirate-faction ports with a black market outside
		# the haven type; those are just as lawless and sell the same stock.
		var services: Variant = port.get("services", [])
		return String(port.get("faction", "")) == "pirate" \
			and services is Array and (services as Array).has("black_market")

	## A hull can only be changed at a shipyard or a dock.
	func can_refit(port: Dictionary) -> bool:
		return has_service(port, "shipyard") or has_service(port, "dock")

	func can_repair(port: Dictionary) -> bool:
		return has_service(port, "repair") or has_service(port, "dock")

	## Highest hull tier this port may offer.
	func max_tier(port: Dictionary) -> int:
		if is_haven(port):
			return MAX_TIER
		return clampi(int(port.get("size", 1)), 1, 5)

	# ------------------------------------------------------------- pricing --

	func ship_def(ship_id: String) -> Dictionary:
		var def: Variant = ships.get(ship_id, {})
		return def if def is Dictionary else {}

	func price(ship_def: Dictionary, port: Dictionary) -> float:
		var base: float = float(ship_def.get("cost", 0.0))
		if base <= 0.0:
			return 0.0
		var size: int = clampi(int(port.get("size", 1)), 1, 5)
		var mult: float = 1.0 + MARKUP_PER_SIZE * float(size - 1)
		if is_haven(port):
			mult *= (1.0 - HAVEN_DISCOUNT)
		return snappedf(base * mult, 1.0)

	## Hull ids the captain may buy here, cheapest tier first.
	func available(ships_defs: Dictionary, port: Dictionary, renown: int, gold: float) -> Array:
		var max_t: int = max_tier(port)
		var purse: float = maxf(0.0, gold)
		var keys: Array = []
		for raw_id in ships_defs.keys():
			var def: Variant = ships_defs[raw_id]
			if not (def is Dictionary):
				continue
			var hull: Dictionary = def
			if int(hull.get("tier", 0)) > max_t:
				continue
			if int(hull.get("renown", 0)) > renown:
				continue
			var cost: float = price(hull, port)
			if cost > purse + 0.001:
				continue
			keys.append("%02d|%012.2f|%s" % [int(hull.get("tier", 0)), cost, String(raw_id)])
		keys.sort()
		var out: Array = []
		for key in keys:
			var parts: PackedStringArray = String(key).split("|")
			out.append(parts[2])
		return out

	# ---------------------------------------------------------------- trade --

	## Buy a hull. The old ship is replaced; the crew and what fits of the
	## stowage move over, the gold the old ship carried comes along too.
	func buy(player: Dictionary, port: Dictionary, ship_id: String) -> Dictionary:
		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var result := {
			"ok": false,
			"error": "",
			"cost": 0.0,
			"gold_after": gold,
			"new_ship": {}
		}
		if not can_refit(port):
			result["error"] = "no shipyard here"
			return result
		var def: Dictionary = ship_def(ship_id)
		if def.is_empty():
			result["error"] = "unknown hull"
			return result
		if int(def.get("tier", 0)) > max_tier(port):
			result["error"] = "this port cannot handle a hull that size"
			return result
		if int(def.get("renown", 0)) > int(player.get("renown", 0)):
			result["error"] = "not famous enough for that hull"
			return result
		var cost: float = price(def, port)
		if cost > gold + 0.001:
			result["error"] = "not enough gold"
			return result

		var new_ship: Dictionary = make_ship(def, player)
		player["gold"] = maxf(0.0, gold - cost)
		player["ship"] = new_ship

		result["ok"] = true
		result["cost"] = cost
		result["gold_after"] = float(player["gold"])
		result["new_ship"] = new_ship
		return result

	## A fresh runtime ship state for a hull definition.
	func make_ship(def: Dictionary, player: Dictionary = {}) -> Dictionary:
		var old: Dictionary = {}
		if player.size() > 0:
			var previous: Variant = player.get("ship", {})
			if previous is Dictionary:
				old = previous
		var hull_hp: float = float(def.get("hull", 0.0))
		var cap: int = maxi(0, int(def.get("cargo", 0)))
		var hold: Dictionary = _transfer_hold(old, cap)
		var crew: Array = _transfer_crew(old, player, int(def.get("crew_max", 0)))
		return {
			"def_id": String(def.get("id", "")),
			"name": String(def.get("name", "Ship")),
			"hull": hull_hp,
			"hull_max": hull_hp,
			"sail_hp": 1.0,
			"water": 0.0,
			"leaks": [],
			"cannons": [],
			"crew": crew,
			"cargo": cap,
			"cargo_cap": cap,
			"cargo_hold": hold,
			"gold": float(old.get("gold", 0.0)),
			"rations": float(old.get("rations", 0.0)),
			"water_store": float(old.get("water_store", 0.0)),
			"upgrades": [],
			"pos": old.get("pos", Vector2.ZERO),
			"heading": float(old.get("heading", 0.0)),
			"speed": 0.0,
			"sail_open": 1.0,
			"sinking": false,
			"sunk_t": 0.0,
			"morale": float(old.get("morale", 0.7)),
			"mods": {}
		}

	# --------------------------------------------------------------- repair --

	## Pure quote. discount 0..1 shaves a fraction off (master carpenter).
	func repair_cost(ship: Dictionary, port: Dictionary, discount: float = 0.0) -> float:
		var hull_max: float = float(ship.get("hull_max", ship.get("hull", 0.0)))
		var hull: float = float(ship.get("hull", 0.0))
		var missing: float = maxf(0.0, hull_max - hull)
		if missing <= 0.0:
			return 0.0
		var cost: float = missing * REPAIR_PER_HP
		if has_service(port, "dock"):
			cost *= DOCK_HALF
		cost *= (1.0 - clampf(discount, 0.0, 0.9))
		return snappedf(cost, 0.1)

	## Pay and patch. A docked ship is also pumped out and its leaks cleared.
	func repair(player: Dictionary, port: Dictionary, discount: float = 0.0) -> Dictionary:
		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var ship: Variant = player.get("ship", {})
		var result := {
			"ok": false,
			"error": "",
			"cost": 0.0,
			"gold_after": gold,
			"hull": 0.0,
			"hull_max": 0.0,
			"water": 0.0,
			"leaks": 0
		}
		if not (ship is Dictionary) or (ship as Dictionary).is_empty():
			result["error"] = "no ship"
			return result
		if not can_repair(port):
			result["error"] = "no repair berth here"
			return result
		var hull: Dictionary = ship
		var cost: float = repair_cost(hull, port, discount)
		if cost <= 0.0:
			result["ok"] = true
			result["hull"] = float(hull.get("hull", 0.0))
			result["hull_max"] = float(hull.get("hull_max", 0.0))
			result["water"] = float(hull.get("water", 0.0))
			result["leaks"] = _leak_count(hull)
			return result
		if cost > gold + 0.001:
			result["error"] = "not enough gold"
			return result

		player["gold"] = maxf(0.0, gold - cost)
		var hull_max: float = float(hull.get("hull_max", hull.get("hull", 0.0)))
		hull["hull_max"] = hull_max
		hull["hull"] = hull_max
		if has_service(port, "dock"):
			hull["water"] = 0.0
			hull["leaks"] = []
			hull["sinking"] = false
			hull["sunk_t"] = 0.0

		result["ok"] = true
		result["cost"] = cost
		result["gold_after"] = float(player["gold"])
		result["hull"] = float(hull["hull"])
		result["hull_max"] = hull_max
		result["water"] = float(hull.get("water", 0.0))
		result["leaks"] = _leak_count(hull)
		return result

	# ------------------------------------------------------------- upgrades --

	## Fit an upgrade. Needs a shipyard or dock at the port, the upgrade's
	## tier_max must cover the hull, the upgrade must not be fitted twice and
	## the purse must cover its cost.
	##
	## The port is either passed in or read from player["port"], which keeps the
	## frozen two-argument call signature working for callers that already know
	## where they are.
	func install_upgrade(player: Dictionary, upgrade_id: String,
			port: Dictionary = {}) -> Dictionary:
		var here: Dictionary = port
		if here.is_empty():
			var carried: Variant = player.get("port", {})
			if carried is Dictionary:
				here = carried
		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var result := {
			"ok": false,
			"error": "",
			"upgrade": upgrade_id,
			"cost": 0.0,
			"gold_after": gold,
			"effects": {}
		}
		if not can_refit(here):
			result["error"] = "no shipyard or dock here"
			return result
		var def: Variant = upgrades.get(upgrade_id, {})
		if not (def is Dictionary):
			result["error"] = "unknown upgrade"
			return result
		var ship: Variant = player.get("ship", {})
		if not (ship is Dictionary) or (ship as Dictionary).is_empty():
			result["error"] = "no ship"
			return result
		var state: Dictionary = ship
		var hull_def: Dictionary = ship_def(String(state.get("def_id", "")))
		if int(def.get("tier_max", MAX_TIER)) < int(hull_def.get("tier", 0)):
			result["error"] = "hull too large for this refit"
			return result
		var fitted: Variant = state.get("upgrades", [])
		if fitted is Array and (fitted as Array).has(upgrade_id):
			result["error"] = "already fitted"
			return result
		var cost: float = maxf(0.0, float(def.get("cost", 0.0)))
		if cost > gold + 0.001:
			result["error"] = "not enough gold"
			return result

		var effect: Dictionary = {}
		var raw_effect: Variant = def.get("effect", {})
		if raw_effect is Dictionary:
			effect = raw_effect
		var applied: Dictionary = _apply_effect(state, effect)
		var list: Array = fitted if fitted is Array else []
		list.append(upgrade_id)
		state["upgrades"] = list
		player["gold"] = maxf(0.0, gold - cost)

		result["ok"] = true
		result["cost"] = cost
		result["gold_after"] = float(player["gold"])
		result["effects"] = applied
		return result

	func upgrade_price(upgrade_id: String) -> float:
		var def: Variant = upgrades.get(upgrade_id, {})
		if not (def is Dictionary):
			return 0.0
		return maxf(0.0, float((def as Dictionary).get("cost", 0.0)))

	## True when the hull can be refitted here at all.
	func refit_ok(player: Dictionary, port: Dictionary) -> bool:
		if not can_refit(port):
			return false
		var ship: Variant = player.get("ship", {})
		return ship is Dictionary and not (ship as Dictionary).is_empty()

	# ------------------------------------------------------------- internals --

	func _apply_effect(ship: Dictionary, effect: Dictionary) -> Dictionary:
		var applied: Dictionary = {}
		for raw_key in effect.keys():
			var key: String = String(raw_key)
			var delta: float = float(effect[raw_key])
			if ship.has(key) and (ship[key] is float or ship[key] is int):
				var current: Variant = ship[key]
				if key == "hull":
					ship["hull_max"] = float(ship.get("hull_max", 0.0)) + delta
					ship[key] = float(current) + delta
					ship["hull"] = minf(float(ship["hull"]), float(ship["hull_max"]))
				elif current is int:
					ship[key] = int(round(float(current) + delta))
				else:
					ship[key] = float(current) + delta
			else:
				var mods: Variant = ship.get("mods", {})
				var table: Dictionary = mods if mods is Dictionary else {}
				table[key] = float(table.get(key, 0.0)) + delta
				ship["mods"] = table
			applied[key] = delta
		return applied

	func _transfer_hold(old: Dictionary, cap: int) -> Dictionary:
		var out: Dictionary = {}
		var source: Variant = old.get("cargo_hold", old.get("cargo", {}))
		if not (source is Dictionary):
			return out
		var room: int = cap
		for raw_key in (source as Dictionary).keys():
			if room <= 0:
				break
			var take: int = mini(int(source[raw_key]), room)
			if take > 0:
				out[String(raw_key)] = take
				room -= take
		return out

	func _transfer_crew(old: Dictionary, player: Dictionary, crew_max: int) -> Array:
		var crew: Array = []
		var from_ship: Variant = old.get("crew", [])
		if from_ship is Array and not (from_ship as Array).is_empty():
			crew = (from_ship as Array).duplicate(true)
		else:
			var from_player: Variant = player.get("crew", [])
			if from_player is Array:
				crew = (from_player as Array).duplicate(true)
		if crew_max > 0 and crew.size() > crew_max:
			crew = crew.slice(0, crew_max)
		return crew

	func _leak_count(ship: Dictionary) -> int:
		var leaks: Variant = ship.get("leaks", [])
		return leaks.size() if leaks is Array else 0
