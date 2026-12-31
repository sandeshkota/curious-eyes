# Step 73 — Regression test isolation

## Why this was necessary

The original test suites assumed Everyday World always contained Garden, Toy
Room and Farm, and that Nature Adventures always contained only Beach.
Adding a second level to Nature Adventures or moving/deleting Farm changed
the category completion conditions, reward availability and number of cards.
Correct game behavior then failed regression assertions which were written
against the original four-level world.

This patch does not change gameplay, make a category complete early, loosen
the tests, or restore deleted production content.

## Install

1. Extract the patch ZIP into the existing Curious Eyes project, at the same
   level as project.godot.
2. Replace tools/run_tests.py. Keep the entire new fixture directory, including
   .gdignore and PNG files. No production level, scene, asset or settings file
   should be replaced.
3. Run the usual test command from the project root:

   ```sh
   python3 tools/run_tests.py
   ```

The runner now creates a temporary Godot project, copies the current code,
scenes, configuration and UI/audio resources, and stages a frozen four-level
registry, its JSON levels, and synthetic Garden test textures. The textures
preserve the original dimensions without duplicating the production images.
The Step 73 randomized Garden example is frozen too. The runner imports the
temporary project and resolves its script autoload UID references without
modifying the production project. It requires Godot to confirm a uniquely
named test-only user data directory before running any suite. Temporary project
files are removed at the end of normal execution; the real project is never
switched in-place, including if the run is interrupted.

The test fixtures are in tools/level_editor/test_fixtures, which is ignored by
Godot and within the existing editor export exclusion. They are not game content.
Don't register them in the level editor or edit them when developing new levels.

## Run a specific regression test

Use the runner rather than invoking a Godot script directly; the latter uses
your actual registry and may produce the same content-dependent failures.

```sh
python3 tools/run_tests.py --suite category_completion
```

Multiple suites can be selected:

```sh
python3 tools/run_tests.py --suite category_completion --suite difficulty_sessions --suite gameplay_progression --suite multi_level --suite rewards
```

## Validate real game content independently

After making changes in the level editor and importing assets in Godot, run:

```sh
python3 tools/run_tests.py --validate-content
```

This validates the actual registry and each enabled level, including schema,
expected ID, background, sprites, hitboxes and randomized placement rules.
Disabled categories/levels and Bin contents are not required to be playable.
This is content validation, not a playthrough or visual quality check. The
regression suite deliberately uses test artwork and therefore does not prove
that your real artwork is visually suitable. Validate and manually play new
levels before publishing.

Logs continue to be saved under build/test_logs/. Import logs are in
fixture_import.log, and actual content validation logs are in
live_content_validation.log.

## Verification

With this patch, all five reported failing suites were also run against a
separate simulated production project with two Nature Adventures levels,
Farm removed from Everyday World and its JSON deleted, and the original apple
sprite removed. All 337 assertions passed. The original assertions were not
changed.
