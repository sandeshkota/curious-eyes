# Step 75 – Mobile presentation, direct world browsing and light/dark appearance

## Install
1. Commit or back up your current project. Stop the running game and close Godot
   before replacing scene/script files.
2. Extract the ZIP into the project root (the directory with project.godot),
   replacing the supplied files.
3. Reopen Godot and let it import the new GDScript files.
4. Run the project and the regression tests, then export a new Android build.

The ZIP intentionally does not replace levels, registry, game_config.tres,
artwork, editor files, save files, project settings or export presets.

## Mobile margins
The shared safe-layout helper calculates left/top/right/bottom padding using
the mobile platform's display safe rectangle, window position, and the ratio
of physical pixels to logical viewport dimensions. It retains a minimum
mobile top inset of 96 logical units and bottom inset of 64 logical units;
if the OS reports a camera cutout or system gesture inset, that area receives
additional padding. Desktop/browser layouts use the normal logical padding.
Background colors extend to the screen edges, but interactive controls are
inset. The game image, tray and tap coordinate transforms continue using the
actual PlayArea size. Gameplay's Back/Pause button aligns with its reserved
header slot at top left.

The physical safe-area behavior depends on the OS/device, and the Android
build must be checked on a device with a cutout and gesture navigation.

## Home
The existing garden storybook illustration is used as a softly blended
background; there is no additional large asset in the patch.
To customize, select HomeScreen in the Godot scene inspector and change
Home Background Path, or leave the default. If the configured asset moved,
the screen tries an available background from the enabled registry. If no
background exists, the plain color remains. Art does not intercept input.

## Navigation
- Home > Explore Worlds shows each world and its levels in one screen.
- Scroll vertically between worlds and horizontally within each world.
- Square level tiles show the real level artwork (when available), number
  and relevant Locked, Resume, Done or Unavailable state. Locked and broken
  levels cannot be launched through the tile.
- Tap an available tile to open that exact level. Saving/exiting returns to
  Explore Worlds, not an intermediate screen.
- The older Explore Levels screen remains registered for internal navigation
  and compatibility; its Back is also at the bottom.
- Settings, About, Explore Worlds, Explore Levels and My Rewards have their
  Back buttons in the footer outside the scrolling content.
- Gameplay and practice keep an inset top-left Back/Pause button.
- First-run automatic onboarding still works if the tutorial has never been
  seen. Leaving How to play by Back now saves the tutorial acknowledgement
  just like Skip/Finish; pressing Play next starts/resumes the actual adventure.
  Practice still gives no game progress or rewards.

## Appearance
Settings > Appearance > Dark mode. Off is the original light mode.
The setting is saved in the existing preferences file; existing installs default
to light, and Restore default settings restores light mode. Both palettes apply
to menus, buttons, cards, game header, object tray, tutorial, hints, pause and
completion/error panels and reward collection. The actual scenery and objects
keep their original colors (the existing independent Softer scene lighting
preference remains available). The static launch splash is unchanged.

The creator default and legacy fallback read Sandesh Kota. The existing
configurable about_team_name override still works.

## Verify
Run from the project root (Node/Python editor tests remain unchanged):
```bash
python3 tools/run_tests.py
```
For the new presentation suite only:
```bash
python3 tools/run_tests.py --suite mobile_presentation
```

Manual Android verification:
- Home art is visible and text/buttons remain readable in both palettes.
- No controls touch camera/rounded corners or bottom system navigation.
- Swipe through a world with enough levels to overflow the row. The swipe
  should scroll, not start a level; an actual tap should open the tile.
- Verify a locked tile and a completed/resume tile.
- From gameplay, use top-left Pause/Back to save/exit to the world list.
- Open How to play, tap Back, and press Play. Play opens actual gameplay.
- Settings appearance switches immediately; leave/reopen the app to verify
  persistence, and inspect Rewards, About, tutorial and completion panels.
- Check About's Created by name.
