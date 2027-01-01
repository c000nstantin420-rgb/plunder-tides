# WAVE 9 contract — make the battle screen look premium

Frozen. Files: `scripts/ui/combat_screen.gd`, `tests/test_combat_screen.gd` only.
API stays (`open/close/is_open/tick/state/press`, `var duel`, `var main`); all existing keys
of `state()` stay, new keys are added. Tree must end `ALL SUITES OK`.

The screen already has: diagonal depth layout (me 0.26W/0.79H/1.20, them 0.77W/0.58H/0.86),
26 perspective swell rows, rim light, hull reflection, 3-layer splashes, arcing dotted ball
trails, log plate, grapple lines, sinking + strike pennants. What it still lacks is
*craft*. These are the deliverables, in priority order.

## 1. Lighting and volume (the biggest win)

- Hull: three vertical zones — sunlit upper strake (lighten 12 %), mid body, shadowed
  underside (darken 22 % toward the water). No flat single fill.
- Sails: each square sail gets a belly highlight (elliptical, 18 % lighter), a trailing
  shadow lobe, a reef band at the foot, and a 1 px light edge on the sunward side.
  Sails must visibly fill/billow; when `sim.ship.sail < 0.35` they scallop and lose the
  highlight.
- Masts/yards: 2 px dark line with a 1 px light edge; fighting tops as small ellipses.
- Ambient: at `sim.ship.fire > 0` the hull gets a warm bounce light from the flames
  (alpha 0.10..0.35 with fire), so a burning ship lights itself.

## 2. Broadside that feels like a broadside

- All guns of a salvo produce smoke **banks**: each puff is 3 overlapping circles (core,
  mid, thin outer) that expand from 6 px to 26 px over 1.1 s, drift on wind `(-13, -34)`,
  and fade 0.55 -> 0.0. A 4-gun salvo must read as one rolling cloud, not 4 dots.
- Muzzle flash: 3-frame star (white core, yellow mid, orange outer), scaled by caliber.
- **Screen shake** on every hit: 6..14 px, decaying over 0.35 s, scaled by damage
  (`shake_px = clamp(damage * 0.45, 6, 14)`), and a 1-frame white hit flash on the struck
  hull (alpha 0.35). Publish `state()["shake"]` and `state()["flash"]`.
- Wreck debris: on a sinking, 12..18 plank shards fly from the hull with gravity and
  splash; the hull submerges 1.4× its beam over 3.5 s with a foam burst at the waterline.

## 3. Fix the log plate vs our own hull

Measured defect: the 3-line plate `[22, 621, 279, 71]` overlaps our hull rect
`[245.7, 545.6, 211.9, 109.5]` by 34 px. Fix by moving the plate, not shrinking the text:
place it bottom-left but **left of the near ship's hull** and **below the waterline band**,
or right-aligned against the CEASE button — whichever gives 0 intersection at 1280x800 and
700x500 while keeping the 16 px gap to the button row. Publish the chosen rect; assert
`log_rect.intersects(hull_rect) == false` at both resolutions, and that the plate is fully
inside the viewport.

## 4. Readability at a glance

- Hull bars: current/ghost damage bar (the lost chunk drains over 0.6 s), a tick at the
  last hit, and a numeric label.
- Reload: per-gun pips under each ship's bar (one pip per gun, filled when loaded, sweeping
  while reloading) — the player must see that 3 of 4 guns are ready.
- Range band: keep, but add the boarding zone as a hatched red band and the current range
  as a marker with the number, not just a triangle.
- Fire on a ship: 5 flames animate; when `fire > 0.6` add a smoke column rising from the
  hull for 3 s.

## 5. Tests (>= 35 new, all old green)

- Hull/sail colour zones: 3 distinct fills per hull (assert on the colour list the draw code
  builds), sail highlight present and removed below the sail threshold.
- Smoke bank: a 4-gun salvo spawns >= 12 puff circles; each puff expands monotonically and
  its drift is on the wind vector; total smoke alpha over the salvo >= 1.2.
- Shake: `state()["shake"]` in 6..14 and proportional to damage; decays to 0 within 0.4 s;
  `flash` 0.35 for exactly one frame after a hit.
- Sinking: plank count 12..18, hull submersion 1.4× beam at the end, foam burst emitted once.
- Log plate: no hull intersection at 1280x800 and 700x500, inside viewport, gap to buttons
  >= 16 px, 3 rows.
- Ghost bar drains over ~0.6 s, pips equal the gun count, range marker shows the number.
- Everything deterministic for equal `t` and equal duel state.
