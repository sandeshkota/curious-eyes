# Step 79 — Gameplay modes

## Installation

This update builds on Step 78. Commit or back up your project first. Close Godot, extract the ZIP into the folder containing `project.godot`, and replace the included files. Reopen Godot and allow it to import the new shader and resources.

This is an incremental patch, not a full project. No existing level JSON, level registry, images, editor files, export presets, `game_config.tres`, difficulty profiles, audio, settings or player save files are replaced. Existing level editor and production exporters continue to work.

## How to play

Choose **Mode** above Play on the Home screen or above the levels in Explore Worlds. The selector remembers your choice. The legacy level-selection screen also offers the selector. Difficulty is still a separate setting.

| Mode | Behavior | Default |
|---|---|---|
| Classic | Picture and name clues, find in any order | Existing game rules |
| Time Challenge | Find all objects before the countdown finishes | 120 seconds |
| Word Hunt | Names only, no object images in the tray | No countdown |
| Silhouette | Solid shapes based on the alpha channel of the sprite | No names or object colors |
| Memory | Inspect the clues first, then find them without the clue tray | 12-second preview |
| Sequential | Only one clue at a time; other objects cannot be found ahead of it | Authored target order |

Memory's preview is a separate phase. Taps on the artwork cannot find objects during it. After it ends, the tray displays a neutral message and the normal top bar tracks progress. All modes retain the existing zoom/pan, hitbox tolerance and comfort settings. Timers freeze while the game is paused, the app is unfocused/backgrounded, or an overlay is blocking the game. Retry resets the attempt. A timeout or optional miss limit shows a non-punitive retry screen and awards no completion.

The independent How to Play practice scene always uses Classic rules.

## Configuration

Edit `resources/gameplay_modes.tres` in Godot's Inspector or as text. The `profiles` dictionary is keyed by stable mode IDs:

`classic`, `timed`, `word`, `silhouette`, `memory`, `sequential`.

Do not rename IDs or their behavior. You can change labels and descriptions freely.

| Property | Default | Meaning |
|---|---|---|
| enabled | true | Show this mode in the selector |
| label | Mode name | Visible selector and status text |
| description | Mode instructions | Short instructions below the selector |
| target_count | 0 | Use the full authored target count; positive values cap it (up to 100) |
| hint_limit | -1 | Inherit the existing difficulty/level hint rules; 0 removes hints; 1–20 overrides budget |
| time_limit_seconds | 120 for timed; 0 otherwise | Countdown in seconds; 0 turns it off except for Time Challenge |
| memory_seconds | 12 | Memorization duration for Memory only (1–120 seconds) |
| miss_penalty_seconds | 0 | Optional seconds deducted per resolved incorrect tap when a countdown is enabled |
| miss_limit | 0 | No miss limit; positive value ends the attempt after that many misses |
| campaign_credit | true | Completion also counts toward shared campaign unlocks, stars and trophies |
| achievement_goal | 3 for new modes; 0 for Classic | Distinct completed levels required for the mode Master badge; 0 disables the goal |

For example, in the `timed` dictionary:

```
"time_limit_seconds": 90,
"hint_limit": 2,
"miss_penalty_seconds": 3,
"miss_limit": 0,
"target_count": 15,
"achievement_goal": 5
```

No miss penalties or limits are enabled by default, in keeping with the relaxed design. Global hints must also be enabled before a per-mode budget can be used. A disabled selection falls back to an available mode; if every mode is disabled, Classic is retained as a safety fallback.

Mode caps never increase authored object counts. For fixed levels, a cap uses the first N authored targets; for randomized levels, the existing safe placement solver chooses N targets from the authored pool. No level files or placements are rewritten. Silhouettes are derived at runtime from existing transparent sprites; shape-only targets use their existing hitbox geometry. No new art is required.

## Progress, sessions and rewards

- Classic remains the shared campaign view, including previously earned completion data. Other mode completions are tracked independently.
- Each mode and level has its own unfinished snapshot. Switching modes does not erase another mode's discoveries.
- Continue and level tiles use the selected mode; global level unlocking remains shared.
- Sessions retain difficulty, layout, found objects, used hints, zoom/pan, elapsed time, misses and the remaining Memory preview. The existing settings and progress schema stay at version 1. Legacy Classic checksums and keys remain accepted by default.
- Changing the content or effective session rules can invalidate that unfinished session; cosmetic labels, reward goals and campaign credit do not invalidate it.
- Every successful mode run records wins, best active search time and fewest misses. Best values are stored separately and may come from different runs. Time does not include the Memory preview; countdown penalties do count against recorded elapsed time.
- Shared campaign stars and world trophies are still only awarded once. With campaign_credit=false, a mode records its own success but does not unlock the next campaign level unless it was already unlocked.
- New modes have a configurable Master badge earned once after the required number of distinct levels. My Rewards has a separate Game modes section.
- Reset Saved Data clears every mode's progress, sessions, records and badges together. Reset Preferences restores the default mode.

## Verification

Run the dedicated suite:

```bash
python3 tools/run_tests.py --suite gameplay_modes
```

Run all suites:

```bash
python3 tools/run_tests.py
```

The tests use the existing isolated regression fixtures; your authored levels and player data are not modified. Test both Android portrait and Web manually before publishing: choose each mode, try a successful find, change orientation if supported, pause/resume, intentionally miss, retry after failure, and verify the selected mode's level status on Explore Worlds. Test Memory with a larger level and adjust its preview duration if needed. A physical Android or iOS device was not used for verification here.
