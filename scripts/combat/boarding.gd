extends RefCounted
## Plunder Tides — boarding push resolution.
##
## Two crews grapple; each side has a 0..1 "push" meter. Strength comes from
## alive head count, mean fighter skill, mean morale and the attacker bonus.
## The stronger side drains the weaker side's meter; once a meter drops under
## 0.15 that side breaks and the fight is over. Casualties (health -> 0) shrink
## the loser's head count, which accelerates the collapse.
##
## Deterministic for a given seed: jitter and casualty picks come from this
## object's own RandomNumberGenerator, never the global randf() state.
## Crew dictionaries are mutated in place (health), crew with health 0 keep
## their slot until the caller removes them.

const BREAK: float = 0.15
const DRAIN: float = 0.05
const JITTER_PERIOD: float = 0.25
const CAS_PERIOD: float = 1.5
const CAS_THRESHOLD: float = 0.55
const CAS_MIN: float = 0.20
const CAS_MAX: float = 0.40
const TIME_CAP: float = 90.0

var _att_crew: Array = []
var _def_crew: Array = []
var _bonus: float = 1.0
var _att_meter: float = 1.0
var _def_meter: float = 1.0
var _winner: String = ""
var _t: float = 0.0
var _cas_t: float = 0.0
var _jitter_t: float = 0.0
var _att_jitter: float = 1.0
var _def_jitter: float = 1.0
var _rng := RandomNumberGenerator.new()


func _init(attacker_crew: Array, defender_crew: Array, attacker_bonus: float = 1.0, p_seed: int = 424242) -> void:
	_att_crew = attacker_crew if attacker_crew != null else []
	_def_crew = defender_crew if defender_crew != null else []
	_bonus = maxf(attacker_bonus, 0.0)
	_rng.seed = p_seed
	var a: float = _push(_att_crew, _bonus)
	var d: float = _push(_def_crew, 1.0)
	if a <= 0.0 or d <= 0.0:
		# Nobody to push with: an empty (or wiped) boarding party cannot take
		# the deck. Both empty -> the defender keeps the ship.
		_winner = "attacker" if (a > 0.0 and d <= 0.0) else "defender"


## Strength of one side: heads, fighter skill, morale, bonus.
func _push(crew: Array, bonus: float) -> float:
	var n: float = 0.0
	var fsum: float = 0.0
	var msum: float = 0.0
	for m in crew:
		var member: Dictionary = m
		if float(member.get("health", 1.0)) <= 0.0:
			continue
		n += 1.0
		var skills: Dictionary = member.get("skills", {})
		fsum += clampf(float(skills.get("fighter", 0.0)), 0.0, 1.5)
		msum += clampf(float(member.get("morale", 0.7)), 0.0, 1.0)
	if n <= 0.0:
		return 0.0
	var skill: float = fsum / n
	var morale: float = msum / n
	return n * (0.45 + skill) * (0.55 + 0.45 * morale) * bonus


## One tick of the push. Returns the frozen contract dict:
## {"active": bool, "attacker": float, "defender": float, "winner": String}.
func step(dt: float) -> Dictionary:
	if _winner != "":
		return _result(false)
	if dt <= 0.0:
		return _result(true)
	_t += dt
	_jitter_t -= dt
	if _jitter_t <= 0.0:
		_jitter_t = JITTER_PERIOD
		_att_jitter = _rng.randf_range(0.75, 1.25)
		_def_jitter = _rng.randf_range(0.75, 1.25)
	var a: float = _push(_att_crew, _bonus)
	var d: float = _push(_def_crew, 1.0)
	if a <= 0.0 or d <= 0.0:
		_finish_by_strength(a, d)
		return _result(false)
	var total: float = a + d
	_att_meter = clampf(_att_meter - DRAIN * (d / total) * _att_jitter * dt, 0.0, 1.0)
	_def_meter = clampf(_def_meter - DRAIN * (a / total) * _def_jitter * dt, 0.0, 1.0)
	_casualty(dt)
	if _winner == "":
		_check_break()
	return _result(_winner == "")


func _casualty(dt: float) -> void:
	_cas_t += dt
	if _cas_t < CAS_PERIOD:
		return
	_cas_t = 0.0
	var weaker_is_attacker: bool = _att_meter < _def_meter
	if minf(_att_meter, _def_meter) > CAS_THRESHOLD:
		return
	var crew: Array = _att_crew if weaker_is_attacker else _def_crew
	_wound_one(crew)


func _wound_one(crew: Array) -> void:
	var n: int = crew.size()
	if n <= 0:
		return
	var start: int = _rng.randi_range(0, n - 1)
	for k in range(n):
		var member: Dictionary = crew[(start + k) % n]
		if float(member.get("health", 1.0)) <= 0.0:
			continue
		member["health"] = maxf(
			0.0,
			float(member.get("health", 1.0)) - _rng.randf_range(CAS_MIN, CAS_MAX)
		)
		return


func _check_break() -> void:
	var a: float = _push(_att_crew, _bonus)
	var d: float = _push(_def_crew, 1.0)
	if a <= 0.0 or d <= 0.0:
		_finish_by_strength(a, d)
		return
	if _att_meter < BREAK and _def_meter < BREAK:
		_winner = "attacker" if _att_meter >= _def_meter else "defender"
		return
	if _att_meter < BREAK:
		_winner = "defender"
		return
	if _def_meter < BREAK:
		_winner = "attacker"
		return
	if _t >= TIME_CAP:
		_winner = "attacker" if _att_meter >= _def_meter else "defender"


func _finish_by_strength(a: float, d: float) -> void:
	if a > 0.0 and d <= 0.0:
		_winner = "attacker"
	elif d > 0.0 and a <= 0.0:
		_winner = "defender"
	elif a >= d:
		_winner = "attacker"
	else:
		_winner = "defender"
	if _winner == "attacker":
		_att_meter = maxf(_att_meter, BREAK + 0.05)
	else:
		_def_meter = maxf(_def_meter, BREAK + 0.05)


func _result(active: bool) -> Dictionary:
	return {
		"active": active,
		"attacker": _att_meter,
		"defender": _def_meter,
		"winner": _winner
	}


## Current push strengths (for UI bars / debug), same numbers step() uses.
func strengths() -> Array:
	return [_push(_att_crew, _bonus), _push(_def_crew, 1.0)]


func winner() -> String:
	return _winner


func elapsed() -> float:
	return _t
