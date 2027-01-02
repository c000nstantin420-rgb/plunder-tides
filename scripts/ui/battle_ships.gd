extends RefCounted
## Side-view ship silhouettes for the Plunder Tides battle screen.
##
## Pure and deterministic: RefCounted, no autoloads, no class_name, no prints,
## no global RNG. The same (class_id, length_px, bow_right, seed) always returns
## the same dictionary.
##
## The classes are the eight 3D silhouettes in scripts/render/ship_mesh.gd
## (skiff .. flagship); their length / beam / mast / freeboard / draft / sheer
## proportions come from that table and from scripts/data/ships.gd, so the 2D
## broadside keeps the proportions of the hull the player just saw on the sea.
##
## Public surface:
##   palette() -> Dictionary                     published colours (11 entries)
##   stroke_spec() -> Dictionary                 hull 2.5 / sail 1.5 / mast 1.0
##   class_ids() -> Array                        ["skiff", ... "flagship"]
##   class_def(id) -> Dictionary                 one row of CLASSES
##   silhouette(class_id, length_px, bow_right, seed) -> Dictionary
##   state() -> Dictionary                       palette + per-class part counts
##   draw(canvas, s) -> void                     painter's-order draw of s
##   sail_share(s) -> float                      sail area / hull+rig bbox area
##
## silhouette() returns everything a CanvasItem needs. Local coordinates:
## +x forward, y down, waterline at y = 0. hull outline, sheer/deck, wale band,
## rudder, stem, bowsprit at the class proportion, deck line, separate gunport
## polygons (frame + interior + lid), masts with full-width braced yards and
## bellied sails, shrouds, ratlines and rail stanchions. `parts` carries the
## same arrays under the painter's-order keys published by state()["draw_order"].
##
## Wiring, one call per ship:
##   var s: Dictionary = BattleShips.silhouette("frigate", 320.0, true, seed)
##   canvas.draw_set_transform(waterline, 0.0, Vector2.ONE)
##   BattleShips.draw(canvas, s)                 # near ship
##   BattleShips.draw(canvas, s, HAZE, 0.21)     # far ship, hazed
## The caller can also walk s["parts"] in s["draw_order"] order to keep its own
## damage / fire / sinking effects between the steps.

const MIN_LENGTH_PX: float = 24.0
const MAX_LENGTH_PX: float = 1600.0
const DEFAULT_LENGTH_PX: float = 200.0
const STATIONS: int = 14
const WALE_FRAC: float = 0.45
const PLANK_MIN: int = 4
const PLANK_MAX: int = 7

## Painter's order. state()["draw_order"] is this array, and the string form is
## frozen so a test can compare it with == instead of counting entries.
const DRAW_ORDER: Array = [
	"shadow", "hull_upper", "hull_mid", "hull_lower", "planking", "wale",
	"gunports", "masts", "sails", "shrouds", "ratlines", "outlines", "details"
]
const DRAW_ORDER_STRING: String = "shadow>hull_upper>hull_mid>hull_lower>planking>wale>gunports>masts>sails>shrouds>ratlines>outlines>details"

## Every fill colour lives inside lightness 0.06..0.94; no pure black or white.
const PALETTE := {
	"hull_upper": Color(0.34, 0.24, 0.16),
	"hull_mid": Color(0.27, 0.19, 0.13),
	"hull_under": Color(0.17, 0.12, 0.09),
	"planking": Color(0.44, 0.33, 0.21),
	"wale": Color(0.50, 0.36, 0.19),
	"gunport": Color(0.09, 0.08, 0.075),
	"sail": Color(0.90, 0.87, 0.78),
	"sail_shadow": Color(0.72, 0.68, 0.59),
	"mast": Color(0.36, 0.26, 0.16),
	"rope": Color(0.62, 0.56, 0.44),
	"outline": Color(0.12, 0.09, 0.07),
	"deck": Color(0.52, 0.40, 0.26),
	"lid": Color(0.33, 0.30, 0.21),
	"stanchion": Color(0.68, 0.545, 0.36),
	"shadow": Color(0.10, 0.09, 0.08)
}

const CLASS_ORDER: Array = [
	"skiff", "fisher", "sloop", "brig", "galleon", "frigate", "line", "flagship"
]

## The eight 3D silhouettes. length_m / beam_m are the representative hulls in
## scripts/data/ships.gd (skiff 7.5 m .. galleon 40 m .. flagship 78 m). ports
## is ship_mesh.port_count(length, 0): one every 2.6 m of the 0.62 L run,
## clamped to 2..9 per side.
const CLASSES := {
	"skiff": {
		"name": "Coastal Skiff", "tier": 0, "length_m": 7.5, "beam_m": 2.6,
		"masts": 1, "sail_kind": "lug", "per_mast": 1, "ports": 2, "jib": 0,
		"freeboard": 0.090, "draft": 0.115, "sheer_bow": 0.048, "sheer_stern": 0.038,
		"tumble": 0.06, "bowsprit": 0.090, "shrouds": 6, "ratlines": 3,
		"stanchions": 0, "castle": 0.0
	},
	"fisher": {
		"name": "Fishing Yawl", "tier": 0, "length_m": 9.0, "beam_m": 3.0,
		"masts": 1, "sail_kind": "lug", "per_mast": 1, "ports": 2, "jib": 0,
		"freeboard": 0.095, "draft": 0.125, "sheer_bow": 0.045, "sheer_stern": 0.036,
		"tumble": 0.06, "bowsprit": 0.090, "shrouds": 6, "ratlines": 3,
		"stanchions": 0, "castle": 0.0
	},
	"sloop": {
		"name": "Coastal Sloop", "tier": 1, "length_m": 16.0, "beam_m": 4.6,
		"masts": 1, "sail_kind": "gaff", "per_mast": 1, "ports": 4, "jib": 1,
		"freeboard": 0.100, "draft": 0.130, "sheer_bow": 0.036, "sheer_stern": 0.028,
		"tumble": 0.08, "bowsprit": 0.092, "shrouds": 7, "ratlines": 3,
		"stanchions": 0, "castle": 0.0
	},
	"brig": {
		"name": "Merchant Brig", "tier": 2, "length_m": 26.0, "beam_m": 7.2,
		"masts": 2, "sail_kind": "square", "per_mast": 2, "ports": 6, "jib": 1,
		"freeboard": 0.105, "draft": 0.140, "sheer_bow": 0.032, "sheer_stern": 0.026,
		"tumble": 0.09, "bowsprit": 0.096, "shrouds": 8, "ratlines": 4,
		"stanchions": 0, "castle": 0.0
	},
	"galleon": {
		"name": "Treasure Galleon", "tier": 3, "length_m": 40.0, "beam_m": 10.5,
		"masts": 3, "sail_kind": "square", "per_mast": 3, "ports": 9, "jib": 1,
		"freeboard": 0.115, "draft": 0.155, "sheer_bow": 0.028, "sheer_stern": 0.030,
		"tumble": 0.10, "bowsprit": 0.100, "shrouds": 9, "ratlines": 4,
		"stanchions": 8, "castle": 0.055
	},
	"frigate": {
		"name": "Fifth-Rate Frigate", "tier": 4, "length_m": 46.0, "beam_m": 12.2,
		"masts": 3, "sail_kind": "square", "per_mast": 3, "ports": 9, "jib": 1,
		"freeboard": 0.110, "draft": 0.145, "sheer_bow": 0.026, "sheer_stern": 0.028,
		"tumble": 0.11, "bowsprit": 0.102, "shrouds": 9, "ratlines": 4,
		"stanchions": 8, "castle": 0.036
	},
	"line": {
		"name": "Ship of the Line", "tier": 5, "length_m": 62.0, "beam_m": 16.4,
		"masts": 3, "sail_kind": "square", "per_mast": 3, "ports": 9, "jib": 1,
		"freeboard": 0.118, "draft": 0.160, "sheer_bow": 0.025, "sheer_stern": 0.030,
		"tumble": 0.12, "bowsprit": 0.104, "shrouds": 10, "ratlines": 5,
		"stanchions": 10, "castle": 0.050
	},
	"flagship": {
		"name": "Dread Sovereign", "tier": 6, "length_m": 78.0, "beam_m": 20.5,
		"masts": 4, "sail_kind": "square", "per_mast": 3, "ports": 9, "jib": 1,
		"freeboard": 0.122, "draft": 0.165, "sheer_bow": 0.024, "sheer_stern": 0.032,
		"tumble": 0.12, "bowsprit": 0.105, "shrouds": 9, "ratlines": 4,
		"stanchions": 12, "castle": 0.060
	}
}


# ---------------------------------------------------------------- public API --

static func palette() -> Dictionary:
	return PALETTE.duplicate(true)


static func stroke_spec() -> Dictionary:
	return {"hull": 2.5, "sail": 1.5, "mast": 1.0}


static func class_ids() -> Array:
	return CLASS_ORDER.duplicate()


static func class_def(class_id: String) -> Dictionary:
	return (CLASSES[canon_class(class_id)] as Dictionary).duplicate(true)


static func canon_class(class_id: String) -> String:
	var n: String = class_id.strip_edges().to_lower()
	if CLASSES.has(n):
		return n
	if n.contains("flagship"):
		return "flagship"
	if n.contains("line"):
		return "line"
	if n.contains("galleon"):
		return "galleon"
	if n.contains("frigate"):
		return "frigate"
	if n.contains("brig") or n.contains("cutter") or n.contains("schooner"):
		return "brig"
	if n.contains("fisher") or n.contains("boat") or n.contains("yawl"):
		return "fisher"
	if n.contains("sloop"):
		return "sloop"
	if n.contains("skiff"):
		return "skiff"
	return "skiff"


## Published numbers. Per-class counts are computed from real silhouettes at
## 200 px, so state() and silhouette() cannot drift apart.
static func state() -> Dictionary:
	var classes: Dictionary = {}
	for cid in CLASS_ORDER:
		var s: Dictionary = silhouette(String(cid), 200.0, true, 7)
		var prof: Dictionary = CLASSES[String(cid)]
		var sail_pts: int = 0
		for sail in (s["sails"] as Array):
			sail_pts += (sail["points"] as PackedVector2Array).size()
		classes[String(cid)] = {
			"length_m": float(prof["length_m"]),
			"beam_m": float(prof["beam_m"]),
			"masts": int(s["mast_count"]),
			"sails": int(s["sail_count"]),
			"gunports": int(s["gunport_count"]),
			"planking_seams": (s["planking"] as Array).size(),
			"shrouds": (s["shrouds"] as Array).size(),
			"ratlines": (s["ratlines"] as Array).size(),
			"stanchions": (s["stanchions"] as Array).size(),
			"hull_points": (s["hull_outline"] as PackedVector2Array).size(),
			"deck_points": (s["deck"] as PackedVector2Array).size(),
			"sheer_points": (s["sheer"] as PackedVector2Array).size(),
			"wale_points": (s["wale"] as PackedVector2Array).size(),
			"yards": (s["yards"] as Array).size(),
			"sail_points": sail_pts,
			"outline_strokes": (s["outlines"] as Array).size(),
			"sail_share": float(s["sail_share"])
		}
	return {
		"palette": palette(),
		"draw_order": DRAW_ORDER.duplicate(),
		"draw_order_string": DRAW_ORDER_STRING,
		"strokes": stroke_spec(),
		"classes": classes,
		"class_order": CLASS_ORDER.duplicate(),
		"length_min_px": MIN_LENGTH_PX,
		"length_max_px": MAX_LENGTH_PX,
		"stations": STATIONS
	}


## The silhouette for one class at `length_px` hull length (AABB length,
## bowsprit included). `bow_right` false mirrors the ship. `seed` only varies
## the belly and seam jitter, never the counts or proportions.
static func silhouette(class_id: String, length_px: float, bow_right: bool, seed: int) -> Dictionary:
	var cls: String = canon_class(class_id)
	var prof: Dictionary = CLASSES[cls]
	var L: float = length_px
	var clamped: bool = false
	if is_nan(L) or L <= 0.0:
		L = DEFAULT_LENGTH_PX
		clamped = true
	elif L < MIN_LENGTH_PX:
		L = MIN_LENGTH_PX
		clamped = true
	elif L > MAX_LENGTH_PX or is_inf(L):
		L = MAX_LENGTH_PX
		clamped = true
	var requested_ok: bool = is_finite(length_px) and length_px > 0.0

	var freeboard: float = L * float(prof["freeboard"])
	var draft: float = L * float(prof["draft"])
	var over: float = L * float(prof["bowsprit"])
	var rt: float = clampf(L * 0.006, 0.5, maxf(0.6, L * 0.02))
	var body_x0: float = -0.5 * L + rt
	var body_x1: float = 0.5 * L - over
	var body_len: float = maxf(body_x1 - body_x0, 1.0)
	var tumble_px: float = L * float(prof["tumble"]) * 0.35
	var beam_px: float = L * (float(prof["beam_m"]) / maxf(float(prof["length_m"]), 0.1))
	# mast_h lives in ship_mesh's table; keep the same numbers here.
	var mast_h: float = 0.86
	match cls:
		"skiff":
			mast_h = 0.92
		"fisher":
			mast_h = 0.95
		"sloop":
			mast_h = 0.98
		"brig":
			mast_h = 0.86
		"galleon":
			mast_h = 0.82
		"frigate":
			mast_h = 0.88
		"line":
			mast_h = 0.84
		"flagship":
			mast_h = 0.80

	# ---- sheer, deck, keel -------------------------------------------------
	var deck := PackedVector2Array()
	var deck_x := PackedFloat32Array()
	var keel := PackedVector2Array()
	var wale := PackedVector2Array()
	var x_body := PackedFloat32Array()
	for i in range(STATIONS + 1):
		var t: float = float(i) / float(STATIONS)
		var xb: float = lerpf(body_x0, body_x1, t)
		var fore: float = pow(clampf((t - 0.5) / 0.5, 0.0, 1.0), 2.0)
		var aft: float = pow(clampf((0.5 - t) / 0.5, 0.0, 1.0), 2.2)
		var inset: float = tumble_px * (pow(fore, 1.5) + pow(aft, 1.5))
		var xd: float = xb - signf(t - 0.5) * inset
		var yd: float = -freeboard - L * (float(prof["sheer_bow"]) * fore + float(prof["sheer_stern"]) * aft)
		var yk: float = draft * (0.10 + 0.90 * pow(sin(PI * t), 0.7))
		x_body.append(xb)
		deck_x.append(xd)
		deck.append(Vector2(xd, yd))
		keel.append(Vector2(xb, yk))
		wale.append(Vector2(xb, yd * WALE_FRAC))

	# ---- closed hull outline ----------------------------------------------
	var hull := PackedVector2Array()
	for p in deck:
		hull.append(p)
	# stem foot at the bow, then the keel back to the stern (no duplicate at the bow)
	hull.append(keel[STATIONS])
	for i in range(STATIONS - 1, -1, -1):
		hull.append(keel[i])
	# transom knee so the stern is not a bare vertical line
	hull.append(Vector2(body_x0 + rt * 0.45, -freeboard * 0.52))

	# ---- gear: rudder, stem, bowsprit -------------------------------------
	var rudder := PackedVector2Array([
		Vector2(-0.5 * L, -0.15 * draft),
		Vector2(-0.5 * L + rt, -0.10 * draft),
		Vector2(-0.5 * L + rt * 0.82, 1.20 * draft),
		Vector2(-0.5 * L, 1.05 * draft)
	])
	var stem_top: Vector2 = deck[STATIONS]
	var stem := PackedVector2Array([
		Vector2(body_x1, keel[STATIONS].y),
		Vector2(body_x1 + 0.004 * L, keel[STATIONS].y - draft * 0.35),
		Vector2(body_x1 - 0.002 * L, stem_top.y + (keel[STATIONS].y - stem_top.y) * 0.45),
		Vector2(body_x1 - 0.010 * L, stem_top.y),
		Vector2(body_x1 - 0.013 * L, stem_top.y + (keel[STATIONS].y - stem_top.y) * 0.42)
	])
	var bowsprit := PackedVector2Array([
		Vector2(body_x1 - 0.004 * L, stem_top.y - 0.012 * L),
		Vector2(0.5 * L, stem_top.y - 0.062 * L)
	])

	# ---- wale band ---------------------------------------------------------
	var wale_band := PackedVector2Array()
	var wh: float = clampf(freeboard * 0.055, 0.6, maxf(0.8, L * 0.012))
	for i in range(STATIONS + 1):
		wale_band.append(Vector2(x_body[i], wale[i].y - wh))
	for i in range(STATIONS, -1, -1):
		wale_band.append(Vector2(x_body[i], wale[i].y + wh))

	# ---- three hull zones --------------------------------------------------
	var hull_upper := PackedVector2Array()
	var hull_mid := PackedVector2Array()
	var hull_lower := PackedVector2Array()
	_zone_polys(deck_x, x_body, deck, keel, hull_upper, hull_mid, hull_lower)

	# ---- planking seams ----------------------------------------------------
	var plank_n: int = PLANK_MIN + (CLASS_ORDER.find(cls) % (PLANK_MAX - PLANK_MIN + 1))
	var planks: Array = []
	for pi in range(plank_n):
		var u: float = float(pi) / float(maxi(plank_n - 1, 1))
		var f: float = 0.36 + 0.54 * pow(u, 0.72)
		var seam := PackedVector2Array()
		for i in range(STATIONS + 1):
			var t: float = float(i) / float(STATIONS)
			var y: float = lerpf(deck[i].y, keel[i].y, f)
			var x: float = lerpf(deck_x[i], x_body[i], f)
			# one-pixel deterministic jitter, so a seed changes the cloth and
			# the seams without ever changing a count.
			var j: float = (_hash01(seed, 31 + pi) - 0.5) * minf(1.2, L * 0.006)
			seam.append(Vector2(x, y + j))
		planks.append(seam)

	# ---- gunports (frame, interior, lid) ----------------------------------
	var gunports: Array = []
	var gunport_points: Array = []
	var gunport_lids: Array = []
	var ports: int = int(prof["ports"])
	var run: float = 0.62 * L
	var port_h: float = clampf(L * 0.022, 2.4, maxf(3.0, L * 0.06))
	var port_w: float = clampf(L * 0.030, 3.0, maxf(3.6, L * 0.075))
	var port_y: float = wale[STATIONS / 2].y + freeboard * 0.10
	for pi in range(ports):
		var u: float = float(pi) / float(maxi(ports - 1, 1))
		var px: float = -0.5 * run + run * u + 0.015 * L
		var frame := _rect_points(px, port_y, port_w + port_h * 0.55, port_h + port_h * 0.55)
		var interior := _rect_points(px, port_y, port_w, port_h)
		var lid_h: float = port_h * 1.5
		var lid_shift: float = port_w * 0.45
		var lid := PackedVector2Array([
			Vector2(px - port_w * 0.5, port_y - port_h * 0.5),
			Vector2(px + port_w * 0.5, port_y - port_h * 0.5),
			Vector2(px + port_w * 0.5 + lid_shift, port_y - port_h * 0.5 - lid_h),
			Vector2(px - port_w * 0.5 + lid_shift, port_y - port_h * 0.5 - lid_h)
		])
		gunports.append({
			"index": pi,
			"center": Vector2(px, port_y),
			"size": Vector2(port_w, port_h),
			"frame": frame,
			"interior": interior,
			"points": interior,
			"lid": lid,
			"lid_area": _poly_area(lid),
			"frame_area": _poly_area(frame),
			"recess": port_h * 0.55
		})
		gunport_points.append(interior)
		gunport_lids.append(lid)

	# ---- masts, yards, sails ----------------------------------------------
	var masts: Array = []
	var yards: Array = []
	var sails: Array = []
	var shrouds: Array = []
	var ratlines: Array = []
	var layout: Array = _mast_layout(L, int(prof["masts"]), mast_h)
	var kind: String = String(prof["sail_kind"])
	var per_mast: int = int(prof["per_mast"])
	var fore_mast_x: float = 0.0
	for mi in range(layout.size()):
		var md: Dictionary = layout[mi]
		var mx: float = float(md["x"])
		var mh: float = float(md["h"])
		var mt: float = clampf((mx - body_x0) / body_len, 0.0, 1.0)
		var base_y: float = _sheer_at(mt, L, freeboard, prof)
		var top_y: float = base_y - mh
		if mi == layout.size() - 1:
			fore_mast_x = mx
		var mast := {
			"index": mi,
			"x": mx,
			"base": Vector2(mx, base_y),
			"top": Vector2(mx, top_y),
			"height": mh,
			"yards": [],
			"sail_indices": []
		}
		if kind == "square":
			var fore: float = 1.0 - 0.10 * absf(float(mi) - float(layout.size() - 1) * 0.5) / float(maxi(layout.size(), 1))
			for k in range(per_mast):
				var y_bot: float = base_y - mh * (0.24 + 0.245 * float(k))
				var y_top: float = y_bot - mh * 0.215
				var w_bot: float = beam_px * 1.12 * fore * (1.0 - 0.10 * float(k))
				var w_top: float = w_bot * 0.94
				var belly: float = w_bot * 0.09 + mh * 0.030
				belly *= 0.97 + 0.06 * _hash01(seed, 90 + mi * 7 + k)
				var sail: Dictionary = _square_sail(mx, y_top, y_bot, w_top, w_bot, belly, seed, mi * 13 + k)
				sail["mast"] = mi
				sail["tier"] = k
				sails.append(sail)
				mast["sail_indices"].append(sails.size() - 1)
				var yard: Dictionary = {
					"a": Vector2(mx - w_top * 0.5, y_top),
					"b": Vector2(mx + w_top * 0.5, y_top),
					"width": w_top,
					"mast": mi,
					"tier": k,
					"y": y_top
				}
				yards.append(yard)
				mast["yards"].append(yard)
		else:
			var h: float = mh
			var sail2: Dictionary = _fore_aft_sail(kind, mx, base_y, h, beam_px, L, seed, mi)
			sail2["mast"] = mi
			sail2["tier"] = 0
			sails.append(sail2)
			mast["sail_indices"].append(sails.size() - 1)
			var ya: Vector2 = sail2.get("yard_a", Vector2(mx - float(sail2["width"]) * 0.5, float(sail2["yard_y"])))
			var yb: Vector2 = sail2.get("yard_b", Vector2(mx + float(sail2["width"]) * 0.5, float(sail2["yard_y"])))
			var yard2: Dictionary = {
				"a": ya,
				"b": yb,
				"width": absf(yb.x - ya.x),
				"mast": mi,
				"tier": 0,
				"y": minf(ya.y, yb.y)
			}
			yards.append(yard2)
			mast["yards"].append(yard2)
		# shrouds: a fan from the masthead aft to the rail
		var sh_n: int = int(prof["shrouds"])
		var rl_n: int = int(prof["ratlines"])
		var masthead: Vector2 = Vector2(mx + L * 0.012, base_y - mh * 0.72)
		var shroud_pts: Array = []
		for si in range(sh_n):
			var u: float = float(si) / float(maxi(sh_n - 1, 1))
			var rx: float = mx - (0.020 + 0.032 * u) * L
			var rt_t: float = clampf((rx - body_x0) / body_len, 0.0, 1.0)
			var ry: float = _sheer_at(rt_t, L, freeboard, prof) + 0.008 * L
			var line := PackedVector2Array([masthead, Vector2(rx, ry)])
			shroud_pts.append(line)
			shrouds.append(line)
		mast["shroud_indices"] = range(shrouds.size() - sh_n, shrouds.size())
		# ratlines: horizontal rungs across the fan
		for ri in range(rl_n):
			var f: float = 0.20 + 0.62 * float(ri) / float(maxi(rl_n, 1))
			var y: float = lerpf(masthead.y, base_y, f)
			var span_l: Vector2 = _lerp_on_fan(shroud_pts, 0.0, y)
			var span_r: Vector2 = _lerp_on_fan(shroud_pts, 1.0, y)
			var rl := PackedVector2Array([span_l, span_r])
			ratlines.append(rl)
		mast["ratline_indices"] = range(ratlines.size() - rl_n, ratlines.size())
		masts.append(mast)

	# ---- jib ---------------------------------------------------------------
	if int(prof["jib"]) > 0 and sails.size() > 0:
		var fore_top: float = base_y_for_mast(masts[masts.size() - 1]) - float(masts[masts.size() - 1]["height"]) * 0.62
		var tack: Vector2 = bowsprit[1]
		var head := Vector2(fore_mast_x, fore_top)
		var clew := Vector2(fore_mast_x + 0.10 * L, _sheer_at(clampf((fore_mast_x + 0.10 * L - body_x0) / body_len, 0.0, 1.0), L, freeboard, prof))
		var jib: Dictionary = _triangle_sail(tack, head, clew, seed, 77)
		jib["mast"] = masts.size() - 1
		jib["tier"] = 9
		jib["kind"] = "jib"
		sails.append(jib)
		(masts[masts.size() - 1]["sail_indices"] as Array).append(sails.size() - 1)
		var jib_y: float = minf(tack.y, head.y)
		var jib_w: float = maxf(4.0, absf(head.x - tack.x))
		var jib_cx: float = (head.x + tack.x) * 0.5
		yards.append({
			"a": Vector2(jib_cx - jib_w * 0.5, jib_y),
			"b": Vector2(jib_cx + jib_w * 0.5, jib_y),
			"width": jib_w,
			"mast": masts.size() - 1, "tier": 9, "y": jib_y
		})

	# ---- rail stanchions on the quarterdeck classes -----------------------
	var stanchions: Array = []
	var rail := PackedVector2Array()
	if int(prof["stanchions"]) > 0:
		var sn: int = clampi(int(round(float(prof["stanchions"]) * 0.4)), 3, 6)
		var x0: float = -0.44 * L
		var x1: float = -0.16 * L
		for si in range(sn):
			var u: float = float(si) / float(maxi(sn - 1, 1))
			var sx: float = lerpf(x0, x1, u)
			var t: float = clampf((sx - body_x0) / body_len, 0.0, 1.0)
			var sy: float = _sheer_at(t, L, freeboard, prof)
			var post_h: float = L * 0.026
			var post_w: float = maxf(1.0, L * 0.006)
			stanchions.append({
				"base": Vector2(sx, sy),
				"top": Vector2(sx, sy - post_h),
				"points": _rect_points(sx, sy - post_h * 0.5, post_w, post_h)
			})
			rail.append(Vector2(sx, sy - post_h))
	# Rail from stern to the aftmost stanchion, so the quarterdeck reads as a deck.
	if stanchions.size() > 0:
		var t_stern: float = clampf((-0.44 * L - body_x0) / body_len, 0.0, 1.0)
		rail.insert(0, Vector2(-0.44 * L, _sheer_at(t_stern, L, freeboard, prof) - L * 0.026))

	# ---- shadow ------------------------------------------------------------
	var shadow := _ellipse(Vector2(0.0, 0.035 * L), 0.56 * L, 0.055 * L, 24)

	# ---- outlines ----------------------------------------------------------
	var outlines: Array = []
	outlines.append({
		"name": "hull", "points": hull, "width": 2.5, "closed": true,
		"color": PALETTE["outline"]
	})
	for sail in sails:
		outlines.append({
			"name": "sail", "points": sail["points"], "width": 1.5, "closed": true,
			"color": PALETTE["outline"]
		})
	for mast in masts:
		outlines.append({
			"name": "mast",
			"points": PackedVector2Array([mast["base"], mast["top"]]),
			"width": 1.0, "closed": false, "color": PALETTE["outline"]
		})

	# ---- details -----------------------------------------------------------
	var details := {
		"deck_line": deck,
		"rudder": rudder,
		"stem": stem,
		"bowsprit": bowsprit,
		"stanchions": stanchions,
		"rail": rail,
		"wale_line": wale,
		"gunport_lids": _lid_list(gunports)
	}

	# ---- areas and bbox ----------------------------------------------------
	var sail_area: float = 0.0
	for sail in sails:
		sail_area += float(sail["area"])
	var hull_area: float = _poly_area(hull_upper) + _poly_area(hull_mid) + _poly_area(hull_lower)
	var bb: Rect2 = _bbox_of([
		hull, rudder, stem, bowsprit
	], masts, sails, shrouds, stanchions)
	var area: float = maxf(bb.size.x * bb.size.y, 0.001)
	var share: float = sail_area / area

	var parts := {
		"order": DRAW_ORDER.duplicate(),
		"shadow": shadow,
		"hull_upper": hull_upper,
		"hull_mid": hull_mid,
		"hull_lower": hull_lower,
		"planking": planks,
		"wale": wale_band,
		"gunports": gunports,
		"masts": masts,
		"sails": sails,
		"shrouds": shrouds,
		"ratlines": ratlines,
		"outlines": outlines,
		"details": details
	}

	var out := {
		"ok": true,
		"class_id": cls,
		"class_name": String(prof["name"]),
		"requested_length_px": length_px if requested_ok else 0.0,
		"requested_valid": requested_ok,
		"length_px": L,
		"clamped": clamped,
		"bow_right": bow_right,
		"seed": seed,
		"freeboard_px": freeboard,
		"draft_px": draft,
		"beam_px": beam_px,
		"tumblehome_px": tumble_px,
		"bowsprit_px": over,
		"mast_count": masts.size(),
		"sail_count": sails.size(),
		"gunport_count": gunports.size(),
		"hull_outline": hull,
		"hull_polygon": hull,
		"hull": hull,
		"deck": deck,
		"sheer": deck.duplicate(),
		"keel": keel,
		"wale": wale,
		"wale_band": wale_band,
		"rudder": rudder,
		"stem": stem,
		"bowsprit": bowsprit,
		"hull_upper": hull_upper,
		"hull_mid": hull_mid,
		"hull_lower": hull_lower,
		"planking": planks,
		"gunports": gunports,
		"gunport_points": gunport_points,
		"gunport_lids": gunport_lids,
		"masts": masts,
		"yards": yards,
		"sails": sails,
		"shrouds": shrouds,
		"ratlines": ratlines,
		"stanchions": stanchions,
		"shadow": shadow,
		"outlines": outlines,
		"details": details,
		"parts": parts,
		"draw_order": DRAW_ORDER.duplicate(),
		"draw_order_string": DRAW_ORDER_STRING,
		"bbox": bb,
		"hull_area": hull_area,
		"sail_area": sail_area,
		"sail_share": share,
		"strokes": stroke_spec()
	}
	if not bow_right:
		out = _mirror(out)
	return out


static func sail_share(s: Dictionary) -> float:
	return float(s.get("sail_share", 0.0))


# ------------------------------------------------------------------- drawing --

## Painter's order, exactly state()["draw_order"]. The caller normally only needs
## `canvas.draw.connect(...)` -> battle_ships.draw(canvas, silhouette).
## `haze_color` / `haze_mix` let the far ship sit back in the weather exactly like
## the battle screen's own `_col()` mix; the default leaves every colour alone.
static func draw(canvas: CanvasItem, s: Dictionary,
		haze_color: Color = Color(0.0, 0.0, 0.0, 0.0), haze_mix: float = 0.0) -> void:
	if canvas == null or s.is_empty() or not bool(s.get("ok", false)):
		return
	var p: Dictionary = s.get("parts", {})
	# 1 shadow
	canvas.draw_colored_polygon(p.get("shadow", PackedVector2Array()), _hc(Color(PALETTE["shadow"], 0.34), haze_color, haze_mix))
	# 2-4 hull fill, three lightness zones
	canvas.draw_colored_polygon(p.get("hull_upper", PackedVector2Array()), _hc(PALETTE["hull_upper"], haze_color, haze_mix))
	canvas.draw_colored_polygon(p.get("hull_mid", PackedVector2Array()), _hc(PALETTE["hull_mid"], haze_color, haze_mix))
	canvas.draw_colored_polygon(p.get("hull_lower", PackedVector2Array()), _hc(PALETTE["hull_under"], haze_color, haze_mix))
	# 5 planking seams
	for seam in (p.get("planking", []) as Array):
		canvas.draw_polyline(seam, _hc(Color(PALETTE["planking"], 0.62), haze_color, haze_mix), 1.0, true)
	# 6 wale band + its shadow line
	canvas.draw_colored_polygon(p.get("wale", PackedVector2Array()), _hc(PALETTE["wale"], haze_color, haze_mix))
	var wl: PackedVector2Array = s.get("wale", PackedVector2Array())
	if wl.size() >= 2:
		canvas.draw_polyline(_shift_y(wl, 0.6), _hc(Color(PALETTE["outline"], 0.55), haze_color, haze_mix), 1.0, true)
	# 7 gunports: recessed frame, dark interior, open lid
	for gp in (p.get("gunports", []) as Array):
		canvas.draw_colored_polygon(gp.get("frame", PackedVector2Array()), _hc(Color(PALETTE["lid"], 0.92), haze_color, haze_mix))
		canvas.draw_colored_polygon(gp.get("interior", PackedVector2Array()), _hc(PALETTE["gunport"], haze_color, haze_mix))
		canvas.draw_colored_polygon(gp.get("lid", PackedVector2Array()), _hc(PALETTE["lid"], haze_color, haze_mix))
		var lid: PackedVector2Array = gp.get("lid", PackedVector2Array())
		if lid.size() >= 2:
			canvas.draw_polyline(_closed(lid), _hc(Color(PALETTE["outline"], 0.75), haze_color, haze_mix), 1.0, true)
	# 8 masts and yards
	for mast in (p.get("masts", []) as Array):
		var a: Vector2 = mast["base"]
		var b: Vector2 = mast["top"]
		canvas.draw_line(a, b, _hc(PALETTE["mast"], haze_color, haze_mix), 2.0, true)
		canvas.draw_line(a + Vector2(0.8, 0.0), b + Vector2(0.8, 0.0),
			_hc(Color(PALETTE["mast"], 0.45), haze_color, haze_mix), 1.0, true)
		canvas.draw_circle(b, maxf(1.2, float(s["length_px"]) * 0.007), _hc(PALETTE["mast"], haze_color, haze_mix))
		for yard in (mast.get("yards", []) as Array):
			canvas.draw_line(yard["a"], yard["b"], _hc(PALETTE["mast"], haze_color, haze_mix), 1.6, true)
	# 9 sails: cloth, belly highlight, shadow lobe, reef band
	for sail in (p.get("sails", []) as Array):
		canvas.draw_colored_polygon(sail["points"], _hc(PALETTE["sail"], haze_color, haze_mix))
		var hi = sail.get("highlight", PackedVector2Array())
		if hi is PackedVector2Array and (hi as PackedVector2Array).size() >= 3:
			canvas.draw_colored_polygon(hi, _hc(Color(PALETTE["sail"], 0.55), haze_color, haze_mix).lightened(0.08))
		var lobe = sail.get("lobe", PackedVector2Array())
		if lobe is PackedVector2Array and (lobe as PackedVector2Array).size() >= 3:
			canvas.draw_colored_polygon(lobe, _hc(Color(PALETTE["sail_shadow"], 0.30), haze_color, haze_mix))
		var reef = sail.get("reef", PackedVector2Array())
		if reef is PackedVector2Array and (reef as PackedVector2Array).size() >= 2:
			canvas.draw_polyline(reef, _hc(Color(PALETTE["sail_shadow"], 0.85), haze_color, haze_mix), 1.4, true)
	# 10-11 shrouds and ratlines
	for line in (p.get("shrouds", []) as Array):
		canvas.draw_line(line[0], line[1], _hc(Color(PALETTE["rope"], 0.55), haze_color, haze_mix), 1.0, true)
	for rl in (p.get("ratlines", []) as Array):
		canvas.draw_line(rl[0], rl[1], _hc(Color(PALETTE["rope"], 0.42), haze_color, haze_mix), 1.0, true)
	# 12 outlines
	for o in (p.get("outlines", []) as Array):
		var pts: PackedVector2Array = o["points"]
		var line: PackedVector2Array = _closed(pts) if bool(o.get("closed", false)) else pts
		if line.size() >= 2:
			canvas.draw_polyline(line, _hc(o["color"], haze_color, haze_mix), float(o["width"]), true)
	# 13 details: rudder, stem, bowsprit, deck line, quarterdeck rail
	var det: Dictionary = p.get("details", {})
	canvas.draw_colored_polygon(det.get("rudder", PackedVector2Array()), _hc(PALETTE["hull_under"], haze_color, haze_mix))
	canvas.draw_colored_polygon(det.get("stem", PackedVector2Array()), _hc(PALETTE["wale"], haze_color, haze_mix))
	var bs: PackedVector2Array = det.get("bowsprit", PackedVector2Array())
	if bs.size() >= 2:
		canvas.draw_line(bs[0], bs[1], _hc(PALETTE["mast"], haze_color, haze_mix), maxf(1.5, float(s["length_px"]) * 0.010), true)
	var dl: PackedVector2Array = det.get("deck_line", PackedVector2Array())
	if dl.size() >= 2:
		canvas.draw_polyline(dl, _hc(Color(PALETTE["deck"], 0.75), haze_color, haze_mix), 1.2, true)
	for post in (det.get("stanchions", []) as Array):
		canvas.draw_colored_polygon(post["points"], _hc(PALETTE["stanchion"], haze_color, haze_mix))
	var rail: PackedVector2Array = det.get("rail", PackedVector2Array())
	if rail.size() >= 2:
		canvas.draw_polyline(rail, _hc(PALETTE["stanchion"], haze_color, haze_mix), maxf(1.2, float(s["length_px"]) * 0.005), true)


# ------------------------------------------------------------------- helpers --

static func _sheer_at(t: float, L: float, freeboard: float, prof: Dictionary) -> float:
	var fore: float = pow(clampf((t - 0.5) / 0.5, 0.0, 1.0), 2.0)
	var aft: float = pow(clampf((0.5 - t) / 0.5, 0.0, 1.0), 2.2)
	return -freeboard - L * (float(prof["sheer_bow"]) * fore + float(prof["sheer_stern"]) * aft)


static func _mast_layout(L: float, n: int, mast_h: float) -> Array:
	var xs: Array = []
	var hs: Array = []
	match n:
		1:
			xs = [0.02]
			hs = [1.0]
		2:
			xs = [-0.14, 0.20]
			hs = [0.94, 1.0]
		3:
			xs = [-0.26, 0.00, 0.26]
			hs = [0.94, 1.0, 0.80]
		4:
			xs = [-0.30, -0.06, 0.18, 0.36]
			hs = [0.92, 1.0, 0.88, 0.70]
		_:
			for i in range(n):
				var f: float = float(i) / float(maxi(n - 1, 1))
				xs.append(lerpf(-0.30, 0.36, f))
				hs.append(1.0 - 0.24 * absf(f - 0.5))
	var out: Array = []
	for i in range(n):
		out.append({"x": float(xs[i]) * L, "h": float(hs[i]) * mast_h * L})
	return out


static func _zone_polys(deck_x: PackedFloat32Array, x_body: PackedFloat32Array,
		deck: PackedVector2Array, keel: PackedVector2Array,
		upper: PackedVector2Array, mid: PackedVector2Array, lower: PackedVector2Array) -> void:
	var cuts: Array = [0.0, 0.34, 0.72, 1.0]
	var out: Array = [upper, mid, lower]
	for z in range(3):
		var f0: float = float(cuts[z])
		var f1: float = float(cuts[z + 1])
		var poly: PackedVector2Array = out[z]
		for i in range(STATIONS + 1):
			poly.append(_zone_point(deck_x[i], x_body[i], deck[i].y, keel[i].y, f0))
		for i in range(STATIONS, -1, -1):
			poly.append(_zone_point(deck_x[i], x_body[i], deck[i].y, keel[i].y, f1))
		out[z] = poly


static func _zone_point(xd: float, xb: float, yd: float, yk: float, f: float) -> Vector2:
	var ff: float = pow(clampf(f, 0.0, 1.0), 0.8)
	return Vector2(lerpf(xd, xb, ff), lerpf(yd, yk, f))


static func _square_sail(cx: float, y_top: float, y_bot: float, w_top: float,
		w_bot: float, belly: float, seed: int, salt: int) -> Dictionary:
	var pts := PackedVector2Array()
	var h: float = maxf(y_bot - y_top, 0.5)
	# head, following the yard
	for i in range(9):
		var u: float = float(i) / 8.0
		pts.append(Vector2(cx + lerpf(-w_top * 0.5, w_top * 0.5, u), y_top))
	# lee leech
	for i in range(1, 5):
		var u: float = float(i) / 4.0
		pts.append(Vector2(cx + lerpf(w_top * 0.5, w_bot * 0.5, u) + sin(PI * u) * belly * 0.08,
			lerpf(y_top, y_bot, u)))
	# foot, with the belly sagging down
	for i in range(1, 9):
		var u: float = float(i) / 8.0
		pts.append(Vector2(cx + lerpf(w_bot * 0.5, -w_bot * 0.5, u),
			y_bot + sin(PI * u) * belly))
	# weather leech back up
	for i in range(1, 5):
		var u: float = float(i) / 4.0
		pts.append(Vector2(cx + lerpf(-w_bot * 0.5, -w_top * 0.5, u) - sin(PI * u) * belly * 0.08,
			lerpf(y_bot, y_top, u)))
	var area: float = _poly_area(pts)
	var hi := _ellipse(Vector2(cx, y_top + h * 0.58), w_bot * 0.32, h * 0.26, 16)
	var lobe := _ellipse(Vector2(cx + w_bot * 0.18, y_top + h * 0.62), w_bot * 0.26, h * 0.30, 14)
	var reef := PackedVector2Array()
	for i in range(9):
		var u: float = float(i) / 8.0
		var x: float = cx + lerpf(-w_top * 0.46, w_top * 0.46, u)
		reef.append(Vector2(x, y_top + h * 0.22 + sin(PI * u) * belly * 0.10))
	return {
		"kind": "square", "points": pts, "outline": pts, "area": area,
		"width": w_top, "width_bottom": w_bot, "height": h,
		"top": Vector2(cx, y_top), "bottom": Vector2(cx, y_bot),
		"belly": belly, "highlight": hi, "lobe": lobe, "reef": reef,
		"yard_y": y_top, "mast": -1, "tier": 0
	}


static func _fore_aft_sail(kind: String, mx: float, base_y: float, h: float,
		beam: float, L: float, seed: int, mi: int) -> Dictionary:
	var foot_y: float = base_y - 0.10 * h
	var pts := PackedVector2Array()
	var area: float = 0.0
	var width: float = 0.0
	var yard_y: float = foot_y
	var yard_a := Vector2.ZERO
	var yard_b := Vector2.ZERO
	if kind == "gaff":
		var tack := Vector2(mx + 0.28 * L, foot_y)
		var clew := Vector2(mx - 0.34 * L, foot_y)
		var peak := Vector2(mx - 0.34 * L, base_y - 0.54 * h)
		var throat := Vector2(mx + 0.02 * L, base_y - 0.72 * h)
		pts = _quad_curved(tack, clew, peak, throat, 8, h * 0.035)
		width = 0.62 * L
		yard_y = base_y - 0.63 * h
		yard_a = throat
		yard_b = peak
	else:
		# lug: a dipping fore-and-aft sail, tuned so a 200 px skiff stays in the
		# 10..18 % sail-share band the side screen needs.
		var aft := Vector2(mx - 0.28 * L, foot_y)
		var fwd := Vector2(mx + 0.32 * L, foot_y)
		var apex := Vector2(mx - 0.03 * L, base_y - 0.67 * h)
		pts = _tri_curved(apex, fwd, aft, 9, h * 0.05)
		width = 0.60 * L
		yard_y = base_y - 0.58 * h
		yard_a = aft
		yard_b = apex
	area = _poly_area(pts)
	var mid_y: float = (pts[0].y + foot_y) * 0.5
	var hi := _ellipse(Vector2(mx, mid_y), width * 0.26, h * 0.20, 16)
	var lobe := _ellipse(Vector2(mx - width * 0.10, mid_y + h * 0.10), width * 0.22, h * 0.24, 14)
	var reef := PackedVector2Array([
		Vector2(mx - width * 0.34, yard_y + 0.18 * h),
		Vector2(mx, yard_y + 0.20 * h + h * 0.02),
		Vector2(mx + width * 0.34, yard_y + 0.18 * h)
	])
	return {
		"kind": kind, "points": pts, "outline": pts, "area": area,
		"width": width, "width_bottom": width, "height": h * 0.55,
		"top": Vector2(mx, yard_y), "bottom": Vector2(mx, foot_y),
		"belly": h * 0.05, "highlight": hi, "lobe": lobe, "reef": reef,
		"yard_y": yard_y, "yard_a": yard_a, "yard_b": yard_b,
		"mast": -1, "tier": 0
	}


static func _triangle_sail(a: Vector2, b: Vector2, c: Vector2, seed: int, salt: int) -> Dictionary:
	var pts := _tri_curved(a, b, c, 8, absf(b.x - a.x) * 0.04)
	return {
		"kind": "jib", "points": pts, "outline": pts, "area": _poly_area(pts),
		"width": absf(b.x - a.x), "width_bottom": absf(c.x - a.x),
		"height": absf(c.y - a.y), "top": a, "bottom": c,
		"belly": absf(b.x - a.x) * 0.04,
		"highlight": _ellipse((a + b + c) / 3.0, absf(b.x - a.x) * 0.20, absf(c.y - a.y) * 0.18, 14),
		"lobe": PackedVector2Array(), "reef": PackedVector2Array(),
		"yard_y": minf(a.y, b.y), "mast": -1, "tier": 9
	}


static func _tri_curved(apex: Vector2, fwd: Vector2, aft: Vector2, n: int, bow: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(apex)
	# leech apex -> fwd, bowed outward
	for i in range(1, n):
		var u: float = float(i) / float(n)
		var p: Vector2 = apex.lerp(fwd, u)
		p.y += sin(PI * u) * bow
		pts.append(p)
	pts.append(fwd)
	# foot fwd -> aft, bowed down
	for i in range(1, n):
		var u: float = float(i) / float(n)
		var p: Vector2 = fwd.lerp(aft, u)
		p.y += sin(PI * u) * bow * 0.7
		pts.append(p)
	pts.append(aft)
	# luff aft -> apex, bowed aft
	for i in range(1, n):
		var u: float = float(i) / float(n)
		var p: Vector2 = aft.lerp(apex, u)
		p.x -= sin(PI * u) * bow * 0.6
		pts.append(p)
	return pts


static func _quad_curved(tack: Vector2, clew: Vector2, peak: Vector2, throat: Vector2,
		n: int, bow: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(tack)
	for i in range(1, n):
		var u: float = float(i) / float(n)
		var p: Vector2 = tack.lerp(clew, u)
		p.y += sin(PI * u) * bow
		pts.append(p)
	pts.append(clew)
	for i in range(1, n):
		var u2: float = float(i) / float(n)
		var p2: Vector2 = clew.lerp(peak, u2)
		p2.x -= sin(PI * u2) * bow * 0.4
		pts.append(p2)
	pts.append(peak)
	for i in range(1, n):
		var u3: float = float(i) / float(n)
		pts.append(peak.lerp(throat, u3))
	pts.append(throat)
	for i in range(1, n):
		var u4: float = float(i) / float(n)
		var p4: Vector2 = throat.lerp(tack, u4)
		p4.y += sin(PI * u4) * bow * 0.35
		pts.append(p4)
	return pts


static func base_y_for_mast(mast: Dictionary) -> float:
	return (mast["base"] as Vector2).y


static func _lerp_on_fan(lines: Array, u: float, y: float) -> Vector2:
	var idx: int = clampi(int(round(u * float(lines.size() - 1))), 0, lines.size() - 1)
	var line: PackedVector2Array = lines[idx]
	var a: Vector2 = line[0]
	var b: Vector2 = line[1]
	if absf(b.y - a.y) < 0.0001:
		return Vector2(b.x, y)
	var f: float = clampf((y - a.y) / (b.y - a.y), 0.0, 1.0)
	return a.lerp(b, f)


static func _rect_points(cx: float, cy: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(cx - w * 0.5, cy - h * 0.5),
		Vector2(cx + w * 0.5, cy - h * 0.5),
		Vector2(cx + w * 0.5, cy + h * 0.5),
		Vector2(cx - w * 0.5, cy + h * 0.5)
	])


static func _ellipse(c: Vector2, rx: float, ry: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(n):
		var a: float = TAU * float(i) / float(n)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


static func _poly_area(pts: PackedVector2Array) -> float:
	if pts.size() < 3:
		return 0.0
	var sum: float = 0.0
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		sum += a.x * b.y - b.x * a.y
	return absf(sum) * 0.5


static func _bbox_of(shapes: Array, masts: Array, sails: Array,
		shrouds: Array, stanchions: Array) -> Rect2:
	var x0: float = 1e20
	var y0: float = 1e20
	var x1: float = -1e20
	var y1: float = -1e20
	for shape in shapes:
		for p in (shape as PackedVector2Array):
			x0 = minf(x0, p.x)
			y0 = minf(y0, p.y)
			x1 = maxf(x1, p.x)
			y1 = maxf(y1, p.y)
	for mast in masts:
		for key in ["base", "top"]:
			var p2: Vector2 = mast[key]
			x0 = minf(x0, p2.x)
			y0 = minf(y0, p2.y)
			x1 = maxf(x1, p2.x)
			y1 = maxf(y1, p2.y)
	for sail in sails:
		for p3 in (sail["points"] as PackedVector2Array):
			x0 = minf(x0, p3.x)
			y0 = minf(y0, p3.y)
			x1 = maxf(x1, p3.x)
			y1 = maxf(y1, p3.y)
	for line in shrouds:
		for p4 in (line as PackedVector2Array):
			x0 = minf(x0, p4.x)
			y0 = minf(y0, p4.y)
			x1 = maxf(x1, p4.x)
			y1 = maxf(y1, p4.y)
	for post in stanchions:
		for p5 in (post["points"] as PackedVector2Array):
			x0 = minf(x0, p5.x)
			y0 = minf(y0, p5.y)
			x1 = maxf(x1, p5.x)
			y1 = maxf(y1, p5.y)
	if x1 <= x0 or y1 <= y0:
		return Rect2()
	return Rect2(x0, y0, x1 - x0, y1 - y0)


static func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	if pts.size() < 2:
		return pts
	var out: PackedVector2Array = pts.duplicate()
	out.append(pts[0])
	return out


static func _shift_y(pts: PackedVector2Array, dy: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(Vector2(p.x, p.y + dy))
	return out


## Haze mix that preserves the source alpha: the battle screen's far ship is
## mixed 18..24 % toward the horizon colour, ours 0 %.
static func _hc(c: Color, haze: Color, mix: float) -> Color:
	if mix <= 0.0:
		return c
	var out: Color = c.lerp(haze, clampf(mix, 0.0, 1.0))
	out.a = c.a
	return out


static func _lid_list(gunports: Array) -> Array:
	var out: Array = []
	for gp in gunports:
		out.append((gp as Dictionary)["lid"])
	return out


## Mirror every point array in the result: bow now points to -x. The counts and
## scalar numbers stay identical; only geometry flips.
static func _mirror(src: Dictionary) -> Dictionary:
	var out: Dictionary = src.duplicate(true)
	for key in src:
		var v = src[key]
		if v is PackedVector2Array:
			var pts := PackedVector2Array()
			for p in (v as PackedVector2Array):
				pts.append(Vector2(-p.x, p.y))
			out[key] = pts
		elif v is Rect2:
			var r: Rect2 = v
			out[key] = Rect2(-r.position.x - r.size.x, r.position.y, r.size.x, r.size.y)
		elif v is Vector2:
			out[key] = Vector2(-(v as Vector2).x, (v as Vector2).y)
		elif v is Array:
			out[key] = _mirror_array(v as Array)
		elif v is Dictionary:
			out[key] = _mirror_dict(v as Dictionary)
	return out


static func _mirror_array(src: Array) -> Array:
	var out: Array = []
	for v in src:
		if v is PackedVector2Array:
			var pts := PackedVector2Array()
			for p in (v as PackedVector2Array):
				pts.append(Vector2(-p.x, p.y))
			out.append(pts)
		elif v is Array:
			out.append(_mirror_array(v as Array))
		elif v is Dictionary:
			out.append(_mirror_dict(v as Dictionary))
		elif v is Vector2:
			out.append(Vector2(-(v as Vector2).x, (v as Vector2).y))
		else:
			out.append(v)
	return out


static func _mirror_dict(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in src:
		var v = src[key]
		if v is PackedVector2Array:
			var pts := PackedVector2Array()
			for p in (v as PackedVector2Array):
				pts.append(Vector2(-p.x, p.y))
			out[key] = pts
		elif v is Array:
			out[key] = _mirror_array(v as Array)
		elif v is Dictionary:
			out[key] = _mirror_dict(v as Dictionary)
		elif v is Vector2:
			out[key] = Vector2(-(v as Vector2).x, (v as Vector2).y)
		else:
			out[key] = v
	return out


static func _hash01(seed: int, salt: int) -> float:
	var v: float = sin(float(seed) * 12.9898 + float(salt) * 78.233) * 43758.5453
	return v - floor(v)
