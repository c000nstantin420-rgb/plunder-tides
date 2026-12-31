extends SceneTree
## Boot sanity: data loading, save roundtrip, autoload availability.

const SaveLib = preload("res://scripts/save_lib.gd")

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

func _run() -> void:
	var has_autoload: bool = root.has_node("DB")
	ok(has_autoload, "autoload DB reachable from --script run")
	if has_autoload:
		var db = root.get_node("DB")
		ok(db.sections().size() > 0, "DB loaded sections", str(db.sections()))
	var snap: Dictionary = {"a": 1, "v": Vector2(3.5, -2.0), "nested": {"v": Vector2(0, 1)}}
	var enc = SaveLib.encode(snap)
	var dec = SaveLib.decode(enc)
	ok(dec["v"] is Vector2 and dec["v"].is_equal_approx(Vector2(3.5, -2.0)), "Vector2 save roundtrip")
	ok(dec["nested"]["v"] is Vector2, "nested Vector2 roundtrip")
	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
