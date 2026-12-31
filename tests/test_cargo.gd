extends SceneTree
## Tests for scripts/ship/cargo.gd

const Cargo = preload("res://scripts/ship/cargo.gd")

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func ok(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL %s %s" % [label, detail])


func _run() -> void:
	var c := {"rum": 5, "sugar": 3}
	ok(Cargo.used(c) == 8, "used sums the stacks", str(Cargo.used(c)))
	ok(Cargo.free_slots(c, 10) == 2, "free is cap minus used", str(Cargo.free_slots(c, 10)))
	ok(Cargo.free_slots(c, 4) == 0, "free never goes negative", str(Cargo.free_slots(c, 4)))
	ok(absf(Cargo.load_ratio(c, 16) - 0.5) < 0.0001, "load ratio at half", str(Cargo.load_ratio(c, 16)))
	ok(Cargo.load_ratio(c, 0) == 0.0, "no division by zero", str(Cargo.load_ratio(c, 0)))

	# speed penalty
	ok(absf(Cargo.speed_factor({}, 20) - 1.0) < 0.0001, "empty hold is full speed")
	ok(absf(Cargo.speed_factor({"rum": 20}, 20) - 0.70) < 0.0001, "full hold costs 30 %")
	ok(absf(Cargo.speed_factor({"rum": 10}, 20) - 0.85) < 0.0001, "half hold costs 15 %")
	var c2 := {"a": 4}
	var f_light: float = Cargo.speed_factor(c2, 20)
	var c3 := {"a": 16}
	ok(Cargo.speed_factor(c3, 20) < f_light, "a heavier hold is slower")

	# add respects the cap
	var c4 := {"rum": 2}
	var took: int = Cargo.add(c4, 10, "rum", 5)
	ok(took == 5, "all of it fits", str(took))
	ok(int(c4["rum"]) == 7, "stack grew", str(c4))
	var took2: int = Cargo.add(c4, 10, "sugar", 6)
	ok(took2 == 3, "only the free slots are taken", str(took2))
	ok(Cargo.used(c4) == 10, "never over cap", str(Cargo.used(c4)))
	var took3: int = Cargo.add(c4, 10, "spice", 4)
	ok(took3 == 0, "nothing fits in a full hold", str(took3))
	ok(not c4.has("spice"), "the refused good is not created", str(c4))

	# jettison
	var c5 := {"rum": 8, "sugar": 4, "spice": 1}
	var j: Dictionary = Cargo.jettison(c5, 0.25)
	ok(int(j["thrown"]) == 3, "a quarter of 13 is 3", str(j))
	ok(int(j["left"]) == 10, "the rest stays aboard", str(j))
	ok(int(c5["rum"]) == 5, "the biggest stack loses first", str(c5))
	var c6 := {"rum": 4}
	var j2: Dictionary = Cargo.jettison(c6, 1.0)
	ok(int(j2["thrown"]) == 4 and int(j2["left"]) == 0, "scuttling the whole hold empties it", str(j2))
	ok(not c6.has("rum"), "an empty stack is removed", str(c6))
	var j3: Dictionary = Cargo.jettison({}, 0.5)
	ok(int(j3["thrown"]) == 0, "nothing to throw", str(j3))

	# jettison_to_free
	var c7 := {"rum": 9}
	ok(Cargo.jettison_to_free(c7, 10, 5) == 4, "needs 4 thrown to free 5", str(Cargo.jettison_to_free(c7, 10, 5)))
	ok(Cargo.jettison_to_free({}, 10, 5) == 0, "already light enough", str(Cargo.jettison_to_free({}, 10, 5)))

	# speed actually improves after throwing cargo
	var c8 := {"rum": 20, "sugar": 0}
	var slow: float = Cargo.speed_factor(c8, 20)
	Cargo.jettison(c8, 0.5)
	var fast: float = Cargo.speed_factor(c8, 20)
	ok(fast > slow, "jettisoning makes her faster", "%.3f -> %.3f" % [slow, fast])
	ok(absf(fast - 0.85) < 0.0001, "half a hold is 15 % off", str(fast))

	# status line
	var s: String = Cargo.status_line({"rum": 5}, 20, 8.0)
	ok(s.contains("5/20"), "status shows used/cap", s)
	ok(s.contains("-0.6 kn"), "status shows the knots lost", s)

	# determinism
	var d1 := {"a": 3, "b": 3, "c": 3}
	var d2 := d1.duplicate(true)
	Cargo.jettison(d1, 0.3)
	Cargo.jettison(d2, 0.3)
	ok(d1 == d2, "jettison is deterministic")

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
