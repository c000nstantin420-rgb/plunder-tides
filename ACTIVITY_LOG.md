# Activity log — Plunder Tides

## Night 1 (2026-12-31)

### 01:25–01:35 — Skeleton (orchestrator)
- Project created at /home/constantin/Documents/plunder-tides (Godot 4.7.2, GL Compatibility).
- Autoloads DB / Bus / Game / Save, save_lib with Vector2 JSON roundtrip.
- `tests/run_all.sh` + `tests/test_selftest.gd` → `RESULT passes=4 fails=0`, `ALL SUITES OK`.

### 01:30–02:00 — Render layer (orchestrator)
- scripts/render/ship_mesh.gd: procedural low-poly hull (14 stations x 8 profile), deck, bowsprit,
  rails, masts, two square sails per mast. Vertex-colour materials, cache per size.
- scripts/render/water.gdshader + water_body.gd: camera-following 128x128 grid (420 m), analytic
  wave normals, depth tint from vertex colour, crest and shore foam, wind streaks.
- scripts/render/terrain_chunks.gd: 256 m chunks, 20 samples, vertex-colour bands + slope darkening.
- scripts/render/camera_rig.gd: fixed-north top-down, pitch 56°, fov 38, soft follow, pinch zoom 34–320.
- scripts/render/wake_trail.gd + wake.gdshader: foam ribbon from aged points, noise-broken alpha.
- scripts/render/crew_figure.gd: procedural low-poly crew bodies from the `look` dict (skin/hair/hat/
  beard/shirt/height/build), ~30 boxes per figure, deck placement, hidden beyond 110 m.
- scripts/render/port_town.gd: merged ArrayMesh per port — quay, houses with gable roofs, lit
  windows, lighthouse, moored boats, anchored to `world.nearest_land`.
- scripts/ui/hud.gd: canvas-drawn HUD (top bar, wanted, minimap with contact chevrons, ship panel,
  joystick, PORT/STBD/BOARD/PUMP, DOCK, zoom, dialog box with options).
- scripts/ui/chart.gd: chart overlay (M) — islands from chunk features, ports, trade routes,
  region danger haze, player triangle, legend.

### 02:00–02:40 — Wave 1 subagents (4 parallel), results verified by the orchestrator
| module | files | test |
|---|---|---|
| world gen | scripts/world/world_gen.gd (802 lines) | `RESULT passes=27 fails=0` (553 ms, 200 chunks in 50–63 ms) |
| data | scripts/data/{ships,cannons,goods,crew_archetypes,upgrades,navy_tiers}.gd | `RESULT passes=83 fails=0` |
| crew gen | scripts/crew/crew_gen.gd + scripts/data/crew_names.gd | `RESULT passes=23 fails=0` (987 distinct names per 1000) |
| combat sim | scripts/combat/{ship_sim,boarding}.gd | `RESULT passes=111 fails=0` (flood 833.4 s, 8 hits to sink) |

Measured: sloop 12-pdr sinks the skiff in 7 hits; skiff 4-pdr needs 50 hits on a sloop.

### 02:40–03:20 — Integration (orchestrator)
- scripts/main.gd rewritten around ShipSim: player ship, enemy spawns (merchant/naval), salvo fire
  with tracer + splash, boarding via Boarding, plunder with gold/cargo/heat/renown, capture on
  hull 0 (respawn at spawn point, gold -40, wanted -25), port dialogs (market / yard / tavern /
  governor), day tick with rations, heat decay, chart overlay.
- Verified live: 3 enemies spawn within 450 m; 4x 4-pdr hits → enemy hull 130 → 118 and 3 leaks;
  boarding 3 vs 10 crew loses as expected (log "Repulsed"); gold/renown unchanged on a loss.
- Screenshots inspected: shots/boot2.png (ship + HUD), shots/sail3.png (water), shots/port3.png
  (quay + boats), shots/port4.png (town + lighthouse at 160 m), shots/combat2.png, shots/chart2.png.
- Fixes this round: water LIGHT identifier (spatial shader), wake hidden under waves (raised to y=1.0),
  wake banding (noise alpha), guns had no stats (equip_cannons now passes full cannon defs),
  merchant flee only when the player is a threat, board flag consumed once, enemy crew scaled by tier,
  top bar spacing, off-screen contact chevrons, chart island clutter (min radius 26 m, label culling,
  danger as circles).

### 03:20–04:00 — AI + economy wired into the loop (orchestrator)
- Enemy AI now comes from scripts/ai/*: merchant (flee only when the player is a threat,
  renown surrender), navy (broadside orbit, boarding, retreat), director (0-3 spawn intents,
  hunter fleet at wanted >= 60 spawning 2 ships via `fleet_for`). local fallback AI removed.
- Economy screens now use scripts/econ/*: market (`begin_visit`, price, stock, buy, sell),
  shipyard (`available`, `price`, `buy`, `repair_cost`, `repair`), tavern (`crew_for_hire`,
  `hire_cost`, `grog_issue`), governor (`bribe_cost`, `bribe`).
- Verified live: market over Ravenmouth lists 6 options, buying rum took 60 -> 42.9 gold and
  put rum in the hold; tavern 5 options; governor 2 options; repair quote 0 at full hull.
  Godot errors: only the V-Sync driver warning.
- Dialog layout fix: panel height now derives from the option count (up to 4 columns x N rows);
  before the fix a 6-option market overflowed its frame (shots/market1.png vs market2.png).

### 04:00 — test state
- `bash tests/run_all.sh`: all suites green EXCEPT `tests/test_roster.gd` (171 passes / 5 fails)
  which is still being written by the running subagent. Do not trust that suite until the child
  reports; it also flags `DB.` inside scripts/ui/crew_screen.gd (autoload in a UI module).

### 04:00–05:00 — Sinking, lifeboats, hidden reserve, souls-like loop (orchestrator + subagent)
- `scripts/loop/fate.gd` (subagent, `RESULT passes=307 fails=0`): `escape_roll`, `stash_share`,
  `corpse_marker`, `can_recover`, `capture_outcome`, `restart_penalty`.
- Scene wiring in `scripts/main.gd`:
  - plunder splits 25 % into `Game.player.stash`, 75 % into the purse (`shots` check: "Bought rum"
    run showed 60 -> 42.9 gold; plunder log now reads "N gold, M stashed").
  - hull 0 no longer teleports you home: `fate.escape_roll` decides lifeboat vs capture.
  - escape: crew trimmed to survivors, hull becomes a stolen fisher with 22 hull, wanted -20,
    renown +2, purse dropped as a wreck marker.
  - capture: `capture_outcome` → ransom dialog only at renown >= 400 AND mean crew skill >= 0.5
    (ransom = min(stash x 0.8, 400 + renown)), else gallows → `restart_penalty` (renown halved,
    stash halved, deaths +1, wrecked ship becomes a stolen fisher at the nearest haven).
  - third outcome 'fled' (renown >= 700 and stash > 0): the name talks you out of the noose —
    renown x 0.85, stash untouched, ship lost. Measured: renown 800 → 680, stash 100 → 100,
    log "Fled the yardarm on your name alone".
  - wreck recovery: walking within 40 m restores the purse + cargo; stale after 3 game days;
    chart draws a red cross with the gold amount; HUD shows "WRECK <n>m" and "DEATHS n".
- Measured in the live build (1280x800, llvmpipe): sink at gold 240 / stash 300 → purse 0,
  wreck marker 240 g, escape succeeded → fisher hull 22, crew 3 → 2, stash 300 intact;
  gallows path halved renown, ransom dialog appeared with crew mean skill 0.9 (720 g) and was
  absent at mean skill 0.23 — the gate works as designed.

### Test state at 05:00
- `bash tests/run_all.sh` → `ALL SUITES OK`, 1191 assertions: fate 307, roster 206, econ 155,
  combat 111, quests 95, ai 93, data 83, portrait 55, layout 32, world 27, crew 23, selftest 4.

### 05:00–06:00 — Crew screen, portraits, mutiny wired into the loop
- `scripts/ui/crew_screen.gd` is now a live overlay: `crew_screen` child of main, opened with C or
  the CREW button, ESC closes it, refreshed every 0.75 s while open.
- `scripts/ui/portrait_gen.gd` drives the captain bust in the ship panel (42x42, cached by
  look signature) — 96x96 ImageTexture, so it also feeds the roster rows later.
- `_crew_state()` copies `Game.player.rations` / `.water` into `sim.ship.rations` /
  `sim.ship.water_store` before opening the overlay (without this the panel read "0.0 days"
  for both — first screenshot showed it, fixed).
- Mutiny is real now: every game hour `roster.mutiny_risk(crew, gold, rations_ratio,
  recent_loot)` is rolled at `risk/24`; on a hit one random crew member leaves with 30 % of the
  purse and a dialog names the risk percentage. `_recent_loot` decays 12 g/s and rises on plunder.
- Screenshots: `shots/crew1.png` (roster: 3 rows, busts, skill bars, MOR/HPT/LOY, provisions,
  mutiny 47 %, "Muster stations"), `shots/hud_portrait1.png` / `hud_portrait2.png` (bust in the
  ship panel; first pass overlapped the HULL bar, now 42x42 at py+2).

### Test state at 06:00
- `ALL SUITES OK`, 1192 assertions (adds traits-parity work and treasure/expedition modules to
  two subagents still running).

### 06:00–06:30 — Traits, treasure charts, shore parties in the loop
- `scripts/data/traits.gd` (subagent, `RESULT passes=119 fails=0`): 16 traits with weights,
  `weight()/ids()/display()`; `roster.gd` now reads it instead of its local table.
- Fixed a content bug the trait sweep exposed: `crew_gen.gd` rolled from 10 ids of which four
  (`steady`, `lucky`, `veteran`, `saint`) never existed in the data — those 40 % of crew read
  neutral everywhere. Now rolls the real 16 ids, morale/loyalty/effort come from trait weights,
  and `tests/test_crew_gen.gd` was updated (23/0).
- Treasure (`scripts/quest/treasure.gd`, 134/0) is wired: port option "Charts & shore" buys a
  chart for 140 g; the active chart shows a hint line ("South-west, 835 fathoms, beneath the
  split rock"), draws a circled X with the distance on the chart, and enables `DIG [F]` within
  35 m. Dig splits 25 % into the hidden reserve (measured: 894 g dug -> 670.5 purse + 223.5 stash).
- Shore parties (`scripts/quest/expedition.gd`, 180/0): `_dispatch_party` sends 2-4 hands with
  rope + cutlass, `_step_expeditions` runs them hourly with the region danger, `_landing_return`
  pays gold, adds goods, takes prisoners into the crew and writes wounds/deaths back onto the
  roster by member id (measured: 534 g, 2 wounded, 0 dead; earlier run 331 g with 2 dead).
- Screenshots: `shots/chart_x1.png` (chart with "X 1212m" marker, no legend overlap).

### Test state at 06:30
- `ALL SUITES OK`, 1598 assertions over 15 suites (traits 119, expedition 180, treasure 134,
  fate 307, roster 206, econ 155, combat 111, quests 95, ai 93, data 83, portrait 56, layout 32,
  world 27, crew 23, selftest 4).

### Open for the next session
1. `scripts/ship/layout.gd` fit-out UI in the shipyard screen (allocation sliders/steppers).
2. Prisoner handling screen: sell to a slave market, press into service, ransom.
3. Tuning: skiff 4-pdr vs sloop (3 dmg vs 130 hull) — gate by port tier or teach "rob fishers first";
   measure hits-to-sink for every ship pair in a test.
4. Sirens and sea monsters exist as AI modules but never spawn as entities (only a log line).
5. Uninstall the Godot dev bridge (`godot_health uninstall_bridge`) before any export.

### 03:08–03:18 — Coordinator pass 2 yielded to a live concurrent session
- Baseline measured before yielding: `bash tests/run_all.sh` -> `ALL SUITES OK`, 16 suites,
  1762 assertions (wind 137 added since the last log entry), 12.2 s wall.
- A second coordinator session was already running in this tree while this pass started:
  it created `scripts/render/props.gd` 03:07, `scripts/sea/wind.gd` 03:07,
  `scripts/ui/chart.gd`+`hud.gd` 03:06, `scripts/ship/cargo.gd` + `tests/test_cargo.gd` 03:12,
  `scripts/render/buildings.gd` 03:13, `scripts/render/ocean.gd` 03:14 and edited
  `main.gd` 03:12/03:14 and `terrain_chunks.gd` 03:16, with live headless probes in between.
  Two writers on one tree = lost updates, so this pass wrote nothing into the project.
- Verified read-only in the live build (1280x800, llvmpipe, `:99`): `shots/g3_shore.png`.
  Terrain bands + surf ring + props do render; the chunk stats for the port chunk are
  beach 52 / grass 229 / jungle 162 verts, 11 props (5 palms), 965 tris.
  Spawn view shows no land because the nearest coast is ~90 m out and the half-view is
  ~66 m at dist 120 — framing, not a missing-feature bug.
- Concrete defect found and left unfixed on purpose (owner is the live session):
  `scripts/ui/hud.gd:270,272` draws the point of sail at `kx+36` and the helm text at
  `kx+100`; "BROAD REACH" at 10 px is ~66 px wide, so it prints over "HELM MAN".

### 06:02 — Baseline check (orchestrator, cron)
- A windowed Godot from the 05:30 pass was still running at 352 % CPU for 32 min with no file
  newer than 25 min → zombie, killed (see `.hermes/plans/BUSY.md`, now deleted: the tree is quiet).
- `bash tests/run_all.sh` → `ALL SUITES OK`, 20 suites, 2370 assertions, 0 fails.

### 06:05–08:50 — Wave 5: prisoners, balance gate, leviathans, fit-out, contracts
Contract: `.hermes/plans/plunder-tides-wave5-contract.md` (3 children, 3 owned file sets,
no overlap with `main.gd`). Measured wall clock 14 min, all three returned.

| child | files | RESULT |
|---|---|---|
| A prisoners | `scripts/crew/prisoner.gd` (ransom_value/impress/maroon/slave_price/capacity/excess/take/apply_ransom), `tests/test_prisoner.gd` | `passes=77 fails=0` |
| B balance | `tests/test_balance.gd`, tuned `scripts/data/cannons.gd` (24-pdr 18→21, 32-pdr 24→40) and `scripts/data/ships.gd` (line_a 880→760, line_b 820→740 hull) | `passes=188 fails=0`, 256 pairs, 4.3 s |
| C leviathans | `scripts/render/monster_mesh.gd` (kraken 4392 v / 1464 t / r 8.96 m / surface 0.99 m, siren 2214 v / 738 t / r 3.84 m / 1.44 m), `tests/test_monster_art.gd` | `passes=153 fails=0` |

Balance matrix (hits to sink, best legal round gun, point blank): sloop→skiff 7, skiff→sloop 50,
sloop→sloop 17, brig→sloop 12, galleon→brig 13, frigate→galleon 20, line→frigate 15,
flagship→line 19. All 256 pairs identical on a second run.

Orchestrator integration in `scripts/main.gd` (nothing else touched):
- **Beasts are real entities** (`beasts[]`, `_spawn_beast/_beast_step/_hit_beast`): a director
  intent "monster"/"siren" now spawns the mesh + `MonsterAI`/`SirenAI` instead of a log line.
  One at a time; blips drawn purple; kraken claws 5 dmg / 2.4 s at < radius+18 m, 3 hits drive it
  off (+10 renown); siren pulls the ship (pull × 6 m/s), takes low-charisma crew over the side,
  and vanishes after 20 s without prey. Wake splashes every 0.3 s while moving.
- **Prisoners**: plunder takes the enemy crew up to `cabins × 2` into
  `Game.player["prisoners"]` (ransom pre-rolled); port dialog "Prisoners (n)" → ransom /
  press (loyalty 0.15) / sell at a black market / maroon (heat +2 → wanted, +1 renown) /
  maroon the excess.
- **Contract board**: tavern option → board(4–8 offers) → accept (one active) → turn in on
  bounty (2 ships plundered), escort (one docking), smuggle (5 units of the target good).
- **Fit-out**: shipyard option → +/− per deck category, legal moves only, applies cannon count,
  crew_max, cargo_cap, ration_cap, speed/turn multipliers, prisoner cap; saved in
  `Game.player["alloc"]` and re-applied on ship purchase.
- `hud_state()` gained `prisoners` and `contract`.

Live probes through MCP (1280x800 llvmpipe on `:99`, headless errors clean, only the X11
V-Sync warning):
- `_spawn_beast("monster", ship+30)`: hull 60 → 45 (3 hits × 5), 1 leak, log "Tentacles smash
  the hull — 5 damage" ×3; kraken mesh 7 parts animated.
- Fit-out on a skiff: default `{cannon_bays 1, berths 2, holds 1, cabins 1}` = 5/5 spaces;
  `+ sail_deck` rejected ("No deck space left"); `− cabins` then `+ sail_deck` accepted →
  speed ×1.08, turn ×1.06, prisoner cap 2 → 0.
- Contract: board 6 offers; took bounty "The Wreckers of Black Rock"; set progress 2; turn-in →
  gold 60 → 400, renown 0 → 3, active cleared.
- Prisoners: plunder sloop → 2 prisoners (cap 2, ransoms 57.6 / 76 g); ransom → gold +57.6;
  press → crew 3 → 4 at loyalty 0.15.
- Siren spawns at 16 m and enters the lure (in_range_t 3.7 s, pull > 0).

Screenshots inspected (vision, defects named not scored):
- `shots/k3_kraken.png` — kraken mound + tentacle spikes render at dist 61 (first two frames
  showed nothing: the beast had swum out of the 1280x800 frame, confirmed by
  `cam.unproject_position` → y=1517; framing, not a missing feature).
- `shots/k5_attack2.png` — after scaling the node 1.15×1.5×1.15 and adding wake splashes the
  block reads better; still a low-poly dome with stiff spikes, foam quads read as flat white
  squares at dist 78 (kept as an open art defect, not faked).
- `shots/f1_fitout.png` — 12 buttons, all inside the panel, labels readable, no truncation.
- `shots/p1_prisoners.png` — "Edith ransom 57g / Hendrika ransom 76g / Back", no overlap.
- `shots/q6_town_wide.png` (HUD hidden, ship at (150,119), dist 300) — Ravenmouth: houses,
  rusty roofs, dirt streets, quay, striped lighthouse, warehouse, chimney smoke all read.
  Defects: the breakwater is 68.6 m long (10 points, harbour mouth → (150,160)) and crosses a
  neighbouring islet; roofs clip through walls; the town hides behind the top bar + region strip
  at dist ≤ 135 (town centre projects to y=63 at dist 110 — framing, use dist ≥ 220).

### Test state at 08:50
- `ALL SUITES OK`, 26 suites, **3048 assertions**, 0 fails.
  (balance 188, monster_art 153, prisoner 77, city_art 139, ship_art 247, combat_fx 166,
  fate 307, roster 206, expedition 180, economy 155, ocean 155, wind 137, treasure 134 …)

## Day 1 morning (2026-12-31, 07:57–10:40, orchestrator)

### Sea colour: the fog was greying the ocean
- Measured before: water pixels at four points of the port frame read sRGB (80,78,77),
  (75,68,71), (69,66,70), (66,60,65) — neutral grey, HSV saturation 0.08–0.18.
- Cause: `lighting.gd` golden_hour fog `Color(0.60,0.55,0.50)` at density 0.00055. At the
  game's 250–420 m view distance that mixes 11–20 % warm grey into every water pixel, which
  is the same size as the water's own albedo — the sea lost its hue to the haze.
- Fix: golden_hour `fog_colour` → `Color(0.52,0.56,0.60)`, `fog_density` 0.00055 → 0.00018.
  Same four points after: (23,30,53), (20,28,48), (25,33,40), (29,39,56) — blue dominant.
- `water.gdshader`: deep_color (0.014,0.078,0.140); fresnel sheen 0.72 → 0.52 (it was
  desaturating the grazing view); swell swing 0.72..1.20 → 0.80..1.13 (the 1.67x luminance
  swing is what read as white paint strokes); foam_amount 0.80 → 0.66; foam mix 0.92 → 0.80.
  Bright (>150) pixels in the left water window: 4.2 % → 0.9 %.
- `tests/test_lighting.gd`: 3 assertions pin it — fog transmittance >= 0.90 at 420 m,
  `fog_colour.b >= r`, `b - r >= -0.10`. `RESULT passes=70 fails=0` (was 67/0).

### Port art: defects 1–3 in GRAPHICS_PLAN are already fixed (measured, not assumed)
- Breakwater: Ravenmouth (tier 2) 26.4 m / 11 points, Hawkhaven (tier 4) 37.7 m / 15 points;
  worst station height −2.1 m … −3.1 m (every station stands in water, none bridges an islet).
  The 68.6 m wall in the old note is gone.
- Quay: every point has land 13 m inland — min inland height 7.0 m (Ravenmouth), 8.8 m
  (Hawkhaven), 7.6 m (Galewick), 8.9 m (Gallowsstrand). No floating causeway.

### Chart (M) rebuilt: land, danger, routes, labels
- Land: two passes — shore polygons for every island, then land polygons shrunk 7 % inside
  them. Overlapping islands merge into one coastline; the per-island ring that read as
  "polka dots" is gone. Shape jitter is now a hash of the island id (was `randf()` per
  redraw, so the coast reshuffled every time the chart opened).
- Danger: one exact 768 m rect per region at alpha <= 0.14 + 1 px outline (was a 476 m radius
  disc per cell, 0.13 alpha, so neighbouring discs stacked into a red soup) and at most two
  labels on the most dangerous cells (was one per cell above 0.6).
- Routes: 1.0 px, alpha 0.34, only when both ends are on the chart (was 1.4 px, 0.55, lines
  running off the frame).
- Port labels: nearest first, measured with `Font.get_string_size`, skipped when the label
  rect collides with one already drawn, capped at 8. 7 labels now, 0 overlaps.
- Vision verdict on `run1010_chart4.png`: "merged coastlines … functional, usable for
  plotting a course".

### HUD + port dialog
- `hud.gd`: the WANTED bar prints its value inside the bar (right-aligned at `wx + 186`).
  An empty meter used to read as an empty text box in every vision pass.
- `main.gd _open_port_dialog`: adds the per-port standing line ("Standing here: Neutral (0)")
  and a sentence when the market is closed to you (`RepMod.rep_of` + `RepMod.market_closed`).

### Scene facts measured this run
- Port dialog: 6 options, standing line present in `hud.dialog.text`.
- Chart open path: `_mask_rows` experiment measured 17,600 `world.height()` calls at 252 ms
  on the Pi — too slow to build on open, which is why the chart draws island polygons
  instead of a sampled height mask.
- Test state at 10:35: `ALL SUITES OK` (test_lighting 70/0 after the added assertions).

### Open (unchanged, now the real list)
- Export for iPad/tailnet (bridge must be uninstalled before an export build).
- Player ship readability at map zoom (dist >= 200): the skiff is a brown dot on a navy sea.
- Breakwater/jetty stone slabs interpenetrate at close range (`buildings.gd` rock jitter).
- Kraken foam quads still read as flat white squares at dist <= 80 (was already open).


### 10:50–11:25 — Export smoke test, map marker, water shelf (orchestrator)
- Baseline: leftover windowed Godot from 10:18 killed (352 % CPU). `bash tests/run_all.sh`
  → `ALL SUITES OK` before any edit.
- **Export smoke test (previous item 1) — closed.** The 10:03 build was already bridge-free;
  verified all three copies: `build/index.pck` = `www/index.pck` = the file served by the gate
  (`/pt/<secret>/index.pck`, 200, 1 677 832 B) = the funnel copy
  `https://raspberrypi.tailaf9790.ts.net:10000/pt/<secret>/index.pck` (200, 1 679 784 B after
  the rebuild). `grep -ac godot_dev_bridge www/index.pck` → `0`; `/pt/` without the token → 403.
  Trap found: `https://<host>/pt/...` (port 443) goes to another nginx and answers 401 — the
  funnel mounts `/pt` on **port 10000** only.
- **Player ship at map zoom (item 2) — fixed.** Measured before: hull projects to 12.5 px
  wide x 52.6 px tall at dist 250 (3.8 m half-beam, 56° pitch), ring radius 22.5 px. The
  ring was also cut into arcs by the swell (marker sat at y 0.22, crests top out at 1.6 m).
  Fix in `main.gd`: `Marker` lifted to y 2.2, scaled every frame to a screen-constant
  `32 * dist / (inner_radius * focal)` → 32.0 px ring radius measured at dist 250 and 320,
  plus a flat gold `Bow` wedge at +X (5.3..7.6 m, touching the ring outer edge).
  Crop check at dist 250 (`c6_macro.png`): ring complete, wedge touching and pointing with
  the bow.
- **Water.** `water.gdshader`: (a) crest foam multiplied by a ~280 m `vnoise` patch mask —
  the 62 m swell painted a perfectly even stripe every 62 m across the whole 420 m sheet;
  measured foam coverage in the sea crop 4.37 % → 3.39 % (p99 luminance unchanged at 199).
  (b) reef band widened `1 - smoothstep(0, 0.30, d)` → `0, 0.55` (5.4 m → 9.9 m, i.e. three
  grid cells instead of one) and mixed 0.45 instead of 0.55, so the turquoise shelf fades
  instead of ending on the 3.3 m vertex grid.
- **Breakwater (item 3) — verified, no change needed.** At dist 120 (`c9_port.png`) the mole
  reads as one continuous wall; `test_breakwater_stones.gd` (SAT on the rotated footprints)
  already asserts zero pairwise overlap.
- **Kraken (item 4) — checked.** At dist 78 the frozen frame shows the creature (olive, spiked
  dome, 15.6 x 16.0 m AABB). The foam collar is emitted on emergence only (`_beast_step`), so
  a circling kraken shows no waterline ring — left as the next art item, not a regression.
- Rebuilt the web export after the edits (`tools/build_web.sh`): pck 1 679 784 B,
  sha256 `0798978259312cd614251a2fe4dcf3bacdac55d8d8aaafac2ff0fc34908be4c7`,
  0 bridge strings, served copy identical.
- Final: `bash tests/run_all.sh` → `ALL SUITES OK`; `godot_run action=stop` after the checks.
- **Browser smoke test of the export** (headless Chromium 156 + CDP, swiftshader WebGL2,
  via `~/.hermes/cache/scratch/pt_web_boot.py`): the harness' own browser answers
  "WebGL2 missing", a plain `chromium --headless=new --enable-unsafe-swiftshader` does not.
  Page loaded through the funnel, canvas 1280x800, `__pt` = `{"booted":true,"day":1,
  "gold":60,"hull":60,"crew":3,"enemies":1,"region":"Mond Kanal","dist":120, "rects":{10
  hit rects}}`, screenshot `shots/c14_web_boot.png` is a rendered frame. `fps: 1` there is
  the software rasteriser, not the target platform. Note: the web boot starts on the
  "Fishing Skiff" (hold 0/8) while the desktop window had loaded a save with a "Coastal
  Skiff" (0/6) — save vs fresh boot, not a build difference.

## 2026-12-31 12:00–15:30 — wave 6.7 shipped, wave 7 opened

- Wave 6.7 wiring (parent, `main.gd`): `COURSE_PATH`/`var course`, helm methods
  `_course_nudge/_course_autopilot/_course_set`, `_route_state()` + `_course_target_dist()`,
  `_combat_open()` + `_open_duel()` + `_finish_duel()`, `PirateCaptain` adapter around
  `ai/pirates.gd`, `_make_ai("pirate")`, Jolly Roger on the player hull.
  - Bug found by measurement: `_drive_player` called `course.set_course_deg()` every frame,
    which **clears the target** — `has_target()` false, `route_points()` 0, the route preview
    never drew even though `target()` reported the right point. Fix: the joystick calls
    `nudge_course()`, and `Game.player["course"]` is read *back* from `course_deg()`.
    After the fix: `route=2` points, screen polyline `(637,396)→(214,-140)`, ETA 38 s @ 6,0 kn.
  - Bug found by screenshot: Jolly Roger placed at a guessed `y 3.4, z -0.42·length` floated
    off the stern. Fix: anchor to the hull AABB — `y = pos.y + size.y·0.74`,
    `z = pos.z + size.z·0.10`. Verified in `shots/w6_flag.png`.
  - Balance finding (do not soften): a 60-hull skiff vs a 150-hull sloop is dead in ~10 s
    (`sloop hull 150`, 4×12-pdr, ~0.32 hit chance @184 m). `_open_duel` now warns
    "He outguns you 60 to 150 — CEASE breaks it off". Shots against a 280-hull cutter ended
    the run in under 15 frames, which is the same maths.
  - `tests/run_all.sh` → 3× `ALL SUITES OK`, 35 suites, 0 fails.
  - Commits: `9ef1ef6` (wave 6 feature bundle), `daccc61` (flag anchor), pushed to `origin/main`.
- Wave 7 contract written (`.hermes/plans/plunder-tides-wave7-contract.md`) and dispatched
  14:25 as `deleg_96ae01c8`: A `combat_screen.gd` visual rebuild (volley stagger 0.42 s,
  muzzle smoke, splash columns, splinters, grapple lines, GRAPPLE/TAKE buttons),
  B `duel.gd` rules (staggered shots, `can_grapple/grapple/grappled`, `boarding_round`,
  `enemy_strikes`, `take_prize`, `scuttle`), C ocean rebuild (`ocean.gd` +
  `water.gdshader` + new `ocean_band.gd`).
- **`Plunder Tides Nachtlauf` cron (job `83219a8af67f`, every 30 min) PAUSED** — it edits
  the same tree; a sibling run had already touched `scripts/main.gd` mid-wave. Resume it
  once wave 7 is integrated.

## 2026-12-31 16:40–17:40 — wave 7b: depth composition, wave 8 opened

- User rejected the battle screen twice: "Nein der kampfbildschirm ist kacke. Die sollen
  versetzt nebeneinander sein und besser aussehen." Diagnosis: both ships shared ONE horizon
  line, mirrored, same size — a flat lineup.
- Wave 7b (child `deleg_ab7384c4`, 26 min): diagonal depth composition, contract
  `.hermes/plans/plunder-tides-wave7b-contract.md`. Measured `state()["layout"]` at
  1280x800: me `(332.8, 632.0)` scale 1.20 hull 198 px; them `(985.6, 464.0)` scale 0.86
  hull 170 px; waterlines 168 px apart; `diag_deg 16.96`; `haze_mix_them 0.21`,
  `haze_mix_me 0.0`; `draw_order [them, me]`. Sea: 26 perspective swell rows on
  `pow(u,2.1)`, dense at the horizon, wide at the bottom edge. Rim light 2.5 px, hull
  reflection 35 % alpha in 3 copies, 3-layer splashes, smoke drift (-13,-34), colours
  clamped to 6..94 %. `test_combat_screen` 182 assertions (was 115); tree ALL SUITES OK.
  Commit `fb4a0ba`.
- **Board gate (parent, `main.gd`)**: `_try_board` refuses when our crew is under 75 % of
  theirs and logs "Not enough hands: 3 against 4 — hull her first". Reason: measured
  boarding 3 vs 4 ends with winner "them" and our crew at 0 — throwing a crew away was the
  only option the game offered.
- Wave 8 dispatched 17:35 (`deleg_a28cd5a0`, contract `.hermes/plans/plunder-tides-wave8-
  contract.md`): A = parabola trajectories + log plate (`combat_screen.gd`), B = foam that
  reads (`ocean.gd`/`water.gdshader`/`ocean_band.gd`). Both defects come from frames I
  looked at, not from the children's self-report.

## 2027-01-01 — tutorial playtest fixes (steps 6-8, replay, in irons, pass frame)

Playtest 1 (`notes/playtest_1.md`) found three HIGH defects in the hand-played tutorial; all
five defects plus the two cheap ones are fixed and re-played with the driver
(`tools/playtest_tutorial.gd`, `--headless --fixed-fps 60` for the numbers, real display for the
frames).

- **Step 8 now wants a FINISHED deck fight.** `tutorial.gd` accepts `prize_taken`, `struck` or
  the new `boarding_won`; `boarding` (grappling in progress) is progress only (meter 0.6) and a
  repulsed board never passes. `main.gd` latches `_tut_boarding_won` from the boarding result in
  `_boarding_step` (winner "attacker" only) and publishes it in the live ctx.
  Replayed: the grapple opened on step 6 resolved on its own after 1716 frames (28.6 s) and the
  step closed on `boarding=false boarding_won=true prize_taken=true struck=false` — no tap
  between step 7 and the pass.
- **Step 6 is a run-down, not a four-minute race.** The lesson hull (spawned at 320..350 m) now
  carries `speed 0.20 m/s` (she is limping) and a two-hand crew; `_enemy_move` reads that field as
  her top speed. Replayed: **350.9 m → 68.0 m in 52.4 s of game time = 5.40 m/s closing**
  (player 4.8..5.1 m/s under full canvas, lesson hull 0.09..0.20 m/s, heading error 1°).
  Was 343.6 m → 67 m in 252.8 s wall / ~1.09 m/s.
  Measurement note: at 2 fps llvmpipe Godot runs at most 8 physics steps per frame, so wall
  seconds overstate the chase ~3-4x; both clocks are printed and the game clock is the one quoted.
- **Step 6's card says what the check wants.** Text now reads "She is limping, so you are the
  faster hull: tap AUTO-HELM off, hold full canvas and run her down. Inside 70 metres press BOARD,
  or beat her guns until she strikes." Target "AUTO-HELM off · close to 70 m". The check still
  requires an enemy under 400 m, and it now wants a joined fight (grapple / won boarding / prize /
  strike) instead of a duel merely being open.
- **AUTO-HELM can no longer fight the chase silently.** The card and the target name the hand-off,
  and `main._update_tip()` publishes `hud_state()["tip"]` — "AUTO-HELM IS HOLDING HER OFF — tap
  AUTO-HELM off to steer at the enemy" — for as long as the engage step runs with `course_on`.
  Drawn by the HUD at 14 px, and stepped under the card when the card owns the corner.
- **REPLAY TUTORIAL re-arms the lesson.** `clear_onboarded()` clears `_tut_foe_spawned`, the
  prize/boarding latches and the card flash, then respawns a fresh lesson hull (any previous
  lesson hull is sent down first, so there is never a second one).
- **In irons is no longer silent.** `main._drive_player` writes "In irons — the wind is dead
  ahead. Fall off to fill the sails." at most every `IRONS_LOG_GAP` 7 s, and `_update_tip()`
  raises "IN IRONS — the wind is dead ahead: fall off to fill the sails" (14 px chip).
- **The pass frame acknowledges the step.** `_tutorial_step` latches the step just earned and
  `_tut_sync_card` holds that card (header "STEP n COMPLETE", full meter) for `TUT_ACK_S` 0.8 s
  before the next step opens.
- Tests: `tests/test_tutorial.gd` 229 → 286 assertion sites, **346 passed, 0 failed** (new
  `_test_card_text_matches_check` and a booted-scene `_test_main_wiring` that drives 1..5 live,
  checks the lesson hull, both boarding outcomes, the 0.8 s flash, both tips and the replay).
  `tests/test_main_glue.gd` 131 passed. Tree `ALL SUITES OK`.

## Render pass: the ocean sheet, measured (bench_render.gd, before vs after)

Machine: Pi 5, 4 cores, software GL (llvmpipe), 1280x800, 300 frames after 120 warm frames,
`tools/bench_render.gd`. The box carried six other writers throughout, so absolute ms are only
comparable within one run — the bench therefore measures its own control (the ocean hidden for 60
frames) in the same process. Both files are in the tree: `tools/bench_before.txt` (HEAD) and
`tools/bench_after.txt`.

- **Frame: avg 593.6 -> 452.9 ms (-23.7 %), median 599.1 -> 447.4, p95 729.3 -> 521.1,
  p99 804.7 -> 600.2, worst 871.6 -> 652.5 ms.** `TIME_PROCESS` 568.5 -> 439.3 ms;
  `TIME_PHYSICS_PROCESS` 4.6 -> 4.4 ms, i.e. physics was never the problem.
- **`primitives_in_frame` 65345 -> 48065 (-26 %), draw calls 176 -> 176** (nothing was batched;
  the win is geometry, not state changes).
- **The ocean sheet was 58 % of the frame** (342 ms, measured by hiding it for 60 frames in the
  same process). Split, the sheet is roughly half geometry and half fragment: `cheap_vert`
  (16641 verts, passthrough vertex stage) and `cheap_frag` (same mesh, trivial fragment) bracket
  it at ~120 ms and ~185 ms. So both ends had to be attacked.
- **Water sheet: graded grid.** `water_body.gd` keeps the shipped 3.28 m spacing at the centre
  (where the ship, the wake and every foam measurement live) and grows the cells to 6.56 m at the
  rim, where the vertex shader already fades the 4.2 m octave out by 210 m. 128 x 128 = 16641
  verts / 32768 tris -> 88 x 88 = 7921 / 15488 (**-52 %**), with `center_step` fixed at
  `size / 128` for every `cell` value. Each grid line is snapped to the 3.28 m lattice so every
  vertex of every rebuild sits on the same global lattice.
- **Ocean fragment: per-frame constants hoisted to varyings.** `wind_vec()`, its perpendicular,
  `chop_scale() * wave_amp`, the foam `cover`, the 3.4 s shore pulse, the swell scale, the sun in
  view space and the two 90 m / 280 m foam patches were each re-derived per pixel (2 pow, a cos,
  two length/divide pairs, 2 vnoise). They depend only on uniforms, so they now arrive from the
  vertex stage; 16 varyings, within the GL compatibility limit.
- **Verified pixel-exact:** the before and after shaders rendered at the same camera, same wind
  and same wave clock differ by **mean 0.000017/255, max 1/255, 0 pixels differing by > 2/255**
  (`shots/perf_ab_before.png` vs `shots/perf_ab_after.png`). Foam census identical: 1.89 % of the
  frame both.
- **Water rebuild: 241 ms -> 14.5 ms hot, 100 -> 50 ms cold** (`world.height()` is 12 us and the
  old rebuild re-sampled all 16641 of them every 92 m of travel — a visible stutter). The sheet
  now caches `world.height` per absolute lattice cell: a 92.4 m move re-samples **3115 of 7921**
  cells instead of 7921, and a rebuild at the same spot samples none. Cache is dropped in
  `setup()` (a new world means new heights) and capped at 150k cells.
- **Terrain chunk build: 45.0 -> 26.5 ms mean, 101.8 -> 65.3 ms worst** on the same 21-chunk set
  (`tools/probe_terrain_ms.gd`). Two causes: `_emit_tri` built a 3-element `Array` per emitted
  triangle (~1000 per chunk) that only the shore-band branch reads, and `_count_band` did a String
  compare plus a Dictionary store per vertex. **The emitted geometry is byte-identical**: 21
  chunks, 0 differing vertices (worst delta 0.000000000 m), identical stats and band counts.
- **No win found in:** `ship_mesh.build` (2.23 ms cold, already cached per class), `wake.rebuild`
  (0.01 ms), the town build (55.9 -> 56.5 ms first port, 160 -> 163 ms mean, 380 -> 389 ms worst
  — unchanged, and it is the next target), draw calls.
- **Foam census, wind 13 / 16 on the real scene:** 1081 / 2181 cap pixels with the graded sheet
  vs 1102 / 2240 with the uniform 128-cell grid — identical within 2 %, so the tessellation does
  not move the foam. Note the absolute number is 0.11 % of the frame at wind 13 and 0.33 % of the
  sea crop at wind 16 with a near-neutral > 0.62 threshold, which does not reproduce the 2.44 %
  recorded at wind 16 in this file; the crop and the threshold need pinning down before foam is
  tuned against that number.
- Owned suites after the change: 16 suites, **3389 assertions, 0 failed** (`test_ocean` 505,
  `test_terrain_art` 66, `test_city_art` 310, `test_ship_art` 250, `test_ship_models` 582,
  `test_harpoon_fx` 216, `test_whale` 191, `test_leviathan` 80, `test_combat_fx` 166,
  `test_lighting` 71, `test_foam_ring` 54, `test_wake_trail` 70, `test_wake_model` 149,
  `test_whale_spawner` 218, `test_whaling` 308, `test_monster_art` 153).
