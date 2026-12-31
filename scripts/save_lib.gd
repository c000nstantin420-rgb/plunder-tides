extends RefCounted
## Pure JSON save helpers. Vector2 is encoded as {"v2": [x, y]} so snapshots survive a roundtrip.
## No autoload access: tests preload this file directly.

static func encode(v):
	if v is Vector2:
		return {"v2": [v.x, v.y]}
	if v is Dictionary:
		var d: Dictionary = {}
		for k in v.keys():
			d[String(k)] = encode(v[k])
		return d
	if v is Array:
		var a: Array = []
		for it in v:
			a.append(encode(it))
		return a
	return v

static func decode(v):
	if v is Dictionary:
		if v.has("v2") and v.size() == 1:
			var arr = v["v2"]
			return Vector2(float(arr[0]), float(arr[1]))
		var d: Dictionary = {}
		for k in v.keys():
			d[String(k)] = decode(v[k])
		return d
	if v is Array:
		var a: Array = []
		for it in v:
			a.append(decode(it))
		return a
	return v

static func write_json(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(encode(data), "\t"))
	f.close()
	return true

static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if parsed == null or not (parsed is Dictionary):
		return {}
	return decode(parsed)
