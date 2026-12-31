extends RefCounted
## Plunder Tides — ambient spawn director.
##
## Decides what the sea should put on the player's horizon. Ambient spawns are
## 0..3 intents of kind merchant / naval / monster / siren, weighted by region
## danger, wanted level, region heat and time of day. Calm waters bring trade;
## a hot name brings the navy; dangerous night waters bring things with teeth.
##
## Pure leaf module: no autoloads, no prints. Every draw comes from a local
## RandomNumberGenerator seeded by the ambient() call, so the same seed and the
## same inputs always produce the same spawns.

const KINDS: Array = ["merchant", "naval", "monster", "siren"]
const MERCHANT_IDS: Array = ["fisher", "brig_a", "galleon_a"]
const MONSTER_IDS: Array = ["sea_serpent", "kraken"]
const SIREN_IDS: Array = ["siren"]
const DEFAULT_MIN: Dictionary = {
	"watch": 20.0, "cutter": 45.0, "hunter": 60.0, "squadron": 80.0, "admiral": 100.0
}
const TIER_RANK: Dictionary = {
	"watch": 0, "cutter": 1, "hunter": 2, "squadron": 3, "admiral": 4
}

var _seed: int = 1
var _rng := RandomNumberGenerator.new()


func _init(p_seed: int = 1) -> void:
	_seed = p_seed
	_rng.seed = p_seed


## Spawn intents for one ambient roll.
## ctx may carry "day_frac" (0 midnight .. 1 midnight); region may too.
func ambient(rng_seed: int, region: Dictionary, wanted: float, region_heat: float,
		tiers: Dictionary, ctx: Dictionary = {}) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(rng_seed)

	var danger: float = clampf(float(region.get("danger", 0.0)), 0.0, 1.0)
	var heat: float = clampf(float(region_heat), 0.0, 1.0)
	var want: float = clampf(wanted, 0.0, 100.0)
	var day_frac: float = clampf(
		float(ctx.get("day_frac", region.get("day_frac", 0.5))), 0.0, 1.0
	)
	var night: float = clampf(1.0 - sin(day_frac * PI), 0.0, 1.0)

	var count: int = rng.randi_range(0, 3)
	var out: Array = []
	for i in range(count):
		var kind: String = _pick_kind(rng, danger, want, heat, night, region)
		out.append({
			"kind": kind,
			"ship_id": _ship_id_for(rng, kind, want, tiers),
			"distance": _distance_for(rng, kind)
		})
	return out


## How many hostile/ambient contacts a region should support. Always 3..7.
func desired_count(region: Dictionary, wanted: float) -> int:
	var danger: float = clampf(float(region.get("danger", 0.0)), 0.0, 1.0)
	var want: float = clampf(wanted, 0.0, 100.0)
	var n: float = 3.0 + danger * 2.0 + (want / 100.0) * 2.0
	return clampi(int(round(n)), 3, 7)


# ------------------------------------------------------------------ pieces --

func _pick_kind(rng: RandomNumberGenerator, danger: float, want: float,
		heat: float, night: float, region: Dictionary) -> String:
	var weights: Dictionary = _weights(danger, want, heat, night, region)
	var total: float = 0.0
	for k in KINDS:
		total += maxf(float(weights.get(k, 0.0)), 0.0)
	if total <= 0.000001:
		return "merchant"
	var roll: float = rng.randf() * total
	for k in KINDS:
		roll -= maxf(float(weights.get(k, 0.0)), 0.0)
		if roll <= 0.0:
			return String(k)
	return "merchant"


func _weights(danger: float, want: float, heat: float, night: float,
		region: Dictionary) -> Dictionary:
	var faction: String = String(region.get("faction", "neutral"))
	var merchant: float = 1.0 + (1.0 - danger) * 1.6 + (1.0 - night) * 0.8
	merchant -= want * 0.012 + heat * 0.3
	merchant = maxf(merchant, 0.05)

	var naval: float = 0.22 + want * 0.045 + heat * 1.0
	naval += maxf(0.0, want - 60.0) * 0.03
	if faction == "crown":
		naval += 0.4
	if faction == "pirate":
		naval = 0.0

	var monster: float = 0.12 + danger * danger * 2.6 + danger * 0.4 + night * danger * 1.4
	var siren: float = 0.08 + danger * 1.3 + night * 0.8

	return {
		"merchant": merchant,
		"naval": naval,
		"monster": monster,
		"siren": siren
	}


func _ship_id_for(rng: RandomNumberGenerator, kind: String, want: float,
		tiers: Dictionary) -> String:
	match kind:
		"merchant":
			return String(MERCHANT_IDS[rng.randi_range(0, MERCHANT_IDS.size() - 1)])
		"monster":
			return String(MONSTER_IDS[rng.randi_range(0, MONSTER_IDS.size() - 1)])
		"siren":
			return String(SIREN_IDS[0])
		"naval":
			return _naval_ship(rng, want, tiers)
		_:
			return "fisher"


func _naval_ship(rng: RandomNumberGenerator, want: float, tiers: Dictionary) -> String:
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
			ships = entry
			mn = float(DEFAULT_MIN.get(_canonical(String(key)), 999.0))
		else:
			continue
		var canon: String = _canonical(String(key))
		if want + 0.0001 < mn:
			continue
		var rank: int = int(TIER_RANK.get(canon, -1))
		if rank > best_rank or (rank == best_rank and mn > best_min):
			best_key = String(key)
			best_rank = rank
			best_min = mn
			best_ships = ships
	if best_key == "" or best_ships.is_empty():
		return "naval_cutter"
	return String(best_ships[rng.randi_range(0, best_ships.size() - 1)])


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


func _distance_for(rng: RandomNumberGenerator, kind: String) -> float:
	match kind:
		"monster":
			return rng.randf_range(260.0, 720.0)
		"siren":
			return rng.randf_range(300.0, 780.0)
		"naval":
			return rng.randf_range(340.0, 860.0)
		_:
			return rng.randf_range(320.0, 900.0)
