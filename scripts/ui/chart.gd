extends CanvasLayer
## Chart overlay (M). Stylised sea chart: land from chunk islands, ports, trade routes,
## region danger, own position. Sample-based, redrawn only when reopened.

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

var main = null
var root: Control
var world = null
var player_pos := Vector2.ZERO
var player_heading := 0.0
var range_m: float = 3000.0
var enemies: Array = []
var routes: Array = []
var ports: Array = []
var _font: Font
var _font_bold: Font
var _mask_key: String = ""
var _mask_rows: Array = []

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

func _draw_hull(c: CanvasItem, p: Vector2, heading: float, def_id: String, col: Color, sc: float) -> void:
	var def: Dictionary = DB.ship(def_id)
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

func _draw_chart() -> void:
	var c: Control = root
	var sz: Vector2 = c.size
	c.draw_rect(Rect2(0, 0, sz.x, sz.y), C_PARCH)
	var area := Rect2(70, 92, sz.x - 140, sz.y - 190)
	c.draw_rect(area, Color(0.06, 0.09, 0.10, 0.95))
	c.draw_rect(area, C_GOLD, false, 1.5)
	# scale: range_m across the smaller side
	var scale: float = minf(area.size.x, area.size.y) / range_m
	var center: Vector2 = area.position + area.size * 0.5
	if world == null:
		return
	# land: two passes over every island in view. The shore pass runs first and the land
	# pass covers it, so overlapping islands merge into one coastline instead of showing a
	# ring around every islet (that read as polka dots). Shapes are seeded per island, so
	# the coastline is identical on every redraw.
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
				var ctr: Vector2 = center + (isl["center"] - player_pos) * scale
				var r: float = r_m * scale
				if not area.grow(r * 1.2).has_point(ctr):
					continue
				var pts := PackedVector2Array()
				var iseed: int = absi(hash(String(isl.get("id", "isl"))))
				for k in 20:
					var a: float = TAU * float(k) / 20.0
					var j: float = float((iseed + k * 7919) % 1000) / 1000.0
					pts.append(ctr + Vector2(cos(a), sin(a)) * r * (0.98 + 0.14 * j))
				isles.append({"ctr": ctr, "pts": pts})
	# shore pass at full size, land pass shrunk 7 % inside it: a sand rim survives the merge
	for item in isles:
		c.draw_colored_polygon(item["pts"], C_SHORE)
	for item in isles:
		var ctr: Vector2 = item["ctr"]
		var inner := PackedVector2Array()
		for v in item["pts"]:
			inner.append(ctr + (v - ctr) * 0.93)
		c.draw_colored_polygon(inner, C_LAND)
	# region danger: one exact cell per 768 m region, so the tint never stacks into soup.
	# The value is written only on the two most dangerous cells in view, and only when it
	# matters (danger >= 0.55); a label on every cell buried the chart.
	var b: float = 768.0
	var bci0: int = int(floor((player_pos.x - range_m * 0.5) / b))
	var bcj0: int = int(floor((player_pos.y - range_m * 0.5) / b))
	var bci1: int = int(floor((player_pos.x + range_m * 0.5) / b))
	var bcj1: int = int(floor((player_pos.y + range_m * 0.5) / b))
	var danger_cells: Array = []
	for bcj in range(bcj0, bcj1 + 1):
		for bci in range(bci0, bci1 + 1):
			var reg: Dictionary = world.region(bci * b + b * 0.5, bcj * b + b * 0.5)
			var danger: float = float(reg.get("danger", 0.0))
			if danger < 0.25:
				continue
			var p0: Vector2 = center + (Vector2(bci * b, bcj * b) - player_pos) * scale
			var s: float = b * scale
			var rect := Rect2(p0, Vector2(s, s))
			c.draw_rect(rect, Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, clampf(0.04 + danger * 0.10, 0.0, 0.14)))
			c.draw_rect(rect, Color(C_DANGER.r, C_DANGER.g, C_DANGER.b, 0.20), false, 1.0)
			if danger >= 0.55:
				danger_cells.append({"p": p0 + Vector2(8, 18), "d": danger})
	if not danger_cells.is_empty():
		danger_cells.sort_custom(func(x, y): return float(x["d"]) > float(y["d"]))
		for k in mini(2, danger_cells.size()):
			c.draw_string(_font, danger_cells[k]["p"], "danger %.0f" % (float(danger_cells[k]["d"]) * 100.0),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.86, 0.52, 0.40, 0.95))
	# trade routes: faint, thin, and only the ones with both ends on the chart
	for r in routes:
		var from_id: String = String(r.get("from", ""))
		var to_id: String = String(r.get("to", ""))
		var p1 = _port_pos(from_id)
		var p2 = _port_pos(to_id)
		if p1 == null or p2 == null:
			continue
		var s1: Vector2 = center + (p1 - player_pos) * scale
		var s2: Vector2 = center + (p2 - player_pos) * scale
		if not area.has_point(s1) or not area.has_point(s2):
			continue
		var danger_r: float = float(r.get("danger", 0.0))
		var col: Color = C_ROUTE.lerp(C_DANGER, clampf(danger_r, 0.0, 1.0))
		col.a = 0.34
		c.draw_line(s1, s2, col, 1.0)
	# ports, nearest first, labels only where they do not collide
	var shown: Array = []
	for p in ports:
		var sp: Vector2 = center + (p["pos"] - player_pos) * scale
		if not area.has_point(sp):
			continue
		shown.append({"sp": sp, "p": p, "d": player_pos.distance_to(p["pos"])})
	shown.sort_custom(func(x, y): return float(x["d"]) < float(y["d"]))
	var labels: Array = []
	for item in shown:
		var sp: Vector2 = item["sp"]
		var p: Dictionary = item["p"]
		var svc: Array = p.get("services", [])
		var col: Color = C_GOLD
		if svc.has("black_market"):
			col = Color(0.72, 0.36, 0.58)
		elif p.get("type") == "naval":
			col = C_NAVAL
		c.draw_circle(sp, 4.0, col)
		c.draw_circle(sp, 6.5, Color(col.r, col.g, col.b, 0.35))
		var name: String = String(p["name"])
		var tw: float = _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var box := Rect2(sp + Vector2(7.0, -9.0), Vector2(tw + 8.0, 16.0))
		var clash: bool = false
		for other in labels:
			if box.intersects(other):
				clash = true
				break
		if clash or not area.has_point(sp):
			continue
		if labels.size() >= 8:
			continue
		labels.append(box)
		c.draw_string(_font, sp + Vector2(8, 4), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_TEXT)
	# ships: silhouette per hull class, length scaled by the real hull size
	for e in enemies:
		var es: Vector2 = center + (e["pos"] - player_pos) * scale
		if not area.has_point(es):
			continue
		var col2: Color = C_NAVAL if bool(e.get("naval", false)) else Color(0.78, 0.62, 0.34)
		if String(e.get("kind", "")) == "pirate":
			col2 = Color(0.78, 0.34, 0.30)
		var hdg: float = float(e.get("heading", 0.0))
		_draw_hull(c, es, hdg, String(e.get("def_id", "sloop")), col2, scale)
	# player
	_draw_hull(c, center, player_heading, String(Game.player.get("ship_def", "skiff")), C_TEXT.lightened(0.2), scale)
	# active treasure chart
	var amap = Game.player.get("active_map", null)
	if amap is Dictionary and not bool((amap as Dictionary).get("dug", false)):
		var ap: Vector2 = center + (((amap as Dictionary).get("pos", Vector2.ZERO) as Vector2) - player_pos) * scale
		if area.has_point(ap):
			var pr: float = 9.0
			c.draw_arc(ap, pr, 0.0, TAU, 20, Color(0.95, 0.8, 0.3), 2.0)
			c.draw_line(ap + Vector2(-pr - 4, 0), ap + Vector2(pr + 4, 0), Color(0.95, 0.8, 0.3), 1.5)
			c.draw_line(ap + Vector2(0, -pr - 4), ap + Vector2(0, pr + 4), Color(0.95, 0.8, 0.3), 1.5)
			c.draw_string(_font, ap + Vector2(13, 4), "X  %dm" % int(player_pos.distance_to((amap as Dictionary).get("pos", Vector2.ZERO))), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.95, 0.85, 0.5))
	# wreck marker (souls-like corpse)
	var corpse = Game.player.get("corpse", null)
	if corpse is Dictionary:
		var cp: Vector2 = center + ((corpse["pos"] as Vector2) - player_pos) * scale
		if area.has_point(cp):
			c.draw_line(cp + Vector2(-6, -6), cp + Vector2(6, 6), C_NAVAL, 2.5)
			c.draw_line(cp + Vector2(6, -6), cp + Vector2(-6, 6), C_NAVAL, 2.5)
			c.draw_string(_font, cp + Vector2(9, 4), "wreck %dg" % int(corpse.get("gold", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.6, 0.45))
	# player
	var pp: Vector2 = center
	var dirv := Vector2(sin(player_heading), -cos(player_heading))
	var perp := Vector2(-dirv.y, dirv.x)
	c.draw_colored_polygon(PackedVector2Array([pp + dirv * 10.0, pp - dirv * 7.0 + perp * 6.0, pp - dirv * 7.0 - perp * 6.0]), C_SHIP)
	# header and legend
	c.draw_string(_font_bold, Vector2(70, 58), "CHART", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, C_GOLD)
	c.draw_string(_font, Vector2(170, 56), "%s   ·   %0.0f m across" % [String(world.region(player_pos.x, player_pos.y).get("name", "Open Sea")), range_m], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, C_MUTED)
	var ly: float = area.position.y + area.size.y + 22.0
	c.draw_circle(Vector2(80, ly), 4.0, C_GOLD)
	c.draw_string(_font, Vector2(92, ly + 5), "harbour", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_TEXT)
	c.draw_circle(Vector2(190, ly), 4.0, Color(0.72, 0.36, 0.58))
	c.draw_string(_font, Vector2(202, ly + 5), "black market", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_TEXT)
	c.draw_line(Vector2(340, ly), Vector2(360, ly), C_ROUTE, 2.0)
	c.draw_string(_font, Vector2(368, ly + 5), "trade route", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_TEXT)
	c.draw_string(_font, Vector2(480, ly + 5), "red haze = region danger", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_MUTED)
	c.draw_string(_font, Vector2(sz.x - 220, ly + 5), "M / ESC to close", HORIZONTAL_ALIGNMENT_RIGHT, -1, 13, C_MUTED)
	c.draw_rect(area.grow(6), Color(0.85, 0.69, 0.29, 0.10))

func _port_pos(pid: String):
	for p in ports:
		if String(p["id"]) == pid:
			return p["pos"]
	return null

func set_range(m: float) -> void:
	range_m = clampf(m, 1200.0, 12000.0)
	if root != null:
		root.queue_redraw()
