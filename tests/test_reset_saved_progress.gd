extends SceneTree

var passed := 0
var failed := 0
const PROGRESS_PATH = "user://test_reset_saved_progress.json"
const SETTINGS_PATH = "user://test_reset_saved_settings.cfg"


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)


func clean() -> void:
	for path in [PROGRESS_PATH, PROGRESS_PATH + ".bak", PROGRESS_PATH + ".tmp",
		PROGRESS_PATH + ".reset.tmp", PROGRESS_PATH + ".reset.bak.tmp", PROGRESS_PATH + ".reset.rollback",
		SETTINGS_PATH, SETTINGS_PATH + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _run() -> void:
	root.size = Vector2i(540, 960)
	await process_frame
	clean()
	var save = root.get_node("SaveManager")
	var progress = root.get_node("ProgressManager")
	var settings = root.get_node("SettingsManager")
	var levels = root.get_node("LevelManager")
	save.save_path = PROGRESS_PATH
	settings.save_path = SETTINGS_PATH
	settings.set_preference("tap_feedback", false)
	settings.set_preference("music", false)
	check(save.save_progress(["level_001", "level_002", "level_003"], ["everyday_world"], ["first_find"]), "Seed progress")
	check(save.save_progress(["level_001", "level_002", "level_003", "level_004"], ["everyday_world", "nature_adventures"], ["first_find"]), "Seed backup")
	progress.reload_progress()
	check(progress.completed.size() == 4 and progress.star_count() > 0 and progress.trophy_count() > 0, "Progress and rewards loaded")
	var original = save.load_progress().duplicate(true)
	var original_settings: Dictionary = settings.settings.duplicate()
	levels.select_level("nature_adventures", "level_004")
	var screen = load("res://scenes/menus/settings_screen.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	await process_frame
	check(screen.toggles["tap_feedback"].text == "OFF" and screen.toggles["music"].text == "OFF", "Explicit OFF label")
	check(screen.toggles["adaptive_touch"].text == "ON" and screen.toggles["adaptive_touch"].button_pressed, "Explicit ON label")
	check(screen.toggles["adaptive_touch"].custom_minimum_size.x >= 200 and screen.toggles["adaptive_touch"].custom_minimum_size.y >= 100, "Large toggle touch target")
	var scroll: ScrollContainer = screen.back.get_parent().get_node("OptionsScroll")
	check(screen.back.get_global_rect().position.y >= scroll.get_global_rect().end.y, "Back footer below options")
	check(not screen.back.get_global_rect().intersects(scroll.get_global_rect()), "Footer not overlapping scroll")
	check(screen.get_global_rect().encloses(screen.back.get_global_rect()), "Back fits portrait screen")
	var original_size := root.size
	root.size = Vector2i(360, 740)
	await process_frame
	await process_frame
	check(screen.get_global_rect().encloses(screen.back.get_global_rect()), "Back fits narrow phone")
	root.size = Vector2i(960, 540)
	await process_frame
	await process_frame
	check(screen.get_global_rect().encloses(screen.back.get_global_rect()) and not screen.back.get_global_rect().intersects(scroll.get_global_rect()), "Back fits landscape without overlap")
	root.size = original_size
	await process_frame
	await process_frame
	screen.reset_progress_button.pressed.emit()
	check(screen.reset_confirmation.visible and screen.back.disabled and screen.restore_defaults_button.disabled, "Confirmation blocks settings controls")
	check(screen.reset_cancel_button.has_focus(), "Cancel is safe default focus")
	await process_frame
	check(screen.get_global_rect().encloses(screen._reset_panel.get_global_rect()), "Confirmation fits portrait viewport")
	check(progress.completed.size() == 4 and save.load_progress() == original, "Opening confirmation does not change data")
	screen.reset_cancel_button.pressed.emit()
	check(not screen.reset_confirmation.visible and not screen.back.disabled, "Cancel restores settings controls")
	check(progress.completed.size() == 4 and save.load_progress() == original, "Cancel preserves saved progress")

	# Failed disk reset must not erase the already loaded game state.
	save.save_path = "user://missing_reset_progress_test_dir/progress.json"
	screen.reset_progress_button.pressed.emit()
	screen.reset_confirm_button.pressed.emit()
	check(screen.reset_confirmation.visible and progress.completed.size() == 4 and progress.star_count() > 0, "Write failure keeps progress and confirmation visible")
	screen.reset_cancel_button.pressed.emit()
	save.save_path = PROGRESS_PATH
	check(save.load_progress() == original, "Write failure leaves actual save untouched")

	screen.reset_progress_button.pressed.emit()
	screen.reset_confirm_button.pressed.emit()
	check(not screen.reset_confirmation.visible and "cleared" in screen.status.text, "Confirmed reset success shown")
	check(progress.completed.is_empty() and progress.earned_worlds.is_empty() and progress.earned_badges.is_empty(), "All completion and reward collections cleared")
	check(progress.star_count() == 0 and progress.trophy_count() == 0 and progress.achievement_count() == 0, "All reward counts zero")
	check(not progress.dirty and levels.get_current_level_id() == "level_001", "Selection returns to first level and no pending save")
	check(progress.is_unlocked("everyday_world", "level_001") and not progress.is_unlocked("everyday_world", "level_002"), "Unlock sequence reset")
	check(settings.settings == original_settings and not screen.toggles["tap_feedback"].button_pressed, "Settings preserved")
	var primary: Variant = save._read(PROGRESS_PATH)
	var backup: Variant = save._read(PROGRESS_PATH + ".bak")
	check(primary != null and primary.completed.is_empty() and primary.earned_worlds.is_empty() and primary.earned_badges.is_empty(), "Primary progress empty")
	check(backup != null and backup.completed.is_empty() and backup.earned_worlds.is_empty() and backup.earned_badges.is_empty(), "Backup progress empty")
	progress.reload_progress()
	check(progress.completed.is_empty() and progress.star_count() == 0, "Reset persists after reload")
	DirAccess.remove_absolute(PROGRESS_PATH)
	progress.reload_progress()
	check(save.recovered_backup and progress.completed.is_empty() and progress.star_count() == 0, "Recovery does not resurrect old progress")
	check(progress.mark_completed("everyday_world", "level_001") and progress.star_count() > 0, "Fresh progress can be earned")
	check(save.save_progress(progress.completed.keys(), progress.earned_worlds.keys(), progress.earned_badges.keys()), "Fresh save works")
	progress.reload_progress()
	check(progress.completed.size() == 1 and progress.is_completed("level_001"), "Fresh completion persists")
	# A reset remains safe if no progress is saved or it is repeated.
	check(progress.reset_progress() and progress.reset_progress() and save.load_progress().completed.is_empty(), "Repeated reset is idempotent")
	check(not FileAccess.file_exists(PROGRESS_PATH + ".reset.rollback"), "Temporary rollback removed after successful reset")

	screen.queue_free()
	await process_frame
	clean()
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
