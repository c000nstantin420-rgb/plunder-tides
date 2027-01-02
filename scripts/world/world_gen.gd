extends RefCounted
## WorldGen — infinite, deterministic, seeded chunk world for Plunder Tides.
##
## Leaf module: no autoloads, no class_name, no prints. Everything is derived from the
## seed plus integer chunk / region coordinates, so any chunk can be regenerated at any
## time and always gives the same result. Nothing in the returned data needs an engine
## object, so the dictionaries stay deep-copyable for saves.
##
## Height field: a deep sea floor from FastNoiseLite, lifted by island bumps that are
## generated per chunk (a main island plus the odd islet). An island is always looked up through
## the 3x3 chunk neighbourhood, so height() agrees with what chunk_features() reports
## no matter in which order chunks were asked for.
##
## All labels are English. Ports come from PORT_PREFIX x PORT_SUFFIX ("Hawkhaven", "Gullreach"),
## sea regions from SEA_PREFIX x SEA_SUFFIX ("Blue Sound", "Gull Reach", "Cormorant Channel"):
## two words, 3..22 characters, never a German word. The sea label budget is also a pixel
## budget: SEA_NAME_MAX_PX is the text run the HUD region strip can show at 14 px type.
##
## Names: a port (or a sea region) draws its candidate from the fixed word tables exactly as
## before, but the instance keeps a name registry. A candidate that is already taken is
## advanced to the next pair in a fixed rotation (prefix-major over PORT_PREFIX x PORT_SUFFIX),
## never re-rolled, so two ports of one world can never share a label while the same seed and
## the same generation order still produce the very same names. Only a world that has taken all
## 800 port pairs falls back to a suffix built from NAME_SUFFIX_CHARS, and the very last resort
## is the port id itself; both stay inside the 3..18 character label budget.

const CHUNK := 256.0
const REGION_CHUNKS := 3
const REGION_SIZE := CHUNK * float(REGION_CHUNKS)

# Good ids as defined by scripts/data/goods.gd (kept local so the module stays a leaf).
const GOODS := [
	"grain", "fish", "salt", "sugar", "coffee", "tobacco", "rum", "timber", "hemp", "tar",
	"iron", "cotton", "indigo", "medicine", "silk", "spice", "porcelain", "gunpowder",
	"ivory", "wine", "silverwork", "pearls"
]

# Contract enums (mirrored here so the module never needs DB / data files).
const BIOMES := ["sand", "jungle", "rock", "swamp"]
const HAZARD_TYPES := ["monster", "siren", "storm", "reef"]
const FACTIONS := ["crown", "pirate", "neutral"]
const PORT_TYPES := ["trading", "naval", "haven", "village"]
const SERVICES := ["market", "shipyard", "tavern", "governor", "repair", "black_market", "dock", "anchor"]

const SEA_FLOOR_MEAN := -17.0
const SEA_FLOOR_AMP := 13.0
const ISLAND_MIN_R := 75.0
const ISLAND_MAX_R := 155.0
const ISLAND_WARP := 0.16
const PORT_CHANCE := 0.78
const HAVEN_MIN_DIST := 3200.0
const ROUTE_MIN := 600.0
const ROUTE_MAX := 2600.0
const PIER_DEPTH := 7.5
const APPROACH_DEPTH := -4.0
const LAND_REACH := 400.0

# English sea names in the same two-word compound style as the ports: a nautical modifier plus
# a coastal feature ("Blue Sound", "Gull Reach", "Blackwater Narrows"). The old German table is
# gone; the naming suite keeps its words on a published blacklist and scans 40 seeds for them.
const SEA_PREFIX := [
	"Blue", "Grey", "Red", "Black", "White", "Moon", "Star", "Gull", "Cormorant", "Whale",
	"Shark", "Coral", "Storm", "Gale", "Salt", "Brine", "Mist", "Wild", "Cold", "Dead",
	"Lost", "Hidden", "Broken", "Sunken", "Blackwater"
]
const SEA_SUFFIX := [
	"Channel", "Sound", "Reach", "Strait", "Bay", "Deep", "Bight", "Passage", "Narrows",
	"Roads", "Grounds", "Waters", "Shoals", "Approaches", "Firth", "Branches"
]

const PORT_PREFIX := [
	"Kiel", "Salt", "Black", "Storm", "Gull", "Cormorant", "Widow", "Broken", "Red", "Ashen",
	"Marrow", "Hawk", "Raven", "Crow", "Whale", "Barnacle", "Drift", "Gale", "Copper", "Iron",
	"Amber", "Pearl", "Dun", "Fen", "Moss", "Thorn", "Briar", "Hollow", "Stone", "Grebe",
	"Osprey", "Shark", "Tortoise", "Sable", "Kraken", "Tide", "Surge", "Foam", "Brine", "Coral",
	"Bilge", "Wreck", "Drowned", "Gallows", "Powder", "Lime", "Tobacco", "Sugar", "Mist", "Cinder"
]
const PORT_SUFFIX := [
	"haven", "port", "bay", "cove", "quay", "road", "wick", "ness", "mouth", "harbour",
	"rest", "reach", "sound", "strand", "deep", "holme"
]

# Label budget + the fixed fallback alphabet used only after the whole pair table is taken.
# No I, O, 0 or 1: at 13 px on a chart they read as each other.
const PORT_NAME_MIN_LEN := 3
const PORT_NAME_MAX_LEN := 18
const NAME_SUFFIX_CHARS := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"

# Sea-label budget. A region name is drawn upper-case on the HUD region strip: the strip is
# 340 px wide, the text starts 10 px in (160 px left of centre) and the danger dot sits 150 px
# right of centre, so 305 px is the longest run that cannot reach the dot. DejaVuSans at 14 px
# sets the longest pair in the table well inside that; the naming suite measures every label in
# the real font and enforces it. Labels are 2..3 words and 3..22 characters.
const SEA_NAME_MIN_LEN := 3
const SEA_NAME_MAX_LEN := 22
const SEA_NAME_MIN_WORDS := 2
const SEA_NAME_MAX_WORDS := 3
const SEA_NAME_MAX_PX := 305.0
const SEA_NAME_FONT_PX := 14

const DESC_HAVEN := [
	"Lawless wharf behind a reef; the pirate flag flies and nobody asks for papers.",
	"Smugglers' anchorage where a black market runs openly and the taverns never close.",
	"Hidden roadstead ringed by palms; outcasts keep their ships and their grudges here."
]
const DESC_TRADING := [
	"Busy wharf with a loud market and a tavern that never closes.",
	"Coppered keels crowd the quay; the factor here sets the price of rum.",
	"Deep anchorage and a fat customs house; never short of hands or rum."
]
const DESC_NAVAL := [
	"Crown garrison under a striped flag; the governor keeps a careful ledger.",
	"Stone fort and a navy yard; press gangs work the docks at dawn.",
	"Dry dock and a company of marines; the broadside drills are deafening."
]
const DESC_VILLAGE := [
	"A cluster of fishing huts around a wooden jetty.",
	"Palm-roofed shacks, smoked fish and a single lantern on the pier.",
	"Half a dozen boats and twice as many debts."
]

var seed_value: int = 1

var _ocean: FastNoiseLite
var _warp: FastNoiseLite
var _density: FastNoiseLite

var _chunk_cache: Dictionary = {}
var _island_cache: Dictionary = {}
var _region_cache: Dictionary = {}

var _ports: Array = []
var _port_chunk: Dictionary = {}
var _routes: Array = []
var _routes_dirty: bool = true

# Name registries: lowercase label -> owning id, so a taken label can never be handed out again.
var _port_name_owner: Dictionary = {}
var _region_name_owner: Dictionary = {}
# Every place where a candidate was taken and a rotation had to be applied, in claim order.
var _name_conflicts: Array = []

var _spawn: Vector2 = Vector2.ZERO
var _spawn_done: bool = false


func _init(p_seed: int = 1) -> void:
	seed_value = p_seed
	_ocean = FastNoiseLite.new()
	_ocean.seed = _mix(p_seed + 101)
	_ocean.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_ocean.frequency = 0.0017
	_ocean.fractal_type = FastNoiseLite.FRACTAL_FBM
	_ocean.fractal_octaves = 3
	_ocean.fractal_gain = 0.45
	_warp = FastNoiseLite.new()
	_warp.seed = _mix(p_seed + 202)
	_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_warp.frequency = 0.011
	_warp.fractal_type = FastNoiseLite.FRACTAL_NONE
	_density = FastNoiseLite.new()
	_density.seed = _mix(p_seed + 303)
	_density.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_density.frequency = 0.0006
	_density.fractal_type = FastNoiseLite.FRACTAL_NONE


# --------------------------------------------------------------------------- helpers

static func _mix(v: int) -> int:
	var h: int = v & 0x7FFFFFFFFFFFFFFF
	h = (h ^ (h >> 21)) & 0x7FFFFFFFFFFFFFFF
	h = (h * 2654435761) & 0x7FFFFFFFFFFFFFFF
	h = (h ^ (h >> 13)) & 0x7FFFFFFFFFFFFFFF
	h = (h * 40503) & 0x7FFFFFFFFFFFFFFF
	h = (h ^ (h >> 17)) & 0x7FFFFFFFFFFFFFFF
	return h


static func _hash_str(s: String) -> int:
	var h: int = 5381
	for i in range(s.length()):
		h = ((h * 33) + s.unicode_at(i)) & 0x7FFFFFFFFFFFFFFF
	return h


func _chunk_hash(ci: int, cj: int, salt: int) -> int:
	var h: int = _mix(seed_value + 7919 * salt)
	h = _mix(h + 104729 * (ci + 32768))
	h = _mix(h + 1299709 * (cj + 32768))
	return h


func _rng_for(ci: int, cj: int, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _chunk_hash(ci, cj, salt)
	return rng


func _rng_from_int(v: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = v
	return rng


func _pick(list: Array, rng: RandomNumberGenerator) -> Variant:
	return list[rng.randi_range(0, list.size() - 1)]


func _pick_goods(rng: RandomNumberGenerator, n: int) -> Array:
	var pool: Array = GOODS.duplicate()
	var m: int = mini(n, pool.size())
	for i in range(m):
		var j := rng.randi_range(i, pool.size() - 1)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	return pool.slice(0, m)


# ------------------------------------------------------------------------------ names

## Number of distinct labels a prefix x suffix table can produce.
static func name_slots(prefixes: Array, suffixes: Array) -> int:
	return prefixes.size() * suffixes.size()


## The pair at a flat index, prefix-major: index / suffixes.size() walks the prefixes.
static func _combo_name(prefixes: Array, suffixes: Array, sep: String, idx: int) -> String:
	var sn: int = suffixes.size()
	return "%s%s%s" % [prefixes[idx / sn], sep, suffixes[idx % sn]]


## Claim a unique label for `owner` from `prefixes` x `suffixes`.
##
## `base_idx` is the pair the port/region RNG drew. If the label is free it is returned
## unchanged; otherwise the next pair of the same table is tried, step by step, until a free
## one is found. The rotation is a pure function of the claim order, never a re-roll, so a
## world generated in the same order always spells the same names. Conflicts are recorded so
## callers can report which seed had to rotate.
func _claim_name(registry: Dictionary, base_idx: int, prefixes: Array, suffixes: Array,
		sep: String, owner: String, kind: String) -> String:
	var slots: int = name_slots(prefixes, suffixes)
	for step in range(slots):
		var nm: String = _combo_name(prefixes, suffixes, sep, (base_idx + step) % slots)
		var key := nm.to_lower()
		if registry.has(key):
			continue
		registry[key] = owner
		if step > 0:
			_record_conflict(kind, owner, _combo_name(prefixes, suffixes, sep, base_idx), nm, step)
		return nm
	# Every pair is taken (all 800 port pairs, all 400 region pairs): append a suffix from the
	# fixed alphabet. One character for the first 32, then two, so even a 21-character sea pair
	# stays inside the 22-character label budget.
	var base: String = _combo_name(prefixes, suffixes, sep, base_idx)
	var alpha := NAME_SUFFIX_CHARS
	var n := alpha.length()
	for k in range(1, n * n + 1):
		var tail: String = alpha[k - 1] if k <= n else alpha[(k - 1) / n] + alpha[(k - 1) % n]
		# Trim a base that would overflow the label budget instead of lengthening the label.
		var room: int = PORT_NAME_MAX_LEN - tail.length()
		var cand: String = base.substr(0, mini(base.length(), room)) + tail
		if registry.has(cand.to_lower()):
			continue
		registry[cand.to_lower()] = owner
		_record_conflict(kind, owner, base, cand, -1)
		return cand
	# Never reached in a sane world: the id is unique by construction.
	registry[owner.to_lower()] = owner
	_record_conflict(kind, owner, base, owner, -2)
	return owner


func _record_conflict(kind: String, owner: String, base: String, chosen: String, step: int) -> void:
	_name_conflicts.append({
		"kind": kind,
		"id": owner,
		"base": base,
		"chosen": chosen,
		"step": step
	})


## Every collision-resolution step this world took, in claim order:
## [{kind: "port"|"region", id, base, chosen, step}]. `step` is 1..slots-1 for a table
## rotation, -1 for a character suffix and -2 for the id fallback.
func name_conflicts() -> Array:
	return _name_conflicts.duplicate(true)


# ----------------------------------------------------------------------------- height

func height(x: float, z: float) -> float:
	var cx := floori(x / CHUNK)
	var cz := floori(z / CHUNK)
	var base: float = SEA_FLOOR_MEAN - SEA_FLOOR_AMP * (0.5 + 0.5 * _ocean.get_noise_2d(x, z))
	var warp: float = 1.0 + ISLAND_WARP * _warp.get_noise_2d(x, z)
	var h: float = base
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var isls: Array = _islands(cx + di, cz + dj)
			for isl in isls:
				var c: Vector2 = isl["center"]
				var dx: float = x - c.x
				var dz: float = z - c.y
				var r: float = isl["radius"]
				var d2: float = dx * dx + dz * dz
				if d2 >= r * r:
					continue
				var d: float = sqrt(d2)
				var t: float = 1.0 - (d * warp) / r
				if t <= 0.0:
					continue
				var m: float = t * t * (3.0 - 2.0 * t)
				var edge: float = 1.0 - d / r
				if edge < 0.12:
					m *= edge / 0.12
				var v: float = base + (float(isl["peak"]) - base) * m
				if v > h:
					h = v
	return h


func is_land(x: float, z: float) -> bool:
	return height(x, z) > 0.0


# ---------------------------------------------------------------------------- islands

func _islands(ci: int, cj: int) -> Array:
	var key := Vector2i(ci, cj)
	var cached = _island_cache.get(key)
	if cached != null:
		return cached
	var rng := _rng_for(ci, cj, 11)
	var out: Array = []
	var dens: float = 0.30 + 0.20 * (0.5 + 0.5 * _density.get_noise_2d(float(ci) * CHUNK, float(cj) * CHUNK))
	var mains := 0
	if rng.randf() < dens:
		mains = 1
	if rng.randf() < 0.06:
		mains += 1
	for k in range(mains):
		var r: float = rng.randf_range(ISLAND_MIN_R, ISLAND_MAX_R)
		if k > 0:
			r *= 0.7
		var center := _island_center(ci, cj, r, rng, out, 0.9)
		out.append({
			"center": center,
			"radius": r,
			"peak": rng.randf_range(8.0, 32.0),
			"biome": _pick_biome(rng)
		})
	if rng.randf() < 0.62:
		var ir: float = rng.randf_range(32.0, 72.0)
		out.append({
			"center": _island_center(ci, cj, ir, rng, out, 0.4),
			"radius": ir,
			"peak": rng.randf_range(3.0, 10.0),
			"biome": _pick_biome(rng)
		})
	_island_cache[key] = out
	return out


func _island_center(ci: int, cj: int, r: float, rng: RandomNumberGenerator, others: Array, gap: float) -> Vector2:
	var center := Vector2(float(ci) * CHUNK + 128.0, float(cj) * CHUNK + 128.0)
	for attempt in range(5):
		center = Vector2(
			float(ci) * CHUNK + rng.randf_range(40.0, CHUNK - 40.0),
			float(cj) * CHUNK + rng.randf_range(40.0, CHUNK - 40.0)
		)
		var ok := true
		for other in others:
			var oc: Vector2 = other["center"]
			if center.distance_to(oc) < (r + float(other["radius"])) * 0.5 * gap:
				ok = false
				break
		if ok:
			break
	return center


func _pick_biome(rng: RandomNumberGenerator) -> String:
	var roll := rng.randf()
	if roll < 0.42:
		return "sand"
	if roll < 0.70:
		return "jungle"
	if roll < 0.90:
		return "rock"
	return "swamp"


# ----------------------------------------------------------------------------- region

func region(x: float, z: float) -> Dictionary:
	return _region_at(floori(x / REGION_SIZE), floori(z / REGION_SIZE))


func _region_at(rx: int, rz: int) -> Dictionary:
	var key := Vector2i(rx, rz)
	var cached = _region_cache.get(key)
	if cached != null:
		return cached
	var rng := _rng_from_int(_chunk_hash(rx, rz, 4409))
	var rid := "r_%d_%d" % [rx, rz]
	var spi := rng.randi_range(0, SEA_PREFIX.size() - 1)
	var ssi := rng.randi_range(0, SEA_SUFFIX.size() - 1)
	var nm: String = _claim_name(_region_name_owner, spi * SEA_SUFFIX.size() + ssi,
		SEA_PREFIX, SEA_SUFFIX, " ", rid, "region")
	var roll := rng.randf()
	var cx: float = (float(rx) * float(REGION_CHUNKS) + 1.5) * CHUNK
	var cz: float = (float(rz) * float(REGION_CHUNKS) + 1.5) * CHUNK
	var far: float = clamp(sqrt(cx * cx + cz * cz) / 7000.0, 0.0, 1.0)
	var danger: float = clamp(0.10 + 0.55 * roll + 0.30 * far, 0.0, 1.0)
	var pf: float = 0.16 + 0.40 * far
	var nf: float = 0.44 - 0.10 * far
	var froll := rng.randf()
	var fac := "crown"
	if froll < pf:
		fac = "pirate"
	elif froll < pf + nf:
		fac = "neutral"
	var d := {
		"id": rid,
		"name": nm,
		"danger": snapped(danger, 0.001),
		"faction": fac
	}
	_region_cache[key] = d
	return d


# ----------------------------------------------------------------------- chunk makeup

func chunk_features(ci: int, cj: int) -> Dictionary:
	var key := Vector2i(ci, cj)
	var cached = _chunk_cache.get(key)
	if cached != null:
		return cached
	var raw := _islands(ci, cj)
	var rng := _rng_for(ci, cj, 29)
	var islands: Array = []
	for i in range(raw.size()):
		var r: Dictionary = raw[i]
		var isl_id := "isl_%d_%d" % [ci, cj] if i == 0 else "isl_%d_%db" % [ci, cj]
		islands.append({
			"id": isl_id,
			"center": r["center"],
			"radius": r["radius"],
			"height": r["peak"],
			"biome": r["biome"],
			"spots": _make_spots(r, rng)
		})
	var port := _place_port(ci, cj, raw)
	var out := {
		"islands": islands,
		"ports": ([port] if not port.is_empty() else []),
		"hazards": _hazards(ci, cj, raw, rng),
		"wrecks": _wrecks(ci, cj, rng)
	}
	_chunk_cache[key] = out
	return out


func _make_spots(isl: Dictionary, rng: RandomNumberGenerator) -> Array:
	var n: int = 1 + rng.randi_range(0, 3)
	var out: Array = []
	var center: Vector2 = isl["center"]
	var radius: float = isl["radius"]
	for k in range(n):
		var ang := rng.randf() * TAU
		var frac := rng.randf_range(0.15, 0.55)
		var p := center + Vector2(cos(ang), sin(ang)) * radius * frac
		var tries := 0
		while height(p.x, p.y) <= 0.6 and tries < 4:
			tries += 1
			frac *= 0.5
			p = center + Vector2(cos(ang), sin(ang)) * radius * frac
		if height(p.x, p.y) <= 0.6:
			p = center
		out.append(p)
	return out


func _hazards(ci: int, cj: int, isls: Array, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var origin := Vector2(float(ci) * CHUNK, float(cj) * CHUNK)
	var n := 0
	var roll := rng.randf()
	if roll < 0.45:
		n = 1
	elif roll < 0.62:
		n = 2
	for k in range(n):
		var t := rng.randf()
		var htype := "reef"
		if t < 0.30:
			htype = "monster"
		elif t < 0.50:
			htype = "siren"
		elif t < 0.68:
			htype = "storm"
		var p = _hazard_pos(htype, origin, isls, rng)
		if p == null:
			continue
		var power := 0.25 + 0.75 * rng.randf()
		match htype:
			"reef":
				power = clamp(power * 0.7, 0.15, 0.75)
			"siren":
				power = clamp(power * 0.8 + 0.1, 0.2, 0.9)
			"storm":
				power = clamp(power + 0.1, 0.3, 1.0)
		out.append({
			"id": "haz_%d_%d_%d" % [ci, cj, k],
			"type": htype,
			"pos": p,
			"power": snapped(power, 0.01)
		})
	return out


func _hazard_pos(htype: String, origin: Vector2, isls: Array, rng: RandomNumberGenerator):
	var tries := 0
	while tries < 6:
		tries += 1
		if (htype == "reef" or htype == "siren") and not isls.is_empty() and rng.randf() < 0.75:
			var isl: Dictionary = isls[rng.randi_range(0, isls.size() - 1)]
			var c: Vector2 = isl["center"]
			var ang := rng.randf() * TAU
			var rr: float = float(isl["radius"]) * rng.randf_range(1.05, 1.4)
			var p: Vector2 = c + Vector2(cos(ang), sin(ang)) * rr
			if _hazard_ok(htype, p.x, p.y):
				return p
		var q := origin + Vector2(rng.randf() * CHUNK, rng.randf() * CHUNK)
		if _hazard_ok(htype, q.x, q.y):
			return q
	return null


func _hazard_ok(htype: String, x: float, z: float) -> bool:
	var h := height(x, z)
	if htype == "monster":
		return h <= -10.0
	if htype == "storm":
		return h <= -4.0
	return h <= -1.5


func _wrecks(ci: int, cj: int, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var n := rng.randi_range(0, 2)
	var origin := Vector2(float(ci) * CHUNK, float(cj) * CHUNK)
	for k in range(n):
		for attempt in range(5):
			var p := origin + Vector2(rng.randf() * CHUNK, rng.randf() * CHUNK)
			if height(p.x, p.y) <= -6.0:
				out.append({
					"pos": p,
					"loot": snapped(rng.randf_range(0.15, 1.0), 0.01)
				})
				break
	return out


# ------------------------------------------------------------------------------ ports

func _place_port(ci: int, cj: int, isls: Array) -> Dictionary:
	var mains: Array = []
	for isl in isls:
		if float(isl["radius"]) >= ISLAND_MIN_R:
			mains.append(isl)
	if mains.is_empty():
		return {}
	var prng := _rng_from_int(_chunk_hash(ci, cj, 5150))
	if prng.randf() > PORT_CHANCE:
		return {}
	var order: Array = []
	for i in range(mains.size()):
		order.append(i)
	order.sort_custom(func(a, b): return float(mains[a]["radius"]) > float(mains[b]["radius"]))
	for idx in order:
		var p := _try_port(ci, cj, mains[idx], prng)
		if not p.is_empty():
			return p
	return {}


func _try_port(ci: int, cj: int, isl: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var center: Vector2 = isl["center"]
	var radius: float = isl["radius"]
	var base_ang := rng.randf() * TAU
	var pos := Vector2.ZERO
	var chosen := Vector2.ZERO
	var found := false
	for k in range(8):
		var ang: float = base_ang + TAU * float(k) / 8.0
		var dir := Vector2(cos(ang), sin(ang))
		var cand = _pier_candidate(center, dir, radius)
		if cand == null:
			continue
		var p: Vector2 = cand
		if not _approach_ok(p, dir, 150.0):
			continue
		if not _land_within(p, center, LAND_REACH):
			continue
		pos = p
		chosen = dir
		found = true
		break
	if not found:
		return {}
	return _make_port(ci, cj, pos)


func _pier_candidate(center: Vector2, dir: Vector2, radius: float):
	var d: float = radius * 0.30
	var limit: float = radius * 1.7
	while d <= limit:
		var p: Vector2 = center + dir * d
		if height(p.x, p.y) <= -PIER_DEPTH:
			return p
		d += 12.0
	return null


func _approach_ok(pos: Vector2, dir: Vector2, dist: float) -> bool:
	var deep := false
	var s := 24.0
	while s <= dist:
		var h := height(pos.x + dir.x * s, pos.y + dir.y * s)
		if h >= APPROACH_DEPTH:
			return false
		if h <= -7.0:
			deep = true
		s += 24.0
	return deep


func _land_within(pos: Vector2, center: Vector2, max_r: float) -> bool:
	var toward: Vector2 = (center - pos).normalized()
	var s := 8.0
	while s <= max_r:
		var p: Vector2 = pos + toward * s
		if height(p.x, p.y) > 0.0:
			return true
		s += 8.0
	return false


func _make_port(ci: int, cj: int, pos: Vector2) -> Dictionary:
	var pid := "port_%d_%d" % [ci, cj]
	var prng := _rng_from_int(_chunk_hash(ci, cj, 7177))
	var dist0 := pos.length()
	var reg := region(pos.x, pos.y)
	var is_haven: bool = dist0 > HAVEN_MIN_DIST and prng.randf() < 0.08
	var faction := _port_faction(reg["faction"], prng)
	if is_haven:
		faction = "pirate"
	var ptype := "trading"
	var size := 1
	var services: Array = []
	if is_haven:
		ptype = "haven"
		size = 3 + prng.randi_range(0, 2)
		services = ["tavern", "black_market", "shipyard", "anchor", "dock", "repair"]
	else:
		var t_roll := prng.randf()
		if faction == "crown" and t_roll < 0.42:
			ptype = "naval"
			size = 3 + prng.randi_range(0, 2)
		elif faction == "pirate" and t_roll < 0.5:
			ptype = "village"
			size = 1 + prng.randi_range(0, 1)
		elif t_roll < 0.78:
			ptype = "trading"
			size = 2 + prng.randi_range(0, 2)
		else:
			ptype = "village"
			size = 1 + prng.randi_range(0, 1)
		services = _services_for(ptype, size, prng)
	var market: Dictionary = {}
	var picked := _pick_goods(prng, 4 + prng.randi_range(0, 2))
	for g in picked:
		market[g] = clamp(snapped(prng.randf_range(0.65, 1.55), 0.05), 0.6, 1.6)
	# Name: the same two draws, in the same place in the stream as before, then a deterministic
	# rotation if the pair is already taken in this world.
	var pi := prng.randi_range(0, PORT_PREFIX.size() - 1)
	var si := prng.randi_range(0, PORT_SUFFIX.size() - 1)
	var pname := _claim_name(_port_name_owner, pi * PORT_SUFFIX.size() + si,
		PORT_PREFIX, PORT_SUFFIX, "", pid, "port")
	var port := {
		"id": pid,
		"name": pname,
		"pos": pos,
		"region": reg["id"],
		"region_name": reg["name"],
		"faction": faction,
		"type": ptype,
		"services": services,
		"size": size,
		"market": market,
		"wanted_crew": 2 + size * 2 + prng.randi_range(0, 3),
		"treasure_hint": prng.randf() < 0.35,
		"desc": _port_desc(ptype, prng),
		"routes": []
	}
	if not _port_chunk.has(pid):
		_ports.append(port)
		_port_chunk[pid] = Vector2i(ci, cj)
		_routes_dirty = true
	return port


func _port_faction(region_faction: String, rng: RandomNumberGenerator) -> String:
	var roll := rng.randf()
	if region_faction == "crown":
		if roll < 0.70:
			return "crown"
		return "neutral" if roll < 0.93 else "pirate"
	if region_faction == "pirate":
		if roll < 0.65:
			return "pirate"
		return "neutral" if roll < 0.95 else "crown"
	if roll < 0.60:
		return "neutral"
	return "crown" if roll < 0.85 else "pirate"


func _services_for(ptype: String, size: int, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	if ptype == "naval":
		out = ["market", "shipyard", "tavern", "repair", "dock", "anchor", "governor"]
	elif ptype == "trading":
		out = ["market", "shipyard", "tavern", "dock", "repair", "anchor"]
		if size >= 4 or rng.randf() < 0.35:
			out.append("governor")
	else:
		out = ["market", "tavern", "anchor"]
		if size >= 2:
			out.append("repair")
	return out


func _port_desc(ptype: String, rng: RandomNumberGenerator) -> String:
	match ptype:
		"haven":
			return DESC_HAVEN[rng.randi_range(0, DESC_HAVEN.size() - 1)]
		"naval":
			return DESC_NAVAL[rng.randi_range(0, DESC_NAVAL.size() - 1)]
		"village":
			return DESC_VILLAGE[rng.randi_range(0, DESC_VILLAGE.size() - 1)]
	return DESC_TRADING[rng.randi_range(0, DESC_TRADING.size() - 1)]


func ports() -> Array:
	return _ports.duplicate()


# ----------------------------------------------------------------------- navigation

func spawn_point() -> Vector2:
	if _spawn_done:
		return _spawn
	_spawn_done = true
	var best := Vector2.ZERO
	var best_dist: float = INF
	var found := false
	for ring in range(0, 8):
		for c in _ring_chunks(ring):
			var f := chunk_features(c.x, c.y)
			for p in f["ports"]:
				var pp: Vector2 = p["pos"]
				var d := pp.length()
				if d < best_dist:
					best_dist = d
					best = pp
					found = true
		if found and ring >= 1:
			break
	if found:
		var s = _open_water_near(best, 130.0, 200.0)
		_spawn = s if s != null else best
		return _spawn
	var w = _open_water_near(Vector2.ZERO, 40.0, 400.0)
	_spawn = w if w != null else Vector2.ZERO
	return _spawn


func nearest_open_water(x: float, z: float, max_radius: float = 300.0) -> Vector2:
	return _spiral(x, z, max_radius, -4.0, true)


func nearest_land(x: float, z: float, max_radius: float = 600.0) -> Vector2:
	return _spiral(x, z, max_radius, 0.0, false)


func _spiral(x: float, z: float, max_radius: float, limit: float, below: bool) -> Vector2:
	var p := Vector2(x, z)
	var first := height(x, z)
	if below and first < limit:
		return p
	if not below and first > limit:
		return p
	var step := 16.0
	var r := step
	while r <= max_radius:
		var n: int = clampi(int(ceil(TAU * r / step)), 8, 64)
		for k in range(n):
			var ang: float = TAU * float(k) / float(n)
			var q: Vector2 = p + Vector2(cos(ang), sin(ang)) * r
			var h := height(q.x, q.y)
			if (below and h < limit) or (not below and h > limit):
				return q
		r += step
	return p


func _open_water_near(p: Vector2, r_min: float, r_max: float):
	for k in range(16):
		var ang: float = TAU * float(k) / 16.0 + 0.2
		var dir := Vector2(cos(ang), sin(ang))
		var ok := true
		var s := r_min
		while s <= r_max:
			var q: Vector2 = p + dir * s
			if height(q.x, q.y) > -9.0:
				ok = false
				break
			s += 30.0
		if ok:
			return p + dir * r_min
	return null


func _ring_chunks(ring: int) -> Array:
	var out: Array = []
	if ring == 0:
		out.append(Vector2i.ZERO)
		return out
	for c in range(-ring, ring + 1):
		out.append(Vector2i(c, -ring))
		out.append(Vector2i(c, ring))
		out.append(Vector2i(-ring, c))
		out.append(Vector2i(ring, c))
	return out


# ---------------------------------------------------------------------- trade routes

func trade_routes() -> Array:
	if _routes_dirty:
		_rebuild_routes()
	return _routes


func _rebuild_routes() -> void:
	_routes_dirty = false
	for p in _ports:
		p["routes"] = []
	var routes: Array = []
	var pairs: Dictionary = {}
	var n: int = _ports.size()
	for i in range(n):
		var a: Dictionary = _ports[i]
		var aid: String = a["id"]
		var ca: Vector2i = _port_chunk[aid]
		var ap: Vector2 = a["pos"]
		var cands: Array = []
		for j in range(n):
			if i == j:
				continue
			var b: Dictionary = _ports[j]
			if _port_chunk[b["id"]] == ca:
				continue
			var d: float = ap.distance_to(b["pos"])
			if d < ROUTE_MIN or d > ROUTE_MAX:
				continue
			cands.append({"j": j, "d": d})
		if cands.is_empty():
			continue
		cands.sort_custom(func(x, y):
			if x["d"] == y["d"]:
				return x["j"] < y["j"]
			return x["d"] < y["d"]
		)
		var added := 0
		for c in cands:
			if added >= 2:
				break
			var j: int = c["j"]
			var key := "%d_%d" % [mini(i, j), maxi(i, j)]
			if pairs.has(key):
				continue
			pairs[key] = true
			var b: Dictionary = _ports[j]
			var dist: float = ap.distance_to(b["pos"])
			var rid := "tr_%03d" % (routes.size() + 1)
			routes.append({
				"id": rid,
				"from": aid,
				"to": b["id"],
				"danger": snapped(_route_danger(ap, b["pos"], dist), 0.01),
				"goods": _route_goods(rid)
			})
			a["routes"].append(rid)
			b["routes"].append(rid)
			added += 1
	_routes = routes


func _route_danger(a: Vector2, b: Vector2, dist: float) -> float:
	var steps: int = maxi(1, int(dist / 120.0))
	var total := 0.0
	for k in range(steps + 1):
		var p: Vector2 = a.lerp(b, float(k) / float(steps))
		total += float(region(p.x, p.y)["danger"])
	return total / float(steps + 1)


func _route_goods(rid: String) -> Array:
	var rng := _rng_from_int(_hash_str(rid))
	return _pick_goods(rng, 2 + rng.randi_range(0, 2))
