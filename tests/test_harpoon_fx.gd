extends SceneTree
## Headless tests for scripts/render/harpoon_fx.gd — the visible harpoon.
##
## The module is pure (static, no RNG, no Node), so every number below is
## measured off the published data: mesh vertex buffers, state dictionaries,
## point arrays. No screenshot is needed to know whether the iron is the right
## size, whether the barb is iron, whether the arc is the analytic parabola or
## whether the line is taut while she sounds.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_harpoon_fx.gd

const FX = preload("res://scripts/render/harpoon_fx.gd")

const BOAT := Vector3(0.0, 1.0, 0.0)
const WHALE := Vector3(0.0, 0.0, 12.0)
const TOL := 0.000001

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


func near(a: float, b: float, tol: float = TOL) -> bool:
	return absf(a - b) <= tol


func vnear(a: Vector3, b: Vector3, tol: float = TOL) -> bool:
	return a.distance_to(b) <= tol


## Vertex colours round-trip through the surface as 8-bit, so 0.30 comes back
## as 76/255 = 0.2980. Compare with a half-LSB of slack, never with ==.
func col_eq(a: Color, b: Color, tol: float = 0.005) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


func mk(dist: float, t: float = 12.5) -> Dictionary:
	return FX.launch(BOAT, Vector3(BOAT.x, 0.0, BOAT.z) + Vector3(0.0, 0.0, dist), t)


# ------------------------------------------------------------------ mesh bits

func verts_of(m: ArrayMesh) -> PackedVector3Array:
	return m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func norms_of(m: ArrayMesh) -> PackedVector3Array:
	return m.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]


func cols_of(m: ArrayMesh) -> PackedColorArray:
	return m.surface_get_arrays(0)[Mesh.ARRAY_COLOR]


func idx_of(m: ArrayMesh) -> PackedInt32Array:
	return m.surface_get_arrays(0)[Mesh.ARRAY_INDEX]


func tri_area(verts: PackedVector3Array, idx: PackedInt32Array, t: int) -> float:
	var a: Vector3 = verts[idx[3 * t]]
	var b: Vector3 = verts[idx[3 * t + 1]]
	var c: Vector3 = verts[idx[3 * t + 2]]
	return 0.5 * (b - a).cross(c - a).length()


## Distinct polar angles (degrees) of the vertices at one z plane, centre
## points (radius ~ 0) excluded.
func angles_at(verts: PackedVector3Array, z: float, tol: float) -> Array:
	var seen: Array = []
	for v in verts:
		if absf(v.z - z) > tol:
			continue
		if sqrt(v.x * v.x + v.y * v.y) < 0.001:
			continue
		var a: float = fposmod(rad_to_deg(atan2(v.y, v.x)), 360.0)
		var dup: bool = false
		for s in seen:
			if absf(fposmod(a - float(s) + 180.0, 360.0) - 180.0) < 0.05:
				dup = true
				break
		if not dup:
			seen.append(a)
	return seen


func count_col(cols: PackedColorArray, c: Color) -> int:
	var n: int = 0
	for v in cols:
		if col_eq(v, c):
			n += 1
	return n


func max_abs_x(verts: PackedVector3Array, cols: PackedColorArray, c: Color) -> float:
	var m: float = 0.0
	for i in verts.size():
		if col_eq(cols[i], c):
			m = maxf(m, absf(verts[i].x))
	return m


# ----------------------------------------------------------------------- mesh

func test_mesh_shape() -> void:
	var m: ArrayMesh = FX.mesh(1)
	ok(m.get_surface_count() == 1, "one surface, one draw call", "n=%d" % m.get_surface_count())
	var arr: Array = m.surface_get_arrays(0)
	ok(arr.size() == Mesh.ARRAY_MAX, "surface fills ARRAY_MAX", "n=%d" % arr.size())
	ok(arr[Mesh.ARRAY_INDEX] != null, "indexed triangle soup", "")
	var verts: PackedVector3Array = verts_of(m)
	var idx: PackedInt32Array = idx_of(m)
	var cols: PackedColorArray = cols_of(m)
	ok(verts.size() % 3 == 0, "vertex count divides into whole triangles", "n=%d" % verts.size())
	ok(idx.size() == verts.size(), "index count matches the vertex count", "%d/%d" % [idx.size(), verts.size()])
	ok(verts.size() > 96, "the iron is built from real geometry, not a box", "n=%d" % verts.size())

	var bb: AABB = m.get_aabb()
	var length: float = FX.shaft_length(1)
	ok(bb.size.z >= 1.9 - 1e-4 and bb.size.z <= 2.4 + 1e-4,
		"overall length sits inside 1.9..2.4 m", "len=%.4f" % bb.size.z)
	ok(near(bb.size.z, length, 1e-4), "mesh length matches shaft_length(seed)",
		"%.6f vs %.6f" % [bb.size.z, length])
	ok(near(bb.position.z, 0.0, 1e-4), "the point of the head is the origin", "z0=%.6f" % bb.position.z)
	ok(near(bb.position.z + bb.size.z, length, 1e-4), "the butt is at z = length",
		"%.6f" % (bb.position.z + bb.size.z))
	ok(near(bb.size.x, 0.25, 1e-3), "two barbs give a 0.25 m span", "x=%.4f" % bb.size.x)
	ok(bb.size.y < 0.12, "the iron is flat, not a brick", "y=%.4f" % bb.size.y)

	var bad: int = 0
	for t in int(idx.size() / 3):
		if tri_area(verts, idx, t) < 1e-7:
			bad += 1
	ok(bad == 0, "no degenerate triangle in the mesh", "bad=%d" % bad)
	ok(cols.size() == verts.size(), "one vertex colour per vertex", "%d/%d" % [cols.size(), verts.size()])


func test_mesh_normals() -> void:
	var m: ArrayMesh = FX.mesh(3)
	var norms: PackedVector3Array = norms_of(m)
	var worst: float = 0.0
	var zero: int = 0
	for n in norms:
		worst = maxf(worst, absf(n.length() - 1.0))
		if n.length_squared() < 1e-9:
			zero += 1
	ok(worst < 1e-5, "every normal is unit length", "max err=%.9f" % worst)
	ok(zero == 0, "no zero-length normal", "zero=%d" % zero)


func test_mesh_sides_and_barbs() -> void:
	var m: ArrayMesh = FX.mesh(2)
	var verts: PackedVector3Array = verts_of(m)
	var cols: PackedColorArray = cols_of(m)
	var length: float = FX.shaft_length(2)

	var angles: Array = angles_at(verts, length, 1e-5)
	ok(angles.size() == 6, "the butt ring has 6 sides", "n=%d" % angles.size())
	angles.sort()
	var max_step: float = 0.0
	for i in angles.size():
		var nxt: float = float(angles[(i + 1) % angles.size()])
		var delta: float = fposmod(nxt - float(angles[i]), 360.0)
		max_step = maxf(max_step, absf(delta - 60.0))
	ok(max_step < 0.05, "six sides step 60 degrees apart", "max err=%.4f deg" % max_step)

	var reach: float = max_abs_x(verts, cols, FX.C_IRON)
	ok(near(reach, 0.125, 1e-3), "a barb reaches out 0.125 m", "reach=%.5f" % reach)

	var left: int = 0
	var right: int = 0
	var iron_tris: int = 0
	for i in verts.size():
		if not col_eq(cols[i], FX.C_IRON):
			continue
		iron_tris += 1
		if verts[i].x > 0.05:
			right += 1
		elif verts[i].x < -0.05:
			left += 1
	ok(left > 0 and right > 0, "one barb on each side of the shaft", "l=%d r=%d" % [left, right])
	ok(left == right, "the barbs are symmetric", "%d/%d" % [left, right])
	ok(iron_tris > 24, "the head plus barbs are a real iron mass", "n=%d" % iron_tris)

	# every iron vertex lives in the head, never along the shaft
	var max_z_iron: float = -1e9
	for i in verts.size():
		if col_eq(cols[i], FX.C_IRON):
			max_z_iron = maxf(max_z_iron, verts[i].z)
	ok(max_z_iron < 0.6, "the iron stops at the socket, the shaft stays wood",
		"z_max=%.4f" % max_z_iron)


func test_mesh_colours() -> void:
	var m: ArrayMesh = FX.mesh(4)
	var verts: PackedVector3Array = verts_of(m)
	var cols: PackedColorArray = cols_of(m)
	var length: float = FX.shaft_length(4)

	var wood: int = count_col(cols, FX.C_WOOD)
	var iron: int = count_col(cols, FX.C_IRON)
	var lash: int = count_col(cols, FX.C_LASH)
	ok(wood > 40, "the ash shaft is painted wood", "n=%d" % wood)
	ok(iron > 20, "the head is painted iron", "n=%d" % iron)
	ok(near(FX.C_WOOD.r, 0.42) and near(FX.C_WOOD.g, 0.30) and near(FX.C_WOOD.b, 0.18),
		"ash wood is 0.42 / 0.30 / 0.18", "%s" % str(FX.C_WOOD))
	ok(near(FX.C_IRON.r, 0.30) and near(FX.C_IRON.g, 0.30) and near(FX.C_IRON.b, 0.32),
		"iron is 0.30 / 0.30 / 0.32", "%s" % str(FX.C_IRON))

	# the butt end (z near the length) is wood, never iron
	var butt_verts: int = 0
	var butt_wood: int = 0
	var butt_iron: int = 0
	for i in verts.size():
		if verts[i].z < length - 0.02:
			continue
		butt_verts += 1
		if col_eq(cols[i], FX.C_WOOD):
			butt_wood += 1
		if col_eq(cols[i], FX.C_IRON):
			butt_iron += 1
	ok(butt_verts >= 6, "the butt ring is there", "n=%d" % butt_verts)
	ok(butt_iron == 0, "no iron at the butt", "n=%d" % butt_iron)
	ok(butt_wood == butt_verts, "the butt is ash wood", "%d/%d" % [butt_wood, butt_verts])

	# the head cone (the front 0.30 m) is iron only
	var head_verts: int = 0
	var head_iron: int = 0
	for i in verts.size():
		if verts[i].z > 0.30:
			continue
		head_verts += 1
		if col_eq(cols[i], FX.C_IRON):
			head_iron += 1
	ok(head_verts > 12, "the head point has volume", "n=%d" % head_verts)
	ok(head_iron == head_verts, "the point is iron all the way down", "%d/%d" % [head_iron, head_verts])

	# lashing sits 0.25 m from the butt and is 0.07 m wide
	var lz_lo: float = 1e9
	var lz_hi: float = -1e9
	for i in verts.size():
		if not col_eq(cols[i], FX.C_LASH):
			continue
		lz_lo = minf(lz_lo, verts[i].z)
		lz_hi = maxf(lz_hi, verts[i].z)
	ok(lash > 0, "the lashing is painted", "n=%d" % lash)
	ok(near((lz_lo + lz_hi) * 0.5, length - 0.25, 1e-4),
		"the lashing centre is 0.25 m from the butt", "%.5f vs %.5f" % [(lz_lo + lz_hi) * 0.5, length - 0.25])
	ok(near(lz_hi - lz_lo, 0.07, 1e-4), "the lashing band is 0.07 m wide", "w=%.5f" % (lz_hi - lz_lo))
	ok(lz_hi < length - 0.05, "the lashing stays clear of the butt", "z=%.4f" % lz_hi)

	var alpha: bool = true
	for c in cols:
		if absf(c.a - 1.0) > 1e-6:
			alpha = false
		if c.r < 0.0 or c.r > 1.0 or c.g < 0.0 or c.g > 1.0 or c.b < 0.0 or c.b > 1.0:
			alpha = false
	ok(alpha, "every vertex colour is a sane opaque albedo", "%d verts" % cols.size())


func test_mesh_seeds() -> void:
	var a: ArrayMesh = FX.mesh(11)
	var b: ArrayMesh = FX.mesh(11)
	ok(verts_of(a) == verts_of(b), "the same seed draws the same vertices", "%d" % verts_of(a).size())
	ok(norms_of(a) == norms_of(b), "the same seed draws the same normals", "")
	ok(cols_of(a) == cols_of(b), "the same seed draws the same colours", "")
	ok(a.get_aabb().size == b.get_aabb().size, "the same seed draws the same AABB", "")

	var lo: float = 9.0
	var hi: float = 0.0
	var distinct: Dictionary = {}
	for s in range(1, 9):
		var l: float = FX.shaft_length(s)
		lo = minf(lo, l)
		hi = maxf(hi, l)
		distinct[roundi(l * 10000.0)] = true
		ok(l >= 1.9 - 1e-6 and l <= 2.4 + 1e-6, "seed %d length inside 1.9..2.4" % s, "%.4f" % l)
	ok(distinct.size() > 1, "different seeds draw different lengths", "%d values" % distinct.size())
	ok(lo >= 1.9 - 1e-6 and hi <= 2.4 + 1e-6, "all seeds inside the length band", "%.4f..%.4f" % [lo, hi])

	var c: ArrayMesh = FX.mesh(12)
	ok(verts_of(a) != verts_of(c) or a.get_aabb().size != c.get_aabb().size,
		"a different seed draws a different iron", "")


# --------------------------------------------------------------------- flight

func test_flight_time_clamps() -> void:
	var near_shot: Dictionary = mk(5.0)
	var mid_shot: Dictionary = mk(13.0)
	var far_shot: Dictionary = mk(25.0)

	ok(near(float(near_shot["flight"]), 0.35), "5 m clamps up to 0.35 s",
		"%.6f" % near_shot["flight"])
	ok(near(float(mid_shot["flight"]), 13.0 / 26.0), "13 m is dist / 26 s",
		"%.6f" % mid_shot["flight"])
	ok(near(float(far_shot["flight"]), 0.9), "25 m clamps down to 0.9 s",
		"%.6f" % far_shot["flight"])
	ok(float(near_shot["flight"]) >= 0.35 - 1e-9 and float(far_shot["flight"]) <= 0.9 + 1e-9,
		"flight never leaves 0.35..0.9 s", "")

	ok(near(float(mk(2.0)["apex"]), 1.0), "2 m apex clamps up to 1.0 m",
		"%.6f" % mk(2.0)["apex"])
	ok(near(float(mk(10.0)["apex"]), 1.8), "10 m apex is 0.18 * dist", "%.6f" % mk(10.0)["apex"])
	ok(near(float(mk(25.0)["apex"]), 4.5), "25 m apex clamps down to 4.5 m",
		"%.6f" % mk(25.0)["apex"])
	ok(float(mk(2.0)["apex"]) >= 1.0 - 1e-9 and float(mk(25.0)["apex"]) <= 4.5 + 1e-9,
		"apex never leaves 1.0..4.5 m", "")

	ok(mk(25.0)["flight"] > mk(5.0)["flight"], "a farther shot takes longer", "")
	ok(mk(25.0)["apex"] > mk(5.0)["apex"], "a farther shot arcs higher", "")


func test_launch_geometry() -> void:
	var h: Dictionary = FX.launch(BOAT, WHALE, 12.5)
	var bow: Vector3 = h["bow"]
	var impact: Vector3 = h["impact"]
	ok(near(float(h["dist"]), 12.0), "distance is the horizontal gap", "%.4f" % h["dist"])
	ok(bow.y > BOAT.y, "the bow stands above the hull centre", "%.3f" % bow.y)
	ok(near((bow - BOAT).length(), sqrt(1.2 * 1.2 + 1.05 * 1.05), 1e-4),
		"the bow is 1.2 m ahead and 1.05 m up", "%.4f" % (bow - BOAT).length())
	var bow_flat: Vector3 = Vector3(bow.x - BOAT.x, 0.0, bow.z - BOAT.z)
	ok(bow_flat.normalized().dot(Vector3(0, 0, 1)) > 0.999, "the bow is ahead, not above", "")
	ok(impact.y > WHALE.y, "the iron sticks in above the waterline", "%.3f" % impact.y)
	ok(near(absf((impact - WHALE).dot(Vector3(0, 0, 1))), 2.10, 1e-4),
		"the embed point is 2.10 m in from the centre (skin minus 0.25)",
		"%.4f" % absf((impact - WHALE).dot(Vector3(0, 0, 1))))
	var wide: Dictionary = FX.launch(BOAT, WHALE, 12.5, {"whale_radius": 3.0})
	var wimp: Vector3 = wide["impact"]
	ok(near(absf((wimp - WHALE).dot(Vector3(0, 0, 1))), 2.75, 1e-4),
		"a supplied whale_radius puts the iron on her skin", "%.4f" % absf((wimp - WHALE).dot(Vector3(0, 0, 1))))
	ok(str(h["phase"]) == FX.PHASE_LAUNCH, "a fresh iron is in flight", str(h["phase"]))
	ok(near(float(h["age"]), 0.0), "a fresh iron starts at age 0", "")
	ok(bool(h["lashed"]) == false, "a lone iron is not lashed", "")


func test_ballistic_parabola() -> void:
	var h: Dictionary = FX.launch(Vector3(3.0, 0.8, -2.0), Vector3(9.0, 0.0, 9.0), 4.0)
	var start: Vector3 = h["bow"]
	var end: Vector3 = h["impact"]
	var t_flight: float = h["flight"]
	var apex: float = h["apex"]

	ok(vnear(FX.pos_at(h, 0.0), start, 1e-6), "age 0 is exactly the bow", "")
	ok(vnear(FX.pos_at(h, t_flight), end, 1e-6), "at flight time the iron is home", "")
	ok(vnear(FX.pos_at(h, t_flight * 4.0), end, 1e-6), "it stays home after impact", "")

	# independent projectile form: y = y0 + vy0 t - 0.5 g t^2, g = 8 apex / T^2
	var g: float = 8.0 * apex / (t_flight * t_flight)
	var vy0: float = (end.y - start.y) / t_flight + 4.0 * apex / t_flight
	var worst: float = 0.0
	for i in range(1, 10):
		var a: float = t_flight * float(i) / 10.0
		var p: Vector3 = FX.pos_at(h, a)
		var u: float = a / t_flight
		var y: float = start.y + vy0 * a - 0.5 * g * a * a
		var xz: Vector3 = start.lerp(end, u)
		worst = maxf(worst, absf(p.y - y))
		worst = maxf(worst, Vector2(p.x - xz.x, p.z - xz.z).length())
	ok(worst < 0.0001, "the path is the analytic parabola (1e-4 m)", "worst=%.9f m" % worst)

	# the arc must bulge above the chord everywhere in between
	var below: int = 0
	for i in range(1, 20):
		var u: float = float(i) / 20.0
		var chord: Vector3 = start.lerp(end, u)
		var p: Vector3 = FX.pos_at(h, t_flight * u)
		if p.y < chord.y - 1e-9:
			below += 1
	ok(below == 0, "the arc never dips below the chord", "below=%d" % below)

	# apex: highest point at mid-flight when the ends share a height
	var flat: Dictionary = FX.launch(Vector3(0.0, -0.9, 0.0), Vector3(0.0, 0.0, 14.0), 1.0)
	var best_y: float = -1e9
	var best_i: int = -1
	for i in range(0, 41):
		var a: float = float(flat["flight"]) * float(i) / 40.0
		var y: float = FX.pos_at(flat, a).y
		if y > best_y:
			best_y = y
			best_i = i
	ok(best_i == 20, "the arc peaks exactly at half flight", "i=%d" % best_i)
	var fb: Vector3 = flat["bow"]
	ok(near(best_y, fb.y + float(flat["apex"]), 1e-5),
		"the peak stands apex above the chord", "%.5f vs %.5f" % [best_y, fb.y + float(flat["apex"])])


func test_embedded() -> void:
	var h: Dictionary = mk(12.0)
	var t_flight: float = h["flight"]
	ok(FX.is_embedded(h, 0.0) == false, "not embedded at launch", "")
	ok(FX.is_embedded(h, t_flight * 0.99) == false, "not embedded one frame early", "")
	ok(FX.is_embedded(h, t_flight) == true, "embedded at the flight time", "")
	ok(FX.is_embedded(h, 99.0) == true, "embedded for good", "")

	var p: Vector3 = FX.pos_at(h, 12.0)
	ok(vnear(p, h["impact"], 1e-6), "an embedded iron sits on the flank point", "")
	ok(p.distance_to(WHALE) > 0.5, "it sits out on the flank, not at the centre",
		"%.3f" % p.distance_to(WHALE))
	ok(near(p.distance_to(WHALE), sqrt(2.10 * 2.10 + 0.15 * 0.15), 1e-4),
		"it is 2.11 m off the body centre", "%.5f" % p.distance_to(WHALE))

	var s: Dictionary = FX.state(h, t_flight)
	ok(str(s["phase"]) == FX.PHASE_EMBEDDED, "state() reports embedded", str(s["phase"]))
	ok(bool(s["embedded"]) == true, "state() flags embedded", "")
	ok(bool(s["lost"]) == false, "state() is not lost", "")
	ok(bool(s["lashed"]) == false, "state() carries the lashing flag", "")
	ok(near(float(s["age"]), t_flight), "state() carries the age", "%.5f" % s["age"])
	ok(vnear(s["pos"], p), "state() carries the position", "")

	var anchor: Vector3 = FX.line_anchor(h)
	var hdir: Vector3 = h["dir"]
	var himp: Vector3 = h["impact"]
	ok(near(anchor.distance_to(himp), FX.shaft_length(int(h["seed"])) - 0.25, 1e-5),
		"the line is made fast at the lashing, 0.25 m from the butt",
		"%.4f" % anchor.distance_to(himp))
	ok(anchor.distance_to(himp) > 1.5, "the anchor is at the butt, not the head", "")
	ok((anchor - himp).cross(hdir).length() < 1e-5, "the anchor lies on the shaft axis", "")

	# lost: she worked it out
	var lost: Dictionary = FX.with_lost(h, 2.0)
	ok(FX.phase_at(lost, 1.99) == FX.PHASE_EMBEDDED, "still embedded before the shake", "")
	ok(FX.phase_at(lost, 2.0) == FX.PHASE_LOST, "lost from the shake on", "")
	ok(FX.is_embedded(lost, 5.0) == false, "a lost iron is not embedded", "")
	ok(vnear(FX.pos_at(lost, 5.0), h["impact"], 1e-6), "a lost iron stays where it stood", "")
	ok(str(FX.state(lost, 5.0)["phase"]) == FX.PHASE_LOST, "state() reports lost", "")


func test_trail() -> void:
	var h: Dictionary = mk(12.0)
	var t_flight: float = h["flight"]
	var tr: Array[Vector3] = FX.trail(h, t_flight * 0.6)
	ok(tr.size() == 8, "a flying iron trails 8 points", "n=%d" % tr.size())
	ok(vnear(tr[0], FX.pos_at(h, t_flight * 0.6), 1e-6), "trail[0] is the iron itself", "")

	var mono: bool = true
	var last: float = 0.0
	for i in range(1, tr.size()):
		var d: float = tr[i].distance_to(tr[0])
		if d <= last:
			mono = false
		last = d
	ok(mono, "the trail runs backwards along the path", "last=%.3f m" % last)
	ok(last > 0.5, "the trail is long enough to read", "%.3f m" % last)

	var finite: bool = true
	for p in tr:
		if not p.is_finite():
			finite = false
	ok(finite, "every trail point is finite", "")

	var e: Array[Vector3] = FX.trail(h, 5.0)
	ok(e.size() == 8, "an embedded iron still trails 8 points", "n=%d" % e.size())
	var line_err: float = 0.0
	for p in e:
		var rel: Vector3 = p - (h["impact"] as Vector3)
		line_err = maxf(line_err, rel.cross(h["dir"] as Vector3).length())
	ok(line_err < 1e-5, "the embedded trail lies on the shaft line", "err=%.9f" % line_err)
	ok(near(e[7].distance_to(h["impact"]), 0.16 * 7.0, 1e-5),
		"the embedded trail steps 0.16 m per point", "%.4f" % e[7].distance_to(h["impact"]))

	var short_tr: Array[Vector3] = FX.trail(FX.with_trail_points(h, 3), 1.0)
	var long_tr: Array[Vector3] = FX.trail(FX.with_trail_points(h, 99), 1.0)
	ok(short_tr.size() == 6, "a trail count below 6 clamps to 6", "n=%d" % short_tr.size())
	ok(long_tr.size() == 10, "a trail count above 10 clamps to 10", "n=%d" % long_tr.size())

	var tr2: Array[Vector3] = FX.trail(h, t_flight * 0.6)
	ok(tr == tr2, "the trail is deterministic", "")


func test_basis() -> void:
	var h: Dictionary = mk(12.0)
	var b: Basis = FX.basis_at(h, float(h["flight"]) * 0.5)
	var f: Vector3 = FX.forward_at(h, float(h["flight"]) * 0.5)
	ok(vnear(-b.z, f, 1e-5), "the mesh -Z points down the flight path", "")
	ok(near(b.x.length(), 1.0, 1e-5) and near(b.y.length(), 1.0, 1e-5) and near(b.z.length(), 1.0, 1e-5),
		"the basis is orthonormal", "")
	ok(b.x.dot(b.y) < 1e-5, "the basis axes are perpendicular", "")
	var x: Transform3D = FX.xform_at(h, float(h["flight"]) * 0.5)
	ok(vnear(x.origin, FX.pos_at(h, float(h["flight"]) * 0.5), 1e-6), "xform_at carries the position", "")
	var be: Basis = FX.basis_at(h, 10.0)
	var hb: Vector3 = h["bow"]
	var hi: Vector3 = h["impact"]
	ok(vnear(-be.z, (hi - hb).normalized(), 1e-5),
		"an embedded iron points back along the entry line", "")


# ------------------------------------------------------------------- tow line

func test_line_shape() -> void:
	var short_boat := Vector3.ZERO
	var short_whale := Vector3(0.0, 0.0, 6.0)
	var pts: Array[Vector3] = FX.line_points(short_boat, short_whale, 0.26, 3.0)
	ok(pts.size() == 12, "the tow line is 12 points", "n=%d" % pts.size())
	ok(vnear(pts[0], short_boat, 1e-6), "the line starts exactly at the boat", "")
	ok(vnear(pts[11], short_whale, 1e-6), "the line ends exactly at the whale", "")
	ok(FX.line_points(short_boat, short_whale, 0.26, 3.0, 3).size() == 9, "9 points at the low clamp", "")
	ok(FX.line_points(short_boat, short_whale, 0.26, 3.0, 99).size() == 14, "14 points at the high clamp", "")

	# an odd count puts a sample exactly at mid-span, where the sag is deepest
	var mid_pts: Array[Vector3] = FX.line_points(short_boat, short_whale, 0.26, 3.0, 13)
	var dip: float = -mid_pts[6].y
	var depth: float = FX.line_depth(0.26, 6.0)
	ok(near(depth, 0.26 * 6.0, 1e-6), "the depth is sag * distance", "%.5f" % depth)
	ok(dip > 0.0, "the line hangs below the chord", "dip=%.3f m" % dip)
	ok(dip <= 0.35 * 6.0 + 1e-6, "the dip never exceeds 0.35 of the distance", "%.3f" % dip)
	ok(dip >= 0.15 * 6.0 - 1e-6, "the dip is at least 0.15 of the distance", "%.3f" % dip)
	ok(absf(dip - depth) <= FX.JITTER * 0.35 + 1e-6,
		"the drawn dip is the depth plus the wave", "%.5f vs %.5f" % [dip, depth])
	ok(near(FX.sag_fraction(0.26), 0.26), "a sane sag passes through", "%.3f" % FX.sag_fraction(0.26))
	ok(near(FX.sag_fraction(0.01), 0.15), "a tiny sag clamps up to 0.15", "%.3f" % FX.sag_fraction(0.01))
	ok(near(FX.sag_fraction(0.9), 0.35), "a huge sag clamps down to 0.35", "%.3f" % FX.sag_fraction(0.9))
	ok(near(FX.sag_fraction(0.0), 0.0), "zero sag is taut", "%.3f" % FX.sag_fraction(0.0))

	# a long line gets the fractional dip capped so it does not dive into the deep
	var far_pts: Array[Vector3] = FX.line_points(Vector3.ZERO, Vector3(0, 0, 25), 0.26, 1.0, 13)
	var fdip: float = -far_pts[6].y
	ok(near(FX.line_depth(0.26, 25.0), FX.SAG_DEPTH_MAX, 1e-6),
		"a 25 m line is capped at the depth limit", "%.3f" % FX.line_depth(0.26, 25.0))
	ok(absf(fdip - FX.SAG_DEPTH_MAX) <= FX.JITTER * 0.35 + 1e-6,
		"the long line dips the capped depth", "%.4f" % fdip)

	# wave jitter is horizontal, bounded, and pinned at the ends
	var worst_j: float = 0.0
	for i in pts.size():
		var u: float = float(i) / float(pts.size() - 1)
		var chord: Vector3 = short_boat.lerp(short_whale, u)
		worst_j = maxf(worst_j, Vector2(pts[i].x - chord.x, pts[i].z - chord.z).length())
	ok(worst_j <= 0.06 + 1e-6, "the jitter stays within 0.06 m", "max=%.5f" % worst_j)
	ok(worst_j > 0.005, "the line really does flutter", "max=%.5f" % worst_j)
	ok(near(pts[0].x, 0.0) and near(pts[0].z, 0.0) and near(pts[11].x, 0.0) and near(pts[11].z, 6.0),
		"the ends are not jittered off the boat or the whale", "")


func test_line_jitter_determinism() -> void:
	var a: Array[Vector3] = FX.line_points(BOAT, WHALE, 0.26, 7.0)
	var b: Array[Vector3] = FX.line_points(BOAT, WHALE, 0.26, 7.0)
	ok(a == b, "the same time gives the same line", "")
	var c: Array[Vector3] = FX.line_points(BOAT, WHALE, 0.26, 7.4)
	var moved: int = 0
	for i in a.size():
		if a[i].distance_to(c[i]) > 1e-6:
			moved += 1
	ok(moved > 3, "a different time moves the wave", "moved=%d" % moved)

	var finite: bool = true
	for p in a:
		if not p.is_finite():
			finite = false
	ok(finite, "every line point is finite", "")


func test_line_ribbon() -> void:
	var pts: Array[Vector3] = FX.line_points(BOAT, WHALE, 0.26, 5.0)
	var rib: PackedVector3Array = FX.rope_ribbon_points(BOAT, WHALE, 0.26, 5.0)
	ok(rib.size() > 0 and rib.size() % 3 == 0, "the ribbon is whole triangles",
		"n=%d" % rib.size())
	ok(rib.size() == (pts.size() - 1) * 24, "a cross of two double-sided bands per segment",
		"%d for %d segments" % [rib.size(), pts.size() - 1])

	var worst: float = 0.0
	for v in rib:
		worst = maxf(worst, _poly_dist(v, pts))
	ok(worst <= FX.ROPE_WIDTH * 0.5 + 0.02,
		"every ribbon vertex hugs the rope", "max=%.4f m" % worst)
	ok(worst > 0.001, "the ribbon has real width", "max=%.4f m" % worst)

	var m: ArrayMesh = FX.rope_ribbon(BOAT, WHALE, 0.26, 5.0)
	ok(m.get_surface_count() == 1, "the rope mesh is one surface", "")
	ok(verts_of(m).size() == rib.size(), "the rope mesh keeps every ribbon vertex",
		"%d/%d" % [verts_of(m).size(), rib.size()])
	ok(m.get_aabb().size.y > 0.0, "the rope mesh has height", "")

	var m2: ArrayMesh = FX.rope_ribbon(BOAT, WHALE, 0.26, 5.0)
	ok(verts_of(m) == verts_of(m2), "the rope mesh is deterministic", "")
	ok(cols_of(m)[0].is_equal_approx(FX.C_ROPE) or col_eq(cols_of(m)[0], FX.C_ROPE),
		"the rope is painted hemp", "%s" % str(cols_of(m)[0]))

	# taut: the whole ribbon lies within half a rope width of the chord
	var taut_line: Array[Vector3] = FX.line_points(BOAT, WHALE, 0.0, 5.0)
	var taut: PackedVector3Array = FX.rope_ribbon_points(BOAT, WHALE, 0.0, 5.0)
	var flat_worst: float = 0.0
	for v in taut:
		flat_worst = maxf(flat_worst, _poly_dist(v, taut_line))
	ok(flat_worst <= FX.ROPE_WIDTH * 0.5 + 1e-4, "a taut rope is a straight ribbon",
		"max=%.5f m" % flat_worst)
	ok(near(float(FX.sag_for("sound")), 0.0), "rope_for(sound) is straight", "")


## Distance from a point to the closest segment of a polyline.
func _poly_dist(p: Vector3, pts: Array[Vector3]) -> float:
	var best: float = 1e20
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var ab: Vector3 = b - a
		var t: float = 0.0
		if ab.length_squared() > 1e-9:
			t = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


func test_line_taut() -> void:
	var pts: Array[Vector3] = FX.line_points(BOAT, WHALE, 0.0, 3.0)
	var worst: float = 0.0
	for i in pts.size():
		var u: float = float(i) / float(pts.size() - 1)
		worst = maxf(worst, pts[i].distance_to(BOAT.lerp(WHALE, u)))
	ok(worst < 1e-6, "zero sag puts every point on the chord", "worst=%.9f m" % worst)
	ok(near(FX.line_depth(0.0, 12.0), 0.0, 1e-9), "zero sag is zero depth", "")

	# taut is time-invariant: no wave at all while she is sounding
	var later: Array[Vector3] = FX.line_points(BOAT, WHALE, 0.0, 42.0)
	var drift: float = 0.0
	for i in pts.size():
		drift = maxf(drift, pts[i].distance_to(later[i]))
	ok(drift < 1e-9, "a taut line does not flutter", "drift=%.9f" % drift)

	ok(near(FX.sag_for("sound"), 0.0), "sound -> taut", "")
	ok(near(FX.sag_for("dive"), 0.0), "dive -> taut", "")
	ok(near(FX.sag_for("harpooned"), FX.SAG_DEFAULT), "harpooned -> slack",
		"%.3f" % FX.sag_for("harpooned"))
	ok(near(FX.sag_for("surface"), FX.SAG_DEFAULT), "surface -> slack", "")

	var via_for: Array[Vector3] = FX.line_for(BOAT, WHALE, "sound", 3.0)
	ok(via_for == pts, "line_for(sound) is the taut line", "")
	var slack_for: Array[Vector3] = FX.line_for(BOAT, WHALE, "harpooned", 3.0)
	ok(slack_for != pts, "line_for(harpooned) sags", "")


# --------------------------------------------------------------------- water

func test_splash() -> void:
	var sp: Dictionary = FX.splash(Vector3(1.0, 0.0, 2.0), 5.0)
	var drops: Array = sp["droplets"]
	ok(int(sp["count"]) >= 8 and int(sp["count"]) <= 14, "8..14 droplets", "n=%d" % sp["count"])
	ok(int(sp["count"]) == drops.size(), "count matches the droplet list", "%d/%d" % [sp["count"], drops.size()])

	var life_max: float = 0.0
	var bad_life: int = 0
	var off: int = 0
	var no_up: int = 0
	for d in drops:
		var dd: Dictionary = d
		var life: float = dd["life"]
		life_max = maxf(life_max, life)
		if life < 0.5 - 1e-9 or life > 1.0 + 1e-9:
			bad_life += 1
		if (dd["start"] as Vector3).distance_to(Vector3(1.0, 0.0, 2.0)) > 0.45:
			off += 1
		if (dd["vel"] as Vector3).y < 0.1:
			no_up += 1
	ok(bad_life == 0, "every droplet lives 0.5..1.0 s", "bad=%d" % bad_life)
	ok(near(float(sp["life"]), life_max), "the event life is the longest droplet", "%.4f" % sp["life"])
	ok(off == 0, "the droplets leave from the impact point", "off=%d" % off)
	ok(no_up == 0, "every droplet is thrown upwards", "no_up=%d" % no_up)

	var d0: Dictionary = drops[0]
	var start: Vector3 = d0["start"]
	var vel: Vector3 = d0["vel"]
	ok(vnear(FX.droplet_pos(d0, 0.0), start, 1e-6), "age 0 is the drop's start", "")
	var a: float = float(d0["life"]) * 0.3
	var p: Vector3 = FX.droplet_pos(d0, a)
	var want: Vector3 = start + vel * a
	want.y -= 0.5 * 9.81 * a * a
	ok(vnear(p, want, 1e-6), "the droplet flies the analytic parabola", "")
	ok(FX.droplet_pos(d0, 50.0).y >= start.y - 1e-6, "a landed droplet stays on the water", "")
	var ring: Dictionary = sp["ring"]
	ok(float(ring["radius1"]) >= 0.55 - 1e-9 and float(ring["radius1"]) <= 1.35 + 1e-9,
		"the foam ring expands 0.55..1.35 m", "r=%.3f" % ring["radius1"])
	ok(near(float(ring["radius0"]), 0.06, 1e-9), "the ring starts small", "")

	var sp2: Dictionary = FX.splash(Vector3(1.0, 0.0, 2.0), 5.0)
	ok(int(sp2["count"]) == int(sp["count"]), "the same moment re-draws the same count", "")
	ok((sp2["droplets"][0] as Dictionary)["vel"] == d0["vel"], "the same moment re-draws the same drops", "")


func test_blood() -> void:
	var mid_blood: Dictionary = FX.blood_in_water(Vector3.ZERO, 16.0, 2.0)
	var cloud: Dictionary = mid_blood["cloud"]
	var r: float = cloud["radius"]
	ok(r >= 1.2 - 1e-9 and r <= 2.6 + 1e-9, "the cloud radius sits in 1.2..2.6 m", "r=%.3f" % r)
	ok(near(r, 16.0 * 0.12, 1e-6), "the cloud scales with the whale", "%.4f" % r)
	ok(near(float(FX.blood_in_water(Vector3.ZERO, 1.0, 2.0)["cloud"]["radius"]), 1.2, 1e-6),
		"a calf clamps to 1.2 m", "")
	ok(near(float(FX.blood_in_water(Vector3.ZERO, 99.0, 2.0)["cloud"]["radius"]), 2.6, 1e-6),
		"a great whale clamps to 2.6 m", "")
	ok(float(FX.blood_in_water(Vector3.ZERO, 20.0, 2.0)["cloud"]["radius"]) > r,
		"a bigger whale bleeds wider", "")

	var n: int = int(mid_blood["count"])
	ok(n >= 12 and n <= 22, "12..22 blood droplets", "n=%d" % n)
	ok(n == (mid_blood["droplets"] as Array).size(), "count matches the droplet list", "")
	var cpos: Vector3 = cloud["pos"]
	ok(near(cpos.y, -0.25, 1e-6), "the cloud sinks below the surface", "")

	var colours: Array = [mid_blood["colour"], cloud["colour"]]
	for d in (mid_blood["droplets"] as Array):
		colours.append((d as Dictionary)["colour"])
	var in_band: bool = true
	var worst_lo: float = 1.0
	var worst_hi: float = 0.0
	for cv in colours:
		var c: Color = cv
		for ch in [c.r, c.g, c.b]:
			if ch < 0.03 - 1e-9 or ch > 0.62 + 1e-9:
				in_band = false
			worst_lo = minf(worst_lo, ch)
			worst_hi = maxf(worst_hi, ch)
	ok(in_band, "every blood channel is clamped 0.03..0.62", "%.4f..%.4f" % [worst_lo, worst_hi])

	# a sweep over sizes and times must stay in band too
	var sweep_ok: bool = true
	for size in [8.0, 12.0, 18.0, 22.0, 26.0]:
		for t in [0.0, 1.7, 4.2, 9.9]:
			var b: Dictionary = FX.blood_in_water(Vector3.ZERO, size, t)
			var cs: Array = [b["colour"]]
			for d in (b["droplets"] as Array):
				cs.append((d as Dictionary)["colour"])
			for c in cs:
				if c.r < 0.03 - 1e-9 or c.r > 0.62 + 1e-9:
					sweep_ok = false
				if c.g < 0.03 - 1e-9 or c.g > 0.62 + 1e-9:
					sweep_ok = false
				if c.b < 0.03 - 1e-9 or c.b > 0.62 + 1e-9:
					sweep_ok = false
	ok(sweep_ok, "the blood colour band holds for every size and time", "")

	var b2: Dictionary = FX.blood_in_water(Vector3.ZERO, 16.0, 2.0)
	ok(int(b2["count"]) == n, "blood is deterministic", "")
	ok((b2["cloud"] as Dictionary)["radius"] == r, "the cloud radius is deterministic", "")
	ok(vnear(FX.droplet_pos((b2["droplets"][0] as Dictionary), 0.2),
		FX.droplet_pos((mid_blood["droplets"][0] as Dictionary), 0.2)), "droplets are deterministic", "")


# --------------------------------------------------------------------- states

func test_states_and_lashing() -> void:
	ok(FX.lashed_flag(3) == true, "the 3rd iron is lashed to the boat", "")
	ok(FX.lashed_flag(6) == true, "the 6th too", "")
	ok(FX.lashed_flag(1) == false, "the 1st is not", "")
	ok(FX.lashed_flag(2) == false, "the 2nd is not", "")
	ok(FX.lashed_flag(0) == false, "index 0 is not", "")
	ok(FX.lashed_flag(-5) == false, "a negative index is not", "")

	var third: Dictionary = FX.spawn(BOAT, WHALE, 12.5, 3)
	ok(bool(third["lashed"]) == true, "spawn(index 3) comes lashed", "")
	ok(bool(FX.state(third, 0.0)["lashed"]) == true, "state() reports the lashing", "")
	var override: Dictionary = FX.with_lash(third, false)
	ok(bool(override["lashed"]) == false, "with_lash() clears the flag", "")
	ok(bool(third["lashed"]) == true, "with_lash() does not mutate its input", "")

	var phases: Dictionary = {}
	for age in [0.0, 0.2, 0.46, 0.5, 5.0]:
		phases[FX.phase_at(third, age)] = true
	var valid: bool = true
	for p in phases.keys():
		if not FX.PHASES.has(p):
			valid = false
	ok(valid, "phase is always launch / embedded / lost", "%s" % str(phases.keys()))
	ok(FX.phase_at(third, -3.0) == FX.PHASE_LAUNCH, "a negative age is still launch", "")
	ok(FX.phase_at(third, 1e6) == FX.PHASE_EMBEDDED, "a huge age is embedded", "")

	var s: Dictionary = FX.state(third, 0.1)
	var keys_ok: bool = true
	for k in ["phase", "age", "lashed", "embedded", "pos", "flight", "apex", "dist"]:
		if not s.has(k):
			keys_ok = false
	ok(keys_ok, "state() carries every published key", "%d keys" % s.size())

	var flat: Dictionary = FX.launch(Vector3.ZERO, Vector3.ZERO, 1.0)
	ok(near(float(flat["dist"]), 10.0), "coincident points fall back to 10 m", "%.3f" % flat["dist"])
	ok(vnear(FX.pos_at(flat, 0.0), flat["bow"]), "the fallback iron still launches from the bow", "")


# --------------------------------------------------------------- NaN safety

func test_nan_safety() -> void:
	var h: Dictionary = FX.launch(Vector3(NAN, NAN, NAN), Vector3(INF, 0.0, NAN), NAN)
	var finite: bool = true
	for k in ["dist", "flight", "apex", "born"]:
		if not is_finite(float(h[k])):
			finite = false
	ok(finite, "launch() with NaN/INF inputs is finite", "")
	ok(h["bow"].is_finite(), "the bow is finite", "")
	ok(h["impact"].is_finite(), "the impact point is finite", "")

	ok(vnear(FX.pos_at(h, NAN), FX.pos_at(h, 0.0)), "a NaN age reads as 0", "")
	var tr: Array[Vector3] = FX.trail(h, NAN)
	var tr_ok: bool = true
	for p in tr:
		if not p.is_finite():
			tr_ok = false
	ok(tr_ok, "the trail survives a NaN age", "")

	var rope: Array[Vector3] = FX.line_points(Vector3(NAN, 0, 0), Vector3(0, 0, NAN), NAN, NAN)
	var rope_ok: bool = true
	for p in rope:
		if not p.is_finite():
			rope_ok = false
	ok(rope_ok, "line_points() survives NaN", "%d pts" % rope.size())
	ok(rope.size() == 12, "and still returns 12 points", "")

	var taut_nan: Array[Vector3] = FX.line_points(BOAT, WHALE, NAN, 3.0)
	var nan_worst: float = 0.0
	for i in taut_nan.size():
		nan_worst = maxf(nan_worst, taut_nan[i].distance_to(
			BOAT.lerp(WHALE, float(i) / float(taut_nan.size() - 1))))
	ok(nan_worst < 1e-9, "a NaN sag is the taut line", "worst=%.9f" % nan_worst)

	var sp: Dictionary = FX.splash(Vector3(NAN, 0, NAN), NAN)
	var sp_ok: bool = true
	for d in (sp["droplets"] as Array):
		if not (d["start"] as Vector3).is_finite() or not (d["vel"] as Vector3).is_finite():
			sp_ok = false
	ok(sp_ok, "splash() with NaN is finite", "")
	ok(int(sp["count"]) >= 8 and int(sp["count"]) <= 14, "and still 8..14 droplets", "%d" % sp["count"])

	var blood: Dictionary = FX.blood_in_water(Vector3(NAN, 0, 0), NAN, NAN)
	var br: float = (blood["cloud"] as Dictionary)["radius"]
	ok(is_finite(br) and br >= 1.2 - 1e-9 and br <= 2.6 + 1e-9, "blood with NaN clamps sane",
		"r=%.3f" % br)

	var m: ArrayMesh = FX.mesh(-12345)
	var bb: AABB = m.get_aabb()
	ok(bb.size.z >= 1.9 - 1e-4 and bb.size.z <= 2.4 + 1e-4, "a negative seed still draws a legal iron",
		"%.4f" % bb.size.z)
	ok(bb.size.is_finite() and bb.position.is_finite(), "the AABB is finite", "")
	var huge: ArrayMesh = FX.mesh(0x7FFFFFFF)
	ok(huge.get_aabb().size.z > 1.9 and huge.get_aabb().size.z < 2.4,
		"a huge seed still draws a legal iron", "%.4f" % huge.get_aabb().size.z)

	var st: Dictionary = FX.state(h, NAN)
	ok(is_finite(float(st["age"])), "state() with NaN is finite", "")
	ok(str(st["phase"]) == FX.PHASE_LAUNCH, "state() with NaN is launch", "")


func _run() -> void:
	test_mesh_shape()
	test_mesh_normals()
	test_mesh_sides_and_barbs()
	test_mesh_colours()
	test_mesh_seeds()
	test_flight_time_clamps()
	test_launch_geometry()
	test_ballistic_parabola()
	test_embedded()
	test_trail()
	test_basis()
	test_line_shape()
	test_line_jitter_determinism()
	test_line_ribbon()
	test_line_taut()
	test_splash()
	test_blood()
	test_states_and_lashing()
	test_nan_safety()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
