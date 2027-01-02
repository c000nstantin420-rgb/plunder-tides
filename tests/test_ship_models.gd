extends SceneTree
## Model tests for the wave-12 ship meshes (scripts/render/ship_mesh.gd).
##
## Everything here is measured from the committed ArrayMeshes: vertex positions and baked
## vertex colours, per-class AABBs, the wale band, the sheer line, the topsides tumblehome,
## rudder / stem / bowsprit extents, gunport boxes and lids, shroud / ratline / stay ribbon
## counts and their projected width at the gameplay camera (120 m, 38 deg, 1280x800), plus
## the sail grids. The build()'s own "parts" dictionary is only used as a cross-check.
##
## Run: godot --headless --path . --script tests/test_ship_models.gd

const ShipMesh = preload("res://scripts/render/ship_mesh.gd")

## cls, def length, def beam, def masts, expected shrouds per mast side, expected ratlines
const SHIPS := [
	{"cls": "skiff", "L": 7.5, "B": 2.6, "m": 1},
	{"cls": "fisher", "L": 9.0, "B": 3.0, "m": 1},
	{"cls": "sloop", "L": 16.0, "B": 4.6, "m": 1},
	{"cls": "brig", "L": 26.0, "B": 7.2, "m": 2},
	{"cls": "galleon", "L": 40.0, "B": 10.5, "m": 3},
	{"cls": "frigate", "L": 46.0, "B": 12.2, "m": 3},
	{"cls": "line", "L": 62.0, "B": 16.4, "m": 3},
	{"cls": "flagship", "L": 78.0, "B": 20.5, "m": 4},
]

## Triangle budgets per class: the point of the wave was detail, but the whole ship still
## has to stay a low-poly prop (the skiff and the ship of the line gates are the hard ones).
const TRI_BUDGET := {
	"skiff": 700, "fisher": 700, "sloop": 900, "brig": 1200,
	"galleon": 1700, "frigate": 1750, "line": 1950, "flagship": 2100,
}
const SKIFF_MAX_TRIS := 4000
const SHIP_MAX_TRIS := 22000

## Gameplay camera: scripts/render/camera_rig.gd (pitch 56, dist 120, fov 38) and the
## 1280x800 viewport from project.godot.
const CAM_DIST := 120.0
const CAM_FOV := 38.0
const CAM_W := 1280.0
const CAM_H := 800.0
const CAM_PITCH := 56.0

var passes: int = 0
var fails: int = 0
var built: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func near(a: float, b: float, tol: float) -> bool:
	return absf(a - b) <= tol


# ------------------------------------------------------------------ mesh probing

func verts_of(mesh: ArrayMesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	return (mesh.surface_get_arrays(0) as Array)[Mesh.ARRAY_VERTEX]


func cols_of(mesh: ArrayMesh) -> PackedColorArray:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedColorArray()
	return (mesh.surface_get_arrays(0) as Array)[Mesh.ARRAY_COLOR]


func tris_of(mesh: ArrayMesh) -> int:
	if mesh == null or mesh.get_surface_count() == 0:
		return 0
	return int(verts_of(mesh).size() / 3)


func aabb_of(pts: Array) -> AABB:
	if pts.is_empty():
		return AABB()
	var mn: Vector3 = pts[0]
	var mx: Vector3 = pts[0]
	for v in pts:
		var p: Vector3 = v
		mn.x = minf(mn.x, p.x)
		mn.y = minf(mn.y, p.y)
		mn.z = minf(mn.z, p.z)
		mx.x = maxf(mx.x, p.x)
		mx.y = maxf(mx.y, p.y)
		mx.z = maxf(mx.z, p.z)
	return AABB(mn, mx - mn)


## Vertices baked in one colour (the palette is separated by more than the 0.02 tolerance).
func pick(mesh: ArrayMesh, col: Color, tol: float = 0.018) -> Array:
	var vs: PackedVector3Array = verts_of(mesh)
	var cs: PackedColorArray = cols_of(mesh)
	var out: Array = []
	for i in mini(vs.size(), cs.size()):
		var c: Color = cs[i]
		if near(c.r, col.r, tol) and near(c.g, col.g, tol) and near(c.b, col.b, tol):
			out.append(vs[i])
	return out


## Unique x values, so a gunport box counts as one port however many jambs it has.
func unique_xs(pts: Array) -> Array:
	var seen: Array = []
	for v in pts:
		var x: float = (v as Vector3).x
		if not seen.has(x):
			seen.append(x)
	seen.sort()
	return seen


func min_y(pts: Array) -> float:
	var m: float = INF
	for v in pts:
		m = minf(m, (v as Vector3).y)
	return m


func max_y(pts: Array) -> float:
	var m: float = -INF
	for v in pts:
		m = maxf(m, (v as Vector3).y)
	return m


func max_abs_z(pts: Array) -> float:
	var m: float = 0.0
	for v in pts:
		m = maxf(m, absf((v as Vector3).z))
	return m


func span_x(pts: Array) -> float:
	var box: AABB = aabb_of(pts)
	return box.size.x


# --------------------------------------------------------------- camera projection

func cam_axes() -> Array:
	var pitch: float = deg_to_rad(CAM_PITCH)
	var eye := Vector3(0.0, sin(pitch) * CAM_DIST, cos(pitch) * CAM_DIST)
	var az: Vector3 = eye.normalized()
	var ax: Vector3 = Vector3.UP.cross(az).normalized()
	var ay: Vector3 = az.cross(ax)
	return [eye, ax, ay, az]


func project(p: Vector3, cam: Array) -> Vector2:
	var eye: Vector3 = cam[0]
	var ax: Vector3 = cam[1]
	var ay: Vector3 = cam[2]
	var az: Vector3 = cam[3]
	var v: Vector3 = p - eye
	var depth: float = -v.dot(az)
	if depth <= 0.05:
		return Vector2(-1e9, -1e9)
	var t: float = tan(deg_to_rad(CAM_FOV) * 0.5)
	var ndc_y: float = (v.dot(ay) / depth) / t
	var ndc_x: float = (v.dot(ax) / depth) / (t * (CAM_W / CAM_H))
	return Vector2((ndc_x * 0.5 + 0.5) * CAM_W, (0.5 - ndc_y * 0.5) * CAM_H)


func poly_area(pts: Array) -> float:
	var a: float = 0.0
	for i in range(1, pts.size() - 1):
		var p0: Vector2 = pts[0]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		a += absf((p1 - p0).cross(p2 - p0)) * 0.5
	return a


## Ribbons are emitted as quads (six vertices, corners at 0, 1, 2 and 5). The projected
## width is the projected area over the longest projected edge, which is the honest
## "how many pixels wide is this line" number for a foreshortened ribbon.
func ribbon_widths(pts: Array, cam: Array) -> Array:
	var out: Array = []
	var i: int = 0
	while i + 5 < pts.size():
		var corners: Array = [pts[i], pts[i + 1], pts[i + 2], pts[i + 5]]
		var proj: Array = []
		for c in corners:
			proj.append(project(c, cam))
		var longest: float = 0.0
		for a in 4:
			for b in range(a + 1, 4):
				longest = maxf(longest, (proj[a] as Vector2).distance_to(proj[b]))
		var area: float = poly_area(proj)
		if longest > 0.001:
			out.append(area / longest)
		i += 6
	return out


# ------------------------------------------------------------------------- run

func _run() -> void:
	var t_all: int = Time.get_ticks_usec()
	ShipMesh.clear_cache()
	for s in SHIPS:
		built[s["cls"]] = ShipMesh.build(float(s["L"]), float(s["B"]), int(s["m"]),
			{"class": s["cls"]})

	_test_scale()
	_test_sheer()
	_test_tumblehome()
	_test_wale()
	_test_appendages()
	_test_gunports()
	_test_rigging()
	_test_furniture()
	_test_sails()
	_test_sail_read()
	_test_budget()
	_test_no_degenerate()
	_test_determinism()

	var ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("MEASURE build_all_models_ms=%.0f" % ms)
	ok(ms < 5000.0, "whole model suite builds in under 5 s", "%.0f ms" % ms)
	print("RESULT passes=%d fails=%d  (%.0f ms)" % [passes, fails, ms])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------- scale honesty

func _test_scale() -> void:
	var prev: float = -1.0
	for s in SHIPS:
		var cls: String = s["cls"]
		var L: float = float(s["L"])
		var B: float = float(s["B"])
		var b: Dictionary = built[cls]
		var box: AABB = aabb_of(verts_of(b["hull"]))
		var err: float = absf(box.size.x - L) / L
		ok(err <= 0.02, "%s hull AABB length matches the def within 2 %%" % cls,
			"%.3f vs %.3f (%.2f %%)" % [box.size.x, L, err * 100.0])
		ok(absf(box.size.z - B) / B <= 0.08, "%s hull AABB width stays within 8 %% of the beam" % cls,
			"%.3f vs %.3f" % [box.size.z, B])
		# the length budget is spent on the rudder aft and the bowsprit forward
		var rudder: Array = pick(b["hull"], ShipMesh.C_RUDDER)
		var bowsprit: Array = pick(b["hull"], ShipMesh.C_BOWSPRIT)
		ok(near(aabb_of(rudder).position.x, -0.5 * L, 0.01 * L),
			"%s rudder trailing edge is the aft extreme" % cls,
			"%.3f vs %.3f" % [aabb_of(rudder).position.x, -0.5 * L])
		ok(near(aabb_of(bowsprit).end.x, 0.5 * L, 0.01 * L),
			"%s bowsprit tip is the fore extreme" % cls,
			"%.3f vs %.3f" % [aabb_of(bowsprit).end.x, 0.5 * L])
		prev = L


# --------------------------------------------------------------- sheer line

func _test_sheer() -> void:
	for s in SHIPS:
		var cls: String = s["cls"]
		var L: float = float(s["L"])
		var b: Dictionary = built[cls]
		var parts: Dictionary = b["parts"]
		var rail: Array = pick(b["hull"], ShipMesh.C_RAIL)
		ok(rail.size() > 0, "%s has a sheer rail to measure" % cls, str(rail.size()))
		if rail.is_empty():
			continue
		var bow_top: float = -INF
		var stern_top: float = -INF
		var mid_top: float = -INF
		for v in rail:
			var p: Vector3 = v
			if p.x > 0.36 * L:
				bow_top = maxf(bow_top, p.y)
			elif p.x < -0.36 * L:
				stern_top = maxf(stern_top, p.y)
			elif absf(p.x) < 0.10 * L:
				mid_top = maxf(mid_top, p.y)
		var rise_bow: float = bow_top - mid_top
		var rise_stern: float = stern_top - mid_top
		ok(rise_bow > 0.5 * float(parts["sheer_bow"]),
			"%s sheer rises toward the bow" % cls,
			"%.3f (parts %.3f)" % [rise_bow, parts["sheer_bow"]])
		ok(rise_stern > 0.5 * float(parts["sheer_stern"]),
			"%s sheer rises toward the stern" % cls,
			"%.3f (parts %.3f)" % [rise_stern, parts["sheer_stern"]])
		ok(near(rise_bow, float(parts["sheer_bow"]), 0.25 * float(parts["sheer_bow"]) + 0.01),
			"%s bow sheer rise matches the declared one" % cls,
			"%.3f vs %.3f" % [rise_bow, parts["sheer_bow"]])
		ok(near(rise_stern, float(parts["sheer_stern"]), 0.25 * float(parts["sheer_stern"]) + 0.01),
			"%s stern sheer rise matches the declared one" % cls,
			"%.3f vs %.3f" % [rise_stern, parts["sheer_stern"]])
		# the deck itself follows the sheer: deck planks at the bow sit above the waist
		var deck_pts: Array = pick(b["hull"], ShipMesh.C_DECK)
		var deck_top: float = max_y(deck_pts)
		ok(deck_top > float(b["deck_y"]) + 0.3 * float(parts["sheer_bow"]),
			"%s deck line is sheered, not flat" % cls,
			"%.3f above deck_y %.3f" % [deck_top, b["deck_y"]])


# ---------------------------------------------------------------- tumblehome

func _test_tumblehome() -> void:
	var shell: Array = [ShipMesh.C_HULL, ShipMesh.C_HULL_DARK, ShipMesh.C_HULL_LIGHT,
		ShipMesh.C_COPPER, ShipMesh.C_WALE]
	for s in SHIPS:
		var cls: String = s["cls"]
		var b: Dictionary = built[cls]
		var parts: Dictionary = b["parts"]
		var vs: PackedVector3Array = verts_of(b["hull"])
		var cs: PackedColorArray = cols_of(b["hull"])
		var z_rail: float = 0.0
		var z_all: float = 0.0
		var deck_y: float = float(b["deck_y"])
		for i in mini(vs.size(), cs.size()):
			var is_shell: bool = false
			for sc in shell:
				if near(cs[i].r, sc.r, 0.012) and near(cs[i].g, sc.g, 0.012) \
						and near(cs[i].b, sc.b, 0.012):
					is_shell = true
					break
			if not is_shell:
				continue
			z_all = maxf(z_all, absf(vs[i].z))
			if vs[i].y > 0.90 * deck_y:
				z_rail = maxf(z_rail, absf(vs[i].z))
		ok(z_rail > 0.0 and z_all > 0.0, "%s topsides are measurable" % cls)
		if z_all <= 0.0:
			continue
		var ratio: float = z_rail / z_all
		ok(ratio < 0.97, "%s sides tumble home above the wale" % cls,
			"rail %.3f of max beam (ratio %.3f)" % [z_rail, ratio])
		ok(near(ratio, 1.0 - float(parts["tumblehome"]), 0.03),
			"%s tumblehome measures as declared" % cls,
			"%.3f vs %.3f" % [ratio, 1.0 - float(parts["tumblehome"])])


# ---------------------------------------------------------------------- wale

func _test_wale() -> void:
	for s in SHIPS:
		var cls: String = s["cls"]
		var L: float = float(s["L"])
		var b: Dictionary = built[cls]
		var parts: Dictionary = b["parts"]
		var wale: Array = pick(b["hull"], ShipMesh.C_WALE)
		ok(wale.size() >= 12, "%s carries a wale strake" % cls, str(wale.size()))
		if wale.is_empty():
			continue
		var box: AABB = aabb_of(wale)
		ok(box.size.x >= 0.80 * float(parts["body_len"]),
			"%s wale runs the length of the hull" % cls,
			"%.2f of %.2f" % [box.size.x, parts["body_len"]])
		var deck_y: float = float(b["deck_y"])
		var want: float = float(parts["wale_y"]) * deck_y
		ok(near((box.position.y + box.size.y * 0.5), want, 0.35 * deck_y),
			"%s wale sits at the widest strake" % cls,
			"%.2f vs %.2f" % [(box.position.y + box.size.y * 0.5), want])
		ok(max_abs_z(wale) >= 0.90 * max_abs_z(pick(b["hull"], ShipMesh.C_HULL_LIGHT)),
			"%s wale is at the maximum beam" % cls,
			"%.2f vs %.2f" % [max_abs_z(wale), max_abs_z(pick(b["hull"], ShipMesh.C_HULL_LIGHT))])


# --------------------------------------------------------- gear and bowsprit

func _test_appendages() -> void:
	var prev_bow: float = -1.0
	var prev_rud: float = -1.0
	var prev_stem: float = -1.0
	for s in SHIPS:
		var cls: String = s["cls"]
		var L: float = float(s["L"])
		var b: Dictionary = built[cls]
		var parts: Dictionary = b["parts"]
		var rudder: Array = pick(b["hull"], ShipMesh.C_RUDDER)
		var stem: Array = pick(b["hull"], ShipMesh.C_STEM)
		var bowsprit: Array = pick(b["hull"], ShipMesh.C_BOWSPRIT)
		var pintle: Array = pick(b["hull"], ShipMesh.C_PINTLE)
		ok(rudder.size() >= 12, "%s has a rudder blade" % cls, str(rudder.size()))
		ok(pintle.size() >= 6, "%s has pintles on the rudder head" % cls, str(pintle.size()))
		ok(stem.size() >= 8, "%s has a stem post" % cls, str(stem.size()))
		ok(bowsprit.size() >= 8, "%s has a bowsprit" % cls, str(bowsprit.size()))
		var r_h: float = aabb_of(rudder).size.y
		var s_h: float = aabb_of(stem).size.y
		var b_len: float = aabb_of(bowsprit).size.x
		ok(near(r_h, float(parts["rudder_h"]), 0.15 * float(parts["rudder_h"]) + 0.01),
			"%s rudder height is real" % cls, "%.2f vs %.2f" % [r_h, parts["rudder_h"]])
		ok(near(s_h, float(parts["stem_h"]), 0.15 * float(parts["stem_h"]) + 0.01),
			"%s stem height is real" % cls, "%.2f vs %.2f" % [s_h, parts["stem_h"]])
		ok(absf(b_len - float(parts["bowsprit_over"])) < 0.12 * L + 0.2,
			"%s bowsprit overhang matches the length budget" % cls,
			"%.2f vs %.2f" % [b_len, parts["bowsprit_over"]])
		ok(aabb_of(stem).position.x > 0.30 * L, "%s stem stands at the bow" % cls,
			"%.2f" % aabb_of(stem).position.x)
		# every one of them scales with the hull
		ok(b_len > prev_bow, "%s bowsprit is longer than the class before it" % cls,
			"%.2f > %.2f" % [b_len, prev_bow])
		ok(r_h > prev_rud, "%s rudder is taller than the class before it" % cls,
			"%.2f > %.2f" % [r_h, prev_rud])
		ok(s_h > prev_stem, "%s stem is taller than the class before it" % cls,
			"%.2f > %.2f" % [s_h, prev_stem])
		prev_bow = b_len
		prev_rud = r_h
		prev_stem = s_h


# ----------------------------------------------------------------- gunports

func _test_gunports() -> void:
	for s in SHIPS:
		var cls: String = s["cls"]
		var L: float = float(s["L"])
		var b: Dictionary = built[cls]
		var parts: Dictionary = b["parts"]
		var deck_y: float = float(b["deck_y"])
		var ports: int = int(b["gunports_per_side"])
		var want_ports: int = int(parts["gunports"])
		ok(ports == want_ports, "%s gunport count is the declared one" % cls,
			"%d vs %d" % [ports, want_ports])
		var body: Array = pick(b["hull"], ShipMesh.C_GUNPORT)
		var lids: Array = pick(b["hull"], ShipMesh.C_LID)
		var barrels: Array = pick(b["hull"], ShipMesh.C_IRON)
		ok(body.size() > 0 and lids.size() > 0, "%s ports are built as boxes with lids" % cls,
			"%d / %d verts" % [body.size(), lids.size()])
		if body.is_empty():
			continue
		# two unique x per port per side, so the count is readable from the mesh
		var xs: Array = unique_xs(body)
		ok(xs.size() == 2 * ports, "%s has two x edges per gunport" % cls,
			"%d edges for %d ports" % [xs.size(), ports])
		# a real hole: the back wall sits deeper than the rim of its own port
		var groups: Dictionary = {}
		for v in body:
			var p: Vector3 = v
			var key: int = int(round(p.x * 1000.0))
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(p)
		var depths: Array = []
		for k in groups:
			var pts: Array = groups[k]
			depths.append(max_abs_z(pts) - _min_abs_z(pts))
		depths.sort()
		var depth: float = float(depths[depths.size() / 2])
		ok(depth > 0.4 * float(parts["port_depth"]),
			"%s gunports are recessed, not painted quads" % cls,
			"%.3f vs %.3f" % [depth, parts["port_depth"]])
		ok(lids.size() / 6 == ports * 2, "%s has one open lid per gunport" % cls,
			"%d lids for %d ports per side" % [lids.size() / 6, ports])
		ok(barrels.size() > 0, "%s ports still carry barrels" % cls, str(barrels.size()))
		# the port row is level with the waterline side of the hull
		ok(max_y(body) < deck_y, "%s gunports stay below the deck" % cls,
			"%.2f < %.2f" % [max_y(body), deck_y])
		ok(min_y(body) > 0.0, "%s gunports stay above the waterline" % cls,
			"%.2f" % min_y(body))
		ok(near((min_y(body) + max_y(body)) * 0.5, deck_y * 0.45, 0.02),
			"%s gunport row is level at 0.45 deck" % cls,
			"%.3f" % ((min_y(body) + max_y(body)) * 0.5))
		if cls != "skiff" and cls != "fisher":
			ok(ports >= 3, "%s carries at least three gunports a side" % cls, str(ports))
		ok(ports <= 9, "%s gunports stay inside the clamped maximum" % cls, str(ports))


func _min_abs_z(pts: Array) -> float:
	var m: float = INF
	for v in pts:
		m = minf(m, absf((v as Vector3).z))
	return m


# ------------------------------------------------------------------- rigging

func _test_rigging() -> void:
	var cam: Array = cam_axes()
	var ppu: float = ShipMesh.px_per_metre(CAM_DIST, CAM_FOV, CAM_H)
	ok(near(ppu, 9.68, 0.05), "gameplay camera scale is 9.68 px per metre", "%.2f" % ppu)
	for s in SHIPS:
		var cls: String = s["cls"]
		var L: float = float(s["L"])
		var b: Dictionary = built[cls]
		var parts: Dictionary = b["parts"]
		var masts: int = int(b["masts"].size())
		var shroud: Array = pick(b["hull"], ShipMesh.C_SHROUD)
		var ratline: Array = pick(b["hull"], ShipMesh.C_RATLINE)
		var stay: Array = pick(b["hull"], ShipMesh.C_STAY)
		var want_sh: int = int(parts["shrouds_per_side"]) * 2 * masts
		var want_ra: int = int(parts["ratlines"]) * 2 * masts
		ok(shroud.size() / 6 == want_sh, "%s carries %d shrouds per mast side" % [cls, int(parts["shrouds_per_side"])],
			"%d quads vs %d" % [shroud.size() / 6, want_sh])
		ok(ratline.size() / 6 == want_ra, "%s carries %d ratline rungs per mast side" % [cls, int(parts["ratlines"])],
			"%d quads vs %d" % [ratline.size() / 6, want_ra])
		ok(stay.size() / 6 == masts, "%s carries one stay per mast" % cls,
			"%d quads for %d masts" % [stay.size() / 6, masts])
		ok(int(parts["shrouds_per_side"]) >= 6 and int(parts["shrouds_per_side"]) <= 14,
			"%s shroud count inside 6..14" % cls, str(parts["shrouds_per_side"]))
		ok(int(parts["ratlines"]) >= 3 and int(parts["ratlines"]) <= 5,
			"%s ratline count inside 3..5" % cls, str(parts["ratlines"]))
		# every ribbon is at least a pixel wide on the gameplay screen
		var all_ribbons: Array = []
		all_ribbons.append_array(shroud)
		all_ribbons.append_array(ratline)
		all_ribbons.append_array(stay)
		var widths: Array = ribbon_widths(all_ribbons, cam)
		ok(widths.size() > 0, "%s rigging ribbons measured" % cls, str(widths.size()))
		var worst: float = INF
		for w in widths:
			worst = minf(worst, float(w))
		ok(worst >= 1.0, "%s thinnest rigging ribbon is at least 1 px at 120 m" % cls,
			"%.2f px" % worst)
		print("MEASURE %-9s rig ribbons=%d thinnest=%.2f px" % [cls, widths.size(), worst])
		# and the rig reads as a rig: the fan is at least 5 px across in both axes
		var box: Array = []
		for v in all_ribbons:
			box.append(project(v, cam))
		var pbox: AABB = _vec2_bounds(box)
		ok(minf(pbox.size.x, pbox.size.y) >= 5.0,
			"%s rigging projects to at least 5 px on screen" % cls,
			"%.1f x %.1f px" % [pbox.size.x, pbox.size.y])
		# shrouds must reach from the rail up the mast, not float in the air
		var deck_y: float = float(b["deck_y"])
		ok(min_y(shroud) < deck_y * 1.3, "%s shrouds start at the rail" % cls,
			"%.2f" % min_y(shroud))
		ok(max_y(shroud) > float(parts["body_len"]) * 0.25,
			"%s shrouds run up the mast" % cls, "%.2f" % max_y(shroud))


func _vec2_bounds(pts: Array) -> AABB:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for p in pts:
		var v: Vector2 = p
		mn.x = minf(mn.x, v.x)
		mn.y = minf(mn.y, v.y)
		mx.x = maxf(mx.x, v.x)
		mx.y = maxf(mx.y, v.y)
	return AABB(Vector3(mn.x, mn.y, 0.0), Vector3(mx.x - mn.x, mx.y - mn.y, 0.0))


# ---------------------------------------------------------- deck furniture

func _test_furniture() -> void:
	var has := func(cls: String, col: Color) -> int:
		return pick((built[cls] as Dictionary)["hull"], col).size()

	# skiff: two thwarts, one mast
	ok(has.call("skiff", ShipMesh.C_THWART) / 6 == 10,
		"skiff carries two thwarts", str(has.call("skiff", ShipMesh.C_THWART) / 6))
	ok(int(built["skiff"]["masts"].size()) == 1, "skiff carries one mast")
	# sloop: cabin, hatch, belaying pins
	ok(has.call("sloop", ShipMesh.C_CABIN) > 0, "sloop carries a cabin box",
		str(has.call("sloop", ShipMesh.C_CABIN)))
	ok(has.call("sloop", ShipMesh.C_HATCH) > 0, "sloop carries a hatch",
		str(has.call("sloop", ShipMesh.C_HATCH)))
	ok(has.call("sloop", ShipMesh.C_PIN) > 0, "sloop carries belaying pins",
		str(has.call("sloop", ShipMesh.C_PIN)))
	var pins: int = has.call("sloop", ShipMesh.C_PIN) / 18
	ok(pins >= 3 and pins <= 4, "sloop belaying pins inside 3..4", str(pins))
	# brig: two masts, hatch, capstan
	ok(int(built["brig"]["masts"].size()) == 2, "brig carries two masts")
	ok(has.call("brig", ShipMesh.C_HATCH) > 0, "brig carries a hatch",
		str(has.call("brig", ShipMesh.C_HATCH)))
	ok(has.call("brig", ShipMesh.C_CAPSTAN) > 0, "brig carries a capstan",
		str(has.call("brig", ShipMesh.C_CAPSTAN)))
	# frigate and up: three masts, quarterdeck, stanchion railing
	for cls in ["frigate", "galleon", "line"]:
		ok(int(built[cls]["masts"].size()) == 3, "%s carries three masts" % cls)
	ok(int(built["flagship"]["masts"].size()) == 4, "flagship carries four masts")
	for cls in ["frigate", "galleon", "line", "flagship"]:
		ok(has.call(cls, ShipMesh.C_QUARTERDECK) > 0, "%s has a quarterdeck" % cls,
			str(has.call(cls, ShipMesh.C_QUARTERDECK)))
		# per side: N stanchions plus a three-plank cap rail
		var quads: int = has.call(cls, ShipMesh.C_STANCHION) / 6
		var stanchions: int = quads / 2 - 3
		ok(stanchions >= 8 and stanchions <= 12, "%s railing has 8..12 stanchions a side" % cls,
			"%d from %d quads" % [stanchions, quads])
		ok(has.call(cls, ShipMesh.C_CAPSTAN) > 0, "%s carries a capstan" % cls)


# --------------------------------------------------------------------- sails

func _test_sails() -> void:
	# The sail plan is the module's own public geometry description; the mesh must be the
	# grid it describes, and the committed vertices must show the belly and the curved foot.
	for s in SHIPS:
		var cls: String = s["cls"]
		var L: float = float(s["L"])
		var b: Dictionary = built[cls]
		var prof: Dictionary = ShipMesh.CLASSES[cls]
		var layout: Array = ShipMesh.mast_layout(L, int(b["masts"].size()), prof)
		var plan: Array = ShipMesh.sail_plan(L, float(s["B"]), float(b["deck_y"]), layout,
			String(b["sail_kind"]), prof)
		var want_verts: int = 0
		var squares: int = 0
		var bad_rings: int = 0
		var bad_foot: int = 0
		var bad_belly: int = 0
		var jibs: int = 0
		for item in plan:
			var sp: Dictionary = item
			if String(sp["kind"]) == "quad":
				squares += 1
				var nx: int = int(sp["nx"])
				var ny: int = int(sp["ny"])
				want_verts += 6 * nx * ny
				if nx < 3 or ny < 2:
					bad_rings += 1
				if float(sp["foot"]) < L * 0.008:
					bad_foot += 1
				if float(sp["billow"]) < L * 0.02:
					bad_belly += 1
			else:
				want_verts += 6 * (int(sp["ny"]) - 1) + 3
				if float(sp["luff"]) > 0.0:
					jibs += 1
		var vs: PackedVector3Array = verts_of(b["sails"])
		ok(vs.size() == want_verts, "%s sail mesh is the planned grid" % cls,
			"%d verts vs %d planned" % [vs.size(), want_verts])
		ok(bad_rings == 0, "%s sails are three-ring grids, not flat quads" % cls,
			"%d of %d sails too coarse" % [bad_rings, squares])
		ok(bad_foot == 0, "%s square sails have a curved foot" % cls,
			"%d straight-footed" % bad_foot)
		ok(bad_belly == 0, "%s sails have a belly" % cls, "%d flat" % bad_belly)
		ok(jibs >= 1, "%s carries a jib" % cls, str(jibs))
		# mesh-level proof on the aftermost square sail cluster
		if String(b["sail_kind"]) == "square":
			var aft: Array = []
			for v in vs:
				if v.x < -0.05 * L:
					aft.append(v)
			ok(aft.size() >= 18, "%s has an aft sail cluster to measure" % cls, str(aft.size()))
			if aft.size() >= 18:
				var xs: Array = []
				var z_all: float = 0.0
				var y_min: float = INF
				for v in aft:
					xs.append(v.x)
					z_all = maxf(z_all, absf(v.z))
					y_min = minf(y_min, v.y)
				xs.sort()
				var bulge: float = float(xs[xs.size() - 1]) - float(xs[0])
				ok(bulge >= 0.5 * L * 0.02,
					"%s aft sail bellies out of its plane" % cls, "%.3f m of x" % bulge)
				var z_foot: float = 0.0
				for v in aft:
					if near(v.y, y_min, 1e-5):
						z_foot = maxf(z_foot, absf(v.z))
				ok(z_foot < 0.90 * z_all,
					"%s aft sail foot is curved, not a straight yard" % cls,
					"foot %.2f of %.2f" % [z_foot, z_all])
				print("MEASURE %-9s sail belly=%.3f m foot=%.2f of %.2f" % [cls, bulge, z_foot, z_all])
	# the jib luff: forward vertices must leave the centreline plane
	for s in SHIPS:
		var cls: String = s["cls"]
		var b: Dictionary = built[cls]
		var vs2: PackedVector3Array = verts_of(b["sails"])
		var fwd: Array = []
		for v in vs2:
			if v.x > 0.30 * float(s["L"]):
				fwd.append(v)
		ok(fwd.size() > 0, "%s jib reaches forward of the foremast" % cls, str(fwd.size()))
		ok(max_abs_z(fwd) > 0.001 * float(s["L"]), "%s jib luff is bowed, not a ruled edge" % cls,
			"%.3f m" % max_abs_z(fwd))


# -------------------------------------------------------------------- budget

func _test_budget() -> void:
	for s in SHIPS:
		var cls: String = s["cls"]
		var b: Dictionary = built[cls]
		var tris: int = int(b["tris"])
		ok(tris <= int(TRI_BUDGET[cls]), "%s stays inside its %d triangle budget" % [cls, int(TRI_BUDGET[cls])],
			str(tris))
		ok(int(b["verts"]) == tris * 3, "%s is a non-indexed triangle soup" % cls,
			"%d verts / %d tris" % [b["verts"], tris])
		var hull_t: int = tris_of(b["hull"])
		var sail_t: int = tris_of(b["sails"])
		ok(hull_t + sail_t + tris_of(b["flag"]) == tris, "%s tri count sums the meshes" % cls,
			"%d" % tris)
	var skiff: Dictionary = built["skiff"]
	ok(int(skiff["tris"]) < SKIFF_MAX_TRIS, "skiff stays under %d triangles" % SKIFF_MAX_TRIS,
		str(skiff["tris"]))
	for s in SHIPS:
		var b: Dictionary = built[s["cls"]]
		ok(int(b["tris"]) < SHIP_MAX_TRIS, "%s stays under %d triangles" % [s["cls"], SHIP_MAX_TRIS],
			str(b["tris"]))

# --------------------------------------------------------------- sail readability

## Sail cloth must read from the gameplay camera on every heading, not only from astern.
## The camera is fixed north (rotation -pitch about x), so the ship's own heading is what
## puts the cloth at an angle: a square yard braced square is a sliver exactly when the ship
## runs north or south, which is the view every old frame showed. Measured here on the
## committed vertices with the same camera model the rig renders with: the projected sail
## area as a share of the projected ship (what the pixel census counts as "sail-coloured"),
## and the horizontal extent of the cloth on screen (the band a player actually sees).
const SAIL_READ_MIN := 0.12
const SAIL_BAND_MIN := 35.0
const CAM_HEADINGS := [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]


func tri_area2(a: Vector2, b: Vector2, c: Vector2) -> float:
	return absf((b - a).cross(c - a)) * 0.5


## Projected area of one mesh at a heading, in screen pixels squared. `cull` drops the
## back-facing half of a closed shell, which is what a z-buffer leaves on screen; cloth is
## single-sided geometry drawn from both sides, so it is never culled here.
func mesh_area_px(mesh: ArrayMesh, hdg: float, cam: Array, cull: bool) -> float:
	if mesh == null or mesh.get_surface_count() == 0:
		return 0.0
	var arr: Array = mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns := PackedVector3Array()
	if arr.size() > Mesh.ARRAY_NORMAL:
		ns = arr[Mesh.ARRAY_NORMAL]
	var b := Basis(Vector3.UP, deg_to_rad(90.0 - hdg))
	var eye: Vector3 = cam[0]
	var area: float = 0.0
	var i: int = 0
	while i + 2 < vs.size():
		var p0: Vector3 = b * vs[i]
		var p1: Vector3 = b * vs[i + 1]
		var p2: Vector3 = b * vs[i + 2]
		if cull and ns.size() == vs.size():
			var n: Vector3 = b * ns[i]
			var c: Vector3 = (p0 + p1 + p2) / 3.0
			if n.dot(eye - c) <= 0.0:
				i += 3
				continue
		area += tri_area2(project(p0, cam), project(p1, cam), project(p2, cam))
		i += 3
	return area


func _test_sail_read() -> void:
	var cam: Array = cam_axes()
	var worst_share: float = 1.0
	var worst_band: float = INF
	for s in SHIPS:
		var cls: String = s["cls"]
		if String(built[cls]["sail_kind"]) != "square":
			continue
		var b: Dictionary = built[cls]
		var c_share: float = 1.0
		var c_band: float = INF
		var sail_vs: PackedVector3Array = verts_of(b["sails"])
		for hdg in CAM_HEADINGS:
			var sail_a: float = mesh_area_px(b["sails"], float(hdg), cam, false)
			var hull_a: float = mesh_area_px(b["hull"], float(hdg), cam, true)
			var share: float = sail_a / maxf(sail_a + hull_a, 0.001)
			# the band is the cloth's own on-screen width: the x extent of the sail vertices
			var mn: float = INF
			var mx: float = -INF
			var hdgb := Basis(Vector3.UP, deg_to_rad(90.0 - float(hdg)))
			for v in sail_vs:
				var p: Vector2 = project(hdgb * v, cam)
				mn = minf(mn, p.x)
				mx = maxf(mx, p.x)
			var band: float = mx - mn
			c_share = minf(c_share, share)
			c_band = minf(c_band, band)
		worst_share = minf(worst_share, c_share)
		worst_band = minf(worst_band, c_band)
		ok(c_share >= SAIL_READ_MIN,
			"%s sails hold >= %.0f %% of its pixels from every heading at 120 m" % [cls, SAIL_READ_MIN * 100.0],
			"worst %.1f %%" % (c_share * 100.0))
		ok(c_band >= SAIL_BAND_MIN,
			"%s sail band is >= %.0f px wide from every heading at 120 m" % [cls, SAIL_BAND_MIN],
			"worst %.1f px" % c_band)
		print("MEASURE %-9s sail_read worst share=%.1f%% band=%.1f px" % [cls, c_share * 100.0, c_band])
	# the mechanism itself: a square yard is braced off the hull axis, so its normal is
	# not the centreline any more (otherwise the cloth would still be edge-on abeam)
	var max_axial: float = 0.0
	for s in SHIPS:
		if String(built[s["cls"]]["sail_kind"]) != "square":
			continue
		var plan: Array = ShipMesh.sail_plan(float(s["L"]), float(s["B"]),
			float(built[s["cls"]]["deck_y"]),
			ShipMesh.mast_layout(float(s["L"]), int(built[s["cls"]]["masts"].size()),
				ShipMesh.CLASSES[s["cls"]]), "square", ShipMesh.CLASSES[s["cls"]])
		for item in plan:
			var sp: Dictionary = item
			if String(sp["kind"]) != "quad":
				continue
			var pts: Array = sp["pts"]
			var n: Vector3 = ((pts[1] as Vector3) - (pts[0] as Vector3)) \
				.cross((pts[3] as Vector3) - (pts[0] as Vector3)).normalized()
			max_axial = maxf(max_axial, absf(n.x))
	ok(max_axial < 0.80, "square yards are braced off the centreline (max |normal.x| < 0.80)",
		"%.3f" % max_axial)
	print("MEASURE sail_read worst share=%.1f%% band=%.1f px" % [worst_share * 100.0, worst_band])


# ------------------------------------------------------------- mesh integrity

func _test_no_degenerate() -> void:
	for s in SHIPS:
		var cls: String = s["cls"]
		var b: Dictionary = built[cls]
		for pair in [["hull", b["hull"]], ["sails", b["sails"]]]:
			var vs: PackedVector3Array = verts_of(pair[1])
			var worst: float = INF
			var bad: int = 0
			var i: int = 0
			while i + 2 < vs.size():
				var a: Vector3 = vs[i]
				var bb: Vector3 = vs[i + 1]
				var c: Vector3 = vs[i + 2]
				var area: float = 0.5 * (bb - a).cross(c - a).length()
				worst = minf(worst, area)
				if area < 1e-7:
					bad += 1
				i += 3
			ok(bad == 0, "%s %s has no degenerate triangles" % [cls, pair[0]],
				"%d below 1e-7 m2, smallest %.2e" % [bad, worst])


func _test_determinism() -> void:
	for s in SHIPS:
		var cls: String = s["cls"]
		var a: Dictionary = built[cls]
		var hull_a: PackedVector3Array = verts_of(a["hull"])
		var sail_a: PackedVector3Array = verts_of(a["sails"])
		var col_a: PackedColorArray = cols_of(a["hull"])
		ShipMesh.clear_cache()
		var c: Dictionary = ShipMesh.build(float(s["L"]), float(s["B"]), int(s["m"]),
			{"class": cls})
		ok(verts_of(c["hull"]) == hull_a, "%s hull rebuilds vertex for vertex" % cls)
		ok(verts_of(c["sails"]) == sail_a, "%s sails rebuild vertex for vertex" % cls)
		ok(cols_of(c["hull"]) == col_a, "%s colours rebuild vertex for vertex" % cls)
		ok(int(c["tris"]) == int(a["tris"]) and int(c["verts"]) == int(a["verts"]),
			"%s rebuild keeps its vert/tri count" % cls, str(c["tris"]))
	# a seed is also the outfit: two different hulls never share a mesh
	var plain: Dictionary = ShipMesh.build(40.0, 10.5, 3, {"class": "galleon"})
	var armed: Dictionary = ShipMesh.build(40.0, 10.5, 3, {"class": "galleon", "cannons": 4})
	ok(plain["hull"] != armed["hull"], "a different gun outfit builds a different hull")
	ok(verts_of(plain["hull"]) != verts_of(armed["hull"]),
		"a different gun outfit changes the vertices")
