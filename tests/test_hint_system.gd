extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")

const CONFIG = preload("res://scripts/core/game_config.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const LEVEL = "res://levels/level_001.json"
const TEMP_LEVEL = "user://test_hint_override_level.json"
var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("--- HINT SYSTEM TESTS ---")
	await process_frame
	var nav = root.get_node("NavigationManager")
	var manager = root.get_node("LevelManager")
	_check(manager.select_level("everyday_world", "level_001"), "Select Garden")
	_check(nav.navigate_to_root(nav.SCREEN_GAME), "Open gameplay")
	var ready: bool = await _wait_screen(nav, nav.SCREEN_GAME)
	_check(ready, "Gameplay ready")
	if not ready:
		_finish()
		return
	var game = current_scene
	var hint = game.hint_controller
	var config = CONFIG.new()
	# Isolate tests from production customizations.
	hint.config = config
	_check(game._load_selected_level(), "Reload isolated session")
	await process_frame
	await process_frame
	_check(config.hints_enabled and config.hints_per_level == 3, "Three hints enabled by default")
	_check(hint.remaining_hints() == 3 and hint.hints_used == 0, "Fresh hint budget")
	_check(game.hint_button.is_visible_in_tree() and not game.hint_button.disabled, "Hint button enabled")
	_check(game.hint_button.text == "3", "Initial counter")
	_check(game.hint_button.size.y >= 144.0, "Large portrait touch area")
	_check(not game.hint_button.get_global_rect().intersects(game.play_area.get_global_rect()), "Button outside gameplay hit region")
	_check(not game.hint_button.get_global_rect().intersects(game.target_tray.get_global_rect()), "No overlap with scroll tray")
	_check(game.hint_button.get_parent() == game.top_bar and game.get_node_or_null("MainLayout/HintBar") == null, "Hint is inside top bar; old row removed")
	_check(game.hint_button.icon != null and game.hint_button.tooltip_text == "Hint: 3 remaining", "Compact icon and accessible count")
	_check(game.hint_button.accessibility_name == "Hint: 3 remaining", "Accessible description")
	_check(game.hint_button.size.x >= 128.0 and game.hint_button.size.x <= 160.0, "Compact generous-width target")
	_check(_header_layout_ok(game), "Header fits without overlapping Back, progress or artwork")
	_check(game.get_node("MainLayout/TopBarMargin").size.y <= 160.1, "Original 160-unit header height maintained")
	# Check representative display ratios, including a long level name and
	# two-digit progress/budget for future 20-object levels.
	var initial_size := root.size
	var previous_title: String = game.top_bar.level_title.text
	game.top_bar.configure("The Extraordinary Adventure in the Garden", 10, 20)
	game.top_bar.update_progress(19)
	game.hint_button.text = "20"
	for sz in [Vector2i(320, 568), Vector2i(360, 800), Vector2i(768, 1024), Vector2i(960, 540)]:
		root.size = sz
		await process_frame
		await process_frame
		_check(_header_layout_ok(game) and game.get_node("MainLayout/TopBarMargin").size.y <= 160.1, "Header fits at %s with long title and two-digit counts" % str(sz))
	root.size = initial_size
	game.top_bar.configure(previous_title, 1, 4)
	game._refresh_hint_button()
	await process_frame
	await process_frame
	var event_count := [0]
	game.target_input_controller.tap_processed.connect(func(_pos, _id): event_count[0] += 1)
	# Tapping the right edge of the tray (the former proposed dock position)
	# must never spend a hint.
	var tray_pos: Vector2 = game.target_tray.get_global_transform_with_canvas() * Vector2(game.target_tray.size.x - 24.0, game.target_tray.size.y * 0.5)
	_press_mouse(tray_pos)
	await process_frame
	_check(hint.hints_used == 0 and event_count[0] == 0, "Tray tap never spends a hint")
	# Exercise actual GUI routing, including release, not just the signal.
	var button_center: Vector2 = game.hint_button.get_global_transform_with_canvas() * (game.hint_button.size / 2.0)
	_press_mouse(button_center)
	await process_frame
	_check(event_count[0] == 0, "Hint control does not emit a gameplay tap")
	_check(hint.is_hint_active() and hint.active_target_id == "apple_01", "Hint highlights first eligible object")
	_check(hint.hints_used == 1 and hint.remaining_hints() == 2, "One hint consumed")
	_check(game.hint_button.text == "2" and game.hint_button.disabled, "Active hint disables repeated use")
	_check(game.found_objects.is_empty() and game.target_layer.get_child_count() == 4, "Hint does not find or remove an object")
	_check(hint.is_processing(), "Highlight processing active")
	game._on_hint_pressed()
	_check(hint.hints_used == 1, "Repeated request does not consume a second hint")

	# Wrong taps and finding a different object do not cancel the highlight.
	game.target_input_controller.tap_processed.emit(Vector2.ZERO, "")
	_check(hint.is_hint_active(), "Game miss keeps hint")
	game.target_objects["book_01"].find_object()
	_check(hint.is_hint_active() and game.found_objects.has("book_01"), "Different found object keeps hint")
	var bounds: Rect2 = hint.get_highlight_bounds()
	var target_center: Vector2 = game.target_objects["apple_01"].get_global_transform_with_canvas().origin
	var expected_center: Vector2 = hint.get_global_transform_with_canvas().affine_inverse() * target_center
	_check(bounds.size.x > 0 and bounds.get_center().is_equal_approx(expected_center), "Highlight matches hitbox center")
	# Exercise both canvas transform changes and a viewport resize.
	game.scene_content.scale *= 0.8
	game.scene_content.position += Vector2(33, 45)
	var moved: Rect2 = hint.get_highlight_bounds()
	_check(not moved.get_center().is_equal_approx(bounds.get_center()) and moved.size.x < bounds.size.x, "Highlight follows scale and position")
	game._fit_scene()
	var original_size := root.size
	root.size = Vector2i(360, 720)
	await process_frame
	await process_frame
	target_center = game.target_objects["apple_01"].get_global_transform_with_canvas().origin
	expected_center = hint.get_global_transform_with_canvas().affine_inverse() * target_center
	_check(hint.get_highlight_bounds().get_center().is_equal_approx(expected_center), "Hint remains aligned after viewport resize")
	root.size = original_size
	await process_frame
	hint._elapsed = config.hint_fade_duration
	_check(is_equal_approx(hint._current_alpha(), 1.0), "Gentle fade-in reaches normal opacity")
	hint._elapsed = config.hint_duration - config.hint_fade_duration / 2.0
	_check(is_equal_approx(hint._current_alpha(), 0.5), "Gentle fade-out")
	hint._process(config.hint_duration)
	_check(not hint.is_hint_active() and not hint.is_processing(), "Hint expires and stops processing")
	_check(hint.remaining_hints() == 2 and not game.hint_button.disabled, "Expired hint is spent; button re-enabled")
	game.hint_button.pressed.emit()
	_check(hint.active_target_id == "egg_01" and hint.remaining_hints() == 1, "Next hint skips previously hinted and found objects")

	# Hit the selected object through the existing exact-tap controller.
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = game.target_objects["egg_01"].get_global_transform_with_canvas().origin
	game.target_input_controller._unhandled_input(tap)
	tap.pressed = false
	game.target_input_controller._unhandled_input(tap)
	_check(game.found_objects.has("egg_01") and not hint.is_hint_active(), "Finding indicated object clears hint")
	_check(not game.hint_button.disabled and hint.remaining_hints() == 1, "Finding hinted object does not refund budget")
	game.hint_button.pressed.emit()
	_check(hint.active_target_id == "spoon_01" and hint.remaining_hints() == 0, "Third hint selects remaining unhinted object")
	_check(game.hint_button.text == "0" and game.hint_button.disabled, "Exhausted budget shown")
	hint._process(config.hint_duration)
	game._on_hint_pressed()
	_check(not hint.is_hint_active() and hint.hints_used == 3, "Cannot exceed limit after expiry")

	# Replay, modal, error and level lifecycle.
	game._on_replay_requested()
	_check(hint.remaining_hints() == 3 and game.found_objects.is_empty(), "Replay restores hint budget")
	game.hint_button.pressed.emit()
	game.back_button.pressed.emit()
	_check(game.exit_confirmation.visible and not hint.is_hint_active(), "Back after hint-only play asks confirmation and clears highlight")
	_check(game.hint_button.disabled and not game.target_input_controller.input_enabled, "Confirmation disables hint and taps")
	game._on_hint_pressed()
	_check(hint.hints_used == 1, "Direct request while modal shown is blocked")
	game.exit_stay_button.pressed.emit()
	_check(not game.exit_confirmation.visible and hint.remaining_hints() == 2 and not game.hint_button.disabled, "Stay preserves remaining hints")
	game.hint_button.pressed.emit()
	_check(game.switch_level("everyday_world", "level_002"), "Switch to next level")
	_check(not hint.is_hint_active() and hint.remaining_hints() == 3 and hint._hinted_ids.is_empty(), "Level switch clears highlight and resets budget")
	game.hint_button.pressed.emit()
	game._show_loading_error()
	_check(not hint.is_hint_active() and game.hint_button.disabled, "Loading error cancels and disables hints")
	game._on_hint_pressed()
	_check(hint.hints_used == 1, "Error overlay blocks direct request")
	game._on_retry_requested()
	_check(hint.remaining_hints() == 2 and not game.hint_button.disabled, "Retry restores saved hint budget")
	game.hint_button.pressed.emit()
	game._unload_level()
	_check(not hint.is_hint_active() and hint.remaining_hints() == 0 and not game.hint_button.is_visible_in_tree(), "Unload clears all hint state and hides button")
	_check(game.switch_level("everyday_world", "level_001"), "Garden reloaded")

	# Optional per-level limit and master config.
	var level: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LEVEL))
	_check(VALIDATOR.validate_level(level).is_empty(), "Legacy levels need no new field")
	for invalid in [-1, 21, 2.5, "3", true, null, INF, NAN]:
		var malformed := level.duplicate(true)
		malformed["hint_limit"] = invalid
		var errors: PackedStringArray = VALIDATOR.validate_level(malformed)
		_check(errors.size() == 1 and errors[0].begins_with("Invalid hint limit"), "Reject invalid hint_limit: %s" % str(invalid))
	for limit in [0, 1, 20]:
		level["hint_limit"] = limit
		_check(VALIDATOR.validate_level(level).is_empty(), "Accept valid hint_limit: %d" % limit)
	level["hint_limit"] = 1
	_write_level(level)
	_check(game.load_level(TEMP_LEVEL, "level_001"), "Loader accepts per-level override")
	_check(hint.remaining_hints() == 1 and game.hint_button.text == "1", "Override budget applied")
	game.hint_button.pressed.emit()
	_check(hint.remaining_hints() == 0 and hint.is_hint_active(), "One-use level budget enforced")
	await process_frame
	await process_frame
	var enabled_play_height: float = game.play_area.size.y
	level["hint_limit"] = 0
	_write_level(level)
	_check(game.load_level(TEMP_LEVEL, "level_001"), "Load zero-hint level")
	_check(not game.hint_button.visible and hint.remaining_hints() == 0, "Zero hint limit hides controls")
	await process_frame
	await process_frame
	_check(is_equal_approx(game.play_area.size.y, enabled_play_height), "Showing or hiding hints never changes play area height")
	config.hints_enabled = false
	level["hint_limit"] = 2
	_write_level(level)
	_check(game.load_level(TEMP_LEVEL, "level_001"), "Load override with master switch off")
	_check(not game.hint_button.visible and not hint.request_hint(game.target_objects, game.found_objects), "Master switch takes precedence")
	config.hints_enabled = true
	config.hints_per_level = 0
	game._load_selected_level()
	_check(not game.hint_button.visible and hint.remaining_hints() == 0, "Global zero budget hides feature")
	config.hints_per_level = 2
	game._load_selected_level()
	_check(hint.remaining_hints() == 2 and game.hint_button.visible, "Custom default applied to legacy level")
	config.hint_duration = 0.0
	game._load_selected_level()
	_check(game.hint_button.disabled and not hint.request_hint(game.target_objects, game.found_objects) and hint.hints_used == 0, "Zero duration does not spend a hint")
	config.hint_duration = 3.0
	game._load_selected_level()
	_check(not hint.request_hint({}, {}) and hint.hints_used == 0, "No eligible targets does not spend a hint")
	var found_all: Dictionary = {}
	for id in game.target_objects:
		found_all[id] = true
	_check(not hint.request_hint(game.target_objects, found_all) and hint.hints_used == 0, "Found targets never selected")
	# All except one already found: a second hint can indicate the last object.
	found_all.erase("apple_01")
	_check(hint.request_hint(game.target_objects, found_all) and hint.active_target_id == "apple_01", "Only remaining candidate selected")
	hint._process(config.hint_duration)
	_check(hint.request_hint(game.target_objects, found_all) and hint.active_target_id == "apple_01", "Repeat allowed once all remaining candidates have been hinted")
	game._load_selected_level()
	game.hint_button.pressed.emit()
	config.hints_enabled = false
	hint._process(0.01)
	_check(not hint.is_hint_active() and not game.hint_button.visible, "Disabling active feature clears cue")
	config.hints_enabled = true
	game._load_selected_level()

	# Completion cancels hints without changing completion/progression.
	game.hint_button.pressed.emit()
	for id in game.target_objects:
		game.target_objects[id].find_object()
	_check(game.is_level_completed and not hint.is_hint_active() and game.hint_button.disabled, "Completion immediately clears and disables hints")
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	_check(game.completion_overlay.visible, "Normal completion overlay still shown")
	var ref: WeakRef = weakref(hint)
	game.back_button.pressed.emit()
	ready = await _wait_screen(nav, nav.SCREEN_HOME)
	_check(ready and ref.get_ref() == null, "Leaving gameplay frees hint controller")
	DirAccess.remove_absolute(TEMP_LEVEL)
	_finish()


func _header_layout_ok(game: Control) -> bool:
	var button: Button = game.hint_button
	var header: Control = game.get_node("MainLayout/TopBarMargin")
	var rect := button.get_global_rect()
	return (
		header.get_global_rect().encloses(rect)
		and not rect.intersects(game.back_button.get_global_rect())
		and not rect.intersects(game.top_bar.level_info.get_global_rect())
		and not rect.intersects(game.top_bar.progress_info.get_global_rect())
		and not rect.intersects(game.play_area.get_global_rect())
		and not rect.intersects(game.target_tray.get_global_rect())
		and game.get_global_rect().encloses(rect)
	)


func _press_mouse(position: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	root.push_input(motion, true)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = position
	mouse.pressed = true
	root.push_input(mouse, true)
	var release := mouse.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release, true)


func _write_level(level: Dictionary) -> void:
	var file := FileAccess.open(TEMP_LEVEL, FileAccess.WRITE)
	file.store_string(JSON.stringify(level))
	file.close()


func _wait_screen(nav: Node, screen_id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not nav.is_navigating() and current_scene != null and nav.get_current_screen_id() == screen_id:
			await process_frame
			await process_frame
			return true
	return false


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)


func _finish() -> void:
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
