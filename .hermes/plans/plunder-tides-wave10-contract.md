# WAVE 10 contract — contour and line craft on the battle screen

Frozen. Files: `scripts/ui/combat_screen.gd`, `tests/test_combat_screen.gd` only.
Keep the API and every existing `state()` key; add keys only. Tree must end `ALL SUITES OK`.

The screen has the right bones (diagonal layout, lit hull zones 71.4/62.6/43.0 luma, smoke
banks, shake, wreck, ghost bars, pips, log plate). What it still lacks is line craft: shapes
are filled but not *drawn*. Deliver:

1. **Contours.** Every hull, sail, mast, top and gunport gets an outline stroke: hull 2.5 px
   in a dark warm brown (lightness 0.10..0.16), sails 1.5 px in a shadowed canvas colour,
   masts 1 px. Outlines must follow the shape polygon, not a bounding box. Publish the stroke
   table as `state()["strokes"]` = {"hull": 2.5, "sail": 1.5, "mast": 1.0}.
2. **Sail weave.** 3..5 curved seam lines per sail following the belly curve, alpha 0.25, and
   a darker 1 px bolt-rope around the foot and leech. Sails must read as cloth at 1280x800.
3. **Hull planking.** 4..7 horizontal plank seams following the sheer curve, alpha 0.18,
   spacing shrinking toward the keel. Gunports get a 1 px lid line and a 2 px dark interior.
4. **Waterline.** A crisp 2 px dark waterline at each hull's waterline plus a 3..5 px foam
   collar with a broken, irregular top edge (not a straight bar).
5. **Gunports on the firing side.** When the side fires, the ports of that side open (lid
   line breaks) for 0.4 s — a visible beat before the flash.
6. **Birds/flag.** 2..3 small birds drifting across the sky at 8..14 px/s, deterministic per
   `t`; the pennant must ripple with 3 phases, not a static triangle.
7. **No new colours outside 6..94 % lightness** (existing test parses `Color(` literals).

Tests: >= 30 new assertions — strokes table exact, outline path point count equals the shape
polygon count for hull/sail, seam counts inside the stated ranges, plank count 4..7, waterline
stroke present at both hulls, port-open window 0.4 s and closed after, birds move and wrap,
pennant has 3 distinct phases, determinism for equal `t`, all 404 existing assertions green.
