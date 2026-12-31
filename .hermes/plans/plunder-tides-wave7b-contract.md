# WAVE 7 addendum (round 2) — the battle screen must have DEPTH, not a lineup

User verdict on the wave-7 screen: "Nein der kampfbildschirm ist kacke. Die sollen versetzt
nebeneinander sein und besser aussehen."

Reading of that: both ships sit on ONE horizon line, mirrored left/right, at the same size —
a 2D lineup. He wants a **diagonal, offset composition**: our ship near and low, the enemy
further away and higher on the canvas, smaller, so the two waterlines differ and the sea reads
as a plane receding. Plus a genuine art pass.

Owner: child. Files: `scripts/ui/combat_screen.gd`, `tests/test_combat_screen.gd` ONLY.
API must not change: `open/close/is_open/tick/state/press`, `var duel`, `var main`.
`tests/run_all.sh` must end `ALL SUITES OK`.

## 1. Composition (the actual complaint)

Two ships on different waterlines, diagonal, offset in depth:

| ship   | anchor x      | waterline y   | scale |
|--------|---------------|---------------|-------|
| me     | 0.26 · W      | 0.79 · H      | 1.20  |
| them   | 0.77 · W      | 0.58 · H      | 0.86  |

- The diagonal between the two waterlines must sit between 15° and 25° of screen angle.
- The enemy is *behind*: drawn before the player, tinted 18-24 % toward the horizon haze
  colour, its waterline foam and wake smaller (×0.7), its shadow offset shorter.
- The player ship is *in front*: full contrast, a foam collar at its waterline, a shadow
  beneath that is 1.15× the hull length.
- Collision: neither hull may leave the frame; the player's masts may overlap the horizon,
  the enemy's may not overlap the player's hull.
- Water occupies the band below the enemy waterline; above it is sky. A horizon haze band
  sits at the enemy waterline, not at the player's.

## 2. Depth cues on the water

- Swell stripes must get denser and flatter toward the horizon (perspective), and wider and
  taller near the bottom edge. Two stripes at the bottom, five at the horizon minimum.
- A perspective shortcut: draw the water as horizontal bands whose vertical spacing shrinks
  with distance (1/d-ish), plus foam streaks that scale with the same factor.
- Everything animated by the same `t` as before; no per-frame random.

## 3. Art pass (what "besser aussehen" means here, measured not vibes)

- Sky: vertical gradient + 3 cloud bands + a sun disc with a 5-ring glow + horizon haze.
- Hull: keep the existing sheer curve, strakes, wale stripe, gunports, masts, sails, but add
  a rim light on the side facing the sun (a 2-3 px lighter edge), a darker underside, and
  a water reflection of the hull (vertically flipped, 35 % alpha, blurred by drawing 3 offset
  copies).
- Muzzle smoke: puffs must drift up-wind and expand, not just fade.
- Splashes: 3 layers (white core, grey outer, foam ring) — not one column.
- Palette: no pure black or pure white fills; clamp fills to 6 %..94 % lightness. (Any colour
  literal in the draw code must be checked against that clamp by a test that parses the file.)

## 4. Numbers the screen must publish (so the fix is verifiable without pixels)

`state()["layout"]` must report, in screen pixels at the current size:
```gdscript
{"me": {"x": float, "y": float, "scale": float, "hull_w": float},
 "them": {...same...},
 "horizon": float, "diag_deg": float, "haze_mix_them": float}
```
`state()["fx_count"]` stays.

## 5. Tests (>= 30 new assertions, all old ones green)

- `layout()` at 1280x800: `me.y > them.y + 0.10*H`; `me.scale / them.scale >= 1.3`;
  `abs(me.x - 0.26*W) <= 4` and `abs(them.x - 0.77*W) <= 4`; `diag_deg` in 15..25.
- Both hulls fully inside the viewport rect at 1280x800 AND at 700x500 (recompute on resize).
- The enemy is drawn before the player: assert on the draw order list the screen builds
  (`state()["draw_order"]` = ["them", "me"] or the painter's algorithm index list).
- `haze_mix_them` in 0.18..0.24 and `haze_mix_me == 0.0`.
- Water band count: >= 2 stripe rows near the bottom and >= 5 near the horizon, spacing
  monotonically decreasing with y.
- Colour clamp: parse `res://scripts/ui/combat_screen.gd`, find every `Color(r, g, b)` literal,
  assert none is exactly (0,0,0) or (1,1,1) — cheap, and it kills the crushed fills.
- Keep every existing assertion (buttons, volley counts, boarding, prize, TAKE).

## 6. Verification you can do without pixels

Run the offline rig yourself and print the numbers:
```bash
DISPLAY=:99 $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --path . --script tools/shot_wave7.gd
```
It opens a duel, fires, grapples, and writes `shots/w7_volley_a.png`, `w7_boarding.png`.
Print `state()["layout"]` to stdout, and put a line `LAYOUT ...` in your report with the real
numbers. If the rig crashes, say so instead of hand-waving.

Report: file sizes, assertion count, the LAYOUT line, and one paragraph on what changed
visually. No claims about how it looks — you cannot see pixels; the orchestrator judges.
