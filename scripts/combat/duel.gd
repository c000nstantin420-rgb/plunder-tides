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
## Wave-7 additions (contract section B):
##   can_grapple() / grapple() / grappled() / boarding_round(dt) /
##   enemy_morale() / enemy_strikes() / take_prize() / scuttle()
##   plus prisoner_cap() so the screen can label the hold before the haul.
##
## Wave-7 notes:
##   A broadside is a volley: every shot carries a "delay" in 0 .. STAGGER_TOTAL
##   so the screen can stagger the balls down the gun deck. The damage is still
##   applied when fire() is called — the delay is presentation, not a clock.
##   A grapple (<= GRAPPLE_RANGE, both ships afloat) locks the hulls alongside
##   and hauls them to BOARD_RANGE: the guns on the engaged side bear — and if the
##   whole battery faces the other way (a one-gun skiff), her crew runs that gun
##   round to the engaged side, so a locked action is never a dead FIRE.
##   Every hull's guns carry round, chain and grape loads (main._guns_for sets
##   "loads"); a gun run out with a load she was not built for keeps her barrel
##   and takes that load's fraction of hull damage (chain 0.25, grape 0.15).
##   The melee reuses scripts/combat/boarding.gd for the push meter and runs it
##   at BOARD_RATE; the round lands its own close-quarters casualties on both
##   sides (focused, not spread) so both crews thin out inside twenty seconds.
##   An enemy that strikes is beaten, not sunk: the action stays open with her
##   guns silent until take_prize() or scuttle() ends it ("prize" /
##   "scuttled"). A strike with a hull over STRIKE_HULL_MAX is a sound ship, so
##   no prize crew goes over the side and the action just ends — the frozen
##   balance suite drives exactly that case (chain-only fire, full hull) and
##   expects ended == "win" with the them_strikes event.
##   take_prize() RETURNS the gold instead of banking it: the player's purse
##   lives in Game.player (an autoload this leaf module must not import), so
##   main.gd / the screen pays the amount out. Only the goods are written into
##   the ship dict, into me_sim.ship["cargo"]. The captured hull gets
##   ship["captured"] = true and is never sunk.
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

# --- loads a hull's own guns can be run out with ---------------------------
## A round gun serving chain or grape keeps her barrel and takes a fraction of the
## hull damage: chain must not sink a ship (it is a rigging shot) and grape is a
## deck sweater, so both are priced off the gun's own damage rather than a second
## set of stats invented here.
const LOAD_CHAIN_DMG: float = 0.25
const LOAD_CHAIN_SAIL_MIN: float = 0.12
const LOAD_GRAPE_DMG: float = 0.15
const LOAD_GRAPE_CREW_MIN: float = 0.12

# --- enemy gunner -----------------------------------------------------------
const AI_INTERVAL: float = 1.0
const AI_GRAPE_CHANCE: float = 0.30
const AI_CHAIN_CHANCE: float = 0.50

# --- misc -------------------------------------------------------------------
const LOG_MAX: int = 32
const BOARD_DT: float = 0.25
const BOARD_CAP: float = 100.0

# --- volley stagger (wave 7) ------------------------------------------------
const STAGGER_TOTAL: float = 0.42

# --- grapple / melee (wave 7) ----------------------------------------------
const GRAPPLE_RANGE: float = 35.0
const BOARD_RATE: float = 2.0
const BOARD_WOUND_PERIOD: float = 0.9
const BOARD_WOUND_MAX: int = 6

# --- prize (wave 7) ---------------------------------------------------------
const STRIKE_HULL_MAX: float = 0.60
const PRISONER_PER_CABIN: int = 2
const PRISONER_CREW_DIV: float = 6.0
const RANSOM_BASE: float = 8.0
const RANSOM_TIER: float = 12.0
const PRIZE_BOUNTY_TIER2: float = 45.0
const PRIZE_BOUNTY_TIER: float = 40.0
const PRIZE_HOLD_BASE: float = 1.0
const PRIZE_HOLD_TIER: float = 1.5
const PRIZE_HOLD_SPLIT: float = 0.45
const PRIZE_HOLD_SPLIT_TIER: float = 0.12
const SCUTTLE_SHARE: float = 0.22
const GOODS_IDS: Array = ["rum", "sugar", "coffee", "tobacco", "cotton", "indigo", "silk", "wine"]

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

# --- wave 7: grapple, melee, prize -----------------------------------------
var _grappled: bool = false
var _struck: bool = false
var _prize_taken: bool = false
var _scuttled: bool = false
## The last settled prize, kept so the game loop can book it: take_prize() returns the haul
## to its caller (the battle screen), and the loop reads it back here instead of guessing.
var _last_prize: Dictionary = {}
var _boarding = null
var _board_t: float = 0.0
var _board_win: String = ""
var _board_wound_t: float = 0.0
var _wound_cursor: Dictionary = {SIDE_ME: 0, SIDE_THEM: 0}
## Volleys each side has loosed this action, counted per fire() accepted — hits or not.
## The tutorial's BROADSIDE step reads this (through main) instead of counting log lines,
## because a volley that misses writes no "Broadside lands" line at all.
var _volleys: Dictionary = {SIDE_ME: 0, SIDE_THEM: 0}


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
	_grappled = false
	_struck = false
	_prize_taken = false
	_scuttled = false
	_boarding = null
	_board_t = 0.0
	_board_win = ""
	_board_wound_t = 0.0
	_wound_cursor = {SIDE_ME: 0, SIDE_THEM: 0}
	_volleys = {SIDE_ME: 0, SIDE_THEM: 0}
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
	if _struck:
		# She has struck: nobody shoots a surrendered ship, and the prize must
		# survive until take_prize() / scuttle() decides her fate.
		res["reason"] = "struck"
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
	_volleys[side] = int(_volleys.get(side, 0)) + 1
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
	var guns: int = idx.size()
	for i in idx:
		var sim = _sim(side)
		var foe = _sim(foe_side)
		var raw_stats: Dictionary = _gun_stats(sim, i)
		var own_kind: String = _route_kind(String(raw_stats.get("kind", "round")))
		var stats: Dictionary = _loaded_stats(raw_stats, kind)
		var reload: float = maxf(float(stats.get("reload", 4.0)), 0.05)
		_timers[side][i] = reload
		var cannons: Array = sim.ship.get("cannons", [])
		if i >= 0 and i < cannons.size():
			var cannon: Dictionary = cannons[i]
			cannon["cooldown"] = reload
			cannon["loaded"] = false
		var shot_kind: String = own_kind if own_kind == kind else _route_kind(kind)
		# Volley stagger: the first ball leaves at once, the rest follow down
		# the deck, the last within STAGGER_TOTAL. Damage is already applied.
		var delay: float = 0.0
		if guns > 1:
			delay = STAGGER_TOTAL * float(shots.size()) / float(guns - 1)
		var shot: Dictionary = {
			"side": side,
			"kind": shot_kind,
			"hits": 0,
			"damage": 0.0,
			"range": _range,
			"ball": _ball(side),
			"crit": false,
			"gun": i,
			"delay": delay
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


## The stats a gun fires with under a chosen load. A gun run out with the shot she
## was built for keeps her own def (round, heated, mortar, swivel, a dedicated chain
## or grape gun). A gun carrying another load in her locker (see `_has_load`) keeps
## her barrel — range, reload, spread — and takes that load's effect: chain costs a
## quarter of the hull damage and tears canvas instead, grape a sixth and sweeps the
## deck. Without this a stock hull's round guns could never serve CHAIN or GRAPE,
## and both buttons answered "no_guns" on every player hull.
func _loaded_stats(stats: Dictionary, kind: String) -> Dictionary:
	if kind != "chain" and kind != "grape":
		return stats
	var base_dmg: float = float(stats.get("damage", 0.0))
	var out: Dictionary = stats.duplicate()
	match kind:
		"chain":
			out["damage"] = base_dmg * LOAD_CHAIN_DMG
			out["sail_damage"] = maxf(float(stats.get("sail_damage", 0.0)), LOAD_CHAIN_SAIL_MIN)
			out["crew_damage"] = 0.0
		"grape":
			out["damage"] = base_dmg * LOAD_GRAPE_DMG
			out["crew_damage"] = maxf(float(stats.get("crew_damage", 0.0)), LOAD_GRAPE_CREW_MIN)
			out["sail_damage"] = 0.0
	return out


## True when gun `index` on `side` can bear on the enemy. With no grapple
## every gun bears; once the ships are locked the irons sit on our starboard
## side and their port side, so those gunports are the ones run out — with one
## exception: a hull whose entire battery faces the OTHER way has nothing to
## run out, and her crew walks the gun round to the engaged side. Without that
## fallback a one-gun skiff (ShipSim alternates sides from port, so gun 0 is
## port) had no gun that could bear the moment the hulls locked, and FIRE was
## dead in exactly the state the tutorial's BROADSIDE step needs.
func _bears(side: String, index: int) -> bool:
	if not _grappled:
		return true
	var sim = _sim(side)
	if not _valid(sim):
		return false
	var cannons: Array = sim.ship.get("cannons", [])
	if index < 0 or index >= cannons.size():
		return false
	var facing: String = String((cannons[index] as Dictionary).get("side", ""))
	if facing == "":
		return true
	var want: String = "starboard" if side == SIDE_ME else "port"
	if facing == want:
		return true
	# No gun on the battery faces the engaged side at all: her crew runs one round.
	for c in cannons:
		if String((c as Dictionary).get("side", "")) == want:
			return false
	return true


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
		if not _bears(side, i):
			continue
		var stats: Dictionary = _gun_stats(sim, i)
		var dk: String = String(stats.get("kind", "round"))
		# A gun fired with the shot she is built for keeps her own stats; a gun that
		# carries the round/chain/grape loads in her locker (main._guns_for sets
		# "loads" on every hull's guns) can also be run out with another load. A
		# hull without "loads" behaves exactly as before: one gun, one kind.
		if not _kind_matches(dk, kind) and not _has_load(stats, kind):
			continue
		if kind == "grape" and _range >= GRAPE_MAX_RANGE:
			continue
		if kind == "chain" and _range <= CHAIN_MIN_RANGE:
			continue
		out.append(i)
	return out


## Does this gun carry `kind` as a load in her locker? The ship def's cannon dicts
## (main._guns_for) publish `loads: ["round", "chain", "grape"]`; a def with no such
## key carries only her own kind, which keeps hand-built fixtures and the balance
## suite's numbers exactly as they were.
func _has_load(stats: Dictionary, kind: String) -> bool:
	var raw: Variant = stats.get("loads", [])
	if not (raw is Array):
		return false
	for k in (raw as Array):
		if _route_kind(String(k)) == kind:
			return true
	return false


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


## Volleys this side has loosed this action (a fire() that was accepted, whether or
## not a ball found her mark). The tutorial's BROADSIDE step counts these through
## main._watch_duel, because the duel log only grows on a HIT.
func volleys(side: String) -> int:
	if side != SIDE_ME and side != SIDE_THEM:
		return 0
	return int(_volleys.get(side, 0))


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
		if not _struck:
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
	if _ended != "" or _struck:
		return
	var m_them: float = float(_morale[SIDE_THEM])
	if m_them < FLEE_MORALE and _rng.randf() < FLEE_RATE * dt:
		_ended = "fled"
		events.append("them_fled")
		_log_push("The enemy strikes off and runs.")
		return
	if m_them < STRIKE_MORALE and _rng.randf() < STRIKE_RATE * dt:
		events.append("them_strikes")
		if _hull_frac(SIDE_THEM) <= STRIKE_HULL_MAX:
			# Beaten and holed: she strikes and stays struck. The action stays
			# open (no firing at a surrendered ship) until take_prize() or
			# scuttle() decides what becomes of her.
			_struck = true
			_log_push("She strikes her colours — the prize is ours to take.")
		else:
			# A sound hull: the captain yields the action, not the ship. This
			# is the frozen behaviour the balance suite measures (chain-only
			# fire, full hull, ended == "win"), so it is left untouched.
			_ended = "win"
			_log_push("She strikes her colours and is let go — too sound to prize.")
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
		_struck = true
		_log_push("Boarded an empty hulk.")
		return {"ok": true, "reason": "", "winner": "win"}
	var def_crew: Array = deff.crew_alive()
	if def_crew.is_empty():
		_ended = "win"
		_struck = true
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
		_struck = true
		_log_push("We carry the deck — the prize is ours.")
	else:
		_log_push("The boarding party is beaten back.")
	return {"ok": true, "reason": "", "winner": winner}


# ------------------------------------------------- grapple and melee (wave 7) ----

## True when the two hulls can be lashed together: inside GRAPPLE_RANGE, both
## ships afloat, the action running and no lock already on.
func can_grapple() -> bool:
	if _grappled or _ended != "":
		return false
	if _range > GRAPPLE_RANGE:
		return false
	return _afloat(SIDE_ME) and _afloat(SIDE_THEM)


## Grapple her. Returns {"ok", "reason"} with reason ""|"ended"|"already"|
## "range"|"sunk". A successful lock hauls both hulls alongside (range drops to
## BOARD_RANGE) and only the guns on the engaged side can bear.
func grapple() -> Dictionary:
	if _ended != "":
		return {"ok": false, "reason": "ended"}
	if _grappled:
		return {"ok": false, "reason": "already"}
	if _range > GRAPPLE_RANGE:
		return {"ok": false, "reason": "range"}
	if not _afloat(SIDE_ME) or not _afloat(SIDE_THEM):
		return {"ok": false, "reason": "sunk"}
	_grappled = true
	_boarding = null
	_board_t = 0.0
	_board_win = ""
	_board_wound_t = 0.0
	_wound_cursor = {SIDE_ME: 0, SIDE_THEM: 0}
	_range = BOARD_RANGE
	_board_announced = true
	_pending.append("grappled")
	_log_push("Grappling irons out — the two hulls are locked together.")
	return {"ok": true, "reason": ""}


func grappled() -> bool:
	return _grappled


## One round of the melee on the locked deck. Call it with the screen's dt for
## as long as it answers active. The push meter is boarding.gd's own maths;
## the round adds close-quarters casualties on both sides.
## Returns {"active", "me": {"crew", "strength"}, "them": {"crew", "strength"},
##          "winner": ""|"me"|"them", "casualties": {"me", "them"},
##          "reason": ""|"ended"|"no_grapple"|"no_crew"}.
func boarding_round(dt: float) -> Dictionary:
	var before_me: int = _crew_n(SIDE_ME)
	var before_them: int = _crew_n(SIDE_THEM)
	var reason: String = ""
	var winner: String = _board_win
	if _ended != "":
		reason = "ended"
		if winner == "":
			winner = _winner_from_ended()
	elif not _grappled:
		reason = "no_grapple"
	elif before_me <= 0:
		reason = "no_crew"
	else:
		if _boarding == null and before_them <= 0:
			# Nobody left to hold the deck: the prize is carried without a fight.
			_boarding_won(SIDE_ME)
		if _boarding == null and _board_win == "":
			_boarding = Boarding.new(_crew_array(SIDE_ME), _crew_array(SIDE_THEM), 1.0, _rng.randi())
		if _boarding != null and _board_win == "" and dt > 0.0:
			_board_t += dt
			_board_wounds(dt)
			var res: Dictionary = _boarding.step(dt * BOARD_RATE)
			if not bool(res.get("active", false)):
				_boarding_won(SIDE_ME if String(res.get("winner", "")) == "attacker" else SIDE_THEM)
		winner = _board_win
	var after_me: int = _crew_n(SIDE_ME)
	var after_them: int = _crew_n(SIDE_THEM)
	return {
		"active": _grappled and _board_win == "" and _ended == "",
		"me": {"crew": after_me, "strength": _push_strength(0)},
		"them": {"crew": after_them, "strength": _push_strength(1)},
		"winner": winner,
		"casualties": {
			"me": maxi(0, before_me - after_me),
			"them": maxi(0, before_them - after_them)
		},
		"reason": reason
	}


## The deck is decided. A carried deck is a prize — she strikes, the action
## stays open and take_prize() / scuttle() settles it. A repulsed board loses
## the action outright, as board() always did.
func _boarding_won(side: String) -> void:
	if _board_win != "":
		return
	_board_win = side
	_board_t = 0.0
	_grappled = false
	if side == SIDE_ME:
		_struck = true
		_pending.append("deck_carried")
		_log_push("We carry the deck — the prize is ours.")
	else:
		_ended = "lose"
		_pending.append("boarded_back")
		_log_push("The boarding party is beaten back.")


## Close-quarters casualties: one man on each side goes down every
## BOARD_WOUND_PERIOD while the irons hold. The hurt is focused (the same man
## until he drops) so both crews visibly thin out instead of all bleeding a
## little, which is what settles a melee inside twenty seconds.
func _board_wounds(dt: float) -> void:
	_board_wound_t += dt
	var n: int = mini(int(_board_wound_t / BOARD_WOUND_PERIOD), BOARD_WOUND_MAX)
	if n <= 0:
		return
	_board_wound_t -= float(n) * BOARD_WOUND_PERIOD
	if _board_wound_t < 0.0:
		_board_wound_t = 0.0
	for _k in range(n):
		_wound_focus(SIDE_ME)
		_wound_focus(SIDE_THEM)


func _wound_focus(side: String) -> void:
	var crew: Array = _crew_array(side)
	var n: int = crew.size()
	if n <= 0:
		return
	var start: int = int(_wound_cursor.get(side, 0)) % n
	for k in range(n):
		var i: int = (start + k) % n
		var member: Dictionary = crew[i]
		if float(member.get("health", 1.0)) <= 0.0:
			continue
		member["health"] = maxf(
			0.0,
			float(member.get("health", 1.0)) - _rng.randf_range(Boarding.CAS_MIN, Boarding.CAS_MAX)
		)
		if float(member["health"]) <= 0.0:
			_wound_cursor[side] = (i + 1) % n
		return


func _crew_array(side: String) -> Array:
	var sim = _sim(side)
	if not _valid(sim):
		return []
	return sim.crew_alive()


func _crew_n(side: String) -> int:
	return _crew_array(side).size()


## Push strength of one side, straight out of boarding.gd's own numbers.
func _push_strength(index: int) -> float:
	if _boarding == null:
		return 0.0
	var s: Array = _boarding.strengths()
	if index < 0 or index >= s.size():
		return 0.0
	return float(s[index])


func _winner_from_ended() -> String:
	if _ended == "win":
		return SIDE_ME
	if _ended == "lose":
		return SIDE_THEM
	return ""


# ------------------------------------------------------ surrender and prize ----

## The enemy captain's nerve, 0..1 — the same number state() publishes.
func enemy_morale() -> float:
	return float(_morale.get(SIDE_THEM, MORALE_START))


## True once the enemy has struck her colours and can be taken as a prize.
func enemy_strikes() -> bool:
	return _struck


## Prisoners the prize can be made to carry: her def's prisoner_cap, else two
## per cabin, else a sixth of her crew_max.
func prisoner_cap() -> int:
	var def: Dictionary = def_for(SIDE_THEM)
	if def.is_empty():
		return 0
	var direct = def.get("prisoner_cap", null)
	if typeof(direct) == TYPE_INT or typeof(direct) == TYPE_FLOAT:
		return maxi(0, int(direct))
	var sp = def.get("spaces", {})
	if sp is Dictionary and (sp as Dictionary).has("cabins"):
		return maxi(0, int((sp as Dictionary)["cabins"]) * PRISONER_PER_CABIN)
	return maxi(1, int(round(float(def.get("crew_max", 1)) / PRISONER_CREW_DIV)))


## Take the prize. Refused unless enemy_strikes().
##
##   {"ok", "reason", "gold", "goods", "crew_taken", "ransom", "ship_def", "text"}
##
##   goods       [{"id", "qty"}] — already in me_sim.ship["cargo"]
##   crew_taken  [{"id", "name", "ransom"}] — men taken off her deck
##   gold        RETURNED, not banked: the purse is Game.player (an autoload
##               this leaf module must not import), so the caller pays it out.
##   The captured hull gets ship["captured"] = true and is never sunk; the duel
##   ends as "prize".
func take_prize() -> Dictionary:
	var res: Dictionary = {
		"ok": false,
		"reason": "",
		"gold": 0.0,
		"goods": [],
		"crew_taken": [],
		"ransom": 0.0,
		"ship_def": String(them_def.get("id", "")),
		"text": ""
	}
	if _prize_taken:
		res["reason"] = "taken"
		res["text"] = "The prize is already ours."
		return res
	if _scuttled:
		res["reason"] = "scuttled"
		res["text"] = "There is nothing left of her to take."
		return res
	if not _struck:
		res["reason"] = "no_surrender"
		res["text"] = "She has not struck her colours."
		return res
	if not _valid(them_sim) or not _valid(me_sim):
		res["reason"] = "no_prize"
		res["text"] = "There is no prize to take."
		return res
	if _sunk(SIDE_THEM):
		res["reason"] = "sunk"
		res["text"] = "She went down before the boats could reach her."
		return res
	var def: Dictionary = def_for(SIDE_THEM)
	var tier: int = maxi(0, int(def.get("tier", 1)))
	var cargo_cap: float = maxf(float(def.get("cargo", 0.0)), 0.0)
	var hull_max: float = maxf(float(def.get("hull", 0.0)), 0.0)
	var gold: float = _prize_gold(tier, cargo_cap, hull_max, _rng.randf_range(0.92, 1.08))
	var goods: Array = _prize_goods(tier, cargo_cap)
	var taken: Dictionary = _take_prisoners()
	# the hold comes across: what she carried is ours now
	var hold = me_sim.ship.get("cargo", {})
	var my_hold: Dictionary = hold if hold is Dictionary else {}
	for g in goods:
		var entry: Dictionary = g
		var gid: String = String(entry.get("id", ""))
		my_hold[gid] = float(my_hold.get(gid, 0.0)) + maxf(float(entry.get("qty", 0.0)), 0.0)
	me_sim.ship["cargo"] = my_hold
	# she is a prize now, not a wreck
	var them_ship: Dictionary = them_sim.ship
	them_ship["captured"] = true
	them_ship["sunk"] = false
	them_ship["sinking"] = false
	them_ship["fire"] = 0.0
	them_ship["gold"] = 0.0
	them_ship["cargo"] = {}
	_prize_taken = true
	_grappled = false
	_ended = "prize"
	_pending.append("prize")
	var text: String = _prize_text(gold, goods, (taken["crew"] as Array).size(), float(taken["ransom"]))
	res["ok"] = true
	res["gold"] = gold
	res["goods"] = goods
	res["crew_taken"] = taken["crew"]
	res["ransom"] = taken["ransom"]
	res["text"] = text
	_log_push(text)
	_last_prize = res.duplicate(true)
	return res


## The haul the loop books after a "prize" ending (empty until a prize is taken).
func last_prize() -> Dictionary:
	return _last_prize.duplicate(true)


## The prize money scales with the hull's tier and hold, never a constant:
##   bounty = 45 * tier^2 + 40 * tier + min(hull * 0.1, 25 * tier)
##   hold   = cargo * (1 + 1.5 * tier)
## A tier-1 sloop brings ~140 gold, a tier-4 frigate ~1400.
func _prize_gold(tier: int, cargo_cap: float, hull_max: float, jitter: float) -> float:
	var t: float = float(maxi(tier, 0))
	var bounty: float = PRIZE_BOUNTY_TIER2 * t * t + PRIZE_BOUNTY_TIER * t
	bounty += minf(hull_max * 0.1, 25.0 * t)
	var hold: float = cargo_cap * (PRIZE_HOLD_BASE + PRIZE_HOLD_TIER * t)
	return roundf(maxf(bounty + hold, 0.0) * jitter)


## Her cargo in kind when she carries any, otherwise a hold's worth of trade
## goods scaled by her cargo capacity and tier.
func _prize_goods(tier: int, cargo_cap: float) -> Array:
	var out: Array = []
	var sim = _sim(SIDE_THEM)
	if _valid(sim):
		var src = sim.ship.get("cargo", {})
		if src is Dictionary and not (src as Dictionary).is_empty():
			var ids: Array = (src as Dictionary).keys()
			ids.sort()
			for id in ids:
				var qty: float = float((src as Dictionary)[id])
				if qty > 0.0:
					out.append({"id": String(id), "qty": qty})
	if out.is_empty() and cargo_cap > 0.0:
		var n: int = clampi(int(round(cargo_cap / 20.0)), 1, 3)
		var scale: float = PRIZE_HOLD_SPLIT + PRIZE_HOLD_SPLIT_TIER * float(maxi(tier, 0))
		for _i in range(n):
			var gid: String = String(GOODS_IDS[_rng.randi_range(0, GOODS_IDS.size() - 1)])
			var raw: float = cargo_cap / float(n) * scale * _rng.randf_range(0.8, 1.2)
			out.append({"id": gid, "qty": roundf(maxf(raw, 0.5) * 10.0) / 10.0})
	return _merge_goods(out)


func _merge_goods(list: Array) -> Array:
	var order: Array = []
	var sums: Dictionary = {}
	for g in list:
		var entry: Dictionary = g
		var gid: String = String(entry.get("id", ""))
		if gid == "":
			continue
		if not sums.has(gid):
			order.append(gid)
			sums[gid] = 0.0
		sums[gid] = float(sums[gid]) + maxf(float(entry.get("qty", 0.0)), 0.0)
	var out: Array = []
	for gid in order:
		if float(sums[gid]) > 0.0:
			out.append({"id": gid, "qty": float(sums[gid])})
	return out


## Up to prisoner_cap() men come off her deck with a price on their heads.
func _take_prisoners() -> Dictionary:
	var out: Dictionary = {"crew": [], "ransom": 0.0}
	var cap: int = prisoner_cap()
	var sim = _sim(SIDE_THEM)
	if not _valid(sim) or cap <= 0:
		return out
	var alive: Array = sim.crew_alive()
	var n: int = mini(cap, alive.size())
	var taken: Array = []
	var refs: Array = []
	var total: float = 0.0
	for i in range(n):
		var member: Dictionary = alive[i]
		var ransom: float = _ransom(member)
		taken.append({
			"id": String(member.get("id", "")),
			"name": String(member.get("name", "")),
			"ransom": ransom
		})
		refs.append(member)
		total += ransom
	out["crew"] = taken
	out["ransom"] = roundf(total)
	if refs.is_empty():
		return out
	var kept: Array = []
	for m in (sim.ship.get("crew", []) as Array):
		var gone: bool = false
		for r in refs:
			if is_same(m, r):
				gone = true
				break
		if not gone:
			kept.append(m)
	sim.ship["crew"] = kept
	return out


func _ransom(member: Dictionary) -> float:
	var tier: int = maxi(0, int(def_for(SIDE_THEM).get("tier", 1)))
	var skills: Dictionary = member.get("skills", {})
	var fighter: float = clampf(float(skills.get("fighter", 0.0)), 0.0, 1.0)
	var rank: float = 1.0 + 0.8 * fighter
	return roundf((RANSOM_BASE + RANSOM_TIER * float(tier)) * rank * _rng.randf_range(0.9, 1.1))


func _prize_text(gold: float, goods: Array, prisoners: int, ransom: float) -> String:
	var text: String = "%s strikes her colours: %d gold" % [_name(SIDE_THEM), int(round(gold))]
	if not goods.is_empty():
		var lots: int = goods.size()
		text += ", %d lot%s of goods" % [lots, "" if lots == 1 else "s"]
	if prisoners > 0:
		text += ", %d prisoner%s worth %d gold in ransom" % [
			prisoners, "" if prisoners == 1 else "s", int(round(ransom))
		]
	return text + "."


## Burn or scuttle a struck prize we do not want. Nothing goes into the hold;
## only what can be got off her before she goes down — SCUTTLE_SHARE of the
## prize money. Returns {"ok", "reason", "gold", "text"}; the duel ends as
## "scuttled".
func scuttle() -> Dictionary:
	var res: Dictionary = {"ok": false, "reason": "", "gold": 0.0, "text": ""}
	if _scuttled:
		res["reason"] = "scuttled"
		res["text"] = "She is already on the bottom."
		return res
	if _prize_taken:
		res["reason"] = "taken"
		res["text"] = "She is our prize — take her, do not burn her."
		return res
	if not _struck:
		res["reason"] = "no_surrender"
		res["text"] = "She has not struck her colours."
		return res
	if not _valid(them_sim):
		res["reason"] = "no_prize"
		res["text"] = "There is no prize to burn."
		return res
	var def: Dictionary = def_for(SIDE_THEM)
	var tier: int = maxi(0, int(def.get("tier", 1)))
	var cargo_cap: float = maxf(float(def.get("cargo", 0.0)), 0.0)
	var hull_max: float = maxf(float(def.get("hull", 0.0)), 0.0)
	var salvage: float = roundf(_prize_gold(tier, cargo_cap, hull_max, 1.0) * SCUTTLE_SHARE)
	var them_ship: Dictionary = them_sim.ship
	them_ship["sunk"] = true
	them_ship["sinking"] = false
	them_ship["hull"] = 0.0
	them_ship["fire"] = 0.0
	them_ship["cargo"] = {}
	them_ship["captured"] = false
	_scuttled = true
	_grappled = false
	_ended = "scuttled"
	_pending.append("scuttled")
	var text: String = "The prize is fired and scuttled — %d gold got off her." % int(round(salvage))
	res["ok"] = true
	res["gold"] = salvage
	res["text"] = text
	res["goods"] = []
	res["crew_taken"] = []
	_log_push(text)
	_last_prize = res.duplicate(true)
	return res


# ----------------------------------------------------------------- state ----

func state() -> Dictionary:
	return {
		"range": _range,
		"me": _side_state(SIDE_ME),
		"them": _side_state(SIDE_THEM),
		"ended": _ended,
		"log": _log.duplicate(),
		"grappled": _grappled,
		"strikes": _struck,
		"prize": _prize_taken,
		"volleys": {"me": int(_volleys.get(SIDE_ME, 0)), "them": int(_volleys.get(SIDE_THEM, 0))},
		"boarding": {
			"active": _grappled and _board_win == "" and _ended == "",
			"winner": _board_win,
			"me": _crew_n(SIDE_ME),
			"them": _crew_n(SIDE_THEM)
		}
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


## Afloat: not sunk, not going down, hull still above the waterline.
func _afloat(side: String) -> bool:
	var sim = _sim(side)
	if not _valid(sim):
		return false
	var ship: Dictionary = sim.ship
	if bool(ship.get("sunk", false)) or bool(ship.get("sinking", false)):
		return false
	return float(ship.get("hull", 0.0)) > 0.0


## Hull as a fraction of hull_max, 0..1.
func _hull_frac(side: String) -> float:
	var sim = _sim(side)
	if not _valid(sim):
		return 0.0
	var ship: Dictionary = sim.ship
	return clampf(float(ship.get("hull", 0.0)) / maxf(float(ship.get("hull_max", 1.0)), 0.001), 0.0, 1.0)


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
