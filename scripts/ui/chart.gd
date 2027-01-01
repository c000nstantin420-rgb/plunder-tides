extends CanvasLayer
## Chart overlay (M) — wave 11: a chart you can actually read.
##
## The wave-11 contract (§C.1) asks for six things the old chart did not have: a legend
## plate, port names that do not pile on top of each other, danger as a tinted BAND
## rather than scattered tint, a "you are here" marker that shows the heading, a scale
## bar in metres, and a routes layer that joins known ports with dashed lines.
##
## Everything the drawing needs is computed once in layout() and published by state(),
## so the whole chart can be checked headless — no renderer, no world, no autoload:
##   state()["legend"]   >= 5 entries, each {label, swatch, kind}
##   state()["labels"]   port names with their box and font size (>= 13 px, no overlap)
##   state()["bands"]    merged danger bands
##   state()["routes"]   known ports joined by dashed lines (segments <= dash length)
##   state()["marker"]   own position, heading in degrees, the heading vector
##   state()["scale"]    metre scale bar {m, px, label}
##
## The script deliberately does not name DB or Game: both are autoloads and a
## `--script` SceneTree run does not register autoloads, which would make this file
## fail to compile in the test runner. They are resolved lazily through /root instead,
## which is the same node in game.

const C_INK := Color(0.09, 0.12, 0.13)
const C_PARCH := Color(0.10, 0.13, 0.14, 0.96)
const C_LAND := Color(0.30, 0.29, 0.22)
const C_SHORE := Color(0.45, 0.42, 0.30)
const C_GOLD := Color(0.85, 0.69, 0.29)
const C_TEXT := Color(0.90, 0.88, 0.80)
const C_MUTED := Color(0.55, 0.60, 0.60)
const C_DANGER := Color(0.62, 0.22, 0.18)
const C_ROUTE := Color(0.55, 0.48, 0.30, 0.55)
const C_SHIP := Color(0.92, 0.95, 0.88)
const C_NAVAL := Color(0.80, 0.26, 0.22)
const C_BLACK := Color(0.72, 0.36, 0.58)
const C_ENEMY := Color(0.78, 0.34, 0.30)
const C_WRECK := Color(0.85, 0.60, 0.45)
const C_SCRIM := Color(0.02, 0.04, 0.05, 0.55)

## Port labels are 13 px: 12 px was the old size and it read as noise at 1280x800.
const FONT_LABEL := 13
const FONT_TINY := 12
const LABEL_BOX_H := 16.0
const LABEL_MAX := 14
const DASH_PX := 7.0
const GAP_PX := 5.0
const DANGER_GATE := 0.30

var main = null
var root: Control
var world = null
var player_pos := Vector2.ZERO
var player_heading := 0.0
var range_m: float = 3000.0
var enemies: Array = []
var routes: Array = []
var ports: Array = []
## Test seam: danger cells as [{"rect": Rect2, "danger": float}] in chart pixels, used
## when there is no world to sample regions from (the headless suite has none).
var danger_cells_override: Array = []
var _font: Font
var _font_bold: Font

func _ready() -> void:
	layer = 20
	visible = false
	_font = load("res://assets/fonts/DejaVuSans.ttf")
	_font_bold = load("res://assets/fonts/DejaVuSerif-Bold.ttf")
	if _font == null:
		_font = ThemeDB.fallback_font
	if _font_bold == null:
		_font_bold = _font
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.draw.connect(_draw_chart)
	# Touch-first: the chart used to close on ESC only, which does not exist on the iPad.
	# 64 px target in the top-right corner, above everything the chart draws.
	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.anchor_left = 1.0
	close_btn.anchor_right = 1.0
	close_btn.offset_left = -88.0
	close_btn.offset_right = -24.0
	close_btn.offset_top = 24.0
	close_btn.offset_bottom = 88.0
	close_btn.focus_mode = Control.FOCUS_NONE
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.16, 0.13, 0.08, 0.96)
	csb.border_color = C_GOLD
	csb.set_border_width_all(1)
	csb.set_corner_radius_all(8)
	for s in ["normal", "hover", "pressed"]:
		close_btn.add_theme_stylebox_override(s, csb)
	close_btn.add_theme_color_override("font_color", C_TEXT)
	close_btn.add_theme_font_size_override("font_size", 22)
	close_btn.pressed.connect(hide_chart)
	add_child(close_btn)

# --------------------------------------------------------------- autoload-free access

## DB and Game are autoloads; a `--script` run does not register them, so they are looked
## up by node path instead of being named in this file (naming them would not compile).
func _db_node() -> Node:
	var r: Node = get_node_or_null("/root/DB")
	return r

func _player() -> Dictionary:
	var g: Node = get_node_or_null("/root/Game")
	if g == null:
		return {}
	var p: Variant = g.get("player")
	if p is Dictionary:
		return p
	return {}

## Hull definition with a built-in fallback, so the chart still draws if the
## database autoload is unavailable.
func _ship_def(def_id: String) -> Dictionary:
	var db: Node = _db_node()
	if db != null and db.has_method("ship"):
		var d: Variant = db.call("ship", def_id)
		if d is Dictionary and not (d as Dictionary).is_empty():
			return d
	return {"tier": 1, "size": {"length": 12.0, "beam": 3.6, "masts": 2}}

func _draw_hull(c: CanvasItem, p: Vector2, heading: float, def_id: String, col: Color, sc: float) -> void:
	var def: Dictionary = _ship_def(def_id)
	var size: Dictionary = def.get("size", {"length": 12.0, "beam": 3.6, "masts": 1})
	var L: float = clampf(float(size.get("length", 12.0)) * sc * 2.0, 5.0, 18.0)
	var B: float = clampf(float(size.get("beam", 3.6)) * sc * 2.0, 1.6, 7.0)
	var masts: int = int(size.get("masts", 1))
	var dir := Vector2(sin(heading), -cos(heading))
	var side := Vector2(-dir.y, dir.x)
	var bow: Vector2 = p + dir * L * 0.5
	var stern: Vector2 = p - dir * L * 0.45
	var q1: Vector2 = p + dir * L * 0.12 + side * B * 0.5
	var q2: Vector2 = p + dir * L * 0.12 - side * B * 0.5
	var q3: Vector2 = p - dir * L * 0.4 + side * B * 0.34
	var q4: Vector2 = p - dir * L * 0.4 - side * B * 0.34
	var pts := PackedVector2Array([bow, q1, q3, stern, q4, q2])
	c.draw_colored_polygon(pts, Color(col.r, col.g, col.b, 0.55))
	pts.append(bow)
	c.draw_polyline(pts, col, 1.4)
	# masts read as ticks across the hull, one per mast
	for i in masts:
		var t: float = (float(i) + 1.0) / (float(masts) + 0.6) - 0.42
		var mp: Vector2 = p + dir * (L * t)
		c.draw_line(mp - side * B * 0.42, mp + side * B * 0.42, col.lightened(0.4), 1.0)
	# size badge: number of pips = deck class (1..4) from the tier
	var tier: int = clampi(int(def.get("tier", 0)), 0, 5)
	if L > 6.0:
		c.draw_string(_font, p + dir * (L * 0.5 + 9.0) + Vector2(-3, 4), "%d" % (tier + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(col.r, col.g, col.b, 0.8))

func refresh(p_world, p_pos: Vector2, p_heading: float, p_enemies: Array) -> void:
	world = p_world
	player_pos = p_pos
	player_heading = p_heading
	enemies = p_enemies
	if world != null:
		ports = world.ports()
		routes = world.trade_routes()
	if root != null:
		root.queue_redraw()

func show_chart() -> void:
	visible = true
	if root != null:
		root.queue_redraw()

func hide_chart() -> void:
	visible = false

func is_open() -> bool:
	return visible

func set_range(m: float) -> void:
	range_m = clampf(m, 1200.0, 12000.0)
	if root != null:
		root.queue_redraw()

# ------------------------------------------------------------------------- pure layout

func view_size() -> Vector2:
	if root != null and root.size.x > 10.0:
		return root.size
	return Vector2(1280, 800)

## Chart plate. 92 px down for the header, and 250 px off the bottom so the legend plate
## below it has room for two columns of 13 px text instead of one cramped row.
func chart_area(sz: Vector2) -> Rect2:
	return Rect2(70.0, 92.0, maxf(240.0, sz.x - 140.0), maxf(240.0, sz.y - 250.0))

func chart_strip(sz: Vector2) -> Rect2:
	var area: Rect2 = chart_area(sz)
	var y: float = area.end.y + 12.0
	return Rect2(70.0, y, maxf(240.0, sz.x - 140.0), maxf(96.0, sz.y - y - 8.0))

func legend_rect(strip: Rect2) -> Rect2:
	return Rect2(strip.position.x, strip.position.y, minf(720.0, strip.size.x * 0.62), strip.size.y)

func scale_rect(strip: Rect2) -> Rect2:
	var lg: Rect2 = legend_rect(strip)
	return Rect2(lg.end.x + 12.0, strip.position.y, maxf(140.0, strip.end.x - lg.end.x - 12.0), strip.size.y)

## The chart's own vocabulary. Every entry is a label plus the colour it is drawn in;
## state()["legend"] publishes exactly this list, laid out.
func legend_entries() -> Array:
	return [
		{"label": "Harbour", "swatch": C_GOLD, "kind": "dot"},
		{"label": "Naval port", "swatch": C_NAVAL, "kind": "dot"},
		{"label": "Black market", "swatch": C_BLACK, "kind": "dot"},
		{"label": "Trade route", "swatch": C_ROUTE, "kind": "dash"},
		{"label": "Danger band", "swatch": C_DANGER, "kind": "band"},
		{"label": "Your ship + heading", "swatch": C_SHIP, "kind": "tri"},
		{"label": "Enemy sail", "swatch": C_ENEMY, "kind": "tri"},
		{"label": "Wreck / cargo", "swatch": C_WRECK, "kind": "cross"},
	]

func legend_layout(panel: Rect2, cols: int = 2) -> Array:
	var entries: Array = legend_entries()
	var n: int = entries.size()
	var rows: int = maxi(1, int(ceil(float(n) / float(cols))))
	var col_w: float = (panel.size.x - 32.0) / float(cols)
	# the first row starts under the LEGEND title, so the heading never sits on an entry
	var top: float = panel.position.y + 38.0
	var row_h: float = (panel.size.y - 46.0) / float(rows)
	var out: Array = []
	for i in n:
		var e: Dictionary = entries[i]
		var col: int = i % cols
		var row: int = i / cols
		var x: float = panel.position.x + 16.0 + float(col) * col_w
		var y: float = top + float(row) * row_h
		var sw := Rect2(x, y, 13.0, 13.0)
		out.append({
			"label": String(e["label"]), "swatch": e["swatch"], "kind": String(e["kind"]),
			"swatch_rect": [sw.position.x, sw.position.y, sw.size.x, sw.size.y],
			"text": [x + 21.0, y + 11.0],
		})
	return out

func _text_w(s: String, px: int) -> float:
	if _font != null:
		return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	# fallback metric so layout() still works without a font resource (headless)
	return float(s.length()) * float(px) * 0.56

func px_per_m(area: Rect2) -> float:
	return minf(area.size.x, area.size.y) / maxf(range_m, 1.0)

func chart_centre(area: Rect2) -> Vector2:
	return area.position + area.size * 0.5

## Ports inside the plate, nearest first, with their chart position.
func port_points(area: Rect2) -> Array:
	var out: Array = []
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	for p in ports:
		var pd: Dictionary = p
		var wpos: Vector2 = pd.get("pos", Vector2.ZERO)
		var sp: Vector2 = centre + (wpos - player_pos) * sc
		if not area.grow(2.0).has_point(sp):
			continue
		var col: Color = C_GOLD
		var svc: Array = pd.get("services", [])
		if svc.has("black_market"):
			col = C_BLACK
		elif String(pd.get("type", "")) == "naval":
			col = C_NAVAL
		out.append({
			"id": String(pd.get("id", "")), "name": String(pd.get("name", "?")),
			"pos": sp, "colour": col, "dist": player_pos.distance_to(wpos),
			"type": String(pd.get("type", "port")),
		})
	out.sort_custom(func(a, b): return float(a["dist"]) < float(b["dist"]))
	return out

## Greedy label placement: eight candidate offsets per port, nearest port first, first
## free box wins. A label is only dropped when every candidate collides, which is what
## keeps 13 px names readable at 1280x800 instead of overprinting each other.
func place_labels(pts: Array, area: Rect2, max_labels: int = LABEL_MAX) -> Array:
	var out: Array = []
	var boxes: Array = []
	var inner: Rect2 = area.grow(-2.0)
	for item in pts:
		if out.size() >= max_labels:
			break
		var d: Dictionary = item
		var name: String = String(d["name"])
		var sp: Vector2 = d["pos"]
		var tw: float = _text_w(name, FONT_LABEL) + 4.0
		var h: float = LABEL_BOX_H
		var cands: Array = [
			Vector2(9.0, -h * 0.5),
			Vector2(-9.0 - tw, -h * 0.5),
			Vector2(-tw * 0.5, -h - 5.0),
			Vector2(-tw * 0.5, 5.0),
			Vector2(9.0, -h - 3.0),
			Vector2(-9.0 - tw, -h - 3.0),
			Vector2(9.0, 4.0),
			Vector2(-9.0 - tw, 4.0),
		]
		var box := Rect2()
		var found: bool = false
		for off in cands:
			var r := Rect2(sp + (off as Vector2), Vector2(tw, h))
			if not inner.encloses(r):
				continue
			var bad: bool = false
			for b in boxes:
				if r.intersects((b as Rect2).grow(2.0)):
					bad = true
					break
			if bad:
				continue
			box = r
			found = true
			break
		if not found:
			continue
		boxes.append(box)
		out.append({
			"name": name, "id": String(d["id"]), "pos": sp, "colour": d["colour"],
			"rect": [box.position.x, box.position.y, box.size.x, box.size.y],
			"font": FONT_LABEL,
		})
	return out

## Danger cells in chart pixels. With a world they come from its region grid; in the
## headless suite they come from the override seam.
func danger_cells(area: Rect2) -> Array:
	var out: Array = []
	if not danger_cells_override.is_empty():
		for e in danger_cells_override:
			var d: Dictionary = e
			var r: Rect2 = d.get("rect", Rect2())
			out.append({"rect": r, "danger": clampf(float(d.get("danger", 0.5)), 0.0, 1.0)})
		return out
	if world == null:
		return out
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	var b: float = 768.0
	var bci0: int = int(floor((player_pos.x - range_m * 0.5) / b))
	var bcj0: int = int(floor((player_pos.y - range_m * 0.5) / b))
	var bci1: int = int(floor((player_pos.x + range_m * 0.5) / b))
	var bcj1: int = int(floor((player_pos.y + range_m * 0.5) / b))
	for bcj in range(bcj0, bcj1 + 1):
		for bci in range(bci0, bci1 + 1):
			var reg: Dictionary = world.region(bci * b + b * 0.5, bcj * b + b * 0.5)
			var danger: float = float(reg.get("danger", 0.0))
			if danger < DANGER_GATE:
				continue
			var p0: Vector2 = centre + (Vector2(bci * b, bcj * b) - player_pos) * sc
			out.append({"rect": Rect2(p0, Vector2(b * sc, b * sc)), "danger": clampf(danger, 0.0, 1.0)})
	return out

## Cells on one row merge into a single tinted band. That is the whole point of this
## function: the old chart tinted every cell separately with its own border, which read
## as a grid of muddy squares rather than a stretch of bad water.
func merge_bands(cells: Array) -> Array:
	var rows: Dictionary = {}
	for c in cells:
		var d: Dictionary = c
		var r: Rect2 = d["rect"]
		if r.size.x < 1.0:
			continue
		var key: int = int(round(r.position.y * 10.0))
		if not rows.has(key):
			rows[key] = []
		(rows[key] as Array).append(d)
	var out: Array = []
	for key in rows.keys():
		var list: Array = rows[key]
		list.sort_custom(func(a, b): return (a["rect"] as Rect2).position.x < (b["rect"] as Rect2).position.x)
		var run: Dictionary = {}
		for item in list:
			var r: Rect2 = item["rect"]
			if run.is_empty():
				run = {"x0": r.position.x, "x1": r.end.x, "y": r.position.y,
					"h": r.size.y, "sum": float(item["danger"]), "n": 1}
				continue
			if r.position.x <= float(run["x1"]) + 1.0:
				run["x1"] = maxf(float(run["x1"]), r.end.x)
				run["sum"] = float(run["sum"]) + float(item["danger"])
				run["n"] = int(run["n"]) + 1
			else:
				out.append(_band_from_run(run))
				run = {"x0": r.position.x, "x1": r.end.x, "y": r.position.y,
					"h": r.size.y, "sum": float(item["danger"]), "n": 1}
		if not run.is_empty():
			out.append(_band_from_run(run))
	out.sort_custom(func(a, b): return (a["rect"] as Rect2).position.y < (b["rect"] as Rect2).position.y)
	return out

func _band_from_run(run: Dictionary) -> Dictionary:
	var r := Rect2(float(run["x0"]), float(run["y"]), float(run["x1"]) - float(run["x0"]), float(run["h"]))
	var dg: float = float(run["sum"]) / float(maxi(1, int(run["n"])))
	return {"rect": r, "danger": dg, "label": "DANGER %d%%" % int(round(dg * 100.0))}

## Liang–Barsky: the part of a→b that lies inside the plate.
func clip_segment(a: Vector2, b: Vector2, rect: Rect2) -> Array:
	var d: Vector2 = b - a
	var t0: float = 0.0
	var t1: float = 1.0
	for axis in 2:
		var s: float = a.x if axis == 0 else a.y
		var dd: float = d.x if axis == 0 else d.y
		var lo: float = rect.position.x if axis == 0 else rect.position.y
		var hi: float = rect.end.x if axis == 0 else rect.end.y
		if absf(dd) < 0.00001:
			if s < lo or s > hi:
				return []
			continue
		var ta: float = (lo - s) / dd
		var tb: float = (hi - s) / dd
		if ta > tb:
			var tmp: float = ta
			ta = tb
			tb = tmp
		t0 = maxf(t0, ta)
		t1 = minf(t1, tb)
		if t0 > t1:
			return []
	return [a + d * t0, a + d * t1]

## Route layer: only routes whose two ends are known ports, clipped to the plate, split
## into the dashes that are actually drawn.
func route_lines(area: Rect2) -> Array:
	var out: Array = []
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	var known: Dictionary = {}
	for p in ports:
		var pd: Dictionary = p
		known[String(pd.get("id", ""))] = pd.get("pos", Vector2.ZERO)
	for r in routes:
		var rd: Dictionary = r
		var from_id: String = String(rd.get("from", ""))
		var to_id: String = String(rd.get("to", ""))
		if not known.has(from_id) or not known.has(to_id):
			continue
		var a: Vector2 = centre + ((known[from_id] as Vector2) - player_pos) * sc
		var b: Vector2 = centre + ((known[to_id] as Vector2) - player_pos) * sc
		var clipped: Array = clip_segment(a, b, area.grow(-1.0))
		if clipped.size() < 2:
			continue
		var seg: Array = clipped_segments(clipped, DASH_PX, GAP_PX)
		if seg.is_empty():
			continue
		var danger_r: float = clampf(float(rd.get("danger", 0.0)), 0.0, 1.0)
		out.append({
			"from": from_id, "to": to_id, "points": clipped, "segments": seg,
			"dash": DASH_PX, "gap": GAP_PX, "danger": danger_r,
			"colour": C_ROUTE.lerp(C_DANGER, danger_r),
		})
	return out

## Split a polyline into dash segments of `dash`/`gap`, measured along the path so the
## rhythm does not restart on every vertex.
func clipped_segments(pts: Array, dash: float, gap: float) -> Array:
	var out: Array = []
	var d: float = maxf(dash, 0.5)
	var g: float = maxf(gap, 0.5)
	var period: float = d + g
	var walked: float = 0.0
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		var seg: float = a.distance_to(b)
		if seg < 0.001:
			continue
		var dirv: Vector2 = (b - a) / seg
		var t: float = 0.0
		while t < seg - 0.001:
			var pat: float = fposmod(walked + t, period)
			if pat < d:
				var take: float = minf(d - pat, seg - t)
				out.append([a + dirv * t, a + dirv * (t + take)])
				t += take
			else:
				t += minf(period - pat, seg - t)
		walked += seg
	return out

## Metre scale bar: the round distance whose bar lands in 90..190 px at this range.
func scale_bar(area: Rect2, m_range: float) -> Dictionary:
	var sc: float = minf(area.size.x, area.size.y) / maxf(m_range, 1.0)
	var raw_m: float = 150.0 / maxf(sc, 0.00001)
	var m: float = _nice_distance(raw_m)
	var px: float = m * sc
	var label: String = ("%.1f km" % (m / 1000.0)) if m >= 1000.0 else ("%d m" % int(round(m)))
	return {"m": m, "px": px, "label": label, "px_per_m": sc}

func _nice_distance(raw_m: float) -> float:
	if raw_m <= 0.0:
		return 100.0
	var exp: float = floor(log(raw_m) / log(10.0))
	var base: float = pow(10.0, exp)
	var f: float = raw_m / base
	var mult: float = 1.0
	if f >= 5.0:
		mult = 5.0
	elif f >= 2.0:
		mult = 2.0
	return mult * base

## "You are here": a needle that points where the bow points, plus a heading ring.
func marker_geometry(centre: Vector2, heading: float) -> Dictionary:
	var dir := Vector2(sin(heading), -cos(heading))
	var side := Vector2(-dir.y, dir.x)
	var tip: Vector2 = centre + dir * 19.0
	var tail_l: Vector2 = centre - dir * 10.0 + side * 9.0
	var tail_r: Vector2 = centre - dir * 10.0 - side * 9.0
	var notch: Vector2 = centre - dir * 4.0
	var hull := PackedVector2Array([tip, tail_l, notch, tail_r])
	var box := Rect2(centre - Vector2(20.0, 20.0), Vector2(40.0, 40.0))
	var deg: float = fposmod(rad_to_deg(heading), 360.0)
	return {
		"pos": centre, "dir": dir, "tip": tip, "hull": hull, "box": box,
		"heading": heading, "heading_deg": deg,
		"compass": "%s %03d°" % [_compass_point(deg), int(round(deg)) % 360],
	}

func _compass_point(deg: float) -> String:
	var names: Array = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var idx: int = int(round(fposmod(deg, 360.0) / 45.0)) % 8
	return String(names[idx])

## Everything the chart needs, computed once per draw and published by state().
func layout(sz: Vector2 = Vector2.ZERO) -> Dictionary:
	if sz.x < 10.0:
		sz = view_size()
	var area: Rect2 = chart_area(sz)
	var strip: Rect2 = chart_strip(sz)
	var lg: Rect2 = legend_rect(strip)
	var sp: Rect2 = scale_rect(strip)
	var pts: Array = port_points(area)
	var labels: Array = place_labels(pts, area, LABEL_MAX)
	var bands: Array = merge_bands(danger_cells(area))
	var route_out: Array = route_lines(area)
	var marker: Dictionary = marker_geometry(chart_centre(area), player_heading)
	var scale: Dictionary = scale_bar(area, range_m)
	var legend: Array = legend_layout(lg)
	var min_font: int = 99
	for l in labels:
		min_font = mini(min_font, int((l as Dictionary)["font"]))
	if labels.is_empty():
		min_font = FONT_LABEL
	return {
		"size": sz, "area": area, "strip": strip,
		"legend_panel": lg, "scale_panel": sp,
		"legend": legend, "labels": labels, "bands": bands,
		"routes": route_out, "marker": marker, "scale": scale,
		"ports": pts, "font_min": min_font,
	}

## Published for the test bridge and the headless suite. Pass a size to describe a
## viewport other than the current one (the suite checks the 1280x800 target).
func state(sz: Vector2 = Vector2.ZERO) -> Dictionary:
	var L: Dictionary = layout(sz)
	var labels_out: Array = []
	for l in L["labels"]:
		var ld: Dictionary = l
		labels_out.append({
			"name": String(ld["name"]), "rect": ld["rect"], "font": int(ld["font"]),
			"pos": [ld["pos"].x, ld["pos"].y],
		})
	var bands_out: Array = []
	for b in L["bands"]:
		var bd: Dictionary = b
		var r: Rect2 = bd["rect"]
		bands_out.append({
			"rect": [r.position.x, r.position.y, r.size.x, r.size.y],
			"danger": float(bd["danger"]), "label": String(bd["label"]),
		})
	var routes_out: Array = []
	for r in L["routes"]:
		var rd: Dictionary = r
		var segs: Array = []
		for s in rd["segments"]:
			var sa: Array = s
			var a: Vector2 = sa[0]
			var b: Vector2 = sa[1]
			segs.append([a.x, a.y, b.x, b.y])
		routes_out.append({
			"from": String(rd["from"]), "to": String(rd["to"]),
			"segments": segs, "dash": float(rd["dash"]), "gap": float(rd["gap"]),
			"danger": float(rd["danger"]),
		})
	var mk: Dictionary = L["marker"]
	var sc: Dictionary = L["scale"]
	var pts_out: Array = []
	for p in L["ports"]:
		var pd: Dictionary = p
		pts_out.append({"id": String(pd["id"]), "name": String(pd["name"]),
			"pos": [pd["pos"].x, pd["pos"].y]})
	return {
		"open": is_open(),
		"size": [L["size"].x, L["size"].y],
		"area": [L["area"].position.x, L["area"].position.y, L["area"].size.x, L["area"].size.y],
		"range_m": range_m,
		"legend": L["legend"],
		"labels": labels_out,
		"label_font_min": int(L["font_min"]),
		"bands": bands_out,
		"routes": routes_out,
		"ports": pts_out,
		"marker": {
			"pos": [mk["pos"].x, mk["pos"].y],
			"heading": float(mk["heading"]),
			"heading_deg": float(mk["heading_deg"]),
			"compass": String(mk["compass"]),
			"tip": [mk["tip"].x, mk["tip"].y],
			"rect": [mk["box"].position.x, mk["box"].position.y, mk["box"].size.x, mk["box"].size.y],
		},
		"scale": {
			"m": float(sc["m"]), "px": float(sc["px"]),
			"label": String(sc["label"]), "px_per_m": float(sc["px_per_m"]),
		},
	}

# ------------------------------------------------------------------------- drawing

func _draw_chart() -> void:
	var c: Control = root
	if c == null:
		return
	var L: Dictionary = layout(c.size)
	var sz: Vector2 = L["size"]
	var area: Rect2 = L["area"]
	c.draw_rect(Rect2(Vector2.ZERO, sz), C_PARCH)
	c.draw_rect(area, Color(0.06, 0.09, 0.10, 0.95))
	_draw_grid(c, area, L["scale"]["px_per_m"])
	if world != null:
		_draw_land(c, area)
	_draw_bands(c, L["bands"])
	_draw_routes(c, L["routes"])
	_draw_ports(c, L["ports"], L["labels"])
	_draw_enemies(c, area, L["scale"]["px_per_m"])
	_draw_marker(c, L["marker"])
	_draw_gold(c, area, L["scale"]["px_per_m"])
	_draw_north(c, area)
	c.draw_rect(area, C_GOLD, false, 1.5)
	_draw_scale_bar(c, L["scale_panel"], L["scale"])
	_draw_header(c, L)
	_draw_legend(c, L["legend_panel"], L["legend"])

## Faint 100 px graticule: the chart reads as a chart rather than a dark rectangle, and it
## is 12 draw_line calls at any range.
func _draw_grid(c: CanvasItem, area: Rect2, _ppm: float) -> void:
	var step: float = 100.0
	var x: float = area.position.x
	var i: int = 0
	while x < area.end.x:
		var a: float = 0.07 if i % 5 == 0 else 0.035
		c.draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), Color(0.55, 0.68, 0.72, a), 1.0)
		x += step
		i += 1
	var y: float = area.position.y
	i = 0
	while y < area.end.y:
		var a2: float = 0.07 if i % 5 == 0 else 0.035
		c.draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(0.55, 0.68, 0.72, a2), 1.0)
		y += step
		i += 1

## Two passes over every island in view. The shore pass runs first and the land pass
## covers it, so overlapping islands merge into one coastline instead of showing a ring
## around every islet. Shapes are seeded per island, so the coastline is identical on
## every redraw.
func _draw_land(c: CanvasItem, area: Rect2) -> void:
	var sc: float = px_per_m(area)
	var centre: Vector2 = chart_centre(area)
	var isles: Array = []
	var ci0: int = int(floor((player_pos.x - range_m * 0.5) / 256.0))
	var cj0: int = int(floor((player_pos.y - range_m * 0.5) / 256.0))
	var ci1: int = int(floor((player_pos.x + range_m * 0.5) / 256.0))
	var cj1: int = int(floor((player_pos.y + range_m * 0.5) / 256.0))
	for cj in range(cj0, cj1 + 1):
		for ci in range(ci0, ci1 + 1):
			var feats: Dictionary = world.chunk_features(ci, cj)
			for isl in feats.get("islands", []):
				var r_m: float = float(isl["radius"])
				if r_m < 20.0:
					continue
				var ctr: Vector2 = centre + (isl["center"] - player_pos) * sc
				var r: float = r_m * sc
				if not area.grow(r * 1.2).has_point(ctr):
					continue
				var pts := PackedVector2Array()
				var iseed: int = absi(hash(String(isl.get("id", "isl"))))
				for k in 20:
					var ang: float = TAU * float(k) / 20.0
					var j: float = float((iseed + k * 7919) % 1000) / 1000.0
					pts.append(ctr + Vector2(cos(ang), sin(ang)) * r * (0.98 + 0.14 * j))
				isles.append({"ctr": ctr, "pts": pts})
	for item in isles:
		c.draw_colored_polygon(item["pts"], C_SHORE)
	for item in isles:
		var ctr: Vector2 = item["ctr"]
		var inner := PackedVector2Array()
		for v in item["pts"]:
			inner.append(ctr + (v - ctr) * 0.93)
		c.draw_colored_polygon(inner, C_LAND)

## One tinted band per merged run of dangerous water: a fill that grows with danger, a
## solid upper edge and a label. No per-cell borders — that was the "noise" the contract
## names.
func _draw_bands(c: CanvasItem, bands: Array) -> void:
	for b in bands:
		var bd: Dictionary = b
		var r: Rect2 = bd["rect"]
		var dg: float = float(bd["danger"])
		var a: float = clampf(0.05 + dg * 0.13, 0.0, 0.18)
		c.draw_rect(r, Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, a))
		# a soft top edge and a hard bottom rule: the band reads as a stretch of water
		c.draw_rect(Rect2(r.position, Vector2(r.size.x, 3.0)), Color(0.90, 0.40, 0.28, 0.45))
		c.draw_rect(Rect2(r.position + Vector2(0, r.size.y - 1.0), Vector2(r.size.x, 1.0)),
			Color(0.90, 0.40, 0.28, 0.30))
		c.draw_string(_font, r.position + Vector2(8.0, 17.0), String(bd["label"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, Color(0.92, 0.55, 0.42, 0.95))

func _draw_routes(c: CanvasItem, route_out: Array) -> void:
	for r in route_out:
		var rd: Dictionary = r
		var col: Color = rd["colour"]
		col.a = 0.55
		for s in rd["segments"]:
			var sa: Array = s
			c.draw_line(sa[0], sa[1], col, 1.6, true)
		var pts: Array = rd["points"]
		var a: Vector2 = pts[0]
		var b: Vector2 = pts[pts.size() - 1]
		c.draw_circle(a, 2.4, col)
		c.draw_circle(b, 2.4, col)

func _draw_ports(c: CanvasItem, pts: Array, labels: Array) -> void:
	for p in pts:
		var pd: Dictionary = p
		var sp: Vector2 = pd["pos"]
		var col: Color = pd["colour"]
		c.draw_circle(sp, 4.0, col)
		c.draw_circle(sp, 6.5, Color(col.r, col.g, col.b, 0.35))
	for l in labels:
		var ld: Dictionary = l
		var box := Rect2(ld["rect"][0], ld["rect"][1], ld["rect"][2], ld["rect"][3])
		var col: Color = ld["colour"]
		# a plate behind the name so it stays readable over land, a grid line and a band
		c.draw_rect(box, Color(0.04, 0.07, 0.08, 0.72))
		c.draw_rect(box, Color(col.r, col.g, col.b, 0.30), false, 1.0)
		c.draw_string(_font, box.position + Vector2(2, 12), String(ld["name"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, int(ld["font"]), C_TEXT)

func _draw_enemies(c: CanvasItem, area: Rect2, sc: float) -> void:
	var centre: Vector2 = chart_centre(area)
	for e in enemies:
		var ed: Dictionary = e
		var es: Vector2 = centre + (ed["pos"] - player_pos) * sc
		if not area.has_point(es):
			continue
		var col2: Color = C_NAVAL if bool(ed.get("naval", false)) else Color(0.78, 0.62, 0.34)
		if String(ed.get("kind", "")) == "pirate":
			col2 = C_ENEMY
		_draw_hull(c, es, float(ed.get("heading", 0.0)), String(ed.get("def_id", "sloop")), col2, sc)

## Own marker: one shape only (the old chart drew a hull AND a triangle on top of each
## other), with the heading needle and the compass label beside it.
func _draw_marker(c: CanvasItem, mk: Dictionary) -> void:
	var centre: Vector2 = mk["pos"]
	var dir: Vector2 = mk["dir"]
	var side := Vector2(-dir.y, dir.x)
	# heading ribbon: a soft wedge in front of the bow, 26 px long
	var wedge := PackedVector2Array([
		centre + dir * 15.0,
		centre + dir * 41.0 + side * 11.0,
		centre + dir * 41.0 - side * 11.0,
	])
	c.draw_colored_polygon(wedge, Color(0.95, 0.82, 0.40, 0.18))
	c.draw_arc(centre, 15.0, 0.0, TAU, 28, Color(0.95, 0.82, 0.40, 0.55), 1.5)
	c.draw_colored_polygon(mk["hull"], C_SHIP)
	var outline := PackedVector2Array(mk["hull"])
	outline.append(outline[0])
	c.draw_polyline(outline, C_GOLD, 1.6)
	c.draw_line(centre, mk["tip"], C_GOLD, 1.4)
	c.draw_string(_font, centre + Vector2(-70.0, 34.0), "YOU  " + String(mk["compass"]),
		HORIZONTAL_ALIGNMENT_CENTER, 140, FONT_TINY, Color(0.96, 0.88, 0.55, 0.95))

func _draw_gold(c: CanvasItem, area: Rect2, sc: float) -> void:
	var centre: Vector2 = chart_centre(area)
	var pl: Dictionary = _player()
	# active treasure chart
	var amap: Variant = pl.get("active_map", null)
	if amap is Dictionary and not bool((amap as Dictionary).get("dug", false)):
		var apos: Vector2 = (amap as Dictionary).get("pos", Vector2.ZERO)
		var ap: Vector2 = centre + (apos - player_pos) * sc
		if area.has_point(ap):
			var pr: float = 9.0
			c.draw_arc(ap, pr, 0.0, TAU, 20, Color(0.95, 0.8, 0.3), 2.0)
			c.draw_line(ap + Vector2(-pr - 4, 0), ap + Vector2(pr + 4, 0), Color(0.95, 0.8, 0.3), 1.5)
			c.draw_line(ap + Vector2(0, -pr - 4), ap + Vector2(0, pr + 4), Color(0.95, 0.8, 0.3), 1.5)
			c.draw_string(_font, ap + Vector2(13, 4), "X  %dm" % int(player_pos.distance_to(apos)),
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, Color(0.95, 0.85, 0.5))
	# wreck marker (souls-like corpse)
	var corpse: Variant = pl.get("corpse", null)
	if corpse is Dictionary:
		var cpos: Vector2 = (corpse as Dictionary).get("pos", Vector2.ZERO)
		var cp: Vector2 = centre + (cpos - player_pos) * sc
		if area.has_point(cp):
			c.draw_line(cp + Vector2(-6, -6), cp + Vector2(6, 6), C_WRECK, 2.5)
			c.draw_line(cp + Vector2(6, -6), cp + Vector2(-6, 6), C_WRECK, 2.5)
			c.draw_string(_font, cp + Vector2(9, 4), "wreck %dg" % int((corpse as Dictionary).get("gold", 0)),
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, Color(0.85, 0.6, 0.45))

## A metre bar: ticks at both ends and at the middle, the distance written above it.
func _draw_scale_bar(c: CanvasItem, panel: Rect2, sc: Dictionary) -> void:
	c.draw_rect(panel, Color(0.05, 0.08, 0.09, 0.9))
	c.draw_rect(panel, Color(0.85, 0.69, 0.29, 0.35), false, 1.0)
	c.draw_string(_font_bold, panel.position + Vector2(16, 26), "SCALE", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_GOLD)
	var px: float = float(sc["px"])
	var bar_y: float = panel.position.y + 66.0
	var x0: float = panel.position.x + 16.0
	var x1: float = x0 + px
	c.draw_rect(Rect2(x0, bar_y - 4.0, px, 4.0), Color(0.90, 0.88, 0.80, 0.85))
	for t in [0.0, 0.5, 1.0]:
		var tx: float = lerpf(x0, x1, float(t))
		c.draw_line(Vector2(tx, bar_y - 10.0), Vector2(tx, bar_y + 2.0), Color(0.90, 0.88, 0.80, 0.85), 1.5)
	c.draw_string(_font, Vector2(x0, bar_y + 22.0), String(sc["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_TEXT)
	c.draw_string(_font, Vector2(panel.position.x + 16, panel.position.y + 106), "%d m across the plate" % int(round(range_m)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, C_MUTED)

func _draw_north(c: CanvasItem, area: Rect2) -> void:
	var p := Vector2(area.end.x - 34.0, area.position.y + 34.0)
	c.draw_circle(p, 15.0, Color(0.06, 0.14, 0.19, 0.65))
	c.draw_arc(p, 15.0, 0.0, TAU, 24, Color(0.55, 0.68, 0.72, 0.45), 1.0)
	c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -11), p + Vector2(5, 5), p + Vector2(0, 1), p + Vector2(-5, 5)]), C_TEXT)
	c.draw_string(_font, p + Vector2(-4, 26), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_TINY, C_MUTED)

func _draw_header(c: CanvasItem, L: Dictionary) -> void:
	var area: Rect2 = L["area"]
	var region: String = "Open Sea"
	if world != null:
		region = String(world.region(player_pos.x, player_pos.y).get("name", "Open Sea"))
	c.draw_string(_font_bold, Vector2(area.position.x, 58), "CHART", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_GOLD)
	c.draw_string(_font, Vector2(area.position.x + 100, 56), "%s   ·   %0.0f m across" % [region, range_m],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, C_MUTED)
	# stops left of the 64 px close button in the top-right corner
	c.draw_string(_font, Vector2(area.end.x - 280, 56), "M / ESC to close", HORIZONTAL_ALIGNMENT_RIGHT, 180, 13, C_MUTED)

func _draw_legend(c: CanvasItem, panel: Rect2, legend: Array) -> void:
	c.draw_rect(panel, Color(0.05, 0.08, 0.09, 0.9))
	c.draw_rect(panel, Color(0.85, 0.69, 0.29, 0.35), false, 1.0)
	c.draw_string(_font_bold, panel.position + Vector2(16, 20), "LEGEND", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_GOLD)
	for e in legend:
		var ed: Dictionary = e
		var sr := Rect2(ed["swatch_rect"][0], ed["swatch_rect"][1], ed["swatch_rect"][2], ed["swatch_rect"][3])
		var col: Color = ed["swatch"]
		match String(ed["kind"]):
			"dot":
				c.draw_circle(sr.position + Vector2(6.5, 6.5), 4.0, col)
				c.draw_circle(sr.position + Vector2(6.5, 6.5), 6.5, Color(col.r, col.g, col.b, 0.35))
			"dash":
				var y: float = sr.position.y + 6.5
				c.draw_line(Vector2(sr.position.x, y), Vector2(sr.position.x + 11.0, y), col, 2.0, true)
			"band":
				c.draw_rect(sr, Color(col.r, col.g, col.b, 0.22))
				c.draw_rect(Rect2(sr.position, Vector2(sr.size.x, 2.0)), Color(0.90, 0.40, 0.28, 0.8))
			"tri":
				c.draw_colored_polygon(PackedVector2Array([
					sr.position + Vector2(6.5, 0.5), sr.position + Vector2(12.5, 12.5),
					sr.position + Vector2(0.5, 12.5)]), col)
			"cross":
				c.draw_line(sr.position + Vector2(1, 1), sr.position + Vector2(12, 12), col, 2.0)
				c.draw_line(sr.position + Vector2(12, 1), sr.position + Vector2(1, 12), col, 2.0)
		var tp: Array = ed["text"]
		c.draw_string(_font, Vector2(tp[0], tp[1]), String(ed["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_LABEL, C_TEXT)
