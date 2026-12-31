# Steps 71 + 72 — Difficulty and unfinished sessions

## Install
1. Commit or back up the working Step 70 project.
2. Stop the game and the local level-editor server.
3. Extract this ZIP into the folder containing project.godot, replacing the
   listed files. Open Godot once and let it import the project.
4. Run the regression suite and restart the local level editor:
   
   ```bash
   python3 tools/run_tests.py
   python3 tools/level_editor/server.py
   ```

Refresh the editor browser after restarting the server. No replacement of
project.godot, export presets, existing level JSON, main game_config.tres,
existing audio files, or editor_config.json is required. Keep the existing
editor export exclusion and level JSON export inclusion.

## Step 71 — difficulty profiles

Difficulty is authored per level, never a global player restriction.

| Profile ID | Display | Suggested objects | Hint allowance | Minimum touch target / max padding (physical px) |
| --- | --- | --- | --- | --- |
| relaxed | Relaxed | 8–12 | 5 | 64 / 32 |
| explorer | Explorer | 15–20 | 3 | 48 / 24 |
| expert | Expert | 20–30 | 1 | 40 / 16 |

Open resources/difficulty_profiles.tres in Godot's Inspector and edit the
Profiles dictionary to customize these values; fields include label, hints,
touch_target, touch_padding, recommended_min and recommended_max. The defaults
are defined in scripts/core/difficulty_profiles.gd. The suggested counts are
advisory, not validation errors. Existing difficulty strings (beginner, easy,
medium, intermediate, hard, or other legacy names) use the previous game
defaults and appear in the Classic filter. They do not silently change hint
counts or tapping behavior. To opt into a profile, change a level's Difficulty
field and save it in the editor. New levels default to Explorer (optional
editor_config.json field default_difficulty can override this).

The editor loads the actual profile dictionary from Godot (cached until the
profile resource/script changes). Select canonical or legacy values in Level
details, see the suggested object count and default hints, and use the
collapsible Hints and Adaptive touch overrides groups. Blank override fields
inherit the profile or the classic defaults; explicit overrides take precedence:
- hint_limit: integer 0–20
- touch_target: number 24–96 physical pixels
- touch_padding: number 0–48 physical pixels

The player can still disable adaptive touch in Settings. Exact hits always take
priority over tolerance; objects are not automatically shrunk, repositioned,
or multiplied. Hiding quality remains an art/editor decision. The same
recommendations and runtime validation are used in the editor. When Godot
profile metadata is unavailable, the editor retains its canonical/basic
options; import the project and refresh to see configured defaults.

The level list has a difficulty filter with canonical profiles and Classic,
and cards show difficulty and Resume status when relevant. Filtering does not
change sequential unlock rules. No time limits or wrong-tap penalties were
introduced.

## Step 72 — pause and unfinished session recovery

- The existing top-left gameplay button reads **Pause** while playing a normal
  registered level and **Back** when completed or showing a loading error.
  Practice retains its original Back behavior.
- Pause works even before the first discovery. The modal offers Resume,
  Save & exit, and Restart level. Restart requires confirmation and removes
  only that level's unfinished session. Escape also opens/closes the menu on
  keyboard-equipped devices.
- Save & exit returns to the previous screen (or Home if no history exists).
  On a save failure, stay in the game with the progress still in memory.
- From Home, Continue Game resumes the latest valid, unlocked unfinished
  session; from a level card, Resume returns to that specific session.
  Multiple levels can be in progress independently. A replay of a previously
  completed level may itself be resumed; existing rewards remain earned.
- The elapsed active playing time, exact found object IDs, used hint allowance,
  hint history, zoom factor, and normalized view center are saved. Restoring
  silently marks the discovered objects in the scene and tray without sounds,
  animations, rewards or new hint expenditure. Active hint/ripple animations
  are intentionally not resumed. Restore zoom is clamped to current viewport
  and zoom settings.
- Checkpoints occur after discoveries and successful hints, after zoom/pan
  settles, periodically during meaningful play, and on pause/focus loss.
  Merely opening a level does not create a session; explicit Save & exit does.
  The pause timer does not advance while backgrounded, paused or in overlays.
  As with any local saves, unexpected process termination may lose changes
  since the last successful checkpoint.
- Completion removes the unfinished session and saves completion/rewards in
  the same generation. Reset saved data clears all unfinished sessions along
  with completion/rewards, including the previous-generation backup, without
  resetting accessibility or audio preferences.

The existing user://progress_v1.json gains an optional unfinished dictionary.
Legacy saves are still readable. Malformed session entries are sanitized
individually without discarding valid completion/rewards. A content fingerprint
of the level JSON and effective difficulty protects against applying saved
discovery IDs to a changed layout. Formatting-only JSON edits do not invalidate
a session. The fingerprint includes level data, not the binary contents of
referenced art files. If the level's JSON or effective profile changes, the old
session is ignored, and a new play can replace it. Disabled or binned levels
are not offered to continue, but the saved record is retained so restoring an
unchanged level can recover it. A category move alone does not invalidate it;
normal unlocking must still permit access. Permanently retired IDs are never
reused by the editor. Old/stale entries can be cleared by Reset saved data.
The prior-generation backup can recover its previous snapshot if the primary
becomes invalid (an explicit full reset clears both generations).

Configure unfinished_sessions_enabled and session_checkpoint_seconds
(default 10) in the existing game_config.tres Inspector. The existing
persistent_progress_enabled and automatic_progress_save switches still
control automatic disk writes. Explicit Save & exit and confirmed restart
flush immediately when persistent progress is enabled. If persistence is
disabled, progress is kept only in memory.

## Verification
From the project root:
```bash
python3 tools/run_tests.py
python3 -m unittest discover -s tools/level_editor/tests -v
node --test tools/level_editor/tests/*.test.js
```

Manual device/website checks:
- Create or duplicate a temporary editor level; select each difficulty,
  exercise blank and explicit overrides, validate and save.
- Find an object, spend a hint and zoom/pan; pause and resume, then save & exit.
  Close and relaunch the application or refresh the Web build; Continue Game
  should recover the same unfinished state.
- Play another unlocked level and switch back; verify independent progress.
- Cancel a restart, then confirm it; verify only that level resets.
- Complete a resumed level and verify no duplicate rewards.
- Move an unfinished test level to Bin and restore it. Check eligibility.
- In Settings, confirm the reset dialog clears both completed and unfinished
  levels, but leaves preferences alone.

Automated layout checks cover portrait and landscape pause controls. Actual
mobile browser/device behavior, appearance of the editor controls, and Web
storage persistence across browser reloads require manual verification.
