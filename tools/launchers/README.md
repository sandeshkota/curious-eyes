# Curious Eyes: local startup and release preparation

Extract the launcher update into the folder containing `project.godot`. It
adds new files under `tools/`; no project, level, registry, asset or export
configuration file is replaced during installation. Close the Godot GUI,
save your editor changes, and stop any other running level editor before
using launchers that import or prepare assets.

## First use on macOS

From the project root, make the scripts executable (if necessary):

```sh
chmod +x tools/launchers/*.command
```

Double-click a `.command` file in Finder, or run it from Terminal. The
scripts resolve the project location themselves, so your current directory
does not matter. They support paths containing spaces.

Requirements:

- Python 3.10+ and Godot 4 (use the same Godot version as your project).
- Node.js 18+ for JavaScript tests; not needed for normal editor startup.
- Pillow 10–14 for optimization and checks. A compatible existing Python
  environment is reused. If no compatible installation is found, the tool
  creates/reuses project-local `.venv` and installs the existing
  `tools/performance/requirements.txt` there. Internet may be needed once.
  The normal editor launcher does not install Pillow or require Node.
- Set `godot_executable` in your existing editor_config.json or set
  `GODOT_BIN` to a Godot executable if it is not found automatically.
  The standard macOS Godot.app and PATH are checked.

## Which launcher should I use?

| File | What it does |
|---|---|
| Start Editor.command | Imports newly added assets with headless Godot, then starts the editor at the configured loopback URL. Opens the browser. |
| Optimize Assets.command | Generates incremental gameplay-browser thumbnails, imports them and new artwork, lists eligible compression changes without applying them, audits asset sizes. |
| Run All Checks.command | Imports assets; validates enabled live content; runs all Godot, Python performance, Python editor, JavaScript editor and launcher tests. |
| Prepare Release.command | Combines optimization, production export filter configuration and all checks. Stops if any required step fails. |
| Prepare and Start Editor.command | Does the full release preparation and then starts the local editor only if all checks pass. |

Run normal startup often; use Prepare Release before each GitHub build.
The editor is a local development server, not a public game server. Its
address defaults to http://127.0.0.1:8765/ (read from editor_config.json).
Press Ctrl+C in its Terminal window to stop it. An occupied port or another
active launcher stops the workflow without killing an unrelated process.
The headless import step retries once after a cold UID cache initialization
if it encounters transient errors; persistent import errors are reported.

The release workflow updates only the existing export include/exclude filters
using Step 76's tool. It does not configure signing, reset player data, change
source artwork, resize gameplay sprites, alter hitboxes or publish a build.
Export all resources must be selected in your Godot presets so path-based
level JSON and assets are included. Editor, tests, tools and docs are excluded.
Generated preview images and their .import sidecars should be reviewed and
committed; do not commit .venv, .godot or build output.

## Optional arguments

Run these in Terminal from the project root:

```sh
# Fast editor restart (only if new assets have already been imported).
./tools/launchers/"Start Editor.command" --skip-import

# Alternative port; prevents an attempt to take over an existing server.
./tools/launchers/"Start Editor.command" --port 8766

# Explicitly apply eligible opaque-background lossy compression.
# Backups of .import sidecars are kept by the existing asset pipeline.
./tools/launchers/"Prepare Release.command" --compress-backgrounds --background-quality 0.90

# Change generated thumbnail quality.
./tools/launchers/"Optimize Assets.command" --preview-quality 92

# Review possible unused raster images without deleting or excluding them.
./tools/launchers/"Optimize Assets.command" --prune-plan

# Explicitly apply Curious Eyes Android launcher icons, if the preset and
# assets are present; default preparation preserves your existing icons.
./tools/launchers/"Prepare Release.command" --android-icons

# Direct Python equivalent, no browser auto-open.
python3 tools/project_tasks.py start --no-browser
```

Production preparation never automatically applies lossy background
compression, prunes source assets, changes launcher icons, or uploads a
build. Full-size gameplay art remains unchanged. The release workflow
generates previews from current source assets, and only enables optional
compression when explicitly requested. Test the resulting art on a device
at maximum zoom before committing changes.

## Outputs and release checklist

- `build/asset_audit.json`: image counts, dimensions, file sizes, estimated
  RGBA size, duplicate hashes, oversized assets and decoding errors.
- `build/startup_logs/<timestamp>_<task>/`: per-step logs for troubleshooting.
- `build/test_logs/summary.txt`: consolidated Godot regression report.
- Existing Step 76 export preset and import backups:
  `.godot/step76_backups/`.

The Godot regression runner uses its existing frozen content. Python editor
tests use another temporary frozen fixture (so deleted/moved production
level IDs do not break fixed Garden-specific assertions). Live enabled game
content is validated separately. Temporary fixture copies are removed after
checking, but they need some free disk space while tests run.

After a successful Prepare Release, review `git status` and `git diff`,
commit the intended changes, and push through your existing GitHub Web /
Android build workflows. You don't need Android Studio for this preparation.
The scripts do not export APKs, sign apps, deploy to GitHub Pages or submit
to app stores. Use your existing export/CI workflow and inspect the resulting
Web and Android builds on real devices. Passing these checks is not a
guarantee of store approval, device performance or visual quality.

For optional staged pack/export commands see the existing Step 76 guide
(`docs/step76_performance.md`). Do not use automatic pruning for custom
dynamic asset lookups without reviewing its limitations.
