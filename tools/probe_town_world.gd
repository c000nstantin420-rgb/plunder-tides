extends SceneTree
## Real-world port census: how big do the towns WorldGen actually produces get?
## Not part of the suite: run by hand.
##   godot --headless --path . --script tools/probe_town_world.gd

const WorldGen = preload("res://scripts/world/world_gen.gd")
const CityGen = preload("res://scripts/render/city_gen.gd")
const PortTown = preload("res://scripts/render/port_town.gd")


func _initialize() -> void:
	var world = WorldGen.new(4711)
	var seen: Dictionary = {}
	var rows: Array = []
	for ci in range(-4, 5):
		for cj in range(-4, 5):
			var f: Dictionary = world.chunk_features(ci, cj)
			for p in f["ports"]:
				var id: String = String(p["id"])
				if seen.has(id):
					continue
				seen[id] = true
				rows.append(p)
	rows.sort_custom(func(a, b): return int(a["size"]) > int(b["size"]))
	print("ports found: %d" % rows.size())
	var tiers: Dictionary = {}
	var worst: Array = []
	for p in rows:
		tiers[int(p["size"])] = int(tiers.get(int(p["size"]), 0)) + 1
	print("size histogram: " + str(tiers))
	for p in rows.slice(0, 6):
		var info: Dictionary = PortTown.build_info(world, p)
		print("  %-16s type=%-8s size=%d plots=%3d verts=%6d tris=%5d smoke=%2d crane=%s bw=%d %.0fms" % [
			p["id"], p["type"], int(p["size"]), int(info["plots"]), int(info["verts"]),
			int(info["tris"]), int(info["smoke"]), str(info["crane"]),
			int(info["breakwater_points"]), 0.0])
	quit(0)
