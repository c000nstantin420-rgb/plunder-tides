# Plunder Tides — WAVE 5 contract (frozen 2026-12-31 06:05, orchestrator)

Addendum to `.hermes/plans/plunder-tides-contract.md` (rules 1-7 apply verbatim: no
autoloads, no `class_name`, `extends RefCounted`, tabs, deterministic, NO `print()` in
library code) and `.hermes/plans/plunder-tides-wave4-contract.md`.

Shared reality:
- Project: `/home/constantin/Documents/plunder-tides`
- Godot: `$HOME/godot/Godot_v4.7.2-stable_linux.arm64`
- One suite: `cd /home/constantin/Documents/plunder-tides && $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --headless --path . --script tests/test_X.gd`
- Whole suite: `bash tests/run_all.sh` (last line must stay `ALL SUITES OK`; 20 suites green now)
- You have NO screenshot access. Report NUMBERS, never "it looks good".
- No `git add`, no `git commit`, no editing files outside your list. Write your files
  FIRST (they are new files), then the test, then run. Do not read the whole repo first.

---

## A. Prisoners — `scripts/crew/prisoner.gd` (NEW) + `tests/test_prisoner.gd` (NEW)

Owner: child A. Nobody else edits these two files.

A surrendered crew is taken, not killed. Every crew member dict (`scripts/crew/crew_gen.gd`
produces the shape) may carry `"prisoner": bool` and `"ransom": float`; treat a missing key
as `false` / `0.0` (crew made before this wave has neither). YOU DO NOT edit `crew_gen.gd`.

Frozen API:
```gdscript
extends RefCounted
const CAP_PER_CABIN := 2
const BASE_RANSOM := 40.0
const IMPRESS_LOYALTY := 0.15
const MAROON_HEAT := 2.0
const MAROON_RENOWN := 1.0
const SLAVE_REP_BONUS := 0.02      # fraction of price per 100 renown above 0
func _init(seed_value: int = 1) -> void
func is_prisoner(member: Dictionary) -> bool
func capacity(cabins: int) -> int                       # max prisoners held
func ransom_value(member: Dictionary) -> float          # 20.0 .. 600.0
func impress(member: Dictionary, loyalty: float = IMPRESS_LOYALTY) -> Dictionary
func maroon(member: Dictionary) -> Dictionary           # {"heat": float, "renown": float, "gold": 0.0, "text": String}
func slave_price(member: Dictionary, rep: int, black_market: bool) -> float
func excess(prisoners: Array, cabins: int) -> Array     # prisoners that do NOT fit
func take(crew: Array, cabins: int, rng: RandomNumberGenerator) -> Dictionary
   # {"kept": Array, "excess": Array, "ransom_total": float}
func apply_ransom(player: Dictionary, member: Dictionary) -> Dictionary
   # adds gold to player["gold"], marks member "prisoner" = false, "ransom" = 0,
   # returns {"gold": float, "text": String}; a prisoner who was already freed gives 0
```

Rules the test must check (>= 25 assertions, `RESULT passes=N fails=0`, < 3 s):
- `ransom_value`: seeded crew from `CrewGen` (preload `res://scripts/crew/crew_gen.gd` +
  `res://scripts/data/crew_names.gd` through DB? NO autoload — call `CrewGen.new(seed).make(rng,
  "gunner", {})`) is clamped 20..600; a master gunner outranks a deckhand; women/men equal
  (no gender term); high `experience` and `health` raise it; `prisoner == true` members
  value at least 1.5x their base (they are known to be worth something). Use YOUR OWN
  `CrewGen`-free fixtures if CrewGen needs DB: you may preload `crew_gen.gd`, it has no
  autoload references (it preloads `scripts/data/crew_names.gd`).
- `impress` returns a DEEP COPY (the input dict is untouched: `input.prisoner` stays false,
  `input.loyalty` unchanged), copy has `prisoner == false`, `loyalty == loyalty`, `station == "idle"`,
  `mutiny == 0.0`.
- `maroon` never touches the member dict; returns MAROON_HEAT / MAROON_RENOWN exactly.
- `slave_price`: at a `black_market == true` port a master gunner is worth more than at a
  normal port; a `lost_hand` member is worth less than the same member with `injury == "none"`;
  price is 0 or negative -> clamped to a floor of 10.0. Deterministic (same input twice).
- `capacity(0) == 0`, `capacity(4) == 8`; `excess` returns exactly the prisoners beyond
  capacity in order; `take` fills to capacity and reports `ransom_total` = sum of
  `ransom_value` of the kept members.
- Edge cases: empty crew, `cabins` negative, member missing `archetype` / `experience`, a
  dead member (`health <= 0`) has `ransom_value == 0.0` and `slave_price == 0.0`, a
  ten-member `take` never exceeds `capacity`.
- No randomness leaks: `_init` seed only affects what you document; two calls with the
  same inputs return identical dicts (compare `str()`).

---

## B. Balance gate — `tests/test_balance.gd` (NEW), may edit `scripts/data/ships.gd`,
##    `scripts/data/cannons.gd`

Owner: child B. You may edit ONLY those two data files besides your test. If you touch a
data file you MUST re-run `bash tests/run_all.sh` and keep `ALL SUITES OK`; if an existing
assertion pins a number you changed, report the file:line instead of editing that test —
but a red suite you caused is not allowed to ship: prefer changing values that no test pins.

Goal (contract, quality bar): a skiff at ~140 hull must die to a sloop's broadside in
4..12 hits; a sloop cannot sink a skiff in fewer than 4 hits; and the tier ladder must
not be a one-shot at either end.

Write `tests/test_balance.gd` that measures HITS-TO-SINK with the real simulator
(`scripts/combat/ship_sim.gd`, `scripts/data/ships.gd`, `scripts/data/cannons.gd`):
for each attacker ship def and each defender ship def, give the attacker the best round
shot it can legally mount (caliber <= `cannon_max`, cost of `#` cannons = `cannon_slots`),
fire broadsides at point-blank range (`fire(idx, dir, dist)` with `dist` from
`range * 0.5`) and count shots until the defender sinks (`sinking` or `sunk_t`).

Print a compact matrix (attacker \ defender -> hits) and a `RESULT passes=N fails=0` line.
Keep the whole test under 20 s on this Pi (do not simulate 5000 seconds of combat:
loop at most 60 volleys per pair and call it "timeout" above that).

Gates (each a real assertion, not a printed opinion):
1. `sloop -> skiff` hits in 4..12.
2. `skiff -> sloop` hits >= 30 (or never).
3. For every tier t defender: the tier t+1 attacker sinks it in 3..20 hits.
4. No pair is a 1-hit kill; no pair needs > 60 volleys.
5. Determinism: two runs of the same pair give the same hit count.
If a gate fails, tune `ships.gd` hull / `cannons.gd` damage and reload (round shot only)
until it passes, and print before/after for the pairs you changed. Do not touch non-round
kinds except where a test pins them.

---

## C. Leviathan & siren meshes — `scripts/render/monster_mesh.gd` (NEW) +
##    `tests/test_monster_art.gd` (NEW)

Owner: child C. Nobody else edits these two files. Pure builder, no Node, no scene tree,
no autoload, no print. Same pattern as `scripts/render/ship_mesh.gd` (read that file's
`build()` to match style: ArrayMesh with ARRAY_VERTEX / ARRAY_NORMAL / ARRAY_COLOR,
vertex colours, StandardMaterial3D built by the caller).

Frozen API:
```gdscript
extends RefCounted
static func build(kind: String, seed_value: int = 1) -> Dictionary
# kinds: "kraken" (big, tentacles breaking the surface), "siren" (small, ~7 m, a
# torso on a coiled tail / half-sunk rock), anything else -> "kraken".
# returns: {
#   "body": ArrayMesh,                       # main mass, up to ~1.2 m above water
#   "parts": Array,                          # [{"mesh": ArrayMesh, "offset": Vector3,
#                                            #   "phase": float, "amp": float, "speed": float}]
#                                            # 3..10 animated parts (tentacle tips, fin, song arms),
#                                            # caller bobs/rotates them around `offset`
#   "radius": float,                         # footprint radius in metres (kraken 7..12, siren 3..5)
#   "tris": int, "verts": int,               # measured from the committed meshes
#   "surface_h": float,                      # how far the highest vertex sits above y = 0 (0.5..1.6)
#   "seed_key": String                       # "<kind>:<seed>"
# }
```
Rules the test must check (>= 25 assertions, `RESULT passes=N fails=0`, < 4 s):
- budgets: kraken `verts <= 6000`, siren `verts <= 3000`, `tris == verts / 3` within 2
  (triangles from index array length), `parts.size()` in 3..10.
- no NaN/INF in any vertex or normal of body and every part; every normal is unit length
  within 1e-3; every vertex colour alpha == 1.
- `radius` in the stated band, `surface_h` in 0.5..1.6, body AABB `position.y <= 0.05`
  (the body sits at/below the waterline so waves hide the seam) and `end.y >= surface_h - 0.1`.
- determinism: two `build(kind, 7)` calls give identical vert counts and an identical
  sha of the vertex array (use `Array` -> `var_to_bytes` -> `hash`).
- different seeds give different vertex hashes; different kinds have different
  `radius` bands and parts counts.
- `parts[i]["phase"]` values are distinct within one build (so they do not pulse in
  lockstep), `amp` in 0.08..0.4, `speed` in 0.3..1.6, `offset.length() <= radius`.
- a cached `build` is not required, but the test must call `build` at least 6 times and
  stay under 4 s.

Style target (you cannot see it, so make the numbers say it): kraken = a dark
green-black mound with 5-8 curling tentacles (tapered tube along a sine curve, tips
above the water), siren = a pale torso with two raised arms and a long tail coil.
Colour: kraken `#1d2b26`..`#2f4436` body with `#3d5c4a` tips, siren `#c8b6a4` skin with
`#2b4a56` tail. Do NOT claim it looks good — report numbers.
