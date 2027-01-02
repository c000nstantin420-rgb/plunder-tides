extends SceneTree
## Numbers probe for scripts/render/wake_model.gd: straight run at 6 kn, a 2 kn run and
## a turning run, printed as the counts the tests and the frame need.
## usage: godot --headless --path . --script tools/probe_wake_model.gd

const WakeModel = preload("res://scripts/render/wake_model.gd")
const KN := 0.514444


func _initialize() -> void:
	call_deferred("_run")


func run_straight(m, speed_kn: float, seconds: float, heading_deg: float, dt: float = 1.0 / 60.0,
		start: Vector2 = Vector2.ZERO) -> void:
	var v: float = speed_kn * KN
	var h: float = deg_to_rad(heading_deg)
	var dir := Vector2(sin(h), -cos(h))
	var p: Vector2 = start
	var steps: int = int(seconds / dt)
	for i in steps:
		m.push(p, v, h, 3.6)
		m.tick(dt)
		p += dir * v * dt


func run_turn(m, speed_kn: float, seconds: float, heading_deg: float, turn_deg_s: float,
		dt: float = 1.0 / 60.0, start: Vector2 = Vector2.ZERO) -> void:
	var v: float = speed_kn * KN
	var h: float = deg_to_rad(heading_deg)
	var p: Vector2 = start
	var steps: int = int(seconds / dt)
	for i in steps:
		var dir := Vector2(sin(h), -cos(h))
		m.push(p, v, h, 3.6)
		m.tick(dt)
		p += dir * v * dt
		h += deg_to_rad(turn_deg_s) * dt


func crossings(a: PackedVector2Array, b: PackedVector2Array, skip: int = 2) -> int:
	var n: int = 0
	for i in range(0, a.size() - 1):
		for j in range(0, b.size() - 1):
			if absi(i - j) <= skip:
				continue
			if _seg_cross(a[i], a[i + 1], b[j], b[j + 1]):
				n += 1
	return n


func self_crossings(a: PackedVector2Array, skip: int = 4) -> int:
	var n: int = 0
	for i in range(0, a.size() - 1):
		for j in range(i + skip, a.size() - 1):
			if _seg_cross(a[i], a[i + 1], a[j], a[j + 1]):
				n += 1
	return n


func all_crossings(ac: Array) -> int:
	return crossings(ac[0], ac[1], 2) + self_crossings(ac[0], 4) + self_crossings(ac[1], 4)


func _seg_cross(p1: Vector2, p2: Vector2, p3: Vector2, p4: Vector2) -> bool:
	var d1: Vector2 = p2 - p1
	var d2: Vector2 = p4 - p3
	var den: float = d1.x * d2.y - d1.y * d2.x
	if absf(den) < 1.0e-9:
		return false
	var t: float = ((p3.x - p1.x) * d2.y - (p3.y - p1.y) * d2.x) / den
	var u: float = ((p3.x - p1.x) * d1.y - (p3.y - p1.y) * d1.x) / den
	return t > 0.0 and t < 1.0 and u > 0.0 and u < 1.0


func _run() -> void:
	for seed_v in [20261231, 7, 99]:
		var m = WakeModel.new(seed_v)
		run_straight(m, 6.0, 20.0, 0.0)
		var res: Dictionary = m.build()
		var verts: PackedVector3Array = res["verts"]
		print("SEED ", seed_v, " stations=", res["station_count"], " verts=", verts.size(),
			" lane_quads=", res["lane_quads"], " arm_quads=", res["arm_quads"])
		for side in 2:
			var ps: Array = res["arm_patches"][side]
			var gs: Array = res["arm_gaps"][side]
			var plen: String = ""
			for e in ps:
				plen += "%.1f " % float(e["len_m"])
			var glen: String = ""
			for e in gs:
				glen += "%.1f " % float(e["len_m"])
			print("  arm", side, " patches=", ps.size(), " [", plen, "] gaps=", gs.size(), " [", glen, "]")
		# projection at the gameplay camera, focus on the stern
		var focus: Vector2 = m.track()[m.track().size() - 1]["p"]
		var cols: PackedColorArray = res["colors"]
		var lo: float = 1.0e9
		var hi: float = -1.0e9
		var arm_w: Array = [0.0, 0.0]
		for i in verts.size():
			if cols[i].a >= 0.05:
				var sp: Vector2 = WakeModel.screen_of(Vector2(verts[i].x, verts[i].z), focus)
				lo = minf(lo, sp.y)
				hi = maxf(hi, sp.y)
		print("  projected len(px) alpha>=0.05: ", hi - lo, "  y range ", lo, "..", hi)
		var ac: Array = res["arm_centers"]
		for side in 2:
			var pts: PackedVector2Array = ac[side]
			var n: int = pts.size()
			# width: vertex pair distance at the station 10 m behind the stern
			var sb: PackedFloat32Array = res["s_behind"]
			for i in n:
				if sb[i] > 9.0 and sb[i] < 11.0:
					var sp1: Vector2 = WakeModel.screen_of(pts[i], focus)
					var sgn: float = -1.0 if side == 0 else 1.0
					var h: float = 0.0
					var d: Dictionary = m.track()[i]
					h = float(d["h"])
					var pv := Vector2(cos(h), sin(h))
					var half: float = 0.5 * WakeModel.arm_width_m(float(d["age"]), float(d["v"]), 3.6)
					var sp2: Vector2 = WakeModel.screen_of(pts[i] + pv * (sgn * 0.0) + pv * half, focus)
					arm_w[side] = maxf(arm_w[side], absf(sp2.x - sp1.x) + absf(sp2.y - sp1.y))
		print("  arm width px near 10 m: ", arm_w)
		# measured V angle
		for side in 2:
			var pts: PackedVector2Array = ac[side]
			var n: int = pts.size()
			var head: Vector2 = pts[n - 1]
			for i in n:
				var sbv: float = res["s_behind"][i]
				if sbv > 9.0 and sbv < 11.0:
					var d: Vector2 = pts[i] - head
					print("  arm", side, " measured angle deg: ", rad_to_deg(atan2(absf(d.x), absf(d.y))),
						" model: ", WakeModel.half_angle_deg(6.0 * KN), " s=", sbv)
		# curvature of a straight run
		for side in 2:
			var pts: PackedVector2Array = ac[side]
			var chord: Vector2 = pts[pts.size() - 1] - pts[0]
			var maxdev: float = 0.0
			for p in pts:
				var t: float = (p - pts[0]).dot(chord) / chord.length_squared()
				var proj: Vector2 = pts[0] + chord * t
				maxdev = maxf(maxdev, p.distance_to(proj))
			print("  straight sagitta arm", side, ": ", maxdev, " crossings=", crossings(ac[0], ac[1]))

	# --- 2 kn projection
	var m2 = WakeModel.new(20261231)
	run_straight(m2, 2.0, 20.0, 0.0)
	var r2: Dictionary = m2.build()
	var v2: PackedVector3Array = r2["verts"]
	var c2: PackedColorArray = r2["colors"]
	var f2: Vector2 = m2.track()[m2.track().size() - 1]["p"]
	var lo2: float = 1.0e9
	var hi2: float = -1.0e9
	for i in v2.size():
		if c2[i].a >= 0.05:
			var sp: Vector2 = WakeModel.screen_of(Vector2(v2[i].x, v2[i].z), f2)
			lo2 = minf(lo2, sp.y)
			hi2 = maxf(hi2, sp.y)
	print("2 kn: stations=", r2["station_count"], " len px(alpha>=0.05)=", hi2 - lo2,
		" patches=", r2["arm_patches"][0].size(), "/", r2["arm_patches"][1].size())

	# --- turn scenarios
	for scen in [[15.0, 5.0], [20.0, 6.0], [30.0, 5.0], [40.0, 4.0], [15.0, 8.0], [60.0, 3.0]]:
		var m3 = WakeModel.new(20261231)
		run_straight(m3, 6.0, 8.0, 0.0)
		run_turn(m3, 6.0, float(scen[1]), 0.0, float(scen[0]))
		var r3: Dictionary = m3.build()
		var ac3: Array = r3["arm_centers"]
		print("turn ", scen[0], "deg/s x ", scen[1], "s: stations=", r3["station_count"],
			" patches=", r3["arm_patches"][0].size(), "/", r3["arm_patches"][1].size(),
			" cross arm-arm=", crossings(ac3[0], ac3[1], 2),
			" self=", self_crossings(ac3[0], 4) + self_crossings(ac3[1], 4))
		for side in 2:
			var pts: PackedVector2Array = ac3[side]
			var chord: Vector2 = pts[pts.size() - 1] - pts[0]
			var maxdev: float = 0.0
			for p in pts:
				var t: float = (p - pts[0]).dot(chord) / chord.length_squared()
				maxdev = maxf(maxdev, p.distance_to(pts[0] + chord * t))
			var d0: Vector2 = (pts[1] - pts[0]).normalized()
			var d1: Vector2 = (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
			print("   arm", side, " sagitta=", maxdev, " end angle=",
				rad_to_deg(acos(clampf(d0.dot(d1), -1.0, 1.0))))
	# --- S turn (left then right)
	var ms = WakeModel.new(20261231)
	run_straight(ms, 6.0, 6.0, 0.0)
	run_turn(ms, 6.0, 4.0, 0.0, 20.0)
	run_turn(ms, 6.0, 4.0, 80.0, -20.0, 1.0 / 60.0, ms.track()[ms.track().size() - 1]["p"])
	var rs: Dictionary = ms.build()
	print("S-turn: patches=", rs["arm_patches"][0].size(), "/", rs["arm_patches"][1].size(),
		" cross=", all_crossings(rs["arm_centers"]))
	print("DONE")
	quit(0)
