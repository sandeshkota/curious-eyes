# Step 90 verification report

Full Godot suite before final UI/rollback refinements:
~~~text
CONSOLIDATED TEST REPORT
==============================================================================

Test Suite                      Passed  Failed   Total      Time    Status
--------------------------------------------------------------------------
accessibility_comfort               67       0      67     3.00s      PASS
app_lifecycle                       80       0      80     3.74s      PASS
audio_system                        50       0      50     2.35s      PASS
backup_restore                      65       0      65     1.80s      PASS
branding                            26       0      26     1.22s      PASS
category_completion                 32       0      32     9.99s      PASS
category_selection                  38       0      38     2.21s      PASS
daily_challenges                    80       0      80     4.72s      PASS
difficulty_sessions                 73       0      73     1.96s      PASS
discovery_presentation              32       0      32     3.72s      PASS
downloadable_content                38       0      38     1.67s      PASS
editor_rotation                     18       0      18     1.43s      PASS
gameplay_async                      36       0      36     4.22s      PASS
gameplay_back                       36       0      36     4.16s      PASS
gameplay_back_layout                23       0      23     2.36s      PASS
gameplay_lifecycle                  42       0      42     3.61s      PASS
gameplay_memory                     12       0      12    15.90s      PASS
gameplay_modes                      53       0      53     5.14s      PASS
gameplay_progression                48       0      48    14.09s      PASS
gameplay_zoom                       36       0      36     1.14s      PASS
hint_system                         87       0      87     3.00s      PASS
home_screen                         48       0      48     3.56s      PASS
level_loader                        17       0      17     0.55s      PASS
level_selection                     38       0      38     2.44s      PASS
level_validator                     19       0      19     0.64s      PASS
mobile_presentation                 42       0      42     6.02s      PASS
multi_level                         68       0      68     5.90s      PASS
navigation_manager                  56       0      56     2.59s      PASS
onboarding_about                    65       0      65     5.29s      PASS
performance                         35       0      35     1.85s      PASS
persistent_progress                 16       0      16     0.68s      PASS
player_settings                     20       0      20     0.95s      PASS
player_statistics                   87       0      87     7.61s      PASS
registry_validator                  14       0      14     0.56s      PASS
release_metadata                    28       0      28     0.68s      PASS
replay_layout                       43       0      43     1.22s      PASS
reset_saved_progress                34       0      34     1.19s      PASS
rewards                            116       0     116     6.89s      PASS
scene_decorations                   34       0      34     1.44s      PASS
tap_feedback                        55       0      55     2.58s      PASS
target_validator                    26       0      26     0.86s      PASS
ui_refinement                       59       0      59     7.14s      PASS
world_access_back                   43       0      43     3.86s      PASS
--------------------------------------------------------------------------
TOTAL                             1935       0    1935

Test suites passed : 43/43
Test suites failed : 0
Assertions passed  : 1935
Assertions failed  : 0
Assertions reported: 1935
Script errors      : 0
Execution time     : 167.79 seconds
Assertion pass rate: 100.00%

OVERALL RESULT: PASS
==============================================================================

Detailed logs: /workspace/scratch/68172fde8a7e/project/build/test_logs
~~~

Focused rerun with final runtime and modal changes:
~~~text
CONSOLIDATED TEST REPORT
==============================================================================

Test Suite                      Passed  Failed   Total      Time    Status
--------------------------------------------------------------------------
category_selection                  38       0      38     2.20s      PASS
downloadable_content                38       0      38     2.55s      PASS
player_settings                     20       0      20     1.44s      PASS
ui_refinement                       59       0      59     6.84s      PASS
--------------------------------------------------------------------------
TOTAL                              155       0     155

Test suites passed : 4/4
Test suites failed : 0
Assertions passed  : 155
Assertions failed  : 0
Assertions reported: 155
Script errors      : 0
Execution time     : 26.74 seconds
Assertion pass rate: 100.00%

OVERALL RESULT: PASS
==============================================================================

Detailed logs: /workspace/scratch/68172fde8a7e/project/build/test_logs
~~~

~~~text
test_no_content_repo_in_game (test_content.ContentTests.test_no_content_repo_in_game) ... ok
test_revision_changes_preserve_old_archive (test_content.ContentTests.test_revision_changes_preserve_old_archive) ... ok
test_starter_required (test_content.ContentTests.test_starter_required) ... ok

----------------------------------------------------------------------
Ran 9 tests in 0.096s

OK
~~~
~~~text
test_stage_only_stamps_version (test_release.ReleaseTests.test_stage_only_stamps_version) ... ok
test_web_archive_integrity_and_missing_artifact (test_release.ReleaseTests.test_web_archive_integrity_and_missing_artifact) ... ok
test_web_preserves_custom_shell_and_excludes_private_dirs (test_release.ReleaseTests.test_web_preserves_custom_shell_and_excludes_private_dirs) ... ok

----------------------------------------------------------------------
Ran 12 tests in 0.008s

OK
~~~
~~~text
Ran 8 tests in 0.634s

OK
Backup: /tmp/tmpqhh3tq46/.godot/step76_backups/1798877765341569754/export_presets.cfg
Would apply: assets/backgrounds/garden.png.import
Would apply: assets/backgrounds/unused.png.import
Apply: assets/backgrounds/garden.png.import
Apply: assets/backgrounds/unused.png.import
~~~
~~~text
test_prepare_requires_an_enabled_registered_level (test_project_tasks.LauncherTests.test_prepare_requires_an_enabled_registered_level) ... ok
test_presets_validation_is_read_only (test_project_tasks.LauncherTests.test_presets_validation_is_read_only) ... ok
test_step_exit_and_import_errors_fail_closed (test_project_tasks.LauncherTests.test_step_exit_and_import_errors_fail_closed) ... ok

----------------------------------------------------------------------
Ran 8 tests in 0.067s

OK
~~~
~~~text
test_zone_validation_does_not_write_invalid_data (test_server.EditorTests.test_zone_validation_does_not_write_invalid_data) ... ok
test_actual_validator (test_server.RealGodotTests.test_actual_validator) ... ok
test_real_difficulty_profiles_and_overrides (test_server.RealGodotTests.test_real_difficulty_profiles_and_overrides) ... ok

----------------------------------------------------------------------
Ran 41 tests in 9.481s

OK
~~~
~~~text
ℹ tests 58
ℹ suites 0
ℹ pass 58
ℹ fail 0
ℹ cancelled 0
ℹ skipped 0
ℹ todo 0
ℹ duration_ms 1118.524313
~~~

Staged Android content filtering: 4 remote-only artwork files removed, enabled bundled fixture validated, pack-only export produced 8.4 MB PCK using Web preset for pack verification. No signed APK or actual HTTPS download tested.
