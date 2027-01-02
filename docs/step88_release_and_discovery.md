# Curious Eyes — Step 88: production release management and discovery presentation

## Install the patch

1. Commit/back up your current Step 87 project and close Godot.
2. Extract the ZIP into the project root, including the hidden `.github` directory.
3. Reopen Godot to import the new scripts, resource and shader.
4. From the project root:
   ```sh
   python3 tools/run_tests.py
   python3 -m unittest discover -s tools/release_tests -v
   python3 tools/release.py check
   ```

The patch does not replace `project.godot`, `export_presets.cfg`, the existing
GitHub Pages/Android workflows, level registry, artwork, sources of player
progress, or stored settings. No manual node creation is required.

## Gameplay

- The hint uses a scalar circular radius around the visible target fragment,
  a slightly uneven golden band, soft glow, darker contrast edge and cream
  sparkles. It does not follow a spoon/book silhouette. Existing hint limits,
  target eligibility, duration, positioning, zooming and occlusion handling
  are unchanged. Reduced-motion mode draws a still halo.
- Mode selection remains solely on **Home**. Explore Worlds and the separate
  level-list screen respect the currently selected mode instead of presenting
  another picker.
- On a successful discovery the game records the target immediately and makes
  it ineligible for further taps. The visible sprite grows to 125% of its
  existing authored size, gets an alpha-silhouette cream outline with muted
  green shadow, rises above decorations briefly and fades away. Geometry-only
  targets use a corresponding drawn outline.
- The corresponding tray chip highlights in green. If necessary the row
  scrolls to reveal it **once**. The checkmark grows and fades in while the
  thumbnail/label dim. After the checkmark holds, the chip moves to the
  right end. It does not automatically scroll again after reordering.
  The pending clues otherwise retain authored order. Removal mode still
  removes the chip after the celebration; scrollbar clamping can occur when
  the row becomes shorter.
- Multiple rapid discoveries settle the previous tray celebration immediately
  and reveal the most recent one; there is no long animation queue or
  competition between scroll requests. Every actual discovery is still
  recorded separately. The final checkmark normally completes before the
  completion overlay.
- Memory mode does not reveal the hidden clue row on a find. Sequential mode
  can briefly show the previous found clue next to the newly eligible clue
  until the celebration finishes. Reduced motion settles without a moving
  effect; resumed saved sessions restore found targets/chips instantly.
- Navigating away, replaying, loading errors, app backgrounding, reduced
  motion and mode failure cancel/settle temporary effects without duplicating
  rewards or leaving a stale callback in the next level.

### Configure the presentation

Open `resources/discovery_config.tres` in Godot Inspector:

| Property | Default | Meaning |
|---|---:|---|
| enabled | true | Master discovery-animation switch |
| object_grow | 1.25 | Relative to existing object scale, not absolute |
| grow_seconds | 0.16 | Smooth expansion |
| hold_seconds | 0.24 | Remain enlarged and outlined |
| fade_seconds | 0.22 | Fade out |
| object_outline | cream | Silhouette edge |
| outline_shadow | muted green | Contrast edge |
| tray_animation | true | Animate discovered clue |
| tray_auto_reveal | true | Reveal the clue once if offscreen |
| checkmark_seconds | 0.40 | Checkmark scale/opacity and thumbnail fade |
| checkmark_hold | 0.22 | Readable hold before moving the clue |
| tray_highlight | soft green | Chip outline |
| halo_sparkles | 10 | Number of halo sparkles |
| halo_wobble | 0.045 | Subtle variation of the circular band |

Existing tray found-display properties, found opacity, show indicator,
`game_config.tres` hint color/padding/minimum radius/duration, and Settings
reduced-motion preferences stay authoritative. The new master switch
does not disable actual discovery or the hint system. The completion-overlay
delay accounts for the configured presentation durations.

## Central release metadata

Edit `resources/release_manifest.json`. The included version
`0.1.0-dev`, build `1`, and blank date are deliberately a development
placeholder, not a claim about your current installed release or a
production version bump. **Set your own version and build number before
publishing.** Example (illustrative only):

```json
{
  "version": "0.2.0",
  "build": 20,
  "release_date": "2027-01-02",
  "channel": "development",
  "notes": [
    "New discovery animation",
    "Circular golden hints",
    "Improved clue tray"
  ],
  "show_whats_new": true,
  "auto_check_updates": false,
  "update_manifest_url": "",
  "download_url": ""
}
```

Use a stable MAJOR.MINOR.PATCH version, a build number strictly greater than
the last Android versionCode already distributed by you, an appropriate date,
and 1–8 concise changelog bullets (each at most 180 characters). A stable
version and a valid date are required for production export. Do not change
the original package identifier or signing identity for an existing app.

The source is a development configuration; the release command automatically
stamps the staged copy as production, sets Godot's application version and
Android version name/code, and exports release templates. Existing debug-only
hitbox controls are not enabled in release builds. Existing opt-in hidden
performance diagnostics remain intentionally available. Local explicit
Godot ProjectSettings version still takes precedence in development; the
release command synchronizes it with the manifest in the exported copy.

Home/About display the installed version; About includes build, date and
release notes. On the first launch of a production build with this system,
the game records a baseline without showing a first-install popup.
Subsequent newer production builds with larger build numbers show the
What's New card once after an update. Acknowledging it stores a separate
`user://release_seen_v1.cfg` marker, not part of the player's progress data.
A failed marker write may repeat the notice on a later launch. An older
Step 87 installation without a baseline establishes one at its first
Step 88 production launch.

### Optional update availability

The release provides `latest.json` with version, build and release date;
the web ZIP also includes it beside index.html. Host this small JSON at a
direct, HTTPS URL that returns HTTP 200 (e.g. your GitHub Pages site, once
published). Configure `update_manifest_url` in the next installed build and,
if desired, `download_url` for the public download page. Enable
`auto_check_updates` to check once per app process on Home. About also exposes
a manual check when a valid URL exists. The home notice is nonblocking and
opens About; the download page opens only on the player's action. No automatic
APK download/installation takes place. A timeout, invalid response or offline
network never interrupts gameplay. A newer stable version must also have a
higher build code. The endpoint must be direct (no HTTP redirects) and
permit CORS when used cross-origin in the web game. No player IDs or game
data are sent. Blank endpoint means no update requests or permission addition.

## Local release command

`resources/release_build.json` contains the Godot version, optional exact
Web/Android preset names and a flag for pruning unused artwork in the
temporary copy. Blank names select the unique matching platform preset.
If there are multiple presets for a platform, specify the exact existing
name. Existing export settings and keystore configuration are not changed.

Before production preparation, retain the same Android package/signing key
you already distribute. Close the Godot/editor instances when you run these
commands. Python 3.10+ and the existing Pillow dependency are expected:

```sh
python3 -m pip install -r tools/performance/requirements.txt
python3 tools/release.py check --production
python3 tools/release.py build --target web
```

Prefer the existing virtual environment if available. For all three targets:
```sh
python3 tools/release.py build --target web --target apk --target aab
```
This requires matching Godot export templates, installed Android SDK and
JDK with Godot's Editor Settings configured, `apksigner` (in PATH or under
ANDROID_HOME/ANDROID_SDK_ROOT) and `jarsigner`. Android signing requires
the three standard Godot `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`,
`GODOT_ANDROID_KEYSTORE_RELEASE_USER`,
`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` environment variables.
Use GitHub Actions instead of installing a full Android toolchain on the Mac
if space is limited.

No production artifact is finalized until:
1. Stable manifest/date, correct engine version, preset(s), and signing
   inputs pass preflight.
2. The consolidated Godot regression, release-tool, asset-pipeline and
   launcher Python unit tests pass.
3. The staged import succeeds and every enabled real registry level passes
   live content validation; at least one must be enabled.
4. The requested export(s) exist, web ZIP has all required files, and
   Android signatures pass verification.
5. Versioned files, notes, latest.json and SHA-256 checksums are created.

The output is `build/releases/vVERSION/` unless `--output` specifies a
different nonexistent destination. The final folder is moved into place
only once all requested exports succeeded, never overwriting an existing
release folder. Outputs are standalone APK/AAB, web ZIP, release notes,
latest.json and SHA256SUMS.txt. The existing custom web shell and branding
are reused. Missing shell/template/SDK files block export rather than
silently substituting other ones. The editor/test fixtures, docs, build
configuration and signing files are excluded. The optional pruning pass
only omits literal-unreferenced art and related previews from the temporary
export, using the existing asset pipeline. It is conservative, scanning
all authored levels and runtime text; disable it for custom dynamically
constructed asset paths. Your source files are never deleted.

Run the earlier **Run All Checks.command** for the full editor (Python/JS)
suite when making authoring-tool changes. This release command specifically
gates runtime, packaging, existing launcher/asset tasks and live game data.

## GitHub Actions — no Android Studio needed on your Mac

The new `.github/workflows/curious-eyes-release.yml` is independent of your
existing GitHub Pages and APK workflows. It runs on Linux, downloads the
matching official Godot editor/templates and configures the Android build
tools when selected. It does not deploy to your existing Pages URL or publish
a release automatically.

1. Edit the manifest to your next real version/build/date and commit all
   Step 88 files including the hidden workflow.
2. For Android, set these repository Actions secrets (use your **existing**
   release keystore and never commit it):
   - `CE_ANDROID_KEYSTORE_BASE64`: base64 of the signing keystore file.
   - `CE_ANDROID_KEYSTORE_USER`: alias.
   - `CE_ANDROID_KEYSTORE_PASSWORD`: keystore/key password accepted by Godot.
3. On GitHub, Actions → **Curious Eyes validated release** → Run workflow.
   Select `web` for just the web build or `all` for APK + AAB + Web.
   Leave Create draft unchecked for a smoke run. All builds are gated by
   the release tool; signed APK/AAB require those secrets.
4. If the smoke run succeeds and you have tested the outputs, run with
   Create draft checked, or push a matching `vMAJOR.MINOR.PATCH` Git tag.
   Tag builds always request all targets. The version in the manifest must
   exactly match the tag. A draft is created only after all checks pass.
   GitHub Releases supports individual APK/AAB assets; unlike the Actions
   build-artifact wrapper, the release APK can be downloaded directly.
   Existing release tags are not overwritten.
5. Review/publish the draft yourself. Keep the existing Pages deployment
   workflow; deploy the verified web ZIP contents with its existing Pages
   mechanism (or add the validation/build command before that workflow's
   deployment step). The new workflow does not alter or supersede your
   unknown existing Pages configuration. Copy/deploy latest.json if you
   want the optional update check to work.

Keep the signing key backed up privately. If the old sideloaded app was
signed with a different key, the new signed APK cannot update it in place.

## Manual acceptance checklist

- Find a round object, then a long spoon/leaf, at normal zoom and high zoom.
  Verify the hint has a single circular halo with golden sparkles.
- Tap an ordinary target: see it grow, receive a distinct border, then fade.
  Confirm the same target is counted exactly once.
- Find an object whose tray chip is offscreen. Check that it is revealed,
  the tick becomes visible gradually, then the chip goes to the end, with
  no second auto-scroll. Swipe the tray during the hold and confirm it does
  not jump back. Repeat with rapid consecutive finds.
- Check no-motion, dark mode, portrait safe area, memory and sequential
  modes, Replay, Continue, final completion and Android background/resume.
- Verify Home has the only mode selector. About displays version, build,
  date and notes in a production export.
- Install an earlier production version with a marker, then the new build
  with the same package/signing key and larger code; confirm What's New
  appears once, and progress remains. Test an offline update check and a
  configured newer stable direct HTTPS manifest.
- Run the GitHub smoke workflow without creating a draft; verify release
  artifacts, their signatures, and the real Android and Web builds.

The automated regression uses frozen test content. Pack-only Godot export
was verified on frozen content (manifest/registry included, editor/tests/docs
and build-only config excluded). The workspace lacks the real Android export
preset, signing credentials, matching export templates and the original
custom web shell; final platform binaries/GitHub execution and visual review
on a physical phone/browser must still be performed in your repository.

Reference:
- https://docs.godotengine.org/en/4.8/tutorials/export/exporting_for_android.html
- https://docs.godotengine.org/en/4.8/tutorials/export/android_gradle_build.html
- https://docs.godotengine.org/en/4.8/classes/class_editorexportplatformandroid.html
