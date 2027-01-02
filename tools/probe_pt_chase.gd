extends SceneTree

## Step-6 reachability probe: how close can a skiff actually bring the tutorial fisher,
## and can the step pass at all without touching the sim?
## usage: DISPLAY=:99 godot --path . --script tools/probe_pt_chase.gd [seconds]

var main


func _initialize() -> void:
	call_deferred("_run")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var budget: float = 330.0
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		budget = float(args[0])
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(30)
	if main.hud.onboarding_open():
		main.hud.onboarding.skip()
	main.hud.set_dialog({})
	main._tut_active = true
	main._tut.reset()
	var g = root.get_node_or_null("Game")
	var pl = g.get("player")
	# walk the mission to step 6 the way the player does: nothing skipped
	await _drive_to_six()
	var foe = main._closest_enemy(6000.0)
	print("AT STEP 6 idx=", main._tut.index(), " foe=", foe.def_id, " foe_speed=", foe.speed,
		" my_top=", main.shipdef.get("speed"), " d=", main.sim.ship.pos.distance_to(foe.sim.ship.pos))
	# free the helm so the stick steers — the only way to chase
	(pl as Dictionary)["course_on"] = false
	main._add_log("helm freed", Color.WHITE)
	var t0: float = Time.get_ticks_msec() / 1000.0
	var best: float = 1.0e9
	var boards: int = 0
	var last_board: float = -99.0
	var last: float = 1.0e9
	while Time.get_ticks_msec() / 1000.0 - t0 < budget:
		var d: float = main.sim.ship.pos.distance_to(foe.sim.ship.pos)
		best = minf(best, d)
		if absf(d - last) > 20.0:
			print("t=%5.1f d=%6.1f best=%6.1f kn=%.1f foe_kn=%.1f idx=%d engaged=%s" % [
				main.world_time, d, best, absf(float(main.sim.ship.speed)) * 1.9438,
				absf(float(foe.sim.ship.speed)) * 1.9438, main._tut.index(), str(main.duel != null)])
			last = d
		if d < 68.0 and Time.get_ticks_msec() / 1000.0 - last_board > 3.0:
			main.hud.fire_flags["board"] = true
			last_board = Time.get_ticks_msec() / 1000.0
			boards += 1
			print("   BOARD at %.1f m (#%d) -> %s" % [d, boards, String(main.log_lines[0])])
			await frames(4)
		# pure pursuit on the stick, full ahead
		var to_f: Vector2 = foe.sim.ship.pos - main.sim.ship.pos
		var want: float = atan2(to_f.x, -to_f.y)
		var diff: float = wrapf(want - float(main.sim.ship.heading), -PI, PI)
		main.hud.joy_vec = Vector2(clampf(diff * 3.0, -1.0, 1.0), -1.0)
		await process_frame
		if main._tut.index() > 5:
			print("STEP 6 PASSED at t=%.1f d=%.1f after %.1f s wall" % [
				main.world_time, d, Time.get_ticks_msec() / 1000.0 - t0])
			break
	main.hud.joy_vec = Vector2.ZERO
	print("RESULT best=%.1f m boards=%d idx=%d engaged=%s duel=%s" % [
		best, boards, main._tut.index(), str(main.duel != null), str(main.combat.is_open())])
	print("LOG0=%s" % String(main.log_lines[0]))
	quit(0)


func _drive_to_six() -> void:
	# throttle
	main.hud.joy_vec = Vector2(0, -1)
	for i in 120:
		await process_frame
		if main._tut.index() >= 1:
			break
	# auto helm
	for id in main.hud.touch_rects().keys():
		if String(id) == "helm":
			var r: Array = main.hud.touch_rects()[id]
			main.hud._touch_btns["helm"].pressed.emit()
	await frames(6)
	for i in 120:
		await process_frame
		if main._tut.index() >= 2:
			break
	# wind hold
	for i in 200:
		await process_frame
		if main._tut.index() >= 3:
			break
	main.hud.joy_vec = Vector2.ZERO
	# chart + set
	await frames(3)
	main._toggle_chart()
	await frames(4)
	main.hud._course_act("set")
	await frames(6)
	for i in 60:
		await process_frame
		if main._tut.index() >= 4:
			break
	if main.chart.is_open():
		main.chart.hide_chart()
	# crew
	main._toggle_crew()
	await frames(6)
	for i in 60:
		await process_frame
		if main._tut.index() >= 5:
			break
	if main.crew_screen.is_open():
		main.crew_screen.close()
	print("walked to idx=", main._tut.index(), " ctx=", main._tut_ctx)
