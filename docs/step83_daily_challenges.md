# Curious Eyes — Step 83: Daily challenges

## Install

This patch assumes Step 82 (including Step 81 fixes and the branding update).
Back up or commit your current working tree, stop the editor server and close Godot.
Extract the ZIP at the project root, replacing matching files. Open Godot and wait
for import. Restart the editor server and hard-refresh its browser page.
Run `python3 tools/run_tests.py` to test against the frozen regression fixtures.

The patch does not contain or replace the registry, level JSON, art, existing
configuration resources, project.godot, export presets, or player save files.
The new daily challenge config is `resources/daily_challenge_config.tres`.
Editor code stays under `tools/level_editor/` and must remain excluded from exports.
Because this step changes runtime code, rebuild your Android and web exports to ship it.

## What players can do

- Open Daily Challenge directly below Play on Home. It is independent of the normal
  game's mode picker and difficulty preference, so the common daily puzzle doesn't
  change when a player changes their preferences.
- See today's date, the selected background, target count, hints, and statistics.
- Start, use hints, save and exit, resume, or restart today's unfinished puzzle.
- Complete it once for the day's completion credit. Replay the same puzzle on that
  date for fun without earning more credit. The completion overlay returns to Daily.
- See completed-day history (first 30, with Show more), elapsed time and hints used.
- Track current and best consecutive-day streaks and total completed days. A missed
  day interrupts the current streak; no previous completion, best streak or badge
  is taken away. Daily badges are shown separately in My Rewards.
- Reset all daily records and unfinished sessions with the existing confirmed
  Reset Progress action; settings and unlocked world codes stay unchanged.

No network service, account, leaderboard, online clock, or notification is needed.
Each device uses its local calendar day. The same date, eligible content, runtime
version, and daily rules produce the same selected puzzle and layout. A started game
keeps its original date through midnight. The next visit to Daily selects the new
date; unfinished play from the previous day cannot be resumed normally. Completed
past days remain in history, but only today's challenge is playable from the menu.

## Configuration

Open `resources/daily_challenge_config.tres` in Godot's Inspector.

| Setting | Default | Meaning |
|---|---|---|
| enabled | true | Show the daily feature on Home and allow selection. |
| revision | 1 | Shared seed/version; change intentionally to rotate the schedule and invalidate existing pins. |
| target_count | 20 | Maximum number of targets; 0 uses the authored count up to 100. |
| minimum_targets | 1 | Minimum playable target count. Raise when enough full levels are available. |
| hint_limit | 3 | Per-attempt hint budget, 0–20. The global hints feature must also be enabled. |
| difficulty | explorer | Daily touch assistance profile (original/relaxed/explorer/expert). |
| eligible_categories | empty | All eligible public categories; otherwise list category IDs. |
| rewards_enabled | true | Allow new daily badges, provided the global rewards feature is enabled. |
| achievements | array | Configurable stable achievement IDs, titles, metric (days or streak), goals. |

Defaults award badges at 1, 7, and 30 completed days, and best streaks of 3 and 7
days. Keep achievement IDs stable. Adding a new goal can award it on a subsequent
load or completion if the existing history satisfies it. Removing a definition
hides its row, but its earned ID remains saved.

Daily uses untimed picture clues and no campaign credit even when the normal game
is set to another mode. There is no separate daily difficulty dropdown for players;
the shared rules prevent local difficulty choices from changing the common puzzle.
Daily supports the existing zoom, feedback, comfort, sound and theme settings.
Default target limit is a cap, not a promise of 20 targets: levels with fewer
authored safe targets use their available count.

## Editor eligibility

In the editor's level library:
- Edit world → Include in daily challenges.
- Each registered level has a Daily: On / Daily: Off toggle.
- Both the category and the level must normally be enabled and daily-eligible.
- Hidden/code-locked worlds, Bin entries, disabled levels and unregistered drafts
  are excluded, even if a particular player has redeemed a world code. This keeps
  the daily schedule independent of player progress. Existing public registry
  entries default to eligible unless explicitly opted out.

The controls update optional `daily_challenge_enabled` booleans in the existing
registry. The server uses version checks, validation and backups, just as it does
for other registry operations. World/category moves and Bin restores preserve
the level registration's flag. Eligibility changes take effect in the next
game export (or next registry load in development).

## Selection and persistence

Sort eligible levels by stable ID; a calendar-day index and revision rotate over
the pool. The selection skips invalid/unavailable levels. A SHA-256-derived seed
selects target subsets and available authored replay positions. Ordinary levels
without alternate slots retain their original positions. Identical dates can
produce identical arrangements if the authored content has limited variety.
No arbitrary unsafe placements are invented on the device.

Start pins the selected level and signature. If content, shared rules or
eligibility change so the pinned puzzle cannot be reproduced, the app reports
it unavailable for that day instead of replacing it or deleting history. This
protects score consistency across updates. Timezone or manual date changes affect
the local schedule; this is an offline feature, not a tamper-proof competition.

The optional `daily` member of the existing v1 save snapshot stores an active
challenge, completed date records, and earned daily badge IDs. It is normalized
on read, saved through the existing atomic snapshot/backup mechanism, and cleared
from both generations on confirmed reset. Old saves without the member remain
compatible. Campaign progress, campaign sessions, campaign rewards and selected
campaign level are not modified by daily gameplay.

## Manual checks on your Mac and Android

1. Home → Daily Challenge; check both themes and portrait safe areas.
2. Find an object and use a hint. Back → Save & exit; reopen and confirm the same
   puzzle, discoveries and hint budget. Restart and confirm the budget resets.
3. Complete; check Daily history and My Rewards. Replay and confirm no duplicate
   completed day or badges; ordinary Play should still use your previous campaign.
4. Turn Daily Off for a level and for a category in the editor; confirm flags in
   the registry and preview the next game load. Test with no eligible levels.
5. Confirm Reset Progress clears the daily records along with other progress.
6. Optionally test an overnight date transition in an isolated test device/account.
   Do not change your main device's date just to test this; it can affect other apps.

Automated verification uses Godot headless tests, Python editor tests and Node
tests. Visual rendering on a physical device and live browser UI remain manual
checks; the development environment has no usable graphical display/browser.
