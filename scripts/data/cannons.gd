extends RefCounted
## Cannon definitions. Section "cannons", keyed by cannon id.
## Round damage is tuned so a tier-1 sloop (12-pdr, 9.0) sinks a 60-hull skiff
## in 7 hits, while a skiff (4-pdr, 3.0) needs 50 hits to sink a 150-hull sloop.
## The 24-pdr (21.0) and 32-pdr (40.0) carry the wave-5 tier ladder: every
## tier t+1 hull sinks a tier t hull in 3..20 hits (tests/test_balance.gd).

func section() -> String:
	return "cannons"

func get_defs() -> Dictionary:
	return {
		"cannon_4_round": {
			"id": "cannon_4_round", "name": "4-pdr Minnow Gun",
			"kind": "round", "caliber": 4,
			"damage": 3.0, "sail_damage": 0.0, "crew_damage": 0.0,
			"range": 150.0, "reload": 2.0, "spread": 2.5, "speed": 80.0,
			"cost": 20,
			"desc": "A light deck gun for fishing boats and desperate men."
		},
		"cannon_6_round": {
			"id": "cannon_6_round", "name": "6-pdr Deck Gun",
			"kind": "round", "caliber": 6,
			"damage": 4.5, "sail_damage": 0.0, "crew_damage": 0.0,
			"range": 180.0, "reload": 2.6, "spread": 2.8, "speed": 85.0,
			"cost": 32,
			"desc": "The smallest gun worth calling a cannon on a merchant deck."
		},
		"cannon_12_round": {
			"id": "cannon_12_round", "name": "12-pdr Round Shot",
			"kind": "round", "caliber": 12,
			"damage": 9.0, "sail_damage": 0.0, "crew_damage": 0.0,
			"range": 260.0, "reload": 4.0, "spread": 3.0, "speed": 95.0,
			"cost": 60,
			"desc": "The standard sloop gun: steady, cheap and it opens hulls."
		},
		"cannon_18_round": {
			"id": "cannon_18_round", "name": "18-pdr Round Shot",
			"kind": "round", "caliber": 18,
			"damage": 13.5, "sail_damage": 0.0, "crew_damage": 0.0,
			"range": 320.0, "reload": 5.5, "spread": 3.4, "speed": 105.0,
			"cost": 100,
			"desc": "A brig's argument: heavy iron that punches through planking."
		},
		"cannon_24_round": {
			"id": "cannon_24_round", "name": "24-pdr Round Shot",
			"kind": "round", "caliber": 24,
			"damage": 21.0, "sail_damage": 0.0, "crew_damage": 0.0,
			"range": 380.0, "reload": 7.5, "spread": 3.8, "speed": 115.0,
			"cost": 160,
			"desc": "Galleon and frigate ordnance, slow to load and hard on timbers."
		},
		"cannon_32_round": {
			"id": "cannon_32_round", "name": "32-pdr Round Shot",
			"kind": "round", "caliber": 32,
			"damage": 40.0, "sail_damage": 0.0, "crew_damage": 0.0,
			"range": 420.0, "reload": 10.0, "spread": 4.2, "speed": 120.0,
			"cost": 260,
			"desc": "Lower-deck battery guns that shake the whole ship when they speak."
		},
		"cannon_8_chain": {
			"id": "cannon_8_chain", "name": "8-pdr Chain Shot",
			"kind": "chain", "caliber": 8,
			"damage": 2.0, "sail_damage": 0.16, "crew_damage": 0.0,
			"range": 200.0, "reload": 3.2, "spread": 3.2, "speed": 88.0,
			"cost": 40,
			"desc": "Two balls on a chain, made to shred canvas and rigging."
		},
		"cannon_16_chain": {
			"id": "cannon_16_chain", "name": "16-pdr Chain Shot",
			"kind": "chain", "caliber": 16,
			"damage": 4.0, "sail_damage": 0.24, "crew_damage": 0.0,
			"range": 290.0, "reload": 5.0, "spread": 3.8, "speed": 100.0,
			"cost": 95,
			"desc": "Heavy chain that can bring a frigate's rigging down in one pass."
		},
		"cannon_8_grape": {
			"id": "cannon_8_grape", "name": "8-pdr Grapeshot",
			"kind": "grape", "caliber": 8,
			"damage": 1.5, "sail_damage": 0.0, "crew_damage": 0.18,
			"range": 140.0, "reload": 3.0, "spread": 5.0, "speed": 82.0,
			"cost": 45,
			"desc": "A canvas bag of musket balls for clearing enemy decks."
		},
		"cannon_12_grape": {
			"id": "cannon_12_grape", "name": "12-pdr Grapeshot",
			"kind": "grape", "caliber": 12,
			"damage": 2.5, "sail_damage": 0.0, "crew_damage": 0.26,
			"range": 170.0, "reload": 4.2, "spread": 5.6, "speed": 90.0,
			"cost": 75,
			"desc": "Wider bag, more balls, and a boarding party that meets nobody."
		},
		"cannon_12_heated": {
			"id": "cannon_12_heated", "name": "12-pdr Heated Shot",
			"kind": "heated", "caliber": 12,
			"damage": 8.0, "sail_damage": 0.0, "crew_damage": 0.0,
			"range": 220.0, "reload": 6.0, "spread": 4.0, "speed": 90.0,
			"cost": 90, "fire": 0.25,
			"desc": "Shot held in the furnace until it glows; it starts fires in the hull."
		},
		"mortar_13": {
			"id": "mortar_13", "name": "13-inch Bomb Mortar",
			"kind": "mortar", "caliber": 13,
			"damage": 30.0, "sail_damage": 0.0, "crew_damage": 0.1,
			"range": 420.0, "reload": 14.0, "spread": 6.0, "speed": 55.0,
			"cost": 300, "splash": 18.0,
			"desc": "A lobbed shell that bursts on the water and ruins everything nearby."
		},
		"swivel_1": {
			"id": "swivel_1", "name": "1-pdr Swivel Gun",
			"kind": "swivel", "caliber": 1,
			"damage": 1.0, "sail_damage": 0.0, "crew_damage": 0.12,
			"range": 80.0, "reload": 2.0, "spread": 4.5, "speed": 70.0,
			"cost": 18,
			"desc": "A brass toy on a fork, cheap and quick enough to keep heads down."
		}
	}
