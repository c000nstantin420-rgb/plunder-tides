# Plunder Tides — STATUS (read first in every session)

Project: /home/constantin/Documents/plunder-tides  (Godot 4.7.2, GL Compatibility)
Plan: .hermes/plans/plunder-tides-plan.md   Contract: .hermes/plans/plunder-tides-contract.md
Wave 4: .hermes/plans/plunder-tides-wave4-contract.md   Wave 5: .hermes/plans/plunder-tides-wave5-contract.md

## Rules for every session
- Run `bash tests/run_all.sh`; never leave a suite red.
- Leaf modules (world/, crew/, combat/, events/, ai/, ship/, quest/) are pure: no autoloads,
  no class_name, preload only, no print(). Tests preload them directly.
- Do not edit project.godot / main.tscn / scripts/db.gd / scripts/bus.gd / scripts/game.gd /
  scripts/save_lib.gd / tests/run_all.sh / tests/test_selftest.gd from leaf work.
- Visual checks go through the Godot MCP (`godot_view action=screenshot`), look at the PNG,
  judge by measured geometry, not by a score.
- No git yet; the orchestrator commits at the end of a wave.
- Stop a leftover windowed Godot before a wave (352 % CPU for 30 min was measured this run).

## Waves
- Wave 0 (done): skeleton, autoloads DB/Bus/Game/Save, save roundtrip, selftest green.
- Wave 1 (done): world gen (27), data (83), crew gen (23), combat sim (111).
- Wave 1 render + integration (done): render/*, ui/hud.gd, ui/chart.gd, main.gd loop.
- Wave 2 (done): ship layout, AI, economy, quests, crew roster + muster screen, portraits.
- Wave 2.5 (done): souls-like death loop — lifeboat, hidden reserve, wreck recovery, ransom.
- Wave 2.6 (done): traits, crew screen, mutiny, treasure charts + digging, shore parties.
- Wave 3.5 (done): terrain art, wind/current/course hold, ocean/lighting, ships per class,
  combat FX pool, port towns (city_gen/buildings), wake, props.
- Wave 4 (done): ship silhouettes per class (+247), combat FX (+166), port art (+139),
  lighting/golden hour (+67).
- Wave 5 (done, 06:05–08:50): prisoners, balance gate, leviathan meshes + integration of
  beasts, prisoner screen, contract board, fit-out UI.
- Wave 6 (done, 07:57–10:40): sea colour fixed at the source (fog was greying every water
  pixel), water shader foam/swell tamed, chart rebuilt (merged coastlines, exact danger
  cells, collision-free port labels), WANTED value on the bar, per-port standing line in the
  port dialog, port-art defects 1-3 verified fixed by measurement.
- Wave 6.5 (done, 10:50–11:25): export smoke test verified (build + www + tailnet funnel all
  sha 0798978…, 0 bridge strings, 403 without the token), player-ship map marker reworked
  (screen-constant 32 px ring + gold bow wedge, lifted to y 2.2 above the 1.6 m crests),
  crest foam patched so the 62 m swell no longer paints even stripes (foam coverage
  4.37 % → 3.39 % of the sea crop), turquoise shelf widened 5.4 m → 9.9 m so it no longer
  ends on the 3.3 m vertex grid.
- Wave 6.7 (done, 12:00–15:20): side-view duel + helm/route + rival pirates + Jolly Roger
  shipped and wired into main.gd; all 35 suites green; screenshot verdicts: route line reads
  on sea view and minimap, flag sits on the hull (was floating), combat screen works but reads
  as a sketch — user verdict "Seitenansicht noch echt kacke".
- Wave 7 (IN FLIGHT, dispatched 14:25, contract `.hermes/plans/plunder-tides-wave7-contract.md`):
  3 children — A combat_screen art pass (volleys, smoke, splashes, boarding, GRAPPLE/TAKE),
  B duel.gd rules (staggered broadside, grapple lock, boarding rounds, strike, prize, scuttle),
  C ocean rebuild (4-octave Gerstner, slope foam, Fresnel/glint, ocean_band.gd). The 30-min
  "Nachtlauf" cron is PAUSED while the wave runs (it edits the same tree). main.gd side already
  prepared: `_finish_duel` handles a "prize" ending via `duel.last_prize()` + `_apply_prize()`.

## Live scene facts
- Camera pitch 56°, dist 120 (zoom 34–320), fov 38, north-up; water is a camera-following
  128x128 grid; terrain chunks 256 m / 20 samples; HUD is canvas-drawn; chart overlay on M.
- `main.hud_state()` is the contract between the loop and the HUD. New keys this wave:
  `prisoners`, `contract`.
- Player: ShipSim in main.sim; visual node "PlayerShip" with "Sails" and "Crew" children.
- Enemies: main.enemies entries {node, sim, kind, def_id, name, dead}.
- Beasts: `main.beasts` = [{node, parts, kind ("kraken"|"siren"), pos, heading, speed, ai,
  state, radius, hits, t, retreat_t, attack_cd, wake_t}]. Spawned from director intents
  ("monster"/"siren"); one at a time. Kraken: 3 hits to drive off (+10 renown), 5 dmg every
  2.4 s at < radius+18 m. Siren: pull drags the ship, low-charisma crew desert, a hit breaks it.
- Fit-out: `Game.player["alloc"]` (layout allocation), `Game.player["speed_mult"/"turn_mult"]`.
- Contracts: `Game.player["contract_active"]`, `contract_progress` (bounty: 2 ships plundered),
  `contract_visits` (escort: dock once), smuggle: 5 units of the target good in the hold.
- Prisoners: `Game.player["prisoners"]` (crew dicts with prisoner=true, ransom=value),
  capacity = cabins × 2 from the fit-out.
- Player marker: `PlayerShip/Marker` (TorusMesh `Outline` + `Ring` + flat `Bow` wedge), y 2.2
  (a 1.6 m crest used to cut the ring into arcs), visible from dist > 120, scaled each frame
  to a 32 px ring radius (scale 1.0–2.4 by `32 * dist / (inner_radius * focal)`).
- Web build URL (port 10000 matters, `:443/pt/...` lands on another nginx and answers 401):
  `https://raspberrypi.tailaf9790.ts.net:10000/pt/<secret>/`, secret in
  `~/.config/plunder-tides/gate.env`. Verify with `sha256sum www/index.pck` and a `curl`
  through that URL — local build, `www/` and the funnel must all be the same hash.

## Open design additions (contract rounds 3-12) — built unless marked open
- DONE: fit-out/layout (allocation UI in the shipyard), prisoners (ransom/press/sell/maroon),
  contract board (4–8 offers, one active, turn-in), reputation via contracts/renown, region
  events module + decisions rolled into `_tick_days` (checked this run: `_try_region_event`
  → `EventResolve.resolve` → dialog), sirens/monsters as real entities, trade goods, treasure
  charts, shore parties, mutiny, death loop, wind/current, HUD wind rose, dismasting +
  gore/blood decals (main.gd `_spawn_gore`, `DISMAST_SAIL`), per-port reputation with market
  pricing (`RepMod.rep_of` / `price_mult` / `market_closed`), prisoners + active contract +
  standing in `hud_state()` and on the HUD, WANTED value on the bar.
- OPEN: the sea still reads regular at some angles — the crest lines are phase-perfect, a
  vertex-level phase wobble needs ocean.gd parity; the kraken's foam collar only plays on
  emergence, the churn while it circles is bare; sun elevation 13° throws an 86 m mast shadow
  that reads as a stray hairline at map zoom.

## Next actions (in order)
1. WAVE 6 (in flight, three children, contract `.hermes/plans/plunder-tides-wave6-contract.md`):
   side-view combat screen + duel rules, helm/course/route, rival pirates + Jolly Roger.
   Parent wires `main.gd` when they land: ENGAGE button, course instance + `hud_state()["route"]`,
   autopilot steering, pirate spawns, flag on the player ship.
2. Touch-first leftovers after the wave: every panel needs a visible exit (done for dialogs,
   chart, crew), and every tap target >= 56 px.
3. Decide the 13° sun: measure the mast shadow at 20° elevation and pick one.
4. Water: vertex phase wobble (+-8 m at a 250 m scale) to kill the remaining crest rhythm;
   keep ocean.gd and water.gdshader in parity (test_ocean mirrors every number).
5. Kraken: keep a churn ring at the waterline while it circles (CombatFX.foam_ring exists).
6. Re-run `bash tests/run_all.sh` after each change and keep `ALL SUITES OK`.

## User asks waiting for wave 6 (verbatim intent)
- Ship combat plays on a 2D side-view screen: both ships in profile, side by side, exchanging
  fire; the fight happens there, not on the sea map.
- Wind direction and steering must be readable at a glance, and a course must be settable so
  the ship sails itself while the player adjusts the course.
- The planned route must be shown on the sea view and on the minimap.
- More menus, better menus, everything operable with touch on an iPad.
- Our ship always flies a small pirate flag; other ships only run when we are close; there
  are rival pirates the player can come into conflict with.
- All mechanics tested and reworked.
