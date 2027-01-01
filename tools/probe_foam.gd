extends SceneTree
## Foam tuning probe (wave 8). Not part of the suite: run it by hand.
##   godot --headless --path . --script tools/probe_foam.gd
## Prints coverage vs slope gate, patch widths in metres and pixels, and timings.

const Ocean = preload("res://scripts/render/ocean.gd")


func _initialize() -> void:
	var t0: int = Time.get_ticks_msec()
	for w in [10.0, 13.0, 16.0, 18.0]:
		print("coverage_mean wind %.0f = %.2f %%  (t=%.1f %.2f, t=%.1f %.2f)   rng %.2f %%  %.0f ms" % [
			w, Ocean.coverage_mean(w), Ocean.COVERAGE_CLOCK, Ocean.coverage(w, Ocean.COVERAGE_CLOCK),
			Ocean.COVERAGE_CLOCK_B, Ocean.coverage(w, Ocean.COVERAGE_CLOCK_B),
			_rng_cov(w), Time.get_ticks_msec() - t0])

	print("--- gate sweep (R2, 700 samples, one clock) ---")
	for lo in [0.26, 0.275, 0.285, 0.295, 0.31]:
		var hi: float = lo + Ocean.WHITECAP_SLOPE_RAMP
		print("gate %.3f/%.3f  w10 %.2f %%  w13 %.2f %%   w16 %.2f %%" % [
			lo, hi, _cov(10.0, lo, hi), _cov(13.0, lo, hi), _cov(16.0, lo, hi)])

	print("--- patch width (mask > 0.5, across the swell) ---")
	for w in [13.0, 16.0, 22.0]:
		var widths: Array = _patch_widths(w, 2.0)
		print("wind %.0f: runs=%d  median %.2f m  p25 %.2f  p75 %.2f  p90 %.2f  max %.2f" % [
			w, widths.size(), _pct(widths, 0.5), _pct(widths, 0.25), _pct(widths, 0.75),
			_pct(widths, 0.9), _pct(widths, 1.0)])
		var px: float = Ocean.px_per_metre(120.0, 38.0, 800.0)
		print("        px at 120/38/800: median %.1f  p25 %.1f  p75 %.1f" % [
			_pct(widths, 0.5) * px, _pct(widths, 0.25) * px, _pct(widths, 0.75) * px])
	print("foam_px_estimate: 8 %.2f  13 %.2f  16 %.2f  22 %.2f" % [
		Ocean.foam_px_estimate(8.0), Ocean.foam_px_estimate(13.0),
		Ocean.foam_px_estimate(16.0), Ocean.foam_px_estimate(22.0)])
	print("glint_width_deg %.2f  px %.0f  px_per_m %.3f" % [
		Ocean.glint_width_deg(), Ocean.glint_width_px(),
		Ocean.px_per_metre(120.0, 38.0, 800.0)])
	print("foam colour %s  min %.3f  lightness %.3f" % [
		str(Ocean.FOAM_COLOR), Ocean.FOAM_COLOR.r, Ocean.foam_lightness()])
	print("DONE")


func _cov(wind: float, lo: float, hi: float) -> float:
	var n: int = 700
	var hits: int = 0
	for i in n:
		var fx: float = fposmod(0.5 + float(i) * Ocean.COVERAGE_ALPHA_X, 1.0)
		var fz: float = fposmod(0.5 + float(i) * Ocean.COVERAGE_ALPHA_Z, 1.0)
		var p := Vector2((fx - 0.5) * Ocean.COVERAGE_SPAN, (fz - 0.5) * Ocean.COVERAGE_SPAN)
		if Ocean.whitecap_at(p, Ocean.COVERAGE_CLOCK, wind, Ocean.DEFAULT_DIR, lo, hi) > 0.5:
			hits += 1
	return 100.0 * float(hits) / float(n)


## The independent estimator the suite already used: random points, fixed seed.
func _rng_cov(wind: float) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101
	var n: int = 3000
	var hits: int = 0
	for i in n:
		var p := Vector2(rng.randf_range(-400.0, 400.0), rng.randf_range(-400.0, 400.0))
		if Ocean.whitecap(p, rng.randf_range(0.0, 20.0), wind) > 0.5:
			hits += 1
	return 100.0 * float(hits) / float(n)


## Walk across the dominant swell direction in 0.2 m steps and collect the run
## lengths where the mask is above 0.5. Returns metres.
func _patch_widths(wind: float, t: float) -> Array:
	var d: Vector2 = Ocean.WAVES[0]["dir"]
	var nrm: Vector2 = Vector2(-d.y, d.x)
	var out: Array = []
	var step: float = 0.2
	for line in 14:
		var base: Vector2 = d * (float(line) * 7.3 - 50.0)
		var run: float = 0.0
		for k in 220:
			var p: Vector2 = base + nrm * (float(k) * step - 22.0)
			if Ocean.whitecap(p, t, wind) > 0.5:
				run += step
			elif run > 0.0:
				out.append(run)
				run = 0.0
		if run > 0.0:
			out.append(run)
	out.sort()
	return out


func _pct(sorted: Array, q: float) -> float:
	if sorted.is_empty():
		return 0.0
	var i: int = clampi(int(q * float(sorted.size() - 1) + 0.5), 0, sorted.size() - 1)
	return float(sorted[i])
