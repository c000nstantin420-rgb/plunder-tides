extends RefCounted
## Plunder Tides — the player's Jolly Roger pennant, as pure geometry.
##
## One ArrayMesh: a staff, a black swallow-tailed cloth with a slow wave baked into the
## vertices, and a white skull-and-crossbones built as thin decal plates that follow the
## same wave on both faces, so the flag reads from either side at 60 m — a white skull,
## two eye sockets cut out of it, crossbones crossed beneath.
##
## Local space: the staff foot sits at the origin on the deck, +Y up, the cloth flies to
## +X. The cloth spans x x0..x0+length and y 0..height, and the wave stays inside
## +-AMP on Z.
##
## Vertex colours only, no texture, no material: the caller sets a CULL_DISABLED
## material with vertex_color_use_as_albedo (the house pattern in crew_figure.gd). The
## mesh is 378 vertices, under the 400 budget, and it is deterministic for a given
## RandomNumberGenerator seed — the rng only picks the wave phase.
##
## No nodes, no autoloads, no class_name, no prints.

const BLACK := Color(0.06, 0.06, 0.07)
const WHITE := Color(0.94, 0.93, 0.88)
## The crossbones sit a shade behind the skull: it separates the device from the plate
## in the eye and lets a test tell the two apart by colour alone.
const BONE_WHITE := Color(0.72, 0.70, 0.62)
const SOCKET := Color(0.03, 0.03, 0.04)
## The eye inside each socket: at 60 m the flag's device is two bright dots in two dark
## holes, which is the part of a Jolly Roger the eye actually finds.
const PUPIL := Color(1.00, 0.97, 0.90)
const STAFF := Color(0.28, 0.20, 0.13)
const STAFF_DARK := Color(0.17, 0.12, 0.08)
const FINIAL := Color(0.80, 0.66, 0.28)

## Cloth tessellation. 10 x 4 cells is enough for a readable wave and leaves the vertex
## budget at 378: 240 cloth + 48 staff + 90 motif.
const GRID_X: int = 10
const GRID_Y: int = 4
const AMP: float = 0.05
const WAVE_CYCLES: float = 1.15
const NOTCH_DEPTH: float = 0.30
const NOTCH_HALF: float = 0.34
const NOTCH_SPAN: float = 0.30

## Where the device sits on the cloth, in (u, v): a little above centre and towards the
## hoist, which is where a flag's device belongs and where the growing wave cannot smear it.
const SKULL_C := Vector2(0.44, 0.60)
const SKULL_W: float = 0.36
const SKULL_H: float = 0.32
const EYE_DX: float = 0.062
const EYE_DY: float = 0.030
const EYE_W: float = 0.070
const EYE_H: float = 0.075
const PUPL_W: float = 0.034
const PUPL_H: float = 0.036
const NOSE_H: float = 0.030
const BONE_C := Vector2(0.44, 0.355)
const BONE_LEN: float = 0.30
const BONE_THICK: float = 0.048
const BONE_TILT: float = 0.62
## Decal layers sit 1 cm apart in Z: the plate on the cloth, sockets and bones on the
## plate, the eyes on the sockets. Anything closer fights for the depth buffer at the
## 240 m ship camera.
const DECAL_EPS: float = 0.010
const STAFF_TALL: float = 1.10


## UV coordinate of the centre of the skull, in the cloth's own (u, v) space: u runs
## 0 at the hoist to 1 at the fly, v runs 0 at the foot to 1 at the head. A test uses
## this to prove the device is actually centred where it is drawn.
func skull_uv_center() -> Vector2:
	return SKULL_C


## Build the pennant. `rng` may be null, in which case the wave phase is fixed and the
## mesh is identical on every call.
func flag_mesh(rng: RandomNumberGenerator, length: float = 1.6, height: float = 1.0) -> ArrayMesh:
	var r: RandomNumberGenerator = rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.seed = 4242
	var l: float = maxf(length, 0.2)
	var h: float = maxf(height, 0.12)
	var x0: float = clampf(h * 0.034, 0.012, 0.045) * 1.15
	var phase: float = r.randf() * TAU
	var st := _st()
	_cloth(st, x0, l, h, phase)
	_staff(st, h)
	_motif(st, x0, l, h, phase)
	return _commit(st)


# -------------------------------------------------------------------- cloth --

func _cloth(st: SurfaceTool, x0: float, l: float, h: float, phase: float) -> void:
	for iy in GRID_Y:
		var v0: float = float(iy) / float(GRID_Y)
		var v1: float = float(iy + 1) / float(GRID_Y)
		for ix in GRID_X:
			var u0: float = float(ix) / float(GRID_X)
			var u1: float = float(ix + 1) / float(GRID_X)
			_quad(st,
				_point(u0, v0, x0, l, h, phase),
				_point(u1, v0, x0, l, h, phase),
				_point(u1, v1, x0, l, h, phase),
				_point(u0, v1, x0, l, h, phase),
				BLACK,
				Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))


## Cloth point in (u, v). The fly end is pulled in by the swallowtail cut, and only over
## the outer third of the cloth, so the notch is a V in the fly edge rather than a
## squeeze of the whole flag.
func _point(u: float, v: float, x0: float, l: float, h: float, phase: float) -> Vector3:
	var cu: float = clampf(u, 0.0, 1.0)
	var cv: float = clampf(v, 0.0, 1.0)
	var cut: float = _notch(cv) * l
	var f: float = clampf((cu - (1.0 - NOTCH_SPAN)) / NOTCH_SPAN, 0.0, 1.0)
	var x: float = x0 + cu * l - f * f * cut
	return Vector3(x, cv * h, _wave(cu, cv, phase))


func _notch(v: float) -> float:
	return NOTCH_DEPTH * maxf(0.0, 1.0 - absf(v - 0.5) / NOTCH_HALF)


## Pinned at the hoist, full strength by the fly, a little stronger along the head.
func _wave(u: float, v: float, phase: float) -> float:
	var ramp: float = clampf(u * 1.8, 0.0, 1.0)
	return sin(TAU * (u * WAVE_CYCLES) - phase) * AMP * ramp * (0.45 + 0.55 * v)


# -------------------------------------------------------------------- staff --

func _staff(st: SurfaceTool, h: float) -> void:
	var r: float = clampf(h * 0.032, 0.010, 0.045)
	var top: float = h * STAFF_TALL
	var seg: int = 4
	var i: int = 0
	while i < seg:
		var a0: float = TAU * float(i) / float(seg) + PI * 0.25
		var a1: float = TAU * float(i + 1) / float(seg) + PI * 0.25
		var p0 := Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		var q0 := Vector3(p0.x, top, p0.z)
		var q1 := Vector3(p1.x, top, p1.z)
		_quad(st, p0, p1, q1, q0, STAFF,
			Vector2(0, 0), Vector2(0, 0), Vector2(0, 0), Vector2(0, 0))
		i += 1
	# Cap and finial close the top, so the staff does not read as a hollow tube.
	var centre := Vector3(0.0, top, 0.0)
	var apex := Vector3(0.0, top + h * 0.055, 0.0)
	i = 0
	while i < seg:
		var b0: float = TAU * float(i) / float(seg) + PI * 0.25
		var b1: float = TAU * float(i + 1) / float(seg) + PI * 0.25
		var c0 := Vector3(cos(b0) * r, top, sin(b0) * r)
		var c1 := Vector3(cos(b1) * r, top, sin(b1) * r)
		_tri(st, centre, c0, c1, STAFF_DARK)
		var d0 := Vector3(cos(b0) * r * 1.5, top + 0.004, sin(b0) * r * 1.5)
		var d1 := Vector3(cos(b1) * r * 1.5, top + 0.004, sin(b1) * r * 1.5)
		_tri(st, d0, d1, apex, FINIAL)
		i += 1


# -------------------------------------------------------------------- motif --

func _motif(st: SurfaceTool, x0: float, l: float, h: float, phase: float) -> void:
	var c: Vector2 = SKULL_C
	_plate(st, c + Vector2(-SKULL_W, -SKULL_H) * 0.5, c + Vector2(SKULL_W, -SKULL_H) * 0.5,
		c + Vector2(SKULL_W, SKULL_H) * 0.5, c + Vector2(-SKULL_W, SKULL_H) * 0.5,
		WHITE, x0, l, h, phase)
	# Eye sockets are cut out of the plate: the black field shows through them, and a
	# bright eye sits inside each one, which is the read that survives 60 m.
	for sx in [-1.0, 1.0]:
		var e: Vector2 = c + Vector2(float(sx) * EYE_DX, EYE_DY)
		_plate(st, e + Vector2(-EYE_W, -EYE_H) * 0.5, e + Vector2(EYE_W, -EYE_H) * 0.5,
			e + Vector2(EYE_W, EYE_H) * 0.5, e + Vector2(-EYE_W, EYE_H) * 0.5,
			SOCKET, x0, l, h, phase, 2)
		_plate(st, e + Vector2(-PUPL_W, -PUPL_H) * 0.5, e + Vector2(PUPL_W, -PUPL_H) * 0.5,
			e + Vector2(PUPL_W, PUPL_H) * 0.5, e + Vector2(-PUPL_W, PUPL_H) * 0.5,
			PUPIL, x0, l, h, phase, 3)
	# Nose: a small downward wedge between the sockets and the teeth line.
	_plate_tri(st,
		c + Vector2(0.0, -0.012),
		c + Vector2(-NOSE_H, -0.058),
		c + Vector2(NOSE_H, -0.058),
		SOCKET, x0, l, h, phase, 2)
	# Crossbones under the jaw, tilted in metres so the aspect of the cloth cannot
	# stretch them into an X of the wrong shape.
	var half: float = BONE_LEN * 0.5
	for sx in [-1.0, 1.0]:
		var ang: float = BONE_TILT * float(sx)
		var along: Vector2 = Vector2(cos(ang), sin(ang)) * half
		var across: Vector2 = Vector2(-sin(ang), cos(ang)) * (BONE_THICK * 0.5)
		var du: Vector2 = Vector2(along.x / l, along.y / h)
		var dn: Vector2 = Vector2(across.x / l, across.y / h)
		_plate(st, BONE_C + du + dn, BONE_C - du + dn, BONE_C - du - dn, BONE_C + du - dn,
			BONE_WHITE, x0, l, h, phase, 2)


## One plate on the front face and one on the back, each offset along Z by a multiple of
## DECAL_EPS so neither z-fights the cloth nor its own under-layer. CULL_DISABLED is the
## caller's material, so the back face does not have to be wound the other way.
func _plate(st: SurfaceTool, c0: Vector2, c1: Vector2, c2: Vector2, c3: Vector2, col: Color,
		x0: float, l: float, h: float, phase: float, layer: int = 1) -> void:
	var p0: Vector3 = _point(c0.x, c0.y, x0, l, h, phase)
	var p1: Vector3 = _point(c1.x, c1.y, x0, l, h, phase)
	var p2: Vector3 = _point(c2.x, c2.y, x0, l, h, phase)
	var p3: Vector3 = _point(c3.x, c3.y, x0, l, h, phase)
	var e: float = DECAL_EPS * float(maxi(layer, 1))
	var fwd: Vector3 = Vector3(0.0, 0.0, e)
	var bwd: Vector3 = Vector3(0.0, 0.0, -e)
	_quad(st, p0 + fwd, p1 + fwd, p2 + fwd, p3 + fwd, col, c0, c1, c2, c3)
	_quad(st, p3 + bwd, p2 + bwd, p1 + bwd, p0 + bwd, col, c3, c2, c1, c0)


func _plate_tri(st: SurfaceTool, c0: Vector2, c1: Vector2, c2: Vector2, col: Color,
		x0: float, l: float, h: float, phase: float, layer: int = 1) -> void:
	var p0: Vector3 = _point(c0.x, c0.y, x0, l, h, phase)
	var p1: Vector3 = _point(c1.x, c1.y, x0, l, h, phase)
	var p2: Vector3 = _point(c2.x, c2.y, x0, l, h, phase)
	var e: float = DECAL_EPS * float(maxi(layer, 1))
	var fwd: Vector3 = Vector3(0.0, 0.0, e)
	var bwd: Vector3 = Vector3(0.0, 0.0, -e)
	_tri_uv(st, p0 + fwd, p1 + fwd, p2 + fwd, col, c0, c1, c2)
	_tri_uv(st, p2 + bwd, p1 + bwd, p0 + bwd, col, c2, c1, c0)


# ---------------------------------------------------------------- primitives --

static func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _commit(st: SurfaceTool) -> ArrayMesh:
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	_tri_uv(st, a, b, c, col, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		col: Color, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	_tri_uv(st, a, b, c, col, ua, ub, uc)
	_tri_uv(st, a, c, d, col, ua, uc, ud)


static func _tri_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color,
		ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	st.set_uv(ua)
	st.set_color(col)
	st.add_vertex(a)
	st.set_uv(ub)
	st.set_color(col)
	st.add_vertex(b)
	st.set_uv(uc)
	st.set_color(col)
	st.add_vertex(c)
