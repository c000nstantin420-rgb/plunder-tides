extends RefCounted
## Procedural sea leviathan for Plunder Tides (wave 11, contract section B).
##
## A sea serpent that reads as a MONSTER from any angle: a spine curve 14..26 m long
## that arches out of the water in 5..7 humps with water between them, a blunt head
## with an upper tooth row, a hinged lower jaw with its own tooth row (9..13 teeth per
## side) that opens 0..28 deg, four paddle flippers at the neck and the tail base, a
## horizontal tail fluke that beats 0.35..0.6 Hz, and a dorsal ridge of 6..9 swept
## spines. Vertex colours only: no textures, no UVs, no materials. Same non-indexed
## triangle soup contract as monster_mesh.gd so main.gd's existing spawn code
## (`built["body"]`, `built["parts"][i]["mesh"|"offset"|"phase"|"amp"|"speed"]`,
## `radius`, `tris`, `verts`, `surface_h`, `seed_key`) works untouched.
##
## Pure and deterministic: no Node, no autoload, no print, no global RNG. `build(kind, seed)`
## keeps the frozen MonsterMesh result shape and ADDS keys (never renames):
##   length / size / humps / teeth_per_side / dorsal_spines / flippers / fluke_hz /
##   jaw_max_deg / spine (sampled spine curve) / jaw_pivot / fluke_offset
## "siren" is delegated to monster_mesh.gd so the siren spawn path is unchanged.
##
## Blood that reads (contract B.2), all pure seeds + closed-form samples:
##   blood_burst(seed, world_pos, local_hit) -> {cloud, droplets[15..30], wound}
##   blood_sample(burst, age)                -> {cloud_alpha, cloud_radius, droplets[], wound_alpha}
## Every blood colour goes through clamp_blood(): min channel >= 0.03, max <= 0.62, so
## no pure red and no blown-out orange ever reaches the water.

const MonsterMesh = preload("res://scripts/render/monster_mesh.gd")

const KIND_LEVIATHAN := "leviathan"
const KIND_KRAKEN := "kraken"
const KIND_SIREN := "siren"

# --- class bands (contract section B.1) -------------------------------------
const LENGTH_BAND := Vector2(14.0, 26.0)
const HUMPS_BAND := Vector2i(5, 7)
const TEETH_BAND := Vector2i(9, 13)
const JAW_MAX_DEG := 28.0
const FLIPPERS := 4
const FLUKE_HZ_BAND := Vector2(0.35, 0.60)
const SPINES_BAND := Vector2i(6, 9)
const MAX_VERTS := 10000
const MIN_PARTS := 3
const MAX_PARTS := 10

# --- geometry tuning (not frozen) -------------------------------------------
const BODY_LEN_BAND := Vector2(15.0, 20.4)   # body z extent before the fluke lobes
const U_NECK := 0.140                        # first hump (the head/neck crest)
const U_TAIL := 0.845                        # last hump
const SIDES_BODY := 12
const SIDES_LIMB := 8
const TROUGH_DEPTH := -2.65
const TAIL_Y := -0.40   # tail base just under the waterline so the fluke breaks the surface
const JAW_LEN := 2.00
const UPPER_TOOTH_LEN := 0.19
const LOWER_TOOTH_LEN := 0.18

# --- palette: light back, dark flank, pale belly (silhouette contrast) ------
const C_TOP := Color(0.094118, 0.145098, 0.137255)    # flank, dark
const C_BACK := Color(0.188235, 0.270588, 0.231373)   # back, mid
const C_BAND := Color(0.309804, 0.388235, 0.309804)   # back band, light
const C_BELLY := Color(0.407843, 0.450980, 0.403922)  # belly, pale
const C_FIN := Color(0.113725, 0.184314, 0.172549)
const C_FIN_EDGE := Color(0.301961, 0.384314, 0.317647)
const C_MOUTH := Color(0.349020, 0.137255, 0.145098)
const C_TOOTH := Color(0.847059, 0.811765, 0.705882)
const C_SPINE := Color(0.062745, 0.094118, 0.098039)
const C_SPINE_TIP := Color(0.329412, 0.380392, 0.278431)

# --- blood (contract section B.2) -------------------------------------------
const BLOOD_CLOUD_RADIUS := Vector2(1.2, 2.4)
const BLOOD_CLOUD_ALPHA := Vector2(0.30, 0.55)
const BLOOD_CLOUD_LIFE := Vector2(4.0, 7.0)
const BLOOD_CLOUD_R_MIN := Vector3(0.35, 0.05, 0.06)
const BLOOD_CLOUD_R_MAX := Vector3(0.55, 0.10, 0.10)
const BLOOD_DROPLETS := Vector2i(15, 30)
const BLOOD_DROP_LIFE := Vector2(0.6, 1.2)
const BLOOD_WOUND_LIFE := 20.0
const BLOOD_WOUND_ALPHA := 0.5
const BLOOD_MIN_CHANNEL := 0.03
const BLOOD_MAX_CHANNEL := 0.62
const BLOOD_GRAVITY := 9.8


# ----------------------------------------------------------------------- public

## Frozen-compatible entry point. "siren" still comes from monster_mesh.gd; every other
## kind (including "leviathan" and the legacy "kraken") builds the new leviathan.
static func build(kind: String = KIND_LEVIATHAN, seed_value: int = 1) -> Dictionary:
	if _canon_kind(kind) == KIND_SIREN:
		return MonsterMesh.build(KIND_SIREN, seed_value)
	return _build_leviathan(_canon_kind(kind), seed_value)


static func _canon_kind(kind: String) -> String:
	var k: String = kind.strip_edges().to_lower()
	if k == KIND_SIREN:
		return KIND_SIREN
	return KIND_LEVIATHAN


## The class contract, not a measurement: bands + counts the class must respect.
static func class_size() -> Dictionary:
	return {
		"length": LENGTH_BAND,
		"humps": HUMPS_BAND,
		"teeth_per_side": TEETH_BAND,
		"jaw_deg": Vector2(0.0, JAW_MAX_DEG),
		"flippers": FLIPPERS,
		"fluke_hz": FLUKE_HZ_BAND,
		"dorsal_spines": SPINES_BAND,
		"vertex_colours_only": true,
		"textures": 0,
		"max_verts": MAX_VERTS,
		"min_parts": MIN_PARTS,
		"max_parts": MAX_PARTS,
	}


## Body animation at time t (seconds), closed form, no state. `spec` may carry the
## per-build knobs {"fluke_hz", "humps", "jaw_max_deg"} taken from build() so the caller
## can drive every part from one call: fluke beat, jaw opening (0..28 deg), per-hump
## heave, slight spine sway. Deterministic: phase(t) twice gives the same numbers.
static func phase(t: float, spec: Dictionary = {}) -> Dictionary:
	var hz: float = clampf(float(spec.get("fluke_hz", 0.45)), FLUKE_HZ_BAND.x, FLUKE_HZ_BAND.y)
	var jaw_max: float = clampf(float(spec.get("jaw_max_deg", JAW_MAX_DEG)), 0.0, JAW_MAX_DEG)
	var humps: int = clampi(int(spec.get("humps", 6)), HUMPS_BAND.x, HUMPS_BAND.y)
	# jaw: 3.4 s cycle — open, hold, close, rest. Never negative, never over jaw_max.
	var jp: float = fposmod(t / 3.4, 1.0)
	var jaw_u: float = 0.0
	if jp < 0.22:
		jaw_u = smoothstep(0.0, 1.0, jp / 0.22)
	elif jp < 0.40:
		jaw_u = 1.0
	elif jp < 0.62:
		jaw_u = 1.0 - smoothstep(0.0, 1.0, (jp - 0.40) / 0.22)
	else:
		jaw_u = 0.0
	var fluke_ph: float = fposmod(t * hz, 1.0)
	var fluke_ang: float = deg_to_rad(22.0) * sin(TAU * fluke_ph)
	var dy: Array = []
	for k in humps:
		dy.append(0.11 * sin(TAU * (t * 0.55 + float(k) / float(humps))))
	return {
		"t": t,
		"fluke_hz": hz,
		"fluke_phase": fluke_ph,
		"fluke_angle": fluke_ang,
		"fluke_deg": rad_to_deg(fluke_ang),
		"jaw_unit": jaw_u,
		"jaw_deg": jaw_u * jaw_max,
		# signed rotation to apply to the jaw part about +X: negative swings the tip down
		"jaw_angle": -deg_to_rad(jaw_u * jaw_max),
		"jaw_max_deg": jaw_max,
		"hump_dy": dy,
		"hump_count": humps,
		"spine_sway": 0.035 * sin(TAU * t * 0.21),
		"swim": 0.5 + 0.5 * sin(TAU * t * 0.55),
	}


# --------------------------------------------------------------------- blood API

## Clamp one blood colour into the readability box: every channel in
## [0.03, 0.62]. No pure red, no channel that reads as fresh arterial paint.
static func clamp_blood(c: Color, alpha: float = 1.0) -> Color:
	return Color(
		clampf(c.r, BLOOD_MIN_CHANNEL, BLOOD_MAX_CHANNEL),
		clampf(c.g, BLOOD_MIN_CHANNEL, BLOOD_MAX_CHANNEL),
		clampf(c.b, BLOOD_MIN_CHANNEL, BLOOD_MAX_CHANNEL),
		clampf(alpha, 0.0, 1.0))


## Dark red water cloud: radius 1.2..2.4 m, alpha 0.30..0.55, life 4..7 s,
## tinted 0.35/0.05/0.06 .. 0.55/0.10/0.10.
static func blood_cloud(seed_value: int, pos: Vector3 = Vector3.ZERO) -> Dictionary:
	var rng: RandomNumberGenerator = _rng("blood_cloud", seed_value)
	var r: float = rng.randf_range(BLOOD_CLOUD_RADIUS.x, BLOOD_CLOUD_RADIUS.y)
	var a: float = rng.randf_range(BLOOD_CLOUD_ALPHA.x, BLOOD_CLOUD_ALPHA.y)
	var life: float = rng.randf_range(BLOOD_CLOUD_LIFE.x, BLOOD_CLOUD_LIFE.y)
	var t: float = rng.randf()
	var rgb := Vector3(
		lerpf(BLOOD_CLOUD_R_MIN.x, BLOOD_CLOUD_R_MAX.x, t),
		lerpf(BLOOD_CLOUD_R_MIN.y, BLOOD_CLOUD_R_MAX.y, t),
		lerpf(BLOOD_CLOUD_R_MIN.z, BLOOD_CLOUD_R_MAX.z, t))
	return {
		"pos": pos,
		"radius": r,
		"alpha": a,
		"life": life,
		"colour": clamp_blood(Color(rgb.x, rgb.y, rgb.z), a),
		"grow": r * rng.randf_range(0.30, 0.50),
		"fade_in": 0.45,
		"spin": rng.randf_range(-0.35, 0.35),
		"seed": seed_value,
	}


## 15..30 droplets thrown on closed-form parabolas, life 0.6..1.2 s each.
static func blood_droplets(seed_value: int, pos: Vector3 = Vector3.ZERO,
		count: int = 0) -> Array:
	var rng: RandomNumberGenerator = _rng("blood_drops", seed_value)
	var n: int = count if count > 0 else rng.randi_range(BLOOD_DROPLETS.x, BLOOD_DROPLETS.y)
	n = clampi(n, BLOOD_DROPLETS.x, BLOOD_DROPLETS.y)
	var out: Array = []
	for i in n:
		var ang: float = rng.randf_range(0.0, TAU)
		var out_s: float = rng.randf_range(1.4, 5.2)
		var up_s: float = rng.randf_range(2.6, 6.4)
		var life: float = rng.randf_range(BLOOD_DROP_LIFE.x, BLOOD_DROP_LIFE.y)
		var t: float = rng.randf()
		var rgb := Vector3(
			lerpf(BLOOD_CLOUD_R_MIN.x, BLOOD_CLOUD_R_MAX.x, t),
			lerpf(BLOOD_CLOUD_R_MIN.y, BLOOD_CLOUD_R_MAX.y, t),
			lerpf(BLOOD_CLOUD_R_MIN.z, BLOOD_CLOUD_R_MAX.z, t) * 0.9)
		out.append({
			"origin": pos + Vector3(rng.randf_range(-0.5, 0.5), 0.0, rng.randf_range(-0.5, 0.5)),
			"vel": Vector3(cos(ang) * out_s, up_s, sin(ang) * out_s),
			"life": life,
			"size": rng.randf_range(0.05, 0.13),
			"colour": clamp_blood(Color(rgb.x, rgb.y, rgb.z), rng.randf_range(0.55, 0.85)),
		})
	return out


## Wound mark stuck on the body: 20 s at alpha 0.5, dark, clamped.
static func wound_mark(seed_value: int, local: Vector3 = Vector3.ZERO) -> Dictionary:
	var rng: RandomNumberGenerator = _rng("blood_wound", seed_value)
	var t: float = rng.randf()
	var rgb := Vector3(
		lerpf(0.14, 0.24, t),
		lerpf(0.035, 0.055, t),
		lerpf(0.040, 0.060, t))
	return {
		"local": local,
		"radius": rng.randf_range(0.35, 0.75),
		"alpha": BLOOD_WOUND_ALPHA,
		"life": BLOOD_WOUND_LIFE,
		"colour": clamp_blood(Color(rgb.x, rgb.y, rgb.z), BLOOD_WOUND_ALPHA),
		"seed": seed_value,
	}


## One hit -> three effects: cloud, droplets, wound. Seeded, deterministic.
static func blood_burst(seed_value: int, pos: Vector3 = Vector3.ZERO,
		local: Vector3 = Vector3.ZERO) -> Dictionary:
	# the three sub-seeds are derived so they never collide and never consume
	# shared RNG state: burst(seed) stays stable whatever the caller asks for.
	return {
		"seed": seed_value,
		"pos": pos,
		"cloud": blood_cloud(seed_value * 3 + 1, pos),
		"droplets": blood_droplets(seed_value * 5 + 2, pos + Vector3(0.0, 0.4, 0.0)),
		"wound": wound_mark(seed_value * 7 + 3, local),
	}


## Droplet position on its parabola (no drag, water at origin.y).
static func droplet_pos(d: Dictionary, t: float) -> Vector3:
	var o: Vector3 = d["origin"]
	var v: Vector3 = d["vel"]
	return Vector3(o.x + v.x * t, o.y + v.y * t - 0.5 * BLOOD_GRAVITY * t * t, o.z + v.z * t)


## Closed-form sample of a burst at `age` seconds. Everything a renderer needs:
## cloud alpha/radius, the droplets still in the air, the wound alpha.
static func blood_sample(burst: Dictionary, age: float) -> Dictionary:
	var cloud: Dictionary = burst["cloud"]
	var c_life: float = float(cloud["life"])
	var c_fade: float = clampf(age / 0.45, 0.0, 1.0)
	var c_out: float = clampf(1.0 - age / c_life, 0.0, 1.0)
	var c_alpha: float = float(cloud["alpha"]) * c_fade * pow(c_out, 0.7)
	var c_radius: float = float(cloud["radius"]) * (0.55 + 0.45 * clampf(age / 1.8, 0.0, 1.0))
	var drops: Array = []
	for d in burst["droplets"]:
		var dd: Dictionary = d
		if age <= float(dd["life"]):
			var p: Vector3 = droplet_pos(dd, age)
			drops.append({
				"pos": p,
				"size": float(dd["size"]),
				"alpha": clampf(1.0 - age / float(dd["life"]), 0.0, 1.0) * 0.85,
				"colour": dd["colour"],
			})
	var wound: Dictionary = burst["wound"]
	var w_alpha: float = float(wound["alpha"]) if age <= float(wound["life"]) else 0.0
	return {
		"cloud_alpha": c_alpha,
		"cloud_radius": c_radius,
		"cloud_colour": cloud["colour"],
		"droplets": drops,
		"wound_alpha": w_alpha,
		"wound_colour": wound["colour"],
	}


# ---------------------------------------------------------------- determinism

static func _rng(kind: String, seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_of(kind, seed_value)
	return rng


static func _seed_of(kind: String, seed_value: int) -> int:
	var h: int = 5381
	for i in kind.length():
		h = ((h * 33) ^ kind.unicode_at(i)) & 0x7FFFFFFF
	var s: int = seed_value & 0x7FFFFFFF
	h = ((h * 33) ^ s) & 0x7FFFFFFF
	h = ((h * 33) ^ ((s >> 13) | 1)) & 0x7FFFFFFF
	return maxi(h, 1)


# ------------------------------------------------------------------ build

static func _build_leviathan(kind: String, seed_value: int) -> Dictionary:
	var rng: RandomNumberGenerator = _rng(kind, seed_value)
	var length: float = rng.randf_range(BODY_LEN_BAND.x, BODY_LEN_BAND.y)
	var humps: int = rng.randi_range(HUMPS_BAND.x, HUMPS_BAND.y)
	var teeth: int = rng.randi_range(TEETH_BAND.x, TEETH_BAND.y)
	var spines: int = rng.randi_range(SPINES_BAND.x, SPINES_BAND.y)
	var fluke_hz: float = snappedf(rng.randf_range(FLUKE_HZ_BAND.x, FLUKE_HZ_BAND.y), 0.01)
	var r_max: float = rng.randf_range(1.05, 1.20)
	var y_head: float = rng.randf_range(0.42, 0.52)
	var y_mid: float = rng.randf_range(0.18, 0.26)
	var y_snout: float = rng.randf_range(0.40, 0.50)
	var band_ph: float = rng.randf_range(0.0, TAU)
	var phase0: float = rng.randf_range(0.0, TAU)

	var us: Array = _u_samples(humps)
	var ys: Array = []
	var rxs: Array = []
	var rys: Array = []
	for u in us:
		var r: float = r_max * _radius_factor(float(u))
		ys.append(_spine_y(float(u), humps, y_head, y_mid, y_snout))
		rxs.append(r)
		rys.append(r * 0.86)

	var body: Array = _new_buf()
	_body_surface(body, us, ys, rxs, rys, length, humps, band_ph)
	_upper_teeth(body, us, ys, rxs, rys, length, teeth, y_head - 0.52 * r_max)
	_dorsal_spines(body, us, ys, rxs, rys, length, spines, humps)
	_cap_ends(body, us, ys, rxs, rys, length)

	# ---- parts: jaw, 4 flippers, fluke (main.gd's existing loop animates them all)
	var parts: Array = []
	var z_snout: float = -length * 0.5
	# the mouth always fits the head zone (u < U_NECK) whatever the body length is
	var jaw_pivot := Vector3(0.0, 0.0, z_snout + 0.115 * length)
	var jaw_scale: float = 0.105 * length / JAW_LEN
	var u_h: float = clampf((jaw_pivot.z + length * 0.5) / length, 0.0, 1.0)
	jaw_pivot.y = _spine_y(u_h, humps, y_head, y_mid, y_snout) \
		- r_max * _radius_factor(u_h) * 0.86 * 0.45
	parts.append(_make_part(_jaw_mesh(teeth, r_max, jaw_scale), jaw_pivot, 0.0 + phase0,
		deg_to_rad(JAW_MAX_DEG * 0.5), 0.9, "jaw"))

	# flippers: front pair at the neck crest, rear pair at the last crest
	var front_u: float = U_NECK
	var rear_u: float = U_TAIL
	for i in 2:
		var fu: float = front_u if i == 0 else rear_u
		var off_y: float = _spine_y(fu, humps, y_head, y_mid, y_snout) - 0.18
		var off_z: float = -length * 0.5 + fu * length
		var fx: float = r_max * _radius_factor(fu) * 0.78
		var flen: float = 2.55 if i == 0 else 1.95
		for sgn in [-1.0, 1.0]:
			var ph: float = phase0 + (0.0 if i == 0 else 2.1) + (0.0 if sgn > 0.0 else PI)
			parts.append(_make_part(_flipper_mesh(sgn, flen, i == 0),
				Vector3(sgn * fx, off_y, off_z), ph, 0.26, 1.35 if i == 0 else 1.15,
				"flipper"))

	var tail_y: float = _spine_y(1.0, humps, y_head, y_mid, y_snout)
	var fluke_off := Vector3(0.0, tail_y + r_max * 0.06, length * 0.5 - 0.30)
	parts.append(_make_part(_fluke_mesh(), fluke_off, phase0 + 0.7, 0.40,
		TAU * fluke_hz, "fluke"))

	var body_mesh: ArrayMesh = _mesh_of(body)
	var tris: int = 0
	var verts: int = 0
	var st: Array = _stats(body_mesh)
	tris += int(st[1])
	verts += int(st[0])
	for p in parts:
		var ps: Array = _stats(p["mesh"])
		tris += int(ps[1])
		verts += int(ps[0])

	# measured length: z extent of body + parts in node space
	var zb_min: float = 1e9
	var zb_max: float = -1e9
	for v in _verts(body_mesh):
		zb_min = minf(zb_min, v.z)
		zb_max = maxf(zb_max, v.z)
	for p in parts:
		var off: Vector3 = p["offset"]
		for v in _verts(p["mesh"]):
			zb_min = minf(zb_min, v.z + off.z)
			zb_max = maxf(zb_max, v.z + off.z)

	return {
		# frozen MonsterMesh result shape
		"body": body_mesh,
		"parts": parts,
		"radius": _footprint(body_mesh, parts),
		"tris": tris,
		"verts": verts,
		"surface_h": _top_y(body_mesh),
		"seed_key": "%s:%d" % [kind, seed_value],
		# additions (contract B.1)
		"kind": kind,
		"seed": seed_value,
		"length": zb_max - zb_min,
		"humps": humps,
		"teeth_per_side": teeth,
		"dorsal_spines": spines,
		"flippers": FLIPPERS,
		"fluke_hz": fluke_hz,
		"jaw_max_deg": JAW_MAX_DEG,
		"jaw_pivot": jaw_pivot,
		"fluke_offset": fluke_off,
		"spine": _spine_samples(us, ys, rxs, rys, length, humps),
		"size": {
			"length": zb_max - zb_min,
			"humps": humps,
			"teeth_per_side": teeth,
			"dorsal_spines": spines,
			"flippers": FLIPPERS,
			"fluke_hz": fluke_hz,
			"jaw_max_deg": JAW_MAX_DEG,
			"verts": verts,
			"tris": tris,
			"radius": _footprint(body_mesh, parts),
			"surface_h": _top_y(body_mesh),
			"parts": parts.size(),
		},
	}


## Ring parameters: 5 head samples, 9 per hump spacing (so every crest is an exact ring
## and every trough is bracketed), then 8 tail samples.
static func _u_samples(humps: int) -> Array:
	var us: Array = []
	for i in 5:
		us.append(U_NECK * float(i) / 5.0)
	for k in humps - 1:
		for s in 9:
			us.append(U_NECK + (U_TAIL - U_NECK) * (float(k) + float(s) / 9.0) / float(humps - 1))
	us.append(U_TAIL)
	for i in range(1, 9):
		us.append(U_TAIL + (1.0 - U_TAIL) * float(i) / 8.0)
	return us


## Hump profile: crest at every integer p, trough at every half-integer, waterline at
## |p| ~= 0.28 so roughly 56 % of each hump spacing sits above the surface.
static func _hump_w(u: float, humps: int) -> float:
	var p: float = (u - U_NECK) / (U_TAIL - U_NECK) * float(humps - 1)
	var x: float = 0.5 * (cos(TAU * p) + 1.0)
	return pow(clampf(x, 0.0, 1.0), 0.63)


static func _spine_y(u: float, humps: int, y_head: float, y_mid: float, y_snout: float) -> float:
	if u < U_NECK:
		return lerpf(y_snout, y_head, smoothstep(0.0, 1.0, u / U_NECK))
	if u > U_TAIL:
		var t: float = (u - U_TAIL) / (1.0 - U_TAIL)
		return lerpf(y_mid, TAIL_Y, smoothstep(0.0, 1.0, t))
	var tt: float = (u - U_NECK) / (U_TAIL - U_NECK)
	var y_hi: float = lerpf(y_head, y_mid, smoothstep(0.0, 1.0, tt))
	return TROUGH_DEPTH + (y_hi - TROUGH_DEPTH) * _hump_w(u, humps)


static func _radius_factor(u: float) -> float:
	var keys: Array = [0.00, 0.60, 0.07, 0.96, 0.16, 0.86, 0.45, 1.00,
		0.70, 0.82, 0.88, 0.44, 1.00, 0.16]
	for i in range(0, keys.size(), 2):
		if u <= float(keys[i]):
			if i == 0:
				return float(keys[1])
			var u0: float = float(keys[i - 2])
			var r0: float = float(keys[i - 1])
			var r1: float = float(keys[i + 1])
			return lerpf(r0, r1, clampf((u - u0) / maxf(float(keys[i]) - u0, 1e-6), 0.0, 1.0))
	return float(keys[keys.size() - 1])


static func _spine_samples(us: Array, ys: Array, rxs: Array, rys: Array, length: float,
		humps: int) -> Array:
	var out: Array = []
	for i in us.size():
		out.append({
			"u": float(us[i]),
			"z": -length * 0.5 + float(us[i]) * length,
			"y": float(ys[i]),
			"rx": float(rxs[i]),
			"ry": float(rys[i]),
			"top": float(ys[i]) + float(rys[i]),
		})
	return out


# ------------------------------------------------------------------ body mesh

static func _body_colour(u: float, sin_a: float, band_ph: float, humps: int) -> Color:
	var stripe: float = 0.5 + 0.5 * cos(TAU * u * float(humps) * 2.0 + band_ph)
	if sin_a > 0.45:
		return _mix(C_BACK, C_BAND, 0.30 + 0.55 * stripe)
	if sin_a > -0.25:
		return _mix(C_TOP, C_BACK, 0.20 * stripe)
	return _mix(C_BELLY, C_TOP, 0.25 * clampf(-sin_a, 0.0, 1.0))


static func _ring_pts(cy: float, cz: float, rx: float, ry: float, sides: int) -> Array:
	var pts: Array = []
	for s in sides:
		var a: float = TAU * float(s) / float(sides)
		pts.append(Vector3(cos(a) * rx, cy + sin(a) * ry, cz))
	return pts


static func _body_surface(out: Array, us: Array, ys: Array, rxs: Array, rys: Array,
		length: float, humps: int, band_ph: float) -> void:
	var n: int = us.size()
	for k in n - 1:
		var ua: float = float(us[k])
		var ub: float = float(us[k + 1])
		var za: float = -length * 0.5 + ua * length
		var zb: float = -length * 0.5 + ub * length
		var pa: Array = _ring_pts(float(ys[k]), za, float(rxs[k]), float(rys[k]), SIDES_BODY)
		var pb: Array = _ring_pts(float(ys[k + 1]), zb, float(rxs[k + 1]), float(rys[k + 1]), SIDES_BODY)
		var axis := Vector3(0.0, (float(ys[k]) + float(ys[k + 1])) * 0.5, (za + zb) * 0.5)
		for s in SIDES_BODY:
			var s2: int = (s + 1) % SIDES_BODY
			var a: Vector3 = pa[s]
			var b: Vector3 = pa[s2]
			var c: Vector3 = pb[s2]
			var d: Vector3 = pb[s]
			var sa1: float = sin(TAU * float(s) / float(SIDES_BODY))
			var sa2: float = sin(TAU * float(s2) / float(SIDES_BODY))
			var ca: Color = _body_colour(ua, sa1, band_ph, humps)
			var cb: Color = _body_colour(ua, sa2, band_ph, humps)
			var cc: Color = _body_colour(ub, sa2, band_ph, humps)
			var cd: Color = _body_colour(ub, sa1, band_ph, humps)
			var mid: Vector3 = (a + b + c + d) * 0.25
			var want: Vector3 = mid - axis
			if want.length_squared() < 1e-8:
				want = a - axis
			_quad(out, a, b, c, d, ca, cb, cc, cd, want)


## Close the nose and the tail stump so no hole shows if a wave drops.
static func _cap_ends(out: Array, us: Array, ys: Array, rxs: Array, rys: Array,
		length: float) -> void:
	var n: int = us.size()
	var p0: Array = _ring_pts(float(ys[0]), -length * 0.5, float(rxs[0]), float(rys[0]), SIDES_BODY)
	_fan(out, p0, Vector3(0.0, float(ys[0]) - 0.05, -length * 0.5 - 0.55), C_BACK,
		Vector3(0.0, 0.0, -1.0))
	var p1: Array = _ring_pts(float(ys[n - 1]), length * 0.5,
		float(rxs[n - 1]), float(rys[n - 1]), SIDES_BODY)
	_fan(out, p1, Vector3(0.0, float(ys[n - 1]), length * 0.5 + 0.30), C_TOP,
		Vector3(0.0, 0.0, 1.0))


## Upper tooth row, rooted on one flat gum line so every tooth in the row hangs to the
## same depth (a ragged row reads as noise, and it also keeps the row countable).
static func _upper_teeth(out: Array, us: Array, ys: Array, rxs: Array, rys: Array,
		length: float, teeth: int, y_row: float) -> void:
	var z_back: float = -length * 0.5 + 0.105 * length
	var z_front: float = -length * 0.5 + 0.42
	for k in teeth:
		var t: float = float(k) / float(maxi(teeth - 1, 1))
		var z: float = lerpf(z_back, z_front, t)
		var u: float = clampf((z + length * 0.5) / length, 0.0, 1.0)
		var i: int = _ring_index(us, u)
		var rx: float = float(rxs[i])
		for sgn in [-1.0, 1.0]:
			var root := Vector3(sgn * rx * 0.75, y_row, z)
			_pyramid(out, root, 0.055, UPPER_TOOTH_LEN, Vector3(0.0, 0.0, 0.07),
				C_TOOTH, C_TOOTH, Vector3.DOWN, sgn)


## Dorsal ridge: one spine on every hump crest (extras bracket a crest by 0.14 hump
## spacings), never in a trough -- a spike between two humps fills the water gap and
## the silhouette stops reading as humps.
static func _dorsal_spines(out: Array, us: Array, ys: Array, rxs: Array, rys: Array,
		length: float, spines: int, humps: int) -> void:
	var spacing: float = (U_TAIL - U_NECK) / float(maxi(humps - 1, 1))
	for k in spines:
		var crest: int = k % humps
		var extra: int = int(k / humps)
		var poff: float = 0.0
		if extra > 0:
			poff = 0.14 * (1.0 if (k % 2 == 0) else -1.0) * float((extra + 1) / 2)
		var u: float = clampf(U_NECK + spacing * (float(crest) + poff), 0.0, 1.0)
		var i: int = _ring_index(us, u)
		var z: float = float(us[i]) * length - length * 0.5
		var base := Vector3(0.0, float(ys[i]) + float(rys[i]) * 0.74, z)
		var tt: float = float(crest) / float(maxi(humps - 1, 1))
		var h: float = clampf(lerpf(0.78, 0.44, absf(tt - 0.38) * 1.4)
			* (0.85 + 0.25 * sin(float(k) * 1.9)), 0.34, 0.82)
		_pyramid(out, base, 0.16, h, Vector3(0.0, 0.0, 0.55), C_SPINE, C_SPINE_TIP,
			Vector3.UP, 1.0)


static func _ring_index(us: Array, u: float) -> int:
	var best: int = 0
	var bd: float = 1e9
	for i in us.size():
		var d: float = absf(float(us[i]) - u)
		if d < bd:
			bd = d
			best = i
	return best


# ------------------------------------------------------------------- part meshes

static func _make_part(mesh: ArrayMesh, offset: Vector3, ph: float, amp: float,
		speed: float, kind: String) -> Dictionary:
	return {
		# frozen part shape
		"mesh": mesh, "offset": offset, "phase": ph, "amp": amp, "speed": speed,
		# addition: so the caller can drive the joint exactly instead of bobbing
		"kind": kind,
	}


## Lower jaw authored in LOCAL space with the pivot (hinge) at the origin. It extends
## forward along -Z (Godot's forward), a flattened trough whose inner (upper) faces are
## mouth colour, with `teeth` per side on the rim pointing up.
static func _jaw_mesh(teeth: int, r_max: float, scale_z: float) -> ArrayMesh:
	var out: Array = _new_buf()
	var zs: float = maxf(scale_z, 0.4)
	var n_ring: int = 6
	var rings: Array = []
	for i in n_ring:
		var t: float = float(i) / float(n_ring - 1)
		var z: float = -JAW_LEN * t * zs
		var rx: float = lerpf(0.62, 0.26, pow(t, 0.85)) * (r_max / 1.12)
		var ry: float = lerpf(0.26, 0.13, t)
		var cy: float = lerpf(-0.10, -0.06, t)
		rings.append(_ring_pts(cy, z, rx, ry, SIDES_LIMB))
	for k in n_ring - 1:
		var pa: Array = rings[k]
		var pb: Array = rings[k + 1]
		var axis := Vector3(0.0, -0.08, -JAW_LEN * zs * (float(k) + 0.5) / float(n_ring - 1))
		for s in SIDES_LIMB:
			var s2: int = (s + 1) % SIDES_LIMB
			var a: Vector3 = pa[s]
			var b: Vector3 = pa[s2]
			var c: Vector3 = pb[s2]
			var d: Vector3 = pb[s]
			var inner1: float = sin(TAU * float(s) / float(SIDES_LIMB))
			var inner2: float = sin(TAU * float(s2) / float(SIDES_LIMB))
			var ca: Color = _mix(C_MOUTH, C_FIN, 0.55) if inner1 > 0.15 else C_FIN
			var cb: Color = _mix(C_MOUTH, C_FIN, 0.55) if inner2 > 0.15 else C_FIN
			var mid: Vector3 = (a + b + c + d) * 0.25
			_quad(out, a, b, c, d, ca, cb, ca, cb, mid - axis)
	# tip cap
	_fan(out, rings[n_ring - 1], Vector3(0.0, -0.06, -JAW_LEN * zs - 0.14), C_FIN,
		Vector3(0.0, 0.0, -1.0))
	# teeth, one row per side, pointing up (+y), leaning slightly back
	var z_back: float = -0.22
	var z_front: float = -JAW_LEN + 0.16
	for k in teeth:
		var t: float = float(k) / float(maxi(teeth - 1, 1))
		var z: float = lerpf(z_back, z_front, t) * zs
		var uj: float = clampf(-z / (JAW_LEN * zs), 0.0, 1.0)
		var rx: float = lerpf(0.62, 0.26, pow(uj, 0.85)) * (r_max / 1.12)
		for sgn in [-1.0, 1.0]:
			var root := Vector3(sgn * (rx - 0.07), 0.02, z)
			_pyramid(out, root, 0.055, LOWER_TOOTH_LEN, Vector3(0.0, 0.0, 0.07),
				C_TOOTH, C_TOOTH, Vector3.UP, sgn)
	return _mesh_of(out)


## Paddle flipper: LOCAL space, pivot at the root, reaching outward along ±X, swept
## back (+Z) and lifted slightly so the blade shows at the waterline.
static func _flipper_mesh(sgn: float, flen: float, front: bool) -> ArrayMesh:
	var out: Array = _new_buf()
	var n_ring: int = 7
	var rings: Array = []
	var chord: Array = []
	for i in n_ring:
		var s: float = float(i) / float(n_ring - 1)
		var c := Vector3(sgn * (0.15 + flen * s), 0.06 - 0.42 * s - 0.10 * s * s,
			(-0.30 if front else 0.15) * s + 0.75 * s * s)
		var w: float = 0.62 * pow(clampf(sin(PI * clampf(s * 0.86 + 0.10, 0.0, 1.0)), 0.0, 1.0), 0.62)
		w = maxf(w, 0.09)
		var th: float = 0.10 * (1.0 - 0.65 * s)
		var pts: Array = []
		for k in SIDES_LIMB:
			var a: float = TAU * float(k) / float(SIDES_LIMB)
			pts.append(c + Vector3(0.0, sin(a) * th, cos(a) * w))
		rings.append(pts)
		chord.append(c)
	for i in n_ring - 1:
		var pa: Array = rings[i]
		var pb: Array = rings[i + 1]
		var axis: Vector3 = (chord[i] + chord[i + 1]) * 0.5
		for k in SIDES_LIMB:
			var k2: int = (k + 1) % SIDES_LIMB
			var a: Vector3 = pa[k]
			var b: Vector3 = pa[k2]
			var c2: Vector3 = pb[k2]
			var d: Vector3 = pb[k]
			var sn: float = sin(TAU * float(k) / float(SIDES_LIMB))
			var col: Color = _mix(C_FIN, C_FIN_EDGE, clampf(0.45 + 0.55 * sn, 0.0, 1.0))
			var mid: Vector3 = (a + b + c2 + d) * 0.25
			_quad(out, a, b, c2, d, col, col, col, col, mid - axis)
	_fan(out, rings[n_ring - 1], chord[n_ring - 1] + Vector3(sgn * 0.35, 0.02, 0.25),
		C_FIN_EDGE, Vector3(sgn, 0.0, 0.3))
	return _mesh_of(out)


## Horizontal tail fluke: LOCAL space, pivot at the origin, two swept lobes along ±X
## and back along +Z. Beats about the X axis (the part's rotation.x).
static func _fluke_mesh() -> ArrayMesh:
	var out: Array = _new_buf()
	for sgn in [-1.0, 1.0]:
		var n_ring: int = 6
		var rings: Array = []
		var chord: Array = []
		for i in n_ring:
			var s: float = float(i) / float(n_ring - 1)
			var c := Vector3(sgn * (0.10 + 3.05 * s), 0.95 * s, 0.20 + 1.35 * pow(s, 1.40))
			var w: float = 0.90 * (1.0 - 0.82 * s)
			var th: float = 0.11 * (1.0 - 0.70 * s)
			var pts: Array = []
			for k in SIDES_LIMB:
				var a: float = TAU * float(k) / float(SIDES_LIMB)
				pts.append(c + Vector3(0.0, sin(a) * th, cos(a) * w))
			rings.append(pts)
			chord.append(c)
		for i in n_ring - 1:
			var pa: Array = rings[i]
			var pb: Array = rings[i + 1]
			var axis: Vector3 = (chord[i] + chord[i + 1]) * 0.5
			for k in SIDES_LIMB:
				var k2: int = (k + 1) % SIDES_LIMB
				var a: Vector3 = pa[k]
				var b: Vector3 = pa[k2]
				var c2: Vector3 = pb[k2]
				var d: Vector3 = pb[k]
				var col: Color = _mix(C_FIN, C_FIN_EDGE, 0.55 if sin(TAU * float(k) / float(SIDES_LIMB)) > 0.2 else 0.15)
				var mid: Vector3 = (a + b + c2 + d) * 0.25
				_quad(out, a, b, c2, d, col, col, col, col, mid - axis)
		var tip_c: Vector3 = chord[n_ring - 1] + Vector3(sgn * 0.24, 0.0, 0.42)
		_fan(out, rings[n_ring - 1], tip_c, C_FIN_EDGE, Vector3(sgn, 0.0, 0.4))
	# root block closing the tail stump
	var root_pts: Array = _ring_pts(0.0, 0.0, 0.36, 0.12, SIDES_LIMB)
	_fan(out, root_pts, Vector3(0.0, 0.0, -0.35), C_FIN, Vector3(0.0, 0.0, -1.0))
	return _mesh_of(out)


# ------------------------------------------------------------------ primitives

static func _new_buf() -> Array:
	return [[], [], []]


static func _push(out: Array, v: Vector3, n: Vector3, c: Color) -> void:
	(out[0] as Array).append(v)
	(out[1] as Array).append(n)
	(out[2] as Array).append(c)


static func _mix(a: Color, b: Color, t: float) -> Color:
	var k: float = clampf(t, 0.0, 1.0)
	return Color(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1.0)


## One flat-shaded triangle with per-vertex colours. Godot derives a face normal as
## (c - a) x (b - a), so the winding is flipped whenever that points away from `want`.
static func _tri(out: Array, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color,
		cc: Color, want: Vector3) -> void:
	var nrm: Vector3 = (c - a).cross(b - a)
	if nrm.length_squared() < 1e-12:
		return
	nrm = nrm.normalized()
	var p1: Vector3 = b
	var p2: Vector3 = c
	var c1: Color = cb
	var c2: Color = cc
	if nrm.dot(want) < 0.0:
		p1 = c
		p2 = b
		c1 = cc
		c2 = cb
		nrm = -nrm
	_push(out, a, nrm, ca)
	_push(out, p1, nrm, c1)
	_push(out, p2, nrm, c2)


static func _quad(out: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ca: Color,
		cb: Color, cc: Color, cd: Color, want: Vector3) -> void:
	_tri(out, a, b, c, ca, cb, cc, want)
	_tri(out, a, c, d, ca, cc, cd, want)


static func _fan(out: Array, pts: Array, apex: Vector3, col: Color, want: Vector3) -> void:
	var n: int = pts.size()
	for s in n:
		_tri(out, apex, pts[s], pts[(s + 1) % n], col, col, col, want)


## Four-sided spike: a tooth or a dorsal spine. `up` is the spike axis, `lean` bends
## the tip back; `sgn` mirrors the base so teeth sit on their rim cleanly.
static func _pyramid(out: Array, base: Vector3, half: float, height: float,
		lean: Vector3, col_base: Color, col_tip: Color, up: Vector3, sgn: float) -> void:
	var ax: Vector3 = Vector3.RIGHT
	var az: Vector3 = Vector3(0.0, 0.0, 1.0) * sgn
	var c0: Vector3 = base - ax * half - az * half
	var c1: Vector3 = base + ax * half - az * half
	var c2: Vector3 = base + ax * half + az * half
	var c3: Vector3 = base - ax * half + az * half
	var apex: Vector3 = base + up * height + lean * height
	var corners: Array = [c0, c1, c2, c3]
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		var out_dir: Vector3 = ((a + b) * 0.5 - base)
		if out_dir.length_squared() < 1e-8:
			out_dir = ax
		_tri(out, a, b, apex, col_base, col_base, col_tip, out_dir + up * 0.35)


static func _mesh_of(buf: Array) -> ArrayMesh:
	var verts := PackedVector3Array(buf[0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(buf[1])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(buf[2])
	var n: int = verts.size()
	var indices := PackedInt32Array()
	indices.resize(n)
	for i in n:
		indices[i] = i
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# --------------------------------------------------------------- measurement

static func _verts(mesh: ArrayMesh) -> PackedVector3Array:
	if mesh == null or mesh.get_surface_count() == 0:
		return PackedVector3Array()
	var arr: Array = mesh.surface_get_arrays(0)
	return arr[Mesh.ARRAY_VERTEX]


static func _stats(mesh: ArrayMesh) -> Array:
	var v: int = 0
	var t: int = 0
	if mesh == null:
		return [0, 0]
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		v += vs.size()
		var idx: Variant = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
		if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
			t += int((idx as PackedInt32Array).size() / 3)
		else:
			t += int(vs.size() / 3)
	return [v, t]


static func _top_y(mesh: ArrayMesh) -> float:
	var y: float = 0.0
	for v in _verts(mesh):
		y = maxf(y, v.y)
	return y


static func _footprint(body_mesh: ArrayMesh, parts: Array) -> float:
	var r: float = 0.0
	for v in _verts(body_mesh):
		r = maxf(r, sqrt(v.x * v.x + v.z * v.z))
	for p in parts:
		var off: Vector3 = p["offset"]
		for v in _verts(p["mesh"]):
			var w: Vector3 = v + off
			r = maxf(r, sqrt(w.x * w.x + w.z * w.z))
	return r
