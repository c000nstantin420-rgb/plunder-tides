extends SceneTree
## Diagnose: find the worst overlapping stone pair on a real port breakwater and print
## the polyline around it (segments, turns) plus both blocks' geometry.

const Buildings = preload("res://scripts/render/buildings.gd")

func _initialize() -> void:
	call_deferred("_run")

func _obb(b: Dictionary) -> Dictionary:
	return {"c": Vector2(b["center"].x, b["center"].z), "h": Vector2(b["size"].x * 0.5, b["size"].z * 0.5), "a": float(b["angle"])}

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
		for k in 2:
			var a2: float = float(o["a"])
			var u: Vector2 = Vector2(cos(a2), -sin(a2))
			var v: Vector2 = Vector2(sin(a2), cos(a2))
			var ax: Vector2 = u if k == 0 else v
			var pa: Vector2 = _proj(a, ax)
			var pb: Vector2 = _proj(b, ax)
			var ov: float = minf(pa.y, pb.y) - maxf(pa.x, pb.x)
			if ov <= 0.0:
				return 0.0
			best = minf(best, ov)
	return best

func _run() -> void:
	var WG = load("res://scripts/world/world_gen.gd")
	var world = WG.new(20261231)
	world.spawn_point()
	for ci in range(-3, 4):
		for cj in range(-3, 4):
			world.chunk_features(ci, cj)
	var PT = load("res://scripts/render/port_town.gd")
	for p in world.ports():
		if String(p["id"]) != "port_-2_-3":
			continue
		var info: Dictionary = PT.build_info(world, p)
		var bw: Array = info.get("plan", {}).get("breakwater", [])
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		var blocks: Array = Buildings.breakwater_layout(bw, 5.4, 0.9, rng)
		print("pts=%d blocks=%d" % [bw.size(), blocks.size()])
		print("polyline:")
		for i in bw.size():
			var s: float = 0.0
			var t: float = 0.0
			if i > 0:
				s = (bw[i] as Vector2).distance_to(bw[i - 1])
			if i > 0 and i < bw.size() - 1:
				var d0: Vector2 = ((bw[i] as Vector2) - (bw[i - 1] as Vector2)).normalized()
				var d1: Vector2 = ((bw[i + 1] as Vector2) - (bw[i] as Vector2)).normalized()
				t = rad_to_deg(atan2(d0.x * d1.y - d0.y * d1.x, d0.dot(d1)))
			print("  %d %s seg=%.2f turn=%.1f" % [i, str(bw[i]), s, t])
		var worst: float = 0.0
		var wi: int = -1
		var wj: int = -1
		for i in blocks.size():
			var a: Dictionary = _obb(blocks[i])
			for j in range(i + 1, blocks.size()):
				var b: Dictionary = _obb(blocks[j])
				if absf(float(a["c"].x) - float(b["c"].x)) > 12.0 or absf(float(a["c"].y) - float(b["c"].y)) > 12.0:
					continue
				var pen: float = _pen(a, b)
				if pen > worst:
					worst = pen
					wi = i
					wj = j
		print("worst pair %d/%d pen=%.3f" % [wi, wj, worst])
		for idx in [wi, wj]:
			var bl: Dictionary = blocks[idx]
			print("  block %d center=%s size=%s angle=%.3f rad" % [idx, str(bl["center"]), str(bl["size"]), float(bl["angle"])])
		var over: int = 0
		for i in blocks.size():
			var a2: Dictionary = _obb(blocks[i])
			for j in range(i + 1, blocks.size()):
				var b2: Dictionary = _obb(blocks[j])
				if absf(float(a2["c"].x) - float(b2["c"].x)) > 12.0 or absf(float(a2["c"].y) - float(b2["c"].y)) > 12.0:
					continue
				if _pen(a2, b2) > 0.001:
					over += 1
		print("overlapping pairs (>1 mm): %d of %d blocks" % [over, blocks.size()])
	quit(0)
