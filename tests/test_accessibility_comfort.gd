extends SceneTree

var passed := 0
var failed := 0
var nav
var settings
var progress
var levels
var game
var settings_path: String
var progress_path: String
var config = preload("res://resources/game_config.tres")
var events: Array[String] = []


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


func set_pref(key: String, on: bool) -> void:
	if not settings.set_preference(key, on):
		push_error("Failed to save test preference: " + key)


func touch(index: int, point: Vector2, pressed: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.index = index
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)


func drag(index: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = point
	event.index = index
	root.push_input(event, true)


func wheel(point: Vector2, direction: int) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = direction
	event.pressed = true
	root.push_input(event, true)


func object_point(id: String) -> Vector2:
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
	settings_path = "user://step69_test_%d.cfg" % OS.get_process_id()
	progress_path = "user://step69_test_%d.json" % OS.get_process_id()
	settings.save_path = settings_path
	root.get_node("SaveManager").save_path = progress_path
	clean(settings_path)
	clean(progress_path)

	var legacy := ConfigFile.new()
	legacy.set_value("meta", "version", 1)
	legacy.set_value("preferences", "music", false)
	legacy.set_value("onboarding", "seen_revision", 1)
	legacy.save(settings_path)
	settings.reload_settings()
	check(not settings.enabled("music") and settings.has_seen_tutorial(1), "Legacy preferences and onboarding preserved")
	check(settings.enabled("miss_feedback"), "Miss feedback defaults on")
	check(not settings.enabled("reduced_motion") and not settings.enabled("large_clues") and not settings.enabled("clearer_clues") and not settings.enabled("soft_scene") and not settings.enabled("break_reminders"), "New comfort options are opt-in")
	check(not config.get("scene_zoom_buttons_visible"), "Zoom controls hidden by default")
	check(nav.navigate_to_root("settings"), "Open Settings")
	await settle()
	var screen = current_scene
	check(screen.toggles.size() == settings.DEFAULTS.size() - 1 and screen.interface_selector.item_count == 3, "All preference controls")
	check(screen.toggles["reduced_motion"].text == "OFF" and screen.toggles["miss_feedback"].text == "ON", "Explicit toggle labels")
	screen.interface_selector.item_selected.emit(2)
	for key in ["reduced_motion", "clearer_clues", "soft_scene", "break_reminders"]:
		screen.toggles[key].button_pressed = true
	screen.toggles["miss_feedback"].button_pressed = false
	check(settings.enabled("reduced_motion") and settings.enabled("large_clues") and settings.enabled("clearer_clues") and settings.enabled("soft_scene") and settings.enabled("break_reminders") and not settings.enabled("miss_feedback"), "Controls update all comfort preferences")
	check(screen.back.get_global_rect().end.y <= screen.get_global_rect().end.y + 1, "Fixed Back fits portrait")
	check(screen.interface_selector.custom_minimum_size.y >= 100, "Large touch controls retained")
	settings.reload_settings()
	check(settings.enabled("large_clues") and settings.enabled("soft_scene") and settings.enabled("reduced_motion") and not settings.enabled("miss_feedback"), "Comfort preferences persist on reload")
	check(settings.has_seen_tutorial(1) and not settings.enabled("music"), "Other preferences remain unchanged")

	levels.select_level("everyday_world", "level_001")
	check(nav.navigate_to_root("game"), "Open real Garden")
	await settle()
	game = current_scene
	if not game.has_method("_apply_player_preferences") or game.target_objects.size() != 4:
		check(false, "Garden loaded")
		_finish()
		return
	game.target_input_controller.tap_processed.connect(func(_pos: Vector2, id: String): events.append(id))
	check(not game.zoom_bar.visible and game.scene_zoom.enabled(), "Buttons hidden without disabling zoom")
	check(game.break_reminder.enabled and not game.break_reminder.visible, "Reminder initially hidden")
	check(game.scene_content.modulate == config.get("soft_scene_tint") and game.target_tray.modulate == Color.WHITE, "Softer scene affects artwork only")
	var item = game.target_tray.items["apple_01"]
	check(item.icon_container.custom_minimum_size.x >= 120 and item.object_name.get_theme_font_size("font_size") >= 24, "Larger clue image and label")
	check(item.get_theme_stylebox("panel").get_border_width(SIDE_LEFT) == 3 and item.object_name.get_theme_color("font_color") == Color("#302821"), "Clearer clue label and border")
	check(game.target_tray.tray_scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "Tray remains one horizontal row")
	check(game.target_tray.get_global_rect().encloses(item.get_global_rect()), "Large clue card fits in tray")
	check(not game.target_tray.get_global_rect().intersects(game.play_area.get_global_rect()), "Large tray does not overlap play area")
	check(game.hint_controller.clearer_clues and game.hint_controller.reduced_motion, "Hint contrast and reduced-motion preferences applied")
	check(game.tap_feedback_controller.reduced_motion and not game.tap_feedback_controller.miss_feedback_enabled, "Still feedback and miss preference applied")

	# Real gestures with the hidden toolbar.
	var center: Vector2 = game.scene_zoom.center_in_viewport()
	wheel(center, MOUSE_BUTTON_WHEEL_UP)
	check(game.scene_zoom.zoom_factor > 1.0 and events.is_empty(), "Mouse wheel zoom works with toolbar hidden")
	wheel(center, MOUSE_BUTTON_WHEEL_DOWN)
	check(is_equal_approx(game.scene_zoom.zoom_factor, 1.0), "Wheel zoom out works")
	var apple := object_point("apple_01")
	touch(0, apple, true)
	touch(1, center, true)
	var spread := (center - apple).normalized() * 140.0
	drag(1, center + spread)
	check(game.scene_zoom.zoom_factor > 1.0, "Pinch zoom works with toolbar hidden")
	touch(1, center + spread, false)
	touch(0, apple, false)
	check(events.is_empty() and game.found_objects.is_empty(), "No invalid taps from gestures")
	game.scene_zoom.reset_zoom()
	game.hint_button.pressed.emit()
	check(game.hint_controller.is_hint_active() and is_equal_approx(game.hint_controller._current_alpha(), 1.0), "Still high-contrast hint displayed")
	check(game.hint_controller.remaining_hints() == 2, "Hint costs unchanged")
	game.hint_controller.clear_hint()

	var miss: Vector2 = game.scene_content.get_global_transform_with_canvas() * Vector2(40, 40)
	tap(miss)
	check(events == [""] and not game.tap_feedback_controller.is_feedback_active(), "Wrong tap is detected but feedback hidden")
	tap(object_point("apple_01"))
	check(game.found_objects.has("apple_01") and not game.target_objects["apple_01"].visible, "Found object disappears instantly")
	check(item.is_found and item.accessibility_name.ends_with(", found"), "Found clue retains accessible name and state")
	check(game.tap_feedback_controller.is_feedback_active(), "Correct feedback remains visible")
	var radius: float = game.tap_feedback_controller._current_radius()
	game.tap_feedback_controller._process(0.05)
	check(is_equal_approx(game.tap_feedback_controller._current_radius(), radius) and is_equal_approx(game.tap_feedback_controller._current_alpha(), 1.0), "Reduced-motion cue has fixed radius and alpha")
	set_pref("tap_feedback", false)
	check(not game.tap_feedback_controller.is_feedback_active(), "Master feedback suppresses still cue")
	set_pref("tap_feedback", true)
	set_pref("miss_feedback", true)
	tap(miss)
	check(game.tap_feedback_controller.is_feedback_active() and game.found_objects.size() == 1, "Miss feedback restored independently")

	# Safe reminder timing, including a held gesture and background pause.
	game.break_reminder.elapsed_seconds = 0.0
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	game._process(game.break_reminder.interval_seconds)
	check(is_zero_approx(game.break_reminder.elapsed_seconds) and not game.break_reminder.visible, "Reminder ignores background time")
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game._process(game.break_reminder.interval_seconds)
	check(is_zero_approx(game.break_reminder.elapsed_seconds), "Reminder ignores paused time")
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	game._process(0.0) # Discard the first frame after foregrounding.
	game.target_input_controller.input_enabled = false
	game._process(game.break_reminder.interval_seconds)
	check(is_zero_approx(game.break_reminder.elapsed_seconds), "Reminder ignores disabled gameplay")
	game.target_input_controller.input_enabled = true
	touch(0, miss, true)
	game._process(game.break_reminder.interval_seconds)
	check(not game.break_reminder.visible and game.target_input_controller.is_gesture_active(), "Reminder waits until gesture ends")
	touch(0, miss, false, true)
	game._process(0.01)
	await settle()
	check(game.break_reminder.visible and game.target_input_controller.input_enabled, "Reminder appears without interrupting play")
	check(not game.break_reminder.get_global_rect().intersects(game.play_area.get_global_rect()) and not game.break_reminder.get_global_rect().intersects(game.target_tray.get_global_rect()), "Reminder outside artwork and tray")
	var before: int = game.found_objects.size()
	game.break_reminder.dismiss_button.pressed.emit()
	check(not game.break_reminder.visible and game.found_objects.size() == before, "Dismiss never changes progress")
	game._process(game.break_reminder.interval_seconds)
	check(game.break_reminder.visible, "Reminder can recur after interval")
	set_pref("break_reminders", false)
	check(not game.break_reminder.visible and is_zero_approx(game.break_reminder.elapsed_seconds), "Disable clears timer and notice")

	# Live preferences do not recreate targets, reset progress, or mutate art files.
	set_pref("reduced_motion", false)
	set_pref("large_clues", false)
	set_pref("clearer_clues", false)
	set_pref("soft_scene", false)
	await settle()
	check(item.icon_container.custom_minimum_size == Vector2(136, 136) and item.object_name.get_theme_font_size("font_size") == 30, "Normal clue size restored")
	check(item.get_theme_stylebox("panel").get_border_width(SIDE_LEFT) == 1, "Normal tray border restored")
	check(game.scene_content.modulate == Color.WHITE, "Normal scene lighting restored")
	check(game.target_objects.size() == 4 and game.found_objects.size() == 1 and item.is_found, "Live preferences preserve target and progress state")
	tap(object_point("book_01"))
	check(game.target_objects["book_01"]._found_tween != null, "Normal object animation restored")
	set_pref("reduced_motion", true)
	check(not game.target_objects["book_01"].visible and game.target_objects["book_01"]._found_tween == null, "Enabling reduced motion settles running animation")
	var overlay = game.completion_overlay
	overlay.show_completion(4, true)
	check(overlay.visible and overlay.completion_tween == null and overlay.modulate.a == 1.0 and overlay.completion_panel.scale == Vector2.ONE, "Reduced-motion completion is fully visible immediately")
	overlay.reset_overlay()
	set_pref("reduced_motion", false)
	overlay.show_completion(4, true)
	await process_frame
	await process_frame
	check(overlay.completion_tween != null, "Normal completion animation remains available")
	set_pref("reduced_motion", true)
	check(overlay.completion_tween == null and overlay.modulate.a == 1.0 and overlay.completion_panel.scale == Vector2.ONE, "In-flight completion animation resolves safely")
	overlay.reset_overlay()
	check(game.found_objects.size() == 2, "Comfort effects do not affect discoveries")

	# Replay preserves options while resetting level-local progress.
	set_pref("large_clues", true)
	game._on_replay_requested()
	await settle()
	check(game.found_objects.is_empty() and game.target_objects["apple_01"].reduced_motion, "Replay retains reduced motion")
	check(game.target_tray.items["apple_01"].icon_container.custom_minimum_size.x >= 120, "Replay retains larger clues")
	check(settings.reset_defaults(), "Restore defaults succeeds")
	await settle()
	check(settings.settings == settings.DEFAULTS and not game.target_objects["apple_01"].reduced_motion, "Restore defaults updates active gameplay")
	check(settings.has_seen_tutorial(1), "Restore defaults preserves tutorial acknowledgement")
	check(not game.zoom_bar.visible and game.scene_zoom.enabled(), "Reset settings does not enable toolbar")
	check(progress.completed.is_empty(), "Comfort options never award real progression")

	# Validate all-ages text and inherited settings in practice.
	nav.navigate_to_root("about")
	await settle()
	check(_has_text(current_scene, "for all ages"), "About describes all ages")
	set_pref("reduced_motion", true)
	set_pref("large_clues", true)
	current_scene.tutorial_button.pressed.emit()
	await settle()
	game = current_scene
	check(nav.get_current_screen_id() == "tutorial" and not game.zoom_bar.visible, "Tutorial inherits hidden toolbar")
	check(game.target_objects["practice_apple"].reduced_motion and game.target_tray.items["practice_apple"].icon_container.custom_minimum_size.x >= 120, "Tutorial inherits accessibility preferences")
	tap(object_point("practice_apple"))
	tap(object_point("practice_book"))
	check(game.guide_label.text.contains("Pinch") and not game.guide_label.text.contains("Use +"), "Tutorial explains gestures without hidden button")
	game.skip_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "about", "Practice navigation unaffected")
	_finish()


func _has_text(node: Node, phrase: String) -> bool:
	if node is Label and node.text.contains(phrase):
		return true
	for child in node.get_children():
		if _has_text(child, phrase):
			return true
	return false


func _finish() -> void:
	clean(settings_path)
	clean(progress_path)
	print("--- ACCESSIBILITY AND COMFORT TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: 67")
	quit(0 if failed == 0 and passed == 67 else 1)
