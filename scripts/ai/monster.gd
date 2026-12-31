extends RefCounted
## Plunder Tides — sea monster AI.
##
## A deep-water ambusher. It lurks below while the player is far off, breaks the
## surface at 140 m, then hunts and reports attack intent (the caller applies the
## damage; fire is always false). Three hits and it sounds, diving away for good.
## It never swims onto land: the next heading is probed with ctx["is_land"].
##
## Pure leaf module: state in ctx["state"], own RandomNumberGenerator, no prints.

const LURK_RANGE: float = 140.0
const MAX_HITS: int = 3
const WANDER_SPEED: float = 0.6

var _rng := RandomNumberGenerator.new()
var _fallback_state: Dictionary = {}


func _init(p_seed: int = 1) -> void:
	_rng.seed = p_seed


func think(dt: float, ctx: Dictionary) -> Dictionary:
	dt = maxf(dt, 0.0)
	var st: Dictionary = _state(ctx)
	var self_ship: Dictionary = ctx.get("self", {})
	var player: Dictionary = ctx.get("player", {})
	var pos: Vector2 = _ship_pos(self_ship)
	var heading: float = float(self_ship.get("heading", 0.0))
	var player_pos: Vector2 = _ship_pos(player)
	var dist: float = float(ctx.get("distance", 999999.0 if player.is_empty() else pos.distance_to(player_pos)))

	var hits: int = int(st.get("damage_taken", ctx.get("damage_taken", 0)))
	if hits >= MAX_HITS:
		st["damage_taken"] = hits
		var away: Vector2 = _heading_vec(heading).rotated(PI)
		if not player.is_empty():
			away = pos - player_pos
			if away.length_squared() < 0.000001:
				away = _heading_vec(heading).rotated(PI)
			away = _avoid_land(pos, away, ctx)
		if not bool(st.get("spent", false)):
			st["spent"] = true
			st["submerged_t"] = 0.0
			var dive: Dictionary = _result(
				"retreat", 1.0, _turn_toward(heading, away), pos + away * 260.0
			)
			dive["message"] = "Harpooned and bleeding, the beast sounds and is gone."
			return dive
		st["submerged_t"] = float(st.get("submerged_t", 0.0)) + dt
		if player.is_empty():
			return _lurk(pos, heading, ctx)
		var gone: Dictionary = _result("retreat", 1.0, _turn_toward(heading, away), pos + away * 260.0)
		gone["message"] = "The wounded shape sinks into the deep."
		return gone

	if player.is_empty():
		return _wander(dt, st, pos, heading, ctx)

	st["damage_taken"] = hits
	if dist > LURK_RANGE:
		st["emerged"] = false
		return _lurk(pos, heading, ctx)

	if not bool(st.get("emerged", false)):
		st["emerged"] = true
		st["emerge_t"] = 0.0
		var desired: Vector2 = _avoid_land(pos, player_pos - pos, ctx)
		var breach: Dictionary = _result("emerge", 0.45, _turn_toward(heading, desired), player_pos)
		breach["message"] = "The sea boils — something vast breaks the surface."
		return breach

	st["emerge_t"] = float(st.get("emerge_t", 0.0)) + dt
	var aim: Vector2 = _avoid_land(pos, player_pos - pos, ctx)
	var atk: Dictionary = _result("attack", 1.0, _turn_toward(heading, aim), player_pos)
	atk["message"] = "It comes again, all teeth and thrown water."
	return atk


# ------------------------------------------------------------------ pieces --

func _lurk(pos: Vector2, heading: float, ctx: Dictionary) -> Dictionary:
	var res: Dictionary = _result("lurk", 0.0, 0.0, pos)
	res["message"] = "The water is too quiet."
	return res


func _wander(dt: float, st: Dictionary, pos: Vector2, heading: float, ctx: Dictionary) -> Dictionary:
	var t: float = float(st.get("wander_t", 0.0)) - dt
	if t <= 0.0:
		t = _rng.randf_range(3.0, 7.0)
		st["wander_heading"] = _rng.randf_range(-PI, PI)
	st["wander_t"] = t
	var dir: Vector2 = _heading_vec(float(st.get("wander_heading", 0.0)))
	dir = _avoid_land(pos, dir, ctx)
	var res: Dictionary = _result("wander", WANDER_SPEED, _turn_toward(heading, dir), pos + dir * 200.0)
	res["message"] = "Something moves beneath the swell, circling."
	return res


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


func _avoid_land(pos: Vector2, dir: Vector2, ctx: Dictionary) -> Vector2:
	if not ctx.has("is_land"):
		return dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	var fn: Variant = ctx["is_land"]
	if not (fn is Callable):
		return dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	var land: Callable = fn
	if not land.is_valid():
		return dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	var base: Vector2 = dir.normalized() if dir.length_squared() > 0.000001 else Vector2.RIGHT
	if not _blocked(land, pos, base):
		return base

	if ctx.has("to_open_water"):
		var to_water: Variant = ctx["to_open_water"]
		if to_water is Callable:
			var open_fn: Callable = to_water
			var ow: Variant = open_fn.call(pos)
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
