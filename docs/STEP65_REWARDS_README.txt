CURIOUS EYES — STEP 65: REWARDS AND ACHIEVEMENTS
==============================================

A complete, local, child-friendly reward collection, based on the project
through Step 64 (top-bar hint control). This does not depend on the planned
audio milestone.

INSTALL
-------
1. Commit/back up your current project and, if desired, your local progress.
2. Extract this ZIP directly into the curious-eyes project directory
   (containing project.godot), preserving relative paths.
3. Replace the included existing scripts/scenes when prompted. If you
   independently edited those files after Step 64, merge those changes
   instead of overwriting your newer files.
4. Open Godot and wait for script/scene scanning to finish, or run:

   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . --editor --import

   If Godot is on PATH, you can instead use:
   godot --headless --path . --editor --import

5. Run the consolidated test runner:

   python3 tools/run_tests.py

   Verified: 824/824 assertions, 20/20 suites, zero script errors
   using Godot 4.8 headless. The new test suite contributes 116 assertions.

   To run only the new suite:
   godot --headless --path . --script res://tests/test_rewards.gd

   The 116 checks include migration, replay protection, world expansion,
   archive restoration, save backup, UI navigation, responsive layout,
   completion overlays, config toggles, and existing cards.
   Production-mode automatic saving and restoration across independent
   restarts were additionally smoke-tested with an isolated user data path.

GAMEPLAY REWARDS
----------------
- Three stars per distinct successfully completed level, regardless of
  hints, wrong taps, completion duration, or difficulty. This matches the
  existing three-star completion graphic. No timed or streak-based scoring,
  loot boxes, virtual purchases, or reward penalties.
- Replaying a completed level is always permitted but does not produce
  additional stars, trophies or duplicate achievement awards.
- A world trophy is earned when all enabled levels of a non-empty world
  are completed. Earned trophies are permanent; more levels added later
  do not revoke an existing trophy.
- Badges unlock automatically on distinct level/world milestones.
- A gentle text summary of newly earned rewards appears inside the
  existing completion overlay. The animation, Next Level, Replay, back
  navigation, and world-completion behaviour remain intact.
- The existing completed-level cards show "3 stars"; earned-world cards
  show "Trophy earned". No changes to actual level or category JSON.

MY REWARDS
----------
The Home Screen now has a My Rewards button. The scrollable collection
shows three summary totals (stars, trophies, badges), world trophy cards,
and achievement cards with a progress bar and earned state. One-column
portrait and two-column wider layouts adjust to the available width.
Future badge goals are displayed only when enough content exists, or
the badge has already been earned. Historical trophies remain visible
even if a world is removed or disabled.

ACHIEVEMENT CATALOG
-------------------
First Adventure   - 1 unique level
Curious Explorer  - 3 unique levels
Keen Eyes         - 5 unique levels
Super Explorer    - 10 unique levels
Master Explorer   - 20 unique levels
World Explorer    - 1 world trophy
World Wanderer    - 2 world trophies
World Champion    - 5 world trophies

With the current four levels and two worlds, four badges are attainable:
First Adventure, Curious Explorer, World Explorer, World Wanderer.
The catalog is defined in scripts/core/reward_catalog.gd. Use stable,
unique IDs when adding goals. Earned badge IDs are retained across updates.

CONFIGURATION
-------------
Open resources/game_config.tres in Godot's Inspector, expand Rewards:

  rewards_enabled                    true
  reward_completion_summary_enabled  true

The first switch hides the reward UI and prevents opening the reward screen
from Home. It does not erase earned progress; the reward collection continues
to be derived/tracked from level completion so it can be restored later.
The second switch hides just the completion award summary.

Stars are deliberately a fixed three per unique completed level defined
in RewardCatalog.STARS_PER_LEVEL. Altering that rule would change the
calculated historical star total, so it is not a normal player setting.

SAVE COMPATIBILITY
------------------
Existing user://progress_v1.json remains in schema version 1. The optional
"earned_worlds" and "earned_badges" arrays are added alongside "completed".
The same atomic temporary-file/save-backup flow stores level and reward
data together. Existing progress is never reset during migration. On first
load, eligible rewards are backfilled from existing completion records;
if an earlier world was already expanded before this update, old saves
contain no history to reconstruct its previous trophy unless all current
enabled levels are already complete. Rewards are device-local, just like
existing progress. There is no cloud synchronization or account system.

Malformed optional reward fields are independently normalized without
discarding valid completed IDs. Existing valid backup recovery remains.
On save failure, earned rewards remain in the current session and the
dirty snapshot can be retried by automatic saving. Do not delete your
existing progress file to install this update.

FILES
-----
Only new/modified source and scene files are included. New scripts have
their Godot .uid metadata. This update does not change project.godot,
resources/game_config.tres, existing assets, hint settings, audio settings,
export presets, or level registry. The collection reuses existing star,
trophy and checkmark assets, so no new image import is required.

MANUAL CHECKS
-------------
1. Play a level not previously completed. On completion, verify 3 stars
   and applicable new badge message. Use a hint or make a wrong tap first
   to confirm rewards are not reduced.
2. Replay the same level; no extra stars or duplicate award message.
3. Complete an entire world; verify trophy and appropriate badges.
4. Return Home > My Rewards and verify totals and card states.
5. Close/relaunch the game; earned rewards should persist.
6. Verify the completed-level and world cards have reward information.
7. Check portrait and landscape/mobile web and Android appearance.
8. Turn off rewards/completion summary through GameConfig, reopen screens
   and verify the corresponding UI is hidden without deleting progress.

Headless automation verifies state, navigation, layout bounds, and
persistence; native mobile/web visual appearance still needs manual smoke
testing on your device.
