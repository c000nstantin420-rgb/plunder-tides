extends SceneTree
## Probe: run the real city_gen breakwater polylines through Buildings.breakwater_layout
## and measure pairwise XZ footprint penetration + inter-block gaps.

const Buildings = preload("res://scripts/render/buildings.gd")

func _initialize() -> void:
	call_deferred("_run")

func _obb(center: Vector3, size: Vector3, ang: float) -> Dictionary:
	return {"c": Vector2(center.x, center.z), "h": Vector2(size.x * 0.5, size.z * 0.5), "a": ang}

func _axes(o: Dictionary) -> Array:
	var a: float = float(o["a"])
	var u: Vector2 = Vector2(cos(a), -sin(a))
	var v: Vector2 = Vector2(sin(a), cos(a))
	return [u, v]

func _proj(o: Dictionary, ax: Vector2) -> Vector2:
	var c: Vector2 = o["c"]
	var hx: float = float(o["h"].x)
	var hz: float = float(o["h"].y)
	var a: float = float(o["a"])
	var u: Vector2 = Vector2(cos(a), -sin(a))
	var v: Vector2 = Vector2(sin(a), cos(a))
	var mid: float = c.dot(ax)
	var r: float = absf(u.dot(ax)) * hx + absf(v.dot(ax)) * hz
	return Vector2(mid - r, mid + r)

func _pen(a: Dictionary, b: Dictionary) -> float:
	var best: float = 1e9
	for o in [a, b]:
		for ax in _axes(o):
			var pa: Vector2 = _proj(a, ax)
			var pb: Vector2 = _proj(b, ax)
			var overlap: float = minf(pa.y, pb.y) - maxf(pa.x, pb.x)
			if overlap <= 0.0:
				return 0.0
			best = minf(best, overlap)
	return best

func _run() -> void:
	var WG = load("res://scripts/world/world_gen.gd")
	var world = WG.new(20261231)
	world.spawn_point()
	for ci in range(-3, 4):
		for cj in range(-3, 4):
			world.chunk_features(ci, cj)
	var PT = load("res://scripts/render/port_town.gd")
	var worst: float = 0.0
	var worst_info: String = ""
	var pairs: int = 0
	var checked: int = 0
	for p in world.ports():
		var info: Dictionary = PT.build_info(world, p)
		var plan: Dictionary = info.get("plan", {})
		var bw: Array = plan.get("breakwater", [])
		if bw.size() < 2:
			continue
		checked += 1
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		var blocks: Array = Buildings.breakwater_layout(bw, 5.4, 0.9, rng)
		var segs: Array = []
		for i in range(1, bw.size()):
			segs.append((bw[i] as Vector2).distance_to(bw[i - 1]))
		var mn: float = 999.0
		var mx: float = 0.0
		for s in segs:
			mn = minf(mn, float(s))
			mx = maxf(mx, float(s))
		print("port %s pts=%d blocks=%d seg=%.2f..%.2f m" % [p["id"], bw.size(), blocks.size(), mn, mx])
		for i in blocks.size():
			var a: Dictionary = _obb(blocks[i]["center"], blocks[i]["size"], float(blocks[i]["angle"]))
			for j in range(i + 1, blocks.size()):
				var b: Dictionary = _obb(blocks[j]["center"], blocks[j]["size"], float(blocks[j]["angle"]))
				if absf(float(a["c"].x) - float(b["c"].x)) > 12.0 or absf(float(a["c"].y) - float(b["c"].y)) > 12.0:
					continue
				pairs += 1
				var pen: float = _pen(a, b)
				if pen > worst:
					worst = pen
					worst_info = "%s blocks %d/%d pen=%.3f m" % [p["id"], i, j, pen]
	print("PROBE ports_with_breakwater=%d pairs_tested=%d worst_overlap=%.4f m  %s" % [checked, pairs, worst, worst_info])
	quit(0)
