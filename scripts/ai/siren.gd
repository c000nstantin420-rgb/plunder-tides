extends RefCounted
## Plunder Tides — siren AI.
##
## A siren sings when prey is within 300 m. The song pulls at the helm and, over
## time, tempts low-charisma crew over the side. Deserters are rate-limited to
## two per ten seconds. A hit breaks the song and the siren vanishes; so does a
## siren that has had no prey for twenty seconds.
##
## Call think(dt, ctx) once per frame. lure(dt, ctx) is exposed for callers that
## only want the song tick; do not call both with the same dt or the song is
## counted twice.
##
## Pure leaf module: no autoloads, no prints, own RandomNumberGenerator.

const LURE_RANGE: float = 300.0
const MAX_DESERTERS_WINDOW: int = 2
const WINDOW: float = 10.0
const NO_PREY_LIMIT: float = 20.0
const MAX_RATE: float = 0.2  # two deserters per ten seconds

var _rng := RandomNumberGenerator.new()
var _fallback_state: Dictionary = {}
var _last_state: Dictionary = {}


func _init(p_seed: int = 1) -> void:
	_rng.seed = p_seed


func think(dt: float, ctx: Dictionary) -> Dictionary:
	dt = maxf(dt, 0.0)
	var st: Dictionary = _state(ctx)
	var self_ship: Dictionary = ctx.get("self", {})
	var player: Dictionary = ctx.get("player", {})
	var pos: Vector2 = _ship_pos(self_ship)
	var player_pos: Vector2 = _ship_pos(player)
	var dist: float = float(ctx.get("distance", 999999.0 if player.is_empty() else pos.distance_to(player_pos)))

	var song: Dictionary = lure(dt, ctx)
	var pull: float = float(song.get("pull", 0.0))
	var deserters: int = int(song.get("deserters", 0))

	if bool(st.get("gone", false)):
		var hollow: Dictionary = _result("lurk", 0.0, 0.0, pos)
		var song_msg: String = String(song.get("message", ""))
		hollow["message"] = song_msg if song_msg.contains("sinks") \
			else "Only the echo of a song is left."
		hollow["pull"] = 0.0
		hollow["deserters"] = 0
		return hollow

	if bool(st.get("repelled", false)):
		var away: Vector2 = pos - player_pos
		if away.length_squared() < 0.000001:
			away = _heading_vec(float(self_ship.get("heading", 0.0))).rotated(PI)
		var h: float = float(self_ship.get("heading", 0.0))
		var res: Dictionary = _result("retreat", 1.0, _turn_toward(h, away), pos + away * 300.0)
		res["message"] = String(song.get("message", "The song breaks."))
		res["pull"] = 0.0
		res["deserters"] = 0
		return res

	if player.is_empty() or dist > LURE_RANGE:
		var wait: Dictionary = _result("lurk", 0.0, 0.0, pos)
		wait["message"] = String(song.get("message", "The siren waits beneath the swell."))
		wait["pull"] = pull
		wait["deserters"] = deserters
		return wait

	var lure_res: Dictionary = _result("lure", 0.0, 0.0, player_pos)
	lure_res["message"] = String(song.get("message", "A wordless song curls over the water."))
	lure_res["pull"] = pull
	lure_res["deserters"] = deserters
	return lure_res


## The song tick: pull 0..1, new deserters this tick, and flavour text.
func lure(dt: float, ctx: Dictionary) -> Dictionary:
	dt = maxf(dt, 0.0)
	var st: Dictionary = _state(ctx)
	var self_ship: Dictionary = ctx.get("self", {})
	var player: Dictionary = ctx.get("player", {})
	var pos: Vector2 = _ship_pos(self_ship)
	var player_pos: Vector2 = _ship_pos(player)
	var dist: float = float(ctx.get("distance", 999999.0 if player.is_empty() else pos.distance_to(player_pos)))

	if int(st.get("damage_taken", ctx.get("damage_taken", 0))) >= 1:
		if not bool(st.get("repelled", false)):
			st["repelled"] = true

	if bool(st.get("gone", false)) or bool(st.get("repelled", false)):
		return {"pull": 0.0, "deserters": 0, "message": "The song breaks."}

	if player.is_empty() or dist > LURE_RANGE:
		st["in_range_t"] = 0.0
		st["no_prey_t"] = float(st.get("no_prey_t", 0.0)) + dt
		if float(st["no_prey_t"]) >= NO_PREY_LIMIT:
			st["gone"] = true
			st["vanished"] = true
			return {"pull": 0.0, "deserters": 0, "message": "The siren sinks beneath the waves."}
		return {"pull": 0.0, "deserters": 0, "message": "The siren waits beneath the swell."}

	st["no_prey_t"] = 0.0
	st["in_range_t"] = float(st.get("in_range_t", 0.0)) + dt

	var charisma: float = _crew_charisma(ctx)
	var proximity: float = clampf(1.0 - dist / LURE_RANGE, 0.0, 1.0)
	var charm: float = clampf(1.3 - 0.8 * charisma, 0.25, 1.0)
	var ramp: float = clampf(float(st["in_range_t"]) / 6.0, 0.2, 1.0)
	var pull: float = clampf(proximity * charm * (0.45 + 0.55 * ramp), 0.0, 1.0)

	# Low charisma is the vulnerability. The rate itself is capped at two heads
	# per ten seconds; a ten-second window is also enforced explicitly.
	var base: float = clampf((0.55 - charisma) / 0.45, 0.0, 1.0)
	var rate: float = MAX_RATE * base * ramp
	st["desert_acc"] = float(st.get("desert_acc", 0.0)) + rate * dt
	st["window_t"] = float(st.get("window_t", 0.0)) + dt
	if float(st["window_t"]) >= WINDOW:
		st["window_t"] = fmod(float(st["window_t"]), WINDOW)
		st["window_n"] = 0

	var n: int = int(floor(float(st["desert_acc"]) + 0.0001))
	if n > 0:
		st["desert_acc"] = float(st["desert_acc"]) - float(n)
		var room: int = MAX_DESERTERS_WINDOW - int(st.get("window_n", 0))
		if room < 0:
			room = 0
		n = mini(n, room)
		if n > 0:
			st["window_n"] = int(st.get("window_n", 0)) + n

	var msg: String = "A wordless song curls over the water."
	if n > 0:
		msg = "The song takes %d of them over the side." % n
	elif pull > 0.55:
		msg = "The helm wanders; the crew stares at the water."
	return {"pull": pull, "deserters": n, "message": msg}


# ------------------------------------------------------------------ pieces --

func _crew_charisma(ctx: Dictionary) -> float:
	if ctx.has("crew_skill"):
		return clampf(float(ctx["crew_skill"]), 0.0, 1.0)
	var player: Dictionary = ctx.get("player", {})
	var crew: Array = player.get("crew", [])
	var total: float = 0.0
	var n: int = 0
	for m in crew:
		if not (m is Dictionary):
			continue
		var skills: Dictionary = m.get("skills", {})
		total += clampf(float(skills.get("charisma", 0.0)), 0.0, 1.0)
		n += 1
	if n == 0:
		return 0.5
	return total / float(n)


func vanished() -> bool:
	return bool(_last_state.get("gone", false))


func is_gone() -> bool:
	return vanished()


func _ship_pos(ship: Dictionary) -> Vector2:
	var p: Variant = ship.get("pos", Vector2.ZERO)
	return p if p is Vector2 else Vector2.ZERO


func _heading_vec(h: float) -> Vector2:
	return Vector2(cos(h), sin(h))


func _turn_toward(heading: float, desired: Vector2) -> float:
	if desired.length_squared() < 0.000001:
		return 0.0
	var diff: float = wrapf(desired.angle() - heading, -PI, PI)
	return clampf(diff / (PI * 0.5), -1.0, 1.0)


func _state(ctx: Dictionary) -> Dictionary:
	if ctx.has("state") and ctx["state"] is Dictionary:
		_last_state = ctx["state"]
		return _last_state
	_last_state = _fallback_state
	return _last_state


func _result(mode: String, throttle: float, turn: float, target: Vector2) -> Dictionary:
	return {
		"mode": mode,
		"throttle": clampf(throttle, 0.0, 1.0),
		"turn": clampf(turn, -1.0, 1.0),
		"target": target,
		"fire": false,
		"surrender": false,
		"message": ""
	}
