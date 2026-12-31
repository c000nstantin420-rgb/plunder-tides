extends RefCounted
## Crew roster logic for Plunder Tides: stations, injuries, mutiny, rations, shares.
##
## Pure leaf module: no autoloads, no class_name, no prints, and it never mutates the
## crew except for the one `station` write in assign(). Every function takes the crew
## array (Crew member states, contract schema) plus the ship-side numbers it needs, so
## the save file stays the caller's business and the module is testable on its own.
##
## ---------------------------------------------------------------------------
## INJURIES (contract round 4)
##   injury      sailor gunner carp fighter cook charisma   note
##   none         1.00   1.00   1.00  1.00   1.00   1.00
##   wound        0.80   0.80   0.80  0.80   0.80   0.80    until treated
##   lost_leg     0.55   1.00   0.65  0.55   0.75   1.00    mobility, not craft
##   lost_hand    0.80   0.50   0.60  0.75   0.70   1.00    one hand: gunnery worst
##   lost_eye     1.00   0.75   1.00  0.75   1.00   1.00    aim only: guns and cutlass
##   crippled     0.45   0.45   0.45  0.45   0.45   0.85
##   (unknown)    1.00 everywhere - an unreadable injury id is treated as healthy
## Round 4 also lists "pistol/cutlass aim -25 %" as a separate line; that is the gunner
## and fighter column above, folded in so an injury is exactly one multiplier per skill.
## Trait `iron_constitution` halves any loss that is not already a total one, applied to
## the injury multiplier only: gunner with a lost hand goes 0.50 -> 0.75.
##
## DRUNK (round 6)
##   sailor / gunner / carpenter lose 0.25 * clamp(drunk, 0, 1): pumps and reload drills.
##   cook / fighter / charisma are untouched - a drunk crew still sings and still swings.
##   Trait `drunkard` applies the full drink weight on top, whether or not the tot was
##   poured; the weight lives in scripts/data/traits.gd, key `drink`.
##
## TRAITS (round 8)
##   Every personality number is read from scripts/data/traits.gd, so the roster and the
##   trait table can never disagree. The roster consumes four keys:
##     mutiny   added to the mutiny weight of the member (0.02 * weight per head)
##     boarding added to the fighter skill of the member (brave +15 %, cutthroat +10 %)
##     drink    the drink penalty a drunkard pays dry on sailor / gunner / carpenter
##     iron     the fraction of an injury loss kept (0.5 halves it)
##   Unknown trait ids read 0.0 and are neutral, which keeps `steady`, `lucky` and the
##   other pre-round-8 ids from crew_gen playable.
##
## ---------------------------------------------------------------------------
## MUTINY RISK (0..1, result = clamp(p, 0, 1))
##   m, l, t      average morale / loyalty / rations_ratio of the living crew
##   g            pressure hoard factor
##                g_raw = gold / (1 + gold + wage_bill + recent_loot * scale)
##                scale = 3 at an empty hold, 0.75 when it is full; hoard = clamp(g_raw, 0, 0.4)
##   u            share of the crew that is off-pay (absent pay_mode or a zero share)
##   n            neglect = clamp(1 - (0.5 m + 0.3 l + 0.2 t), 0, 1)
##   p = 0.45 (1 - m) + 0.15 (1 - l) + 0.15 (1 - t) + 0.10 g + 0.15 u + 0.20 n
##       + 0.02 * (sum of trait weights) / crew size
##   trait weights: the `mutiny` weight of each member's trait, read from
##   scripts/data/traits.gd (brave -0.30, loyal -0.30, mutineer +0.40, greedy +0.20,
##   cutthroat +0.10, religious -0.20, and +0.05 for drunkard, superstitious, gambler,
##   homesick; every other trait is neutral at 0.0)
## Monotone by construction: morale, loyalty and rations enter once, with a positive
## weight, through (1 - x); gold and recent_loot enter only the hoard fraction, which
## grows with gold and shrinks with loot (loot is what pays the shares); trait weights
## are fixed per member and enter once with a positive sign.
##
## ---------------------------------------------------------------------------
## RATIONS (per living crew member per day, round 1 provisioning + round 6 rum rule)
##   need_rations = 0.12 per head, need_water = 0.156 per head, per day.
##   ration_days  = rations / (0.12 * n)           dry store at full rations
##   water_days   = water   / (0.156 * n)          water store
##   days         = min(ration_days, water_days)   provisioning horizon
##   short_in     = ration_days                    the day the cook's store is empty;
##                                                 earlier than `days` never, and it
##                                                 is `days` when the food is what binds
##   rum_substitute = 0.25 * n * days              rum units for the chronic-shortage
##                                                 rule, which halves the rations
## Round 6: rum doubles as food and one unit covers two crew-days, so half rations for
## the whole horizon need 0.5 * n * days crew-days = 0.25 * n * days rum units. Rum
## never buys extra days here (water is the harder limit at sea); the field is the
## rum bill for stretching the store, and the economy module converts it to gold.
## Nobody alive means nobody to feed: every value is 0.0.
##
## ---------------------------------------------------------------------------
## SHARES
##   wage crews are paid first, one daily wage each; share crews take share * total of
##   the original pot. Shares are capped by whatever is left after wages, so the sum of
##   every payout plus the captain's remainder can never exceed the pot: a short purse
##   pays the shares proportionally less instead of going into debt.

const STATIONS: Array = ["idle", "helm", "guns", "pump", "lookout", "cook", "carpenter", "board"]
const SKILLS: Array = ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]
const INJURIES: Array = ["none", "wound", "lost_leg", "lost_hand", "lost_eye", "crippled"]

const RATIONS_PER_CREW_DAY := 0.12
const WATER_PER_CREW_DAY := 0.156
## Round 6: one unit of rum covers two crew-days of rations.
const RUM_CREW_DAYS := 2.0

const DEAD_HEALTH := 0.05
const DRUNK_VISIBLE := 0.2

const INJURY_TABLE := {
	"none": {"sailor": 1.00, "gunner": 1.00, "carpenter": 1.00, "fighter": 1.00, "cook": 1.00, "charisma": 1.00},
	"wound": {"sailor": 0.80, "gunner": 0.80, "carpenter": 0.80, "fighter": 0.80, "cook": 0.80, "charisma": 0.80},
	"lost_leg": {"sailor": 0.55, "gunner": 1.00, "carpenter": 0.65, "fighter": 0.55, "cook": 0.75, "charisma": 1.00},
	"lost_hand": {"sailor": 0.80, "gunner": 0.50, "carpenter": 0.60, "fighter": 0.75, "cook": 0.70, "charisma": 1.00},
	"lost_eye": {"sailor": 1.00, "gunner": 0.75, "carpenter": 1.00, "fighter": 0.75, "cook": 1.00, "charisma": 1.00},
	"crippled": {"sailor": 0.45, "gunner": 0.45, "carpenter": 0.45, "fighter": 0.45, "cook": 0.45, "charisma": 0.85}
}
const INJURY_LABELS := {
	"wound": "Wound", "lost_leg": "Lost leg", "lost_hand": "Lost hand",
	"lost_eye": "Lost eye", "crippled": "Crippled"
}
const SKILL_LABELS := {
	"sailor": "sailing", "gunner": "gunnery", "carpenter": "carpentry",
	"fighter": "fighting", "cook": "cooking", "charisma": "presence"
}

const DRINK_SKILLS: Array = ["sailor", "gunner", "carpenter"]
const DRINK_PENALTY := 0.25

## The one trait table in the project (contract round 8). roster.gd consumes the keys
## mutiny, boarding, drink and iron; the rest are for boarding, expeditions and morale.
const TraitsData = preload("res://scripts/data/traits.gd")

const P_MORALE := 0.45
const P_LOYALTY := 0.15
const P_RATIONS := 0.15
const P_HOARD := 0.10
const P_UNPAID := 0.15
const P_NEGLECT := 0.20
const HOARD_CAP := 0.40
const MUTINY_TRAIT_STEP := 0.02
const LOOT_SCALE_EMPTY := 3.0
const LOOT_SCALE_FULL := 0.75

const GOLD_STEPS := 1000.0

# ---------------------------------------------------------------------------
# stations
# ---------------------------------------------------------------------------

## Put one crew member on a station. Writes `station` on the member in place.
## Returns {"ok": bool, "error": String, "member": Dictionary}; a rejected order leaves
## the member untouched and returns an empty member dict.
func assign(crew: Array, index: int, station: String) -> Dictionary:
	if crew == null or index < 0 or index >= crew.size():
		return {"ok": false, "error": "no crew member at index %d" % index, "member": {}}
	var raw: Variant = crew[index]
	if typeof(raw) != TYPE_DICTIONARY:
		return {"ok": false, "error": "entry %d is not a crew member" % index, "member": {}}
	var station_id := String(station).strip_edges().to_lower()
	if not STATIONS.has(station_id):
		return {"ok": false, "error": "unknown station '%s'" % String(station), "member": {}}
	var member: Dictionary = raw
	if float(member.get("health", 1.0)) <= DEAD_HEALTH:
		return {"ok": false, "error": "the dead hold no station", "member": {}}
	member["station"] = station_id
	return {"ok": true, "error": "", "member": member}

## Station -> headcount. Every station in STATIONS is present even at zero, so the
## muster screen can draw a stable list. Dead crew count for nothing.
func station_counts(crew: Array) -> Dictionary:
	var counts: Dictionary = {}
	for station in STATIONS:
		counts[station] = 0
	if crew == null:
		return counts
	for entry in crew:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var member: Dictionary = entry
		if float(member.get("health", 1.0)) <= DEAD_HEALTH:
			continue
		var station := String(member.get("station", "idle")).strip_edges().to_lower()
		if not STATIONS.has(station):
			station = "idle"
		counts[station] = int(counts[station]) + 1
	return counts

# ---------------------------------------------------------------------------
# skills
# ---------------------------------------------------------------------------

## Skill the member can actually deliver: base * injury * drink * trait, clamped 0..1.
## Unknown skills read as 0 and no multiplier applies.
func effective_skill(member: Dictionary, skill: String) -> float:
	var skill_id := String(skill).strip_edges().to_lower()
	var skills: Variant = member.get("skills", {})
	if typeof(skills) != TYPE_DICTIONARY or not skills.has(skill_id):
		return 0.0
	var base: float = maxf(0.0, float(skills[skill_id]))
	var mult: float = _injury_multiplier(member, skill_id) * _drink_multiplier(member, skill_id)
	mult *= _trait_multiplier(member, skill_id)
	return clampf(base * mult, 0.0, 1.0)

## Human readable injury line, e.g. "Lost hand: gunnery -50 %". Healthy crew get
## "Fit for duty.". Percentages are rounded to whole points; injured skills under 1 %
## lost are not worth a line.
func wound_penalty_summary(member: Dictionary) -> String:
	var injury := _injury_id(member)
	if injury == "none":
		return "Fit for duty."
	var iron: float = _iron_fraction(member)
	var lines: Array = []
	for skill_id in SKILLS:
		var mult: float = _with_iron(float(INJURY_TABLE[injury][skill_id]), iron)
		var loss: int = int(round((1.0 - mult) * 100.0))
		if loss >= 1:
			lines.append("%s -%d %%" % [String(SKILL_LABELS[skill_id]), loss])
	if lines.is_empty():
		return String(INJURY_LABELS[injury]) + ": no penalty"
	return String(INJURY_LABELS[injury]) + ": " + ", ".join(PackedStringArray(lines))

# ---------------------------------------------------------------------------
# mutiny
# ---------------------------------------------------------------------------

## 0..1 mutiny risk, see the header for the formula.
## Inputs: gold on board, rations_ratio (0 = nothing left, 1 = fully provisioned),
## recent_loot (gold taken in the last few days - spent on the crew, it calms them).
func mutiny_risk(crew: Array, gold: float, rations_ratio: float, recent_loot: float) -> float:
	var members: Array = _living(crew)
	var n: int = members.size()
	if n == 0:
		return 0.0
	var morale_sum: float = 0.0
	var loyalty_sum: float = 0.0
	var wage_bill: float = 0.0
	var trait_sum: float = 0.0
	var off_pay: int = 0
	for entry in members:
		var member: Dictionary = entry
		morale_sum += clampf(float(member.get("morale", 0.5)), 0.0, 1.0)
		loyalty_sum += clampf(float(member.get("loyalty", 0.5)), 0.0, 1.0)
		wage_bill += maxf(0.0, float(member.get("wage", 0.0)))
		trait_sum += TraitsData.weight(_trait_id(member), "mutiny")
		var mode := String(member.get("pay_mode", "wage")).strip_edges().to_lower()
		if mode != "wage" and mode != "share":
			off_pay += 1
		elif mode == "share" and float(member.get("share", 0.0)) <= 0.0:
			off_pay += 1
	var morale: float = clampf(morale_sum / float(n), 0.0, 1.0)
	var loyalty: float = clampf(loyalty_sum / float(n), 0.0, 1.0)
	var rations: float = clampf(rations_ratio, 0.0, 1.0)
	var unpaid: float = clampf(float(off_pay) / float(n), 0.0, 1.0)

	var purse: float = _clean_gold(gold)
	var loot: float = maxf(0.0, _clean_gold(recent_loot))
	var scale: float = lerpf(LOOT_SCALE_EMPTY, LOOT_SCALE_FULL, rations)
	var hoard: float = clampf(purse / (1.0 + purse + wage_bill + loot * scale), 0.0, HOARD_CAP)
	var neglect: float = clampf(1.0 - (0.5 * morale + 0.3 * loyalty + 0.2 * rations), 0.0, 1.0)

	var pressure: float = P_MORALE * (1.0 - morale) + P_LOYALTY * (1.0 - loyalty) \
		+ P_RATIONS * (1.0 - rations) + P_HOARD * hoard + P_UNPAID * unpaid \
		+ P_NEGLECT * neglect + MUTINY_TRAIT_STEP * trait_sum / float(n)
	return clampf(pressure, 0.0, 1.0)

# ---------------------------------------------------------------------------
# rations
# ---------------------------------------------------------------------------

## Provisioning report. rations = dry stores, water = water store.
## Returns {"days", "short_in", "rum_substitute", "crew_days", "ration_days", "water_days"}.
## Nobody to feed means days 0 (rum_substitute 0): there is no shortage, there is just
## an empty ship.
func rations_days(crew: Array, rations: float, water: float) -> Dictionary:
	var n: int = _living(crew).size()
	var store: float = maxf(0.0, _clean_gold(rations))
	var water_store: float = maxf(0.0, _clean_gold(water))
	if n == 0:
		return {
			"days": 0.0, "short_in": 0.0, "rum_substitute": 0.0,
			"crew_days": 0.0, "ration_days": 0.0, "water_days": 0.0
		}
	var need_rations: float = float(n) * RATIONS_PER_CREW_DAY
	var need_water: float = float(n) * WATER_PER_CREW_DAY
	var ration_days: float = store / need_rations
	var water_days: float = water_store / need_water
	var days: float = minf(ration_days, water_days)
	# Half rations for every day of the horizon, paid for in rum at RUM_CREW_DAYS each.
	var rum: float = (0.5 * float(n) * days) / RUM_CREW_DAYS
	return {
		"days": days,
		"short_in": ration_days,
		"rum_substitute": rum,
		"crew_days": float(n),
		"ration_days": ration_days,
		"water_days": water_days
	}

# ---------------------------------------------------------------------------
# pay
# ---------------------------------------------------------------------------

## Split the purse. Wage crews are paid first, one daily wage each; share crews then
## take share * total_gold of the original pot, capped by whatever is left after wages
## so the split can never pay out more than the pot. The dead draw no pay and neither
## does a corrupt entry. Returns [{"id", "name", "pay_mode", "share", "wage", "pay",
## "paid", "short"}] with `short` the unmet part of that member's claim; the captain's
## remainder is what the crew did not take (see captain_cut()).
func share_cut(crew: Array, total_gold: float) -> Array:
	var out: Array = []
	if crew == null or crew.is_empty():
		return out
	var gold: float = _clean_gold(total_gold)
	var members: Array = []
	for entry in crew:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var member: Dictionary = entry
		if float(member.get("health", 1.0)) <= DEAD_HEALTH:
			continue
		members.append(member)
	if members.is_empty():
		return out

	var wage_claim: float = 0.0
	var share_claim: float = 0.0
	for entry in members:
		var member: Dictionary = entry
		if String(member.get("pay_mode", "wage")) == "share":
			share_claim += clampf(float(member.get("share", 0.0)), 0.0, 1.0)
		else:
			wage_claim += maxf(0.0, float(member.get("wage", 0.0)))
	var wage_pool: float = minf(wage_claim, gold)
	var share_pool: float = minf(share_claim * gold, gold - wage_pool)

	var rows: Array = []
	for i in members.size():
		var member: Dictionary = members[i]
		var mode := String(member.get("pay_mode", "wage"))
		var wage: float = maxf(0.0, float(member.get("wage", 0.0)))
		var share: float = clampf(float(member.get("share", 0.0)), 0.0, 1.0)
		var want: float = share * gold if mode == "share" else wage
		var got: float = 0.0
		if mode == "share":
			if share_claim > 0.0:
				got = share_pool * (share / share_claim)
		elif wage_claim > 0.0:
			got = wage_pool * (wage / wage_claim)
		rows.append({
			"id": String(member.get("id", "c_%03d" % i)),
			"name": String(member.get("name", "Sailor")),
			"pay_mode": mode,
			"share": share,
			"wage": wage,
			"want": want,
			"pay": _floor_gold(got),
			"paid": 0.0,
			"short": 0.0
		})

	# Rounding dust: each pool's residue goes to its largest recipient, so both pools
	# balance exactly and the total stays inside the pot. Everything is rounded before
	# the final trim - rounding afterwards would hand the dust back out again.
	if wage_claim > 0.0:
		_absorb(rows, "wage", wage_pool - _pool_total(rows, "wage"))
	if share_claim > 0.0:
		_absorb(rows, "share", share_pool - _pool_total(rows, "share"))
	var total: float = _total(rows)
	if total > gold + 0.000000001:
		_trim(rows, total - gold)
	for row in rows:
		row["paid"] = row["pay"]
		row["short"] = maxf(0.0, float(row["want"]) - float(row["pay"]))
	return rows

## Captain's cut after the crew is paid. Never negative.
func captain_cut(crew: Array, total_gold: float) -> float:
	var gold: float = _clean_gold(total_gold)
	return maxf(0.0, gold - _total(share_cut(crew, gold)))

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

func _living(crew: Array) -> Array:
	var out: Array = []
	if crew == null:
		return out
	for entry in crew:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var member: Dictionary = entry
		if float(member.get("health", 1.0)) <= DEAD_HEALTH:
			continue
		out.append(member)
	return out

func _injury_id(member: Dictionary) -> String:
	var injury := String(member.get("injury", "none")).strip_edges().to_lower()
	if injury == "" or not INJURIES.has(injury):
		return "none"
	return injury

## Normalised trait id of a member. Unknown and absent traits read "" (neutral).
func _trait_id(member: Dictionary) -> String:
	return String(member.get("trait", "")).strip_edges().to_lower()

## Fraction of an injury loss this member keeps: iron_constitution halves it, everyone
## else keeps the loss whole. A zero weight means "no iron", never "no loss".
func _iron_fraction(member: Dictionary) -> float:
	var iron: float = TraitsData.weight(_trait_id(member), "iron")
	return iron if iron > 0.0 else 1.0

func _injury_multiplier(member: Dictionary, skill_id: String) -> float:
	var injury := _injury_id(member)
	if injury == "none":
		return 1.0
	var mult: float = float(INJURY_TABLE[injury][skill_id])
	if mult >= 1.0:
		return 1.0
	var iron: float = _iron_fraction(member)
	if iron < 1.0:
		mult = _with_iron(mult, iron)
	return mult

func _with_iron(mult: float, iron: float) -> float:
	return 1.0 - (1.0 - mult) * iron

func _drink_multiplier(member: Dictionary, skill_id: String) -> float:
	if not DRINK_SKILLS.has(skill_id):
		return 1.0
	var penalty: float = DRINK_PENALTY * clampf(float(member.get("drunk", 0.0)), 0.0, 1.0)
	# A drunkard pays the full drink weight dry, whether or not the tot was poured.
	var trait_penalty: float = clampf(TraitsData.weight(_trait_id(member), "drink"), 0.0, 1.0)
	if trait_penalty > penalty:
		penalty = trait_penalty
	return clampf(1.0 - penalty, 0.0, 1.0)

func _trait_multiplier(member: Dictionary, skill_id: String) -> float:
	var mult: float = 1.0
	if skill_id == "fighter":
		mult += TraitsData.weight(_trait_id(member), "boarding")
	return mult

func _clean_gold(value: float) -> float:
	if is_nan(value) or is_inf(value):
		return 0.0
	return maxf(0.0, value)

## Cash is paid down to the copper, never up: rounding a payout up is how a split ends
## up paying out more than the purse held.
func _floor_gold(value: float) -> float:
	return floor(value * GOLD_STEPS + 0.0000001) / GOLD_STEPS

func _total(rows: Array) -> float:
	var sum: float = 0.0
	for row in rows:
		sum += float(row["pay"])
	return sum

func _pool_total(rows: Array, mode: String) -> float:
	var sum: float = 0.0
	for row in rows:
		if String(row["pay_mode"]) == mode:
			sum += float(row["pay"])
	return sum

## Give the leftover of one pay pool to the largest row of that pool, so the pool adds
## up exactly. `residue` is zero or positive: payouts are floored, so a pool can only
## ever be short. The row is set to the pool value itself - rounding it would push the
## split back over the pot.
func _absorb(rows: Array, mode: String, residue: float) -> void:
	if absf(residue) < 0.000000001:
		return
	var best: Dictionary = {}
	var best_pay: float = -1.0
	for row in rows:
		if String(row["pay_mode"]) != mode:
			continue
		var pay: float = float(row["pay"])
		if pay > best_pay:
			best_pay = pay
			best = row
	if best.is_empty():
		return
	best["pay"] = maxf(0.0, best_pay + residue)

## Take an overshoot back off the largest rows first. Exact subtraction, no rounding.
func _trim(rows: Array, overshoot: float) -> void:
	var order: Array = []
	for row in rows:
		order.append(row)
	order.sort_custom(func(a, b): return float(a["pay"]) > float(b["pay"]))
	var left: float = overshoot
	for row in order:
		if left <= 0.0:
			break
		var pay: float = float(row["pay"])
		if pay <= 0.0:
			continue
		var cut: float = minf(pay, left)
		row["pay"] = pay - cut
		left -= cut
