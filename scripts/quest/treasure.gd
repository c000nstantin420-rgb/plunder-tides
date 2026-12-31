extends RefCounted
## Treasure charts, buried hoards, digging and the three legendary prizes.
## Contract rounds 4 and 5. Pure leaf module: no autoloads, no class_name, no prints.
## Every function that needs chance takes a seeded RandomNumberGenerator and never
## touches the global RNG, so a save-scum reload gives the same chart.
##
## Map dict (make_map / bury):
##   {"pos": Vector2, "value": int, "made_day": float, "name": String, "bearing": int,
##    "distance_m": float, "found": bool, "dug": bool}
## bury() returns the same shape with "name": "Your hoard" plus "gold" (alias of value)
## and "value" so dig_at() reads both the same way.

const DIG_RADIUS_M := 25.0
const DIST_MIN := 40.0
const DIST_MAX := 900.0
const VALUE_CLAMP_MAX := 4000000

const COMPASS := [
	"North", "North-east", "East", "South-east",
	"South", "South-west", "West", "North-west"
]

const NAME_PATTERNS := [
	"Chart of the %s",
	"Chart of the %s",
	"Chart of the %s",
	"Map of the %s",
	"The %s Chart"
]

const NAME_NOUNS := [
	"Black Tooth", "Drowned Bell", "Salt Widow", "Broken Compass", "Grey Sister",
	"Hollow Reef", "Weeping Skull", "Lost Lantern", "Iron Maw", "Dead Calm",
	"Sunken Crown", "Rusty Anchor", "Blind Navigator", "Widow's Steps", "Cold Hearth",
	"Nine Fathoms", "White Squall", "Copper Saint", "Bitter Tide", "Gallows Tree"
]

const SPOTS := [
	"under the third cove.",
	"past the black reef.",
	"where the palms lean.",
	"at the dead man's tree.",
	"beneath the split rock.",
	"in the lee of the tall dune.",
	"by the old fire ring.",
	"where the fresh water seeps.",
	"under the leaning stone.",
	"in the shadow of the lookout.",
	"above the high water line.",
	"where the wreck timbers end."
]

const LEGENDS := [
	{
		"id": "crown_of_tides",
		"item": "crown_of_tides",
		"name": "The Crown of Tides",
		"value": 4000,
		"renown": 250,
		"desc": "A siren's crown of green gold; the sea goes quiet around the man who wears it."
	},
	{
		"id": "kraken_eye",
		"item": "kraken_eye",
		"name": "The Kraken's Eye",
		"value": 6500,
		"renown": 700,
		"desc": "A glassy orb cut from something that was still looking at you. Monsters lose your scent."
	},
	{
		"id": "adria_wrath",
		"item": "adria_wrath",
		"name": "Adria's Wrath",
		"value": 9000,
		"renown": 1200,
		"desc": "The last gun of the Empress of Saltmouth, and the reason her name is still cursed."
	}
]

# ------------------------------------------------------------------------- charts

## Make a treasure chart. bearing is compass (0 = north, 0..359); distance_m 40..900.
func make_map(pos: Vector2, value: int, day: float, rng: RandomNumberGenerator) -> Dictionary:
	rng = _rng_or(rng, 1)
	var safe_pos: Vector2 = _safe_vec(pos)
	var val: int = clampi(value, 0, VALUE_CLAMP_MAX)
	var made: float = _safe_float(day, 0.0)
	var pat: String = String(NAME_PATTERNS[rng.randi_range(0, NAME_PATTERNS.size() - 1)])
	var noun: String = String(NAME_NOUNS[rng.randi_range(0, NAME_NOUNS.size() - 1)])
	var map_name: String = pat % noun
	var bearing: int = rng.randi_range(0, 359)
	var dist: float = snappedf(rng.randf_range(DIST_MIN, DIST_MAX), 0.1)
	dist = clampf(dist, DIST_MIN, DIST_MAX)
	return {
		"pos": safe_pos,
		"value": val,
		"made_day": made,
		"name": map_name,
		"bearing": bearing,
		"distance_m": dist,
		"found": false,
		"dug": false
	}

## English pirate-voice line: "South-west, 340 fathoms, under the third cove."
## ASCII only, and safe on a half-built map dict.
func hint(map: Dictionary) -> String:
	var bearing: int = _safe_int(map.get("bearing", 0), 0)
	bearing = ((bearing % 360) + 360) % 360
	var dist: float = _safe_float(map.get("distance_m", 0.0), 0.0)
	dist = clampf(dist, 0.0, DIST_MAX)
	var dir: String = COMPASS[int(round(float(bearing) / 45.0)) % 8]
	var map_name: String = String(map.get("name", ""))
	var spot: String = String(SPOTS[absi(map_name.hash()) % SPOTS.size()])
	var fathoms: int = int(round(dist))
	return "%s, %d fathoms, %s" % [dir, fathoms, spot]

## Bury your own hoard. gold is clamped >= 0; crew is the party that digs (not mutated).
func bury(world_pos: Vector2, gold: int, day: float, crew: Array, rng: RandomNumberGenerator) -> Dictionary:
	# crew shape does not change the mark; it only matters to the caller's fatigue.
	var _crew_count: int = crew.size() if typeof(crew) == TYPE_ARRAY else 0
	rng = _rng_or(rng, 2)
	var safe_pos: Vector2 = _safe_vec(world_pos)
	var g: int = clampi(gold, 0, VALUE_CLAMP_MAX)
	var made: float = _safe_float(day, 0.0)
	# One rng draw so a hoard carries a stable private bearing for the chart mark.
	var bearing: int = rng.randi_range(0, 359)
	return {
		"pos": safe_pos,
		"gold": g,
		"value": g,
		"made_day": made,
		"name": "Your hoard",
		"bearing": bearing,
		"distance_m": 0.0,
		"found": false,
		"dug": false
	}

## Dig at pos. Success when pos is within 25 m of map.pos.
## gold = value * clamp(0.2 + 0.8 * tool_quality, 0.4, 1.6)  (0.5 -> 60 %, 1.0 -> 100 %, 1.5 -> 140 %)
## A wrong spot sets nothing; a dug map can never be dug twice.
func dig_at(map: Dictionary, pos: Vector2, tool_quality: float) -> Dictionary:
	var already: bool = bool(map.get("dug", false))
	if already:
		return {
			"ok": false,
			"gold": 0,
			"reason": "That hole is already dug and the sand has settled. Nothing left in it but your own footprints.",
			"dug": true
		}
	if not map.has("pos") or typeof(map["pos"]) != TYPE_VECTOR2:
		return {
			"ok": false,
			"gold": 0,
			"reason": "The chart has no mark on it, so there is nowhere to put the shovel.",
			"dug": false
		}
	var spot: Vector2 = map["pos"]
	if not _vec_finite(spot) or not _vec_finite(pos):
		return {
			"ok": false,
			"gold": 0,
			"reason": "The ground will not hold still long enough to dig. Bad bearings, that.",
			"dug": false
		}
	var gap: float = spot.distance_to(pos)
	if gap > DIG_RADIUS_M:
		return {
			"ok": false,
			"gold": 0,
			"reason": "Wrong patch of sand. %d paces off, and there is nothing here but crabs." % int(round(gap)),
			"dug": false
		}
	var base_val: float = _safe_float(map.get("value", map.get("gold", 0)), 0.0)
	base_val = clampf(base_val, 0.0, float(VALUE_CLAMP_MAX))
	var q: float = _safe_float(tool_quality, 1.0)
	var factor: float = clampf(0.2 + 0.8 * q, 0.4, 1.6)
	var gold: int = int(round(base_val * factor))
	if gold < 0:
		gold = 0
	map["dug"] = true
	map["found"] = true
	return {
		"ok": true,
		"gold": gold,
		"reason": "The blade strikes wood. The chest comes up heavy and the crew stops complaining for once.",
		"dug": true
	}

# ------------------------------------------------------------------------- legends

## The three legendary treasures. index wraps (and negative indexes work).
## pos is a deterministic world offset from the seed, not a world coordinate.
func legend_seed(index: int) -> Dictionary:
	var n: int = LEGENDS.size()
	var i: int = ((index % n) + n) % n
	var def: Dictionary = LEGENDS[i]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 + i * 104729
	var pos := Vector2(
		snappedf(rng.randf_range(-2200.0, 2200.0), 0.1),
		snappedf(rng.randf_range(-2200.0, 2200.0), 0.1)
	)
	var value: int = int(def.get("value", 0))
	return {
		"id": String(def.get("id", "")),
		"item": String(def.get("item", "")),
		"name": String(def.get("name", "")),
		"pos": pos,
		"value": value,
		"gold": value,
		"renown": int(def.get("renown", 0)),
		"legendary": true,
		"desc": String(def.get("desc", "")),
		"index": i
	}

## Number of legendary chains (3).
func legend_count() -> int:
	return LEGENDS.size()

# ------------------------------------------------------------------------- internals

func _rng_or(rng: RandomNumberGenerator, fallback_seed: int) -> RandomNumberGenerator:
	if rng != null:
		return rng
	var r := RandomNumberGenerator.new()
	r.seed = fallback_seed
	return r

func _vec_finite(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)

func _safe_vec(v: Vector2) -> Vector2:
	if not _vec_finite(v):
		return Vector2.ZERO
	return v

func _safe_float(v, fallback: float) -> float:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return fallback
	var f: float = float(v)
	if not is_finite(f):
		return fallback
	return f

func _safe_int(v, fallback: int) -> int:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return fallback
	var f: float = float(v)
	if not is_finite(f):
		return fallback
	return int(round(f))
