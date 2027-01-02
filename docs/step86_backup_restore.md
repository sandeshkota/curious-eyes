# Curious Eyes — Step 86: Progress backup and restore

Step 86 adds fully offline portable progress backups and bounded local recovery
history on top of Step 85. Step 84 remains deferred.

## Install

1. Commit or back up your current project; close Godot.
2. Extract the ZIP into the project root, replacing matching files.
3. Open Godot and allow new scripts/resources to import.
4. Run `python3 tools/run_tests.py --suite backup_restore` for Step 86, or
   `python3 tools/run_tests.py` for the complete isolated regression suite.
5. Re-export the Android APK and web build using your existing workflows.

The ZIP does not contain actual levels, registry, artwork, existing
configuration resources, export presets, project.godot, player data or
editor tooling. No new autoload, Android permission, server, database or
third-party package is required.

## Player workflow

Home → Settings → Advanced settings → Saved data → Backup & restore.

- **Export backup file** saves a dated JSON file using the native file dialog
  on supported Android/desktop builds. On web it requests a browser download.
  Move the file to a safe folder or another device using your preferred file
  transfer method. The game does not upload it.
- **Import backup file** selects a JSON backup. A read-only preview displays its
  date (UTC), completed levels, unfinished sessions, awards, daily completions
  and completed runs. It does not modify progress until you choose Restore.
- **Copy or paste backup text** expands a fallback transfer method. Copy your
  backup text, or paste an existing backup and choose Review pasted backup.
  This is useful if a platform or browser restricts the native file picker or
  clipboard interface. You can select/copy/paste directly in the text field.
- **Create recovery point** creates an extra local recovery point immediately.
  Review any existing local recovery point using the same confirmation flow.
- Back stays at the bottom; swipes scroll the content. Android Back dismisses
  a restore confirmation before returning to Settings. Existing safe-area
  and light/dark styling are used.

## Data included and restore policy

Portable files include unique campaign completions, earned trophies and
achievements, unfinished sessions, gameplay-mode results, daily challenges and
streak history, player statistics/personal records, and saved world-code grants.
They do not include imagery, levels, the editor, audio or user preferences.

Restore replaces play progress rather than merging completions and statistics.
The existing current in-memory progress is written to a local recovery point
before either live save generation is changed. If writing that recovery point
fails, restore is aborted. The primary and previous-generation backup are
staged/validated before replacement; on a handled write failure the old primary
is retained and the previous backup is rolled back. Rewards may be reconciled
against installed content after restoration.

Existing world unlocks are preserved. Imported world grants are accepted only
when their digest matches the category in the installed registry; a missing,
disabled or changed-code world cannot be unlocked by an incompatible grant.
Imported matching grants are stored with the progress snapshot and are applied
when progress is reloaded. Offline codes are not authentication or payment
entitlements.

Unfinished sessions remain subject to the existing level/rule fingerprints:
changes to target artwork/layout or difficulty rules can invalidate a session
even if its backup was valid. Older histories remain attached to stable IDs.
Keep level IDs stable and use compatible game builds on both devices.

The game does not export preferences such as difficulty, dark mode or volume.
A backup is not encrypted or signed; the SHA-256 checksum detects accidental
corruption, not deliberate alteration. Keep your backup files private.

## Configurable recovery policy

Open `resources/backup_config.tres` in Godot.

| Property | Default | Meaning |
|---|---:|---|
| enabled | true | Master feature switch; hide the transfer UI and disable new portable/recovery copies when false. |
| automatic_backups_enabled | true | Create a local recovery point after an eligible successful progress save. |
| max_recovery_points | 5 | Retain 1–20 newest local points; prune older points when recording a new one. |
| automatic_interval_minutes | 60 | Minimum interval between automatic recovery copies (0–1440 minutes). Unchanged snapshots are skipped. |
| max_backup_bytes | 4194304 | Maximum portable file size; clamped to 64 KiB–8 MiB. |

Manual recovery points and the mandatory pre-restore copy are allowed
when automatic copies are disabled. Both count towards retention. The existing
`persistent_progress_enabled` setting must be enabled for the transfer screen.
If recording an optional automatic point fails, a valid normal progress save
remains successful.

## Storage and migration

- `user://progress_v1.json`: existing current snapshot (schema version 1).
- `user://progress_v1.json.bak`: existing previous-generation fallback.
- `user://progress_v1.json.recovery/`: checksummed local recovery points.

Normal load tries the primary, then the previous generation, then newest valid
history point (when backup feature is enabled). Damaged files are skipped.
There is no background upload or network synchronization.

Each portable file contains a format ID, envelope version, creation time,
serialized progress JSON, and SHA-256 of that payload. A legacy raw version-1
progress JSON file can also be reviewed; missing new fields are initialized.
Unknown future formats, malformed data, incompatible field values, incorrect
checksums and oversized files are rejected. If a receiving build's configured
record cap is smaller than the backup's history, raise that cap before
importing rather than silently dropping records.

Reset all progress clears the primary/previous generations and removes local
recovery points so earlier play history cannot reappear through automatic
recovery. Preferences and already accepted world grants remain. Exported
external files remain wherever the player saved them.

## Device checks before release

- Complete a level, start another, and use an existing world code. Export on
  Android; import the file in a compatible fresh development installation or
  web browser. Confirm the preview, restore and restart the app.
- Verify cancel and Android Back leave the old state intact; try a damaged file.
- Use manual recovery points, restore an earlier one, and check the
  pre-restore copy is available. On disposable development data, test reset.
- Verify the native Android document picker can write/read the chosen location.
  If the device restricts file access, use Copy or paste backup text.
- Check dark/light mode, touch scrolling, text transfer, and the footer row.
- Test browser download/upload in the actual deployed web build.

Godot headless tests exercise validation, migration, saved data, history,
failure recovery, and navigation. Physical Android, iOS and deployed browser
file-picker behavior must be checked on the exported apps.
