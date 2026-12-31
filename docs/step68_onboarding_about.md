# Curious Eyes — Step 68: onboarding and About

## Install

Extract the update archive into the root of the existing Curious Eyes project
(where `project.godot` lives). It contains only new and modified files and
does not replace your project settings, export presets, levels, assets, saved
data or `resources/game_config.tres`. Review the changes in Git before committing.
This update assumes the Step 67 gameplay-zoom/settings changes are installed.

Open the Godot editor once, or run an editor import, then run the regression
suite from the project root:

```sh
godot --headless --editor --import --quit
python3 tools/run_tests.py
```

If the Godot command on your Mac is an absolute path or alias, use that same
command in place of `godot`.

## First-time experience

A player who has not acknowledged the current tutorial revision and has no
completed levels sees a short practice session when pressing Home's Play button.
Existing players with progress continue directly. Explore Worlds remains available
without practice. No tutorial appears on every launch.

- Find the three larger practice objects using the normal object tray and real
  hit-testing. The guide names a target but any remaining object can be found.
- A missed tap gives calm, encouraging guidance, with the player's usual visual
  tap feedback preferences respected.
- After the first discovery the guide introduces hints, if enabled.
- After the second discovery the guide introduces zoom, if enabled.
- Hint, zoom, and panning are optional; the child may simply find all objects.
- On completion, Play opens the currently available adventure. Skip does the
  same without requiring completion. Back returns without acknowledging an
  unfinished tutorial.
- Practice never marks a real level completed, unlocks a level, consumes a real
  level's hints, or earns stars, trophies, or achievements.
- Home's How to play button (and About's Try practice) offers a fresh practice
  session whenever desired. Done/Skip returns to the originating screen.

Acknowledgement is stored in the existing `user://settings_v1.cfg`, in the
`[onboarding]` section (seen_revision). A legacy settings file without this
section is treated as unseen. Restore default settings and Reset all progress
do not delete tutorial acknowledgement. A settings write failure allows play to
continue in the current session; the tutorial can return on a later launch.

## Configuration

Open `resources/game_config.tres` in the Godot Inspector. The existing resource
file is not replaced by this update; the new exported properties have defaults:

| Group | Property | Default | Purpose |
|---|---|---|---|
| Onboarding | tutorial_enabled | true | Disable practice links and auto onboarding |
| Onboarding | tutorial_revision | 1 | Increment to offer a revised tutorial to users without completed levels |
| About | about_team_name | Curious Eyes Team | Creator or studio name |
| About | about_credits | empty | Optional multiline credits, e.g. development and illustrations |
| About | about_version_fallback | 0.1.0-dev | Development placeholder if no project version is set |

The About page and debug Home footer read Project Settings > Application >
Config > Version first; the fallback is used only if the project version is
empty. Set the actual release version there, e.g. 1.0.0, rather than editing
the About screen or duplicating it in different places. The About screen
is available in release builds. Android build version codes are controlled
separately by the export preset.

No creator identity or extra credits were assumed. The default uses the neutral
project team name; replace it with your preferred name/studio and authorized credits.

### Practice content

The independent resource `resources/tutorial_content.tres` defines the three
practice targets, guide messages and hint budget. It uses existing garden art.
The practice data follows the regular level schema and is validated by
LevelValidator before loading. Keep the ID `tutorial_practice`, and keep the
explicit artwork dependencies up to date when substituting images to ensure
they are included when exporting resources. The level registry is unchanged;
do not add the practice level to it. Guide text supports a %s target-name
placeholder. The normal GameConfig hint and zoom toggles also apply here.

## Technical design

- TutorialScreen inherits the gameplay scene: same real tray, hitboxes, input,
  hints, zoom, background, tap feedback, and preferences.
- GameScreen extracts shared validated-level setup into a method. Its original
  file-based loading, completion and reward behaviour remain unchanged.
- TutorialScreen overrides level selection and completion and navigates to a
  real game only after explicit Skip or Play.
- NavigationManager's replace-current route preserves the Home history entry
  when proceeding from tutorial to real gameplay, rather than returning the
  player to practice on Back.
- SettingsManager records the acknowledgement independently of progress.
- About uses the same visual theme, scrollable content, a fixed Back button,
  and shared version/credit helpers.

## Manual device verification

Use a disposable new-player profile or clear the tutorial acknowledgement in
a local development/test profile only. Do not clear valuable progress.

1. Press Play on fresh installation. Practice should appear; find an object,
   miss a tap, request a hint, pinch/zoom and drag. The artwork and tray should
   remain independent, and the guide must not cover the play area.
2. Complete practice and press Play; actual Level 1 should appear. Back returns
   Home, and a later Play bypasses practice. Check My Rewards before and after
   practice to verify no awards appear.
3. On Home press How to play and then Skip or Back. Return to Home, not a real
   level. About > Try practice similarly returns to About.
4. Open About and check the displayed version and credits. Rotate/resize as
   supported, verify buttons are reachable, and check the Back footer.
5. Confirm your Web/Android export preset still includes non-resource JSON
   needed by levels/rewards and excludes `tools/level_editor/*` (and
   `tests/*` if desired). Re-export and check both features on a phone.

The included headless suite exercises actual touchscreen events for practice
targets and validates persistence, guided progression, navigation recovery,
configured metadata and disabled feature handling. Physical-device testing is
still required for native multi-touch and visual layout.
