# Playtest 1 — the eight-step tutorial, played by hand

Date: 2027-01-01, display `:99` (Xvfb 1280x800), `Godot_v4.7.2-stable_linux.arm64`, real
frames at ~2 fps on llvmpipe. Driver: `tools/playtest_tutorial.gd` (playthrough + phase B),
`tools/probe_pt_chase.gd` (step-6 reachability), `tools/probe_pt_stuck.gd` (irons / no target),
`tools/probe_pt_boot.gd` (boot calibration). Nothing in `scripts/` was edited.

Input discipline: throttle/helm through `InputEventScreenTouch` + `InputEventScreenDrag` on the
joystick control (the events a finger sends); every HUD button tapped with a real
`InputEventMouseButton` at the rect `hud.touch_rects()` publishes, so a button that is not in the
frame cannot be tapped; duel FIRE/GRAPPLE/TAKE through `combat_screen.press(id)` — the same path
the buttons take.

## Step table

| # | Step id | What was actually done | ctx at the pass (live) | wall | verdict |
|---|---------|------------------------|------------------------|------|---------|
| 1 | `throttle` | pushed the joystick forward (100 % sail) | `throttle=1.00 speed_kn=2.65` (need 0.6 / 2.0 kn) | 1.6 s | **PASS, trivially** — 60 % sail is already more than enough; no trim, no course |
| 2 | `helm_course` | tapped AUTO-HELM while way was on | `course_on=true helm_err_deg=0.00` | 1.6 s | **PASS, trivially** — the helm snaps to the current heading, so "held within 20°" is true on the first frame |
| 3 | `wind_rose` | held 100 % sail and let the 3 s hold tick (already `broad_reach` at boot) | `point_of_sail=broad_reach speed_kn=9.26`, `_hold_t=3.0` | 8.6 s | **PASS, trivially** — no point of sail had to be *found*; boot state was already a fast point |
| 4 | `chart_course` | tapped CHART (frame `pt_4a`), then tapped SET → helm plotted `port_0_0` (Ravenmouth, 130 m) | `chart_open=true course_port=port_0_0` | 6.9 s | **PASS** — but the chart is fully covered by the tutorial card + the top bar; SET is the only control that matters |
| 5 | `provisions` | tapped CREW, looked at it | `crew_open=true rations=16.00 water=14.00 crew_living=3` | 3.9 s | **PASS, trivially** — every threshold (4 / 4 / 3) is already true at boot; opening the screen for one frame is the whole step |
| 6 | `engage` | freed the helm (AUTO-HELM off), pure pursuit on the stick at 100 % sail, tapped BOARD at 67 m | `enemy_id=fisher enemy_dist_m=63.77 engaged=true boarding=true` | **252.8 s** | **PASS after a 4-minute chase** — see D2/D3 |
| 7 | `broadside` | one PORT broadside from the HUD (98x98 tap) while the boarding was live | `shots_fired=1` (`_shot_base=0`) | 2.4 s | **PASS** — but a duel was never opened; the sea gun counts |
| 8 | `prize` | **nothing** — the step advanced because `boarding` was already true from step 6 | `boarding=true prize_taken=false struck=false` | 0.6 s | **PASS, WRONG** — the deck fight was still running and no prize was taken (D1) |

Mission end: `FINAL idx=8 done=true`, `REWARDS {gold 120, rations 6, water 4, renown 30}`,
purse 180 g (60 start + 120), renown 30. Rewards matched the contract exactly.

## What was confusing, in play order

1. **Nothing for the first five steps.** Each card names its control and the control works, so
   steps 1, 2, 3, 5 are "tap the thing the card points at". The card's own `meter` bar fills
   before the player does anything (step 5 opens at 0.25 for `crew_seen`, +0.75 for stores that
   are already full). That reads as "already solved".
2. **Step 6 is where the game stops explaining itself.** The card says "bring an enemy hull
   inside 400 metres and engage her with BOARD or your guns". At boot the fisher is 357 m away —
   *already inside 400 m* — and the step still does not move. The reason (the check also wants
   `engaged`) is nowhere on screen. BOARD does nothing at 357 m except log "No ship in range",
   which is not on the card either.
3. **The chase is a losing race and the game never says so.** The tutorial foe is a `fisher`
   (5.4 m/s top, ~10.5 kn); the player's `skiff` tops at 4.8 m/s (~9.7 kn). Measured closing rate
   at full sail on a running course: ~20 m per 4 s, i.e. **~1 m/s**; 343 m → 67 m took 252 s.
   A player has no way to know she is faster, no way to slow her down (the 4-pdr round shot
   carries `sail_damage 0.0`, so shooting her does not reduce her speed), and no counter.
4. **The autopilot set in step 4 silently blocks step 6.** `course.step()` owns the heading while
   `course_on` is true, so the joystick steers *around* the held course instead of at the enemy.
   Measured: 130 s of chasing, best 323 m, until AUTO-HELM was tapped off. The card never says
   to let go of the helm.
5. **No exit cue at the end.** "Tutorial complete" sits for 8 s and closes. The only record of
   what was earned is four log lines that the 4-entry log overwrites within seconds.

## Controls I could not find

- **A way to close the range.** There is no "come about / intercept / full chase" affordance, no
  speed comparison, no range ring on the sea view. BOARD is the only tool and it needs 70 m the
  hull cannot reach in under four minutes.
- **A way to fire a broadside that opens a duel.** The step text promises "your guns" will engage;
  the sea guns increment `_shots_fired` only. `engaged` is set by `_open_duel()` or `_boarding`.
- **Any "you are in irons" message.** Pointing into the wind gives 1.0 kn, `sail_open 1.0`, and
  zero log lines / zero prompt; the only cue is `IN IRONS` in 10 px muted text on the top bar.

## Where a check let me through without doing the thing

- **Step 8 (severe).** `prize` passes on `boarding` — i.e. on the *start* of a deck fight. A
  repulsed board passes it too. Measured: `idx` went 7→8 with `prize_taken=false, struck=false`.
- **Steps 2, 3, 5.** All three pass on state that is already true at boot; the action the card
  describes is not the thing being tested (5 asks you to *look*, and only tests that the overlay
  was opened).
- **Step 1.** "Throttle 60 %+" is a door that is already open at 100 %; there is no moment where
  the player must choose 60 %.
- **Step 7.** Any single port/starboard press counts, even at 63 m with one 4-pdr, even though
  the step text is about bringing her abeam.

## (a) Stuck with no way out

- **In irons: real, and silent.** Measured `point_of_sail=in_irons`, 1.0 kn held indefinitely,
  `log_lines=[]`, `_prompt=''`. The player is not stuck permanently (the joystick still turns her
  out) but nothing tells them why she will not go.
- **No target: cannot actually happen, but the mission has no fallback.** Killing the tutorial
  foe leaves the ambient spawner running (`enemy_id='galleon_a'` at 480 m within 60 frames). So
  the step is never hard-blocked, but it silently retargets a hull that can kill the player, and
  `_spawn_tutorial_foe()` is gated on `_tut_foe_spawned` so it will not put another merchant down.
- **Not enough hands:** untested in the live loop (`_try_board` refuses under 75 % of the
  defender's crew and logs why). With the tutorial foe at 3 crew against the player's 3 this did
  not trigger.

## (b) Does the tutorial block the ship's controls?

No. Measured with the card open at step 1: `heading 0.099 → 3.334`, `speed 0.704 → 2.791`, and
the step index advanced on its own. The card is read-only; its only control is HIDE.

## (c) Replay Tutorial from settings

- Re-arms: `settings.press("replay")` → `'replay'`, `_tut.index()==0`, `done=false`,
  `_tut_active=true`, and the card re-opens on the next frame. Verified.
- **What breaks:** replay does **not** re-spawn the step-6 foe. `_tut_foe_spawned` stays true and
  `clear_onboarded()` never calls `_spawn_tutorial_foe()`, so a replay after the merchant is
  plundered points step 6 at whatever ambient hull happens to be nearest (measured: a `galleon`).
- It also does not touch `_shots_fired` / `_tut_prize`, which is harmless only because
  `_tut.reset()` rebuilds `_shot_base`.
- The replayed card appears over a ship that is already under way with a course set and stores
  half spent, so steps 1–5 pass instantly on the stale state.

## Defects (severity, repro)

1. **HIGH — step 8 advances on an unfinished boarding.**
   Repro: play to step 6, tap BOARD at < 70 m, then fire one broadside; the mission completes
   itself ~0.6 s later with `prize_taken=false, struck=false, boarding=true`.
   `scripts/quest/tutorial.gd:252-254` accepts `_bool(ctx,"boarding")`. Fix: require
   `prize_taken or struck or a *won* melee` (needs a `boarding_won` ctx key), not `boarding`.
2. **HIGH — step 6 needs a 4-minute chase against a faster hull.**
   Repro: boot, play 1–5, free the helm, hold full sail at the fisher. 343.6 m → 67 m = 252.8 s
   (isolated probe: 198 s). Skiff 4.8 m/s vs fisher 5.4 m/s; the 4-pdr does 0 sail damage, so
   shooting cannot close it. Fix: give the tutorial foe a `skiff`/`fisher` with equal or lower
   speed, or a windward position, or a `sail_damage` gun — and say "she is faster, cut her off".
3. **HIGH — step 6's text promises a gun engagement that cannot satisfy the check.**
   Repro: fire PORT/STBD at the fisher inside 400 m; `shots_fired` increments, `engaged` stays
   false, the step does not move. `engaged` is only `duel != null or _boarding != null`.
4. **MEDIUM — the step-4 autopilot fights the step-6 chase and nothing says so.**
   Repro: keep AUTO on after step 4, chase with the stick for 130 s → best 323 m. Tap AUTO-HELM
   off → closes. Fix: a card line ("let the helm go to steer"), or drop `course_on` when the
   player holds the stick hard over for > 1 s.
5. **MEDIUM — no message in irons.** Repro: hold the stick into the wind at full sail for 4 s →
   1.0 kn, `log_lines=[]`, no prompt. `point_of_sail` is 10 px muted text only.
6. **MEDIUM — the step-6 foe is never replaced.** Kill/plunder the merchant, then Replay Tutorial:
   step 6 retargets `galleon_a` (480 m). `_spawn_tutorial_foe()` is called only from
   `_setup_tutorial()` and gated on `_tut_foe_spawned`.
7. **MEDIUM — steps 2/3/5 are satisfied by state that is true at boot.**
   Repro: tap AUTO-HELM (step 2, 1.6 s), hold throttle (step 3, 8.6 s), open CREW (step 5, 3.9 s).
   Step 5's "check your stores" is tested only as `crew_open` + stores ≥ 4/4/3, all true at boot.
8. **LOW — a "pass" frame always shows the *next* step.** `pt_6_engage.png` reads
   "TUTORIAL 7/8 — Fire a broadside" because the card refreshes on the frame the mission
   advances. The player never sees the step they just finished being acknowledged.
9. **LOW — completion has no summary.** 8 s of "Tutorial complete", four reward log lines that
   the 4-entry log overwrites; no list of rewards, no recap.
10. **INFO — `sim.ship.rations`/`water_store` stay 0.0 until the crew screen is opened once.**
    Measured at boot: `Game.player rations=10.00 water=10.00` vs `sim.ship rations=0.00
    water_store=0.00`. `_toggle_crew()` calls `_crew_state()` first, so the screen is correct;
    any other `crew_screen.open()` caller would render "0.0 days".

## Frames

| path | shows |
|------|-------|
| `shots/pt_1_sail.png` | step 1, way on, 2.65 kn |
| `shots/pt_2_helm_auto.png` | step 2, AUTO held |
| `shots/pt_3_wind_rose.png` | step 3, broad reach at 9.26 kn |
| `shots/pt_4a_chart_open.png` | step 4, chart open (card covers the top-left) |
| `shots/pt_4b_course_set.png` | step 4, SET → course to port_0_0 |
| `shots/pt_5a_crew_open.png` | step 5, crew/provisions screen |
| `shots/pt_6_engage.png` | step 6 passed — card already on 7/8, boarding live at 67 m |
| `shots/pt_7_broadside.png` | step 7, PORT broadside fired |
| `shots/pt_8_prize.png` | step 8 — passed with nothing done |
| `shots/pt_8b_complete.png` | mission complete card |
| `shots/pt_b_after_replay.png` | after Replay Tutorial |
| `shots/pt_b_in_irons.png` | in irons, 1.0 kn, no message |

## Caveats

- 2 fps on llvmpipe, so "wall seconds" are the driver's real elapsed time, not play skill.
- Step 8's `what` column is empty because `main._tut.current()` is `{}` once the mission is done.
- The in-irons probe forced the heading while the helm was lashed; the point of sail and the
  silence are real, the route into that state was not a pure-input route.
