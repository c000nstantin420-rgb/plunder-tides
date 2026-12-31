extends RefCounted
## Side-view duel — pure seeded model over two ShipSim instances.
##
## The duel owns both sims while it runs: step(dt) advances them, so leaks,
## fires and per-gun cooldowns keep working. Damage goes through
## ShipSim.apply_hit(dmg, kind, point, opts) with the cannon-def stats carried
## in opts, so hull/sail/crew routing, leaks and fires behave exactly as the
## rest of the game expects.
##
## Frozen surface (wave-6 contract, section A):
##   _init(seed) / setup(me_def, me_sim, them_def, them_sim)
##   range_m() / set_range_m(v) / step(dt) / fire(side, kind) / can_board() /
##   board() / state()
##
## Extra read-only helpers used by scripts/ui/combat_screen.gd and the tests:
##   hit_chance() / hit_chance_base() / broadside() / broadside_damage() /
##   strength() / def_for() / morale() / time()
##
## Numbers and documented deviations:
##   set_range_m clamps to 25..400 m. 25 m is the contract's boarding
##   threshold, so the range has to be able to reach it; 30..400 m is the
##   nominal gun band.
##   Grape only under 90 m, chain only above 60 m. When no installed gun of
##   the requested kind is eligible, fire() answers "no_guns" (the contract's
##   reason list has no "out_of_range").
##   The cannon def range is a soft limit: beyond it the hit chance is scaled
##   down by up to 45 %, the shot is never blocked outright.

const Boarding = preload("res://scripts/combat/boarding.gd")

const SIDE_ME := "me"
const SIDE_THEM := "them"

# --- range ------------------------------------------------------------------
const RANGE_MIN: float = 25.0
const RANGE_MAX: float = 400.0
const RANGE_START: float = 200.0
const BOARD_RANGE: float = 25.0

# --- hit model --------------------------------------------------------------
const HIT_BASE: float = 0.78
const HIT_FALLOFF: float = 220.0
const HIT_MIN: float = 0.03
const HIT_MAX: float = 0.90
const OVER_PENALTY: float = 0.25
const OVER_FLOOR: float = 0.55
const COND_DMG: float = 0.45
const COND_SAIL: float = 0.25
const COND_CREW: float = 0.30
const COND_FLOOR: float = 0.55

# --- damage -----------------------------------------------------------------
const DMG_JITTER: float = 0.15
const CRIT_CHANCE: float = 0.08
const CRIT_MULT: float = 1.5

# --- morale -----------------------------------------------------------------
const MORALE_START: float = 1.0
const MORALE_HIT: float = 0.04
const MORALE_OUTGUNNED: float = 0.006
const OUTGUNNED_RATIO: float = 0.75
const STRIKE_MORALE: float = 0.35
const STRIKE_RATE: float = 0.03
const FLEE_MORALE: float = 0.20
const FLEE_RATE: float = 0.05

# --- kind windows -----------------------------------------------------------
const GRAPE_MAX_RANGE: float = 90.0
const CHAIN_MIN_RANGE: float = 60.0

# --- enemy gunner -----------------------------------------------------------
const AI_INTERVAL: float = 1.0
const AI_GRAPE_CHANCE: float = 0.30
const AI_CHAIN_CHANCE: float = 0.50

# --- misc -------------------------------------------------------------------
const LOG_MAX: int = 32
const BOARD_DT: float = 0.25
const BOARD_CAP: float = 100.0

var me_def: Dictionary = {}
var them_def: Dictionary = {}
var me_sim = null
var them_sim = null

var _range: float = RANGE_START
var _ended: String = ""
var _morale: Dictionary = {SIDE_ME: MORALE_START, SIDE_THEM: MORALE_START}
var _timers: Dictionary = {SIDE_ME: [], SIDE_THEM: []}
var _log: Array = []
var _rng := RandomNumberGenerator.new()
var _t: float = 0.0
var _ai_t: float = AI_INTERVAL
var _board_announced: bool = false
var _pending: Array = []
var _seed: int = 7717


func _init(p_seed: int = 7717) -> void:
	_seed = p_seed
	_rng.seed = p_seed


## Hand the duel its two ships. The sims must already be set up (ShipSim.setup
## plus equip_cannons when the ship def carries no "cannons" array).
func setup(p_me_def: Dictionary, p_me_sim, p_them_def: Dictionary, p_them_sim) -> void:
	me_def = p_me_def if p_me_def != null else {}
	them_def = p_them_def if p_them_def != null else {}
	me_sim = p_me_sim
	them_sim = p_them_sim
	_range = RANGE_START
	_ended = ""
	_t = 0.0
	_ai_t = AI_INTERVAL
	_board_announced = false
	_pending = []
	_morale = {SIDE_ME: MORALE_START, SIDE_THEM: MORALE_START}
	_timers = {SIDE_ME: [], SIDE_THEM: []}
	_log = []
	_timer_list(SIDE_ME)
	_timer_list(SIDE_THEM)
	_log_push("Action stations — %s closes on %s." % [_name(SIDE_ME), _name(SIDE_THEM)])


## Re-seed (tests and rematches).
func set_seed(p_seed: int) -> void:
	_seed = p_seed
	_rng.seed = p_seed


func seed() -> int:
	return _seed


# ---------------------------------------------------------------- range ----

func range_m() -> float:
	return _range


func set_range_m(v: float) -> void:
	var before: float = _range
	_range = clampf(v, RANGE_MIN, RANGE_MAX)
	if before > BOARD_RANGE and _range <= BOARD_RANGE and _ended == "" and not _board_announced:
		_board_announced = true
		_pending.append("boarding_open")
		_log_push("Grappling range — boarding is open.")
	elif before <= BOARD_RANGE and _range > BOARD_RANGE:
		_board_announced = false


func time() -> float:
	return _t


# ---------------------------------------------------------------- firing ----

## Fire every ready gun of `kind` on `side`.
## Returns {"ok", "reason", "shots", "hits", "damage", "events", "kind", "range"}.
func fire(side: String, kind: String = "round") -> Dictionary:
	var res: Dictionary = {
		"ok": false,
		"reason": "",
		"shots": [],
		"hits": 0,
		"damage": 0.0,
		"events": [],
		"kind": kind,
		"range": _range
	}
	if side != SIDE_ME and side != SIDE_THEM:
		res["reason"] = "no_guns"
		return res
	if _ended != "":
		res["reason"] = "ended"
		return res
	var sim = _sim(side)
	if not _valid(sim):
		res["reason"] = "no_guns"
		return res
	if (sim.crew_alive() as Array).is_empty():
		res["reason"] = "no_crew"
		return res
	var idx: Array = _eligible_guns(side, kind)
	if idx.is_empty():
		res["reason"] = "no_guns"
		return res
	var ready: Array = []
	for i in idx:
		if float(_timers[side][i]) <= 0.0:
			ready.append(i)
	if ready.is_empty():
		res["reason"] = "reloading"
		return res
	var volley: Dictionary = _volley(side, kind, ready)
	res["ok"] = true
	res["reason"] = ""
	res["shots"] = volley["shots"]
	res["hits"] = volley["hits"]
	res["damage"] = volley["damage"]
	res["events"] = volley["events"]
	return res


func _volley(side: String, kind: String, idx: Array) -> Dictionary:
	var foe_side: String = _other(side)
	var shots: Array = []
	var hits_total: int = 0
	var damage_total: float = 0.0
	var crew_hits: bool = false
	var sail_hits: bool = false
	for i in idx:
		var sim = _sim(side)
		var foe = _sim(foe_side)
		var stats: Dictionary = _gun_stats(sim, i)
		var reload: float = maxf(float(stats.get("reload", 4.0)), 0.05)
		_timers[side][i] = reload
		var cannons: Array = sim.ship.get("cannons", [])
		if i >= 0 and i < cannons.size():
			var cannon: Dictionary = cannons[i]
			cannon["cooldown"] = reload
			cannon["loaded"] = false
		var shot_kind: String = _route_kind(String(stats.get("kind", "round")))
		var shot: Dictionary = {
			"side": side,
			"kind": shot_kind,
			"hits": 0,
			"damage": 0.0,
			"range": _range,
			"ball": _ball(side),
			"crit": false,
			"gun": i
		}
		var p: float = hit_chance(_range, side, float(stats.get("range", 0.0)))
		if _rng.randf() < p:
			var jitter: float = _rng.randf_range(1.0 - DMG_JITTER, 1.0 + DMG_JITTER)
			var dmg: float = maxf(float(stats.get("damage", 0.0)) * jitter, 0.0)
			var crit: bool = _rng.randf() < CRIT_CHANCE
			if crit:
				dmg *= CRIT_MULT
			var point: Vector2 = _impact_point(foe)
			foe.apply_hit(dmg, shot_kind, point, _hit_opts(stats, jitter))
			shot["hits"] = 1
			shot["damage"] = dmg
			shot["crit"] = crit
			hits_total += 1
			damage_total += dmg
			_morale[foe_side] = maxf(0.0, float(_morale[foe_side]) - MORALE_HIT)
			if shot_kind == "grape":
				crew_hits = true
			elif shot_kind == "chain":
				sail_hits = true
		shots.append(shot)
	var events: Array = []
	if hits_total > 0:
		if side == SIDE_ME:
			events.append("enemy_hit")
			_log_push("Broadside lands: %d hit%s, %d damage." % [hits_total, "" if hits_total == 1 else "s", int(round(damage_total))])
		else:
			events.append("me_hit")
			_log_push("Enemy broadside: %d hit%s, %d damage." % [hits_total, "" if hits_total == 1 else "s", int(round(damage_total))])
		if crew_hits:
			events.append("enemy_hit_crew" if side == SIDE_ME else "me_hit_crew")
		if sail_hits:
			events.append("enemy_hit_sail" if side == SIDE_ME else "me_hit_sail")
	return {"shots": shots, "hits": hits_total, "damage": damage_total, "events": events}


func _hit_opts(stats: Dictionary, jitter: float) -> Dictionary:
	return {
		"sail_damage": float(stats.get("sail_damage", 0.0)) * jitter,
		"crew_damage": float(stats.get("crew_damage", 0.0)),
		"fire_time": 12.0
	}


func _ball(side: String) -> Dictionary:
	var from: Vector2
	var to: Vector2
	if side == SIDE_ME:
		from = Vector2(0.0, 9.0)
		to = Vector2(_range, 2.5 + _rng.randf() * 3.5)
	else:
		from = Vector2(_range, 9.0)
		to = Vector2(0.0, 2.5 + _rng.randf() * 3.5)
	var arc: float = clampf(9.0 + _range * 0.07, 9.0, 40.0)
	return {"from": from, "to": to, "arc": arc}


func _impact_point(sim) -> Vector2:
	if not _valid(sim):
		return Vector2.ZERO
	return Vector2(_rng.randf_range(-3.0, 3.0), _rng.randf_range(-1.2, 1.6))


func _route_kind(def_kind: String) -> String:
	if def_kind == "chain" or def_kind == "grape":
		return def_kind
	return "round"


func _kind_matches(def_kind: String, want: String) -> bool:
	if want == "round":
		return def_kind == "round" or def_kind == "heated" or def_kind == "mortar" or def_kind == "swivel"
	return def_kind == want


func _eligible_guns(side: String, kind: String) -> Array:
	var out: Array = []
	var sim = _sim(side)
	if not _valid(sim):
		return out
	var cannons: Array = sim.ship.get("cannons", [])
	for i in range(cannons.size()):
		var cannon: Dictionary = cannons[i]
		if float(cannon.get("hp", 1.0)) <= 0.0:
			continue
		var stats: Dictionary = _gun_stats(sim, i)
		var dk: String = String(stats.get("kind", "round"))
		if not _kind_matches(dk, kind):
			continue
		if kind == "grape" and _range >= GRAPE_MAX_RANGE:
			continue
		if kind == "chain" and _range <= CHAIN_MIN_RANGE:
			continue
		out.append(i)
	return out


# ------------------------------------------------------------ hit chance ----

## The raw range curve for a healthy ship: ~0.65 at 40 m, ~0.31 at 200 m,
## ~0.13 at 400 m.
func hit_chance_base(rng_m: float) -> float:
	var d: float = maxf(rng_m, 0.0)
	return clampf(HIT_BASE * exp(-d / HIT_FALLOFF), HIT_MIN, HIT_MAX)


## Hit chance including the shooter's condition (hull / sail / hands) and the
## soft cannon-range penalty. Pass side "" for the healthy reference curve.
func hit_chance(rng_m: float, side: String = "", def_range: float = 0.0) -> float:
	var p: float = hit_chance_base(rng_m)
	if side != "":
		p *= COND_FLOOR + (1.0 - COND_FLOOR) * _condition(side)
	if def_range > 0.0 and rng_m > def_range:
		var over: float = rng_m - def_range
		p *= clampf(1.0 - OVER_PENALTY * over / maxf(def_range, 60.0), OVER_FLOOR, 1.0)
	return clampf(p, 0.0, 0.95)


func _condition(side: String) -> float:
	var sim = _sim(side)
	if not _valid(sim):
		return 1.0
	var ship: Dictionary = sim.ship
	var hull_max: float = maxf(float(ship.get("hull_max", 1.0)), 0.001)
	var hull_f: float = clampf(float(ship.get("hull", 0.0)) / hull_max, 0.0, 1.0)
	var sail_f: float = clampf(float(ship.get("sail_hp", 0.0)), 0.0, 1.0)
	var cap: int = maxi(1, int(ship.get("crew_max", 1)))
	var crew_f: float = clampf(float((sim.crew_alive() as Array).size()) / float(cap), 0.0, 1.0)
	return clampf(COND_DMG * hull_f + COND_SAIL * sail_f + COND_CREW * crew_f, 0.0, 1.0)


# ---------------------------------------------------------------- morale ----

## 0..1 combat strength used only for the outgunned rule.
func strength(side: String) -> float:
	var b: Dictionary = broadside(side)
	return float(b["guns"]) * float(b["damage"])


func morale(side: String) -> float:
	return float(_morale.get(side, MORALE_START))


## Pin a side's morale. Debug / test hook: the balance suites measure hit and
## damage rates over long runs and do not want a surrender to cut them short.
func set_morale(side: String, v: float) -> void:
	if side != SIDE_ME and side != SIDE_THEM:
		return
	_morale[side] = clampf(v, 0.0, 1.0)


## Per-gun summary of one side: ready gun count, raw broadside damage, cycle
## time of the slowest gun.
func broadside(side: String) -> Dictionary:
	var sim = _sim(side)
	var out: Dictionary = {"guns": 0, "damage": 0.0, "reload": 0.0, "kinds": {"round": 0, "chain": 0, "grape": 0}}
	if not _valid(sim):
		return out
	var live: int = _guns_alive(side)
	out["guns"] = live
	if live <= 0:
		return out
	var cannons: Array = sim.ship.get("cannons", [])
	var served: int = 0
	for i in range(cannons.size()):
		var cannon: Dictionary = cannons[i]
		if float(cannon.get("hp", 1.0)) <= 0.0:
			continue
		if served >= live:
			break
		var stats: Dictionary = _gun_stats(sim, i)
		out["damage"] = float(out["damage"]) + float(stats.get("damage", 0.0))
		out["reload"] = maxf(float(out["reload"]), float(stats.get("reload", 0.0)))
		var dk: String = _route_kind(String(stats.get("kind", "round")))
		var kinds: Dictionary = out["kinds"]
		kinds[dk] = int(kinds.get(dk, 0)) + 1
		served += 1
	return out


## Expected damage of one full broadside at `rng_m` (sum of per-gun chance x
## damage). This is the number the balance table quotes.
func broadside_damage(rng_m: float, side: String = SIDE_ME) -> float:
	var sim = _sim(side)
	var total: float = 0.0
	if not _valid(sim):
		return total
	var live: int = _guns_alive(side)
	if live <= 0:
		return total
	var cannons: Array = sim.ship.get("cannons", [])
	var served: int = 0
	for i in range(cannons.size()):
		var cannon: Dictionary = cannons[i]
		if float(cannon.get("hp", 1.0)) <= 0.0:
			continue
		if served >= live:
			break
		var stats: Dictionary = _gun_stats(sim, i)
		var p: float = hit_chance(rng_m, side, float(stats.get("range", 0.0)))
		total += float(stats.get("damage", 0.0)) * p
		served += 1
	return total


func _guns_alive(side: String) -> int:
	var sim = _sim(side)
	if not _valid(sim):
		return 0
	var cannons: Array = sim.ship.get("cannons", [])
	if cannons.is_empty():
		return 0
	var alive: int = 0
	for c in cannons:
		if float((c as Dictionary).get("hp", 1.0)) > 0.0:
			alive += 1
	var hands: int = (sim.crew_alive() as Array).size()
	return maxi(1, mini(alive, hands))


# ------------------------------------------------------------------ tick ----

## Advance the duel. Returns {"shots", "events", "ended"}.
func step(dt: float) -> Dictionary:
	var shots: Array = []
	var events: Array = _pending.duplicate()
	_pending.clear()
	if dt <= 0.0 or _ended != "":
		return {"shots": shots, "events": events, "ended": _ended}
	_t += dt
	_decay_timers(SIDE_ME, dt)
	_decay_timers(SIDE_THEM, dt)
	if me_sim != null and me_sim.has_method("step"):
		me_sim.step(dt)
	if them_sim != null and them_sim.has_method("step"):
		them_sim.step(dt)
	_step_morale(dt)
	_ai_t -= dt
	if _ai_t <= 0.0:
		_ai_t = AI_INTERVAL
		var volley: Dictionary = fire(SIDE_THEM, _enemy_kind())
		if bool(volley.get("ok", false)):
			for s in (volley.get("shots", []) as Array):
				shots.append(s)
			for e in (volley.get("events", []) as Array):
				events.append(e)
	_check_end(events)
	_morale_rolls(dt, events)
	if not _board_announced and _range <= BOARD_RANGE and _ended == "":
		_board_announced = true
		events.append("boarding_open")
		_log_push("Grappling range — boarding is open.")
	return {"shots": shots, "events": events, "ended": _ended}


func _enemy_kind() -> String:
	var r: float = _rng.randf()
	if _range <= GRAPE_MAX_RANGE - 5.0 and r < AI_GRAPE_CHANCE:
		return "grape"
	if _range > CHAIN_MIN_RANGE and r < AI_CHAIN_CHANCE:
		return "chain"
	return "round"


func _step_morale(dt: float) -> void:
	if dt <= 0.0:
		return
	var s_me: float = strength(SIDE_ME)
	var s_them: float = strength(SIDE_THEM)
	if s_me < OUTGUNNED_RATIO * s_them:
		_morale[SIDE_ME] = maxf(0.0, float(_morale[SIDE_ME]) - MORALE_OUTGUNNED * dt)
	if s_them < OUTGUNNED_RATIO * s_me:
		_morale[SIDE_THEM] = maxf(0.0, float(_morale[SIDE_THEM]) - MORALE_OUTGUNNED * dt)


func _morale_rolls(dt: float, events: Array) -> void:
	if _ended != "":
		return
	var m_them: float = float(_morale[SIDE_THEM])
	if m_them < FLEE_MORALE and _rng.randf() < FLEE_RATE * dt:
		_ended = "fled"
		events.append("them_fled")
		_log_push("The enemy strikes off and runs.")
		return
	if m_them < STRIKE_MORALE and _rng.randf() < STRIKE_RATE * dt:
		_ended = "win"
		events.append("them_strikes")
		_log_push("The enemy strikes her colours.")
		return
	var m_me: float = float(_morale[SIDE_ME])
	if m_me < FLEE_MORALE and _rng.randf() < FLEE_RATE * dt:
		_ended = "fled"
		events.append("me_fled")
		_log_push("We break off the action.")
		return
	if m_me < STRIKE_MORALE and _rng.randf() < STRIKE_RATE * dt:
		_ended = "lose"
		events.append("me_strikes")
		_log_push("Our colours come down.")
		return


func _check_end(events: Array) -> void:
	if _ended != "":
		return
	var me_ok: bool = _valid(me_sim)
	var them_ok: bool = _valid(them_sim)
	if me_ok and (_hull(SIDE_ME) <= 0.0 or _sunk(SIDE_ME)):
		_ended = "lose"
		events.append("me_sinking")
		_log_push("Our hull is gone — we are going down.")
	elif them_ok and (_hull(SIDE_THEM) <= 0.0 or _sunk(SIDE_THEM)):
		_ended = "win"
		events.append("them_sinking")
		_log_push("The enemy is going down.")


# -------------------------------------------------------------- boarding ----

## Break off the action (the CEASE button). The duel ends as "fled".
func cease() -> void:
	if _ended != "":
		return
	_ended = "fled"
	_log_push("We break off the action.")


func can_board() -> bool:
	return _range <= BOARD_RANGE and _ended == ""


## Grapple and fight it out with scripts/combat/boarding.gd.
## Returns {"ok", "reason", "winner"} with winner "" | "win" | "lose".
func board() -> Dictionary:
	if _ended != "":
		return {"ok": false, "reason": "ended", "winner": ""}
	if _range > BOARD_RANGE:
		return {"ok": false, "reason": "range", "winner": ""}
	var att = me_sim
	var deff = them_sim
	if not _valid(att):
		return {"ok": false, "reason": "no_crew", "winner": ""}
	var att_crew: Array = att.crew_alive()
	if att_crew.is_empty():
		return {"ok": false, "reason": "no_crew", "winner": ""}
	if not _valid(deff):
		_ended = "win"
		_log_push("Boarded an empty hulk.")
		return {"ok": true, "reason": "", "winner": "win"}
	var def_crew: Array = deff.crew_alive()
	if def_crew.is_empty():
		_ended = "win"
		_log_push("No defenders left to hold the deck.")
		return {"ok": true, "reason": "", "winner": "win"}
	var bonus: float = clampf(strength(SIDE_ME) / maxf(strength(SIDE_THEM), 0.01), 0.5, 2.0)
	var fight = Boarding.new(att_crew, def_crew, bonus, _rng.randi())
	var res: Dictionary = fight.step(0.0)
	var t: float = 0.0
	while bool(res.get("active", false)) and t < BOARD_CAP:
		res = fight.step(BOARD_DT)
		t += BOARD_DT
	var winner: String = "win" if fight.winner() == "attacker" else "lose"
	_ended = winner
	if winner == "win":
		_log_push("We carry the deck — the prize is ours.")
	else:
		_log_push("The boarding party is beaten back.")
	return {"ok": true, "reason": "", "winner": winner}


# ----------------------------------------------------------------- state ----

func state() -> Dictionary:
	return {
		"range": _range,
		"me": _side_state(SIDE_ME),
		"them": _side_state(SIDE_THEM),
		"ended": _ended,
		"log": _log.duplicate()
	}


func def_for(side: String) -> Dictionary:
	if side == SIDE_ME:
		return me_def
	if side == SIDE_THEM:
		return them_def
	return {}


func _side_state(side: String) -> Dictionary:
	var sim = _sim(side)
	var ship: Dictionary = sim.ship if _valid(sim) else {}
	var timers: Array = _timers.get(side, [])
	var reload: float = 0.0
	var reload_max: float = 0.0
	for i in range(timers.size()):
		var left: float = float(timers[i])
		if left > reload + 0.00001:
			reload = left
			reload_max = _gun_reload(sim, i)
	if reload_max <= 0.0:
		reload_max = _max_reload(sim)
	var name: String = String(ship.get("name", ""))
	if name == "":
		name = String(_def_of(side).get("name", "Unknown"))
	return {
		"name": name,
		"def_id": String(ship.get("def_id", _def_of(side).get("id", ""))),
		"hull": float(ship.get("hull", 0.0)),
		"hull_max": maxf(float(ship.get("hull_max", 1.0)), 0.001),
		"sail": float(ship.get("sail_hp", 0.0)),
		"reload": reload,
		"reload_max": maxf(reload_max, 0.1),
		"guns": _guns_alive(side),
		"morale": float(_morale.get(side, MORALE_START)),
		"crew": (sim.crew_alive() as Array).size() if _valid(sim) else 0,
		"crew_max": int(ship.get("crew_max", 0))
	}


# --------------------------------------------------------------- helpers ----

func _sim(side: String):
	return me_sim if side == SIDE_ME else them_sim


func _valid(sim) -> bool:
	if sim == null:
		return false
	if not sim.has_method("crew_alive"):
		return false
	var s = sim.get("ship")
	return s is Dictionary and not (s as Dictionary).is_empty()


func _def_of(side: String) -> Dictionary:
	return me_def if side == SIDE_ME else them_def


func _other(side: String) -> String:
	return SIDE_THEM if side == SIDE_ME else SIDE_ME


func _name(side: String) -> String:
	var sim = _sim(side)
	if _valid(sim):
		var n: String = String((sim.ship as Dictionary).get("name", ""))
		if n != "":
			return n
	return String(_def_of(side).get("name", side))


func _hull(side: String) -> float:
	var sim = _sim(side)
	if not _valid(sim):
		return 0.0
	return float((sim.ship as Dictionary).get("hull", 0.0))


func _sunk(side: String) -> bool:
	var sim = _sim(side)
	if not _valid(sim):
		return true
	return bool((sim.ship as Dictionary).get("sunk", false))


func _timer_list(side: String) -> Array:
	var sim = _sim(side)
	var n: int = 0
	if _valid(sim):
		n = (sim.ship.get("cannons", []) as Array).size()
	var arr: Array = _timers.get(side, [])
	while arr.size() < n:
		arr.append(0.0)
	while arr.size() > n:
		arr.pop_back()
	_timers[side] = arr
	return arr


func _decay_timers(side: String, dt: float) -> void:
	var arr: Array = _timer_list(side)
	for i in range(arr.size()):
		var left: float = float(arr[i]) - dt
		arr[i] = 0.0 if left < 0.0 else left


func _gun_reload(sim, index: int) -> float:
	return float(_gun_stats(sim, index).get("reload", 0.0))


func _max_reload(sim) -> float:
	if not _valid(sim):
		return 4.0
	var cannons: Array = sim.ship.get("cannons", [])
	var best: float = 0.0
	for i in range(cannons.size()):
		best = maxf(best, _gun_reload(sim, i))
	return best if best > 0.0 else 4.0


func _gun_stats(sim, index: int) -> Dictionary:
	if not _valid(sim):
		return {}
	var cannons: Array = sim.ship.get("cannons", [])
	if index < 0 or index >= cannons.size():
		return {}
	var cannon: Dictionary = cannons[index]
	var table = sim.get("_cannon_defs")
	if table is Dictionary and (table as Dictionary).has(String(cannon.get("def_id", ""))):
		return table[String(cannon.get("def_id", ""))]
	if cannon.has("kind"):
		return cannon
	return {
		"kind": "round",
		"damage": 9.0,
		"sail_damage": 0.0,
		"crew_damage": 0.0,
		"range": 260.0,
		"reload": 4.0
	}


func _log_push(line: String) -> void:
	_log.append(line)
	while _log.size() > LOG_MAX:
		_log.pop_front()
