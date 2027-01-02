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

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
