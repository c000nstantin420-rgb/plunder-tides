extends RefCounted
## Cargo hold maths for Plunder Tides (contract round 13).
##
## The hold is a Dictionary {good_id: qty} plus a capacity in the same unit. Everything
## here is pure: no world access, no randomness, no printing.

## Fraction of top speed lost when the hold is full. Measured by tests/test_cargo.gd.
const FULL_LOAD_PENALTY := 0.30
## Jettison granularity when the player scraps the hold in a hurry.
const JETTISON_STEP := 0.25


static func used(cargo: Dictionary) -> int:
	var n: int = 0
	for k in cargo.keys():
		n += int(cargo[k])
	return n


static func free_slots(cargo: Dictionary, cap: int) -> int:
	return maxi(0, int(cap) - used(cargo))


static func load_ratio(cargo: Dictionary, cap: int) -> float:
	if cap <= 0:
		return 0.0
	return clampf(float(used(cargo)) / float(cap), 0.0, 1.0)


## Speed multiplier for the current load: 1.0 empty, 1.0 - FULL_LOAD_PENALTY full.
static func speed_factor(cargo: Dictionary, cap: int) -> float:
	return 1.0 - FULL_LOAD_PENALTY * load_ratio(cargo, cap)


## Adds what fits and returns how much of `qty` actually made it into the hold.
## Never exceeds cap. Returns 0 when the hold is full.
static func add(cargo: Dictionary, cap: int, good_id: String, qty: int) -> int:
	var room: int = free_slots(cargo, cap)
	var take: int = mini(maxi(0, qty), room)
	if take <= 0:
		return 0
	cargo[good_id] = int(cargo.get(good_id, 0)) + take
	return take


## Throws `frac` (0..1) of the hold overboard, largest stacks first (they are the
## heaviest and the fastest to lose). Returns {thrown: int, left: int, goods: Array}.
static func jettison(cargo: Dictionary, frac: float) -> Dictionary:
	var total: int = used(cargo)
	if total <= 0:
		return {"thrown": 0, "left": 0, "goods": []}
	var want: int = maxi(1, int(round(float(total) * clampf(frac, 0.0, 1.0))))
	var keys: Array = cargo.keys()
	keys.sort_custom(func(a, b): return int(cargo[a]) > int(cargo[b]))
	var thrown: int = 0
	var goods: Array = []
	for k in keys:
		if thrown >= want:
			break
		var have: int = int(cargo[k])
		var take: int = mini(have, want - thrown)
		if take <= 0:
			continue
		cargo[k] = have - take
		thrown += take
		goods.append("%s x%d" % [String(k), take])
		if int(cargo[k]) <= 0:
			cargo.erase(k)
	return {"thrown": thrown, "left": used(cargo), "goods": goods}


## Nearest whole number of steps that still leaves `target_free` room, used by the
## "throw enough to run" action. Returns 0 when the hold is already light enough.
static func jettison_to_free(cargo: Dictionary, cap: int, target_free: int) -> int:
	var need: int = int(target_free) - free_slots(cargo, cap)
	if need <= 0:
		return 0
	return mini(need, used(cargo))


## What the HUD shows: load bar, free slots and the knots lost to weight.
static func status_line(cargo: Dictionary, cap: int, top_speed: float) -> String:
	var r: float = load_ratio(cargo, cap)
	return "%d/%d · %d free · -%.1f kn" % [used(cargo), int(cap), free_slots(cargo, cap), top_speed * FULL_LOAD_PENALTY * r]
