extends SceneTree

## Chart frames, wave 14: the sheet as the player meets it. Three HUD-free frames and the
## numbers behind them: bake time per texture, the chart's own open cost, and the frame
## time on this box's software rasteriser (which is not the chart's cost, but is what the
## screenshot took).
##
##   DISPLAY=:99 godot --path . --resolution 1280x800 --script tools/shot_chart2.gd
##   ... -- open | zoom | portrait     (shoot one frame only)
##
## The chart is instantiated on its own over a REAL world (world_gen, seed 7), so the
## shoal rings, the hillshade and the island list are the ones the game ships. Nothing
## else is in the tree: no HUD, no main, no tutorial card, so the frames are HUD-free by
## construction rather than by hiding things.

var chart
var world
var stage := "all"
var out_dir := "res://shots/"


func _initialize() -> void:
	call_deferred("_run")


func _args() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() > 0 and String(a[0]).strip_edges() != "":
		stage = String(a[0])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> String:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var path: String = out_dir + name
	img.save_png(path)
	print("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])
	return path


## The port with the most neighbours inside 900 m: that cluster is what the 2.5x frame
## is for. Only ports within 1600 m of the ship are candidates, so the frame is about
## the water the player is actually in.
func _pick_anchor(ports: Array, ship: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_score: int = -1
	for p in ports:
		var pd: Dictionary = p
		var pos: Vector2 = pd["pos"]
		if pos.distance_to(ship) > 1600.0:
			continue
		var n: int = 0
		for q in ports:
			if (q["pos"] as Vector2).distance_to(pos) < 900.0:
				n += 1
		if n > best_score:
			best_score = n
			best = pd
	if best.is_empty() and not ports.is_empty():
		best = ports[0]
	return best


## The nearest open water to `near`, spiralling out: never park the chart over land.
func _open_water_near(near: Vector2) -> Vector2:
	var best := near
	var best_d: float = 1e12
	for i in 21:
		for j in 21:
			var p := Vector2(near.x + (float(i) - 10.0) * 70.0, near.y + (float(j) - 10.0) * 70.0)
			if world.is_land(p.x, p.y):
				continue
			var d: float = p.distance_to(near)
			if d < best_d:
				best_d = d
				best = p
	return best


func _run() -> void:
	_args()
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_size = Vector2i(0, 0)
	await _frames(2)

	var t_boot: int = Time.get_ticks_usec()
	var WG = load("res://scripts/world/world_gen.gd")
	world = WG.new(7)
	# chunk_features is what PLACES ports, so the list only exists after a scan. 17 x 13
	# cells around the origin is the survey the chart can show.
	var t_cells: int = Time.get_ticks_usec()
	for cj in range(-6, 7):
		for ci in range(-8, 9):
			world.chunk_features(ci, cj)
	var ports: Array = world.ports()
	print("WORLD cells=221 ports=%d in %.1f ms" % [ports.size(),
		float(Time.get_ticks_usec() - t_cells) / 1000.0])

	# a cluster first, then a ship ~520 m south of it on open water, so the anchor is
	# inside the plate and the 2.5x frame has a cluster to sit on
	var seed_anchor: Dictionary = _pick_anchor(ports, Vector2.ZERO)
	var anchor: Dictionary = seed_anchor
	var pos: Vector2 = Vector2.ZERO
	if not seed_anchor.is_empty():
		pos = _open_water_near((seed_anchor["pos"] as Vector2) + Vector2(0.0, 520.0))
		anchor = _pick_anchor(ports, pos)
	print("ANCHOR %s at %s   ship at %s" % [String(anchor.get("name", "?")),
		str(anchor.get("pos", Vector2.ZERO)), str(pos)])

	chart = load("res://scripts/ui/chart.gd").new()
	root.add_child(chart)
	await process_frame
	root.size = Vector2i(1280, 800)
	await _frames(2)
	chart.root.size = Vector2(1280, 800)

	var t_refresh: int = Time.get_ticks_usec()
	chart.refresh(world, pos, 0.62, [])
	print("REFRESH ports=%d routes=%d %.1f ms" % [(chart.ports as Array).size(),
		(chart.routes as Array).size(), float(Time.get_ticks_usec() - t_refresh) / 1000.0])
	print("WORLD_BOOT %.1f ms" % (float(Time.get_ticks_usec() - t_boot) / 1000.0))

	var area: Rect2 = chart.chart_area(Vector2(1280, 800))
	# cold breakdown, measured before the real open: clear the island cache, time the
	# collection, then time a full layout, then clear again so show_chart pays for real
	chart._land_cache = {}
	var t_land: int = Time.get_ticks_usec()
	var islands: Array = chart.land_islands(area)
	var land_ms: float = float(Time.get_ticks_usec() - t_land) / 1000.0
	chart._land_cache = {}
	var t_lay: int = Time.get_ticks_usec()
	chart.layout(Vector2(1280, 800))
	var layout_ms: float = float(Time.get_ticks_usec() - t_lay) / 1000.0
	chart._land_cache = {}
	var shoal_polys: int = 0
	var coast_pts: int = 0
	var coast_min: int = 999
	var coast_max: int = 0
	var var_lo: float = 1.0e9
	var var_hi: float = 0.0
	var amp_lo: float = 9.0
	var amp_hi: float = 0.0
	for isl in islands:
		shoal_polys += chart.shoal_radii(float(isl.get("peak", 0.0)), float(isl.get("radius", 0.0))).size()
		var isd: int = int(isl.get("seed", 0))
		var ring: PackedVector2Array = chart.island_ring(Vector2.ZERO, 1.0, isd)
		coast_pts += ring.size()
		coast_min = mini(coast_min, ring.size())
		coast_max = maxi(coast_max, ring.size())
		var m: float = 0.0
		var rr: Array = []
		for v in ring:
			var d: float = (v as Vector2).length()
			rr.append(d)
			m += d
		m /= float(rr.size())
		var vr: float = 0.0
		for d2 in rr:
			vr += (float(d2) - m) * (float(d2) - m)
		vr /= float(rr.size())
		var_lo = minf(var_lo, vr)
		var_hi = maxf(var_hi, vr)
		var a_v: float = float(chart.coast_harmonics(isd)["amp"])
		amp_lo = minf(amp_lo, a_v)
		amp_hi = maxf(amp_hi, a_v)
	var grat: Array = chart.graticule_lines(area)
	var rays: Array = chart.rhumb_rays(chart.rose_centre(area), area)
	var ray_dashes: int = 0
	for r in rays:
		ray_dashes += (r["segments"] as Array).size()
	print("PRIMITIVES islands=%d shoal_polys=%d coast_pts=%d coast_pts_min=%d coast_pts_max=%d graticule=%d ray_dashes=%d" % [
		islands.size(), shoal_polys, coast_pts, coast_min, coast_max, grat.size(), ray_dashes])
	print("COAST_STATS radius_var=%.5f..%.5f  harmonic_amp=%.3f..%.3f" % [
		var_lo, var_hi, amp_lo, amp_hi])
	print("LAND_COLLECT_MS %.1f (cold, %d islands)   LAYOUT_COLD_MS %.1f" % [
		land_ms, islands.size(), layout_ms])

	# ---- frame 1: the whole sheet at zoom 1.0
	var t0: int = Time.get_ticks_usec()
	chart.show_chart()
	await _frames(3)
	var wall_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var bm: Dictionary = chart.bake_ms
	print("BAKE mottle=%.2f ms  grain=%.2f ms  vignette=%.2f ms  total=%.2f ms" % [
		float(bm.get("mottle", 0.0)), float(bm.get("grain", 0.0)),
		float(bm.get("vignette", 0.0)), float(bm.get("total", 0.0))])
	print("OPEN_MS draw=%.1f wall_first_frame=%.1f  (chart budget 120)" % [
		float(chart.open_ms), wall_ms])
	if float(chart.open_ms) > 120.0:
		print("OPEN_OVER_BUDGET %.1f ms > 120 ms" % float(chart.open_ms))
	# three more frames on the same view: the per-frame cost with every cache warm
	var t_fr: int = Time.get_ticks_usec()
	await _frames(3)
	print("FRAME_MS_SW %.1f per frame on llvmpipe (software rasteriser, not chart CPU)" % [
		float(Time.get_ticks_usec() - t_fr) / 3000.0])
	var st: Dictionary = chart.state()
	print("STATE zoom=%.2f view=%s sheet=%s graticule=%d rays=%d islands=%d labels=%d" % [
		float(st["zoom"]), str(st["view"]), str(st["sheet"]),
		int(st["graticule"]["lines"]), (st["rays"] as Array).size(),
		int(st["islands"]), (st["labels"] as Array).size()])
	var ls: Dictionary = st["label_stats"]
	print("LABELS drawn=%d dropped=%d cap=%d gap=%.0f spacing=%.0f halo=%.1f  drops: density=%d collision=%d route=%d furniture=%d capacity=%d" % [
		int(st["labels_drawn"]), int(st["labels_dropped"]), int(st["label_capacity"]),
		float(st["label_gap"]), float(ls.get("spacing_px", 0.0)), float(st["label_halo_px"]),
		int(ls.get("dropped_density", 0)), int(ls.get("dropped_collision", 0)),
		int(ls.get("dropped_route", 0)), int(ls.get("dropped_furniture", 0)),
		int(ls.get("dropped_capacity", 0))])
	var fchips: Dictionary = st["furniture"]
	print("FURNITURE " + JSON.stringify(fchips))
	var fmin: float = 9.0
	for fk in fchips.keys():
		fmin = minf(fmin, float((fchips[fk] as Dictionary)["fill_luma"]))
	print("DARKEST_FILL_LUMA %.3f  (chip fills only; the chart backdrop behind them is the desk)" % fmin)
	var rcon: Array = []
	for rr6 in (st["routes"] as Array):
		var rdd: Dictionary = rr6
		if float(rdd["base_contrast"]) > 0.0:
			rcon.append(snappedf(float(rdd["contrast"]) / float(rdd["base_contrast"]), 0.001))
	print("ROUTE_CONTRAST ratios=%s  target=%.2f  draw_order=%s" % [str(rcon),
		float(st["route_style"]["contrast"]), str(st["draw_order"])])
	print("LAND_FILL " + JSON.stringify(st["land_fill"]))
	print("ZOOM_BUTTONS ", st["zoom_buttons"])
	if stage == "all" or stage == "open":
		await _shot("chart_open.png")

	# ---- frame 2: 2.5x on the port cluster
	if stage == "all" or stage == "zoom":
		var target: Vector2 = anchor.get("pos", pos)
		chart.set_zoom(1.0)
		chart.zoom_at(chart.plate_centre(area), 2.5, area)
		chart.view_centre = target
		chart._view_pinned = true
		await _frames(4)
		var st2: Dictionary = chart.state()
		var pc: Vector2 = chart.w2s(target, area)
		print("ZOOM_FRAME zoom=%.2f label=%s anchor_px=%s off_centre=%.1f ports=%d labels=%d islands=%d" % [
			float(st2["zoom"]), String(st2["zoom_label"]), str(pc),
			pc.distance_to(chart.plate_centre(area)), (st2["ports"] as Array).size(),
			(st2["labels"] as Array).size(), int(st2["islands"])])
		await _shot("chart_zoom.png")
		chart.set_zoom(1.0)

	# ---- frame 3: portrait, 720x1280
	if stage == "all" or stage == "portrait":
		root.size = Vector2i(720, 1280)
		await _frames(4)
		chart.root.size = Vector2(720, 1280)
		chart.reset_view()
		await _frames(3)
		var st3: Dictionary = chart.state()
		print("PORTRAIT canvas=%s plate=%s zoom=%.2f labels=%d ports=%d" % [
			str(chart.view_size()), str(st3["interactive_rect"]), float(st3["zoom"]),
			(st3["labels"] as Array).size(), (st3["ports"] as Array).size()])
		await _shot("chart_portrait.png")
		root.size = Vector2i(1280, 800)

	print("DONE")
	quit(0)
