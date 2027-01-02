extends SceneTree
## Ocean cost split: vertex vs fragment vs uniform-push (tools/probe_ocean_split.gd).
##
## Boots the real scene, then measures the frame interval with the water sheet in
## five configurations, all in one process:
##
##   full            the shipped water sheet (cell 128, real shader)
##   coarse_grid     cell 48 (2401 verts, 8.75 m step) with the SAME shader
##   cheap_frag      the same 16641-vert mesh with a trivial fragment shader
##   no_push         the real sheet, but the per-frame set_wind/set_wave_time/
##                   set_sun calls are suppressed (guards in place)
##   hidden          no water at all
##
## Usage: DISPLAY=:99 godot --path . --script tools/probe_ocean_split.gd -- frames=30
##   optional: res=1280x800

const CHEAP_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;
void fragment() {
	ALBEDO = vec3(0.03, 0.11, 0.16);
	ROUGHNESS = 0.25;
}
"""

var _frames: int = 30


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		var t: String = s.substr(2) if s.begins_with("--") else s
		if t.begins_with("frames="):
			_frames = int(t.substr(7))
		elif t.begins_with("res="):
			var xy: PackedStringArray = t.substr(4).split("x")
			if xy.size() == 2:
				DisplayServer.window_set_size(Vector2i(int(xy[0]), int(xy[1])))
	call_deferred("_run")


func _measure(label: String) -> void:
	var times: Array = []
	var last: int = Time.get_ticks_usec()
	for i in _frames:
		await process_frame
		var now: int = Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
	var sorted: Array = times.duplicate()
	sorted.sort()
	var total: float = 0.0
	for v in times:
		total += float(v)
	print("SPLIT %-14s avg %8.1f ms  med %8.1f  p95 %8.1f  max %8.1f" % [
		label, total / float(times.size()), float(sorted[int(sorted.size() * 0.5)]),
		float(sorted[int(sorted.size() * 0.95)]), float(sorted[sorted.size() - 1])])


func _run() -> void:
	var dev = root.get_node_or_null("GodotDevBridge")
	if dev != null:
		dev.queue_free()
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 8:
		await process_frame
	main.hud.set_dialog({})
	for i in 10:
		await process_frame

	var water = main.water
	var real_mat: ShaderMaterial = water.material_override
	var real_mesh: Mesh = water.mesh

	await _measure("full")

	# B: same shader, far fewer vertices
	water.rebuild(Vector2(main.sim.ship.pos.x, main.sim.ship.pos.y))
	water.cell = 48
	water.rebuild(Vector2(main.sim.ship.pos.x, main.sim.ship.pos.y))
	await _measure("coarse_grid")
	water.cell = 128
	water.rebuild(Vector2(main.sim.ship.pos.x, main.sim.ship.pos.y))

	# C: same mesh, trivial fragment (isolates the per-pixel cost)
	var cheap := ShaderMaterial.new()
	cheap.shader = Shader.new()
	(cheap.shader as Shader).code = CHEAP_SHADER
	water.material_override = cheap
	await _measure("cheap_frag")
	water.material_override = real_mat

	# D: no water at all
	water.visible = false
	await _measure("hidden")
	water.visible = true
	await _measure("full_again")

	# E: how much of the frame is the HUD on top of that
	main.hud.visible = false
	await _measure("hud_off")
	main.hud.visible = true

	quit()
