extends RefCounted
## Plunder Tides — rival pirate captains (wave 6).
##
## A merchant runs from a sail on the horizon and a navy squadron holds a broadside.
## A pirate does neither: he prices the fight. He weighs his own hull, crew and guns
## against the player's and picks one of six moves:
##
##   flee     outgunned (strength ratio below 0.65) and the player is inside 300 m
##   hold     outgunned and still out of reach — he does not run, he waits
##   parley   first pass inside 150 m while he outguns the player: the toll is asked
##   close    ratio above 1.15 and boarding distance not yet reached
##   board    ratio above 1.15 and the player is inside 35 m
##   circle   evenly matched: hold a 120..200 m band and walk his ship around it
##
## A captain below 22 % hull sheers off whatever the ratio says: a dead pirate spends
## no gold. Pirates never flee at range, so a famous gun at 400 m gets a cold eye, not
## a frightened sail.
##
## Pure leaf module: no autoloads, no class_name, no prints. Per-captain state lives in
## ctx["state"], all randomness in this object's own seeded RandomNumberGenerator.
##
## think(ctx) returns
##   {"move": hold|close|flee|circle|board|parley,
##    "desired_heading": float rad,          # absolute, -PI..PI
##    "desired_speed": float,                # throttle 0..1 of the ship's own top speed
##    "aggression": float,                   # 0..1
##    "reason": String}
## ctx keys: self, player, dist, wind {speed, dir}, is_land Callable,
## to_open_water Callable, region, region_heat, state, captain, player_renown,
## self_strength, player_strength (the last two override the computed strengths).

const MOVES: Array = ["hold", "close", "flee", "circle", "board", "parley"]

const FLEE_RATIO: float = 0.65
const BOARD_RATIO: float = 1.15
const CIRCLE_MIN: float = 120.0
const CIRCLE_MAX: float = 200.0
const CIRCLE_TARGET: float = 160.0
const BOARD_RANGE: float = 35.0
const BOARD_HOLD: float = 26.0
const FLEE_RANGE: float = 300.0
const BROKEN_RANGE: float = 360.0
const BROKEN_HULL: float = 0.22
const DEMAND_RANGE: float = 150.0
const DEMAND_RATIO: float = 1.05
const MAX_DEMAND: float = 0.40
const WIND_BEND: float = 0.42
const TIER_PULL: float = 120.0

const SPEED_HOLD: float = 0.18
const SPEED_FLEE: float = 1.0
const SPEED_CLOSE: float = 1.0
const SPEED_BECALMED: float = 0.82
const SPEED_CIRCLE: float = 0.80
const SPEED_CIRCLE_FAR: float = 0.95
const SPEED_CIRCLE_NEAR: float = 0.66
const SPEED_BOARD: float = 0.35
const SPEED_PARLEY: float = 0.08

## Renown each tier opens at. Same dictionary shape as scripts/ai/navy.gd.
const TIER_MIN: Dictionary = {
	"beachcomber": 0.0,
	"sloop_wolf": 200.0,
	"sloop_pack": 600.0,
	"brig_pack": 1200.0,
	"frigate_escort": 2500.0
}

var _rng := RandomNumberGenerator.new()
## A captain's nerve, drawn once from the seed: +/- a few percent of aggression and
## a stand-off radius a handful of metres closer or further out. This is why two
## captains with the same orders still behave differently.
var _boldness: float = 0.0
var _fallback_state: Dictionary = {}


func _init(seed_value: int = 9091) -> void:
	_rng.seed = seed_value
	_boldness = _rng.randf_range(-0.08, 0.08)


# ------------------------------------------------------------ fleet builder --

## The rival crews a pirate haven can send against a captain of the player's renown.
## Returns ship ids in the order they sail, exactly like navy.fleet_for.
func fleet_for(player_renown: float, region_heat: float, tiers: Dictionary) -> Array:
	var table: Dictionary = tiers
	if table == null or table.is_empty():
		table = default_tiers()
	if table.is_empty():
		return []
	# A hot region commits hulls early: up to 120 renown, never a different identity.
	# The bottom tier (renown 0) sails one small hull, so a fresh captain is worth
	# a rival's attention from the first minute instead of waiting out 200 renown.
	var effective: float = player_renown + clampf(region_heat, 0.0, 1.0) * TIER_PULL
	var best_key: String = ""
	var best_min: float = -INF
	var best_ships: Array = []
	var best_count: int = 0
	for key in table.keys():
		var entry: Variant = table[key]
		var ships: Array = []
		var mn: float = -INF
		var count: int = 0
		if entry is Dictionary:
			ships = _string_array(entry.get("ships", []))
			mn = float(entry.get("renown_min", entry.get("wanted_min", 0.0)))
			count = int(entry.get("count", ships.size()))
		elif entry is Array:
			# A bare roster is accepted too: {"sloop_wolf": ["sloop"]}.
			ships = _string_array(entry)
			mn = float(TIER_MIN.get(String(key), 0.0))
			count = ships.size()
		else:
			continue
		if effective + 0.0001 < mn:
			continue
		var better: bool = best_key == ""
		if not better:
			if mn > best_min + 0.0001:
				better = true
			elif absf(mn - best_min) <= 0.0001:
				if ships.size() > best_ships.size():
					better = true
				elif ships.size() == best_ships.size() and String(key) < best_key:
					better = true
		if better:
			best_key = String(key)
			best_min = mn
			best_ships = ships
			best_count = count
	if best_key == "" or best_ships.is_empty():
		return []
	var n: int = best_count
	if n <= 0:
		n = best_ships.size()
	var out: Array = []
	for i in range(n):
		out.append(best_ships[i % best_ships.size()])
	return out


## The tier table used when the caller hands nothing in. Index for the tests:
## renown 0 -> one beachcomber hull, 200 -> one sloop, 600 -> sloop + brig,
## 1200 -> brig + sloop, 2500 -> a frigate escort.
##
## The bottom tier is NOT an empty roster. A table whose first entry ships nothing
## hands `fleet_for(0, ...)` an empty array, and the spawner's whole rival-pirate
## branch then returned every five seconds for the first two hundred renown — the
## AI-initiated fight was unreachable in a fresh game (measured: 0 pirates in 100 s,
## kinds [merchant]). The starter hull is a fisher: one gun and three hands against
## the player's one gun and three hands, a fight a new captain can actually win.
func default_tiers() -> Dictionary:
	return {
		"beachcomber": {
			"label": "Beachcombers", "renown_min": 0.0, "ships": ["fisher"], "count": 1
		},
		"sloop_wolf": {
			"label": "Sloop Wolf", "renown_min": 200.0, "ships": ["sloop"], "count": 1
		},
		"sloop_pack": {
			"label": "Sloop Pack", "renown_min": 600.0, "ships": ["sloop", "brig"], "count": 2
		},
		"brig_pack": {
			"label": "Brig Pack", "renown_min": 1200.0, "ships": ["brig", "sloop"], "count": 2
		},
		"frigate_escort": {
			"label": "Frigate Escort", "renown_min": 2500.0,
			"ships": ["frigate", "sloop", "brig"], "count": 3
		}
	}


# ------------------------------------------------------------------ think --

func think(ctx: Dictionary) -> Dictionary:
	var st: Dictionary = _state(ctx)
	var self_ship: Dictionary = _dict(ctx.get("self"))
	var player: Dictionary = _dict(ctx.get("player"))
	var pos: Vector2 = _pos(self_ship)
	var heading: float = float(self_ship.get("heading", 0.0))
	var hull_frac: float = _hull_frac(self_ship)
	var heat: float = _heat(ctx)
	var wind_to: Vector2 = _wind_to(ctx)
	var wind_kn: float = _wind_speed(ctx)
	var player_pos: Vector2 = _pos(player)
	var dist: float = _distance(ctx, pos, player_pos)
	var ratio: float = strength_ratio(ctx)
	var reason: String

	if player.is_empty():
		# A fresh horizon: whatever toll he asked before is a story for the next sail.
		# pos is handed in as the "player" spot so the hold controller has nothing to veer from.
		st["demanded"] = false
		return _hold(pos, heading, pos, ctx, heat, hull_frac,
			"No sail on the horizon: the colours stay up and the guns stay cold.", 0.20)

	# 1 — a broken hull is a broken bargain, whatever the guns say.
	if hull_frac < BROKEN_HULL:
		if dist <= BROKEN_RANGE:
			return _run(pos, heading, player_pos, wind_to, ctx, hull_frac, heat,
				"Hull stove in, he sheers off to careen and fight another day.")
		return _hold(pos, heading, player_pos, ctx, heat, hull_frac,
			"Careened and crippled, he keeps his distance and licks the wounds.", 0.10)

	# 2 — outgunned. Inside reach he runs; outside it he waits, he does not flee.
	if ratio < FLEE_RATIO:
		if dist <= FLEE_RANGE:
			return _run(pos, heading, player_pos, wind_to, ctx, hull_frac, heat,
				"Outgunned: he crowds on canvas and runs for open water.")
		return _hold(pos, heading, player_pos, ctx, heat, hull_frac,
			"Outgunned and still out of reach: he holds his course and waits.", 0.20)

	# 3 — a captain who thinks he can collect asks once, before he spends powder.
	if ratio >= DEMAND_RATIO and dist <= DEMAND_RANGE and not bool(st.get("demanded", false)):
		st["demanded"] = true
		return _parley(pos, heading, player_pos, ctx, self_ship, player, heat, hull_frac)

	# 4 — he outguns the player: close, then grapple.
	if ratio > BOARD_RATIO:
		if dist <= BOARD_RANGE:
			return _board(pos, heading, player_pos, ctx, heat, hull_frac)
		return _close(pos, heading, player_pos, ctx, heat, hull_frac, wind_kn)

	# 5 — anything else is a stand-off: hold the band and walk around it.
	reason = "He walks his ship around the player at gun range, waiting for a mistake."
	if dist > CIRCLE_MAX:
		reason = "He bears down to bring his guns to bear, but keeps the range he likes."
	elif dist < CIRCLE_MIN:
		reason = "Too close for a gun duel: he falls off to open the range again."
	return _circle(pos, heading, player_pos, dist, ctx, heat, hull_frac, reason)


## Hull, crew, guns and tier in one number. Used by the ratio, public so a caller can
## hand the score straight from a ShipSim (ship_score) instead if it prefers.
func strength(ship: Dictionary) -> float:
	if ship.is_empty():
		return 0.0
	var hull: float = maxf(float(ship.get("hull", 0.0)), 0.0)
	var hull_max: float = float(ship.get("hull_max", 0.0))
	if hull_max <= 0.0001:
		hull_max = maxf(hull, 1.0)
	var hull_frac: float = clampf(hull / hull_max, 0.0, 1.0)
	var crew_n: float = float(_array(ship.get("crew")).size())
	if crew_n <= 0.0:
		crew_n = maxf(float(ship.get("crew_max", 0.0)), float(ship.get("crew_n", 0.0)))
	var gun_n: float = float(_array(ship.get("cannons")).size())
	if gun_n <= 0.0:
		gun_n = maxf(float(ship.get("guns", 0.0)), float(ship.get("cannon_slots", 0.0)))
	var tier: float = clampf(float(ship.get("tier", 0.0)), 0.0, 6.0)
	var base: float = hull_frac * 0.50 + clampf(crew_n / 40.0, 0.0, 1.0) * 0.26 \
		+ clampf(gun_n / 24.0, 0.0, 1.0) * 0.24
	return base * (1.0 + 0.22 * tier)


## own strength / player strength. A player with no measurable strength is no threat
## at all, which reads as a very large ratio rather than a division by zero.
func strength_ratio(ctx: Dictionary) -> float:
	var own: float = _strength_arg(ctx, "self_strength", "self")
	var foe: float = _strength_arg(ctx, "player_strength", "player")
	if foe <= 0.0001:
		return 9.0
	return own / foe


# ------------------------------------------------------------------ demand --

## The toll. Gold grows with the player's purse and the captain's tier, and can never
## take more than 40 % of the purse whatever the greed says.
func demand(player: Dictionary, captain: Dictionary) -> Dictionary:
	var purse: float = maxf(float(player.get("gold", 0.0)), 0.0)
	var tier: int = clampi(int(captain.get("tier", player.get("tier", 1))), 0, 6)
	var greed: float = clampf(float(captain.get("greed", 0.5)), 0.0, 1.0)
	var frac: float = 0.03 + 0.065 * float(tier)
	frac *= lerpf(0.80, 1.20, greed)
	var gold: float = minf(purse * frac, purse * MAX_DEMAND)
	gold = minf(floor(gold + 0.5), purse * MAX_DEMAND)
	var heat: float = clampf(0.03 + 0.04 * float(tier), 0.0, 1.0)
	var who: String = String(captain.get("name", "a pirate captain"))
	var text: String = "\"%d gold for the right to sail these waters, or I take the lot.\" — %s" \
		% [int(round(gold)), who]
	return {
		"text": text,
		"gold": gold,
		"refuse_heat": heat
	}


# ------------------------------------------------------------------ pieces --

func _run(pos: Vector2, heading: float, player_pos: Vector2, wind_to: Vector2,
		ctx: Dictionary, hull_frac: float, heat: float, reason: String) -> Dictionary:
	var away: Vector2 = pos - player_pos
	if away.length_squared() < 0.0004:
		away = _h(heading).rotated(PI)
	away = _bend_to_wind(away.normalized(), wind_to)
	var dir: Vector2 = _avoid_land(pos, away, ctx)
	return _result("flee", _heading_of(dir), SPEED_FLEE, _tune(0.05, heat, hull_frac), reason)


func _hold(pos: Vector2, heading: float, player_pos: Vector2, ctx: Dictionary,
		heat: float, hull_frac: float, reason: String, aggr: float) -> Dictionary:
	var dir: Vector2 = _h(heading)
	# A captain who is only waiting still will not point his bow at a gun he cannot match.
	var to_p: Vector2 = player_pos - pos
	if to_p.length_squared() > 0.0004 and to_p.length() < 500.0:
		if dir.dot(to_p.normalized()) > 0.5:
			dir = dir.rotated(PI * 0.5)
	dir = _avoid_land(pos, dir, ctx)
	return _result("hold", _heading_of(dir), SPEED_HOLD, _tune(aggr, heat, hull_frac), reason)


func _parley(pos: Vector2, heading: float, player_pos: Vector2, ctx: Dictionary,
		self_ship: Dictionary, player: Dictionary, heat: float,
		hull_frac: float) -> Dictionary:
	var captain: Dictionary = _dict(ctx.get("captain"))
	if captain.is_empty():
		captain = self_ship
	var ask: Dictionary = demand(player, captain)
	var dir: Vector2 = _toward(pos, player_pos, heading)
	dir = _avoid_land(pos, dir, ctx)
	return _result("parley", _heading_of(dir), SPEED_PARLEY, _tune(0.50, heat, hull_frac),
		"He hoists the black and hails: " + String(ask.get("text", "…")))


func _close(pos: Vector2, heading: float, player_pos: Vector2, ctx: Dictionary,
		heat: float, hull_frac: float, wind_kn: float) -> Dictionary:
	var dir: Vector2 = _toward(pos, player_pos, heading)
	dir = _avoid_land(pos, dir, ctx)
	# No wind, no chase worth the name: a becalmed captain can only crowd on what he has.
	var speed: float = SPEED_CLOSE
	var reason: String = "He bears down under full sail with his guns run out."
	if wind_kn >= 0.0 and wind_kn < 2.0:
		speed = SPEED_BECALMED
		reason = "Becalmed, he comes on as fast as the oars and the light air allow."
	return _result("close", _heading_of(dir), speed, _tune(0.85, heat, hull_frac), reason)


func _board(pos: Vector2, heading: float, player_pos: Vector2, ctx: Dictionary,
		heat: float, hull_frac: float) -> Dictionary:
	var dir: Vector2 = _toward(pos, player_pos, heading)
	var side: int = _side_for(_state(ctx), heading, dir)
	# Grappling is done alongside, not by ramming: hold the player abeam at ~26 m so the
	# boats can be hooked on without either hull punching the other.
	var dist: float = pos.distance_to(player_pos)
	var tangent: Vector2 = dir.rotated(float(side) * PI * 0.5)
	var pull: float = clampf((dist - BOARD_HOLD) / 20.0, -1.0, 1.0)
	var desired: Vector2 = tangent + dir * pull * 0.9
	if desired.length_squared() < 0.0004:
		desired = tangent
	desired = _avoid_land(pos, desired.normalized(), ctx)
	return _result("board", _heading_of(desired), SPEED_BOARD, _tune(1.0, heat, hull_frac),
		"Grapnels out — he lays his ship alongside and his boarding party goes over the rail.")


func _circle(pos: Vector2, heading: float, player_pos: Vector2, dist: float,
		ctx: Dictionary, heat: float, hull_frac: float, reason: String) -> Dictionary:
	var dir: Vector2 = _toward(pos, player_pos, heading)
	var side: int = _side_for(_state(ctx), heading, dir)
	var tangent: Vector2 = dir.rotated(float(side) * PI * 0.5)
	# The radius error drives the radial term: too far out and the orbit tightens, too
	# close and it opens again.
	var pull: float = clampf((dist - _circle_target()) / 70.0, -1.0, 1.0)
	var desired: Vector2 = tangent + dir * pull * 0.85
	if desired.length_squared() < 0.0004:
		desired = tangent
	desired = _avoid_land(pos, desired.normalized(), ctx)
	var speed: float = SPEED_CIRCLE
	if dist > CIRCLE_MAX:
		speed = SPEED_CIRCLE_FAR
	elif dist < CIRCLE_MIN:
		speed = SPEED_CIRCLE_NEAR
	return _result("circle", _heading_of(desired), speed, _tune(0.65, heat, hull_frac), reason)


## Every captain's orders pass through here: regional heat puts steel in his back, a
## damaged hull takes it out, and his own nerve — drawn from the seed at _init — is the
## last few percent.
func _tune(aggr: float, heat: float, hull_frac: float) -> float:
	return clampf(aggr + 0.10 * heat - 0.20 * (1.0 - hull_frac) + _boldness, 0.0, 1.0)


func _circle_target() -> float:
	return CIRCLE_TARGET + _boldness * 80.0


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


# ---------------------------------------------------------------- vectors --

func _bend_to_wind(base: Vector2, wind_to: Vector2) -> Vector2:
	if wind_to.length_squared() < 0.0004 or base.length_squared() < 0.0004:
		return base.normalized() if base.length_squared() > 0.0004 else Vector2.RIGHT
	var d: Vector2 = base.normalized()
	var w: Vector2 = wind_to.normalized()
	var diff: float = wrapf(w.angle() - d.angle(), -PI, PI)
	return d.rotated(clampf(diff * 0.55, -WIND_BEND, WIND_BEND))


## Keep the hull out of the shallows: the first legal direction wins, the caller's
## open-water hint first, then a fan of offsets around the wanted heading.
func _avoid_land(pos: Vector2, dir: Vector2, ctx: Dictionary) -> Vector2:
	var base: Vector2 = dir.normalized() if dir.length_squared() > 0.0004 else Vector2.RIGHT
	var fn: Variant = ctx.get("is_land", null)
	if not (fn is Callable) or not (fn as Callable).is_valid():
		return base
	var land: Callable = fn
	if not _blocked(land, pos, base):
		return base
	var to_water: Variant = ctx.get("to_open_water", null)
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


# ------------------------------------------------------------- plumbing --

func _result(move: String, desired_heading: float, speed: float, aggr: float,
		reason: String) -> Dictionary:
	return {
		"move": move,
		"desired_heading": wrapf(desired_heading, -PI, PI),
		"desired_speed": clampf(speed, 0.0, 1.0),
		"aggression": clampf(aggr, 0.0, 1.0),
		"reason": reason
	}


func _strength_arg(ctx: Dictionary, key: String, ship_key: String) -> float:
	var v: Variant = ctx.get(key, null)
	if v is float or v is int:
		return maxf(float(v), 0.0)
	return strength(_dict(ctx.get(ship_key)))


func _state(ctx: Dictionary) -> Dictionary:
	if ctx.has("state") and ctx["state"] is Dictionary:
		return ctx["state"]
	return _fallback_state


func _heat(ctx: Dictionary) -> float:
	var region: Dictionary = _dict(ctx.get("region"))
	return clampf(float(ctx.get("region_heat", region.get("heat", 0.0))), 0.0, 1.0)


func _wind_to(ctx: Dictionary) -> Vector2:
	var wind: Dictionary = _dict(ctx.get("wind"))
	var v: Variant = wind.get("to", wind.get("dir", null))
	if v is Vector2:
		var w: Vector2 = v
		if w.length_squared() > 0.000001:
			return w.normalized()
	return Vector2.ZERO


func _wind_speed(ctx: Dictionary) -> float:
	var wind: Dictionary = _dict(ctx.get("wind"))
	if not wind.has("speed"):
		return -1.0
	return float(wind.get("speed", 0.0))


func _distance(ctx: Dictionary, pos: Vector2, player_pos: Vector2) -> float:
	var v: Variant = ctx.get("dist", null)
	if not (v is float) and not (v is int):
		v = ctx.get("distance", null)
	if v is float or v is int:
		var d: float = float(v)
		if d == d:
			return maxf(d, 0.0)
	return pos.distance_to(player_pos)


func _toward(pos: Vector2, player_pos: Vector2, heading: float) -> Vector2:
	var v: Vector2 = player_pos - pos
	if v.length_squared() < 0.0004:
		return _h(heading)
	return v.normalized()


func _hull_frac(ship: Dictionary) -> float:
	var hull: float = float(ship.get("hull", 1.0))
	var hull_max: float = float(ship.get("hull_max", 0.0))
	if hull_max <= 0.0001:
		hull_max = maxf(hull, 1.0)
	return clampf(hull / hull_max, 0.0, 1.0)


func _pos(ship: Dictionary) -> Vector2:
	var p: Variant = ship.get("pos", Vector2.ZERO)
	return p if p is Vector2 else Vector2.ZERO


func _h(heading: float) -> Vector2:
	return Vector2(cos(heading), sin(heading))


func _heading_of(dir: Vector2) -> float:
	return wrapf(dir.angle(), -PI, PI)


func _dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


func _array(v: Variant) -> Array:
	return v if v is Array else []


func _string_array(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for s in v:
			if s is String and String(s) != "":
				out.append(String(s))
	return out
