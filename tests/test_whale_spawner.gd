extends SceneTree
## Headless tests for scripts/world/whale_spawner.gd — the world-side whale pod
## manager — plus the whaling data it leans on (goods ids and tryworks).
##
## Every number here is measured by running the module, never by reading a
## constant back. Run:
##   godot --headless --path . --script tests/test_whale_spawner.gd

const Spawner = preload("res://scripts/world/whale_spawner.gd")
const Whaling = preload("res://scripts/combat/whaling.gd")
const GoodsDef = preload("res://scripts/data/goods.gd")
const UpgradesDef = preload("res://scripts/data/upgrades.gd")

const DT: float = 0.1
const RECT: Rect2 = Rect2(-1500.0, -1500.0, 3000.0, 3000.0)
const TINY: Rect2 = Rect2(-100.0, -100.0, 200.0, 200.0)
const OLD_GOODS: Array = [
	"grain", "fish", "salt", "sugar", "coffee", "tobacco", "rum", "timber",
	"hemp", "tar", "iron", "cotton", "indigo", "medicine", "silk", "spice",
	"porcelain", "gunpowder", "ivory", "wine", "silverwork", "pearls"
]
const WHALE_GOODS: Array = ["keel_oil", "baleen", "whale_bone", "whale_meat"]

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


func is_int(v: Variant) -> bool:
	return typeof(v) == TYPE_INT


func is_num(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


# ------------------------------------------------------------------ fixtures

func spawner(seed_v: int, opts: Dictionary = {}) -> Object:
	var sp = Spawner.new(seed_v)
	var o: Dictionary = {
		"seed": seed_v,
		"ports": [{"id": "far", "pos": Vector2(9000.0, 9000.0)}],
		"is_water": func(_p: Vector2) -> bool: return true,
		"renown": 0.0
	}
	for k in opts.keys():
		o[k] = opts[k]
	sp.setup(o)
	return sp


func tick(sp, seconds: float, pos: Vector2 = Vector2.ZERO, speed: float = 4.0,
		wind: float = 10.0, rect: Rect2 = RECT, dt: float = DT) -> Array:
	var ev: Array = []
	var left: float = maxf(seconds, 0.0)
	while left > 0.0001:
		var d: float = minf(dt, left)
		ev.append_array(sp.step(d, pos, speed, wind, rect))
		left -= d
	return ev


func pod_spawner(seed_v: int, opts: Dictionary = {}) -> Object:
	var sp = spawner(seed_v, opts)
	var left: float = 60.0
	while left > 0.0 and sp.pod_count() == 0:
		sp.step(DT, Vector2.ZERO, 4.0, 10.0, RECT)
		left -= DT
	return sp


func kill_all(sp) -> int:
	var n: int = 0
	for pod in sp.pods():
		for w in pod["whales"]:
			if bool(sp.kill(String(w["id"]))["ok"]):
				n += 1
	return n


func types(ev: Array) -> Array:
	var out: Array = []
	for e in ev:
		out.append(String((e as Dictionary)["type"]))
	return out


func of_type(ev: Array, kind: String) -> Array:
	var out: Array = []
	for e in ev:
		if String((e as Dictionary)["type"]) == kind:
			out.append(e)
	return out


func ev_sig(ev: Array) -> String:
	var parts: Array = []
	for e in ev:
		var d: Dictionary = e
		parts.append("%s:%s:%.2f:%.2f:%.2f" % [d["type"], d["id"], d["t"],
			(d["pos"] as Vector2).x, (d["pos"] as Vector2).y])
	return "|".join(parts)


func pods_sig(sp) -> String:
	var parts: Array = []
	for pod in sp.pods():
		for w in pod["whales"]:
			parts.append("%s:%s:%.3f:%.3f:%.3f:%.2f:%s" % [pod["id"], w["id"],
				w["length"], (w["pos"] as Vector2).x, (w["pos"] as Vector2).y,
				w["threat"], w["chapter"]])
	return "|".join(parts)


func whale_in(sp, id: String) -> Dictionary:
	for pod in sp.pods():
		for w in pod["whales"]:
			if String(w["id"]) == id:
				return w
	return {}


# ---------------------------------------------------------------------- run

func _run() -> void:
	_data()
	_purity()
	_placement()
	_pod_shape()
	_density()
	_distances()
	_behaviour()
	_determinism()
	_respawn()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# --------------------------------------------------------------------- data

func _data() -> void:
	var goods: Dictionary = GoodsDef.new().get_defs()
	var ups: Dictionary = UpgradesDef.new().get_defs()

	# every existing id and field survives
	var missing: Array = []
	for gid in OLD_GOODS:
		if not goods.has(gid):
			missing.append(gid)
	ok(missing.is_empty(), "the 22 existing goods ids are untouched", str(missing))
	ok(int(goods.size()) == OLD_GOODS.size() + WHALE_GOODS.size(),
		"four goods were appended, nothing else changed", "count=%d" % goods.size())

	var names: Dictionary = {}
	var field_errs: Array = []
	for gid in WHALE_GOODS:
		ok(goods.has(gid), "goods: %s exists" % gid)
		if not goods.has(gid):
			continue
		var g: Dictionary = goods[gid]
		ok(String(g.get("id", "")) == gid, "goods: %s key/id match" % gid)
		ok(String(g.get("name", "")) != "", "goods: %s has a name" % gid)
		ok(String(g.get("desc", "")).length() > 20, "goods: %s has a real description" % gid)
		ok(g.has("category"), "goods: %s has a category" % gid)
		ok(in_range(g.get("base_price", 0.0), 4.0, 120.0),
			"goods: %s base_price 4..120" % gid, str(g.get("base_price", -1.0)))
		ok(in_range(g.get("value", 0.0), 0.05, 3.0),
			"goods: %s value 0.05..3" % gid, str(g.get("value", -1.0)))
		ok(g.has("unit_weight") and float(g["unit_weight"]) > 0.0,
			"goods: %s has a unit weight" % gid, str(g.get("unit_weight", 0.0)))
		ok(g.has("unit_volume") and float(g["unit_volume"]) > 0.0,
			"goods: %s has a unit volume" % gid, str(g.get("unit_volume", 0.0)))
		var tags: Variant = g.get("tags", [])
		ok(tags is Array and (tags as Array).has("cargo"),
			"goods: %s carries the cargo tag" % gid, str(tags))
		if names.has(String(g.get("name", ""))):
			field_errs.append(String(g.get("name", "")))
		names[String(g.get("name", ""))] = true
	ok(field_errs.is_empty(), "goods: new names are unique", str(field_errs))
	var cats: Dictionary = {}
	for gid in WHALE_GOODS:
		if goods.has(gid):
			cats[String(goods[gid]["category"])] = true
	ok(cats.size() >= 2, "goods: whale goods spread over more than one category", str(cats.keys()))

	# tryworks upgrades, in the style of the file
	for uid in ["tryworks_1", "tryworks_2"]:
		ok(ups.has(uid), "upgrades: %s exists" % uid)
		if not ups.has(uid):
			continue
		var u: Dictionary = ups[uid]
		ok(String(u.get("id", "")) == uid, "upgrades: %s key/id match" % uid)
		ok(String(u.get("applies", "")) == "ship", "upgrades: %s applies to the ship" % uid)
		ok(int(u.get("cost", 0)) > 0 and int(u.get("cost", 0)) <= 100000,
			"upgrades: %s cost is a positive int" % uid, str(u.get("cost", -1)))
		ok(is_int(u.get("tier_max", null)) and in_range(u.get("tier_max", 0), 0.0, 6.0),
			"upgrades: %s tier_max is an int in 0..6" % uid, str(u.get("tier_max", -1)))
		ok(String(u.get("desc", "")).length() > 10, "upgrades: %s has a description" % uid)
		var eff: Variant = u.get("effect", {})
		ok(eff is Dictionary and not (eff as Dictionary).is_empty(),
			"upgrades: %s has a non-empty effect" % uid)
		var allowed: Array = ["hull", "speed", "turn", "sail", "cargo", "crew_max",
			"cannon_slots", "pump", "leak_resist", "board_bonus", "repair"]
		for key in (eff as Dictionary).keys():
			ok(allowed.has(String(key)), "upgrades: %s effect key %s is a ship stat" % [uid, key])
			ok(float((eff as Dictionary)[key]) != 0.0,
				"upgrades: %s effect %s is non-zero" % [uid, key])
		ok((eff as Dictionary).has("cargo"), "upgrades: %s touches the hold" % uid)

	# whaling reads the ids
	ok(int(Whaling.tryworks_level({"upgrades": ["tryworks_1"]})) == 1,
		"whaling sees tryworks_1 as level 1")
	ok(int(Whaling.tryworks_level({"upgrades": ["tryworks_2"]})) == 2,
		"whaling sees tryworks_2 as level 2")
	ok(int(Whaling.tryworks_level({"upgrades": ["tryworks_1", "tryworks_2"]})) == 2,
		"a double tryworks stays at level 2")
	ok(int(Whaling.tryworks_level({"upgrades": ["tryworks"]})) == 1,
		"the older tryworks id still reads as level 1")

	var y0: Dictionary = Whaling.yield_for(18.0, 0)
	var y1: Dictionary = Whaling.yield_for(18.0, Whaling.tryworks_level({"upgrades": ["tryworks_1"]}))
	var y2: Dictionary = Whaling.yield_for(18.0, Whaling.tryworks_level({"upgrades": ["tryworks_2"]}))
	ok(int(y1["total"]) > int(y0["total"]), "the tryworks renders more than an open fire",
		"%d > %d" % [int(y1["total"]), int(y0["total"])])
	ok(int(y2["total"]) > int(y1["total"]), "the double tryworks renders more again",
		"%d > %d" % [int(y2["total"]), int(y1["total"])])

	var yielded: Array = y0["goods"].keys()
	yielded.sort()
	var want: Array = WHALE_GOODS.duplicate()
	want.sort()
	ok(yielded == want, "whaling yields exactly the four goods that exist", str(yielded))
	for gid in yielded:
		ok(goods.has(String(gid)), "whaling good %s is a real good id" % String(gid))


func in_range(v: Variant, lo: float, hi: float) -> bool:
	if not (v is float or v is int):
		return false
	return float(v) >= lo and float(v) <= hi


# ------------------------------------------------------------------ purity

func _purity() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/world/whale_spawner.gd")
	ok(src.length() > 2000, "the spawner source is readable", "%d bytes" % src.length())
	ok(src.contains("extends RefCounted"), "leaf module extends RefCounted")
	ok(not src.contains("extends Node"), "not a Node")
	ok(not src.contains("class_name"), "no class_name")
	ok(not src.contains("print("), "no print")
	ok(not src.contains("randomize"), "no randomize()")
	ok(not src.contains("randi("), "no global randi()")
	ok(src.count("randf(") == src.count("_rng.randf("),
		"every randf() goes through that RNG",
		"%d vs %d" % [src.count("randf("), src.count("_rng.randf(")])
	ok(not src.contains("Game."), "no Game autoload")
	ok(not src.contains("DB."), "no DB autoload")
	ok(not src.contains("Bus."), "no Bus autoload")
	ok(not src.contains("Save."), "no Save autoload")
	ok(not src.contains("get_node("), "no scene-tree access")
	ok(not src.contains("preload("), "no preloads at all")
	ok(src.count("RandomNumberGenerator.new()") == 1, "exactly one seeded RNG instance")
	ok(src.count("randf_range(") == src.count("_rng.randf_range("),
		"every randf_range goes through that RNG",
		"%d vs %d" % [src.count("randf_range("), src.count("_rng.randf_range(")])
	ok(src.count("randi_range(") == src.count("_rng.randi_range("),
		"every randi_range goes through that RNG")
	ok(not src.contains("await "), "no coroutines")
	ok(not src.contains("OS."), "no OS calls")
	ok(not src.contains("Time."), "no wall clock")


# ---------------------------------------------------------------- placement

func _placement() -> void:
	var empty = spawner(11)
	ok(empty.active_count() == 0 and empty.pod_count() == 0, "a fresh spawner holds no whales")
	ok(empty.pods() == [], "pods() is empty on a fresh sea")
	ok(empty.nearest(Vector2.ZERO) == {}, "nearest() is {} on a fresh sea")
	ok(empty.next_spawn_in() < 5.0, "the first pod is due at once when the sea is clear",
		"%.2f s" % empty.next_spawn_in())

	var sp = pod_spawner(12)
	ok(sp.pod_count() >= 1, "an open sea spawns a pod within 60 s")
	ok(sp.active_count() >= 1, "active_count counts the whale")

	# port gate
	var near_port_sp = spawner(13, {"ports": [{"id": "p", "pos": Vector2(60.0, 0.0)}]})
	tick(near_port_sp, 600.0)
	ok(near_port_sp.pod_count() == 0, "no pod while the ship lies 60 m off a port")
	ok(near_port_sp.spawn_log() == [], "the rejected sea left no spawn record")

	var edge = spawner(14, {"ports": [{"id": "p", "pos": Vector2(180.0, 0.0)}]})
	tick(edge, 120.0)
	ok(edge.pod_count() == 0, "180 m off a port is still inside the exclusion")

	var just_out = spawner(14, {"ports": [{"id": "p", "pos": Vector2(181.0, 0.0)}]})
	tick(just_out, 120.0)
	ok(just_out.pod_count() >= 1, "181 m off a port lets a pod in",
		"pods=%d" % just_out.pod_count())

	# inside the bound rect only
	var inside = true
	for pod in sp.pods():
		for w in pod["whales"]:
			if not RECT.grow(-1.0).has_point(w["pos"]):
				inside = false
	ok(inside, "every whale of the pod is inside the bound rect")
	var outside_rect = Rect2(5000.0, 5000.0, 3000.0, 3000.0)
	var out_sp = spawner(15)
	tick(out_sp, 300.0, Vector2.ZERO, 4.0, 10.0, outside_rect)
	ok(out_sp.pod_count() == 0, "no pod when the ship is outside the bound rect")

	var tiny_sp = spawner(16)
	tick(tiny_sp, 600.0, Vector2.ZERO, 4.0, 10.0, TINY)
	ok(tiny_sp.pod_count() == 0, "a 200 m square is too small for a 300 m stand-off")

	# setup() resets
	sp.setup({"seed": 12, "ports": [{"id": "far", "pos": Vector2(9000.0, 9000.0)}]})
	ok(sp.active_count() == 0 and sp.time() == 0.0, "setup() wipes pods and the clock")


# ----------------------------------------------------------------- pod shape

func _pod_shape() -> void:
	var sp = pod_spawner(21)
	var pod: Dictionary = sp.pods()[0]
	ok(pod.has("id") and pod.has("pos") and pod.has("whales") and pod.has("calf"),
		"a pod carries id, pos, whales and calf")
	ok(int(pod["count"]) == (pod["whales"] as Array).size(), "pod.count matches the whale list")

	var w: Dictionary = pod["whales"][0]
	var want: Array = ["id", "pod", "pos", "length", "scale", "calf", "state",
		"chapter", "threat", "speed_kn", "heading", "age"]
	var missing: Array = []
	for k in want:
		if not w.has(k):
			missing.append(k)
	ok(missing.is_empty(), "a whale entry carries every field main needs", str(missing))
	ok(String(w["state"]) in ["cruise", "surface", "dive", "flee"],
		"whale state is a known state", String(w["state"]))
	ok(String(w["chapter"]) in ["cruise", "surface", "dive"],
		"whale chapter is cruise/surface/dive", String(w["chapter"]))
	ok(float(w["threat"]) >= 0.0 and float(w["threat"]) <= 1.0, "threat is 0..1",
		str(w["threat"]))

	# adult length band
	var lo: float = 99.0
	var hi: float = 0.0
	for i in range(40):
		var s = pod_spawner(200 + i)
		if s.pod_count() == 0:
			continue
		var len_m: float = float(s.pods()[0]["whales"][0]["length"])
		lo = minf(lo, len_m)
		hi = maxf(hi, len_m)
	ok(lo >= 12.0 and hi <= 22.0, "adult lengths stay in the 12..22 m band",
		"%.2f..%.2f" % [lo, hi])

	# calf chance across seeds
	var calves: int = 0
	var singles: int = 0
	var calf_pod: Dictionary = {}
	for i in range(60):
		var s = pod_spawner(300 + i)
		if s.pod_count() == 0:
			continue
		var p: Dictionary = s.pods()[0]
		if bool(p["calf"]):
			calves += 1
			if calf_pod.is_empty():
				calf_pod = p
		else:
			singles += 1
	ok(calves >= 6 and calves <= 32, "calf pods land on about a third of seeds",
		"calves=%d singles=%d" % [calves, singles])
	ok(singles >= 20, "single-whale pods are the common case", "%d" % singles)
	ok(not calf_pod.is_empty(), "at least one seed produced a calf pod")

	if not calf_pod.is_empty():
		var ws: Array = calf_pod["whales"]
		ok(ws.size() == 2, "a calf pod is exactly one adult plus one calf", "%d" % ws.size())
		ok(not bool(ws[0]["calf"]) and bool(ws[1]["calf"]), "the adult is first, the calf second")
		var adult_len: float = float(ws[0]["length"])
		var calf_len: float = float(ws[1]["length"])
		ok(near(calf_len, adult_len * 0.6, 0.01), "the calf is 60 % of her length",
			"%.3f vs %.3f" % [calf_len, adult_len * 0.6])
		ok(near(float(ws[1]["scale"]), 0.6, 0.001), "the calf scale field is 0.60")
		ok(near(float(ws[0]["scale"]), 1.0, 0.001), "the adult scale field is 1.0")
		ok(calf_len < adult_len, "the calf is smaller than the cow")
		ok(near((ws[0]["pos"] as Vector2).distance_to(ws[1]["pos"]), 140.0, 0.05),
			"the calf keeps 140 m off her mother",
			"%.2f" % (ws[0]["pos"] as Vector2).distance_to(ws[1]["pos"]))

	# length grows with renown
	var lens: Array = []
	for r in [0.0, 400.0, 800.0]:
		var total: float = 0.0
		var n: int = 0
		for i in range(20):
			var s = pod_spawner(400 + i, {"renown": r})
			if s.pod_count() == 0:
				continue
			total += float(s.pods()[0]["whales"][0]["length"])
			n += 1
		lens.append(total / maxf(float(n), 1.0))
	ok(float(lens[0]) < float(lens[1]), "length grows from renown 0 to 400",
		"%.2f -> %.2f" % [lens[0], lens[1]])
	ok(float(lens[1]) < float(lens[2]), "length grows from renown 400 to 800",
		"%.2f -> %.2f" % [lens[1], lens[2]])
	ok(float(lens[2]) >= 21.0, "a famous captain meets 21 m whales", "%.2f" % lens[2])
	ok(float(lens[0]) <= 13.0, "an unknown captain meets 12 m whales", "%.2f" % lens[0])


# ------------------------------------------------------------------ density

func _density() -> void:
	var s = spawner(31)
	ok(s.pod_cap_for(Rect2(0.0, 0.0, 4000.0, 4000.0)) == 3,
		"a 16 km2 sea holds the full three pods")
	ok(s.pod_cap_for(Rect2(0.0, 0.0, 2000.0, 2000.0)) == 3,
		"4 km2 still allows three pods")
	ok(s.pod_cap_for(Rect2(0.0, 0.0, 200.0, 50.0)) == 2,
		"10 000 m2 allows two pods", str(s.pod_cap_for(Rect2(0.0, 0.0, 200.0, 50.0))))
	ok(s.pod_cap_for(Rect2(0.0, 0.0, 60.0, 60.0)) == 1,
		"3 600 m2 allows one pod")
	ok(s.pod_cap_for(Rect2(0.0, 0.0, 20.0, 20.0)) == 1,
		"a postage stamp still reads as one pod, never zero")
	ok(s.pod_cap_for(Rect2(0.0, 0.0, 0.0, 0.0)) == 1,
		"an empty rect falls back to one")

	var sp = spawner(32)
	var peak: int = 0
	var t: float = 0.0
	while t < 3000.0:
		sp.step(1.0, Vector2.ZERO, 4.0, 10.0, RECT)
		peak = maxi(peak, sp.pod_count())
		t += 1.0
	ok(peak <= 3, "never a fourth pod on the biggest sea", "peak=%d" % peak)
	ok(peak == 3, "a big sea does fill up to three pods", "peak=%d" % peak)

	var one = spawner(33, {"max_pods": 1})
	var peak1: int = 0
	for i in range(1500):
		one.step(1.0, Vector2.ZERO, 4.0, 10.0, RECT)
		peak1 = maxi(peak1, one.pod_count())
	ok(peak1 <= 1, "max_pods 1 keeps a single pod", "peak=%d" % peak1)

	var two = spawner(34, {"max_pods": 2})
	var peak2: int = 0
	for i in range(1200):
		two.step(1.0, Vector2.ZERO, 4.0, 10.0, RECT)
		peak2 = maxi(peak2, two.pod_count())
	ok(peak2 == 2, "max_pods 2 fills to two and stops", "peak=%d" % peak2)


# ---------------------------------------------------------------- distances

func _distances() -> void:
	# a long run that keeps killing the pod so the sea keeps re-placing one
	var sp = spawner(41)
	for cycle in range(12):
		tick(sp, 500.0, Vector2.ZERO, 4.0, 10.0, RECT, 1.0)
		kill_all(sp)
	var log: Array = sp.spawn_log()
	ok(log.size() >= 10, "a busy sea placed a stack of pods", "%d" % log.size())
	var min_dist: float = INF
	var min_port: float = INF
	var bad_shape: Array = []
	for rec in log:
		var r: Dictionary = rec
		min_dist = minf(min_dist, float(r["dist"]))
		min_port = minf(min_port, float(r["port_dist"]))
		for k in ["id", "pos", "dist", "t", "whales"]:
			if not r.has(k):
				bad_shape.append(k)
	ok(min_dist >= 300.0, "no pod is ever placed closer than 300 m to the ship",
		"%.1f m" % min_dist)
	ok(min_port >= 180.0, "no pod is placed within 180 m of a port", "%.1f m" % min_port)
	ok(bad_shape.is_empty(), "every spawn record has id, pos, dist, t and whale count")

	# pods that are alive at the same time keep their distance
	var live = spawner(44)
	var seen: Dictionary = {}
	var min_sep: float = INF
	for i in range(1400):
		live.step(1.0, Vector2.ZERO, 4.0, 10.0, RECT)
		var pods_now: Array = live.pods()
		for pod in pods_now:
			if seen.has(String(pod["id"])):
				continue
			seen[String(pod["id"])] = true
			for other in pods_now:
				if String(other["id"]) == String(pod["id"]):
					continue
				min_sep = minf(min_sep,
					(pod["pos"] as Vector2).distance_to(other["pos"]))
	ok(min_sep >= 500.0, "two pods afloat never share the same patch of sea",
		"%.1f m" % min_sep)
	ok(seen.size() >= 2, "the separation run saw at least two pods", "%d" % seen.size())

	# land: an island takes the whole x <= 0 half
	var island = func(p: Vector2) -> bool: return p.x > 0.0
	var land_sp = spawner(42, {"is_water": island})
	tick(land_sp, 1500.0)
	var wet: bool = true
	for rec in land_sp.spawn_log():
		var r: Dictionary = rec
		if (r["pos"] as Vector2).x <= 0.0:
			wet = false
	ok(wet, "no whale is ever placed on land")
	ok(land_sp.spawn_log().size() >= 2, "the water half still fills with pods",
		"%d" % land_sp.spawn_log().size())
	for pod in land_sp.pods():
		for w in pod["whales"]:
			ok((w["pos"] as Vector2).x > 0.0, "the live pod sits on water")

	var dry = func(_p: Vector2) -> bool: return false
	var dry_sp = spawner(43, {"is_water": dry})
	tick(dry_sp, 600.0)
	ok(dry_sp.pod_count() == 0, "an all-land sea never spawns a pod")

	# calf offset honors the same rules
	var calf_ok: bool = true
	var found: int = 0
	for i in range(25):
		var s = spawner(500 + i, {"is_water": func(p: Vector2) -> bool: return p.x < 1200.0})
		tick(s, 30.0)
		for pod in s.pods():
			for w in pod["whales"]:
				found += 1
				if (w["pos"] as Vector2).x >= 1200.0:
					calf_ok = false
	ok(calf_ok, "calves are placed on water too")
	ok(found >= 1, "the water-testing sea still produced whales", "%d" % found)


# --------------------------------------------------------------- behaviour

func _behaviour() -> void:
	var sp = pod_spawner(61, {"max_pods": 1})
	var pod_ids: Array = []
	for w in sp.pods()[0]["whales"]:
		pod_ids.append(String(w["id"]))

	# surfaced event shape
	var ev: Array = []
	var t: float = 0.0
	while t < 200.0 and of_type(ev, "surfaced").is_empty():
		ev.append_array(sp.step(0.5, Vector2.ZERO, 4.0, 10.0, RECT))
		t += 0.5
	var surf: Array = of_type(ev, "surfaced")
	ok(not surf.is_empty(), "a cruising whale surfaces within 200 s")
	if not surf.is_empty():
		var e: Dictionary = surf[0]
		var surf_id: String = String(e["id"])
		ok(pod_ids.has(surf_id), "the surfaced event names a whale of that pod",
			"%s in %s" % [surf_id, str(pod_ids)])
		ok(e["pos"] is Vector2, "the event position is a Vector2")
		ok(e.has("dist") and e.has("pod") and e.has("length"),
			"the event carries dist, pod and length")
		var d: float = (e["pos"] as Vector2).distance_to(Vector2.ZERO)
		ok(near(float(e["dist"]), d, 0.05), "dist is the real distance to the ship",
			"%.2f vs %.2f" % [float(e["dist"]), d])
		# keep running until that whale sounds
		var t3: float = 0.0
		while t3 < 60.0:
			ev.append_array(sp.step(0.5, Vector2.ZERO, 4.0, 10.0, RECT))
			t3 += 0.5
		var dives: Array = []
		for e2 in of_type(ev, "dive"):
			if String(e2["id"]) == surf_id and float(e2["t"]) >= float(e["t"]):
				dives.append(e2)
		ok(not dives.is_empty(), "the same pod dives after the surface")
		if not dives.is_empty():
			ok(float(dives[0]["t"]) >= float(e["t"]), "the dive comes after the surface")
			ok(float(dives[0]["t"]) - float(e["t"]) <= 46.0,
				"the dive follows within the 20..40 s surface window plus the sound",
				"%.1f s" % (float(dives[0]["t"]) - float(e["t"])))

	# gale puts a surfaced whale down
	var t2: float = 0.0
	while t2 < 200.0 and String(sp.nearest(Vector2.ZERO).get("chapter", "")) != "surface":
		sp.step(0.5, Vector2.ZERO, 4.0, 10.0, RECT)
		t2 += 0.5
	var wind_ev: Array = []
	for i in range(6):
		wind_ev.append_array(sp.step(0.5, Vector2.ZERO, 4.0, 40.0, RECT))
	ok(not of_type(wind_ev, "dive").is_empty(), "a gale (>= 32 kn) sends a surfaced whale down",
		str(types(wind_ev)))
	# an ordinary fresh breeze (15..23 kn, the wind field's normal day) must NOT:
	# the gate used to read 16 in the shell's m/s and every ordinary day was a gale
	var breeze_sp = pod_spawner(63)
	var breeze_t: float = 0.0
	while breeze_t < 200.0 and String(breeze_sp.nearest(Vector2.ZERO).get("chapter", "")) != "surface":
		breeze_sp.step(0.5, Vector2.ZERO, 4.0, 10.0, RECT)
		breeze_t += 0.5
	var breeze_ev: Array = []
	for i in range(6):
		breeze_ev.append_array(breeze_sp.step(0.5, Vector2.ZERO, 4.0, 23.0, RECT))
	ok(of_type(breeze_ev, "dive").is_empty(), "23 kn (12 m/s) leaves a surfaced whale up",
		str(types(breeze_ev)))

	# flee on a fast close approach
	var slow_sp = pod_spawner(62)
	var wid: String = String(slow_sp.pods()[0]["whales"][0]["id"])
	var wp: Vector2 = slow_sp.pods()[0]["whales"][0]["pos"]
	var slow_ev: Array = tick(slow_sp, 5.0, wp + Vector2(100.0, 0.0), 2.0)
	ok(of_type(slow_ev, "flee").is_empty(), "a slow approach does not spook her",
		str(types(slow_ev)))
	var fast_sp = pod_spawner(62)
	var fwp: Vector2 = fast_sp.pods()[0]["whales"][0]["pos"]
	var fast_ev: Array = tick(fast_sp, 1.0, fwp + Vector2(100.0, 0.0), 8.0)
	var flees: Array = of_type(fast_ev, "flee")
	ok(not flees.is_empty(), "8 kn inside 140 m spooks the pod off", str(types(fast_ev)))
	if not flees.is_empty():
		ok(String(flees[0]["id"]) == wid, "the flee event is the whale that bolted")
		ok(String(flees[0]["state"]) == "flee", "the fleeing whale reads as flee")
	var flee_state: Dictionary = fast_sp.nearest(fwp)
	ok(String(flee_state.get("state", "")) == "flee" or fast_sp.nearest(fwp).is_empty(),
		"pods() reports the flee state")

	# struck and dead
	var kill_sp = pod_spawner(63)
	var kid: String = String(kill_sp.pods()[0]["whales"][0]["id"])
	var n_before: int = kill_sp.active_count()
	ok(bool(kill_sp.struck(kid)["ok"]), "struck() accepts a live whale")
	var strike_ev: Array = tick(kill_sp, 0.2)
	ok(types(strike_ev).has("struck"), "struck() queues a struck event", str(types(strike_ev)))
	ok(types(strike_ev).has("flee"), "a harpooned whale runs")
	ok(bool(kill_sp.kill(kid)["ok"]), "kill() accepts the whale")
	var dead_ev: Array = tick(kill_sp, 0.2)
	ok(types(dead_ev).has("dead"), "kill() queues a dead event", str(types(dead_ev)))
	ok(kill_sp.active_count() == n_before - 1, "the dead whale left the water")
	ok(not bool(kill_sp.kill(kid)["ok"]), "killing the same whale twice is refused")

	var esc_sp = pod_spawner(64, {"max_pods": 1})
	var esc_ids: Array = []
	for w in esc_sp.pods()[0]["whales"]:
		esc_ids.append(String(w["id"]))
	ok(bool(esc_sp.escape(String(esc_ids[0]))["ok"]), "escape() accepts a live whale")
	for i in range(1, esc_ids.size()):
		esc_sp.escape(String(esc_ids[i]))
	var esc_ev: Array = tick(esc_sp, 0.2)
	ok(types(esc_ev).has("escaped"), "escape() queues an escaped event", str(types(esc_ev)))
	ok(esc_sp.whale(String(esc_ids[0])) == {}, "the escaped whale is gone")
	ok(esc_sp.active_count() == 0, "the escaped pod left the water")

	# leash: left far astern she gives up
	var leash_sp = pod_spawner(65)
	var leash_ev: Array = tick(leash_sp, 130.0, Vector2(6000.0, 6000.0))
	ok(of_type(leash_ev, "escaped").size() >= 1,
		"a pod left 6 km astern for two minutes escapes", str(types(leash_ev)))
	ok(leash_sp.active_count() == 0, "the escaped pod is removed")

	# a stray id is refused, not crashed on
	ok(not bool(sp.struck("whale_nope")["ok"]), "struck() refuses an unknown id")
	ok(not bool(sp.kill("whale_nope")["ok"]), "kill() refuses an unknown id")
	ok(not bool(sp.escape("whale_nope")["ok"]), "escape() refuses an unknown id")

	# threat warns
	var th_sp = pod_spawner(66)
	var th_w: Dictionary = th_sp.pods()[0]["whales"][0]
	var th_id: String = String(th_w["id"])
	var th_pos: Vector2 = th_w["pos"]
	th_sp.step(0.1, th_pos + Vector2(200.0, 0.0), 0.0, 8.0, RECT)
	var close_threat: float = float(th_sp.whale(th_id).get("threat", -1.0))
	ok(close_threat > 0.2, "a whale 200 m off reads as a real threat",
		"%.2f" % close_threat)
	ok(close_threat <= 1.0, "threat never exceeds 1", "%.2f" % close_threat)
	th_sp.step(0.1, th_pos + Vector2(1200.0, 0.0), 0.0, 8.0, RECT)
	var far_threat: float = float(th_sp.whale(th_id).get("threat", -1.0))
	ok(far_threat < 0.1, "the same whale 1200 m off stops warning", "%.2f" % far_threat)
	ok(far_threat < close_threat, "threat falls with distance")
	ok(not th_sp.whale(th_id).is_empty(), "the whale is still there after the gale test")

# -------------------------------------------------------------- determinism

func _determinism() -> void:
	var run_a: Dictionary = scripted_run(777)
	var run_b: Dictionary = scripted_run(777)
	ok(String(run_a["sig"]) == String(run_b["sig"]),
		"same seed, same events, same order", "%d events" % (run_a["events"] as Array).size())
	ok(run_a["snaps"] == run_b["snaps"], "same seed, same pods, lengths and positions")
	ok(not String(run_a["sig"]).is_empty(), "the deterministic run did produce events")

	var run_c: Dictionary = scripted_run(778)
	ok(String(run_c["sig"]) != String(run_a["sig"]) or run_c["snaps"] != run_a["snaps"],
		"a different seed runs a different sea")

	# copies, not internal state
	var sp = pod_spawner(80)
	var pod: Dictionary = sp.pods()[0]
	var wid: String = String(pod["whales"][0]["id"])
	(pod["whales"][0] as Dictionary)["length"] = -99.0
	(pod["whales"][0] as Dictionary)["pos"] = Vector2(1.0, 1.0)
	ok(float(sp.pods()[0]["whales"][0]["length"]) > 0.0, "pods() hands out copies")
	ok(sp.nearest(Vector2.ZERO).get("id", "") == wid, "the internal whale is untouched")

	# nearest / whale lookups
	var near_w: Dictionary = sp.nearest(Vector2.ZERO)
	ok(not near_w.is_empty(), "nearest() finds the pod")
	ok(near(float(near_w["dist"]), (near_w["pos"] as Vector2).distance_to(Vector2.ZERO), 0.02),
		"nearest() reports the true distance")
	var at_pod: Dictionary = sp.nearest(near_w["pos"] as Vector2)
	ok(float(at_pod["dist"]) < 0.5, "a query at a whale's own position reads ~0 m",
		"%.2f" % float(at_pod["dist"]))
	var by_id: Dictionary = sp.whale(wid)
	ok(not by_id.is_empty() and near(float(by_id["length"]), float(near_w["length"]), 0.001),
		"whale(id) returns the same animal")
	ok(sp.whale("nope") == {}, "whale() returns {} for an unknown id")

	# step(0) is a no-op
	var t_before: float = sp.time()
	var pods_before: String = pods_sig(sp)
	var zero: Array = sp.step(0.0, Vector2.ZERO, 4.0, 10.0, RECT)
	ok(zero == [], "step(0) emits nothing")
	ok(sp.time() == t_before, "step(0) does not advance the clock")
	ok(pods_sig(sp) == pods_before, "step(0) does not move the pods")

	# ids are unique and grow
	var seen_w: Dictionary = {}
	var seen_p: Dictionary = {}
	var dup: Array = []
	for pod2 in sp.pods():
		if seen_p.has(String(pod2["id"])):
			dup.append(String(pod2["id"]))
		seen_p[String(pod2["id"])] = true
		for w2 in pod2["whales"]:
			if seen_w.has(String(w2["id"])):
				dup.append(String(w2["id"]))
			seen_w[String(w2["id"])] = true
	ok(dup.is_empty(), "pod and whale ids are unique", str(dup))
	ok(seen_p.size() == sp.pod_count(), "pod_count matches the pod list")


func scripted_run(seed_v: int) -> Dictionary:
	var sp = spawner(seed_v)
	var events: Array = []
	var snaps: Array = []
	var t: float = 0.0
	while t < 900.0:
		var pos: Vector2 = Vector2(cos(t * 0.03) * 300.0, sin(t * 0.03) * 300.0)
		events.append_array(sp.step(0.5, pos, 4.5, 11.0, RECT))
		t += 0.5
		if fmod(t, 50.0) < 0.5:
			snaps.append(pods_sig(sp))
	return {"events": events, "sig": ev_sig(events), "snaps": snaps}


# ------------------------------------------------------------------ respawn

func _respawn() -> void:
	var sp = pod_spawner(91)
	ok(sp.pod_count() >= 1, "the test sea starts with a pod")
	var killed: int = kill_all(sp)
	ok(killed >= 1, "the whole pod was killed", "%d" % killed)
	ok(sp.active_count() == 0, "the sea is empty afterwards")
	var gap: float = sp.next_spawn_in()
	ok(gap >= 240.0 and gap <= 480.0, "the respawn window is 240..480 s", "%.1f s" % gap)

	var waited: float = 0.0
	var spawned_at: float = -1.0
	while waited < 500.0:
		sp.step(1.0, Vector2.ZERO, 4.0, 10.0, RECT)
		waited += 1.0
		if sp.pod_count() > 0:
			spawned_at = waited
			break
	ok(spawned_at > 0.0, "a new pod does appear", "%.0f s" % spawned_at)
	ok(spawned_at >= 240.0, "not before 240 s", "%.0f s" % spawned_at)
	ok(spawned_at <= 481.0, "and by 480 s", "%.0f s" % spawned_at)

	# second cycle, same promise
	kill_all(sp)
	var waited2: float = 0.0
	var spawned2: float = -1.0
	while waited2 < 500.0:
		sp.step(1.0, Vector2.ZERO, 4.0, 10.0, RECT)
		waited2 += 1.0
		if sp.pod_count() > 0:
			spawned2 = waited2
			break
	ok(spawned2 >= 240.0 and spawned2 <= 481.0,
		"the second respawn is inside the window too", "%.0f s" % spawned2)

	# a pod that escaped starts the window as well
	var esc = pod_spawner(92, {"max_pods": 1})
	for pod in esc.pods():
		for w in pod["whales"]:
			esc.escape(String(w["id"]))
	ok(esc.active_count() == 0, "the escaped pod left the water")
	ok(esc.next_spawn_in() >= 240.0, "an escape also starts the respawn window",
		"%.0f s" % esc.next_spawn_in())

	# the first pod of a fresh sea is not delayed
	var fresh = spawner(93)
	ok(fresh.next_spawn_in() < 5.0, "an empty sea at boot is not a respawn")
