extends RefCounted
## Plunder Tides — AI-initiated engagement (wave 14).
##
## One combat: the side screen decides a fight, and until now nothing but the
## player's own button could start one. A hostile sail was therefore a free pass —
## you could simply never press ENGAGE and sail on through every pirate and every
## patrol. This module is the other half of the decision: a hostile captain prices
## the range and the closing speed, bears down, telegraphs for 3 s so the player
## has time to run, and then opens the duel himself.
##
## Rules (the numbers live here; main.gd only carries them through):
##   * a navy ship initiates inside 180 m, a pirate inside 220 m (bolder), a
##     provoked merchant inside 200 m. Merchants never start a fight on their own.
##   * a hostile closes inside 260 m; if the player is clearly faster and pulling
##     away she gives up at 320 m ("she falls off").
##   * she initiates only while the closing speed allows it: she is at least as
##     fast, or the player is stopped, or the player is turning.
##   * the telegraph is 3.0 s and no duel may open during it.
##   * one AI duel at a time: a live duel or a running telegraph blocks the next.
##   * 15 s after any duel ends, 25 s after a BREAK OFF.
##
## Deterministic: no randomness anywhere, every decision is a pure function of the
## numbers handed in, so a fixed state and dt sequence always produce the same
## verdicts.
##
## Pure leaf module: no autoloads, no class_name, no prints.

## Seconds between "he bears down" and the screen opening: the player's time to run.
const TELEGRAPH_S: float = 3.0
## A hostile that gets this close is no longer passing by — she bears down.
const APPROACH_M: float = 260.0
## Past this she has lost the chase and logs that she falls off.
const GIVE_UP_M: float = 320.0
## Faction initiation ranges. Pirates are bolder than the Crown's ships.
const NAVY_INITIATE_M: float = 180.0
const PIRATE_INITIATE_M: float = 220.0
const MERCHANT_INITIATE_M: float = 200.0
## Cooldowns. A BREAK OFF buys more distance than a fight that ran its course.
const DUEL_COOLDOWN_S: float = 15.0
const BREAK_COOLDOWN_S: float = 25.0
## "Much stronger": her guns against yours, or her hull against yours.
const OUTGUN_RATIO: float = 1.5
## Below this the player is stopped: no amount of sailing is getting her away.
const STOPPED_KN: float = 0.6
## Above this the player is turning, which is how a chase is lost.
const TURN_RATE_RAD_S: float = 0.30
## Knots of tolerance before "she is faster" counts as "clearly faster".
const SPEED_MARGIN_KN: float = 0.05

## The exact wording the sea view logs. `main` composes these so the log lines and
## the tests speak the same strings.
const BEARS_DOWN_LINE: String = "%s bears down - he means to fight"
const FALL_OFF_LINE: String = "she falls off"
const OUTGUN_LINE: String = "He outguns you %d guns to %d — RUN"

var _telegraph_t: float = 0.0
var _telegraph_kind: String = ""
var _duel_cd: float = 0.0
var _break_cd: float = 0.0


func reset() -> void:
	_telegraph_t = 0.0
	_telegraph_kind = ""
	_duel_cd = 0.0
	_break_cd = 0.0


## One frame of the clocks. The telegraph counts down here; opening the duel is
## the caller's job (it owns the target), which is what keeps a running duel and a
## running telegraph in one hand.
func tick(dt: float) -> void:
	var d: float = maxf(dt, 0.0)
	if _telegraph_kind != "":
		_telegraph_t = maxf(0.0, _telegraph_t - d)
	_duel_cd = maxf(0.0, _duel_cd - d)
	_break_cd = maxf(0.0, _break_cd - d)


# ------------------------------------------------------------------ factions

## Which ships may start a fight. A neutral merchant is a prize, not a brawler:
## she only turns on a player who already fired on or grappled her.
func is_hostile(kind: String, provoked: bool = false) -> bool:
	match kind:
		"naval", "pirate":
			return true
		"merchant":
			return provoked
		_:
			return false


## The range this faction starts a duel inside.
func threshold_for(kind: String) -> float:
	match kind:
		"naval":
			return NAVY_INITIATE_M
		"pirate":
			return PIRATE_INITIATE_M
		"merchant":
			return MERCHANT_INITIATE_M
		_:
			return 0.0


## Inside this she bears down (the navy and the pirates do this on sight; a
## merchant only once she has been fired on).
func should_approach(kind: String, provoked: bool, dist: float) -> bool:
	if not is_hostile(kind, provoked):
		return false
	return dist <= APPROACH_M


## The chase is lost: she was closing, she is now out of reach and outrun. The
## caller asks this only about a hostile she has already flagged as closing in.
func should_give_up(kind: String, provoked: bool, dist: float,
		own_speed: float, foe_speed: float, foe_turn_rate: float,
		range_rate: float) -> bool:
	if not is_hostile(kind, provoked):
		return false
	if dist < GIVE_UP_M:
		return false
	return not closing_ok(own_speed, foe_speed, foe_turn_rate, range_rate)


## Can she hold the chase at all? Faster hull, or a player who is stopped or
## busy turning. A player who is clearly faster and opening the range gets away.
func closing_ok(own_speed: float, foe_speed: float, foe_turn_rate: float,
		range_rate: float) -> bool:
	if foe_speed < STOPPED_KN:
		return true
	if absf(foe_turn_rate) >= TURN_RATE_RAD_S:
		return true
	if own_speed >= foe_speed - SPEED_MARGIN_KN:
		return true
	# slower than her and the range is opening: the chase is over
	return range_rate <= 0.0


## The whole initiation verdict in one call: in range for her faction, in a chase
## she can actually hold, and nothing already fighting.
func should_initiate(kind: String, provoked: bool, dist: float,
		own_speed: float, foe_speed: float, foe_turn_rate: float,
		range_rate: float, busy: bool = false) -> bool:
	if busy or not is_hostile(kind, provoked):
		return false
	if dist > threshold_for(kind):
		return false
	return closing_ok(own_speed, foe_speed, foe_turn_rate, range_rate)


# ------------------------------------------------------------------ state


func telegraphing() -> bool:
	return _telegraph_kind != ""


## Armed and out of time: the caller may open the duel on this frame.
func ready_to_open() -> bool:
	return _telegraph_kind != "" and _telegraph_t <= 0.000001


func telegraph_left() -> float:
	return _telegraph_t


func telegraph_kind() -> String:
	return _telegraph_kind


## A new duel may be asked for at all: no duel running, no telegraph, no cooldown.
func blocked() -> bool:
	if _telegraph_kind != "":
		return true
	return _duel_cd > 0.0 or _break_cd > 0.0


func duel_cooldown() -> float:
	return _duel_cd


func break_cooldown() -> float:
	return _break_cd


## Start the 3 s warning. Refuses while anything else owns the fight, so there is
## never more than one AI-initiated duel in the air.
func begin_telegraph(kind: String) -> bool:
	if threshold_for(kind) <= 0.0:
		return false
	if blocked():
		return false
	_telegraph_kind = kind
	_telegraph_t = TELEGRAPH_S
	return true


func clear_telegraph() -> void:
	_telegraph_kind = ""
	_telegraph_t = 0.0


## A duel ended. `broke_off` is the BREAK OFF path: it costs the player more
## distance than a fight that finished, so the next approach takes longer.
func end_duel(broke_off: bool) -> void:
	_duel_cd = maxf(_duel_cd, DUEL_COOLDOWN_S)
	if broke_off:
		_break_cd = maxf(_break_cd, BREAK_COOLDOWN_S)
	_telegraph_kind = ""
	_telegraph_t = 0.0


# ------------------------------------------------------------------ wording


## "Much stronger" in the one currency the player can read: her guns to yours.
func outgunned(their_guns: int, my_guns: int) -> bool:
	return float(their_guns) > float(maxi(my_guns, 1)) * OUTGUN_RATIO


## The same sentence `_open_duel` uses once the screen is up, with RUN instead of
## "BREAK OFF gets you away" — this is the warning that arrives BEFORE the fight.
func outgun_line(their_guns: int, my_guns: int) -> String:
	return OUTGUN_LINE % [their_guns, my_guns]
