# Plunder Tides — frozen contract (wave 1)

Read this before writing a single line. Every wave-1 child builds against these exact
shapes; if you need a different field, do NOT invent it — use the nearest shape and
mention the mismatch in your final report.

## Environment

- Project: `/home/constantin/Documents/plunder-tides`
- Godot binary: `$HOME/godot/Godot_v4.7.2-stable_linux.arm64`
- Headless test of one file:
  `cd /home/constantin/Documents/plunder-tides && $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_X.gd`
- Runner for the whole suite: `bash tests/run_all.sh`
- A test file is `extends SceneTree`, `_initialize()` calls `call_deferred("_run")`,
  prints `PASS  name` / `FAIL  name   [detail]` lines, and ends with
  `print("RESULT passes=%d fails=%d" ...)` + `quit(0 if fails == 0 else 1)`.
- Autoloads DO resolve in `--script` runs (`root.get_node("DB")`), but **leaf modules
  must not reference them** — pass what you need as arguments. This is what makes the
  modules testable in isolation.

## Hard rules for every child

1. **No autoload access** in leaf modules (`DB`, `Game`, `Bus`, `Save`). Tests preload
   your file with `preload("res://scripts/...")` and call pure functions.
2. **No `class_name`** declarations. Use `preload`. (Global script names collide across
   parallel writers and need an editor import pass that a headless run may miss.)
3. **You own only the files listed for you.** You must not edit `project.godot`,
   `main.tscn`, `scripts/main.gd`, `scripts/db.gd`, `scripts/bus.gd`, `scripts/game.gd`,
   `scripts/save.gd`, `scripts/save_lib.gd`, `tests/run_all.sh`, `tests/test_selftest.gd`,
   `AGENT.md`, `.hermes/`. No git commit, no git add.
4. Every leaf script is `extends RefCounted` unless it is a data file.
5. Determinism: anything driven by a seed must return identical results for the same
   input, no reliance on `randi()` global state without seeding your own `RandomNumberGenerator`.
6. Data files in `scripts/data/` look like:
   ```gdscript
   extends RefCounted
   func section() -> String:
       return "ships"
   func get_defs() -> Dictionary:
       return { "id": { ... } }
   ```
   `DB` auto-loads every `scripts/data/*.gd` — do not register anything yourself.
7. GDScript style: tabs for indentation, typed vars where obvious, no trailing commas in
   dictionaries, keep dictionaries deep-copyable (only primitives, arrays, dicts, Vector2).

## Frozen schemas

### Ship definition (`ships` section)
```gdscript
{
  "id": "sloop", "name": "Sloop", "tier": 1,
  "hull": 140.0,            # max hull hp
  "crew_max": 14, "crew_min": 3,
  "cargo": 24,              # cargo slots
  "sail": 1.0,              # speed multiplier
  "speed": 7.5,             # max speed m/s at full sail
  "turn": 1.1,              # turn rate rad/s
  "cannon_slots": 6,        # total cannons that fit
  "cannon_max": 12,         # largest caliber permitted (4..32)
  "cost": 450, "renown": 20,
  "size": {"length": 16.0, "beam": 4.6, "masts": 1},
  "desc": "One sentence."
}
```
Tiers: `0` skiff (start ship), `1` sloop, `2` brig, `3` galleon, `4` frigate,
`5` ship of the line, `6` pirate lord flagship. At least two ships per tier; the tier-0
tier has the skiff plus one other small boat. Cost grows roughly x2.5 per tier; renown
gate: 0 / 20 / 80 / 250 / 700 / 1600 / 3200.

### Cannon definition (`cannons` section)
```gdscript
{
  "id": "cannon_12_round", "name": "12-pdr Round Shot",
  "kind": "round",           # round | chain | grape | heated | mortar | swivel
  "caliber": 12,
  "damage": 18.0,            # hull damage per hit
  "sail_damage": 0.0,        # fraction 0..1 removed from sail_hp
  "crew_damage": 0.0,        # 0..1 chance-ish to wound/kill crew on hit
  "range": 260.0,            # metres
  "reload": 4.0,             # seconds
  "spread": 3.0,             # degrees
  "speed": 90.0,             # projectile m/s (mortar uses lobbed arc, keep speed lower)
  "cost": 60,                # buy price in gold
  "desc": "..."
}
```
Kinds: `round` (hull), `chain` (sails/rigging, `sail_damage` > 0), `grape` (crew,
`crew_damage` > 0), `heated` (hull + sets fires, add `"fire": 0.25`), `mortar` (lobbed
area, long reload, `"splash": 18.0` metres), `swivel` (cheap small, short range,
fast reload). At least: 4 round calibers (6/12/18/24), 2 chain (8/16), 2 grape, 1 heated,
1 mortar, 1 swivel.

### Crew archetype (`crew_archetypes` section)
```gdscript
{
  "id": "deckhand", "name": "Deckhand", "wage": 6.0,
  "skills": {"sailor": 0.5, "gunner": 0.1, "carpenter": 0.2, "fighter": 0.3, "cook": 0.1, "charisma": 0.2},
  "desc": "..."
}
```
At least 10 archetypes: deckhand, gunner, navigator, carpenter, cook, surgeon, bosun,
pilot, fighter, quartermaster, stowaway, foreman. Wages 4..24 gold/day.

### Crew member state (runtime, produced by CrewGen)
```gdscript
{
  "id": "c_0001", "name": "Maren Voss", "gender": "f", "age": 26,
  "archetype": "gunner",
  "skills": {"sailor": 0.4, "gunner": 0.72, "carpenter": 0.25, "fighter": 0.4, "cook": 0.2, "charisma": 0.35},
  "look": {
     "gender": "f", "skin": "#c8946a", "hair": "#3a2418", "hair_style": "braid",
     "beard": 0.0, "hat": "bandana", "shirt": "#7a3b2e", "pants": "#2b2b2b",
     "height": 1.03, "build": 0.95
  },
  "wage": 14.0, "morale": 0.7, "hunger": 0.0, "thirst": 0.0, "health": 1.0,
  "loyalty": 0.6, "station": "idle", "trait": "steady",
  "experience": 0.0
}
```
Gender strings: `"m"` / `"f"`. `look.gender` equals `gender`. Colour fields are hex
strings; `hair_style` in: short, long, braid, bun, shaved, dreads, topknot. `hat` in:
none, bandana, cap, tricorn, captain, hood. `beard` 0..1 (0 for most women, some men).
`height` 0.88..1.14 (metres multiplier on a 1.75 m base), `build` 0.85..1.2.

### Goods (`goods` section)
```gdscript
{ "id": "rum", "name": "Rum", "base_price": 14.0, "category": "luxury|food|stock|property|contraband",
  "value": 1.0, "desc": "..." }
```
At least 16 goods, categories food (grain, fish, salt, sugar, coffee, tobacco, rum),
stock (timber, iron, hemp, tar, cotton, indigo), property (silk, spice, porcelain,
medicine), contraband (powder, blunderbuss? keep 2: gunpowder, black_pearl? no — keep
"gunpowder" and "ivory"). base_price 4..120.

### Ship state (runtime, produced by ShipSim setup)
```gdscript
{
  "def_id": "sloop", "name": "Black Wake",
  "hull": 140.0, "hull_max": 140.0, "sail_hp": 1.0,
  "water": 0.0,              # 0..1 flooded; 1.0 = sinking
  "leaks": [ {"id": "l1", "size": 0.2, "sealed": false, "progress": 0.0, "pos": Vector2} ],
  "cannons": [ {"def_id": "cannon_12_round", "side": "port", "hp": 1.0, "cooldown": 0.0, "loaded": true} ],
  "crew": [],                # crew member states (see above)
  "cargo": {}, "gold": 0.0, "rations": 0.0, "water_store": 0.0,
  "upgrades": [], "pos": Vector2, "heading": 0.0, "speed": 0.0, "sail_open": 1.0,
  "sinking": false, "sunk_t": 0.0, "morale": 0.7
}
```
`leaks` entries carry a `pos` (Vector2, metres, ship-local) because the renderer draws a
puddle where it sits. Leak `size` 0.02..1.0; **only leaks with `size <= 0.35` can be
sealed by crew** (`seal_leak` returns false for bigger ones). Unsealed leak raises
`water` at `size * 0.006` per second. `pump_bilge` removes `0.004 * skill` per second.
A ship with `water >= 1.0` becomes `sinking = true`; sinking ships lose 0.35 hull/s and
are destroyed (`sunk`) at `sunk_t >= 25.0`.

### Port (produced by WorldGen)
```gdscript
{
  "id": "port_3_-2", "name": "Kielhaven", "pos": Vector2(820, -410),
  "region": "r_12_-5", "region_name": "Welche See",
  "faction": "crown" | "pirate" | "neutral",
  "type": "trading" | "naval" | "haven" | "village",
  "services": ["market", "shipyard", "tavern", "governor", "repair", "black_market", "dock"],
  "size": 3,                       # 1..5
  "market": {"rum": 0.85, "cotton": 1.25},   # price multiplier per good id, 0.6..1.6
  "wanted_crew": 8,                # heads the tavern can hand out
  "treasure_hint": true,
  "desc": "One sentence of flavour."
}
```
Harbour-capable: a port is reachable if the water depth at `pos` is at least 6 m and
there is open water toward the nearest sea. Ports have `pos` where the pier end sits.

### Region (produced by WorldGen)
```gdscript
{ "id": "r_12_-5", "name": "Welche See", "danger": 0.35, "faction": "crown" }
```
Danger 0..1 drives monster/siren and navy density. Regions are 3x3 chunks big
(768 m) and deterministic from chunk coordinate.

## Module APIs (wave 1)

### WorldGen — `scripts/world/world_gen.gd`
```gdscript
extends RefCounted
const CHUNK := 256.0
func _init(p_seed: int = 1) -> void
func is_land(x: float, z: float) -> bool
func height(x: float, z: float) -> float            # >0 land, <0 water depth
func region(x: float, z: float) -> Dictionary       # see Region
func chunk_features(ci: int, cj: int) -> Dictionary # see below
func ports() -> Array                              # cached, may be empty far away
func spawn_point() -> Vector2                       # open water, near a first port (<400 m)
func nearest_open_water(x: float, z: float, max_radius: float = 300.0) -> Vector2
func nearest_land(x: float, z: float, max_radius: float = 600.0) -> Vector2
```
`chunk_features(ci, cj)` returns
`{"islands": [{"id": "isl_3_-2", "center": Vector2, "radius": float, "height": float,
"biome": "sand|jungle|rock|swamp", "spots": [Vector2]}],
  "ports": [Port], "hazards": [{"id": String, "type": "monster|siren|storm|reef", "pos": Vector2, "power": float}],
  "wrecks": [{"pos": Vector2, "loot": float}]}` and is cached per chunk. Deterministic
from `seed` + `(ci, cj)`.

### CrewGen — `scripts/crew/crew_gen.gd`
```gdscript
extends RefCounted
func _init(p_seed: int = 1) -> void
func make(rng: RandomNumberGenerator, archetype_id: String, opts: Dictionary = {}) -> Dictionary
func random_look(rng: RandomNumberGenerator, gender: String) -> Dictionary
func random_name(rng: RandomNumberGenerator, gender: String) -> String
func crew_pool(rng: RandomNumberGenerator, archetype_id: String, count: int) -> Array
```
`make` returns a full Crew member state. Names from `scripts/data/crew_names.gd`
(section `crew_names`, arrays `male`, `female`, `surname`, `nickname`).

### ShipSim — `scripts/combat/ship_sim.gd`
```gdscript
extends RefCounted
func setup(def: Dictionary, name: String, crew: Array) -> void
var ship: Dictionary                                    # full state, see schema
func fire(cannon_index: int, target_dir_deg: float, tgt_dist: float) -> Dictionary
func apply_hit(dmg: float, kind: String, point: Vector2) -> void
func add_leak(size: float, pos: Vector2 = Vector2.ZERO) -> void
func pump_bilge(crew_index: int, dt: float) -> float
func seal_leak(leak_index: int, dt: float) -> bool
func step(dt: float) -> void
func is_sinking() -> bool
func crew_alive() -> Array
func ship_score() -> float         # 0..1 combat strength
```
`fire` returns `{"ok": bool, "kind": String, "range_ok": bool, "error": String}` — a
frozen, empty or misfired cannon returns `ok=false` with a reason; `step` decrements
cooldowns. No scene nodes: the caller animates projectiles from the `fire` result.

### Boarding — `scripts/combat/boarding.gd`
```gdscript
extends RefCounted
func _init(attacker_crew: Array, defender_crew: Array, attacker_bonus: float = 1.0) -> void
func step(dt: float) -> Dictionary   # {"active": bool, "attacker": float, "defender": float, "winner": ""|"attacker"|"defender"}
```
Deterministic-ish melee Pushtality from crew `fighter` skill, morale and count; runs
until one side breaks or flees (morale < 0.15).

## Ownership map (wave 1)

| child | owns |
|---|---|
| world | `scripts/world/**`, `tests/test_world_gen.gd` |
| data | `scripts/data/**` (except `crew_names.gd`), `tests/test_data.gd` |
| crew | `scripts/crew/**`, `scripts/data/crew_names.gd`, `tests/test_crew_gen.gd` |
| combat | `scripts/combat/**`, `tests/test_combat.gd` |

The orchestrator owns everything else and writes nothing inside those globs during the
wave.

## Frozen quality bar (what "done" means)

- Test file exists, runs green headless, exercises the odd paths (bad index, empty crew,
  unknown id, boundary of a chunk, far coordinates), prints a `RESULT` line.
- No `print` spam from library code (no prints at all in leaf modules).
- Ships/cannons/goods numbers are balanced for a start skiff: a skiff at ~6 hull can be
  sunk by ~6-10 round shot hits from a sloop; a sloop cannot be sunk by a skiff in a
  fair fight.
