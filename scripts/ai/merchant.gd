extends RefCounted
## Plunder Tides — merchant AI.
##
## A merchant is a prize, not a fighter: it runs from anything that looks like
## trouble, and only strikes its colours when it is cornered and the player's
## name is famous enough to make resistance pointless. It never sails onto land.
##
## Pure leaf module: state lives in ctx["state"], randomness in this object's own
## RandomNumberGenerator, no autoloads and no prints.

const FLEE_RANGE: float = 260.0
const CORNER_DIST: float = 70.0
const CORNER_SPEED: float = 2.0
const SURRENDER_RENOWN: int = 250
const WARSHIP_TIER: int = 4

var _def: Dictionary
var _rng := RandomNumberGenerator.new()
var _fallback_state: Dictionary = {}


func _init(p_def: Dictionary = {}, rng_seed: int = 1) -> void:
	_def = p_def if p_def != null else {}
	_rng.seed = rng_seed


func think(dt: float, ctx: Dictionary) -> Dictionary:
	dt = maxf(dt, 0.0)
	var st: Dictionary = _state(ctx)
	var self_ship: Dictionary = ctx.get("self", {})
	var player: Dictionary = ctx.get("player", {})
	var pos: Vector2 = _ship_pos(self_ship)
	var heading: float = float(self_ship.get("heading", 0.0))
	var speed: float = float(self_ship.get("speed", 0.0))

	if player.is_empty():
		st["panicked"] = false
		st["panic_t"] = maxf(0.0, float(st.get("panic_t", 0.0)) - dt)
		return _patrol(pos, heading, ctx, 0.45)

	var player_pos: Vector2 = _ship_pos(player)
	var dist: float = float(ctx.get("distance", pos.distance_to(player_pos)))
	var hostile: bool = _is_hostile(ctx, player)

	if hostile and dist <= FLEE_RANGE:
		st["panicked"] = true
		st["panic_t"] = float(st.get("panic_t", 0.0)) + dt
	else:
		st["panic_t"] = maxf(0.0, float(st.get("panic_t", 0.0)) - dt * 0.5)
		if float(st["panic_t"]) <= 0.05:
			st["panicked"] = false

	if dist < CORNER_DIST and speed < CORNER_SPEED:
		var renown: int = int(ctx.get("player_renown", 0))
		if renown >= SURRENDER_RENOWN:
			st["panicked"] = true
			st["surrendered"] = true
			var strike: Dictionary = _result("surrender", 0.0, 0.0, pos)
			strike["surrender"] = true
			strike["message"] = "The merchant strikes her colours and waits, helpless."
			return strike

	var away: Vector2 = pos - player_pos
	if away.length_squared() < 0.000001:
		away = _heading_vec(heading).rotated(PI)
	away = away.normalized()

	if hostile and dist <= FLEE_RANGE:
		var desired: Vector2 = _avoid_land(pos, away, ctx)
		var target: Vector2 = pos + desired * 220.0
		var res: Dictionary = _result("flee", 1.0 if dist < 220.0 else 0.85, _turn_toward(heading, desired), target)
		if dist < CORNER_DIST and speed < CORNER_SPEED:
			res["message"] = "No quarter is offered, so the crew rows for their lives."
		else:
			res["message"] = "The merchant crowds on sail and runs for open water."
		return res

	return _patrol(pos, heading, ctx, 0.45)


# ------------------------------------------------------------------ pieces --

func _patrol(pos: Vector2, heading: float, ctx: Dictionary, throttle: float) -> Dictionary:
	var dir: Vector2 = _avoid_land(pos, _heading_vec(heading), ctx)
	var res: Dictionary = _result("patrol", throttle, _turn_toward(heading, dir), pos + dir * 180.0)
	res["message"] = "A merchantman plods along her lane."
	return res


func _is_hostile(ctx: Dictionary, player: Dictionary) -> bool:
	if bool(ctx.get("player_hostile", false)):
		return true
	if bool(ctx.get("player_warship", false)) or bool(player.get("warship", false)):
		return true
	var def_id: String = String(player.get("def_id", ""))
	if def_id.begins_with("naval_") or def_id.begins_with("frigate") \
			or def_id.begins_with("line_") or def_id.begins_with("flagship"):
		return true
	var tier: Variant = ctx.get("player_tier", player.get("tier", 0))
	if tier is String:
		return String(tier).to_lower() in ["frigate", "ship_of_the_line", "warship", "admiral"]
	return int(tier) >= WARSHIP_TIER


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


## Keep the hull out of the shallows. The first legal direction wins; if the
## caller supplied to_open_water that is preferred, otherwise the flee vector is
## fanned out until a free heading is found.
func _avoid_land(pos: Vector2, dir: Vector2, ctx: Dictionary) -> Vector2:
	if not ctx.has("is_land"):
		return dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	var fn: Variant = ctx["is_land"]
	if not (fn is Callable) or not (fn as Callable).is_valid():
		return dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	var land: Callable = fn
	var base: Vector2 = dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT

	if not _blocked(land, pos, base):
		return base

	if ctx.has("to_open_water"):
		var to_water: Variant = ctx["to_open_water"]
		if to_water is Callable and (to_water as Callable).is_valid():
			var ow: Variant = (to_water as Callable).call(pos)
			if ow is Vector2 and (ow as Vector2).distance_to(pos) > 1.0:
				var open_dir: Vector2 = ((ow as Vector2) - pos).normalized()
				if not _blocked(land, pos, open_dir):
					return open_dir

	var offsets: Array = [
		0.45, -0.45, 0.8, -0.8, 1.15, -1.15, 1.55, -1.55,
		2.0, -2.0, 2.5, -2.5, PI
	]
	for off in offsets:
		var cand: Vector2 = base.rotated(float(off))
		if not _blocked(land, pos, cand):
			return cand
	return base.rotated(PI * 0.5)


func _blocked(land: Callable, pos: Vector2, dir: Vector2) -> bool:
	if bool(land.call(pos + dir * 12.0)):
		return true
	if bool(land.call(pos + dir * 35.0)):
		return true
	if bool(land.call(pos + dir * 70.0)):
		return true
	return false


func _state(ctx: Dictionary) -> Dictionary:
	if ctx.has("state") and ctx["state"] is Dictionary:
		return ctx["state"]
	return _fallback_state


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
