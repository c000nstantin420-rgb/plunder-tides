extends SceneTree
## Frames for the sea-prompt gate: the HUD at boot (step 1, lesson hull 330 m off) and
## the same view on step 6, where the lesson hull IS the fight. The prompt line and the
## "ENEMY  N m" readout must be absent in the first and present in the second.
## usage: DISPLAY=:99 godot --path . --script tools/shot_prompt.gd

var main = null


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 40:
		await process_frame
	main.set_physics_process(false)
	var foe = null
	for e in main.enemies:
		if bool((e as Dictionary).get("tutorial_foe", false)):
			foe = e
	print("STEP1 index=%d card=%s prompt='%s' dist=%.1f foe=%s" % [main._tut.index(),
		str(main.tutorial_screen.is_open()), main._engage_prompt(), float(main._enemy_dist_m()),
		str(foe != null)])
	await _shot("res://shots/prompt_step1.png")
	main._tut._index = 5
	main._tut_sync_card()
	for i in 6:
		await process_frame
	print("STEP6 index=%d card=%s prompt='%s' dist=%.1f" % [main._tut.index(),
		str(main.tutorial_screen.is_open()), main._engage_prompt(), float(main._enemy_dist_m())])
	await _shot("res://shots/prompt_step6.png")
	quit(0)
