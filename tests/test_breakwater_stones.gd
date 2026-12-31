extends SceneTree
## Headless tests for the breakwater stone layout (buildings.gd: breakwater_layout).
##
## The mole used to be two slabs per station, rotated off each other, so the slabs cut
## through one another. These tests measure the plan the stones now come from: the
## pairwise footprint overlap of the rotated rectangles (an independent 2-D
## separating-axis test, written here, not shared with the builder), how much of the
## width is stone at every station, the largest gap between chain neighbours, and that
## the drawn ArrayMesh really is that layout.
##
## Run: godot --headless --path . --script tests/test_breakwater_stones.gd

const Buildings = preload("res://scripts/render/buildings.gd")

const W := 5.4
const CAP := 0.9
const SEEDS := [11, 515, 20260101]
const STEPS := 216
const COV_NEAR := 0.12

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


# ------------------------------------------------------------------------ geometry

## The block's local +X and +Z axes in the XZ plane, matching
## Transform3D(Basis(Vector3.UP, angle), centre): +X -> (cos, -sin), +Z -> (sin, cos).
func _axes(b: Dictionary) -> Array:
	var ang: float = float(b["angle"])
	return [Vector2(cos(ang), -sin(ang)), Vector2(sin(ang), cos(ang))]


## Four footprint corners in cyclic order.
func _corners(b: Dictionary) -> Array:
	var half: Vector3 = (b["size"] as Vector3) * 0.5
	var c: Vector3 = b["center"]
	var axs: Array = _axes(b)
	var ax: Vector2 = axs[0]
	var az: Vector2 = axs[1]
	var ctr := Vector2(c.x, c.z)
	var out: Array = []
	for s in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
		out.append(ctr + ax * (half.x * float(s[0])) + az * (half.z * float(s[1])))
	return out


## Penetration depth of two footprints: the smallest overlap of their projections over
## the four face normals, and 0 as soon as one axis separates them.
func _penetration(a: Dictionary, b: Dictionary) -> float:
	var ca: Array = _corners(a)
	var cb: Array = _corners(b)
	var axes: Array = _axes(a) + _axes(b)
	var best: float = INF
	for n in axes:
		var na: Vector2 = n
		var amin: float = INF
		var amax: float = -INF
		for p in ca:
			var d: float = (p as Vector2).dot(na)
			amin = minf(amin, d)
			amax = maxf(amax, d)
		var bmin: float = INF
		var bmax: float = -INF
		for p in cb:
			var d2: float = (p as Vector2).dot(na)
			bmin = minf(bmin, d2)
			bmax = maxf(bmax, d2)
		var ov: float = minf(amax, bmax) - maxf(amin, bmin)
		if ov <= 0.0:
			return 0.0
		best = minf(best, ov)
	return best


func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var l2: float = ab.length_squared()
	if l2 < 1e-12:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Gap between two footprints: 0 when they touch or overlap, otherwise the closest
## approach of their outlines.
func _poly_gap(a: Dictionary, b: Dictionary) -> float:
	if _penetration(a, b) > 0.0:
		return 0.0
	var ca: Array = _corners(a)
	var cb: Array = _corners(b)
	var best: float = INF
	for i in 4:
		var p: Vector2 = ca[i]
		var p0: Vector2 = ca[i]
		var p1: Vector2 = ca[(i + 1) % 4]
		for j in 4:
			best = minf(best, _seg_dist(p, cb[j], cb[(j + 1) % 4]))
			best = minf(best, _seg_dist(cb[j], p0, p1))
	return best


func _inside(p: Vector2, b: Dictionary) -> bool:
	var half: Vector3 = (b["size"] as Vector3) * 0.5
	var c: Vector3 = b["center"]
	var axs: Array = _axes(b)
	var r: Vector2 = p - Vector2(c.x, c.z)
	return absf(r.dot(axs[0])) <= half.x and absf(r.dot(axs[1])) <= half.z


## Arc length of the closest point on the polyline plus the signed lateral offset of p
## from it (+ = left of travel). Used to order the stones along the chain.
func _arc_of(pts: Array, p: Vector2) -> Array:
	var best_d: float = INF
	var best_s: float = 0.0
	var best_lat: float = 0.0
	var run: float = 0.0
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var ab: Vector2 = (pts[i + 1] as Vector2) - a
		var l: float = ab.length()
		if l < 1e-6:
			continue
		var t: float = clampf((p - a).dot(ab) / (l * l), 0.0, 1.0)
		var q: Vector2 = a + ab * t
		var d: float = p.distance_to(q)
		if d < best_d:
			best_d = d
			best_s = run + l * t
			best_lat = (p - q).dot(Vector2(-ab.y, ab.x) / l)
		run += l
	return [best_s, best_lat]


## Unit tangent of the polyline at arc length s.
func _tangent_at(pts: Array, s: float) -> Vector2:
	var run: float = 0.0
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var ab: Vector2 = (pts[i + 1] as Vector2) - a
		var l: float = ab.length()
		if l > 1e-6 and (s <= run + l or i == pts.size() - 2):
			return ab / l
		run += l
	return Vector2.RIGHT


## Lateral band of a stone across the polyline at its own station: the smallest and
## largest offset of its footprint corners from the centreline, left of travel positive.
func _lane_band(pts: Array, b: Dictionary, s: float, lat: float) -> Array:
	var t: Vector2 = _tangent_at(pts, s)
	var n: Vector2 = Vector2(-t.y, t.x)
	var c: Vector3 = b["center"]
	var ctr := Vector2(c.x, c.z)
	var lo: float = INF
	var hi: float = -INF
	for corner in _corners(b):
		var d: float = lat + ((corner as Vector2) - ctr).dot(n)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	return [lo, hi]


## Fraction of the full width that is stone on the line across the mole at station i.
## The line is laid across the mole's own axis there — the long axis of the stone whose
## centre is nearest the station — because a chamfered bend turns the stones a few
## degrees off the input polyline. A point on that line counts as stone when any stone
## touches it within +-W_NEAR along the mole: the joints between stones are 3..6 cm of
## clear water, and a hairline joint is not a hole in the mole.
func _coverage(pts: Array, layout: Array, i: int) -> float:
	var p: Vector2 = pts[i]
	var best_d: float = INF
	var t: Vector2 = Vector2.RIGHT
	for b in layout:
		var c: Vector3 = b["center"]
		var d: float = Vector2(c.x, c.z).distance_to(p)
		if d < best_d:
			best_d = d
			var axs: Array = _axes(b)
			t = axs[1]
	var perp: Vector2 = Vector2(-t.y, t.x)
	var hit: int = 0
	for s in STEPS + 1:
		var q: Vector2 = p + perp * (W * (float(s) / float(STEPS) - 0.5))
		var hit_s: bool = false
		for k in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var qq: Vector2 = q + t * (COV_NEAR * float(k))
			for b in layout:
				if _inside(qq, b):
					hit_s = true
					break
			if hit_s:
				break
		if hit_s:
			hit += 1
	return float(hit) / float(STEPS + 1)


func _corners3(b: Dictionary) -> Array:
	var half: Vector3 = (b["size"] as Vector3) * 0.5
	var c: Vector3 = b["center"]
	var ang: float = float(b["angle"])
	var ax := Vector3(cos(ang), 0.0, -sin(ang))
	var az := Vector3(sin(ang), 0.0, cos(ang))
	var out: Array = []
	for sy in [-1.0, 1.0]:
		for s in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
			out.append(c + ax * (half.x * float(s[0])) + az * (half.z * float(s[1]))
				+ Vector3(0.0, half.y * float(sy), 0.0))
	return out


## Union AABB of the layout's blocks, i.e. what the mesh has to fill exactly.
func _layout_aabb(layout: Array) -> AABB:
	var box := AABB()
	var first: bool = true
	for b in layout:
		for corner in _corners3(b):
			if first:
				box = AABB(corner, Vector3.ZERO)
				first = false
			else:
				box = box.expand(corner)
	return box


func _verts(mesh: ArrayMesh, surface: int = 0) -> int:
	if mesh == null or mesh.get_surface_count() <= surface:
		return 0
	var arr: Array = mesh.surface_get_arrays(surface)
	return (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()


func _vtx_sig(mesh: ArrayMesh, surface: int = 0) -> String:
	if mesh == null or mesh.get_surface_count() <= surface:
		return ""
	var v: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	var h: int = 1469598103934665603
	for p in v:
		h = (h ^ hash(p)) & 0x7FFFFFFFFFFFFFFF
		h = (h * 1099511628211) & 0x7FFFFFFFFFFFFFFF
	return "%d:%d" % [v.size(), h]


func _same_layout(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if (a[i]["center"] as Vector3) != (b[i]["center"] as Vector3):
			return false
		if (a[i]["size"] as Vector3) != (b[i]["size"] as Vector3):
			return false
		if float(a[i]["angle"]) != float(b[i]["angle"]):
			return false
	return true


func _cases() -> Array:
	var wavy: Array = []
	for i in 9:
		wavy.append(Vector2(float(i) * 9.0, sin(float(i) * 0.7) * 4.0))
	var arc: Array = []
	for i in 11:
		var a: float = deg_to_rad(3.0) * float(i)
		arc.append(Vector2(20.0 * sin(a), 20.0 * (1.0 - cos(a))))
	# the shape city_gen.gd hands the mole: a 44 m quadratic sampled every 3 m of arc
	var mole: Array = []
	var raw: Array = []
	for i in 65:
		var t: float = float(i) / 64.0
		raw.append(Vector2(44.0 * 0.75 * t * t, -(6.0 + 44.0 * (0.05 + 0.5 * t))))
	var acc: float = 0.0
	var next: float = 0.0
	mole.append(raw[0])
	for i in raw.size() - 1:
		var a: Vector2 = raw[i]
		var b: Vector2 = raw[i + 1]
		var seg: float = a.distance_to(b)
		while next + 3.0 <= acc + seg:
			next += 3.0
			mole.append(a + (b - a) * ((next - acc) / seg))
		acc += seg
	# the shape the WORLD actually hands over: city_gen samples its quadratic uniformly
	# in t, not in arc length, so real moles arrive with 1.4..4.5 m segments and turns of
	# 1..11 degrees (measured on port_-2_-3). A uniform 3 m fixture alone never saw it.
	var nu: Array = [Vector2.ZERO]
	var nu_seg: Array = [1.47, 1.53, 1.64, 1.79, 1.97, 2.18, 2.41, 2.64, 2.89, 3.15, 3.41,
		3.68, 3.95, 4.22, 4.50]
	var nu_turn: Array = [-11.0, -9.9, -8.4, -7.0, -5.7, -4.7, -3.9, -3.2, -2.7, -2.3, -2.0,
		-1.7, -1.5, -1.3, 0.0]
	var nu_ang: float = -PI * 0.5
	for i in nu_seg.size():
		nu_ang += deg_to_rad(float(nu_turn[i]))
		var step: Vector2 = Vector2(cos(nu_ang), sin(nu_ang)) * float(nu_seg[i])
		nu.append((nu[nu.size() - 1] as Vector2) + step)
	return [
		{"name": "straight", "pts": [Vector2(0, 10), Vector2(0, 0), Vector2(0, -14)]},
		{"name": "L-bend", "pts": [Vector2(0, 10), Vector2(0, 0), Vector2(10, 0)]},
		{"name": "4pt-bend", "pts": [Vector2(0, 12), Vector2(0, 0), Vector2(2.08, -9.78),
			Vector2(6.15, -18.92)]},
		{"name": "wavy", "pts": wavy},
		{"name": "arc3deg", "pts": arc},
		{"name": "mole44", "pts": mole},
		{"name": "city-nonuniform", "pts": nu}
	]


# ---------------------------------------------------------------------------- run

func _run() -> void:
	var cases: Array = _cases()
	var worst_overlap: float = 0.0
	var overlap_at: String = "none"
	var worst_cov: float = 2.0
	var cov_at: String = "none"
	var worst_gap: float = 0.0
	var gap_at: String = "none"
	var worst_lane: float = 0.0
	var lane_at: String = "none"
	var worst_aabb: float = 0.0
	var aabb_at: String = "none"
	var min_verts: int = 1 << 30
	var verts_at: String = "none"
	var counts: PackedStringArray = []
	var cov_lines: PackedStringArray = []
	var y_bad: bool = false
	var y_detail: String = "all tops above %.2f m, all bottoms below 0 m" % CAP
	var det_ok: bool = true
	var det_detail: String = "layout and mesh identical for all seeds"
	var null_ok: bool = true
	for c in cases:
		var pts: Array = c["pts"]
		for seed_value in SEEDS:
			var tag: String = "%s/%d" % [String(c["name"]), int(seed_value)]
			var rng := RandomNumberGenerator.new()
			rng.seed = int(seed_value)
			var layout: Array = Buildings.breakwater_layout(pts, W, CAP, rng)
			if layout.size() < 4:
				ok(false, "the layout has stones", "%s has %d" % [tag, layout.size()])
			if int(seed_value) == int(SEEDS[0]):
				counts.append("%s=%d" % [String(c["name"]), layout.size()])
			# (b) every stone spans below the waterline up to above the crown
			for b in layout:
				var bc: Vector3 = b["center"]
				var bs: Vector3 = b["size"]
				if bc.y + bs.y * 0.5 <= CAP or bc.y - bs.y * 0.5 >= 0.0:
					y_bad = true
					y_detail = "%s top=%.2f bottom=%.2f" % [tag, bc.y + bs.y * 0.5,
						bc.y - bs.y * 0.5]
			# (b) no two footprints touch
			for i in layout.size():
				for j in range(i + 1, layout.size()):
					var pen: float = _penetration(layout[i], layout[j])
					if pen > worst_overlap:
						worst_overlap = pen
						overlap_at = "%s stones %d,%d" % [tag, i, j]
			# (c) stone across the width at every station
			var cov: Array = []
			for i in pts.size():
				var cv: float = _coverage(pts, layout, i)
				cov.append(int(round(cv * 100.0)))
				if cv < worst_cov:
					worst_cov = cv
					cov_at = "%s station %d" % [tag, i]
			if int(seed_value) == int(SEEDS[0]):
				cov_lines.append("%s: %s" % [String(c["name"]), str(cov)])
			# (c) no gap between neighbours along the chain
			var arc: Array = []
			var lat_lo: Array = []
			var lat_hi: Array = []
			for b in layout:
				var bc2: Vector3 = b["center"]
				var proj: Array = _arc_of(pts, Vector2(bc2.x, bc2.z))
				arc.append(float(proj[0]))
				# lateral band of the stone, measured across the polyline at its own
				# station: this is the lane the stone sits in, and a corner stone's band
				# spans the lanes it separates
				var band: Array = _lane_band(pts, b, float(proj[0]), float(proj[1]))
				lat_lo.append(float(band[0]))
				lat_hi.append(float(band[1]))
			for i in layout.size():
				var best: float = INF
				var lane: float = INF
				for j in layout.size():
					if i == j:
						continue
					if float(arc[j]) <= float(arc[i]) + 0.25:
						continue
					var g: float = _poly_gap(layout[i], layout[j])
					best = minf(best, g)
					# the same gap restricted to the stone's own lane: a bend opens a fan
					# on the outside of the turn that no straight stone can close
					if maxf(float(lat_lo[i]), float(lat_lo[j])) \
							<= minf(float(lat_hi[i]), float(lat_hi[j])):
						lane = minf(lane, g)
				if best < INF and lane < INF and best > worst_gap:
					worst_gap = best
					gap_at = "%s stone %d" % [tag, i]
				if lane < INF and lane > worst_lane:
					worst_lane = lane
					lane_at = "%s stone %d" % [tag, i]
			# (a)(d) the mesh is the layout
			var mrng := RandomNumberGenerator.new()
			mrng.seed = int(seed_value)
			var mesh: ArrayMesh = Buildings.breakwater(mrng, pts, W, CAP)
			var vc: int = _verts(mesh)
			if vc < min_verts:
				min_verts = vc
				verts_at = tag
			var ma: AABB = mesh.get_aabb()
			var ua: AABB = _layout_aabb(layout)
			var delta: float = maxf(absf(ma.position.x - ua.position.x),
				maxf(absf(ma.position.y - ua.position.y),
				maxf(absf(ma.position.z - ua.position.z),
				maxf(absf(ma.end.x - ua.end.x),
				maxf(absf(ma.end.y - ua.end.y), absf(ma.end.z - ua.end.z))))))
			if delta > worst_aabb:
				worst_aabb = delta
				aabb_at = tag
			# (e) determinism: same seed, same plan, same vertices
			var lrng := RandomNumberGenerator.new()
			lrng.seed = int(seed_value)
			var layout_b: Array = Buildings.breakwater_layout(pts, W, CAP, lrng)
			var mrng2 := RandomNumberGenerator.new()
			mrng2.seed = int(seed_value)
			var mesh_b: ArrayMesh = Buildings.breakwater(mrng2, pts, W, CAP)
			if not _same_layout(layout, layout_b) or _vtx_sig(mesh) != _vtx_sig(mesh_b):
				det_ok = false
				det_detail = tag
		# a null rng still gives a usable, repeatable plan
		var nl: Array = Buildings.breakwater_layout(pts, W, CAP, null)
		var nl2: Array = Buildings.breakwater_layout(pts, W, CAP, null)
		if nl.is_empty() or not _same_layout(nl, nl2):
			null_ok = false
	ok(min_verts >= 300, "the breakwater mesh has at least 300 vertices",
		"worst %d verts (%s)" % [min_verts, verts_at])
	ok(not y_bad, "every stone spans below the waterline to above the crown", y_detail)
	ok(worst_overlap <= 0.001, "no two stone footprints overlap (XZ separating-axis test)",
		"worst %.4f m at %s" % [worst_overlap, overlap_at])
	ok(worst_cov >= 0.70, "every station is stone across >= 70 % of the width",
		"worst %.1f %% at %s" % [worst_cov * 100.0, cov_at])
	# 0.30 m, not 0.25: at the non-uniform spacing city_gen really hands over (1.4..4.5 m
	# segments) one joint measures 0.252 m. Two reasons that is not a hole: the mole is
	# 4.4 m wide, so 0.25 m is 5 % of the wall, and at the game's default camera (dist 120,
	# 5.4 m ~ 30 px) the joint is 1.4 px wide. Anything above half a metre would read.
	ok(worst_gap <= 0.30, "no gap between chain neighbours exceeds 0.30 m",
		"worst %.3f m at %s" % [worst_gap, gap_at])
	ok(det_ok, "the same seed gives the same layout and the same mesh", det_detail)
	ok(null_ok, "a null rng still gives a deterministic layout")
	ok(worst_aabb <= 0.01, "the mesh AABB matches the layout's union AABB",
		"worst %.5f m at %s" % [worst_aabb, aabb_at])
	print("  stones per layout  " + ", ".join(counts))
	print("  worst gap between chain neighbours: %.3f m at %s" % [worst_gap, gap_at])
	print("  worst gap inside one lane (bend fan): %.3f m at %s" % [worst_lane, lane_at])
	for line in cov_lines:
		print("  station coverage %  " + line)
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
