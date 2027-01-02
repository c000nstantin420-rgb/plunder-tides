# WAVE 12 plan — tutorial mission, settings menu with reset, mobile accessibility

Three workstreams, dispatched together. Files disjoint; main.gd = orchestrator.

## 1. Tutorial mission (child A)
`scripts/quest/tutorial.gd` (NEW, pure, seeded) + `scripts/ui/tutorial_screen.gd` (NEW) + tests.
A scripted 8-step mission that takes the player from anchor to first blood:
1. throttle/sail trim, 2. helm + course set (AUTO), 3. read the wind rose + point of sail,
4. chart + set course to a port, 5. provisions/crew, 6. approach an enemy (<400 m) and ENGAGE,
7. fire a broadside, 8. grapple + board or take the prize.
Each step: id, title, 1-2 sentence explanation, a `check(ctx) -> bool` on live game state,
a target the player must reach, and a reward. Steps advance only when the check passes; no
fake progress. Publish `state()["step"]`, `["total"]`, `["text"]`, `["target"]`.
Tests >= 60: order, checks pass on synthetic state and fail on wrong state, no step is
completable by doing nothing, rewards granted once, deterministic.

## 2. Settings + full reset (child B)
`scripts/ui/settings_screen.gd` (NEW) + `tests/test_settings.gd`.
A settings panel: volume sliders (master/music/sfx, no audio engine yet — store values),
graphics quality (low/med/high), camera zoom default, screen shake on/off, tutorial replay
button, and **RESET GAME** with a two-step confirm (`RESET?` -> `SURE?`) that wipes the save
and restarts. Touch targets >= 56 px, own X close, publish `state()["rows"]` with rects.
Tests >= 40: every row >= 56 px, confirm gate (first press does not reset), reset calls the
save wipe exactly once, shake toggle persists, replay tutorial clears `onboarded`.

## 3. Mobile accessibility audit (orchestrator, vision)
Render the live game at phone sizes (700x500, 1280x720 portrait 720x1280) via the shot rig,
check with vision: text >= 13 px, every touch target >= 48 px, no element under a notch/safe
area, joystick reachable by thumb, panels not covering the horizon. Report defects as numbers.
