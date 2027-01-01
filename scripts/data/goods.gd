extends RefCounted
## Trade good definitions. Section "goods", keyed by good id.
## Categories: food, stock, property, contraband, luxury. base_price 4..120.

func section() -> String:
	return "goods"

func get_defs() -> Dictionary:
	return {
		"grain": {
			"id": "grain", "name": "Grain", "base_price": 4.0, "category": "food",
			"value": 1.0,
			"desc": "Sacks of rye and wheat; cheap, heavy and the reason crews do not starve."
		},
		"fish": {
			"id": "fish", "name": "Salted Fish", "base_price": 5.0, "category": "food",
			"value": 0.8,
			"desc": "Barrelled and salted; the smell follows the profit."
		},
		"salt": {
			"id": "salt", "name": "Salt", "base_price": 6.0, "category": "food",
			"value": 1.0,
			"desc": "Preserves meat at sea and sells well in any port without a pan."
		},
		"sugar": {
			"id": "sugar", "name": "Sugar", "base_price": 9.0, "category": "food",
			"value": 0.9,
			"desc": "Loaves from island plantations, sweet profit for a short haul."
		},
		"coffee": {
			"id": "coffee", "name": "Coffee", "base_price": 12.0, "category": "food",
			"value": 0.7,
			"desc": "Small, dry beans that keep a watch officer awake on the middle watch."
		},
		"tobacco": {
			"id": "tobacco", "name": "Tobacco", "base_price": 14.0, "category": "food",
			"value": 0.7,
			"desc": "Pressed leaf in oiled bales, welcome in every tavern on the coast."
		},
		"rum": {
			"id": "rum", "name": "Rum", "base_price": 16.0, "category": "food",
			"value": 0.9,
			"desc": "The currency of the lower deck; buy it, then sell it back at a price."
		},
		"timber": {
			"id": "timber", "name": "Timber", "base_price": 5.0, "category": "stock",
			"value": 2.0,
			"desc": "Sawn oak for hulls and masts; bulky, endless demand at any shipyard."
		},
		"hemp": {
			"id": "hemp", "name": "Hemp", "base_price": 6.0, "category": "stock",
			"value": 1.2,
			"desc": "Rope, cable and canvas thread; a navy buys it by the wagonload."
		},
		"tar": {
			"id": "tar", "name": "Tar", "base_price": 7.0, "category": "stock",
			"value": 1.2,
			"desc": "Pine pitch for seams and rigging, and the honest smell of a working port."
		},
		"iron": {
			"id": "iron", "name": "Iron", "base_price": 8.0, "category": "stock",
			"value": 1.6,
			"desc": "Bar iron for shot, fittings and anchors; heavy and never out of fashion."
		},
		"cotton": {
			"id": "cotton", "name": "Cotton", "base_price": 10.0, "category": "stock",
			"value": 1.0,
			"desc": "Raw bales from the southern fields, light enough to stack high."
		},
		"indigo": {
			"id": "indigo", "name": "Indigo", "base_price": 18.0, "category": "stock",
			"value": 0.6,
			"desc": "Blue dye pressed into bricks; small cargo, dependable margin."
		},
		"medicine": {
			"id": "medicine", "name": "Medicine", "base_price": 30.0, "category": "property",
			"value": 0.5,
			"desc": "Bottles of bark, opium and tincture; worth its weight when fever spreads."
		},
		"silk": {
			"id": "silk", "name": "Silk", "base_price": 45.0, "category": "property",
			"value": 0.4,
			"desc": "Fine bolts that must be kept dry; one wet bilge ruins the lot."
		},
		"spice": {
			"id": "spice", "name": "Spice", "base_price": 60.0, "category": "property",
			"value": 0.3,
			"desc": "Clove, pepper and mace from the far stations, priced by the ounce."
		},
		"porcelain": {
			"id": "porcelain", "name": "Porcelain", "base_price": 80.0, "category": "property",
			"value": 0.4,
			"desc": "Packed in straw; a single broadside hit turns a fortune into shards."
		},
		"gunpowder": {
			"id": "gunpowder", "name": "Gunpowder", "base_price": 28.0, "category": "contraband",
			"value": 0.9,
			"desc": "Kegs of corned powder; legal in a magazine, a hanging offence in a hold."
		},
		"ivory": {
			"id": "ivory", "name": "Ivory", "base_price": 95.0, "category": "contraband",
			"value": 0.4,
			"desc": "Tusks taken on the far coast; the crown calls it theft, the market calls it art."
		},
		"wine": {
			"id": "wine", "name": "Wine", "base_price": 20.0, "category": "luxury",
			"value": 0.8,
			"desc": "Casks of claret for captains' cabins and governors' tables."
		},
		"silverwork": {
			"id": "silverwork", "name": "Silverwork", "base_price": 52.0, "category": "luxury",
			"value": 0.3,
			"desc": "Chased plate and candlesticks, easy to carry and easy to fence."
		},
		"pearls": {
			"id": "pearls", "name": "Pearls", "base_price": 120.0, "category": "luxury",
			"value": 0.1,
			"desc": "A pouch of diver's luck; the single most valuable thing a small ship can carry."
		},
		"keel_oil": {
			"id": "keel_oil", "name": "Keel Oil", "base_price": 24.0, "category": "stock",
			"value": 1.4, "unit_weight": 0.85, "unit_volume": 1.4,
			"tags": ["cargo", "whale"],
			"desc": "Barrels of right-whale oil from the tryworks; burns clean in a lamp and smells for a mile."
		},
		"baleen": {
			"id": "baleen", "name": "Baleen", "base_price": 68.0, "category": "property",
			"value": 0.5, "unit_weight": 0.2, "unit_volume": 0.5,
			"tags": ["cargo", "whale"],
			"desc": "Springy plates out of the whale's jaw; stays, corsets and carriages pay for a voyage."
		},
		"whale_bone": {
			"id": "whale_bone", "name": "Whale Bone", "base_price": 15.0, "category": "stock",
			"value": 1.8, "unit_weight": 1.6, "unit_volume": 1.8,
			"tags": ["cargo", "whale"],
			"desc": "A rib, a jaw and a scapula lashed to the deck; heavy, ugly and good money at a workshop."
		},
		"whale_meat": {
			"id": "whale_meat", "name": "Whale Meat", "base_price": 9.0, "category": "food",
			"value": 1.2, "unit_weight": 1.1, "unit_volume": 1.2,
			"tags": ["cargo", "whale", "perishable"],
			"desc": "Salted flitches of tail and flank; coarse fare that keeps a boat's crew from starving."
		}
	}
