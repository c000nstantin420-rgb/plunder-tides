# Playtest 2 — Plunder Tides played start to finish, by hand, with real input

Date: 2027-01-02. Display `:99` (Xvfb 1280x800), `Godot_v4.7.2-stable_linux.arm64`, windowed,
llvmpipe, **2-3 fps** — so the game clock (`main.world_time`, what the game itself measures) runs
at ~0.3x wall clock. Every "s game" below is the game's own clock; "wall" is my stopwatch.
Nothing under `scripts/` was edited.

Drivers (new, all under `tools/`): `playtest_2.gd` (boot / voyage = chart+sailing+arrival+port /
settings / perf), `playtest_2_sea.gd` (combat / whale / ride), `playtest_2_tut.gd` (onboarding +
the ten steps). Logs `shots/pt2_<phase>_log.json`, frames `shots/pt2_*.png`,
`shots/pt2_tut_attempt1.log` is the first tutorial attempt.

Input discipline: every control was pressed with `Input.parse_input_event(InputEventMouseButton)`
at the rect the panel publishes (`hud.touch_rects()`, `port_menu.row_buttons`,
`combat.state()["buttons"]`, `settings_screen.get_node("Close")`, `onboarding.layout()["next"]`);
the stick with `InputEventScreenTouch`/`InputEventScreenDrag`; a chart port with a real click at
that port's own screen position from `chart.layout()["ports"]`; `M`, `H`, `ESC` with
`InputEventKey`. No private setter was used to drive gameplay. Two diagnostics called a module
directly and are labelled in the logs: `duel.fire("me","round")` (what a volley answers) and
`ShipRide.place(...)` re-evaluated with the frame's own inputs to read the clearances.

---

## 1. Boot, menu, load, first frame

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| boot | cold boot, first frame | window `1280x800`, tree `[DB, Bus, Game, Save, GodotDevBridge, Main]`, **no menu / title / load node anywhere** (`menu-ish nodes=[]`), tutorial card open at idx 0, `t=7.98` | `pt2_00_first_frame.png` | **FAIL** | **BLOCKER: no main menu and no load. The game boots straight into a fresh sea.** |
| load | left a save holding 999 g on disk, booted again | `SAVE before boot: exists=true gold=999.0` → `FIRST FRAME ... gold=60.0`. `Game.load_game()` has **no caller** in the tree; `save_game()` is called only from `_fresh_game()` (RESET GAME) | `pt2_00_first_frame.png` | **FAIL** | **BLOCKER: progress is never written during play and never read at boot** |
| region | 14 regions sampled around the start | `["Mist Passage","Salt Reach","Star Sound","Blue Reach",…]` — 0 umlauts/German | – | PASS | – |
| step 1 | sat on the first tutorial step 12 s, read the log + sea prompt | `tut_idx=0`, `log_lines=0`, **0** "no fight with that hull", but `engage_prompt='ENEMY IN RANGE · ENGAGE'` on **35 of 35 frames**; `contacts=fisher/merchant d=345 provoked=false hostile=false, brig_a/merchant d=399 provoked=false hostile=true` | `pt2_00_first_frame.png` | **FAIL** | **BLOCKER: `_contact_is_hostile()` tests afloat-ness, not hostility — a neutral unprovoked merchant 399 m off is announced as an enemy in range on step 1** |
| step 1 | the action button, same frame | `label=ENGAGE action=engage hint='In range — opens the side fight'` | – | FAIL | WRONG: the button offers a fight against a neutral merchant |
| onboarding | 6 cards stepped with real NEXT presses | 5/6 drew a target, each resolving to the control its text names: `joy` (26,562,204,204); helm strip `[auto,set_course,course_left1,…]`; `chart`; `board`; `crew`; card 6 **no target, no arrow** | `pt2_00onb_{1..6}_*.png` | PASS (5/6) | card 6 (`SIDE-VIEW COMBAT`) names FIRE/CHAIN/GRAPE/BREAK OFF, which exist only on the duel screen — it correctly draws no arrow, so the card points at nothing |

A fresh boot puts **both** teaching layers up at once: the six-card onboarding (the only one with
an arrow) on top of the ten-step mission card, covering the right half of the mission's body text
(vision, crop `[0,40,640,420]`: *"Your ship begins with her sails furled. Push the throttle
[cut]"*). The onboarding also stays over the crew modal, the market and the chart until the
player taps NEXT six times.

## 2. The ten-step tutorial

| step | card | what was done | ctx at the pass | s game | frame | verdict | defect |
|---|---|---|---|---|---|---|---|
| 1 | Set the sail | held the stick forward | `thr=1.00 kn=2.65` (need 0.6/2.0) | 0.0 | `pt2_01_throttle_card.png` | PASS, trivially | the check is met on the first stick frame, and the autopilot's own 0.8 throttle satisfies it with no stick at all (10 g was credited while the chart was being zoomed in the voyage run) |
| 2 | Lash the helm | tapped AUTO-HELM, then +1 | `crs_on=true err=0.4°` | 0.0 | `pt2_02_helm_card.png` | PASS | AUTO snaps to the current heading, so the card's own trim is decoration |
| 3 | Read the wind | **touched nothing**, let the card sit | `pos=broad_reach kn=9.26` | 1.2 | `pt2_03_wind_card.png` | **PASS with zero input** | WRONG: the boot point of sail is already `broad_reach` at 9 kn; the lesson teaches nothing |
| 4 | Chart a course to port | M, pressed Ravenmouth (116 m) on the sheet, closed it, let the helm bring her in | `course_port=port_0_0 arrived=port_0_0 at_port=true` | 62 | `pt2_04a_chart_open.png` | PASS | the one step that behaves; the arrival really has to happen |
| 5 | Count your stores | opened CREW (frame), closed, DOCK → Market → bought 1 Salt | `cargo 0→1 r=16.0 w=14.0 hands=3` | 1.0 | `pt2_05a_crew_open.png` | PASS | the "store" that moves is the **cargo**; nothing in the game sells rations or water |
| 6 | Close and engage | ran at the lesson merchant; **the nearest hull was an ambient `brig_a` (284 m)**; pressed ENGAGE at 284 m → `engaged=true`, **idx stayed 5**; then ran the lesson merchant down and pressed the action at **23.4 m** (`label GRAPPLE`) → `combat=true grappled=true idx=6` | `idx 5→6`, dist 23.4 m | 71 | `pt2_06_engage_card.png` | PASS (2nd route) | **WRONG: the card's own instruction cannot close the step** (the check wants `boarding/boarding_won/prize/struck`, and a duel merely open is not enough). The press also opened a fight with the wrong hull — a brig the skiff loses (`hands 3→2`, the bought Salt gone in attempt 1). |
| 7 | Fire a broadside | two real FIRE presses in the locked duel | `shots 0→0`, log 3→3 then 4→5 **with the enemy's line only**, `reload` stayed `0.0` after both presses | 20 | `pt2_07_broadside_card.png` | **FAIL** | **BLOCKER: while the hulls are locked the player's guns do not bear** — `equip_cannons()` puts gun 0 on `side="port"` and `duel._bears()` requires `starboard` once `_grappled`, so FIRE is dead exactly in the state the step needs. On top of that `_guns_for()` equips only `cannon_<n>_round`, so CHAIN and GRAPE are dead everywhere, and the check counts only `Broadside lands` lines (hits, not volleys) |
| 8 | Know when to break off | reached the card, but the duel had already closed on its own | `combat=false reload=0.0 separation=61.5 m`, `idx` stuck at 6 | 14 | `pt2_08_escape_card.png` | **FAIL** | the step is only reachable if the fight outlives step 7, which on this route it does not |
| 9 | Grapple her deck | never reached (idx 6) | – | – | `pt2_09_grapple_card.png` | **BLOCKED** | the grapple *mechanic* works (23.4 m, `grappled=true` in step 6) but the step cannot be reached |
| 10 | Win and take her | never reached | – | – | `pt2_10_prize_card.png` | **BLOCKED** | – |

The run is in `shots/pt2_tut.log` (killed at step 9's 300 s chase loop once steps 7-8 had failed);
`shots/pt2_tut_attempt1.log` holds attempt 1, where the ENGAGE press opened a duel with the brig
and the crew was lost.

## 3. Sailing

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| sailing | plotted a course by pressing a port on the chart, then touched nothing for 22 s | `0s 7.4 kn err0.6` → `3s 7.5 kn err0.3` → `6s 7.5 kn err0.2` → `21s 7.5 kn err0.2 running`, `sail_open 0.80` | `pt2_03a_under_way.png` | PASS | she gets under way by herself and holds 0.2° |
| sailing | nudged the course with −1 (target dropped), then held the stick hard over 8 frames | `course_deg 18711.85 → 18711.85` (Δ0.00), heading `−33.0 → 96.7` (176°), settled back to `−30.8` | `pt2_03b_push_overridden.png` | PASS | a stick push is a pure override |
| sailing | let the helm bring her into the harbour | `858 m → 132.9 s` autopilot, no intervention, `err 0.2°`, `at_port=true`; a second run 88 m → 9.9 s | `pt2_03c_arrive.png` | PASS | – |
| sailing | the helm's own course value | `course.course_deg()` = **18711.85** after a few minutes of nudges | – | FAIL | WRONG (low): the readout accumulates past 360 and is not a compass angle |

## 4. Chart

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| chart | M, then four real presses on + | `1.000 → 2.441` (`label ×2.44`); 13 ports on the sheet at ×1.00 → **1** at ×2.44 | `pt2_04b_chart_zoom.png` | PASS | no exact ×2.5 (the ladder is 1.25ⁿ) |
| chart | one-finger drag 120 px | centre `1853 m → 1970 m` (159 m of map) | `pt2_04b_chart_zoom.png` | PASS | – |
| chart | real click on a port's screen position (`hit_test → {kind: port}`) | `course_on=true has_target=true route_pts=4`, `course E 80°` | `pt2_04c_chart_course.png` | PASS | – |
| chart | pressed the 64 px X | `closed=true` | `pt2_04d_chart_closed.png` | PASS | – |
| chart | vision on the ×2.44 frame | parchment, graticule, rhumb lines, rose, `DANGER 56/70 %`, one label `Greberest` | – | UGLY | no visible paper grain at this zoom; labels are modern rounded chips |

## 5. Port

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| port | arrived inside the harbour radius | `prompt='DOCK · Ravenmouth'`, `at_port=true` | `pt2_05a_dock_prompt.png` | PASS | the DOCK button is real but **missing from `touch_rects()`** |
| port | pressed DOCK | sheet open, rows `["Market","Shipyard","Tavern","Charts & shore","Set sail"]`, 712x56 each | `pt2_05b_dock_sheet.png` | PASS | – |
| port | Market → first good | `gold 85.0 → 80.64`, `cargo 0 → 1`, `Bought 1 Salt for 4 gold` | `pt2_05c_market_buy.png` | PASS | the row reads `Salt 4g` — no buy/sell marking, no per-unit line |
| port | Market → Sell all cargo | after a purchase the sheet's rows are `5 goods + Back` — **no sell row until the Market is closed and reopened** | `pt2_05c2_market_sell.png` | **FAIL** | WRONG: the sheet is not rebuilt after a purchase |
| port | Shipyard → Repair (hull knocked to 20 first) | `hull 20.0 → 60.0`, `gold 80.6 → 52.6` (28 g) | `pt2_05d_repair.png` | PASS | the yard's first row is `Coastal Skiff 0g` — the player's own hull, for nothing |
| port | Tavern → first hand | `gold 52.6 → 29.9`, `crew 3 → 4`, `Heinrich Korhonen signs on` | `pt2_05e_crew_row.png` | PASS | – |
| port | closed the sheet on its X | `close_rect [P:(932,158) 64x64]`, `open=false`, `dialog_empty=true` | `pt2_05g_sheet_closed.png` | PASS | – |
| port | crew modal | `rows 10, row_h 64, close 64 px` at (1192,24) | `pt2_05f_crew_modal.png` | PASS | the onboarding card floats over this modal |
| port | closed the crew modal on its X | `open=false` | `pt2_05f2_crew_closed.png` | PASS | – |

## 6. Combat

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| combat | sat in a fresh game 100 s and counted the rival sails | **pirates=0**, kinds `[merchant]` | – | **FAIL** | **BLOCKER: `pirates.fleet_for(0,heat,{})` → `[]` (`beachcomber.ships` is `[]`, `sloop_wolf` needs 200 renown). The AI-initiated half of one-combat is unreachable in a fresh game** |
| combat | staged one pirate the way the spawner does (`_spawn_ship("pirate","sloop_a",330 m)`), then let the AI decide | telegraph at **219 m**, `He outguns you 4 guns to 1 — RUN`, duel open after **2.93 s game** (9.3 s wall) | `pt2_06a_telegraph.png`, `pt2_06b_duel_open.png` | PASS | the machinery is right once a pirate exists |
| combat | the outgunned sentence | `'He outguns you 4 guns to 1 — RUN'` | `pt2_06a_telegraph.png` | PASS | – |
| combat | FIRE / CHAIN / GRAPE whenever the guns were loaded (6 presses) | `them hull 150→150`, `sail 1.00→1.00`, `me 60→48`; the log only ever grew with **`Enemy broadside: 1 hit, 12 damage.`**; FIRE started a reload (`0.0→1.5`), CHAIN and GRAPE never did | `pt2_06c_fire.png` | **FAIL** | **BLOCKER: CHAIN and GRAPE do nothing on every player hull** — `_guns_for()` equips only `cannon_<n>_round`, `_eligible_guns(side,"chain"/"grape")` is empty and `_shoot()` returns with no log and no hint |
| combat | asked the module directly (diagnostic) | `duel.fire("me","round") → ok=true, 1 hit, 3.20 damage` | – | INFO | the guns do bear and the volley maths is fine |
| combat | pressed BREAK OFF | `reload_t=11.3 s`, separation `231.9 m` (from 202.9), combat closed, `Broke off — the guns need 12 s…`, hint `Guns reloading — 12 s` | `pt2_06d_break_off.png` | PASS | – |
| combat | the clock counting down | `11.3 → 6.0`, hint `Guns reloading — 6 s` | – | PASS | – |
| combat | vision on the duel frame | two ships in profile, waterlines apart, log plate, 5-button band, `RANGE: 203 m` | `pt2_06b_duel_open.png` | UGLY | reads as flat clip-art: no rigging, flat polygon sails, a flat duplicate of the far hull under the waterline, no cast shadow |

## 7. Whaling

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| whale | sailed clear of the ports, waited for a pod | a pod existed at once once the boat was >180 m from every port (`pods=1`, `whale_1`, 12.0 m, chapter `cruise`). A pod **cannot spawn inside 180 m of a port** — and a new captain starts 131 m from one | – | PASS | reachability note: no whale can exist anywhere near the start |
| whale | closed to 40 m, sat under 4 kn and waited **761 s** (≈230 s of game time) for her to surface, then pressed H | `hint=''`, `ironed=false`, `chapter` never left `cruise` in the pod dump; the pod's own cycle is `SURFACE_EVERY 60..180 s`, so 230 s should have produced at least one surface | `pt2_07a_harpoon.png` | **FAIL** | two gates can explain it and both are wrong for a 2-3 fps box: (a) `SPOOK_DEAD_DIST = 60 m` — a boat inside 60 m keeps her in `flee` forever, and a harpoon needs `< 25 m`, so a stationary boat can never iron her; (b) `WIND_SPOOK_KN = 16.0` is compared against the **m/s** wind the shell feeds (`main._whale_step` passes `Game.player["wind_speed"]`), so any wind ≥16 m/s puts every surfaced whale straight back down. **The harpoon was never exercised.** |
| whale | the cut line | `whaling.cut_line()`, `cut_one()`, `provoked()` are called from **no scene file** (`grep -rn "cut_line\|cut_one" scripts/` → module + tests only); the only input is `H`; there is no button, no key, no hint | `pt2_07c_cut.png` | **FAIL** | **BLOCKER (reachability): the cut line — the documented way out of a whale fight gone wrong — is wired to nothing.** |

## 8. Ocean / ride

The boat was placed at the live point where `wind.field(pos, day)` reads 13.0 and 15.4 m/s (25.3 and
29.9 kn), then the game's own `ShipRide.place()` was re-evaluated with that frame's inputs and the
node's `position.y` compared with `place()["y"]` (0.000 m — the game places her with exactly that
call).

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| ride | wind 13.0 m/s, camera 60 m, three wave phases | heave `+0.15 … −1.14 m`, lift 0.00, rim `−0.08 … −0.19 m`, **deck clearance 0.49-0.63 m** | `pt2_08_wind13_60m_p0.png` | PASS | – |
| ride | wind 13.0 m/s, camera as close as the rig allows (34 m — the zoom floor, not 25), three wave phases | heave `+0.15 … −1.14`, rim `−0.08 … −0.19`, deck `0.49-0.59` | `pt2_08_wind13_25m_p0.png` | PASS | the camera cannot go below 34 m (`CameraRig.zoom_min`), so the requested 25 m shot does not exist |
| ride | wind 15.4 m/s, camera 60 m, three wave phases | heave `+1.35 … +0.47`, rim `−0.29 … −0.35 m`, **deck 0.32-0.55 m** | `pt2_08_wind15_60m_p0.png` | PASS | the hull rides 0.35 m into the steepest crest at bow/stern; the deck stays dry |
| ride | wind 15.4 m/s, camera 34 m (the zoom floor), three wave phases | heave `−0.90 … −0.34`, rim `−0.04 … −0.18`, deck `0.49-0.63` | `pt2_08_wind15_25m_p0.png` | PASS | – |

`lift` is 0.00 in all twelve samples: the dry-deck clamp never has to fire on these crests. The
hull is placed on its own waterline (`node_y − place().y = 0.000` every sample), never hovering.

## 9. Settings

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| settings | opened the panel | ESC does **not** open it; the MENU button does | `pt2_09a_settings.png` | PASS | INFO: the panel is only reachable by the button |
| settings | GRAPHICS QUALITY | `high → low` | `pt2_09b_quality.png` | PASS | no measurable frame-rate effect (2 fps either way) |
| settings | SCREEN SHAKE | `true → false`, `main.settings_shake()=false` | – | PASS | – |
| settings | DEFAULT CAMERA ZOOM | `zoom 1.0 → 1.40`, camera `120.0 → 168.0 m` | `pt2_09c_zoom.png` | PASS | – |
| settings | closed and reopened | `quality=low zoom=1.4 shake=false` survived | `pt2_09d_settings_reopen.png` | PASS | – |
| settings | RESET GAME twice | phase `1 → 2`, labels `RESET? → SURE?`, gold still 777 | `pt2_09e_reset_armed.png` | PASS | – |
| settings | another row while armed | phase back to `0`, label `RESET GAME` | – | PASS | – |
| settings | third press | scene reloaded, `main_valid=true`, `gold 60`, `day 1`, `hull 60` | `pt2_09g_after_reset.png` | PASS | the reset is real |
| settings | vision on the panel | the reset warning `RESET GAME erases the save…` is drawn **outside the plate**, over the game HUD, at 11 px | `pt2_09a_settings.png` | UGLY | `_draw` puts it at `bottom+28` with `y > sz.y-10` as the only guard, so it lands on the provisions panel |

## 10. Performance

The box's own baseline is the first number that matters: llvmpipe renders this scene at **2-3 fps**,
so a "> 200 ms" gate fires on **every** frame and says nothing. The useful figure is the ratio.

| station | action | numbers | frame | verdict | defect |
|---|---|---|---|---|---|
| perf | 60 frames of open water, no streaming | median **418 ms**, worst **560 ms**, 2 fps | – | INFO | the baseline |
| perf | helm SET, 296 frames / **330 m** through the densest cluster (Ravenmouth, 4 ports within 400 m) | median **536 ms** (+28 %), worst **777 ms** (+39 %), 296 frames > 200 ms, **0 towns built** during the run (they were already resident; `town_build_ms` stayed 0) | `pt2_10_perf_end.png` | PASS (ratio) | UGLY: the whole game is 2-3 fps on the target box; the cluster costs a further 28 % and nothing in the frame budget can be judged against 200 ms |

## Defects, ranked

### BLOCKER
1. **No menu, no load, no save during play.** Boot goes straight into a fresh sea; a save on disk
   holding 999 g is ignored (`gold=60`); `Game.load_game()` has no caller; the save is written only
   by RESET GAME.
2. **`ENEMY IN RANGE · ENGAGE` on tutorial step 1** (35/35 frames) from a **neutral, unprovoked**
   merchant 399 m away — `contacts=fisher/merchant provoked=false hostile=false, brig_a/merchant
   d=399 provoked=false hostile=true`. `_contact_is_hostile()` tests afloat-ness, never hostility.
3. **The tutorial cannot be finished past step 6.** (a) The card's instruction — ENGAGE at 400 m —
   opens a duel and closes nothing (`idx` stayed 5). (b) The only way to close step 6 is a grapple,
   and a grapple locks the hulls, and a locked duel kills FIRE: `equip_cannons()` gives gun 0
   `side="port"` while `duel._bears()` wants `starboard` when `_grappled` — two FIRE presses in the
   locked duel left `reload 0.0` and `shots 0→0`. (c) CHAIN and GRAPE are dead on **every** player
   hull because `_guns_for()` equips only `cannon_<n>_round`. (d) Step 7's check counts
   `Broadside lands` lines — hits, not volleys — so a missed shot does not count either. Steps 8-10
   were never reached (`idx` stuck at 6).
4. **A rival pirate never spawns at renown 0** (`pirates=0` in 100 s, `kinds=[merchant]`), so the
   AI-initiated half of one-combat (220 m, 3 s telegraph, outgunned warning) is unreachable in a
   fresh game even though it measures exactly right once a pirate exists (219 m, 2.93 s game,
   `He outguns you 4 guns to 1 — RUN`).
5. **The whale's cut line has no control at all**: `whaling.cut_line()/cut_one()/provoked()` are
   called from no scene file; the only input is `H` (harpoon).

### WRONG
6. **Steps 1-3 close with no player act.** Step 3 closed with **zero input** after 1.2 s of game
   time (`broad_reach` at 9.26 kn is the boot state); step 2 closes the frame AUTO-HELM is tapped;
   step 1 needs 2.0 kn, which the autopilot's own 0.8 throttle delivers (10 g credited while the
   chart was being zoomed).
7. **Both teaching layers are up at boot** and the onboarding (the only one with an arrow) covers
   the mission card's right half; it also stays over the crew modal, the market and the chart until
   the player taps NEXT six times.
8. **The market sheet does not refresh after a purchase**: no `Sell all cargo` row until the Market
   is closed and reopened.
9. **The shipyard offers the player's own hull** (`Coastal Skiff 0g`).
10. **The DOCK button is missing from `hud.touch_rects()`** — the published touch map that the web
    bridge and the layout suite read never contains it, although the button works.
11. **`course.course_deg()` accumulates** (18711.85 after a few minutes) instead of staying a
    compass angle.
12. **The harpoon cannot be reached by a boat that behaves like a boat.** `SPOOK_DEAD_DIST = 60 m`
    keeps a whale in `flee` whenever the boat is inside 60 m — and `HARPOON_RANGE_M = 25 m`, so the
    only way to iron her is to sit inside the radius that makes her run. Measured: 761 s at 40 m,
    `hint=''`, `ironed=false`.
13. **The whale's gale gate reads m/s.** `WIND_SPOOK_KN = 16.0` is compared with
    `Game.player["wind_speed"]`, which `main._whale_step` feeds in m/s (the field is 0..22 m/s), so
    any wind ≥16 m/s (~31 kn) puts a surfaced whale straight back down — and the ride test found
    live wind at 15.4 m/s on an ordinary day.

### UGLY
14. `AUTO-HELM` is clipped to `AUTO-HEL` on the helm button (vision, three separate frames).
15. The battle screen reads as flat clip-art (no rigging, flat sails, a flat duplicate of the far
    hull under the waterline).
16. The chart has no visible paper grain at ×2.44 and its labels are modern rounded chips.
17. The onboarding arrow is drawn over modal panels (crew, market, chart).
18. The settings' reset warning is drawn outside the panel plate over the HUD at 11 px.
19. The game is 2-3 fps on the target box (median 418 ms in open water); a port cluster adds 28 %
    and the worst frame is 777 ms.

## Frames

`pt2_00_first_frame`, `pt2_00onb_1_throttle`, `pt2_00onb_2_helm`, `pt2_00onb_3_chart`,
`pt2_00onb_4_board`, `pt2_00onb_5_provisions`, `pt2_00onb_6_combat`,
`pt2_01_throttle_card`, `pt2_02_helm_card`, `pt2_03_wind_card`, `pt2_04_chart_card`,
`pt2_04a_chart_open`, `pt2_04b_chart_zoom`, `pt2_04c_chart_course`, `pt2_04d_chart_closed`,
`pt2_03a_under_way`, `pt2_03b_push_overridden`, `pt2_03c_arrive`, `pt2_05a_dock_prompt`,
`pt2_05b_dock_sheet`, `pt2_05c_market_buy`, `pt2_05c2_market_sell`, `pt2_05d_repair`,
`pt2_05e_crew_row`, `pt2_05f_crew_modal`, `pt2_05f2_crew_closed`, `pt2_05g_sheet_closed`,
`pt2_06a_telegraph`, `pt2_06b_duel_open`, `pt2_06c_fire`, `pt2_06d_break_off`,
`pt2_07a_harpoon`, `pt2_07b_whale_fight`, `pt2_07c_cut`, `pt2_08_wind13_{60,25}m_p{0,1,2}`,
`pt2_08_wind15_{60,25}m_p{0,1,2}`, `pt2_08_final`, `pt2_09a_settings`, `pt2_09b_quality`,
`pt2_09c_zoom`, `pt2_09d_settings_reopen`, `pt2_09e_reset_armed`, `pt2_09f_reset_sure`,
`pt2_09g_after_reset`, `pt2_10_perf_end` (all under `shots/`, extension `.png`).

## Caveats

- 2-3 fps on llvmpipe: the game clock runs at ~0.3x wall clock, so wall seconds in the run logs are
  ~3x the game seconds quoted here.
- The combat run needed one **staged** spawn (`main._spawn_ship("pirate","sloop_a",330 m)`, the same
  call the spawner makes) because a pirate cannot appear at renown 0. The telegraph, the fight, the
  volleys and BREAK OFF were then driven by the game's own AI/duel with real input.
- The whale run places the boat next to a pod found in `_whale_sea.pods()` instead of sailing
  900 m at 9 kn (three minutes of wall clock); the pod, the surface timing and the harpoon are the
  game's.
- The ride run places the boat at a point where the live wind field reads 13.0 / 15.4 m/s, because
  sailing to one would take longer than the session; the wave field, the ride model and the water
  are the game's.
