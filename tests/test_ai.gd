extends SceneTree
## Headless tests for the Plunder Tides AI modules:
##   scripts/ai/merchant.gd, navy.gd, monster.gd, siren.gd, director.gd
##
## Fixtures follow the frozen Ship state / crew schemas, built here so the suite
## never touches scripts/data/** or any autoload.
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_ai.gd

const Merchant = preload("res://scripts/ai/merchant.gd")
const Navy = preload("res://scripts/ai/navy.gd")
const Monster = preload("res://scripts/ai/monster.gd")
const Siren = preload("res://scripts/ai/siren.gd")
const Director = preload("res://scripts/ai/director.gd")

const DT: float = 0.1
const ALLOWED: Array = [
	"patrol", "flee", "chase", "attack", "board",
	"surrender", "lure", "retreat", "lurk", "emerge", "wander"
]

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


# ---------------------------------------------------------------- fixtures --

func make_crew(n: int, charisma: float = 0.5, fighter: float = 0.4) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({
			"id": "c_%02d" % i, "name": "Crew %02d" % i, "gender": "m", "age": 30,
			"archetype": "deckhand",
			"skills": {
				"sailor": 0.5, "gunner": 0.3, "carpenter": 0.4,
				"fighter": fighter, "cook": 0.2, "charisma": charisma
			},
			"look": {}, "wage": 6.0, "morale": 0.7, "hunger": 0.0, "thirst": 0.0,
			"health": 1.0, "loyalty": 0.6, "station": "idle", "trait": "steady",
			"experience": 0.0
		})
	return out


func make_ship(pos: Vector2, heading: float = 0.0, speed: float = 0.0,
		hull: float = 140.0, hull_max: float = 140.0, crew: Array = [],
		tier: int = 0) -> Dictionary:
	return {
		"pos": pos, "heading": heading, "speed": speed,
		"hull": hull, "hull_max": hull_max,
		"crew": crew, "cannons": [], "sail_hp": 1.0, "sail_open": 1.0,
		"morale": 0.7, "tier": tier
	}


func region(danger: float, faction: String = "crown") -> Dictionary:
	return {"name": "Test Reach", "danger": danger, "faction": faction}


func ctx_for(me: Dictionary, foe: Dictionary, reg: Dictionary, state: Dictionary,
		extra: Dictionary = {}) -> Dictionary:
	var mp: Vector2 = me.get("pos", Vector2.ZERO)
	var fp: Vector2 = foe.get("pos", Vector2.ZERO)
	var ctx: Dictionary = {
		"dt": DT, "self": me, "player": foe, "player_renown": 0,
		"distance": mp.distance_to(fp) if not foe.is_empty() else 9999.0,
		"region": reg, "state": state
	}
	for k in extra.keys():
		ctx[k] = extra[k]
	return ctx


func tier_fixture() -> Dictionary:
	return {
		"watch": {"id": "watch", "ships": ["watch_1"], "count": 1},
		"cutter": {"id": "cutter", "ships": ["cutter_1", "cutter_2"], "count": 2},
		"hunter": {"id": "hunter", "ships": ["hunter_1", "hunter_2"], "count": 2},
		"squadron": {"id": "squadron", "ships": ["squadron_1"], "count": 1},
		"admiral": {"id": "admiral", "ships": ["admiral_1", "admiral_2"], "count": 2}
	}


# ------------------------------------------------------------ result guard --

func validate(res: Dictionary, where: String) -> void:
	if not (res is Dictionary):
		contract_errors.append(where + ": result is not a Dictionary")
		return
	for key in ["mode", "throttle", "turn", "target", "fire", "surrender", "message"]:
		if not res.has(key):
			contract_errors.append(where + ": missing key " + key)
			return
	var mode: String = String(res["mode"])
	if not ALLOWED.has(mode):
		contract_errors.append(where + ": illegal mode " + mode)
	var throttle: float = float(res["throttle"])
	var turn: float = float(res["turn"])
	if throttle < -0.0001 or throttle > 1.0001:
		contract_errors.append(where + ": throttle out of range " + str(throttle))
	if turn < -1.0001 or turn > 1.0001:
		contract_errors.append(where + ": turn out of range " + str(turn))
	if not (res["target"] is Vector2):
		contract_errors.append(where + ": target is not Vector2")
	if not (res["fire"] is bool):
		contract_errors.append(where + ": fire is not bool")
	if not (res["surrender"] is bool):
		contract_errors.append(where + ": surrender is not bool")
	if not (res["message"] is String):
		contract_errors.append(where + ": message is not String")


# ---------------------------------------------------------------- merchant --

func test_merchant_flees() -> void:
	var merchant = Merchant.new({"id": "brig_a"}, 11)
	var state: Dictionary = {}
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 5.0, 260.0, 260.0, make_crew(8))
	var foe: Dictionary = make_ship(Vector2(100, 0), PI, 3.0, 140.0, 140.0, make_crew(5), 1)
	var ctx: Dictionary = ctx_for(me, foe, region(0.3), state, {"player_hostile": true})
	var res: Dictionary = merchant.think(DT, ctx)
	validate(res, "merchant flee")
	ok(String(res["mode"]) == "flee", "merchant flees a hostile player within 200 m",
		String(res["mode"]))
	ok(bool(state.get("panicked", false)), "merchant remembers the panic in state")
	var away: Vector2 = res["target"] - me["pos"]
	ok(away.dot(foe["pos"] - me["pos"]) < 0.0, "merchant runs away from the threat")
	ok(float(res["throttle"]) >= 0.8, "merchant makes full sail when fleeing",
		str(res["throttle"]))

	# A warship tier is enough on its own, no explicit hostility flag needed.
	var warship: Dictionary = make_ship(Vector2(0, 150), -PI * 0.5, 3.0,
		600.0, 600.0, make_crew(20), 4)
	var ctx2: Dictionary = ctx_for(me, warship, region(0.3), state, {})
	var res2: Dictionary = merchant.think(DT, ctx2)
	validate(res2, "merchant warship flee")
	ok(String(res2["mode"]) == "flee", "merchant flees a warship (tier >= 4)",
		String(res2["mode"]))

	var def_warship: Dictionary = make_ship(Vector2(0, 150), -PI * 0.5, 3.0,
		140.0, 140.0, make_crew(5), 0)
	def_warship["def_id"] = "naval_frigate"
	var res3: Dictionary = merchant.think(DT, ctx_for(me, def_warship, region(0.3), state, {}))
	validate(res3, "merchant def_id warship")
	ok(String(res3["mode"]) == "flee", "merchant recognises a warship def_id")


func test_merchant_land() -> void:
	var merchant = Merchant.new({"id": "fisher"}, 12)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 5.0, 78.0, 78.0, make_crew(4))
	var foe: Dictionary = make_ship(Vector2(-120, 0), PI, 3.0, 140.0, 140.0, make_crew(5), 1)
	var island := func(p: Vector2) -> bool:
		return p.distance_to(Vector2(80, 0)) < 60.0
	var state: Dictionary = {}
	var ctx: Dictionary = ctx_for(me, foe, region(0.2), state, {
		"player_hostile": true, "is_land": island
	})
	var res: Dictionary = merchant.think(DT, ctx)
	validate(res, "merchant land")
	var dir: Vector2 = (res["target"] - me["pos"]).normalized()
	ok(not bool(island.call(me["pos"] + dir * 35.0)),
		"merchant steers away from land when the next point is land")
	ok(absf(dir.y) > 0.2 and dir.x < 0.9,
		"merchant's flee heading bends around the island",
		"dir=" + str(dir))
	ok(not bool(island.call(res["target"])),
		"merchant's flee target is open water, not the beach")

	var to_water := func(_p: Vector2) -> Vector2:
		return Vector2(0, 140)
	var state2: Dictionary = {}
	var ctx2: Dictionary = ctx_for(me, foe, region(0.2), state2, {
		"player_hostile": true, "is_land": island, "to_open_water": to_water
	})
	var res2: Dictionary = merchant.think(DT, ctx2)
	validate(res2, "merchant open water")
	var dir2: Vector2 = (res2["target"] - me["pos"]).normalized()
	ok(dir2.y > 0.7 and absf(dir2.x) < 0.2,
		"merchant uses the open-water direction when it is offered",
		"dir=" + str(dir2))


func test_merchant_surrender() -> void:
	var merchant = Merchant.new({"id": "galleon_a"}, 13)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 1.2, 420.0, 420.0, make_crew(20))
	var foe: Dictionary = make_ship(Vector2(50, 0), PI, 2.0, 140.0, 140.0, make_crew(5), 1)
	var state: Dictionary = {}
	var ctx: Dictionary = ctx_for(me, foe, region(0.4), state, {
		"player_renown": 300
	})
	var res: Dictionary = merchant.think(DT, ctx)
	validate(res, "merchant surrender")
	ok(String(res["mode"]) == "surrender",
		"cornered merchant surrenders to a famous name (renown 300)",
		String(res["mode"]))
	ok(bool(res["surrender"]), "surrender flag is raised with the mode")
	ok(float(res["throttle"]) < 0.05, "a striking ship stops sailing")
	ok(String(res["message"]) != "", "surrender comes with a message")

	var state2: Dictionary = {}
	var ctx2: Dictionary = ctx_for(me, foe, region(0.4), state2, {
		"player_hostile": true, "player_renown": 100
	})
	var res2: Dictionary = merchant.think(DT, ctx2)
	validate(res2, "merchant no surrender")
	ok(String(res2["mode"]) == "flee" and not bool(res2["surrender"]),
		"an unknown name gets no surrender, only flight",
		String(res2["mode"]))

	# No threat, no panic: a peaceful merchant keeps trading.
	var calm_me: Dictionary = make_ship(Vector2.ZERO, 0.0, 4.0, 260.0, 260.0, make_crew(8))
	var calm_foe: Dictionary = make_ship(Vector2(100, 0), PI, 2.0, 140.0, 140.0,
		make_crew(5), 1)
	var calm: Dictionary = merchant.think(DT, ctx_for(calm_me, calm_foe, region(0.3), {}, {}))
	validate(calm, "merchant calm")
	ok(String(calm["mode"]) == "patrol", "a merchant ignores a non-hostile sloop",
		String(calm["mode"]))


# -------------------------------------------------------------------- navy --

func test_navy_fleet_for() -> void:
	var navy = Navy.new(21)
	var tiers: Dictionary = tier_fixture()
	ok(navy.fleet_for(10.0, 0.0, tiers).is_empty(),
		"fleet_for: no patrol below watch at wanted 10")
	ok(navy.fleet_for(40.0, 0.0, tiers) == ["watch_1"],
		"fleet_for: watch tier at wanted 40",
		str(navy.fleet_for(40.0, 0.0, tiers)))
	ok(navy.fleet_for(65.0, 0.0, tiers) == ["hunter_1", "hunter_2"],
		"fleet_for: hunter tier at wanted 65",
		str(navy.fleet_for(65.0, 0.0, tiers)))
	ok(navy.fleet_for(85.0, 0.0, tiers) == ["squadron_1"],
		"fleet_for: squadron tier at wanted 85",
		str(navy.fleet_for(85.0, 0.0, tiers)))
	ok(navy.fleet_for(100.0, 0.0, tiers) == ["admiral_1", "admiral_2"],
		"fleet_for: admiral tier at wanted 100",
		str(navy.fleet_for(100.0, 0.0, tiers)))
	ok(navy.fleet_for(20.0, 0.0, tiers) == ["watch_1"],
		"fleet_for: watch unlocks exactly at wanted 20")
	ok(navy.fleet_for(45.0, 0.0, tiers) == ["cutter_1", "cutter_2"],
		"fleet_for: cutter unlocks exactly at wanted 45")
	ok(navy.fleet_for(60.0, 0.0, tiers) == ["hunter_1", "hunter_2"],
		"fleet_for: hunter unlocks exactly at wanted 60")

	# A cut-off count fills the roster by cycling through the tier's ships.
	var cut: Dictionary = tier_fixture()
	cut["hunter"]["count"] = 3
	ok(navy.fleet_for(65.0, 0.0, cut).size() == 3,
		"fleet_for: count fills a three-hull hunter fleet",
		str(navy.fleet_for(65.0, 0.0, cut)))

	# Bare rosters ({"watch": ["id"]}) are accepted as well as full defs.
	var bare: Dictionary = {
		"watch": ["bare_watch"], "cutter": ["bare_cutter"],
		"hunter": ["bare_hunter"], "squadron": ["bare_squadron"],
		"admiral": ["bare_admiral"]
	}
	ok(navy.fleet_for(65.0, 0.0, bare) == ["bare_hunter"],
		"fleet_for: bare ship-id rosters select the right tier",
		str(navy.fleet_for(65.0, 0.0, bare)))


func run_navy(navy, me: Dictionary, foe: Dictionary, state: Dictionary,
		reg: Dictionary, heat: float, seconds: float) -> Dictionary:
	var steps: int = int(round(seconds / DT))
	var min_d: float = 1.0e12
	var max_d: float = -1.0
	var sum_d: float = 0.0
	var samples: int = 0
	var fires: int = 0
	var bad_fire: int = 0
	var modes: Dictionary = {}
	for i in range(steps):
		var ctx: Dictionary = ctx_for(me, foe, reg, state, {"region_heat": heat})
		var res: Dictionary = navy.think(DT, ctx)
		validate(res, "navy sim")
		var d: float = float(ctx["distance"])
		if i >= steps - 400:
			min_d = minf(min_d, d)
			max_d = maxf(max_d, d)
			sum_d += d
			samples += 1
		var mode: String = String(res["mode"])
		modes[mode] = int(modes.get(mode, 0)) + 1
		if bool(res["fire"]):
			fires += 1
			var bearing: float = absf(wrapf(
				(foe["pos"] - me["pos"]).angle() - float(me["heading"]), -PI, PI
			))
			if d > 260.0001 or bearing < deg_to_rad(60.0) - 0.0001 \
					or bearing > deg_to_rad(120.0) + 0.0001:
				bad_fire += 1
		me["heading"] = wrapf(float(me["heading"]) + float(res["turn"]) * 1.1 * DT, -PI, PI)
		me["speed"] = float(res["throttle"]) * 8.0
		me["pos"] = me["pos"] + Vector2.from_angle(float(me["heading"])) \
			* float(me["speed"]) * DT
		foe["pos"] = foe["pos"] + Vector2.from_angle(float(foe["heading"])) \
			* float(foe.get("speed", 1.0)) * DT
	return {
		"min": min_d, "max": max_d,
		"mean": sum_d / maxf(1.0, float(samples)),
		"fires": fires, "bad_fire": bad_fire, "modes": modes
	}


func test_navy_broadside() -> void:
	var navy = Navy.new(22)
	var me: Dictionary = make_ship(Vector2(150, -40), 0.0, 0.0, 400.0, 400.0,
		make_crew(20), 2)
	var foe: Dictionary = make_ship(Vector2.ZERO, 0.0, 1.0, 140.0, 140.0, make_crew(5))
	var state: Dictionary = {}
	var stats: Dictionary = run_navy(navy, me, foe, state, region(0.5), 0.0, 60.0)
	ok(float(stats["min"]) >= 100.0 and float(stats["max"]) <= 220.0,
		"navy keeps 120..200 m band over 60 s against a slow player",
		"min=%.1f max=%.1f mean=%.1f" % [stats["min"], stats["max"], stats["mean"]])
	ok(float(stats["mean"]) >= 115.0 and float(stats["mean"]) <= 205.0,
		"navy mean stand-off stays in the broadside band",
		"mean=%.1f" % stats["mean"])
	ok(int(stats["fires"]) > 0, "navy opens fire during the stand-off",
		str(stats["fires"]) + " firing steps")
	ok(int(stats["bad_fire"]) == 0,
		"navy fires only in range and only from a broadside",
		str(stats["bad_fire"]) + " bad shots")
	var modes: Dictionary = stats["modes"]
	ok(int(modes.get("chase", 0)) + int(modes.get("attack", 0)) > 0,
		"navy closed and then held its broadside",
		str(modes))


func test_navy_limits() -> void:
	var navy = Navy.new(23)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 100.0, 100.0,
		make_crew(10), 2)
	var foe: Dictionary = make_ship(Vector2(100, 0), PI, 2.0, 140.0, 140.0, make_crew(5))
	var state: Dictionary = {}
	var pirate_ctx: Dictionary = ctx_for(me, foe, region(0.8, "pirate"), state, {})
	var pirate_res: Dictionary = navy.think(DT, pirate_ctx)
	validate(pirate_res, "navy pirate haven")
	ok(String(pirate_res["mode"]) == "retreat" and not bool(pirate_res["fire"]),
		"navy never pursues into a pirate haven",
		String(pirate_res["mode"]))
	ok(String(pirate_res["message"]).to_lower().contains("haven"),
		"navy explains the pirate-haven stand-off")

	var hurt: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 20.0, 100.0,
		make_crew(8), 2)
	var hurt_ctx: Dictionary = ctx_for(hurt, foe, region(0.5, "crown"), state, {})
	var hurt_res: Dictionary = navy.think(DT, hurt_ctx)
	validate(hurt_res, "navy low hull")
	ok(String(hurt_res["mode"]) == "retreat" and not bool(hurt_res["fire"]),
		"navy breaks off below 25 % hull",
		String(hurt_res["mode"]))
	var away: Vector2 = hurt_res["target"] - hurt["pos"]
	ok(away.dot(foe["pos"] - hurt["pos"]) < 0.0, "navy's retreat heads away from the player")

	var board_me: Dictionary = make_ship(Vector2.ZERO, 0.0, 3.0, 400.0, 400.0,
		make_crew(30), 2)
	var board_foe: Dictionary = make_ship(Vector2(30, 0), PI, 0.0, 140.0, 140.0,
		make_crew(5))
	var board_res: Dictionary = navy.think(DT, ctx_for(board_me, board_foe,
		region(0.5, "crown"), state, {}))
	validate(board_res, "navy boarding")
	ok(String(board_res["mode"]) == "board" and not bool(board_res["fire"]),
		"navy attempts boarding inside 45 m",
		String(board_res["mode"]))

	var admiral: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 20.0, 100.0,
		make_crew(40), 5)
	var adm_ctx: Dictionary = ctx_for(admiral, foe, region(0.5, "crown"), state, {})
	var adm_res: Dictionary = navy.think(DT, adm_ctx)
	validate(adm_res, "navy admiral")
	ok(String(adm_res["mode"]) != "retreat" and String(adm_res["mode"]) != "flee",
		"an admiral-tier flag does not retreat at low hull",
		String(adm_res["mode"]))

	var line_ship: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 20.0, 100.0,
		make_crew(30), 0)
	line_ship["def_id"] = "line_a"
	var line_ctx: Dictionary = ctx_for(line_ship, foe, region(0.5, "crown"), state, {})
	var line_res: Dictionary = navy.think(DT, line_ctx)
	validate(line_res, "navy line ship")
	ok(String(line_res["mode"]) != "retreat",
		"a line-of-battle def_id is treated as admiral rank")


func test_navy_heat() -> void:
	var navy = Navy.new(24)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 400.0, 400.0, make_crew(20), 2)
	var foe: Dictionary = make_ship(Vector2(190, 0), PI, 2.0, 140.0, 140.0, make_crew(5))
	var cold: Dictionary = navy.think(DT, ctx_for(me, foe, region(0.5), {}, {"region_heat": 0.0}))
	var hot: Dictionary = navy.think(DT, ctx_for(me, foe, region(0.5), {}, {"region_heat": 1.0}))
	validate(cold, "navy heat cold")
	validate(hot, "navy heat hot")
	ok(float(hot["throttle"]) >= float(cold["throttle"]),
		"regional heat presses the navy closer/faster",
		"cold=%.2f hot=%.2f" % [cold["throttle"], hot["throttle"]])

	# Far away, the navy closes under full sail.
	var chaser: Dictionary = make_ship(Vector2.ZERO, PI * 0.5, 0.0, 400.0, 400.0,
		make_crew(20), 2)
	var distant: Dictionary = make_ship(Vector2(400, 0), PI, 1.0, 140.0, 140.0,
		make_crew(5))
	var chase: Dictionary = navy.think(DT, ctx_for(chaser, distant, region(0.5), {}, {}))
	validate(chase, "navy chase")
	ok(String(chase["mode"]) == "chase" and float(chase["throttle"]) == 1.0,
		"navy chases a player outside the broadside band",
		"%s %.2f" % [chase["mode"], chase["throttle"]])
	ok(absf(float(chase["turn"])) > 0.5, "navy turns toward a distant player")
	ok(not bool(chase["fire"]), "navy does not fire beyond gun range")


# ----------------------------------------------------------------- monster --

func test_monster() -> void:
	var monster = Monster.new(31)
	var state: Dictionary = {}
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 300.0, 300.0, make_crew(8))
	var foe: Dictionary = make_ship(Vector2(300, 0), PI, 2.0, 140.0, 140.0, make_crew(5))

	var far_ctx: Dictionary = ctx_for(me, foe, region(0.9), state, {})
	var r_far: Dictionary = monster.think(DT, far_ctx)
	validate(r_far, "monster far")
	ok(String(r_far["mode"]) == "lurk", "monster lurks at 300 m", String(r_far["mode"]))
	ok(not bool(r_far["fire"]), "a lurking monster does not fire guns")

	foe["pos"] = Vector2(100, 0)
	var near_ctx: Dictionary = ctx_for(me, foe, region(0.9), state, {})
	var r_emerge: Dictionary = monster.think(DT, near_ctx)
	validate(r_emerge, "monster emerge")
	ok(String(r_emerge["mode"]) == "emerge", "monster emerges at 100 m",
		String(r_emerge["mode"]))

	var r_attack: Dictionary = monster.think(DT, near_ctx)
	validate(r_attack, "monster attack")
	ok(String(r_attack["mode"]) == "attack", "monster attacks after emerging",
		String(r_attack["mode"]))
	ok(r_attack["target"] == foe["pos"], "monster attack target is the player position")
	ok(not bool(r_attack["fire"]), "monster reports attack intent, not cannon fire")

	state["damage_taken"] = 3
	var r_hurt: Dictionary = monster.think(DT, near_ctx)
	validate(r_hurt, "monster hurt")
	ok(String(r_hurt["mode"]) == "retreat", "monster submerges and retreats after 3 hits",
		String(r_hurt["mode"]))
	ok(bool(state.get("spent", false)), "monster remembers it has been driven off")

	foe["pos"] = Vector2(50, 0)
	var chase_ctx: Dictionary = ctx_for(me, foe, region(0.9), state, {})
	var r_after: Dictionary = monster.think(DT, chase_ctx)
	validate(r_after, "monster spent")
	ok(String(r_after["mode"]) != "attack" and String(r_after["mode"]) != "emerge",
		"a wounded monster stops hunting even with prey close",
		String(r_after["mode"]))

	var empty: Dictionary = {}
	var wander_ctx: Dictionary = ctx_for(me, empty, region(0.9), {}, {})
	var r_wander: Dictionary = monster.think(DT, wander_ctx)
	validate(r_wander, "monster wander")
	ok(String(r_wander["mode"]) == "wander", "monster wanders with no prey",
		String(r_wander["mode"]))


# ------------------------------------------------------------------- siren --

func run_siren(charisma: float, distance: float, seconds: float,
		state: Dictionary) -> Dictionary:
	var siren = Siren.new(41)
	var me: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 100.0, 100.0, make_crew(6))
	var foe: Dictionary = make_ship(Vector2(distance, 0), PI, 0.0, 140.0, 140.0,
		make_crew(6, charisma))
	var total: int = 0
	var pull_sum: float = 0.0
	var pull_max: float = 0.0
	var last: Dictionary = {}
	var steps: int = int(round(seconds / DT))
	for i in range(steps):
		var ctx: Dictionary = ctx_for(me, foe, region(0.7, "neutral"), state,
			{"crew_skill": charisma})
		var res: Dictionary = siren.think(DT, ctx)
		validate(res, "siren")
		total += int(res.get("deserters", 0))
		var pull: float = float(res.get("pull", 0.0))
		pull_sum += pull
		pull_max = maxf(pull_max, pull)
		last = res
	return {
		"siren": siren, "total": total,
		"pull_mean": pull_sum / maxf(1.0, float(steps)), "pull_max": pull_max,
		"last": last
	}


func test_siren() -> void:
	var low_state: Dictionary = {}
	var low: Dictionary = run_siren(0.1, 150.0, 60.0, low_state)
	ok(int(low["total"]) > 0,
		"a low-charisma crew (0.1) loses deserters to the song",
		str(low["total"]) + " over 60 s")
	ok(int(low["total"]) <= 12,
		"deserters stay inside the 2-per-10-s cap",
		str(low["total"]) + " over 60 s")
	ok(float(low["pull_mean"]) > 0.2 and float(low["pull_mean"]) <= 1.0,
		"the lure pulls within 300 m", "mean=%.2f" % low["pull_mean"])
	ok(String(low["last"]["mode"]) == "lure", "siren sings at 150 m",
		String(low["last"]["mode"]))

	var high_state: Dictionary = {}
	var high: Dictionary = run_siren(0.9, 150.0, 60.0, high_state)
	ok(int(high["total"]) == 0,
		"a high-charisma crew (0.9) loses no one to the song",
		str(high["total"]))

	# One long song tick is still rate-limited to two heads per ten seconds.
	var cap_me: Dictionary = make_ship(Vector2.ZERO)
	var cap_foe: Dictionary = make_ship(Vector2(120, 0), PI, 0.0, 140.0, 140.0,
		make_crew(5, 0.1))
	var cap_siren = Siren.new(43)
	var cap: Dictionary = cap_siren.lure(10.0, ctx_for(cap_me, cap_foe,
		region(0.7, "neutral"), {}, {"crew_skill": 0.1}))
	ok(int(cap.get("deserters", -1)) == 2,
		"a single 10 s song tick is capped at 2 deserters",
		str(cap))

	var far_state: Dictionary = {}
	var far: Dictionary = run_siren(0.3, 400.0, 21.0, far_state)
	var siren = far["siren"]
	ok(String(far["last"]["mode"]) != "lure",
		"a siren does not sing beyond 300 m", String(far["last"]["mode"]))
	ok(bool(siren.vanished()), "a siren vanishes after 20 s without prey")

	# Once gone, it stays gone even if a ship comes back.
	var me: Dictionary = make_ship(Vector2.ZERO)
	var foe: Dictionary = make_ship(Vector2(100, 0), PI, 0.0, 140.0, 140.0, make_crew(6, 0.1))
	var comeback: Dictionary = siren.think(DT, ctx_for(me, foe, region(0.7, "neutral"),
		far_state, {"crew_skill": 0.1}))
	validate(comeback, "siren gone")
	ok(String(comeback["mode"]) == "lurk" and float(comeback.get("pull", 1.0)) == 0.0,
		"a vanished siren cannot lure a returning ship",
		String(comeback["mode"]))

	var hurt_state: Dictionary = {}
	var hurt_siren = Siren.new(42)
	var hurt_ctx: Dictionary = ctx_for(me, foe, region(0.7, "neutral"), hurt_state,
		{"crew_skill": 0.1})
	for i in range(30):
		hurt_siren.think(DT, hurt_ctx)
	hurt_state["damage_taken"] = 1
	var repel: Dictionary = hurt_siren.think(DT, hurt_ctx)
	validate(repel, "siren repelled")
	ok(String(repel["mode"]) == "retreat", "a hit repels the siren",
		String(repel["mode"]))
	ok(float(repel.get("pull", 1.0)) == 0.0 and int(repel.get("deserters", -1)) == 0,
		"a repelled siren stops pulling and takes no more crew")


# ---------------------------------------------------------------- director --

func kind_counts(director, seed_base: int, danger: float, wanted: float,
		heat: float, day_frac: float, n: int) -> Dictionary:
	var counts: Dictionary = {"merchant": 0, "naval": 0, "monster": 0, "siren": 0}
	var tiers: Dictionary = tier_fixture()
	for i in range(n):
		var reg: Dictionary = region(danger, "crown")
		var out: Array = director.ambient(seed_base + i, reg, wanted, heat, tiers,
			{"day_frac": day_frac})
		for it in out:
			var kind: String = String(it["kind"])
			counts[kind] = int(counts.get(kind, 0)) + 1
	return counts


func test_director() -> void:
	var director = Director.new(51)
	var tiers: Dictionary = tier_fixture()
	var dangers: Array = [0.0, 0.5, 1.0]
	var wanteds: Array = [0.0, 50.0, 100.0]
	var idx: int = 0
	for d in dangers:
		for w in wanteds:
			var reg: Dictionary = region(float(d), "crown")
			var out: Array = director.ambient(6000 + idx, reg, float(w), float(d) * 0.5,
				tiers, {"day_frac": 0.5})
			idx += 1
			var good: bool = out.size() >= 0 and out.size() <= 3
			for it in out:
				if not (it is Dictionary):
					good = false
					continue
				if not (it.has("kind") and it.has("ship_id") and it.has("distance")):
					good = false
					continue
				var kind: String = String(it["kind"])
				var ship_id: String = String(it["ship_id"])
				var dist: float = float(it["distance"])
				if not ["merchant", "naval", "monster", "siren"].has(kind):
					good = false
				if ship_id == "" or dist < 200.0 or dist > 950.0:
					good = false
			ok(good, "director ambient returns 0..3 valid intents (danger=%.1f wanted=%.0f)"
				% [d, w], str(out))
			var dc: int = director.desired_count(reg, float(w))
			ok(dc >= 3 and dc <= 7,
				"director desired_count in 3..7 (danger=%.1f wanted=%.0f)"
				% [d, w], str(dc))

	# Calm water is trade; a hot name is the navy; dangerous water is teeth.
	var calm: Dictionary = kind_counts(director, 10000, 0.0, 0.0, 0.0, 0.5, 240)
	ok(int(calm["merchant"]) > int(calm["naval"]) + int(calm["monster"]) + int(calm["siren"]),
		"calm regions bias merchant spawns", str(calm))
	var hot_name: Dictionary = kind_counts(director, 20000, 0.5, 90.0, 0.5, 0.5, 240)
	ok(int(hot_name["naval"]) > int(hot_name["merchant"]) + int(hot_name["monster"])
			+ int(hot_name["siren"]),
		"wanted >= 60 hunter fleets bias naval spawns", str(hot_name))
	var dangerous: Dictionary = kind_counts(director, 30000, 1.0, 0.0, 0.0, 0.5, 240)
	ok(int(dangerous["monster"]) + int(dangerous["siren"])
			> int(dangerous["merchant"]) + int(dangerous["naval"]),
		"high danger biases monster and siren spawns", str(dangerous))
	var night: Dictionary = kind_counts(director, 40000, 1.0, 0.0, 0.0, 0.0, 240)
	ok(int(night["monster"]) + int(night["siren"])
			> int(dangerous["monster"]) + int(dangerous["siren"]),
		"night raises monster and siren spawns", str(night))
	# kind_counts always uses a crown region; check pirate exclusion directly.
	var pir_out: Array = director.ambient(12345, region(0.5, "pirate"), 90.0, 0.5,
		tiers, {"day_frac": 0.5})
	var has_naval: bool = false
	for it in pir_out:
		if String(it["kind"]) == "naval":
			has_naval = true
	ok(not has_naval, "no navy spawns inside a pirate haven", str(pir_out))

	var pirate_naval: int = 0
	for i in range(200):
		var out: Array = director.ambient(70000 + i, region(0.5, "pirate"), 90.0,
			0.5, tiers, {"day_frac": 0.5})
		for it in out:
			if String(it["kind"]) == "naval":
				pirate_naval += 1
	ok(pirate_naval == 0, "a pirate haven never draws a naval patrol over 200 rolls",
		str(pirate_naval))


# ------------------------------------------------------------- determinism --

func result_signature(res: Dictionary) -> String:
	return "%s|%.6f|%.6f|%.6f,%.6f|%s|%s|%s" % [
		String(res.get("mode", "")), float(res.get("throttle", 0.0)),
		float(res.get("turn", 0.0)),
		(res.get("target", Vector2.ZERO) as Vector2).x,
		(res.get("target", Vector2.ZERO) as Vector2).y,
		str(res.get("fire", false)), str(res.get("surrender", false)),
		String(res.get("message", ""))
	]


func test_determinism() -> void:
	# Merchant: 300 identical think() calls.
	var m1 = Merchant.new({"id": "brig_a"}, 777)
	var m2 = Merchant.new({"id": "brig_a"}, 777)
	var me1: Dictionary = make_ship(Vector2.ZERO, 0.2, 5.0, 260.0, 260.0, make_crew(8))
	var me2: Dictionary = me1.duplicate(true)
	var foe1: Dictionary = make_ship(Vector2(100, 40), PI, 3.0, 140.0, 140.0, make_crew(5), 1)
	var foe2: Dictionary = foe1.duplicate(true)
	var s1: Dictionary = {}
	var s2: Dictionary = {}
	var same_m: bool = true
	for i in range(300):
		var c1: Dictionary = ctx_for(me1, foe1, region(0.3), s1, {"player_hostile": true})
		var c2: Dictionary = ctx_for(me2, foe2, region(0.3), s2, {"player_hostile": true})
		if result_signature(m1.think(DT, c1)) != result_signature(m2.think(DT, c2)):
			same_m = false
			break
	ok(same_m, "merchant determinism: same seed, 300 steps identical")

	# Navy: 300 steps with identical movement applied to both fleets.
	var n1 = Navy.new(778)
	var n2 = Navy.new(778)
	var nm1: Dictionary = make_ship(Vector2(150, -40), 0.0, 0.0, 400.0, 400.0,
		make_crew(20), 2)
	var nm2: Dictionary = nm1.duplicate(true)
	var nf1: Dictionary = make_ship(Vector2.ZERO, 0.0, 1.0, 140.0, 140.0, make_crew(5))
	var nf2: Dictionary = nf1.duplicate(true)
	var ns1: Dictionary = {}
	var ns2: Dictionary = {}
	var same_n: bool = true
	for i in range(300):
		var a: Dictionary = n1.think(DT, ctx_for(nm1, nf1, region(0.5), ns1,
			{"region_heat": 0.2}))
		var b: Dictionary = n2.think(DT, ctx_for(nm2, nf2, region(0.5), ns2,
			{"region_heat": 0.2}))
		if result_signature(a) != result_signature(b):
			same_n = false
			break
		for pair in [[nm1, a], [nm2, b]]:
			var ship: Dictionary = pair[0]
			var res: Dictionary = pair[1]
			ship["heading"] = wrapf(float(ship["heading"]) + float(res["turn"]) * 1.1 * DT,
				-PI, PI)
			ship["pos"] = ship["pos"] + Vector2.from_angle(float(ship["heading"])) \
				* float(res["throttle"]) * 8.0 * DT
		for ship in [nf1, nf2]:
			ship["pos"] = ship["pos"] + Vector2.from_angle(float(ship["heading"])) * DT
	ok(same_n, "navy determinism: same seed, 300 steps identical")

	# Monster: lurk -> emerge -> attack -> three hits -> retreat.
	var mo1 = Monster.new(779)
	var mo2 = Monster.new(779)
	var mm1: Dictionary = make_ship(Vector2.ZERO, 0.0, 0.0, 300.0, 300.0, make_crew(8))
	var mm2: Dictionary = mm1.duplicate(true)
	var mf1: Dictionary = make_ship(Vector2(300, 0), PI, 2.0, 140.0, 140.0, make_crew(5))
	var mf2: Dictionary = mf1.duplicate(true)
	var ms1: Dictionary = {}
	var ms2: Dictionary = {}
	var same_mo: bool = true
	for i in range(300):
		var dist: float = 300.0 if i < 100 else 100.0
		mf1["pos"] = Vector2(dist, 0)
		mf2["pos"] = Vector2(dist, 0)
		if i == 200:
			ms1["damage_taken"] = 3
			ms2["damage_taken"] = 3
		var a: Dictionary = mo1.think(DT, ctx_for(mm1, mf1, region(0.9), ms1, {}))
		var b: Dictionary = mo2.think(DT, ctx_for(mm2, mf2, region(0.9), ms2, {}))
		if result_signature(a) != result_signature(b):
			same_mo = false
			break
	ok(same_mo, "monster determinism: same seed, 300 steps identical")

	# Siren: 300 song ticks.
	var si1 = Siren.new(780)
	var si2 = Siren.new(780)
	var sm1: Dictionary = make_ship(Vector2.ZERO)
	var sm2: Dictionary = sm1.duplicate(true)
	var sf1: Dictionary = make_ship(Vector2(160, 0), PI, 0.0, 140.0, 140.0,
		make_crew(6, 0.3))
	var sf2: Dictionary = sf1.duplicate(true)
	var ss1: Dictionary = {}
	var ss2: Dictionary = {}
	var same_s: bool = true
	for i in range(300):
		var a: Dictionary = si1.think(DT, ctx_for(sm1, sf1, region(0.7, "neutral"), ss1,
			{"crew_skill": 0.3}))
		var b: Dictionary = si2.think(DT, ctx_for(sm2, sf2, region(0.7, "neutral"), ss2,
			{"crew_skill": 0.3}))
		if result_signature(a) != result_signature(b):
			same_s = false
			break
	ok(same_s, "siren determinism: same seed, 300 steps identical")

	# Director: 50 ambient rolls, called twice with identical arguments.
	var d1 = Director.new(781)
	var d2 = Director.new(781)
	var same_d: bool = true
	for i in range(50):
		var a: Array = d1.ambient(9000 + i, region(0.6, "crown"), 70.0, 0.4,
			tier_fixture(), {"day_frac": 0.2})
		var b: Array = d2.ambient(9000 + i, region(0.6, "crown"), 70.0, 0.4,
			tier_fixture(), {"day_frac": 0.2})
		if a != b:
			same_d = false
			break
	ok(same_d, "director determinism: same seed, same ambient roll")


# --------------------------------------------------------------------- run --

func _run() -> void:
	test_merchant_flees()
	test_merchant_land()
	test_merchant_surrender()
	test_navy_fleet_for()
	test_navy_broadside()
	test_navy_limits()
	test_navy_heat()
	test_monster()
	test_siren()
	test_director()
	test_determinism()

	ok(contract_errors.is_empty(),
		"every AI result uses an allowed mode and in-range throttle/turn",
		str(contract_errors.slice(0, mini(3, contract_errors.size()))))

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
