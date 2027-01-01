extends SceneTree
## ship_ride tuning probe (wave 11). Not part of the suite.
##   godot --headless --path . --script tools/probe_ride.gd

const Ocean = preload("res://scripts/render/ocean.gd")
const ShipRide = preload("res://scripts/render/ship_ride.gd")


func _initialize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9911
	var pts: Array = []
	for i in 200:
		pts.append([Vector2(rng.randf_range(-300.0, 300.0), rng.randf_range(-300.0, 300.0)),
			rng.randf_range(0.0, 30.0)])
	for w in [10.0, 13.0, 16.0]:
		for length in [8.0, 12.0, 14.0, 18.0, 24.0]:
			var worst5: float = INF
			var worst9: float = -INF
			var worst_c: float = 0.0
			var pitch_clamped: int = 0
			var roll_clamped: int = 0
			var sum_abs_pitch: float = 0.0
			var sum_abs_roll: float = 0.0
			var max_pitch: float = 0.0
			var max_roll: float = 0.0
			for it in pts:
				var c: Vector2 = it[0]
				var tt: float = it[1]
				var wf := func(off: Vector2, tk: float, wk: float) -> float:
					return Ocean.height(c + off, tk, wk)
				var pr: Dictionary = ShipRide.pose(wf, w, tt, length)
				var hp: Array = ShipRide.hull_points(length)
				var c5: float = ShipRide.min_clearance(pr, wf, w, tt, hp)
				worst5 = minf(worst5, c5)
				worst_c = maxf(worst_c, absf(float(pr["heave"]) - Ocean.height(c, tt, w)))
				# a denser set along the centreline and bilge
				var dense: Array = []
				var half: float = length * 0.5
				var side: float = ShipRide._beam(length) * 0.5
				for k in 9:
					var f: float = (float(k) / 8.0 - 0.5) * 2.0
					dense.append(Vector2(f * half, 0.0))
					dense.append(Vector2(f * half, side))
					dense.append(Vector2(f * half, -side))
				var c9: float = ShipRide.min_clearance(pr, wf, w, tt, dense)
				worst9 = maxf(worst9, -c9)
				if absf(float(pr["pitch"])) >= 6.999:
					pitch_clamped += 1
				if absf(float(pr["roll"])) >= 8.999:
					roll_clamped += 1
				sum_abs_pitch += absf(float(pr["pitch"]))
				sum_abs_roll += absf(float(pr["roll"]))
				max_pitch = maxf(max_pitch, absf(float(pr["pitch"])))
				max_roll = maxf(max_roll, absf(float(pr["roll"])))
			print("wind %.0f len %.0f: heave err %.4f  worst 5pt clearance %.3f  worst dense %.3f  pitch max %.2f mean %.2f clamp %d  roll max %.2f mean %.2f clamp %d" % [
				w, length, worst_c, worst5, worst9, max_pitch, sum_abs_pitch / 200.0, pitch_clamped,
				max_roll, sum_abs_roll / 200.0, roll_clamped])
	print("DONE")
	quit(0)
