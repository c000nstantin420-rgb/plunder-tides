extends SceneTree

## Playtest-2 probe: is this a real windowed run, are autoloads present, how fast is
## the frame rate, and does Input.parse_input_event reach a HUD button?

var main
var game


func _initialize() -> void:
	call_deferred("_run")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	game = root.get_node_or_null("Game")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	print("DISPLAY driver=", DisplayServer.get_name(), " window=", DisplayServer.window_get_size(),
		" vp=", root.get_visible_rect().size)
	print("AUTOLOAD Game=", str(game), " DB=", str(root.get_node_or_null("DB")),
		" Bus=", str(root.get_node_or_null("Bus")))
	await frames(40)
	print("t=", main.world_time, " pos=", main.sim.ship.pos, " speed=", main.sim.ship.speed)
	var st: Dictionary = main.hud_state()
	print("HUD region=", st.get("region", "?"), " gold=", st.get("gold", "?"), " prompt=", st.get("prompt", "?"))
	print("tut idx=", main._tut.index(), " active=", main._tut_active, " card=", main.tutorial_screen.is_open())
	print("log=", main.log_lines)
	print("foe=", main.enemies.size(), " foes=", str(main.enemies.map(func(e): return [String(e.def_id), String(e.kind), int(main.sim.ship.pos.distance_to(e.sim.ship.pos))])))
	# --- does Input.parse_input_event reach a Control? tap the helm button -----------
	var rects: Dictionary = main.hud.touch_rects()
	print("RECTS keys=", rects.keys())
	if rects.has("helm"):
		var r: Array = rects["helm"]
		var c := Vector2(float(r[0]) + float(r[2]) * 0.5, float(r[1]) + float(r[3]) * 0.5)
		var down := InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = c
		down.global_position = c
		Input.parse_input_event(down)
		await frames(2)
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		up.position = c
		up.global_position = c
		Input.parse_input_event(up)
		await frames(3)
		print("PARSE helm tap -> course_on=", str(main.hud_state().get("course_on", "?")), " rect=", str(r))
	# --- joystick through the same path -------------------------------------------
	var jr: Array = rects.get("joy", [0, 0, 0, 0])
	print("JOY rect=", str(jr), " vec=", str(main.hud.joy_vec))
	var jc := Vector2(float(jr[0]) + float(jr[2]) * 0.5, float(jr[1]) + float(jr[3]) * 0.5)
	var t1 := InputEventScreenTouch.new()
	t1.index = 0
	t1.pressed = true
	t1.position = jc + Vector2(0, -76)
	Input.parse_input_event(t1)
	await frames(2)
	print("JOY parse down -> vec=", str(main.hud.joy_vec))
	var t2 := InputEventScreenTouch.new()
	t2.index = 0
	t2.pressed = false
	t2.position = jc
	Input.parse_input_event(t2)
	await frames(2)
	print("JOY parse up -> vec=", str(main.hud.joy_vec))
	print("fps=", Engine.get_frames_per_second())
	quit(0)
