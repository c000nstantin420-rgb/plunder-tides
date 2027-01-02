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
## polygons (frame + 3 px reveal + bore + 1 px shadow row + 1 px lid line +
## open lid), masts with full-width braced yards, bellied sails, shrouds,
## ratlines and rail stanchions. `parts` carries the same arrays under the
## painter's-order keys published by state()["draw_order"] plus "rigging".
##
## Art pass (wave 14):
##   Sails   every sail is one wind-filled surface S(u, v) sampled in SAIL_ROWS
##           (5) rows: a belly that pushes the cloth toward the bow max at mid
##           height and zero on the yard, a foot sag, and a diagonal twist that
##           drops the leech corner below the luff. Each sail carries SAIL_BANDS
##           (3) shading bands cut along u — sun (sail x 1.12), mid, lee
##           (sail x 0.75) — ranked by x so the sun side follows the light, plus
##           a reef band, cloth seams, a 1.5 px outline and 1 px bolt-ropes on
##           the foot and both leeches. No sail is a single flat fill.
##   Rigging shrouds 1 px with their upper ends SHROUD_TOP_SPREAD (2) px apart
##           down the mast, full-width ratlines, a short rung across every
##           RATLINE_GAP_EVERY-th (3rd) shroud gap, a stay from the bowsprit to
##           every masthead (plus mast to mast), one lifted brace per yard and
##           two lifts per square yard. "rigging_total" counts every rope.
##   Ports   each port alternates 1 px in height with its neighbour, is jittered
##           along the run by the seed, and is a recessed quad GUNPORT_DEPTH_PX
##           (3) deep with a 1 px lid line on the upper edge and a 1 px interior
##           shadow row under the lintel.
##   Hull    three lightness zones, a 2 px shadow edge on the waterline and a
##           1 px light rim along the rail.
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

## Sail cloth: the belly curve is sampled in SAIL_ROWS rows, the cloth is split
## into SAIL_BANDS shading bands (sun / mid / lee), the sun band is
## SAIL_SUN_MUL times and the lee band SAIL_LEE_MUL times the mid lightness.
const SAIL_ROWS: int = 5
const SAIL_COLS: int = 5
const SAIL_BANDS: int = 3
const SAIL_SUN_MUL: float = 1.12
const SAIL_LEE_MUL: float = 0.75
const SAIL_BAND_OVERLAP: float = 0.02
const REEF_V0: float = 0.78
const REEF_V1: float = 0.90
const REEF_COLS: int = 4
const BOLT_ROPE_PX: float = 1.0
const SAIL_SEAM_ALPHA: float = 0.55

## Gunports: the reveal is GUNPORT_DEPTH_PX deep, the lid line is 1 px on the
## upper edge, the interior carries a 1 px shadow row under the lintel.
const GUNPORT_DEPTH_PX: float = 3.0
const GUNPORT_LID_PX: float = 1.0
const GUNPORT_SHADOW_PX: float = 1.0
const GUNPORT_H_ALT_PX: float = 1.0
const GUNPORT_JITTER_FRAC: float = 0.045

## Hull volume: a 2 px dark shadow edge on the waterline and a 1 px light rim
## along the rail.
const WATERLINE_SHADOW_PX: float = 2.0
const RAIL_RIM_PX: float = 1.0

## Rigging: shroud upper ends sit SHROUD_TOP_SPREAD px apart down the mast, a
## ratline run is drawn across every RATLINE_GAP_EVERY-th shroud gap.
const SHROUD_TOP_SPREAD: float = 2.0
const RATLINE_GAP_EVERY: int = 3
const RIGGING_MIN_PX: float = 8.0

## Painter's order. state()["draw_order"] is this array, and the string form is
## frozen so a test can compare it with == instead of counting entries.
const DRAW_ORDER: Array = [
	"shadow", "hull_upper", "hull_mid", "hull_lower", "planking", "wale",
	"gunports", "masts", "sails", "shrouds", "ratlines", "outlines", "details"
]
const DRAW_ORDER_STRING: String = "shadow>hull_upper>hull_mid>hull_lower>planking>wale>gunports>masts>sails>shrouds>ratlines>outlines>details"

## Every fill colour lives inside lightness 0.06..0.94; no pure black or white.
## sail_sun / sail_lee are sail x 1.12 and sail x 0.75 (see _shade_sail()).
const PALETTE := {
	"hull_upper": Color(0.34, 0.24, 0.16),
	"hull_mid": Color(0.27, 0.19, 0.13),
	"hull_under": Color(0.17, 0.12, 0.09),
	"planking": Color(0.44, 0.33, 0.21),
	"wale": Color(0.50, 0.36, 0.19),
	"gunport": Color(0.09, 0.08, 0.075),
	"sail": Color(0.86, 0.83, 0.74),
	"sail_sun": Color(0.963, 0.930, 0.829),
	"sail_lee": Color(0.645, 0.623, 0.555),
	"sail_reef": Color(0.70, 0.66, 0.56),
	"sail_shadow": Color(0.72, 0.68, 0.59),
	"boltrope": Color(0.58, 0.52, 0.40),
	"mast": Color(0.36, 0.26, 0.16),
	"rope": Color(0.62, 0.56, 0.44),
	"rope_dark": Color(0.30, 0.24, 0.16),
	"outline": Color(0.12, 0.09, 0.07),
	"deck": Color(0.52, 0.40, 0.26),
	"lid": Color(0.33, 0.30, 0.21),
	"lid_line": Color(0.44, 0.39, 0.27),
	"recess": Color(0.20, 0.17, 0.13),
	"inner_shadow": Color(0.07, 0.06, 0.055),
	"stanchion": Color(0.68, 0.545, 0.36),
	"rail_rim": Color(0.80, 0.69, 0.47),
	"waterline_shadow": Color(0.10, 0.08, 0.06),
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
			"sail_bands": int(s["sail_bands"]),
			"sail_rows": int(s["sail_rows"]),
			"rigging": int(s["rigging_count"]),
			"rigging_long": int(s["rigging_long"]),
			"rigging_total": int(s["rigging_total"]),
			"rigging_long_total": int(s["rigging_long_total"]),
			"gunport_depth_px": float(s["gunport_depth_px"]),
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
		"stations": STATIONS,
		"sail_rows": SAIL_ROWS,
		"sail_bands": SAIL_BANDS,
		"sail_sun_mul": SAIL_SUN_MUL,
		"sail_lee_mul": SAIL_LEE_MUL,
		"gunport_depth_px": GUNPORT_DEPTH_PX,
		"waterline_shadow_px": WATERLINE_SHADOW_PX,
		"rail_rim_px": RAIL_RIM_PX,
		"shroud_top_spread_px": SHROUD_TOP_SPREAD,
		"rigging_min_px": RIGGING_MIN_PX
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
	## Each port: a lid-coloured frame, an opening, a 3 px reveal quad (the left
	## wall and the sill, in shadow / catch light), a 1 px interior shadow row
	## under the lintel, a 1 px lid line on the upper edge and the open lid
	## flap. Neighbouring ports alternate 1 px in height and are jittered along
	## the run by the seed, so no two read as a rubber stamp.
	var gunports: Array = []
	var gunport_points: Array = []
	var gunport_lids: Array = []
	var ports: int = int(prof["ports"])
	var run: float = 0.62 * L
	var port_h: float = clampf(L * 0.030, 3.2, maxf(4.0, L * 0.07))
	var port_w: float = clampf(L * 0.040, 3.6, maxf(4.0, L * 0.090))
	var port_y: float = wale[STATIONS / 2].y + freeboard * 0.10
	var port_step: float = run / float(maxi(ports - 1, 1))
	var depth: float = GUNPORT_DEPTH_PX
	for pi in range(ports):
		var u: float = float(pi) / float(maxi(ports - 1, 1))
		var px: float = -0.5 * run + run * u + 0.015 * L
		var jit: float = (_hash01(seed, 400 + pi) - 0.5) * 2.0 * GUNPORT_JITTER_FRAC * port_step
		px = clampf(px + jit, -0.33 * L, 0.33 * L)
		var h_i: float = port_h + (GUNPORT_H_ALT_PX if (pi % 2) == 1 else 0.0)
		var w_i: float = port_w * (0.94 + 0.12 * _hash01(seed, 500 + pi))
		var frame := _rect_points(px, port_y, w_i + h_i * 0.34, h_i + h_i * 0.34)
		var interior := _rect_points(px, port_y, w_i, h_i)
		var x0: float = px - w_i * 0.5
		var x1: float = px + w_i * 0.5
		var y0: float = port_y - h_i * 0.5
		var y1: float = port_y + h_i * 0.5
		var d: float = minf(depth, minf(w_i * 0.45, h_i * 0.50))
		var bx0: float = x0 + d
		var by1: float = y1 - d
		# the bore: inside the reveal, inset from the left wall and the sill
		var bore := PackedVector2Array([
			Vector2(bx0, y0), Vector2(x1, y0), Vector2(x1, by1), Vector2(bx0, by1)
		])
		# the reveal: an L of the left wall and the bottom sill
		var recess := PackedVector2Array([
			Vector2(x0, y0), Vector2(x0, y1), Vector2(x1, y1), Vector2(x1, by1),
			Vector2(bx0, by1), Vector2(bx0, y0)
		])
		# 1 px shadow row under the lintel, inside the bore
		var shadow_row := PackedVector2Array([
			Vector2(bx0, y0), Vector2(x1, y0), Vector2(x1, y0 + GUNPORT_SHADOW_PX),
			Vector2(bx0, y0 + GUNPORT_SHADOW_PX)
		])
		var lid_line := PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0)])
		var lid_h: float = h_i * 1.5
		var lid_shift: float = port_w * 0.45
		var lid := PackedVector2Array([
			Vector2(x0, y0),
			Vector2(x1, y0),
			Vector2(x1 + lid_shift, y0 - lid_h),
			Vector2(x0 + lid_shift, y0 - lid_h)
		])
		gunports.append({
			"index": pi,
			"center": Vector2(px, port_y),
			"size": Vector2(w_i, h_i),
			"frame": frame,
			"interior": bore,
			"points": bore,
			"opening": interior,
			"recess": recess,
			"recess_depth": depth,
			"recess_area": _poly_area(recess),
			"shadow_row": shadow_row,
			"lid_line": lid_line,
			"lid": lid,
			"lid_area": _poly_area(lid),
			"frame_area": _poly_area(frame),
			"recess_depth_px": d
		})
		gunport_points.append(bore)
		gunport_lids.append(lid)

	# ---- masts, yards, sails ----------------------------------------------
	var masts: Array = []
	var yards: Array = []
	var sails: Array = []
	var shrouds: Array = []
	var ratlines: Array = []
	var rigging: Array = []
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
				# lifts: one line from each yard arm up to the masthead
				var head_pt: Vector2 = Vector2(mx, top_y) + Vector2(0.0, 0.05 * mh)
				rigging.append(_rig_seg("lift", yard["a"], head_pt, mi, k, 0.72, true))
				rigging.append(_rig_seg("lift", yard["b"], head_pt, mi, k, 0.72, true))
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
		# shrouds: a fan from the masthead aft to the rail. Their upper ends sit
		# SHROUD_TOP_SPREAD px apart down the mast so each line reads as its own
		# rope instead of one dark wedge.
		var sh_n: int = int(prof["shrouds"])
		var rl_n: int = int(prof["ratlines"])
		var masthead: Vector2 = Vector2(mx + L * 0.012, base_y - mh * 0.72)
		var shroud_pts: Array = []
		for si in range(sh_n):
			var u: float = float(si) / float(maxi(sh_n - 1, 1))
			var rx: float = mx - (0.022 + 0.130 * u) * L
			var rt_t: float = clampf((rx - body_x0) / body_len, 0.0, 1.0)
			var ry: float = _sheer_at(rt_t, L, freeboard, prof) + 0.008 * L
			var sh_top: Vector2 = masthead + Vector2(0.0, float(si) * SHROUD_TOP_SPREAD)
			var line := PackedVector2Array([sh_top, Vector2(rx, ry)])
			shroud_pts.append(line)
			shrouds.append(line)
		mast["shroud_indices"] = range(shrouds.size() - sh_n, shrouds.size())
		mast["foot_spread_px"] = SHROUD_TOP_SPREAD
		# ratlines: horizontal rungs across the fan, plus a rung across every
		# RATLINE_GAP_EVERY-th (3rd) run of the ladder between them
		for ri in range(rl_n):
			var f: float = 0.34 + 0.50 * float(ri) / float(maxi(rl_n - 1, 1))
			var y: float = lerpf(masthead.y, base_y, f)
			var span_l: Vector2 = _lerp_on_fan(shroud_pts, 0.0, y)
			var span_r: Vector2 = _lerp_on_fan(shroud_pts, 1.0, y)
			var rl := PackedVector2Array([span_l, span_r])
			ratlines.append(rl)
			# a rung across every 3rd run of the ladder: two more rungs between
			# this run and the next one, each spanning the whole fan
			if ri + 1 < rl_n:
				var f_next: float = 0.34 + 0.50 * float(ri + 1) / float(maxi(rl_n - 1, 1))
				for sub in range(1, RATLINE_GAP_EVERY):
					var fy: float = lerpf(f, f_next, float(sub) / float(RATLINE_GAP_EVERY))
					var y_sub: float = lerpf(masthead.y, base_y, fy)
					var pa: Vector2 = _lerp_on_fan(shroud_pts, 0.0, y_sub)
					var pb: Vector2 = _lerp_on_fan(shroud_pts, 1.0, y_sub)
					rigging.append(_rig_seg("ratline_run", pa, pb, mi, ri, 0.45))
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

	# ---- stays and braces --------------------------------------------------
	## A stay from the bowsprit head to every mast (plus mast to mast) and one
	## lifted brace per yard down to the rail: the standing rigging a ship
	## cannot be drawn without.
	var stay_foot: Vector2 = bowsprit[1] + Vector2(-0.004 * L, 0.010 * L)
	for mi3 in range(masts.size()):
		var m3: Dictionary = masts[mi3]
		var head3: Vector2 = (m3["top"] as Vector2) + Vector2(0.0, 0.06 * float(m3["height"]))
		rigging.append(_rig_seg("stay", stay_foot, head3, mi3, 0, 0.66))
		if mi3 > 0:
			var prev3: Dictionary = masts[mi3 - 1]
			var phead: Vector2 = (prev3["top"] as Vector2) + Vector2(0.0, 0.06 * float(prev3["height"]))
			rigging.append(_rig_seg("stay_mast", phead, head3, mi3, 1, 0.60))
	for yi in range(yards.size()):
		var yd: Dictionary = yards[yi]
		var ya2: Vector2 = yd["a"]
		var yb2: Vector2 = yd["b"]
		var aft_end: Vector2 = ya2 if ya2.x <= yb2.x else yb2
		var brace_x: float = aft_end.x - 0.085 * L
		var brace_t: float = clampf((brace_x - body_x0) / body_len, 0.0, 1.0)
		var brace_y: float = _sheer_at(brace_t, L, freeboard, prof) + 0.030 * L
		rigging.append(_rig_seg("brace", aft_end, Vector2(brace_x, brace_y),
			int(yd.get("mast", 0)), int(yd.get("tier", 0)), 0.62))

	# Keep the cloth inside the hull length so the rig bbox stays exactly L: a
	# belly on the fore course of a four-master would otherwise push 2-3 px
	# past the bowsprit.
	for sl_i in range(sails.size()):
		_clamp_sail_x(sails[sl_i], -0.497 * L, 0.497 * L)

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

	# ---- hull volume: waterline shadow edge and rail rim -------------------
	## 2 px of shadow along the waterline and a 1 px light rim along the rail,
	## so the hull has a lit top edge and a wet dark foot instead of one fill.
	var wl_half: float = WATERLINE_SHADOW_PX * 0.5
	var waterline_shadow := PackedVector2Array()
	for i in range(STATIONS + 1):
		waterline_shadow.append(Vector2(x_body[i], -wl_half))
	for i in range(STATIONS, -1, -1):
		waterline_shadow.append(Vector2(x_body[i], wl_half))
	var rail_rim := PackedVector2Array()
	for i in range(STATIONS + 1):
		rail_rim.append(deck[i])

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
		"gunport_lids": _lid_list(gunports),
		"waterline_shadow": waterline_shadow,
		"rail_rim": rail_rim,
		"waterline_shadow_px": WATERLINE_SHADOW_PX,
		"rail_rim_px": RAIL_RIM_PX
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

	# ---- rigging census ----------------------------------------------------
	## Every rope the painter strokes: the shroud fan, the ratlines and the
	## stays / braces / lifts / runs, all counted as separate 1 px lines.
	var rig_long: int = 0
	for seg in rigging:
		if float((seg as Dictionary)["length"]) >= RIGGING_MIN_PX:
			rig_long += 1
	var rig_total: int = rigging.size() + shrouds.size() + ratlines.size()
	var rig_long_total: int = rig_long
	for line in shrouds:
		var lp: PackedVector2Array = line
		if lp.size() >= 2 and lp[0].distance_to(lp[1]) >= RIGGING_MIN_PX:
			rig_long_total += 1
	for rline in ratlines:
		var rp: PackedVector2Array = rline
		if rp.size() >= 2 and rp[0].distance_to(rp[1]) >= RIGGING_MIN_PX:
			rig_long_total += 1
	var sail_bands: int = 0
	for sail2 in sails:
		sail_bands += ((sail2 as Dictionary).get("bands", []) as Array).size()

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
		"rigging": rigging,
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
		"rigging": rigging,
		"rigging_count": rigging.size(),
		"rigging_long": rig_long,
		"rigging_total": rig_total,
		"rigging_long_total": rig_long_total,
		"rigging_min_px": RIGGING_MIN_PX,
		"sail_bands": sail_bands,
		"sail_rows": SAIL_ROWS,
		"gunport_depth_px": GUNPORT_DEPTH_PX,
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
		haze_color: Color = Color(0.0, 0.0, 0.0, 0.0), haze_mix: float = 0.0,
		alpha: float = 1.0) -> void:
	if canvas == null or s.is_empty() or not bool(s.get("ok", false)):
		return
	var fade: float = clampf(alpha, 0.0, 1.0)
	if fade <= 0.0:
		return
	var p: Dictionary = s.get("parts", {})
	# 1 shadow
	canvas.draw_colored_polygon(p.get("shadow", PackedVector2Array()), _hc(Color(PALETTE["shadow"], 0.34), haze_color, haze_mix, fade))
	# 2-4 hull fill, three lightness zones
	canvas.draw_colored_polygon(p.get("hull_upper", PackedVector2Array()), _hc(PALETTE["hull_upper"], haze_color, haze_mix, fade))
	canvas.draw_colored_polygon(p.get("hull_mid", PackedVector2Array()), _hc(PALETTE["hull_mid"], haze_color, haze_mix, fade))
	canvas.draw_colored_polygon(p.get("hull_lower", PackedVector2Array()), _hc(PALETTE["hull_under"], haze_color, haze_mix, fade))
	# 5 planking seams
	for seam in (p.get("planking", []) as Array):
		canvas.draw_polyline(seam, _hc(Color(PALETTE["planking"], 0.62), haze_color, haze_mix, fade), 1.0, true)
	# 6 wale band + its shadow line
	canvas.draw_colored_polygon(p.get("wale", PackedVector2Array()), _hc(PALETTE["wale"], haze_color, haze_mix, fade))
	var wl: PackedVector2Array = s.get("wale", PackedVector2Array())
	if wl.size() >= 2:
		canvas.draw_polyline(_shift_y(wl, 0.6), _hc(Color(PALETTE["outline"], 0.55), haze_color, haze_mix, fade), 1.0, true)
	# 7 gunports: frame, 3 px reveal, dark bore, 1 px shadow row under the
	# lintel, 1 px lid line on the upper edge, open lid
	for gp in (p.get("gunports", []) as Array):
		canvas.draw_colored_polygon(gp.get("frame", PackedVector2Array()), _hc(Color(PALETTE["lid"], 0.92), haze_color, haze_mix, fade))
		canvas.draw_colored_polygon(gp.get("recess", PackedVector2Array()), _hc(PALETTE["recess"], haze_color, haze_mix, fade))
		canvas.draw_colored_polygon(gp.get("interior", PackedVector2Array()), _hc(PALETTE["gunport"], haze_color, haze_mix, fade))
		canvas.draw_colored_polygon(gp.get("shadow_row", PackedVector2Array()), _hc(PALETTE["inner_shadow"], haze_color, haze_mix, fade))
		canvas.draw_colored_polygon(gp.get("lid", PackedVector2Array()), _hc(PALETTE["lid"], haze_color, haze_mix, fade))
		var lid_line: PackedVector2Array = gp.get("lid_line", PackedVector2Array())
		if lid_line.size() >= 2:
			canvas.draw_line(lid_line[0], lid_line[1], _hc(PALETTE["lid_line"], haze_color, haze_mix, fade),
				GUNPORT_LID_PX, true)
		var lid: PackedVector2Array = gp.get("lid", PackedVector2Array())
		if lid.size() >= 2:
			canvas.draw_polyline(_closed(lid), _hc(Color(PALETTE["outline"], 0.75), haze_color, haze_mix, fade), 1.0, true)
	# 8 masts and yards
	for mast in (p.get("masts", []) as Array):
		var a: Vector2 = mast["base"]
		var b: Vector2 = mast["top"]
		canvas.draw_line(a, b, _hc(PALETTE["mast"], haze_color, haze_mix, fade), 2.0, true)
		canvas.draw_line(a + Vector2(0.8, 0.0), b + Vector2(0.8, 0.0),
			_hc(Color(PALETTE["mast"], 0.45), haze_color, haze_mix, fade), 1.0, true)
		canvas.draw_circle(b, maxf(1.2, float(s["length_px"]) * 0.007), _hc(PALETTE["mast"], haze_color, haze_mix, fade))
		for yard in (mast.get("yards", []) as Array):
			canvas.draw_line(yard["a"], yard["b"], _hc(PALETTE["mast"], haze_color, haze_mix, fade), 1.6, true)
	# 9 sails: mid cloth, the sun and lee bands over it, seams, reef band, the
	# 1 px bolt-ropes. No sail is a single flat fill.
	var sail_mid: Color = _hc(PALETTE["sail"], haze_color, haze_mix, fade)
	var sail_sun: Color = _hc(PALETTE["sail_sun"], haze_color, haze_mix, fade)
	var sail_lee: Color = _hc(PALETTE["sail_lee"], haze_color, haze_mix, fade)
	var sail_reef: Color = _hc(Color(PALETTE["sail_reef"], 0.62), haze_color, haze_mix, fade)
	var sail_seam: Color = _hc(Color(PALETTE["sail_lee"], SAIL_SEAM_ALPHA), haze_color, haze_mix, fade)
	var bolt_col: Color = _hc(PALETTE["boltrope"], haze_color, haze_mix, fade)
	for sail in (p.get("sails", []) as Array):
		var sl: Dictionary = sail
		canvas.draw_colored_polygon(sl["points"], sail_mid)
		var bands: Array = sl.get("bands", [])
		if bands.size() >= 3:
			var sun_i: int = -1
			var lee_i: int = -1
			var lo: float = 1e20
			var hi2: float = -1e20
			for bi in range(bands.size()):
				var bpts: PackedVector2Array = (bands[bi] as Dictionary)["points"]
				var sx: float = 0.0
				for q in bpts:
					sx += q.x
				var mean_x: float = sx / float(maxi(bpts.size(), 1))
				if mean_x > hi2:
					hi2 = mean_x
					sun_i = bi
				if mean_x < lo:
					lo = mean_x
					lee_i = bi
			if sun_i >= 0:
				canvas.draw_colored_polygon((bands[sun_i] as Dictionary)["points"], sail_sun)
			if lee_i >= 0 and lee_i != sun_i:
				canvas.draw_colored_polygon((bands[lee_i] as Dictionary)["points"], sail_lee)
		for sm in (sl.get("seams", []) as Array):
			canvas.draw_polyline(sm, sail_seam, 1.0, true)
		var reef2 = sl.get("reef", PackedVector2Array())
		if reef2 is PackedVector2Array and (reef2 as PackedVector2Array).size() >= 3:
			canvas.draw_colored_polygon(reef2, sail_reef)
			canvas.draw_polyline(_closed(reef2), _hc(Color(PALETTE["sail_lee"], 0.85), haze_color, haze_mix, fade), 1.0, true)
		for br in (sl.get("bolt_ropes", []) as Array):
			canvas.draw_polyline(br, bolt_col, float(sl.get("bolt_rope_px", BOLT_ROPE_PX)), true)
	# 10-11 shrouds, ratlines and the rest of the standing rigging
	for line in (p.get("shrouds", []) as Array):
		canvas.draw_line(line[0], line[1], _hc(Color(PALETTE["rope"], 0.72), haze_color, haze_mix, fade), 1.0, true)
	for rl in (p.get("ratlines", []) as Array):
		canvas.draw_line(rl[0], rl[1], _hc(Color(PALETTE["rope"], 0.55), haze_color, haze_mix, fade), 1.0, true)
	for seg in (p.get("rigging", []) as Array):
		var sd: Dictionary = seg
		var rkey: String = "rope_dark" if bool(sd.get("dark", false)) else "rope"
		var sc: Color = _hc(Color(PALETTE[rkey], float(sd.get("alpha", 0.45))), haze_color, haze_mix, fade)
		canvas.draw_line(sd["a"], sd["b"], sc, float(sd.get("width", 1.0)), true)
	# 12 outlines
	for o in (p.get("outlines", []) as Array):
		var pts: PackedVector2Array = o["points"]
		var line: PackedVector2Array = _closed(pts) if bool(o.get("closed", false)) else pts
		if line.size() >= 2:
			canvas.draw_polyline(line, _hc(o["color"], haze_color, haze_mix, fade), float(o["width"]), true)
	# 13 details: rudder, stem, bowsprit, deck line, quarterdeck rail
	var det: Dictionary = p.get("details", {})
	canvas.draw_colored_polygon(det.get("rudder", PackedVector2Array()), _hc(PALETTE["hull_under"], haze_color, haze_mix, fade))
	canvas.draw_colored_polygon(det.get("stem", PackedVector2Array()), _hc(PALETTE["wale"], haze_color, haze_mix, fade))
	var bs: PackedVector2Array = det.get("bowsprit", PackedVector2Array())
	if bs.size() >= 2:
		canvas.draw_line(bs[0], bs[1], _hc(PALETTE["mast"], haze_color, haze_mix, fade), maxf(1.5, float(s["length_px"]) * 0.010), true)
	var dl: PackedVector2Array = det.get("deck_line", PackedVector2Array())
	if dl.size() >= 2:
		canvas.draw_polyline(dl, _hc(Color(PALETTE["deck"], 0.75), haze_color, haze_mix, fade), 1.2, true)
	for post in (det.get("stanchions", []) as Array):
		canvas.draw_colored_polygon(post["points"], _hc(PALETTE["stanchion"], haze_color, haze_mix, fade))
	var rail: PackedVector2Array = det.get("rail", PackedVector2Array())
	if rail.size() >= 2:
		canvas.draw_polyline(rail, _hc(PALETTE["stanchion"], haze_color, haze_mix, fade), maxf(1.2, float(s["length_px"]) * 0.005), true)
	# hull volume: 2 px of shadow at the waterline, 1 px of light on the rail
	var wls: PackedVector2Array = det.get("waterline_shadow", PackedVector2Array())
	if wls.size() >= 3:
		canvas.draw_colored_polygon(wls, _hc(PALETTE["waterline_shadow"], haze_color, haze_mix, fade))
	var rim: PackedVector2Array = det.get("rail_rim", PackedVector2Array())
	if rim.size() >= 2:
		canvas.draw_polyline(rim, _hc(PALETTE["rail_rim"], haze_color, haze_mix, fade),
			float(det.get("rail_rim_px", RAIL_RIM_PX)), true)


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


## One point of the sail surface. (u, v): u across the cloth (0 = aft / leech,
## 1 = fwd / luff), v down it (0 = on the yard, 1 = the foot). Wind fills the
## cloth: the middle pushes `belly` px toward the bow (zero on the yard, so the
## head stays on the spar), the foot sags by `sag` at mid width, and the
## diagonal `twist` drops the leech corner below the luff so a square sail
## never reads as a postage stamp.
static func _sail_pt(h0: Vector2, h1: Vector2, f0: Vector2, f1: Vector2,
		u: float, v: float, belly: float, twist: float, sag: float) -> Vector2:
	var top: Vector2 = h0.lerp(h1, u)
	var bot: Vector2 = f0.lerp(f1, u)
	var p: Vector2 = top.lerp(bot, v)
	var bow: float = pow(sin(PI * clampf(v, 0.0, 1.0)), 1.2)
	var su: float = sin(PI * clampf(u, 0.0, 1.0))
	p.x += belly * bow * (0.70 + 0.30 * su)
	p.y += sag * su * (0.20 + 0.80 * v)
	p.y += twist * (1.0 - u) * v
	return p


## Boundary of the sub-sail u0..u1: head, lee edge down, foot back, luff edge
## up. SAIL_ROWS samples down (the belly curve), SAIL_COLS across.
static func _sail_slab(h0: Vector2, h1: Vector2, f0: Vector2, f1: Vector2,
		u0: float, u1: float, belly: float, twist: float, sag: float) -> PackedVector2Array:
	var vs: Array = []
	for r in range(SAIL_ROWS):
		vs.append(float(r) / float(maxi(SAIL_ROWS - 1, 1)))
	var us: Array = []
	for c in range(SAIL_COLS + 1):
		us.append(float(c) / float(maxi(SAIL_COLS, 1)))
	var pts := PackedVector2Array()
	for c2 in range(SAIL_COLS + 1):
		pts.append(_sail_pt(h0, h1, f0, f1, lerpf(u0, u1, float(us[c2])), 0.0, belly, twist, sag))
	for r2 in range(1, SAIL_ROWS):
		pts.append(_sail_pt(h0, h1, f0, f1, u1, float(vs[r2]), belly, twist, sag))
	for c3 in range(SAIL_COLS - 1, -1, -1):
		pts.append(_sail_pt(h0, h1, f0, f1, lerpf(u0, u1, float(us[c3])), 1.0, belly, twist, sag))
	for r3 in range(SAIL_ROWS - 2, 0, -1):
		pts.append(_sail_pt(h0, h1, f0, f1, u0, float(vs[r3]), belly, twist, sag))
	return pts


## The whole sail as one dictionary: the outer polygon, SAIL_BANDS shading
## bands cut along u (each its own slab, so the shading follows the bulge), the
## reef band, the bolt-ropes, the cloth seams and the polygon's own area.
static func _sail_geo(h0: Vector2, h1: Vector2, f0: Vector2, f1: Vector2,
		belly: float, twist: float, sag: float) -> Dictionary:
	var vs: Array = []
	for r in range(SAIL_ROWS):
		vs.append(float(r) / float(maxi(SAIL_ROWS - 1, 1)))
	var pts: PackedVector2Array = _sail_slab(h0, h1, f0, f1, 0.0, 1.0, belly, twist, sag)
	var bands: Array = []
	for k in range(SAIL_BANDS):
		var u0: float = float(k) / float(SAIL_BANDS)
		var u1: float = float(k + 1) / float(SAIL_BANDS)
		var ua: float = maxf(0.0, u0 - (SAIL_BAND_OVERLAP if k > 0 else 0.0))
		var ub: float = minf(1.0, u1 + (SAIL_BAND_OVERLAP if k < SAIL_BANDS - 1 else 0.0))
		var bp: PackedVector2Array = _sail_slab(h0, h1, f0, f1, ua, ub, belly, twist, sag)
		var sx: float = 0.0
		for q in bp:
			sx += q.x
		bands.append({
			"index": k, "u0": u0, "u1": u1, "points": bp,
			"mean_x": sx / float(maxi(bp.size(), 1)), "key": "mid",
			"area": _poly_area(bp)
		})
	# rank the bands by x: the right-hand one faces the sun, the left is lee
	var order: Array = []
	for k2 in range(SAIL_BANDS):
		order.append(k2)
	for i in range(SAIL_BANDS):
		for j in range(i + 1, SAIL_BANDS):
			var ai: float = float((bands[int(order[i])] as Dictionary)["mean_x"])
			var bj: float = float((bands[int(order[j])] as Dictionary)["mean_x"])
			if bj < ai:
				var tmp = order[i]
				order[i] = order[j]
				order[j] = tmp
	(bands[int(order[0])] as Dictionary)["key"] = "lee"
	(bands[int(order[1])] as Dictionary)["key"] = "mid"
	(bands[int(order[3 - 1])] as Dictionary)["key"] = "sun"
	# reef band: a strip just above the foot, following the same bulge
	var reef := PackedVector2Array()
	for c4 in range(REEF_COLS + 1):
		reef.append(_sail_pt(h0, h1, f0, f1, float(c4) / float(REEF_COLS), REEF_V0, belly, twist, sag))
	for c5 in range(REEF_COLS, -1, -1):
		reef.append(_sail_pt(h0, h1, f0, f1, float(c5) / float(REEF_COLS), REEF_V1, belly, twist, sag))
	# 1 px bolt-ropes: the foot and both leeches
	var foot := PackedVector2Array()
	for c6 in range(SAIL_COLS + 1):
		foot.append(_sail_pt(h0, h1, f0, f1, float(c6) / float(SAIL_COLS), 1.0, belly, twist, sag))
	var lee_edge := PackedVector2Array()
	var luff := PackedVector2Array()
	for r4 in range(SAIL_ROWS):
		lee_edge.append(_sail_pt(h0, h1, f0, f1, 0.0, float(vs[r4]), belly, twist, sag))
		luff.append(_sail_pt(h0, h1, f0, f1, 1.0, float(vs[r4]), belly, twist, sag))
	# cloth seams down the sail, following the belly
	var seams: Array = []
	for sc in range(1, SAIL_BANDS):
		var su: float = float(sc) / float(SAIL_BANDS)
		var seam := PackedVector2Array()
		for r5 in range(SAIL_ROWS):
			seam.append(_sail_pt(h0, h1, f0, f1, su, float(vs[r5]), belly, twist, sag))
		seams.append(seam)
	return {
		"points": pts, "area": _poly_area(pts), "bands": bands,
		"band_count": bands.size(), "rows": SAIL_ROWS,
		"reef": reef, "reef_area": _poly_area(reef),
		"bolt_ropes": [foot, lee_edge, luff],
		"bolt_rope_px": BOLT_ROPE_PX,
		"seams": seams,
		"belly": belly, "twist": twist, "sag": sag
	}


static func _square_sail(cx: float, y_top: float, y_bot: float, w_top: float,
		w_bot: float, belly: float, seed: int, salt: int) -> Dictionary:
	var h: float = maxf(y_bot - y_top, 0.5)
	# the leech hangs TWIST below the luff; the foot sags; the cloth bellies
	var tw: float = h * 0.16
	var sag: float = h * 0.09
	var bl: float = belly * (0.94 + 0.12 * _hash01(seed, salt))
	var h0 := Vector2(cx - w_top * 0.5, y_top)
	var h1 := Vector2(cx + w_top * 0.5, y_top)
	var f0 := Vector2(cx - w_bot * 0.5, y_bot)
	var f1 := Vector2(cx + w_bot * 0.5, y_bot)
	var geo: Dictionary = _sail_geo(h0, h1, f0, f1, bl, tw, sag)
	geo["kind"] = "square"
	geo["outline"] = geo["points"]
	geo["width"] = w_top
	geo["width_bottom"] = w_bot
	geo["height"] = h
	geo["top"] = Vector2(cx, y_top)
	geo["bottom"] = Vector2(cx, y_bot + sag + tw * 0.5)
	geo["yard_y"] = y_top
	geo["mast"] = -1
	geo["tier"] = 0
	return geo


static func _fore_aft_sail(kind: String, mx: float, base_y: float, h: float,
		beam: float, L: float, seed: int, mi: int) -> Dictionary:
	var foot_y: float = base_y - 0.10 * h
	var h0 := Vector2.ZERO
	var h1 := Vector2.ZERO
	var f0 := Vector2.ZERO
	var f1 := Vector2.ZERO
	var yard_y: float = foot_y
	var yard_a := Vector2.ZERO
	var yard_b := Vector2.ZERO
	var bl: float = h * 0.055
	var tw: float = h * 0.045
	var sag: float = h * 0.050
	if kind == "gaff":
		f1 = Vector2(mx + 0.28 * L, foot_y)                 # tack, fwd
		f0 = Vector2(mx - 0.34 * L, foot_y)                 # clew, aft
		h1 = Vector2(mx + 0.02 * L, base_y - 0.72 * h)      # throat
		h0 = Vector2(mx - 0.34 * L, base_y - 0.54 * h)      # peak
		yard_y = base_y - 0.63 * h
		yard_a = h0
		yard_b = h1
	else:
		# lug: a dipping fore-and-aft yard, tuned so a 200 px skiff stays in the
		# 10..18 % sail-share band the side screen needs.
		f1 = Vector2(mx + 0.28 * L, foot_y)
		f0 = Vector2(mx - 0.24 * L, foot_y)
		h1 = Vector2(mx + 0.04 * L, base_y - 0.69 * h)
		h0 = Vector2(mx - 0.10 * L, base_y - 0.58 * h)
		yard_y = base_y - 0.60 * h
		yard_a = h0
		yard_b = h1
	var geo: Dictionary = _sail_geo(h0, h1, f0, f1, bl, tw, sag)
	geo["kind"] = kind
	geo["outline"] = geo["points"]
	geo["width"] = absf(h1.x - h0.x)
	geo["width_bottom"] = absf(f1.x - f0.x)
	geo["height"] = absf(foot_y - yard_y)
	geo["top"] = Vector2(mx, yard_y)
	geo["bottom"] = Vector2(mx, foot_y)
	geo["yard_y"] = yard_y
	geo["yard_a"] = yard_a
	geo["yard_b"] = yard_b
	geo["mast"] = -1
	geo["tier"] = 0
	return geo


static func _triangle_sail(a: Vector2, b: Vector2, c: Vector2, seed: int, salt: int) -> Dictionary:
	# a = tack (bowsprit head, fwd low), b = head (fore mast), c = clew (aft
	# foot). The head carries a short head-board instead of a bare point: a jib
	# is a quadrilateral, and a triangle with three stitched corners reads as
	# one.
	var w: float = maxf(absf(b.x - a.x), 1.0)
	var board: float = maxf(w * 0.16, 4.0)
	var h1: Vector2 = b
	var h0: Vector2 = b + Vector2(-board * 0.85, board * 0.55)
	var geo: Dictionary = _sail_geo(h0, h1, c, a, w * 0.05 * (0.92 + 0.16 * _hash01(seed, salt)),
		board * 0.22, absf(c.y - a.y) * 0.045)
	geo["kind"] = "jib"
	geo["outline"] = geo["points"]
	geo["width"] = w
	geo["width_bottom"] = absf(c.x - a.x)
	geo["height"] = absf(c.y - a.y)
	geo["top"] = a
	geo["bottom"] = c
	geo["yard_y"] = minf(a.y, b.y)
	geo["mast"] = -1
	geo["tier"] = 9
	return geo


static func base_y_for_mast(mast: Dictionary) -> float:
	return (mast["base"] as Vector2).y


## One rigging line: kind, ends, length, 1 px width, alpha and whether it is at
## least RIGGING_MIN_PX long (the census the frames print).
static func _rig_seg(kind: String, a: Vector2, b: Vector2, mast_i: int, tier: int,
		alpha: float, dark: bool = false) -> Dictionary:
	var d: float = a.distance_to(b)
	return {
		"kind": kind, "a": a, "b": b, "length": d, "width": 1.0, "alpha": alpha,
		"dark": dark,
		"mast": mast_i, "tier": tier, "long": d >= RIGGING_MIN_PX, "points": 2
	}


static func _clamp_pts_x(pts: PackedVector2Array, lo: float, hi: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(Vector2(clampf(p.x, lo, hi), p.y))
	return out


## Clamp every part of one sail to the hull length and recompute its areas, so
## a belly can never grow the rig bbox past L.
static func _clamp_sail_x(sail: Dictionary, lo: float, hi: float) -> void:
	sail["points"] = _clamp_pts_x(sail["points"], lo, hi)
	sail["outline"] = sail["points"]
	sail["area"] = _poly_area(sail["points"])
	for b in (sail.get("bands", []) as Array):
		var bd: Dictionary = b
		bd["points"] = _clamp_pts_x(bd["points"], lo, hi)
		bd["area"] = _poly_area(bd["points"])
	if sail.has("reef"):
		sail["reef"] = _clamp_pts_x(sail["reef"], lo, hi)
	var ropes: Array = []
	for r in (sail.get("bolt_ropes", []) as Array):
		ropes.append(_clamp_pts_x(r, lo, hi))
	sail["bolt_ropes"] = ropes
	var seams: Array = []
	for sm in (sail.get("seams", []) as Array):
		seams.append(_clamp_pts_x(sm, lo, hi))
	sail["seams"] = seams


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
static func _hc(c: Color, haze: Color, mix: float, alpha: float = 1.0) -> Color:
	var out: Color = c
	if mix > 0.0:
		out = c.lerp(haze, clampf(mix, 0.0, 1.0))
		out.a = c.a
	if alpha < 0.999:
		out.a = c.a * clampf(alpha, 0.0, 1.0)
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
