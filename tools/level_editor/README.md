# Curious Eyes — Step 66 / 66B: Level Editor

A local development tool for creating levels in the current Godot JSON format.
It is not a game screen or a hosted service. Python 3.10+ and Godot 4.8 are
required. No pip/npm installation is needed.

## Install and start

1. Close Godot or stop the running game before replacing/adding files.
2. Extract the ZIP **into your existing Curious Eyes project root** (the
   directory containing `project.godot`). It adds only `tools/level_editor/`.
3. From the project root:

   ```bash
   python3 tools/level_editor/server.py
   ```

4. Open **http://localhost:8765** in your desktop browser. The server runs only
   on your computer. Stop it with Ctrl+C.

If the port is already in use, run
`python3 tools/level_editor/server.py --port 8766` and open the displayed URL.

Godot is found via the editor configuration, GODOT_BIN, godot/godot4 on PATH, or
the usual Mac application path. If validation reports missing imported textures,
open the project once in Godot and let it import the assets, or from the root run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --editor --import
```

## Create a level

- Click **New**. Set the ID, name, number, difficulty and category in Level details.
  An ID becomes immutable after first save; use Duplicate level to create a copy.
- Pick a background from the library. A new level uses the image's native
  dimensions. Changing a background with a different aspect ratio keeps target
  centers normalized and retains sprite/hitbox sizes; inspect and adjust them.
- Select **Objects**, drag an image to the scene or click it to add it at the
  center. Drag targets to position them. The bottom-right selection handle
  scales the sprite and hitbox proportionally. The inspector can also position,
  scale, rename, duplicate, delete, replace the sprite, and order targets.
- Choose **circle**, **rectangle**, **ellipse** or **polygon** under Hitbox.
  Toggle **Edit shape on canvas** to drag the green shape handle or polygon
  vertices. For a new polygon, choose Draw outline, click vertices around
  the object in order, and Finish outline. Don't cross the edges.
- **Auto-fit visible pixels** computes a suggestion using sprite alpha.
  Rectangle and ellipse/circle remain centered; polygon uses a convex hull
  of visible pixels, so manually outline concave objects for more precise taps.
- Use the mouse wheel or zoom buttons; hold Space and drag or use middle-button
  drag to pan. Fit scene resets the view. Undo/Redo work for committed level
  edits (Cmd/Ctrl+Z, Shift+Cmd/Ctrl+Z). Delete removes a selected target
  or a selected polygon vertex (minimum three).
- **Preview** hides editor overlays. Tap objects to make them disappear.
  Reset restarts preview; Edit restores all objects. This checks exact geometry
  and nearest-center overlap selection, not Godot's adaptive touch tolerance,
  animation, mobile layout, hints or saved game progress. Test those in Godot.
- **Validate** uses the existing GDScript LevelValidator. Twenty objects is a
  suggested configurable count, not a new schema rule. The optional per-level
  hint count uses the existing 0–20 range, with blank using the game's default.
- **Save level** validates before atomically writing JSON. Saving an existing
  file makes a backup, refuses externally modified files, and retains unknown
  JSON properties. It does not register a level automatically.
- **Register** becomes available after save. Choose an existing category and
  whether the level is enabled. Confirm to append the level to the registry.
  Once registered, the toolbar shows **Move level** instead of Register. Select
  a different category and confirm the move. The entry is transferred atomically
  to the end of the destination; level ID, file and enabled state are unchanged.
  Existing categories are editable in the registry separately for category creation
  or reordering. Moving a published level may change category completion and
  sequential unlocking; earned level completion remains keyed by level ID.
- Import added art in Godot before validating or running. Use Refresh assets &
  registry to list newly added images or externally updated registry entries.
  Reopen an existing level after changing it outside the editor.

The editor does not update player progress, settings, achievements or rewards.
Backups are under `.godot/level_editor/backups/`; copy them elsewhere if you
need them before deleting Godot's cache. Keep project content in Git.

## Editor organization (Step 66B)

- **Categories & levels** shows every registry category in configurable display order,
  including empty and disabled categories. Unregistered saved level files appear
  separately. Click a level to open it. Missing or mismatched files are shown
  but cannot be opened.
- The Backgrounds and Objects tabs independently group images by their folder
  structure relative to the configured asset directories. Nested folders are
  collapsible; direct images are in Root files. Search reveals matching folders.
- Level details, Scene & background, Hints, Targets, Selected target, Sprite
  and Hitbox are individually collapsible. All sections start collapsed unless
  you configure their defaults in the editor Settings tab. Temporary disclosure
  choices are preserved when selecting targets or editing values.
- Select **Scene**, **Portrait** (9:16), or **Landscape** (16:9) in the View menu.
  These are editor-only viewport frames: the scene is fitted without stretching
  or cropping by default, and its native coordinates and dimensions do not change.
  Zoom and pan work inside the chosen viewport. This is not a simulation of the
  game's actual top bar, tray or adaptive input behavior.
- Optional setting: add `"default_orientation": "portrait"` to the existing
  editor_config.json (valid values: scene, portrait, landscape). If omitted,
  the editor opens in Scene mode. It applies on restart; changing the View
  menu does not write config or level files.

## Configuration

Edit `tools/level_editor/editor_config.json` and restart the server:

| Field | Purpose |
| --- | --- |
| port | Local browser port |
| background_directories | Project-relative folders containing background art |
| object_directories | Project-relative folders containing object art |
| default_scene_size | New scene dimensions until background selected |
| default_sprite_size | Maximum dimension for newly added sprites (native pixels) |
| expected_target_count | Suggested quantity; does not block saving |
| default_hint_limit | null for game default, or integer 0–20 |
| difficulties | Options in the editor; existing values remain supported |
| default_orientation (optional) | Scene, portrait, or landscape editor viewport — lowercase |
| godot_executable | Optional absolute path to a Godot executable |
| validation_timeout_seconds | Maximum time for each headless validation |

The editor supports PNG, JPEG, WebP and SVG assets from the configured directories.
For best transparency and predictable game import, use PNG/WebP objects.

## Export protection (important)

The entire editor directory contains a **.gdignore** file. Godot ignores it as
a resource directory. The server also automatically adds this exclusion to
**every existing export preset**, including Web and Android:

```
tools/level_editor/*
```

It preserves all existing preset settings (including include filters and signing
configuration); only the exclude filter is changed. A backup is kept under
`.godot/level_editor/backups/`. No replacement export_presets.cfg is included
in the ZIP. Review the exclusion in Git diff and commit it so CI inherits it.

After adding a new export preset, or before running CI exports:

```bash
python3 tools/level_editor/server.py --configure-exports
python3 tools/level_editor/server.py --check-exports
```

The second command returns nonzero if existing presets lack the exclusion or
there are no configured presets. It does not modify the file. The first
command is idempotent. Run it **before** exporting or enforce the check in your
existing GitHub Actions workflow before the Godot export step. Restart the Godot
editor if you changed presets while its Export dialog was open.

The game continues to export normal level files and assets using its existing
export settings. This change does not alter those settings.

## Tests

From the project root:

```bash
python3 -m unittest discover -s tools/level_editor/tests -v
# Optional: needs Node.js 18+ (not needed to run the editor)
node --test tools/level_editor/tests/*.test.js
# Existing gameplay/manager test suite
python3 tools/run_tests.py
```

The Python tests use temporary files except for read-only validation of existing
levels with real Godot. The real-Godot test expects assets already imported.
The JavaScript tests cover coordinate conversions, proportional dimensions,
shape geometry, alpha fitting, and exact tap selection.

Before committing, manually open The Garden, create a temporary duplicate,
add/drag/resize a sprite, try all shapes, preview it, undo/redo, save and
register a trial level, and play it in Godot. Remove the trial level and its
registry entry afterward if not needed. Confirm both exports behave normally.

## Recoverable level deletion (Step 70)

For a saved level without pending edits, use **Move to Bin** in Level details
and confirm. The level is removed from the game's registry and normal level
files. Expand **Bin (editor only)** in Categories & levels to restore the
level to its original category (with its saved order and enabled status),
another category, or Unregistered. **Delete permanently** requires typing the
exact level ID. Shared art, player progress, existing backups and Git history
are preserved. Permanently deleted IDs are retired to avoid accidental reuse.

Keep `tools/level_editor/bin/` and `tools/level_editor/retired_level_ids.json`
in your project backups if present. Both are editor-only files, covered by
the editor's existing export exclusion. See `docs/step70_audio_and_bin.md`
for further details.

## Difficulty profiles (Step 71)
New levels default to Explorer; an optional editor_config.json
`default_difficulty` field may change that. Choose Relaxed, Explorer, Expert or
a legacy difficulty in Level details. The editor reads the configured Godot
resource `resources/difficulty_profiles.tres` so profile recommendations and
hint defaults stay in sync. The recommended object counts are advisory, and
legacy labels preserve the original game settings. Blank fields in the Hints
and Adaptive touch overrides groups inherit the selected profile. See
`docs/step71_72_difficulty_and_sessions.md` for the complete schema, session
recovery behavior and test instructions.

## Step 73 replay randomization
Use **Replay randomization** in level metadata to choose a distinct object pool
size for each game. Select a target and use **Alternative hiding spots** to add
approved locations, scale and rotation. **Preview → New arrangement** runs the
same safe layout generator used by the game. See
[Step 73 installation and authoring guide](../../docs/step73_replay_and_launcher.md).

## Step 74 editor productivity and quality checks

Use **Duplicate on canvas**, action-aware undo/redo, **Suggest best shape**,
**Suggest all hitboxes**, **Quality & statistics**, the randomized-layout
**Stress test**, and **Check library**. See
[Step 74 installation, configuration and verification](../../docs/step74_editor_productivity.md).


## Editor authoring update — rotation, categories, panel preferences, random placement

- **Rotate:** select a placed object on the canvas or in Targets. The lower
  canvas toolbar exposes left/right 15° controls, a precise angle in degrees
  (-180 to 180), and reset to 0°. The Selected target panel also exposes the
  angle. The sprite, hitbox, shape-edit handles, polygon vertices, quality
  bounds and preview rotate together about the target center. Undo/Redo
  includes rotation. Existing targets without `rotation_degrees` remain
  unrotated. Replay slot 1 uses the authored angle; alternative slots retain
  their own absolute angles. A newly added alternative starts at the current
  original angle.
- **New category:** expand Categories & levels and choose + New category.
  Enter the name, unique ID (generated from name, editable), optional
  description and whether it is enabled. An empty category is added to the
  registry; existing levels are untouched. Register or move saved levels as
  usual. Duplicate/reserved IDs are rejected. The server checks the registry
  version, validates it with Godot, backs up the old registry, and saves
  atomically. If the registry changed elsewhere, refresh before retrying.
- **Settings tab:** all editor disclosure sections initially start closed.
  Independently choose which sections start open, reorder the left sidebar
  and right inspector using arrows, choose nested group defaults, and sort
  category/folder displays. Apply settings immediately; Reset defaults restores
  collapsed sections and standard order after Apply. These preferences are
  stored in localStorage for this browser and editor origin (host/port), not in
  game preferences, editor_config.json, or the level registry. Display ordering
  never changes game progression order. Opening or closing an individual
  section during a session does not change saved defaults. Searching assets
  explicitly reveals matching folders.
- **Place randomly:** set a background first. Expand Asset library → Objects.
  Tick any object cards (single or multiple), optionally select all matching
  the current search, and choose Place randomly. Selected assets are retained
  across folder and search changes. Each image receives a unique target ID,
  the configured default sprite size and auto-fitted hitbox. The bounded
  placement search avoids existing original sprite/hitbox bounds, keeps
  everything inside the scene, and either adds the whole batch or nothing.
  Successful placement clears the selection; Undo removes the whole batch.
  You can then move, resize or rotate targets individually and Save level.
  The search is heuristic: a very crowded scene can fail even if a more
  elaborate packing is possible. It does not turn on replay randomization.

The editor-only implementation remains under `tools/level_editor/` and is
excluded from the game export by the existing exclude filter. The only runtime
changes are original target rotation validation/materialization and its node
transform. No existing registry, levels, artwork, editor config, project
settings or export presets are replaced by this update.

Tests:
```sh
node --test tools/level_editor/tests/*.test.js
python3 -m unittest discover -s tools/level_editor/tests -v
python3 tools/run_tests.py
```

## Step 91 — Publishing dashboard

The Publishing tab prepares and reviews downloadable world releases against a
separate local content checkout. It uses the Step 90 data-only package format,
creates reviewed Git commits and can push them explicitly to the selected
content branch. A history rollback is a new release, never a reset of source
files. See [the complete publishing guide](../../docs/STEP91_CONTENT_PUBLISHING_DASHBOARD.md)
for connection, release, rollback, test and recovery instructions. The
Generate Content launcher and CLI still work for manual packaging.
