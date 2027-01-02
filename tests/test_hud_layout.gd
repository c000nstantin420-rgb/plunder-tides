extends SceneTree
## HUD / panel layout + dock-sheet input contract.
##
## The defect this suite pins down, from the playtest notes:
##   "Und das Menue um irgendwo anzudocken, ueberlappt sich mit ganz vielen vielen
##    anderen Menues und reagiert auch gar nicht generell"
##   "Zum Beispiel auch der Schliessungknopf im Crew Menue ueberlappt auch wieder
##    ueber andere Sachen"
##
## So, per resolution (1280x800 tablet, 1024x768 small landscape window, 700x500 short
## window, 720x1280 portrait phone):
##   * no two visible panel rects intersect (area > 0);
##   * every panel is inside the screen with a margin;
##   * every interactive control is at least 56 px tall and inside the screen;
##   * no two controls intersect;
##   * the dock sheet, the crew screen, the settings panel and the chart each put their
##     64 px close button 24 px inside their own plate, and it is the top-most control;
##   * while a modal is open the HUD's panels and controls are gone (hidden), so a tap
##     cannot land on a button behind the modal.
##
## And the input contract, exercised through the real Godot GUI path (not by calling a
## handler): press the HUD DOCK control -> the sheet opens; press a row -> the row's
## callback runs and the game state changes; press the sheet's close button -> the HUD
## comes back.
##
## Run: godot --headless --path . --script tests/test_hud_layout.gd

const HUD = preload("res://scripts/ui/hud.gd")
const PortMenu = preload("res://scripts/ui/port_menu.gd")
const CrewScreen = preload("res://scripts/ui/crew_screen.gd")
const SettingsScreen = preload("res://scripts/ui/settings_screen.gd")
const Chart = preload("res://scripts/ui/chart.gd")

## The four shapes the game has to survive. Canvas coordinates, which is what the HUD
## lays out in: with `canvas_items`/`expand` stretch a 1024x768 window really is a
## 1280x960 canvas, and a 720x1280 phone a 1280x2275 one — those are audited too.
const SIZES: Array = [Vector2(1280, 800), Vector2(1024, 768), Vector2(700, 500), Vector2(720, 1280)]
const CANVAS_FROM_WINDOW: Array = [Vector2(1280, 960), Vector2(1280, 914), Vector2(1280, 2275)]
const MIN_TOUCH := 56.0
const MARGIN := 16.0
## test_course.gd pins the wind/helm plate to a 12 px right margin at 1280x800
## ("the panel keeps a 12 px margin on the right"), so the plate's floor is 12 while
## every control keeps the full 16. Anything else must clear 16.
const PLATE_FLOOR := 12.0
const CLOSE_PX := 64.0
const CLOSE_INSET := 24.0

var passes: int = 0
var fails: int = 0
var _collisions: Array = []

## A stub of the three things the HUD reads from `main`, so the dock path can be driven
## without a world, a ship or an autoload.
class StubMain extends Node:
	var hud = null
	var gold: float = 100.0
	var bought: Array = []
	var docked: int = 0
	var cut_ready: bool = false
	var cut_calls: Array = []
	func hud_state() -> Dictionary:
		return {
			"gold": int(gold), "renown": 5, "title": "Deckhand", "crew": 12, "crew_max": 20,
			"ship_name": "Test Bark", "ship_class": "Bark", "hull": 80.0, "hull_max": 100.0,
			"sail_hp": 1.0, "water": 0.0, "leaks": 0, "pumpers": 0, "stash": 0.0, "deaths": 0,
			"days_food": 10.0, "days_water": 8.0, "rations": 20, "water_store": 16,
			"mutiny_risk": 0.1, "cargo_ratio": 0.2, "cargo_used": 10, "cargo_cap": 50,
			"kn_lost": 0.4, "region": "Open Sea", "danger": 0.2,
			"prompt": "DOCK  ·  Port Royal", "at_port": true, "port_name": "Port Royal",
			"rep_here": 12.0, "in_combat": false, "action": "board",
			"course": "NE 040", "course_on": false, "course_deg": 40.0,
			"wind": {"dir": Vector2(1, 0), "speed": 6.0}, "point": "broad_reach",
			"speed_kn": 4.0, "log": [], "tip": "", "blips": [], "whale_hint": "",
			"engage_range": 400.0, "enemy_dist_m": -1.0, "dig_ready": false,
			"engage_prompt": "", "action_hint": "",
		}
	func engage_label() -> String:
		return "BOARD"
	func whale_hint() -> String:
		return ""
	func whale_cut_ready() -> bool:
		return cut_ready
	func _whale_cut(one: bool) -> void:
		cut_calls.append(one)
	func on_dock_pressed() -> void:
		docked += 1
		var opts: Array = []
		for label in ["Market", "Shipyard", "Tavern", "Governor", "Charts & shore", "Prisoners (2)", "Set sail"]:
			var lbl: String = label
			opts.append({"label": lbl, "cb": func():
				bought.append(lbl)
				gold += 25.0})
		hud.set_dialog({"title": "Port Royal",
			"text": "The quay stinks of tar, salt and other men's business.",
			"options": opts})


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func _r(v: Variant) -> Rect2:
	if v is Rect2:
		return v
	if v is Array and (v as Array).size() >= 4:
		var a: Array = v
		return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	return Rect2()


func _overlap(a: Rect2, b: Rect2) -> float:
	var x: float = maxf(a.position.x, b.position.x)
	var y: float = maxf(a.position.y, b.position.y)
	var r: float = minf(a.end.x, b.end.x)
	var bo: float = minf(a.end.y, b.end.y)
	return maxf(0.0, r - x) * maxf(0.0, bo - y)


func _margins(r: Rect2, sz: Vector2) -> String:
	return "L%.0f T%.0f R%.0f B%.0f" % [r.position.x, r.position.y, sz.x - r.end.x, sz.y - r.end.y]


func _inside(r: Rect2, sz: Vector2, m: float) -> bool:
	return r.position.x >= m - 0.01 and r.position.y >= m - 0.01 \
		and r.end.x <= sz.x - m + 0.01 and r.end.y <= sz.y - m + 0.01


# --------------------------------------------------------------------------- panels

func _check_layout(sz: Vector2, hud) -> void:
	var L: Dictionary = hud.layout_for(sz)
	var panels: Dictionary = L["panels"]
	var controls: Dictionary = L["controls"]
	print("")
	print("=== %dx%d   mode=%s   panels=%d controls=%d" % [int(sz.x), int(sz.y), String(L["mode"]),
		panels.size(), controls.size()])
	ok(not panels.is_empty(), "%dx%d publishes panels" % [int(sz.x), int(sz.y)], str(panels.keys()))
	ok(not controls.is_empty(), "%dx%d publishes controls" % [int(sz.x), int(sz.y)], str(controls.keys()))
	# --- the rect table, and every panel's margins
	for k in panels:
		var r: Rect2 = panels[k]
		var floor_m: float = PLATE_FLOOR if String(k) == "helm" else MARGIN
		ok(_inside(r, sz, floor_m), "%dx%d panel '%s' is inside the screen" % [int(sz.x), int(sz.y), String(k)],
			"%s  %s" % [str(r), _margins(r, sz)])
		ok(r.size.x >= 20.0 and r.size.y >= 20.0, "%dx%d panel '%s' has a real size" % [int(sz.x), int(sz.y), String(k)],
			"%.0fx%.0f" % [r.size.x, r.size.y])
	# --- no two panels intersect
	var keys: Array = panels.keys()
	var bad: Array = []
	var worst: float = 0.0
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			var a: Rect2 = panels[keys[i]]
			var b: Rect2 = panels[keys[j]]
			var ov: float = _overlap(a, b)
			if ov > 0.001:
				bad.append("%s/%s %.0f" % [String(keys[i]), String(keys[j]), ov])
				worst = maxf(worst, ov)
	if bad.is_empty():
		print("  collisions: none (%d pairs checked)" % (keys.size() * (keys.size() - 1) / 2))
	else:
		print("  COLLISIONS: " + ", ".join(bad))
	_collisions.append([sz, bad])
	ok(bad.is_empty(), "%dx%d no two panels overlap" % [int(sz.x), int(sz.y)],
		"worst overlap %.0f px2" % worst if not bad.is_empty() else "%d pairs clear" % (keys.size() * (keys.size() - 1) / 2))
	# --- the top bar band is chrome: no panel may draw in it
	var topbar: Rect2 = L["topbar"]
	var in_bar: Array = []
	for k in keys:
		if _overlap(panels[k], topbar) > 0.001:
			in_bar.append(String(k))
	ok(in_bar.is_empty(), "%dx%d no panel draws in the top bar" % [int(sz.x), int(sz.y)], str(in_bar))
	# --- every control is a finger target, on screen, and clear of the others
	var ckeys: Array = controls.keys()
	var tiny: Array = []
	var off: Array = []
	for k in ckeys:
		var r: Rect2 = controls[k]
		if r.size.y < MIN_TOUCH - 0.01 or r.size.x < MIN_TOUCH - 0.01:
			tiny.append("%s %.0fx%.0f" % [String(k), r.size.x, r.size.y])
		if not _inside(r, sz, MARGIN):
			off.append("%s %s" % [String(k), _margins(r, sz)])
	ok(tiny.is_empty(), "%dx%d every control is at least %d px" % [int(sz.x), int(sz.y), int(MIN_TOUCH)],
		str(tiny))
	ok(off.is_empty(), "%dx%d every control is inside the screen" % [int(sz.x), int(sz.y)], str(off))
	var cbad: Array = []
	for i in ckeys.size():
		for j in range(i + 1, ckeys.size()):
			var ov2: float = _overlap(controls[ckeys[i]], controls[ckeys[j]])
			if ov2 > 0.001:
				cbad.append("%s/%s %.0f" % [String(ckeys[i]), String(ckeys[j]), ov2])
	ok(cbad.is_empty(), "%dx%d no two controls overlap" % [int(sz.x), int(sz.y)], str(cbad))
	# --- the six helm-strip controls live inside the wind/helm plate
	var plate: Rect2 = L["helm"]
	var outside_plate: Array = []
	if plate.size.x < 1.0:
		plate = Rect2(0, 0, sz.x, sz.y)
	for k in ["course_left5", "course_left1", "course_right1", "course_right5", "auto", "set_course"]:
		if not controls.has(k):
			outside_plate.append(k + "(missing)")
			continue
		if _overlap(controls[k], plate) < controls[k].get_area() - 0.01:
			outside_plate.append(String(k))
	ok(outside_plate.is_empty(), "%dx%d the helm strip sits inside the helm plate" % [int(sz.x), int(sz.y)],
		str(outside_plate))
	# --- the axe: both cut controls exist and are finger-sized in every layout
	for cid in ["cut", "cut_one"]:
		ok(controls.has(cid), "%dx%d publishes control '%s'" % [int(sz.x), int(sz.y), String(cid)])
		if controls.has(cid):
			var cr: Rect2 = controls[cid]
			ok(cr.size.x >= MIN_TOUCH - 0.01 and cr.size.y >= MIN_TOUCH - 0.01,
				"%dx%d '%s' is at least %d px" % [int(sz.x), int(sz.y), String(cid), int(MIN_TOUCH)],
				"%.0fx%.0f  %s" % [cr.size.x, cr.size.y, str(cr)])
	# --- the helm label must fit the cell it is drawn in, chrome included. "AUTO-HELM"
	#     needed 102 px and clipped to "AUTO-HEL" in the 76 px tablet cell.
	var helm_r: Rect2 = controls.get("helm", Rect2())
	var hfont: Font = hud._font if hud._font != null else ThemeDB.fallback_font
	for st_on in [false, true]:
		var hlab: String = String(hud.helm_label(bool(st_on)))
		var hw: float = hfont.get_string_size(hlab, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		ok(helm_r.size.x >= 1.0 and hw + HUD.BTN_CHROME_W <= helm_r.size.x + 0.01,
			"%dx%d helm label '%s' fits its cell" % [int(sz.x), int(sz.y), hlab],
			"text %.1f + chrome %.0f = %.1f <= cell %.1f" % [hw, HUD.BTN_CHROME_W, hw + HUD.BTN_CHROME_W, helm_r.size.x])
	# --- controls that are not part of the helm strip must not sit on any panel plate
	var on_plate: Array = []
	for k in ckeys:
		if String(k).begins_with("course_") or String(k) == "auto" or String(k) == "set_course":
			continue
		for pn in panels:
			if pn == "joystick":
				continue
			if _overlap(controls[k], panels[pn]) > 0.001:
				on_plate.append("%s on %s" % [String(k), String(pn)])
	ok(on_plate.is_empty(), "%dx%d no control sits on a panel plate" % [int(sz.x), int(sz.y)], str(on_plate))


# --------------------------------------------------------------------------- sheet

func _check_sheet(sz: Vector2) -> void:
	var m := PortMenu.new()
	var lay: Dictionary = m.layout_for(sz, 7, 34.0)
	var plate: Rect2 = lay["plate"]
	var close_r: Rect2 = lay["close"]
	var rows: Array = lay["rows"]
	print("  sheet %dx%d: plate=%s close=%s rows=%d cols=%d" % [int(sz.x), int(sz.y), str(plate), str(close_r),
		rows.size(), int(lay["cols"])])
	ok(_inside(plate, sz, CLOSE_INSET), "%dx%d sheet plate keeps a 24 px safe margin" % [int(sz.x), int(sz.y)],
		_margins(plate, sz))
	var small: Array = []
	for i in rows.size():
		var r: Rect2 = rows[i]
		if r.size.y < MIN_TOUCH - 0.01:
			small.append("%d:%.0f" % [i, r.size.y])
	ok(small.is_empty(), "%dx%d every sheet row is %d px tall" % [int(sz.x), int(sz.y), int(MIN_TOUCH)], str(small))
	var spill: Array = []
	for i in rows.size():
		if not plate.grow(0.01).encloses(rows[i] as Rect2):
			spill.append(str(i))
	ok(spill.is_empty(), "%dx%d every sheet row is inside the plate" % [int(sz.x), int(sz.y)], str(spill))
	ok(near(close_r.size.x, CLOSE_PX) and near(close_r.size.y, CLOSE_PX),
		"%dx%d sheet close button is 64x64" % [int(sz.x), int(sz.y)], str(close_r.size))
	ok(near(close_r.position.x, plate.end.x - CLOSE_INSET - CLOSE_PX) and near(close_r.position.y, plate.position.y + CLOSE_INSET),
		"%dx%d sheet close button is 24 px inside the plate corner" % [int(sz.x), int(sz.y)], str(close_r.position))
	ok(plate.grow(0.01).encloses(close_r), "%dx%d sheet close button is inside the plate" % [int(sz.x), int(sz.y)])
	var on_close: Array = []
	for i in rows.size():
		if _overlap(rows[i] as Rect2, close_r) > 0.001:
			on_close.append(str(i))
	ok(on_close.is_empty(), "%dx%d no sheet row sits under the close button" % [int(sz.x), int(sz.y)], str(on_close))
	m.free()


func near(a: float, b: float, eps: float = 0.01) -> bool:
	return absf(a - b) <= eps


# --------------------------------------------------------------------------- crew / settings / chart

func _check_crew(sz: Vector2, crew) -> void:
	var lay: Dictionary = crew.layout_for(sz)
	var roster: Rect2 = lay["roster"]
	var side: Rect2 = lay["side"]
	var muster: Rect2 = lay["muster"]
	var close_r: Rect2 = lay["close"]
	ok(_overlap(roster, side) <= 0.001 and _overlap(roster, muster) <= 0.001 and _overlap(side, muster) <= 0.001,
		"%dx%d crew panel: roster, side column and muster strip do not overlap" % [int(sz.x), int(sz.y)],
		"roster=%s side=%s muster=%s" % [str(roster), str(side), str(muster)])
	ok(near(close_r.size.x, CLOSE_PX) and near(close_r.size.y, CLOSE_PX),
		"%dx%d crew close button is 64x64" % [int(sz.x), int(sz.y)], str(close_r.size))
	ok(near(close_r.position.x, sz.x - CLOSE_INSET - CLOSE_PX) and near(close_r.position.y, CLOSE_INSET),
		"%dx%d crew close button is 24 px in from the corner" % [int(sz.x), int(sz.y)], str(close_r.position))
	var on_close: Array = []
	for pair in [["roster", roster], ["side", side], ["muster", muster]]:
		if _overlap(pair[1], close_r) > 0.001:
			on_close.append(String(pair[0]))
	ok(on_close.is_empty(), "%dx%d crew close button overlaps no crew panel" % [int(sz.x), int(sz.y)], str(on_close))


func _check_settings(sz: Vector2) -> void:
	var lay: Dictionary = SettingsScreen.layout_for(sz)
	var close_r: Rect2 = lay["close"]
	var rows: Array = lay["rows"]
	var bad: Array = []
	for i in rows.size():
		var a: Rect2 = (rows[i] as Dictionary)["rect"]
		for j in range(i + 1, rows.size()):
			var b: Rect2 = (rows[j] as Dictionary)["rect"]
			if _overlap(a, b) > 0.001:
				bad.append("%s/%s" % [String((rows[i] as Dictionary)["id"]), String((rows[j] as Dictionary)["id"])])
	ok(bad.is_empty(), "%dx%d settings rows do not overlap" % [int(sz.x), int(sz.y)], str(bad))
	ok(near(close_r.size.x, CLOSE_PX) and near(close_r.size.y, CLOSE_PX),
		"%dx%d settings close button is 64x64" % [int(sz.x), int(sz.y)], str(close_r.size))
	ok(near(close_r.position.x, sz.x - 16.0 - CLOSE_PX - 8.0) and near(close_r.position.y, 24.0),
		"%dx%d settings close button is 24 px in from the corner" % [int(sz.x), int(sz.y)], str(close_r.position))
	var on_close: Array = []
	for r in rows:
		if _overlap((r as Dictionary)["rect"], close_r) > 0.001:
			on_close.append(String((r as Dictionary)["id"]))
	ok(on_close.is_empty(), "%dx%d settings close button overlaps no row" % [int(sz.x), int(sz.y)], str(on_close))
	var tiny: Array = []
	for r in rows:
		if (r as Dictionary)["rect"].size.y < MIN_TOUCH - 0.01:
			tiny.append(String((r as Dictionary)["id"]))
	ok(tiny.is_empty(), "%dx%d every settings row is at least %d px tall" % [int(sz.x), int(sz.y), int(MIN_TOUCH)], str(tiny))


func _check_chart(sz: Vector2, chart) -> void:
	var L: Dictionary = chart.layout(sz)
	var area: Rect2 = L["area"]
	var safe: Rect2 = L["safe"]
	var close_r: Rect2 = chart.close_rect(sz)
	ok(safe.grow(0.01).encloses(area), "%dx%d chart plate is inside its safe rect" % [int(sz.x), int(sz.y)],
		"area=%s safe=%s" % [str(area), str(safe)])
	ok(near(close_r.size.x, CLOSE_PX) and near(close_r.size.y, CLOSE_PX),
		"%dx%d chart close button is 64x64" % [int(sz.x), int(sz.y)], str(close_r.size))
	ok(near(close_r.position.x, sz.x - 24.0 - CLOSE_PX) and near(close_r.position.y, 24.0),
		"%dx%d chart close button is 24 px in from the corner" % [int(sz.x), int(sz.y)], str(close_r.position))
	ok(_overlap(area, close_r) <= 0.001, "%dx%d chart close button is clear of the chart plate" % [int(sz.x), int(sz.y)],
		str(close_r))


# --------------------------------------------------------------------------- input

func _window_scale(hud) -> float:
	var win: Vector2 = Vector2(root.size)
	var canvas: Vector2 = hud.root_ctl.size
	if canvas.x < 1.0 or canvas.y < 1.0:
		return 1.0
	return minf(win.x / canvas.x, win.y / canvas.y)


func _click(hud, p_canvas: Vector2) -> void:
	var s: float = _window_scale(hud)
	var p: Vector2 = p_canvas * s
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = p
	down.global_position = p
	Input.parse_input_event(down)
	await process_frame
	await process_frame
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = p
	up.global_position = p
	Input.parse_input_event(up)
	await process_frame
	await process_frame


func _visible_controls(hud) -> Array:
	var out: Array = []
	for id in hud._touch_btns:
		var b = hud._touch_btns[id]
		if b != null and is_instance_valid(b) and b.is_visible_in_tree():
			out.append(String(id))
	return out


# --------------------------------------------------------------------------- run

func _run() -> void:
	var hud = HUD.new()
	root.add_child(hud)
	var stub := StubMain.new()
	stub.hud = hud
	root.add_child(stub)
	hud.main = stub
	root.size = Vector2i(1280, 800)
	await process_frame
	await process_frame
	await process_frame

	# ---------------------------------------------------------------- 1. layout tables
	for sz in SIZES:
		_check_layout(sz, hud)
	# the canvas a window really produces under canvas_items/expand stretch
	for sz in CANVAS_FROM_WINDOW:
		_check_layout(sz, hud)

	# the live HUD must be laid out exactly as the table says (the table is not a claim)
	var live_sz: Vector2 = hud.root_ctl.size
	var live: Dictionary = hud.layout_for(live_sz)["controls"]
	var drift: Array = []
	for id in hud._touch_btns:
		var b = hud._touch_btns[id]
		if b == null or not is_instance_valid(b):
			continue
		if not live.has(String(id)):
			continue
		var want: Rect2 = live[String(id)]
		if not b.position.is_equal_approx(want.position) or not b.size.is_equal_approx(want.size):
			drift.append("%s want %s got %s" % [String(id), str(want), str(Rect2(b.position, b.size))])
	ok(drift.is_empty(), "the live HUD rects are the published rects (1280x800)", str(drift))
	ok(hud.panels.size() >= 8, "the live HUD publishes its panel rects", str(hud.panels.size()))
	ok(hud._helm_panel.is_equal_approx(hud._helm_panel_rect(live_sz)),
		"the drawn helm panel is the laid-out panel", str(hud._helm_panel))

	# ---------------------------------------------------------------- 2. the sheet itself
	for sz in SIZES:
		_check_sheet(sz)

	# ---------------------------------------------------------------- 3. the other modals
	var crew = CrewScreen.new()
	root.add_child(crew)
	await process_frame
	var chart = Chart.new()
	root.add_child(chart)
	await process_frame
	chart.hud_node = hud
	chart.main = stub
	for sz in SIZES:
		_check_crew(sz, crew)
		_check_settings(sz)
		_check_chart(sz, chart)

	# settings: the close button is built after the rows, so it is the top-most control
	var settings = SettingsScreen.new()
	root.add_child(settings)
	await process_frame
	var s_kids: Array = settings._root.get_children()
	ok(s_kids.size() >= 2 and s_kids[s_kids.size() - 1] is Button,
		"settings close button is the last child (top-most) of its panel",
		String(s_kids[s_kids.size() - 1].name) if s_kids.size() > 0 else "none")
	ok(settings._block != null and settings._block.mouse_filter == Control.MOUSE_FILTER_STOP,
		"the settings panel takes the pointer while it is open")
	settings.queue_free()
	await process_frame

	# crew close button is the last child of its layer = top-most control of that panel
	var crew_kids: Array = crew.get_children()
	ok(crew_kids.size() >= 2 and crew_kids[crew_kids.size() - 1] is Button,
		"crew close button is the last child (top-most) of the crew layer",
		String(crew_kids[crew_kids.size() - 1].name) if crew_kids.size() > 0 else "none")
	ok(crew._block != null and crew._block.mouse_filter == Control.MOUSE_FILTER_STOP,
		"the crew panel takes the pointer while it is open")

	# ---------------------------------------------------------------- 4. the dock path
	ok(hud.port_menu != null and is_instance_valid(hud.port_menu), "the HUD owns a port sheet")
	ok(hud.port_menu.layer > 22, "the port sheet sits above chart, crew and settings",
		"layer %d" % hud.port_menu.layer)
	var dock_btn: Button = hud._touch_btns.get("dock")
	ok(dock_btn != null and dock_btn.visible, "the DOCK control is visible while a harbour is in reach")
	ok(dock_btn != null and dock_btn.button_down.get_connections().size() >= 1,
		"the DOCK control opens the sheet on press-down (the FIRE path)")

	var before: int = stub.docked
	var centre: Vector2 = dock_btn.get_global_rect().get_center()
	await _click(hud, centre)
	ok(stub.docked == before + 1, "pressing the HUD DOCK control reaches main.on_dock_pressed()",
		"%d -> %d" % [before, stub.docked])
	ok(hud.port_menu.is_open(), "the port sheet is open after the DOCK press")
	ok(hud.modal_open, "the HUD knows a modal owns the screen")
	ok(not hud.root_ctl.visible, "the HUD layer is hidden while the sheet is open")
	ok(not hud.joy.visible, "the joystick is hidden while the sheet is open")
	var still_visible: Array = _visible_controls(hud)
	ok(still_visible.is_empty(), "no HUD control is visible behind the sheet", str(still_visible))
	ok(hud.port_menu.close_btn != null and hud.port_menu.close_btn.is_visible_in_tree(),
		"the sheet's close button is on screen")
	ok(hud.port_menu.close_btn.get_index() == hud.port_menu.get_child_count() - 1,
		"the sheet close button is the top-most child of the sheet")
	ok(hud.port_menu.close_btn.size.is_equal_approx(Vector2(CLOSE_PX, CLOSE_PX)),
		"the sheet close button is 64x64", str(hud.port_menu.close_btn.size))
	var sheet_plate: Rect2 = hud.port_menu.plate
	ok(_inside(sheet_plate, live_sz, CLOSE_INSET), "the sheet plate is inside the safe rect",
		_margins(sheet_plate, live_sz))
	# rows: a real Button each, a handler each, 56 px each, inside the plate
	var rows: Array = hud.port_menu.rows
	ok(rows.size() >= 5, "the sheet carries the port's rows", str(rows.size()))
	var row_small: Array = []
	var row_no_handler: Array = []
	var row_out: Array = []
	for i in hud.port_menu.row_buttons.size():
		var b: Button = hud.port_menu.row_buttons[i]
		if b.size.y < MIN_TOUCH - 0.01:
			row_small.append("%d:%.0f" % [i, b.size.y])
		if b.pressed.get_connections().size() < 1:
			row_no_handler.append(str(i))
		if not sheet_plate.grow(0.01).encloses(Rect2(b.position, b.size)):
			row_out.append(str(i))
	ok(row_small.is_empty(), "every sheet row is at least %d px tall" % int(MIN_TOUCH), str(row_small))
	ok(row_no_handler.is_empty(), "every sheet row has a press handler", str(row_no_handler))
	ok(row_out.is_empty(), "every sheet row is inside the plate", str(row_out))
	var on_close: Array = []
	for i in hud.port_menu.row_buttons.size():
		if _overlap(Rect2(hud.port_menu.row_buttons[i].position, hud.port_menu.row_buttons[i].size),
				Rect2(hud.port_menu.close_rect.position, hud.port_menu.close_rect.size)) > 0.001:
			on_close.append(str(i))
	ok(on_close.is_empty(), "no sheet row sits under the sheet's close button", str(on_close))
	var row_pairs: Array = []
	for i in hud.port_menu.row_buttons.size():
		for j in range(i + 1, hud.port_menu.row_buttons.size()):
			var ra: Rect2 = Rect2(hud.port_menu.row_buttons[i].position, hud.port_menu.row_buttons[i].size)
			var rb: Rect2 = Rect2(hud.port_menu.row_buttons[j].position, hud.port_menu.row_buttons[j].size)
			if _overlap(ra, rb) > 0.001:
				row_pairs.append("%d/%d" % [i, j])
	ok(row_pairs.is_empty(), "no two sheet rows overlap", str(row_pairs))
	# the panels are not merely behind the plate: they are gone from the screen
	ok(hud.panels.size() >= 8 and not hud.root_ctl.visible,
		"every HUD panel is hidden while the sheet is open, not drawn under it",
		"%d panels, hud.visible=%s" % [hud.panels.size(), str(hud.root_ctl.visible)])
	ok(hud.onboarding == null or not hud.onboarding.is_open() or hud.port_menu.layer > hud.onboarding.layer,
		"the sheet is above the tutorial card as well", "layer %d" % hud.port_menu.layer)

	# press the first row through the GUI: the option's callback must run
	var gold0: float = stub.gold
	var bought0: int = stub.bought.size()
	var row0: Button = hud.port_menu.row_buttons[0]
	await _click(hud, row0.get_global_rect().get_center())
	ok(stub.bought.size() == bought0 + 1, "a press on the centre of a row runs that row's handler",
		"%d -> %d" % [bought0, stub.bought.size()])
	ok(near(stub.gold, gold0 + 25.0), "the row's handler changed the game state (gold)",
		"%.0f -> %.0f" % [gold0, stub.gold])
	# and the last row, to prove it is not only the first cell that is wired
	var gold1: float = stub.gold
	var last_row: Button = hud.port_menu.row_buttons[hud.port_menu.row_buttons.size() - 1]
	await _click(hud, last_row.get_global_rect().get_center())
	ok(near(stub.gold, gold1 + 25.0), "the bottom row of the sheet is wired too", "%.0f -> %.0f" % [gold1, stub.gold])

	# close it with its own button: the HUD must come back exactly as it was
	await _click(hud, hud.port_menu.close_btn.get_global_rect().get_center())
	ok(not hud.port_menu.is_open(), "the sheet's close button closes the sheet")
	ok(not hud.modal_open, "the modal flag is cleared")
	ok(hud.root_ctl.visible, "the HUD layer is back after the sheet closes")
	ok(hud.joy.visible, "the joystick is back after the sheet closes")
	ok(hud._touch_btns["board"].visible and hud._touch_btns["dock"].visible,
		"the HUD controls are back after the sheet closes")
	ok(hud.dialog.is_empty(), "closing the sheet clears the dialog state main reads")

	# the sheet's callback may itself call set_dialog (Back to the quay): reopening must
	# not double-add rows or leave a stale plate
	hud.set_dialog({"title": "Market — Port Royal", "text": "Prices move.",
		"options": [{"label": "Buy", "cb": func(): pass}, {"label": "Back", "cb": func(): pass}]})
	await process_frame
	ok(hud.port_menu.rows.size() == 2, "a second sheet replaces the first instead of stacking",
		str(hud.port_menu.rows.size()))
	hud.set_dialog({})
	await process_frame
	ok(hud._dlg_btns.is_empty() and hud._dlg_extra.is_empty(), "closing frees the sheet's buttons")

	# ---------------------------------------------------------------- 5. modal parity with the chart
	chart.show_chart()
	await process_frame
	ok(chart.is_open() and not hud.visible, "the chart hides the HUD while it is open")
	chart.hide_chart()
	await process_frame
	ok(not chart.is_open() and hud.visible, "closing the chart restores the HUD")
	# and the sheet wins over an open chart: a dock press must not be buried under it
	chart.show_chart()
	await process_frame
	hud.set_dialog({"title": "Port Royal", "text": "The quay.", "options": [{"label": "Set sail", "cb": func(): pass}]})
	await process_frame
	ok(hud.port_menu.is_open() and hud.port_menu.visible,
		"the sheet opens above an open chart instead of under it")
	ok(hud.port_menu.layer > chart.layer, "the sheet's layer is above the chart's",
		"%d > %d" % [hud.port_menu.layer, chart.layer])
	ok(hud.visible and hud.visible and hud.port_menu.visible,
		"the sheet is actually drawn while the chart hid the HUD layer",
		"hud.visible=%s sheet.visible=%s" % [str(hud.visible), str(hud.visible and hud.port_menu.visible)])
	hud.set_dialog({})
	await process_frame
	ok(not hud.visible, "closing the sheet gives the HUD back to the chart's hidden state")
	chart.hide_chart()
	await process_frame
	ok(hud.visible, "closing the chart after the sheet restores the HUD")

	# ---------------------------------------------------------------- 6. the axe (playtest 2)
	# The two cut verbs were keyboard-only. Both controls must exist, stay off the screen
	# until a line is fast, publish 56 px rects that collide with nothing, and call
	# main._whale_cut with the verb their label names.
	var cut_btn = hud._touch_btns.get("cut")
	var cut1_btn = hud._touch_btns.get("cut_one")
	ok(cut_btn is Button and cut1_btn is Button, "the HUD carries a CUT and a CUT ONE control",
		"%s / %s" % [str(cut_btn), str(cut1_btn)])
	ok(cut_btn is Button and String((cut_btn as Button).text) == "CUT [X]",
		"the cut control reads CUT [X]", String((cut_btn as Button).text) if cut_btn is Button else "missing")
	ok(cut1_btn is Button and String((cut1_btn as Button).text) == "CUT ONE [V]",
		"the cut-one control reads CUT ONE [V]", String((cut1_btn as Button).text) if cut1_btn is Button else "missing")
	# nothing fast: not published, not drawn, even with a harbour in reach
	stub.cut_ready = false
	await process_frame
	await process_frame
	var r_off: Dictionary = hud.touch_rects()
	ok(not r_off.has("cut") and not r_off.has("cut_one"),
		"no CUT control is published while nothing is fast", str(r_off.keys()))
	ok(cut_btn is Button and cut1_btn is Button and not (cut_btn as Button).visible and not (cut1_btn as Button).visible,
		"both cut controls are hidden while nothing is fast",
		"cut=%s cut_one=%s" % [str((cut_btn as Button).visible), str((cut1_btn as Button).visible)])
	# a line is fast: both appear, 56 px, and clear of every other published target
	stub.cut_ready = true
	await process_frame
	await process_frame
	var r_on: Dictionary = hud.touch_rects()
	ok(r_on.has("cut") and r_on.has("cut_one"), "a fast line publishes both cut controls", str(r_on.keys()))
	for cid in ["cut", "cut_one"]:
		if not r_on.has(cid):
			continue
		var pr: Array = r_on[cid]
		ok(float(pr[2]) >= MIN_TOUCH - 0.01 and float(pr[3]) >= MIN_TOUCH - 0.01,
			"published '%s' rect is at least %d px" % [String(cid), int(MIN_TOUCH)],
			"%dx%d at %.0f,%.0f" % [int(pr[2]), int(pr[3]), float(pr[0]), float(pr[1])])
		var box: Rect2 = _r(pr)
		var hits: Array = []
		for other in r_on:
			if String(other) == String(cid):
				continue
			if _overlap(box, _r(r_on[other])) > 0.001:
				hits.append(String(other))
		ok(hits.is_empty(), "published '%s' overlaps no other touch target" % String(cid), str(hits))
		ok(_inside(box, live_sz, MARGIN), "published '%s' is inside the screen" % String(cid), _margins(box, live_sz))
	# the drawn helm label is the published one (the clipped "AUTO-HELM" is gone)
	var helm_btn = hud._touch_btns.get("helm")
	ok(helm_btn is Button and String((helm_btn as Button).text) == String(hud.helm_label(false)),
		"the helm control draws the published label",
		String((helm_btn as Button).text) if helm_btn is Button else "missing")
	# press through the real GUI path: each button reaches the verb its label names
	var c0: int = stub.cut_calls.size()
	await _click(hud, (cut_btn as Button).get_global_rect().get_center())
	ok(stub.cut_calls.size() == c0 + 1 and bool(stub.cut_calls[stub.cut_calls.size() - 1]) == false,
		"pressing CUT calls main._whale_cut(false)", str(stub.cut_calls))
	var c1: int = stub.cut_calls.size()
	await _click(hud, (cut1_btn as Button).get_global_rect().get_center())
	ok(stub.cut_calls.size() == c1 + 1 and bool(stub.cut_calls[stub.cut_calls.size() - 1]) == true,
		"pressing CUT ONE calls main._whale_cut(true)", str(stub.cut_calls))
	ok(stub.cut_calls.size() == 2 and stub.cut_calls[0] == false and stub.cut_calls[1] == true,
		"the two presses reached main with the two different verbs", str(stub.cut_calls))
	# and when the line is gone again the controls leave the screen
	stub.cut_ready = false
	await process_frame
	await process_frame
	ok(not hud.touch_rects().has("cut") and not hud.touch_rects().has("cut_one"),
		"the cut controls leave the screen when the line is gone", str(hud.touch_rects().keys()))
	# ---------------------------------------------------------------- 7. report
	print("")
	print("=== collision table (per panel, per resolution)")
	for entry in _collisions:
		var sz: Vector2 = entry[0]
		var bad: Array = entry[1]
		print("  %dx%d: %s" % [int(sz.x), int(sz.y), "no overlaps" if bad.is_empty() else ", ".join(bad)])
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
