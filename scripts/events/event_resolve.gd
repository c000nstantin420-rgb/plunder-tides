extends RefCounted
## event_resolve.gd - turns one chosen region event option into concrete ship deltas.
##
## Pure leaf module: extends RefCounted, every function is static, no named class is
## declared, nothing is printed, nothing outside this file is touched. The caller
## hands over the event it got from region_events.roll(), the option the player
## picked, and a context dictionary describing the ship right now.
##
## ctx keys (all optional): seed, crew, gold, rations, hull_frac, sail_frac, cargo,
## morale, renown, wanted. Only seed, crew, gold and cargo decide the numbers; the
## rest are accepted so a caller can hand the whole ship state over. Missing keys
## fall back to seed 0, empty lists, 0.0, morale 0.7, renown 0.
##
## Two deliberate exceptions to the kind-based plunder: a risk-free order (leave
## it, mark it, sail quiet) is a walk-away and pays nothing, and an order that
## burns the prize instead of taking it (set alight, burn away) pays nothing.
##
## Determinism: the branch roll is a hash of (seed, event id, option id) fed to a
## fresh RandomNumberGenerator, so the same three values always resolve the same
## way and no global random state is read.
##
## Cost table - every phrase region_events.gd can hand over, and what it costs:
##   "None"               nothing at all
##   "<n> gold"           n gold out of the chest
##   "gold"               a 40 piece share, spent to buy the crew quiet
##   "<n> crew"           n men lost
##   "one man"            one man lost (a hanging, a witness, a scuttled paper)
##   "<n> rations"        n rations eaten
##   "1 day"              a day at 0.12 rations per man aboard
##   "powder"             one cargo slot burned, none when the hold is empty
##   "cargo"              half the hold, rounded up
##   "1 sail"             4 hull points of canvas damage
##   "anchors"            2 hull points of cable and bow damage
##   "rum"                2 rations, spent as drink
##   "pitch"              no stores lost, +1 heat
##   "air in your lungs"  nothing now; the diving is paid for in the bad branches
##   anything unrecognised costs nothing and is never fatal

# --- outcome names ----------------------------------------------------------
const OUTCOMES := ["good", "mixed", "bad", "disaster"]
const DELTA_KEYS := ["gold", "rations", "hull", "crew_lost", "cargo_lost", "morale", "heat", "renown"]

# --- branch bands -----------------------------------------------------------
## r = rng.randf(); r < risk * DISASTER_BAND -> disaster, r < risk -> bad,
## r < risk + MIXED_BAND -> mixed, anything else -> good. A risk of 0.0 can only
## ever land on good or mixed.
const DISASTER_BAND := 0.45
const MIXED_BAND := 0.35

# --- rewards ----------------------------------------------------------------
## A good branch pays GOLD_BASE + GOLD_SCALE * (1 - risk), scaled by the event
## kind; mixed pays half of that; bad and disaster pay nothing.
const GOLD_BASE := 25.0
const GOLD_SCALE := 60.0
const GOLD_MIXED_FACTOR := 0.5
const RENOWN_GOOD := 1.0
const KIND_GOLD_FACTOR := {
	"storm": 0.0,
	"smuggler": 1.0,
	"plague": 0.5,
	"wreck": 1.0,
	"mutiny": 0.0,
	"navy_tip": 0.75,
	"merchant_fleet": 1.25
}
const KIND_RENOWN_FACTOR := {
	"storm": 1.0,
	"smuggler": 1.0,
	"plague": 1.0,
	"wreck": 1.0,
	"mutiny": 1.0,
	"navy_tip": 0.0,
	"merchant_fleet": 1.0
}
## Orders that destroy the prize instead of taking it; they pay no plunder.
const DENIAL_ORDERS := ["set_alight", "burn_away"]
## Cautious or legitimate orders earn coin but no pirate renown on a good branch.
const QUIET_ORDERS := [
	"hand_navy", "pay_officer", "warn_merchant", "sail_quiet", "leave_gulls", "mark_sail", "hold_wait"
]

# --- costs ------------------------------------------------------------------
## A cost is paid in full on a good or mixed branch and inflated on a bad one.
const COST_GOOD := 1.0
const COST_MIXED := 1.0
const COST_BAD := 1.25
const COST_DISASTER := 1.5
const SAIL_HULL_COST := 4.0
const ANCHOR_HULL_COST := 2.0
const RUM_RATIONS := 2.0
const DAY_RATIONS_PER_MAN := 0.12
const CARGO_LOSS_FRACTION := 0.5
const BARE_GOLD_COST := 40.0
const PITCH_HEAT := 1.0

# --- failure damage ---------------------------------------------------------
## Hull damage in hull points; the roll spreads between the min and max.
const HULL_BAD_MIN := 6.0
const HULL_BAD_MAX := 11.0
const HULL_DISASTER_MIN := 13.0
const HULL_DISASTER_MAX := 18.0
const MORALE_BAD_MIN := 0.05
const MORALE_BAD_MAX := 0.08
const MORALE_DISASTER_MIN := 0.09
const MORALE_DISASTER_MAX := 0.12
const EXTRA_CREW_ON_DISASTER := 1
const EXTRA_HEAT_ON_FAILURE := 0.5

# --- flavour ----------------------------------------------------------------
## Second sentence of the result text. The first sentence always quotes the order
## the player gave, so the text can never be empty for a resolved option.
const KIND_CLAUSE := {
	"storm": {
		"good": "the squall breaks on a hull that was ready for it; the glass steadies",
		"mixed": "the masts stay up and the company is kept; the glass is not yet steady",
		"bad": "the sea gets in before the order does; the pumps earn their pay",
		"disaster": "the squall tears the day apart and carries hands away with it"
	},
	"smuggler": {
		"good": "the lantern blinks out, the crates change hands, nobody asks after the king's tax",
		"mixed": "both sides keep their nerve; the boat slips off with less than it came for",
		"bad": "the boat was never his; the cutter's gunner has a good eye",
		"disaster": "the lantern was a signal for the navy; the navy came"
	},
	"plague": {
		"good": "whatever sailed her last is left to the deep; the crew keeps its own skin",
		"mixed": "the derelict is left to the gulls; the boats are washed down twice",
		"bad": "something comes back aboard in the boats along with the men",
		"disaster": "the thing in the derelict has waited years; it can wait for the crew to come to it"
	},
	"wreck": {
		"good": "the boats go out, the hold gives up what it can, the sea keeps the rest",
		"mixed": "what floats is taken; what will not float is left to the tide",
		"bad": "the wreck takes more than it gives; the water is cold about it",
		"disaster": "the hold shifts, the sea fills the gap, someone is still below"
	},
	"mutiny": {
		"good": "the deck goes quiet in the right way; the water casks stop whispering",
		"mixed": "the crew drinks to the settlement and to the settling; the matter is closed for now",
		"bad": "the rope goes round the wrong neck; the ship is quieter after",
		"disaster": "a shot is fired that nobody ordered; the count is taken afterwards"
	},
	"navy_tip": {
		"good": "the officer writes something in his book that will not be read twice",
		"mixed": "the officer takes the money; the captain takes the long way round",
		"bad": "the officer was never for sale, only for leverage",
		"disaster": "the officer had a list with your name on it and a boat waiting off the bow"
	},
	"merchant_fleet": {
		"good": "the fat ship strikes her colours before the escorts can shorten sail",
		"mixed": "a straggler is taken, the escorts are late, the ledger is thin",
		"bad": "the escorts were not as lazy as they looked; the square closes up",
		"disaster": "the square closes like a gate; the powder will not reach the far side of it"
	}
}
## Orders that say the opposite of what their kind would do get their own line.
const ORDER_CLAUSE := {
	"leave_gulls": {
		"good": "the gulls get their feast and the ship gets on with the day",
		"mixed": "the gulls get their feast; nobody aboard loses sleep over it"
	},
	"mark_sail": {
		"good": "the water is marked on the chart and the ship keeps her distance",
		"mixed": "the water is marked on the chart; the charts are the only thing richer"
	},
	"sail_quiet": {
		"good": "the fleet is left to its fat and the ship turns for home",
		"mixed": "the fleet is left to its fat; the ship turns for home anyway"
	},
	"hold_wait": {
		"good": "the square is watched until it breaks; a straggler falls out at dusk",
		"mixed": "the square is watched until dusk; the straggler never falls out"
	},
	"fight_current": {
		"good": "the current gives up its hold; the ship comes out the far side with her masts standing",
		"mixed": "the current holds and the ship holds with it, both of them unwilling",
		"bad": "the current takes a hand at the wheel and the ship pays for it",
		"disaster": "the current takes the ship down a turn and only the boats come back up"
	},
	"set_alight": {
		"good": "she burns clean to the waterline; the navy gets a glare instead of a hull",
		"mixed": "she burns unevenly; the navy gets half a wreck and no prize crew"
	},
	"burn_away": {
		"good": "she takes the fire well; what was aboard her is ash before the tide turns",
		"mixed": "the fire takes hold late; the derelict drifts on burning, which is its own answer"
	}
}
const DEFAULT_CLAUSE := {
	"good": "the order holds and the day goes the ship's way",
	"mixed": "the order holds, though nothing about the day is clean",
	"bad": "the order holds for a while, then the sea corrects it",
	"disaster": "the order holds, and the sea does not care for it"
}


## Resolve a chosen option of an already rolled event.
## Returns ok, outcome (good/mixed/bad/disaster, "" when refused), text, deltas
## (always the eight keys), and error ("" when ok).
static func resolve(event: Dictionary, option_id: String, ctx: Dictionary) -> Dictionary:
	if event.is_empty() or not event.has("options"):
		return _fail("nothing to decide: the event is empty or carries no options")
	var ev_id: String = String(event.get("id", ""))
	var options = event.get("options", null)
	if typeof(options) != TYPE_ARRAY or options.is_empty():
		return _fail("event \"%s\" carries no options, so no order can be resolved" % ev_id)
	var option: Dictionary = _find_option(options, option_id)
	if option.is_empty():
		return _fail("event \"%s\" has no order \"%s\"" % [ev_id, option_id])

	var label: String = String(option.get("label", option_id))
	var order_id: String = String(option.get("id", option_id))
	var kind: String = String(event.get("kind", ""))
	var risk: float = clampf(float(option.get("risk", 0.0)), 0.0, 1.0)
	var rng: RandomNumberGenerator = _rng_for(ctx, ev_id, option_id)
	var outcome: String = branch_for(risk, rng.randf())

	var deltas: Dictionary = _empty_deltas()
	var cost: Dictionary = cost_delta(String(option.get("cost", "None")), ctx)
	var mult: float = _cost_mult(outcome)
	deltas["gold"] = float(cost["gold"]) * mult
	deltas["rations"] = float(cost["rations"]) * mult
	deltas["hull"] = float(cost["hull"]) * mult
	deltas["heat"] = float(cost["heat"]) * mult
	deltas["crew_lost"] = int(ceil(float(cost["crew_lost"]) * mult))
	deltas["cargo_lost"] = int(ceil(float(cost["cargo_lost"]) * mult))

	# rewards for a branch that went the ship's way; a risk-free order is a
	# walk-away, so it brings home no plunder and no renown, only the heat
	if risk > 0.0 and not DENIAL_ORDERS.has(order_id) and (outcome == "good" or outcome == "mixed"):
		var factor: float = 1.0 if outcome == "good" else GOLD_MIXED_FACTOR
		var kind_gold: float = float(KIND_GOLD_FACTOR.get(kind, 0.0))
		if kind_gold > 0.0:
			deltas["gold"] = float(deltas["gold"]) + (GOLD_BASE + GOLD_SCALE * (1.0 - risk)) * kind_gold * factor
		if outcome == "good" and float(KIND_RENOWN_FACTOR.get(kind, 1.0)) > 0.0 and not _quiet_order(order_id):
			deltas["renown"] = RENOWN_GOOD

	# damage for a branch that did not
	match outcome:
		"bad":
			deltas["hull"] = float(deltas["hull"]) - _spread(rng, HULL_BAD_MIN, HULL_BAD_MAX)
			deltas["morale"] = -_spread(rng, MORALE_BAD_MIN, MORALE_BAD_MAX)
		"disaster":
			deltas["hull"] = float(deltas["hull"]) - _spread(rng, HULL_DISASTER_MIN, HULL_DISASTER_MAX)
			deltas["morale"] = -_spread(rng, MORALE_DISASTER_MIN, MORALE_DISASTER_MAX)
			if not _crew(ctx).is_empty():
				deltas["crew_lost"] = int(deltas["crew_lost"]) + EXTRA_CREW_ON_DISASTER
		_:
			pass

	# the event's own weight always lands; a failure carries half of it again
	var applies = event.get("applies", {})
	var base_heat: float = 0.0
	if typeof(applies) == TYPE_DICTIONARY:
		base_heat = float(applies.get("heat", 0.0))
	deltas["heat"] = float(deltas["heat"]) + base_heat
	if outcome == "bad" or outcome == "disaster":
		deltas["heat"] = float(deltas["heat"]) + base_heat * EXTRA_HEAT_ON_FAILURE

	_clamp(deltas, ctx)
	return {
		"ok": true,
		"outcome": outcome,
		"text": _compose_text(kind, outcome, order_id, label, deltas),
		"deltas": deltas,
		"error": ""
	}


## The branch an option lands in for a risk and a roll in 0..1. Exposed so tests
## and the orchestrator can reason about the bands without re-implementing them.
static func branch_for(risk: float, roll_value: float) -> String:
	if risk <= 0.0:
		return "mixed" if roll_value < MIXED_BAND else "good"
	if roll_value < risk * DISASTER_BAND:
		return "disaster"
	if roll_value < risk:
		return "bad"
	if roll_value < risk + MIXED_BAND:
		return "mixed"
	return "good"


## The hash used to seed the branch roll. Same three strings, same seed, forever.
static func roll_seed(seed_value: int, event_id: String, option_id: String) -> int:
	var key: String = "%d|%s|%s" % [seed_value, event_id, option_id]
	return hash(key) & 0x7FFFFFFFFFFFFFFF


## Parse a human cost phrase into deltas against the current ship. Unknown phrases
## cost nothing; see the cost table at the top of this file.
static func cost_delta(cost: String, ctx: Dictionary) -> Dictionary:
	var d: Dictionary = _empty_deltas()
	var key: String = cost.strip_edges().to_lower()
	if key == "" or key == "none":
		return d
	if key == "gold":
		d["gold"] = -BARE_GOLD_COST
		return d
	if key == "one man":
		d["crew_lost"] = 1
		return d
	if key == "powder":
		d["cargo_lost"] = 1 if _cargo_size(ctx) > 0 else 0
		return d
	if key == "cargo":
		d["cargo_lost"] = int(ceil(float(_cargo_size(ctx)) * CARGO_LOSS_FRACTION))
		return d
	if key == "anchors":
		d["hull"] = -ANCHOR_HULL_COST
		return d
	if key == "rum":
		d["rations"] = -RUM_RATIONS
		return d
	if key == "pitch":
		d["heat"] = PITCH_HEAT
		return d
	if key == "air in your lungs":
		return d
	var pieces: PackedStringArray = key.split(" ", false)
	var amount: float = 1.0
	var unit: String = key
	if pieces.size() == 2 and pieces[0].is_valid_float():
		amount = pieces[0].to_float()
		unit = pieces[1]
	match unit:
		"gold":
			d["gold"] = -amount
		"crew":
			d["crew_lost"] = int(amount)
		"rations":
			d["rations"] = -amount
		"day":
			d["rations"] = -DAY_RATIONS_PER_MAN * float(_crew(ctx).size()) * amount
		"sail":
			d["hull"] = -SAIL_HULL_COST * amount
		_:
			pass
	return d


# ---------------------------------------------------------------------------
# internals
# ---------------------------------------------------------------------------

static func _fail(message: String) -> Dictionary:
	return {
		"ok": false,
		"outcome": "",
		"text": "",
		"deltas": _empty_deltas(),
		"error": message
	}


static func _empty_deltas() -> Dictionary:
	return {
		"gold": 0.0,
		"rations": 0.0,
		"hull": 0.0,
		"crew_lost": 0,
		"cargo_lost": 0,
		"morale": 0.0,
		"heat": 0.0,
		"renown": 0.0
	}


static func _rng_for(ctx: Dictionary, ev_id: String, option_id: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = roll_seed(int(ctx.get("seed", 0)), ev_id, option_id)
	return rng


static func _spread(rng: RandomNumberGenerator, lo: float, hi: float) -> float:
	return lo + (hi - lo) * rng.randf()


static func _cost_mult(outcome: String) -> float:
	match outcome:
		"good":
			return COST_GOOD
		"mixed":
			return COST_MIXED
		"bad":
			return COST_BAD
		"disaster":
			return COST_DISASTER
	return COST_GOOD


static func _quiet_order(option_id: String) -> bool:
	return QUIET_ORDERS.has(option_id)


static func _find_option(options: Array, option_id: String) -> Dictionary:
	for entry in options:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if String(entry.get("id", "")) == option_id:
			return entry
	return {}


static func _crew(ctx: Dictionary) -> Array:
	var crew = ctx.get("crew", [])
	if typeof(crew) == TYPE_ARRAY:
		return crew
	return []


static func _cargo_size(ctx: Dictionary) -> int:
	var cargo = ctx.get("cargo", {})
	match typeof(cargo):
		TYPE_DICTIONARY, TYPE_ARRAY:
			return cargo.size()
		TYPE_INT, TYPE_FLOAT:
			return int(cargo)
	return 0


static func _clamp(deltas: Dictionary, ctx: Dictionary) -> void:
	for key in ["gold", "rations", "hull", "morale", "heat", "renown"]:
		deltas[key] = snappedf(float(deltas[key]), 0.01)
	var purse: float = maxf(0.0, float(ctx.get("gold", 0.0)))
	if float(deltas["gold"]) < -purse:
		deltas["gold"] = -purse
	deltas["crew_lost"] = clampi(int(deltas["crew_lost"]), 0, _crew(ctx).size())
	deltas["cargo_lost"] = clampi(int(deltas["cargo_lost"]), 0, _cargo_size(ctx))


static func _compose_text(kind: String, outcome: String, option_id: String, label: String, deltas: Dictionary) -> String:
	var clause: String = _clause(option_id, kind, outcome)
	var text: String = "The order is \"%s\", and %s." % [label, clause]
	var tail: String = _result_sentence(deltas)
	if tail != "":
		text += " " + tail
	return text


static func _clause(option_id: String, kind: String, outcome: String) -> String:
	var orders = ORDER_CLAUSE.get(option_id, {})
	if typeof(orders) == TYPE_DICTIONARY and orders.has(outcome):
		return String(orders[outcome])
	var table = KIND_CLAUSE.get(kind, DEFAULT_CLAUSE)
	if typeof(table) != TYPE_DICTIONARY:
		table = DEFAULT_CLAUSE
	return String(table.get(outcome, String(DEFAULT_CLAUSE[outcome])))


static func _result_sentence(deltas: Dictionary) -> String:
	var parts: Array = []
	var gold: float = float(deltas.get("gold", 0.0))
	if gold > 0.5:
		parts.append("%d gold into the chest" % int(round(gold)))
	elif gold < -0.5:
		parts.append("%d gold out of it" % int(round(-gold)))
	var lost: int = int(deltas.get("crew_lost", 0))
	if lost == 1:
		parts.append("the watch one man short")
	elif lost > 1:
		parts.append("the watch %d men short" % lost)
	var hull: float = float(deltas.get("hull", 0.0))
	if hull < -8.0:
		parts.append("the hull stove in")
	elif hull < -0.5:
		parts.append("the hull and canvas the worse for it")
	if float(deltas.get("morale", 0.0)) < -0.01:
		parts.append("the crew sullen")
	if float(deltas.get("heat", 0.0)) > 0.01:
		parts.append("the governor's office informed")
	if parts.is_empty():
		return ""
	return "It ends with " + _join_parts(parts) + "."


static func _join_parts(parts: Array) -> String:
	if parts.size() == 1:
		return String(parts[0])
	var head: Array = parts.slice(0, parts.size() - 1)
	return ", ".join(head) + " and " + String(parts[parts.size() - 1])
