# WAVE 7 contract — real ship combat + a sea that reads as water

User verdict on wave 6: "Seitenansicht noch echt kacke. Soll ein richtiges Kampfsystem
geben mit Kanonen voll auf den Booten, entern, ergeben, plündern. Alles noch sehr roh.
Auch Ozean muss besser."

Reality: repo `/home/constantin/Documents/plunder-tides`, Godot
`$HOME/godot/Godot_v4.7.2-stable_linux.arm64`. Suite: `bash tests/run_all.sh`, last line must
stay `ALL SUITES OK` (35 suites). `scripts/main.gd` is the orchestrator's: children never
edit it. Files outside your list are read-only. Tabs, comments English, no autoloads or
`class_name` in leaf modules, no `print()` in modules. Tests print
`RESULT passes=N fails=0` and exit 0.

Reference doc for the art numbers: `GRAPHICS_PLAN.md`.

---

## A. Combat screen, real pass — `scripts/ui/combat_screen.gd` (+ `tests/test_combat_screen.gd`)

Owner: child A. Same public API as now (main.gd already calls these; do not rename):

```gdscript
extends CanvasLayer
var main = null
var duel = null
func open(p_duel) -> void
func close() -> void
func is_open() -> bool
func tick(dt: float) -> Dictionary
func state() -> Dictionary        # {"open": bool, "buttons": {ID: [x, y, w, h]}}
```

What must change (this is the defect list from the last frame):

1. **A broadside is a volley, not one dot.** When `duel.fire()` returns several guns, the
   screen must show every shot: muzzle flash per gunport, a smoke cloud that drifts and
   thins, balls leaving in a 120 ms stagger, water splashes where they miss (a white
   column that rises and falls) and splinter bursts where they hit. Today exactly one
   ball was visible in the frame.
2. **Ships get a real silhouette**: hull with wales and a wale stripe, a row of square
   gunports, bowsprit, stern castle for tier >= 4, masts with yards and square sails with
   belly shading, rigging lines, a pennant, a bobbing/heel response (roll toward the
   firing side on recoil, list when hull < 40 %). No boxes, no rectangles standing in for
   a sail.
3. **Impact and damage must read**: water splash columns, splinters at the hull, sail
   holes when chain shot connects, a fire that grows with `sim.ship.fire`, a list and
   sinking animation when hull reaches 0, an enemy striking its colours (flag down,
   white pennant up) when it surrenders.
4. **Boarding must be visible**: grappling lines arcing between the ships, then crew
   figures crossing the gap and a melee marker (clashing dots + a strength bar) while
   `duel` is in the boarding state. Keep it primitive but readable: 5-8 crew figures of
   the same shape as `scripts/render/crew_figure.gd`.
5. **Touch**: keep FIRE/CHAIN/GRAPE/BOARD/CEASE/X, add `GRAPPLE` (starts boarding when
   `duel.can_board()`) and `TAKE` (appears when the enemy has struck, hands over to
   `duel.take_prize()` from child B). Every button >= 56 px, published in `state()`.
6. Include an ocean backdrop drawn by `scripts/render/ocean_band.gd` (child C) when it
   exists: `OceanBand.draw(c: CanvasItem, sz: Vector2, t: float)` — preload it with
   `ResourceLoader.exists("res://scripts/render/ocean_band.gd")` and fall back to your own
   sky/sea bands otherwise. Do not create that file yourself.

Tests: keep every existing assertion green, add >= 30 more: every published button >= 48 px,
a 4-gun volley spawns >= 4 effects (`state()["fx_count"]` or the effects array), splash and
splinter counts > 0 after a miss and a hit, boarding state shows the grapple lines, the
TAKE button appears only after a surrender, `open()` with `duel == null` still safe.

---

## B. Combat rules: volley, grapple, surrender, plunder — `scripts/combat/duel.gd`
(+ `tests/test_duel.gd`) — owner: child B.

Owner: child B. Keep every existing function and its behaviour (child A builds on it);
ADD this:

```gdscript
## Broadside volley: all guns whose timer is up fire within `STAGGER_TOTAL` seconds, each
## with its own trajectory dict. Fire() must report the volley as individual shots with a
## "delay" key (0.0 .. STAGGER_TOTAL) so the screen can stagger them.
const STAGGER_TOTAL := 0.42

func can_grapple() -> bool              # range <= 35.0, both ships afloat
func grapple() -> Dictionary            # {"ok", "reason"} — locks the ships together
func grappled() -> bool
func boarding_round(dt: float) -> Dictionary
## {"active": bool, "me": {"crew": int, "strength": float}, "them": {...},
##  "winner": ""|"me"|"them", "casualties": {"me": int, "them": int}}
## Crew counts decide, exactly like scripts/combat/boarding.gd does, but with the grapple
## lock: neither ship can move or fire a full broadside while grappled.

func enemy_morale() -> float
func enemy_strikes() -> bool            # set when the enemy has struck its colours
func take_prize() -> Dictionary
## {"ok": bool, "gold": float, "goods": [{"id": String, "qty": float}],
##  "crew_taken": Array, "ship_def": String, "text": String}
## Only valid when enemy_strikes(). Transfers gold/goods into the player's ship dict
## (passed at setup), converts up to `prisoner_cap` crew into prisoners with a ransom value,
## marks the enemy `captured` (not sunk) and ends the duel as "prize".
## The haul must scale with the enemy def's cargo and tier, not be a constant.

func scuttle() -> Dictionary            # burn/scuttle a struck prize: {"gold": float}
```

Rules the tests measure:
- a 6-gun broadside returns 6 shots, each with `delay` inside `STAGGER_TOTAL`, and the total
  volley damage equals the sum of per-gun damage rolls (+-1 %).
- grappling requires <= 35 m; a grappled pair cannot bring a full broadside to bear
  (only guns on the enemy side of the lock) — assert the shot count drops.
- boarding rounds apply casualties on both sides, the side with more crew wins in <= 20 s,
  and both `me` and `them` crew counts drop.
- surrender happens only below `enemy_morale() < 0.35` and never when the enemy hull is
  above 60 % — a healthy captain does not strike.
- `take_prize()` is refused unless `enemy_strikes()`, and its gold/goods scale with tier:
  tier 1 >= 120 gold, tier 4 >= 900 gold, goods quantity > 0 for cargo-carrying hulls.
- determinism for a given seed and dt sequence (the new paths included).
- every previous assertion still passes unchanged.

Tests: >= 110 assertions, < 3 s.

---

## C. Ocean that reads as water — `scripts/render/ocean.gd`, `scripts/render/water.gdshader`,
`scripts/render/ocean_band.gd` (+ `tests/test_ocean.gd`) — owner: child C.

Owner: child C, both new and existing files in `scripts/render/` for the sea only.

1. **Swell and chop** (`ocean.gd` + `water.gdshader`): 4 Gerstner octaves with the
   wavelengths from `GRAPHICS_PLAN.md` (62 / 27 / 11.5 / 4.2 m), amplitudes 1.1 / 0.55 /
   0.24 / 0.09 m, steepness 0.75 / 0.62 / 0.45 / 0.3, plus a wind-aligned chop term that
   scales with `set_wind(speed, dir)`. Phase must vary per world position so crests stop
   looking like a marching pattern (test: autocorrelation of the height field at 30 m lag
   stays < 0.35).
2. **Foam**: whitecaps only where the surface slope exceeds a threshold, plus a shore band
   that fades with depth (`shore_foam` around every island, width 3-6 m), plus the wake
   trail already in `scripts/render/wake.gd` (do not edit that file).
3. **Light**: Fresnel reflection of the sky colour, a specular sun glint that follows
   `set_sun(azimuth_deg, elevation_deg)`, depth-based colour (deep 0.02/0.09/0.13, shallow
   0.10/0.35/0.38), and a horizon haze band so the sea does not end in a hard line.
4. **`scripts/render/ocean_band.gd`** (NEW): a pure canvas draw helper for child A's 2D
   combat screen, `static func draw(c: CanvasItem, sz: Vector2, t: float) -> void` —
   sky gradient, sun disc with a glow, layered wave strokes that scroll with `t`, a horizon
   haze line, and a whitecap sparkle field. No textures, no nodes, no random per frame
   (seeded, stable when `t` repeats). <= 120 lines.
5. Keep `set_wind` / `set_wave_time` / the existing public API that `main.gd` calls; add new
   setters rather than renaming.

Tests (`test_ocean.gd`, >= 60 assertions): height field bounds within the summed amplitudes,
the autocorrelation number above, foam only where slope > threshold, band draw does not
allocate per frame (measure that two draws with the same `t` produce identical vertex
counts), `ocean_band` draw is deterministic for equal `t`, and `test_water.gd`/`test_sea.gd`
stay green.
