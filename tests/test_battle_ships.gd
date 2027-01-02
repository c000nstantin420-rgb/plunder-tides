extends SceneTree
## Headless tests for scripts/ui/battle_ships.gd — the 2D side-view ship art.
##
## The module returns geometry, not pixels: every check here reads counts,
## spans, areas, shares and the published palette / draw order, so a headless
## run proves the numbers the battle screen will draw.
##   $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_battle_ships.gd

const BS = preload("res://scripts/ui/battle_ships.gd")

const EXPECTED_ORDER: String = "shadow>hull_upper>hull_mid>hull_lower>planking>wale>gunports>masts>sails>shrouds>ratlines>outlines>details"
const REQUIRED_COLOURS: Array = [
	"hull_upper", "hull_mid", "hull_under", "planking", "wale",
	"gunport", "sail", "sail_shadow", "mast", "rope", "outline"
]
const TEST_CLASSES: Array = ["skiff", "fisher", "sloop", "brig", "galleon", "frigate", "line", "flagship"]
const L: float = 200.0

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


func lightness(c: Color) -> float:
	return (maxf(c.r, maxf(c.g, c.b)) + minf(c.r, minf(c.g, c.b))) * 0.5


func all_finite(v) -> bool:
	if v is Vector2:
		return is_finite(v.x) and is_finite(v.y)
	if v is PackedVector2Array:
		for p in v:
			if not (is_finite(p.x) and is_finite(p.y)):
				return false
		return true
	if v is Array:
		for e in v:
			if not all_finite(e):
				return false
		return true
	if v is Dictionary:
		for k in v:
			if not all_finite(v[k]):
				return false
		return true
	if v is float:
		return is_finite(v)
	if v is Rect2:
		return all_finite(v.position) and all_finite(v.size)
	return true


func poly_area(pts: PackedVector2Array) -> float:
	if pts.size() < 3:
		return 0.0
	var sum: float = 0.0
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		sum += a.x * b.y - b.x * a.y
	return absf(sum) * 0.5


func _run() -> void:
	var st: Dictionary = BS.state()
	var classes: Dictionary = st["classes"]

	# ---------------------------------------------------------------- palette --
	var pal: Dictionary = BS.palette()
	ok(pal.size() >= 8, "palette has at least 8 named colours", str(pal.size()))
	for name in REQUIRED_COLOURS:
		ok(pal.has(name), "palette publishes '%s'" % name)
	var all_light: bool = true
	var all_alpha: bool = true
	var min_l: float = 1.0
	var max_l: float = 0.0
	for k in pal:
		var c: Color = pal[k]
		var l: float = lightness(c)
		min_l = minf(min_l, l)
		max_l = maxf(max_l, l)
		if l < 0.06 or l > 0.94:
			all_light = false
		if absf(c.a - 1.0) > 0.0001:
			all_alpha = false
	ok(all_light, "every palette entry is inside lightness 0.06..0.94",
		"%.3f..%.3f" % [min_l, max_l])
	ok(min_l > 0.06 and max_l < 0.94, "palette avoids crushed black and blown white",
		"%.3f..%.3f" % [min_l, max_l])
	ok(all_alpha, "every palette entry is fully opaque")

	# -------------------------------------------------------------- draw order --
	ok(String(st["draw_order_string"]) == EXPECTED_ORDER, "state() publishes the frozen draw order string",
		String(st["draw_order_string"]))
	var order: Array = st["draw_order"]
	ok(order.size() == 13, "draw order has 13 painter steps", str(order.size()))
	ok(String(">".join(order)) == EXPECTED_ORDER, "draw order array joins to the same string")
	ok(String(order[0]) == "shadow" and String(order[order.size() - 1]) == "details",
		"shadow is first and details last")
	ok(order.find("hull_upper") < order.find("hull_mid") and order.find("hull_mid") < order.find("hull_lower"),
		"the three hull zones are drawn upper, mid, lower")
	ok(order.find("gunports") < order.find("masts") and order.find("masts") < order.find("sails"),
		"gunports are under the rig, sails above the masts")
	ok(order.find("shrouds") < order.find("outlines") and order.find("outlines") < order.find("details"),
		"rigging sits under outlines and details")
	var strokes: Dictionary = st["strokes"]
	ok(absf(float(strokes["hull"]) - 2.5) < 0.001, "hull outline is 2.5 px")
	ok(absf(float(strokes["sail"]) - 1.5) < 0.001, "sail outline is 1.5 px")
	ok(absf(float(strokes["mast"]) - 1.0) < 0.001, "mast outline is 1.0 px")
	ok(str(BS.stroke_spec()) == str(strokes), "stroke_spec() equals state()['strokes']")

	# --------------------------------------------------------------- class set --
	ok((classes as Dictionary).size() == 8, "state publishes 8 classes", str((classes as Dictionary).size()))
	var ids: Array = BS.class_ids()
	ok(ids == TEST_CLASSES, "class_ids() is skiff..flagship in order", str(ids))
	var last_len: float = -1.0
	var last_masts: int = 0
	var last_sails: int = 0
	var mast_set: Dictionary = {}
	var sail_set: Dictionary = {}
	for cid in TEST_CLASSES:
		var cd: Dictionary = BS.class_def(String(cid))
		var cm: Dictionary = classes[cid]
		var length_m: float = float(cd["length_m"])
		ok(length_m > last_len, "%s hull length grows with the class table" % cid,
			"%.1f > %.1f" % [length_m, last_len])
		last_len = length_m
		ok(int(cd["masts"]) >= last_masts, "%s mast count does not drop" % cid)
		last_masts = int(cd["masts"])
		ok(int(cm["masts"]) == int(cd["masts"]), "%s state mast count matches its class row" % cid)
		ok(int(cm["sails"]) >= last_sails, "%s sail count does not drop" % cid)
		last_sails = int(cm["sails"])
		mast_set[int(cd["masts"])] = true
		sail_set[int(cm["sails"])] = true
		ok(length_m >= 7.5 and length_m <= 80.0, "%s length is a believable hull" % cid, "%.1f m" % length_m)
	ok(mast_set.size() >= 3, "classes differ by mast count", str(mast_set.keys()))
	ok(sail_set.size() >= 4, "classes differ by sail count", str(sail_set.keys()))
	var combos: Dictionary = {}
	for cid3 in TEST_CLASSES:
		var cm3: Dictionary = classes[cid3]
		combos["%d_%d_%.1f" % [int(cm3["masts"]), int(cm3["sails"]), float(cm3["length_m"])]] = true
	ok(combos.size() == 8, "every class has a unique mast/sail/length proportion",
		str(combos.keys()))
	ok(int(classes["skiff"]["masts"]) == 1 and int(classes["flagship"]["masts"]) == 4,
		"skiff has one mast and flagship four")
	ok(int(classes["skiff"]["sails"]) == 1, "the skiff carries one sail")
	ok(int(classes["flagship"]["sails"]) >= 12, "the flagship carries a full rig",
		str(classes["flagship"]["sails"]))
	for cid2 in TEST_CLASSES:
		var cd2: Dictionary = BS.class_def(String(cid2))
		ok(int(cd2["masts"]) >= 1 and int(cd2["masts"]) <= 4, "%s mast count is 1..4" % cid2)
		if String(cd2["sail_kind"]) == "square":
			ok(int(cd2["per_mast"]) >= 2 and int(cd2["per_mast"]) <= 3,
				"%s carries 2..3 square sails per mast" % cid2)
	ok(BS.canon_class("sloop_a") == "sloop", "sloop_a maps to the sloop silhouette")
	ok(BS.canon_class("naval_cutter") == "brig", "naval_cutter maps to the brig silhouette")
	ok(BS.canon_class("naval_frigate") == "frigate", "naval_frigate maps to the frigate silhouette")
	ok(BS.canon_class("flagship_b") == "flagship", "flagship_b maps to the flagship silhouette")
	ok(BS.canon_class("fishing_yawl") == "fisher", "fishing_yawl maps to the fisher silhouette")

	# --------------------------------------------------------- per-class build --
	var shares: Dictionary = {}
	for cid in TEST_CLASSES:
		var c: String = String(cid)
		var s: Dictionary = BS.silhouette(c, L, true, 7)
		var cd: Dictionary = BS.class_def(c)
		shares[c] = float(s["sail_share"])
		ok(bool(s["ok"]), "%s silhouette builds" % c)
		ok(String(s["class_id"]) == c, "%s reports its canonical class id" % c)
		ok(absf(float(s["length_px"]) - L) < 0.001, "%s draws at 200 px hull length" % c)
		ok(not bool(s["clamped"]), "%s at 200 px needs no clamping" % c)
		ok(all_finite(s), "%s has no NaN or infinity in any geometry" % c)

		var hull: PackedVector2Array = s["hull_outline"]
		var deck: PackedVector2Array = s["deck"]
		var sheer: PackedVector2Array = s["sheer"]
		var keel: PackedVector2Array = s["keel"]
		var wale: PackedVector2Array = s["wale"]
		var wale_band: PackedVector2Array = s["wale_band"]
		ok(hull.size() == 31, "%s hull outline has 31 points" % c, str(hull.size()))
		ok(deck.size() == 15, "%s deck line has 15 samples" % c, str(deck.size()))
		ok(sheer.size() == deck.size(), "%s sheer mirrors the deck samples" % c)
		ok(keel.size() == 15 and wale.size() == 15, "%s keel and wale have 15 samples" % c)
		ok(wale_band.size() == 30, "%s wale band is a closed 30-point strip" % c, str(wale_band.size()))

		# sheer rise direction: the deck is higher (smaller y) at both ends
		ok(deck[0].y < deck[7].y and deck[14].y < deck[7].y,
			"%s sheer rises at bow and stern" % c,
			"%.1f/%.1f/%.1f" % [deck[0].y, deck[7].y, deck[14].y])
		ok(deck[7].y < 0.0, "%s deck is above the waterline" % c, "%.1f" % deck[7].y)
		ok(keel[7].y > 0.0, "%s keel is below the waterline" % c, "%.1f" % keel[7].y)

		# tumblehome: the deck edge is inset from the wale at both ends
		ok(float(s["tumblehome_px"]) > 0.0, "%s has a positive tumblehome inset" % c)
		ok(deck[0].x > wale[0].x and deck[14].x < wale[14].x,
			"%s topsides tumble in from the wale" % c,
			"%.1f/%.1f %.1f/%.1f" % [deck[0].x, wale[0].x, deck[14].x, wale[14].x])
		var wale_span: float = wale[14].x - wale[0].x
		ok(wale_span >= 0.80 * L, "%s wale spans at least 80%% of the hull" % c,
			"%.1f px" % wale_span)
		ok(poly_area(wale_band) > 0.0, "%s wale band has area" % c)
		ok(poly_area(hull) > 0.0, "%s hull fill has area" % c)

		# bowsprit at the class proportion
		var bs: PackedVector2Array = s["bowsprit"]
		ok(bs.size() == 2, "%s bowsprit is a two-point spar" % c)
		var want_over: float = L * float(cd["bowsprit"])
		ok(absf((bs[1].x - bs[0].x) - want_over) <= 0.02 * L,
			"%s bowsprit projects at the class proportion" % c,
			"%.1f vs %.1f px" % [bs[1].x - bs[0].x, want_over])
		ok(absf(float(s["bowsprit_px"]) - want_over) < 0.001,
			"%s publishes its bowsprit overhang" % c)

		# rudder and stem read as gear at the right ends
		var rudder: PackedVector2Array = s["rudder"]
		ok(poly_area(rudder) > 0.0, "%s rudder has area" % c)
		var rx0: float = 1e9
		for p in rudder:
			rx0 = minf(rx0, p.x)
		ok(rx0 <= -0.49 * L, "%s rudder sits on the sternpost" % c, "%.1f" % rx0)
		ok(s["stem"] is PackedVector2Array, "%s stem is a point array" % c)
		var stem_min_y: float = 1e9
		var stem_max_y: float = -1e9
		for p in (s["stem"] as PackedVector2Array):
			stem_min_y = minf(stem_min_y, p.y)
			stem_max_y = maxf(stem_max_y, p.y)
		ok(stem_min_y < 0.0 and stem_max_y > 0.0, "%s stem runs from deck to keel" % c)

		# gunports: count, separate arrays, recessed, lids
		var gps: Array = s["gunports"]
		ok(gps.size() == int(cd["ports"]), "%s gunports match the class table" % c,
			"%d vs %d" % [gps.size(), int(cd["ports"])])
		ok(int(s["gunport_count"]) == gps.size(), "%s gunport_count matches its array" % c)
		ok(gps.size() >= 2 and gps.size() <= 9, "%s has 2..9 ports per side" % c)
		var gp_ok: bool = true
		var lids_ok: bool = true
		var recess_ok: bool = true
		for gp in gps:
			var g: Dictionary = gp
			if poly_area(g["frame"]) <= poly_area(g["interior"]):
				gp_ok = false
			if float(g["lid_area"]) <= 0.0 or (g["lid"] as PackedVector2Array).size() != 4:
				lids_ok = false
			if float(g["interior"][0].y) > float(g["center"].y) + 0.001:
				recess_ok = false
			if absf(float(g["center"].x)) > 0.34 * L:
				recess_ok = false
		ok(gp_ok, "%s gunport frames are larger than their interiors" % c)
		ok(lids_ok, "%s every gunport has an open lid" % c)
		ok(recess_ok, "%s gunports sit in the port run inside the hull" % c)
		var mid_wale_y: float = wale[7].y
		ok(float(gps[0]["center"].y) > mid_wale_y, "%s gunport line is below the wale" % c)

		# planking: 4..7 seams following the sheer with shrinking gaps to the keel
		var planks: Array = s["planking"]
		ok(planks.size() >= 4 and planks.size() <= 7, "%s has 4..7 planking seams" % c,
			str(planks.size()))
		var plank_ok: bool = true
		for seam in planks:
			var sp: PackedVector2Array = seam
			if sp.size() != 15:
				plank_ok = false
			elif not (sp[0].y < sp[7].y and sp[14].y < sp[7].y):
				plank_ok = false
		ok(plank_ok, "%s every plank seam follows the sheer" % c)
		if planks.size() >= 3:
			var gap_top: float = absf((planks[1] as PackedVector2Array)[7].y - (planks[0] as PackedVector2Array)[7].y)
			var gap_bot: float = absf((planks[2] as PackedVector2Array)[7].y - (planks[1] as PackedVector2Array)[7].y)
			ok(gap_bot <= gap_top, "%s plank gaps shrink toward the keel" % c,
				"%.2f -> %.2f" % [gap_top, gap_bot])

		# hull zones
		var up_a: float = poly_area(s["hull_upper"])
		var mid_a: float = poly_area(s["hull_mid"])
		var low_a: float = poly_area(s["hull_lower"])
		ok(up_a > 0.0 and mid_a > 0.0 and low_a > 0.0, "%s has three hull zones" % c,
			"%.0f/%.0f/%.0f" % [up_a, mid_a, low_a])
		ok(up_a > low_a, "%s upper strake is taller than the shadowed underside" % c)

		# masts
		var masts: Array = s["masts"]
		ok(masts.size() == int(cd["masts"]), "%s mast count matches the class table" % c)
		ok(int(s["mast_count"]) == masts.size(), "%s mast_count matches its array" % c)
		for mast in masts:
			var m: Dictionary = mast
			ok(float(m["height"]) >= 0.50 * L, "%s mast rises at least 0.50 L" % c,
				"%.1f px" % float(m["height"]))
			ok((m["top"] as Vector2).y < (m["base"] as Vector2).y, "%s mast head is above its heel" % c)
			ok((m["sail_indices"] as Array).size() >= 1, "%s mast carries at least one sail" % c)
		var tallest: float = 0.0
		for mast in masts:
			tallest = maxf(tallest, float(mast["height"]))
		ok(tallest >= 0.65 * L, "%s tallest mast rises at least 0.65 L" % c,
			"%.1f px" % tallest)
		var sail_idx_total: int = 0
		for mast in masts:
			sail_idx_total += (mast["sail_indices"] as Array).size()
		ok(sail_idx_total == (s["sails"] as Array).size(),
			"%s mast sail indices account for every sail" % c)

		# sails and yards
		var sails: Array = s["sails"]
		var want_sails: int = int(cd["per_mast"]) * int(cd["masts"]) + int(cd["jib"])
		ok(sails.size() == want_sails, "%s sail count matches per_mast x masts + jib" % c,
			"%d vs %d" % [sails.size(), want_sails])
		ok(int(s["sail_count"]) == sails.size(), "%s sail_count matches its array" % c)
		ok((s["yards"] as Array).size() == sails.size(), "%s every sail has its own yard" % c)
		var square_sails: int = 0
		var yard_ok: bool = true
		var sail_ok: bool = true
		var share_ok: bool = true
		for si in range(sails.size()):
			var sl: Dictionary = sails[si]
			if poly_area(sl["points"]) <= 0.0:
				sail_ok = false
			if (sl["outline"] as PackedVector2Array) != (sl["points"] as PackedVector2Array):
				sail_ok = false
			if (sl["points"] as PackedVector2Array).size() < 10:
				sail_ok = false
			if absf(float(sl["area"]) - poly_area(sl["points"])) > 0.5:
				share_ok = false
			if si < (s["yards"] as Array).size():
				if absf(float(sl["width"]) - float((s["yards"] as Array)[si]["width"])) > 0.001:
					yard_ok = false
			if String(sl["kind"]) == "square":
				square_sails += 1
		ok(sail_ok, "%s every sail is a curved polygon with an equal outline" % c)
		ok(share_ok, "%s sail areas are the polygon areas" % c)
		if String(cd["sail_kind"]) == "square":
			ok(square_sails == int(cd["per_mast"]) * int(cd["masts"]),
				"%s square sails are per_mast on every mast" % c, str(square_sails))
		if String(cd["sail_kind"]) == "square":
			ok(yard_ok, "%s every yard projects its sail's full width (not edge-on)" % c)
			var yw: float = float((s["yards"] as Array)[0]["width"])
			ok(yw >= 0.20 * L, "%s yard is at least 0.20 L wide" % c, "%.1f px" % yw)
			var horizontal: bool = true
			for yard in (s["yards"] as Array):
				var ya: Vector2 = yard["a"]
				var yb: Vector2 = yard["b"]
				if absf(ya.y - yb.y) > 0.001 or absf(absf(yb.x - ya.x) - float(yard["width"])) > 0.001:
					horizontal = false
			ok(horizontal, "%s yards are horizontal full-width spars" % c)

		# shrouds and ratlines
		var shrouds: Array = s["shrouds"]
		var ratlines: Array = s["ratlines"]
		ok(shrouds.size() == int(cd["shrouds"]) * int(cd["masts"]),
			"%s shroud count is per-mast x masts" % c, str(shrouds.size()))
		ok(ratlines.size() == int(cd["ratlines"]) * int(cd["masts"]),
			"%s ratline count is per-mast x masts" % c, str(ratlines.size()))
		for line in shrouds:
			ok((line as PackedVector2Array).size() == 2, "%s shroud is a two-point line" % c)

		# stanchions only where there is a quarterdeck
		var stanchions: Array = s["stanchions"]
		if int(cd["stanchions"]) > 0:
			ok(stanchions.size() >= 3, "%s quarterdeck rail has stanchions" % c,
				str(stanchions.size()))
		else:
			ok(stanchions.size() == 0, "%s open waist has no stanchions" % c)
		ok((s["details"]["rail"] as PackedVector2Array).size() == stanchions.size() + (1 if stanchions.size() > 0 else 0),
			"%s rail runs through the stanchions" % c)
		var shadow_y0: float = 1e9
		var shadow_y1: float = -1e9
		for p in (s["shadow"] as PackedVector2Array):
			shadow_y0 = minf(shadow_y0, p.y)
			shadow_y1 = maxf(shadow_y1, p.y)
		ok(shadow_y0 > -0.03 * L and shadow_y1 > 0.0,
			"%s shadow straddles the waterline under the hull" % c,
			"%.1f..%.1f" % [shadow_y0, shadow_y1])

		# outlines follow shape polygons
		var outlines: Array = s["outlines"]
		ok(outlines.size() == 1 + sails.size() + masts.size(), "%s outline count is hull + sails + masts" % c)
		ok((outlines[0]["points"] as PackedVector2Array) == hull, "%s hull outline follows the hull polygon" % c)
		ok(absf(float(outlines[0]["width"]) - 2.5) < 0.001, "%s hull stroke is 2.5 px" % c)
		var sail_out_ok: bool = true
		var mast_out_ok: bool = true
		for i in range(1, 1 + sails.size()):
			if float(outlines[i]["width"]) != 1.5:
				sail_out_ok = false
			if (outlines[i]["points"] as PackedVector2Array) != (sails[i - 1]["points"] as PackedVector2Array):
				sail_out_ok = false
		for i in range(1 + sails.size(), outlines.size()):
			if float(outlines[i]["width"]) != 1.0:
				mast_out_ok = false
		ok(sail_out_ok, "%s every sail outline is the sail polygon at 1.5 px" % c)
		ok(mast_out_ok, "%s every mast outline is 1.0 px" % c)

		# parts dictionary exactly follows the published order
		var parts: Dictionary = s["parts"]
		for key in order:
			ok(parts.has(String(key)), "%s parts carries '%s'" % [c, String(key)])
		ok(str(parts["order"]) == str(order), "%s parts order equals state draw order" % c)
		ok(str(s["draw_order_string"]) == EXPECTED_ORDER, "%s silhouette publishes the draw order string" % c)

		# bbox and sail share
		var bb: Rect2 = s["bbox"]
		ok(absf(bb.size.x - L) <= 0.01 * L, "%s rig bbox is the hull length" % c,
			"%.2f px" % bb.size.x)
		ok(bb.size.y > 0.9 * L and bb.size.y < 1.6 * L, "%s rig bbox height is believable" % c,
			"%.1f px" % bb.size.y)
		ok(absf(float(s["sail_share"]) - float(s["sail_area"]) / (bb.size.x * bb.size.y)) < 0.0005,
			"%s sail_share is sail area over hull+rig bbox" % c)
		ok(poly_area(s["shadow"]) > 0.0, "%s shadow polygon has area" % c)

	# ------------------------------------------------------------ sail share --
	var skiff_share: float = float(shares["skiff"])
	var frigate_share: float = float(shares["frigate"])
	ok(frigate_share >= 0.22, "a 200 px frigate's sails fill at least 22 % of her bbox",
		"%.1f %%" % (frigate_share * 100.0))
	ok(skiff_share >= 0.10 and skiff_share <= 0.18, "a 200 px skiff's sails fill 10..18 % of her bbox",
		"%.1f %%" % (skiff_share * 100.0))
	ok(float(classes["frigate"]["sail_share"]) >= 0.22,
		"state() publishes the frigate share", "%.1f %%" % (float(classes["frigate"]["sail_share"]) * 100.0))
	ok(float(classes["skiff"]["sail_share"]) <= 0.18,
		"state() publishes the skiff share", "%.1f %%" % (float(classes["skiff"]["sail_share"]) * 100.0))
	ok(float(shares["frigate"]) > float(shares["skiff"]), "the frigate's rig is bigger than the skiff's at equal hull length")
	ok(float(BS.silhouette("frigate", L, true, 7)["sail_area"]) > float(BS.silhouette("skiff", L, true, 7)["sail_area"]),
		"the frigate has more drawn sail area than the skiff")

	# -------------------------------------------------------------- determinism --
	var det_a: Dictionary = BS.silhouette("frigate", L, true, 1234)
	var det_b: Dictionary = BS.silhouette("frigate", L, true, 1234)
	ok(str(det_a) == str(det_b), "same class, length, facing and seed give byte-identical geometry")
	var det_c: Dictionary = BS.silhouette("frigate", L, true, 1235)
	ok(str((det_a["sails"] as Array)[0]["points"]) != str((det_c["sails"] as Array)[0]["points"]),
		"the seed varies the cloth without changing the counts")
	ok((det_a["sails"] as Array).size() == (det_c["sails"] as Array).size(), "the seed never changes the sail count")
	ok(str(BS.state()) == str(BS.state()), "state() is deterministic")
	var interleaved: Dictionary = BS.silhouette("skiff", 140.0, true, 9)
	var interleaved2: Dictionary = BS.silhouette("skiff", 140.0, true, 9)
	ok(str(interleaved) == str(interleaved2), "builds do not share hidden RNG state")

	# ------------------------------------------------------------- clamping ----
	var nan_s: Dictionary = BS.silhouette("skiff", NAN, true, 1)
	ok(bool(nan_s["ok"]) and not bool(nan_s["requested_valid"]), "NaN length still builds a ship")
	ok(absf(float(nan_s["length_px"]) - 200.0) < 0.001, "NaN length falls back to 200 px")
	ok(all_finite(nan_s), "NaN input leaves no NaN in the geometry")
	var inf_s: Dictionary = BS.silhouette("galleon", INF, true, 1)
	ok(absf(float(inf_s["length_px"]) - 1600.0) < 0.001, "infinite length clamps to the maximum")
	var tiny: Dictionary = BS.silhouette("brig", 3.0, true, 1)
	ok(absf(float(tiny["length_px"]) - 24.0) < 0.001, "a tiny length clamps to the minimum")
	ok(bool(tiny["clamped"]), "a clamped length reports clamped=true")
	var huge: Dictionary = BS.silhouette("flagship", 1.0e9, true, 1)
	ok(absf(float(huge["length_px"]) - 1600.0) < 0.001, "a huge length clamps to the maximum")
	var neg: Dictionary = BS.silhouette("sloop", -50.0, true, 1)
	ok(absf(float(neg["length_px"]) - 200.0) < 0.001, "a negative length falls back to 200 px")
	var unknown: Dictionary = BS.silhouette("mystery_rig", 180.0, true, 1)
	ok(String(unknown["class_id"]) == "skiff", "an unknown class falls back to the skiff")

	# --------------------------------------------------------------- mirroring --
	var fwd: Dictionary = BS.silhouette("frigate", L, true, 4)
	var back: Dictionary = BS.silhouette("frigate", L, false, 4)
	ok(not bool(back["bow_right"]), "bow_right=false is published")
	var mirror_ok: bool = true
	var hf: PackedVector2Array = fwd["hull_outline"]
	var hb: PackedVector2Array = back["hull_outline"]
	for i in range(hf.size()):
		if absf(hb[i].x + hf[i].x) > 0.0001 or absf(hb[i].y - hf[i].y) > 0.0001:
			mirror_ok = false
	ok(mirror_ok, "mirroring negates every hull x and keeps y")
	ok(absf(float(back["bbox"].position.x) + float(fwd["bbox"].end.x)) < 0.01 and
		absf(float(back["bbox"].size.x) - float(fwd["bbox"].size.x)) < 0.01,
		"the mirrored bbox is the fwd bbox reflected")
	ok(str((back["sails"] as Array)[0]["points"]) != str((fwd["sails"] as Array)[0]["points"]),
		"the mirrored sails really are mirrored")
	ok(float(back["sail_share"]) == float(fwd["sail_share"]), "mirroring preserves the sail share")

	# ------------------------------------------------------------- state consistency --
	for cid in TEST_CLASSES:
		var cm: Dictionary = classes[cid]
		var fresh: Dictionary = BS.silhouette(String(cid), L, true, 7)
		ok(int(cm["hull_points"]) == (fresh["hull_outline"] as PackedVector2Array).size(),
			"%s state hull point count matches a fresh build" % cid)
		ok(int(cm["deck_points"]) == (fresh["deck"] as PackedVector2Array).size(),
			"%s state deck point count matches" % cid)
		ok(int(cm["gunports"]) == (fresh["gunports"] as Array).size(),
			"%s state gunport count matches" % cid)
		ok(int(cm["sails"]) == (fresh["sails"] as Array).size(),
			"%s state sail count matches" % cid)
		var fresh_sail_pts: int = 0
		for sail in (fresh["sails"] as Array):
			fresh_sail_pts += (sail["points"] as PackedVector2Array).size()
		ok(int(cm["sail_points"]) == fresh_sail_pts and fresh_sail_pts >= 10 * int(cm["sails"]),
			"%s state sail point count matches" % cid)
		ok(int(cm["shrouds"]) == (fresh["shrouds"] as Array).size(),
			"%s state shroud count matches" % cid)
		ok(int(cm["ratlines"]) == (fresh["ratlines"] as Array).size(),
			"%s state ratline count matches" % cid)
		ok(absf(float(cm["sail_share"]) - float(fresh["sail_share"])) < 0.0005,
			"%s state sail share matches" % cid)

	ok(str(BS.palette()) == str(BS.state()["palette"]), "state publishes the same palette object values")
	ok(BS.class_ids() == TEST_CLASSES, "class_ids() stays in table order after all builds")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
