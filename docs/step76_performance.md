# Step 76 — Mobile performance and asset optimization

## Installation

1. Commit or back up your current Curious Eyes project. Close Godot and stop
   the browser-based level editor while replacing scripts.
2. Extract the patch ZIP at the directory containing `project.godot`.
3. Reopen Godot and allow imports to finish. Run the regression suite.
4. Generate prepared artwork previews from **your current assets** using the
   commands below. The fallback works without this optional generation step.

The patch does not replace production level JSON, registry, original artwork,
existing preference or progress files, export presets, launcher, game_config
or editor configuration. It includes one small **regression fixture**
thumbnail under tools/level_editor/test_fixtures, not a production scene.

## A–D: Runtime performance

- Explore Worlds and the older Explore Levels screen share a lazy preview
  scheduler. Small tile thumbnails are requested only for visible/near-visible
  controls (including horizontal and vertical clipping); offscreen UI
  references are released. Scroll/layout changes wake the scheduler, with a
  default maximum of two preview requests per frame.
- A prepared 384-pixel longest-edge thumbnail is used if available. Home uses
  a 768-pixel longest-edge image over the existing low-opacity background.
  Aspect ratio and transparency are kept. If no prepared thumbnail is
  available, the original imported texture is loaded and downsampled on
  demand. Large first-time fallbacks can still cause a short hitch;
  preparing previews prevents that work during browsing.
- Small thumbnails share an LRU cache, by default 32 entries / approximately
  12 MiB (RGBA estimate). The cap covers cache-owned references only; previews
  still displayed on the screen may retain their own references. Missing
  images show the existing tile/card fallback instead of breaking navigation.
- Full gameplay textures are still loaded when a level is opened. A temporary
  bounded level-load batch retains validated textures across validation,
  randomized placement checks, target rendering and tray creation. The tray
  and sprite use the same texture resource. Successful and failed loads
  release batch references. No full-size persistent gameplay cache is added.
- Sequential unlock states are calculated once per world row, not by
  repeatedly copying the level list for each card. The unlock rules and
  progress format are unchanged.
- Android/iOS use a configurable 60 FPS maximum to avoid unnecessary frames
  on high-refresh phones. Existing lower limits are preserved. Desktop/Web
  remain unchanged. This does not force a device to achieve 60 FPS.

### Configuration

New independent resource: `resources/performance_config.tres`. Open it in
the Godot Inspector; defaults are inherited from its script.

| Property | Default |
|---|---:|
| tile_preview_edge | 384 px |
| home_preview_edge | 768 px |
| preview_cache_entries | 32 |
| preview_cache_mb | 12 MiB |
| previews_per_frame | 2 |
| preview_overscan | 48 logical units |
| level_batch_mb | 48 MiB estimated |
| mobile_max_fps | 60 (0 disables the extra cap) |
| diagnostics_enabled | true |

Regenerate prepared previews whenever preview size or source art changes.
Existing gameplay drawings, hitboxes, zoom, positioning and comfort options
are not resized or changed.

## Offline asset pipeline

Python 3.10+ and Pillow are only needed to audit, make previews or prepare
optional compression settings; no Python dependency is shipped in the game.
Install the optional dependency in a small local environment once:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r tools/performance/requirements.txt
```

Run these from the project root:

```bash
# Produce detailed inventory (source sizes, dimensions, alpha, duplicate
# hashes, known imported sizes and estimated four-byte/pixel cost).
python3 tools/asset_pipeline.py audit --json build/asset_audit.json

# Generate small previews from all backgrounds, plus a larger Home preview.
python3 tools/asset_pipeline.py previews
```

The generator creates `assets/previews/backgrounds/...png.384.webp` etc.,
mirroring source-relative subfolders and keeping the full source filename
including extension, so same-name PNG/WebP/JPEG files cannot collide. It adds
a larger variant only for the Home path and first registry fallback. If
custom Home art has not been prepared, runtime fallback remains safe.
Generation is incremental (source SHA, edge, quality and modification time).
Use `--force` to regenerate or `--quality 92` to change preview quality.
Original artwork is never changed, renamed or removed.

Reopen Godot to import new previews and commit the generated preview images
and their .import sidecars if using the existing GitHub builds. Do not commit
the .venv, Godot cache, or build output. When adding/replacing artwork later,
run `previews` again. No level-editor folder settings changes are needed.

### Optional high-quality background import compression

```bash
# Read-only plan:
python3 tools/asset_pipeline.py imports

# Optional: apply only to opaque PNG/JPEG/WebP backgrounds on existing
# standard import mode. Close Godot before applying, then reimport.
python3 tools/asset_pipeline.py imports --quality 0.90 --apply
```

This changes existing Godot texture .import settings to lossy compression
at quality 0.90; originals are retained, and backups of changed sidecars go
under .godot/step76_backups. Alpha-bearing artwork, objects, UI, custom VRAM
modes and authored resolutions are left intact. Higher quality (up to 1.0)
is supported. Review the results on zoomed scenes before committing.
Lossy file compression can reduce PCK/APK download size; it does **not**
guarantee a corresponding GPU-memory reduction. We do not automatically
resize gameplay backgrounds or sprites because changing their actual
dimensions/aspect ratio could break the strict level validator or natural
sprite size. The audit flags oversized images for manual review.

## E: Web and Android exports

Existing CI and export presets remain in place. Add conservative exclusions
and keep dynamically loaded JSON files in the export with:

```bash
python3 tools/asset_pipeline.py configure-exports
python3 tools/asset_pipeline.py configure-exports --apply
```

This backs up and patches only top-level include/exclude filters in your
existing presets (both Android and Web). It excludes tests, tools, docs,
build outputs, editor/Bin files and the offline preview manifest. It does
not change platform options, signing, identifiers, versioning or export
paths. Keep both presets on Export all resources to include the path-based
art and JSON references. Commit your updated presets after review.

To review unused raster assets (literal reference scan):

```bash
python3 tools/asset_pipeline.py prune-plan
```

Optional isolated build for a smaller distribution:

```bash
# Use a fresh output filename/directory. This is only the game data pack,
# so it does not need a Web export template.
python3 tools/asset_pipeline.py export --preset Web \
  --output build/performance/CuriousEyes.pck --pack-only --prune-unused
```

For a full staged Web or Android build, remove --pack-only and choose
a new output path with the correct platform extension. Android export
requires the existing SDK, templates and signing environment. Staging
leaves the source project and existing CI untouched and **does not copy
export_credentials.cfg**; use your current GitHub signing variables or
the ordinary Godot export workflow. --debug selects a debug export.
GODOT_BIN can point to a custom Godot executable. The staged project imports
and validates enabled levels before exporting. Temporary staging needs
disk space; for routine low-storage Mac development use the normal CI workflow.

--prune-unused is opt-in, never used by configure-exports: it removes only
apparently unused raster backgrounds/objects/previews from the temporary
build tree, retaining literal paths in runtime scripts, scenes, resources,
all authored level JSON (including disabled/unregistered files), and UID
references. Dynamic string-built paths may evade a literal scan. Review
the prune plan and playtest the resulting export; omit the flag if you
have custom dynamic asset lookups. Binary resources cause the optional
prune scan to fail closed. No source asset is deleted. Repeat for each
new build so old exclude lists cannot hide newly used artwork.

## F–G: Diagnostics

Settings → Performance details. Expand the panel and tap Refresh report.
It displays current FPS/platform/rendering method, engine static memory,
render texture memory (if reported by this platform), bounded preview cache
statistics, initial Home setup time and last/average navigation, level load,
world list and preview timings. Clear preview cache releases cached
thumbnail references; it does not erase progress or delete files. The
report is local, on-demand, in memory, and is never sent or saved. Engine
counters are not OS-level memory/battery measurements; FPS is a snapshot at
the current screen and load times do not include all native launch overhead.

## H: Testing

```bash
python3 tools/run_tests.py
python3 tools/run_tests.py --suite performance
python3 -m unittest discover -s tools/performance/tests -v
python3 -m unittest discover -s tools/level_editor/tests -v
node --test tools/level_editor/tests/*.test.js
```

The Godot regression runner uses frozen art and level fixtures, including
a tiny prepared thumbnail, rather than your production previews or saves.
Check the latest production levels separately in the editor's Check library.

Manual device checks:
- Open a large world with 20+ levels, scroll vertically and horizontally.
  Thumbnails should appear progressively; no blank tile should remain after
  scrolling stops if its source is valid.
- Open, zoom, pan and complete a level; repeat across worlds. Compare
  tap hitboxes, progress, hint, replay, session resume and difficulty.
- Toggle dark/light appearance and comfort settings; home/art remains clear.
- Inspect Performance details after navigating repeatedly; cached preview
  entries/bytes should be bounded. Use Refresh report and Clear preview cache.
- Build new Android and Web artifacts with your existing CI and check an
  actual lower-end phone. Measure startup, FPS, OS memory, install size,
  heat and battery separately. Inspect camera cutout and safe margins.
- Optional compression/pruning: compare pack/APK sizes and inspect artwork
  when zoomed. Roll back .import / export preset changes from Git or backups
  if necessary.

Desktop/headless results are not guarantees of real Android FPS or memory.

## Verification performed for this patch

- Godot 4.8 headless: 29/29 suites, 1,266/1,266 assertions; the final
  browser/settings/performance targeted rerun passed 173/173 assertions.
- New offline pipeline: 8/8 tests; existing editor Python: 38/38;
  existing editor JavaScript: 25/25.
- A real Web PCK was exported from the available snapshot, both with and
  without optional asset pruning. Unpruned: 8,835,988 bytes; pruned:
  5,925,144 bytes (about 33% smaller). All five level/registry JSON files
  were present, development files were not stored, and the pruned pack
  booted to Home independently of the source project.
- A separate temporary import run on Garden's opaque background reduced
  its imported file from 2,363,726 to 512,710 bytes at 0.90 quality;
  all four registered levels still validated. No production image was
  modified. Visual quality at maximum zoom must still be checked on device.

These are sample results from the Step 75 snapshot, not benchmarks of
your latest local levels, full APK, iOS, or actual mobile GPU/OS memory.
