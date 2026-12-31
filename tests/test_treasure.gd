extends SceneTree
## Treasure charts, hints, digging and the legendary seeds.
## Run: godot --headless --path . --script tests/test_treasure.gd

const Treasure = preload("res://scripts/quest/treasure.gd")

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

func is_num(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT

func is_ascii_text(v) -> bool:
	if typeof(v) != TYPE_STRING:
		return false
	var s: String = v
	if s.strip_edges() == "":
		return false
	for i in s.length():
		var c: int = s.unicode_at(i)
		if c < 32 or c > 126:
			return false
	return true

func rng_with(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r

func uses_global_rng(src: String) -> bool:
	var re := RegEx.new()
	re.compile("(^|[^.\\w])(randf|randi|randf_range|randi_range|rand_from_seed|randomize)\\s*\\(")
	return re.search(src) != null

func same_map(a: Dictionary, b: Dictionary) -> bool:
	for key in ["pos", "value", "made_day", "name", "bearing", "distance_m", "found", "dug"]:
		if not a.has(key) or not b.has(key):
			return false
		if typeof(a[key]) != typeof(b[key]):
			return false
		if a[key] != b[key]:
			return false
	return true

func same_plain(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for key in a.keys():
		if not b.has(key):
			return false
		if typeof(a[key]) != typeof(b[key]):
			return false
		if a[key] != b[key]:
			return false
	return true

func _run() -> void:
	var T = Treasure.new()
	var rng := rng_with(12345)

	# --- make_map contract ---------------------------------------------------
	var m: Dictionary = T.make_map(Vector2(120.0, -48.0), 500, 3.5, rng)
	for key in ["pos", "value", "made_day", "name", "bearing", "distance_m", "found", "dug"]:
		ok(m.has(key), "make_map has key " + key)
	ok(m["pos"] == Vector2(120.0, -48.0), "make_map keeps pos")
	ok(m["value"] == 500 and typeof(m["value"]) == TYPE_INT, "make_map keeps int value")
	ok(is_num(m["made_day"]) and absf(float(m["made_day"]) - 3.5) < 0.0001, "make_map keeps made_day")
	ok(m["found"] == false and m["dug"] == false, "make_map starts found=false dug=false")
	ok(typeof(m["name"]) == TYPE_STRING and m["name"].begins_with("Chart of the ") or (typeof(m["name"]) == TYPE_STRING and (m["name"].begins_with("Map of the ") or m["name"].begins_with("The "))), "make_map name pattern", str(m["name"]))
	ok(is_ascii_text(m["name"]), "make_map name is ASCII", str(m["name"]))
	ok(m["name"].length() >= 10 and m["name"].length() <= 48, "make_map name length sane", str(m["name"].length()))
	ok(typeof(m["bearing"]) == TYPE_INT, "bearing is int")
	ok(int(m["bearing"]) >= 0 and int(m["bearing"]) <= 359, "bearing in 0..359", str(m["bearing"]))
	ok(is_num(m["distance_m"]), "distance_m numeric")
	ok(float(m["distance_m"]) >= 40.0 and float(m["distance_m"]) <= 900.0, "distance_m in 40..900", str(m["distance_m"]))

	# --- determinism ---------------------------------------------------------
	var a1: Dictionary = T.make_map(Vector2(-300.0, 44.0), 777, 2.0, rng_with(99))
	var a2: Dictionary = T.make_map(Vector2(-300.0, 44.0), 777, 2.0, rng_with(99))
	ok(same_map(a1, a2), "same seed -> identical map")
	var b1: Dictionary = T.make_map(Vector2(-300.0, 44.0), 777, 2.0, rng_with(100))
	ok(a1["name"] != b1["name"] or a1["bearing"] != b1["bearing"] or a1["distance_m"] != b1["distance_m"], "different seed -> different chart")
	var seq_a := rng_with(4242)
	var seq_b := rng_with(4242)
	var seq_diff := false
	for i in 8:
		var ma: Dictionary = T.make_map(Vector2.ZERO, 100 + i, float(i), seq_a)
		var mb: Dictionary = T.make_map(Vector2.ZERO, 100 + i, float(i), seq_b)
		if not same_map(ma, mb):
			seq_diff = true
	ok(not seq_diff, "same rng stream -> same 8 charts")
	# legend determinism
	ok(T.legend_seed(0)["pos"] == T.legend_seed(0)["pos"], "legend_seed deterministic")

	# --- ranges over many maps ----------------------------------------------
	var sweep := rng_with(2024)
	var bearing_ok := true
	var dist_ok := true
	var name_ok := true
	var hint_ok := true
	var b_min := 999
	var b_max := -1
	var d_min := 1e9
	var d_max := -1.0
	for i in 300:
		var mp: Dictionary = T.make_map(Vector2(i, -i), i * 10, float(i), sweep)
		var b: int = int(mp["bearing"])
		var d: float = float(mp["distance_m"])
		if b < 0 or b > 359:
			bearing_ok = false
		if d < 40.0 or d > 900.0:
			dist_ok = false
		if not is_ascii_text(mp["name"]):
			name_ok = false
		if not is_ascii_text(T.hint(mp)):
			hint_ok = false
		b_min = mini(b_min, b)
		b_max = maxi(b_max, b)
		d_min = minf(d_min, d)
		d_max = maxf(d_max, d)
	ok(bearing_ok, "300 maps: bearings in range", "min=%d max=%d" % [b_min, b_max])
	ok(b_min < 12 and b_max > 340, "300 maps: bearings cover the compass", "min=%d max=%d" % [b_min, b_max])
	ok(dist_ok, "300 maps: distances in range", "min=%.1f max=%.1f" % [d_min, d_max])
	ok(d_min < 120.0 and d_max > 800.0, "300 maps: distances spread", "min=%.1f max=%.1f" % [d_min, d_max])
	ok(name_ok, "300 maps: names ASCII")
	ok(hint_ok, "300 maps: hints ASCII")
	print("MEASURE treasure bearing min=%d max=%d  distance min=%.1f max=%.1f" % [b_min, b_max, d_min, d_max])

	# --- make_map boundary inputs -------------------------------------------
	var neg: Dictionary = T.make_map(Vector2.ZERO, -250, 1.0, rng_with(7))
	ok(int(neg["value"]) == 0, "negative value clamped to 0", str(neg["value"]))
	var nan_pos := Vector2(NAN, NAN)
	var nan_m: Dictionary = T.make_map(nan_pos, 100, NAN, rng_with(7))
	ok(nan_m["pos"] == Vector2.ZERO, "NaN pos sanitised to ZERO")
	ok(is_finite(float(nan_m["made_day"])), "NaN day sanitised")
	ok(T.make_map(Vector2.ZERO, 100, 1.0, null).has("pos"), "null rng still builds a chart")
	var inf_m: Dictionary = T.make_map(Vector2(INF, -INF), 100, 1.0, rng_with(8))
	ok(inf_m["pos"] == Vector2.ZERO, "INF pos sanitised to ZERO")

	# --- hint ---------------------------------------------------------------
	var hm := {
		"pos": Vector2.ZERO, "value": 200, "made_day": 1.0, "name": "Chart of the Black Tooth",
		"bearing": 225, "distance_m": 340.0, "found": false, "dug": false
	}
	var h: String = T.hint(hm)
	ok(typeof(h) == TYPE_STRING and h != "", "hint returns text")
	ok(h.begins_with("South-west"), "hint 225 deg is South-west", h)
	ok(h.find("340") >= 0, "hint carries the distance", h)
	ok(h.find("fathoms") >= 0, "hint says fathoms", h)
	ok(h.ends_with("."), "hint ends with a full stop", h)
	ok(is_ascii_text(h), "hint is ASCII", h)
	ok(h == T.hint(hm), "hint stable for the same map")
	# compass sweep: 0=N, 45=NE, 90=E, 135=SE, 180=S, 225=SW, 270=W, 315=NW, plus 359 wraps to N
	var compass_cases := [
		[0, "North"], [45, "North-east"], [90, "East"], [135, "South-east"],
		[180, "South"], [225, "South-west"], [270, "West"], [315, "North-west"], [359, "North"]
	]
	for case in compass_cases:
		var mm: Dictionary = hm.duplicate(true)
		mm["bearing"] = int(case[0])
		var hh: String = T.hint(mm)
		ok(hh.begins_with(str(case[1]) + ","), "hint bearing %d -> %s" % [int(case[0]), str(case[1])], hh)
	var wrapped: Dictionary = hm.duplicate(true)
	wrapped["bearing"] = -45
	ok(T.hint(wrapped).begins_with("North-west"), "hint negative bearing wraps", T.hint(wrapped))
	var huge: Dictionary = hm.duplicate(true)
	huge["bearing"] = 720 + 90
	ok(T.hint(huge).begins_with("East"), "hint bearing over 360 wraps", T.hint(huge))
	var empty_hint: String = T.hint({})
	ok(empty_hint.begins_with("North"), "hint on empty map defaults to north", empty_hint)
	ok(empty_hint.find("0 fathoms") >= 0, "hint on empty map says 0 fathoms", empty_hint)
	var bad_hint: String = T.hint({"bearing": NAN, "distance_m": NAN})
	ok(is_ascii_text(bad_hint), "hint survives NaN fields", bad_hint)

	# --- bury ---------------------------------------------------------------
	var crew := [{"id": "c_0001", "name": "Maren Voss", "health": 1.0}]
	var hoard: Dictionary = T.bury(Vector2(410.0, -220.0), 1200, 9.0, crew, rng_with(31))
	ok(hoard["name"] == "Your hoard", "bury names the hoard 'Your hoard'")
	ok(hoard["pos"] == Vector2(410.0, -220.0), "bury keeps pos")
	ok(int(hoard["gold"]) == 1200, "bury keeps gold", str(hoard["gold"]))
	ok(int(hoard["value"]) == 1200, "bury mirrors value")
	ok(bool(hoard["found"]) == false and bool(hoard["dug"]) == false, "bury starts found=false dug=false")
	ok(absf(float(hoard["made_day"]) - 9.0) < 0.0001, "bury keeps day")
	ok(hoard.has("pos") and hoard.has("gold") and hoard.has("made_day") and hoard.has("name") and hoard.has("found") and hoard.has("dug"), "bury has contract keys")
	var h1: Dictionary = T.bury(Vector2(1.0, 2.0), 50, 1.0, crew, rng_with(5))
	var h2: Dictionary = T.bury(Vector2(1.0, 2.0), 50, 1.0, crew, rng_with(5))
	ok(same_plain(h1, h2), "bury deterministic for the same seed")
	var empty_hoard: Dictionary = T.bury(Vector2.ZERO, -900, 1.0, [], rng_with(5))
	ok(int(empty_hoard["gold"]) == 0, "bury clamps negative gold to 0", str(empty_hoard["gold"]))
	ok(int(empty_hoard["gold"]) >= 0, "bury gold never negative")
	var nan_hoard: Dictionary = T.bury(nan_pos, 10, NAN, crew, rng_with(5))
	ok(nan_hoard["pos"] == Vector2.ZERO, "bury sanitises NaN pos")
	ok(is_finite(float(nan_hoard["made_day"])), "bury sanitises NaN day")
	ok(T.bury(Vector2.ZERO, 10, 1.0, crew, null).has("pos"), "bury survives null rng")

	# --- dig_at: scaling ----------------------------------------------------
	var base_map := {
		"pos": Vector2(100.0, 100.0), "value": 1000, "made_day": 1.0, "name": "Chart of the Test",
		"bearing": 10, "distance_m": 200.0, "found": false, "dug": false
	}
	var d_half: Dictionary = T.dig_at(base_map.duplicate(true), Vector2(100.0, 100.0), 0.5)
	ok(bool(d_half["ok"]) == true, "dig at the mark succeeds")
	ok(int(d_half["gold"]) == 600, "tool 0.5 -> 60 %", str(d_half["gold"]))
	ok(bool(d_half["dug"]) == true, "dig reports dug=true")
	ok(is_ascii_text(d_half["reason"]), "dig success reason is ASCII", str(d_half["reason"]))
	ok(d_half.has("ok") and d_half.has("gold") and d_half.has("reason") and d_half.has("dug"), "dig has contract keys")
	var d_one: Dictionary = T.dig_at(base_map.duplicate(true), Vector2(100.0, 100.0), 1.0)
	ok(int(d_one["gold"]) == 1000, "tool 1.0 -> 100 %", str(d_one["gold"]))
	var d_15: Dictionary = T.dig_at(base_map.duplicate(true), Vector2(100.0, 100.0), 1.5)
	ok(int(d_15["gold"]) == 1400, "tool 1.5 -> 140 %", str(d_15["gold"]))
	var d_low: Dictionary = T.dig_at(base_map.duplicate(true), Vector2(100.0, 100.0), 0.0)
	ok(int(d_low["gold"]) == 400, "tool 0.0 clamps to 40 %", str(d_low["gold"]))
	var d_neg: Dictionary = T.dig_at(base_map.duplicate(true), Vector2(100.0, 100.0), -3.0)
	ok(int(d_neg["gold"]) == 400, "negative tool clamps to 40 %", str(d_neg["gold"]))
	var d_high: Dictionary = T.dig_at(base_map.duplicate(true), Vector2(100.0, 100.0), 9.0)
	ok(int(d_high["gold"]) == 1600, "tool 9.0 clamps to 160 %", str(d_high["gold"]))
	var d_nan: Dictionary = T.dig_at(base_map.duplicate(true), Vector2(100.0, 100.0), NAN)
	ok(int(d_nan["gold"]) == 1000, "NaN tool falls back to 100 %", str(d_nan["gold"]))
	ok(int(d_high["gold"]) < 1000 * 3, "gold scaling bounded")
	# rounding: value 333 at 1.5 -> 466
	var odd_map: Dictionary = base_map.duplicate(true)
	odd_map["value"] = 333
	var d_odd: Dictionary = T.dig_at(odd_map, Vector2(100.0, 100.0), 1.5)
	ok(int(d_odd["gold"]) == int(round(333.0 * 1.4)), "fractional gold rounds", str(d_odd["gold"]))
	# zero value and negative value never give negative gold
	var zero_map: Dictionary = base_map.duplicate(true)
	zero_map["value"] = 0
	ok(int(T.dig_at(zero_map, Vector2(100.0, 100.0), 1.0)["gold"]) == 0, "zero value digs up 0 gold")
	var neg_map: Dictionary = base_map.duplicate(true)
	neg_map["value"] = -5000
	ok(int(T.dig_at(neg_map, Vector2(100.0, 100.0), 1.5)["gold"]) == 0, "negative value never pays out")

	# --- dig_at: distance window -------------------------------------------
	var near_map: Dictionary = base_map.duplicate(true)
	var d_in: Dictionary = T.dig_at(near_map, Vector2(100.0, 100.0) + Vector2(24.9, 0.0), 1.0)
	ok(bool(d_in["ok"]) == true, "24.9 m away digs")
	ok(bool(near_map["dug"]) == true and bool(near_map["found"]) == true, "dig marks the map dug and found")
	var edge_map: Dictionary = base_map.duplicate(true)
	var d_edge: Dictionary = T.dig_at(edge_map, Vector2(100.0, 100.0) + Vector2(25.0, 0.0), 1.0)
	ok(bool(d_edge["ok"]) == true, "exactly 25 m away digs (boundary inclusive)")
	var out_map: Dictionary = base_map.duplicate(true)
	var d_out: Dictionary = T.dig_at(out_map, Vector2(100.0, 100.0) + Vector2(25.01, 0.0), 1.0)
	ok(bool(d_out["ok"]) == false, "25.01 m away fails")
	ok(int(d_out["gold"]) == 0, "wrong spot pays 0 gold")
	ok(is_ascii_text(d_out["reason"]), "wrong spot reason is ASCII", str(d_out["reason"]))
	ok(bool(d_out["dug"]) == false, "wrong spot reports dug=false")
	ok(bool(out_map["dug"]) == false and bool(out_map["found"]) == false, "wrong spot sets nothing on the map")
	var far_map: Dictionary = base_map.duplicate(true)
	var d_far: Dictionary = T.dig_at(far_map, Vector2(900.0, 900.0), 1.0)
	ok(bool(d_far["ok"]) == false and bool(far_map["dug"]) == false, "400 m off is a miss and leaves the map clean")

	# --- dig_at: no double dig ---------------------------------------------
	var twice: Dictionary = base_map.duplicate(true)
	var first: Dictionary = T.dig_at(twice, Vector2(100.0, 100.0), 1.0)
	var second: Dictionary = T.dig_at(twice, Vector2(100.0, 100.0), 1.0)
	ok(bool(first["ok"]) == true, "first dig succeeds")
	ok(bool(second["ok"]) == false, "second dig on same map fails")
	ok(int(second["gold"]) == 0, "second dig pays nothing")
	ok(bool(second["dug"]) == true, "second dig still reports dug=true")
	ok(is_ascii_text(second["reason"]) and second["reason"] != first["reason"], "second dig has its own reason", str(second["reason"]))
	# a map flagged dug already refuses even at the exact spot
	var predug: Dictionary = base_map.duplicate(true)
	predug["dug"] = true
	ok(bool(T.dig_at(predug, Vector2(100.0, 100.0), 1.5)["ok"]) == false, "pre-dug map refuses a dig")

	# --- dig_at: bad inputs -------------------------------------------------
	var nan_dig: Dictionary = T.dig_at(base_map.duplicate(true), nan_pos, 1.0)
	ok(bool(nan_dig["ok"]) == false, "NaN dig position fails")
	ok(is_ascii_text(nan_dig["reason"]), "NaN dig has a reason")
	var nomap: Dictionary = {}
	ok(bool(T.dig_at(nomap, Vector2.ZERO, 1.0)["ok"]) == false, "map without pos fails cleanly")
	ok(bool(T.dig_at(nomap, Vector2.ZERO, 1.0)["dug"]) == false, "map without pos reports dug=false")
	var no_value: Dictionary = {"pos": Vector2(5.0, 5.0), "dug": false}
	var d_noval: Dictionary = T.dig_at(no_value, Vector2(5.0, 5.0), 1.0)
	ok(bool(d_noval["ok"]) == true and int(d_noval["gold"]) == 0, "map without value pays 0")
	var hoard_map: Dictionary = T.bury(Vector2(-12.0, 33.0), 900, 4.0, crew, rng_with(77))
	var d_hoard: Dictionary = T.dig_at(hoard_map, Vector2(-12.0, 10.0), 1.0)
	ok(bool(d_hoard["ok"]) == true and int(d_hoard["gold"]) == 900, "own hoard digs up for full value", str(d_hoard["gold"]))
	ok(bool(T.dig_at(hoard_map, Vector2(-12.0, 33.0), 1.0)["ok"]) == false, "hoard cannot be dug twice")

	# --- legend_seed --------------------------------------------------------
	ok(T.legend_count() == 3, "three legendary treasures", str(T.legend_count()))
	var l0: Dictionary = T.legend_seed(0)
	var l1: Dictionary = T.legend_seed(1)
	var l2: Dictionary = T.legend_seed(2)
	ok(l0["id"] == "crown_of_tides", "legend 0 is crown_of_tides", str(l0["id"]))
	ok(l1["id"] == "kraken_eye", "legend 1 is kraken_eye", str(l1["id"]))
	ok(l2["id"] == "adria_wrath", "legend 2 is adria_wrath", str(l2["id"]))
	ok(int(l0["value"]) == 4000, "crown value 4000", str(l0["value"]))
	ok(int(l1["value"]) == 6500, "kraken value 6500", str(l1["value"]))
	ok(int(l2["value"]) == 9000, "adria value 9000", str(l2["value"]))
	ok(int(l0["gold"]) == int(l0["value"]), "legend gold mirrors value")
	ok(int(l0["renown"]) > 0 and int(l0["renown"]) < int(l1["renown"]) and int(l1["renown"]) < int(l2["renown"]), "legend renown gates increase", "%d/%d/%d" % [int(l0["renown"]), int(l1["renown"]), int(l2["renown"])])
	ok(bool(l0["legendary"]) and bool(l1["legendary"]) and bool(l2["legendary"]), "legends flagged legendary")
	ok(l0["item"] == l0["id"] and l1["item"] == l1["id"] and l2["item"] == l2["id"], "legend item id matches legend id")
	for li in [l0, l1, l2]:
		ok(is_ascii_text(li["name"]) and is_ascii_text(li["desc"]), "legend %s text is ASCII" % str(li["id"]))
		var p: Vector2 = li["pos"]
		ok(p.x >= -2200.0 and p.x <= 2200.0 and p.y >= -2200.0 and p.y <= 2200.0, "legend %s offset in range" % str(li["id"]))
	ok(l0["pos"] != l1["pos"] and l1["pos"] != l2["pos"] and l0["pos"] != l2["pos"], "legend offsets differ")
	ok(l0["pos"] != Vector2.ZERO, "legend offset is not the origin")
	ok(same_plain(T.legend_seed(3), l0), "index wraps at 3")
	ok(same_plain(T.legend_seed(-1), l2), "negative index wraps to the last legend")
	ok(T.legend_seed(100)["id"] == l1["id"], "large index wraps")
	ok(same_plain(T.legend_seed(0), l0), "legend_seed is repeatable")

	# --- purity guard: no global rng, no prints ----------------------------
	var src: String = FileAccess.get_file_as_string("res://scripts/quest/treasure.gd")
	ok(not uses_global_rng(src), "treasure.gd never calls global randomness")
	ok(src.find("print(") < 0, "treasure.gd has no prints")
	ok(src.find("\nclass_name") < 0 and not src.begins_with("class_name"), "treasure.gd declares no class_name")
	ok(src.find("extends RefCounted") >= 0, "treasure.gd extends RefCounted")
	ok(src.find("DB.") < 0 and src.find("Game.") < 0 and src.find("Bus.") < 0, "treasure.gd touches no autoload")
	# every hint from a fresh sweep must be ASCII (second sweep, different seed)
	var sweep2 := rng_with(8080)
	var all_ascii := true
	for i in 60:
		var mp2: Dictionary = T.make_map(Vector2(i * 3.0, i * -7.0), i, float(i), sweep2)
		if not is_ascii_text(T.hint(mp2)):
			all_ascii = false
	ok(all_ascii, "60 more hints are ASCII")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
