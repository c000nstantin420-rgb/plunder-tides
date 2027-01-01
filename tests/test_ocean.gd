extends SceneTree
## Headless tests for scripts/render/ocean.gd (the ocean wave field),
## scripts/render/ocean_band.gd (the 2D combat-screen sea) and a guard that
## scripts/render/water.gdshader / water_body.gd still carry the same numbers.
## Run: godot --headless --path . --script tests/test_ocean.gd
##
## Two autocorrelation numbers are reported: the radial (2D isotropic, 8
## directions) value a top-down read sees, and the signed along-x value. A 62 m
## swell is *anti*-correlated at a 30 m lag by definition (half a crest), so the
## "is the pattern marching" gate is the radial one; the along-x number is printed
## for the record.

const Ocean = preload("res://scripts/render/ocean.gd")
const Band = preload("res://scripts/render/ocean_band.gd")
const Body = preload("res://scripts/render/water_body.gd")
const SHADER_PATH := "res://scripts/render/water.gdshader"
const BAND_PATH := "res://scripts/render/ocean_band.gd"
const BODY_PATH := "res://scripts/render/water_body.gd"

var passes: int = 0
var fails: int = 0
var max_delta: float = 0.0
var ranges: Dictionary = {}
var acf_radial: Dictionary = {}
var acf_axis: Dictionary = {}
var foam_cov: Dictionary = {}
var top_height: float = 0.0

var band_draws: int = 0


## A terrain stub: water_body bakes the surf band from world.height().
class SeaFloor:
	var floor_y: float = -3.0
	func height(x: float, z: float) -> float:
		# a shelf: land in the middle, waterline at r = 27 m, deep by r = 60 m
		var r: float = sqrt(x * x + z * z)
		return floor_y + (30.0 - r) * 0.5


class BandCanvas extends Control:
	const BAND = preload("res://scripts/render/ocean_band.gd")
	var draws: int = 0
	var last_horizon: float = -1.0
	var use_param: bool = false
	func _draw() -> void:
		draws += 1
		if use_param:
			last_horizon = size.y * 0.42
			BAND.draw(self, size, 2.5, 0.42)
		else:
			BAND.draw(self, size, 2.5)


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


func _mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s: float = 0.0
	for v in a:
		s += float(v)
	return s / float(a.size())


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
	_test_chop()
	_test_height()
	_test_smoothness()
	_test_displaced()
	_test_normal()
	_test_slope()
	_test_crest()
	_test_autocorrelation()
	_test_foam_coverage()
	_test_shore()
	_test_light()
	_test_extremes()
	_test_warp()
	_test_amp_mod()
	_test_foam_colour()
	_test_foam_scale()
	_test_foam_coverage_bands()
	_test_crest_foam()
	_test_glint()
	await _test_ocean_band()
	await _test_ocean_band_horizon()
	_test_asset_sync()
	_test_water_body()
	print("--- ocean: max neighbour delta %.4f m, height range wind 3 [%.3f, %.3f] / wind 10 [%.3f, %.3f] / wind 18 [%.3f, %.3f]" % [
		max_delta,
		float(ranges.get("3_min", 0.0)), float(ranges.get("3_max", 0.0)),
		float(ranges.get("10_min", 0.0)), float(ranges.get("10_max", 0.0)),
		float(ranges.get("18_min", 0.0)), float(ranges.get("18_max", 0.0))])
	print("--- ocean: tallest sampled crest %.3f m, acf30 radial %.4f / along-x %.4f, acf62 radial %.4f / along-x %.4f" % [
		top_height, float(acf_radial.get("30", 0.0)), float(acf_axis.get("30", 0.0)),
		float(acf_radial.get("62", 0.0)), float(acf_axis.get("62", 0.0))])
	print("--- ocean: foam coverage (mask > 0.5) wind 10 %.2f %% / 13 %.2f %% / 16 %.2f %%" % [
		float(foam_cov.get("10", 0.0)), float(foam_cov.get("13", 0.0)), float(foam_cov.get("16", 0.0))])
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------------- wave table

func _test_wave_table() -> void:
	ok(Ocean.WAVES is Array, "WAVES is an Array")
	ok(Ocean.WAVES.size() == 4, "WAVES has four components", str(Ocean.WAVES.size()))
	ok(Ocean.N_WAVES == 4, "N_WAVES matches the table", str(Ocean.N_WAVES))
	var want_len := [62.0, 27.0, 11.5, 4.2]
	var want_amp := [1.10, 0.55, 0.24, 0.09]
	var want_steep := [0.75, 0.62, 0.45, 0.30]
	var amp_sum: float = 0.0
	var keys_ok: bool = true
	var dirs_ok: bool = true
	var steep_ok: bool = true
	var exact_ok: bool = true
	for i in Ocean.WAVES.size():
		var w: Dictionary = Ocean.WAVES[i]
		if not (w.has("dir") and w.has("wavelength") and w.has("amp") and w.has("steep")):
			keys_ok = false
		ok(approx(float(w.get("wavelength", -1.0)), float(want_len[i]), 1.0e-6),
				"wave %d wavelength is %.1f m" % [i, float(want_len[i])], str(w.get("wavelength", "missing")))
		ok(approx(float(w.get("amp", -1.0)), float(want_amp[i]), 1.0e-6),
				"wave %d amplitude is %.2f m" % [i, float(want_amp[i])], str(w.get("amp", "missing")))
		ok(approx(float(w.get("steep", -1.0)), float(want_steep[i]), 1.0e-6),
				"wave %d steepness is %.2f" % [i, float(want_steep[i])], str(w.get("steep", "missing")))
		amp_sum += float(w.get("amp", 0.0))
		var d: Vector2 = w.get("dir", Vector2.ZERO)
		if absf(d.length() - 1.0) > 1.0e-3:
			dirs_ok = false
		var st: float = float(w.get("steep", 0.0))
		if st <= 0.0 or st > 1.0:
			steep_ok = false
		if not (approx(float(w["wavelength"]), float(want_len[i]), 1.0e-6)
				and approx(float(w["amp"]), float(want_amp[i]), 1.0e-6)
				and approx(float(w["steep"]), float(want_steep[i]), 1.0e-6)):
			exact_ok = false
	ok(keys_ok, "every wave carries dir / wavelength / amp / steep")
	ok(approx(amp_sum, 1.98, 1.0e-6), "amplitudes sum to 1.98 m at wind 10", "%.6f" % amp_sum)
	ok(approx(amp_sum, Ocean.AMP_SUM, 1.0e-6), "amplitude sum matches AMP_SUM", "%.4f" % Ocean.AMP_SUM)
	ok(dirs_ok, "every direction is a unit vector")
	ok(steep_ok, "every steepness sits in (0, 1]")
	ok(exact_ok, "the four octaves are the wave-7 table, exactly")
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
	# the Jacobian of the crest pinch stays positive: sum(steep) / 4 < 1
	var ssum: float = 0.0
	for w in Ocean.WAVES:
		ssum += float(w["steep"])
	ok(ssum / 4.0 < 0.9, "the four pinches cannot fold the surface (sum steep / 4 < 1)",
			"%.3f" % (ssum / 4.0))
	# highest steepness leaves the mesh loop-free even with the chop train on top
	ok((ssum + 0.62) / 4.0 < 1.0, "swell + chop pinches stay below the fold limit",
			"%.3f" % ((ssum + 0.62) / 4.0))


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
	ok(approx(Ocean.max_amplitude(10.0), 1.98, 1.0e-6), "max amplitude at wind 10 is 1.98 m", "%.4f" % Ocean.max_amplitude(10.0))
	ok(approx(Ocean.max_amplitude(18.0), 3.168, 1.0e-6), "max amplitude at wind 18 is 3.17 m", "%.4f" % Ocean.max_amplitude(18.0))
	ok(approx(Ocean.max_amplitude(0.0), 0.495, 1.0e-6), "max amplitude at calm is 0.50 m", "%.4f" % Ocean.max_amplitude(0.0))
	ok(approx(Ocean.crest_ceiling(10.0), Ocean.max_amplitude(10.0) + Ocean.chop_amplitude(10.0), 1.0e-6),
			"crest_ceiling adds the chop to the swell bound")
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
	ok(Ocean.wind_direction(Vector2.ZERO) == Ocean.DEFAULT_DIR, "a zero wind vector falls back to the default")
	ok(approx((Ocean.wind_direction(Vector2(0.0, 7.0)) as Vector2).length(), 1.0, 1.0e-6),
			"wind_direction normalises a non-unit reading")


# ------------------------------------------------------------------------ chop

func _test_chop() -> void:
	ok(Ocean.CHOP_WAVES.size() == 3, "the chop train has three components", str(Ocean.CHOP_WAVES.size()))
	var sum: float = 0.0
	var min_wl: float = 1.0e9
	var max_wl: float = 0.0
	for c in Ocean.CHOP_WAVES:
		sum += float(c["amp"])
		min_wl = minf(min_wl, float(c["wavelength"]))
		max_wl = maxf(max_wl, float(c["wavelength"]))
	ok(approx(sum, Ocean.CHOP_AMP_SUM, 1.0e-6), "chop amplitudes sum to CHOP_AMP_SUM", "%.3f" % sum)
	ok(min_wl > 6.6, "every chop wavelength is above the 3.3 m grid's Nyquist limit", "%.1f m" % min_wl)
	ok(max_wl < 20.0, "the chop stays a short wind sea", "%.1f m" % max_wl)
	ok(approx(Ocean.chop_scale(0.0), 0.0, 1.0e-6), "calm water carries no chop")
	ok(approx(Ocean.chop_scale(2.0), 0.0, 1.0e-6), "chop starts at 2 m/s")
	ok(approx(Ocean.chop_scale(18.0), 1.0, 1.0e-6), "chop is full at 18 m/s")
	ok(approx(Ocean.chop_scale(60.0), 1.0, 1.0e-6), "a hurricane does not add chop past full")
	var rising: bool = true
	var prev: float = -1.0
	for i in 19:
		var c: float = Ocean.chop_scale(float(i))
		if c < prev - 1.0e-9:
			rising = false
		prev = c
	ok(rising, "chop_scale never decreases with wind")
	ok(Ocean.chop_amplitude(10.0) > 0.0 and Ocean.chop_amplitude(10.0) < Ocean.CHOP_AMP_SUM,
			"chop amplitude at wind 10 is a fraction of the maximum", "%.3f m" % Ocean.chop_amplitude(10.0))
	ok(approx(Ocean.chop_height(Vector2(120.0, -80.0), 3.0, 0.0), 0.0, 1.0e-9),
			"chop_height is exactly zero in a calm")

	# the chop follows set_wind's direction: flipping the wind flips the chop
	var a: float = Ocean.chop_height(Vector2(37.0, -12.0), 4.0, 14.0, Vector2(1, 0))
	var b: float = Ocean.chop_height(Vector2(37.0, -12.0), 4.0, 14.0, Vector2(-1, 0))
	var differ: bool = absf(a - b) > 1.0e-4
	ok(differ, "the chop reads the wind direction", "%.4f vs %.4f" % [a, b])
	ok(Ocean.chop_height(Vector2(37.0, -12.0), 4.0, 14.0, Vector2(2, 0))
			== Ocean.chop_height(Vector2(37.0, -12.0), 4.0, 14.0, Vector2(1, 0)),
			"the chop normalises an unnormalised wind vector")
	var t_shift: float = absf(Ocean.chop_height(Vector2(37.0, -12.0), 5.0, 14.0)
			- Ocean.chop_height(Vector2(37.0, -12.0), 5.0, 14.0))
	ok(t_shift == 0.0, "the chop is bit-reproducible")
	ok(Ocean.chop_horizontal(Vector2(5.0, 5.0), 2.0, 16.0).length() > 1.0e-4,
			"the chop train pinches the surface horizontally")
	ok(approx(Ocean.chop_horizontal(Vector2(5.0, 5.0), 2.0, 1.0).length(), 0.0, 1.0e-9),
			"no chop pinch in a calm")

	# chop grows with wind: the same point is rougher at 16 than at 6 m/s
	var gains: int = 0
	for i in 120:
		var p := Vector2(float(i) * 7.3, float(i) * 3.1)
		if absf(Ocean.chop_height(p, 3.0, 16.0)) > absf(Ocean.chop_height(p, 3.0, 6.0)):
			gains += 1
	ok(gains > 100, "chop amplitude grows with wind", "%d/120 points rougher at 16 m/s" % gains)


# ---------------------------------------------------------------------- height

func _test_height() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261231
	for w in [3.0, 10.0, 18.0]:
		var finite: bool = true
		var in_range: bool = true
		var lim: float = Ocean.crest_ceiling(w) + 1.0e-6
		var worst: float = 0.0
		for i in 500:
			var h: float = Ocean.height(_rand_pos(rng), rng.randf_range(0.0, 40.0), w)
			worst = maxf(worst, absf(h))
			if not is_finite(h):
				finite = false
			if absf(h) > lim:
				in_range = false
		ok(finite, "500 random heights are finite at wind %.0f" % w)
		ok(in_range, "every height stays inside the swell + chop bound at wind %.0f" % w,
				"%.3f <= %.3f" % [worst, lim])
		ok(worst > 0.45 * Ocean.crest_ceiling(w), "the sampled field really reaches for the bound at wind %.0f" % w,
				"%.3f of %.3f" % [worst, lim])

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
	top_height = float(hi["10"])
	ok(float(hi["10"]) > 1.2 and float(lo["10"]) < -1.2, "wind 10 reaches past +/-1.2 m",
			"%.3f .. %.3f" % [lo["10"], hi["10"]])
	ok(float(hi["3"]) > 0.3 and float(hi["3"]) < 0.65, "wind 3 stays a 0.3-0.6 m sea",
			"%.3f" % hi["3"])
	ok(float(hi["18"]) > float(hi["10"]) and float(hi["10"]) > float(hi["3"]),
			"tallest sampled crest grows with wind",
			"%.2f < %.2f < %.2f" % [hi["3"], hi["10"], hi["18"]])
	ok(float(lo["18"]) < float(lo["10"]) and float(lo["10"]) < float(lo["3"]),
			"deepest trough grows with wind",
			"%.2f > %.2f > %.2f" % [lo["3"], lo["10"], lo["18"]])
	ok(float(hi["10"]) > 0.6 * Ocean.max_amplitude(10.0), "wind 10 crests clear a hull",
			"%.2f m of %.2f m" % [hi["10"], Ocean.max_amplitude(10.0)])

	# determinism
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 31337
	var pts: Array = []
	for i in 200:
		pts.append([_rand_pos(rng3), rng3.randf_range(0.0, 60.0)])
	var same: bool = true
	for it in pts:
		if Ocean.height(it[0], it[1], 10.0) != Ocean.height(it[0], it[1], 10.0):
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
	ok(absf(mean) < 0.10, "the field is centred on sea level", "mean %.4f m" % mean)

	# the swell is linear in the wind scale (the chop is not — it is wind driven by
	# design, so only swell_height() is asserted here)
	var linear: bool = true
	var rng5 := RandomNumberGenerator.new()
	rng5.seed = 808
	for i in 200:
		var p: Vector2 = _rand_pos(rng5)
		var t: float = rng5.randf_range(0.0, 40.0)
		var h10: float = Ocean.swell_height(p, t, 10.0)
		if absf(h10) > 0.05:
			if absf(Ocean.swell_height(p, t, 5.0) - 0.5 * h10) > 1.0e-6:
				linear = false
	ok(linear, "halving the wind halves the swell exactly")

	# smooth in time: no popping frames
	var worst_t: float = 0.0
	var rng6 := RandomNumberGenerator.new()
	rng6.seed = 4711
	for i in 300:
		var p: Vector2 = _rand_pos(rng6)
		var t: float = rng6.randf_range(0.0, 90.0)
		worst_t = maxf(worst_t, absf(Ocean.height(p, t + 0.05, 10.0) - Ocean.height(p, t, 10.0)))
	ok(worst_t <= 0.30, "50 ms of wave time moves the surface at most 0.30 m", "%.4f m" % worst_t)
	ok(worst_t > 0.01, "the surface actually moves with time", "%.4f m" % worst_t)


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
		worst_axis = maxf(worst_axis, absf(Ocean.height(p, 4.0, 10.0) - Ocean.height(p + Vector2(0.5, 0.0), 4.0, 10.0)))
		worst_axis = maxf(worst_axis, absf(Ocean.height(p, 4.0, 10.0) - Ocean.height(p + Vector2(0.0, 0.5), 4.0, 10.0)))
	max_delta = float(worst[10.0])
	ok(max_delta <= 0.65, "0.5 m apart at wind 10 never steps more than 0.65 m", "max %.4f m" % max_delta)
	ok(max_delta > 0.05, "the surface is not flat either", "max %.4f m" % max_delta)
	ok(worst_axis <= 0.65, "axis-aligned 0.5 m steps stay under 0.65 m", "max %.4f m" % worst_axis)
	ok(float(worst[3.0]) <= float(worst[10.0]) and float(worst[10.0]) <= float(worst[18.0]),
			"step size grows with wind", "%.3f / %.3f / %.3f" % [worst[3.0], worst[10.0], worst[18.0]])
	ok(float(worst[10.0]) / 0.5 < 1.3, "the surface has no near-vertical wall between vertices",
			"max slope %.3f" % (float(worst[10.0]) / 0.5))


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
	var chop_pinch: float = 0.0
	for c in Ocean.CHOP_WAVES:
		chop_pinch += float(c["steep"]) / ((Ocean.TAU_F / float(c["wavelength"])) * 4.0) * Ocean.chop_scale(10.0)
	for i in 200:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 50.0)
		var d: Vector3 = Ocean.displaced(p, t, 10.0)
		if not (is_finite(d.x) and is_finite(d.y) and is_finite(d.z)):
			finite = false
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
	ok(moved > 150, "the crest pinch actually moves vertices", "%d/200 moved" % moved)
	ok(max_h <= pinch_sum + chop_pinch + 1.0e-6, "horizontal displacement stays inside the pinch budget",
			"%.3f <= %.3f m" % [max_h, pinch_sum + chop_pinch])
	ok(max_h < 5.0, "no vertex is thrown more than 5 m sideways", "%.3f m" % max_h)
	var scaled: bool = true
	for i in 100:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 30.0)
		var a: Vector2 = Ocean.horizontal(p, t, 18.0)
		var b: Vector2 = Ocean.horizontal(p, t, 10.0)
		# the swell pinch scales with wind_scale, the chop adds on top: compare a
		# calm-consistent point by removing the chop
		var ah: Vector2 = Ocean.horizontal(p, t, 18.0) - Ocean.chop_horizontal(p, t, 18.0)
		var bh: Vector2 = Ocean.horizontal(p, t, 10.0) - Ocean.chop_horizontal(p, t, 10.0)
		if absf(ah.x - 1.6 * bh.x) > 1.0e-4 or absf(ah.y - 1.6 * bh.y) > 1.0e-4:
			scaled = false
	ok(scaled, "the swell pinch scales with the same wind_scale as the height")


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
		var n: Vector3 = Ocean.normal(p, t, 16.0)
		if absf(n.length() - 1.0) > 1.0e-4:
			unit = false
		if n.y <= 0.4:
			up = false
		if Vector2(n.x, n.z).length() > 0.05:
			tilted += 1
		if i < 200:
			var e: float = 0.1
			var dpx: Vector3 = Ocean.displaced(p + Vector2(e, 0.0), t, 16.0) - Ocean.displaced(p - Vector2(e, 0.0), t, 16.0)
			var dpz: Vector3 = Ocean.displaced(p + Vector2(0.0, e), t, 16.0) - Ocean.displaced(p - Vector2(0.0, e), t, 16.0)
			var nfd: Vector3 = (dpz / (2.0 * e)).cross(dpx / (2.0 * e)).normalized()
			worst_fd = maxf(worst_fd, 1.0 - n.dot(nfd))
			var n2: Vector3 = Ocean.normal(p + Vector2(0.25, 0.0), t, 16.0)
			worst_jump = maxf(worst_jump, n.distance_to(n2))
	ok(unit, "every normal has length 1 (with chop on)", "within 1e-4")
	ok(up, "every normal points upwards", "n.y > 0.4")
	ok(tilted > 100, "the surface tilts the normal away from vertical", "%d/300 tilted" % tilted)
	ok(worst_fd < 3.0e-4, "the analytic normal matches the finite-difference normal",
			"worst 1-dot %.8f" % worst_fd)
	ok(worst_jump < 0.6, "the normal does not jump between 0.25 m neighbours", "%.4f" % worst_jump)
	ok(Ocean.normal(Vector2(11.5, -42.25), 7.5, 10.0) == Ocean.normal(Vector2(11.5, -42.25), 7.5, 10.0),
			"normal is bit-reproducible")
	var tilt_lo: float = 0.0
	var tilt_hi: float = 0.0
	for i in 200:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 20.0)
		tilt_lo += Vector2(Ocean.normal(p, t, 3.0).x, Ocean.normal(p, t, 3.0).z).length()
		tilt_hi += Vector2(Ocean.normal(p, t, 18.0).x, Ocean.normal(p, t, 18.0).z).length()
	ok(tilt_hi > tilt_lo * 1.5, "a gale tilts the normals further than a calm",
			"%.4f vs %.4f" % [tilt_hi / 200.0, tilt_lo / 200.0])


# ----------------------------------------------------------------------- slope

func _test_slope() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 13579
	var lo: float = 0.0
	var hi: float = 0.0
	var finite: bool = true
	for i in 800:
		var s: float = Ocean.slope(_rand_pos(rng), rng.randf_range(0.0, 30.0), 10.0)
		if not is_finite(s):
			finite = false
		lo = minf(lo, s)
		hi = maxf(hi, s)
	ok(finite, "slope() is finite everywhere")
	ok(lo >= -1.0e-6, "slope() is never negative")
	ok(hi > 0.15 and hi < 1.2, "the slope field reaches a real wave face", "max %.3f" % hi)
	var s3: float = 0.0
	var s18: float = 0.0
	for i in 400:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 20.0)
		s3 = maxf(s3, Ocean.slope(p, t, 3.0))
		s18 = maxf(s18, Ocean.slope(p, t, 18.0))
	ok(s18 > s3 * 2.0, "a gale is a much steeper sea than a calm", "%.3f vs %.3f" % [s18, s3])
	var s0: float = 0.0
	var s10: float = 0.0
	for i in 200:
		var p0: Vector2 = _rand_pos(rng)
		var t0: float = rng.randf_range(0.0, 20.0)
		s0 = maxf(s0, Ocean.slope(p0, t0, 0.0))
		s10 = maxf(s10, Ocean.slope(p0, t0, 10.0))
	ok(s0 < s10 * 0.35, "a dead calm is a quarter-scale swell, not a millpond", "%.3f vs %.3f" % [s0, s10])
	# slope agrees with a finite-difference gradient of height (pinch aside, < 30 %)
	var worst_gap: float = 0.0
	for i in 120:
		var p: Vector2 = _rand_pos(rng)
		var t: float = rng.randf_range(0.0, 20.0)
		var e: float = 0.5
		var gx: float = (Ocean.height(p + Vector2(e, 0.0), t, 12.0) - Ocean.height(p - Vector2(e, 0.0), t, 12.0)) / (2.0 * e)
		var gz: float = (Ocean.height(p + Vector2(0.0, e), t, 12.0) - Ocean.height(p - Vector2(0.0, e), t, 12.0)) / (2.0 * e)
		var fd: float = sqrt(gx * gx + gz * gz)
		var an: float = Ocean.slope(p, t, 12.0)
		# the analytic normal carries the crest pinch, so it is the steeper of the two
		worst_gap = maxf(worst_gap, an / maxf(fd, 1.0e-4))
	ok(worst_gap > 0.8 and worst_gap < 4.0, "slope() tracks the height gradient (pinch adds to it)",
			"analytic / fd max %.2f" % worst_gap)


# ----------------------------------------------------------------------- crest

func _test_crest() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1357
	for w in [3.0, 10.0, 18.0]:
		var inside: bool = true
		for i in 300:
			var c: float = Ocean.whitecap(_rand_pos(rng), rng.randf_range(0.0, 30.0), w)
			if not is_finite(c) or c < 0.0 or c > 1.0:
				inside = false
		ok(inside, "whitecap stays inside 0..1 at wind %.0f" % w)

	# THE contract rule: no foam below the slope threshold
	var viol: int = 0
	var below: int = 0
	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 24680
	for i in 600:
		var p: Vector2 = _rand_pos(rng_b, 500.0)
		var t: float = rng_b.randf_range(0.0, 20.0)
		for w in [6.0, 10.0, 14.0]:
			var s: float = Ocean.slope(p, t, w)
			if s <= Ocean.WHITECAP_SLOPE:
				below += 1
				if Ocean.whitecap(p, t, w) > 0.0:
					viol += 1
	ok(below > 200, "most samples sit below the whitecap slope threshold", "%d/1800" % below)
	ok(viol == 0, "no foam at or below the whitecap slope threshold", "%d violations" % viol)
	ok(Ocean.whitecap_gate(Vector2(10.0, 10.0), 0.0, 0.0) == 0.0, "a flat calm has no whitecap gate")

	# only steep faces foam: every point with a high gate also has slope >= threshold
	var gate_ok: bool = true
	var rng_c := RandomNumberGenerator.new()
	rng_c.seed = 97531
	for i in 400:
		var p: Vector2 = _rand_pos(rng_c, 400.0)
		var t: float = rng_c.randf_range(0.0, 20.0)
		var g: float = Ocean.whitecap_gate(p, t, 16.0)
		if g > 0.0 and Ocean.slope(p, t, 16.0) <= Ocean.WHITECAP_SLOPE:
			gate_ok = false
	ok(gate_ok, "whitecap_gate is zero wherever the slope is below threshold")

	var total: int = 2500
	var zero: int = 0
	var top: float = 0.0
	var distinct: Dictionary = {}
	var best_p := Vector2.ZERO
	var best_h: float = -1e9
	var worst_p := Vector2.ZERO
	var worst_h: float = 1e9
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 9753
	for i in total:
		var p: Vector2 = _rand_pos(rng2)
		var c: float = Ocean.whitecap(p, 2.0, 13.0)
		if c <= 0.0:
			zero += 1
		else:
			distinct[int(c * 20.0)] = true
		top = maxf(top, c)
		var h: float = Ocean.height(p, 2.0, 13.0)
		if h > best_h:
			best_h = h
			best_p = p
		if h < worst_h:
			worst_h = h
			worst_p = p
	ok(zero > total * 1 / 4, "over a quarter of the sea carries no whitecap at wind 13", "%d/%d dry" % [zero, total])
	ok(top > 0.05, "some faces do foam at wind 13", "max %.3f" % top)
	ok(distinct.size() > 3, "the hash break-up makes crest foam patchy, not uniform", "%d levels" % distinct.size())
	# the deepest trough is usually broad and flat, so it foams little (a steep
	# trough face can foam — the gate is the slope, not the height)
	ok(Ocean.whitecap(worst_p, 2.0, 13.0) < 0.35, "the deepest trough carries little foam",
			"%.3f at slope %.3f" % [Ocean.whitecap(worst_p, 2.0, 13.0), Ocean.slope(worst_p, 2.0, 13.0)])
	var flat_p := Vector2.ZERO
	var flat_s: float = 1.0e9
	for i in 400:
		var p: Vector2 = _rand_pos(rng2)
		var sl: float = Ocean.slope(p, 2.0, 13.0)
		if sl < flat_s:
			flat_s = sl
			flat_p = p
	ok(Ocean.whitecap(flat_p, 2.0, 13.0) == 0.0, "the flattest face carries no foam at all",
			"slope %.3f" % flat_s)
	ok(Ocean.crest(best_p, 2.0, 13.0) == Ocean.whitecap(best_p, 2.0, 13.0),
			"crest() is the slope-gated whitecap mask")

	var sum18: float = 0.0
	var sum3: float = 0.0
	var max18: float = 0.0
	var pointwise: bool = true
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 4321
	for i in 200:
		var p: Vector2 = _rand_pos(rng3)
		var t: float = rng3.randf_range(0.0, 25.0)
		var c3: float = Ocean.whitecap(p, t, 3.0)
		var c18: float = Ocean.whitecap(p, t, 18.0)
		sum3 += c3
		sum18 += c18
		max18 = maxf(max18, c18)
		if c18 < c3 - 1.0e-6:
			pointwise = false
	ok(pointwise, "a gale never foams less than a calm at the same point")
	ok(sum18 / 200.0 > sum3 / 200.0, "mean whitecap foam rises with wind",
			"%.4f vs %.4f" % [sum18 / 200.0, sum3 / 200.0])
	ok(max18 > 0.2, "wind 18 produces real white water", "max %.3f" % max18)
	ok(Ocean.whitecap(best_p, 2.0, 13.0) == Ocean.whitecap(best_p, 2.0, 13.0), "whitecap is bit-reproducible")
	var extremes_ok: bool = true
	for w in [NAN, INF, -INF, -10.0, 1.0e9]:
		for t in [NAN, 1.0e9]:
			var c: float = Ocean.whitecap(Vector2(12.0, -8.0), t, w)
			if not is_finite(c) or c < 0.0 or c > 1.0:
				extremes_ok = false
	ok(extremes_ok, "whitecap is finite and inside 0..1 for absurd wind and time")


# -------------------------------------------------------------- autocorrelation

## Radial (8 directions) and along-x autocorrelation of the height field. A 62 m
## swell is anti-correlated at a 30 m lag by definition; the radial number is the
## one a top-down read sees, the along-x number is reported for the record.
func _acf(lag: float, t: float, d: Vector2, wind: float, step: float = 0.75, n: int = 1200) -> float:
	var l: int = int(round(lag / step))
	var h := PackedFloat32Array()
	h.resize(n)
	for i in n:
		h[i] = Ocean.height(d * (float(i) * step), t, wind)
	var mean: float = 0.0
	for i in n:
		mean += h[i]
	mean /= float(n)
	var num: float = 0.0
	var den: float = 0.0
	for i in n - l:
		num += (h[i] - mean) * (h[i + l] - mean)
	for i in n:
		den += (h[i] - mean) * (h[i] - mean)
	return num / maxf(den, 1.0e-9)


func _test_autocorrelation() -> void:
	for lag in [30.0, 62.0]:
		var rad: float = 0.0
		var axs: float = 0.0
		var times := [0.0, 4.0, 9.0, 15.0]
		for t in times:
			var acc: float = 0.0
			for k in 8:
				var ang: float = float(k) * PI / 8.0
				acc += _acf(lag, t, Vector2(cos(ang), sin(ang)), 10.0)
			rad += acc / 8.0
			axs += _acf(lag, t, Vector2(1, 0), 10.0)
		acf_radial[str(int(lag))] = rad / float(times.size())
		acf_axis[str(int(lag))] = axs / float(times.size())
	ok(absf(float(acf_radial["30"])) < 0.35, "autocorrelation at 30 m lag is under 0.35 (radial)",
			"%.4f" % float(acf_radial["30"]))
	ok(absf(float(acf_radial["62"])) < 0.35, "autocorrelation at the 62 m crest spacing is under 0.35 (radial)",
			"%.4f" % float(acf_radial["62"]))
	ok(absf(float(acf_axis["30"])) < 0.85, "along the swell axis the 30 m lag is a half-crest anti-correlation",
			"%.4f" % float(acf_axis["30"]))
	ok(absf(float(acf_axis["62"])) < 0.90, "along-x at 62 m is broken up by the warp, not a marching train",
			"%.4f" % float(acf_axis["62"]))
	# calm and gale behave the same way: the pattern is not wind dependent
	var gale: float = 0.0
	for k in 8:
		var ang2: float = float(k) * PI / 8.0
		gale += _acf(30.0, 6.0, Vector2(cos(ang2), sin(ang2)), 18.0)
	gale /= 8.0
	ok(absf(gale) < 0.45, "the 30 m radial correlation stays low in a gale too", "%.4f" % gale)


# ----------------------------------------------------------------- foam coverage

func _test_foam_coverage() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101
	var n: int = 3000
	var pts: Array = []
	for i in n:
		pts.append([_rand_pos(rng, 400.0), rng.randf_range(0.0, 20.0)])
	for w in [10.0, 13.0, 16.0]:
		var hit50: int = 0
		var hit25: int = 0
		var acc: float = 0.0
		for it in pts:
			var c: float = Ocean.whitecap(it[0], it[1], w)
			acc += c
			if c > 0.5:
				hit50 += 1
			if c > 0.25:
				hit25 += 1
		foam_cov[str(int(w))] = 100.0 * float(hit50) / float(n)
		ok(float(hit50) / float(n) < 0.30, "wind %.0f foam coverage (mask > 0.5) stays under 30 %%" % w,
				"%.2f %%" % (100.0 * float(hit50) / float(n)))
		ok(acc / float(n) > 0.001, "wind %.0f mean foam is above the flat-sea floor" % w,
				"%.4f" % (acc / float(n)))
	ok(float(foam_cov["16"]) > float(foam_cov["10"]) * 3.0, "a gale carries at least 3x the whitecap coverage of wind 10",
			"%.2f %% vs %.2f %%" % [float(foam_cov["16"]), float(foam_cov["10"])])
	ok(float(foam_cov["16"]) > 3.0, "wind 16 shows whitecaps over a real share of the sea",
			"%.2f %%" % float(foam_cov["16"]))


# ----------------------------------------------------------------------- shore

func _test_shore() -> void:
	ok(approx(Ocean.shore_band(0.0), 1.0, 1.0e-6), "the surf band is full at the waterline", "%.4f" % Ocean.shore_band(0.0))
	ok(approx(Ocean.shore_band(3.0), 0.5, 1.0e-6), "the surf band is half at 3 m of water", "%.4f" % Ocean.shore_band(3.0))
	ok(Ocean.shore_band(6.0) == 0.0, "the surf band is gone at 6 m of water", "%.4f" % Ocean.shore_band(6.0))
	ok(Ocean.shore_band(100.0) == 0.0, "open ocean has no surf band")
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
	# the visible band is 3-6 m wide: find the outer edge where the pulsed mask dies
	var edge: float = 0.0
	for i in 120:
		var d2: float = float(i) * 0.05
		if Ocean.shore_foam(d2, 0.0) > 0.02:
			edge = d2
	ok(edge >= 3.0 and edge <= 6.0, "the shore foam band is 3-6 m wide", "%.2f m at the pulse peak" % edge)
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
	ok(is_finite(Ocean.shore_foam(NAN, 0.0)) and Ocean.shore_foam(NAN, 0.0) >= 0.0, "NaN depth stays finite")
	ok(Ocean.shore_band(INF) == 0.0, "infinite depth means no surf band")


# ----------------------------------------------------------------------- light

func _test_light() -> void:
	ok(approx(Ocean.fresnel(1.0), 0.02, 1.0e-6), "fresnel is 2 % head-on", "%.4f" % Ocean.fresnel(1.0))
	ok(approx(Ocean.fresnel(0.0), 1.0, 1.0e-6), "fresnel is total at grazing", "%.4f" % Ocean.fresnel(0.0))
	var mid: float = Ocean.fresnel(0.5)
	ok(mid > 0.02 and mid < 0.2, "fresnel at a 60 deg view is a sheen, not a mirror", "%.4f" % mid)
	var monotonic: bool = true
	var prev: float = 2.0
	for i in 21:
		var f: float = Ocean.fresnel(float(i) / 20.0)
		if f > prev + 1.0e-9:
			monotonic = false
		prev = f
	ok(monotonic, "fresnel falls monotonically as the view turns away from grazing")
	ok(approx(Ocean.DEEP_COLOR.r, 0.02, 1.0e-6), "deep colour r is 0.02")
	ok(approx(Ocean.DEEP_COLOR.g, 0.09, 1.0e-6), "deep colour g is 0.09")
	ok(approx(Ocean.DEEP_COLOR.b, 0.13, 1.0e-6), "deep colour b is 0.13")
	ok(approx(Ocean.SHALLOW_COLOR.r, 0.10, 1.0e-6) and approx(Ocean.SHALLOW_COLOR.g, 0.35, 1.0e-6)
			and approx(Ocean.SHALLOW_COLOR.b, 0.38, 1.0e-6),
			"shallow colour is 0.10 / 0.35 / 0.38")
	ok(Ocean.depth_colour(0.0).is_equal_approx(Ocean.SHALLOW_COLOR), "depth colour at 0 is the shallow colour")
	ok(Ocean.depth_colour(1.0).is_equal_approx(Ocean.DEEP_COLOR), "depth colour at 1 is the deep colour")
	ok(Ocean.depth_colour(0.3).b > Ocean.depth_colour(0.9).b, "the shallow water is bluer than the deep")
	ok(Ocean.depth_colour(0.0).g > Ocean.depth_colour(1.0).g, "the shallow water is greener than the deep")
	# the deep sea must not read as a black void at the game's camera pitch (ndv ~ 0.83)
	var top_col: Color = Ocean.surface_colour(1.0, 0.83)
	ok(top_col.b > Ocean.DEEP_COLOR.b + 0.02, "the sky bounce lifts the deepest water off black",
			"%.3f -> %.3f" % [Ocean.DEEP_COLOR.b, top_col.b])
	ok(Ocean.surface_colour(1.0, 0.0).b > top_col.b, "at grazing the fresnel sheen adds more sky than head-on")
	ok(Ocean.surface_colour(0.0, 0.83).g > 0.35, "shallow water stays turquoise after the sky mix",
			"%.3f" % Ocean.surface_colour(0.0, 0.83).g)
	ok(Ocean.surface_colour(1.0, 0.83).b > Ocean.surface_colour(1.0, 0.83).r,
			"the deep sea keeps a blue cast (b > r)")
	ok(approx(Ocean.SKY_BOUNCE, 0.10, 1.0e-9) and approx(Ocean.FRESNEL_SHEEN, 0.62, 1.0e-9),
			"the sky bounce and sheen caps are the tuned values")

	var sv: Vector3 = Ocean.sun_vector(12.0, 30.0)
	ok(absf(sv.x - 0.180) < 0.001 and absf(sv.y - 0.5) < 0.001 and absf(sv.z + 0.847) < 0.001,
			"sun_vector(12, 30) reproduces the shipped light_dir (0.180, 0.500, -0.847)",
			"%.4f %.4f %.4f" % [sv.x, sv.y, sv.z])
	ok(absf(Ocean.sun_vector(90.0, 20.0).x - cos(deg_to_rad(20.0))) < 1.0e-5,
			"sun_vector azimuth 90 points along +x")
	ok(Ocean.sun_vector(0.0, 45.0).z < -0.7, "sun_vector azimuth 0 points to -z (north)")
	ok(Ocean.sun_vector(10.0, 200.0).y < 1.0 and Ocean.sun_vector(10.0, 200.0).y > 0.99,
			"an elevation past the zenith is clamped just under vertical")
	ok(absf(Ocean.sun_vector(10.0, 200.0).length() - 1.0) < 1.0e-6, "sun_vector is unit length")
	var el_ok: bool = true
	for el in [15.0, 45.0, 89.0]:
		if Ocean.sun_vector(30.0, el).y <= 0.05:
			el_ok = false
	if Ocean.sun_vector(30.0, 0.0).y != 0.0:
		el_ok = false
	ok(el_ok, "a sun above the horizon always has a positive y (0 at the horizon)")

	ok(approx(Ocean.horizon_haze(100.0), 0.0, 1.0e-6), "no horizon haze at 100 m")
	ok(approx(Ocean.horizon_haze(280.0), 0.0, 1.0e-6), "no horizon haze at the haze start")
	ok(approx(Ocean.horizon_haze(420.0), Ocean.HAZE_MAX, 1.0e-6), "haze is full at the far edge", "%.3f" % Ocean.horizon_haze(420.0))
	ok(Ocean.horizon_haze(380.0) > Ocean.horizon_haze(340.0), "haze grows with distance")
	ok(Ocean.horizon_haze(1200.0) <= Ocean.HAZE_MAX + 1.0e-6, "haze never overshoots its maximum")
	ok(Ocean.horizon_haze(250.0) < 0.05, "the charted view distance stays clear of haze",
			"%.4f" % Ocean.horizon_haze(250.0))
	ok(Ocean.horizon_haze(320.0) < 0.10, "mid-frame water keeps its colour (haze under 10 %)",
			"%.4f" % Ocean.horizon_haze(320.0))
	ok(Ocean.HAZE_START > 260.0, "the haze starts beyond the charted water distance", "%.0f m" % Ocean.HAZE_START)


# -------------------------------------------------------------------- extremes

func _test_extremes() -> void:
	var winds := [NAN, INF, -INF, -100.0, 1.0e9]
	var all_finite: bool = true
	for w in winds:
		var h: float = Ocean.height(Vector2(25.0, -40.0), 12.0, w)
		if not is_finite(h) or absf(h) > 3.5:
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
		if not is_finite(Ocean.height(p, 1.0, 10.0)):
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
		var c: float = Ocean.whitecap(p, 1.0, 10.0)
		if not is_finite(c) or c < 0.0 or c > 1.0:
			c_finite = false
	ok(c_finite, "whitecap stays inside 0..1 at absurd positions")
	var d_finite: bool = true
	for p in pts:
		var v: Vector3 = Ocean.displaced(p, 1.0, 10.0)
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			d_finite = false
	ok(d_finite, "displaced() stays finite at absurd positions")
	var s_finite: bool = true
	for p in pts:
		if not is_finite(Ocean.slope(p, 1.0, 10.0)):
			s_finite = false
	ok(s_finite, "slope stays finite at absurd positions")
	var t_n: Vector3 = Ocean.normal(Vector2(3.0, 4.0), NAN, 10.0)
	ok(is_finite(t_n.x) and absf(t_n.length() - 1.0) < 1.0e-3, "a NaN time does not poison the normal")
	ok(is_finite(Ocean.hash21(Vector2(NAN, 0.0))) and Ocean.hash21(Vector2(NAN, 0.0)) == 0.5, "hash21 handles NaN")
	ok(is_finite(Ocean.noise2(Vector2(INF, 3.0))) and Ocean.noise2(Vector2(INF, 3.0)) == 0.5, "noise2 handles INF")
	ok(is_finite(Ocean.fresnel(NAN)) and Ocean.fresnel(NAN) == 1.0, "fresnel survives a NaN view dot")
	ok(is_finite(Ocean.horizon_haze(NAN)) and Ocean.horizon_haze(NAN) == 0.0, "haze survives a NaN distance")


# ------------------------------------------------------------------- phase warp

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

	var changed: int = 0
	var sum_sq: float = 0.0
	var total: int = 0
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 4242
	for i in 400:
		var p: Vector2 = _rand_pos(rng2, 700.0)
		var t: float = rng2.randf_range(0.0, 40.0)
		var d: float = Ocean.swell_height(p, t, 10.0) - Ocean.height_unwarped(p, t, 10.0)
		total += 1
		sum_sq += d * d
		if absf(d) > 0.02:
			changed += 1
	var rms: float = sqrt(sum_sq / float(total))
	ok(float(changed) / float(total) > 0.9, "the warp is applied to the visible surface",
			"%d/%d samples differ by >2 cm" % [changed, total])
	ok(rms > 0.08, "the warp moves the surface by centimetres of real amplitude", "rms %.4f m" % rms)

	# the dominant crest really moved: component 0's phase, in metres of crest shift
	var w0: Dictionary = Ocean.WAVES[0]
	var d0: Vector2 = w0["dir"]
	var worst_shift: float = 0.0
	var sum_shift: float = 0.0
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 999
	for i in 300:
		var p: Vector2 = _rand_pos(rng3, 900.0)
		var shift: float = absf(d0.dot(Ocean.warp(p)))
		worst_shift = maxf(worst_shift, shift)
		sum_shift += shift
	var mean_shift: float = sum_shift / 300.0
	ok(worst_shift <= Ocean.WARP_AMP * sqrt(2.0) + 1.0e-3, "a crest moves at most WARP_AMP*sqrt(2) metres", "%.3f m" % worst_shift)
	ok(mean_shift > 2.0, "the average crest is metres out of line with its neighbour", "%.2f m" % mean_shift)
	ok(worst_shift > 6.0, "somewhere the crest is displaced by more than 6 m", "%.2f m" % worst_shift)

	# the warp is time-independent
	var stable: bool = true
	for i in 20:
		var p: Vector2 = _rand_pos(rng3, 400.0)
		if Ocean.warp(p) != Ocean.warp(p):
			stable = false
	ok(stable, "the warp is a fixed distortion (no time term)")


# ----------------------------------------------------------------- swell groups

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

	var same: int = 0
	for i in 200:
		var p: Vector2 = _rand_pos(rng, 800.0)
		if absf(Ocean.amp_mod(p, 0) - Ocean.amp_mod(p, 1)) < 1.0e-4:
			same += 1
	ok(same < 10, "the octaves gain from independent fields", "%d/200 identical" % same)

	# the theoretical crest is unchanged: swell height stays inside max_amplitude()
	var worst: float = 0.0
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 1234
	for i in 1500:
		var p: Vector2 = _rand_pos(rng2, 1500.0)
		var t: float = rng2.randf_range(0.0, 60.0)
		worst = maxf(worst, absf(Ocean.swell_height(p, t, 10.0)))
	ok(worst <= Ocean.max_amplitude(10.0) + 1.0e-3,
			"the tallest swell crest is still within AMP_SUM * wind_scale", "%.3f m" % worst)
	ok(worst > 0.9, "the gained sea still reaches real crests", "%.3f m" % worst)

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


# --------------------------------------------------------------- foam colour

## Wave 8 defect: the mask was computed and the pixels were not there. The colour
## was 0.78 / 0.83 / 0.82 and the fragment mixed it in at `foam * 0.85`, so the
## brightest possible cap landed at 0.66 of a light-grey — never white. These
## assertions hold the foam colour, the alpha remap and the shader to the one
## property that fixes it: mask 1.0 must land on a colour above 0.80 in every
## channel, and the frame must never need a pure-white pixel to get there.
func _test_foam_colour() -> void:
	var f: Color = Ocean.FOAM_COLOR
	ok(f.r > Ocean.FOAM_MIN_CHANNEL, "foam red is above 0.80", "%.3f" % f.r)
	ok(f.g > Ocean.FOAM_MIN_CHANNEL, "foam green is above 0.80", "%.3f" % f.g)
	ok(f.b > Ocean.FOAM_MIN_CHANNEL, "foam blue is above 0.80", "%.3f" % f.b)
	ok(maxf(f.r, maxf(f.g, f.b)) <= Ocean.FOAM_MAX_CHANNEL,
			"the brightest foam channel stays under 0.94 (no pure white)",
			"%.3f" % maxf(f.r, maxf(f.g, f.b)))
	ok(Ocean.foam_lightness() >= 0.06 and Ocean.foam_lightness() <= 0.94,
			"foam lightness sits inside 6..94 %", "%.3f" % Ocean.foam_lightness())
	ok(approx(Ocean.foam_alpha(0.0), 0.0, 1.0e-6), "mask 0 is fully transparent")
	ok(approx(Ocean.foam_alpha(1.0), 1.0, 1.0e-6), "mask 1 is fully opaque")
	ok(approx(Ocean.foam_alpha(Ocean.FOAM_ALPHA_LO), 0.0, 1.0e-6), "the alpha ramp starts at FOAM_ALPHA_LO")
	ok(approx(Ocean.foam_alpha(Ocean.FOAM_ALPHA_HI), 1.0, 1.0e-6), "the alpha ramp saturates at FOAM_ALPHA_HI")
	ok(Ocean.foam_alpha(0.30) > Ocean.foam_alpha(0.12), "alpha rises with the mask")
	ok(Ocean.foam_alpha(0.30) < 0.75, "the alpha ramp is not a hard threshold", "%.3f" % Ocean.foam_alpha(0.30))
	var mono: bool = true
	var prev: float = -1.0
	for i in 21:
		var a: float = Ocean.foam_alpha(float(i) / 20.0)
		if a < prev - 1.0e-9 or a < 0.0 or a > 1.0:
			mono = false
		prev = a
	ok(mono, "foam alpha is monotone and stays inside 0..1")
	ok(approx(Ocean.foam_alpha(NAN), 0.0, 1.0e-6), "a NaN mask gives no foam")
	ok(approx(Ocean.foam_alpha(-4.0), 0.0, 1.0e-6) and approx(Ocean.foam_alpha(9.0), 1.0, 1.0e-6),
			"out-of-range masks clamp")
	ok(is_finite(Ocean.foam_alpha(INF)), "an infinite mask stays finite")

	for base in [Color(0.0, 0.0, 0.0), Ocean.DEEP_COLOR, Ocean.SHALLOW_COLOR, Ocean.SKY_COLOR]:
		var px: Color = Ocean.foam_over(base, 1.0)
		ok(px.r > Ocean.FOAM_MIN_CHANNEL and px.g > Ocean.FOAM_MIN_CHANNEL and px.b > Ocean.FOAM_MIN_CHANNEL,
				"mask 1.0 over %s lands above 0.80 in every channel" % str(base),
				"%.3f %.3f %.3f" % [px.r, px.g, px.b])
	ok(Ocean.foam_over(Ocean.DEEP_COLOR, 0.0).is_equal_approx(Ocean.DEEP_COLOR), "mask 0 leaves the water alone")
	var mid: Color = Ocean.foam_over(Color(0.0, 0.0, 0.0), 0.30)
	ok(mid.r > 0.05 and mid.r < Ocean.FOAM_COLOR.r, "a mid mask sits between the water and the foam", "%.3f" % mid.r)
	var rising: bool = true
	var last: float = -1.0
	for i in 11:
		var c: Color = Ocean.foam_over(Color(0.0, 0.0, 0.0), float(i) / 10.0)
		if c.r < last - 1.0e-9:
			rising = false
		last = c.r
	ok(rising, "the foam result brightens monotonically with the mask")
	ok(Ocean.FOAM_EMIT > 0.25, "foam carries its own emission (lit by the sky dome)", "%.2f" % Ocean.FOAM_EMIT)

	var sh: String = _read(SHADER_PATH)
	ok(sh.find("uniform vec3 foam_color : source_color = vec3(0.890, 0.930, 0.930);") >= 0,
			"the shader's foam colour is the near-white palette value")
	ok(sh.find("col = mix(col, foam_color, foam_a);") >= 0,
			"the fragment mixes the foam colour in with the mask as alpha")
	ok(sh.find("emis += foam_color * foam_a * FOAM_EMIT;") >= 0,
			"the fragment emits a little foam colour")
	ok(sh.find("foam_a * 0.85") < 0 and sh.find("foam * 0.85") < 0 and sh.find("foam_amount") >= 0,
			"the old `foam * 0.85` dimming is gone")
	ok(sh.find("const float FOAM_ALPHA_LO = %.2f;" % Ocean.FOAM_ALPHA_LO) >= 0
			and sh.find("const float FOAM_ALPHA_HI = %.2f;" % Ocean.FOAM_ALPHA_HI) >= 0,
			"the shader carries the foam alpha ramp %.2f / %.2f" % [Ocean.FOAM_ALPHA_LO, Ocean.FOAM_ALPHA_HI])
	ok(sh.find("const float FOAM_EMIT = %.2f;" % Ocean.FOAM_EMIT) >= 0, "the shader carries FOAM_EMIT",
			"%.2f" % Ocean.FOAM_EMIT)
	ok(sh.find("const float FOAM_SPEC_KILL = %.2f;" % Ocean.FOAM_SPEC_KILL) >= 0
			and sh.find("emis *= 1.0 - FOAM_SPEC_KILL * foam_a;") >= 0,
			"the shader kills the sun specular on foam")
	ok(Ocean.FOAM_SPEC_KILL > 0.5, "foam keeps less than half the sun specular",
			"%.2f" % Ocean.FOAM_SPEC_KILL)
	ok(sh.find("smoothstep(FOAM_ALPHA_LO, FOAM_ALPHA_HI, foam_mask)") >= 0,
			"the shader remaps the mask through the alpha ramp")


# ---------------------------------------------------------------- foam scale

## A whitecap has to be >= 6 px across at the gameplay camera (120 m, fov 38,
## 1280 x 800). The estimate is a published model; the measurement below walks
## the mask field across the swell and takes the median run above 0.5, so the
## model cannot drift away from the field it describes.
func _patch_median(wind: float) -> float:
	var d: Vector2 = Ocean.WAVES[0]["dir"]
	var nrm: Vector2 = Vector2(-d.y, d.x)
	var runs: Array = []
	var step: float = 0.2
	for line in 14:
		var base: Vector2 = d * (float(line) * 7.3 - 50.0)
		var run: float = 0.0
		for k in 220:
			if Ocean.whitecap(base + nrm * (float(k) * step - 22.0), 2.0, wind) > 0.5:
				run += step
			elif run > 0.0:
				runs.append(run)
				run = 0.0
		if run > 0.0:
			runs.append(run)
	if runs.is_empty():
		return 0.0
	runs.sort()
	return float(runs[int(0.5 * float(runs.size() - 1) + 0.5)])


func _test_foam_scale() -> void:
	var pxm: float = Ocean.px_per_metre(120.0, 38.0, 800.0)
	ok(absf(pxm - 9.681) < 0.01, "the gameplay camera is 9.68 px per metre", "%.3f" % pxm)
	ok(absf(Ocean.px_per_metre(60.0, 38.0, 800.0) - 2.0 * pxm) < 1.0e-6, "halving the distance doubles the pixel scale")
	ok(absf(Ocean.px_per_metre(120.0, 38.0, 1600.0) - 2.0 * pxm) < 1.0e-6, "doubling the frame height doubles the pixel scale")
	ok(Ocean.px_per_metre(120.0, 20.0, 800.0) > pxm, "a narrower fov magnifies the water")
	ok(Ocean.px_per_metre(400.0, 38.0, 800.0) < pxm, "a further camera shrinks the water")
	ok(is_finite(Ocean.px_per_metre(0.0, 38.0, 800.0)), "a zero distance clamps instead of dividing by zero")
	ok(is_finite(Ocean.px_per_metre(NAN, NAN, NAN)), "NaN camera values fall back to the gameplay camera")

	ok(approx(Ocean.GAMEPLAY_CAM_DIST, 120.0, 1.0e-6), "the gameplay camera distance is 120 m")
	ok(approx(Ocean.GAMEPLAY_CAM_FOV, 38.0, 1.0e-6), "the gameplay camera fov is 38 deg")
	ok(approx(Ocean.GAMEPLAY_CAM_HEIGHT, 800.0, 1.0e-6), "the gameplay camera frame is 800 px tall")

	for w in [8.0, 13.0, 16.0, 22.0]:
		ok(Ocean.foam_px_estimate(w) >= 6.0, "a whitecap is >= 6 px at wind %.0f" % w,
				"%.1f px" % Ocean.foam_px_estimate(w))
	var est: float = Ocean.foam_px_estimate(13.0)
	ok(est >= 6.0, "foam_px_estimate(13) clears the 6 px floor", "%.2f px" % est)
	ok(Ocean.foam_px_estimate(16.0) >= 6.0, "foam_px_estimate(16) clears the 6 px floor",
			"%.2f px" % Ocean.foam_px_estimate(16.0))
	ok(Ocean.foam_px_estimate(22.0) >= 6.0, "foam_px_estimate(22) clears the 6 px floor",
			"%.2f px" % Ocean.foam_px_estimate(22.0))
	var mono: bool = true
	var prev: float = -1.0
	for i in 31:
		var v: float = Ocean.foam_px_estimate(float(i))
		if v < prev - 1.0e-9 or v < 0.0 or v > 64.0:
			mono = false
		prev = v
	ok(mono, "foam_px_estimate grows with wind and stays inside 0..64 px")
	ok(is_finite(Ocean.foam_px_estimate(NAN)) and Ocean.foam_px_estimate(NAN) > 0.0, "a NaN wind gives the calm estimate")
	ok(Ocean.foam_px_estimate(-20.0) == Ocean.foam_px_estimate(0.0), "a negative wind clamps to calm")
	ok(Ocean.foam_patch_metres(13.0) > 1.4 and Ocean.foam_patch_metres(13.0) < 3.2,
			"a cap is a 1.4-3.2 m patch at wind 13", "%.2f m" % Ocean.foam_patch_metres(13.0))

	var m13: float = _patch_median(13.0)
	var m16: float = _patch_median(16.0)
	var e13: float = Ocean.foam_patch_metres(13.0)
	var e16: float = Ocean.foam_patch_metres(16.0)
	ok(m13 > 0.8, "the mask field really has caps to measure at wind 13", "%.2f m" % m13)
	ok(m13 / e13 > 0.6 and m13 / e13 < 1.6, "the estimate matches the measured cap at wind 13",
			"%.2f m measured vs %.2f m modelled" % [m13, e13])
	ok(m16 / e16 > 0.6 and m16 / e16 < 1.6, "the estimate matches the measured cap at wind 16",
			"%.2f m measured vs %.2f m modelled" % [m16, e16])
	ok(m16 * Ocean.px_per_metre(120.0, 38.0, 800.0) >= 6.0, "the measured cap is >= 6 px at wind 16",
			"%.1f px" % (m16 * Ocean.px_per_metre(120.0, 38.0, 800.0)))
	ok(Ocean.foam_px_estimate(16.0) / Ocean.px_per_metre(120.0, 38.0, 800.0) > 1.0,
			"a cap is more than a metre of water across at wind 16")


# ------------------------------------------------------------- foam coverage

## The contract's bands: 2..6 % of the sea covered at wind 13, 6..12 % at wind 16.
## Measured, printed, and cross-checked against the random-sample estimator this
## suite used before, so a threshold change cannot hide behind one sampler.
func _test_foam_coverage_bands() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101
	var pts: Array = []
	for i in 3000:
		pts.append([_rand_pos(rng, 400.0), rng.randf_range(0.0, 20.0)])
	var w13: float = Ocean.coverage_mean(13.0)
	var w16: float = Ocean.coverage_mean(16.0)
	var w10: float = Ocean.coverage_mean(10.0)
	var r13: float = _cov_points(pts, 13.0)
	var r16: float = _cov_points(pts, 16.0)
	foam_cov["mean13"] = w13
	foam_cov["mean16"] = w16
	foam_cov["rng13"] = r13
	foam_cov["rng16"] = r16
	print("--- foam coverage bands: wind 13 %.2f %% (rand %.2f) / wind 16 %.2f %% (rand %.2f) / wind 10 %.2f %%" % [
		w13, r13, w16, r16, w10])
	ok(w13 >= 2.0 and w13 <= 6.0, "wind 13 coverage lands in 2..6 %", "%.2f %%" % w13)
	ok(w16 >= 6.0 and w16 <= 12.0, "wind 16 coverage lands in 6..12 %", "%.2f %%" % w16)
	ok(r13 >= 2.0 and r13 <= 6.0, "the random sampler agrees at wind 13", "%.2f %%" % r13)
	ok(r16 >= 6.0 and r16 <= 12.0, "the random sampler agrees at wind 16", "%.2f %%" % r16)
	ok(absf(w13 - r13) < 3.0, "the two estimators agree at wind 13", "%.2f vs %.2f" % [w13, r13])
	ok(absf(w16 - r16) < 3.0, "the two estimators agree at wind 16", "%.2f vs %.2f" % [w16, r16])
	ok(w16 > w13 * 1.5, "a gale covers much more sea than a fresh breeze", "%.2f vs %.2f" % [w16, w13])
	ok(w13 > w10 * 3.0, "wind 13 covers much more sea than wind 10", "%.2f vs %.2f" % [w13, w10])
	ok(w16 <= 12.0, "a gale is white water, not a white sheet", "%.2f %%" % w16)
	ok(Ocean.coverage(16.0, Ocean.COVERAGE_CLOCK) > 0.0, "coverage reads a non-zero field")
	ok(absf(Ocean.coverage(16.0, 2.0) - Ocean.coverage(16.0, 2.0)) < 1.0e-9, "coverage is deterministic")
	ok(absf(Ocean.coverage(13.0, Ocean.COVERAGE_CLOCK) - Ocean.coverage(13.0, Ocean.COVERAGE_CLOCK_B)) < 2.0,
			"the wind 13 coverage is not a one-phase accident",
			"%.2f vs %.2f" % [Ocean.coverage(13.0, Ocean.COVERAGE_CLOCK), Ocean.coverage(13.0, Ocean.COVERAGE_CLOCK_B)])
	ok(absf(Ocean.coverage(16.0, Ocean.COVERAGE_CLOCK) - Ocean.coverage(16.0, Ocean.COVERAGE_CLOCK_B)) < 2.0,
			"the wind 16 coverage is not a one-phase accident",
			"%.2f vs %.2f" % [Ocean.coverage(16.0, Ocean.COVERAGE_CLOCK), Ocean.coverage(16.0, Ocean.COVERAGE_CLOCK_B)])
	ok(Ocean.coverage_mean(13.0) == Ocean.coverage_mean(13.0), "coverage_mean is deterministic")

	# the gate itself: a harder threshold can never add foam at a fixed point
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 555111
	var viol: int = 0
	for i in 120:
		var p: Vector2 = _rand_pos(rng2, 300.0)
		var t: float = rng2.randf_range(0.0, 20.0)
		if Ocean.whitecap_at(p, t, 16.0, Ocean.DEFAULT_DIR, 0.30, 0.41) > Ocean.whitecap_at(p, t, 16.0, Ocean.DEFAULT_DIR, 0.24, 0.35) + 1.0e-9:
			viol += 1
	ok(viol == 0, "a harder slope gate never adds foam", "%d violations" % viol)
	ok(approx(Ocean.WHITECAP_SLOPE_FULL - Ocean.WHITECAP_SLOPE, Ocean.WHITECAP_SLOPE_RAMP, 1.0e-6),
			"the gate constants agree with the published ramp width")


func _cov_points(pts: Array, wind: float) -> float:
	var hits: int = 0
	for it in pts:
		if Ocean.whitecap(it[0], it[1], wind) > 0.5:
			hits += 1
	return 100.0 * float(hits) / float(pts.size())


# ------------------------------------------------------------------ crest foam

## Wave 11. The old crest *streak* was a ridge drawn along the whole length of a
## crest: on screen it read as long straight white lines across the sea. What is
## asserted here is the replacement — broken crest-bound foam segments:
##   * segments 2..7 m long with 1..3 m gaps along the local crest tangent;
##   * nothing outside the top 22 % of a crest, nothing where slope <= WHITECAP_SLOPE;
##   * no segment longer than 9 m (the on-screen bound at the 120 m camera);
##   * total foam coverage stays 2..12 % of the sea at wind 13..16;
##   * alpha 0.20..0.45, deterministic, and the shader carries the same numbers.
func _test_crest_foam() -> void:
	# --- 1D layout along the tangent: segment lengths and gaps --------------
	var segs: Array = []
	var gaps: Array = []
	var step: float = 0.02
	var run: float = 0.0
	var gap: float = 0.0
	var on: bool = false
	var started: bool = false
	for k in 10000:
		var s: float = float(k) * step
		var v: float = Ocean.crest_foam_layout(s)
		if v > 0.0:
			if not on:
				if started:
					gaps.append(gap)
				started = true
				on = true
				run = 0.0
				gap = 0.0
			run += step
		else:
			if on:
				segs.append(run)
				on = false
				gap = 0.0
			gap += step
	segs.sort()
	gaps.sort()
	print("--- ocean: crest foam layout: %d segments %.2f..%.2f m (mean %.2f), %d gaps %.2f..%.2f m (mean %.2f)" % [
		segs.size(), float(segs[0]), float(segs[segs.size() - 1]), _mean(segs),
		gaps.size(), float(gaps[0]), float(gaps[gaps.size() - 1]), _mean(gaps)])
	ok(segs.size() >= 25, "the layout breaks 200 m into segments", "%d segments" % segs.size())
	ok(float(segs[0]) >= Ocean.CREST_FOAM_SEG_MIN - 0.05, "no segment is shorter than the 2 m minimum",
			"min %.2f m" % float(segs[0]))
	ok(float(segs[segs.size() - 1]) <= Ocean.CREST_FOAM_SEG_MAX + 0.05, "no segment is longer than the 7 m maximum",
			"max %.2f m" % float(segs[segs.size() - 1]))
	ok(float(segs[segs.size() - 1]) <= Ocean.CREST_FOAM_MAX_SCREEN,
			"no segment is longer than 9 m on screen at dist 120",
			"max %.2f m <= %.1f m" % [float(segs[segs.size() - 1]), Ocean.CREST_FOAM_MAX_SCREEN])
	ok(gaps.size() >= 25, "the crest line is broken into segments (gaps exist)", "%d gaps" % gaps.size())
	ok(float(gaps[0]) >= Ocean.CREST_FOAM_GAP_MIN - 0.05, "no gap is shorter than the 1 m minimum",
			"min %.2f m" % float(gaps[0]))
	ok(float(gaps[gaps.size() - 1]) <= Ocean.CREST_FOAM_GAP_MAX + 0.05, "no gap is longer than the 3 m maximum",
			"max %.2f m" % float(gaps[gaps.size() - 1]))
	ok(approx(Ocean.CREST_FOAM_SEG_MIN, 2.0, 1.0e-9) and approx(Ocean.CREST_FOAM_SEG_MAX, 7.0, 1.0e-9)
			and approx(Ocean.CREST_FOAM_GAP_MIN, 1.0, 1.0e-9) and approx(Ocean.CREST_FOAM_GAP_MAX, 3.0, 1.0e-9),
			"the published bounds are 2..7 m segments and 1..3 m gaps")
	ok(Ocean.crest_foam_max_px() <= Ocean.CREST_FOAM_MAX_SCREEN
			* Ocean.px_per_metre(Ocean.GAMEPLAY_CAM_DIST, Ocean.GAMEPLAY_CAM_FOV, Ocean.GAMEPLAY_CAM_HEIGHT),
			"the longest segment stays under 9 m at the 120 m gameplay camera",
			"%.1f px = %.2f m" % [Ocean.crest_foam_max_px(), Ocean.CREST_FOAM_SEG_MAX])
	ok(Ocean.crest_foam_layout(12.34) == Ocean.crest_foam_layout(12.34)
			and is_finite(Ocean.crest_foam_layout(NAN)) and Ocean.crest_foam_layout(NAN) == 0.0,
			"the layout is pure and finite")

	# --- the field: only inside a crest top and only where the slope breaks --
	var rng := RandomNumberGenerator.new()
	rng.seed = 24680
	var inside: bool = true
	var slope_viol: int = 0
	var trough_max: float = 0.0
	var trough_n: int = 0
	var top_n: int = 0
	var top_val: float = 0.0
	var calm_max: float = 0.0
	var foam_pts: Array = []
	for i in 900:
		var p: Vector2 = _rand_pos(rng, 400.0)
		var t: float = rng.randf_range(0.0, 20.0)
		var f: float = Ocean.crest_foam(p, t, 16.0)
		if not is_finite(f) or f < 0.0 or f > 1.0:
			inside = false
		var rel: float = Ocean.crest_rel(p, t, 16.0)
		if rel < Ocean.CREST_FOAM_REL:
			trough_n += 1
			trough_max = maxf(trough_max, f)
		else:
			top_n += 1
			top_val = maxf(top_val, f)
			if f > 0.0:
				if Ocean.slope(p, t, 16.0) <= Ocean.WHITECAP_SLOPE:
					slope_viol += 1
				if foam_pts.size() < 40:
					foam_pts.append([p, t])
		calm_max = maxf(calm_max, Ocean.crest_foam(p, t, 3.0))
	ok(inside, "crest foam stays inside 0..1 at wind 16")
	ok(trough_n > 500, "most samples sit outside the crest top", "%d/900" % trough_n)
	ok(trough_max == 0.0, "no foam outside the top 22 % of a crest",
			"max %.4f over %d samples" % [trough_max, trough_n])
	ok(top_n > 50 and top_val > 0.10, "a crest top really carries foam",
			"%d samples, max %.3f" % [top_n, top_val])
	ok(approx(Ocean.CREST_FOAM_REL, 0.78, 1.0e-9), "the crest gate is the top 22 % of a crest",
			"%.2f" % Ocean.CREST_FOAM_REL)
	ok(slope_viol == 0, "no foam appears where slope <= WHITECAP_SLOPE",
			"%d violations over %d foam points" % [slope_viol, foam_pts.size()])
	ok(foam_pts.size() >= 3, "foam points were sampled for the run measurements", "%d" % foam_pts.size())
	ok(calm_max <= 0.05, "a calm sea carries no crest foam", "max %.4f at wind 3" % calm_max)

	# deterministic and pure: same inputs, same value, no state
	var same: bool = true
	var animates: bool = false
	for it in foam_pts:
		if Ocean.crest_foam(it[0], it[1], 16.0) != Ocean.crest_foam(it[0], it[1], 16.0):
			same = false
		if absf(Ocean.crest_foam(it[0], it[1], 16.0) - Ocean.crest_foam(it[0], it[1] + 0.5, 16.0)) > 1.0e-4:
			animates = true
	ok(same, "crest foam is bit-reproducible for equal (pos, t, wind)")
	ok(animates, "crest foam moves with the wave clock")
	ok(is_finite(Ocean.crest_foam(Vector2(NAN, 1.0), NAN, INF))
			and Ocean.crest_foam(Vector2(NAN, 1.0), NAN, INF) >= 0.0,
			"absurd positions, times and winds stay finite")

	# --- the tangent follows the local crest, not a fixed ruler direction ----
	var d: Vector2 = Ocean.WAVES[0]["dir"]
	var fixed_tang: Vector2 = Vector2(-d.y, d.x)
	var k0: float = Ocean.TAU_F / 62.0
	var max_dev: float = 0.0
	var unit_ok: bool = true
	var perp_mis: float = 0.0
	var rng_t := RandomNumberGenerator.new()
	rng_t.seed = 777
	for i in 60:
		var p: Vector2 = _rand_pos(rng_t, 400.0)
		var tan: Vector2 = Ocean.crest_tangent(p)
		if absf(tan.length() - 1.0) > 1.0e-4:
			unit_ok = false
		max_dev = maxf(max_dev, rad_to_deg(acos(clampf(tan.dot(fixed_tang), -1.0, 1.0))))
		var e: float = 0.4
		var gx: float = (k0 * d.dot(p + Vector2(e, 0.0) + Ocean.warp(p + Vector2(e, 0.0)))
				- k0 * d.dot(p - Vector2(e, 0.0) + Ocean.warp(p - Vector2(e, 0.0)))) / (2.0 * e)
		var gz: float = (k0 * d.dot(p + Vector2(0.0, e) + Ocean.warp(p + Vector2(0.0, e)))
				- k0 * d.dot(p - Vector2(0.0, e) + Ocean.warp(p - Vector2(0.0, e)))) / (2.0 * e)
		var g := Vector2(gx, gz)
		if g.length() > 1.0e-6:
			var ang: float = rad_to_deg(acos(clampf(absf(tan.dot(g.normalized())), 0.0, 1.0)))
			perp_mis = maxf(perp_mis, absf(90.0 - ang))
	ok(unit_ok, "the crest tangent is a unit vector")
	ok(max_dev > 2.0 and max_dev < 25.0,
			"the tangent follows the warp instead of a fixed ruler direction",
			"max %.1f deg off the unwarped crest direction" % max_dev)
	ok(perp_mis < 5.0, "the tangent is perpendicular to the local phase gradient",
			"max %.2f deg error" % perp_mis)

	# --- measured along the tangent in the field: no run longer than 9 m -----
	var longest: float = 0.0
	var runs: int = 0
	for it in foam_pts:
		var p0: Vector2 = it[0]
		var tt: float = it[1]
		var tan0: Vector2 = Ocean.crest_tangent(p0)
		var step2: float = 0.15
		var back: float = 0.0
		var k: int = 1
		while k < 80 and Ocean.crest_foam(p0 - tan0 * (float(k) * step2), tt, 16.0) > 0.0:
			back += step2
			k += 1
		var fwd: float = 0.0
		k = 1
		while k < 80 and Ocean.crest_foam(p0 + tan0 * (float(k) * step2), tt, 16.0) > 0.0:
			fwd += step2
			k += 1
		longest = maxf(longest, back + fwd)
		runs += 1
	print("--- ocean: crest foam longest run along the tangent %.2f m over %d foam points" % [longest, runs])
	ok(runs >= 3, "runs were measured from foam points", "%d points" % runs)
	ok(longest <= Ocean.CREST_FOAM_MAX_SCREEN, "no crest foam run is longer than 9 m on screen",
			"longest %.2f m" % longest)

	# --- coverage: the broken crest foam fits inside the 2..12 % band --------
	var t13: float = Ocean.coverage_total(13.0, Ocean.COVERAGE_CLOCK)
	var t16: float = Ocean.coverage_total(16.0, Ocean.COVERAGE_CLOCK)
	var t13b: float = Ocean.coverage_total(13.0, Ocean.COVERAGE_CLOCK_B)
	var t16b: float = Ocean.coverage_total(16.0, Ocean.COVERAGE_CLOCK_B)
	var c13: float = Ocean.coverage_crest_foam(13.0, Ocean.COVERAGE_CLOCK)
	var c16: float = Ocean.coverage_crest_foam(16.0, Ocean.COVERAGE_CLOCK)
	print("--- ocean: total foam coverage wind 13 %.2f %% / %.2f %%  wind 16 %.2f %% / %.2f %%  (crest foam alone 13 %.2f %% / 16 %.2f %%)" % [
		t13, t13b, t16, t16b, c13, c16])
	ok(t13 >= 2.0 and t13 <= 12.0, "total foam coverage at wind 13 is inside 2..12 %", "%.2f %%" % t13)
	ok(t16 >= 2.0 and t16 <= 12.0, "total foam coverage at wind 16 is inside 2..12 %", "%.2f %%" % t16)
	ok(t13b >= 2.0 and t13b <= 12.0, "total coverage at wind 13 holds for the second wave clock", "%.2f %%" % t13b)
	ok(t16b >= 2.0 and t16b <= 12.0, "total coverage at wind 16 holds for the second wave clock", "%.2f %%" % t16b)
	ok(c16 >= 0.2 and c16 <= 4.0, "crest foam covers a real but small share of the sea at wind 16",
			"%.2f %%" % c16)
	ok(c16 > c13, "a gale carries more crest foam than a fresh breeze", "%.2f vs %.2f %%" % [c16, c13])
	ok(t16 >= Ocean.coverage(16.0, Ocean.COVERAGE_CLOCK) - 1.0e-9 and t13 >= Ocean.coverage(13.0, Ocean.COVERAGE_CLOCK) - 1.0e-9,
			"the total never hides the whitecap term")
	# the whole 13..16 band the contract pins, not only its ends
	var band_ok: bool = true
	var band_detail: String = ""
	for wq in [13.0, 14.0, 15.0, 16.0]:
		var cq: float = Ocean.coverage_total(wq, Ocean.COVERAGE_CLOCK)
		band_detail += "%.0f:%.2f%% " % [wq, cq]
		if cq < 2.0 or cq > 12.0:
			band_ok = false
	ok(band_ok, "total foam coverage stays inside 2..12 % across wind 13..16", band_detail)

	# --- alpha 0.20..0.45 ----------------------------------------------------
	ok(Ocean.crest_foam_alpha(0.0) == 0.0, "no segment, no alpha")
	ok(approx(Ocean.CREST_FOAM_ALPHA_LO, 0.20, 1.0e-9) and approx(Ocean.CREST_FOAM_ALPHA_HI, 0.45, 1.0e-9),
			"the published crest-foam alpha is 0.20..0.45",
			"%.2f..%.2f" % [Ocean.CREST_FOAM_ALPHA_LO, Ocean.CREST_FOAM_ALPHA_HI])
	var alpha_ok: bool = true
	for i in range(1, 21):
		var a: float = Ocean.crest_foam_alpha(float(i) / 20.0)
		if a < Ocean.CREST_FOAM_ALPHA_LO - 1.0e-6 or a > Ocean.CREST_FOAM_ALPHA_HI + 1.0e-6:
			alpha_ok = false
	ok(alpha_ok, "every crest-foam alpha sits inside 0.20..0.45")
	ok(Ocean.crest_foam_alpha(1.0) > Ocean.crest_foam_alpha(0.2),
			"a stronger mask gives a stronger alpha",
			"%.2f vs %.2f" % [Ocean.crest_foam_alpha(1.0), Ocean.crest_foam_alpha(0.2)])
	ok(Ocean.crest_foam_alpha(NAN) == 0.0 and Ocean.crest_foam_alpha(9.0) <= Ocean.CREST_FOAM_ALPHA_HI,
			"absurd masks clamp instead of saturating white")

	# --- the shader carries the same model -----------------------------------
	var sh: String = _read(SHADER_PATH)
	ok(sh.find("float crest_foam_layout(") >= 0, "the shader carries crest_foam_layout()")
	ok(sh.find("float crest_foam_field(vec2 p, float t, float rel, vec2 jx, vec2 jz, float slope)") >= 0,
			"the shader gates the crest foam on the same per-pixel slope as the whitecaps")
	ok(sh.find("const float CREST_FOAM_REL = 0.78;") >= 0, "the shader carries the 0.78 crest gate (top 22 %)")
	ok(sh.find("const float CREST_FOAM_CELL = 13.0;") >= 0, "the shader carries the 13 m layout cell")
	ok(sh.find("const float CREST_FOAM_SEG_MAX = 7.0;") >= 0 and sh.find("const float CREST_FOAM_GAP_MIN = 1.0;") >= 0,
			"the shader carries the 2..7 m segment and 1..3 m gap bounds")
	ok(sh.find("const float CREST_FOAM_ALPHA_LO = 0.20;") >= 0 and sh.find("const float CREST_FOAM_ALPHA_HI = 0.45;") >= 0,
			"the shader carries the 0.20..0.45 crest-foam alpha")
	ok(sh.find("float crest_foam = crest_foam_field(v_world, t, v_rel0, v_jx, v_jz, slope);") >= 0
			and sh.find("varying float v_rel0;") >= 0,
			"the fragment computes the crest foam from its own phase and the pixel slope")
	ok(sh.find("max(smoothstep(FOAM_ALPHA_LO, FOAM_ALPHA_HI, foam_mask), crest_foam_a)") >= 0,
			"the crest foam drives its own 0.20..0.45 alpha, outside the whitecap mask")
	ok(sh.find("crest_streak") < 0, "the old long crest streak is gone from the shader")
	ok(_read("res://scripts/render/ocean.gd").find("func crest_streak(") < 0
			and _read("res://scripts/render/ocean.gd").find("CREST_STREAK") < 0,
			"the old long crest streak is gone from ocean.gd")


# ---------------------------------------------------------------------- glint

## The specular lobe has to be wide enough to see at 120 m: full width at half
## maximum of pow(N.H, e) is 2 * acos(0.5 ** (1 / e)) degrees.
func _test_glint() -> void:
	var wd: float = Ocean.glint_width_deg()
	ok(wd >= 8.0, "the broad glint lobe is >= 8 deg wide", "%.2f deg" % wd)
	ok(absf(wd - rad_to_deg(2.0 * acos(pow(0.5, 1.0 / Ocean.GLINT_BROAD_EXP)))) < 1.0e-6,
			"glint_width_deg is the analytic FWHM of the lobe")
	ok(Ocean.glint_width_deg(8.0) > wd and wd > Ocean.glint_width_deg(900.0),
			"a softer exponent gives a wider lobe", "%.1f > %.1f > %.1f" % [
				Ocean.glint_width_deg(8.0), wd, Ocean.glint_width_deg(900.0)])
	ok(approx(Ocean.glint_width_deg(1.0), 120.0, 1.0e-4), "an exponent of 1 is a 120 deg lobe")
	ok(is_finite(Ocean.glint_width_deg(NAN)) and Ocean.glint_width_deg(NAN) >= 8.0,
			"a NaN exponent falls back to the broad lobe")
	ok(is_finite(Ocean.glint_width_deg(-4.0)), "a negative exponent clamps")
	ok(absf(Ocean.GLINT_BROAD_EXP - 42.0) < 1.0e-9, "the broad lobe exponent is 42",
			"%.0f" % Ocean.GLINT_BROAD_EXP)
	ok(Ocean.GLINT_BROAD_EXP < 96.0, "the lobe is wider than the old 96-exponent one")
	ok(Ocean.glint_width_px() >= 8.0, "the glint is >= 8 px across at the gameplay camera",
			"%.0f px" % Ocean.glint_width_px())
	ok(Ocean.glint_width_px() > 100.0, "the glint covers a sun path, not a sparkle",
			"%.0f px" % Ocean.glint_width_px())
	# the lobe is angular, so its size in pixels is a fixed share of the frame: it
	# does not shrink as the camera pulls back, which is exactly why a narrow lobe
	# used to disappear at gameplay distance.
	ok(absf(Ocean.glint_width_px(60.0) - Ocean.glint_width_px(120.0)) < 1.0e-6,
			"the glint keeps the same share of the frame at any camera distance")
	ok(Ocean.glint_width_px(120.0, 60.0, 800.0) < Ocean.glint_width_px(120.0, 38.0, 800.0),
			"a wider fov shrinks the glint in pixels")
	ok(approx(Ocean.GLINT_BROAD_WEIGHT, 0.42, 1.0e-9) and Ocean.GLINT_CORE_WEIGHT > Ocean.GLINT_BROAD_WEIGHT,
			"the tight core still outshines the broad lobe (glitter on a path)")
	var sh: String = _read(SHADER_PATH)
	ok(sh.find("pow(ndh, GLINT_BROAD_EXP) * GLINT_BROAD_WEIGHT") >= 0, "the shader uses the broad glint lobe")
	ok(sh.find("pow(ndh, GLINT_CORE_EXP) * GLINT_CORE_WEIGHT") >= 0, "the shader keeps the glitter core")
	ok(sh.find("const float GLINT_BROAD_EXP = 42.0;") >= 0, "the shader carries the 42-exponent lobe")
	ok(sh.find("mix(GLINT_FLOOR, 1.15, glint_gate)") >= 0, "the glitter gate keeps a floor under the glint")


# --------------------------------------------------------------- ocean_band (2D)

func _test_ocean_band() -> void:
	var src: String = _read(BAND_PATH)
	ok(src.length() > 800, "ocean_band.gd loads and is not a stub", "%d bytes" % src.length())
	ok(src.strip_edges().get_slice_count("\n") <= 120, "ocean_band.gd is at most 120 lines",
			"%d lines" % src.strip_edges().get_slice_count("\n"))
	for needle in ["static func draw(c: CanvasItem, sz: Vector2, t: float, horizon_frac: float = HORIZON_AT) -> void", "static func layout(", "horizon_frac: float = HORIZON_AT"]:
		ok(src.find(needle) >= 0, "ocean_band declares `%s`" % needle)
	for banned in ["RandomNumberGenerator.new", "randf(", "randi(", "Texture", ".png", "load(", "preload(", "ocean.gd"]:
		ok(src.find(banned) < 0, "ocean_band does not use %s" % banned)

	var sz := Vector2(1280.0, 720.0)
	var g1: Dictionary = Band.layout(sz, 3.25)
	var g2: Dictionary = Band.layout(sz, 3.25)
	ok(str(g1) == str(g2), "layout() is deterministic for equal t")
	ok(g1["sky"].size() == Band.SKY_BANDS, "the sky is %d gradient bands" % Band.SKY_BANDS, str(g1["sky"].size()))
	ok(g1["waves"].size() == Band.WAVE_LAYERS, "the sea is %d wave layers" % Band.WAVE_LAYERS, str(g1["waves"].size()))
	ok(g1["glow"].size() == 5, "the sun has a five-ring glow", str(g1["glow"].size()))
	ok(g1["caps"].size() == Band.WAVE_LAYERS * Band.CAPS_PER_LAYER,
			"every layer carries its whitecap sites", str(g1["caps"].size()))
	ok(g1["sparkles"].size() == Band.SPARKLES, "the sparkle field has %d sites" % Band.SPARKLES, str(g1["sparkles"].size()))
	ok(g1["haze"].size() == 2, "the horizon haze is two bands", str(g1["haze"].size()))

	var g3: Dictionary = Band.layout(sz, 4.25)
	var g4: Dictionary = Band.layout(sz, 4.25)
	ok(str(g3) == str(g4), "layout() is deterministic at another t")
	ok(g1["waves"].size() == g3["waves"].size() and g1["caps"].size() == g3["caps"].size()
			and g1["sparkles"].size() == g3["sparkles"].size(),
			"the primitive counts do not change with t (no per-frame allocation)")
	ok(str(g1["waves"][0]["points"]) != str(g3["waves"][0]["points"]), "the wave strokes scroll with t")

	# vertex count: every stroke is WAVE_SEGMENTS + 1 points, so the frame costs a
	# fixed number of vertices no matter when it is drawn
	var verts_a: int = 0
	var verts_b: int = 0
	for layer in g1["waves"]:
		verts_a += (layer["points"] as PackedVector2Array).size()
	for layer in g3["waves"]:
		verts_b += (layer["points"] as PackedVector2Array).size()
	ok(verts_a == Band.WAVE_LAYERS * (Band.WAVE_SEGMENTS + 1), "the strokes carry a fixed vertex count",
			"%d verts" % verts_a)
	ok(verts_a == verts_b, "two draws at different t produce identical vertex counts", "%d" % verts_a)
	var caps_a: int = 0
	for cap in g1["caps"]:
		if float(cap[2]) > 0.04:
			caps_a += 1
	var caps_b: int = 0
	for cap in g3["caps"]:
		if float(cap[2]) > 0.04:
			caps_b += 1
	ok(caps_a > 0 and caps_b > 0, "the whitecap field is drawn", "%d / %d active" % [caps_a, caps_b])

	# geometry is inside the canvas at every t
	var out_ok: bool = true
	for t in [0.0, 0.7, 2.5, 9.1, 33.3]:
		var g: Dictionary = Band.layout(sz, t)
		for layer in g["waves"]:
			for pt in (layer["points"] as PackedVector2Array):
				if pt.x < -1.0 or pt.x > sz.x + 1.0 or pt.y < 0.0 or pt.y > sz.y:
					out_ok = false
		for cap in g["caps"]:
			if (cap[0] as Vector2).y < 0.0 or (cap[0] as Vector2).y > sz.y:
				out_ok = false
	ok(out_ok, "every stroke and cap lands inside the canvas over five times")
	var hy: float = float(g1["horizon_y"])
	ok(approx(hy, 720.0 * Band.HORIZON_AT, 1.0e-6), "the horizon sits at %.0f %% of the height" % (100.0 * Band.HORIZON_AT),
			"%.1f px" % hy)
	ok((g1["sun"][0] as Vector2).y < hy, "the sun disc sits above the waterline")
	var top_c: Color = g1["sky"][0][1]
	var bot_c: Color = g1["sky"][Band.SKY_BANDS - 1][1]
	ok(top_c.b > top_c.r and bot_c.r > bot_c.b, "the sky runs from blue at the top to a warm horizon",
			"%.2f %.2f -> %.2f %.2f" % [top_c.r, top_c.b, bot_c.r, bot_c.b])
	var tiny: Dictionary = Band.layout(Vector2(2.0, 2.0), 1.0)
	ok((tiny["waves"] as Array).size() == 0, "a degenerate canvas produces no geometry")

	# draw() really runs: a real CanvasItem draws the band inside _draw()
	var cv := BandCanvas.new()
	cv.size = Vector2(900.0, 520.0)
	root.add_child(cv)
	cv.queue_redraw()
	await process_frame
	await process_frame
	ok(cv.draws == 1, "draw() runs inside a real CanvasItem's _draw()", "%d draws" % cv.draws)
	cv.queue_free()


# ---------------------------------------------------- ocean_band horizon param

## The battle screen needs the 2D horizon on the enemy waterline, so HORIZON_AT is
## a parameter of draw()/layout() with the shipped default 0.58.
func _test_ocean_band_horizon() -> void:
	ok(approx(Band.HORIZON_AT, 0.58, 1.0e-9), "the 2D sea's default horizon is 0.58",
			"%.2f" % Band.HORIZON_AT)
	var sz := Vector2(1280.0, 720.0)
	var g_def: Dictionary = Band.layout(sz, 1.5)
	var g_42: Dictionary = Band.layout(sz, 1.5, 0.42)
	var g_70: Dictionary = Band.layout(sz, 1.5, 0.70)
	ok(approx(float(g_def["horizon_y"]), 720.0 * 0.58, 1.0e-6), "the default horizon sits at 58 % of the height",
			"%.1f px" % float(g_def["horizon_y"]))
	ok(approx(float(g_42["horizon_y"]), 720.0 * 0.42, 1.0e-6), "an explicit horizon of 0.42 is honoured",
			"%.1f px" % float(g_42["horizon_y"]))
	ok(approx(float(g_42["horizon_frac"]), 0.42, 1.0e-6), "layout reports the horizon it used")
	ok(float(g_42["horizon_y"]) < float(g_def["horizon_y"]), "a smaller fraction raises the waterline")
	ok(float(g_70["horizon_y"]) > float(g_def["horizon_y"]), "a larger fraction drops the waterline")
	ok(str(g_42) == str(Band.layout(sz, 1.5, 0.42)), "the layout is deterministic for equal horizon")
	ok(str(g_42["sky"]) != str(g_def["sky"]), "the sky recomposes around the new horizon")
	ok(g_42["sky"].size() == g_def["sky"].size() and g_42["caps"].size() == g_def["caps"].size()
			and g_42["waves"].size() == g_def["waves"].size(),
			"the primitive counts do not change with the horizon")
	ok(float(g_42["sky"][0][0].position.y) == 0.0, "the sky still starts at the top of the canvas")
	ok(approx(float(Band.layout(sz, 1.5, 1.40)["horizon_frac"]), Band.HORIZON_MAX, 1.0e-6),
			"a horizon past the bottom clamps to 0.85")
	ok(approx(float(Band.layout(sz, 1.5, -1.0)["horizon_frac"]), Band.HORIZON_MIN, 1.0e-6),
			"a negative horizon clamps to 0.20")
	ok(approx(float(Band.layout(sz, 1.5, NAN)["horizon_frac"]), Band.HORIZON_AT, 1.0e-6),
			"a NaN horizon falls back to the default")
	var sun_ok: bool = true
	for hf in [0.30, 0.42, 0.58, 0.70, 0.85]:
		var gh: Dictionary = Band.layout(sz, 2.0, hf)
		if (gh["sun"][0] as Vector2).y >= float(gh["horizon_y"]):
			sun_ok = false
	ok(sun_ok, "the sun stays above the waterline at five horizons")

	# the caps are bright foam cores now, not hairlines
	var g: Dictionary = Band.layout(sz, 2.5)
	var cores: int = 0
	var bright: int = 0
	for cap in g["caps"]:
		if float(cap[3]) >= 1.5:
			cores += 1
		if float(cap[2]) >= 0.90:
			bright += 1
	ok(cores == Band.WAVE_LAYERS * Band.CAPS_PER_LAYER, "every cap carries a >= 1.5 px core",
			"%d cores" % cores)
	ok(bright > 0, "the nearest caps reach full foam alpha", "%d/%d" % [bright, g["caps"].size()])
	ok(Band.FOAM_COLOR.r > 0.80 and Band.FOAM_COLOR.g > 0.80 and Band.FOAM_COLOR.b > 0.80,
			"the 2D foam colour is near-white in every channel",
			"%.2f %.2f %.2f" % [Band.FOAM_COLOR.r, Band.FOAM_COLOR.g, Band.FOAM_COLOR.b])
	ok(maxf(Band.FOAM_COLOR.r, maxf(Band.FOAM_COLOR.g, Band.FOAM_COLOR.b)) <= 0.94,
			"the 2D foam never reaches pure white")

	# draw() honours the parameter in a real CanvasItem
	var cv := BandCanvas.new()
	cv.use_param = true
	cv.size = Vector2(900.0, 520.0)
	root.add_child(cv)
	cv.queue_redraw()
	await process_frame
	await process_frame
	ok(cv.draws == 1, "draw() with an explicit horizon runs in a real CanvasItem", "%d draws" % cv.draws)
	ok(approx(cv.last_horizon, 520.0 * 0.42, 1.0e-6), "the canvas drew its horizon at 0.42 of the height",
			"%.1f px" % cv.last_horizon)
	cv.queue_free()


# ------------------------------------------------------- shader / body agreement

func _test_asset_sync() -> void:
	var sh: String = _read(SHADER_PATH)
	ok(sh.length() > 500, "water.gdshader loads and is not a stub", "%d bytes" % sh.length())
	for wl in ["62.0", "27.0", "11.5", "4.2"]:
		ok(sh.find(wl) >= 0, "the shader carries wavelength %s" % wl)
	for amp in ["1.10", "0.55", "0.24", "0.09"]:
		ok(sh.find(amp) >= 0, "the shader carries swell amplitude %s" % amp)
	for st in ["0.75", "0.62", "0.45", "0.30"]:
		ok(sh.find(st) >= 0, "the shader carries steepness %s" % st)
	ok(sh.find("sqrt(GRAV * k)") >= 0, "the shader uses deep-water dispersion sqrt(GRAV * k)")
	ok(sh.find("steep / (k * 4.0)") >= 0, "the shader pinches with steep / (k * 4)")
	for u in ["uniform float wave_amp", "uniform float wave_speed", "uniform float foam_amount",
			"uniform vec3 deep_color", "uniform vec3 shallow_color", "uniform vec3 foam_color",
			"uniform vec3 light_dir", "uniform float wind_speed", "uniform vec2 wind_dir",
			"uniform float time", "uniform vec3 haze_color"]:
		ok(sh.find(u) >= 0, "the shader declares `%s`" % u)
	for pl in ["vec3(0.020, 0.090, 0.130)", "vec3(0.100, 0.350, 0.380)"]:
		ok(sh.find(pl) >= 0, "the shader palette carries %s" % pl)
	ok(sh.find("pow(1.0 - ndv, 5.0)") >= 0 and sh.find("FRESNEL_SHEEN = 0.62") >= 0 and sh.find("SKY_BOUNCE = 0.10") >= 0,
			"the shader applies a fresnel sheen (0.62) plus a flat sky bounce (0.10)")
	# slope-gated whitecaps: the shader must carry exactly ocean.gd's gate
	ok(sh.find("const float WHITECAP_SLOPE = %.3f;" % Ocean.WHITECAP_SLOPE) >= 0
			and sh.find("const float WHITECAP_SLOPE_FULL = %.3f;" % Ocean.WHITECAP_SLOPE_FULL) >= 0,
			"the shader carries ocean.gd's hardened whitecap slope gate %.3f / %.3f" % [
				Ocean.WHITECAP_SLOPE, Ocean.WHITECAP_SLOPE_FULL],
			"%.3f / %.3f" % [Ocean.WHITECAP_SLOPE, Ocean.WHITECAP_SLOPE_FULL])
	ok(Ocean.WHITECAP_SLOPE > 0.18, "the gate is harder than the wave-7 0.18", "%.3f" % Ocean.WHITECAP_SLOPE)
	ok(sh.find("const float CREST_FOAM_SALT = 27.3;") >= 0
			and sh.find("const float GLINT_FLOOR = 0.55;") >= 0
			and sh.find("const float GLINT_CORE_EXP = 900.0;") >= 0,
			"the shader carries the wave-8 streak and glint constants")
	ok(sh.find("smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE_FULL, slope)") >= 0,
			"the shader gates whitecaps on the surface slope")
	ok(sh.find("float slope = surface_slope(v_world, v_wp, t, v_gain, v_jx, v_jz, true);") >= 0,
			"the shader measures the slope per pixel from the displaced surface")
	ok(sh.find("pow(smoothstep(WHITECAP_SLOPE, WHITECAP_SLOPE_FULL, slope), WHITECAP_GATE_POWER)") >= 0
			and sh.find("const float WHITECAP_GATE_POWER = %.1f;" % Ocean.WHITECAP_GATE_POWER) >= 0,
			"the shader shapes the gate with the published power %.1f" % Ocean.WHITECAP_GATE_POWER)
	ok(Ocean.WHITECAP_GATE_POWER > 1.0, "the gate is super-linear (a cap needs a steep face)",
			"%.1f" % Ocean.WHITECAP_GATE_POWER)
	# chop
	ok(sh.find("chop_scale()") >= 0 and sh.find("CHOP_WIND_START = 2.0") >= 0 and sh.find("CHOP_WIND_FULL = 18.0") >= 0,
			"the shader scales the chop with the wind (2 .. 18 m/s)")
	for cw in ["14.0, 0.14, 0.22", "9.5, 0.09, 0.22", "7.0, 0.05, 0.18"]:
		ok(sh.find(cw) >= 0, "the shader carries chop component `%s`" % cw)
	ok(sh.find("clod") >= 0, "the shader fades the chop with camera distance")
	# shore band from the baked G channel
	ok(sh.find("smoothstep(0.10, 0.62, gw)") >= 0, "the shader draws the surf band from vertex colour G")
	ok(sh.find("3.4") >= 0, "the shader pulses the shore foam on the 3.4 s clock")
	# horizon haze
	for hz in ["const float HAZE_START = 280.0;", "const float HAZE_END = 420.0;", "const float HAZE_MAX = 0.75;"]:
		ok(sh.find(hz) >= 0, "the shader carries `%s`" % hz)
	ok(sh.find("mix(col, haze_color, haze)") >= 0, "the fragment mixes the horizon haze into the colour")
	ok(sh.find("v_dist") >= 0, "the shader passes the view distance into the fragment stage")
	ok(sh.find("pow(ndh") >= 0, "the shader has a Schlick sun highlight")
	ok(sh.find("cross(tz, tx)") >= 0, "the shader builds its normal from the wave tangents")
	ok(sh.find("vnoise(q + vec2(DE, 0.0))") >= 0 and sh.find("vnoise(q + vec2(0.0, DE))") >= 0,
			"the shader takes a 3-tap noise derivative for the detail normal")
	# phase warp parity with ocean.gd
	ok(sh.find("warp_field") >= 0, "the shader declares warp_field()")
	ok(sh.find("* 0.0040") >= 0 and sh.find("* 0.0111") >= 0, "the shader warps on both ocean.gd lattices")
	ok(sh.find("vec2(11.3, 4.7)") >= 0 and sh.find("vec2(63.9, -27.4)") >= 0
			and sh.find("vec2(-21.7, 8.9)") >= 0 and sh.find("vec2(5.4, 51.2)") >= 0,
			"the shader uses the same four warp offsets as ocean.gd")
	ok(sh.find("vec2 wp = p + warp_field(p);") >= 0, "the vertex stage builds the warped sample position")
	ok(sh.find("62.0, 1.10, 0.75, wp, t, scale") >= 0,
			"the swell is evaluated at the warped position, not the raw one")
	# swell-group gain parity
	ok(sh.find("float amp_mod(") >= 0, "the shader declares amp_mod()")
	ok(sh.find("p * 0.0032") >= 0, "the shader gains on the 312 m lattice (ocean.gd AMP_MOD_SCALE)")
	ok(sh.find("const float AMP_NORM = 0.7018;") >= 0,
			"the shader normalises the gain so the theoretical crest is unchanged")
	for off in ["vec2(3.1, 7.7)", "vec2(-19.4, 5.2)", "vec2(41.0, -12.3)", "vec2(-7.6, -33.1)"]:
		ok(sh.find(off) >= 0, "the shader gains octave offset %s" % off)
	ok(sh.find("const float AMP_SUM = 1.98;") >= 0, "the shader carries the 1.98 m swell sum")
	ok(sh.find("const float CREST_THRESHOLD = 0.48;") >= 0 and sh.find("const float CREST_FULL = 0.76;") >= 0,
			"the shader carries the crest height window")


func _test_water_body() -> void:
	var body: String = _read(BODY_PATH)
	ok(body.length() > 500, "water_body.gd loads and is not a stub", "%d bytes" % body.length())
	for needle in ["func setup(", "func set_focus(", "func rebuild(", "func set_wave_time(", "func set_wind(",
			"func set_sun("]:
		ok(body.find(needle) >= 0, "water_body keeps %s" % needle)
	ok(body.find("set_shader_parameter(\"time\"") >= 0, "set_wave_time pushes the shader `time` uniform")
	ok(body.find("set_shader_parameter(\"wind_speed\"") >= 0, "set_wind pushes wind_speed")
	ok(body.find("set_shader_parameter(\"wind_dir\"") >= 0, "set_wind pushes wind_dir")
	ok(body.find("set_shader_parameter(\"light_dir\"") >= 0, "set_sun pushes the shader light_dir uniform")
	ok(body.find("Ocean.shore_band(") >= 0, "the shore band is baked from ocean.shore_band()")
	ok(body.find("Color(depth, shore,") >= 0, "depth (R) and shore (G) are baked together")
	ok(body.find("add_surface_from_arrays(") >= 0 and body.find("Mesh.ARRAY_INDEX") >= 0,
			"the grid is an indexed mesh")

	# live: set_sun moves the glint, and the surf band follows the sea floor
	var b = Body.new()
	var floor := SeaFloor.new()
	b.setup(floor, 120.0, 24)
	ok(b.sun_azimuth == Ocean.SUN_AZIMUTH and approx(b.sun_elevation, Ocean.SUN_ELEVATION, 1.0e-6),
			"the water body starts on the golden-hour sun")
	b.set_sun(90.0, 20.0)
	ok(approx(b.sun_azimuth, 90.0, 1.0e-6) and approx(b.sun_elevation, 20.0, 1.0e-6), "set_sun records the placement")
	b.set_sun(NAN, NAN)
	ok(b.sun_azimuth == Ocean.SUN_AZIMUTH, "a NaN azimuth falls back to the default sun")
	b.set_sun(0.0, 95.0)
	ok(approx(b.sun_elevation, 89.0, 1.0e-6), "an elevation past the zenith is clamped to 89 deg")
	b.set_sun(Ocean.SUN_AZIMUTH, Ocean.SUN_ELEVATION)
	b.set_wind(14.0, Vector2(-1.0, 0.0))
	ok(approx(b.wind_speed, 14.0, 1.0e-6) and approx(b.wind_dir.x, -1.0, 1.0e-6), "set_wind records speed and direction")
	b.set_wind(9.0, Vector2.ZERO)
	ok(approx(b.wind_dir.length(), 1.0, 1.0e-6), "a zero wind vector falls back to a unit direction")
	b.mesh = null
	b.rebuild(Vector2.ZERO)
	ok(b.mesh != null and b.mesh.get_surface_count() == 1, "rebuild() produces one surface")
	var arrays: Array = b.mesh.surface_get_arrays(0)
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	ok(cols.size() == verts.size() and verts.size() == 25 * 25, "the grid carries one colour per vertex", "%d" % cols.size())
	var shore_any: int = 0
	var shore_deep: int = 0
	var shore_land: int = 0
	var shore_near: int = 0
	var grid: int = 24
	for j in grid + 1:
		for i in grid + 1:
			var k: int = j * (grid + 1) + i
			var h: float = floor.height(verts[k].x, verts[k].z)
			var depth: float = maxf(-h, 0.0)
			if cols[k].g > 0.02:
				shore_any += 1
			if depth > 6.5 and cols[k].g > 0.005:
				shore_deep += 1
			if h > 0.0 and absf(cols[k].g - 1.0) > 1.0e-3:
				shore_land += 1
			# ArrayMesh stores vertex colour as 8 bit, so compare at 1/255
			if depth <= 6.0 and absf(cols[k].g - Ocean.shore_band(depth)) > 0.006:
				shore_near += 1
	ok(shore_any > 0 and shore_any < cols.size(), "the surf band covers part of the grid", "%d/%d" % [shore_any, cols.size()])
	ok(shore_deep == 0, "no surf band is baked beyond 6.5 m of water", "%d" % shore_deep)
	ok(shore_land == 0, "land vertices carry the full band")
	ok(shore_near == 0, "every inshore vertex matches ocean.shore_band()", "%d mismatches" % shore_near)
	var depth_ok: bool = true
	for k in cols.size():
		if cols[k].r < 0.0 or cols[k].r > 1.0 or cols[k].b < 0.0 or cols[k].b > 1.0:
			depth_ok = false
	ok(depth_ok, "depth (R) and streak (B) channels stay inside 0..1")
	b.free()