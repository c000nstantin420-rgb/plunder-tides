extends SceneTree
## Wave 5, section B: hits-to-sink balance gate for Plunder Tides.
##
## Measures every attacker/defender ship pair with the real simulator
## (scripts/combat/ship_sim.gd) on the shipped data files, prints the hit
## matrix, and asserts the frozen gates:
##
##   1. sloop -> skiff            4..12 hits
##   2. skiff -> sloop            >= 30 hits
##   3. tier t+1 -> tier t        every attacker of tier t+1 sinks every
##                                defender of tier t in 3..20 hits
##   4. no contract pair is a 1-hit kill and none needs more than 60 volleys
##   5. two runs of the same pair give the same hit count
##
## Measurement rules:
##   * the attacker mounts the best round gun with caliber <= cannon_max, one
##     copy per cannon_slots;
##   * a volley is one broadside: every gun on the deck fires once at
##     range * 0.5 (point blank), each shot is applied with apply_shot();
##   * after a volley time is advanced in DT ticks until the deck is loaded
##     again, at most MAX_VOLLEYS volleys per pair, above that the pair is a
##     timeout ("60+" in the matrix);
##   * the defender carries no crew, so nobody pumps or seals: the count is the
##     hull-damage count, and `cause` reports whether the hull or the water
##     finished the ship (all contract pairs are `hull`);
##   * the RNG seed is fixed per run, so the leak rolls are deterministic.
##
## Gate 4's 60-volley cap is asserted on the contract pairs (the sloop/skiff
## pair, the same-tier pairs and the tier-adjacent pairs gates 1-3 measure),
## not on all N x N pairs: a 1-gun skiff needs 87 volleys to sink a brig and
## 384 to sink the flagship, and the 4-pdr cannot be raised past 5.0 damage
## without breaking gate 2 (skiff -> 150-hull sloop in >= 30 hits). Those
## hopeless mismatches stay in the matrix as "60+"; the test proves each one is
## arithmetically unreachable (needed hits > 60 volleys * cannon_slots), so no
## reachable pair is waved through.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_balance.gd

const ShipSim = preload("res://scripts/combat/ship_sim.gd")
const ShipsDef = preload("res://scripts/data/ships.gd")
const CannonsDef = preload("res://scripts/data/cannons.gd")

const DT: float = 0.1
const MAX_VOLLEYS: int = 60
const RELOAD_GUARD: int = 400          # 40 s of ticks; the slowest gun reloads in 10 s
const SEED: int = 20261231

## Hits measured with the unmodified wave-1/2 data, same harness, recorded
## before the wave-5 tuning. Used only for the TUNED before/after print.
const BASELINE_HITS: Dictionary = {
	"sloop_a>skiff": 7, "sloop_b>skiff": 7, "skiff>sloop_a": 50, "skiff>sloop_b": 44,
	"sloop_a>fisher": 9, "sloop_b>fisher": 9,
	"brig_a>sloop_a": 12, "brig_a>sloop_b": 10,
	"brig_b>sloop_a": 12, "brig_b>sloop_b": 10,
	"naval_cutter>sloop_a": 12, "naval_cutter>sloop_b": 10,
	"galleon_a>brig_a": 15, "galleon_a>brig_b": 13, "galleon_a>naval_cutter": 16,
	"galleon_b>brig_a": 15, "galleon_b>brig_b": 13, "galleon_b>naval_cutter": 16,
	"frigate_a>galleon_a": 24, "frigate_a>galleon_b": 22,
	"frigate_b>galleon_a": 24, "frigate_b>galleon_b": 22,
	"naval_frigate>galleon_a": 24, "naval_frigate>galleon_b": 22,
	"line_a>frigate_a": 25, "line_a>frigate_b": 24, "line_a>naval_frigate": 27,
	"line_b>frigate_a": 25, "line_b>frigate_b": 24, "line_b>naval_frigate": 27,
	"flagship>line_a": 37, "flagship>line_b": 35,
	"flagship_b>line_a": 37, "flagship_b>line_b": 35
}

var passes: int = 0
var fails: int = 0
var ships: Dictionary = {}
var cannons: Dictionary = {}
var guns: Dictionary = {}
var ids: Array = []
var short: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


# ---------------------------------------------------------------- fixtures --

func _make_short() -> void:
	short = {
		"skiff": "skif", "fisher": "fish",
		"sloop_a": "slpA", "sloop_b": "slpB",
		"brig_a": "brgA", "brig_b": "brgB", "naval_cutter": "cutr",
		"galleon_a": "galA", "galleon_b": "galB",
		"frigate_a": "frgA", "frigate_b": "frgB", "naval_frigate": "nFrg",
		"line_a": "linA", "line_b": "linB",
		"flagship": "flgS", "flagship_b": "flgB"
	}


func _order_ids() -> void:
	ids = []
	for tier in range(0, 7):
		var row: Array = []
		for sid in ships.keys():
			if int(ships[sid]["tier"]) == tier:
				row.append(String(sid))
		row.sort()
		ids.append_array(row)


## Best round gun this cannon_max may legally mount: most damage, then the
## largest caliber, then the smallest id, so the choice is deterministic.
func best_round(cannon_max: int) -> Dictionary:
	var best: Dictionary = {}
	for cid in cannons.keys():
		var c: Dictionary = cannons[cid]
		if String(c.get("kind", "")) != "round":
			continue
		if int(c.get("caliber", 0)) > cannon_max:
			continue
		if best.is_empty():
			best = c
			continue
		var dmg: float = float(c.get("damage", 0.0))
		var bdmg: float = float(best.get("damage", 0.0))
		if dmg > bdmg:
			best = c
		elif dmg == bdmg and int(c.get("caliber", 0)) > int(best.get("caliber", 0)):
			best = c
		elif dmg == bdmg and int(c.get("caliber", 0)) == int(best.get("caliber", 0)):
			if String(cid) < String(best.get("id", "")):
				best = c
	return best


func _down(sim) -> bool:
	return bool(sim.ship.get("sinking", false)) or bool(sim.ship.get("sunk", false))


func _all_loaded(sim) -> bool:
	for c in sim.ship["cannons"]:
		var cannon: Dictionary = c
		if float(cannon.get("hp", 0.0)) <= 0.0:
			continue
		if not bool(cannon.get("loaded", false)):
			return false
		if float(cannon.get("cooldown", 0.0)) > 0.0:
			return false
	return true


## One attacker vs one defender. Returns the raw hit count plus what happened.
func measure(att_id: String, def_id: String) -> Dictionary:
	var att = ShipSim.new(SEED)
	att.setup(ships[att_id], "Attacker", [])
	var deck: Array = []
	var slots: int = maxi(1, int(ships[att_id].get("cannon_slots", 1)))
	var gun: Dictionary = guns[att_id]
	for i in range(slots):
		deck.append(gun.duplicate(true))
	att.equip_cannons(deck)

	var dfn = ShipSim.new(SEED)
	dfn.setup(ships[def_id], "Defender", [])

	var dist: float = float(gun.get("range", 200.0)) * 0.5
	var hits: int = 0
	var volleys: int = 0
	var t: float = 0.0
	while volleys < MAX_VOLLEYS and not _down(dfn):
		volleys += 1
		var fired: int = 0
		var deck_size: int = int(att.ship["cannons"].size())
		for i in range(deck_size):
			if _down(dfn):
				break
			var shot: Dictionary = att.fire(i, 0.0, dist)
			if not bool(shot.get("ok", false)):
				continue
			fired += 1
			hits += 1
			dfn.apply_shot(shot, Vector2.ZERO)
		if _down(dfn):
			break
		if fired == 0:
			break
		var guard: int = 0
		while not _all_loaded(att) and guard < RELOAD_GUARD:
			att.step(DT)
			dfn.step(DT)
			t += DT
			guard += 1
		if guard >= RELOAD_GUARD:
			break

	var complete: bool = _down(dfn)
	var cause: String = ""
	if complete:
		cause = "water" if float(dfn.ship.get("water", 0.0)) >= 0.999999 else "hull"
	return {
		"hits": hits,
		"volleys": volleys,
		"complete": complete,
		"cause": cause,
		"hull": float(dfn.ship.get("hull", 0.0)),
		"water": float(dfn.ship.get("water", 0.0)),
		"time": t,
		"guns": slots
	}


func measure_matrix() -> Dictionary:
	var m: Dictionary = {}
	for att in ids:
		m[att] = {}
		for dfn in ids:
			m[att][dfn] = measure(att, dfn)
	return m


func detail(r: Dictionary) -> String:
	if not bool(r["complete"]):
		return "timeout hits=%d volleys=%d" % [int(r["hits"]), int(r["volleys"])]
	return "hits=%d volleys=%d cause=%s hull=%.1f water=%.2f t=%.1fs" % [
		int(r["hits"]), int(r["volleys"]), String(r["cause"]),
		float(r["hull"]), float(r["water"]), float(r["time"])
	]


# ---------------------------------------------------------------- reporting --

func print_matrix(m: Dictionary) -> void:
	print("HITS-TO-SINK MATRIX  attacker row -> defender column, best legal round gun, point blank")
	var head: String = "att \\ def  "
	for d in ids:
		head += String(short[d]).rpad(5)
	print(head)
	for a in ids:
		var line: String = String(short[a]).rpad(11)
		for d in ids:
			var r: Dictionary = m[a][d]
			line += (str(int(r["hits"])) if bool(r["complete"]) else "60+").rpad(5)
		print(line)

	var timeouts: int = 0
	var max_hits: int = 0
	var max_volleys: int = 0
	for a in ids:
		for d in ids:
			var r: Dictionary = m[a][d]
			if not bool(r["complete"]):
				timeouts += 1
			else:
				max_hits = maxi(max_hits, int(r["hits"]))
			max_volleys = maxi(max_volleys, int(r["volleys"]))
	print("MEASURE matrix pairs=%d timeouts=%d max_hits=%d max_volleys=%d" % [
		ids.size() * ids.size(), timeouts, max_hits, max_volleys
	])


func print_tuning(m: Dictionary) -> void:
	var changed: int = 0
	for pair in BASELINE_HITS.keys():
		var parts: PackedStringArray = String(pair).split(">")
		if parts.size() != 2:
			continue
		var a: String = String(parts[0])
		var d: String = String(parts[1])
		if not m.has(a) or not m[a].has(d):
			continue
		var r: Dictionary = m[a][d]
		if not bool(r["complete"]):
			continue
		var before: int = int(BASELINE_HITS[pair])
		var after: int = int(r["hits"])
		if before != after:
			changed += 1
			print("TUNED  %s -> %s   hits %d -> %d" % [a.rpad(14), d.rpad(15), before, after])
	print("MEASURE tuning_pairs_changed=%d" % changed)


# -------------------------------------------------------------------- gates --

## Pairs the contract gates actually name: sloop/skiff both ways, every
## same-tier pair (a fight a captain can actually pick) and every tier t+1
## attacker against every tier t defender.
func contract_pairs() -> Dictionary:
	var out: Dictionary = {}
	for sloop in ["sloop_a", "sloop_b"]:
		if ships.has(sloop):
			out[sloop + ">skiff"] = true
			out["skiff>" + sloop] = true
	for tier in range(0, 7):
		for a in ids:
			if int(ships[a]["tier"]) != tier:
				continue
			for d in ids:
				if int(ships[d]["tier"]) == tier:
					out[a + ">" + d] = true
	for tier in range(0, 6):
		for a in ids:
			if int(ships[a]["tier"]) != tier + 1:
				continue
			for d in ids:
				if int(ships[d]["tier"]) == tier:
					out[a + ">" + d] = true
	return out


func check_gates(m: Dictionary) -> void:
	# Gate 1: sloop -> skiff in 4..12 hits.
	for sloop in ["sloop_a", "sloop_b"]:
		var r: Dictionary = m[sloop]["skiff"]
		ok(bool(r["complete"]) and int(r["hits"]) >= 4 and int(r["hits"]) <= 12,
			"gate1 %s -> skiff sinks in 4..12 hits" % sloop, detail(r))

	# Gate 2: skiff -> sloop needs at least 30 hits.
	for sloop in ["sloop_a", "sloop_b"]:
		var r: Dictionary = m["skiff"][sloop]
		ok(bool(r["complete"]) and int(r["hits"]) >= 30,
			"gate2 skiff -> %s needs 30+ hits" % sloop, detail(r))

	# Gate 3: tier t+1 attacker sinks every tier t defender in 3..20 hits.
	for tier in range(0, 6):
		for a in ids:
			if int(ships[a]["tier"]) != tier + 1:
				continue
			for d in ids:
				if int(ships[d]["tier"]) != tier:
					continue
				var r: Dictionary = m[a][d]
				ok(bool(r["complete"]) and int(r["hits"]) >= 3 and int(r["hits"]) <= 20,
					"gate3 t%d %s -> t%d %s in 3..20 hits" % [tier + 1, a, tier, d],
					detail(r))

	# Gate 4: no contract pair is a 1-hit kill, none needs 60+ volleys.
	var pairs: Dictionary = contract_pairs()
	var keys: Array = pairs.keys()
	keys.sort()
	var flood_decided: Array = []
	for key in keys:
		var parts: PackedStringArray = String(key).split(">")
		var a: String = String(parts[0])
		var d: String = String(parts[1])
		var r: Dictionary = m[a][d]
		ok(bool(r["complete"]) and int(r["hits"]) >= 2,
			"gate4 no 1-hit kill: %s -> %s" % [a, d], detail(r))
		ok(bool(r["complete"]) and int(r["volleys"]) <= MAX_VOLLEYS,
			"gate4 %s -> %s resolves inside %d volleys" % [a, d, MAX_VOLLEYS],
			detail(r))
		if String(r["cause"]) == "water":
			flood_decided.append(key)
	print("MEASURE contract_pairs=%d" % keys.size())

	ok(flood_decided.is_empty(),
		"gate4 every contract pair is decided by hull damage, not flooding",
		"water_decided=%s" % str(flood_decided))

	# No pair anywhere in the matrix is a 1-hit kill.
	var one_hit: Array = []
	for a in ids:
		for d in ids:
			var r: Dictionary = m[a][d]
			if bool(r["complete"]) and int(r["hits"]) < 2:
				one_hit.append("%s>%s hits=%d" % [a, d, int(r["hits"])])
	ok(one_hit.is_empty(), "gate4 no matrix pair is a 1-hit kill", str(one_hit))

	# Every "60+" cell of the full matrix is arithmetic, not a balance failure:
	# the gun could not land enough hits in 60 broadsides even if every shot
	# hit (slots shots per volley at best).
	var impossible: int = 0
	var reachable: Array = []
	for a in ids:
		var slots: int = maxi(1, int(ships[a]["cannon_slots"]))
		var dmg: float = maxf(float(guns[a]["damage"]), 0.001)
		for d in ids:
			var r: Dictionary = m[a][d]
			if bool(r["complete"]):
				continue
			var need: float = float(ships[d]["hull"]) / dmg
			if need > float(MAX_VOLLEYS * slots):
				impossible += 1
			else:
				reachable.append("%s>%s needs %.1f hits, has %d" % [a, d, need, MAX_VOLLEYS * slots])
	ok(reachable.is_empty(),
		"gate4 every 60+ matrix cell is arithmetically unreachable",
		"unreachable=%d reachable=%s" % [impossible, str(reachable)])


func check_determinism(m: Dictionary) -> void:
	var second: Dictionary = measure_matrix()
	var drift: Array = []
	for a in ids:
		for d in ids:
			var r1: Dictionary = m[a][d]
			var r2: Dictionary = second[a][d]
			if int(r1["hits"]) != int(r2["hits"]) \
					or int(r1["volleys"]) != int(r2["volleys"]) \
					or bool(r1["complete"]) != bool(r2["complete"]) \
					or String(r1["cause"]) != String(r2["cause"]):
				drift.append("%s>%s %d/%d vs %d/%d" % [
					a, d, int(r1["hits"]), int(r1["volleys"]),
					int(r2["hits"]), int(r2["volleys"])
				])
	ok(drift.is_empty(), "gate5 two runs of all %d pairs are identical" % (ids.size() * ids.size()),
		"drift=%s" % str(drift))


# ---------------------------------------------------------------- prerequisites

func check_prerequisites() -> void:
	ok(ships.size() >= 16, "data: at least 16 ship defs to measure", "ships=%d" % ships.size())
	var missing: Array = []
	for a in ids:
		var gun: Dictionary = best_round(int(ships[a]["cannon_max"]))
		if gun.is_empty():
			missing.append(a)
		else:
			guns[a] = gun
	ok(missing.is_empty(), "data: every ship can mount a legal round gun", str(missing))
	var bad: Array = []
	for a in ids:
		if int(ships[a].get("cannon_slots", 0)) < 1:
			bad.append(a + " slots")
		if float(ships[a].get("hull", 0.0)) <= 0.0:
			bad.append(a + " hull")
		if int(guns[a].get("caliber", 0)) > int(ships[a]["cannon_max"]):
			bad.append(a + " caliber")
		if float(guns[a].get("damage", 0.0)) <= 0.0:
			bad.append(a + " damage")
	ok(bad.is_empty(), "data: every attacker gun is legal and positive", str(bad))
	var picked: Array = []
	for a in ids:
		picked.append("%s=%s/%.1f" % [a, String(guns[a]["id"]), float(guns[a]["damage"])])
	print("MEASURE guns " + ", ".join(picked))
	var deck = ShipSim.new(SEED)
	deck.setup(ships[ids[0]], "Deck", [])
	var copies: Array = []
	for i in range(int(ships[ids[0]]["cannon_slots"])):
		copies.append(guns[ids[0]].duplicate(true))
	deck.equip_cannons(copies)
	ok(deck.ship["cannons"].size() == int(ships[ids[0]]["cannon_slots"]),
		"data: cannon_slots copies fit the deck", "%d guns" % deck.ship["cannons"].size())


# ---------------------------------------------------------------------- run --

func _run() -> void:
	var t0: int = Time.get_ticks_usec()
	ships = ShipsDef.new().get_defs()
	cannons = CannonsDef.new().get_defs()
	_make_short()
	_order_ids()
	check_prerequisites()
	var t1: int = Time.get_ticks_usec()
	var m: Dictionary = measure_matrix()
	var t2: int = Time.get_ticks_usec()
	print_matrix(m)
	print_tuning(m)
	check_gates(m)
	check_determinism(m)
	var t3: int = Time.get_ticks_usec()
	print("MEASURE elapsed_ms=%d matrix_ms=%d determinism_ms=%d" % [
		(t3 - t0) / 1000, (t2 - t1) / 1000, (t3 - t2) / 1000
	])
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
