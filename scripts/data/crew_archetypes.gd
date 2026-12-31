extends RefCounted
## Crew archetype definitions. Section "crew_archetypes", keyed by archetype id.
## Skills are 0..1 for sailor, gunner, carpenter, fighter, cook, charisma. Wage 4..24 gold/day.

func section() -> String:
	return "crew_archetypes"

func get_defs() -> Dictionary:
	return {
		"deckhand": {
			"id": "deckhand", "name": "Deckhand", "wage": 6.0,
			"skills": {"sailor": 0.5, "gunner": 0.1, "carpenter": 0.2, "fighter": 0.3, "cook": 0.1, "charisma": 0.2},
			"desc": "Hauls rope, swabs decks and learns the sea one rope at a time."
		},
		"gunner": {
			"id": "gunner", "name": "Gunner", "wage": 14.0,
			"skills": {"sailor": 0.3, "gunner": 0.75, "carpenter": 0.2, "fighter": 0.4, "cook": 0.1, "charisma": 0.2},
			"desc": "Knows the powder charge, the elevation and the sound of a dry barrel."
		},
		"navigator": {
			"id": "navigator", "name": "Navigator", "wage": 16.0,
			"skills": {"sailor": 0.6, "gunner": 0.2, "carpenter": 0.1, "fighter": 0.2, "cook": 0.1, "charisma": 0.4},
			"desc": "Reads the lead, the stars and the chart; worth a crew's wages on a foggy coast."
		},
		"carpenter": {
			"id": "carpenter", "name": "Carpenter", "wage": 12.0,
			"skills": {"sailor": 0.4, "gunner": 0.1, "carpenter": 0.78, "fighter": 0.35, "cook": 0.1, "charisma": 0.2},
			"desc": "Oakum, mallet and a plug for every hole; the reason a ship survives a broadside."
		},
		"cook": {
			"id": "cook", "name": "Cook", "wage": 8.0,
			"skills": {"sailor": 0.3, "gunner": 0.1, "carpenter": 0.15, "fighter": 0.25, "cook": 0.75, "charisma": 0.4},
			"desc": "Turns salt pork and hard biscuit into something the crew will still eat."
		},
		"surgeon": {
			"id": "surgeon", "name": "Surgeon", "wage": 18.0,
			"skills": {"sailor": 0.2, "gunner": 0.1, "carpenter": 0.1, "fighter": 0.2, "cook": 0.3, "charisma": 0.5},
			"desc": "Saw, needle and rum; keeps wounded men alive who would otherwise be buried."
		},
		"bosun": {
			"id": "bosun", "name": "Bosun", "wage": 13.0,
			"skills": {"sailor": 0.7, "gunner": 0.3, "carpenter": 0.35, "fighter": 0.6, "cook": 0.1, "charisma": 0.45},
			"desc": "Boatswain's mate who makes the deck work, loudly and on time."
		},
		"pilot": {
			"id": "pilot", "name": "Pilot", "wage": 17.0,
			"skills": {"sailor": 0.72, "gunner": 0.2, "carpenter": 0.15, "fighter": 0.3, "cook": 0.1, "charisma": 0.3},
			"desc": "Knows every bar, reef and channel within a day's sail of his home port."
		},
		"fighter": {
			"id": "fighter", "name": "Fighter", "wage": 11.0,
			"skills": {"sailor": 0.35, "gunner": 0.25, "carpenter": 0.15, "fighter": 0.8, "cook": 0.1, "charisma": 0.2},
			"desc": "Cutlass and boarding pike; first over the rail and last off it."
		},
		"quartermaster": {
			"id": "quartermaster", "name": "Quartermaster", "wage": 20.0,
			"skills": {"sailor": 0.45, "gunner": 0.3, "carpenter": 0.2, "fighter": 0.5, "cook": 0.2, "charisma": 0.72},
			"desc": "Keeps the stores honest and the shares fair, which keeps the crew quiet."
		},
		"stowaway": {
			"id": "stowaway", "name": "Stowaway", "wage": 4.0,
			"skills": {"sailor": 0.25, "gunner": 0.15, "carpenter": 0.15, "fighter": 0.3, "cook": 0.2, "charisma": 0.25},
			"desc": "Found behind the casks with no papers; cheap, hungry and oddly lucky."
		},
		"foreman": {
			"id": "foreman", "name": "Foreman", "wage": 24.0,
			"skills": {"sailor": 0.5, "gunner": 0.35, "carpenter": 0.6, "fighter": 0.55, "cook": 0.2, "charisma": 0.68},
			"desc": "Runs a dock gang and a gun crew with the same flat voice; expensive and worth it."
		}
	}
