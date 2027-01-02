extends SceneTree

const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const CODEC = preload("res://scripts/core/session_codec.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const CONFIG = preload("res://resources/game_config.tres")
const PATH = "user://test_step7172_progress.json"
const BAD_PATH = "user://test_step7172_missing_dir/progress.json"
var passed := 0
var failed := 0
var progress: Node
var save: Node
var levels: Node
var nav: Node

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, title: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", title)
	else:
		failed += 1
		print("FAIL: ", title)

func clean() -> void:
	for suffix in ["", ".bak", ".tmp", ".reset.tmp", ".reset.bak.tmp", ".reset.rollback"]:
		if FileAccess.file_exists(PATH + suffix):
			DirAccess.remove_absolute(PATH + suffix)

func wait_screen(id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not nav.is_navigating() and current_scene != null and nav.get_current_screen_id() == id:
			await process_frame
			await process_frame
			return true
		await create_timer(0.02).timeout
	return false

func fixture(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://levels/" + id + ".json"))

func _run() -> void:
	root.size = Vector2i(540, 960)
	await process_frame
	progress = root.get_node("ProgressManager")
	save = root.get_node("SaveManager")
	levels = root.get_node("LevelManager")
	nav = root.get_node("NavigationManager")
	clean()
	save.save_path = PATH
	progress._test_session_disk_writes = true
	progress.reload_progress()
	var garden := fixture("level_001")
	var beach := fixture("level_004")
	check(progress.unfinished.is_empty(), "Old/no save starts with no sessions")
	check(DIFFICULTY.resolve(garden, 3).hints == 3 and DIFFICULTY.profile_id(garden) == "classic", "Legacy difficulty retains original defaults")
	for definition in [["relaxed", 5, 64.0, 32.0], ["explorer", 3, 48.0, 24.0], ["expert", 1, 40.0, 16.0]]:
		var data := garden.duplicate(true)
		data["difficulty"] = definition[0]
		var rules: Dictionary = DIFFICULTY.resolve(data, 3)
		check(rules["id"] == definition[0] and rules["hints"] == definition[1] and rules["touch_target"] == definition[2] and rules["touch_padding"] == definition[3], "Configured profile " + definition[0])
		check(VALIDATOR.validate_level(data).is_empty(), "Profile accepted by validator")
	var custom := garden.duplicate(true)
	custom["difficulty"] = "expert"
	custom["hint_limit"] = 4
	custom["touch_target"] = 80.0
	custom["touch_padding"] = 19.5
	var custom_rules: Dictionary = DIFFICULTY.resolve(custom, 3)
	check(custom_rules.hints == 4 and custom_rules.touch_target == 80.0 and custom_rules.touch_padding == 19.5, "Explicit overrides take precedence")
	check(VALIDATOR.validate_level(custom).is_empty(), "Valid per-level overrides accepted")
	for invalid in [true, "48", -1, 97, NAN, INF]:
		var data := custom.duplicate(true)
		data["touch_target"] = invalid
		check(not VALIDATOR.validate_level(data).is_empty(), "Reject invalid target override: " + str(invalid))
	for invalid in [false, "24", -1, 49, INF]:
		var data := custom.duplicate(true)
		data["touch_padding"] = invalid
		check(not VALIDATOR.validate_level(data).is_empty(), "Reject invalid padding override: " + str(invalid))
	check(levels.select_level("everyday_world", "level_001"), "Garden selected")
	check(nav.navigate_to_root(nav.SCREEN_GAME), "Game navigation accepted")
	if not await wait_screen(nav.SCREEN_GAME):
		check(false, "Game ready")
		finish()
		return
	var game = current_scene
	check(game._session_enabled and game.back_button.text == "Back", "Back opens pause controls for registered adventure")
	# Validate the actual runtime configuration (not just the pure resolver).
	game._apply_validated_level(custom)
	check(game.hint_controller.hint_limit == 4 and game.target_input_controller.minimum_touch_target == 80.0 and game.target_input_controller.maximum_touch_padding == 19.5, "Runtime applies profile overrides")
	var settings = root.get_node("SettingsManager")
	settings.settings["adaptive_touch"] = false
	settings.settings_changed.emit()
	check(not game.target_input_controller.adaptive_touch_enabled, "Player's adaptive touch preference wins")
	settings.settings["adaptive_touch"] = true
	settings.settings_changed.emit()
	check(game._load_selected_level(false) and game.hint_controller.hint_limit == 3, "Legacy runtime defaults restored after switching")
	game.back_button.pressed.emit()
	check(game.exit_confirmation.visible and not game.target_input_controller.input_enabled and game.restart_button.visible, "Pause works before any discovery")
	await process_frame
	check(game.get_global_rect().encloses(game.exit_title.get_global_rect()) and game.get_global_rect().encloses(game.restart_button.get_global_rect()), "Pause buttons fit portrait")
	root.size = Vector2i(960, 540)
	await process_frame
	await process_frame
	check(game.get_global_rect().encloses(game.exit_title.get_global_rect()) and game.get_global_rect().encloses(game.restart_button.get_global_rect()), "Pause buttons fit landscape")
	root.size = Vector2i(540, 960)
	await process_frame
	await process_frame
	var paused_time: float = game.elapsed_seconds
	game._process(3.0)
	check(is_equal_approx(game.elapsed_seconds, paused_time), "Pause freezes elapsed time")
	game.exit_stay_button.pressed.emit()
	check(not game.exit_confirmation.visible and game.target_input_controller.input_enabled, "Resume restores input")
	game.target_objects["apple_01"].find_object()
	check(progress.unfinished.has("level_001") and FileAccess.file_exists(PATH), "Discovery writes live checkpoint to isolated disk")
	check(save.load_progress().unfinished["level_001"].found == ["apple_01"], "Checkpoint contains discovered ID")
	game._on_hint_pressed()
	check(game.hint_controller.hints_used == 1 and save.load_progress().unfinished["level_001"].hints_used == 1, "Hint consumption saved immediately")
	game.scene_zoom.zoom_by(2.0, game.scene_zoom.center_in_viewport(), game.scene_zoom.center_in_viewport())
	game.elapsed_seconds = 42.0
	root.get_node("NavigationManager").lifecycle.handle_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(is_equal_approx(float(save.load_progress().unfinished["level_001"].zoom), 2.0), "Focus loss saves zoom")
	root.get_node("NavigationManager").lifecycle.handle_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	var first_saved: Dictionary = save.load_progress().unfinished["level_001"]
	check(first_saved.elapsed >= 42.0 and first_saved.hinted.size() == 1, "Elapsed and hint history persisted")
	# Save another independent level.
	check(game.switch_level("nature_adventures", "level_004"), "Switch to independent category")
	game.target_objects["shell_01"].find_object()
	check(progress.unfinished.size() == 2 and save.load_progress().unfinished.size() == 2, "Two unfinished sessions persisted independently")
	check(progress.latest_unfinished().get("level_id") == "level_004", "Newest valid session selected")
	check(game.switch_level("everyday_world", "level_001"), "Switch back to Garden")
	check(game.found_objects.has("apple_01") and game.target_objects["apple_01"].is_found and not game.target_objects["apple_01"].visible, "Restored target silently hidden and non-selectable")
	check(game.hint_controller.hints_used == 1 and not game.hint_controller.is_hint_active() and game.hint_controller.hinted_ids() == first_saved.hinted, "Restore consumed budget and hint history, not transient highlight")
	check(is_equal_approx(game.scene_zoom.zoom_factor, 2.0) and game.elapsed_seconds >= 42.0, "Normalized zoom and elapsed time restored")
	check(progress.star_count() == 0 and progress.completed.is_empty(), "Restore grants no rewards")
	game.back_button.pressed.emit()
	game.restart_button.pressed.emit()
	check(game._restart_confirming and game.exit_title.text == "Restart this level?", "Restart requires explicit confirmation")
	game.exit_stay_button.pressed.emit()
	check(game.exit_confirmation.visible and not game._restart_confirming and game.found_objects.size() == 1, "Cancel restart retains paused session")
	game.restart_button.pressed.emit()
	save.save_path = BAD_PATH
	game.exit_leave_button.pressed.emit()
	check(game.exit_confirmation.visible and game.found_objects.size() == 1 and progress.unfinished.has("level_001"), "Failed discard preserves session")
	save.save_path = PATH
	game.exit_stay_button.pressed.emit()
	save.save_path = BAD_PATH
	game.exit_leave_button.pressed.emit()
	check(current_scene == game and game.exit_confirmation.visible and game.exit_title.text == "Couldn't save" and game.found_objects.size() == 1, "Failed Save & exit stays in game")
	save.save_path = PATH
	game.exit_leave_button.pressed.emit()
	if not await wait_screen(nav.SCREEN_HOME):
		check(false, "Save & exit returns home")
		finish()
		return
	check(current_scene.play_button.text == "Continue Game", "Home offers Continue Game")
	progress.reload_progress()
	check(progress.unfinished.size() == 2 and progress.latest_unfinished().get("level_id") == "level_001", "Reload from disk retains both and latest")
	# Simulate registry-only move, disable, and removal, never touch real files.
	var backup_categories: Array[Dictionary] = levels._categories.duplicate(true)
	var entry: Dictionary = levels._categories[0]["levels"].pop_front()
	levels._categories[1]["levels"].push_front(entry)
	check(progress.latest_unfinished().get("category_id") == "nature_adventures", "Category move does not invalidate unchanged session")
	entry["enabled"] = false
	check(progress.latest_unfinished().get("level_id") == "level_004", "Disabled session omitted from Continue")
	levels._categories[1]["levels"].pop_front()
	check(progress.latest_unfinished().get("level_id") == "level_004" and progress.unfinished.has("level_001"), "Binned session hidden but recoverable")
	levels._categories = backup_categories
	check(progress.latest_unfinished().get("level_id") == "level_001", "Restoring registry restores eligibility")
	var changed := garden.duplicate(true)
	changed["targets"][0]["position"]["x"] = 0.123
	check(progress.session_for(changed).is_empty(), "Modified level does not resume stale discoveries")
	var corrupt := first_saved.duplicate(true)
	corrupt["found"] = ["not_an_object"]
	check(CODEC.matching({"level_001":corrupt}, garden).is_empty(), "Unknown discovered ID rejected")
	corrupt["found"] = ["apple_01", "apple_01"]
	check(CODEC.normalize({"level_001":corrupt}).is_empty(), "Duplicate saved IDs rejected")
	corrupt = first_saved.duplicate(true)
	corrupt["hints_used"] = 20
	check(CODEC.matching({"level_001":corrupt}, garden).is_empty(), "Excessive hint budget rejected")
	corrupt = first_saved.duplicate(true)
	corrupt["zoom"] = INF
	check(CODEC.normalize({"level_001":corrupt}).is_empty(), "Non-finite zoom rejected")
	# Home continuation must bypass first-run tutorial when a session exists.
	current_scene.play_button.pressed.emit()
	if not await wait_screen(nav.SCREEN_GAME):
		check(false, "Home Continue opens saved game")
		finish()
		return
	game = current_scene
	check(game.current_level.id == "level_001" and game.found_objects.size() == 1, "Home resumes most recent session, bypassing tutorial")
	game.back_button.pressed.emit()
	game.restart_button.pressed.emit()
	game.exit_leave_button.pressed.emit()
	check(game.found_objects.is_empty() and game.hint_controller.hints_used == 0 and game.scene_zoom.zoom_factor == 1.0 and game.elapsed_seconds == 0.0, "Confirmed restart resets gameplay, hints, time and view")
	check(not save.load_progress().unfinished.has("level_001") and save.load_progress().unfinished.has("level_004"), "Restart discards only chosen session")
	# Completion removes only that session from the same save generation.
	game.target_objects["apple_01"].find_object()
	for id in game.target_objects:
		game.target_objects[id].find_object()
	check(game.is_level_completed and progress.is_completed("level_001"), "Resumed/restarted play completes normally")
	check(not save.load_progress().unfinished.has("level_001") and save.load_progress().completed.has("level_001"), "Completion and session removal committed together")
	var stars: int = progress.star_count()
	progress.mark_completed("everyday_world", "level_001")
	check(progress.star_count() == stars, "Replay cannot duplicate rewards")
	check(nav.navigate_to_root(nav.SCREEN_HOME), "Leave completed game")
	if not await wait_screen(nav.SCREEN_HOME):
		check(false, "Home reopened")
		finish()
		return
	check(nav.navigate_to_levels("nature_adventures"), "Open saved level category")
	if not await wait_screen(nav.SCREEN_LEVELS):
		check(false, "Level list opened")
		finish()
		return
	var selection = current_scene
	var card = selection.level_list.get_child(0)
	check(card.play_button.text == "Resume" and card.resume_label.text.contains("1/5"), "Level card shows resume and found count")
	settings.difficulty_mode = "expert"
	selection.populate_levels()
	check(selection.level_list.get_child_count() == 1, "Expert mode does not hide levels")
	settings.difficulty_mode = "original"
	selection.populate_levels()
	check(selection.level_list.get_child_count() == 1, "Original mode does not hide levels")
	check(progress.reset_progress(), "Confirmed reset clears combined snapshot")
	check(progress.unfinished.is_empty() and save.load_progress().unfinished.is_empty() and save._read(PATH + ".bak").unfinished.is_empty(), "Reset clears primary, memory and recovery session generations")
	finish()

func finish() -> void:
	progress._test_session_disk_writes = false
	clean()
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
