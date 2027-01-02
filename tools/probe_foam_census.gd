extends SceneTree
## Foam census at gameplay distance (tools/probe_foam_census.gd).
##
## Boots the real scene, holds the sea at a chosen wind, frames open water from the
## gameplay camera and counts the near-neutral bright pixels — the whitecaps — as a
## share of the sea area. Runs twice: once on the shipped sheet and once with the
## uniform 128-cell grid the previous build used, so "the tessellation did not change
## the foam" is a measured statement and not an assumption.
##
## Usage: DISPLAY=:99 godot --path . --script tools/probe_foam_census.gd -- wind=13.0

const FOAM_MIN_CHANNEL: float = 0.62   # a cap is bright...
const FOAM_MAX_SPREAD: float = 0.10    # ...and near-neutral, unlike the warm glint

var _wind: float = 13.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		var t: String = s.substr(2) if s.begins_with("--") else s
		if t.begins_with("wind="):
			_wind = float(t.substr(5))
	call_deferred("_run")


## Count cap pixels over the whole frame and over the sea-only crop (the bottom 45 %
## of the frame is always water at the gameplay camera).
func _census(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var w: int = img.get_width()
	var h: int = img.get_height()
	var whole: int = 0
	var crop: int = 0
	var crop_n: int = 0
	var y0: int = int(h * 0.55)
	for y in h:
		for x in w:
			var c: Color = img.get_pixel(x, y)
			var mn: float = minf(c.r, minf(c.g, c.b))
			var mx: float = maxf(c.r, maxf(c.g, c.b))
			var is_cap: bool = mn > FOAM_MIN_CHANNEL and (mx - mn) < FOAM_MAX_SPREAD
			if is_cap:
				whole += 1
				if y >= y0:
					crop += 1
			if y >= y0:
				crop_n += 1
	print("CENSUS %-22s wind %.0f  caps=%d  share=%.2f %%  (sea crop %.2f %%)" % [
		tag, _wind, whole, 100.0 * float(whole) / float(w * h),
		100.0 * float(crop) / float(maxi(crop_n, 1))])


func _run() -> void:
	var dev = root.get_node_or_null("GodotDevBridge")
	if dev != null:
		dev.queue_free()
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 10:
		await process_frame
	main.hud.set_dialog({})
	# open water: park the camera on the ship, push the wind through the game's own
	# path so the shader and the CPU model agree
	main.set_process(false)
	main.set_physics_process(false)
	main.cam_rig.dist = 120.0
	var p: Vector2 = main.sim.ship.pos
	main.cam_rig.set_focus(Vector3(p.x, 0.0, p.y), true)
	main.water.set_focus(p)
	main.water.set_wind(_wind, Vector2(0.94, 0.34).normalized())
	main.water.set_wave_time(4.0)
	main.water.set_sun(12.0, 30.0)
	for i in 6:
		main.cam_rig.set_focus(Vector3(p.x, 0.0, p.y), true)
		await process_frame

	await _census("shipped 88-cell sheet")
	main.water.cell = 128
	main.water.setup(main.world, 420.0, 128)
	main.water.set_focus(p)
	main.water.set_wind(_wind, Vector2(0.94, 0.34).normalized())
	main.water.set_wave_time(4.0)
	main.water.set_sun(12.0, 30.0)
	for i in 6:
		main.cam_rig.set_focus(Vector3(p.x, 0.0, p.y), true)
		await process_frame
	await _census("uniform 128-cell sheet")
	quit()
