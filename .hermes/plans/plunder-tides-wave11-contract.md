# WAVE 11 contract — six defects the user named from his own frames

Frozen. Three children, disjoint files. `main.gd` = orchestrator. `ALL SUITES OK` required.

User quotes: "diese langen weißen Linien … sind Scheiße", "das Schiff ist einfach unter Wasser
verschwunden", "Blut kam aber sieht komisch aus, ich weiß nicht was das für ein Monster ist",
"die Karte muss besser werden, besser erklärt, besser aussehen", "es muss ein Onboarding geben",
"Kampf versteh ich nicht: Kanonen während des Fahrens UND ein eigener Kampfbildschirm".

## A. Sea streaks + ship rides the waves — child A
Files: `scripts/render/ocean.gd`, `scripts/render/water.gdshader`, `scripts/render/water_body.gd`,
`tests/test_ocean.gd` (and `scripts/render/ship_ride.gd` NEW, pure).

1. **Kill the scratches.** The long, straight white streaks across the sea are the crest
   streak term: they are drawn as long unbroken lines independent of the actual crest. Replace
   with foam that only exists where `slope > gate` AND within the top 22 % of a crest, broken
   into segments of 2..7 m with 1..3 m gaps, following the local wave tangent, alpha
   0.20..0.45, never longer than 9 m on screen at dist 120. Assert: max segment length, gap
   presence, no segment outside a crest top, and coverage stays 2..12 % at wind 13..16.
2. **The ship must ride the swell** (`ship_ride.gd`, pure, deterministic):
   `func pose(water_height: Callable, wind_speed: float, t: float, length: float) -> Dictionary`
   returning `{"heave": float, "pitch": float, "roll": float}` where heave is the exact water
   height under the hull centre, pitch is the slope along the hull axis (deg, clamped ±7), roll
   is the cross slope (deg, clamped ±9) plus a small gust term. The visual hull must sit ON the
   surface: `heave` == sampled height within 0.05 m at the centre, and the bow/stern sample
   difference must produce the pitch. Assert: pitch/roll clamps, heave exactness on a synthetic
   plane and a Gerstner field, determinism, and that a hull never sits more than 0.12 m below
   the surface across 200 samples at wind 16. Do not wire it into main.gd (orchestrator does).

## B. Leviathan that reads, and a fight that reads — child B
Files: `scripts/render/leviathan.gd`, `scripts/combat/leviathan_fight.gd` (NEW), `tests/` for both.
Existing leviathan code stays compatible; add, do not remove.

1. **Silhouette**: a body 14..26 m long built from a spine curve, 5..7 humps above the surface,
   a jaw with teeth (9..13 per side) that opens 0..28 deg, 4 flippers, a tail fluke that beats
   0.35..0.6 Hz, a dorsal ridge of 6..9 spines. Vertex-coloured, no textures. Publish
   `class_size() -> Dictionary` and `phase(t)`.
2. **Blood that reads**: on a hit, 3 short-lived effects — a dark red cloud in the water
   (radius 1.2..2.4 m, alpha 0.30..0.55, life 4..7 s, tinted 0.35/0.05/0.06..0.55/0.10/0.10),
   15..30 droplets on parabolas (life 0.6..1.2 s), and a wound mark on the body that persists
   20 s (alpha 0.5, dark). No pure red (1,0,0) anywhere: min channel per wound colour >= 0.03
   and max <= 0.62.
3. **The fight** (`leviathan_fight.gd`, pure, seeded): states `surface/circle/ram/bite/sound`,
   each with a duration and a telegraph (1.2 s of visible warning before ram/bite), damage to
   hull and crew on a landed ram/bite, mitigation by crew and by firing grapeshot, and a
   warranty: a tier-1 skiff survives >= 25 s if it runs and <= 12 s if it stays still.
   Determinism for a seed and dt sequence. Tests >= 45 assertions.

## C. Chart + onboarding — child C
Files: `scripts/ui/chart.gd`, `scripts/ui/onboarding.gd` (NEW), `scripts/ui/hud.gd` (onboarding
trigger only), `tests/test_chart.gd`, `tests/test_onboarding.gd`.

1. **Chart**: a legend panel (what the dots/triangles/circles mean), port names readable at
   1280x800 (no overlap, >= 13 px), danger as a tinted band not noise, a "you are here" marker
   with heading, scale bar in metres, and a routes layer (known ports joined by dashed lines).
   Publish `state()["legend"]` with >= 5 entries and assert every entry has a label and a
   swatch colour.
2. **Onboarding**: a 6-step overlay that teaches throttle, helm/course, chart, board/engage,
   provisions, and the side-view combat. Each step: title, one line of text, an arrow pointing
   at the control it explains, `Next` 56 px, `Skip` 48 px, never blocking the ship's controls
   (dim only the taught area). Show it once per save (`Game.player["onboarded"]`), re-openable
   from the pause menu. Publish `state()["step"]`, `["total"]`, `["target_rect"]`. Assert:
   6 steps, order, arrow rect inside the viewport, Next/Skip >= 48 px, completes to
   `onboarded == true`, skipping sets it too, and no step's panel covers the joystick rect.
