extends SceneTree
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var WG = load("res://scripts/world/world_gen.gd")
	var w = WG.new(20261231)
	var TC = load("res://scripts/render/terrain_chunks.gd")
	var tc = TC.new()
	root.add_child(tc)
	tc.setup(w)
	var ci: int = 0
	var cj: int = 0
	var worst := 0.0
	var sum := 0.0
	var n := 0
	var verts := 0
	var built := 0
	for dj in range(-2, 3):
		for di in range(-2, 3):
			var k := "%d:%d" % [ci + di, cj + dj]
			var t0 := Time.get_ticks_usec()
			var st: Dictionary = tc.build_chunk(ci + di, cj + dj)
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			if bool(st.get("empty", true)):
				continue
			built += 1
			n += 1
			worst = maxf(worst, ms)
			sum += ms
			verts = maxi(verts, int(st.get("vert_count", 0)))
			print("chunk %s %s verts=%d props=%d phase=%s" % [k, "%.1f ms" % ms, int(st.get("vert_count",0)), int(st.get("prop_verts",0)), str(st.get("phase_ms", {}))])
	print("TERRAIN built=%d avg=%.1f ms worst=%.1f ms maxverts=%d cache_misses=%d cache_hits=%d" % [built, sum/maxf(float(n),1.0), worst, verts, tc.cache_misses, tc.cache_hits])
	quit()
