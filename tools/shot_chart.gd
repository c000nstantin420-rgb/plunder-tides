extends SceneTree

## Chart frames (wave 13): the chart as the player meets it. The chart hides the HUD and
## closes the tutorial card itself, so the landscape frames are the real modal, taken from
## a booted game.
## usage: DISPLAY=:99 godot --path . --resolution 1280x800 --script tools/shot_chart.gd -- 1280x800 open
##        DISPLAY=:99 godot --path . --resolution 1280x800 --script tools/shot_chart.gd -- 1280x800 course
##        DISPLAY=:99 godot --path . --resolution 720x1280  --script tools/shot_chart.gd -- 720x1280 portrait
##        ... solo  -> chart only, no game scene (for when a sibling has main.gd mid-edit)

var main
var tag := "1280x800"
var mode := "open"
var solo := false


func _initialize() -> void:
	call_deferred("_run")


func _args() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() > 0:
		tag = String(a[0])
	if a.size() > 1:
		mode = String(a[1])
	if a.size() > 2 and String(a[2]) == "solo":
		solo = true


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path, " ", img.get_width(), "x", img.get_height())


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	_args()
	if solo:
		await _run_solo()
		quit(0)
		return
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	# the project stretches a 1280x800 canvas; for the portrait frame the chart has to see
	# the phone's real 720x1280 pixels, so the content scale is switched off for that shot
	if tag != "1280x800":
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		root.content_scale_size = Vector2i(0, 0)
		await _frames(2)
	main.set_physics_process(false)
	main.hud.set_dialog({})
	if main.hud.onboarding != null:
		main.hud.onboarding.close()
	# put the tutorial card on screen the way the playtest found it
	main._tut_card_step = -1
	main._tutorial_step(0.1)
	main._tutorial_step(0.1)
	print("CARD open=", main.tutorial_screen.is_open(), " rect=", main.tutorial_screen.state()["panel_rect"])
	main._toggle_chart()
	await _frames(6)
	_report()
	if mode == "course":
		_tap_port()
		await _frames(4)
		print("COURSE ", main.chart.state()["course"])
		var cm = main.get("course")
		if cm != null:
			print("GAME course_target=", cm.target(), " autopilot=", cm.autopilot())
	await _frames(4)
	var name: String = "chart_open" if mode == "open" else "chart_course_set"
	if tag == "720x1280":
		name = "chart_portrait"
	await _shot("res://shots/%s.png" % name)
	quit(0)


func _report() -> void:
	var st: Dictionary = main.chart.state()
	print("HUD visible=", main.hud.visible, " card open=", main.tutorial_screen.is_open())
	print("SAFE ", st["safe_rect"], " PLATE ", st["interactive_rect"], " OVERLAP ", st["hud_overlap"])
	print("CLOSE ", st["close"], " MODAL ", st["modal"], " CARD ", st["tutorial_card"])


## Tap the farthest port that still sits in the middle of the plate: the haul a player
## would actually plan, not the speck under the ship.
func _tap_port() -> void:
	var st: Dictionary = main.chart.state()
	var area: Array = st["interactive_rect"]
	var box := Rect2(float(area[0]) + float(area[2]) * 0.15, float(area[1]) + float(area[3]) * 0.15,
		float(area[2]) * 0.7, float(area[3]) * 0.7)
	var best: Dictionary = {}
	var best_d: float = -1.0
	for p in st["ports"]:
		var pd: Dictionary = p
		var pp := Vector2(float(pd["pos"][0]), float(pd["pos"][1]))
		if not box.has_point(pp):
			continue
		var d: float = float(pd.get("dist", 0.0))
		if d > best_d:
			best_d = d
			best = pd
	if best.is_empty():
		best = (st["ports"] as Array)[0]
	var bp := Vector2(float(best["pos"][0]), float(best["pos"][1]))
	print("TAP ", best["name"], " at ", bp, " ", best.get("dist", 0.0), " m out")
	main.chart.tap_at(bp)


# ------------------------------------------------------------------ standalone chart

class SoloWorld:
	var islands: Array = []
	var route_list: Array = []
	var port_list: Array = []
	var names: Array = ["Moon Channel", "Blackwater Reach", "The Narrows"]

	func ports() -> Array:
		return port_list

	func trade_routes() -> Array:
		return route_list

	func region(_x: float, _y: float) -> Dictionary:
		return {"name": "Moon Channel", "danger": 0.4}

	func chunk_features(ci: int, cj: int) -> Dictionary:
		var out: Array = []
		for i in islands.size():
			var isl: Dictionary = islands[i]
			var cell := Vector2i(int(floor((isl["center"] as Vector2).x / 256.0)),
				int(floor((isl["center"] as Vector2).y / 256.0)))
			if cell == Vector2i(ci, cj):
				out.append(isl)
		return {"islands": out}


func _run_solo() -> void:
	var chart = load("res://scripts/ui/chart.gd").new()
	root.add_child(chart)
	await process_frame
	chart.root.size = Vector2(1280, 800) if tag == "1280x800" else Vector2(720, 1280)
	var w = SoloWorld.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var centre := Vector2.ZERO
	for i in 9:
		var ang: float = TAU * float(i) / 9.0
		var r: float = 420.0 + 260.0 * rng.randf()
		var c: Vector2 = centre + Vector2(cos(ang), sin(ang)) * r
		w.islands.append({"id": "isl_%d" % i, "center": c, "radius": 70.0 + 60.0 * rng.randf()})
	var pnames: Array = ["Ravenmouth", "Galewick", "Hawkhaven", "Gallowsstrand", "Tideharbour",
		"Coralquay", "Sharkquay", "Bilgehaven", "Amberstrand", "Greberoad", "Barnaclecove"]
	for i in pnames.size():
		var ang2: float = TAU * float(i) / float(pnames.size()) + 0.3
		var r2: float = 700.0 + 180.0 * float(i % 3)
		var pp: Vector2 = centre + Vector2(cos(ang2), sin(ang2)) * r2
		w.port_list.append({"id": "port_%d" % i, "name": pnames[i], "pos": pp,
			"type": "naval" if i % 4 == 3 else "port",
			"services": ["black_market"] if i == 5 else []})
	for i in range(0, pnames.size() - 1, 2):
		w.route_list.append({"from": "port_%d" % i, "to": "port_%d" % (i + 1), "danger": 0.12 * float(i % 5)})
	chart.world = w
	chart.ports = w.ports()
	chart.routes = w.trade_routes()
	chart.player_pos = Vector2.ZERO
	chart.player_heading = 0.62
	chart.range_m = 3000.0
	chart.enemies = [
		{"id": "e1", "pos": Vector2(280, -260), "heading": 1.1, "def_id": "sloop",
			"kind": "pirate", "name": "Black Gull", "naval": false},
	]
	chart.wrecks_override = [{"id": "w1", "pos": Vector2(-360, 260), "gold": 1234, "name": "wreck", "kind": "wreck"}]
	chart.show_chart()
	await _frames(6)
	var st: Dictionary = chart.state()
	print("SOLO SAFE ", st["safe_rect"], " PLATE ", st["interactive_rect"], " OVERLAP ", st["hud_overlap"])
	if mode == "course":
		var best: Dictionary = {}
		var best_d: float = 1e9
		for p in st["ports"]:
			var pd: Dictionary = p
			var pp := Vector2(float(pd["pos"][0]), float(pd["pos"][1]))
			var d: float = pp.distance_to(Vector2(640.0, 380.0))
			if d < best_d:
				best_d = d
				best = pd
		chart.tap_at(Vector2(float(best["pos"][0]), float(best["pos"][1])))
		await _frames(4)
		print("SOLO COURSE ", chart.state()["course"])
	var name2: String = "chart_open" if mode == "open" else "chart_course_set"
	if tag == "720x1280":
		name2 = "chart_portrait"
	await _shot("res://shots/%s.png" % name2)
