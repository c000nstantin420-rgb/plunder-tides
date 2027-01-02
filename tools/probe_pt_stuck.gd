extends SceneTree

## Stuck-state probe: in irons, and no target at all.
## usage: DISPLAY=:99 godot --path . --script tools/probe_pt_stuck.gd

var main
var game


func _initialize() -> void:
	call_deferred("_run")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func pget(k: String, d = null):
	var pl = game.get("player")
	return (pl as Dictionary).get(k, d) if pl is Dictionary else d


func _run() -> void:
	game = root.get_node_or_null("Game")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(30)
	if main.hud.onboarding_open():
		main.hud.onboarding.skip()
	main.hud.set_dialog({})
	main._tut_active = true
	main._tut.reset()

	# ---------- 1. in irons: full ahead, stick hard into the eye of the wind
	main.sim.ship.heading = 0.0
	main.sim.ship.speed = 0.0
	main._toggle_helm() if bool(pget("course_on", false)) else null
	main.sim.ship.heading = 0.0
	# turn the helm on so the ship is not free, then force heading by hand into the wind
	main.hud.joy_vec = Vector2.ZERO
	await frames(6)
	var wf: Dictionary = main._wind_field()
	var wdir: Vector2 = wf.get("dir", Vector2(1, 0))
	var into_wind: float = atan2(-wdir.x, wdir.y)   # heading that points up-wind
	main.sim.ship.heading = into_wind
	main.hud.joy_vec = Vector2(0, -1)
	var saw: Array = []
	for i in 240:
		main.sim.ship.heading = into_wind
		main.hud.joy_vec = Vector2(0, -1)
		await process_frame
		if i % 40 == 0:
			saw.append("%s/%.1fkn" % [String(pget("point_of_sail", "")), absf(float(main.sim.ship.speed)) * 1.9438])
	main.hud.joy_vec = Vector2.ZERO
	print("IRONS point_of_sail=%s speed_kn=%.2f sail_open=%s ctx=%s" % [
		String(pget("point_of_sail", "")), absf(float(main.sim.ship.speed)) * 1.9438,
		str(main.sim.ship.sail_open), str(saw)])
	print("IRONS log lines: %s" % str(main.log_lines))
	print("IRONS HUD hint? prompt='%s'" % String(main._prompt))

	# ---------- 2. no target at all: kill every enemy and ask for step 6
	for e in main.enemies:
		e["dead"] = true
		if e.get("node", null) != null and is_instance_valid(e["node"]):
			e["node"].visible = false
	await frames(60)
	print("NOTARGET alive=%d ctx.enemy_id='%s' dist=%s idx=%d" % [
		_alive(), String(main._tut_ctx.get("enemy_id", "")), str(main._tut_ctx.get("enemy_dist_m", "")),
		main._tut.index()])
	# wait a while and see whether anything tells the player why step 6 will not move
	await frames(120)
	print("NOTARGET after wait: alive=%d log=%s idx=%d" % [_alive(), str(main.log_lines), main._tut.index()])
	print("NOTARGET hud_state keys with 'tut': %s" % str(main.hud_state().get("tutorial_step", "?")))
	quit(0)


func _alive() -> int:
	var n: int = 0
	for e in main.enemies:
		if not bool(e.get("dead", false)):
			n += 1
	return n
