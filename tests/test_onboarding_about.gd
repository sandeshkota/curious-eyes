extends SceneTree

var CONFIG = preload("res://resources/game_config.tres")
const APP_INFO = preload("res://scripts/core/app_info.gd")
var CONTENT = preload("res://resources/tutorial_content.tres")
var passed := 0
var failed := 0
var nav
var settings
var progress
var levels
var saves
var settings_file: String
var progress_file: String


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", message)
	else:
		failed += 1
		print("FAIL: ", message)


func settle() -> void:
	for i in range(6):
		await process_frame


func open_home() -> void:
	nav.navigate_to_root("home")
	await settle()


func touch(index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	root.push_input(event, true)


func target_point(game, id: String) -> Vector2:
	return game.target_objects[id].get_global_transform_with_canvas().origin


func tap(point: Vector2) -> void:
	touch(0, point, true)
	touch(0, point, false)


func clean(path: String) -> void:
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)


func _run() -> void:
	root.size = Vector2i(540, 960)
	await process_frame
	nav = root.get_node("NavigationManager")
	settings = root.get_node("SettingsManager")
	progress = root.get_node("ProgressManager")
	levels = root.get_node("LevelManager")
	saves = root.get_node("SaveManager")
	settings_file = "user://step68_test_%d.cfg" % OS.get_process_id()
	progress_file = "user://step68_test_%d.json" % OS.get_process_id()
	settings.save_path = settings_file
	saves.save_path = progress_file
	clean(settings_file)
	clean(progress_file)
	settings.reload_settings()
	progress.reload_progress()
	var revision := clampi(int(CONFIG.tutorial_revision), 1, 1000)
	check(str(CONTENT.practice_level["background"]).begins_with("res://assets/tutorial/"), "Practice background lives outside level library")
	var isolated := true
	for target in CONTENT.practice_level["targets"]:
		isolated = isolated and str(target["sprite"]["path"]).begins_with("res://assets/tutorial/") and ResourceLoader.exists(target["sprite"]["path"])
	check(isolated, "All practice sprites live outside level library")
	check(ResourceLoader.exists(CONTENT.practice_level["background"]), "Dedicated practice background imported")
	check(not settings.has_seen_tutorial(revision), "New installation has not seen the tutorial")
	check(nav.is_screen_registered("tutorial") and nav.is_screen_registered("about"), "New scenes registered")
	await open_home()
	var home = current_scene
	check(home.tutorial_button.visible and home.about_button.visible, "Home exposes both links")
	check(not home.tutorial_button.get_global_rect().intersects(home.about_button.get_global_rect()), "Links do not overlap")
	check(not home.about_button.get_global_rect().intersects(home.settings_button.get_global_rect()), "Links below settings")
	home.play_button.pressed.emit()
	await settle()
	var game = current_scene
	check(nav.get_current_screen_id() == "tutorial" and game.has_method("_on_skip_or_finish"), "First Play opens tutorial")
	if not game.has_method("_on_skip_or_finish"):
		_finish()
		return
	check(game.current_level.get("id") == "tutorial_practice" and game.total_targets == 3, "Three practice objects loaded")
	check(game.target_objects.size() == 3 and game.target_input_controller.input_enabled, "Practice ready to tap")
	check(nav.get_history() == ["home"], "Home is the only history entry")
	check(levels.get_current_level_id() != "tutorial_practice", "Practice not selected in normal registry")
	var selected: String = levels.get_current_level_id()
	var registry_count: int = levels.get_category_count()
	check(game.guide_label.text.contains("apple"), "Guide names first object")
	check(not game.guide_panel.get_global_rect().intersects(game.play_area.get_global_rect()) and not game.guide_panel.get_global_rect().intersects(game.target_tray.get_global_rect()), "Guide outside tappable scenery and tray")
	check(game.guide_panel.get_global_rect().end.x <= game.get_global_rect().end.x + 1, "Guide fits portrait width")
	if game.target_objects.size() != 3:
		_finish()
		return
	var miss: Vector2 = game.scene_content.get_global_transform_with_canvas() * Vector2(50, 50)
	tap(miss)
	check(game.found_objects.is_empty() and game.guide_label.text.contains("okay"), "Miss gives gentle guidance without progress")
	var apple := target_point(game, "practice_apple")
	touch(0, apple, true)
	check(game.found_objects.is_empty(), "Touch down alone does not select")
	touch(0, apple, false)
	check(game.found_objects.has("practice_apple") and game.guide_label.text.contains("book"), "Actual touch finds apple and updates guide")
	check(game.guide_progress.text.contains("1/3"), "Practice counter advances")
	game.hint_button.pressed.emit()
	check(game.hint_controller.is_hint_active() and game.hint_controller.remaining_hints() == 2, "Real hint highlights a remaining object")
	check(game.guide_label.text.contains("ring"), "Hint guidance shown")
	tap(target_point(game, "practice_book"))
	check(game.found_objects.size() == 2 and not game.hint_controller.is_hint_active(), "Finding hinted target clears highlight")
	check(game.guide_label.text.contains("zoom"), "Guide introduces zoom")
	game.zoom_in_button.pressed.emit()
	check(game.scene_zoom.zoom_factor > 1.0 and game.found_objects.size() == 2, "Zoom does not count as a tap")
	game.zoom_reset_button.pressed.emit()
	check(is_equal_approx(game.scene_zoom.zoom_factor, 1.0), "Reset fitted view")
	tap(target_point(game, "practice_egg"))
	check(game.is_level_completed and game.skip_button.text == "Play", "Practice completion offers real Play")
	check(not game.completion_overlay.visible and not game.target_input_controller.input_enabled, "Normal reward completion not displayed")
	check(progress.completed.is_empty() and progress.earned_badges.is_empty() and progress.earned_worlds.is_empty(), "Practice grants no progress or rewards")
	check(levels.get_current_level_id() == selected and levels.get_category_count() == registry_count, "Registry selection unchanged")
	check(settings.has_seen_tutorial(revision) and FileAccess.file_exists(settings_file), "Completion saves tutorial acknowledgement")
	settings.reload_settings()
	check(settings.has_seen_tutorial(revision), "Acknowledgement survives reload")
	check(settings.set_preference("music", false) and settings.has_seen_tutorial(revision), "Changing preference keeps acknowledgement")
	check(settings.reset_defaults() and settings.has_seen_tutorial(revision), "Restore defaults keeps acknowledgement")
	check(progress.reset_progress() and settings.has_seen_tutorial(revision), "Gameplay reset keeps acknowledgement")

	var valid_game_path: String = nav.get_screen_path("game")
	nav._screen_paths["game"] = "res://scenes/missing_step68.tscn"
	game.skip_button.pressed.emit()
	check(nav.get_current_screen_id() == "tutorial" and not game.skip_button.disabled and game.guide_label.text.contains("try again"), "Failed transition is recoverable")
	nav._screen_paths["game"] = valid_game_path
	game.skip_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "game" and current_scene.current_level.get("id") == selected, "Completion opens selected adventure")
	check(nav.get_history() == ["home"], "Tutorial is replaced, not added to history")
	current_scene.back_button.pressed.emit()
	current_scene.exit_leave_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "home", "Game Save & exit returns Home")
	current_scene.play_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "game", "Subsequent Play bypasses practice")
	await open_home()
	current_scene.tutorial_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "tutorial" and current_scene.found_objects.is_empty(), "How to play replays fresh practice")
	check(not current_scene._continue_to_game, "Manual practice returns to origin")
	current_scene.skip_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "home", "Replay Skip returns Home")

	# About is configurable and always available, independent of progress.
	var original_team: String = CONFIG.about_team_name
	var original_credits: String = CONFIG.about_credits
	var original_version: Variant = ProjectSettings.get_setting("application/config/version", null)
	CONFIG.about_team_name = "Test Creator"
	CONFIG.about_credits = "Illustrations and development"
	ProjectSettings.set_setting("application/config/version", "9.8.7-test")
	current_scene.about_button.pressed.emit()
	await settle()
	var about = current_scene
	check(nav.get_current_screen_id() == "about", "About opens from Home")
	if nav.get_current_screen_id() != "about":
		_finish()
		return
	check(about.version_label.text == "Version 9.8.7-test", "About uses project version")
	check(about.team_label.text == "Test Creator" and about.credits_label.visible and about.credits_label.text == CONFIG.about_credits, "Credits read from configuration")
	check(about.back_button.get_global_rect().end.y <= about.get_global_rect().end.y + 1, "About Back fits viewport")
	about.tutorial_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "tutorial", "About practice link works")
	current_scene.skip_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "about", "Practice returns to About")
	current_scene.back_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "home" and nav.get_history().is_empty(), "About Back returns Home")
	CONFIG.about_team_name = original_team
	CONFIG.about_credits = original_credits
	ProjectSettings.set_setting("application/config/version", original_version)
	check(APP_INFO.version_text().begins_with("Version ") or APP_INFO.version_text() == "Development build", "Version fallback resolves")

	# A fresh user can dismiss onboarding; the next Play opens the real game.
	progress.unfinished.clear()
	clean(settings_file)
	settings.reload_settings()
	current_scene.play_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "tutorial", "Fresh user sees tutorial again")
	current_scene.back_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "home" and settings.has_seen_tutorial(revision), "Back acknowledges practice and returns Home")
	current_scene.play_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "game" and settings.has_seen_tutorial(revision), "Play after dismissing practice starts real game")

	# Existing player and disabled feature both bypass the first-run tutorial.
	clean(settings_file)
	settings.reload_settings()
	progress.completed[selected] = true
	await open_home()
	current_scene.play_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "game", "Existing players are not forced into onboarding")
	progress.completed.clear()
	var original_enabled: bool = CONFIG.tutorial_enabled
	CONFIG.tutorial_enabled = false
	await open_home()
	check(not current_scene.tutorial_button.visible and current_scene.about_button.visible, "Tutorial toggle hides practice only")
	current_scene.play_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "game", "Disabled feature starts game directly")
	CONFIG.tutorial_enabled = original_enabled

	# Invalid practice data must never trap a child.
	await open_home()
	var original_data: Dictionary = CONTENT.practice_level.duplicate(true)
	CONTENT.practice_level = {}
	current_scene.tutorial_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "tutorial" and current_scene._unavailable and not current_scene.target_input_controller.input_enabled, "Invalid practice handled safely")
	current_scene.skip_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "home", "Unavailable practice can be dismissed")
	CONTENT.practice_level = original_data

	# Simulate a settings write failure and a legacy preference file.
	clean(settings_file)
	settings.reload_settings()
	settings.save_path = settings_file.path_join("missing/settings.cfg")
	check(not settings.mark_tutorial_seen(revision) and settings.has_seen_tutorial(revision), "Write failure still acknowledges for current session")
	settings.save_path = settings_file
	settings.reload_settings()
	check(not settings.has_seen_tutorial(revision), "Unsaved acknowledgement does not falsely persist")
	var legacy := ConfigFile.new()
	legacy.set_value("meta", "version", 1)
	legacy.set_value("preferences", "music", false)
	legacy.save(settings_file)
	settings.reload_settings()
	check(not settings.has_seen_tutorial(revision) and not settings.enabled("music"), "Legacy settings preserved and treated as unseen")
	check(settings.mark_tutorial_seen(revision) and not settings.enabled("music"), "Acknowledgement preserves prior settings")
	settings.reload_settings()
	check(settings.has_seen_tutorial(revision) and not settings.enabled("music"), "Revision and legacy preference persist")
	check(not settings.has_seen_tutorial(revision + 1), "Later revision can request fresh onboarding")
	_finish()


func _finish() -> void:
	clean(settings_file)
	clean(progress_file)
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: 65")
	quit(0 if failed == 0 and passed == 65 else 1)
