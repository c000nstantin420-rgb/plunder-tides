extends SceneTree

## Settings panel screenshots (wave 12 §2) at phone and tablet sizes.
## usage: DISPLAY=:99 godot --path . --resolution 700x500 --script tools/shot_settings.gd


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


func _run() -> void:
	var sz := Vector2(root.size)
	print("WINDOW ", sz)
	var s = load("res://scripts/ui/settings_screen.gd").new()
	s.settings_path = ""
	s.save_path = ""
	root.add_child(s)
	await process_frame
	s.open({})
	s.layout_at(sz)
	for i in 4:
		await process_frame
	print("ROWS ", s.state()["row_count"], " cols=", s.state()["columns"])
	var tag: String = "%dx%d" % [int(sz.x), int(sz.y)]
	await _shot("res://shots/settings_%s.png" % tag)

	# the armed reset, so the danger styling is on the record too
	s.press("reset")
	s.press("reset")
	for i in 3:
		await process_frame
	await _shot("res://shots/settings_%s_sure.png" % tag)
	quit(0)
