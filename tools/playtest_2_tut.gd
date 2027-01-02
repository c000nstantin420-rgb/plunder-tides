extends SceneTree

## Playtest 2 — part C: the ten-step tutorial, played in order with real input.
## Every step is closed by doing the thing its card names; each card is shot before
## the action so the frame shows the card, its text and the control it names.
## usage: DISPLAY=:99 godot --path . --script tools/playtest_2_tut.gd

const OUT := "res://shots/"
var main
var game
var rows: Array = []
var last_shot: String = ""


func _initialize() -> void:
	call_deferred("_run")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func say(s: String) -> void:
	print("PT2 ", s)


func hud() -> Dictionary:
	return main.hud_state()


func ctx() -> Dictionary:
	return main._tut_ctx


func idx() -> int:
	return int(main._tut.index())


func card() -> Dictionary:
	return main._tut.current()


func f1(v) -> String:
	return "%.2f" % float(v)


func rect_of(a) -> Rect2:
	if a is Rect2:
		return a
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))


func shot(name: String) -> String:
	if DisplayServer.get_name() == "headless":
		return ""
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null or img.get_width() < 2:
		return ""
	var path: String = ProjectSettings.globalize_path(OUT + name)
	img.save_png(path)
	last_shot = path
	say("SHOT %s" % path)
	return path


func click_at(pos: Vector2, label: String) -> void:
	var d := InputEventMouseButton.new()
	d.button_index = MOUSE_BUTTON_LEFT
	d.pressed = true
	d.position = pos
	d.global_position = pos
	Input.parse_input_event(d)
	await frames(2)
	var u := InputEventMouseButton.new()
	u.button_index = MOUSE_BUTTON_LEFT
	u.pressed = false
	u.position = pos
	u.global_position = pos
	Input.parse_input_event(u)
	await frames(2)
	say("  CLICK %s (%.0f,%.0f)" % [label, pos.x, pos.y])


func click_rect(r: Rect2, label: String) -> void:
	await click_at(r.position + r.size * 0.5, label)


func tap_hud(id: String) -> bool:
	var rects: Dictionary = main.hud.touch_rects()
	if not rects.has(id):
		say("  !! HUD control '%s' not in touch_rects()" % id)
		return false
	await click_rect(rect_of(rects[id]), "HUD:" + id)
	return true


func touch(x: float, y: float, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = down
	ev.position = Vector2(x, y)
	Input.parse_input_event(ev)


func joy_centre() -> Vector2:
	var rr := rect_of(main.hud.touch_rects().get("joy", [26, 562, 204, 204]))
	return rr.position + rr.size * 0.5


func joy_down(nx: float, ny: float) -> void:
	var c: Vector2 = joy_centre()
	touch(c.x + nx * 76.0, c.y + ny * 76.0, true)
	await frames(2)
	say("  JOY down (%.2f,%.2f) -> %s" % [nx, ny, str(main.hud.joy_vec)])


func joy_drag(nx: float, ny: float) -> void:
	var c: Vector2 = joy_centre()
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = c + Vector2(nx, ny) * 76.0
	ev.relative = Vector2.ZERO
	Input.parse_input_event(ev)
	await frames(1)


func joy_up() -> void:
	var c: Vector2 = joy_centre()
	touch(c.x, c.y, false)
	await frames(2)
	say("  JOY up -> %s" % str(main.hud.joy_vec))


func key(code: Key, label: String) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	await frames(2)
	var e2 := InputEventKey.new()
	e2.keycode = code
	e2.physical_keycode = code
	e2.pressed = false
	Input.parse_input_event(e2)
	await frames(2)
	say("  KEY %s" % label)


func rec(n: int, action: String, numbers: String, frame: String, verdict: String, defect: String) -> void:
	rows.append({"step": n, "id": String(card().get("id", "")), "title": String(card().get("title", "")),
		"action": action, "numbers": numbers, "frame": frame, "verdict": verdict, "defect": defect})
	say("STEP %d %-12s %-8s %s" % [n, String(card().get("id", "")), verdict, numbers.substr(0, 160)])


func ctx_line() -> String:
	var c: Dictionary = ctx()
	return "thr=%.2f kn=%.2f crs_on=%s err=%.1f pos=%s chart=%s cport=%s at_port=%s port=%s crew_open=%s r=%.1f w=%.1f hands=%d cargo=%s enemy=%s d=%.1f engaged=%s shots=%s board=%s won=%s prize=%s struck=%s reload=%.1f" % [
		float(c.get("throttle", -1)), float(c.get("speed_kn", -1)), str(c.get("course_on", "?")),
		float(c.get("helm_err_deg", -1)), str(c.get("point_of_sail", "?")),
		str(c.get("chart_open", "?")), str(c.get("course_port", "?")), str(c.get("at_port", "?")),
		str(c.get("arrived_port", "?")), str(c.get("crew_open", "?")),
		float(c.get("rations", -1)), float(c.get("water", -1)), int(c.get("crew_living", -1)),
		str(c.get("cargo_used", "?")), str(c.get("enemy_id", "?")), float(c.get("enemy_dist_m", -1)),
		str(c.get("engaged", "?")), str(c.get("shots_fired", "?")), str(c.get("boarding", "?")),
		str(c.get("boarding_won", "?")), str(c.get("prize_taken", "?")), str(c.get("struck", "?")),
		float(c.get("reload_s", -1))]


## The card, its text and what it points at. The screen publishes no target rect.
func card_note() -> String:
	var st: Dictionary = main._tut.state()
	var keys: Array = st.keys()
	return "step %s/%s '%s' target='%s' rects_on_card=%s" % [str(st.get("step", "?")), str(st.get("total", "?")),
		str(st.get("title", "?")), str(st.get("target", "")),
		str(keys.has("target_rect") or keys.has("arrow"))]


func wait_idx(want: int, budget_s: float, label: String) -> bool:
	var t: float = Time.get_ticks_msec() / 1000.0
	var g0: float = float(main.world_time)
	var ok: bool = false
	while Time.get_ticks_msec() / 1000.0 < t + budget_s:
		await process_frame
		if idx() >= want:
			ok = true
			break
	say("  wait %s: idx=%d, %.0f s wall = %.0f s game" % [label, idx(), Time.get_ticks_msec() / 1000.0 - t,
		float(main.world_time) - g0])
	return ok


func _run() -> void:
	var p: String = ProjectSettings.globalize_path("user://plunder_save.json")
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	game = root.get_node_or_null("Game")
	await frames(40)
	say("BOOT idx=%d card_open=%s %s" % [idx(), str(main.tutorial_screen.is_open()), card_note()])
	await play()
	var path: String = ProjectSettings.globalize_path(OUT + "pt2_tut_log.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(rows, "  "))
		f.close()
	var bad: int = 0
	for r in rows:
		if String(r["verdict"]).begins_with("FAIL"):
			bad += 1
	say("REPORT steps=%d fail=%d -> %s" % [rows.size(), bad, path])
	say("FINAL idx=%d done=%s rewards=%s gold=%s renown=%s" % [idx(), str(main._tut.done()),
		str(main._tut.reward_total()), str(game.player.get("gold", "?")), str(game.player.get("renown", "?"))])
	quit(0)


func play() -> void:
	# ======================= 0. the onboarding cards + their arrows =======================
	# A fresh save opens BOTH teaching layers: this 6-card overlay (which is the one that
	# draws an arrow) on top of the mission card. Step through it with real NEXT presses.
	if main.hud.onboarding != null and main.hud.onboarding.is_open():
		var sz0: Vector2 = root.get_visible_rect().size
		var guard: int = 0
		while main.hud.onboarding.is_open() and guard < 12:
			guard += 1
			var lay: Dictionary = main.hud.onboarding.layout(sz0)
			var has_t: bool = bool(lay.get("has_target", false))
			var tr: Rect2 = lay.get("target", Rect2())
			var controls: Array = lay.get("target_controls", [])
			var f_ob: String = await shot("pt2_00onb_%d_%s.png" % [int(lay.get("step", 0)), String(lay.get("id", "?"))])
			rec(0, "onboarding card %d/%d '%s' — %s" % [int(lay.get("step", 0)), int(lay.get("total", 6)),
				String(lay.get("title", "?")), String(lay.get("text", ""))],
				"arrow=%s target=%s controls=%s" % [str(has_t), str(tr), str(controls)], f_ob,
				"PASS" if has_t else "FAIL",
				"" if has_t else "the card names a control that is not on screen, so no arrow is drawn")
			await click_rect(lay.get("next", Rect2()), "onboarding NEXT")
			await frames(3)
		say("ONBOARDING closed=%s" % str(not main.hud.onboarding.is_open()))
	# ======================= step 1: throttle =======================
	var i0: int = idx()
	var f1p: String = await shot("pt2_01_throttle_card.png")
	say("CARD 1 %s" % card_note())
	await joy_down(0.0, -1.0)
	var ok1: bool = await wait_idx(1, 90.0, "throttle")
	var f1b: String = await shot("pt2_01b_throttle_passed.png")
	rec(1, "pushed the throttle forward on the joystick and held it", ctx_line(), f1p,
		"PASS" if ok1 else "FAIL", "" if ok1 else "throttle 100% with way on did not close the step")
	# ======================= step 2: helm + course =======================
	var f2p: String = await shot("pt2_02_helm_card.png")
	say("CARD 2 %s" % card_note())
	var course_before: float = rad_to_deg(float(game.player.get("course", 0.0)))
	await tap_hud("helm")
	await frames(3)
	var course_auto: float = rad_to_deg(float(game.player.get("course", 0.0)))
	await tap_hud("course_right1")
	await frames(3)
	var course_nudged: float = rad_to_deg(float(game.player.get("course", 0.0)))
	var ok2: bool = await wait_idx(2, 90.0, "AUTO helm + trim")
	var f2b: String = await shot("pt2_02b_helm_passed.png")
	rec(2, "tapped AUTO-HELM, then trimmed the course with +1", "course %.1f -> %.1f (AUTO) -> %.1f (+1); %s" % [
		course_before, course_auto, course_nudged, ctx_line()], f2p, "PASS" if ok2 else "FAIL",
		"" if ok2 else "AUTO + a trim did not close the step")
	# ======================= step 3: wind rose =======================
	var f3p: String = await shot("pt2_03_wind_card.png")
	say("CARD 3 %s" % card_note())
	# First the honest question: does it close on its own with no input at all?
	var g_idle0: float = float(main.world_time)
	var idle_pass: bool = false
	var t_idle: float = Time.get_ticks_msec() / 1000.0
	while Time.get_ticks_msec() / 1000.0 < t_idle + 40.0:
		await process_frame
		if idx() >= 3:
			idle_pass = true
			break
	var idle_game: float = float(main.world_time) - g_idle0
	say("  step 3 with ZERO input: passed=%s after %.1f s game (%.0f s wall)" % [str(idle_pass), idle_game,
		Time.get_ticks_msec() / 1000.0 - t_idle])
	var steered: String = "no input needed"
	if not idle_pass:
		# fall off the wind until the compass says a fast point, then hold
		for i in 12:
			await joy_drag(0.6, -1.0)
			await frames(4)
			var pos_now: String = String(game.player.get("point_of_sail", ""))
			if pos_now in ["beam_reach", "broad_reach", "running"]:
				steered = "fell off to %s with the stick" % pos_now
				break
		await joy_drag(0.0, -1.0)
	var ok3: bool = idle_pass or await wait_idx(3, 120.0, "fast point 3 s")
	var f3b: String = await shot("pt2_03b_wind_passed.png")
	rec(3, steered if not idle_pass else "touched nothing and let the card sit", "%s ; %s" % [
		("closed with zero input after %.1f s game" % idle_game) if idle_pass else "closed by steering", ctx_line()],
		f3p, "PASS" if ok3 else "FAIL",
		("the step closes with no input: the point of sail and the speed are already there at boot"
			if idle_pass else "") if ok3 else "step 3 did not close")
	# ======================= step 4: chart + arrive =======================
	var f4p: String = await shot("pt2_04_chart_card.png")
	say("CARD 4 %s" % card_note())
	await key(KEY_M, "M (chart)")
	await frames(6)
	var sz: Vector2 = main.chart.view_size()
	var pts: Array = (main.chart.layout(sz) as Dictionary).get("ports", [])
	var best: Dictionary = {}
	var bd: float = 1e9
	for p2 in pts:
		var pd: Dictionary = p2
		var d: float = (pd.get("wpos", Vector2.ZERO) as Vector2).distance_to(main.sim.ship.pos)
		if d < bd:
			bd = d
			best = pd
	var f4a: String = await shot("pt2_04a_chart_open.png")
	say("  chart open, nearest port '%s' at %.0f m" % [str(best.get("name", "?")), bd])
	await click_at(best.get("pos", Vector2.ZERO), "chart port " + String(best.get("name", "?")))
	await frames(3)
	say("  after the port press: %s" % ctx_line())
	await click_rect(main.chart.close_rect(main.chart.view_size()), "chart X")
	await frames(4)
	var f4b: String = await shot("pt2_04b_course_set.png")
	# sail her in with the stick (the autopilot is on; a push is only an override)
	var t4: float = Time.get_ticks_msec() / 1000.0
	var g4: float = float(main.world_time)
	var arr: bool = false
	var interventions: int = 0
	var last_move: float = t4
	var d_now: float = main.sim.ship.pos.distance_to(main.course.target())
	var d_prev: float = d_now
	while Time.get_ticks_msec() / 1000.0 < t4 + 240.0:
		await process_frame
		if bool(ctx().get("at_port", false)):
			arr = true
			break
		if idx() > 4:
			arr = true
			break
		d_now = main.sim.ship.pos.distance_to(main.course.target()) if main.course.has_target() else d_now
		if d_now < d_prev - 1.0:
			d_prev = d_now
			last_move = Time.get_ticks_msec() / 1000.0
		if Time.get_ticks_msec() / 1000.0 - last_move > 20.0 and interventions < 5:
			interventions += 1
			var want: float = atan2((main.course.target() - main.sim.ship.pos).x,
				-(main.course.target() - main.sim.ship.pos).y)
			var diff: float = rad_to_deg(wrapf(want - float(main.sim.ship.heading), -PI, PI))
			say("  arrival stall at %.1f m — steering %.0f deg" % [d_now, diff])
			await joy_down(clampf(diff / 25.0, -1.0, 1.0), -1.0)
			await frames(30)
			await joy_up()
			last_move = Time.get_ticks_msec() / 1000.0
	say("ARRIVE at_port=%s port=%s after %.0f s wall = %.0f s game, %d interventions" % [
		str(ctx().get("at_port", false)), str(ctx().get("arrived_port", "")), Time.get_ticks_msec() / 1000.0 - t4,
		float(main.world_time) - g4, interventions])
	var ok4: bool = await wait_idx(4, 60.0, "arrival")
	var f4c: String = await shot("pt2_04c_arrived.png")
	rec(4, "opened the chart with M, pressed the nearest port on the sheet, closed it and sailed her into the harbour",
		"port pressed=%s (%.0f m); course_port=%s arrived=%s; %s" % [str(best.get("name", "?")), bd,
			str(ctx().get("course_port", "?")), str(ctx().get("arrived_port", "?")), ctx_line()],
		f4a, "PASS" if ok4 else "FAIL",
		"" if ok4 else "arrived at '%s' but the plotted port was '%s' (the step wants the plotted port)" % [
			str(ctx().get("arrived_port", "?")), str(ctx().get("course_port", "?"))])
	# ======================= step 5: provisions =======================
	var f5p: String = await shot("pt2_05_provisions_card.png")
	say("CARD 5 %s" % card_note())
	await tap_hud("crew")
	await frames(6)
	var f5a: String = await shot("pt2_05a_crew_open.png")
	say("  crew screen open=%s stores %s" % [str(main.crew_screen.is_open()), ctx_line()])
	await key(KEY_ESCAPE, "ESC (crew)")
	await frames(3)
	# and take something on at the quay: DOCK -> Market -> first good
	var r: Dictionary = hud()
	if String(r.get("prompt", "")) != "":
		var db = main.hud.get_node_or_null("DockBtn")
		if db != null:
			await click_rect(Rect2(db.global_position, db.size), "DOCK")
			await frames(6)
		var rows_txt: Array = []
		for b in main.hud._dlg_btns:
			if b != null and is_instance_valid(b):
				rows_txt.append(String((b as Button).text))
		say("  dock sheet rows=%s" % str(rows_txt))
		var bought: bool = false
		for b in main.hud._dlg_btns:
			if b != null and String((b as Button).text).to_lower().contains("market"):
				await click_rect(Rect2((b as Control).global_position, (b as Control).size), "Market")
				bought = true
				break
		await frames(5)
		if bought and main.hud._dlg_btns.size() > 1:
			var ob = main.hud._dlg_btns[0]
			await click_rect(Rect2((ob as Control).global_position, (ob as Control).size), "buy first good")
			await frames(5)
		say("  after the buy: %s" % ctx_line())
		var cb = main.hud.port_menu.close_btn
		if cb != null:
			await click_rect(Rect2((cb as Control).global_position, (cb as Control).size), "sheet X")
			await frames(3)
	else:
		say("  no DOCK prompt: bought nothing")
	var ok5: bool = await wait_idx(5, 90.0, "a store count moves")
	var f5b: String = await shot("pt2_05b_provisions_passed.png")
	rec(5, "opened the crew screen and then bought a good at the quay so a number moved",
		ctx_line(), f5a, "PASS" if ok5 else "FAIL", "" if ok5 else "opening the crew screen + a purchase did not close the step")
	# ======================= step 6: engage =======================
	var f6p: String = await shot("pt2_06_engage_card.png")
	say("CARD 6 %s" % card_note())
	var lesson = null
	for e in main.enemies:
		if bool(e.get("tutorial_foe", false)) and not bool(e.get("dead", false)):
			lesson = e
	var near0 = main._closest_enemy(1.0e9)
	var d_near: float = main.sim.ship.pos.distance_to((near0 as Dictionary).sim.ship.pos) if near0 != null else -1.0
	say("  nearest hull at step 6 = %s (%s) at %.0f m ; lesson hull %s" % [str((near0 as Dictionary).get("def_id", "?")),
		str((near0 as Dictionary).get("kind", "?")), d_near, str(lesson != null)])
	if bool(game.player.get("course_on", false)):
		await tap_hud("helm")
		await frames(3)
	await joy_down(0.0, -1.0)
	var g6: float = float(main.world_time)
	var label_at_400: String = ""
	var engaged_press: bool = false
	var pressed_at: float = -1.0
	var press_label: String = ""
	var pushed_engage: bool = false
	var guard6: int = 0
	while float(main.world_time) - g6 < 260.0 and guard6 < 4000:
		guard6 += 1
		var e6 = lesson if lesson != null else main._closest_enemy(1.0e9)
		if e6 == null:
			await frames(1)
			continue
		var d6: float = main.sim.ship.pos.distance_to((e6 as Dictionary).sim.ship.pos)
		var want6: float = atan2(((e6 as Dictionary).sim.ship.pos - main.sim.ship.pos).x,
			-((e6 as Dictionary).sim.ship.pos - main.sim.ship.pos).y)
		var diff6: float = rad_to_deg(wrapf(want6 - float(main.sim.ship.heading), -PI, PI))
		await joy_drag(clampf(diff6 / 22.0, -1.0, 1.0), -1.0)
		var act6: String = String(hud().get("action", "?"))
		if act6 == "engage" and label_at_400 == "":
			# the card's own instruction reads the button: ENGAGE inside 400 m. Measured in
			# the previous run: that press opens a fight and closes NOTHING (see pt2_tut_attempt1).
			label_at_400 = act6
			say("  action reads '%s' at %.0f m (hull in range: %s)" % [act6, d6,
				str((main._closest_enemy(400.0) as Dictionary).get("def_id", "?")) if main._closest_enemy(400.0) != null else "?"])
		if d6 < 24.0 and float(main._reload_t) <= 0.0:
			var rb6b: Dictionary = main.hud.touch_rects()
			if rb6b.has("board"):
				press_label = String(hud().get("action_label", "?"))
				await click_rect(rect_of(rb6b["board"]), "action '%s' at %.1f m" % [press_label, d6])
				pressed_at = d6
				await frames(10)
				say("  action '%s' pressed at %.1f m -> combat=%s grappled=%s idx=%d" % [press_label, d6,
					str(main.combat.is_open()), str(main.duel.grappled()) if main.duel != null else "no duel", idx()])
				break
	var ok6: bool = await wait_idx(6, 120.0, "a fight joined inside 400 m")
	var f6b: String = await shot("pt2_06b_engage_passed.png")
	rec(6, "ran the lesson merchant down (full canvas, stick astern of her) and pressed the action button", 
		"nearest hull at step open=%s (%.0f m) action='%s'; then '%s' at %.1f m; %s" % [
			str((near0 as Dictionary).get("def_id", "?")), d_near, label_at_400,
			press_label, pressed_at, ctx_line()], f6p, "PASS" if ok6 else "FAIL",
		"" if ok6 else "step 6 did not close after an ENGAGE press and a grapple")
	# ======================= step 7: broadside =======================
	var f7p: String = await shot("pt2_07_broadside_card.png")
	say("CARD 7 %s" % card_note())
	var shots0: int = int(ctx().get("shots_fired", 0))
	var fired: bool = false
	if main.combat.is_open() and main.duel != null:
		var btns7: Dictionary = main.combat.state().get("buttons", {})
		var guard7: int = 0
		while main.combat.is_open() and main.duel != null and guard7 < 400:
			guard7 += 1
			var st7: Dictionary = main.duel.state()
			var me7: Dictionary = (st7.get("me", {}) as Dictionary)
			if float(me7.get("reload", 0.0)) > 0.25:
				await frames(1)
				continue
			var bkey: String = ""
			for k in btns7.keys():
				if String(k).to_upper() == "FIRE":
					bkey = String(k)
			if bkey == "":
				break
			var logn: int = (st7.get("log", []) as Array).size()
			await click_rect(rect_of(btns7[bkey]), "duel " + bkey)
			await frames(4)
			var st7b: Dictionary = main.duel.state() if main.duel != null else st7
			var nl: Array = (st7b.get("log", []) as Array)
			say("  FIRE pressed: log grew %d->%d newest='%s' reload now %.1f" % [logn, nl.size(),
				str(nl[nl.size() - 1]) if nl.size() > 0 else "", float((st7b.get("me", {}) as Dictionary).get("reload", -1))])
			fired = nl.size() > logn
			if fired:
				break
			await frames(10)
	var f7b: String = await shot("pt2_07b_broadside_fired.png")
	var ok7: bool = await wait_idx(7, 60.0, "one broadside")
	rec(7, "pressed FIRE in the duel (the guns reload on their own clock)", "shots %d->%s log_moved=%s; %s" % [
		shots0, str(ctx().get("shots_fired", "?")), str(fired), ctx_line()], f7b, "PASS" if ok7 else "FAIL",
		"" if ok7 else "a volley was pressed but shots_fired did not move")
	# ======================= step 8: break off =======================
	var f8p: String = await shot("pt2_08_escape_card.png")
	say("CARD 8 %s" % card_note())
	if main.combat.is_open():
		var btns8: Dictionary = main.combat.state().get("buttons", {})
		for k in btns8.keys():
			var kl: String = String(k).to_lower()
			if kl == "cease" or kl == "break" or kl == "break_off":
				await click_rect(rect_of(btns8[k]), "BREAK OFF (" + String(k) + ")")
				break
		await frames(4)
	var foe8 = main._closest_enemy(1000.0)
	var sep8: float = main.sim.ship.pos.distance_to((foe8 as Dictionary).sim.ship.pos) if foe8 != null else -1.0
	say("  BREAK OFF: combat=%s reload=%.1f separation=%.1f" % [str(main.combat.is_open()), float(main._reload_t), sep8])
	var f8b: String = await shot("pt2_08b_escape_done.png")
	var ok8: bool = await wait_idx(8, 60.0, "BREAK OFF")
	rec(8, "pressed BREAK OFF in the duel", "combat=%s reload=%.1f s separation=%.1f m; %s" % [
		str(main.combat.is_open()), float(main._reload_t), sep8, ctx_line()], f8p, "PASS" if ok8 else "FAIL",
		"" if ok8 else "BREAK OFF did not close the step")
	# ======================= step 9: grapple under 25 m =======================
	var f9p: String = await shot("pt2_09_grapple_card.png")
	say("CARD 9 %s" % card_note())
	var t9: float = Time.get_ticks_msec() / 1000.0
	var g9: float = float(main.world_time)
	var grappled: bool = false
	while Time.get_ticks_msec() / 1000.0 < t9 + 300.0:
		await process_frame
		if idx() > 8:
			grappled = true
			break
		var e9 = main._closest_enemy(1000.0)
		if e9 == null:
			continue
		var d9: float = main.sim.ship.pos.distance_to((e9 as Dictionary).sim.ship.pos)
		var act9: String = String(hud().get("action", "?"))
		var kn9: float = absf(float(main.sim.ship.speed)) * 1.9438
		# run at her with the stick, the way the card tells the player to
		var want9: float = atan2(((e9 as Dictionary).sim.ship.pos - main.sim.ship.pos).x,
			-((e9 as Dictionary).sim.ship.pos - main.sim.ship.pos).y)
		var diff9: float = rad_to_deg(wrapf(want9 - float(main.sim.ship.heading), -PI, PI))
		if d9 > 24.0:
			await joy_drag(clampf(diff9 / 22.0, -1.0, 1.0), -1.0)
			if float(main._reload_t) <= 0.0 and d9 < 30.0:
				var rb9: Dictionary = main.hud.touch_rects()
				if rb9.has("board"):
					await click_rect(rect_of(rb9["board"]), "action at %.1f m" % d9)
					await frames(5)
					say("  action pressed at %.1f m (label %s) -> combat=%s" % [d9, act9, str(main.combat.is_open())])
		elif act9 == "grapple" or act9 == "engage":
			var rb9b: Dictionary = main.hud.touch_rects()
			if rb9b.has("board"):
				await click_rect(rect_of(rb9b["board"]), "action at %.1f m" % d9)
				await frames(5)
				say("  action pressed at %.1f m -> combat=%s grappled=%s" % [d9, str(main.combat.is_open()),
					str(main.duel.grappled()) if main.duel != null else "no duel"])
				await frames(20)
	say("  grapple run: %.0f s wall = %.0f s game, idx=%d" % [Time.get_ticks_msec() / 1000.0 - t9,
		float(main.world_time) - g9, idx()])
	var ok9: bool = await wait_idx(9, 90.0, "grapple inside 25 m")
	var f9b: String = await shot("pt2_09b_grapple_done.png")
	rec(9, "ran her down at full canvas and pressed the action button inside 25 m", "idx=%d; %s" % [idx(), ctx_line()],
		f9p, "PASS" if ok9 else "FAIL", "" if ok9 else "a grapple under 25 m did not close the step")
	# ======================= step 10: win and take her =======================
	var f10p: String = await shot("pt2_10_prize_card.png")
	say("CARD 10 %s" % card_note())
	var t10: float = Time.get_ticks_msec() / 1000.0
	var guard10: int = 0
	while Time.get_ticks_msec() / 1000.0 < t10 + 240.0 and main.duel != null and main.combat.is_open() and guard10 < 1200:
		guard10 += 1
		var st10: Dictionary = main.duel.state()
		var btns10: Dictionary = main.combat.state().get("buttons", {})
		var board_active: bool = bool((st10.get("boarding", {}) as Dictionary).get("active", false))
		var struck: bool = bool(st10.get("strikes", false))
		if struck and btns10.has("TAKE"):
			await click_rect(rect_of(btns10["TAKE"]), "duel TAKE")
			break
		if board_active and btns10.has("BOARD"):
			await click_rect(rect_of(btns10["BOARD"]), "duel BOARD")
		elif btns10.has("FIRE"):
			await click_rect(rect_of(btns10["FIRE"]), "duel FIRE")
		else:
			await frames(2)
		if guard10 % 40 == 0:
			say("  duel: range=%.0f me=%.0f them=%.0f boarding=%s ended='%s'" % [
				float(st10.get("range", -1)), float((st10.get("me", {}) as Dictionary).get("hull", -1)),
				float((st10.get("them", {}) as Dictionary).get("hull", -1)),
				str((st10.get("boarding", {}) as Dictionary).get("winner", "")), str(st10.get("ended", ""))])
	var dst: Dictionary = main.duel.state() if main.duel != null else {}
	say("  prize: ended='%s' winner=%s prize=%s strikes=%s gold=%s renown=%s" % [str(dst.get("ended", "?")),
		str((dst.get("boarding", {}) as Dictionary).get("winner", "")), str(dst.get("prize", false)),
		str(dst.get("strikes", false)), str(game.player.get("gold", "?")), str(game.player.get("renown", "?"))])
	var ok10: bool = await wait_idx(10, 90.0, "a decided deck fight")
	var f10b: String = await shot("pt2_10b_prize_done.png")
	rec(10, "fought the deck fight out (and took her when she struck)", "ended='%s' winner=%s prize=%s; %s" % [
		str(dst.get("ended", "?")), str((dst.get("boarding", {}) as Dictionary).get("winner", "")),
		str(dst.get("prize", false)), ctx_line()], f10p, "PASS" if ok10 else "FAIL",
		"" if ok10 else "the deck fight did not resolve into a win/prize")
	# the mission-complete card
	await frames(8)
	var f_end: String = await shot("pt2_10c_complete.png")
	say("COMPLETE card=%s title='%s' rewards=%s" % [str(main.tutorial_screen.is_open()),
		str(main._tut.state().get("title", "")), str(main._tut.reward_total())])
	rows.append({"step": 11, "id": "complete", "title": "Tutorial complete", "action": "let the mission finish",
		"numbers": "idx=%d rewards=%s gold=%s renown=%s" % [idx(), str(main._tut.reward_total()),
			str(game.player.get("gold", "?")), str(game.player.get("renown", "?"))],
		"frame": f_end, "verdict": "PASS" if main._tut.done() else "FAIL",
		"defect": "" if main._tut.done() else "the mission did not complete"})
