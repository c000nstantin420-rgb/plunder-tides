extends RefCounted
## Procedural low-poly crew figure from a crew `look` dict (round 10 art contract).
## One ArrayMesh per distinct look, cached. No nodes, no autoloads.

static var _cache: Dictionary = {}

static func build(look: Dictionary) -> Dictionary:
	var key: String = str(look.get("gender", "m")) + "|" + str(look.get("skin", "#c8946a")) + "|" + \
		str(look.get("hair", "#3a2418")) + "|" + str(look.get("hair_style", "short")) + "|" + \
		str(look.get("beard", 0.0)) + "|" + str(look.get("hat", "none")) + "|" + \
		str(look.get("shirt", "#7a3b2e")) + "|" + str(look.get("pants", "#2b2b2b")) + "|" + \
		str(look.get("height", 1.0)) + "|" + str(look.get("build", 1.0))
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var skin: Color = _col(look.get("skin", "#c8946a"))
	var hair: Color = _col(look.get("hair", "#3a2418"))
	var shirt: Color = _col(look.get("shirt", "#7a3b2e"))
	var pants: Color = _col(look.get("pants", "#2b2b2b"))
	var hs: float = float(look.get("height", 1.0))
	var bs: float = float(look.get("build", 1.0))
	var fh: float = 0.115 * hs          # head half size
	var sh: float = 0.16 * hs * bs      # shoulder half width
	var hip: float = 0.13 * hs * bs
	var leg_y0: float = 0.0
	var leg_h: float = 0.42 * hs
	# legs
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * 0.075 * hs * bs, leg_y0 + leg_h * 0.5, 0.0), Vector3(0.10 * hs, leg_h, 0.11), pants)
	# torso: two stacked boxes, tapering to the shoulders
	_box(st, Vector3(0.0, leg_h + 0.14 * hs, 0.0), Vector3(hip * 2.0 * 0.82, 0.30 * hs, 0.15 * hs), shirt)
	_box(st, Vector3(0.0, leg_h + 0.34 * hs, 0.0), Vector3(sh * 2.0, 0.14 * hs, 0.16 * hs), shirt)
	# arms
	for sx in [-1.0, 1.0]:
		_box(st, Vector3(sx * (sh + 0.035), leg_h + 0.20 * hs, 0.0), Vector3(0.075 * hs, 0.34 * hs, 0.08 * hs), skin if _sleeveless(look) else shirt)
	# neck + head
	_box(st, Vector3(0.0, leg_h + 0.43 * hs, 0.0), Vector3(0.06 * hs, 0.05 * hs, 0.06 * hs), skin)
	_box(st, Vector3(0.0, leg_h + 0.52 * hs, 0.0), Vector3(0.17 * hs, 0.17 * hs, 0.17 * hs), skin)
	# hair / hat
	var hat: String = String(look.get("hat", "none"))
	var head_top: float = leg_h + 0.61 * hs
	if hat == "bandana":
		_box(st, Vector3(0.0, head_top - 0.005, 0.0), Vector3(0.19 * hs, 0.05 * hs, 0.19 * hs), hair)
	elif hat == "cap":
		_box(st, Vector3(0.0, head_top + 0.01, 0.0), Vector3(0.18 * hs, 0.05 * hs, 0.18 * hs), pants)
	elif hat == "tricorn":
		_box(st, Vector3(0.0, head_top + 0.02, 0.0), Vector3(0.30 * hs, 0.035 * hs, 0.20 * hs), Color(0.12, 0.10, 0.09))
		_box(st, Vector3(0.0, head_top + 0.045, 0.0), Vector3(0.16 * hs, 0.03 * hs, 0.14 * hs), Color(0.12, 0.10, 0.09))
	elif hat == "captain":
		_box(st, Vector3(0.0, head_top + 0.02, 0.0), Vector3(0.28 * hs, 0.04 * hs, 0.22 * hs), Color(0.14, 0.11, 0.08))
		_box(st, Vector3(0.0, head_top + 0.06, 0.0), Vector3(0.15 * hs, 0.05 * hs, 0.13 * hs), Color(0.14, 0.11, 0.08))
		_box(st, Vector3(0.0, head_top + 0.035, 0.10), Vector3(0.10 * hs, 0.03 * hs, 0.02 * hs), Color(0.80, 0.66, 0.28))
	elif hat == "hood":
		_box(st, Vector3(0.0, head_top - 0.01, -0.01), Vector3(0.21 * hs, 0.14 * hs, 0.21 * hs), shirt)
	else:
		var style: String = String(look.get("hair_style", "short"))
		if style == "shaved":
			pass
		elif style == "bun":
			_box(st, Vector3(0.0, head_top - 0.01, 0.0), Vector3(0.18 * hs, 0.05 * hs, 0.18 * hs), hair)
			_box(st, Vector3(0.0, head_top + 0.01, -0.11 * hs), Vector3(0.08 * hs, 0.08 * hs, 0.08 * hs), hair)
		elif style == "braid":
			_box(st, Vector3(0.0, head_top - 0.01, 0.0), Vector3(0.18 * hs, 0.05 * hs, 0.18 * hs), hair)
			_box(st, Vector3(0.0, head_top - 0.12 * hs, -0.10 * hs), Vector3(0.06 * hs, 0.22 * hs, 0.06 * hs), hair)
		elif style == "long":
			_box(st, Vector3(0.0, head_top - 0.02, 0.0), Vector3(0.19 * hs, 0.06 * hs, 0.19 * hs), hair)
			_box(st, Vector3(0.0, head_top - 0.16 * hs, -0.09 * hs), Vector3(0.17 * hs, 0.24 * hs, 0.05 * hs), hair)
		elif style == "dreads":
			_box(st, Vector3(0.0, head_top - 0.01, 0.0), Vector3(0.19 * hs, 0.06 * hs, 0.19 * hs), hair)
			for i in 4:
				var ox: float = -0.07 * hs + i * 0.045 * hs
				_box(st, Vector3(ox, head_top - 0.14 * hs, -0.10 * hs), Vector3(0.03 * hs, 0.22 * hs, 0.04 * hs), hair)
		else:
			_box(st, Vector3(0.0, head_top - 0.01, -0.01), Vector3(0.185 * hs, 0.06 * hs, 0.185 * hs), hair)
	# beard: a wedge in front of the chin
	var beard: float = float(look.get("beard", 0.0))
	if beard > 0.25:
		_box(st, Vector3(0.0, leg_h + 0.45 * hs, 0.075 * hs), Vector3(0.15 * hs * beard + 0.06, 0.10 * hs * beard, 0.05 * hs), hair)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	var res: Dictionary = {"mesh": mesh, "height": leg_h + 0.62 * hs}
	_cache[key] = res
	return res

static func _sleeveless(look: Dictionary) -> bool:
	return String(look.get("shirt", "")) == "none"

static func _col(v) -> Color:
	var s: String = String(v)
	if s.begins_with("#"):
		return Color.html(s)
	return Color(0.75, 0.55, 0.42)

static func _box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	var h: Vector3 = size * 0.5
	var p: Array = [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
		Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
	var faces: Array = [[4, 5, 6, 7], [1, 0, 3, 2], [0, 4, 7, 3], [5, 1, 2, 6], [3, 7, 6, 2], [0, 1, 5, 4]]
	for f in faces:
		var a: Vector3 = center + p[f[0]]
		var b: Vector3 = center + p[f[1]]
		var c: Vector3 = center + p[f[2]]
		var d: Vector3 = center + p[f[3]]
		for v in [a, b, c, a, c, d]:
			st.set_color(col)
			st.add_vertex(v)

const _SKINS := ["#f0c9a0", "#e0b088", "#c8946a", "#a8703f", "#7a4c2c", "#5a3620"]
const _HAIRS := ["#1d1512", "#3a2418", "#5a3a22", "#8a6a3a", "#b89a68", "#2a2a2a", "#6a4a2a"]
const _SHIRTS := ["#7a3b2e", "#3e4a5c", "#4c5a3a", "#6a5a3a", "#8a7a5a", "#553a52", "#2f4f52", "#7a5a2a"]
const _PANTS := ["#2b2b2b", "#3a3228", "#232a33", "#3b3b33"]
const _STYLES := ["short", "long", "braid", "bun", "shaved", "dreads", "topknot"]
const _HATS := ["none", "bandana", "cap", "tricorn", "none", "bandana"]

static func sample_look(index: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 90001 + index * 137
	var female: bool = index % 2 == 1
	var beard: float = 0.0
	if not female and rng.randf() < 0.45:
		beard = rng.randf_range(0.4, 1.0)
	return {
		"gender": "f" if female else "m",
		"skin": _SKINS[rng.randi_range(0, _SKINS.size() - 1)],
		"hair": _HAIRS[rng.randi_range(0, _HAIRS.size() - 1)],
		"hair_style": _STYLES[rng.randi_range(0, _STYLES.size() - 1)],
		"beard": beard,
		"hat": _HATS[rng.randi_range(0, _HATS.size() - 1)],
		"shirt": _SHIRTS[rng.randi_range(0, _SHIRTS.size() - 1)],
		"pants": _PANTS[rng.randi_range(0, _PANTS.size() - 1)],
		"height": rng.randf_range(0.92, 1.12) if not female else rng.randf_range(0.88, 1.04),
		"build": rng.randf_range(0.88, 1.18),
	}

static func figure_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
