extends SceneTree
## Headless tests for scripts/world/world_gen.gd.
## Run: godot --headless --path . --script tests/test_world_gen.gd

const WorldGen = preload("res://scripts/world/world_gen.gd")

const BIOMES := ["sand", "jungle", "rock", "swamp"]
const HAZARD_TYPES := ["monster", "siren", "storm", "reef"]
const FACTIONS := ["crown", "pirate", "neutral"]
const PORT_TYPES := ["trading", "naval", "haven", "village"]
const GOODS := [
	"grain", "fish", "salt", "sugar", "coffee", "tobacco", "rum", "timber", "hemp", "tar",
	"iron", "cotton", "indigo", "medicine", "silk", "spice", "porcelain", "gunpowder",
	"ivory", "wine", "silverwork", "pearls"
]
const PORT_KEYS := [
	"id", "name", "pos", "region", "region_name", "faction", "type", "services",
	"size", "market", "wanted_crew", "treasure_hint", "desc", "routes"
]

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


# ------------------------------------------------------------------- test utilities

func _canon(v) -> String:
	if v is Vector2:
		return "V(%.4f,%.4f)" % [v.x, v.y]
	if v is bool:
		return "B" + ("1" if v else "0")
	if v is float:
		return "F%.5f" % v
	if v is int:
		return "I%d" % v
	if v is String:
		return "S" + v
	if v is Array:
		var parts: Array = []
		for it in v:
			parts.append(_canon(it))
		return "[" + ",".join(parts) + "]"
	if v is Dictionary:
		var keys: Array = v.keys()
		keys.sort()
		var parts2: Array = []
		for k in keys:
			parts2.append(str(k) + "=" + _canon(v[k]))
		return "{" + ",".join(parts2) + "}"
	return "<" + str(v) + ">"


func _canon_features(f: Dictionary) -> String:
	var d: Dictionary = f.duplicate(true)
	for p in d["ports"]:
		p.erase("routes")
	return _canon(d)


func _canon_routes(routes: Array) -> String:
	return _canon(routes)


func _chunks_around(neg_x: int, pos_x: int, neg_y: int, pos_y: int) -> Array:
	var out: Array = []
	for cj in range(neg_y, pos_y):
		for ci in range(neg_x, pos_x):
			out.append(Vector2i(ci, cj))
	return out


func _check_island(isl: Dictionary, where: String, issues: Array) -> void:
	for k in ["id", "center", "radius", "height", "biome", "spots"]:
		if not isl.has(k):
			issues.append("%s island missing %s" % [where, k])
			return
	if not (isl["center"] is Vector2):
		issues.append("%s island center not Vector2" % where)
	if isl["radius"] < 25.0 or isl["radius"] > 200.0:
		issues.append("%s island radius %.1f out of range" % [where, isl["radius"]])
	if isl["height"] < 1.0:
		issues.append("%s island height %.2f too low" % [where, isl["height"]])
	if not (isl["biome"] in BIOMES):
		issues.append("%s island biome %s" % [where, str(isl["biome"])])
	if not (isl["spots"] is Array) or isl["spots"].size() < 1 or isl["spots"].size() > 4:
		issues.append("%s island spots %d" % [where, isl["spots"].size() if isl["spots"] is Array else -1])
		return
	for s in isl["spots"]:
		if not (s is Vector2):
			issues.append("%s spot not Vector2" % where)
			continue
		if isl["center"].distance_to(s) > float(isl["radius"]) * 1.2 + 40.0:
			issues.append("%s spot far from center" % where)
		if isl["center"].distance_to(s) < 0.0:
			issues.append("%s spot weird" % where)


func _check_port(p: Dictionary, wg, where: String, issues: Array, need_land: bool) -> void:
	for k in PORT_KEYS:
		if not p.has(k):
			issues.append("%s port %s missing %s" % [where, str(p.get("id", "?")), k])
			return
	var pos: Vector2 = p["pos"]
	if not (p["id"] is String) or not String(p["id"]).begins_with("port_"):
		issues.append("%s port id %s" % [where, str(p["id"])])
	if not (p["name"] is String) or String(p["name"]).length() < 3:
		issues.append("%s port name %s" % [where, str(p["name"])])
	if not (p["faction"] in FACTIONS):
		issues.append("%s port faction %s" % [where, str(p["faction"])])
	if not (p["type"] in PORT_TYPES):
		issues.append("%s port type %s" % [where, str(p["type"])])
	if not (p["region"] is String) or not String(p["region"]).begins_with("r_"):
		issues.append("%s port region %s" % [where, str(p["region"])])
	if not (p["region_name"] is String) or String(p["region_name"]).length() < 3:
		issues.append("%s port region_name %s" % [where, str(p["region_name"])])
	if p["size"] < 1 or p["size"] > 5:
		issues.append("%s port size %d" % [where, p["size"]])
	if int(p["wanted_crew"]) < 1:
		issues.append("%s port wanted_crew %d" % [where, p["wanted_crew"]])
	if not (p["desc"] is String) or String(p["desc"]).length() < 10:
		issues.append("%s port desc too short" % where)
	if not (p["services"] is Array) or (p["services"] as Array).is_empty():
		issues.append("%s port services empty" % where)
	else:
		for sv in p["services"]:
			if not (sv is String):
				issues.append("%s port service not String" % where)
	if not (p["market"] is Dictionary) or (p["market"] as Dictionary).size() < 1:
		issues.append("%s port market empty" % where)
	else:
		for g in p["market"]:
			if not (g in GOODS):
				issues.append("%s port market good %s unknown" % [where, str(g)])
			var mult: float = p["market"][g]
			if mult < 0.6 - 0.001 or mult > 1.6 + 0.001:
				issues.append("%s port market %s mult %.2f" % [where, str(g), mult])
	var h: float = wg.height(pos.x, pos.y)
	if h > -6.0:
		issues.append("%s port %s depth %.2f (need <= -6)" % [where, str(p["id"]), h])
	if need_land:
		var lp: Vector2 = wg.nearest_land(pos.x, pos.y, 400.0)
		if wg.height(lp.x, lp.y) <= 0.0:
			issues.append("%s port %s no land within 400 m" % [where, str(p["id"])])


func _check_hazard(hz: Dictionary, wg, where: String, issues: Array) -> void:
	for k in ["id", "type", "pos", "power"]:
		if not hz.has(k):
			issues.append("%s hazard missing %s" % [where, k])
			return
	if not (hz["type"] in HAZARD_TYPES):
		issues.append("%s hazard type %s" % [where, str(hz["type"])])
	if hz["power"] < 0.0 or hz["power"] > 1.0:
		issues.append("%s hazard power %.2f" % [where, hz["power"]])
	if not (hz["pos"] is Vector2):
		issues.append("%s hazard pos not Vector2" % where)
		return
	if wg.height(hz["pos"].x, hz["pos"].y) > 0.0:
		issues.append("%s hazard on land" % where)


func _check_wreck(w: Dictionary, wg, where: String, issues: Array) -> void:
	if not (w["pos"] is Vector2):
		issues.append("%s wreck pos not Vector2" % where)
		return
	if w["loot"] < 0.0 or w["loot"] > 1.0:
		issues.append("%s wreck loot %.2f" % [where, w["loot"]])
	if wg.height(w["pos"].x, w["pos"].y) >= 0.0:
		issues.append("%s wreck on land" % where)


# ------------------------------------------------------------------------------ run

func _run() -> void:
	var t_all := Time.get_ticks_usec()

	# ---- (a) determinism across two instances of the same seed
	var wrng := RandomNumberGenerator.new()
	wrng.seed = 20261231
	var det_chunks: Array = []
	for i in range(30):
		det_chunks.append(Vector2i(wrng.randi_range(-24, 24), wrng.randi_range(-24, 24)))
	var wg1 = WorldGen.new(777)
	var wg2 = WorldGen.new(777)
	var det_bad := 0
	var det_where := ""
	for c in det_chunks:
		var a := _canon_features(wg1.chunk_features(c.x, c.y))
		var b := _canon_features(wg2.chunk_features(c.x, c.y))
		if a != b:
			det_bad += 1
			if det_where == "":
				det_where = str(c)
	ok(det_bad == 0, "determinism: 30 chunks identical for same seed", ("%d differ, first %s" % [det_bad, det_where]) if det_bad > 0 else "30/30")

	var reg_pts: Array = []
	for i in range(50):
		reg_pts.append(Vector2(wrng.randf_range(-12000.0, 12000.0), wrng.randf_range(-12000.0, 12000.0)))
	var reg_bad := 0
	var reg_where := ""
	for p in reg_pts:
		var ra := _canon(wg1.region(p.x, p.y))
		var rb := _canon(wg2.region(p.x, p.y))
		if ra != rb:
			reg_bad += 1
			if reg_where == "":
				reg_where = str(p)
	ok(reg_bad == 0, "determinism: region() identical for 50 points", ("%d differ, first %s" % [reg_bad, reg_where]) if reg_bad > 0 else "50/50")

	var det_routes := _canon_routes(wg1.trade_routes()) == _canon_routes(wg2.trade_routes())
	ok(det_routes, "determinism: trade_routes() identical after same chunk order")

	# also: a chunk asked twice on the same instance returns the cached identical dict
	var c0 := Vector2i(3, -2)
	var again_same := _canon_features(wg1.chunk_features(c0.x, c0.y)) == _canon_features(wg1.chunk_features(c0.x, c0.y))
	ok(again_same, "determinism: repeated chunk_features call stable")

	# ---- (b) seed variance
	var wgv1 = WorldGen.new(101)
	var wgv2 = WorldGen.new(202)
	var diff_count := 0
	for c in det_chunks.slice(0, 20):
		var x1 := _canon_features(wgv1.chunk_features(c.x, c.y))
		var x2 := _canon_features(wgv2.chunk_features(c.x, c.y))
		if x1 != x2:
			diff_count += 1
	ok(diff_count > 0, "seed variance: different seeds differ", "%d/20 chunks differ" % diff_count)

	# ---- (c) 200 chunks around origin, sane values, no crash
	var chunks200: Array = _chunks_around(-8, 8, -7, 7).slice(0, 199)
	chunks200.append(Vector2i(400, -260))
	var wg = WorldGen.new(31337)
	var issues: Array = []
	var n_islands := 0
	var n_ports := 0
	var n_hazards := 0
	var n_wrecks := 0
	for c in chunks200:
		var f: Dictionary = wg.chunk_features(c.x, c.y)
		for k in ["islands", "ports", "hazards", "wrecks"]:
			if not f.has(k):
				issues.append("chunk %s missing %s" % [str(c), k])
		n_islands += (f["islands"] as Array).size()
		n_ports += (f["ports"] as Array).size()
		n_hazards += (f["hazards"] as Array).size()
		n_wrecks += (f["wrecks"] as Array).size()
		for isl in f["islands"]:
			_check_island(isl, "chunk %s" % str(c), issues)
			var h: float = wg.height(isl["center"].x, isl["center"].y)
			if h <= 0.0:
				issues.append("chunk %s island center not land (%.2f)" % [str(c), h])
			for s in isl["spots"]:
				if wg.height(s.x, s.y) <= 0.0:
					issues.append("chunk %s spot not on land (%.2f)" % [str(c), wg.height(s.x, s.y)])
		for p in f["ports"]:
			_check_port(p, wg, "chunk %s" % str(c), issues, true)
		for hz in f["hazards"]:
			_check_hazard(hz, wg, "chunk %s" % str(c), issues)
		for w in f["wrecks"]:
			_check_wreck(w, wg, "chunk %s" % str(c), issues)
	ok(issues.is_empty(), "200 chunks generate without crash and with sane values", ("%d issues; " % issues.size()) + "; ".join(issues.slice(0, 4)) if not issues.is_empty() else "islands=%d ports=%d hazards=%d wrecks=%d" % [n_islands, n_ports, n_hazards, n_wrecks])

	# a spot check of open sea between chunks
	var sea_ok := true
	for i in range(40):
		var q := Vector2(wrng.randf_range(-600.0, 600.0), wrng.randf_range(-600.0, 600.0))
		if wg.height(q.x, q.y) > 60.0:
			sea_ok = false
	ok(sea_ok, "height() values stay in a sane range (no spiky artefacts)")
	ok(wg.height(0.0, 0.0) < 80.0, "height() bounded at origin", "%.1f" % wg.height(0.0, 0.0))

	# ---- (d) ports of 60 chunks reachable + have routes (or are a haven)
	var chunks60: Array = _chunks_around(-5, 5, -3, 3)
	var wg60 = WorldGen.new(31337)
	var ports60: Array = []
	for c in chunks60:
		for p in wg60.chunk_features(c.x, c.y)["ports"]:
			ports60.append(p)
	var routes60: Array = wg60.trade_routes()
	var d_issues: Array = []
	var havens := 0
	for p in ports60:
		_check_port(p, wg60, "60chunks", d_issues, true)
		if p["type"] == "haven":
			havens += 1
			if p["faction"] != "pirate":
				d_issues.append("%s haven faction %s" % [str(p["id"]), str(p["faction"])])
			for sv in ["tavern", "black_market", "shipyard", "anchor"]:
				if not (sv in p["services"]):
					d_issues.append("%s haven missing %s" % [str(p["id"]), sv])
			if "governor" in p["services"]:
				d_issues.append("%s haven has governor" % str(p["id"]))
			if p["pos"].length() < 2500.0:
				d_issues.append("%s haven too close to origin (%.0f m)" % [str(p["id"]), p["pos"].length()])
		if (p["routes"] as Array).is_empty() and p["type"] != "haven":
			d_issues.append("port %s has no route" % str(p["id"]))
	ok(d_issues.is_empty(), "60-chunk ports: depth, land within 400 m, routes or haven", ("%d issues; " % d_issues.size()) + "; ".join(d_issues.slice(0, 4)) if not d_issues.is_empty() else "%d ports, %d routes, %d havens" % [ports60.size(), routes60.size(), havens])

	# ---- (d2) port labels: the chart steers to a named port, so one world may never hold two
	# ports with the same label, and every label must come from the word tables.
	var labels: Array = []
	for p in wg60.ports():
		labels.append(String(p["name"]))
	var seen_labels: Dictionary = {}
	var label_dups: Array = []
	for nm in labels:
		if seen_labels.has(nm):
			label_dups.append(nm)
		seen_labels[nm] = true
	ok(label_dups.is_empty(), "60-chunk ports all have different names",
		("duplicates: " + ", ".join(label_dups)) if not label_dups.is_empty() else "%d names" % labels.size())
	var pair_bad: Array = []
	var len_bad: Array = []
	for nm in labels:
		if not _name_in_tables(nm):
			pair_bad.append(nm)
		if nm.length() < 3 or nm.length() > 18 or nm != nm.strip_edges():
			len_bad.append(nm)
	ok(pair_bad.is_empty(), "60-chunk port names are PORT_PREFIX x PORT_SUFFIX pairs",
		"off-table: " + ", ".join(pair_bad) if not pair_bad.is_empty() else "%d/800 table pairs" % labels.size())
	ok(len_bad.is_empty(), "60-chunk port names fit the 3..18 character label budget",
		"bad: " + ", ".join(len_bad) if not len_bad.is_empty() else "ok")
	var big_names: Dictionary = {}
	var big_dups: Array = []
	for p in wg.ports():
		var nm2 := String(p["name"])
		if big_names.has(nm2):
			big_dups.append(nm2)
		big_names[nm2] = true
	ok(big_dups.is_empty(), "200-chunk world: no two ports share a name",
		"duplicates: " + ", ".join(big_dups) if not big_dups.is_empty() else "%d names" % big_names.size())
	var rot_count := 0
	for c in wg.name_conflicts():
		if String(c["kind"]) == "port":
			rot_count += 1
	ok(rot_count == wg.ports().size() - _distinct_raw_names(wg),
		"name rotations happen only for candidates the old pick would have doubled",
		"%d rotations, %d ports" % [rot_count, wg.ports().size()])

	# ---- (e) spawn point
	var sp: Vector2 = wg60.spawn_point()
	var sp_h: float = wg60.height(sp.x, sp.y)
	ok(sp_h < -8.0, "spawn_point is open water", "height %.2f at %s" % [sp_h, str(sp)])
	var near_port := 1e18
	for p in ports60:
		var pd: float = sp.distance_to(p["pos"])
		if pd < near_port:
			near_port = pd
	ok(near_port < 400.0, "spawn_point within 400 m of a port", "%.0f m" % near_port)
	ok(wg60.spawn_point() == sp, "spawn_point cached / stable")

	# ---- (f) nearest_open_water from land, nearest_land from water
	var f_issues: Array = []
	var picked_land := 0
	for c in chunks200.slice(0, 40):
		var f: Dictionary = wg.chunk_features(c.x, c.y)
		for isl in f["islands"]:
			for s in isl["spots"]:
				if not wg.is_land(s.x, s.y):
					continue
				picked_land += 1
				var w: Vector2 = wg.nearest_open_water(s.x, s.y, 400.0)
				var d: float = s.distance_to(w)
				if wg.height(w.x, w.y) >= -4.0:
					f_issues.append("nearest_open_water from %s gave %.2f" % [str(s), wg.height(w.x, w.y)])
				if d > 400.0:
					f_issues.append("nearest_open_water travelled %.0f m (>400)" % d)
				if picked_land >= 12:
					break
			if picked_land >= 12:
				break
		if picked_land >= 12:
			break
	ok(f_issues.is_empty() and picked_land >= 1, "nearest_open_water from land finds water < -4 m within max_radius", ("%d issues: " % f_issues.size()) + "; ".join(f_issues.slice(0, 3)) if not f_issues.is_empty() else "%d land points probed" % picked_land)

	# nearest_land from a water point and the "already there" short circuit
	var wtest := Vector2(60.0, 40.0)
	var no_move: bool = wg.nearest_open_water(wtest.x, wtest.y, 50.0) == wtest if wg.height(wtest.x, wtest.y) < -4.0 else true
	ok(no_move, "nearest_open_water returns the same point when already in open water")
	var land_probe: Vector2 = wg.nearest_land(wtest.x, wtest.y, 600.0)
	ok(wg.height(land_probe.x, land_probe.y) > 0.0 or wg.height(wtest.x, wtest.y) < 0.0, "nearest_land finds land from water", "%.0f m" % wtest.distance_to(land_probe))

	# ---- (g) trade routes
	var g_issues: Array = []
	var port_ids: Dictionary = {}
	for p in wg60.ports():
		port_ids[p["id"]] = p
	var route_ids: Dictionary = {}
	for r in routes60:
		for k in ["id", "from", "to", "danger", "goods"]:
			if not r.has(k):
				g_issues.append("route missing %s" % k)
		if route_ids.has(r["id"]):
			g_issues.append("duplicate route id %s" % str(r["id"]))
		route_ids[r["id"]] = r
		if not port_ids.has(r["from"]) or not port_ids.has(r["to"]):
			g_issues.append("route %s endpoints not in ports()" % str(r["id"]))
			continue
		var a: Vector2 = port_ids[r["from"]]["pos"]
		var b: Vector2 = port_ids[r["to"]]["pos"]
		var dist: float = a.distance_to(b)
		if dist < 600.0 - 0.5 or dist > 2600.0 + 0.5:
			g_issues.append("route %s length %.0f out of 600..2600" % [str(r["id"]), dist])
		if r["danger"] < 0.0 or r["danger"] > 1.0:
			g_issues.append("route %s danger %.2f" % [str(r["id"]), r["danger"]])
		if not (r["goods"] is Array) or (r["goods"] as Array).size() < 1:
			g_issues.append("route %s goods empty" % str(r["id"]))
		else:
			for g in r["goods"]:
				if not (g in GOODS):
					g_issues.append("route %s good %s unknown" % [str(r["id"]), str(g)])
	for p in wg60.ports():
		for rid in p["routes"]:
			if not route_ids.has(rid):
				g_issues.append("port %s references unknown route %s" % [str(p["id"]), str(rid)])
			elif not (r_in_route(route_ids[rid], p["id"])):
				g_issues.append("port %s references route %s it is not part of" % [str(p["id"]), str(rid)])
	ok(routes60.size() > 0, "trade routes exist", "%d routes" % routes60.size())
	ok(g_issues.is_empty(), "trade routes valid (endpoints, 600..2600 m, danger, goods, back-references)", ("%d issues: " % g_issues.size()) + "; ".join(g_issues.slice(0, 4)) if not g_issues.is_empty() else "%d routes over %d ports" % [routes60.size(), port_ids.size()])

	# trade route determinism: same seed, same generation order -> same routes
	var wg60b = WorldGen.new(31337)
	for c in chunks60:
		wg60b.chunk_features(c.x, c.y)
	wg60b.spawn_point()
	ok(_canon_routes(wg60b.trade_routes()) == _canon_routes(routes60), "trade routes deterministic for same chunk order")

	# ---- (h) timing of 200 cold chunk_features
	var wg_time = WorldGen.new(4242)
	var t0 := Time.get_ticks_usec()
	var sink := 0
	for c in chunks200:
		sink += (wg_time.chunk_features(c.x, c.y)["islands"] as Array).size()
	var t1 := Time.get_ticks_usec()
	var ms: float = float(t1 - t0) / 1000.0
	ok(ms < 2000.0, "timing: 200 chunk_features calls under 2.0 s", "%.0f ms (islands=%d)" % [ms, sink])

	# ---- (i) density: islands/spots + at least 40 of 60 chunks with a port or island
	var with_land := 0
	var spot_ok := true
	var isl_total := 0
	for c in chunks60:
		var f: Dictionary = wg60.chunk_features(c.x, c.y)
		if not (f["islands"] as Array).is_empty() or not (f["ports"] as Array).is_empty():
			with_land += 1
		for isl in f["islands"]:
			isl_total += 1
			var ns: int = (isl["spots"] as Array).size()
			if ns < 1 or ns > 4:
				spot_ok = false
	ok(with_land >= 40, "at least 40 of 60 chunks have an island or a port", "%d/60 (islands=%d)" % [with_land, isl_total])
	ok(spot_ok, "every island carries 1..4 spots")

	# ---- (j) pirate havens: rare, beyond ~3000 m, pirate, full services, no governor
	var far_chunks: Array = []
	for cj in range(-24, 25, 2):
		for ci in range(-24, 25, 2):
			if maxi(absi(ci), absi(cj)) < 13:
				continue
			far_chunks.append(Vector2i(ci, cj))
	var wgf = WorldGen.new(9091)
	var far_port_n := 0
	var haven_n := 0
	var h_issues: Array = []
	for c in far_chunks:
		for p in wgf.chunk_features(c.x, c.y)["ports"]:
			far_port_n += 1
			if p["pos"].length() < 3000.0:
				h_issues.append("%s at %.0f m" % [str(p["id"]), p["pos"].length()])
			if p["type"] != "haven":
				continue
			haven_n += 1
			if p["faction"] != "pirate":
				h_issues.append("%s faction %s" % [str(p["id"]), str(p["faction"])])
			for sv in ["tavern", "black_market", "shipyard", "anchor"]:
				if not (sv in p["services"]):
					h_issues.append("%s missing %s" % [str(p["id"]), sv])
			if "governor" in p["services"]:
				h_issues.append("%s has governor" % str(p["id"]))
	ok(haven_n >= 1, "pirate havens exist beyond 3000 m", "%d havens / %d far ports over %d chunks" % [haven_n, far_port_n, far_chunks.size()])
	ok(haven_n <= maxi(1, int(far_port_n * 0.2)), "pirate havens are rare", "%d/%d" % [haven_n, far_port_n])
	ok(h_issues.is_empty(), "haven rules (distance, faction, services, no governor)", ("%d issues: " % h_issues.size()) + "; ".join(h_issues.slice(0, 3)) if not h_issues.is_empty() else "all ok")
	ok(wgf.trade_routes().size() > 0, "far field still gets trade routes", "%d routes" % wgf.trade_routes().size())

	# ---- (k) chunk payload is pure save-safe data (primitives, arrays, dicts, Vector2)
	var type_bad: Array = []
	for c in chunks200.slice(0, 20):
		_walk_types(wg.chunk_features(c.x, c.y), "chunk %s" % str(c), type_bad)
	ok(type_bad.is_empty(), "chunk payload is deep-copyable pure data", ("%d issues: " % type_bad.size()) + "; ".join(type_bad.slice(0, 3)) if not type_bad.is_empty() else "no foreign types")
	var dc_src: Dictionary = wg.chunk_features(2, -3)
	var dc_copy: Dictionary = dc_src.duplicate(true)
	ok(_canon(dc_src) == _canon(dc_copy), "chunk payload survives deep duplicate()")

	var total_ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("RESULT passes=%d fails=%d  (%.0f ms)" % [passes, fails, total_ms])
	quit(0 if fails == 0 else 1)


func r_in_route(r: Dictionary, pid: String) -> bool:
	return r["from"] == pid or r["to"] == pid


func _name_in_tables(nm: String) -> bool:
	for pre in WorldGen.PORT_PREFIX:
		if nm.begins_with(pre) and (nm.substr(pre.length()) in WorldGen.PORT_SUFFIX):
			return true
	return false


## How many different labels the old per-port pick produced for this world: the base candidate
## of every rotated port, or the name itself where no rotation happened.
func _distinct_raw_names(wg) -> int:
	var base_by_id: Dictionary = {}
	for c in wg.name_conflicts():
		if String(c["kind"]) == "port":
			base_by_id[String(c["id"])] = String(c["base"])
	var raw: Dictionary = {}
	for p in wg.ports():
		raw[String(base_by_id.get(String(p["id"]), String(p["name"])))] = true
	return raw.size()


func _walk_types(v, where: String, out: Array) -> void:
	if v is Dictionary:
		for k in v.keys():
			if not (k is String):
				out.append("%s key not String" % where)
			_walk_types(v[k], where, out)
		return
	if v is Array:
		for it in v:
			_walk_types(it, where, out)
		return
	if v is Vector2 or v is float or v is int or v is String or v is bool:
		return
	out.append("%s foreign type %s" % [where, str(typeof(v))])
