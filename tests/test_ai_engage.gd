extends SceneTree
## Hostile captains start fights too (wave 14): the AI half of one combat.
##
## The player's half is pinned by tests/test_engage.gd (BOARD / ENGAGE / GRAPPLE,
## BREAK OFF, one side screen). This suite pins the other half — a hostile that
## closes inside its own faction range bears down, warns for 3 s, and opens the
## very same side screen on its own:
##
##   * distance thresholds per faction: navy 180 m, pirates 220 m, a provoked
##     merchant 200 m; a neutral merchant never starts anything
##   * the telegraph is 3.0 s and NO duel opens during it
##   * running away works: outrun her and she gives up at 320 m ("she falls off");
##     a player who is stopped or turning is a player she will catch
##   * one AI duel at a time, 15 s after a fight, 25 s after a BREAK OFF
##   * the "he outguns you" warning, in the same wording _open_duel speaks
##   * determinism: a fixed state and dt sequence always give the same verdicts
##
## Everything below runs against the real engagement module and, for the live
## halves, a booted main.tscn. No stubs, no re-implemented rules.
## Run: godot --headless --path . --script tests/test_ai_engage.gd

const Engagement = preload("res://scripts/ai/engagement.gd")

const DT: float = 0.05
const TELEGRAPH_S: float = 3.0
const NAVY_M: float = 180.0
const PIRATE_M: float = 220.0
const MERCHANT_M: float = 200.0
const APPROACH_M: float = 260.0
const GIVE_UP_M: float = 320.0
const DUEL_CD: float = 15.0
const BREAK_CD: float = 25.0

var passes: int = 0
var fails: int = 0
var main = null
var game = null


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


func near(a: float, b: float, tol: float = 0.001) -> bool:
	return absf(a - b) <= tol


# --------------------------------------------------------------------------- boot

func _boot() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main.set_physics_process(false)
	game = root.get_node_or_null("Game")
	ok(main.sim != null and not main.sim.ship.is_empty(), "the sea view boots with a player ship")
	ok(main.engage_action() != "", "and the player's half of the combat is live")


# ------------------------------------------------------------------ test rigging

## Close any duel, then remove every hull so the next assertion measures a range it
## placed itself rather than one left over from the previous case.
func _clear_fight() -> void:
	main.duel = null
	if main.combat != null:
		main.combat.close()
	main._reload_t = 0.0
	main._duel_target = null


func _reset_ai() -> void:
	main._ai_engage.reset()
	main._ai_engage_target = null
	main._ai_warn = ""
	main.log_lines.clear()
	main.sim.ship.speed = 4.0
	main.sim.ship.heading = 0.0
	main._ai_prev_heading = 0.0


## A hostile at exactly `d` metres, on the first bearing with water under her.
func _spawn_extra(kind: String, def_id: String, d: float):
	var base: Vector2 = main.sim.ship.pos
	var p: Vector2 = base + Vector2(d, 0.0)
	for i in 24:
		var a: float = TAU * float(i) / 24.0
		var cand: Vector2 = base + Vector2(cos(a), sin(a)) * d
		if main.world == null or not main.world.is_land(cand.x, cand.y):
			p = cand
			break
	main._spawn_ship(kind, def_id, p)
	var e = main.enemies[main.enemies.size() - 1]
	# seed the range sample so the first frame already knows which way the range moves
	(e as Dictionary)["range_prev"] = main.sim.ship.pos.distance_to((e as Dictionary).sim.ship.pos)
	return e


## ...and the only hull afloat: everyone else is struck from the list first.
func _spawn_only(kind: String, def_id: String, d: float):
	for e in main.enemies:
		(e as Dictionary)["dead"] = true
	return _spawn_extra(kind, def_id, d)


## Everything a case needs: no fight, no AI memory, one hostile at `d` metres.
func _park(kind: String, def_id: String, d: float):
	_clear_fight()
	_reset_ai()
	return _spawn_only(kind, def_id, d)


func _step(n: int, dt: float = DT) -> void:
	for i in n:
		main._ai_engagement_step(dt)


func _frame(n: int, dt: float = DT) -> void:
	for i in n:
		main._physics_process(dt)


func _logs_contain(sub: String) -> bool:
	return _count_logs(sub) > 0


func _count_logs(sub: String) -> int:
	var n: int = 0
	for line in main.log_lines:
		if String(line).find(sub) != -1:
			n += 1
	return n


func _dist(e) -> float:
	if e == null:
		return -1.0
	return main.sim.ship.pos.distance_to((e as Dictionary).sim.ship.pos)


# --------------------------------------------------------------------------- run

func _run() -> void:
	_module_rules()
	await _boot()
	_check_sources()
	_check_thresholds()
	_check_frame_loop()
	_check_telegraph()
	_check_hud_chip()
	_check_one_at_a_time()
	_check_running_away()
	_check_merchant()
	_check_outgunned()
	_check_cooldowns()
	_check_determinism()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------- the rules, as pure functions

func _module_rules() -> void:
	var g = Engagement.new()
	# --- one threshold per faction, and a merchant's is only armed by provocation
	ok(near(g.threshold_for("naval"), NAVY_M), "a navy ship initiates inside 180 m",
		"%.1f" % g.threshold_for("naval"))
	ok(near(g.threshold_for("pirate"), PIRATE_M), "a pirate initiates inside 220 m (bolder)",
		"%.1f" % g.threshold_for("pirate"))
	ok(near(g.threshold_for("merchant"), MERCHANT_M), "a provoked merchant defends herself inside 200 m",
		"%.1f" % g.threshold_for("merchant"))
	ok(g.threshold_for("monster") <= 0.0 and g.threshold_for("") <= 0.0,
		"nothing else has a duel range at all", str(g.threshold_for("monster")))
	ok(g.is_hostile("naval") and g.is_hostile("pirate"), "navy and pirates are hostile on sight")
	ok(not g.is_hostile("merchant", false), "a neutral merchant is a prize, not a fighter")
	ok(g.is_hostile("merchant", true), "a merchant the player fired on fights back")
	ok(not g.is_hostile("beast", true), "a beast is not a faction captain")
	# --- approach and the exact boundary
	ok(g.should_approach("naval", false, APPROACH_M - 0.1), "she bears down just inside 260 m")
	ok(not g.should_approach("naval", false, APPROACH_M + 0.1), "and not just outside it")
	ok(not g.should_approach("merchant", false, 40.0), "a neutral merchant never bears down")
	ok(g.should_approach("merchant", true, 40.0), "a provoked one does")
	# --- initiation, and the exact boundary per faction
	ok(g.should_initiate("naval", false, NAVY_M, 7.0, 4.0, 0.0, 0.0),
		"a navy ship initiates at 180.0 m")
	ok(not g.should_initiate("naval", false, NAVY_M + 0.1, 7.0, 4.0, 0.0, 0.0),
		"and not at 180.1 m")
	ok(g.should_initiate("pirate", false, PIRATE_M, 7.0, 4.0, 0.0, 0.0),
		"a pirate initiates at 220.0 m")
	ok(not g.should_initiate("pirate", false, PIRATE_M + 0.1, 7.0, 4.0, 0.0, 0.0),
		"and not at 220.1 m")
	ok(not g.should_initiate("merchant", false, 60.0, 7.0, 4.0, 0.0, 0.0),
		"a neutral merchant at 60 m still does not fight")
	ok(g.should_initiate("merchant", true, MERCHANT_M - 1.0, 7.0, 4.0, 0.0, 0.0),
		"a provoked one at 199 m does")
	ok(not g.should_initiate("pirate", false, 150.0, 7.0, 4.0, 0.0, 0.0, true),
		"nothing initiates while a fight is already running")
	# --- the chase: can she hold it?
	ok(not g.closing_ok(6.8, 12.0, 0.0, 3.0),
		"outrun and opening the range, she cannot hold the chase")
	ok(g.closing_ok(6.8, 12.0, 0.5, 3.0), "but the same player turning is a player she catches")
	ok(g.closing_ok(6.8, 0.0, 0.0, 3.0), "and a stopped player is stopped, whatever the range")
	ok(g.closing_ok(7.0, 6.9, 0.0, 0.0), "at her own speed or faster she closes")
	ok(g.closing_ok(5.0, 12.0, 0.0, -2.0), "still closing the range counts, speed or not")
	# --- giving up at 320 m
	ok(not g.should_give_up("pirate", false, GIVE_UP_M - 0.1, 6.8, 12.0, 0.0, 3.0),
		"she is still in the chase at 319.9 m")
	ok(g.should_give_up("pirate", false, GIVE_UP_M, 6.8, 12.0, 0.0, 3.0),
		"and falls off at 320 m when she is outrun")
	ok(not g.should_give_up("pirate", false, GIVE_UP_M, 8.0, 6.0, 0.0, 0.0),
		"but not when she is the faster hull")
	ok(not g.should_give_up("merchant", false, GIVE_UP_M, 6.8, 12.0, 0.0, 3.0),
		"a merchant that was never provoked has nothing to fall off from")

	# --- the telegraph: 3 s, one at a time, spent exactly on time
	var t = Engagement.new()
	ok(t.begin_telegraph("pirate"), "a hostile can open the warning")
	ok(t.telegraphing(), "and it is live")
	ok(near(t.telegraph_left(), TELEGRAPH_S), "for exactly 3.0 s", "%.3f" % t.telegraph_left())
	ok(t.blocked(), "while it runs nothing else may start a fight")
	ok(not t.begin_telegraph("naval"), "a second captain cannot warn while the first does")
	t.tick(TELEGRAPH_S - 0.01)
	ok(t.telegraphing() and not t.ready_to_open(), "at 2.99 s the warning is still running")
	t.tick(0.02)
	ok(t.ready_to_open(), "at 3.01 s it is spent and the duel may open")
	t.clear_telegraph()
	ok(not t.telegraphing() and not t.ready_to_open(), "and clearing it leaves nothing armed")

	# --- cooldowns: 15 s after a fight, 25 s after a BREAK OFF
	var c = Engagement.new()
	c.end_duel(false)
	ok(near(c.duel_cooldown(), DUEL_CD), "a duel that ran its course costs 15 s",
		"%.1f" % c.duel_cooldown())
	ok(near(c.break_cooldown(), 0.0), "and does not touch the break-off clock")
	ok(c.blocked(), "so no new fight may be asked for")
	c.tick(DUEL_CD - 0.01)
	ok(c.blocked(), "still blocked at 14.99 s")
	c.tick(0.02)
	ok(not c.blocked(), "free at 15.01 s")
	var b = Engagement.new()
	b.end_duel(true)
	ok(near(b.break_cooldown(), BREAK_CD), "a BREAK OFF costs 25 s",
		"%.1f" % b.break_cooldown())
	ok(near(b.duel_cooldown(), DUEL_CD), "and still carries the 15 s of any ending")
	b.tick(DUEL_CD + 0.5)
	ok(b.blocked(), "the 15 s clock is out but the 25 s one is not")
	ok(not b.begin_telegraph("pirate"), "and she will not ask for a fight inside it")
	b.tick(BREAK_CD)
	ok(not b.blocked(), "after 25 s she is free to come back")
	b.reset()
	ok(not b.blocked() and not b.telegraphing(), "reset() hands back a clean slate")

	# --- the outgun sentence
	ok(g.outgunned(13, 4), "13 guns against 4 is much stronger")
	ok(g.outgunned(7, 4), "7 against 4 too (1.75x)")
	ok(not g.outgunned(6, 4), "exactly 1.5x is not 'much stronger'")
	ok(not g.outgunned(1, 1), "equals do not warn")
	var line: String = g.outgun_line(13, 4)
	ok(line.find("He outguns you") != -1, "the warning speaks the outgun sentence", line)
	ok(line.find("guns to") != -1, "and keeps the wording _open_duel uses", line)
	ok(line.find("13") != -1 and line.find("4") != -1, "and names both gun counts", line)
	ok(line.find("RUN") != -1, "and ends with the order to run", line)


# --------------------------------------------------------------- the wiring

func _check_sources() -> void:
	var esrc: String = FileAccess.get_file_as_string("res://scripts/ai/engagement.gd")
	var msrc: String = FileAccess.get_file_as_string("res://scripts/main.gd")
	ok(esrc.contains("const TELEGRAPH_S: float = 3.0"), "the module owns the 3 s telegraph")
	ok(esrc.contains("const NAVY_INITIATE_M: float = 180.0")
		and esrc.contains("const PIRATE_INITIATE_M: float = 220.0"),
		"and the per-faction ranges")
	ok(esrc.contains("const BREAK_COOLDOWN_S: float = 25.0")
		and esrc.contains("const DUEL_COOLDOWN_S: float = 15.0"), "and both cooldowns")
	ok(msrc.contains('preload("res://scripts/ai/engagement.gd")'), "main loads the module")
	ok(msrc.contains("_ai_engagement_step(delta)"), "and runs it every sea frame")
	ok(msrc.contains('_ai_engage.end_duel(ended == "fled")'),
		"every duel ending feeds the cooldowns", "")
	ok(msrc.contains('EngagementMod.BEARS_DOWN_LINE'), "the log line comes from the module")
	ok(msrc.contains("func _provoke("), "and there is one provocation path")
	ok(msrc.contains('"ai_telegraph": ai_duel_pending()'), "hud_state publishes the telegraph")
	ok(msrc.contains('"ai_warning": _ai_warn'), "and its warning chip text")


# --------------------------------------------------- thresholds, measured live

func _check_thresholds() -> void:
	# pirates: 220 m
	var e = _park("pirate", "sloop_a", 300.0)
	_step(4)
	ok(not main.ai_duel_pending() and not bool(e.get("approach", false)),
		"a pirate at 300 m neither warns nor bears down", "%.1f m" % _dist(e))
	e = _park("pirate", "sloop_a", APPROACH_M - 1.0)
	_step(2)
	ok(bool(e.get("approach", false)), "at 259 m she bears down")
	ok(not main.ai_duel_pending(), "but 259 m is still outside her duel range")
	e = _park("pirate", "sloop_a", PIRATE_M + 0.5)
	_step(2)
	ok(not main.ai_duel_pending(), "a pirate at 220.5 m does not start a fight",
		"%.1f m" % _dist(e))
	e = _park("pirate", "sloop_a", PIRATE_M - 0.5)
	_step(2)
	ok(main.ai_duel_pending(), "a pirate at 219.5 m does", "%.1f m" % _dist(e))
	# navy: 180 m
	e = _park("naval", "naval_cutter", NAVY_M + 0.5)
	_step(2)
	ok(not main.ai_duel_pending(), "a navy cutter at 180.5 m does not", "%.1f m" % _dist(e))
	e = _park("naval", "naval_cutter", NAVY_M - 0.5)
	_step(2)
	ok(main.ai_duel_pending(), "a navy cutter at 179.5 m does", "%.1f m" % _dist(e))
	# a pirate gets 40 m more rope than the Crown's ship
	ok(PIRATE_M - NAVY_M == 40.0, "the pirate range is 40 m deeper than the navy's",
		"%.0f m" % (PIRATE_M - NAVY_M))


# --------------------------------------------------- the frame loop, end to end

## A spot with water under it and no harbour within `clear` metres: the fight has to
## happen at sea, not over a port dialog.
func _open_water_from_ports(clear: float) -> Vector2:
	var base: Vector2 = main.sim.ship.pos
	for i in 32:
		var a: float = TAU * float(i) / 32.0
		for r in [300.0, 600.0, 900.0]:
			var p: Vector2 = base + Vector2(cos(a), sin(a)) * float(r)
			if main.world != null and main.world.is_land(p.x, p.y):
				continue
			var quiet: bool = true
			for port in main.ports:
				if p.distance_to(port["pos"]) < clear:
					quiet = false
					break
			if quiet:
				return p
	return base


func _check_frame_loop() -> void:
	main.sim.ship.pos = _open_water_from_ports(200.0)
	main.sim.ship.speed = 0.0
	_clear_fight()
	_reset_ai()
	var e = _spawn_only("pirate", "sloop_a", 200.0)
	_frame(1)
	ok(main._near_port.is_empty(), "the fight is being played at sea, away from any harbour",
		"%.0f m to the nearest port" % _port_dist(main.sim.ship.pos))
	ok(main.ai_duel_pending(), "the very first sea frame starts the warning")
	ok(_logs_contain("bears down - he means to fight"), "and logs it",
		str(main.log_lines.slice(0, 2)))
	_frame(59)
	ok(main.duel == null, "no screen opens while the warning runs")
	_frame(2)
	ok(main.duel != null, "and the frame loop opens the screen when it is spent")
	ok(main.combat.is_open(), "with the battle screen up")
	ok(is_same(main._duel_target, e), "against the captain who asked for it")
	main.duel.cease()
	main._combat_open(DT)
	ok(float(main.ai_cooldowns()["break"]) >= BREAK_CD - 0.5,
		"and a BREAK OFF out of that fight arms the 25 s clock",
		"%.1f" % float(main.ai_cooldowns()["break"]))
	# a harbour is not a place to start a fight in: the same captain at the same range
	_clear_fight()
	main._near_port = {"id": "port_test", "name": "Test Haven", "pos": main.sim.ship.pos}
	e = _spawn_only("pirate", "sloop_a", 150.0)
	_step(5)
	ok(not main.ai_duel_pending(), "inside a harbour she does not start one")
	main._near_port = {}
	_clear_fight()


func _port_dist(p: Vector2) -> float:
	var best: float = 1.0e12
	for port in main.ports:
		best = minf(best, p.distance_to(port["pos"]))
	return best


# ------------------------------------------------------- the 3 s telegraph

func _check_telegraph() -> void:
	var e = _park("pirate", "sloop_a", 200.0)
	_step(1)
	ok(main.ai_duel_pending(), "she warns at 200 m")
	ok(near(main.ai_telegraph_s(), TELEGRAPH_S, 0.0001), "with a full 3.0 s on the clock",
		"%.3f" % main.ai_telegraph_s())
	ok(main.duel == null, "and no duel is open on the first warning frame")
	ok(_logs_contain("bears down - he means to fight"), "the log says he means to fight",
		str(main.log_lines.slice(0, 2)))
	ok(_logs_contain(String(e.get("name", ""))), "and names her")
	ok(bool(e.get("approach", false)), "and she bears down")
	# nothing may open during the window: 2.9 s of frames, then one more
	_step(58)
	ok(main.ai_telegraph_s() > 0.0, "at 2.9 s the warning is still up",
		"%.3f" % main.ai_telegraph_s())
	ok(main.duel == null and not main.combat.is_open(),
		"and NO duel has opened during the telegraph")
	_step(3)
	ok(main.duel != null, "at 3.0 s the duel opens on her own")
	ok(main.combat.is_open(), "and the side screen is up")
	ok(is_same(main._duel_target, e), "against the captain who warned")
	ok(not main.ai_duel_pending(), "and the warning is spent")
	if main.duel != null:
		ok(absf(float(main.duel.state().get("range", 0.0)) - 200.0) < 0.5,
			"at the range she closed to", "%.1f m" % float(main.duel.state().get("range", 0.0)))
	# a warning whose captain sinks mid-window does not pay out a duel
	var f = _park("pirate", "sloop_a", 200.0)
	_step(1)
	f["dead"] = true
	_step(70)
	ok(main.duel == null and not main.ai_duel_pending(),
		"a warning over a sunken hull opens nothing")


# -------------------------------------------------------- what the HUD shows

func _check_hud_chip() -> void:
	# a provoked fisher draws level with the skiff's single gun, so the chip is the
	# plain "he means to fight" line rather than the outgun sentence
	var m = _park("merchant", "fisher", 120.0)
	main._provoke(m)
	_step(1)
	main._update_tip()
	var st: Dictionary = main.hud_state()
	ok(bool(st.get("ai_telegraph", false)), "hud_state publishes the telegraph flag")
	ok(float(st.get("ai_telegraph_s", 0.0)) > 0.0, "and the seconds left of it",
		"%.2f" % float(st.get("ai_telegraph_s", 0.0)))
	ok(String(st.get("ai_warning", "")) != "", "and the chip text",
		String(st.get("ai_warning", "")))
	ok(String(st.get("tip", "")) != "", "the HUD's own warning chip is fed by it",
		String(st.get("tip", "")))
	ok(String(st.get("tip", "")) == String(st.get("ai_warning", "")),
		"and it carries exactly that line", String(st.get("tip", "")))
	ok(String(st.get("tip", "")).find("bears down") != -1,
		"the chip says she means to fight", String(st.get("tip", "")))
	ok(float(st.get("ai_duel_cd", -1.0)) == 0.0 and float(st.get("ai_break_cd", -1.0)) == 0.0,
		"with both cooldowns clear", str(ai_cd(st)))
	# the chip is a warning, not a new panel: hud.gd already draws hud_state()["tip"]
	var hsrc: String = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	ok(hsrc.contains('st.get("tip"'), "the HUD draws that chip from hud_state()[\"tip\"]")
	# and it goes away with the warning
	_step(70)
	main._update_tip()
	ok(String(main.hud_state().get("tip", "")) == "" or main.duel != null,
		"the chip does not outlive the warning")
	_clear_fight()


func ai_cd(st: Dictionary) -> String:
	return "duel=%.1f break=%.1f" % [float(st.get("ai_duel_cd", 0.0)), float(st.get("ai_break_cd", 0.0))]


# ------------------------------------------------------- one duel at a time

func _check_one_at_a_time() -> void:
	var a = _park("pirate", "sloop_a", 190.0)
	var b = _spawn_extra("pirate", "sloop_a", 210.0)
	_step(1)
	ok(main.ai_duel_pending(), "with two hostiles inside 220 m one warns")
	ok(_count_logs("bears down") == 1, "and exactly one log line says so",
		"%d" % _count_logs("bears down"))
	ok(is_same(main._ai_engage_target, a), "the closer one gets the fight",
		"%.1f vs %.1f" % [_dist(a), _dist(b)])
	ok(not is_same(main._ai_engage_target, b), "the second captain gets no warning of her own")
	ok(bool(b.get("approach", false)), "though she bears down as well — one warns, both close")
	_step(60)
	ok(main.duel != null, "and one duel opens")
	ok(_count_logs("bears down") == 1, "still only one warning in the log")
	ok(not main.ai_duel_pending(), "nothing is left warning under the screen")
	# a second hostile may not stack another duel on the open one
	_step(20)
	ok(main.duel != null, "the open duel is still the only one")
	ok(not main.ai_duel_pending(), "and the other captain stays quiet")
	_clear_fight()


## Steer the player away from `e` for `frames` steps at `kn`, so the range really
## opens instead of a test asserting a speed that never becomes a distance.
func _run_away(e, frames: int, kn: float, dt: float = DT) -> void:
	for i in frames:
		var away: Vector2 = (main.sim.ship.pos - (e as Dictionary).sim.ship.pos)
		if away.length_squared() < 0.0001:
			away = Vector2.RIGHT
		main.sim.ship.pos += away.normalized() * kn * dt
		main.sim.ship.heading = 0.0
		main._ai_engagement_step(dt)


# --------------------------------------------------------- running away works

func _check_running_away() -> void:
	# outrun her: she gives up at 320 m
	var e = _park("pirate", "sloop_a", GIVE_UP_M)
	e["approach"] = true
	main.sim.ship.speed = 12.0
	_run_away(e, 1, 12.0)
	ok(not bool(e.get("approach", false)), "outrun at 320 m she stops closing in")
	ok(_logs_contain(Engagement.FALL_OFF_LINE), "and the log says she falls off",
		str(main.log_lines.slice(0, 1)))
	# short of that she is still chasing
	e = _park("pirate", "sloop_a", GIVE_UP_M - 4.0)
	e["approach"] = true
	main.sim.ship.speed = 12.0
	_run_away(e, 1, 12.0)
	ok(bool(e.get("approach", false)), "at 315 m, still inside the chase, she keeps coming")
	ok(not _logs_contain(Engagement.FALL_OFF_LINE), "and has not fallen off")
	# inside her own range but clearly outrun: no duel, however long she chases
	e = _park("pirate", "sloop_a", 150.0)
	main.sim.ship.speed = 12.0
	_run_away(e, 20, 12.0)
	ok(not main.ai_duel_pending(), "clearly faster and pulling away: she never starts a fight")
	ok(main.duel == null, "and no screen opens")
	ok(bool(e.get("approach", false)), "she keeps following, but she does not pick it")
	# the same range with a player who is stopped: she takes the chance
	main.sim.ship.speed = 0.0
	_step(2)
	ok(main.ai_duel_pending(), "a stopped player is a player she fights")
	# and with a player who is turning: she cuts the corner
	_clear_fight()
	e = _park("pirate", "sloop_a", 150.0)
	main.sim.ship.speed = 12.0
	main.sim.ship.heading = 0.0
	main._ai_prev_heading = 0.0
	_run_away(e, 1, 12.0)
	ok(not main.ai_duel_pending(), "not while she is running straight")
	main.sim.ship.heading = 0.6
	main.sim.ship.speed = 12.0
	_step(1)
	ok(main.ai_duel_pending(), "but a player turning gives the chase back")
	# a faster hostile never falls off, however far she is
	e = _park("pirate", "sloop_b", GIVE_UP_M)
	e["approach"] = true
	main.sim.ship.speed = 3.0
	_run_away(e, 1, 3.0)
	ok(bool(e.get("approach", false)), "a faster hull keeps the chase at 320 m")
	_clear_fight()


# ------------------------------------------------------ merchants retaliate

func _check_merchant() -> void:
	var m = _park("merchant", "fisher", 60.0)
	_step(10)
	ok(not main.ai_duel_pending(), "a neutral merchant alongside does not start a fight")
	ok(not bool(m.get("approach", false)), "and does not bear down")
	ok(not _logs_contain("bears down"), "the log stays quiet")
	# provoke her the way the game does: the player opens the action on her
	_clear_fight()
	m = _park("merchant", "fisher", 120.0)
	main._open_duel(m)
	ok(bool(m.get("provoked", false)), "opening the action on a merchant provokes her")
	ok(main.duel != null, "and the player's fight opens as usual")
	main.duel = null
	main.combat.close()
	_step(2)
	ok(main.ai_duel_pending(), "from then on she comes for the player herself")
	ok(main._ai_engage.threshold_for(String(m.get("kind", ""))) == MERCHANT_M,
		"at the merchant's own 200 m", "")
	# the same ship before that first shot was fired: nothing
	_clear_fight()
	m = _park("merchant", "fisher", 120.0)
	ok(not bool(m.get("provoked", false)), "a fresh merchant is unprovoked")
	_step(10)
	ok(not main.ai_duel_pending(), "and stays a prize, not a brawler")
	_clear_fight()


# --------------------------------------------------- "he outguns you N to M"

func _check_outgunned() -> void:
	var mine: int = main._ai_gun_count(main.sim.ship)
	var e = _park("naval", "naval_cutter", NAVY_M - 5.0)
	var theirs: int = main._ai_gun_count((e as Dictionary).sim.ship)
	ok(theirs > mine, "the cutter outguns the starting skiff", "%d to %d" % [theirs, mine])
	_step(1)
	ok(main.ai_duel_pending(), "and she warns")
	var line: String = main.ai_warning()
	ok(line.find("He outguns you") != -1, "the warning names the gunnery", line)
	ok(line.find("%d guns to %d" % [theirs, mine]) != -1, "with both counts", line)
	ok(line.find("RUN") != -1, "and the order to run", line)
	ok(_logs_contain("He outguns you %d guns to %d" % [theirs, mine]),
		"the same sentence is in the log", line)
	# once the screen opens, _open_duel speaks the same words
	_step(60)
	ok(main.duel != null, "and the fight opens")
	var open_line: String = ""
	for l in main.log_lines:
		if String(l).find("He outguns you %d guns to %d — BREAK OFF" % [theirs, mine]) != -1:
			open_line = String(l)
	ok(open_line.find("BREAK OFF") != -1, "_open_duel keeps its own tail on the same sentence",
		open_line)
	if main.duel != null:
		var bg: Dictionary = main.duel.broadside("them")
		ok(int(bg.get("guns", 0)) == theirs, "and the count is the guns the screen reports",
			"%d vs %d" % [int(bg.get("guns", 0)), theirs])
	# an even fight gets no such line
	_clear_fight()
	var m = _park("merchant", "fisher", 120.0)
	main._provoke(m)
	var mg: int = main._ai_gun_count((m as Dictionary).sim.ship)
	ok(mg <= mine, "a provoked fisher does not outgun a skiff", "%d to %d" % [mg, mine])
	_step(2)
	ok(main.ai_duel_pending(), "she still comes")
	ok(main.ai_warning().find("outguns") == -1, "but without the outgun warning",
		main.ai_warning())
	ok(main.ai_warning().find("bears down") != -1, "the plain bears-down chip instead",
		main.ai_warning())
	_clear_fight()


# ------------------------------------------------------------- the cooldowns

func _check_cooldowns() -> void:
	# 25 s after a BREAK OFF
	var e = _park("pirate", "sloop_a", 190.0)
	_step(1)
	_step(60)
	ok(main.duel != null, "a fight is open to break off")
	main.duel.cease()
	main._combat_open(DT)
	ok(main.duel == null, "and it is closed")
	ok(near(main.ai_cooldowns()["break"], BREAK_CD), "the BREAK OFF clock is 25 s",
		"%.1f" % float(main.ai_cooldowns()["break"]))
	ok(near(main.ai_cooldowns()["duel"], DUEL_CD), "and the ending clock 15 s")
	# she is placed back in range by hand: the cooldown alone must refuse her
	main.log_lines.clear()
	e["sim"].ship.pos = main.sim.ship.pos + Vector2(190.0, 0.0)
	_step(20)
	ok(not main.ai_duel_pending(), "back inside 190 m, 25 s is not up yet: no warning")
	_step(23, 1.0)
	ok(not main.ai_duel_pending(), "still nothing 24 s into the chase")
	_step(3, 1.0)
	ok(main.ai_duel_pending(), "and she comes back once the 25 s have run")
	_clear_fight()

	# 15 s after a fight that ran its course
	e = _park("pirate", "sloop_a", 190.0)
	_step(1)
	_step(60)
	ok(main.duel != null, "a second fight is open")
	main._finish_duel("win")
	ok(main.duel == null, "and finished")
	ok(near(main.ai_cooldowns()["duel"], DUEL_CD), "the ending clock is 15 s",
		"%.1f" % float(main.ai_cooldowns()["duel"]))
	ok(main.ai_cooldowns()["break"] <= 0.0, "and the BREAK OFF clock is still clear")
	main.log_lines.clear()
	var f = _spawn_only("pirate", "sloop_a", 150.0)
	_step(10)
	ok(not main.ai_duel_pending(), "15 s after a fight she does not start another")
	_step(14, 1.0)
	ok(not main.ai_duel_pending(), "still nothing at 14 s")
	_step(2, 1.0)
	ok(main.ai_duel_pending(), "and she does at 16 s")
	ok(f != null, "against the fresh hull")
	_clear_fight()


# ---------------------------------------------------------- determinism

func _check_determinism() -> void:
	# the module: same state, same dt sequence, same verdicts
	var seq: Array = [0.016, 0.05, 0.033, 0.05, 0.016, 0.05, 0.05, 0.05, 0.016]
	var out_a: Array = _run_module_replay(seq)
	var out_b: Array = _run_module_replay(seq)
	ok(str(out_a) == str(out_b), "the module replays a fixed dt sequence identically",
		"%s" % str(out_a))
	ok(out_a.size() == seq.size() * 3, "and produced a verdict per step",
		"%d" % out_a.size())
	# main: same AI state, same dt sequence, same telegraph times
	var e = _park("pirate", "sloop_a", 200.0)
	var t_a: Array = []
	for i in 12:
		main._ai_engagement_step(DT)
		t_a.append(snappedf(main.ai_telegraph_s(), 0.0001))
	var w_a: String = main.ai_warning()
	_clear_fight()
	e = _park("pirate", "sloop_a", 200.0)
	var t_b: Array = []
	for i in 12:
		main._ai_engagement_step(DT)
		t_b.append(snappedf(main.ai_telegraph_s(), 0.0001))
	var w_b: String = main.ai_warning()
	ok(str(t_a) == str(t_b), "the live telegraph counts down the same way twice",
		"%s" % str(t_a))
	ok(w_a == w_b, "and says the same warning", "%s" % w_a)
	ok(near(float(t_a[0]), TELEGRAPH_S, 0.0002), "the warning starts full on the frame it opens",
		"%.3f" % float(t_a[0]))
	ok(near(float(t_a[t_a.size() - 1]), TELEGRAPH_S - DT * float(t_a.size() - 1), 0.0002),
		"and counts down exactly one dt per frame after that", "%.3f" % float(t_a[t_a.size() - 1]))
	_clear_fight()


func _run_module_replay(seq: Array) -> Array:
	var g = Engagement.new()
	var out: Array = []
	var t: float = 0.0
	for dt in seq:
		t += float(dt)
		g.tick(float(dt))
		if t > 0.15 and not g.telegraphing():
			out.append("begins")
			g.begin_telegraph("pirate")
		else:
			out.append("quiet")
		out.append(g.ready_to_open())
		out.append(snappedf(g.telegraph_left(), 0.000001))
	return out
