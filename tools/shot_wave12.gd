extends SceneTree

## Wave-12 proof frames: the whaling loop with a visible iron and tow line, the settings
## panel, and the tutorial card — all taken from a real booted game scene, not a rig.
## usage: DISPLAY=:99 godot --path . --script tools/shot_wave12.gd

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


## The sea step, exactly what _physics_process runs.
func _sea(dt: float) -> void:
	main.world_time += dt
	main._whale_step(dt)


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	main.set_physics_process(false)
	# the wave-11 onboarding card fires 0.75 s after boot and would sit over the whale
	main.hud.set_dialog({})
	if main.hud.onboarding != null:
		main.hud.onboarding.close()
	# HIDE the tutorial card for the whaling frames, so the HUD cue is shot in its
	# no-card position too; the card comes back for its own frame at the end
	main.tutorial_screen.close()
	print("BOOT whale=", main.whale_state())

	# --- 1. a surfaced whale under the bow, an iron in her and a line paying out
	main.sim.ship.pos = main.sim.ship.pos + Vector2(900.0, 600.0)
	main.sim.ship.speed = 0.6
	var id: String = ""
	for i in 600:
		_sea(0.1)
		for pod in main._whale_sea.pods():
			for w in (pod as Dictionary)["whales"]:
				if String((w as Dictionary).get("chapter", "")) == "surface":
					id = String((w as Dictionary)["id"])
		if id != "":
			break
	print("SURFACED ", id, " at t=", snappedf(main.world_time, 0.1))
	var w: Dictionary = main._whale_sea.whale(id)
	main.sim.ship.pos = Vector2(w["pos"]) + Vector2(12.0, 4.0)
	main.sim.ship.speed = 1.0
	main._whale_harpoon()
	print("HARPOONED ", main.whale_state(), " ", main.log_lines[0])
	# fly the iron, then let the line come taut
	for i in 26:
		w = main._whale_sea.whale(id)
		if w.is_empty():
			break
		main.sim.ship.pos = Vector2(w["pos"]) + Vector2(12.0, 4.0)
		main.sim.ship.speed = 0.9
		_sea(0.05)
	main._refresh_focus()
	main.cam_rig.set_focus(Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y), true)
	main.cam_rig.dist = 52.0
	main.cam_rig.pitch_deg = 38.0
	print("ROPE ", main._harpoons.size(), " visible=", (main._harpoons[0]["rope"] as MeshInstance3D).visible if main._harpoons.size() > 0 else "none")
	await _frames(6)
	print("SCREEN boat=", main.cam_rig.cam.unproject_position(Vector3(main.sim.ship.pos.x, 1.0, main.sim.ship.pos.y)),
		" whale=", main.cam_rig.cam.unproject_position(main._harpoons[0]["state"]["whale"]) if main._harpoons.size() > 0 else "?")
	await _shot("res://shots/w12_whaling.png")

	# --- 2. closer: the animal herself, the iron on her flank, the line to the boat
	if main._harpoons.size() > 0:
		var st: Dictionary = main._harpoons[0]["state"]
		var mid: Vector3 = (Vector3(main.sim.ship.pos.x, 0.0, main.sim.ship.pos.y) + (st["whale"] as Vector3)) * 0.5
		main.cam_rig.set_focus(mid, true)
	main.cam_rig.dist = 20.0
	main.cam_rig.pitch_deg = 18.0
	await _frames(6)
	print("SCREEN close boat=", main.cam_rig.cam.unproject_position(Vector3(main.sim.ship.pos.x, 1.0, main.sim.ship.pos.y)),
		" whale=", main.cam_rig.cam.unproject_position(main._harpoons[0]["state"]["whale"]) if main._harpoons.size() > 0 else "?")
	await _shot("res://shots/w12_whale_close.png")

	# --- 3. the settings panel, with the reset armed so the danger styling shows
	main._whale_hint = "WHALE 12 m · HARPOON [H]"
	main._toggle_settings()
	main.settings_screen.press("reset")
	main.settings_screen.press("reset")
	await _frames(6)
	await _shot("res://shots/w12_settings.png")
	main.settings_screen.close()

	# --- 4. the tutorial card over the sea
	main.sim.ship.pos = main.sim.ship.pos + Vector2(40.0, 0.0)
	main._tutorial_step(0.1)
	main._tut_card_step = -1
	main._tutorial_step(0.1)
	await _frames(6)
	await _shot("res://shots/w12_tutorial.png")

	print("DONE")
	quit(0)
