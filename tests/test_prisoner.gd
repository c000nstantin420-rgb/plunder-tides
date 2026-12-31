extends SceneTree
## Headless acceptance tests for scripts/crew/prisoner.gd
##
## Ransom / impress / maroon / slave price / capacity / excess / take / apply_ransom
## plus the edge cases from the wave-5 contract section A.

const Prisoner = preload("res://scripts/crew/prisoner.gd")
const CrewGen = preload("res://scripts/crew/crew_gen.gd")

const ARCHETYPES := [
	"deckhand", "gunner", "navigator", "carpenter", "cook", "surgeon",
	"bosun", "pilot", "fighter", "quartermaster", "stowaway", "foreman"
]
const RANSON_MIN := 20.0
const RANSON_MAX := 600.0

var passes: int = 0
var fails: int = 0

func _initialize() -> void:
	call_deferred("_run")

func ok(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL %s %s" % [label, detail])

func near(a: float, b: float) -> bool:
	return absf(a - b) < 0.0001

## A crew member in the contract schema, made before the prisoner wave: no
## `prisoner` and no `ransom` key.
func _member(archetype: String = "gunner") -> Dictionary:
	return {
		"id": "c_0001",
		"name": "Anne Bonny",
		"gender": "f",
		"age": 30,
		"archetype": archetype,
		"skills": {
			"sailor": 0.3, "gunner": 0.75, "carpenter": 0.2,
			"fighter": 0.4, "cook": 0.1, "charisma": 0.2
		},
		"wage": 14.0,
		"pay_mode": "wage",
		"share": 0.0,
		"effort": 0.9,
		"morale": 0.7,
		"hunger": 0.0,
		"thirst": 0.0,
		"health": 1.0,
		"loyalty": 0.5,
		"station": "guns",
		"trait": "brave",
		"experience": 0.0,
		"mutiny": 0.2
	}

func _crew_of(count: int) -> Array:
	var crew: Array = []
	for i in range(count):
		var member := _member("gunner")
		member["id"] = "c_%04d" % i
		member["name"] = "Sailor %d" % i
		crew.append(member)
	return crew

func _run() -> void:
	var p = Prisoner.new(7)

	# ---------------------------------------------------------------- capacity
	ok(p.capacity(0) == 0, "no cabins hold no prisoners", str(p.capacity(0)))
	ok(p.capacity(1) == 2, "one cabin holds two", str(p.capacity(1)))
	ok(p.capacity(4) == 8, "four cabins hold eight", str(p.capacity(4)))
	ok(p.capacity(-3) == 0, "negative cabins clamp to zero", str(p.capacity(-3)))

	# ------------------------------------------------------- ransom_value band
	var gen = CrewGen.new(5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 991
	var crew: Array = []
	var band_ok := true
	var band_bad := ""
	for arche in ARCHETYPES:
		var made: Dictionary = gen.make(rng, String(arche), {})
		crew.append(made)
		var value: float = p.ransom_value(made)
		if value < RANSON_MIN - 0.0001 or value > RANSON_MAX + 0.0001:
			band_ok = false
			band_bad += "%s=%.2f " % [String(arche), value]
	ok(band_ok, "seeded CrewGen crew ransoms sit in 20..600", band_bad)
	ok(crew.size() == 12, "the fixture crew has one of every archetype", str(crew.size()))

	var gunner: Dictionary = crew[ARCHETYPES.find("gunner")]
	var deckhand: Dictionary = crew[ARCHETYPES.find("deckhand")]
	var gunner_value: float = p.ransom_value(gunner)
	var deckhand_value: float = p.ransom_value(deckhand)
	ok(gunner_value > deckhand_value, "a gunner outranks a deckhand",
		"%.2f vs %.2f" % [gunner_value, deckhand_value])

	# gender is never a term in the price: same body of work, same ransom
	var man := _member("gunner")
	man["gender"] = "m"
	var woman := _member("gunner")
	woman["gender"] = "f"
	ok(str(p.ransom_value(man)) == str(p.ransom_value(woman)), "men and women value alike",
		"%s vs %s" % [str(p.ransom_value(man)), str(p.ransom_value(woman))])

	# experience and health both raise the price
	var vet := _member("gunner")
	vet["experience"] = 1.5
	ok(p.ransom_value(vet) > gunner_value, "experience raises the ransom",
		"%.2f vs %.2f" % [p.ransom_value(vet), gunner_value])

	var hurt := _member("gunner")
	hurt["health"] = 0.35
	ok(p.ransom_value(hurt) < gunner_value, "low health lowers the ransom",
		"%.2f vs %.2f" % [p.ransom_value(hurt), gunner_value])
	var half := _member("gunner")
	half["health"] = 0.5
	ok(p.ransom_value(half) > p.ransom_value(hurt), "a healthier man is worth more",
		"%.2f vs %.2f" % [p.ransom_value(half), p.ransom_value(hurt)])

	# a flagged prisoner is a known quantity and fetches at least 1.5x her base
	var flagged := _member("gunner")
	var base_value: float = p.ransom_value(flagged)
	flagged["prisoner"] = true
	flagged["ransom"] = 0.0
	ok(p.ransom_value(flagged) >= base_value * 1.5 - 0.0001,
		"a prisoner values at least 1.5x the base", "%.2f vs %.2f" % [p.ransom_value(flagged), base_value])

	# dead men fetch nothing, and are never clamped up to the floor
	var dead := _member("gunner")
	dead["health"] = 0.0
	ok(p.ransom_value(dead) == 0.0, "a dead man ransoms for nothing", str(p.ransom_value(dead)))
	var deader := _member("gunner")
	deader["health"] = -0.5
	ok(p.ransom_value(deader) == 0.0, "negative health is dead too", str(p.ransom_value(deader)))

	# missing keys read as the defaults, not as errors
	var bare := _member("gunner")
	bare.erase("archetype")
	bare.erase("experience")
	ok(p.ransom_value(bare) >= RANSON_MIN, "a member without archetype/experience still prices",
		str(p.ransom_value(bare)))
	var no_archetype := _member("gunner")
	no_archetype.erase("archetype")
	no_archetype["experience"] = 0.0
	var unknown_archetype := _member("gunner")
	unknown_archetype["archetype"] = "mudlark"
	ok(str(p.ransom_value(no_archetype)) == str(p.ransom_value(unknown_archetype)),
		"a missing archetype prices like an unknown one",
		"%s vs %s" % [str(p.ransom_value(no_archetype)), str(p.ransom_value(unknown_archetype))])
	var no_exp := _member("gunner")
	no_exp.erase("experience")
	ok(str(p.ransom_value(no_exp)) == str(base_value), "a missing experience prices as 0.0",
		"%s vs %s" % [str(p.ransom_value(no_exp)), str(base_value)])

	# the clamps hold at both ends
	var legend := _member("foreman")
	legend["experience"] = 50.0
	legend["prisoner"] = true
	ok(p.ransom_value(legend) <= RANSON_MAX, "the ransom never exceeds 600", str(p.ransom_value(legend)))
	var nobody := _member("stowaway")
	nobody["health"] = 0.01
	ok(p.ransom_value(nobody) >= RANSON_MIN, "the ransom never falls under 20", str(p.ransom_value(nobody)))

	# ---------------------------------------------------------------- impress
	var held := _member("gunner")
	held["prisoner"] = true
	held["ransom"] = 123.0
	held["mutiny"] = 0.4
	var held_before := str(held)
	var copy: Dictionary = p.impress(held, 0.42)
	ok(str(held) == held_before, "impress leaves the input dict untouched", str(held))
	ok(copy["prisoner"] == false, "the impressed man is no longer a prisoner", str(copy["prisoner"]))
	ok(near(float(copy["loyalty"]), 0.42), "loyalty is the value given", str(copy["loyalty"]))
	ok(String(copy["station"]) == "idle", "the impressed man starts idle", String(copy["station"]))
	ok(near(float(copy["mutiny"]), 0.0), "an impressed man has no mutiny", str(copy["mutiny"]))
	ok(String(copy["name"]) == String(held["name"]), "impress keeps the man's name", String(copy["name"]))
	ok(near(float(copy["health"]), float(held["health"])), "impress keeps health",
		"%s vs %s" % [str(copy["health"]), str(held["health"])])
	var default_copy: Dictionary = p.impress(held)
	ok(near(float(default_copy["loyalty"]), 0.15), "default impress loyalty is 0.15",
		str(default_copy["loyalty"]))
	var deep_check := _member("gunner")
	var deep_copy: Dictionary = p.impress(deep_check, 0.9)
	deep_copy["skills"]["gunner"] = 0.0
	ok(float(deep_check["skills"]["gunner"]) > 0.5, "impress deep-copies the nested skills",
		str(deep_check["skills"]["gunner"]))

	# ----------------------------------------------------------------- maroon
	var castaway := _member("bosun")
	castaway["prisoner"] = true
	var castaway_before := str(castaway)
	var marooned: Dictionary = p.maroon(castaway)
	ok(near(float(marooned["heat"]), 2.0), "marooning costs 2.0 heat", str(marooned["heat"]))
	ok(near(float(marooned["renown"]), 1.0), "marooning costs 1.0 renown", str(marooned["renown"]))
	ok(near(float(marooned["gold"]), 0.0), "marooning pays no gold", str(marooned["gold"]))
	ok(typeof(marooned["text"]) == TYPE_STRING and String(marooned["text"]).length() > 0,
		"marooning returns a text line", str(marooned["text"]))
	ok(str(castaway) == castaway_before, "maroon never touches the member", str(castaway))
	ok(str(p.maroon(castaway)) == str(marooned), "maroon is deterministic", str(p.maroon(castaway)))
	var no_name := {"archetype": "deckhand"}
	var nameless: Dictionary = p.maroon(no_name)
	ok(String(nameless["text"]).length() > 0, "maroon copes with a nameless prisoner", str(nameless["text"]))

	# ------------------------------------------------------------ slave_price
	var slave_normal: float = p.slave_price(_member("gunner"), 0, false)
	var slave_black: float = p.slave_price(_member("gunner"), 0, true)
	ok(slave_black > slave_normal, "a black market pays more than a normal port",
		"%.2f vs %.2f" % [slave_black, slave_normal])

	var sound := _member("gunner")
	sound["injury"] = "none"
	var maimed := _member("gunner")
	maimed["injury"] = "lost_hand"
	var price_sound: float = p.slave_price(sound, 0, false)
	var price_maimed: float = p.slave_price(maimed, 0, false)
	ok(price_maimed < price_sound, "a lost hand lowers the price",
		"%.2f vs %.2f" % [price_maimed, price_sound])

	ok(p.slave_price(dead, 500, true) == 0.0, "a dead man sells for nothing",
		str(p.slave_price(dead, 500, true)))

	var cheap := _member("stowaway")
	cheap["injury"] = "crippled"
	var floor_price: float = p.slave_price(cheap, 0, false)
	ok(floor_price >= 10.0, "a barely valuable body still fetches the floor", str(floor_price))
	ok(near(floor_price, 10.0), "the floor is exactly 10.0 gold", str(floor_price))

	var again_one: float = p.slave_price(_member("gunner"), 200, true)
	var again_two: float = p.slave_price(_member("gunner"), 200, true)
	ok(str(again_one) == str(again_two), "slave price is deterministic", "%s vs %s" % [str(again_one), str(again_two)])

	var no_rep: float = p.slave_price(_member("gunner"), 0, false)
	var big_rep: float = p.slave_price(_member("gunner"), 1500, false)
	ok(big_rep > no_rep, "renown buys a better price", "%.2f vs %.2f" % [big_rep, no_rep])
	var negative_rep: float = p.slave_price(_member("gunner"), -400, false)
	ok(str(negative_rep) == str(no_rep), "negative renown does not cut the price below zero",
		"%.2f vs %.2f" % [negative_rep, no_rep])

	# ----------------------------------------------------------------- excess
	var four := _crew_of(4)
	ok(p.excess(four, 4).size() == 0, "nothing is excess inside the berths", str(p.excess(four, 4).size()))
	var ten := _crew_of(10)
	var spilled: Array = p.excess(ten, 2)
	ok(spilled.size() == 6, "ten men in two cabins spill six", str(spilled.size()))
	var order_ok := true
	for i in range(spilled.size()):
		var member: Dictionary = spilled[i]
		if String(member["id"]) != "c_%04d" % (i + 4):
			order_ok = false
	ok(order_ok, "excess keeps the order of the list", str(p.excess(ten, 2).size()))
	ok(p.excess(ten, -2).size() == 10, "negative cabins spill every prisoner", str(p.excess(ten, -2).size()))
	ok(p.excess([], 2).size() == 0, "an empty list spills nothing", str(p.excess([], 2).size()))

	# ------------------------------------------------------------------- take
	var taken: Dictionary = p.take(ten, 2, _seeded_rng(4))
	ok(taken["kept"].size() == 4, "take fills four berths", str(taken["kept"].size()))
	ok(taken["excess"].size() == 6, "take spills the other six", str(taken["excess"].size()))
	ok(taken["kept"].size() + taken["excess"].size() == ten.size(),
		"take keeps every man somewhere", str(taken["kept"].size() + taken["excess"].size()))
	var expected: float = 0.0
	for entry in taken["kept"]:
		expected += p.ransom_value(entry)
	ok(near(float(taken["ransom_total"]), snappedf(expected, 0.01)),
		"ransom_total is the sum of the kept men", "%.2f vs %.2f" % [float(taken["ransom_total"]), expected])
	var no_berths: Dictionary = p.take(ten, 0, _seeded_rng(4))
	ok(no_berths["kept"].size() == 0, "no cabins means no captives kept", str(no_berths["kept"].size()))
	var empty_take: Dictionary = p.take([], 3, _seeded_rng(4))
	ok(empty_take["kept"].size() == 0 and empty_take["excess"].size() == 0,
		"an empty crew takes nobody", str(empty_take["kept"].size()))
	ok(near(float(empty_take["ransom_total"]), 0.0), "an empty crew has no ransom",
		str(empty_take["ransom_total"]))
	var unfit: Dictionary = p.take(ten, -1, _seeded_rng(4))
	ok(unfit["kept"].size() == 0, "negative cabins take nobody", str(unfit["kept"].size()))

	var never_over := true
	for cabins in range(0, 6):
		var batch: Dictionary = p.take(ten, cabins, _seeded_rng(9))
		if batch["kept"].size() > p.capacity(cabins):
			never_over = false
	ok(never_over, "a ten-man take never exceeds capacity", "cabins 0..5 checked")
	var flagless: Dictionary = p.take(_crew_of(10), 2, _seeded_rng(4))
	ok(flagless["kept"].size() == 4, "take keeps crew with no prisoner flag", str(flagless["kept"].size()))

	var take_a: Dictionary = p.take(ten, 3, _seeded_rng(11))
	var take_b: Dictionary = p.take(ten, 3, _seeded_rng(11))
	ok(str(take_a) == str(take_b), "take is deterministic for the same inputs",
		"%s vs %s" % [str(take_a["ransom_total"]), str(take_b["ransom_total"])])

	# ---------------------------------------------------------- apply_ransom
	var player := {"gold": 100.0}
	var captive := _member("gunner")
	captive["prisoner"] = true
	var quoted: float = p.ransom_value(captive)
	var collected: Dictionary = p.apply_ransom(player, captive)
	ok(near(float(player["gold"]), 100.0 + float(collected["gold"])),
		"ransom gold lands in the purse", "%.2f" % float(player["gold"]))
	ok(near(float(collected["gold"]), quoted), "the demanded ransom is the quoted value",
		"%.2f vs %.2f" % [float(collected["gold"]), quoted])
	ok(captive["prisoner"] == false, "the freed man is no longer a prisoner", str(captive["prisoner"]))
	ok(int(captive["ransom"]) == 0, "the ransom field is cleared", str(captive["ransom"]))
	var after_first := float(player["gold"])
	var twice: Dictionary = p.apply_ransom(player, captive)
	ok(near(float(twice["gold"]), 0.0), "a freed man yields no second ransom", str(twice["gold"]))
	ok(near(float(player["gold"]), after_first), "the purse does not grow on the second pass",
		str(player["gold"]))

	var unheld := _member("gunner")
	var no_flag := {"gold": 5.0}
	var nothing: Dictionary = p.apply_ransom(no_flag, unheld)
	ok(near(float(nothing["gold"]), 0.0), "a man with no prisoner flag yields nothing", str(nothing["gold"]))
	ok(near(float(no_flag["gold"]), 5.0), "the purse is left alone for a free man", str(no_flag["gold"]))

	var agreed := _member("gunner")
	agreed["prisoner"] = true
	agreed["ransom"] = 77.0
	var broke := {"gold": 0.0}
	var settled: Dictionary = p.apply_ransom(broke, agreed)
	ok(near(float(settled["gold"]), 77.0), "an agreed ransom is paid as agreed", str(settled["gold"]))
	ok(typeof(settled["text"]) == TYPE_STRING and String(settled["text"]).length() > 0,
		"apply_ransom returns a text line", str(settled["text"]))
	var fresh := {}
	var created: Dictionary = p.apply_ransom(fresh, _member("gunner"))
	ok(near(float(fresh.get("gold", -1.0)), float(created["gold"])), "a purse without gold is created",
		str(fresh.get("gold", -1.0)))

	var r1 := p.apply_ransom({"gold": 0.0}, _prisoner("gunner"))
	var r2 := p.apply_ransom({"gold": 0.0}, _prisoner("gunner"))
	ok(str(r1) == str(r2), "apply_ransom is deterministic", "%s vs %s" % [str(r1), str(r2)])

	# ------------------------------------------------------------ is_prisoner
	var flag_true := _member()
	flag_true["prisoner"] = true
	var flag_false := _member()
	flag_false["prisoner"] = false
	ok(p.is_prisoner(flag_true) == true, "a true flag reads as a prisoner")
	ok(p.is_prisoner(flag_false) == false, "a false flag reads as free")
	ok(p.is_prisoner(_member()) == false, "a missing flag reads as free")
	var flag_odd := _member()
	flag_odd["prisoner"] = "yes"
	ok(p.is_prisoner(flag_odd) == false, "a non-bool flag reads as free", str(flag_odd["prisoner"]))

	# -------------------------------------------------------- determinism net
	ok(str(p.ransom_value(flag_true)) == str(p.ransom_value(flag_true)), "ransom_value is pure")
	ok(str(Prisoner.new(1).ransom_value(gunner)) == str(Prisoner.new(99).ransom_value(gunner)),
		"the _init seed changes no price", str(p.ransom_value(gunner)))

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

func _prisoner(archetype: String) -> Dictionary:
	var member := _member(archetype)
	member["prisoner"] = true
	return member

func _seeded_rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng
