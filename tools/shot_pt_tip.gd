extends SceneTree

## Frame rig for the two tutorial cues main.gd now publishes: the AUTO-HELM tip on the
## step-6 chase and the "IN IRONS" prompt. Boots the real scene, drives the mission to
## step 6 through the live loop, leaves the helm lashed (so the tip fires), then captures
## the frame; a second frame shows the in-irons prompt.
##
## usage: DISPLAY=:99 godot --path . --script tools/shot_pt_tip.gd

var main


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(30)
	main.set_physics_process(false)
	var game = root.get_node_or_null("Game")
	if main.hud.onboarding_open():
		main.hud.onboarding.skip()
	main.hud.set_dialog({})
	# steps 1..5 on live state, the way the mission reads them
	main.sim.ship["sail_open"] = 1.0
	main.sim.ship["speed"] = 3.0
	main.world_time += 0.1
	main._tutorial_step(0.1)
	game.player["course_on"] = true
	game.player["course"] = float(main.sim.ship.heading)
	main.world_time += 0.1
	main._tutorial_step(0.1)
	game.player["point_of_sail"] = "broad_reach"
	for i in 8:
		main.world_time += 0.5
		main._tutorial_step(0.5)
	main.chart.show_chart()
	main.world_time += 0.1
	main._tutorial_step(0.1)
	main.chart.hide_chart()
	main.course.set_target(main.ports[0]["pos"])
	main.world_time += 0.1
	main._tutorial_step(0.1)
	game.player["rations"] = 12.0
	game.player["water"] = 12.0
	main.crew_screen.open(game.player.get("crew", []), main.sim.ship, main._crew_state())
	main.world_time += 0.1
	main._tutorial_step(0.1)
	main.crew_screen.close()
	print("step index=%d id=%s" % [main._tut.index(), String(main._tut.current().get("id", ""))])
	# the tip: helm still lashed, the engage step live
	game.player["course_on"] = true
	game.player["point_of_sail"] = "broad_reach"
	main._update_tip()
	main._tut_sync_card()
	print("tip='%s'" % main._tip)
	for i in 3:
		await frames(1)
		main._update_tip()
	await shot("pt_6_tip.png")
	# in irons
	game.player["point_of_sail"] = "in_irons"
	main.sim.ship["speed"] = 0.5
	main._update_tip()
	for i in 3:
		await frames(1)
		main._update_tip()
	print("tip='%s'" % main._tip)
	await shot("pt_b_in_irons2.png")
	quit(0)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var path: String = ProjectSettings.globalize_path("res://shots/" + name)
	img.save_png(path)
	print("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])
