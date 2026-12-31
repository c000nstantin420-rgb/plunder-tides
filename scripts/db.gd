extends Node
## Loads every res://scripts/data/*.gd definition file into one flat registry.
## Each data file: extends RefCounted, func section() -> String, func get_defs() -> Dictionary.

const DATA_DIR := "res://scripts/data"

var _sections: Dictionary = {}
var _all: Dictionary = {}

func _ready() -> void:
	reload()

func reload() -> void:
	_sections.clear()
	_all.clear()
	var dir := DirAccess.open(DATA_DIR)
	if dir == null:
		push_error("DB: cannot open " + DATA_DIR)
		return
	dir.list_dir_begin()
	var names: Array = []
	var f := dir.get_next()
	while f != "":
		if not dir.current_is_dir() and f.ends_with(".gd"):
			names.append(f)
		f = dir.get_next()
	dir.list_dir_end()
	names.sort()
	for n in names:
		var path: String = DATA_DIR + "/" + n
		var scr = load(path)
		if scr == null:
			push_error("DB: failed to load " + path)
			continue
		var inst = scr.new()
		if not inst.has_method("get_defs") or not inst.has_method("section"):
			continue
		var sec: String = String(inst.section())
		var defs: Dictionary = inst.get_defs()
		_sections[sec] = defs
		for id in defs.keys():
			_all[String(id)] = defs[id]

func sections() -> Array:
	return _sections.keys()

func section(name: String) -> Dictionary:
	return _sections.get(name, {})

func all_ids(section_name: String) -> Array:
	var out: Array = section(section_name).keys()
	out.sort()
	return out

func get_def(section_name: String, id: String) -> Dictionary:
	return section(section_name).get(id, {})

func find(section_name: String, id: String) -> Dictionary:
	for s in _sections.keys():
		if String(s) == section_name:
			return _sections[s].get(id, {})
	return _all.get(id, {})

func ship(id: String) -> Dictionary:
	return get_def("ships", id)

func cannon(id: String) -> Dictionary:
	return get_def("cannons", id)

func good(id: String) -> Dictionary:
	return get_def("goods", id)

func upgrade(id: String) -> Dictionary:
	return get_def("upgrades", id)

func crew_arch(id: String) -> Dictionary:
	return get_def("crew_archetypes", id)
