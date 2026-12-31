extends SceneTree
## Probe: harbour layout numbers for the real world (breakwater length, quay length,
## whether the mole touches land). Read-only, prints one line per port.
##
## Run: godot --headless --path . --script tools/probe_ports.gd

const WorldGen = preload("res://scripts/world/world_gen.gd")
const CityGen = preload("res://scripts/render/city_gen.gd")

var _wg = null


func _initialize() -> void:
	call_deferred("_run")


func _land_at(p: Vector2) -> float:
	return _wg.height(p.x, p.y)


func _len(poly: Array) -> float:
	var t: float = 0.0
	for i in range(1, poly.size()):
		t += poly[i].distance_to(poly[i - 1])
	return t


func _run() -> void:
	for seed_value in [12345, 777, 4242]:
		_wg = WorldGen.new(seed_value)
		for ci in range(-4, 5):
			for cj in range(-4, 5):
				_wg.chunk_features(ci, cj)
		var ports: Array = _wg.ports()
		print("SEED %d  ports=%d" % [seed_value, ports.size()])
		for p in ports:
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(String(p["id"])) + 17
			var dir: Vector2 = _wg.nearest_land(p["pos"].x, p["pos"].y, 700.0) - Vector2(p["pos"])
			var pl: Dictionary = CityGen.plan(rng, p, dir.normalized(), Callable(self, "_land_at"))
			var line: Array = pl.get("quay_line", [])
			var bw: Array = pl.get("breakwater", [])
			var bw_land: int = 0
			for q in bw:
				if _wg.height(q.x, q.y) > -1.0:
					bw_land += 1
			var map_len: float = _len(line)
			var bw_len: float = _len(bw)
			var points: String = ""
			if bw.size() > 0:
				points = "(%.0f,%.0f)->(%.0f,%.0f)" % [bw[0].x, bw[0].y, bw[bw.size() - 1].x, bw[bw.size() - 1].y]
			print("  %-14s %-8s tier=%d  plots=%2d quay=%5.1f m (%2d pts)  breakwater=%5.1f m (%2d pts, %d near-land) %s" % [
				String(p["name"]), String(p["type"]), int(p["size"]), int(pl.get("count", 0)), map_len, line.size(),
				bw_len, bw.size(), bw_land, points])
	quit(0)
