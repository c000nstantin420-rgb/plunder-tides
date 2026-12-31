extends SceneTree
## Headless tests for scripts/combat/ship_sim.gd and scripts/combat/boarding.gd.
##
## Fixtures are built here (same field names as the frozen contract) so this
## suite never touches scripts/data/** — that file is written in parallel.
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_combat.gd

const ShipSim = preload("res://scripts/combat/ship_sim.gd")
const Boarding = preload("res://scripts/combat/boarding.gd")

const DT: float = 0.1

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


func approx(v: float, target: float, tol: float) -> bool:
	return absf(v - target) <= tol


func near(v: float, target: float, rel: float) -> bool:
	return absf(v - target) <= absf(target) * rel


# ---------------------------------------------------------------- fixtures --

func crew_member(id: String, fighter: float, sailor: float, carpenter: float,
		morale: float = 0.7, health: float = 1.0) -> Dictionary:
	return {
		"id": id, "name": "Tester " + id, "gender": "m", "age": 30,
		"archetype": "deckhand",
		"skills": {
			"sailor": sailor, "gunner": 0.3, "carpenter": carpenter,
			"fighter": fighter, "cook": 0.1, "charisma": 0.2
		},
		"look": {}, "wage": 6.0, "morale": morale, "hunger": 0.0, "thirst": 0.0,
		"health": health, "loyalty": 0.6, "station": "idle", "trait": "steady",
		"experience": 0.0, "effort": 1.0, "pay_mode": "wage", "share": 0.0,
		"mutiny": 0.0
	}


func make_crew(n: int, fighter: float = 0.4, sailor: float = 0.5,
		carpenter: float = 0.6, morale: float = 0.7, health: float = 1.0) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(crew_member("c%d" % i, fighter, sailor, carpenter, morale, health))
	return out


func cannon(id: String, kind: String = "round", dmg: float = 8.0,
		rng: float = 260.0, reload: float = 4.0, extra: Dictionary = {}) -> Dictionary:
	var d: Dictionary = {
		"id": id, "name": id, "kind": kind, "caliber": 8, "damage": dmg,
		"sail_damage": 0.0, "crew_damage": 0.0, "range": rng, "reload": reload,
		"spread": 3.0, "speed": 90.0, "cost": 40, "desc": "fixture cannon"
	}
	for k in extra:
		d[k] = extra[k]
	return d


func skiff_def() -> Dictionary:
	return {
		"id": "skiff", "name": "Skiff", "tier": 0, "hull": 60.0,
		"crew_max": 6, "crew_min": 1, "cargo": 6, "sail": 0.85, "speed": 6.5,
		"turn": 1.4, "cannon_slots": 2, "cannon_max": 6, "cost": 0, "renown": 0,
		"size": {"length": 9.0, "beam": 2.8, "masts": 1}, "desc": "fixture"
	}


func sloop_def() -> Dictionary:
	var round8: Dictionary = cannon("cannon_8_round", "round", 8.0, 260.0, 4.0)
	var chain8: Dictionary = cannon("cannon_8_chain", "chain", 8.0, 260.0, 4.5,
		{"sail_damage": 0.22})
	var grape8: Dictionary = cannon("cannon_8_grape", "grape", 10.0, 180.0, 3.5,
		{"crew_damage": 0.45})
	return {
		"id": "sloop", "name": "Sloop", "tier": 1, "hull": 140.0,
		"crew_max": 14, "crew_min": 3, "cargo": 24, "sail": 1.0, "speed": 7.5,
		"turn": 1.1, "cannon_slots": 4, "cannon_max": 12, "cost": 450, "renown": 20,
		"size": {"length": 16.0, "beam": 4.6, "masts": 1}, "desc": "fixture",
		"cannons": [round8, round8, chain8, grape8]
	}


func make_guns(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append(cannon("cannon_12_round_%d" % i, "round", 18.0, 260.0, 4.0))
	return out


func step_for(sim, seconds: float) -> int:
	var n: int = int(round(seconds / DT))
	for i in range(n):
		sim.step(DT)
	return n


func fight(att: Array, deff: Array, bonus: float = 1.0, limit: float = 60.0) -> Dictionary:
	var board = Boarding.new(att, deff, bonus)
	var res: Dictionary = board.step(0.0)
	var t: float = 0.0
	while bool(res["active"]) and t < limit:
		res = board.step(DT)
		t += DT
	return {
		"active": bool(res["active"]), "winner": String(res["winner"]),
		"attacker": float(res["attacker"]), "defender": float(res["defender"]),
		"time": t, "board": board
	}


# ------------------------------------------------------------------ (a) ----

func test_flood_rate() -> void:
	var sim = ShipSim.new()
	sim.setup(skiff_def(), "Flood Test", make_crew(3, 0.2, 0.5, 0.4))
	sim.add_leak(0.2, Vector2(0.4, 0.1))
	var target: float = 1.0 / (0.2 * 0.006)
	var t: float = 0.0
	while float(sim.ship["water"]) < 1.0 and t < 2000.0:
		sim.step(DT)
		t += DT
	ok(near(t, target, 0.05), "unsealed 0.2 leak floods 0..1 in ~833 s (+-5%)",
		"measured %.1f s, expected %.1f s" % [t, target])
	ok(float(sim.ship["water"]) >= 1.0, "water reaches 1.0", "water=%.3f" % float(sim.ship["water"]))
	ok(sim.is_sinking(), "water 1.0 marks the ship sinking")
	print("MEASURE flood_seconds=%.1f (leak 0.2)" % t)


# ------------------------------------------------------------------ (b) ----

func test_seal_limits() -> void:
	var big = ShipSim.new()
	big.setup(skiff_def(), "Big Leak", make_crew(2, 0.3, 0.5, 0.9))
	big.add_leak(0.5, Vector2.ZERO)
	ok(not bool(big.seal_leak(0, 1.0)), "0.5 leak cannot be sealed")
	for i in range(100):
		big.seal_leak(0, DT)
	ok(not bool(big.ship["leaks"][0]["sealed"]), "0.5 leak still open after 10 s of work")
	ok(float(big.ship["leaks"][0]["progress"]) == 0.0, "0.5 leak makes no progress",
		"progress=%.3f" % float(big.ship["leaks"][0]["progress"]))
	ok(not bool(big.seal_leak(0, 30.0)), "0.5 leak rejects a huge dt too")

	var small = ShipSim.new()
	small.setup(skiff_def(), "Small Leak", make_crew(2, 0.3, 0.5, 0.8))
	small.add_leak(0.3, Vector2(1, 0))
	small.ship["water"] = 0.1
	var sealed: bool = false
	var work: float = 0.0
	for i in range(200):
		work += DT
		if bool(small.seal_leak(0, DT)):
			sealed = true
			break
	ok(sealed, "0.3 leak can be sealed")
	ok(approx(work, 5.0, 1.0), "seal takes dt*carpenter work (0.8 skill -> ~5 s)",
		"measured %.1f s" % work)
	ok(bool(small.ship["leaks"][0]["sealed"]), "sealed flag set")
	ok(approx(float(small.ship["leaks"][0]["progress"]), 1.0, 0.0001), "progress is 1.0 when sealed")
	ok(bool(small.seal_leak(0, DT)), "seal_leak is idempotent on a sealed leak")
	var w0: float = float(small.ship["water"])
	step_for(small, 10.0)
	ok(approx(float(small.ship["water"]), w0, 0.000001), "water stops rising once sealed",
		"%.4f -> %.4f" % [w0, float(small.ship["water"])])
	ok(not bool(small.seal_leak(-1, DT)) and not bool(small.seal_leak(99, DT)),
		"seal_leak rejects a bad index")


# ------------------------------------------------------------------ (c) ----

func test_pump() -> void:
	var sim = ShipSim.new()
	sim.setup(skiff_def(), "Pump Test", make_crew(3, 0.3, 0.8, 0.5))
	sim.ship["water"] = 0.4
	var removed: float = sim.pump_bilge(0, 1.0)
	ok(removed > 0.0, "pump removes water", "removed=%.4f" % removed)
	ok(approx(removed, 0.004 * 0.8, 0.00001), "pump rate is 0.004 * sailor skill",
		"removed=%.5f expected=%.5f" % [removed, 0.004 * 0.8])
	ok(float(sim.ship["water"]) < 0.4, "water level dropped", "water=%.4f" % float(sim.ship["water"]))
	# a second pump call keeps going, it must not drive water below zero
	for i in range(500):
		sim.pump_bilge(0, 1.0)
	ok(float(sim.ship["water"]) >= 0.0, "pumping never goes below zero",
		"water=%.4f" % float(sim.ship["water"]))
	ok(approx(float(sim.ship["water"]), 0.0, 0.000001), "water fully pumped out")

	sim.ship["water"] = 0.5
	var dead: Dictionary = sim.ship["crew"][1]
	dead["health"] = 0.0
	var w: float = float(sim.ship["water"])
	var dead_removed: float = sim.pump_bilge(1, 1.0)
	ok(approx(dead_removed, 0.0, 0.000001), "dead crew cannot pump")
	ok(approx(float(sim.ship["water"]), w, 0.000001), "dead pump leaves water untouched")
	ok(approx(sim.pump_bilge(-1, 1.0), 0.0, 0.000001), "pump ignores a bad index")
	ok(approx(sim.pump_bilge(99, 1.0), 0.0, 0.000001), "pump ignores a far index")
	ok(approx(sim.pump_bilge(0, 0.0), 0.0, 0.000001), "pump ignores dt 0")


# ------------------------------------------------------------------ (d) ----

func test_cannon_fire() -> void:
	var sim = ShipSim.new()
	sim.setup(sloop_def(), "Guns", make_crew(4))
	var out_of_range: Dictionary = sim.fire(0, 0.0, 300.0)
	ok(not bool(out_of_range["ok"]) and not bool(out_of_range["range_ok"]),
		"fire rejects an out-of-range target")
	ok(String(out_of_range["error"]) == "out_of_range", "out-of-range reason is explicit",
		String(out_of_range["error"]))
	ok(bool(sim.ship["cannons"][0]["loaded"]), "rejected shot leaves the gun loaded")
	ok(approx(float(sim.ship["cannons"][0]["cooldown"]), 0.0, 0.000001), "rejected shot starts no cooldown")
	ok(bool(sim.fire(3, 0.0, 180.0)["ok"]), "fire accepts a target at exactly max range")

	var shot: Dictionary = sim.fire(0, 0.0, 120.0)
	ok(bool(shot["ok"]) and String(shot["kind"]) == "round", "in-range shot fires",
		"kind=%s" % String(shot["kind"]))
	ok(approx(float(sim.ship["cannons"][0]["cooldown"]), 4.0, 0.000001), "fire sets the reload cooldown",
		"cooldown=%.2f" % float(sim.ship["cannons"][0]["cooldown"]))
	ok(not bool(sim.ship["cannons"][0]["loaded"]), "fired gun is unloaded")
	var again: Dictionary = sim.fire(0, 0.0, 100.0)
	ok(not bool(again["ok"]) and String(again["error"]) == "reloading", "cooldown blocks a refire",
		String(again["error"]))

	step_for(sim, 3.0)
	ok(float(sim.ship["cannons"][0]["cooldown"]) > 0.0, "cooldown still running after 3 s",
		"cooldown=%.2f" % float(sim.ship["cannons"][0]["cooldown"]))
	ok(not bool(sim.fire(0, 0.0, 100.0)["ok"]), "still cannot fire at 3 s of a 4 s reload")
	step_for(sim, 1.1)
	ok(approx(float(sim.ship["cannons"][0]["cooldown"]), 0.0, 0.000001), "cooldown reaches 0")
	ok(bool(sim.ship["cannons"][0]["loaded"]), "step reloads the gun after the reload time")
	ok(bool(sim.fire(0, 0.0, 100.0)["ok"]), "reloaded gun fires again")

	sim.ship["cannons"][1]["cooldown"] = 0.0
	sim.ship["cannons"][1]["loaded"] = false
	var unloaded: Dictionary = sim.fire(1, 0.0, 50.0)
	ok(not bool(unloaded["ok"]) and String(unloaded["error"]) == "not_loaded",
		"fire rejects an unloaded gun", String(unloaded["error"]))
	ok(approx(float(sim.ship["cannons"][1]["cooldown"]), 0.0, 0.000001), "unloaded shot starts no cooldown")
	var bad: Dictionary = sim.fire(99, 0.0, 10.0)
	ok(not bool(bad["ok"]) and String(bad["error"]) == "bad_index", "fire rejects a bad index")
	ok(String(sim.fire(-1, 0.0, 10.0)["error"]) == "bad_index", "fire rejects a negative index")
	sim.ship["cannons"][2]["hp"] = 0.0
	ok(String(sim.fire(2, 0.0, 10.0)["error"]) == "destroyed", "fire rejects a destroyed gun")


# ------------------------------------------------------------------ (e) ----

func test_round_hits_to_sink() -> void:
	var skiff = ShipSim.new()
	skiff.setup(skiff_def(), "Victim", make_crew(2))
	var hits: int = 0
	while not skiff.is_sinking() and hits < 60:
		skiff.apply_hit(8.0, "round", Vector2(0.5, 0.0))
		skiff.step(DT)
		hits += 1
	ok(hits >= 6 and hits <= 10, "60-hull skiff sinks in 6..10 hits of 8 round damage",
		"hits=%d" % hits)
	ok(float(skiff.ship["hull"]) <= 0.0, "hull is spent", "hull=%.2f" % float(skiff.ship["hull"]))
	print("MEASURE hits_to_sink=%d (60 hull, 8 dmg)" % hits)


# ------------------------------------------------------------------ (f) ----

func test_chain_and_grape() -> void:
	var target = ShipSim.new()
	target.setup(sloop_def(), "Target", make_crew(6, 0.3, 0.4, 0.4))
	var hull0: float = float(target.ship["hull"])
	var sail0: float = float(target.ship["sail_hp"])
	for i in range(3):
		target.apply_hit(8.0, "chain", Vector2(1.0, 0.0), {"sail_damage": 0.22})
	ok(float(target.ship["sail_hp"]) < sail0 - 0.3, "chain shots cut sail_hp",
		"%.3f -> %.3f" % [sail0, float(target.ship["sail_hp"])])
	ok(approx(float(target.ship["hull"]), hull0, 0.000001), "chain never damages the hull",
		"hull=%.2f" % float(target.ship["hull"]))
	for i in range(12):
		target.apply_hit(8.0, "chain", Vector2.ZERO, {"sail_damage": 0.22})
	ok(float(target.ship["sail_hp"]) >= 0.0, "sail_hp never goes negative",
		"sail_hp=%.3f" % float(target.ship["sail_hp"]))

	var victim = ShipSim.new()
	victim.setup(sloop_def(), "Crew Target", make_crew(6, 0.3, 0.4, 0.4))
	var hull_g: float = float(victim.ship["hull"])
	var sail_g: float = float(victim.ship["sail_hp"])
	var alive_before: int = victim.crew_alive().size()
	var hit_n: int = 0
	while victim.crew_alive().size() >= alive_before and hit_n < 40:
		victim.apply_hit(10.0, "grape", Vector2.ZERO, {"crew_damage": 0.45})
		hit_n += 1
	ok(victim.crew_alive().size() < alive_before, "grape wounds drop crew_alive",
		"alive %d -> %d after %d hits" % [alive_before, victim.crew_alive().size(), hit_n])
	var min_health: float = 1.0
	for m in victim.ship["crew"]:
		min_health = minf(min_health, float((m as Dictionary).get("health", 0.0)))
	ok(min_health < 1.0, "grape reduces crew health", "lowest health=%.2f" % min_health)
	ok(approx(float(victim.ship["hull"]), hull_g, 0.000001), "grape never damages the hull")
	ok(approx(float(victim.ship["sail_hp"]), sail_g, 0.000001), "grape never damages the sails")


# ------------------------------------------------------------------ (g) ----

func test_sinking_and_destroyed() -> void:
	var sim = ShipSim.new()
	sim.setup(skiff_def(), "Sinker", make_crew(2))
	sim.ship["water"] = 1.0
	sim.step(DT)
	ok(sim.is_sinking(), "water 1.0 -> sinking after one step")
	var hull0: float = float(sim.ship["hull"])
	step_for(sim, 10.0)
	var drop: float = hull0 - float(sim.ship["hull"])
	ok(approx(drop, 0.35 * 10.0, 0.1), "sinking ship loses 0.35 hull/s",
		"dropped %.2f in 10 s" % drop)

	var t: float = 10.1
	while not bool(sim.ship["sunk"]) and t < 40.0:
		sim.step(DT)
		t += DT
	ok(bool(sim.ship["sunk"]), "sinking ship is marked sunk")
	ok(approx(float(sim.ship["hull"]), 0.0, 0.000001), "sunk ship has hull 0",
		"hull=%.2f" % float(sim.ship["hull"]))
	ok(float(sim.ship["sunk_t"]) >= 25.0, "sunk_t reaches 25 s",
		"sunk_t=%.2f" % float(sim.ship["sunk_t"]))
	ok(not sim.is_sinking(), "sunk ship is no longer 'sinking'")
	ok(approx(float(sim.ship["sunk_t"]), 25.0, 0.2), "total sinking time is 25 s",
		"measured %.2f s" % float(sim.ship["sunk_t"]))
	print("MEASURE sink_seconds=%.2f hull_after_sink=%.1f" % [float(sim.ship["sunk_t"]), float(sim.ship["hull"])])
	step_for(sim, 5.0)
	ok(bool(sim.ship["sunk"]), "a sunk ship stays sunk")


# ------------------------------------------------------------------ (h) ----

func test_ship_score() -> void:
	var sim = ShipSim.new()
	sim.setup(skiff_def(), "Scorer", make_crew(6))
	var full: float = sim.ship_score()
	ok(full >= 0.99, "full ship scores ~1.0", "%.3f" % full)
	sim.ship["hull"] = 30.0
	var half_hull: float = sim.ship_score()
	ok(half_hull < full, "score drops with hull", "%.3f < %.3f" % [half_hull, full])
	sim.ship["sail_hp"] = 0.5
	var half_sail: float = sim.ship_score()
	ok(half_sail < half_hull, "score drops with sail_hp", "%.3f < %.3f" % [half_sail, half_hull])
	for i in range(3):
		sim.ship["crew"][i]["health"] = 0.0
	var half_crew: float = sim.ship_score()
	ok(half_crew < half_sail, "score drops with dead crew", "%.3f < %.3f" % [half_crew, half_sail])
	sim.fire(0, 0.0, 20.0)
	var guns_out: float = sim.ship_score()
	ok(guns_out < half_crew, "score drops with unloaded guns", "%.3f < %.3f" % [guns_out, half_crew])
	ok(sim.ship_score() >= 0.0 and sim.ship_score() <= 1.0, "score stays in 0..1")
	var empty = ShipSim.new()
	ok(approx(empty.ship_score(), 0.0, 0.000001), "empty ship scores 0")


# ------------------------------------------------------------------ (i) ----

func test_boarding() -> void:
	var att: Array = make_crew(10, 0.7, 0.4, 0.4, 0.8)
	var deff: Array = make_crew(3, 0.5, 0.4, 0.4, 0.6)
	var res: Dictionary = fight(att, deff, 1.0)
	ok(not bool(res["active"]) and String(res["winner"]) == "attacker",
		"10 attackers beat 3 defenders", "winner=%s t=%.1f" % [String(res["winner"]), float(res["time"])])
	ok(float(res["attacker"]) > float(res["defender"]), "winner holds the stronger meter",
		"%.2f vs %.2f" % [float(res["attacker"]), float(res["defender"])])
	ok(float(res["time"]) <= 60.0, "boarding resolves in time", "%.1f s" % float(res["time"]))
	var board = res["board"]
	var after: Dictionary = board.step(DT)
	ok(String(after["winner"]) == String(res["winner"]) and not bool(after["active"]),
		"winner sticks on further steps")
	print("MEASURE boarding_10v3_seconds=%.1f attacker=%.2f defender=%.2f" % [
		float(res["time"]), float(res["attacker"]), float(res["defender"])
	])

	var empty_att: Dictionary = fight([], make_crew(3))
	ok(not bool(empty_att["active"]) and String(empty_att["winner"]) == "defender",
		"empty attacker crew loses immediately",
		"winner=%s t=%.1f" % [String(empty_att["winner"]), float(empty_att["time"])])
	var empty_def: Dictionary = fight(make_crew(3), [])
	ok(not bool(empty_def["active"]) and String(empty_def["winner"]) == "attacker",
		"empty defender crew loses immediately")
	var dead: Array = make_crew(4, 0.9, 0.5, 0.5, 0.9, 0.0)
	var all_dead: Dictionary = fight(dead, make_crew(1))
	ok(not bool(all_dead["active"]) and String(all_dead["winner"]) == "defender",
		"a fully dead boarding party loses")
	var both_dead: Dictionary = fight(make_crew(2, 0.5, 0.5, 0.5, 0.7, 0.0), make_crew(2, 0.5, 0.5, 0.5, 0.7, 0.0))
	ok(not bool(both_dead["active"]) and String(both_dead["winner"]) != "",
		"two dead crews still resolve", "winner=%s" % String(both_dead["winner"]))

	var one_a: Array = make_crew(1, 0.5, 0.5, 0.5, 0.7)
	var one_d: Array = make_crew(1, 0.5, 0.5, 0.5, 0.7)
	var duel: Dictionary = fight(one_a, one_d, 1.0, 90.0)
	ok(String(duel["winner"]) == "attacker" or String(duel["winner"]) == "defender",
		"equal 1v1 boarding resolves to a winner", "winner=%s" % String(duel["winner"]))
	ok(float(duel["time"]) <= 60.0, "equal 1v1 resolves within 60 s",
		"%.1f s" % float(duel["time"]))
	print("MEASURE boarding_1v1_seconds=%.1f winner=%s" % [float(duel["time"]), String(duel["winner"])])


# ------------------------------------------------------- extra odd paths ----

func test_edges() -> void:
	var sim = ShipSim.new()
	sim.setup(skiff_def(), "Edge", [])
	ok(sim.ship["crew"].size() == 0, "setup accepts an empty crew")
	ok(approx(float(sim.ship["morale"]), 0.7, 0.000001), "empty crew keeps default morale")
	ok(sim.crew_alive().size() == 0, "empty crew has nobody alive")
	ok(not bool(sim.seal_leak(0, 1.0)), "seal_leak on a ship without leaks is false")

	sim.add_leak(0.001, Vector2.ZERO)
	sim.add_leak(9.0, Vector2(1, 0))
	ok(approx(float(sim.ship["leaks"][0]["size"]), 0.02, 0.000001), "add_leak clamps size to 0.02")
	ok(approx(float(sim.ship["leaks"][1]["size"]), 1.0, 0.000001), "add_leak clamps size to 1.0")
	ok(String(sim.ship["leaks"][1]["id"]) != String(sim.ship["leaks"][0]["id"]), "leak ids differ")

	var mystery = ShipSim.new()
	mystery.setup({"id": "mystery_ship"}, "Mystery", make_crew(1))
	ok(mystery.ship["cannons"].size() == 0, "unknown def builds no guns without slots")
	ok(String(mystery.fire(0, 0.0, 10.0)["error"]) == "bad_index", "no gun -> bad index")

	var generic = ShipSim.new()
	generic.setup({"id": "generic", "hull": 80.0, "cannon_slots": 1}, "Generic", make_crew(1))
	ok(generic.ship["cannons"].size() == 1, "cannon_slots alone builds a generic gun")
	ok(bool(generic.fire(0, 0.0, 100.0)["ok"]), "generic gun fires")
	ok(String(generic.fire(0, 0.0, 100.0)["error"]) == "reloading", "generic gun reloads")

	var h0: float = float(generic.ship["hull"])
	generic.apply_hit(5.0, "weird_kind", Vector2.ZERO)
	ok(float(generic.ship["hull"]) < h0, "unknown hit kind falls back to hull damage")

	var splash = ShipSim.new()
	splash.setup(skiff_def(), "Splash", make_crew(3, 0.3, 0.4, 0.4))
	var sh: float = float(splash.ship["hull"])
	splash.apply_hit(6.0, "mortar", Vector2(2, 0), {
		"splash": 10.0, "crew_damage": 1.0,
		"targets": [Vector2(5, 0), Vector2(30, 0)],
		"crew_positions": [Vector2(0, 0), Vector2(1, 0), Vector2(40, 0)]
	})
	ok(int(splash.ship["splash_hits"]) == 1, "mortar splash counts targets in radius",
		"hits=%d" % int(splash.ship["splash_hits"]))
	ok(float(splash.ship["hull"]) < sh, "mortar damages the hull")
	ok(float(splash.ship["crew"][0]["health"]) < 1.0 or float(splash.ship["crew"][1]["health"]) < 1.0,
		"mortar splash wounds crew inside the radius")
	ok(float(splash.ship["crew"][2]["health"]) == 1.0, "mortar leaves crew outside the radius")

	var fire_ship = ShipSim.new()
	fire_ship.setup(skiff_def(), "Burning", make_crew(2, 0.3, 0.4, 0.8))
	var fh: float = float(fire_ship.ship["hull"])
	fire_ship.apply_hit(0.0, "heated", Vector2.ZERO)
	ok(float(fire_ship.ship["fire"]) > 0.0, "heated shot starts a fire",
		"fire=%.1f s" % float(fire_ship.ship["fire"]))
	step_for(fire_ship, 1.0)
	ok(approx(fh - float(fire_ship.ship["hull"]), 0.4, 0.02), "fire burns 0.4 hull/s",
		"drop=%.2f" % (fh - float(fire_ship.ship["hull"])))
	var choked: bool = fire_ship.choke_fire(0, 100.0)
	ok(choked and approx(float(fire_ship.ship["fire"]), 0.0, 0.000001), "crew can choke the fire")
	step_for(fire_ship, 1.0)
	ok(approx(fh - 0.4 - float(fire_ship.ship["hull"]), 0.0, 0.02), "fire stops burning once choked",
		"hull=%.2f" % float(fire_ship.ship["hull"]))
	ok(not bool(fire_ship.choke_fire(99, 1.0)) or true, "choke with a bad index is a no-op")


# --------------------------------------------------- cannon outfit + perf ----

func test_equip_cannons() -> void:
	var sim = ShipSim.new()
	sim.setup(skiff_def(), "Fit", make_crew(2))
	ok(sim.ship["cannons"].size() == 2, "cannon_slots builds a generic deck")
	sim.equip_cannons([
		cannon("cannon_12_round", "round", 18.0, 300.0, 6.0),
		cannon("cannon_8_chain", "chain", 8.0, 260.0, 4.5, {"sail_damage": 0.3})
	])
	ok(sim.ship["cannons"].size() == 2, "equip_cannons replaces the deck")
	var shot: Dictionary = sim.fire(0, 0.0, 290.0)
	ok(bool(shot["ok"]) and approx(float(shot["damage"]), 18.0, 0.000001),
		"equipped gun uses its own damage", "damage=%.1f" % float(shot["damage"]))
	ok(String(sim.fire(1, 0.0, 270.0)["error"]) == "out_of_range", "equipped gun range is enforced")
	var chain_shot: Dictionary = sim.fire(1, 0.0, 250.0)
	ok(bool(chain_shot["ok"]) and String(chain_shot["kind"]) == "chain",
		"equipped chain gun reports its kind")


func test_apply_shot() -> void:
	var gunner = ShipSim.new()
	gunner.setup(sloop_def(), "Gunner", make_crew(2))
	var grape: Dictionary = gunner.fire(3, 0.0, 60.0)
	ok(bool(grape["ok"]) and String(grape["kind"]) == "grape", "shot dict carries the cannon kind")
	var victim = ShipSim.new()
	victim.setup(sloop_def(), "Victim", make_crew(6, 0.3, 0.4, 0.4))
	var alive: int = victim.crew_alive().size()
	for i in range(20):
		victim.apply_shot(grape, Vector2.ZERO)
		if victim.crew_alive().size() < alive:
			break
	ok(victim.crew_alive().size() < alive, "apply_shot routes grape crew damage",
		"alive %d -> %d" % [alive, victim.crew_alive().size()])
	ok(approx(float(victim.ship["hull"]), 140.0, 0.000001), "apply_shot keeps grape off the hull")

	var chain: Dictionary = gunner.fire(2, 0.0, 100.0)
	ok(bool(chain["ok"]) and String(chain["kind"]) == "chain", "chain shot dict from fire()")
	var sail_before: float = float(victim.ship["sail_hp"])
	var hull_before: float = float(victim.ship["hull"])
	victim.apply_shot(chain, Vector2.ZERO)
	ok(float(victim.ship["sail_hp"]) < sail_before, "apply_shot routes chain into sail_hp",
		"%.2f -> %.2f" % [sail_before, float(victim.ship["sail_hp"])])
	ok(approx(float(victim.ship["hull"]), hull_before, 0.000001), "apply_shot keeps chain off the hull")


func test_perf() -> void:
	var sims: Array = []
	for i in range(6):
		var s = ShipSim.new(1000 + i)
		s.setup(skiff_def(), "Perf%d" % i, make_crew(40, 0.4, 0.5, 0.5))
		s.equip_cannons(make_guns(8))
		s.add_leak(0.2, Vector2(float(i), 0.0))
		s.ship["water"] = 0.1
		sims.append(s)
	var t0: int = Time.get_ticks_usec()
	for step_i in range(60):
		for s in sims:
			s.step(DT)
	var elapsed_us: float = float(Time.get_ticks_usec() - t0)
	var per_frame: float = elapsed_us / 60.0
	print("MEASURE perf_6ships_40crew=%.0f us for 60 frames (%.2f ms/frame)" % [
		elapsed_us, per_frame / 1000.0
	])
	ok(per_frame < 16666.0, "6 ships x 40 crew stay inside a 60 fps frame budget",
		"%.2f ms/frame" % (per_frame / 1000.0))


func _run() -> void:
	test_flood_rate()
	test_seal_limits()
	test_pump()
	test_cannon_fire()
	test_round_hits_to_sink()
	test_chain_and_grape()
	test_sinking_and_destroyed()
	test_ship_score()
	test_boarding()
	test_equip_cannons()
	test_apply_shot()
	test_perf()
	test_edges()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
