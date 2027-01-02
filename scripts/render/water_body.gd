extends MeshInstance3D
## Infinite water sheet: camera-following grid; the vertex colour carries the ocean
## data the shader needs, so it costs no texture lookups and no extra probes.
##
##   R = depth        0 at the waterline .. 1 at 18 m of water
##   G = shore band   ocean.shore_band(depth): 1 at the waterline, 0 by 6 m
##   B = streak seed  0..1, varies along the coast so wind foam lanes do not repeat
##
## The grid is (cell + 1)^2 vertices, indexed, rebuilt only when the focus moves far
## enough (size * 0.22), so it costs nothing per frame. `world.height()` is called
## once per grid vertex and nothing else — no extra probes.
##
## Weather hooks: set_wind(speed, dir) (amplitude scale + wind-aligned chop),
## set_wave_time(t) (wave clock) and set_sun(azimuth_deg, elevation_deg) (the
## sun the specular glint follows).

const Ocean = preload("res://scripts/render/ocean.gd")

const DEPTH_METRES: float = 18.0     # R = 1 at this depth
## The fine zone the game is played in, in cells across the sheet: 420 / 128 = 3.28 m.
## `rebuild()` keeps exactly this spacing at the centre — where the ship, the wake,
## the whitecap measurements and every foam pixel live — and lets the cells grow
## towards the rim, which is only ever seen hazed and sub-pixel (the vertex shader
## already fades the 4.2 m octave out by 210 m and the chop by 175 m). Uniform
## 128 x 128 = 16641 verts / 32768 tris; graded 88 x 88 = 7921 / 15488 with the same
## centre step, so 52 % of the sheet's vertex work buys a rim nobody looks at.
const CENTRE_CELLS: int = 128
## Distance from the focus, in fine cells, a rebuild has to move before the sheet is
## re-laid. Unchanged from the shipped value (size * 0.22 at 420 m = 92.4 m).
const REBUILD_FRACTION: float = 0.22

var world = null
var cell: int = 88
var size: float = 420.0
## metres between two vertices on the sheet's centreline (size / CENTRE_CELLS)
var centre_step: float = 3.28125
## 1.0 = a uniform grid (the old sheet), smaller = the cells grow towards the rim.
## Derived from `cell` so that the centre step is ALWAYS centre_step: grade = cell/128.
var grade: float = 0.6875
var wind_speed: float = 10.0
var wind_dir: Vector2 = Vector2(0.94, 0.34)
var sun_azimuth: float = Ocean.SUN_AZIMUTH
var sun_elevation: float = Ocean.SUN_ELEVATION
var _center: Vector2 = Vector2(1e9, 1e9)
var _mat: ShaderMaterial
## grid-line offsets in fine cells (see _build_lines)
var _line_cells: PackedInt32Array = PackedInt32Array()
## the sheet is rebuilt in place: one ArrayMesh, surfaces replaced, so the renderer
## never sees a new resource per rebuild (the old code allocated one each time)
var _mesh: ArrayMesh = null
## The height cache: absolute lattice cell -> world.height() at that cell. `world.height()`
## is 12 us per call, so the old rebuild re-sampled all 16641 of them (measured 241 ms)
## every 92 m of travel — a visible stutter. The sheet's vertices sit on a fixed global
## lattice (see _build_lines), so a rebuild only ever needs the band it gained: the
## overlap is looked up instead of re-sampled.
var _hc: Dictionary = {}
const _HC_MAX: int = 150000


func setup(p_world, p_size: float = 420.0, p_cell: int = 88) -> void:
	world = p_world
	size = p_size
	# past CENTRE_CELLS the grid lines are closer than the lattice step, so snapping
	# them to it would fold lines together; 128 is the uniform grid and the top end
	cell = clampi(p_cell, 8, CENTRE_CELLS)
	centre_step = size / float(CENTRE_CELLS)
	# the centre step is fixed, so the only free parameter is how fast the cells grow
	grade = clampf(centre_step * float(cell) / size, 0.10, 1.0)
	_build_lines()
	# a new world means new heights: the cache is keyed on the lattice, not on the
	# world, so it has to go
	_hc.clear()
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://scripts/render/water.gdshader")
	material_override = _mat
	extra_cull_margin = 9999.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_sun(sun_azimuth, sun_elevation)
	set_wind(wind_speed, wind_dir)
	rebuild(Vector2.ZERO)


## Grid-line offsets, in fine cells, for the current size / cell / grade.
##
## The offset of line `i` is `0.5 * size * (grade * u + (1 - grade) * u^3)` with
## `u = -1 + 2i/n`: linear (and therefore exactly the old uniform spacing) at the
## centre, growing to `(3 - 2 * grade)` times that spacing at the rim. Every line is
## then SNAPPED to the fine lattice, so every vertex of every rebuild lands on the
## same global `centre_step` lattice and the height cache is exact rather than
## approximate.
##
## Monotonic and duplicate-free, and symmetric: cells[0] == -cells[-1] == the half
## sheet in cells.
func _build_lines() -> void:
	var n: int = cell
	_line_cells.resize(n + 1)
	for i in n + 1:
		var u: float = -1.0 + 2.0 * float(i) / float(n)
		var off: float = 0.5 * size * (grade * u + (1.0 - grade) * u * u * u)
		_line_cells[i] = roundi(off / centre_step)
	# snapping must never fold two lines together: nudge a duplicate outwards
	for i in range(1, n + 1):
		if _line_cells[i] <= _line_cells[i - 1]:
			_line_cells[i] = _line_cells[i - 1] + 1


func set_focus(p: Vector2) -> void:
	if p.distance_to(_center) > size * 0.22:
		rebuild(p)


## Weather hook: main.gd (or anything with a wind reading) pushes speed in m/s and
## the direction the wind blows towards. Mirrors ocean.gd's wind_scale() on the
## GPU; the same reading drives the wind-aligned chop train and the foam cover.
func set_wind(speed: float, dir: Vector2) -> void:
	wind_speed = speed
	var d: Vector2 = dir
	if d.length_squared() < 1.0e-6:
		d = Ocean.DEFAULT_DIR
	wind_dir = d.normalized()
	if _mat != null:
		_mat.set_shader_parameter("wind_speed", wind_speed)
		_mat.set_shader_parameter("wind_dir", wind_dir)


## Wave clock in seconds: passed to the shader as `time`. While nothing calls this
## (time stays 0) the shader animates from TIME, so the sea is never frozen.
func set_wave_time(t: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("time", t)


## Sun placement in degrees: azimuth clockwise from north (-z), elevation above the
## horizon. Pushes the direction *towards* the sun into the shader's light_dir, so
## the specular glint follows set_sun() instead of a hard-coded vector. Nonsense
## values fall back to the golden-hour rig rather than poisoning the uniform.
func set_sun(azimuth_deg: float, elevation_deg: float) -> void:
	var az: float = azimuth_deg if is_finite(azimuth_deg) else Ocean.SUN_AZIMUTH
	var el: float = elevation_deg if is_finite(elevation_deg) else Ocean.SUN_ELEVATION
	sun_azimuth = az
	sun_elevation = clampf(el, 0.0, 89.0)
	if _mat != null:
		_mat.set_shader_parameter("light_dir", Ocean.sun_vector(sun_azimuth, sun_elevation))


## Spatial seed for the wind foam lanes, 0..1. Two incommensurate waves give a
## pattern that does not look striped at any zoom.
func _streak_seed(x: float, z: float) -> float:
	var s: float = sin(x * 0.061 + z * 0.043) + 0.6 * sin(z * 0.117 - x * 0.037 + 1.7)
	return clampf(0.5 + 0.25 * s, 0.0, 1.0)


func rebuild(center: Vector2) -> void:
	# Snap the sheet to the fine lattice, so every vertex of every rebuild sits on the
	# same global 3.28 m lattice and the height cache below is exact.
	center = Vector2(roundf(center.x / centre_step) * centre_step,
		roundf(center.y / centre_step) * centre_step)
	_center = center
	var n: int = cell
	var row: int = n + 1
	var count: int = row * row
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(count)
	cols.resize(count)
	var cell_xy := Vector2i(roundi(center.x / centre_step), roundi(center.y / centre_step))
	var hc: Dictionary = _hc
	if hc.size() > _HC_MAX:
		# 150k cells is ~12 MB; past that (a long voyage) start over rather than let the
		# cache grow without bound. Costs one cold rebuild after ~40 sheet moves.
		hc.clear()
	var has_world: bool = world != null
	for j in row:
		var lc_z: int = _line_cells[j]
		var wz: float = center.y + float(lc_z) * centre_step
		var cz: int = cell_xy.y + lc_z
		for i in row:
			var lc_x: int = _line_cells[i]
			var wx: float = center.x + float(lc_x) * centre_step
			var h: float = 0.0
			if has_world:
				var key := Vector2i(cell_xy.x + lc_x, cz)
				if hc.has(key):
					h = hc[key]
				else:
					h = world.height(wx, wz)
					hc[key] = h
			var depth: float = clampf(-h / DEPTH_METRES, 0.0, 1.0)
			# surf band: 1 at the waterline, 0 at 6 m of water (ocean.shore_band)
			var shore: float = Ocean.shore_band(maxf(-h, 0.0))
			var k: int = j * row + i
			verts[k] = Vector3(wx, 0.0, wz)
			cols[k] = Color(depth, shore, _streak_seed(wx, wz), 1.0)
	var indices := PackedInt32Array()
	indices.resize(n * n * 6)
	var w: int = 0
	for j in n:
		for i in n:
			var a: int = j * row + i
			var b: int = a + row        # +z
			var c: int = a + 1          # +x
			var d: int = c + row
			indices[w] = a
			indices[w + 1] = b
			indices[w + 2] = c
			indices[w + 3] = c
			indices[w + 4] = b
			indices[w + 5] = d
			w += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = indices
	if _mesh == null:
		_mesh = ArrayMesh.new()
	else:
		_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh.surface_set_material(0, _mat)
	self.mesh = _mesh
