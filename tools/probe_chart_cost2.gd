extends SceneTree

## Timing probe 2: the chart bakes a depth wash over its sheet. Measure the real cost of
## (a) world.height() per sample, (b) a hoisted analytic depth (islands collected once,
## then distance tests per texel), so the texel budget is a number, not a guess.

class FakeWorld:
	func height(x: float, z: float) -> float:
		return sin(x * 0.001) * 12.0 - 20.0 + cos(z * 0.0013) * 8.0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var WG = load("res://scripts/world/world_gen.gd")
	var w = WG.new(7)
	# collect islands over a 9000 x 3000 sheet once
	var t0 := Time.get_ticks_usec()
	var isls: Array = []
	for cj in range(-6, 1):
		for ci in range(-9, 10):
			for isl in w.chunk_features(ci, cj).get("islands", []):
				isls.append(isl)
	var t1 := Time.get_ticks_usec()
	print("collected %d islands in %d us" % [isls.size(), t1 - t0])

	# (a) height() per sample, hoisted coordinates
	var n := 6000
	var t2 := Time.get_ticks_usec()
	var acc := 0.0
	for i in n:
		var x: float = float(i % 100) * 90.0
		var z: float = float(i / 100) * 90.0
		acc += w.height(x, z)
	var t3 := Time.get_ticks_usec()
	print("height() %d = %d us -> %.2f us/call" % [n, t3 - t2, float(t3 - t2) / float(n)])

	# (b) analytic per texel over the hoisted island list
	var t4 := Time.get_ticks_usec()
	var acc2 := 0.0
	for i in n:
		var x2: float = float(i % 100) * 90.0
		var z2: float = float(i / 100) * 90.0
		var h := -22.0
		for isl in isls:
			var c: Vector2 = isl["center"]
			var dx: float = x2 - c.x
			var dz: float = z2 - c.y
			var r: float = isl["radius"]
			if absf(dx) > r or absf(dz) > r:
				continue
			var d: float = sqrt(dx * dx + dz * dz)
			if d >= r:
				continue
			var t: float = 1.0 - d / r
			h = maxf(h, -22.0 + (float(isl["height"]) + 22.0) * t * t * (3.0 - 2.0 * t))
		acc2 += h
	var t5 := Time.get_ticks_usec()
	print("analytic %d over %d isles = %d us -> %.2f us/texel" % [n, isls.size(), t5 - t4, float(t5 - t4) / float(n)])
	quit(0)
