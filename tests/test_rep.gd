extends SceneTree
## Headless tests for scripts/econ/rep.gd — per-port reputation and the
## renown ladder.
##
## Fixtures are built here (same field names as the frozen port contract:
## "type", "faction", "services") so the suite never touches scripts/data/**
## or scripts/world/**.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_rep.gd

const Rep = preload("res://scripts/econ/rep.gd")

const TITLE_NAMES: Array = ["Deckhand", "Crew", "Gunner", "Captain", "Corsair", "Privateer", "Pirate Lord"]
const TITLE_THRESHOLDS: Array = [0, 20, 80, 250, 700, 1200, 2500]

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


func approx(value: float, target: float, tol: float = 0.0001) -> bool:
	return absf(value - target) <= tol


func _run() -> void:
	_test_reads()
	_test_add()
	_test_price_mult()
	_test_market_closed()
	_test_black_market()
	_test_crew_price()
	_test_perks()
	_test_titles_table()
	_test_title_boundaries()
	_test_delta_plunder()
	_test_determinism()

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------- fixtures --

## A bare player: no "rep" key at all, which is what a fresh save looks like.
func _fresh_player() -> Dictionary:
	return {"id": "player_1", "name": "Tester", "renown": 0}


func _player_with_rep(rep: Dictionary) -> Dictionary:
	return {"id": "player_1", "name": "Tester", "renown": 0, "rep": rep}


## Crown trading port: legal trade, no black market.
func _trading_port() -> Dictionary:
	return {
		"id": "port_1", "name": "Kestrel Bay", "type": "trading", "faction": "crown",
		"services": ["market", "shipyard", "tavern", "governor", "repair"]
	}


## Haven: lawless by type.
func _haven() -> Dictionary:
	return {
		"id": "port_2", "name": "Widow's Cove", "type": "haven", "faction": "pirate",
		"services": ["market", "tavern", "black_market"]
	}


## Haven without the black market service listed: still lawless, no back room
## stock, but the haven rule alone is enough for the contract check.
func _bare_haven() -> Dictionary:
	return {"id": "port_3", "name": "Dry Rock", "type": "haven", "faction": "crown", "services": ["market"]}


## Pirate faction on a trading hull: lawless without the haven type.
func _pirate_trading() -> Dictionary:
	return {"id": "port_4", "name": "Salt Fork", "type": "trading", "faction": "pirate", "services": ["market"]}


# ------------------------------------------------------------------ reads --

func _test_reads() -> void:
	ok(Rep.rep_of(_fresh_player(), "port_1") == 0.0, "rep_of missing rep table is 0.0")
	ok(Rep.rep_of(_fresh_player(), "") == 0.0, "rep_of empty port id on bare player is 0.0")
	ok(Rep.rep_of(_player_with_rep({}), "port_1") == 0.0, "rep_of empty table is 0.0")
	ok(Rep.rep_of(_player_with_rep({"port_9": 55.0}), "port_1") == 0.0, "rep_of unknown port id is 0.0")
	ok(Rep.rep_of(_player_with_rep({"port_1": 42.5}), "port_1") == 42.5, "rep_of returns stored value")

	var above: Dictionary = _player_with_rep({"port_1": 480.0})
	ok(Rep.rep_of(above, "port_1") == 100.0, "rep_of clamps stored value above +100", str(Rep.rep_of(above, "port_1")))
	var below: Dictionary = _player_with_rep({"port_1": -480.0})
	ok(Rep.rep_of(below, "port_1") == -100.0, "rep_of clamps stored value below -100", str(Rep.rep_of(below, "port_1")))
	ok(Rep.rep_of(_player_with_rep({"port_1": 100.0}), "port_1") == 100.0, "rep_of accepts +100 exactly")
	ok(Rep.rep_of(_player_with_rep({"port_1": -100.0}), "port_1") == -100.0, "rep_of accepts -100 exactly")
	ok(Rep.rep_of(_player_with_rep({"port_1": 7}), "port_1") == 7.0, "rep_of reads an int entry as float")

	# A read must never seed the table: a hand-edited save stays as it was.
	var bare: Dictionary = _fresh_player()
	Rep.rep_of(bare, "port_1")
	ok(not bare.has("rep"), "rep_of does not write into the player")
	var junk: Dictionary = _player_with_rep({"port_1": "bright"})
	ok(Rep.rep_of(junk, "port_1") == 0.0, "rep_of treats a non-numeric entry as 0.0")
	var no_dict: Dictionary = {"id": "player_1", "rep": "corrupt"}
	ok(Rep.rep_of(no_dict, "port_1") == 0.0, "rep_of survives a corrupt rep slot")


# -------------------------------------------------------------------- add --

func _test_add() -> void:
	var fresh: Dictionary = _fresh_player()
	var first: float = Rep.add(fresh, "port_1", 12.0)
	ok(first == 12.0, "add returns the new value on a fresh player", str(first))
	ok(fresh.has("rep"), "add creates the rep table")
	ok(Rep.rep_of(fresh, "port_1") == 12.0, "add value is readable back")
	ok(Rep.rep_of(fresh, "port_2") == 0.0, "add only touches the named port")

	var accumulate: Dictionary = _player_with_rep({"port_1": 10.0})
	Rep.add(accumulate, "port_1", -10.0)
	ok(Rep.rep_of(accumulate, "port_1") == 0.0, "add accumulates from the stored value")
	Rep.add(accumulate, "port_1", -5.0)
	Rep.add(accumulate, "port_1", -5.0)
	ok(Rep.rep_of(accumulate, "port_1") == -10.0, "repeated add stacks")

	var high: Dictionary = _fresh_player()
	var high_result: float = Rep.add(high, "port_1", 500.0)
	ok(high_result == 100.0, "add clamps at +100", str(high_result))
	ok(Rep.rep_of(high, "port_1") == 100.0, "add's clamp is what got stored")
	var low: Dictionary = _fresh_player()
	var low_result: float = Rep.add(low, "port_1", -500.0)
	ok(low_result == -100.0, "add clamps at -100", str(low_result))
	var from_top: Dictionary = _player_with_rep({"port_1": 100.0})
	ok(Rep.add(from_top, "port_1", 25.0) == 100.0, "add cannot push past +100")

	var zero: Dictionary = _player_with_rep({"port_1": -34.0})
	ok(Rep.add(zero, "port_1", 0.0) == -34.0, "add of zero leaves the value alone")
	var corrupt: Dictionary = {"id": "player_1", "rep": "corrupt"}
	ok(Rep.add(corrupt, "port_1", 3.0) == 3.0, "add replaces a corrupt rep slot")
	ok(Rep.rep_of(corrupt, "port_1") == 3.0, "replaced table is readable")
	var int_entry: Dictionary = _player_with_rep({"port_1": 4})
	ok(Rep.add(int_entry, "port_1", 6.0) == 10.0, "add works on an int entry")


# ------------------------------------------------------------ price_mult --

func _test_price_mult() -> void:
	ok(Rep.price_mult(0.0) == 1.0, "price_mult is 1.0 at neutral")
	ok(approx(Rep.price_mult(Rep.PRICE_FRIENDLY_AT), 0.90), "price_mult is 0.90 at +60")
	ok(approx(Rep.price_mult(Rep.PRICE_PENALTY_AT), 1.25), "price_mult is 1.25 at -60")
	ok(approx(Rep.price_mult(30.0), 0.95), "price_mult interpolates below neutral")
	ok(approx(Rep.price_mult(-30.0), 1.125), "price_mult interpolates above neutral")
	ok(approx(Rep.price_mult(100.0), 0.90), "price_mult holds 0.90 past +60")
	ok(approx(Rep.price_mult(-100.0), 1.25), "price_mult holds 1.25 past -60")
	ok(approx(Rep.price_mult(9999.0), 0.90), "price_mult saturates at absurd renown")
	ok(approx(Rep.price_mult(-9999.0), 1.25), "price_mult saturates at absurd hatred")
	ok(Rep.price_mult(-60.001) == Rep.PRICE_PENALTY, "price_mult switches cleanly at -60")

	var rising: Array = []
	var rep: float = -100.0
	while rep <= 100.01:
		rising.append(Rep.price_mult(rep))
		rep += 2.5
	var monotonic: bool = true
	var in_range: bool = true
	for i: int in range(1, rising.size()):
		var prev: float = rising[i - 1]
		var here: float = rising[i]
		if here > prev + 0.000001:
			monotonic = false
		if prev < Rep.PRICE_CLAMP_MIN or prev > Rep.PRICE_CLAMP_MAX:
			in_range = false
	if rising[rising.size() - 1] < Rep.PRICE_CLAMP_MIN or rising[rising.size() - 1] > Rep.PRICE_CLAMP_MAX:
		in_range = false
	ok(monotonic, "price_mult never rises with reputation")
	ok(in_range, "price_mult stays inside 0.85..1.30 across the whole range")


# --------------------------------------------------------- market_closed --

func _test_market_closed() -> void:
	ok(Rep.market_closed(-100.0), "market_closed exactly at -100")
	ok(Rep.market_closed(-100.5), "market_closed past -100")
	ok(not Rep.market_closed(-99.999), "market open one thousandth above -100")
	ok(not Rep.market_closed(-60.0), "market open at -60 (only prices change)")
	ok(not Rep.market_closed(0.0), "market open at neutral")
	ok(not Rep.market_closed(100.0), "market open at +100")


# ---------------------------------------------------------- black market --

func _test_black_market() -> void:
	ok(Rep.black_market_open(_trading_port(), 40.0) == false, "black market shut at 40 without a lawless port")
	ok(Rep.black_market_open(_trading_port(), 100.0) == false, "black market stays shut in a crown port at +100")
	ok(Rep.black_market_open(_haven(), 40.0), "black market opens at exactly +40 with the service")
	ok(not Rep.black_market_open(_haven(), 39.999), "black market shut one thousandth below +40")
	ok(Rep.black_market_open(_bare_haven(), 40.0), "haven type alone opens the black market")
	ok(Rep.black_market_open(_pirate_trading(), 40.0), "pirate faction alone opens the black market")
	ok(not Rep.black_market_open(_bare_haven(), 0.0), "no back room at neutral reputation")

	# Wired end to end through add(): plundering merchants until the haven trusts you.
	var player: Dictionary = _fresh_player()
	for i: int in 6:
		Rep.add(player, "port_2", 10.0)
	ok(Rep.black_market_open(_haven(), Rep.rep_of(player, "port_2")), "black market opens after building +60 rep")


# ---------------------------------------------------------- crew prices --

func _test_crew_price() -> void:
	ok(Rep.crew_price_mult(0.0) == 1.0, "crew_price_mult is 1.0 at neutral")
	ok(Rep.crew_price_mult(70.0) == 0.85, "crew_price_mult bottoms at 0.85 from +70")
	ok(Rep.crew_price_mult(100.0) == 0.85, "crew_price_mult clamps at +100")
	ok(Rep.crew_price_mult(5000.0) == 0.85, "crew_price_mult stays 0.85 past the cap")
	ok(Rep.crew_price_mult(-70.0) == 1.15, "crew_price_mult peaks at 1.15 from -70")
	ok(Rep.crew_price_mult(-5000.0) == 1.15, "crew_price_mult stays 1.15 past the floor")
	ok(approx(Rep.crew_price_mult(35.0), 0.925), "crew_price_mult interpolates at +35")
	ok(approx(Rep.crew_price_mult(-35.0), 1.075), "crew_price_mult interpolates at -35")

	var rising: Array = []
	var rep: float = -100.0
	while rep <= 100.01:
		rising.append(Rep.crew_price_mult(rep))
		rep += 2.5
	var monotonic: bool = true
	var in_range: bool = true
	for i: int in range(1, rising.size()):
		var prev: float = rising[i - 1]
		var here: float = rising[i]
		if here > prev + 0.000001:
			monotonic = false
		if prev < 0.85 or prev > 1.15:
			in_range = false
	ok(monotonic, "crew_price_mult never rises with reputation")
	ok(in_range, "crew_price_mult stays inside 0.85..1.15")


# ---------------------------------------------------------------- perks --

func _test_perks() -> void:
	ok(Rep.contraband_bonus(0) == 0.0, "contraband_bonus is 0 at renown 0")
	ok(Rep.contraband_bonus(1199) == 0.0, "contraband_bonus is 0 one short of Privateer")
	ok(Rep.contraband_bonus(1200) == 0.10, "contraband_bonus is +0.10 at Privateer")
	ok(Rep.contraband_bonus(99999) == 0.10, "contraband_bonus stays +0.10 past Privateer")
	ok(Rep.bribe_mult(0) == 1.0, "bribe_mult is 1.0 at renown 0")
	ok(Rep.bribe_mult(699) == 1.0, "bribe_mult is 1.0 one short of Corsair")
	ok(Rep.bribe_mult(700) == 0.75, "bribe_mult is 0.75 at Corsair")
	ok(Rep.bribe_mult(99999) == 0.75, "bribe_mult stays 0.75 past Corsair")
	ok(Rep.bribe_mult(-50) == 1.0, "bribe_mult ignores negative renown")


# --------------------------------------------------------------- titles --

func _test_titles_table() -> void:
	var table: Array = Rep.titles()
	ok(table.size() == TITLE_NAMES.size(), "titles() has seven rungs", str(table.size()))
	var names_ok: bool = true
	var thresholds_ok: bool = true
	for i: int in table.size():
		if String(table[i]["title"]) != String(TITLE_NAMES[i]):
			names_ok = false
		if int(table[i]["renown"]) != int(TITLE_THRESHOLDS[i]):
			thresholds_ok = false
	ok(names_ok, "titles() names are exact and in order")
	ok(thresholds_ok, "titles() thresholds are exact and in order")
	var perks_ok: bool = true
	for entry: Dictionary in table:
		if String(entry["perk"]).strip_edges() == "":
			perks_ok = false
	ok(perks_ok, "every title carries a perk line")

	# titles() hands out copies: the ladder cannot be edited from outside.
	var copy: Array = Rep.titles()
	copy[0]["title"] = "Mutineer"
	ok(String(Rep.titles()[0]["title"]) == "Deckhand", "titles() returns independent copies")


func _test_title_boundaries() -> void:
	var cases: Array = [
		[0, "Deckhand"], [-5, "Deckhand"], [19, "Deckhand"],
		[20, "Crew"], [79, "Crew"],
		[80, "Gunner"], [249, "Gunner"],
		[250, "Captain"], [699, "Captain"],
		[700, "Corsair"], [1199, "Corsair"],
		[1200, "Privateer"], [2499, "Privateer"],
		[2500, "Pirate Lord"], [99999, "Pirate Lord"]
	]
	for entry: Array in cases:
		var renown: int = int(entry[0])
		var expected: String = String(entry[1])
		var got: Dictionary = Rep.title_for(renown)
		ok(String(got["title"]) == expected,
			"title_for(%d) is %s" % [renown, expected],
			"got " + String(got["title"]))

	var at_zero: Dictionary = Rep.title_for(0)
	ok(String(at_zero["next"]) == "Crew" and int(at_zero["next_at"]) == 20, "Deckhand points at Crew at 20")
	ok(int(at_zero["renown"]) == 0, "title_for reports the held threshold")
	ok(String(at_zero["perk"]) != "", "title_for reports a perk line")

	var corsair: Dictionary = Rep.title_for(700)
	ok(String(corsair["next"]) == "Privateer" and int(corsair["next_at"]) == 1200, "Corsair points at Privateer at 1200")
	var privateer: Dictionary = Rep.title_for(1200)
	ok(String(privateer["next"]) == "Pirate Lord" and int(privateer["next_at"]) == 2500, "Privateer points at Pirate Lord at 2500")

	var top: Dictionary = Rep.title_for(2500)
	ok(String(top["next"]) == "", "Pirate Lord has no next title")
	ok(int(top["next_at"]) == -1, "Pirate Lord next_at is -1")
	var huge: Dictionary = Rep.title_for(99999)
	ok(String(huge["title"]) == "Pirate Lord" and String(huge["next"]) == "" and int(huge["next_at"]) == -1,
		"title_for(99999) is Pirate Lord with no next")

	var keys_ok: bool = true
	for key: String in ["title", "renown", "perk", "next", "next_at"]:
		if not at_zero.has(key):
			keys_ok = false
	ok(keys_ok, "title_for always returns the five contract keys")


# --------------------------------------------------------- plunder deltas --

func _test_delta_plunder() -> void:
	ok(Rep.delta_plunder("merchant") == -2.0, "plundering a merchant costs 2 rep")
	ok(Rep.delta_plunder("naval") == -6.0, "plundering a naval hull costs 6 rep")
	ok(Rep.delta_plunder("smuggler") == 1.0, "helping a smuggler earns 1 rep")
	ok(Rep.delta_plunder("") == 0.0, "empty plunder kind costs nothing")
	ok(Rep.delta_plunder("galleon") == 0.0, "unknown plunder kind costs nothing")
	ok(Rep.delta_plunder("Merchant") == 0.0, "plunder kind is matched exactly")

	var player: Dictionary = _fresh_player()
	Rep.add(player, "port_1", Rep.delta_plunder("naval"))
	ok(Rep.rep_of(player, "port_1") == -6.0, "delta_plunder feeds straight into add")


# ---------------------------------------------------------- determinism --

func _test_determinism() -> void:
	var a: Dictionary = _fresh_player()
	var b: Dictionary = _fresh_player()
	Rep.add(a, "port_1", 17.5)
	Rep.add(a, "port_1", -3.0)
	Rep.add(b, "port_1", 17.5)
	Rep.add(b, "port_1", -3.0)
	ok(Rep.rep_of(a, "port_1") == Rep.rep_of(b, "port_1"), "same adds give the same reputation")
	ok(Rep.rep_of(a, "port_1") == Rep.rep_of(a, "port_1"), "rep_of is stable on a repeat read")
	ok(Rep.add(a, "port_1", 0.0) == Rep.add(a, "port_1", 0.0), "add is stable on a repeat call")
	ok(Rep.title_for(1200) == Rep.title_for(1200), "title_for is deterministic")
	ok(Rep.price_mult(-12.5) == Rep.price_mult(-12.5), "price_mult is deterministic")
	ok(Rep.titles() == Rep.titles(), "titles() is deterministic")
