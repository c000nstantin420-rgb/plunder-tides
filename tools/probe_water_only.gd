extends SceneTree
## Ocean-only render harness (tools/probe_water_only.gd): the water sheet, a camera
## and a world, with no main.tscn — so the shader and the sheet can be timed even
## while another writer's scene file is mid-edit.
##
## Usage: DISPLAY=:99 godot --path . --script tools/probe_water_only.gd -- frames=25

var _frames: int = 25
var _shot: String = ""
var _shader_path: String = ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		var t: String = s.substr(2) if s.begins_with("--") else s
		if t.begins_with("frames="):
			_frames = int(t.substr(7))
		elif t.begins_with("shot="):
			_shot = t.substr(5)
		elif t.begins_with("shader="):
			_shader_path = t.substr(7)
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
	print("WATER %-12s avg %7.1f ms  med %7.1f  p95 %7.1f" % [
		label, total / float(times.size()), float(sorted[int(sorted.size() * 0.5)]),
		float(sorted[int(sorted.size() * 0.95)])])


func _run() -> void:
	var dev = root.get_node_or_null("GodotDevBridge")
	if dev != null:
		dev.queue_free()
	var WG = load("res://scripts/world/world_gen.gd")
	var world = WG.new(20261231)
	var scn := Node3D.new()
	root.add_child(scn)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.26, 0.43, 0.51)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.44, 0.52, 0.64)
	e.ambient_light_energy = 0.72
	env.environment = e
	scn.add_child(env)

	var cam := Camera3D.new()
	cam.fov = 38.0
	cam.near = 2.0
	cam.far = 1400.0
	cam.current = true
	scn.add_child(cam)
	var pitch: float = deg_to_rad(56.0)
	var dist: float = 120.0
	var focus := Vector3(120.0, 0.0, 120.0)
	cam.position = focus + Vector3(0.0, sin(pitch) * dist, cos(pitch) * dist)
	cam.rotation = Vector3(-pitch, 0.0, 0.0)

	var WaterBody = load("res://scripts/render/water_body.gd")
	var wb = WaterBody.new()
	scn.add_child(wb)
	wb.setup(world)
	if _shader_path != "":
		# A/B the shader against a saved copy: same sheet, same camera, only the
		# shader text differs. `Shader.code` from a plain file works because the
		# shader is a text resource, not a packed one.
		var txt: String = FileAccess.get_file_as_string(_shader_path)
		var sh := Shader.new()
		sh.code = txt
		var m := ShaderMaterial.new()
		m.shader = sh
		wb.material_override = m
		wb.set_wind(13.0, Vector2(0.94, 0.34))
		print("SHADER swapped from ", _shader_path, " bytes=", txt.length())
	wb.set_focus(Vector2(120.0, 120.0))
	# Pin every uniform that carries state, so the before/after frames are the same
	# wave phase and the same weather — a pixel diff between the two shaders is then
	# meaningful instead of noise.
	var mat: ShaderMaterial = wb.material_override
	mat.set_shader_parameter("wind_speed", 13.0)
	mat.set_shader_parameter("wind_dir", Vector2(0.94, 0.34).normalized())
	mat.set_shader_parameter("time", 4.0)
	mat.set_shader_parameter("wave_amp", 1.0)
	mat.set_shader_parameter("wave_speed", 1.0)
	mat.set_shader_parameter("foam_amount", 1.0)
	var Ocean = load("res://scripts/render/ocean.gd")
	mat.set_shader_parameter("light_dir", Ocean.sun_vector(12.0, 30.0))

	for i in 20:
		await process_frame

	if _shot != "":
		await RenderingServer.frame_post_draw
		var img: Image = root.get_viewport().get_texture().get_image()
		img.save_png(_shot)
		print("SHOT ", _shot, " ", img.get_width(), "x", img.get_height())

	await _measure("full")
	# the same sheet with a trivial fragment shader: how much is the per-pixel work
	var cf := ShaderMaterial.new()
	cf.shader = Shader.new()
	(cf.shader as Shader).code = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_schlick_ggx;
void fragment() { ALBEDO = vec3(0.03, 0.11, 0.16); ROUGHNESS = 0.25; }
"""
	var real_mat: ShaderMaterial = wb.material_override
	wb.material_override = cf
	await _measure("cheap_frag")
	wb.material_override = real_mat
	await _measure("full_again")
	quit()
