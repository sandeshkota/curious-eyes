# Curious Eyes — Step 81

## Installation

Back up/commit the existing Step 80 project. Extract this changed-files archive at
the Godot project root and replace the included files. No live level JSON,
registry, artwork, save files, game configuration, project.godot, or export
presets are overwritten. Restart the Python level editor server and reload its
browser page (hard refresh if stale JS is cached). Open Godot and allow scripts
to import.

```sh
python3 tools/run_tests.py
cd tools/level_editor
node --test tests/*.test.js
python3 -m unittest discover -s tests -p 'test_*.py'
```

Use your existing Godot executable configuration and launchers as before.

## Android/system Back

NavigationManager disables SceneTree's automatic quit-on-go-back behavior.
The WM_GO_BACK_REQUEST notification routes to the existing in-game Back
behavior for game, tutorial, settings, categories, level selection, rewards,
and About. Escape uses the same routes where appropriate. If a dropdown or
supported confirmation is open, Back dismisses it before navigating.

Home has a Close App button. Either it or device Back opens a confirmation.
Cancel or another Back keeps the game open; confirmation quits on native
platforms. Web browsers generally cannot close a user-opened tab, so the web
edition instructs the player to close their tab instead.

## World list

Inline world headings now pair the name with a compact progress bar for the
selected game mode. The bar provides accessible completed/total information
and tooltip, with no visible completed-count text or category description.
Existing inline horizontal level rows and standalone legacy category-card API
are retained. The page subtitle is hidden.

## Code-unlocked worlds

### Create a world

1. In the editor expand Categories & levels and choose New category.
2. Enter the name, stable category ID and optionally a world unlock code,
   for example `BONUS-GARDEN` (this is only an example, not an installed code).
3. Keep Enabled in game checked. Create the category, then register or move
   its levels into it, enabling playable levels as required.
4. Save/export your game normally. The category is hidden until its code
   is redeemed.

### Existing worlds

Expand a category and choose Edit world. You can update its name, description,
enabled state or code. Leave a code field blank to keep the current code.
Use Remove existing code to make it public. Keep a private record of codes
you distribute: the editor intentionally does not reveal the old plaintext code.

Codes are unique across categories and are case-insensitive ASCII letters,
digits, hyphens, or underscores, 4–64 characters (outer spaces ignored).
The registry stores an optional lowercase 64-character SHA-256
`unlock_code_hash`, never plaintext. Categories without this field retain
their existing public behavior. Disabled categories remain unavailable even
after a correct code is redeemed. Code-protected categories are excluded
from playable queries, Continue, level browsing and selection until unlocked.

### Player flow

Explore Worlds → Enter world code → enter code → Unlock.
Invalid/duplicate codes have friendly feedback. A successful redemption
refreshes the worlds list immediately. New unlocks are saved atomically
in `user://world_unlocks_v1.cfg` as a category-ID/hash mapping. Previously
redeemed worlds survive game restart and ordinary progress/settings reset.
Replacing a code requires the new code to be redeemed; removing a code makes
the world public. On deleting/recreating a category, reusing the same ID
and hash preserves a prior valid redemption.

This is an **offline bonus-content feature**, not secure authentication,
a purchase entitlement, or encrypted content. All included level assets
ship in the game; technically skilled users can bypass offline restrictions.
No server or analytics integration is added.

## Hint visibility

The hint controller now paints a broad uneven golden band, dark contrasting
edge, cream inner band and nine surrounding diamond-like sparkles.
Existing hint limits, duration, fading, target selection and zoom alignment
are preserved. Sparkles and organic variation are still when Reduce Motion
is enabled. Existing hint color, width and padding configuration remains
supported (the band uses a larger width and contrast by design). No new
image asset is necessary.

## Editor authoring

### Layer views

The Layers selector beside the orientation control has:
- Full scene: background, both decoration layers, and targets.
- Targets only: target sprites/hitboxes without background or decorations.
- Decorations only: both decoration layers without target sprites/background.
- Targets + decorations (no background): inspect positioning and occlusion
  against a neutral canvas.

These are editor-only view states, not saved level metadata. Hidden layers
are not picked on the canvas; switching views clears the current selection.
Play Preview always shows the actual composed scene.

### Enable or disable levels

Use Enable/Disable next to a registered level in the category tree, or use
the matching action in its Level details group. Enabling verifies the saved
level before atomically updating the registry. IDs, file contents, order and
player progress are preserved. Save current edits before toggling that level.
Disabling a level hides it from the game. Disabled worlds still require
enabling at the category level.

### Generate levels

The seed field is blank by default for every new generator run/dialog, even
if an older version had saved a fixed seed. A blank seed generates a new
unique random seed; the displayed result seed can be copied back deliberately
to recreate a layout. Keep desired zones, size, collision, target visibility,
and replay-slot constraints unchanged.

Target images are selected without replacement. After actual target selection,
those exact asset paths are excluded from the decoration pool (including
foreground occluders). Unselected images from the target pool may still
be used as decorations if selected in the decoration pool. Identical
decorations can repeat as before. If no eligible decoration remains,
generation reports a useful error without applying partial edits.

### Delete category

Expand the category and choose Delete category. Confirm the message.
The registry entry and its level memberships are removed atomically with a
backup. Existing level files are preserved under Unregistered; they can
be registered again or individually moved to Bin. Artwork and player data
are not deleted. This is intentional to prevent cascading data loss.
Existing Bin behavior is unchanged. All registry mutations require a current
registry version and use the existing validation/backup workflow.

## Verification

- Full Godot regression suite: 1,476/1,476 assertions across 34 suites, no script errors.
- Editor JavaScript: 46/46 tests.
- Editor Python: 47/47 tests (including actual Godot validator checks).
- Local headless browser launch could not run because the browser executable
  was absent in this environment. No visual browser confirmation was made.
- Android system Back notification was simulated in Godot tests; physical
  device Back, soft keyboard, hint appearance and exit action need a real
  installed build check.

Test report included in this patch. Always verify the new controls in your
editor and Android build before publishing.
