extends Node
## Autoload wrapper around save_lib.gd.

const SaveLib = preload("res://scripts/save_lib.gd")

func write_json(path: String, data: Dictionary) -> bool:
	return SaveLib.write_json(path, data)

func read_json(path: String) -> Dictionary:
	return SaveLib.read_json(path)

func exists(path: String) -> bool:
	return FileAccess.file_exists(path)
