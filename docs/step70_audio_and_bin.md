# Step 70 — Audio and recoverable level deletion

## Install

Close the running game and stop the level editor server. Extract the Step 70
ZIP into the existing project root (the folder with project.godot), replacing
the listed files. Open the project in Godot and allow the six audio assets to
import before running the game or tests. Restart the local level editor server:

```bash
python3 tools/level_editor/server.py
```

Refresh http://localhost:8765 (or the configured port). Existing levels,
registry, game configuration, project settings and export presets are not
replaced by this patch. Commit your project first so that you have a backup.

## Audio

The original audio assets are in `assets/audio/`: a gentle, approximately
29-second looping Ogg music track and five short WAV cues for found objects,
incorrect taps, hints, level completion and newly earned rewards. The total
source audio size is approximately 400 KB. The music and effects use separate
players; effects do not accumulate or overlap. A newly earned reward uses the
reward cue in place of the ordinary completion cue. Effects stop when changing
levels or leaving gameplay. Audio pauses when the application loses focus or
is suspended; in Web builds audio starts only after user interaction.

Settings has independent Music and Sound effects toggles and volume sliders.
The defaults are music on at 35%, effects on at 55%, and incorrect-tap sound off
(the latter has its own optional toggle). These settings are saved with the
existing player preferences, and resetting saved game progress does not reset
them. Incorrect taps retain the existing visual feedback settings.

To customize audio, open `resources/audio_config.tres` in Godot's Inspector:

- Enabled: master developer switch.
- Default Music: replace the background track with another original or
  authorized AudioStream.
- Category Music: optionally map any registry category ID to a different
  track. The default plays when no category override is selected.
- Effects: replace any stream using these keys: found, miss, hint, complete,
  reward. An absent stream is silent.
- Music Gain Db / Effects Gain Db: default output trim of -8 / -6 dB.
- Minimum Effect Gap: minimum time before another cue (default 0.08 seconds).

There is no need to change gameplay code to replace audio assets. The audio
manager is created by the existing SettingsManager; no new autoload setup
is required. On each target platform, check sound quality, music loop transitions,
volume balance, interruption handling and the first tap in a Web build.

## Bin (editor only)

1. Open a saved level in Categories & levels, then use **Move to Bin** in
   Level details. Save pending edits first. Confirm the action.
2. The level is removed from the playable registry and its JSON is removed
   from the normal levels directory. It remains recoverable in a collapsible
   **Bin (editor only)** group at the end of Categories & levels.
3. Click **Restore** to recover the identical ID and original level file.
   Choose the original category, another category, or Unregistered. When
   restoring to the original category, the editor retains its original order
   (as far as the current list permits) and enabled status.
4. Choose **Delete permanently** to remove the archived level. Type the
   exact level ID to confirm. This is not a recoverable editor action.

The Bin is persistent on disk in `tools/level_editor/bin/`. Keep that folder
if you want to preserve the ability to restore levels; include it in your
private project backups or version control as appropriate. The archive
contains the original level file bytes, path, category entry and position.
A small `tools/level_editor/retired_level_ids.json` file records permanently
deleted IDs so that new levels cannot accidentally inherit saved progress
from an old ID. Keep it with your project.

Shared artwork, prior Git history, earlier editor backups, achievements and
player progress are not deleted. Removing a level from a category can change
its completion/unlocking requirements; restoring the same ID retains the
existing player's completion history. Permanently deleting a level does not
automatically clean unused art or erase past versions/backups.

The editor validates the registry before registered level changes, uses
atomic file writes, and rejects stale requests, conflicting IDs and paths.
If interrupted during a multi-file change, a conflicting archive may remain:
do not overwrite the active file; inspect the Bin and existing backups and
resolve the conflict before retrying.

The Bin and retired-ID metadata reside under the editor's existing ignored
directory and export exclusion. They are not categories in the game.
Binned level JSON is not present in the regular levels directory. Ensure every
export preset still excludes `tools/level_editor/*`:

```bash
python3 tools/level_editor/server.py --check-exports
```

## Automated verification

```bash
python3 tools/run_tests.py
python3 -m unittest discover -s tools/level_editor/tests -v
node --test tools/level_editor/tests/*.test.js
```

A temporary project copy was used for a real Godot registry validation and Web
resource export check: the archived level and editor Bin were absent from the
export and the level was restored byte-for-byte. No existing project level was
deleted by testing. The release still needs a manual editor-browser workflow
check and listening/device tests.
