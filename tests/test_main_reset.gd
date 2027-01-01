extends SceneTree
## The RESET GAME path through the real scene: boot main.tscn the way the game does
## (change_scene_to_file, so current_scene is set), press the panel's RESET row three
## times, and prove the save is wiped, the captain is new and the scene is rebuilt.
##
## Run: godot --headless --path . --script tests/test_main_reset.gd

const START_GOLD := 60.0

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passes += 1
		print("PASS  " + name + ("   [" + detail + "]" if detail != "" else ""))
	else:
		fails += 1
		print("FAIL  " + name + ("   [" + detail + "]" if detail != "" else ""))


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	await _frames(40)
	var main = current_scene
	var game = root.get_node_or_null("Game")
	ok(main != null and main.name == "Main", "the game boots as the current scene",
		str(main))
	ok(game != null, "the Game autoload is live")
	if main == null or game == null:
		print("RESULT passes=%d fails=%d" % [passes, fails])
		quit(1)
		return
	ok(main.settings_screen != null and main.settings_screen.main == main,
		"the settings panel is wired to the booted scene")
	var id0: int = main.get_instance_id()
	var save_path: String = String(game.SAVE_PATH)
	# a purse and a save worth wiping
	game.player["gold"] = 777.0
	game.save_game()
	ok(FileAccess.file_exists(save_path), "a save exists before the reset")
	main._toggle_settings()
	ok(main.settings_screen.is_open(), "the MENU control opens the panel")
	ok(String(main.settings_screen.press("reset")) == "RESET?", "press 1 arms RESET?")
	ok(String(main.settings_screen.press("reset")) == "SURE?", "press 2 asks SURE?")
	ok(int(main.settings_screen.state()["resets"]) == 0, "two presses have not wiped yet")
	main.settings_screen.press("reset")
	await _frames(40)
	var main2 = current_scene
	ok(int(game.player.get("gold", -1.0)) == int(START_GOLD),
		"the wipe hands back a new captain at 60 gold",
		"%.0f" % float(game.player.get("gold", -1.0)))
	ok(main2 != null and main2.get_instance_id() != id0, "the scene was rebuilt",
		"%d -> %s" % [id0, str(main2.get_instance_id() if main2 != null else -1)])
	ok(not is_instance_valid(main), "the old scene node is gone")
	ok(FileAccess.file_exists(save_path), "the fresh game was written back to the save")
	ok(main2 != null and main2._whale_sea != null, "the rebuilt scene booted the whale pods")
	ok(main2 != null and main2._tut != null and main2._tut.index() == 0,
		"the rebuilt scene started the tutorial again")
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
