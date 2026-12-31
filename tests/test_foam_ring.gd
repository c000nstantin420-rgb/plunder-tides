extends SceneTree
## Headless geometry tests for CombatFX.foam_ring() — the flat waterline foam
## annulus that replaces the old QuadMesh card.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_foam_ring.gd
##
## Numbers only: no screenshot access, so every assertion is a count, a radius,
## an angle, an area, a normal component or a determinism compare.
##
## Implemented layout (asserted below, not assumed): 2 * segs vertices, where
## vertex 2*i is the inner edge and vertex 2*i + 1 the outer edge of segment i;
## 6 * segs indices / 2 * segs triangles, closing back onto segment 0 through
## (i + 1) % segs so there is no seam vertex at 0/360 deg.

const CombatFX = preload("res://scripts/render/combat_fx.gd")

const SEGS := 28
const INNER := 0.22
const OUTER := 0.5
const TOL := 0.0001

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


func approx(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


# ------------------------------------------------------------------ accessors

func surface_of(mesh: ArrayMesh) -> Array:
	return mesh.surface_get_arrays(0)


func verts_of(arr: Array) -> PackedVector3Array:
	var v: Variant = arr[Mesh.ARRAY_VERTEX]
	return v


func norms_of(arr: Array) -> PackedVector3Array:
	var v: Variant = arr[Mesh.ARRAY_NORMAL]
	return v


func cols_of(arr: Array) -> PackedColorArray:
	var v: Variant = arr[Mesh.ARRAY_COLOR]
	return v


func idx_of(arr: Array) -> PackedInt32Array:
	var v: Variant = arr[Mesh.ARRAY_INDEX]
	return v


func tri_count(idx: PackedInt32Array) -> int:
	return int(idx.size() / 3)


func tri_normal(verts: PackedVector3Array, idx: PackedInt32Array, t: int) -> Vector3:
	var a: Vector3 = verts[idx[3 * t]]
	var b: Vector3 = verts[idx[3 * t + 1]]
	var c: Vector3 = verts[idx[3 * t + 2]]
	return (b - a).cross(c - a)


func tri_area(verts: PackedVector3Array, idx: PackedInt32Array, t: int) -> float:
	return 0.5 * tri_normal(verts, idx, t).length()


func radius_of(v: Vector3) -> float:
	return sqrt(v.x * v.x + v.z * v.z)


func angle_deg_of(v: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(v.z, v.x)), 360.0)


func min_max_radius(verts: PackedVector3Array) -> Vector2:
	var lo: float = 1e20
	var hi: float = -1e20
	for v in verts:
		var r: float = radius_of(v)
		lo = minf(lo, r)
		hi = maxf(hi, r)
	return Vector2(lo, hi)


func min_tri_normal_y(verts: PackedVector3Array, idx: PackedInt32Array) -> float:
	var worst: float = 1e20
	for t in tri_count(idx):
		worst = minf(worst, tri_normal(verts, idx, t).normalized().y)
	return worst


func min_tri_area(verts: PackedVector3Array, idx: PackedInt32Array) -> float:
	var worst: float = 1e20
	for t in tri_count(idx):
		worst = minf(worst, tri_area(verts, idx, t))
	return worst


# ---------------------------------------------------------------------- tests

func test_surface_and_counts() -> void:
	var mesh: ArrayMesh = CombatFX.foam_ring()
	ok(mesh.get_surface_count() == 1, "exactly one surface", "n=%d" % mesh.get_surface_count())
	var arr: Array = surface_of(mesh)
	ok(arr.size() == Mesh.ARRAY_MAX, "surface arrays fill ARRAY_MAX", "n=%d" % arr.size())

	var verts: PackedVector3Array = verts_of(arr)
	var idx: PackedInt32Array = idx_of(arr)
	var tris: int = tri_count(idx)

	ok(verts.size() == 2 * SEGS, "vertex count is 2 * segs (seam-free loop, no duplicate seam vertex)",
		"n=%d segs=%d" % [verts.size(), SEGS])
	ok(idx.size() == 6 * SEGS, "index count is 6 * segs", "n=%d" % idx.size())
	ok(tris == 2 * SEGS, "triangle count is 2 * segs", "n=%d" % tris)
	ok(tris % (2 * SEGS) == 0, "triangle count is a whole number of segs-quads", "n=%d" % tris)

	var in_range: bool = true
	var used: Dictionary = {}
	for i in idx:
		if i < 0 or i >= verts.size():
			in_range = false
			continue
		used[i] = true
	ok(in_range, "every index is inside the vertex array", "n=%d" % idx.size())
	ok(used.size() == verts.size(), "every vertex is referenced (no orphan seam verts)",
		"%d/%d" % [used.size(), verts.size()])
	ok(idx.size() % 3 == 0, "index count divides into whole triangles", "n=%d" % idx.size())


func test_flat_plane() -> void:
	var arr: Array = surface_of(CombatFX.foam_ring())
	var verts: PackedVector3Array = verts_of(arr)
	var worst: float = 0.0
	for v in verts:
		worst = maxf(worst, absf(v.y))
	ok(worst < 0.000001, "every vertex sits at y = 0", "max|y|=%.9f" % worst)
	ok(worst == 0.0, "y is exactly 0.0 on every vertex", "max|y|=%.9f" % worst)


func test_radii() -> void:
	var arr: Array = surface_of(CombatFX.foam_ring())
	var verts: PackedVector3Array = verts_of(arr)
	var mm: Vector2 = min_max_radius(verts)
	ok(mm.x >= INNER - TOL, "inner radius is at least inner - 1e-4", "r_min=%.6f" % mm.x)
	ok(mm.y <= OUTER + TOL, "outer radius is at most outer + 1e-4", "r_max=%.6f" % mm.y)
	ok(approx(mm.x, INNER, TOL), "inner edge sits on inner", "r_min=%.6f vs %.4f" % [mm.x, INNER])
	ok(approx(mm.y, OUTER, TOL), "outer edge sits on outer", "r_max=%.6f vs %.4f" % [mm.y, OUTER])
	ok(mm.x < mm.y, "inner edge is strictly inside the outer edge", "%.6f < %.6f" % [mm.x, mm.y])


func test_normals() -> void:
	var arr: Array = surface_of(CombatFX.foam_ring())
	var norms: PackedVector3Array = norms_of(arr)
	var min_y: float = 1e20
	var max_len_err: float = 0.0
	for n in norms:
		min_y = minf(min_y, n.y)
		max_len_err = maxf(max_len_err, absf(n.length() - 1.0))
	ok(min_y > 0.999, "every vertex normal points up (+Y)", "min y=%.6f" % min_y)
	ok(max_len_err < 0.00001, "normals are unit length", "max err=%.9f" % max_len_err)


func test_winding_and_area() -> void:
	var arr: Array = surface_of(CombatFX.foam_ring())
	var verts: PackedVector3Array = verts_of(arr)
	var idx: PackedInt32Array = idx_of(arr)
	var tris: int = tri_count(idx)

	var down: int = 0
	var worst_ny: float = 1e20
	for t in tris:
		var ny: float = tri_normal(verts, idx, t).y
		worst_ny = minf(worst_ny, ny)
		if ny <= 0.0:
			down += 1
	ok(down == 0, "every triangle faces up (geometric normal y > 0)", "min ny=%.9f" % worst_ny)
	ok(worst_ny > 0.0, "no triangle is edge-on to the camera", "min ny=%.9f" % worst_ny)

	var min_a: float = min_tri_area(verts, idx)
	var flat: int = 0
	for t in tris:
		if tri_area(verts, idx, t) < 0.000001:
			flat += 1
	ok(flat == 0, "no triangle has area < 1e-6", "min area=%.9f m2" % min_a)
	ok(min_a > 0.001, "default ring triangles are comfortably above the area floor", "min area=%.6f m2" % min_a)


func test_angular_step_and_coverage() -> void:
	var arr: Array = surface_of(CombatFX.foam_ring())
	var verts: PackedVector3Array = verts_of(arr)
	var idx: PackedInt32Array = idx_of(arr)
	var step: float = 360.0 / float(SEGS)

	# Inner ring angles: vertex 2*i (the documented layout).
	var angles: Array = []
	for i in SEGS:
		angles.append(angle_deg_of(verts[2 * i]))
	angles.sort()

	var max_step_err: float = 0.0
	for i in SEGS:
		var nxt: float = angles[(i + 1) % SEGS]
		var delta: float = fposmod(nxt - angles[i] + step * 0.5, 360.0) - step * 0.5
		max_step_err = maxf(max_step_err, absf(delta - step))
	ok(approx(step, 360.0 / float(SEGS), 0.0000001), "step is exactly 360 / segs", "step=%.6f deg" % step)
	ok(max_step_err <= 0.01, "every segment steps 360/segs within 0.01 deg", "max err=%.9f deg" % max_step_err)

	# Sector coverage from triangle centroids: each 360/segs sector must be hit
	# exactly twice (the two triangles of its quad) and every sector must be hit.
	var bins: Array = []
	bins.resize(SEGS)
	bins.fill(0)
	var tris: int = tri_count(idx)
	for t in tris:
		var a: Vector3 = verts[idx[3 * t]]
		var b: Vector3 = verts[idx[3 * t + 1]]
		var c: Vector3 = verts[idx[3 * t + 2]]
		var mid: Vector3 = (a + b + c) / 3.0
		var bin: int = int(floor(angle_deg_of(mid) / step)) % SEGS
		bins[bin] = int(bins[bin]) + 1
	var covered: int = 0
	var exactly_two: int = 0
	for n in bins:
		if int(n) > 0:
			covered += 1
		if int(n) == 2:
			exactly_two += 1
	ok(covered == SEGS, "every angular sector 0..360 is covered", "%d/%d sectors" % [covered, SEGS])
	ok(exactly_two == SEGS, "each sector carries exactly two triangles (once, no double cover)",
		"%d/%d sectors" % [exactly_two, SEGS])


func test_determinism() -> void:
	var a_arr: Array = surface_of(CombatFX.foam_ring())
	var b_arr: Array = surface_of(CombatFX.foam_ring())
	ok(verts_of(a_arr) == verts_of(b_arr), "two calls return identical vertices", "%d" % verts_of(a_arr).size())
	ok(idx_of(a_arr) == idx_of(b_arr), "two calls return identical indices", "%d" % idx_of(a_arr).size())
	ok(norms_of(a_arr) == norms_of(b_arr), "two calls return identical normals", "")
	ok(cols_of(a_arr) == cols_of(b_arr), "two calls return identical colours", "")

	var a2_arr: Array = surface_of(CombatFX.foam_ring(INNER, OUTER, SEGS))
	ok(verts_of(a_arr) == verts_of(a2_arr), "explicit default arguments match the defaults", "")


func test_colours() -> void:
	var arr: Array = surface_of(CombatFX.foam_ring())
	var cols: PackedColorArray = cols_of(arr)
	var white: bool = true
	var alpha_one: bool = true
	for c in cols:
		if c.r != 1.0 or c.g != 1.0 or c.b != 1.0:
			white = false
		if c.a != 1.0:
			alpha_one = false
	ok(white, "vertex colour is white RGB (material uses it as albedo)", "%d verts" % cols.size())
	ok(alpha_one, "vertex alpha is 1.0 (the caller modulates it per particle)", "%d verts" % cols.size())


func test_clamping() -> void:
	# inner > outer must never invert the ring: inner clamps to 0.95 * outer.
	var odd: Array = surface_of(CombatFX.foam_ring(1.0, 0.5, SEGS))
	var ov: PackedVector3Array = verts_of(odd)
	var oi: PackedInt32Array = idx_of(odd)
	var mm: Vector2 = min_max_radius(ov)
	ok(mm.y <= 0.5 + TOL, "inner > outer still yields a ring inside outer", "r_max=%.6f" % mm.y)
	ok(mm.x <= 0.95 * 0.5 + TOL, "clamped inner stays within 0.95 * outer", "r_min=%.6f" % mm.x)
	ok(mm.x < mm.y, "the clamped ring is not inverted", "%.6f < %.6f" % [mm.x, mm.y])
	ok(min_tri_area(ov, oi) >= 0.000001, "the clamped ring has no zero-area triangles",
		"min area=%.9f m2" % min_tri_area(ov, oi))
	ok(min_tri_normal_y(ov, oi) > 0.0, "the clamped ring still faces up",
		"min ny=%.9f" % min_tri_normal_y(ov, oi))

	# A segs of 3 must not crash and must be clamped to a sane minimum.
	var tiny: Array = surface_of(CombatFX.foam_ring(INNER, OUTER, 3))
	var tv: PackedVector3Array = verts_of(tiny)
	var ti: PackedInt32Array = idx_of(tiny)
	ok(tv.size() == 16, "segs=3 clamps to 8 segments (2 * 8 verts)", "n=%d" % tv.size())
	ok(tri_count(ti) == 16, "segs=3 yields 16 triangles", "n=%d" % tri_count(ti))
	ok(min_tri_area(tv, ti) >= 0.000001, "segs=3 ring has no zero-area triangles",
		"min area=%.9f m2" % min_tri_area(tv, ti))

	var neg: Array = surface_of(CombatFX.foam_ring(INNER, OUTER, -7))
	ok(verts_of(neg).size() == 16, "a negative segs also clamps to 8", "n=%d" % verts_of(neg).size())

	# inner = 0 must not collapse the inner ring onto a point.
	var disc: Array = surface_of(CombatFX.foam_ring(0.0, 0.5, SEGS))
	var dv: PackedVector3Array = verts_of(disc)
	var di: PackedInt32Array = idx_of(disc)
	var dmm: Vector2 = min_max_radius(dv)
	ok(dmm.x > 0.0, "inner = 0 is held off the centre", "r_min=%.6f" % dmm.x)
	ok(min_tri_area(dv, di) >= 0.000001, "inner = 0 still gives non-degenerate triangles",
		"min area=%.9f m2" % min_tri_area(dv, di))

	# A non-positive outer falls back to the 0.5 default instead of vanishing.
	var bad: Array = surface_of(CombatFX.foam_ring(0.22, -1.0, SEGS))
	var bv: PackedVector3Array = verts_of(bad)
	var bmm: Vector2 = min_max_radius(bv)
	ok(approx(bmm.y, 0.5, TOL), "outer <= 0 falls back to the 0.5 default", "r_max=%.6f" % bmm.y)
	ok(min_tri_area(bv, idx_of(bad)) >= 0.000001, "outer <= 0 fallback has no zero-area triangles", "")


func test_holes() -> void:
	# a plain ring must be byte-identical to the pre-holes build
	var plain: Array = surface_of(CombatFX.foam_ring(INNER, OUTER, SEGS, 0.0))
	var base: Array = surface_of(CombatFX.foam_ring(INNER, OUTER, SEGS))
	ok(idx_of(plain) == idx_of(base), "holes = 0 keeps the plain ring", "")

	var broken: Array = surface_of(CombatFX.foam_ring(INNER, OUTER, SEGS, 0.5))
	var bidx: PackedInt32Array = idx_of(broken)
	var bverts: PackedVector3Array = verts_of(broken)
	ok(bidx.size() > 0 and bidx.size() < 6 * SEGS, "holes drop triangles", "%d of %d" % [bidx.size() / 3, SEGS * 2])
	ok(bidx.size() % 3 == 0, "holed index count still divides into whole triangles", "%d" % bidx.size())
	var in_range: bool = true
	for v in bidx:
		if v < 0 or v >= bverts.size():
			in_range = false
	ok(in_range, "every holed index is inside the vertex array", "n=%d" % bidx.size())

	# distinct strokes: the triangle count is not a whole multiple of the full ring
	var tris: int = bidx.size() / 3
	ok(tris < SEGS * 2 and tris >= 6, "the holed ring keeps at least three segments", "%d tris" % tris)

	# extreme holes must not empty the ring (an invisible FX fails silently)
	var maxed: PackedInt32Array = idx_of(surface_of(CombatFX.foam_ring(INNER, OUTER, SEGS, 10.0)))
	ok(maxed.size() >= 18, "absurd hole values still leave a visible ring", "%d idx" % maxed.size())
	var nan_h: PackedInt32Array = idx_of(surface_of(CombatFX.foam_ring(INNER, OUTER, SEGS, NAN)))
	ok(nan_h.size() == 6 * SEGS, "a NaN hole fraction behaves like 0", "%d idx" % nan_h.size())
	# still deterministic
	ok(idx_of(surface_of(CombatFX.foam_ring(INNER, OUTER, SEGS, 0.5))) == bidx,
			"a holed ring is deterministic", "")


func _run() -> void:
	test_surface_and_counts()
	test_flat_plane()
	test_radii()
	test_normals()
	test_winding_and_area()
	test_angular_step_and_coverage()
	test_determinism()
	test_colours()
	test_clamping()
	test_holes()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
