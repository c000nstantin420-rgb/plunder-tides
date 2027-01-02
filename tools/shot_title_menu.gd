extends SceneTree
## Offline shot rig: renders scripts/ui/title_menu.gd at 1280x800 (parchment title, save
## summary, 56 px rows) and the settings panel's warning band. No autoloads.

const TitleMenu = preload("res://scripts/ui/title_menu.gd")
const SettingsScreen = preload("res://scripts/ui/settings_screen.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var menu = TitleMenu.new()
	root.add_child(menu)
	await process_frame
	menu.show(true, {"gold": 999.0, "day": 12.0, "port": "Ravenmouth", "hull": 48.0, "hull_max": 60.0})
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://shots/ui_title_menu.png")
	print("saved title ", img.get_size(), " menu rows=", menu.state()["row_count"])
	menu.show(false)
	var settings = SettingsScreen.new()
	settings.settings_path = ""
	root.add_child(settings)
	await process_frame
	settings.open({})
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img2: Image = root.get_texture().get_image()
	img2.save_png("res://shots/ui_settings_warning.png")
	var w: Dictionary = settings.state()["warning"]
	print("saved settings ", img2.get_size(), " warning=", w["rect"], " font=", w["font"])
	quit(0)
