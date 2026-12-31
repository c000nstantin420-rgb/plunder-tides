extends RefCounted
## Tavern rumours. Section "rumors", keyed by rumour id.
## tag: treasure | trap | nothing | item | legend
## leads_to: {"map": bool, "items": [item ids], "heat": float, "gold": float}
## Three legend chains end at the three legendary treasures.

func section() -> String:
	return "rumors"

func get_defs() -> Dictionary:
	return {
		"rumor_salt_pits": {
			"id": "rumor_salt_pits",
			"text": "Old Salt says the reefs off Bruckholm swallowed a Spanish plate fleet, and the sea gave most of it back to the sand.",
			"tag": "treasure", "min_renown": 0, "danger": 0.40, "repeatable": false,
			"leads_to": {"map": true, "items": [], "heat": 0.0, "gold": 40.0}
		},
		"rumor_sunken_man_o_war": {
			"id": "rumor_sunken_man_o_war",
			"text": "A man o' war went down in the kettle reefs with the governor's strongbox still lashed to the captain's chair.",
			"tag": "treasure", "min_renown": 40, "danger": 0.55, "repeatable": false,
			"leads_to": {"map": true, "items": [], "heat": 0.0, "gold": 80.0}
		},
		"rumor_drowned_bell": {
			"id": "rumor_drowned_bell",
			"text": "They say a bronze bell hangs in a flooded chapel, and the gold that paid for it was never melted down.",
			"tag": "treasure", "min_renown": 80, "danger": 0.65, "repeatable": false,
			"leads_to": {"map": true, "items": ["shovel"], "heat": 0.0, "gold": 0.0}
		},
		"rumor_noble_manor": {
			"id": "rumor_noble_manor",
			"text": "A manor on the north headland was abandoned in a night; the family took the silver and left the cellar full.",
			"tag": "treasure", "min_renown": 0, "danger": 0.30, "repeatable": true,
			"leads_to": {"map": true, "items": [], "heat": 0.0, "gold": 25.0}
		},
		"rumor_smugglers_cache": {
			"id": "rumor_smugglers_cache",
			"text": "The excise men burnt a smugglers' cellar last winter, but they never found the second tunnel.",
			"tag": "treasure", "min_renown": 20, "danger": 0.50, "repeatable": true,
			"leads_to": {"map": true, "items": [], "heat": 2.0, "gold": 30.0}
		},
		"rumor_trap_lantern_light": {
			"id": "rumor_trap_lantern_light",
			"text": "A light blinks from the reef every third night. Wreckers keep it lit for ships that cannot read a chart.",
			"tag": "trap", "min_renown": 0, "danger": 0.25, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 8.0, "gold": 0.0}
		},
		"rumor_trap_wreck_feast": {
			"id": "rumor_trap_wreck_feast",
			"text": "A wreck lies beam-on in the shallows with barrels still in the hold. The crew that took the first barrel is still missing.",
			"tag": "trap", "min_renown": 0, "danger": 0.35, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 6.0, "gold": 0.0}
		},
		"rumor_trap_fake_chart": {
			"id": "rumor_trap_fake_chart",
			"text": "A one-eyed man sells charts cheap and drinks like a man paying for a funeral.",
			"tag": "trap", "min_renown": 40, "danger": 0.50, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 10.0, "gold": 0.0}
		},
		"rumor_trap_quiet_cove": {
			"id": "rumor_trap_quiet_cove",
			"text": "The cove behind the black cliff has no wind, no birds and no bottom to it.",
			"tag": "trap", "min_renown": 60, "danger": 0.60, "repeatable": false,
			"leads_to": {"map": false, "items": [], "heat": 12.0, "gold": 0.0}
		},
		"rumor_trap_prisoner_offer": {
			"id": "rumor_trap_prisoner_offer",
			"text": "A survivor in chains begs to be taken aboard. The chains are his own, and he is not alone.",
			"tag": "trap", "min_renown": 20, "danger": 0.45, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 8.0, "gold": 0.0}
		},
		"rumor_item_grapnel": {
			"id": "rumor_item_grapnel",
			"text": "A harbour pilot lost his sea chest in a brawl and will sell the grapnel for the price of a wake.",
			"tag": "item", "min_renown": 0, "danger": 0.20, "repeatable": false,
			"leads_to": {"map": false, "items": ["grapnel"], "heat": 0.0, "gold": 0.0}
		},
		"rumor_item_shovel": {
			"id": "rumor_item_shovel",
			"text": "The sexton is leaving the parish and will part with his two good shovels for drink.",
			"tag": "item", "min_renown": 0, "danger": 0.15, "repeatable": true,
			"leads_to": {"map": false, "items": ["shovel"], "heat": 0.0, "gold": 0.0}
		},
		"rumor_item_surgeon_kit": {
			"id": "rumor_item_surgeon_kit",
			"text": "A surgeon's mate died in the press gang; her saw case went to a fence on the shambles.",
			"tag": "item", "min_renown": 40, "danger": 0.40, "repeatable": false,
			"leads_to": {"map": false, "items": ["medicine", "liniment"], "heat": 0.0, "gold": 0.0}
		},
		"rumor_item_glass_eye": {
			"id": "rumor_item_glass_eye",
			"text": "A powder monkey bought a glass eye off a dead Dutchman and swears it sees better than the real one.",
			"tag": "item", "min_renown": 60, "danger": 0.45, "repeatable": false,
			"leads_to": {"map": false, "items": ["glass_eye", "spyglass"], "heat": 0.0, "gold": 0.0}
		},
		"rumor_nothing_drunk": {
			"id": "rumor_nothing_drunk",
			"text": "The whole tavern swears a mermaid told them where the treasure lies. None of them will say where.",
			"tag": "nothing", "min_renown": 0, "danger": 0.10, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 0.0, "gold": 0.0}
		},
		"rumor_nothing_ghost_fleet": {
			"id": "rumor_nothing_ghost_fleet",
			"text": "Every third winter somebody sees a ghost fleet and wakes up in the gutter with no boots.",
			"tag": "nothing", "min_renown": 0, "danger": 0.30, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 0.0, "gold": 0.0}
		},
		"rumor_nothing_kraken_tavern": {
			"id": "rumor_nothing_kraken_tavern",
			"text": "A bosun claims he harpooned a kraken. He has the harpoon, and no one has seen the kraken.",
			"tag": "nothing", "min_renown": 20, "danger": 0.50, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 0.0, "gold": 0.0}
		},
		"rumor_nothing_map_worm": {
			"id": "rumor_nothing_map_worm",
			"text": "A worm-eaten chart is pinned above the bar; three crews have sailed for it and come back with empty holds.",
			"tag": "nothing", "min_renown": 40, "danger": 0.35, "repeatable": true,
			"leads_to": {"map": false, "items": [], "heat": 0.0, "gold": 0.0}
		},
		"rumor_legend_saltmouth": {
			"id": "rumor_legend_saltmouth",
			"text": "They say the Empress of Saltmouth scuttled her own flagship rather than strike, and the cannon Adria's Wrath went down with it.",
			"tag": "legend", "min_renown": 20, "danger": 0.50, "repeatable": false,
			"leads_to": {"map": true, "items": ["adria_wrath"], "heat": 0.0, "gold": 0.0}
		},
		"rumor_legend_siren_crown": {
			"id": "rumor_legend_siren_crown",
			"text": "A siren queen took a crown from a drowned king, and the reef still sings over it on calm nights.",
			"tag": "legend", "min_renown": 120, "danger": 0.65, "repeatable": false,
			"leads_to": {"map": true, "items": ["crown_of_tides"], "heat": 0.0, "gold": 0.0}
		},
		"rumor_legend_kraken_eye": {
			"id": "rumor_legend_kraken_eye",
			"text": "A whaler gouged out a kraken's eye and it kept seeing; the eye is still in the water, and it remembers the ship.",
			"tag": "legend", "min_renown": 400, "danger": 0.75, "repeatable": false,
			"leads_to": {"map": true, "items": ["kraken_eye"], "heat": 0.0, "gold": 0.0}
		}
	}
