extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")

var modes = load("res://resources/gameplay_modes.tres")
const CODEC = preload("res://scripts/core/session_codec.gd")
const REPLAY = preload("res://scripts/core/replay_layout.gd")

const SETTINGS_PATH = "user://test_step79_settings.cfg"
const SAVE_PATH = "user://test_step7172_step79_progress.json"

var passed := 0
var failed := 0
var expected := 0
var game
var progress
var settings
var save
var levels

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	expected += 1
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)

func _run() -> void:
	await process_frame
	progress = root.get_node("ProgressManager")
	settings = root.get_node("SettingsManager")
	save = root.get_node("SaveManager")
	levels = root.get_node("LevelManager")
	var original_profiles: Dictionary = modes.profiles.duplicate(true)
	settings.save_path = SETTINGS_PATH
	save.save_path = SAVE_PATH
	progress._test_session_disk_writes = true
	progress.reset_progress()
	settings.reset_defaults()
	check(modes.available_ids().size() == 6, "Six stable modes available")
	check(settings.gameplay_mode == "classic", "Classic is default")
	settings.set_difficulty("expert")
	check(settings.set_gameplay_mode("timed"), "Select a mode")
	settings.reload_settings()
	check(settings.gameplay_mode == "timed" and settings.difficulty_mode == "expert", "Mode and difficulty persist independently")
	check(not settings.set_gameplay_mode("unknown"), "Invalid mode rejected")
	modes.profiles["timed"]["enabled"] = false
	check(modes.selected("timed") == "classic" and not settings.set_gameplay_mode("timed"), "Disabled mode safely falls back")
	modes.profiles = original_profiles.duplicate(true)
	settings.reset_defaults()

	check(levels.select_level("everyday_world", "level_001"), "Garden selected")
	game = load("res://scenes/game/game_screen.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	game.set_process(false)
	var level: Dictionary = game._source_level.duplicate(true)
	check(game.gameplay_mode == "classic" and game.total_targets == 4 and not game.mode_status.visible, "Classic layout unchanged")
	var first: String = str(level["targets"][0]["id"])
	var second: String = str(level["targets"][1]["id"])
	game.target_objects[first].find_object()
	check(progress.unfinished.has("level_001"), "Classic checkpoint retains legacy key")
	check(game._apply_validated_level(level, {}, "word"), "Word mode loads")
	var item = game.target_tray.items[first]
	check(not item.object_icon.visible and item.object_name.visible, "Word mode shows names without pictures")
	game.target_objects[second].find_object()
	check(progress.unfinished.has("word::level_001") and progress.unfinished.has("level_001"), "Same level has independent mode sessions")
	progress.reload_progress()
	check(progress.session_for(level, "classic")["found"] == [first] and progress.session_for(level, "word")["found"] == [second], "Both sessions survive disk reload")
	settings.set_gameplay_mode("word")
	check(progress.latest_unfinished().get("level_id") == "level_001", "Mode-specific Continue finds session")
	check(game._load_selected_level(true) and game.found_objects.has(second) and not game.found_objects.has(first), "Word session resumes correctly")
	check(game._apply_validated_level(level, {}, "silhouette"), "Silhouette mode loads")
	item = game.target_tray.items[first]
	check(item.object_icon.material is ShaderMaterial and item.object_icon.texture != null and not item.object_name.visible, "Silhouette hides names and colors")
	var shape_level := level.duplicate(true)
	shape_level["targets"][0].erase("sprite")
	game._apply_validated_level(shape_level, {}, "silhouette")
	check(game.target_tray.items[first].object_icon.texture != null, "Shape-only target has silhouette fallback")

	modes.profiles["memory"]["memory_seconds"] = 2
	check(game._apply_validated_level(level, {}, "memory"), "Memory mode loads")
	check(game.memory_remaining == 2 and not game.target_input_controller.input_enabled and game.target_tray.items[first].visible, "Memory preview displays clues and blocks taps")
	game.target_objects[first].find_object()
	check(game.found_objects.is_empty() and not game.target_objects[first].is_found, "Preview cannot discover objects")
	game._process(0.5)
	game._checkpoint_session(true)
	var row: Dictionary = progress.session_for(level, "memory")
	check(is_equal_approx(float(row["memory_remaining"]), 1.5), "Memory preview time is saved")
	game._apply_validated_level(level, row, "memory")
	game._restore_saved_session(row)
	check(is_equal_approx(game.memory_remaining, 1.5), "Memory resumes remaining preview")
	game._process(1.6)
	check(game.memory_remaining == 0 and game.target_input_controller.input_enabled and not game.target_tray.items[first].visible and game.target_tray.mode_message.visible, "Memory hides all clues when preview ends")
	game.target_objects[first].find_object()
	check(game.found_objects.has(first) and not game.target_tray.items[first].visible, "Memory discovery does not reveal clues")
	row = progress.session_for(level, "memory")
	game._apply_validated_level(level, row, "memory")
	game._restore_saved_session(row)
	check(game.memory_remaining == 0 and not game.target_tray.items[first].visible and game.found_objects.has(first), "Memory search resumes without revealing clues")

	modes.profiles["sequential"]["hint_limit"] = 1
	check(game._apply_validated_level(level, {}, "sequential"), "Sequential mode loads")
	check(game.target_tray.items[first].visible and not game.target_tray.items[second].visible, "Only next clue is visible")
	game.target_objects[second].find_object()
	check(not game.target_objects[second].is_found, "Later target cannot be discovered directly")
	var pos: Vector2 = game.target_objects[second].get_global_transform_with_canvas().origin
	game.target_input_controller._resolve_tap(pos, false)
	check(game.found_objects.is_empty() and game.misses == 1, "Tapping later target is a miss")
	game._on_hint_pressed()
	check(game.hint_controller.active_target_id == first and game.hint_controller.remaining_hints() == 0, "Sequential hints target next object only")
	game.target_objects[first].find_object()
	await create_timer(DISCOVERY_TIMING.tray_seconds() + 0.15).timeout
	check(game.target_tray.items[second].visible and not game.target_tray.items[first].visible, "Next clue appears after correct discovery")
	row = progress.session_for(level, "sequential")
	check(row.get("found", []) == [first], "Sequential checkpoint contains correct prefix")
	row["found"] = [second]
	check(CODEC.matching({"sequential::level_001": row}, level, "sequential").is_empty(), "Out-of-order save rejected")

	modes.profiles["timed"]["time_limit_seconds"] = 5
	modes.profiles["timed"]["miss_penalty_seconds"] = 2
	modes.profiles["timed"]["hint_limit"] = 0
	check(game._apply_validated_level(level, {}, "timed"), "Timed mode loads")
	check(game.hint_controller.hint_limit == 0 and not game.hint_button.visible, "Mode hint override applied")
	game._process(1)
	game._on_back_pressed()
	game._process(30)
	check(is_equal_approx(game.elapsed_seconds, 1.0) and not game.mode_failed, "Pause freezes timed countdown")
	game._on_exit_stay_pressed()
	game._on_tap_feedback_processed(Vector2.ZERO, "")
	check(is_equal_approx(game.elapsed_seconds, 3.0) and game.misses == 1, "Miss penalty is configurable")
	game._checkpoint_session(true)
	row = progress.session_for(level, "timed")
	check(is_equal_approx(float(row.get("elapsed", -1)), 3.0) and int(row.get("misses", -1)) == 1, "Timed session persists elapsed and misses")
	game._process(2.1)
	check(game.mode_failed and not game.is_level_completed and game.completion_overlay.visible and not game.completion_overlay.stars.visible, "Timeout displays non-reward failure")
	check(not progress.is_completed("level_001") and not progress.unfinished.has("timed::level_001"), "Timeout does not reward or resume failed attempt")
	game._on_replay_requested()
	check(game.gameplay_mode == "timed" and not game.mode_failed and game.elapsed_seconds == 0, "Retry keeps mode and resets timer")

	modes.profiles["word"]["target_count"] = 2
	modes.profiles["word"]["campaign_credit"] = false
	modes.profiles["word"]["achievement_goal"] = 1
	modes.profiles["word"]["miss_limit"] = 2
	game._apply_validated_level(level, {}, "word")
	check(game.total_targets == 2 and level["targets"].size() == 4, "Target cap preserves authored level")
	var random_level: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/level_editor/examples/randomized_garden.json"))
	var effective: Dictionary = modes.effective_level(random_level, "word")
	var layout: Dictionary = REPLAY.generate(effective, 73)
	check(layout.size() == 2 and REPLAY.valid_layout(effective, layout) and REPLAY.count(random_level) == 3, "Randomized cap applies to solver without mutating pool")
	game._on_tap_feedback_processed(Vector2.ZERO, "")
	game._on_tap_feedback_processed(Vector2.ZERO, "")
	check(game.mode_failed and game.misses == 2, "Configurable miss limit ends attempt")
	game._apply_validated_level(level, {}, "word")
	for id in game.target_objects.keys():
		game.target_objects[id].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(game.is_level_completed and not progress.is_completed("level_001"), "Mode can complete without campaign credit")
	check(progress.mode_completed("level_001", "word") and progress.mode_results["word"]["badge_earned"], "Mode achievement and record earned")
	var result: Dictionary = progress.mark_completed_with_rewards("everyday_world", "level_001", "word", {"elapsed": 1.0, "misses": 0})
	check(not result.has("mode_badge") and progress.mode_results["word"]["levels"]["level_001"]["wins"] == 2, "Replay updates record without duplicate badge")
	progress.reload_progress()
	check(progress.mode_results["word"]["badge_earned"], "Mode badge persists")
	check(progress.unfinished.has("level_001"), "Other mode completion preserves Classic session")
	check(progress.reset_progress() and progress.mode_results.is_empty() and save.load_progress()["mode_results"].is_empty(), "Reset clears all mode records")
	modes.profiles = original_profiles
	game.queue_free()
	await process_frame
	# Verify selector's actual control and event path.
	settings.reset_defaults()
	var selector = load("res://scripts/ui/mode_selector.gd").new()
	root.add_child(selector)
	await process_frame
	check(selector.picker.item_count == 6, "Mode picker lists six modes")
	selector.picker.item_selected.emit(selector.ids.find("memory"))
	check(settings.gameplay_mode == "memory", "Mode picker changes selected mode")
	selector.queue_free()
	settings.reset_defaults()
	await process_frame
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", expected)
	quit(0 if failed == 0 else 1)
