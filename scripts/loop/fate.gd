extends RefCounted
## Fate after the sea takes a pirate (contract addendum round 11).
##
## Pure module: no autoloads, no class_name, no prints, no node access. Every function
## is deterministic for its arguments; escape_roll() consumes exactly one random draw
## from the rng it is handed and nothing else in this file touches randomness.
##
## Rules (frozen by the contract addendum round 11):
##   escape_roll      chance = clamp(0.22 + 0.35 * mean sailor + 0.15 with lifeboat, 0.05, 0.9)
##                    survivors = clamp(1 + int(alive * 0.5), 1, alive); an empty crew
##                    (no living sailor) gives chance 0.05 and survivors 1 (the captain).
##                    `survivors` is the count the roll would leave afloat and is reported
##                    regardless of `escaped` (the scene decides what to do with a failed roll).
##   stash_share      rate clamped to 0..1, purse max 0, parts always sum to the purse.
##   corpse_marker    the sunken purse: deep-copied cargo, stale_after = day + 3.
##   can_recover      within 40 m and neither stale (day >= stale_after) nor taken.
##   capture_outcome  fled / ransom / gallows from renown, crew skill and the hidden reserve.
##   restart_penalty  halved renown, empty purse, two best survivors, half the stash, a fisher.
##
## Dead crew (health <= DEAD_HEALTH) never count for a mean and never survive.
## Non-finite inputs (NAN / INF) are folded to a finite fallback before any arithmetic.

const DEAD_HEALTH := 0.05

const ESCAPE_BASE := 0.22
const ESCAPE_SKILL_WEIGHT := 0.35
const ESCAPE_LIFEBOAT_BONUS := 0.15
const ESCAPE_CHANCE_MIN := 0.05
const ESCAPE_CHANCE_MAX := 0.9

const RECOVER_RADIUS := 40.0
const CORPSE_STALE_DAYS := 3.0
const CORPSE_LABEL := "Sunken purse of the Black Wake"

const RANSOM_RENOWN := 400
const FLED_RENOWN := 700
const RANSOM_CREW_SKILL := 0.5
const RANSOM_STASH_RATE := 0.8
const RANSOM_BASE := 400.0

const RESTART_RENOWN_RATE := 0.5
const RESTART_STASH_RATE := 0.5
const RESTART_CREW_KEEP := 2
const RESTART_SHIP := "fisher"

const SKILL_KEYS: Array = ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]


# --- lifeboat -------------------------------------------------------------------------

static func escape_roll(crew: Array, has_lifeboat: bool, rng: RandomNumberGenerator) -> Dictionary:
	var alive: int = 0
	var sailor_sum: float = 0.0
	for m in crew:
		if not _is_alive(m):
			continue
		alive += 1
		sailor_sum += _skill(m, "sailor")
	var chance: float = ESCAPE_CHANCE_MIN
	if alive > 0:
		var mean_sailor: float = sailor_sum / float(alive)
		var bonus: float = ESCAPE_LIFEBOAT_BONUS if has_lifeboat else 0.0
		chance = clampf(ESCAPE_BASE + ESCAPE_SKILL_WEIGHT * mean_sailor + bonus, ESCAPE_CHANCE_MIN, ESCAPE_CHANCE_MAX)
	chance = clampf(_fin(chance), ESCAPE_CHANCE_MIN, ESCAPE_CHANCE_MAX)
	var survivors: int = 1
	if alive > 0:
		survivors = clampi(1 + int(float(alive) * 0.5), 1, alive)
	var roll: float = 1.0
	if rng != null:
		roll = _fin(rng.randf(), 1.0)
	var escaped: bool = roll < chance
	var reason: String = ""
	if escaped:
		if has_lifeboat:
			reason = "The boat rides the swell and the sea lets you pass."
		else:
			reason = "The crew strikes out for the shallows and the tide spares them."
	else:
		if has_lifeboat:
			reason = "The boat swamps under the weight of the drowning deck."
		else:
			reason = "The deck goes under and the sea keeps what it takes."
	return {"escaped": escaped, "chance": chance, "survivors": survivors, "reason": reason}


# --- hidden reserve -------------------------------------------------------------------

static func stash_share(purse: float, rate: float = 0.25) -> Dictionary:
	var total: float = maxf(_fin(purse), 0.0)
	var r: float = clampf(_fin(rate), 0.0, 1.0)
	var to_stash: float = clampf(total * r, 0.0, total)
	return {"to_stash": to_stash, "to_purse": total - to_stash}


# --- corpse marker (souls-like recovery) ----------------------------------------------

static func corpse_marker(pos: Vector2, purse: float, cargo: Dictionary, day: float) -> Dictionary:
	var gold: float = maxf(_fin(purse), 0.0)
	var d: float = _fin(day)
	var copy: Dictionary = {}
	if cargo != null:
		copy = cargo.duplicate(true)
	return {
		"pos": pos,
		"gold": gold,
		"cargo": copy,
		"day": d,
		"stale_after": d + CORPSE_STALE_DAYS,
		"label": CORPSE_LABEL
	}


static func can_recover(marker: Dictionary, player_pos: Vector2, day: float) -> Dictionary:
	if marker == null or not marker.has("pos") or not (marker.get("pos") is Vector2):
		return {
			"recoverable": false,
			"within": false,
			"stale": true,
			"distance": 0.0,
			"reason": "No sunken purse lies waiting on this tide."
		}
	var mpos: Vector2 = marker.get("pos")
	var distance: float = player_pos.distance_to(mpos)
	if not is_finite(distance):
		# A broken position can never be walked back to; stay finite and out of range.
		distance = RECOVER_RADIUS + 1.0
	var d: float = _fin(day)
	var day_fallback: float = _fin(marker.get("day")) + CORPSE_STALE_DAYS
	var stale_after: float = _fin(marker.get("stale_after"), day_fallback) if marker.has("stale_after") else day_fallback
	var taken: bool = bool(marker.get("taken", false))
	var stale: bool = d >= stale_after or taken
	var within: bool = distance <= RECOVER_RADIUS
	var recoverable: bool = within and not stale
	var reason: String = ""
	if recoverable:
		reason = "The mark holds and the purse is yours again."
	elif taken:
		reason = "Another hand already emptied this purse."
	elif stale:
		reason = "Three days of tide have carried the purse away."
	else:
		reason = "Too far off the mark; walk the red cross down."
	return {
		"recoverable": recoverable,
		"within": within,
		"stale": stale,
		"distance": distance,
		"reason": reason
	}


# --- capture --------------------------------------------------------------------------

static func capture_outcome(renown: int, crew: Array, stash: float) -> Dictionary:
	var ren: float = maxf(_fin(renown), 0.0)
	var reserve: float = maxf(_fin(stash), 0.0)
	var skill: float = _mean_crew_skill(crew if crew != null else [])
	if reserve > 0.0 and ren >= float(FLED_RENOWN):
		return {
			"fate": "fled",
			"ransom": 0.0,
			"reason": "A corsair's name opens a door the noose cannot shut."
		}
	if ren >= float(RANSOM_RENOWN) and skill >= RANSOM_CREW_SKILL:
		var ransom: float = maxf(minf(reserve * RANSOM_STASH_RATE, RANSOM_BASE + ren), 0.0)
		return {
			"fate": "ransom",
			"ransom": ransom,
			"reason": "The clerk weighs the hidden gold and names his price."
		}
	return {
		"fate": "gallows",
		"ransom": 0.0,
		"reason": "Nobody pays coin for that name, so the yardarm settles it."
	}


# --- restart penalty ------------------------------------------------------------------

static func restart_penalty(player: Dictionary) -> Dictionary:
	var p: Dictionary = {}
	if player != null:
		p = player.duplicate(true)
	var old_renown_f: float = _fin(p.get("renown"))
	var old_renown: int = int(old_renown_f)
	var new_renown: int = int(old_renown_f * RESTART_RENOWN_RATE)
	var old_gold: float = _fin(p.get("gold"))
	var old_stash: float = maxf(_fin(p.get("stash")), 0.0)
	var old_crew: Array = []
	if p.get("crew") is Array:
		old_crew = p.get("crew")
	var kept: Array = _best_members(old_crew, RESTART_CREW_KEEP)
	var old_deaths: int = int(maxf(_fin(p.get("deaths")), 0.0))
	var new_stash: float = old_stash * RESTART_STASH_RATE
	p["renown"] = new_renown
	p["gold"] = 0.0
	p["wanted"] = 0.0
	p["deaths"] = old_deaths + 1
	p["stash"] = new_stash
	p["crew"] = kept
	p["ship_id"] = RESTART_SHIP
	# p["corpse"] stays as copied; the scene writes the new marker.
	var lost: Dictionary = {
		"gold": maxf(old_gold, 0.0),
		"renown": int(maxf(float(old_renown - new_renown), 0.0)),
		"crew": old_crew.size() - kept.size(),
		"stash": old_stash - new_stash
	}
	return {"player": p, "lost": lost}


# --- internals ------------------------------------------------------------------------

static func _fin(v: Variant, fallback: float = 0.0) -> float:
	## Finite float or the fallback: NAN / INF / junk never leak into arithmetic.
	if v is int or v is float:
		var f: float = float(v)
		if is_finite(f):
			return f
	return fallback


static func _is_alive(m: Variant) -> bool:
	if not (m is Dictionary):
		return false
	return _fin(m.get("health", 1.0), 1.0) > DEAD_HEALTH


static func _skill(m: Variant, key: String) -> float:
	if not (m is Dictionary):
		return 0.0
	var skills = m.get("skills", {})
	if not (skills is Dictionary):
		return 0.0
	return maxf(_fin(skills.get(key, 0.0)), 0.0)


static func _mean_skill(m: Variant) -> float:
	## Mean of the six crew skills; a missing or broken skill counts as 0.
	if not (m is Dictionary):
		return 0.0
	var total: float = 0.0
	for key in SKILL_KEYS:
		total += _skill(m, key)
	return total / float(SKILL_KEYS.size())


static func _mean_crew_skill(crew: Array) -> float:
	var alive: int = 0
	var total: float = 0.0
	for m in crew:
		if not _is_alive(m):
			continue
		alive += 1
		total += _mean_skill(m)
	if alive == 0:
		return 0.0
	return total / float(alive)


static func _best_members(crew: Array, keep: int) -> Array:
	## The `keep` best living members by mean skill, best first. Ties keep the earlier
	## index so the outcome is deterministic without relying on sort stability.
	var scored: Array = []
	for i in crew.size():
		var m = crew[i]
		if not _is_alive(m):
			continue
		scored.append({"idx": i, "score": _mean_skill(m), "member": m})
	var picked: Array = []
	while picked.size() < keep and scored.size() > 0:
		var best: int = 0
		for j in range(1, scored.size()):
			if scored[j]["score"] > scored[best]["score"]:
				best = j
		picked.append(scored[best]["member"])
		scored.remove_at(best)
	return picked
