extends SceneTree
## Headless tests for scripts/render/combat_fx.gd (wave 4 contract section B).
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_combat_fx.gd
##
## Numbers only: no screenshot access, so every assertion is a count, a
## distance, a monotonicity check or a determinism compare.

const CombatFX = preload("res://scripts/render/combat_fx.gd")

const KNOWN_KINDS := ["smoke", "spark", "spray", "splinter", "bubble", "foam", "blood", "ember"]

var passes: int = 0
var fails: int = 0
var t_start: int = 0


func _initialize() -> void:
	t_start = Time.get_ticks_usec()
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func approx(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


# ---------------------------------------------------------------- fixtures --

## A synthetic particle in the frozen shape, for hint() maths that needs an
## exact t / rise instead of a random spawn.
func part(kind: String, t: float, life: float, rise: float = 2.0, size: float = 0.5) -> Dictionary:
	return {
		"kind": kind,
		"pos": Vector2(3.0, -4.0),
		"vel": Vector2.ZERO,
		"t": t,
		"life": life,
		"size": size,
		"seed": 0.42,
		"rise": rise
	}


func kinds(pool: Array) -> Dictionary:
	var out: Dictionary = {}
	for entry in pool:
		var p: Dictionary = entry
		var k: String = String(p.get("kind", ""))
		out[k] = int(out.get(k, 0)) + 1
	return out


func first_kind(pool: Array, kind: String) -> int:
	for i in range(pool.size()):
		var p: Dictionary = pool[i]
		if String(p.get("kind", "")) == kind:
			return i
	return -1


func mean_dot(pool: Array, dir: Vector2) -> float:
	var sum: float = 0.0
	var n: int = 0
	for entry in pool:
		var p: Dictionary = entry
		var vel: Vector2 = p.get("vel", Vector2.ZERO)
		if vel.length_squared() < 0.0000001:
			continue
		sum += vel.normalized().dot(dir)
		n += 1
	if n == 0:
		return -1.0
	return sum / float(n)


func mean_speed(pool: Array, kind: String) -> float:
	var sum: float = 0.0
	var n: int = 0
	for entry in pool:
		var p: Dictionary = entry
		if String(p.get("kind", "")) != kind:
			continue
		sum += (p.get("vel", Vector2.ZERO) as Vector2).length()
		n += 1
	if n == 0:
		return 0.0
	return sum / float(n)


func max_distance(pool: Array, at: Vector2) -> float:
	var worst: float = 0.0
	for entry in pool:
		var p: Dictionary = entry
		worst = maxf(worst, (p.get("pos", Vector2.ZERO) as Vector2).distance_to(at))
	return worst


func any_within(pool: Array, at: Vector2, radius: float) -> bool:
	var r2: float = radius * radius
	for entry in pool:
		var p: Dictionary = entry
		if (p.get("pos", Vector2.ZERO) as Vector2).distance_squared_to(at) <= r2:
			return true
	return false


func all_finite(pool: Array) -> bool:
	for entry in pool:
		var p: Dictionary = entry
		if not is_finite((p.get("pos", Vector2.ZERO) as Vector2).x):
			return false
		if not is_finite((p.get("pos", Vector2.ZERO) as Vector2).y):
			return false
		if not is_finite((p.get("vel", Vector2.ZERO) as Vector2).x):
			return false
		if not is_finite((p.get("vel", Vector2.ZERO) as Vector2).y):
			return false
		for key in ["t", "life", "size", "seed", "rise"]:
			if not is_finite(float(p.get(key, 0.0))):
				return false
	return true


func only_known_kinds(pool: Array) -> bool:
	for entry in pool:
		var p: Dictionary = entry
		if not KNOWN_KINDS.has(String(p.get("kind", ""))):
			return false
	return true


func mixed_run(seed_value: int) -> Array:
	var fx: RefCounted = CombatFX.new(seed_value)
	var pool: Array = []
	fx.muzzle(pool, Vector2(10.0, 20.0), 0.0)
	fx.impact(pool, Vector2(30.0, 40.0), "grape")
	fx.splash(pool, Vector2(-12.0, 7.0))
	fx.sinking(pool, Vector2(0.0, 0.0), 45.0)
	fx.disintegrate(pool, Vector2(5.0, 5.0), 0.6)
	fx.muzzle(pool, Vector2(1.0, 2.0), 180.0, 1.7)
	fx.update(pool, 0.25)
	fx.update(pool, 0.25)
	return pool


# -------------------------------------------------------------------- tests --

func test_shape_and_determinism() -> void:
	var fx: RefCounted = CombatFX.new(7)
	var pool: Array = []
	fx.muzzle(pool, Vector2(2.0, 3.0), 0.0)
	fx.impact(pool, Vector2(12.0, 8.0), "heated")
	fx.splash(pool, Vector2(0.0, 0.0))
	fx.sinking(pool, Vector2(1.0, 1.0), 90.0)
	fx.disintegrate(pool, Vector2(-1.0, 2.0), 1.0)
	fx.sail_tear([], 1.0, 0.5)
	fx.decal_push([], Vector2.ZERO, "blood")

	var keys: Array = (pool[0] as Dictionary).keys()
	keys.sort()
	ok(keys == ["kind", "life", "pos", "rise", "seed", "size", "t", "vel"],
		"particle dict has exactly the eight frozen keys", str(keys))
	ok(all_finite(pool), "every particle field is finite", str(pool.size()))
	ok(only_known_kinds(pool), "only known kinds are emitted", str(kinds(pool)))
	ok(fx.count(pool) == pool.size(), "count() mirrors the caller array", str(fx.count(pool)))

	var alive: Dictionary = fx.alive_kinds(pool)
	var total: int = 0
	for k in alive.keys():
		total += int(alive[k])
	ok(total == pool.size(), "alive_kinds() sums to the pool size", str(total))

	var a: Array = mixed_run(31)
	var b: Array = mixed_run(31)
	var c: Array = mixed_run(32)
	ok(str(a) == str(b), "same seed + same calls -> byte-identical pools", str(a.size()))
	ok(str(a) != str(c), "a different seed changes the pool", str(c.size()))


func test_muzzle() -> void:
	var fx: RefCounted = CombatFX.new(101)
	var dirs: Array = [0.0, 90.0, 180.0, 270.0, -45.0, 63.4, 359.0, 12.5]
	var all_slow: bool = true
	var max_dist: float = 0.0
	for d in dirs:
		for power in [1.0, 2.0]:
			var pool: Array = []
			var at: Vector2 = Vector2(4.0 * d, -2.0 * d)
			var n: int = fx.muzzle(pool, at, float(d), float(power))
			var dir: Vector2 = Vector2(sin(deg_to_rad(float(d))), -cos(deg_to_rad(float(d))))
			ok(n >= 4 and n <= 7, "muzzle spawns 4-7 at %s deg" % str(d), "n=%d" % n)
			ok(pool.size() == n, "muzzle return value matches appended count at %s deg" % str(d),
				"%d vs %d" % [pool.size(), n])
			var dist: float = max_distance(pool, at)
			max_dist = maxf(max_dist, dist)
			ok(dist <= 3.0, "muzzle particles stay within 3 m at %s deg" % str(d), "%.2f m" % dist)
			var md: float = mean_dot(pool, dir)
			ok(md > 0.5, "muzzle velocity leads along dir at %s deg" % str(d), "dot=%.3f" % md)
			var ks: Dictionary = kinds(pool)
			ok(ks.has("smoke") and ks.has("spark") and ks.size() == 2,
				"muzzle emits smoke + spark only at %s deg" % str(d), str(ks))
			if mean_speed(pool, "smoke") >= mean_speed(pool, "spark"):
				all_slow = false
	ok(all_slow, "muzzle smoke drifts slower than muzzle sparks", "")
	ok(max_dist <= 3.0, "muzzle spread never leaves the 3 m bubble", "%.2f m" % max_dist)


func test_impact() -> void:
	var fx: RefCounted = CombatFX.new(202)
	var at := Vector2(-7.0, 11.0)

	var round_pool: Array = []
	var rn: int = fx.impact(round_pool, at, "round")
	var rk: Dictionary = kinds(round_pool)
	ok(round_pool.size() == rn, "impact returns the number appended", "n=%d" % rn)
	ok(rn <= 14, "impact never spawns more than 14", "n=%d" % rn)
	ok(rk.has("spray") and rk.has("splinter") and rk.has("smoke"),
		"impact round = spray + splinters + smoke", str(rk))
	ok(not rk.has("blood") and not rk.has("ember"), "round shot spills no blood or embers", str(rk))
	ok(max_distance(round_pool, at) <= 2.0, "impact particles stay near the hit", "%.2f m" % max_distance(round_pool, at))

	var grape_pool: Array = []
	var gn: int = fx.impact(grape_pool, at, "grape")
	ok(kinds(grape_pool).has("blood"), "impact grape adds blood", str(kinds(grape_pool)))
	ok(gn <= 14, "grape impact stays inside 14", "n=%d" % gn)

	var hot_pool: Array = []
	var hn: int = fx.impact(hot_pool, at, "heated")
	ok(kinds(hot_pool).has("ember"), "impact heated adds embers", str(kinds(hot_pool)))
	ok(hn <= 14, "heated impact stays inside 14", "n=%d" % hn)

	var odd_pool: Array = []
	var on: int = fx.impact(odd_pool, at, "chain")
	ok(on <= 14 and on > 0, "unknown impact kind falls back to round", "n=%d" % on)
	ok(not kinds(odd_pool).has("blood") and not kinds(odd_pool).has("ember"),
		"fallback impact adds no blood or embers", str(kinds(odd_pool)))


func test_budget() -> void:
	var fx: RefCounted = CombatFX.new(303)
	var pool: Array = []
	var overflow: bool = false
	for i in range(500):
		if i % 3 == 0:
			fx.impact(pool, Vector2(float(i), float(i % 7)), "grape" if i % 6 == 0 else "round")
		else:
			fx.muzzle(pool, Vector2(float(i % 13), float(-i % 11)), float(i % 360), 1.0 + 0.002 * float(i))
		if pool.size() > CombatFX.MAX_PARTICLES:
			overflow = true
	ok(not overflow, "pool never exceeds MAX_PARTICLES during a 500-spawn burst", str(pool.size()))
	ok(pool.size() == CombatFX.MAX_PARTICLES, "500-spawn burst lands on exactly MAX_PARTICLES",
		"count=%d" % pool.size())

	var marker := Vector2(9999.0, 9999.0)
	fx.muzzle(pool, marker, 0.0)
	ok(pool.size() == CombatFX.MAX_PARTICLES, "the burst still caps after one more muzzle", str(pool.size()))
	ok(any_within(pool, marker, 3.0), "the newest spawn is present after eviction", "")

	# Oldest-first eviction: remember the pool head, push one more, it must be gone.
	var oldest: Dictionary = pool[0]
	var oldest_seed: float = float(oldest.get("seed", -1.0))
	fx.impact(pool, Vector2(0.0, 0.0), "round")
	var still_there: bool = false
	for entry in pool:
		if is_same(entry, oldest):
			still_there = true
	ok(not still_there, "the oldest particle is evicted first", "seed=%.6f" % oldest_seed)
	ok(pool.size() == CombatFX.MAX_PARTICLES, "eviction keeps the cap", str(pool.size()))
	ok(float((pool[0] as Dictionary).get("seed", -2.0)) != oldest_seed, "the pool head is a newer particle", "")


func test_update() -> void:
	var fx: RefCounted = CombatFX.new(404)

	var dead_pool: Array = []
	fx.impact(dead_pool, Vector2.ZERO, "round")
	var before: int = dead_pool.size()
	fx.update(dead_pool, 2.0)
	var ks: Dictionary = kinds(dead_pool)
	ok(dead_pool.size() < before, "update drops particles past their life", "%d -> %d" % [before, dead_pool.size()])
	ok(ks.size() == 0 or ks.keys() == ["smoke"], "only long-lived smoke survives 2 s", str(ks))

	var order_pool: Array = []
	fx.splash(order_pool, Vector2.ZERO)
	var head: Dictionary = order_pool[0]
	fx.update(order_pool, 0.1)
	ok(order_pool.size() > 0 and is_same(order_pool[0], head), "update preserves pool order", "")

	var still: Array = []
	fx.splash(still, Vector2.ZERO)
	var t_before: float = float((still[0] as Dictionary).get("t", -1.0))
	var p_before: Vector2 = (still[0] as Dictionary).get("pos", Vector2.ZERO)
	fx.update(still, 0.0)
	fx.update(still, -1.0)
	ok(approx(float((still[0] as Dictionary).get("t", -2.0)), t_before, 0.000001), "update(0) leaves time alone", "")
	ok((still[0] as Dictionary).get("pos", Vector2.ZERO) == p_before, "update(-1) leaves position alone", "")

	# Size growth: smoke and foam expand, linear in dt.
	var grow_pool: Array = []
	fx.muzzle(grow_pool, Vector2.ZERO, 0.0)
	var si: int = first_kind(grow_pool, "smoke")
	var s_before: float = float((grow_pool[si] as Dictionary).get("size", 0.0))
	fx.update(grow_pool, 0.4)
	var s_after: float = float((grow_pool[si] as Dictionary).get("size", 0.0))
	ok(s_after > s_before, "smoke expands over its life", "%.3f -> %.3f" % [s_before, s_after])

	var foam_pool: Array = []
	fx.splash(foam_pool, Vector2.ZERO)
	var fi: int = first_kind(foam_pool, "foam")
	var f_before: float = float((foam_pool[fi] as Dictionary).get("size", 0.0))
	fx.update(foam_pool, 0.3)
	var f_after: float = float((foam_pool[fi] as Dictionary).get("size", 0.0))
	ok(f_after > f_before, "foam ring expands over its life", "%.3f -> %.3f" % [f_before, f_after])

	# Gravity: ballistic kinds lose their upward velocity.
	var grav_pool: Array = []
	fx.impact(grav_pool, Vector2.ZERO, "round")
	var gi: int = first_kind(grav_pool, "splinter")
	var vy_before: float = ((grav_pool[gi] as Dictionary).get("vel", Vector2.ZERO) as Vector2).y
	fx.update(grav_pool, 0.05)
	var vy_after: float = ((grav_pool[gi] as Dictionary).get("vel", Vector2.ZERO) as Vector2).y
	ok(vy_after > vy_before, "splinter vertical velocity is pulled down", "%.2f -> %.2f" % [vy_before, vy_after])

	# Motion follows velocity for a small step.
	var move_pool: Array = []
	fx.muzzle(move_pool, Vector2.ZERO, 0.0)
	var mi: int = first_kind(move_pool, "smoke")
	var v0: Vector2 = (move_pool[mi] as Dictionary).get("vel", Vector2.ZERO)
	var p0: Vector2 = (move_pool[mi] as Dictionary).get("pos", Vector2.ZERO)
	fx.update(move_pool, 0.05)
	var moved: Vector2 = ((move_pool[mi] as Dictionary).get("pos", Vector2.ZERO) as Vector2) - p0
	ok(moved.dot(v0.normalized()) > 0.0, "particles travel along their velocity", "")
	ok(approx(moved.length(), v0.length() * 0.05, v0.length() * 0.05 * 0.35),
		"0.05 s step travels ~vel*dt", "%.3f vs %.3f" % [moved.length(), v0.length() * 0.05])

	# Frame-rate independence: 1 x dt=1.0 vs 10 x dt=0.1.
	var fa: RefCounted = CombatFX.new(5150)
	var pa: Array = []
	fa.muzzle(pa, Vector2(7.0, -3.0), 0.0, 1.0)
	var fb: RefCounted = CombatFX.new(5150)
	var pb: Array = []
	fb.muzzle(pb, Vector2(7.0, -3.0), 0.0, 1.0)
	var idx: int = first_kind(pa, "smoke")
	var start: Vector2 = (pa[idx] as Dictionary).get("pos", Vector2.ZERO)
	fa.update(pa, 1.0)
	for _i in range(10):
		fb.update(pb, 0.1)
	var pa_pos: Vector2 = (pa[idx] as Dictionary).get("pos", Vector2.ZERO)
	var pb_pos: Vector2 = (pb[idx] as Dictionary).get("pos", Vector2.ZERO)
	var travelled: float = start.distance_to(pa_pos)
	var gap: float = pa_pos.distance_to(pb_pos)
	ok(travelled > 0.5, "frame-rate probe actually moved", "%.2f m" % travelled)
	ok(gap <= maxf(travelled * 0.02, 0.001),
		"1x dt=1.0 and 10x dt=0.1 land within 2 % (smoke)", "gap=%.6f m of %.3f m" % [gap, travelled])
	var va: Vector2 = (pa[idx] as Dictionary).get("vel", Vector2.ZERO)
	var vb: Vector2 = (pb[idx] as Dictionary).get("vel", Vector2.ZERO)
	ok(va.distance_to(vb) <= maxf(va.length() * 0.02, 0.001),
		"1x and 10x velocities also match within 2 %", "%.6f" % va.distance_to(vb))

	var ga: RefCounted = CombatFX.new(6161)
	var gpa: Array = []
	ga.impact(gpa, Vector2.ZERO, "round")
	var gpb: Array = []
	var gb: RefCounted = CombatFX.new(6161)
	gb.impact(gpb, Vector2.ZERO, "round")
	var gi2: int = first_kind(gpa, "splinter")
	var gs: Vector2 = (gpa[gi2] as Dictionary).get("pos", Vector2.ZERO)
	ga.update(gpa, 1.0)
	for _i in range(10):
		gb.update(gpb, 0.1)
	var gd: Vector2 = (gpa[gi2] as Dictionary).get("pos", Vector2.ZERO)
	var gd2: Vector2 = (gpb[gi2] as Dictionary).get("pos", Vector2.ZERO)
	ok(gd.distance_to(gd2) <= maxf(gs.distance_to(gd) * 0.02, 0.001),
		"ballistic kinds are frame-rate independent too",
		"gap=%.6f m of %.3f m" % [gd.distance_to(gd2), gs.distance_to(gd)])


func test_hint() -> void:
	var fx: RefCounted = CombatFX.new(505)
	var p: Dictionary = part("smoke", 0.4, 2.0, 3.0)
	var h: Dictionary = fx.hint(p)

	var hkeys: Array = h.keys()
	hkeys.sort()
	ok(hkeys == ["alpha", "colour", "flat", "kind", "pos3", "size", "spin"],
		"hint dict has exactly the seven frozen keys", str(hkeys))
	var pos3: Vector3 = h.get("pos3", Vector3.ZERO)
	ok(is_finite(pos3.x) and is_finite(pos3.y) and is_finite(pos3.z),
		"hint pos3 is finite", str(pos3))
	ok(is_finite(float(h.get("size", -1.0))) and is_finite(float(h.get("alpha", -1.0)))
		and is_finite(float(h.get("spin", 0.0))), "hint numbers are finite", "")
	ok(String(h.get("kind", "")) == "smoke", "hint keeps the kind", String(h.get("kind", "")))

	var prev_alpha: float = 2.0
	var mono: bool = true
	var in_range: bool = true
	for i in range(21):
		var u: float = float(i) / 20.0
		var hh: Dictionary = fx.hint(part("smoke", u * 2.0, 2.0, 3.0))
		var a: float = float(hh.get("alpha", 0.0))
		if a < 0.0 or a > 1.0:
			in_range = false
		if a > prev_alpha + 0.000001:
			mono = false
		prev_alpha = a
	ok(in_range, "alpha stays inside 0..1 over the whole life", "")
	ok(mono, "alpha never increases over the life", "last=%.3f" % prev_alpha)

	var size_ok: bool = true
	var flat_ok: bool = true
	var colour_ok: bool = true
	var height_ok: bool = true
	for kind in KNOWN_KINDS:
		var flat_expected: bool = kind == "spray" or kind == "foam"
		var got_flat: bool = bool(fx.hint(part(kind, 0.1, 1.0, 2.0)).get("flat", not flat_expected))
		if got_flat != flat_expected:
			flat_ok = false
		for i in range(11):
			var u: float = float(i) / 10.0
			for rise in [0.0, 0.5, 3.0]:
				var hh: Dictionary = fx.hint(part(kind, u, 1.0, float(rise)))
				if float(hh.get("size", 0.0)) <= 0.0:
					size_ok = false
				var v: Vector3 = hh.get("pos3", Vector3(-1.0, -1.0, -1.0))
				if v.y < 0.0 or not is_finite(v.y):
					height_ok = false
		var col: Color = fx.hint(part(kind, 0.3, 1.0, 2.0)).get("colour", Color(-1, -1, -1, -1))
		if col.r < 0.0 or col.r > 1.0 or col.g < 0.0 or col.g > 1.0 or col.b < 0.0 or col.b > 1.0:
			colour_ok = false
	ok(size_ok, "hint size is always > 0", "")
	ok(flat_ok, "flat is true for spray and foam only", "")
	ok(colour_ok, "hint colours stay inside 0..1", "")
	ok(height_ok, "hint pos3.y never goes below the water", "")

	var low: Dictionary = fx.hint(part("smoke", 0.2, 2.0, 3.0))
	var high: Dictionary = fx.hint(part("smoke", 1.6, 2.0, 3.0))
	ok((high.get("pos3", Vector3.ZERO) as Vector3).y > (low.get("pos3", Vector3.ZERO) as Vector3).y,
		"smoke rises over its life", "")

	var s0: Dictionary = fx.hint(part("spray", 0.0, 1.0, 0.4))
	var s_mid: Dictionary = fx.hint(part("spray", 0.5, 1.0, 0.4))
	var s1: Dictionary = fx.hint(part("spray", 0.99, 1.0, 0.4))
	var y0: float = (s0.get("pos3", Vector3.ZERO) as Vector3).y
	var ym: float = (s_mid.get("pos3", Vector3.ZERO) as Vector3).y
	var y1: float = (s1.get("pos3", Vector3.ZERO) as Vector3).y
	ok(ym > y0 and ym > y1, "spray column arcs up and falls back", "%.2f/%.2f/%.2f" % [y0, ym, y1])

	var before_hint: String = str(p)
	fx.hint(p)
	ok(str(p) == before_hint, "hint does not mutate the particle", "")


func test_tears_and_decals() -> void:
	var fx: RefCounted = CombatFX.new(606)
	var tears: Array = []
	var added: int = fx.sail_tear(tears, -1.0, 0.25)
	ok(added == 1 and tears.size() == 1, "sail_tear appends one tear", "n=%d" % tears.size())
	var tear: Dictionary = tears[0]
	var tkeys: Array = tear.keys()
	tkeys.sort()
	ok(tkeys == ["r", "side", "t", "u", "v"], "tear has exactly the frozen keys", str(tkeys))
	ok(int(tear.get("side", 0)) == -1, "side -1 stays port", str(tear.get("side")))
	ok(approx(float(tear.get("u", -1.0)), 0.25, 0.000001), "u follows the forward coordinate", "")
	ok(float(tear.get("v", -1.0)) >= 0.0 and float(tear.get("v", -1.0)) <= 1.0, "v is inside 0..1", "")
	var r: float = float(tear.get("r", 0.0))
	ok(r >= 0.4 and r <= 1.6, "tear radius is inside 0.4..1.6", "%.3f" % r)
	ok(approx(float(tear.get("t", -1.0)), 0.0, 0.000001), "a fresh tear starts at t = 0", "")

	var right: Array = []
	fx.sail_tear(right, 1.0, 0.5)
	ok(int((right[0] as Dictionary).get("side", 0)) == 1, "side +1 stays starboard", "")

	var first: Dictionary = tears[0]
	var overflow: bool = false
	for i in range(30):
		fx.sail_tear(tears, 1.0 if i % 2 == 0 else -1.0, float(i) / 30.0)
		if tears.size() > CombatFX.MAX_TEARS:
			overflow = true
	ok(not overflow and tears.size() == CombatFX.MAX_TEARS, "tears are capped at MAX_TEARS",
		"n=%d" % tears.size())
	var torn_kept: bool = false
	for t in tears:
		if is_same(t, first):
			torn_kept = true
	ok(not torn_kept, "the oldest tear is dropped when the cap is hit", "")

	var decals: Array = []
	var da: int = fx.decal_push(decals, Vector2(4.0, -6.0), "blood")
	ok(da == 1 and decals.size() == 1, "decal_push appends one decal", "n=%d" % decals.size())
	var d: Dictionary = decals[0]
	ok(String(d.get("kind", "")) == "blood", "decal keeps its kind", String(d.get("kind", "")))
	ok((d.get("pos", Vector2.ZERO) as Vector2) == Vector2(4.0, -6.0), "decal keeps its world position", "")
	var dfirst: Dictionary = decals[0]
	for i in range(40):
		fx.decal_push(decals, Vector2(float(i), 0.0), "hole" if i % 2 == 0 else "blood")
	ok(decals.size() == CombatFX.MAX_DECALS, "decals are capped at MAX_DECALS", "n=%d" % decals.size())
	var dkept: bool = false
	for entry in decals:
		if is_same(entry, dfirst):
			dkept = true
	ok(not dkept, "the oldest decal is dropped when the cap is hit", "")


func test_sinking_and_disintegrate() -> void:
	var fx: RefCounted = CombatFX.new(707)
	var at := Vector2(-30.0, 12.0)

	var sp: Array = []
	var sn: int = fx.splash(sp, at)
	ok(sn == sp.size(), "splash returns the number appended", "n=%d" % sn)
	ok(sn >= 3 and sn <= 8, "splash stays small", "n=%d" % sn)
	var sk: Dictionary = kinds(sp)
	ok(sk.has("spray") and sk.has("foam"), "splash = spray column + foam ring", str(sk))
	ok(max_distance(sp, at) <= 1.5, "splash stays on the impact point", "%.2f m" % max_distance(sp, at))

	var pool: Array = []
	var n: int = fx.sinking(pool, at, 45.0)
	ok(n == pool.size() and n <= 12, "sinking spawns at most 12", "n=%d" % n)
	var ks: Dictionary = kinds(pool)
	ok(ks.has("bubble") and ks.has("foam"), "sinking = bubbles + foam ring", str(ks))
	ok(max_distance(pool, at) <= 5.0, "sinking stays under the hull", "%.2f m" % max_distance(pool, at))

	var pool_b: Array = []
	fx.sinking(pool_b, at, 135.0)
	ok(str(pool) != str(pool_b), "heading changes the sinking drift", "")

	var dis: Array = []
	var dn: int = fx.disintegrate(dis, at, 0.9)
	ok(dn == dis.size() and dn <= 20, "disintegrate stays inside 20", "n=%d" % dn)
	var dk: Dictionary = kinds(dis)
	ok(dk.has("foam") and dk.has("bubble") and dk.has("splinter"),
		"disintegrate = foam + bubbles + splinters", str(dk))
	var few: int = int(kinds(dis)["splinter"])
	var dis_low: Array = []
	fx.disintegrate(dis_low, at, 0.0)
	var low_n: int = int(kinds(dis_low).get("splinter", 0))
	ok(low_n < few, "a nearly gone hull throws fewer splinters", "%d < %d" % [low_n, few])


func test_budget_probe() -> void:
	var fx: RefCounted = CombatFX.new(4242)
	var pool: Array = []
	var peak: int = 0
	for i in range(200):
		fx.muzzle(pool, Vector2(float(i % 17) * 3.0, float(i % 11) * -2.0), float((i * 37) % 360), 1.0)
		peak = maxi(peak, pool.size())
		fx.impact(pool, Vector2(float(i % 23) * -2.0, float(i % 7) * 3.0), "grape" if i % 4 == 0 else "round")
		peak = maxi(peak, pool.size())
	print("peak=%d" % peak)
	ok(peak <= CombatFX.MAX_PARTICLES, "200 muzzle + 200 impact never exceed the budget", "peak=%d" % peak)
	ok(peak == CombatFX.MAX_PARTICLES, "the probe fills the budget exactly", "peak=%d" % peak)
	ok(pool.size() == CombatFX.MAX_PARTICLES, "the probe pool ends full", "n=%d" % pool.size())
	ok(all_finite(pool), "the probe pool is all finite numbers", "")


func test_perf() -> void:
	var fx: RefCounted = CombatFX.new(808)
	var pool: Array = []
	for i in range(60):
		fx.muzzle(pool, Vector2(float(i), 0.0), float(i * 6))
		fx.impact(pool, Vector2(float(-i), 4.0), "round")
	var t0: int = Time.get_ticks_usec()
	for _f in range(120):
		fx.update(pool, 1.0 / 60.0)
	var us: float = float(Time.get_ticks_usec() - t0)
	print("MEASURE perf=%.0f us for 120 updates of %d particles (%.3f ms/frame)" % [
		us, pool.size(), us / 120.0 / 1000.0
	])
	ok(us / 120.0 < 250000.0, "120 updates stay far inside a frame budget", "%.3f ms/frame" % (us / 120.0 / 1000.0))


func _run() -> void:
	test_shape_and_determinism()
	test_muzzle()
	test_impact()
	test_budget()
	test_update()
	test_hint()
	test_tears_and_decals()
	test_sinking_and_disintegrate()
	test_budget_probe()
	test_perf()
	var total_us: float = float(Time.get_ticks_usec() - t_start)
	print("MEASURE suite=%.0f us" % total_us)
	ok(total_us < 5000000.0, "suite finishes under 5 s", "%.3f s" % (total_us / 1000000.0))
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
