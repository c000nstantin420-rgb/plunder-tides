extends RefCounted
## Tutorial mission: eight steps from anchor to first blood.
## Pure leaf module: no autoloads, no global class, no prints, no nodes, no rng.
##
## Steps advance only when their check(ctx) passes against live game state. Nothing here
## reads a clock or a tap: poll(ctx) is the only way forward and it moves the mission
## only while the current step's check returns true.
##
## ctx keys (flat, all optional, every one read from the live game each poll):
##   throttle        float 0..1   sail open (ship.sail_open)
##   speed_kn        float        speed through the water
##   course_on       bool         helm lashed / AUTO held
##   helm_err_deg    float        angle between heading and the set course (0..180)
##   point_of_sail   String       wind.point_of_sail(): in_irons / close_hauled /
##                                beam_reach / broad_reach / running
##   chart_open      bool         chart overlay is up
##   course_port     String       id or name of the port the course is plotted on ("" none)
##   crew_open       bool         crew / provisions screen is up
##   rations, water  float        stores on the ship
##   crew_living     int          living hands aboard
##   enemy_id        String       nearest living enemy ("" none)
##   enemy_dist_m    float        metres to that enemy (-1 when none)
##   engaged         bool         duel open, battle screen up, or a boarding under way
##   shots_fired     int          broadsides fired so far (sea guns + duel broadsides)
##   boarding        bool         grappling / boarding STARTED (not a win)
##   boarding_won    bool         a boarding party took her deck (latched by the game)
##   prize_taken     bool         enemy captured or plundered
##   struck           bool        enemy struck her colours in a duel
##   dt              float        seconds since the previous poll (the only clock, capped 1 s)
##
## Extra observations that one instant of state cannot carry are latched here from ctx by
## poll(): the wind step accumulates seconds sailed on a fast point of sail, the chart
## step remembers the chart was opened, the provisions step remembers the crew screen was
## opened, and the broadside step counts shots fired after the engage step first passed.
##
## Step 6 and step 8 both demand something the player DID, not a flag that is already
## true: step 6 needs a fight that was actually joined (a grapple, a won boarding, a
## prize or a strike) inside 400 m, and step 8 needs the boarding to be FINISHED — a
## live deck fight or a repulsed board never passes it.
##
## Rewards are emitted exactly once per step in poll()["rewards"] as {id, reward}; apply
## them to the player with apply_reward(player, reward). state() publishes
## step / total / text / target (plus id, title, reward, done) for the tutorial screen.

const TOTAL := 8

const MIN_THROTTLE := 0.6
const MIN_SPEED_KN := 2.0
const WIND_SPEED_KN := 2.5
const HOLD_S := 3.0
const HELM_MAX_ERR_DEG := 20.0
const PROV_RATIONS := 4.0
const PROV_WATER := 4.0
const PROV_CREW := 3
const ENGAGE_RANGE_M := 400.0
const DT_CAP := 1.0
const FAST_POINTS := ["beam_reach", "broad_reach", "running"]
const REWARD_KEYS := ["gold", "rations", "water", "renown"]

const STEPS: Array = [
	{
		"id": "throttle",
		"title": "Set the sail",
		"text": "Your ship begins with her sails furled. Push the throttle forward to open the canvas, and she gathers way; more sail means more speed.",
		"target": "Throttle 60%+ and 2.0 kn",
		"reward": {"gold": 10},
	},
	{
		"id": "helm_course",
		"title": "Lash the helm",
		"text": "Press AUTO-HELM to lash the wheel, then trim the course with -1, +1 or SET. On AUTO the helm holds her within 20 degrees while you watch the sea.",
		"target": "AUTO helm, course held within 20°",
		"reward": {"gold": 15},
	},
	{
		"id": "wind_rose",
		"title": "Read the wind",
		"text": "The helm compass shows where the wind comes from and your point of sail. Wind abeam or astern fills the sails; pointing into it leaves you in irons.",
		"target": "Beam reach for 3 s at 2.5 kn",
		"reward": {"rations": 2},
	},
	{
		"id": "chart_course",
		"title": "Chart a course to port",
		"text": "Open the chart and plot a course to a port. Once set, the helm steers for the harbour on her own and tacks when the wind is against you.",
		"target": "Open the chart, set a port course",
		"reward": {"gold": 20},
	},
	{
		"id": "provisions",
		"title": "Count your stores",
		"text": "The crew screen lists every hand aboard and how long the stores last. Look it over: a crew without rations or water turns mutinous before any enemy does.",
		"target": "Check crew, rations, water, hands",
		"reward": {"rations": 4, "water": 4},
	},
	{
		"id": "engage",
		"title": "Close and engage",
		"text": "She is limping, so you are the faster hull: AUTO-HELM off, full canvas, run her down. Inside 400 m BOARD reads ENGAGE — press it and the fight moves to the side view.",
		"target": "AUTO-HELM off · close to 400 m",
		"reward": {"gold": 25},
	},
	{
		"id": "broadside",
		"title": "Fire a broadside",
		"text": "One screen, one fight: FIRE looses the broadside, CHAIN bites her sails, GRAPE clears her deck. If that action is already settled, take her and engage the next sail.",
		"target": "Fire a broadside after engaging",
		"reward": {"renown": 10},
	},
	{
		"id": "prize",
		"title": "Grapple and board",
		"text": "Alongside her the button reads GRAPPLE and the decks lock: win the deck fight — a repulsed board takes nothing. Beat her with guns and TAKE the prize.",
		"target": "Win the deck fight or take her",
		"reward": {"gold": 50, "renown": 20},
	},
]

var _index: int = 0
var _granted: Dictionary = {}   # step id -> true, so a reward can never be emitted twice
var _reward_log: Array = []     # [{id, reward}] in the order the steps were completed
var _hold_t: float = 0.0        # seconds held on a fast point of sail (wind step)
var _chart_seen: bool = false   # chart was opened at least once (chart step)
var _crew_seen: bool = false    # crew / provisions screen was opened at least once
var _shot_base: int = 0         # shots_fired when the engage step passed (broadside step)

# ------------------------------------------------------------------------- definition

func total() -> int:
	return STEPS.size()


## Deep copy of the eight step definitions (safe for callers to edit).
func steps() -> Array:
	return STEPS.duplicate(true)


func step_ids() -> Array:
	var out: Array = []
	for s in STEPS:
		out.append(String(s["id"]))
	return out


# ------------------------------------------------------------------------- progress

func index() -> int:
	return _index


func done() -> bool:
	return _index >= STEPS.size()


## Definition of the current step, {} once the mission is complete.
func current() -> Dictionary:
	if done():
		return {}
	return STEPS[_index].duplicate(true)


## What the tutorial screen draws. Keys: step (1-based, clamped to total when done),
## index (0-based), total, id, title, text, target, reward, done, rewards_claimed,
## reward_total.
func state() -> Dictionary:
	var out: Dictionary = {}
	if done():
		out = {
			"step": STEPS.size(),
			"index": _index,
			"total": STEPS.size(),
			"id": "complete",
			"title": "Tutorial complete",
			"text": "All eight steps are done. The sea is yours: hunt, trade, and keep your crew fed.",
			"target": "Mission complete",
			"reward": {},
			"done": true,
		}
	else:
		var cur: Dictionary = STEPS[_index]
		var rw: Dictionary = {}
		var raw_rw = cur.get("reward", {})
		if typeof(raw_rw) == TYPE_DICTIONARY:
			rw = (raw_rw as Dictionary).duplicate(true)
		out = {
			"step": _index + 1,
			"index": _index,
			"total": STEPS.size(),
			"id": String(cur["id"]),
			"title": String(cur["title"]),
			"text": String(cur["text"]),
			"target": String(cur["target"]),
			"reward": rw,
			"done": false,
		}
	out["rewards_claimed"] = _reward_log.duplicate(true)
	out["reward_total"] = reward_total()
	return out


## Sum of every reward emitted so far, per key (ints).
func reward_total() -> Dictionary:
	var tot: Dictionary = {}
	for ev in _reward_log:
		var rw = ev.get("reward", {})
		if typeof(rw) != TYPE_DICTIONARY:
			continue
		for k in rw.keys():
			var key: String = String(k)
			if not REWARD_KEYS.has(key):
				continue
			tot[key] = int(tot.get(key, 0)) + int(round(_num(rw[k], 0.0)))
	return tot


## The rewards emitted so far, one entry per completed step: [{id, reward}].
func rewards_claimed() -> Array:
	return _reward_log.duplicate(true)


# ------------------------------------------------------------------------- checks

## check(ctx) for the current step. Always false once the mission is complete.
func check(ctx: Dictionary) -> bool:
	if done():
		return false
	return check_step(String(STEPS[_index]["id"]), ctx)


## check(ctx) for any step id, against live state (plus latches gathered by poll()).
func check_step(id: String, ctx: Dictionary) -> bool:
	match id:
		"throttle":
			return _float(ctx, "throttle", 0.0) >= MIN_THROTTLE \
				and _float(ctx, "speed_kn", 0.0) >= MIN_SPEED_KN
		"helm_course":
			return _bool(ctx, "course_on", false) \
				and _float(ctx, "helm_err_deg", 180.0) <= HELM_MAX_ERR_DEG
		"wind_rose":
			return FAST_POINTS.has(_str(ctx, "point_of_sail", "")) \
				and _float(ctx, "speed_kn", 0.0) >= WIND_SPEED_KN \
				and _hold_t >= HOLD_S
		"chart_course":
			return _chart_seen and _str(ctx, "course_port", "") != ""
		"provisions":
			return _crew_seen \
				and _float(ctx, "rations", 0.0) >= PROV_RATIONS \
				and _float(ctx, "water", 0.0) >= PROV_WATER \
				and _int(ctx, "crew_living", 0) >= PROV_CREW
		"engage":
			var dist: float = _float(ctx, "enemy_dist_m", -1.0)
			# A live duel or a grapple that just started is not an engagement: the step
			# wants a fight that was joined and went somewhere. A grapple under way, a won
			# boarding, a prize or a strike all prove it; `engaged` alone does not.
			return _str(ctx, "enemy_id", "") != "" \
				and dist >= 0.0 and dist < ENGAGE_RANGE_M \
				and (_bool(ctx, "boarding", false) \
					or _bool(ctx, "boarding_won", false) \
					or _bool(ctx, "prize_taken", false) \
					or _bool(ctx, "struck", false))
		"broadside":
			return _int(ctx, "shots_fired", 0) > _shot_base
		"prize":
			# The deck fight has to be FINISHED. `boarding` (grappling in progress) and a
			# repulsed board must never pass this: only a win, a prize or a strike does.
			return _bool(ctx, "prize_taken", false) \
				or _bool(ctx, "struck", false) \
				or _bool(ctx, "boarding_won", false)
	return false


## 0..1 progress towards the current step's target, read from the same ctx as check().
## The screen draws this as a bar; poll() never uses it to advance.
func meter(ctx: Dictionary) -> float:
	if done():
		return 1.0
	if typeof(ctx) != TYPE_DICTIONARY:
		return 0.0
	var m: float = 0.0
	match String(STEPS[_index]["id"]):
		"throttle":
			m = minf(_float(ctx, "throttle", 0.0) / MIN_THROTTLE,
				_float(ctx, "speed_kn", 0.0) / MIN_SPEED_KN)
		"helm_course":
			if _bool(ctx, "course_on", false):
				m = 1.0 - _float(ctx, "helm_err_deg", 180.0) / 180.0
		"wind_rose":
			if FAST_POINTS.has(_str(ctx, "point_of_sail", "")) \
					and _float(ctx, "speed_kn", 0.0) >= WIND_SPEED_KN:
				m = _hold_t / HOLD_S
		"chart_course":
			if _chart_seen:
				m += 0.5
			if _str(ctx, "course_port", "") != "":
				m += 0.5
		"provisions":
			if _crew_seen:
				m += 0.25
			m += 0.25 * clampf(_float(ctx, "rations", 0.0) / PROV_RATIONS, 0.0, 1.0)
			m += 0.25 * clampf(_float(ctx, "water", 0.0) / PROV_WATER, 0.0, 1.0)
			m += 0.25 * clampf(float(_int(ctx, "crew_living", 0)) / float(PROV_CREW), 0.0, 1.0)
		"engage":
			var dist: float = _float(ctx, "enemy_dist_m", -1.0)
			if _str(ctx, "enemy_id", "") != "" and dist >= 0.0:
				if dist < ENGAGE_RANGE_M:
					m = 1.0 if check(ctx) else 0.8
				else:
					m = 0.8 * clampf(1.0 - (dist - ENGAGE_RANGE_M) / ENGAGE_RANGE_M, 0.0, 1.0)
		"broadside":
			m = clampf(float(_int(ctx, "shots_fired", 0) - _shot_base), 0.0, 1.0)
		"prize":
			# A grapple under way is progress, not a pass: the bar stops at 0.6 until the
			# deck fight is decided, so the card never reads "done" on a live boarding.
			if check(ctx):
				m = 1.0
			elif _bool(ctx, "boarding", false):
				m = 0.6
	return clampf(m, 0.0, 1.0)


# ------------------------------------------------------------------------- advance

## Feed the live state in. Latches the observations, then completes the current step for
## as long as its check passes (and never otherwise). Returns
## {"advanced": [ids], "rewards": [{id, reward}], "done": bool, "step": int, "state": {}}.
## Each step's reward appears in "rewards" exactly once over the lifetime of the object.
func poll(ctx: Dictionary) -> Dictionary:
	var advanced: Array = []
	var events: Array = []
	_observe(ctx)
	var guard: int = 0
	while not done() and guard <= STEPS.size():
		guard += 1
		var cur: Dictionary = STEPS[_index]
		var id: String = String(cur["id"])
		if not check_step(id, ctx):
			break
		# The broadside step counts shots fired from the moment the player engaged.
		if id == "engage":
			_shot_base = _int(ctx, "shots_fired", 0)
		_index += 1
		advanced.append(id)
		_hold_t = 0.0
		if not _granted.has(id):
			_granted[id] = true
			var rw: Dictionary = {}
			var raw_grant = cur.get("reward", {})
			if typeof(raw_grant) == TYPE_DICTIONARY:
				rw = (raw_grant as Dictionary).duplicate(true)
			var ev: Dictionary = {"id": id, "reward": rw}
			_reward_log.append(ev)
			events.append(ev)
	var st: Dictionary = state()
	return {
		"advanced": advanced,
		"rewards": events,
		"done": done(),
		"step": int(st.get("step", STEPS.size())),
		"state": st,
	}


## Back to step 1 with a clean timer, latches and reward log (replay from settings).
func reset() -> void:
	_index = 0
	_granted.clear()
	_reward_log.clear()
	_hold_t = 0.0
	_chart_seen = false
	_crew_seen = false
	_shot_base = 0


# ------------------------------------------------------------------------- rewards

## Add a reward dict to a plain player dictionary. Only gold / rations / water / renown
## are read; missing or non-numeric values are ignored. Never mutates the reward dict.
## Returns the amounts actually applied.
static func apply_reward(player: Dictionary, reward: Dictionary) -> Dictionary:
	var applied: Dictionary = {}
	if typeof(player) != TYPE_DICTIONARY or typeof(reward) != TYPE_DICTIONARY:
		return applied
	for k in reward.keys():
		var key: String = String(k)
		if not REWARD_KEYS.has(key):
			continue
		var add: float = _num(reward[k], 0.0)
		if add == 0.0:
			continue
		if key == "renown":
			player[key] = int(round(_num(player.get(key, 0), 0.0))) + int(round(add))
		else:
			player[key] = _num(player.get(key, 0), 0.0) + add
		applied[key] = add
	return applied


# ------------------------------------------------------------------------- internals

## Latches the observations the current step cannot read from a single instant.
func _observe(ctx: Dictionary) -> void:
	if done():
		return
	match String(STEPS[_index]["id"]):
		"wind_rose":
			var fast: bool = FAST_POINTS.has(_str(ctx, "point_of_sail", "")) \
				and _float(ctx, "speed_kn", 0.0) >= WIND_SPEED_KN
			if fast:
				# A frame hitch must not buy the whole hold: at most DT_CAP per poll.
				var dt: float = clampf(_float(ctx, "dt", 0.0), 0.0, DT_CAP)
				_hold_t = minf(HOLD_S, _hold_t + dt)
			else:
				_hold_t = 0.0
		"chart_course":
			if _bool(ctx, "chart_open", false):
				_chart_seen = true
		"provisions":
			if _bool(ctx, "crew_open", false):
				_crew_seen = true


static func _num(v, fallback: float) -> float:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return fallback
	var f: float = float(v)
	if not is_finite(f):
		return fallback
	return f


func _float(ctx: Dictionary, key: String, fallback: float) -> float:
	return _num(ctx.get(key, fallback), fallback)


func _int(ctx: Dictionary, key: String, fallback: int) -> int:
	return int(round(_float(ctx, key, float(fallback))))


func _str(ctx: Dictionary, key: String, fallback: String) -> String:
	var v = ctx.get(key, fallback)
	if typeof(v) == TYPE_STRING or typeof(v) == TYPE_STRING_NAME:
		return String(v)
	return fallback


func _bool(ctx: Dictionary, key: String, fallback: bool) -> bool:
	var v = ctx.get(key, fallback)
	if typeof(v) == TYPE_BOOL:
		return bool(v)
	return fallback
