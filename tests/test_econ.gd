extends SceneTree
## Headless acceptance tests for the port economy:
##   scripts/econ/market.gd, shipyard.gd, tavern.gd, governor.gd
##
## Fixtures are built here (same field names as the frozen contract) so the
## suite never edits scripts/data/** — that file belongs to another writer.
## For the tavern a real CrewGen script is passed in (that module is another
## wave's, but it is a pure leaf with no autoloads), and one check passes a
## prebuilt member pool instead to prove the fallback path works.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_econ.gd

const Market = preload("res://scripts/econ/market.gd")
const Shipyard = preload("res://scripts/econ/shipyard.gd")
const Tavern = preload("res://scripts/econ/tavern.gd")
const Governor = preload("res://scripts/econ/governor.gd")
const CrewGen = preload("res://scripts/crew/crew_gen.gd")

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


func approx(value: float, target: float, tol: float) -> bool:
	return absf(value - target) <= tol


func _run() -> void:
	_test_market()
	_test_shipyard()
	_test_tavern()
	_test_governor()
	_test_determinism()

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------- fixtures --

func _goods() -> Dictionary:
	return {
		"grain": {
			"id": "grain", "name": "Grain", "base_price": 4.0, "category": "food",
			"value": 1.0, "desc": "Sacks of rye."
		},
		"fish": {
			"id": "fish", "name": "Salted Fish", "base_price": 5.0, "category": "food",
			"value": 0.8, "desc": "Barrelled and salted."
		},
		"rum": {
			"id": "rum", "name": "Rum", "base_price": 9.0, "category": "food",
			"value": 0.9, "staple": true, "desc": "The currency of the lower deck."
		},
		"silk": {
			"id": "silk", "name": "Silk", "base_price": 45.0, "category": "property",
			"value": 0.4, "desc": "Fine bolts that must be kept dry."
		},
		"gunpowder": {
			"id": "gunpowder", "name": "Gunpowder", "base_price": 28.0, "category": "contraband",
			"value": 0.9, "desc": "Kegs of corned powder."
		},
		"ivory": {
			"id": "ivory", "name": "Ivory", "base_price": 95.0, "category": "contraband",
			"value": 0.4, "desc": "Tusks taken on the far coast."
		}
	}


func _ships() -> Dictionary:
	return {
		"skiff": {
			"id": "skiff", "name": "Coastal Skiff", "tier": 0, "hull": 60.0,
			"crew_max": 4, "cargo": 6, "cost": 0, "renown": 0
		},
		"sloop": {
			"id": "sloop", "name": "Coastal Sloop", "tier": 1, "hull": 150.0,
			"crew_max": 14, "cargo": 20, "cost": 450, "renown": 20
		},
		"brig": {
			"id": "brig", "name": "Merchant Brig", "tier": 2, "hull": 260.0,
			"crew_max": 20, "cargo": 34, "cost": 1100, "renown": 80
		},
		"galleon": {
			"id": "galleon", "name": "Treasure Galleon", "tier": 3, "hull": 420.0,
			"crew_max": 30, "cargo": 52, "cost": 2800, "renown": 250
		},
		"frigate": {
			"id": "frigate", "name": "Fifth-Rate Frigate", "tier": 4, "hull": 600.0,
			"crew_max": 44, "cargo": 66, "cost": 7000, "renown": 700
		},
		"flagship": {
			"id": "flagship", "name": "Dread Sovereign", "tier": 6, "hull": 1150.0,
			"crew_max": 76, "cargo": 110, "cost": 48000, "renown": 3200
		}
	}


func _upgrades() -> Dictionary:
	return {
		"deep_hold": {
			"id": "deep_hold", "name": "Deep Hold", "cost": 300,
			"applies": "ship", "effect": {"cargo": 8}, "tier_max": 6
		},
		"hull_reinforce": {
			"id": "hull_reinforce", "name": "Reinforced Hull", "cost": 180,
			"applies": "ship", "effect": {"hull": 30.0}, "tier_max": 3
		}
	}


func _archetypes() -> Dictionary:
	return {
		"deckhand": {"id": "deckhand", "name": "Deckhand", "wage": 6.0, "skills": {"sailor": 0.5, "gunner": 0.1, "carpenter": 0.2, "fighter": 0.3, "cook": 0.1, "charisma": 0.2}},
		"lookout": {"id": "lookout", "name": "Lookout", "wage": 5.0, "skills": {"sailor": 0.45, "gunner": 0.1, "carpenter": 0.15, "fighter": 0.25, "cook": 0.1, "charisma": 0.2}},
		"stowaway": {"id": "stowaway", "name": "Stowaway", "wage": 4.0, "skills": {"sailor": 0.25, "gunner": 0.15, "carpenter": 0.15, "fighter": 0.3, "cook": 0.2, "charisma": 0.25}},
		"cook": {"id": "cook", "name": "Cook", "wage": 8.0, "skills": {"sailor": 0.3, "gunner": 0.1, "carpenter": 0.15, "fighter": 0.25, "cook": 0.75, "charisma": 0.4}},
		"fighter": {"id": "fighter", "name": "Fighter", "wage": 11.0, "skills": {"sailor": 0.35, "gunner": 0.25, "carpenter": 0.15, "fighter": 0.8, "cook": 0.1, "charisma": 0.2}},
		"gunner": {"id": "gunner", "name": "Gunner", "wage": 14.0, "skills": {"sailor": 0.3, "gunner": 0.75, "carpenter": 0.2, "fighter": 0.4, "cook": 0.1, "charisma": 0.2}},
		"carpenter": {"id": "carpenter", "name": "Carpenter", "wage": 12.0, "skills": {"sailor": 0.4, "gunner": 0.1, "carpenter": 0.78, "fighter": 0.35, "cook": 0.1, "charisma": 0.2}},
		"bosun": {"id": "bosun", "name": "Bosun", "wage": 13.0, "skills": {"sailor": 0.7, "gunner": 0.3, "carpenter": 0.35, "fighter": 0.6, "cook": 0.1, "charisma": 0.45}},
		"navigator": {"id": "navigator", "name": "Navigator", "wage": 16.0, "skills": {"sailor": 0.6, "gunner": 0.2, "carpenter": 0.1, "fighter": 0.2, "cook": 0.1, "charisma": 0.4}},
		"pilot": {"id": "pilot", "name": "Pilot", "wage": 17.0, "skills": {"sailor": 0.72, "gunner": 0.2, "carpenter": 0.15, "fighter": 0.3, "cook": 0.1, "charisma": 0.3}},
		"surgeon": {"id": "surgeon", "name": "Surgeon", "wage": 18.0, "skills": {"sailor": 0.2, "gunner": 0.1, "carpenter": 0.1, "fighter": 0.2, "cook": 0.3, "charisma": 0.5}},
		"foreman": {"id": "foreman", "name": "Foreman", "wage": 24.0, "skills": {"sailor": 0.5, "gunner": 0.35, "carpenter": 0.6, "fighter": 0.55, "cook": 0.2, "charisma": 0.68}},
		"quartermaster": {"id": "quartermaster", "name": "Quartermaster", "wage": 20.0, "skills": {"sailor": 0.45, "gunner": 0.3, "carpenter": 0.2, "fighter": 0.5, "cook": 0.2, "charisma": 0.72}},
		"cutthroat": {"id": "cutthroat", "name": "Cutthroat", "wage": 9.0, "skills": {"sailor": 0.35, "gunner": 0.3, "carpenter": 0.2, "fighter": 0.75, "cook": 0.1, "charisma": 0.3}}
	}


func _navy_tiers() -> Dictionary:
	return {
		"watch": {"id": "watch", "wanted_min": 20.0, "ships": ["naval_cutter"], "count": 1, "label": "Coast Watch", "reward": 60},
		"cutter_patrol": {"id": "cutter_patrol", "wanted_min": 45.0, "ships": ["naval_cutter", "naval_cutter"], "count": 2, "label": "Cutter Patrol", "reward": 130},
		"hunter_fleet": {"id": "hunter_fleet", "wanted_min": 60.0, "ships": ["naval_cutter", "naval_frigate"], "count": 3, "label": "Hunter Fleet", "reward": 400},
		"squadron": {"id": "squadron", "wanted_min": 80.0, "ships": ["naval_frigate", "naval_frigate", "brig_a"], "count": 4, "label": "Battle Squadron", "reward": 850},
		"admiral": {"id": "admiral", "wanted_min": 100.0, "ships": ["line_a", "naval_frigate", "frigate_a"], "count": 5, "label": "Admiral Fleet", "reward": 2000}
	}


func _port_crown() -> Dictionary:
	return {
		"id": "p_crown", "name": "Crown Quay", "region": "r_1", "region_name": "Welche See",
		"faction": "crown", "type": "trading",
		"services": ["market", "shipyard", "tavern", "governor", "repair"],
		"size": 3,
		"market": {"grain": 0.8, "fish": 0.95, "rum": 1.25, "silk": 1.4, "gunpowder": 0.9},
		"wanted_crew": 6
	}


func _port_dock() -> Dictionary:
	var port := _port_crown()
	port["id"] = "p_dock"
	port["name"] = "Stone Dock"
	port["type"] = "naval"
	port["size"] = 2
	port["services"] = ["market", "shipyard", "tavern", "governor", "repair", "dock"]
	return port


func _port_haven() -> Dictionary:
	return {
		"id": "p_haven", "name": "Widow Cove", "region": "r_2", "region_name": "Tote See",
		"faction": "pirate", "type": "haven",
		"services": ["tavern", "black_market", "shipyard", "repair", "dock", "anchor"],
		"size": 3,
		"market": {"grain": 1.2, "rum": 0.85, "gunpowder": 1.1, "ivory": 0.9},
		"wanted_crew": 9
	}


func _port_village() -> Dictionary:
	return {
		"id": "p_village", "name": "Fishwick", "region": "r_3", "region_name": "Kalte Bucht",
		"faction": "crown", "type": "village",
		"services": ["market", "tavern"],
		"size": 1,
		"market": {"grain": 1.1, "fish": 1.3},
		"wanted_crew": 4
	}


func _player(gold: float, cap: int, hold: Dictionary = {}) -> Dictionary:
	return {
		"gold": gold,
		"renown": 0,
		"wanted": 0.0,
		"rations": 10.0,
		"region": "r_1",
		"heat": {},
		"crew": [],
		"ship": {
			"def_id": "sloop", "name": "Test Wake",
			"hull": 150.0, "hull_max": 150.0, "sail_hp": 1.0, "water": 0.0,
			"leaks": [], "cannons": [], "crew": [],
			"cargo": cap, "cargo_cap": cap, "cargo_hold": hold.duplicate(true),
			"gold": 0.0, "rations": 10.0, "water_store": 0.0, "upgrades": [],
			"morale": 0.7
		}
	}


func _all_have(crew: Array, key: String) -> bool:
	for raw_member in crew:
		if not (raw_member is Dictionary) or not (raw_member as Dictionary).has(key):
			return false
	return true


# ------------------------------------------------------------------ market --

func _test_market() -> void:
	var market := Market.Price.new(_goods(), 1234)
	var crown := _port_crown()

	var buy_price: float = market.price(crown, "grain", true)
	var sell_price: float = market.price(crown, "grain", false)
	ok(buy_price > 0.0, "grain has a buy price", "%.2f" % buy_price)
	ok(approx(sell_price / buy_price, 0.85, 0.005),
		"the sell price is 85 percent of the buy price",
		"buy=%.2f sell=%.2f" % [buy_price, sell_price])

	var mult_ok := true
	var mult_detail := ""
	for v in range(20):
		market.begin_visit()
		for good_id in _goods().keys():
			var mult: float = market.local_mult(crown, good_id)
			if mult < 0.6 - 0.0001 or mult > 1.6 + 0.0001:
				mult_ok = false
				mult_detail = "%.3f for %s" % [mult, good_id]
	ok(mult_ok, "local_mult stays inside 0.6..1.6 across 20 visits", mult_detail)

	var base_ok := true
	for good_id in crown["market"].keys():
		var raw: float = float(crown["market"][good_id])
		var ratio: float = market.local_mult(crown, good_id) / raw
		if ratio < 0.915 or ratio > 1.085:
			base_ok = false
	ok(base_ok, "the wobble stays inside +-8 percent of the port multiplier",
		"all market goods checked")

	var before: Dictionary = {}
	var fresh := Market.Price.new(_goods(), 555)
	for good_id in ["grain", "fish", "rum", "silk"]:
		before[good_id] = fresh.price(crown, good_id, true)
	fresh.begin_visit()
	var moved: int = 0
	for good_id in before.keys():
		if not approx(float(before[good_id]), fresh.price(crown, good_id, true), 0.0001):
			moved += 1
	ok(moved >= 2, "a new visit moves the prices", "%d of 4 changed" % moved)

	# Buying: cost, purse and stowage.
	var captain := _player(1000.0, 20)
	var unit: float = market.price(crown, "grain", true)
	var deal: Dictionary = market.buy(captain, crown, "grain", 10, false)
	ok(deal["ok"], "buying grain works at a crown market", String(deal["error"]))
	ok(int(deal["qty"]) == 10, "the whole order is filled", "qty=%d" % int(deal["qty"]))
	ok(approx(float(deal["cost"]), unit * 10.0, 0.02), "cost is qty times the unit price",
		"cost=%.2f unit=%.2f" % [float(deal["cost"]), unit])
	ok(approx(float(captain["gold"]), 1000.0 - float(deal["cost"]), 0.02),
		"gold is deducted exactly", "gold=%.2f" % float(captain["gold"]))
	ok(approx(float(deal["gold_after"]), float(captain["gold"]), 0.001),
		"gold_after matches the purse", "")
	ok(int(market.held(captain, "grain")) == 10, "the grain is in the hold",
		"held=%d" % int(market.held(captain, "grain")))

	# A purse that cannot cover the order trims it instead of going negative.
	var poor := _player(5.0, 20)
	var refused: Dictionary = market.buy(poor, crown, "silk", 10, false)
	ok(not refused["ok"], "a poor captain cannot buy silk", String(refused["error"]))
	ok(approx(float(poor["gold"]), 5.0, 0.001), "a refusal leaves the purse untouched",
		"gold=%.2f" % float(poor["gold"]))

	var partial := _player(100.0, 20)
	var silk_unit: float = market.price(crown, "silk", true)
	var trimmed: Dictionary = market.buy(partial, crown, "silk", 10, false)
	var expected: int = int(floor(100.0 / silk_unit))
	ok(int(trimmed["qty"]) == expected, "the order is trimmed to the gold",
		"qty=%d expected=%d" % [int(trimmed["qty"]), expected])
	ok(float(partial["gold"]) >= 0.0 and float(partial["gold"]) < silk_unit,
		"the purse never goes negative", "gold=%.2f" % float(partial["gold"]))

	# Cargo capacity.
	var small := _player(10000.0, 4)
	var capped: Dictionary = market.buy(small, crown, "grain", 10, false)
	ok(int(capped["qty"]) == 4, "the hold caps a purchase at its free slots",
		"qty=%d" % int(capped["qty"]))
	var overfull: Dictionary = market.buy(small, crown, "fish", 1, false)
	ok(not overfull["ok"] and String(overfull["error"]).find("hold") >= 0,
		"a full hold refuses more cargo", String(overfull["error"]))

	# The frozen ship-state shape keeps the stowage in ship.cargo and the
	# capacity in ship.cargo_cap; market.gd accepts both shapes.
	var legacy := _player(1000.0, 20)
	legacy["ship"]["cargo"] = {"grain": 3}
	legacy["ship"]["cargo_cap"] = 5
	ok(int(market.free_space(legacy)) == 2, "a dict-shaped hold reports free slots from cargo_cap",
		"free=%d" % int(market.free_space(legacy)))
	var mixed: Dictionary = market.buy(legacy, crown, "fish", 2, false)
	ok(mixed["ok"] and int((legacy["ship"]["cargo"] as Dictionary).get("fish", 0)) == 2,
		"buying writes into a dict-shaped hold", String(mixed["error"]))
	var mixed_full: Dictionary = market.buy(legacy, crown, "fish", 1, false)
	ok(not mixed_full["ok"], "a dict-shaped hold fills up like any other",
		String(mixed_full["error"]))

	# Stock is deterministic, limited and drains with the sale.
	var stock_first: int = market.stock(crown, "grain")
	ok(stock_first == market.stock(crown, "grain"), "stock is stable inside a visit",
		"%d" % stock_first)
	var twin := Market.Price.new(_goods(), 1234)
	ok(twin.stock(crown, "grain") == stock_first, "the same seed gives the same stock",
		"%d vs %d" % [twin.stock(crown, "grain"), stock_first])
	var rich := _player(100000.0, 500)
	var drained: Dictionary = market.buy(rich, crown, "grain", 999, false)
	ok(int(drained["qty"]) == stock_first, "stock limits a purchase",
		"qty=%d stock=%d" % [int(drained["qty"]), stock_first])
	ok(int(drained["stock_left"]) == 0, "the market is emptied by the purchase",
		"left=%d" % int(drained["stock_left"]))

	# Contraband under a governor.
	var smuggler := _player(5000.0, 40)
	var powder: Dictionary = market.buy(smuggler, crown, "gunpowder", 2, false)
	ok(not powder["ok"], "contraband is refused at a crown port with a governor",
		String(powder["error"]))
	ok(approx(float(smuggler["gold"]), 5000.0, 0.001),
		"no gold changes hands on a refusal", "gold=%.2f" % float(smuggler["gold"]))
	var licensed: Dictionary = market.buy(smuggler, crown, "gunpowder", 2, true)
	ok(licensed["ok"], "a licence lets the contraband through", String(licensed["error"]))

	var open_port := _port_crown()
	open_port["id"] = "p_open"
	open_port["services"] = ["market", "tavern"]
	var open_deal: Dictionary = market.buy(_player(5000.0, 40), open_port, "ivory", 1, false)
	ok(open_deal["ok"], "contraband moves where there is no governor", String(open_deal["error"]))

	# Round 6: rum is a staple. Legal to buy, needs a licence to sell to the law.
	var rum_buy: Dictionary = market.buy(_player(5000.0, 40), crown, "rum", 2, false)
	ok(rum_buy["ok"], "rum needs no licence to buy", String(rum_buy["error"]))
	var rum_trader := _player(5000.0, 40, {"rum": 2})
	var rum_sell: Dictionary = market.sell(rum_trader, crown, "rum", 2, false)
	ok(not rum_sell["ok"], "selling rum under a governor needs a licence",
		String(rum_sell["error"]))
	var rum_licensed: Dictionary = market.sell(rum_trader, crown, "rum", 2, true)
	ok(rum_licensed["ok"], "a licence clears the rum sale", String(rum_licensed["error"]))
	ok(int(market.held(rum_trader, "rum")) == 0, "the rum left the hold", "")

	# Selling: revenue, stock, oversell.
	var trader := _player(0.0, 20, {"grain": 10})
	var sell_unit: float = market.price(crown, "grain", false)
	var sale: Dictionary = market.sell(trader, crown, "grain", 4, false)
	ok(sale["ok"] and int(sale["qty"]) == 4, "selling four grain works", String(sale["error"]))
	ok(approx(float(sale["revenue"]), sell_unit * 4.0, 0.02), "revenue is qty times the sell price",
		"revenue=%.2f unit=%.2f" % [float(sale["revenue"]), sell_unit])
	ok(approx(float(trader["gold"]), float(sale["revenue"]), 0.02),
		"the revenue lands in the purse", "gold=%.2f" % float(trader["gold"]))
	ok(int(market.held(trader, "grain")) == 6, "the hold shrinks by the sale",
		"held=%d" % int(market.held(trader, "grain")))
	var oversell: Dictionary = market.sell(trader, crown, "grain", 99, false)
	ok(int(oversell["qty"]) == 6, "selling more than you hold only sells the stock",
		"qty=%d" % int(oversell["qty"]))
	var empty: Dictionary = market.sell(trader, crown, "grain", 1, false)
	ok(not empty["ok"], "an empty hold sells nothing", String(empty["error"]))

	var unknown: Dictionary = market.buy(_player(100.0, 10), crown, "unobtanium", 1, false)
	ok(not unknown["ok"], "an unknown good is refused", String(unknown["error"]))
	var nothing: Dictionary = market.buy(_player(100.0, 10), crown, "grain", 0, false)
	ok(not nothing["ok"], "a zero quantity is refused", String(nothing["error"]))


# ---------------------------------------------------------------- shipyard --

func _test_shipyard() -> void:
	var yard := Shipyard.Yard.new(_ships(), _upgrades())
	var trading := _port_crown()
	var haven := _port_haven()

	var tier_list: Array = yard.available(_ships(), trading, 5000, 100000.0)
	ok(tier_list.has("skiff") and tier_list.has("galleon") and not tier_list.has("frigate"),
		"a size-3 port sells up to tier 3", str(tier_list))

	var low_renown: Array = yard.available(_ships(), trading, 10, 100000.0)
	ok(low_renown == ["skiff"], "a nameless captain only gets the free skiff", str(low_renown))

	var no_gold: Array = yard.available(_ships(), trading, 5000, 0.0)
	ok(no_gold == ["skiff"], "an empty purse only gets the free skiff", str(no_gold))

	var thin_purse: Array = yard.available(_ships(), trading, 5000, 500.0)
	ok(thin_purse == ["skiff"], "500 gold does not cover the marked-up sloop", str(thin_purse))

	var haven_list: Array = yard.available(_ships(), haven, 10000, 100000.0)
	ok(haven_list.has("frigate"), "a haven sells every tier", str(haven_list))
	ok(haven_list.has("galleon") and haven_list.has("sloop"), "a haven still gates renown and gold", "")

	var sloop: Dictionary = yard.ship_def("sloop")
	var price_trading: float = yard.price(sloop, trading)
	var price_haven: float = yard.price(sloop, haven)
	ok(approx(price_trading, 450.0 * 1.14, 0.6), "a size-3 port marks the sloop up to 513",
		"%.1f" % price_trading)
	ok(approx(price_haven, price_trading * 0.9, 0.6), "a haven undercuts by 10 percent",
		"%.1f against %.1f" % [price_haven, price_trading])
	ok(yard.price(yard.ship_def("skiff"), trading) == 0.0, "the skiff stays free", "")

	var market_only := _port_crown()
	market_only["services"] = ["market"]
	var buyer := _player(10000.0, 20)
	buyer["renown"] = 100
	var no_yard: Dictionary = yard.buy(buyer, market_only, "sloop")
	ok(not no_yard["ok"], "ships are only sold where there is a shipyard", String(no_yard["error"]))

	var nobody := _player(10000.0, 20)
	var too_famous: Dictionary = yard.buy(nobody, trading, "brig")
	ok(not too_famous["ok"], "a nameless captain cannot buy a brig", String(too_famous["error"]))

	var broke := _player(10.0, 20)
	broke["renown"] = 100
	var too_poor: Dictionary = yard.buy(broke, trading, "sloop")
	ok(not too_poor["ok"], "the hull has to be in the purse", String(too_poor["error"]))

	var captain := _player(10000.0, 20)
	captain["renown"] = 100
	captain["ship"]["crew"] = [{"id": "c_1"}, {"id": "c_2"}]
	var bought: Dictionary = yard.buy(captain, trading, "sloop")
	ok(bought["ok"], "buying a sloop works", String(bought["error"]))
	ok(approx(float(captain["gold"]), 10000.0 - float(bought["cost"]), 0.01),
		"the hull is paid for", "gold=%.1f" % float(captain["gold"]))
	ok(String(captain["ship"]["def_id"]) == "sloop", "the new hull replaces the old one", "")
	ok(int(captain["ship"]["cargo"]) == 20, "the new hull carries 20 slots",
		"cargo=%d" % int(captain["ship"]["cargo"]))
	ok(approx(float(captain["ship"]["hull"]), 150.0, 0.01), "the new hull is undamaged",
		"hull=%.1f" % float(captain["ship"]["hull"]))
	ok((captain["ship"]["crew"] as Array).size() == 2, "the crew moves over", "")
	ok(not yard.ship_def("nonsense").size() > 0, "an unknown hull id is empty", "")

	var haulier := _player(10000.0, 20, {"grain": 30})
	haulier["renown"] = 100
	var moved: Dictionary = yard.buy(haulier, trading, "sloop")
	ok(moved["ok"], "a loaded captain can still buy a hull", String(moved["error"]))
	var stowed: Dictionary = haulier["ship"]["cargo_hold"]
	ok(int(stowed.get("grain", 0)) == 20, "only the cargo that fits moves over",
		"grain=%d" % int(stowed.get("grain", 0)))

	# Repairs.
	var damaged := {"hull": 60.0, "hull_max": 150.0, "water": 0.6, "leaks": []}
	var cost_plain: float = yard.repair_cost(damaged, trading)
	var cost_dock: float = yard.repair_cost(damaged, _port_dock())
	ok(approx(cost_plain, 90.0 * 1.4, 0.2), "repairs cost 1.4 gold per missing hull point",
		"%.2f" % cost_plain)
	ok(approx(cost_dock, cost_plain * 0.5, 0.2), "a dock halves the repair bill",
		"%.2f against %.2f" % [cost_dock, cost_plain])
	ok(yard.repair_cost({"hull": 150.0, "hull_max": 150.0}, trading) == 0.0,
		"an undamaged hull costs nothing to repair", "")
	ok(approx(yard.repair_cost(damaged, trading, 0.5), cost_plain * 0.5, 0.3),
		"a discount shaves the bill", "%.2f" % yard.repair_cost(damaged, trading, 0.5))

	var hurt := _player(1000.0, 20)
	hurt["ship"]["hull"] = 60.0
	hurt["ship"]["water"] = 0.6
	hurt["ship"]["leaks"] = [{"id": "l1", "size": 0.4, "sealed": false}]
	var fixed: Dictionary = yard.repair(hurt, _port_dock())
	ok(fixed["ok"], "a dock repairs the hull", String(fixed["error"]))
	ok(approx(float(hurt["ship"]["hull"]), 150.0, 0.01), "the hull is back to full",
		"hull=%.1f" % float(hurt["ship"]["hull"]))
	ok(float(hurt["ship"]["water"]) == 0.0 and (hurt["ship"]["leaks"] as Array).is_empty(),
		"a dock pumps the water out and clears the leaks", "")
	ok(approx(float(hurt["gold"]), 1000.0 - float(fixed["cost"]), 0.05),
		"the repair bill is paid", "gold=%.2f" % float(hurt["gold"]))

	var penniless := _player(10.0, 20)
	penniless["ship"]["hull"] = 10.0
	var no_repair: Dictionary = yard.repair(penniless, _port_dock())
	ok(not no_repair["ok"], "a broke captain cannot afford a refit", String(no_repair["error"]))
	var no_berth: Dictionary = yard.repair(_player(1000.0, 20), market_only)
	ok(not no_berth["ok"], "no repair berth means no repair", String(no_berth["error"]))

	# Upgrades.
	var u_player := _player(1000.0, 20)
	u_player["ship"]["def_id"] = "sloop"
	var no_service: Dictionary = yard.install_upgrade(u_player, "deep_hold", market_only)
	ok(not no_service["ok"], "an upgrade needs a shipyard or dock", String(no_service["error"]))
	var small_purse := _player(10.0, 20)
	small_purse["ship"]["def_id"] = "sloop"
	var upgrade_poor: Dictionary = yard.install_upgrade(small_purse, "deep_hold", trading)
	ok(not upgrade_poor["ok"], "an upgrade needs the gold", String(upgrade_poor["error"]))

	var fitted: Dictionary = yard.install_upgrade(u_player, "deep_hold", trading)
	ok(fitted["ok"], "deep hold fits at a shipyard", String(fitted["error"]))
	ok(int(u_player["ship"]["cargo"]) == 28, "the hold grows by eight slots",
		"cargo=%d" % int(u_player["ship"]["cargo"]))
	ok((u_player["ship"]["upgrades"] as Array).has("deep_hold"), "the upgrade is listed on the ship", "")
	ok(approx(float(u_player["gold"]), 700.0, 0.01), "the upgrade is paid for",
		"gold=%.2f" % float(u_player["gold"]))
	var twice: Dictionary = yard.install_upgrade(u_player, "deep_hold", trading)
	ok(not twice["ok"], "an upgrade cannot be fitted twice", String(twice["error"]))
	var reinforced: Dictionary = yard.install_upgrade(u_player, "hull_reinforce", trading)
	ok(reinforced["ok"] and approx(float(u_player["ship"]["hull_max"]), 180.0, 0.01),
		"reinforced hull raises hull_max", "hull_max=%.1f" % float(u_player["ship"]["hull_max"]))

	ok(yard.refit_ok(u_player, trading), "refit is possible at a shipyard", "")
	ok(not yard.refit_ok(u_player, market_only), "no refit at a market-only port", "")
	ok(not yard.refit_ok({"ship": {}}, trading), "no refit without a ship", "")


# ------------------------------------------------------------------ tavern --

func _test_tavern() -> void:
	var tavern := Tavern.Tavern.new(_archetypes(), CrewGen, 77)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var village := _port_village()
	var haven := _port_haven()

	var village_pool: Array = tavern.pool_for(village, 5000)
	ok(village_pool.has("deckhand"), "a village tavern has deckhands", str(village_pool))
	ok(not village_pool.has("quartermaster") and not village_pool.has("foreman")
		and not village_pool.has("surgeon"),
		"a village never fields officers", str(village_pool))

	var village_crew: Array = tavern.crew_for_hire(village, 5000, 6, rng)
	ok(village_crew.size() == 4, "the tavern hands out at most wanted_crew heads",
		"%d members" % village_crew.size())
	var outside: int = 0
	for raw_member in village_crew:
		var member: Dictionary = raw_member
		if not village_pool.has(String(member["archetype"])):
			outside += 1
	ok(outside == 0, "no village hire comes from outside the village pool",
		"%d outside" % outside)
	ok(_all_have(village_crew, "wage") and _all_have(village_crew, "morale"),
		"hires come back as full crew states", "%d members" % village_crew.size())

	ok(tavern.crew_for_hire(village, 5000, 0, rng).is_empty(), "asking for nobody hires nobody", "")
	var no_dice: Array = tavern.crew_for_hire(village, 5000, 2, null)
	ok(no_dice.size() == 2, "the tavern rolls its own dice when none are passed",
		"%d members" % no_dice.size())
	var empty_data := Tavern.Tavern.new({}, CrewGen, 3)
	var still_hires: Array = empty_data.crew_for_hire(village, 0, 2, rng)
	ok(still_hires.size() == 2, "an empty archetype table still opens the tavern",
		"%d members" % still_hires.size())
	var no_tavern := _port_crown()
	no_tavern["services"] = ["market"]
	ok(tavern.crew_for_hire(no_tavern, 5000, 3, rng).is_empty(), "no tavern means no crew", "")

	var haven_pool: Array = tavern.pool_for(haven, 300)
	ok(haven_pool.has("quartermaster") and haven_pool.has("cutthroat"),
		"a haven fields cutthroats and a quartermaster", str(haven_pool))
	ok(not tavern.pool_for(haven, 0).has("quartermaster"),
		"a nameless captain cannot hire a quartermaster", "")

	ok(approx(tavern.hire_cost({"wage": 10.0, "pay_mode": "wage"}), 20.0, 0.001),
		"the signing fee is two days wage", "")
	ok(approx(tavern.hire_cost({"wage": 10.0, "pay_mode": "share"}), 25.0, 0.001),
		"share crews ask a quarter more", "")
	ok(approx(tavern.hire_cost({"wage": 0.0}), 0.0, 0.001), "a wage-less hire costs nothing", "")

	var crew := [
		{"wage": 6.0, "pay_mode": "wage"},
		{"wage": 14.0, "pay_mode": "wage"},
		{"wage": 20.0, "pay_mode": "share", "share": 0.04}
	]
	ok(approx(tavern.wages_due(crew, 3.0), 60.0, 0.001), "wages cover wage crews only",
		"%.2f" % tavern.wages_due(crew, 3.0))
	ok(tavern.wages_due([], 3.0) == 0.0, "an empty crew owes nothing", "")
	ok(approx(tavern.shares_total(crew), 0.04, 0.0001), "share crews claim their cut", "")

	# Grog: a tot per head, one rum unit covers two crew-days.
	var drinkers := [
		{"id": "a", "morale": 0.5, "health": 1.0, "drunk": 0.0},
		{"id": "b", "morale": 0.5, "health": 1.0, "drunk": 0.0},
		{"id": "c", "morale": 0.5, "health": 1.0, "drunk": 0.0},
		{"id": "d", "morale": 0.5, "health": 1.0, "drunk": 0.0}
	]
	var tippler := _player(100.0, 20, {"rum": 2})
	tippler["rations"] = 10.0
	var grog: Dictionary = tavern.grog_issue(tippler, drinkers)
	ok(grog["ok"], "a tot is poured", String(grog["error"]))
	ok(int(grog["units_used"]) == 2, "two rum units serve four heads",
		"units=%d" % int(grog["units_used"]))
	ok(approx(float(grog["crew_days"]), 4.0, 0.001), "one rum unit is two crew-days",
		"%.1f" % float(grog["crew_days"]))
	ok(approx(float(drinkers[0]["morale"]), 0.62, 0.001), "a tot raises morale by 0.12",
		"%.2f" % float(drinkers[0]["morale"]))
	ok(approx(float(drinkers[0]["drunk"]), 0.35, 0.001) and float(drinkers[0]["drunk"]) <= 0.5,
		"a tot sets drunk under the cap", "%.2f" % float(drinkers[0]["drunk"]))
	ok(int(grog["crew_served"]) == 4, "every head got one", "%d served" % int(grog["crew_served"]))
	ok(tavern.rum_units(tippler) == 0, "the rum is gone", "%d left" % tavern.rum_units(tippler))
	ok(approx(float(grog["morale_after"]), 0.62, 0.001), "the crew average rose too",
		"%.2f" % float(grog["morale_after"]))
	ok(not bool(grog["ration_substitute"]), "a full purse still eats its rations", "")

	tippler["ship"]["cargo_hold"]["rum"] = 2
	tavern.grog_issue(tippler, drinkers)
	ok(approx(float(drinkers[0]["drunk"]), 0.5, 0.001), "drunk stops at the cap",
		"%.2f" % float(drinkers[0]["drunk"]))

	var dry := _player(100.0, 20)
	var thirsty := [{"id": "x", "morale": 0.5, "health": 1.0}]
	var none: Dictionary = tavern.grog_issue(dry, thirsty)
	ok(not none["ok"] and approx(float(thirsty[0]["morale"]), 0.5, 0.001),
		"no rum means no tot and no cheer", String(none["error"]))
	ok(not tavern.grog_issue(_player(100.0, 20, {"rum": 2}), [])["ok"],
		"an empty crew gets no grog", "")

	# Chronic shortage: rum in place of half the ration.
	var broke := _player(12.0, 20, {"rum": 2})
	broke["rations"] = 1.0
	var hungry := [
		{"id": "a", "morale": 0.4, "health": 1.0}, {"id": "b", "morale": 0.4, "health": 1.0},
		{"id": "c", "morale": 0.4, "health": 1.0}, {"id": "d", "morale": 0.4, "health": 1.0}
	]
	var short: Dictionary = tavern.grog_issue(broke, hungry)
	ok(bool(short["ration_substitute"]), "a broke captain waters the rations with rum", "")
	ok(float(short["rations_saved"]) > 0.0 and float(broke["rations"]) > 1.0,
		"the rum is counted as rations", "saved=%.1f rations=%.1f" % [
			float(short["rations_saved"]), float(broke["rations"])])
	ok(approx(float(short["morale_decay_mult"]), 0.5, 0.001),
		"morale decays half as fast when the crew is drunk", "")

	# Drunk: decay and the reload / pump penalties.
	var top: float = tavern.decay_drunk(drinkers, 4.0)
	ok(approx(top, 0.18, 0.001), "drunk decays 0.08 per game hour", "%.2f" % top)
	ok(approx(tavern.reload_mult(drinkers[0]), 1.09, 0.01), "drunk slows the reload",
		"%.2f" % tavern.reload_mult(drinkers[0]))
	ok(approx(tavern.pump_mult(drinkers[0]), 0.91, 0.01), "drunk slows the pumps",
		"%.2f" % tavern.pump_mult(drinkers[0]))
	tavern.decay_drunk(drinkers, 10.0)
	ok(float(drinkers[0]["drunk"]) == 0.0, "a night in the bilge clears the rum", "")
	ok(approx(tavern.reload_mult(drinkers[0]), 1.0, 0.001), "sober crew reload at normal speed", "")
	ok(approx(tavern.pump_mult(drinkers[0]), 1.0, 0.001), "sober crew pump at normal speed", "")

	# Prebuilt member pool instead of a generator.
	var prebuilt := [{
		"id": "p_1", "name": "Pool Hand", "wage": 8.0, "pay_mode": "wage",
		"morale": 0.7, "health": 1.0, "archetype": "deckhand", "drunk": 0.0
	}]
	var pool_tavern := Tavern.Tavern.new(_archetypes(), prebuilt, 5)
	var from_pool: Array = pool_tavern.crew_for_hire(village, 5000, 2, rng)
	ok(from_pool.size() == 2 and String((from_pool[0] as Dictionary)["id"]) == "p_1",
		"a prebuilt member pool can stand in for a generator", "%d members" % from_pool.size())


# ---------------------------------------------------------------- governor --

func _test_governor() -> void:
	var gov := Governor.Governor.new(_navy_tiers(), 4242)
	var crown := _port_crown()

	ok(approx(gov.bribe_cost(50.0), 1150.0, 0.01), "bribe cost is wanted times 22 plus 50",
		"%.2f" % gov.bribe_cost(50.0))
	ok(approx(gov.bribe_cost(50.0, 700), 575.0, 0.01), "a famous captain pays half", "")
	ok(approx(gov.bribe_cost(0.0), 50.0, 0.01), "a clean slate still costs the flat fee", "")

	var criminal := _player(5000.0, 20)
	criminal["wanted"] = 50.0
	criminal["heat"] = {"r_1": 60.0}
	criminal["region"] = "r_1"
	var cut: Dictionary = gov.bribe(criminal, 50.0)
	ok(cut["ok"], "the bribe goes through", String(cut["error"]))
	ok(float(cut["cut"]) >= 30.0 - 0.001 and float(cut["cut"]) <= 45.0 + 0.001,
		"the wanted level drops by 30 to 45", "cut=%.2f" % float(cut["cut"]))
	ok(approx(float(criminal["wanted"]), 50.0 - float(cut["cut"]), 0.01),
		"wanted is updated on the player", "wanted=%.2f" % float(criminal["wanted"]))
	ok(approx(float(criminal["heat"]["r_1"]), 40.0, 0.01), "the region heat drops by 20",
		"%.1f" % float(criminal["heat"]["r_1"]))
	ok(approx(float(criminal["gold"]), 5000.0 - float(cut["cost"]), 0.01),
		"the bribe is paid", "gold=%.2f" % float(criminal["gold"]))
	ok(approx(float(cut["heat_after"]), 40.0, 0.01), "the report quotes the new heat", "")

	var penniless := _player(10.0, 20)
	penniless["wanted"] = 50.0
	var refused: Dictionary = gov.bribe(penniless, 50.0)
	ok(not refused["ok"] and approx(float(penniless["wanted"]), 50.0, 0.001),
		"a bribe you cannot pay changes nothing", String(refused["error"]))
	ok(approx(float(penniless["gold"]), 10.0, 0.001), "and the purse keeps its coins", "")

	ok(approx(gov.pardon_cost(0), 150.0, 0.01), "a pardon starts at 150",
		"%.2f" % gov.pardon_cost(0))
	ok(gov.pardon_cost(250) > gov.pardon_cost(0), "a pardon costs more with a name", "")

	var sinner := _player(2000.0, 20)
	sinner["wanted"] = 80.0
	sinner["heat"] = {"r_1": 40.0, "r_2": 25.0}
	var clean: Dictionary = gov.pardon(sinner)
	ok(clean["ok"], "the pardon is granted", String(clean["error"]))
	ok(approx(float(sinner["wanted"]), 0.0, 0.001), "wanted is wiped", "")
	ok(float(sinner["heat"]["r_1"]) == 0.0 and float(sinner["heat"]["r_2"]) == 0.0,
		"every region heat is wiped", "")
	ok(approx(float(sinner["gold"]), 2000.0 - float(clean["cost"]), 0.01),
		"the pardon is paid", "gold=%.2f" % float(sinner["gold"]))

	var rum_licence: float = gov.license_cost("rum", crown)
	ok(approx(rum_licence, (40.0 + 75.0) * 0.6, 0.01),
		"a rum licence at a size-3 crown port costs 69", "%.2f" % rum_licence)
	ok(gov.license_cost("rum", _port_haven()) == 0.0, "a haven charges nothing for a licence", "")
	ok(gov.license_cost("ivory", crown) > rum_licence, "contraband licences cost more", "")

	ok(approx(gov.cool(10.0, 10.0), 6.5, 0.0001), "heat cools 0.35 per minute",
		"%.3f" % gov.cool(10.0, 10.0))
	ok(approx(gov.cool(10.0, 10.0, true), 10.0, 0.0001), "a haven never loses heat", "")
	ok(approx(gov.cool(2.0, 10.0), 0.0, 0.0001), "heat never goes negative", "")
	ok(approx(gov.cool(10.0, 0.0), 10.0, 0.0001), "no time means no cooling", "")

	ok(approx(gov.wanted_from_heat({"a": 50.0, "b": 100.0}), 60.0, 0.0001),
		"heat sums with a 0.4 weight", "%.2f" % gov.wanted_from_heat({"a": 50.0, "b": 100.0}))
	ok(approx(gov.wanted_from_heat({"a": 300.0}), 100.0, 0.0001), "wanted caps at 100", "")
	ok(approx(gov.wanted_from_heat({}), 0.0, 0.0001), "no heat means no wanted level", "")

	var tier: Dictionary = gov.active_tier(70.0)
	ok(String(tier.get("id", "")) == "hunter_fleet", "wanted 70 brings the hunter fleet",
		String(tier.get("id", "none")))
	ok(gov.active_tier(5.0).is_empty(), "a small wanted level wakes nobody", "")


# ------------------------------------------------------------- determinism --

func _test_determinism() -> void:
	var port := _port_crown()
	var first := Market.Price.new(_goods(), 99)
	var second := Market.Price.new(_goods(), 99)
	var same_prices := true
	var detail := ""
	for good_id in _goods().keys():
		if not approx(first.price(port, good_id, true), second.price(port, good_id, true), 0.0001):
			same_prices = false
			detail = String(good_id)
	ok(same_prices, "the same seed gives the same prices", detail)

	first.begin_visit()
	second.begin_visit()
	var same_after_visit := true
	for good_id in _goods().keys():
		if not approx(first.price(port, good_id, true), second.price(port, good_id, true), 0.0001):
			same_after_visit = false
	ok(same_after_visit, "visit wobble is deterministic too", "")

	var tavern_a := Tavern.Tavern.new(_archetypes(), CrewGen, 9)
	var tavern_b := Tavern.Tavern.new(_archetypes(), CrewGen, 9)
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 2024
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 2024
	var pool_a: Array = tavern_a.crew_for_hire(_port_haven(), 300, 5, rng_a)
	var pool_b: Array = tavern_b.crew_for_hire(_port_haven(), 300, 5, rng_b)
	ok(pool_a.size() == 5, "the haven tavern hires five hands", "%d" % pool_a.size())
	ok(var_to_str(pool_a) == var_to_str(pool_b), "the same seed gives the same crew pool",
		"%d members compared" % pool_a.size())

	var gov_a := Governor.Governor.new(_navy_tiers(), 4242)
	var gov_b := Governor.Governor.new(_navy_tiers(), 4242)
	var player_a := _player(5000.0, 20)
	var player_b := _player(5000.0, 20)
	player_a["wanted"] = 50.0
	player_b["wanted"] = 50.0
	var bribe_a: Dictionary = gov_a.bribe(player_a, 50.0)
	var bribe_b: Dictionary = gov_b.bribe(player_b, 50.0)
	ok(approx(float(bribe_a["cut"]), float(bribe_b["cut"]), 0.0001),
		"the same seed gives the same bribe cut", "%.2f" % float(bribe_a["cut"]))