extends RefCounted
## Deck-space fit-out for one hull (contract addendum round 3: Ship fit-out).
##
## A hull carries a fixed budget of deck `spaces`; the player decides how each one is
## spent, and the derived numbers follow from that allocation (see stats()).
## The `spaces` dict on a ship def is the stock fit-out: default_alloc() returns it,
## and its derived crew_max / cargo / cannon_slots reproduce the def's own values.
##
## Pure module: no autoloads, no class_name, no prints. Pass the ship def in.
##
## Derived rules:
##   cannon_bays  -> cannons that fit   = cannon_bays * 2, clamped by the hull's cannon_slots
##   crew_berths  -> crew_max           = crew_berths * 3
##   cargo_holds  -> cargo slots        = cargo_holds * 8
##   cabins       -> morale bonus        = +0.03 per cabin (capped at 0.15),
##                   rations            = +12 per cabin on top of a 24-unit dry store,
##                   prisoners          = 2 per cabin
##   sail_deck    -> speed_mult         = 1.0 + 0.08 per sail space
##                   turn_mult          = 1.0 + 0.06 per sail space
## stats() returns multipliers relative to the hull's own speed/turn, i.e. the caller
## multiplies def.speed * speed_mult and def.turn * turn_mult. An empty sail_deck is 1.0.

const CATEGORIES: Array = ["cannon_bays", "crew_berths", "cargo_holds", "cabins", "sail_deck"]

const CANNONS_PER_BAY := 2
const CREW_PER_BERTH := 3
const CARGO_PER_HOLD := 8
const RATIONS_PER_CABIN := 12
const PRISONERS_PER_CABIN := 2
const MORALE_PER_CABIN := 0.03
const MORALE_CABIN_CAP := 0.15
const SPEED_PER_SAIL := 0.08
const TURN_PER_SAIL := 0.06
const RATION_BASE := 24

var _def: Dictionary = {}
var _spaces: Dictionary = {}
var _total: int = 0

func _init(def: Dictionary) -> void:
	_def = def.duplicate(true) if def != null else {}
	_spaces = {}
	var raw = _def.get("spaces", {})
	if typeof(raw) != TYPE_DICTIONARY:
		raw = {}
	var sum: int = 0
	for c in CATEGORIES:
		var n: int = _as_count(raw.get(c, 0))
		_spaces[c] = n
		sum += n
	# The budget comes from the def; fall back to the stock fit-out's own sum. Never
	# let an inconsistent def make the stock fit-out unaffordable.
	if _def.has("space_total"):
		_total = maxi(_as_count(_def.get("space_total", 0)), sum)
	else:
		_total = sum

## Deck-space budget of the hull.
func space_total() -> int:
	return _total

## Stock fit-out (a fresh copy of the def's `spaces`).
func default_alloc() -> Dictionary:
	return _spaces.duplicate(true)

## Spaces consumed by an allocation. Unknown keys, non-ints and negative values count 0.
func used(alloc: Dictionary) -> int:
	if typeof(alloc) != TYPE_DICTIONARY:
		return 0
	var n: int = 0
	for c in CATEGORIES:
		n += _as_count(alloc.get(c, 0))
	return n

## Validated allocation: exactly the five categories, non-negative ints, sum <=
## space_total(). Values are clamped in CATEGORIES order; anything illegal is dropped,
## the rest of the budget stays unallocated.
func apply(alloc: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for c in CATEGORIES:
		out[c] = 0
	if typeof(alloc) != TYPE_DICTIONARY:
		return out
	var left: int = _total
	for c in CATEGORIES:
		var n: int = _as_count(alloc.get(c, 0))
		if n > left:
			n = left
		out[c] = n
		left -= n
	return out

## True when alloc only uses known categories with non-negative int values summing to at
## most space_total(). Partial (not fully spent) allocations are legal.
func is_legal(alloc: Dictionary) -> bool:
	if typeof(alloc) != TYPE_DICTIONARY:
		return false
	for k in alloc.keys():
		if not CATEGORIES.has(k):
			return false
		if typeof(alloc[k]) != TYPE_INT or int(alloc[k]) < 0:
			return false
	return used(alloc) <= _total

## Derived ship stats for an allocation. Illegal input is sanitised with apply().
## Keys: cannon_slots, crew_max, cargo, morale, speed_mult, turn_mult, ration_cap, prisoner_cap.
func stats(alloc: Dictionary) -> Dictionary:
	var a: Dictionary = apply(alloc)
	var bays: int = int(a["cannon_bays"])
	var berths: int = int(a["crew_berths"])
	var holds: int = int(a["cargo_holds"])
	var cabins: int = int(a["cabins"])
	var sail: int = int(a["sail_deck"])

	var slots: int = bays * CANNONS_PER_BAY
	if _def.has("cannon_slots"):
		var hull_cap: int = _as_count(_def.get("cannon_slots", 0))
		if hull_cap > 0:
			slots = mini(slots, hull_cap)

	return {
		"cannon_slots": slots,
		"crew_max": berths * CREW_PER_BERTH,
		"cargo": holds * CARGO_PER_HOLD,
		"morale": minf(MORALE_CABIN_CAP, float(cabins) * MORALE_PER_CABIN),
		"speed_mult": 1.0 + float(sail) * SPEED_PER_SAIL,
		"turn_mult": 1.0 + float(sail) * TURN_PER_SAIL,
		"ration_cap": RATION_BASE + cabins * RATIONS_PER_CABIN,
		"prisoner_cap": cabins * PRISONERS_PER_CABIN
	}

## Can this allocation be paid for out of a budget of hull_spaces deck spaces?
func can_afford(alloc: Dictionary, hull_spaces: int) -> bool:
	return used(alloc) <= _as_count(hull_spaces)

# Non-negative int from an arbitrary value; floats are floored, junk becomes 0.
func _as_count(v) -> int:
	match typeof(v):
		TYPE_INT:
			return maxi(0, int(v))
		TYPE_FLOAT:
			var f: float = float(v)
			if not is_finite(f):
				return 0
			return maxi(0, int(floor(f)))
		_:
			return 0
