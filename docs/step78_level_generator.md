# Step 78 — Configurable level generation and independent practice artwork

## Installation

This patch builds on Step 77 (scene decorations and resizable editor panels).
Commit/back up your local project, close Godot, and stop the level editor.
Extract at the folder containing `project.godot`, replacing only the included
files. Reopen Godot and let the practice artwork import. Restart the editor
using your existing startup launcher (or `python3 tools/level_editor/server.py`)
and hard-refresh the browser.

The ZIP does not replace your levels, level registry, existing artwork,
export presets, game settings, progress, editor configuration or saved
placement zones.

## A. Reusable placement zones

1. Choose a background in the normal editor.
2. Click **Placement zones** beneath the canvas.
3. Click **Draw new zone** and drag a rectangle over a suitable area.
4. Give the zone a name. Select Targets & decorations, Targets only, or
   Decorations only. Optionally specify comma-separated asset path fragments,
   e.g. `spoon, cup, plate, /kitchen/`. Matching is case-insensitive and any
   fragment can match.
5. Draw more zones, edit numerical coordinates or delete unwanted zones.
6. Click **Save zones**. The **Zones** checkbox controls the authoring overlay.

Zones use normalized background coordinates, independent of zoom or the
portrait/landscape editor view. The generator tries to keep the entire
rotated sprite/hitbox bound inside a permitted rectangle, not just its center.
Overlapping zones are allowed. If zones are enabled and saved zones exist,
an unmatched asset cannot be placed anywhere. With no zones, or with Use
saved placement zones unchecked, the whole scene is available.

Zone changes are saved immediately to an editor-only store when you click
Save zones, not with level JSON:

```text
tools/level_editor/placement_zones.json
```

The store is created on the first nonempty save and keyed by background
`res://` path. Levels using that same background share the same zones.
It can be checked into Git to share with other editors. Edits are versioned
and the server rejects stale writes; previous versions are backed up under
`.godot/level_editor/backups/`. Draw/save zones again for a renamed background.
Deleting a background does not silently delete its stored zones. The store
does not enter the game export. Zones are never drawn during gameplay or
editor Preview.

## B. Generate a level

Click **Generate level** in the main toolbar after choosing a background.
The dialog seeds the target and decoration pools from the checked assets in
the library. You can also filter by folder/name and select or clear items
directly in the dialog. Select a pool at least as large as the target count.
Target art paths are chosen without replacement; decorations can be reused.

Choose Relaxed, Explorer, Expert or custom settings. These presets affect
the generated scene (size, rotation, visibility, spacing and alternate
locations); they do not change the player's difficulty preference or
overwrite the level's existing difficulty metadata.

Default settings:

| Setting | Default |
|---|---:|
| Distinct targets | 20 |
| Decorations | 10 |
| Partially concealed targets | 4 |
| Target longest edge | 90–165 scene px |
| Decoration longest edge | 90–220 scene px |
| Rotation | up to ±30 degrees |
| Minimum target spacing | 10 scene px |
| Minimum visibility | 60% |
| Requested concealment of selected originals | 10–40% |
| Minimum estimated phone size | 24 px |
| Alternatives per target | 3 |
| Use saved zones | Yes |

Use the seed field to repeat a layout with the same asset pool, settings,
background and zones. A blank seed is assigned a new seed; New seed gives
another arrangement. Successful generator settings (including the seed) are
remembered in this browser. Settings are not stored in level JSON.

The generator:

- Computes aspect-preserving dimensions and suggests hitboxes from the
  selected sprites' alpha masks.
- Selects distinct target files and places their original rotated bounds
  without overlap, with distributed positions and the configured spacing.
- Places the configured number of foreground decorations so those targets
  meet the requested concealment range and minimum visibility. Adds the
  remaining decorations behind targets in clear locations.
- Checks the sampled visible fraction and an approximate phone-size metric
  for original and alternate positions.
- Adds replay locations as ordinary `placements` using the existing replay
  system. Generation prioritizes avoiding conflicts between all slots. If
  needed, alternate slots may conflict with other alternate slots only;
  each candidate remains compatible with other targets' originals. The
  existing runtime replay solver disallows conflicting simultaneous layouts.
  The Quality panel may therefore report potential alternate-slot conflicts.
- Runs the existing Godot level validator before replacing the edited scene.

A bounded planner does not guarantee it can satisfy arbitrary settings. For
example, twenty large sprites in a narrow shelf zone may not fit. An invalid
pool, excessive density, incompatible concealment or no safe alternatives
raises an actionable error and leaves the original scene unchanged.
Generation is deterministic for a fixed seed and unchanged inputs, but
there is no guarantee that a different seed succeeds.

On success, the previous targets, decorations and replay settings are
replaced as one undoable edit. The level ID, background, name, hint rules,
other level metadata and category remain intact. Generation does not save or
register the level automatically. Review in Preview, then validate and save
normally. Undo restores the prior scene data. Existing progress is not
reset; be careful when replacing already published content.

## C. Relocate one target

Select a target and click **Relocate target** below the canvas. The generator
finds a new position using the last generator settings, the saved zones,
current targets/decorations, and a fresh seed. It preserves the target ID,
name, sprite, size, hitbox, rotation and number of alternate spots. Other
targets, decorations and metadata are unchanged. Revalidation and Undo work
as for full generation. It does not create a new object type or regenerate
decorations. A relocated target need not have the same exact concealment
percentage as before, but must meet the current minimum visibility and
phone-size checks; its former foreground decoration remains in place.

## D. Optional project defaults

No configuration edits required. A `generator` object may be added to your
existing `tools/level_editor/editor_config.json`:

```json
"generator": {
  "targetCount": 20,
  "decorationCount": 8,
  "concealCount": 3,
  "minSize": 90,
  "maxSize": 165,
  "decorationMin": 90,
  "decorationMax": 220,
  "rotation": 30,
  "spacing": 10,
  "minimumVisible": 60,
  "concealMin": 10,
  "concealMax": 40,
  "mobileMin": 24,
  "alternatives": 3,
  "useZones": true,
  "seed": ""
}
```

The browser's last successful settings override project defaults. The
limits are 1–100 targets, 0–80 decorations, up to 6 generated alternative
positions per target, 64 zones per background, and 200 selected images per
pool for the browser UI. Existing manually-authored replay levels retain
their previously supported slot limits.

## E. How to Play isolation

The existing garden artwork and the three practice sprites have been copied
to dedicated runtime resources:

```text
assets/tutorial/
  practice_garden.png
  apple_01.png
  book_01.png
  egg_01.png
resources/tutorial_content.tres
```

All practice resource references, including explicit export dependencies,
now point to these copies. The server excludes this folder from background,
object and decoration asset listings and refuses level authoring requests
that use it, even when a configured asset root includes all of `assets/`.
The normal production asset optimization/pruning flow does not prune this
folder. The original files in the asset library were not modified. You can
remove the old garden assets from your normal level library without making
How to Play depend on them. Do not delete the dedicated tutorial folder.
The tutorial's gameplay, objects, guide and IDs remain unchanged.

## F. Quality limitations and manual review

- Natural placement depends on the zones and asset filters you author;
  there is no automatic image-semantic recognition of real tables/shelves.
- Visibility uses downsampled alpha masks and sampled hitboxes (Step 77).
  The phone-size estimate uses the smaller sprite/hitbox dimension and the
  square root of the visible fraction. It does not guarantee that the
  visible pixels form a contiguous tappable region on every phone.
- Very narrow artwork may not fit the mobile minimum at the selected size.
  Increase max size, choose another pool, or review the minimum setting.
- Check actual play on your phone before publishing. If the engine validator
  rejects an estimated arrangement, the editor does not apply it.
- Editor code and the saved zone store remain excluded from exports; the
  dedicated practice art must remain in the exported game.

## Verification

```bash
python3 tools/run_tests.py
python3 -m unittest discover -s tools/level_editor/tests
node --test tools/level_editor/tests/*.test.js
```

Manual browser checks: draw and save a zone, reload and reopen the same
background, filter the pools, generate a level, check Undo, open Preview,
relocate an individual target, and ensure How to Play loads. Try deliberately
impossible generation constraints and confirm the current scene is not changed.
