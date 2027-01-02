extends SceneTree
## Fast render probe (tools/probe_render_split.gd) — CPU vs GPU share of the frame.
##
## Boots the real scene, then measures the frame interval in four configurations:
##   full      : the game as shipped
##   hud_off   : CanvasLayer HUD hidden
##   ocean_off : the water sheet hidden
##   both_off  : neither
## The difference between "full" and "ocean_off" is the ocean's *raster* cost; the
## delta between full and "both_off" is the frame's floor (CPU + raster of ships,
## land, towns).
##
## Usage: DISPLAY=:99 godot --path . --script tools/probe_render_split.gd -- frames=40

var _frames: int = 40
var _res: String = ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		var t: String = s.substr(2) if s.begins_with("--") else s
		if t.begins_with("frames="):
			_frames = int(t.substr(7))
		elif t.begins_with("res="):
			_res = t.substr(4)
	call_deferred("_run")


func _measure(main, label: String) -> Dictionary:
	var times: Array = []
	var last: int = Time.get_ticks_usec()
	for i in _frames:
		await process_frame
		var now: int = Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
	var sorted: Array = times.duplicate()
	sorted.sort()
	var total: float = 0.0
	for v in times:
		total += float(v)
	var out: Dictionary = {
		"label": label,
		"avg": total / float(times.size()),
		"med": float(sorted[int(sorted.size() * 0.5)]),
		"p95": float(sorted[int(sorted.size() * 0.95)]),
		"max": float(sorted[sorted.size() - 1]),
	}
	print("PROBE %-14s avg %8.1f ms  med %8.1f  p95 %8.1f  max %8.1f" % [
		label, out["avg"], out["med"], out["p95"], out["max"]])
	return out


func _run() -> void:
	if _res != "":
		var xy: PackedStringArray = _res.split("x")
		if xy.size() == 2:
			DisplayServer.window_set_size(Vector2i(int(xy[0]), int(xy[1])))
	var dev = root.get_node_or_null("GodotDevBridge")
	if dev != null:
		dev.queue_free()
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 8:
		await process_frame
	main.hud.set_dialog({})
	for i in 12:
		await process_frame

	var res: Array = []
	res.append(await _measure(main, "full"))
	main.hud.visible = false
	res.append(await _measure(main, "hud_off"))
	main.hud.visible = true
	main.water.visible = false
	res.append(await _measure(main, "ocean_off"))
	main.hud.visible = false
	res.append(await _measure(main, "both_off"))
	main.water.visible = true
	main.hud.visible = true
	res.append(await _measure(main, "full_again"))
	print("SPLIT ", JSON.stringify(res))
	quit()
