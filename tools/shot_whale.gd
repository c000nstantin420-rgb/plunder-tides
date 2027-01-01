extends SceneTree

## Whale proof frames: the rebuilt mesh shot from the gameplay camera and from
## three inspection angles, over real open water in a real booted scene.
## usage: DISPLAY=:99 godot --path . --script tools/shot_whale.gd

var main
var whale_id := "shot"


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


## Focus the camera on the animal and hold it there for the awaited frames.
func _aim(p: Vector3, pitch: float, dist: float) -> void:
	main.cam_rig.pitch_deg = pitch
	main.cam_rig.dist = dist
	main.cam_rig.set_focus(p, true)


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(34)
	main.set_physics_process(false)
	main.hud.set_dialog({})
	if main.hud.onboarding != null:
		main.hud.onboarding.close()
	if main.tutorial_screen != null:
		main.tutorial_screen.close()

	var sea: Vector2 = _find_water(main.sim.ship.pos)
	main.sim.ship.pos = sea + Vector2(26.0, 0.0)
	main.sim.ship.speed = 0.4
	var at: Vector2 = sea + Vector2(-6.0, 0.0)
	print("SEA ", sea, " depth ", main.world.height(sea.x, sea.y),
		" land ", main.world.is_land(sea.x, sea.y))

	# one surfaced animal, built by the game's own view code
	var w := {
		"id": whale_id, "length": 17.4, "chapter": "surface", "pos": at,
		"heading": 0.0, "state": "surface", "calf": false,
	}
	var view: Dictionary = main._whale_view(whale_id, w)
	main._place_whale(view, w, 0.016)
	print("WHALE node=", view["node"].name, " scale=", view["scale"],
		" y=", view["node"].position.y, " pos=", view["node"].position)
	var mid := Vector3(at.x, 0.6, at.y)
	main.world_time = 3.0
	if main.water != null:
		main.water.set_wind(9.0, Vector2(1, 0))

	# 1. the gameplay camera: pitch 56, dist 120, fov 38
	_aim(mid, 56.0, 120.0)
	for i in 8:
		main.cam_rig.set_focus(mid)
		main.world_time += 0.05
		main._place_whale(view, w, 0.05)
		await process_frame
	await _shot("res://shots/w13_whale_gameplay120.png")

	# 2. same camera, animal closer to the lens (the framing a player actually gets)
	_aim(mid + Vector3(0.0, 0.0, 0.0), 56.0, 60.0)
	for i in 8:
		main.cam_rig.set_focus(mid)
		main.world_time += 0.05
		main._place_whale(view, w, 0.05)
		await process_frame
	await _shot("res://shots/w13_whale_gameplay60.png")

	# 3. close three-quarter: the head, the jaw line, the eye band
	_aim(mid + Vector3(0.0, 0.4, 0.0), 22.0, 26.0)
	for i in 8:
		main.cam_rig.set_focus(mid)
		main.world_time += 0.05
		main._place_whale(view, w, 0.05)
		await process_frame
	await _shot("res://shots/w13_whale_close.png")

	# 4. low bow-on: silhouette against the sky, the head's blunt nose
	_aim(mid + Vector3(0.0, 1.6, 0.0), 7.0, 34.0)
	for i in 8:
		main.cam_rig.set_focus(mid)
		main.world_time += 0.05
		main._place_whale(view, w, 0.05)
		await process_frame
	await _shot("res://shots/w13_whale_bow.png")

	# 5. plan view from above: the back, the humps, the fluke's two lobes
	_aim(mid, 84.0, 34.0)
	for i in 8:
		main.cam_rig.set_focus(mid)
		main.world_time += 0.05
		main._place_whale(view, w, 0.05)
		await process_frame
	await _shot("res://shots/w13_whale_plan.png")

	# 6. astern: the fluke above the waterline
	_aim(mid + Vector3(0.0, 0.5, -8.0), 16.0, 22.0)
	for i in 8:
		main.cam_rig.set_focus(mid)
		main.world_time += 0.05
		main._place_whale(view, w, 0.05)
		await process_frame
	await _shot("res://shots/w13_whale_fluke.png")

	# 7. silhouette proof: the same two frames with the animal hidden, so the
	#    differenced image is exactly the whale's footprint in pixels
	var node: Node3D = view["node"]
	for spec in [[56.0, 120.0, "gameplay120"], [56.0, 60.0, "gameplay60"],
			[20.0, 26.0, "close"], [84.0, 34.0, "plan"], [8.0, 34.0, "bow"]]:
		var pitch: float = float(spec[0])
		var dist: float = float(spec[1])
		var tag: String = String(spec[2])
		_aim(mid, pitch, dist)
		node.visible = true
		for i in 4:
			main.cam_rig.set_focus(mid)
			await process_frame
		await _shot("res://shots/w13_sil_%s_on.png" % tag)
		node.visible = false
		for i in 4:
			main.cam_rig.set_focus(mid)
			await process_frame
		await _shot("res://shots/w13_sil_%s_off.png" % tag)
		node.visible = true

	# 8. diagnostic pair with the water hidden: with no animated shader in frame the
	#    differenced image is the animal alone, so her rendered shading is readable
	main.water.visible = false
	for spec in [[30.0, 30.0, "dry"], [56.0, 60.0, "drygame"]]:
		var p2: float = float(spec[0])
		var d2: float = float(spec[1])
		var tag2: String = String(spec[2])
		_aim(mid, p2, d2)
		node.visible = true
		for i in 3:
			main.cam_rig.set_focus(mid)
			await process_frame
		await _shot("res://shots/w13_dry_%s_on.png" % tag2)
		print("XFORM ", tag2, " cam=", var_to_str(main.cam_rig.cam.global_transform),
			" fov=", main.cam_rig.cam.fov, " whale=", var_to_str(node.global_transform))
		node.visible = false
		for i in 3:
			main.cam_rig.set_focus(mid)
			await process_frame
		await _shot("res://shots/w13_dry_%s_off.png" % tag2)
		node.visible = true
	main.water.visible = true

	print("DONE")
	quit(0)
