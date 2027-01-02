extends SceneTree
## Port-name contract for scripts/world/world_gen.gd.
##
## Regression: two ports of one generated world used to share a label ("Hawkhaven" appeared
## twice on the chart, and the course row is keyed by the port label the player reads). Names
## are now claimed from the same word tables through a world-wide registry: a taken candidate
## rotates to the next pair, deterministically, and every rotation is recorded.
##
## The suite checks 40 seeds for uniqueness, table provenance, the 3..18 character port budget,
## determinism per seed, that a rotation happens only on a real collision (counted against the
## pre-fix candidate names), and prints the full name list of seeds 1, 2 and 5.
##
## Sea labels (wave 12): the old tables were German ("Mond Kanal", "Blaue See"). They are now
## English SEA_PREFIX x SEA_SUFFIX pairs. The suite keeps a published German-word blacklist and
## scans every port name and sea label of 40 seeds for it, checks 2..3 words, the 3..22 character
## budget, table provenance, and that each label's upper-case width at 14 px fits the HUD region
## strip (305 px of text run). It prints the sea labels of seeds 1, 2 and 5 as English evidence.
## Run: godot --headless --path . --script tests/test_port_names.gd

const WorldGen = preload("res://scripts/world/world_gen.gd")

const SEEDS_40 := 40
const GRID := {"neg_x": -6, "pos_x": 6, "neg_y": -5, "pos_y": 5}   # 120 chunks per seed

## German sea/coast vocabulary plus every word of the retired German sea tables. Checked as a
## lowercase substring so an umlauted or compound spelling cannot slip through either. "Kiel" is
## not listed: it is in the existing English port table and the port tables are frozen.
const GERMAN_WORDS := [
	"meer", "kanal", "see", "bucht", "sund", "riff", "bank", "tief", "gewaesser", "gewässer",
	"nordsee", "ostsee", "haff", "strasse", "straße", "golf", "busen", "kueste", "küste",
	"stille", "zornige", "tote", "klippen", "dunkle", "weite", "sturmes", "salz", "graue",
	"rote", "einsame", "verlorene", "nebel", "mond", "schwarze", "weisse", "flache",
	"wilde", "kalte", "heisse", "vergessene", "geister", "blaue", "grune", "grüne", "toten"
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


## Lowercase German words found inside a label; empty means English-clean.
func _german_hits(nm: String) -> Array:
	var low := nm.to_lower()
	var hits: Array = []
	for w in GERMAN_WORDS:
		if low.find(String(w)) >= 0:
			hits.append(String(w))
	return hits


func _is_ascii(nm: String) -> bool:
	for i in range(nm.length()):
		if nm.unicode_at(i) > 127:
			return false
	return true


func _words(nm: String) -> Array:
	return nm.split(" ", false)


## Every sea-label rule that does not need a font: provenance, 2..3 words, 3..22 characters,
## ASCII only, no German word, no stray spaces.
func _sea_name_issues(nm: String) -> Array:
	var issues: Array = []
	var words := _words(nm)
	if words.size() < WorldGen.SEA_NAME_MIN_WORDS or words.size() > WorldGen.SEA_NAME_MAX_WORDS:
		issues.append("'%s' has %d words" % [nm, words.size()])
	if nm.length() < WorldGen.SEA_NAME_MIN_LEN or nm.length() > WorldGen.SEA_NAME_MAX_LEN:
		issues.append("'%s' length %d" % [nm, nm.length()])
	if not _is_region_combo(nm):
		issues.append("'%s' not from SEA_PREFIX x SEA_SUFFIX" % nm)
	if not _is_ascii(nm):
		issues.append("'%s' is not ASCII" % nm)
	var hits := _german_hits(nm)
	if not hits.is_empty():
		issues.append("'%s' contains German '%s'" % [nm, ", ".join(hits)])
	if nm != nm.strip_edges() or nm.find("  ") >= 0:
		issues.append("'%s' has stray spaces" % nm)
	return issues


## Table sanity: one ASCII word per entry, 3..max_len chars, no duplicates, no German word.
func _table_issues(entries: Array, max_len: int) -> Array:
	var issues: Array = []
	var seen: Dictionary = {}
	for e in entries:
		var w := String(e)
		if not _is_ascii(w):
			issues.append("'%s' is not ASCII" % w)
		var hits := _german_hits(w)
		if not hits.is_empty():
			issues.append("'%s' contains German '%s'" % [w, ", ".join(hits)])
		if w.length() < 3 or w.length() > max_len:
			issues.append("'%s' length %d" % [w, w.length()])
		if _words(w).size() != 1:
			issues.append("'%s' is not one word" % w)
		if seen.has(w.to_lower()):
			issues.append("'%s' appears twice" % w)
		seen[w.to_lower()] = true
	return issues


## Upper-case text width at the HUD region-strip size, in pixels.
func _strip_px(nm: String, font: Font) -> float:
	return font.get_string_size(nm.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1,
		WorldGen.SEA_NAME_FONT_PX).x


## Every region label this world hands out at the 120 chunk centres of the grid.
func _region_labels(wg, chunks: Array) -> Array:
	var out: Array = []
	for c in chunks:
		var p := Vector2(float(c.x) * WorldGen.CHUNK + WorldGen.CHUNK * 0.5,
			float(c.y) * WorldGen.CHUNK + WorldGen.CHUNK * 0.5)
		out.append(String(wg.region(p.x, p.y)["name"]))
	return out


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
		for sea_issue in _sea_name_issues(rnm):
			issues.append("%s %s" % [rid, sea_issue])
	return issues


# ------------------------------------------------------------------------------ run

func _run() -> void:
	var t_all := Time.get_ticks_usec()
	var chunks := _grid()
	var font: Font = load("res://assets/fonts/DejaVuSans.ttf")
	if font == null:
		font = ThemeDB.fallback_font
	ok(WorldGen.name_slots(WorldGen.PORT_PREFIX, WorldGen.PORT_SUFFIX) == 800,
		"name table has 800 port pairs", str(WorldGen.name_slots(WorldGen.PORT_PREFIX, WorldGen.PORT_SUFFIX)))
	ok(WorldGen.name_slots(WorldGen.SEA_PREFIX, WorldGen.SEA_SUFFIX) == 400,
		"sea table has 400 region pairs", str(WorldGen.name_slots(WorldGen.SEA_PREFIX, WorldGen.SEA_SUFFIX)))
	ok(WorldGen.PORT_NAME_MIN_LEN == 3 and WorldGen.PORT_NAME_MAX_LEN == 18,
		"label budget is 3..18 characters")
	ok(WorldGen.NAME_SUFFIX_CHARS.find(" ") < 0 and WorldGen.NAME_SUFFIX_CHARS.length() >= 16,
		"fallback alphabet has no spaces", WorldGen.NAME_SUFFIX_CHARS)

	# ---- (s) the sea tables themselves: English words, one word per entry, no duplicates
	ok(WorldGen.SEA_NAME_MIN_LEN == 3 and WorldGen.SEA_NAME_MAX_LEN == 22
			and WorldGen.SEA_NAME_MIN_WORDS == 2 and WorldGen.SEA_NAME_MAX_WORDS == 3,
		"sea label budget is 2..3 words and 3..22 characters",
		"%d..%d chars, %d..%d words" % [WorldGen.SEA_NAME_MIN_LEN, WorldGen.SEA_NAME_MAX_LEN,
			WorldGen.SEA_NAME_MIN_WORDS, WorldGen.SEA_NAME_MAX_WORDS])
	ok(WorldGen.SEA_NAME_MAX_PX == 305.0 and WorldGen.SEA_NAME_FONT_PX == 14,
		"HUD region-strip text budget is 305 px at 14 px type",
		"%.0f px / %d px" % [WorldGen.SEA_NAME_MAX_PX, WorldGen.SEA_NAME_FONT_PX])
	var prefix_issues := _table_issues(WorldGen.SEA_PREFIX, 12)
	var suffix_issues := _table_issues(WorldGen.SEA_SUFFIX, 10)
	ok(prefix_issues.is_empty(), "SEA_PREFIX is one English word per entry, 3..12 chars, German-free",
		"; ".join(prefix_issues.slice(0, 3)) if not prefix_issues.is_empty()
			else "%d prefixes" % WorldGen.SEA_PREFIX.size())
	ok(suffix_issues.is_empty(), "SEA_SUFFIX is one English word per entry, 3..10 chars, German-free",
		"; ".join(suffix_issues.slice(0, 3)) if not suffix_issues.is_empty()
			else "%d suffixes" % WorldGen.SEA_SUFFIX.size())
	ok(GERMAN_WORDS.size() >= 40 and not GERMAN_WORDS.has("kiel"),
		"the German blacklist is published and covers the retired table",
		"%d words" % GERMAN_WORDS.size())

	var pair_bad: Array = []
	var pair_px_bad: Array = []
	var worst_px := 0.0
	var worst_nm := ""
	for pre in WorldGen.SEA_PREFIX:
		for suf in WorldGen.SEA_SUFFIX:
			var pair_nm := "%s %s" % [pre, suf]
			for iss in _sea_name_issues(pair_nm):
				pair_bad.append(iss)
			var px := _strip_px(pair_nm, font)
			if px > worst_px:
				worst_px = px
				worst_nm = pair_nm
			if px > WorldGen.SEA_NAME_MAX_PX:
				pair_px_bad.append("%s %.0f px" % [pair_nm, px])
	ok(pair_bad.is_empty(), "all 400 sea pairs decompose, are 2..3 words, 3..22 chars, ASCII, German-free",
		"; ".join(pair_bad.slice(0, 3)) if not pair_bad.is_empty() else "400 pairs clean")
	ok(pair_px_bad.is_empty(), "every table pair fits the HUD strip at 14 px",
		"%s = %.0f px vs %.0f px" % [worst_nm, worst_px, WorldGen.SEA_NAME_MAX_PX])
	ok(worst_px < WorldGen.SEA_NAME_MAX_PX * 0.75, "the widest sea label leaves a HUD margin",
		"%.0f px of %.0f px" % [worst_px, WorldGen.SEA_NAME_MAX_PX])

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

		# ---- sea labels of this witness world: English, 2..3 words, inside the banner
		var sea_labels := _region_labels(wg, chunks)
		var sea_issues: Array = []
		for sl in sea_labels:
			for iss in _sea_name_issues(String(sl)):
				sea_issues.append(iss)
		var sea_px_bad: Array = []
		var sea_worst := ""
		var sea_worst_px := 0.0
		for sl in sea_labels:
			var spx := _strip_px(String(sl), font)
			if spx > sea_worst_px:
				sea_worst_px = spx
				sea_worst = String(sl)
			if spx > WorldGen.SEA_NAME_MAX_PX:
				sea_px_bad.append("%s %.0f px" % [sl, spx])
		ok(sea_issues.is_empty(),
			"seed %d: all %d sea labels are 2..3 English words, 3..22 chars" % [seed_v, sea_labels.size()],
			"; ".join(sea_issues.slice(0, 3)) if not sea_issues.is_empty() else "%d clean" % sea_labels.size())
		ok(sea_px_bad.is_empty(), "seed %d: every sea label fits the HUD strip" % seed_v,
			"widest %s %.0f px vs %.0f px" % [sea_worst, sea_worst_px, WorldGen.SEA_NAME_MAX_PX])

		var distinct_sea: Dictionary = {}
		for sl in sea_labels:
			distinct_sea[String(sl)] = true
		var sea_sorted: Array = distinct_sea.keys()
		sea_sorted.sort()
		print("SEA LABELS seed=%d regions=%d: %s" % [seed_v, sea_sorted.size(), ", ".join(sea_sorted)])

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
	var bad_german: Array = []
	var bad_sea: Array = []
	var bad_sea_px: Array = []
	var seeds_with_rotation: Array = []
	var all_ports := 0
	var all_rotations := 0
	var all_sea_labels := 0
	var raw_dup_seeds: Array = []
	var worst_sea_px := 0.0
	var worst_sea_nm := ""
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

		# ---- the German-name blacklist: every port name and every sea label of this seed
		var sea_labels := _region_labels(wg, chunks)
		all_sea_labels += sea_labels.size()
		var german_bad: Array = []
		for p in ports:
			for gw in _german_hits(String(p["name"])):
				german_bad.append("port '%s' has '%s'" % [String(p["name"]), gw])
		for sl in sea_labels:
			for gw in _german_hits(String(sl)):
				german_bad.append("sea '%s' has '%s'" % [String(sl), gw])
		ok(german_bad.is_empty(),
			"seed %d: no German word in %d port names and %d sea labels" % [seed_v, ports.size(), sea_labels.size()],
			"; ".join(german_bad.slice(0, 3)) if not german_bad.is_empty() else "clean")
		if not german_bad.is_empty():
			bad_german.append("seed %d: %s" % [seed_v, german_bad[0]])

		# ---- sea labels: 2..3 words, 3..22 chars, table pair, inside the HUD strip
		var sea_bad: Array = []
		var px_bad: Array = []
		for sl in sea_labels:
			var sname := String(sl)
			for iss in _sea_name_issues(sname):
				sea_bad.append(iss)
			var spx := _strip_px(sname, font)
			if spx > worst_sea_px:
				worst_sea_px = spx
				worst_sea_nm = sname
			if spx > WorldGen.SEA_NAME_MAX_PX:
				px_bad.append("%s %.0f px" % [sname, spx])
		if not sea_bad.is_empty():
			bad_sea.append("seed %d: %s" % [seed_v, sea_bad[0]])
		if not px_bad.is_empty():
			bad_sea_px.append("seed %d: %s" % [seed_v, px_bad[0]])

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
	ok(bad_german.is_empty(), "40 seeds: the German-word blacklist is clean across ports and sea labels",
		"; ".join(bad_german.slice(0, 2)) if not bad_german.is_empty()
			else "%d ports + %d sea labels scanned over %d seeds" % [all_ports, all_sea_labels, SEEDS_40])
	ok(bad_sea.is_empty(), "40 seeds: every sea label is 2..3 words, 3..22 chars, ASCII and a SEA table pair",
		"; ".join(bad_sea.slice(0, 2)) if not bad_sea.is_empty()
			else "%d sea labels over %d seeds" % [all_sea_labels, SEEDS_40])
	ok(bad_sea_px.is_empty(), "40 seeds: every sea label fits the 305 px HUD strip at 14 px",
		"widest %s = %.0f px vs %.0f px" % [worst_sea_nm, worst_sea_px, WorldGen.SEA_NAME_MAX_PX])
	ok(worst_sea_px <= WorldGen.SEA_NAME_MAX_PX * 0.75, "40 seeds: the widest sea label keeps a HUD margin",
		"%.0f px of %.0f px" % [worst_sea_px, WorldGen.SEA_NAME_MAX_PX])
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

	# sea labels obey the same determinism rules: same seed -> same labels, prefix stable
	var sea_det_bad: Array = []
	for seed_v in [1000, 1013, 1039]:
		var wa := _collect(seed_v, chunks)
		var wb := _collect(seed_v, chunks)
		if str(_region_labels(wa["wg"], chunks)) != str(_region_labels(wb["wg"], chunks)):
			sea_det_bad.append("seed %d" % seed_v)
	ok(sea_det_bad.is_empty(), "determinism: sea labels are identical for the same seed",
		"; ".join(sea_det_bad) if not sea_det_bad.is_empty() else "3/3 seeds identical")

	var sea_short := _region_labels(_collect(1049, chunks.slice(0, 60))["wg"], chunks.slice(0, 60))
	var sea_full := _region_labels(_collect(1049, chunks)["wg"], chunks)
	var sea_prefix_ok := sea_full.size() >= sea_short.size() \
		and sea_full.slice(0, sea_short.size()) == sea_short
	ok(sea_prefix_ok, "determinism: more chunks never rename an earlier sea region",
		"%d labels before, %d after" % [sea_short.size(), sea_full.size()])

	var sea_a := _region_labels(_collect(2001, chunks.slice(0, 40))["wg"], chunks.slice(0, 40))
	var sea_b := _region_labels(_collect(2002, chunks.slice(0, 40))["wg"], chunks.slice(0, 40))
	ok(str(sea_a) != str(sea_b), "different seeds get different sea label lists",
		"%d vs %d labels" % [sea_a.size(), sea_b.size()])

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
	# region labels: 358 regions fit the 400-pair table, so every one stays a table pair
	var reg_by_name: Dictionary = {}
	var reg_bad: Array = []
	var reg_px_bad: Array = []
	var reg_german: Array = []
	var reg_worst_px := 0.0
	var reg_worst := ""
	for p in big_ports:
		var rid := String(p["region"])
		var rnm := String(p["region_name"])
		if reg_by_name.has(rnm) and String(reg_by_name[rnm]) != rid:
			reg_bad.append("%s and %s both '%s'" % [str(reg_by_name[rnm]), rid, rnm])
		reg_by_name[rnm] = rid
		for iss in _sea_name_issues(rnm):
			reg_bad.append("%s %s" % [rid, iss])
		for gw in _german_hits(rnm):
			reg_german.append("%s '%s' has '%s'" % [rid, rnm, gw])
		var rpx := _strip_px(rnm, font)
		if rpx > reg_worst_px:
			reg_worst_px = rpx
			reg_worst = rnm
		if rpx > WorldGen.SEA_NAME_MAX_PX:
			reg_px_bad.append("%s %.0f px" % [rnm, rpx])
	ok(reg_bad.is_empty(), "past the table: every region label is a 2-word SEA pair in 3..22 chars",
		"; ".join(reg_bad.slice(0, 3)) if not reg_bad.is_empty() else "%d regions" % reg_by_name.size())
	ok(reg_german.is_empty(), "past the table: no German word in any region label",
		"; ".join(reg_german.slice(0, 3)) if not reg_german.is_empty() else "%d regions clean" % reg_by_name.size())
	ok(reg_px_bad.is_empty(), "past the table: every region label still fits the HUD strip",
		"widest %s = %.0f px vs %.0f px" % [reg_worst, reg_worst_px, WorldGen.SEA_NAME_MAX_PX])

	var total_ms: float = float(Time.get_ticks_usec() - t_all) / 1000.0
	print("NAME SUMMARY: %d seeds, %d ports, %d sea labels, %d rotations (%d seeds), %d generations, %.0f ms" % [
		SEEDS_40, all_ports, all_sea_labels, all_rotations, seeds_with_rotation.size(), SEEDS_40 + 3 + 10, total_ms])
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
