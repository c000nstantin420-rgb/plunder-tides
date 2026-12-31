# Plunder Tides — WAVE 4 contract (frozen 2026-12-31 05:00, orchestrator)

Read this plus `.hermes/plans/plunder-tides-contract.md` (rules 1-7 apply verbatim:
no autoloads, no class_name, `extends RefCounted`, tabs, deterministic, no print in
library code). This file freezes ONLY what wave 4 adds.

Shared reality of this run:
- Godot binary: `$HOME/godot/Godot_v4.7.2-stable_linux.arm64`
- Single suite: `cd /home/constantin/Documents/plunder-tides && $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_X.gd`
- Whole suite: `bash tests/run_all.sh` -> last line must be `ALL SUITES OK`.
- You have NO screenshot access. Report NUMBERS, never "it looks good".
- No `git add`, no `git commit`, no editing files outside your list.

---

## A. Ships — `scripts/render/ship_mesh.gd` (+ `tests/test_ship_art.gd`)

Owner: child A. Nobody else edits these two files.

Frozen API (main.gd calls these today; signatures must keep working):
```gdscript
static func build(length: float, beam: float, masts: int, opts: Dictionary = {}) -> Dictionary
static func hull_material(cull_disabled: bool = false) -> StandardMaterial3D
static func sail_material() -> StandardMaterial3D
```
`build` returns (existing keys must stay, new keys added):
`hull: ArrayMesh, sails: ArrayMesh, masts: Array, deck_y: float, draft: float,
length: float, beam: float, mast_top: Vector3` plus new:
`gunports_per_side: int, castle_h: float, tris: int, verts: int, flag: ArrayMesh`
(flag may be an empty ArrayMesh when `flag_colour` is empty).

New `opts` keys (all optional, all must be deterministic):
- `class`: `"skiff"|"fisher"|"sloop"|"brig"|"galleon"|"frigate"|"line"|"flagship"` (default `"skiff"`)
- `cannons`: int, barrels per side rendered (default 0 -> derive from length)
- `flag_colour`: String `"#rrggbb"` (default "" -> no flag)
- `sail_hp`: float 0..1 (default 1.0) — below 0.55 the sail plan must visibly lose area/tatter

Silhouette rules (this is the acceptance criterion, measurable):
- `castle_h` > 0 only for class galleon/frigate/line/flagship; galleon castle covers the
  stern third, forecastle also present. A skiff/fisher/sloop has `castle_h == 0.0`.
- Mast count = class: skiff/fisher 1, sloop 1, brig 2, galleon 3, frigate 3, line 3,
  flagship 4. `masts` argument is honoured when it disagrees by taking the larger of the two.
- Square sails for brig+; skiff/fisher get a fore-and-aft (lug) rig: triangular sail, not a
  square quad. The test must be able to tell them apart (`sail_kind` in the result).
- Gunport row: dark inset quads low on both sides at `y = deck_h * 0.45`, evenly spaced over
  `0.62 * L` centred, `gunports_per_side` >= 2 for any class, and never more than 9 per side.
  With `cannons > 0` also emit a barrel (short cylinder poking 0.35 m out) per port.
- Flag: a small pennant at `mast_top`, height ~L*0.05, colour from `flag_colour`.
- Vertex budget: `verts <= 4200` for L = 78 (flagship), `verts <= 1800` for L = 7.5 (skiff).
- `tris` and `verts` must be measured from the committed ArrayMesh, not guessed.
- Cache key must include class, cannons, flag_colour and quantised sail_hp, so two calls
  with the same key return the same ArrayMesh instance and different classes do not.

Test file `tests/test_ship_art.gd` (>= 30 assertions) must prove: determinism (two builds,
same verts/tris), class silhouette (castle_h per class, mast counts, sail_kind), gunport count
bounds and even spacing on both sides, AABB length within 5 % of `length`, AABB width within
8 % of `beam`, no NaN/INF in any vertex of hull/sails/flag, budget caps above, cache identity
and cache separation, and sail_hp 0.2 -> strictly fewer sail triangles than sail_hp 1.0.
Print `RESULT passes=N fails=0`. Keep it fast (< 5 s).

---

## B. Combat FX — `scripts/render/combat_fx.gd` (NEW) (+ `tests/test_combat_fx.gd`)

Owner: child B. New file; nobody else edits it. It must be PURE: no Node, no scene tree,
no autoload, no `class_name`, no print. It produces plain dictionaries that main.gd turns
into meshes — the same pattern as `ship_sim.gd` ("No scene nodes: the caller animates").

Frozen API:
```gdscript
extends RefCounted
const MAX_PARTICLES := 260        # hard budget for one ship's pool
const MAX_TEARS := 12             # sail tear holes per ship
const MAX_DECALS := 24            # blood/hole decals per ship

func _init(seed_value: int = 1) -> void
# spawn functions append to a caller-owned pool array, return how many were appended:
func muzzle(pool: Array, at: Vector2, dir_deg: float, power: float = 1.0) -> int
func impact(pool: Array, at: Vector2, kind: String = "round") -> int
func splash(pool: Array, at: Vector2) -> int
func sinking(pool: Array, at: Vector2, heading: float) -> int
func disintegrate(pool: Array, at: Vector2, hull_frac: float) -> int
# sail tears / decals live in their own caller-owned arrays so they persist longer:
func sail_tear(tears: Array, side: float, forward: float) -> int
func decal_push(decals: Array, at: Vector2, kind: String = "hole") -> int
func update(pool: Array, dt: float) -> void       # advances, drops dead, keeps budget
func hint(p: Dictionary) -> Dictionary
# -> {"kind": String, "pos3": Vector3, "size": float, "alpha": float, "colour": Color,
#     "spin": float, "flat": bool}
func count(pool: Array) -> int
func alive_kinds(pool: Array) -> Dictionary       # kind -> count
```
Particle dictionary shape (exact keys, so main.gd can read it):
`{"kind": String, "pos": Vector2, "vel": Vector2, "t": float, "life": float,
 "size": float, "seed": float, "rise": float}`
Kinds: `"smoke"` (muzzle, rises, expands, dark grey, life 1.6-2.6 s),
`"spark"` (orange, short 0.25-0.5 s, fast), `"spray"` (impact water column, white, life 0.6-1.0),
`"splinter"` (wood chips, ballistic, life 1.2), `"bubble"` (sinking, rises, life 1.5-3.0),
`"foam"` (sinking ring, expands slowly), `"blood"` (dark red drops, life 0.8), `"ember"` (fire, rises).
Behavioural rules the test must check:
- `muzzle` spawns 4-7 particles, all within 3 m of `at`, initial velocity mostly along
  `dir_deg` (mean dot with the direction vector > 0.5), smoke drifts slower than sparks.
- `impact(pool, at, "round")` = spray + splinters + smoke; `kind == "grape"` adds blood;
  `kind == "heated"` adds embers; `impact` never spawns more than 14.
- The pool NEVER exceeds `MAX_PARTICLES`: spawning into a full pool evicts the OLDEST
  particle first, and `count(pool) <= MAX_PARTICLES` after every call including a 500-spawn
  burst.
- `update` removes particles with `t >= life`, advances `pos += vel * dt`, shrinks vertical
  velocity for ballistic kinds, expands `size` for smoke/foam, and is frame-rate independent
  in the sense that 1 x dt=1.0 and 10 x dt=0.1 land within 2 % of the same position.
- `hint` returns finite numbers only, `alpha` in 0..1 and non-increasing over the particle's
  life, `size` > 0, `pos3.y >= 0.0`, `flat == true` for spray/foam (they lie on the water).
- `sail_tear` keeps at most `MAX_TEARS`, each `{"side": -1|1, "u": float 0..1, "v": float 0..1,
  "r": float 0.4..1.6, "t": 0.0}`; `decal_push` keeps at most `MAX_DECALS`, drops the oldest.
- `disintegrate` = the sinking ship's last seconds: foam ring + bubbles + splinters, <= 20.
- Determinism: same seed and same call sequence -> byte-identical pool contents.

Test file `tests/test_combat_fx.gd` (>= 35 assertions) with a `RESULT passes=N fails=0`
line, plus a budget/rate probe: 200 mu + 200 im in one pool, print `peak=N`.

---

## C. Port art — `scripts/render/buildings.gd`, `scripts/render/port_town.gd`,
##    `scripts/render/city_gen.gd` (+ `tests/test_city_art.gd`)

Owner: child C. Three files, one owner. `PortTown.build(world, port) -> ArrayMesh`,
`PortTown.build_info`, `PortTown.build_count/cached_count/last_info/reset_cache/setup`
signatures and the merged-single-mesh design must not change; main.gd calls exactly those.

Open defects (measured by the previous pass, quoted from GRAPHICS_PLAN.md):
1. Streets and the quay wall do not read at 240 m — roads exist in the mesh but sit at
   terrain level. Lift the road ribbon 0.12-0.25 m above the terrain and darken it, and give
   the quay wall a vertical face with a lighter cap so it casts a visible edge.
2. Chimney smoke (surface 1, 48 verts in this port) is invisible at 240 m. Make it read:
   bigger puffs (0.9-1.6 m), 8-14 puffs per chimney, slower rise, and make it a separate
   surface with its own material so it can be alpha-blended and follows the wind direction.
3. Houses repeat: the screenshot read "identical shape and scale". Guarantee within one
   town: >= 3 distinct roof pitches, 4+ roof colours, width/depth variance >= 25 %,
   and at least 2 storey counts (1 and 2). Measure it: print/return a histogram.
4. The port shows a wooden pier only — add, when the plot budget allows, a crane
   (`Buildings.crane_into` already exists — place it), a warehouse row of >= 3, and a
   breakwater of rocks along the harbour mouth for ports with `type != "village"`.

Budgets that must hold (test asserts): verts per port <= 60000, tris <= 42000,
smoke stays ONE extra surface (one extra draw call, 0 CPU per frame), build time
<= 120 ms per port on this Pi, and two builds of the same port are byte-identical
(determinism). `tests/test_city_art.gd` must keep all 98 existing assertions green and add
>= 12 new ones (roads lifted, quay cap present, smoke puff count in range, house variance
histogram, crane/warehouse/breakwater presence for a size-4 port, budgets, determinism).
Print `RESULT passes=N fails=0`.

---

## Integration the orchestrator does (do NOT do it yourself)

- main.gd will call `ShipMesh.build(len, beam, masts, {"class": <ship def id>, "cannons": n,
  "flag_colour": <faction colour>})` — so `class` must accept the ship def ids used in
  `scripts/data/ships.gd` too (e.g. `skiff`, `fisher`, `sloop`, `brig`, `galleon`, `frigate`),
  falling back to the closest known silhouette for anything unknown.
- main.gd will replace its inline `_splash/_hit_fx/_spawn_tracer` with `CombatFX` calls; it
  reads `hint(p)` and builds one MeshInstance3D per particle kind.
- Lighting is the orchestrator's own file (`scripts/render/lighting.gd`), not yours.
