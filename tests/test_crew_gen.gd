extends SceneTree
## Headless acceptance tests for CrewGen and the crew_names data pool.

const CrewGen = preload("res://scripts/crew/crew_gen.gd")
const CrewNames = preload("res://scripts/data/crew_names.gd")

const SKILLS := ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]
const HAIR_STYLES := ["short", "long", "braid", "bun", "shaved", "dreads", "topknot"]
const HATS := ["none", "bandana", "cap", "tricorn", "captain", "hood"]
const TRAITS := [
	"brave", "coward", "greedy", "loyal", "drunkard",
	"gambler", "superstitious", "mutineer", "religious", "surgeon_mate",
	"navigators_eye", "iron_constitution", "simpleton", "cutthroat", "homesick", "contractor"
]
const ARCHETYPES := [
	"deckhand", "gunner", "navigator", "carpenter", "cook", "surgeon",
	"bosun", "pilot", "fighter", "quartermaster", "stowaway", "foreman"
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

func _run() -> void:
	var names: Dictionary = CrewNames.new().get_defs()

	# Data pool hygiene: designed sizes and no duplicate entries.
	var male_pool: Array = names.get("male", [])
	var female_pool: Array = names.get("female", [])
	var surname_pool: Array = names.get("surname", [])
	var nickname_pool: Array = names.get("nickname", [])
	var pool_sizes_ok := male_pool.size() == 120 and female_pool.size() == 120 \
		and surname_pool.size() == 140 and nickname_pool.size() == 60
	ok(pool_sizes_ok, "crew_names pools have the designed sizes",
		"male=%d female=%d surname=%d nickname=%d" % [
			male_pool.size(), female_pool.size(), surname_pool.size(), nickname_pool.size()])
	var pools_unique := _all_unique(male_pool) and _all_unique(female_pool) \
		and _all_unique(surname_pool) and _all_unique(nickname_pool)
	ok(pools_unique, "crew_names pools contain no duplicates", "4 lists checked")

	# (a) + (b) + (c): 500 mixed members, schema, gender mix, look divergence.
	var gen := CrewGen.new(11)
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var schema_bad: int = 0
	var schema_first: String = ""
	var m_count: int = 0
	var f_count: int = 0
	var m_height: float = 0.0
	var f_height: float = 0.0
	var m_build: float = 0.0
	var f_build: float = 0.0
	var m_beard: float = 0.0
	var f_beard: float = 0.0
	var m_braid: int = 0
	var f_braid: int = 0
	var m_shaved: int = 0
	var f_shaved: int = 0
	var m_tricorn: int = 0
	var f_tricorn: int = 0
	var m_hood: int = 0
	var f_hood: int = 0
	for i in range(500):
		var member: Dictionary = gen.make(rng, ARCHETYPES[i % ARCHETYPES.size()])
		var err := _validate_member(member)
		if err != "":
			schema_bad += 1
			if schema_first == "":
				schema_first = "member %d: %s" % [i, err]
		if not member.has("look") or not (member["look"] is Dictionary):
			continue
		if not member.has("gender"):
			continue
		var look: Dictionary = member["look"]
		if member["gender"] == "f":
			f_count += 1
			f_height += float(look["height"])
			f_build += float(look["build"])
			f_beard += float(look["beard"])
			if look["hair_style"] == "braid":
				f_braid += 1
			if look["hair_style"] == "shaved":
				f_shaved += 1
			if look["hat"] == "tricorn":
				f_tricorn += 1
			if look["hat"] == "hood":
				f_hood += 1
		else:
			m_count += 1
			m_height += float(look["height"])
			m_build += float(look["build"])
			m_beard += float(look["beard"])
			if look["hair_style"] == "braid":
				m_braid += 1
			if look["hair_style"] == "shaved":
				m_shaved += 1
			if look["hat"] == "tricorn":
				m_tricorn += 1
			if look["hat"] == "hood":
				m_hood += 1

	ok(schema_bad == 0, "schema: 500 members fully valid", schema_first if schema_bad > 0 else "all 500")

	var ratio := float(f_count) / 500.0
	ok(f_count > 0 and m_count > 0 and ratio >= 0.4 and ratio <= 0.6,
		"gender mix roughly 40..60 percent", "f=%d m=%d (%.1f%% female)" % [f_count, m_count, ratio * 100.0])

	var male_height := m_height / maxf(float(m_count), 1.0)
	var female_height := f_height / maxf(float(f_count), 1.0)
	var male_build := m_build / maxf(float(m_count), 1.0)
	var female_build := f_build / maxf(float(f_count), 1.0)
	ok(male_height - female_height >= 0.04, "height distributions differ by gender",
		"male mean %.3f, female mean %.3f (delta %.3f)" % [male_height, female_height, male_height - female_height])
	ok(male_build - female_build >= 0.04, "build distributions differ by gender",
		"male mean %.3f, female mean %.3f (delta %.3f)" % [male_build, female_build, male_build - female_build])

	var male_beard := m_beard / maxf(float(m_count), 1.0)
	var female_beard := f_beard / maxf(float(f_count), 1.0)
	ok(male_beard - female_beard >= 0.15, "beard values differ by gender",
		"male mean %.3f, female mean %.3f" % [male_beard, female_beard])
	ok(f_braid > m_braid, "hair style distribution differs (braids skew female)",
		"female %d, male %d" % [f_braid, m_braid])
	ok(m_shaved > f_shaved, "hair style distribution differs (shaved skews male)",
		"male %d, female %d" % [m_shaved, f_shaved])
	ok(m_tricorn > f_tricorn, "hat distribution differs (tricorns skew male)",
		"male %d, female %d" % [m_tricorn, f_tricorn])
	ok(f_hood > m_hood, "hat distribution differs (hoods skew female)",
		"female %d, male %d" % [f_hood, m_hood])

	# (d): skills follow the archetype bias.
	var g_gen := CrewGen.new(21)
	var g_rng := RandomNumberGenerator.new()
	g_rng.seed = 9090
	var gun_gunner: float = 0.0
	var gun_cook: float = 0.0
	for i in range(100):
		var gunner: Dictionary = g_gen.make(g_rng, "gunner")
		gun_gunner += float(gunner["skills"]["gunner"])
		gun_cook += float(gunner["skills"]["cook"])
	var gun_gunner_mean := gun_gunner / 100.0
	var gun_cook_mean := gun_cook / 100.0
	ok(gun_gunner_mean > gun_cook_mean + 0.05, "gunners are gunner-biased",
		"gunner %.3f vs cook %.3f" % [gun_gunner_mean, gun_cook_mean])

	var c_gen := CrewGen.new(22)
	var c_rng := RandomNumberGenerator.new()
	c_rng.seed = 9191
	var cook_cook: float = 0.0
	var cook_gunner: float = 0.0
	for i in range(100):
		var cook: Dictionary = c_gen.make(c_rng, "cook")
		cook_cook += float(cook["skills"]["cook"])
		cook_gunner += float(cook["skills"]["gunner"])
	var cook_cook_mean := cook_cook / 100.0
	var cook_gunner_mean := cook_gunner / 100.0
	ok(cook_cook_mean > cook_gunner_mean + 0.05, "cooks are cook-biased",
		"cook %.3f vs gunner %.3f" % [cook_cook_mean, cook_gunner_mean])

	# Age bounds and the age penalty on stamina-based skills.
	var y_gen := CrewGen.new(23)
	var y_rng := RandomNumberGenerator.new()
	y_rng.seed = 3131
	var young_sum: float = 0.0
	var young_age_ok := true
	for i in range(200):
		var young: Dictionary = y_gen.make(y_rng, ARCHETYPES[i % ARCHETYPES.size()], {"age_min": 16, "age_max": 20})
		young_age_ok = young_age_ok and int(young["age"]) >= 16 and int(young["age"]) <= 20
		young_sum += (float(young["skills"]["sailor"]) + float(young["skills"]["carpenter"]) \
			+ float(young["skills"]["fighter"])) / 3.0
	var o_gen := CrewGen.new(24)
	var o_rng := RandomNumberGenerator.new()
	o_rng.seed = 3232
	var old_sum: float = 0.0
	var old_age_ok := true
	for i in range(200):
		var old: Dictionary = o_gen.make(o_rng, ARCHETYPES[i % ARCHETYPES.size()], {"age_min": 55, "age_max": 62})
		old_age_ok = old_age_ok and int(old["age"]) >= 55 and int(old["age"]) <= 62
		old_sum += (float(old["skills"]["sailor"]) + float(old["skills"]["carpenter"]) \
			+ float(old["skills"]["fighter"])) / 3.0
	var young_mean := young_sum / 200.0
	var old_mean := old_sum / 200.0
	ok(young_age_ok and old_age_ok, "opts age bounds are honoured", "16..20 and 55..62")
	ok(young_mean - old_mean >= 0.08, "age lowers stamina-based skills",
		"young mean %.3f vs old mean %.3f" % [young_mean, old_mean])

	# (e): unknown archetypes fall back to deckhand without error.
	var e_gen := CrewGen.new(31)
	var e_rng := RandomNumberGenerator.new()
	e_rng.seed = 5150
	var fallback: Dictionary = e_gen.make(e_rng, "pirate_king_of_everything")
	var fallback_err := _validate_member(fallback)
	ok(fallback_err == "" and fallback["archetype"] == "deckhand",
		"unknown archetype falls back to deckhand",
		fallback_err if fallback_err != "" else "archetype=" + String(fallback["archetype"]))
	var empty_fallback: Dictionary = e_gen.make(e_rng, "")
	ok(empty_fallback["archetype"] == "deckhand" and _validate_member(empty_fallback) == "",
		"empty archetype falls back to deckhand", String(empty_fallback["archetype"]))

	# (f): 1000 names, distinctness and pool provenance.
	var f_gen := CrewGen.new(41)
	var f_rng := RandomNumberGenerator.new()
	f_rng.seed = 1234
	var seen_names: Dictionary = {}
	var name_bad: int = 0
	var name_first: String = ""
	for i in range(1000):
		var named: Dictionary = f_gen.make(f_rng, ARCHETYPES[i % ARCHETYPES.size()])
		var member_name: String = String(named["name"])
		seen_names[member_name] = true
		if not _name_from_pools(member_name, String(named["gender"]), names):
			name_bad += 1
			if name_first == "":
				name_first = member_name
	ok(seen_names.size() >= 600, "1000 members give at least 600 distinct names",
		"%d distinct" % seen_names.size())
	ok(name_bad == 0, "all names assembled from the crew_names pools",
		name_first if name_bad > 0 else "1000/1000 from pools")

	# (g): determinism for the same seed.
	var a_gen := CrewGen.new(7)
	var a_rng := RandomNumberGenerator.new()
	a_rng.seed = 2024
	var run_a: Array = []
	for i in range(100):
		run_a.append(a_gen.make(a_rng, ARCHETYPES[i % ARCHETYPES.size()]))
	var b_gen := CrewGen.new(7)
	var b_rng := RandomNumberGenerator.new()
	b_rng.seed = 2024
	var run_b: Array = []
	for i in range(100):
		run_b.append(b_gen.make(b_rng, ARCHETYPES[i % ARCHETYPES.size()]))
	ok(var_to_str(run_a) == var_to_str(run_b), "same seed is deterministic for 100 members",
		"%d members compared" % run_a.size())

	# (h): opts gender 'f' yields only women.
	var h_gen := CrewGen.new(51)
	var h_rng := RandomNumberGenerator.new()
	h_rng.seed = 606
	var h_bad: int = 0
	for i in range(200):
		var woman: Dictionary = h_gen.make(h_rng, "deckhand", {"gender": "f"})
		if woman["gender"] != "f" or woman["look"]["gender"] != "f":
			h_bad += 1
	ok(h_bad == 0, "opts gender 'f' yields only female members", "%d bad of 200" % h_bad)

	# (i): crew_pool size and contents.
	var i_gen := CrewGen.new(61)
	var i_rng := RandomNumberGenerator.new()
	i_rng.seed = 707
	var pool: Array = i_gen.crew_pool(i_rng, "gunner", 13)
	var pool_ok := pool.size() == 13
	var pool_detail := "%d members" % pool.size()
	for member in pool:
		if _validate_member(member) != "" or member["archetype"] != "gunner":
			pool_ok = false
			pool_detail = "bad member in pool"
	ok(pool_ok, "crew_pool returns the requested count", pool_detail)
	ok(i_gen.crew_pool(i_rng, "gunner", 0).size() == 0, "crew_pool with count 0 returns empty", "0")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

func _is_number(value: Variant) -> bool:
	return value is float or value is int

func _all_unique(values: Array) -> bool:
	var seen: Dictionary = {}
	for value in values:
		if seen.has(value):
			return false
		seen[value] = true
	return true

func _is_hex(value: Variant) -> bool:
	if not (value is String):
		return false
	var text: String = value
	if text.length() != 7 or not text.begins_with("#"):
		return false
	for i in range(1, 7):
		var ch := text[i]
		if not ((ch >= "0" and ch <= "9") or (ch >= "a" and ch <= "f") or (ch >= "A" and ch <= "F")):
			return false
	return true

func _validate_member(value: Variant) -> String:
	if not (value is Dictionary):
		return "not a Dictionary"
	var member: Dictionary = value
	var required := [
		"id", "name", "gender", "age", "archetype", "skills", "look", "wage",
		"pay_mode", "share", "effort", "morale", "hunger", "thirst", "health",
		"loyalty", "station", "trait", "experience", "mutiny"
	]
	for key in required:
		if not member.has(key):
			return "missing key " + String(key)
	if not (member["id"] is String) or String(member["id"]) == "":
		return "bad id"
	if not (member["name"] is String) or String(member["name"]).strip_edges() == "":
		return "bad name"
	if not (member["gender"] is String) or not (["m", "f"].has(member["gender"])):
		return "bad gender"
	if not (member["age"] is int) or int(member["age"]) < 16 or int(member["age"]) > 62:
		return "bad age"
	if not (member["archetype"] is String) or String(member["archetype"]) == "":
		return "bad archetype"

	var skills: Variant = member["skills"]
	if not (skills is Dictionary):
		return "skills not a Dictionary"
	for skill_key in SKILLS:
		if not skills.has(skill_key):
			return "missing skill " + skill_key
		var skill_value: Variant = skills[skill_key]
		if not _is_number(skill_value) or float(skill_value) < 0.0 or float(skill_value) > 1.0:
			return "skill out of range: " + skill_key

	var look: Variant = member["look"]
	if not (look is Dictionary):
		return "look not a Dictionary"
	for look_key in ["gender", "skin", "hair", "hair_style", "beard", "hat", "shirt", "pants", "height", "build"]:
		if not look.has(look_key):
			return "look missing " + look_key
	if look["gender"] != member["gender"]:
		return "look.gender != gender"
	if not _is_hex(look["skin"]):
		return "bad skin hex"
	if not _is_hex(look["hair"]):
		return "bad hair hex"
	if not _is_hex(look["shirt"]):
		return "bad shirt hex"
	if not _is_hex(look["pants"]):
		return "bad pants hex"
	if not (look["hair_style"] is String) or not HAIR_STYLES.has(look["hair_style"]):
		return "bad hair_style"
	if not (look["hat"] is String) or not HATS.has(look["hat"]):
		return "bad hat"
	if not _is_number(look["beard"]) or float(look["beard"]) < 0.0 or float(look["beard"]) > 1.0:
		return "bad beard"
	if not _is_number(look["height"]) or float(look["height"]) < 0.88 or float(look["height"]) > 1.14:
		return "bad height"
	if not _is_number(look["build"]) or float(look["build"]) < 0.85 or float(look["build"]) > 1.2:
		return "bad build"

	for key in ["wage", "share", "effort", "morale", "hunger", "thirst", "health", "loyalty", "experience", "mutiny"]:
		if not _is_number(member[key]):
			return key + " not numeric"
	if float(member["wage"]) <= 0.0:
		return "wage <= 0"
	if not (member["pay_mode"] is String) or not (["wage", "share"].has(member["pay_mode"])):
		return "bad pay_mode"
	if member["pay_mode"] == "share":
		if float(member["share"]) < 0.01 - 0.0001 or float(member["share"]) > 0.06 + 0.0001:
			return "share out of range"
	elif absf(float(member["share"])) > 0.0001:
		return "wage mode with nonzero share"
	if float(member["effort"]) < 0.5 - 0.0001 or float(member["effort"]) > 1.0 + 0.0001:
		return "effort out of range"
	for key in ["morale", "hunger", "thirst", "health", "loyalty", "mutiny"]:
		var number := float(member[key])
		if number < -0.0001 or number > 1.0001:
			return key + " out of range"
	if absf(float(member["hunger"])) > 0.0001:
		return "hunger not 0"
	if absf(float(member["thirst"])) > 0.0001:
		return "thirst not 0"
	if absf(float(member["health"]) - 1.0) > 0.0001:
		return "health not 1"
	if not (member["station"] is String) or String(member["station"]) != "idle":
		return "station not idle"
	if not (member["trait"] is String) or not TRAITS.has(member["trait"]):
		return "bad trait"
	if absf(float(member["experience"])) > 0.0001:
		return "experience not 0"
	return ""

func _name_from_pools(member_name: String, gender: String, names: Dictionary) -> bool:
	var core := member_name
	var quote_start := core.find("\"")
	if quote_start != -1:
		var quote_end := core.find("\"", quote_start + 1)
		if quote_end == -1:
			return false
		var nickname := core.substr(quote_start + 1, quote_end - quote_start - 1)
		var nickname_pool: Array = names.get("nickname", [])
		if not nickname_pool.has(nickname):
			return false
		core = core.substr(0, quote_start) + " " + core.substr(quote_end + 1)
		while core.find("  ") != -1:
			core = core.replace("  ", " ")
		core = core.strip_edges()
	var space := core.find(" ")
	if space <= 0 or space >= core.length() - 1:
		return false
	var given := core.substr(0, space)
	var surname := core.substr(space + 1)
	var given_pool: Array = names.get("female" if gender == "f" else "male", [])
	var surname_pool: Array = names.get("surname", [])
	return given_pool.has(given) and surname_pool.has(surname)
