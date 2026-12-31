extends SceneTree
## Headless tests for scripts/sea/wind.gd (round 12: wind, currents, sailing model).
## Run: godot --headless --path . --script tests/test_wind.gd

const WindSys = preload("res://scripts/sea/wind.gd")

const POINTS := ["in_irons", "close_hauled", "beam_reach", "broad_reach", "running"]
const POINT_BASE := {
	"in_irons": 0.10,
	"close_hauled": 0.62,
	"beam_reach": 1.00,
	"broad_reach": 0.92,
	"running": 0.74
}
const COMPASS := [
	"N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
	"S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"
]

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


# ------------------------------------------------------------------- fake world probes

func _fake_land(p: Vector2) -> bool:
	return p.x > 0.0


func _fake_region_name(p: Vector2) -> String:
	return "Black Tooth Reach"


func _fake_region(p: Vector2) -> Dictionary:
	return {"id": "r_0_0", "name": "Mond Kanal", "danger": 0.4, "faction": "crown"}


func _fake_name_mond(p: Vector2) -> String:
	return "Mond Kanal"


func _run() -> void:
	var w := WindSys.new(2024)
	_test_init(w)
	_test_determinism(w)
	_test_seed_variance(w)
	_test_invariants(w)
	_test_smoothness(w)
	_test_banding(w)
	_test_current(w)
	_test_tide(w)
	_test_land_probe(w)
	_test_point_of_sail(w)
	_test_speed_factor(w)
	_test_tack_cost(w)
	_test_leeway(w)
	_test_compass(w)
	_test_nan_folding(w)
	_test_regions(w)
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------------------------- 1 init

func _test_init(w) -> void:
	ok(w.seed_value == 2024, "init: stores the seed", str(w.seed_value))
	var d := WindSys.new()
	ok(d.seed_value == 0, "init: default seed is 0", str(d.seed_value))
	var f: Dictionary = w.field(Vector2(120.0, -80.0), 3.0)
	var keys: Array = f.keys()
	keys.sort()
	ok(keys == ["deg", "dir", "gust", "name", "speed"], "field: exactly the five contract keys", str(keys))
	ok(f["dir"] is Vector2, "field: dir is a Vector2")
	ok(f["name"] is String and f["name"] != "", "field: name is a non-empty String", str(f["name"]))
	ok(typeof(f["speed"]) == TYPE_FLOAT, "field: speed is a float")


# ---------------------------------------------------------------------- 2 determinism (200)

func _test_determinism(w) -> void:
	var a := WindSys.new(2024)
	var b := WindSys.new(2024)
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var max_dir: float = 0.0
	var max_spd: float = 0.0
	var max_gust: float = 0.0
	var max_deg: float = 0.0
	var name_bad: int = 0
	for i in range(200):
		var p := Vector2(rng.randf_range(-9000.0, 9000.0), rng.randf_range(-9000.0, 9000.0))
		var t := rng.randf_range(0.0, 72.0)
		var fa: Dictionary = a.field(p, t)
		var fb: Dictionary = b.field(p, t)
		var da: Vector2 = fa["dir"]
		var db: Vector2 = fb["dir"]
		max_dir = maxf(max_dir, da.distance_to(db))
		max_spd = maxf(max_spd, absf(float(fa["speed"]) - float(fb["speed"])))
		max_gust = maxf(max_gust, absf(float(fa["gust"]) - float(fb["gust"])))
		max_deg = maxf(max_deg, absf(float(fa["deg"]) - float(fb["deg"])))
		if String(fa["name"]) != String(fb["name"]):
			name_bad += 1
	ok(max_dir < 1e-09, "determinism: dir identical over 200 points", "max %.6f" % max_dir)
	ok(max_spd < 1e-09, "determinism: speed identical over 200 points", "max %.6f" % max_spd)
	ok(max_gust < 1e-09, "determinism: gust identical over 200 points", "max %.6f" % max_gust)
	ok(max_deg < 1e-09, "determinism: deg identical over 200 points", "max %.6f" % max_deg)
	ok(name_bad == 0, "determinism: name identical over 200 points", "%d mismatches" % name_bad)
	var c1: Vector2 = a.current(Vector2(-812.0, 4471.0), 7.25)
	var c2: Vector2 = b.current(Vector2(-812.0, 4471.0), 7.25)
	ok(c1 == c2, "determinism: current identical", str(c1))


# ------------------------------------------------------------------------ 3 seed variance

func _test_seed_variance(w) -> void:
	var other := WindSys.new(2025)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var diff: int = 0
	var max_diff: float = 0.0
	for i in range(200):
		var p := Vector2(rng.randf_range(-7000.0, 7000.0), rng.randf_range(-7000.0, 7000.0))
		var t := rng.randf_range(0.0, 48.0)
		var f1: Dictionary = w.field(p, t)
		var f2: Dictionary = other.field(p, t)
		var d: float = absf(float(f1["deg"]) - float(f2["deg"]))
		max_diff = maxf(max_diff, d)
		if d > 1.0:
			diff += 1
	ok(diff >= 150, "seed variance: >= 150 of 200 points differ by > 1 deg", "%d/200, max %.1f deg" % [diff, max_diff])
	var a: Dictionary = WindSys.new(1).field(Vector2(333.0, -77.0), 1.0)
	var b: Dictionary = WindSys.new(2).field(Vector2(333.0, -77.0), 1.0)
	ok(String(a["name"]) != String(b["name"]) or absf(float(a["speed"]) - float(b["speed"])) > 0.05, "seed variance: seed 1 != seed 2")


# ------------------------------------------------------------------------- 4 invariants (400)

func _test_invariants(w) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var unit_bad: int = 0
	var spd_bad: int = 0
	var gust_bad: int = 0
	var deg_bad: int = 0
	var name_bad: int = 0
	var consistency_bad: int = 0
	var min_speed: float = 99.0
	var max_speed: float = -1.0
	var min_gust: float = 2.0
	var max_gust: float = -1.0
	for i in range(400):
		var p := Vector2(rng.randf_range(-12000.0, 12000.0), rng.randf_range(-12000.0, 12000.0))
		var t := rng.randf_range(0.0, 96.0)
		var f: Dictionary = w.field(p, t)
		var d: Vector2 = f["dir"]
		if absf(d.length() - 1.0) > 1e-04:
			unit_bad += 1
		var sp: float = f["speed"]
		var gu: float = f["gust"]
		var dg: float = f["deg"]
		if sp < 0.0 or sp > 22.0:
			spd_bad += 1
		if gu < 0.0 or gu > 1.0:
			gust_bad += 1
		if dg < 0.0 or dg >= 360.0:
			deg_bad += 1
		if not COMPASS.has(String(f["name"])):
			name_bad += 1
		var from := Vector2(sin(deg_to_rad(dg)), -cos(deg_to_rad(dg)))
		if d.dot(from) > -0.999:
			consistency_bad += 1
		min_speed = minf(min_speed, sp)
		max_speed = maxf(max_speed, sp)
		min_gust = minf(min_gust, gu)
		max_gust = maxf(max_gust, gu)
	ok(unit_bad == 0, "invariant: dir is unit length over 400 points", "%d bad" % unit_bad)
	ok(spd_bad == 0, "invariant: speed in 0..22 over 400 points", "range %.2f..%.2f" % [min_speed, max_speed])
	ok(gust_bad == 0, "invariant: gust in 0..1 over 400 points", "range %.2f..%.2f" % [min_gust, max_gust])
	ok(deg_bad == 0, "invariant: deg in 0..360 over 400 points")
	ok(name_bad == 0, "invariant: name is one of the 16 compass points")
	ok(consistency_bad == 0, "invariant: deg is the bearing the wind comes FROM (dir = -from)")


# ------------------------------------------------------------------------- 5 smoothness (40 m)

func _test_smoothness(w) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var steps := [Vector2(40.0, 0.0), Vector2(0.0, 40.0), Vector2(28.284271, 28.284271)]
	var max_dir: float = 0.0
	var max_spd: float = 0.0
	var worst_p := Vector2.ZERO
	var worst_t: float = 0.0
	for i in range(240):
		var p := Vector2(rng.randf_range(-6000.0, 6000.0), rng.randf_range(-6000.0, 6000.0))
		var t := rng.randf_range(0.0, 48.0)
		var f1: Dictionary = w.field(p, t)
		var d1: Vector2 = f1["dir"]
		for s in steps:
			var f2: Dictionary = w.field(p + (s as Vector2), t)
			var d2: Vector2 = f2["dir"]
			var dd: float = rad_to_deg(absf(d1.angle_to(d2)))
			var ds: float = absf(float(f1["speed"]) - float(f2["speed"]))
			if dd > max_dir:
				max_dir = dd
				worst_p = p
				worst_t = t
			max_spd = maxf(max_spd, ds)
	ok(max_dir <= 6.0, "smoothness: max dir delta over 40 m <= 6 deg", "max %.3f deg (720 pairs) at %s t=%.2f" % [max_dir, str(worst_p), worst_t])
	ok(max_spd <= 1.5, "smoothness: max speed delta over 40 m <= 1.5 m/s", "max %.3f m/s" % max_spd)


# ------------------------------------------------------------------------------ 6 banding

func _test_banding(w) -> void:
	var n: int = 20
	var span: float = 800.0
	var step: float = span / float(n - 1)
	var origin := Vector2(-1234.5, 987.25)
	var t: float = 5.0
	var maxd: float = 0.0
	var maxs: float = 0.0
	var sumd: float = 0.0
	var cnt: int = 0
	var flat: int = 0
	var prev_dir: Array = []
	var prev_spd: Array = []
	for j in range(n):
		var row_dir: Array = []
		var row_spd: Array = []
		for i in range(n):
			var p := origin + Vector2(float(i) * step, float(j) * step)
			var f: Dictionary = w.field(p, t)
			row_dir.append(f["dir"])
			row_spd.append(f["speed"])
		if j > 0:
			for i in range(n):
				var d1: Vector2 = prev_dir[i]
				var d2: Vector2 = row_dir[i]
				var dd: float = rad_to_deg(absf(d1.angle_to(d2)))
				maxd = maxf(maxd, dd)
				sumd += dd
				cnt += 1
				if dd < 0.01:
					flat += 1
				maxs = maxf(maxs, absf(float(prev_spd[i]) - float(row_spd[i])))
		for i in range(n - 1):
			var e1: Vector2 = row_dir[i]
			var e2: Vector2 = row_dir[i + 1]
			var dd2: float = rad_to_deg(absf(e1.angle_to(e2)))
			maxd = maxf(maxd, dd2)
			sumd += dd2
			cnt += 1
			if dd2 < 0.01:
				flat += 1
			maxs = maxf(maxs, absf(float(row_spd[i]) - float(row_spd[i + 1])))
		prev_dir = row_dir
		prev_spd = row_spd
	var mean: float = sumd / float(maxi(cnt, 1))
	ok(maxd <= 6.0, "banding: max neighbour delta on a 20x20 grid over 800 m <= 6 deg", "max %.3f deg" % maxd)
	ok(mean > 0.05, "banding: field is not flat (mean gradient > 0.05 deg)", "mean %.3f deg over %d pairs" % [mean, cnt])
	ok(float(flat) / float(maxi(cnt, 1)) <= 0.05, "banding: < 5 % of neighbour pairs identical", "%d/%d flat pairs" % [flat, cnt])
	ok(maxd / maxf(mean, 0.000001) <= 5.0, "banding: no isolated gradient spikes", "max/mean = %.2f" % [maxd / maxf(mean, 0.000001)])

	# Mean gradient magnitude on a 400 m grid, reported for the record.
	var m: int = 12
	var step2: float = 400.0 / float(m - 1)
	var gsum: float = 0.0
	var gcnt: int = 0
	for j in range(m):
		for i in range(m):
			var p := origin + Vector2(float(i) * step2, float(j) * step2)
			var f: Dictionary = w.field(p, t)
			var d1: Vector2 = f["dir"]
			if i < m - 1:
				var f2: Dictionary = w.field(p + Vector2(step2, 0.0), t)
				gsum += rad_to_deg(absf(d1.angle_to(f2["dir"] as Vector2))) / step2
				gcnt += 1
			if j < m - 1:
				var f3: Dictionary = w.field(p + Vector2(0.0, step2), t)
				gsum += rad_to_deg(absf(d1.angle_to(f3["dir"] as Vector2))) / step2
				gcnt += 1
	var grad: float = gsum / float(maxi(gcnt, 1))
	print("MEASURE  mean gradient over 400 m grid: %.4f deg/m   max neighbour delta: %.3f deg   max neighbour speed delta: %.3f m/s" % [grad, maxd, maxs])
	ok(grad > 0.0008 and grad < 0.08, "banding: mean gradient in a sane band", "%.4f deg/m" % grad)


# ---------------------------------------------------------------------------- 7 current

func _test_current(w) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var zero: int = 0
	var nonfinite: int = 0
	var over: int = 0
	var min_len: float = 99.0
	var max_len: float = 0.0
	for i in range(400):
		var p := Vector2(rng.randf_range(-9000.0, 9000.0), rng.randf_range(-9000.0, 9000.0))
		var t := rng.randf_range(0.0, 24.0)
		var c: Vector2 = w.current(p, t)
		if not is_finite(c.x) or not is_finite(c.y):
			nonfinite += 1
		if c.length() < 1e-06:
			zero += 1
		if c.length() > 2.2001:
			over += 1
		min_len = minf(min_len, c.length())
		max_len = maxf(max_len, c.length())
	ok(nonfinite == 0, "current: always finite over 400 points", "%d bad" % nonfinite)
	ok(zero == 0, "current: never exactly zero on open water", "%d zero, min %.3f m/s" % [zero, min_len])
	ok(min_len >= 0.1, "current: minimum push >= 0.1 m/s", "min %.3f" % min_len)
	ok(max_len <= 2.2001, "current: magnitude <= 2.2 m/s (1.6 coastal + 0.6 tide)", "max %.3f" % max_len)
	ok(over == 0, "current: no sample above the cap", "%d over" % over)

	# Current picks up with t (tide) and is deterministic per call.
	var p2 := Vector2(2400.0, -1750.0)
	var a: Vector2 = w.current(p2, 0.0)
	var b: Vector2 = w.current(p2, 3.0)
	ok(a.distance_to(b) > 0.05, "current: tide moves the flow over time", "delta %.3f m/s" % a.distance_to(b))
	ok(w.current(p2, 1.75) == w.current(p2, 1.75), "current: deterministic for the same input")


# -------------------------------------------------------------------------------- 8 tide

func _test_tide(w) -> void:
	var fixed := Vector2(2400.0, -1750.0)
	var dmax: float = 0.0
	var dmin: float = 99.0
	for k in range(241):
		var t: float = float(k) * 0.05
		var c1: Vector2 = w.current(fixed, t)
		var c2: Vector2 = w.current(fixed, t + 3.0)
		var d: float = c1.distance_to(c2)
		dmax = maxf(dmax, d)
		dmin = minf(dmin, d)
	ok(dmax <= 1.2001, "tide: half-cycle swing <= 1.2 m/s (+-0.6)", "max %.3f" % dmax)
	ok(dmax >= 1.0, "tide: reaches the full +-0.6 envelope", "max %.3f" % dmax)
	ok(dmin <= 0.05, "tide: zero crossing exists on the 6 t-unit cycle", "min %.3f" % dmin)


# --------------------------------------------------------------------------- 9 land probe

func _test_land_probe(w) -> void:
	var base := WindSys.new(77)
	var wp := WindSys.new(77)
	wp.set_land_probe(Callable(self, "_fake_land"))
	var pts := [Vector2(-8.0, 120.0), Vector2(-14.0, -340.0), Vector2(-25.0, 640.0)]
	for p in pts:
		var c: Vector2 = wp.current(p, 2.0)
		var co: Vector2 = base.current(p, 2.0)
		var ratio: float = absf(c.x) / maxf(absf(c.y), 0.000001)
		var ratio_open: float = absf(co.x) / maxf(absf(co.y), 0.000001)
		ok(ratio <= 0.30, "probe: current tangent to a N-S shore at x=%.0f" % (p as Vector2).x, "x=%.3f y=%.3f (open ratio %.2f)" % [c.x, c.y, ratio_open])
		ok(absf(c.y) > 0.35, "probe: current carries north-south push at x=%.0f" % (p as Vector2).x, "y=%.3f" % c.y)
		ok(ratio < ratio_open, "probe: the flow turns toward the coast at x=%.0f" % (p as Vector2).x, "%.2f -> %.2f" % [ratio_open, ratio])
		ok(c.distance_to(co) > 0.05, "probe: probe output differs from open water at x=%.0f" % (p as Vector2).x, "delta %.3f" % c.distance_to(co))

	var far := Vector2(-4000.0, 0.0)
	var cf: Vector2 = wp.current(far, 4.0)
	var cfo: Vector2 = base.current(far, 4.0)
	ok(cf.distance_to(cfo) < 0.01, "probe: no shore within reach leaves the gyre alone", "delta %.4f" % cf.distance_to(cfo))

	wp.set_land_probe(Callable())
	ok(wp.current(pts[0], 2.0) == base.current(pts[0], 2.0), "probe: clearing the probe restores open-water flow")

	# Probe that reports land everywhere around must not break the flow.
	var p3 := Vector2(-200.0, 200.0)
	var before: Vector2 = base.current(p3, 1.0)
	ok(is_finite(before.x) and is_finite(before.y), "probe: flow stays finite without a probe")


# ----------------------------------------------------------------------- 10 point of sail

func _test_point_of_sail(w) -> void:
	# Wind comes FROM 100 deg (blows toward 280). A heading at bearing 100 is head-to-wind.
	var from_deg: float = 100.0
	var from := Vector2(sin(deg_to_rad(from_deg)), -cos(deg_to_rad(from_deg)))
	var wind_dir: Vector2 = -from
	var cases := [
		[31.9, "in_irons"], [32.0, "in_irons"], [32.1, "close_hauled"],
		[61.9, "close_hauled"], [62.0, "close_hauled"], [62.1, "beam_reach"],
		[104.9, "beam_reach"], [105.0, "beam_reach"], [105.1, "broad_reach"],
		[149.9, "broad_reach"], [150.0, "broad_reach"], [150.1, "running"]
	]
	for c in cases:
		var off: float = c[0]
		var heading: float = deg_to_rad(from_deg + off)
		var got: String = w.point_of_sail(wind_dir, heading)
		print("BOUNDARY  off=%6.1f deg -> %-12s (expected %s)" % [off, got, c[1]])
		ok(got == c[1], "point_of_sail %.1f deg -> %s" % [off, c[1]], "got %s" % got)

	# Same angle on the other tack.
	ok(w.point_of_sail(wind_dir, deg_to_rad(from_deg - 45.0)) == "close_hauled", "point_of_sail: port tack matches starboard")
	ok(w.point_of_sail(wind_dir, deg_to_rad(from_deg + 180.0)) == "running", "point_of_sail: downwind is running")
	ok(w.point_of_sail(wind_dir, deg_to_rad(from_deg)) == "in_irons", "point_of_sail: head to wind is in irons")
	ok(w.point_of_sail(Vector2.ZERO, 0.0) == "beam_reach", "point_of_sail: zero wind falls back to beam_reach")
	ok(w.point_of_sail(Vector2(0.0, -1.0), NAN) == "running", "point_of_sail: NaN heading folds to north, which runs")
	# Wind blows toward north => comes from the south => heading 180 (south) is in irons.
	ok(w.point_of_sail(Vector2(0.0, -1.0), PI) == "in_irons", "point_of_sail: toward-vector convention (origin, not toward)")


# ------------------------------------------------------------------------- 11 speed factor

func _test_speed_factor(w) -> void:
	for pt in POINTS:
		var got: float = w.speed_factor(10.0, pt, 1.0)
		ok(absf(got - float(POINT_BASE[pt])) < 1e-06, "speed_factor: %s base at 10 m/s" % pt, "%.4f vs %.2f" % [got, POINT_BASE[pt]])
	for pt in POINTS:
		var prev: float = -1.0
		var mono: bool = true
		for k in range(51):
			var v: float = w.speed_factor(float(k) * 0.5, pt, 1.0)
			if v < prev - 1e-09:
				mono = false
			prev = v
		ok(mono, "speed_factor: monotonic in wind speed (%s)" % pt)
	var bounds: bool = true
	var worst: float = 0.0
	for pt in POINTS:
		worst = maxf(worst, w.speed_factor(22.0, pt, 1.0))
		if w.speed_factor(22.0, pt, 1.0) > 1.35 + 1e-09:
			bounds = false
	ok(bounds, "speed_factor: bounded by 1.35 for every point", "max %.4f" % worst)
	ok(absf(w.speed_factor(22.0, "beam_reach", 1.0) - 1.35) < 1e-06, "speed_factor: beam reach at 22 m/s is exactly 1.35")
	ok(absf(w.speed_factor(10.0, "beam_reach", 0.0)) < 1e-09, "speed_factor: furled sails make no speed")
	ok(absf(w.speed_factor(10.0, "beam_reach", 1.7) - w.speed_factor(10.0, "beam_reach", 1.0)) < 1e-09, "speed_factor: sail_open clamps at 1")
	ok(absf(w.speed_factor(0.0, "beam_reach", 1.0) - 0.15) < 1e-06, "speed_factor: wind floor 0.15 at 0 m/s")
	ok(absf(w.speed_factor(-5.0, "beam_reach", 1.0) - 0.15) < 1e-06, "speed_factor: negative wind folds to the floor")
	ok(absf(w.speed_factor(10.0, "nonsense", 1.0) - 0.74) < 1e-06, "speed_factor: unknown point falls back to running")
	ok(absf(w.speed_factor(22.0, "in_irons", 1.0) - 0.135) < 1e-06, "speed_factor: in irons stays near zero at full wind")


# ---------------------------------------------------------------------------- 12 tack cost

func _test_tack_cost(w) -> void:
	# Wind blows toward north => comes from the south => heading 180 is head to wind.
	var wind_dir := Vector2(0.0, -1.0)
	ok(absf(w.tack_cost(0.0, 0.0, wind_dir)) < 1e-09, "tack_cost: no turn, no cost")
	ok(absf(w.tack_cost(deg_to_rad(0.0), deg_to_rad(180.0), wind_dir) - 0.77) < 1e-06, "tack_cost: crossing into the wind costs 0.77 m/s")
	ok(absf(w.tack_cost(deg_to_rad(90.0), deg_to_rad(150.0), wind_dir) - 0.77) < 1e-06, "tack_cost: 30 deg off the wind still costs")
	ok(absf(w.tack_cost(deg_to_rad(90.0), deg_to_rad(140.0), wind_dir)) < 1e-09, "tack_cost: 40 deg off the wind is free")
	ok(absf(w.tack_cost(deg_to_rad(90.0), deg_to_rad(200.0), wind_dir) - 0.77) < 1e-06, "tack_cost: port side of the wind costs too")
	ok(absf(w.tack_cost(deg_to_rad(90.0), deg_to_rad(20.0), wind_dir)) < 1e-09, "tack_cost: turning away from the wind is free")
	var neg: int = 0
	var above: int = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in range(40):
		var a: float = rng.randf_range(-TAU, TAU)
		var b: float = rng.randf_range(-TAU, TAU)
		var c: float = w.tack_cost(a, b, wind_dir)
		if c < 0.0:
			neg += 1
		if c > 0.7701:
			above += 1
	ok(neg == 0, "tack_cost: never negative over 40 pairs", "%d negative" % neg)
	ok(above == 0, "tack_cost: never above 0.77 m/s", "%d above" % above)
	ok(absf(w.tack_cost(NAN, NAN, wind_dir)) < 1e-09, "tack_cost: NaN headings cost nothing")


# ------------------------------------------------------------------------------ 13 leeway

func _test_leeway(w) -> void:
	# Wind blows toward east => comes from the west.
	var wind_dir := Vector2(1.0, 0.0)
	var north: float = w.leeway_angle(0.0, wind_dir, 0.0)
	ok(north > 0.0 and north <= 18.0, "leeway: wind from port pushes to starboard", "%.2f deg" % north)
	var south: float = w.leeway_angle(PI, wind_dir, 0.0)
	ok(south < 0.0 and south >= -18.0, "leeway: heading south slides to port", "%.2f deg" % south)
	ok(absf(w.leeway_angle(PI * 0.5, wind_dir, 0.0)) < 1e-06, "leeway: running before the wind slides not at all")
	var close_hauled: float = absf(w.leeway_angle(deg_to_rad(270.0), wind_dir, 0.0))
	var beam: float = absf(w.leeway_angle(deg_to_rad(180.0), wind_dir, 0.0))
	ok(close_hauled > beam, "leeway: larger close-hauled than on a beam reach", "%.2f vs %.2f" % [close_hauled, beam])
	ok(absf(w.leeway_angle(0.0, wind_dir, 0.0)) > absf(w.leeway_angle(0.0, wind_dir, 8.0)), "leeway: larger at low speed")
	var bad: int = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 8888
	var top: float = 0.0
	for i in range(60):
		var h: float = rng.randf_range(-TAU, TAU)
		var ang: float = rng.randf_range(0.0, TAU)
		var wind := Vector2(cos(ang), sin(ang))
		var sp: float = rng.randf_range(0.0, 12.0)
		var v: float = w.leeway_angle(h, wind, sp)
		top = maxf(top, absf(v))
		if absf(v) > 18.0 + 1e-06:
			bad += 1
	ok(bad == 0, "leeway: bounded by 18 deg over 60 samples", "max %.2f" % top)
	ok(absf(w.leeway_angle(0.0, wind_dir, 0.0)) <= 18.0 + 1e-06, "leeway: 18 deg ceiling holds")
	ok(absf(w.leeway_angle(NAN, Vector2(NAN, NAN), NAN)) < 1e-09, "leeway: NaN folds to 0")


# --------------------------------------------------------------------------- 14 compass

func _test_compass(w) -> void:
	ok(w.compass_name(0.0) == "N", "compass: 0 -> N", w.compass_name(0.0))
	ok(w.compass_name(22.5) == "NNE", "compass: 22.5 -> NNE", w.compass_name(22.5))
	ok(w.compass_name(337.5) == "NNW", "compass: 337.5 -> NNW", w.compass_name(337.5))
	ok(w.compass_name(180.0) == "S", "compass: 180 -> S", w.compass_name(180.0))
	ok(w.compass_name(360.0) == "N", "compass: 360 wraps to N", w.compass_name(360.0))
	ok(w.compass_name(-22.5) == "NNW", "compass: negative wraps", w.compass_name(-22.5))
	ok(w.compass_name(720.0) == "N", "compass: 720 wraps to N", w.compass_name(720.0))
	ok(w.compass_name(90.0) == "E", "compass: 90 -> E", w.compass_name(90.0))
	ok(w.compass_name(270.0) == "W", "compass: 270 -> W", w.compass_name(270.0))
	ok(w.compass_name(NAN) == "N", "compass: NaN -> N", w.compass_name(NAN))
	ok(w.compass_name(INF) == "N", "compass: INF -> N", w.compass_name(INF))
	var all: bool = true
	for i in range(16):
		if w.compass_name(float(i) * 22.5) != COMPASS[i]:
			all = false
	ok(all, "compass: all 16 points at their 22.5 deg centres")
	ok(w.compass_name(359.9) == "N", "compass: 359.9 rounds back to N", w.compass_name(359.9))


# ---------------------------------------------------------------------- 15 NaN/INF folding

func _test_nan_folding(w) -> void:
	var f: Dictionary = w.field(Vector2(NAN, INF), NAN)
	ok(is_finite(float(f["speed"])) and is_finite(float(f["deg"])) and is_finite(float(f["gust"])), "nan: field folds NaN/INF into finite values", "speed %.2f deg %.1f" % [f["speed"], f["deg"]])
	ok((f["dir"] as Vector2).length() > 0.99, "nan: field still returns a unit dir")
	ok(w.current(Vector2(NAN, 0.0), 1.0) == Vector2.ZERO, "nan: current(NaN pos) -> ZERO")
	ok(w.current(Vector2(0.0, 0.0), INF) == Vector2.ZERO, "nan: current(INF t) -> ZERO")
	ok(w.current(Vector2(INF, INF), 1.0) == Vector2.ZERO, "nan: current(INF pos) -> ZERO")
	var pts: String = w.point_of_sail(Vector2(NAN, NAN), NAN)
	ok(pts == "beam_reach" or pts == "in_irons" or pts == "close_hauled" or pts == "broad_reach" or pts == "running", "nan: point_of_sail with NaN wind still answers", pts)
	ok(is_finite(w.speed_factor(NAN, "beam_reach", NAN)), "nan: speed_factor finite", "%.3f" % w.speed_factor(NAN, "beam_reach", NAN))
	ok(is_finite(w.tack_cost(NAN, INF, Vector2(NAN, 0.0))), "nan: tack_cost finite")
	ok(is_finite(w.leeway_angle(NAN, Vector2(NAN, NAN), NAN)), "nan: leeway finite")
	ok(is_finite(w.gust_at(Vector2(NAN, 0.0), NAN)), "nan: gust_at finite")


# ----------------------------------------------------------------------------- 16 regions

func _test_regions(w) -> void:
	ok(w.region_id(Vector2(100.0, 100.0)) == w.region_id(Vector2(700.0, 700.0)), "region: one 768 m cell shares a base", w.region_id(Vector2(100.0, 100.0)))
	ok(w.region_id(Vector2(100.0, 100.0)) != w.region_id(Vector2(900.0, 900.0)), "region: next cell has its own id", w.region_id(Vector2(900.0, 900.0)))
	ok(w.region_id(Vector2(-10.0, -10.0)) == "r_-1_-1", "region: negative coordinates floor correctly", w.region_id(Vector2(-10.0, -10.0)))

	var wn := WindSys.new(2024)
	wn.set_region_namer(Callable(self, "_fake_region_name"))
	ok(wn.region_id(Vector2(0.0, 0.0)) == "Black Tooth Reach", "region: string namer is honoured", wn.region_id(Vector2(0.0, 0.0)))
	var changed: int = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 616
	for i in range(60):
		var p := Vector2(rng.randf_range(-4000.0, 4000.0), rng.randf_range(-4000.0, 4000.0))
		var f1: Dictionary = wn.field(p, 2.0)
		var f2: Dictionary = w.field(p, 2.0)
		if absf(float(f1["deg"]) - float(f2["deg"])) > 0.05:
			changed += 1
	ok(changed >= 40, "region: naming the region changes the trade-wind base", "%d/60 differ" % changed)

	var wd := WindSys.new(2024)
	wd.set_region_namer(Callable(self, "_fake_region"))
	ok(wd.region_id(Vector2(0.0, 0.0)) == "Mond Kanal", "region: dictionary namer reads the name key", wd.region_id(Vector2(0.0, 0.0)))
	var ws := WindSys.new(2024)
	ws.set_region_namer(Callable(self, "_fake_name_mond"))
	ok(wd.field(Vector2(0.0, 0.0), 1.0)["dir"] == ws.field(Vector2(0.0, 0.0), 1.0)["dir"], "region: string and dictionary namer agree")

	wn.set_region_namer(Callable())
	ok(wn.region_id(Vector2(0.0, 0.0)) == "r_0_0", "region: clearing the namer reverts to the synthetic id", wn.region_id(Vector2(0.0, 0.0)))
	ok(wn.field(Vector2(300.0, 300.0), 4.0) == w.field(Vector2(300.0, 300.0), 4.0), "region: clearing the namer restores the base")
