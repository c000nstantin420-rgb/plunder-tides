extends RefCounted
## Props — pure geometry for the tropical coastline (palms, rocks, bushes).
##
## Every builder returns ONE ArrayMesh with per-vertex colours, generated in local
## space (base at the origin, +Y up, -Z irrelevant because it is rotationally
## symmetric enough). terrain_chunks.gd merges those arrays straight into the chunk
## mesh, so a palm costs no node and no second material.
##
## Deterministic from the RandomNumberGenerator handed in: tests can build a
## hundred shapes headless without a viewport, and the same rng seed always gives
## the same tree.

# Palms -----------------------------------------------------------------------
const C_TRUNK_DARK := Color(0.30, 0.22, 0.13)
const C_TRUNK_LIGHT := Color(0.52, 0.40, 0.25)
const C_CROWN := Color(0.26, 0.22, 0.12)
const C_FROND_DARK := Color(0.11, 0.30, 0.11)
const C_FROND_MID := Color(0.21, 0.46, 0.16)
const C_FROND_TIP := Color(0.47, 0.64, 0.23)
# Rocks -----------------------------------------------------------------------
const C_ROCK_DARK := Color(0.23, 0.23, 0.22)
const C_ROCK_MID := Color(0.41, 0.40, 0.36)
const C_ROCK_LIGHT := Color(0.56, 0.55, 0.50)
const C_LICHEN := Color(0.34, 0.40, 0.27)
# Bushes ----------------------------------------------------------------------
const C_BUSH_DARK := Color(0.09, 0.24, 0.10)
const C_BUSH_MID := Color(0.16, 0.35, 0.13)
const C_BUSH_TIP := Color(0.31, 0.52, 0.19)

static var _mat: StandardMaterial3D


## Shared material so a stand-alone prop mesh is readable too. Chunks do not use
## it (they carry their own one-material), it only keeps a debug MeshInstance sane.
static func shared_material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 1.0
		_mat.metallic = 0.0
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return _mat


# --------------------------------------------------------------------- palm

## Trunk 4-7 segments tall (7..12 m), 6-8 fronds of 3-4 drooping quads each.
static func palm(rng: RandomNumberGenerator, xform: Transform3D = Transform3D()) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Overall height lands in 7..12 m: build at 80 % and fit the finished mesh.
	var target_h: float = rng.randf_range(7.0, 12.0)
	var h: float = target_h * 0.80
	var segs: int = rng.randi_range(4, 7)
	var sides: int = 4
	var r0: float = h * rng.randf_range(0.021, 0.029)
	var r1: float = r0 * rng.randf_range(0.45, 0.62)
	# gentle S in the trunk so it does not read as a cylinder
	var lean_dir := Vector3(cos(rng.randf() * TAU), 0.0, sin(rng.randf() * TAU))
	var bend: float = rng.randf_range(0.15, 1.1)
	var twist: float = rng.randf_range(-0.5, 0.5)

	var rings: Array = []
	for k in range(segs + 1):
		var t: float = float(k) / float(segs)
		var y: float = h * t
		var centre: Vector3 = lean_dir * (bend * t * t)
		var rad: float = lerpf(r0, r1, t)
		var ring: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides) + twist * t
			var local := Vector3(centre.x + cos(a) * rad, y, centre.z + sin(a) * rad)
			ring.append(local)
		rings.append(ring)
	# trunk sides
	for k in segs:
		var t0: float = float(k) / float(segs)
		var t1: float = float(k + 1) / float(segs)
		for s in sides:
			var s2: int = (s + 1) % sides
			var p00: Vector3 = rings[k][s]
			var p10: Vector3 = rings[k][s2]
			var p01: Vector3 = rings[k + 1][s]
			var p11: Vector3 = rings[k + 1][s2]
			var c00: Color = _bark_colour(t0, rng)
			var c10: Color = _bark_colour(t0, rng)
			var c01: Color = _bark_colour(t1, rng)
			var c11: Color = _bark_colour(t1, rng)
			var mid: Vector3 = (p00 + p11) * 0.5
			var want := Vector3(mid.x - lean_dir.x * bend * 0.25, 0.05, mid.z - lean_dir.z * bend * 0.25)
			if want.length() < 0.01:
				want = Vector3(0.0, 1.0, 0.0)
			_tri(st, xform, p00, p10, p11, c00, c10, c11, want)
			_tri(st, xform, p00, p11, p01, c00, c11, c01, want)
	# crown cap (no hole when seen from below)
	var top_local: Vector3 = rings[segs][0]
	var top_centre: Vector3 = lean_dir * bend + Vector3(0.0, h + 0.18, 0.0)
	for s in sides:
		var a1: Vector3 = rings[segs][s]
		var a2: Vector3 = rings[segs][(s + 1) % sides]
		_tri(st, xform, a1, a2, top_centre, C_TRUNK_DARK, C_TRUNK_DARK, C_CROWN, Vector3.UP)

	# fronds
	var top: Vector3 = lean_dir * bend + Vector3(0.0, h - 0.05, 0.0)
	var n: int = rng.randi_range(6, 8)
	var start_ang: float = rng.randf() * TAU
	for f in n:
		var ang: float = start_ang + TAU * float(f) / float(n) + rng.randf_range(-0.16, 0.16)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var elev: float = rng.randf_range(0.15, 1.0)
		var length: float = rng.randf_range(1.9, 3.4) * clampf(h / 9.0, 0.85, 1.15)
		var droop: float = rng.randf_range(0.45, 1.35)
		var quads: int = rng.randi_range(3, 4)
		var base_w: float = rng.randf_range(0.26, 0.40)
		var tint: Color = C_FROND_MID.lerp(C_FROND_DARK, rng.randf() * 0.6)
		var tint_tip: Color = tint.lerp(C_FROND_TIP, 0.35 + 0.4 * rng.randf())
		for q in quads:
			var t0: float = float(q) / float(quads)
			var t1: float = float(q + 1) / float(quads)
			var a0: Vector3 = top + dir * (length * t0 * cos(elev)) + Vector3.UP * (length * t0 * sin(elev) - droop * t0 * t0)
			var a1: Vector3 = top + dir * (length * t1 * cos(elev)) + Vector3.UP * (length * t1 * sin(elev) - droop * t1 * t1)
			var w0: float = base_w * (0.42 + 0.95 * sin(PI * t0)) * (1.0 - 0.55 * t0)
			var w1: float = base_w * (0.42 + 0.95 * sin(PI * t1)) * (1.0 - 0.55 * t1)
			var l0: Vector3 = a0 - side * w0
			var r0v: Vector3 = a0 + side * w0
			var l1: Vector3 = a1 - side * w1
			var r1v: Vector3 = a1 + side * w1
			var c0: Color = C_FROND_DARK.lerp(tint, 0.25 + 0.75 * t0)
			var c1: Color = tint.lerp(tint_tip, t1)
			var want := (Vector3.UP + dir * 0.35).normalized()
			_tri(st, xform, l0, r0v, r1v, c0, c0, c1, want)
			_tri(st, xform, l0, r1v, l1, c0, c1, c1, want)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	if mesh != null:
		mesh.surface_set_material(0, shared_material())
		mesh = _fit_height(mesh, target_h)
	return mesh


## Uniformly rescale about the origin so the mesh stands exactly `target` tall.
static func _fit_height(mesh: ArrayMesh, target: float) -> ArrayMesh:
	var bb: AABB = mesh.get_aabb()
	if bb.size.y <= 0.001:
		return mesh
	var s: float = target / bb.size.y
	if absf(s - 1.0) < 0.001:
		return mesh
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i] = verts[i] * s
	arrays[Mesh.ARRAY_VERTEX] = verts
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_material(0, shared_material())
	return out


static func _bark_colour(t: float, rng: RandomNumberGenerator) -> Color:
	var c: Color = C_TRUNK_DARK.lerp(C_TRUNK_LIGHT, clampf(t * 0.7 + rng.randf() * 0.35, 0.0, 1.0))
	return c


# --------------------------------------------------------------------- rock

## Two or three low-poly lumps, 1..3 m across, half buried by the caller.
static func rock(rng: RandomNumberGenerator, xform: Transform3D = Transform3D()) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = rng.randf_range(1.15, 2.45)
	var lumps: int = rng.randi_range(2, 3)
	for l in lumps:
		var off := Vector3(rng.randf_range(-0.32, 0.32) * r, 0.0, rng.randf_range(-0.32, 0.32) * r)
		var lr: float = r * rng.randf_range(0.55, 0.85)
		var lh: float = lr * rng.randf_range(0.55, 0.95)
		var tinge: float = rng.randf()
		var c_base: Color = C_ROCK_DARK.lerp(C_ROCK_MID, 0.35 + 0.5 * tinge)
		var c_top: Color = C_ROCK_MID.lerp(C_ROCK_LIGHT, 0.25 + 0.5 * rng.randf())
		if rng.randf() < 0.35:
			c_top = c_top.lerp(C_LICHEN, 0.35)
		_dome(st, xform, off, lr, lh, 6, c_base, c_top, rng)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	if mesh != null:
		mesh.surface_set_material(0, shared_material())
	return mesh


# --------------------------------------------------------------------- bush

## Three or four squashed blobs, 0.6..1.6 m tall.
static func bush(rng: RandomNumberGenerator, xform: Transform3D = Transform3D()) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = rng.randf_range(0.6, 1.6)
	var radius: float = h * rng.randf_range(0.72, 1.05)
	var blobs: int = rng.randi_range(3, 4)
	for b in blobs:
		var off := Vector3(rng.randf_range(-0.55, 0.55) * radius, 0.0, rng.randf_range(-0.55, 0.55) * radius)
		var br: float = radius * rng.randf_range(0.45, 0.68)
		var bh: float = h * rng.randf_range(0.55, 1.0)
		var c_base: Color = C_BUSH_DARK.lerp(C_BUSH_MID, 0.25 + 0.55 * rng.randf())
		var c_top: Color = C_BUSH_MID.lerp(C_BUSH_TIP, 0.25 + 0.65 * rng.randf())
		_dome(st, xform, off, br, bh, 5, c_base, c_top, rng)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	if mesh != null:
		mesh.surface_set_material(0, shared_material())
	return mesh


# ------------------------------------------------------------------ helpers

## A dome / half-blob: two rings plus an apex fan. Closed enough to read from a
## top-down camera, cheap enough to merge dozens per chunk.
static func _dome(st: SurfaceTool, xf: Transform3D, centre: Vector3, radius: float, height: float, sides: int, c_base: Color, c_top: Color, rng: RandomNumberGenerator) -> void:
	var ys := [0.0, 0.58]
	var rs := [1.0, 0.78]
	var rings: Array = []
	for ri in 2:
		var y: float = height * float(ys[ri])
		var r: float = radius * float(rs[ri])
		var ring: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides) + 0.21 * float(ri)
			var wobble: float = 0.85 + 0.3 * rng.randf()
			ring.append(centre + Vector3(cos(a) * r * wobble, y, sin(a) * r * wobble))
		rings.append(ring)
	for s in sides:
		var s2: int = (s + 1) % sides
		var p00: Vector3 = rings[0][s]
		var p10: Vector3 = rings[0][s2]
		var p01: Vector3 = rings[1][s]
		var p11: Vector3 = rings[1][s2]
		var cb: Color = c_base
		var cm: Color = c_base.lerp(c_top, 0.55)
		var want: Vector3 = ((p00 + p11) * 0.5 - centre)
		want.y = absf(want.y) + radius * 0.3
		_tri(st, xf, p00, p10, p11, cb, cb, cm, want)
		_tri(st, xf, p00, p11, p01, cb, cm, cm, want)
	var apex: Vector3 = centre + Vector3(0.0, height, 0.0)
	for s in sides:
		var a1: Vector3 = rings[1][s]
		var a2: Vector3 = rings[1][(s + 1) % sides]
		_tri(st, xf, a1, a2, apex, c_top, c_top, c_top.lerp(Color(1, 1, 1), 0.12), Vector3.UP)


## Emit one triangle, flipping the winding so Godot's face normal points along
## `want`. Godot's normal for (a, b, c) is ((c - a) x (b - a)).normalized().
static func _tri(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color, want: Vector3) -> void:
	var n: Vector3 = (c - a).cross(b - a)
	var pa: Vector3 = a
	var pb: Vector3 = b
	var pc: Vector3 = c
	var col_b: Color = cb
	var col_c: Color = cc
	if n.dot(want) < 0.0:
		pb = c
		pc = b
		col_b = cc
		col_c = cb
	st.set_color(ca)
	st.add_vertex(xf * pa)
	st.set_color(col_b)
	st.add_vertex(xf * pb)
	st.set_color(col_c)
	st.add_vertex(xf * pc)
