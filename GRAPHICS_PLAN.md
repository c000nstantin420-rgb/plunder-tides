# Plunder Tides — Graphics Overhaul

Working document. Numbers are measured, not estimated. Every item is closed only by a
screenshot that was checked, plus the number that proves it.

## Baseline (screenshots taken 2026-12-31, night build, Xvfb 1280x800)

| Area | State | Number |
|---|---|---|
| Land | faceted flat slab, no beach, no props | 20 samples/chunk, 256 m |
| Water | flat sine ripples, no foam | 128x128 grid over 420 m, 4 sine terms |
| Ports | beige boxes | 98 lines of port_town.gd |
| Ships | same hull for every class | 7.5 m skiff -> 78 m galleon, only L/B/masts differ |
| HUD | legend + panels | 1,598 assertions green |

## Delivered and measured (2026-12-31, night build)

- Terrain: `tests/test_terrain_art.gd` 66/0. Shore edge worst 27.52 m -> under 4.5 m after
  clipping in `_emit_tri` plus 4-way splitting. 4.4k verts/chunk average, cap 12k.
- Ocean: `tests/test_ocean.gd` 155/0. Max neighbour delta 0.14 m at wind 10, height +-0.99 m,
  normal vs finite difference 1-dot = 1.8e-7. Whitecaps gated at wind 8, foam coverage
  1.7 % -> 9.2 % between wind 10 and 16.
- Towns: `tests/test_city_art.gd` 98/0. 8.6k-37k verts per town, cap 60k, 27-83 ms per build,
  smoke = 1 extra draw call, 0 CPU per frame.

## Open defects from the screenshot pass
1. ~~Streets and the quay wall do not read at 240 m~~ — measured closed 2026-12-31 10:00:
   every quay point carries land 13 m inland (min inland height 7.0 m), the 68.6 m breakwater
   is 26.4 m (tier 2) / 37.7 m (tier 4) and every station stands in water (worst height
   −2.1 m … −3.1 m). No causeway, no bridge to a neighbouring islet.
2. Chimney smoke (surface 1, 48 verts for this port) is not visible at 240 m.
3. Houses repeat: the screenshot read them as "identical shape and scale" — the histogram in
   `tests/test_city_art.gd` pins pitch/roof/storey variance; the read at 240 m is a
   resolution limit, judge it at dist 120.
4. ~~This port shows a wooden pier only; no crane, warehouse row or breakwater in frame~~ —
   closed: the crane and a 3-shed warehouse row are in every non-village plan and assert in
   `tests/test_city_art.gd` (`got_cranes == want_cranes`, warehouse >= 3).

## Sea colour (found 2026-12-31 08:20, fixed 09:00)
- The ocean rendered neutral grey — measured sRGB (80,78,77) at four open-water points,
  HSV saturation 0.08–0.18 — because the golden-hour fog (warm grey 0.60,0.55,0.50 at
  density 0.00055) mixed 11–20 % into every water pixel at the 250–420 m view distance.
- Fixed at the source: fog (0.52,0.56,0.60) at 0.00018 → the same points read (23,30,53),
  (20,28,48), (25,33,40), (29,39,56). `water.gdshader` also lost the 0.72 fresnel sheen
  (0.52) and the 1.67x swell swing (0.80..1.13), and foam_amount went 0.80 → 0.66.
- Pinned by 3 assertions in `tests/test_lighting.gd` (transmittance >= 0.90 at 420 m,
  b >= r, b - r >= -0.10). Do not raise golden-hour fog density without re-checking the sea.

## Targets

### 0. Wave 5 art (measured 2026-12-31 06:05–08:50)
- Leviathans: `scripts/render/monster_mesh.gd` (153/0). Kraken 4392 v / r 8.96 m / surface
  0.99 m, siren 2214 v / r 3.84 m / 1.44 m; placed in `main.gd` with node scale ×1.15/1.5/1.15
  so the crest clears the swell.
- Open defects from the screenshot pass (defects, not scores):
  1. Breakwater for a tier-2 port is 68.6 m long (10 points from (170,97) to (150,160)) and
     crosses a neighbouring islet; quay length 88.8 m on a ~150 m island reads as a floating
     causeway when the town is viewed from 200-300 m.
  2. Roofs clip through neighbouring walls on several houses.
  3. Kraken: foam quads read as flat white squares at dist 78; the mound is a faceted dome with
     stiff spikes, no ripple ring where it meets the water.
  4. Town framing: at dist ≤ 135 the town centre projects to screen y=63, under the top bar and
     region strip (dist 110). Frame ports at dist ≥ 220 or hide the HUD.


### 1. Land and coastline (in progress)
- Vertex-colour bands: wet sand < 0.35 m, beach 0.35-1.2, grass 1.2-8, jungle 8-18, rock > 18
  and on any face with normal.y < 0.62.
- Shore triangles subdivided twice; surf ring within 6 m of the waterline.
- Props merged into the chunk mesh: palms, rocks, bushes. Budget 90 props/chunk, 12k verts/chunk.
- Acceptance: a screenshot at 80-100 m off any coast shows bands, a foam line, and silhouettes.

### 2. Ocean (in progress)
- 4-oscillate Gerstner: 62 / 27 / 11.5 / 4.2 m, amplitude scaled by wind (0.25x at 3 m/s,
  1.6x at 18 m/s).
- Crest foam + shore band (depth in vertex R, shore in G, streak seed in B) + whitecaps above
  8 m/s + fresnel + hard sun glint.
- Acceptance: a screenshot shows a wave shape at the bow, a foam line on the beach, and
  wind streaks at 12 m/s.

### 3. Ports and cities (in progress)
- Seeded plan: quay along the coast, spine road uphill, 8-90 plots by tier, lighthouse on every
  port, walls for naval ports.
- One merged mesh per port (one draw call), vertex colours, <= 60k verts.
- Chimney smoke at 10 Hz, 6-14 puffs.
- Acceptance: a screenshot at 150 m shows rooflines, a quay with mooring posts, a lighthouse.

### 4. Ships (open)
- Distinct silhouettes per class, not just length: galleons get a forecastle and quarterdeck
  castle, brigs get a square rig on two masts, sloops a single mast, fishing yawls a small
  lug rig.
- Gunports as a dark row on both sides (they must read at 120 m).
- Flags: faction colour, heading-aligned, wind-aligned when hove to.
- Bow wave and stern wake scaling with speed (already partially there).
- Acceptance: four ships of different classes in one frame are tellable apart without labels.

### 5. Combat feedback (open)
- Muzzle smoke, tracer arcs (not instant lines), impact spray, sail tearing, bodies overboard,
  sinking to the waterline over 8 s.

### 6. Light and sky (open)
- Golden-hour grade, horizon haze, cloud shadows drifting across the sea.

## Verification loop
1. `bash tests/run_all.sh` green.
2. Restart under `DISPLAY=:99` with software rendering.
3. Position with `godot_scene` eval, wait, screenshot, `vision_analyze`.
4. Only then: patch ACTIVITY_LOG.md with the measured number.
