extends SceneTree

## Chart contract, wave 11 §C.1 + the wave-13 playability pass.
##
## The chart used to be checked at source level only, because it named DB and Game and a
## `--script` run does not register autoloads. It does not name them any more (both are
## reached through /root), so this suite instantiates the real overlay and checks the
## geometry it publishes: legend, label placement, danger bands, routes, marker, scale —
## and now the part a playtest actually found: the safe area, the modal hooks (HUD hidden,
## tutorial card closed and restored), tap-to-set-course, the 14 px marker labels and the
## 60 px heading line.
## Run: godot --headless --path . --script tests/test_chart.gd

const Chart = preload("res://scripts/ui/chart.gd")
const TutorialScreen = preload("res://scripts/ui/tutorial_screen.gd")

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

func rect_of(a: Array) -> Rect2:
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))

func lum(c: Color) -> float:
	# sRGB relative luminance, the number a contrast ratio is built from
	var f := func(v: float) -> float:
		return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * float(f.call(c.r)) + 0.7152 * float(f.call(c.g)) + 0.0722 * float(f.call(c.b))

func contrast(a: Color, b: Color) -> float:
	var la: float = lum(a)
	var lb: float = lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## A world that answers chunk_features from a fixed list and counts every cell it is
## asked for, so the suite can prove the island list is cached instead of re-collected
## on every redraw.
class FakeWorld:
	var calls: int = 0
	var islands: Array = []

	func ports() -> Array:
		return []

	func trade_routes() -> Array:
		return []

	func region(_x: float, _y: float) -> Dictionary:
		return {"name": "Test Sea", "danger": 0.0}

	func chunk_features(_ci: int, _cj: int) -> Dictionary:
		calls += 1
		return {"islands": islands}

	func height(_x: float, _z: float) -> float:
		return -20.0

## The HUD as it stands on screen when the chart opens: the top bar is the one element the
## chart cannot hide (a HUD layer above it may still draw it), so the plate has to clear it
## on geometry alone. The buttons, joystick, minimap and card are hidden with the HUD layer.
func hud_model(sz: Vector2) -> Array:
	return [
		{"name": "top_bar", "rect": [0.0, 0.0, sz.x, 56.0], "hidden": false},
		{"name": "help", "rect": [16.0, 62.0, 56.0, 56.0], "hidden": true},
		{"name": "minimap", "rect": [sz.x - 144.0, 62.0, 132.0, 132.0], "hidden": true},
		{"name": "joy", "rect": [24.0, sz.y - 200.0, 176.0, 176.0], "hidden": true},
		{"name": "chart_btn", "rect": [sz.x - 146.0, sz.y - 476.0, 98.0, 50.0], "hidden": true},
		{"name": "fire_port", "rect": [sz.x - 258.0, sz.y - 150.0, 98.0, 98.0], "hidden": true},
		{"name": "fire_stbd", "rect": [sz.x - 146.0, sz.y - 150.0, 98.0, 98.0], "hidden": true},
		{"name": "tutorial_card", "rect": [16.0, 60.0, 460.0, 188.0], "hidden": true},
	]

func _run() -> void:
	var chart = Chart.new()
	root.add_child(chart)
	await process_frame
	# the headless window has no real size: give the overlay the canvas the game gives it
	chart.root.size = Vector2(1280, 800)
	await process_frame

	var vp := Vector2(1280, 800)
	chart.player_pos = Vector2.ZERO
	chart.player_heading = 0.7
	chart.range_m = 3000.0
	chart.ports = [
		{"id": "p1", "name": "Tortuga", "pos": Vector2(-900, -600), "type": "port", "services": []},
		{"id": "p2", "name": "Port Royal", "pos": Vector2(900, -600), "type": "port", "services": []},
		{"id": "p3", "name": "Nassau", "pos": Vector2(-900, 600), "type": "naval", "services": []},
		{"id": "p4", "name": "Black Haven", "pos": Vector2(900, 600), "type": "port", "services": ["black_market"]},
		{"id": "p5", "name": "Dry Key", "pos": Vector2(0, -1200), "type": "port", "services": []},
		{"id": "p6", "name": "Salt Cay", "pos": Vector2(0, 1200), "type": "port", "services": []},
		{"id": "p7", "name": "Windward", "pos": Vector2(-1300, 0), "type": "port", "services": []},
		{"id": "p8", "name": "Isla Verde", "pos": Vector2(1300, 0), "type": "port", "services": []},
		# a pile of four within a few pixels: at most one label may survive here
		{"id": "c1", "name": "Cay One", "pos": Vector2(100, 100), "type": "port", "services": []},
		{"id": "c2", "name": "Cay Two", "pos": Vector2(140, 100), "type": "port", "services": []},
		{"id": "c3", "name": "Cay Three", "pos": Vector2(100, 140), "type": "port", "services": []},
		{"id": "c4", "name": "Cay Four", "pos": Vector2(140, 140), "type": "port", "services": []},
	]
	chart.routes = [
		{"from": "p1", "to": "p2", "danger": 0.15},
		{"from": "p3", "to": "p4", "danger": 0.75},
		{"from": "p1", "to": "nowhere", "danger": 0.0},
	]
	chart.danger_cells_override = [
		{"rect": Rect2(100, 100, 156, 156), "danger": 0.40},
		{"rect": Rect2(256, 100, 156, 156), "danger": 0.60},
		{"rect": Rect2(412, 100, 156, 156), "danger": 0.80},
		{"rect": Rect2(100, 300, 156, 156), "danger": 0.50},
	]
	chart.enemies = [
		{"id": "e1", "pos": Vector2(300, -250), "heading": 1.2, "def_id": "sloop",
			"kind": "pirate", "name": "Black Gull", "naval": false},
		{"id": "e2", "pos": Vector2(-200, -400), "heading": 0.3, "def_id": "frigate",
			"kind": "naval", "name": "HMS Watch", "naval": true},
	]
	chart.wrecks_override = [
		{"id": "w1", "pos": Vector2(-420, 300), "gold": 1234, "name": "wreck", "kind": "wreck"},
	]

	var L: Dictionary = chart.layout(vp)
	var area: Rect2 = L["area"]
	var st: Dictionary = chart.state(vp)

	# ---------------------------------------------------------------- legend
	var legend: Array = st["legend"]
	ok(legend.size() >= 5, "the legend has at least 5 entries", str(legend.size()))
	var labels_seen: Dictionary = {}
	var all_labelled: bool = true
	var all_swatched: bool = true
	for e in legend:
		var ed: Dictionary = e
		var lab: String = String(ed.get("label", ""))
		if lab.strip_edges() == "":
			all_labelled = false
		if not (ed.get("swatch", null) is Color):
			all_swatched = false
		labels_seen[lab] = true
	ok(all_labelled, "every legend entry has a label")
	ok(all_swatched, "every legend entry has a swatch colour")
	ok(labels_seen.size() == legend.size(), "legend labels are distinct", str(labels_seen.size()))
	ok(legend.size() >= 6, "the legend names ports, routes, danger, ships and wrecks", str(legend.size()))
	# the three port kinds the chart actually draws must each be explained
	var has_black: bool = false
	var has_route: bool = false
	var has_danger: bool = false
	for e in legend:
		var ed: Dictionary = e
		var lab2: String = String(ed.get("label", "")).to_lower()
		if lab2.contains("black market"):
			has_black = true
		if lab2.contains("route"):
			has_route = true
		if lab2.contains("danger"):
			has_danger = true
	ok(has_black and has_route and has_danger, "legend covers markets, routes and danger bands")
	# the legend plate is on screen and inside the bottom strip
	var lpanel: Rect2 = L["legend_panel"]
	ok(Rect2(Vector2.ZERO, vp).encloses(lpanel), "the legend plate is inside the viewport",
		"%.0fx%.0f at %.0f,%.0f" % [lpanel.size.x, lpanel.size.y, lpanel.position.x, lpanel.position.y])
	ok(lpanel.position.y > area.end.y, "the legend sits below the map, not over it")
	var litems: Array = L["legend"]
	var rows_in_plate: bool = true
	var rows_clash: bool = false
	var seen_boxes: Array = []
	for it in litems:
		var id: Dictionary = it
		var sr := rect_of(id["swatch_rect"])
		if not lpanel.grow(1.0).encloses(sr):
			rows_in_plate = false
		for other in seen_boxes:
			if sr.intersects((other as Rect2).grow(1.0)):
				rows_clash = true
		seen_boxes.append(sr)
	ok(rows_in_plate, "every legend swatch sits inside the legend plate")
	ok(not rows_clash, "legend entries do not stack on each other")
	var first_sw := rect_of((litems[0] as Dictionary)["swatch_rect"])
	ok(first_sw.position.y >= lpanel.position.y + 26.0, "legend entries start below the LEGEND title")

	# ---------------------------------------------------------------- port labels
	var labels: Array = st["labels"]
	ok(labels.size() >= 6, "most spread-out ports get a name", str(labels.size()))
	ok(int(st["label_font_min"]) >= 13, "no port name is set below 13 px", str(int(st["label_font_min"])))
	var min_font: int = 999
	for l in labels:
		var ld: Dictionary = l
		min_font = mini(min_font, int(ld["font"]))
	ok(min_font >= 13, "every drawn label uses at least 13 px", str(min_font))
	var inside: bool = true
	var overlap: bool = false
	for i in labels.size():
		var a: Dictionary = labels[i]
		var ra := rect_of(a["rect"])
		if not area.grow(1.0).encloses(ra):
			inside = false
		if ra.size.x < 8.0:
			inside = false
		for j in range(i + 1, labels.size()):
			var b: Dictionary = labels[j]
			if ra.intersects(rect_of(b["rect"])):
				overlap = true
	ok(inside, "every port label sits inside the chart plate")
	ok(not overlap, "no two port labels overlap at 1280x800", "%d labels" % labels.size())
	# the cluster must not have buried the chart in overprinted names
	var cluster := 0
	for l in labels:
		var nm: String = String((l as Dictionary)["name"])
		if nm.begins_with("Cay"):
			cluster += 1
	ok(cluster <= 3, "a four-port cluster does not print four names on top of each other", str(cluster))

	# ---------------------------------------------------------------- danger bands
	var bands: Array = st["bands"]
	ok(bands.size() == 2, "adjacent danger cells merge into one band per row", str(bands.size()))
	if bands.size() == 2:
		var b0 := rect_of((bands[0] as Dictionary)["rect"])
		ok(absf(b0.size.x - 468.0) < 1.5, "three cells in a row become one 468 px band", "%.1f" % b0.size.x)
		ok(b0.size.y < 200.0, "the band keeps the cell height instead of stacking", "%.1f" % b0.size.y)
		var labelled: bool = true
		for b in bands:
			if not String((b as Dictionary)["label"]).begins_with("DANGER"):
				labelled = false
		ok(labelled, "every band carries a danger label")

	# ---------------------------------------------------------------- routes
	var routes: Array = st["routes"]
	ok(routes.size() == 2, "only routes between known ports are drawn", str(routes.size()))
	var dashes_ok: bool = true
	var seg_total: int = 0
	for r in routes:
		var rd: Dictionary = r
		var segs: Array = rd["segments"]
		seg_total += segs.size()
		if segs.is_empty():
			dashes_ok = false
		for s in segs:
			var sa: Array = s
			var a2 := Vector2(float(sa[0]), float(sa[1]))
			var b2 := Vector2(float(sa[2]), float(sa[3]))
			var ln: float = a2.distance_to(b2)
			if ln > float(rd["dash"]) + 0.6 or ln < 1.0:
				dashes_ok = false
	ok(routes.size() > 0 and dashes_ok, "every route is drawn as dashes, not a solid line",
		"%d dashes" % seg_total)
	ok(float((routes[0] as Dictionary)["dash"]) <= 9.0, "a dash is short enough to read as a route")

	# ---------------------------------------------------------------- marker
	var mk: Dictionary = st["marker"]
	var want_deg: float = fposmod(rad_to_deg(0.7), 360.0)
	ok(absf(float(mk["heading_deg"]) - want_deg) < 0.01, "the marker publishes its heading in degrees",
		"%.1f" % float(mk["heading_deg"]))
	ok(String(mk["compass"]).length() >= 5, "the marker carries a compass point", String(mk["compass"]))
	var mpos := Vector2(float(mk["pos"][0]), float(mk["pos"][1]))
	var mtip := Vector2(float(mk["tip"][0]), float(mk["tip"][1]))
	ok(absf(mpos.distance_to(mtip) - 19.0) < 1.5, "the heading needle is 19 px long",
		"%.1f" % mpos.distance_to(mtip))
	var dir := Vector2(sin(0.7), -cos(0.7))
	ok((mtip - mpos).normalized().dot(dir) > 0.999, "the needle points where the bow points")
	ok(area.grow(1.0).encloses(rect_of(mk["rect"])), "the marker sits inside the chart plate")

	# ---------------------------------------------------------------- scale bar
	var sc: Dictionary = st["scale"]
	var px: float = float(sc["px"])
	ok(px >= 80.0 and px <= 220.0, "the scale bar is a readable length", "%.0f px" % px)
	ok(float(sc["m"]) > 0.0, "the scale bar names a distance", String(sc["label"]))
	ok(absf(px - float(sc["m"]) * float(sc["px_per_m"])) < 0.5, "the bar is drawn to the same scale as the map",
		"%.1f px for %.0f m" % [px, float(sc["m"])])
	ok(String(sc["label"]).contains("m"), "the scale label is in metres", String(sc["label"]))
	# a round number, so the bar reads as a ruler rather than a guess
	var m_val: float = float(sc["m"])
	var mant: float = m_val / pow(10.0, floor(log(m_val) / log(10.0)))
	ok(absf(mant - 1.0) < 0.01 or absf(mant - 2.0) < 0.01 or absf(mant - 5.0) < 0.01,
		"the scale distance is a 1/2/5 round number", "%.0f m" % m_val)

	# ---------------------------------------------------------------- determinism
	var L2: Dictionary = chart.layout(vp)
	var same: bool = true
	for i in L["labels"].size():
		var a3: Array = (L["labels"][i] as Dictionary)["rect"]
		var b3: Array = (L2["labels"][i] as Dictionary)["rect"]
		if a3 != b3:
			same = false
	ok(same, "the layout is deterministic across redraws")

	# ---------------------------------------------------------------- testability guard
	var src: String = FileAccess.get_file_as_string("res://scripts/ui/chart.gd")
	ok(not src.contains("DB.ship") and not src.contains("= DB"), "chart.gd no longer calls the DB autoload")
	ok(not src.contains("Game.player"), "chart.gd no longer reads the Game autoload")
	ok(src.contains("close_btn.pressed.connect(hide_chart)"), "the chart still closes with a finger")

	# ================================================================ safe area
	var sizes: Array = [Vector2(1280, 800), Vector2(720, 1280), Vector2(700, 500)]
	for sz in sizes:
		var s2: Vector2 = sz
		chart.hud_rects_override = hud_model(s2)
		var s3: Dictionary = chart.state(s2)
		var tag: String = "%dx%d" % [int(s2.x), int(s2.y)]
		var safe: Rect2 = rect_of(s3["safe_rect"])
		var plate: Rect2 = rect_of(s3["interactive_rect"])
		var screen := Rect2(Vector2.ZERO, s2)
		ok(screen.encloses(safe), "safe_rect is on screen at " + tag,
			"%.0f,%.0f %.0fx%.0f" % [safe.position.x, safe.position.y, safe.size.x, safe.size.y])
		var margin_ok: bool = (safe.position.x >= 24.0 and safe.position.y >= 24.0
			and s2.x - safe.end.x >= 24.0 and s2.y - safe.end.y >= 24.0)
		ok(margin_ok, "the safe rect keeps 24 px off every edge at " + tag,
			"l%.0f t%.0f r%.0f b%.0f" % [safe.position.x, safe.position.y,
				s2.x - safe.end.x, s2.y - safe.end.y])
		ok(plate.position.y >= 80.0 and plate.position.y >= safe.position.y - 0.01,
			"the plate starts below the 56 px top bar at " + tag, "top %.0f" % plate.position.y)
		ok(safe.encloses(plate), "the interactive plate sits inside the safe rect at " + tag)
		var overlaps: Array = s3["hud_overlap"]
		ok(overlaps.is_empty(), "no visible HUD element intersects the plate at " + tag,
			", ".join(PackedStringArray(overlaps)))
		ok(rect_of(s3["summary_rect"]).position.y + rect_of(s3["summary_rect"]).size.y <= plate.end.y + 0.5,
			"the course row sits inside the plate at " + tag)

	# the top bar alone must clear the plate even if the HUD were drawn on top
	chart.hud_rects_override = []
	var plate_h: Rect2 = chart.chart_area(Vector2(1280, 800))
	ok(plate_h.position.y >= 56.0 + 24.0, "the plate clears the top bar by 24 px without any help",
		"%.0f" % plate_h.position.y)

	# ================================================================ modal
	var fake_hud := CanvasLayer.new()
	fake_hud.visible = true
	root.add_child(fake_hud)
	chart.hud_node = fake_hud
	chart.hud_rects_override = []
	chart.show_chart()
	await process_frame
	ok(chart.is_open(), "the chart opens")
	ok(not fake_hud.visible, "opening the chart hides the HUD layer")
	ok(bool(chart.state()["modal"]["hud_hidden"]), "state() reports the HUD as hidden")
	ok(bool(chart.state()["modal"]["takes_input"]), "the open chart takes the pointer")
	chart.hide_chart()
	await process_frame
	ok(fake_hud.visible, "closing the chart puts the HUD back")
	ok(not bool(chart.state()["modal"]["takes_input"]), "a closed chart lets the pointer through")

	# ================================================================ tutorial card
	var card = TutorialScreen.new()
	root.add_child(card)
	await process_frame
	card.open({"step": 4, "total": 8, "title": "Set a course", "text": "Open the chart and tap a port.",
		"target": "Set a course from the chart", "reward": {"gold": 10}}, 0.42)
	chart.set_tutorial_card(card)
	chart.show_chart()
	await process_frame
	ok(card.is_open() == false, "the tutorial card is not on screen over the open chart")
	ok(bool(chart.state()["modal"]["card_hidden"]), "state() reports the card as hidden")
	var card_st: Dictionary = chart.state()["tutorial_card"]
	ok(bool(card_st["attached"]) and bool(card_st["hidden"]), "the chart publishes the card hook",
		str(card_st))
	# a step change while the chart is open re-opens the card; the chart closes it again
	card.open({"step": 5, "total": 8, "title": "Next step", "text": "x", "target": "y"}, 0.0)
	await process_frame
	ok(card.is_open() == false, "a card opened mid-chart is closed again on the next frame")
	chart.hide_chart()
	await process_frame
	var back: Dictionary = card.state()
	ok(card.is_open(), "closing the chart brings the tutorial card back")
	ok(int(back["step"]) == 5 and String(back["title"]) == "Next step",
		"the card comes back on the step it was showing", "%d %s" % [int(back["step"]), String(back["title"])])

	# ================================================================ close button
	chart.show_chart()
	await process_frame
	var close_r: Rect2 = rect_of(chart.state()["close"])
	ok(absf(close_r.size.x - 64.0) < 0.01 and absf(close_r.size.y - 64.0) < 0.01,
		"the close button is 64 px square", "%.0fx%.0f" % [close_r.size.x, close_r.size.y])
	var close_ok: bool = true
	for sz in sizes:
		var s4: Vector2 = sz
		var cr: Rect2 = chart.close_rect(s4)
		if cr.position.x < 24.0 or cr.position.y < 24.0 or s4.x - cr.end.x < 24.0 or s4.y - cr.end.y < 24.0:
			close_ok = false
		if not Rect2(Vector2.ZERO, s4).encloses(cr):
			close_ok = false
	ok(close_ok, "the close button is 24 px inside every edge at all three sizes")
	ok(chart.hit_test(close_r.position + close_r.size * 0.5).get("kind", "") == "close",
		"a tap on the close button is read as a close")

	# ================================================================ course from a tap
	chart.speed_ms_override = 2.5
	var dry: Dictionary = {}
	var isle: Dictionary = {}
	for p in chart.state()["ports"]:
		var pd: Dictionary = p
		if String(pd["id"]) == "p5":
			dry = pd
		if String(pd["id"]) == "p8":
			isle = pd
	ok(not dry.is_empty() and not isle.is_empty(), "the ports the taps aim at are on the plate")
	var dry_p := Vector2(float(dry["pos"][0]), float(dry["pos"][1]))
	var res: Dictionary = chart.tap_at(dry_p)
	ok(String(res.get("kind", "")) == "course", "tapping a port sets a course", String(res.get("kind", "")))
	var cs: Dictionary = chart.state()["course"]
	ok(not cs.is_empty(), "the chart publishes the course it set")
	ok(String(cs.get("name", "")) == "Dry Key", "the summary names the port", String(cs.get("name", "")))
	ok(absf(float(cs.get("dist_m", 0.0)) - 1200.0) < 1.0, "the summary carries the distance in metres",
		"%.0f m" % float(cs.get("dist_m", 0.0)))
	var brg: String = String(cs.get("bearing", ""))
	ok(brg.begins_with("N ") and brg.ends_with("000") and brg.length() >= 5,
		"the bearing reads like 'N 000'", brg)
	ok(absf(float(cs.get("bearing_deg", -1.0))) < 0.5, "the bearing in degrees matches the port",
		"%.1f" % float(cs.get("bearing_deg", -1.0)))
	ok(String(cs.get("eta_text", "")) == "8 min", "the ETA is the distance over the speed",
		String(cs.get("eta_text", "")))
	var row: Rect2 = rect_of(chart.state()["summary_rect"])
	ok(chart.chart_area(Vector2(1280, 800)).grow(0.5).encloses(row), "the summary row is on the plate")
	# a second port, due east, must give E 090 and a different distance
	var res2: Dictionary = chart.tap_at(Vector2(float(isle["pos"][0]), float(isle["pos"][1])))
	var cs2: Dictionary = res2.get("course", {})
	ok(String(cs2.get("bearing", "")) == "E 090", "an eastward port reads E 090", String(cs2.get("bearing", "")))
	ok(absf(float(cs2.get("dist_m", 0.0)) - 1300.0) < 1.0, "the second course is measured from the ship",
		"%.0f m" % float(cs2.get("dist_m", 0.0)))
	# a tap on open water changes nothing
	var before: Dictionary = chart.state()["course"].duplicate(true)
	var empty_tap: Dictionary = chart.tap_at(Vector2(640.0, 700.0))
	ok(empty_tap.is_empty(), "a tap on open water is not a port")
	ok(String(chart.state()["course"].get("name", "")) == String(before.get("name", "")),
		"an empty tap leaves the course alone")
	# tapping the close button closes the chart
	chart.tap_at(close_r.position + close_r.size * 0.5)
	await process_frame
	ok(not chart.is_open(), "tapping X closes the chart")

	# ================================================================ marker labels
	chart.show_chart()
	await process_frame
	var marks: Array = chart.state()["marker_labels"]
	var kinds: Dictionary = {}
	var marks_ok: bool = true
	var marks_font: int = 0
	for m in marks:
		var md: Dictionary = m
		kinds[String(md["kind"])] = true
		marks_font = maxi(marks_font, int(md["font"]))
		if String(md["text"]).strip_edges() == "":
			marks_ok = false
		if not chart.chart_area(Vector2(1280, 800)).grow(1.0).encloses(rect_of(md["rect"])):
			marks_ok = false
	ok(kinds.has("ship") and kinds.has("enemy") and kinds.has("wreck"),
		"ship, enemy and wreck each have a label", ", ".join(PackedStringArray(kinds.keys())))
	ok(marks_font == 14, "marker labels are 14 px", str(marks_font))
	ok(marks_ok, "every marker label has text and sits on the plate")
	var shown_before: bool = false
	for m in marks:
		if bool((m as Dictionary)["shown"]):
			shown_before = true
	ok(not shown_before, "no marker label is shown before a tap")
	var enemy_hit: Dictionary = {}
	for p in chart.state()["ports"]:
		pass
	for m in marks:
		var md2: Dictionary = m
		if String(md2["kind"]) == "enemy":
			enemy_hit = md2
			break
	var ep := Vector2(float(enemy_hit["pos"][0]), float(enemy_hit["pos"][1]))
	var hit: Dictionary = chart.tap_at(ep)
	ok(String(hit.get("kind", "")) == "enemy", "tapping a contact hits the contact", String(hit.get("kind", "")))
	var enemy_shown: bool = false
	var enemy_label: String = ""
	for m in chart.state()["marker_labels"]:
		var md3: Dictionary = m
		if bool(md3["shown"]):
			enemy_shown = true
			enemy_label = String(md3["text"])
	ok(enemy_shown and enemy_label.contains("BLACK GULL"), "the tapped enemy shows its 14 px name",
		enemy_label)
	# and the own ship is labelled at 14 px too
	var ship_lab: Dictionary = {}
	for m in chart.state()["marker_labels"]:
		if String((m as Dictionary)["kind"]) == "ship":
			ship_lab = m
	ok(String(ship_lab.get("text", "")).begins_with("YOU"), "the own marker carries a 14 px YOU label",
		String(ship_lab.get("text", "")))

	# ================================================================ heading line
	var hl: Array = chart.state()["marker"]["heading_line"]
	var hla := Vector2(float(hl[0]), float(hl[1]))
	var hlb := Vector2(float(hl[2]), float(hl[3]))
	ok(absf(hla.distance_to(hlb) - 60.0) < 0.01, "the heading line is 60 px long",
		"%.1f" % hla.distance_to(hlb))
	ok(absf(float(chart.state()["marker"]["heading_line_w"]) - 2.0) < 0.01,
		"the heading line is 2 px wide", str(chart.state()["marker"]["heading_line_w"]))
	ok(hla.distance_to(Vector2(float(chart.state()["marker"]["tip"][0]),
		float(chart.state()["marker"]["tip"][1]))) < 0.01, "the heading line starts at the bow tip")
	ok((hlb - hla).normalized().dot(dir) > 0.999, "the heading line points along the bow")
	ok(chart.chart_area(Vector2(1280, 800)).grow(1.0).has_point(hla)
		and chart.chart_area(Vector2(1280, 800)).grow(1.0).has_point(hlb),
		"the heading line stays on the plate")

	# ================================================================ zoom model
	# The wave-14 pass: a sheet you can lean over. Everything below is read back out of
	# the same helpers the drawing uses, and the zoom-1 mapping is checked against the
	# wave-11 formula so the transform cannot quietly drift.
	chart.show_chart()
	await process_frame
	chart.reset_view()
	var area_z: Rect2 = chart.chart_area(vp)
	var plate_c: Vector2 = chart.plate_centre(area_z)
	ok(absf(chart.zoom - 1.0) < 0.0001, "a chart opens on the whole sheet (zoom 1.0)", "%.3f" % chart.zoom)
	ok(Chart.ZOOM_MIN == 1.0 and Chart.ZOOM_MAX == 4.0, "zoom runs 1.0..4.0",
		"%.1f..%.1f" % [Chart.ZOOM_MIN, Chart.ZOOM_MAX])
	ok(absf(Chart.ZOOM_STEP - 1.25) < 0.0001, "a zoom step is 1.25", "%.2f" % Chart.ZOOM_STEP)
	var levels: Array = chart.zoom_levels()
	ok(levels.size() == 8, "the 1.25 grid has 8 levels from 1.0 to 4.0", str(levels.size()))
	ok(absf(float(levels[0]) - 1.0) < 0.0001 and absf(float(levels[levels.size() - 1]) - 4.0) < 0.0001,
		"the level grid starts at 1.0 and ends exactly at 4.0",
		"%.2f..%.2f" % [float(levels[0]), float(levels[levels.size() - 1])])
	var grid_ok: bool = true
	for i in range(1, levels.size() - 1):
		if absf(float(levels[i]) / float(levels[i - 1]) - 1.25) > 0.001:
			grid_ok = false
	ok(grid_ok, "every level is 1.25x the one before it")
	ok(absf(chart.next_level(1) - 1.25) < 0.0001, "the next step up from 1.0 is 1.25")
	ok(absf(chart.next_level(-1) - 1.0) < 0.0001, "there is no step below 1.0",
		"%.2f" % chart.next_level(-1))
	for i in 12:
		chart.set_zoom(chart.next_level(1))
	ok(absf(chart.zoom - 4.0) < 0.0001, "stepping up repeatedly clamps at 4.0", "%.3f" % chart.zoom)
	chart.set_zoom(4.0)
	ok(absf(chart.next_level(-1) - 3.8147) < 0.001, "one step down from 4.0 is the 3.8147 level",
		"%.4f" % chart.next_level(-1))
	ok(absf(chart.set_zoom(99.0) - 4.0) < 0.0001, "set_zoom clamps at the top")
	ok(absf(chart.set_zoom(0.1) - 1.0) < 0.0001, "set_zoom clamps at the bottom")

	# ---------------------------------------------------------------- zoom 1 == wave 11
	chart.set_zoom(1.0)
	var map_err: float = 0.0
	for probe_xy in [[-900.0, -600.0], [0.0, 0.0], [1300.0, 0.0], [0.0, -1200.0]]:
		var w: Vector2 = Vector2(float(probe_xy[0]), float(probe_xy[1]))
		var legacy: Vector2 = plate_c + (w - chart.player_pos) * chart.base_ppm(area_z)
		map_err = maxf(map_err, legacy.distance_to(chart.w2s(w, area_z)))
	ok(map_err < 0.01, "at zoom 1 the mapping is the wave-11 formula, to the pixel",
		"worst %.4f px" % map_err)
	var sh1: Rect2 = chart.sheet_rect(area_z)
	var vw1: Rect2 = chart.view_rect_world(area_z)
	ok(absf(sh1.position.x - vw1.position.x) < 0.01 and absf(sh1.position.y - vw1.position.y) < 0.01
		and absf(sh1.size.x - vw1.size.x) < 0.01 and absf(sh1.size.y - vw1.size.y) < 0.01,
		"at zoom 1 the view IS the sheet", "%s vs %s" % [str(vw1), str(sh1)])
	ok(chart.view_rect_px(area_z).is_equal_approx(area_z), "at zoom 1 the view covers the whole plate")
	ok(absf(chart.px_per_m(area_z) - chart.base_ppm(area_z)) < 0.0001,
		"px_per_m at zoom 1 is the base scale")

	# ---------------------------------------------------------------- pointer anchor
	chart.set_zoom(1.0)
	var probe: Vector2 = plate_c + Vector2(-210.0, 90.0)
	var before_w: Vector2 = chart.s2w(probe, area_z)
	var z1: float = chart.zoom_at(probe, 1.5625, area_z)
	var after_w: Vector2 = chart.s2w(probe, area_z)
	ok(absf(z1 - 1.5625) < 0.0001, "zoom_at multiplies by the factor it is given", "%.4f" % z1)
	ok(before_w.distance_to(after_w) < 0.01, "the metre under the pointer does not move when it zooms",
		"drift %.3f m" % before_w.distance_to(after_w))
	chart.set_zoom(1.0)
	var probe2: Vector2 = plate_c + Vector2(300.0, -120.0)
	var b2: Vector2 = chart.s2w(probe2, area_z)
	chart.zoom_at(probe2, 3.0, area_z)
	ok(b2.distance_to(chart.s2w(probe2, area_z)) < 0.01, "anchoring at 3x keeps the point under the finger",
		"drift %.3f m" % b2.distance_to(chart.s2w(probe2, area_z)))
	chart.set_zoom(1.0)
	chart.zoom_at(area_z.position + Vector2(6.0, 6.0), 4.0, area_z)
	ok(chart.sheet_rect(area_z).grow(0.01).encloses(chart.view_rect_world(area_z)),
		"a corner zoom leaves the view inside the sheet",
		"%s in %s" % [str(chart.view_rect_world(area_z)), str(chart.sheet_rect(area_z))])

	# ---------------------------------------------------------------- pan + clamp
	chart.set_zoom(3.0)
	chart.pan_by(Vector2(40000.0, 0.0), area_z)
	ok(absf(chart.view_rect_world(area_z).position.x - chart.sheet_rect(area_z).position.x) < 0.01,
		"panning hard right stops at the sheet's left edge",
		"%.1f vs %.1f" % [chart.view_rect_world(area_z).position.x, chart.sheet_rect(area_z).position.x])
	chart.pan_by(Vector2(-40000.0, -40000.0), area_z)
	ok(chart.sheet_rect(area_z).grow(0.01).encloses(chart.view_rect_world(area_z)),
		"panning hard left and down stays inside the sheet")
	ok(absf(chart.view_rect_world(area_z).end.x - chart.sheet_rect(area_z).end.x) < 0.01,
		"the view's right edge stops exactly at the sheet's right edge")
	chart.set_zoom(1.0)
	var sheet_no_pan: Rect2 = chart.view_rect_world(area_z)
	chart.pan_by(Vector2(200.0, 120.0), area_z)
	ok(chart.view_rect_world(area_z).is_equal_approx(sheet_no_pan),
		"at zoom 1 there is nothing to pan: the view stays the sheet")

	# ---------------------------------------------------------------- scale follows zoom
	chart.set_zoom(1.0)
	var d1: float = (chart.w2s(Vector2(-900, -600), area_z) - plate_c).length()
	chart.set_zoom(2.5)
	var d25: float = (chart.w2s(Vector2(-900, -600), area_z) - plate_c).length()
	ok(absf(d25 - d1 * 2.5) < 0.5, "a port at 2.5x sits 2.5x farther from the plate centre",
		"%.1f -> %.1f px" % [d1, d25])
	ok(absf(float(chart.state(vp)["px_per_m"]) - chart.base_ppm(area_z) * 2.5) < 0.0005,
		"state() publishes the zoomed px_per_m the drawing uses",
		"%.4f" % float(chart.state(vp)["px_per_m"]))
	ok(String(chart.state(vp)["zoom_label"]) == "×2.50", "the zoom readout names the level",
		String(chart.state(vp)["zoom_label"]))
	chart.set_zoom(1.0)
	ok(absf(chart.zoom_step(1, plate_c, area_z) - 1.25) < 0.0001,
		"the wheel is one 1.25 step anchored on the pointer", "%.3f" % chart.zoom)

	# ---------------------------------------------------------------- the 16 px dead zone
	chart.reset_view()
	chart.course_summary = {}
	var dry2: Vector2 = Vector2(float(dry["pos"][0]), float(dry["pos"][1]))
	chart.begin_drag(dry2)
	var moved_short: bool = chart.drag_to(dry2 + Vector2(10.0, 0.0), area_z)
	ok(not moved_short, "a 10 px one-finger drag does not pan")
	ok(chart.state(vp)["pan"]["travel_px"] > 9.5, "the dead zone measures the accumulated path",
		"%.1f px" % float(chart.state(vp)["pan"]["travel_px"]))
	ok(chart.view_rect_world(area_z).is_equal_approx(chart.sheet_rect(area_z)),
		"the view has not moved inside the dead zone")
	var tap_end: Dictionary = chart.end_drag()
	ok(String(tap_end.get("kind", "")) == "tap", "a drag inside the dead zone ends as a tap",
		String(tap_end.get("kind", "")))
	ok(String(chart.course_summary.get("name", "")) == "Dry Key",
		"the tap that travelled 10 px still set a course",
		String(chart.course_summary.get("name", "")))
	# a wobble is a path, not a displacement: 9 px out and 9 px back arms the pan
	chart.course_summary = {}
	chart.set_zoom(2.0)
	chart.begin_drag(plate_c)
	chart.drag_to(plate_c + Vector2(9.0, 0.0), area_z)
	var armed: bool = chart.drag_to(plate_c + Vector2(0.0, 0.0), area_z)
	ok(armed, "an 18 px accumulated path arms the pan even with zero displacement")

	# ---------------------------------------------------------------- 1:1 pan
	chart.set_zoom(2.0)
	chart.reset_view()
	chart.set_zoom(2.0)
	var ppm_z: float = chart.px_per_m(area_z)
	var c0: Vector2 = chart.view_rect_world(area_z).position
	chart.begin_drag(plate_c)
	chart.drag_to(plate_c + Vector2(15.0, 0.0), area_z)
	ok(chart.view_rect_world(area_z).position.is_equal_approx(c0),
		"15 px of drag has not moved the sheet yet")
	chart.drag_to(plate_c + Vector2(17.0, 0.0), area_z)
	ok(chart.view_rect_world(area_z).position.is_equal_approx(c0),
		"arming the pan does not jump the sheet by the dead zone")
	chart.drag_to(plate_c + Vector2(37.0, 0.0), area_z)
	var moved_m: float = c0.x - chart.view_rect_world(area_z).position.x
	ok(absf(moved_m * ppm_z - 20.0) < 0.5, "after the dead zone the sheet follows the finger 1:1",
		"%.1f px asked, %.1f px given" % [20.0, moved_m * ppm_z])
	var pan_end: Dictionary = chart.end_drag()
	ok(String(pan_end.get("kind", "")) == "pan", "a real drag ends as a pan, not a tap",
		String(pan_end.get("kind", "")))

	# ---------------------------------------------------------------- double tap + pinch
	chart.reset_view()
	chart.set_zoom(2.5)
	var p1: Dictionary = chart.press_at(plate_c, 100000)
	var p2: Dictionary = chart.press_at(plate_c + Vector2(6.0, 6.0), 100300)
	ok(String(p2.get("kind", "")) == "reset", "a second tap within 380 ms and 40 px resets the view",
		"%s -> %s" % [String(p1.get("kind", "")), String(p2.get("kind", ""))])
	ok(absf(chart.zoom - 1.0) < 0.0001, "the double tap puts the sheet back to zoom 1",
		"%.3f" % chart.zoom)
	ok(chart.view_rect_world(area_z).is_equal_approx(chart.sheet_rect(area_z)),
		"and centres it on the sheet again")
	chart.set_zoom(2.5)
	chart.press_at(plate_c, 200000)
	var slow: Dictionary = chart.press_at(plate_c, 200500)
	ok(String(slow.get("kind", "")) != "reset", "a tap 500 ms later is not a double tap",
		String(slow.get("kind", "")))
	ok(absf(chart.zoom - 2.5) < 0.01, "and leaves the zoom alone", "%.2f" % chart.zoom)
	chart.press_at(plate_c, 300000)
	var far: Dictionary = chart.press_at(plate_c + Vector2(60.0, 0.0), 300200)
	ok(String(far.get("kind", "")) != "reset", "a tap 60 px away is not a double tap either",
		String(far.get("kind", "")))
	chart.reset_view()
	ok(absf(chart.pinch_at(plate_c, 100.0, 125.0, area_z) - 1.25) < 0.0001,
		"a pinch from 100 to 125 px is a 1.25x zoom", "%.3f" % chart.zoom)
	chart.reset_view()
	chart.pinch_at(plate_c, 100.0, 50.0, area_z)
	ok(absf(chart.zoom - 1.0) < 0.0001, "pinching inward at zoom 1 stays at 1.0", "%.3f" % chart.zoom)

	# ---------------------------------------------------------------- the +/- stack
	var sb: Array = chart.state(vp)["zoom_buttons"]
	ok(sb.size() == 3, "the zoom stack publishes two buttons and a readout", str(sb.size()))
	var in_r: Rect2 = rect_of((sb[0] as Dictionary)["rect"])
	var out_r: Rect2 = rect_of((sb[1] as Dictionary)["rect"])
	ok(absf(in_r.size.x - 56.0) < 0.01 and absf(in_r.size.y - 56.0) < 0.01
		and absf(out_r.size.x - 56.0) < 0.01 and absf(out_r.size.y - 56.0) < 0.01,
		"both zoom buttons are 56 px square", "%.0fx%.0f" % [in_r.size.x, in_r.size.y])
	ok(area_z.grow(0.5).encloses(in_r) and area_z.grow(0.5).encloses(out_r),
		"both zoom buttons are on the plate")
	ok(String(chart.hit_test(in_r.position + in_r.size * 0.5).get("kind", "")) == "zoom",
		"a tap on + is a zoom", String(chart.hit_test(in_r.position + in_r.size * 0.5).get("kind", "")))
	# a port planted dead under the button must not win the tap
	var planted: Dictionary = {"id": "btn_under", "name": "Button Cay",
		"pos": chart.s2w(in_r.position + in_r.size * 0.5, area_z), "type": "port", "services": []}
	chart.ports.append(planted)
	var under: Dictionary = chart.hit_test(in_r.position + in_r.size * 0.5)
	ok(String(under.get("id", "")) == "zoom_in", "a port under a zoom button does not steal its tap",
		String(under.get("id", "")))
	chart.ports.erase(planted)
	chart.set_zoom(1.0)
	chart.tap_at(in_r.position + in_r.size * 0.5)
	ok(absf(chart.zoom - 1.25) < 0.0001, "tapping + steps the zoom up one level", "%.4f" % chart.zoom)
	chart.tap_at(in_r.position + in_r.size * 0.5)
	chart.tap_at(in_r.position + in_r.size * 0.5)
	ok(absf(chart.zoom - 1.953125) < 0.001, "three taps on + land on the third level", "%.4f" % chart.zoom)
	chart.set_zoom(1.0)
	chart.tap_at(out_r.position + out_r.size * 0.5)
	ok(absf(chart.zoom - 1.0) < 0.0001, "tapping - at zoom 1 leaves the sheet at 1.0", "%.3f" % chart.zoom)
	ok(String(chart.state(vp)["zoom_label"]) == "×1.00", "the readout follows the zoom",
		String(chart.state(vp)["zoom_label"]))

	# ================================================================ the paper
	chart.reset_view()
	var st2: Dictionary = chart.state(vp)
	ok(lum(Chart.C_PARCH) > 0.60, "the plate is light parchment, not a black screen",
		"%.2f" % lum(Chart.C_PARCH))
	ok(lum(Chart.C_TEXT) < 0.30, "body ink on the plate is dark", "%.2f" % lum(Chart.C_TEXT))
	ok(lum(Chart.C_INK) < 0.22, "the outline ink is darker still", "%.2f" % lum(Chart.C_INK))
	ok(contrast(Chart.C_TEXT, Chart.C_PARCH) >= 7.0, "ink on parchment clears 7:1 contrast",
		"%.1f:1" % contrast(Chart.C_TEXT, Chart.C_PARCH))
	ok(lum(Chart.C_CREAM) > 0.85, "the close button is set in cream because it sits on a dark plate",
		"%.2f" % lum(Chart.C_CREAM))
	var swatch_ok: bool = true
	for e in st2["legend"]:
		if lum((e as Dictionary)["swatch"]) > 0.62:
			swatch_ok = false
	ok(swatch_ok, "every legend swatch is ink dark enough to read on paper")
	# the marker plates are paper chips too, so their text must not be a pale tint
	var tint_ok: bool = true
	var worst_tint: float = 0.0
	var mk_geo: Dictionary = chart.marker_geometry(chart.plate_centre(area_z), 0.7)
	for m in chart.marker_labels(area_z, mk_geo):
		var t: Color = (m as Dictionary)["tint"]
		worst_tint = maxf(worst_tint, lum(t))
		if lum(t) > 0.5:
			tint_ok = false
	ok(tint_ok, "every 14 px marker label is set in ink, not in a pale tint on paper",
		"brightest %.2f" % worst_tint)

	# ---------------------------------------------------------------- baked once
	var tx: Dictionary = st2["textures"]
	ok(int((tx["grain"] as Array)[0]) == 160 and int((tx["grain"] as Array)[1]) == 160,
		"the grain texture is 160 px square", str(tx["grain"]))
	ok(int((tx["vignette"] as Array)[0]) == 96, "the vignette is 96 px", str(tx["vignette"]))
	ok(int(tx["grain_ink_px"]) >= 3000, "the grain really carries ink", str(int(tx["grain_ink_px"])))
	var bm: Dictionary = tx["bake_ms"]
	ok(bm.has("mottle") and bm.has("grain") and bm.has("vignette"),
		"every texture reports its own bake time", str(bm.keys()))
	var bake_sum: float = float(bm["mottle"]) + float(bm["grain"]) + float(bm["vignette"])
	ok(absf(bake_sum - float(bm["total"])) < 0.5, "the total is the sum of the three",
		"%.2f vs %.2f" % [bake_sum, float(bm["total"])])
	ok(float(bm["total"]) < 60.0, "the one-off bake is well inside the 120 ms opening budget",
		"%.1f ms" % float(bm["total"]))
	ok(chart.state(vp)["bake_ms"] == bm, "the bake runs once: a second state() reports the same times")

	# ---------------------------------------------------------------- shoal contours
	var rr4: Array = chart.shoal_radii(40.0, 100.0)
	ok(rr4.size() == 4, "a 40 m island gets all four shoal contours", str(rr4.size()))
	var mono: bool = true
	for i in range(1, rr4.size()):
		if float(rr4[i]) <= float(rr4[i - 1]):
			mono = false
	ok(mono, "the contours grow strictly from the beach outward", str(rr4))
	var inside_r: bool = true
	for rad in rr4:
		if float(rad) >= 100.0 or float(rad) <= 0.0:
			inside_r = false
	ok(inside_r, "every contour radius is inside the island's own radius")
	var worst_m: float = 0.0
	for i in rr4.size():
		var h_at: float = chart.island_model_h(float(rr4[i]) / 100.0, 40.0)
		worst_m = maxf(worst_m, absf(h_at - float(Chart.SHOAL_CONTOURS[i])))
	ok(worst_m < 0.02, "each contour sits where the height model equals 3/6/12/18 m",
		"worst %.4f m" % worst_m)
	ok(chart.shoal_radii(8.0, 60.0).size() == 2, "an 8 m island gets 3 m and 6 m, not 12 m or 18 m",
		str(chart.shoal_radii(8.0, 60.0).size()))
	ok(chart.shoal_radii(5.0, 60.0).size() == 1, "a 5 m island only gets the 3 m contour",
		str(chart.shoal_radii(5.0, 60.0).size()))
	ok(chart.shoal_radii(40.0, 100.0) == rr4, "the shoal radii are cached per island")

	# ---------------------------------------------------------------- hillshade
	var nw: float = chart.hillshade(Vector2(-40, -40), Vector2.ZERO, 40.0, 100.0)
	var se: float = chart.hillshade(Vector2(40, 40), Vector2.ZERO, 40.0, 100.0)
	ok(nw > 1.0, "the north-west flank of a hill is lit", "%.2f" % nw)
	ok(se < 1.0, "the south-east flank is in shadow", "%.2f" % se)
	var sh_min: float = 9.0
	var sh_max: float = -9.0
	for i in 40:
		var ang: float = TAU * float(i) / 40.0
		var sh3: float = chart.hillshade(Vector2(cos(ang), sin(ang)) * 45.0, Vector2.ZERO, 40.0, 100.0)
		sh_min = minf(sh_min, sh3)
		sh_max = maxf(sh_max, sh3)
	ok(sh_max - sh_min > 0.20, "the hillshade actually varies around an island",
		"%.2f..%.2f" % [sh_min, sh_max])
	ok(sh_min >= 0.64 and sh_max <= 1.21, "and stays inside its published clamp",
		"%.2f..%.2f" % [sh_min, sh_max])
	# the radial form the draw uses must be the same number as the full one
	var worst_sh: float = 0.0
	for i in 24:
		var ang2: float = TAU * float(i) / 24.0
		var radial := Vector2(cos(ang2), sin(ang2))
		worst_sh = maxf(worst_sh, absf(chart.hillshade(radial * 45.0, Vector2.ZERO, 40.0, 100.0)
			- chart.hillshade_ring(radial, 45.0, 40.0, 100.0)))
	ok(worst_sh < 0.02, "the radial hillshade is the same number as the six-sample one",
		"worst %.4f" % worst_sh)
	ok(chart.hillshade_ring(Vector2(0.0, -1.0), 55.0, 40.0, 100.0) > 1.0,
		"the radial form lights the north flank")
	ok(chart.hillshade_ring(Vector2(0.0, 1.0), 55.0, 40.0, 100.0) < 1.0,
		"and shades the south flank")

	# ---------------------------------------------------------------- graticule
	var gl: Array = chart.graticule_lines(area_z)
	var gx: Array = []
	var gy: Array = []
	for g in gl:
		var gd: Dictionary = g
		var ga: Vector2 = gd["a"]
		var gb: Vector2 = gd["b"]
		if absf(ga.x - gb.x) < 0.01:
			gx.append(ga.x)
		elif absf(ga.y - gb.y) < 0.01:
			gy.append(ga.y)
	ok(gx.size() >= 40 and gy.size() >= 15, "the graticule fills the plate",
		"%d x %d" % [gx.size(), gy.size()])
	ok(gx.size() + gy.size() == int(st2["graticule"]["lines"]),
		"state() publishes exactly the lines the plate draws",
		"%d vs %d" % [gx.size() + gy.size(), int(st2["graticule"]["lines"])])
	gx.sort()
	ok(absf((float(gx[1]) - float(gx[0])) - 24.0) < 0.6, "the graticule is 24 px at zoom 1",
		"%.1f px" % (float(gx[1]) - float(gx[0])))
	ok(float(st2["graticule"]["step"]) == 24.0, "the published spacing is 24 px")

	# ---------------------------------------------------------------- rose + rhumb rays
	var rose: Dictionary = st2["rose"]
	ok(int(rose["spokes"]) == 16 and int(rose["rays"]) == 16, "a 16-spoke rose with 16 rhumb rays",
		str(rose))
	var rc: Vector2 = Vector2(float(rose["centre"][0]), float(rose["centre"][1]))
	ok(area_z.grow(0.5).has_point(rc) and rc.x < area_z.position.x + area_z.size.x * 0.3
		and rc.y < area_z.position.y + area_z.size.y * 0.3,
		"the rose sits in the plate's top-left corner", str(rc))
	var geo: Dictionary = chart.rose_geometry(rc)
	var main_n: int = 0
	var short_n: int = 0
	var lens_ok: bool = true
	for s in geo["spokes"]:
		var sd: Dictionary = s
		if bool(sd["main"]):
			main_n += 1
			if absf(float(sd["len"]) - Chart.ROSE_R) > 0.001:
				lens_ok = false
		else:
			short_n += 1
	ok(main_n == 8 and short_n == 8, "every other spoke is the long one", "%d / %d" % [main_n, short_n])
	ok(lens_ok, "each long spoke reaches the published rose radius")
	ok((geo["spokes"][0] as Dictionary)["dir"].angle_to(Vector2(0, -1)) < 0.001,
		"the first spoke points north")
	var rays: Array = chart.rhumb_rays(rc, area_z)
	ok(rays.size() == 16, "all 16 rhumb rays reach the plate", str(rays.size()))
	var rays_ok: bool = true
	var dash_ok: bool = true
	var ray_inside: bool = true
	for r in rays:
		var rd: Dictionary = r
		var rf: Vector2 = rd["from"]
		var rt: Vector2 = rd["to"]
		if (rt - rf).normalized().dot(rd["dir"]) < 0.999:
			rays_ok = false
		for s in rd["segments"]:
			var sa: Array = s
			if (sa[0] as Vector2).distance_to(sa[1]) > Chart.RAY_DASH + 0.6:
				dash_ok = false
			if not area_z.grow(4.0).has_point(sa[0]) or not area_z.grow(4.0).has_point(sa[1]):
				ray_inside = false
	ok(rays_ok, "every ray runs straight out from the rose")
	ok(dash_ok, "the rays are dashed, and no dash is longer than 9 px")
	ok(ray_inside, "no ray dash leaves the plate")

	# ---------------------------------------------------------------- hatching + strokes
	var band_r := Rect2(100.0, 120.0, 468.0, 156.0)
	var hatched: Array = chart.hatch_lines(band_r)
	ok(hatched.size() >= 20, "a 468 px danger band gets a real hatch", str(hatched.size()))
	var ang_ok: bool = true
	var hatch_in: bool = true
	var off_ok: bool = true
	for i in hatched.size():
		var hd: Dictionary = hatched[i]
		var ha: Vector2 = hd["a"]
		var hb: Vector2 = hd["b"]
		if absf(absf(hb.x - ha.x) - absf(hb.y - ha.y)) > 0.6:
			ang_ok = false
		if not band_r.grow(0.6).has_point(ha) or not band_r.grow(0.6).has_point(hb):
			hatch_in = false
		if i > 0 and absf((float(hd["offset"]) - float((hatched[i - 1] as Dictionary)["offset"])) - 14.0) > 0.01:
			off_ok = false
	ok(ang_ok, "every hatch stroke is a true 45 degree line")
	ok(hatch_in, "no hatch stroke leaves its band")
	ok(off_ok, "the hatch spacing is a constant 14 px")
	ok(float(st2["hatch"]["angle_deg"]) == 45.0 and float(st2["hatch"]["spacing"]) == 14.0,
		"state() publishes the hatch contract", str(st2["hatch"]))
	ok(float(st2["strokes"]["coast"]) == 2.0 and float(st2["strokes"]["highlight"]) == 1.0,
		"the coast is a 2 px stroke with a 1 px inner highlight", str(st2["strokes"]))

	# ---------------------------------------------------------------- obstacles for labels
	var obs: Array = st2["obstacles"]
	ok(obs.size() >= 3, "the rose and the zoom stack are published as label obstacles",
		str(obs.size()))
	var obs_ok: bool = true
	for o in obs:
		if not area_z.grow(0.5).encloses(rect_of(o)):
			obs_ok = false
	ok(obs_ok, "every obstacle is on the plate")
	var clash: bool = false
	for l in st2["labels"]:
		var lr: Rect2 = rect_of((l as Dictionary)["rect"])
		for o in obs:
			if lr.intersects(rect_of(o)):
				clash = true
	ok(not clash, "no port name is printed over the rose or a zoom button",
		"%d names, %d obstacles" % [(st2["labels"] as Array).size(), obs.size()])
	var on_rose: Array = [{"id": "rc", "name": "Rose Cay", "pos": rc,
		"colour": Color(0.5, 0.1, 0.1), "dist": 1.0}]
	var placed: Array = chart.place_labels(on_rose, area_z, 4, [chart.rose_rect(area_z)])
	var safe_drop: bool = placed.is_empty()
	if not safe_drop:
		safe_drop = not rect_of((placed[0] as Dictionary)["rect"]).intersects(chart.rose_rect(area_z).grow(1.0))
	ok(safe_drop, "a name that cannot dodge the rose is dropped, not printed on it")

	# ---------------------------------------------------------------- islands + cache
	var fw = FakeWorld.new()
	for i in 6:
		fw.islands.append({"id": "fake_%d" % i, "center": Vector2(float(i - 3) * 230.0, 90.0),
			"radius": 95.0, "height": 30.0, "biome": "sand", "spots": []})
	chart.world = fw
	chart.enemies = []
	chart.wrecks_override = []
	chart.reset_view()
	var isl: Array = chart.land_islands(area_z)
	ok(isl.size() == 6, "the plate collects every island in view", str(isl.size()))
	ok((isl[0] as Dictionary).has("peak") and (isl[0] as Dictionary).has("seed")
		and absf(float((isl[0] as Dictionary)["peak"]) - 30.0) < 0.01,
		"every island is normalised to centre/radius/peak/seed for the beauty pass",
		str((isl[0] as Dictionary).keys()))
	var c1: int = fw.calls
	ok(c1 >= 1 and c1 < 220, "one collection asks for a bounded number of cells", str(c1))
	chart.land_islands(area_z)
	ok(fw.calls == c1, "a redraw of the same view does not re-collect the islands",
		"%d -> %d calls" % [c1, fw.calls])
	chart.set_zoom(2.0)
	chart.land_islands(area_z)
	ok(fw.calls > c1, "a different view does re-collect, once", str(fw.calls))
	var c2: int = fw.calls
	chart.land_islands(area_z)
	ok(fw.calls == c2, "and that collection is cached too")
	chart.set_zoom(1.0)
	chart.reset_view()
	ok(int(chart.state(vp)["islands"]) == 6, "state() reports how many islands the plate drew",
		str(chart.state(vp)["islands"]))
	chart.world = null

	# ================================================================ art pass 2: organic coasts
	# The vision verdict was "islands are repetitive mathematically perfect circles with
	# concentric rings". Every number below is measured off the outline the plate fills.
	var min_pts: int = 999
	var max_pts: int = 0
	var all_var_pos: bool = true
	var var_min: float = 1.0e9
	var all_closed: bool = true
	var dev_min: float = 9.0
	var dev_max: float = 0.0
	var amp_lo: float = 9.0
	var amp_hi: float = 0.0
	var harm_ok: bool = true
	var counts: Dictionary = {}
	for i in 48:
		var sd: int = 913377 + i * 7919
		var ring: PackedVector2Array = chart.island_ring(Vector2(400, 300), 120.0, sd)
		var hh0: Dictionary = chart.coast_harmonics(sd)
		amp_lo = minf(amp_lo, float(hh0["amp"]))
		amp_hi = maxf(amp_hi, float(hh0["amp"]))
		min_pts = mini(min_pts, ring.size())
		max_pts = maxi(max_pts, ring.size())
		counts[ring.size()] = true
		var radii: Array = []
		var sum_r: float = 0.0
		var lo_r: float = 1.0e9
		var hi_r: float = -1.0e9
		for p in ring:
			var d: float = ((p as Vector2) - Vector2(400, 300)).length() / 120.0
			radii.append(d)
			sum_r += d
			lo_r = minf(lo_r, d)
			hi_r = maxf(hi_r, d)
		var mean: float = sum_r / float(radii.size())
		var var_r: float = 0.0
		for d2 in radii:
			var_r += (float(d2) - mean) * (float(d2) - mean)
		var_r /= float(radii.size())
		if var_r <= 0.0:
			all_var_pos = false
		var_min = minf(var_min, var_r)
		dev_min = minf(dev_min, 1.0 - lo_r)
		dev_max = maxf(dev_max, hi_r - 1.0)
		var closed: PackedVector2Array = chart.island_ring_closed(Vector2(400, 300), 120.0, sd)
		if closed.size() != ring.size() + 1 or closed[0] != ring[0] \
				or closed[closed.size() - 1] != ring[0]:
			all_closed = false
		var hh: Dictionary = chart.coast_harmonics(sd)
		if int(hh["n"]) < 3 or int(hh["n"]) > 4:
			harm_ok = false
		var hks: PackedInt32Array = hh["k"]
		var hws: PackedFloat32Array = hh["w"]
		if hks.size() != int(hh["n"]) or hws.size() != int(hh["n"]):
			harm_ok = false
		for ki in hks.size():
			var kk: int = int(hks[ki])
			if kk < 2 or kk > 5:
				harm_ok = false
			if hws[ki] <= 0.0:
				harm_ok = false
	# the radius table is normalised on the island's own vertices: its peak deviation is
	# exactly the published amplitude, and the harmonic sum peaks a little above 1.0
	var h4: Dictionary = chart.coast_harmonics(913377)
	var h4k: PackedInt32Array = h4["k"]
	var h4w: PackedFloat32Array = h4["w"]
	var h4p: PackedFloat32Array = h4["ph"]
	var peak_seen: float = 0.0
	for j in 360:
		var a4: float = TAU * float(j) / 360.0
		var v4: float = 0.0
		for wi in h4k.size():
			v4 += h4w[wi] * sin(float(h4k[wi]) * a4 + h4p[wi])
		peak_seen = maxf(peak_seen, absf(v4))
	var tbl: PackedFloat32Array = chart.coast_table(913377)
	var tbl_dev: float = 0.0
	for tv in tbl:
		tbl_dev = maxf(tbl_dev, absf(float(tv) - 1.0))
	var tbl_ratio: float = tbl_dev / maxf(float(h4["amp"]), 0.0001)
	ok(min_pts >= 24, "every island coast has at least 24 vertices", "min %d" % min_pts)
	ok(max_pts <= 40, "no coast exceeds 40 vertices", "max %d" % max_pts)
	ok(min_pts >= Chart.COAST_PTS_MIN and max_pts <= Chart.COAST_PTS_MAX,
		"the coast vertex count stays inside the published 28..40 band",
		"%d..%d" % [min_pts, max_pts])
	ok(counts.size() >= 5, "the vertex count is seeded per island, not one fixed polygon",
		"%d distinct counts" % counts.size())
	ok(all_var_pos and var_min > 0.0001,
		"no contour is a circle: radius variance > 0 for every island over 12+ points",
		"min variance %.5f" % var_min)
	ok(amp_lo >= 0.12 and amp_hi <= 0.22,
		"the published harmonic amplitude stays in 0.12..0.22 of the radius",
		"%.3f..%.3f" % [amp_lo, amp_hi])
	ok(dev_min >= 0.07 and dev_max <= 0.24,
		"the drawn contour deviates from its circle by 7..24 % of the radius",
		"%.3f..%.3f" % [dev_min, dev_max])
	ok(dev_max > 0.15 and dev_min < 0.15, "and the amplitude is seeded across that band",
		"%.3f..%.3f" % [dev_min, dev_max])
	ok(harm_ok, "every island is a sum of 3-4 harmonics from the published k set")
	ok(peak_seen > 1.0 and peak_seen < 4.01,
		"the raw harmonic sum is renormalised on the polygon's own vertices",
		"raw peak %.3f" % peak_seen)
	ok(absf(tbl_ratio - 1.0) < 0.01,
		"the radius table's peak deviation IS the published amplitude, to 1 %",
		"table dev %.4f of amp %.4f" % [tbl_dev, float(h4["amp"])])
	ok(all_closed, "every coast outline closes on its first vertex")
	var ring_a: PackedVector2Array = chart.island_ring(Vector2(10, 10), 50.0, 4242)
	var ring_b: PackedVector2Array = chart.island_ring(Vector2(10, 10), 50.0, 4242)
	ok(ring_a == ring_b, "the same seed redraws the same coastline")
	var seed_diff: int = 0
	for j in 24:
		var ang_s: float = TAU * float(j) / 24.0
		if absf(chart.coast_radius_factor(ang_s, 5000) - chart.coast_radius_factor(ang_s, 5131)) > 0.01:
			seed_diff += 1
	ok(seed_diff >= 18, "two seeds give two different coastlines, angle by angle",
		"%d of 24 angles differ" % seed_diff)
	# the shoal ring is the SAME outline scaled, so it carries the same bays
	var shoal_shape: PackedVector2Array = chart.island_ring(Vector2(200, 200), 80.0, 777)
	var shoal_r: Array = chart.shoal_radii(40.0, 100.0)
	var f_shoal: float = float(shoal_r[shoal_r.size() - 1]) / 100.0
	var shb_min: float = 1.0e9
	var shb_max: float = -1.0e9
	var sh_sum: float = 0.0
	for psq2 in shoal_shape:
		var dd3: float = ((psq2 as Vector2) - Vector2(200, 200)).length()
		shb_min = minf(shb_min, dd3)
		shb_max = maxf(shb_max, dd3)
		sh_sum += dd3
	var sh_mean: float = sh_sum / float(shoal_shape.size())
	var rel_coast: float = (shb_max - shb_min) / sh_mean
	ok(rel_coast > 0.15, "the shallow ring is not a circle either: it is the same outline scaled",
		"spread %.3f of the mean radius" % rel_coast)
	ok(absf(shb_min / 80.0 - (1.0 - dev_min)) < 0.25 and f_shoal > 0.0 and f_shoal < 1.0,
		"the shoal ring is a scaled copy of the coast, not an independent curve",
		"scale %.3f" % f_shoal)
	# --- land union fill
	var u1: PackedVector2Array = chart.island_ring(Vector2(200, 200), 60.0, 1)
	var u2: PackedVector2Array = chart.island_ring(Vector2(400, 220), 55.0, 2)
	var u3: PackedVector2Array = chart.island_ring(Vector2(300, 420), 70.0, 3)
	var sum3: float = chart.poly_area(u1) + chart.poly_area(u2) + chart.poly_area(u3)
	var un3: float = chart.union_area([u1, u2, u3])
	ok(sum3 > 1000.0, "three apart islands enclose a real area", "%.0f px2" % sum3)
	ok(absf(un3 - sum3) / sum3 < 0.05,
		"the filled union covers the sum of the island areas within 5 %",
		"union %.0f vs sum %.0f (%.2f %%)" % [un3, sum3, 100.0 * un3 / sum3])
	ok(un3 > sum3 * 0.98, "and the union is never smaller than the polygons it is built from")
	var ov1: PackedVector2Array = chart.island_ring(Vector2(300, 300), 80.0, 11)
	var ov2: PackedVector2Array = chart.island_ring(Vector2(380, 300), 80.0, 12)
	var ov_sum: float = chart.poly_area(ov1) + chart.poly_area(ov2)
	var ov_un: float = chart.union_area([ov1, ov2])
	ok(ov_un < ov_sum * 0.92, "two overlapping islands overlap in area instead of doubling it",
		"union %.0f vs sum %.0f" % [ov_un, ov_sum])
	ok(ov_un > chart.poly_area(ov1) * 0.98 and ov_un > chart.poly_area(ov2) * 0.98,
		"the union still contains both islands whole")
	ok(chart.poly_area(ov1) > 0.5 * PI * 80.0 * 80.0 and chart.poly_area(ov1) < 1.5 * PI * 80.0 * 80.0,
		"a coast polygon encloses about the area of the disc it replaces",
		"%.0f px2 vs %.0f" % [chart.poly_area(ov1), PI * 80.0 * 80.0])
	var runs_alone: Array = chart._coast_runs(ov1, [])
	ok(runs_alone.size() == 1
		and (runs_alone[0] as PackedVector2Array).size() == ov1.size() + 1,
		"an island alone is stroked as one closed run")
	var runs_ov: Array = chart._coast_runs(ov1, [ov2])
	var edges_ov: int = 0
	for r4 in runs_ov:
		edges_ov += (r4 as PackedVector2Array).size() - 1
	ok(edges_ov < ov1.size(), "where two islands overlap the interior coast is dropped",
		"%d of %d edges kept" % [edges_ov, ov1.size()])
	ok(edges_ov > 4, "but the outer coast of the pair is still drawn", str(edges_ov))
	ok(chart._coast_runs(ov1, [chart.island_ring(Vector2(300, 300), 400.0, 5)]).is_empty(),
		"an island wholly inside a bigger one draws no coast of its own")
	# --- the fill report state() publishes for the real plate
	var fw2 = FakeWorld.new()
	for i in 4:
		fw2.islands.append({"id": "u_%d" % i, "center": Vector2(float(i - 2) * 400.0, 120.0),
			"radius": 80.0, "height": 34.0, "biome": "sand", "spots": []})
	chart.world = fw2
	chart._land_cache = {}
	chart.reset_view()
	var lfr: Dictionary = chart.state(vp)["land_fill"]
	ok(int(lfr.get("count", 0)) == 4, "the fill report covers every island the plate fills",
		str(lfr.get("count", 0)))
	ok(int(lfr.get("points_min", 0)) >= 24, "every filled island polygon has >= 24 vertices",
		str(lfr.get("points_min", 0)))
	var fsum: float = float(lfr.get("sum_area", 0.0))
	var fun: float = float(lfr.get("union_area", 0.0))
	ok(fsum > 1500.0, "the four islands fill a real area", "%.0f px2" % fsum)
	ok(absf(fun - fsum) / maxf(fsum, 1.0) < 0.05,
		"the plate's union fill covers the sum of its island areas within 5 %",
		"union %.0f vs sum %.0f (%.2f %%)" % [fun, fsum, 100.0 * fun / maxf(fsum, 1.0)])
	ok(int(lfr.get("points_total", 0)) >= 4 * 24, "all four polygons carry the organic outline",
		str(lfr.get("points_total", 0)))
	chart.world = null
	chart._land_cache = {}

	# ================================================================ art pass 2: declutter
	var st4: Dictionary = chart.state(vp)
	var lstat2: Dictionary = st4["label_stats"]
	var lb: Array = st4["labels"]
	ok(int(st4["labels_drawn"]) == lb.size(),
		"state() publishes the same label count it draws", "%d drawn" % int(st4["labels_drawn"]))
	ok(int(st4["labels_dropped"]) == 12 - lb.size(),
		"every one of the 12 ports is either named or counted as dropped",
		"%d drawn, %d dropped" % [lb.size(), int(st4["labels_dropped"])])
	ok(int(st4["labels_dropped"]) > 0, "the crowded plate really does drop names",
		"%d dropped" % int(st4["labels_dropped"]))
	ok(float(st4["label_gap"]) == 8.0, "the minimum gap between two labels is 8 px",
		str(st4["label_gap"]))
	ok(int(st4["label_capacity"]) == int(floor(rect_of(st4["interactive_rect"]).size.x / 90.0)),
		"the plate carries at most one label per 90 px", str(int(st4["label_capacity"])))
	ok(lb.size() <= int(st4["label_capacity"]), "the drawn labels respect the 90 px cap")
	ok(int(lstat2.get("candidates", 0)) == 16 and int(st4["label_stats"]["capacity"]) == int(st4["label_capacity"]),
		"the placement report carries its capacity and candidate count", str(lstat2.get("capacity", -1)))
	var min_gap: float = 1.0e9
	var min_centre: float = 1.0e9
	var overlap_pair: bool = false
	for i in lb.size():
		var ra: Rect2 = rect_of((lb[i] as Dictionary)["rect"])
		for j in range(i + 1, lb.size()):
			var rb2: Rect2 = rect_of((lb[j] as Dictionary)["rect"])
			if ra.intersects(rb2):
				overlap_pair = true
			var gapx: float = maxf(0.0, maxf(ra.position.x - rb2.end.x, rb2.position.x - ra.end.x))
			var gapy: float = maxf(0.0, maxf(ra.position.y - rb2.end.y, rb2.position.y - ra.end.y))
			min_gap = minf(min_gap, maxf(gapx, gapy))
			min_centre = minf(min_centre, ra.get_center().distance_to(rb2.get_center()))
	ok(not overlap_pair, "zero overlaps among the drawn labels", "%d labels" % lb.size())
	ok(min_gap >= 8.0, "no two drawn labels sit closer than the 8 px gap",
		"min gap %.1f px" % min_gap)
	ok(min_centre >= 90.0, "and no two labels share a 90 px slot",
		"min centre distance %.0f px" % min_centre)
	ok(int(lstat2.get("dropped_density", 0)) >= 1,
		"the four-port cluster is what the 90 px rule drops",
		"%d density drops, %d collisions" % [int(lstat2.get("dropped_density", 0)),
			int(lstat2.get("dropped_collision", 0))])
	# furniture and routes are label obstacles: nothing printed on them
	var furn_clash: bool = false
	var route_clash: bool = false
	var route_pairs: Array = []
	for r5 in (st4["routes"] as Array):
		var segs5: Array = (r5 as Dictionary)["segments"]
		if segs5.is_empty():
			continue
		var s0: Array = segs5[0]
		var s1: Array = segs5[segs5.size() - 1]
		route_pairs.append([Vector2(float(s0[0]), float(s0[1])),
			Vector2(float(s1[2]), float(s1[3]))])
	for l2 in lb:
		var rl: Rect2 = rect_of((l2 as Dictionary)["rect"])
		for o2 in st4["obstacles"]:
			if rl.intersects(rect_of(o2)):
				furn_clash = true
		if rl.intersects(rect_of(st4["legend_panel"]).grow(2.0)) \
				or rl.intersects(rect_of(st4["scale_panel"]).grow(2.0)):
			furn_clash = true
		for pr in route_pairs:
			if chart._seg_hits_rect(pr[0], pr[1], rl, 0.0):
				route_clash = true
	ok(not furn_clash, "no drawn label sits on the rose, zoom stack, legend or scale",
		"%d labels" % lb.size())
	ok(not route_clash, "no drawn label sits on a trade route", "%d routes" % route_pairs.size())
	# the capacity rule on a narrow plate
	var narrow := Rect2(0.0, 0.0, 420.0, 600.0)
	ok(chart.label_capacity(narrow) == 4, "a 420 px plate is capped at 4 names",
		str(chart.label_capacity(narrow)))
	var many: Array = []
	for i in 10:
		many.append({"id": "n%d" % i, "name": "Cove %d" % i,
			"pos": Vector2(40.0 + float(i % 5) * 80.0, 80.0 + float(i / 5) * 300.0),
			"colour": Chart.C_GOLD, "dist": float(i)})
	var cap_lab: Array = chart.place_labels(many, narrow, 20, [])
	ok(cap_lab.size() <= 4, "the 90 px cap holds when 10 points ask for names",
		"%d placed" % cap_lab.size())
	ok(int(chart.label_report.get("dropped_capacity", 0)) >= 1,
		"the overflow is counted as capacity drops", str(chart.label_report.get("dropped_capacity", 0)))
	# route avoidance, both ways: dodge one line, drop when every candidate is crossed
	var route_one: Array = [{"id": "rp", "name": "Route Cay", "pos": Vector2(200, 300),
		"colour": Chart.C_GOLD, "dist": 1.0}]
	var lone: Array = chart.place_labels(route_one, narrow, 8, [])
	ok(lone.size() == 1, "a lone port keeps its name")
	var one_line: Array = [{"a": Vector2(0.0, 300.0), "b": Vector2(420.0, 300.0),
		"box": Rect2(0.0, 300.0, 420.0, 0.0)}]
	var dodged: Array = chart.place_labels(route_one, narrow, 8, [], one_line)
	ok(dodged.size() == 1
		and not chart._seg_hits_rect(Vector2(0, 300), Vector2(420, 300),
			rect_of((dodged[0] as Dictionary)["rect"]), 0.0),
		"a label that would sit on a route moves off the line instead")
	var net: Array = []
	for k in 13:
		var yy: float = 300.0 + float(k - 6) * 6.0
		net.append({"a": Vector2(0.0, yy), "b": Vector2(420.0, yy), "box": Rect2(0.0, yy, 420.0, 0.0)})
	var blocked: Array = chart.place_labels(route_one, narrow, 8, [], net)
	ok(blocked.is_empty(), "a name every route line crosses is dropped, not overprinted",
		"%d placed" % blocked.size())
	ok(int(chart.label_report.get("dropped_route", 0)) > 0,
		"the drop is counted as a route clash", str(chart.label_report.get("dropped_route", 0)))
	var rose_cay: Array = [{"id": "rc2", "name": "Rose Cay", "pos": chart.rose_centre(area_z),
		"colour": Chart.C_GOLD, "dist": 1.0}]
	var rose_drop: Array = chart.place_labels(rose_cay, area_z, 8, [chart.rose_rect(area_z)])
	ok(rose_drop.is_empty() and int(chart.label_report.get("dropped_furniture", 0)) > 0,
		"a name on the rose is dropped as a furniture clash",
		"%d furniture tries" % int(chart.label_report.get("dropped_furniture", 0)))

	# ================================================================ art pass 2: parchment furniture
	var furn: Dictionary = st4["furniture"]
	var keys4: Array = ["legend", "scale", "banner", "top_strip"]
	var all_four: bool = true
	var min_fill_luma: float = 9.0
	var all_rule: bool = true
	var all_paper: bool = true
	var all_on_screen: bool = true
	var border_dark: bool = true
	var screen4 := Rect2(Vector2.ZERO, vp)
	for k2 in keys4:
		if not furn.has(k2):
			all_four = false
			continue
		var fd: Dictionary = furn[k2]
		var fl: Array = fd["fill"]
		var fcol4 := Color(float(fl[0]), float(fl[1]), float(fl[2]), 1.0)
		min_fill_luma = minf(min_fill_luma, chart.color_luma(fcol4))
		if absf(float(fd["border_px"]) - 1.0) > 0.001:
			all_rule = false
		if not (fcol4.is_equal_approx(Chart.C_PARCH) or fcol4.is_equal_approx(Chart.C_CREAM)):
			all_paper = false
		if not screen4.encloses(rect_of(fd["rect"])):
			all_on_screen = false
		if float(fd["border_luma"]) > 0.25:
			border_dark = false
	ok(all_four, "legend, scale, banner and top strip all publish a parchment chip")
	ok(min_fill_luma >= 0.55,
		"the darkest furniture fill clears luma 0.55: no stark black box on the chart",
		"%.2f" % min_fill_luma)
	ok(all_paper, "every chip is filled with C_PARCH or C_CREAM, never a black fill")
	ok(all_rule, "every chip keeps its 1 px border")
	ok(border_dark, "and that border is ink, not paper")
	ok(all_on_screen, "every chip sits on screen")
	ok(float(furn["top_strip"]["fill_luma"]) > 0.75,
		"the top strip is a light cream chip, not a dark bar",
		"%.2f" % float(furn["top_strip"]["fill_luma"]))
	var hr4: Rect2 = rect_of(furn["top_strip"]["rect"])
	ok(hr4.position.y >= 56.0 and hr4.end.y <= rect_of(st4["interactive_rect"]).position.y,
		"the top strip lives between the HUD bar and the plate",
		"%.0f..%.0f" % [hr4.position.y, hr4.end.y])
	ok(hr4.size.x >= 400.0, "and spans the chart width", "%.0f px" % hr4.size.x)
	ok(int(st4["header_fonts"]["sub"]) == 14, "the top strip keeps its 14 px labels",
		str(int(st4["header_fonts"]["sub"])))
	ok(int(st4["header_fonts"]["title"]) == 24, "and its 24 px title",
		str(int(st4["header_fonts"]["title"])))
	ok(rect_of(furn["banner"]["rect"]).is_equal_approx(rect_of(st4["summary_rect"])),
		"the prompt banner chip IS the course row rect")
	ok(rect_of(furn["legend"]["rect"]).is_equal_approx(rect_of(st4["legend_panel"]))
		and rect_of(furn["scale"]["rect"]).is_equal_approx(rect_of(st4["scale_panel"])),
		"the legend and scale chips are the panels state() publishes")
	var src2: String = FileAccess.get_file_as_string("res://scripts/ui/chart.gd")
	ok(src2.count("_draw_chip(") >= 4,
		"legend, scale, banner and top strip are all drawn through the one chip helper",
		"%d call sites" % src2.count("_draw_chip("))
	ok(src2.contains("_draw_chip(c, hr, C_CREAM)") and src2.contains("_draw_chip(c, panel, C_PARCH)"),
		"the top strip and the legend are filled with cream / parchment, not the backdrop")

	# ================================================================ art pass 2: routes under labels
	var order: Array = st4["draw_order"]
	ok(order.find("routes") >= 0 and order.find("labels") >= 0
		and order.find("routes") < order.find("labels"),
		"trade routes are painted before the labels",
		"%d < %d" % [order.find("routes"), order.find("labels")])
	ok(absf(float(st4["route_style"]["contrast"]) - 0.6) < 0.001,
		"the route contrast factor is 0.60", str(st4["route_style"]["contrast"]))
	ok(float(st4["label_halo_px"]) >= 1.5,
		"every label carries a 1.5 px parchment halo", str(st4["label_halo_px"]))
	var ratio_hi: float = 0.0
	var ratio_lo: float = 9.0
	var route_n: int = 0
	for r6 in (st4["routes"] as Array):
		var rdd: Dictionary = r6
		var base_c: float = float(rdd["base_contrast"])
		if base_c <= 0.0:
			continue
		route_n += 1
		var ratio: float = float(rdd["contrast"]) / base_c
		ratio_hi = maxf(ratio_hi, ratio)
		ratio_lo = minf(ratio_lo, ratio)
	ok(route_n >= 2, "the routes are still drawn", str(route_n))
	ok(ratio_hi <= 0.63,
		"no route is more than 60 % of the old route ink contrast",
		"worst %.3f of the full ink" % ratio_hi)
	ok(ratio_lo >= 0.50, "and none is dimmer than half of it either", "worst %.3f" % ratio_lo)
	ok(src2.contains("box.grow(LABEL_HALO_PX)"),
		"the halo is a parchment grow drawn under each label chip")
	ok(src2.contains("_coast_runs(") and src2.contains("_pt_in_poly("),
		"the merged outer coast is in the drawing path")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
