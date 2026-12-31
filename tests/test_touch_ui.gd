extends SceneTree

## Touch-first UI contract: every panel must be closable with a finger on an iPad, and
## every button must be a target a fingertip can hit. There is no ESC on a tablet, so a
## panel without a close button is a trap.
## Run: godot --headless --path . --script tests/test_touch_ui.gd

const HUD = preload("res://scripts/ui/hud.gd")
const CrewScreen = preload("res://scripts/ui/crew_screen.gd")

const MIN_TOUCH := 48.0      # Apple/Android guidance, in pixels at 1x

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func _buttons(node: Node, out: Array = []) -> Array:
	for c in node.get_children():
		if c is Button:
			out.append(c)
		_buttons(c, out)
	return out


func _run() -> void:
	var hud = HUD.new()
	root.add_child(hud)
	await process_frame

	# --- the base controls exist and are published to the web test bridge
	var rects: Dictionary = hud.touch_rects()
	ok(rects.has("chart"), "chart has a touch button")
	ok(rects.has("crew"), "crew has a touch button")
	ok(rects.has("helm"), "helm has a touch button")
	ok(rects.has("joy"), "the joystick is published")
	for k in rects:
		var r: Array = rects[k]
		ok(float(r[2]) >= MIN_TOUCH and float(r[3]) >= MIN_TOUCH,
			"touch target '%s' is at least %d px" % [k, int(MIN_TOUCH)],
			"%dx%d" % [int(r[2]), int(r[3])])

	# --- a dialog with no options used to have no way out at all
	var closed: Array = [false]
	hud.dialog_closed.connect(func(): closed[0] = true)
	hud.set_dialog({"text": "An info card with nothing to choose."})
	await process_frame
	var extras: Array = hud._dlg_extra
	ok(extras.size() == 1, "an option-less dialog still gets a close button",
		"%d extra buttons" % extras.size())
	if extras.size() == 1:
		var cb: Button = extras[0]
		ok(cb.size.x >= MIN_TOUCH and cb.size.y >= MIN_TOUCH,
			"dialog close target is finger sized", "%dx%d" % [int(cb.size.x), int(cb.size.y)])
		cb.pressed.emit()
		ok(closed[0], "the close button emits dialog_closed")
	hud.set_dialog({})
	await process_frame
	ok(hud._dlg_extra.is_empty(), "closing a dialog frees its buttons")

	# --- option buttons are big enough and inside the panel
	hud.set_dialog({"text": "Port", "options": [
		{"label": "Buy", "cb": func(): pass},
		{"label": "Sell", "cb": func(): pass},
		{"label": "Set sail", "cb": func(): pass},
	]})
	await process_frame
	var opts: Array = hud._dlg_btns
	ok(opts.size() == 3, "three options build three buttons", str(opts.size()))
	var min_h: float = 1e9
	var min_w: float = 1e9
	for b in opts:
		min_h = minf(min_h, b.size.y)
		min_w = minf(min_w, b.size.x)
	ok(min_h >= MIN_TOUCH, "every option is at least %d px tall" % int(MIN_TOUCH), "%.0f" % min_h)
	ok(min_w >= 150.0, "every option is wide enough to read", "%.0f" % min_w)
	var panel: Rect2 = hud._dlg_rect
	var inside: bool = true
	for b in opts:
		if not panel.grow(1.0).encloses(Rect2(b.position, b.size)):
			inside = false
	ok(inside, "every option sits inside the dialog panel")
	hud.set_dialog({})

	# --- the two overlays each carry their own close control. The chart preloads DB at
	# compile time and DB is an autoload, which a --script run does not register, so the
	# chart is checked at source level instead of being instantiated.
	var crew_node = CrewScreen.new()
	root.add_child(crew_node)
	await process_frame
	crew_node.visible = true
	var btns: Array = _buttons(crew_node)
	var big: float = 0.0
	for b in btns:
		big = maxf(big, minf(b.size.x, b.size.y))
	ok(btns.size() >= 1, "crew_screen has a close button", "%d buttons" % btns.size())
	ok(big >= MIN_TOUCH, "crew_screen close button is finger sized", "%.0f px" % big)
	var chart_src: String = FileAccess.get_file_as_string("res://scripts/ui/chart.gd")
	ok(chart_src.contains("close_btn"), "chart builds a close button")
	ok(chart_src.contains("close_btn.pressed.connect(hide_chart)"),
		"chart close button calls hide_chart")
	ok(chart_src.contains("offset_left = -88.0"), "chart close button keeps its 64 px size")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
