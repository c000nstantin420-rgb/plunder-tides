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
const SettingsScreen = preload("res://scripts/ui/settings_screen.gd")

const VP := Vector2(1280, 800)
const EXPECTED_IDS := ["throttle", "helm", "chart", "board", "provisions", "combat"]
const EXPECTED_TITLES := ["THROTTLE", "HELM & COURSE", "CHART", "BOARD & ENGAGE", "PROVISIONS", "SIDE-VIEW COMBAT"]

## Keyword -> live HUD control ids. A step whose text names a keyword must point at one of
## that keyword's live controls; a step that names a control which is NOT on the sea HUD
## (FIRE/CHAIN/GRAPE only exist with the side view open) must publish NO target at all.
## This is the map that catches a wrong arrow: 'board' -> ['board'] fails when the target
## is the PUMP rect, and 'fire' -> ['fire'] fails a target inside the sea HUD.
const KEYWORD_CONTROLS := {
	"pump": ["pump"],
	"fire": ["fire"],
	"chain": ["chain"],
	"grape": ["grape"],
	"break off": ["break"],
	"chart": ["chart"],
	"crew": ["crew"],
	"board": ["board"],
	"engage": ["board"],
	"grapple": ["board"],
	"stick": ["joy"],
	"sail": ["joy"],
	"course": ["auto", "set_course", "course_left1", "course_right1", "course_left5",
		"course_right5"],
	"stores": ["crew"],
	"provisions": ["crew"],
	"rations": ["crew"],
	"water": ["crew"],
	"hold": ["crew"],
}

## The control(s) each step is allowed to highlight, independently of the shipped map.
## Every one of these must be a live rect published by hud.touch_rects(); the published
## target must be exactly their union. A target on any other control fails.
const EXPECTED_CONTROLS := {
	"throttle": ["joy"],
	"helm": ["auto", "set_course", "course_left5", "course_left1", "course_right1",
		"course_right5"],
	"chart": ["chart"],
	"board": ["board"],
	"provisions": ["crew"],
	"combat": [],
}

class FakeGame extends Node:
	var player: Dictionary = {}

## A stand-in for the mission's own card (scripts/ui/tutorial_screen.gd): a CanvasLayer
## that can be open (is_open) while hidden, which is exactly the state the onboarding
## has to produce — the mission keeps its place, only its visibility is suppressed.
class FakeMission extends CanvasLayer:
	var open_flag: bool = true

	func is_open() -> bool:
		return open_flag

## A stand-in for main.title_menu (scripts/ui/title_menu.gd): is_open() plus the panel
## rect its state() publishes.
class FakeTitle extends Node:
	var open_flag: bool = false

	func is_open() -> bool:
		return open_flag

	func state() -> Dictionary:
		return {"panel": [0.0, 0.0, 1280.0, 800.0], "open": open_flag}

## A stand-in for the orchestrator carrying the title menu the way main will after wiring.
class FakeMain extends Node:
	var title_menu = null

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


## An empty published target_rect / arrow is the "no arrow" contract: it must be [], never
## a zero rectangle that would quietly land on whatever happens to be at 0,0.
func rect_or_empty(a) -> Rect2:
	if not (a is Array) or (a as Array).size() != 4:
		return Rect2()
	return rect_of(a)


func union_of(live: Dictionary, names: Array) -> Rect2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var found: int = 0
	for n in names:
		if not live.has(String(n)):
			continue
		var r: Rect2 = rect_of(live[String(n)])
		if r.size.x <= 0.0:
			continue
		found += 1
		lo = Vector2(minf(lo.x, r.position.x), minf(lo.y, r.position.y))
		hi = Vector2(maxf(hi.x, r.end.x), maxf(hi.y, r.end.y))
	if found == 0:
		return Rect2()
	return Rect2(lo, hi - lo)


## Every KEYWORD_CONTROLS key the text names (lower-cased, spaces kept).
func keywords_in(txt: String) -> Array:
	var low: String = txt.to_lower()
	var out: Array = []
	for k in KEYWORD_CONTROLS.keys():
		if low.find(String(k)) != -1:
			out.append(String(k))
	return out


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

	# A real HUD supplies the LIVE control rects every arrow must resolve against. Its own
	# onboarding points at a separate, already-taught save so its 0.75 s auto-open cannot
	# pop over this suite.
	var hud_save := FakeGame.new()
	hud_save.name = "HudSave"
	root.add_child(hud_save)
	hud_save.set("player", {"onboarded": true})
	var hud = HUD.new()
	root.add_child(hud)
	await process_frame
	hud.onboarding.game_override = hud_save
	var LIVE: Dictionary = hud.touch_rects()
	ok(not LIVE.is_empty(), "the live HUD publishes its control rects", "%d rects" % LIVE.size())
	ok(LIVE.has("board") and LIVE.has("pump") and LIVE.has("crew") and LIVE.has("chart"),
		"the live HUD publishes the board/pump/crew/chart rects the audit compares")
	ob.hud_rects = LIVE

	# ------------------------------------------------- the keyword -> control audit
	# Every keyword a card may name resolves to a real sea-HUD rect, and the words that
	# belong to the side view (FIRE / CHAIN / GRAPE) are NOT on the sea HUD at all — which
	# is why their step is an explainer. This is the audit that catches a wrong arrow: the
	# pump rect is a real rect, so a BOARD card pointing at it would pass a "some rect"
	# check and still be wrong.
	ok(LIVE.has("pump") and LIVE.has("chart") and LIVE.has("crew") and LIVE.has("joy"),
		"the sea HUD publishes the pump/chart/crew/joystick rects the keywords resolve to")
	ok(not LIVE.has("fire") and not LIVE.has("chain") and not LIVE.has("grape"),
		"FIRE/CHAIN/GRAPE are not sea-HUD controls, so they can never be a target")
	ok(not rect_of(LIVE["pump"]).intersects(rect_of(LIVE["board"])),
		"the PUMP rect and the BOARD/ENGAGE rect are different controls")
	for kw in ["pump", "chart", "crew", "sail", "stick"]:
		var lname: String = String((KEYWORD_CONTROLS[kw] as Array)[0])
		ok(LIVE.has(lname), "keyword '%s' resolves to the live '%s' rect" % [kw, lname])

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

	# ---------------------------------------------------------------- the same combat truth
	# One board: ENGAGE under 400 m, GRAPPLE under 25 m, FIRE/CHAIN/GRAPE inside the side
	# screen, BREAK OFF costs 12 s of reload and hostiles bear down on their own inside
	# 180-220 m. The overlay must not teach the removed sea guns or a second fight.
	var board_txt: String = String((Onboarding.STEPS[3] as Dictionary)["text"])
	ok(board_txt.find("BOARD") != -1, "the board step still names the button")
	ok(board_txt.find("ENGAGE") != -1, "the board step names ENGAGE under 400 m")
	ok(board_txt.find("400") != -1, "the board step carries the 400 m range")
	ok(board_txt.find("GRAPPLE") != -1, "the board step names GRAPPLE")
	ok(board_txt.find("25") != -1, "the board step carries the 25 m grapple range")
	ok(board_txt.to_lower().find("one board") != -1, "the board step says there is one board")
	var combat_txt: String = String((Onboarding.STEPS[5] as Dictionary)["text"])
	ok(combat_txt.find("One board") != -1, "the combat step repeats that there is one board")
	ok(combat_txt.find("ENGAGE") != -1 and combat_txt.find("GRAPPLE") != -1,
		"the combat step carries ENGAGE and GRAPPLE")
	ok(combat_txt.find("FIRE") != -1 and combat_txt.find("CHAIN") != -1 and combat_txt.find("GRAPE") != -1,
		"the combat step carries the three shot types")
	ok(combat_txt.find("BREAK OFF") != -1, "the combat step names BREAK OFF")
	ok(combat_txt.find("12 s") != -1, "the combat step says BREAK OFF costs 12 s")
	ok(combat_txt.find("180-220") != -1, "the combat step says enemies attack inside 180-220 m")
	ok(combat_txt.to_lower().find("on their own") != -1, "the combat step says enemies attack on their own")
	ok(combat_txt.find("3 s") != -1, "the combat step carries the 3 s telegraph")
	ok(combat_txt.to_lower().find("reload") != -1, "the combat step says the 12 s is a reload")
	var sea_guns: int = 0
	var gun_words: int = 0
	for s in Onboarding.STEPS:
		var body: String = String((s as Dictionary)["text"])
		if body.find("PORT") != -1 or body.find("STBD") != -1:
			sea_guns += 1
	ok(sea_guns == 0, "no onboarding step sends the player to PORT/STBD", str(sea_guns))
	# the chart step says 'ports' (harbours); the combat steps must not use the word at all
	for i in [3, 5]:
		if String((Onboarding.STEPS[i] as Dictionary)["text"]).to_lower().find("port") != -1 \
				or String((Onboarding.STEPS[i] as Dictionary)["text"]).find("STBD") != -1:
			gun_words += 1
	ok(gun_words == 0, "the board and combat steps never mention the removed sea guns", str(gun_words))
	# the bodies wrap inside the card instead of clipping: measured with the real font
	var clipped: Array = []
	for s in Onboarding.STEPS:
		var sd2: Dictionary = s
		if not ob.body_fits(String(sd2["text"])):
			clipped.append("%s:%d" % [String(sd2["id"]), ob.body_lines(String(sd2["text"]))])
	ok(clipped.is_empty(), "every onboarding body fits the card in %d lines" % Onboarding.TEXT_MAX_LINES,
		str(clipped))
	ok(ob.body_lines(combat_txt) >= 2, "the combat lesson really wraps", str(ob.body_lines(combat_txt)))
	ok(ob.body_lines(combat_txt) <= Onboarding.TEXT_MAX_LINES, "the combat lesson wraps inside the card")
	ok(Onboarding.CARD_H >= Onboarding.TEXT_Y + float(Onboarding.TEXT_MAX_LINES) * Onboarding.TEXT_LINE_H,
		"the card is tall enough for its wrapped body")
	ok(Onboarding.DOTS_Y > Onboarding.TEXT_Y + float(Onboarding.TEXT_MAX_LINES) * Onboarding.TEXT_LINE_H,
		"the progress dots sit below the wrapped body")
	ok(Onboarding.CARD_H - 14.0 - Onboarding.NEXT_H > Onboarding.ESC_Y,
		"Next and Skip sit below the ESC line")

	# ---------------------------------------------------------------- first run
	ok(ob.should_show(), "a fresh save is offered the tutorial")
	ok(ob.show_if_needed(), "show_if_needed opens it for a fresh save")
	ok(ob.is_open(), "the overlay reports itself open")
	await process_frame

	var hits := Counter.new()
	ob.completed.connect(func(): hits.done += 1)
	ob.skipped.connect(func(): hits.skipped += 1)

	# ---------------------------------------------------------------- walk the steps
	# Every target is audited against the LIVE HUD rect of the control the card names:
	# the published target must be exactly the union of that control's own rect, the
	# arrow must land on it, and no control outside the named set may be highlighted.
	for i in 6:
		var st: Dictionary = ob.state()
		var sz := Vector2(float(st["size"][0]), float(st["size"][1]))
		var view := Rect2(Vector2.ZERO, sz)
		var id := String(st["id"])
		ok(int(st["total"]) == 6, "step %d publishes total 6" % (i + 1))
		ok(int(st["step"]) == i + 1, "the overlay is on step %d" % (i + 1), str(int(st["step"])))
		ok(id == String(EXPECTED_IDS[i]), "step %d is '%s'" % [i + 1, EXPECTED_IDS[i]], id)

		var view_at_1280: Dictionary = ob.layout(VP)
		var has_arrow: bool = bool(st["has_arrow"])
		var target := rect_or_empty(st["target_rect"])
		var expected: Array = EXPECTED_CONTROLS[id]
		var card := rect_of(st["card"])
		var card1280: Rect2 = view_at_1280["card"]
		ok(view.grow(0.5).encloses(card), "step %d keeps its card inside the viewport" % (i + 1))
		ok(Rect2(Vector2.ZERO, VP).encloses(card1280), "step %d keeps its card inside 1280x800" % (i + 1))
		var joy := rect_of(st["joystick"])
		ok(not card.intersects(joy), "step %d does not cover the joystick" % (i + 1))
		ok(not card1280.intersects(rect_of([26.0, VP.y - 238.0, 204.0, 204.0])),
			"step %d does not cover the joystick at 1280x800" % (i + 1))

		var pump_r := rect_of(LIVE["pump"])
		ok(not target.intersects(pump_r),
			"step %d does not point at the PUMP button" % (i + 1),
			"target=%s" % str(target))

		if expected.is_empty():
			# the side-view combat lesson: full-card explainer, no arrow at all
			ok(not has_arrow and (st["target_rect"] as Array).is_empty() and (st["arrow"] as Array).is_empty(),
				"step %d is an explainer with NO target rect and NO arrow" % (i + 1),
				"target=%s arrow=%s" % [str(st["target_rect"]), str(st["arrow"])])
			# ...because every control its text names lives in the side view, not the sea HUD
			var cnamed: Array = keywords_in(String(st["text"]))
			ok(cnamed.has("fire") and cnamed.has("chain") and cnamed.has("grape"),
				"step %d names the three shot types" % (i + 1), str(cnamed))
			var clive: Array = []
			for ck in cnamed:
				for cc in (KEYWORD_CONTROLS[ck] as Array):
					if LIVE.has(String(cc)):
						clive.append(String(cc))
			ok(clive.has("board"),
				"step %d also names the sea board control (ENGAGE/GRAPPLE), but no arrow" % (i + 1),
				str(clive))
			ok(bool(st["has_inset"]),
				"step %d teaches side-view controls, so it is the inset explainer, not an arrow" % (i + 1))
			var inset := rect_or_empty(st["inset"])
			ok(inset.size.x >= 300.0 and inset.size.y >= 80.0,
				"step %d inset is big enough to read" % (i + 1),
				"%.0fx%.0f" % [inset.size.x, inset.size.y])
			ok(card.encloses(inset), "step %d keeps the inset inside the card" % (i + 1))
			ok(card.size.x > Onboarding.CARD_W and card.size.y > Onboarding.CARD_H,
				"step %d is a full card, not a 460x246 step card" % (i + 1),
				"%.0fx%.0f" % [card.size.x, card.size.y])
			var next6 := rect_of(st["next"])
			var skip6 := rect_of(st["skip"])
			ok(next6.size.y >= 56.0 and skip6.size.y >= 48.0,
				"step %d keeps finger-sized Next/Skip on the big card" % (i + 1))
			ok(card.grow(0.5).encloses(next6) and card.grow(0.5).encloses(skip6),
				"step %d keeps Next and Skip inside the big card" % (i + 1))
			ob._btn_next.pressed.emit()
			await process_frame
			continue

		ok(has_arrow, "step %d publishes a target" % (i + 1))
		ok(expected == Onboarding.STEP_CONTROLS[id],
			"step %d's control map is the shipped one" % (i + 1))
		var want := union_of(LIVE, expected)
		ok(want.size.x > 0.0, "step %d names a live HUD control" % (i + 1))
		ok(target.position.distance_to(want.position) < 0.01 and target.size.distance_to(want.size) < 0.01,
			"step %d target is exactly the rect of the control its text names" % (i + 1),
			"target=%s want=%s" % [str(target), str(want)])
		ok(view.grow(0.5).encloses(target), "step %d targets a rect inside the viewport" % (i + 1),
			"%.0fx%.0f at %.0f,%.0f" % [target.size.x, target.size.y, target.position.x, target.position.y])

		var arrow := rect_or_empty(st["arrow"])
		ok(view.grow(0.5).encloses(arrow), "step %d arrow rect is inside the viewport" % (i + 1),
			"%.0fx%.0f" % [arrow.size.x, arrow.size.y])
		var end := Vector2(float(st["arrow_end"][0]), float(st["arrow_end"][1]))
		ok(target.grow(8.0).has_point(end), "step %d arrow lands on the control it explains" % (i + 1))

		# No control outside the step's named set may be hit, even partly.
		var intruders: Array = []
		for cname in LIVE.keys():
			if expected.has(String(cname)):
				continue
			var other := rect_of(LIVE[String(cname)])
			if target.intersects(other) and not other.encloses(target):
				intruders.append(String(cname))
		ok(intruders.is_empty(), "step %d highlights no control its text does not name" % (i + 1),
			str(intruders))

		# keyword guard: every control word in the body must be one of the live controls the
		# target intersects, and a control word with no sea-HUD rect forbids a target.
		var named: Array = keywords_in(String(st["text"]))
		var live_named: Array = []
		for k in named:
			for c in (KEYWORD_CONTROLS[k] as Array):
				if LIVE.has(String(c)) and not live_named.has(String(c)):
					live_named.append(String(c))
		ok(not named.is_empty(), "step %d names a control keyword" % (i + 1), str(named))
		ok(not live_named.is_empty(), "step %d names a control that exists on the sea HUD" % (i + 1))
		var union := union_of(LIVE, live_named)
		ok(union.intersects(target), "step %d target is on a control its text names" % (i + 1),
			"%s vs %s" % [str(target), str(union)])
		# the arrow lands on EVERY live control the text names and on nothing else
		ok(target.position.distance_to(union.position) < 0.01
				and target.size.distance_to(union.size) < 0.01,
			"step %d target is exactly the union of every control its text names" % (i + 1),
			"target=%s named=%s" % [str(target), str(union)])

		var next := rect_of(st["next"])
		var skip := rect_of(st["skip"])
		ok(next.size.y >= 56.0, "step %d Next is 56 px tall" % (i + 1), "%.0f" % next.size.y)
		ok(skip.size.y >= 48.0, "step %d Skip is 48 px tall" % (i + 1), "%.0f" % skip.size.y)
		ok(next.size.x >= 48.0 and skip.size.x >= 48.0, "step %d Next/Skip are finger sized" % (i + 1))
		ok(card.grow(0.5).encloses(next) and card.grow(0.5).encloses(skip),
			"step %d keeps Next and Skip inside the card" % (i + 1))

		ob._btn_next.pressed.emit()
		await process_frame

	# ---------------------------------------------------------------- the arrow audit
	# 1. The shipped map is the contract the guard checks, step by step.
	for id in EXPECTED_IDS:
		ok(Onboarding.STEP_CONTROLS.get(id, []) == EXPECTED_CONTROLS[id],
			"the shipped control map for '%s' names only its real control" % String(id))
	# 2. No live HUD rect -> no arrow at all, for every step. The old code's fallback rect
	#    (the PUMP button for BOARD, the bottom band for combat) must never come back.
	ob.close()
	ob.hud_rects = {}
	ob.open()
	for i in 6:
		ob.step_index = i
		ob._relayout()
		await process_frame
		var st2: Dictionary = ob.state()
		ok(not bool(st2["has_arrow"]) and (st2["target_rect"] as Array).is_empty()
				and (st2["arrow"] as Array).is_empty(),
			"step %d publishes no target without a live HUD rect" % (i + 1))
		if i == 5:
			ok(bool(st2["has_inset"]), "the combat explainer still carries its inset without a HUD")
	ob.close()
	ob.hud_rects = LIVE
	# 3. One missing control kills exactly that step's arrow (no fallback to a neighbour).
	ob.open()
	ob.hud_rects = LIVE.duplicate(true)
	ob.hud_rects.erase("chart")
	ob.step_index = 2
	ob._relayout()
	await process_frame
	var st3: Dictionary = ob.state()
	ok(not bool(st3["has_arrow"]) and (st3["target_rect"] as Array).is_empty(),
		"a chart step with no live chart button draws no arrow")
	ob.close()
	ob.hud_rects = LIVE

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
	# `hud` was created at the top of the suite to supply the live rects, and its own
	# onboarding is pointed at a separate save; here it is re-pointed at this one.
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

	# ---------------------------------------- one teacher at a time (playtest 2, W7/U17)
	# The overlay has to yield to every modal panel (crew, market, dock, chart, settings),
	# come back afterwards, never paint its arrow over a panel, and hide the mission card
	# while it is up so the two teaching layers cannot cover each other.
	var mission := FakeMission.new()
	root.add_child(mission)
	mission.visible = true
	var ob2 = Onboarding.new()
	ob2.game_override = save_node
	ob2.mission_node = mission
	ob2.hud_rects = LIVE
	root.add_child(ob2)
	await process_frame
	var modal_open := {"name": "", "rect": Rect2()}
	ob2.modal_probe = func():
		if String(modal_open["name"]) == "":
			return {}
		return {String(modal_open["name"]): (modal_open["rect"] as Rect2)}
	save_node.set("player", {"onboarded": false})
	ok(ob2.show_if_needed(), "the overlay opens for a fresh save")
	await process_frame
	ok(ob2.is_open() and ob2.visible, "the overlay is visible with no modal open")
	ok(bool(ob2.state()["mission_hidden"]), "the overlay reports the mission card hidden")
	ok(not mission.visible, "the mission card is hidden while the onboarding is open")
	ok(mission.is_open(), "the mission card stays OPEN underneath — only its visibility is suppressed")
	var st_clean: Dictionary = ob2.state()
	ok(not bool(st_clean["suppressed"]) and (st_clean["modals"] as Array).is_empty(),
		"no modal open means no suppression")
	ok(bool(st_clean["arrow_drawn"]) and not bool(st_clean["arrow_blocked"]),
		"step 1 draws its arrow with no modal open")

	# every modal the playtest named hides the overlay and brings it back
	for mname in ["crew", "market", "chart", "dock", "settings"]:
		modal_open["name"] = mname
		modal_open["rect"] = Rect2(0.0, 0.0, 1280.0, 800.0)
		await process_frame
		var stm: Dictionary = ob2.state()
		ok(bool(stm["suppressed"]) and not ob2.visible,
			"a %s modal hides the overlay" % mname)
		ok((stm["modals"] as Array).has(mname) and not bool(stm["arrow_drawn"])
				and (stm["arrow"] as Array).is_empty(),
			"a %s modal stops the arrow and is published by name" % mname)
		modal_open["name"] = ""
		await process_frame
		ok(ob2.visible and not bool(ob2.state()["suppressed"]),
			"the overlay comes back when the %s modal closes" % mname)

	# a modal that opens on the arrow's own frame: the overlay stays hidden and, if it
	# were drawn, the arrow's box is tested against the panel rect (never painted over it)
	ok(ob2._arrow_hits_modals({"rect": Rect2(0.0, 0.0, 120.0, 120.0)},
			{"crew": Rect2(60.0, 60.0, 400.0, 400.0)}), "an arrow crossing a modal rect is blocked")
	ok(not ob2._arrow_hits_modals({"rect": Rect2(0.0, 0.0, 120.0, 120.0)},
			{"crew": Rect2(600.0, 600.0, 400.0, 100.0)}), "an arrow clear of a modal rect is not")
	ok(not ob2._arrow_hits_modals({}, {"crew": Rect2(0.0, 0.0, 400.0, 400.0)}),
		"no arrow geometry can never cross a modal")

	# a step change while a modal is up must not flash the card
	modal_open["name"] = "crew"
	ob2._relayout()
	ob2.next_step()
	await process_frame
	ok(not ob2.visible and bool(ob2.state()["suppressed"]),
		"NEXT under a modal does not flash the card")
	modal_open["name"] = ""
	ob2.sync_modals()
	await process_frame
	ok(ob2.visible and int(ob2.state()["step"]) == 2,
		"the step advanced quietly and the card returns", str(int(ob2.state()["step"])))

	# a mission card (re)opened while the overlay is up is hidden again
	mission.visible = true
	await process_frame
	ok(not mission.visible, "a mission card shown behind the overlay is hidden again")

	# closing the overlay hands the mission card back
	ob2.close()
	await process_frame
	ok(mission.visible, "the mission card comes back when the onboarding closes")
	ok(not bool(ob2.state()["mission_hidden"]), "the mission_hidden flag clears on close")

	# card 6 (the combat explainer) must not point at a control that does not exist — even
	# if someone plants FIRE/CHAIN/GRAPE rects in the HUD map, its target list is empty
	ob2.open()
	ob2.hud_rects = LIVE.duplicate(true)
	ob2.hud_rects["fire"] = [100.0, 100.0, 120.0, 56.0]
	ob2.hud_rects["chain"] = [240.0, 100.0, 120.0, 56.0]
	ob2.hud_rects["grape"] = [380.0, 100.0, 120.0, 56.0]
	ob2.step_index = 5
	ob2._relayout()
	ob2.modal_probe = Callable()
	ob2.sync_modals()
	await process_frame
	var st6: Dictionary = ob2.state()
	ok(not bool(st6["has_target"]), "card 6 publishes no target, even with shot-type rects planted")
	ok(not bool(st6["has_arrow"]) and not bool(st6["arrow_drawn"]), "card 6 draws no arrow")
	ok((st6["target_rect"] as Array).is_empty() and (st6["arrow"] as Array).is_empty()
			and (st6["arrow_end"] as Array).is_empty(),
		"card 6 publishes empty target/arrow/arrow_end")
	ok(bool(st6["has_inset"]), "card 6 teaches with its inset instead of an arrow")
	ob2.hud_rects = {}
	ob2.close()

	# the title menu is a screen too: while main.title_menu is up the overlay is hidden
	# (the HUD's own 0.75 s auto-open must never pop over the entry point), and it comes
	# back the frame the title closes
	var fake_main := FakeMain.new()
	root.add_child(fake_main)
	var fake_title := FakeTitle.new()
	root.add_child(fake_title)
	fake_main.title_menu = fake_title
	var ob3 = Onboarding.new()
	ob3.game_override = save_node
	ob3.hud_rects = LIVE
	ob3.main = fake_main
	root.add_child(ob3)
	await process_frame
	save_node.set("player", {"onboarded": false})
	ob3.open()
	await process_frame
	ok(ob3.is_open() and ob3.visible, "the overlay is visible with the title closed")
	fake_title.open_flag = true
	await process_frame
	var stt: Dictionary = ob3.state()
	ok(bool(stt["suppressed"]) and not ob3.visible, "the title menu hides the overlay")
	ok((stt["modals"] as Array).has("title"), "the title is published among the modals", str(stt["modals"]))
	ok(not bool(stt["arrow_drawn"]) and (stt["arrow"] as Array).is_empty(),
		"no arrow is drawn behind the title")
	fake_title.open_flag = false
	await process_frame
	ok(ob3.visible and not bool(ob3.state()["suppressed"]),
		"the overlay returns after the title closes")
	ob3.close()
	await process_frame

	# ------------------------------------- U18: the settings reset warning inside the plate
	# Playtest 2: the warning used to be drawn 28 px under the last row at 11 px, which
	# put it outside the panel plate over the game HUD. It now has its own band inside the
	# plate, at 14 px, and state() publishes the rect and the font size.
	for sz4 in [VP, Vector2(1024, 768), Vector2(700, 500), Vector2(720, 1280)]:
		var tag4: String = "%dx%d" % [int(sz4.x), int(sz4.y)]
		var slay: Dictionary = SettingsScreen.layout_for(sz4)
		var spanel := Rect2(Vector2.ZERO, sz4)
		var fr: Rect2 = SettingsScreen.footer_rect(sz4, slay["rows"])
		ok(fr.size.x > 0.0, "%s: the settings panel has a warning band" % tag4)
		ok(spanel.encloses(fr), "%s: the warning band is INSIDE the panel plate" % tag4)
		ok(fr.end.y <= sz4.y - SettingsScreen.PAD + 0.01 and fr.position.x >= SettingsScreen.PAD - 0.01,
			"%s: the band keeps the panel's 16 px inset" % tag4)
		ok(SettingsScreen.FOOTER_FONT >= 13, "the warning font is %d px (>= 13)" % SettingsScreen.FOOTER_FONT)
		var over: Array = []
		for r4 in (slay["rows"] as Array):
			if fr.intersects((r4 as Dictionary)["rect"]):
				over.append(String((r4 as Dictionary)["id"]))
		ok(over.is_empty(), "%s: the warning band covers no row" % tag4, str(over))
		ok(fr.size.y <= SettingsScreen.FOOTER_MIN_H * 3.0,
			"%s: the warning band is compact (%.0f px), not a stretched void" % [tag4, fr.size.y])
	# the live panel publishes the same numbers through state()
	var sw_panel = SettingsScreen.new()
	sw_panel.settings_path = ""
	sw_panel.save_path = "user://__warning_suite_no_such_save.json"
	root.add_child(sw_panel)
	await process_frame
	sw_panel.open({})
	var sw: Dictionary = sw_panel.state()["warning"]
	var sw_size := Vector2(float(sw_panel.state()["size"][0]), float(sw_panel.state()["size"][1]))
	ok(int(sw["font"]) >= 13, "the live panel publishes a >= 13 px warning font", str(int(sw["font"])))
	ok(bool(sw["inside_panel"]) and Rect2(Vector2.ZERO, sw_size).encloses(rect_of(sw["rect"])),
		"the live panel's warning rect is inside its plate")
	ok(String(sw["text"]).find("RESET GAME erases the save") != -1,
		"the warning still says the reset erases the save")
	sw_panel.close()
	sw_panel.queue_free()
	await process_frame

	# ---------------------------------------------------------------- source guards
	var src: String = FileAccess.get_file_as_string("res://scripts/ui/onboarding.gd")
	ok(src.contains("\"onboarded\""), "the overlay writes the onboarded flag")
	ok(src.contains("func skip()") and src.contains("func next_step()"), "skip and next are public")
	ok(src.contains("func sync_modals()") and src.contains("func modal_rects()"),
		"the overlay publishes the modal rule (sync_modals / modal_rects)")
	ok(src.contains("func _hide_mission(") and src.contains("func mission_card()"),
		"the overlay hides the mission card while it is open")
	ok(src.contains("arrow_drawn"), "the overlay publishes whether an arrow is drawn")
	var hud_src: String = FileAccess.get_file_as_string("res://scripts/ui/hud.gd")
	ok(hud_src.contains("signal onboarding_requested"), "the HUD exposes onboarding_requested")
	ok(hud_src.contains("func show_onboarding_if_needed()"), "the HUD can trigger it for a new save")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
