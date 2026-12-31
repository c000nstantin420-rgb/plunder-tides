extends RefCounted
## Personal gear, melee weapons and legendary relics. Section "items", keyed by item id.
## kind: weapon | melee_tool | armor | gear | consumable | legendary
## Legendary items carry "legendary": true and a "perk" string consumed by the game layer.

func section() -> String:
	return "items"

func get_defs() -> Dictionary:
	return {
		"cutlass": {
			"id": "cutlass", "name": "Cutlass", "kind": "weapon",
			"cost": 45, "attack": 0.18, "defense": 0.04, "range": 1.6, "weight": 1.1,
			"rarity": "common",
			"desc": "Short, heavy and honest about its work; the blade every boarding party argues over."
		},
		"boarding_axe": {
			"id": "boarding_axe", "name": "Boarding Axe", "kind": "weapon",
			"cost": 90, "attack": 0.28, "defense": 0.02, "range": 1.4, "weight": 2.2,
			"rarity": "masterwork",
			"desc": "Half tool, half argument. It opens a door, a hammock or a man."
		},
		"boarding_pike": {
			"id": "boarding_pike", "name": "Boarding Pike", "kind": "weapon",
			"cost": 130, "attack": 0.24, "defense": 0.08, "range": 2.8, "weight": 2.6,
			"rarity": "fine",
			"desc": "Long enough to keep a cutlass at the wrong end of the deck."
		},
		"pistol": {
			"id": "pistol", "name": "Flintlock Pistol", "kind": "weapon",
			"cost": 140, "attack": 0.32, "defense": 0.0, "range": 22.0, "weight": 1.0,
			"rarity": "fine",
			"desc": "One shot, one chance, then it is a club with a louder memory."
		},
		"grapnel": {
			"id": "grapnel", "name": "Grapnel and Line", "kind": "gear",
			"cost": 80, "attack": 0.02, "defense": 0.0, "range": 18.0, "weight": 3.0,
			"rarity": "fine",
			"desc": "Iron fingers on a rope; without it a sea boarding is only drowning with style."
		},
		"smoke_bomb": {
			"id": "smoke_bomb", "name": "Smoke Bomb", "kind": "consumable",
			"cost": 110, "attack": 0.0, "defense": 0.15, "range": 6.0, "weight": 0.6,
			"rarity": "fine",
			"desc": "A pot of pitch and saltpetre. The crew that leaves last is the one with the lantern."
		},
		"shovel": {
			"id": "shovel", "name": "Shovel", "kind": "melee_tool",
			"cost": 12, "attack": 0.06, "defense": 0.02, "range": 1.8, "weight": 2.4,
			"rarity": "common",
			"desc": "A good shovel finds what charts forget."
		},
		"lantern": {
			"id": "lantern", "name": "Ship Lantern", "kind": "gear",
			"cost": 24, "attack": 0.0, "defense": 0.0, "range": 12.0, "weight": 1.2,
			"rarity": "common",
			"desc": "Oil, wick and a brave pane of glass. Ruins are only dark until someone brings a light."
		},
		"medicine": {
			"id": "medicine", "name": "Surgeon's Kit", "kind": "consumable",
			"cost": 55, "attack": 0.0, "defense": 0.0, "range": 0.0, "weight": 0.3,
			"rarity": "common",
			"desc": "Lint, thread, laudanum and a saw that has been sharpened more than once."
		},
		"liniment": {
			"id": "liniment", "name": "Liniment", "kind": "consumable",
			"cost": 8, "attack": 0.0, "defense": 0.0, "range": 0.0, "weight": 0.2,
			"rarity": "common",
			"desc": "Stinging rub for a crew that must stand watch with a cracked rib."
		},
		"spyglass": {
			"id": "spyglass", "name": "Brass Spyglass", "kind": "gear",
			"cost": 160, "attack": 0.0, "defense": 0.0, "range": 600.0, "weight": 0.5,
			"rarity": "fine",
			"desc": "A tube that turns a sail into a name, and a name into a purse."
		},
		"chart_case": {
			"id": "chart_case", "name": "Chart Case", "kind": "gear",
			"cost": 95, "attack": 0.0, "defense": 0.0, "range": 0.0, "weight": 0.4,
			"rarity": "common",
			"desc": "Keeps a chart dry and secret, which is more than most crews manage."
		},
		"rope": {
			"id": "rope", "name": "Coil of Hemp", "kind": "gear",
			"cost": 10, "attack": 0.0, "defense": 0.0, "range": 0.0, "weight": 4.0,
			"rarity": "common",
			"desc": "Hemp in the right place is a ladder, a leash and a last resort."
		},
		"leather_jack": {
			"id": "leather_jack", "name": "Leather Jack", "kind": "armor",
			"cost": 150, "attack": 0.0, "defense": 0.18, "range": 0.0, "weight": 4.2,
			"rarity": "fine",
			"desc": "Boiled leather over the ribs; it will not stop a ball, but it will stop a bayonet thrust."
		},
		"buckler": {
			"id": "buckler", "name": "Steel Buckler", "kind": "armor",
			"cost": 110, "attack": 0.03, "defense": 0.08, "range": 0.0, "weight": 2.5,
			"rarity": "common",
			"desc": "A small steel dish. Good for a blade, useless for a cannonball."
		},
		"wooden_leg": {
			"id": "wooden_leg", "name": "Wooden Leg", "kind": "gear",
			"cost": 220, "attack": 0.0, "defense": 0.05, "range": 0.0, "weight": 1.4,
			"rarity": "common",
			"desc": "A shipwright's peg, fitted by a surgeon with strong hands and no bedside manner."
		},
		"hook_hand": {
			"id": "hook_hand", "name": "Hook Hand", "kind": "gear",
			"cost": 260, "attack": 0.12, "defense": 0.0, "range": 1.2, "weight": 0.9,
			"rarity": "masterwork",
			"desc": "A hook in place of a hand; a grapple is easier, a handshake is not."
		},
		"glass_eye": {
			"id": "glass_eye", "name": "Glass Eye", "kind": "gear",
			"cost": 180, "attack": 0.0, "defense": 0.0, "range": 240.0, "weight": 0.1,
			"rarity": "fine",
			"desc": "A dead Dutchman's eye in a living socket. It sees better than it should."
		},
		"license": {
			"id": "license", "name": "Rum License", "kind": "gear",
			"cost": 120, "attack": 0.0, "defense": 0.0, "range": 0.0, "weight": 0.1,
			"rarity": "fine",
			"desc": "A governor's stamp saying your rum is legal, for one port and one season."
		},
		"crown_of_tides": {
			"id": "crown_of_tides", "name": "Crown of Tides", "kind": "legendary",
			"cost": 6000, "attack": 0.10, "defense": 0.20, "range": 30.0, "weight": 1.8,
			"rarity": "legendary", "legendary": true,
			"perk": "contraband_price_bonus 0.15; siren ward",
			"desc": "A siren queen's crown, salt-worn and cold. The sea itself seems to bargain for it."
		},
		"kraken_eye": {
			"id": "kraken_eye", "name": "Kraken Eye", "kind": "legendary",
			"cost": 7500, "attack": 0.05, "defense": 0.15, "range": 40.0, "weight": 0.3,
			"rarity": "legendary", "legendary": true,
			"perk": "monsters_ignore_ship 60.0 once per day",
			"desc": "A gouged-out kraken eye that still sees. Once a day the monsters lose interest in your ship."
		},
		"adria_wrath": {
			"id": "adria_wrath", "name": "Adria's Wrath", "kind": "legendary",
			"cost": 9000, "attack": 0.0, "defense": 0.0, "range": 320.0, "weight": 950.0,
			"rarity": "legendary", "legendary": true,
			"perk": "cannon_damage_bonus 0.25; cannon_reload_bonus -0.15",
			"desc": "The Empress's own 32-pounder, raised from the flagship's wreck. It never leaves the muzzle true."
		}
	}
