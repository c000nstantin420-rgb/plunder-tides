extends SceneTree
## Acceptance tests for the procedural bust portrait generator
## (scripts/ui/portrait_gen.gd) and the portrait_palettes data file.
##
## Every check is measured off the real 96x96 pixels make() returns - no
## mock, no assumptions about the drawing code.

const PortraitGen = preload("res://scripts/ui/portrait_gen.gd")
const Palettes = preload("res://scripts/data/portrait_palettes.gd")

const HAIR_STYLES := ["short", "long", "braid", "bun", "shaved", "dreads", "topknot"]
const HATS := ["none", "bandana", "cap", "tricorn", "captain", "hood"]
const SIZE := 96

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + label + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + label + ("   [" + detail + "]" if detail != "" else ""))


func _run() -> void:
	PortraitGen.clear_cache()
	var pal: Dictionary = Palettes.new().get_defs()

	# ------------------------------------------------------------------
	# (j) palettes file
	# ------------------------------------------------------------------
	var pal_inst = Palettes.new()
	ok(pal_inst.section() == "portrait_palettes", "palettes section is 'portrait_palettes'",
		String(pal_inst.section()))
	var pal_defs: Dictionary = pal_inst.get_defs()
	ok(pal_defs.has("skin") and pal_defs.has("hair") and pal_defs.has("shirt") and pal_defs.has("pants"),
		"palettes expose skin / hair / shirt / pants", str(pal_defs.keys()))
	var want_sizes: Dictionary = {"skin": 8, "hair": 8, "shirt": 8, "pants": 6}
	for key in ["skin", "hair", "shirt", "pants"]:
		var pool: Variant = pal_defs.get(key, [])
		var arr: Array = pool if pool is Array else []
		ok(arr.size() == int(want_sizes[key]), "palette '%s' has %d entries" % [key, int(want_sizes[key])],
			"%d found" % arr.size())
		ok(_all_hex(arr), "palette '%s' entries are all #rrggbb" % key, _bad_hex(arr))
		ok(_all_unique(arr), "palette '%s' has no duplicates" % key, "%d entries" % arr.size())
		var lower: bool = true
		for value in arr:
			if value is String and String(value) != String(value).to_lower():
				lower = false
		ok(lower, "palette '%s' entries are lowercase" % key, "8/8" if lower else "uppercase found")

	# ------------------------------------------------------------------
	# (a) + (b): 50 random valid looks, size, transparent background, bust
	# ------------------------------------------------------------------
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261231
	var bad_tex: int = 0
	var bad_tex_note: String = ""
	var empty_img: int = 0
	var min_clear: float = 1.0
	var min_column: float = 1.0
	var column_band_ok: bool = true
	var min_opaque: int = SIZE * SIZE
	for i in range(50):
		var look: Dictionary = _rand_look(rng, pal)
		var tex: ImageTexture = PortraitGen.make(look)
		if tex == null or not (tex is ImageTexture):
			bad_tex += 1
			bad_tex_note = "look %d: null" % i
			continue
		if tex.get_width() != SIZE or tex.get_height() != SIZE:
			bad_tex += 1
			bad_tex_note = "look %d: %dx%d" % [i, tex.get_width(), tex.get_height()]
			continue
		var img: Image = tex.get_image()
		if img == null or img.get_width() * img.get_height() == 0:
			empty_img += 1
			continue
		var stats: Dictionary = _alpha_stats(img)
		var total: int = int(stats["total"])
		var clear: int = int(stats["clear"])
		min_clear = minf(min_clear, float(clear) / float(total))
		min_opaque = mini(min_opaque, total - clear)
		min_column = minf(min_column, float(_column_opaque(img, SIZE / 2)) / float(SIZE))
		if not _column_solid(img, SIZE / 2, int(SIZE * 0.42), int(SIZE * 0.95)):
			column_band_ok = false
	ok(bad_tex == 0, "make() returns a 96x96 ImageTexture for 50 random looks",
		"50 textures" if bad_tex == 0 else bad_tex_note)
	ok(empty_img == 0, "no random look produced an empty image", "%d empty" % empty_img)
	ok(min_opaque > 1200, "every random look has a real bust (opaque pixels)",
		"min %d opaque of %d" % [min_opaque, SIZE * SIZE])
	ok(min_clear >= 0.35, "background is at least 35% transparent on 50 random looks",
		"min %.1f%% fully transparent" % (min_clear * 100.0))
	ok(min_column >= 0.60, "centre column is mostly opaque on 50 random looks",
		"min %.0f%% of the column opaque" % (min_column * 100.0))
	ok(column_band_ok, "centre column is solid from 42% to 95% of the height",
		"all 50 looks")

	# non-default sizes scale with the same bust
	var base_look: Dictionary = _look("m", "#bd8f66", "#2b1c12", "short", 0.0, "none", "#2f4858")
	var small_tex: ImageTexture = PortraitGen.make(base_look, 64)
	var big_tex: ImageTexture = PortraitGen.make(base_look, 128)
	ok(small_tex.get_width() == 64 and small_tex.get_height() == 64,
		"size 64 gives a 64x64 texture", "%dx%d" % [small_tex.get_width(), small_tex.get_height()])
	ok(big_tex.get_width() == 128 and big_tex.get_height() == 128,
		"size 128 gives a 128x128 texture", "%dx%d" % [big_tex.get_width(), big_tex.get_height()])
	ok(_column_solid(big_tex.get_image(), 64, 58, 120), "the bust fills the centre column at 128px",
		"opaque 58..120")
	ok(_alpha_stats(small_tex.get_image())["clear"] > 0, "size 64 keeps a transparent margin",
		"clear px = %d" % int(_alpha_stats(small_tex.get_image())["clear"]))

	# ------------------------------------------------------------------
	# (c) skin colour really is the head colour (centre 30x30)
	# ------------------------------------------------------------------
	var head_cases: Array = [
		["contract female braid bandana", _look("f", "#c8946a", "#3a2418", "braid", 0.0, "bandana", "#7a3b2e")],
		["male short", _look("m", "#bd8f66", "#2b1c12", "short", 0.0, "none", "#2f4858")],
		["female long", _look("f", "#dcb48c", "#c9a05a", "long", 0.0, "none", "#45543a")],
		["male cap", _look("m", "#8f5f3e", "#2b1c12", "short", 0.0, "cap", "#6b5a3e")],
		["male tricorn", _look("m", "#bd8f66", "#4d2f1a", "short", 0.0, "tricorn", "#2f4858")],
		["female hood", _look("f", "#dcb48c", "#8a5f2e", "long", 0.0, "hood", "#5a3a4a")],
		["male shaved", _look("m", "#8f5f3e", "#3a2418", "shaved", 0.0, "none", "#3f3f46")],
		["male dreads", _look("m", "#633d28", "#1b1310", "dreads", 0.0, "none", "#5a3a4a")],
		["male captain long", _look("m", "#c8946a", "#3a2418", "long", 0.0, "captain", "#7a3b2e")],
		["male full beard", _look("m", "#a87550", "#2b1c12", "short", 1.0, "none", "#45543a")],
		["female bun", _look("f", "#4f2f1f", "#1b1310", "bun", 0.0, "none", "#3f3f46")],
		["male topknot", _look("m", "#a87550", "#6b4423", "topknot", 0.0, "none", "#6b5a3e")]
	]
	var min_skin: float = 1.0
	var min_skin_case: String = ""
	var skin_table: String = ""
	for case in head_cases:
		var case_look: Dictionary = case[1]
		var cimg: Image = PortraitGen.make(case_look).get_image()
		var skin_col: Color = Color.html(String(case_look["skin"]))
		var hits: int = _count_near(cimg, Rect2i(33, 33, 30, 30), skin_col, 0.08)
		var frac: float = float(hits) / 900.0
		skin_table += "%s %.0f%% " % [String(case[0]).split(" ")[0], frac * 100.0]
		if frac < min_skin:
			min_skin = frac
			min_skin_case = String(case[0])
	ok(min_skin > 0.40, "skin colour covers >40% of the centre 30x30 for every headwear case",
		"min %.1f%% (%s) | %s" % [min_skin * 100.0, min_skin_case, skin_table])

	# ------------------------------------------------------------------
	# (d) 'long' paints the upper head band, 'shaved' leaves it bare
	# ------------------------------------------------------------------
	var hair_col := Color.html("#3a2418")
	var long_look: Dictionary = _look("f", "#c8946a", "#3a2418", "long", 0.0, "none", "#7a3b2e")
	var long_img: Image = PortraitGen.make(long_look).get_image()
	var long_top: int = _first_opaque_row(long_img)
	var long_band: int = _count_near(long_img, Rect2i(0, long_top + 1, SIZE, 9), hair_col, 0.10)
	var shaved_look: Dictionary = _look("m", "#8f5f3e", "#3a2418", "shaved", 0.0, "none", "#3f3f46")
	var shaved_img: Image = PortraitGen.make(shaved_look).get_image()
	var shaved_top: int = _first_opaque_row(shaved_img)
	var above_band: int = _count_near(shaved_img, Rect2i(0, maxi(shaved_top - 10, 0), SIZE, 8), hair_col, 0.10)
	var shaved_upper: int = _count_near(shaved_img, Rect2i(0, shaved_top + 1, SIZE, 9), hair_col, 0.10)
	ok(long_band > 60, "'long' puts hair colour in the upper head band",
		"head top row %d, %d hair px in rows %d..%d" % [long_top, long_band, long_top + 1, long_top + 9])
	ok(above_band == 0, "'shaved' leaves the space above the head free of hair colour",
		"%d hair px above row %d" % [above_band, shaved_top])
	ok(shaved_upper < 20, "'shaved' has no top cap inside the head either",
		"%d hair px in the top band" % shaved_upper)

	# ------------------------------------------------------------------
	# (e) hat silhouettes change the opaque pixel count
	# ------------------------------------------------------------------
	var hat_counts: Dictionary = {}
	var hat_data: Array = []
	for hat in HATS:
		var hat_look: Dictionary = base_look.duplicate(true)
		hat_look["hat"] = hat
		var himg: Image = PortraitGen.make(hat_look).get_image()
		hat_counts[hat] = _opaque_count(himg)
		hat_data.append(himg.get_data())
	ok(int(hat_counts["tricorn"]) > int(hat_counts["none"]),
		"a tricorn has more opaque pixels than no hat",
		"tricorn %d vs none %d" % [int(hat_counts["tricorn"]), int(hat_counts["none"])])
	var hats_distinct: bool = true
	for i in range(hat_data.size()):
		for j in range(i + 1, hat_data.size()):
			if hat_data[i] == hat_data[j]:
				hats_distinct = false
	ok(hats_distinct, "all six hats produce different silhouettes", "6 pairwise comparisons")
	ok(int(hat_counts["hood"]) > int(hat_counts["none"]) and int(hat_counts["cap"]) > int(hat_counts["none"]),
		"hood and cap add opaque pixels too",
		"hood %d, cap %d, captain %d, bandana %d, none %d" % [
			int(hat_counts["hood"]), int(hat_counts["cap"]), int(hat_counts["captain"]),
			int(hat_counts["bandana"]), int(hat_counts["none"])])

	# all seven hair styles give different silhouettes
	var style_data: Array = []
	for style in HAIR_STYLES:
		var s_look: Dictionary = base_look.duplicate(true)
		s_look["hair_style"] = style
		style_data.append(PortraitGen.make(s_look).get_image().get_data())
	var styles_distinct: bool = true
	for i in range(style_data.size()):
		for j in range(i + 1, style_data.size()):
			if style_data[i] == style_data[j]:
				styles_distinct = false
	ok(styles_distinct, "all seven hair styles produce different silhouettes", "21 pairwise comparisons")

	# ------------------------------------------------------------------
	# (f) beard 1.0 fills the jaw band, 0.0 leaves it clean
	# ------------------------------------------------------------------
	var jaw_band := Rect2i(32, 57, 32, 7)
	var no_beard_img: Image = PortraitGen.make(base_look).get_image()
	var beard_look: Dictionary = base_look.duplicate(true)
	beard_look["beard"] = 1.0
	var full_beard_img: Image = PortraitGen.make(beard_look).get_image()
	var beard_none_count: int = _count_near(no_beard_img, jaw_band, Color.html("#2b1c12"), 0.10)
	var beard_full_count: int = _count_near(full_beard_img, jaw_band, Color.html("#2b1c12"), 0.10)
	ok(beard_none_count == 0, "beard 0.0 leaves the jaw band free of hair colour",
		"%d hair px in rows 57..63" % beard_none_count)
	ok(beard_full_count > 60, "beard 1.0 fills the jaw band with hair colour",
		"%d hair px in rows 57..63" % beard_full_count)
	var stubble_look: Dictionary = base_look.duplicate(true)
	stubble_look["beard"] = 0.3
	var stubble_count: int = _count_near(PortraitGen.make(stubble_look).get_image(), jaw_band,
		Color.html("#2b1c12"), 0.10)
	ok(stubble_count > 20 and stubble_count < beard_full_count,
		"beard 0.3 is stubble between the two extremes",
		"stubble %d px, full %d px" % [stubble_count, beard_full_count])

	# ------------------------------------------------------------------
	# (g) determinism
	# ------------------------------------------------------------------
	var det_look: Dictionary = _look("f", "#c8946a", "#3a2418", "braid", 0.0, "bandana", "#7a3b2e")
	PortraitGen.clear_cache()
	var det_a: PackedByteArray = PortraitGen.make(det_look).get_image().get_data()
	PortraitGen.clear_cache()
	var det_b: PackedByteArray = PortraitGen.make(det_look).get_image().get_data()
	ok(det_a == det_b, "same look is pixel-identical across a cache clear", "%d bytes" % det_a.size())
	var det_look2: Dictionary = det_look.duplicate(true)
	det_look2["hat"] = "tricorn"
	det_look2["beard"] = 0.5
	PortraitGen.clear_cache()
	var det_c: PackedByteArray = PortraitGen.make(det_look2).get_image().get_data()
	PortraitGen.clear_cache()
	var det_d: PackedByteArray = PortraitGen.make(det_look2).get_image().get_data()
	ok(det_c == det_d, "a second look is deterministic too", "%d bytes" % det_c.size())

	# ------------------------------------------------------------------
	# (h) unknown values / missing keys never crash
	# ------------------------------------------------------------------
	var junk: Dictionary = {
		"gender": "x", "skin": "not-a-colour", "hair": "#12", "hair_style": "mohawk",
		"beard": "lots", "hat": "sombrero", "shirt": "", "pants": 42,
		"height": "tall", "build": null, "extra": [1, 2, 3]
	}
	var junk_tex: ImageTexture = PortraitGen.make(junk)
	var junk_ok: bool = junk_tex != null and junk_tex.get_width() == SIZE and junk_tex.get_height() == SIZE
	var junk_img: Image = junk_tex.get_image() if junk_tex != null else null
	var junk_opaque: int = _opaque_count(junk_img) if junk_img != null else 0
	ok(junk_ok and junk_opaque > 1500, "malformed look still draws a full bust",
		"%d opaque px" % junk_opaque)
	var empty_tex: ImageTexture = PortraitGen.make({})
	ok(empty_tex != null and empty_tex.get_width() == SIZE and _opaque_count(empty_tex.get_image()) > 1500,
		"an empty look dict draws the default bust", "opaque %d" % _opaque_count(empty_tex.get_image()))
	var partial: Dictionary = {"gender": "f", "hair_style": "long", "hat": "hood"}
	ok(PortraitGen.make(partial) != null, "a partly filled look dict is accepted", "3 keys")
	ok(PortraitGen.look_signature(junk) == PortraitGen.look_signature({}),
		"unknown values normalise to the same signature as an empty look",
		PortraitGen.look_signature({}))
	var reordered: Dictionary = {
		"build": 1.0, "height": 1.0, "pants": "#2b2b2b", "shirt": "#7a3b2e", "hat": "none",
		"beard": 0.0, "hair_style": "short", "hair": "#3a2418", "skin": "#c8946a", "gender": "m"
	}
	ok(PortraitGen.look_signature(reordered) == PortraitGen.look_signature({}),
		"key order does not change the signature", "field order independent")
	ok(PortraitGen.look_signature({"beard": 0.5, "skin": "#FFFFFF"}) != PortraitGen.look_signature({}),
		"changing a field changes the signature", "beard + skin")
	var big_numbers: Dictionary = {"height": 99.0, "build": -5.0, "beard": 9.0}
	ok(PortraitGen.make(big_numbers) != null, "out-of-range numbers are clamped, not fatal",
		PortraitGen.look_signature(big_numbers))

	# ------------------------------------------------------------------
	# (i) cache identity
	# ------------------------------------------------------------------
	PortraitGen.clear_cache()
	var cache_look: Dictionary = _look("m", "#bd8f66", "#4d2f1a", "short", 0.0, "cap", "#2f4858")
	var t1: ImageTexture = PortraitGen.make(cache_look)
	var t2: ImageTexture = PortraitGen.make(cache_look)
	ok(t1.get_instance_id() == t2.get_instance_id(), "two calls with the same look share one texture",
		"instance %d" % t1.get_instance_id())
	var other_look: Dictionary = cache_look.duplicate(true)
	other_look["hat"] = "tricorn"
	var t3: ImageTexture = PortraitGen.make(other_look)
	ok(t3.get_instance_id() != t1.get_instance_id(), "a different look gets its own texture",
		"instance %d" % t3.get_instance_id())
	PortraitGen.clear_cache()
	var t4: ImageTexture = PortraitGen.make(cache_look)
	ok(t4.get_instance_id() != t1.get_instance_id(), "clear_cache() drops the cached texture",
		"old %d new %d" % [t1.get_instance_id(), t4.get_instance_id()])
	var t5: ImageTexture = PortraitGen.make(cache_look, 64)
	ok(t5.get_width() == 64 and t5.get_instance_id() != t4.get_instance_id(),
		"size is part of the cache key", "96px %d vs 64px %d" % [t4.get_instance_id(), t5.get_instance_id()])

	# ------------------------------------------------------------------
	# (k) gender shape difference, measured on the opaque silhouette
	# ------------------------------------------------------------------
	var male_look: Dictionary = _look("m", "#bd8f66", "#2b1c12", "shaved", 0.0, "none", "#2f4858")
	var female_look: Dictionary = male_look.duplicate(true)
	female_look["gender"] = "f"
	var male_img: Image = PortraitGen.make(male_look).get_image()
	var female_img: Image = PortraitGen.make(female_look).get_image()
	var male_top: int = _first_opaque_row(male_img)
	var female_top: int = _first_opaque_row(female_img)
	var jaw_y0: int = int(round(float(male_top) + 0.33 * SIZE))
	var jaw_y1: int = int(round(float(male_top) + 0.385 * SIZE))
	var male_jaw: float = _mean_opaque_width(male_img, jaw_y0, jaw_y1)
	var female_jaw: float = _mean_opaque_width(female_img, jaw_y0, jaw_y1)
	ok(male_jaw - female_jaw >= 2.0, "male jaw is at least 2 px wider than female",
		"male %.1f px, female %.1f px, delta %.1f px (rows %d..%d)" % [
			male_jaw, female_jaw, male_jaw - female_jaw, jaw_y0, jaw_y1])
	var eye_y: int = male_top + 21
	var male_eye: int = _row_opaque_width(male_img, eye_y)
	var female_eye: int = _row_opaque_width(female_img, eye_y)
	ok(male_eye - female_eye >= 2, "male head is at least 2 px wider at the eye row",
		"male %d px, female %d px (row %d)" % [male_eye, female_eye, eye_y])
	# brows: two rows on a man, a thin arch on a woman - counted in brow colour
	var brow_col: Color = Color.html("#2b1c12").darkened(0.18)
	var brow_region := Rect2i(30, 38, 36, 6)
	var male_brow: int = _count_near(male_img, brow_region, brow_col, 0.05)
	var female_brow: int = _count_near(female_img, brow_region, brow_col, 0.05)
	ok(male_brow > female_brow, "male brows are heavier than the female arch",
		"male %d brow px, female %d brow px" % [male_brow, female_brow])
	var hair_bold := Color.html("#2b1c12")
	var male_long: Dictionary = male_look.duplicate(true)
	male_long["hair_style"] = "long"
	var female_long: Dictionary = male_long.duplicate(true)
	female_long["gender"] = "f"
	var male_hair: int = _count_near(PortraitGen.make(male_long).get_image(), Rect2i(0, 0, SIZE, SIZE), hair_bold, 0.10)
	var female_hair: int = _count_near(PortraitGen.make(female_long).get_image(), Rect2i(0, 0, SIZE, SIZE), hair_bold, 0.10)
	ok(female_hair > male_hair, "female long hair carries more mass than the same male cut",
		"female %d px, male %d px" % [female_hair, male_hair])

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------------------
# Test helpers
# ---------------------------------------------------------------------------

func _look(gender: String, skin: String, hair: String, style: String, beard: float, hat: String, shirt: String) -> Dictionary:
	return {
		"gender": gender, "skin": skin, "hair": hair, "hair_style": style,
		"beard": beard, "hat": hat, "shirt": shirt, "pants": "#2b2b2b",
		"height": 1.0, "build": 1.0
	}


func _rand_look(rng: RandomNumberGenerator, pal: Dictionary) -> Dictionary:
	var skins: Array = pal["skin"]
	var hairs: Array = pal["hair"]
	var shirts: Array = pal["shirt"]
	var pants: Array = pal["pants"]
	return {
		"gender": "f" if rng.randf() < 0.5 else "m",
		"skin": skins[rng.randi_range(0, skins.size() - 1)],
		"hair": hairs[rng.randi_range(0, hairs.size() - 1)],
		"hair_style": HAIR_STYLES[rng.randi_range(0, HAIR_STYLES.size() - 1)],
		"beard": rng.randf(),
		"hat": HATS[rng.randi_range(0, HATS.size() - 1)],
		"shirt": shirts[rng.randi_range(0, shirts.size() - 1)],
		"pants": pants[rng.randi_range(0, pants.size() - 1)],
		"height": lerpf(0.88, 1.14, rng.randf()),
		"build": lerpf(0.85, 1.2, rng.randf())
	}


func _alpha_stats(img: Image) -> Dictionary:
	var data: PackedByteArray = img.get_data()
	var total: int = img.get_width() * img.get_height()
	var clear: int = 0
	var i: int = 3
	for p in range(total):
		if data[i] == 0:
			clear += 1
		i += 4
	return {"clear": clear, "total": total}


func _opaque_count(img: Image) -> int:
	if img == null:
		return 0
	var stats: Dictionary = _alpha_stats(img)
	return int(stats["total"]) - int(stats["clear"])


func _is_opaque(img: Image, x: int, y: int) -> bool:
	return img.get_pixel(x, y).a > 0.5


func _column_opaque(img: Image, x: int) -> int:
	var n: int = 0
	for y in range(img.get_height()):
		if _is_opaque(img, x, y):
			n += 1
	return n


func _column_solid(img: Image, x: int, y0: int, y1: int) -> bool:
	for y in range(y0, y1 + 1):
		if not _is_opaque(img, x, y):
			return false
	return true


func _first_opaque_row(img: Image, x: int = -1) -> int:
	var cx: int = (img.get_width() / 2) if x < 0 else x
	for y in range(img.get_height()):
		if _is_opaque(img, cx, y):
			return y
	return img.get_height()


func _row_opaque_width(img: Image, y: int) -> int:
	var n: int = 0
	for x in range(img.get_width()):
		if _is_opaque(img, x, y):
			n += 1
	return n


func _mean_opaque_width(img: Image, y0: int, y1: int) -> float:
	var total: int = 0
	var rows: int = 0
	for y in range(y0, y1 + 1):
		total += _row_opaque_width(img, y)
		rows += 1
	return float(total) / maxf(1.0, float(rows))


func _count_near(img: Image, rect: Rect2i, colour: Color, tol: float) -> int:
	var n: int = 0
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var c: Color = img.get_pixel(x, y)
			if c.a <= 0.5:
				continue
			if _dist(c, colour) <= tol:
				n += 1
	return n


func _dist(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


func _all_hex(values: Array) -> bool:
	for value in values:
		if not (value is String):
			return false
		var text: String = value
		if text.length() != 7 or text[0] != "#":
			return false
		for i in range(1, 7):
			var ch: String = text[i]
			var digit: bool = (ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")
			if not digit:
				return false
	return true


func _bad_hex(values: Array) -> String:
	for value in values:
		if not (value is String):
			return "non-string entry"
		var text: String = value
		if text.length() != 7 or text[0] != "#":
			return "bad entry " + text
		for i in range(1, 7):
			var ch: String = text[i]
			var digit: bool = (ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")
			if not digit:
				return "bad entry " + text
	return "%d entries" % values.size()


func _all_unique(values: Array) -> bool:
	var seen: Dictionary = {}
	for value in values:
		if seen.has(value):
			return false
		seen[value] = true
	return true
