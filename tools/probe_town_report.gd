extends SceneTree
## Town structure report: what the new street / doorstep / prop passes actually produced.
## Not part of the suite: run by hand.
##   godot --headless --path . --script tools/probe_town_report.gd

const PortTown = preload("res://scripts/render/port_town.gd")
const Buildings = preload("res://scripts/render/buildings.gd")


class Island extends RefCounted:
	var centre: Vector2
	var radius: float
	var peak: float

	func _init(c: Vector2, r: float, p: float) -> void:
		centre = c
		radius = r
		peak = p

	func height(x: float, z: float) -> float:
		var d: float = Vector2(x, z).distance_to(centre)
		var t: float = 1.0 - d / radius
		if t <= 0.0:
			return -2.0 - 10.0 * minf(1.0, -t * 6.0)
		return peak * t

	func shore_radius() -> float:
		return radius * (1.0 - 0.15 / peak)

	func nearest_land(x: float, z: float, max_radius: float = 600.0) -> Vector2:
		var p := Vector2(x, z)
		var dir: Vector2 = centre - p
		if dir.length() < 0.001:
			return p
		dir = dir.normalized()
		var need: float = p.distance_to(centre) - (radius - 2.0)
		if need <= 0.0:
			return p
		return p + dir * minf(need, max_radius)


func _initialize() -> void:
	var island := Island.new(Vector2(0, 0), 260.0, 18.0)
	var shore_r: float = island.shore_radius()
	var ports: Array = [
		{"id": "port_small", "pos": Vector2(-shore_r - 40.0, 0), "type": "village", "size": 1},
		{"id": "port_big", "pos": Vector2(0, shore_r + 46.0), "type": "trading", "size": 3},
		{"id": "port_naval", "pos": Vector2(0, -shore_r - 44.0), "type": "naval", "size": 4},
		{"id": "port_haven", "pos": Vector2(shore_r + 42.0, 0), "type": "haven", "size": 5},
	]
	for p in ports:
		p["name"] = p["id"]
		p["faction"] = "neutral"
		p["services"] = ["market"]
		var info: Dictionary = PortTown.build_info(island, p)
		var st: Dictionary = info["streets"]
		var doors: Dictionary = info["doors"]
		var props: Dictionary = info["props"]
		print("--- %s  verts=%d tris=%d plots=%d" % [p["id"], int(info["verts"]),
			int(info["tris"]), int(info["plots"])])
		print("    streets: runs=%d links=%d spans=%d verts=%d dangling=%d gate=%s market=%s" % [
			(st["runs"] as Array).size(), (st["links"] as Array).size(), int(st["spans"]),
			int(st["verts"]), (st["dangling"] as Array).size(),
			str(st["gate"]), str(st["market"])])
		for dg in st["dangling"]:
			print("      dangling: run=%d p=%s d=%.1f wet=%s" % [int(dg["run"]),
				str(dg["p"]), float(dg["d"]), str(dg.get("wet", false))])
		var kinds: Dictionary = {}
		for l in st["links"]:
			kinds[l["kind"]] = int(kinds.get(l["kind"], 0)) + 1
		print("    link kinds: %s" % str(kinds))
		var kerb_pts: int = 0
		for kl in st["kerb_edges"]:
			kerb_pts += (kl as Array).size()
		print("    kerb polylines=%d points=%d" % [(st["kerb_edges"] as Array).size(), kerb_pts])
		print("    doors: chains=%d direct=%d paths=%d" % [(doors["chains"] as Array).size(),
			int(doors["direct"]), int(doors["paths"])])
		var max_d: float = 0.0
		var sum_d: float = 0.0
		for ch in doors["chains"]:
			max_d = maxf(max_d, float(ch["dist"]))
			sum_d += float(ch["dist"])
		print("    doorstep dist: max %.2f m, mean %.2f m" % [max_d,
			sum_d / float(maxi(1, (doors["chains"] as Array).size()))])
		print("    props: lamps=%d bollards=%d stacks=%d scatter=%d awnings=%d well=%s verts=%d" % [
			(props["lamps"] as Array).size(), (props["bollards"] as Array).size(),
			(props["stacks"] as Array).size(), (props["props"] as Array).size(),
			(props["awnings"] as Array).size(), str(props["well"]), int(props["verts"])])
		print("    buildings: %s" % str(info["buildings"]))
		print("    smoke=%d rocks=%d kind=%s" % [int(info["smoke"]), int(info["rocks"]),
			str(info["hist"]["kinds"])])
	quit(0)
