extends RefCounted
## Seeded whaling loop for Plunder Tides — pure rules model.
##
## No Node, no autoload, no class_name, no print, no global RNG. Construct with
##   var w = Whaling.new(seed); w.setup({"length": 18.0, "speed_kn": 3.5,
##                                      "tryworks": 1, "ship": ship_dict})
## then drive it with step(dt) and the verbs below. Everything the model needs
## is in the arguments, so tests preload it directly and the game shell stays out
## of the rules. A second instance with the same seed and the same dt sequence
## produces the same events, the same state and the same yield.
##
## The whale (a right-whale type, scripts/render/whale.gd draws her):
##   cruise                       under way, submerged, not hittable
##   surface (20..40 s)           at the surface every 60..180 s, hittable
##   dive   (6 s)                 the sound she takes after a surface
##   harpooned                    fast to the boat, towing it, striking back
##   sound  (10..18 s)            deep dive under the tow, lines may part
##   dead                         killed, ready for processing()
##
## Harpoon (historically a two-man irons-and-line shot from a whaleboat):
##   lands only inside HARPOON_RANGE (90 m) and only from a boat doing <= 4 kn.
##   A faster approach spooks her: she sounds at once and runs at 1.35x speed.
##   90 m and not 25 m: the sea-side pod manager keeps a whale in flee whenever a
##   boat is inside 60 m (SPOOK_DEAD_DIST), whatever the speed, so a 25 m shot could
##   never be reached by a boat without spooking her first (measured: 761 s at 40 m,
##   ironed=false). 90 m puts the shot outside the 60 m dead ring and inside the
##   140 m band a slow approach (<= 4 kn) does not spook.
##   Each harpoon deals damage and adds 0.25 of tow drag (capped at 3 harpoons,
##   so the penalty never exceeds 0.75). She needs 3..5 harpoons, or 2 lance
##   thrusts once fast to her. A fastened whale fights back: strike() rolls
##   against the crew and can stove a boat (hull 8..18, crew injury 1..3).
##   If she dives three times and shakes off every harpoon she escapes.
##
## Cutting the lines (the way out of a fight that has gone wrong): once an iron is
## in her the boat is tied to a two-ton animal that tows it and strikes back, so
## the crew can take an axe to the line instead of waiting her out. Reachable from
## the game: CUT [X] (every line) and CUT ONE [V] (the newest iron) in main.gd.
##   cut_line()  cuts every iron, she sounds, and the boat pays for it: the gear
##               and the hands are all over the deck, so speed_factor drops to
##               CUT_PENALTY_FLOOR (0.15) and works back to 1.0 linearly over
##               CUT_PENALTY_TIME (4 s). No iron is driven home: her kill count
##               does not move and no carcass is paid for.
##   cut_one()   cuts only the newest iron, keeps the rest, she surges for
##               CUT_BURST_TIME (0.5 s) at CUT_BURST_MULT (1.35x) and the tow
##               penalty steps back one iron (0.25 of drag).
##   A cut whale is provoked for PROVOKED_TIME (30 s): strike_chance() carries
##   PROVOKED_STRIKE_BONUS (+0.15) and she comes up on a shorter surface clock
##   (PROVOKED_SURFACE_MIN..MAX instead of 60..180 s). Provocation never touches
##   her health, so a patient boat can still kill her afterwards.
##
## Payoff: processing() renders keel oil, baleen, bone and meat, scaled by body
## length and by the ship's tryworks (0..2). A full whale is always more than a
## skiff can hold (HOLD_FLOOR = 12 units), so the player chooses between cargo
## and prize. The goods ids are keel_oil / baleen / whale_bone / whale_meat.

const CRUISE := "cruise"
const SURFACE := "surface"
const DIVE := "dive"
const HARPOONED := "harpooned"
const SOUND := "sound"
const DEAD := "dead"
const STATES: Array = [CRUISE, SURFACE, DIVE, HARPOONED, SOUND, DEAD]

# --- surfacing cycle ---------------------------------------------------------
const SURFACE_EVERY_MIN := 60.0
const SURFACE_EVERY_MAX := 180.0
const SURFACE_DUR_MIN := 20.0
const SURFACE_DUR_MAX := 40.0
const DIVE_DUR := 6.0
const SOUND_MIN := 10.0
const SOUND_MAX := 18.0

# --- harpoon ----------------------------------------------------------------
## 90 m, not 25 m: the pod manager's dead-spook ring is 60 m at any speed, so a 25 m
## shot was unreachable (see the file header).
const HARPOON_RANGE := 90.0
const HARPOON_SPEED_MAX := 4.0
const HARPOON_CD := 6.5
const FLEE_MULT := 1.35
const FLEE_TIME := 20.0
const TOW_PER_HARPOON := 0.25
const TOW_CAP_HARPOONS := 3
const MAX_ATTACHED := 5

# --- lethal damage ----------------------------------------------------------
const HITS_MIN := 3
const HITS_MAX := 5
const HIT_DMG_MIN := 9.6
const HIT_DMG_MAX := 10.4
const HP_PER_HIT := 10.0
const HP_SLACK := 3.0
const LANCE_RANGE := 10.0
const LANCE_CD := 4.0

# --- the whale strikes back -------------------------------------------------
const STRIKE_CHANCE := 0.68
const STRIKE_HULL_MIN := 8
const STRIKE_HULL_MAX := 18
const STRIKE_CREW_MIN := 1
const STRIKE_CREW_MAX := 3
const STRIKE_CD_MIN := 5.0
const STRIKE_CD_MAX := 9.0

# --- cutting the lines ------------------------------------------------------
const CUT_PENALTY_FLOOR := 0.15     # speed_factor the instant the knife goes in
const CUT_PENALTY_TIME := 4.0       # seconds to work back to 1.0, linearly
const CUT_BURST_MULT := 1.35        # she surges when one line parts
const CUT_BURST_TIME := 0.5
const PROVOKED_TIME := 30.0         # a cut whale is angry for this long
const PROVOKED_STRIKE_BONUS := 0.15
const PROVOKED_SURFACE_MIN := 25.0  # she comes up sooner while provoked
const PROVOKED_SURFACE_MAX := 55.0

# --- escape -----------------------------------------------------------------
const ESCAPE_DIVES := 3
const SHAKE_CHANCE := 0.55
const SOUND_SHAKE_CHANCE := 0.35

# --- payoff -----------------------------------------------------------------
const HOLD_FLOOR := 12
const BASE_OIL_PER_M := 0.66
const BASE_BALEEN_PER_M := 0.27
const BASE_BONE_PER_M := 0.40
const BASE_MEAT_PER_M := 0.34
const TRYWORKS_MULT := [1.0, 1.30, 1.60]
const TRYWORKS_OIL_BONUS := 0.10
const GOOD_OIL := "keel_oil"
const GOOD_BALEEN := "baleen"
const GOOD_BONE := "whale_bone"
const GOOD_MEAT := "whale_meat"

const TRYWORKS_L1: Array = ["tryworks", "try_pot", "tryworks_basic", "tryworks_1"]
const TRYWORKS_L2: Array = ["tryworks_2", "tryworks_advanced", "double_tryworks"]

var _rng := RandomNumberGenerator.new()
var _seed: int = 1
var _t: float = 0.0
var _state: String = CRUISE
var _timer: float = 0.0
var _length: float = 16.0
var _speed_kn: float = 4.5
var _tryworks: int = 0
var _hits_to_kill: int = 3
var _hp_max: float = 27.0
var _hp: float = 27.0
var _attached: int = 0
var _hits_taken: int = 0
var _lances: int = 0
var _dives: int = 0
var _strikes: int = 0
var _ever_harpooned: bool = false
var _dead: bool = false
var _escaped: bool = false
var _flee_t: float = 0.0
var _burst_t: float = 0.0
var _cut_t: float = 0.0
var _provoked_t: float = 0.0
var _angry_next: bool = false
var _harpoon_cd: float = 0.0
var _lance_cd: float = 0.0
var _strike_cd: float = 0.0
var _surf_dur: float = 0.0
var _next_interval: float = 90.0
var _pending: Array = []


func _init(p_seed: int = 7717) -> void:
	setup({"seed": p_seed})


## Resets the whale. opts: seed, length (12..22 m), speed_kn (approach speed),
## tryworks (0..2) or ship (Dictionary, upgrades read by tryworks_level()).
func setup(opts: Dictionary = {}) -> void:
	var s: int = int(opts.get("seed", _seed))
	_seed = maxi(s, 1)
	_rng.seed = _seed
	_t = 0.0
	_state = CRUISE
	_attached = 0
	_hits_taken = 0
	_lances = 0
	_dives = 0
	_strikes = 0
	_ever_harpooned = false
	_dead = false
	_escaped = false
	_flee_t = 0.0
	_burst_t = 0.0
	_cut_t = 0.0
	_provoked_t = 0.0
	_angry_next = false
	_harpoon_cd = 0.0
	_lance_cd = 0.0
	_strike_cd = 0.0
	_pending = []
	# The default length draw happens whether or not the caller passes one: the
	# stream must be advanced by exactly one value here or every later draw of a
	# given seed shifts. finite_or() only replaces a broken value, it never draws.
	var raw_len: float = float(opts.get("length", _rng.randf_range(12.0, 22.0)))
	var raw_kn: float = float(opts.get("speed_kn", 4.5))
	_length = clampf(finite_or(raw_len, 16.0), 12.0, 22.0)
	_speed_kn = maxf(finite_or(raw_kn, 4.5), 0.0)
	_tryworks = 0
	if opts.has("tryworks"):
		_tryworks = clampi(int(opts["tryworks"]), 0, 2)
	elif opts.has("ship") and opts["ship"] is Dictionary:
		_tryworks = tryworks_level(opts["ship"])
	_hits_to_kill = _rng.randi_range(HITS_MIN, HITS_MAX)
	_hp_max = float(_hits_to_kill) * HP_PER_HIT - HP_SLACK
	_hp = _hp_max
	_surf_dur = _rng.randf_range(SURFACE_DUR_MIN, SURFACE_DUR_MAX)
	_next_interval = _rng.randf_range(SURFACE_EVERY_MIN, SURFACE_EVERY_MAX)
	_timer = _next_interval


# ------------------------------------------------------------------ main clock

## Advances the whale. Returns the events that happened during this step:
## [{"type": "surface"|"dive"|"sound"|"harpoon"|"lance"|"strike"|"shake"|
##   "lost"|"escape"|"dead"|"flee"|"cut"|"cut_one", "t": float, ...}].
## A cut carries {"iron_index", "remaining"} so the shell can log how many lines
## are still in her and mark the irons it dropped.
func step(dt: float) -> Array:
	var events: Array = []
	if _pending.size() > 0:
		events.append_array(_pending)
		_pending = []
	# A NaN or infinite frame must not poison _t and every timer behind it: the
	# queued events still go out, the clock simply does not move.
	if not is_finite(dt) or dt <= 0.0:
		return events
	_t += dt
	_harpoon_cd = maxf(0.0, _harpoon_cd - dt)
	_lance_cd = maxf(0.0, _lance_cd - dt)
	_strike_cd = maxf(0.0, _strike_cd - dt)
	_flee_t = maxf(0.0, _flee_t - dt)
	_burst_t = maxf(0.0, _burst_t - dt)
	_cut_t = maxf(0.0, _cut_t - dt)
	_provoked_t = maxf(0.0, _provoked_t - dt)
	if _dead or _escaped:
		return events
	_timer -= dt
	if not is_finite(_timer):
		_timer = 0.0
	match _state:
		CRUISE:
			if _timer <= 0.0:
				_enter_surface(events)
		SURFACE:
			if _timer <= 0.0:
				_enter_dive(events)
		DIVE:
			if _timer <= 0.0:
				_leave_dive(events)
		HARPOONED:
			if _timer <= 0.0:
				_enter_sound(events)
		SOUND:
			if _timer <= 0.0:
				_leave_sound(events)
	return events


## Advances in fixed slices; convenience for the game shell and the tests.
func advance(seconds: float, dt: float = 0.1) -> Array:
	var events: Array = []
	if not is_finite(seconds) or seconds <= 0.0:
		return events
	var left: float = seconds
	var step_dt: float = maxf(dt, 0.001) if is_finite(dt) else 0.1
	step_dt = clampf(step_dt, 0.001, 1.0)
	while left > 0.0001:
		var d: float = minf(step_dt, left)
		events.append_array(step(d))
		left -= d
		if _dead or _escaped:
			break
	return events


# ----------------------------------------------------------------------- verbs

## Side-effect-free check of whether a harpoon could land right now.
func can_harpoon(range_m: float, speed_kn: float) -> Dictionary:
	if _dead:
		return {"ok": false, "reason": "dead"}
	if _escaped:
		return {"ok": false, "reason": "escaped"}
	if not is_finite(range_m) or not is_finite(speed_kn):
		return {"ok": false, "reason": "bad_input"}
	if _state == DIVE or _state == SOUND:
		return {"ok": false, "reason": "sounding"}
	if _state == CRUISE:
		return {"ok": false, "reason": "submerged"}
	if range_m > HARPOON_RANGE:
		return {"ok": false, "reason": "out_of_range"}
	if speed_kn > HARPOON_SPEED_MAX:
		return {"ok": false, "reason": "too_fast"}
	if _harpoon_cd > 0.0:
		return {"ok": false, "reason": "reloading"}
	return {"ok": true, "reason": "ready"}


## One harpoon from the boat. range_m is the gap to the whale, speed_kn the
## boat's speed over ground. A fast approach spooks her off (event "flee").
func harpoon(range_m: float, speed_kn: float) -> Dictionary:
	var gate: Dictionary = can_harpoon(range_m, speed_kn)
	var reason: String = str(gate["reason"])
	if reason == "too_fast":
		_flee()
		return {"ok": false, "reason": "too_fast", "fled": true,
			"speed_factor": speed_factor(), "state": _state}
	if not bool(gate["ok"]):
		return {"ok": false, "reason": reason, "fled": false,
			"state": _state}
	var dmg: float = _rng.randf_range(HIT_DMG_MIN, HIT_DMG_MAX)
	_hp -= dmg
	_hits_taken += 1
	_attached = mini(_attached + 1, MAX_ATTACHED)
	_ever_harpooned = true
	_harpoon_cd = HARPOON_CD
	_strike_cd = 0.0
	_pending.append({"type": "harpoon", "t": _t, "damage": dmg,
		"attached": _attached})
	if _hp <= 0.0:
		_kill()
	else:
		_state = HARPOONED
	return {"ok": true, "reason": "hit", "damage": dmg, "attached": _attached,
		"harpoons": _hits_taken, "dead": _dead, "state": _state,
		"tow": tow_factor()}


## Lance thrust at a fast whale. Needs a harpoon in her and <= 10 m; two
## thrusts finish her.
func lance(range_m: float) -> Dictionary:
	if _dead:
		return {"ok": false, "reason": "dead", "dead": true}
	if _escaped:
		return {"ok": false, "reason": "escaped", "dead": false}
	if not is_finite(range_m):
		return {"ok": false, "reason": "bad_input", "dead": false}
	if _attached <= 0:
		return {"ok": false, "reason": "not_fastened", "dead": false}
	if range_m > LANCE_RANGE:
		return {"ok": false, "reason": "out_of_range", "dead": false}
	if _state == SOUND or _state == DIVE:
		return {"ok": false, "reason": "sounding", "dead": false}
	if _lance_cd > 0.0:
		return {"ok": false, "reason": "reloading", "dead": false}
	var dmg: float = _hp_max * 0.5 + 0.01
	_hp -= dmg
	_lances += 1
	_lance_cd = LANCE_CD
	_pending.append({"type": "lance", "t": _t, "damage": dmg})
	if _hp <= 0.0:
		_kill()
	return {"ok": true, "reason": "hit", "damage": dmg, "dead": _dead,
		"lances": _lances, "state": _state}


## The fastened whale lashes back. Only while fast and at the surface.
func strike() -> Dictionary:
	if _dead:
		return {"ok": false, "reason": "dead"}
	if _escaped:
		return {"ok": false, "reason": "escaped"}
	if _attached <= 0:
		return {"ok": false, "reason": "not_fastened"}
	if _state == SOUND or _state == DIVE:
		return {"ok": false, "reason": "sounding"}
	if _state != HARPOONED:
		return {"ok": false, "reason": "not_fastened"}
	if _strike_cd > 0.0:
		return {"ok": false, "reason": "cooldown"}
	_strikes += 1
	_strike_cd = _rng.randf_range(STRIKE_CD_MIN, STRIKE_CD_MAX)
	var chance: float = strike_chance()
	if not strike_lands(_rng.randf(), provoked()):
		_pending.append({"type": "strike", "t": _t, "hit": false,
			"hull": 0, "crew": 0, "chance": chance})
		return {"ok": false, "reason": "miss", "hull": 0, "crew": 0,
			"chance": chance}
	var hull: int = _rng.randi_range(STRIKE_HULL_MIN, STRIKE_HULL_MAX)
	var crew: int = _rng.randi_range(STRIKE_CREW_MIN, STRIKE_CREW_MAX)
	_pending.append({"type": "strike", "t": _t, "hit": true, "hull": hull,
		"crew": crew, "chance": chance})
	return {"ok": true, "reason": "hit", "hull": hull, "crew": crew,
		"chance": chance, "strikes": _strikes}


# ---------------------------------------------------------------- cutting loose

## Can a line be cut right now? Only when an iron is in her and she is up; a
## sounding whale has the line under her and the crew cannot get at it.
func can_cut() -> Dictionary:
	if _dead:
		return {"ok": false, "reason": "dead", "attached": _attached,
			"state": _state}
	if _escaped:
		return {"ok": false, "reason": "escaped", "attached": _attached,
			"state": _state}
	if _attached <= 0:
		return {"ok": false, "reason": "no iron", "attached": 0, "state": _state}
	if _state == SOUND or _state == DIVE:
		return {"ok": false, "reason": "already sounding",
			"attached": _attached, "state": _state}
	return {"ok": true, "reason": "ready", "attached": _attached, "state": _state}


## Axe every line at once: she sounds, and the boat pays for it. The cut costs the
## speed (CUT_PENALTY_FLOOR -> 1.0 over CUT_PENALTY_TIME), nothing is driven home,
## and she is provoked for PROVOKED_TIME. This is the way out of a lost fight.
func cut_line() -> Dictionary:
	var gate: Dictionary = can_cut()
	if not bool(gate["ok"]):
		return {"ok": false, "reason": String(gate["reason"]), "cut": 0,
			"iron_index": -1, "remaining": _attached, "attached": _attached,
			"state": _state, "speed_factor": speed_factor()}
	var n: int = _attached
	var index: int = n - 1
	_attached = 0
	_cut_t = CUT_PENALTY_TIME
	_burst_t = 0.0
	_provoked_t = PROVOKED_TIME
	_angry_next = true
	_state = SOUND
	_timer = _rng.randf_range(SOUND_MIN, SOUND_MAX)
	_pending.append({"type": "cut", "t": _t, "iron_index": index, "remaining": 0,
		"count": n, "speed_factor": speed_factor(), "state": _state})
	_pending.append({"type": "sound", "t": _t, "dur": _timer, "from": "cut"})
	return {"ok": true, "reason": "cut", "cut": n, "iron_index": index,
		"remaining": 0, "attached": 0, "state": _state,
		"speed_factor": speed_factor(), "provoked": true}


## Axe only the newest iron. The rest stay fast, so the tow improves by one step,
## and she surges for CUT_BURST_TIME at CUT_BURST_MULT before the lines settle.
## A cut is still a cut: she is provoked for PROVOKED_TIME all the same, because
## a line parted in her flank is not a kindness.
func cut_one() -> Dictionary:
	var gate: Dictionary = can_cut()
	if not bool(gate["ok"]):
		return {"ok": false, "reason": String(gate["reason"]), "cut": 0,
			"iron_index": -1, "remaining": _attached, "attached": _attached,
			"state": _state, "speed_factor": speed_factor()}
	var index: int = _attached - 1
	_attached -= 1
	_burst_t = CUT_BURST_TIME
	_provoked_t = PROVOKED_TIME
	_angry_next = true
	_pending.append({"type": "cut_one", "t": _t, "iron_index": index,
		"remaining": _attached, "tow": tow_factor(),
		"speed_factor": speed_factor()})
	return {"ok": true, "reason": "cut_one", "cut": 1, "iron_index": index,
		"remaining": _attached, "attached": _attached, "tow": tow_factor(),
		"state": _state, "burst": CUT_BURST_TIME,
		"speed_factor": speed_factor(), "provoked": true}


## Renders the carcass. Only a dead whale yields; idempotent on purpose.
func processing(tryworks: int = -1) -> Dictionary:
	if not _dead:
		return {"ok": false, "reason": "alive", "oil": 0, "baleen": 0, "bone": 0,
			"meat": 0, "total": 0, "length": _length,
			"tryworks": _tryworks, "goods": {}}
	var level: int = _tryworks if tryworks < 0 else clampi(tryworks, 0, 2)
	return yield_for(_length, level)


## Static preview so a port screen can show the prize before the kill.
static func yield_for(length_m: float, tryworks: int = 0) -> Dictionary:
	var level: int = clampi(tryworks, 0, 2)
	var mult: float = float(TRYWORKS_MULT[level])
	length_m = finite_or(length_m, 16.0)
	var scale: float = length_m / 16.0
	var oil_f: float = length_m * BASE_OIL_PER_M * mult \
		* (1.0 + TRYWORKS_OIL_BONUS * float(level))
	var baleen_f: float = length_m * BASE_BALEEN_PER_M * mult
	var bone_f: float = length_m * BASE_BONE_PER_M * mult
	var meat_f: float = length_m * BASE_MEAT_PER_M * mult
	var oil: int = maxi(1, roundi(oil_f))
	var baleen: int = maxi(1, roundi(baleen_f))
	var bone: int = maxi(1, roundi(bone_f))
	var meat: int = maxi(1, roundi(meat_f))
	var total: int = oil + baleen + bone + meat
	return {
		"ok": true, "reason": "rendered", "oil": oil, "baleen": baleen,
		"bone": bone, "meat": meat, "total": total, "length": length_m,
		"tryworks": level, "scale": scale, "mult": mult,
		"holds_skiff": total >= HOLD_FLOOR,
		"goods": {GOOD_OIL: oil, GOOD_BALEEN: baleen, GOOD_BONE: bone,
			GOOD_MEAT: meat}
	}


# ------------------------------------------------------------------- read side

func state() -> String:
	return _state


func time() -> float:
	return _t


func seed() -> int:
	return _seed


func length() -> float:
	return _length


func tryworks() -> int:
	return _tryworks


func hits_to_kill() -> int:
	return _hits_to_kill


func hp() -> float:
	return _hp


func hp_max() -> float:
	return _hp_max


func attached() -> int:
	return _attached


func harpoons() -> int:
	return _hits_taken


func lances() -> int:
	return _lances


func dives() -> int:
	return _dives


func strikes() -> int:
	return _strikes


func dead() -> bool:
	return _dead


func escaped() -> bool:
	return _escaped


func harpoon_cd() -> float:
	return _harpoon_cd


func tow_factor() -> float:
	return 1.0 - TOW_PER_HARPOON * float(mini(_attached, TOW_CAP_HARPOONS))


## 1.0 normally, 1.35 while she runs from a fast approach.
func flee_factor() -> float:
	return FLEE_MULT if _flee_t > 0.0 else 1.0


## 1.35 while she surges after a single line is cut (0.5 s).
func burst_factor() -> float:
	return CUT_BURST_MULT if _burst_t > 0.0 else 1.0


## The axe's cost: CUT_PENALTY_FLOOR the instant the line is cut, working back to
## 1.0 linearly over CUT_PENALTY_TIME. 1.0 when no cut is in progress.
func cut_factor() -> float:
	if _cut_t <= 0.0:
		return 1.0
	var k: float = clampf(1.0 - _cut_t / CUT_PENALTY_TIME, 0.0, 1.0)
	return lerpf(CUT_PENALTY_FLOOR, 1.0, k)


## True while a cut whale is angry: she strikes harder and surfaces sooner.
func provoked() -> bool:
	return _provoked_t > 0.0


func provoked_time() -> float:
	return _provoked_t


func cut_time() -> float:
	return _cut_t


## The chance one strike has to land: the base, plus PROVOKED_STRIKE_BONUS while
## a cut is still fresh in her.
func strike_chance() -> float:
	return STRIKE_CHANCE + (PROVOKED_STRIKE_BONUS if provoked() else 0.0)


## Does one strike roll land? Published so the HUD can price the risk and so the
## bonus is checkable at its exact boundary instead of over a lucky seed.
static func strike_lands(roll: float, is_provoked: bool) -> bool:
	if not is_finite(roll):
		return false
	var chance: float = STRIKE_CHANCE \
		+ (PROVOKED_STRIKE_BONUS if is_provoked else 0.0)
	return roll <= chance


## What the boat actually makes good: tow drag times the whale's own run, the
## surge after a single cut and the axe's cost after a full cut.
func speed_factor() -> float:
	return tow_factor() * flee_factor() * burst_factor() * cut_factor()


func effective_speed(kn: float) -> float:
	if not is_finite(kn):
		return 0.0
	return kn * speed_factor()


## Seconds until she is due up again: 60..180 s, or 25..55 s while provoked.
func next_interval() -> float:
	return _next_interval


func info() -> Dictionary:
	return {
		"state": _state, "t": _t, "timer": _timer, "length": _length,
		"hp": _hp, "hp_max": _hp_max, "hits_to_kill": _hits_to_kill,
		"harpoons": _hits_taken, "attached": _attached, "lances": _lances,
		"dives": _dives, "dead": _dead, "escaped": _escaped,
		"tow": tow_factor(), "speed_factor": speed_factor(),
		"tryworks": _tryworks,
		"provoked": provoked(), "provoked_t": _provoked_t,
		"strike_chance": strike_chance(), "cut_t": _cut_t,
		"cut_factor": cut_factor(), "burst": burst_factor(),
		"next_interval": _next_interval, "can_cut": bool(can_cut()["ok"])
	}


## NaN/inf guard for anything that comes in over a wire or out of a save: a
## broken number falls back to a sane one instead of poisoning the state.
static func finite_or(value: float, fallback: float) -> float:
	return value if is_finite(value) else fallback


## Upgrade readout: explicit "tryworks" int wins, else the fitted upgrade ids.
static func tryworks_level(ship: Dictionary) -> int:
	if ship == null:
		return 0
	if ship.has("tryworks"):
		var raw: Variant = ship["tryworks"]
		if raw is int or raw is float:
			return clampi(int(raw), 0, 2)
	var level: int = 0
	var fitted: Variant = ship.get("upgrades", [])
	if fitted is Array:
		for id in (fitted as Array):
			var s: String = str(id)
			if TRYWORKS_L2.has(s):
				level = maxi(level, 2)
			elif TRYWORKS_L1.has(s):
				level = maxi(level, 1)
	return level


# ---------------------------------------------------------------- transitions

func _enter_surface(events: Array) -> void:
	_surf_dur = _rng.randf_range(SURFACE_DUR_MIN, SURFACE_DUR_MAX)
	_state = HARPOONED if _attached > 0 else SURFACE
	_timer = _surf_dur
	events.append({"type": "surface", "t": _t, "dur": _surf_dur})


## 60..180 s normally, 25..55 s while a cut is still fresh: one draw either way,
## so the seeded stream does not shift when she is provoked. A cut also banks one
## angry interval (_angry_next), because the dive that follows the cut usually
## happens after the 30 s window has run out.
func _roll_surface_interval() -> float:
	var angry: bool = provoked() or _angry_next
	_angry_next = false
	if angry:
		return _rng.randf_range(PROVOKED_SURFACE_MIN, PROVOKED_SURFACE_MAX)
	return _rng.randf_range(SURFACE_EVERY_MIN, SURFACE_EVERY_MAX)


func _enter_dive(events: Array) -> void:
	_state = DIVE
	_timer = DIVE_DUR
	_dives += 1
	var shook: bool = false
	if _attached > 0 and _rng.randf() < SHAKE_CHANCE:
		_attached -= 1
		shook = true
		events.append({"type": "shake", "t": _t, "attached": _attached})
	if _attached == 0 and _ever_harpooned and shook:
		events.append({"type": "lost", "t": _t})
	_next_interval = _roll_surface_interval()
	events.append({"type": "dive", "t": _t, "dives": _dives, "shook": shook,
		"attached": _attached})


func _leave_dive(events: Array) -> void:
	if _ever_harpooned and _attached == 0 and _dives >= ESCAPE_DIVES:
		_escaped = true
		_state = CRUISE
		_timer = 9999.0
		events.append({"type": "escape", "t": _t, "dives": _dives})
		return
	if _attached > 0:
		_state = HARPOONED
		_timer = _rng.randf_range(SURFACE_DUR_MIN, SURFACE_DUR_MAX)
		events.append({"type": "surface", "t": _t, "dur": _timer,
			"from": "dive"})
		return
	_state = CRUISE
	_timer = maxf(_next_interval - _surf_dur - DIVE_DUR, 10.0)
	events.append({"type": "cruise", "t": _t, "gap": _timer})


func _enter_sound(events: Array) -> void:
	_state = SOUND
	_timer = _rng.randf_range(SOUND_MIN, SOUND_MAX)
	if _attached > 0 and _rng.randf() < SOUND_SHAKE_CHANCE:
		_attached -= 1
		events.append({"type": "shake", "t": _t, "attached": _attached})
	events.append({"type": "sound", "t": _t, "dur": _timer})


func _leave_sound(events: Array) -> void:
	if _attached > 0:
		_state = HARPOONED
		_timer = _rng.randf_range(SURFACE_DUR_MIN, SURFACE_DUR_MAX)
		events.append({"type": "surface", "t": _t, "dur": _timer,
			"from": "sound"})
	else:
		_state = SURFACE
		_timer = _rng.randf_range(SURFACE_DUR_MIN, SURFACE_DUR_MAX)
		events.append({"type": "surface", "t": _t, "dur": _timer,
			"from": "sound"})


func _flee() -> void:
	_flee_t = FLEE_TIME
	_pending.append({"type": "flee", "t": _t, "mult": FLEE_MULT})
	if _state != DIVE:
		_state = DIVE
		_timer = DIVE_DUR
		_dives += 1
		_pending.append({"type": "dive", "t": _t, "dives": _dives,
			"shook": false, "attached": _attached, "flee": true})


func _kill() -> void:
	_hp = 0.0
	_dead = true
	_state = DEAD
	_timer = 0.0
	_pending.append({"type": "dead", "t": _t})
