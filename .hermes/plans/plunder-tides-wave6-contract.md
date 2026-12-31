# WAVE 6 contract — side-view combat, helm/course, route, pirates & flags

Addendum to `.hermes/plans/plunder-tides-contract.md` (rules 1-7 apply verbatim: no
autoloads in leaf modules, no `class_name`, `extends RefCounted`, tabs, deterministic, no
`print()` in library code) and the user's follow-ups of 2026-12-31.

Reality:
- Project: `/home/constantin/Documents/plunder-tides`
- Godot: `$HOME/godot/Godot_v4.7.2-stable_linux.arm64`
- One suite: `cd /home/constantin/Documents/plunder-tides && $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_X.gd`
  must print `RESULT passes=N fails=0` and exit 0.
- Whole suite: `bash tests/run_all.sh` — last line must become `ALL SUITES OK` (31 suites now).
- No `git add`, no `git commit`, no editing files outside your list. `scripts/main.gd` is the
  orchestrator's file: NEITHER CHILD TOUCHES IT.
- You have no screenshot access. Report numbers, never "it looks good".

---

## A. Side-view combat — `scripts/combat/duel.gd` + `scripts/ui/combat_screen.gd`
(+ `tests/test_duel.gd`, `tests/test_combat_screen.gd`) — owner: child A.

### `scripts/combat/duel.gd` (pure, seeded)

```gdscript
extends RefCounted
const SIDE_ME := "me"
const SIDE_THEM := "them"

func _init(p_seed: int = 7717) -> void
func setup(me_def: Dictionary, me_sim, them_def: Dictionary, them_sim) -> void
## sims are existing ShipSim instances (scripts/combat/ship_sim.gd). Read hull/sail_hp/crew
## through their public fields, apply damage with apply_hit(dmg, kind, point, opts) so leaks
## and fire keep working.

func range_m() -> float                    # 30.0 .. 400.0
func set_range_m(v: float) -> void
func step(dt: float) -> Dictionary          # {"shots": [...], "events": [...], "ended": ""}
## shots: {"side", "kind", "hits", "damage", "range", "ball": {"from", "to", "arc"}, "crit"}
## events: "them_strikes", "me_sinking", "boarding_open", "enemy_hit_crew", ...
func fire(side: String, kind: String = "round") -> Dictionary
## {"ok": bool, "reason": ""|"reloading"|"no_guns"|"ended"|"no_crew",
##  "shots": [...], "hits": int, "damage": float}
func can_board() -> bool                    # range <= 25.0 and not ended
func board() -> Dictionary                  # {"ok", "reason", "winner"} via boarding.gd
func state() -> Dictionary
## {"range", "me": {"hull","hull_max","sail","reload","reload_max","guns","morale","crew"},
##  "them": {...}, "ended": ""|"win"|"lose"|"fled", "log": [String]}
```

Rules the tests must measure:
- per-gun reload from the cannon def (`reload` seconds); a broadside only fires guns whose
  timer is up, each restarts its own timer.
- hit chance falls with range: ~0.62 at 40 m, ~0.30 at 200 m, ~0.12 at 400 m for a healthy
  ship; grape only under 90 m, chain only above 60 m.
- damage per hit = cannon def `damage` * 0.85..1.15 seeded; round -> hull, chain -> sail_hp,
  grape -> crew (guns alive drops, never below 1).
- morale 1.0, -0.04 per hit taken, -0.006/s while outgunned; below 0.35 the enemy may strike
  (3 %/s seeded) which ends the duel as `"win"`.
- `hull <= 0` ends the duel for the other side.
- boarding only within 25 m, only while not ended; uses `scripts/combat/boarding.gd`.
- deterministic for a given seed and dt sequence.

Tests: >= 70 assertions (determinism, reload timing, monotonic hit chance, damage routing,
surrender threshold, boarding gate, state types).

### `scripts/ui/combat_screen.gd` (CanvasLayer)

```gdscript
extends CanvasLayer
var main = null
var duel = null
func open(p_duel) -> void
func close() -> void
func is_open() -> bool
func state() -> Dictionary          # {"open": bool, "buttons": {id: [x, y, w, h]}}
```

Draws the fight in 2D side view with canvas primitives only (no textures, no Sprite2D):
sky gradient, horizon, sea band with wave strokes, player ship left in profile facing right,
enemy right facing left. Silhouettes from the ship def (`size.length`, `size.beam`,
`size.masts`): hull curve, deck line, masts, square sails, pennant. Bobbing sine, recoil.
Cannonballs as dots on a parabola with splash/impact flash and a floating damage number.
Hull bars, range ribbon, reload pips, 3-line event log.

Buttons >= 56 px tall in the bottom band, published in `state()["buttons"]`:
`FIRE`, `CHAIN`, `GRAPE`, `BOARD` (visible only when `duel.can_board()`), `CEASE`, and an
`X` close in the top-right. Must not crash with `duel == null` (then show "no enemy" and
only the close button).

Tests: >= 25 assertions — open/close/is_open, every published rect >= 48 px, FIRE reduces
the enemy hull after enough steps, null duel is safe, `state()` shape.

---

## B. Helm, course and route — `scripts/sea/course.gd` + `scripts/ui/hud.gd`
(+ `tests/test_course.gd`) — owner: child B.

### `scripts/sea/course.gd` (pure)

```gdscript
extends RefCounted
func _init(wind = null, land_probe: Callable = Callable()) -> void
func set_target(pos: Vector2) -> void
func clear_target() -> void
func target() -> Vector2
func has_target() -> bool
func set_course_deg(deg: float) -> void      # manual, clears target
func nudge_course(delta_deg: float) -> void
func course_deg() -> float
func autopilot() -> bool
func set_autopilot(on: bool) -> void
func set_sail(trim: float) -> void           # 0..1
func sail() -> float
func step(dt: float, pos: Vector2, heading: float, speed_kn: float) -> Dictionary
## {"steer": float rad (+-0.35 max this frame), "course": float rad,
##  "eta_s": float, "vmg": float, "off_course": float rad}
func route_points(pos: Vector2, max_points: int = 24) -> Array
func best_heading(wind_speed: float, wind_dir: Vector2) -> float
func point_of_sail(heading: float, wind_dir: Vector2) -> String
```

- straight leg to the target, then a jog around land via `land_probe`; <= max_points.
- ETA from speed_kn and remaining distance; `off_course` signed.
- `best_heading` never within 35 degrees of the wind (no ship sails into the eye).
- `point_of_sail` one of `in_irons, close_hauled, beam_reach, broad_reach, running`.

### `scripts/ui/hud.gd` (you own this file for this wave)

Do not break existing behaviour, `tests/test_layout.gd` and `tests/test_touch_ui.gd`.

- Draw the route preview from `hud_state()["route"]` (parent supplies screen-space points) as
  a dashed gold line with an arrow head.
- Draw the same polyline on the minimap, above blips, under the player marker.
- Wind + helm panel above CREW: compass rose with the true wind arrow, own heading line,
  point of sail, knots and course; four 56 px course buttons `course_left5, course_left1,
  course_right1, course_right5`, plus `auto` (autopilot toggle) and `set_course`.
  All published through `touch_rects()`.
- Keep the existing `helm` button id and its AUTO-HELM label logic.

Tests (>= 45 assertions): determinism, ETA math, off-course sign, autopilot converges within
2 degrees over 30 simulated seconds, no-go cone, route preview respects `land_probe`,
point_of_sail labels, and a headless HUD check that the six new ids exist with >= 48 px.

---

## C. Pirates, flags, flee behaviour — `scripts/ai/pirates.gd` (NEW),
`scripts/render/pirate_flag.gd` (NEW), `tests/test_pirates.gd`
— owner: child C.

```gdscript
# scripts/render/pirate_flag.gd  (pure geometry, no nodes)
extends RefCounted
const BLACK := Color(0.06, 0.06, 0.07)
func flag_mesh(rng: RandomNumberGenerator, length: float = 1.6, height: float = 1.0) -> ArrayMesh
## A small black Jolly Roger pennant: staff, cloth with a skull-and-crossbones that is
## legible from 60 m (two white eye sockets, crossbones under them), a swallowtail cut and
## a slow wave baked into the vertices. Vertex colours only, no textures, double sided.
## <= 400 vertices. The player ship always carries one.
func skull_uv_center() -> Vector2        # for a test to prove the skull sits centred
```

```gdscript
# scripts/ai/pirates.gd  (pure, seeded)
extends RefCounted
func _init(seed_value: int = 9091) -> void
## Rival pirate captains. They are NOT merchants: they hunt when they outgun the player and
## back off when they do not.
func think(ctx: Dictionary) -> Dictionary
## ctx: {self: Dictionary, player: Dictionary, dist: float, wind: {speed, dir},
##       is_land: Callable, to_open_water: Callable}
## returns {"move": String (hold|close|flee|circle|board|parley),
##          "desired_heading": float, "desired_speed": float,
##          "aggression": float, "reason": String}
func fleet_for(player_renown: float, region_heat: float, tiers: Dictionary) -> Array
## Composition of rival pirate crews by renown tier, same shape as scripts/ai/navy.gd.
func demand(player: Dictionary, captain: Dictionary) -> Dictionary
## {"text": String, "gold": float, "refuse_heat": float} — a toll demand when close.
```

Rules the tests measure:
- merchants flee only when the player is within 220 m and has the wind (existing rule stays);
  rival pirates do NOT flee at range, they close or circle.
- a pirate outgunned by the player (strength ratio < 0.65) flees instead of fighting;
  above 1.15 it closes to board; between it circles at 120..200 m.
- `fleet_for` respects the tier table: renown 0 -> none, 200 -> 1 sloop, 600 -> sloop+brig,
  1200 -> brig+sloop, 2500 -> frigate escort.
- `demand` gold scales with the player's purse and the captain's tier, capped at 40 %.
- determinism for a seed.

Tests >= 40 assertions. Do not touch `scripts/ai/merchant.gd`, `navy.gd` or `director.gd`.

---

## Orchestrator (me) wires after the wave

`main.gd`: combat screen entry (an `ENGAGE` button when an enemy is inside 400 m), course
instance + `hud_state()["route"]`, autopilot steering in `_drive_player`, a rival pirate
spawn path from `pirates.fleet_for`, the pirate flag on the player ship, suite run,
screenshots, commit.
