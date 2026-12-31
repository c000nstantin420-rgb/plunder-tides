extends Node
## Global game state: player progress, world handle, save/load glue.

signal state_changed()

const START_GOLD := 60.0
const START_RATIONS := 10.0
const START_WATER := 10.0
const SAVE_PATH := "user://plunder_save.json"
const START_SHIP := "skiff"

var seed_value: int = 1337
var day: float = 1.0
var clock: float = 0.0
var world = null
var player: Dictionary = {}

func _ready() -> void:
	new_game(1337)

func new_game(p_seed: int = 1337) -> void:
	seed_value = p_seed
	day = 1.0
	clock = 0.0
	player = {
		"ship": {},
		"crew": [],
		"gold": START_GOLD,
		"renown": 0,
		"wanted": 0.0,
		"rations": START_RATIONS,
		"water": START_WATER,
		"upgrades": [],
		"maps": [],
		"flags": {},
		"location": Vector2(0, 0),
		"heading": 0.0,
		"flag_name": "The Black Wake",
		"title": "Deckhand",
		"day": 1.0,
	}
	state_changed.emit()

func snapshot() -> Dictionary:
	return {
		"version": 1,
		"seed": seed_value,
		"day": day,
		"clock": clock,
		"player": player.duplicate(true),
	}

func restore(snap: Dictionary) -> bool:
	if snap.is_empty() or not snap.has("player"):
		return false
	seed_value = int(snap.get("seed", 1337))
	day = float(snap.get("day", 1.0))
	clock = float(snap.get("clock", 0.0))
	player = snap["player"]
	state_changed.emit()
	return true

func save_game() -> bool:
	return Save.write_json(SAVE_PATH, snapshot())

func load_game() -> bool:
	var snap: Dictionary = Save.read_json(SAVE_PATH)
	if snap.is_empty():
		return false
	return restore(snap)
