# Curious Eyes — Step 69: accessibility and comfort for all ages

## Install

This patch assumes Step 68 (onboarding and About) and the earlier zoom/settings
update are installed. Extract the ZIP into the root of the existing project,
where `project.godot` lives. Review the Git diff before committing.
The patch does not replace `project.godot`, export presets, level files,
artwork, `resources/game_config.tres` or player save files.

Open Godot to import the new scripts, then run:
```sh
python3 tools/run_tests.py
```
If running from a terminal without the editor, an editor import is needed
first (`godot --headless --editor --import --quit`).

## Positioning

Curious Eyes is a calm, illustrated hidden-object game **for all ages**, not a
game exclusively for children ages 5–7. The About screen and README reflect this.
The gentle art style, accessibility, no countdown and non-punitive feedback
remain. Difficulty continues to come from observation, not poor visibility.
The existing level registry, goals, difficulty and reward progression are unchanged.

## Settings for players

The scrollable Settings screen retains the fixed Back footer, large labeled
ON/OFF controls, restore-defaults action and confirmed progress reset. 
All existing and new preferences are persisted in the existing
`user://settings_v1.cfg`. Old settings files automatically get defaults for
missing keys; invalid types fall back individually. Reset all progress preserves
these preferences and tutorial acknowledgement. Restore default settings returns
all preference toggles to their defaults while keeping acknowledgement
and completed levels.

| New preference | Default | Behaviour |
|---|---|---|
| Wrong-tap feedback | ON | Turn off only miss feedback; correct feedback still works. Tap feedback is the master switch. |
| Reduce motion | OFF | Single static tap circle, no expanding rings or fade; hint outline is still; found object disappears immediately; completion panel appears without scaling/fading. |
| Larger clues | OFF | Enlarges the tray's object images and names. The tray stays a single horizontally scrolling row. |
| Clearer clues | OFF | Darker tray text and borders, light card surfaces, contrasting light/dark hint outline. Does not outline or reveal unhinted hidden objects. |
| Softer scene lighting | OFF | Applies a subtle configurable tint to only the artwork and target sprites. UI, cues, geometry and image files are unchanged. |
| Break reminders | OFF | Non-blocking, dismissible reminder after a configurable period of foreground playable time. No forced break, countdown, score change or progress loss. |

Options are independent: for example reduced motion can be enabled with tap
feedback disabled, or larger clues without softer lighting. The larger-clue
and contrast controls apply to the tray and hint cue, not system-wide font
scaling or a full high-contrast theme. This is not a claim of complete screen
reader/keyboard accessibility or any medical benefit. Audio preferences are
retained; audio implementation is outside this milestone.

### Zoom

The zoom button strip (minus, percent/reset and plus) is hidden by default.
Pinch, mouse-wheel and trackpad gestures continue to work; drag explores
an enlarged picture. Zoom out to fit via pinch/scroll. No gesture should
generate an invalid tap. The tutorial now describes gesture-based zoom.
Optional zoom buttons remain available as a developer configuration.

### Reminder details

The interval counts active gameplay within one GameScreen instance, including
practice, not time spent in menus, on completion/error overlays, with input
disabled, or in the background. It persists across replays and Next Level
transitions inside the same GameScreen, and starts fresh on a new gameplay
screen. The reminder waits for a captured touch/mouse gesture to finish before
appearing in a dedicated row outside the artwork. It is shown at most once per
interval, and its timer resets when it appears. Dismiss it whenever desired;
while visible, the timer does not advance. Turning reminders off clears the timer.
The interval is a configurable UX default, not medical advice.

## Developer configuration

New exported values in the existing `resources/game_config.tres` Inspector
come from the script defaults. Existing resource settings are not overwritten.

| Group | Property | Default |
|---|---|---|
| Scene Zoom | scene_zoom_enabled | true (existing) |
| Scene Zoom | scene_zoom_buttons_visible | false |
| Accessibility and Comfort | large_clue_icon_size | 152 |
| Accessibility and Comfort | large_clue_font_size | 30 |
| Accessibility and Comfort | soft_scene_tint | Color(0.93, 0.91, 0.88, 1.0) |
| Accessibility and Comfort | break_reminder_minutes | 15 |

Clue sizes and reminder interval are clamped to the exposed supported ranges.
The tint's alpha is forced to opaque so it cannot make objects transparent.
Player options are stored separately from developer defaults. The optional
zoom strip is not a player preference and is intentionally not enabled by
Restore default settings.

## Manual verification

1. Open gameplay and practice on a phone. Confirm no zoom toolbar is visible,
   pinch to zoom, drag, pinch back out and tap objects. Mouse scroll should
   still zoom on desktop. No feedback should appear for pinch/pan.
2. Toggle each new comfort preference in Settings, play and confirm its effect.
   Test reduced motion, correct/miss feedback independently, larger tray cards,
   clearer hints, and scene tint. Verify normal behaviour returns when turned off.
3. Verify enlarged tray scrolls horizontally with no overlap on portrait and
   landscape layouts. Test a longer object name as future levels are added.
4. Set the configurable reminder interval temporarily to one minute and enable
   reminders. Verify it waits during a gesture, appears outside the play area,
   can be dismissed, and does not clear discovered objects or consume hints.
   Go to the background and return to verify background time does not count.
5. Close and reopen the game. Verify saved preferences, existing level progress
   and tutorial acknowledgement remain. About should describe play for all ages.
6. Re-export the Web/Android builds; test actual phone/browser input and visual
   layout. Keep editor tooling excluded from game export.

The automated accessibility suite uses touchscreen events and isolated test
save paths. It verifies preferences, old settings migration, gesture-only zoom,
motion, clue sizing/contrast, reminder timing, live restoration and practice
inheritance. Native screen-reader behaviour and physical-device display/gesture
quality still need manual verification.
