# WAVE 8 contract — two named defects, one owner each

Frozen. `scripts/main.gd` belongs to the orchestrator (do not edit). `tests/run_all.sh` must
end `ALL SUITES OK`. Two children, disjoint files.

---

## A. Battle screen: arcs and a readable log — child A
Files: `scripts/ui/combat_screen.gd`, `tests/test_combat_screen.gd` (read the file first; it
is ~1300 lines, 182 assertions green, diagonal composition already in).

Defect 1 — **the shot trajectory is flat.** At the new depth layout a ball leaves the near
ship's gunport at screen y ~600 and hits the far ship at y ~450, but it is drawn as a
straight horizontal line, so it reads as a laser. Fix:
- A shot is a **parabola in screen space**: start at the firing gunport of side S, end at the
  impact point on the target hull, apex lifted by `arc_h = clamp(dist_m * 0.22, 18, 90) px`
  above the straight chord. Draw it as a dotted trail (6..10 dashes, alpha fading) plus the
  ball itself; the ball follows the parabola with `t` in 0..1 over `flight = clamp(dist_m /
  220, 0.45, 1.5)` seconds.
- Impact point must lie inside the target hull rect (published in `state()["layout"]`), not
  at a fixed y.
- Splash landing for a miss: at the parabola's far end on the water plane of the *target's*
  waterline (or the near waterline when our own shot falls short) — never at the near
  waterline for a far miss.

Defect 2 — **the combat log sits on the water and touches the FIRE row.** Fix:
- Give the log its own plate: a rounded dark panel (>= 0.72 alpha) sized to the longest line,
  anchor bottom-left with a 16 px margin above the button row, hairline 1 px border in the
  panel colour, text at 14 px with a 2 px shadow. The panel rect must be published as
  `state()["log_rect"]` and must not intersect any published button rect (test).
- Three lines max, oldest last, newest on top, alpha 1.0 / 0.8 / 0.6 by age.

Numbers to publish (extend, do not remove existing keys): `state()["layout"]` gains
`"gunport_me": {"x", "y"}`, `"gunport_them": {"x", "y"}`, `"impact_them": {"x", "y"}`;
`state()["traj"]` reports `{"arc_h": float, "flight_s": float, "dashes": int}` for the last
shot fired.

Tests: >= 25 new assertions — arc height inside 18..90 and growing with distance, flight time
inside 0.45..1.5, at least 6 dashes, ball position at t=0.5 within 1 px of the analytic
parabola, impact inside the target hull rect, miss splash on the target waterline, log rect
non-empty, no intersection with any button rect, log rect inside the viewport, alpha sequence
1.0/0.8/0.6, old assertions all green.

---

## B. Sea foam that actually reads — child B
Files: `scripts/render/ocean.gd`, `scripts/render/water.gdshader`,
`scripts/render/water_body.gd`, `scripts/render/ocean_band.gd`, `tests/test_ocean.gd`.

Measured defect: at wind 16 m/s the whitecap mask covers 15.73 % of the sampled surface, but
the rendered frame shows **0 whitecaps** on open water (verified by vision on
`shots/w7_sea_wide.png`, wind pushed to 16 m/s). The mask is computed; the pixels are not
there. Either the foam term is multiplied away after the mask, or its colour is too close to
the water so it never crosses the eye's threshold, or the coverage is a few specks.

Fix and prove it:
1. **Colour**: whitecap foam must go to a bright, near-white tint (> 0.80 in every channel)
   with the foam mask as alpha, not a subtle lightening. Keep 6..94 % lightness (no pure
   white).
2. **Scale**: a whitecap must be >= 6 px across at the gameplay camera (dist 120, fov 38,
   1280x800). Publish a `foam_px_estimate(wind_speed)` helper in `ocean.gd` that returns the
   expected on-screen size and assert `>= 6` at wind >= 13.
3. **Coverage**: raise the slope gate slightly (harder whitecaps, fewer but real) so
   `foam coverage` lands 2..6 % at wind 13 and 6..12 % at wind 16 (measured, not asserted
   blind — print the sampled number).
4. **Crest streaks**: add a crest line along the wave direction on the top 30 % of a crest so
   the swell reads even between whitecaps. Pure function of (pos, t, wind), no per-frame
   randomness.
5. **Sun glint**: the specular lobe must be wide enough to see at 120 m — publish
   `glint_width_deg()` and assert >= 8.
6. `ocean_band.gd` (the 2D sea) gets the same treatment: bright foam cores, and its
   `HORIZON_AT` must be a parameter of `draw(c, sz, t, horizon_frac)` with a default, so the
   battle screen can put the horizon on the enemy waterline. Default 0.58.

Tests: >= 40 new assertions — the colour/alpha maths (mask 1.0 -> rgb > 0.8), foam_px_estimate
bounds at 8/13/16/22 m/s, coverage bands with the printed numbers, crest streak presence on
the top 30 % and absence in the trough, glint width, ocean_band horizon parameter honoured,
everything deterministic for equal t, old ocean/water assertions green, full suite green.

## Verification the orchestrator will run on both

`bash tests/run_all.sh` -> `ALL SUITES OK`, then
`DISPLAY=:99 $HOME/godot/Godot_v4.7.2-stable_linux.arm64 --path . --script tools/shot_wave7.gd`
and `tools/shot_sea.gd` for frames. Report real numbers only; the orchestrator judges pixels.
