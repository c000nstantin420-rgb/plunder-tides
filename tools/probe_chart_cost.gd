extends SceneTree

## Timing probe: how expensive is world.height()? The chart's depth wash bakes a
## texel grid over the sheet, so this decides the texel budget.

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var WG = load("res://scripts/world/world_gen.gd")
	var w = WG.new(7)
	var n := 20000
	var t0 := Time.get_ticks_usec()
	var acc := 0.0
	for i in n:
		var x: float = float(i % 200) * 17.0 - 1700.0
		var z: float = float(i / 200) * 19.0 - 900.0
		acc += w.height(x, z)
	var t1 := Time.get_ticks_usec()
	print("height() %d calls = %d us  -> %.2f us/call (acc %.1f)" % [n, t1 - t0, float(t1 - t0) / float(n), acc])
	# chunk_features cost
	var t2 := Time.get_ticks_usec()
	for ci in range(0, 12):
		for cj in range(0, 12):
			w.chunk_features(ci, cj)
	var t3 := Time.get_ticks_usec()
	print("chunk_features 144 cells = %d us" % [t3 - t2])
	var t4 := Time.get_ticks_usec()
	for i in 144:
		w.region(float(i) * 100.0, float(i) * 50.0)
	var t5 := Time.get_ticks_usec()
	print("region 144 calls = %d us" % [t5 - t4])
	quit(0)
