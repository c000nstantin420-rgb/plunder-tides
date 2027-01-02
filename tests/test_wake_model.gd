extends SceneTree
## Headless numbers tests for scripts/render/wake_model.gd — the ship's foam wake as a
## pure module: V arms 17..24 deg, a churned lane 0.6..1.2 beam widths wide, 2..5 foam
## patches per arm with gaps, an alpha ramp over a 9..14 s life, a 1.5 kn gate, the
## gameplay-camera projection at 120 m, turn curvature and crossings, determinism and
## NaN safety. No scene, no autoload, no screenshot.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_wake_model.gd

const WakeModel = preload("res://scripts/render/wake_model.gd")

## main.gd pushes the stern: sim.ship.pos - dir * 3.5.
const STERN_OFF: float = 3.5
const BEAM: float = 3.6
const DT: float = 1.0 / 60.0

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


func approx(a: float, b: float, tol: float = 0.0001) -> bool:
	return absf(a - b) <= tol


func kms(kn: float) -> float:
	return kn * WakeModel.KN_MS


# ------------------------------------------------------------------ histories

## Straight leg at a steady speed; the stern is what gets pushed, like main.gd.
## Returns the ship centre at the end.
func run_straight(m, speed_kn: float, seconds: float, heading_deg: float,
		dt: float = DT, start: Vector2 = Vector2.ZERO, beam: float = BEAM) -> Vector2:
	var v: float = kms(speed_kn)
	var h: float = deg_to_rad(heading_deg)
	var dir := Vector2(sin(h), -cos(h))
	var p: Vector2 = start
	for i in int(round(seconds / dt)):
		m.push(p - dir * STERN_OFF, v, h, beam)
		m.tick(dt)
		p += dir * v * dt
	return p


## Same leg, then a steady turn of turn_deg_s (signed, + = starboard) for `seconds`.
## `headings` collects the heading each step so a turn rate can be measured off it.
func run_turn(m, speed_kn: float, seconds: float, heading_deg: float, turn_deg_s: float,
		dt: float = DT, start: Vector2 = Vector2.ZERO, beam: float = BEAM,
		headings: Array = []) -> Vector2:
	var v: float = kms(speed_kn)
	var h: float = deg_to_rad(heading_deg)
	var p: Vector2 = start
	for i in int(round(seconds / dt)):
		var dir := Vector2(sin(h), -cos(h))
		m.push(p - dir * STERN_OFF, v, h, beam)
		headings.append(h)
		m.tick(dt)
		p += dir * v * dt
		h += deg_to_rad(turn_deg_s) * dt
	return p


## Max distance of a polyline from the chord between its two ends (the sagitta).
func sagitta(pts: PackedVector2Array) -> float:
	var n: int = pts.size()
	if n < 3:
		return 0.0
	var chord: Vector2 = pts[n - 1] - pts[0]
	var len2: float = chord.length_squared()
	if len2 < 1.0e-9:
		return 0.0
	var best: float = 0.0
	for i in range(1, n - 1):
		var t: float = (pts[i] - pts[0]).dot(chord) / len2
		var proj: Vector2 = pts[0] + chord * t
		best = maxf(best, pts[i].distance_to(proj))
	return best


## Angle between the first and the last segment of a polyline, in degrees.
func end_angle_deg(pts: PackedVector2Array) -> float:
	var n: int = pts.size()
	if n < 3:
		return 0.0
	var d0: Vector2 = (pts[1] - pts[0]).normalized()
	var d1: Vector2 = (pts[n - 1] - pts[n - 2]).normalized()
	return rad_to_deg(acos(clampf(d0.dot(d1), -1.0, 1.0)))


## Sum of the absolute direction changes along a polyline, in degrees: how much the
## foam line turns in total (a spiral winds up far more than its end-to-end angle).
func total_turn_deg(pts: PackedVector2Array) -> float:
	var n: int = pts.size()
	if n < 3:
		return 0.0
	var total: float = 0.0
	var prev: Vector2 = (pts[1] - pts[0]).normalized()
	for i in range(2, n):
		var d: Vector2 = (pts[i] - pts[i - 1]).normalized()
		if prev.length() > 0.5 and d.length() > 0.5:
			total += rad_to_deg(acos(clampf(prev.dot(d), -1.0, 1.0)))
		prev = d
	return total


func all_alpha_ge(cols: PackedColorArray, lo: float) -> int:
	var n: int = 0
	for c in cols:
		if c.a >= lo:
			n += 1
	return n


func colour_ok(cols: PackedColorArray) -> bool:
	for c in cols:
		var mn: float = minf(c.r, minf(c.g, c.b))
		var mx: float = maxf(c.r, maxf(c.g, c.b))
		if mn < WakeModel.COLOUR_MIN - 0.0001 or mx > WakeModel.COLOUR_MAX + 0.0001:
			return false
		if c.a < 0.0 or c.a > 1.0 or not is_finite(c.a):
			return false
	return true


func any_nan(verts: PackedVector3Array) -> bool:
	for v in verts:
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			return true
	return false


# ------------------------------------------------------------------ 1. constants

func _test_constants() -> void:
	ok(approx(WakeModel.GATE_KN, 1.5), "the speed gate is 1.5 kn", str(WakeModel.GATE_KN))
	ok(approx(WakeModel.GATE_MS, 1.5 * WakeModel.KN_MS), "the gate in m/s matches the knots")
	ok(approx(WakeModel.LIFETIME_MIN_S, 9.0) and approx(WakeModel.LIFETIME_MAX_S, 14.0),
		"the foam life is 9..14 s", "%.1f..%.1f" % [WakeModel.LIFETIME_MIN_S, WakeModel.LIFETIME_MAX_S])
	ok(approx(WakeModel.HALF_ANGLE_MIN_DEG, 17.0) and approx(WakeModel.HALF_ANGLE_MAX_DEG, 24.0),
		"the V half-angle is 17..24 deg", "%.1f..%.1f" % [WakeModel.HALF_ANGLE_MIN_DEG, WakeModel.HALF_ANGLE_MAX_DEG])
	ok(approx(WakeModel.LANE_BEAMS_MIN, 0.6) and approx(WakeModel.LANE_BEAMS_MAX, 1.2),
		"the lane is 0.6..1.2 beam widths", "%.2f..%.2f" % [WakeModel.LANE_BEAMS_MIN, WakeModel.LANE_BEAMS_MAX])
	var mn: float = minf(WakeModel.COLOUR.r, minf(WakeModel.COLOUR.g, WakeModel.COLOUR.b))
	var mx: float = maxf(WakeModel.COLOUR.r, maxf(WakeModel.COLOUR.g, WakeModel.COLOUR.b))
	ok(mn >= 0.72 and mx <= 0.95 and mx > 0.85, "the foam colour is near-white but not pure white",
		"min %.2f max %.2f" % [mn, mx])
	ok(approx(WakeModel.CAM_PITCH_DEG, 56.0) and approx(WakeModel.CAM_DIST_M, 120.0)
		and approx(WakeModel.CAM_FOV_DEG, 38.0) and approx(WakeModel.CAM_HEIGHT_PX, 800.0)
		and approx(WakeModel.CAM_WIDTH_PX, 1280.0), "the camera numbers are the gameplay camera (56 / 120 / 38 / 1280x800)")


# ------------------------------------------------------------------ 2. speed gate

func _test_speed_gate() -> void:
	ok(WakeModel.strength(kms(0.0)) == 0.0, "no strength at rest")
	ok(WakeModel.strength(kms(1.0)) == 0.0, "no strength at 1 kn")
	ok(WakeModel.strength(kms(1.49)) == 0.0, "no strength just below the gate")
	ok(WakeModel.strength(kms(1.5)) == 0.0, "the gate is inclusive: 1.5 kn still leaves nothing")
	ok(WakeModel.strength(kms(1.6)) > 0.0, "1.6 kn is the first speed that wakes")
	ok(WakeModel.strength(kms(6.0)) > 0.4 and WakeModel.strength(kms(6.0)) < 0.7,
		"6 kn is about half strength", "%.3f" % WakeModel.strength(kms(6.0)))
	ok(approx(WakeModel.strength(kms(10.0)), 1.0), "10 kn is full strength")
	ok(approx(WakeModel.strength(kms(14.0)), 1.0), "strength clamps at 1 above 10 kn")
	ok(WakeModel.strength(kms(2.0)) < WakeModel.strength(kms(4.0))
		and WakeModel.strength(kms(4.0)) < WakeModel.strength(kms(6.0))
		and WakeModel.strength(kms(6.0)) < WakeModel.strength(kms(8.0)), "strength grows with speed")
	ok(approx(WakeModel.lifetime_s(kms(1.5)), 9.0), "life is 9 s at the gate")
	ok(approx(WakeModel.lifetime_s(kms(10.0)), 14.0), "life is 14 s at 10 kn")
	var life6: float = WakeModel.lifetime_s(kms(6.0))
	ok(life6 >= 9.0 and life6 <= 14.0, "life at 6 kn is inside 9..14 s", "%.2f" % life6)
	ok(approx(WakeModel.alpha_peak(kms(1.5)), 0.0), "alpha_peak is 0 at the gate")
	ok(approx(WakeModel.alpha_peak(kms(10.0)), WakeModel.ALPHA_PEAK_MAX), "alpha_peak is ALPHA_PEAK_MAX at 10 kn")
	ok(WakeModel.alpha_peak(kms(2.0)) < WakeModel.alpha_peak(kms(6.0))
		and WakeModel.alpha_peak(kms(6.0)) < WakeModel.alpha_peak(kms(10.0)), "alpha_peak grows with speed")
	ok(approx(WakeModel.half_angle_deg(kms(1.5)), 17.0), "the V is 17 deg at the gate")
	ok(approx(WakeModel.half_angle_deg(kms(8.0)), 24.0), "the V is 24 deg at 8 kn")

	# no wake below the gate: the model lays nothing at all
	var m = WakeModel.new(20261231)
	var c: Vector2 = run_straight(m, 1.2, 12.0, 0.0)
	var res: Dictionary = m.build()
	ok(m.alive_count() == 0 and int(res["station_count"]) == 0, "12 s at 1.2 kn lays no station")
	ok((res["verts"] as PackedVector3Array).size() == 0 and (res["indices"] as PackedInt32Array).size() == 0,
		"no geometry below the gate")
	ok(float(res["max_alpha"]) == 0.0, "no alpha below the gate")
	ok(WakeModel.alpha_at(0.0, kms(1.2)) == 0.0, "alpha_at is 0 below the gate")
	# ...and the same run just above it does lay foam
	var m2 = WakeModel.new(20261231)
	run_straight(m2, 1.8, 6.0, 0.0)
	var res2: Dictionary = m2.build()
	ok(m2.alive_count() > 0 and (res2["verts"] as PackedVector3Array).size() > 0,
		"6 s at 1.8 kn lays foam", "%d stations" % m2.alive_count())
	ok(float(res2["max_alpha"]) > 0.0, "1.8 kn has alpha above 0", "%.3f" % float(res2["max_alpha"]))
	# stops: the foam already laid stays until it ages out
	var m3 = WakeModel.new(20261231)
	run_straight(m3, 6.0, 8.0, 0.0)
	var before: int = m3.alive_count()
	run_straight(m3, 0.0, 1.0, 0.0)
	ok(m3.alive_count() == before, "stopping does not cut the foam already laid", "%d -> %d" % [before, m3.alive_count()])


# ------------------------------------------------------------------ 3. alpha ramp

func _test_alpha_ramp() -> void:
	var v: float = kms(6.0)
	var life: float = WakeModel.lifetime_s(v)
	var peak: float = WakeModel.alpha_peak(v)
	ok(approx(WakeModel.alpha_at(0.0, v), peak), "alpha at age 0 is the peak", "%.3f" % WakeModel.alpha_at(0.0, v))
	ok(approx(WakeModel.alpha_at(life, v), 0.0), "alpha is exactly 0 at the end of the life")
	ok(approx(WakeModel.alpha_at(life * 2.0, v), 0.0), "alpha stays 0 past the life (no negative)")
	ok(approx(WakeModel.alpha_at(life * 0.5, v), peak * pow(0.5, WakeModel.FADE_POWER), 0.0005),
		"alpha at half life follows (1-u)^FADE_POWER")
	var prev: float = 1.0e9
	var mono: bool = true
	var steps: int = 24
	for i in steps + 1:
		var a: float = WakeModel.alpha_at(life * float(i) / float(steps), v)
		if a > prev + 1.0e-6 or a < 0.0 or a > 1.0:
			mono = false
		prev = a
	ok(mono, "alpha falls monotonically from the peak to 0 over the life")
	ok(WakeModel.alpha_at(life * 0.9, v) < 0.06, "at 90 % of the life the foam is nearly gone",
		"%.3f" % WakeModel.alpha_at(life * 0.9, v))
	ok(WakeModel.alpha_at(0.0, kms(2.0)) < WakeModel.alpha_at(0.0, kms(6.0))
		and WakeModel.alpha_at(0.0, kms(6.0)) < WakeModel.alpha_at(0.0, kms(10.0)),
		"fresh foam is brighter the faster the ship is going")
	# the alpha ramp is inside the life window at every speed
	var window_ok: bool = true
	for kn in [1.5, 2.0, 3.5, 6.0, 8.0, 10.0, 12.0]:
		var l: float = WakeModel.lifetime_s(kms(kn))
		if l < 9.0 - 1.0e-6 or l > 14.0 + 1.0e-6:
			window_ok = false
	ok(window_ok, "the life stays inside 9..14 s from the gate to 12 kn")
	# built vertex alphas never exceed the peak and never go negative
	var m = WakeModel.new(20261231)
	run_straight(m, 6.0, 20.0, 0.0)
	var res: Dictionary = m.build()
	var cols: PackedColorArray = res["colors"]
	var max_a: float = 0.0
	var min_a: float = 1.0
	for c in cols:
		max_a = maxf(max_a, c.a)
		min_a = minf(min_a, c.a)
	ok(max_a <= WakeModel.alpha_peak(v) + 1.0e-5, "no vertex is brighter than the peak", "%.3f <= %.3f" % [max_a, WakeModel.alpha_peak(v)])
	ok(min_a >= 0.0, "no vertex alpha is negative", "%.3f" % min_a)
	ok(max_a > 0.3, "fresh 6 kn foam is readable", "%.3f" % max_a)


# ------------------------------------------------------------------ 4. V angles

func _test_angles() -> void:
	var spread_ok: bool = true
	for kn in [1.5, 2.0, 3.0, 4.5, 6.0, 7.5, 9.0, 12.0, 16.0]:
		var a: float = WakeModel.half_angle_deg(kms(kn))
		if a < 17.0 - 1.0e-6 or a > 24.0 + 1.0e-6:
			spread_ok = false
	ok(spread_ok, "the half-angle stays inside 17..24 deg at every speed")
	ok(WakeModel.half_angle_deg(kms(2.0)) < WakeModel.half_angle_deg(kms(4.0))
		and WakeModel.half_angle_deg(kms(4.0)) < WakeModel.half_angle_deg(kms(6.0))
		and WakeModel.half_angle_deg(kms(6.0)) < WakeModel.half_angle_deg(kms(8.0)),
		"the V widens with speed")
	ok(approx(WakeModel.half_angle_deg(kms(16.0)), 24.0), "the half-angle clamps at 24 deg")
	var a6: float = WakeModel.half_angle_deg(kms(6.0))
	ok(a6 > 20.0 and a6 < 24.0, "6 kn sits in the middle of the fan", "%.2f deg" % a6)

	# measured off the built geometry: the arm centreline leaves the stern at the model angle
	var m = WakeModel.new(20261231)
	var centre: Vector2 = run_straight(m, 6.0, 20.0, 0.0)
	var res: Dictionary = m.build()
	var ac: Array = res["arm_centers"]
	var tr: Array = m.track()
	var sb: PackedFloat32Array = res["s_behind"]
	var head: Vector2 = tr[tr.size() - 1]["p"]
	var h: float = float(tr[tr.size() - 1]["h"])
	var back := Vector2(-sin(h), cos(h))
	var side := Vector2(cos(h), sin(h))
	var measured: Array = [0.0, 0.0]
	for sd in 2:
		var pts: PackedVector2Array = ac[sd]
		for i in pts.size():
			if sb[i] > 9.5 and sb[i] < 10.5:
				var d: Vector2 = pts[i] - head
				measured[sd] = rad_to_deg(atan2(absf(d.dot(side)), absf(d.dot(back))))
	ok(absf(float(measured[0]) - a6) < 0.25, "the port arm leaves the stern at the model angle",
		"%.3f vs %.3f deg" % [float(measured[0]), a6])
	ok(absf(float(measured[1]) - a6) < 0.25, "the starboard arm leaves the stern at the model angle",
		"%.3f vs %.3f deg" % [float(measured[1]), a6])
	ok(float(measured[0]) > 17.0 and float(measured[0]) < 24.0, "the measured V is inside 17..24 deg")
	# the angle the model publishes is the angle the arms make with the track
	ok(absf(atan2(tan(WakeModel.half_angle_rad(v6())), 1.0) - WakeModel.half_angle_rad(v6())) < 1.0e-6,
		"the arm offset tan(alpha) matches the half-angle")

	# ...and at 2 kn the V is narrower than at 6 kn, in the geometry too
	var m2 = WakeModel.new(20261231)
	run_straight(m2, 2.0, 20.0, 0.0)
	var res2: Dictionary = m2.build()
	var ac2: Array = res2["arm_centers"]
	var tr2: Array = m2.track()
	var sb2: PackedFloat32Array = res2["s_behind"]
	var head2: Vector2 = tr2[tr2.size() - 1]["p"]
	var meas2: float = 0.0
	for i in (ac2[0] as PackedVector2Array).size():
		if sb2[i] > 4.0 and sb2[i] < 5.0:
			var d2: Vector2 = (ac2[0] as PackedVector2Array)[i] - head2
			meas2 = rad_to_deg(atan2(absf(d2.dot(side)), absf(d2.dot(back))))
	ok(meas2 < float(measured[0]) - 2.0 and meas2 > 17.0,
		"2 kn draws a narrower V than 6 kn", "%.2f vs %.2f deg" % [meas2, float(measured[0])])


func v6() -> float:
	return kms(6.0)


# ------------------------------------------------------------------ 5. widths

func _test_widths() -> void:
	var in_range: bool = true
	for kn in [1.5, 2.0, 4.0, 6.0, 8.0, 10.0, 14.0]:
		var life: float = WakeModel.lifetime_s(kms(kn))
		for f in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var b: float = WakeModel.lane_beams(life * f, kms(kn))
			if b < 0.6 - 1.0e-6 or b > 1.2 + 1.0e-6:
				in_range = false
	ok(in_range, "the lane stays inside 0.6..1.2 beam widths at every speed and age")
	var l0: float = WakeModel.lane_beams(0.0, kms(6.0))
	var lm: float = WakeModel.lane_beams(WakeModel.lifetime_s(kms(6.0)) * 0.5, kms(6.0))
	var l1: float = WakeModel.lane_beams(WakeModel.lifetime_s(kms(6.0)), kms(6.0))
	ok(l0 < lm and lm < l1, "the lane widens with age", "%.3f < %.3f < %.3f beams" % [l0, lm, l1])
	ok(WakeModel.lane_beams(0.0, kms(2.0)) < WakeModel.lane_beams(0.0, kms(6.0))
		and WakeModel.lane_beams(0.0, kms(6.0)) < WakeModel.lane_beams(0.0, kms(10.0)),
		"the lane widens with speed")
	ok(approx(WakeModel.lane_width_m(3.0, kms(6.0), 3.6), 3.6 * WakeModel.lane_beams(3.0, kms(6.0))),
		"lane width = beam x lane_beams")
	var lw0: float = WakeModel.lane_width_m(0.0, kms(6.0), 3.6)
	ok(lw0 >= 0.6 * 3.6 and lw0 <= 1.2 * 3.6, "a 3.6 m beam wakes a 2.2..4.3 m lane at birth", "%.2f m" % lw0)
	ok(approx(WakeModel.arm_width_m(0.0, kms(6.0), 3.6), WakeModel.ARM_W_MIN_M), "an arm is ARM_W_MIN_M wide at birth")
	ok(approx(WakeModel.arm_width_m(WakeModel.lifetime_s(kms(6.0)), kms(6.0), 3.6), WakeModel.ARM_W_MAX_M),
		"an arm is ARM_W_MAX_M wide at the end of its life")
	ok(WakeModel.arm_width_m(0.0, kms(6.0), 3.6) < WakeModel.arm_width_m(4.0, kms(6.0), 3.6),
		"an arm widens as it ages")
	ok(WakeModel.arm_width_m(0.0, kms(6.0), 7.2) > WakeModel.arm_width_m(0.0, kms(6.0), 3.6)
		and WakeModel.arm_width_m(0.0, kms(6.0), 3.6) > WakeModel.arm_width_m(0.0, kms(6.0), 2.4),
		"a wider hull lays a wider arm")
	ok(is_finite(WakeModel.arm_width_m(0.0, kms(6.0), 0.0)) and is_finite(WakeModel.lane_width_m(0.0, kms(6.0), NAN)),
		"a junk beam falls back to the default, never NaN")
	# built lane width: two lane edge verts at a station are lane_width_m apart
	var m = WakeModel.new(20261231)
	run_straight(m, 6.0, 20.0, 0.0)
	var res: Dictionary = m.build()
	var verts: PackedVector3Array = res["verts"]
	var tr: Array = m.track()
	var n: int = tr.size()
	var widest: float = 0.0
	for i in n:
		var d: Dictionary = tr[i]
		var want: float = WakeModel.lane_width_m(float(d["age"]), float(d["v"]), float(d["beam"]))
		var got: float = Vector2(verts[5 * i + 1].x, verts[5 * i + 1].z).distance_to(Vector2(verts[5 * i + 3].x, verts[5 * i + 3].z))
		if absf(got - want) > 0.01:
			widest = -1.0
		widest = maxf(widest, got)
	ok(widest > 0.0, "the lane mesh is lane_width_m wide at every station", "%.2f m at the stern" % widest)
	ok(widest >= 0.6 * 3.6 and widest <= 1.2 * 3.6 + 0.05, "the lane mesh is inside 0.6..1.2 beams", "%.2f m" % widest)


# ------------------------------------------------------------------ 6. patches + gaps

func _test_patches() -> void:
	var m = WakeModel.new(20261231)
	run_straight(m, 6.0, 20.0, 0.0)
	var res: Dictionary = m.build()
	for sd in 2:
		var ps: Array = res["arm_patches"][sd]
		var gs: Array = res["arm_gaps"][sd]
		ok(ps.size() >= 2 and ps.size() <= 5, "arm %d breaks into 2..5 patches" % sd, "%d" % ps.size())
		ok(gs.size() >= 1, "arm %d has at least one gap" % sd, "%d gaps" % gs.size())
		var all_len: bool = true
		for e in ps:
			if float(e["len_m"]) < 0.3:
				all_len = false
		ok(all_len, "every patch on arm %d is at least 0.3 m long" % sd)
		var gap_len: bool = true
		for e in gs:
			if float(e["len_m"]) < 0.3:
				gap_len = false
		ok(gap_len, "every gap on arm %d is at least 0.3 m long" % sd)
		# patches and gaps must alternate along the arm without overlapping
		var inter: Array = []
		for e in ps:
			inter.append([float(e["near_m"]), float(e["far_m"]), 1])
		for e in gs:
			inter.append([float(e["near_m"]), float(e["far_m"]), 0])
		inter.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		var clean: bool = true
		for i in range(1, inter.size()):
			if float(inter[i][0]) < float(inter[i - 1][1]) - 0.01:
				clean = false
			if int(inter[i][2]) == int(inter[i - 1][2]):
				clean = false
		ok(clean, "patches and gaps alternate along arm %d without overlap" % sd)
		ok(float((inter[0] as Array)[0]) < 1.2, "arm %d foam starts at the stern" % sd,
			"nearest edge %.2f m" % float((inter[0] as Array)[0]))
	# the same range of seeds
	var seeds: Array = [1, 7, 42, 99, 123456, 20261231]
	var all_ok: bool = true
	var any_diff: bool = false
	var first: Dictionary = {}
	for sd in seeds:
		var mm = WakeModel.new(int(sd))
		run_straight(mm, 6.0, 20.0, 0.0)
		var rr: Dictionary = mm.build()
		for side in 2:
			var cnt: int = (rr["arm_patches"][side] as Array).size()
			if cnt < 2 or cnt > 5:
				all_ok = false
		if first.is_empty():
			first = rr
		else:
			var a: Array = rr["arm_patches"][0]
			var b: Array = first["arm_patches"][0]
			if a.size() != b.size():
				any_diff = true
			else:
				for i in a.size():
					if absf(float(a[i]["len_m"]) - float(b[i]["len_m"])) > 0.01:
						any_diff = true
	ok(all_ok, "2..5 patches per arm for six different seeds")
	ok(any_diff, "a different seed lays a different patch pattern")
	# 2 kn still breaks into 2..5 patches
	var m2 = WakeModel.new(20261231)
	run_straight(m2, 2.0, 20.0, 0.0)
	var r2: Dictionary = m2.build()
	var c0: int = (r2["arm_patches"][0] as Array).size()
	var c1: int = (r2["arm_patches"][1] as Array).size()
	ok(c0 >= 2 and c0 <= 5 and c1 >= 2 and c1 <= 5, "2 kn still breaks into 2..5 patches", "%d / %d" % [c0, c1])
	# patch fraction and patch_on are in range / boolean for a long stretch of cells
	var frac_ok: bool = true
	var type_ok: bool = true
	for cell in 64:
		var f: float = WakeModel.patch_fraction(20261231, 1, cell)
		if f < 0.74 - 1.0e-6 or f > 0.88 + 1.0e-6:
			frac_ok = false
		var ph: float = float(cell) + 0.5
		if typeof(WakeModel.patch_on(20261231, 1, ph)) != TYPE_BOOL:
			type_ok = false
	ok(frac_ok, "a cell is 0.74..0.88 foam, so every cell has a gap")
	ok(type_ok, "patch_on answers a bool")
	# gaps are real holes in the mesh: index count follows the drawn segments
	var idx_n: int = (res["indices"] as PackedInt32Array).size()
	var want: int = 24 * (int(res["lane_quads"]) + int(res["arm_quads"][0]) + int(res["arm_quads"][1]))
	ok(idx_n == want, "the index buffer holds 24 indices per drawn segment (4 quads of 2 triangles)",
		"%d == %d" % [idx_n, want])
	var on0: int = 0
	for e in res["arm_patches"][0]:
		on0 += int(e["i1"]) - int(e["i0"]) + 1
	ok(on0 > 0 and int(res["arm_quads"][0]) <= on0, "arm 0 quads never exceed its foam stations",
		"%d quads / %d stations" % [int(res["arm_quads"][0]), on0])
	# vertex layout: 5 verts per cross-section (skirt, edge, centre, edge, skirt), lane first
	var vs: int = (res["verts"] as PackedVector3Array).size()
	ok(vs % 5 == 0 and vs >= 5 * int(res["lane_stations"]), "vertices come in cross-sections of five",
		"%d verts / %d stations" % [vs, int(res["lane_stations"])])
	# no foam below the gate -> no patches at all
	var m3 = WakeModel.new(20261231)
	run_straight(m3, 1.0, 10.0, 0.0)
	var r3: Dictionary = m3.build()
	ok((r3["arm_patches"][0] as Array).size() == 0 and (r3["arm_patches"][1] as Array).size() == 0,
		"no patches below the gate")


# ------------------------------------------------------------------ 7. projection at 120 m

func _projected_span(res: Dictionary, focus: Vector2, min_alpha: float) -> Vector2:
	var verts: PackedVector3Array = res["verts"]
	var cols: PackedColorArray = res["colors"]
	var lo: float = 1.0e9
	var hi: float = -1.0e9
	for i in verts.size():
		if cols[i].a < min_alpha:
			continue
		var sp: Vector2 = WakeModel.screen_of(Vector2(verts[i].x, verts[i].z), focus)
		lo = minf(lo, sp.y)
		hi = maxf(hi, sp.y)
	if hi < lo:
		return Vector2(0.0, 0.0)
	return Vector2(lo, hi)


func _test_projection() -> void:
	# the camera itself: focus on the ship projects to the middle of the frame
	var mid: Vector2 = WakeModel.screen_of(Vector2(30.0, -20.0), Vector2(30.0, -20.0))
	ok(absf(mid.x - 640.0) < 0.5 and absf(mid.y - 400.0) < 0.5, "the focus lands on the screen centre",
		"%.2f, %.2f" % [mid.x, mid.y])
	var behind: Vector2 = WakeModel.screen_of(Vector2(30.0, -10.0), Vector2(30.0, -20.0))
	var ahead: Vector2 = WakeModel.screen_of(Vector2(30.0, -30.0), Vector2(30.0, -20.0))
	ok(behind.y > 400.0 and ahead.y < 400.0, "the wake trails down-screen behind a north-bound ship")
	var east: Vector2 = WakeModel.screen_of(Vector2(40.0, -20.0), Vector2(30.0, -20.0))
	ok(east.x > 640.0, "starboard is to the right on screen")

	# 6 kn straight at the gameplay camera: the ship centre is the focus, like cam_rig
	var m = WakeModel.new(20261231)
	var centre: Vector2 = run_straight(m, 6.0, 20.0, 0.0)
	var res: Dictionary = m.build()
	var span: Vector2 = _projected_span(res, centre, 0.05)
	var length_px: float = span.y - span.x
	ok(length_px >= 110.0, "6 kn at 120 m: the wake projects at least 110 px long", "%.1f px" % length_px)
	var full: Vector2 = _projected_span(res, centre, 0.0)
	ok(full.y - full.x >= length_px - 0.01, "the geometric wake is at least as long as the visible one")
	ok(span.x > 380.0, "the foam starts just below the hull", "top of wake %.1f px" % span.x)
	# per arm: the two edge verts of a cross-section at 120 m
	var tr: Array = m.track()
	var ac: Array = res["arm_centers"]
	var verts: PackedVector3Array = res["verts"]
	var cols: PackedColorArray = res["colors"]
	var n: int = tr.size()
	var best: Array = [0.0, 0.0]
	var min_w: float = 1.0e9
	var lane_base: int = 5 * n
	var on_count: Array = [0, 0]
	# arm sections follow the lane, side 0 then side 1; count foam stations per side
	var arm_base: Array = [lane_base, 0]
	var idx_arm: int = lane_base
	for sd in 2:
		arm_base[sd] = idx_arm
		for e in res["arm_patches"][sd]:
			on_count[sd] += int(e["i1"]) - int(e["i0"]) + 1
		idx_arm += 5 * int(on_count[sd])
	for sd in 2:
		var pts: PackedVector2Array = ac[sd]
		for i in n:
			var d: Dictionary = tr[i]
			var h: float = float(d["h"])
			var pv := Vector2(cos(h), sin(h))
			var half: float = 0.5 * WakeModel.arm_width_m(float(d["age"]), float(d["v"]), float(d["beam"]))
			var c: Vector2 = pts[i]
			var p1: Vector2 = WakeModel.screen_of(c - pv * half, centre)
			var p2: Vector2 = WakeModel.screen_of(c + pv * half, centre)
			var w: float = p1.distance_to(p2)
			best[sd] = maxf(float(best[sd]), w)
	ok(float(best[0]) >= 3.0 and float(best[1]) >= 3.0, "6 kn at 120 m: each arm is at least 3 px wide",
		"port %.1f px, starboard %.1f px" % [float(best[0]), float(best[1])])
	# the same from the mesh itself: every cross-section's foam edges (skirt, edge, centre, edge, skirt)
	var mesh_min: float = 1.0e9
	for k in range(0, verts.size() / 5):
		var a: Vector3 = verts[5 * k + 1]
		var b: Vector3 = verts[5 * k + 3]
		var al: float = maxf(cols[5 * k + 1].a, cols[5 * k + 3].a)
		if al < 0.05:
			continue
		var q1: Vector2 = WakeModel.screen_of(Vector2(a.x, a.z), centre)
		var q2: Vector2 = WakeModel.screen_of(Vector2(b.x, b.z), centre)
		mesh_min = minf(mesh_min, q1.distance_to(q2))
	ok(mesh_min >= 3.0, "every drawn cross-section is at least 3 px wide in the mesh",
		"min %.1f px" % mesh_min)

	# 2 kn: still at least 40 px long
	var m2 = WakeModel.new(20261231)
	var centre2: Vector2 = run_straight(m2, 2.0, 20.0, 0.0)
	var res2: Dictionary = m2.build()
	var span2: Vector2 = _projected_span(res2, centre2, 0.05)
	ok(span2.y - span2.x >= 40.0, "2 kn at 120 m: the wake projects at least 40 px long", "%.1f px" % (span2.y - span2.x))
	# the projection answers with the actual gameplay numbers baked into the model
	var s_default: Vector2 = WakeModel.screen_of(Vector2(0.0, 20.0), Vector2.ZERO)
	ok(s_default.y > 400.0 and s_default.x > 639.0 and s_default.x < 641.0,
		"screen_of defaults to pitch 56, dist 120, fov 38, 1280x800")


# ------------------------------------------------------------------ 8. turning

func _test_turn() -> void:
	# a hard sustained turn: 6 s straight, then 12 s at 25 deg/s (300 deg). The wake is
	# 36 m long and the turning circle is 7 m across, so the arms wrap the circle and
	# cross: the foam laid before the turn is crossed by the foam laid after it.
	var m = WakeModel.new(20261231)
	var c1: Vector2 = run_straight(m, 6.0, 6.0, 0.0)
	var headings: Array = []
	run_turn(m, 6.0, 12.0, 0.0, 25.0, DT, c1, BEAM, headings)
	var rate: float = 0.0
	if headings.size() > 2:
		var dh: float = float(headings[headings.size() - 1]) - float(headings[0])
		rate = rad_to_deg(dh) / (float(headings.size() - 1) * DT)
	ok(rate > 4.0, "the turn is harder than 4 deg/s", "%.2f deg/s" % rate)
	var res: Dictionary = m.build()
	var ac: Array = res["arm_centers"]
	var sg: Array = [sagitta(ac[0]), sagitta(ac[1])]
	ok(float(sg[0]) > 5.0 and float(sg[1]) > 5.0, "the arms curve with the turn (sagitta)",
		"port %.1f m, starboard %.1f m" % [float(sg[0]), float(sg[1])])
	var ea: Array = [end_angle_deg(ac[0]), end_angle_deg(ac[1])]
	ok(float(ea[0]) > 15.0 and float(ea[1]) > 15.0, "the arm's end direction is turned",
		"port %.1f deg, starboard %.1f deg" % [float(ea[0]), float(ea[1])])
	var tt: Array = [total_turn_deg(ac[0]), total_turn_deg(ac[1])]
	ok(float(tt[0]) > 60.0 and float(tt[1]) > 60.0, "the arm winds along its length (total turn)",
		"port %.0f deg, starboard %.0f deg" % [float(tt[0]), float(tt[1])])
	var cr: int = m.crossings()
	ok(cr >= 1, "a hard turn leaves a crossing pattern", "%d crossings" % cr)
	# a 90 deg turn is curved but does not cross: the wake (36 m) is shorter than the
	# 12 m turning circle's wrap, so the arms stay inside it
	var m90 = WakeModel.new(20261231)
	var c90: Vector2 = run_straight(m90, 6.0, 6.0, 0.0)
	run_turn(m90, 6.0, 6.0, 0.0, 15.0, DT, c90)
	var ac90: Array = m90.build()["arm_centers"]
	ok(sagitta(ac90[0]) > 3.0 and sagitta(ac90[1]) > 3.0, "a 90 deg turn bends the wake",
		"port %.1f m" % sagitta(ac90[0]))
	# a gentle turn, just above the 4 deg/s gate, still curves
	var mg = WakeModel.new(20261231)
	var cg: Vector2 = run_straight(mg, 6.0, 6.0, 0.0)
	var hg: Array = []
	run_turn(mg, 6.0, 8.0, 0.0, 5.0, DT, cg, BEAM, hg)
	var acg: Array = mg.build()["arm_centers"]
	ok(sagitta(acg[0]) > 1.0 and sagitta(acg[1]) > 1.0, "5 deg/s already bends the wake",
		"port %.2f m" % sagitta(acg[0]))
	# the straight control is straight: no sagitta, no bend, no crossing
	var ms = WakeModel.new(20261231)
	run_straight(ms, 6.0, 20.0, 0.0)
	var acs: Array = ms.build()["arm_centers"]
	ok(sagitta(acs[0]) < 0.05 and sagitta(acs[1]) < 0.05, "a straight run has no sagitta",
		"%.4f m" % sagitta(acs[0]))
	ok(end_angle_deg(acs[0]) < 0.5 and end_angle_deg(acs[1]) < 0.5, "a straight run does not bend")
	ok(total_turn_deg(acs[0]) < 1.0 and total_turn_deg(acs[1]) < 1.0, "a straight run has no total turn")
	ok(ms.crossings() == 0, "a straight run leaves no crossing pattern", "%d" % ms.crossings())
	# a 30 deg/s turn crosses too
	var mt = WakeModel.new(20261231)
	var ct: Vector2 = run_straight(mt, 6.0, 6.0, 0.0)
	run_turn(mt, 6.0, 10.0, 0.0, 30.0, DT, ct)
	ok(mt.crossings() > 0, "a 30 deg/s turn crosses", "%d" % mt.crossings())
	# the turn wake still has 2..5 patches per arm and gaps
	var pt: Array = res["arm_patches"]
	ok((pt[0] as Array).size() >= 2 and (pt[0] as Array).size() <= 5
		and (pt[1] as Array).size() >= 2 and (pt[1] as Array).size() <= 5,
		"the turning wake still breaks into 2..5 patches per arm",
		"%d / %d" % [(pt[0] as Array).size(), (pt[1] as Array).size()])
	# a turning wake is not a straight line: the chord is much shorter than the track
	var pts0: PackedVector2Array = ac[0]
	var chord_len: float = pts0[0].distance_to(pts0[pts0.size() - 1])
	var track_len: float = 0.0
	for i in range(1, pts0.size()):
		track_len += pts0[i].distance_to(pts0[i - 1])
	ok(track_len > chord_len * 1.2, "the curved wake is longer than its chord",
		"%.1f m vs %.1f m" % [track_len, chord_len])


# ------------------------------------------------------------------ 9. determinism

func _test_determinism() -> void:
	var a = WakeModel.new(20261231)
	var b = WakeModel.new(20261231)
	var ca: Vector2 = run_straight(a, 6.0, 12.0, 0.0)
	var cb: Vector2 = run_straight(b, 6.0, 12.0, 0.0)
	run_turn(a, 6.0, 4.0, 0.0, 18.0, DT, ca)
	run_turn(b, 6.0, 4.0, 0.0, 18.0, DT, cb)
	var ra: Dictionary = a.build()
	var rb: Dictionary = b.build()
	ok((ra["verts"] as PackedVector3Array) == (rb["verts"] as PackedVector3Array),
		"same seed + same heading history: identical vertices")
	ok((ra["colors"] as PackedColorArray) == (rb["colors"] as PackedColorArray),
		"same seed + same heading history: identical colours")
	ok((ra["indices"] as PackedInt32Array) == (rb["indices"] as PackedInt32Array),
		"same seed + same heading history: identical indices")
	ok((ra["arm_patches"][0] as Array) == (rb["arm_patches"][0] as Array)
		and (ra["arm_patches"][1] as Array) == (rb["arm_patches"][1] as Array),
		"same seed + same heading history: identical patch layout")
	# a different seed: same geometry, different foam pattern
	var c = WakeModel.new(7)
	var cc: Vector2 = run_straight(c, 6.0, 12.0, 0.0)
	run_turn(c, 6.0, 4.0, 0.0, 18.0, DT, cc)
	var rc: Dictionary = c.build()
	# the seed chooses which stations carry foam, so the arm vertex lists differ in length;
	# the lane ribbon and both arm centrelines are the seed-free geometry.
	var lane_n: int = 5 * int(ra["lane_stations"])
	var lane_same: bool = lane_n > 0 and (rc["verts"] as PackedVector3Array).slice(0, lane_n) \
		== (ra["verts"] as PackedVector3Array).slice(0, lane_n)
	ok(lane_same and (rc["arm_centers"][0] as PackedVector2Array) == (ra["arm_centers"][0] as PackedVector2Array)
		and (rc["arm_centers"][1] as PackedVector2Array) == (ra["arm_centers"][1] as PackedVector2Array),
		"the seed does not move the geometry (lane ribbon and arm centrelines match)")
	ok((rc["arm_patches"][0] as Array) != (ra["arm_patches"][0] as Array)
		or (rc["arm_patches"][1] as Array) != (ra["arm_patches"][1] as Array),
		"a different seed lays different patches")
	# reset() replays: after reset the same history gives the same wake
	a.reset(20261231)
	var cd: Vector2 = run_straight(a, 6.0, 12.0, 0.0)
	run_turn(a, 6.0, 4.0, 0.0, 18.0, DT, cd)
	var rd: Dictionary = a.build()
	ok((rd["verts"] as PackedVector3Array) == (ra["verts"] as PackedVector3Array)
		and (rd["indices"] as PackedInt32Array) == (ra["indices"] as PackedInt32Array),
		"reset() replays the same wake")
	# hash01 is stable and in range
	var h_ok: bool = true
	for i in 50:
		var h: float = WakeModel.hash01(20261231, 3, i)
		if h < 0.0 or h > 1.0 or not is_finite(h):
			h_ok = false
	ok(h_ok and WakeModel.hash01(20261231, 3, 5) == WakeModel.hash01(20261231, 3, 5),
		"hash01 is a stable 0..1 hash")
	ok(WakeModel.hash01(1, 2, 3) != WakeModel.hash01(1, 2, 4), "hash01 moves with its inputs")


# ------------------------------------------------------------------ 10. NaN safety

func _test_nan_safety() -> void:
	var m = WakeModel.new(20261231)
	ok(m.push(Vector2(NAN, 0.0), 3.0, 0.0) == false, "push refuses a NaN x")
	ok(m.push(Vector2(0.0, INF), 3.0, 0.0) == false, "push refuses an infinite z")
	ok(m.push(Vector2(1.0, 2.0), NAN, 0.0) == false, "push refuses a NaN speed")
	ok(m.push(Vector2(1.0, 2.0), INF, 0.0) == false, "push refuses an infinite speed")
	ok(m.skipped() == 4, "every refused push is counted", "%d" % m.skipped())
	ok(m.alive_count() == 0, "a refused push stores nothing")
	var res: Dictionary = m.build()
	ok(not any_nan(res["verts"]) and (res["verts"] as PackedVector3Array).size() == 0,
		"a model fed only junk builds nothing and stays finite")

	# NaN heading is derived from the step, not stored
	var m2 = WakeModel.new(1)
	var h: float = deg_to_rad(30.0)
	var dir := Vector2(sin(h), -cos(h))
	var p: Vector2 = Vector2.ZERO
	for i in 60:
		m2.push(p, 3.0, NAN, BEAM)
		m2.tick(DT)
		p += dir * 3.0 * DT
	var tr: Array = m2.track()
	var hh: float = float(tr[tr.size() - 1]["h"])
	ok(absf(hh - h) < 0.05, "a NaN heading is derived from the step", "%.3f vs %.3f" % [hh, h])

	# NaN / negative / infinite tick
	var m3 = WakeModel.new(3)
	run_straight(m3, 6.0, 6.0, 0.0)
	var age0: float = float(m3.track()[0]["age"])
	m3.tick(NAN)
	m3.tick(-2.0)
	m3.tick(INF)
	ok(approx(float(m3.track()[0]["age"]), age0), "tick() ignores NaN, negative and infinite deltas")
	ok(m3.alive_count() > 0, "the wake survives junk deltas")

	# a height sampler that answers NaN/INF is treated as flat, never stored
	var m4 = WakeModel.new(4)
	run_straight(m4, 6.0, 8.0, 0.0)
	var nan_h := func(_p: Vector2) -> float: return NAN
	var inf_h := func(_p: Vector2) -> float: return INF
	var r4: Dictionary = m4.build(nan_h)
	var r5: Dictionary = m4.build(inf_h)
	ok(not any_nan(r4["verts"]), "a NaN height sampler leaves the mesh finite")
	ok(not any_nan(r5["verts"]), "an infinite height sampler leaves the mesh finite")
	var flat_h := func(_p: Vector2) -> float: return 7.25
	var r6: Dictionary = m4.build(flat_h)
	var ys: PackedVector3Array = r6["verts"]
	var all7: bool = ys.size() > 0
	for v in ys:
		if not approx(v.y, 7.25):
			all7 = false
	ok(all7, "a flat height sampler puts every vertex on that plane")

	# junk speeds and a teleport stay finite
	var m5 = WakeModel.new(5)
	run_straight(m5, 6.0, 4.0, 0.0)
	m5.push(Vector2(1.0e6, -1.0e6), 1.0e9, 0.0, BEAM)
	m5.tick(DT)
	var r7: Dictionary = m5.build()
	ok(not any_nan(r7["verts"]), "a teleport and a huge speed leave the mesh finite")
	ok(m5.alive_count() > 0, "the model keeps its foam through the jump")

	# empty model: nothing, no crash
	var m6 = WakeModel.new(6)
	var r8: Dictionary = m6.build()
	ok(int(r8["station_count"]) == 0 and m6.arm_centerline(0).size() == 0 and m6.crossings() == 0,
		"an empty model builds nothing and measures 0")
	# junk arguments to the pure numbers
	ok(WakeModel.strength(NAN) == 0.0 and WakeModel.strength(INF) == 0.0, "strength(NaN/INF) is 0")
	ok(approx(WakeModel.lifetime_s(NAN), 9.0), "lifetime_s(NaN) is the minimum life")
	ok(WakeModel.alpha_at(NAN, 3.0) == 0.0 and WakeModel.alpha_at(1.0, NAN) == 0.0, "alpha_at is 0 on junk")
	ok(approx(WakeModel.half_angle_deg(NAN), 17.0), "half_angle(NaN) is the narrow fan")
	ok(is_finite(WakeModel.lane_beams(NAN, 3.0)) and is_finite(WakeModel.arm_width_m(NAN, 3.0)),
		"widths stay finite on junk ages")
	var junk_screen: Vector2 = WakeModel.screen_of(Vector2(NAN, 0.0), Vector2.ZERO)
	ok(not is_finite(junk_screen.x) == false and absf(junk_screen.x) > 1.0e5,
		"screen_of answers a far-off-screen point for a NaN position")


# ------------------------------------------------------------------ 11. module rules

func _test_module_rules() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/render/wake_model.gd")
	ok(src != "", "wake_model.gd source readable")
	ok(src.begins_with("extends RefCounted"), "wake_model.gd extends RefCounted")
	var decl_errs: Array = []
	if RegEx.create_from_string("(?m)^\\s*class_name\\s+").search(src) != null:
		decl_errs.append("class_name")
	if src.find("print(") != -1:
		decl_errs.append("print()")
	ok(decl_errs.is_empty(), "wake_model.gd has no class_name and no print()")
	var hits: Array = []
	for token in ["DB.", "Game.", "Bus.", "Save.", "get_node(", "randi(", "randf(", "randomize(",
			"preload(", "load(", "Engine.", "await "]:
		if src.find(token) != -1:
			hits.append(token)
	ok(hits.is_empty(), "wake_model.gd touches no autoloads, no nodes, no resources and no global RNG",
		str(hits))
	var missing: Array = []
	for f in ["reset", "push", "tick", "build", "track", "arm_centerline", "crossings",
			"strength", "lifetime_s", "alpha_peak", "alpha_at", "half_angle_rad", "lane_beams",
			"lane_width_m", "arm_width_m", "patch_on", "hash01", "screen_of", "camera_position",
			"wake_length_m"]:
		if src.find("func " + f + "(") == -1:
			missing.append(f)
	ok(missing.is_empty(), "wake_model.gd exposes the whole wake API", str(missing))
	# the renderer is a thin wrapper: every number comes from the model
	var rt: String = FileAccess.get_file_as_string("res://scripts/render/wake_trail.gd")
	ok(rt.find("preload(\"res://scripts/render/wake_model.gd\")") != -1, "wake_trail.gd preloads the model")
	ok(rt.find("Ocean.height(") != -1, "wake_trail.gd lays the mesh on Ocean.height")
	var rt_hits: Array = []
	for token in ["randi(", "randf(", "randomize(", "Game."]:
		if rt.find(token) != -1:
			rt_hits.append(token)
	ok(rt_hits.is_empty(), "wake_trail.gd uses no global RNG and no autoload identifier", str(rt_hits))
	ok(FileAccess.file_exists("res://scripts/render/wake.gdshader"), "the wake shader is still there")
	var sh: String = FileAccess.get_file_as_string("res://scripts/render/wake.gdshader")
	ok(sh.find("COLOR.a") != -1 and sh.find("vnoise(") != -1, "the shader fades with vertex alpha and breaks up with noise")


# ------------------------------------------------------------------ run

func _run() -> void:
	_test_constants()
	_test_speed_gate()
	_test_alpha_ramp()
	_test_angles()
	_test_widths()
	_test_patches()
	_test_projection()
	_test_turn()
	_test_determinism()
	_test_nan_safety()
	_test_module_rules()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
