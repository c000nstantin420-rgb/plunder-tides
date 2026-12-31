extends RefCounted
## Buildings — pure procedural mesh builders for harbour-town architecture.
##
## Every builder returns ONE ArrayMesh coloured purely with per-vertex colours (no
## material, no texture), so port_town.gd can merge as many as it likes into a single
## surface and a single draw call. Geometry is generated in LOCAL space: origin at the
## footprint centre, +Y up, +Z is the front (door side).
##
## Each builder has an *_into(st, xf, ...) twin that writes straight into a SurfaceTool
## under an arbitrary Transform3D — that is what the town merge uses, so a building costs
## no intermediate mesh allocation.
##
## Deterministic from the RandomNumberGenerator handed in: same rng state -> same
## building, but roof colours vary from call to call as the rng advances.

# -------------------------------------------------------------------------- palette

const C_STONE := Color(0.46, 0.45, 0.42)
const C_STONE_DARK := Color(0.27, 0.26, 0.24)
const C_STONE_MID := Color(0.37, 0.36, 0.33)
const C_STONE_LIGHT := Color(0.60, 0.58, 0.53)
const C_WOOD_DARK := Color(0.22, 0.15, 0.10)
const C_WOOD := Color(0.36, 0.25, 0.15)
const C_WOOD_LIGHT := Color(0.50, 0.37, 0.22)
const C_DOOR := Color(0.19, 0.12, 0.08)
const C_GLASS := Color(1.00, 0.84, 0.46)
const C_GLASS_DIM := Color(0.24, 0.28, 0.30)
const C_CANVAS_A := Color(0.72, 0.28, 0.22)
const C_CANVAS_B := Color(0.84, 0.78, 0.62)
const C_CANVAS_C := Color(0.30, 0.42, 0.50)
const C_THATCH := Color(0.44, 0.36, 0.18)
const C_THATCH_LIGHT := Color(0.57, 0.48, 0.24)
const C_FROND := Color(0.24, 0.36, 0.14)
const C_FROND_TIP := Color(0.40, 0.52, 0.20)
const C_IRON := Color(0.24, 0.23, 0.22)
const C_ROPE := Color(0.55, 0.48, 0.32)
const C_LAMP := Color(1.00, 0.72, 0.28)

const WALL_COLS := [
	Color(0.68, 0.62, 0.50),  # lime plaster
	Color(0.59, 0.52, 0.41),  # weathered render
	Color(0.50, 0.41, 0.32),  # timber frame
	Color(0.45, 0.38, 0.31),  # tarred board
	Color(0.74, 0.69, 0.58),  # whitewash
	Color(0.61, 0.46, 0.34),  # adobe
]

## Roofs are deliberately a stop brighter than walls: at the game's top-down camera a dark
## roof reads as a grey slab, and the whole point is a visible roofline.
const ROOF_COLS := [
	Color(0.60, 0.27, 0.18),  # terracotta
	Color(0.42, 0.21, 0.16),  # dark tile
	Color(0.68, 0.50, 0.27),  # thatch
	Color(0.35, 0.34, 0.35),  # slate
	Color(0.52, 0.39, 0.24),  # weathered wood
	Color(0.28, 0.29, 0.31),  # tar paper
]

# ---------------------------------------------------------------- measurable art rules
## How far a street ribbon floats above the local terrain. Below 0.12 m it merges into the
## ground at the game's 240 m camera; above 0.25 m the kerb reads as a floating slab. Both
## ends are asserted from the merged town mesh, so this is a measured value, not a taste.
const ROAD_LIFT := 0.22
const ROAD_LIFT_MIN := 0.12
const ROAD_LIFT_MAX := 0.25
## The street used to be this colour — the same value as the quay flagstones, at terrain
## level, which is why it vanished. The built ribbon is exactly 20 % darker.
const ROAD_REF_COL := Color(0.47, 0.42, 0.34)
const ROAD_COL_A := Color(0.376, 0.336, 0.272)
const ROAD_COL_B := Color(0.336, 0.304, 0.248)

## Quay cap: a course that stands proud of the deck. Its top is a lit band, its outer face
## is a vertical plane, so the harbour edge throws a line at 240 m instead of dissolving
## into the water. Measured by the test from the quay mesh (cap top above deck, face tall).
const QUAY_CAP_H := 0.34
const QUAY_CAP_W := 1.05
const QUAY_CAP_COL := Color(0.66, 0.63, 0.55)
const QUAY_CAP_FACE := Color(0.52, 0.50, 0.44)

## House roof pitch classes, as the fraction of (h - footing) that the walls take before
## the roof starts: a bigger fraction is a shallower roof. Three classes at the same height
## give a street three visibly different pitches.
const PITCH_CLASSES := [0.74, 0.60, 0.46]
const FOOTING := 0.45


# ---------------------------------------------------------------------- low level

static func _st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _commit(st: SurfaceTool) -> ArrayMesh:
	st.generate_normals()
	return st.commit()


static func _pick(list: Array, rng: RandomNumberGenerator):
	return list[rng.randi_range(0, list.size() - 1)]


## Roof colour for one building: one of six palettes, darkened a little per call, so a
## street of houses never repeats. Exposed because the test counts the variance.
static func roof_colour(rng: RandomNumberGenerator) -> Color:
	return roof_colour_at(rng.randi_range(0, ROOF_COLS.size() - 1), rng)


## Roof colour for a chosen palette index. A town walks the palette itself (so it can
## report which palette every house used) while still getting the per-call jitter.
static func roof_colour_at(idx: int, rng: RandomNumberGenerator) -> Color:
	var c: Color = ROOF_COLS[posmod(idx, ROOF_COLS.size())]
	return c.lerp(Color(0.08, 0.07, 0.06), rng.randf() * 0.14)


## Fraction of (h - footing) taken by the walls: the knob that sets the roof pitch at a
## fixed building height. A hip roof is a little shallower than the middle class.
static func wall_fraction(style: int, pitch_i: int, storeys: int) -> float:
	var s: int = absi(style) % 3
	var f: float = 0.62
	if s == 1:
		f = 0.66
	elif pitch_i >= 0:
		f = float(PITCH_CLASSES[clampi(pitch_i, 0, PITCH_CLASSES.size() - 1)])
	# a two-storey house puts more wall under the same roof, which flattens it slightly
	return clampf(f + 0.06 * float(clampi(storeys, 1, 2) - 1), 0.20, 0.90)


## Roof pitch in degrees for the parameters house_into() was handed. Public so a town can
## report the pitch histogram it actually built instead of re-deriving the geometry.
static func pitch_degrees(w: float, h: float, style: int = 0, pitch_i: int = -1,
		storeys: int = 1) -> float:
	var span: float = maxf(w * 0.5, 0.05)
	var walls: float = (h - FOOTING) * wall_fraction(style, pitch_i, storeys)
	var rise: float = maxf((h - FOOTING) - walls, 0.02)
	return rad_to_deg(atan2(rise, span))


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	st.set_color(col); st.add_vertex(a)
	st.set_color(col); st.add_vertex(b)
	st.set_color(col); st.add_vertex(c)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_tri(st, a, b, c, col)
	_tri(st, a, c, d, col)


## Axis-aligned box under an arbitrary transform. `top_col` (if its alpha > 0) colours
## the +Y face, which is what reads from the top-down camera.
static func box(st: SurfaceTool, xf: Transform3D, center: Vector3, size: Vector3, col: Color,
		top_col: Color = Color(0, 0, 0, 0)) -> void:
	var h: Vector3 = size * 0.5
	var p: Array = [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z),
		center + Vector3(h.x, h.y, -h.z), center + Vector3(-h.x, h.y, -h.z),
		center + Vector3(-h.x, -h.y, h.z), center + Vector3(h.x, -h.y, h.z),
		center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z)]
	var top: Color = col if top_col.a <= 0.0 else top_col
	var faces := [
		[4, 5, 6, 7, col], [1, 0, 3, 2, col], [0, 4, 7, 3, col],
		[5, 1, 2, 6, col], [3, 7, 6, 2, top], [0, 1, 5, 4, col]]
	for f in faces:
		_quad(st,
			xf * p[f[0]], xf * p[f[1]], xf * p[f[2]], xf * p[f[3]],
			f[4])


## Plane quad facing +Z or -Z, used for doors and windows sitting on a wall face.
static func quad_z(st: SurfaceTool, xf: Transform3D, z: float, x0: float, x1: float,
		y0: float, y1: float, nz: float, col: Color) -> void:
	if nz >= 0.0:
		_quad(st, xf * Vector3(x0, y0, z), xf * Vector3(x1, y0, z),
			xf * Vector3(x1, y1, z), xf * Vector3(x0, y1, z), col)
	else:
		_quad(st, xf * Vector3(x1, y0, z), xf * Vector3(x0, y0, z),
			xf * Vector3(x0, y1, z), xf * Vector3(x1, y1, z), col)


## Plane quad facing +X or -X.
static func quad_x(st: SurfaceTool, xf: Transform3D, x: float, z0: float, z1: float,
		y0: float, y1: float, nx: float, col: Color) -> void:
	if nx >= 0.0:
		_quad(st, xf * Vector3(x, y0, z1), xf * Vector3(x, y0, z0),
			xf * Vector3(x, y1, z0), xf * Vector3(x, y1, z1), col)
	else:
		_quad(st, xf * Vector3(x, y0, z0), xf * Vector3(x, y0, z1),
			xf * Vector3(x, y1, z1), xf * Vector3(x, y1, z0), col)


## Tapered n-gon prism: side wall from r0 at `base` to r1 at `base + h`.
static func cylinder(st: SurfaceTool, xf: Transform3D, base: Vector3, r0: float, r1: float,
		h: float, seg: int, col: Color, cap_top: bool = true,
		col_top: Color = Color(0, 0, 0, 0)) -> void:
	var top: Color = col if col_top.a <= 0.0 else col_top
	var i: int = 0
	while i < seg:
		var a0: float = TAU * float(i) / float(seg)
		var a1: float = TAU * float(i + 1) / float(seg)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var p0: Vector3 = base + Vector3(c0 * r0, 0.0, s0 * r0)
		var p1: Vector3 = base + Vector3(c1 * r0, 0.0, s1 * r0)
		var q0: Vector3 = base + Vector3(c0 * r1, h, s0 * r1)
		var q1: Vector3 = base + Vector3(c1 * r1, h, s1 * r1)
		_quad(st, xf * p0, xf * p1, xf * q1, xf * q0, col)
		i += 1
	if cap_top and r1 > 0.01:
		var centre: Vector3 = base + Vector3(0.0, h, 0.0)
		i = 0
		while i < seg:
			var a0: float = TAU * float(i) / float(seg)
			var a1: float = TAU * float(i + 1) / float(seg)
			_tri(st, xf * centre,
				xf * (base + Vector3(cos(a0) * r1, h, sin(a0) * r1)),
				xf * (base + Vector3(cos(a1) * r1, h, sin(a1) * r1)), top)
			i += 1


static func _rot(xf: Transform3D, pivot: Vector3, axis: Vector3, angle: float) -> Transform3D:
	return xf * Transform3D(Basis(axis.normalized(), angle), pivot)


# ------------------------------------------------------------------------- roofs

## Gable roof with an overhang. `base_y` is the eave line; the ridge sits at `base_y + rise`.
static func _gable_roof(st: SurfaceTool, xf: Transform3D, base_y: float, hw: float, hd: float,
		rise: float, roof: Color, wall: Color, along_z: bool = true) -> void:
	var fascia: Color = roof.darkened(0.30)
	if along_z:
		var a := Vector3(-hw, base_y, -hd)
		var b := Vector3(-hw, base_y, hd)
		var c := Vector3(0.0, base_y + rise, hd)
		var d := Vector3(0.0, base_y + rise, -hd)
		var e := Vector3(hw, base_y, -hd)
		var f := Vector3(hw, base_y, hd)
		_quad(st, xf * a, xf * b, xf * c, xf * d, roof)          # -x slope
		_quad(st, xf * f, xf * e, xf * d, xf * c, roof)          # +x slope
		_tri(st, xf * a, xf * d, xf * e, wall)                   # gable -z
		_tri(st, xf * b, xf * f, xf * c, wall)                   # gable +z
		# eave fascias give the roof a readable thickness from above
		_quad(st, xf * Vector3(-hw, base_y - 0.22, -hd), xf * Vector3(-hw, base_y - 0.22, hd),
			xf * b, xf * a, fascia)
		_quad(st, xf * Vector3(hw, base_y - 0.22, hd), xf * Vector3(hw, base_y - 0.22, -hd),
			xf * e, xf * f, fascia)
		# ridge cap: the bright line that tells the eye this is a pitched roof from above
		box(st, xf, Vector3(0.0, base_y + rise + 0.04, 0.0), Vector3(0.4, 0.22, 2.0 * hd),
			roof.lightened(0.34))
	else:
		var a2 := Vector3(-hw, base_y, -hd)
		var b2 := Vector3(hw, base_y, -hd)
		var c2 := Vector3(hw, base_y, hd)
		var d2 := Vector3(-hw, base_y, hd)
		var r0 := Vector3(-hw, base_y + rise, 0.0)
		var r1 := Vector3(hw, base_y + rise, 0.0)
		_quad(st, xf * a2, xf * b2, xf * r1, xf * r0, roof)      # -z slope
		_quad(st, xf * d2, xf * r0, xf * r1, xf * c2, roof)      # +z slope
		_tri(st, xf * a2, xf * r0, xf * d2, wall)                # gable -x
		_tri(st, xf * b2, xf * c2, xf * r1, wall)                # gable +x
		_quad(st, xf * Vector3(-hw, base_y - 0.22, hd), xf * Vector3(hw, base_y - 0.22, hd),
			xf * c2, xf * d2, fascia)
		_quad(st, xf * Vector3(hw, base_y - 0.22, -hd), xf * Vector3(-hw, base_y - 0.22, -hd),
			xf * a2, xf * b2, fascia)
		box(st, xf, Vector3(0.0, base_y + rise + 0.04, 0.0), Vector3(2.0 * hw, 0.22, 0.4),
			roof.lightened(0.34))


## Hipped roof: four slopes meeting a short ridge.
static func _hip_roof(st: SurfaceTool, xf: Transform3D, base_y: float, hw: float, hd: float,
		rise: float, roof: Color) -> void:
	var rz: float = maxf(0.0, hd - hw * 0.85)
	var a := Vector3(-hw, base_y, -hd)
	var b := Vector3(-hw, base_y, hd)
	var c := Vector3(hw, base_y, hd)
	var d := Vector3(hw, base_y, -hd)
	var r0 := Vector3(0.0, base_y + rise, -rz)
	var r1 := Vector3(0.0, base_y + rise, rz)
	_quad(st, xf * a, xf * b, xf * r1, xf * r0, roof)     # -x
	_quad(st, xf * c, xf * d, xf * r0, xf * r1, roof)     # +x
	_tri(st, xf * b, xf * c, xf * r1, roof)               # +z hip
	_tri(st, xf * d, xf * a, xf * r0, roof)               # -z hip
	box(st, xf, Vector3(0.0, base_y + rise + 0.04, 0.0), Vector3(0.4, 0.22, rz * 2.0),
		roof.lightened(0.34))


# ------------------------------------------------------------------------- house

## `w`, `d`, `h` describe the AABB: the roof overhang is *inside* w/d and the ridge is
## the top of h, so a house measures exactly w x h x d.
static func house(rng: RandomNumberGenerator, w: float = 6.0, d: float = 7.0,
		h: float = 5.5, style: int = 0, opts: Dictionary = {}) -> ArrayMesh:
	var st := _st()
	house_into(st, Transform3D.IDENTITY, rng, w, d, h, style, opts)
	return _commit(st)


## `opts` (all optional, all deterministic):
##   pitch   : int 0..2 — which roof pitch class (see PITCH_CLASSES)
##   storeys : int 1..2 — a two-storey house gets a taller wall band and a jettied floor
##   roof    : Color    — force the roof palette instead of drawing one from the rng
static func house_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		w: float, d: float, h: float, style: int, opts: Dictionary = {}) -> void:
	var s: int = absi(style) % 3
	var ov: float = clampf(minf(w, d) * 0.045, 0.16, 0.28)
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var wall_w: float = w - ov * 2.0
	var wall_d: float = d - ov * 2.0
	var storeys: int = clampi(int(opts.get("storeys", 1)), 1, 2)
	var pitch_i: int = int(opts.get("pitch", -1))
	if pitch_i < 0 or pitch_i >= PITCH_CLASSES.size():
		pitch_i = -1
	var footing: float = FOOTING
	var wall_h: float = (h - footing) * wall_fraction(s, pitch_i, storeys)
	var rise: float = maxf(h - footing - wall_h, 0.10)
	var wall: Color = _pick(WALL_COLS, rng).lerp(Color(1, 1, 1), rng.randf() * 0.12)
	var trim: Color = wall.darkened(0.26)
	var roof: Color
	if opts.has("roof"):
		roof = opts["roof"]
	else:
		roof = roof_colour(rng)
	# stone footing
	box(st, xf, Vector3(0.0, footing * 0.5, 0.0),
		Vector3(wall_w + 0.42, footing, wall_d + 0.42), C_STONE_DARK)
	# body, with a band of darker render at the sill line
	box(st, xf, Vector3(0.0, footing + wall_h * 0.5, 0.0), Vector3(wall_w, wall_h, wall_d), wall)
	box(st, xf, Vector3(0.0, footing + wall_h * 0.16, 0.0),
		Vector3(wall_w + 0.06, wall_h * 0.32, wall_d + 0.06), trim)
	if storeys >= 2:
		# jettied first floor: the overhanging band is the read that says "two storeys"
		# from above, where the extra height alone is hard to judge
		box(st, xf, Vector3(0.0, footing + wall_h * 0.52, 0.0),
			Vector3(wall_w + 0.26, 0.22, wall_d + 0.26), C_WOOD_DARK)
	if s == 1:
		_hip_roof(st, xf, footing + wall_h, hw, hd, rise, roof)
	else:
		_gable_roof(st, xf, footing + wall_h, hw, hd, rise, roof, wall, s == 0)
	# chimney: outside the ridge but inside the AABB, topped just past h
	var chx: float = hw * rng.randf_range(-0.42, 0.42)
	var chz: float = hd * rng.randf_range(-0.34, 0.34)
	var ch_top: float = h + 0.28
	box(st, xf, Vector3(chx, (footing + wall_h * 0.6 + ch_top) * 0.5, chz),
		Vector3(0.62, ch_top - (footing + wall_h * 0.6), 0.62), C_STONE_MID)
	box(st, xf, Vector3(chx, ch_top - 0.09, chz), Vector3(0.78, 0.18, 0.78), C_STONE_LIGHT)
	# door (front, +Z), slightly proud of the wall face so it reads
	var face: float = wall_d * 0.5 + 0.03
	var door_h: float = minf(2.15, wall_h * 0.82)
	var door_w: float = minf(1.15, wall_w * 0.22)
	quad_z(st, xf, face, -door_w, door_w, footing, footing + door_h, 1.0, C_DOOR)
	quad_z(st, xf, face + 0.01, -door_w - 0.1, door_w + 0.1, footing + door_h,
		footing + door_h + 0.16, 1.0, C_WOOD_DARK)
	# windows: two on the street side, one on each flank, and a second row above the
	# jetty band on a two-storey house
	var win_h: float = minf(1.05, wall_h * 0.24)
	var glass: Color = C_GLASS if rng.randf() < 0.35 else C_GLASS_DIM
	var wx: float = wall_w * 0.30
	var rows: Array = [0.62] if storeys < 2 else [0.30, 0.74]
	for rowf in rows:
		var win_y: float = footing + wall_h * float(rowf)
		quad_z(st, xf, face, wx - 0.42, wx + 0.42, win_y, win_y + win_h, 1.0, glass)
		quad_z(st, xf, face, -wx - 0.42, -wx + 0.42, win_y, win_y + win_h, 1.0,
			C_GLASS if rng.randf() < 0.35 else C_GLASS_DIM)
		var sx: float = wall_w * 0.5 + 0.03
		quad_x(st, xf, sx, -wall_d * 0.18, wall_d * 0.18, win_y, win_y + win_h, 1.0, glass)
		quad_x(st, xf, -sx, -wall_d * 0.18, wall_d * 0.18, win_y, win_y + win_h, -1.0,
			C_GLASS if rng.randf() < 0.35 else C_GLASS_DIM)
	if s == 2:
		# street-facing porch beam, the detail that separates a hut from a house
		box(st, xf, Vector3(0.0, footing + wall_h - 0.1, face + 0.28),
			Vector3(wall_w * 0.8, 0.2, 0.55), C_WOOD)


# --------------------------------------------------------------------- warehouse

static func warehouse(rng: RandomNumberGenerator, w: float = 10.0, d: float = 9.0,
		h: float = 8.5) -> ArrayMesh:
	var st := _st()
	warehouse_into(st, Transform3D.IDENTITY, rng, w, d, h)
	return _commit(st)


static func warehouse_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		w: float, d: float, h: float) -> void:
	var ov: float = 0.26
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var wall_w: float = w - ov * 2.0
	var wall_d: float = d - ov * 2.0
	var footing: float = 0.5
	var wall_h: float = (h - footing) * 0.74
	var rise: float = h - footing - wall_h
	var wall: Color = _pick(WALL_COLS, rng).darkened(rng.randf() * 0.10)
	var roof: Color = roof_colour(rng).darkened(0.10)
	box(st, xf, Vector3(0.0, footing * 0.5, 0.0),
		Vector3(wall_w + 0.5, footing, wall_d + 0.5), C_STONE_DARK)
	box(st, xf, Vector3(0.0, footing + wall_h * 0.5, 0.0), Vector3(wall_w, wall_h, wall_d), wall)
	# corner boards, so the big box reads as timber
	var cw: float = 0.34
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(st, xf, Vector3(sx * (wall_w * 0.5 - cw * 0.5), footing + wall_h * 0.5,
					sz * (wall_d * 0.5 - cw * 0.5)), Vector3(cw, wall_h, cw), C_WOOD_DARK)
	_gable_roof(st, xf, footing + wall_h, hw, hd, rise, roof, wall, false)
	# big double cargo door on the street face
	var face: float = wall_d * 0.5 + 0.03
	var dh: float = minf(3.4, wall_h * 0.72)
	quad_z(st, xf, face, -2.1, -0.06, footing, footing + dh, 1.0, C_DOOR)
	quad_z(st, xf, face, 0.06, 2.1, footing, footing + dh, 1.0, C_DOOR.darkened(0.10))
	box(st, xf, Vector3(0.0, footing + dh + 0.14, face + 0.1),
		Vector3(4.5, 0.28, 0.3), C_WOOD_DARK)
	# hoist beam and pulley over the door
	box(st, xf, Vector3(0.0, footing + wall_h + 0.1, face + 0.9),
		Vector3(0.34, 0.34, 2.0), C_WOOD)
	cylinder(st, xf, Vector3(0.0, footing + wall_h - 0.55, face + 1.5), 0.26, 0.26, 0.42, 6, C_IRON)
	box(st, xf, Vector3(0.0, footing + wall_h - 1.35, face + 1.5),
		Vector3(0.1, 1.2, 0.1), C_ROPE)
	box(st, xf, Vector3(0.0, footing + wall_h - 1.95, face + 1.5),
		Vector3(0.42, 0.36, 0.42), C_WOOD_LIGHT)
	# crates on the quay side
	var n: int = rng.randi_range(1, 3)
	for i in n:
		var cx: float = -wall_w * 0.5 - 0.8 + rng.randf() * 0.4
		var cz: float = rng.randf_range(-1.0, 1.0)
		var cs: float = rng.randf_range(0.7, 1.15)
		box(st, xf, Vector3(cx, cs * 0.5, cz), Vector3(cs, cs, cs),
			C_WOOD_LIGHT.lerp(C_WOOD, rng.randf()))


# --------------------------------------------------------------------- lighthouse

## Total AABB height == `height` (tower + gallery + lantern + cap).
static func lighthouse(rng: RandomNumberGenerator, height: float = 14.0) -> ArrayMesh:
	var st := _st()
	lighthouse_into(st, Transform3D.IDENTITY, rng, height)
	return _commit(st)


static func lighthouse_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		height: float) -> void:
	var h: float = maxf(height, 6.0)
	var seg: int = 8
	var base_r: float = clampf(h * 0.15, 1.1, 2.4)
	var top_r: float = base_r * 0.66
	var plinth: float = 0.9
	var gallery: float = 0.45
	var lantern_h: float = 1.9
	var cap_h: float = h * 0.11
	var tower_h: float = h - plinth - gallery - lantern_h - cap_h
	var stone: Color = C_STONE_LIGHT.lerp(C_STONE, rng.randf() * 0.5)
	# masonry plinth
	cylinder(st, xf, Vector3(0, 0, 0), base_r * 1.28, base_r * 1.16, plinth, seg,
		C_STONE_DARK, true, C_STONE_MID)
	# tapered tower with a painted band a third of the way up
	cylinder(st, xf, Vector3(0, plinth, 0), base_r, base_r * 0.86, tower_h * 0.34, seg,
		Color(0.80, 0.30, 0.24))
	cylinder(st, xf, Vector3(0, plinth + tower_h * 0.34, 0), base_r * 0.86, top_r,
		tower_h * 0.66, seg, stone)
	# gallery deck + railing ring
	var gy: float = plinth + tower_h
	cylinder(st, xf, Vector3(0, gy, 0), top_r * 1.42, top_r * 1.42, gallery, seg,
		C_STONE_MID, true, C_STONE_LIGHT)
	cylinder(st, xf, Vector3(0, gy + gallery, 0), top_r * 1.38, top_r * 1.38, 0.72, seg,
		C_IRON, false)
	# lantern room (lit glass) and cap
	var ly: float = gy + gallery
	cylinder(st, xf, Vector3(0, ly, 0), top_r * 0.92, top_r * 0.92, lantern_h, seg,
		C_LAMP, true, C_LAMP)
	for i in 4:
		var a: float = TAU * (float(i) + 0.5) / 4.0
		box(st, xf, Vector3(cos(a) * top_r * 0.92, ly + lantern_h * 0.5, sin(a) * top_r * 0.92),
			Vector3(0.12, lantern_h, 0.12), C_IRON)
	cylinder(st, xf, Vector3(0, ly + lantern_h, 0), top_r * 1.12, 0.03, cap_h, seg,
		Color(0.52, 0.18, 0.14))
	# door at the foot of the tower
	quad_z(st, xf, base_r * 0.94, -0.5, 0.5, plinth, plinth + 1.5, 1.0, C_DOOR)


# ------------------------------------------------------------------------ quay

## Stone quay along an open polyline of waterline points: a vertical wall down into the
## water, a deck strip of `depth` metres running inland, a raised coping course along the
## edge and a mooring post every ~8 m.
static func quay(rng: RandomNumberGenerator, points: Array, depth: float = 9.0,
		inland: Vector2 = Vector2.ZERO, deck_y: float = 1.05) -> ArrayMesh:
	var st := _st()
	quay_into(st, Transform3D.IDENTITY, rng, points, depth, inland, deck_y)
	return _commit(st)


static func quay_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		points: Array, depth: float = 9.0, inland: Vector2 = Vector2.ZERO,
		deck_y: float = 1.05) -> void:
	var pts: Array = []
	for p in points:
		if p is Vector2:
			pts.append(p)
	if pts.size() < 2:
		return
	var inw: Vector2 = inland
	if inw.length() < 0.001:
		var chord: Vector2 = (pts[pts.size() - 1] - pts[0])
		if chord.length() < 0.001:
			return
		inw = Vector2(-chord.y, chord.x).normalized()
	inw = inw.normalized()
	var deck_a: Color = Color(0.41, 0.40, 0.37)
	var deck_b: Color = Color(0.35, 0.34, 0.31)
	var wall_col: Color = Color(0.30, 0.29, 0.27)
	var wet: Color = Color(0.20, 0.21, 0.20)
	var coping: Color = QUAY_CAP_COL
	var coping_face: Color = QUAY_CAP_FACE
	var shadow: Color = Color(0.17, 0.16, 0.15)
	var cap_h: float = QUAY_CAP_H
	var cap_w: float = QUAY_CAP_W
	var outw: Vector2 = -inw
	var post_col: Color = Color(0.20, 0.14, 0.10)
	var last_post: float = -100.0
	var run: float = 0.0
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var seg_len: float = a.distance_to(b)
		if seg_len < 0.01:
			continue
		var a_in: Vector2 = a + inw * depth
		var b_in: Vector2 = b + inw * depth
		# deck (two triangles, slight colour alternation so it reads as flagstones)
		var col: Color = deck_a if (i % 2 == 0) else deck_b
		_quad(st, xf * Vector3(a.x, deck_y, a.y), xf * Vector3(b.x, deck_y, b.y),
			xf * Vector3(b_in.x, deck_y, b_in.y), xf * Vector3(a_in.x, deck_y, a_in.y), col)
		# the harbour wall: a full-height vertical face from the seabed to the underside of
		# the cap, plus a wet band at the waterline
		_quad(st, xf * Vector3(a.x, -3.0, a.y), xf * Vector3(b.x, -3.0, b.y),
			xf * Vector3(b.x, deck_y + cap_h, b.y), xf * Vector3(a.x, deck_y + cap_h, a.y),
			wall_col)
		_quad(st, xf * Vector3(a.x + outw.x * 0.03, -3.0, a.y + outw.y * 0.03),
			xf * Vector3(b.x + outw.x * 0.03, -3.0, b.y + outw.y * 0.03),
			xf * Vector3(b.x + outw.x * 0.03, 0.35, b.y + outw.y * 0.03),
			xf * Vector3(a.x + outw.x * 0.03, 0.35, a.y + outw.y * 0.03), wet)
		# cap course: stands `cap_h` proud of the deck, proud of the wall by 0.14 m, with a
		# lit top band `cap_w` wide, a lit outer face and a dark inner shadow line. That
		# three-tone edge is what a harbour reads as from 240 m.
		var ao: Vector2 = a + outw * 0.14
		var bo: Vector2 = b + outw * 0.14
		var ai: Vector2 = a + inw * cap_w
		var bi: Vector2 = b + inw * cap_w
		var cap_top: float = deck_y + cap_h
		_quad(st, xf * Vector3(ao.x, deck_y, ao.y), xf * Vector3(bo.x, deck_y, bo.y),
			xf * Vector3(bo.x, cap_top, bo.y), xf * Vector3(ao.x, cap_top, ao.y), coping_face)
		_quad(st, xf * Vector3(ao.x, cap_top, ao.y), xf * Vector3(bo.x, cap_top, bo.y),
			xf * Vector3(bi.x, cap_top, bi.y), xf * Vector3(ai.x, cap_top, ai.y), coping)
		_quad(st, xf * Vector3(ai.x, cap_top, ai.y), xf * Vector3(bi.x, cap_top, bi.y),
			xf * Vector3(bi.x, deck_y, bi.y), xf * Vector3(ai.x, deck_y, ai.y), shadow)
		# inner edge shadow line so the deck reads against the town
		_quad(st, xf * Vector3(a_in.x, deck_y + 0.02, a_in.y),
			xf * Vector3(b_in.x, deck_y + 0.02, b_in.y),
			xf * Vector3(b_in.x, deck_y - 0.6, b_in.y),
			xf * Vector3(a_in.x, deck_y - 0.6, a_in.y), wall_col.darkened(0.2))
		run += seg_len
		if run - last_post >= 8.0:
			last_post = run
			var t: float = rng.randf_range(0.25, 0.75)
			# bollards are seated on the cap course, not out over the water
			var p: Vector2 = a.lerp(b, t) + inw * 0.45
			var ph: float = rng.randf_range(0.85, 1.25)
			var base_y: float = deck_y + cap_h - 0.04
			box(st, xf, Vector3(p.x, base_y + ph * 0.5, p.y),
				Vector3(0.3, ph, 0.3), post_col, post_col.lightened(0.14))
			box(st, xf, Vector3(p.x, base_y + ph + 0.07, p.y),
				Vector3(0.44, 0.14, 0.44), Color(0.42, 0.38, 0.30))


# ------------------------------------------------------------------------ crane

## Harbour crane: stone base, two A-legs, a jib that reaches over the water, a winch and
## a hanging hook block.
static func crane(rng: RandomNumberGenerator, height: float = 8.0) -> ArrayMesh:
	var st := _st()
	crane_into(st, Transform3D.IDENTITY, rng, height)
	return _commit(st)


static func crane_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		height: float = 8.0) -> void:
	var h: float = maxf(height, 5.0)
	var wood: Color = C_WOOD.lerp(C_WOOD_LIGHT, rng.randf() * 0.5)
	var dark: Color = C_WOOD_DARK
	# base platform
	box(st, xf, Vector3(0, 0.25, 0), Vector3(3.4, 0.5, 3.4), C_STONE_MID, C_STONE_LIGHT)
	box(st, xf, Vector3(0, 0.62, 0), Vector3(2.6, 0.24, 2.6), dark)
	# two A-frame legs
	for sz in [-1.0, 1.0]:
		var leg := _rot(xf, Vector3(0, 0, sz * 1.1), Vector3.RIGHT, 0.0)
		box(st, leg, Vector3(-0.55, h * 0.5, 0), Vector3(0.36, h, 0.36), wood)
		box(st, leg, Vector3(0.55, h * 0.5, 0), Vector3(0.36, h, 0.36), wood)
		box(st, xf, Vector3(0, h * 0.55, sz * 1.1), Vector3(1.9, 0.26, 0.26), dark)
	box(st, xf, Vector3(0, h, 0), Vector3(2.4, 0.34, 2.4), wood, C_WOOD_LIGHT)
	# jib: a beam leaning out over the water (+Z)
	var jib := _rot(xf, Vector3(0, h - 0.1, 0), Vector3.RIGHT, -1.05)
	box(st, jib, Vector3(0, h * 0.62, 0), Vector3(0.42, h * 1.15, 0.42), wood)
	box(st, jib, Vector3(0, h * 1.12, 0), Vector3(0.9, 0.3, 0.9), dark)
	# winch drum + rope + hook block
	cylinder(st, xf, Vector3(0, h * 0.45, -0.2), 0.42, 0.42, 0.9, 6, C_IRON)
	box(st, xf, Vector3(0, h * 0.45, -0.2), Vector3(1.1, 0.14, 0.14), dark)
	var tip: Vector3 = jib * Vector3(0, h * 1.15, 0)
	box(st, xf, Vector3(tip.x, tip.y - h * 0.26, tip.z), Vector3(0.1, h * 0.5, 0.1), C_ROPE)
	box(st, xf, Vector3(tip.x, tip.y - h * 0.52, tip.z), Vector3(0.5, 0.44, 0.5), C_IRON, C_STONE_MID)
	# stacked cargo at the foot
	for i in rng.randi_range(2, 4):
		var s: float = rng.randf_range(0.7, 1.2)
		box(st, xf, Vector3(rng.randf_range(-2.0, -1.2), s * 0.5, rng.randf_range(-1.6, 1.6)),
			Vector3(s, s, s), C_WOOD_LIGHT.lerp(C_WOOD, rng.randf()))


# ------------------------------------------------------------------ market stalls

## 3-5 striped canvas stalls with counters and crates, laid out in a rough square.
static func market_stalls(rng: RandomNumberGenerator, count: int = 4) -> ArrayMesh:
	var st := _st()
	market_stalls_into(st, Transform3D.IDENTITY, rng, count)
	return _commit(st)


static func market_stalls_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		count: int = 4) -> void:
	var n: int = clampi(count, 2, 6)
	for i in n:
		var ang: float = TAU * float(i) / float(n) + rng.randf_range(-0.25, 0.25)
		var rad: float = rng.randf_range(3.2, 6.4)
		var p := Vector3(cos(ang) * rad, 0.0, sin(ang) * rad * 0.7)
		var sub := xf * Transform3D(Basis(Vector3.UP, -ang + PI * 0.5), p)
		var canvas: Color = _pick([C_CANVAS_A, C_CANVAS_B, C_CANVAS_C], rng)
		var w: float = rng.randf_range(2.4, 3.2)
		var d: float = rng.randf_range(1.6, 2.2)
		var ph: float = rng.randf_range(2.0, 2.5)
		# four posts
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				box(st, sub, Vector3(sx * w * 0.5, ph * 0.5, sz * d * 0.5),
					Vector3(0.14, ph, 0.14), C_WOOD)
		# counter
		box(st, sub, Vector3(0, 0.85, d * 0.34), Vector3(w * 0.94, 0.16, d * 0.4),
			C_WOOD_LIGHT, C_WOOD)
		for sx in [-1.0, 1.0]:
			box(st, sub, Vector3(sx * w * 0.42, 0.42, d * 0.34), Vector3(0.12, 0.84, 0.12), C_WOOD)
		# sloped striped canopy
		var rise: float = 0.55
		_quad(st, sub * Vector3(-w * 0.58, ph + rise, -d * 0.62),
			sub * Vector3(w * 0.58, ph + rise, -d * 0.62),
			sub * Vector3(w * 0.58, ph, d * 0.62),
			sub * Vector3(-w * 0.58, ph, d * 0.62), canvas)
		var stripes: int = 3
		for s in stripes:
			var t0: float = -w * 0.58 + (w * 1.16) * (float(s) / float(stripes))
			var t1: float = t0 + (w * 1.16) / float(stripes) * 0.5
			_quad(st, sub * Vector3(t0, ph + rise + 0.02, -d * 0.62),
				sub * Vector3(t1, ph + rise + 0.02, -d * 0.62),
				sub * Vector3(t1, ph + 0.02, d * 0.62),
				sub * Vector3(t0, ph + 0.02, d * 0.62), C_CANVAS_B)
		# goods
		for g in rng.randi_range(1, 3):
			var gs: float = rng.randf_range(0.35, 0.62)
			box(st, sub, Vector3(rng.randf_range(-w * 0.35, w * 0.35), 0.98 + gs * 0.5,
					d * 0.34 + rng.randf_range(-0.25, 0.25)), Vector3(gs, gs, gs),
				_pick([C_CANVAS_A, Color(0.62, 0.52, 0.24), Color(0.42, 0.30, 0.18)], rng))


# --------------------------------------------------------------------- palm roof

## Thatch/palm roof for a tavern: overlapping frond courses over a gable, with a ridge
## pole and ragged eave fringe. Local origin at the eave line, ridge along Z.
static func palm_roof(rng: RandomNumberGenerator, w: float = 7.4, d: float = 6.6,
		rise: float = 2.4) -> ArrayMesh:
	var st := _st()
	palm_roof_into(st, Transform3D.IDENTITY, rng, w, d, rise)
	return _commit(st)


static func palm_roof_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		w: float = 7.4, d: float = 6.6, rise: float = 2.4) -> void:
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var base: Color = C_THATCH.lerp(C_THATCH_LIGHT, rng.randf() * 0.6)
	var courses: int = 4
	for side in [-1.0, 1.0]:
		for c in courses:
			var t0: float = float(c) / float(courses)
			var t1: float = float(c + 1) / float(courses)
			var x0: float = side * hw * (1.0 - t0)
			var x1: float = side * hw * (1.0 - t1)
			var y0: float = rise * t0
			var y1: float = rise * t1
			# each course overhangs the one below it, which gives the layered thatch read
			var o: float = 0.22
			var col: Color = base.lerp(C_THATCH_LIGHT, float(c) / float(courses) * 0.7)
			_quad(st, xf * Vector3(x0 + side * o, y0 - 0.05, -hd - o),
				xf * Vector3(x0 + side * o, y0 - 0.05, hd + o),
				xf * Vector3(x1, y1, hd + o * 0.5),
				xf * Vector3(x1, y1, -hd - o * 0.5), col)
		# ragged frond tips hanging off the eave
		var fringe: int = 7
		for f in fringe:
			var z0: float = -hd + (d) * (float(f) / float(fringe))
			var z1: float = z0 + d / float(fringe)
			var drop: float = rng.randf_range(0.35, 0.8)
			_tri(st, xf * Vector3(side * (hw + 0.2), -0.02, z0),
				xf * Vector3(side * (hw + 0.2), -0.02, z1),
				xf * Vector3(side * (hw + 0.32), -drop, (z0 + z1) * 0.5),
				C_FROND.lerp(C_FROND_TIP, rng.randf()))
	# ridge pole and a cap of woven palm
	box(st, xf, Vector3(0, rise + 0.02, 0), Vector3(0.34, 0.26, d + 0.5), C_WOOD, C_WOOD_LIGHT)
	_quad(st, xf * Vector3(-0.42, rise + 0.22, -hd - 0.2),
		xf * Vector3(0.42, rise + 0.22, -hd - 0.2),
		xf * Vector3(0.42, rise + 0.22, hd + 0.2),
		xf * Vector3(-0.42, rise + 0.22, hd + 0.2), C_FROND)
	for i in 3:
		var z: float = -hd * 0.5 + hd * float(i) * 0.5
		box(st, xf, Vector3(0, rise * 0.55, z), Vector3(w * 1.02, 0.14, 0.14), C_WOOD_DARK)


# ------------------------------------------------------------------------ church

static func church(rng: RandomNumberGenerator, w: float = 10.0, d: float = 16.0,
		h: float = 9.0) -> ArrayMesh:
	var st := _st()
	church_into(st, Transform3D.IDENTITY, rng, w, d, h)
	return _commit(st)


static func church_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		w: float = 10.0, d: float = 16.0, h: float = 9.0) -> void:
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var wall: Color = C_STONE_LIGHT.lerp(Color(0.86, 0.82, 0.72), rng.randf() * 0.6)
	var roof: Color = _pick([Color(0.30, 0.20, 0.16), Color(0.36, 0.26, 0.18),
		Color(0.26, 0.24, 0.24)], rng)
	var nave_h: float = h * 0.62
	box(st, xf, Vector3(0, 0.35, 0), Vector3(w + 0.6, 0.7, d + 0.6), C_STONE_DARK)
	box(st, xf, Vector3(0, 0.7 + nave_h * 0.5, 0), Vector3(w, nave_h, d), wall)
	_gable_roof(st, xf, 0.7 + nave_h, hw + 0.1, hd + 0.1, h - 0.7 - nave_h, roof, wall, false)
	# tower on the street end (-Z)
	var tw: float = minf(w * 0.62, 4.6)
	var tower_h: float = h + 3.4
	box(st, xf, Vector3(0, 0.7 + tower_h * 0.5, -hd + tw * 0.5),
		Vector3(tw, tower_h, tw), wall)
	box(st, xf, Vector3(0, 0.7 + tower_h - 0.3, -hd + tw * 0.5),
		Vector3(tw + 0.5, 0.6, tw + 0.5), C_STONE_MID, C_STONE_LIGHT)
	# belfry openings
	var bz: float = -hd + tw * 0.5
	quad_z(st, xf, bz + tw * 0.5 + 0.03, -0.55, 0.55, 0.7 + tower_h - 2.4,
		0.7 + tower_h - 1.0, 1.0, C_DOOR)
	quad_x(st, xf, tw * 0.5 + 0.03, bz - 0.55, bz + 0.55, 0.7 + tower_h - 2.4,
		0.7 + tower_h - 1.0, 1.0, C_DOOR)
	# spire
	cylinder(st, xf, Vector3(0, 0.7 + tower_h, -hd + tw * 0.5), tw * 0.72, 0.04,
		h * 0.42, 4, roof)
	# arched door + windows
	quad_z(st, xf, hd + 0.03, -1.1, 1.1, 0.7, 0.7 + 2.4, 1.0, C_DOOR)
	for i in 3:
		var z: float = -hd + 2.6 + float(i) * (d * 0.26)
		var y: float = 0.7 + nave_h * 0.42
		quad_x(st, xf, hw + 0.03, z, z + 0.9, y, y + 1.7, 1.0, C_GLASS)
		quad_x(st, xf, -hw - 0.03, z, z + 0.9, y, y + 1.7, -1.0, C_GLASS)


# ------------------------------------------------------------------- guard post

## Small crenellated blockhouse for naval ports.
static func guard_post(rng: RandomNumberGenerator, w: float = 7.0, d: float = 7.0,
		h: float = 4.6) -> ArrayMesh:
	var st := _st()
	guard_post_into(st, Transform3D.IDENTITY, rng, w, d, h)
	return _commit(st)


static func guard_post_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		w: float = 7.0, d: float = 7.0, h: float = 4.6) -> void:
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var wall: Color = C_STONE.lerp(C_STONE_LIGHT, rng.randf() * 0.5)
	box(st, xf, Vector3(0, 0.3, 0), Vector3(w + 0.5, 0.6, d + 0.5), C_STONE_DARK)
	box(st, xf, Vector3(0, 0.6 + h * 0.5, 0), Vector3(w, h, d), wall)
	# parapet + merlons
	var top: float = 0.6 + h
	box(st, xf, Vector3(0, top + 0.18, 0), Vector3(w + 0.3, 0.36, d + 0.3), C_STONE_MID)
	var merlons: int = maxi(3, int(w / 1.7))
	for i in merlons:
		var t: float = (float(i) + 0.5) / float(merlons)
		var x: float = -hw + w * t
		box(st, xf, Vector3(x, top + 0.62, -hd - 0.05), Vector3(0.9, 0.55, 0.42), wall)
		box(st, xf, Vector3(x, top + 0.62, hd + 0.05), Vector3(0.9, 0.55, 0.42), wall)
	# door and loopholes
	quad_z(st, xf, hd + 0.03, -0.75, 0.75, 0.6, 0.6 + 2.0, 1.0, C_DOOR)
	for i in 2:
		var y: float = 0.6 + h * 0.55 + float(i) * 0.9
		quad_x(st, xf, hw + 0.03, -0.22, 0.22, y, y + 0.4, 1.0, C_DOOR)
		quad_x(st, xf, -hw - 0.03, -0.22, 0.22, y, y + 0.4, -1.0, C_DOOR)
	# a lean-to store against one flank
	box(st, xf, Vector3(-hw - 0.9, 0.6 + 1.3, 0.6), Vector3(1.8, 2.6, 3.2), C_WOOD)


# ------------------------------------------------------------------ wall segment

## Curtain wall piece: masonry body, walkway, merlons. Runs along local X.
static func wall_segment(rng: RandomNumberGenerator, length: float = 10.0,
		height: float = 3.2) -> ArrayMesh:
	var st := _st()
	wall_segment_into(st, Transform3D.IDENTITY, rng, length, height)
	return _commit(st)


static func wall_segment_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		length: float = 10.0, height: float = 3.2) -> void:
	var hl: float = length * 0.5
	var thick: float = 1.5
	var wall: Color = C_STONE.lerp(C_STONE_MID, rng.randf() * 0.6)
	box(st, xf, Vector3(0, height * 0.5, 0), Vector3(length, height, thick), wall)
	box(st, xf, Vector3(0, height + 0.1, 0), Vector3(length, 0.2, thick + 0.3),
		C_STONE_LIGHT)
	var merlons: int = maxi(2, int(length / 2.0))
	for i in merlons:
		var t: float = (float(i) + 0.5) / float(merlons)
		var x: float = -hl + length * t
		box(st, xf, Vector3(x, height + 0.55, -thick * 0.5 - 0.06),
			Vector3(0.8, 0.7, 0.4), wall)
		box(st, xf, Vector3(x, height + 0.55, thick * 0.5 + 0.06),
			Vector3(0.8, 0.7, 0.4), wall)


# --------------------------------------------------------------------- market well

## Stone fountain / market cross: an octagonal basin with a centre pillar and a small
## canopy, the focal point of a market square.
static func market_well(rng: RandomNumberGenerator, radius: float = 2.1) -> ArrayMesh:
	var st := _st()
	market_well_into(st, Transform3D.IDENTITY, rng, radius)
	return _commit(st)


static func market_well_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		radius: float = 2.1) -> void:
	var r: float = clampf(radius, 1.2, 3.4)
	var stone: Color = C_STONE.lerp(C_STONE_LIGHT, rng.randf() * 0.6)
	cylinder(st, xf, Vector3(0, 0, 0), r, r, 0.16, 8, C_STONE_DARK, true, C_STONE_MID)
	cylinder(st, xf, Vector3(0, 0.16, 0), r, r * 0.92, 0.55, 8, stone, false)
	# water surface, just inside the rim
	cylinder(st, xf, Vector3(0, 0.5, 0), r * 0.86, r * 0.86, 0.06, 8,
		Color(0.20, 0.33, 0.38), true, Color(0.26, 0.42, 0.46))
	# centre pillar with a cap
	cylinder(st, xf, Vector3(0, 0.5, 0), r * 0.2, r * 0.16, 1.9, 6, C_STONE_MID)
	box(st, xf, Vector3(0, 2.45, 0), Vector3(r * 0.7, 0.14, r * 0.7), C_STONE_LIGHT)
	# a little canopy on two posts, for the shade-seller look
	for s in [-1.0, 1.0]:
		box(st, xf, Vector3(s * r * 0.55, 1.6, 0), Vector3(0.16, 2.6, 0.16), C_WOOD)
	_quad(st, xf * Vector3(-r * 0.8, 3.1, -r * 0.55), xf * Vector3(r * 0.8, 3.1, -r * 0.55),
		xf * Vector3(r * 0.8, 2.9, r * 0.55), xf * Vector3(-r * 0.8, 2.9, r * 0.55),
		C_CANVAS_A.lerp(C_CANVAS_B, rng.randf()))


# -------------------------------------------------------------------------- pier

## Timber jetty reaching from the quay out towards the anchorage: plank deck, two side
## beams, post pairs down into the water and bollards at the head. Local +Z points to sea.
static func pier(rng: RandomNumberGenerator, length: float = 28.0, width: float = 3.4,
		deck_y: float = 1.0) -> ArrayMesh:
	var st := _st()
	pier_into(st, Transform3D.IDENTITY, rng, length, width, deck_y)
	return _commit(st)


static func pier_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		length: float = 28.0, width: float = 3.4, deck_y: float = 1.0) -> void:
	var len_v: float = clampf(length, 6.0, 90.0)
	var w: float = clampf(width, 2.2, 6.0)
	var hw: float = w * 0.5
	var plank_a: Color = Color(0.44, 0.33, 0.20)
	var plank_b: Color = Color(0.36, 0.27, 0.17)
	var beam: Color = C_WOOD_DARK
	# deck, laid as planks across the walkway
	var z: float = 0.0
	var i: int = 0
	while z < len_v:
		var z1: float = minf(z + 2.0, len_v)
		var col: Color = plank_a if (i % 2 == 0) else plank_b
		_quad(st, xf * Vector3(-hw, deck_y, z), xf * Vector3(hw, deck_y, z),
			xf * Vector3(hw, deck_y, z1), xf * Vector3(-hw, deck_y, z1), col)
		# kerb along both edges
		_quad(st, xf * Vector3(-hw, deck_y, z), xf * Vector3(-hw, deck_y, z1),
			xf * Vector3(-hw, deck_y - 0.28, z1), xf * Vector3(-hw, deck_y - 0.28, z), beam)
		_quad(st, xf * Vector3(hw, deck_y, z1), xf * Vector3(hw, deck_y, z),
			xf * Vector3(hw, deck_y - 0.28, z), xf * Vector3(hw, deck_y - 0.28, z1), beam)
		z = z1
		i += 1
	# side beams
	for sx in [-1.0, 1.0]:
		box(st, xf, Vector3(sx * (hw - 0.22), deck_y - 0.42, len_v * 0.5),
			Vector3(0.28, 0.36, len_v), beam)
	# post pairs, longer the further out they stand
	var pz: float = 2.0
	var n: int = 0
	while pz < len_v:
		var drop: float = deck_y + 2.6 + float(n % 3) * 0.12
		for sx2 in [-1.0, 1.0]:
			box(st, xf, Vector3(sx2 * (hw - 0.24), deck_y - drop * 0.5, pz),
				Vector3(0.3, drop, 0.3), C_WOOD_DARK)
		# cross brace between the pair
		box(st, xf, Vector3(0.0, deck_y - 1.3, pz), Vector3(w - 0.2, 0.18, 0.18), C_WOOD)
		pz += 4.4
		n += 1
	# head bollards and a capstan
	for sx3 in [-1.0, 1.0]:
		box(st, xf, Vector3(sx3 * (hw - 0.5), deck_y + 0.55, len_v - 0.7),
			Vector3(0.34, 1.1, 0.34), C_IRON, C_STONE_MID)
	cylinder(st, xf, Vector3(0.0, deck_y, len_v - 2.2), 0.55, 0.45, 0.9, 6, C_WOOD, true, C_WOOD_LIGHT)
	# moored punt alongside the head, so the jetty has a boat at it
	var bx: float = hw + 1.05
	box(st, xf, Vector3(bx, deck_y - 0.55, len_v - 5.0), Vector3(1.5, 0.7, 4.6), C_WOOD_DARK)
	box(st, xf, Vector3(bx, deck_y - 0.15, len_v - 5.0), Vector3(1.1, 0.25, 3.6), C_WOOD)
	box(st, xf, Vector3(bx, deck_y + 0.6, len_v - 5.6), Vector3(0.12, 1.5, 0.12), C_WOOD_LIGHT)


# ------------------------------------------------------------------------- road

## Street ribbon from two edge polylines (left and right), each carrying its own ground
## height in .y, so the cobbles hug the slope instead of floating over it.
static func road(rng: RandomNumberGenerator, left: Array, right: Array,
		width: float = 5.0) -> ArrayMesh:
	var st := _st()
	road_into(st, Transform3D.IDENTITY, rng, left, right, width)
	return _commit(st)


static func road_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		left: Array, right: Array, width: float = 5.0) -> void:
	var n: int = mini(left.size(), right.size())
	if n < 2:
		return
	# A ribbon laid exactly at ground height is coplanar with the terrain and loses the
	# depth test: measured in-engine, no street was visible at 240 m. Lifting it clears
	# the surface without making it float.
	const ROAD_LIFT := 0.02
	# a fifth darker than the old terrain-level palette, so the ribbon separates from the
	# ground it sits on instead of reading as part of it
	var col_a: Color = ROAD_COL_A
	var col_b: Color = ROAD_COL_B
	for i in n - 1:
		var a: Vector3 = left[i]
		var b: Vector3 = left[i + 1]
		var c: Vector3 = right[i + 1]
		var d: Vector3 = right[i]
		if Vector2(b.x - a.x, b.z - a.z).length() < 0.01:
			continue
		var col: Color = col_a if (i % 2 == 0) else col_b
		var al: Vector3 = Vector3(a.x, a.y + ROAD_LIFT, a.z)
		var bl: Vector3 = Vector3(b.x, b.y + ROAD_LIFT, b.z)
		var cl: Vector3 = Vector3(c.x, c.y + ROAD_LIFT, c.z)
		var dl: Vector3 = Vector3(d.x, d.y + ROAD_LIFT, d.z)
		_quad(st, xf * al, xf * bl, xf * cl, xf * dl, col)
		# kerb edges, so the street reads as cut into the hill
		_quad(st, xf * Vector3(al.x, al.y - 0.30, al.z), xf * Vector3(bl.x, bl.y - 0.30, bl.z),
			xf * bl, xf * al, col.darkened(0.25))
		_quad(st, xf * dl, xf * cl, xf * Vector3(cl.x, cl.y - 0.30, cl.z),
			xf * Vector3(dl.x, dl.y - 0.30, dl.z), col.darkened(0.25))


# --------------------------------------------------------------------- breakwater

const BW_ROWS := 2             # stone rows per side of the centreline
const BW_ROW_W_MIN := 0.19     # row width as a fraction of `width`
const BW_ROW_W_MAX := 0.205
const BW_ROW_JITTER := 0.004   # extra width a single stone may add, outward only
const BW_GAP_MIN := 0.03       # clear joints between neighbours, never a hole
const BW_GAP_MAX := 0.06
const BW_BLOCK_LEN := 2.2      # target stone length along the chain
const BW_TURN_MAX := 22.0      # a harder bend gets a corner stone instead
const BW_PAD := 0.52           # corner stone half-size as a fraction of `width`
const BW_PAD_DIAG := 1.41421356
const BW_END_OVERHANG := 0.15  # how far the end stones run past the stations
const BW_JOINT_OVERLAP := 0.015 # the outgoing row starts this far behind the vertex
const BW_CHAMFER_MIN := 3.5    # bends gentler than this need no chamfer
const BW_CHAMFER_STEP := 3.0   # degrees of turn a single stone may take
const BW_CHAMFER_LEN := 2.5    # longest chamfer, in metres, laid across a bend
const BW_MIN_STEP := 0.45      # shortest sub-segment a chamfer may hand to a row


## Rock mole across a harbour mouth: a chain of squared stone blocks laid in rows, with
## a lit crown just above the waterline. `points` runs along the mole in world space; a
## station is a vertex of that polyline, so a short polyline is enough.
static func breakwater(rng: RandomNumberGenerator, points: Array, width: float = 5.4,
		cap_y: float = 0.9) -> ArrayMesh:
	var st := _st()
	breakwater_into(st, Transform3D.IDENTITY, rng, points, width, cap_y)
	return _commit(st)


## Lay a quadratic chamfer across every bend that turns more than BW_CHAMFER_MIN, so
## that no joint asks a single stone to take more than BW_CHAMFER_STEP degrees. Two
## straight faces meeting at an angle open a fan of 2*V*sin(angle) on the outside of the
## turn, V being the stone's distance from the centreline, so the bend has to be spread
## over several stones or the outer lane leaks water. The chamfer bulges towards the
## station it replaces (by 0.5*t*sin(turn/2), a few centimetres on these bends), and a
## bend harder than BW_TURN_MAX is left alone: that one gets a corner stone instead.
static func _bw_chamfer(pts: Array) -> Array:
	var n: int = pts.size()
	if n < 3:
		return pts
	var dirs: Array = []
	var lens: Array = []
	for i in n - 1:
		var d: Vector2 = pts[i + 1] - pts[i]
		lens.append(d.length())
		dirs.append(d / float(lens[i]))
	var out: Array = [pts[0]]
	for i in range(1, n - 1):
		var v: Vector2 = pts[i]
		var d0: Vector2 = dirs[i - 1]
		var d1: Vector2 = dirs[i]
		var turn: float = absf(atan2(d0.x * d1.y - d0.y * d1.x, d0.dot(d1)))
		if turn < deg_to_rad(BW_CHAMFER_MIN) or turn > deg_to_rad(BW_TURN_MAX):
			out.append(v)
			continue
		# both ends of a segment take the same t, so neighbouring chamfers meet exactly
		# on the segment's midpoint and leave no sliver for a row
		var t0: float = minf(BW_CHAMFER_LEN, float(lens[i - 1]) * 0.5)
		var t1: float = minf(BW_CHAMFER_LEN, float(lens[i]) * 0.5)
		var run: float = t0 + t1
		# an odd count keeps the station that the chamfer replaces in the middle of a
		# stone rather than on a joint, so the width is still stone there
		var k: int = clampi(int(ceil(turn / deg_to_rad(BW_CHAMFER_STEP))), 3,
			maxi(3, int(floor(run / BW_MIN_STEP))))
		if k % 2 == 0:
			k += 1
		var pa: Vector2 = v - d0 * t0
		var pb: Vector2 = v + d1 * t1
		for j in k + 1:
			var u: float = float(j) / float(k)
			if k == 3:
				# three pieces: keep the middle one long, the station sits in it
				u = [0.0, 0.3, 0.7, 1.0][j]
			var w0: float = (1.0 - u) * (1.0 - u)
			var w1: float = 2.0 * u * (1.0 - u)
			var w2: float = u * u
			out.append(pa * w0 + v * w1 + pb * w2)
	out.append(pts[n - 1])
	return out


## The mole's plan: one entry per stone as {"center": Vector3, "size": Vector3,
## "angle": float}, the angle being the rotation about the Y axis (positive =
## counter-clockwise seen from above), i.e. Transform3D(Basis(Vector3.UP, angle),
## center). No two stones' footprints (their rotated rectangles in the XZ plane) touch:
## rows are separated by a 3..8 cm seam, neighbours along a row by a 3..6 cm joint, and
## a bend gets a chamfer so no single stone takes more than BW_CHAMFER_STEP degrees of
## turn, and a harder one than that gets a corner stone spanning the width.
## `rng` may be null, in which case the layout is the same on every call.
static func breakwater_layout(points: Array, width: float = 5.4, cap_y: float = 0.9,
		rng: RandomNumberGenerator = null) -> Array:
	var pts: Array = []
	for p in points:
		if p is Vector2 and (pts.is_empty() or (p - pts[pts.size() - 1]).length() > 0.05):
			pts.append(p)
	var n: int = pts.size()
	if n < 2:
		return []
	pts = _bw_chamfer(pts)
	# drop the points a pair of chamfers lets coincide, so no segment is degenerate
	var clean: Array = [pts[0]]
	for p in pts:
		if (p - clean[clean.size() - 1]).length() > 0.02:
			clean.append(p)
	pts = clean
	n = pts.size()
	var r: RandomNumberGenerator = rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.seed = 7717
	var w: float = clampf(width, 3.0, 9.0)
	# Cross-section: two rows per side of the centreline. A row owns a fixed inner edge
	# and grows outward only, so the seams between rows keep their width whatever the
	# per-stone jitter does and the mole keeps its width: 76..85 % of `width` is stone.
	var half_gap: float = 0.5 * r.randf_range(BW_GAP_MIN, BW_GAP_MAX)
	var seam: float = r.randf_range(BW_GAP_MIN, BW_GAP_MAX)
	var bands: Array = []
	var inner: float = half_gap
	for k in BW_ROWS:
		var row_w: float = w * r.randf_range(BW_ROW_W_MIN, BW_ROW_W_MAX)
		# [inner edge, outer bound the joint trim has to clear, drawn row width]
		bands.append([inner, inner + w * (BW_ROW_W_MAX + BW_ROW_JITTER), row_w])
		inner = inner + row_w + w * BW_ROW_JITTER + seam
	var dirs: Array = []
	var lens: Array = []
	for i in n - 1:
		var d: Vector2 = pts[i + 1] - pts[i]
		var l: float = d.length()
		lens.append(l)
		dirs.append(d / l)
	# turn per vertex, and which vertices get a corner stone: where the chain bends
	# harder than BW_TURN_MAX degrees, straight stones cannot continue it without
	# either crossing a face or opening a hole, so one stone spans the bend
	var turn: Array = []
	var pad_s: Array = []
	for i in n:
		turn.append(0.0)
		pad_s.append(0.0)
	for i in range(1, n - 1):
		var a: Vector2 = dirs[i - 1]
		var b: Vector2 = dirs[i]
		var ang: float = atan2(a.x * b.y - a.y * b.x, a.dot(b))
		turn[i] = ang
		if absf(ang) > deg_to_rad(BW_TURN_MAX):
			pad_s[i] = 1.0
	var pad_quad: Array = []
	for i in n:
		pad_quad.append([])
	for i in range(1, n - 1):
		if pad_s[i] <= 0.0:
			continue
		# a corner stone never eats more than 42 % of either segment: its neighbours keep
		# room for their rows, and two corner stones on one segment can never touch
		var cap: float = minf(lens[i - 1], lens[i]) * 0.42
		var s: float = cap / (BW_PAD_DIAG * w * BW_PAD)
		pad_s[i] = s if s >= 0.25 else 0.0
		if pad_s[i] <= 0.0:
			continue
		var pm: Vector2 = dirs[i - 1] + dirs[i]
		if pm.length() < 0.001:
			pm = dirs[i - 1]
		pm = pm.normalized()
		var phs: float = w * BW_PAD * float(pad_s[i])
		var pang: float = atan2(pm.x, pm.y)
		var pax := Vector2(cos(pang), -sin(pang))
		var paz := Vector2(sin(pang), cos(pang))
		var quad: Array = []
		for sc in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
			quad.append(pts[i] + pax * (phs * float(sc[0])) + paz * (phs * float(sc[1])))
		pad_quad[i] = quad
	var out: Array = []
	for i in n - 1:
		var p0: Vector2 = pts[i]
		var d: Vector2 = dirs[i]
		var perp: Vector2 = Vector2(-d.y, d.x)
		var seg_ang: float = atan2(d.x, d.y)
		var seg_len: float = lens[i]
		for side in [1.0, -1.0]:
			for k in BW_ROWS:
				var band: Array = bands[k]
				var u0: float = -BW_JOINT_OVERLAP
				if float(pad_s[i]) > 0.0:
					var r0: Vector2 = _bw_reach(pad_quad[i], p0, d, perp, float(band[0]),
						float(band[1]))
					if r0.x <= r0.y:
						u0 = r0.y + r.randf_range(BW_GAP_MIN, BW_GAP_MAX)
				elif i == 0:
					u0 = -BW_END_OVERHANG
				var u1: float = seg_len + BW_END_OVERHANG
				if float(pad_s[i + 1]) > 0.0:
					var r1: Vector2 = _bw_reach(pad_quad[i + 1], p0, d, perp, float(band[0]),
						float(band[1]))
					if r1.x <= r1.y:
						u1 = r1.x - r.randf_range(BW_GAP_MIN, BW_GAP_MAX)
				elif i + 1 < n - 1:
					u1 = seg_len - _bw_joint_trim(float(turn[i + 1]), float(band[1]),
						r.randf_range(BW_GAP_MIN, BW_GAP_MAX))
				if u1 - u0 < 0.15:
					continue
				out.append_array(_bw_row(p0, d, perp, seg_ang, float(side), band, w, u0, u1,
					cap_y, r))
	for i in range(1, n - 1):
		if float(pad_s[i]) <= 0.0:
			continue
		var m: Vector2 = dirs[i - 1] + dirs[i]
		if m.length() < 0.001:
			m = dirs[i - 1]
		m = m.normalized()
		var hs: float = w * BW_PAD * float(pad_s[i])
		var ptop: float = _bw_top(r, cap_y)
		var pbot: float = _bw_bottom(r)
		out.append({
			"center": Vector3(pts[i].x, (ptop + pbot) * 0.5, pts[i].y),
			"size": Vector3(hs * 2.0, ptop - pbot, hs * 2.0),
			"angle": atan2(m.x, m.y)
		})
	return out


static func breakwater_into(st: SurfaceTool, xf: Transform3D, rng: RandomNumberGenerator,
		points: Array, width: float = 5.4, cap_y: float = 0.9) -> void:
	# the mesh is exactly the layout: one box per planned stone, so the collision-free
	# plan is the geometry that gets drawn
	for b in breakwater_layout(points, width, cap_y, rng):
		var centre: Vector3 = b["center"]
		var size: Vector3 = b["size"]
		var ang: float = b["angle"]
		var col: Color = C_STONE_DARK.lerp(C_STONE_MID, 0.35 + rng.randf() * 0.5)
		# the crown catches the light, the toe stays in the water's shadow
		var crown: Color = col.lightened(0.20) \
			if centre.y + size.y * 0.5 > cap_y else col
		box(st, xf * Transform3D(Basis(Vector3.UP, ang), centre), Vector3.ZERO, size, col, crown)


## How far a row has to stop short of a bend so that its last stone, which keeps the
## incoming angle, cannot swing into the first stone of the next segment. The outgoing
## row starts BW_JOINT_OVERLAP behind the vertex, and trim*cos(ang) exceeds
## outer*|sin(ang)| by the randomised gap, so the two are separated along the axis of
## the new segment.
static func _bw_joint_trim(ang: float, outer: float, gap: float) -> float:
	var c: float = cos(ang)
	if c < 0.2:
		return outer * 2.0 + gap
	return (outer * absf(sin(ang)) + gap) / c


## How far a corner stone reaches along a segment inside the lateral band [vlo, vhi]:
## the smallest and largest position along the segment of the part of the stone that
## lies in that band, measured from `origin` in the (dir, perp) frame. A row that ends
## before the small one (or starts after the large one) cannot touch the stone, because
## the row never leaves its band.
static func _bw_reach(quad: Array, origin: Vector2, dir: Vector2, perp: Vector2,
		vlo: float, vhi: float) -> Vector2:
	var poly: Array = []
	for c in quad:
		var rel: Vector2 = (c as Vector2) - origin
		poly.append(Vector2(rel.dot(dir), rel.dot(perp)))
	var lo: float = INF
	var hi: float = -INF
	for p in poly:
		var q: Vector2 = p
		if q.y >= vlo and q.y <= vhi:
			lo = minf(lo, q.x)
			hi = maxf(hi, q.x)
	for i in poly.size():
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % poly.size()]
		for edge in [vlo, vhi]:
			var e: float = float(edge)
			if (a.y < e and b.y > e) or (a.y > e and b.y < e):
				var t: float = (e - a.y) / (b.y - a.y)
				var x: float = a.x + (b.x - a.x) * t
				lo = minf(lo, x)
				hi = maxf(hi, x)
	return Vector2(lo, hi)


## One stone row on one side of one segment: blocks of random length laid end to end
## over [u0, u1] with a clear joint between them. Every stone of a row carries the
## segment's angle, so the joints are exact and no stone reaches into its neighbour.
static func _bw_row(p0: Vector2, d: Vector2, perp: Vector2, seg_ang: float, side: float,
		band: Array, w: float, u0: float, u1: float, cap_y: float,
		r: RandomNumberGenerator) -> Array:
	var out: Array = []
	var span: float = u1 - u0
	var cnt: int = maxi(1, int(round(span / BW_BLOCK_LEN)))
	while cnt > 1 and (span - float(cnt - 1) * BW_GAP_MAX) / float(cnt) < 0.7:
		cnt -= 1
	var gaps: Array = []
	var gsum: float = 0.0
	for c in cnt - 1:
		var g: float = r.randf_range(BW_GAP_MIN, BW_GAP_MAX)
		gaps.append(g)
		gsum += g
	var wts: Array = []
	var wsum: float = 0.0
	for c in cnt:
		var wv: float = r.randf_range(0.78, 1.22)
		wts.append(wv)
		wsum += wv
	var avail: float = span - gsum
	var cursor: float = u0
	for c in cnt:
		var bl: float = avail * float(wts[c]) / wsum
		var bx: float = float(band[2]) + w * r.randf_range(0.0, BW_ROW_JITTER)
		var lane: float = float(band[0]) + bx * 0.5
		var u: float = cursor + bl * 0.5
		var top: float = _bw_top(r, cap_y)
		var bottom: float = _bw_bottom(r)
		out.append({
			"center": Vector3(p0.x + d.x * u + perp.x * lane * side, (top + bottom) * 0.5,
				p0.y + d.y * u + perp.y * lane * side),
			"size": Vector3(bx, top - bottom, bl),
			"angle": seg_ang
		})
		cursor += bl
		if c < cnt - 1:
			cursor += float(gaps[c])
	return out


static func _bw_top(r: RandomNumberGenerator, cap_y: float) -> float:
	return cap_y + maxf(r.randf_range(-0.16, 0.34), 0.02)


static func _bw_bottom(r: RandomNumberGenerator) -> float:
	return -2.6 - r.randf_range(0.0, 1.2)


# ------------------------------------------------------------------------- smoke

## One horizontal quad per chimney puff, baked at `anchor` (never degenerate: a surface
## whose vertices all coincide is dropped by the renderer). UV carries the quad corner so
## the fragment can soften the edge, UV2 carries (phase, radius) so the additive smoke
## shader in port_town.gd can lift, drift and fade the puffs from TIME alone: no per-frame
## CPU, no node, one extra draw call.
static func smoke_puff(st: SurfaceTool, anchor: Vector3, phase: float, radius: float,
		alpha: float = 1.0) -> void:
	var r: float = maxf(radius, 0.4)
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for idx in [0, 1, 2, 0, 2, 3]:
		var c: Vector2 = corners[idx]
		st.set_uv(Vector2(c.x * 0.5 + 0.5, c.y * 0.5 + 0.5))
		st.set_uv2(Vector2(phase, r))
		st.set_color(Color(1, 1, 1, alpha))
		st.add_vertex(anchor + Vector3(c.x * r, 0.0, c.y * r))
