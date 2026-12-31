CURIOUS EYES — STEP 64: TOP BAR HINT CONTROL
===========================================

This is a small follow-up to the Step 64 Hint System ZIP. Apply it after
installing Step 64. It changes placement and appearance only; hint limits,
selection, timing, colour, discovery, progression, tap feedback preferences,
and the horizontal scrolling tray are unchanged.

INSTALL
-------
1. Commit or back up your current project.
2. Extract this ZIP directly into the project directory (where project.godot
   is located), preserving relative paths.
3. Replace the existing scene, scripts, and test when prompted. If you have
   independently modified these files after Step 64, merge rather than
   overwrite your newer changes.
4. Open the project in Godot and allow the new PNG icon to import.
5. Run the consolidated test runner:
       python3 tools/run_tests.py
   The expected total is 708 passing assertions across 19 suites.

DESIGN
------
- Hint is now a child of the existing top-bar HBoxContainer, at the far
  right. It is not placed over the gameplay or inside the object tray.
- The former HintBar/HintRow has been removed entirely.
- The button shows a muted amber lightbulb and a remaining numeric count.
  A tooltip/accessibility name identifies it as Hint.
- The button's minimum size is 176 x 144 design units. Top/bottom margin
  is now 8 units, keeping the original header at 160 units.
- The title uses available horizontal space, truncating unusually long
  names with an ellipsis. Progress remains visible beside it.
- The hint button hides when hints are disabled/zero, but the header height
  and the play area's available height do not change.
- The tray remains independent, so clicking beside or inside it does not
  spend a hint.

FILES
-----
Modified:
  scenes/game/game_screen.tscn
  scripts/game/game_screen.gd
  scripts/ui/top_bar.gd
  tests/test_hint_system.gd
New:
  assets/ui/icons/hint_bulb.png
  assets/ui/icons/hint_bulb.png.import
  STEP64_TOP_HINT_README.txt

MANUAL CHECK
------------
Launch Garden, tap the top-right bulb, then try tapping and scrolling the
object tray. Verify that the counter is unaffected by tray interactions,
the scene fits without overlapping the header, and the hint still works.
Test a narrow phone and a wide window. Check a level with hints disabled.
No project.godot, game_config.gd, .tres, level JSON, HintController, or
existing asset changes are required.

TESTING
-------
The updated hint suite covers 87 assertions, including layout at several
window ratios, header height, long titles, two-digit hint/progress counts,
icon accessibility, tray click isolation, and all original gameplay tests.
On-device appearance should still be checked manually.
