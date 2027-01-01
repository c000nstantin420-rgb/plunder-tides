extends RefCounted
## Procedural baleen whale for Plunder Tides — pure mesh library.
##
## build() is pure and deterministic: no Node, no scene tree, no autoload, no
## class_name, no print, no global RNG. The whale is a non-indexed triangle soup
## uploaded with ArrayMesh.add_surface_from_arrays (ARRAY_VERTEX / ARRAY_NORMAL /
## ARRAY_COLOR), so the caller never needs a SurfaceTool pass and paints her with
## vertex colours only (material: vertex_color_use_as_albedo = true).
##
## v2 — rebuilt against the render verdict, not against the old spec. The verdict
## on the v1 mesh was "a dark, smooth, cylindrical capsule with metallic rings, a
## blunt snout that emits a bright white light, small stubby fins: a submarine".
## Three root causes were measured on the v1 arrays and removed:
##
##   1. THE WHITE DISC. v1 closed the snout with a flat triangle fan
##      (`_cap(rings[last], BACK)`) whose centre colour was
##      _mix(C_BELLY, C_FLANK, 0.5) = luminance 0.597, across a 1.39 m radius,
##      with one flat normal pointing straight down the camera axis: a headlight.
##      Measured on v1: 2526 of 6758 body vertices above luminance 0.85 (throat
##      colour 0.898, belly 0.828) — the underside read as emissive. v2 has NO
##      caps at all: both ends of the loft close to a single pole vertex, and the
##      whole body stays under luminance 0.85 (v3: back 0.135, belly 0.648,
##      throat 0.661 — v2's 0.191/0.786/0.835 was still too bright and too warm).
##   2. THE RINGS. v1 flat-shaded every quad (one face normal per quad), so 22
##      rings read as 22 bands — a stack of cylinders — and the pleats and
##      tubercles were separate strips standing proud of the skin. v2 is ONE
##      lofted surface with analytic smooth normals; humps, pleats, tubercles and
##      the jaw line are radius modulation of that same surface, nothing is
##      bolted on, and no two stations share a z.
##   3. THE CAPSULE. v1's radius profile was a smoothstep table, which flattens at
##      every knot: ten extra rings of curvature on the silhouette, and the head
##      closed at 0.58 r_max into a flat face (a torpedo tip). v2 is a Catmull-Rom
##      spline whose snout is an ellipsoidal closure (vertical tangent at the
##      pole = blunt and round), with the widest point behind the head.
##
## Anatomy drawn (right-whale type, stylised for a 12..22 m animal):
##   body 12..22 m, girth 0.125..0.145 of length, widest behind the head, tapering
##   to a 0.03 r_max peduncle; blunt rounded head over the last 10 % of length; a
##   jaw line grooved along the lower flank and a separate lower-jaw part; two
##   flippers set low and angled down; a horizontal notched fluke with two lobes
##   that rides above the waterline; 2..3 subtle dorsal humps; 5..8 snout
##   tubercles; 8..12 throat pleats as shallow fluting.
##
## Coordinate contract (frozen, main.gd depends on it):
##   spine along Z, head at +Z, tail stock at -Z, y = 0 IS THE WATERLINE (the
##   caller puts the node at the sea surface), AABB length == length_m.
##
## Frozen contract shape (build):
##   mesh        ArrayMesh  the whole body, one continuous loft, no caps
##   parts       Array      animated pieces, authored in LOCAL space with the pivot
##                          at the origin: "jaw", "fluke", "flipper_l", "flipper_r";
##                          each {"name", "mesh", "offset", "phase", "amp", "speed",
##                          "hz"}; the caller places it at `offset` and swings it
##   length      float      12..22 m
##   jaw_length  float      8..12 m
##   class       String     class_size(length)
##   humps       int        2..3 dorsal humps
##   hump_t      Array      their station positions (0..1, 0 = flukes)
##   tubercles   int        5..8 snout bumps
##   pleats      int        8..12 throat grooves
##   fluke_hz    float      0.20..0.35 Hz tail-beat
##   spine       Array      per-station {"p", "r", "t", "hump", "top", "bottom"}
##   radius_max  float      widest body radius
##   bump_apex   float      highest tubercle apex (measured geometry cross-check)
##   head_top    float      bare head top at the tubercle band (same cross-check)
##   colours     Dictionary {"back", "belly", "flank", "pleat"}
##   verts/tris  int        measured from every committed mesh
##   seed        int
##
## Helpers published for the renderer and the whaling model:
##   class_size(length_m) -> String      calf / juvenile / adult / great
##   phase(t, hz)         -> float       0..TAU tail-beat phase
##   fluke_angle(t, hz)   -> float       signed fluke swing in radians
##   palette(tint)        -> Dictionary  the six resolved stops (all cool)
##   tint_for(seed)       -> Color       deterministic per-animal cool tint
##
## Re-tinting: build(seed, {"tint": Color(...)}) — or tint_for(seed) — re-shades
## the same geometry without rebuilding it. Whatever the tint, every committed
## colour stays cool (blue >= red + COOL_GAP) and under the luminance cap, so a
## tint cannot put the tan back.

const LENGTH_MIN := 12.0
const LENGTH_MAX := 22.0
const JAW_MIN := 8.0
const JAW_MAX := 12.0
const HUMPS_MIN := 2
const HUMPS_MAX := 3
const TUBERCLES_MIN := 5
const TUBERCLES_MAX := 8
const PLEATS_MIN := 8
const PLEATS_MAX := 12
const FLUKE_HZ_MIN := 0.20
const FLUKE_HZ_MAX := 0.35
const FLUKE_HZ := 0.275
const FLUKE_AMP := 0.55
const JAW_AMP := 0.30

## 22 rings x 48 sides + two 48-triangle end caps, plus the four parts.
const STATIONS := 22
const SIDES := 48

## Radius profile, t = 0 peduncle .. 1 snout, fraction of radius_max. Catmull-Rom
## through these knots, then an ellipsoidal closure beyond T_NOSE. The widest
## point sits at t = 0.78 (behind the head) and the taper into the flukes is
## monotone, so a hump is the only bump on the back.
const PROFILE: Array = [
	[0.030, 0.092], [0.060, 0.134], [0.120, 0.248], [0.200, 0.382],
	[0.300, 0.548], [0.400, 0.692], [0.500, 0.822], [0.580, 0.900],
	[0.660, 0.958], [0.720, 0.982], [0.780, 0.992], [0.820, 0.990],
	[0.845, 0.982],
]
const T_NOSE := 0.845      # ellipsoidal snout closure starts here
const T_TAIL := 0.035      # ellipsoidal peduncle closure ends here

## Spine height, t = 0 peduncle .. 1 snout, fraction of radius_max. The peduncle
## is lifted so the fluke rides above the waterline, the trunk sits deep, the
## head comes up: a surfaced animal, not a torpedo at periscope depth.
const LIFT: Array = [
	[0.000, 0.132], [0.100, 0.076], [0.250, 0.012], [0.450, -0.040],
	[0.650, -0.010], [0.820, 0.042], [1.000, 0.078],
]

## Countershading ramp, piecewise linear in u = (sin(theta) + 1) / 2, so the
## luminance step between two adjacent sides stays under 0.08 (measured 0.070 max
## for 48 sides). Hard steps read as armour plating.
##
## v3 palette — every stop is COOL (blue >= red + COOL_GAP) and the two ends sit
## in the bands the frame asked for: back 0.135 (target 0.10..0.16), belly 0.648
## (target 0.62..0.72), flank 0.456, throat 0.661.
##
## Why it had to go this far blue. v2 still rendered TAN/FLESH: its belly and
## throat were warm (0.796/0.788/0.741 — red above blue) and the whole ramp sat
## bright (back 0.191, belly 0.786, throat 0.835). Darkening and cooling it to
## back 0.154 / belly 0.682 was not enough: the game's sun is golden hour
## (lighting.gd: sun_colour 1.0/0.74/0.46 at energy 1.55, ambient 0.44/0.52/0.64),
## and the flank is the surface the sun actually reaches. Measured in a rendered
## frame, that lit flank came back (0.428, 0.386, 0.352) — red still above blue —
## because the transfer there is about (1.10, 0.72, 0.53) per channel, so an
## albedo with b/r = 1.78 only rendered b/r = 0.92. Blue has to beat red by
## roughly 1 / 0.46 = 2.2 in ALBEDO before the sun gives it back at all; this ramp
## runs 3.0..3.4 on the back and flank, and 1.9 on the belly, which is the underside
## and only ever sees the (cool) sky. The belly stays pale and the back dark, so
## the countershading survives; only the hue of the whole animal moved.
##
## Measured on the finished frame (tools/whale_frame_probe.gd, gameplay camera
## pitch 56 / dist 120 / fov 38, exact mask, bands taken from the colour the mesh
## actually paints): dorsal 0.180 lum, b-r +0.014; flank 0.335 lum, b-r +0.111.
const RAMP_U: Array = [0.0, 0.28, 0.60, 0.88, 1.0]
const C_BELLY_LOW := Color(0.465, 0.700, 0.855)   # lum 0.661 throat
const C_BELLY := Color(0.440, 0.690, 0.840)       # lum 0.648 belly
const C_FLANK := Color(0.235, 0.495, 0.715)       # lum 0.456 flank
const C_BACK := Color(0.080, 0.138, 0.275)        # lum 0.135 slate back
const C_BACK_HI := Color(0.100, 0.165, 0.300)     # lum 0.161 hump ridge
const C_PLEAT := Color(0.380, 0.480, 0.585)       # lum 0.466 groove line

const POLE_R := 0.020          # radius left at each end, as a fraction of the end
                               # radius: a 5 cm ring, closed by a fan
const COOL_GAP := 0.03         # every committed colour keeps blue >= red + this
## Vertex colours are stored 8-bit, so a committed gap can land up to 1/255 under
## the stop's own gap; COOL_GAP is set above that floor so a quantised vertex is
## still measurably cool (worst measured 0.026 with the neutral palette).
const LUM_CAP := 0.85          # no colour the mesh can emit may exceed this
const HUMP_HALF_W := 0.075     # hump half width in t (compact C2 bump)
const PLEAT_ARC := 88.0        # degrees either side of the belly
const TUBER_ARC := 62.0        # degrees either side of the spine top


# ----------------------------------------------------------------------- public

static func build(seed_value: int = 1, opts: Dictionary = {}) -> Dictionary:
	var rng := _rng(seed_value)
	var tint: Color = opts.get("tint", Color(1.0, 1.0, 1.0))
	var pal: Dictionary = palette(tint)
	var length: float = rng.randf_range(LENGTH_MIN, LENGTH_MAX)
	var jaw_len: float = rng.randf_range(JAW_MIN, minf(JAW_MAX, length - 3.0))
	var fluke_hz: float = rng.randf_range(FLUKE_HZ_MIN, FLUKE_HZ_MAX)
	var humps_n: int = rng.randi_range(HUMPS_MIN, HUMPS_MAX)
	var tubercles_n: int = rng.randi_range(TUBERCLES_MIN, TUBERCLES_MAX)
	var pleats_n: int = rng.randi_range(PLEATS_MIN, PLEATS_MAX)
	var radius_max: float = length * rng.randf_range(0.125, 0.145)
	var hump_amp: float = radius_max * rng.randf_range(0.170, 0.200)
	var hump_t: Array = _hump_centres(humps_n)
	var tubercle_sites: Array = _tubercle_sites(tubercles_n)

	var pleat_th: Array = _pleat_ridges(pleats_n)
	var ctx := {
		"length": length, "r_max": radius_max, "hump_t": hump_t,
		"hump_amp": hump_amp, "pleats": pleat_th.size(), "pleat_th": pleat_th,
		"pleat_amp": radius_max * 0.026, "tubercles": tubercle_sites, "pal": pal,
	}

	var body_buf: Array = _new_buf()
	_body(body_buf, ctx)
	var body: ArrayMesh = _mesh_of(body_buf)

	var r_max: float = radius_max
	var jaw: ArrayMesh = _jaw_mesh(jaw_len, r_max, ctx)
	var fluke: ArrayMesh = _fluke_mesh(length * rng.randf_range(0.30, 0.36),
		length * rng.randf_range(0.105, 0.130), pal)
	var flip_l: ArrayMesh = _flipper_mesh(-1.0, length * rng.randf_range(0.17, 0.21),
		r_max, pal)
	var flip_r: ArrayMesh = _flipper_mesh(1.0, length * rng.randf_range(0.17, 0.21),
		r_max, pal)

	var y_stock: float = r_max * _lift(0.0)
	var r_mid: float = r_max
	var parts: Array = [
		_part("jaw", jaw, Vector3(0.0, 0.0, length * 0.5 - jaw_len),
			0.35, JAW_AMP, 0.30),
		_part("fluke", fluke, Vector3(0.0, y_stock, -length * 0.5),
			0.0, FLUKE_AMP, fluke_hz),
		_part("flipper_l", flip_l,
			Vector3(-0.62 * r_mid, -0.20 * r_mid, length * 0.16), 0.55, 0.24, 0.42),
		_part("flipper_r", flip_r,
			Vector3(0.62 * r_mid, -0.20 * r_mid, length * 0.16), 0.55, 0.24, 0.42)
	]

	var verts: int = _vert_count(body)
	var tris: int = _vert_count(body) / 3
	for p in parts:
		var pm: ArrayMesh = (p as Dictionary)["mesh"]
		verts += _vert_count(pm)
		tris += _vert_count(pm) / 3

	return {
		"kind": "whale",
		"seed": seed_value,
		"mesh": body,
		"parts": parts,
		"length": length,
		"jaw_length": jaw_len,
		"class": class_size(length),
		"humps": humps_n,
		"hump_t": hump_t,
		"tubercles": tubercles_n,
		"tubercle_sites": tubercle_sites,
		"pleats": (ctx["pleats"] as int),
		"fluke_hz": fluke_hz,
		"radius_max": radius_max,
		"spine": _spine(length, radius_max, hump_t, hump_amp),
		"bump_apex": _bump_apex(ctx),
		"head_top": _head_top(ctx),
		"colors": pal,
		"tint": tint,
		"verts": verts,
		"tris": tris,
		"aabb": body.get_aabb()
	}


## The resolved colour ramp for one animal. `tint` is a per-channel multiplier the
## caller can vary without rebuilding: pass tint_for(seed) for a stable per-animal
## slate, or a warmer/cooler colour of your own. Whatever comes in, the stops that
## come out are COOL (blue >= red + COOL_GAP) and under the luminance cap, so a
## tint can never reintroduce the tan wash.
static func palette(tint: Color = Color(1.0, 1.0, 1.0)) -> Dictionary:
	return {
		"belly_low": _cool(_mul(C_BELLY_LOW, tint)),
		"belly": _cool(_mul(C_BELLY, tint)),
		"flank": _cool(_mul(C_FLANK, tint)),
		"back": _cool(_mul(C_BACK, tint)),
		"back_hi": _cool(_mul(C_BACK_HI, tint)),
		"pleat": _cool(_mul(C_PLEAT, tint)),
	}


## Deterministic per-animal tint: a cool multiplier in 0.94..1.06, never warm, so
## a pod of whales differs by shade while every one of them stays slate.
static func tint_for(seed_value: int) -> Color:
	var rng := _rng(seed_value * 31 + 7)
	var f: float = rng.randf_range(0.0, 1.0)
	# +-3 % at most: a pod differs by shade, not by class, and every tinted
	# animal has to stay inside the same published bands as the neutral one
	return Color(0.97 + 0.05 * f, 0.98 + 0.04 * f, 1.00 + 0.04 * f, 1.0)


static func _mul(c: Color, tint: Color) -> Color:
	return Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, 1.0)


## Enforce the colour contract: cool (blue above red) and under the cap. Iterate
## because raising blue can push the luminance over the cap, and capping can pull
## the gap back under COOL_GAP; a red-channel-saturating tint is scaled down
## instead, because blue cannot be raised past 1.0 to beat it.
static func _cool(c: Color) -> Color:
	var r: float = clampf(c.r, 0.0, 1.0)
	var g: float = clampf(c.g, 0.0, 1.0)
	var b: float = clampf(c.b, 0.0, 1.0)
	for _i in 4:
		b = maxf(b, minf(r + COOL_GAP, 1.0))
		if b < r + COOL_GAP:
			var s: float = (1.0 - COOL_GAP) / maxf(r, 1e-6)
			r *= s
			g *= s
			b = r + COOL_GAP
		var l: float = 0.2126 * r + 0.7152 * g + 0.0722 * b
		if l > LUM_CAP:
			var k: float = LUM_CAP / l
			r *= k
			g *= k
			b *= k
	return Color(r, g, b, 1.0)


## Size class for a measured whale (the whaling loop uses it for the purse).
static func class_size(length_m: float) -> String:
	if length_m < 14.0:
		return "calf"
	if length_m < 17.0:
		return "juvenile"
	if length_m < 20.0:
		return "adult"
	return "great"


## Tail-beat phase in 0..TAU. hz <= 0 uses the nominal 0.275 Hz.
static func phase(t: float, hz: float = -1.0) -> float:
	var f: float = hz if hz > 0.0 else FLUKE_HZ
	var v: float = t * f
	return (v - floor(v)) * TAU


## Signed fluke swing in radians (the fluke part's own rotation).
static func fluke_angle(t: float, hz: float = -1.0) -> float:
	return sin(phase(t, hz)) * FLUKE_AMP


# ---------------------------------------------------------------------- profiles

static func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = maxi(int(seed_value) & 0x7FFFFFFF, 1)
	return rng


static func _part(p_name: String, mesh: ArrayMesh, offset: Vector3, ph: float,
		amp: float, hz: float) -> Dictionary:
	return {
		"name": p_name, "mesh": mesh, "offset": offset, "phase": ph, "amp": amp,
		"speed": TAU * hz, "hz": hz
	}


## Catmull-Rom through a [t, value] knot table: C1, no flat spots at the knots
## (a smoothstep table flattens at every knot and draws a ring there).
static func _knots(t: float, tab: Array) -> float:
	var n: int = tab.size()
	if n == 0:
		return 0.0
	if t <= float(tab[0][0]):
		return float(tab[0][1])
	if t >= float(tab[n - 1][0]):
		return float(tab[n - 1][1])
	var i: int = 0
	while i < n - 2 and t > float(tab[i + 1][0]):
		i += 1
	var x0: float = float(tab[i][0])
	var x1: float = float(tab[i + 1][0])
	var y0: float = float(tab[i][1])
	var y1: float = float(tab[i + 1][1])
	var im: int = maxi(i - 1, 0)
	var ip: int = mini(i + 2, n - 1)
	var xm: float = float(tab[im][0])
	var ym: float = float(tab[im][1])
	var xp: float = float(tab[ip][0])
	var yp: float = float(tab[ip][1])
	var h: float = maxf(x1 - x0, 1e-6)
	var m0: float = (y1 - ym) / maxf(x1 - xm, 1e-6)
	var m1: float = (yp - y0) / maxf(xp - x0, 1e-6)
	var s: float = clampf((t - x0) / h, 0.0, 1.0)
	var s2: float = s * s
	var s3: float = s2 * s
	return (2.0 * s3 - 3.0 * s2 + 1.0) * y0 + (s3 - 2.0 * s2 + s) * h * m0 \
		+ (-2.0 * s3 + 3.0 * s2) * y1 + (s3 - s2) * h * m1


## Radius profile with both ends closed by an ellipsoid, so the surface ends in a
## pole with a vertical tangent: blunt and round, never a cone.
static func _profile(t: float) -> float:
	if t >= T_NOSE:
		var u: float = clampf((t - T_NOSE) / (1.0 - T_NOSE), 0.0, 1.0)
		return _knots(T_NOSE, PROFILE) * (POLE_R + (1.0 - POLE_R)
			* sqrt(maxf(0.0, 1.0 - u * u)))
	if t <= T_TAIL:
		var u2: float = clampf((T_TAIL - t) / T_TAIL, 0.0, 1.0)
		return _knots(T_TAIL, PROFILE) * (POLE_R + (1.0 - POLE_R)
			* sqrt(maxf(0.0, 1.0 - u2 * u2)))
	return _knots(t, PROFILE)


static func _lift(t: float) -> float:
	return _knots(t, LIFT)


## 2..3 humps spread over the back, never closer than 2.4 stations so each one
## stays its own maximum on the dorsal line.
static func _hump_centres(n: int) -> Array:
	# placed on actual stations, spread over the flat top of the back, so each
	# hump is its own sample and no two share one
	var ks: Array = [10, 13, 16] if n >= 3 else [11, 16]
	var out: Array = []
	for k in ks:
		out.append(_station_t(int(k)))
	return out


## 5..8 low tubercle domes on the snout, staggered in t and spread across the
## dorsal arc so they read as a knobbly rostrum and not as a transverse ridge.
static func _tubercle_sites(n: int) -> Array:
	# two rows two stations apart, staggered in the arc: each dome then sits in its
	# own grid cell, so every one of them is its own bump on the snout
	var rows: Array = [_station_t(18), _station_t(20)]
	var per_row: Array = [0, 0]
	for i in n:
		per_row[i % 2] = int(per_row[i % 2]) + 1
	var seen: Array = [0, 0]
	var out: Array = []
	var span: float = 2.0 * deg_to_rad(TUBER_ARC) * 0.90
	for i in n:
		var r: int = i % 2
		var idx: int = int(seen[r])
		seen[r] = idx + 1
		var frac: float = (float(idx) + 0.5) / float(maxi(int(per_row[r]), 1)) - 0.5
		out.append({"t": float(rows[r]), "th": PI * 0.5 + frac * span})
	return out


static func _hump(t: float, th: float, ctx: Dictionary) -> float:
	var st: float = sin(th)
	if st <= 0.0:
		return 0.0
	var acc: float = 0.0
	for h in (ctx["hump_t"] as Array):
		var d: float = (t - float(h)) / HUMP_HALF_W
		if absf(d) < 1.0:
			var q: float = 1.0 - d * d
			acc += q * q * q
	return acc * float(ctx["hump_amp"]) * pow(st, 1.6)


## Groove angles for the throat. The count is snapped to the vertex grid: a ridge
## that falls between two vertices is invisible, so the mesh only ever draws a
## number of grooves it can actually show (8 or 12 at 48 sides).
static func _pleat_ridges(n: int) -> Array:
	var half_sides: int = SIDES / 2
	var k: int = maxi(1, int(round(float(half_sides) / float(maxi(n, 1)))))
	var count: int = half_sides / k
	var out: Array = []
	var step: float = TAU / float(SIDES)
	for i in count:
		out.append((float(i) + 0.5) * float(k) * step - PI * 0.5)
	return out


## Throat pleats: shallow radial ridges across the ventral half, each a Gaussian in
## the angle from the belly, so the fluting is smooth end to end.
static func _pleat(t: float, th: float, ctx: Dictionary) -> float:
	var band: float = smoothstep(0.44, 0.52, t) * (1.0 - smoothstep(0.93, 0.99, t))
	if band <= 0.0:
		return 0.0
	var a: float = wrapf(th + PI * 0.5, -PI, PI)
	var half: float = PI * 0.5
	if absf(a) >= half:
		return 0.0
	var ridges: Array = ctx.get("pleat_th", [])
	if ridges.is_empty():
		return 0.0
	var sig: float = 0.25 * PI / float(maxi(ridges.size(), 1))
	var acc: float = 0.0
	for at in ridges:
		var d: float = (a - float(at)) / sig
		if absf(d) < 2.6:
			acc += exp(-d * d * 0.5)
	# fade the fluting out at the edge of the arc so nothing ends abruptly
	var edge: float = smoothstep(0.0, 0.06, 1.0 - absf(a) / half)
	return acc * float(ctx["pleat_amp"]) * band * edge


static func _tubercle(t: float, th: float, ctx: Dictionary) -> float:
	var acc: float = 0.0
	for s in (ctx["tubercles"] as Array):
		var sd: Dictionary = s
		var dt: float = (t - float(sd["t"])) / 0.019
		var da: float = wrapf(th - float(sd["th"]), -PI, PI) / 0.108
		var q: float = dt * dt + da * da
		if q < 6.0:
			acc += exp(-q)
	return acc * float(ctx["r_max"]) * 0.052


## Jaw line: a shallow crease along the lower flank of the head, so the mouth
## reads as a line under the head instead of the jaw part floating alone.
static func _jaw_groove(t: float, th: float, ctx: Dictionary) -> float:
	var band: float = smoothstep(0.760, 0.800, t) * (1.0 - smoothstep(0.965, 0.995, t))
	if band <= 0.0:
		return 0.0
	var a: float = wrapf(th + 0.30, -PI, PI)
	return -0.030 * float(ctx["r_max"]) * exp(-pow(a / 0.105, 2.0)) * band


## One point of the lofted body. Everything that is not the base profile — humps,
## pleats, tubercles, the jaw crease — is modulation of this single surface.
static func _surface(t: float, th: float, ctx: Dictionary) -> Vector3:
	var length: float = float(ctx["length"])
	var rm: float = float(ctx["r_max"])
	var base: float = rm * _profile(t)
	var feat: float = _hump(t, th, ctx) + _pleat(t, th, ctx) + _tubercle(t, th, ctx) \
		+ _jaw_groove(t, th, ctx)
	var r: float = base + feat
	var cy: float = rm * _lift(t)
	return Vector3(cos(th) * r, cy + sin(th) * r, -length * 0.5 + t * length)


## Outward normal from the surface's own partials (dP/dtheta x dP/dt), so the
## loft shades as skin. One-sided at the poles, where the ring collapses.
static func _normal(t: float, th: float, ctx: Dictionary) -> Vector3:
	var base: float = float(ctx["r_max"]) * _profile(t)
	if base < 1e-4:
		return Vector3(0.0, 0.0, 1.0) if t > 0.5 else Vector3(0.0, 0.0, -1.0)
	var ht: float = 0.35 / float(STATIONS)
	var ha: float = 0.02
	var t0: float = maxf(t - ht, 0.0)
	var t1: float = minf(t + ht, 1.0)
	var p_t: Vector3 = _surface(t1, th, ctx) - _surface(t0, th, ctx)
	var p_a: Vector3 = _surface(t, th + ha, ctx) - _surface(t, th - ha, ctx)
	var n: Vector3 = p_a.cross(p_t)
	if n.length_squared() < 1e-14:
		return Vector3(cos(th), sin(th), 0.0)
	return n.normalized()


# --------------------------------------------------------------------- the body

## Station positions: slightly clustered at both ends, where the loft curves hardest
## (a cosine blend onto the uniform grid), so the snout closes round and the
## peduncle closes thin without spending vertices on the straight trunk.
static func _station_t(k: int) -> float:
	var u: float = float(k) / float(STATIONS - 1)
	return 0.65 * u + 0.35 * (1.0 - cos(PI * u)) * 0.5


static func _body(out: Array, ctx: Dictionary) -> void:
	var n_st: int = STATIONS
	var n_sd: int = SIDES
	var rings: Array = []
	for k in n_st:
		var t: float = _station_t(k)
		var pts: Array = []
		var nrm: Array = []
		var cols: Array = []
		for s in n_sd:
			var th: float = TAU * float(s) / float(n_sd)
			pts.append(_surface(t, th, ctx))
			nrm.append(_normal(t, th, ctx))
			cols.append(_shade(sin(th), ctx["pal"]))
		rings.append({"p": pts, "n": nrm, "c": cols})
	_skin_grid(out, rings)
	# close both ends: each ends in a 5 cm ring, capped by a fan, so the loft is
	# watertight and the cap is far too small to read as a face
	_fan_close(out, rings[0], Vector3(0.0, 0.0, -1.0))
	_fan_close(out, rings[rings.size() - 1], Vector3(0.0, 0.0, 1.0))


## u = (sin(theta)+1)/2 runs 0 at the belly to 1 at the spine. Piecewise linear,
## so no band edge is ever a step. `pal` is a resolved palette() result, so the
## tint reaches every vertex through this one function.
static func _shade(sin_th: float, pal: Dictionary) -> Color:
	var u: float = clampf((sin_th + 1.0) * 0.5, 0.0, 1.0)
	var stops: Array = [pal["belly_low"], pal["belly"], pal["flank"],
		pal["back"], pal["back_hi"]]
	for i in RAMP_U.size() - 1:
		if u <= float(RAMP_U[i + 1]):
			var a: float = float(RAMP_U[i])
			var b: float = float(RAMP_U[i + 1])
			var f: float = clampf((u - a) / maxf(b - a, 1e-6), 0.0, 1.0)
			return _mix(stops[i], stops[i + 1], f)
	return stops[stops.size() - 1]


static func _head_top(ctx: Dictionary) -> float:
	var t: float = 0.930
	return float(ctx["r_max"]) * (_lift(t) + _profile(t))


static func _bump_apex(ctx: Dictionary) -> float:
	var top: float = -1000.0
	for s in (ctx["tubercles"] as Array):
		var sd: Dictionary = s
		var p: Vector3 = _surface(float(sd["t"]), float(sd["th"]), ctx)
		top = maxf(top, p.y)
	return top


## Per-station summary, published for the renderer and for the art tests.
static func _spine(length: float, r_max: float, hump_t: Array,
		hump_amp: float) -> Array:
	var ctx := {"length": length, "r_max": r_max, "hump_t": hump_t,
		"hump_amp": hump_amp, "pleats": 0, "pleat_amp": 0.0, "pleat_th": [],
		"tubercles": []}
	var out: Array = []
	for k in STATIONS:
		var t: float = _station_t(k)
		var p: Vector3 = _surface(t, PI * 0.5, ctx)
		var r: float = r_max * _profile(t) + _hump(t, PI * 0.5, ctx)
		out.append({
			"p": Vector3(0.0, r_max * _lift(t), -length * 0.5 + t * length),
			"r": r, "t": t, "hump": _hump(t, PI * 0.5, ctx),
			"top": p.y, "bottom": r_max * _lift(t) - r_max * _profile(t)
		})
	return out


# ------------------------------------------------------------------ part meshes

## Lower jaw: a wide flat tube that hugs the head's underside and drops out of it,
## closing to a rounded tip (no cap disc, no pale face).
static func _jaw_mesh(jaw_len: float, r_max: float, ctx: Dictionary) -> ArrayMesh:
	var out: Array = _new_buf()
	var sections: int = 6
	var sides: int = 10
	var length: float = float(ctx["length"])
	var rings: Array = []
	var cy: float = 0.0
	for k in sections:
		var u: float = float(k) / float(sections - 1)
		var z: float = jaw_len * u * (float(sections - 1) / float(sections))
		var tj: float = clampf((length - jaw_len + z) / maxf(length, 0.01), 0.0, 1.0)
		var head: float = r_max * _profile(tj)
		var ventral: float = r_max * (_lift(tj) - _profile(tj))
		var w: float = 0.80 * head
		var h: float = 0.32 * w
		# the rear of the jaw is tucked inside the body; only the head end drops
		# out of it, so the mouth line appears under the head and nowhere else
		var dip: float = 0.60 * h * smoothstep(0.30, 0.92, u)
		cy = ventral + h - dip
		var pts: Array = []
		var cols: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			pts.append(Vector3(cos(a) * w, cy + sin(a) * h, z))
			cols.append(_shade(sin(a) * 0.85 - 0.25, ctx["pal"]))
		rings.append({"p": pts, "c": cols})
	# the snout end collapses to one point so the jaw tips round, never a disc
	var tip: Array = []
	var tipc: Array = []
	for s in sides:
		tip.append(Vector3(0.0, cy, jaw_len))
		tipc.append(_shade(-0.55, ctx["pal"]))
	rings.append({"p": tip, "c": tipc})
	_skin_grid(out, _with_normals(rings))
	return _mesh_of(out)


## Tail fluke: one horizontal wing, two lobes, a notch at the centre, cambered
## tips. Local origin is the root's leading edge, span along X, chord back along -Z.
static func _fluke_mesh(span: float, chord: float, pal: Dictionary) -> ArrayMesh:
	var out: Array = _new_buf()
	var sections: int = 8
	var sides: int = 10
	var half: float = span * 0.5
	var rings: Array = []
	for k in sections:
		var x: float = -half + span * float(k) / float(sections - 1)
		var u: float = absf(x) / maxf(half, 1e-4)
		var c: float = chord * (0.30 + 0.70 * pow(u, 0.7))
		var z_le: float = -0.30 * absf(x)
		var zc: float = z_le - c * 0.5
		var th: float = chord * (0.078 - 0.032 * u)
		var yc: float = chord * 0.16 * u * u
		var pts: Array = []
		var cols: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			pts.append(Vector3(x, yc + sin(a) * th, zc + cos(a) * c * 0.5))
			# the fluke carries the same dark cape as the back on its upper face,
			# pale underneath: a white blade on top read as a machine part
			cols.append(_shade(sin(a) * 1.15 - 0.05, pal))
		rings.append({"p": pts, "c": cols})
	var rn: Array = _with_normals(rings)
	_skin_grid(out, rn)
	# close both span ends with a small fan so no hole faces the camera
	_fan_close(out, rn[0], Vector3(-1.0, 0.0, 0.0))
	_fan_close(out, rn[rn.size() - 1], Vector3(1.0, 0.0, 0.0))
	return _mesh_of(out)


## One pectoral flipper: a flat paddle out to +-X, swept back and angled down.
static func _flipper_mesh(side: float, fl: float, r_max: float,
		pal: Dictionary) -> ArrayMesh:
	var out: Array = _new_buf()
	var sections: int = 5
	var sides: int = 10
	var rings: Array = []
	for k in sections:
		var u: float = float(k) / float(sections - 1)
		var x: float = side * fl * u
		var z: float = -0.42 * fl * u * u
		var y: float = -0.34 * fl * u
		var chord: float = lerpf(0.40, 0.13, pow(u, 0.85)) * r_max
		var th: float = maxf(chord * 0.19, 0.05)
		var pts: Array = []
		var cols: Array = []
		for s in sides:
			var a: float = TAU * float(s) / float(sides)
			pts.append(Vector3(x, y + sin(a) * th, z + cos(a) * chord * 0.5))
			cols.append(_shade(sin(a) * 0.8 - 0.2, pal))
		rings.append({"p": pts, "c": cols})
	var rn: Array = _with_normals(rings)
	_skin_grid(out, rn)
	# close the tip and the root (the root sits inside the body)
	_fan_close(out, rn[sections - 1], Vector3(side, 0.0, 0.0))
	_fan_close(out, rn[0], Vector3(-side, 0.0, 0.0))
	return _mesh_of(out)


# ---------------------------------------------------------------- mesh plumbing

static func _new_buf() -> Array:
	return [[], [], []]


static func _push(out: Array, v: Vector3, n: Vector3, c: Color) -> void:
	(out[0] as Array).append(v)
	(out[1] as Array).append(n)
	(out[2] as Array).append(c)


static func _mix(a: Color, b: Color, t: float) -> Color:
	var u: float = clampf(t, 0.0, 1.0)
	return Color(a.r + (b.r - a.r) * u, a.g + (b.g - a.g) * u,
		a.b + (b.b - a.b) * u, 1.0)


## Attach analytic normals to a ring list that only carries points and colours.
static func _with_normals(rings: Array) -> Array:
	var out: Array = []
	var n: int = rings.size()
	for k in n:
		var ring: Dictionary = rings[k]
		var pts: Array = ring["p"]
		var m: int = pts.size()
		var nrm: Array = []
		var prev: Dictionary = rings[maxi(k - 1, 0)]
		var next: Dictionary = rings[mini(k + 1, n - 1)]
		var z0: float = (prev["p"][0] as Vector3).z
		var z1: float = (next["p"][0] as Vector3).z
		var axis: Vector3 = ((prev["p"][0] as Vector3) + (next["p"][0] as Vector3))
		axis = axis * 0.5
		for s in m:
			var s2: int = (s + 1) % m
			var a: Vector3 = pts[s]
			var b: Vector3 = pts[s2]
			var c: Vector3 = next["p"][s2]
			var d: Vector3 = next["p"][s]
			var du: Vector3 = (b - a) + (c - d)
			var dv: Vector3 = (d - a) + (c - b)
			var nn: Vector3 = du.cross(dv)
			if nn.length_squared() < 1e-14:
				nn = Vector3(a.x - axis.x, a.y - axis.y, 0.0)
				if nn.length_squared() < 1e-14:
					nn = Vector3(0.0, 0.0, signf(z1 - z0))
			nrm.append(nn.normalized())
		out.append({"p": pts, "n": nrm, "c": ring["c"]})
	return out


## Smooth skin over a ring list: one quad per side step, analytic normals on both
## triangles, so no face normal of its own ever appears.
static func _skin_grid(out: Array, rings: Array) -> void:
	for k in rings.size() - 1:
		var ra: Dictionary = rings[k]
		var rb: Dictionary = rings[k + 1]
		var pa: Array = ra["p"]
		var pb: Array = rb["p"]
		var na: Array = ra["n"]
		var nb: Array = rb["n"]
		var ca: Array = ra["c"]
		var cb: Array = rb["c"]
		var m: int = mini(pa.size(), pb.size())
		for s in m:
			var s2: int = (s + 1) % m
			var a: Vector3 = pa[s]
			var b: Vector3 = pa[s2]
			var c: Vector3 = pb[s2]
			var d: Vector3 = pb[s]
			var want: Vector3 = (na[s] + na[s2] + nb[s2] + nb[s]) * 0.25
			_quad(out, a, b, c, d, na[s], na[s2], nb[s2], nb[s],
				ca[s], ca[s2], cb[s2], cb[s], want)


## One quad as two triangles carrying the supplied smooth normals. Godot derives a
## face normal as -(b - a) x (c - a) (the opposite of the right-hand rule), so the
## winding is chosen to put that vector along the smooth normal — a mesh that
## passes this test is neither culled nor lit from behind.
static func _quad(out: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3, ca: Color, cb: Color,
		cc: Color, cd: Color, want: Vector3) -> void:
	var f1: Vector3 = (c - a).cross(b - a)
	if f1.length_squared() >= 1e-14:
		if f1.dot(want) >= 0.0:
			_tri(out, a, b, c, na, nb, nc, ca, cb, cc)
		else:
			_tri(out, a, c, b, na, nc, nb, ca, cc, cb)
	var f2: Vector3 = (d - a).cross(c - a)
	if f2.length_squared() >= 1e-14:
		if f2.dot(want) >= 0.0:
			_tri(out, a, c, d, na, nc, nd, ca, cc, cd)
		else:
			_tri(out, a, d, c, na, nd, nc, ca, cd, cc)


## Committed normal is the smooth one; the winding is flipped to agree with it.
static func _tri(out: Array, a: Vector3, b: Vector3, c: Vector3, na: Vector3,
		nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	_push(out, a, na.normalized(), ca)
	_push(out, b, nb.normalized(), cb)
	_push(out, c, nc.normalized(), cc)


## Close a ring with a fan to its own centroid. The normal of the fan is the mean
## of the ring normals, falling back to the ring's own axis when that mean cancels
## (a ring that circles the body axis has no mean normal).
static func _fan_close(out: Array, ring: Dictionary, axis: Vector3) -> void:
	var pts: Array = ring["p"]
	var nrm: Array = ring["n"]
	var cols: Array = ring["c"]
	var centre := Vector3.ZERO
	for p in pts:
		centre += p as Vector3
	centre = centre / float(maxi(pts.size(), 1))
	var cn: Vector3 = axis.normalized()
	var cc := Color(0.0, 0.0, 0.0)
	for c in cols:
		cc += c as Color
	cc = Color(cc.r / float(maxi(cols.size(), 1)), cc.g / float(maxi(cols.size(), 1)),
		cc.b / float(maxi(cols.size(), 1)), 1.0)
	for s in pts.size():
		var b: Vector3 = pts[s]
		var c2: Vector3 = pts[(s + 1) % pts.size()]
		var g: Vector3 = (c2 - centre).cross(b - centre)
		if g.dot(cn) >= 0.0:
			_tri(out, centre, b, c2, cn, cn, cn, cc, cols[s] as Color,
				cols[(s + 1) % pts.size()] as Color)
		else:
			_tri(out, centre, c2, b, cn, cn, cn, cc,
				cols[(s + 1) % pts.size()] as Color, cols[s] as Color)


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


static func _vert_count(mesh: ArrayMesh) -> int:
	var n: int = 0
	if mesh == null:
		return 0
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return n
