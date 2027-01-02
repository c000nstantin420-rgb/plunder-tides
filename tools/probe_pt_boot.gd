extends SceneTree

## Calibration probe: what does a real boot actually look like for the tutorial driver?
## usage: DISPLAY=:99 godot --path . --script tools/probe_pt_boot.gd

var main


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _gp(g, k: String):
	if g == null:
		return "<nogame>"
	var pl = g.get("player")
	if pl is Dictionary:
		return (pl as Dictionary).get(k, "<unset>")
	return "<noplayer>"


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(30)
	print("FRAME1 fps=", Engine.get_frames_per_second(), " world_time=", main.world_time)
	var g = root.get_node_or_null("Game")
	print("GAME node=", g)
	if g != null:
		print("player=", g.player)
	print("wind=", main._wind_field())
	print("point=", _gp(g, "point_of_sail"))
	print("hull=", main.sim.ship.hull, " speed=", main.sim.ship.speed, " sail=", main.sim.ship.sail_open)
	print("tut=", main._tut.index(), " ctx=", main._tut_ctx)
	print("enemies=", main.enemies.size())
	for e in main.enemies:
		print("  ", e.def_id, " ", e.name, " hull=", e.sim.ship.hull, " crew=", e.sim.crew_alive().size(),
			" dist=", main.sim.ship.pos.distance_to(e.sim.ship.pos))
	print("onboarding open=", main.hud.onboarding_open(), " card=", main.tutorial_screen.is_open())
	print("ports=", main.ports.size())
	for p in main.ports:
		print("  port ", p.id, " ", p.name, " at ", p.pos, " d=", main.sim.ship.pos.distance_to(p.pos))
	print("DONE")
	quit(0)
