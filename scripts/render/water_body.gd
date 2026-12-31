extends MeshInstance3D
## Infinite water sheet: camera-following grid; the vertex colour carries the ocean
## data the shader needs, so it costs no texture lookups and no extra probes.
##
##   R = depth        0 at the waterline .. 1 at 18 m of water
##   G = shore band   1 within 1 m of the waterline, 0 by 25 m  (surf zone)
##   B = streak seed  0..1, varies along the coast so wind foam lanes do not repeat
##
## The grid is (cell + 1)^2 vertices, indexed, rebuilt only when the focus moves far
## enough (size * 0.22), so it costs nothing per frame. `world.height()` is called
## once per grid vertex and nothing else — no extra probes.

const DEPTH_METRES: float = 18.0     # R = 1 at this depth
const SHORE_FULL_METRES: float = 1.0 # G = 1 up to here from the waterline
const SHORE_ZERO_METRES: float = 25.0 # G = 0 from here out

var world = null
var cell: int = 128
var size: float = 420.0
var wind_speed: float = 10.0
var wind_dir: Vector2 = Vector2(0.94, 0.34)
var _center: Vector2 = Vector2(1e9, 1e9)
var _mat: ShaderMaterial


func setup(p_world, p_size: float = 420.0, p_cell: int = 128) -> void:
	world = p_world
	size = p_size
	cell = p_cell
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://scripts/render/water.gdshader")
	material_override = _mat
	extra_cull_margin = 9999.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_wind(wind_speed, wind_dir)
	rebuild(Vector2.ZERO)


func set_focus(p: Vector2) -> void:
	if p.distance_to(_center) > size * 0.22:
		rebuild(p)


## Weather hook: main.gd (or anything with a wind reading) pushes speed in m/s and
## the direction the wind blows towards. Mirrors ocean.gd's wind_scale() on the GPU.
func set_wind(speed: float, dir: Vector2) -> void:
	wind_speed = speed
	var d: Vector2 = dir
	if d.length_squared() < 1.0e-6:
		d = Vector2(0.94, 0.34)
	wind_dir = d.normalized()
	if _mat != null:
		_mat.set_shader_parameter("wind_speed", wind_speed)
		_mat.set_shader_parameter("wind_dir", wind_dir)


## Wave clock in seconds: passed to the shader as `time`. While nothing calls this
## (time stays 0) the shader animates from TIME, so the sea is never frozen.
func set_wave_time(t: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("time", t)


## Spatial seed for the wind foam lanes, 0..1. Two incommensurate waves give a
## pattern that does not look striped at any zoom.
func _streak_seed(x: float, z: float) -> float:
	var s: float = sin(x * 0.061 + z * 0.043) + 0.6 * sin(z * 0.117 - x * 0.037 + 1.7)
	return clampf(0.5 + 0.25 * s, 0.0, 1.0)


func rebuild(center: Vector2) -> void:
	_center = center
	var n: int = cell
	var step: float = size / float(n)
	var row: int = n + 1
	var count: int = row * row
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(count)
	cols.resize(count)
	for j in row:
		var wz: float = center.y - size * 0.5 + j * step
		for i in row:
			var wx: float = center.x - size * 0.5 + i * step
			var h: float = 0.0
			if world != null:
				h = world.height(wx, wz)
			var depth: float = clampf(-h / DEPTH_METRES, 0.0, 1.0)
			# 1 at the waterline, flat for the first metre, 0 by 25 m of water
			var below: float = maxf(-h, 0.0)
			var shore: float = 1.0 - smoothstep(SHORE_FULL_METRES, SHORE_ZERO_METRES, below)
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
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _mat)
	self.mesh = mesh
