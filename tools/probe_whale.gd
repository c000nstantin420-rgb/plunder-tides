extends SceneTree
## Dump one built whale to JSON for numeric inspection (no rendering).
## usage: godot --headless --path . --script tools/probe_whale.gd -- <out.json> [seed]

const Whale = preload("res://scripts/render/whale.gd")

var passes: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _mesh_dict(mesh: ArrayMesh) -> Dictionary:
	var d := {"v": [], "n": [], "c": []}
	if mesh == null or mesh.get_surface_count() == 0:
		return d
	var arr: Array = mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	for i in vs.size():
		d["v"].append([vs[i].x, vs[i].y, vs[i].z])
		d["n"].append([ns[i].x, ns[i].y, ns[i].z])
		var c: Color = cs[i]
		d["c"].append([c.r, c.g, c.b, c.a])
	return d


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var path: String = args[0] if args.size() > 0 else "/tmp/whale.json"
	var sd: int = int(args[1]) if args.size() > 1 else 3
	var w: Dictionary = Whale.build(sd)
	var parts: Array = []
	for p in w["parts"]:
		var pd: Dictionary = p
		parts.append({
			"name": String(pd["name"]),
			"offset": [(pd["offset"] as Vector3).x, (pd["offset"] as Vector3).y,
				(pd["offset"] as Vector3).z],
			"phase": float(pd["phase"]), "amp": float(pd["amp"]),
			"speed": float(pd["speed"]), "hz": float(pd["hz"]),
			"mesh": _mesh_dict(pd["mesh"]),
			"aabb": _aabb(pd["mesh"] as ArrayMesh),
		})
	var out := {
		"length": float(w["length"]),
		"jaw_length": float(w["jaw_length"]),
		"humps": int(w["humps"]),
		"tubercles": int(w["tubercles"]),
		"pleats": int(w["pleats"]),
		"fluke_hz": float(w["fluke_hz"]),
		"radius_max": float(w["radius_max"]),
		"bump_apex": float(w["bump_apex"]),
		"head_top": float(w["head_top"]),
		"verts": int(w["verts"]),
		"tris": int(w["tris"]),
		"spine": _spine_json(w["spine"]),
		"colors": w["colors"],
		"body": _mesh_dict(w["mesh"]),
		"body_aabb": _aabb(w["mesh"]),
		"parts": parts,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("WROTE ", path, " verts=", w["verts"], " len=", w["length"])
	quit(0)


func _aabb(mesh: ArrayMesh) -> Array:
	var b: AABB = mesh.get_aabb()
	return [b.position.x, b.position.y, b.position.z, b.size.x, b.size.y, b.size.z]


func _spine_json(spine: Array) -> Array:
	var out: Array = []
	for st in spine:
		var d: Dictionary = st
		var p: Vector3 = d["p"]
		out.append({
			"p": [p.x, p.y, p.z], "r": float(d["r"]), "t": float(d["t"]),
			"hump": float(d["hump"]), "top": float(d["top"]),
			"bottom": float(d["bottom"]),
		})
	return out
