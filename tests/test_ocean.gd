extends SceneTree
## Headless tests for scripts/render/ocean.gd (the ocean wave field) and a guard
## that scripts/render/water.gdshader / water_body.gd still carry the same numbers.
## Run: godot --headless --path . --script tests/test_ocean.gd

const Ocean = preload("res://scripts/render/ocean.gd")
const SHADER_PATH := "res://scripts/render/water.gdshader"
const BODY_PATH := "res://scripts/render/water_body.gd"

var passes: int = 0
var fails: int = 0
var max_delta: float = 0.0
var ranges: Dictionary = {}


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


func _rand_pos(rng: RandomNumberGenerator, span: float = 400.0) -> Vector2:
	return Vector2(rng.randf_range(-span, span), rng.randf_range(-span, span))


func _read(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s: String = f.get_as_text()
	f.close()
	return s


func _run() -> void:
	_test_wave_table()
	_test_wind()
	_test_height()
	_test_smoothness()
	_test_displaced()
	_test_normal()
	_test_crest()
	_test_shore()
	_test_warp()
	_test_amp_mod()
	_test_extremes()
	_test_asset_sync()
	print("--- ocean: max neighbour delta %.4f m, height range wind 3 [%.3f, %.3f] / wind 10 [%.3f, %.3f] / wind 18 [%.3f, %.3f]" % [
		max_delta,
		float(ranges.get("3_min", 0.0)), float(ranges.get("3_max", 0.0)),
		float(ranges.get("10_min", 0.0)), float(ranges.get("10_max", 0.0)),
		float(ranges.get("18_min", 0.0)), float(ranges.get("18_max", 0.0))])
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------------- wave table

func _test_wave_table() -> void:
	ok(Ocean.WAVES is Array, "WAVES is an Array")
	ok(Ocean.WAVES.size() == 4, "WAVES has four components", str(Ocean.WAVES.size()))
	ok(Ocean.N_WAVES == 4, "N_WAVES matches the table", str(Ocean.N_WAVES))
	var want_len := [62.0, 27.0, 11.5, 4.2]
	var amp_sum: float = 0.0
	var keys_ok: bool = true
	var dirs_ok: bool = true
	var steep_ok: bool = true
	var lens: Array = []
	for i in Ocean.WAVES.size():
		var w: Dictionary = Ocean.WAVES[i]
		if not (w.has("dir") and w.has("wavelength") and w.has("amp") and w.has("steep")):
			keys_ok = false
		ok(approx(float(w.get("wavelength", -1.0)), float(want_len[i]), 1.0e-6),
				"wave %d wavelength is %.1f m" % [i, float(want_len[i])], str(w.get("wavelength", "missing")))
		amp_sum += float(w.get("amp", 0.0))
		lens.append(float(w.get("wavelength", 0.0)))
		var d: Vector2 = w.get("dir", Vector2.ZERO)
		if absf(d.length() - 1.0) > 1.0e-3:
			dirs_ok = false
		var st: float = float(w.get("steep", 0.0))
		if st <= 0.0 or st > 1.0:
			steep_ok = false
	ok(keys_ok, "every wave carries dir / wavelength / amp / steep")
	ok(approx(amp_sum, 1.0, 1.0e-6), "amplitudes sum to 1.00 m at wind 10", "%.6f" % amp_sum)
	ok(approx(amp_sum, Ocean.AMP_SUM, 1.0e-6), "amplitude sum matches AMP_SUM", "%.4f" % Ocean.AMP_SUM)
	ok(dirs_ok, "every direction is a unit vector")
	ok(steep_ok, "every steepness sits in (0, 1]")
	var descending: bool = true
	for i in Ocean.WAVES.size() - 1:
		if float(Ocean.WAVES[i]["amp"]) <= float(Ocean.WAVES[i + 1]["amp"]):
			descending = false
		if float(Ocean.WAVES[i]["wavelength"]) <= float(Ocean.WAVES[i + 1]["wavelength"]):
			descending = false
	ok(descending, "amplitudes and wavelengths both decrease long to short")
	var spread: bool = true
	for i in Ocean.WAVES.size():
		for j in range(i + 1, Ocean.WAVES.size()):
			if (Ocean.WAVES[i]["dir"] as Vector2).dot(Ocean.WAVES[j]["dir"]) > 0.999:
				spread = false
	ok(spread, "no two components travel in the same direction")
	ok(lens[0] > 50.0 and lens[3] < 5.0, "the table spans swell to chop", "%.1f .. %.1f m" % [lens[0], lens[3]])


# ------------------------------------------------------------------------ wind

func _test_wind() -> void:
	ok(approx(Ocean.wind_scale(10.0), 1.0, 1.0e-6), "wind 10 m/s is scale 1.0", "%.4f" % Ocean.wind_scale(10.0))
	ok(approx(Ocean.wind_scale(3.0), 0.3, 1.0e-6), "wind 3 m/s is scale 0.30", "%.4f" % Ocean.wind_scale(3.0))
	ok(approx(Ocean.wind_scale(18.0), 1.6, 1.0e-6), "wind 18 m/s clamps at scale 1.6", "%.4f" % Ocean.wind_scale(18.0))
	ok(approx(Ocean.wind_scale(0.0), 0.25, 1.0e-6), "calm still swells at 0.25", "%.4f" % Ocean.wind_scale(0.0))
	ok(approx(Ocean.wind_scale(-5.0), 0.25, 1.0e-6), "a negative wind reading clamps to 0.25", "%.4f" % Ocean.wind_scale(-5.0))
	ok(approx(Ocean.wind_scale(100.0), 1.6, 1.0e-6), "a hurricane clamps at 1.6", "%.4f" % Ocean.wind_scale(100.0))
	ok(approx(Ocean.wind_scale(NAN), 1.0, 1.0e-6), "a NaN wind reading falls back to 10 m/s", "%.4f" % Ocean.wind_scale(NAN))
	ok(approx(Ocean.wind_scale(INF), 1.6, 1.0e-6), "an infinite wind clamps to 1.6", "%.4f" % Ocean.wind_scale(INF))
	ok(approx(Ocean.wind_scale(-INF), 0.25, 1.0e-6), "a negative infinite wind clamps to 0.25", "%.4f" % Ocean.wind_scale(-INF))
	var mono: bool = true
	var strict: bool = true
	var prev: float = -1.0
	for i in 21:
		var s: float = Ocean.wind_scale(float(i))
		if s < prev - 1.0e-9:
			mono = false
		if i >= 3 and i <= 16 and s <= prev + 1.0e-6:
			strict = false
		prev = s
	ok(mono, "wind_scale never decreases with wind")
	ok(strict, "wind_scale rises strictly between 3 and 16 m/s")
	ok(approx(Ocean.max_amplitude(10.0), 1.0, 1.0e-6), "max amplitude at wind 10 is 1.00 m", "%.4f" % Ocean.max_amplitude(10.0))
	ok(approx(Ocean.max_amplitude(18.0), 1.6, 1.0e-6), "max amplitude at wind 18 is 1.60 m", "%.4f" % Ocean.max_amplitude(18.0))
	ok(approx(Ocean.max_amplitude(0.0), 0.25, 1.0e-6), "max amplitude at calm is 0.25 m", "%.4f" % Ocean.max_amplitude(0.0))
	ok(approx(Ocean.max_amplitude(3.0), 0.3, 1.0e-6), "max amplitude at wind 3 is 0.30 m", "%.4f" % Ocean.max_amplitude(3.0))
	var amp_mono: bool = true
	var prev_amp: float = -1.0
	for i in 10:
		var a: float = Ocean.max_amplitude(float(i) * 2.0)
		if a < prev_amp - 1.0e-9:
			amp_mono = false
		prev_amp = a
	ok(amp_mono, "max amplitude grows with wind")
	ok(approx(Ocean.wind_value(1.0e9), 1.0e6, 1.0) and approx(Ocean.wind_value(NAN), 10.0, 1.0e-6),
			"wind_value clamps nonsense into a usable range")


# ---------------------------------------------------------------------- height

func _test_height() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261231
	for w in [3.0, 10.0, 18.0]:
		var finite: bool = true
		var in_range: bool = true
		var lim: float = Ocean.max_amplitude(w) + 1.0e-6
		for i in 500:
			var h: float = Ocean.height(_rand_pos(rng), rng.randf_range(0.0, 40.0), w)
			if not is_finite(h):
				finite = false
			if absf(h) > lim:
				in_range = false
		ok(finite, "500 random heights are finite at wind %.0f" % w)
		ok(in_range, "every height stays inside +/- max amplitude at wind %.0f" % w, "lim %.3f" % lim)

	# sample the range of the field itself
	var lo := {"3": 1e9, "10": 1e9, "18": 1e9}
	var hi := {"3": -1e9, "10": -1e9, "18": -1e9}
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 777
	for i in 4000:
		var p: Vector2 = _rand_pos(rng2, 600.0)
		var t: float = rng2.randf_range(0.0, 30.0)
		for w in [3.0, 10.0, 18.0]:
			var h: float = Ocean.height(p, t, w)
			var key: String = str(int(w))
			lo[key] = minf(float(lo[key]), h)
			hi[key] = maxf(float(hi[key]), h)
	ranges = {"3_min": lo["3"], "3_max": hi["3"], "10_min": lo["10"], "10_max": hi["10"],
			"18_min": lo["18"], "18_max": hi["18"]}
	ok(float(hi["10"]) > 0.6 and float(lo["10"]) < -0.6, "wind 10 reaches near +/-1 m",
			"%.3f .. %.3f" % [lo["10"], hi["10"]])
	ok(float(hi["3"]) > 0.15 and float(hi["3"]) < 0.35, "wind 3 stays a 0.3 m sea",
			"%.3f" % hi["3"])
	ok(float(hi["18"]) > float(hi["10"]) and float(hi["10"]) > float(hi["3"]),
			"tallest sampled crest grows with wind",
			"%.2f < %.2f < %.2f" % [hi["3"], hi["10"], hi["18"]])
	ok(float(lo["18"]) < float(lo["10"]) and float(lo["10"]) < float(lo["3"]),
			"deepest trough grows with wind",
			"%.2f > %.2f > %.2f" % [lo["3"], lo["10"], lo["18"]])

	# determinism
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 31337
	var pts: Array = []
	for i in 200:
		pts.append([_rand_pos(rng3), rng3.randf_range(0.0, 60.0)])
	var same: bool = true
	for it in pts:
		var p: Vector2 = it[0]
		var t: float = it[1]
		if Ocean.height(p, t, 10.0) != Ocean.height(p, t, 10.0):
			same = false
	ok(same, "height is bit-identical on a repeated call")
	var pass_a: Array = []
	for it in pts:
		pass_a.append(Ocean.height(it[0], it[1], 10.0))
	var pass_b: Array = []
	for it in pts:
		Ocean.height(Vector2(1234.5, -987.6), 3.3, 12.0)   # noise between the two passes
		pass_b.append(Ocean.height(it[0], it[1], 10.0))
	ok(pass_a == pass_b, "height is reproducible regardless of call order")

	# zero mean: a wave field is not a bump
	var rng4 := RandomNumberGenerator.new()
	rng4.seed = 5150
	var mean: float = 0.0
	for i in 2000:
		mean += Ocean.height(_rand_pos(rng4), rng4.randf_range(0.0, 50.0), 10.0)
	mean /= 2000.0
	ok(absf(mean) < 0.06, "the field is centred on sea level", "mean %.4f m" % mean)

	# linear in the wind scale: h(w=5) == 0.5 * h(w=10)
	var linear: bool = true
	var rng5 := RandomNumberGenerator.new()
	rng5.seed = 808
	for i in 200:
		var p: Vector2 = _rand_pos(rng5)
		var t: float = rng5.randf_range(0.0, 40.0)
		var h10: float = Ocean.height(p, t, 10.0)
		if absf(h10) > 0.05:
			var h5: float = Ocean.height(p, t, 5.0)
			if absf(h5 - 0.5 * h10) > 1.0e-6:
				linear = false
	ok(linear, "halving the wind halves the surface exactly")

	# smooth in time: no popping frames
	var worst_t: float = 0.0
	var rng6 := RandomNumberGenerator.new()
	rng6.seed = 4711
	for i in 300:
		var p: Vector2 = _rand_pos(rng6)
		var t: float = rng6.randf_range(0.0, 90.0)
		worst_t = maxf(worst_t, absf(Ocean.height(p, t + 0.05, 10.0) - Ocean.height(p, t, 10.0)))
	ok(worst_t <= 0.25, "50 ms of wave time moves the surface at most 0.25 m", "%.4f m" % worst_t)
	ok(worst_t > 0.001, "the surface actually moves with time", "%.4f m" % worst_t)


# ------------------------------------------------------------- spatial smoothness

func _test_smoothness() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var worst := {3.0: 0.0, 10.0: 0.0, 18.0: 0.0}
	var worst_axis: float = 0.0
	for i in 3000:
		var p: Vector2 = _rand_pos(rng, 500.0)
		var ang: float = rng.randf() * TAU
		var q: Vector2 = p + Vector2(cos(ang), sin(ang)) * 0.5
		for w in [3.0, 10.0, 18.0]:
			var d: float = absf(Ocean.height(p, 4.0, w) - Ocean.height(q, 4.0, w))
			worst[w] = maxf(float(worst[w]), d)
		# axis aligned neighbours too (the grid samples exactly like this)
		worst_axis = maxf(worst_axis, absf(Ocean.height(p, 4.0, 10.0) - Ocean.height(p + Vector2(0.5, 0.0), 4.0, 10.0)))
		worst_axis = maxf(worst_axis, absf(Ocean.height(p, 4.0, 10.0) - Ocean.height(p + Vector2(0.0, 0.5), 4.0, 10.0)))
	max_delta = float(worst[10.0])
	ok(max_delta <= 0.35, "0.5 m apart at wind 10 never steps more than 0.35 m", "max %.4f m" % max_delta)
	ok(max_delta > 0.02, "the surface is not flat either", "max %.4f m" % max_delta)
	ok(worst_axis <= 0.35, "axis-aligned 0.5 m steps stay under 0.35 m", "max %.4f m" % worst_axis)
	ok(float(worst[3.0]) <= 0.35 * 0.3 + 1.0e-6, "wind 3 steps scale down with the amplitude", "%.4f m" % worst[3.0])
	ok(float(worst[18.0]) <= 0.35 * 1.6 + 1.0e-6, "wind 18 steps stay inside the scaled limit", "%.4f m" % worst[18.0])
	ok(float(worst[3.0]) <= float(worst[10.0]) and float(worst[10.0]) <= float(worst[18.0]),
			"step size grows with wind", "%.3f / %.3f / %.3f" % [worst[3.0], worst[10.0], worst[18.0]])


# ------------------------------------------------------------------- displaced

func _test_displaced() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 606
	var y_match: bool = true
	var xz_match: bool = true
	var finite: bool = true
	var moved: int = 0
	var max_h: float = 0.0
	var pinch_sum: float = 0.0
	for w in Ocean.WAVES:
		pinch_sum += Ocean._pinch(w, Ocean.wind_scale(10.0))
	for i in 200:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 50.0)
		var d: Vector3 = Ocean.displaced(p, t, 10.0)
		if not (is_finite(d.x) and is_finite(d.y) and is_finite(d.z)):
			finite = false
		# Vector3/Vector2 components are 32-bit floats, so compare at float32 noise level
		if absf(d.y - Ocean.height(p, t, 10.0)) > 1.0e-4:
			y_match = false
		var h: Vector2 = Ocean.horizontal(p, t, 10.0)
		if absf(d.x - (p.x + h.x)) > 1.0e-4 or absf(d.z - (p.y + h.y)) > 1.0e-4:
			xz_match = false
		var off: float = Vector2(d.x - p.x, d.z - p.y).length()
		max_h = maxf(max_h, off)
		if off > 1.0e-4:
			moved += 1
	ok(finite, "displaced() is finite")
	ok(y_match, "displaced().y equals height() to float32 precision")
	ok(xz_match, "horizontal() matches the xz part of displaced()")
	ok(moved > 100, "the crest pinch actually moves vertices", "%d/200 moved" % moved)
	ok(max_h <= pinch_sum + 1.0e-6, "horizontal displacement stays inside the pinch budget",
			"%.3f <= %.3f m" % [max_h, pinch_sum])
	ok(max_h < 4.0, "no vertex is thrown more than 4 m sideways", "%.3f m" % max_h)
	var scaled: bool = true
	for i in 100:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 30.0)
		var a: Vector2 = Ocean.horizontal(p, t, 18.0)
		var b: Vector2 = Ocean.horizontal(p, t, 10.0)
		if absf(a.x - 1.6 * b.x) > 1.0e-4 or absf(a.y - 1.6 * b.y) > 1.0e-4:
			scaled = false
	ok(scaled, "the pinch scales with the same wind_scale as the height")


# ---------------------------------------------------------------------- normal

func _test_normal() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2468
	var unit: bool = true
	var up: bool = true
	var tilted: int = 0
	var worst_fd: float = 0.0
	var worst_jump: float = 0.0
	for i in 300:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 45.0)
		var n: Vector3 = Ocean.normal(p, t, 10.0)
		if absf(n.length() - 1.0) > 1.0e-4:
			unit = false
		if n.y <= 0.5:
			up = false
		if Vector2(n.x, n.z).length() > 0.05:
			tilted += 1
		if i < 200:
			var e: float = 0.02
			var dpx: Vector3 = Ocean.displaced(p + Vector2(e, 0.0), t, 10.0) - Ocean.displaced(p - Vector2(e, 0.0), t, 10.0)
			var dpz: Vector3 = Ocean.displaced(p + Vector2(0.0, e), t, 10.0) - Ocean.displaced(p - Vector2(0.0, e), t, 10.0)
			var nfd: Vector3 = (dpz / (2.0 * e)).cross(dpx / (2.0 * e)).normalized()
			worst_fd = maxf(worst_fd, 1.0 - n.dot(nfd))
			var n2: Vector3 = Ocean.normal(p + Vector2(0.25, 0.0), t, 10.0)
			worst_jump = maxf(worst_jump, n.distance_to(n2))
	ok(unit, "every normal has length 1", "within 1e-4")
	ok(up, "every normal points upwards")
	ok(tilted > 30, "the surface tilts the normal away from vertical", "%d/300 tilted" % tilted)
	ok(worst_fd < 1.0e-5, "the analytic normal matches the finite-difference normal",
			"worst 1-dot %.8f" % worst_fd)
	ok(worst_jump < 0.5, "the normal does not jump between 0.25 m neighbours", "%.4f" % worst_jump)
	var n_again: Vector3 = Ocean.normal(Vector2(11.5, -42.25), 7.5, 10.0)
	ok(n_again == Ocean.normal(Vector2(11.5, -42.25), 7.5, 10.0), "normal is bit-reproducible")
	ok(absf(Ocean.normal(Vector2(3.0, 4.0), 1.0, 10.0).length() - 1.0) < 1.0e-6, "normal is unit length at a hand-picked point")
	var tilt_lo: float = 0.0
	var tilt_hi: float = 0.0
	for i in 200:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 20.0)
		tilt_lo += Vector2(Ocean.normal(p, t, 3.0).x, Ocean.normal(p, t, 3.0).z).length()
		tilt_hi += Vector2(Ocean.normal(p, t, 18.0).x, Ocean.normal(p, t, 18.0).z).length()
	ok(tilt_hi > tilt_lo, "a gale tilts the normals further than a calm",
			"%.4f vs %.4f" % [tilt_hi / 200.0, tilt_lo / 200.0])
	ok(Ocean.normal(Vector2(1e9, -1e9), 1e9, 10.0).length() > 0.99, "normal survives extreme coordinates")


# ----------------------------------------------------------------------- crest

func _test_crest() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1357
	for w in [3.0, 10.0, 18.0]:
		var inside: bool = true
		for i in 300:
			var c: float = Ocean.crest(_rand_pos(rng), rng.randf_range(0.0, 30.0), w)
			if not is_finite(c) or c < 0.0 or c > 1.0:
				inside = false
		ok(inside, "crest stays inside 0..1 at wind %.0f" % w)

	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 9753
	var total: int = 2500
	var zero: int = 0
	var top: float = 0.0
	var sum: float = 0.0
	var distinct: Dictionary = {}
	var best_p := Vector2.ZERO
	var best_h: float = -1e9
	var worst_p := Vector2.ZERO
	var worst_h: float = 1e9
	for i in total:
		var p: Vector2 = _rand_pos(rng2)
		var c: float = Ocean.crest(p, 2.0, 10.0)
		if c <= 0.0:
			zero += 1
		else:
			distinct[int(c * 20.0)] = true
		sum += c
		if c > top:
			top = c
		var h: float = Ocean.height(p, 2.0, 10.0)
		if h > best_h:
			best_h = h
			best_p = p
		if h < worst_h:
			worst_h = h
			worst_p = p
	ok(zero > total / 2, "most of the sea carries no crest foam at wind 10", "%d/%d dry" % [zero, total])
	ok(top > 0.05, "some crests do foam at wind 10", "max %.3f" % top)
	ok(distinct.size() > 4, "the hash break-up makes crest foam patchy, not uniform", "%d levels" % distinct.size())
	ok(Ocean.crest(best_p, 2.0, 10.0) > 0.0, "the tallest crest sampled is foaming")
	ok(Ocean.crest(worst_p, 2.0, 10.0) == 0.0, "a trough never foams")

	var sum18: float = 0.0
	var sum3: float = 0.0
	var max18: float = 0.0
	var pointwise: bool = true
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 4321
	for i in 200:
		var p: Vector2 = _rand_pos(rng3)
		var t: float = rng3.randf_range(0.0, 25.0)
		var c3: float = Ocean.crest(p, t, 3.0)
		var c18: float = Ocean.crest(p, t, 18.0)
		sum3 += c3
		sum18 += c18
		max18 = maxf(max18, c18)
		if c18 < c3 - 1.0e-6:
			pointwise = false
	ok(pointwise, "a gale never foams less than a calm at the same point")
	ok(sum18 / 200.0 > sum3 / 200.0, "mean crest foam rises with wind",
			"%.4f vs %.4f" % [sum18 / 200.0, sum3 / 200.0])
	ok(max18 > 0.25, "wind 18 produces real white water", "max %.3f" % max18)
	ok(Ocean.crest(best_p, 2.0, 10.0) == Ocean.crest(best_p, 2.0, 10.0), "crest is bit-reproducible")
	var extremes_ok: bool = true
	for w in [NAN, INF, -INF, -10.0, 1.0e9]:
		for t in [NAN, 1.0e9]:
			var c: float = Ocean.crest(Vector2(12.0, -8.0), t, w)
			if not is_finite(c) or c < 0.0 or c > 1.0:
				extremes_ok = false
	ok(extremes_ok, "crest is finite and inside 0..1 for absurd wind and time")


# ----------------------------------------------------------------------- shore

func _test_shore() -> void:
	ok(approx(Ocean.shore_foam(0.0, 0.0), 1.0, 1.0e-6), "shore foam is full at the waterline", "%.4f" % Ocean.shore_foam(0.0, 0.0))
	ok(Ocean.shore_foam(6.0, 0.0) == 0.0, "shore foam is gone at 6 m of water", "%.4f" % Ocean.shore_foam(6.0, 0.0))
	ok(Ocean.shore_foam(6.5, 1.2) == 0.0, "shore foam stays gone past 6 m")
	ok(Ocean.shore_foam(100.0, 3.0) == 0.0, "open ocean has no shore foam")
	ok(approx(Ocean.shore_foam(-3.0, 0.0), 1.0, 1.0e-6), "land counts as the waterline")
	var mono: bool = true
	var prev: float = 2.0
	for i in 13:
		var d: float = float(i) * 0.5
		var f: float = Ocean.shore_foam(d, 0.0)
		if f > prev + 1.0e-9:
			mono = false
		prev = f
	ok(mono, "shore foam falls off monotonically with depth")
	ok(Ocean.shore_foam(5.99, 0.0) > 0.0, "a sliver of foam survives at 5.99 m")
	ok(Ocean.shore_foam(3.0, 0.0) < Ocean.shore_foam(1.0, 0.0), "3 m of water foams less than 1 m")
	var periodic: bool = true
	for t in [0.0, 0.37, 1.11, 2.5, 5.9, 11.3]:
		if absf(Ocean.shore_foam(0.4, t) - Ocean.shore_foam(0.4, t + 3.4)) > 1.0e-6:
			periodic = false
	ok(periodic, "shore foam repeats exactly every 3.4 s")
	var long_period: bool = true
	for t in [0.0, 1.3, 4.4]:
		if absf(Ocean.shore_foam(0.4, t) - Ocean.shore_foam(0.4, t + 6.8)) > 1.0e-6:
			long_period = false
	ok(long_period, "two periods later the wash is identical")
	ok(absf(Ocean.shore_foam(0.4, 0.0) - Ocean.shore_foam(0.4, 1.7)) > 0.2,
			"the wash is not a 1.7 s cycle", "%.3f vs %.3f" % [Ocean.shore_foam(0.4, 0.0), Ocean.shore_foam(0.4, 1.7)])
	ok(approx(Ocean.shore_foam(0.0, 1.7), 0.45, 1.0e-6), "the trough of the pulse keeps 45 % of the band",
			"%.4f" % Ocean.shore_foam(0.0, 1.7))
	ok(approx(Ocean.shore_foam(0.0, 3.4), 1.0, 1.0e-6), "the pulse peaks again one period later")
	var in_range: bool = true
	for i in 200:
		var f: float = Ocean.shore_foam(float(i) * 0.05, float(i) * 0.31)
		if not is_finite(f) or f < 0.0 or f > 1.0:
			in_range = false
	ok(in_range, "shore foam stays inside 0..1 over 200 samples")
	ok(is_finite(Ocean.shore_foam(0.0, 1.0e9)) and Ocean.shore_foam(0.0, 1.0e9) <= 1.0, "huge times stay finite")
	ok(approx(Ocean.shore_foam(0.0, NAN), 1.0, 1.0e-6), "a NaN time falls back to the pulse peak")
	ok(is_finite(Ocean.shore_foam(INF, 0.0)) and Ocean.shore_foam(INF, 0.0) == 0.0, "infinite depth means no foam")
	ok(is_finite(Ocean.shore_foam(NAN, 0.0)) and Ocean.shore_foam(NAN, 0.0) >= 0.0, "NaN depth stays finite")
	ok(Ocean.shore_foam(0.0, 0.0) >= Ocean.shore_foam(0.0, 0.85), "the band is strongest at the start of the pulse")


# -------------------------------------------------------------------- extremes

func _test_extremes() -> void:
	var winds := [NAN, INF, -INF, -100.0, 1.0e9]
	var all_finite: bool = true
	for w in winds:
		var h: float = Ocean.height(Vector2(25.0, -40.0), 12.0, w)
		if not is_finite(h) or absf(h) > 1.7:
			all_finite = false
	ok(all_finite, "absurd wind values give a finite height inside the clamp")
	var times := [NAN, INF, -INF, -1.0e9, 1.0e9]
	var t_finite: bool = true
	for t in times:
		var h: float = Ocean.height(Vector2(25.0, -40.0), t, 10.0)
		if not is_finite(h):
			t_finite = false
	ok(t_finite, "absurd times give a finite height")
	var pts := [Vector2(1.0e9, 1.0e9), Vector2(-1.0e9, 1.0e9), Vector2(NAN, 5.0), Vector2(5.0, INF), Vector2(-INF, -INF)]
	var p_finite: bool = true
	for p in pts:
		var h: float = Ocean.height(p, 1.0, 10.0)
		if not is_finite(h):
			p_finite = false
	ok(p_finite, "absurd positions give a finite height")
	var n_finite: bool = true
	for p in pts:
		var n: Vector3 = Ocean.normal(p, 1.0, 10.0)
		if not (is_finite(n.x) and is_finite(n.y) and is_finite(n.z)) or absf(n.length() - 1.0) > 1.0e-3:
			n_finite = false
	ok(n_finite, "the normal stays unit length at absurd positions")
	var c_finite: bool = true
	for p in pts:
		var c: float = Ocean.crest(p, 1.0, 10.0)
		if not is_finite(c) or c < 0.0 or c > 1.0:
			c_finite = false
	ok(c_finite, "crest stays inside 0..1 at absurd positions")
	var d_finite: bool = true
	for p in pts:
		var v: Vector3 = Ocean.displaced(p, 1.0, 10.0)
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			d_finite = false
	ok(d_finite, "displaced() stays finite at absurd positions")
	var t_n: Vector3 = Ocean.normal(Vector2(3.0, 4.0), NAN, 10.0)
	ok(is_finite(t_n.x) and absf(t_n.length() - 1.0) < 1.0e-3, "a NaN time does not poison the normal")
	ok(is_finite(Ocean.hash21(Vector2(NAN, 0.0))) and Ocean.hash21(Vector2(NAN, 0.0)) == 0.5, "hash21 handles NaN")
	ok(is_finite(Ocean.noise2(Vector2(INF, 3.0))) and Ocean.noise2(Vector2(INF, 3.0)) == 0.5, "noise2 handles INF")
	var nrm0: Vector3 = Ocean.normal(Vector2(1.0, 1.0), 0.0, 10.0)
	ok(nrm0.length() > 0.999 and nrm0.y > 0.0, "a normal at t = 0 is still a normal")


# ------------------------------------------------------------------- phase warp

## The warp exists to kill the 62 m corduroy: phase-locked crests that line up
## edge to edge across the whole sheet. These probes measure that the warp is
## bounded, smooth, actually applied to `height()` and that a crest has really
## moved metres rather than grown taller.
func _test_warp() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260131
	var bounded: bool = true
	var varied: bool = true
	var smooth_ok: bool = true
	var worst_step: float = 0.0
	for i in 600:
		var p: Vector2 = _rand_pos(rng, 900.0)
		var wp: Vector2 = Ocean.warp(p)
		if absf(wp.x) > Ocean.WARP_AMP + 1.0e-3 or absf(wp.y) > Ocean.WARP_AMP + 1.0e-3:
			bounded = false
		if wp.length() < 0.05:
			varied = false
		var q: Vector2 = p + Vector2(cos(float(i)), sin(float(i))) * 0.5
		var step: float = Ocean.warp(q).distance_to(wp)
		worst_step = maxf(worst_step, step)
		if step > 0.30:
			smooth_ok = false
	ok(bounded, "the warp never exceeds WARP_AMP metres on either axis", "amp %.1f" % Ocean.WARP_AMP)
	ok(varied, "the warp is not a constant offset (every sample moves)")
	ok(smooth_ok, "the warp stays smooth at 0.5 m (no grid steps)", "max step %.4f m" % worst_step)
	ok(Ocean.warp(Vector2(NAN, 4.0)) == Vector2.ZERO, "a NaN position gets no warp")

	# applied: the visible surface differs from the unwarped baseline by a real
	# amount at almost every point — not a rounding difference
	var changed: int = 0
	var sum_sq: float = 0.0
	var total: int = 0
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 4242
	for i in 400:
		var p: Vector2 = _rand_pos(rng2, 700.0)
		var t: float = rng2.randf_range(0.0, 40.0)
		var d: float = Ocean.height(p, t, 10.0) - Ocean.height_unwarped(p, t, 10.0)
		total += 1
		sum_sq += d * d
		if absf(d) > 0.02:
			changed += 1
	var rms: float = sqrt(sum_sq / float(total))
	ok(float(changed) / float(total) > 0.9, "the warp is applied to the visible surface",
			"%d/%d samples differ by >2 cm" % [changed, total])
	ok(rms > 0.06, "the warp moves the surface by centimetres of real amplitude", "rms %.4f m" % rms)

	# the dominant crest really has moved: phase difference of component 0, in
	# metres of crest displacement (dp / k), must reach several metres — a 62 m
	# crest that shifted 3 m no longer meets its neighbour 60 m along the crest
	var w0: Dictionary = Ocean.WAVES[0]
	var k0: float = Ocean.TAU_F / float(w0["wavelength"])
	var d0: Vector2 = w0["dir"]
	var worst_shift: float = 0.0
	var sum_shift: float = 0.0
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 999
	for i in 300:
		var p: Vector2 = _rand_pos(rng3, 900.0)
		var shift: float = absf(d0.dot(Ocean.warp(p)))     # = dp / k, exactly
		worst_shift = maxf(worst_shift, shift)
		sum_shift += shift
	var mean_shift: float = sum_shift / 300.0
	ok(worst_shift <= Ocean.WARP_AMP * sqrt(2.0) + 1.0e-3, "a crest moves at most WARP_AMP*sqrt(2) metres", "%.3f m" % worst_shift)
	ok(mean_shift > 2.5, "the average crest is metres out of line with its neighbour", "%.2f m" % mean_shift)
	ok(worst_shift > 6.0, "somewhere the crest is displaced by more than 6 m", "%.2f m" % worst_shift)

	# and it is time-independent: the distortion of the shape must not drift
	var stable: bool = true
	for i in 20:
		var p: Vector2 = _rand_pos(rng3, 400.0)
		if Ocean.warp(p) != Ocean.warp(p):
			stable = false
	ok(stable, "the warp is a fixed distortion (no time term)")


# ----------------------------------------------------------------- swell groups

## The second corduroy killer: four fixed amplitudes with a fixed phase
## relationship make every crest equally tall. The gain makes them arrive in
## groups — but the tallest possible crest must not move (the map marker sits at
## 2.2 m, just above the 1.6 m crests a gale can stack).
func _test_amp_mod() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8675309
	var lo: float = 10.0
	var hi: float = -10.0
	var spread: bool = true
	for i in 800:
		var p: Vector2 = _rand_pos(rng, 1200.0)
		for k in Ocean.WAVES.size():
			var g: float = Ocean.amp_mod(p, k)
			lo = minf(lo, g)
			hi = maxf(hi, g)
			if not is_finite(g):
				spread = false
	ok(spread, "the swell-group gain is finite everywhere")
	ok(lo >= 1.0 - Ocean.AMP_MOD_K * 0.5 - 1.0e-4, "the gain never drops below 1 - K/2", "%.3f" % lo)
	ok(hi <= 1.0 + Ocean.AMP_MOD_K * 0.5 + 1.0e-4, "the gain never rises above 1 + K/2", "%.3f" % hi)
	ok(hi - lo > 0.6, "the gain actually swings (groups, not a constant)", "%.2f" % (hi - lo))
	ok(absf(Ocean.amp_mod(Vector2(NAN, 1.0), 0) - 1.0) < 1.0e-6, "a NaN position gets gain 1")

	# the octave gains differ from each other: they must not all read one field
	var same: int = 0
	for i in 200:
		var p: Vector2 = _rand_pos(rng, 800.0)
		if absf(Ocean.amp_mod(p, 0) - Ocean.amp_mod(p, 1)) < 1.0e-4:
			same += 1
	ok(same < 10, "the octaves gain from independent fields", "%d/200 identical" % same)

	# the theoretical crest is unchanged: height stays inside max_amplitude()
	var worst: float = 0.0
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 1234
	for i in 1500:
		var p: Vector2 = _rand_pos(rng2, 1500.0)
		var t: float = rng2.randf_range(0.0, 60.0)
		worst = maxf(worst, absf(Ocean.height(p, t, 10.0)))
	ok(worst <= Ocean.max_amplitude(10.0) + 1.0e-3,
			"the tallest crest is still within AMP_SUM * wind_scale", "%.3f m" % worst)
	ok(worst > 0.45, "the gained sea still reaches real crests", "%.3f m" % worst)

	# the gain must be part of the visible surface (and of the unwarped baseline,
	# which exists to isolate the warp)
	var moved: int = 0
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 555
	for i in 300:
		var p: Vector2 = _rand_pos(rng3, 900.0)
		var t: float = rng3.randf_range(0.0, 30.0)
		var d: float = Ocean.displaced(p, t, 10.0).y - Ocean.height_unwarped(p, t, 10.0)
		if absf(d) > 0.02:
			moved += 1
	ok(moved > 200, "the gain reaches the displaced surface", "%d/300 differ by >2 cm" % moved)


# ------------------------------------------------------- shader / body agreement

func _test_asset_sync() -> void:
	var sh: String = _read(SHADER_PATH)
	ok(sh.length() > 500, "water.gdshader loads and is not a stub", "%d bytes" % sh.length())
	for wl in ["62.0", "27.0", "11.5", "4.2"]:
		ok(sh.find(wl) >= 0, "the shader carries wavelength %s" % wl)
	for amp in ["0.42", "0.28", "0.20", "0.10"]:
		ok(sh.find(amp) >= 0, "the shader carries amplitude %s" % amp)
	for st in ["0.55", "0.50", "0.45", "0.30"]:
		ok(sh.find(st) >= 0, "the shader carries steepness %s" % st)
	ok(sh.find("sqrt(9.81 * k)") >= 0, "the shader uses deep-water dispersion sqrt(9.81 * k)")
	ok(sh.find("steep / (k * 4.0)") >= 0, "the shader pinches with steep / (k * 4)")
	for u in ["uniform float wave_amp", "uniform float wave_speed", "uniform float foam_amount",
			"uniform vec3 deep_color", "uniform vec3 shallow_color", "uniform vec3 foam_color",
			"uniform vec3 light_dir", "uniform float wind_speed", "uniform vec2 wind_dir",
			"uniform float time"]:
		ok(sh.find(u) >= 0, "the shader declares `%s`" % u)
	ok(sh.find("crest") >= 0 and sh.find("whitecap") >= 0 and sh.find("shore") >= 0,
			"the shader has crest foam, whitecaps and a shore band")
	ok(sh.find("fresnel") >= 0 or sh.find("pow(1.0 - ndv") >= 0, "the shader weights colour by fresnel")
	ok(sh.find("pow(ndh") >= 0, "the shader has a Schlick sun highlight")
	ok(sh.find("3.4") >= 0, "the shader pulses the shore foam on the 3.4 s clock")
	ok(sh.find("cross(tz, tx)") >= 0, "the shader builds its normal from the wave tangents")
	ok(sh.find("vnoise(q + vec2(DE, 0.0))") >= 0 and sh.find("vnoise(q + vec2(0.0, DE))") >= 0,
			"the shader takes a 3-tap noise derivative for the detail normal")
	# phase warp parity with ocean.gd: same lattices, amplitudes and offsets
	ok(sh.find("warp_field") >= 0, "the shader declares warp_field()")
	ok(sh.find("* 0.0040") >= 0, "the shader warps on the 250 m lattice (ocean.gd WARP_SCALE)")
	ok(sh.find("* 0.0111") >= 0, "the shader warps on the 90 m lattice too (ocean.gd WARP_SCALE_B)")
	ok(sh.find("vec2(11.3, 4.7)") >= 0 and sh.find("vec2(63.9, -27.4)") >= 0
			and sh.find("vec2(-21.7, 8.9)") >= 0 and sh.find("vec2(5.4, 51.2)") >= 0,
			"the shader uses the same four warp offsets as ocean.gd")
	ok(sh.find("* 12.5") >= 0 and sh.find("* 3.5") >= 0,
			"the shader warps by 12.5 + 3.5 m (ocean.gd WARP_AMP_A + WARP_AMP_B)")
	ok(sh.find("vec2 wp = p + warp_field(p);") >= 0, "the vertex stage builds the warped sample position")
	ok(sh.find("62.0, 0.42, 0.55, wp, t, scale") >= 0,
			"the swell is evaluated at the warped position, not the raw one")
	# swell-group gain parity
	ok(sh.find("float amp_mod(") >= 0, "the shader declares amp_mod()")
	ok(sh.find("p * 0.0032") >= 0, "the shader gains on the 312 m lattice (ocean.gd AMP_MOD_SCALE)")
	ok(sh.find("const float AMP_NORM = 0.7018;") >= 0,
			"the shader normalises the gain so the theoretical crest is unchanged")
	for off in ["vec2(3.1, 7.7)", "vec2(-19.4, 5.2)", "vec2(41.0, -12.3)", "vec2(-7.6, -33.1)"]:
		ok(sh.find(off) >= 0, "the shader gains octave offset %s" % off)

	var body: String = _read(BODY_PATH)
	ok(body.length() > 500, "water_body.gd loads and is not a stub", "%d bytes" % body.length())
	for needle in ["func setup(", "func set_focus(", "func rebuild(", "func set_wave_time(", "func set_wind("]:
		ok(body.find(needle) >= 0, "water_body keeps %s" % needle)
	ok(body.find("set_shader_parameter(\"time\"") >= 0, "set_wave_time pushes the shader `time` uniform")
	ok(body.find("set_shader_parameter(\"wind_speed\"") >= 0, "set_wind pushes wind_speed")
	ok(body.find("set_shader_parameter(\"wind_dir\"") >= 0, "set_wind pushes wind_dir")
	ok(body.find("smoothstep(SHORE_FULL_METRES, SHORE_ZERO_METRES") >= 0, "the shore band is baked into vertex colour G")
	ok(body.find("Color(depth, shore,") >= 0, "depth (R) and shore (G) are baked together")
	ok(body.find("add_surface_from_arrays(") >= 0 and body.find("Mesh.ARRAY_INDEX") >= 0,
			"the grid is an indexed mesh")
