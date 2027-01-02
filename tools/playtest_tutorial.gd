extends SceneTree

## Human-style playthrough of the eight-step tutorial, driven with real input events
## against a normally booted main.tscn. Evidence only — this tool edits nothing in
## scripts/ and adds no suite.
##
## usage: DISPLAY=:99 godot --path . --script tools/playtest_tutorial.gd [phase]
##   (no arg)  full playthrough A + phase B
##   a          playthrough only
##   b          reset / replay probes only
##
## Input discipline:
##   * the throttle / helm comes from InputEventScreenTouch + InputEventScreenDrag on the
##     joystick control (the same events a finger sends), routed through the viewport;
##   * every button is tapped with a real InputEventMouseButton at the rect the HUD
##     publishes in touch_rects(), so a button that is not in the frame cannot be tapped;
##   * the duel's own buttons (FIRE / GRAPPLE / TAKE) are pressed through
##     combat_screen.press(id) — the screen spawns the volley FX from that same path.

var main
var out_dir := "res://shots/"
var rows: Array = []          # one record per tutorial step
var clock_start: float = 0.0
var step_start: float = 0.0
var joy_ctl: Control = null
var joy_centre := Vector2.ZERO
var speed_kn: float = 0.0
var notes: Array = []
var game: Node = null        # /root/Game, reached by node path (no autoload names in --script)
var failed_step: int = 0

const GOLD := Color(0.85, 0.69, 0.29)


func _initialize() -> void:
	call_deferred("_run")


# ------------------------------------------------------------------ small helpers

func say(s: String) -> void:
	print(s)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func step_index() -> int:
	return int(main._tut.index())


func ctx() -> Dictionary:
	return main._tut_ctx


func f1(v) -> String:
	return "%.2f" % float(v)


func ctx_line(c: Dictionary) -> String:
	return "throttle=%s speed_kn=%s course_on=%s helm_err=%s point=%s chart=%s course_port=%s crew_open=%s rations=%s water=%s hands=%s enemy=%s dist=%s engaged=%s shots=%s boarding=%s boarding_won=%s prize=%s struck=%s" % [
		f1(c.get("throttle", -1)), f1(c.get("speed_kn", -1)), str(c.get("course_on", "?")),
		f1(c.get("helm_err_deg", -1)), str(c.get("point_of_sail", "?")),
		str(c.get("chart_open", "?")), str(c.get("course_port", "?")),
		str(c.get("crew_open", "?")), f1(c.get("rations", -1)), f1(c.get("water", -1)),
		str(c.get("crew_living", "?")), str(c.get("enemy_id", "?")),
		f1(c.get("enemy_dist_m", -1)), str(c.get("engaged", "?")),
		str(c.get("shots_fired", "?")), str(c.get("boarding", "?")),
		str(c.get("boarding_won", "?")), str(c.get("prize_taken", "?")),
		str(c.get("struck", "?")),
	]


## /root/Game, reached by node path so no autoload name is compiled into this file.
func _pget(k: String, dflt = null):
	if game == null:
		return dflt
	var pl = game.get("player")
	if pl is Dictionary:
		return (pl as Dictionary).get(k, dflt)
	return dflt


func _pset(k: String, v) -> void:
	if game == null:
		return
	var pl = game.get("player")
	if pl is Dictionary:
		(pl as Dictionary)[k] = v


func shot(name: String) -> String:
	if DisplayServer.get_name() == "headless":
		say("SHOT %s skipped (headless run: no framebuffer)" % name)
		return ""
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null or img.get_width() < 2:
		say("SHOT %s skipped (no image)" % name)
		return ""
	var path: String = ProjectSettings.globalize_path(out_dir + name)
	img.save_png(path)
	say("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])
	return path


## Real finger press on a control, routed through the viewport so the Control picks it up.
func tap(rect: Rect2, label: String) -> bool:
	var pos: Vector2 = rect.position + rect.size * 0.5
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	down.global_position = pos
	root.push_input(down, true)
	await process_frame
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	up.global_position = pos
	root.push_input(up, true)
	await frames(2)
	say("  TAP %s at (%.0f,%.0f) %dx%d" % [label, rect.position.x, rect.position.y, rect.size.x, rect.size.y])
	return true


## Tap one published HUD control by id.
func tap_hud(id: String) -> bool:
	var rects: Dictionary = main.hud.touch_rects()
	if not rects.has(id):
		say("  !! HUD control '%s' is not in the frame — cannot tap" % id)
		return false
	var r: Array = rects[id]
	await tap(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])), "HUD:" + id)
	return true


## Touch-down on the joystick at a normalised offset, then hold (no release).
func joy_press(nx: float, ny: float) -> void:
	if joy_ctl == null:
		joy_ctl = main.hud.joy
	joy_centre = joy_ctl.global_position + joy_ctl.size * 0.5
	var p: Vector2 = joy_centre + Vector2(nx, ny) * 76.0
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = true
	ev.position = p
	root.push_input(ev, true)
	await frames(2)
	say("  JOY down at offset (%.2f,%.2f) -> vec %s" % [nx, ny, str(main.hud.joy_vec)])


func joy_release() -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = false
	ev.position = joy_centre
	root.push_input(ev, true)
	await frames(2)
	say("  JOY released -> vec %s" % str(main.hud.joy_vec))


func joy_now() -> Vector2:
	return main.hud.joy_vec


## Drag an already-down finger to a new offset (the joystick is hidden under the crew
## overlay, so a shift inside the stick is a drag, never a second press).
func joy_drag(nx: float, ny: float) -> void:
	if joy_ctl == null:
		joy_ctl = main.hud.joy
	var p: Vector2 = joy_centre + Vector2(nx, ny) * 76.0
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = p
	ev.relative = Vector2.ZERO
	root.push_input(ev, true)
	await frames(2)
	say("  JOY drag to (%.2f,%.2f) -> vec %s" % [nx, ny, str(main.hud.joy_vec)])


## Same drag, but without waiting for frames: the chase loop calls this once per frame so
## the stick is updated at the engine's own rate (a 60 Hz loop weaves the hull when every
## decision costs two rendered frames).
func joy_drag_raw(nx: float, ny: float) -> void:
	if joy_ctl == null:
		joy_ctl = main.hud.joy
	var p: Vector2 = joy_centre + Vector2(nx, ny) * 76.0
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = p
	ev.relative = Vector2.ZERO
	root.push_input(ev, true)


## Tap a dialog option by its label prefix (hud.set_dialog builds them in order).
func tap_dialog_option(prefix: String) -> bool:
	var rects: Dictionary = main.hud.touch_rects()
	var keys: Array = []
	for k in rects.keys():
		if String(k).begins_with("dlg_"):
			keys.append(String(k))
	keys.sort()
	var i: int = 0
	for b in main.hud._dlg_btns:
		if b == null or not is_instance_valid(b):
			continue
		if String(b.text).to_lower().begins_with(prefix.to_lower()):
			var k2: String = "dlg_%d" % i
			if rects.has(k2):
				var r: Array = rects[k2]
				await tap(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])), "DIALOG:" + String(b.text))
				return true
		i += 1
	say("  !! dialog option '%s' not found" % prefix)
	return false


func log_top() -> String:
	if main.log_lines.size() == 0:
		return ""
	return String(main.log_lines[0])


## Run the game loop until the step index moves past `want`, or the wall clock runs out.
func wait_for_step(want: int, budget_s: float, label: String) -> bool:
	var deadline: float = Time.get_ticks_msec() / 1000.0 + budget_s
	while step_index() <= want:
		if Time.get_ticks_msec() / 1000.0 > deadline:
			say("  STEP %d DID NOT PASS within %.0f s (%s) — idx now %d" % [want + 1, budget_s, label, step_index()])
			return false
		await process_frame
	return true


# ------------------------------------------------------------------ record

func record(n: int, id: String, what: String, ctx_before: Dictionary, ctx_after: Dictionary,
		seconds: float, frame: String, verdict: String) -> void:
	rows.append({
		"n": n, "id": id, "what": what,
		"ctx_before": ctx_before.duplicate(true), "ctx_after": ctx_after.duplicate(true),
		"s": seconds, "frame": frame, "verdict": verdict,
	})
	say("STEP %d/%s  %s  ctx_after { %s }  wall %.1f s  frame=%s" % [
		n, id, what, ctx_line(ctx_after), seconds, frame])


# ------------------------------------------------------------------ main flow

func _run() -> void:
	var phase: String = "ab"
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		phase = String(args[args.size() - 1]).strip_edges().to_lower()
	if phase == "":
		phase = "ab"
	game = root.get_node_or_null("Game")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(30)
	clock_start = Time.get_ticks_msec() / 1000.0
	# a clean slate: the previous probe may have written a save
	main._player_flags().erase("tutorial_done")
	main._tut_active = true
	if main._tut != null:
		main._tut.reset()
	# the wave-11 onboarding overlay fires 0.75 s after boot and would sit over step 1;
	# dismiss it the way the player does (it is a separate six-step card, not this mission)
	if main.hud.onboarding_open():
		main.hud.onboarding.skip()
		notes.append("onboarding card was open at boot and had to be dismissed separately")
	main.hud.set_dialog({})
	say("BOOT idx=%d hud_state=%s" % [step_index(), ctx_line(ctx())])
	if phase != "b":
		await playthrough()
	if phase != "a":
		await phase_b()
	write_report()
	quit(0)


# ------------------------------------------------------------------ the eight steps

func playthrough() -> void:
	# ---------------- step 1: set the sail -------------------------------------
	var idx0: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	var c0: Dictionary = ctx().duplicate(true)
	say("--- STEP 1 '%s'  target '%s'" % [main._tut.current().get("title", ""), main._tut.current().get("target", "")])
	await joy_press(0.0, -1.0)
	var ok1: bool = await wait_for_step(0, 40.0, "throttle 100%")
	var t1: float = Time.get_ticks_msec() / 1000.0 - step_start
	var c1: Dictionary = ctx().duplicate(true)
	await joy_release()
	await frames(3)
	var f1p: String = await shot("pt_1_sail.png")
	record(1, "throttle", "pushed the joystick forward (throttle 100%) and she gathered way",
		c0, c1, t1, f1p, "PASS" if ok1 else "STUCK at idx %d" % step_index())
	if not ok1:
		return

	# ---------------- step 2: helm + course AUTO --------------------------------
	var idx1: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	c0 = ctx().duplicate(true)
	say("--- STEP 2 '%s'  target '%s'" % [main._tut.current().get("title", ""), main._tut.current().get("target", "")])
	await joy_press(0.0, -1.0)   # keep way on her, as a player would
	var tapped: bool = await tap_hud("helm")
	var ok2: bool = await wait_for_step(idx1, 30.0, "AUTO-HELM")
	var t2: float = Time.get_ticks_msec() / 1000.0 - step_start
	var c2: Dictionary = ctx().duplicate(true)
	var f2p: String = await shot("pt_2_helm_auto.png")
	record(2, "helm_course", "tapped AUTO-HELM; she holds her own heading (log '%s')" % log_top(),
		c0, c2, t2, f2p, "PASS" if ok2 else "STUCK (helm tap=%s)" % str(tapped))

	# ---------------- step 3: wind rose / point of sail ------------------------
	var idx2: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	c0 = ctx().duplicate(true)
	say("--- STEP 3 '%s'  target '%s'  point_of_sail=%s" % [
		main._tut.current().get("title", ""), main._tut.current().get("target", ""), str(c0.get("point_of_sail", ""))])
	var ok3: bool = await wait_for_step(idx2, 45.0, "beam/broad reach 3 s at 2.5 kn")
	var t3: float = Time.get_ticks_msec() / 1000.0 - step_start
	var c3: Dictionary = ctx().duplicate(true)
	await joy_release()
	await frames(3)
	var f3p: String = await shot("pt_3_wind_rose.png")
	record(3, "wind_rose", "held throttle at 100%% on the same point of sail (%s) for the 3 s hold" % str(c3.get("point_of_sail", "")),
		c0, c3, t3, f3p, "PASS" if ok3 else "STUCK")

	# ---------------- step 4: chart + set a course ------------------------------
	var idx3: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	c0 = ctx().duplicate(true)
	say("--- STEP 4 '%s'  target '%s'" % [main._tut.current().get("title", ""), main._tut.current().get("target", "")])
	await tap_hud("chart")
	await frames(4)
	await joy_release()   # a player lets go of the stick to read the chart
	var chart_open_ctx: bool = bool(ctx().get("chart_open", false))
	var f4a: String = await shot("pt_4a_chart_open.png")
	say("  chart overlay open=%s, ctx.chart_open=%s ; tap SET next" % [str(main.chart.is_open()), str(chart_open_ctx)])
	var settled: bool = await tap_hud("set_course")
	await frames(4)
	var ok4: bool = await wait_for_step(idx3, 25.0, "course set to a port")
	var t4: float = Time.get_ticks_msec() / 1000.0 - step_start
	var c4: Dictionary = ctx().duplicate(true)
	var f4b: String = await shot("pt_4b_course_set.png")
	say("  log: %s" % log_top())
	record(4, "chart_course", "M chart open (frame pt_4a) then SET — helm plotted the nearest port '%s'" % str(c4.get("course_port", "")),
		c0, c4, t4, f4b, "PASS" if ok4 else "STUCK (chart_open=%s)" % str(chart_open_ctx))
	if main.chart != null and main.chart.is_open():
		main.chart.hide_chart()

	# ---------------- step 5: provisions / crew screen --------------------------
	var idx4: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	c0 = ctx().duplicate(true)
	say("--- STEP 5 '%s'  target '%s'" % [main._tut.current().get("title", ""), main._tut.current().get("target", "")])
	await tap_hud("crew")
	await frames(4)
	await joy_release()   # ditto for the crew screen
	var crew_open_ctx: bool = bool(ctx().get("crew_open", false))
	var f5a: String = await shot("pt_5a_crew_open.png")
	var ok5: bool = await wait_for_step(idx4, 25.0, "crew screen open with 4+4 stores")
	var t5: float = Time.get_ticks_msec() / 1000.0 - step_start
	var c5: Dictionary = ctx().duplicate(true)
	record(5, "provisions", "opened CREW (frame pt_5a): rations/water/hands all above the floor",
		c0, c5, t5, f5a, "PASS" if ok5 else "STUCK (crew_open=%s)" % str(crew_open_ctx))
	if main.crew_screen != null and main.crew_screen.is_open():
		main.crew_screen.close()

	# ---------------- step 6: close the range and engage ------------------------
	var idx5: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	var sim_start: float = float(main.world_time)
	c0 = ctx().duplicate(true)
	say("--- STEP 6 '%s'  target '%s'  enemy=%s at %s m" % [
		main._tut.current().get("title", ""), main._tut.current().get("target", ""),
		str(c0.get("enemy_id", "")), f1(c0.get("enemy_dist_m", -1))])
	say("    card: %s" % String(main._tut.current().get("text", "")))
	# Fix under test: the card now names the AUTO-HELM hand-off, the on-screen tip says it
	# too, and the lesson hull is slower than the player, so this is a run-down, not a race.
	var tip_before: String = String(main.hud_state().get("tip", ""))
	say("    tip before any input: '%s'" % tip_before)
	var helm_freed: bool = false
	if bool(_pget("course_on", false)):
		await tap_hud("helm")
		helm_freed = true
		say("    freed the helm (AUTO-HELM off); log '%s'" % log_top())
	# full sail, pure pursuit: hold the stick at her and let the range fall.
	# Steering gain is computed from the measured frame time: at 2 fps a fixed gain
	# overshoots every frame and the hull weaves instead of closing.
	var d0: float = float(ctx().get("enemy_dist_m", -1.0))
	await joy_press(0.0, -1.0)
	var deadline: float = Time.get_ticks_msec() / 1000.0 + 300.0
	var best_d: float = d0
	var shot_chase: bool = false
	var board_t0: float = -1.0
	var aboard_d: float = -1.0
	var steer: float = 0.0
	var throttle_in: float = -1.0
	var last_t: float = Time.get_ticks_msec() / 1000.0
	var foe_d0: float = -1.0
	var tprint_t: float = 0.0
	var tprint_d: float = d0
	var gpos: Vector2 = main.sim.ship.pos
	while step_index() <= idx5:
		if Time.get_ticks_msec() / 1000.0 > deadline:
			say("  STEP 6 DID NOT PASS within 300 s")
			break
		var d: float = float(ctx().get("enemy_dist_m", -1.0))
		# chase the LESSON hull, not whatever ambient hull happens to be nearest: the
		# step is about running this merchant down, and the spawner keeps putting new
		# hulls into the water while she is being chased
		var foe = _first_tutorial_foe()
		if foe != null:
			d = main.sim.ship.pos.distance_to((foe as Dictionary).sim.ship.pos)
		best_d = minf(best_d, d)
		if foe_d0 < 0.0:
			foe_d0 = d
		if foe != null:
			var now: float = Time.get_ticks_msec() / 1000.0
			var fdt: float = clampf(now - last_t, 0.01, 1.0)
			last_t = now
			var to_f: Vector2 = foe.sim.ship.pos - main.sim.ship.pos
			var want: float = atan2(to_f.x, -to_f.y)
			var diff: float = wrapf(want - float(main.sim.ship.heading), -PI, PI)
			# one full-stick frame turns her ~1.4 rad/s * fdt, so aim for diff / that
			var gain: float = 1.0 / maxf(0.05, 1.4 * fdt)
			steer = 0.0 if absf(diff) < 0.03 else clampf(diff * gain, -1.0, 1.0)
			throttle_in = -1.0
			joy_drag_raw(steer, throttle_in)
		await process_frame
		if not shot_chase and d < 200.0 and d > 0.0:
			shot_chase = true
			await shot("pt_6b_chase.png")
			say("    chase frame at %.0f m; %.2f m/s closing so far" % [
				d, (d0 - d) / maxf(0.01, float(main.world_time) - sim_start)])
		var nowp: float = float(main.world_time)
		if nowp - tprint_t >= 12.0:
			var fv: float = float((foe as Dictionary).sim.ship.speed) if foe != null else -1.0
			var fspd: float = float((foe as Dictionary).get("speed", -1.0)) if foe != null else -1.0
			var gv: float = main.sim.ship.pos.distance_to(gpos) / maxf(0.01, nowp - tprint_t)
			gpos = main.sim.ship.pos
			tprint_t = nowp
			say("    range %.1f m | close %.2f m/s | me %.2f ground %.2f | foe v %.2f (hull %.2f) | err %.0f deg" % [
				d, (tprint_d - d) / 12.0, float(ctx().get("speed_kn", 0.0)) * 0.514444, gv, fv, fspd,
				rad_to_deg(absf(wrapf(atan2(((foe as Dictionary).sim.ship.pos - main.sim.ship.pos).x,
					-((foe as Dictionary).sim.ship.pos - main.sim.ship.pos).y) - float(main.sim.ship.heading), -PI, PI))) if foe != null else -1.0])
			tprint_d = d
		if d < 68.0 and board_t0 < 0.0 and _foe_in_reach_is_lesson():
			board_t0 = Time.get_ticks_msec() / 1000.0
			aboard_d = d
			await tap_hud("board")
			say("    BOARD tapped at %.1f m; log '%s'" % [d, log_top()])
			await frames(3)
	await joy_release()
	var t6: float = Time.get_ticks_msec() / 1000.0 - step_start
	var t6_sim: float = float(main.world_time) - sim_start
	var pass_d: float = float(ctx().get("enemy_dist_m", -1.0))
	var closing: float = (d0 - best_d) / maxf(0.01, t6_sim)
	say("  APPROACH lesson hull %.1f m -> %.1f m in %.1f s of game time (%.1f s wall) = %.2f m/s closing" % [
		d0, best_d, t6_sim, t6, closing])
	say("  engage path: helm_freed=%s boards=%d card_tip='%s'" % [str(helm_freed), 1 if board_t0 > 0.0 else 0, tip_before])
	var c6: Dictionary = ctx().duplicate(true)
	var f6p: String = await shot("pt_6_engage.png")
	say("  log: %s | combat open=%s duel=%s grappled=%s" % [
		log_top(), str(main.combat.is_open()), str(main.duel != null),
		str(main.duel != null and main.duel.grappled())])
	record(6, "engage", "ran her down from %.0f m at full sail and pressed BOARD at %.0f m (%.1f s game time, %.2f m/s closing)" % [
			d0, aboard_d, t6_sim, closing],
		c0, c6, t6, f6p, "PASS" if step_index() > idx5 else "STUCK at %d" % step_index())
	if step_index() <= idx5:
		return

	# ---------------- step 7: a broadside ---------------------------------------
	var idx6: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	c0 = ctx().duplicate(true)
	say("--- STEP 7 '%s'  target '%s'  shots_fired=%s" % [
		main._tut.current().get("title", ""), main._tut.current().get("target", ""), str(c0.get("shots_fired", "?"))])
	var fired_via: String = ""
	var f7b: String = ""
	var f7c: String = ""
	var ok7: bool = false
	if main.combat != null and main.combat.is_open():
		var st: Dictionary = main.combat.state()
		var btn: Dictionary = st.get("buttons", {})
		say("  duel buttons on screen: %s" % str(btn.keys()))
		await frames(2)
		var f7a: String = await shot("pt_7a_duel_screen.png")
		notes.append("duel screen frame: " + f7a)
		main.combat.press("FIRE")
		fired_via = "combat_screen.press(FIRE) in the duel"
		await frames(2)
		f7b = await shot("pt_7_broadside.png")
		ok7 = await wait_for_step(idx6, 12.0, "duel broadside")
	else:
		# no duel: the sea guns. PORT/STBD are the same path the buttons drive.
		await tap_hud("port")
		fired_via = "HUD PORT (sea gun broadside)"
		await frames(2)
		f7c = await shot("pt_7_broadside.png")
		ok7 = await wait_for_step(idx6, 12.0, "sea broadside")
	var t7: float = Time.get_ticks_msec() / 1000.0 - step_start
	var c7: Dictionary = ctx().duplicate(true)
	record(7, "broadside", "fired one broadside via %s" % fired_via, c0, c7, t7, f7b if fired_via.contains("duel") else f7c,
		"PASS" if ok7 else "STUCK at %d" % step_index())

	# ---------------- step 8: grapple and take the prize ------------------------
	var idx7: int = step_index()
	step_start = Time.get_ticks_msec() / 1000.0
	c0 = ctx().duplicate(true)
	say("--- STEP 8 '%s'  target '%s'  boarding=%s boarding_won=%s prize=%s" % [
		main._tut.current().get("title", ""), main._tut.current().get("target", ""),
		str(c0.get("boarding", "?")), str(c0.get("boarding_won", "?")), str(c0.get("prize_taken", "?"))])
	say("    card: %s" % String(main._tut.current().get("text", "")))
	var gra: String = ""
	var ok8: bool = false
	if main.duel != null and main.duel.grappled():
		# The fix under test: the grapple opened on step 6 is still running, and step 8
		# only closes on a DECIDED deck fight. Nothing here taps anything — it just
		# refuses to pass until the melee resolves (and would stay shut on a repulse).
		var guard0: int = 0
		while main.duel != null and main.duel.grappled() and guard0 < 3000:
			guard0 += 1
			await process_frame
		gra = "waited %d frames for the grapple opened on step 6 to resolve (no tap)" % guard0
		say("  boarding resolved: boarding_won=%s prize_taken=%s log '%s'" % [
			str(main._tut_boarding_won), str(main._tut_prize), log_top()])
		ok8 = await wait_for_step(idx7, 15.0, "decided deck fight")
		await frames(3)
	elif main.combat != null and main.combat.is_open():
		var st2: Dictionary = main.combat.state()
		say("  duel state: range=%s grapple_btn=%s take_ready=%s struck=%s" % [
			f1(main.duel.range_m()), str((st2.get("buttons", {}) as Dictionary).has("GRAPPLE")),
			str(st2.get("take_ready", false)), str(st2.get("struck", false))])
		# close the range the way the game lets you: there is no "close" button on this
		# screen, so loop GRAPPLE until the irons bite.
		var guard: int = 0
		while guard < 400 and main.duel != null:
			guard += 1
			var b2: Dictionary = (main.combat.state().get("buttons", {}) as Dictionary)
			if b2.has("GRAPPLE"):
				main.combat.press("GRAPPLE")
				gra = "combat_screen.press(GRAPPLE) until in irons, then BOARD"
			elif main.duel.has_method("can_board") and bool(main.duel.can_board()):
				main.combat.press("BOARD")
				gra = "combat_screen.press(BOARD) after the melee opened"
			else:
				await process_frame
			if main.duel != null and main.duel.state().get("ended", "") != "":
				break
			await process_frame
			if main.duel != null and bool(main.duel.state().get("struck", false)):
				break
			if guard % 60 == 0:
				await frames(1)
		say("  after the melee: ended=%s struck=%s" % [
			str(main.duel.state().get("ended", "")) if main.duel != null else "duel gone",
			str(main.duel.state().get("struck", false)) if main.duel != null else "?"])
		# TAKE the prize if she struck, else the melee itself counts as boarding
		var guard2: int = 0
		while guard2 < 600 and main.duel != null:
			guard2 += 1
			var st3: Dictionary = main.combat.state()
			if bool(st3.get("take_ready", false)):
				main.combat.press("TAKE")
				gra += " + TAKE"
				break
			if String(st3.get("result", "")) != "":
				break
			await frames(1)
		ok8 = await wait_for_step(idx7, 10.0, "boarding / prize")
		await frames(3)
	var f8p: String = await shot("pt_8_prize.png")
	var t8: float = Time.get_ticks_msec() / 1000.0 - step_start
	var c8: Dictionary = ctx().duplicate(true)
	say("  log: %s" % log_top())
	say("  CLOSING CTX for step 8 { %s }" % ctx_line(c8))
	record(8, "prize", "the step-6 grapple resolved on its own (%s)" % gra, c0, c8, t8, f8p,
		"PASS" if ok8 else "STUCK at %d" % step_index())
	# a frame of the mission-complete card
	await frames(6)
	await shot("pt_8b_complete.png")
	say("FINAL idx=%d done=%s state=%s" % [step_index(), str(main._tut.done()), str(main._tut.state().get("title", ""))])
	say("REWARDS %s" % str(main._tut.reward_total()))
	say("PURSE gold=%s renown=%s requested=%s" % [f1(_pget("gold")), str(_pget("renown")), str(main._tut.reward_total())])


# ------------------------------------------------------------------ phase B probes

func phase_b() -> void:
	say("=========== PHASE B: reset / replay probes")
	await frames(2)
	var ship_rations: float = float(main.sim.ship.get("rations", 0.0))
	var ship_water: float = float(main.sim.ship.get("water_store", 0.0))
	say("PROBE crew-screen store mirror: Game.player rations=%s water=%s ; sim.ship rations=%s water_store=%s" % [
		f1(_pget("rations", -1)), f1(_pget("water", -1)), f1(ship_rations), f1(ship_water)])

	# (b) does the tutorial ever block the ship's controls?
	var idx_before: int = step_index()
	await joy_press(1.0, -1.0)          # full throttle, hard over
	var h0: float = float(main.sim.ship.heading)
	var s0: float = float(main.sim.ship.speed)
	await frames(40)
	var h1: float = float(main.sim.ship.heading)
	var s1: float = float(main.sim.ship.speed)
	await joy_release()
	say("PROBE controls blocked? heading %.3f -> %.3f, speed %.3f -> %.3f (idx %d -> %d)" % [h0, h1, s0, s1, idx_before, step_index()])

	# Replay Tutorial from settings
	if not main.settings_screen.is_open():
		main._toggle_settings()
	await frames(3)
	var sres: String = main.settings_screen.press("replay")
	await frames(3)
	say("PROBE replay: settings.press('replay') -> '%s' ; idx now %d (was %d), done=%s" % [
		sres, step_index(), idx_before, str(main._tut.done())])
	var card_after: bool = main.tutorial_screen.is_open()
	say("PROBE replay: card open after replay = %s ; _tut_active=%s" % [str(card_after), str(main._tut_active)])
	say("PROBE replay: foe list = %s" % str(_foe_summary()))

	# what happens to step 6 when the foe is gone?
	var foe = _first_tutorial_foe()
	if foe != null:
		foe["dead"] = true
		if foe.get("node", null) != null and is_instance_valid(foe["node"]):
			foe["node"].visible = false
		main._release_ship_node(foe) if main.has_method("_release_ship_node") else null
	await frames(10)
	say("PROBE foe gone: enemies alive = %d ; ctx enemy=%s dist=%s ; idx=%d" % [
		_alive_enemies(), str(ctx().get("enemy_id", "?")), f1(ctx().get("enemy_dist_m", -1)), step_index()])
	# can the player still do step 1 after the replay?
	await joy_press(0.0, -1.0)
	await frames(120)
	await joy_release()
	say("PROBE after replay: throttle step ctx { %s } idx=%d" % [ctx_line(ctx()), step_index()])
	await shot("pt_b_after_replay.png")

	# (a) stuck without a way out: no hands / irons / no target
	say("PROBE stuck-states:")
	say("  rations=%s water=%s hands=%s mutiny_risk=%s" % [
		f1(_pget("rations", -1)), f1(_pget("water", -1)),
		str((main.sim.crew_alive() as Array).size()), f1(_pget("mutiny_risk", -1))])
	var wind_pt: String = String(_pget("point_of_sail", ""))
	say("  point_of_sail now = %s" % wind_pt)
	# steer into the wind on purpose: does anything tell the player what happened?
	main._toggle_helm()   # free the helm
	_pset("course_on", false)
	await joy_press(1.0, -1.0)
	var saw_irons: bool = false
	var deadline2: float = Time.get_ticks_msec() / 1000.0 + 40.0
	while Time.get_ticks_msec() / 1000.0 < deadline2:
		await process_frame
		if String(_pget("point_of_sail", "")) == "in_irons":
			saw_irons = true
			break
	await joy_release()
	say("  reached in_irons=%s ; speed_kn=%s ; log='%s'" % [str(saw_irons), f1(float(main.sim.ship.speed) * 1.9438), log_top()])
	await shot("pt_b_in_irons.png")


func _foe_summary() -> String:
	var out: Array = []
	for e in main.enemies:
		if bool(e.get("dead", false)):
			continue
		out.append("%s(tut=%s, d=%.0f m)" % [String(e.def_id), str(bool(e.get("tutorial_foe", false))),
			main.sim.ship.pos.distance_to(e.sim.ship.pos)])
	return ", ".join(PackedStringArray(out))


func _alive_enemies() -> int:
	var n: int = 0
	for e in main.enemies:
		if not bool(e.get("dead", false)):
			n += 1
	return n


func _first_tutorial_foe():
	for e in main.enemies:
		if bool(e.get("tutorial_foe", false)) and not bool(e.get("dead", false)):
			return e
	return null


## True when the hull BOARD would grapple is the lesson merchant, not an ambient one.
func _foe_in_reach_is_lesson() -> bool:
	var e = main._closest_enemy(70.0)
	if e == null:
		return false
	return bool((e as Dictionary).get("tutorial_foe", false))


# ------------------------------------------------------------------ report

func write_report() -> void:
	var f := FileAccess.open(ProjectSettings.globalize_path("res://shots/pt_log.json"), FileAccess.WRITE)
	if f == null:
		say("!! could not write shots/pt_log.json")
		return
	f.store_string(JSON.stringify(rows, "  "))
	f.close()
	say("REPORT rows=%d -> shots/pt_log.json" % rows.size())
	for r in rows:
		say("  %d %s %s" % [int(r["n"]), String(r["id"]), String(r["verdict"])])
