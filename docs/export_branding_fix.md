# Curious Eyes – Web and Android export branding fix

This update uses the already-selected golden magnifying glass / star artwork.
It changes build tooling only; it does not modify gameplay, levels, progress,
settings, app package name, version code, signing keys, or the custom web loader.

## Install

Back up/commit your work, close Godot, and extract this ZIP into the project
root (the folder containing project.godot). Run:

```sh
python3 tools/install_export_branding.py
python3 tools/install_export_branding.py --check
```

The installer expects the two existing workflows created earlier:
`.github/workflows/deploy-web.yml` and `.github/workflows/android-build.yml`.
It inserts a branding configuration step before resource import and a brand
verification/finalization step after each export. It also updates the existing
Web and Android presets in place. It does NOT replace either workflow or
`export_presets.cfg`. The custom shell is preserved. It uses the same brand art
for the project icon, Web/PWA icons, Android legacy launcher, and Android
adaptive foreground/background/monochrome icons.

If either workflow was substantially customized or the expected export path
differs, the installer stops instead of guessing. See the manual integration
below. Workflow changes are backed up under `.godot/branding/workflows/`.
The existing project/preset helper backups are under `.godot/branding/`.

Review the changes:

```sh
git diff -- project.godot export_presets.cfg .github/workflows
git status --short
```

Open Godot to allow imports, then commit the changed branding source files,
tools, tests, docs, and modified workflows/config files. Do not commit
keystores, export credentials, local player data, or the .godot cache.
Push the commit to main.

## Deploy and verify

1. In GitHub Actions, wait for Deploy Curious Eyes to GitHub Pages to succeed.
   It automatically starts on a push to main in the previously supplied workflow.
   If needed, start it manually on main.
2. Open your existing Pages URL in a private/incognito browser window or use a
   hard refresh (Cmd+Shift+R on Mac).
3. In GitHub Actions, run Build Curious Eyes Android APK on the updated main
   branch. Download the artifact from that NEW successful run, extract its ZIP,
   and install the new CuriousEyes.apk as an update to the existing app.
4. Check the app's normal and adaptive launcher icon. If the phone uses themed
   icons, Android can recolor its monochrome version. Restart the launcher or
   phone only if the icon remains cached after the update.

**Do not uninstall the app or clear its data just to refresh an icon.** This can
remove saved progress. Updating an installed APK requires the same package ID and
signing certificate, plus a compatible version code. The previous Android CI
workflow used the ANDROID_DEBUG_KEYSTORE_BASE64 secret when configured; if it
was absent, it generated a new key each run. A signature mismatch must be
resolved with the original signing key or a planned data migration. Stop rather
than uninstalling if Android reports that the update cannot be installed.
Step 86 backup/restore is deliberately not part of this icon fix.

A GitHub artifact/download ZIP can still have the operating system's generic
ZIP or APK file-type icon. That is not the Android application icon. The package
installer and installed launcher use the icon resources embedded in the APK.

## What the automation does

### Web

Before importing resources, configure the project icon and Web exporter.
After export, finalize the **generated HTML**, not the original custom shell.
Old favicon-related head links are removed and replaced with relative links to
two PNGs whose filenames contain a hash of the artwork. Those filenames change
when the artwork changes so older favicon-cache entries cannot be reused.
The normal Godot-generated `index.icon.png` and
`index.apple-touch-icon.png` are also refreshed from the existing brand art.
The loading progress logic, WASM, JavaScript, PCK, styles and manifest link are
left intact. The current Web preset has PWA disabled; no PWA is enabled by this
patch.

### Android

Before importing resources, explicitly set all four Godot Android launcher icon
fields in every existing Android preset. The preflight fails if Android is
missing instead of allowing a fallback build. After export, use the existing
Godot headless binary to read the APK's standard mipmap PNG/WebP resources and
compare their pixels to the original artwork. The check tolerates normal
resizing/compression but rejects incorrect/missing icon types. It checks the
APK without modifying it, so the APK signature remains intact. The standard
Godot export template consumes these mipmap resources. The checker targets the
standard previously used Godot Android APK build; if a future custom Gradle
template renames the icon resources, adapt the verifier to that template.

## Manual integration for customized workflows

First configure your project and existing presets:

```sh
python3 tools/configure_branding.py --require-platform Web --require-platform Android
```

In the Web workflow, add this before the Godot import step:

```yaml
      - name: Configure Curious Eyes export branding
        run: python3 tools/configure_branding.py --require-platform Web
```

Add this after the Web export step but before the Pages artifact upload:

```yaml
      - name: Finalize and verify Web branding
        run: python3 tools/finalize_web_branding.py build/web/index.html
```

In the Android workflow, add this before resource import:

```yaml
      - name: Configure Curious Eyes export branding
        run: python3 tools/configure_branding.py --require-platform Android
```

Add this after APK export but before APK artifact upload:

```yaml
      - name: Verify packaged Android launcher icons
        run: godot --headless --path . --script tools/level_editor/verify_android_branding.gd -- build/android/CuriousEyes.apk
```

Change the output filenames in the commands if your own workflows use different
ones. The verifier is kept under the existing editor tooling export exclusion
(`tools/level_editor/*`); keep that exclusion in your export presets. These
commands can also be run after local Web/APK exports.

## Verification

```sh
python3 -m unittest discover -s tools/level_editor/tests -p 'test_export_branding.py'
python3 tools/run_tests.py --suite branding
```

Local tests exercise actual icon files and simulated APK resource archives,
including scaled WebP variants; they are not signed runnable APKs. The source
workspace does not contain the current GitHub checkout, the custom shell,
the Android preset, or the platform export templates. The saved earlier
workflow files supplied the expected step names and output paths. A real Pages
deployment, a signed Android APK, and an installed-device update must be verified
by running the updated workflows.
