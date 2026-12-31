extends RefCounted
## Procedural low-poly ship meshes: one readable silhouette per ship class.
##
## Every colour is baked into vertices (the hull material uses
## vertex_color_use_as_albedo = true), so this file never builds a material for a mesh.
##
## build() is pure, deterministic and cached. The cache key carries length, beam, mast
## count, class, requested cannon count, flag colour and the sail damage quantised to
## 1/20 steps, so two equal ships share one ArrayMesh and two different ships never do.
##
## The returned dictionary keeps every key main.gd already reads:
##   hull: ArrayMesh          sails: ArrayMesh        flag: ArrayMesh (empty when no flag)
##   masts: Array             mast_top: Vector3       deck_y: float     draft: float
##   length: float            beam: float
## plus wave-4 keys:
##   class: String            sail_kind: "lug"|"gaff"|"square"
##   castle_h: float          forecastle_h: float     gunports_per_side: int   cannons: int
##   verts: int  tris: int    measured over hull + sails + flag from the committed meshes
##   hull_verts, hull_tris, sail_verts, sail_tris, flag_verts, flag_tris
##
## No autoloads, no class_name, no print, no global RNG.

const BARREL_OUT := 0.35
const MAX_PORTS := 9
const MIN_PORTS := 2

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

# --- class silhouettes --------------------------------------------------------
## masts      masts the class carries (the masts argument wins only when it is larger)
## sail       lug (triangular, fore-and-aft) | gaff (fore-and-aft quad) | square
## per_mast   square sails stacked on each mast
## castle     stern castle height as a fraction of L (0 for the small craft)
## forecastle raised bow deck as a fraction of L
## draft      metres below the waterline, as a fraction of L
## freeboard  deck height above the waterline, as a fraction of L
## mast_h     tallest mast height above the deck, as a fraction of L
const CLASSES := {
	"skiff": {
		"masts": 1, "sail": "lug", "per_mast": 1, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.115, "freeboard": 0.090, "rail": 0.020, "mast_h": 0.92,
		"bow": 0.90, "transom": 0.50, "copper": false,
	},
	"fisher": {
		"masts": 1, "sail": "lug", "per_mast": 1, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.125, "freeboard": 0.095, "rail": 0.021, "mast_h": 0.95,
		"bow": 0.92, "transom": 0.56, "copper": false,
	},
	"sloop": {
		"masts": 1, "sail": "gaff", "per_mast": 1, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.130, "freeboard": 0.100, "rail": 0.022, "mast_h": 0.98,
		"bow": 0.95, "transom": 0.52, "copper": false,
	},
	"brig": {
		"masts": 2, "sail": "square", "per_mast": 2, "castle": 0.0, "forecastle": 0.0,
		"draft": 0.140, "freeboard": 0.105, "rail": 0.022, "mast_h": 0.86,
		"bow": 1.00, "transom": 0.55, "copper": false,
	},
	"galleon": {
		"masts": 3, "sail": "square", "per_mast": 3, "castle": 0.055, "forecastle": 0.042,
		"draft": 0.155, "freeboard": 0.115, "rail": 0.022, "mast_h": 0.82,
		"bow": 1.05, "transom": 0.62, "copper": true,
	},
	"frigate": {
		"masts": 3, "sail": "square", "per_mast": 3, "castle": 0.036, "forecastle": 0.030,
		"draft": 0.145, "freeboard": 0.110, "rail": 0.020, "mast_h": 0.88,
		"bow": 1.00, "transom": 0.58, "copper": true,
	},
	"line": {
		"masts": 3, "sail": "square", "per_mast": 3, "castle": 0.050, "forecastle": 0.040,
		"draft": 0.160, "freeboard": 0.118, "rail": 0.024, "mast_h": 0.84,
		"bow": 1.02, "transom": 0.64, "copper": true,
	},
	"flagship": {
		"masts": 4, "sail": "square", "per_mast": 3, "castle": 0.060, "forecastle": 0.046,
		"draft": 0.165, "freeboard": 0.122, "rail": 0.026, "mast_h": 0.80,
		"bow": 1.00, "transom": 0.66, "copper": true,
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

## Brace angle for fore-and-aft cloth, degrees off the centreline.
const BRACE_DEG := 26.0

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
	var hw: float = half_beam(B, L, ports, float(prof["transom"]), float(prof["bow"]))
	var castle_h: float = L * float(prof["castle"])
	var fore_h: float = L * float(prof["forecastle"])
	var ns: int = clampi(int(round(L / 3.6)), 8, 20)
	var np: int = 8 if L >= 14.0 else 6
	var layout: Array = mast_layout(L, n_masts, prof)
	var kind: String = String(prof["sail"])
	var plan: Array = sail_plan(L, B, deck_y, layout, kind, prof)

	var mast_top := Vector3.ZERO
	for m in layout:
		var top := Vector3(float(m["x"]), deck_y + float(m["h"]), 0.0)
		if top.y > mast_top.y:
			mast_top = top

	# ---- hull ------------------------------------------------------------
	var hull_st := SurfaceTool.new()
	hull_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_shell(hull_st, L, hw, deck_y, draft, ns, np, prof)
	_build_deck(hull_st, L, hw, deck_y, ns, prof)
	_build_rails(hull_st, L, hw, deck_y, ns, prof)
	_build_gunports(hull_st, L, hw, deck_y, ports, prof)
	_build_transom(hull_st, L, hw, deck_y, draft, np, prof)
	if castle_h > 0.0:
		_build_castle(hull_st, L, hw, deck_y, -0.5 * L, -0.5 * L + 0.34 * L, castle_h, prof, true)
		_build_castle(hull_st, L, hw, deck_y, 0.30 * L, 0.5 * L, fore_h, prof, false)
	_build_spars(hull_st, L, deck_y, draft, layout, plan)
	hull_st.generate_normals()
	var hull_mesh: ArrayMesh = hull_st.commit()

	# ---- sail cloth ------------------------------------------------------
	var sail_mesh: ArrayMesh = _build_cloth(plan, hp_q)
	var flag_mesh: ArrayMesh = _build_flag(L, mast_top, flag_colour)

	var hull_stats: Array = mesh_stats(hull_mesh)
	var sail_stats: Array = mesh_stats(sail_mesh)
	var flag_stats: Array = mesh_stats(flag_mesh)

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


## Half of the hull's moulded beam. Gun barrels stick out BARREL_OUT past the port sill, so
## the moulded beam is pulled in far enough that the widest vertex of the finished mesh
## (barrel tips included) lands on the def beam: the widest gunport sits at the plan factor
## `p`, so the moulded half-beam is (B/2 - BARREL_OUT) / (0.98 p). Large hulls keep about
## 96 % of the beam, small craft about 87 %, so the silhouette still reads as the def beam.
static func half_beam(B: float, L: float, ports: int, transom: float, bow: float) -> float:
	var span: float = 0.62 * L
	var step: float = span / float(maxi(ports - 1, 1))
	var p: float = 0.0
	for i in ports:
		var x: float = -span * 0.5 + step * float(i)
		var t: float = clampf(x / L + 0.5, 0.0, 1.0)
		p = maxf(p, plan_w(t, bow, transom))
	p = maxf(p, 0.30)
	return clampf((B * 0.5 - BARREL_OUT) / (0.98 * p), B * 0.40, B * 0.5)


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

static func _station(t: float, L: float, hw_max: float, deck_y: float, draft: float, np: int,
		prof: Dictionary) -> Array:
	var x: float = (t - 0.5) * L
	var hw: float = hw_max * plan_w(t, float(prof["bow"]), float(prof["transom"]))
	var out: Array = []
	for j in np + 1:
		var u: float = float(j) / float(np)
		var th: float = PI * u
		var z: float = hw * cos(th)
		var y: float = deck_y - (deck_y + draft) * pow(sin(th), 1.30)
		out.append(Vector3(x, y, z))
	return out


static func _build_shell(st: SurfaceTool, L: float, hw: float, deck_y: float, draft: float,
		ns: int, np: int, prof: Dictionary) -> void:
	var copper: bool = bool(prof["copper"])
	var keel := Vector3(0.0, -draft * 0.25, 0.0)
	var rings: Array = []
	for i in ns + 1:
		rings.append(_station(float(i) / float(ns), L, hw, deck_y, draft, np, prof))
	for i in ns:
		var ra: Array = rings[i]
		var rb: Array = rings[i + 1]
		for j in np:
			var a: Vector3 = ra[j]
			var b: Vector3 = rb[j]
			var c: Vector3 = rb[j + 1]
			var d: Vector3 = ra[j + 1]
			var ybar: float = (a.y + b.y + c.y + d.y) * 0.25
			var col: Color = C_HULL
			if j == 0 or j == np - 1:
				col = C_WALE
			elif copper and ybar < -draft * 0.45:
				col = C_COPPER
			elif j <= 2 or j >= np - 3:
				col = C_HULL_LIGHT
			else:
				col = C_HULL_DARK
			var mid: Vector3 = (a + b + c + d) * 0.25
			_quad_n(st, a, b, c, d, col, mid - keel)


static func _build_deck(st: SurfaceTool, L: float, hw: float, deck_y: float, ns: int,
		prof: Dictionary) -> void:
	var bow: float = float(prof["bow"])
	var transom: float = float(prof["transom"])
	for i in ns:
		var t0: float = float(i) / float(ns)
		var t1: float = float(i + 1) / float(ns)
		var w0: float = hw * plan_w(t0, bow, transom) * 0.90
		var w1: float = hw * plan_w(t1, bow, transom) * 0.90
		var x0: float = (t0 - 0.5) * L
		var x1: float = (t1 - 0.5) * L
		var a := Vector3(x0, deck_y, -w0)
		var b := Vector3(x1, deck_y, -w1)
		var c := Vector3(x1, deck_y, w1)
		var d := Vector3(x0, deck_y, w0)
		var col: Color = C_DECK if i % 3 != 0 else C_DECK_DARK
		_quad_n(st, a, b, c, d, col, Vector3.UP)


static func _build_rails(st: SurfaceTool, L: float, hw: float, deck_y: float, ns: int,
		prof: Dictionary) -> void:
	var bow: float = float(prof["bow"])
	var transom: float = float(prof["transom"])
	var rh: float = L * float(prof["rail"])
	var steps: int = maxi(int(round(float(ns) * 0.6)), 6)
	for side in [-1.0, 1.0]:
		for i in steps:
			var t0: float = float(i) / float(steps)
			var t1: float = float(i + 1) / float(steps)
			var w0: float = hw * plan_w(t0, bow, transom) * 0.94
			var w1: float = hw * plan_w(t1, bow, transom) * 0.94
			var x0: float = (t0 - 0.5) * L
			var x1: float = (t1 - 0.5) * L
			var a := Vector3(x0, deck_y, side * w0)
			var b := Vector3(x1, deck_y, side * w1)
			var c := Vector3(x1, deck_y + rh, side * w1)
			var d := Vector3(x0, deck_y + rh, side * w0)
			var want := Vector3(0.0, 0.25, side).normalized()
			_quad_n(st, a, b, c, d, C_WALE, want)


static func _build_gunports(st: SurfaceTool, L: float, hw: float, deck_y: float, ports: int,
		prof: Dictionary) -> void:
	var y: float = deck_y * 0.45
	var span: float = 0.62 * L
	var spacing: float = span / float(maxi(ports - 1, 1))
	var pw: float = minf(spacing * 0.55, L * 0.05)
	var ph: float = maxf(deck_y * 0.26, 0.14)
	var r: float = clampf(L * 0.010, 0.05, 0.30)
	var bow: float = float(prof["bow"])
	var transom: float = float(prof["transom"])
	for i in ports:
		var x: float = -span * 0.5 + spacing * float(i)
		var t: float = clampf(x / L + 0.5, 0.0, 1.0)
		var hw_here: float = hw * plan_w(t, bow, transom)
		for side in [-1.0, 1.0]:
			var z: float = side * hw_here * 0.98
			var u := Vector3(-side, 0.0, 0.0)
			var v := Vector3(0.0, 1.0, 0.0)
			_face(st, Vector3(x, y, z), u, v, pw, ph, C_GUNPORT)
			var a := Vector3(x, y, z)
			var b := Vector3(x, y, z + side * BARREL_OUT)
			_cylinder(st, a, b, r, 4, C_IRON)


static func _build_transom(st: SurfaceTool, L: float, hw: float, deck_y: float, draft: float,
		np: int, prof: Dictionary) -> void:
	var ring: Array = _station(0.0, L, hw, deck_y, draft, np, prof)
	var centre := Vector3(-0.5 * L, deck_y * 0.30, 0.0)
	for j in np:
		var a: Vector3 = ring[j]
		var b: Vector3 = ring[j + 1]
		_tri_n(st, centre, a, b, C_CASTLE, Vector3(-1.0, 0.0, 0.0))
	# stern gallery band, a light strip just under the taffrail
	var top_y: float = deck_y
	var gal_h: float = maxf(deck_y * 0.16, 0.08)
	var w: float = hw * plan_w(0.0, float(prof["bow"]), float(prof["transom"])) * 0.72
	_face(st, Vector3(-0.5 * L - 0.02, top_y - gal_h, 0.0), Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, 0.0, 1.0), gal_h * 1.25, w * 2.0, C_GALLERY)


static func _build_castle(st: SurfaceTool, L: float, hw: float, deck_y: float, x0: float,
		x1: float, h: float, prof: Dictionary, stern: bool) -> void:
	if h <= 0.0:
		return
	var bow: float = float(prof["bow"])
	var transom: float = float(prof["transom"])
	var steps: int = 3
	var y0: float = deck_y
	var y1: float = deck_y + h
	for side in [-1.0, 1.0]:
		var want := Vector3(0.0, 0.2, side).normalized()
		for i in steps:
			var ta: float = lerpf(x0, x1, float(i) / float(steps))
			var tb: float = lerpf(x0, x1, float(i + 1) / float(steps))
			var wa: float = hw * plan_w(ta / L + 0.5, bow, transom) * 0.93
			var wb: float = hw * plan_w(tb / L + 0.5, bow, transom) * 0.93
			var a := Vector3(ta, y0, side * wa)
			var b := Vector3(tb, y0, side * wb)
			var c := Vector3(tb, y1, side * wb)
			var d := Vector3(ta, y1, side * wa)
			_quad_n(st, a, b, c, d, C_CASTLE, want)
	# roof / raised deck
	for i in steps:
		var ta: float = lerpf(x0, x1, float(i) / float(steps))
		var tb: float = lerpf(x0, x1, float(i + 1) / float(steps))
		var wa: float = hw * plan_w(ta / L + 0.5, bow, transom) * 0.93
		var wb: float = hw * plan_w(tb / L + 0.5, bow, transom) * 0.93
		var a := Vector3(ta, y1, -wa)
		var b := Vector3(tb, y1, -wb)
		var c := Vector3(tb, y1, wb)
		var d := Vector3(ta, y1, wa)
		_quad_n(st, a, b, c, d, C_DECK, Vector3.UP)
	# window / gallery band along the top of the wall
	for i in steps:
		var ta: float = lerpf(x0, x1, float(i) / float(steps))
		var tb: float = lerpf(x0, x1, float(i + 1) / float(steps))
		var wa: float = hw * plan_w(ta / L + 0.5, bow, transom) * 0.93
		var wb: float = hw * plan_w(tb / L + 0.5, bow, transom) * 0.93
		for side in [-1.0, 1.0]:
			var band_h: float = h * 0.22
			var ylo: float = y1 - band_h * 1.35
			var a := Vector3(ta, ylo, side * wa * 1.002)
			var b := Vector3(tb, ylo, side * wb * 1.002)
			var c := Vector3(tb, ylo + band_h, side * wb * 1.002)
			var d := Vector3(ta, ylo + band_h, side * wa * 1.002)
			_quad_n(st, a, b, c, d, C_GALLERY, Vector3(0.0, 0.2, side).normalized())
	# front (or aft) bulkhead closes the block
	var t_edge: float = x1 if stern else x0
	var w_edge: float = hw * plan_w(t_edge / L + 0.5, bow, transom) * 0.93
	# the stored normal is -(u x v), so the axes swap to face fore / aft
	var bu := Vector3(0.0, 0.0, 1.0)
	var bv := Vector3(0.0, 1.0, 0.0)
	var bw: float = w_edge * 2.0
	var bh: float = h
	if not stern:
		bu = Vector3(0.0, 1.0, 0.0)
		bv = Vector3(0.0, 0.0, 1.0)
		bw = h
		bh = w_edge * 2.0
	_face(st, Vector3(t_edge, (y0 + y1) * 0.5, 0.0), bu, bv, bw, bh, C_CASTLE)


static func _build_spars(st: SurfaceTool, L: float, deck_y: float, draft: float, layout: Array,
		plan: Array) -> void:
	for m in layout:
		var mx: float = float(m["x"])
		var top: float = deck_y + float(m["h"])
		_cylinder(st, Vector3(mx, deck_y - draft * 0.20, 0.0), Vector3(mx, top, 0.0),
			clampf(L * 0.011, 0.035, 0.22), 5, C_MAST)
	# one spar per sail: yard/gaff along the head for a quad, boom along the foot for a lug
	for item in plan:
		var sp: Dictionary = item
		var ends: Array = sp["spar"]
		var a: Vector3 = ends[0]
		var b: Vector3 = ends[1]
		if a.distance_to(b) < 0.01:
			continue
		_cylinder(st, a, b, clampf(L * 0.007, 0.028, 0.16), 4, C_MAST)
	# bowsprit
	var bs0 := Vector3(0.46 * L, deck_y + L * 0.02, 0.0)
	var bs1 := Vector3(0.53 * L, deck_y + L * 0.07, 0.0)
	_cylinder(st, bs0, bs1, clampf(L * 0.010, 0.03, 0.20), 4, C_MAST)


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
				var yb: float = deck_y + h * (0.24 + 0.235 * float(k))
				var yt: float = yb + h * 0.185
				var hb: float = B * 0.47 * fore * (1.0 - 0.10 * float(k))
				var ht: float = hb * 0.94
				var x: float = mx + L * 0.045
				out.append({
					"kind": "quad",
					"pts": [Vector3(x, yb, -hb), Vector3(x, yb, hb),
						Vector3(x, yt, ht), Vector3(x, yt, -ht)],
					"nx": 2, "ny": 2, "billow": L * 0.030,
					"billow_dir": Vector3(1.0, 0.0, 0.0),
					"spar": [Vector3(mx, yt, -ht), Vector3(mx, yt, ht)],
					"si": out.size(), "tier": k + mi,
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
					"nx": 2, "ny": 2, "billow": L * 0.026,
					"billow_dir": Vector3(0.0, 0.0, 1.0),
					"spar": [Vector3(mx - 0.34 * L, deck_y + h * 0.74, 0.0),
						Vector3(mx + 0.01 * L, deck_y + h * 0.30, 0.0)],
					"si": out.size(), "tier": mi, "mx": mx,
				})
			else:
				out.append({
					"kind": "tri",
					"pts": [aft, apex, fwd],
					"nx": 1, "ny": 3, "billow": L * 0.030,
					"billow_dir": Vector3(0.0, 0.0, 1.0),
					"spar": [aft, fwd],
					"si": out.size(), "tier": mi, "mx": mx,
				})
	# jib: a small triangle from the bowsprit head up to the foremast
	if n > 0:
		var fore_top: float = deck_y + float(layout[n - 1]["h"]) * (0.60 if kind == "square" else 0.80)
		var tack := Vector3(0.50 * L, deck_y + L * 0.055, 0.0)
		var jib_apex := Vector3(float(layout[n - 1]["x"]), fore_top, 0.0)
		var clew := Vector3(float(layout[n - 1]["x"]) + 0.10 * L, deck_y + L * 0.01, 0.0)
		out.append({
			"kind": "tri",
			"pts": [tack, jib_apex, clew],
			"nx": 1, "ny": 2, "billow": L * 0.016,
			"billow_dir": Vector3(0.0, 0.0, 1.0),
			"spar": [tack, jib_apex],
			"si": out.size(), "tier": n + 1,
		})
	# Fore-and-aft cloth hangs in the x-y plane, so from astern — the view the
	# top-down camera has whenever a ship runs north or south — the whole rig
	# collapses onto a 2 px line and the ship reads as a brown dot. A working lug
	# is braced to the wind, so the yard and the cloth are trimmed ~26 deg off the
	# centreline; the sail then keeps real area from every heading while still
	# being a fore-and-aft rig up close. Square sails (normal along the hull) are
	# already face-on from astern and stay untouched.
	for item in out:
		var p: Dictionary = item
		if not p.has("mx"):
			continue
		var mx2: float = float(p["mx"])
		p["pts"] = _brace_pts(p["pts"], mx2)
		p["spar"] = _brace_pts(p["spar"], mx2)
	return out


## Rotate a list of points about the vertical axis through (mx, *, 0) by the
## brace angle. Physical, not cosmetic: the pivot is the mast, so the boom swings
## outboard while the head of the sail stays on the yard.
static func _brace_pts(pts: Array, mx: float) -> Array:
	var ang: float = deg_to_rad(BRACE_DEG)
	var basis := Basis(Vector3.UP, ang)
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
		var si: int = int(sp["si"])
		if String(sp["kind"]) == "quad":
			_cloth_quad(st, pts[0], pts[1], pts[2], pts[3], int(sp["nx"]), int(sp["ny"]),
				dir * amt, si, hp_q, col_a, col_b)
		else:
			_cloth_tri(st, pts[0], pts[1], pts[2], int(sp["ny"]), dir * amt, si, hp_q,
				col_a, col_b)
	st.generate_normals()
	return st.commit()


static func _belly(u: float, v: float) -> float:
	return sin(PI * clampf(v, 0.0, 1.0)) * (1.0 - pow(2.0 * u - 1.0, 2.0))


static func _bilerp(bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3, u: float,
		v: float) -> Vector3:
	var bot: Vector3 = bl.lerp(br, u)
	var top: Vector3 = tl.lerp(tr, u)
	return bot.lerp(top, v)


static func _cloth_quad(st: SurfaceTool, bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3,
		nx: int, ny: int, billow: Vector3, si: int, hp_q: int, col_a: Color, col_b: Color) -> void:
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
		var col: Color = col_a.lerp(col_b, clampf(v0 * 0.8 + 0.1, 0.0, 1.0))
		_quad_n(st, p00, p10, p11, p01, col, billow)


static func _cloth_tri(st: SurfaceTool, aft: Vector3, apex: Vector3, fwd: Vector3, ny: int,
		billow: Vector3, si: int, hp_q: int, col_a: Color, col_b: Color) -> void:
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
		var l0: Vector3 = aft.lerp(apex, t0)
		var r0: Vector3 = fwd.lerp(apex, t0)
		var l1: Vector3 = aft.lerp(apex, t1)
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
