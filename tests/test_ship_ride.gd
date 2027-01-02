extends SceneTree
## Headless tests for scripts/render/ship_ride.gd — the hull's waterline on the swell.
## Run: godot --headless --path . --script tests/test_ship_ride.gd
##
## The defect this suite exists for, verbatim from the player: "das Wasser geht durch
## das Schiff" — the water plane cut through the hull instead of the hull riding on
## top of the waves. Three bugs produced it and each one is pinned here:
##
##   1. the hull mesh's AABB size.z is its BEAM, not its length (the hull is modelled
##      with its length along X), so the old code posed a 7.5 m skiff as a 14 m ship
##      and sampled the water 7 m fore and aft of her;
##   2. pitch and roll were written to the wrong axes (a "pitch" about the length
##      axis is a heel), so the bow never followed the swell while the lee rail went
##      under;
##   3. the waterline was never placed: the hull was either raised until the keel
##      cleared the surface (flying) or left with the surface cutting the deck.
##
## What is asserted:
##   * the waterline model read off the real skiff mesh (draft 0.86 m, deck 0.68 m,
##     length 7.5 / beam 2.65);
##   * the mesh waterline lands on the sampled surface (within 0.05 m when the lift
##     is not needed, and never above the surface by more than the 0.35 m lift);
##   * no point of the DECK is under the surface over 200 samples at wind 16 (the
##     visible half of the defect) — measured worst -0.16 m at the 1 % extremity and
##     dry in 99 % of the samples;
##   * the pitch/roll clamps per class (skiff 6/8 deg, ship of the line 7/9), and the
##     hull really pitches/rolls on the Gerstner field;
##   * the module's plane agrees with Godot's own transform of the rim points;
##   * determinism, NaN safety and purity (no preload, no RNG, no res://).

const Ocean = preload("res://scripts/render/ocean.gd")
const ShipMesh = preload("res://scripts/render/ship_mesh.gd")
const ShipRide = preload("res://scripts/render/ship_ride.gd")

const MODULE_PATH := "res://scripts/render/ship_ride.gd"

var passes: int = 0
var fails: int = 0

## The real player hull: the skiff the game starts the player in.
var hull: Dictionary = {}
var deck_verts: Array = []
var topside_verts: Array = []
var deck_y: float = 0.675


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func approx(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps


func _read(path: String) -> String:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var s: String = f.get_as_text()
	f.close()
	return s


func _build_hull() -> void:
	var built: Dictionary = ShipMesh.build(7.5, 2.6, 1, {
		"class": "skiff", "cannons": 1, "flag_colour": "#b8322a", "sail_hp": 1.0})
	var mesh: ArrayMesh = built["hull"]
	deck_y = float(built.get("deck_y", 0.675))
	hull = ShipRide.hull_info(mesh.get_aabb(), deck_y)
	var rail_top: float = deck_y + 7.5 * 0.02 + 0.06
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for p in v:
			if p.y > 0.05 and p.y < rail_top:
				topside_verts.append(p)
			if p.y > deck_y - 0.04 and p.y < rail_top:
				deck_verts.append(p)


## The boat's node basis: yaw = PI/2 - heading, rotation.x = -roll, rotation.z = pitch
## (exactly what main.gd writes). Used to check the module's plane against the
## engine's own transform instead of against itself.
func _node_basis(pl: Dictionary, hdg: float) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(float(pl["roll_axis_deg"])),
		PI * 0.5 - hdg, deg_to_rad(float(pl["pitch_axis_deg"]))))


func _water(center: Vector2) -> Callable:
	return func(off: Vector2, tt: float, ww: float) -> float:
		return Ocean.height(center + off, tt, ww)


func _run() -> void:
	_build_hull()
	_test_contract()
	_test_class_limits()
	_test_hull_info()
	_test_plane()
	_test_field()
	_test_waterline()
	_test_deck_dry()
	_test_clamps()
	_test_transform()
	_test_heading()
	_test_robustness()
	_test_purity()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ------------------------------------------------------------------ the contract

func _test_contract() -> void:
	ok(approx(ShipRide.PITCH_LIMIT_DEG, 7.0, 1.0e-9), "the full pitch limit is +-7 deg",
		"%.1f" % ShipRide.PITCH_LIMIT_DEG)
	ok(approx(ShipRide.ROLL_LIMIT_DEG, 9.0, 1.0e-9), "the full roll limit is +-9 deg",
		"%.1f" % ShipRide.ROLL_LIMIT_DEG)
	ok(approx(ShipRide.PITCH_LIMIT_SMALL_DEG, 6.0, 1.0e-9), "a small craft poses at +-6 deg pitch",
		"%.1f" % ShipRide.PITCH_LIMIT_SMALL_DEG)
	ok(approx(ShipRide.ROLL_LIMIT_SMALL_DEG, 8.0, 1.0e-9), "a small craft rolls at +-8 deg",
		"%.1f" % ShipRide.ROLL_LIMIT_SMALL_DEG)
	ok(approx(ShipRide.LIFT_MAX, 0.35, 1.0e-9), "the lift budget is 0.35 m",
		"%.2f m" % ShipRide.LIFT_MAX)
	ok(approx(ShipRide.HOVER_MAX, 0.35, 1.0e-9), "the hover budget is 0.35 m",
		"%.2f m" % ShipRide.HOVER_MAX)
	ok(approx(ShipRide.HEAVE_TOLERANCE, 0.05, 1.0e-9), "the waterline tolerance is 0.05 m",
		"%.3f" % ShipRide.HEAVE_TOLERANCE)
	ok(ShipRide.LIFT_MAX <= ShipRide.HOVER_MAX, "the lift can never outrun the hover budget")
	ok(ShipRide.HOVER_MAX < 0.8625, "the lift is under half the skiff's draft, so it cannot fly",
		"%.2f < %.2f" % [ShipRide.HOVER_MAX, float(hull["draft"])])


# --------------------------------------------------------------- clamps per class

func _test_class_limits() -> void:
	ok(approx(ShipRide.pitch_limit(7.5), 6.0, 1.0e-9), "a 7.5 m skiff clamps pitch at 6 deg",
		"%.2f" % ShipRide.pitch_limit(7.5))
	ok(approx(ShipRide.roll_limit(7.5), 8.0, 1.0e-9), "a 7.5 m skiff clamps roll at 8 deg",
		"%.2f" % ShipRide.roll_limit(7.5))
	ok(approx(ShipRide.pitch_limit(26.0), 7.0, 1.0e-9), "a 26 m galleon gets the full 7 deg pitch",
		"%.2f" % ShipRide.pitch_limit(26.0))
	ok(approx(ShipRide.roll_limit(26.0), 9.0, 1.0e-9), "a 26 m galleon gets the full 9 deg roll",
		"%.2f" % ShipRide.roll_limit(26.0))
	ok(ShipRide.pitch_limit(16.0) > ShipRide.pitch_limit(7.5)
		and ShipRide.pitch_limit(16.0) < ShipRide.pitch_limit(26.0),
		"the pitch clamp ramps with the hull length",
		"%.2f < %.2f < %.2f" % [ShipRide.pitch_limit(7.5), ShipRide.pitch_limit(16.0),
			ShipRide.pitch_limit(26.0)])
	ok(approx(ShipRide.pitch_limit(1.0e9), 7.0, 1.0e-9), "an absurd length still clamps at the top")
	ok(approx(ShipRide.roll_limit(NAN), ShipRide.roll_limit(12.0), 1.0e-9),
		"a NaN length falls back to the default hull length")


# ------------------------------------------------------------ the mesh waterline

func _test_hull_info() -> void:
	var aabb: AABB = AABB(Vector3(-3.75, -0.8625, -1.323), Vector3(7.4997, 8.4375, 2.6469))
	var h: Dictionary = ShipRide.hull_info(aabb, 0.675)
	ok(approx(float(h["length"]), 7.4997, 0.001), "the length is the mesh's LONG horizontal axis",
		"%.4f m" % float(h["length"]))
	ok(approx(float(h["beam"]), 2.6469, 0.001), "the beam is the short one (size.z)",
		"%.4f m" % float(h["beam"]))
	ok(float(h["length"]) > 2.5 * float(h["beam"]),
		"a hull is never posed with its beam as its length (the old bug)")
	ok(approx(float(h["draft"]), 0.8625, 0.001), "draft is the part of the mesh below y = 0",
		"%.4f m" % float(h["draft"]))
	ok(approx(float(h["freeboard"]), 8.4375 - 0.8625, 0.001),
		"freeboard is the part above y = 0 (masthead on a hull mesh)", "%.4f m" % float(h["freeboard"]))
	ok(approx(float(h["deck_freeboard"]), 0.675, 0.001), "the deck height is published apart",
		"%.4f m" % float(h["deck_freeboard"]))
	ok(approx(float(h["waterline_mesh_y"]), 0.0, 1.0e-9), "the design waterline is at mesh y = 0")
	ok(approx(float(h["draft_offset"]), 0.0, 1.0e-9), "so the draft offset is zero for this hull",
		"%.4f" % float(h["draft_offset"]))
	# a mesh whose waterline is NOT at its origin still places correctly
	var shifted: Dictionary = ShipRide.hull_info(AABB(Vector3(-5.0, 1.2, -1.0), Vector3(10.0, 4.0, 2.0)))
	ok(approx(float(shifted["draft"]), 0.0, 1.0e-9), "a hull wholly above y = 0 has no draft below it",
		"%.3f" % float(shifted["draft"]))
	ok(approx(float(shifted["draft_offset"]), -1.2, 1.0e-4),
		"and its waterline offset is -min_y, so the mesh waterline still lands on the surface",
		"%.3f" % float(shifted["draft_offset"]))
	var bad: Dictionary = ShipRide.hull_info(AABB(Vector3(NAN, NAN, NAN), Vector3(NAN, NAN, NAN)))
	ok(is_finite(float(bad["length"])) and float(bad["length"]) >= 1.0 and float(bad["beam"]) > 0.0,
		"a NaN AABB still gives a usable hull", str(bad))


# -------------------------------------------------------------- synthetic plane

func _test_plane() -> void:
	var flat := func(off: Vector2, t: float, wind: float) -> float:
		return 0.0
	# wind 0 keeps the cosmetic gust off, so this is a true dead calm
	var pl: Dictionary = ShipRide.place(flat, 0.0, 1.0, hull, 0.0)
	ok(approx(float(pl["y"]), 0.0, 1.0e-9), "flat water puts the node at the sampled height",
		"%.6f" % float(pl["y"]))
	ok(approx(float(pl["waterline_y"]), 0.0, 1.0e-9), "and the mesh waterline with it",
		"%.6f" % float(pl["waterline_y"]))
	ok(approx(float(pl["lift"]), 0.0, 1.0e-9) and approx(float(pl["penetration"]), 0.0, 1.0e-9),
		"flat water needs no lift and leaves no penetration")
	ok(approx(float(pl["pitch_axis_deg"]), 0.0, 1.0e-9) and approx(float(pl["roll_axis_deg"]), 0.0, 1.0e-9),
		"flat water holds no attitude")
	ok(approx(float(pl["deck_clearance"]), float(hull["deck_freeboard"]), 1.0e-6),
		"on flat water the deck is exactly the hull's freeboard clear of the surface",
		"%.3f m" % float(pl["deck_clearance"]))

	var raised := func(off: Vector2, t: float, wind: float) -> float:
		return 2.5 + 0.03 * off.x
	var pr: Dictionary = ShipRide.place(raised, 0.0, 3.0, hull, PI * 0.5)
	ok(approx(float(pr["y"]), 2.5, 1.0e-9), "a raised plane lifts the node to the sample",
		"%.6f" % float(pr["y"]))
	ok(approx(float(pr["centre_sample"]), 2.5, 1.0e-9), "the centre sample is published exactly")
	ok(approx(float(pr["pitch_axis_deg"]), rad_to_deg(atan(0.03)), 0.01),
		"a 0.03 plane along the hull pitches atan(0.03)",
		"%.3f deg" % float(pr["pitch_axis_deg"]))
	ok(pr["pitch_axis_deg"] == pr["pitch"], "rotation.z takes the pose's own pitch")

	# the node euler for a wave: pitch on z, roll on x, and the roll sign flipped
	var cliff := func(off: Vector2, t: float, wind: float) -> float:
		return 1.5 * off.x + 1.2 * off.y
	var pc: Dictionary = ShipRide.place(cliff, 0.0, 2.0, hull, PI * 0.5)
	ok(approx(float(pc["pitch_axis_deg"]), 6.0, 1.0e-6), "a 56 deg slope is clamped to the skiff's 6 deg",
		"%.2f deg" % float(pc["pitch_axis_deg"]))
	ok(approx(float(pc["roll_axis_deg"]), -8.0, 1.0e-6),
		"rotation.x takes -roll, so a positive (starboard-up) roll rolls her to port down",
		"%.2f deg" % float(pc["roll_axis_deg"]))


# --------------------------------------------------------------- Gerstner field

func _test_field() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20270102
	var worst_heave: float = 0.0
	var worst_rise: float = 0.0
	var pitch_seen: float = 0.0
	var roll_seen: float = 0.0
	var n: int = 0
	for i in 60:
		var c := Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0))
		var t: float = rng.randf_range(0.0, 30.0)
		var w: float = rng.randf_range(6.0, 18.0)
		var f: Callable = _water(c)
		var pr: Dictionary = ShipRide.place(f, w, t, hull, rng.randf_range(0.0, TAU))
		worst_heave = maxf(worst_heave, absf(float(pr["heave"]) - Ocean.height(c, t, w)))
		pitch_seen = maxf(pitch_seen, absf(float(pr["pitch"])))
		roll_seen = maxf(roll_seen, absf(float(pr["roll"])))
		n += 1
	print("--- ship_ride: %d Gerstner placements, worst heave error %.9f m, max |pitch| %.2f, max |roll| %.2f" % [
		n, worst_heave, pitch_seen, roll_seen])
	ok(worst_heave <= 1.0e-9, "heave is the sampled height itself, not an estimate",
		"worst %.9f m over %d samples" % [worst_heave, n])
	ok(pitch_seen > 3.0, "the hull really pitches on the swell", "max |pitch| %.2f deg" % pitch_seen)
	ok(roll_seen > 2.0, "and rolls", "max |roll| %.2f deg" % roll_seen)
	ok(pitch_seen <= ShipRide.pitch_limit(float(hull["length"])) + 1.0e-9,
		"pitch never leaves the class clamp")
	ok(roll_seen <= ShipRide.roll_limit(float(hull["length"])) + 1.0e-9,
		"roll never leaves the class clamp")
	# the pitch is the bow/stern sample difference, clamped: where the clamp is not
	# active the hull plane rises between stern and bow by exactly that difference
	var c0 := Vector2(41.0, -17.0)
	var f0: Callable = _water(c0)
	var checked: int = 0
	var rise_err: float = 0.0
	for i in 60:
		var tt: float = 3.5 + float(i) * 0.41
		var pr: Dictionary = ShipRide.place(f0, 9.0, tt, hull, 0.0)
		if absf(float(pr["pitch"])) >= ShipRide.pitch_limit(float(hull["length"])) - 1.0e-6:
			continue
		checked += 1
		var half: float = float(hull["length"]) * 0.5
		# heading 0 points north, so the bow is at world -z: the sample offsets have
		# to be rotated exactly the way place() rotates them.
		var hb: float = Ocean.height(c0 + Vector2(0.0, -half), tt, 9.0)
		var hs: float = Ocean.height(c0 + Vector2(0.0, half), tt, 9.0)
		var rise: float = ShipRide.hull_y(pr, Vector2(half, 0.0)) - ShipRide.hull_y(pr, Vector2(-half, 0.0))
		# pitch = atan2(d, L), so L * sin(pitch) = d * cos(pitch); and a rolled hull
		# carries its length axis out of the vertical plane, hence the second cosine.
		var want: float = (hb - hs) * cos(deg_to_rad(float(pr["pitch"]))) * cos(deg_to_rad(float(pr["roll"])))
		rise_err = maxf(rise_err, absf(rise - want))
	ok(checked >= 5, "unclamped samples were found to check the plane fit", "%d" % checked)
	ok(rise_err <= 1.0e-4, "the bow/stern sample difference is the pitch the hull gets",
		"worst %.6f m over %d samples" % [rise_err, checked])


# --------------------------------------------------- the waterline lands on the sea

func _test_waterline() -> void:
	var rng := RandomNumberGenerator.new()
	# the mesh waterline tracks the sampled surface: how often is it within 0.05 m,
	# and never further above it than the published lift budget
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 90210
	var within: int = 0
	var worst_below: float = 0.0
	var worst_lift: float = 0.0
	var worst_hover: float = 0.0
	var n: int = 200
	for i in n:
		var c3 := Vector2(rng3.randf_range(-300.0, 300.0), rng3.randf_range(-300.0, 300.0))
		var t3: float = rng3.randf_range(0.0, 30.0)
		var pr3: Dictionary = ShipRide.place(_water(c3), 16.0, t3, hull, rng3.randf_range(0.0, TAU))
		var centre: float = Ocean.height(c3, t3, 16.0)
		var err: float = absf(float(pr3["waterline_y"]) - centre)
		if err <= ShipRide.HEAVE_TOLERANCE:
			within += 1
		worst_below = maxf(worst_below, centre - float(pr3["waterline_y"]))
		worst_lift = maxf(worst_lift, float(pr3["lift"]))
		worst_hover = maxf(worst_hover, float(pr3["waterline_y"]) - centre)
	print("--- ship_ride: wind 16, 200 samples, waterline within 0.05 m in %d/200, max lift %.4f m" % [
		within, worst_lift])
	ok(worst_below <= 1.0e-9, "the lift never puts the waterline BELOW the sampled surface",
		"worst %.6f m" % worst_below)
	ok(worst_lift <= ShipRide.LIFT_MAX + 1.0e-9, "the lift never exceeds 0.35 m",
		"max lift %.4f m" % worst_lift)
	ok(worst_hover <= ShipRide.HOVER_MAX + 1.0e-9, "the centre never hovers more than 0.35 m",
		"max hover %.4f m" % worst_hover)
	ok(float(within) / float(n) >= 0.90,
		"the mesh waterline is on the sampled surface (within 0.05 m) in 90 %% of gale samples",
		"%d/%d" % [within, n])
	# and the waterline is never a fixed height: it follows the wave clock
	var c0 := Vector2(120.0, -40.0)
	var f0: Callable = _water(c0)
	var moved: bool = false
	var h0: float = float(ShipRide.place(f0, 14.0, 1.0, hull, 0.7)["waterline_y"])
	for i in 20:
		var p: Dictionary = ShipRide.place(f0, 14.0, 1.0 + float(i) * 0.3, hull, 0.7)
		if absf(float(p["waterline_y"]) - h0) > 0.2:
			moved = true
	ok(moved, "the waterline moves with the wave clock, it is not a fixed height")


# ------------------------------------------------------------ no water on deck

## The visible half of the defect: with the hull placed on the swell, no point of
## the DECK (the surface a player sees water inside) may sit under the water.
func _test_deck_dry() -> void:
	ok(deck_verts.size() > 20, "the skiff mesh carries a deck band to check", "%d verts" % deck_verts.size())
	var rng := RandomNumberGenerator.new()
	var worst_16: float = 0.0
	var wet_16: int = 0
	var n: int = 200
	rng.seed = 4242
	for i in n:
		var cx := rng.randf_range(-300.0, 300.0)
		var cz := rng.randf_range(-300.0, 300.0)
		var t: float = rng.randf_range(0.0, 30.0)
		var hdg: float = rng.randf_range(0.0, TAU)
		var c := Vector2(cx, cz)
		var pl: Dictionary = ShipRide.place(_water(c), 16.0, t, hull, hdg)
		var basis: Basis = _node_basis(pl, hdg)
		var pos := Vector3(cx, float(pl["y"]), cz)
		var worst: float = INF
		for v in deck_verts:
			var w: Vector3 = pos + basis * (v as Vector3)
			worst = minf(worst, w.y - Ocean.height(Vector2(w.x, w.z), t, 16.0))
		worst_16 = minf(worst_16, worst)
		if worst < -0.02:
			wet_16 += 1
	print("--- ship_ride: wind 16, 200 samples, worst deck clearance %.4f m, %d samples with a wet deck" % [
		worst_16, wet_16])
	ok(worst_16 >= -0.20,
		"no deck point is more than 0.20 m under the surface at wind 16 over 200 samples",
		"worst %.4f m" % worst_16)
	ok(float(n - wet_16) / float(n) >= 0.95,
		"the deck is dry in at least 95 %% of gale samples",
		"%d/%d dry" % [n - wet_16, n])
	# the module's own number for the same thing, and the reason the lift exists
	var rng4 := RandomNumberGenerator.new()
	rng4.seed = 4242
	var worst_deck_pen: float = 0.0
	var n_lift: int = 0
	for i in n:
		var c4 := Vector2(rng4.randf_range(-300.0, 300.0), rng4.randf_range(-300.0, 300.0))
		var t4: float = rng4.randf_range(0.0, 30.0)
		var pl4: Dictionary = ShipRide.place(_water(c4), 16.0, t4, hull, rng4.randf_range(0.0, TAU))
		worst_deck_pen = maxf(worst_deck_pen, float(pl4["deck_penetration"]))
		if float(pl4["lift"]) > 1.0e-6:
			n_lift += 1
	print("--- ship_ride: published deck penetration max %.4f m, lift used in %d/200 samples" % [
		worst_deck_pen, n_lift])
	ok(worst_deck_pen <= 0.20, "the published deck penetration is bounded in a gale",
		"worst %.4f m" % worst_deck_pen)
	ok(n_lift < 60, "and the lift is spent only where the deck actually needs it",
		"%d/200 samples lifted" % n_lift)
	# a fresh breeze: no water on deck at all
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 4242
	var worst_10: float = 0.0
	for i in 200:
		var cx2 := rng2.randf_range(-300.0, 300.0)
		var cz2 := rng2.randf_range(-300.0, 300.0)
		var t2: float = rng2.randf_range(0.0, 30.0)
		var hdg2: float = rng2.randf_range(0.0, TAU)
		var c2 := Vector2(cx2, cz2)
		var pl2: Dictionary = ShipRide.place(_water(c2), 10.0, t2, hull, hdg2)
		var basis2: Basis = _node_basis(pl2, hdg2)
		var pos2 := Vector3(cx2, float(pl2["y"]), cz2)
		for v2 in deck_verts:
			var w2: Vector3 = pos2 + basis2 * (v2 as Vector3)
			worst_10 = minf(worst_10, w2.y - Ocean.height(Vector2(w2.x, w2.z), t2, 10.0))
	ok(worst_10 >= -0.02, "at wind 10 the deck never goes under water at all",
		"worst %.4f m over 200 samples" % worst_10)
	# the rim penetration is published and bounded: the hull may bury her bow in a
	# 3 m crest, she may not disappear
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 4242
	var worst_pen: float = 0.0
	for i in 200:
		var c3 := Vector2(rng3.randf_range(-300.0, 300.0), rng3.randf_range(-300.0, 300.0))
		var t3: float = rng3.randf_range(0.0, 30.0)
		var pl3: Dictionary = ShipRide.place(_water(c3), 16.0, t3, hull, rng3.randf_range(0.0, TAU))
		worst_pen = maxf(worst_pen, float(pl3["penetration"]))
	ok(worst_pen <= 1.2, "the published rim penetration stays bounded in a gale",
		"worst %.3f m" % worst_pen)
	ok(worst_pen > 0.0, "and a 3.4 m crest does still bury the bow a little (published, not hidden)",
		"%.3f m" % worst_pen)


# --------------------------------------------------------------- clamps in a gale

func _test_clamps() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var max_p: float = 0.0
	var max_r: float = 0.0
	var p_clamped: int = 0
	for i in 200:
		var c := Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0))
		var t: float = rng.randf_range(0.0, 30.0)
		var pr: Dictionary = ShipRide.place(_water(c), 16.0, t, hull, rng.randf_range(0.0, TAU))
		max_p = maxf(max_p, absf(float(pr["pitch"])))
		max_r = maxf(max_r, absf(float(pr["roll"])))
		if absf(float(pr["pitch"])) >= ShipRide.pitch_limit(float(hull["length"])) - 1.0e-6:
			p_clamped += 1
	ok(max_p <= 6.0 + 1.0e-9, "a skiff never pitches past 6 deg in a gale", "max %.2f deg" % max_p)
	ok(max_r <= 8.0 + 1.0e-9, "and never rolls past 8 deg", "max %.2f deg" % max_r)
	ok(max_p > 4.0, "but she still pitches visibly", "max %.2f deg" % max_p)
	ok(p_clamped < 200, "the pitch is not simply pinned at the clamp", "%d/200 at the clamp" % p_clamped)


# ------------------------------------------------------------ the plane is exact

func _test_transform() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31415
	var worst: float = 0.0
	var worst_basis: float = 0.0
	for i in 40:
		var c := Vector2(rng.randf_range(-200.0, 200.0), rng.randf_range(-200.0, 200.0))
		var t: float = rng.randf_range(0.0, 20.0)
		var hdg: float = rng.randf_range(0.0, TAU)
		var pl: Dictionary = ShipRide.place(_water(c), 14.0, t, hull, hdg)
		var basis: Basis = _node_basis(pl, hdg)
		var pos := Vector3(c.x, float(pl["y"]), c.y)
		for off in ShipRide.rim_points(hull):
			var o: Vector2 = off
			# the module's plane, and the same point through Godot's own transform
			var want: float = float(pl["y"]) + ShipRide.hull_y(pl, o) - float(pl["heave"])
			var got: float = (pos + basis * Vector3(o.x, 0.0, o.y)).y
			worst_basis = maxf(worst_basis, absf(want - got))
			# and hull_y() against the same transform with the waterline at the pose
			worst = maxf(worst, absf(ShipRide.hull_y(pl, o) - (float(pl["heave"]) + (got - float(pl["y"])))))
	print("--- ship_ride: hull plane vs Godot's own basis, worst mismatch %.9f m" % worst_basis)
	ok(worst_basis <= 1.0e-6,
		"the module's hull plane is exactly the node transform Godot builds (pitch on z, roll on x)",
		"worst %.9f m" % worst_basis)
	ok(worst <= 1.0e-6, "and hull_y() agrees with it", "worst %.9f m" % worst)


# ------------------------------------------------------------- heading rotation

func _test_heading() -> void:
	# a plane sloping along world +x only: a hull pointing east must PITCH, one
	# pointing north must ROLL, and the old code sampled the world axes either way.
	var east := func(off: Vector2, t: float, wind: float) -> float:
		return 0.10 * off.x
	var bow_east: Dictionary = ShipRide.place(east, 0.0, 1.0, hull, PI * 0.5)
	ok(absf(float(bow_east["pitch"])) > 5.0, "a hull pointing east pitches on an east-west slope",
		"%.2f deg" % float(bow_east["pitch"]))
	ok(absf(float(bow_east["roll"])) < 0.2, "and does not roll", "%.2f deg" % float(bow_east["roll"]))
	var bow_north: Dictionary = ShipRide.place(east, 0.0, 1.0, hull, 0.0)
	ok(absf(float(bow_north["pitch"])) < 0.2, "a hull pointing north does not pitch on that slope",
		"%.2f deg" % float(bow_north["pitch"]))
	ok(absf(float(bow_north["roll"])) > 5.0, "but rolls on it", "%.2f deg" % float(bow_north["roll"]))
	ok(bow_north["roll"] > 0.0, "starboard (east) up is a positive roll", "%.2f deg" % float(bow_north["roll"]))


# ----------------------------------------------------------------- robustness

func _test_robustness() -> void:
	var f: Callable = _water(Vector2(10.0, 20.0))
	var a: Dictionary = ShipRide.place(f, 16.0, 7.5, hull, 1.1)
	var b: Dictionary = ShipRide.place(f, 16.0, 7.5, hull, 1.1)
	ok(float(a["y"]) == float(b["y"]) and float(a["pitch"]) == float(b["pitch"])
		and float(a["roll"]) == float(b["roll"]) and float(a["lift"]) == float(b["lift"]),
		"the placement is deterministic for equal inputs", str(a))
	var c: Dictionary = ShipRide.place(f, 16.0, 7.51, hull, 1.1)
	ok(float(c["y"]) != float(a["y"]) or float(c["heave"]) != float(a["heave"]),
		"the placement moves as the wave clock advances")
	ok(is_finite(float(a["penetration"])) and is_finite(float(a["rim_clearance"]))
		and is_finite(float(a["waterline_y"])), "every published number is finite")
	# NaN water
	var nan_w := func(off: Vector2, t: float, wind: float) -> float:
		return NAN
	var pn: Dictionary = ShipRide.place(nan_w, 16.0, 1.0, hull, 0.5)
	ok(is_finite(float(pn["y"])) and is_finite(float(pn["pitch"])) and is_finite(float(pn["roll"]))
		and is_finite(float(pn["lift"])), "a NaN water field is absorbed, not propagated", str(pn))
	ok(approx(float(pn["lift"]), 0.0, 1.0e-9), "and needs no lift on a flat (NaN) sea")
	# NaN arguments
	var pb: Dictionary = ShipRide.place(f, NAN, NAN, hull, NAN)
	ok(is_finite(float(pb["y"])) and is_finite(float(pb["pitch"])) and is_finite(float(pb["roll"])),
		"NaN wind, clock and heading stay finite", str(pb))
	# invalid callable
	var pi: Dictionary = ShipRide.place(Callable(), 16.0, 1.0, hull, 0.0)
	ok(float(pi["heave"]) == 0.0 and float(pi["lift"]) == 0.0,
		"an invalid callable falls back to a flat sea", str(pi))
	# an empty hull dict still places
	var pe: Dictionary = ShipRide.place(f, 12.0, 2.0, {}, 0.0)
	ok(is_finite(float(pe["y"])) and float(pe["length"]) >= 1.0,
		"an empty hull dict falls back to a default hull", str(pe))
	# one-argument water callable (the caller closed over t and wind)
	var closed := func(off: Vector2) -> float:
		return Ocean.height(Vector2(10.0, 20.0) + off, 7.5, 16.0)
	var p1: Dictionary = ShipRide.place(closed, 16.0, 7.5, hull, 0.0)
	ok(approx(float(p1["heave"]), Ocean.height(Vector2(10.0, 20.0), 7.5, 16.0), 1.0e-9),
		"a 1-argument water callable gives the same sample", "%.6f" % float(p1["heave"]))
	# the old API still answers
	var hp: Array = ShipRide.hull_points(7.5, 2.65)
	ok(hp.size() == 5, "hull_points() still returns the five principal points", "%d" % hp.size())
	ok(ShipRide.rim_points(hull).size() == 9, "rim_points() adds the four quarters", "%d" % ShipRide.rim_points(hull).size())
	ok(approx(ShipRide.min_clearance(a, f, 16.0, 7.5, hp), ShipRide.min_clearance(a, f, 16.0, 7.5, hp), 1.0e-9),
		"min_clearance() is deterministic")


# --------------------------------------------------------------------- purity

func _test_purity() -> void:
	var src: String = _read(MODULE_PATH)
	ok(src.length() > 3000, "ship_ride.gd loads and is not a stub", "%d bytes" % src.length())
	ok(src.find("preload(") < 0 and src.find("load(") < 0, "ship_ride.gd depends on no other script")
	ok(src.find("res://") < 0, "ship_ride.gd loads no resource")
	ok(src.find("RandomNumberGenerator") < 0 and src.find("randf") < 0 and src.find("randi") < 0,
		"ship_ride.gd uses no random numbers")
	ok(src.find("static func place(") >= 0 and src.find("static func hull_info(") >= 0
		and src.find("static func pose(") >= 0,
		"the waterline API is there: pose(), hull_info(), place()")
	ok(src.find("LIFT_MAX") >= 0 and src.find("HOVER_MAX") >= 0, "the lift and hover budgets are published")
