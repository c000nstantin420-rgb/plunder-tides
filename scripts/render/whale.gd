extends RefCounted
## Procedural baleen whale for Plunder Tides — pure mesh library.
##
## build() is pure and deterministic: no Node, no scene tree, no autoload, no
## class_name, no print, no global RNG. The whale is a non-indexed triangle soup
## uploaded with ArrayMesh.add_surface_from_arrays (ARRAY_VERTEX / ARRAY_NORMAL /
## ARRAY_COLOR), so the caller never needs a SurfaceTool pass and paints it with
## vertex colors only (material: vertex_color_use_as_albedo = true).
##
## Historical grounding / stylisation:
##   A right-whale type: 12..22 m overall, girth ~0.13 of length, huge blunt head,
##   a long lower jaw, two flippers, a wide notched fluke, a dorsal ridge of 2..4
##   humps, 5..8 tubercles on the snout and 8..12 ventral throat pleats.
##   The jaw is drawn 8..12 m long on purpose: it is the part the player sees and
##   harpoons from the boat, so it is oversized (a real skull is ~1/3 of the body).
##
## Frozen contract shape (build):
##   mesh        ArrayMesh  body + pleats + tubercles, spine along Z, head at +Z,
##                          tail stock at -Z, AABB length == length_m
##   parts       Array      animated pieces, authored in LOCAL space with the pivot
##                          at the origin: "jaw", "fluke", "flipper_l", "flipper_r";
##                          each {"name", "mesh", "offset", "phase", "amp", "speed",
##                          "hz"}; the caller places it at `offset` and swings it
##   length      float      12..22 m
##   jaw_length  float      8..12 m
##   class       String     class_size(length)
##   humps       int        2..4 dorsal humps
##   tubercles   int        5..8 snout bumps
##   pleats      int        8..12 throat grooves
##   fluke_hz    float      0.20..0.35 Hz tail-beat
##   spine       Array      per-station {"p", "r", "t", "hump", "top", "bottom"}
##   radius_max  float      widest body radius
##   bump_apex   float      highest tubercle apex (measured geometry cross-check)
##   head_top    float      bare head top at the tubercle band (same cross-check)
##   colors      Dictionary {"back", "belly", "flank", "pleat"}
##   verts/tris  int        measured from every committed mesh
##   seed        int
##
## Helpers published for the renderer and the whaling model:
##   class_size(length_m) -> String      calf / juvenile / adult / great
##   phase(t, hz)         -> float       0..TAU tail-beat phase
##   fluke_angle(t, hz)   -> float       signed fluke swing in radians

const LENGTH_MIN := 12.0
const LENGTH_MAX := 22.0
const JAW_MIN := 8.0
const JAW_MAX := 12.0
const HUMPS_MIN := 2
const HUMPS_MAX := 4
const TUBERCLES_MIN := 5
const TUBERCLES_MAX := 8
const PLEATS_MIN := 8
const PLEATS_MAX := 12
const FLUKE_HZ_MIN := 0.20
const FLUKE_HZ_MAX := 0.35
const FLUKE_HZ := 0.275
const FLUKE_AMP := 0.55
const JAW_AMP := 0.30

const STATIONS := 22
const SIDES := 40
const PLEAT_I0 := 12
const PLEAT_I1 := 20
const PLEAT_H := 0.055
const PLEAT_HALF_ANGLE := 4.0

const C_BACK := Color(0.098, 0.129, 0.157)        # #192126 slate back
const C_BACK_HI := Color(0.157, 0.196, 0.227)     # #28323a hump ridge
const C_FLANK := Color(0.322, 0.376, 0.400)       # #526067 flank
const C_BELLY := Color(0.851, 0.827, 0.769)       # #d9d3c4 pale belly
const C_BELLY_LOW := Color(0.914, 0.898, 0.855)   # #e9e5da throat
const C_PLEAT := Color(0.647, 0.612, 0.541)       # #a59c8a groove line


# ----------------------------------------------------------------------- public

static func build(seed_value: int = 1) -> Dictionary:
	var rng := _rng(seed_value)
	var length: float = rng.randf_range(LENGTH_MIN, LENGTH_MAX)
	var jaw_len: float = rng.randf_range(JAW_MIN, minf(JAW_MAX, length - 3.0))
	var fluke_hz: float = rng.randf_range(FLUKE_HZ_MIN, FLUKE_HZ_MAX)
	var humps_n: int = rng.randi_range(HUMPS_MIN, HUMPS_MAX)
	var tubercles_n: int = rng.randi_range(TUBERCLES_MIN, TUBERCLES_MAX)
	var pleats_n: int = rng.randi_range(PLEATS_MIN, PLEATS_MAX)
	var radius_max: float = length * rng.randf_range(0.125, 0.145)
	var hump_amp: float = radius_max * rng.randf_range(0.095, 0.140)
	var hump_idx: Array = _hump_indices(humps_n)
	var spine: Array = _spine(length, radius_max, hump_idx, hump_amp)

	var body_buf: Array = _new_buf()
	_body(body_buf, spine)
	_pleats(body_buf, spine, pleats_n)
	var bump_apex: float = _tubercles(body_buf, spine, tubercles_n)
	var body: ArrayMesh = _mesh_of(body_buf)

	var r_head: float = float((spine[spine.size() - 1] as Dictionary)["r"])
	var r_mid: float = radius_max
	var jaw: ArrayMesh = _jaw_mesh(jaw_len, r_head)
	var fluke: ArrayMesh = _fluke_mesh(length * rng.randf_range(0.30, 0.36),
		length * rng.randf_range(0.15, 0.19))
	var flip_l: ArrayMesh = _flipper_mesh(-1.0, length * rng.randf_range(0.19, 0.24),
		r_mid)
	var flip_r: ArrayMesh = _flipper_mesh(1.0, length * rng.randf_range(0.19, 0.24),
		r_mid)

	var parts: Array = [
		_part("jaw", jaw, Vector3(0.0, -0.55 * r_head, length * 0.5 - jaw_len),
			0.35, JAW_AMP, 0.30),
		_part("fluke", fluke, Vector3(0.0, 0.0, -length * 0.5),
			0.0, FLUKE_AMP, fluke_hz),
		_part("flipper_l", flip_l,
			Vector3(-0.88 * r_mid, -0.42 * r_mid, length * 0.10), 0.55, 0.24, 0.42),
		_part("flipper_r", flip_r,
			Vector3(0.88 * r_mid, -0.42 * r_mid, length * 0.10), 0.55, 0.24, 0.42)
	]

	var verts: int = _vert_count(body)
	var tris: int = 0
	for p in parts:
		var pm: ArrayMesh = (p as Dictionary)["mesh"]
		verts += _vert_count(pm)
		tris += _vert_count(pm) / 3
	tris += _vert_count(body) / 3

	return {
		"kind": "whale",
		"seed": seed_value,
		"mesh": body,
		"parts": parts,
		"length": length,
		"jaw_length": jaw_len,
		"class": class_size(length),
		"humps": humps_n,
		"tubercles": tubercles_n,
		"pleats": pleats_n,
		"fluke_hz": fluke_hz,
		"radius_max": radius_max,
		"spine": spine,
		"bump_apex": bump_apex,
		"head_top": _head_top(spine, bump_apex),
		"colors": {"back": C_BACK, "belly": C_BELLY, "flank": C_FLANK,
			"pleat": C_PLEAT},
		"verts": verts,
		"tris": tris,
		"aabb": body.get_aabb()
	}


## Size class for a measured whale (the whaling loop uses it for the purse).
static func class_size(length_m: float) -> String:
	if length_m < 14.0:
		return "calf"
	if length_m < 17.0:
		return "juvenile"
	if length_m < 20.0:
		return "adult"
	return "great"


## Tail-beat phase in 0..TAU. hz <= 0 uses the nominal 0.275 Hz.
static func phase(t: float, hz: float = -1.0) -> float:
	var f: float = hz if hz > 0.0 else FLUKE_HZ
	var v: float = t * f
	return (v - floor(v)) * TAU


## Signed fluke swing in radians (the fluke part's own rotation).
static func fluke_angle(t: float, hz: float = -1.0) -> float:
	return sin(phase(t, hz)) * FLUKE_AMP


# ---------------------------------------------------------------------- internals

static func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = maxi(int(seed_value) & 0x7FFFFFFF, 1)
	return rng


static func _part(name: String, mesh: ArrayMesh, offset: Vector3, ph: float,
		amp: float, hz: float) -> Dictionary:
	return {
		"name": name, "mesh": mesh, "offset": offset, "phase": ph, "amp": amp,
		"speed": TAU * hz, "hz": hz
	}


## 2..4 hump stations spread over the back (indices 10..16 of 22), never closer
## than two stations so each one stays its own local maximum on the top line.
static func _hump_indices(n: int) -> Array:
	var first: int = 10
	var last: int = 16
	var idx: Array = []
	if n <= 1:
		return [first]
	for i in n:
		var v: int = roundi(float(first) + float(i) * float(last - first)
			/ float(n - 1))
		if idx.is_empty() or int(idx[idx.size() - 1]) != v:
			idx.append(v)
	while idx.size() > n:
		idx.pop_back()
	return idx


## Radius profile along the body, t = 0 tail stock .. 1 snout. Monotone falling
## after the widest point so dorsal humps are the only bumps up there.
static func _shape(t: float) -> float:
	var pts: Array = [
		[0.00, 0.070], [0.05, 0.140], [0.22, 0.460], [0.40, 0.820],
		[0.52, 1.000], [0.62, 0.965], [0.74, 0.910], [0.86, 0.835],
		[0.94, 0.750], [1.00, 0.580]
	]
	for i in pts.size() - 1:
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		if t <= float(b[0]):
			var span: float = maxf(float(b[0]) - float(a[0]), 1e-6)
			var u: float = clampf((t - float(a[0])) / span, 0.0, 1.0)
			u = u * u * (3.0 - 2.0 * u)
			return lerpf(float(a[1]), float(b[1]), u)
	return float((pts[pts.size() - 1] as Array)[1])


static func _spine(length: float, r_max: float, hump_idx: Array,
		hump_amp: float) -> Array:
	var out: Array = []
	for k in STATIONS:
		var t: float = float(k) / float(STATIONS - 1)
		var arch: float = sin(t * PI) * 0.022 * length
		var r: float = r_max * _shape(t)
		var hump: float = 0.0
		for hi in hump_idx:
			var d: float = float(k) - float(hi)
			if absf(d) < 0.85:
				hump += hump_amp * (1.0 - (d / 0.85) * (d / 0.85))
		out.append({
			"p": Vector3(0.0, arch, -length * 0.5 + t * length),
			"r": r, "t": t, "hump": hump,
			"top": arch + r + hump, "bottom": arch - r
		})
	return out


static func _body(out: Array, spine: Array) -> void:
	var rings: Array = []
	for k in spine.size():
		var st: Dictionary = spine[k]
		var c: Vector3 = st["p"]
		var r: float = st["r"]
		var hump: float = st["hump"]
		var pts: Array = []
		var cols: Array = []
		for s in SIDES:
			var a: float = TAU * float(s) / float(SIDES)
			var sa: float = sin(a)
			var rr: float = r + maxf(0.0, sa) * sa * hump
			pts.append(c + Vector3(cos(a) * rr, sa * rr, 0.0))
			cols.append(_ring_colour(sa))
		rings.append({"pts": pts, "cols": cols, "c": c})
	_skin(out, rings)
	# blunt head and tail discs close the tube at exactly +-length/2
	_cap(out, rings[rings.size() - 1], Vector3.BACK)
	_cap(out, rings[0], Vector3.FORWARD)


static func _ring_colour(sa: float) -> Color:
	var u: float = clampf((sa + 1.0) * 0.5, 0.0, 1.0)
	if u > 0.62:
		return _mix(C_FLANK, C_BACK, smoothstep(0.62, 0.94, u))
	if u < 0.42:
		return _mix(C_BELLY_LOW, C_BELLY, smoothstep(0.10, 0.42, u))
	return _mix(C_BELLY, C_FLANK, smoothstep(0.42, 0.62, u))


static func _head_top(spine: Array, _bump_apex: float) -> float:
	# bare head top in the tubercle band: mean of the station tops there
	var a: Dictionary = spine[17]
	var b: Dictionary = spine[20]
	return (float(a["top"]) + float(b["top"])) * 0.5


static func _pleats(out: Array, spine: Array, n: int) -> void:
	var i0: int = mini(PLEAT_I0, spine.size() - 2)
	var i1: int = mini(PLEAT_I1, spine.size() - 1)
	var start_a: float = deg_to_rad(196.0)
	var span_a: float = deg_to_rad(148.0)
	var half: float = deg_to_rad(PLEAT_HALF_ANGLE)
	var col_lo: Color = _ring_colour(-1.0)
	for p in n:
		var a: float = start_a + span_a * (float(p) / float(maxi(n - 1, 1)))
		var nrm: Vector3 = Vector3(cos(a), sin(a), 0.0)
		var base: Array = []
		for k in range(i0, i1 + 1):
			var st: Dictionary = spine[k]
			var c: Vector3 = st["p"]
			var r: float = st["r"]
			var pl: Vector3 = c + Vector3(cos(a - half) * r, sin(a - half) * r, 0.0)
			var apex: Vector3 = c + Vector3(cos(a) * (r + PLEAT_H),
				sin(a) * (r + PLEAT_H), 0.0)
			var pr: Vector3 = c + Vector3(cos(a + half) * r, sin(a + half) * r, 0.0)
			base.append([pl, apex, pr])
		for k in base.size() - 1:
			var s0: Array = base[k]
			var s1: Array = base[k + 1]
			_quad4(out, s0[0], s0[1], s1[1], s1[0], col_lo, C_PLEAT, C_PLEAT,
				col_lo, nrm)
			_quad4(out, s0[1], s0[2], s1[2], s1[1], C_PLEAT, col_lo, col_lo,
				C_PLEAT, nrm)


## 5..8 low domes on the snout; returns the highest apex so the art tests can
## cross-check the bumps against the measured mesh.
static func _tubercles(out: Array, spine: Array, n: int) -> float:
	var apex_max: float = -1000.0
	for i in n:
		var u: float = float(i + 1) / float(n + 1)
		var t: float = 0.82 + 0.13 * u
		var st: Dictionary = _at_t(spine, t)
		var c: Vector3 = st["p"]
		var r: float = st["r"]
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var x: float = side * r * (0.10 + 0.20 * float(i % 3) / 3.0)
		var base_y: float = c.y + sqrt(maxf(r * r - x * x, 0.0)) \
			+ float(st.get("hump", 0.0)) - 0.02
		var br: float = 0.10 + 0.05 * r
		var h: float = 0.075 + 0.02 * r
		var ring: Array = []
		for s in 6:
			var a: float = TAU * float(s) / 6.0
			ring.append(Vector3(c.x + x + cos(a) * br, base_y,
				c.z + sin(a) * br))
		var apex := Vector3(c.x + x, base_y + h, c.z)
		var col: Color = C_BACK_HI
		for s in 6:
			_tri(out, apex, ring[s], ring[(s + 1) % 6], col, col, col,
				Vector3(0.0, 1.0, 0.0))
		apex_max = maxf(apex_max, apex.y)
	return apex_max


static func _at_t(spine: Array, t: float) -> Dictionary:
	var last: int = spine.size() - 1
	var f: float = clampf(t, 0.0, 1.0) * float(last)
	var k: int = mini(int(floor(f)), last - 1)
	var u: float = f - float(k)
	var a: Dictionary = spine[k]
	var b: Dictionary = spine[k + 1]
	var pa: Vector3 = a["p"]
	var pb: Vector3 = b["p"]
	return {
		"p": pa.lerp(pb, u),
		"r": lerpf(float(a["r"]), float(b["r"]), u),
		"t": t,
		"hump": lerpf(float(a.get("hump", 0.0)), float(b.get("hump", 0.0)), u),
		"top": lerpf(float(a.get("top", 0.0)), float(b.get("top", 0.0)), u),
		"bottom": lerpf(float(a.get("bottom", 0.0)), float(b.get("bottom", 0.0)), u)
	}


# ------------------------------------------------------------------ part meshes

## Lower jaw: a tapered tube pivoting at the hinge, running +Z to the snout.
static func _jaw_mesh(jaw_len: float, r_head: float) -> ArrayMesh:
	var out: Array = _new_buf()
	var sections: int = 7
	var sides: int = 8
	var rings: Array = []
	for k in sections:
		var u: float = float(k) / float(sections - 1)
		var z: float = jaw_len * u
		var rr: float = lerpf(0.44, 0.13, pow(u, 0.8)) * r_head
		var cy: float = -0.05 * jaw_len * sin(PI * u) + 0.10 * r_head * u
		var c := Vector3(0.0, cy, z)
		var pts: Array = []
		var cols: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			pts.append(c + Vector3(cos(a) * rr * 1.35, sin(a) * rr, 0.0))
			cols.append(_ring_colour(sin(a)))
		rings.append({"pts": pts, "cols": cols, "c": c})
	_skin(out, rings)
	_cap(out, rings[sections - 1], Vector3.FORWARD)
	return _mesh_of(out)


## Tail fluke: two swept lobes, notched at the centre, flat and horizontal.
static func _fluke_mesh(span: float, chord: float) -> ArrayMesh:
	var out: Array = _new_buf()
	var sections: int = 9
	var sides: int = 8
	var half: float = span * 0.5
	var rings: Array = []
	for k in sections:
		var x: float = -half + span * float(k) / float(sections - 1)
		var u: float = absf(x) / maxf(half, 1e-4)
		var c: float = chord * (0.30 + 0.70 * pow(u, 0.75))
		var th: float = maxf(chord * 0.055, 0.05) * (1.0 - 0.35 * u)
		var zc: float = -0.30 * c - 0.30 * absf(x)
		var centre := Vector3(x, 0.0, zc)
		var pts: Array = []
		var cols: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			var yy: float = sin(a) * th
			var zz: float = cos(a) * c * 0.5
			pts.append(centre + Vector3(0.0, yy, zz))
			cols.append(_ring_colour(sin(a)))
		rings.append({"pts": pts, "cols": cols, "c": centre})
	_skin(out, rings)
	return _mesh_of(out)


## One pectoral flipper: a flat paddle running out to +-X and slightly aft.
static func _flipper_mesh(side: float, fl: float, r_mid: float) -> ArrayMesh:
	var out: Array = _new_buf()
	var sections: int = 6
	var sides: int = 8
	var rings: Array = []
	for k in sections:
		var u: float = float(k) / float(sections - 1)
		var x: float = side * fl * u
		var z: float = -0.45 * fl * u * u
		var y: float = -0.18 * fl * u
		var chord: float = lerpf(0.34, 0.10, pow(u, 0.9)) * (r_mid * 1.1)
		var th: float = maxf(chord * 0.16, 0.035)
		var centre := Vector3(x, y, z)
		var pts: Array = []
		var cols: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			pts.append(centre + Vector3(0.0, sin(a) * th, cos(a) * chord * 0.5))
			cols.append(_ring_colour(sin(a)))
		rings.append({"pts": pts, "cols": cols, "c": centre})
	_skin(out, rings)
	_cap(out, rings[sections - 1], Vector3(side, 0.0, 0.0))
	return _mesh_of(out)


# ---------------------------------------------------------------- mesh plumbing

static func _new_buf() -> Array:
	return [[], [], []]


static func _push(out: Array, v: Vector3, n: Vector3, c: Color) -> void:
	(out[0] as Array).append(v)
	(out[1] as Array).append(n)
	(out[2] as Array).append(c)


static func _mix(a: Color, b: Color, t: float) -> Color:
	var u: float = clampf(t, 0.0, 1.0)
	return Color(a.r + (b.r - a.r) * u, a.g + (b.g - a.g) * u,
		a.b + (b.b - a.b) * u, 1.0)


## One flat-shaded, per-vertex-coloured triangle. Godot derives the face normal
## as (c - a) x (b - a); the winding flips when that points away from `want`.
static func _tri(out: Array, a: Vector3, b: Vector3, c: Vector3, ca: Color,
		cb: Color, cc: Color, want: Vector3) -> void:
	var nrm: Vector3 = (c - a).cross(b - a)
	if nrm.length_squared() < 1e-12:
		return
	nrm = nrm.normalized()
	var p1: Vector3 = b
	var p2: Vector3 = c
	var c1: Color = cb
	var c2: Color = cc
	if nrm.dot(want) < 0.0:
		p1 = c
		p2 = b
		c1 = cc
		c2 = cb
		nrm = -nrm
	_push(out, a, nrm, ca)
	_push(out, p1, nrm, c1)
	_push(out, p2, nrm, c2)


static func _quad4(out: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ca: Color, cb: Color, cc: Color, cd: Color, want: Vector3) -> void:
	_tri(out, a, b, c, ca, cb, cc, want)
	_tri(out, a, c, d, ca, cc, cd, want)


static func _skin(out: Array, rings: Array) -> void:
	for k in rings.size() - 1:
		var ra: Dictionary = rings[k]
		var rb: Dictionary = rings[k + 1]
		var pa: Array = ra["pts"]
		var pb: Array = rb["pts"]
		var ca: Array = ra["cols"]
		var cb: Array = rb["cols"]
		var axis: Vector3 = ((ra["c"] as Vector3) + (rb["c"] as Vector3)) * 0.5
		var m: int = mini(pa.size(), pb.size())
		for s in m:
			var s2: int = (s + 1) % m
			var a: Vector3 = pa[s]
			var b: Vector3 = pa[s2]
			var c: Vector3 = pb[s2]
			var d: Vector3 = pb[s]
			var mid: Vector3 = (a + b + c + d) * 0.25
			var want: Vector3 = mid - axis
			if want.length_squared() < 1e-10:
				want = a - (ra["c"] as Vector3)
			_quad4(out, a, b, c, d, ca[s], ca[s2], cb[s2], cb[s], want)


static func _cap(out: Array, ring: Dictionary, dir: Vector3) -> void:
	var pts: Array = ring["pts"]
	var cols: Array = ring["cols"]
	var c: Vector3 = ring["c"]
	for s in pts.size():
		_tri(out, c, pts[s], pts[(s + 1) % pts.size()], _mix(C_BELLY, C_FLANK, 0.5),
			cols[s], cols[(s + 1) % pts.size()], dir)


static func _mesh_of(buf: Array) -> ArrayMesh:
	var verts := PackedVector3Array(buf[0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(buf[1])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(buf[2])
	var n: int = verts.size()
	var indices := PackedInt32Array()
	indices.resize(n)
	for i in n:
		indices[i] = i
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _vert_count(mesh: ArrayMesh) -> int:
	var n: int = 0
	if mesh == null:
		return 0
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return n
