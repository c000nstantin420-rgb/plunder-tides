extends RefCounted
## Plunder Tides — ship damage, flooding and cannon state.
##
## The ship is a single Dictionary in the frozen contract shape. This module is
## pure math: no scene nodes, no autoloads, no prints. The caller reads the
## return value of fire() to animate a projectile and the state to draw water,
## puddles, smoke and the sinking tilt.
##
## Frozen numbers (contract, "Ship state"):
##   unsealed leak  -> water += size * 0.006 / s
##   only size <= 0.35 can be sealed by crew
##   pump_bilge     -> water -= 0.004 * skill / s
##   water >= 1.0   -> sinking = true
##   sinking        -> hull -= 0.35 / s, destroyed at sunk_t >= 25 s
##
## Documented additions beyond the frozen schema (reported upstream):
##   ship["sunk"]        bool   destroyed marker (frozen text asks for it)
##   ship["fire"]        float  seconds of burning left (heated shot)
##   ship["crew_max"]    int    capacity used by ship_score()
##   ship["splash_hits"] int    last mortar splash hit count
##   apply_hit(..., opts) optional 4th arg for cannon-def stats the 3-arg
##   frozen signature cannot carry (sail_damage, crew_damage, splash, targets).
##   setup() reads def["cannons"] / def["cannon_defs"] so the frozen 3-argument
##   signature can still build a real gun deck; def["cannon_damage"|"cannon_range"|
##   "cannon_reload"] are the fallback when no cannon list is supplied.
##
## Wiring with the real data files (no autoload inside this module):
##   var sim = ShipSim.new()
##   sim.setup(DB.ship("sloop_a"), "Black Wake", crew)
##   sim.equip_cannons([DB.cannon("cannon_12_round"), DB.cannon("cannon_8_chain")])
## ships.gd carries no gun list, so equip_cannons() is the normal path; after
## loading a save, equip again to restore per-cannon stats (they are not part of
## the saveable state dictionary).

# --- frozen damage constants ------------------------------------------------
const LEAK_RATE: float = 0.006
const PUMP_RATE: float = 0.004
const SEAL_MAX_SIZE: float = 0.35
const SEAL_WORK: float = 4.0
const SINK_TIME: float = 25.0
const SINK_HULL_RATE: float = 0.35
const FIRE_BURN: float = 0.4
const WATER_MAX: float = 1.0

# --- balance tuning (not frozen) -------------------------------------------
const LEAK_MIN: float = 0.05
const LEAK_MAX: float = 0.5
const FIRE_TIME_DEFAULT: float = 12.0
const WOUND_MIN: float = 0.25
const WOUND_MAX: float = 0.6
const SCORE_HULL: float = 0.40
const SCORE_SAIL: float = 0.20
const SCORE_CREW: float = 0.25
const SCORE_CANNON: float = 0.15

var ship: Dictionary = {}
var _cannon_defs: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _leak_seq: int = 0

func _init(p_seed: int = 20261231) -> void:
	_rng.seed = p_seed


## Re-seed the internal RNG (leak rolls, wounding). Deterministic per sequence.
func set_seed(p_seed: int) -> void:
	_rng.seed = p_seed


## Build a fresh ship state from a ships-section definition.
func setup(def: Dictionary, name: String, crew: Array) -> void:
	var hull_max: float = float(def.get("hull", 60.0))
	var roster: Array = crew.duplicate(true)
	var morale: float = 0.7
	if not roster.is_empty():
		var msum: float = 0.0
		for m in roster:
			msum += float((m as Dictionary).get("morale", 0.7))
		morale = clampf(msum / float(roster.size()), 0.0, 1.0)
	ship = {
		"def_id": String(def.get("id", "unknown")),
		"name": name,
		"hull": hull_max,
		"hull_max": hull_max,
		"sail_hp": 1.0,
		"water": 0.0,
		"leaks": [],
		"cannons": [],
		"crew": roster,
		"cargo": {},
		"gold": 0.0,
		"rations": 0.0,
		"water_store": 0.0,
		"upgrades": [],
		"pos": Vector2.ZERO,
		"heading": 0.0,
		"speed": 0.0,
		"sail_open": 1.0,
		"sinking": false,
		"sunk_t": 0.0,
		"sunk": false,
		"fire": 0.0,
		"morale": morale,
		"crew_max": int(def.get("crew_max", maxi(1, roster.size()))),
		"splash_hits": 0
	}
	_leak_seq = 0
	_cannon_defs.clear()
	_build_cannons(def)


func _build_cannons(def: Dictionary) -> void:
	var raw: Array = def.get("cannons", [])
	var lib: Dictionary = def.get("cannon_defs", {})
	var slots: int = int(def.get("cannon_slots", raw.size()))
	var count: int = maxi(slots, raw.size())
	var entries: Array = []
	for i in range(count):
		var side: String = "port" if i % 2 == 0 else "starboard"
		var cd: Dictionary = {}
		if i < raw.size():
			var entry: Variant = raw[i]
			if entry is String:
				if lib.has(entry):
					cd = (lib[entry] as Dictionary).duplicate(true)
			elif entry is Dictionary:
				cd = (entry as Dictionary).duplicate(true)
				if not cd.has("reload") and cd.has("def_id") and lib.has(String(cd["def_id"])):
					var base: Dictionary = (lib[String(cd["def_id"])] as Dictionary).duplicate(true)
					base.merge(cd, true)
					cd = base
			if cd.has("side"):
				side = String(cd["side"])
		if cd.is_empty():
			cd = _generic_cannon(def, i)
		entries.append({"def": cd, "side": side})
	_install(entries)


## Fit a gun deck from cannon-section definitions. Call this after setup() when
## the ship definition has no "cannons" array, and again after restoring a saved
## ship (the cannon stats live on the sim, not in the saveable state).
func equip_cannons(cannon_defs: Array) -> void:
	var entries: Array = []
	for i in range(cannon_defs.size()):
		var entry: Variant = cannon_defs[i]
		var side: String = "port" if i % 2 == 0 else "starboard"
		var cd: Dictionary = {}
		if entry is String:
			cd = {"id": String(entry)}
		elif entry is Dictionary:
			cd = (entry as Dictionary).duplicate(true)
			side = String(cd.get("side", side))
		if cd.is_empty():
			continue
		entries.append({"def": cd, "side": side})
	_install(entries)


func _install(entries: Array) -> void:
	_cannon_defs.clear()
	var cannons: Array = []
	for e in entries:
		var packed: Dictionary = e
		var cd: Dictionary = packed["def"]
		var side: String = String(packed["side"])
		var def_id: String = String(cd.get("def_id", cd.get("id", "cannon_%d" % cannons.size())))
		cd["def_id"] = def_id
		_cannon_defs[def_id] = cd
		cannons.append({
			"def_id": def_id,
			"side": side,
			"hp": 1.0,
			"cooldown": 0.0,
			"loaded": true
		})
	ship["cannons"] = cannons


func _generic_cannon(def: Dictionary, index: int) -> Dictionary:
	return {
		"def_id": "gun_%d" % index,
		"name": "Deck Gun",
		"kind": "round",
		"caliber": int(def.get("cannon_max", 12)),
		"damage": float(def.get("cannon_damage", 10.0)),
		"sail_damage": 0.0,
		"crew_damage": 0.0,
		"range": float(def.get("cannon_range", 240.0)),
		"reload": float(def.get("cannon_reload", 5.0)),
		"spread": float(def.get("cannon_spread", 3.0)),
		"speed": float(def.get("cannon_speed", 90.0)),
		"cost": 0,
		"desc": "Generic gun (no cannon list on the ship definition)"
	}


## Per-cannon stats. Falls back to sensible defaults for a restored save whose
## cannon def is no longer reachable.
func _stats_for(c: Dictionary) -> Dictionary:
	var def_id: String = String(c.get("def_id", ""))
	if _cannon_defs.has(def_id):
		return _cannon_defs[def_id]
	if c.has("kind") or c.has("range"):
		return c
	return {
		"kind": "round", "damage": 10.0, "sail_damage": 0.0, "crew_damage": 0.0,
		"range": 200.0, "reload": 4.0, "spread": 3.0, "speed": 90.0
	}


## Fire cannon `cannon_index`. Frozen contract return, plus the gun stats the
## renderer needs (damage / spread / speed / splash) under extra keys.
func fire(cannon_index: int, target_dir_deg: float, tgt_dist: float) -> Dictionary:
	var res: Dictionary = {"ok": false, "kind": "", "range_ok": false, "error": ""}
	var cannons: Array = ship.get("cannons", [])
	if cannon_index < 0 or cannon_index >= cannons.size():
		res["error"] = "bad_index"
		return res
	var c: Dictionary = cannons[cannon_index]
	var stats: Dictionary = _stats_for(c)
	var range_m: float = float(stats.get("range", 0.0))
	var dist: float = maxf(tgt_dist, 0.0)
	# range_ok describes the target, independent of why the shot was rejected,
	# so the targeting HUD can draw "in range" while the gun reloads.
	res["kind"] = String(stats.get("kind", "round"))
	res["range_ok"] = dist <= range_m + 0.0001
	if bool(ship.get("sunk", false)):
		res["error"] = "sunk"
		return res
	if float(c.get("hp", 1.0)) <= 0.0:
		res["error"] = "destroyed"
		return res
	if float(c.get("cooldown", 0.0)) > 0.0:
		res["error"] = "reloading"
		return res
	if not bool(c.get("loaded", false)):
		res["error"] = "not_loaded"
		return res
	if not bool(res["range_ok"]):
		res["error"] = "out_of_range"
		return res
	c["cooldown"] = maxf(float(stats.get("reload", 4.0)), 0.05)
	c["loaded"] = false
	res["ok"] = true
	res["range_ok"] = true
	res["error"] = ""
	res["cannon_index"] = cannon_index
	res["damage"] = float(stats.get("damage", 0.0))
	res["sail_damage"] = float(stats.get("sail_damage", 0.0))
	res["crew_damage"] = float(stats.get("crew_damage", 0.0))
	res["splash"] = float(stats.get("splash", 0.0))
	res["spread"] = float(stats.get("spread", 0.0))
	res["speed"] = float(stats.get("speed", 90.0))
	res["dir_deg"] = target_dir_deg
	return res


## Route a hit by kind. `point` is ship-local metres (used for leak puddles and
## mortar splash). Optional `opts` carries cannon-def values the frozen 3-arg
## signature cannot take: sail_damage, crew_damage, splash, fire_time,
## crew_positions, targets, leak_chance.
func apply_hit(dmg: float, kind: String, point: Vector2, opts: Dictionary = {}) -> void:
	if bool(ship.get("sunk", false)):
		return
	var amount: float = maxf(dmg, 0.0)
	match kind:
		"chain":
			_apply_chain(amount, opts)
		"grape":
			_apply_grape(amount, opts)
		"heated":
			_apply_heated(amount, opts)
		"mortar":
			_apply_mortar(amount, point, opts)
		_:
			_apply_round(amount, point, opts)
	_check_sinking()


## Apply a shot Dictionary from fire() to this ship, keeping the cannon-def
## stats (sail_damage / crew_damage / splash) that the 3-arg apply_hit cannot
## carry. Controller pattern:
##   var shot: Dictionary = attacker.fire(i, dir, dist)
##   if shot.ok: defender.apply_shot(shot, impact_point)
func apply_shot(shot: Dictionary, point: Vector2 = Vector2.ZERO) -> void:
	apply_hit(
		float(shot.get("damage", 0.0)),
		String(shot.get("kind", "round")),
		point,
		{
			"sail_damage": float(shot.get("sail_damage", 0.0)),
			"crew_damage": float(shot.get("crew_damage", 0.0)),
			"splash": float(shot.get("splash", 0.0))
		}
	)


func _apply_round(dmg: float, point: Vector2, opts: Dictionary) -> void:
	ship["hull"] = maxf(0.0, float(ship["hull"]) - dmg)
	if dmg <= 0.0:
		return
	var chance: float = clampf(float(opts.get("leak_chance", dmg * 0.02)), 0.0, 1.0)
	if _rng.randf() < chance:
		var scale: float = clampf(dmg / 25.0, 0.15, 1.0)
		var size: float = LEAK_MIN + _rng.randf() * (LEAK_MAX - LEAK_MIN) * scale
		add_leak(clampf(size, LEAK_MIN, LEAK_MAX), point)


func _apply_chain(dmg: float, opts: Dictionary) -> void:
	var sd: float = float(opts.get("sail_damage", -1.0))
	if sd < 0.0:
		sd = dmg * 0.01
	ship["sail_hp"] = clampf(float(ship["sail_hp"]) - sd, 0.0, 1.0)


func _apply_grape(dmg: float, opts: Dictionary) -> void:
	var chance: float = float(opts.get("crew_damage", -1.0))
	if chance < 0.0:
		chance = clampf(0.12 + dmg * 0.03, 0.0, 0.9)
	chance = clampf(chance, 0.0, 1.0)
	var wmin: float = float(opts.get("wound_min", WOUND_MIN))
	var wmax: float = float(opts.get("wound_max", WOUND_MAX))
	var crew: Array = ship.get("crew", [])
	for m in crew:
		var member: Dictionary = m
		if float(member.get("health", 0.0)) <= 0.0:
			continue
		if _rng.randf() < chance:
			member["health"] = maxf(0.0, float(member.get("health", 1.0)) - _rng.randf_range(wmin, wmax))


func _apply_heated(dmg: float, opts: Dictionary) -> void:
	ship["hull"] = maxf(0.0, float(ship["hull"]) - dmg)
	var ft: float = float(opts.get("fire_time", -1.0))
	if ft <= 0.0:
		ft = FIRE_TIME_DEFAULT
	ship["fire"] = maxf(float(ship.get("fire", 0.0)), ft)


func _apply_mortar(dmg: float, point: Vector2, opts: Dictionary) -> void:
	ship["hull"] = maxf(0.0, float(ship["hull"]) - dmg)
	var radius: float = maxf(float(opts.get("splash", 18.0)), 0.0)
	var r2: float = radius * radius
	var hits: int = 0
	var targets: Array = opts.get("targets", [])
	for t in targets:
		var p: Vector2 = t
		if p.distance_squared_to(point) <= r2:
			hits += 1
	ship["splash_hits"] = hits
	var crew_positions: Array = opts.get("crew_positions", [])
	var crew: Array = ship.get("crew", [])
	var chance: float = clampf(float(opts.get("crew_damage", 0.5)), 0.0, 1.0)
	var n: int = mini(crew_positions.size(), crew.size())
	for i in range(n):
		var cp: Vector2 = crew_positions[i]
		if cp.distance_squared_to(point) > r2:
			continue
		var member: Dictionary = crew[i]
		if float(member.get("health", 0.0)) <= 0.0:
			continue
		if _rng.randf() < chance:
			member["health"] = maxf(
				0.0,
				float(member.get("health", 1.0)) - _rng.randf_range(WOUND_MIN, WOUND_MAX)
			)


## Open a new leak. `size` is clamped into the contract range 0.02..1.0.
func add_leak(size: float, pos: Vector2 = Vector2.ZERO) -> void:
	_leak_seq += 1
	var leaks: Array = ship.get("leaks", [])
	leaks.append({
		"id": "l%d" % _leak_seq,
		"size": clampf(size, 0.02, 1.0),
		"sealed": false,
		"progress": 0.0,
		"pos": pos
	})
	ship["leaks"] = leaks


## Pump water overboard. Returns the fraction of the ship removed this call
## (0.0 when the pump is idle, the index is bad or the man is dead).
func pump_bilge(crew_index: int, dt: float) -> float:
	if dt <= 0.0 or bool(ship.get("sunk", false)):
		return 0.0
	var water: float = float(ship.get("water", 0.0))
	if water <= 0.0:
		return 0.0
	var crew: Array = ship.get("crew", [])
	if crew_index < 0 or crew_index >= crew.size():
		return 0.0
	var member: Dictionary = crew[crew_index]
	if float(member.get("health", 0.0)) <= 0.0:
		return 0.0
	var skills: Dictionary = member.get("skills", {})
	var skill: float = maxf(
		float(skills.get("sailor", 0.0)),
		float(skills.get("carpenter", 0.0))
	)
	if skill <= 0.0:
		return 0.0
	var amount: float = minf(water, PUMP_RATE * skill * dt)
	ship["water"] = water - amount
	return amount


## Best carpenter skill alive on board (sealing is crew work, the frozen
## signature has no crew index).
func seal_skill() -> float:
	var best: float = 0.0
	var crew: Array = ship.get("crew", [])
	for m in crew:
		var member: Dictionary = m
		if float(member.get("health", 0.0)) <= 0.0:
			continue
		var skills: Dictionary = member.get("skills", {})
		best = maxf(best, float(skills.get("carpenter", 0.0)))
	return best


## Work on a leak. Returns true once it is sealed. Leaks bigger than 0.35 can
## never be sealed; progress runs at dt * carpenter_skill / SEAL_WORK.
func seal_leak(leak_index: int, dt: float) -> bool:
	var leaks: Array = ship.get("leaks", [])
	if leak_index < 0 or leak_index >= leaks.size():
		return false
	var leak: Dictionary = leaks[leak_index]
	if bool(leak.get("sealed", false)):
		return true
	if float(leak.get("size", 0.0)) > SEAL_MAX_SIZE:
		return false
	if dt <= 0.0:
		return false
	var skill: float = seal_skill()
	if skill <= 0.0:
		return false
	var progress: float = float(leak.get("progress", 0.0)) + dt * skill / SEAL_WORK
	if progress >= 1.0:
		leak["progress"] = 1.0
		leak["sealed"] = true
		return true
	leak["progress"] = progress
	return false


## Choke down a fire with one crew member's effort. Returns true when out.
func choke_fire(crew_index: int, dt: float) -> bool:
	var fire: float = float(ship.get("fire", 0.0))
	if fire <= 0.0:
		return true
	if dt <= 0.0:
		return false
	var crew: Array = ship.get("crew", [])
	if crew_index < 0 or crew_index >= crew.size():
		return false
	var member: Dictionary = crew[crew_index]
	if float(member.get("health", 0.0)) <= 0.0:
		return false
	var effort: float = clampf(float(member.get("effort", 1.0)), 0.0, 1.5)
	var skills: Dictionary = member.get("skills", {})
	var skill: float = clampf(float(skills.get("carpenter", 0.2)), 0.0, 2.0)
	ship["fire"] = maxf(0.0, fire - dt * (0.25 + 1.25 * effort * skill))
	return float(ship["fire"]) <= 0.0


## Advance one simulation tick: cooldowns, fire, leaks, sinking.
func step(dt: float) -> void:
	if dt <= 0.0:
		return
	if bool(ship.get("sunk", false)):
		return
	_step_cannons(dt)
	_step_fire(dt)
	_step_leaks(dt)
	_check_sinking()
	if bool(ship.get("sinking", false)):
		var t: float = float(ship.get("sunk_t", 0.0)) + dt
		ship["sunk_t"] = minf(t, SINK_TIME)
		ship["hull"] = maxf(0.0, float(ship.get("hull", 0.0)) - SINK_HULL_RATE * dt)
		if t >= SINK_TIME - 0.000001:
			ship["sunk_t"] = SINK_TIME
			ship["hull"] = 0.0
			ship["water"] = WATER_MAX
			ship["sinking"] = false
			ship["sunk"] = true
			ship["fire"] = 0.0


func _step_cannons(dt: float) -> void:
	var cannons: Array = ship.get("cannons", [])
	for c in cannons:
		var cannon: Dictionary = c
		if float(cannon.get("hp", 1.0)) <= 0.0:
			continue
		var left: float = float(cannon.get("cooldown", 0.0)) - dt
		if left <= 0.0:
			cannon["cooldown"] = 0.0
			cannon["loaded"] = true
		else:
			cannon["cooldown"] = left


func _step_fire(dt: float) -> void:
	var fire: float = float(ship.get("fire", 0.0))
	if fire <= 0.0:
		if fire < 0.0:
			ship["fire"] = 0.0
		return
	ship["hull"] = maxf(0.0, float(ship.get("hull", 0.0)) - FIRE_BURN * dt)
	ship["fire"] = maxf(0.0, fire - dt)


func _step_leaks(dt: float) -> void:
	var leaks: Array = ship.get("leaks", [])
	var rise: float = 0.0
	for l in leaks:
		var leak: Dictionary = l
		if not bool(leak.get("sealed", false)):
			rise += float(leak.get("size", 0.0)) * LEAK_RATE
	if rise > 0.0:
		ship["water"] = minf(WATER_MAX, float(ship.get("water", 0.0)) + rise * dt)


func _check_sinking() -> void:
	if float(ship.get("water", 0.0)) >= WATER_MAX - 0.000001:
		ship["water"] = WATER_MAX
		ship["sinking"] = true
	if float(ship.get("hull", 0.0)) <= 0.0:
		ship["hull"] = 0.0
		ship["sinking"] = true


func is_sinking() -> bool:
	return bool(ship.get("sinking", false))


## Crew dicts that still stand. Dead men stay in ship["crew"] until the caller
## removes them, so station slots do not shift under the renderer.
func crew_alive() -> Array:
	var out: Array = []
	var crew: Array = ship.get("crew", [])
	for m in crew:
		var member: Dictionary = m
		if float(member.get("health", 0.0)) > 0.0:
			out.append(member)
	return out


## 0..1 combat strength: hull, sails, hands and loaded guns.
func ship_score() -> float:
	if ship.is_empty():
		return 0.0
	if bool(ship.get("sunk", false)):
		return 0.0
	var hull_max: float = maxf(float(ship.get("hull_max", 1.0)), 0.001)
	var hull_f: float = clampf(float(ship.get("hull", 0.0)) / hull_max, 0.0, 1.0)
	var sail_f: float = clampf(float(ship.get("sail_hp", 0.0)), 0.0, 1.0)
	var cap: int = maxi(1, int(ship.get("crew_max", 1)))
	var crew_f: float = clampf(float(crew_alive().size()) / float(cap), 0.0, 1.0)
	var cannon_f: float = 0.0
	var cannons: Array = ship.get("cannons", [])
	if not cannons.is_empty():
		var ready: int = 0
		for c in cannons:
			var cannon: Dictionary = c
			if bool(cannon.get("loaded", false)) and float(cannon.get("cooldown", 0.0)) <= 0.0:
				ready += 1
		cannon_f = float(ready) / float(cannons.size())
	return clampf(
		SCORE_HULL * hull_f + SCORE_SAIL * sail_f + SCORE_CREW * crew_f + SCORE_CANNON * cannon_f,
		0.0,
		1.0
	)
