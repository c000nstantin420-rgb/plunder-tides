extends RefCounted
## Whale encounters on the sea map — pure, deterministic pod manager.
##
## The world-side half of the whaling loop. scripts/combat/whaling.gd owns one
## animal once a harpoon is in her; this file decides where pods are, when they
## come up and when they leave. Leaf module: RefCounted, no autoloads, no global
## class, no print, no global RNG. Every random number comes from one
## seeded RandomNumberGenerator, so the same seed and the same step sequence
## produce the same pods, the same positions, the same lengths and the same
## events.
##
## Setup opts:
##   seed       int        default 7717
##   ports      Array      port entries; each is a Dictionary with "pos"
##                         (Vector2/Vector3) or a bare Vector2. A pod only
##                         appears while the ship is more than 180 m from
##                         every port.
##   is_water   Callable   func(Vector2) -> bool. A whale is never placed on
##                         land. Without it every point counts as water.
##   renown     float      player renown 0..800; grows the adult length band
##                         from 12 m up to 22 m
##   max_pods   int        hard pod cap, 1..MAX_PODS (default 3)
##
## Per frame from the game shell:
##   var ev: Array = spawner.step(dt, ship_pos, ship_speed_kn, wind_kn, rect)
## Events are {type, id, pod, pos, dist, length, state, dist} with type one of
## surfaced|dive|flee|struck|escaped|dead. Pods themselves are read with
## pods() (the shell diffs by whale id and builds its entities from the entry:
## the first whale of a pod is the adult, every other one is a calf). The
## shell reports the fight's outcome back through struck()/kill()/escape().
##
## Life of a pod:
##   spawn 1 adult; 30 % of pods bring a calf at 60 % of her length, 140 m off
##   cruise 60..180 s -> surface 20..40 s -> dive 6 s -> cruise ...
##   a fast close approach (< 140 m above 5 kn) spooks her off for 20 s
##   a gale (>= 32 kn) puts a surfaced whale down at once
##   a pod left more than 1600 m astern for 120 s escapes
##   kill()/escape() remove the whale; when the last pod goes, the next pod is
##   due in 240..480 s.
##
## Density: at most one pod per 4000 m2 of bound_rect, capped at 3 pods, so a
## 6000 x 6000 m sea area holds three pods and a 100 x 100 m one holds none.

const MIN_PORT_DIST := 180.0
const MIN_SHIP_DIST := 300.0
const MAX_SHIP_DIST := 1600.0
const EDGE_MARGIN := 60.0
const POD_SEPARATION := 500.0
const CANDIDATES := 32
const AREA_PER_POD := 4000.0
const MAX_PODS := 3

const CALF_CHANCE := 0.30
const CALF_SCALE := 0.60
const CALF_OFFSET := 140.0
const LENGTH_MIN := 12.0
const LENGTH_MAX := 22.0
const LENGTH_JITTER := 0.7
const RENOWN_FULL := 800.0

# Surface clock, deliberately the same numbers as scripts/combat/whaling.gd so
# the animal the player meets on the map behaves like the one in the boat.
const SURFACE_EVERY_MIN := 60.0
const SURFACE_EVERY_MAX := 180.0
const SURFACE_DUR_MIN := 20.0
const SURFACE_DUR_MAX := 40.0
const DIVE_DUR := 6.0
const FIRST_SURFACE_MIN := 6.0
const FIRST_SURFACE_MAX := 24.0

const FLEE_TIME := 20.0
const FLEE_MULT := 1.35
const SPOOK_DIST := 140.0
const SPOOK_DEAD_DIST := 60.0
const SPOOK_SPEED_KN := 5.0
# --- wind ---------------------------------------------------------------
## The gale gate is in KNOTS, the unit every other wind number in this file and in the
## shell speaks (the shell hands knots: main._whale_step converts the sea's m/s). It
## used to read 16, which is not a gale — 16 kn is 8.2 m/s, and the wind field's
## ordinary days run 8..12 m/s (15..23 kn), so handed the unit the file documents the
## gate put every surfaced whale straight back down on an ordinary day. 32 kn is
## Beaufort 7 (16.5 m/s), just past the threshold the old 16-m/s reading really meant,
## so the sea behaves as it did while both ends of the hand-off agree.
const WIND_SPOOK_KN := 32.0
const KN_TO_MPS := 0.514444
const LEASH_DIST := 1600.0
const LEASH_TIME := 120.0

const RESPAWN_MIN := 240.0
const RESPAWN_MAX := 480.0
const FILL_MIN := 90.0
const FILL_MAX := 180.0

const CHAPTERS: Array = ["cruise", "surface", "dive"]
const EVENT_TYPES: Array = ["surfaced", "dive", "flee", "struck", "escaped", "dead"]

var _rng := RandomNumberGenerator.new()
var _seed: int = 7717
var _t: float = 0.0
var _renown: float = 0.0
var _max_pods: int = MAX_PODS
var _ports: Array = []           # Array[Vector2]
var _is_water: Callable = Callable()
var _pods: Array = []            # internal pod dicts
var _pending: Array = []         # events queued by the verbs, flushed in step()
var _next_spawn_t: float = 0.0
var _next_whale_id: int = 1
var _next_pod_id: int = 1
var _ship_pos: Vector2 = Vector2.ZERO
var _ship_speed: float = 0.0
var _wind: float = 0.0
var _bound: Rect2 = Rect2()
var _last_spawn: Dictionary = {}
var _spawn_log: Array = []
var _seen_pod: bool = false


func _init(p_seed: int = 7717) -> void:
	setup({"seed": p_seed})


## Resets the whole manager. See the file header for the keys.
func setup(opts: Dictionary = {}) -> void:
	var s: int = int(opts.get("seed", _seed))
	_seed = maxi(s, 1)
	_rng.seed = _seed
	_t = 0.0
	_renown = maxf(float(opts.get("renown", 0.0)), 0.0)
	_max_pods = clampi(int(opts.get("max_pods", MAX_PODS)), 1, MAX_PODS)
	_ports = []
	var raw_ports: Variant = opts.get("ports", [])
	if raw_ports is Array:
		for entry in (raw_ports as Array):
			var p: Vector2 = _port_pos(entry)
			if p != Vector2.INF:
				_ports.append(p)
	_is_water = Callable()
	var water: Variant = opts.get("is_water")
	if water is Callable:
		_is_water = water
	_pods = []
	_pending = []
	_next_spawn_t = 0.0
	_next_whale_id = 1
	_next_pod_id = 1
	_ship_pos = Vector2.ZERO
	_ship_speed = 0.0
	_wind = 0.0
	_bound = Rect2()
	_last_spawn = {}
	_spawn_log = []
	_seen_pod = false


# ---------------------------------------------------------------- main clock

## Advances the sea. ship_speed and wind_speed are knots. Returns the pod
## transitions that happened during this step, oldest first.
func step(dt: float, ship_pos: Vector2, ship_speed: float, wind_speed: float,
		bound_rect: Rect2) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	_ship_pos = _vec(ship_pos)
	_ship_speed = maxf(ship_speed, 0.0)
	_wind = maxf(wind_speed, 0.0)
	_bound = _as_rect(bound_rect)
	if _pending.size() > 0:
		var queued: Array = _pending
		_pending = []
		for e in queued:
			events.append(_finish(e))
	if dt <= 0.0:
		return events
	_t += dt
	_step_whales(dt, events)
	_housekeeping()
	_maybe_spawn()
	return events


## Convenience for tests and for a shell that wants a fixed-step history.
func advance(seconds: float, ship_pos: Vector2, ship_speed: float,
		wind_speed: float, bound_rect: Rect2, dt: float = 0.1) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var left: float = maxf(seconds, 0.0)
	var step_dt: float = maxf(dt, 0.001)
	while left > 0.0001:
		var d: float = minf(step_dt, left)
		events.append_array(step(d, ship_pos, ship_speed, wind_speed, bound_rect))
		left -= d
	return events


# --------------------------------------------------------------------- verbs

## The boat has a harpoon in this whale (id is the whale id from pods()).
## She is fast at the surface and runs; the fight itself lives in whaling.gd.
func struck(id: String) -> Dictionary:
	var w: Dictionary = _find(id)
	if w.is_empty():
		return {"ok": false, "reason": "gone", "id": id}
	# fast to the boat: she is up, and she runs
	w["chapter"] = "surface"
	w["timer"] = maxf(float(w["timer"]), SURFACE_DUR_MIN)
	var just_fled: bool = float(w["flee_t"]) <= 0.0
	if just_fled:
		w["flee_t"] = FLEE_TIME
	_queue("struck", w)
	if just_fled:
		_queue("flee", w)
	return {"ok": true, "reason": "fast", "id": id, "pos": w["pos"],
		"length": w["length"]}


## The whale is dead: she leaves the water and starts the respawn clock when
## she was the last one.
func kill(id: String) -> Dictionary:
	var w: Dictionary = _find(id)
	if w.is_empty():
		return {"ok": false, "reason": "gone", "id": id}
	_queue("dead", w)
	_remove(w)
	return {"ok": true, "reason": "dead", "id": id, "pos": w["pos"],
		"length": w["length"]}


## The whale shook the irons or slipped away.
func escape(id: String) -> Dictionary:
	var w: Dictionary = _find(id)
	if w.is_empty():
		return {"ok": false, "reason": "gone", "id": id}
	_queue("escaped", w)
	_remove(w)
	return {"ok": true, "reason": "escaped", "id": id, "pos": w["pos"],
		"length": w["length"]}


# --------------------------------------------------------------- read side

## Live whales across every pod.
func active_count() -> int:
	var n: int = 0
	for pod in _pods:
		for w in pod["whales"]:
			if not bool(w.get("dead", false)):
				n += 1
	return n


## Live pods. Each entry is a copy: {id, pos, whales, count, calf, threat,
## born, renown}; whales is the same shape as nearest(), the first one is the
## adult and any others are calves.
func pods() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pod in _pods:
		var whales: Array = []
		var threat: float = 0.0
		for w in pod["whales"]:
			if bool(w.get("dead", false)):
				continue
			var pub: Dictionary = _public(w)
			whales.append(pub)
			threat = maxf(threat, float(pub["threat"]))
		if whales.is_empty():
			continue
		out.append({
			"id": String(pod["id"]),
			"pos": whales[0]["pos"],
			"whales": whales,
			"count": whales.size(),
			"calf": bool(pod["calf"]),
			"threat": threat,
			"born": float(pod["born"]),
			"renown": float(pod["renown"])
		})
	return out


## Number of live pods (not whales).
func pod_count() -> int:
	var n: int = 0
	for pod in _pods:
		for w in pod["whales"]:
			if not bool(w.get("dead", false)):
				n += 1
				break
	return n


## Nearest live whale to a point, with `dist` added, or {} when the sea is empty.
func nearest(pos: Vector2) -> Dictionary:
	var at: Vector2 = _vec(pos)
	var best: Dictionary = {}
	var best_d: float = INF
	for pod in _pods:
		for w in pod["whales"]:
			if bool(w.get("dead", false)):
				continue
			var d: float = at.distance_to(w["pos"])
			if d < best_d:
				best_d = d
				best = _public(w)
				best["dist"] = snappedf(d, 0.01)
	if best.is_empty():
		return {}
	return best


## One whale by id, with `dist` added, or {}.
func whale(id: String) -> Dictionary:
	var w: Dictionary = _find(id)
	if w.is_empty():
		return {}
	var pub: Dictionary = _public(w)
	pub["dist"] = snappedf(_ship_pos.distance_to(w["pos"]), 0.01)
	return pub


## Density rule: one pod per 4000 m2 of the bound area, 1..max_pods.
func pod_cap_for(rect: Rect2) -> int:
	var r: Rect2 = _as_rect(rect)
	var area: float = maxf(r.size.x, 0.0) * maxf(r.size.y, 0.0)
	if area <= 0.0:
		return 1
	return clampi(int(floor(area / AREA_PER_POD)), 1, _max_pods)


## Seconds until the next pod may appear (0 when the sea is already due).
func next_spawn_in() -> float:
	return maxf(0.0, _next_spawn_t - _t)


func time() -> float:
	return _t


func seed() -> int:
	return _seed


func renown() -> float:
	return _renown


func set_renown(value: float) -> void:
	_renown = maxf(value, 0.0)


func near_port(pos: Vector2) -> bool:
	var at: Vector2 = _vec(pos)
	for p in _ports:
		if at.distance_to(p) <= MIN_PORT_DIST:
			return true
	return false


## The last pod that was placed: {ok, id, pos, dist, port_dist, t, whales}.
func last_spawn() -> Dictionary:
	return _last_spawn.duplicate(true)


## Every pod ever placed by this instance, oldest first. Handy for tests and
## for a chart that wants to show where the whalers have been.
func spawn_log() -> Array:
	return _spawn_log.duplicate(true)


# ------------------------------------------------------------------ internals

func _port_pos(entry: Variant) -> Vector2:
	if entry is Dictionary:
		var d: Dictionary = entry
		if d.has("pos"):
			return _vec(d["pos"])
		if d.has("x") and d.has("y"):
			return Vector2(float(d["x"]), float(d["y"]))
		return Vector2.INF
	if entry is Vector2 or entry is Vector3 or entry is Dictionary:
		return _vec(entry)
	return Vector2.INF


static func _vec(v: Variant) -> Vector2:
	if v is Vector2:
		return v
	if v is Vector3:
		var v3: Vector3 = v
		return Vector2(v3.x, v3.z)
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("x") and d.has("y"):
			return Vector2(float(d["x"]), float(d["y"]))
	return Vector2.ZERO


static func _as_rect(v: Variant) -> Rect2:
	if v is Rect2:
		return v
	if v is Dictionary:
		var d: Dictionary = v
		if d.has("position") and d.has("size"):
			return Rect2(_vec(d["position"]), _vec(d["size"]))
		if d.has("x") and d.has("y") and d.has("w") and d.has("h"):
			return Rect2(float(d["x"]), float(d["y"]), float(d["w"]), float(d["h"]))
	return Rect2()


func _water_at(p: Vector2) -> bool:
	if not _is_water.is_valid():
		return true
	return bool(_is_water.call(p))


func _step_whales(dt: float, events: Array[Dictionary]) -> void:
	for pod in _pods:
		for w in pod["whales"]:
			_step_whale(w, dt, events)
	for pod in _pods:
		_step_leash(pod, dt)


func _step_whale(w: Dictionary, dt: float, events: Array[Dictionary]) -> void:
	var fleeing: bool = float(w["flee_t"]) > 0.0
	if fleeing:
		w["flee_t"] = maxf(0.0, float(w["flee_t"]) - dt)
		if float(w["flee_t"]) <= 0.0:
			fleeing = false
	w["timer"] = float(w["timer"]) - dt
	if float(w["timer"]) <= 0.0:
		match String(w["chapter"]):
			"cruise":
				_enter_surface(w, events)
			"surface":
				_enter_dive(w, events)
			"dive":
				_leave_dive(w)
	# A gale puts a surfaced animal down; she does not feed in a storm.
	if _wind >= WIND_SPOOK_KN and String(w["chapter"]) == "surface":
		_enter_dive(w, events)
	# Movement: knots over ground, heading in radians.
	var dir: Vector2 = Vector2.from_angle(float(w["heading"]))
	if fleeing:
		var away: Vector2 = w["pos"] - _ship_pos
		if away.length() > 0.001:
			dir = away.normalized()
	w["pos"] = w["pos"] + dir * _speed_kn(w, fleeing) * KN_TO_MPS * dt
	_clamp_inside(w)
	# A ship bearing down on her at speed spooks the pod off.
	var dist: float = _ship_pos.distance_to(w["pos"])
	if not fleeing and dist < SPOOK_DIST \
			and (_ship_speed > SPOOK_SPEED_KN or dist < SPOOK_DEAD_DIST):
		_flee(w, events)


func _step_leash(pod: Dictionary, dt: float) -> void:
	var whales: Array = pod["whales"]
	if whales.is_empty():
		return
	var d: float = _ship_pos.distance_to(whales[0]["pos"])
	if d > LEASH_DIST:
		pod["leash"] = float(pod["leash"]) + dt
	else:
		pod["leash"] = 0.0
	if float(pod["leash"]) < LEASH_TIME:
		return
	for w in whales.duplicate():
		_queue("escaped", w)
	whales.clear()


func _speed_kn(w: Dictionary, fleeing: bool) -> float:
	var base: float = float(w["speed_kn"])
	match String(w["chapter"]):
		"surface":
			base = maxf(base * 0.25, 0.3)
		"dive":
			base = base * 1.15
	if fleeing:
		base *= FLEE_MULT
	return base


func _clamp_inside(w: Dictionary) -> void:
	if _bound.size.x < 1.0 or _bound.size.y < 1.0:
		return
	var inset: float = minf(EDGE_MARGIN, minf(_bound.size.x, _bound.size.y) * 0.25)
	var lo: Vector2 = _bound.position + Vector2(inset, inset)
	var hi: Vector2 = _bound.end - Vector2(inset, inset)
	var p: Vector2 = w["pos"]
	var hit: bool = false
	if p.x < lo.x:
		p.x = lo.x
		hit = true
	elif p.x > hi.x:
		p.x = hi.x
		hit = true
	if p.y < lo.y:
		p.y = lo.y
		hit = true
	elif p.y > hi.y:
		p.y = hi.y
		hit = true
	w["pos"] = p
	if hit:
		# Turn back into the water and keep her inside the area.
		w["heading"] = (_bound.get_center() - p).angle() + _rng.randf_range(-0.4, 0.4)


func _enter_surface(w: Dictionary, events: Array[Dictionary]) -> void:
	w["chapter"] = "surface"
	w["timer"] = _rng.randf_range(SURFACE_DUR_MIN, SURFACE_DUR_MAX)
	_emit(events, "surfaced", w)


func _enter_dive(w: Dictionary, events: Array[Dictionary]) -> void:
	w["chapter"] = "dive"
	w["timer"] = DIVE_DUR
	_emit(events, "dive", w)


func _leave_dive(w: Dictionary) -> void:
	w["chapter"] = "cruise"
	w["timer"] = _rng.randf_range(SURFACE_EVERY_MIN, SURFACE_EVERY_MAX)
	w["heading"] = _rng.randf_range(0.0, TAU)


func _flee(w: Dictionary, events: Array[Dictionary]) -> void:
	if float(w["flee_t"]) > 0.0:
		return
	w["flee_t"] = FLEE_TIME
	_emit(events, "flee", w)


# ---------------------------------------------------------------- placement

func _maybe_spawn() -> void:
	if _t < _next_spawn_t:
		return
	if _bound.size.x < 1.0 or _bound.size.y < 1.0:
		return
	if _pods.size() >= pod_cap_for(_bound):
		return
	if near_port(_ship_pos):
		return
	if not _bound.has_point(_ship_pos):
		return
	for i in range(CANDIDATES):
		var pos: Vector2 = _candidate()
		if not _spot_clear(pos):
			continue
		var pod: Dictionary = _make_pod(pos)
		if pod.is_empty():
			continue
		_pods.append(pod)
		_seen_pod = true
		_next_spawn_t = _t + _rng.randf_range(FILL_MIN, FILL_MAX)
		return
	# Nothing suited this pass: try again shortly, never teleport a whale in.
	_next_spawn_t = _t + 3.0


func _candidate() -> Vector2:
	var inset: float = minf(EDGE_MARGIN, minf(_bound.size.x, _bound.size.y) * 0.2)
	var lo: Vector2 = _bound.position + Vector2(inset, inset)
	var hi: Vector2 = _bound.end - Vector2(inset, inset)
	# First sample inside the 300..1600 m band wins, so pods show up at every
	# comfortable distance instead of always on the far rim of the rect.
	for i in range(8):
		var p := Vector2(_rng.randf_range(lo.x, hi.x), _rng.randf_range(lo.y, hi.y))
		var d: float = p.distance_to(_ship_pos)
		if d < MIN_SHIP_DIST or d > MAX_SHIP_DIST:
			continue
		return p
	# No sample inside the band: walk a ring around the ship and clamp to the rect.
	var a: float = _rng.randf_range(0.0, TAU)
	var p2 := _ship_pos + Vector2.from_angle(a) * (MIN_SHIP_DIST + 60.0)
	p2.x = clampf(p2.x, lo.x, hi.x)
	p2.y = clampf(p2.y, lo.y, hi.y)
	return p2


func _spot_clear(pos: Vector2) -> bool:
	var area: Rect2 = _bound.grow(-EDGE_MARGIN)
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		return false
	if not area.has_point(pos):
		return false
	var d_ship: float = pos.distance_to(_ship_pos)
	if d_ship < MIN_SHIP_DIST or d_ship > MAX_SHIP_DIST:
		return false
	if near_port(pos):
		return false
	if not _water_at(pos):
		return false
	for pod in _pods:
		var whales: Array = pod["whales"]
		if whales.is_empty():
			continue
		if pos.distance_to(whales[0]["pos"]) < POD_SEPARATION:
			return false
	return true


func _make_pod(pos: Vector2) -> Dictionary:
	var pod_id: String = "pod_%d" % _next_pod_id
	var adult: Dictionary = _new_whale(pos, _roll_length(), false, 1.0, pod_id)
	var whales: Array = [adult]
	var calf: bool = false
	if _rng.randf() < CALF_CHANCE:
		var cow: Dictionary = _find_calf_pos(adult)
		if cow.is_empty():
			return {}
		whales.append(cow)
		calf = true
	_next_pod_id += 1
	var pod: Dictionary = {
		"id": pod_id,
		"whales": whales,
		"born": _t,
		"calf": calf,
		"leash": 0.0,
		"renown": _renown
	}
	var port_dist: float = INF
	for p in _ports:
		port_dist = minf(port_dist, pos.distance_to(p))
	var rec: Dictionary = {
		"ok": true,
		"id": pod_id,
		"pos": pos,
		"dist": snappedf(pos.distance_to(_ship_pos), 0.01),
		"port_dist": -1.0 if port_dist == INF else snappedf(port_dist, 0.01),
		"t": snappedf(_t, 0.001),
		"whales": whales.size()
	}
	_last_spawn = rec.duplicate(true)
	_spawn_log.append(rec)
	return pod


func _find_calf_pos(adult: Dictionary) -> Dictionary:
	var from_ship: Vector2 = adult["pos"] - _ship_pos
	var base: float = 0.0
	if from_ship.length() > 0.001:
		base = from_ship.angle()
	var tries: Array = []
	for i in range(8):
		tries.append(base + _rng.randf_range(-0.9, 0.9))
	tries.append(_rng.randf_range(0.0, TAU))
	for a in tries:
		var p: Vector2 = adult["pos"] + Vector2.from_angle(float(a)) * CALF_OFFSET
		var area: Rect2 = _bound.grow(-EDGE_MARGIN)
		if not area.has_point(p):
			continue
		if p.distance_to(_ship_pos) < MIN_SHIP_DIST:
			continue
		if near_port(p):
			continue
		if not _water_at(p):
			continue
		return _new_whale(p, float(adult["length"]) * CALF_SCALE, true,
			CALF_SCALE, String(adult["pod"]))
	return {}


func _roll_length() -> float:
	var t: float = clampf(_renown / RENOWN_FULL, 0.0, 1.0)
	var base: float = lerpf(LENGTH_MIN, LENGTH_MAX, t)
	return clampf(base + _rng.randf_range(-LENGTH_JITTER, LENGTH_JITTER),
		LENGTH_MIN, LENGTH_MAX)


func _new_whale(pos: Vector2, length_m: float, calf: bool, scale: float,
		pod_id: String) -> Dictionary:
	var w: Dictionary = {
		"id": "whale_%d" % _next_whale_id,
		"pod": pod_id,
		"pos": pos,
		"length": snappedf(length_m, 0.001),
		"scale": scale,
		"calf": calf,
		"chapter": "cruise",
		"timer": _rng.randf_range(FIRST_SURFACE_MIN, FIRST_SURFACE_MAX),
		"flee_t": 0.0,
		"heading": _rng.randf_range(0.0, TAU),
		"speed_kn": _rng.randf_range(1.1, 2.6),
		"born": _t,
		"dead": false
	}
	_next_whale_id += 1
	return w


func _find(id: String) -> Dictionary:
	for pod in _pods:
		for w in pod["whales"]:
			if bool(w.get("dead", false)):
				continue
			if String(w["id"]) == id:
				return w
	return {}


func _remove(w: Dictionary) -> void:
	w["dead"] = true
	for pod in _pods:
		var whales: Array = pod["whales"]
		var idx: int = whales.find(w)
		if idx >= 0:
			whales.remove_at(idx)
			break
	_housekeeping()


## Drops empty pods and starts the 240..480 s respawn window when the last pod
## went away (not while the sea has simply never held one).
func _housekeeping() -> void:
	var kept: Array = []
	for pod in _pods:
		if not pod["whales"].is_empty():
			kept.append(pod)
	_pods = kept
	if _seen_pod and _pods.is_empty():
		_seen_pod = false
		if _next_spawn_t < _t + RESPAWN_MIN:
			_next_spawn_t = _t + _rng.randf_range(RESPAWN_MIN, RESPAWN_MAX)


# ------------------------------------------------------------------- events

func _queue(kind: String, w: Dictionary) -> void:
	_pending.append({
		"type": kind,
		"id": String(w["id"]),
		"pod": String(w["pod"]),
		"pos": w["pos"],
		"length": float(w["length"]),
		"state": _state_of(w),
		"chapter": String(w["chapter"]),
		"t": snappedf(_t, 0.001),
		"dist": 0.0
	})


func _emit(events: Array[Dictionary], kind: String, w: Dictionary) -> void:
	var e: Dictionary = {
		"type": kind,
		"id": String(w["id"]),
		"pod": String(w["pod"]),
		"pos": w["pos"],
		"length": float(w["length"]),
		"state": _state_of(w),
		"chapter": String(w["chapter"]),
		"t": snappedf(_t, 0.001),
		"dist": snappedf(_ship_pos.distance_to(w["pos"]), 0.01)
	}
	events.append(e)


func _finish(e: Dictionary) -> Dictionary:
	var out: Dictionary = e.duplicate(true)
	out["dist"] = snappedf(_ship_pos.distance_to(out["pos"]), 0.01)
	return out


func _state_of(w: Dictionary) -> String:
	if float(w["flee_t"]) > 0.0:
		return "flee"
	return String(w["chapter"])


# ------------------------------------------------------------------ copies

func _public(w: Dictionary) -> Dictionary:
	return {
		"id": String(w["id"]),
		"pod": String(w["pod"]),
		"pos": w["pos"],
		"length": float(w["length"]),
		"scale": float(w["scale"]),
		"calf": bool(w["calf"]),
		"state": _state_of(w),
		"chapter": String(w["chapter"]),
		"threat": _threat(w),
		"speed_kn": float(w["speed_kn"]),
		"heading": float(w["heading"]),
		"age": snappedf(_t - float(w["born"]), 0.01)
	}


func _threat(w: Dictionary) -> float:
	var dist: float = _ship_pos.distance_to(w["pos"])
	var prox: float = clampf(1.0 - (dist - 40.0) / 560.0, 0.0, 1.0)
	var base: float = 0.35
	match String(w["chapter"]):
		"surface":
			base = 1.0
		"dive":
			base = 0.25
		"cruise":
			base = 0.35
	if float(w["flee_t"]) > 0.0:
		base = maxf(base, 0.8)
	if bool(w["calf"]):
		base *= 0.6
	return snappedf(clampf(prox * base, 0.0, 1.0), 0.01)
