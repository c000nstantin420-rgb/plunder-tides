extends SceneTree
## Crest-foam tuning probe (wave 11). Not part of the suite: run by hand.
##   godot --headless --path . --script tools/probe_crest.gd
## Gate-by-gate breakdown of the broken crest foam so the parameters can be tuned
## against measurements instead of guesses.

const Ocean = preload("res://scripts/render/ocean.gd")
const N: int = 1600


func _initialize() -> void:
	# --- 1D layout: runs and gaps along the tangent -------------------------
	var segs: Array = []
	var gaps: Array = []
	var step: float = 0.02
	var run: float = 0.0
	var gap: float = 0.0
	var on: bool = false
	var started: bool = false
	for k in 6000:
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
	print("layout: segments %d  min %.2f  max %.2f  mean %.2f | gaps min %.2f  max %.2f  mean %.2f" % [
		segs.size(), float(segs[0]), float(segs[segs.size() - 1]), _mean(segs),
		float(gaps[0]), float(gaps[gaps.size() - 1]), _mean(gaps)])

	# --- gate breakdown ----------------------------------------------------
	for w in [10.0, 13.0, 16.0, 18.0]:
		var c_rel: int = 0
		var c_slope: int = 0
		var c_ridge: int = 0
		var c_any: int = 0
		var c_20: int = 0
		var c_30: int = 0
		var c_40: int = 0
		var c_50: int = 0
		for i in N:
			var fx: float = fposmod(0.5 + float(i) * Ocean.COVERAGE_ALPHA_X, 1.0)
			var fz: float = fposmod(0.5 + float(i) * Ocean.COVERAGE_ALPHA_Z, 1.0)
			var p := Vector2((fx - 0.5) * Ocean.COVERAGE_SPAN, (fz - 0.5) * Ocean.COVERAGE_SPAN)
			var rel: float = Ocean.crest_rel(p, Ocean.COVERAGE_CLOCK, w)
			if rel < Ocean.CREST_FOAM_REL:
				continue
			c_rel += 1
			var sl: float = Ocean.slope(p, Ocean.COVERAGE_CLOCK, w)
			if sl <= Ocean.WHITECAP_SLOPE:
				continue
			c_slope += 1
			if sqrt(maxf(0.0, 1.0 - rel * rel)) > Ocean.CREST_FOAM_RIDGE:
				continue
			c_ridge += 1
			var m: float = Ocean.crest_foam(p, Ocean.COVERAGE_CLOCK, w)
			if m > 0.0:
				c_any += 1
			if m > 0.2:
				c_20 += 1
			if m > 0.3:
				c_30 += 1
			if m > 0.4:
				c_40 += 1
			if m > 0.5:
				c_50 += 1
		print("wind %.0f: rel %.2f | +slope %.2f | +ridge %.2f | mask>0 %.2f | >.2 %.2f | >.3 %.2f | >.4 %.2f | >.5 %.2f | whitecap %.2f | total %.2f" % [
			w, 100.0 * c_rel / N, 100.0 * c_slope / N, 100.0 * c_ridge / N, 100.0 * c_any / N,
			100.0 * c_20 / N, 100.0 * c_30 / N, 100.0 * c_40 / N, 100.0 * c_50 / N,
			Ocean.coverage(w, Ocean.COVERAGE_CLOCK), Ocean.coverage_total(w)])
	print("DONE")
	quit(0)


func _mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s: float = 0.0
	for v in a:
		s += float(v)
	return s / float(a.size())
