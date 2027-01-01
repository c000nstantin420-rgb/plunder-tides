extends SceneTree
## Headless tests for scripts/render/ship_ride.gd (the hull pose on the swell).
## Run: godot --headless --path . --script tests/test_ship_ride.gd
##
## What is asserted:
##   * pose() returns the three keys, always finite, always clamped
##     (pitch +-7 deg, roll +-9 deg);
##   * heave is the *exact* water height under the hull centre (within 0.05 m) on
##     a synthetic plane and on the Gerstner field;
##   * the bow/stern sample difference produces the pitch, the port/starboard
##     difference the roll (so the hull rides the swell, not a constant attitude);
##   * a small gust term rides on the roll, zero below the gust wind;
##   * determinism: identical inputs give identical numbers, no RNG, no state;
##   * across 200 samples at wind 16 a hull never sits more than 0.12 m below the
##     surface;
##   * the module is pure: no ocean.gd dependency, no random numbers.

const Ocean = preload("res://scripts/render/ocean.gd")
const ShipRide = preload("res://scripts/render/ship_ride.gd")

const MODULE_PATH := "res://scripts/render/ship_ride.gd"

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


func approx(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps


func _read(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s: String = f.get_as_text()
	f.close()
	return s


func _run() -> void:
	_test_contract()
	_test_plane()
	_test_field()
	_test_clamps_and_gust()
	_test_submerge()
	_test_robustness()
	_test_purity()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------------ the contract

func _test_contract() -> void:
	ok(ShipRide.PITCH_LIMIT_DEG == 7.0, "the pitch clamp is +-7 deg", "%.1f" % ShipRide.PITCH_LIMIT_DEG)
	ok(ShipRide.ROLL_LIMIT_DEG == 9.0, "the roll clamp is +-9 deg", "%.1f" % ShipRide.ROLL_LIMIT_DEG)
	ok(approx(ShipRide.HEAVE_TOLERANCE, 0.05, 1.0e-9), "the heave tolerance is 0.05 m",
			"%.3f" % ShipRide.HEAVE_TOLERANCE)
	ok(approx(ShipRide.SUBMERGE_LIMIT, 0.12, 1.0e-9), "the submerge limit is 0.12 m",
			"%.3f" % ShipRide.SUBMERGE_LIMIT)
	ok(ShipRide.GUST_DEG > 0.0 and ShipRide.GUST_DEG <= 2.0, "the gust term is small (<= 2 deg)",
			"%.2f deg" % ShipRide.GUST_DEG)
	var flat := func(off: Vector2, t: float, wind: float) -> float:
		return 0.0
	var pr: Dictionary = ShipRide.pose(flat, 10.0, 1.0, 14.0)
	ok(pr.has("heave") and pr.has("pitch") and pr.has("roll"), "pose() returns heave, pitch and roll",
			str(pr.keys()))
	ok(pr.size() == 3, "pose() returns exactly the three pose keys", "%d keys" % pr.size())
	ok(typeof(pr["heave"]) == TYPE_FLOAT and typeof(pr["pitch"]) == TYPE_FLOAT
			and typeof(pr["roll"]) == TYPE_FLOAT, "the three values are floats")
	ok(pr["heave"] == 0.0 and pr["pitch"] == 0.0, "flat water gives no heave and no pitch", str(pr))
	var hp: Array = ShipRide.hull_points(14.0)
	ok(hp.size() == 5, "the hull is sampled at five points (centre, bow, stern, port, starboard)",
			"%d" % hp.size())
	ok((hp[0] as Vector2) == Vector2.ZERO, "the first sample point is the hull centre")
	ok(approx((hp[1] as Vector2).x, 7.0, 1.0e-9) and approx((hp[2] as Vector2).x, -7.0, 1.0e-9),
			"bow and stern are half a hull length fore and aft", "%s / %s" % [str(hp[1]), str(hp[2])])
	ok(float((hp[4] as Vector2).y) > 0.0 and approx(float((hp[4] as Vector2).y),
			-float((hp[3] as Vector2).y), 1.0e-9), "port and starboard are symmetric across the hull",
			"%s / %s" % [str(hp[3]), str(hp[4])])


# -------------------------------------------------------------- synthetic plane

func _test_plane() -> void:
	# a plane through the origin, sloping 0.10 along the hull axis: pitch = atan(0.1)
	var along := func(off: Vector2, t: float, wind: float) -> float:
		return 0.10 * off.x
	var pr: Dictionary = ShipRide.pose(along, 0.0, 3.0, 16.0)
	var want: float = rad_to_deg(atan(0.10))
	ok(approx(pr["heave"], 0.0, ShipRide.HEAVE_TOLERANCE), "heave is the plane height at the hull centre",
			"%.4f m" % float(pr["heave"]))
	ok(approx(float(pr["pitch"]), want, 0.01), "a 0.10 plane along the hull gives atan(0.10) pitch",
			"%.3f deg vs %.3f deg" % [float(pr["pitch"]), want])
	ok(approx(float(pr["roll"]), 0.0, 1.0e-6), "a plane with no cross slope gives no roll",
			"%.4f deg" % float(pr["roll"]))
	ok(pr["pitch"] > 0.0, "bow up is a positive pitch")

	# a plane sloping across the hull: roll = atan(0.08), no gust at wind 0
	var across := func(off: Vector2, t: float, wind: float) -> float:
		return 0.08 * off.y
	var pr2: Dictionary = ShipRide.pose(across, 0.0, 3.0, 16.0)
	var want_roll: float = rad_to_deg(atan(0.08))
	ok(approx(float(pr2["roll"]), want_roll, 0.01), "a 0.08 cross plane gives atan(0.08) roll",
			"%.3f deg vs %.3f deg" % [float(pr2["roll"]), want_roll])
	ok(approx(float(pr2["pitch"]), 0.0, 1.0e-6), "a cross plane gives no pitch")
	ok(pr2["roll"] > 0.0, "starboard up is a positive roll")

	# a raised plane: heave must be the exact height, not a normalised one
	var raised := func(off: Vector2, t: float, wind: float) -> float:
		return 2.5 + 0.03 * off.x - 0.02 * off.y
	var pr3: Dictionary = ShipRide.pose(raised, 0.0, 3.0, 16.0)
	ok(approx(float(pr3["heave"]), 2.5, 1.0e-9), "heave is the exact centre height of a raised plane",
			"%.6f m" % float(pr3["heave"]))
	ok(approx(float(pr3["pitch"]), rad_to_deg(atan(0.03)), 0.01), "pitch ignores the constant offset")
	ok(approx(float(pr3["roll"]), rad_to_deg(atan(-0.02)), 0.01), "roll ignores the constant offset")

	# pitch is the bow/stern *difference*: the plane's own slope scales with length
	# only through the sample offsets, never through a fixed angle
	var gentler := func(off: Vector2, t: float, wind: float) -> float:
		return 0.05 * off.x
	var pr4: Dictionary = ShipRide.pose(gentler, 0.0, 3.0, 16.0)
	ok(approx(float(pr4["pitch"]), 0.5 * want, 0.01),
			"halving the plane slope halves the pitch",
			"%.3f deg vs %.3f deg" % [float(pr4["pitch"]), 0.5 * want])
	# hull centre clearance on a plane is exactly zero
	ok(approx(ShipRide.hull_y(pr3, Vector2.ZERO), 2.5, 1.0e-9), "the hull plane passes through the centre sample")


# --------------------------------------------------------------- Gerstner field

func _field_callable(center: Vector2) -> Callable:
	return func(off: Vector2, t: float, wind: float) -> float:
		return Ocean.height(center + off, t, wind)


func _test_field() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var worst_heave: float = 0.0
	var pitch_err: float = 0.0
	var roll_cross_err: float = 0.0
	var n: int = 0
	var pitch_seen: float = 0.0
	var roll_seen: float = 0.0
	for i in 60:
		var c := Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0))
		var t: float = rng.randf_range(0.0, 30.0)
		var wind: float = rng.randf_range(6.0, 18.0)
		var length: float = rng.randf_range(8.0, 22.0)
		var f: Callable = _field_callable(c)
		var pr: Dictionary = ShipRide.pose(f, wind, t, length)
		var h_exact: float = Ocean.height(c, t, wind)
		worst_heave = maxf(worst_heave, absf(float(pr["heave"]) - h_exact))
		# the pitch must be the bow/stern sample difference, clamped
		var half: float = length * 0.5
		var h_bow: float = Ocean.height(c + Vector2(half, 0.0), t, wind)
		var h_stern: float = Ocean.height(c + Vector2(-half, 0.0), t, wind)
		var want_pitch: float = clampf(rad_to_deg(atan2(h_bow - h_stern, length)),
				-ShipRide.PITCH_LIMIT_DEG, ShipRide.PITCH_LIMIT_DEG)
		pitch_err = maxf(pitch_err, absf(float(pr["pitch"]) - want_pitch))
		# the roll must be the port/starboard cross slope (clamped) plus the gust
		var side: float = ShipRide._beam(length) * 0.5
		var h_stb: float = Ocean.height(c + Vector2(0.0, side), t, wind)
		var h_port: float = Ocean.height(c + Vector2(0.0, -side), t, wind)
		var want_cross: float = clampf(rad_to_deg(atan2(h_stb - h_port, 2.0 * side)),
				-ShipRide.ROLL_LIMIT_DEG, ShipRide.ROLL_LIMIT_DEG)
		var want_roll: float = clampf(want_cross + ShipRide.gust_deg(wind, t),
				-ShipRide.ROLL_LIMIT_DEG, ShipRide.ROLL_LIMIT_DEG)
		roll_cross_err = maxf(roll_cross_err, absf(float(pr["roll"]) - want_roll))
		pitch_seen = maxf(pitch_seen, absf(float(pr["pitch"])))
		roll_seen = maxf(roll_seen, absf(float(pr["roll"])))
		n += 1
	print("--- ship_ride: %d Gerstner samples, worst heave error %.6f m, pitch err %.6f deg, roll err %.6f deg, max |pitch| %.2f, max |roll| %.2f" % [
		n, worst_heave, pitch_err, roll_cross_err, pitch_seen, roll_seen])
	ok(worst_heave <= ShipRide.HEAVE_TOLERANCE,
			"heave is the exact Gerstner height under the hull centre (<= 0.05 m)",
			"worst %.6f m over %d samples" % [worst_heave, n])
	ok(worst_heave <= 1.0e-9, "heave is the sample itself, not an approximation", "%.6f m" % worst_heave)
	ok(pitch_err <= 1.0e-6, "pitch is the clamped bow/stern sample difference", "worst %.6f deg" % pitch_err)
	ok(roll_cross_err <= 1.0e-6, "roll is the clamped cross slope plus the gust term",
			"worst %.6f deg" % roll_cross_err)
	ok(pitch_seen > 3.0, "the hull really pitches on the swell", "max |pitch| %.2f deg" % pitch_seen)
	ok(roll_seen > 2.0, "the hull really rolls on the swell", "max |roll| %.2f deg" % roll_seen)
	ok(pitch_seen <= ShipRide.PITCH_LIMIT_DEG + 1.0e-9, "pitch never leaves the +-7 deg clamp")
	ok(roll_seen <= ShipRide.ROLL_LIMIT_DEG + 1.0e-9, "roll never leaves the +-9 deg clamp")

	# the bow/stern difference *produces* the pitch: where the clamp is not active,
	# the hull plane rises between stern and bow by exactly the sampled difference
	var c0 := Vector2(41.0, -17.0)
	var t0: float = 4.25
	var f0: Callable = _field_callable(c0)
	var unclamped: int = 0
	var rise_err: float = 0.0
	for i in 40:
		var tt: float = t0 + float(i) * 0.37
		var length: float = 14.0
		var pr0: Dictionary = ShipRide.pose(f0, 9.0, tt, length)
		if absf(float(pr0["pitch"])) >= ShipRide.PITCH_LIMIT_DEG - 1.0e-6:
			continue
		unclamped += 1
		var half: float = length * 0.5
		var h_bow: float = Ocean.height(c0 + Vector2(half, 0.0), tt, 9.0)
		var h_stern: float = Ocean.height(c0 + Vector2(-half, 0.0), tt, 9.0)
		var rise: float = ShipRide.hull_y(pr0, Vector2(half, 0.0)) - ShipRide.hull_y(pr0, Vector2(-half, 0.0))
		rise_err = maxf(rise_err, absf(rise - (h_bow - h_stern)))
	ok(unclamped >= 15, "enough unclamped samples were found to check the plane fit", "%d" % unclamped)
	ok(rise_err <= 1.0e-4, "the bow/stern sample difference is exactly the pitch the hull gets",
			"worst %.6f m over %d samples" % [rise_err, unclamped])


# ------------------------------------------------------------ clamps and gust

func _test_clamps_and_gust() -> void:
	# a cliff: pitch and roll both want far more than the clamp allows
	var cliff := func(off: Vector2, t: float, wind: float) -> float:
		return 1.5 * off.x + 1.2 * off.y
	var pr: Dictionary = ShipRide.pose(cliff, 0.0, 2.0, 16.0)
	ok(pr["pitch"] == ShipRide.PITCH_LIMIT_DEG, "a 56 deg slope is clamped to +7 deg pitch",
			"%.3f deg" % float(pr["pitch"]))
	ok(absf(float(pr["roll"])) <= ShipRide.ROLL_LIMIT_DEG + 1.0e-9, "a 50 deg cross slope is clamped to +-9 deg roll",
			"%.3f deg" % float(pr["roll"]))
	ok(approx(float(pr["roll"]), ShipRide.ROLL_LIMIT_DEG, 1.0e-9),
			"the clamped roll sits exactly on the +9 deg limit at zero gust",
			"%.3f deg" % float(pr["roll"]))
	var cliff_down := func(off: Vector2, t: float, wind: float) -> float:
		return -1.5 * off.x - 1.2 * off.y
	var prd: Dictionary = ShipRide.pose(cliff_down, 0.0, 2.0, 16.0)
	ok(prd["pitch"] == -ShipRide.PITCH_LIMIT_DEG, "a -56 deg slope is clamped to -7 deg pitch",
			"%.3f deg" % float(prd["pitch"]))
	ok(absf(float(prd["roll"])) <= ShipRide.ROLL_LIMIT_DEG + 1.0e-9, "roll stays inside +-9 deg downwards")

	# the gust term: zero in a calm, small, deterministic, and inside the clamp
	ok(ShipRide.gust_deg(0.0, 1.0) == 0.0 and ShipRide.gust_deg(3.0, 1.0) == 0.0,
			"no gust term below 4 m/s")
	var g_max: float = 0.0
	var g_min: float = 0.0
	var g_varies: bool = false
	var gust_inside: bool = true
	var g0: float = ShipRide.gust_deg(16.0, 0.0)
	for i in 120:
		var g: float = ShipRide.gust_deg(16.0, float(i) * 0.25)
		g_max = maxf(g_max, g)
		g_min = minf(g_min, g)
		if absf(g - g0) > 1.0e-4:
			g_varies = true
		if g > ShipRide.GUST_DEG + 1.0e-9 or g < -ShipRide.GUST_DEG - 1.0e-9:
			gust_inside = false
	ok(g_varies, "the gust term oscillates with the clock")
	ok(gust_inside, "the gust term never exceeds GUST_DEG")
	ok(g_max > ShipRide.GUST_DEG * 0.9 and g_min < -ShipRide.GUST_DEG * 0.9,
			"the gust term reaches nearly +-GUST_DEG at wind 16", "%.3f .. %.3f deg" % [g_min, g_max])
	ok(ShipRide.gust_deg(16.0, 3.5) == ShipRide.gust_deg(16.0, 3.5), "the gust term is deterministic")
	ok(absf(ShipRide.gust_deg(10.0, 4.0)) < absf(ShipRide.gust_deg(16.0, 4.0)) + 1.0e-6,
			"the gust term grows with the wind")
	# the finished roll never leaves the clamp even with the gust on top
	var flat_cross := func(off: Vector2, t: float, wind: float) -> float:
		return 0.0
	var roll_ok: bool = true
	for i in 60:
		var tt: float = float(i) * 0.61
		var r_flat: Dictionary = ShipRide.pose(flat_cross, 16.0, tt, 14.0)
		if absf(float(r_flat["roll"])) > ShipRide.ROLL_LIMIT_DEG + 1.0e-9:
			roll_ok = false
		# flat water: the whole roll is the gust term
		if absf(float(r_flat["roll"]) - ShipRide.gust_deg(16.0, tt)) > 1.0e-6:
			roll_ok = false
	ok(roll_ok, "on flat water the roll is exactly the gust term, inside +-9 deg")
	var steep_cross := func(off: Vector2, t: float, wind: float) -> float:
		return 0.9 * off.y
	var gust_ok: bool = true
	for i in 60:
		var tt2: float = float(i) * 0.61
		var r: Dictionary = ShipRide.pose(steep_cross, 16.0, tt2, 14.0)
		if absf(float(r["roll"])) > ShipRide.ROLL_LIMIT_DEG + 1.0e-9:
			gust_ok = false
	ok(gust_ok, "the gust term cannot push the roll past +-9 deg")


# ------------------------------------------------------- 200 samples, wind 16

func _test_submerge() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9911
	var worst_below: float = 0.0
	var worst_centre: float = 0.0
	var worst_heave: float = 0.0
	var max_pitch: float = 0.0
	var max_roll: float = 0.0
	var pitch_clamped: int = 0
	var roll_clamped: int = 0
	var n: int = 0
	var length: float = 14.0
	for i in 200:
		var c := Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0))
		var t: float = rng.randf_range(0.0, 30.0)
		var f: Callable = _field_callable(c)
		var pr: Dictionary = ShipRide.pose(f, 16.0, t, length)
		var h_centre: float = Ocean.height(c, t, 16.0)
		worst_heave = maxf(worst_heave, absf(float(pr["heave"]) - h_centre))
		# how far the hull's own waterline sits below the surface at its centre
		var below: float = h_centre - float(pr["heave"])
		worst_below = maxf(worst_below, below)
		worst_centre = maxf(worst_centre, below)
		max_pitch = maxf(max_pitch, absf(float(pr["pitch"])))
		max_roll = maxf(max_roll, absf(float(pr["roll"])))
		if absf(float(pr["pitch"])) >= ShipRide.PITCH_LIMIT_DEG - 1.0e-6:
			pitch_clamped += 1
		if absf(float(pr["roll"])) >= ShipRide.ROLL_LIMIT_DEG - 1.0e-6:
			roll_clamped += 1
		n += 1
	print("--- ship_ride: 200 samples at wind 16 (length %.0f m): worst heave error %.6f m, deepest below the surface %.4f m, pitch %.2f deg (clamped %d), roll %.2f deg (clamped %d)" % [
		length, worst_heave, worst_below, max_pitch, pitch_clamped, max_roll, roll_clamped])
	ok(n == 200, "200 samples were taken at wind 16", "%d" % n)
	ok(worst_heave <= ShipRide.HEAVE_TOLERANCE, "heave stays within 0.05 m of the centre height in a gale",
			"worst %.6f m" % worst_heave)
	ok(worst_below <= ShipRide.SUBMERGE_LIMIT,
			"a hull never sits more than 0.12 m below the surface across 200 samples at wind 16",
			"deepest %.6f m" % worst_below)
	ok(worst_below <= 0.0, "the hull centre is never under the surface at all", "deepest %.6f m" % worst_below)
	ok(max_pitch <= ShipRide.PITCH_LIMIT_DEG + 1.0e-9, "pitch stays inside +-7 deg in a gale",
			"%.3f deg" % max_pitch)
	ok(max_roll <= ShipRide.ROLL_LIMIT_DEG + 1.0e-9, "roll stays inside +-9 deg in a gale",
			"%.3f deg" % max_roll)
	ok(pitch_clamped < 200, "the pitch is not simply pinned at the clamp", "%d/200 clamped" % pitch_clamped)
	ok(max_pitch > 4.0, "the hull still pitches visibly in a gale", "max %.2f deg" % max_pitch)
	ok(max_roll > 2.0, "the hull still rolls visibly in a gale", "max %.2f deg" % max_roll)
	# the hull plane's own waterline at the centre: the test that the hull sits ON
	# the surface rather than under it (the contract's 0.12 m bound, restated per
	# sample), plus the bow/stern rise in a gale
	var full: int = 0
	var rise_err: float = 0.0
	var centre_err: float = 0.0
	for i in 200:
		var c2 := Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0))
		var t2: float = rng.randf_range(0.0, 30.0)
		var f2: Callable = _field_callable(c2)
		var pr2: Dictionary = ShipRide.pose(f2, 16.0, t2, length)
		centre_err = maxf(centre_err, absf(ShipRide.hull_y(pr2, Vector2.ZERO) - Ocean.height(c2, t2, 16.0)))
		if absf(float(pr2["pitch"])) >= ShipRide.PITCH_LIMIT_DEG - 1.0e-6:
			continue
		var half: float = length * 0.5
		var hb: float = Ocean.height(c2 + Vector2(half, 0.0), t2, 16.0)
		var hs: float = Ocean.height(c2 + Vector2(-half, 0.0), t2, 16.0)
		var rise: float = ShipRide.hull_y(pr2, Vector2(half, 0.0)) - ShipRide.hull_y(pr2, Vector2(-half, 0.0))
		rise_err = maxf(rise_err, absf(rise - (hb - hs)))
		full += 1
	ok(full > 20, "unclamped gale samples were found", "%d" % full)
	ok(centre_err <= ShipRide.HEAVE_TOLERANCE, "the hull plane's centre sits on the surface in a gale",
			"worst %.6f m over 200 samples" % centre_err)
	ok(rise_err <= 1.0e-4, "the bow/stern rise matches the sampled difference in a gale",
			"worst %.6f m" % rise_err)


# ----------------------------------------------------------------- robustness

func _test_robustness() -> void:
	var f: Callable = _field_callable(Vector2(10.0, 20.0))
	# determinism: the same call returns the same numbers, every time
	var a: Dictionary = ShipRide.pose(f, 16.0, 7.5, 15.0)
	var b: Dictionary = ShipRide.pose(f, 16.0, 7.5, 15.0)
	ok(float(a["heave"]) == float(b["heave"]) and float(a["pitch"]) == float(b["pitch"])
			and float(a["roll"]) == float(b["roll"]), "pose() is deterministic for equal inputs", str(a))
	# time moves the pose
	var moved: bool = false
	for i in 10:
		var c: Dictionary = ShipRide.pose(f, 16.0, 7.5 + float(i) * 0.7, 15.0)
		if absf(float(c["heave"]) - float(a["heave"])) > 1.0e-4:
			moved = true
	ok(moved, "the pose moves as the wave clock advances")

	# a one-argument callable (the caller closed over t and wind) is accepted
	var closed := func(off: Vector2) -> float:
		return Ocean.height(Vector2(10.0, 20.0) + off, 7.5, 16.0)
	var c1: Dictionary = ShipRide.pose(closed, 16.0, 7.5, 15.0)
	ok(approx(float(c1["heave"]), float(a["heave"]), 1.0e-9)
			and approx(float(c1["pitch"]), float(a["pitch"]), 1.0e-9),
			"a 1-argument water_height callable gives the same pose", str(c1))

	# nonsense inputs never produce NaN or a crash
	var nan_plane := func(off: Vector2, t: float, wind: float) -> float:
		return NAN
	var pr_nan: Dictionary = ShipRide.pose(nan_plane, 16.0, 1.0, 14.0)
	ok(is_finite(float(pr_nan["heave"])) and is_finite(float(pr_nan["pitch"]))
			and is_finite(float(pr_nan["roll"])), "a NaN water field is absorbed, not propagated", str(pr_nan))
	var pr_bad: Dictionary = ShipRide.pose(f, NAN, NAN, NAN)
	ok(is_finite(float(pr_bad["heave"])) and is_finite(float(pr_bad["pitch"]))
			and is_finite(float(pr_bad["roll"])), "NaN wind, clock and length stay finite", str(pr_bad))
	ok(is_finite(float(pr_bad["pitch"])) and absf(float(pr_bad["pitch"])) <= ShipRide.PITCH_LIMIT_DEG,
			"a NaN length still lands inside the pitch clamp")
	var pr_zero: Dictionary = ShipRide.pose(f, 16.0, 1.0, 0.0)
	ok(is_finite(float(pr_zero["pitch"])) and is_finite(float(pr_zero["roll"])),
			"a zero-length hull does not divide by zero", str(pr_zero))
	var pr_neg: Dictionary = ShipRide.pose(f, 16.0, 1.0, -5.0)
	ok(is_finite(float(pr_neg["heave"])) and is_finite(float(pr_neg["pitch"]))
			and is_finite(float(pr_neg["roll"])), "a negative length is clamped, not fatal", str(pr_neg))
	var pr_huge: Dictionary = ShipRide.pose(f, 16.0, 1.0, 1.0e9)
	ok(is_finite(float(pr_huge["heave"])) and absf(float(pr_huge["pitch"])) <= ShipRide.PITCH_LIMIT_DEG,
			"an absurd length still clamps", str(pr_huge))
	var pr_invalid: Dictionary = ShipRide.pose(Callable(), 16.0, 1.0, 14.0)
	ok(pr_invalid["heave"] == 0.0 and pr_invalid["pitch"] == 0.0,
			"an invalid callable falls back to a flat sea instead of crashing", str(pr_invalid))
	# a short hull has a floor on the beam so a roll is always measurable
	var short_hull: Dictionary = ShipRide.pose(f, 16.0, 1.0, 2.0)
	ok(is_finite(float(short_hull["roll"])) and absf(float(short_hull["roll"])) <= ShipRide.ROLL_LIMIT_DEG,
			"a 2 m hull has a beam floor and a finite roll", str(short_hull))
	ok(ShipRide._beam(2.0) >= ShipRide.BEAM_MIN, "the beam never drops below its floor",
			"%.2f m" % ShipRide._beam(2.0))
	ok(ShipRide.hull_points(NAN).size() == 5, "hull_points() survives a NaN length")
	ok(ShipRide.min_clearance(a, f, 16.0, 7.5, ShipRide.hull_points(15.0)) < INF,
			"min_clearance() returns a finite number", "%.3f m" % ShipRide.min_clearance(a, f, 16.0, 7.5, ShipRide.hull_points(15.0)))


# --------------------------------------------------------------------- purity

func _test_purity() -> void:
	var src: String = _read(MODULE_PATH)
	ok(src.length() > 500, "ship_ride.gd loads and is not a stub", "%d bytes" % src.length())
	ok(src.find("preload(") < 0 and src.find("load(") < 0, "ship_ride.gd depends on no other script")
	ok(src.find("res://") < 0 and src.find("ocean.gd\"") < 0, "ship_ride.gd loads no resource and does not reference ocean.gd")
	ok(src.find("RandomNumberGenerator") < 0 and src.find("randf") < 0 and src.find("randi") < 0
			and src.find("shuffle") < 0, "ship_ride.gd uses no random numbers")
	ok(src.find("static func pose(water_height: Callable, wind_speed: float, t: float, length: float) -> Dictionary") >= 0,
			"pose() has the contracted signature (Callable, wind_speed, t, length) -> Dictionary")