# Curious Eyes — Step 87: App lifecycle and crash recovery

Step 87 builds on Step 86. It keeps the existing save schema, backup files,
game controls, image assets and Android/Web export workflow.

## Install

1. Commit or back up your project and close Godot.
2. Extract this ZIP into the project root. Replace the matching files.
3. Open Godot and allow the new resource/scripts to import.
4. Run the new suite using `python3 tools/run_tests.py --suite app_lifecycle`.
5. Run `python3 tools/run_tests.py` for all isolated regression suites.
6. Re-export the Android APK and web build when ready.

No new autoload configuration, Android Studio, Gradle project, native plugin,
permission, external service or server is necessary. The lifecycle coordinator
is created once by the existing NavigationManager. The ZIP does not include
levels, registry, game artwork, export presets, project.godot, existing config
resources, user data or editor tooling.

## Behavior during an interruption

When a supported platform reports lost focus, actual app suspension, entry to
picture-in-picture, or a hidden browser document, gameplay stops accepting
input. Captured touch/mouse gestures and transient hint/tap effects are
cancelled. Previously spent hints, found objects and other game state remain
unchanged. The actual background pause and document visibility are independent
of ordinary focus, so recovering focus alone does not unlock the game if it
is still suspended or hidden.

The active adventure is checkpointed in its existing save record. This stores
found IDs, consumed hints and hint history, relevant mode/difficulty/rules,
layout, elapsed active search time, misses, memory countdown and the normalized
zoom/center. The same process supports the daily challenge using its dedicated
checkpoint. An active elapsed-only or miss-only attempt can be checkpointed;
a completely untouched level need not create a lifecycle checkpoint.

Only the first transition to inactive performs the normal checkpoint, even if
the platform sends both focus-out and pause. If that checkpoint fails, the
distinct pause event may retry before suspension. Foregrounding retries a
previously failed save; continued failures are retried at a bounded interval
during active operation. The current attempt remains playable and in memory.
The last valid disk snapshot remains intact on a handled write failure.

Music is paused without restarting the track. Pending effects are stopped,
and no new effects can play while inactive. The first gameplay frame on
return is deliberately skipped to prevent a long suspended-frame delta from
consuming search time, timed mode or memory preview time. Manual pause menus,
loading errors, completed games and failed modes remain in their prior logical
state. Foregrounding never restarts or reloads the current scene.

On supported desktop platforms, a window close request checkpoints once. The
Home Close App confirmation also attempts to flush pending progress before
exiting, with a retry message for failure. Browser pagehide/visibility changes
are monitored as best effort; browsers can terminate a page without giving it
time to finish a persistent file-system flush.

## Unexpected termination / restart

Regular discovery, hint, mode and periodic checkpoints remain active. The
existing `session_checkpoint_seconds` (normally 10 seconds) controls
periodic saving. A prior valid checkpoint can be resumed through the existing
Home Continue Game button, or by opening the saved adventure in its compatible
mode. Daily Challenge has its separate same-day checkpoint.

On startup the previous recovery order remains:
1. Valid current progress file.
2. Valid previous-generation backup.
3. Newest valid Step 86 recovery point, when enabled.

When a fallback is used, Step 87 marks that recovered snapshot for repair of
the primary on the next allowed save. Previous-generation backup files are
now staged and validated prior to replacement. Uncommitted staging files are
not treated as completed saves. A successful reset also removes normal save
staging files.

Rewards, mode outcomes and personal statistics are still recorded by the
existing terminal completion/failure logic. Lifecycle events do not call
terminal record functions. They flush/checkpoint the active state rather than
reloading it or re-awarding anything. Checkpoint and terminal snapshots share
the same save system.

A sudden process kill can happen without notification. In that case, only
progress that was successfully committed to persistent storage can be
recovered. A few seconds of time/zoom or other changes since the last valid
checkpoint can be lost. If primary and all backup generations are corrupted
or removed, recovery is impossible. The game does not claim zero data loss,
and does not save from a crash handler or treat incomplete attempts as wins.

## Memory management

Safe memory trimming drops the bounded preview LRU and, while inactive, the
browser scheduler's own thumbnail references. Preview schedulers stop loading
while the app is inactive and rebuild visible tiles on return. While active,
only nonvisible thumbnail owners and the cache's references can be released.
Active gameplay background, target, decoration and tray textures, audio
preferences, and in-progress synchronous texture batches are not destroyed.

Godot's native OS memory warning is supported. On Android 4.8 builds, the
coordinator attempts to use the built-in AndroidRuntime/JavaClassWrapper
integration to register ComponentCallbacks2 with the application context.
Its onTrimMemory (level >= 10, including UI-hidden) and onLowMemory callbacks
defer the safe trim to the Godot thread. The proxy is retained for the lifetime
of the coordinator and unregistered on exit. If the platform bridge is absent
or registration fails, proactive cache trimming on backgrounding remains
available. Android OS releases differ in which memory callbacks are delivered.

On Web the coordinator uses JavaScriptBridge for visibilitychange, focus,
blur, pagehide and pageshow events. There is no network access or collection of
user data. If the browser hooks are unavailable, existing engine notifications
and regular checkpoints remain applicable.

## Developer configuration

Open `resources/lifecycle_config.tres` in Godot's Inspector.

| Property | Default | Meaning |
|---|---|---|
| pause_on_focus_loss | true | Suspend on ordinary application/window focus loss. Actual background or hidden document always suspends. |
| checkpoint_on_background | true | Enable interruption/close checkpoint handling and retry. |
| trim_previews_on_background | true | Release safe cached thumbnails on inactive transition. |
| trim_previews_on_memory_pressure | true | Respond to supported memory-pressure callbacks. |
| android_memory_callbacks | true | Attempt Android runtime callback registration at app start. |
| web_visibility_tracking | true | Register browser focus/visibility callbacks at app start. |
| repair_recovered_progress | true | Schedule a fresh primary snapshot after automatic fallback recovery. |
| save_retry_seconds | 3.0 | Delay between failed-save retries (1–30 seconds). |

Existing game_config.tres options remain authoritative:
- unfinished_sessions_enabled disables playable unfinished-session storage.
- persistent_progress_enabled disables persistent play progress.
- automatic_progress_save governs whether automatic checkpoints and recovery
  repair flush to disk. An automatic checkpoint can still exist in memory
  when automatic disk saving is turned off. Explicit Save & exit retains its
  existing explicit flush semantics.
- session_checkpoint_seconds determines the regular active checkpoint cadence.
- Step 86 backup_config.tres controls independent recovery history/portable
  backups and retains its original behavior.

Hidden settings → Performance diagnostics reports lifecycle status, checkpoint
attempts, last checkpoint status, memory trim count, and whether Android or
browser hooks were registered. This is a local, on-demand diagnostic, not
telemetry.

## Manual device checks

1. Android: start a level, find an object, zoom, and use a hint. Switch to
   another app, lock/unlock the screen and return. Verify music, touch, zoom,
   hints, found targets and timer. Repeat while the game's own pause popup
   is open and after a completed game. Check a timed and a memory level.
2. Android: after making a checkpoint, stop the app from Android settings or
   remove it from recents, then restart and press Continue Game. Confirm the
   last committed discoveries and hint budget are restored but no reward is
   issued for merely resuming. Perform destructive tests only on dev saves.
3. Hidden performance diagnostics: check Android memory callbacks registration
   on the real APK. Switch the app into the background and verify memory trim
   counts. If ADB is already available, optionally use the platform's memory
   trim test command for the app package on a device that supports it.
4. Web: while playing, switch browser tabs/windows. Wait, then return and
   confirm timed/memory countdown and search time did not advance. Try a
   reload after a normal checkpoint; test closing/reopening the browser.
5. Verify an in-progress daily challenge saves and resumes for the same day.

The Godot 4.8 headless suite exercises simulated lifecycle event order,
interruptions, active timers, audio gate, storage failures, retry throttling,
daily/mode checkpoint recovery, safe preview cache release, callback routing,
backup repair and deduplication. It does not execute the JNI bridge on a real
Android device or the browser JavaScript hooks inside an actual web export.
These platform integration checks are still required before release.

## Reference

- Godot 4.8 MainLoop notifications:
  https://docs.godotengine.org/en/4.8/classes/class_mainloop.html
- Godot 4.8 Android runtime and JavaClassWrapper integration:
  https://docs.godotengine.org/en/4.8/tutorials/platform/android/javaclasswrapper_and_androidruntimeplugin.html
- Android ComponentCallbacks2:
  https://developer.android.com/reference/android/content/ComponentCallbacks2
