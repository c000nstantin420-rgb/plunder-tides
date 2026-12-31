extends RefCounted
## Tavern contract board. Section "contracts", keyed by contract id.
## kind: bounty | escort | smuggle | revenge | hunt
## progression: 0 for side work, 1..3 for the Saltmouth framework.
## The framework pays out three map fragments; the admiral hunt opens after all three.

func section() -> String:
	return "contracts"

func get_defs() -> Dictionary:
	return {
		"bounty_cutthroat_jack": {
			"id": "bounty_cutthroat_jack", "kind": "bounty",
			"title": "Cutthroat Jack's Head",
			"desc": "Jack took a press gang's boats and three men with them. The governor pays for the head, not the story.",
			"target": "npc_cutthroat_jack", "reward": 220, "wanted_delta": 4,
			"danger_min": 0.30, "progression": 0
		},
		"bounty_wrecker_crew": {
			"id": "bounty_wrecker_crew", "kind": "bounty",
			"title": "The Wreckers of Black Rock",
			"desc": "A crew lures ships onto the rocks and takes what washes up. Leave no lantern lit for them.",
			"target": "npc_wreckers", "reward": 340, "wanted_delta": 6,
			"danger_min": 0.45, "progression": 0
		},
		"bounty_ten_gun_brig": {
			"id": "bounty_ten_gun_brig", "kind": "bounty",
			"title": "A Brig With Ten Guns and No Flag",
			"desc": "She has taken four prizes and flies whatever colour suits the morning. Sink her and the sea lane is yours.",
			"target": "npc_brig_ten_guns", "reward": 460, "wanted_delta": 10,
			"danger_min": 0.60, "progression": 0
		},
		"escort_grain_flaggers": {
			"id": "escort_grain_flaggers", "kind": "escort",
			"title": "Grain Under a Pirated Flag",
			"desc": "Two grain hulks will not sail without a gun beside them, and the price of bread is already a mutiny waiting.",
			"target": "convoy_grain", "reward": 160, "wanted_delta": 0,
			"danger_min": 0.20, "progression": 0
		},
		"escort_silk_barge": {
			"id": "escort_silk_barge", "kind": "escort",
			"title": "Silk for the Governor's Wife",
			"desc": "A barge of silk and porcelain, a greedy customs officer and a very short route. Keep the officer alive; he pays better than the silk.",
			"target": "convoy_silk", "reward": 280, "wanted_delta": 2,
			"danger_min": 0.35, "progression": 0
		},
		"escort_missionaries": {
			"id": "escort_missionaries", "kind": "escort",
			"title": "A Chapel on the Next Headland",
			"desc": "Three missionaries, one hand cart of books and no ammunition. Some work is its own wage.",
			"target": "convoy_chapel", "reward": 90, "wanted_delta": -2,
			"danger_min": 0.10, "progression": 0
		},
		"smuggle_rum_run": {
			"id": "smuggle_rum_run", "kind": "smuggle",
			"title": "Rum Past the Excise Cutter",
			"desc": "Forty casks, one cutter, and a harbor master who has already decided to be elsewhere.",
			"target": "cargo_rum", "reward": 190, "wanted_delta": 8,
			"danger_min": 0.25, "progression": 0
		},
		"smuggle_powder_run": {
			"id": "smuggle_powder_run", "kind": "smuggle",
			"title": "Powder for the Rebellion",
			"desc": "The rebels pay in silver and promises. The powder must land before the truce does, or the promises go with it.",
			"target": "cargo_powder", "reward": 320, "wanted_delta": 12,
			"danger_min": 0.40, "progression": 0
		},
		"smuggle_ivory_crate": {
			"id": "smuggle_ivory_crate", "kind": "smuggle",
			"title": "Ivory Under a False Mark",
			"desc": "Crates marked as timber, heavy as sin. The customs men have been bribed for the wrong ship.",
			"target": "cargo_ivory", "reward": 260, "wanted_delta": 9,
			"danger_min": 0.30, "progression": 0
		},
		"revenge_bilge_rats": {
			"id": "revenge_bilge_rats", "kind": "revenge",
			"title": "Rats in the Bilge",
			"desc": "A ship's cook sold your crew to a press gang. The cook is now a harbourmaster, which is only a bigger rat.",
			"target": "npc_harbourmaster", "reward": 140, "wanted_delta": -4,
			"danger_min": 0.15, "progression": 0
		},
		"revenge_burned_crew": {
			"id": "revenge_burned_crew", "kind": "revenge",
			"title": "The Crew They Burned",
			"desc": "Captain Vale left your boat burning with the wounded still below. He now flies a commodore's pennant.",
			"target": "npc_captain_vale", "reward": 410, "wanted_delta": -8,
			"danger_min": 0.50, "progression": 0
		},
		"revenge_night_raid": {
			"id": "revenge_night_raid", "kind": "revenge",
			"title": "A Night Raid on the Customs House",
			"desc": "They took your prize and your share and hung the notice in the customs house. Take it back with the building.",
			"target": "npc_customs_house", "reward": 640, "wanted_delta": -10,
			"danger_min": 0.65, "progression": 0
		},
		"hunt_siren_reef": {
			"id": "hunt_siren_reef", "kind": "hunt",
			"title": "The Siren of the Kettle Reef",
			"desc": "Three ships have sailed into the kettle reef and none have sailed out. The singing stops when the crew is on the rocks.",
			"target": "siren_reef", "reward": 380, "wanted_delta": 3,
			"danger_min": 0.55, "progression": 0
		},
		"hunt_kraken_spawn": {
			"id": "hunt_kraken_spawn", "kind": "hunt",
			"title": "A Kraken Spawn in the Narrows",
			"desc": "Something young and hungry has taken the narrows and pulled two fishing boats under without a sound.",
			"target": "kraken_spawn", "reward": 520, "wanted_delta": 5,
			"danger_min": 0.70, "progression": 0
		},
		"saltmouth_fragment_1": {
			"id": "saltmouth_fragment_1", "kind": "hunt",
			"title": "The Empress of Saltmouth: The First Fragment",
			"desc": "Half a chart is held in the hand of a drowned priest. Bring it back whole and the course begins to make sense.",
			"target": "adria_wreck", "reward": 300, "wanted_delta": 6,
			"danger_min": 0.45, "progression": 1
		},
		"saltmouth_fragment_2": {
			"id": "saltmouth_fragment_2", "kind": "hunt",
			"title": "The Empress of Saltmouth: The Second Fragment",
			"desc": "The second piece lies in a siren's cave with the first still dry inside a sealed chest.",
			"target": "adria_wreck", "reward": 420, "wanted_delta": 10,
			"danger_min": 0.60, "progression": 2
		},
		"saltmouth_fragment_3": {
			"id": "saltmouth_fragment_3", "kind": "hunt",
			"title": "The Empress of Saltmouth: The Third Fragment",
			"desc": "The last fragment is nailed inside the flagship's broken rudder post, where the sea has been guarding it for years.",
			"target": "adria_wreck", "reward": 600, "wanted_delta": 18,
			"danger_min": 0.72, "progression": 3
		},
		"saltmouth_admiral": {
			"id": "saltmouth_admiral", "kind": "hunt",
			"title": "The Empress of Saltmouth: The Admiral's Hunt",
			"desc": "With the three fragments read, the admiral's flag is marked on the water. Sink it and the sea is yours for a season.",
			"target": "admiral_fleet", "reward": 900, "wanted_delta": 30,
			"danger_min": 0.80, "progression": 3
		}
	}
