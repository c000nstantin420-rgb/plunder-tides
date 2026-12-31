extends RefCounted
## Plunder Tides — navy AI and hunter-fleet composition.
##
## The navy is the escalation pressure: it chases the player, tries to hold a
## killing distance of roughly 120..200 m on the broadside, closes to board when
## the player lets it get to 45 m, and backs off when its own hull is nearly
## gone (admirals never back off). High regional heat shrinks the stand-off band
## so the fleet presses harder. A navy ship will not follow a pirate into a
## pirate haven.
##
## fleet_for() picks the strongest tier whose wanted_min is reached; region heat
## can pull a tier forward by at most three wanted points, never change identity.
##
## Pure leaf module: no autoloads, no prints, own RandomNumberGenerator.

const TIER_ORDER: Array = ["watch", "cutter", "hunter", "squadron", "admiral"]
const TIER_RANK: Dictionary = {
	"watch": 0, "cutter": 1, "hunter": 2, "squadron": 3, "admiral": 4
}
const DEFAULT_MIN: Dictionary = {
	"watch": 20.0, "cutter": 45.0, "hunter": 60.0, "squadron": 80.0, "admiral": 100.0
}
const BROADSIDE_MIN: float = 60.0
const BROADSIDE_MAX: float = 120.0
const GUN_RANGE: float = 260.0
const BOARD_RANGE: float = 45.0
const LOW_HULL: float = 0.25

var _rng := RandomNumberGenerator.new()
var _fallback_state: Dictionary = {}


func _init(p_seed: int = 1) -> void:
	_rng.seed = p_seed


# ------------------------------------------------------------ fleet builder --

## Ship ids for the highest navy tier the wanted level unlocks. Heat of up to 1.0
## adds at most 3 wanted points (a hot region commits hulls a little earlier).
func fleet_for(wanted: float, region_heat: float, tiers: Dictionary) -> Array:
	if tiers.is_empty():
		return []
	var effective: float = wanted + clampf(region_heat, 0.0, 1.0) * 3.0
	var best_key: String = ""
	var best_rank: int = -1
	var best_min: float = -INF
	var best_ships: Array = []
	for key in tiers.keys():
		var entry: Variant = tiers[key]
		var ships: Array = []
		var mn: float = 999.0
		if entry is Dictionary:
			ships = entry.get("ships", [])
			mn = _tier_min(String(key), entry)
		elif entry is Array:
			# A bare roster is accepted too: {"watch": ["naval_cutter"]}.
			ships = entry
			mn = float(DEFAULT_MIN.get(_canonical(String(key)), 999.0))
		else:
			continue
		var canon: String = _canonical(String(key))
		var rank: int = int(TIER_RANK.get(canon, -1))
		if effective + 0.0001 < mn:
			continue
		if rank > best_rank or (rank == best_rank and mn > best_min):
			best_key = String(key)
			best_rank = rank
			best_min = mn
			best_ships = ships
	if best_key == "":
		return []

	var ids: Array = []
	for s in best_ships:
		if s is String and String(s) != "":
			ids.append(String(s))
	if ids.is_empty():
		return []
	var count: int = ids.size()
	if tiers[best_key] is Dictionary:
		count = int((tiers[best_key] as Dictionary).get("count", ids.size()))
	if count <= 0:
		count = ids.size()
	var out: Array = []
	for i in range(count):
		out.append(ids[i % ids.size()])
	return out


func _canonical(key: String) -> String:
	match key:
		"cutter_patrol":
			return "cutter"
		"hunter_fleet":
			return "hunter"
		_:
			return key


func _tier_min(key: String, entry: Dictionary) -> float:
	if entry.has("wanted_min"):
		return float(entry["wanted_min"])
	return float(DEFAULT_MIN.get(_canonical(key), 999.0))


# ------------------------------------------------------------------ think --

func think(dt: float, ctx: Dictionary) -> Dictionary:
	dt = maxf(dt, 0.0)
	var st: Dictionary = _state(ctx)
	var self_ship: Dictionary = ctx.get("self", {})
	var player: Dictionary = ctx.get("player", {})
	var pos: Vector2 = _ship_pos(self_ship)
	var heading: float = float(self_ship.get("heading", 0.0))
	var hull_frac: float = _hull_frac(self_ship)
	var region: Dictionary = ctx.get("region", {})
	var heat: float = clampf(
		float(ctx.get("region_heat", region.get("heat", 0.0))), 0.0, 1.0
	)
	st["heat"] = heat

	if player.is_empty():
		return _patrol(pos, heading, ctx)

	var player_pos: Vector2 = _ship_pos(player)
	var dist: float = float(ctx.get("distance", pos.distance_to(player_pos)))
	var to_player: Vector2 = player_pos - pos

	# A navy squadron stops at the edge of pirate waters, it does not enter them.
	if String(region.get("faction", "")) == "pirate":
		if dist < 600.0:
			var away: Vector2 = _away_from(pos, player_pos, heading)
			away = _avoid_land(pos, away, ctx)
			var res: Dictionary = _result(
				"retreat", 1.0, _turn_toward(heading, away), pos + away * 260.0
			)
			res["message"] = "The navy will not follow into a pirate haven."
			return res
		return _patrol(pos, heading, ctx)

	# Broken ships break off unless the admiral's flag is flying.
	if hull_frac < LOW_HULL and not _is_admiral(ctx, self_ship):
		var away: Vector2 = _away_from(pos, player_pos, heading)
		away = _avoid_land(pos, away, ctx)
		var res: Dictionary = _result(
			"retreat", 1.0, _turn_toward(heading, away), pos + away * 300.0
		)
		res["message"] = "Hull stove in — the navy sheers off to repair."
		return res

	if dist < BOARD_RANGE:
		var res: Dictionary = _result(
			"board", 0.25, _turn_toward(heading, to_player), player_pos
		)
		res["message"] = "Boarding parties to the rail!"
		return res

	var band_min: float = lerpf(120.0, 90.0, heat)
	var band_max: float = lerpf(200.0, 150.0, heat)
	var side: int = _side_for(st, heading, to_player)
	var mode: String = "attack"
	var desired: Vector2

	if dist > band_max:
		mode = "chase"
		desired = to_player.normalized()
	elif dist < band_min:
		# Swing away while still showing the guns; bearing stays ~120 degrees.
		desired = to_player.normalized().rotated(float(side) * 1.05)
	else:
		# Perfect broadside: keep the player abeam and circle.
		desired = to_player.normalized().rotated(float(side) * PI * 0.5)

	desired = _avoid_land(pos, desired, ctx)
	var turn: float = _turn_toward(heading, desired)
	var broadside: bool = _is_broadside(heading, to_player)
	var gun_range: float = float(ctx.get("gun_range", GUN_RANGE))
	var fire: bool = broadside and dist <= gun_range
	var throttle: float = 0.75
	if mode == "chase":
		throttle = 1.0
	var res: Dictionary = _result(mode, throttle, turn, player_pos)
	res["fire"] = fire
	if mode == "chase":
		res["message"] = "The colours come down to battle stations."
	else:
		res["message"] = "Guns run out; the crew waits for the order."
	return res


# ------------------------------------------------------------------ pieces --

func _side_for(st: Dictionary, heading: float, to_player: Vector2) -> int:
	if st.has("side"):
		var existing: int = int(st["side"])
		if existing == 1 or existing == -1:
			return existing
	var bearing: float = to_player.angle()
	var d1: float = absf(wrapf(bearing + PI * 0.5 - heading, -PI, PI))
	var d2: float = absf(wrapf(bearing - PI * 0.5 - heading, -PI, PI))
	var side: int = 1 if d1 <= d2 else -1
	st["side"] = side
	return side


func _is_broadside(heading: float, to_player: Vector2) -> bool:
	var bearing: float = absf(wrapf(to_player.angle() - heading, -PI, PI))
	return bearing >= deg_to_rad(BROADSIDE_MIN) and bearing <= deg_to_rad(BROADSIDE_MAX)


func _is_admiral(ctx: Dictionary, self_ship: Dictionary) -> bool:
	var tag: Variant = ctx.get("navy_tier", self_ship.get("navy_tier", ""))
	if tag is String:
		var low: String = String(tag).to_lower()
		if low == "admiral" or low.contains("admiral"):
			return true
	var def_id: String = String(self_ship.get("def_id", ""))
	if def_id.begins_with("line_") or def_id.begins_with("flagship"):
		return true
	var self_tier: int = int(self_ship.get("tier", 0))
	var ctx_tier: int = int(ctx.get("ship_tier", 0))
	return maxi(self_tier, ctx_tier) >= 5


func _patrol(pos: Vector2, heading: float, ctx: Dictionary) -> Dictionary:
	var dir: Vector2 = _avoid_land(pos, _heading_vec(heading), ctx)
	var res: Dictionary = _result("patrol", 0.5, _turn_toward(heading, dir), pos + dir * 200.0)
	res["message"] = "A cruiser works the lane, watching for sails."
	return res


func _away_from(pos: Vector2, player_pos: Vector2, heading: float) -> Vector2:
	var away: Vector2 = pos - player_pos
	if away.length_squared() < 0.000001:
		away = _heading_vec(heading).rotated(PI)
	return away.normalized()


func _hull_frac(ship: Dictionary) -> float:
	var hull: float = float(ship.get("hull", 1.0))
	var hull_max: float = float(ship.get("hull_max", 1.0))
	if hull_max <= 0.0:
		return 0.0
	return clampf(hull / hull_max, 0.0, 1.0)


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
