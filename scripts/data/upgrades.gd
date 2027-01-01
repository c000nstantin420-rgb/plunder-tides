extends RefCounted
## Ship and crew upgrade definitions. Section "upgrades", keyed by upgrade id.
## "applies" is one of ship | ship_cannon | crew. "effect" is a plain dict of
## stat deltas: positive adds, negative subtracts (reload/spread/wage are reductions).
## "tier_max" is the highest ship tier the upgrade can be fitted to.

func section() -> String:
	return "upgrades"

func get_defs() -> Dictionary:
	return {
		"hull_reinforce": {
			"id": "hull_reinforce", "name": "Reinforced Hull", "cost": 180,
			"applies": "ship", "effect": {"hull": 30.0}, "tier_max": 3,
			"desc": "Extra oak planking and iron straps below the gunwale."
		},
		"oak_frames": {
			"id": "oak_frames", "name": "Oak Frames", "cost": 420,
			"applies": "ship", "effect": {"hull": 70.0}, "tier_max": 5,
			"desc": "Ribs cut from seasoned oak; the hull shrugs off heavier shot."
		},
		"racing_rig": {
			"id": "racing_rig", "name": "Racing Rig", "cost": 260,
			"applies": "ship", "effect": {"speed": 0.5, "sail": 0.08}, "tier_max": 4,
			"desc": "Taller masts and lighter running rigging, at the cost of a hand or two."
		},
		"copper_sheathing": {
			"id": "copper_sheathing", "name": "Copper Sheathing", "cost": 340,
			"applies": "ship", "effect": {"speed": 0.2, "leak_resist": 0.2}, "tier_max": 5,
			"desc": "Copper plates keep the worm out and add a knot to the hull."
		},
		"deep_hold": {
			"id": "deep_hold", "name": "Deep Hold", "cost": 300,
			"applies": "ship", "effect": {"cargo": 8}, "tier_max": 6,
			"desc": "Re-stowed ballast and new racks; eight more slots in the hold."
		},
		"berth_deck": {
			"id": "berth_deck", "name": "Extra Berths", "cost": 280,
			"applies": "ship", "effect": {"crew_max": 4}, "tier_max": 4,
			"desc": "Hammocks slung between the guns for four more hands."
		},
		"gun_deck": {
			"id": "gun_deck", "name": "Gun Deck", "cost": 520,
			"applies": "ship", "effect": {"cannon_slots": 2}, "tier_max": 5,
			"desc": "Cut new ports and shift the bulkheads; room for two more guns a side."
		},
		"bilge_pumps": {
			"id": "bilge_pumps", "name": "Bilge Pumps", "cost": 240,
			"applies": "ship", "effect": {"pump": 0.2}, "tier_max": 6,
			"desc": "Two chain pumps and a proper well; the crew keeps the water down."
		},
		"boarding_net": {
			"id": "boarding_net", "name": "Boarding Nets", "cost": 210,
			"applies": "ship", "effect": {"board_bonus": 0.15}, "tier_max": 4,
			"desc": "Nets over the rail, spikes on the yards; borders come aboard shorter."
		},
		"master_carpenter": {
			"id": "master_carpenter", "name": "Master Carpenter", "cost": 320,
			"applies": "ship", "effect": {"repair": 0.25}, "tier_max": 6,
			"desc": "A steady man with a mallet who patches leaks while the shot flies."
		},
		"powder_kegs": {
			"id": "powder_kegs", "name": "Powder Kegs", "cost": 220,
			"applies": "ship_cannon", "effect": {"damage": 2.5}, "tier_max": 4,
			"desc": "Corned powder packed tight; every shot lands a little harder."
		},
		"quick_drill": {
			"id": "quick_drill", "name": "Quick Drill", "cost": 340,
			"applies": "ship_cannon", "effect": {"reload": -0.5}, "tier_max": 5,
			"desc": "Sponging, ramming and priming practised until the gun crew moves as one."
		},
		"long_barrels": {
			"id": "long_barrels", "name": "Long Barrels", "cost": 300,
			"applies": "ship_cannon", "effect": {"range": 40.0, "spread": -0.3}, "tier_max": 5,
			"desc": "Bored-out barrels with better sights: further reach, tighter groups."
		},
		"swivel_mounts": {
			"id": "swivel_mounts", "name": "Swivel Mounts", "cost": 180,
			"applies": "ship_cannon", "effect": {"spread": -0.5, "reload": -0.2}, "tier_max": 3,
			"desc": "Brass yoke mounts that let the light guns track a moving target."
		},
		"ship_surgeon": {
			"id": "ship_surgeon", "name": "Ship's Surgeon", "cost": 360,
			"applies": "crew", "effect": {"heal_rate": 0.2, "morale": 0.05}, "tier_max": 6,
			"desc": "A contract surgeon with a chest of bark and a steady hand."
		},
		"ship_galley": {
			"id": "ship_galley", "name": "Ship's Galley", "cost": 200,
			"applies": "crew", "effect": {"morale": 0.08}, "tier_max": 6,
			"desc": "A brick stove and a cook who can make salt pork taste like dinner."
		},
		"tryworks_1": {
			"id": "tryworks_1", "name": "Tryworks", "cost": 420,
			"applies": "ship", "effect": {"cargo": 2}, "tier_max": 6,
			"desc": "A brick furnace and two try-pots aft: blubber renders at sea instead of rotting in the hold."
		},
		"tryworks_2": {
			"id": "tryworks_2", "name": "Double Tryworks", "cost": 980,
			"applies": "ship", "effect": {"cargo": 4}, "tier_max": 6,
			"desc": "Two tryworks and a cooper's bench; the casks come aboard full and the voyage pays."
		}
	}
