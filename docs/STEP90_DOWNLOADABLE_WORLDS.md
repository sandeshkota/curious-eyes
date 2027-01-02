# Curious Eyes — Step 90: downloadable worlds

## Apply the game patch

1. Commit/backup your current working tree. Close Godot and stop the level editor.
2. Extract the game update archive **into the game project root** (merge directories).
   It deliberately does not replace project.godot, export_presets.cfg, authored level
   registries, images, release versions, signing configuration, or CI workflows.
3. Open Godot once so new scripts/resources are imported. Run:
   `python3 tools/run_tests.py`
   and `python3 -m unittest discover -s tools/content_tests -v`.
4. Use the existing Prepare and Start Editor launcher (Pillow is required for packaging)
   or restart the editor server with its existing Python environment. Refresh the browser.

## Initialize the separate content repository

The initial content archive contains an empty, valid catalog (no fake/sample worlds
added to the live game), .nojekyll and a README. Extract it into your
sandeshkota/curious-eyes-content checkout, NOT into the game project.
Commit and push it, then check:

https://sandeshkota.github.io/curious-eyes-content/catalog.json

The game already references this exact URL in scripts/core/content_config.gd.
Open resources/content_config.tres in Godot to change the URL or other limits.
No real GitHub commit or deployment was performed by this patch.

## Publish your first downloadable world

- In the existing editor create a new category (or use Edit world).
- Choose Distribution = Downloadable world. Save. Register at least one enabled
  level with a unique stable category and level ID. Keep at least one other
  enabled bundled starter world for Android.
- Save all level changes. Click **Generate content packages** above the level list.
  The editor validates every enabled level in every enabled downloadable world,
  packs its referenced background, target sprites and decoration images, creates
  the manifest, and writes the complete catalog to build/content-publish.
- Copy the **contents** of build/content-publish to your content checkout.
  Commit and push. Wait for GitHub Pages to deploy. Do not move the game source
  or editor files into the content repo.
- In a Step 90 Android or desktop build, go to Explore Worlds → Refresh worlds.
  Existing games already installed before Step 90 need a one-time new build.
  If the new world still appears bundled in an editor run, use a NEW downloadable
  category not present in that test build, or test the staged Android build.
  The game deliberately prefers its own bundled level IDs over remote duplicates.
- Tap a not-yet-downloaded tile to download one level, or use Download/update
  on a world to fetch missing or changed levels sequentially. Confirm the
  displayed size. Cancel stops the current request and the queue; successfully
  installed earlier levels remain.
- Turn internet off, reopen Explore, and play a downloaded level.
- Change an authored level and publish again. The ZIP's content hash changes;
  unaffected packages are reused. Refresh shows an update. Old installations
  are playable until a new one verifies and commits.
- Settings → Storage & downloads: disable online requests, remove a world
  or remove all downloaded packages (including previous revisions).
  Completion data, unlocks and rewards stay in the normal progress save.
  A revision change can restart an unfinished session; the confirmation warns
  about that. Downloading an identical revision preserves its fingerprint.

## Optional Terminal workflow

From the game root (Python 3.10+, Pillow, Godot installed/imported):

```sh
python3 tools/content_publish.py
# output: build/content-publish
# Or use the supplied Generate Content.command launcher.
```

To send packages directly to a separate local clone (after setting its distribution flags):

```sh
python3 tools/content_publish.py --output "$HOME/curious-eyes-content"
cd "$HOME/curious-eyes-content"
git status
git add .
git commit -m "Publish Curious Eyes worlds"
git push
```

Choose your real checkout path. If necessary:
`git clone https://github.com/sandeshkota/curious-eyes-content.git "$HOME/curious-eyes-content"`.
The editor never pushes Git commits or embeds access tokens. Publishing always
regenerates the complete catalog, not merely the currently selected world;
disabled or deleted worlds disappear on the next successful catalog refresh.
Old immutable packages remain on the content repository until you intentionally
retire them. Do not reuse IDs for unrelated levels.

## Android / web exports

For release builds use the Step 88 `tools/release.py` workflow; it now uses
separate staging copies for Web and Android, enables Android INTERNET permission
and excludes downloadable categories from the Android registry. Remote-only
referenced raster art and generated previews are removed from that disposable
Android copy; assets referenced by any remaining source resource (including
tutorial or shared art) are preserved. At least one bundled enabled level
must remain. Source level JSON and original art are not rewritten.

The existing `tools/asset_pipeline.py export` staged export also recognizes
Android presets and performs the same filtering/permission setup. Check
`python3 tools/asset_pipeline.py --help` for options. A direct Godot editor
export or an older CI job that directly calls godot --export-release does not
perform remote-only asset pruning; enable Android INTERNET in the preset and
use the staged workflow for the smaller app. No user's preset is overwritten.

The Web build retains all authored bundled levels and does NOT fetch/download
remote content yet. Previously built Android versions also retain their
bundled worlds; collisions with catalog entries are skipped. Daily challenges
use bundled content only for predictable offline behavior.

## Format and safety

Catalog schema/protocol 1. Only approved HTTPS base URL, relative package URLs
derived from validated category ID, level ID and lowercase SHA-256 digest;
no redirects. Catalog limit 1 MiB. Packages use ordinary ZIP_STORED with strict
entry names, one level.json + only required content-addressed PNG files.
No ZIP extraction library path traversal, script/PCK/resource loading, ZIP64,
compression bombs, symlink creation or arbitrary remote filenames. JSON and
PNG bounds checked before decoding, images max 4096px per edge and 8MP; author
source PNG/WebP/JPEG supported (SVG must be rasterized for downloadable packages).
Thumbnail previews are small optional PNGs inline in the catalog, budget capped.
A package is installed only after archive length, SHA-256, dependency, level
schema, asset hashes and texture checks. A ready marker and atomically replaced
installation index ensure incomplete downloads cannot appear playable. Previous
committed revisions are retained, and the preceding verified revision may
recover an installation damaged after update. Cache is independent of progress.

Defaults: online content enabled, checks when Explore opens (at most every
24 hours; manual refresh always available), 32 MiB/package, 512 MiB total
storage budget, 2 retries after first failed HTTP attempt, 1 download at a
time. Configure in resources/content_config.tres. All transfers are manual;
there are no background automatic content downloads/updates. A Wi-Fi-only
policy is not implemented because Godot's cross-platform networking does not
reliably identify metered vs. unmetered connections; users see the size and
can cancel/turn online downloads off. The application uses no login, analytics
or server-side telemetry. Existing offline access codes only hide a world
inside the game; public GitHub-hosted package files and hashes are NOT private.

## Testing

- Initial complete Godot regression: 43 suites, 1,935 assertions, zero failures.
- Download integration uses a real deterministic ZIP with sample background
  and objects, simulated HTTP result, schema/hash/path rejection, offline
  restart, gameplay and progress-preserving removal.
- Python content publishing tests cover deterministic packages, revision reuse,
  missing source, limits, and removal of only remote-exclusive art.
- Desktop/headless fixture tests and staged pack-only export were performed.
  Signed APK/AAB, actual GitHub Pages HTTPS downloads and device storage
  behavior still need the user's CI and Android-device smoke test.
