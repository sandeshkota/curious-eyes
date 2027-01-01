# Curious Eyes — Step 85: Player statistics and personal records

Step 84 (additional gameplay modes) is intentionally deferred. This patch assumes
Step 83, including the Step 81 back-button and branding updates and Step 82.

## Install

1. Commit or back up the current project, then close Godot.
2. Extract this ZIP into the project root and replace the matching files.
3. Reopen Godot and wait for import.
4. Run `python3 tools/run_tests.py` for the isolated regression suite, or
   `python3 tools/run_tests.py --suite player_statistics` for the new suite.
5. Re-export Android/Web when ready. No changes to Android SDK, CI, editor server
   or export presets are needed for this step.

No levels, categories, backgrounds, object images, existing configuration
resources, player save files, project.godot or export presets are included.
No extra autoload, scene setup, third-party library or network service is needed.

## Player experience

- Home → **My Stats**, in the existing secondary link row.
- All modes or an individual game mode (including Daily Challenge).
- Lifetime completed and unsuccessful runs; number of objects found; incorrect
  taps; hints used; tap accuracy; active search time; perfect runs.
- Existing unique campaign completion count, completed daily challenges and best
  daily streak remain visible, independently of the new counters.
- Personal records per level, mode, difficulty, target count, and comparable
  puzzle/rule signature. Shows fastest completion, fewest misses, fewest hints,
  completed runs and perfect runs. The records are individual bests; they need
  not all have occurred in the same attempt.
- A discreet “Personal record set!” or “New personal best!” message appears on
  successful gameplay completion, not as an additional reward.
- Scroll with touch or mouse; Back stays at the bottom. Uses existing light/dark
  theme and display safe-area layout. Android system Back follows game navigation.
- No public competition, accounts, analytics, telemetry or network access.

## Definitions and replay behavior

A finished attempt is a completed level or a timed/miss-limit loss. Replay is a
new attempt; it can improve records, but it cannot farm campaign stars, world
trophies, daily rewards or existing achievements. Exit/restart of an incomplete
level and the tutorial do not contribute to the lifetime totals.

Search time includes the active search portion of finished attempts; pauses,
background time, memory preview and artificial miss penalties are excluded.
Accuracy is total objects found / (objects found + incorrect gameplay taps),
not an average of individual run percentages. It is not affected by UI taps,
pinch zoom, tray scrolling, or taps rejected outside the playable region.
Hint-assisted discoveries count as discoveries. A perfect run is a successful
run with no misses and no hints. Failed runs can add discoveries and elapsed
search time, but cannot establish or improve a personal record.

Personal best time uses the existing mode's gameplay timer (including configured
miss penalties), so records reflect the challenge rules. Random layouts from the
same authored level pool and rules share a record; different daily dates are
separate records. Major level content edits or rule changes create a new record
rather than replacing a record achieved under other conditions. Historical
records can remain visible after a level is renamed, moved, disabled or deleted.
These are personal offline records, not proof of a competitive result.

## Configuration

Open `resources/statistics_config.tres` in Godot's Inspector.

| Property | Default | Meaning |
|---|---|---|
| enabled | true | Enable new tracking and show My Stats on Home. Turning this off keeps previously stored statistics. |
| records_enabled | true | Maintain and display personal records; lifetime counters still work when false. |
| show_personal_best_on_completion | true | Show small personal-record feedback at successful completion. |
| max_records | 500 | Bound the saved personal-record entries (1–2000). Least recently updated entries are removed first; ties are deterministic. Lifetime counters are unaffected. |

Lowering max_records can prune old individual bests on loading or recording.
This setting does not delete campaign history, daily history or achievements.

## Save compatibility and lifecycle

The optional versioned `statistics` member of `user://progress_v1.json` lives
inside the existing atomic save/backup system. No new player file is required.
Detailed counters begin with Step 85: past accurate counts, time and hints
cannot be inferred from old completion data. Old campaign, daily, mode, reward
and session data is retained. A malformed optional statistics field is normalized
separately from the rest of progress. Lifetime counters are accumulated by mode;
personal records are bounded. No unbounded individual-attempt history is stored.

Normal and daily completed attempts commit with their respective progress and
session removal. A finished timed/miss-limited loss clears its failed checkpoint
and records its outcome in the same progress generation. A successful save
retry flushes the same in-memory snapshot instead of adding another attempt.
When a run resumes, saved time, hints, misses and discoveries contribute once
when the attempt finishes. Existing persistent-progress and auto-save behavior
still governs disk storage (with explicit exit/replay/recovery flushes).

Settings → Reset all progress → Confirm clears statistics with all existing
progress, including the recovery generation. The existing settings and unlocked
world codes stay intact. Cancel preserves all of it.

## Manual checks on your phone

- Home row fits the screen, including camera/safe area; tap My Stats.
- Verify light/dark mode, finger scrolling, mode filter, bottom Back and Android Back.
- Complete a level with one miss/hint, replay faster without hints, and verify
  counters and personal-best feedback. Verify the star total does not increase again.
- Save and exit mid-level: stats should not change until the resumed run ends.
- Finish or fail a timed run, then try today's daily challenge and replay it.
- Close/reopen the app and check stats, then test confirmed reset on a disposable
  development save if desired.

The automated suite runs on Godot 4.8 headless; it does not verify physical
Android/iOS device rendering or exported package installation.
