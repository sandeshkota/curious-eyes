# Step 81 — gameplay Back button hotfix

Apply this patch over Step 81, replacing the included files at the project root.
The scene and script must be updated together.

## Cause

The Back button was a separate root-level control placed by copying a
BackSlot's position. The slot's local rectangle could stay unchanged while
its parent header moved as the gameplay group was centered or resized.
The Back button therefore stayed at stale coordinates, sometimes overlapping
the art or appearing far above the actual header.

## Fix

BackButton is now the first direct child of MainLayout/TopBarMargin/TopBar.
The HBoxContainer manages its position and vertically centers it in the
header; no manual position tracking is needed. Its minimum size, text,
theme, and existing exit confirmation logic are preserved. The inherited
How to Play screen uses the same corrected header.

Android system Back and the Step 81 home Close App behavior are unchanged.
Existing levels, images, settings, saved player data, and export configuration
are not included in this patch.

## Tests

The focused regression reproduced the old bug (6 failed checks).
After the fix, all 23 checks passed, covering common portrait, tall portrait,
and landscape sizes, changed font size and dark appearance, a real pointer
click opening the existing save/exit popup, and the tutorial Back button.

Run the affected suites:
```sh
python3 tools/run_tests.py --suite gameplay_back_layout --suite gameplay_back --suite mobile_presentation --suite ui_refinement --suite world_access_back --suite onboarding_about --suite hint_system
```

For a phone test, rebuild and reinstall the APK, then open an actual
game level and check Back at the far left of the header. Confirm that
it shows the existing exit popup and that the close icon returns to play.
Physical Android appearance was not verified in this workspace.

Consolidated affected-suite result: 355/355 assertions, 7/7 suites, zero script errors.
