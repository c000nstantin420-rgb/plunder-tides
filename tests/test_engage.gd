extends SceneTree
## One combat: the sea view decides, the side screen fights.
##
## The sailing map used to carry its own guns (PORT/STBD loosed round shot) while a
## separate 2D screen ran the duel. This suite pins the merge down:
##   * no HUD control can produce a sea shot (any button, not just the deleted pair)
##   * BOARD / ENGAGE / GRAPPLE are decided by one function and the HUD paints its
##     label from that same function, at the same 400 m the mission's step-6 card speaks
##   * ENGAGE opens the side-view action, 401 m does not, and under 25 m it starts
##     grappled
##   * BREAK OFF returns to the sea with the hulls 180..260 m apart and a 12 s reload
##   * the step-6 mission ctx still closes through the live glue
##
## Everything runs against a real booted main.tscn. No stubs, no re-implemented rules.
## Run: godot --headless --path . --script tests/test_engage.gd

const Tutorial = preload("res://scripts/quest/tutorial.gd")

const DT: float = 0.016
const ENGAGE_M: float = 400.0
const GRAPPLE_M: float = 25.0
const SEP_MIN: float = 180.0
const SEP_MAX: float = 260.0
const RELOAD_S: float = 12.0

var passes: int = 0
var fails: int = 0
var main = null
var game = null
var hud = null
var foe = null


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func ok_list(errs: Array, name: String, extra: String = "") -> void:
	if errs.is_empty():
		ok(true, name, extra)
	else:
		ok(false, name, "errors=%d %s %s" % [errs.size(), str(errs.slice(0, 4)), extra])


func near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol


# --------------------------------------------------------------------------- boot

func _boot() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.set_physics_process(false)
	game = root.get_node_or_null("Game")
	hud = main.hud
	foe = main._closest_enemy(1.0e9)
	ok(foe != null, "a hostile hull is afloat to fight")
	# The prompt/label rules are measured against ONE hull. The contact nearest at boot
	# is the mission's lesson merchant, and a NEUTRAL merchant is not an enemy: the
	# sea prompt only speaks for a hostile (B2), so the hull this suite fights with is
	# struck first — a merchant the player has fired on is a lawful target. The other
	# ambient contacts are dropped so the 400 m rule is measured against her alone.
	if foe != null:
		(foe as Dictionary)["provoked"] = true
		(foe as Dictionary)["kind"] = "merchant"
		main.enemies.clear()
		main.enemies.append(foe)
		# a fit ship: these tests move her about and must not sink her
		main.sim.ship["hull"] = float(main.sim.ship.get("hull_max", 60.0))
		main.sim.ship["sunk"] = false


## Put the player `d` metres off the lesson hull on the first bearing with water under
## her, so every range assertion measures a real distance rather than a guess.
func _place(d: float) -> bool:
	if foe == null:
		return false
	var base: Vector2 = foe.sim.ship.pos
	for i in 16:
		var a: float = TAU * float(i) / 16.0
		var p: Vector2 = base + Vector2(cos(a), sin(a)) * d
		if main.world == null or not main.world.is_land(p.x, p.y):
			main.sim.ship.pos = p
			main.sim.ship["speed"] = 0.0
			main._reload_t = 0.0
			main._board_cd = 0.0
			return true
	return false


func _close_duel() -> void:
	main.duel = null
	if main.combat != null:
		main.combat.close()


func _log_top() -> String:
	if main.log_lines.is_empty():
		return ""
	return String(main.log_lines[0])


func _actual_dist() -> float:
	if foe == null:
		return -1.0
	return main.sim.ship.pos.distance_to(foe.sim.ship.pos)


# --------------------------------------------------------------------------- run

func _run() -> void:
	await _boot()
	_check_sources()
	await _check_no_sea_shot()
	_check_ranges()
	await _check_hostility()
	_check_engage()
	await _check_tutorial_ctx()
	_check_break_off()
	await _check_hud_text()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------- the sea guns are gone

func _check_sources() -> void:
	var msrc: String = FileAccess.get_file_as_string("res://scripts/main.gd")
	var hsrc: String = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	var csrc: String = FileAccess.get_file_as_string("res://scripts/ui/combat_screen.gd")
	ok(msrc.contains("const SEA_GUNS := false"), "main carries the one SEA_GUNS = false constant")
	ok(not msrc.contains("func _fire_side"), "the sea-side broadside function is deleted")
	ok(not msrc.contains("func _try_board"), "the sea-side boarding function is deleted")
	ok(not msrc.contains("func _hit_beast"), "the sea-gun-against-a-beast path is deleted")
	ok(not msrc.contains("Boarding.new("), "main no longer runs a boarding party on the sea map")
	ok(msrc.contains("func engage_action()"), "one function decides BOARD / ENGAGE / GRAPPLE")
	ok(msrc.contains("func _engage()"), "one function executes that decision")
	ok(msrc.contains("func _break_off("), "one function implements the BREAK OFF separation")
	ok(msrc.contains("and d < 240.0 and SEA_GUNS"), "the enemy's sea fire sits behind the same constant")
	ok(not hsrc.contains('_mk_btn("PORT"') and not hsrc.contains('_mk_btn("STBD"'),
		"the HUD builds no PORT / STBD control any more")
	ok(not hsrc.contains('"port": b_port') and not hsrc.contains('"stbd": b_stbd'),
		"the HUD publishes no port / stbd touch target")
	ok(csrc.contains('"BREAK OFF"'), "the side screen labels its way out BREAK OFF")


func _check_no_sea_shot() -> void:
	var rects: Dictionary = hud.touch_rects()
	ok(not rects.has("port") and not rects.has("stbd"),
		"touch_rects publishes no port / stbd control", str(rects.keys()))
	ok(rects.has("board"), "the action control is published to the web bridge")
	var shots0: int = int(main._shots_fired)
	var proj0: int = main.projectiles.size()
	var caps0: Array = []
	for c in main.sim.ship.cannons:
		caps0.append([bool((c as Dictionary)["loaded"]), float((c as Dictionary)["cooldown"])])
	var hulls0: Array = []
	for e in main.enemies:
		hulls0.append(float((e as Dictionary).sim.ship.hull))
	# press every live HUD control the way a finger does: down, up, and the click
	var names: Array = []
	for k in hud._touch_btns:
		var b = hud._touch_btns[k]
		if b == null or not is_instance_valid(b):
			continue
		names.append(String(k))
		b.button_down.emit()
		b.button_up.emit()
		b.pressed.emit()
	ok(names.size() >= 10, "every HUD control was pressed", "%d controls" % names.size())
	ok(int(main._shots_fired) == shots0, "no HUD control adds a volley",
		"%d -> %d" % [shots0, int(main._shots_fired)])
	ok(main.projectiles.is_empty() and proj0 == 0, "no HUD control puts round shot in the air",
		"%d live projectiles" % main.projectiles.size())
	var moved: int = 0
	for i in main.sim.ship.cannons.size():
		var c: Dictionary = main.sim.ship.cannons[i]
		var was: Array = caps0[i]
		if bool(c["loaded"]) != bool(was[0]) or float(c["cooldown"]) > 0.0:
			moved += 1
	ok(moved == 0, "no gun aboard was fired by a HUD control", "%d moved" % moved)
	var hull_err: Array = []
	for i in main.enemies.size():
		var e: Dictionary = main.enemies[i]
		if absf(float(e.sim.ship.hull) - float(hulls0[i])) > 0.001:
			hull_err.append("%s %.1f->%.1f" % [String(e.get("name", "?")), float(hulls0[i]), float(e.sim.ship.hull)])
	ok_list(hull_err, "no HUD control landed a sea shot on a hull")
	ok(not hud.fire_flags.has("port") and not hud.fire_flags.has("stbd"),
		"the HUD's fire flags carry no port / stbd entry", str(hud.fire_flags.keys()))
	# whatever the presses opened must not keep the frame busy
	hud.set_dialog({})
	if main.crew_screen != null:
		main.crew_screen.close()
	if main.chart != null:
		main.chart.hide_chart()
	if main.settings_screen != null:
		main.settings_screen.close()
	if main.tutorial_screen != null:
		main.tutorial_screen.close()
	if hud.onboarding != null:
		hud.onboarding.close()


# ------------------------------------------------------- BOARD / ENGAGE / GRAPPLE

func _check_ranges() -> void:
	ok(_place(401.0), "the ship can be parked 401 m off")
	ok(main.engage_action() == "board", "at 401 m the action is BOARD",
		"%s at %.1f m" % [main.engage_action(), _actual_dist()])
	ok(main.engage_label() == "BOARD", "the label at 401 m is BOARD", main.engage_label())
	ok(main.engage_hint().to_lower().find("too far") != -1,
		"the 401 m hint explains the range", main.engage_hint())
	ok(main.engage_hint().find("400") != -1, "the hint names the 400 m to close to", main.engage_hint())
	ok(main._engage_prompt() == "", "the sea prompt is silent past the engage range",
		main._engage_prompt())

	ok(_place(399.0), "the ship can be parked 399 m off")
	ok(main.engage_action() == "engage", "at 399 m the action is ENGAGE",
		"%s at %.1f m" % [main.engage_action(), _actual_dist()])
	ok(main.engage_label() == "ENGAGE", "the label at 399 m is ENGAGE", main.engage_label())
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1 and main._engage_prompt().find("ENGAGE") != -1,
		"the sea prompt says ENEMY IN RANGE · ENGAGE at 399 m", main._engage_prompt())

	# the boundary is strict, exactly like the mission's `dist < 400`
	ok(_place(399.6), "the ship can be parked 399.6 m off")
	ok(main.engage_action() == "engage", "399.6 m still reads ENGAGE", main.engage_action())
	ok(_place(400.4), "the ship can be parked 400.4 m off")
	ok(main.engage_action() == "board", "400.4 m reads BOARD again", main.engage_action())

	# alongside: under 25 m the press starts grappled
	ok(_place(24.0), "the ship can be parked 24 m off")
	ok(main.engage_action() == "grapple", "at 24 m the action is GRAPPLE",
		"%s at %.1f m" % [main.engage_action(), _actual_dist()])
	ok(main.engage_label() == "GRAPPLE", "the label at 24 m is GRAPPLE", main.engage_label())
	ok(main._engage_prompt().find("ALONGSIDE") != -1, "the sea prompt says ALONGSIDE at 24 m",
		main._engage_prompt())
	ok(_place(26.0), "the ship can be parked 26 m off")
	ok(main.engage_action() == "engage", "at 26 m the action is ENGAGE again (grapple is strict)",
		main.engage_action())
	ok(_place(120.0), "the ship can be parked 120 m off")
	ok(main.engage_action() == "engage" and main.engage_label() == "ENGAGE",
		"any distance under 400 m and over 25 m reads ENGAGE", "%.0f m" % _actual_dist())


# ------------------------------------------------------------- the press itself

## B2: "ENEMY IN RANGE · ENGAGE" is a claim about HOSTILITY, not about a hull being
## afloat inside 400 m. The playtest found it on 35 of 35 tutorial step-1 frames from
## a neutral merchant 399 m off. These pins hold the gate in the one-combat contract:
## a merchant nobody has struck is never announced at any range, a provoked merchant
## is, and a pirate is hostile on sight.
func _check_hostility() -> void:
	if foe == null:
		return
	var keep_provoked: bool = bool((foe as Dictionary).get("provoked", false))
	# --- a neutral merchant inside 400 m: the button says ENGAGE, the sea says nothing
	(foe as Dictionary)["provoked"] = false
	(foe as Dictionary)["kind"] = "merchant"
	ok(_place(300.0), "the ship is parked 300 m off the neutral merchant")
	ok(main.engage_action() == "engage", "the action button still reads ENGAGE at 300 m",
		main.engage_action())
	ok(main._engage_prompt() == "",
		"a neutral merchant 300 m off raises no ENEMY IN RANGE prompt",
		"'" + main._engage_prompt() + "'")
	ok(float(main._enemy_dist_m()) < 0.0,
		"and the live range readout has no enemy to report", "%.1f m" % float(main._enemy_dist_m()))
	ok(String(main.hud_state().get("engage_prompt", "")) == "",
		"the HUD's own line is empty too", String(main.hud_state().get("engage_prompt", "")))
	ok(not main._contact_is_hostile(foe),
		"_contact_is_hostile() refuses a merchant the player has not struck")
	# --- struck: she becomes a lawful target
	(foe as Dictionary)["provoked"] = true
	ok(main._contact_is_hostile(foe), "a merchant the player has struck IS hostile")
	ok(main._engage_prompt().find("ENEMY IN RANGE") != -1,
		"and only then does the prompt name her at 300 m", "'" + main._engage_prompt() + "'")
	ok(float(main._enemy_dist_m()) > 0.0, "the range readout reports her again",
		"%.1f m" % float(main._enemy_dist_m()))
	(foe as Dictionary)["provoked"] = keep_provoked
	# --- a pirate is hostile on sight, whatever `provoked` says
	(foe as Dictionary)["dead"] = true
	var before: int = main.enemies.size()
	main._spawn_ship("pirate", "sloop_a", main.sim.ship.pos + Vector2(0.0, -300.0))
	var pirate: Dictionary = {}
	if main.enemies.size() > before:
		pirate = main.enemies[main.enemies.size() - 1]
	ok(not pirate.is_empty(), "a pirate was spawned 300 m off")
	if not pirate.is_empty():
		(pirate as Dictionary)["provoked"] = false
		ok(main._contact_is_hostile(pirate), "a pirate is hostile without being provoked")
		ok(main._engage_prompt().find("ENEMY IN RANGE") != -1,
			"and is announced at 300 m", "'" + main._engage_prompt() + "'")
		main.enemies.erase(pirate)
	(foe as Dictionary)["dead"] = false

func _check_engage() -> void:
	# 401 m: the press says why nothing happens and opens nothing
	_place(401.0)
	main._engage()
	ok(main.duel == null, "ENGAGE at 401 m opens no duel")
	ok(not main.combat.is_open(), "and leaves the side screen shut")
	ok(_log_top().to_lower().find("too far") != -1, "and logs why", _log_top())
	ok(_log_top().find("400") != -1, "and names the range to close to", _log_top())

	# 399 m: the press opens the side-view action with that ship
	_place(399.0)
	main._engage()
	ok(main.duel != null, "ENGAGE at 399 m opens the side-view duel")
	ok(main.combat.is_open(), "and puts the battle screen up")
	if main.duel != null:
		ok(absf(float(main.duel.state().get("range", 0.0)) - 320.0) < 0.01,
			"the duel starts at the far end of its own range table",
			"%.1f m" % float(main.duel.state().get("range", 0.0)))
		ok(not main.duel.grappled(), "and not grappled at 399 m")
	# while the screen is up the sea sim is frozen: no drift, no second clock
	var p0: Vector2 = main.sim.ship.pos
	var w0: float = main.world_time
	main._physics_process(DT)
	main._physics_process(1.0)
	ok(main.sim.ship.pos.distance_to(p0) < 0.001, "the sea sim does not move under an open duel",
		"%.3f m" % main.sim.ship.pos.distance_to(p0))
	ok(main.world_time > w0, "but the world clock still ticks")
	_close_duel()
	ok(not main.combat.is_open(), "closing the screen returns to the sea")

	# under 25 m: the same press starts the action grappled
	_place(20.0)
	main._engage()
	ok(main.duel != null, "GRAPPLE at 20 m opens the side-view duel")
	if main.duel != null:
		ok(main.duel.grappled(), "and the two hulls start locked together")
		ok(absf(float(main.duel.state().get("range", 0.0)) - 25.0) < 0.01,
			"a 20 m grapple arrives at the duel's 25 m floor",
			"%.1f m" % float(main.duel.state().get("range", 0.0)))
	_close_duel()

	# the HUD's own flag path (what the button sets) opens it too
	_place(300.0)
	hud.fire_flags["board"] = true
	main._physics_process(DT)
	hud.fire_flags["board"] = false
	ok(main.duel != null, "the HUD action button opens the fight through the frame loop")
	_close_duel()

	# no hostile at all: nothing to fight, and no duel
	var keep: Array = main.enemies.duplicate()
	for e in main.enemies:
		(e as Dictionary)["dead"] = true
	ok(main.engage_action() == "none", "with no hostile afloat the action is none",
		main.engage_action())
	main._engage()
	ok(main.duel == null, "and a press opens nothing")
	for e in keep:
		(e as Dictionary)["dead"] = false


# ------------------------------------------------------- the mission's step 6

func _check_tutorial_ctx() -> void:
	# drive the mission's own module to step 6 with synthetic ctx (its checks, not a copy)
	var t = Tutorial.new()
	t.poll({"throttle": 1.0, "speed_kn": 3.0})
	t.poll({"course_on": true, "helm_err_deg": 0.0})
	for i in 4:
		t.poll({"point_of_sail": "broad_reach", "speed_kn": 3.0, "dt": 1.0})
	# the chart lesson asks for ARRIVAL, not for a plotted course (at_port is the same
	# signal main's DOCK prompt uses), so the synthetic ctx carries the harbour too
	t.poll({"chart_open": true, "course_port": "port_one", "at_port": true})
	t.poll({"crew_open": true, "rations": 6.0, "water": 6.0, "crew_living": 4})
	# the provisions lesson wants one of the panel's numbers to have MOVED since the
	# step opened, so the stores are consumed between the two polls
	t.poll({"crew_open": true, "rations": 5.0, "water": 6.0, "crew_living": 4})
	ok(t.index() == 5, "the mission reaches step 6 (engage)", "index=%d" % t.index())
	ok(String(t.current().get("id", "")) == "engage", "and it is the engage step")

	_place(300.0)
	main._engage()
	ok(main.duel != null, "the action is open for the live ctx")
	var ctx: Dictionary = main._tutorial_ctx(0.1)
	ok(bool(ctx.get("engaged", false)), "the live ctx says the action is open",
		str(ctx.get("engaged", false)))
	ok(float(ctx.get("enemy_dist_m", -1.0)) < ENGAGE_M,
		"the live ctx measures her inside 400 m", "%.1f m" % float(ctx.get("enemy_dist_m", -1.0)))
	ok(not t.check_step("engage", ctx), "an open duel alone is not a joined fight")
	main._tut_boarding_won = true
	var ctx2: Dictionary = main._tutorial_ctx(0.1)
	ok(bool(ctx2.get("boarding_won", false)), "the carried deck is published as boarding_won")
	ok(t.check_step("engage", ctx2), "the joined fight passes step 6")
	var res: Dictionary = t.poll(ctx2)
	ok((res.get("advanced", []) as Array).has("engage"), "step 6 closes on the live ctx",
		str(res.get("advanced", [])))
	main._tut_boarding_won = false
	_close_duel()


# --------------------------------------------------------------- BREAK OFF

func _check_break_off() -> void:
	_place(300.0)
	main._engage()
	ok(main.duel != null, "a fight is open to break off from")
	if main.combat != null:
		var b: Button = main.combat._btns.get("cease", null)
		ok(b != null and String(b.text) == "BREAK OFF", "the side screen's way out reads BREAK OFF",
			"" if b == null else String(b.text))
	# the screen's own control, then the frame that reads the ending
	main.combat.press("cease")
	ok(String(main.duel.state().get("ended", "")) == "fled", "BREAK OFF ends the action as fled")
	main._combat_open(DT)
	ok(main.duel == null, "the duel is closed after BREAK OFF")
	ok(not main.combat.is_open(), "and the battle screen is gone")
	ok(main._reload_t >= RELOAD_S - 0.001, "and the 12 s reload is running",
		"%.1f s" % main._reload_t)
	var d: float = _actual_dist()
	ok(d >= SEP_MIN - 0.5 and d <= SEP_MAX + 0.5, "the two hulls are separated 180..260 m",
		"%.1f m" % d)
	ok(main.engage_hint().to_lower().find("reloading") != -1,
		"the button's line says the guns are reloading", main.engage_hint())
	var d0: float = main._reload_t
	main._physics_process(0.5)
	ok(main._reload_t < d0, "the reload clock runs down", "%.1f -> %.1f" % [d0, main._reload_t])
	# a press inside the reload window is refused, not silently eaten
	_place(300.0)
	main._reload_t = RELOAD_S
	main._engage()
	ok(main.duel == null, "ENGAGE during the reload opens nothing")
	ok(_log_top().to_lower().find("reloading") != -1, "and says so", _log_top())
	main._reload_t = 0.0
	# three more break-offs, every one inside the window
	var errs: Array = []
	for i in 3:
		_place(300.0)
		main._engage()
		if main.duel == null:
			errs.append("no duel on round %d" % i)
			continue
		main.duel.cease()
		main._combat_open(DT)
		var dd: float = _actual_dist()
		if dd < SEP_MIN - 0.5 or dd > SEP_MAX + 0.5:
			errs.append("round %d: %.1f m" % [i, dd])
		if not near(main._reload_t, RELOAD_S, 0.001):
			errs.append("round %d reload %.2f" % [i, main._reload_t])
	ok_list(errs, "every BREAK OFF lands inside 180..260 m with a full 12 s reload")


# ------------------------------------------------------------- what the HUD says

func _check_hud_text() -> void:
	_place(350.0)
	var st: Dictionary = main.hud_state()
	ok(st.has("enemy_dist_m"), "hud_state publishes the enemy distance")
	ok(absf(float(st.get("enemy_dist_m", -1.0)) - _actual_dist()) < 0.5,
		"the published distance is the measured one",
		"%.1f vs %.1f" % [float(st.get("enemy_dist_m", -1.0)), _actual_dist()])
	ok(String(st.get("action", "")) == "engage", "and the action it will take", String(st.get("action", "")))
	ok(String(st.get("action_label", "")) == "ENGAGE", "and the label painted on the button",
		String(st.get("action_label", "")))
	ok(String(st.get("engage_prompt", "")).find("ENEMY IN RANGE") != -1,
		"and the sea-view prompt", String(st.get("engage_prompt", "")))
	ok(absf(float(st.get("engage_range", 0.0)) - ENGAGE_M) < 0.001,
		"and the range the label is decided by", str(st.get("engage_range", 0.0)))
	ok(absf(float(st.get("reload_s", -1.0))) < 0.001, "and a zero reload outside a break-off",
		str(st.get("reload_s", -1.0)))
	# the button itself carries the same label the rule decided
	await process_frame
	var btn: Button = hud.get_node_or_null("ActionBtn") as Button
	ok(btn != null, "the action control exists by name")
	if btn != null:
		ok(String(btn.text) == main.engage_label(),
			"the button's text is the label the rule decided",
			"%s vs %s" % [String(btn.text), main.engage_label()])
		ok(btn.size.x >= 96.0 and btn.size.y >= 48.0, "and it is a finger-sized target",
			"%.0fx%.0f" % [btn.size.x, btn.size.y])
	_place(20.0)
	await process_frame
	if btn != null:
		ok(String(btn.text) == "GRAPPLE", "the button relabels to GRAPPLE alongside", String(btn.text))
	_place(450.0)
	await process_frame
	if btn != null:
		ok(String(btn.text) == "BOARD", "and back to BOARD out of range", String(btn.text))
		ok(String(main.hud_state().get("engage_prompt", "")) == "",
			"and the sea prompt is silent out of range (the button carries the range)",
			String(main.hud_state().get("engage_prompt", "")))
	# no hostile: the button stays BOARD and says why nothing will happen
	var keep: Array = main.enemies.duplicate()
	for e in main.enemies:
		(e as Dictionary)["dead"] = true
	ok(String(main.hud_state().get("action_hint", "")).find("No ship") != -1,
		"with no contact the hint says there is no ship", String(main.hud_state().get("action_hint", "")))
	for e in keep:
		(e as Dictionary)["dead"] = false
