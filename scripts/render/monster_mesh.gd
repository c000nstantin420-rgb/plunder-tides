extends RefCounted
## Procedural leviathan and siren meshes for Plunder Tides (wave 5, contract section C).
##
## build() is pure and deterministic: no Node, no scene tree, no autoload, no class_name,
## no print, no global RNG. Every mesh is a non-indexed triangle soup assembled from plain
## Arrays and uploaded with ArrayMesh.add_surface_from_arrays (ARRAY_VERTEX /
## ARRAY_NORMAL / ARRAY_COLOR, PackedVector3Array / PackedColorArray), so the caller never
## needs a SurfaceTool pass. Flat normals are computed per triangle here and vertex colours
## carry the whole palette (the caller's material uses vertex_color_use_as_albedo = true).
##
## Frozen contract shape:
##   body       ArrayMesh   main mass; its crest is the reported surface_h (0.5..1.6 m),
##                          its lowest vertex sits well below y = 0 so waves hide the seam
##   parts      Array       3..10 animated pieces, each
##                          {"mesh", "offset", "phase", "amp", "speed"}; a part mesh is
##                          authored in LOCAL space with its pivot at the origin, the
##                          caller places it at `offset` and bobs/rotates it there
##   radius     float       measured footprint radius (max horizontal reach of body + parts)
##   tris       int         measured from the committed meshes
##   verts      int         measured from the committed meshes
##   surface_h  float       highest vertex of the body above y = 0
##   seed_key   String      "<kind>:<seed>"
##
## Kinds: "kraken" (dark mound, 7 curling tentacles), "siren" (pale torso, two raised
## arms, dorsal fin, tail tip, long coiled tail on a half-sunk rock). Anything else is a
## kraken.

const KIND_KRAKEN := "kraken"
const KIND_SIREN := "siren"

# --- kraken palette (contract colours, exact) ---------------------------------
const C_KRAKEN_DARK := Color(0.113725, 0.168627, 0.149020)   # #1d2b26
const C_KRAKEN_LIGHT := Color(0.184314, 0.266667, 0.211765)  # #2f4436
const C_KRAKEN_TIP := Color(0.239216, 0.360784, 0.290196)    # #3d5c4a
# --- siren palette (contract colours, exact) ----------------------------------
const C_SIREN_SKIN := Color(0.784314, 0.713725, 0.643137)    # #c8b6a4
const C_SIREN_SKIN_DARK := Color(0.611765, 0.533333, 0.466667)
const C_SIREN_TAIL := Color(0.168627, 0.290196, 0.337255)    # #2b4a56
const C_SIREN_TAIL_DARK := Color(0.105882, 0.184314, 0.219608)

const MIN_PARTS := 3
const MAX_PARTS := 10
const SIDES_BODY := 16
const SIDES_LIMB := 5
const SIDES_TIP := 6
const SIDES_COIL := 5


# ----------------------------------------------------------------------- public

static func build(kind: String, seed_value: int = 1) -> Dictionary:
	var k: String = _canon_kind(kind)
	if k == KIND_SIREN:
		return _build_siren(seed_value)
	return _build_kraken(seed_value)


static func _canon_kind(kind: String) -> String:
	if kind.strip_edges().to_lower() == KIND_SIREN:
		return KIND_SIREN
	return KIND_KRAKEN


# ------------------------------------------------------------------ determinism

static func _rng(kind: String, seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_of(kind, seed_value)
	return rng


static func _seed_of(kind: String, seed_value: int) -> int:
	var h: int = 5381
	for i in kind.length():
		h = ((h * 33) ^ kind.unicode_at(i)) & 0x7FFFFFFF
	var s: int = seed_value & 0x7FFFFFFF
	h = ((h * 33) ^ s) & 0x7FFFFFFF
	h = ((h * 33) ^ ((s >> 13) | 1)) & 0x7FFFFFFF
	return maxi(h, 1)


## Evenly spread phases (one turn across the parts) with a seeded wobble small enough that
## no two parts in one build can ever share a phase: they must not pulse in lockstep.
static func _phase(i: int, n: int, rng: RandomNumberGenerator) -> float:
	var step: float = TAU / float(maxi(n, 1))
	var jitter: float = rng.randf_range(-0.22, 0.22) * step
	return fposmod(step * float(i) + jitter, TAU)


# --------------------------------------------------------------------- building

static func _build_kraken(seed_value: int) -> Dictionary:
	var rng: RandomNumberGenerator = _rng(KIND_KRAKEN, seed_value)
	var body: Array = _new_buf()

	# ---- the mound -------------------------------------------------------
	var r_m: float = 6.8 + rng.randf_range(-0.30, 0.30)
	var y_top: float = 1.04 + rng.randf_range(-0.06, 0.07)
	var y_base: float = -1.55
	var shape: Array = [0.40, 0.71, 0.90, 0.985, 1.0, 0.955, 0.83, 0.62, 0.34]
	var n_ring: int = shape.size()
	var prof: Array = []
	for j in n_ring:
		var u: float = float(j) / float(n_ring - 1)
		prof.append(Vector2(r_m * float(shape[j]), lerpf(y_base, y_top - 0.16, pow(u, 0.70))))
	var ph: float = rng.randf() * TAU
	var rings: Array = _lathe_rings(prof, SIDES_BODY, 0.070, ph)
	var cols: Array = []
	for j in n_ring:
		cols.append(C_KRAKEN_DARK.lerp(C_KRAKEN_LIGHT, pow(float(j) / float(n_ring - 1), 1.15)))
	_skin(body, rings, cols)
	var top_ring: Dictionary = rings[n_ring - 1]
	var top_pts: Array = top_ring["pts"]
	_fan(body, top_pts, Vector3(0.0, y_top, 0.0), C_KRAKEN_LIGHT, Vector3.UP)
	var low_ring: Dictionary = rings[0]
	var low_pts: Array = low_ring["pts"]
	_fan(body, low_pts, Vector3(0.0, y_base - 0.30, 0.0), C_KRAKEN_DARK, Vector3.DOWN)

	# ---- 7 flat coils hugging the waterline ------------------------------
	# angles are drawn once: the tentacle tips reuse them, so a tip always continues a coil
	var n_arm: int = 7
	var angles: Array = []
	for i in n_arm:
		angles.append(TAU * float(i) / float(n_arm) + rng.randf_range(-0.13, 0.13))
	for i in n_arm:
		var ang: float = float(angles[i])
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var base: Vector3 = dir * (r_m * (0.74 + rng.randf_range(0.0, 0.10)))
		base += Vector3(0.0, rng.randf_range(-0.26, -0.06), 0.0)
		var reach: float = 2.75 + rng.randf_range(0.0, 0.60)
		var rise: float = rng.randf_range(0.34, 0.62)
		var curl: float = rng.randf_range(0.22, 0.52) * (1.0 if i % 2 == 0 else -1.0)
		var pts: Array = []
		var rads: Array = []
		for k in 6:
			var t: float = float(k) / 5.0
			var p: Vector3 = base + dir * (reach * t) + side * (curl * sin(PI * t))
			p += Vector3.UP * (rise * sin(PI * t * 0.94) - 0.20 * t * t)
			pts.append(p)
			rads.append(lerpf(0.30, 0.055, pow(t, 0.85)))
		_sweep(body, pts, rads, SIDES_LIMB, side,
			C_KRAKEN_DARK.lerp(C_KRAKEN_LIGHT, 0.45), C_KRAKEN_LIGHT, true, true)

	# ---- 7 curling tips, animated by the caller --------------------------
	var parts: Array = []
	for i in n_arm:
		var ang: float = float(angles[i]) + PI / float(n_arm) + rng.randf_range(-0.08, 0.08)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-dir.z, 0.0, dir.x)
		var off: Vector3 = dir * (r_m * rng.randf_range(0.46, 0.66))
		off += Vector3(0.0, rng.randf_range(0.04, 0.28), 0.0)
		var h: float = rng.randf_range(1.45, 2.40)
		var drift: float = rng.randf_range(0.80, 1.55)
		var sway: float = rng.randf_range(0.28, 0.70) * (1.0 if i % 2 == 0 else -1.0)
		var segs: int = 8
		var pts: Array = []
		var rads: Array = []
		for k in segs + 1:
			var t: float = float(k) / float(segs)
			var p: Vector3 = dir * (drift * pow(t, 1.30))
			p += side * (sway * sin(PI * t * 1.15) * t)
			p += Vector3.UP * (h * t)
			pts.append(p)
			rads.append(lerpf(0.23, 0.040, pow(t, 0.78)))
		var buf: Array = _new_buf()
		_sweep(buf, pts, rads, SIDES_TIP, side, C_KRAKEN_LIGHT, C_KRAKEN_TIP, true, true)
		parts.append(_part(_mesh_of(buf), off, _phase(i, n_arm, rng),
			rng.randf_range(0.10, 0.30), rng.randf_range(0.45, 1.30)))

	return _result(KIND_KRAKEN, seed_value, body, parts)


static func _build_siren(seed_value: int) -> Dictionary:
	var rng: RandomNumberGenerator = _rng(KIND_SIREN, seed_value)
	var body: Array = _new_buf()
	var y_shift: float = rng.randf_range(-0.02, 0.02)

	# ---- half-sunk rock --------------------------------------------------
	var rock_prof: Array = [
		Vector2(1.45, -1.05 + y_shift), Vector2(1.80, -0.78 + y_shift),
		Vector2(1.95, -0.44 + y_shift), Vector2(1.86, -0.12 + y_shift),
		Vector2(1.55, 0.14 + y_shift), Vector2(1.02, 0.30 + y_shift)
	]
	var rock_rings: Array = _lathe_rings(rock_prof, 12, 0.085, rng.randf() * TAU)
	var rock_cols: Array = []
	for j in rock_rings.size():
		var u: float = float(j) / float(maxi(rock_rings.size() - 1, 1))
		rock_cols.append(C_SIREN_TAIL_DARK.lerp(C_SIREN_TAIL, 0.40 * u))
	_skin(body, rock_rings, rock_cols)
	var rock_top: Dictionary = rock_rings[rock_rings.size() - 1]
	var rock_top_pts: Array = rock_top["pts"]
	_fan(body, rock_top_pts, Vector3(0.0, 0.40 + y_shift, 0.0), C_SIREN_TAIL_DARK, Vector3.UP)
	var rock_low: Dictionary = rock_rings[0]
	var rock_low_pts: Array = rock_low["pts"]
	_fan(body, rock_low_pts, Vector3(0.0, -1.28 + y_shift, 0.0), C_SIREN_TAIL_DARK, Vector3.DOWN)

	# ---- long tail coil around the rock ----------------------------------
	var coil_r: float = 2.85 + rng.randf_range(-0.10, 0.10)
	var coil_segs: int = 15
	var a0: float = rng.randf() * TAU
	var y0: float = -0.46 + y_shift
	var y1: float = 0.24 + y_shift
	var coil_pts: Array = []
	var coil_rads: Array = []
	for k in coil_segs + 1:
		var t: float = float(k) / float(coil_segs)
		var ang: float = a0 + TAU * 1.45 * t
		var rr: float = coil_r * (0.94 + 0.06 * sin(PI * t))
		coil_pts.append(Vector3(cos(ang) * rr, lerpf(y0, y1, t), sin(ang) * rr))
		coil_rads.append(lerpf(0.34, 0.19, t))
	_sweep(body, coil_pts, coil_rads, SIDES_COIL, Vector3.UP,
		C_SIREN_TAIL_DARK, C_SIREN_TAIL, true, false)
	var end_ang: float = a0 + TAU * 1.45
	var tail_end := Vector3(cos(end_ang) * coil_r, y1, sin(end_ang) * coil_r)

	# ---- torso -----------------------------------------------------------
	var torso_prof: Array = [
		Vector2(0.30, -0.16 + y_shift), Vector2(0.38, 0.06 + y_shift),
		Vector2(0.41, 0.28 + y_shift), Vector2(0.39, 0.50 + y_shift),
		Vector2(0.34, 0.70 + y_shift), Vector2(0.29, 0.86 + y_shift),
		Vector2(0.21, 0.98 + y_shift)
	]
	var torso_rings: Array = _lathe_rings(torso_prof, 10, 0.040, rng.randf() * TAU)
	var torso_cols: Array = []
	for j in torso_rings.size():
		var u: float = float(j) / float(maxi(torso_rings.size() - 1, 1))
		torso_cols.append(C_SIREN_SKIN_DARK.lerp(C_SIREN_SKIN, 0.30 + 0.70 * u))
	_skin(body, torso_rings, torso_cols)
	var torso_top: Dictionary = torso_rings[torso_rings.size() - 1]
	var torso_pts: Array = torso_top["pts"]
	_fan(body, torso_pts, Vector3(0.0, 1.02 + y_shift, 0.0), C_SIREN_SKIN, Vector3.UP)

	# ---- head ------------------------------------------------------------
	var head_prof: Array = [
		Vector2(0.100, 0.96 + y_shift), Vector2(0.155, 1.06 + y_shift),
		Vector2(0.195, 1.19 + y_shift), Vector2(0.185, 1.30 + y_shift),
		Vector2(0.120, 1.37 + y_shift)
	]
	var head_rings: Array = _lathe_rings(head_prof, 8, 0.030, rng.randf() * TAU)
	var head_cols: Array = []
	for j in head_rings.size():
		var u: float = float(j) / float(maxi(head_rings.size() - 1, 1))
		head_cols.append(C_SIREN_SKIN_DARK.lerp(C_SIREN_SKIN, 0.20 + 0.80 * u))
	_skin(body, head_rings, head_cols)
	var head_top: Dictionary = head_rings[head_rings.size() - 1]
	var head_pts: Array = head_top["pts"]
	_fan(body, head_pts, Vector3(0.0, 1.43 + y_shift, 0.0), C_SIREN_SKIN, Vector3.UP)

	# ---- animated parts: two raised arms, a dorsal fin, the tail tip -----
	var parts: Array = []
	for sgn in [-1.0, 1.0]:
		var off := Vector3(sgn * 0.30, 0.86 + y_shift, 0.02)
		var pts: Array = []
		var rads: Array = []
		for k in 6:
			var t: float = float(k) / 5.0
			var p := Vector3(sgn * (0.34 * sin(PI * t * 0.80)), 0.70 * t, -0.06 * t)
			p += Vector3(0.0, 0.06 * sin(PI * t), 0.16 * sin(PI * t))
			pts.append(p)
			rads.append(lerpf(0.115, 0.048, pow(t, 0.80)))
		var buf: Array = _new_buf()
		_sweep(buf, pts, rads, SIDES_LIMB, Vector3.FORWARD, C_SIREN_SKIN_DARK, C_SIREN_SKIN, true, true)
		parts.append(_part(_mesh_of(buf), off, _phase(parts.size(), 4, rng),
			rng.randf_range(0.10, 0.28), rng.randf_range(0.50, 1.25)))

	# dorsal fin: a thin double-sided membrane on a swept spine
	var fin_off := Vector3(0.0, 0.58 + y_shift, -0.30)
	var fin: Array = _new_buf()
	var base_z: Array = [-0.30, -0.10, 0.10, 0.30]
	var ridge: Array = [Vector3(0.0, 0.30, -0.26), Vector3(0.0, 0.50, -0.06),
		Vector3(0.0, 0.56, 0.10), Vector3(0.0, 0.34, 0.28)]
	for face in [-0.035, 0.035]:
		var want := Vector3(signf(face), 0.0, 0.0)
		for k in 3:
			var a := Vector3(face, 0.0, float(base_z[k]))
			var b := Vector3(face, 0.0, float(base_z[k + 1]))
			var c: Vector3 = ridge[k + 1]
			var d: Vector3 = ridge[k]
			c.x = face
			d.x = face
			_quad(fin, a, b, c, d, C_SIREN_TAIL, want)
	var spine_pts: Array = []
	var spine_rads: Array = []
	for k in 5:
		var t: float = float(k) / 4.0
		spine_pts.append(Vector3(0.0, 0.56 * t, 0.28 - 0.54 * t))
		spine_rads.append(lerpf(0.050, 0.020, t))
	_sweep(fin, spine_pts, spine_rads, SIDES_LIMB, Vector3.RIGHT,
		C_SIREN_TAIL_DARK, C_SIREN_TAIL, true, true)
	parts.append(_part(_mesh_of(fin), fin_off, _phase(parts.size(), 4, rng),
		rng.randf_range(0.09, 0.24), rng.randf_range(0.60, 1.10)))

	# tail tip: the coil keeps curling out of the water
	var tip_off := tail_end + Vector3(0.0, 0.02, 0.0)
	var tip: Array = _new_buf()
	var tp_pts: Array = []
	var tp_rads: Array = []
	for k in 6:
		var t: float = float(k) / 5.0
		var dir := Vector3(cos(end_ang + 0.55 * t), 0.0, sin(end_ang + 0.55 * t))
		var p: Vector3 = dir * (1.05 * t)
		p += Vector3.UP * (0.55 * sin(PI * t * 0.90) + 0.10 * t)
		tp_pts.append(p)
		tp_rads.append(lerpf(0.19, 0.035, pow(t, 0.80)))
	_sweep(tip, tp_pts, tp_rads, SIDES_LIMB, Vector3.UP,
		C_SIREN_TAIL, C_SIREN_TAIL, false, true)
	parts.append(_part(_mesh_of(tip), tip_off, _phase(parts.size(), 4, rng),
		rng.randf_range(0.10, 0.26), rng.randf_range(0.55, 1.20)))

	return _result(KIND_SIREN, seed_value, body, parts)


static func _part(mesh: ArrayMesh, offset: Vector3, phase: float, amp: float,
		speed: float) -> Dictionary:
	return {
		"mesh": mesh,
		"offset": offset,
		"phase": phase,
		"amp": amp,
		"speed": speed
	}


static func _result(kind: String, seed_value: int, body: Array, parts: Array) -> Dictionary:
	var body_mesh: ArrayMesh = _mesh_of(body)
	var stats: Array = _stats(body_mesh)
	var v: int = int(stats[0])
	var t: int = int(stats[1])
	for p in parts:
		var d: Dictionary = p
		var ps: Array = _stats(d["mesh"])
		v += int(ps[0])
		t += int(ps[1])
	var top: float = _top_y(body_mesh)
	return {
		"body": body_mesh,
		"parts": parts,
		"radius": _footprint(body_mesh, parts),
		"tris": t,
		"verts": v,
		"surface_h": top,
		"seed_key": "%s:%d" % [kind, seed_value]
	}


# ---------------------------------------------------------------- mesh helpers

static func _new_buf() -> Array:
	return [[], [], []]


static func _push(out: Array, v: Vector3, n: Vector3, c: Color) -> void:
	(out[0] as Array).append(v)
	(out[1] as Array).append(n)
	(out[2] as Array).append(c)


static func _mix(a: Color, b: Color, t: float) -> Color:
	return Color(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1.0)


## One flat-shaded triangle. Godot derives a face normal as (c - a) x (b - a), so the
## winding is flipped whenever that points away from `want`.
static func _tri(out: Array, a: Vector3, b: Vector3, c: Vector3, col: Color,
		want: Vector3) -> void:
	var nrm: Vector3 = (c - a).cross(b - a)
	if nrm.length_squared() < 1e-12:
		return
	nrm = nrm.normalized()
	var p1: Vector3 = b
	var p2: Vector3 = c
	if nrm.dot(want) < 0.0:
		p1 = c
		p2 = b
		nrm = -nrm
	_push(out, a, nrm, col)
	_push(out, p1, nrm, col)
	_push(out, p2, nrm, col)


static func _quad(out: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color,
		want: Vector3) -> void:
	_tri(out, a, b, c, col, want)
	_tri(out, a, c, d, col, want)


static func _fan(out: Array, pts: Array, apex: Vector3, col: Color, want: Vector3) -> void:
	var n: int = pts.size()
	for s in n:
		_tri(out, apex, pts[s], pts[(s + 1) % n], col, want)


## Lathe: profile entries are Vector2(radius, y); the ripple is a seeded-looking angular
## wobble so the mass does not read as a turned vase.
static func _lathe_rings(profile: Array, sides: int, ripple: float, ph: float) -> Array:
	var rings: Array = []
	var n: int = profile.size()
	for j in n:
		var p: Vector2 = profile[j]
		var u: float = float(j) / float(maxi(n - 1, 1))
		var pts: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			var rp: float = p.x * (1.0 + ripple * sin(3.0 * a + ph + 1.3 * u)
				+ ripple * 0.6 * sin(5.0 * a - ph))
			pts.append(Vector3(cos(a) * rp, p.y, sin(a) * rp))
		rings.append({"c": Vector3(0.0, p.y, 0.0), "pts": pts, "tan": Vector3.UP})
	return rings


## Sweep a tapered tube along a polyline. `hint` must not be parallel to any tangent: it
## only picks the ring frame, so it keeps the tube from twisting.
static func _sweep(out: Array, centres: Array, radii: Array, sides: int, hint: Vector3,
		col_lo: Color, col_hi: Color, cap_start: bool, cap_end: bool) -> void:
	var n: int = centres.size()
	if n < 2:
		return
	var rings: Array = []
	var cols: Array = []
	for k in n:
		var tan: Vector3
		if k == 0:
			tan = (centres[1] as Vector3) - (centres[0] as Vector3)
		elif k == n - 1:
			tan = (centres[k] as Vector3) - (centres[k - 1] as Vector3)
		else:
			tan = (centres[k + 1] as Vector3) - (centres[k - 1] as Vector3)
		if tan.length_squared() < 1e-12:
			tan = Vector3.UP
		tan = tan.normalized()
		var n1: Vector3 = hint.cross(tan)
		if n1.length_squared() < 1e-08:
			n1 = Vector3.RIGHT.cross(tan)
			if n1.length_squared() < 1e-08:
				n1 = Vector3.FORWARD.cross(tan)
		n1 = n1.normalized()
		var n2: Vector3 = tan.cross(n1)
		if n2.length_squared() < 1e-12:
			n2 = Vector3.UP
		n2 = n2.normalized()
		var t: float = float(k) / float(n - 1)
		var r: float = float(radii[k])
		var c: Vector3 = centres[k]
		var pts: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			pts.append(c + n1 * (cos(a) * r) + n2 * (sin(a) * r))
		rings.append({"c": c, "pts": pts, "tan": tan, "t": t})
		cols.append(_mix(col_lo, col_hi, t))
	_skin(out, rings, cols)
	if cap_start:
		var r0: Dictionary = rings[0]
		var c0: Vector3 = r0["c"]
		var t0: Vector3 = r0["tan"]
		_fan(out, r0["pts"], c0 - t0 * float(radii[0]) * 0.9, col_lo, -t0)
	if cap_end:
		var r1: Dictionary = rings[n - 1]
		var c1: Vector3 = r1["c"]
		var t1: Vector3 = r1["tan"]
		_fan(out, r1["pts"], c1 + t1 * float(radii[n - 1]) * 1.8, col_hi, t1)


static func _skin(out: Array, rings: Array, cols: Array) -> void:
	var n: int = rings.size()
	for k in n - 1:
		var ra: Dictionary = rings[k]
		var rb: Dictionary = rings[k + 1]
		var pa: Array = ra["pts"]
		var pb: Array = rb["pts"]
		var ca: Vector3 = ra["c"]
		var cb: Vector3 = rb["c"]
		var axis: Vector3 = (ca + cb) * 0.5
		var m: int = mini(pa.size(), pb.size())
		var col: Color = _mix(cols[k], cols[k + 1], 0.5)
		for s in m:
			var s2: int = (s + 1) % m
			var a: Vector3 = pa[s]
			var b: Vector3 = pa[s2]
			var c: Vector3 = pb[s2]
			var d: Vector3 = pb[s]
			var mid: Vector3 = (a + b + c + d) * 0.25
			var want: Vector3 = mid - axis
			if want.length_squared() < 1e-10:
				want = a - ca
			_quad(out, a, b, c, d, col, want)


static func _mesh_of(buf: Array) -> ArrayMesh:
	var verts := PackedVector3Array(buf[0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(buf[1])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(buf[2])
	# identity index: the soup is already triangle-per-triangle, the index only makes the
	# triangle count explicit for tools that read ARRAY_INDEX instead of ARRAY_VERTEX
	var n: int = verts.size()
	var indices := PackedInt32Array()
	indices.resize(n)
	for i in n:
		indices[i] = i
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# --------------------------------------------------------------- mesh measuring

static func _verts(mesh: ArrayMesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	var arr: Array = mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	return vs


## [verts, tris] from the committed surface, never a guessed value.
static func _stats(mesh: ArrayMesh) -> Array:
	var v: int = 0
	var t: int = 0
	if mesh == null:
		return [0, 0]
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		v += vs.size()
		var idx: Variant = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			t += int((idx as PackedInt32Array).size() / 3)
		else:
			t += int(vs.size() / 3)
	return [v, t]


static func _top_y(mesh: ArrayMesh) -> float:
	var vs: PackedVector3Array = _verts(mesh)
	var y: float = 0.0
	for v in vs:
		y = maxf(y, v.y)
	return y


static func _footprint(body_mesh: ArrayMesh, parts: Array) -> float:
	var r: float = 0.0
	var vs: PackedVector3Array = _verts(body_mesh)
	for v in vs:
		r = maxf(r, sqrt(v.x * v.x + v.z * v.z))
	for p in parts:
		var d: Dictionary = p
		var off: Vector3 = d["offset"]
		var pv: PackedVector3Array = _verts(d["mesh"])
		for v in pv:
			var w: Vector3 = v + off
			r = maxf(r, sqrt(w.x * w.x + w.z * w.z))
	return r
