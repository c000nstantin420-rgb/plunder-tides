extends RefCounted
## Plunder Tides — the leviathan fight, scripted and pure (wave 11, contract section B.3).
##
## A small deterministic state machine: surface -> circle -> ram/bite (1.2 s telegraph,
## then the strike) -> ... -> sound (it dives and breaks off) -> surface. No Node, no
## autoload, no print. One seeded RandomNumberGenerator per fight; it is consumed ONLY
## when a state is entered, so the same seed and the same dt sequence replay exactly.
##
## What a caller needs:
##   var f := LeviathanFight.new()          # this script
##   var st := f.setup(seed_value, {"hull": 140.0, "crew": 4, "crew_skill": 0.25})
##   for each frame: var out := f.tick(st, dt, {"ship_speed": 6.0, "crew": n,
##                                             "crew_skill": 0.3, "grapeshot": 0.8})
##   out["event"] is the one thing that happened this tick ({} if nothing), out["state"]
##   the current state, out["telegraph_left"] the seconds of warning still showing.
##
## States and their durations (seconds):
##   surface  0.65..0.95   it rises and stalks, no attack
##   circle   2.00..2.40   it closes to stalking range 14 + 1.5 * ship_speed
##   ram      1.20 telegraph + 0.60 recovery   base 58 hull, 1 crew over the side
##   bite     1.20 telegraph + 0.70 recovery   base 40 hull, 2 crew over the side
##   sound    2.60..3.40   it sounds (dives) and breaks off; the cycle resets
## The ram and the bite are the only states with a telegraph, and the strike resolves at
## exactly TELEGRAPH seconds after the warning starts.
##
## Why a running ship lives and a still one dies (the warranty in the contract):
## the charge closes RAM_SPEED - ship_speed per second for TELEGRAPH seconds, so a ship
## making > ~2.6 m/s leaves the gap wider than the reach and the strike misses, while a
## still ship is always inside the reach. Sitting still a tier-1 hull (140) takes
## ram(58) + bite(40) + ram(58) inside ~9 s and sinks; running it is never touched and
## outlives 25 s with room to spare. See warranty().
##
## Mitigation, both deterministic (no dice):
##   crew      every point of crew skill up to CREW_FULL hands soaks up to 35 % of the
##             hull damage; a landed bite also takes fewer men over the side
##   grapeshot ctx["grapeshot"] is the readiness (0..1) of the last volley: it soaks up
##             to 45 % of the damage, and at >= 0.75 the volley turns the beast aside
##             entirely (the attack misses and the beast takes GRAPE_SPOIL_DMG)

# --- states ------------------------------------------------------------------
const S_SURFACE := "surface"
const S_CIRCLE := "circle"
const S_RAM := "ram"
const S_BITE := "bite"
const S_SOUND := "sound"
const STATES: Array = [S_SURFACE, S_CIRCLE, S_RAM, S_BITE, S_SOUND]

# --- timing (contract: 1.2 s of visible warning before ram/bite) -------------
const TELEGRAPH := 1.2
const RAM_RECOVER := 0.60
const BITE_RECOVER := 0.70
const SURFACE_TIME := Vector2(0.65, 0.95)
const CIRCLE_TIME := Vector2(2.00, 2.40)
const SOUND_TIME := Vector2(2.60, 3.40)
const ATTACKS_PER_CYCLE := 3

# --- geometry of the fight ---------------------------------------------------
const START_GAP := 36.0
const CIRCLE_TARGET := 14.0
const CIRCLE_LEAD := 1.5      # extra stalking distance per m/s of ship speed
const CIRCLE_RATE := 9.0      # m/s the gap closes while circling
const RAM_SPEED := 12.0       # m/s closing speed of the charge
const BITE_SPEED := 9.0
const RAM_REACH := 7.0
const BITE_REACH := 5.5
const PRESS_GAP := 6.0        # after a strike, inside this it presses the attack
const SOUND_GAP_RATE := 3.0

# --- damage ------------------------------------------------------------------
const TIER1_HULL := 140.0
const RAM_HULL_DMG := 58.0
const BITE_HULL_DMG := 40.0
const RAM_CREW_DMG := 1
const BITE_CREW_DMG := 2
const CREW_FULL := 8.0
const CREW_MITIGATION := 0.35
const GRAPES_MITIGATION := 0.45
const GRAPES_SPOIL := 0.75
const GRAPE_SPOIL_DMG := 6.0
const GRAPE_SOAK_DMG := 2.0
const MONSTER_HULL := 100.0

# --- warranty fixture --------------------------------------------------------
const TIER1_CREW := 4
const TIER1_SKILL := 0.25
const RUN_SPEED := 6.0
const TIER1_SPEED := 6.2
const STILL_SPEED := 0.0


# --------------------------------------------------------------------- public

## Fresh fight state. opts: hull, crew, crew_skill, gap, speed (stored as the fixture).
func setup(seed_value: int = 1, opts: Dictionary = {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_of("leviathan_fight", seed_value)
	var hull: float = float(opts.get("hull", TIER1_HULL))
	var crew: int = int(opts.get("crew", TIER1_CREW))
	var st: Dictionary = {
		"seed": seed_value,
		"rng": rng,
		"state": S_SURFACE,
		"state_t": 0.0,
		"duration": 0.0,
		"telegraph": 0.0,
		"telegraph_total": 0.0,
		"warned": false,
		"struck": false,
		"gap": float(opts.get("gap", START_GAP)),
		"t": 0.0,
		"ship_hull": hull,
		"ship_hull_max": hull,
		"ship_crew": crew,
		"monster_hull": float(opts.get("monster_hull", MONSTER_HULL)),
		"hits": 0,
		"misses": 0,
		"spoiled": 0,
		"attacks": 0,
		"cycle_attacks": 0,
		"last_attack": "",
		"next": S_CIRCLE,
		"events": [],
		"sunk": false,
		"warning": "",
		"speed": float(opts.get("speed", 0.0)),
		"crew_skill": float(opts.get("crew_skill", TIER1_SKILL)),
	}
	_enter(st, S_SURFACE)
	return st


## Advance one tick. ctx: {"ship_speed", "crew", "crew_skill", "grapeshot"} (all optional;
## missing crew uses the fight's own crew count). Returns the tick report.
func tick(st: Dictionary, dt: float, ctx: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {
		"event": {}, "events": [], "state": String(st["state"]),
		"telegraph_left": 0.0, "hit": false, "sunk": bool(st["sunk"]),
		"hull_dmg": 0.0, "crew_dmg": 0,
	}
	if dt <= 0.0 or bool(st["sunk"]):
		return out
	dt = minf(dt, 0.25)
	var speed: float = maxf(0.0, float(ctx.get("ship_speed", st.get("speed", 0.0))))
	st["t"] = float(st["t"]) + dt
	st["state_t"] = float(st["state_t"]) + dt
	_move_gap(st, dt, speed)

	# the warning: emitted once, exactly when the telegraph state begins
	if float(st["telegraph_total"]) > 0.0 and not bool(st["warned"]) \
			and float(st["state_t"]) >= 0.0:
		st["warned"] = true
		out["events"].append({
			"type": "telegraph",
			"attack": String(st["state"]),
			"seconds": TELEGRAPH,
			"text": "The beast turns on the hull — %s in %.1f s" % [
				"a ram" if String(st["state"]) == S_RAM else "a bite", TELEGRAPH],
			"t": float(st["t"]),
		})

	# the strike, at exactly TELEGRAPH seconds into a ram/bite
	if float(st["telegraph_total"]) > 0.0 and not bool(st["struck"]) \
			and float(st["state_t"]) >= TELEGRAPH - 1e-9:
		st["struck"] = true
		var res: Dictionary = _resolve(st, ctx, speed)
		out["events"].append(res)
		if String(res["type"]) == "hit":
			out["hit"] = true
			out["hull_dmg"] = float(res["hull_dmg"])
			out["crew_dmg"] = int(res["crew_dmg"])
		if bool(st["sunk"]):
			var sev: Dictionary = {"type": "sunk", "t": float(st["t"]), "text": "The hull gives way."}
			st["events"].append(sev)
			out["events"].append(sev)
			out["sunk"] = true

	# state end
	if float(st["state_t"]) >= float(st["duration"]) - 1e-9 and not bool(st["sunk"]):
		var nxt: String = _next_state(st)
		_enter(st, nxt)
		out["events"].append({"type": "state", "state": nxt, "t": float(st["t"])})
		if float(st["telegraph_total"]) > 0.0:
			# a state that opens with a telegraph announces it on the very same tick
			out["events"].append({"type": "telegraph", "attack": nxt, "seconds": TELEGRAPH,
				"text": _warn_text(nxt), "t": float(st["t"])})
			st["warned"] = true

	for e in out["events"]:
		var ev: Dictionary = e
		st["events"].append(ev)
		out["event"] = ev
	out["state"] = String(st["state"])
	out["telegraph_left"] = maxf(0.0, TELEGRAPH - float(st["state_t"])) \
		if float(st["telegraph_total"]) > 0.0 and not bool(st["struck"]) else 0.0
	out["sunk"] = bool(st["sunk"])
	return out


## Is the beast winding up right now? (HUD: flash the warning, ring the bell.)
func telegraphing(st: Dictionary) -> bool:
	return float(st["telegraph_total"]) > 0.0 and not bool(st["struck"]) \
		and not bool(st["sunk"])


## Plain read-only summary for a HUD or a save. No rng, no references to live objects.
func snapshot(st: Dictionary) -> Dictionary:
	return {
		"state": String(st["state"]),
		"state_t": float(st["state_t"]),
		"duration": float(st["duration"]),
		"telegraph": float(st["telegraph_total"]),
		"telegraph_left": maxf(0.0, TELEGRAPH - float(st["state_t"]))
			if telegraphing(st) else 0.0,
		"warning": _warn_text(String(st["state"])) if telegraphing(st) else "",
		"gap": float(st["gap"]),
		"ship_hull": float(st["ship_hull"]),
		"ship_crew": int(st["ship_crew"]),
		"monster_hull": float(st["monster_hull"]),
		"t": float(st["t"]),
		"seed": int(st["seed"]),
		"hits": int(st["hits"]),
		"misses": int(st["misses"]),
		"spoiled": int(st["spoiled"]),
		"attacks": int(st["attacks"]),
		"sunk": bool(st["sunk"]),
	}


## The fixture a tier-1 skiff fights with: 140 hull, 4 hands at 0.25 skill.
func tier1_ctx(ship_speed: float = 0.0, grapeshot: float = 0.0) -> Dictionary:
	return {
		"ship_speed": ship_speed,
		"crew": TIER1_CREW,
		"crew_skill": TIER1_SKILL,
		"grapeshot": grapeshot,
	}


## The contract warranty, run here so a test (and the orchestrator) can assert it:
## a tier-1 skiff held at `TIER1_SPEED` survives >= 25 s; held still it sinks <= 12 s.
## `running` picks the scenario. Returns {"sunk", "survived", "hits", "misses",
## "states", "snap"} where survived is the sink time or max_t when it never sinks.
func warranty(seed_value: int, running: bool, max_t: float = 60.0,
		dt: float = 1.0 / 30.0) -> Dictionary:
	var st: Dictionary = setup(seed_value)
	var ctx: Dictionary = tier1_ctx(TIER1_SPEED if running else STILL_SPEED)
	var states: Dictionary = {}
	var steps: int = int(ceil(max_t / dt))
	var survived: float = max_t
	for i in steps:
		var out: Dictionary = tick(st, dt, ctx)
		states[String(st["state"])] = true
		if bool(out["sunk"]):
			survived = float(st["t"])
			break
	return {
		"sunk": bool(st["sunk"]),
		"survived": survived,
		"hits": int(st["hits"]),
		"misses": int(st["misses"]),
		"states": states,
		"snap": snapshot(st),
	}


# --------------------------------------------------------------- state machine

func _enter(st: Dictionary, state: String) -> void:
	var rng: RandomNumberGenerator = st["rng"]
	st["state"] = state
	st["state_t"] = 0.0
	st["warned"] = false
	st["struck"] = false
	st["telegraph"] = 0.0
	st["telegraph_total"] = 0.0
	st["duration"] = 0.0
	st["warning"] = ""
	match state:
		S_SURFACE:
			st["duration"] = rng.randf_range(SURFACE_TIME.x, SURFACE_TIME.y)
		S_CIRCLE:
			st["duration"] = rng.randf_range(CIRCLE_TIME.x, CIRCLE_TIME.y)
		S_RAM:
			st["telegraph_total"] = TELEGRAPH
			st["telegraph"] = TELEGRAPH
			st["duration"] = TELEGRAPH + RAM_RECOVER
			st["warning"] = _warn_text(S_RAM)
		S_BITE:
			st["telegraph_total"] = TELEGRAPH
			st["telegraph"] = TELEGRAPH
			st["duration"] = TELEGRAPH + BITE_RECOVER
			st["warning"] = _warn_text(S_BITE)
		S_SOUND:
			st["duration"] = rng.randf_range(SOUND_TIME.x, SOUND_TIME.y)
			st["cycle_attacks"] = 0
		_:
			st["duration"] = 1.0


func _warn_text(state: String) -> String:
	if state == S_RAM:
		return "The sea boils off the beam — it is going to ram!"
	if state == S_BITE:
		return "Jaws break the surface — it is going to bite!"
	return ""


func _move_gap(st: Dictionary, dt: float, speed: float) -> void:
	var gap: float = float(st["gap"])
	match String(st["state"]):
		S_SURFACE:
			gap = move_toward(gap, START_GAP, 2.0 * dt)
		S_CIRCLE:
			var target: float = CIRCLE_TARGET + CIRCLE_LEAD * speed
			gap = move_toward(gap, target, CIRCLE_RATE * dt)
		S_RAM:
			if not bool(st["struck"]):
				gap -= maxf(RAM_SPEED - speed, -RAM_SPEED) * dt
		S_BITE:
			if not bool(st["struck"]):
				gap -= maxf(BITE_SPEED - speed, -BITE_SPEED) * dt
		S_SOUND:
			gap += (SOUND_GAP_RATE + speed * 0.5) * dt
	st["gap"] = maxf(gap, 0.0)


func _next_state(st: Dictionary) -> String:
	var cur: String = String(st["state"])
	match cur:
		S_SURFACE:
			return S_CIRCLE
		S_CIRCLE:
			var nxt: String = S_BITE if String(st["last_attack"]) == S_RAM else S_RAM
			return nxt
		S_RAM, S_BITE:
			st["cycle_attacks"] = int(st["cycle_attacks"]) + 1
			st["attacks"] = int(st["attacks"]) + 1
			st["last_attack"] = cur
			if int(st["cycle_attacks"]) >= ATTACKS_PER_CYCLE:
				return S_SOUND
			if float(st["gap"]) <= PRESS_GAP:
				return S_BITE if cur == S_RAM else S_RAM
			return S_CIRCLE
		S_SOUND:
			return S_SURFACE
	return S_SURFACE


func _resolve(st: Dictionary, ctx: Dictionary, speed: float) -> Dictionary:
	var attack: String = String(st["state"])
	var gap: float = float(st["gap"])
	var reach: float = RAM_REACH if attack == S_RAM else BITE_REACH
	var landed: bool = gap <= reach
	var grapes: float = clampf(float(ctx.get("grapeshot", 0.0)), 0.0, 1.0)
	var base_hull: float = RAM_HULL_DMG if attack == S_RAM else BITE_HULL_DMG
	var base_crew: int = RAM_CREW_DMG if attack == S_RAM else BITE_CREW_DMG
	var crew: int = int(ctx.get("crew", st["ship_crew"]))
	var skill: float = clampf(float(ctx.get("crew_skill", st.get("crew_skill", 0.0))), 0.0, 1.0)
	var crew_ready: float = clampf(float(crew) / CREW_FULL, 0.0, 1.0)
	var crew_mult: float = 1.0 - CREW_MITIGATION * crew_ready * skill

	if not landed:
		st["misses"] = int(st["misses"]) + 1
		return {
			"type": "miss", "attack": attack, "t": float(st["t"]), "gap": gap,
			"hull_dmg": 0.0, "crew_dmg": 0, "monster_dmg": 0.0,
			"text": "It lunges and misses — %s clears by %.1f m" % [
				"the hull" if speed > 0.5 else "an arm's length", gap],
		}
	if grapes >= GRAPES_SPOIL:
		# a full volley turns the beast aside: no damage, the beast bleeds instead
		st["spoiled"] = int(st["spoiled"]) + 1
		st["misses"] = int(st["misses"]) + 1
		st["monster_hull"] = maxf(0.0, float(st["monster_hull"]) - GRAPE_SPOIL_DMG)
		return {
			"type": "spoiled", "attack": attack, "t": float(st["t"]), "gap": gap,
			"hull_dmg": 0.0, "crew_dmg": 0, "monster_dmg": GRAPE_SPOIL_DMG,
			"text": "Grapeshot turns it aside — the strike never lands",
		}
	var mult: float = crew_mult * (1.0 - GRAPES_MITIGATION * grapes)
	var hull_dmg: float = base_hull * mult
	var crew_dmg: int = base_crew
	if crew_dmg > 0:
		crew_dmg = maxi(1, int(round(float(base_crew) * (0.35 + 0.65 * (1.0 - crew_ready * skill)))))
	st["hits"] = int(st["hits"]) + 1
	st["ship_hull"] = maxf(0.0, float(st["ship_hull"]) - hull_dmg)
	st["ship_crew"] = maxi(0, int(st["ship_crew"]) - crew_dmg)
	if grapes > 0.0:
		st["monster_hull"] = maxf(0.0, float(st["monster_hull"]) - GRAPE_SOAK_DMG * grapes)
	if float(st["ship_hull"]) <= 0.0:
		st["sunk"] = true
	return {
		"type": "hit", "attack": attack, "t": float(st["t"]), "gap": gap,
		"hull_dmg": hull_dmg, "crew_dmg": crew_dmg,
		"monster_dmg": GRAPE_SOAK_DMG * grapes,
		"mitigation": mult,
		"text": ("The ram smashes the hull for %.0f" if attack == S_RAM
			else "The jaws take %.0f off the hull") % hull_dmg,
	}


func _seed_of(kind: String, seed_value: int) -> int:
	var h: int = 5381
	for i in kind.length():
		h = ((h * 33) ^ kind.unicode_at(i)) & 0x7FFFFFFF
	var s: int = seed_value & 0x7FFFFFFF
	h = ((h * 33) ^ s) & 0x7FFFFFFF
	h = ((h * 33) ^ ((s >> 13) | 1)) & 0x7FFFFFFF
	return maxi(h, 1)
