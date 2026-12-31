extends MeshInstance3D
## Foam wake ribbon: a triangle strip of aged points behind the ship.
## Vertex colour alpha carries the fade (see wake.gdshader).

const LIFETIME := 2.8
const WIDTH := 2.4
const SPREAD := 5.2

var points: Array = []          # {p: Vector2, age: float}
var _last := Vector2(9999, 9999)
var _min_dist := 1.4

func _ready() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/render/wake.gdshader")
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4096.0

func push(pos: Vector2, speed: float) -> void:
	if speed < 0.4:
		return
	if pos.distance_to(_last) < _min_dist:
		return
	_last = pos
	points.append({"p": pos, "age": 0.0})
	if points.size() > 90:
		points.pop_front()
	_rebuild()

func tick(delta: float) -> void:
	if points.is_empty():
		return
	var alive: Array = []
	for pt in points:
		pt["age"] = float(pt["age"]) + delta
		if float(pt["age"]) < LIFETIME:
			alive.append(pt)
	if alive.size() != points.size():
		points = alive
		if points.size() > 1:
			_last = points[points.size() - 1]["p"]
	_rebuild()

func _rebuild() -> void:
	var n: int = points.size()
	if n < 2:
		mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows: Array = []      # [left, right, alpha]
	for i in n:
		var p: Vector2 = points[i]["p"]
		var age: float = points[i]["age"]
		var nxt: Vector2 = points[mini(i + 1, n - 1)]["p"]
		var prv: Vector2 = points[maxi(i - 1, 0)]["p"]
		var dir: Vector2 = (nxt - prv)
		if dir.length() < 0.001:
			dir = Vector2(0, 1)
		dir = dir.normalized()
		var side := Vector2(-dir.y, dir.x)
		var w: float = WIDTH + float(age) * SPREAD * 0.5
		var a: float = pow(1.0 - float(age) / LIFETIME, 1.4) * 0.9
		rows.append([Vector3(p.x - side.x * w, 1.5, p.y - side.y * w),
		Vector3(p.x + side.x * w, 1.5, p.y + side.y * w), a])
	for i in n - 1:
		var a0: Vector3 = rows[i][0]
		var b0: Vector3 = rows[i][1]
		var a1: Vector3 = rows[i + 1][0]
		var b1: Vector3 = rows[i + 1][1]
		var al0: float = rows[i][2]
		var al1: float = rows[i + 1][2]
		# quads fade at the edges by alternating brightness
		var c0: Color = Color(0.92, 0.97, 0.97, al0)
		var c1: Color = Color(0.92, 0.97, 0.97, al1)
		for v in [[a0, c0], [b0, c0], [b1, c1], [a0, c0], [b1, c1], [a1, c1]]:
			st.set_color(v[1])
			st.add_vertex(v[0])
	mesh = st.commit()

func clear() -> void:
	points.clear()
	mesh = null
