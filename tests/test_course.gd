extends SceneTree
## Headless tests for scripts/sea/course.gd (wave 6, section B: helm, course, route) plus the
## HUD half of the contract: the wind/helm panel, its six touch buttons, and the route
## preview helpers.
## Run: godot --headless --path . --script tests/test_course.gd

const Course = preload("res://scripts/sea/course.gd")
const WindSys = preload("res://scripts/sea/wind.gd")
const HUD = preload("res://scripts/ui/hud.gd")

const DISC_C := Vector2(300.0, 0.0)
const DISC_R := 120.0
const DT := 1.0 / 60.0
const TOUCH_MIN := 48.0
const NEW_IDS := ["course_left5", "course_left1", "course_right1", "course_right5", "auto", "set_course"]
const KEYS := ["course", "eta_s", "off_course", "steer", "vmg"]
const POINTS := ["in_irons", "close_hauled", "beam_reach", "broad_reach", "running"]

var passes: int = 0
var fails: int = 0


## A stand-in for main.gd: the HUD only reads hud_state(), so the whole draw path can be
## exercised headless with a realistic state, route and wind.
class HudStateStub:
	func hud_state() -> Dictionary:
		return {
			"gold": 120, "renown": 40, "title": "Deckhand", "crew": 8, "crew_max": 12,
			"hull": 100.0, "hull_max": 140.0, "sail_hp": 1.0, "water": 0.02, "leaks": 1,
			"pumpers": 0, "ship_name": "Black Wake", "ship_class": "Sloop",
			"region": "Welche See", "danger": 0.3,
			"blips": [
				{"p": Vector2.ZERO, "c": Color(0.9, 0.95, 0.9), "r": 3.0, "tri": true, "hdg": 1.1, "len": 16.0},
				{"p": Vector2(0.4, -0.3), "c": Color(0.85, 0.3, 0.25), "r": 4.0, "tri": true, "hdg": 2.4, "len": 22.0}
			],
			"wind": {"dir": Vector2(0.4, 0.9), "speed": 8.0},
			"point": "close_hauled", "speed": 4.0, "course_on": true, "course": "NE 63°",
			"heading": 1.1, "course_deg": 63.0, "eta_s": 240.0, "vmg": 3.6,
			"target_dist": 900.0,
			"route": {"points": [Vector2(640, 400), Vector2(700, 380), Vector2(760, 430)],
				"rel": [Vector2.ZERO, Vector2(0.2, -0.1), Vector2(0.4, 0.05)]},
			"log": ["the helm holds NE 63°"], "prompt": "", "in_combat": false
		}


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
		var shown: Array = errs.slice(0, 4)
		ok(false, name, "errors=%d %s %s" % [errs.size(), str(shown), extra])


func near(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps


func wrap_deg(a: float) -> float:
	return fposmod(a + 180.0, 360.0) - 180.0


func _is_disc(p: Vector2) -> bool:
	return p.distance_to(DISC_C) < DISC_R


func _is_land_far(p: Vector2) -> bool:
	return p.distance_to(Vector2(600.0, 0.0)) < DISC_R


func _off_wind_deg(heading_rad: float, w: Vector2) -> float:
	var hv := Vector2(sin(heading_rad), -cos(heading_rad))
	return rad_to_deg(absf((-w.normalized()).angle_to(hv)))


func _run() -> void:
	var c = Course.new(null)
	_test_module_rules()
	_test_defaults(c)
	_test_target(c)
	_test_manual_course(c)
	_test_sail(c)
	_test_autopilot_flag(c)
	_test_step_shape(c)
	_test_steer_limits(c)
	_test_eta(c)
	_test_off_course(c)
	_test_convergence()
	_test_in_irons()
	_test_best_heading()
	_test_point_of_sail(c)
	_test_route()
	_test_route_limits()
	_test_junk_safety(c)
	_test_wind_integration()
	await _test_hud()
	await _test_hud_draw()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# --------------------------------------------------------------------------- module rules

func _test_module_rules() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/sea/course.gd")
	ok(src != "", "course.gd source readable")
	ok(src.begins_with("extends RefCounted"), "course.gd extends RefCounted")
	var decl_errs: Array = []
	var decl_re := RegEx.new()
	decl_re.compile("(?m)^\\s*class_name\\s+")
	if decl_re.search(src) != null:
		decl_errs.append("class_name")
	if src.find("print(") != -1:
		decl_errs.append("print()")
	ok_list(decl_errs, "course.gd has no class_name and no print()")
	var hits: Array = []
	for token in ["DB.", "Game.", "Bus.", "Save.", "get_node(", "randi(", "randf("]:
		if src.find(token) != -1:
			hits.append(token)
	ok_list(hits, "course.gd touches no autoloads, no nodes and no global RNG")
	var missing: Array = []
	for m in ["_init", "set_target", "clear_target", "target", "has_target", "set_course_deg",
			"nudge_course", "course_deg", "autopilot", "set_autopilot", "set_sail", "sail",
			"step", "route_points", "best_heading", "point_of_sail"]:
		if src.find("func " + m + "(") == -1:
			missing.append(m)
	ok_list(missing, "course.gd exposes the whole frozen API")


# ---------------------------------------------------------------------------------- defaults

func _test_defaults(c) -> void:
	ok(not c.has_target(), "a new Course has no target")
	ok((c.target() as Vector2).is_zero_approx(), "target() is the origin with no target")
	ok(near(c.course_deg(), 0.0), "course_deg() starts at 0", str(c.course_deg()))
	ok(c.autopilot() == false, "the autopilot starts off")
	ok(near(c.sail(), 1.0), "the sails start full")


func _test_target(c) -> void:
	c.set_target(Vector2(820.0, -410.0))
	ok(c.has_target(), "set_target() arms a target")
	ok((c.target() as Vector2).is_equal_approx(Vector2(820.0, -410.0)), "target() returns it back")
	c.step(0.016, Vector2.ZERO, 0.0, 4.0)
	ok(near(c.course_deg(), 63.435, 0.01), "course_deg() is the bearing to the target",
		"%.3f" % c.course_deg())
	# releasing the target keeps the helm where it was, so it cannot snap
	var held: float = c.course_deg()
	c.clear_target()
	ok(not c.has_target(), "clear_target() drops the target")
	ok(near(c.course_deg(), held, 0.01), "clear_target() holds the bearing it released",
		"%.2f -> %.2f" % [held, c.course_deg()])
	var nan_c = Course.new(null)
	nan_c.set_target(Vector2(NAN, 10.0))
	ok(not nan_c.has_target(), "set_target() refuses a non-finite position")


func _test_manual_course(c) -> void:
	c.set_target(Vector2(500.0, 0.0))
	c.set_course_deg(137.5)
	ok(near(c.course_deg(), 137.5, 0.001), "set_course_deg() sets the compass course",
		"%.3f" % c.course_deg())
	ok(not c.has_target(), "set_course_deg() clears the target")
	c.set_course_deg(370.0)
	ok(near(c.course_deg(), 10.0, 0.001), "set_course_deg() wraps past 360")
	c.set_course_deg(-10.0)
	ok(near(c.course_deg(), 350.0, 0.001), "set_course_deg() wraps below 0")
	c.set_course_deg(100.0)
	c.nudge_course(5.0)
	ok(near(c.course_deg(), 105.0, 0.001), "nudge_course(+5) turns to starboard")
	c.nudge_course(-10.0)
	ok(near(c.course_deg(), 95.0, 0.001), "nudge_course(-10) turns to port")
	# nudging off a target keeps the bearing being steered, then drops the target
	c.set_target(Vector2(0.0, -1000.0))
	c.step(0.016, Vector2.ZERO, 0.0, 4.0)
	c.nudge_course(3.0)
	ok(near(c.course_deg(), 3.0, 0.01), "nudge_course() continues from the target bearing",
		"%.3f" % c.course_deg())
	ok(not c.has_target(), "nudge_course() also takes the target away")
	c.clear_target()


func _test_sail(c) -> void:
	c.set_sail(2.0)
	ok(near(c.sail(), 1.0), "set_sail() clamps above 1")
	c.set_sail(-4.0)
	ok(near(c.sail(), 0.0), "set_sail() clamps below 0")
	c.set_sail(0.35)
	ok(near(c.sail(), 0.35), "set_sail() keeps a legal trim")
	c.set_sail(1.0)


func _test_autopilot_flag(c) -> void:
	c.set_autopilot(true)
	ok(c.autopilot(), "set_autopilot(true) arms the helm")
	c.set_autopilot(false)
	ok(not c.autopilot(), "set_autopilot(false) frees the helm")


func _test_step_shape(c) -> void:
	c.set_autopilot(true)
	c.set_target(Vector2(400.0, -300.0))
	var r: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 5.0)
	var missing: Array = []
	for k in KEYS:
		if not r.has(k):
			missing.append(k)
	ok_list(missing, "step() returns steer, course, eta_s, vmg and off_course")
	ok(r.size() == KEYS.size(), "step() returns exactly the five contract keys", str(r.keys()))
	ok(typeof(r["steer"]) == TYPE_FLOAT, "steer is a float")
	ok(typeof(r["course"]) == TYPE_FLOAT, "course is a float")
	ok(typeof(r["eta_s"]) == TYPE_FLOAT and typeof(r["vmg"]) == TYPE_FLOAT
		and typeof(r["off_course"]) == TYPE_FLOAT, "eta_s, vmg and off_course are floats")
	ok(is_finite(float(r["eta_s"])) and is_finite(float(r["vmg"]))
		and is_finite(float(r["off_course"])) and is_finite(float(r["steer"])),
		"step() never returns a non-finite number")


# ------------------------------------------------------------------------------ helm output

func _test_steer_limits(c) -> void:
	c.set_autopilot(true)
	c.clear_target()
	c.set_course_deg(90.0)
	var worst: float = 0.0
	for i in 72:
		var hdg: float = deg_to_rad(float(i) * 5.0)
		var r: Dictionary = c.step(DT, Vector2(10.0 * float(i), 0.0), hdg, 6.0)
		worst = maxf(worst, absf(float(r["steer"])))
	ok(worst <= 0.35 + 0.000001, "|steer| never exceeds 0.35 rad/s", "max=%.4f" % worst)
	c.set_autopilot(false)
	var r_off: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 6.0)
	ok(near(float(r_off["steer"]), 0.0), "steer is 0 while the autopilot is off (the player has the helm)")
	# signs: the course to starboard steers positive, to port negative
	c.set_autopilot(true)
	c.set_course_deg(90.0)
	var r_stb: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 6.0)
	ok(float(r_stb["steer"]) > 0.0, "a course to starboard steers positive", str(r_stb["steer"]))
	c.set_course_deg(270.0)
	var r_pt: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 6.0)
	ok(float(r_pt["steer"]) < 0.0, "a course to port steers negative", str(r_pt["steer"]))
	c.clear_target()


func _test_eta(c) -> void:
	c.clear_target()
	c.set_sail(1.0)
	c.set_target(Vector2(1000.0, 0.0))
	var r: Dictionary = c.step(DT, Vector2.ZERO, deg_to_rad(90.0), 10.0)
	var want: float = 1000.0 / (10.0 * Course.KN_MS)
	ok(near(float(r["eta_s"]), want, 0.5), "ETA is distance over speed (1000 m at 10 kn)",
		"%.1f vs %.1f" % [float(r["eta_s"]), want])
	var r2: Dictionary = c.step(DT, Vector2(1000.0, 0.0), deg_to_rad(90.0), 10.0)
	ok(near(float(r2["eta_s"]), 0.0), "ETA is 0 inside the arrival radius")
	c.set_target(Vector2(2000.0, 0.0))
	var r3: Dictionary = c.step(DT, Vector2.ZERO, deg_to_rad(90.0), 10.0)
	ok(near(float(r3["eta_s"]), 2.0 * want, 1.0), "twice the distance gives twice the ETA")
	var r4: Dictionary = c.step(DT, Vector2.ZERO, deg_to_rad(90.0), 5.0)
	ok(near(float(r4["eta_s"]), 2.0 * float(r3["eta_s"]), 1.0), "half the speed gives twice the ETA")
	c.set_sail(0.0)
	var r5: Dictionary = c.step(DT, Vector2.ZERO, deg_to_rad(90.0), 10.0)
	ok(float(r5["eta_s"]) > float(r3["eta_s"]), "a furled sail lengthens the ETA",
		"%.1f > %.1f" % [float(r5["eta_s"]), float(r3["eta_s"])])
	c.set_sail(1.0)
	c.clear_target()
	var r6: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 10.0)
	ok(near(float(r6["eta_s"]), -1.0), "no target means no ETA estimate", str(r6["eta_s"]))
	c.set_target(Vector2(5000.0, 0.0))
	var r7: Dictionary = c.step(DT, Vector2.ZERO, deg_to_rad(90.0), 0.0)
	ok(near(float(r7["eta_s"]), -1.0), "a stopped ship has no ETA estimate")
	c.clear_target()


func _test_off_course(c) -> void:
	c.clear_target()
	c.set_target(Vector2(1000.0, 0.0))
	var east: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 5.0)
	ok(near(float(east["off_course"]), PI * 0.5, 0.001), "a target to starboard gives +pi/2",
		"%.4f" % float(east["off_course"]))
	c.set_target(Vector2(-1000.0, 0.0))
	var west: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 5.0)
	ok(near(float(west["off_course"]), -PI * 0.5, 0.001), "a target to port gives -pi/2",
		"%.4f" % float(west["off_course"]))
	c.set_target(Vector2(0.0, -1000.0))
	var on: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 5.0)
	ok(absf(float(on["off_course"])) < 0.001, "on course the error is 0")
	ok(near(float(on["vmg"]), 5.0, 0.001), "on course VMG equals speed through the water",
		"%.3f" % float(on["vmg"]))
	c.clear_target()
	c.set_course_deg(180.0)
	var held: Dictionary = c.step(DT, Vector2.ZERO, deg_to_rad(170.0), 5.0)
	ok(near(float(held["off_course"]), deg_to_rad(10.0), 0.001),
		"off_course also measures the held manual course", "%.2f" % rad_to_deg(float(held["off_course"])))


# --------------------------------------------------------------------------- autopilot runs

func _run_helm(c, target: Vector2, heading: float, speed_kn: float, seconds: float) -> Dictionary:
	c.set_target(target)
	c.set_autopilot(true)
	var pos := Vector2.ZERO
	var hdg: float = heading
	var r: Dictionary = {}
	for i in int(round(seconds / DT)):
		r = c.step(DT, pos, hdg, speed_kn)
		hdg = wrapf(hdg + float(r["steer"]) * DT, -PI, PI)
		pos += Vector2(sin(hdg), -cos(hdg)) * speed_kn * Course.KN_MS * DT
	r["_pos"] = pos
	r["_hdg"] = hdg
	return r


func _test_convergence() -> void:
	var c = Course.new(null)
	var r: Dictionary = _run_helm(c, Vector2(600.0, -520.0), 0.0, 5.0, 30.0)
	ok(absf(float(r["off_course"])) < deg_to_rad(2.0), "autopilot converges within 2 deg in 30 s",
		"%.3f deg" % rad_to_deg(float(r["off_course"])))
	var bearing: float = rad_to_deg(atan2(600.0, 520.0))
	ok(absf(wrap_deg(rad_to_deg(float(r["_hdg"])) - bearing)) < 2.0,
		"the converged heading is the bearing to the target",
		"%.2f vs %.2f" % [rad_to_deg(float(r["_hdg"])), bearing])
	var c2 = Course.new(null)
	var r2: Dictionary = _run_helm(c2, Vector2(600.0, -520.0), 0.0, 5.0, 30.0)
	ok(near(float(r["_hdg"]), float(r2["_hdg"]), 0.0000001),
		"the autopilot is deterministic for the same input sequence",
		"%.9f" % float(r["_hdg"]))
	# a held course with no target is also flown to
	var c3 = Course.new(null)
	c3.set_course_deg(215.0)
	c3.set_autopilot(true)
	var hdg: float = deg_to_rad(180.0)
	for i in 1200:
		var s: Dictionary = c3.step(DT, Vector2.ZERO, hdg, 5.0)
		hdg = wrapf(hdg + float(s["steer"]) * DT, -PI, PI)
	ok(absf(wrap_deg(rad_to_deg(hdg) - 215.0)) < 2.0, "the helm holds a manual course within 2 deg",
		"%.2f" % rad_to_deg(hdg))
	c3.set_autopilot(false)
	var s2: Dictionary = c3.step(DT, Vector2.ZERO, hdg, 5.0)
	ok(near(float(s2["steer"]), 0.0), "freeing the helm stops the steering command")


func _test_in_irons() -> void:
	# wind from the north, target due north: the ship cannot point there and must tack
	var c = Course.new({"dir": Vector2(0.0, 1.0), "speed": 9.0}, Callable())
	var r: Dictionary = _run_helm(c, Vector2(0.0, -900.0), deg_to_rad(170.0), 5.0, 30.0)
	var course_off: float = absf(wrap_deg(rad_to_deg(float(r["course"]))))
	ok(course_off >= 35.0, "the helm refuses to steer into the eye of the wind",
		"%.2f deg off the wind" % course_off)
	ok(absf(float(r["off_course"])) < deg_to_rad(2.0), "and settles on a tack within 2 deg",
		"%.2f deg" % rad_to_deg(float(r["off_course"])))
	ok(absf(wrap_deg(rad_to_deg(float(r["_hdg"])) - rad_to_deg(float(r["course"])))) < 3.0,
		"the ship is actually sailing the tack the helm picked")
	# a wind from the east, target east: the tack must be the one nearer the target
	var c2 = Course.new({"dir": Vector2(-1.0, 0.0), "speed": 9.0}, Callable())
	c2.set_target(Vector2(900.0, 0.0))
	var r2: Dictionary = c2.step(DT, Vector2.ZERO, deg_to_rad(90.0), 5.0)
	var course2: float = rad_to_deg(float(r2["course"]))
	ok(course2 > 100.0 and course2 < 140.0, "a target dead upwind picks the nearer tack",
		"%.2f deg" % course2)
	c2.clear_target()


func _test_best_heading() -> void:
	var c = Course.new(null)
	c.set_course_deg(0.0)
	var cone_errs: Array = []
	for i in 72:
		var wd := Vector2(sin(deg_to_rad(float(i) * 5.0)), -cos(deg_to_rad(float(i) * 5.0)))
		for ws in [0.0, 2.0, 4.0, 8.0, 12.0, 20.0, 30.0]:
			var bh: float = c.best_heading(ws, wd)
			if bh < 0.0 or bh >= 360.0:
				cone_errs.append("out of range %.3f" % bh)
				continue
			var hv := Vector2(sin(deg_to_rad(bh)), -cos(deg_to_rad(bh)))
			var off: float = rad_to_deg(absf((-wd).angle_to(hv)))
			if off < 34.99:
				cone_errs.append("wind %d ws %.0f -> %.1f deg off" % [i * 5, ws, off])
	ok_list(cone_errs, "best_heading() is never within 35 deg of the wind, for 504 wind states")
	c.set_target(Vector2(0.0, -1000.0))
	var up: float = c.best_heading(8.0, Vector2(0.0, 1.0))
	ok(near(up, 42.0, 1.6), "an upwind target is sailed on a 42 deg tack", "%.1f" % up)
	c.set_course_deg(0.0)
	c.set_target(Vector2(100.0, -995.0))
	var up_e: float = c.best_heading(8.0, Vector2(0.0, 1.0))
	ok(near(up_e, 42.0, 1.6), "with the mark just east of the wind the starboard tack wins",
		"%.1f" % up_e)
	c.set_course_deg(0.0)
	c.set_target(Vector2(-100.0, -995.0))
	var up_w: float = c.best_heading(8.0, Vector2(0.0, 1.0))
	ok(near(up_w, 318.0, 1.6), "with the mark west of the wind the port tack wins", "%.1f" % up_w)
	c.set_course_deg(0.0)
	c.set_target(Vector2(0.0, 1000.0))
	var down: float = c.best_heading(8.0, Vector2(0.0, 1.0))
	var down_hv := Vector2(sin(deg_to_rad(down)), -cos(deg_to_rad(down)))
	var down_off: float = rad_to_deg(absf((Vector2(0.0, -1.0)).angle_to(down_hv)))
	ok(near(down_off, 150.0, 1.6), "a target dead downwind is fetched on a broad reach",
		"%.1f deg off the wind" % down_off)
	c.clear_target()
	var no_target: float = c.best_heading(8.0, Vector2(0.0, 1.0))
	var beam_hv := Vector2(sin(deg_to_rad(no_target)), -cos(deg_to_rad(no_target)))
	var beam_off: float = rad_to_deg(absf((Vector2(0.0, -1.0)).angle_to(beam_hv)))
	ok(near(beam_off, 90.0, 0.1), "with no target the fastest point of sail is a beam reach",
		"%.1f deg off the wind" % beam_off)
	var last: float = -1.0
	var stable: bool = true
	for i in 12:
		var bh2: float = c.best_heading(float(i), Vector2(0.4, 0.9))
		if last >= 0.0 and bh2 != last:
			stable = false
		last = bh2
	ok(stable, "best_heading() is deterministic and independent of the call order")
	c.set_target(Vector2(0.0, -1000.0))
	var heavy: float = c.best_heading(24.0, Vector2(0.0, 1.0))
	var light: float = c.best_heading(1.0, Vector2(0.0, 1.0))
	ok(heavy > light, "a fresh breeze pinches less than a calm", "%.1f > %.1f" % [heavy, light])
	c.clear_target()


func _test_point_of_sail(c) -> void:
	var w := Vector2(0.0, 1.0)     # blows toward south, so it comes from the north
	ok(c.point_of_sail(0.0, w) == "in_irons", "heading into the wind is in_irons")
	ok(c.point_of_sail(deg_to_rad(45.0), w) == "close_hauled", "45 deg off the wind is close_hauled")
	ok(c.point_of_sail(deg_to_rad(90.0), w) == "beam_reach", "90 deg off the wind is beam_reach")
	ok(c.point_of_sail(deg_to_rad(130.0), w) == "broad_reach", "130 deg off the wind is broad_reach")
	ok(c.point_of_sail(deg_to_rad(180.0), w) == "running", "180 deg off the wind is running")
	var seen: Dictionary = {}
	for i in 360:
		var name: String = c.point_of_sail(deg_to_rad(float(i)), w)
		if not POINTS.has(name):
			seen["bad"] = name
		seen[name] = true
	ok(seen.has("bad") == false, "point_of_sail() only ever returns the five frozen labels",
		str(seen.keys()))
	var all: bool = true
	for p in POINTS:
		if not seen.has(p):
			all = false
	ok(all, "every one of the five labels is reachable on the circle")
	ok(c.point_of_sail(deg_to_rad(90.0), Vector2.ZERO) == "beam_reach",
		"a dead wind vector degrades to beam_reach instead of failing")
	ok(c.point_of_sail(NAN, w) == "in_irons", "a non-finite heading is folded, not thrown")


# ----------------------------------------------------------------------------------- routes

func _seg_clear(a: Vector2, b: Vector2, probe: Callable) -> bool:
	var n: int = maxi(2, int(ceil(a.distance_to(b) / 5.0)))
	for i in range(1, n + 1):
		var p: Vector2 = a.lerp(b, float(i) / float(n))
		if bool(probe.call(p)):
			return false
	return true


func _test_route() -> void:
	var open_sea = Course.new(null, Callable())
	ok((open_sea.route_points(Vector2.ZERO) as Array).is_empty(), "no target means no route preview")
	open_sea.set_target(Vector2(600.0, 0.0))
	var straight: Array = open_sea.route_points(Vector2.ZERO)
	ok(straight.size() == 2, "an open leg is a straight two-point route", str(straight.size()))
	ok((straight[1] as Vector2).is_equal_approx(Vector2(600.0, 0.0)), "the route ends on the target")
	ok(not open_sea._is_land(straight[0] as Vector2) and not open_sea._is_land(straight[1] as Vector2),
		"a two-point route starts and ends in open water")
	var again: Array = open_sea.route_points(Vector2.ZERO)
	ok(again.size() == straight.size() and (again[1] as Vector2).is_equal_approx(straight[1] as Vector2),
		"route_points() is deterministic")
	# an island square on the leg: the route has to jog round it
	var c = Course.new(null, _is_disc)
	c.set_target(Vector2(600.0, 0.0))
	var around: Array = c.route_points(Vector2.ZERO, 24)
	ok(around.size() > 2, "a blocked leg is broken into a jog", str(around.size()))
	ok(around.size() <= 24, "the jog stays inside max_points", str(around.size()))
	ok((around[around.size() - 1] as Vector2).distance_to(Vector2(600.0, 0.0)) < 0.01,
		"the jog still finishes on the target")
	var pt_errs: Array = []
	for p in around:
		if bool(_is_disc.call(p as Vector2)):
			pt_errs.append("waypoint on land " + str(p))
	ok_list(pt_errs, "every route vertex is open water")
	var seg_errs: Array = []
	for i in range(1, around.size()):
		if not _seg_clear(around[i - 1] as Vector2, around[i] as Vector2, _is_disc):
			seg_errs.append("segment %d crosses land" % i)
	ok_list(seg_errs, "no route segment crosses land (sampled every 5 m)")
	var bulge: float = 0.0
	for p in around:
		bulge = maxf(bulge, absf((p as Vector2).y))
	ok(bulge > 100.0, "the jog really leaves the straight leg", "%.1f m off the line" % bulge)
	# the probe is what decides: without one the same leg is dead straight
	var blind = Course.new(null, Callable())
	blind.set_target(Vector2(600.0, 0.0))
	var blind_route: Array = blind.route_points(Vector2.ZERO)
	ok(blind_route.size() == 2, "no land probe means no detour", str(blind_route.size()))


func _test_route_limits() -> void:
	var c = Course.new(null, _is_disc)
	c.set_target(Vector2(600.0, 0.0))
	for cap in [2, 3, 4, 7]:
		var r: Array = c.route_points(Vector2.ZERO, cap)
		ok(r.size() <= cap, "route_points() honours max_points=%d" % cap, str(r.size()))
	var one: Array = c.route_points(Vector2.ZERO, 1)
	ok(one.size() <= 2, "a cap below 2 still returns at most 2 points", str(one.size()))
	# a destination that is itself land cannot be routed to: the straight leg is the answer
	var far = Course.new(null, _is_land_far)
	far.set_target(Vector2(600.0, 0.0))
	var blocked: Array = far.route_points(Vector2.ZERO)
	ok(blocked.size() == 2, "a target on land gets the straight leg, not a spiral",
		str(blocked.size()))
	ok((blocked[1] as Vector2).is_equal_approx(Vector2(600.0, 0.0)), "and still ends on the target")


# ------------------------------------------------------------------------------- odd inputs

func _test_junk_safety(c) -> void:
	c.clear_target()
	c.set_target(Vector2(300.0, -300.0))
	var r: Dictionary = c.step(NAN, Vector2(INF, NAN), NAN, NAN)
	var bad: Array = []
	for k in KEYS:
		if not is_finite(float(r[k])):
			bad.append(k + "=" + str(r[k]))
	ok_list(bad, "step() folds NaN dt/pos/heading/speed into finite output")
	var r2: Dictionary = c.step(-5.0, Vector2(0.0, 0.0), 0.0, 5.0)
	ok(is_finite(float(r2["eta_s"])), "a negative dt does not poison the clock", str(r2["eta_s"]))
	c.set_course_deg(NAN)
	ok(is_finite(c.course_deg()), "set_course_deg(NaN) leaves a finite course", str(c.course_deg()))
	c.set_sail(NAN)
	ok(is_finite(c.sail()), "set_sail(NaN) leaves a finite trim")
	c.set_sail(1.0)
	var r3: Array = c.route_points(Vector2(NAN, NAN), 8)
	ok(r3 is Array and r3.size() <= 8, "route_points() with a NaN origin still returns a polyline",
		str(r3.size()))
	var c2 = Course.new(null, Callable())
	c2.set_course_deg(45.0)
	c2.set_autopilot(true)
	var r4: Dictionary = c2.step(DT, Vector2.ZERO, deg_to_rad(45.0), 5.0)
	ok(near(float(r4["steer"]), 0.0, 0.0001), "on course the helm asks for nothing",
		"%.5f" % float(r4["steer"]))
	ok(near(float(r4["vmg"]), 5.0, 0.0001), "on course VMG is the full speed")


# ------------------------------------------------------------------------ wind integration

func _test_wind_integration() -> void:
	var w = WindSys.new(4242)
	var c = Course.new(w, Callable())
	c.set_course_deg(0.0)
	var f: Dictionary = w.field(Vector2.ZERO, 0.0)
	var wd: Vector2 = f["dir"]
	var errs: Array = []
	for i in 24:
		var bh: float = c.best_heading(float(f["speed"]), wd)
		var hv := Vector2(sin(deg_to_rad(bh)), -cos(deg_to_rad(bh)))
		var off: float = rad_to_deg(absf((-wd).angle_to(hv)))
		if off < 34.99:
			errs.append("%.1f" % off)
	ok_list(errs, "best_heading() respects the real WindSys field")
	c.set_target(Vector2(0.0, -800.0))
	var r: Dictionary = c.step(DT, Vector2.ZERO, 0.0, 5.0)
	ok(course_is_sailable(c, r, wd), "step() with a live WindSys never commands a course in irons",
		"%.1f deg" % rad_to_deg(_off_wind_deg(float(r["course"]), wd)))
	c.clear_target()


func course_is_sailable(c, r: Dictionary, wd: Vector2) -> bool:
	return _off_wind_deg(float(r["course"]), wd) >= 34.99


# ------------------------------------------------------------------------------------ HUD

func _test_hud() -> void:
	var hud = HUD.new()
	root.add_child(hud)
	await process_frame
	var vp: Vector2 = root.get_visible_rect().size
	var rects: Dictionary = hud.touch_rects()
	for id in NEW_IDS:
		ok(rects.has(id), "the helm panel publishes '%s'" % id)
		if not rects.has(id):
			continue
		var r: Array = rects[id]
		ok(float(r[2]) >= TOUCH_MIN and float(r[3]) >= TOUCH_MIN,
			"touch target '%s' is at least %d px" % [id, int(TOUCH_MIN)],
			"%dx%d" % [int(r[2]), int(r[3])])
		ok(float(r[0]) >= 0.0 and float(r[1]) >= 0.0 and float(r[0]) + float(r[2]) <= vp.x + 0.5
			and float(r[1]) + float(r[3]) <= vp.y + 0.5,
			"'%s' sits inside the %dx%d viewport" % [id, int(vp.x), int(vp.y)])
	ok(rects.has("helm"), "the old helm id is still published")
	var panel: Rect2 = hud._helm_panel_rect(vp)
	ok(panel.position.x >= 0.0 and panel.position.y >= 0.0
		and panel.end.x <= vp.x + 0.5 and panel.end.y <= vp.y + 0.5,
		"the wind/helm panel fits the viewport", str(panel))
	var crew_btn = hud._touch_btns.get("crew")
	ok(crew_btn != null and panel.end.y <= crew_btn.global_position.y + 0.5,
		"the panel sits above the CREW row",
		"%.0f <= %.0f" % [panel.end.y, crew_btn.global_position.y])
	var mm_bottom: float = 194.0
	ok(panel.position.y >= mm_bottom - 0.5, "the panel sits below the minimap",
		"%.0f >= %.0f" % [panel.position.y, mm_bottom])
	var inside: bool = true
	for id in NEW_IDS:
		if not rects.has(id):
			continue
		var r: Array = rects[id]
		if not panel.grow(0.5).encloses(Rect2(Vector2(r[0], r[1]), Vector2(r[2], r[3]))):
			inside = false
	ok(inside, "all six helm buttons sit inside the panel")
	# taps: with no main the HUD emits, it never crashes
	var got: Array = []
	hud.course_nudge.connect(func(d): got.append(["nudge", d]))
	hud.course_autopilot.connect(func(on): got.append(["auto", on]))
	hud.course_set_course.connect(func(): got.append(["set", true]))
	hud._course_act("nudge", -5.0)
	hud._course_act("auto", true)
	hud._course_act("set")
	ok(got.size() == 3 and String(got[0][0]) == "nudge" and near(float(got[0][1]), -5.0),
		"course buttons emit when main has no handler", str(got))
	ok(String(got[1][0]) == "auto" and bool(got[1][1]) == true, "the AUTO button emits its state")
	ok(String(got[2][0]) == "set", "the SET button emits")
	# what the panel reads out of the state
	var v: Dictionary = hud._helm_values({
		"heading": 1.2, "speed": 3.0, "point": "close_hauled", "course": "NE 69°",
		"course_on": true, "eta_s": 90.0, "vmg": 3.4, "target_dist": 1200.0,
		"wind": {"dir": Vector2(0.0, 1.0), "speed": 8.0}
	})
	ok(near(float(v["heading"]), 1.2), "the panel takes the heading from the state")
	ok(near(float(v["kn"]), 3.0 * 1.9438, 0.001), "m/s is shown as knots")
	ok(String(v["point"]) == "close_hauled", "the panel takes the point of sail from the state")
	ok(near(float(v["dist"]), 1200.0), "the panel reads the target distance")
	ok(hud._fmt_eta(-1.0) == "—" and hud._fmt_eta(0.0) == "0 s" and hud._fmt_eta(90.0) == "1:30"
		and hud._fmt_eta(3720.0) == "1h02", "ETA formatting", "%s / %s / %s" % [hud._fmt_eta(-1.0), hud._fmt_eta(90.0), hud._fmt_eta(3720.0)])
	ok(hud._fmt_dist(820.0) == "820 m" and hud._fmt_dist(2400.0) == "2.4 km",
		"distance formatting", hud._fmt_dist(2400.0))
	var fb: Dictionary = hud._helm_values({"blips": [{"p": Vector2.ZERO, "hdg": 2.0, "tri": true}]})
	ok(near(float(fb["heading"]), 2.0), "the heading falls back to the player's own blip")
	ok(String(fb["point"]) == "running" and near(float(fb["kn"]), 0.0),
		"a bare state still gives a usable panel")
	# route normalisation
	var sz := Vector2(1280.0, 800.0)
	var st_a: Dictionary = {"route": {"points": [Vector2(100, 100), Vector2(640, 400), Vector2(2000, 900)]}}
	var screen: Array = hud._route_screen(st_a, sz)
	ok(screen.size() == 3, "a route comes through as three screen points", str(screen.size()))
	ok((screen[2] as Vector2).x <= sz.x and (screen[2] as Vector2).y <= sz.y,
		"the screen route is clamped inside the viewport", str(screen[2]))
	var st_b: Dictionary = {"route": [Vector2(0, 0), Vector2(50, 60)]}
	ok(hud._route_screen(st_b, sz).size() == 2, "a bare array route is accepted")
	ok(hud._route_screen({"route": "nonsense"}, sz).is_empty(),
		"a junk route reads as no route instead of crashing")
	ok(hud._route_screen({}, sz).is_empty(), "a state without a route draws nothing")
	var mp := Rect2(vp.x - 144.0, 62.0, 132.0, 132.0)
	var st_c: Dictionary = {"route": {"points": [Vector2(0, 0)], "rel": [Vector2.ZERO, Vector2(0.5, 0.25)]}}
	var mini: Array = hud._route_minimap(st_c, sz, mp, 132.0)
	ok(mini.size() == 2 and mp.grow(0.5).has_point(mini[0] as Vector2)
		and mp.grow(0.5).has_point(mini[1] as Vector2),
		"the minimap route uses the blip units and stays on the chart", str(mini))
	var st_d: Dictionary = {"route": [Vector2(640, 400), Vector2(1200, 300)]}
	var mini2: Array = hud._route_minimap(st_d, sz, mp, 132.0)
	ok(mini2.size() == 2 and mp.grow(0.5).has_point(mini2[1] as Vector2),
		"without blip units the screen route is projected onto the minimap")
	# dash pattern and arrow head are pure geometry the test can pin down
	var line: Array = [Vector2(0, 0), Vector2(100, 0)]
	var segs: Array = hud._dashed_segments(line, 10.0, 5.0)
	ok(segs.size() >= 6 and segs.size() <= 8, "a 100 px line dashes into 6-8 segments",
		str(segs.size()))
	var longest: float = 0.0
	var off_line: bool = false
	for s in segs:
		longest = maxf(longest, (s[0] as Vector2).distance_to(s[1] as Vector2))
		if absf((s[0] as Vector2).y) > 0.001 or absf((s[1] as Vector2).y) > 0.001:
			off_line = true
	ok(longest <= 10.001 and not off_line, "every dash is at most the dash length and on the line",
		"max=%.3f" % longest)
	var head: PackedVector2Array = hud._arrow_head(Vector2(50, 50), Vector2(1, 0), 10.0)
	var tip0: Vector2 = head[0]
	var wing1: Vector2 = head[1]
	var wing2: Vector2 = head[2]
	ok(head.size() == 3 and tip0.is_equal_approx(Vector2(50, 50)),
		"the arrow head is a triangle with its tip on the mark")
	ok(wing1.x < 50.0 and wing2.x < 50.0, "the arrow head points along the line")
	ok(hud._arrow_head(Vector2(0, 0), Vector2.ZERO, 8.0).size() == 3,
		"a zero-length direction still gives a usable arrow head")
	hud.queue_free()


## Draw the whole HUD against a live state and check the layout at the real iPad target, so the
## panel, the route line and the minimap copy are all executed, not just compiled.
func _test_hud_draw() -> void:
	var hud = HUD.new()
	root.add_child(hud)
	hud.main = HudStateStub.new()
	root.size = Vector2i(1280, 800)
	await process_frame
	await process_frame
	await process_frame
	var vp: Vector2 = root.get_visible_rect().size
	ok(near(vp.x, 1280.0) and near(vp.y, 800.0), "the suite lays the HUD out at 1280x800",
		"%dx%d" % [int(vp.x), int(vp.y)])
	ok(hud._helm_panel.size.x > 0.0, "the panel draws against a live state (route, wind, ETA)",
		str(hud._helm_panel))
	ok(hud._helm_panel == hud._helm_panel_rect(vp), "the drawn panel is the laid-out panel")
	var tp: Rect2 = hud._helm_panel
	ok(near(tp.position.x, 734.0, 0.5) and near(tp.position.y, 196.0, 0.5),
		"panel origin is pinned for the tablet target", str(tp))
	ok(near(tp.size.x, 534.0, 0.5) and near(tp.size.y, 126.0, 0.5), "panel size is pinned", str(tp))
	ok(near(tp.end.x, vp.x - 12.0, 0.5), "the panel keeps a 12 px margin on the right",
		"%.0f" % tp.end.x)
	ok(tp.position.y >= 194.0 - 0.5, "the panel clears the minimap", "%.0f" % tp.position.y)
	var crew = hud._touch_btns.get("crew")
	ok(crew != null and tp.end.y <= crew.global_position.y + 0.5,
		"the panel clears the CREW row", "%.0f <= %.0f" % [tp.end.y, crew.global_position.y])
	var rects: Dictionary = hud.touch_rects()
	var inside: bool = true
	var on_screen: bool = true
	for id in NEW_IDS:
		if not rects.has(id):
			inside = false
			continue
		var r: Array = rects[id]
		var rr := Rect2(Vector2(r[0], r[1]), Vector2(r[2], r[3]))
		if not tp.grow(0.5).encloses(rr):
			inside = false
		if rr.position.x < 0.0 or rr.position.y < 0.0 or rr.end.x > vp.x + 0.5 or rr.end.y > vp.y + 0.5:
			on_screen = false
	ok(inside, "all six helm buttons sit inside the drawn panel")
	ok(on_screen, "all six helm buttons sit inside the screen")
	var clashes: Array = []
	for k in rects:
		var id2: String = String(k)
		if NEW_IDS.has(id2) or id2 == "joy" or id2.begins_with("dlg_"):
			continue
		var r2: Array = rects[k]
		var box := Rect2(Vector2(r2[0], r2[1]), Vector2(r2[2], r2[3]))
		if box.intersects(tp):
			clashes.append(id2)
	ok_list(clashes, "no pre-existing HUD control collides with the wind/helm panel")
	hud.queue_free()
