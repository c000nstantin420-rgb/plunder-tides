extends RefCounted
## Plunder Tides — market: local prices, stock and the buy / sell loop.
##
## Pure leaf module (no autoloads, no class_name, no prints, no nodes). Every
## definition arrives through the constructor, so a saved visit can be replayed
## to the last copper.
##
## Price model
##   buy  = base_price * local_mult     (what the port asks)
##   sell = buy * 0.85                  (what the port pays; 15 % is the port's cut)
## local_mult is port.market[good_id] clamped to 0.6..1.6, then wobbled by
## +-8 % from (seed, port id, good id, visit). begin_visit() advances the visit
## counter, so prices move when the player comes back but the same seed at the
## same visit number always quotes the same numbers.
##
## Trade rules
##   * contraband (category "contraband") needs a licence in a crown port that
##     keeps a governor;
##   * rum and any good flagged "staple": true are legal to buy anywhere, but
##     selling them under a governor's nose needs a licence (round 6, rum as a
##     staple that doubles as food);
##   * the hold caps purchases: player.ship cargo slots minus the stowage;
##   * a purchase trims its quantity to the gold in the purse, so the purse
##     never goes below zero — the shortfall is reported, not spent.
##
## Ship state shape: player.ship.cargo is read as the slot capacity (an int)
## and goods are stowed in player.ship.cargo_hold. If ship.cargo is a Dictionary
## (the frozen ship-state shape) it is used as the stowage and the capacity is
## read from ship.cargo_cap. Both shapes are accepted everywhere.
##
## buy() and sell() mutate player["gold"] and the stowage in place and report
## the resulting numbers.

class Price extends RefCounted:

	const WOBBLE: float = 0.08        # +-8 % per-visit price drift
	const SELL_RATIO: float = 0.85    # the port keeps 15 % of the spread
	const MIN_MULT: float = 0.6
	const MAX_MULT: float = 1.6
	const RUM_ID: String = "rum"

	# Stock weight per category: staples sit in every warehouse, contraband does not.
	const CATEGORY_STOCK := {
		"food": 1.15,
		"stock": 1.10,
		"property": 0.60,
		"luxury": 0.70,
		"contraband": 0.45
	}

	var goods: Dictionary = {}
	var rng_seed: int = 1
	var visit: int = 0
	## Standing with the port (scripts/econ/rep.gd). The scene layer sets these before a
	## visit: a sour name is charged more, a good one less; a Privateer shifts contraband.
	## Both default to 1.0, so a caller that knows nothing about reputation sees the old
	## prices to the copper.
	var rep_mult: float = 1.0
	var sell_bonus: float = 1.0

	var _wobble_cache: Dictionary = {}

	func _init(p_goods: Dictionary, p_rng_seed: int = 1) -> void:
		goods = p_goods if p_goods != null else {}
		rng_seed = p_rng_seed
		visit = 0
		_wobble_cache = {}

	# --------------------------------------------------------------- visits --

	## Call when the player ties up: the next visit is priced again.
	func begin_visit() -> void:
		visit += 1
		_wobble_cache = {}

	# ------------------------------------------------------------ good data --

	func good(good_id: String) -> Dictionary:
		var def: Variant = goods.get(good_id, {})
		return def if def is Dictionary else {}

	func has_good(good_id: String) -> bool:
		return good(good_id).size() > 0

	func base_price(good_id: String) -> float:
		return float(good(good_id).get("base_price", 0.0))

	func category(good_id: String) -> String:
		return String(good(good_id).get("category", ""))

	func is_contraband(good_id: String) -> bool:
		return category(good_id) == "contraband"

	## Round 6: rum is a staple that doubles as food. Any good may opt in with
	## "staple": true.
	func is_staple(good_id: String) -> bool:
		return good_id == RUM_ID or bool(good(good_id).get("staple", false))

	## A crown port that keeps a governor is where the law actually looks over
	## your shoulder.
	func is_crown_governor(port: Dictionary) -> bool:
		if String(port.get("faction", "")) != "crown":
			return false
		var services: Variant = port.get("services", [])
		return services is Array and (services as Array).has("governor")

	## Buying is blocked for contraband only; staples stay legal to buy.
	func buy_blocked(good_id: String, port: Dictionary, license: bool) -> bool:
		if license:
			return false
		return is_crown_governor(port) and is_contraband(good_id)

	## Selling is blocked for contraband and for staples under a governor.
	func sell_blocked(good_id: String, port: Dictionary, license: bool) -> bool:
		if license or not is_crown_governor(port):
			return false
		return is_contraband(good_id) or is_staple(good_id)

	func needs_license(good_id: String, port: Dictionary, selling: bool = true) -> bool:
		return sell_blocked(good_id, port, false) if selling else buy_blocked(good_id, port, false)

	# -------------------------------------------------------------- pricing --

	## The wobble for this port / good / visit, cached per visit.
	func wobble(port_id: String, good_id: String) -> float:
		var key: String = "%d|%s|%s" % [visit, port_id, good_id]
		if _wobble_cache.has(key):
			return float(_wobble_cache[key])
		var rng := RandomNumberGenerator.new()
		rng.seed = _seed_for(port_id, good_id)
		var value: float = rng.randf_range(-WOBBLE, WOBBLE)
		_wobble_cache[key] = value
		return value

	## Port-local multiplier, 0.6..1.6, wobbled +-8 % per visit.
	func local_mult(port: Dictionary, good_id: String) -> float:
		var base: float = 1.0
		var market: Variant = port.get("market", {})
		if market is Dictionary and (market as Dictionary).has(good_id):
			base = clampf(float((market as Dictionary)[good_id]), MIN_MULT, MAX_MULT)
		var port_id: String = String(port.get("id", "port"))
		return clampf(base * (1.0 + wobble(port_id, good_id)), MIN_MULT, MAX_MULT)

	## Unit price. buy = what the port asks, sell = what the port pays.
	func price(port: Dictionary, good_id: String, buy: bool) -> float:
		var unit: float = base_price(good_id) * local_mult(port, good_id)
		var value: float = unit * rep_mult if buy else unit * SELL_RATIO * rep_mult * sell_bonus
		return snappedf(value, 0.01)

	## Quote for the UI: both prices, the multiplier and the stock.
	func quote(port: Dictionary, good_id: String) -> Dictionary:
		return {
			"buy": price(port, good_id, true),
			"sell": price(port, good_id, false),
			"mult": local_mult(port, good_id),
			"stock": stock(port, good_id)
		}

	## Deterministic market stock, driven by port size, good category and seed.
	## Stock does not drift with the visit counter: the warehouse of a port is
	## the same warehouse whether you visit today or next week.
	func stock(port: Dictionary, good_id: String) -> int:
		var size: int = clampi(int(port.get("size", 1)), 1, 5)
		var rng := RandomNumberGenerator.new()
		rng.seed = _stock_seed(String(port.get("id", "port")), good_id)
		var weight: float = float(CATEGORY_STOCK.get(category(good_id), 1.0))
		var base: float = (8.0 + 6.0 * float(size)) * weight
		return maxi(0, int(round(base)) + rng.randi_range(-3, 5))

	# ----------------------------------------------------------- cargo bits --

	## The stowage dictionary, whichever shape the ship uses.
	func hold(ship: Dictionary) -> Dictionary:
		var cargo: Variant = ship.get("cargo", {})
		if cargo is Dictionary:
			return cargo
		var existing: Variant = ship.get("cargo_hold", {})
		if existing is Dictionary:
			return existing
		ship["cargo_hold"] = {}
		return ship["cargo_hold"]

	## Slot capacity of the hull as carried by the player.
	func capacity(ship: Dictionary) -> int:
		var cargo: Variant = ship.get("cargo", 0)
		if cargo is Dictionary:
			return maxi(0, int(ship.get("cargo_cap", 0)))
		return maxi(0, int(cargo))

	func used(ship: Dictionary) -> int:
		var total: int = 0
		var stowed: Dictionary = hold(ship)
		for key in stowed.keys():
			total += int(stowed[key])
		return total

	func free_space(player: Dictionary) -> int:
		var ship: Dictionary = _ship(player)
		if ship.is_empty():
			return 0
		return maxi(0, capacity(ship) - used(ship))

	## What the player holds of one good.
	func held(player: Dictionary, good_id: String) -> int:
		var ship: Dictionary = _ship(player)
		if ship.is_empty():
			return 0
		return int(hold(ship).get(good_id, 0))

	# ---------------------------------------------------------------- trade --

	## Buy from the port. The purse and the hold are updated in place.
	func buy(player: Dictionary, port: Dictionary, good_id: String, qty: int,
			license: bool) -> Dictionary:
		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var result := {
			"ok": false,
			"qty": 0,
			"cost": 0.0,
			"error": "",
			"gold_after": gold,
			"stock_left": 0
		}
		if not has_good(good_id):
			result["error"] = "unknown good"
			return result
		if qty <= 0:
			result["error"] = "no quantity"
			return result
		var ship: Dictionary = _ship(player)
		if ship.is_empty():
			result["error"] = "no ship"
			return result
		if buy_blocked(good_id, port, license):
			result["error"] = "licence required for contraband"
			return result

		var unit: float = price(port, good_id, true)
		if unit <= 0.0:
			result["error"] = "no price"
			return result

		var in_market: int = stock(port, good_id)
		var space: int = free_space(player)
		result["stock_left"] = in_market

		var n: int = mini(qty, mini(in_market, space))
		n = mini(n, int(floor(gold / unit)))
		if n <= 0:
			if space <= 0:
				result["error"] = "hold is full"
			elif in_market <= 0:
				result["error"] = "market is out of stock"
			else:
				result["error"] = "not enough gold"
			return result

		var cost: float = minf(gold, snappedf(unit * float(n), 0.01))
		_stow(ship, good_id, n)
		player["gold"] = maxf(0.0, gold - cost)

		result["ok"] = true
		result["qty"] = n
		result["cost"] = cost
		result["gold_after"] = float(player["gold"])
		result["stock_left"] = maxi(0, in_market - n)
		return result

	## Sell to the port. The purse grows, the stowage shrinks.
	func sell(player: Dictionary, port: Dictionary, good_id: String, qty: int,
			license: bool) -> Dictionary:
		var gold: float = maxf(0.0, float(player.get("gold", 0.0)))
		var result := {
			"ok": false,
			"qty": 0,
			"revenue": 0.0,
			"error": "",
			"gold_after": gold
		}
		if not has_good(good_id):
			result["error"] = "unknown good"
			return result
		if qty <= 0:
			result["error"] = "no quantity"
			return result
		var ship: Dictionary = _ship(player)
		if ship.is_empty():
			result["error"] = "no ship"
			return result
		if sell_blocked(good_id, port, license):
			result["error"] = "licence required to sell this under the governor's nose"
			return result

		var on_board: int = held(player, good_id)
		if on_board <= 0:
			result["error"] = "nothing of that in the hold"
			return result

		var n: int = mini(qty, on_board)
		var revenue: float = snappedf(price(port, good_id, false) * float(n), 0.01)
		_unload(ship, good_id, n)
		player["gold"] = gold + revenue

		result["ok"] = true
		result["qty"] = n
		result["revenue"] = revenue
		result["gold_after"] = float(player["gold"])
		return result

	# -------------------------------------------------------------- internals --

	func _stow(ship: Dictionary, good_id: String, count: int) -> void:
		var stowed: Dictionary = hold(ship)
		stowed[good_id] = int(stowed.get(good_id, 0)) + count

	func _unload(ship: Dictionary, good_id: String, count: int) -> void:
		var stowed: Dictionary = hold(ship)
		var left: int = int(stowed.get(good_id, 0)) - count
		if left <= 0:
			stowed.erase(good_id)
		else:
			stowed[good_id] = left

	func _ship(player: Dictionary) -> Dictionary:
		var ship: Variant = player.get("ship", {})
		return ship if ship is Dictionary else {}

	func _seed_for(port_id: String, good_id: String) -> int:
		var h: int = string_hash(port_id)
		h = (h * 131) ^ string_hash(good_id)
		h = h ^ (rng_seed * 7919)
		h = h ^ (visit * 104729)
		return h & 0x7fffffffffffffff

	func _stock_seed(port_id: String, good_id: String) -> int:
		var h: int = string_hash("stock|" + port_id)
		h = (h * 131) ^ string_hash(good_id)
		h = h ^ (rng_seed * 7919)
		return h & 0x7fffffffffffffff

	## Stable string hash (djb2 over the code points) so price seeds do not
	## depend on the engine's own hash table.
	static func string_hash(text: String) -> int:
		var h: int = 5381
		for i in range(text.length()):
			h = ((h * 33) ^ text.unicode_at(i)) & 0x7fffffff
		return h
