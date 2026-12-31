# Step 73 — Replay randomization, global difficulty and Android branding

## Install

1. Commit or back up your working Step 72 project. Close Godot and stop the local editor server.
2. Extract the Step 73 ZIP into the project root (where `project.godot` is).
   Replace only the included files. No live levels, registry, save data, signing configuration, or existing export preset are replaced.
3. Open the project in Godot and wait for the asset import to finish.
4. Run `python3 tools/run_tests.py` from the project root.
5. See the Android steps below before rebuilding your APK.

## Difficulty in Settings

The player now selects difficulty in Settings → Gameplay → Difficulty. The
category and level list no longer filter by authored difficulty or show it
on level cards.

| Mode | Hints per game | Minimum adaptive touch target (screen px) | Maximum padding (screen px) |
| --- | ---: | ---: | ---: |
| Original | Authored level/defaults | Authored level/defaults | Authored level/defaults |
| Relaxed | 5 | 64 | 32 |
| Explorer | 3 | 48 | 24 |
| Expert | 1 | 40 | 16 |

Original is the migration-safe default. Explicit modes use the profiles in
`resources/difficulty_profiles.tres` and replace level-specific hint/touch
overrides. They do not gate categories, add timers, change the selected
object count, or introduce wrong-tap penalties. The player's separate
touch-assistance preference and globally enabled/disabled hints still apply.
The tutorial retains its designed rules.

Difficulty persists in the existing preferences file; restoring default
settings returns to Original. Existing unfinished games retain their saved
mode, including pre-Step-73 saves, which are Original. Replay or a confirmed
restart uses the current Settings selection.

## Optional randomized levels

Existing levels remain unchanged until randomization is enabled. The editor
has a **Replay randomization** group. To author a randomized level:

1. Select or duplicate a level. Open Replay randomization and enable it.
2. Set Objects per game; leave blank to use every target.
   For example, author 24 distinct objects and choose 20.
3. Select an object. In **Alternative hiding spots**, choose **Add spot on canvas**
   and click a valid spot. The original position is always a candidate.
   Expand individual spots to edit their position, scale and rotation.
   Ghost sprites and numbered markers show alternative placements of the selected object.
4. Choose **Preview** to generate a playable layout using Godot's actual solver.
   Tap to find objects, Reset to repeat this arrangement, or New arrangement to
   generate another. No progress/rewards are recorded in the editor.
5. Validate, save and register normally. If validation fails, adjust positions,
   scales or selected count; do not disable validation.

Only authored positions are selected. The solver checks the scene boundaries
and conservatively rejects intersecting rectangles that enclose each sprite
and hitbox at the selected size and angle. This is deliberately stricter than
pixel-level overlap and does not examine the content of background art:
the author still decides whether a spot is visually suitable. It searches
a bounded number of candidates, and can reuse the previous valid layout if
no different layout is found within that budget. It never deliberately creates
an overlapping or off-scene arrangement. More alternative spots improve variety.
A maximum of 100 objects per randomized pool and 15 alternative slots per object
keeps the search bounded. Replay avoids an identical arrangement within the
same game screen when possible; across separate launches random selection can
coincidentally repeat. Rotation is limited to ±180° and scale to 0.5–2.

The registry, categories, Bin, rewards, and legacy levels require no migration.
Pause/resume stores the exact selected IDs/slot numbers, discoveries, hints,
zoom, and effective difficulty. An edit to the saved level JSON or its
effective profile can invalidate an unfinished session (as before). Completed
progress and earned rewards are not discarded.

### Try the optional demo

Copy the included example into the levels folder without modifying the original:

```sh
cp tools/level_editor/examples/randomized_garden.json levels/level_randomized_demo.json
python3 tools/level_editor/server.py
```

Open the editor, expand Unregistered and select Garden — Replay demo. It
contains four objects, three chosen per game, each with two alternative spots.
Preview and choose New arrangement a few times. Register it in the category of
your choice only if you want it in the published game. The example itself is
under the editor-only directory and not exported.

### JSON format

An optional top-level property:

```json
"randomization": {"enabled": true, "target_count": 20}
```

An optional property on each existing target:

```json
"placements": [
  {"position": {"x": 0.32, "y": 0.58}, "scale": 0.9, "rotation_degrees": -15},
  {"position": {"x": 0.71, "y": 0.28}, "scale": 1.0, "rotation_degrees": 30}
]
```

Positions are normalized fractions of the scene's width and height.
Omitting size and angle uses 1 and 0. Original position always uses 1 and 0.
No changes to the JSON schema version or base target structure.

## Android launcher icon

The original Godot robot icon is replaced by an original Curious Eyes
eye-and-magnifier design in the root `icon.svg`. The four PNGs under
`assets/ui/icons/` cover the legacy Android launcher and adaptive foreground,
background and monochrome layers. The app name and package ID are unchanged.

The supplied project snapshot only had a Web preset; rather than overwrite
your actual Android signing/export preferences, configure the assets on your Mac:

1. Close Godot (avoid an open export dialog overwriting the config).
2. From the project root:

```sh
python3 tools/level_editor/server.py --configure-exports
python3 tools/configure_android_icons.py
```

The first command ensures editor files remain excluded from export. The second
updates only the four launcher icon keys in every Android preset, saves a local
backup of the existing export config under `.godot/launcher_icons/`, and is
safe to run again. If it reports no Android preset, add Android in Godot's
Project → Export dialog, close Godot, and rerun both commands. Alternatively,
set the four icon images manually in the Android preset's Launcher Icons section.

Open Godot, export/rebuild the APK (or commit your icon/export preset changes and
run your existing GitHub Actions Android workflow). Install the rebuilt APK.
The launcher may cache the previous icon; test installation on an actual
device and refresh the launcher if necessary. No actual Android APK was built
as part of this patch.

## Verification

- `python3 tools/run_tests.py`
- `python3 -m unittest discover -s tools/level_editor/tests`
- `node --test tools/level_editor/tests/*.test.js`

Manual checks on your device:
- Change difficulty in Settings, open a new game, verify the hint count.
- Pause a randomized level after finding an object. Save & exit and Resume;
  the arrangement and discoveries must match, even after changing global difficulty.
- Restart and confirm that a different safe arrangement and new preference apply.
- Verify editor preview, alternate slots, and no overlap at different zooms.
- Check the new Android launcher icon on the home screen and in the app drawer.
