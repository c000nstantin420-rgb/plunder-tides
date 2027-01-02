extends SceneTree
## Probe: draw the HUD at each target window size with a stub main and report any
## runtime error from the draw pass (headless still runs NOTIFICATION_DRAW).
## Run: godot --headless --path . --script tools/probe_hud_draw.gd

const HUD = preload("res://scripts/ui/hud.gd")

class Stub extends Node:
	func hud_state() -> Dictionary:
		return {
			"gold": 120, "renown": 12, "title": "Deckhand", "crew": 12, "crew_max": 20,
			"ship_name": "Test Bark", "ship_class": "Bark", "hull": 80.0, "hull_max": 100.0,
			"sail_hp": 1.0, "water": 0.2, "leaks": 1, "pumpers": 2, "stash": 40.0, "deaths": 1,
			"days_food": 10.0, "days_water": 8.0, "rations": 20, "water_store": 16,
			"mutiny_risk": 0.4, "cargo_ratio": 0.5, "cargo_used": 25, "cargo_cap": 50,
			"kn_lost": 0.4, "region": "The Narrows", "danger": 0.4,
			"prompt": "DOCK  ·  Port Royal", "at_port": true, "port_name": "Port Royal",
			"rep_here": 12.0, "in_combat": false, "action": "engage",
			"course": "NE 040", "course_on": true, "course_deg": 40.0, "eta_s": 90.0,
			"vmg": 3.2, "target_dist": 1200.0,
			"wind": {"dir": Vector2(1, 0), "speed": 6.0}, "point": "broad_reach",
			"speed_kn": 4.0, "log": ["Bought 1 rum for 12 gold", "A sail to the north-east"],
			"tip": "IN IRONS  ·  wind dead ahead", "whale_hint": "WHALE 40 m · HARPOON [H]",
			"dig_ready": true, "engage_prompt": "ENEMY IN RANGE · ENGAGE",
			"engage_range": 400.0, "enemy_dist_m": 350.0, "action_hint": "BOARD to grapple",
			"prisoners": 2, "contract": "Hunt the Black Gull",
			"blips": [{"p": Vector2.ZERO, "c": Color.WHITE, "tri": true, "hdg": 0.4, "len": 14.0},
				{"p": Vector2(0.5, -0.4), "c": Color(0.8, 0.3, 0.3), "r": 4.0}],
			"route": [Vector2(300, 300), Vector2(600, 400)],
		}
	func engage_label() -> String:
		return "ENGAGE"
	func whale_hint() -> String:
		return "WHALE 40 m · HARPOON [H]"
	func tutorial_card_open() -> bool:
		return false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var hud = HUD.new()
	root.add_child(hud)
	var st := Stub.new()
	root.add_child(st)
	hud.main = st
	for sz in [Vector2i(1280, 800), Vector2i(1024, 768), Vector2i(700, 500), Vector2i(720, 1280)]:
		root.size = sz
		for i in 4:
			await process_frame
		print("SIZE %s canvas=%s mode=%s panels=%d visible=%s" % [str(sz), str(hud.root_ctl.size),
			String(hud.layout_for(hud.root_ctl.size)["mode"]), hud.panels.size(),
			str(hud._touch_btns["dock"].visible)])
		# and the sheet, drawn on its own layer
		hud.set_dialog({"title": "Port Royal", "text": "The quay stinks of tar, salt and other men's business.",
			"options": [{"label": "Market", "cb": func(): pass}, {"label": "Shipyard", "cb": func(): pass},
				{"label": "Tavern", "cb": func(): pass}, {"label": "Governor", "cb": func(): pass},
				{"label": "Charts & shore", "cb": func(): pass}, {"label": "Prisoners (2)", "cb": func(): pass},
				{"label": "Set sail", "cb": func(): pass}]})
		for i in 4:
			await process_frame
		print("   sheet plate=%s rows=%d close=%s hud_visible=%s" % [str(hud.port_menu.plate),
			hud.port_menu.rows.size(), str(hud.port_menu.close_rect), str(hud.root_ctl.visible)])
		hud.set_dialog({})
		for i in 2:
			await process_frame
	# force a compact and a tiny canvas: detach the anchors so the size sticks
	for sz in [Vector2(1024, 768), Vector2(700, 500), Vector2(720, 1280)]:
		hud.root_ctl.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		hud.root_ctl.size = sz
		hud._apply_layout()
		for i in 3:
			await process_frame
		print("CANVAS %s mode=%s panels=%d controls=%d" % [str(sz),
			String(hud.layout_for(sz)["mode"]), hud.panels.size(), (hud.layout_for(sz)["controls"] as Dictionary).size()])
		hud.set_dialog({"title": "Port Royal", "text": "The quay stinks of tar and salt.",
			"options": [{"label": "Market", "cb": func(): pass}, {"label": "Shipyard", "cb": func(): pass},
				{"label": "Tavern", "cb": func(): pass}]})
		for i in 3:
			await process_frame
		print("   sheet plate=%s rows=%d" % [str(hud.port_menu.plate), hud.port_menu.rows.size()])
		hud.set_dialog({})
		for i in 2:
			await process_frame
	print("DONE")
	quit(0)
