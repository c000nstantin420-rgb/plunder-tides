extends SceneTree

## Steering probe: is a skiff able to bring a fleeing fisher inside 70 m at all?
## usage: DISPLAY=:99 godot --path . --script tools/probe_pt_engage.gd

var main


func _initialize() -> void:
	call_deferred("_run")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(30)
	if main.hud.onboarding_open():
		main.hud.onboarding.skip()
	main.hud.set_dialog({})
	main._tut_active = true
	main._tut.reset()
	var foe = main._closest_enemy(6000.0)
	print("foe def=", foe.def_id, " speed=", foe.speed, " crew=", foe.sim.crew_alive().size())
	print("player speed_top=", main.shipdef.get("speed"), " turn=", main.shipdef.get("turn"),
		" wind=", main._wind_field())
	print("PLAYER gun=", main._guns_for(main.shipdef))
	var dbn = root.get_node_or_null("DB")
	if dbn != null:
		print("FOE gun=", main._guns_for(dbn.call("ship", foe.def_id)))
	# free the helm so the stick steers (the player would do this to chase)
	var g = root.get_node_or_null("Game")
	var pl = g.get("player")
	(pl as Dictionary)["course_on"] = false
	main.sim.ship.pos = foe.sim.ship.pos + Vector2(60.0, 0.0)
	main.sim.ship.heading = 0.0
	main.sim.ship.speed = 3.0
	var throttle := -1.0
	var steer := 0.0
	var best_d: float = 1e9
	for i in 1200:
		var to_f: Vector2 = foe.sim.ship.pos - main.sim.ship.pos
		var want: float = atan2(to_f.x, -to_f.y)
		var diff: float = wrapf(want - float(main.sim.ship.heading), -PI, PI)
		steer = clampf(diff * 2.5, -1.0, 1.0)
		# hold ~50 % inside 120 m so we do not overshoot, full ahead outside
		throttle = -1.0 if to_f.length() > 120.0 else -0.6
		main.hud.joy_vec = Vector2(steer, throttle)
		await process_frame
		var d: float = main.sim.ship.pos.distance_to(foe.sim.ship.pos)
		best_d = minf(best_d, d)
		if i % 60 == 0:
			print("t=%5.1f d=%6.1f best=%6.1f hdg=%.2f want=%.2f steer=%+.2f thr=%.2f spd=%.2f foe_spd=%.2f foe_hdg=%.2f mode=%s foe_pos=%s my_pos=%s" % [
				main.world_time, d, best_d, float(main.sim.ship.heading), want, steer, throttle,
				absf(float(main.sim.ship.speed)), float(foe.sim.ship.speed), float(foe.sim.ship.heading),
				str(foe.ai_state.get("mode", "")), str(foe.sim.ship.pos), str(main.sim.ship.pos)])
		if d < 68.0 and i > 20:
			print(">>> INSIDE 70 m at t=%.1f d=%.1f (best %.1f)" % [main.world_time, d, best_d])
			break
	main.hud.joy_vec = Vector2.ZERO
	print("DONE best_d=", best_d, " final d=", main.sim.ship.pos.distance_to(foe.sim.ship.pos),
		" idx=", main._tut.index())
	quit(0)
