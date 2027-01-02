extends SceneTree

## Where the chart's open cost goes: (a) the island collection per cell, chunk_features
## against the world's own _islands, (b) the ring + hillshade build that _draw_land does
## per island, (c) the whole land set. Numbers, not guesses.

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var WG = load("res://scripts/world/world_gen.gd")
	var w = WG.new(7)
	var cells: Array = []
	for cj in range(-6, 7):
		for ci in range(-8, 9):
			cells.append(Vector2i(ci, cj))

	var t0: int = Time.get_ticks_usec()
	var isls: Array = []
	for c in cells:
		for isl in w.chunk_features(c.x, c.y).get("islands", []):
			isls.append(isl)
	var t1: int = Time.get_ticks_usec()
	print("chunk_features %d cells = %d us (%.2f ms/cell), %d islands" % [
		cells.size(), t1 - t0, float(t1 - t0) / 1000.0 / float(cells.size()), isls.size()])

	# a second world, so the caches are cold for the _islands path
	var w2 = WG.new(7)
	var t2: int = Time.get_ticks_usec()
	var isls2: Array = []
	for c in cells:
		for isl in w2._islands(c.x, c.y):
			isls2.append(isl)
	var t3: int = Time.get_ticks_usec()
	print("_islands       %d cells = %d us (%.2f ms/cell), %d islands" % [
		cells.size(), t3 - t2, float(t3 - t2) / 1000.0 / float(cells.size()), isls2.size()])

	# the ring + hillshade build: what _draw_land does per island, 0.167 px/m
	var chart = load("res://scripts/ui/chart.gd").new()
	root.add_child(chart)
	await process_frame
	var ppm: float = 0.167
	var ctr := Vector2.ZERO
	var t4: int = Time.get_ticks_usec()
	var tris: int = 0
	for isl in isls2:
		var c: Vector2 = isl["center"]
		var r_m: float = float(isl["radius"])
		var peak: float = float(isl.get("peak", 0.0))
		var seed: int = absi(hash(Vector2i(int(c.x), int(c.y))))
		var shape: PackedVector2Array = chart.island_ring(c, r_m * ppm, seed)
		var cols := PackedColorArray()
		for k in shape.size():
			var wl: Vector2 = c + ((shape[k] as Vector2) - c) / ppm
			cols.append(chart._shade_colour(chart.hillshade(wl, c, peak, r_m)))
		tris += cols.size()
		for rad in chart.shoal_radii(peak, r_m):
			tris += chart.island_ring(c, float(rad) * ppm, seed).size()
	var t5: int = Time.get_ticks_usec()
	print("rings+hillshade %d islands = %d us (%.1f ms), %d ring points" % [
		isls2.size(), t5 - t4, float(t5 - t4) / 1000.0, tris])
	quit(0)
