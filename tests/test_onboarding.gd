extends SceneTree

## Onboarding contract, wave 11 §C.2.
##
## Six steps, in teaching order, each with a title, one line of text, an arrow to the
## control it explains, a 56 px Next and a 48 px Skip, and never a panel over the
## joystick. Completing and skipping both write Game.player["onboarded"], and the help
## control re-opens it.
##
## Game is an autoload and a `--script` run registers none, so the suite puts a stand-in
## node at /root/Game — the same path the overlay looks the save up on in game.
## Run: godot --headless --path . --script tests/test_onboarding.gd

const Onboarding = preload("res://scripts/ui/onboarding.gd")
const HUD = preload("res://scripts/ui/hud.gd")

const VP := Vector2(1280, 800)
const EXPECTED_IDS := ["throttle", "helm", "chart", "board", "provisions", "combat"]
const EXPECTED_TITLES := ["THROTTLE", "HELM & COURSE", "CHART", "BOARD & ENGAGE", "PROVISIONS", "SIDE-VIEW COMBAT"]

class FakeGame extends Node:
	var player: Dictionary = {}

## Signal counters. A GDScript lambda captures locals by value, so an int would not
## survive; an object reference does.
class Counter extends RefCounted:
	var done: int = 0
	var skipped: int = 0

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

func rect_of(a: Array) -> Rect2:
	return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))

func _run() -> void:
	# The save this suite drives. When the project autoloads are registered (they are in
	# 4.7 even under --script) this is the real Game node; otherwise it is a stand-in with
	# the same one-property surface. Either way the overlay is pointed at it explicitly.
	var save_node: Node = root.get_node_or_null("Game")
	if save_node == null:
		var stand_in := FakeGame.new()
		stand_in.name = "TestSave"
		root.add_child(stand_in)
		save_node = stand_in
	save_node.set("player", {})

	var ob = Onboarding.new()
	ob.game_override = save_node
	root.add_child(ob)
	await process_frame

	# ---------------------------------------------------------------- the six steps
	ok(ob.total_steps() == 6, "the tutorial has six steps", str(ob.total_steps()))
	ok(Onboarding.STEPS.size() == 6, "six step definitions exist")
	var ids: Array = []
	var titles: Array = []
	for s in Onboarding.STEPS:
		var sd: Dictionary = s
		ids.append(String(sd["id"]))
		titles.append(String(sd["title"]))
		ok(String(sd["text"]).length() > 10 and not String(sd["text"]).contains("\n"),
			"step '%s' has a one-line body" % String(sd["id"]))
	ok(ids == EXPECTED_IDS, "the steps teach in the contracted order", str(ids))
	ok(titles == EXPECTED_TITLES, "the steps carry their titles", str(titles))

	# ---------------------------------------------------------------- first run
	ok(ob.should_show(), "a fresh save is offered the tutorial")
	ok(ob.show_if_needed(), "show_if_needed opens it for a fresh save")
	ok(ob.is_open(), "the overlay reports itself open")
	await process_frame

	var hits := Counter.new()
	ob.completed.connect(func(): hits.done += 1)
	ob.skipped.connect(func(): hits.skipped += 1)

	# ---------------------------------------------------------------- walk the steps
	for i in 6:
		var st: Dictionary = ob.state()
		var sz := Vector2(float(st["size"][0]), float(st["size"][1]))
		var view := Rect2(Vector2.ZERO, sz)
		ok(int(st["total"]) == 6, "step %d publishes total 6" % (i + 1))
		ok(int(st["step"]) == i + 1, "the overlay is on step %d" % (i + 1), str(int(st["step"])))
		ok(String(st["id"]) == String(EXPECTED_IDS[i]), "step %d is '%s'" % [i + 1, EXPECTED_IDS[i]], String(st["id"]))

		var view_at_1280: Dictionary = ob.layout(VP)
		var target := rect_of(st["target_rect"])
		var target1280 := rect_of([(view_at_1280["target"] as Rect2).position.x, (view_at_1280["target"] as Rect2).position.y,
			(view_at_1280["target"] as Rect2).size.x, (view_at_1280["target"] as Rect2).size.y])
		ok(view.grow(0.5).encloses(target), "step %d targets a rect inside the viewport" % (i + 1),
			"%.0fx%.0f at %.0f,%.0f" % [target.size.x, target.size.y, target.position.x, target.position.y])
		ok(Rect2(Vector2.ZERO, VP).encloses(target1280), "step %d targets a rect inside 1280x800" % (i + 1),
			"%.0f,%.0f" % [target1280.position.x, target1280.position.y])

		var card := rect_of(st["card"])
		var card1280: Rect2 = view_at_1280["card"]
		ok(view.grow(0.5).encloses(card), "step %d keeps its card inside the viewport" % (i + 1))
		ok(Rect2(Vector2.ZERO, VP).encloses(card1280), "step %d keeps its card inside 1280x800" % (i + 1))
		var joy := rect_of(st["joystick"])
		ok(not card.intersects(joy), "step %d does not cover the joystick" % (i + 1))
		ok(not card1280.intersects(rect_of([26.0, VP.y - 238.0, 204.0, 204.0])),
			"step %d does not cover the joystick at 1280x800" % (i + 1))

		var arrow := rect_of(st["arrow"])
		ok(view.grow(0.5).encloses(arrow), "step %d arrow rect is inside the viewport" % (i + 1),
			"%.0fx%.0f" % [arrow.size.x, arrow.size.y])
		var end := Vector2(float(st["arrow_end"][0]), float(st["arrow_end"][1]))
		ok(target.grow(8.0).has_point(end), "step %d arrow lands on the control it explains" % (i + 1))

		var next := rect_of(st["next"])
		var skip := rect_of(st["skip"])
		ok(next.size.y >= 56.0, "step %d Next is 56 px tall" % (i + 1), "%.0f" % next.size.y)
		ok(skip.size.y >= 48.0, "step %d Skip is 48 px tall" % (i + 1), "%.0f" % skip.size.y)
		ok(next.size.x >= 48.0 and skip.size.x >= 48.0, "step %d Next/Skip are finger sized" % (i + 1))
		ok(card.grow(0.5).encloses(next) and card.grow(0.5).encloses(skip),
			"step %d keeps Next and Skip inside the card" % (i + 1))

		ob._btn_next.pressed.emit()
		await process_frame

	ok(not ob.is_open(), "the overlay closes on the last step")
	ok(bool((save_node.get("player") as Dictionary).get("onboarded", false)),
		"finishing the six steps sets onboarded")
	ok(hits.done == 1 and hits.skipped == 0, "exactly one completion signal", "%d/%d" % [hits.done, hits.skipped])
	ok(not ob.should_show(), "a taught save is not offered the tutorial again")
	ok(not ob.show_if_needed(), "show_if_needed stays shut on a taught save")

	# ---------------------------------------------------------------- skip
	save_node.set("player", {"onboarded": false})
	ok(ob.should_show(), "a reset save is offered the tutorial again")
	ob.open()
	await process_frame
	ok(ob.is_open(), "open() brings the overlay back")
	ok(int(ob.state()["step"]) == 1, "open() starts again at step 1")
	ob._btn_skip.pressed.emit()
	await process_frame
	ok(not ob.is_open(), "skip closes the overlay")
	ok(bool((save_node.get("player") as Dictionary).get("onboarded", false)), "skipping also sets onboarded")
	ok(hits.skipped == 1, "skip emits skipped", str(hits.skipped))

	# ---------------------------------------------------------------- ESC
	save_node.set("player", {"onboarded": false})
	ob.open()
	await process_frame
	ok(ob.is_open(), "the overlay re-opens after a skip")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	ob._unhandled_input(esc)
	await process_frame
	ok(not ob.is_open(), "ESC dismisses the overlay")
	ok(bool((save_node.get("player") as Dictionary).get("onboarded", false)), "ESC counts as taught")

	# ---------------------------------------------------------------- re-open from help
	var hud = HUD.new()
	root.add_child(hud)
	await process_frame
	hud.onboarding.game_override = save_node
	save_node.set("player", {"onboarded": true})
	ok(not hud.show_onboarding_if_needed(), "a taught save does not get the tutorial on load")
	var help = hud.get_node_or_null("HelpBtn")
	ok(help != null, "the HUD carries a help/pause control")
	if help != null:
		ok(help.size.x >= 48.0 and help.size.y >= 48.0, "the help control is finger sized",
			"%.0fx%.0f" % [help.size.x, help.size.y])
		help.pressed.emit()
		await process_frame
		ok(hud.onboarding_open(), "the help control re-opens the tutorial")
		ok(int(hud.onboarding_state()["total"]) == 6, "the re-opened tutorial publishes its 6 steps")
		ok(int(hud.onboarding_state()["step"]) == 1, "the re-opened tutorial starts at step 1")
		# a panel that covered the joystick would make the ship unflyable mid-step
		var st2: Dictionary = hud.onboarding_state()
		var joy2: Rect2 = hud.joy.get_global_rect()
		ok(not rect_of(st2["card"]).intersects(joy2), "the card misses the live joystick rect",
			"%.0f,%.0f %.0fx%.0f" % [joy2.position.x, joy2.position.y, joy2.size.x, joy2.size.y])

	# ---------------------------------------------------------------- no save = no crash
	save_node.set("player", {})
	ok(ob.should_show(), "a save without the flag counts as untaught")

	# ---------------------------------------------------------------- source guards
	var src: String = FileAccess.get_file_as_string("res://scripts/ui/onboarding.gd")
	ok(src.contains("\"onboarded\""), "the overlay writes the onboarded flag")
	ok(src.contains("func skip()") and src.contains("func next_step()"), "skip and next are public")
	var hud_src: String = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	ok(hud_src.contains("signal onboarding_requested"), "the HUD exposes onboarding_requested")
	ok(hud_src.contains("func show_onboarding_if_needed()"), "the HUD can trigger it for a new save")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
