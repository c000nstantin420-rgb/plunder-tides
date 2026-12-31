extends RefCounted
## Navy escalation tiers. Section "navy_tiers", keyed by tier id.
## wanted_min is the wanted level (0..100) at which the tier activates.
## "ships" holds ship ids from ships.gd, "count" how many hulls a patrol spawns.

func section() -> String:
	return "navy_tiers"

func get_defs() -> Dictionary:
	return {
		"watch": {
			"id": "watch", "wanted_min": 20.0,
			"ships": ["naval_cutter"],
			"count": 1, "label": "Coast Watch", "reward": 60
		},
		"cutter_patrol": {
			"id": "cutter_patrol", "wanted_min": 45.0,
			"ships": ["naval_cutter", "naval_cutter"],
			"count": 2, "label": "Cutter Patrol", "reward": 130
		},
		"hunter_fleet": {
			"id": "hunter_fleet", "wanted_min": 60.0,
			"ships": ["naval_cutter", "naval_frigate"],
			"count": 3, "label": "Hunter Fleet", "reward": 400
		},
		"squadron": {
			"id": "squadron", "wanted_min": 80.0,
			"ships": ["naval_frigate", "naval_frigate", "brig_a"],
			"count": 4, "label": "Battle Squadron", "reward": 850
		},
		"admiral": {
			"id": "admiral", "wanted_min": 100.0,
			"ships": ["line_a", "naval_frigate", "frigate_a"],
			"count": 5, "label": "Admiral's Fleet", "reward": 2000
		}
	}
