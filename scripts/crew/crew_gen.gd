extends RefCounted
const TraitDefs = preload("res://scripts/data/traits.gd")
## Procedural pirate crew members for Plunder Tides.
##
## Pure leaf module: no autoloads, no class_name. Everything is driven by the
## RandomNumberGenerator passed into make(), so the same seed yields the same
## crew. Archetype base values come from scripts/data/crew_archetypes.gd when
## that file is available; the built-in table is a validated fallback so the
## generator also works before the data wave has landed.
##
## M versus F is deliberately visible in the look data: height/build ranges,
## hair-style weights, beard values and hat weights all differ per gender.

const Names = preload("res://scripts/data/crew_names.gd")
const ArchetypeData = preload("res://scripts/data/crew_archetypes.gd")

const SKILL_KEYS := ["sailor", "gunner", "carpenter", "fighter", "cook", "charisma"]
const STAMINA_SKILLS := ["sailor", "carpenter", "fighter"]
const TRAITS := [
	"brave", "coward", "greedy", "loyal", "drunkard",
	"gambler", "superstitious", "mutineer", "religious", "surgeon_mate",
	"navigators_eye", "iron_constitution", "simpleton", "cutthroat", "homesick", "contractor"
]
const HAIR_STYLES := ["short", "long", "braid", "bun", "shaved", "dreads", "topknot"]
const HATS := ["none", "bandana", "cap", "tricorn", "captain", "hood"]

const SKIN_TONES := [
	"#f1c9a5", "#e8b48c", "#d9a074", "#c8946a",
	"#b07a50", "#8d5a3b", "#6b4226", "#4a2c18"
]
const HAIR_COLOURS := [
	"#1c1410", "#2b1d12", "#3a2418", "#4a2f1d", "#5c3a21",
	"#7a5230", "#a8763e", "#c9a05a", "#8a8a8a"
]
const HAIR_COLOUR_WEIGHTS := [26.0, 24.0, 18.0, 10.0, 8.0, 6.0, 4.0, 2.0, 2.0]
const SHIRTS := [
	"#7a3b2e", "#5d6b4a", "#3f5a6b", "#6b5a3f", "#4a3f5a",
	"#8a6b3a", "#6b2f3a", "#2f4a4a", "#8a7a5a", "#5a4a3a"
]
const PANTS := ["#2b2b2b", "#3a3228", "#2f3a44", "#4a3a2a", "#353535", "#2a3328"]

# Hair-style weights: women braid/bun/long, men short/shaved/long.
const HAIR_M := ["short", "long", "braid", "bun", "shaved", "dreads", "topknot"]
const HAIR_M_W := [34.0, 18.0, 4.0, 6.0, 22.0, 8.0, 8.0]
const HAIR_F := ["braid", "bun", "long", "short", "shaved", "dreads", "topknot"]
const HAIR_F_W := [30.0, 24.0, 24.0, 6.0, 1.0, 9.0, 6.0]

# Hat weights: bandanas dominate on deck, tricorns skew male, hoods skew female.
const HAT_M := ["none", "bandana", "cap", "tricorn", "captain", "hood"]
const HAT_M_W := [22.0, 30.0, 20.0, 20.0, 2.0, 6.0]
const HAT_F := ["none", "bandana", "cap", "tricorn", "captain", "hood"]
const HAT_F_W := [20.0, 40.0, 8.0, 8.0, 2.0, 22.0]

var _id_counter: int = 1
var _names: Dictionary = {}
var _archetypes: Dictionary = {}

func _init(p_seed: int = 1) -> void:
	# Seed-offset id block keeps tavern pools from different seeds apart.
	_id_counter = abs(p_seed) % 1000
	var name_defs: Variant = Names.new().get_defs()
	if name_defs is Dictionary:
		_names = name_defs

func make(rng: RandomNumberGenerator, archetype_id: String, opts: Dictionary = {}) -> Dictionary:
	var archetypes := _get_archetypes()
	var key := archetype_id.strip_edges().to_lower()
	var archetype: Dictionary = archetypes["deckhand"]
	if archetypes.has(key):
		archetype = archetypes[key]
	else:
		key = "deckhand"

	var gender := "m"
	var forced_gender: Variant = opts.get("gender", "")
	if forced_gender == "m" or forced_gender == "f":
		gender = String(forced_gender)
	elif rng.randf() < 0.5:
		gender = "f"
	var female := gender == "f"

	var age_min: int = clampi(int(opts.get("age_min", 16)), 16, 62)
	var age_max: int = clampi(int(opts.get("age_max", 62)), 16, 62)
	if age_max < age_min:
		age_max = age_min
	var age: int = rng.randi_range(age_min, age_max)

	var member_trait: String = String(TRAITS[rng.randi_range(0, TRAITS.size() - 1)])

	var look := random_look(rng, gender)
	var member_name := random_name(rng, gender)

	# Skills: archetype base +-0.25 jitter, stamina skills sag with age.
	var boost: float = clampf(float(opts.get("skill_boost", 0.0)), 0.0, 0.5)
	var base_skills: Dictionary = archetype["skills"]
	var age_penalty: float = clampf((float(age) - 40.0) / 22.0, 0.0, 1.0) * 0.18
	var skills: Dictionary = {}
	var power: float = 0.0
	for skill_key in SKILL_KEYS:
		var value: float = float(base_skills[skill_key]) + rng.randf_range(-0.25, 0.25) + boost
		if STAMINA_SKILLS.has(skill_key):
			value -= age_penalty
		value = clampf(value, 0.0, 1.0)
		skills[skill_key] = value
		power += value
	power /= float(SKILL_KEYS.size())

	# Wage follows the archetype, scaled 0.7..1.3 by overall skill.
	var wage: float = snappedf(float(archetype["wage"]) * clampf(0.55 + power * 1.1, 0.7, 1.3), 0.1)

	var pay_mode := "wage"
	var forced_pay: Variant = opts.get("pay_mode", "")
	if forced_pay == "wage" or forced_pay == "share":
		pay_mode = String(forced_pay)
	elif rng.randf() < 0.3:
		pay_mode = "share"
	var share := 0.0
	if pay_mode == "share":
		share = snappedf(rng.randf_range(0.01, 0.06), 0.001)

	var loyalty_min: float = clampf(float(opts.get("loyalty_min", 0.0)), 0.0, 1.0)
	var loyalty: float = rng.randf_range(0.15, 0.95)
	var morale: float = rng.randf_range(0.45, 0.9)
	match member_trait:
		"drunkard":
			morale -= 0.10
		"cutthroat":
			loyalty -= 0.08
		"coward":
			morale -= 0.08
		"mutineer":
			loyalty -= 0.18
			morale -= 0.05
	morale += TraitDefs.weight(member_trait, "morale")
	loyalty -= maxf(0.0, TraitDefs.weight(member_trait, "mutiny")) * 0.35
	if pay_mode == "share":
		loyalty += 0.08
	loyalty = clampf(maxf(loyalty, loyalty_min), 0.0, 1.0)
	morale = clampf(morale, 0.0, 1.0)

	var effort: float = rng.randf_range(0.5, 1.0)
	effort += TraitDefs.weight(member_trait, "discipline") * 0.12
	effort = clampf(effort, 0.5, 1.0)

	var mutiny: float = clampf(
		(1.0 - loyalty) * 0.65 + (1.0 - morale) * 0.25 + (0.12 if member_trait == "mutineer" else 0.0),
		0.0, 1.0)

	var member_id := "c_%04d" % _id_counter
	_id_counter += 1

	return {
		"id": member_id,
		"name": member_name,
		"gender": gender,
		"age": age,
		"archetype": key,
		"skills": skills,
		"look": look,
		"wage": wage,
		"pay_mode": pay_mode,
		"share": share,
		"effort": effort,
		"morale": morale,
		"hunger": 0.0,
		"thirst": 0.0,
		"health": 1.0,
		"loyalty": loyalty,
		"station": "idle",
		"trait": member_trait,
		"experience": 0.0,
		"mutiny": mutiny
	}

func random_look(rng: RandomNumberGenerator, gender: String) -> Dictionary:
	var female := gender == "f"
	var skin: String = String(SKIN_TONES[rng.randi_range(0, SKIN_TONES.size() - 1)])
	var hair_colour: String = _pick_weighted(rng, HAIR_COLOURS, HAIR_COLOUR_WEIGHTS)
	var hair_style: String
	var hat: String
	var height: float
	var build: float
	var beard: float = 0.0
	if female:
		hair_style = _pick_weighted(rng, HAIR_F, HAIR_F_W)
		hat = _pick_weighted(rng, HAT_F, HAT_F_W)
		height = rng.randf_range(0.88, 1.035)
		build = rng.randf_range(0.85, 1.07)
		if rng.randf() < 0.02:
			beard = rng.randf_range(0.02, 0.08)
	else:
		hair_style = _pick_weighted(rng, HAIR_M, HAIR_M_W)
		hat = _pick_weighted(rng, HAT_M, HAT_M_W)
		height = rng.randf_range(0.97, 1.14)
		build = rng.randf_range(0.97, 1.2)
		if rng.randf() < 0.62:
			beard = rng.randf_range(0.15, 1.0)
	var shirt: String = String(SHIRTS[rng.randi_range(0, SHIRTS.size() - 1)])
	var pants: String = String(PANTS[rng.randi_range(0, PANTS.size() - 1)])
	return {
		"gender": "f" if female else "m",
		"skin": skin,
		"hair": hair_colour,
		"hair_style": hair_style,
		"beard": beard,
		"hat": hat,
		"shirt": shirt,
		"pants": pants,
		"height": height,
		"build": build
	}

func random_name(rng: RandomNumberGenerator, gender: String) -> String:
	var female := gender == "f"
	var given_pool: Array = _names.get("female" if female else "male", [])
	var surname_pool: Array = _names.get("surname", [])
	var nickname_pool: Array = _names.get("nickname", [])
	if given_pool.is_empty() or surname_pool.is_empty():
		return "Nameless Sailor"
	var given: String = String(given_pool[rng.randi_range(0, given_pool.size() - 1)])
	var surname: String = String(surname_pool[rng.randi_range(0, surname_pool.size() - 1)])
	var member_name := given + " " + surname
	if not nickname_pool.is_empty() and rng.randf() < 0.18:
		var nickname: String = String(nickname_pool[rng.randi_range(0, nickname_pool.size() - 1)])
		member_name = given + " \"" + nickname + "\" " + surname
	return member_name

func crew_pool(rng: RandomNumberGenerator, archetype_id: String, count: int) -> Array:
	var pool: Array = []
	var n: int = maxi(count, 0)
	for i in range(n):
		pool.append(make(rng, archetype_id))
	return pool

func _get_archetypes() -> Dictionary:
	if not _archetypes.is_empty():
		return _archetypes
	var merged := _fallback_archetypes()
	var instance: RefCounted = ArchetypeData.new()
	if instance != null and instance.has_method("get_defs"):
		var defs: Variant = instance.get_defs()
		if defs is Dictionary:
			for def_key in defs.keys():
				var definition: Variant = defs[def_key]
				if definition is Dictionary and _valid_archetype(definition):
					merged[String(def_key)] = definition
	_archetypes = merged
	return _archetypes

func _valid_archetype(definition: Dictionary) -> bool:
	if not definition.has("skills") or not (definition["skills"] is Dictionary):
		return false
	var skills: Dictionary = definition["skills"]
	for skill_key in SKILL_KEYS:
		if not skills.has(skill_key):
			return false
		var value: Variant = skills[skill_key]
		if not (value is float or value is int):
			return false
	if not definition.has("wage"):
		return false
	var wage: Variant = definition["wage"]
	return (wage is float or wage is int) and float(wage) > 0.0

func _fallback_archetypes() -> Dictionary:
	return {
		"deckhand": {
			"id": "deckhand", "name": "Deckhand", "wage": 6.0,
			"skills": {"sailor": 0.5, "gunner": 0.1, "carpenter": 0.2, "fighter": 0.3, "cook": 0.1, "charisma": 0.2}
		},
		"gunner": {
			"id": "gunner", "name": "Gunner", "wage": 12.0,
			"skills": {"sailor": 0.35, "gunner": 0.8, "carpenter": 0.15, "fighter": 0.35, "cook": 0.05, "charisma": 0.15}
		},
		"navigator": {
			"id": "navigator", "name": "Navigator", "wage": 16.0,
			"skills": {"sailor": 0.8, "gunner": 0.15, "carpenter": 0.2, "fighter": 0.15, "cook": 0.1, "charisma": 0.4}
		},
		"carpenter": {
			"id": "carpenter", "name": "Carpenter", "wage": 14.0,
			"skills": {"sailor": 0.4, "gunner": 0.1, "carpenter": 0.85, "fighter": 0.25, "cook": 0.1, "charisma": 0.2}
		},
		"cook": {
			"id": "cook", "name": "Cook", "wage": 8.0,
			"skills": {"sailor": 0.15, "gunner": 0.05, "carpenter": 0.05, "fighter": 0.15, "cook": 0.85, "charisma": 0.4}
		},
		"surgeon": {
			"id": "surgeon", "name": "Surgeon", "wage": 20.0,
			"skills": {"sailor": 0.2, "gunner": 0.05, "carpenter": 0.15, "fighter": 0.1, "cook": 0.2, "charisma": 0.55}
		},
		"bosun": {
			"id": "bosun", "name": "Bosun", "wage": 15.0,
			"skills": {"sailor": 0.75, "gunner": 0.3, "carpenter": 0.35, "fighter": 0.5, "cook": 0.1, "charisma": 0.55}
		},
		"pilot": {
			"id": "pilot", "name": "Pilot", "wage": 18.0,
			"skills": {"sailor": 0.9, "gunner": 0.2, "carpenter": 0.25, "fighter": 0.2, "cook": 0.1, "charisma": 0.3}
		},
		"fighter": {
			"id": "fighter", "name": "Fighter", "wage": 11.0,
			"skills": {"sailor": 0.25, "gunner": 0.4, "carpenter": 0.1, "fighter": 0.85, "cook": 0.05, "charisma": 0.3}
		},
		"quartermaster": {
			"id": "quartermaster", "name": "Quartermaster", "wage": 13.0,
			"skills": {"sailor": 0.5, "gunner": 0.35, "carpenter": 0.2, "fighter": 0.4, "cook": 0.15, "charisma": 0.7}
		},
		"stowaway": {
			"id": "stowaway", "name": "Stowaway", "wage": 4.0,
			"skills": {"sailor": 0.15, "gunner": 0.05, "carpenter": 0.05, "fighter": 0.2, "cook": 0.1, "charisma": 0.25}
		},
		"foreman": {
			"id": "foreman", "name": "Foreman", "wage": 10.0,
			"skills": {"sailor": 0.3, "gunner": 0.2, "carpenter": 0.5, "fighter": 0.35, "cook": 0.1, "charisma": 0.45}
		}
	}

func _pick_weighted(rng: RandomNumberGenerator, values: Array, weights: Array) -> String:
	var total: float = 0.0
	for weight in weights:
		total += float(weight)
	var roll: float = rng.randf() * total
	var acc: float = 0.0
	for i in range(values.size()):
		acc += float(weights[i])
		if roll < acc:
			return String(values[i])
	return String(values[values.size() - 1])
