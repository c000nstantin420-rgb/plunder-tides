extends RefCounted
## Procedural 2D bust portraits for Plunder Tides.
##
## One crew "look" dict (frozen wave-1 schema: gender, skin, hair, hair_style,
## beard, hat, shirt, pants, height, build) becomes a 96x96 ImageTexture:
## shoulders in shirt colour, neck, head with a shaded left rim, ears, hair
## (7 styles), beard, face, headwear (6 hats). Everything is drawn with
## Image.set_pixel / fill_rect on a transparent image - no viewport, no font,
## no asset files, no autoloads. Works headless.
##
## The result is deterministic and cached by look signature + pixel size.
## Unknown hair_style / hat / gender and missing or malformed keys fall back
## to the defaults below, so make() never crashes and never returns an empty
## image.

const DEFAULT_LOOK := {
	"gender": "m",
	"skin": "#c8946a",
	"hair": "#3a2418",
	"hair_style": "short",
	"beard": 0.0,
	"hat": "none",
	"shirt": "#7a3b2e",
	"pants": "#2b2b2b",
	"height": 1.0,
	"build": 1.0
}

const HAIR_STYLES := ["short", "long", "braid", "bun", "shaved", "dreads", "topknot"]
const HATS := ["none", "bandana", "cap", "tricorn", "captain", "hood"]

const EYE_DARK := "#17110f"
const EYE_GLINT := "#f3ede2"
const LIP := "#6d3a33"
const HAT_BANDANA := "#8f332c"
const HAT_CAP := "#39485c"
const HAT_CAP_BADGE := "#cfd6dd"
const HAT_TRICORN := "#2e2620"
const HAT_TRIM := "#6b5a44"
const HAT_CAPTAIN := "#221d1a"
const HAT_GOLD := "#e2b84e"
const HAT_GLINT := "#ffe9a6"
const HAT_HOOD := "#4b4038"

## Dreadlock strands: [u centre, v end] in head-normalised units (v grows down).
## They hang outside the face oval so they never cover eyes or mouth.
const DREAD_STRANDS := [
	[-1.02, 1.10], [-1.18, 0.82], [1.02, 1.10], [1.18, 0.82]
]

## Braid beads: [u centre, v centre] - a plait that zigzags down the right side.
const BRAID_BEADS := [[1.10, 0.44], [0.86, 0.72], [1.10, 1.00], [0.86, 1.28], [1.00, 1.52]]

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


## Stable signature of every field that can change the drawn pixels. Missing or
## malformed fields are normalised first, so two looks that fall back to the
## same values share a signature (and a cached texture).
static func look_signature(look: Dictionary) -> String:
	var d: Dictionary = _normalise(look)
	return "%s|%s|%s|%s|%.3f|%s|%s|%s|%.3f|%.3f" % [
		String(d["gender"]), String(d["skin"]), String(d["hair"]),
		String(d["hair_style"]), float(d["beard"]), String(d["hat"]),
		String(d["shirt"]), String(d["pants"]), float(d["height"]), float(d["build"])
	]


## Build (or fetch from cache) the bust portrait for a look dict.
static func make(look: Dictionary, size: int = 96) -> ImageTexture:
	var d: Dictionary = _normalise(look)
	var px: int = clampi(size, 16, 512)
	var key: String = look_signature(d) + "|" + str(px)
	var cached: ImageTexture = _cache.get(key) as ImageTexture
	if cached != null:
		return cached
	var img: Image = Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var g: Dictionary = _geometry(px, d)
	_paint(img, g, d)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


# ---------------------------------------------------------------------------
# Look normalisation
# ---------------------------------------------------------------------------

static func _normalise(look: Dictionary) -> Dictionary:
	var src: Dictionary = look
	var out: Dictionary = DEFAULT_LOOK.duplicate(true)
	var gender: String = _text(src.get("gender"), "m").to_lower()
	out["gender"] = "f" if gender == "f" else "m"
	out["skin"] = _hex_or(src.get("skin"), String(DEFAULT_LOOK["skin"]))
	out["hair"] = _hex_or(src.get("hair"), String(DEFAULT_LOOK["hair"]))
	out["shirt"] = _hex_or(src.get("shirt"), String(DEFAULT_LOOK["shirt"]))
	out["pants"] = _hex_or(src.get("pants"), String(DEFAULT_LOOK["pants"]))
	var hair_style: String = _text(src.get("hair_style"), "short").to_lower()
	out["hair_style"] = hair_style if HAIR_STYLES.has(hair_style) else "short"
	var hat: String = _text(src.get("hat"), "none").to_lower()
	out["hat"] = hat if HATS.has(hat) else "none"
	out["beard"] = _number(src.get("beard"), 0.0, 0.0, 1.0)
	out["height"] = _number(src.get("height"), 1.0, 0.88, 1.14)
	out["build"] = _number(src.get("build"), 1.0, 0.85, 1.2)
	return out


## String(value) is only legal for strings: anything else is not a value we
## can read, so it falls back instead of raising a script error.
static func _text(value: Variant, fallback: String) -> String:
	if value is String:
		return String(value)
	return fallback


static func _is_hex(text: String) -> bool:
	if text.length() != 7 or text[0] != "#":
		return false
	for i in range(1, 7):
		var ch: String = text[i]
		var digit: bool = (ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")
		if not digit:
			return false
	return true


static func _hex_or(value: Variant, fallback: String) -> String:
	if value is String and _is_hex(String(value)):
		return String(value).to_lower()
	return fallback


static func _number(value: Variant, fallback: float, lo: float, hi: float) -> float:
	if value is float or value is int:
		return clampf(float(value), lo, hi)
	return fallback


static func _col(look: Dictionary, key: String) -> Color:
	var text: String = _text(look.get(key), String(DEFAULT_LOOK[key]))
	if not _is_hex(text):
		text = String(DEFAULT_LOOK[key])
	return Color.html(text)


# ---------------------------------------------------------------------------
# Geometry (design space is 96x96, everything scales with size)
# ---------------------------------------------------------------------------

static func _geometry(px: int, look: Dictionary) -> Dictionary:
	var s: float = float(px) / 96.0
	var female: bool = String(look["gender"]) == "f"
	var height: float = float(look["height"])
	var build: float = float(look["build"])
	# Female and male heads differ in width and in how sharply the jaw tapers.
	var rx: float = (16.5 if female else 20.0) * s
	var ry: float = 22.0 * s
	var cx: float = float(px) * 0.5
	# Taller crew sit a little higher in the frame, leaving more neck and chest.
	var cy: float = 44.0 * s - (height - 1.0) * 9.0 * s
	return {
		"size": px,
		"scale": s,
		"cx": cx,
		"cy": cy,
		"rx": rx,
		"ry": ry,
		"top": int(round(cy - ry)),
		"bottom": int(round(cy + ry)),
		"female": female,
		"taper": 0.46 if female else 0.26,
		"hair_mass": 1.18 if female else 0.96,
		"neck_hw": (6.0 if female else 8.0) * s,
		"shoulder_top": 16.0 * build * s,
		"shoulder_bot": 38.0 * build * s,
		"sh_top": int(round(cy + ry + 5.0 * s))
	}


## Half width of the head at normalised row v (-1 top .. 1 chin). The lower
## face tapers into the jaw; women taper harder than men.
static func _head_half_w(v: float, rx: float, taper: float) -> float:
	var d: float = clampf(v, -1.0, 1.0)
	var f: float = sqrt(maxf(0.0, 1.0 - d * d))
	if d > 0.1:
		var t: float = (d - 0.1) / 0.9
		f *= 1.0 - taper * t * t
	return rx * f


# ---------------------------------------------------------------------------
# Paint dispatch and primitives
# ---------------------------------------------------------------------------

static func _paint(img: Image, g: Dictionary, look: Dictionary) -> void:
	_paint_shoulders(img, g, look)
	_paint_neck(img, g, look)
	_paint_head(img, g, look)
	_paint_ears(img, g, look)
	_paint_hair(img, g, look)
	_paint_beard(img, g, look)
	_paint_features(img, g, look)
	_paint_hat(img, g, look)


static func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	img.set_pixel(x, y, c)


static func _span(img: Image, y: int, x0: int, x1: int, c: Color) -> void:
	if y < 0 or y >= img.get_height():
		return
	var a: int = clampi(mini(x0, x1), 0, img.get_width() - 1)
	var b: int = clampi(maxi(x0, x1), 0, img.get_width() - 1)
	for x in range(a, b + 1):
		img.set_pixel(x, y, c)


static func _oval(u: float, v: float, su: float, sv: float, ou: float = 0.0, ov: float = 0.0) -> bool:
	if su <= 0.0 or sv <= 0.0:
		return false
	var a: float = (u - ou) / su
	var b: float = (v - ov) / sv
	return a * a + b * b <= 1.0


# ---------------------------------------------------------------------------
# Shoulders, neck, head, ears
# ---------------------------------------------------------------------------

static func _paint_shoulders(img: Image, g: Dictionary, look: Dictionary) -> void:
	var shirt: Color = _col(look, "shirt")
	var shade: Color = shirt.darkened(0.30)
	var collar: Color = shirt.darkened(0.16)
	var cx: float = float(g["cx"])
	var y0: int = int(g["sh_top"])
	var y1: int = img.get_height() - 1
	var top_hw: float = float(g["shoulder_top"])
	var bot_hw: float = float(g["shoulder_bot"])
	for y in range(y0, y1 + 1):
		var t: float = float(y - y0) / maxf(1.0, float(y1 - y0))
		var hw: float = lerpf(top_hw, bot_hw, t)
		var xa: int = int(round(cx - hw))
		var xb: int = int(round(cx + hw))
		_span(img, y, xa, xb, shirt)
		# light from the upper left: the left flank of the torso falls into shade
		_span(img, y, xa, mini(xa + 1, xb), shade)
		if y <= y0 + 1:
			_span(img, y, xa + 2, mini(xa + 3, xb), collar)
			_span(img, y, maxi(xb - 3, xa), maxi(xb - 2, xa), collar)


static func _paint_neck(img: Image, g: Dictionary, look: Dictionary) -> void:
	var skin: Color = _col(look, "skin")
	var neck: Color = skin.darkened(0.12)
	var shadow: Color = skin.darkened(0.34)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var ry: float = float(g["ry"])
	var hw: float = float(g["neck_hw"])
	var y0: int = int(round(cy + 0.40 * ry))
	var y1: int = int(g["sh_top"]) + 3
	var hb: int = int(g["bottom"])
	for y in range(y0, y1 + 1):
		_span(img, y, int(round(cx - hw)), int(round(cx + hw)), neck)
	# shadow cast by the chin onto the neck
	var sw: float = hw * 0.92
	for y in range(hb - 1, mini(hb + 2, y1 + 1)):
		_span(img, y, int(round(cx - sw)), int(round(cx + sw)), shadow)


static func _paint_head(img: Image, g: Dictionary, look: Dictionary) -> void:
	var skin: Color = _col(look, "skin")
	var rim: Color = skin.darkened(0.30)
	var rim_soft: Color = skin.darkened(0.14)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var taper: float = float(g["taper"])
	for y in range(int(g["top"]), int(g["bottom"]) + 1):
		var v: float = (float(y) - cy) / ry
		var hw: float = _head_half_w(v, rx, taper)
		if hw < 0.35:
			continue
		var xa: int = int(round(cx - hw))
		var xb: int = int(round(cx + hw))
		_span(img, y, xa, xb, skin)
		# 1-2 px darker shading down the left rim of the skull
		_span(img, y, xa, mini(xa + 1, xb), rim_soft)
		if xb - xa >= 2:
			_px(img, xa, y, rim)


static func _paint_ears(img: Image, g: Dictionary, look: Dictionary) -> void:
	var skin: Color = _col(look, "skin")
	var ear: Color = skin.darkened(0.10)
	var inner: Color = skin.darkened(0.30)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var taper: float = float(g["taper"])
	var y0: int = int(round(cy + 0.04 * ry))
	var y1: int = int(round(cy + 0.26 * ry))
	for y in range(y0, y1 + 1):
		var v: float = (float(y) - cy) / ry
		var hw: float = _head_half_w(v, rx, taper)
		var xa: int = int(round(cx - hw))
		var xb: int = int(round(cx + hw))
		_span(img, y, xa - 1, xa + 1, ear)
		_span(img, y, xb - 1, xb + 1, ear)
		_px(img, xa, y, inner)
		_px(img, xb, y, inner)


# ---------------------------------------------------------------------------
# Hair - one predicate per style, evaluated in head-normalised units
# (u = 0 centre .. 1 skull edge, v = -1 crown .. 1 chin). Returns 0 none,
# 1 main hair colour, 2 shadow strand.
# ---------------------------------------------------------------------------

static func _paint_hair(img: Image, g: Dictionary, look: Dictionary) -> void:
	var style: String = String(look["hair_style"])
	var hair: Color = _col(look, "hair")
	var dark: Color = hair.darkened(0.24)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var m: float = float(g["hair_mass"])
	var x0: int = int(floor(cx - 1.62 * rx))
	var x1: int = int(ceil(cx + 1.62 * rx))
	var y0: int = int(floor(cy - 1.62 * ry))
	var y1: int = int(ceil(cy + 1.72 * ry))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var u: float = (float(x) - cx) / rx
			var v: float = (float(y) - cy) / ry
			var res: int = _hair_pixel(style, u, v, m)
			if res == 1:
				_px(img, x, y, dark if _strand(u, v, style) else hair)
			elif res == 2:
				_px(img, x, y, dark)


## Inner edge of a hanging hair curtain in head-normalised units: it hugs the
## cheek and then re-opens below the jaw so the neck stays visible.
static func _curtain_inner(v: float) -> float:
	if v <= 0.35:
		return 0.80
	if v <= 0.80:
		return 0.80 - 0.90 * (v - 0.35)
	return 0.395 + 0.90 * (v - 0.80)


static func _hair_pixel(style: String, u: float, v: float, m: float) -> int:
	var au: float = absf(u)
	if style == "long":
		if _oval(u, v, 1.12 * m, 1.08, 0.0, -0.03) and v <= -0.28 + 0.30 * pow(au, 1.5):
			return 1
		var tip: float = clampf((v - 0.82) / 0.48, 0.0, 1.0)
		var inner: float = minf(0.80 + 0.10 * tip, _curtain_inner(v))
		if v >= -0.80 and v <= 1.30 and au >= inner:
			var edge: float = (1.22 - 0.14 * maxf(0.0, v - 0.15) - 0.06 * tip) * m
			if au <= edge:
				return 1
		return 0
	if style == "braid":
		if _oval(u, v, 1.10 * m, 1.06, 0.0, -0.02) and v <= -0.30 + 0.32 * pow(au, 1.5):
			return 1
		if v >= -0.10 and v <= 0.62 and au >= minf(0.82, _curtain_inner(v)) and au <= 1.10 * m and _oval(u, v, 1.14 * m, 1.14):
			return 1
		# the rope of the plait itself, with the beads zigzagging around it
		if v >= 0.40 and v <= 1.54 and u >= 0.90 and u <= 1.08:
			return 1
		for bead in BRAID_BEADS:
			if _oval(u, v, 0.16 * m, 0.19, float(bead[0]), float(bead[1])):
				return 1
		return 0
	if style == "bun":
		if _oval(u, v, 1.05 * m, 1.05, 0.0, -0.02) and v <= -0.32 + 0.30 * pow(au, 1.5):
			return 1
		if v >= -0.98 and v <= -0.90 and au <= 0.22:
			return 2
		if au >= 0.86 and au <= 1.05 * m and v >= -0.10 and v <= 0.22 and _oval(u, v, 1.08 * m, 1.08):
			return 1
		if _oval(u, v, 0.34 * m, 0.30, 0.10, -1.08):
			return 1
		return 0
	if style == "shaved":
		# stubble along the sides only - nothing above the crown
		if au >= 0.84 and au <= 1.02 and v >= -0.04 and v <= 0.30 and _oval(u, v, 1.04, 1.04):
			return 1
		return 0
	if style == "dreads":
		if _oval(u, v, 1.14 * m, 1.10, 0.0, -0.04) and v <= -0.24 + 0.30 * pow(au, 1.5):
			return 1
		for rope in DREAD_STRANDS:
			var ve: float = float(rope[1])
			if v >= -0.75 and v <= ve:
				var t: float = clampf((v + 0.75) / (ve + 0.75), 0.0, 1.0)
				var w: float = (0.17 - 0.05 * t) * m
				if absf(u - float(rope[0])) <= w:
					return 1
		return 0
	if style == "topknot":
		if _oval(u, v, 1.05 * m, 1.05, 0.0, -0.02) and v <= -0.30 + 0.30 * pow(au, 1.5):
			return 1
		if v >= -1.00 and v <= -0.92 and au <= 0.24:
			return 2
		if au >= 0.86 and au <= 1.05 * m and v >= -0.10 and v <= 0.22 and _oval(u, v, 1.08 * m, 1.08):
			return 1
		if _oval(u, v, 0.24 * m, 0.27, 0.0, -1.18):
			return 1
		return 0
	# "short" (also the fallback for unknown styles)
	if _oval(u, v, 1.10 * m, 1.06, 0.0, -0.02) and v <= -0.30 + 0.32 * pow(au, 1.5):
		return 1
	if au >= 0.78 and au <= 1.12 * m and v >= -0.20 and v <= 0.24 and _oval(u, v, 1.12 * m, 1.10):
		return 1
	return 0


static func _strand(u: float, v: float, style: String) -> bool:
	if style == "long" or style == "braid" or style == "dreads":
		# fmod keeps the sign of its argument: fold it into 0..1 first
		var k: float = fmod(u * 2.4 + 0.55, 1.0)
		if k < 0.0:
			k += 1.0
		return (k < 0.09 or k > 0.91) and v > -0.95
	return false


# ---------------------------------------------------------------------------
# Beard - drawn over the jaw in the hair colour
# ---------------------------------------------------------------------------

static func _paint_beard(img: Image, g: Dictionary, look: Dictionary) -> void:
	var b: float = float(look["beard"])
	if b <= 0.02:
		return
	var hair: Color = _col(look, "hair")
	var dark: Color = hair.darkened(0.26)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var taper: float = float(g["taper"])
	var full: bool = b >= 0.5
	var y0: int = int(round(cy + 0.22 * ry))
	for y in range(y0, int(g["bottom"]) + 1):
		var v: float = (float(y) - cy) / ry
		var hw: float = _head_half_w(v, rx, taper) / rx
		if hw < 0.05:
			continue
		var xa: int = int(floor(cx - hw * rx)) - 1
		var xb: int = int(ceil(cx + hw * rx)) + 1
		for x in range(xa, xb + 1):
			var u: float = (float(x) - cx) / rx
			var au: float = absf(u)
			if au > hw - 0.04:
				continue
			var on: bool = false
			if full:
				on = v >= 0.44 + 0.18 * u * u and v <= 0.99
				if not on and au <= 0.30 and v >= 0.36 and v <= 0.46:
					on = true
				if not on and au >= 0.72 and v >= 0.10 and v <= 0.68:
					on = true
			else:
				on = v >= 0.46 and v <= 0.95 and (x + y) % 2 == 0
			if on:
				var rim: bool = false
				if full:
					var v_above: float = v - 0.07
					var above: bool = v_above >= 0.44 + 0.18 * u * u and v_above <= 0.99
					if not above and au <= 0.30 and v_above >= 0.36 and v_above <= 0.46:
						above = true
					if not above and au >= 0.72 and v_above >= 0.10 and v_above <= 0.68:
						above = true
					rim = not above
				_px(img, x, y, dark if (rim or v >= 0.90) else hair)


# ---------------------------------------------------------------------------
# Face - eyes, brows, nose, mouth. Drawn after hair and beard so they read.
# ---------------------------------------------------------------------------

static func _paint_features(img: Image, g: Dictionary, look: Dictionary) -> void:
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var ci: int = int(round(cx))
	var female: bool = bool(g["female"])
	var skin: Color = _col(look, "skin")
	var hair: Color = _col(look, "hair")
	var dark: Color = Color.html(EYE_DARK)
	var glint: Color = Color.html(EYE_GLINT)
	var brow: Color = hair.darkened(0.18)
	var lip: Color = Color.html(LIP)
	var nose: Color = skin.darkened(0.20)

	var ey: int = int(round(cy + 0.02 * ry))
	var ex: int = int(round(0.36 * rx))
	var lx: int = ci - ex - 1
	var rx0: int = ci + ex

	# 2x2 dark eyes with a single light pixel in the top inner corner
	for yy in range(ey, ey + 2):
		for xx in range(lx, lx + 2):
			_px(img, xx, yy, dark)
		for xx in range(rx0, rx0 + 2):
			_px(img, xx, yy, dark)
	_px(img, lx + 1, ey, glint)
	_px(img, rx0, ey, glint)

	# brows: thicker and lower on a male face, thin and arched on a female one
	var by: int = ey - 3
	var blen: int = 4 if female else 5
	for xx in range(ci - ex - 1, ci - ex - 1 + blen):
		if female and xx <= ci - ex:
			_px(img, xx, by - 1, brow)
		else:
			_px(img, xx, by, brow)
			if not female:
				_px(img, xx, by + 1, brow)
	for xx in range(ci + ex - 3, ci + ex - 3 + blen):
		if female and xx >= ci + ex - 1:
			_px(img, xx, by - 1, brow)
		else:
			_px(img, xx, by, brow)
			if not female:
				_px(img, xx, by + 1, brow)

	# nose band and its shadow at the base
	var nx: int = ci - 1
	var ny: int = ey + 3
	for yy in range(ny, ny + 4):
		_px(img, nx, yy, nose)
		_px(img, nx + 1, yy, nose)
	for xx in range(ci - 3, ci + 3):
		_px(img, xx, ny + 4, nose)

	# mouth line
	var my: int = ey + 9
	for xx in range(ci - 4, ci + 4):
		_px(img, xx, my, lip)


# ---------------------------------------------------------------------------
# Headwear - drawn last, each with its own silhouette
# ---------------------------------------------------------------------------

static func _paint_hat(img: Image, g: Dictionary, look: Dictionary) -> void:
	match String(look["hat"]):
		"bandana":
			_paint_bandana(img, g)
		"cap":
			_paint_cap(img, g)
		"tricorn":
			_paint_tricorn(img, g, false)
		"captain":
			_paint_tricorn(img, g, true)
		"hood":
			_paint_hood(img, g)
		_:
			pass


static func _paint_bandana(img: Image, g: Dictionary) -> void:
	var col: Color = Color.html(HAT_BANDANA)
	var dark: Color = col.darkened(0.26)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var top: int = int(g["top"])
	for y in range(top - 3, top + 9):
		var v: float = (float(y) - cy) / ry
		var hw: float = _head_half_w(clampf(v, -0.99, 0.40), rx * 1.10, 0.0)
		if hw < 1.0:
			hw = rx * 0.30
		var xa: int = int(round(cx - hw))
		var xb: int = int(round(cx + hw))
		_span(img, y, xa, xb, col)
		_span(img, y, xa, mini(xa + 1, xb), dark)
	# knot and two tails at the back right
	var kx: int = int(round(cx + rx * 0.90))
	var ky: int = top + 4
	for y in range(ky, ky + 4):
		_span(img, y, kx - 2, kx + 3, col)
	for i in range(4):
		_span(img, ky + 3 + i, kx + 1 - i / 2, kx + 3 - i / 2, dark)


static func _paint_cap(img: Image, g: Dictionary) -> void:
	var col: Color = Color.html(HAT_CAP)
	var dark: Color = col.darkened(0.34)
	var badge: Color = Color.html(HAT_CAP_BADGE)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var top: int = int(g["top"])
	var ci: int = int(round(cx))
	# flat-topped dome sitting on the skull
	var y_dome0: int = top - 3
	var y_dome1: int = top + 9
	for y in range(y_dome0, y_dome1):
		var t: float = float(y - y_dome0) / float(y_dome1 - y_dome0)
		var hw: float = rx * lerpf(0.74, 1.30, minf(1.0, t * 1.7))
		var xa: int = int(round(cx - hw))
		var xb: int = int(round(cx + hw))
		_span(img, y, xa, xb, col)
		_span(img, y, xa, mini(xa + 2, xb), dark)
	# peak / brim
	for y in range(y_dome1, y_dome1 + 3):
		var bw: float = rx * (1.44 - 0.06 * float(y - y_dome1))
		_span(img, y, int(round(cx - bw)), int(round(cx + bw)), dark)
	# badge on the front of the dome
	for yy in range(top + 2, top + 4):
		for xx in range(ci - 1, ci + 2):
			_px(img, xx, yy, badge)


static func _paint_tricorn(img: Image, g: Dictionary, captain: bool) -> void:
	var col: Color = Color.html(HAT_CAPTAIN if captain else HAT_TRICORN)
	var trim: Color = Color.html(HAT_TRIM)
	var scale: float = float(g["scale"])
	var cx: float = float(g["cx"])
	var top: int = int(g["top"])
	var ci: int = int(round(cx))
	var half: int = int(round((28.0 if captain else 32.0) * scale))
	var lift: float = (6.0 if captain else 12.0) * scale
	var thickness: int = 3 if captain else 5
	var brim_y: int = top + (7 if captain else 6)
	# brim: flat across the middle, turning up sharply at both corners
	for dx in range(-half, half + 1):
		var t: float = absf(float(dx)) / float(half)
		var k: float = clampf((t - 0.50) / 0.50, 0.0, 1.0)
		var yb: int = int(round(float(brim_y) - lift * pow(k, 1.7)))
		var th: int = thickness if t < 0.7 else maxi(2, thickness - 2)
		for i in range(0, th):
			_px(img, ci + dx, yb + i, trim if i == th - 1 else col)
	# crown: a shallow triangle for the tricorn, a tall box for the captain
	var crown_top: int = top - (17 if captain else 6)
	var crown_bottom: int = brim_y + 1
	var hw_top: float = 9.0 if captain else 5.0
	var hw_bot: float = 21.0 if captain else 20.0
	for y in range(crown_top, crown_bottom):
		var t2: float = float(y - crown_top) / maxf(1.0, float(crown_bottom - crown_top))
		var hw: int = int(round(lerpf(hw_top, hw_bot, t2) * scale))
		_span(img, y, ci - hw, ci + hw, col)
		_span(img, y, ci - hw, mini(ci - hw + 1, ci + hw), col.darkened(0.30))
	if captain:
		# gold band and a small glint on the front of the crown
		var band_y: int = brim_y - 8
		var band_hw: int = int(round(17.0 * scale))
		for y in range(band_y, band_y + 2):
			_span(img, y, ci - band_hw, ci + band_hw, Color.html(HAT_GOLD))
		var glint: Color = Color.html(HAT_GLINT)
		for yy in range(brim_y - 12, brim_y - 10):
			for xx in range(ci - 1, ci + 1):
				_px(img, xx, yy, glint)
	else:
		# trim along the crown base and a cockade on the front of the brim
		_span(img, crown_bottom, ci - int(round(hw_bot * scale)), ci + int(round(hw_bot * scale)), trim)
		for yy in range(brim_y - 3, brim_y - 1):
			for xx in range(ci - 1, ci + 2):
				_px(img, xx, yy, trim)


static func _paint_hood(img: Image, g: Dictionary) -> void:
	var col: Color = Color.html(HAT_HOOD)
	var dark: Color = col.darkened(0.30)
	var cx: float = float(g["cx"])
	var cy: float = float(g["cy"])
	var rx: float = float(g["rx"])
	var ry: float = float(g["ry"])
	var scale: float = float(g["scale"])
	var sh_top: int = int(g["sh_top"])
	var neck_u: float = float(g["neck_hw"]) / rx + 0.05
	# drape over the shoulders, open at the face and down the throat
	var y_drape0: int = int(round(cy + 0.15 * ry))
	var y_drape1: int = int(round(float(sh_top) + 9.0 * scale))
	for y in range(y_drape0, y_drape1 + 1):
		var v: float = (float(y) - cy) / ry
		var t: float = float(y - y_drape0) / maxf(1.0, float(y_drape1 - y_drape0))
		var hw: float = (1.22 + 0.16 * t) * rx
		var xa: int = int(round(cx - hw))
		var xb: int = int(round(cx + hw))
		for x in range(xa, xb + 1):
			var u: float = (float(x) - cx) / rx
			if _oval(u, v, 0.98, 1.00, 0.0, 0.10):
				continue
			if y <= sh_top and absf(u) < neck_u:
				continue
			_px(img, x, y, dark if (absf(u) > 0.92 and y < sh_top) else col)
	# cowl around the head, with an opening for the face
	var y0: int = int(round(cy - 1.32 * ry))
	var y1: int = int(round(cy + 1.12 * ry))
	var x0: int = int(floor(cx - 1.36 * rx))
	var x1: int = int(ceil(cx + 1.36 * rx))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var u: float = (float(x) - cx) / rx
			var v: float = (float(y) - cy) / ry
			if not _oval(u, v, 1.26, 1.22, 0.0, -0.06):
				continue
			if _oval(u, v, 0.98, 1.00, 0.0, 0.10):
				continue
			var tone: Color = dark if u < -0.35 else col
			if _oval(u, v, 1.05, 1.07, 0.0, 0.10):
				tone = dark
			_px(img, x, y, tone)
