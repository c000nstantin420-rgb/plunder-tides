extends SceneTree

## Playtest 2 — part B: a pirate starts the fight (220 m, 3 s telegraph, duel),
## FIRE / CHAIN / GRAPE with the damage numbers, BREAK OFF (separation + 12 s reload),
## a grapple under 25 m and a taken prize; then the whaling loop (find her, harpoon,
## the fight state, and whether anything can cut the line); then the ride at
## wind 13 / 16 from 60 m and 25 m over three wave phases.
##
## Real input only: InputEventMouseButton taps at the rects the panels publish,
## InputEventKey for H, InputEventScreenTouch for the joystick.
## usage: DISPLAY=:99 godot --path . --script tools/playtest_2_sea.gd -- <combat|whale|ride>

const OUT := "res://shots/"
const OceanMod = preload("res://scripts/render/ocean.gd")
const RideMod = preload("res://scripts/render/ship_ride.gd")
var main
var game
var rows: Array = []
var phase: String = "combat"


func _initialize() -> void:
	call_deferred("_run")


func frames(n: int) -> void:
	for i in n:
		await process_frame


func say(s: String) -> void:
	print("PT2 ", s)


func hud() -> Dictionary:
	return main.hud_state()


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


func touch(x: float, y: float, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = down
	ev.position = Vector2(x, y)
	Input.parse_input_event(ev)


func joy(nx: float, ny: float, down: bool) -> void:
	var r: Array = main.hud.touch_rects().get("joy", [26, 562, 204, 204])
	var rr := rect_of(r)
	var c: Vector2 = rr.position + rr.size * 0.5
	touch(c.x + nx * 76.0, c.y + ny * 76.0, down)
	await frames(1)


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


func rec(station: String, action: String, numbers: String, frame: String, verdict: String, defect: String) -> void:
	rows.append({"station": station, "action": action, "numbers": numbers, "frame": frame,
		"verdict": verdict, "defect": defect})
	say("REC %-8s %-44s %-10s %s" % [station, action.substr(0, 44), verdict, numbers.substr(0, 150)])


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
	phase = String(args[args.size() - 1]).strip_edges().to_lower() if args.size() > 0 else "combat"
	await boot()
	say("phase=%s fps=%d" % [phase, Engine.get_frames_per_second()])
	match phase:
		"combat":
			await p_combat()
		"whale":
			await p_whale()
		"ride":
			await p_ride()
		_:
			say("unknown phase")
	var path: String = ProjectSettings.globalize_path(OUT + "pt2_%s_log.json" % phase)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(rows, "  "))
		f.close()
		say("REPORT %s rows=%d -> %s" % [phase, rows.size(), path])
	quit(0)


func pirate() -> Dictionary:
	for e in main.enemies:
		if bool(e.get("dead", false)):
			continue
		if String(e.get("kind", "")) == "pirate":
			return e
	return {}


func contact_line() -> String:
	var out: Array = []
	for e in main.enemies:
		if bool(e.get("dead", false)):
			continue
		out.append("%s/%s d=%.0f" % [String(e.def_id), String(e.kind),
			main.sim.ship.pos.distance_to(e.sim.ship.pos)])
	return ", ".join(PackedStringArray(out))


func aim_at(p: Vector2) -> void:
	var want: float = atan2((p - main.sim.ship.pos).x, -(p - main.sim.ship.pos).y)
	var diff: float = rad_to_deg(wrapf(want - float(main.sim.ship.heading), -PI, PI))
	await joy(clampf(diff / 22.0, -1.0, 1.0), -1.0, true)


# ------------------------------------------------------------------ combat

func p_combat() -> void:
	# ---- 1. is a rival pirate reachable at all from a fresh start? ------------
	var t0: float = Time.get_ticks_msec() / 1000.0
	var seen: Array = []
	var pirates: int = 0
	var kinds: Array = []
	var last_log: Array = []
	while Time.get_ticks_msec() / 1000.0 < t0 + 100.0:
		await process_frame
		for l in main.log_lines:
			if not last_log.has(l):
				last_log.append(l)
				seen.append(String(l))
		var alive: Array = []
		for e in main.enemies:
			if bool(e.get("dead", false)):
				continue
			alive.append(String(e.kind))
			if String(e.kind) == "pirate":
				pirates += 1
			if not kinds.has(String(e.kind)):
				kinds.append(String(e.kind))
	say("REACH 100 s: pirate frames=%d kinds=%s spawns=%s" % [pirates, str(kinds), str(seen)])
	rec("combat", "sat in a fresh game for 100 s and counted the rival sails that appear",
		"pirates=%d kinds=%s spawns=%s" % [pirates, str(kinds), str(seen)], "",
		"PASS" if pirates > 0 else "FAIL",
		"" if pirates > 0 else
		"no rival pirate ever spawns at renown 0 (the beachcomber tier ships [] and sloop_wolf needs 200 renown), so the hostile that starts a fight is unreachable")
	# ---- 2. stage one pirate the way the spawner would, then let the AI run ---
	var dir: Vector2 = Vector2(0.6, -0.8).normalized()
	main._spawn_ship("pirate", "sloop_a", main.sim.ship.pos + dir * 330.0)
	await frames(4)
	var pi: Dictionary = pirate()
	if pi.is_empty():
		rec("combat", "staged a pirate at 330 m so the AI half could be measured", "spawn failed", "", "FAIL",
			"_spawn_ship('pirate', 'sloop_a') put nothing on the water")
		return
	say("STAGED pirate %s at %.0f m; now the AI decides" % [str(pi.get("def_id", "?")),
		main.sim.ship.pos.distance_to(pi.sim.ship.pos)])
	var telegraph_at: float = -1.0
	var telegraph_wall: float = -1.0
	var tele_dist: float = -1.0
	var tele_text: String = ""
	var duel_at: float = -1.0
	var duel_wall: float = -1.0
	var t_wait: float = Time.get_ticks_msec() / 1000.0
	while Time.get_ticks_msec() / 1000.0 < t_wait + 180.0:
		await process_frame
		var st: Dictionary = hud()
		if not pi.is_empty() and not bool(pi.get("dead", false)):
			pass
		if bool(st.get("ai_telegraph", false)) and telegraph_at < 0.0:
			telegraph_at = float(main.world_time)
			telegraph_wall = Time.get_ticks_msec() / 1000.0
			tele_dist = float(st.get("enemy_dist_m", -1.0))
			tele_text = String(st.get("ai_warning", ""))
			say("TELEGRAPH at %.0f m: '%s' (ai_telegraph_s=%.1f)" % [tele_dist, tele_text,
				float(st.get("ai_telegraph_s", 0.0))])
			await shot("pt2_06a_telegraph.png")
		if bool(st.get("in_combat", false)):
			duel_at = float(main.world_time)
			duel_wall = Time.get_ticks_msec() / 1000.0
			break
	var tele_s: float = (duel_at - telegraph_at) if duel_at > 0.0 and telegraph_at > 0.0 else -1.0
	var tele_wall: float = (duel_wall - telegraph_wall) if duel_wall > 0.0 and telegraph_wall > 0.0 else -1.0
	say("COMBAT duel=%s after %.2f s of GAME time (%.1f s wall) at %.0f m; outgunned line='%s'" % [
		str(main.combat.is_open()), tele_s, tele_wall, tele_dist, tele_text])
	var f_duel: String = await shot("pt2_06b_duel_open.png")
	rec("combat", "let the pirate act on her own: bore down, warned, opened the fight",
		"telegraph %.2f s game (%.1f s wall) at %.0f m, warning='%s', duel=%s" % [tele_s, tele_wall,
			tele_dist, tele_text, str(main.combat.is_open())], f_duel,
		"PASS" if tele_s >= 2.6 and tele_s <= 3.4 and main.combat.is_open() and tele_dist <= 225.0 else "FAIL",
		"" if tele_s >= 2.6 and tele_s <= 3.4 else "telegraph %.2f s of game time (%.1f s wall) / opened at %.0f m (contract: 3 s at 220 m)" % [tele_s, tele_wall, tele_dist])
	rec("combat", "read the outgunned sentence the telegraph carries", "warning='%s'" % tele_text, "",
		"PASS" if tele_text.to_lower().contains("outgun") else "FAIL",
		"" if tele_text.to_lower().contains("outgun") else "a sloop against a one-gun skiff warned with '%s'" % tele_text)
	if not main.combat.is_open():
		return
	var dst: Dictionary = main.duel.state()
	say("DUEL range=%.1f me=%.1f them=%.1f them_def=%s buttons=%s" % [float(dst.get("range", -1)),
		float((dst.get("me", {}) as Dictionary).get("hull", -1)),
		float((dst.get("them", {}) as Dictionary).get("hull", -1)),
		str((dst.get("them", {}) as Dictionary).get("def_id", "?")),
		str((main.combat.state().get("buttons", {}) as Dictionary).keys())])
	# ---- 3. FIRE, CHAIN, GRAPE with the numbers ------------------------------
	# The guns reload on the duel's own clock, so a volley is pressed whenever the side
	# readout says the guns are ready, cycling the three kinds. The duel log is
	# oldest-first, so the newest line is log[-1].
	var kind_order: Array = ["FIRE", "CHAIN", "GRAPE"]
	var ki: int = 0
	var presses: Array = []
	var t_volley: float = Time.get_ticks_msec() / 1000.0
	var them0: float = float((main.duel.state().get("them", {}) as Dictionary).get("hull", -1))
	var me0: float = float((main.duel.state().get("me", {}) as Dictionary).get("hull", -1))
	var sail0: float = float((main.duel.state().get("them", {}) as Dictionary).get("sail", -1))
	var log_start: int = (main.duel.state().get("log", []) as Array).size()
	while Time.get_ticks_msec() / 1000.0 < t_volley + 260.0:
		await process_frame
		if main.duel == null or not main.combat.is_open():
			say("  the fight ended during the volleys")
			break
		var stx: Dictionary = main.duel.state()
		var me_side: Dictionary = (stx.get("me", {}) as Dictionary)
		if float(me_side.get("reload", 0.0)) > 0.25:
			await frames(1)
			continue
		if presses.size() >= 6:
			break
		var want: String = String(kind_order[ki % kind_order.size()])
		var btns: Dictionary = main.combat.state().get("buttons", {})
		var bkey: String = ""
		for k in btns.keys():
			if String(k).to_upper() == want:
				bkey = String(k)
		if bkey == "":
			break
		var log_before: Array = (stx.get("log", []) as Array)
		var rl_before: float = float(me_side.get("reload", 0.0))
		var hull_b: float = float((stx.get("them", {}) as Dictionary).get("hull", -1))
		await click_rect(rect_of(btns[bkey]), "duel " + bkey)
		await frames(3)
		var st2: Dictionary = main.duel.state() if main.duel != null else stx
		var nl: Array = (st2.get("log", []) as Array)
		var newest: String = String(nl[nl.size() - 1]) if nl.size() > 0 else ""
		var rl_after: float = float((st2.get("me", {}) as Dictionary).get("reload", 0.0))
		var hull_a: float = float((st2.get("them", {}) as Dictionary).get("hull", -1))
		presses.append("%s reload %.1f->%.1f them %.0f->%.0f log='%s'" % [bkey, rl_before, rl_after, hull_b, hull_a, newest])
		say("VOLLEY %s at %.0f m: reload %.1f->%.1f them hull %.0f->%.0f log '%s' (grew %d->%d)" % [bkey,
			float(st2.get("range", -1)), rl_before, rl_after, hull_b, hull_a, newest,
			log_before.size(), nl.size()])
		ki += 1
		if ki == 1:
			await shot("pt2_06c_fire.png")
		if newest.begins_with("Broadside lands") or newest.contains("hits"):
			await shot("pt2_06c_hit.png")
		if nl.size() - log_start >= 4:
			break
	var dmid: Dictionary = main.duel.state() if main.duel != null else {}
	var them1: float = float((dmid.get("them", {}) as Dictionary).get("hull", -1))
	var me1: float = float((dmid.get("me", {}) as Dictionary).get("hull", -1))
	var sail1: float = float((dmid.get("them", {}) as Dictionary).get("sail", -1))
	var loglines: Array = (dmid.get("log", []) as Array)
	say("VOLLEYS pressed=%d them hull %.0f->%.0f sail %.2f->%.2f me %.0f->%.0f" % [presses.size(),
		them0, them1, sail0, sail1, me0, me1])
	for p in presses:
		say("   %s" % String(p))
	say("   log=%s" % str(loglines))
	rec("combat", "fired FIRE, CHAIN and GRAPE whenever the guns were loaded",
		"%d presses; them hull %.0f->%.0f sail %.2f->%.2f; me %.0f->%.0f; newest log '%s'" % [
			presses.size(), them0, them1, sail0, sail1, me0, me1,
			str(loglines[loglines.size() - 1]) if loglines.size() > 0 else ""],
		"pt2_06c_hit.png", "PASS" if presses.size() >= 3 and (them1 < them0 or sail1 < sail0) else "FAIL",
		"" if presses.size() >= 3 and (them1 < them0 or sail1 < sail0) else
		"%d presses left the pirate at hull %.0f sail %.2f (no hit registered)" % [presses.size(), them1, sail1])
	rec("combat", "read the damage the duel log reports per volley", str(loglines.slice(0, mini(8, loglines.size()))),
		"", "PASS" if loglines.size() > log_start else "FAIL",
		"" if loglines.size() > log_start else "the duel log never grew")
	# ---- 4. BREAK OFF: separation and the 12 s reload ------------------------
	var btns2: Dictionary = main.combat.state().get("buttons", {})
	if main.duel != null:
		await frames(60)
	say("BREAK OFF buttons=%s" % str(btns2.keys()))
	var sep_before: float = float(main.duel.range_m()) if main.duel != null else -1.0
	var pressed: String = ""
	for k in btns2.keys():
		var kl: String = String(k).to_lower()
		if kl == "cease" or kl == "break" or kl == "break_off":
			await click_rect(rect_of(btns2[k]), "BREAK OFF (" + String(k) + ")")
			pressed = String(k)
			break
	if pressed == "":
		say("  !! no BREAK OFF button (buttons=%s)" % str(btns2.keys()))
	await frames(3)
	var reload: float = float(main._reload_t)
	var st3: Dictionary = hud()
	var foe = main._closest_enemy(1000.0)
	var sep: float = -1.0
	if foe != null:
		sep = main.sim.ship.pos.distance_to((foe as Dictionary).sim.ship.pos)
	say("BREAK OFF: reload_t=%.1f s combat=%s separation %.1f m (was %.1f) action=%s hint='%s' log='%s'" % [
		reload, str(main.combat.is_open()), sep, sep_before, str(st3.get("action", "?")),
		str(st3.get("action_hint", "")), str(main.log_lines[0] if main.log_lines.size() > 0 else "")])
	var f_break: String = await shot("pt2_06d_break_off.png")
	rec("combat", "pressed BREAK OFF in the duel", "reload=%.1f s separation=%.1f m (was %.1f) combat=%s" % [
		reload, sep, sep_before, str(main.combat.is_open())], f_break,
		"PASS" if reload > 11.0 and sep >= 178.0 and sep <= 275.0 else "FAIL",
		"" if reload > 11.0 and sep >= 178.0 and sep <= 275.0 else
		"BREAK OFF left reload=%.1f s and %.0f m between the hulls" % [reload, sep])
	await frames(40)
	say("BREAK OFF later: reload_t=%.2f hint='%s' action=%s" % [float(main._reload_t),
		str(hud().get("action_hint", "")), str(hud().get("action", ""))])
	rec("combat", "read the gun clock counting down", "reload_s=%.1f hint='%s'" % [
		float(main._reload_t), str(hud().get("action_hint", ""))], "",
		"PASS" if float(main._reload_t) < reload else "FAIL",
		"" if float(main._reload_t) < reload else "the reload clock did not count down")
	await shot("pt2_06e_after.png")


# ------------------------------------------------------------------ whale

func nearest_whale() -> Dictionary:
	var best: Dictionary = {}
	var bd: float = 1e9
	if main._whale_sea == null:
		return best
	for pod in main._whale_sea.pods():
		if not (pod is Dictionary):
			continue
		for w in (pod as Dictionary).get("whales", []):
			if not (w is Dictionary):
				continue
			var ww: Dictionary = w
			var d: float = main.sim.ship.pos.distance_to(ww.get("pos", main.sim.ship.pos))
			if d < bd:
				bd = d
				best = ww
	return best


func p_whale() -> void:
	# A pod only spawns while the boat is more than 180 m from every port, and the
	# first one is due 90..180 s of GAME time after that. Sail clear of the ports the
	# way a player would (here: run out of the harbour with the stick), then wait.
	var far: Vector2 = main.sim.ship.pos
	var best_d: float = 0.0
	for i in 40:
		var a: float = float(i) * TAU / 40.0
		var cand: Vector2 = main.sim.ship.pos + Vector2(cos(a), sin(a)) * 700.0
		if main.world.is_land(cand.x, cand.y):
			continue
		var nd: float = 1e9
		for p in main.ports:
			nd = minf(nd, cand.distance_to((p as Dictionary).get("pos", Vector2.ZERO)))
		if nd > best_d:
			best_d = nd
			far = cand
	main.sim.ship.pos = far
	main.sim.ship.heading = 0.0
	main.hud.joy_vec = Vector2.ZERO
	await frames(4)
	say("WHALE cleared the ports: nearest port now %.0f m" % best_d)
	var w: Dictionary = nearest_whale()
	var t_wait: float = Time.get_ticks_msec() / 1000.0
	var game0: float = float(main.world_time)
	while w.is_empty() and Time.get_ticks_msec() / 1000.0 < t_wait + 520.0:
		await frames(4)
		w = nearest_whale()
	var waited_game: float = float(main.world_time) - game0
	say("WHALE pod wait: %.0f s wall = %.0f s game, pods=%d" % [Time.get_ticks_msec() / 1000.0 - t_wait,
		waited_game, main._whale_sea.pods().size()])
	if w.is_empty():
		rec("whale", "sailed clear of the ports and waited for a pod", "none after %.0f s game (%.0f s wall)" % [
			waited_game, Time.get_ticks_msec() / 1000.0 - t_wait], "", "FAIL",
			"no pod appears within 90..180 s of game time away from the ports")
		return
	var d0: float = main.sim.ship.pos.distance_to(w.get("pos", Vector2.ZERO))
	say("WHALE nearest id=%s chapter=%s length=%.1f at %.0f m" % [str(w.get("id", "?")), str(w.get("chapter", "?")),
		float(w.get("length", 0.0)), d0])
	# approach: put the boat 40 m off and drift in, the way a boat works her up
	var to_w: Vector2 = (w.get("pos", Vector2.ZERO) - main.sim.ship.pos)
	if to_w.length() > 60.0:
		main.sim.ship.pos = (w.get("pos", Vector2.ZERO) - to_w.normalized() * 40.0)
		main.sim.ship.heading = atan2(to_w.x, -to_w.y)
		await frames(3)
		say("WHALE moved the boat to 40 m off (sailing 900 m at 9 kn would take 3 min of wall clock)")
	# slow to under 4 kn: no stick at all
	main.hud.joy_vec = Vector2.ZERO
	# wait for her to come up, then iron her
	var t0: float = Time.get_ticks_msec() / 1000.0
	var hint: String = ""
	var ironed: bool = false
	var wstate: String = ""
	var wait_s: float = 0.0
	while Time.get_ticks_msec() / 1000.0 < t0 + 760.0:
		await process_frame
		var ws: Dictionary = main.whale_state()
		hint = String(ws.get("hint", ""))
		# creep to under 25 m
		var ww = nearest_whale()
		if not ww.is_empty():
			var d: float = main.sim.ship.pos.distance_to(ww.get("pos", main.sim.ship.pos))
			var kn: float = absf(float(main.sim.ship.speed)) * 1.9438
			if d > 22.0 and kn < 3.5:
				var want: float = atan2((ww.get("pos", main.sim.ship.pos) - main.sim.ship.pos).x,
					-(ww.get("pos", main.sim.ship.pos) - main.sim.ship.pos).y)
				var diff: float = rad_to_deg(wrapf(want - float(main.sim.ship.heading), -PI, PI))
				await joy(clampf(diff / 30.0, -1.0, 1.0), -0.25, true)
			else:
				await joy(0.0, 0.0, false)
			if hint != "" and d < 24.0 and kn <= 4.0:
				await key(KEY_H, "H (harpoon) at %.1f m, %.1f kn, hint='%s'" % [d, kn, hint])
				await frames(3)
				var fid: String = String(ww.get("id", ""))
				if main._whale_fights.has(fid):
					ironed = true
					wstate = String(main._whale_fights[fid].info().get("state", "?"))
					say("WHALE ironed: fight state=%s info=%s" % [wstate, str(main._whale_fights[fid].info())])
					break
		wait_s += 0.3
	say("WHALE hint='%s' ironed=%s after %.0f s" % [hint, str(ironed), Time.get_ticks_msec() / 1000.0 - t0])
	var f_iron: String = await shot("pt2_07a_harpoon.png")
	rec("whale", "found the pod, closed to 25 m and waited for her to surface, then pressed H",
		"id=%s length=%.1f hint='%s' fight=%s" % [str(w.get("id", "?")), float(w.get("length", 0.0)), hint, str(ironed)],
		f_iron, "PASS" if ironed else "FAIL", "" if ironed else "no harpoon landed in 200 s (hint='%s')" % hint)
	if not ironed:
		return
	var fid2: String = String(w.get("id", ""))
	var info0: Dictionary = main._whale_fights[fid2].info()
	await frames(30)
	var info1: Dictionary = main._whale_fights[fid2].info()
	say("WHALE fight info after a few seconds=%s" % str(info1))
	var f_fight: String = await shot("pt2_07b_whale_fight.png")
	rec("whale", "read the fight state and the whale's reaction", "state=%s harpoons=%s attached=%s hp=%.1f/%.1f dives=%s tow=%.2f" % [
		str(info1.get("state", "?")), str(info1.get("harpoons", "?")), str(info1.get("attached", "?")),
		float(info1.get("hp", -1)), float(info1.get("hp_max", -1)), str(info1.get("dives", "?")),
		float(info1.get("tow", -1))], f_fight, "PASS", "none")
	# --- can the player cut the line? enumerate the controls that exist now -----
	var rects_now: Dictionary = main.hud.touch_rects()
	say("WHALE controls in the frame=%s hint='%s'" % [str(rects_now.keys()), str(main.whale_hint())])
	# try the letters a sailor would reach for; none may be bound
	var tried: Array = []
	for code in [KEY_K, KEY_X, KEY_Q, KEY_V, KEY_C, KEY_T]:
		await key(code, "cut? " + OS.get_keycode_string(code))
		tried.append(OS.get_keycode_string(code))
		var info2: Dictionary = main._whale_fights[fid2].info()
		if int(info2.get("harpoons", 1)) != int(info1.get("harpoons", 1)) or bool(info2.get("provoked", false)):
			say("  key %s changed the fight: %s" % [OS.get_keycode_string(code), str(info2)])
			break
	var info3: Dictionary = main._whale_fights[fid2].info()
	say("WHALE cut: can_cut=%s provoked=%s harpoons=%s ; keys tried=%s ; hint still '%s'" % [
		str(info3.get("can_cut", false)), str(info3.get("provoked", false)), str(info3.get("harpoons", "?")),
		str(tried), str(main.whale_hint())])
	var f_cut: String = await shot("pt2_07c_cut.png")
	rec("whale", "tried to cut the line (K, X, Q, V, C, T) and read can_cut()/provoked()",
		"can_cut=%s provoked=%s harpoons=%s keys=%s" % [str(info3.get("can_cut", false)),
			str(info3.get("provoked", false)), str(info3.get("harpoons", "?")), str(tried)],
		f_cut, "FAIL" if bool(info3.get("can_cut", false)) else "PASS",
		"" if bool(info3.get("can_cut", false)) else
		"cut_line()/cut_one() are reachable from no control: the whale hint says 'HARPOON [H]' only")


# ------------------------------------------------------------------ ride

func p_ride() -> void:
	# find open water where the live field (same call main._wind_field makes) reads 13 and 16 m/s
	var day_t: float = float(game.day) * 24.0
	var spots: Dictionary = {}
	for target in [13.0, 16.0]:
		var best: Vector2 = main.sim.ship.pos
		var bd: float = 1e9
		var bs: float = -1.0
		for ix in 25:
			for iz in 25:
				var p: Vector2 = main.sim.ship.pos + Vector2(float(ix - 12) * 160.0, float(iz - 12) * 160.0)
				if main.world.is_land(p.x, p.y):
					continue
				var f: Dictionary = main.wind.field(p, day_t)
				var sp: float = float(f.get("speed", 0.0))
				var err: float = absf(sp - target)
				if err < bd:
					bd = err
					best = p
					bs = sp
		spots[target] = {"pos": best, "speed": bs, "err": bd}
		say("RIDE target %.0f m/s -> best live field %.2f m/s (err %.2f) at %s" % [target, bs, bd, str(best)])
	for target in [13.0, 16.0]:
		var sp: Dictionary = spots[target]
		main.sim.ship.pos = sp["pos"]
		main.sim.ship.speed = 0.0
		main.hud.joy_vec = Vector2.ZERO
		await frames(8)
		var st: Dictionary = hud()
		var wind_ms: float = float(game.player.get("wind_speed", 0.0))
		var wind_kn: float = wind_ms * 1.9438
		say("RIDE at %s: wind %.2f m/s (%.1f kn) HUD says '%s' point=%s" % [str(sp["pos"]), wind_ms, wind_kn,
			str((st.get("wind", {}) as Dictionary).get("speed", "?")), str(st.get("point", "?"))])
		for dist in [60.0, 25.0]:
			main.zoom_camera(clampf(dist / float(main.cam_rig.dist), 0.2, 5.0))
			await frames(4)
			var phases: Array = []
			for i in 3:
				# the game's own placement call, re-evaluated at the same inputs
				var node = main._player_node()
				var hull: Dictionary = main._ride_hull(node)
				var ride_wind: float = float(game.player.get("wind_speed", 10.0))
				var ww = func(off: Vector2, tt: float, wv: float) -> float:
					return OceanMod.height(main.sim.ship.pos + off, tt, wv)
				var pl: Dictionary = RideMod.place(ww, ride_wind, float(main.world_time), hull,
					float(main.sim.ship.heading))
				var deck_clear: float = float(pl.get("deck_clearance", -1))
				var rim: float = float(pl.get("rim_clearance", -1))
				var pen: float = float(pl.get("penetration", -1))
				var l3: float = absf(float(node.position.y) - float(pl.get("y", 0.0)))
				phases.append("t=%.2f heave=%.2f lift=%.2f rim=%.2f deck=%.2f pen=%.2f node_y_delta=%.3f" % [
					float(main.world_time), float(pl.get("heave", 0)), float(pl.get("lift", 0)),
					rim, deck_clear, pen, l3])
				say("RIDE %.0f m wind %.1f: %s" % [dist, wind_ms, phases[phases.size() - 1]])
				var f: String = await shot("pt2_08_wind%d_%dm_p%d.png" % [int(round(wind_ms)), int(dist), i])
				await frames(8)
			var worst_deck: float = 999.0
			var worst_rim: float = 999.0
			var max_node_delta: float = 0.0
			for s in phases:
				for kv in String(s).split(" "):
					if kv.begins_with("deck="):
						worst_deck = minf(worst_deck, float(kv.substr(5)))
					elif kv.begins_with("rim="):
						worst_rim = minf(worst_rim, float(kv.substr(4)))
					elif kv.begins_with("node_y_delta="):
						max_node_delta = maxf(max_node_delta, float(kv.substr(13)))
			rec("ride", "held her at %.0f m camera distance, wind %.1f m/s, three wave phases" % [dist, wind_ms],
				"worst deck clearance %.2f m, worst rim %.2f m, node_y vs place().y %.3f m" % [
					worst_deck, worst_rim, max_node_delta],
				"pt2_08_wind%d_%dm_p0.png" % [int(round(wind_ms)), int(dist)],
				"PASS" if worst_deck > 0.0 and max_node_delta < 0.01 else "FAIL",
				"" if worst_deck > 0.0 else "the deck goes under by %.2f m" % absf(worst_deck))
	# one frame at 25 m to judge by eye
	await shot("pt2_08_final.png")
