extends SceneTree
## Headless tests for scripts/render/wake_trail.gd — the node that feeds the pure
## WakeModel the stern each frame and lays the mesh on the real swell. Numbers only:
## vertex heights against Ocean.height(), colour clamps, the 1.5 kn gate, determinism,
## NaN safety and the shader's fade.
##
## Run:
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_wake_trail.gd

const WakeTrail = preload("res://scripts/render/wake_trail.gd")
const WakeModel = preload("res://scripts/render/wake_model.gd")
const Ocean = preload("res://scripts/render/ocean.gd")

const STERN_OFF: float = 3.5
const BEAM: float = 3.6
const DT: float = 1.0 / 60.0
const SEA_T: float = 12.0
const SEA_WIND: float = 12.0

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


func approx(a: float, b: float, tol: float = 0.0001) -> bool:
	return absf(a - b) <= tol


func kms(kn: float) -> float:
	return kn * WakeModel.KN_MS


## A trail with the sea clock and wind set, no parent node (so _sync_sea keeps them).
func new_trail(seed_value: int = 20261231, sea_t: float = SEA_T, wind: float = SEA_WIND):
	var w = WakeTrail.new()
	w.model.reset(seed_value)
	w.sea_time = sea_t
	w.sea_wind = wind
	w.sea_wind_dir = Ocean.DEFAULT_DIR
	return w


## Straight leg at a steady speed, pushing the stern like main.gd does.
func run_straight(w, speed_kn: float, seconds: float, heading_deg: float,
		dt: float = DT, start: Vector2 = Vector2.ZERO, beam: float = BEAM) -> Vector2:
	var v: float = kms(speed_kn)
	var h: float = deg_to_rad(heading_deg)
	var dir := Vector2(sin(h), -cos(h))
	var p: Vector2 = start
	for i in int(round(seconds / dt)):
		w.push(p - dir * STERN_OFF, v, h, beam)
		w.tick(dt)
		p += dir * v * dt
	return p


func run_turn(w, speed_kn: float, seconds: float, heading_deg: float, turn_deg_s: float,
		dt: float = DT, start: Vector2 = Vector2.ZERO, beam: float = BEAM) -> Vector2:
	var v: float = kms(speed_kn)
	var h: float = deg_to_rad(heading_deg)
	var p: Vector2 = start
	for i in int(round(seconds / dt)):
		var dir := Vector2(sin(h), -cos(h))
		w.push(p - dir * STERN_OFF, v, h, beam)
		w.tick(dt)
		p += dir * v * dt
		h += deg_to_rad(turn_deg_s) * dt
	return p


func surface_arrays(w) -> Array:
	if w.mesh == null:
		return []
	return w.mesh.surface_get_arrays(0)


func verts_of(arr: Array) -> PackedVector3Array:
	return arr[Mesh.ARRAY_VERTEX]


func cols_of(arr: Array) -> PackedColorArray:
	return arr[Mesh.ARRAY_COLOR]


func idx_of(arr: Array) -> PackedInt32Array:
	return arr[Mesh.ARRAY_INDEX]


## How far a vertex is from Ocean.height() + lift_for(wind) (the height error), and how
## far the LANE's centre vertices are from the station track (the foam must stay on the
## hull's frame: the arms diverge by design, the lane does not).
func surface_error(verts: PackedVector3Array, t: float, wind: float, dir: Vector2,
		track: PackedVector2Array, n_lane: int) -> Vector2:
	var worst_y: float = 0.0
	var worst_xz: float = 0.0
	for v in verts:
		var p := Vector2(v.x, v.z)
		worst_y = maxf(worst_y, absf(v.y - (Ocean.height(p, t, wind, dir) + WakeTrail.LIFT_M)))
	# the mesh may be one rebuild older than the track, so compare with the NEAREST
	# station rather than the same index
	for i in mini(n_lane, verts.size() / 5):
		var c: Vector3 = verts[5 * i + 2]
		var p := Vector2(c.x, c.z)
		var best: float = 1.0e9
		for q in track:
			best = minf(best, p.distance_to(q))
		worst_xz = maxf(worst_xz, best)
	return Vector2(worst_y, worst_xz)


func any_nan(verts: PackedVector3Array) -> bool:
	for v in verts:
		if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
			return true
	return false


# ------------------------------------------------------------------ mesh + swell

func _test_mesh_and_swell() -> void:
	var w = new_trail()
	ok(w.mesh == null, "a fresh trail has no mesh")
	ok(w.model != null, "the trail owns a WakeModel")
	run_straight(w, 6.0, 12.0, 0.0)
	ok(w.mesh != null, "12 s at 6 kn builds a mesh")
	ok(w.mesh is ArrayMesh and w.mesh.get_surface_count() == 1, "the mesh has one surface")
	var arr: Array = surface_arrays(w)
	var verts: PackedVector3Array = verts_of(arr)
	var cols: PackedColorArray = cols_of(arr)
	var idx: PackedInt32Array = idx_of(arr)
	ok(verts.size() > 30, "the wake has vertices", "%d" % verts.size())
	ok(cols.size() == verts.size(), "one colour per vertex", "%d" % cols.size())
	ok(idx.size() > 0 and idx.size() % 3 == 0, "triangles are indexed", "%d indices" % idx.size())
	var st: Dictionary = w.stats()
	var track := PackedVector2Array()
	for d in w.model.track():
		track.append((d as Dictionary)["p"])
	ok(int(st["station_count"]) > 5, "the stats carry the station count", "%d" % int(st["station_count"]))
	ok(verts.size() % 5 == 0, "vertices come in cross-sections of five")
	ok(verts.size() >= 5 * int(st["lane_stations"]), "the lane alone fills its cross-sections")
	ok(idx.size() == 24 * (int(st["lane_quads"]) + int(st["arm_quads"][0]) + int(st["arm_quads"][1])),
		"the index buffer matches the drawn segments")
	# the foam rides the swell: every vertex is Ocean.height() + lift_for(wind), i.e. on
	# the same surface the hull rides, not on a flat plane
	var dir: Vector2 = Ocean.DEFAULT_DIR
	var err: Vector2 = surface_error(verts, SEA_T, SEA_WIND, dir, track, int(st["lane_stations"]))
	var y_lo: float = 1.0e9
	var y_hi: float = -1.0e9
	for v in verts:
		y_lo = minf(y_lo, v.y)
		y_hi = maxf(y_hi, v.y)
	# build() samples the surface every HEIGHT_STRIDE stations (1.6 m) and interpolates,
	# so the worst error is the shortest swell octave over one sample gap (4.2 m).
	ok(err.x < 0.2, "every vertex is Ocean.height() + LIFT_M", "worst %.4f m" % err.x)
	ok(err.y < 0.05, "the lane stays on the hull's frame (no crest-pinch drift)",
		"worst %.4f m off the track" % err.y)
	ok(y_hi - y_lo > 0.1, "the wake is not a flat plane: it follows the swell", "%.2f m of rise" % (y_hi - y_lo))
	ok(WakeTrail.LIFT_M > 0.0 and WakeTrail.LIFT_M < 0.5, "the foam floats just above the surface",
		"%.2f m" % WakeTrail.LIFT_M)
	ok(WakeTrail.LIFT_M < 0.2, "the foam only clears the surface by a whisker", "%.2f m" % WakeTrail.LIFT_M)
	# the rebuild cadence: ticking faster than REBUILD_S does not rebuild, and the
	# foam still ages every tick
	var w_cad = new_trail()
	run_straight(w_cad, 6.0, 8.0, 0.0)
	var verts_cad: PackedVector3Array = verts_of(surface_arrays(w_cad))
	w_cad.sea_time = SEA_T + 3.0
	w_cad.tick(0.001)
	ok(verts_of(surface_arrays(w_cad)) == verts_cad, "a tick shorter than REBUILD_S does not rebuild")
	w_cad.rebuild_now()
	ok(verts_of(surface_arrays(w_cad)) != verts_cad, "rebuild_now() re-lays the foam on the new swell")
	# a new wave clock re-lays the same foam on the new swell
	var y0: float = verts[0].y
	w.sea_time = SEA_T + 1.7
	w.rebuild_now()
	var arr2: Array = surface_arrays(w)
	var v2: PackedVector3Array = verts_of(arr2)
	var e2: Vector2 = surface_error(v2, SEA_T + 1.7, SEA_WIND, dir, track, int(st["lane_stations"]))
	ok(e2.x < 0.2 and absf(v2[0].y - y0) > 0.001,
		"the mesh is re-laid on the new swell", "%.3f -> %.3f m, worst %.3f m" % [y0, v2[0].y, e2.x])
	# a custom sampler replaces the swell
	w.set_height_fn(func(_p: Vector2) -> float: return 3.0)
	w.rebuild_now()
	var v3: PackedVector3Array = verts_of(surface_arrays(w))
	var all3: bool = v3.size() > 0
	for v in v3:
		if not approx(v.y, 3.0):
			all3 = false
	ok(all3, "set_height_fn() puts every vertex on the sampler's plane")
	w.set_height_fn(Callable())
	# the AABB covers the wake (it trails 30 m behind the stern)
	var aabb: AABB = w.mesh.get_aabb()
	ok(aabb.size.z > 10.0 and aabb.size.x > 4.0, "the mesh AABB covers the wake",
		"%.1f x %.1f m" % [aabb.size.x, aabb.size.z])


# ------------------------------------------------------------------ colour + alpha

func _test_colours() -> void:
	var w = new_trail()
	run_straight(w, 6.0, 16.0, 0.0)
	var cols: PackedColorArray = cols_of(surface_arrays(w))
	var lo_ok: bool = true
	var hi_ok: bool = true
	var a_ok: bool = true
	var max_a: float = 0.0
	var min_a: float = 1.0
	for c in cols:
		var mn: float = minf(c.r, minf(c.g, c.b))
		var mx: float = maxf(c.r, maxf(c.g, c.b))
		if mn < 0.72 - 0.004:
			lo_ok = false
		if mx > 0.95 + 0.004:
			hi_ok = false
		if c.a < 0.0 or c.a > 1.0 or not is_finite(c.a):
			a_ok = false
		max_a = maxf(max_a, c.a)
		min_a = minf(min_a, c.a)
	ok(lo_ok, "no channel is below 0.72 (near-white, never grey)")
	ok(hi_ok, "no channel is above 0.95 (never pure white)")
	ok(a_ok, "every alpha is inside 0..1")
	ok(max_a > 0.3, "fresh foam is readable", "%.3f" % max_a)
	ok(min_a < 0.05, "the tail fades out", "%.3f" % min_a)
	# the fade is in the mesh: the newest cross-section is brighter than the oldest
	var verts: PackedVector3Array = verts_of(surface_arrays(w))
	var n_sec: int = verts.size() / 5
	var newest_a: float = cols[5 * (n_sec - 1) + 2].a
	var oldest_a: float = cols[2].a
	ok(newest_a > oldest_a + 0.1, "the foam fades with age along the wake",
		"%.3f -> %.3f" % [newest_a, oldest_a])
	# the skirts are transparent, the edges dimmer than the centre (feathered edge)
	var edge_ok: bool = true
	for k in range(0, n_sec):
		var s0: Color = cols[5 * k]
		var e0: Color = cols[5 * k + 1]
		var c: Color = cols[5 * k + 2]
		var e1: Color = cols[5 * k + 3]
		var s1: Color = cols[5 * k + 4]
		if s0.a > 0.001 or s1.a > 0.001 or e0.a > c.a + 0.001 or e1.a > c.a + 0.001:
			edge_ok = false
	ok(edge_ok, "a cross-section is brightest in the middle, feathered to transparent skirts")


# ------------------------------------------------------------------ gate + life

func _test_gate_and_life() -> void:
	# a flat sampler keeps these loops cheap: they count stations and ages, not heights
	var flat := func(_p: Vector2) -> float: return 0.0
	var w = new_trail()
	w.set_height_fn(flat)
	run_straight(w, 1.0, 8.0, 0.0)
	ok(w.mesh == null, "8 s at 1 kn builds no mesh")
	ok(int(w.stats().get("station_count", -1)) == 0, "1 kn lays no station")
	ok(w.model.alive_count() == 0, "the model is empty below the gate")
	# just above the gate: foam, thin but there
	var w2 = new_trail()
	w2.set_height_fn(flat)
	run_straight(w2, 2.0, 10.0, 0.0)
	ok(w2.mesh != null, "10 s at 2 kn builds a mesh")
	ok(int(w2.stats()["station_count"]) > 2, "2 kn lays stations", "%d" % int(w2.stats()["station_count"]))
	# a full-speed run, then stopped: the foam already laid stays until it ages out
	var w3 = new_trail()
	w3.set_height_fn(flat)
	run_straight(w3, 6.0, 10.0, 0.0)
	ok(w3.mesh != null, "the wake is up at 6 kn")
	run_straight(w3, 0.0, 0.5, 0.0)
	ok(w3.mesh != null, "stopping does not cut the foam already laid")
	var kept: int = w3.model.alive_count()
	ok(kept > 0, "the model still holds the old foam", "%d stations" % kept)
	# age it past the 14 s maximum life: everything is gone
	for i in 900:
		w3.tick(DT)
	ok(w3.mesh == null, "the wake is gone 15 s after the ship stops")
	ok(w3.model.alive_count() == 0, "no station outlives its 14 s life")
	# a fresh run at 6 kn lasts about the modelled life (9..14 s)
	var w4 = new_trail()
	w4.set_height_fn(flat)
	run_straight(w4, 6.0, 10.0, 0.0)
	var life: float = WakeModel.lifetime_s(kms(6.0))
	for i in int(life / DT) - 10:
		w4.tick(DT)
	ok(w4.mesh != null, "the wake is still there just before its life is up", "life %.1f s" % life)
	for i in 30:
		w4.tick(DT)
	ok(w4.mesh == null, "the wake is gone just after its life is up")


# ------------------------------------------------------------------ turning

func _test_turning() -> void:
	var w = new_trail()
	var c: Vector2 = run_straight(w, 6.0, 6.0, 0.0)
	run_turn(w, 6.0, 12.0, 0.0, 25.0, DT, c)
	ok(w.mesh != null, "the turning wake builds a mesh")
	var arr: Array = surface_arrays(w)
	var verts: PackedVector3Array = verts_of(arr)
	ok(verts.size() > 30 and idx_of(arr).size() > 0, "the turning wake has triangles")
	var st: Dictionary = w.stats()
	var p0: int = (st["arm_patches"][0] as Array).size()
	var p1: int = (st["arm_patches"][1] as Array).size()
	ok(p0 >= 2 and p0 <= 5 and p1 >= 2 and p1 <= 5, "the turning wake keeps 2..5 patches per arm",
		"%d / %d" % [p0, p1])
	ok(w.model.crossings() >= 1, "the turning wake crosses itself", "%d" % w.model.crossings())
	# the mesh still rides the swell while turning
	var dir: Vector2 = Ocean.DEFAULT_DIR
	var tr: Array = w.model.track()
	var track := PackedVector2Array()
	for d in tr:
		track.append((d as Dictionary)["p"])
	var err: Vector2 = surface_error(verts, SEA_T, SEA_WIND, dir, track, int(st["lane_stations"]))
	# a turning wake has a longer arm centreline than the track, so its samples are
	# further apart and the interpolation error is a little larger
	ok(err.x < 0.45, "the turning wake is on the swell too", "worst %.4f m" % err.x)


# ------------------------------------------------------------------ determinism

func _test_determinism() -> void:
	var flat := func(_p: Vector2) -> float: return 0.0
	var a = new_trail(20261231)
	a.set_height_fn(flat)
	var b = new_trail(20261231)
	b.set_height_fn(flat)
	var ca: Vector2 = run_straight(a, 6.0, 10.0, 0.0)
	var cb: Vector2 = run_straight(b, 6.0, 10.0, 0.0)
	run_turn(a, 6.0, 4.0, 0.0, 20.0, DT, ca)
	run_turn(b, 6.0, 4.0, 0.0, 20.0, DT, cb)
	ok(verts_of(surface_arrays(a)) == verts_of(surface_arrays(b)),
		"same seed + same history: identical vertex buffers")
	ok(cols_of(surface_arrays(a)) == cols_of(surface_arrays(b)),
		"same seed + same history: identical colours")
	ok(idx_of(surface_arrays(a)) == idx_of(surface_arrays(b)),
		"same seed + same history: identical indices")
	# a different seed changes the foam pattern, not the lane
	var c = new_trail(7)
	c.set_height_fn(flat)
	var cc: Vector2 = run_straight(c, 6.0, 10.0, 0.0)
	run_turn(c, 6.0, 4.0, 0.0, 20.0, DT, cc)
	var sa: Dictionary = a.stats()
	var sc: Dictionary = c.stats()
	ok((sc["arm_patches"][0] as Array) != (sa["arm_patches"][0] as Array)
		or (sc["arm_patches"][1] as Array) != (sa["arm_patches"][1] as Array),
		"a different seed lays a different patch pattern")
	# set_seed() resets the pattern
	c.set_seed(20261231)
	var cd: Vector2 = run_straight(c, 6.0, 10.0, 0.0)
	run_turn(c, 6.0, 4.0, 0.0, 20.0, DT, cd)
	ok(verts_of(surface_arrays(c)) == verts_of(surface_arrays(a)),
		"set_seed() replays the same wake")


# ------------------------------------------------------------------ NaN safety

func _test_nan_safety() -> void:
	var flat := func(_p: Vector2) -> float: return 0.0
	var w = new_trail()
	w.set_height_fn(flat)
	run_straight(w, 6.0, 6.0, 0.0)
	var before: int = w.model.alive_count()
	ok(w.push(Vector2(NAN, 0.0), 3.0, 0.0) == false, "push refuses a NaN position")
	ok(w.push(Vector2(0.0, 0.0), NAN, 0.0) == false, "push refuses a NaN speed")
	ok(w.model.alive_count() == before, "a refused push changes nothing")
	w.tick(NAN)
	w.tick(-1.0)
	ok(w.model.alive_count() == before, "tick() ignores NaN and negative deltas")
	w.tick(0.016)
	ok(w.mesh != null and not any_nan(verts_of(surface_arrays(w))), "the mesh stays finite")
	# a NaN height sampler
	w.set_height_fn(func(_p: Vector2) -> float: return NAN)
	w.rebuild_now()
	ok(not any_nan(verts_of(surface_arrays(w))), "a NaN height sampler leaves the mesh finite")
	# a NaN heading falls back to the ship's heading (none here) and stays finite
	var w2 = new_trail()
	w2.set_height_fn(flat)
	var p: Vector2 = Vector2.ZERO
	for i in 40:
		w2.push(p, 3.0, NAN, BEAM)
		w2.tick(DT)
		p += Vector2(0.0, -3.0) * DT
	ok(w2.mesh != null and not any_nan(verts_of(surface_arrays(w2))),
		"a NaN heading still builds a finite mesh")
	# clear()
	w2.clear()
	ok(w2.mesh == null and w2.model.alive_count() == 0, "clear() empties the wake")
	# the dirty path: push without tick is rebuilt by _process
	var w3 = new_trail()
	w3.set_height_fn(flat)
	run_straight(w3, 6.0, 4.0, 0.0)
	w3.mesh = null
	w3.push(Vector2(0.0, -20.0), 3.0, 0.0, BEAM)
	w3._process(0.016)
	ok(w3.mesh != null, "_process rebuilds a dirty mesh")


# ------------------------------------------------------------------ module rules

func _test_module_rules() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/render/wake_trail.gd")
	ok(src != "", "wake_trail.gd source readable")
	ok(src.begins_with("extends MeshInstance3D"), "wake_trail.gd extends MeshInstance3D")
	var hits: Array = []
	for token in ["randi(", "randf(", "randomize(", "Game.", "DB.", "Bus."]:
		if src.find(token) != -1:
			hits.append(token)
	ok(hits.is_empty(), "wake_trail.gd uses no global RNG and no autoload identifier", str(hits))
	ok(src.find("preload(\"res://scripts/render/wake_model.gd\")") != -1, "wake_trail.gd preloads the model")
	ok(src.find("preload(\"res://scripts/render/ocean.gd\")") != -1, "wake_trail.gd preloads the ocean")
	ok(src.find("Ocean.height(") != -1, "wake_trail.gd samples Ocean.height for the mesh")
	ok(src.find("func push(") != -1 and src.find("func tick(") != -1, "wake_trail.gd keeps push() and tick()")
	var sh: String = FileAccess.get_file_as_string("res://scripts/render/wake.gdshader")
	ok(sh.find("render_mode unshaded") != -1 and sh.find("blend_mix") != -1,
		"the wake shader is unshaded and blended")
	ok(sh.find("COLOR.a") != -1, "the wake shader fades with the vertex alpha")
	ok(sh.find("vnoise(") != -1 and sh.find("smoothstep(") != -1,
		"the wake shader breaks the foam up with noise")
	var shader_res = load("res://scripts/render/wake.gdshader")
	ok(shader_res != null and shader_res is Shader, "the wake shader loads")


# ------------------------------------------------------------------ run

func _run() -> void:
	_test_mesh_and_swell()
	_test_colours()
	_test_gate_and_life()
	_test_turning()
	_test_determinism()
	_test_nan_safety()
	_test_module_rules()
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
