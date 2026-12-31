extends RefCounted
## Plunder Tides — rep: per-port reputation and renown titles.
##
## Pure leaf module: no autoloads, no class_name, no prints, built-ins only.
## Everything is static, so callers do `const Rep = preload("res://scripts/econ/rep.gd")`
## and then `Rep.rep_of(player, "port_12")`.
##
## Reputation lives on the player dictionary as
##     player["rep"] = { port_id: float }
## and each value is clamped to -100..100. A missing key means 0.0 — the
## module never invents entries on a read, and `add` creates the table only
## when a write actually lands.
##
## Derived numbers (frozen contract):
##   price_mult          1.0 at rep 0, 1.25 at rep <= -60 (market shuts its
##                       doors on you), 0.90 at rep >= 60, linear in between.
##                       Never leaves 0.85..1.30.
##   market_closed       rep <= -100: the port will not trade with you at all.
##   black_market_open   rep >= 40 and the port is lawless: it has a
##                       "black_market" service, is type "haven", or is
##                       faction "pirate".
##   crew_price_mult     1.0 at rep 0, 0.85 at rep >= 70, linear, clamped to
##                       0.85..1.15 (a loved captain hires cheap, a hated one
##                       pays a premium).
##   contraband_bonus    +0.10 at renown >= 1200 (Privateer perk), else 0.0.
##   bribe_mult          0.75 at renown >= 700 (Corsair perk), else 1.0.
##
## Plunder rep table (delta_plunder), by what was hit:
##   "merchant"  -2.0   a crown merchantman: the crown ports hear about it
##   "naval"     -6.0   a navy hull: the navy does not forget
##   "smuggler"  +1.0   a smuggler at a pirate haven: the haven approves
##   anything else        0.0 (unknown or not provably a port's business)

## Lowest and highest reputation a port may hold.
const REP_MIN: float = -100.0
const REP_MAX: float = 100.0

## Where price_mult saturates in both directions, and the endpoints.
const PRICE_PENALTY_AT: float = -60.0
const PRICE_PENALTY: float = 1.25
const PRICE_FRIENDLY_AT: float = 60.0
const PRICE_FRIENDLY: float = 0.90
const PRICE_CLAMP_MIN: float = 0.85
const PRICE_CLAMP_MAX: float = 1.30

## Reputation needed before a lawless port opens its back room.
const BLACK_MARKET_REP: float = 40.0

## Crew hire price curve (cheaper as reputation climbs).
const CREW_FLAT_AT: float = 70.0
const CREW_CHEAP: float = 0.85
const CREW_CLAMP_MAX: float = 1.15
const CREW_CLAMP_MIN: float = 0.85

## Renown thresholds carried by the two perk-driven multipliers.
const PRIVATEER_RENOWN: int = 1200
const PRIVATEER_CONTRABAND: float = 0.10
const CORSAIR_RENOWN: int = 700
const CORSAIR_BRIBE: float = 0.75

## The ordered renown ladder. `title` names, `renown` thresholds and a dry
## one-line perk. Thresholds are exact: a title is held while renown >= its
## threshold and below the next one.
const TITLES: Array = [
	{"title": "Deckhand", "renown": 0, "perk": "You swab the deck; nobody asks your name."},
	{"title": "Crew", "renown": 20, "perk": "A share of the prize, and a vote at the mast."},
	{"title": "Gunner", "renown": 80, "perk": "The powder monkeys answer to you."},
	{"title": "Captain", "renown": 250, "perk": "Your word is law on the quarterdeck."},
	{"title": "Corsair", "renown": 700, "perk": "Navy bribes cost a quarter less."},
	{"title": "Privateer", "renown": 1200, "perk": "+10 % on contraband, and a licence to prove it."},
	{"title": "Pirate Lord", "renown": 2500, "perk": "A fleet at your back, and no writ to stop it."}
]

## Plunder rep deltas, by what kind of hull was taken. Unknown kinds do
## nothing: the loop may pass any string and get silence rather than a guess.
const PLUNDER_DELTA := {
	"merchant": -2.0,
	"naval": -6.0,
	"smuggler": 1.0
}


# ------------------------------------------------------------ reputation --

## Current reputation with a port, always inside -100..100. 0.0 when the
## player has no table, no entry for the port, or a non-numeric entry.
static func rep_of(player: Dictionary, port_id: String) -> float:
	var table: Variant = player.get("rep", null)
	if not (table is Dictionary):
		return 0.0
	var stored: Variant = (table as Dictionary).get(port_id, null)
	return clampf(_as_float(stored), REP_MIN, REP_MAX)


## Apply a delta to a port's reputation, clamped to -100..100. Returns the
## new value. Creates player["rep"] (and replaces a corrupt one) as needed.
static func add(player: Dictionary, port_id: String, delta: float) -> float:
	var table: Variant = player.get("rep", null)
	if not (table is Dictionary):
		table = {}
		player["rep"] = table
	var rep_table: Dictionary = table as Dictionary
	var next_value: float = clampf(_as_float(rep_table.get(port_id, null)) + delta, REP_MIN, REP_MAX)
	rep_table[port_id] = next_value
	return next_value


# --------------------------------------------------------------- markets --

## Price multiplier a port charges this captain: 1.0 at neutral, 1.25 when
## they have had enough of you (rep <= -60), 0.90 when you are welcome
## (rep >= 60), linear between the two, clamped to 0.85..1.30.
static func price_mult(rep: float) -> float:
	var value: float = 1.0
	if rep >= PRICE_FRIENDLY_AT:
		value = PRICE_FRIENDLY
	elif rep <= PRICE_PENALTY_AT:
		value = PRICE_PENALTY
	elif rep >= 0.0:
		value = 1.0 + (PRICE_FRIENDLY - 1.0) * (rep / PRICE_FRIENDLY_AT)
	else:
		value = 1.0 + (PRICE_PENALTY - 1.0) * (-rep / absf(PRICE_PENALTY_AT))
	return clampf(value, PRICE_CLAMP_MIN, PRICE_CLAMP_MAX)


## The port will not trade with you at all at rep <= -100.
static func market_closed(rep: float) -> bool:
	return rep <= REP_MIN


## Whether the back room opens: lawless port (black market service, haven
## type or pirate faction) and enough reputation with it.
static func black_market_open(port: Dictionary, rep: float) -> bool:
	if rep < BLACK_MARKET_REP:
		return false
	if _has_service(port, "black_market"):
		return true
	if String(port.get("type", "")) == "haven":
		return true
	return String(port.get("faction", "")) == "pirate"


## What crew costs this captain: 0.85 at rep >= 70, 1.0 at rep 0 and 1.15
## at rep <= -70, linear in between, clamped to 0.85..1.15.
static func crew_price_mult(rep: float) -> float:
	var value: float = 1.0
	if rep >= CREW_FLAT_AT:
		value = CREW_CHEAP
	elif rep <= -CREW_FLAT_AT:
		value = CREW_CLAMP_MAX
	elif rep >= 0.0:
		value = 1.0 + (CREW_CHEAP - 1.0) * (rep / CREW_FLAT_AT)
	else:
		value = 1.0 + (CREW_CLAMP_MAX - 1.0) * (-rep / CREW_FLAT_AT)
	return clampf(value, CREW_CLAMP_MIN, CREW_CLAMP_MAX)


# --------------------------------------------------------------- perks --

## Privateer perk: a bonus on contraband once you are famous enough.
static func contraband_bonus(renown: int) -> float:
	if renown >= PRIVATEER_RENOWN:
		return PRIVATEER_CONTRABAND
	return 0.0


## Corsair perk: navy bribes cost a quarter less from renown 700 up.
static func bribe_mult(renown: int) -> float:
	if renown >= CORSAIR_RENOWN:
		return CORSAIR_BRIBE
	return 1.0


# --------------------------------------------------------------- titles --

## A fresh copy of the renown ladder, in order. Copying means a caller may
## reorder or annotate the returned table without touching the module.
static func titles() -> Array:
	var out: Array = []
	for entry: Dictionary in TITLES:
		out.append({
			"title": String(entry["title"]),
			"renown": int(entry["renown"]),
			"perk": String(entry["perk"])
		})
	return out


## The title held at this renown, plus what the next one is and costs.
## Returns {title, renown, perk, next, next_at}; renown below 0 reads as
## Deckhand, anything past the top is Pirate Lord with next "" and
## next_at -1.
static func title_for(renown: int) -> Dictionary:
	var index: int = 0
	for i: int in TITLES.size():
		if renown >= int(TITLES[i]["renown"]):
			index = i
	var held: Dictionary = TITLES[index]
	var next_name: String = ""
	var next_at: int = -1
	if index + 1 < TITLES.size():
		next_name = String(TITLES[index + 1]["title"])
		next_at = int(TITLES[index + 1]["renown"])
	return {
		"title": String(held["title"]),
		"renown": int(held["renown"]),
		"perk": String(held["perk"]),
		"next": next_name,
		"next_at": next_at
	}


# ----------------------------------------------------------- rep deltas --

## Reputation gained or lost with a port for plundering a given kind of
## hull. See the table above the module for the frozen numbers.
static func delta_plunder(kind: String) -> float:
	if PLUNDER_DELTA.has(kind):
		return float(PLUNDER_DELTA[kind])
	return 0.0


# ------------------------------------------------------------- internal --

static func _has_service(port: Dictionary, service: String) -> bool:
	var services: Variant = port.get("services", null)
	if not (services is Array):
		return false
	return (services as Array).has(service)


## Numbers only: anything else on the table is treated as neutral.
static func _as_float(value: Variant) -> float:
	if value is float or value is int:
		return float(value)
	return 0.0
