extends SceneTree
## Probe 2: tap with window coordinates (as a real finger would) vs canvas coordinates,
## and print the canvas size each window size produces under canvas_items stretch.
## Run: godot --headless --path . --script tools/probe_dock_input.gd

const HUD = preload("res://scripts/ui/hud.gd")

var fired: Array = []

func _initialize() -> void:
	call_deferred("_run")

func _tap_window(p: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = p
	down.global_position = p
	Input.parse_input_event(down)
	await process_frame
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = p
	up.global_position = p
	Input.parse_input_event(up)
	await process_frame

func _run() -> void:
	for sz in [Vector2(1280, 800), Vector2(1024, 768), Vector2(700, 500), Vector2(720, 1280)]:
		root.size = Vector2i(int(sz.x), int(sz.y))
		await process_frame
		var hud = HUD.new()
		root.add_child(hud)
		await process_frame
		fired.clear()
		var opts: Array = []
		for label in ["Market", "Shipyard", "Tavern", "Governor", "Charts", "Prisoners", "Contracts", "Fit-out", "Set sail"]:
			opts.append({"label": label, "cb": func(): fired.append(label)})
		hud.set_dialog({"title": "Port Royal", "text": "The quay is busy.", "options": opts})
		await process_frame
		var canvas: Vector2 = hud.root_ctl.size
		var win: Vector2 = Vector2(root.size)
		var scale: float = minf(win.x / canvas.x, win.y / canvas.y)
		print("WIN %.0fx%.0f  canvas=%.0fx%.0f  scale=%.3f  panel=%s" % [win.x, win.y, canvas.x, canvas.y, scale, str(hud._dlg_rect)])
		var b0 = hud._dlg_btns[0]
		var centre: Vector2 = b0.get_global_rect().get_center()
		print("   b0 canvas centre=%s -> window=%s" % [str(centre), str(centre * scale)])
		await _tap_window(centre * scale)
		print("   tap window: fired=%s" % str(fired))
		fired.clear()
		await _tap_window(centre)
		print("   tap canvas: fired=%s" % str(fired))
		hud.queue_free()
		await process_frame
	quit(0)
