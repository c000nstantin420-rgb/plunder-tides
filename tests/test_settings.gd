extends SceneTree
## Settings panel contract (wave 12 §2): scripts/ui/settings_screen.gd.
##
## Proves the layout at 1280x800 and 700x500 (every row >= 56 px, nothing intersecting,
## the panel's own 64 px close), the two-step RESET GAME gate (a press arms, the second
## press asks again, only the third wipes, and exactly once), the save wipe, the shake
## persistence roundtrip, the tutorial replay clearing `onboarded`, and the `main` hooks.
##
## Run: godot --headless --path . --script tests/test_settings.gd

const SettingsScreen = preload("res://scripts/ui/settings_screen.gd")

const WIDE := Vector2(1280, 800)
const NARROW := Vector2(700, 500)
const MIN_ROW := 56.0
const CLOSE_PX := 64.0
const SAVE_TMP := "user://test_settings_save.json"
const SET_TMP := "user://test_settings_values.json"

var passes: int = 0
var fails: int = 0


## A `main` that owns the reset: the panel must call it and never wipe the file itself.
class ResetMain extends RefCounted:
	var resets: int = 0
	var applies: int = 0
	var cleared: int = 0
	var last: Dictionary = {}
	var player: Dictionary = {"flags": {"onboarded": true}}

	func reset_game() -> void:
		resets += 1

	func apply_settings(d: Dictionary) -> void:
		applies += 1
		last = d.duplicate(true)

	func clear_onboarded() -> void:
		cleared += 1
		player["flags"].erase("onboarded")


## A `main` with nothing but a player dictionary: the panel must clear the flag itself.
class PlayerMain extends RefCounted:
	var player: Dictionary = {"flags": {"onboarded": true}}


## A `main` that only knows new_game(): the second fallback hook.
class NewGameMain extends RefCounted:
	var calls: int = 0

	func new_game(_seed: int = 1337) -> void:
		calls += 1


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


func near(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps


func _r4(a: Array) -> Rect2:
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))


func _row_map(st: Dictionary) -> Dictionary:
	var m: Dictionary = {}
	for r in st.get("rows", []):
		m[String((r as Dictionary)["id"])] = r
	return m


func _ids(rows: Array) -> Array:
	var out: Array = []
	for r in rows:
		out.append(String((r as Dictionary)["id"]))
	return out


func _overlap_errs(rects: Array) -> Array:
	var errs: Array = []
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			var a: Rect2 = rects[i]
			var b: Rect2 = rects[j]
			if a.intersects(b):
				errs.append("%d/%d overlap %s %s" % [i, j, str(a), str(b)])
	return errs


func _buttons(node: Node, out: Array = []) -> Array:
	for c in node.get_children():
		if c is Button:
			out.append(c)
		_buttons(c, out)
	return out


func _run() -> void:
	_check_model()
	await _check_layout_static()
	await _check_instance_layouts()
	await _check_confirm_gate()
	await _check_local_wipe()
	await _check_disarm()
	await _check_persistence()
	await _check_replay()
	_check_source()

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------------------
# 1. pure model: defaults, clamping, unknown keys
# ---------------------------------------------------------------------------
func _check_model() -> void:
	var d: Dictionary = SettingsScreen.defaults()
	ok(d.size() == 6, "defaults carry the six settings", str(d.keys()))
	ok(near(float(d.get("master", 0.0)), 0.8), "default master volume", str(d.get("master")))
	ok(near(float(d.get("music", 0.0)), 0.6), "default music volume", str(d.get("music")))
	ok(near(float(d.get("sfx", 0.0)), 0.9), "default sfx volume", str(d.get("sfx")))
	ok(near(float(d.get("zoom", 0.0)), 1.0), "default camera zoom", str(d.get("zoom")))
	ok(String(d.get("quality", "")) == "high", "default quality is high", str(d.get("quality")))
	ok(bool(d.get("shake", false)), "default screen shake is on")

	var n: Dictionary = SettingsScreen.normalize({"master": 2.0, "music": -1.0, "zoom": 9.0, "quality": "potato"})
	ok(near(float(n["master"]), 1.0), "master clamps to 1.0", str(n["master"]))
	ok(near(float(n["music"]), 0.0), "music clamps to 0.0", str(n["music"]))
	ok(near(float(n["zoom"]), 1.6), "zoom clamps to 1.6", str(n["zoom"]))
	ok(String(n["quality"]) == "high", "an unknown quality falls back to high", str(n["quality"]))
	ok(String(SettingsScreen.normalize({"quality": "MED"})["quality"]) == "med",
		"quality accepts upper case", str(SettingsScreen.normalize({"quality": "MED"})["quality"]))
	ok(bool(SettingsScreen.normalize({"shake": false})["shake"]) == false, "shake accepts false")
	ok(SettingsScreen.normalize({"master": 0.5, "junk": 1}).has("junk") == false,
		"unknown keys are dropped")
	ok(SettingsScreen.normalize({}).size() == 6, "missing keys are filled from the defaults")
	ok(SettingsScreen.normalize("nonsense").size() == 6, "a non-dictionary reads as the defaults")


# ---------------------------------------------------------------------------
# 2. pure layout at both resolutions
# ---------------------------------------------------------------------------
func _check_layout_static() -> void:
	for sz in [WIDE, NARROW]:
		var tag: String = "%dx%d" % [int(sz.x), int(sz.y)]
		var lay: Dictionary = SettingsScreen.layout_for(sz)
		var rows: Array = lay.get("rows", [])
		var panel := Rect2(Vector2.ZERO, sz)
		ok(rows.size() == 8, "%s: eight rows" % tag, str(rows.size()))

		var errs: Array = []
		var seen: Array = []
		for r in rows:
			var row: Dictionary = r
			var rect: Rect2 = row["rect"]
			if rect.size.y < MIN_ROW:
				errs.append("%s row %.1f tall" % [row["id"], rect.size.y])
			if rect.size.x < MIN_ROW:
				errs.append("%s row %.1f wide" % [row["id"], rect.size.x])
			if not panel.encloses(rect):
				errs.append("%s outside panel" % row["id"])
			seen.append(String(row["id"]))
		ok_list(errs, "%s: every row is >= %d px and inside the panel" % [tag, int(MIN_ROW)])

		var want: Array = ["master", "music", "sfx", "quality", "zoom", "shake", "replay", "reset"]
		ok(seen == want, "%s: row ids in reading order" % tag, str(seen))
		var unique: Dictionary = {}
		for id in seen:
			unique[id] = int(unique.get(id, 0)) + 1
		ok(unique.size() == want.size() and int(unique.get("reset", 0)) == 1,
			"%s: every row id appears exactly once" % tag)

		var rects: Array = []
		for r in rows:
			rects.append((r as Dictionary)["rect"])
		ok_list(_overlap_errs(rects), "%s: no two rows intersect" % tag)

		var close: Rect2 = lay["close"]
		ok(near(close.size.x, CLOSE_PX) and near(close.size.y, CLOSE_PX),
			"%s: the close target is %d px" % [tag, int(CLOSE_PX)], str(close.size))
		ok(panel.encloses(close), "%s: the close target is inside the panel" % tag)
		var close_hits: Array = []
		for r in rows:
			if close.intersects((r as Dictionary)["rect"]):
				close_hits.append(String((r as Dictionary)["id"]))
		ok(close_hits.is_empty(), "%s: the close target covers no row" % tag, str(close_hits))

		var bottom: float = 0.0
		for r in rows:
			bottom = maxf(bottom, (r as Dictionary)["rect"].end.y)
		ok(bottom <= sz.y, "%s: the last row ends on screen" % tag, "%.0f" % bottom)

		var min_h: float = 1e9
		for r in rows:
			min_h = minf(min_h, (r as Dictionary)["rect"].size.y)
		ok(min_h >= MIN_ROW, "%s: the shortest row still hits a fingertip" % tag, "%.0f" % min_h)

	# the narrow window must wrap into two columns instead of overflowing
	ok(int(SettingsScreen.layout_for(WIDE)["columns"]) == 1, "1280x800: one column")
	ok(int(SettingsScreen.layout_for(NARROW)["columns"]) == 2, "700x500: two columns")
	# a window too narrow for three 56 px quality buttons must not squeeze them
	var tiny: Dictionary = SettingsScreen.layout_for(Vector2(420, 500))
	var q: Dictionary = {}
	for r in tiny["rows"]:
		if String((r as Dictionary)["id"]) == "quality":
			q = r
	ok(q.size() > 0 and (q["rect"] as Rect2).size.x >= 204.0,
		"420 px wide: the quality row keeps room for three 56 px buttons",
		"%.0f" % (q["rect"] as Rect2).size.x if q.size() > 0 else "missing")


# ---------------------------------------------------------------------------
# 3. the live panel: real Buttons, real touch sizes, both resolutions
# ---------------------------------------------------------------------------
func _check_instance_layouts() -> void:
	var s = SettingsScreen.new()
	s.settings_path = ""
	s.save_path = ""
	root.add_child(s)
	await process_frame
	ok(s.is_open() == false, "the panel starts closed")
	s.open({})
	ok(s.is_open(), "open() shows the panel")

	for sz in [WIDE, NARROW]:
		var tag: String = "%dx%d" % [int(sz.x), int(sz.y)]
		s.layout_at(sz)
		var st: Dictionary = s.state()
		var rows: Array = st["rows"]
		ok(rows.size() == 9, "%s: state publishes eight rows plus close" % tag, str(rows.size()))

		var pure: Dictionary = SettingsScreen.layout_for(sz)
		var same: bool = true
		var i: int = 0
		for r in rows:
			if i < (pure["rows"] as Array).size():
				var pr: Rect2 = (pure["rows"] as Array)[i]["rect"]
				if not _r4(r["rect"]).is_equal_approx(pr):
					same = false
			i += 1
		ok(same, "%s: state rows match layout_for()" % tag)

		var ids: Array = _ids(rows)
		for need in ["master", "music", "sfx", "quality", "zoom", "shake", "replay", "reset", "close"]:
			ok(ids.has(need), "%s: state publishes the '%s' row" % [tag, need])
		ok(int(st["row_count"]) == 9, "%s: row_count is nine" % tag)

		# every published row is a finger target
		var small: Array = []
		for r in rows:
			if float(r["h"]) < MIN_ROW or float(r["w"]) < MIN_ROW:
				small.append("%s %.0fx%.0f" % [r["id"], float(r["w"]), float(r["h"])])
		ok(small.is_empty(), "%s: every published row is >= %d px" % [tag, int(MIN_ROW)], str(small))

		# the real Buttons are finger sized and sit inside their row
		var btns: Array = _buttons(s)
		ok(btns.size() >= 7, "%s: the panel builds real Button nodes" % tag, str(btns.size()))
		var tiny: Array = []
		for b in btns:
			if minf(b.size.x, b.size.y) < MIN_ROW:
				tiny.append("%s %.0fx%.0f" % [b.name, b.size.x, b.size.y])
		ok(tiny.is_empty(), "%s: every Button is >= %d px" % [tag, int(MIN_ROW)], str(tiny))

		var qbtns: Array = s._btns.get("quality", [])
		ok(qbtns.size() == 3, "%s: quality has three buttons" % tag, str(qbtns.size()))
		var qmin: float = 1e9
		for b in qbtns:
			qmin = minf(qmin, minf(b.size.x, b.size.y))
		ok(qmin >= MIN_ROW, "%s: every quality button is >= %d px" % [tag, int(MIN_ROW)], "%.0f" % qmin)

		var close_btn: Button = s._btns.get("close", null)
		ok(close_btn != null and near(close_btn.size.x, CLOSE_PX) and near(close_btn.size.y, CLOSE_PX),
			"%s: the close Button is %d px" % [tag, int(CLOSE_PX)],
			("%.0fx%.0f" % [close_btn.size.x, close_btn.size.y]) if close_btn != null else "missing")
		var close_row: Rect2 = _r4(_row_map(st)["close"]["rect"])
		ok(close_btn != null and close_btn.position.is_equal_approx(close_row.position),
			"%s: the close Button sits on the published close row" % tag)

		# sliders: the whole row is the touch target
		for id in ["master", "music", "sfx", "zoom"]:
			var ctl: Control = s._row_ctls.get(id, null)
			ok(ctl != null and ctl.mouse_filter == Control.MOUSE_FILTER_STOP,
				"%s: '%s' has a live slider row" % [tag, id])
			if ctl != null:
				ok(ctl.size.y >= MIN_ROW and ctl.size.x >= MIN_ROW,
					"%s: the '%s' slider row is a finger target" % [tag, id],
					"%.0fx%.0f" % [ctl.size.x, ctl.size.y])

	s.close()
	await process_frame
	s.queue_free()
	await process_frame


# ---------------------------------------------------------------------------
# 4. the two-step confirm: arm, ask again, wipe once
# ---------------------------------------------------------------------------
func _check_confirm_gate() -> void:
	# a real file on disk, so "it did not wipe" is a fact and not a counter
	_write_dummy_save(SAVE_TMP)
	ok(FileAccess.file_exists(SAVE_TMP), "the dummy save exists before the test")

	var m := ResetMain.new()
	var s = SettingsScreen.new()
	s.settings_path = ""
	s.save_path = SAVE_TMP
	s.main = m
	root.add_child(s)
	await process_frame
	s.open({})
	ok(FileAccess.file_exists(SAVE_TMP), "opening the panel leaves the save alone")

	var st0: Dictionary = s.state()
	ok(int(st0["reset_phase"]) == 0, "the reset row starts idle", str(st0["reset_phase"]))
	ok(String(st0["reset_label"]) == "RESET GAME", "the idle reset label", String(st0["reset_label"]))
	ok(int(st0["resets"]) == 0, "no reset has happened", str(st0["resets"]))

	# --- first press: arm only
	var r1: String = s.press("reset")
	ok(r1 == "RESET?", "first press returns 'RESET?'", r1)
	var st1: Dictionary = s.state()
	ok(int(st1["reset_phase"]) == 1, "first press sets phase 1", str(st1["reset_phase"]))
	ok(String(st1["reset_label"]) == "RESET?", "first press relabels the row", String(st1["reset_label"]))
	ok(int(st1["resets"]) == 0 and m.resets == 0, "first press wipes nothing",
		"panel=%d main=%d" % [int(st1["resets"]), m.resets])
	ok(FileAccess.file_exists(SAVE_TMP), "first press leaves the save file on disk")

	# --- second press: ask again, still nothing
	var r2: String = s.press("reset")
	ok(r2 == "SURE?", "second press returns 'SURE?'", r2)
	var st2: Dictionary = s.state()
	ok(int(st2["reset_phase"]) == 2, "second press sets phase 2", str(st2["reset_phase"]))
	ok(String(st2["reset_label"]) == "SURE?", "second press relabels the row", String(st2["reset_label"]))
	ok(int(st2["resets"]) == 0 and m.resets == 0, "second press still wipes nothing",
		"panel=%d main=%d" % [int(st2["resets"]), m.resets])
	ok(FileAccess.file_exists(SAVE_TMP), "second press leaves the save file on disk")

	# --- third press: the wipe
	var done: Array = [0]
	s.reset_done.connect(func(): done[0] += 1)
	var r3: String = s.press("reset")
	ok(r3 == "wiped", "third press reports 'wiped'", r3)
	ok(m.resets == 1, "main.reset_game() is called exactly once", str(m.resets))
	ok(int(s.state()["resets"]) == 1, "the panel counts one reset", str(s.state()["resets"]))
	ok(done[0] == 1, "reset_done fires exactly once", str(done[0]))
	ok(String(s.state()["reset_label"]) == "RESET GAME", "the label returns to idle")
	ok(int(s.state()["reset_phase"]) == 0, "the gate is closed again")
	# the panel handed the wipe to main and did not touch the file itself: exactly one
	# wipe, owned by the orchestrator
	ok(FileAccess.file_exists(SAVE_TMP), "the panel did not delete the file behind main's back")

	# --- a fourth press must not wipe twice
	s.press("reset")
	ok(m.resets == 1, "a press after the wipe only re-arms", str(m.resets))
	ok(int(s.state()["reset_phase"]) == 1, "and puts the gate at 'RESET?'")

	# --- the new_game() fallback hook
	var ng := NewGameMain.new()
	var s2 = SettingsScreen.new()
	s2.settings_path = ""
	s2.save_path = ""
	s2.main = ng
	root.add_child(s2)
	await process_frame
	s2.open({})
	s2.press("reset")
	s2.press("reset")
	s2.press("reset")
	ok(ng.calls == 1, "a main with only new_game() is called once", str(ng.calls))

	s.close()
	s2.close()
	await process_frame
	s.queue_free()
	s2.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_TMP))


# ---------------------------------------------------------------------------
# 5. no main at all: the panel wipes the file itself
# ---------------------------------------------------------------------------
func _check_local_wipe() -> void:
	_write_dummy_save(SAVE_TMP)
	var s = SettingsScreen.new()
	s.settings_path = ""
	s.save_path = SAVE_TMP
	root.add_child(s)
	await process_frame
	s.open({})
	s.press("reset")
	s.press("reset")
	ok(FileAccess.file_exists(SAVE_TMP), "two presses without a main still keep the save")
	s.press("reset")
	ok(not FileAccess.file_exists(SAVE_TMP), "the third press removes the save file")
	ok(int(s.state()["resets"]) == 1, "the local wipe is counted once", str(s.state()["resets"]))
	# an already missing save wipes cleanly (no error, still counted)
	s.press("reset")
	s.press("reset")
	s.press("reset")
	ok(int(s.state()["resets"]) == 2, "a second wipe on a missing file succeeds", str(s.state()["resets"]))
	ok(SettingsScreen.wipe_save("") == true, "wiping an empty path is a no-op success")

	s.close()
	await process_frame
	s.queue_free()
	await process_frame


# ---------------------------------------------------------------------------
# 6. touching anything else throws the gate away
# ---------------------------------------------------------------------------
func _check_disarm() -> void:
	var s = SettingsScreen.new()
	s.settings_path = ""
	s.save_path = ""
	root.add_child(s)
	await process_frame
	s.open({})
	s.press("reset")
	ok(int(s.state()["reset_phase"]) == 1, "armed at RESET?")
	s.press("shake")
	ok(int(s.state()["reset_phase"]) == 0, "tapping SHAKE disarms the reset")
	ok(String(s.state()["reset_label"]) == "RESET GAME", "the label goes back to idle")
	var resets_before: int = int(s.state()["resets"])
	s.press("reset")
	ok(int(s.state()["reset_phase"]) == 1, "one press after a disarm only re-arms")
	ok(int(s.state()["resets"]) == resets_before, "no wipe happened")

	# sliders disarm too
	s.press("reset")
	s.set_value("master", 0.42)
	ok(int(s.state()["reset_phase"]) == 0, "moving a slider disarms the reset")

	# quality cycles all three values and rejects junk
	var seen: Array = []
	for i in 3:
		seen.append(s.press("quality"))
	ok(seen == ["low", "med", "high"], "quality cycles low -> med -> high", str(seen))
	ok(s.set_value("quality", "ultra") == false, "an invalid quality is refused")
	ok(String(s.state()["settings"]["quality"]) == "high", "the refused value leaves the quality alone")

	# zoom clamps into the camera range
	ok(s.set_value("zoom", 2.4), "zoom accepts a value")
	ok(near(float(s.state()["settings"]["zoom"]), 1.6), "zoom clamps to 1.6", str(s.state()["settings"]["zoom"]))
	s.set_value("zoom", 0.1)
	ok(near(float(s.state()["settings"]["zoom"]), 0.6), "zoom clamps to 0.6", str(s.state()["settings"]["zoom"]))

	# slider fractions: volume snaps to 5 %, zoom spans 0.6..1.6
	s.set_frac("master", 0.5)
	ok(near(float(s.state()["settings"]["master"]), 0.5), "master 50 % by fraction", str(s.state()["settings"]["master"]))
	s.set_frac("master", 0.07)
	ok(near(float(s.state()["settings"]["master"]), 0.05), "volume snaps to 5 %", str(s.state()["settings"]["master"]))
	s.set_frac("zoom", 0.0)
	ok(near(float(s.state()["settings"]["zoom"]), 0.6), "zoom fraction 0 is the minimum", str(s.state()["settings"]["zoom"]))
	s.set_frac("zoom", 1.0)
	ok(near(float(s.state()["settings"]["zoom"]), 1.6), "zoom fraction 1 is the maximum", str(s.state()["settings"]["zoom"]))
	s.set_frac("music", 2.0)
	ok(near(float(s.state()["settings"]["music"]), 1.0), "a fraction above 1 clamps", str(s.state()["settings"]["music"]))

	# the drag path itself: press sets, motion without the button held must not follow
	var row: Control = s._row_ctls.get("master", null)
	ok(row != null and row.mouse_filter == Control.MOUSE_FILTER_STOP, "the master row takes the press")
	if row != null:
		var track_w: float = row.size.x - 24.0
		var down := InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = Vector2(12.0 + track_w * 0.25, 20.0)
		s._on_slider_input(down, "master")
		ok(near(float(s.state()["settings"]["master"]), 0.25), "a press sets the slider by x",
			str(s.state()["settings"]["master"]))
		ok(s._drag == "master", "the press starts a drag")
		var drift := InputEventMouseMotion.new()
		drift.position = Vector2(12.0 + track_w * 0.9, 20.0)
		drift.button_mask = 0
		s._on_slider_input(drift, "master")
		ok(near(float(s.state()["settings"]["master"]), 0.25), "a motion without the button held does not drag",
			str(s.state()["settings"]["master"]))
		ok(s._drag == "", "the stray motion drops the drag")
		s._on_slider_input(down, "master")
		var held := InputEventMouseMotion.new()
		held.position = Vector2(12.0 + track_w * 0.9, 20.0)
		held.button_mask = MOUSE_BUTTON_MASK_LEFT
		s._on_slider_input(held, "master")
		ok(float(s.state()["settings"]["master"]) > 0.8, "a held drag moves the slider",
			str(s.state()["settings"]["master"]))
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		up.position = Vector2(12.0 + track_w * 0.9, 20.0)
		s._on_slider_input(up, "master")
		ok(s._drag == "", "releasing ends the drag")

	s.close()
	await process_frame
	s.queue_free()
	await process_frame


# ---------------------------------------------------------------------------
# 7. the values survive a restart (shake included)
# ---------------------------------------------------------------------------
func _check_persistence() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SET_TMP))
	var s = SettingsScreen.new()
	s.settings_path = SET_TMP
	s.save_path = ""
	root.add_child(s)
	await process_frame
	s.open({})
	ok(bool(s.state()["settings"]["shake"]), "shake starts on")
	s.set_value("shake", false)
	ok(FileAccess.file_exists(SET_TMP), "toggling shake writes the settings file")
	s.set_value("master", 0.35)
	s.set_value("quality", "med")
	s.set_value("zoom", 1.2)

	var back: Dictionary = SettingsScreen.load_settings(SET_TMP)
	ok(bool(back["shake"]) == false, "shake is stored as off", str(back["shake"]))
	ok(near(float(back["master"]), 0.35), "master volume survives a restart", str(back["master"]))
	ok(String(back["quality"]) == "med", "quality survives a restart", str(back["quality"]))
	ok(near(float(back["zoom"]), 1.2), "camera zoom survives a restart", str(back["zoom"]))

	# a fresh panel boots with those values
	var s2 = SettingsScreen.new()
	s2.settings_path = SET_TMP
	s2.save_path = ""
	root.add_child(s2)
	await process_frame
	s2.open()
	ok(bool(s2.state()["settings"]["shake"]) == false, "a new panel opens with shake off")
	ok(near(float(s2.state()["settings"]["master"]), 0.35), "a new panel opens with the volume")
	var onoff: String = String(_row_map(s2.state())["shake"]["value"])
	ok(onoff == "OFF", "the shake row reads OFF", onoff)

	# an empty path is the in-memory mode: defaults, no disk write
	var mem: Dictionary = SettingsScreen.load_settings("")
	ok(mem.size() == 6 and near(float(mem["master"]), 0.8) and bool(mem["shake"]),
		"load_settings('') returns the defaults")
	ok(SettingsScreen.save_settings("", {}) == false, "save_settings('') refuses to write")

	# a corrupt file cannot push a value past the clamps
	var f := FileAccess.open(SET_TMP, FileAccess.WRITE)
	f.store_string('{"master": 7, "music": -3, "quality": "turbo", "zoom": 42, "shake": "yes"}')
	f.close()
	var fixed: Dictionary = SettingsScreen.load_settings(SET_TMP)
	ok(near(float(fixed["master"]), 1.0), "a corrupt volume clamps to 1.0")
	ok(near(float(fixed["music"]), 0.0), "a negative volume clamps to 0.0")
	ok(String(fixed["quality"]) == "high", "a corrupt quality falls back")
	ok(near(float(fixed["zoom"]), 1.6), "a corrupt zoom clamps")
	ok(bool(fixed["shake"]) == true, "a corrupt shake falls back to on")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SET_TMP))
	s.close()
	s2.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SET_TMP))
	await process_frame
	s.queue_free()
	s2.queue_free()
	await process_frame


# ---------------------------------------------------------------------------
# 8. replay tutorial clears `onboarded`
# ---------------------------------------------------------------------------
func _check_replay() -> void:
	var m := ResetMain.new()
	ok(bool(m.player["flags"].get("onboarded", false)), "the fake player starts onboarded")
	var s = SettingsScreen.new()
	s.settings_path = ""
	s.save_path = ""
	s.main = m
	root.add_child(s)
	await process_frame
	s.open({})
	var seen: Array = [0]
	s.tutorial_replay.connect(func(): seen[0] += 1)
	ok(int(s.state()["replays"]) == 0, "no replay has happened yet")
	s.press("replay")
	ok(m.cleared == 1, "main.clear_onboarded() is called once", str(m.cleared))
	ok(not m.player["flags"].has("onboarded"), "the onboarded flag is gone")
	ok(int(s.state()["replays"]) == 1, "the panel counts one replay", str(s.state()["replays"]))
	ok(seen[0] == 1, "the tutorial_replay signal fires once", str(seen[0]))
	ok(bool(s.state()["onboarded_cleared"]), "state says the flag was cleared")
	ok(String(s.state()["settings"]["quality"]) == "high", "replay leaves the settings alone")

	# no main hook, but a `main.player` dictionary: the panel clears it itself
	var pm := PlayerMain.new()
	var s2 = SettingsScreen.new()
	s2.settings_path = ""
	s2.save_path = ""
	s2.main = pm
	root.add_child(s2)
	await process_frame
	s2.open({})
	s2.press("replay")
	ok(not pm.player["flags"].has("onboarded"), "without a hook the panel clears main.player")
	ok(bool(s2.state()["onboarded_cleared"]), "the fallback reports the clear")

	# nothing to clear is not an error
	ok(SettingsScreen.clear_onboarded({"flags": {}}) == false, "a player without the flag reports false")
	ok(SettingsScreen.clear_onboarded("nope") == false, "a non-dictionary player reports false")
	var flat: Dictionary = {"onboarded": true, "flags": {}}
	ok(SettingsScreen.clear_onboarded(flat) and not flat.has("onboarded"),
		"a top-level onboarded flag is cleared too")

	s.close()
	s2.close()
	await process_frame
	s.queue_free()
	s2.queue_free()
	await process_frame


# ---------------------------------------------------------------------------
# 9. source level: no autoloads, the wiring hooks are there
# ---------------------------------------------------------------------------
func _check_source() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/ui/settings_screen.gd")
	ok(src != "", "settings_screen.gd is readable")
	var autoload_hits: Array = []
	for token in ["Game.", "Save.", "get_node(", "class_name"]:
		if src.find(token) != -1:
			autoload_hits.append(token)
	ok_list(autoload_hits, "settings_screen.gd touches no autoloads or scene paths")
	ok(src.find("AudioServer") == -1, "no audio engine: the volumes are stored only")
	for hook in ["reset_game", "apply_settings", "clear_onboarded"]:
		ok(src.find(hook) != -1, "the %s() hook is wired" % hook)
	ok(src.find("main.has_method(\"reset_game\")") != -1, "reset goes through main when it exists")
	ok(src.find("MIN_ROW := 56.0") != -1, "the 56 px floor is a constant")
	ok(src.find("CLOSE_PX := 64.0") != -1, "the close target is a constant")
	ok(src.find("func layout_for(") != -1, "layout_for() is public and pure")
	ok(src.find("var main = null") != -1, "the panel takes a main pointer")


func _write_dummy_save(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string('{"version": 1, "seed": 1337, "player": {"gold": 60}}')
	f.close()
