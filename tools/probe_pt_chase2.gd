extends SceneTree

## Tuning probe for the step-6 run-down (HIGH 2). Boots the real scene, drives the
## mission to step 6 through the live loop (the same five steps a player takes), then
## holds full sail at the lesson hull and reports the closing rate.
##
## usage: godot --headless --path . --script tools/probe_pt_chase2.gd -- <seconds>
##
## Run it with --fixed-fps 60 to get 60 s of sea in a few seconds of CPU.

var main
var game


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var secs: float = 60.0
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		secs = float(String(args[args.size() - 1]))
	game = root.get_node_or_null("Game")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.set_physics_process(false)
	# --- steps 1..5 through the real poll, on live state
	main.sim.ship["sail_open"] = 1.0
	main.sim.ship["speed"] = 3.0
	_tick(0.1)
	game.player["course_on"] = true
	game.player["course"] = float(main.sim.ship.heading)
	_tick(0.1)
	game.player["point_of_sail"] = "broad_reach"
	for i in 8:
		_tick(0.5)
	main.chart.show_chart()
	_tick(0.1)
	main.chart.hide_chart()
	main.course.set_target(main.ports[0]["pos"])
	_tick(0.1)
	game.player["rations"] = 12.0
	game.player["water"] = 12.0
	main.crew_screen.open(game.player.get("crew", []), main.sim.ship, main._crew_state())
	_tick(0.1)
	main.crew_screen.close()
	print("at step index=%d id=%s" % [main._tut.index(), String(main._tut.current().get("id", ""))])
	# --- the chase: full sail, stick at the lesson hull, 60 Hz decisions
	game.player["course_on"] = false
	var foe = null
	for e in main.enemies:
		if bool((e as Dictionary).get("tutorial_foe", false)) and not bool((e as Dictionary).get("dead", false)):
			foe = e
	if foe == null:
		print("NO LESSON HULL")
		quit(1)
		return
	print("lesson hull: hull speed %.2f m/s, crew %d, dist %.1f m" % [
		float((foe as Dictionary).get("speed", -1.0)),
		(foe.sim.crew_alive() as Array).size(),
		main.sim.ship.pos.distance_to((foe as Dictionary).sim.ship.pos)])
	var t: float = 0.0
	var d0: float = main.sim.ship.pos.distance_to((foe as Dictionary).sim.ship.pos)
	var last: float = d0
	var last_t: float = 0.0
	var frames: int = 0
	while t < secs:
		var dp: Vector2 = (foe as Dictionary).sim.ship.pos
		var to_f: Vector2 = dp - main.sim.ship.pos
		var want: float = atan2(to_f.x, -to_f.y)
		var diff: float = wrapf(want - float(main.sim.ship.heading), -PI, PI)
		main.hud.joy_vec = Vector2(clampf(diff * 2.0, -1.0, 1.0), -1.0)
		main._tutorial_step(1.0 / 60.0)
		main._drive_player(1.0 / 60.0)
		main.sim.step(1.0 / 60.0)
		main._ai_step(1.0 / 60.0)
		main.world_time += 1.0 / 60.0
		t += 1.0 / 60.0
		frames += 1
		if t - last_t >= 10.0:
			var d: float = main.sim.ship.pos.distance_to((foe as Dictionary).sim.ship.pos)
			print("  t=%5.1f range %6.1f m close %5.2f m/s | me %.2f m/s heading %.2f bearing %.2f | foe v %.2f" % [
				t, d, (last - d) / 10.0, float(main.sim.ship.speed),
				float(main.sim.ship.heading), want, float((foe as Dictionary).sim.ship.speed)])
			last = d
			last_t = t
		if main._boarding != null and t > 1.0:
			break
	var d_end: float = main.sim.ship.pos.distance_to((foe as Dictionary).sim.ship.pos)
	print("RESULT chase %.1f m -> %.1f m in %.1f s = %.2f m/s closing (boarding=%s)" % [
		d0, d_end, t, (d0 - d_end) / maxf(0.01, t), str(main._boarding != null)])
	quit(0)


func _tick(dt: float) -> void:
	main.world_time += dt
	main._tutorial_step(dt)
