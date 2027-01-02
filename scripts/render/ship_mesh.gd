extends RefCounted
## Procedural low-poly ship meshes: one readable silhouette per ship class.
##
## Every colour is baked into vertices (the hull material uses
## vertex_color_use_as_albedo = true), so this file never builds a material for a mesh.
##
## Hull shape (wave 12):
##   * sheer    — the deck line rises toward bow and stern; the gunwale, rails, deck,
##                castles and mast steps all follow it (sheer_y()).
##   * tumblehome — the topsides curve inboard above the wale; the widest point of every
##                section is the wale strake at +0.45 of the local sheer height.
##   * wale      — one strake of every section is baked C_WALE so the band reads along
##                the whole hull.
##   * gear      — a rudder blade with pintles, a stem post, and a bowsprit whose
##                overhang scales with the hull (the hull body is shortened by exactly
##                that overhang, so the mesh AABB length stays on the def length).
##
## Deck furniture is class driven (parts in CLASSES): thwarts, a cabin, hatches,
## capstans, belaying pins, a quarterdeck with a stanchion railing and real gunports —
## every port is a recessed box (back wall + three jambs) with an open lid, not a quad
## painted on the planking.
##
## Rigging is real geometry: 6..12 shrouds per mast side as thin ribbons, 3..5 ratlines
## per side, and one stay per mast back to the bowsprit. Ribbons are sized from the
## gameplay camera (120 m, 38 deg vertical fov, 800 px -> 9.68 px per metre) so a line
## is at least a pixel wide at chart range.
##
## Sails: square sails are a 4x3 vertex grid with a belly and a curved foot; the jib is
## a triangle with a bowed luff. No textures, no autoloads, no class_name, no print, no
## global RNG.
##
## build() is pure, deterministic and cached. The cache key carries length, beam, mast
## count, class, requested cannon count, flag colour and the sail damage quantised to
## 1/20 steps, so two equal ships share one ArrayMesh and two different ships never do.
##
## The returned dictionary keeps every key main.gd already reads:
##   hull: ArrayMesh          sails: ArrayMesh        flag: ArrayMesh (empty when no flag)
##   masts: Array             mast_top: Vector3       deck_y: float     draft: float
##   length: float            beam: float
## plus the wave-4 keys (class, sail_kind, castle_h, forecastle_h, gunports_per_side,
## cannons, verts/tris and their per-mesh halves) and the wave-12 addition:
##   parts: Dictionary   derived geometry — sheer rises, tumblehome, bowsprit overhang,
##                       rudder and stem heights, port size/depth, shroud and ratline
##                       counts, stanchion count, hull body extents, rig ribbon width.

const BARREL_OUT := 0.35
const MAX_PORTS := 9
const MIN_PORTS := 2

## Gunport lids hang open from the head of the port at this angle.
const LID_DEG := 34.0
## Port frame depth (the visible recess behind the lid) as a fraction of hull length.
const PORT_DEPTH := 0.0045
## Brace angle for fore-and-aft cloth, degrees off the centreline.
const BRACE_DEG := 21.0
## Brace angle for a square yard, degrees off the centreline. A square sail is a vertical
## plane whose normal is the hull axis, so braced square it collapses to a sliver from a
## heading at right angles to that axis — exactly the view the fixed-north gameplay camera
## (pitch 56, dist 120, looking from +z) gets whenever the ship runs north or south.
## 45 deg splits the loss evenly: from any of the four cardinal headings the yard is 45 deg
## off the line of sight, so every sail keeps sin(45) of its projected width instead of 0.
## The fore-and-aft cloth keeps its own, tighter brace.
const SQUARE_BRACE_DEG := 45.0

## The gameplay camera, mirrored from scripts/render/camera_rig.gd and ocean.gd.
const GAMEPLAY_CAM_DIST := 120.0
const GAMEPLAY_CAM_FOV := 38.0
const GAMEPLAY_CAM_HEIGHT := 800.0

# --- palette (vertex colours) -------------------------------------------------
const C_HULL := Color(0.27, 0.19, 0.13)
const C_HULL_DARK := Color(0.16, 0.11, 0.08)
const C_HULL_LIGHT := Color(0.34, 0.24, 0.16)
const C_COPPER := Color(0.40, 0.23, 0.13)
const C_WALE := Color(0.45, 0.32, 0.17)
const C_DECK := Color(0.52, 0.40, 0.26)
const C_DECK_DARK := Color(0.41, 0.31, 0.20)
const C_MAST := Color(0.36, 0.26, 0.16)
const C_SAIL := Color(0.88, 0.85, 0.76)
const C_SAIL_DARK := Color(0.65, 0.61, 0.52)
const C_SAIL_TORN := Color(0.53, 0.50, 0.43)
const C_CASTLE := Color(0.31, 0.22, 0.14)
const C_GALLERY := Color(0.72, 0.60, 0.32)
const C_GUNPORT := Color(0.05, 0.04, 0.035)
const C_IRON := Color(0.16, 0.16, 0.18)
# --- wave-12 additions: gear, furniture and rigging --------------------------
const C_LID := Color(0.33, 0.30, 0.21)
const C_RUDDER := Color(0.215, 0.145, 0.095)
const C_STEM := Color(0.30, 0.265, 0.165)
const C_BOWSPRIT := Color(0.49, 0.355, 0.235)
const C_SHROUD := Color(0.245, 0.175, 0.125)
const C_RATLINE := Color(0.305, 0.235, 0.175)
const C_STAY := Color(0.20, 0.155, 0.115)
const C_THWART := Color(0.56, 0.43, 0.28)
const C_HATCH := Color(0.435, 0.345, 0.225)
const C_CAPSTAN := Color(0.385, 0.295, 0.19)
const C_PIN := Color(0.62, 0.50, 0.31)
const C_RAIL := Color(0.465, 0.39, 0.26)
const C_QUARTERDECK := Color(0.585, 0.455, 0.30)
const C_PINTLE := Color(0.105, 0.115, 0.135)
const C_CABIN := Color(0.275, 0.215, 0.155)
const C_STANCHION := Color(0.68, 0.545, 0.36)

## Moulded section, half breadth: height fraction of the local sheer above the waterline
## (negative = fraction of the draft below it) against half-breadth before tumblehome.
## Index 2 is the wale and the widest point of the section; index 0 is the gunwale.
const SEC_H := [1.00, 0.62, 0.45, 0.16, -0.42, -1.00]
const SEC_B := [1.00, 0.985, 1.00, 0.975, 0.88, 0.00]
## Height fraction of the wale strake: the section is widest here and nothing above it
## may be wider (that is what makes the sides tumble home).
const WALE_H := 0.45

# --- class silhouettes --------------------------------------------------------
## masts      masts the class carries (the masts argument wins only when it is larger)
## sail       lug (triangular, fore-and-aft) | gaff (fore-and-aft quad) | square
## per_mast   square sails stacked on each mast
## castle     stern castle height as a fraction of L (0 for the small craft)
## forecastle raised bow deck as a fraction of L
## draft      metres below the waterline, as a fraction of L
## freeboard  deck height above the waterline, as a fraction of L
## mast_h     tallest mast height above the deck, as a fraction of L
## sheer_*    deck rise at the bow / stern, as a fraction of L
## tumble     topsides pull-in at the gunwale, as a fraction of the half beam
## shrouds    shroud lines per mast side (6..12, readable at the 120 m camera)
## ratlines   ratline rungs per mast side (3..5)
## stanchions quarterdeck railing posts per side (0 for open-waist craft)
const CLASSES := {
	"skiff": {
		"masts": 1, "sail": "lug", "per_mast": 1, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.115, "freeboard": 0.090, "rail": 0.020, "mast_h": 0.92,
		"bow": 0.90, "transom": 0.50, "copper": false,
		"sheer_bow": 0.048, "sheer_stern": 0.038, "tumble": 0.06, "bowsprit": 0.090,
		"shrouds": 6, "ratlines": 3, "thwarts": 2, "cabin": 0, "hatch": 0,
		"capstan": 0, "pins": 0, "stanchions": 0,
	},
	"fisher": {
		"masts": 1, "sail": "lug", "per_mast": 1, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.125, "freeboard": 0.095, "rail": 0.021, "mast_h": 0.95,
		"bow": 0.92, "transom": 0.56, "copper": false,
		"sheer_bow": 0.045, "sheer_stern": 0.036, "tumble": 0.06, "bowsprit": 0.090,
		"shrouds": 6, "ratlines": 3, "thwarts": 2, "cabin": 0, "hatch": 0,
		"capstan": 0, "pins": 0, "stanchions": 0,
	},
	"sloop": {
		"masts": 1, "sail": "gaff", "per_mast": 1, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.130, "freeboard": 0.100, "rail": 0.022, "mast_h": 0.98,
		"bow": 0.95, "transom": 0.52, "copper": false,
		"sheer_bow": 0.036, "sheer_stern": 0.028, "tumble": 0.08, "bowsprit": 0.092,
		"shrouds": 7, "ratlines": 3, "thwarts": 1, "cabin": 1, "hatch": 1,
		"capstan": 0, "pins": 4, "stanchions": 0,
	},
	"brig": {
		"masts": 2, "sail": "square", "per_mast": 2, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.140, "freeboard": 0.105, "rail": 0.022, "mast_h": 0.86,
		"bow": 1.00, "transom": 0.55, "copper": false,
		"sheer_bow": 0.032, "sheer_stern": 0.026, "tumble": 0.09, "bowsprit": 0.096,
		"shrouds": 8, "ratlines": 4, "thwarts": 0, "cabin": 0, "hatch": 1,
		"capstan": 1, "pins": 0, "stanchions": 0,
	},
	"galleon": {
		"masts": 3, "sail": "square", "per_mast": 3, "castle": 0.055, "forecastle": 0.042,
		"draft": 0.155, "freeboard": 0.115, "rail": 0.022, "mast_h": 0.82,
		"bow": 1.05, "transom": 0.62, "copper": true,
		"sheer_bow": 0.028, "sheer_stern": 0.030, "tumble": 0.10, "bowsprit": 0.100,
		"shrouds": 9, "ratlines": 4, "thwarts": 0, "cabin": 0, "hatch": 1,
		"capstan": 1, "pins": 0, "stanchions": 8,
	},
	"frigate": {
		"masts": 3, "sail": "square", "per_mast": 3, "castle": 0.036, "forecastle": 0.030,
		"draft": 0.145, "freeboard": 0.110, "rail": 0.020, "mast_h": 0.88,
		"bow": 1.00, "transom": 0.58, "copper": true,
		"sheer_bow": 0.026, "sheer_stern": 0.028, "tumble": 0.11, "bowsprit": 0.102,
		"shrouds": 9, "ratlines": 4, "thwarts": 0, "cabin": 0, "hatch": 1,
		"capstan": 1, "pins": 0, "stanchions": 8,
	},
	"line": {
		"masts": 3, "sail": "square", "per_mast": 3, "castle": 0.050, "forecastle": 0.040,
		"draft": 0.160, "freeboard": 0.118, "rail": 0.024, "mast_h": 0.84,
		"bow": 1.02, "transom": 0.64, "copper": true,
		"sheer_bow": 0.025, "sheer_stern": 0.030, "tumble": 0.12, "bowsprit": 0.104,
		"shrouds": 10, "ratlines": 5, "thwarts": 0, "cabin": 0, "hatch": 1,
		"capstan": 1, "pins": 0, "stanchions": 10,
	},
	"flagship": {
		"masts": 4, "sail": "square", "per_mast": 3, "castle": 0.060, "forecastle": 0.046,
		"draft": 0.165, "freeboard": 0.122, "rail": 0.026, "mast_h": 0.80,
		"bow": 1.00, "transom": 0.66, "copper": true,
		"sheer_bow": 0.024, "sheer_stern": 0.032, "tumble": 0.12, "bowsprit": 0.105,
		"shrouds": 9, "ratlines": 4, "thwarts": 0, "cabin": 0, "hatch": 1,
		"capstan": 1, "pins": 0, "stanchions": 12,
	},
}

## Ship def ids in scripts/data/ships.gd mapped onto the silhouettes above.
const CLASS_ALIAS := {
	"sloop_a": "sloop", "sloop_b": "sloop",
	"brig_a": "brig", "brig_b": "brig", "naval_cutter": "brig",
	"galleon_a": "galleon", "galleon_b": "galleon",
	"frigate_a": "frigate", "frigate_b": "frigate", "naval_frigate": "frigate",
	"line_a": "line", "line_b": "line",
	"flagship_b": "flagship",
}

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func build(length: float, beam: float, masts: int, opts: Dictionary = {}) -> Dictionary:
	var L: float = maxf(length, 1.5)
	var B: float = maxf(beam, 0.6)
	var cls: String = canon_class(String(opts.get("class", "skiff")))
	var prof: Dictionary = CLASSES[cls]
	var hp: float = clampf(float(opts.get("sail_hp", 1.0)), 0.0, 1.0)
	var hp_q: int = clampi(int(round(hp * 20.0)), 0, 20)
	var flag_colour: String = String(opts.get("flag_colour", "")).strip_edges()
	var guns_in: int = int(opts.get("cannons", 0))
	var n_masts: int = maxi(int(prof["masts"]), masts)
	var ports: int = port_count(L, guns_in)
	var key: String = "%.3f|%.3f|%d|%s|%d|%s|%d" % [L, B, n_masts, cls, guns_in, flag_colour, hp_q]
	if _cache.has(key):
		return _cache[key]

	var deck_y: float = L * float(prof["freeboard"])
	var draft: float = L * float(prof["draft"])
	var port_depth: float = clampf(L * PORT_DEPTH, 0.02, 0.30)
	var over: float = bowsprit_overhang(L, cls)
	var rt: float = rudder_thick(L)
	var body_x0: float = -0.5 * L + rt
	var body_x1: float = 0.5 * L - over
	var body_len: float = maxf(body_x1 - body_x0, 0.5 * L)
	var hw: float = half_beam(B, L, ports, float(prof["transom"]), float(prof["bow"]),
		port_depth, body_x0, body_len)
	var wall_h: float = L * float(prof["castle"])
	var castle_h: float = 0.0
	if wall_h > 0.0:
		# the poop follows the sheer, so the reported height is wall + the stern rise
		castle_h = wall_h + L * float(prof["sheer_stern"])
	var fore_h: float = L * float(prof["forecastle"])
	var ns: int = clampi(int(round(L / 4.4)), 8, 15)
	var layout: Array = mast_layout(L, n_masts, prof)
	var kind: String = String(prof["sail"])
	var plan: Array = sail_plan(L, B, deck_y, layout, kind, prof)
	var line_w: float = rig_line_width(L)
	var fan: float = rig_fan_half(L, int(prof["shrouds"]), line_w)

	var mast_top := Vector3.ZERO
	for m in layout:
		var top := Vector3(float(m["x"]), deck_y + float(m["h"]), 0.0)
		if top.y > mast_top.y:
			mast_top = top

	# ---- hull ------------------------------------------------------------
	var hull_st := SurfaceTool.new()
	hull_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_shell(hull_st, L, hw, deck_y, draft, ns, prof, body_x0, body_len)
	_build_deck(hull_st, L, hw, deck_y, ns, prof, body_x0, body_len)
	_build_rails(hull_st, L, hw, deck_y, ns, prof, body_x0, body_len)
	_build_gunports(hull_st, L, hw, deck_y, ports, prof, body_x0, body_len, port_depth)
	_build_transom(hull_st, L, hw, deck_y, draft, prof, body_x0, body_len)
	if wall_h > 0.0:
		_build_castle(hull_st, L, hw, deck_y, body_x0, body_x0 + 0.34 * L, wall_h, prof,
			true, body_x0, body_len)
		_build_castle(hull_st, L, hw, deck_y, 0.30 * L, body_x1, fore_h, prof,
			false, body_x0, body_len)
	_build_spars(hull_st, L, deck_y, draft, layout, plan, prof, body_x0, body_x1, over)
	_build_appendages(hull_st, L, deck_y, draft, rt, prof, body_x0, body_x1, body_len)
	_build_furniture(hull_st, L, B, hw, deck_y, draft, prof, layout, body_x0, body_x1,
		body_len)
	_build_rigging(hull_st, L, hw, deck_y, prof, layout, body_x0, body_len, line_w, fan)
	hull_st.generate_normals()
	var hull_mesh: ArrayMesh = hull_st.commit()

	# ---- sail cloth ------------------------------------------------------
	var sail_mesh: ArrayMesh = _build_cloth(plan, hp_q)
	var flag_mesh: ArrayMesh = _build_flag(L, mast_top, flag_colour)

	var hull_stats: Array = mesh_stats(hull_mesh)
	var sail_stats: Array = mesh_stats(sail_mesh)
	var flag_stats: Array = mesh_stats(flag_mesh)

	var parts: Dictionary = {
		"ns": ns,
		"body_x0": body_x0,
		"body_x1": body_x1,
		"body_len": body_len,
		"sheer_bow": L * float(prof["sheer_bow"]),
		"sheer_stern": L * float(prof["sheer_stern"]),
		"tumblehome": float(prof["tumble"]),
		"wale_y": WALE_H,
		"bowsprit_over": over,
		"bowsprit_len": over * 1.02,
		"rudder_h": deck_y * 0.62 + draft * 0.90,
		"stem_h": sheer_y(1.0, L, deck_y, prof) + L * 0.015 + draft * 0.85,
		"port_w": clampf(minf((0.62 * L / float(maxi(ports - 1, 1))) * 0.42, L * 0.028),
			0.14, 1.70),
		"port_h": clampf(L * 0.014, 0.14, 0.95),
		"port_depth": port_depth,
		"gunports": ports,
		"shrouds_per_side": int(prof["shrouds"]),
		"ratlines": int(prof["ratlines"]),
		"stays": n_masts,
		"stanchions_per_side": int(prof["stanchions"]),
		"thwarts": int(prof["thwarts"]),
		"cabins": int(prof["cabin"]),
		"hatches": int(prof["hatch"]),
		"capstans": int(prof["capstan"]),
		"pins": int(prof["pins"]),
		"rig_line_w": line_w,
		"rig_fan": fan,
		"sheer_bow_t": 1.0,
	}

	var res: Dictionary = {
		"hull": hull_mesh,
		"sails": sail_mesh,
		"flag": flag_mesh,
		"masts": mast_xs(layout),
		"mast_top": mast_top,
		"deck_y": deck_y,
		"draft": draft,
		"length": L,
		"beam": B,
		"class": cls,
		"sail_kind": kind,
		"castle_h": castle_h,
		"forecastle_h": fore_h,
		"gunports_per_side": ports,
		"cannons": ports,
		"hull_verts": int(hull_stats[0]),
		"hull_tris": int(hull_stats[1]),
		"sail_verts": int(sail_stats[0]),
		"sail_tris": int(sail_stats[1]),
		"flag_verts": int(flag_stats[0]),
		"flag_tris": int(flag_stats[1]),
		"verts": int(hull_stats[0]) + int(sail_stats[0]) + int(flag_stats[0]),
		"tris": int(hull_stats[1]) + int(sail_stats[1]) + int(flag_stats[1]),
		"parts": parts,
	}
	_cache[key] = res
	return res


# ------------------------------------------------------------------ public utils

static func canon_class(name_in: String) -> String:
	var n: String = name_in.strip_edges().to_lower()
	if CLASSES.has(n):
		return n
	if CLASS_ALIAS.has(n):
		return String(CLASS_ALIAS[n])
	if n.contains("flagship"):
		return "flagship"
	if n.contains("line") or n.contains("galleon"):
		return "galleon"
	if n.contains("frigate"):
		return "frigate"
	if n.contains("brig") or n.contains("cutter") or n.contains("schooner"):
		return "brig"
	if n.contains("sloop") or n.contains("yawl") or n.contains("cutter"):
		return "sloop"
	if n.contains("fisher") or n.contains("boat"):
		return "fisher"
	return "skiff"


## Barrels per side: the requested count when one was asked for, else one every 2.6 m of
## the 0.62 L gunport run. Always clamped to 2..9 ports per side.
static func port_count(L: float, guns_in: int) -> int:
	if guns_in > 0:
		return clampi(guns_in, MIN_PORTS, MAX_PORTS)
	return clampi(int(round(L * 0.62 / 2.6)), MIN_PORTS, MAX_PORTS)


## Half of the hull's moulded beam. The gun barrels stick out BARREL_OUT past the port
## rim and the rim stands PORT_DEPTH proud of the planking, so the moulded half-beam is
## pulled in far enough that the widest vertex of the finished mesh (barrel tips
## included) lands on the def beam.
static func half_beam(B: float, L: float, ports: int, transom: float, bow: float,
		depth: float = 0.0, body_x0: float = 0.0, body_len: float = 0.0) -> float:
	var span: float = 0.62 * L
	var step: float = span / float(maxi(ports - 1, 1))
	var p: float = 0.0
	for i in ports:
		var x: float = -span * 0.5 + step * float(i)
		var t: float = clampf(x / L + 0.5, 0.0, 1.0)
		if body_len > 0.0:
			t = clampf((x - body_x0) / body_len, 0.0, 1.0)
		p = maxf(p, plan_w(t, bow, transom))
	p = maxf(p, 0.30)
	return clampf((B * 0.5 - BARREL_OUT - depth) / p, B * 0.38, B * 0.50)


## Bowsprit overhang beyond the stem: the forward part of the hull length budget. It
## scales with the hull (and is a touch longer on the big winged ships), and the hull
## body is shortened by exactly this much so the mesh AABB length stays on the def.
static func bowsprit_overhang(L: float, cls: String) -> float:
	var prof: Dictionary = CLASSES[canon_class(cls)]
	return clampf(L * float(prof["bowsprit"]), L * 0.06, L * 0.14)


## Rudder blade thickness, i.e. how much of the stern length budget the rudder eats.
static func rudder_thick(L: float) -> float:
	return clampf(L * 0.006, 0.02, 0.35)


## Deck sheer at t (0 = transom, 1 = stem): 0 at midship, rising to both ends.
static func sheer_y(t: float, L: float, deck_y: float, prof: Dictionary) -> float:
	var s: float = clampf(t, 0.0, 1.0)
	var fore: float = pow(clampf((s - 0.5) / 0.5, 0.0, 1.0), 2.0)
	var aft: float = pow(clampf((0.5 - s) / 0.5, 0.0, 1.0), 2.2)
	return deck_y + L * (float(prof["sheer_bow"]) * fore + float(prof["sheer_stern"]) * aft)


## Moulded half breadth at a height fraction (1 = sheer, 0 = waterline, negative below
## it), including the tumblehome above the wale.
static func breadth(hf: float, tth: float) -> float:
	var n: int = SEC_H.size()
	var f: float = 0.0
	if hf >= float(SEC_H[0]):
		f = float(SEC_B[0])
	elif hf <= float(SEC_H[n - 1]):
		f = 0.0
	else:
		for i in n - 1:
			var a: float = float(SEC_H[i])
			var b: float = float(SEC_H[i + 1])
			if hf <= a and hf >= b:
				f = lerpf(float(SEC_B[i]), float(SEC_B[i + 1]),
					(a - hf) / maxf(a - b, 0.0001))
				break
	return f * (1.0 - tth * clampf((hf - WALE_H) / (1.0 - WALE_H), 0.0, 1.0))


## Ribbon width for one shroud / ratline / stay. 120 m, 38 deg vertical fov and 800 px
## give 9.68 px per metre, so 0.16 m is a hair over 1.5 px even for a 7.5 m skiff.
static func rig_line_width(L: float) -> float:
	return clampf(L * 0.014, 0.16, 0.46)


## Half of the fore-and-aft span of the shroud fan at the channel, wide enough that the
## shrouds stay separate ribbons instead of fusing into a triangle.
static func rig_fan_half(L: float, shrouds: int, line_w: float) -> float:
	var n: int = maxi(shrouds, 2)
	return maxf(L * 0.030, float(n) * line_w * 0.72)


## Pixels per metre at a camera, same model as scripts/render/ocean.gd.
static func px_per_metre(dist: float = GAMEPLAY_CAM_DIST, fov_deg: float = GAMEPLAY_CAM_FOV,
		height_px: float = GAMEPLAY_CAM_HEIGHT) -> float:
	var d: float = clampf(dist, 1.0, 1.0e6)
	var f: float = clampf(fov_deg, 1.0, 170.0)
	var hp: float = clampf(height_px, 1.0, 1.0e5)
	return hp / (2.0 * d * tan(deg_to_rad(f) * 0.5))


## [verts, tris] counted from the committed surfaces, never guessed.
static func mesh_stats(mesh: ArrayMesh) -> Array:
	var v: int = 0
	var t: int = 0
	if mesh == null:
		return [0, 0]
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		var n: int = 0
		if arr.size() > Mesh.ARRAY_VERTEX:
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			n = verts.size()
		v += n
		var idx_n: int = 0
		if arr.size() > Mesh.ARRAY_INDEX:
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			if idx is PackedInt32Array:
				idx_n = (idx as PackedInt32Array).size()
		if idx_n > 0:
			t += int(idx_n / 3)
		else:
			t += int(n / 3)
	return [v, t]


static func hull_material(cull_disabled: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.85
	m.metallic = 0.0
	if cull_disabled:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func sail_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, 0.96)
	return m


# ------------------------------------------------------------------- layout

static func mast_xs(layout: Array) -> Array:
	var out: Array = []
	for m in layout:
		out.append(float(m["x"]))
	return out


static func mast_layout(L: float, n: int, prof: Dictionary) -> Array:
	var base: float = L * float(prof["mast_h"])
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
			for i in n:
				var f: float = float(i) / float(maxi(n - 1, 1))
				xs.append(lerpf(-0.30, 0.36, f))
				hs.append(1.0 - 0.24 * absf(f - 0.5))
	var out: Array = []
	for i in n:
		out.append({"x": float(xs[i]) * L, "h": base * float(hs[i]), "i": i})
	return out


## Hull plan half-width factor along the ship: 0 = transom, 1 = stem. A parallel midbody
## keeps the gunport run on full-width hull so the broadside reads square-on.
static func plan_w(t: float, bow: float, transom: float) -> float:
	var s: float = clampf(t, 0.0, 1.0)
	if s <= 0.35:
		return lerpf(transom, 1.0, pow(s / 0.35, 0.55))
	if s <= 0.62:
		return 1.0
	var u: float = clampf((1.0 - s) / 0.38, 0.0, 1.0)
	return 0.02 + 0.98 * pow(u, bow)


# ------------------------------------------------------------------- hull pieces

static func _plan_at(x: float, L: float, prof: Dictionary, body_x0: float,
		body_len: float) -> float:
	var t: float = clampf((x - body_x0) / maxf(body_len, 0.001), 0.0, 1.0)
	return plan_w(t, float(prof["bow"]), float(prof["transom"]))


static func _sheer_at_x(x: float, L: float, deck_y: float, prof: Dictionary,
		body_x0: float, body_len: float) -> float:
	var t: float = clampf((x - body_x0) / maxf(body_len, 0.001), 0.0, 1.0)
	return sheer_y(t, L, deck_y, prof)


## Half-breadth of the planking at a station x and height y (metres).
static func _hull_half_z(x: float, y: float, L: float, hw: float, deck_y: float,
		prof: Dictionary, body_x0: float, body_len: float) -> float:
	var t: float = clampf((x - body_x0) / maxf(body_len, 0.001), 0.0, 1.0)
	var y_top: float = sheer_y(t, L, deck_y, prof)
	var hf: float = y / maxf(y_top, 0.001) if y >= 0.0 else y / maxf(float(prof["draft"]) * L, 0.001)
	return hw * plan_w(t, float(prof["bow"]), float(prof["transom"])) * breadth(hf, float(prof["tumble"]))


static func _station(t: float, L: float, hw_max: float, deck_y: float, draft: float,
		prof: Dictionary, body_x0: float, body_len: float) -> Array:
	var x: float = body_x0 + body_len * t
	var hw: float = hw_max * plan_w(t, float(prof["bow"]), float(prof["transom"]))
	var y_top: float = sheer_y(t, L, deck_y, prof)
	var tth: float = float(prof["tumble"])
	var out: Array = []
	var n: int = SEC_H.size()
	for i in n:
		var hf: float = float(SEC_H[i])
		var y: float = y_top * hf if hf >= 0.0 else draft * hf
		var b: float = breadth(hf, tth)
		out.append(Vector3(x, y, hw * b))
	for i in range(n - 2, -1, -1):
		var hf2: float = float(SEC_H[i])
		var y2: float = y_top * hf2 if hf2 >= 0.0 else draft * hf2
		out.append(Vector3(x, y2, -hw * breadth(hf2, tth)))
	return out


## Segment index (0 = sheer strake .. 4 = keel) for a section quad index.
static func _seg_of(j: int) -> int:
	return j if j <= 4 else 9 - j


static func _build_shell(st: SurfaceTool, L: float, hw: float, deck_y: float, draft: float,
		ns: int, prof: Dictionary, body_x0: float, body_len: float) -> void:
	var copper: bool = bool(prof["copper"])
	var keel := Vector3(0.0, -draft * 0.25, 0.0)
	var rings: Array = []
	for i in ns + 1:
		rings.append(_station(float(i) / float(ns), L, hw, deck_y, draft, prof, body_x0, body_len))
	for i in ns:
		var ra: Array = rings[i]
		var rb: Array = rings[i + 1]
		for j in 10:
			var a: Vector3 = ra[j]
			var b: Vector3 = rb[j]
			var c: Vector3 = rb[j + 1]
			var d: Vector3 = ra[j + 1]
			var seg: int = _seg_of(j)
			var col: Color = C_HULL
			match seg:
				0:
					col = C_HULL_LIGHT
				1:
					col = C_WALE
				2:
					col = C_HULL
				3:
					col = C_HULL_DARK
				_:
					col = C_COPPER if copper else C_HULL_DARK
			var mid: Vector3 = (a + b + c + d) * 0.25
			_quad_n(st, a, b, c, d, col, mid - keel)


static func _build_deck(st: SurfaceTool, L: float, hw: float, deck_y: float, ns: int,
		prof: Dictionary, body_x0: float, body_len: float) -> void:
	var tth: float = float(prof["tumble"])
	for i in ns:
		var t0: float = float(i) / float(ns)
		var t1: float = float(i + 1) / float(ns)
		var w0: float = hw * plan_w(t0, float(prof["bow"]), float(prof["transom"])) \
			* (1.0 - tth) * 0.97
		var w1: float = hw * plan_w(t1, float(prof["bow"]), float(prof["transom"])) \
			* (1.0 - tth) * 0.97
		var x0: float = body_x0 + body_len * t0
		var x1: float = body_x0 + body_len * t1
		var y0: float = sheer_y(t0, L, deck_y, prof)
		var y1: float = sheer_y(t1, L, deck_y, prof)
		var a := Vector3(x0, y0, -w0)
		var b := Vector3(x1, y1, -w1)
		var c := Vector3(x1, y1, w1)
		var d := Vector3(x0, y0, w0)
		var col: Color = C_DECK if i % 3 != 0 else C_DECK_DARK
		_quad_n(st, a, b, c, d, col, Vector3.UP)


static func _build_rails(st: SurfaceTool, L: float, hw: float, deck_y: float, ns: int,
		prof: Dictionary, body_x0: float, body_len: float) -> void:
	var tth: float = float(prof["tumble"])
	var rh: float = L * float(prof["rail"])
	var steps: int = maxi(int(round(float(ns) * 0.6)), 6)
	for side in [-1.0, 1.0]:
		for i in steps:
			var t0: float = float(i) / float(steps)
			var t1: float = float(i + 1) / float(steps)
			var w0: float = hw * plan_w(t0, float(prof["bow"]), float(prof["transom"])) \
				* (1.0 - tth) * 0.985
			var w1: float = hw * plan_w(t1, float(prof["bow"]), float(prof["transom"])) \
				* (1.0 - tth) * 0.985
			var x0: float = body_x0 + body_len * t0
			var x1: float = body_x0 + body_len * t1
			var y0: float = sheer_y(t0, L, deck_y, prof)
			var y1: float = sheer_y(t1, L, deck_y, prof)
			var a := Vector3(x0, y0, side * w0)
			var b := Vector3(x1, y1, side * w1)
			var c := Vector3(x1, y1 + rh, side * w1)
			var d := Vector3(x0, y0 + rh, side * w0)
			_quad_n(st, a, b, c, d, C_RAIL, Vector3(0.0, 0.25, side))


## A recessed gunport: a dark back wall just proud of the planking, three jambs up to a
## rim standing PORT_DEPTH out, an open lid on the head, and a barrel through the hole.
static func _build_gunports(st: SurfaceTool, L: float, hw: float, deck_y: float, ports: int,
		prof: Dictionary, body_x0: float, body_len: float, depth: float) -> void:
	var y_c: float = deck_y * 0.45
	var span: float = 0.62 * L
	var spacing: float = span / float(maxi(ports - 1, 1))
	var pw: float = clampf(minf(spacing * 0.42, L * 0.028), 0.14, 1.70)
	var ph: float = clampf(L * 0.014, 0.14, 0.95)
	var yb: float = y_c - ph * 0.5
	var yt: float = y_c + ph * 0.5
	var r: float = clampf(L * 0.010, 0.05, 0.26)
	var lid_a: float = deg_to_rad(LID_DEG)
	for i in ports:
		var x: float = -span * 0.5 + spacing * float(i)
		var x0: float = x - pw * 0.5
		var x1: float = x + pw * 0.5
		# the frame follows the planking: each edge sits just proud of the hull at its
		# own x, so a port on a narrowing bow does not stand off the hull like a blister
		var za: float = _hull_half_z(x0, y_c, L, hw, deck_y, prof, body_x0, body_len) + L * 0.0015
		var zb: float = _hull_half_z(x1, y_c, L, hw, deck_y, prof, body_x0, body_len) + L * 0.0015
		var z_rim: float = maxf(za, zb) + depth
		for side in [-1.0, 1.0]:
			_quad_n(st, Vector3(x0, yb, side * za), Vector3(x1, yb, side * zb),
				Vector3(x1, yt, side * zb), Vector3(x0, yt, side * za), C_GUNPORT,
				Vector3(0.0, 0.0, side))
			# sill jamb
			_quad_n(st, Vector3(x0, yb, side * za), Vector3(x1, yb, side * zb),
				Vector3(x1, yb, side * (zb + depth)), Vector3(x0, yb, side * (za + depth)),
				C_GUNPORT, Vector3(0.0, -side, 0.0))
			# aft and fore jambs
			_quad_n(st, Vector3(x0, yb, side * za), Vector3(x0, yt, side * za),
				Vector3(x0, yt, side * (za + depth)), Vector3(x0, yb, side * (za + depth)),
				C_GUNPORT, Vector3(-1.0, 0.0, 0.0))
			_quad_n(st, Vector3(x1, yb, side * zb), Vector3(x1, yt, side * zb),
				Vector3(x1, yt, side * (zb + depth)), Vector3(x1, yb, side * (zb + depth)),
				C_GUNPORT, Vector3(1.0, 0.0, 0.0))
			# lid, hinged on the head edge and propped open
			var ly: float = yt + ph * cos(lid_a)
			var la: float = za + depth + ph * sin(lid_a)
			var lb: float = zb + depth + ph * sin(lid_a)
			_quad_n(st, Vector3(x0, yt, side * (za + depth)), Vector3(x1, yt, side * (zb + depth)),
				Vector3(x1, ly, side * lb), Vector3(x0, ly, side * la), C_LID,
				Vector3(0.0, 0.6, side))
			# barrel through the hole, seated on the rim so it still pokes BARREL_OUT out
			_cylinder(st, Vector3(x, y_c, side * z_rim),
				Vector3(x, y_c, side * (z_rim + BARREL_OUT)), r, 3, C_IRON)


static func _build_transom(st: SurfaceTool, L: float, hw: float, deck_y: float, draft: float,
		prof: Dictionary, body_x0: float, body_len: float) -> void:
	var ring: Array = _station(0.0, L, hw, deck_y, draft, prof, body_x0, body_len)
	var centre := Vector3(body_x0, deck_y * 0.30, 0.0)
	for j in 10:
		var a: Vector3 = ring[j]
		var b: Vector3 = ring[j + 1]
		_tri_n(st, centre, a, b, C_CASTLE, Vector3(-1.0, 0.0, 0.0))
	# stern gallery band, a light strip just under the taffrail
	var gal_h: float = maxf(deck_y * 0.16, 0.08)
	var w: float = hw * float(prof["transom"]) * (1.0 - float(prof["tumble"])) * 0.72
	var t0: float = 0.0
	var y_gal: float = sheer_y(t0, L, deck_y, prof) - gal_h
	_face(st, Vector3(body_x0 + 0.002, y_gal, 0.0), Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, 0.0, 1.0), gal_h * 1.25, w * 2.0, C_GALLERY)


## Poop / forecastle: walls follow the sheer, the roof is the quarterdeck.
static func _build_castle(st: SurfaceTool, L: float, hw: float, deck_y: float, x0: float,
		x1: float, h: float, prof: Dictionary, stern: bool, body_x0: float,
		body_len: float) -> void:
	if h <= 0.0 or x1 <= x0 + 0.001:
		return
	var tth: float = float(prof["tumble"])
	var steps: int = 3
	for side in [-1.0, 1.0]:
		var want := Vector3(0.0, 0.2, side).normalized()
		for i in steps:
			var ta: float = lerpf(x0, x1, float(i) / float(steps))
			var tb: float = lerpf(x0, x1, float(i + 1) / float(steps))
			var wa: float = hw * _plan_at(ta, L, prof, body_x0, body_len) * (1.0 - tth) * 0.95
			var wb: float = hw * _plan_at(tb, L, prof, body_x0, body_len) * (1.0 - tth) * 0.95
			var ya: float = _sheer_at_x(ta, L, deck_y, prof, body_x0, body_len)
			var yb: float = _sheer_at_x(tb, L, deck_y, prof, body_x0, body_len)
			var a := Vector3(ta, ya, side * wa)
			var b := Vector3(tb, yb, side * wb)
			var c := Vector3(tb, yb + h, side * wb)
			var d := Vector3(ta, ya + h, side * wa)
			_quad_n(st, a, b, c, d, C_CASTLE, want)
	# roof / raised deck: the quarterdeck reads as its own plank colour
	var roof_col: Color = C_QUARTERDECK if stern else C_DECK
	for i in steps:
		var ta: float = lerpf(x0, x1, float(i) / float(steps))
		var tb: float = lerpf(x0, x1, float(i + 1) / float(steps))
		var wa: float = hw * _plan_at(ta, L, prof, body_x0, body_len) * (1.0 - tth) * 0.95
		var wb: float = hw * _plan_at(tb, L, prof, body_x0, body_len) * (1.0 - tth) * 0.95
		var ya: float = _sheer_at_x(ta, L, deck_y, prof, body_x0, body_len) + h
		var yb: float = _sheer_at_x(tb, L, deck_y, prof, body_x0, body_len) + h
		_quad_n(st, Vector3(ta, ya, -wa), Vector3(tb, yb, -wb), Vector3(tb, yb, wb),
			Vector3(ta, ya, wa), roof_col, Vector3.UP)
	# window / gallery band along the top of the wall
	for i in steps:
		var ta: float = lerpf(x0, x1, float(i) / float(steps))
		var tb: float = lerpf(x0, x1, float(i + 1) / float(steps))
		var wa: float = hw * _plan_at(ta, L, prof, body_x0, body_len) * (1.0 - tth) * 0.95
		var wb: float = hw * _plan_at(tb, L, prof, body_x0, body_len) * (1.0 - tth) * 0.95
		var ya: float = _sheer_at_x(ta, L, deck_y, prof, body_x0, body_len)
		var yb: float = _sheer_at_x(tb, L, deck_y, prof, body_x0, body_len)
		for side in [-1.0, 1.0]:
			var band_h: float = h * 0.22
			var ylo_a: float = ya + h - band_h * 1.35
			var ylo_b: float = yb + h - band_h * 1.35
			_quad_n(st, Vector3(ta, ylo_a, side * wa * 1.002),
				Vector3(tb, ylo_b, side * wb * 1.002),
				Vector3(tb, ylo_b + band_h, side * wb * 1.002),
				Vector3(ta, ylo_a + band_h, side * wa * 1.002), C_GALLERY,
				Vector3(0.0, 0.2, side).normalized())
	# bulkhead closes the block
	var x_edge: float = x1 if stern else x0
	var w_edge: float = hw * _plan_at(x_edge, L, prof, body_x0, body_len) * (1.0 - tth) * 0.95
	var y_edge: float = _sheer_at_x(x_edge, L, deck_y, prof, body_x0, body_len)
	if stern:
		_face(st, Vector3(x_edge, y_edge + h * 0.5, 0.0), Vector3(0.0, 0.0, 1.0),
			Vector3(0.0, 1.0, 0.0), w_edge * 2.0, h, C_CASTLE)
	else:
		_face(st, Vector3(x_edge, y_edge + h * 0.5, 0.0), Vector3(0.0, 1.0, 0.0),
			Vector3(0.0, 0.0, 1.0), h, w_edge * 2.0, C_CASTLE)


static func _build_spars(st: SurfaceTool, L: float, deck_y: float, draft: float, layout: Array,
		plan: Array, prof: Dictionary, body_x0: float, body_x1: float, over: float) -> void:
	var body_len: float = body_x1 - body_x0
	for m in layout:
		var mx: float = float(m["x"])
		var top: float = deck_y + float(m["h"])
		var base: float = _sheer_at_x(mx, L, deck_y, prof, body_x0, body_len) - draft * 0.20
		_cylinder(st, Vector3(mx, base, 0.0), Vector3(mx, top, 0.0),
			clampf(L * 0.011, 0.035, 0.22), 5, C_MAST)
	# one spar per sail: yard/gaff along the head for a quad, boom along the foot for a lug
	for item in plan:
		var sp: Dictionary = item
		var ends: Array = sp["spar"]
		var a: Vector3 = ends[0]
		var b: Vector3 = ends[1]
		if a.distance_to(b) < 0.01:
			continue
		_cylinder(st, a, b, clampf(L * 0.007, 0.028, 0.16), 3, C_MAST)
	# bowsprit: from the stem head out past the bow, rising, tip pinned inside 0.5 L
	var bs_r: float = clampf(L * 0.012, 0.04, 0.30)
	var y0: float = sheer_y(1.0, L, deck_y, prof) + L * 0.015
	var dy: float = over * 0.30
	var a0 := Vector3(body_x1 - L * 0.012, y0, 0.0)
	var b0 := Vector3(0.5 * L, y0 + dy, 0.0)
	var tilt: float = atan2(dy, maxf(0.5 * L - (body_x1 - L * 0.012), 0.001))
	b0.x -= bs_r * absf(sin(tilt)) + 0.001
	_cylinder(st, a0, b0, bs_r, 4, C_BOWSPRIT)


## Rudder with pintles and the stem post. Both stay inside the hull length budget: the
## rudder's trailing edge is the aft-most vertex of the whole hull mesh.
static func _build_appendages(st: SurfaceTool, L: float, deck_y: float, draft: float,
		rt: float, prof: Dictionary, body_x0: float, body_x1: float, body_len: float) -> void:
	var y_bot: float = -draft * 0.90
	var y_top: float = deck_y * 0.62
	var half_z: float = clampf(L * 0.010, 0.02, 0.30)
	var x_aft: float = -0.5 * L
	var x_fwd: float = -0.5 * L + rt
	# blade: two cheeks, an aft face and a head/tail cap
	for side in [-1.0, 1.0]:
		_quad_n(st, Vector3(x_aft, y_bot, side * half_z), Vector3(x_fwd, y_bot, side * half_z),
			Vector3(x_fwd, y_top, side * half_z), Vector3(x_aft, y_top, side * half_z),
			C_RUDDER, Vector3(0.0, 0.0, side))
	_quad_n(st, Vector3(x_aft, y_bot, -half_z), Vector3(x_aft, y_bot, half_z),
		Vector3(x_aft, y_top, half_z), Vector3(x_aft, y_top, -half_z), C_RUDDER,
		Vector3(-1.0, 0.0, 0.0))
	_quad_n(st, Vector3(x_aft, y_top, -half_z), Vector3(x_fwd, y_top, -half_z),
		Vector3(x_fwd, y_top, half_z), Vector3(x_aft, y_top, half_z), C_RUDDER, Vector3.UP)
	_quad_n(st, Vector3(x_aft, y_bot, -half_z), Vector3(x_fwd, y_bot, -half_z),
		Vector3(x_fwd, y_bot, half_z), Vector3(x_aft, y_bot, half_z), C_RUDDER, Vector3.DOWN)
	# pintles: three straps across the rudder head
	var strap: float = clampf(L * 0.012, 0.03, 0.30)
	for i in 3:
		var y: float = lerpf(y_bot + (y_top - y_bot) * 0.25, y_top - (y_top - y_bot) * 0.10,
			float(i) / 2.0)
		_quad_n(st, Vector3(x_aft + 0.002, y - 0.009 * L, -half_z * 1.35),
			Vector3(x_aft + 0.002, y - 0.009 * L, half_z * 1.35),
			Vector3(x_aft + 0.002, y + 0.009 * L, half_z * 1.35),
			Vector3(x_aft + 0.002, y + 0.009 * L, -half_z * 1.35), C_PINTLE,
			Vector3(-1.0, 0.0, 0.0))
	# stem post: from the fore foot up past the rail at the stem
	var stem_w: float = clampf(L * 0.014, 0.03, 0.32)
	var sx: float = body_x1
	var sy0: float = -draft * 0.85
	var sy1: float = sheer_y(1.0, L, deck_y, prof) + L * 0.015
	for side in [-1.0, 1.0]:
		_quad_n(st, Vector3(sx - L * 0.010, sy0, side * half_z * 0.6),
			Vector3(sx + stem_w, sy0, side * half_z * 0.6),
			Vector3(sx + stem_w, sy1, side * half_z * 0.6),
			Vector3(sx - L * 0.010, sy1, side * half_z * 0.6), C_STEM,
			Vector3(0.0, 0.0, side))
	_quad_n(st, Vector3(sx + stem_w, sy0, -half_z * 0.6), Vector3(sx + stem_w, sy0, half_z * 0.6),
		Vector3(sx + stem_w, sy1, half_z * 0.6), Vector3(sx + stem_w, sy1, -half_z * 0.6),
		C_STEM, Vector3(1.0, 0.0, 0.0))


# ------------------------------------------------------------- deck furniture

static func _box(st: SurfaceTool, x0: float, x1: float, y0: float, y1: float, z0: float,
		z1: float, col: Color) -> void:
	_quad_n(st, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1),
		Vector3(x0, y1, z1), col, Vector3.UP)
	for sx in [[x0, -1.0], [x1, 1.0]]:
		_quad_n(st, Vector3(float(sx[0]), y0, z0), Vector3(float(sx[0]), y0, z1),
			Vector3(float(sx[0]), y1, z1), Vector3(float(sx[0]), y1, z0), col,
			Vector3(float(sx[1]), 0.0, 0.0))
	for sz in [[z0, -1.0], [z1, 1.0]]:
		_quad_n(st, Vector3(x0, y0, float(sz[0])), Vector3(x1, y0, float(sz[0])),
			Vector3(x1, y1, float(sz[0])), Vector3(x0, y1, float(sz[0])), col,
			Vector3(0.0, 0.0, float(sz[1])))


static func _deck_y_at(x: float, L: float, deck_y: float, prof: Dictionary,
		body_x0: float, body_len: float) -> float:
	return _sheer_at_x(x, L, deck_y, prof, body_x0, body_len)


## Half width of the deck planking at x (just inside the bulwark).
static func _deck_half_at(x: float, L: float, hw: float, prof: Dictionary,
		body_x0: float, body_len: float) -> float:
	return hw * _plan_at(x, L, prof, body_x0, body_len) * (1.0 - float(prof["tumble"])) * 0.90


static func _build_furniture(st: SurfaceTool, L: float, B: float, hw: float, deck_y: float,
		draft: float, prof: Dictionary, layout: Array, body_x0: float, body_x1: float,
		body_len: float) -> void:
	var tth: float = float(prof["tumble"])

	# thwarts: rowing benches across the waist
	var thwarts: int = int(prof["thwarts"])
	for i in thwarts:
		var f: float = 0.55
		if thwarts > 1:
			f = 0.14 + 0.40 * (float(i) / float(thwarts - 1))
		var x: float = body_x0 + body_len * f
		var w: float = _deck_half_at(x, L, hw, prof, body_x0, body_len) * 0.68
		var y: float = _deck_y_at(x, L, deck_y, prof, body_x0, body_len) + L * 0.016
		_box(st, x - L * 0.026, x + L * 0.026, y - L * 0.010, y, -w, w, C_THWART)

	# cabin / deckhouse
	if int(prof["cabin"]) > 0:
		var cx0: float = body_x0 + body_len * 0.10
		var cx1: float = body_x0 + body_len * 0.34
		var w: float = _deck_half_at((cx0 + cx1) * 0.5, L, hw, prof, body_x0, body_len) * 0.55
		var y: float = maxf(_deck_y_at(cx0, L, deck_y, prof, body_x0, body_len),
			_deck_y_at(cx1, L, deck_y, prof, body_x0, body_len))
		_box(st, cx0, cx1, y, y + L * 0.055, -w, w, C_CABIN)
		# a low roof lip so the house reads from above
		_quad_n(st, Vector3(cx0 - L * 0.006, y + L * 0.055, -w - L * 0.006),
			Vector3(cx1 + L * 0.006, y + L * 0.055, -w - L * 0.006),
			Vector3(cx1 + L * 0.006, y + L * 0.055, w + L * 0.006),
			Vector3(cx0 - L * 0.006, y + L * 0.055, w + L * 0.006), C_HATCH, Vector3.UP)

	# hatches: coaming boxes with a grating top
	if int(prof["hatch"]) > 0:
		var hx: float = body_x0 + body_len * 0.68
		var hw_h: float = minf(_deck_half_at(hx, L, hw, prof, body_x0, body_len) * 0.42, B * 0.20)
		var hy: float = _deck_y_at(hx, L, deck_y, prof, body_x0, body_len)
		_box(st, hx - L * 0.055, hx + L * 0.055, hy, hy + L * 0.018, -hw_h, hw_h, C_HATCH)
		_quad_n(st, Vector3(hx - L * 0.042, hy + L * 0.019, -hw_h * 0.8),
			Vector3(hx + L * 0.042, hy + L * 0.019, -hw_h * 0.8),
			Vector3(hx + L * 0.042, hy + L * 0.019, hw_h * 0.8),
			Vector3(hx - L * 0.042, hy + L * 0.019, hw_h * 0.8), C_DECK_DARK, Vector3.UP)

	# capstan: a barrel on the deck with four bars
	if int(prof["capstan"]) > 0:
		var cx: float = body_x0 + body_len * 0.46
		var cy: float = _deck_y_at(cx, L, deck_y, prof, body_x0, body_len)
		var r: float = clampf(L * 0.018, 0.05, 0.45)
		_cylinder(st, Vector3(cx, cy, 0.0), Vector3(cx, cy + L * 0.036, 0.0), r, 8, C_CAPSTAN)
		for k in 4:
			var ang: float = TAU * float(k) / 4.0 + 0.3
			var ex: float = cx + cos(ang) * r * 2.1
			var ez: float = sin(ang) * r * 2.1
			_quad_n(st, Vector3(cx, cy + L * 0.032, 0.0), Vector3(ex, cy + L * 0.032, ez),
				Vector3(ex, cy + L * 0.040, ez), Vector3(cx, cy + L * 0.040, 0.0),
				C_CAPSTAN, Vector3(0.0, 1.0, 0.0))

	# belaying pins along the rail
	var pins: int = int(prof["pins"])
	for i in pins:
		var f: float = 0.60
		if pins > 1:
			f = 0.52 + 0.30 * (float(i) / float(pins - 1))
		var x: float = body_x0 + body_len * f
		var side: float = 1.0 if i % 2 == 0 else -1.0
		var z: float = side * _deck_half_at(x, L, hw, prof, body_x0, body_len) * 0.96
		var y: float = _deck_y_at(x, L, deck_y, prof, body_x0, body_len) + L * float(prof["rail"])
		_cylinder(st, Vector3(x, y, z), Vector3(x, y + L * 0.030, z),
			clampf(L * 0.006, 0.015, 0.10), 3, C_PIN)

	# quarterdeck railing: stanchions plus a cap rail along both sides of the poop
	var stanchions: int = int(prof["stanchions"])
	if stanchions > 0:
		var qx0: float = body_x0 + L * 0.020
		var qx1: float = body_x0 + L * 0.315
		var rail_h: float = L * 0.028
		var poop: float = L * float(prof["castle"])
		for side in [-1.0, 1.0]:
			for i in stanchions:
				var x: float = lerpf(qx0, qx1, float(i) / float(maxi(stanchions - 1, 1)))
				var z: float = side * _deck_half_at(x, L, hw, prof, body_x0, body_len) * 1.04
				var y: float = _deck_y_at(x, L, deck_y, prof, body_x0, body_len) + poop
				var w: float = clampf(L * 0.010, 0.02, 0.22)
				_quad_n(st, Vector3(x - w, y, z), Vector3(x + w, y, z),
					Vector3(x + w, y + rail_h, z), Vector3(x - w, y + rail_h, z), C_STANCHION,
					Vector3(0.0, 0.2, side).normalized())
			for i in 3:
				var ta: float = lerpf(qx0, qx1, float(i) / 3.0)
				var tb: float = lerpf(qx0, qx1, float(i + 1) / 3.0)
				var za: float = side * _deck_half_at(ta, L, hw, prof, body_x0, body_len) * 1.04
				var zb: float = side * _deck_half_at(tb, L, hw, prof, body_x0, body_len) * 1.04
				var ya: float = _deck_y_at(ta, L, deck_y, prof, body_x0, body_len) + poop + rail_h
				var yb: float = _deck_y_at(tb, L, deck_y, prof, body_x0, body_len) + poop + rail_h
				_quad_n(st, Vector3(ta, ya, za - side * L * 0.008),
					Vector3(tb, yb, zb - side * L * 0.008),
					Vector3(tb, yb, zb + side * L * 0.008),
					Vector3(ta, ya, za + side * L * 0.008), C_STANCHION, Vector3.UP)


# ------------------------------------------------------------------- rigging

## Standing rig per mast: a fan of shrouds down to the channel, ratlines lacing them,
## and a stay leading forward to the bowsprit head.
static func _build_rigging(st: SurfaceTool, L: float, hw: float, deck_y: float,
		prof: Dictionary, layout: Array, body_x0: float, body_len: float, line_w: float,
		fan: float) -> void:
	var shrouds: int = int(prof["shrouds"])
	var ratlines: int = int(prof["ratlines"])
	var tth: float = float(prof["tumble"])
	var bs_y: float = sheer_y(1.0, L, deck_y, prof) + L * 0.045
	var bs_x: float = body_x0 + body_len + L * 0.02
	for m in layout:
		var mx: float = float(m["x"])
		var top_y: float = deck_y + float(m["h"]) * 0.86
		var rail_y: float = _sheer_at_x(mx, L, deck_y, prof, body_x0, body_len) + L * 0.022
		var base_z: float = hw * _plan_at(mx, L, prof, body_x0, body_len) * (1.0 - tth) * 0.86
		var top_z: float = maxf(hw * 0.06, line_w)
		var span: float = maxf(top_y - rail_y, L * 0.10)
		for side in [-1.0, 1.0]:
			for i in shrouds:
				var u: float = 0.5 if shrouds <= 1 else float(i) / float(shrouds - 1)
				var off: float = lerpf(-fan, fan, u)
				var bx: float = mx + off
				var tx: float = mx + off * 0.35
				_quad_n(st, Vector3(bx - line_w * 0.5, rail_y, side * base_z),
					Vector3(bx + line_w * 0.5, rail_y, side * base_z),
					Vector3(tx + line_w * 0.5, top_y, side * top_z),
					Vector3(tx - line_w * 0.5, top_y, side * top_z), C_SHROUD,
					Vector3(0.0, 0.15, side).normalized())
			# ratlines: rungs across the fan, getting shorter as the shrouds close up
			for j in ratlines:
				var v: float = 0.12 + 0.76 * (float(j) / float(maxi(ratlines - 1, 1))) \
					if ratlines > 1 else 0.4
				var ry: float = lerpf(rail_y, top_y, v)
				var f: float = lerpf(fan, fan * 0.35, v)
				var rz: float = side * lerpf(base_z, top_z, v)
				var wr: float = line_w * 1.5
				_quad_n(st, Vector3(mx - f, ry - wr * 0.5, rz),
					Vector3(mx + f, ry - wr * 0.5, rz),
					Vector3(mx + f, ry + wr * 0.5, rz),
					Vector3(mx - f, ry + wr * 0.5, rz), C_RATLINE,
					Vector3(0.0, 0.0, side))
		# stay: bowsprit head up to this masthead. The ribbon is a thin fin in the
		# fore-and-aft plane: the camera looks along -z at a 56 deg pitch, so a z-width
		# stay would project as a sliver, while the in-plane width stays a clear line.
		var sw: float = line_w * 1.2
		var d: Vector2 = Vector2(mx - bs_x, top_y + L * 0.01 - bs_y).normalized()
		var perp := Vector3(-d.y, d.x, 0.0) * (sw * 0.5)
		_quad_n(st, Vector3(bs_x, bs_y, 0.0) - perp, Vector3(bs_x, bs_y, 0.0) + perp,
			Vector3(mx, top_y + L * 0.01, 0.0) + perp, Vector3(mx, top_y + L * 0.01, 0.0) - perp,
			C_STAY, Vector3(0.0, 0.0, 1.0))


# ---------------------------------------------------------------------- sails

static func sail_plan(L: float, B: float, deck_y: float, layout: Array, kind: String,
		prof: Dictionary) -> Array:
	var out: Array = []
	var n: int = layout.size()
	for mi in n:
		var m: Dictionary = layout[mi]
		var mx: float = float(m["x"])
		var h: float = float(m["h"])
		var fore: float = 1.0 - 0.10 * absf(float(mi) - float(n - 1) * 0.5) / float(maxi(n, 1))
		if kind == "square":
			var tiers: int = int(prof["per_mast"])
			for k in tiers:
				var yb: float = deck_y + h * (0.24 + 0.245 * float(k))
				var yt: float = yb + h * 0.215
				var hb: float = B * 0.56 * fore * (1.0 - 0.10 * float(k))
				var ht: float = hb * 0.94
				var x: float = mx + L * 0.045
				out.append({
					"kind": "quad",
					"pts": [Vector3(x, yb, -hb), Vector3(x, yb, hb),
						Vector3(x, yt, ht), Vector3(x, yt, -ht)],
					"nx": 3, "ny": 2, "billow": L * 0.034, "foot": L * 0.020,
					"billow_dir": Vector3(1.0, 0.0, 0.0),
					"spar": [Vector3(mx, yt, -ht), Vector3(mx, yt, ht)],
					"si": out.size(), "tier": k + mi,
					"mx": mx, "brace": SQUARE_BRACE_DEG,
				})
		else:
			# fore-and-aft: a triangular lug or a gaff quad, hung in the x-y plane
			var foot: float = deck_y + h * 0.10
			var apex := Vector3(mx - 0.02 * L, deck_y + h * 0.94, 0.0)
			var aft := Vector3(mx - 0.36 * L, foot + h * 0.16, 0.0)
			var fwd := Vector3(mx + 0.30 * L, foot, 0.0)
			if kind == "gaff":
				out.append({
					"kind": "quad",
					"pts": [fwd, aft, Vector3(mx - 0.34 * L, deck_y + h * 0.74, 0.0),
						Vector3(mx + 0.01 * L, deck_y + h * 0.30, 0.0)],
					"nx": 3, "ny": 2, "billow": L * 0.030, "foot": L * 0.012,
					"billow_dir": Vector3(0.0, 0.0, 1.0),
					"spar": [Vector3(mx - 0.34 * L, deck_y + h * 0.74, 0.0),
						Vector3(mx + 0.01 * L, deck_y + h * 0.30, 0.0)],
					"si": out.size(), "tier": mi, "mx": mx,
				})
			else:
				out.append({
					"kind": "tri",
					"pts": [aft, apex, fwd],
					"ny": 3, "billow": L * 0.034, "luff": L * 0.018,
					"billow_dir": Vector3(0.0, 0.0, 1.0),
					"spar": [aft, fwd],
					"si": out.size(), "tier": mi, "mx": mx,
				})
	# jib: a triangle from the bowsprit head up to the foremast, luff bowed to leeward
	if n > 0:
		var fore_top: float = deck_y + float(layout[n - 1]["h"]) * (0.60 if kind == "square" else 0.80)
		var tack := Vector3(0.50 * L - L * 0.025, deck_y + L * 0.055, 0.0)
		var jib_apex := Vector3(float(layout[n - 1]["x"]), fore_top, 0.0)
		var clew := Vector3(float(layout[n - 1]["x"]) + 0.10 * L, deck_y + L * 0.01, 0.0)
		out.append({
			"kind": "tri",
			"pts": [tack, jib_apex, clew],
			"ny": 3, "billow": L * 0.018, "luff": L * 0.022,
			"billow_dir": Vector3(0.0, 0.0, 1.0),
			"spar": [tack, jib_apex],
			"si": out.size(), "tier": n + 1,
		})
	# Fore-and-aft cloth hangs in the x-y plane, so from astern — the view the
	# top-down camera has whenever a ship runs north or south — the whole rig
	# collapses onto a 2 px line and the ship reads as a brown dot. A working lug
	# is braced to the wind, so the yard and the cloth are trimmed ~26 deg off the
	# centreline; the sail then keeps real area from every heading while still
	# being a fore-and-aft rig up close. Square sails are a vertical plane too, and
	# harder hit: their normal is the hull axis, so from abeam they are exactly
	# edge-on and vanish. Both kinds are therefore rotated about the mast (the
	# pivot is the yard's own centre, so the yard stays on the masthead), each by
	# its own brace angle: BRACE_DEG for the fore-and-aft cloth, SQUARE_BRACE_DEG
	# for the yards. The belly normal is braced with the cloth, or it would push
	# sideways out of the plane instead of filling it.
	for item in out:
		var p: Dictionary = item
		if not p.has("mx"):
			continue
		var mx2: float = float(p["mx"])
		var ang: float = float(p.get("brace", BRACE_DEG))
		var basis := Basis(Vector3.UP, deg_to_rad(ang))
		p["pts"] = _brace_pts(p["pts"], mx2, basis)
		p["spar"] = _brace_pts(p["spar"], mx2, basis)
		p["billow_dir"] = basis * (p["billow_dir"] as Vector3)
	return out


## Rotate a list of points about the vertical axis through (mx, *, 0) by the brace
## basis. Physical, not cosmetic: the pivot is the mast, so the yard swings outboard
## while the cloth stays hung from it.
static func _brace_pts(pts: Array, mx: float, basis: Basis) -> Array:
	var out: Array = []
	for p in pts:
		var v: Vector3 = p
		var d: Vector3 = Vector3(v.x - mx, 0.0, v.z)
		out.append(Vector3(mx, v.y, 0.0) + basis * d)
	return out


static func _build_cloth(plan: Array, hp_q: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for item in plan:
		var sp: Dictionary = item
		var pts: Array = sp["pts"]
		var tier: int = int(sp["tier"])
		var col_a: Color = C_SAIL if tier % 2 == 0 else C_SAIL_DARK
		var col_b: Color = C_SAIL_TORN if hp_q < 11 else C_SAIL_DARK
		var dir: Vector3 = sp["billow_dir"]
		var amt: float = float(sp["billow"])
		var foot: float = float(sp.get("foot", 0.0))
		var luff: float = float(sp.get("luff", 0.0))
		var si: int = int(sp["si"])
		if String(sp["kind"]) == "quad":
			_cloth_quad(st, pts[0], pts[1], pts[2], pts[3], int(sp["nx"]), int(sp["ny"]),
				dir * amt, foot, si, hp_q, col_a, col_b)
		else:
			_cloth_tri(st, pts[0], pts[1], pts[2], int(sp["ny"]), dir * amt, dir * luff,
				si, hp_q, col_a, col_b)
	st.generate_normals()
	return st.commit()


static func _belly(u: float, v: float) -> float:
	return sin(PI * clampf(v, 0.0, 1.0)) * (1.0 - pow(2.0 * u - 1.0, 2.0))


static func _bilerp(bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3, u: float,
		v: float) -> Vector3:
	var bot: Vector3 = bl.lerp(br, u)
	var top: Vector3 = tl.lerp(tr, u)
	return bot.lerp(top, v)


## A square sail: a 4x3 vertex grid, bellied out along `billow` and with the foot
## dipping `foot_dip` metres at the middle of the bottom ring.
static func _cloth_quad(st: SurfaceTool, bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3,
		nx: int, ny: int, billow: Vector3, foot_dip: float, si: int, hp_q: int,
		col_a: Color, col_b: Color) -> void:
	var nc: int = maxi(nx * ny, 1)
	var keep: Array = []
	var dropped: int = 0
	for c in nc:
		var hole: bool = _tatter(c % nx, int(c / nx), si, hp_q)
		if hole:
			dropped += 1
		keep.append(not hole)
	if hp_q < 11 and dropped == 0:
		keep[nc - 1] = false
	if not keep.has(true):
		# a fully shredded sail would vanish; leave one ragged strip behind
		keep[0] = true
	for c in nc:
		if not bool(keep[c]):
			continue
		var i: int = c % nx
		var j: int = int(c / nx)
		var u0: float = float(i) / float(nx)
		var u1: float = float(i + 1) / float(nx)
		var v0: float = float(j) / float(ny)
		var v1: float = float(j + 1) / float(ny)
		var p00: Vector3 = _bilerp(bl, br, tr, tl, u0, v0) + billow * _belly(u0, v0)
		var p10: Vector3 = _bilerp(bl, br, tr, tl, u1, v0) + billow * _belly(u1, v0)
		var p11: Vector3 = _bilerp(bl, br, tr, tl, u1, v1) + billow * _belly(u1, v1)
		var p01: Vector3 = _bilerp(bl, br, tr, tl, u0, v1) + billow * _belly(u0, v1)
		p00.y -= foot_dip * sin(PI * u0) * pow(1.0 - v0, 2.0)
		p10.y -= foot_dip * sin(PI * u1) * pow(1.0 - v0, 2.0)
		p11.y -= foot_dip * sin(PI * u1) * pow(1.0 - v1, 2.0)
		p01.y -= foot_dip * sin(PI * u0) * pow(1.0 - v1, 2.0)
		var col: Color = col_a.lerp(col_b, clampf(v0 * 0.8 + 0.1, 0.0, 1.0))
		_quad_n(st, p00, p10, p11, p01, col, billow)


## A triangular sail (lug, jib): rows from the foot to the head, the leading edge bowed
## out by `luff` so the cloth has a curve instead of a ruled line.
static func _cloth_tri(st: SurfaceTool, aft: Vector3, apex: Vector3, fwd: Vector3, ny: int,
		billow: Vector3, luff: Vector3, si: int, hp_q: int, col_a: Color, col_b: Color) -> void:
	var rows: int = maxi(ny, 1)
	var keep: Array = []
	var dropped: int = 0
	for j in rows:
		var hole: bool = _tatter(0, j, si, hp_q)
		if hole:
			dropped += 1
		keep.append(not hole)
	if hp_q < 11 and dropped == 0:
		keep[rows - 1] = false
	if not keep.has(true):
		keep[0] = true
	for j in rows:
		if not bool(keep[j]):
			continue
		var t0: float = float(j) / float(rows)
		var t1: float = float(j + 1) / float(rows)
		var l0: Vector3 = aft.lerp(apex, t0) + luff * sin(PI * t0)
		var r0: Vector3 = fwd.lerp(apex, t0)
		var l1: Vector3 = aft.lerp(apex, t1) + luff * sin(PI * t1)
		var r1: Vector3 = fwd.lerp(apex, t1)
		var col: Color = col_a.lerp(col_b, clampf(t0 * 0.8 + 0.1, 0.0, 1.0))
		if j == rows - 1:
			# the head: one triangle, no degenerate quad
			_tri_n(st, l0 + billow * sin(PI * t0), r0 + billow * sin(PI * t0),
				apex + billow * 0.0, col, billow)
		else:
			var p00: Vector3 = l0 + billow * sin(PI * t0)
			var p10: Vector3 = r0 + billow * sin(PI * t0)
			var p11: Vector3 = r1 + billow * sin(PI * t1)
			var p01: Vector3 = l1 + billow * sin(PI * t1)
			_quad_n(st, p00, p10, p11, p01, col, billow)


static func _tatter(i: int, j: int, si: int, hp_q: int) -> bool:
	if hp_q >= 11:
		return false
	var chance: float = clampf((11.0 - float(hp_q)) / 11.0, 0.0, 1.0) * 0.80
	return _hash01(i + 1, j + 1, si + 3, hp_q) < chance


static func _hash01(a: int, b: int, c: int, d: int) -> float:
	var v: int = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791) ^ (d * 2654435761)
	v = v & 0x7FFFFFFF
	v = (v * 1103515245 + 12345) & 0x7FFFFFFF
	return float(v) / 2147483647.0


static func _build_flag(L: float, top: Vector3, colour_hex: String) -> ArrayMesh:
	if colour_hex == "":
		return ArrayMesh.new()
	var col: Color = Color.from_string(colour_hex, Color(0.80, 0.12, 0.12))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: float = L * 0.05
	var tail: float = L * 0.12
	var a := Vector3(top.x, top.y, 0.0)
	var b := Vector3(top.x - tail, top.y + h * 0.35, 0.0)
	var c := Vector3(top.x, top.y + h, 0.0)
	for v in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------------- primitives

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		col: Color) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)


## Adds a quad, flipping the winding so its generated normal points along `want`.
## Godot derives a face normal as -(b-a)x(c-a), so the flip condition is inverted against
## the naive right-hand rule.
static func _quad_n(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		col: Color, want: Vector3) -> void:
	if (b - a).cross(c - a).dot(want) > 0.0:
		_quad(st, a, d, c, b, col)
	else:
		_quad(st, a, b, c, d, col)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	for v in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)


static func _tri_n(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color,
		want: Vector3) -> void:
	if (b - a).cross(c - a).dot(want) > 0.0:
		_tri(st, a, c, b, col)
	else:
		_tri(st, a, b, c, col)


## Flat rectangle centred on p, spanning w along u and h along v; the normal is u x v.
static func _face(st: SurfaceTool, p: Vector3, u: Vector3, v: Vector3, w: float, h: float,
		col: Color) -> void:
	var a: Vector3 = p - u * (w * 0.5) - v * (h * 0.5)
	var b: Vector3 = p + u * (w * 0.5) - v * (h * 0.5)
	var c: Vector3 = p + u * (w * 0.5) + v * (h * 0.5)
	var d: Vector3 = p - u * (w * 0.5) + v * (h * 0.5)
	_quad(st, a, b, c, d, col)


static func _cylinder(st: SurfaceTool, a: Vector3, b: Vector3, r: float, sides: int,
		col: Color) -> void:
	var dir: Vector3 = (b - a).normalized()
	if dir.length_squared() < 0.0001:
		return
	var up: Vector3 = Vector3.UP
	if absf(dir.dot(up)) > 0.99:
		up = Vector3.RIGHT
	var n1: Vector3 = dir.cross(up).normalized()
	var n2: Vector3 = dir.cross(n1).normalized()
	var s: int = maxi(sides, 3)
	for k in s:
		var t0: float = TAU * float(k) / float(s)
		var t1: float = TAU * float(k + 1) / float(s)
		var o0: Vector3 = n1 * cos(t0) + n2 * sin(t0)
		var o1: Vector3 = n1 * cos(t1) + n2 * sin(t1)
		var p0: Vector3 = a + o0 * r
		var p1: Vector3 = a + o1 * r
		var q0: Vector3 = b + o0 * r
		var q1: Vector3 = b + o1 * r
		for v in [p0, q1, p1, p0, q0, q1]:
			st.set_color(col)
			st.add_vertex(v)
