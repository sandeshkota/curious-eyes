# Curious Eyes — Golden star brand refresh (before Step 82)

The selected Option 1 is now one coherent identity: a golden magnifying
glass revealing a star among jade leaves. The detailed mark is shared
between the Home and About pages. No logos are added to the play area
or target tray, where they would distract from hidden objects.

## Install

Close Godot and the local level editor. Extract the patch into the Curious Eyes
project root (where project.godot already exists), replacing only the files
in this archive. Then run:

```sh
python3 tools/configure_branding.py
python3 tools/configure_branding.py --check
```

The script changes only application icon/splash keys in project.godot and
launcher/favicon/PWA image paths in the appropriate existing export presets.
It is safe to rerun; it does not replace project.godot or export_presets.cfg,
enable PWA, change application/package IDs, signing, orientation, export paths,
or editor exclusion filters. It uses the existing Step 73
tools/configure_android_icons.py helper. Local config backups are in
.godot/branding. If there is no Android preset, add it using the normal
workflow and rerun this command. Open Godot and wait for asset imports.

## What uses the brand

- Godot window/application icon and custom startup splash.
- Android legacy launcher (192x192), foreground/background/monochrome adaptive
  icons (432x432 each). The centered artwork fits a 264px diameter safe circle,
  while the background covers the whole canvas; the OS applies its own launcher
  mask and themed coloring. A white alpha-mask star/magnifier is used for the
  themed icon, not a recolored photographic image.
- Home and About: transparent storybook mark, unchanged by theme.
- Browser: Godot-generated favicon and correctly sized PWA icons if PWA is
  enabled later. The current web customization is preserved.
- Editor: header icon and favicon served by one fixed local route. Brand assets
  never enter the object/background/decorations asset lists. The editor
  continues to be excluded by your existing export filters.
- The 512x512 opaque master is also available for a future store listing.

The custom web HTML loading shell was not in the supplied workspace. It is
not overwritten. If your custom shell has the Godot
`$GODOT_HEAD_INCLUDE` placeholder, the Web export can include its generated
favicon. If you also want the brand visible during the custom web progress
screen before Godot starts, point its existing logo image to the exported
`index.icon.png` (for an export named index.html); this is separate from the
Godot splash. Do not change the established loading progress logic.
Check the generated export folder after rebuilding.

The original root icon.svg is left on disk as a rollback asset; the application
now points to brand_app_icon.png. Existing iOS signing/export configuration is
not changed; an iOS launcher asset can be configured when an iOS preset is set up.

## Verify and deploy

```sh
python3 tools/run_tests.py --suite branding --suite home_screen --suite mobile_presentation --suite onboarding_about --suite ui_refinement --suite world_access_back
python3 -m unittest discover -s tools/level_editor/tests
```

Local verification: 280/280 Godot checks passed across six targeted suites;
the branding suite was subsequently extended to 26/26 checks with the final
adaptive/monochrome files (including the safe-circle and opaque background
checks). 51 Python editor tests passed, including branding configuration,
preserving signing, and the editor icon route. No script errors.

The workspace has a Web preset only and no platform export templates;
no Android APK or Web deployment was built here. On your Mac/GitHub runner,
run the usual export / CI workflow after applying the branding helper.
Commit the new PNGs and their Godot import metadata, scene/script changes,
and the updated project.godot and export_presets.cfg (never signing credentials).
Verify the launcher on an Android device. A launcher/browser may cache the
old icon: refresh or restart if needed, without clearing game saves.

No level files, player progress, gameplay logic, difficulty or theme settings
are changed.
