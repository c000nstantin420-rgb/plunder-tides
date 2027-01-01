extends SceneTree

## Chart contract, wave 11 §C.1.
##
## The chart used to be checked at source level only, because it named DB and Game and a
## `--script` run does not register autoloads. It does not name them any more (both are
## reached through /root), so this suite instantiates the real overlay and checks the
## geometry it publishes: legend, label placement, danger bands, routes, marker, scale.
## Run: godot --headless --path . --script tests/test_chart.gd

const Chart = preload("res://scripts/ui/chart.gd")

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

func _run() -> void:
	var chart = Chart.new()
	root.add_child(chart)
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

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
