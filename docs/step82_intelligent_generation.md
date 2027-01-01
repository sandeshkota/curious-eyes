# Curious Eyes — Step 82: Intelligent Level Generation

## Install

This update builds on Step 81 and the golden-star branding update. Commit or
back up your current project, close Godot, and stop the local level editor.
Extract the ZIP into the project root (the directory containing project.godot).
Restart the editor with your existing launcher, or:

```sh
python3 tools/level_editor/server.py
```

Open the local editor and hard-refresh the browser (Cmd+Shift+R on Mac).
No editor_config.json, level JSON, registry, assets, placement zones, player
settings, export presets, or runtime Godot scripts are replaced. All new
functional files are under tools/level_editor, covered by the existing export
exclusion. No Android rebuild is needed merely to use the editor feature.

## 82A — Intelligent placement

Open **Generate level** after selecting a background.

The generator continues to use actual sprite aspect ratios, alpha-derived
hitboxes, saved zone filters, independent seed-driven positions, foreground
concealment, and safe replay alternatives. New authoring controls:

- Scene edge margin — a safe inset from all four background boundaries. It
  intersects saved zones, so both constraints apply to the whole rotated
  sprite/hitbox bounds.
- Target gap — conservative axis-aligned bound separation. Minimum target
  center distance independently limits how close target centers can be.
- Decoration gap — separation between generated props. Non-concealing props
  also avoid targets; a foreground occluder can intentionally cover only its
  assigned target within the requested visibility range.
- Distribution — spread throughout the scene or random valid positions.
  Both use a fresh seed by default; an explicit seed is repeatable.
- Scale pixel settings to background — uses the short edge of each background
  relative to 1080 scene pixels. Size ranges, gaps, and margins scale;
  estimated phone-size and visibility thresholds do not.
- Visual similarity — balanced/random, prefer distinct palettes, or prefer
  similar palettes. The preference uses sampled color, aspect ratio and
  opaque-pixel coverage from available asset masks. It is not semantic AI.

Targets have distinct asset paths; an image used as a target is excluded
from every non-selectable decoration in that scene. Decoration images may
repeat. Original placement never overlaps other original target bounds.
Alternative positions are chosen separately; if needed, two alternative
slots may overlap but the game solver prevents them appearing together.
Generation fails with a useful error if constraints cannot be satisfied.

## 82B/E — Difficulty and reusable presets

Presets concern the **authored scene**. They do not change the player's global
difficulty selection or alter the current level's difficulty metadata.

| Setting | Relaxed exploration | Standard adventure | Expert challenge |
|---|---:|---:|---:|
| Distinct targets | 20 | 20 | 20 |
| Decorations | 6 | 10 | 14 |
| Concealed originals | 1 | 4 | 6 |
| Target longest edge min–max | 120–230 | 90–165 | 70–160 |
| Max rotation | 10° | 30° | 60° |
| Target gap | 18 | 10 | 5 |
| Edge margin | 28 | 12 | 12 |
| Minimum visibility | 85% | 60% | 45% |
| Minimum estimated phone size | 30 px | 24 px | 18 px |
| Alternatives per target | 1 | 3 | 3 |
| Visual similarity | Varied | Balanced | Similar |
| Distribution | Spread | Spread | Random |

Pixel-based size/gap/margin settings in these built-ins are relative to a
1080 px short-edge background. The three groups of form fields can be
expanded/collapsed independently. All values remain editable. Existing
last-used custom settings remain available; new fields receive defaults.

To save your own recipe:
1. Adjust the controls (choose a built-in if desired).
2. Enter a name in **Custom preset name**, click **Save preset**.
3. Select it from the Generation preset dropdown in future editor sessions.
4. Replace or delete only your own named presets (with confirmation).
   Built-ins and project-shared presets cannot be deleted by this control.

Custom presets (up to 30) are saved in this browser's local storage, along
with the previous generator's last-used settings. Seeds are intentionally
not stored in presets. Asset selections and zones are separate, so a preset
works across categories. Use a project config for recipes shared via Git.

## 82C — Detailed quality check

Open **Quality & statistics → Run detailed quality check** on any level.
This decodes its actual artwork, runs the extended visual audit and calls
the existing Godot validator. The report lists:
- Missing or unreadable background, target and decoration files, transparent
  images, and invalid geometry.
- Duplicate IDs, reused target art, repeated target names, and target art also
  used as decorations. Repeated decoration art alone is allowed.
- Out-of-scene original or enabled replay bounds, out-of-scene decorations,
  conservative target overlaps and potential alternate-slot conflicts.
- Fully covered targets, estimated low visible fraction, and undersized
  visible hit areas (including enabled replay spots).
- Godot structural result and phone/visibility metrics.

Use **Inspect** on a row to select the affected object in the existing editor,
or Copy report to retain the details. Existing manually authored levels
can still be saved through the normal validator; quality warnings are not
retroactive changes to gameplay. Generated candidates must pass the new
checks before they can be applied or approved. The batch validator also
rejects original overlaps/out-of-bounds, repeated target art, target art used
as decoration, and out-of-bounds props on the Godot side.

## 82D — Bulk generate

1. Click **Bulk generate** in the editor header (you need not open a level).
2. Select multiple backgrounds, using the name/folder filter. Set variants per
   background (1–10). Default batch limit is 20 candidates, configurable up to
   40 in editor_config.json.
3. Choose a generation preset and target/decoration pools. Filters and the
   selected asset lists work just as for a single level.
4. Press **Generate previews**. Each candidate has a unique proposed level ID,
   name, image dimensions, per-background saved zones, and derived seed.
   Live IDs, registered paths, Bin reservations and retired IDs are skipped.
   If desired, Stop after current level and review the completed candidates.
5. Passing and failed candidates are shown individually. Click a scene
   thumbnail to enlarge the original arrangement. Toggle **Show target
   outlines** in the enlarged preview. Inspect warnings (including potential
   alternate-slot conflicts) and failures.
6. Tick the passing candidates you approve, or click **Approve all passing**.
   Approval starts unchecked and failures cannot be selected.
7. Select **Unregistered drafts** (default) or a destination category (levels
   are registered **disabled**), then click **Save approved levels** and confirm.
   Only approved levels are created. No current scene edits are lost.
8. Open the saved levels in the normal editor, review gameplay, and enable
   them only after you are satisfied.

Batch preview is read-only. Save revalidates all selected candidates and the
latest registry, confirms IDs/paths are still unused, and uses exclusive
new-file creation. It cannot replace existing levels. It writes the category
registry only when explicitly requested, with backups and disabled entries.
Validation/ID conflicts reject the whole approved batch before writing; ordinary
write errors roll back newly created untouched files. A process/power crash
between individual file operations can leave unregistered draft files; it is not
a database transaction. Existing files and player progress are never reset.

Unsaved candidate previews live in memory; closing/reloading the editor
warns before losing them. If the registry changes elsewhere since generation,
refresh the library and generate the batch again. On successful save, the
level tree refreshes. Use the normal Bin/enable functions thereafter.

## Project-level configuration (optional)

Do not replace the existing editor_config.json. Merge the following keys into
your current JSON if you want shared defaults; all are optional.

```json
{
  "generator": {
    "batchLimit": 20,
    "targetCount": 20,
    "decorationCount": 10,
    "concealCount": 4,
    "minSize": 90,
    "maxSize": 165,
    "edgeMargin": 12,
    "spacing": 10,
    "minCenterDistance": 0,
    "decorationSpacing": 4,
    "relativeSize": true,
    "similarity": "balanced",
    "distribution": "spread"
  },
  "generator_presets": [
    {
      "name": "Kitchen calm",
      "settings": {
        "targetCount": 20,
        "decorationCount": 6,
        "concealCount": 1,
        "minSize": 120,
        "maxSize": 230,
        "minimumVisible": 85,
        "concealMin": 5,
        "concealMax": 15,
        "rotation": 10,
        "relativeSize": true,
        "similarity": "varied"
      }
    }
  ]
}
```

The generator config is read at editor startup. The existing browser last-used
settings can override project defaults, so choose a built-in or saved preset
to explicitly change them. Named project presets use default values for
omitted settings and are shown as project presets in the dropdown. Existing
quality.reference_width/reference_play_height/small_target_px and editor
visibility-warning preferences remain supported. No runtime level schema
change or new game config is required.

## Limitations and verification

Image similarity and visibility are estimates rather than scene understanding
or a guarantee that every player will recognize/tap a target. Tight or
incompatible zones, narrow sprites, dense scenes, or transparent decorations
may make requested settings infeasible. Expand the pool/zones, reduce density
or adjust sizes. The planner has bounded searches, and the actual Godot
validator is the final structural gate. Visually inspect the original and
replay arrangements and play on a phone before publishing.

Automated tests completed:
- All Godot regression suites: 1,525/1,525 assertions, 36/36 suites, zero script errors.
- Editor JavaScript: 58/58 tests, including all three presets and 20-target generation.
- Editor Python: 66/66 tests, including collision/rollback, read-only preview,
  actual Node generation for two fixture backgrounds, HTTP validation,
  actual Godot replay preview, selective draft save and disabled registration.

The installed Chromium wrapper had no browser binary. Browser UI interaction
could not be executed in this environment; the new JavaScript was syntax
checked, the pure generator tested, and the endpoint workflow exercised
through HTTP in a separate fixture project. Please do the manual browser
checks above after installing. No production content was generated.

Run on your Mac:

```sh
python3 tools/run_tests.py
node --test tools/level_editor/tests/*.test.js
python3 -m unittest discover -s tools/level_editor/tests
python3 tools/level_editor/server.py --check-exports
```

The real-Godot batch integration test uses a temporary frozen-fixture project
and is skipped if Godot or Node are not installed. It never saves levels into
your actual project. The export check retains the established editor-only
exclusion; if your actual preset does not have it, run
`python3 tools/level_editor/server.py --configure-exports` with Godot closed.
