extends SceneTree
## Render benchmark for Plunder Tides (tools/bench_render.gd).
##
## Boots the real scene, warms up WARM frames, then measures AVG frames:
##   * true frame interval (delta between process frames, i.e. what the player feels),
##   * Performance.TIME_PROCESS / TIME_PHYSICS_PROCESS monitors,
##   * draw calls / primitives / objects in frame,
##   * vertex + triangle totals of the ocean sheet, every terrain chunk, the town
##     node(s) and the player ship,
##   * CPU cost of the water sheet rebuild, the wake rebuild, a town build and one
##     ship build (each a direct call, timed).
##
## Usage:
##   DISPLAY=:99 $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --path . --script tools/bench_render.gd
##   ... [frames=300] [warm=120] [res=WxH] [out=tools/bench_before.txt]
##
## Note: rendering under llvmpipe (software GL) on a Pi 5. Numbers are only
## comparable on the same box and the same display size.

var _frames: int = 300
var _warm: int = 120
var _out: String = ""


func _initialize() -> void:
	var args: Array = []
	args.append_array(OS.get_cmdline_user_args())
	args.append_array(OS.get_cmdline_args())
	for a in args:
		var s: String = String(a)
		if s.begins_with("frames="):
			_frames = int(s.substr(7))
		elif s.begins_with("warm="):
			_warm = int(s.substr(5))
		elif s.begins_with("out="):
			_out = s.substr(4)
		elif s.begins_with("--"):
			var t: String = s.substr(2)
			if t.begins_with("frames="):
				_frames = int(t.substr(7))
			elif t.begins_with("warm="):
				_warm = int(t.substr(5))
			elif t.begins_with("out="):
				_out = t.substr(4)
	call_deferred("_run")


# --------------------------------------------------------------------- helpers

func _mesh_counts(mesh: Mesh) -> Array:
	## -> [verts, tris]
	if mesh == null:
		return [0, 0]
	var v: int = 0
	var t: int = 0
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
			continue
		var vv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		v += vv.size()
		var idx_v = arr[Mesh.ARRAY_INDEX]
		if idx_v is PackedInt32Array and not (idx_v as PackedInt32Array).is_empty():
			t += (idx_v as PackedInt32Array).size() / 3
		else:
			t += vv.size() / 3
	return [v, t]


func _time_call(n: int, fn: Callable) -> float:
	## Milliseconds per call, best of n (drops the one-off first call).
	var best: float = 1e9
	for i in n:
		var t0: int = Time.get_ticks_usec()
		fn.call()
		var dt: float = float(Time.get_ticks_usec() - t0) / 1000.0
		best = minf(best, dt)
	return best


func _pct(sorted: Array, q: float) -> float:
	if sorted.is_empty():
		return 0.0
	var i: int = clampi(int(round(q * float(sorted.size() - 1))), 0, sorted.size() - 1)
	return float(sorted[i])


# ------------------------------------------------------------------------ run

func _run() -> void:
	var lines: Array = []
	var out_f: FileAccess = null
	if _out != "":
		out_f = FileAccess.open(_out, FileAccess.WRITE)
	var say := func(s: String) -> void:
		print(s)
		lines.append(s)
		if out_f != null:
			out_f.store_line(s)
			out_f.flush()

	say.call("=== Plunder Tides render bench ===")
	say.call("engine=%s  renderer=%s" % [Engine.get_version_info()["string"],
		ProjectSettings.get_setting("rendering/renderer/rendering_method")])
	var win: Window = root
	say.call("window=%dx%d  vsync=%s" % [win.size.x, win.size.y, str(DisplayServer.window_get_vsync_mode())])

	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	# measure the real renderer, not the dev bridge: when the game is exported the
	# autoload is absent, and keeping it out of the bench stops a bridge socket from
	# racing every other Godot on the box.
	var dev_bridge = root.get_node_or_null("GodotDevBridge")
	if dev_bridge != null:
		dev_bridge.queue_free()
	for i in 8:
		await process_frame
	main.hud.set_dialog({})

	# ---------------------------------------------------------------- warm up
	for i in _warm:
		await process_frame

	# ------------------------------------------------------------- frame times
	# The interval-only loop is the one that decides the wall-clock price of the
	# measurement, so everything else (the per-frame monitors, the perf snapshot)
	# is sampled every MON_EVERY-th frame: Performance.get_monitor() is a round
	# trip into the engine, and at 1-3 fps on the software rasteriser doing it per
	# frame dominates the window it is measuring.
	const MON_EVERY: int = 4
	var times: Array = []
	var proc_mon: Array = []
	var phys_mon: Array = []
	var last_us: int = Time.get_ticks_usec()
	for i in _frames:
		await process_frame
		var now: int = Time.get_ticks_usec()
		times.append(float(now - last_us) / 1000.0)
		last_us = now
		if i % MON_EVERY == 0:
			proc_mon.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
			phys_mon.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)

	var sorted: Array = times.duplicate()
	sorted.sort()
	var total: float = 0.0
	for t in times:
		total += float(t)
	var worst_idx: int = 0
	for i in times.size():
		if float(times[i]) > float(times[worst_idx]):
			worst_idx = i
	var worst_at_ms: float = 0.0
	for i in range(0, worst_idx + 1):
		worst_at_ms += float(times[i])

	say.call("")
	say.call("--- frame times over %d frames (true interval, ms) ---" % _frames)
	say.call("avg      = %.3f ms   (%.1f fps)" % [total / float(times.size()), 1000.0 / (total / float(times.size()))])
	say.call("median   = %.3f ms" % _pct(sorted, 0.50))
	say.call("p95      = %.3f ms" % _pct(sorted, 0.95))
	say.call("p99      = %.3f ms" % _pct(sorted, 0.99))
	say.call("worst    = %.3f ms  (frame %d, at %.0f ms into the window)" % [
		float(times[worst_idx]), worst_idx, worst_at_ms])
	var proc_sorted: Array = proc_mon.duplicate()
	proc_sorted.sort()
	say.call("TIME_PROCESS     avg %.3f ms  p95 %.3f  max %.3f" % [
		_avg(proc_mon), _pct(proc_sorted, 0.95), float(proc_sorted[proc_sorted.size() - 1])])
	var phys_sorted: Array = phys_mon.duplicate()
	phys_sorted.sort()
	say.call("TIME_PHYSICS     avg %.3f ms  p95 %.3f  max %.3f" % [
		_avg(phys_mon), _pct(phys_sorted, 0.95), float(phys_sorted[phys_sorted.size() - 1])])
	var over100: int = 0
	var over150: int = 0
	for t in times:
		if float(t) > 100.0:
			over100 += 1
		if float(t) > 150.0:
			over150 += 1
	say.call("frames over 100 ms = %d of %d   over 150 ms = %d" % [
		over100, times.size(), over150])

	# ------------------------------------------------------------------ renders
	await RenderingServer.frame_post_draw
	say.call("")
	say.call("--- render monitors (last frame) ---")
	say.call("draw_calls_in_frame    = %d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	say.call("primitives_in_frame    = %d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	say.call("objects_in_frame       = %d" % int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))

	# ------------------------------------------- same-run control: ocean hidden
	# The box is shared with other writers, so an absolute ms number measured in a
	# different process is not comparable. This block measures the ocean sheet's own
	# share of the frame inside the SAME process, immediately after the window above.
	main.water.visible = false
	var ctl: Array = []
	var ctl_last: int = Time.get_ticks_usec()
	for i in 60:
		await process_frame
		var now2: int = Time.get_ticks_usec()
		ctl.append(float(now2 - ctl_last) / 1000.0)
		ctl_last = now2
	main.water.visible = true
	var ctl_total: float = 0.0
	for v in ctl:
		ctl_total += float(v)
	say.call("")
	say.call("--- same-run control (60 frames each) ---")
	say.call("ocean_hidden_avg = %.3f ms  -> ocean sheet share of the frame = %.3f ms (%.0f%%)" % [
		ctl_total / 60.0, (total / float(times.size())) - ctl_total / 60.0,
		100.0 * ((total / float(times.size())) - ctl_total / 60.0) / (total / float(times.size()))])


	# ---------------------------------------------------------------- geometry
	say.call("")
	say.call("--- geometry (verts / tris) ---")
	var ocean: Array = _mesh_counts(main.water.mesh)
	say.call("ocean sheet            = %d / %d" % [ocean[0], ocean[1]])
	var tv: int = 0
	var tt: int = 0
	var tchunks: int = 0
	for key in main.terrain._chunks.keys():
		var e: Dictionary = main.terrain._chunks[key]
		var node = (e as Dictionary).get("node", null)
		if node == null or not is_instance_valid(node):
			continue
		var c: Array = _mesh_counts(node.mesh)
		tv += int(c[0])
		tt += int(c[1])
		tchunks += 1
	say.call("terrain chunks         = %d chunks, %d / %d" % [tchunks, tv, tt])
	var tow_v: int = 0
	var tow_t: int = 0
	var towns_n: int = 0
	for id in main.towns.keys():
		var node = (main.towns as Dictionary)[id]
		if node == null or not is_instance_valid(node):
			continue
		var c: Array = _mesh_counts(node.mesh)
		tow_v += int(c[0])
		tow_t += int(c[1])
		towns_n += 1
	say.call("towns                  = %d towns, %d / %d" % [towns_n, tow_v, tow_t])
	var ps = main.get_node_or_null("PlayerShip")
	var ps_v: int = 0
	var ps_t: int = 0
	if ps != null:
		for ch in ps.get_children():
			if ch is MeshInstance3D:
				var c: Array = _mesh_counts((ch as MeshInstance3D).mesh)
				ps_v += int(c[0])
				ps_t += int(c[1])
	say.call("player ship            = %d / %d" % [ps_v, ps_t])
	var grand: int = int(ocean[0]) + tv + tow_v + ps_v
	say.call("total (ocean+land+town+ship) = %d verts" % grand)

	# --------------------------------------------------------------- cpu costs
	say.call("")
	say.call("--- cpu cost of one build (best of 3) ---")
	var focus: Vector2 = Vector2(main.sim.ship.pos.x, main.sim.ship.pos.y)
	var ms_water: float = _time_call(3, func() -> void: main.water.rebuild(focus))
	say.call("water.rebuild          = %.2f ms  (sheet %d verts)" % [ms_water, int(ocean[0])])
	var ms_wake: float = _time_call(3, func() -> void: main.wake.rebuild_now())
	say.call("wake.rebuild_now       = %.2f ms" % ms_wake)
	var port: Dictionary = main.ports[0] if main.ports.size() > 0 else {}
	var ms_town: float = -1.0
	if not port.is_empty():
		var PortTown = load("res://scripts/render/port_town.gd")
		PortTown.reset_cache()
		ms_town = _time_call(1, func() -> void: PortTown.build_info(main.world, port))
		PortTown.reset_cache()
	say.call("port_town.build_info   = %.2f ms  (cold, first port)" % ms_town)
	# every port, cache-cold, so a town that builds slowly cannot hide behind a fast
	# neighbour. Reported as worst + mean because the city suite asserts on the worst.
	var town_all: Array = []
	if not port.is_empty():
		var PT = load("res://scripts/render/port_town.gd")
		for p2 in main.ports:
			PT.reset_cache()
			var t1: int = Time.get_ticks_usec()
			PT.build_info(main.world, p2)
			town_all.append(float(Time.get_ticks_usec() - t1) / 1000.0)
		PT.reset_cache()
	var town_sum: float = 0.0
	var town_worst: float = 0.0
	for v in town_all:
		town_sum += float(v)
		town_worst = maxf(town_worst, float(v))
	say.call("port_town all ports    = %d ports, mean %.2f ms, worst %.2f ms" % [
		town_all.size(), town_sum / float(maxi(town_all.size(), 1)), town_worst])
	# terrain chunks: cold build of a 3x3 ring around the focus (the streaming ring the
	# game holds). Worst chunk is the number that decides the pop-in hitch.
	var Terrain = load("res://scripts/render/terrain_chunks.gd")
	var tc = Terrain.new()
	root.add_child(tc)
	tc.setup(main.world)
	var ci: int = int(floor(focus.x / 256.0))
	var cj: int = int(floor(focus.y / 256.0))
	var chunk_ms: Array = []
	var chunk_verts: int = 0
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var st2: Dictionary = tc.build_chunk(ci + di, cj + dj)
			if bool(st2.get("empty", true)):
				continue
			chunk_ms.append(float(st2.get("build_ms", 0.0)))
			chunk_verts = maxi(chunk_verts, int(st2.get("vert_count", 0)))
	var csum: float = 0.0
	var cworst: float = 0.0
	for v in chunk_ms:
		csum += float(v)
		cworst = maxf(cworst, float(v))
	say.call("terrain 3x3 ring       = %d chunks, mean %.2f ms, worst %.2f ms, max %d verts" % [
		chunk_ms.size(), csum / float(maxi(chunk_ms.size(), 1)), cworst, chunk_verts])
	tc.queue_free()
	var ShipMesh = load("res://scripts/render/ship_mesh.gd")
	ShipMesh.clear_cache()
	var ms_ship: float = _time_call(1, func() -> void:
		ShipMesh.build(12.0, 3.6, 1, {"class": "sloop", "cannons": 4}))
	ShipMesh.clear_cache()
	say.call("ship_mesh.build        = %.2f ms  (cold, 12 m sloop)" % ms_ship)

	# ------------------------------------------------------------ scene totals
	# one world.height sample, the primitive every procedural builder pays for
	var ms_h: float = _time_call(200, func() -> void:
		main.world.height(focus.x + 3.0, focus.y + 7.0))
	say.call("world.height           = %.4f ms per sample" % ms_h)

	# ------------------------------------------------------ sailing the cluster
	# 200 m across the densest port cluster while the towns and the terrain ring
	# stream in. The gate is the frame interval: no frame over 150 ms.
	var cluster: Dictionary = {}
	var cluster_n: int = -1
	for p in main.ports:
		var pp: Vector2 = (p as Dictionary)["pos"]
		var near_n: int = 0
		for q in main.ports:
			if pp.distance_to((q as Dictionary)["pos"]) < 900.0:
				near_n += 1
		if near_n > cluster_n:
			cluster_n = near_n
			cluster = p
	var sail_ms: Array = []
	var sail_town_ms: Array = []
	var sail_chunk_ms: Array = []
	var sail_towns: int = 0
	var sail_chunks: int = 0
	var sail_start := Vector2.ZERO
	var sail_dir := Vector2.RIGHT
	if not cluster.is_empty():
		var cpos: Vector2 = (cluster as Dictionary)["pos"]
		var found := false
		for k in 32:
			var ang: float = TAU * float(k) / 32.0
			var d := Vector2(cos(ang), sin(ang))
			var a: Vector2 = cpos + d * 120.0
			var b: Vector2 = cpos + d * 320.0
			if main.world.height(a.x, a.y) < -0.5 and main.world.height(b.x, b.y) < -0.5:
				sail_start = a
				sail_dir = d
				found = true
				break
		if not found:
			# no clear 200 m water line from that port: sail along the current heading
			sail_start = main.sim.ship.pos
			sail_dir = Vector2(cos(float(main.sim.ship.heading)), sin(float(main.sim.ship.heading)))
		# arrive as a fresh arrival: the towns of this cluster and the terrain ring
		# around the start are cleared, so the traverse really pays the streaming
		# cost instead of sailing through geometry built at boot.
		for tid in main.towns.keys():
			var tn = (main.towns as Dictionary)[tid]
			if tn != null and is_instance_valid(tn):
				tn.queue_free()
		main.towns.clear()
		for key in main.terrain._chunks.keys():
			var ce: Dictionary = main.terrain._chunks[key]
			var cn = (ce as Dictionary).get("node", null)
			if cn != null and is_instance_valid(cn):
				cn.queue_free()
		main.terrain._chunks.clear()
		main.terrain._pending.clear()
		# cold chunks too: a warm mesh cache would place them instantly and hide
		# the per-call heavy-chunk budget the probe is meant to measure
		main.terrain._mesh_cache.clear()
		main.terrain._cache_order.clear()
		main.set_physics_process(false)
		var has_budget: bool = main.get("town_builds") != null
		for i in 10:
			main.sim.ship.pos = sail_start + sail_dir * (20.0 * float(i))
			var t_before: int = (main.towns as Dictionary).size()
			var c_before: int = (main.terrain._chunks as Dictionary).size()
			var t0: int = Time.get_ticks_usec()
			var explicit_town: float = 0.0
			var explicit_chunk: float = 0.0
			if not has_budget:
				# the pre-budget tree has no _process streaming: reproduce its
				# per-frame work (whole cluster of towns, two chunks) in this frame
				var e0: int = Time.get_ticks_usec()
				main._sync_towns()
				explicit_town = float(Time.get_ticks_usec() - e0) / 1000.0
				var e1: int = Time.get_ticks_usec()
				main.terrain.update(main.sim.ship.pos, 3)
				explicit_chunk = float(Time.get_ticks_usec() - e1) / 1000.0
			await process_frame
			sail_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
			var t_after: int = (main.towns as Dictionary).size()
			if t_after > t_before:
				sail_towns += t_after - t_before
				var tbm_v: Variant = main.get("town_build_ms")
				sail_town_ms.append(float(tbm_v) if tbm_v != null else explicit_town)
			var c_after: int = (main.terrain._chunks as Dictionary).size()
			if c_after > c_before:
				sail_chunks += c_after - c_before
				var lbm_v: Variant = main.terrain.get("last_build_ms")
				sail_chunk_ms.append(float(lbm_v) if lbm_v != null else explicit_chunk)
		main.set_physics_process(true)
	sail_ms.sort()
	var sail_worst: float = float(sail_ms[sail_ms.size() - 1]) if not sail_ms.is_empty() else 0.0
	var sail_p99: float = _pct(sail_ms, 0.99)
	var sail_over100: int = 0
	var sail_over150: int = 0
	for v in sail_ms:
		if float(v) > 100.0:
			sail_over100 += 1
		if float(v) > 150.0:
			sail_over150 += 1
	say.call("")
	say.call("--- sailing 200 m across port cluster (%d ports within 900 m) ---" % maxi(cluster_n, 0))
	say.call("frames=%d worst=%.3f ms p99=%.3f ms over100=%d over150=%d" % [
		sail_ms.size(), sail_worst, sail_p99, sail_over100, sail_over150])
	say.call("streaming: %d towns built (worst call %.2f ms), %d terrain chunks built (worst %.2f ms)" % [
		sail_towns, _maxf(sail_town_ms), sail_chunks, _maxf(sail_chunk_ms)])

	say.call("")
	say.call("--- scene totals ---")
	var nodes: int = 0
	var mi: int = 0
	var stack: Array = [main]
	while not stack.is_empty():
		var n = stack.pop_back()
		nodes += 1
		if n is MeshInstance3D:
			mi += 1
		for c in n.get_children():
			stack.append(c)
	say.call("nodes=%d  mesh_instances=%d" % [nodes, mi])

	var text: String = "\n".join(lines) + "\n"
	if _out != "":
		var f: FileAccess = FileAccess.open(_out, FileAccess.WRITE)
		if f != null:
			f.store_string(text)
			f.close()
			print("WROTE ", _out)
		else:
			print("COULD NOT WRITE ", _out)
	print("RESULT bench frames=", _frames, " avg_ms=", "%.3f" % (total / float(times.size())),
		" worst_ms=", "%.3f" % float(times[worst_idx]))
	quit()


func _avg(a: Array) -> float:
	var t: float = 0.0
	for v in a:
		t += float(v)
	return t / float(maxi(a.size(), 1))


func _maxf(a: Array) -> float:
	var m: float = 0.0
	for v in a:
		m = maxf(m, float(v))
	return m
