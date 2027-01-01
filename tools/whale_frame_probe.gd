extends SceneTree
## Whale colour probe: renders the gameplay camera with an exact pixel mask.
##
## The parent rig's silhouette pairs differ by the animated water as well as by
## the whale, so a diff mask drifts as the whale gets darker. This probe renders
## three frames from one frozen scene:
##
##   shots/p_whale_lit.png   the real material — what the player sees
##   shots/p_whale_id.png    the whale in a flat magenta unshaded material, so
##                           the mask is exactly the animal's pixels
##   shots/p_whale_dry.png   the whale with the water hidden, same camera
##
## Run: DISPLAY=:99 godot --path . --script tools/whale_frame_probe.gd

var main


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _find_water(from: Vector2) -> Vector2:
	for ring in 26:
		for i in 12:
			var a: float = TAU * float(i) / 12.0
			var q: Vector2 = from + Vector2(cos(a), sin(a)) * (120.0 + float(ring) * 90.0)
			if not main.world.is_land(q.x, q.y) and main.world.height(q.x, q.y) < -8.0:
				return q
	return from


func _albedo_mat() -> StandardMaterial3D:
	# unshaded, vertex colours straight through: the frame the mesh paints
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _id_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.0, 1.0)
	m.vertex_color_use_as_albedo = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Band statistics over the whale's own pixels: the mask comes from the magenta
## pass, the band from the albedo pass (dorsal = painted back, flank = painted
## side), so the numbers do not depend on where she happens to sit in the frame.
func _report_bands() -> void:
	var id: Image = Image.load_from_file(ProjectSettings.globalize_path("res://shots/p_whale_id.png"))
	var lit: Image = Image.load_from_file(ProjectSettings.globalize_path("res://shots/p_whale_lit.png"))
	var alb: Image = Image.load_from_file(ProjectSettings.globalize_path("res://shots/p_whale_albedo.png"))
	if id == null or lit == null or alb == null:
		print("BANDS missing frames")
		return
	var w: int = id.get_width()
	var h: int = id.get_height()
	var acc := {"dorsal": [0, 0.0, 0.0, 0.0], "flank": [0, 0.0, 0.0, 0.0]}
	for y in h:
		for x in w:
			var c: Color = id.get_pixel(x, y)
			if c.r < 0.85 or c.g > 0.25 or c.b < 0.85:
				continue
			var a: Color = alb.get_pixel(x, y)
			var al: float = 0.2126 * a.r + 0.7152 * a.g + 0.0722 * a.b
			var key: String = ""
			if al < 0.30:
				key = "dorsal"
			elif al >= 0.35 and al <= 0.62:
				key = "flank"
			if key == "":
				continue
			var l: Color = lit.get_pixel(x, y)
			var e: Array = acc[key]
			e[0] = int(e[0]) + 1
			e[1] = float(e[1]) + l.r
			e[2] = float(e[2]) + l.g
			e[3] = float(e[3]) + l.b
	for k in ["dorsal", "flank"]:
		var e2: Array = acc[k]
		var n: int = int(e2[0])
		if n == 0:
			print("BAND %s n=0" % k)
			continue
		var r3: float = float(e2[1]) / float(n)
		var g3: float = float(e2[2]) / float(n)
		var b3: float = float(e2[3]) / float(n)
		var lu: float = 0.2126 * r3 + 0.7152 * g3 + 0.0722 * b3
		print("BAND %s n=%d rgb=(%.3f, %.3f, %.3f) lum=%.3f b-r=%+.3f blue_ge_red=%s"
			% [k, n, r3, g3, b3, lu, b3 - r3, str(b3 >= r3)])


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(34)
	# Only physics is stopped, exactly like the parent rig: the whale manager runs
	# out of _physics_process, and a view the sea does not know about is freed the
	# next frame. _refresh_focus stays alive so the water is in its live state.
	main.set_physics_process(false)
	main.hud.set_dialog({})
	if main.hud.onboarding != null:
		main.hud.onboarding.close()
	if main.tutorial_screen != null:
		main.tutorial_screen.close()

	var sea: Vector2 = _find_water(main.sim.ship.pos)
	main.sim.ship.pos = sea + Vector2(26.0, 0.0)
	var at: Vector2 = sea + Vector2(-6.0, 0.0)
	var w := {
		"id": "probe", "length": 17.4, "chapter": "surface", "pos": at,
		"heading": 0.0, "state": "surface", "calf": false,
	}
	var view: Dictionary = main._whale_view("probe", w)
	main._place_whale(view, w, 0.0)
	var node: Node3D = view["node"]
	# frame the animal herself, not a fixed height: her ride height follows the
	# wave, and a camera aimed at a fixed y measures a different part of her body
	# depending on the phase — the numbers then move with the sea, not the palette
	var mid := Vector3(at.x, node.position.y + 0.55, at.y)
	main.world_time = 3.0
	if main.water != null:
		main.water.set_wind(9.0, Vector2(1, 0))
	main.cam_rig.pitch_deg = 56.0
	main.cam_rig.dist = 120.0
	main.cam_rig.set_focus(mid, true)
	for i in 8:
		main._place_whale(view, w, 0.05)
		mid = Vector3(at.x, node.position.y + 0.55, at.y)
		main.cam_rig.set_focus(mid)
		main.world_time += 0.05
		await process_frame
	print("CAM ", var_to_str(main.cam_rig.cam.global_transform), " fov=", main.cam_rig.cam.fov)
	print("WHALE y=", node.position.y, " scale=", node.scale)

	# 1. what the player sees
	await _shot("res://shots/p_whale_lit.png")
	main.set_process(false)
	main.cam_rig.set_focus(mid, true)
	await _frames(3)

	# 2. exact mask: flat magenta, unshaded
	var idm: StandardMaterial3D = _id_mat()
	var saved: Array = []
	for c in node.get_children():
		if c is MeshInstance3D:
			saved.append([(c as MeshInstance3D), (c as MeshInstance3D).material_override])
			(c as MeshInstance3D).material_override = idm
	await _frames(2)
	await _shot("res://shots/p_whale_id.png")

	# 2b. the vertex colours alone, so every pixel can be tied to the ramp stop
	var alb: StandardMaterial3D = _albedo_mat()
	for s in saved:
		(s[0] as MeshInstance3D).material_override = alb
	await _frames(2)
	await _shot("res://shots/p_whale_albedo.png")

	# 3. the same animal with no water in frame: her shading alone
	for s in saved:
		(s[0] as MeshInstance3D).material_override = s[1]
	if main.water != null:
		main.water.visible = false
	await _frames(2)
	await _shot("res://shots/p_whale_dry.png")
	if main.water != null:
		main.water.visible = true

	_report_bands()

	# 4. background with the whale hidden, for reference
	node.visible = false
	await _frames(2)
	await _shot("res://shots/p_whale_bg.png")
	node.visible = true
	print("DONE")
	quit(0)
