extends RefCounted
## Ship hull definitions. Sections: "ships", keyed by ship id.
## Tiers 0..6 map to renown gates 0 / 20 / 80 / 250 / 700 / 1600 / 3200.
## cannon_max is the largest permitted caliber (must exist as a "round" cannon).
## spaces is the stock deck fit-out (scripts/ship/layout.gd); the five categories sum to
## space_total and their derived crew_max / cargo / cannon_slots cover the def's own
## values: crew_berths * 3 >= crew_max, cargo_holds * 8 >= cargo, cannon_bays * 2 >= cannon_slots.
## Stock fit-outs carry no sail_deck, so the default speed / turn multipliers are 1.0.

func section() -> String:
	return "ships"

func get_defs() -> Dictionary:
	return {
		"skiff": {
			"id": "skiff", "name": "Coastal Skiff", "tier": 0,
			"hull": 60.0,
			"crew_max": 4, "crew_min": 2,
			"cargo": 6,
			"sail": 1.0, "speed": 4.8, "turn": 1.8,
			"cannon_slots": 1, "cannon_max": 4,
			"cost": 0, "renown": 0,
			"space_total": 5,
			"spaces": {"cannon_bays": 1, "crew_berths": 2, "cargo_holds": 1, "cabins": 1, "sail_deck": 0},
			"size": {"length": 7.5, "beam": 2.6, "masts": 1},
			"desc": "A patched little hull that smells of tar and fish; every pirate lord started in one."
		},
		"fisher": {
			"id": "fisher", "name": "Fishing Yawl", "tier": 0,
			"hull": 78.0,
			"crew_max": 5, "crew_min": 2,
			"cargo": 10,
			"sail": 1.05, "speed": 5.4, "turn": 1.7,
			"cannon_slots": 1, "cannon_max": 4,
			"cost": 120, "renown": 0,
			"space_total": 5,
			"spaces": {"cannon_bays": 1, "crew_berths": 2, "cargo_holds": 2, "cabins": 0, "sail_deck": 0},
			"size": {"length": 9.0, "beam": 3.0, "masts": 1},
			"desc": "A working yawl with nets in the hold and one small gun bolted to the rail."
		},
		"sloop_a": {
			"id": "sloop_a", "name": "Coastal Sloop", "tier": 1,
			"hull": 150.0,
			"crew_max": 14, "crew_min": 4,
			"cargo": 20,
			"sail": 1.1, "speed": 6.2, "turn": 1.5,
			"cannon_slots": 4, "cannon_max": 12,
			"cost": 450, "renown": 20,
			"space_total": 10,
			"spaces": {"cannon_bays": 2, "crew_berths": 5, "cargo_holds": 3, "cabins": 0, "sail_deck": 0},
			"size": {"length": 16.0, "beam": 4.6, "masts": 1},
			"desc": "The first real pirate hull: light, handy and cheap enough to lose."
		},
		"sloop_b": {
			"id": "sloop_b", "name": "Raider Sloop", "tier": 1,
			"hull": 130.0,
			"crew_max": 12, "crew_min": 3,
			"cargo": 24,
			"sail": 1.15, "speed": 6.8, "turn": 1.4,
			"cannon_slots": 6, "cannon_max": 12,
			"cost": 540, "renown": 20,
			"space_total": 10,
			"spaces": {"cannon_bays": 3, "crew_berths": 4, "cargo_holds": 3, "cabins": 0, "sail_deck": 0},
			"size": {"length": 18.0, "beam": 5.0, "masts": 2},
			"desc": "A cut-down sloop built for boarding, fast on the wind and thin on timbers."
		},
		"brig_a": {
			"id": "brig_a", "name": "Merchant Brig", "tier": 2,
			"hull": 260.0,
			"crew_max": 20, "crew_min": 6,
			"cargo": 34,
			"sail": 1.0, "speed": 7.2, "turn": 1.2,
			"cannon_slots": 8, "cannon_max": 18,
			"cost": 1100, "renown": 80,
			"space_total": 18,
			"spaces": {"cannon_bays": 4, "crew_berths": 7, "cargo_holds": 5, "cabins": 2, "sail_deck": 0},
			"size": {"length": 26.0, "beam": 7.2, "masts": 2},
			"desc": "A broad-beamed trader with room for cargo and enough guns to argue about it."
		},
		"brig_b": {
			"id": "brig_b", "name": "Privateer Brig", "tier": 2,
			"hull": 230.0,
			"crew_max": 18, "crew_min": 6,
			"cargo": 30,
			"sail": 1.12, "speed": 7.6, "turn": 1.3,
			"cannon_slots": 10, "cannon_max": 18,
			"cost": 1250, "renown": 80,
			"space_total": 18,
			"spaces": {"cannon_bays": 5, "crew_berths": 6, "cargo_holds": 5, "cabins": 2, "sail_deck": 0},
			"size": {"length": 24.0, "beam": 6.6, "masts": 2},
			"desc": "A letter-of-marque brig with a crowded gun deck and a reputation for running."
		},
		"naval_cutter": {
			"id": "naval_cutter", "name": "Revenue Cutter", "tier": 2,
			"hull": 280.0,
			"crew_max": 22, "crew_min": 8,
			"cargo": 38,
			"sail": 1.05, "speed": 7.0, "turn": 1.15,
			"cannon_slots": 9, "cannon_max": 18,
			"cost": 1400, "renown": 80,
			"space_total": 18,
			"spaces": {"cannon_bays": 5, "crew_berths": 8, "cargo_holds": 5, "cabins": 0, "sail_deck": 0},
			"size": {"length": 22.0, "beam": 6.0, "masts": 2},
			"desc": "The crown's picket ship, stiff-hulled and crewed by men who do not haggle."
		},
		"galleon_a": {
			"id": "galleon_a", "name": "Treasure Galleon", "tier": 3,
			"hull": 420.0,
			"crew_max": 30, "crew_min": 10,
			"cargo": 52,
			"sail": 0.95, "speed": 7.8, "turn": 1.0,
			"cannon_slots": 12, "cannon_max": 24,
			"cost": 2800, "renown": 250,
			"space_total": 26,
			"spaces": {"cannon_bays": 6, "crew_berths": 10, "cargo_holds": 10, "cabins": 0, "sail_deck": 0},
			"size": {"length": 40.0, "beam": 10.5, "masts": 3},
			"desc": "A floating warehouse of a ship, deep in the water and rich in the hold."
		},
		"galleon_b": {
			"id": "galleon_b", "name": "War Galleon", "tier": 3,
			"hull": 380.0,
			"crew_max": 34, "crew_min": 10,
			"cargo": 46,
			"sail": 1.0, "speed": 8.1, "turn": 1.05,
			"cannon_slots": 14, "cannon_max": 24,
			"cost": 3200, "renown": 250,
			"space_total": 26,
			"spaces": {"cannon_bays": 7, "crew_berths": 12, "cargo_holds": 6, "cabins": 1, "sail_deck": 0},
			"size": {"length": 36.0, "beam": 9.4, "masts": 3},
			"desc": "A galleon cut down for war, with a raised forecastle and heavy timber sides."
		},
		"frigate_a": {
			"id": "frigate_a", "name": "Fifth-Rate Frigate", "tier": 4,
			"hull": 600.0,
			"crew_max": 44, "crew_min": 14,
			"cargo": 66,
			"sail": 1.1, "speed": 8.4, "turn": 0.85,
			"cannon_slots": 16, "cannon_max": 24,
			"cost": 7000, "renown": 700,
			"space_total": 34,
			"spaces": {"cannon_bays": 8, "crew_berths": 15, "cargo_holds": 9, "cabins": 2, "sail_deck": 0},
			"size": {"length": 46.0, "beam": 12.2, "masts": 3},
			"desc": "The workhorse of every navy: fast enough to catch anything it can sink."
		},
		"frigate_b": {
			"id": "frigate_b", "name": "Heavy Frigate", "tier": 4,
			"hull": 560.0,
			"crew_max": 48, "crew_min": 14,
			"cargo": 70,
			"sail": 1.05, "speed": 8.7, "turn": 0.9,
			"cannon_slots": 18, "cannon_max": 24,
			"cost": 7800, "renown": 700,
			"space_total": 34,
			"spaces": {"cannon_bays": 9, "crew_berths": 16, "cargo_holds": 9, "cabins": 0, "sail_deck": 0},
			"size": {"length": 44.0, "beam": 11.6, "masts": 3},
			"desc": "A frigate with heavier scantlings and a crew that has boarded before."
		},
		"naval_frigate": {
			"id": "naval_frigate", "name": "Crown Frigate", "tier": 4,
			"hull": 640.0,
			"crew_max": 40, "crew_min": 16,
			"cargo": 60,
			"sail": 1.12, "speed": 8.2, "turn": 0.8,
			"cannon_slots": 15, "cannon_max": 24,
			"cost": 8600, "renown": 700,
			"space_total": 34,
			"spaces": {"cannon_bays": 8, "crew_berths": 14, "cargo_holds": 9, "cabins": 3, "sail_deck": 0},
			"size": {"length": 48.0, "beam": 12.6, "masts": 3},
			"desc": "Gilded, disciplined and slow to turn, the crown's answer to a rising pirate."
		},
		"line_a": {
			"id": "line_a", "name": "First-Rate Ship of the Line", "tier": 5,
			"hull": 760.0,
			"crew_max": 60, "crew_min": 18,
			"cargo": 88,
			"sail": 0.9, "speed": 9.0, "turn": 0.7,
			"cannon_slots": 24, "cannon_max": 32,
			"cost": 18000, "renown": 1600,
			"space_total": 44,
			"spaces": {"cannon_bays": 12, "crew_berths": 20, "cargo_holds": 11, "cabins": 1, "sail_deck": 0},
			"size": {"length": 62.0, "beam": 16.4, "masts": 3},
			"desc": "Three gun decks of oak that turn a broadside into a wall of iron."
		},
		"line_b": {
			"id": "line_b", "name": "Second-Rate Ship of the Line", "tier": 5,
			"hull": 740.0,
			"crew_max": 64, "crew_min": 18,
			"cargo": 80,
			"sail": 0.95, "speed": 9.2, "turn": 0.75,
			"cannon_slots": 22, "cannon_max": 32,
			"cost": 20000, "renown": 1600,
			"space_total": 44,
			"spaces": {"cannon_bays": 11, "crew_berths": 22, "cargo_holds": 10, "cabins": 1, "sail_deck": 0},
			"size": {"length": 58.0, "beam": 15.4, "masts": 3},
			"desc": "An older two-decker with softer timbers and a louder crew."
		},
		"flagship": {
			"id": "flagship", "name": "Dread Sovereign", "tier": 6,
			"hull": 1150.0,
			"crew_max": 76, "crew_min": 24,
			"cargo": 110,
			"sail": 1.0, "speed": 9.6, "turn": 0.55,
			"cannon_slots": 30, "cannon_max": 32,
			"cost": 48000, "renown": 3200,
			"space_total": 56,
			"spaces": {"cannon_bays": 15, "crew_berths": 26, "cargo_holds": 14, "cabins": 1, "sail_deck": 0},
			"size": {"length": 78.0, "beam": 20.5, "masts": 4},
			"desc": "A four-masted monster in black paint, the seat of a pirate lord's court."
		},
		"flagship_b": {
			"id": "flagship_b", "name": "Throne of Tides", "tier": 6,
			"hull": 1050.0,
			"crew_max": 72, "crew_min": 24,
			"cargo": 100,
			"sail": 1.05, "speed": 9.9, "turn": 0.6,
			"cannon_slots": 28, "cannon_max": 32,
			"cost": 56000, "renown": 3200,
			"space_total": 56,
			"spaces": {"cannon_bays": 14, "crew_berths": 24, "cargo_holds": 13, "cabins": 5, "sail_deck": 0},
			"size": {"length": 72.0, "beam": 19.0, "masts": 3},
			"desc": "A leaner flagship with copper below the waterline and a throne on the quarterdeck."
		}
	}
