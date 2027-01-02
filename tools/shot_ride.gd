extends SceneTree
## Offline ride frames: the player skiff on the swell at wind 16, seen from the
## gameplay camera, HUD out of the tree.
##
## usage: DISPLAY=:99 godot --path . --script tools/shot_ride.gd
##
## The rig freezes main's process/physics (a live `_refresh_focus` would yank the
## camera back and re-push the weather) and then drives exactly what main's
## `_physics_process` drives: the same `ShipRide.place()` on the same cached hull
## dict, the same node euler (pitch on z, roll on x), and the water uniforms
## (`set_wind` / `set_wave_time`) that `_refresh_focus` normally pushes. Without the
## two water calls the shader falls back to TIME and the frame shows dead calm.
##
## It prints, per frame: the hull mesh AABB in WORLD y, the sampled wave height at
## the centre, the waterline offset (mesh waterline - sample) and the worst
## penetration the placement reports.

const ShipRide = preload("res://scripts/render/ship_ride.gd")
const Ocean = preload("res://scripts/render/ocean.gd")

const SHOT_DIR := "res://shots/"
const WIND := 16.0
const PHASES: Array = [0.0, 0.9, 1.8]      # seconds between the three wave phases
const DISTS: Array = [60.0, 25.0, 12.0]

var main = null
var water = null
var hull_node = null
var cam_rig = null
var hull: Dictionary = {}
var hull_aabb: AABB = AABB()


func _initialize() -> void:
	call_deferred("_run")


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT %s %dx%d" % [path, img.get_width(), img.get_height()])


## World-space AABB of the hull mesh under the node's transform.
func _hull_world_y(node: Node3D) -> Vector2:
	var lo: float = INF
	var hi: float = -INF
	for i in 8:
		var c: Vector3 = hull_aabb.position + hull_aabb.size * Vector3(
			float(i & 1), float((i >> 1) & 1), float((i >> 2) & 1))
		var w: Vector3 = node.global_transform * c
		lo = minf(lo, w.y)
		hi = maxf(hi, w.y)
	return Vector2(lo, hi)


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 25:
		await process_frame
	main.set_process(false)
	main.set_physics_process(false)
	water = main.water
	cam_rig = main.cam_rig
	# EVERY overlay out of the tree (not just hud): the tutorial card, the chart, the
	# crew screen and the settings panel are their own CanvasLayers, and hiding them
	# has left a card in the capture before. The frame is judged on the hull, so the
	# frame must not carry UI.
	var gone: Array = []
	for c in main.get_children():
		if c is CanvasLayer:
			main.remove_child(c)
			gone.append(String(c.name))
	print("HUD removed from the tree: %s" % ", ".join(PackedStringArray(gone)))
	# open water, still, heading into the swell so the pitch is the interesting one
	var open := Vector2(900.0, 600.0)
	main.sim.ship.pos = open
	if water != null:
		water.set_focus(open)
	if main.terrain != null:
		main.terrain.update(open, 3)
	for k in 20:
		if water != null:
			water.set_focus(open)
		await process_frame
	main.sim.ship.speed = 0.0
	main.sim.ship.heading = 0.0
	var game = root.get_node_or_null("Game")
	if game != null:
		game.player["wind_speed"] = WIND
	hull_node = main._player_node()
	hull = main._ride_hull(hull_node)
	var mi: Node = hull_node.find_child("Hull", true, false)
	if mi != null and mi is MeshInstance3D and (mi as MeshInstance3D).mesh != null:
		hull_aabb = (mi as MeshInstance3D).mesh.get_aabb()
	print("HULL len=%.3f beam=%.3f draft=%.3f deck=%.3f  AABB y=[%.3f, %.3f]" % [
		float(hull["length"]), float(hull["beam"]), float(hull["draft"]),
		float(hull["deck_freeboard"]), hull_aabb.position.y, hull_aabb.position.y + hull_aabb.size.y])
	print("LIMITS pitch=%.2f roll=%.2f lift_max=%.2f" % [
		ShipRide.pitch_limit(float(hull["length"])), ShipRide.roll_limit(float(hull["length"])),
		ShipRide.LIFT_MAX])
	var wdir := Vector2(0.9397, 0.3420)
	var frames: Array = []
	for di in DISTS.size():
		cam_rig.dist = float(DISTS[di])
		cam_rig.pitch_deg = 52.0
		for pi in PHASES.size():
			# three wave phases: advance the clock, re-place, re-focus
			main.world_time = 12.0 + float(pi) * float(PHASES[pi]) + float(di) * 3.1
			if water != null:
				water.set_wind(WIND, wdir)
				water.set_wave_time(main.world_time)
			var center: Vector2 = main.sim.ship.pos
			var wf := func(off: Vector2, tt: float, ww: float) -> float:
				return Ocean.height(center + off, tt, ww)
			var ride: Dictionary = ShipRide.place(wf, WIND, main.world_time, hull,
				float(main.sim.ship.heading))
			hull_node.position = Vector3(center.x, float(ride["y"]), center.y)
			hull_node.rotation.y = PI * 0.5 - float(main.sim.ship.heading)
			hull_node.rotation.z = deg_to_rad(float(ride["pitch_axis_deg"]))
			hull_node.rotation.x = deg_to_rad(float(ride["roll_axis_deg"]))
			# main's _refresh_focus is frozen with its physics, so the rig pushes what
			# it would: the camera focus, the water sheet and the terrain ring.
			if water != null:
				water.set_focus(center)
			if main.terrain != null:
				main.terrain.update(center, 3)
			for k in 6:
				cam_rig.set_focus(Vector3(center.x, 0.0, center.y))
				if water != null:
					water.set_focus(center)
				if main.terrain != null:
					main.terrain.update(center, 3)
				await process_frame
			# The deck quad and the waterline quad, projected into screen space: a
			# frame whose deck carries water pixels is the defect, and this makes it a
			# count instead of an opinion.
			var deck_fb: float = float(hull["deck_freeboard"])
			var half_l: float = float(hull["length"]) * 0.5
			var half_b: float = float(hull["beam"]) * 0.5
			var deck_pts: Array = []
			var rim_pts: Array = []
			for c4 in [Vector3(half_l, deck_fb, -half_b), Vector3(half_l, deck_fb, half_b),
					Vector3(-half_l, deck_fb, half_b), Vector3(-half_l, deck_fb, -half_b)]:
				var sp: Vector2 = cam_rig.cam.unproject_position(hull_node.global_transform * c4)
				deck_pts.append("%.0f,%.0f" % [sp.x, sp.y])
			for c5 in [Vector3(half_l, 0.0, -half_b), Vector3(half_l, 0.0, half_b),
					Vector3(-half_l, 0.0, half_b), Vector3(-half_l, 0.0, -half_b)]:
				var sp2: Vector2 = cam_rig.cam.unproject_position(hull_node.global_transform * c5)
				rim_pts.append("%.0f,%.0f" % [sp2.x, sp2.y])
			print("DECKQUAD d=%d p=%d %s" % [int(DISTS[di]), pi, " ".join(PackedStringArray(deck_pts))])
			print("RIMQUAD  d=%d p=%d %s" % [int(DISTS[di]), pi, " ".join(PackedStringArray(rim_pts))])
			var wy: Vector2 = _hull_world_y(hull_node)
			var h_centre: float = Ocean.height(center, main.world_time, WIND)
			var line: String = "FRAME d=%d p=%d  aabb_y=[%.3f,%.3f]  wave=%.3f  waterline=%.3f (off %+.3f)  lift=%.3f  pitch=%.2f roll=%.2f  pen=%.3f deck_pen=%.3f"
			print(line % [int(DISTS[di]), pi, wy.x, wy.y, h_centre, float(ride["waterline_y"]),
				float(ride["waterline_y"]) - h_centre, float(ride["lift"]),
				float(ride["pitch"]), float(ride["roll"]), float(ride["penetration"]),
				float(ride["deck_penetration"])])
			var path: String = "%sride_w%02d_d%02d_p%d.png" % [SHOT_DIR, int(WIND), int(DISTS[di]), pi]
			await _shot(path)
			frames.append(path)
			# Same frame with the sea and the land hidden: the hull silhouetted against
			# the sky. The pair lets a test (or a human) count the pixels of the hull's
			# own outline that the beauty frame paints with WATER — the exact defect
			# ("das Wasser geht durch das Schiff"), measured instead of asserted.
			if pi == 1:
				var kept_water: bool = water != null and water.visible
				var kept_land: bool = main.terrain != null and main.terrain.visible
				if water != null:
					water.visible = false
				if main.terrain != null:
					main.terrain.visible = false
				for k in 3:
					cam_rig.set_focus(Vector3(center.x, 0.0, center.y))
					await process_frame
				var mpath: String = "%sride_mask_d%02d_p%d.png" % [SHOT_DIR, int(DISTS[di]), pi]
				await _shot(mpath)
				if water != null:
					water.visible = kept_water
				if main.terrain != null:
					main.terrain.visible = kept_land
	print("FRAMES %d" % frames.size())
	quit(0)
