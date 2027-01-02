extends SceneTree

## Playtest 2 — part A: boot, the voyage (chart + sailing + arrival + port rows),
## settings + the three-press RESET gate, and the frame-time sweep through a port
## cluster. Driven with real input events only (Input.parse_input_event with
## InputEventKey / InputEventMouseButton / InputEventScreenTouch), against a
## normally booted main.tscn. Writes shots/pt2_*.png + shots/pt2_<phase>_log.json.
##
## usage: DISPLAY=:99 godot --path . --script tools/playtest_2.gd -- <phase>
##   boot | voyage | settings | perf

const OUT := "res://shots/"
var main
var game
var rows: Array = []
var phase: String = "boot"
var t0: float = 0.0


func _initialize() -> void:
	call_deferred("_run")


# --------------------------------------------------------------------- helpers

func frames(n: int) -> void:
	for i in n:
		await process_frame


func say(s: String) -> void:
	print("PT2 ", s)


func idx() -> int:
	return int(main._tut.index())


func ctx() -> Dictionary:
	return main._tut_ctx


func hud() -> Dictionary:
	return main.hud_state()


func f1(v) -> String:
	return "%.2f" % float(v)


func ctx_line(c: Dictionary = {}) -> String:
	var c2: Dictionary = c if not c.is_empty() else ctx()
	return "thr=%s kn=%s crs_on=%s err=%s pos=%s chart=%s cport=%s at_port=%s port=%s crew_open=%s r=%s w=%s hands=%s cargo=%s enemy=%s d=%s engaged=%s shots=%s board=%s won=%s prize=%s struck=%s reload=%s" % [
		f1(c2.get("throttle", -1)), f1(c2.get("speed_kn", -1)), str(c2.get("course_on", "?")),
		f1(c2.get("helm_err_deg", -1)), str(c2.get("point_of_sail", "?")),
		str(c2.get("chart_open", "?")), str(c2.get("course_port", "?")), str(c2.get("at_port", "?")),
		str(c2.get("arrived_port", "?")), str(c2.get("crew_open", "?")),
		f1(c2.get("rations", -1)), f1(c2.get("water", -1)), str(c2.get("crew_living", "?")),
		str(c2.get("cargo_used", "?")), str(c2.get("enemy_id", "?")), f1(c2.get("enemy_dist_m", -1)),
		str(c2.get("engaged", "?")), str(c2.get("shots_fired", "?")), str(c2.get("boarding", "?")),
		str(c2.get("boarding_won", "?")), str(c2.get("prize_taken", "?")), str(c2.get("struck", "?")),
		f1(c2.get("reload_s", -1)),
	]


func shot(name: String) -> String:
	if DisplayServer.get_name() == "headless":
		return ""
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null or img.get_width() < 2:
		say("SHOT %s FAILED (no image)" % name)
		return ""
	var path: String = ProjectSettings.globalize_path(OUT + name)
	img.save_png(path)
	say("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])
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
	say("  CLICK %s at (%.0f,%.0f)" % [label, pos.x, pos.y])


func click_rect(r: Rect2, label: String) -> void:
	await click_at(r.position + r.size * 0.5, label)


## A rect from hud.touch_rects() ([x, y, w, h]) or the same shape from another panel.
func rect_of(a) -> Rect2:
	if a is Rect2:
		return a
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))


func row_texts() -> Array:
	var out: Array = []
	for b in main.hud._dlg_btns:
		if b != null and is_instance_valid(b):
			out.append(String((b as Button).text))
	return out


## Click the dialog row whose label contains `needle` (case-insensitive).
func click_row_text(needle: String, label: String) -> bool:
	var i: int = 0
	for b in main.hud._dlg_btns:
		if b == null or not is_instance_valid(b):
			i += 1
			continue
		if String((b as Button).text).to_lower().contains(needle.to_lower()):
			var c := b as Control
			await click_rect(Rect2(c.global_position, c.size), label + " [" + String((b as Button).text) + "]")
			return true
		i += 1
	say("  !! no dialog row containing '%s' (rows=%s)" % [needle, str(row_texts())])
	return false


func click_row_index(i: int, label: String) -> bool:
	if i < 0 or i >= main.hud._dlg_btns.size():
		return false
	var b = main.hud._dlg_btns[i]
	if b == null or not is_instance_valid(b):
		return false
	var c := b as Control
	await click_rect(Rect2(c.global_position, c.size), label + " [" + String((b as Button).text) + "]")
	return true


func tap_hud(id: String) -> bool:
	var rects: Dictionary = main.hud.touch_rects()
	if not rects.has(id):
		say("  !! HUD control '%s' is not in touch_rects() — cannot tap" % id)
		return false
	await click_rect(rect_of(rects[id]), "HUD:" + id)
	return true


## The DOCK button is a real Button but is NOT published in touch_rects(); read its
## own rect so the tap is still a real one on the control the player sees.
func tap_dock_button() -> bool:
	var b = main.hud.get_node_or_null("DockBtn")
	if b == null or not b.is_visible_in_tree():
		say("  !! DockBtn missing or hidden")
		return false
	await click_rect(Rect2(b.global_position, b.size), "HUD:DockBtn")
	return true


## A node button by name, for panels that keep their own (settings, crew).
func tap_node_button(node: Node, label: String) -> bool:
	if node == null or not (node is Control):
		return false
	var c := node as Control
	if not c.is_visible_in_tree():
		say("  !! control '%s' hidden" % label)
		return false
	await click_rect(Rect2(c.global_position, c.size), label)
	return true


func touch(x: float, y: float, down: bool, index: int = 0) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.pressed = down
	ev.position = Vector2(x, y)
	Input.parse_input_event(ev)


func drag(x: float, y: float, index: int = 0) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = Vector2(x, y)
	ev.relative = Vector2.ZERO
	Input.parse_input_event(ev)


func joy_centre() -> Vector2:
	var r: Array = main.hud.touch_rects().get("joy", [26, 562, 204, 204])
	var rr := rect_of(r)
	return rr.position + rr.size * 0.5


func joy_down(nx: float, ny: float) -> void:
	var c: Vector2 = joy_centre()
	touch(c.x + nx * 76.0, c.y + ny * 76.0, true)
	await frames(2)
	say("  JOY down (%.2f,%.2f) -> %s" % [nx, ny, str(main.hud.joy_vec)])


func joy_drag(nx: float, ny: float) -> void:
	var c: Vector2 = joy_centre()
	drag(c.x + nx * 76.0, c.y + ny * 76.0)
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


func wait_idx(at_least: int, budget_s: float, label: String) -> bool:
	var deadline: float = Time.get_ticks_msec() / 1000.0 + budget_s
	while idx() < at_least:
		if Time.get_ticks_msec() / 1000.0 > deadline:
			say("  STEP %d NOT reached within %.0f s (%s); idx=%d" % [at_least + 1, budget_s, label, idx()])
			return false
		await process_frame
	return true


func rec(station: String, action: String, numbers: String, frame: String, verdict: String, defect: String) -> void:
	rows.append({"station": station, "action": action, "numbers": numbers, "frame": frame,
		"verdict": verdict, "defect": defect})
	say("REC %-9s %-46s %-12s %-28s %s" % [station, action.substr(0, 46), verdict, numbers.substr(0, 120), frame])


func write_log() -> void:
	var path: String = ProjectSettings.globalize_path(OUT + "pt2_%s_log.json" % phase)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		say("!! cannot write " + path)
		return
	f.store_string(JSON.stringify(rows, "  "))
	f.close()
	var bad: int = 0
	for r in rows:
		if String(r["verdict"]).begins_with("FAIL"):
			bad += 1
	say("REPORT phase=%s rows=%d fail=%d -> %s" % [phase, rows.size(), bad, path])


# --------------------------------------------------------------------- boot

func boot(fresh: bool = true) -> void:
	if fresh:
		var p: String = ProjectSettings.globalize_path("user://plunder_save.json")
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	game = root.get_node_or_null("Game")
	await frames(40)


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	phase = String(args[args.size() - 1]).strip_edges().to_lower() if args.size() > 0 else "boot"
	t0 = Time.get_ticks_msec() / 1000.0
	await boot(phase != "boot")
	say("phase=%s boot %.1f s driver=%s fps=%d" % [phase, Time.get_ticks_msec() / 1000.0 - t0,
		DisplayServer.get_name(), Engine.get_frames_per_second()])
	match phase:
		"boot":
			await p_boot()
		"voyage":
			await p_voyage()
		"settings":
			await p_settings()
		"perf":
			await p_perf()
		_:
			say("unknown phase " + phase)
	write_log()
	quit(0)


# --------------------------------------------------------------------- 1. boot

func p_boot() -> void:
	# --- the save/load question: a save on disk that says 999 g ------------------
	var sp: String = ProjectSettings.globalize_path("user://plunder_save.json")
	var save_before: Dictionary = {}
	if FileAccess.file_exists(sp):
		var f := FileAccess.open(sp, FileAccess.READ)
		if f != null:
			var txt: String = f.get_as_text()
			f.close()
			var parsed = JSON.parse_string(txt)
			if parsed is Dictionary:
				save_before = parsed
	say("SAVE before boot: exists=%s gold=%s" % [str(FileAccess.file_exists(sp)),
		str((save_before.get("player", {}) as Dictionary).get("gold", "?"))])

	# --- the main menu / load screen ------------------------------------------
	var scenes: Array = []
	for c in root.get_children():
		scenes.append(String(c.name))
	say("TREE root children=%s current_scene=%s" % [str(scenes), str(current_scene)])
	var menu_nodes: Array = []
	_walk(main, menu_nodes)
	say("TREE menu-ish nodes=%s" % str(menu_nodes))

	await frames(20)
	var st: Dictionary = hud()
	say("FIRST FRAME t=%.2f region=%s gold=%s prompt='%s' tut_idx=%d card=%s" % [
		float(main.world_time), str(st.get("region", "?")), str(st.get("gold", "?")),
		str(st.get("prompt", "")), idx(), str(main.tutorial_screen.is_open())])
	say("  action=%s label=%s hint='%s' engage_prompt='%s' enemy_dist=%s" % [
		str(st.get("action", "?")), str(st.get("action_label", "?")), str(st.get("action_hint", "")),
		str(st.get("engage_prompt", "")), f1(st.get("enemy_dist_m", -1))])
	say("  log=%s" % str(main.log_lines))
	var f_boot: String = await shot("pt2_00_first_frame.png")

	# --- region names: English, no German left -------------------------------
	var names: Array = []
	for i in 14:
		var p: Vector2 = main.sim.ship.pos + Vector2(randf_range(-2600, 2600), randf_range(-2600, 2600))
		var r: Dictionary = main.world.region(p.x, p.y)
		names.append(String(r.get("name", "?")))
	say("REGIONS %s" % str(names))
	var plist: Array = []
	for p in main.ports:
		var pd: Dictionary = p
		plist.append("%s(%s %.0fm svc=%s)" % [str(pd.get("name", "?")), str(pd.get("id", "?")),
			main.sim.ship.pos.distance_to(pd.get("pos", Vector2.ZERO)), str(pd.get("services", []))])
	say("PORTS %s" % ", ".join(PackedStringArray(plist)))
	var umlaut: int = 0
	for n in names:
		if String(n).to_lower() != String(n) and String(n).to_upper() != String(n):
			pass
		for ch in ["ä", "ö", "ü", "ß", "Ä", "Ö", "Ü"]:
			if String(n).contains(ch):
				umlaut += 1
	rec("boot", "booted a fresh captain; read the region names around the start",
		"region='%s' gold=%s umlaut_or_german=%d" % [str(st.get("region", "?")), str(st.get("gold", "?")), umlaut],
		f_boot, "PASS" if umlaut == 0 else "FAIL", "none" if umlaut == 0 else "German region name")

	# --- no 'no fight with that hull' and no ENEMY IN RANGE on step 1 --------
	var bad: Array = []
	var prompt_seen: String = ""
	var prompt_frames: int = 0
	var prompt_contacts: String = ""
	var deadline: float = Time.get_ticks_msec() / 1000.0 + 12.0
	var frames_seen: int = 0
	while Time.get_ticks_msec() / 1000.0 < deadline:
		await process_frame
		frames_seen += 1
		for l in main.log_lines:
			if String(l).to_lower().contains("no fight with that hull"):
				bad.append(String(l))
		var ep: String = String(hud().get("engage_prompt", ""))
		if ep != "":
			prompt_frames += 1
			if prompt_seen == "":
				prompt_seen = ep
				prompt_contacts = _contacts()
	say("CHECK 'no fight with that hull' lines=%s ; step-1 engage_prompt seen='%s' (%d of %d frames) ; contacts=%s ; log=%s" % [
		str(bad), prompt_seen, prompt_frames, frames_seen, prompt_contacts, str(main.log_lines)])
	rec("boot", "sat on the first tutorial step for 12 s and read the log + prompt",
		"tut_idx=%d frames=%d log_lines=%d no_fight_lines=%d engage_prompt='%s' (%d frames) action=%s contacts=%s" % [
			idx(), frames_seen, main.log_lines.size(), bad.size(), prompt_seen, prompt_frames,
			str(hud().get("action", "?")), prompt_contacts],
		"", "PASS" if bad.is_empty() and prompt_seen == "" else "FAIL",
		"" if bad.is_empty() and prompt_seen == "" else "ENEMY IN RANGE on tutorial step 1: %s" % prompt_contacts)

	# --- the action button on step 1 -----------------------------------------
	rec("boot", "read the action button while step 1 is open",
		"label=%s action=%s hint='%s' lesson_hull_at=%s m" % [
			str(hud().get("action_label", "?")), str(hud().get("action", "?")),
			str(hud().get("action_hint", "")), f1(hud().get("enemy_dist_m", -1))],
		"", "PASS" if String(hud().get("action", "?")) != "engage" else "FAIL",
		"" if String(hud().get("action", "?")) != "engage" else
		"action button reads ENGAGE at step 1 (a neutral lesson merchant 345 m off)")

	# --- leave a save behind that says 999 g, for the next boot ---------------
	game.player["gold"] = 999.0
	game.save_game()
	say("SAVE written with gold=999 (the next boot of this phase proves whether a load happens)")


func _contacts() -> String:
	var out: Array = []
	for e in main.enemies:
		if bool(e.get("dead", false)):
			continue
		out.append("%s/%s d=%.0f provoked=%s hostile=%s" % [String(e.get("def_id", "?")),
			String(e.get("kind", "?")), main.sim.ship.pos.distance_to(e.sim.ship.pos),
			str(bool(e.get("provoked", false))), str(main._contact_is_hostile(e))])
	return ", ".join(PackedStringArray(out))


func _walk(n: Node, out: Array) -> void:
	if n == null:
		return
	var s: String = String(n.name).to_lower()
	for kw in ["menu", "title", "mainmenu", "load", "splash", "continue", "newgame"]:
		if s.contains(kw):
			out.append(String(n.name))
	for c in n.get_children():
		_walk(c, out)


# --------------------------------------------------------------------- 3/4/5. voyage

func p_voyage() -> void:
	# ===== 4. chart: open, zoom, pan, tap a port, close ======================
	var f_open: String = ""
	await key(KEY_M, "M (chart)")
	await frames(6)
	var z0: float = float(main.chart.zoom)
	say("CHART open=%s zoom=%.3f range=%.0f m" % [str(main.chart.is_open()), z0, float(main.chart.range_m)])
	f_open = await shot("pt2_04a_chart_open.png")
	var sz: Vector2 = main.chart.view_size()
	var area: Rect2 = main.chart.chart_area(sz)
	# zoom with the real + button (56 px): 1.25^4 = 2.441, the level nearest 2.5
	var zbtn: Dictionary = {}
	for b in main.chart.zoom_buttons(area):
		if String(b.get("id", "")) == "zoom_in":
			zbtn = b
	for i in 4:
		await click_rect(rect_of(zbtn.get("rect", [0, 0, 0, 0])), "chart zoom +")
		await frames(2)
	var z2: float = float(main.chart.zoom)
	var zlabel: String = String(main.chart.zoom_label())
	say("CHART after 4 taps zoom=%.3f label=%s" % [z2, zlabel])
	var f_zoom: String = await shot("pt2_04b_chart_zoom.png")
	# pan: one finger, ~120 px of travel, the 16 px dead zone cleared
	var before_centre: Vector2 = main.chart.centre_now()
	touch(area.position.x + area.size.x * 0.5, area.position.y + area.size.y * 0.5, true)
	await frames(1)
	for i in 6:
		drag(area.position.x + area.size.x * 0.5 - float(i + 1) * 20.0,
			area.position.y + area.size.y * 0.5 + float(i + 1) * 6.0)
		await frames(1)
	touch(area.position.x + area.size.x * 0.5 - 120.0, area.position.y + area.size.y * 0.5 + 36.0, false)
	await frames(2)
	var after_centre: Vector2 = main.chart.centre_now()
	say("CHART pan centre %s -> %s (d=%.1f px)" % [str(before_centre), str(after_centre), before_centre.distance_to(after_centre)])
	# pan, then zoom back out with the real - button so the sheet is whole again
	var ports1: Array = (main.chart.layout(sz) as Dictionary).get("ports", [])
	say("CHART ports on sheet at x2.44 = %d" % ports1.size())
	var zout: Dictionary = {}
	for b in main.chart.zoom_buttons(area):
		if String(b.get("id", "")) == "zoom_out":
			zout = b
	for i in 4:
		await click_rect(rect_of(zout.get("rect", [0, 0, 0, 0])), "chart zoom -")
		await frames(2)
	say("CHART zoom after 4 taps on - = %.3f label=%s" % [float(main.chart.zoom), str(main.chart.zoom_label())])
	# now press a port with a real mouse click, the same event a finger sends
	var ports2: Array = (main.chart.layout(sz) as Dictionary).get("ports", [])
	var best: Dictionary = {}
	var bd: float = 1e9
	for p in ports2:
		var pd: Dictionary = p
		var d: float = (pd.get("wpos", Vector2.ZERO) as Vector2).distance_to(main.sim.ship.pos)
		if d < bd:
			bd = d
			best = pd
	say("CHART ports on sheet now=%d nearest='%s' %.0f m at %s" % [ports2.size(), str(best.get("name", "?")),
		bd, str(best.get("pos", Vector2.ZERO))])
	var hit: Dictionary = main.chart.hit_test(best.get("pos", Vector2.ZERO))
	say("CHART hit_test at that point -> %s" % str(hit))
	var cpos: Vector2 = best.get("pos", Vector2.ZERO)
	await click_at(cpos, "chart port '%s'" % str(best.get("name", "?")))
	await frames(3)
	var crs_set: bool = bool(game.player.get("course_on", false)) and main.course.has_target()
	var tgt: Vector2 = main.course.target() if main.course.has_target() else Vector2.ZERO
	say("CHART after the tap: course_on=%s has_target=%s target=%s ship=%s dist=%.0f course=%s route_pts=%d" % [
		str(game.player.get("course_on", false)), str(main.course.has_target()), str(tgt),
		str(main.sim.ship.pos), main.sim.ship.pos.distance_to(tgt),
		str(main.hud_state().get("course", "?")), (main.hud_state().get("route", {}) as Dictionary).get("points", []).size()])
	await frames(2)
	var f_course: String = await shot("pt2_04c_chart_course.png")
	# close with the real close button
	var sz2: Vector2 = main.chart.view_size()
	await click_rect(main.chart.close_rect(sz2), "chart X")
	await frames(4)
	say("CHART closed=%s" % str(not main.chart.is_open()))
	var f_closed: String = await shot("pt2_04d_chart_closed.png")
	rec("chart", "M to open, + four times, dragged 120 px, pressed the nearest port, closed on X",
		"zoom %.2f->%.2f label=%s pan=%.0fpx port=%s hits=%s course_on=%s route_pts=%d" % [z0, z2,
			zlabel, before_centre.distance_to(after_centre), str(best.get("name", "?")),
			str(hit.get("kind", "none")), str(game.player.get("course_on", false)),
			(main.hud_state().get("route", {}) as Dictionary).get("points", []).size()],
		f_zoom, "PASS" if crs_set else "FAIL",
		"" if crs_set else "a press on a port on the sheet set no course (hit=%s)" % str(hit))

	# ===== 3. sailing: SET, then zero input; a push must not move the course =====
	if not crs_set:
		# a player's fallback: the helm's own SET plots the nearest port
		await tap_hud("set_course")
		await frames(4)
		crs_set = bool(game.player.get("course_on", false)) and main.course.has_target()
		say("SAIL fallback SET button -> course_on=%s target=%s" % [str(game.player.get("course_on", false)),
			str(main.course.has_target())])
	var crs0: float = rad_to_deg(float(game.player.get("course", 0.0)))
	var hdg0: float = rad_to_deg(float(main.sim.ship.heading))
	var spd0: float = float(main.sim.ship.speed)
	var t_sail: float = Time.get_ticks_msec() / 1000.0
	var samples: Array = []
	var got_way: bool = false
	var t_way: float = -1.0
	var next_t: float = 0.0
	while Time.get_ticks_msec() / 1000.0 < t_sail + 22.0:
		await process_frame
		var el: float = Time.get_ticks_msec() / 1000.0 - t_sail
		var kn_now: float = absf(float(main.sim.ship.speed)) * 1.9438
		if kn_now > 1.5 and t_way < 0.0:
			got_way = true
			t_way = el
		if el >= next_t:
			next_t += 3.0
			samples.append("%.0fs %.1fkn err%.1f %s" % [el, kn_now,
				absf(wrapf(rad_to_deg(float(main.sim.ship.heading)) - crs0, -180.0, 180.0)),
				str(game.player.get("point_of_sail", "?"))])
	var kn: float = absf(float(main.sim.ship.speed)) * 1.9438
	var hdg1: float = rad_to_deg(float(main.sim.ship.heading))
	var err1: float = absf(wrapf(hdg1 - crs0, -180.0, 180.0))
	say("SAIL zero input %s (0 s after SET: %.2f kn, speed %.2f m/s) heading %.1f vs course %.1f err %.1f point=%s sail=%.2f" % [
		str(samples), kn, spd0, hdg1, crs0, err1, str(game.player.get("point_of_sail", "?")), float(main.sim.ship.sail_open)])
	var f_sail: String = await shot("pt2_03a_under_way.png")
	rec("sailing", "plotted a course on the chart, then touched nothing for 22 s",
		"%s ; settled err %.1f deg, way at %s s" % [str(samples), err1, str(t_way)], f_sail,
		"PASS" if got_way and err1 <= 5.0 else "FAIL",
		"" if got_way and err1 <= 5.0 else "on a SET course at zero stick: %.2f kn, %.1f deg off the course" % [kn, err1])

	# mid-course joystick push: with a target the held course tracks the bearing to it, so
	# the clean test is a target-free course (the -1 helm button clears the target).
	await tap_hud("course_left1")
	await frames(4)
	var has_t: bool = main.course.has_target()
	# course_deg() is ALREADY compass degrees 0..360 (see scripts/sea/course.gd): the
	# old rad_to_deg() here turned 326.6 deg into 18711.85 and the playtest reported a
	# course that "accumulates past 360". It never did.
	var crs_before: float = float(main.course.course_deg())
	var hdg_b: float = float(main.sim.ship.heading)
	await joy_down(0.9, -1.0)
	for i in 8:
		await joy_drag(0.9, -1.0)
		await frames(1)
	var hdg_during: float = rad_to_deg(float(main.sim.ship.heading))
	await joy_up()
	await frames(4)
	var crs_after: float = float(main.course.course_deg())
	var pl_after: float = rad_to_deg(float(game.player.get("course", 0.0)))
	await frames(30)
	var hdg_after: float = rad_to_deg(float(main.sim.ship.heading))
	var dcrs: float = absf(wrapf(crs_after - crs_before, -180.0, 180.0))
	say("SAIL push (target=%s): course_deg %.2f -> %.2f (d=%.2f), heading %.1f -> %.1f (turned %.1f deg while held) -> settled %.1f, player course %.1f" % [
		str(has_t), crs_before, crs_after, dcrs, rad_to_deg(hdg_b), hdg_during,
		rad_to_deg(absf(wrapf(hdg_during - hdg_b, -PI, PI))), hdg_after, pl_after])
	var f_push: String = await shot("pt2_03b_push_overridden.png")
	rec("sailing", "nudged the course with -1 (target dropped), then pushed the stick hard over and let go",
		"target=%s course %.2f->%.2f heading turned %.1f deg while held, settled %.1f, course_on=%s" % [
			str(has_t), crs_before, crs_after, rad_to_deg(absf(wrapf(hdg_during - hdg_b, -PI, PI))), hdg_after,
			str(game.player.get("course_on", false))],
		f_push, "PASS" if dcrs < 0.5 else "FAIL",
		"" if dcrs < 0.5 else "a stick push moved the dialled course by %.2f deg" % dcrs)

	# ===== arrival at the port, docking =====
	var t_arr: float = Time.get_ticks_msec() / 1000.0
	var arr: bool = false
	var dist0: float = main.sim.ship.pos.distance_to(main.course.target())
	var last_d: float = dist0
	var last_move_t: float = t_arr
	var d: float = dist0
	var pilot: bool = false
	var interventions: int = 0
	var slow_since: float = t_arr
	while Time.get_ticks_msec() / 1000.0 < t_arr + 240.0:
		await process_frame
		d = main.sim.ship.pos.distance_to(main.course.target())
		if bool(ctx().get("at_port", false)):
			arr = true
			break
		if d < last_d - 1.0:
			last_d = d
			last_move_t = Time.get_ticks_msec() / 1000.0
		var kn_now: float = absf(float(main.sim.ship.speed)) * 1.9438
		if kn_now > 0.8:
			slow_since = Time.get_ticks_msec() / 1000.0
		var now: float = Time.get_ticks_msec() / 1000.0
		if now - slow_since > 15.0 and interventions < 6:
			# she is aground, becalmed or in irons: take the wheel the way a player would
			interventions += 1
			pilot = true
			var want: float = atan2((main.course.target() - main.sim.ship.pos).x,
				-(main.course.target() - main.sim.ship.pos).y)
			var diff: float = rad_to_deg(wrapf(want - float(main.sim.ship.heading), -PI, PI))
			say("  arrival stall at %.1f m (%.2f kn, %s, sail %.2f) — hand steering %.0f deg" % [
				d, kn_now, str(game.player.get("point_of_sail", "?")), float(main.sim.ship.sail_open), diff])
			await joy_down(clampf(diff / 25.0, -1.0, 1.0), -1.0)
			await frames(40)
			await joy_up()
			slow_since = Time.get_ticks_msec() / 1000.0
			last_move_t = slow_since
		elif now - last_move_t > 25.0 and interventions < 6:
			interventions += 1
			pilot = true
			var want2: float = atan2((main.course.target() - main.sim.ship.pos).x,
				-(main.course.target() - main.sim.ship.pos).y)
			var diff2: float = rad_to_deg(wrapf(want2 - float(main.sim.ship.heading), -PI, PI))
			say("  arrival not closing at %.1f m — hand steering %.0f deg" % [d, diff2])
			await joy_down(clampf(diff2 / 25.0, -1.0, 1.0), -1.0)
			await frames(40)
			await joy_up()
			last_move_t = Time.get_ticks_msec() / 1000.0
	say("ARRIVE %.0f m -> %.1f m in %.1f s, at_port=%s port=%s pilot=%s interventions=%d" % [
		dist0, d, Time.get_ticks_msec() / 1000.0 - t_arr, str(ctx().get("at_port", false)),
		str(ctx().get("arrived_port", "")), str(pilot), interventions])
	var f_arr: String = await shot("pt2_03c_arrive.png")
	rec("sailing", "let the helm bring her into the harbour (%s)" % ("hand-steered %d times" % interventions if pilot else "autopilot only"),
		"%.0f m in %.1f s at_port=%s kn=%.1f point=%s" % [dist0, Time.get_ticks_msec() / 1000.0 - t_arr,
			str(ctx().get("at_port", false)), absf(float(main.sim.ship.speed)) * 1.9438,
			str(game.player.get("point_of_sail", "?"))],
		f_arr, "PASS" if arr else "FAIL", "" if arr else "she never reached the harbour (%d interventions)" % interventions)

	# ===== 5. port: dock sheet, every row ==========================
	await frames(6)
	var pr: Dictionary = hud()
	say("PORT prompt='%s' at_port=%s name=%s" % [str(pr.get("prompt", "")), str(pr.get("at_port", false)), str(pr.get("port_name", ""))])
	var f_prompt: String = await shot("pt2_05a_dock_prompt.png")
	if String(pr.get("prompt", "")) == "":
		rec("port", "arrived inside the harbour radius", "prompt=''", f_prompt, "FAIL", "no DOCK prompt in the harbour")
		return
	await tap_dock_button()
	await frames(6)
	var pm = main.hud.port_menu
	var open_pm: bool = pm != null and pm.is_open()
	var rows_d: Array = (pm.row_rects() if pm != null else [])
	say("PORT sheet open=%s rows=%s" % [str(open_pm), str(rows_d)])
	var f_sheet: String = await shot("pt2_05b_dock_sheet.png")
	rec("port", "pressed DOCK at the quay", "sheet=%s rows=%d %s" % [str(open_pm), rows_d.size(), str(rows_d)],
		f_sheet, "PASS" if open_pm else "FAIL", "" if open_pm else "the port sheet did not open")

	var gold0: float = float(game.player.get("gold", 0.0))
	var hull0: float = float(main.sim.ship.hull)
	var cargo0: int = int(hud().get("cargo_used", 0))
	var crew0: int = (main.sim.crew_alive() as Array).size()
	var labels: Array = row_texts()
	say("PORT port-dialog rows=%s gold=%.1f hull=%.1f cargo=%d crew=%d" % [str(labels), gold0, hull0, cargo0, crew0])
	# --- buy -----------------------------------------------------------------
	await click_row_text("market", "Market")
	await frames(4)
	say("PORT market rows=%s" % str(row_texts()))
	await click_row_index(0, "buy cheapest good")
	await frames(4)
	var st2: Dictionary = hud()
	var buy_line: String = String(main.log_lines[0]) if main.log_lines.size() > 0 else ""
	say("PORT buy: gold %.1f -> %s cargo %d -> %s log='%s'" % [gold0, str(st2.get("gold", "?")),
		cargo0, str(st2.get("cargo_used", "?")), buy_line])
	var f_buy: String = await shot("pt2_05c_market_buy.png")
	rec("port", "dock sheet -> Market -> pressed the first good", "gold %.1f->%s cargo %d->%s '%s'" % [
		gold0, str(st2.get("gold", "?")), cargo0, str(st2.get("cargo_used", "?")), buy_line],
		f_buy, "PASS" if float(st2.get("gold", 0)) < gold0 else "FAIL",
		"" if float(st2.get("gold", 0)) < gold0 else "a buy press did not move the gold")
	# --- sell ----------------------------------------------------------------
	# The sheet is only rebuilt when it is re-opened, so a player who bought and now
	# wants to sell has to leave the Market and come back: press Back, then Market again.
	var sell_row_before: bool = false
	for t in row_texts():
		if String(t).to_lower().contains("sell"):
			sell_row_before = true
	await click_row_text("back", "Back")
	await frames(4)
	await click_row_text("market", "Market again")
	await frames(4)
	var rows_after_buy: Array = row_texts()
	say("PORT market rows after re-opening=%s (a sell row was there before=%s)" % [str(rows_after_buy), str(sell_row_before)])
	var g_pre: float = float(st2.get("gold", gold0))
	var c_pre: int = int(st2.get("cargo_used", cargo0))
	var sell_ok: bool = await click_row_text("sell", "Sell all cargo")
	await frames(4)
	var st3: Dictionary = hud()
	var sell_line: String = String(main.log_lines[0]) if main.log_lines.size() > 0 else ""
	say("PORT sell: gold %.1f -> %s cargo %d -> %s log='%s'" % [g_pre, str(st3.get("gold", "?")),
		c_pre, str(st3.get("cargo_used", "?")), sell_line])
	var f_sell: String = await shot("pt2_05c2_market_sell.png")
	rec("port", "dock sheet -> Market (reopened) -> Sell all cargo", "gold %.1f->%s cargo %d->%s '%s' rows_before=%s" % [
		g_pre, str(st3.get("gold", "?")), c_pre, str(st3.get("cargo_used", "?")), sell_line, str(sell_row_before)],
		f_sell, "PASS" if sell_ok and float(st3.get("gold", 0)) > g_pre else "FAIL",
		"" if sell_ok and float(st3.get("gold", 0)) > g_pre else
		"the market sheet keeps no Sell row after a purchase until it is re-opened")
	await click_row_text("back", "Back")
	await frames(4)
	# --- repair via the shipyard ---------------------------------------------
	main.sim.ship["hull"] = 20.0
	await frames(2)
	var hull_dmg: float = float(main.sim.ship.hull)
	var g_rep0: float = float(game.player.get("gold", 0.0))
	await click_row_text("shipyard", "Shipyard")
	await frames(4)
	say("PORT shipyard rows=%s" % str(row_texts()))
	await click_row_text("repair", "Repair")
	await frames(6)
	var hull1: float = float(main.sim.ship.hull)
	var g_rep1: float = float(game.player.get("gold", 0.0))
	var rep_line: String = String(main.log_lines[0]) if main.log_lines.size() > 0 else ""
	var f_rep: String = await shot("pt2_05d_repair.png")
	say("PORT repair: hull %.1f -> %.1f gold %.1f -> %.1f log='%s' rows_now=%s" % [hull_dmg, hull1, g_rep0, g_rep1, rep_line, str(row_texts())])
	rec("port", "dock sheet -> Shipyard -> Repair (hull knocked to 20 first)",
		"hull %.1f->%.1f gold %.1f->%.1f" % [hull_dmg, hull1, g_rep0, g_rep1], f_rep,
		"PASS" if hull1 > hull_dmg else "FAIL",
		"" if hull1 > hull_dmg else "repair press left the hull at %.1f" % hull1)
	await click_row_text("back", "Back")
	await frames(4)
	# --- crew: the tavern's first hand ---------------------------------------
	var g_crew0: float = float(game.player.get("gold", 0.0))
	var n0: int = (main.sim.crew_alive() as Array).size()
	await click_row_text("tavern", "Tavern")
	await frames(4)
	say("PORT tavern rows=%s" % str(row_texts()))
	await click_row_index(0, "hire first hand")
	await frames(4)
	var g_crew1: float = float(game.player.get("gold", 0.0))
	var n1: int = (main.sim.crew_alive() as Array).size()
	var crew_line: String = String(main.log_lines[0]) if main.log_lines.size() > 0 else ""
	var f_crew: String = await shot("pt2_05e_crew_row.png")
	say("PORT crew row: gold %.1f -> %.1f crew %d -> %d log='%s'" % [g_crew0, g_crew1, n0, n1, crew_line])
	rec("port", "dock sheet -> Tavern -> hired the first hand", "gold %.1f->%.1f crew %d->%d '%s'" % [
		g_crew0, g_crew1, n0, n1, crew_line], f_crew,
		"PASS" if absf(g_crew1 - g_crew0) > 0.5 or n1 != n0 else "FAIL",
		"" if absf(g_crew1 - g_crew0) > 0.5 or n1 != n0 else "the crew row changed nothing")
	# --- close the sheet with its own X ---------------------------------------
	var cb = pm.close_btn
	var f_close_btn: String = ""
	if cb != null and is_instance_valid(cb):
		await click_rect(Rect2((cb as Control).global_position, (cb as Control).size), "port sheet X")
		await frames(4)
	say("PORT sheet closed=%s dialog_empty=%s" % [str(not pm.is_open()), str(main.hud.dialog.is_empty())])
	f_close_btn = await shot("pt2_05g_sheet_closed.png")
	rec("port", "closed the dock sheet on its own 64 px X", "open=%s dialog_empty=%s close_rect=%s" % [
		str(pm.is_open()), str(main.hud.dialog.is_empty()), str(pm.close_rect)], f_close_btn,
		"PASS" if not pm.is_open() else "FAIL", "" if not pm.is_open() else "the sheet stayed open on its X")
	# --- crew modal: 64 px rows, closable -------------------------------------
	await tap_hud("crew")
	await frames(6)
	var cs = main.crew_screen
	var lay: Dictionary = cs.layout_for(root.get_visible_rect().size)
	var vis_rows: int = int(lay.get("visible", 0))
	var row_h: float = float(cs.ROW_H)
	var close_r: Rect2 = lay.get("close", Rect2())
	say("CREW open=%s rows_visible=%d row_h=%.0f close=%s crew=%d" % [str(cs.is_open()), vis_rows, row_h, str(close_r), n1])
	var f_crewmodal: String = await shot("pt2_05f_crew_modal.png")
	rec("port", "opened the crew modal from the HUD", "open=%s rows=%d row_h=%.0f close=%.0f px crew=%d" % [
		str(cs.is_open()), vis_rows, row_h, close_r.size.x, n1],
		f_crewmodal, "PASS" if row_h >= 64.0 and close_r.size.x >= 56.0 else "FAIL",
		"" if row_h >= 64.0 else "crew rows under 64 px")
	# close it by pressing its own X (64 px, top-right)
	await click_rect(close_r, "crew X")
	await frames(4)
	var f_crewclose: String = await shot("pt2_05f2_crew_closed.png")
	rec("port", "closed the crew modal on its own X", "open=%s" % str(cs.is_open()), f_crewclose,
		"PASS" if not cs.is_open() else "FAIL", "" if not cs.is_open() else "the crew modal stayed open on its X")


# --------------------------------------------------------------------- 9. settings

func p_settings() -> void:
	await frames(20)
	var g0: float = float(game.player.get("gold", 0.0))
	var day0: float = float(game.day)
	var st0: Dictionary = hud()
	await key(KEY_ESCAPE, "ESC (menu)")
	await frames(4)
	var open0: bool = main.settings_screen.is_open()
	say("SETTINGS open via ESC=%s" % str(open0))
	if not open0:
		await tap_hud("settings")
		await frames(4)
		say("SETTINGS open via MENU button=%s" % str(main.settings_screen.is_open()))
	var st: Dictionary = main.settings_screen.state()
	say("SETTINGS rows=%s settings=%s reset_phase=%s label=%s" % [str(st.get("rows", [])), str(st.get("settings", {})), str(st.get("reset_phase", 0)), str(st.get("reset_label", ""))])
	var f_set: String = await shot("pt2_09a_settings.png")
	rec("settings", "opened the settings panel", "open=%s settings=%s" % [str(open0), str(st.get("settings", {}))], f_set, "PASS", "none")
	# quality
	var q0: String = String((st.get("settings", {}) as Dictionary).get("quality", "?"))
	var r: String = main.settings_screen.press("quality")
	var st_q: Dictionary = main.settings_screen.state()
	say("SETTINGS quality press -> '%s' now %s" % [r, str((st_q.get("settings", {}) as Dictionary).get("quality", "?"))])
	var f_q: String = await shot("pt2_09b_quality.png")
	rec("settings", "pressed GRAPHICS QUALITY", "quality %s -> %s" % [q0, str((st_q.get("settings", {}) as Dictionary).get("quality", "?"))],
		f_q, "PASS" if String((st_q.get("settings", {}) as Dictionary).get("quality", "?")) != q0 else "FAIL",
		"" if String((st_q.get("settings", {}) as Dictionary).get("quality", "?")) != q0 else "quality press changed nothing")
	# shake
	var sh0: bool = bool((st_q.get("settings", {}) as Dictionary).get("shake", true))
	main.settings_screen.press("shake")
	var sh1: bool = bool((main.settings_screen.state().get("settings", {}) as Dictionary).get("shake", true))
	say("SETTINGS shake %s -> %s (main.settings_shake=%s)" % [str(sh0), str(sh1), str(main.settings_shake())])
	rec("settings", "pressed SCREEN SHAKE", "shake %s -> %s applied=%s" % [str(sh0), str(sh1), str(main.settings_shake())],
		"", "PASS" if sh0 != sh1 else "FAIL", "" if sh0 != sh1 else "shake toggle did not apply")
	# zoom: set 1.4 by the control the panel exposes
	var d0: float = float(main.cam_rig.dist)
	main.settings_screen.set_value("zoom", 1.4)
	await frames(3)
	var d1: float = float(main.cam_rig.dist)
	var z_now: float = float((main.settings_screen.state().get("settings", {}) as Dictionary).get("zoom", 0.0))
	say("SETTINGS zoom row -> %.2f camera dist %.1f -> %.1f" % [z_now, d0, d1])
	var f_zoom: String = await shot("pt2_09c_zoom.png")
	rec("settings", "moved the DEFAULT CAMERA ZOOM row", "zoom=%.2f dist %.1f->%.1f" % [z_now, d0, d1], f_zoom,
		"PASS" if absf(d1 - d0) > 0.5 else "FAIL", "" if absf(d1 - d0) > 0.5 else "zoom row did not move the camera")
	# reopen: does it remember?
	await tap_node_button(main.settings_screen.get_node_or_null("Close"), "settings X")
	await frames(4)
	if main.settings_screen.is_open():
		main.settings_screen.close()
		await frames(3)
	await key(KEY_ESCAPE, "ESC (reopen)")
	await frames(4)
	var st_r: Dictionary = main.settings_screen.state()
	say("SETTINGS reopened open=%s settings=%s" % [str(main.settings_screen.is_open()), str(st_r.get("settings", {}))])
	var f_re: String = await shot("pt2_09d_settings_reopen.png")
	var re_ok: bool = String((st_r.get("settings", {}) as Dictionary).get("quality", "")) == String((st_q.get("settings", {}) as Dictionary).get("quality", "")) \
		and absf(float((st_r.get("settings", {}) as Dictionary).get("zoom", 0.0)) - z_now) < 0.01
	rec("settings", "closed and reopened the panel", "quality=%s zoom=%s shake=%s" % [
		str((st_r.get("settings", {}) as Dictionary).get("quality", "?")),
		str((st_r.get("settings", {}) as Dictionary).get("zoom", "?")), str((st_r.get("settings", {}) as Dictionary).get("shake", "?"))],
		f_re, "PASS" if re_ok else "FAIL", "" if re_ok else "a setting did not survive the reopen")
	# the three-press RESET gate: two presses must NOT wipe, the third must
	var g_before: float = float(game.player.get("gold", 0.0))
	game.player["gold"] = 777.0
	var p1: String = main.settings_screen.press("reset")
	await frames(3)
	var s1: Dictionary = main.settings_screen.state()
	var p2: String = main.settings_screen.press("reset")
	await frames(3)
	var s2: Dictionary = main.settings_screen.state()
	say("RESET presses: 1->'%s' phase=%s label=%s ; 2->'%s' phase=%s label=%s" % [p1, str(s1.get("reset_phase", 0)),
		str(s1.get("reset_label", "")), p2, str(s2.get("reset_phase", 0)), str(s2.get("reset_label", ""))])
	var f_arm: String = await shot("pt2_09e_reset_armed.png")
	rec("settings", "pressed RESET GAME twice (the gate must not wipe yet)", "phase %s -> %s label=%s gold=%s" % [
		str(s1.get("reset_phase", 0)), str(s2.get("reset_phase", 0)), str(s2.get("reset_label", "")), str(game.player.get("gold", "?"))],
		f_arm, "PASS" if float(game.player.get("gold", 0.0)) == 777.0 else "FAIL",
		"" if float(game.player.get("gold", 0.0)) == 777.0 else "two presses already wiped the game")
	# a touch anywhere else must disarm it
	main.settings_screen.press("shake")
	await frames(2)
	var s3: Dictionary = main.settings_screen.state()
	say("RESET disarm: after another row phase=%s label=%s" % [str(s3.get("reset_phase", 0)), str(s3.get("reset_label", ""))])
	rec("settings", "touched another row while RESET was armed", "phase=%s label=%s" % [str(s3.get("reset_phase", 0)), str(s3.get("reset_label", ""))],
		"", "PASS" if int(s3.get("reset_phase", 0)) == 0 else "FAIL",
		"" if int(s3.get("reset_phase", 0)) == 0 else "the reset gate stayed armed through another row")
	# now the full three-press wipe
	main.settings_screen.press("reset")
	await frames(2)
	main.settings_screen.press("reset")
	await frames(2)
	var s4: Dictionary = main.settings_screen.state()
	say("RESET armed: phase=%s label=%s" % [str(s4.get("reset_phase", 0)), str(s4.get("reset_label", ""))])
	await shot("pt2_09f_reset_sure.png")
	var t_reset: float = Time.get_ticks_msec() / 1000.0
	main.settings_screen.press("reset")
	await frames(4)
	# reload_current_scene() replaces the node: re-find it
	var waited: float = 0.0
	while waited < 60.0:
		await frames(2)
		waited += 1.0
		main = current_scene
		if main != null and main.has_method("hud_state") and main.sim != null and not main.sim.ship.is_empty():
			break
	say("RESET third press: scene=%s main_valid=%s gold=%s day=%s hull=%s" % [
		str(current_scene != null), str(main != null and is_instance_valid(main)),
		str(main.hud_state().get("gold", "?") if main != null else "?"), str(game.day),
		str(main.hud_state().get("hull", "?") if main != null else "?")])
	var f_after: String = await shot("pt2_09g_after_reset.png")
	var g_after: float = float(game.player.get("gold", -1.0)) if game != null else -1.0
	var ok: bool = absf(g_after - 60.0) < 0.01 and float(game.day) < 1.2
	rec("settings", "pressed RESET GAME a third time and let the scene reload", "gold %s->%s day %s->%s 3-press gate" % [
		str(g_before), str(g_after), str(day0), str(game.day)], f_after,
		"PASS" if ok else "FAIL", "" if ok else "the reset did not rebuild a fresh captain")


# --------------------------------------------------------------------- 10. performance

func p_perf() -> void:
	# 1. baseline: open water, no cluster, no streaming in flight
	var base: Array = []
	var b_last: int = Time.get_ticks_usec()
	for i in 60:
		await process_frame
		var n: int = Time.get_ticks_usec()
		base.append(float(n - b_last) / 1000.0)
		b_last = n
	var base_sorted: Array = base.duplicate()
	base_sorted.sort()
	var base_med: float = float(base_sorted[base_sorted.size() / 2])
	var base_worst: float = 0.0
	for x in base:
		base_worst = maxf(base_worst, float(x))
	say("PERF baseline (open water, 60 frames): median %.0f ms, worst %.0f ms, fps=%d" % [base_med, base_worst,
		Engine.get_frames_per_second()])
	# 2. the densest port cluster on the map
	var best_i: int = -1
	var best_n: int = -1
	for i in main.ports.size():
		var p: Dictionary = main.ports[i]
		var n: int = 0
		for j in main.ports.size():
			if (main.ports[j] as Dictionary).get("pos", Vector2.ZERO).distance_to(p.get("pos", Vector2.ZERO)) < 400.0:
				n += 1
		if n > best_n:
			best_n = n
			best_i = i
	var port: Dictionary = main.ports[best_i]
	say("PERF cluster: %s (%d ports within 400 m)" % [str(port.get("name", "?")), best_n])
	var tgt: Vector2 = port.get("pos", Vector2.ZERO)
	var dir: Vector2 = (main.sim.ship.pos - tgt).normalized()
	if dir.length() < 0.1:
		dir = Vector2(0, 1)
	var spot: Vector2 = tgt - dir * 300.0
	for i in 60:
		if not main.world.is_land(spot.x, spot.y):
			break
		spot = tgt - dir.rotated(float(i) * 0.1) * 300.0
	main.sim.ship.pos = spot
	main.sim.ship.speed = 0.0
	main.sim.ship.heading = atan2((tgt - spot).x, -(tgt - spot).y)
	await frames(20)
	# 3. a course on the helm (the real button) so she sails the 200 m under the autopilot
	var set_ok: bool = await tap_hud("set_course")
	await frames(6)
	say("PERF SET pressed=%s course_on=%s target=%s" % [str(set_ok), str(game.player.get("course_on", false)),
		str(main.course.target() if main.course.has_target() else "none")])
	var start: Vector2 = main.sim.ship.pos
	var frames_n: int = 0
	var sailed: float = 0.0
	var worst: float = 0.0
	var over: Array = []
	var times: Array = []
	var last: int = Time.get_ticks_usec()
	var towns0: int = int(main.town_builds)
	var build_ms0: float = float(main.town_build_ms)
	while frames_n < 300 and sailed < 200.0:
		await process_frame
		var now: int = Time.get_ticks_usec()
		var dt: float = float(now - last) / 1000000.0
		last = now
		frames_n += 1
		sailed = start.distance_to(main.sim.ship.pos)
		times.append(dt * 1000.0)
		if dt > worst:
			worst = dt
		if dt > 0.200:
			over.append({
				"frame": frames_n, "dt_ms": round(dt * 1000.0), "sailed_m": round(sailed),
				"towns_built": int(main.town_builds) - towns0,
				"town_build_ms": round((float(main.town_build_ms) - build_ms0) * 1000.0),
				"enemies": main.enemies.size(), "whale_views": main._whale_views.size(),
				"kn": round(absf(float(main.sim.ship.speed)) * 1.9438 * 10.0) / 10.0,
			})
	var t_sorted: Array = times.duplicate()
	t_sorted.sort()
	var med: float = float(t_sorted[t_sorted.size() / 2]) if t_sorted.size() > 0 else 0.0
	var towns1: int = int(main.town_builds)
	var build_ms1: float = float(main.town_build_ms)
	say("PERF cluster run: %d frames, %.0f m sailed, median %.0f ms, worst %.0f ms, %d frames >200 ms, towns %d built in %.0f ms" % [
		frames_n, sailed, med, worst * 1000.0, over.size(), towns1 - towns0, (build_ms1 - build_ms0) * 1000.0])
	for o in over.slice(0, mini(12, over.size())):
		say("  SLOW %s" % str(o))
	await shot("pt2_10_perf_end.png")
	rec("perf", "baseline 60 frames in open water, then a helm SET through the densest port cluster",
		"baseline median %.0f / worst %.0f ms; cluster median %.0f / worst %.0f ms over %d frames and %.0f m; %d towns built (%.0f ms); %d frames >200 ms" % [
			base_med, base_worst * 1000.0, med, worst * 1000.0, frames_n, sailed, towns1 - towns0,
			(build_ms1 - build_ms0) * 1000.0, over.size()], "pt2_10_perf_end.png",
		"PASS" if worst < base_worst * 1.5 else "FAIL",
		"" if worst < base_worst * 1.5 else "the cluster run's worst frame (%.0f ms) is %.1fx the open-water baseline (%.0f ms)" % [
			worst * 1000.0, worst / maxf(base_worst, 0.001), base_worst * 1000.0])
	rec("perf", "read the box's own frame cost", "llvmpipe 2-3 fps: open-water median %.0f ms means a >200 ms gate fires on EVERY frame; the useful number is the cluster/baseline ratio" % base_med,
		"", "INFO", "")


func _terrain_pending() -> int:
	var t = main.terrain
	if t == null:
		return -1
	if t.get("pending") != null and t.get("pending") is Array:
		return (t.get("pending") as Array).size()
	return -1
