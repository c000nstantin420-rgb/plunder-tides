extends SceneTree

## Title menu contract (playtest 2, B1): scripts/ui/title_menu.gd.
##
## A parchment full-screen title — CONTINUE (only when a save exists) / NEW VOYAGE /
## SETTINGS / QUIT — with 56 px rows inside a 24 px safe rect, close-free (it is the entry
## point), keyboard + touch, and a state() that publishes the rows, the save summary
## (gold, day, port, hull) and the row that was pressed. The node is a plain Node that
## owns its own CanvasLayer, because `show(on, save_summary)` is the contract and a
## CanvasLayer already has a native `show()`.
##
## No autoloads are used: this suite runs under `--script`, which registers none.
## Run: godot --headless --path . --script tests/test_title_menu.gd

const TitleMenu = preload("res://scripts/ui/title_menu.gd")

const SIZES := [
	{"sz": Vector2(1280, 800), "tag": "1280x800"},
	{"sz": Vector2(1024, 768), "tag": "1024x768"},
	{"sz": Vector2(700, 500), "tag": "700x500"},
	{"sz": Vector2(720, 1280), "tag": "720x1280"},
	{"sz": Vector2(375, 667), "tag": "375x667"},
]
const SUMMARY := {
	"gold": 999.0,
	"day": 12.0,
	"port": "Ravenmouth",
	"hull": 48.0,
	"hull_max": 60.0,
}
const EXPECTED_IDS := ["continue", "new", "settings", "quit"]
const EXPECTED_LABELS := ["CONTINUE", "NEW VOYAGE", "SETTINGS", "QUIT"]

class Counter extends RefCounted:
	var actions: Array = []

var passes: int = 0
var fails: int = 0

func _initialize() -> void:
	call_deferred("_run")

func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))

func rect_of(a) -> Rect2:
	if not (a is Array) or (a as Array).size() != 4:
		return Rect2()
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))

func key_event(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	return ev

func _run() -> void:
	# ------------------------------------------------------------------ pure layout
	# Every row is 56 px tall, inside the 24 px safe rect, at every viewport the layout
	# suite checks, with and without a save on disk.
	for s in SIZES:
		var sz: Vector2 = s["sz"]
		var tag: String = String(s["tag"])
		for has_save in [true, false]:
			var lay: Dictionary = TitleMenu.layout_for(sz, has_save)
			var safe: Rect2 = lay["safe"]
			var panel: Rect2 = lay["panel"]
			var rows: Array = lay["rows"]
			var want_n: int = 4 if has_save else 3
			ok(rows.size() == want_n, "%s (save=%s): %d rows" % [tag, str(has_save), want_n],
				str(rows.size()))
			ok(safe.position.distance_to(Vector2(TitleMenu.SAFE, TitleMenu.SAFE)) < 0.001
					and absf(safe.end.x - (sz.x - TitleMenu.SAFE)) < 0.001
					and absf(safe.end.y - (sz.y - TitleMenu.SAFE)) < 0.001,
				"%s (save=%s): the safe rect is a %d px inset" % [tag, str(has_save), int(TitleMenu.SAFE)])
			var bad: Array = []
			var rects: Array = []
			var prev_end: float = -1.0
			var order_ok: bool = true
			for r in rows:
				var row: Dictionary = r
				var rr: Rect2 = row["rect"]
				if absf(rr.size.y - TitleMenu.ROW_H) > 0.001 or rr.size.y < 56.0:
					bad.append("%s h=%.1f" % [row["id"], rr.size.y])
				if not safe.encloses(rr):
					bad.append("%s outside safe %s" % [row["id"], str(rr)])
				if not panel.encloses(rr):
					bad.append("%s outside panel" % row["id"])
				if rr.size.x < 200.0:
					bad.append("%s only %.0f wide" % [row["id"], rr.size.x])
				if rr.position.y <= prev_end:
					order_ok = false
				prev_end = rr.end.y
				rects.append(rr)
			ok(bad.is_empty(), "%s (save=%s): every row is 56 px inside the safe rect" % [tag, str(has_save)],
				str(bad))
			ok(order_ok, "%s (save=%s): rows stack top to bottom without overlap" % [tag, str(has_save)])
			var ids: Array = []
			var labels: Array = []
			for r in rows:
				ids.append(String((r as Dictionary)["id"]))
				labels.append(String((r as Dictionary)["label"]))
			if has_save:
				ok(ids == EXPECTED_IDS, "%s: four rows CONTINUE / NEW VOYAGE / SETTINGS / QUIT" % tag, str(ids))
				ok(labels == EXPECTED_LABELS, "%s: the rows carry their labels" % tag, str(labels))
			else:
				ok(ids == ["new", "settings", "quit"], "%s: no CONTINUE row without a save" % tag, str(ids))
				ok(not labels.has("CONTINUE"), "%s: CONTINUE is not published without a save" % tag, str(labels))
			ok(not ids.has("close") and not labels.has("CLOSE") and not labels.has("X"),
				"%s: the title is close-free (no close row)" % tag, str(labels))
			ok(bool(lay["close_free"]), "%s: close_free is published" % tag)
			for key in ["title_rect", "subtitle_rect", "save_rect"]:
				ok(safe.encloses(lay[key]), "%s (save=%s): %s is inside the safe rect" % [tag, str(has_save), key])
			ok(int(lay["title_font"]) >= int(TitleMenu.TITLE_MIN)
					and int(lay["title_font"]) <= int(TitleMenu.TITLE_MAX),
				"%s: the title font is %d px" % [tag, int(lay["title_font"])], str(lay["title_font"]))
			ok(String(lay["title"]) == "PLUNDER TIDES", "%s: the title text" % tag, String(lay["title"]))
	ok(TitleMenu.title_font(Vector2(1280, 800)) == 56, "1280x800: the title is 56 px",
		str(TitleMenu.title_font(Vector2(1280, 800))))
	ok(TitleMenu.title_font(Vector2(720, 1280)) == 56, "720x1280: the title is 56 px")
	ok(TitleMenu.title_font(Vector2(700, 500)) == 35, "700x500: the title shrinks to 35 px",
		str(TitleMenu.title_font(Vector2(700, 500))))
	ok(TitleMenu.ROW_H >= 56.0 and TitleMenu.ROW_FONT >= 16, "rows are 56 px and 18 px type")

	# ------------------------------------------------------------ save summary helpers
	var s1: Dictionary = TitleMenu.normalize_summary(SUMMARY)
	ok(is_equal_approx(float(s1["gold"]), 999.0) and is_equal_approx(float(s1["day"]), 12.0),
		"normalize_summary keeps gold and day", str(s1))
	ok(String(s1["port"]) == "Ravenmouth" and is_equal_approx(float(s1["hull"]), 48.0),
		"normalize_summary keeps port and hull")
	ok(String(s1["line"]).find("999 g") != -1 and String(s1["line"]).find("DAY 12") != -1
			and String(s1["line"]).find("RAVENMOUTH") != -1
			and String(s1["line"]).find("HULL 48/60") != -1,
		"the summary line carries day, gold, port and hull", String(s1["line"]))
	ok(TitleMenu.normalize_summary({}).size() >= 6, "normalize_summary fills the defaults")
	var from_player: Dictionary = TitleMenu.summarize(
		{"gold": 999.0, "day": 12.0, "ship": {"hull": 48.0, "hull_max": 60.0}}, 4.0, "Ravenmouth")
	ok(is_equal_approx(float(from_player["gold"]), 999.0) and is_equal_approx(float(from_player["day"]), 12.0),
		"summarize() reads gold and day out of Game.player")
	ok(is_equal_approx(float(from_player["hull"]), 48.0) and is_equal_approx(float(from_player["hull_max"]), 60.0),
		"summarize() reads the hull out of player.ship")
	var no_ship: Dictionary = TitleMenu.summarize({"gold": 7.0, "hull": 33.0, "hull_max": 60.0}, 5.0)
	ok(is_equal_approx(float(no_ship["hull"]), 33.0), "summarize() falls back to player.hull")
	ok(String(no_ship["port"]) == "" and String(TitleMenu.save_line(no_ship)).find("HULL 33/60") != -1,
		"a summary with no port still reads", TitleMenu.save_line(no_ship))

	# ---------------------------------------------------------------- the live node
	var hits := Counter.new()
	var menu = TitleMenu.new()
	root.add_child(menu)
	await process_frame
	menu.picked.connect(func(a): hits.actions.append(String(a)))
	ok(menu.has_method("show"), "the menu exposes show(on, save_summary)")
	ok(not menu.is_open(), "the menu starts hidden")
	menu.show(true, {})
	await process_frame
	ok(menu.is_open(), "show(true, {}) shows the menu")
	var st_empty: Dictionary = menu.state()
	ok(not bool(st_empty["has_save"]) and (st_empty["save"] as Dictionary).is_empty(),
		"an empty summary means no save on disk")
	ok((st_empty["ids"] as Array) == ["new", "settings", "quit"],
		"without a save the rows are NEW VOYAGE / SETTINGS / QUIT", str(st_empty["ids"]))
	ok(not menu.pick("continue"), "CONTINUE cannot be picked without a save")
	ok(menu.row_button("continue") == null, "there is no CONTINUE button without a save")
	ok(hits.actions.is_empty(), "a refused pick emits nothing")

	# with a save: four rows, the summary, a real CONTINUE
	menu.show(true, SUMMARY)
	await process_frame
	var st: Dictionary = menu.state()
	ok(bool(st["has_save"]) and (st["ids"] as Array) == EXPECTED_IDS,
		"a save on disk offers CONTINUE / NEW VOYAGE / SETTINGS / QUIT", str(st["ids"]))
	ok((st["row_count"] as int) == 4, "state() counts four rows", str(st["row_count"]))
	var save: Dictionary = st["save"]
	ok(is_equal_approx(float(save["gold"]), 999.0), "state() publishes the save gold", str(save.get("gold")))
	ok(is_equal_approx(float(save["day"]), 12.0), "state() publishes the save day", str(save.get("day")))
	ok(String(save["port"]) == "Ravenmouth", "state() publishes the save port", String(save.get("port")))
	ok(is_equal_approx(float(save["hull"]), 48.0), "state() publishes the save hull", str(save.get("hull")))
	ok(String(save["line"]).find("999 g") != -1, "state() publishes the summary line", String(save["line"]))

	# the published rows are the 56 px rows inside the safe rect, and the state matches
	# the pure layout
	var safe0: Rect2 = rect_of(st["safe"])
	var state_rows: Array = st["rows"]
	var state_bad: Array = []
	var state_rects: Array = []
	for r in state_rows:
		var row: Dictionary = r
		var rr: Rect2 = rect_of(row["rect"])
		state_rects.append(rr)
		if rr.size.y < 56.0 or not safe0.encloses(rr):
			state_bad.append(String(row["id"]))
		if int(row["font"]) < 16:
			state_bad.append("%s font %d" % [row["id"], int(row["font"])])
		if not bool(row["enabled"]):
			state_bad.append("%s disabled" % row["id"])
	ok(state_bad.is_empty(), "state() rows are 56 px, enabled, inside the safe rect and >= 16 px type",
		str(state_bad))
	ok(state_rows.size() == 4 and not state_rects[0].intersects(state_rects[3]),
		"the state rows are four separate rects")
	var st_sz := Vector2(float(st["size"][0]), float(st["size"][1]))
	var lay0: Dictionary = TitleMenu.layout_for(st_sz, true)
	var pure_rects: Array = []
	for r in (lay0["rows"] as Array):
		pure_rects.append((r as Dictionary)["rect"])
	ok(state_rects == pure_rects, "state() rows are exactly layout_for()'s rows")
	var panel: Rect2 = rect_of(st["panel"])
	ok(panel.encloses(safe0), "the safe rect is inside the panel")

	# touch: real Buttons, 56 px, one per row, pressing one emits picked(action)
	var btns: Array = []
	for id in EXPECTED_IDS:
		var b: Button = menu.row_button(String(id))
		ok(b != null, "the %s row is a real Button" % String(id))
		if b != null:
			btns.append(b)
			ok(b.size.y >= 56.0 and b.size.x >= 200.0, "the %s button is a 56 px finger target" % String(id),
				"%.0fx%.0f" % [b.size.x, b.size.y])
			ok(rect_of(st["safe"]).encloses(Rect2(b.position, b.size)),
				"the %s button sits inside the safe rect" % String(id))
	ok(btns.size() == 4, "four row buttons exist", str(btns.size()))
	ok(menu._block != null and menu._block.mouse_filter == Control.MOUSE_FILTER_STOP,
		"an opaque stop sits under the rows so the HUD cannot be tapped through the title")
	ok(menu._layer != null and menu._layer.layer > 40, "the title layer is above the port sheet (40)",
		str(menu._layer.layer if menu._layer != null else -1))
	ok(menu.row_button("settings").get_parent() == menu._root,
		"the row buttons are children of the menu's own root")
	btns[0].pressed.emit()
	await process_frame
	ok(hits.actions == ["continue"], "pressing CONTINUE emits picked('continue')", str(hits.actions))
	ok(String(menu.state()["pressed"]) == "continue" and int(menu.state()["pressed_index"]) == 0,
		"state() publishes the row that was pressed")
	ok(bool((menu.state()["rows"][0] as Dictionary)["pressed"]),
		"the pressed row is flagged in the published rows")
	ok(String(menu.state()["selected"]) == "continue", "the pressed row becomes the selection")
	menu.press_row(2)
	await process_frame
	ok(hits.actions == ["continue", "settings"] and String(menu.state()["pressed"]) == "settings",
		"press_row(2) picks SETTINGS")
	ok(not menu.press_row(99), "an out-of-range row index is refused")

	# keyboard: UP/DOWN move, ENTER/SPACE confirm, ESC never closes the entry point
	menu.show(true, SUMMARY)
	await process_frame
	ok(String(menu.state()["selected"]) == "continue", "a fresh show selects CONTINUE")
	menu._unhandled_input(key_event(KEY_DOWN))
	await process_frame
	ok(String(menu.state()["selected"]) == "new", "DOWN moves the selection to NEW VOYAGE")
	menu._unhandled_input(key_event(KEY_DOWN))
	menu._unhandled_input(key_event(KEY_DOWN))
	await process_frame
	ok(String(menu.state()["selected"]) == "quit", "three DOWNs wrap to QUIT")
	menu._unhandled_input(key_event(KEY_DOWN))
	await process_frame
	ok(String(menu.state()["selected"]) == "continue", "a fourth DOWN wraps back to CONTINUE")
	menu._unhandled_input(key_event(KEY_UP))
	await process_frame
	ok(String(menu.state()["selected"]) == "quit", "UP from the top wraps to the bottom")
	menu._unhandled_input(key_event(KEY_W))
	await process_frame
	ok(String(menu.state()["selected"]) == "settings", "W moves up like UP")
	menu._unhandled_input(key_event(KEY_S))
	await process_frame
	ok(String(menu.state()["selected"]) == "quit", "S moves down like DOWN")
	var before: int = hits.actions.size()
	menu._unhandled_input(key_event(KEY_ENTER))
	await process_frame
	ok(hits.actions.size() == before + 1 and hits.actions[before] == "quit",
		"ENTER confirms the selected row", str(hits.actions))
	ok(String(menu.state()["pressed"]) == "quit", "state() reports QUIT as the pressed row")
	menu._unhandled_input(key_event(KEY_UP))
	menu._unhandled_input(key_event(KEY_SPACE))
	await process_frame
	ok(hits.actions[before + 1] == "settings", "SPACE confirms too", str(hits.actions))
	ok(menu.is_open(), "confirming does not close the title — the parent decides")
	# ESC is ignored: this is the entry point, close-free
	menu._unhandled_input(key_event(KEY_ESCAPE))
	await process_frame
	ok(menu.is_open() and bool(menu.state()["open"]), "ESC does not close the title")
	# keyboard input while hidden is ignored
	menu.show(false)
	await process_frame
	var count_hidden: int = hits.actions.size()
	menu._unhandled_input(key_event(KEY_ENTER))
	await process_frame
	ok(not menu.is_open() and hits.actions.size() == count_hidden,
		"a hidden title ignores input")
	ok(not menu.pick("new"), "a hidden title refuses pick()")
	ok(not bool(menu.state()["open"]) and not bool(menu.state()["visible"]), "show(false) hides the menu")
	ok(menu._layer != null and not menu._layer.visible, "the menu's canvas layer is hidden")

	# showing again with no save after a save: the rows rebuild (4 -> 3)
	menu.show(true, {})
	await process_frame
	ok((menu.state()["ids"] as Array) == ["new", "settings", "quit"],
		"showing again without a save drops CONTINUE", str(menu.state()["ids"]))
	ok(menu._btns.size() == 3, "the three-row layout rebuilt its buttons", str(menu._btns.size()))
	menu.show(true, SUMMARY)
	await process_frame
	ok(menu._btns.size() == 4 and (menu.state()["ids"] as Array) == EXPECTED_IDS,
		"showing with a save rebuilds the four-row layout")
	ok(int(menu.state()["pressed_index"]) == -1 and String(menu.state()["pressed"]) == "",
		"showing again clears the pressed row")
	ok(menu.is_open() and bool(menu.state()["open"]), "the title is open again")
	menu.show(false)
	await process_frame

	# ---------------------------------------------------------------- source guards
	var src: String = FileAccess.get_file_as_string("res://scripts/ui/title_menu.gd")
	ok(src.begins_with("extends Node"), "the menu is a Node, so show(on, save_summary) is its own")
	ok(src.find("signal picked(action: String)") != -1, "the menu publishes signal picked(action)")
	ok(src.find("func show(on: bool, save_summary: Dictionary = {}) -> void") != -1,
		"show(on, save_summary) has the contracted signature")
	ok(src.find("func state() -> Dictionary") != -1, "state() is public")
	ok(src.find("func summarize(") != -1, "summarize() is public for the orchestrator")
	ok(src.find("\"continue\"") != -1 and src.find("\"new\"") != -1
			and src.find("\"settings\"") != -1 and src.find("\"quit\"") != -1,
		"the four actions are continue / new / settings / quit")
	ok(src.find("const SAFE := 24.0") != -1 and src.find("const ROW_H := 56.0") != -1,
		"the 24 px safe rect and the 56 px row are named constants")
	ok(src.find("CanvasLayer.new()") != -1 and src.find("layer = LAYER") != -1,
		"the menu owns its own canvas layer")
	var code: String = ""
	for ln in src.split("\n"):
		var line: String = String(ln)
		if not line.strip_edges().begins_with("#"):
			code += line + "\n"
	ok(code.find("Game.") == -1 and code.find("Save.") == -1 and code.find("Bus.") == -1,
		"no autoload is named outside comments")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
