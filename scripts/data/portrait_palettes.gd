extends RefCounted
## Plausible 18th-century crew colours for procedural portraits and crew looks.
##
## Consumed by other systems (crew gen, tavern / crew screens) to pick colours
## that sit well together. Every value is a lowercase '#rrggbb' string with no
## duplicates inside a pool. Skin and hair run dark to light; shirts are the
## muteds a working crew actually wore; pants are the darker work-cloth tones.

func section() -> String:
	return "portrait_palettes"

func get_defs() -> Dictionary:
	return {
		"skin": [
			"#4f2f1f", "#633d28", "#7b4f33", "#8f5f3e",
			"#a87550", "#bd8f66", "#c8946a", "#dcb48c"
		],
		"hair": [
			"#1b1310", "#2b1c12", "#3a2418", "#4d2f1a",
			"#6b4423", "#8a5f2e", "#c9a05a", "#8d8680"
		],
		"shirt": [
			"#7a3b2e", "#2f4858", "#45543a", "#6b5a3e",
			"#5a3a4a", "#3f3f46", "#8a7a5a", "#2b5a5a"
		],
		"pants": [
			"#2b2b2b", "#3a3630", "#2f3540", "#4a3b2c", "#3a3a2e", "#24262b"
		]
	}
