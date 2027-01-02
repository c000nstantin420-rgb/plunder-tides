extends SceneTree
## Headless tests for wave 6, section C:
##   scripts/ai/pirates.gd      rival pirate captains, fleet tiers, toll demands
##   scripts/render/pirate_flag.gd   the player's Jolly Roger pennant mesh
##
## Everything here is pure: no autoloads, no scene, no textures, no screenshots. The
## numbers the contract freezes are measured rather than asserted blind:
##   ratio 0.65 flees, ratio 1.15 boards, the stand-off band is 120..200 m,
##   boarding opens inside 35 m, a captain above 150 m asks one toll,
##   the demand never takes more than 40 % of the purse, the flag is <= 400 vertices.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_pirates.gd

const Pirates = preload("res://scripts/ai/pirates.gd")
const PirateFlag = preload("res://scripts/render/pirate_flag.gd")
const Merchant = preload("res://scripts/ai/merchant.gd")

const DT: float = 0.1
const TURN_RATE: float = 1.1      # rad/s, a hull's real turn rate
const TOP_SPEED: float = 7.5      # m/s at full sail, sloop-class

const MOVES: Array = ["hold", "close", "flee", "circle", "board", "parley"]

var passes: int = 0
var fails: int = 0
var contract_errors: Array = []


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


func near_col(c: Color, want: Color, tol: float) -> bool:
	return absf(c.r - want.r) <= tol and absf(c.g - want.g) <= tol \
		and absf(c.b - want.b) <= tol


# ---------------------------------------------------------------- fixtures --

func make_crew(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({
			"id": "c_%02d" % i, "name": "Crew %02d" % i, "gender": "m", "age": 30,
			"archetype": "deckhand",
			"skills": {
				"sailor": 0.5, "gunner": 0.3, "carpenter": 0.4,
				"fighter": 0.4, "cook": 0.2, "charisma": 0.5
			},
			"look": {}, "wage": 6.0, "morale": 0.7, "hunger": 0.0, "thirst": 0.0,
			"health": 1.0, "loyalty": 0.6, "station": "idle", "trait": "steady",
			"experience": 0.0
		})
	return out


func make_ship(pos: Vector2, heading: float = 0.0, hull: float = 140.0,
		hull_max: float = 140.0, crew_n: int = 14, tier: int = 1, guns: int = 6) -> Dictionary:
	var cannons: Array = []
	for i in range(guns):
		cannons.append({"def_id": "cannon_12_round", "side": "port", "hp": 1.0,
			"cooldown": 0.0, "loaded": true})
	return {
		"pos": pos, "heading": heading, "speed": 0.0, "hull": hull, "hull_max": hull_max,
		"crew": make_crew(crew_n), "cannons": cannons, "sail_hp": 1.0, "sail_open": 1.0,
		"tier": tier, "gold": 0.0, "morale": 0.7, "water": 0.0, "sinking": false
	}


func ctx_for(me: Dictionary, foe: Dictionary, state: Dictionary,
		extra: Dictionary = {}) -> Dictionary:
	var mp: Vector2 = me.get("pos", Vector2.ZERO)
	var fp: Vector2 = foe.get("pos", Vector2.ZERO)
	var ctx: Dictionary = {
		"dt": DT, "self": me, "player": foe,
		"dist": mp.distance_to(fp) if not foe.is_empty() else 0.0,
		"wind": {"speed": 9.0, "dir": Vector2(1, 0)},
		"region": {"danger": 0.5, "heat": 0.0, "faction": "neutral"},
		"state": state
	}
	for k in extra.keys():
		ctx[k] = extra[k]
	return ctx


## Simulate a hull obeying the AI: the heading turns toward desired_heading at the real
## turn rate, the speed is the requested throttle of the ship's top speed. Returns the
## measured band over the last `window` seconds.
func simulate(p, me: Dictionary, foe: Dictionary, state: Dictionary, seconds: float,
		extra: Dictionary = {}, window: float = 30.0) -> Dictionary:
	var steps: int = int(round(seconds / DT))
	var warm: int = int(round((seconds - window) / DT))
	var min_d: float = 1.0e12
	var max_d: float = -1.0
	var sum_d: float = 0.0
	var samples: int = 0
	var moves: Dictionary = {}
	var last: Dictionary = {}
	var last_dist: float = 0.0
	for i in range(steps):
		var ctx: Dictionary = ctx_for(me, foe, state, extra)
		var res: Dictionary = p.think(ctx)
		last = res
		var d: float = (me["pos"] as Vector2).distance_to(foe["pos"])
		last_dist = d
		if i >= warm:
			min_d = minf(min_d, d)
			max_d = maxf(max_d, d)
			sum_d += d
			samples += 1
		var m: String = String(res["move"])
		moves[m] = int(moves.get(m, 0)) + 1
		var dh: float = wrapf(float(res["desired_heading"]) - float(me["heading"]), -PI, PI)
		me["heading"] = wrapf(float(me["heading"]) + clampf(dh, -TURN_RATE * DT, TURN_RATE * DT),
			-PI, PI)
		me["pos"] = (me["pos"] as Vector2) + Vector2(cos(float(me["heading"])),
			sin(float(me["heading"]))) * float(res["desired_speed"]) * TOP_SPEED * DT
	return {
		"min": min_d, "max": max_d, "mean": sum_d / maxf(1.0, float(samples)),
		"moves": moves, "last": last, "dist": last_dist
	}


func result_signature(res: Dictionary) -> String:
	return "%s|%.6f|%.6f|%.6f" % [
		String(res.get("move", "")), float(res.get("desired_heading", 0.0)),
		float(res.get("desired_speed", 0.0)), float(res.get("aggression", 0.0))
	]


func validate(res: Dictionary, where: String) -> void:
	for key in ["move", "desired_heading", "desired_speed", "aggression", "reason"]:
		if not res.has(key):
			contract_errors.append(where + ": missing key " + key)
			return
	if not MOVES.has(String(res["move"])):
		contract_errors.append(where + ": illegal move " + String(res["move"]))
	var heading: float = float(res["desired_heading"])
	if heading < -PI - 0.0001 or heading > PI + 0.0001:
		contract_errors.append(where + ": heading out of range " + str(heading))
	for key in ["desired_speed", "aggression"]:
		var v: float = float(res[key])
		if v < -0.0001 or v > 1.0001:
			contract_errors.append(where + ": " + key + " out of range " + str(v))
	if not (res["reason"] is String):
		contract_errors.append(where + ": reason is not a String")


# ------------------------------------------------------------------ think --

func test_result_contract() -> void:
	var p = Pirates.new(9091)
	var foe: Dictionary = make_ship(Vector2(160, 0), PI, 140.0, 140.0, 14, 1, 6)
	var ratios: Array = [0.3, 0.65, 0.9, 1.0, 1.14, 1.2, 2.5]
	var dists: Array = [20.0, 90.0, 150.0, 240.0, 420.0, 800.0]
	var bad: int = 0
	for r in ratios:
		for d in dists:
			var me: Dictionary = make_ship(Vector2.ZERO, 0.3, 260.0, 260.0, 24, 2, 14)
			var res: Dictionary = p.think(ctx_for(me, foe, {}, {
				"self_strength": float(r), "player_strength": 1.0, "dist": float(d),
				"captain": {"name": "Test Captain", "tier": 2, "greed": 0.5}
			}))
			validate(res, "contract r=%.2f d=%.0f" % [r, d])
			bad += contract_errors.size()
	ok(bad == 0, "every move/heading/speed/aggression/reason obeys the contract",
		str(contract_errors.slice(0, mini(2, contract_errors.size()))))
	ok(contract_errors.is_empty(), "no contract violations in 42 think() calls")


func test_strength() -> void:
	var p = Pirates.new(9091)
	var skiff: Dictionary = make_ship(Vector2.ZERO, 0.0, 62.0, 62.0, 4, 0, 2)
	var sloop: Dictionary = make_ship(Vector2.ZERO, 0.0, 140.0, 140.0, 14, 1, 6)
	var brig: Dictionary = make_ship(Vector2.ZERO, 0.0, 260.0, 260.0, 24, 2, 14)
	var frigate: Dictionary = make_ship(Vector2.ZERO, 0.0, 600.0, 600.0, 40, 4, 24)
	var a: float = p.strength(skiff)
	var b: float = p.strength(sloop)
	var c: float = p.strength(brig)
	var d: float = p.strength(frigate)
	ok(a > 0.0 and b > a and c > b and d > c,
		"strength grows with hull, crew, guns and tier",
		"skiff=%.3f sloop=%.3f brig=%.3f frigate=%.3f" % [a, b, c, d])
	ok(p.strength({}) == 0.0, "an empty ship has no strength")
	var dead: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 260.0, 24, 2, 14)
	ok(p.strength(dead) < p.strength(brig), "a sunken hulk is worth less than a sound one")
	ok(approx(p.strength(sloop) / p.strength(sloop), 1.0, 0.000001),
		"equal ships give a ratio of exactly 1")
	var override: Dictionary = ctx_for(sloop, brig, {}, {"self_strength": 3.0,
		"player_strength": 2.0})
	ok(approx(p.strength_ratio(override), 1.5, 0.000001),
		"self_strength/player_strength override the computed strengths")
	ok(p.strength_ratio(ctx_for(sloop, {}, {})) > 8.0,
		"a player with no measurable strength reads as no threat at all")


func test_flee_below_ratio() -> void:
	var p = Pirates.new(9091)
	var foe: Dictionary = make_ship(Vector2(150, 0), PI, 260.0, 260.0, 24, 2, 14)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 140.0, 140.0, 8, 1, 3)
	var res: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 0.4, "player_strength": 1.0, "dist": 150.0
	}))
	ok(String(res["move"]) == "flee", "an outgunned pirate flees inside 300 m",
		String(res["move"]))
	var away: Vector2 = Vector2(cos(float(res["desired_heading"])),
		sin(float(res["desired_heading"])))
	var to_p: Vector2 = (foe["pos"] as Vector2) - (me["pos"] as Vector2)
	ok(away.dot(to_p.normalized()) < 0.0, "the flee heading points away from the player",
		"dot=%.3f" % away.dot(to_p.normalized()))
	ok(float(res["desired_speed"]) == 1.0, "a fleeing pirate crowds on everything he has")
	ok(String(res["reason"]).to_lower().contains("outgunned"),
		"the reason names the reason")

	# The boundary is the boundary: 300 m still runs, 301 m holds.
	var at_max: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 0.4, "player_strength": 1.0, "dist": 300.0
	}))
	ok(String(at_max["move"]) == "flee", "a pirate still runs at exactly 300 m",
		String(at_max["move"]))
	var beyond: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 0.4, "player_strength": 1.0, "dist": 301.0
	}))
	ok(String(beyond["move"]) == "hold", "a pirate does not flee at 301 m",
		String(beyond["move"]))


func test_no_range_flee() -> void:
	# The frozen rule: rival pirates do NOT flee at range, they close or circle.
	var p = Pirates.new(9091)
	var foe: Dictionary = make_ship(Vector2(400, 0), PI, 600.0, 600.0, 40, 4, 24)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 140.0, 140.0, 8, 1, 3)
	var worst: String = ""
	for d in [301.0, 340.0, 400.0, 500.0, 650.0, 900.0]:
		var res: Dictionary = p.think(ctx_for(me, foe, {}, {
			"self_strength": 0.2, "player_strength": 1.0, "dist": float(d)
		}))
		validate(res, "no range flee d=%.0f" % d)
		if String(res["move"]) == "flee":
			worst = "%.0f m" % d
	ok(worst == "", "an outgunned pirate never flees from beyond 300 m", worst)
	var held: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 0.2, "player_strength": 1.0, "dist": 400.0
	}))
	ok(String(held["move"]) == "hold", "beyond reach an outgunned pirate holds and waits",
		String(held["move"]))
	# Even a bow pointed straight at the guns does not become a charge.
	var pointed: Dictionary = make_ship(Vector2.ZERO, 0.0, 140.0, 140.0, 8, 1, 3)
	var steer: Dictionary = p.think(ctx_for(pointed, foe, {}, {
		"self_strength": 0.2, "player_strength": 1.0, "dist": 400.0
	}))
	var dir: Vector2 = Vector2(cos(float(steer["desired_heading"])),
		sin(float(steer["desired_heading"])))
	ok(dir.dot(Vector2(1, 0)) <= 0.5, "a waiting pirate veers off a course that runs at the player",
		"dot=%.3f" % dir.dot(Vector2(1, 0)))
	ok(float(steer["desired_speed"]) <= 0.25, "he holds at a crawling speed",
		str(steer["desired_speed"]))


func test_close_and_board() -> void:
	var p = Pirates.new(9091)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 260.0, 260.0, 24, 2, 14)
	var foe: Dictionary = make_ship(Vector2(160, 0), PI, 140.0, 140.0, 10, 1, 4)
	var stats: Dictionary = simulate(p, me, foe, {}, 100.0, {
		"self_strength": 2.0, "player_strength": 1.0
	}, 30.0)
	var moves: Dictionary = stats["moves"]
	ok(int(moves.get("close", 0)) > 0, "a stronger pirate closes to bring his guns to bear",
		str(moves))
	ok(int(moves.get("board", 0)) > 0, "…and boards once he is inside 35 m", str(moves))
	ok(int(moves.get("flee", 0)) == 0, "he never turns tail while he outguns the player",
		str(moves))
	ok(float(stats["dist"]) <= 45.0,
		"the boarding ship ends up alongside, not out of reach",
		"%.1f m" % stats["dist"])
	ok(float(stats["dist"]) >= 15.0,
		"…and does not ram the prize", "%.1f m" % stats["dist"])
	var last: Dictionary = stats["last"]
	ok(String(last["move"]) == "board", "the last order is to board", String(last["move"]))
	ok(float(last["aggression"]) >= 0.9, "a boarding captain is at full aggression",
		str(last["aggression"]))
	ok(float(last["desired_speed"]) <= 0.5, "he comes alongside under easy sail",
		str(last["desired_speed"]))


func test_circle_band() -> void:
	var p = Pirates.new(9091)
	var me: Dictionary = make_ship(Vector2(0, -160), 0.0, 140.0, 140.0, 14, 1, 6)
	var foe: Dictionary = make_ship(Vector2.ZERO, PI, 140.0, 140.0, 14, 1, 6)
	var stats: Dictionary = simulate(p, me, foe, {}, 60.0, {}, 40.0)
	ok(float(stats["min"]) >= 110.0 and float(stats["max"]) <= 210.0,
		"an even fight circles inside a 110..210 m band",
		"min=%.1f max=%.1f" % [stats["min"], stats["max"]])
	ok(float(stats["mean"]) >= 130.0 and float(stats["mean"]) <= 190.0,
		"the mean stand-off sits in the middle of the 120..200 m band",
		"mean=%.1f" % stats["mean"])
	var moves: Dictionary = stats["moves"]
	ok(int(moves.get("circle", 0)) > 0, "a matched pirate circles", str(moves))
	ok(int(moves.get("flee", 0)) == 0, "a matched pirate never flees", str(moves))
	ok(int(moves.get("parley", 0)) == 0, "an even captain does not ask for a toll",
		str(moves))
	var last: Dictionary = stats["last"]
	ok(float(last["aggression"]) >= 0.5 and float(last["aggression"]) <= 0.95,
		"a circling captain is aggressive but not reckless", str(last["aggression"]))
	ok(float(last["desired_speed"]) >= 0.5, "he keeps enough way on to hold the orbit",
		str(last["desired_speed"]))


func test_parley_once() -> void:
	var p = Pirates.new(9091)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 260.0, 260.0, 24, 2, 14)
	var foe: Dictionary = make_ship(Vector2(130, 0), PI, 140.0, 140.0, 10, 1, 4)
	foe["gold"] = 600.0
	foe["renown"] = 300
	var state: Dictionary = {}
	var ctx: Dictionary = ctx_for(me, foe, state, {
		"self_strength": 2.0, "player_strength": 1.0,
		"captain": {"name": "Red Kyrre", "tier": 2, "greed": 0.5}
	})
	var first: Dictionary = p.think(ctx)
	ok(String(first["move"]) == "parley", "a stronger captain asks for a toll first",
		String(first["move"]))
	ok(bool(state.get("demanded", false)), "the demand is remembered in the state")
	ok(float(first["desired_speed"]) < 0.15, "a ship hailing heaves to",
		str(first["desired_speed"]))
	ok(String(first["reason"]).contains("gold"), "the hail carries the price",
		String(first["reason"]).substr(0, 60))
	ok(String(first["reason"]).contains("Red Kyrre"), "…and the captain's name")
	var second: Dictionary = p.think(ctx)
	ok(String(second["move"]) != "parley", "he asks once, then acts",
		String(second["move"]))
	ok(String(second["move"]) == "close" or String(second["move"]) == "board",
		"after the toll it is action", String(second["move"]))


func test_broken_hull() -> void:
	var p = Pirates.new(9091)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 30.0, 260.0, 24, 2, 14)
	var foe: Dictionary = make_ship(Vector2(120, 0), PI, 140.0, 140.0, 10, 1, 4)
	var near: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 3.0, "player_strength": 1.0, "dist": 120.0
	}))
	ok(String(near["move"]) == "flee",
		"a captain below 22 % hull sheers off even when he outguns the player",
		String(near["move"]))
	ok(float(near["desired_speed"]) == 1.0, "a broken ship makes a run of it")
	ok(float(near["aggression"]) <= 0.2, "his appetite has gone with the hull",
		str(near["aggression"]))
	var far: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 3.0, "player_strength": 1.0, "dist": 500.0
	}))
	ok(String(far["move"]) != "board" and String(far["move"]) != "close",
		"a broken captain out of range does not charge", String(far["move"]))
	ok(String(far["move"]) == "hold", "…he licks his wounds out of reach",
		String(far["move"]))


func test_merchant_contrast() -> void:
	# Merchants run from anything with a gun (scripts/ai/merchant.gd, untouched): full
	# sail inside 220 m, a slower run out to its own 260 m range, then trade. Pirates
	# are not merchants: a matched pirate at 200 m circles instead of running.
	var merchant = Merchant.new({"id": "brig_a"}, 11)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 260.0, 260.0, 8, 2, 4)
	var close_foe: Dictionary = make_ship(Vector2(200, 0), PI, 140.0, 140.0, 5, 1, 2)
	var r1: Dictionary = merchant.think(DT, ctx_for(me, close_foe, {},
		{"player_hostile": true, "distance": 200.0}))
	ok(String(r1["mode"]) == "flee" and float(r1["throttle"]) >= 0.99,
		"a merchant inside 220 m flees under full sail",
		"%s %.2f" % [r1["mode"], r1["throttle"]])
	var mid_foe: Dictionary = make_ship(Vector2(240, 0), PI, 140.0, 140.0, 5, 1, 2)
	var r2: Dictionary = merchant.think(DT, ctx_for(me, mid_foe, {},
		{"player_hostile": true, "distance": 240.0}))
	ok(String(r2["mode"]) == "flee" and float(r2["throttle"]) < 0.9,
		"…and only crowds on part sail past 220 m",
		"%s %.2f" % [r2["mode"], r2["throttle"]])
	var far_foe: Dictionary = make_ship(Vector2(300, 0), PI, 140.0, 140.0, 5, 1, 2)
	var r3: Dictionary = merchant.think(DT, ctx_for(me, far_foe, {},
		{"player_hostile": true, "distance": 300.0}))
	ok(String(r3["mode"]) != "flee",
		"a merchant out of its flee range keeps trading", String(r3["mode"]))
	var p = Pirates.new(9091)
	var matched: Dictionary = p.think(ctx_for(me, far_foe, {}, {
		"self_strength": 1.0, "player_strength": 1.0, "dist": 200.0
	}))
	ok(String(matched["move"]) == "circle",
		"a matched pirate at 200 m circles where a merchant would run",
		String(matched["move"]))


# ------------------------------------------------------------- fleet tiers --

func test_fleet_for_default() -> void:
	var p = Pirates.new(9091)
	# The bottom tier sails one small hull (a fisher: one gun, three hands) so the
	# spawner has a rival to send at renown 0; an empty roster here made
	# fleet_for(0, ...) return [] and the rival-pirate half of one-combat
	# unreachable for the first 200 renown.
	var f0: Array = p.fleet_for(0.0, 0.0, {})
	ok(f0 == ["fisher"], "fleet_for: renown 0 sends one beachcomber hull", str(f0))
	var f199: Array = p.fleet_for(199.0, 0.0, {})
	ok(f199 == ["fisher"], "fleet_for: 199 renown still sends the beachcomber", str(f199))
	var f200: Array = p.fleet_for(200.0, 0.0, {})
	ok(f200 == ["sloop"], "fleet_for: 200 renown sends one sloop", str(f200))
	var f600: Array = p.fleet_for(600.0, 0.0, {})
	ok(f600 == ["sloop", "brig"], "fleet_for: 600 renown sends a sloop and a brig",
		str(f600))
	var f1200: Array = p.fleet_for(1200.0, 0.0, {})
	ok(f1200 == ["brig", "sloop"], "fleet_for: 1200 renown sends a brig and a sloop",
		str(f1200))
	var f2500: Array = p.fleet_for(2500.0, 0.0, {})
	ok(f2500.size() == 3 and String(f2500[0]) == "frigate",
		"fleet_for: 2500 renown sends a frigate escort", str(f2500))
	var top: Array = p.fleet_for(9000.0, 0.0, {})
	ok(top == f2500, "fleet_for: the top tier caps the fleet", str(top))
	var pull: Array = p.fleet_for(150.0, 1.0, {})
	ok(pull == ["sloop"], "fleet_for: a hot region pulls the sloop tier forward",
		str(pull))
	var cold: Array = p.fleet_for(150.0, 0.0, {})
	ok(cold == ["fisher"], "fleet_for: the same renown in cold water sails the bottom tier",
		str(cold))


func test_fleet_for_custom() -> void:
	var p = Pirates.new(9091)
	var custom: Dictionary = {
		"scum": {"renown_min": 50.0, "ships": ["skiff"], "count": 1},
		"pack": {"renown_min": 150.0, "ships": ["sloop", "brig"], "count": 3}
	}
	ok(p.fleet_for(0.0, 0.0, custom).is_empty(), "custom table: nothing below the first tier")
	ok(p.fleet_for(50.0, 0.0, custom) == ["skiff"], "custom table: the first tier unlocks exactly",
		str(p.fleet_for(50.0, 0.0, custom)))
	ok(p.fleet_for(149.0, 0.0, custom) == ["skiff"], "custom table: 149 is still tier one")
	ok(p.fleet_for(150.0, 0.0, custom) == ["sloop", "brig", "sloop"],
		"custom table: count fills the roster by cycling the tier's ships",
		str(p.fleet_for(150.0, 0.0, custom)))
	var bare: Dictionary = {"sloop_wolf": ["bare_sloop"], "brig_pack": ["bare_brig"]}
	ok(p.fleet_for(200.0, 0.0, bare) == ["bare_sloop"],
		"bare rosters are accepted like navy.fleet_for",
		str(p.fleet_for(200.0, 0.0, bare)))
	ok(p.fleet_for(1200.0, 0.0, bare) == ["bare_brig"],
		"bare rosters pick the right tier", str(p.fleet_for(1200.0, 0.0, bare)))
	var empty_table: Dictionary = {"beachcomber": {"renown_min": 0.0, "ships": [], "count": 0}}
	ok(p.fleet_for(5000.0, 0.0, empty_table).is_empty(),
		"a tier with no ships sends nobody")
	var allowed: Array = ["fisher", "sloop", "brig", "frigate"]
	var invented: bool = false
	for r in [0.0, 100.0, 400.0, 900.0, 1800.0, 3000.0]:
		for h in [0.0, 0.5, 1.0]:
			for id in p.fleet_for(float(r), float(h), {}):
				if not allowed.has(String(id)):
					invented = true
	ok(not invented, "heat moves the tier, it never invents a ship")


# ------------------------------------------------------------------ demand --

func test_demand() -> void:
	var p = Pirates.new(9091)
	var rich: Dictionary = {"gold": 1000.0, "tier": 2, "renown": 500}
	var cap1: Dictionary = {"name": "Red Kyrre", "tier": 1, "greed": 0.5}
	var cap6: Dictionary = {"name": "Black Annis", "tier": 6, "greed": 0.5}
	var d1: Dictionary = p.demand(rich, cap1)
	var d6: Dictionary = p.demand(rich, cap6)
	ok(float(d1["gold"]) > 0.0, "a sloop captain asks for something",
		"%.0f gold" % float(d1["gold"]))
	ok(float(d6["gold"]) > float(d1["gold"]),
		"the toll grows with the captain's tier",
		"tier1=%.0f tier6=%.0f" % [float(d1["gold"]), float(d6["gold"])])
	var poor: Dictionary = {"gold": 200.0, "tier": 1}
	var rich2: Dictionary = {"gold": 2000.0, "tier": 1}
	ok(float(p.demand(rich2, cap1)["gold"]) > float(p.demand(poor, cap1)["gold"]),
		"the toll grows with the player's purse")
	ok(float(p.demand({"gold": 0.0}, cap1)["gold"]) == 0.0,
		"an empty purse owes nothing")
	# 40 % is a hard ceiling whatever the captain's greed.
	var notorious: Dictionary = {"gold": 10000.0}
	var greedy: Dictionary = {"name": "Black Annis", "tier": 6, "greed": 1.0}
	var dcap: Dictionary = p.demand(notorious, greedy)
	ok(float(dcap["gold"]) <= 4000.0 + 0.0001,
		"the cap holds: no captain takes more than 40 % of the purse",
		"%.1f of 10000" % float(dcap["gold"]))
	ok(float(dcap["gold"]) >= 4000.0 - 0.51,
		"…and a tier-6 captain at full greed sits on the cap",
		"%.1f" % float(dcap["gold"]))
	var under: bool = true
	for t in range(0, 7):
		for g in [0.0, 0.5, 1.0]:
			var dd: Dictionary = p.demand(rich, {"tier": t, "greed": float(g)})
			if float(dd["gold"]) > 1000.0 * 0.4 + 0.0001:
				under = false
	ok(under, "the 40 % ceiling holds across every tier and greed")
	var h1: float = float(d1["refuse_heat"])
	var h6: float = float(d6["refuse_heat"])
	ok(h1 >= 0.0 and h6 <= 1.0 and h6 > h1,
		"refusing a bigger captain costs more heat", "%.2f -> %.2f" % [h1, h6])
	ok(String(d6["text"]) != "" and String(d6["text"]).contains(str(int(round(float(d6["gold"]))))),
		"the hail names the price", String(d6["text"]))
	ok(String(d6["text"]).contains("Black Annis"),
		"the hail is signed with the captain's name")


# ------------------------------------------------------------- determinism --

func test_determinism() -> void:
	var p1 = Pirates.new(4242)
	var p2 = Pirates.new(4242)
	var p3 = Pirates.new(4243)
	var me1: Dictionary = make_ship(Vector2.ZERO, 0.2, 260.0, 260.0, 24, 2, 14)
	var me2: Dictionary = me1.duplicate(true)
	var me3: Dictionary = me1.duplicate(true)
	var foe1: Dictionary = make_ship(Vector2(160, 0), PI, 140.0, 140.0, 10, 1, 4)
	var foe2: Dictionary = foe1.duplicate(true)
	var foe3: Dictionary = foe1.duplicate(true)
	var s1: Dictionary = {}
	var s2: Dictionary = {}
	var s3: Dictionary = {}
	var same: bool = true
	var differed: bool = false
	for i in range(300):
		var a: Dictionary = p1.think(ctx_for(me1, foe1, s1, {"self_strength": 1.5,
			"player_strength": 1.0}))
		var b: Dictionary = p2.think(ctx_for(me2, foe2, s2, {"self_strength": 1.5,
			"player_strength": 1.0}))
		var c: Dictionary = p3.think(ctx_for(me3, foe3, s3, {"self_strength": 1.5,
			"player_strength": 1.0}))
		if result_signature(a) != result_signature(b):
			same = false
		if result_signature(a) != result_signature(c):
			differed = true
		for pair in [[me1, a], [me2, b], [me3, c]]:
			var ship: Dictionary = pair[0]
			var res: Dictionary = pair[1]
			var dh: float = wrapf(float(res["desired_heading"]) - float(ship["heading"]),
				-PI, PI)
			ship["heading"] = wrapf(float(ship["heading"]) + clampf(dh, -TURN_RATE * DT,
				TURN_RATE * DT), -PI, PI)
			ship["pos"] = (ship["pos"] as Vector2) + Vector2(cos(float(ship["heading"])),
				sin(float(ship["heading"]))) * float(res["desired_speed"]) * TOP_SPEED * DT
	ok(same, "pirates determinism: same seed, 300 steps identical")
	ok(differed, "a different seed gives a different captain")

	# Same input, fresh state, single call: a pure function of its arguments.
	var q1 = Pirates.new(77)
	var q2 = Pirates.new(77)
	var e1: Dictionary = q1.think(ctx_for(me1, foe1, {}, {"self_strength": 2.0,
		"player_strength": 1.0, "dist": 120.0}))
	var e2: Dictionary = q2.think(ctx_for(me1, foe1, {}, {"self_strength": 2.0,
		"player_strength": 1.0, "dist": 120.0}))
	ok(e1 == e2, "think() is a pure function of ctx for a given seed")

	# Same seeds for the fleets.
	var f1: Array = Pirates.new(5).fleet_for(900.0, 0.3, {})
	var f2: Array = Pirates.new(5).fleet_for(900.0, 0.3, {})
	ok(f1 == f2, "fleet_for is deterministic for the same arguments", str(f1))
	var d1: Dictionary = Pirates.new(6).demand(rich_player(), {"tier": 4, "greed": 0.6})
	var d2: Dictionary = Pirates.new(7).demand(rich_player(), {"tier": 4, "greed": 0.6})
	ok(d1 == d2, "demand() is deterministic and does not use the rng")


func rich_player() -> Dictionary:
	return {"gold": 1500.0, "tier": 3, "renown": 700}


# ------------------------------------------------------------------- land --

func test_land_avoidance() -> void:
	var p = Pirates.new(9091)
	var island := func(v: Vector2) -> bool:
		return v.distance_to(Vector2(-70, 0)) < 55.0
	var to_water := func(_v: Vector2) -> Vector2:
		return Vector2(0, 160)
	var me: Dictionary = make_ship(Vector2.ZERO, PI, 140.0, 140.0, 8, 1, 3)
	var foe: Dictionary = make_ship(Vector2(150, 0), PI, 260.0, 260.0, 24, 2, 14)
	var foe_west: Dictionary = make_ship(Vector2(-150, 0), PI, 260.0, 260.0, 24, 2, 14)
	var flee: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 0.4, "player_strength": 1.0, "dist": 150.0, "is_land": island
	}))
	var dir: Vector2 = Vector2(cos(float(flee["desired_heading"])),
		sin(float(flee["desired_heading"])))
	ok(not bool(island.call((me["pos"] as Vector2) + dir * 35.0)),
		"a fleeing pirate does not steer into the island")
	ok(dir.y > 0.3, "he takes the open water south instead", "dir=" + str(dir))

	var close: Dictionary = p.think(ctx_for(me, foe_west, {}, {
		"self_strength": 2.5, "player_strength": 1.0, "dist": 150.0, "is_land": island
	}))
	var dir2: Vector2 = Vector2(cos(float(close["desired_heading"])),
		sin(float(close["desired_heading"])))
	ok(not bool(island.call((me["pos"] as Vector2) + dir2 * 35.0)),
		"a closing pirate bends around the island rather than through it",
		"dir=" + str(dir2))
	ok(absf(dir2.y) >= 0.4, "…and the detour is a real bend, not a nudge", "dir=" + str(dir2))

	# The open-water hint wins when it is offered.
	var hinted: Dictionary = p.think(ctx_for(me, foe, {}, {
		"self_strength": 0.4, "player_strength": 1.0, "dist": 150.0,
		"is_land": island, "to_open_water": to_water
	}))
	var dir3: Vector2 = Vector2(cos(float(hinted["desired_heading"])),
		sin(float(hinted["desired_heading"])))
	ok(dir3.y > 0.9, "the to_open_water hint is followed", "dir=" + str(dir3))


func test_wind() -> void:
	var p = Pirates.new(9091)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 140.0, 140.0, 8, 1, 3)
	var north_foe: Dictionary = make_ship(Vector2(0, 150), PI, 260.0, 260.0, 24, 2, 14)
	var base: Dictionary = {"self_strength": 0.4, "player_strength": 1.0, "dist": 150.0,
		"wind": {"speed": 0.0, "dir": Vector2.ZERO}}
	var calm: Dictionary = p.think(ctx_for(me, north_foe, {}, base))
	var windy: Dictionary = p.think(ctx_for(me, north_foe, {}, {
		"self_strength": 0.4, "player_strength": 1.0, "dist": 150.0,
		"wind": {"speed": 12.0, "dir": Vector2(1, 0)}
	}))
	var c_dir: Vector2 = Vector2(cos(float(calm["desired_heading"])),
		sin(float(calm["desired_heading"])))
	var w_dir: Vector2 = Vector2(cos(float(windy["desired_heading"])),
		sin(float(windy["desired_heading"])))
	ok(absf(c_dir.x) < 0.02, "with no wind a fleeing pirate runs dead away from the player",
		"x=%.3f" % c_dir.x)
	ok(w_dir.x > 0.1, "an east wind bends the flight east", "x=%.3f" % w_dir.x)
	ok(w_dir.y < -0.5, "…but still north, away from the player", "y=%.3f" % w_dir.y)
	ok(absf(wrapf(float(windy["desired_heading"]) - float(calm["desired_heading"]), -PI, PI)) > 0.2,
		"the wind changes the ordered heading")

	# Becalmed: a captain who outguns the player closes slower with no air.
	var becalmed: Dictionary = p.think(ctx_for(me, north_foe, {}, {
		"self_strength": 2.5, "player_strength": 1.0, "dist": 400.0,
		"wind": {"speed": 0.4, "dir": Vector2(1, 0)}
	}))
	var blowy: Dictionary = p.think(ctx_for(me, north_foe, {}, {
		"self_strength": 2.5, "player_strength": 1.0, "dist": 400.0,
		"wind": {"speed": 12.0, "dir": Vector2(1, 0)}
	}))
	ok(String(becalmed["move"]) == "close" and String(blowy["move"]) == "close",
		"both wind states close when the pirate is stronger")
	ok(float(becalmed["desired_speed"]) < float(blowy["desired_speed"]),
		"a becalmed captain closes slower than one with a breeze",
		"%.2f vs %.2f" % [becalmed["desired_speed"], blowy["desired_speed"]])
	ok(float(blowy["desired_speed"]) == 1.0, "with wind he comes at full sail")


# ------------------------------------------------------------ pirate flag --

func flag_arrays(mesh: ArrayMesh) -> Dictionary:
	var arr: Array = mesh.surface_get_arrays(0)
	if arr.size() <= Mesh.ARRAY_TEX_UV:
		return {"ok": false}
	return {
		"ok": true,
		"verts": arr[Mesh.ARRAY_VERTEX] as PackedVector3Array,
		"normals": arr[Mesh.ARRAY_NORMAL] as PackedVector3Array,
		"colors": arr[Mesh.ARRAY_COLOR] as PackedColorArray,
		"uvs": arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	}


func test_flag_budget_and_colours() -> void:
	var f = PirateFlag.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var mesh: ArrayMesh = f.flag_mesh(rng, 1.6, 1.0)
	var data: Dictionary = flag_arrays(mesh)
	ok(bool(data.get("ok", false)), "the flag commits one surface with UVs")
	var verts: PackedVector3Array = data["verts"]
	var cols: PackedColorArray = data["colors"]
	var uvs: PackedVector2Array = data["uvs"]
	var normals: PackedVector3Array = data["normals"]
	ok(verts.size() <= 400, "the flag stays under the 400-vertex budget", str(verts.size()))
	ok(verts.size() == 378, "the flag is the documented 378 vertices", str(verts.size()))
	ok(verts.size() >= 300, "…and carries enough cloth to read the wave")
	ok(cols.size() == verts.size(), "every vertex carries a colour",
		"%d/%d" % [cols.size(), verts.size()])
	ok(uvs.size() == verts.size(), "every vertex carries a UV",
		"%d/%d" % [uvs.size(), verts.size()])
	ok(normals.size() == verts.size(), "the surface has normals")
	var palette: Array = [PirateFlag.BLACK, PirateFlag.WHITE, PirateFlag.BONE_WHITE,
		PirateFlag.SOCKET, PirateFlag.STAFF, PirateFlag.STAFF_DARK, PirateFlag.FINIAL,
		PirateFlag.PUPIL]
	var counts: Array = [0, 0, 0, 0, 0, 0, 0, 0]
	var unknown: int = 0
	for c in cols:
		var best: int = -1
		var best_d: float = 1.0e9
		for i in range(palette.size()):
			var want: Color = palette[i]
			var dist: float = absf(c.r - want.r) + absf(c.g - want.g) + absf(c.b - want.b)
			if dist < best_d:
				best_d = dist
				best = i
		if best >= 0 and best_d <= 0.06:
			counts[best] = int(counts[best]) + 1
		else:
			unknown += 1
	ok(unknown == 0, "every vertex uses one of the eight palette colours", str(unknown))
	ok(int(counts[0]) >= 200, "the cloth is black", str(counts[0]))
	ok(int(counts[1]) == 12, "the white skull plate is two six-vertex faces",
		str(counts[1]))
	ok(int(counts[2]) == 24, "the crossbones are white and two-sided", str(counts[2]))
	ok(int(counts[3]) >= 24, "two eye sockets are cut out of the plate", str(counts[3]))
	ok(int(counts[7]) == 24, "each socket carries a white eye", str(counts[7]))
	ok(int(counts[4]) > 0 and int(counts[5]) > 0 and int(counts[6]) > 0,
		"the staff, its dark cap and the gold finial are all there",
		"%d/%d/%d" % [counts[4], counts[5], counts[6]])


func test_flag_skull_centring() -> void:
	var f = PirateFlag.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var mesh: ArrayMesh = f.flag_mesh(rng, 1.6, 1.0)
	var data: Dictionary = flag_arrays(mesh)
	var verts: PackedVector3Array = data["verts"]
	var cols: PackedColorArray = data["colors"]
	var uvs: PackedVector2Array = data["uvs"]
	var centre: Vector2 = f.skull_uv_center()
	var sum := Vector2.ZERO
	var n: int = 0
	var lo := Vector2(1.0e9, 1.0e9)
	var hi := Vector2(-1.0e9, -1.0e9)
	for i in range(verts.size()):
		if near_col(cols[i], PirateFlag.WHITE, 0.02):
			sum += uvs[i]
			n += 1
			lo = lo.min(uvs[i])
			hi = hi.max(uvs[i])
	ok(n == 12, "twelve white vertices make the plate", str(n))
	var centroid: Vector2 = sum / maxf(1.0, float(n))
	ok(approx(centroid.x, centre.x, 0.00001) and approx(centroid.y, centre.y, 0.00001),
		"the skull sits exactly on skull_uv_center()",
		"%s vs %s" % [str(centroid), str(centre)])
	ok(lo.x <= centre.x - 0.12 and hi.x >= centre.x + 0.12,
		"the plate reaches well past the centre sideways", str(lo) + ".." + str(hi))
	ok(lo.y <= centre.y - 0.12 and hi.y >= centre.y + 0.12,
		"…and vertically")
	ok((hi.x - lo.x) * 1.6 >= 0.30,
		"the skull is at least 30 cm wide on a 1.6 m flag (legible at 60 m)",
		"%.2f m" % ((hi.x - lo.x) * 1.6))
	ok((hi.y - lo.y) * 1.0 >= 0.25,
		"…and at least 25 cm tall", "%.2f m" % ((hi.y - lo.y) * 1.0))
	# Eye sockets: two clusters straddling the centre, far enough apart to read.
	var left: Array = []
	var right: Array = []
	var socket_lo := 1.0e9
	var socket_hi := -1.0e9
	for i in range(verts.size()):
		if near_col(cols[i], PirateFlag.SOCKET, 0.02) and uvs[i].y > centre.y - 0.10:
			if uvs[i].x < centre.x:
				left.append(uvs[i])
			else:
				right.append(uvs[i])
			socket_lo = minf(socket_lo, uvs[i].x)
			socket_hi = maxf(socket_hi, uvs[i].x)
	ok(left.size() >= 6 and right.size() >= 6,
		"there are two sockets, one either side of the centre",
		"%d/%d" % [left.size(), right.size()])
	ok(socket_hi - socket_lo >= 0.12,
		"the sockets are far enough apart to read as eyes",
		"%.3f in u" % (socket_hi - socket_lo))
	# Two white eyes inside the two sockets, symmetric about the skull's centre.
	var eye_l: int = 0
	var eye_r: int = 0
	var eye_sum := Vector2.ZERO
	var eye_n: int = 0
	for i in range(verts.size()):
		if near_col(cols[i], PirateFlag.PUPIL, 0.02):
			eye_sum += uvs[i]
			eye_n += 1
			if uvs[i].x < centre.x:
				eye_l += 1
			else:
				eye_r += 1
	ok(eye_l == 12 and eye_r == 12, "there are two white eyes, one in each socket",
		"%d/%d" % [eye_l, eye_r])
	ok(approx(eye_sum.x / maxf(1.0, float(eye_n)), centre.x, 0.02),
		"the eyes are symmetric about the skull's centre")
	ok(approx(eye_sum.y / maxf(1.0, float(eye_n)), centre.y + 0.030, 0.01),
		"…and sit where the sockets are")
	# Crossbones under the jaw.
	var bone_top: float = -1.0e9
	var bone_bottom: float = 1.0e9
	var bone_u: float = 0.0
	var bone_n: int = 0
	for i in range(verts.size()):
		if near_col(cols[i], PirateFlag.BONE_WHITE, 0.02):
			bone_top = maxf(bone_top, uvs[i].y)
			bone_bottom = minf(bone_bottom, uvs[i].y)
			bone_u += uvs[i].x
			bone_n += 1
	ok(bone_n == 24, "the crossbones are twenty-four vertices", str(bone_n))
	ok(bone_top < centre.y, "the crossbones sit below the skull", "%.3f" % bone_top)
	ok(approx(bone_u / maxf(1.0, float(bone_n)), centre.x, 0.02),
		"…and are centred under it like the skull")
	ok(bone_top - bone_bottom > 0.10, "the bones are crossed, not a bar",
		"%.3f" % (bone_top - bone_bottom))
	# The skull stays centred whatever the flag's length: the motif is laid out in UV.
	var long_rng := RandomNumberGenerator.new()
	long_rng.seed = 4242
	var long_mesh: ArrayMesh = f.flag_mesh(long_rng, 2.6, 1.0)
	var long_data: Dictionary = flag_arrays(long_mesh)
	var lv: PackedVector3Array = long_data["verts"]
	var lc: PackedColorArray = long_data["colors"]
	var lu: PackedVector2Array = long_data["uvs"]
	var lsum := Vector2.ZERO
	var ln: int = 0
	for i in range(lv.size()):
		if near_col(lc[i], PirateFlag.WHITE, 0.02):
			lsum += lu[i]
			ln += 1
	var lc_centroid: Vector2 = lsum / maxf(1.0, float(ln))
	ok(approx(lc_centroid.x, centre.x, 0.00001) and approx(lc_centroid.y, centre.y, 0.00001),
		"a longer flag keeps the skull in the same place on the cloth",
		str(lc_centroid))


func test_flag_shape() -> void:
	var f = PirateFlag.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var mesh: ArrayMesh = f.flag_mesh(rng, 1.6, 1.0)
	var data: Dictionary = flag_arrays(mesh)
	var verts: PackedVector3Array = data["verts"]
	var x_min: float = 1.0e9
	var x_max: float = -1.0e9
	var y_min: float = 1.0e9
	var y_max: float = -1.0e9
	var z_min: float = 1.0e9
	var z_max: float = -1.0e9
	for v in verts:
		x_min = minf(x_min, v.x)
		x_max = maxf(x_max, v.x)
		y_min = minf(y_min, v.y)
		y_max = maxf(y_max, v.y)
		z_min = minf(z_min, v.z)
		z_max = maxf(z_max, v.z)
	ok(approx(y_min, 0.0, 0.0001), "the staff foot sits on the deck (y = 0)",
		"%.4f" % y_min)
	ok(y_max <= 1.2, "the flag stands about 1.1 m tall", "%.3f" % y_max)
	ok(y_max >= 1.05, "the staff tops the cloth", "%.3f" % y_max)
	ok(x_max > 1.55 and x_max < 1.75, "the cloth reaches about 1.6 m of fly",
		"%.3f" % x_max)
	ok(x_min >= -0.06, "the staff is a few centimetres on the hoist side",
		"%.3f" % x_min)
	ok(z_min >= -0.09 and z_max <= 0.09, "the baked wave and the decal stack stay inside +-9 cm",
		"%.3f..%.3f" % [z_min, z_max])
	# The wave itself: measure the cloth alone, so a thick decal stack cannot fake it.
	var cloth_lo: float = 1.0e9
	var cloth_hi: float = -1.0e9
	for i in range(verts.size()):
		if near_col((data["colors"] as PackedColorArray)[i], PirateFlag.BLACK, 0.02):
			cloth_lo = minf(cloth_lo, verts[i].z)
			cloth_hi = maxf(cloth_hi, verts[i].z)
	ok(cloth_hi - cloth_lo > 0.02, "a wave is really baked into the cloth vertices",
		"%.3f" % (cloth_hi - cloth_lo))
	ok(cloth_hi - cloth_lo < 0.10, "…and it stays a slow wave, not a flag on fire",
		"%.3f" % (cloth_hi - cloth_lo))
	# Swallowtail: the fly edge is cut at mid-height and full at head and foot.
	var reach: Dictionary = {}
	for v in verts:
		var key: int = int(round(v.y * 4.0))
		reach[key] = maxf(float(reach.get(key, -1.0e9)), v.x)
	var foot: float = float(reach.get(0, 0.0))
	var head: float = float(reach.get(4, 0.0))
	var mid: float = float(reach.get(2, 0.0))
	ok(foot > 1.55 and head > 1.55, "head and foot run the full length",
		"%.2f/%.2f" % [foot, head])
	ok(mid < foot * 0.80, "the fly edge is cut into a swallowtail",
		"mid=%.2f foot=%.2f" % [mid, foot])

	# Determinism, and the wave phase actually depending on the seed.
	var a_rng := RandomNumberGenerator.new()
	a_rng.seed = 5
	var b_rng := RandomNumberGenerator.new()
	b_rng.seed = 5
	var ma: ArrayMesh = f.flag_mesh(a_rng, 1.6, 1.0)
	var mb: ArrayMesh = f.flag_mesh(b_rng, 1.6, 1.0)
	var va: PackedVector3Array = flag_arrays(ma)["verts"]
	var vb: PackedVector3Array = flag_arrays(mb)["verts"]
	ok(va == vb, "flag_mesh is deterministic for a given seed")
	var c_rng := RandomNumberGenerator.new()
	c_rng.seed = 6
	var vc: PackedVector3Array = flag_arrays(f.flag_mesh(c_rng, 1.6, 1.0))["verts"]
	ok(vc != va, "a different seed gives a different wave phase")
	var null_a: ArrayMesh = f.flag_mesh(null, 1.6, 1.0)
	var null_b: ArrayMesh = f.flag_mesh(null, 1.6, 1.0)
	ok(flag_arrays(null_a)["verts"] == flag_arrays(null_b)["verts"],
		"a null rng gives a fixed, repeatable flag")

	# Sizes scale the cloth, and degenerate sizes do not crash.
	var big: Dictionary = flag_arrays(f.flag_mesh(RandomNumberGenerator.new(), 2.4, 0.6))
	var bv: PackedVector3Array = big["verts"]
	var bx: float = -1.0e9
	var by: float = -1.0e9
	for v in bv:
		bx = maxf(bx, v.x)
		by = maxf(by, v.y)
	ok(bx > 2.3, "a longer flag builds a longer cloth", "%.2f" % bx)
	ok(by <= 0.72, "a shorter flag stands shorter", "%.2f" % by)
	var tiny: Dictionary = flag_arrays(f.flag_mesh(null, 0.0, 0.0))
	ok(tiny.get("ok", false) and (tiny["verts"] as PackedVector3Array).size() == 378,
		"degenerate sizes still build a full flag")
	# Both faces carry the device, so the flag reads from either side.
	var front: int = 0
	var back: int = 0
	for i in range(verts.size()):
		if near_col((data["colors"] as PackedColorArray)[i], PirateFlag.WHITE, 0.02):
			if verts[i].z > 0.0:
				front += 1
			else:
				back += 1
	ok(front >= 6 and back >= 6,
		"the skull plate is drawn on both faces of the flag",
		"front=%d back=%d" % [front, back])


# ------------------------------------------------------------- edge cases --

func test_edge_cases() -> void:
	var p = Pirates.new(9091)
	var me: Dictionary = make_ship(Vector2(30, 40), 0.4, 140.0, 140.0, 14, 1, 6)
	var lonely: Dictionary = p.think(ctx_for(me, {}, {}))
	ok(String(lonely["move"]) == "hold", "with no sail on the horizon a pirate holds",
		String(lonely["move"]))
	ok(float(lonely["desired_speed"]) <= 0.25, "…under easy sail",
		str(lonely["desired_speed"]))
	ok(approx(float(lonely["desired_heading"]), 0.4, 0.00001),
		"…and keeps the course he was steering")
	ok(String(lonely["reason"]) != "", "the order still carries a reason")
	var bare: Dictionary = p.think({})
	ok(MOVES.has(String(bare["move"])), "an empty ctx still returns a legal order",
		String(bare["move"]))
	var foe: Dictionary = make_ship(Vector2(120, 0), PI, 260.0, 260.0, 24, 2, 14)
	var near_me: Dictionary = make_ship(Vector2.ZERO, 0.0, 140.0, 140.0, 14, 1, 6)
	var no_dist: Dictionary = {"dt": DT, "self": near_me, "player": foe, "state": {},
		"self_strength": 0.4, "player_strength": 1.0}
	ok(String(p.think(no_dist)["move"]) == "flee",
		"the distance is measured from the positions when ctx omits it")
	var bad_dt: Dictionary = ctx_for(near_me, foe, {}, {"self_strength": 0.4,
		"player_strength": 1.0, "dt": -1.0})
	ok(MOVES.has(String(p.think(bad_dt)["move"])), "a negative dt is clamped, not fatal")
	var nan_dist: Dictionary = ctx_for(near_me, foe, {}, {"self_strength": 0.4,
		"player_strength": 1.0, "dist": NAN})
	var rn: Dictionary = p.think(nan_dist)
	ok(float(rn["desired_heading"]) == float(rn["desired_heading"]),
		"a NaN distance falls back to the positions and gives a finite heading")
	var same: Dictionary = make_ship(Vector2.ZERO, 0.0, 140.0, 140.0, 14, 1, 6)
	var r0: Dictionary = p.think(ctx_for(same, same.duplicate(true), {},
		{"self_strength": 0.4, "player_strength": 1.0}))
	ok(float(r0["desired_heading"]) == float(r0["desired_heading"])
			and float(r0["desired_speed"]) == float(r0["desired_speed"]),
		"two ships on top of each other still get a finite order")
	var hollow: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 0.0, 0, 0, 0)
	ok(p.strength(hollow) == p.strength(hollow), "a ship with no hull_max has a strength")
	ok(p.strength_ratio(ctx_for(hollow, foe, {})) == p.strength_ratio(ctx_for(hollow, foe, {})),
		"the ratio against a hollow ship is finite")
	var no_state: Dictionary = {"dt": DT, "self": near_me, "player": foe,
		"self_strength": 2.0, "player_strength": 1.0}
	var n1: Dictionary = p.think(no_state)
	var n2: Dictionary = p.think(no_state)
	ok(String(n1["move"]) == "parley", "a ctx without a state dict still asks its toll",
		String(n1["move"]))
	ok(String(n2["move"]) != "parley",
		"…and remembers it without a state dict to hold the flag",
		String(n2["move"]))


# --------------------------------------------------------------------- run --

func _run() -> void:
	test_result_contract()
	test_strength()
	test_flee_below_ratio()
	test_no_range_flee()
	test_close_and_board()
	test_circle_band()
	test_parley_once()
	test_broken_hull()
	test_merchant_contrast()
	test_fleet_for_default()
	test_fleet_for_custom()
	test_demand()
	test_determinism()
	test_land_avoidance()
	test_wind()
	test_edge_cases()
	test_flag_budget_and_colours()
	test_flag_skull_centring()
	test_flag_shape()

	ok(contract_errors.is_empty(),
		"every pirate order uses an allowed move and in-range values",
		str(contract_errors.slice(0, mini(3, contract_errors.size()))))

	# The numbers the contract freezes, printed for the orchestrator.
	var p = Pirates.new(9091)
	var tiers_report: Array = []
	for r in [0.0, 200.0, 600.0, 1200.0, 2500.0]:
		tiers_report.append("%.0f=%s" % [r, str(p.fleet_for(r, 0.0, {}))])
	print("NUM flee_ratio=%.2f board_ratio=%.2f circle=%.0f..%.0f board_range=%.0f"
		% [Pirates.FLEE_RATIO, Pirates.BOARD_RATIO, Pirates.CIRCLE_MIN, Pirates.CIRCLE_MAX,
		Pirates.BOARD_RANGE])
	print("NUM flee_range=%.0f demand_range=%.0f demand_cap=%.2f broken_hull=%.2f"
		% [Pirates.FLEE_RANGE, Pirates.DEMAND_RANGE, Pirates.MAX_DEMAND, Pirates.BROKEN_HULL])
	print("NUM fleets %s" % " ".join(tiers_report))
	print("NUM flag_verts=378 skull_uv_center=%s" % str(PirateFlag.new().skull_uv_center()))
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
