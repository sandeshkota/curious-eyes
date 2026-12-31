# Step 74 – Editor productivity and quality checks

This is an editor-only update. Existing game scripts, level files, art,
registry, export presets and your editor configuration are not replaced.

## Installation

1. Stop the current level editor server (Ctrl+C).
2. Back up or commit the current project, then extract the ZIP into the
   project root (the folder containing project.godot), replacing the supplied files.
3. From the project root run `python3 tools/level_editor/server.py`.
4. Open the editor as usual and hard-refresh the browser.

## Object authoring

- Select an object, click **Duplicate on canvas** (or Ctrl/Cmd+D), then click an
  unobstructed position in the scene. Escape cancels placement. The duplicate has
  its own unique ID and no inherited alternate hiding spots. Its name and sprite
  initially match the source; edit these when creating a different object.
- Ctrl/Cmd+Z undoes, Ctrl/Cmd+Shift+Z and Ctrl/Cmd+Y redo. The toolbar
  identifies the next operation and the number available. Drag operations are
  grouped into one undo entry. Focus the canvas to move the selected object by
  one scene pixel with arrow keys; hold Shift for ten pixels.
- **Suggest best shape** in Hitbox fits a circle, ellipse, rectangle or convex
  polygon to the visible sprite pixels. The existing explicit shape and fit
  options remain available. Inspect the result on the canvas.
- **Suggest all hitboxes** in Quality & statistics proposes fits for all
  available sprite targets. Confirm first. The batch can be undone in one step.
  Empty, missing or unreadable sprites are skipped rather than given invented
  hitboxes.

## Quality & statistics

Expand this group for target pool size, objects per play, alternate placement
coverage, hitbox shape counts, small/large touch target estimates and boundary
or overlap flags. Click an issue to select the associated target. Toggle the
conflict overlay and alternate hiding spots as needed. Alternate spots are
evaluated individually so possible conflicts do not mean every arrangement
will collide.

The checks use conservative rectangular bounds for sprites/hitboxes, consistent
with the replay solver (including scale and rotation). Transparent corners may
therefore produce a warning without visibly overlapping. Size estimates use
the declared sprite and hitbox dimensions, fitted to a reference phone
play area. These are advisory, not actual device touch measurements or
a complete measure of visual difficulty. Camouflage, clutter and recognizability
still require playtesting.

## Randomized layout stress test

For a level with replay randomization enabled, run **Stress test** in the
Quality group. Choose a trial count and seed. The actual Godot runtime solver
generates and checks each arrangement, using the previous layout to encourage
variation. The report lists valid layouts, unique arrangements, repeats,
generation time, and object/placement frequency. The test does not change the
level or player progress. Repeated layouts may be legitimate when the approved
placement options are limited; a successful sample does not prove that every
possible arrangement is safe. Generation times describe this computer, not
mobile performance.

## Bulk validation

Use **Check library** in the toolbar. It validates saved registered levels
(including disabled entries) and, optionally, unregistered drafts; Bin is
excluded. It checks the registry, level schema, assets, and original positions.
Review errors and advisory warnings separately; select an available level
from the report to fix it. Save pending edits first if they should be
included in the library check. Reports can be copied. No levels are modified,
moved or deleted during checks.

## Configuration

Defaults are built in. To customize, merge a `quality` object into your
existing `tools/level_editor/editor_config.json` rather than replacing that file.

```json
{
  "quality": {
    "reference_width": 360,
    "reference_play_height": 520,
    "small_target_px": 24,
    "large_target_px": 72,
    "stress_trials": 30,
    "stress_max_trials": 100,
    "stress_timeout_seconds": 90,
    "bulk_timeout_seconds": 120
  }
}
```

The default stress limit is 100 trials; the absolute limit is 200. Size
thresholds are reference-screen pixels, not a difficulty setting in gameplay.
Restart the editor server after configuration changes.

## Verification

From the project root:

```bash
python3 tools/run_tests.py
python3 -m unittest discover -s tools/level_editor/tests -v
node --test tools/level_editor/tests/*.test.js
```

Node.js is only needed for the JavaScript tests. Existing Godot assets should
be imported before running real-Godot validation. The editor's existing
`tools/level_editor/*` export exclusion must remain enabled; use
`python3 tools/level_editor/server.py --check-exports` to verify your presets.

Manual checks in your browser (use a draft or undo before saving):
- Duplicate an object, undo, redo; try an overlapping position and cancel.
- Suggest one hitbox and then all; check the outlines and undo the batch.
- Open Quality & statistics, select a flagged object, toggle overlays.
- Enable randomization on a test level and run 30 trials.
- Check the library with/without drafts; confirm Bin is absent and inspect
  any reported missing assets. Confirm nothing was changed by the checks.
