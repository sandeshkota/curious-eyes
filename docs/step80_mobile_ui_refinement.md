# Curious Eyes — Step 80: Mobile UI refinement

## Install

1. Commit or back up your current Step 79 project.
2. Extract this archive at the **Godot project root**, preserving folders and replacing the included files.
3. Open Godot and allow the new SVG and PNG assets to import. Alternatively run an editor import before launching headless tests:

   ```sh
   godot --headless --path . --editor --import --quit
   python3 tools/run_tests.py
   ```

   On macOS use the Godot executable you already use for your test runner.

The archive contains changed/new files only. No existing level registry, level JSON,
game_config.tres, performance_config.tres, project.godot, export presets, editor
data or saved player progress is overwritten. Existing assets need not be deleted.

## Gameplay and layout

- The clue tray remains a single horizontally scrolling row. Pending items keep
  their original order. Found items move to the far right in discovery order;
  their image and name use 20% opacity, while the checkmark remains readable.
- Tapping a pending tray clue enlarges/highlights it. A second tap clears the focus,
  another clue replaces it, and discovering it clears focus. A tray tap is never
  a scene discovery. Horizontal drags cancel clue-tap recognition.
- The tray reserves space for focus enlargement at all supported text sizes,
  so enlarging a clue does not change the tray height.
- The HUD, fully visible artwork and tray are grouped with a six-logical-pixel
  separation. Any unavoidable aspect-ratio space is kept outside this group.
  Safe area insets are retained. Artwork is not stretched or cropped; pinch zoom,
  pan, tap tolerance and level-specific gameplay modes are unchanged.
- The hint control is a warm circular button with an outlined bulb and remaining
  count, including a disabled state that remains distinguishable in dark mode.
- The gameplay Back button opens the existing pause/leave confirmation. The
  close icon at the top-right closes that popup and resumes play. Save/leave
  and restart workflows are retained.
- At the final level of a world, Explore Worlds appears alongside replay.
  Entering Explore Worlds clears the completed gameplay screen from history.
- Level numbers shown in the UI are one-based within the enabled levels of
  each category, in registry order. No stable IDs, JSON level numbers, progress
  keys, or unlock rules are rewritten.

## Settings

Basic group headings are Appearance (open by default), Gameplay and Audio.
Advanced settings and their subgroups start collapsed:
- Touch & feedback
- Accessibility & comfort
- Saved data

The Settings scroll view supports direct vertical finger drags, without needing
to drag its scrollbar. Volume sliders still support horizontal input; the
percentage has a dedicated no-wrap label. Dropdown popup radio-dot icons are
transparent across the game UI (the dropdown arrow is retained).

### Game text and clue size

The user can select Small, Medium or Large in Appearance.

| Size | Clue icon (logical px) | Clue text | Title | Progress |
|---|---:|---:|---:|---:|
| Small | 116 | 26 | 32 | 26 |
| Medium (default) | 136 | 30 | 37 | 30 |
| Large | at least 152 | at least 36 | 42 | 34 |

Edit `scripts/ui/presentation_sizes.gd` to change profile defaults.
The existing large-clue configuration remains supported within its safe limits.
Existing saves with the old Large Clues flag enabled migrate to Large;
other old saves use Medium. The old flag is still updated by the size preference.

### Hidden settings

Go to About and tap **Created by** five times consecutively (each tap within
1.8 seconds of the previous tap). A confirmation appears. Open Settings:
the Hidden settings group is now available and collapsed by default.

Hidden settings contains FPS limit (Automatic, 30, 60, 90, 120), performance
diagnostics, report refresh/cache controls, and Hide hidden settings.
Automatic follows the existing device/performance defaults. Hiding Hidden
settings restores the automatic frame-rate limit. Restore default settings
also hides the group. This is a convenience feature, **not authentication or
security protection**. Higher FPS may consume more device resources.

These additions are saved in the existing version-1 local settings file
under `appearance/interface_size`, `developer/unlocked`, and
`developer/fps_cap`. Saved progress remains separate.

## Practice level

The practice scene now references `assets/tutorial/practice_kitchen.png`,
a dedicated copy of the original portrait kitchen art, rather than any
editable garden background. Its saved object positions match the new
1086 × 1448 artwork. It remains independent of the regular level editor.
The previously installed garden practice asset may remain on disk unused.

## Device checks after installing

- Android: try Small / Medium / Large, landscape and tall portrait scenes,
  safe insets at the camera, pinch zoom and horizontal clue scroll.
- Confirm a focused clue grows without resizing the tray; find it and ensure
  it moves right, dims, and retains a legible tick.
- Swipe a Settings section by dragging anywhere on ordinary content, then
  use the music slider separately. Check that a swipe doesn't change a setting.
- Check the popup and hint bulb in both themes and the single-line percentages.
- Complete a world's last level and open Explore Worlds.
- Verify the tutorial after removing or moving regular garden assets in the editor.

The headless regression tests check screen geometry, synthetic input,
configuration, and navigation, but cannot replace visual and tactile tests
on an installed Android or iOS device.
