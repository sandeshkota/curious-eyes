# Step 77 — Scene decorations and flexible editor workspace

## Install

1. Commit or back up your current Curious Eyes project.
2. Close Godot and stop the local level editor server.
3. Extract the patch into the folder containing `project.godot`, merging
   directories and replacing the included files only.
4. Reopen Godot and wait for asset imports. Start the editor using your
   existing startup script (or `python3 tools/level_editor/server.py`).
5. Hard-refresh the editor in your browser (Cmd+Shift+R on macOS).

No production levels, registry, artwork, user progress, export presets, editor
configuration or game settings resources are replaced by this patch.

## Add a decoration

- Open Asset library → Decorations. The library shows the existing object
  artwork plus images in the optional `assets/decorations/` directory, grouped
  by folder. Create the directory when needed, then refresh assets and registry.
- Choose Foreground or Background in the placement selector. Click an asset
  to place it at the scene center, or drag it to a specific location.
- Select several images with their checkboxes and use Place randomly to insert
  several decorations in one undoable edit. Random placement avoids existing
  decoration bounds but intentionally allows overlaps with targets.
- Select a decoration on the canvas or in Inspector → Decorations. Move it,
  resize it (aspect ratio preserved), rotate it, change opacity, move between
  layers, bring forward/send backward within its layer, duplicate or delete.
- Lock a decoration to protect it during the current editor editing session.
  Unlock it from the list/inspector. Locking is an authoring convenience, not
  a saved game property.
- Turn off the Decorations checkbox in the canvas toolbar to temporarily
  show underlying targets. This does not delete decorations or change the
  saved level; Preview always shows the decorations.
- Save and validate the level as usual. Registration is unchanged.

### Layer ordering

From back to front:

1. Original scene background image.
2. Background decorations.
3. Hidden-object targets.
4. Foreground decorations.
5. Gameplay interface and effects.

Decorations do not enter the target tray, found count, progress or rewards.
When a hidden object is found, only the target disappears or fades according
to the existing visual setting. Decorations stay in place during that session.
They are re-created from saved data on replay/level switches, and remain fixed
while replay randomization changes targets' locations.

## Fairness and validation

Foreground decoration alpha is evaluated in scene coordinates, including
rotation, scale and opacity. Transparent image regions allow taps through;
when combined opacity reaches 55%, a tap is considered covered. Background
decorations never block taps. Exact and adaptive selection both respect this
rule. A padded/adaptive selection of a partly covered target must be near an
estimated visible portion; hints point towards a visible sample instead of
the concealed center when possible.

Open Inspector → Quality & statistics to see an estimated percentage of each
target's selectable artwork/hitbox that is still visible. The default warning
threshold is 30%; change it under Editor → Settings. This is an advisory
warning, not a forced cutoff. Save validation rejects a target with no visible
samples in its original position or enabled alternative hiding spot. The
editor also reviews disabled alternative spots for authoring convenience.

The visibility measurement is an approximation: texture alpha masks are
downsampled to at most 384 pixels on their longest edge, and the target is
sampled on a 24 × 24 grid inside its hitbox. The target artwork's alpha is
included when an image can be sampled; otherwise the hitbox is used. Very
thin, transparent or detailed artwork can produce imperfect estimates.
Inspect and play-test on a real phone; don't leave only a tiny visible sliver.

## Workspace layout

- Drag the vertical divider on either side of the canvas to resize that sidebar.
- Hide/Show library and Hide/Show inspector collapse or restore each side
  independently. Hide both to get as much canvas space as possible.
- Focus a divider and use Left/Right arrows to resize in 20-pixel increments,
  or double-click the divider to restore its default width.
- Widths and collapsed states are retained in this browser. Editor Settings
  contains a button to reset both widths and restore both panels.
- On small browser windows (760 px or less), the panels stack below the
  canvas rather than squeezing it; divider-based resizing is desktop-only.
- Existing group order and default-open preferences still work, with new
  decoration groups added. These are editor-only preferences.

## Optional editor configuration

No configuration edit is required. The optional editor config key
`decoration_directories` supplies additional allowed library directories
(default: `["assets/decorations"]`, in addition to the configured object
directories). Keep artwork below the project directory. For a project-wide
visibility advisory default, set `quality.min_visible_fraction` to a number
from 0 to 1 in the editor config. The browser's Settings override takes
priority when provided.

## Level JSON

Existing levels need no migration. Decorations are optional, separate from
`targets`, with a maximum of 80 per level. Example:

```json
"decorations": [
  {
    "id": "decor_leaves_01",
    "position": {"x": 0.48, "y": 0.67},
    "sprite": {
      "path": "res://assets/decorations/garden/leaves.png",
      "width": 240,
      "height": 180
    },
    "rotation_degrees": -12,
    "layer": "foreground",
    "opacity": 1,
    "draw_order": 0
  }
]
```

Use an actual imported image path. Position is normalized, sprite dimensions
are scene pixels, opacity is 0–1, and rotation in degrees is -180 to 180.
Higher draw order appears in front within a layer (ties preserve JSON order).
No hitboxes, alternative slots or target-selection flags are attached to
decorations. The runtime renderer is included in exports; browser editor
files remain under `tools/level_editor/`, excluded by the existing production
export workflow. Decoration images referenced by level JSON must be exported
as game resources.

## Verification commands

From the project root:

```bash
python3 tools/run_tests.py
python3 -m unittest discover -s tools/level_editor/tests
node --test tools/level_editor/tests/*.test.js
```

Manual checks after installation:
1. Place a foreground decoration over half of a target; try covered and
   uncovered regions in Preview and the exported game.
2. Test a transparent hole in the decoration, hints, zoom/pan, replay and
   level switching.
3. Confirm the decoration remains when the target disappears; it does not
   appear in the tray.
4. Try completely concealing a target; validation should reject saving the
   level until its visibility is restored.
5. Drag both sidebar dividers, hide both sidebars and reopen them. Reload the
   browser to check persisted settings. Try the narrow-window stacked layout.
