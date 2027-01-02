extends SceneTree
## Port-name contract for scripts/world/world_gen.gd.
##
## Regression: two ports of one generated world used to share a label ("Hawkhaven" appeared
## twice on the chart, and the course row is keyed by the port label the player reads). Names
## are now claimed from the same word tables through a world-wide registry: a taken candidate
## rotates to the next pair, deterministically, and every rotation is recorded.
##
## The suite checks 40 seeds for uniqueness, table provenance, the 3..18 character budget,
## determinism per seed, that a rotation happens only on a real collision (counted against the
## pre-fix candidate names), and prints the full name list of seeds 1, 2 and 5.
## Run: godot --headless --path . --script tests/test_port_names.gd

const WorldGen = preload("res://scripts/world/world_gen.gd")

const SEEDS_40 := 40
const GRID := {"neg_x": -6, "pos_x": 6, "neg_y": -5, "pos_y": 5}   # 120 chunks per seed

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

func _grid() -> Array:
	var out: Array = []
	for cj in range(int(GRID["neg_y"]), int(GRID["pos_y"])):
		for ci in range(int(GRID["neg_x"]), int(GRID["pos_x"])):
			out.append(Vector2i(ci, cj))
	return out


func _collect(seed_v: int, chunks: Array) -> Dictionary:
	var wg = WorldGen.new(seed_v)
	var ports: Array = []
	for c in chunks:
		for p in wg.chunk_features(c.x, c.y)["ports"]:
			ports.append(p)
	return {"wg": wg, "ports": ports}


## The name the old code would have produced: `_pick(prefix) + _pick(suffix)` per port, which
## is exactly the candidate the registry stores as `base` whenever it had to rotate.
func _raw_names(ports: Array, conflicts: Array) -> Dictionary:
	var base_by_id: Dictionary = {}
	for c in conflicts:
		if String(c["kind"]) == "port":
			base_by_id[String(c["id"])] = String(c["base"])
	var raw: Dictionary = {}
	for p in ports:
		raw[String(p["id"])] = String(base_by_id.get(String(p["id"]), String(p["name"])))
	return raw


func _dup_counts(names: Array) -> Dictionary:
	var counts: Dictionary = {}
	for n in names:
		counts[n] = int(counts.get(n, 0)) + 1
	var dups: Dictionary = {}
	for n in counts:
		if int(counts[n]) > 1:
			dups[n] = int(counts[n])
	return dups


func _dup_summary(dups: Dictionary) -> String:
	var parts: Array = []
	for n in dups:
		parts.append("%s x%d" % [n, int(dups[n])])
	parts.sort()
	return ", ".join(parts)


func _is_table_combo(nm: String) -> bool:
	for pre in WorldGen.PORT_PREFIX:
		if not nm.begins_with(pre):
			continue
		if nm.substr(pre.length()) in WorldGen.PORT_SUFFIX:
			return true
	return false


func _is_region_combo(nm: String) -> bool:
	for pre in WorldGen.SEA_PREFIX:
		if not nm.begins_with(pre + " "):
			continue
		if nm.substr(pre.length() + 1) in WorldGen.SEA_SUFFIX:
			return true
	return false


func _names_ok(ports: Array) -> Array:
	var issues: Array = []
	for p in ports:
		var nm := String(p["name"])
		if not _is_table_combo(nm):
			issues.append("%s: '%s' not from PORT_PREFIX x PORT_SUFFIX" % [str(p["id"]), nm])
		if nm.length() < WorldGen.PORT_NAME_MIN_LEN or nm.length() > WorldGen.PORT_NAME_MAX_LEN:
			issues.append("%s: '%s' length %d" % [str(p["id"]), nm, nm.length()])
		if nm != nm.strip_edges() or nm.find("  ") >= 0:
			issues.append("%s: '%s' has stray spaces" % [str(p["id"]), nm])
	return issues


func _unique_issues(ports: Array, fold: bool) -> Array:
	var seen: Dictionary = {}
	var issues: Array = []
	for p in ports:
		var nm := String(p["name"])
		var key := nm.to_lower() if fold else nm
		if seen.has(key):
			issues.append("%s and %s both '%s'" % [str(seen[key]), str(p["id"]), nm])
		else:
			seen[key] = p["id"]
	return issues


func _region_name_issues(wg) -> Array:
	var by_id: Dictionary = {}
	var by_name: Dictionary = {}
	var issues: Array = []
	for p in wg.ports():
		var rid := String(p["region"])
		var rnm := String(p["region_name"])
		if by_id.has(rid) and String(by_id[rid]) != rnm:
			issues.append("%s spelled both '%s' and '%s'" % [rid, str(by_id[rid]), rnm])
		by_id[rid] = rnm
		if by_name.has(rnm) and String(by_name[rnm]) != rid:
			issues.append("regions %s and %s both '%s'" % [str(by_name[rnm]), rid, rnm])
		else:
			by_name[rnm] = rid
		if not _is_region_combo(rnm):
			issues.append("%s region name '%s' not from SEA_PREFIX + SEA_SUFFIX" % [rid, rnm])
		if rnm.length() < 3 or rnm.length() > WorldGen.PORT_NAME_MAX_LEN or rnm != rnm.strip_edges():
			issues.append("%s region name '%s' length/spacing" % [rid, rnm])
	return issues


# ------------------------------------------------------------------------------ run

func _run() -> void:
	var t_all := Time.get_ticks_usec()
	var chunks := _grid()
	ok(WorldGen.name_slots(WorldGen.PORT_PREFIX, WorldGen.PORT_SUFFIX) == 800,
		"name table has 800 port pairs", str(WorldGen.name_slots(WorldGen.PORT_PREFIX, WorldGen.PORT_SUFFIX)))
	ok(WorldGen.name_slots(WorldGen.SEA_PREFIX, WorldGen.SEA_SUFFIX) == 225,
		"name table has 225 region pairs", str(WorldGen.name_slots(WorldGen.SEA_PREFIX, WorldGen.SEA_SUFFIX)))
	ok(WorldGen.PORT_NAME_MIN_LEN == 3 and WorldGen.PORT_NAME_MAX_LEN == 18,
		"label budget is 3..18 characters")
	ok(WorldGen.NAME_SUFFIX_CHARS.find(" ") < 0 and WorldGen.NAME_SUFFIX_CHARS.length() >= 16,
		"fallback alphabet has no spaces", WorldGen.NAME_SUFFIX_CHARS)

	# ---- (a) the three witness worlds: the whole name list, plus the pre-fix duplicate
	for seed_v in [1, 2, 5]:
		var got := _collect(seed_v, chunks)
		var wg = got["wg"]
		var ports: Array = got["ports"]
		var raw: Dictionary = _raw_names(ports, wg.name_conflicts())
		var raw_list: Array = []
		var raw_distinct: Dictionary = {}
		for p in ports:
			var rn := String(raw[String(p["id"])])
			raw_list.append(rn)
			raw_distinct[rn] = true
		var raw_dups := _dup_counts(raw_list)
		var port_conf: Array = []
		for c in wg.name_conflicts():
			if String(c["kind"]) == "port":
				port_conf.append(c)
		var nm_list: Array = []
		for p in ports:
			nm_list.append(String(p["name"]))
		var dups := _dup_counts(nm_list)
		var excess := ports.size() - raw_distinct.size()
		ok(dups.is_empty(), "seed %d: all %d port names unique" % [seed_v, ports.size()],
			_dup_summary(dups) if not dups.is_empty() else "unique")
		ok(_names_ok(ports).is_empty(), "seed %d: names from the tables, 3..18 chars, clean edges" % seed_v,
			"; ".join(_names_ok(ports).slice(0, 3)))
		ok(_unique_issues(ports, true).is_empty(), "seed %d: names unique case-insensitively" % seed_v)
		ok(port_conf.size() == excess,
			"seed %d: rotations only where the old code collided" % seed_v,
			"%d ports, %d excess raw names (%s), %d rotations" % [ports.size(), excess, _dup_summary(raw_dups), port_conf.size()])

		# ---- evidence: every port of this world, with the label it had before the fix
		print("NAME TABLE WORLD seed=%d ports=%d unique=%d before_fix_duplicates=%d rotations=%d" % [
			seed_v, ports.size(), nm_list.size() - _count_extra(nm_list), raw_dups.size(), port_conf.size()])
		var raw_by_id: Dictionary = {}
		for p in ports:
			raw_by_id[String(p["id"])] = String(raw[String(p["id"])])
		var sorted_ports: Array = ports.duplicate()
		sorted_ports.sort_custom(func(a, b):
			var pa: Vector2 = a["pos"]
			var pb: Vector2 = b["pos"]
			if absf(pa.length() - pb.length()) > 0.001:
				return pa.length() < pb.length()
			return String(a["id"]) < String(b["id"]))
		for p in sorted_ports:
			var old_name := String(raw_by_id[String(p["id"])])
			var note := ""
			if old_name != String(p["name"]):
				note = "   (was %s)" % old_name
			print("  %-18s | %-16s | %-6s | (%9.1f, %9.1f)%s" % [
				String(p["name"]), String(p["region_name"]), String(p["region"]),
				p["pos"].x, p["pos"].y, note])
		ok(_region_name_issues(wg).is_empty(), "seed %d: region labels unique and clean" % seed_v,
			"; ".join(_region_name_issues(wg).slice(0, 3)))

	# ---- (a2) the reported defect itself: seed 217 draws "Hawkhaven" twice from the old
	# per-port pick. Both ports keep a table name, but no longer the same one.
	var hk := _collect(217, chunks)
	var hk_raw: Dictionary = _raw_names(hk["ports"], hk["wg"].name_conflicts())
	var hk_rows: Array = []
	for p in hk["ports"]:
		if String(hk_raw[String(p["id"])]) != "Hawkhaven":
			continue
		hk_rows.append("    %s -> %s   | %s | (%9.1f, %9.1f)" % [
			"Hawkhaven", String(p["name"]), String(p["region_name"]), p["pos"].x, p["pos"].y])
	print("REPORTED DEFECT seed=217: two ports drew 'Hawkhaven' before the fix, now:")
	for row in hk_rows:
		print(row)
	ok(hk_rows.size() == 2, "seed 217: exactly the two reported Hawkhaven ports are named",
		"%d found" % hk_rows.size())
	var hk_names: Array = []
	for p in hk["ports"]:
		hk_names.append(String(p["name"]))
	var hk_dups := _dup_counts(hk_names)
	ok(hk_dups.is_empty(), "seed 217: the Hawkhaven world has no duplicate labels",
		_dup_summary(hk_dups) if not hk_dups.is_empty() else "%d ports unique" % hk_names.size())

	# ---- (b) 40 seeds over 120 chunks each: uniqueness, provenance, budget
	var bad_unique: Array = []
	var bad_provenance: Array = []
	var bad_budget: Array = []
	var bad_conflict_math: Array = []
	var bad_region: Array = []
	var seeds_with_rotation: Array = []
	var all_ports := 0
	var all_rotations := 0
	var raw_dup_seeds: Array = []
	var t_gen := Time.get_ticks_usec()
	for s in range(SEEDS_40):
		var seed_v: int = 1000 + s
		var got := _collect(seed_v, chunks)
		var wg = got["wg"]
		var ports: Array = got["ports"]
		all_ports += ports.size()
		var conflict_issues := _unique_issues(ports, false)
		if not conflict_issues.is_empty():
			bad_unique.append("seed %d: %s" % [seed_v, conflict_issues[0]])
		var name_issues := _names_ok(ports)
		if not name_issues.is_empty():
			bad_provenance.append("seed %d: %s" % [seed_v, name_issues[0]])
		for p in ports:
			var nm := String(p["name"])
			if nm.length() < WorldGen.PORT_NAME_MIN_LEN or nm.length() > WorldGen.PORT_NAME_MAX_LEN or nm != nm.strip_edges():
				bad_budget.append("seed %d: '%s' (%d)" % [seed_v, nm, nm.length()])
		var r_issues := _region_name_issues(wg)
		if not r_issues.is_empty():
			bad_region.append("seed %d: %s" % [seed_v, r_issues[0]])

		# rotations must equal the number of ports the old scheme would have doubled up
		var raw: Dictionary = _raw_names(ports, wg.name_conflicts())
		var raw_list: Array = []
		var raw_distinct: Dictionary = {}
		for p in ports:
			var rn := String(raw[String(p["id"])])
			raw_list.append(rn)
			raw_distinct[rn] = true
		var raw_dups := _dup_counts(raw_list)
		if not raw_dups.is_empty():
			raw_dup_seeds.append(seed_v)
		var port_conf: Array = []
		for c in wg.name_conflicts():
			if String(c["kind"]) == "port":
				port_conf.append(c)
		all_rotations += port_conf.size()
		if port_conf.size() > 0:
			seeds_with_rotation.append(seed_v)
		var excess := ports.size() - raw_distinct.size()
		if port_conf.size() != excess:
			bad_conflict_math.append("seed %d: %d rotations for %d excess raw names" % [seed_v, port_conf.size(), excess])
		# every rotation must be a forward step through the same table, and stay in the budget
		for c in port_conf:
			var step := int(c["step"])
			var base := String(c["base"])
			var chosen := String(c["chosen"])
			if not _is_table_combo(base) or not _is_table_combo(chosen):
				bad_conflict_math.append("seed %d: %s not a table pair" % [seed_v, c["id"]])
				break
			if step < 1 or step >= 800:
				bad_conflict_math.append("seed %d: %s bad step %d" % [seed_v, c["id"], step])
				break
			var bi := _index_of(base)
			var ci2 := _index_of(chosen)
			if ci2 != (bi + step) % 800:
				bad_conflict_math.append("seed %d: %s step %d lands on %s" % [seed_v, c["id"], step, chosen])
				break
			if chosen.length() > WorldGen.PORT_NAME_MAX_LEN:
				bad_conflict_math.append("seed %d: rotated name '%s' too long" % [seed_v, chosen])
				break

	ok(bad_unique.is_empty(), "40 seeds: no two ports share a name",
		"%d issues: %s" % [bad_unique.size(), bad_unique[0]] if not bad_unique.is_empty() else "%d ports over %d seeds" % [all_ports, SEEDS_40])
	ok(bad_provenance.is_empty(), "40 seeds: every name is a PORT_PREFIX x PORT_SUFFIX pair",
		"; ".join(bad_provenance.slice(0, 2)))
	ok(bad_budget.is_empty(), "40 seeds: every name is 3..18 chars with no stray spaces",
		"; ".join(bad_budget.slice(0, 2)))
	ok(bad_region.is_empty(), "40 seeds: region labels unique per world and from the SEA tables",
		"; ".join(bad_region.slice(0, 2)))
	ok(bad_conflict_math.is_empty(), "40 seeds: every rotation is +step through the same table",
		"; ".join(bad_conflict_math.slice(0, 2)))
	ok(all_rotations > 0, "40 seeds: the rotation path is actually exercised",
		"%d rotations over %d seeds" % [all_rotations, seeds_with_rotation.size()])
	ok(not raw_dup_seeds.is_empty(), "40 seeds: the pre-fix scheme really did collide",
		"%d seeds had duplicate candidates" % raw_dup_seeds.size())
	print("SEEDS NEEDING A ROTATION (%d/%d): %s" % [seeds_with_rotation.size(), SEEDS_40, str(seeds_with_rotation)])
	print("SEEDS WITH PRE-FIX DUPLICATES (%d/%d): %s" % [raw_dup_seeds.size(), SEEDS_40, str(raw_dup_seeds)])

	# ---- (c) determinism per seed: same seed + same chunk order -> byte-identical names
	var det_bad: Array = []
	var det_seeds := [1000, 1007, 1021, 1033, 1039]
	for seed_v in det_seeds:
		var a := _collect(seed_v, chunks)
		var b := _collect(seed_v, chunks)
		var na: Array = []
		var nb: Array = []
		for p in a["ports"]:
			na.append(String(p["name"]))
		for p in b["ports"]:
			nb.append(String(p["name"]))
		if na != nb:
			det_bad.append("seed %d names differ" % seed_v)
			continue
		if str(a["wg"].name_conflicts()) != str(b["wg"].name_conflicts()):
			det_bad.append("seed %d conflict log differs" % seed_v)
	ok(det_bad.is_empty(), "determinism: same seed and chunk order gives the same names",
		"; ".join(det_bad) if not det_bad.is_empty() else "%d/5 seeds identical" % det_seeds.size())

	# a prefix of the chunk list must not change the names already handed out
	var first := _collect(1049, chunks.slice(0, 60))
	var full := _collect(1049, chunks)
	var prefix_ok := true
	for i in range(mini(first["ports"].size(), full["ports"].size())):
		if String(first["ports"][i]["name"]) != String(full["ports"][i]["name"]):
			prefix_ok = false
			break
	ok(prefix_ok, "determinism: generating more chunks later never renames an earlier port",
		"%d ports before, %d after" % [first["ports"].size(), full["ports"].size()])

	# a chunk asked twice on one world keeps its name (cache, not a fresh claim)
	var wg_cache = WorldGen.new(1051)
	var cached_name := ""
	for c in chunks:
		for p in wg_cache.chunk_features(c.x, c.y)["ports"]:
			if cached_name == "":
				cached_name = String(p["name"])
				var again := ""
				for q in wg_cache.chunk_features(c.x, c.y)["ports"]:
					again = String(q["name"])
				ok(again == cached_name, "repeated chunk_features keeps the port name",
					"'%s' vs '%s'" % [cached_name, again])
				break
		if cached_name != "":
			break

	# name_conflicts() is a copy: poking it must not touch the world
	var wg_copy = WorldGen.new(1053)
	for c in chunks.slice(0, 30):
		wg_copy.chunk_features(c.x, c.y)
	var before := str(wg_copy.name_conflicts())
	var copy_conf: Array = wg_copy.name_conflicts()
	if not copy_conf.is_empty():
		copy_conf[0]["chosen"] = "TAMPERED"
	var after := str(wg_copy.name_conflicts())
	ok(before == after, "name_conflicts() returns a deep copy")

	# the registry is per world: two seeds never share allocations by accident
	var w1 := _collect(2001, chunks.slice(0, 40))
	var w2 := _collect(2002, chunks.slice(0, 40))
	var n1: Array = []
	var n2: Array = []
	for p in w1["ports"]:
		n1.append(String(p["name"]))
	for p in w2["ports"]:
		n2.append(String(p["name"]))
	ok(str(n1) != str(n2), "different seeds get different name lists", "%d vs %d ports" % [n1.size(), n2.size()])

	# the port list and the chunk reports agree, and unique names survive ports()
	var wg_ports = WorldGen.new(2003)
	for c in chunks.slice(0, 60):
		wg_ports.chunk_features(c.x, c.y)
	var from_ports: Array = []
	for p in wg_ports.ports():
		from_ports.append(String(p["name"]))
	var p_dups := _dup_counts(from_ports)
	ok(p_dups.is_empty(), "ports() exposes unique names too", _dup_summary(p_dups))

	# ---- (d) past the table: a world with more than 800 ports must still be unique. The
	# fixed-character suffix is the documented fallback and has to hold the label budget.
	var big_grid: Array = []
	for cj in range(-34, 11):
		for ci in range(-34, 35):
			big_grid.append(Vector2i(ci, cj))
	var big := _collect(4242, big_grid)
	var big_ports: Array = big["ports"]
	var big_names: Dictionary = {}
	var big_long: Array = []
	var big_bad: Array = []
	var suffix_ports := 0
	for p in big_ports:
		var nm := String(p["name"])
		if big_names.has(nm):
			big_bad.append(nm)
		big_names[nm] = true
		if nm.length() > WorldGen.PORT_NAME_MAX_LEN or nm.length() < WorldGen.PORT_NAME_MIN_LEN:
			big_long.append("%s (%d)" % [nm, nm.length()])
	for c in big["wg"].name_conflicts():
		if String(c["kind"]) == "port" and int(c["step"]) == -1:
			suffix_ports += 1
	print("EXHAUSTION: %d ports, %d unique, %d suffix renames, %d over budget" % [
		big_ports.size(), big_names.size(), suffix_ports, big_long.size()])
	ok(big_ports.size() > 800, "past the table: the world holds more ports than name pairs",
		"%d ports over 800 pairs" % big_ports.size())
	ok(big_bad.is_empty(), "past the table: names still unique after the pairs run out",
		("duplicates: " + ", ".join(big_bad.slice(0, 3))) if not big_bad.is_empty() else "%d/%d unique" % [big_names.size(), big_ports.size()])
	ok(big_long.is_empty(), "past the table: every name still fits 3..18 characters",
		"; ".join(big_long.slice(0, 3)))
	ok(suffix_ports > 0, "past the table: the fixed-character suffix path is exercised",
		"%d ports renamed with a suffix" % suffix_ports)
	# region labels go through the same fallback and must never degrade to an id
	var reg_by_name: Dictionary = {}
	var reg_bad: Array = []
	for p in big_ports:
		var rid := String(p["region"])
		var rnm := String(p["region_name"])
		if rnm.begins_with("r_") or rnm.length() > WorldGen.PORT_NAME_MAX_LEN or rnm != rnm.strip_edges():
			reg_bad.append("%s '%s'" % [rid, rnm])
		if reg_by_name.has(rnm) and String(reg_by_name[rnm]) != rid:
			reg_bad.append("%s and %s both '%s'" % [str(reg_by_name[rnm]), rid, rnm])
		reg_by_name[rnm] = rid
	ok(reg_bad.is_empty(), "past the table: region labels stay unique, in style and in budget",
		"; ".join(reg_bad.slice(0, 3)) if not reg_bad.is_empty() else "%d regions" % reg_by_name.size())

	var total_ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("NAME SUMMARY: %d seeds, %d ports, %d rotations (%d seeds), %d generations, %.0f ms" % [
		SEEDS_40, all_ports, all_rotations, seeds_with_rotation.size(), SEEDS_40 + 3 + 10, total_ms])
	print("RESULT passes=%d fails=%d  (%.0f ms)" % [passes, fails, float(Time.get_ticks_usec() - t_gen) / 1000.0])
	quit(0 if fails == 0 else 1)


func _count_extra(names: Array) -> int:
	var counts := _dup_counts(names)
	var extra := 0
	for n in counts:
		extra += int(counts[n]) - 1
	return extra


func _index_of(nm: String) -> int:
	var sn: int = WorldGen.PORT_SUFFIX.size()
	for pi in range(WorldGen.PORT_PREFIX.size()):
		var pre: String = WorldGen.PORT_PREFIX[pi]
		if not nm.begins_with(pre):
			continue
		var rest := nm.substr(pre.length())
		for si in range(sn):
			if rest == String(WorldGen.PORT_SUFFIX[si]):
				return pi * sn + si
	return -1
