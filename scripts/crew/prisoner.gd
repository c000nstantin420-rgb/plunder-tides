extends RefCounted
## Prisoners of war for Plunder Tides: ransom, impressment, marooning, slave sales.
##
## Pure leaf module: no autoloads, no class_name, no prints. Every member dict is
## read, never re-shaped, except where the API says a write happens (apply_ransom
## writes into the member it is given, impress returns a copy of its own).
##
## A surrendered crew is taken, not killed, so everything here is about what a
## captive is worth and what it costs to keep one.
##
## ---------------------------------------------------------------------------
## RANSOM (clamped 20 .. 600 gold)
##   base     = BASE_RANSOM * archetype rank * (1 + 0.35 * experience)
##              * (0.5 + 0.5 * health)
##   prisoner = base * PRISONER_BONUS   (a known commodity fetches more)
##   dead (health <= 0) is worth 0.0 and is never clamped up to the 20 floor.
## The rank table is a local copy of the relative worth of the twelve archetypes
## (deckhand 0.90 .. foreman 1.60): crew_archetypes.gd holds wages, not worth, and
## this module must not read data tables through DB. A missing or unknown
## archetype reads rank 1.0; a missing experience reads 0.0.
##
## ---------------------------------------------------------------------------
## SLAVE PRICE (floor 10.0 gold, dead is 0.0)
##   price     = 0.65 * base * injury * black_market * (1 + rep_bonus)
##   injury    = none 1.00, lost_eye 0.85, wound 0.80, lost_leg 0.65,
##               lost_hand 0.60, crippled 0.45, unknown 1.00
##   rep_bonus = SLAVE_REP_BONUS per full 100 renown above 0, capped at REP_BONUS_CAP
##   black_market = 1.35 at a black-market port, 1.0 elsewhere
## Every living member lands at or above the 10.0 floor; a crippled nobody in a
## frontier port is the case that hits it.
##
## ---------------------------------------------------------------------------
## IMPRESS / MAROON
##   impress() frees a captive into the crew: prisoner false, loyalty set,
##   station "idle", mutiny 0.0, every other field copied verbatim, deep.
##   maroon() never touches the member: it reports the heat and renown the act
##   costs and the gold it never brings (always 0.0).
##
## ---------------------------------------------------------------------------
## TAKE
##   take() fills the hold in crew order - first aboard, first kept - because a
##   boarding party has no time to price the cargo. No rolls are consumed, so a
##   take is reproducible from the crew order alone; the rng parameter stays on
##   the signature for callers that hold one and is neither seeded nor advanced.
##   The `seed` given to _init() is stored for flavour work that has not landed
##   and changes nothing: every function in this file is pure.

const CAP_PER_CABIN := 2
const BASE_RANSOM := 40.0
const IMPRESS_LOYALTY := 0.15
const MAROON_HEAT := 2.0
const MAROON_RENOWN := 1.0
const SLAVE_REP_BONUS := 0.02      # fraction of price per 100 renown above 0

const RANSOM_MIN := 20.0
const RANSOM_MAX := 600.0
const PRISONER_BONUS := 1.6
const EXPERIENCE_WEIGHT := 0.35
const EXPERIENCE_CAP := 3.0
const HEALTH_WEIGHT := 0.5

const SLAVE_FACTOR := 0.65
const SLAVE_FLOOR := 10.0
const BLACK_MARKET_MULT := 1.35
const REP_STEP := 100.0
const REP_BONUS_CAP := 0.5

const DEAD_HEALTH := 0.0

## Relative worth of a captive by archetype: what a buyer would pay for the
## training, not for the wages the man draws.
const RANKS := {
	"stowaway": 0.60,
	"cook": 0.80,
	"deckhand": 0.90,
	"fighter": 1.00,
	"carpenter": 1.10,
	"gunner": 1.20,
	"bosun": 1.25,
	"pilot": 1.30,
	"navigator": 1.35,
	"surgeon": 1.40,
	"quartermaster": 1.50,
	"foreman": 1.60
}
const DEFAULT_RANK := 1.00

## What an injury does to the price of a body: canniness survives a wound, a lost
## hand costs gun revenue, a cripple is cheap and a dead man is worthless.
const INJURY_VALUE := {
	"none": 1.00,
	"lost_eye": 0.85,
	"wound": 0.80,
	"lost_leg": 0.65,
	"lost_hand": 0.60,
	"crippled": 0.45
}

var _seed: int = 1

func _init(seed_value: int = 1) -> void:
	_seed = seed_value

# ---------------------------------------------------------------------------
# prisoners
# ---------------------------------------------------------------------------

## Is this member being held? A missing key is false: crews made before the
## prisoner wave have neither `prisoner` nor `ransom`.
func is_prisoner(member: Dictionary) -> bool:
	if not member.has("prisoner"):
		return false
	var flag: Variant = member["prisoner"]
	if flag is bool:
		return flag
	return false

## Prisoner berths aboard: two per cabin, none on a coffin ship.
func capacity(cabins: int) -> int:
	return maxi(cabins, 0) * CAP_PER_CABIN

## What the man is worth alive, 20 .. 600 gold. The dead are worth 0.0.
func ransom_value(member: Dictionary) -> float:
	if _is_dead(member):
		return 0.0
	var value: float = _base_value(member)
	if is_prisoner(member):
		value *= PRISONER_BONUS
	return clampf(snappedf(value, 0.1), RANSOM_MIN, RANSOM_MAX)

## Free a captive into the crew: a deep copy with prisoner false, the given
## loyalty, station "idle" and no mutiny. The input dict is not touched.
func impress(member: Dictionary, loyalty: float = IMPRESS_LOYALTY) -> Dictionary:
	var copy: Dictionary = member.duplicate(true)
	copy["prisoner"] = false
	copy["loyalty"] = clampf(loyalty, 0.0, 1.0)
	copy["station"] = "idle"
	copy["mutiny"] = 0.0
	return copy

## Put a man ashore on a barren cay. Cheap, cruel, and the navy notices.
## Never writes to the member. gold is always 0.0: marooning pays nothing.
func maroon(member: Dictionary) -> Dictionary:
	var who := String(member.get("name", "")).strip_edges()
	if who == "":
		who = "a prisoner"
	return {
		"heat": MAROON_HEAT,
		"renown": MAROON_RENOWN,
		"gold": 0.0,
		"text": "Marooned %s on a barren cay; the navy will hear of it." % who
	}

## What a slave dealer pays for the body. Dead men are worth 0.0; living men are
## never worth less than SLAVE_FLOOR.
func slave_price(member: Dictionary, rep: int, black_market: bool) -> float:
	if _is_dead(member):
		return 0.0
	var price: float = SLAVE_FACTOR * _base_value(member) * _injury_value(member)
	if black_market:
		price *= BLACK_MARKET_MULT
	var renown: float = clampf(float(rep), 0.0, 100000.0)
	price *= 1.0 + minf(SLAVE_REP_BONUS * floor(renown / REP_STEP), REP_BONUS_CAP)
	return maxf(snappedf(price, 0.01), SLAVE_FLOOR)

## Prisoners that do not fit: the tail of the list beyond capacity, in order.
## The list is the prisoner list - it is split positionally, not judged.
func excess(prisoners: Array, cabins: int) -> Array:
	var out: Array = []
	if prisoners == null:
		return out
	var limit: int = capacity(cabins)
	for i in range(prisoners.size()):
		if i >= limit:
			out.append(prisoners[i])
	return out

## Split a surrendered crew into what the berths hold and what does not.
## Returns {"kept": Array, "excess": Array, "ransom_total": float}.
func take(crew: Array, cabins: int, rng: RandomNumberGenerator) -> Dictionary:
	var kept: Array = []
	var left: Array = []
	var limit: int = capacity(cabins)
	if crew != null:
		for entry in crew:
			if kept.size() < limit:
				kept.append(entry)
			else:
				left.append(entry)
	var total: float = 0.0
	for entry in kept:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var member: Dictionary = entry
		total += ransom_value(member)
	return {
		"kept": kept,
		"excess": left,
		"ransom_total": snappedf(total, 0.01)
	}

## Collect on a held man: gold goes into the purse, the man stops being a
## prisoner and his agreed `ransom` is cleared. A man already freed yields 0.
## Returns {"gold": float, "text": String}.
func apply_ransom(player: Dictionary, member: Dictionary) -> Dictionary:
	var who := String(member.get("name", "")).strip_edges()
	if who == "":
		who = "the prisoner"
	if not is_prisoner(member):
		player["gold"] = _clean_gold(float(player.get("gold", 0.0)))
		return {
			"gold": 0.0,
			"text": "%s was no longer a prisoner; no ransom was paid." % who
		}
	var agreed: float = _clean_gold(float(member.get("ransom", 0.0)))
	var amount: float = agreed if agreed > 0.0 else ransom_value(member)
	player["gold"] = _clean_gold(float(player.get("gold", 0.0))) + amount
	member["prisoner"] = false
	member["ransom"] = 0
	return {
		"gold": amount,
		"text": "Ransom of %.1f gold paid for %s." % [amount, who]
	}

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _base_value(member: Dictionary) -> float:
	var rank: float = float(RANKS.get(String(member.get("archetype", "")).strip_edges().to_lower(), DEFAULT_RANK))
	var experience: float = clampf(float(member.get("experience", 0.0)), 0.0, EXPERIENCE_CAP)
	var health: float = clampf(float(member.get("health", 1.0)), 0.0, 1.0)
	var health_factor: float = 1.0 - HEALTH_WEIGHT + HEALTH_WEIGHT * health
	return BASE_RANSOM * rank * (1.0 + EXPERIENCE_WEIGHT * experience) * health_factor

func _injury_value(member: Dictionary) -> float:
	var injury := String(member.get("injury", "none")).strip_edges().to_lower()
	if injury == "":
		return 1.0
	return float(INJURY_VALUE.get(injury, 1.0))

func _is_dead(member: Dictionary) -> bool:
	return float(member.get("health", 1.0)) <= DEAD_HEALTH

func _clean_gold(value: float) -> float:
	if is_nan(value) or is_inf(value):
		return 0.0
	return maxf(0.0, value)
