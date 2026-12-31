extends SceneTree
## Step 60G: Game exit, cancellation and navigation history.
const EXPECTED = 36
var passed := 0
var failed := 0
var nav: Node
var manager: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- GAMEPLAY BACK TESTS ---")
	await process_frame
	nav = root.get_node_or_null("NavigationManager")
	manager = root.get_node_or_null("LevelManager")
	_check(nav != null and manager != null, "Managers available")
	if nav == null or manager == null:
		_finish()
		return
	_check(manager.select_level("everyday_world", "level_001"), "Garden selected")
	_check(nav.navigate_to_root(nav.SCREEN_HOME), "Home navigation accepted")
	var ready: bool = await _wait_screen(nav.SCREEN_HOME)
	_check(ready, "Home loaded")
	if not ready:
		_finish()
		return

	print("Partial progress and cancellation")
	_check(nav.navigate_to(nav.SCREEN_GAME), "Game navigation accepted")
	ready = await _wait_screen(nav.SCREEN_GAME)
	_check(ready, "Game loaded")
	if not ready:
		_finish()
		return
	var game = current_scene
	_check(game.current_level.get("id") == "level_001" and game.target_input_controller.input_enabled, "Garden playable")
	_check(game.back_button.visible and not game.back_button.disabled and not game.exit_confirmation.visible,
		"Back available and confirmation initially hidden")
	var session: int = game.level_session_id
	# Simulate the game-level found callback; other suites test actual hit detection.
	game._on_object_found("apple_01")
	_check(game.found_objects.size() == 1, "Partial progress recorded")
	game.back_button.pressed.emit()
	_check(game.exit_confirmation.visible, "Partial progress prompts confirmation")
	_check(not game.target_input_controller.input_enabled, "Confirmation disables target input")
	game._on_object_found("egg_01")
	_check(game.found_objects.size() == 1, "Found callback ignored while confirmation open")
	game.exit_stay_button.pressed.emit()
	_check(not game.exit_confirmation.visible and game.target_input_controller.input_enabled, "Keep Playing restores input")
	_check(game.found_objects.size() == 1 and game.level_session_id == session, "Keep Playing preserves progress and session")

	print("Navigation failure and recovery")
	var home_path: String = nav.get_screen_path(nav.SCREEN_HOME)
	nav._screen_paths[nav.SCREEN_HOME] = "res://missing_home_for_test.tscn"
	game.back_button.pressed.emit()
	game.exit_leave_button.pressed.emit()
	nav._screen_paths[nav.SCREEN_HOME] = home_path
	_check(current_scene == game and game.exit_confirmation.visible and game.exit_title.text == "Couldn't go back",
		"Failed exit keeps scene and displays recovery")
	_check(not game.exit_leave_button.disabled and not game.exit_stay_button.disabled, "Recovery buttons enabled")
	game.exit_stay_button.pressed.emit()
	_check(game.target_input_controller.input_enabled and game.found_objects.size() == 1, "Failure cancellation restores progress and input")
	game.back_button.pressed.emit()
	game.exit_leave_button.pressed.emit()
	ready = await _wait_screen(nav.SCREEN_HOME)
	_check(ready, "Leave returns to Home")
	if not ready:
		_finish()
		return

	print("No progress, completion and error exit")
	_check(nav.navigate_to(nav.SCREEN_CATEGORIES), "Open categories accepted")
	ready = await _wait_screen(nav.SCREEN_CATEGORIES)
	_check(ready, "Categories opened")
	if not ready:
		_finish()
		return
	_check(nav.navigate_to_levels("everyday_world"), "Open level selection accepted")
	ready = await _wait_screen(nav.SCREEN_LEVELS)
	_check(ready, "Level selection opened")
	if not ready:
		_finish()
		return

	var opened: bool = await _open_game()
	_check(opened, "Game opened from Level Selection")
	if not opened:
		_finish()
		return
	game = current_scene
	_check(game.found_objects.has("apple_01") and game.target_input_controller.input_enabled, "Reopening resumes prior progress")
	game.back_button.pressed.emit()
	game.restart_button.pressed.emit()
	game.exit_leave_button.pressed.emit()
	game.back_button.pressed.emit()
	game.exit_leave_button.pressed.emit()
	ready = await _wait_screen(nav.SCREEN_LEVELS)
	_check(ready, "Restart then Save & exit returns to Level Selection")
	if not ready:
		_finish()
		return
	_check(current_scene.category_id == "everyday_world", "Back preserves browsed category")

	opened = await _open_game()
	_check(opened, "Game reopened for completion test")
	if not opened:
		_finish()
		return
	game = current_scene
	for id in game.target_objects:
		game._on_object_found(id)
	_check(game.is_level_completed and not game.target_input_controller.input_enabled, "Level completed and input disabled")
	var deadline := Time.get_ticks_msec() + 3000
	while not game.completion_overlay.visible and Time.get_ticks_msec() < deadline:
		await process_frame
		await create_timer(0.02).timeout
	_check(game.completion_overlay.visible and game.back_button.visible, "Back is present with completion overlay")
	game.back_button.pressed.emit()
	ready = await _wait_screen(nav.SCREEN_LEVELS)
	_check(ready, "Completed level exits without confirmation")
	if not ready:
		_finish()
		return

	opened = await _open_game()
	_check(opened, "Game reopened for error test")
	if not opened:
		_finish()
		return
	game = current_scene
	game._on_object_found("apple_01")
	game._show_loading_error()
	_check(game.error_overlay.visible and not game.target_input_controller.input_enabled, "Loading error disables input")
	game.back_button.pressed.emit()
	ready = await _wait_screen(nav.SCREEN_LEVELS)
	_check(ready, "Error overlay Back returns without confirmation")
	if not ready:
		_finish()
		return

	print("Root gameplay fallback")
	_check(nav.navigate_to_root(nav.SCREEN_GAME), "Root gameplay navigation accepted")
	ready = await _wait_screen(nav.SCREEN_GAME)
	_check(ready and not nav.can_go_back(), "Gameplay starts without history")
	if not ready:
		_finish()
		return
	game = current_scene
	game.back_button.pressed.emit()
	game.exit_leave_button.pressed.emit()
	ready = await _wait_screen(nav.SCREEN_HOME)
	_check(ready, "Save & exit without history falls back to Home")
	_finish()


func _open_game() -> bool:
	if not manager.select_level("everyday_world", "level_001"):
		return false
	if not nav.navigate_to(nav.SCREEN_GAME):
		return false
	return await _wait_screen(nav.SCREEN_GAME)


func _wait_screen(id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not nav.is_navigating() and current_scene != null and nav.get_current_screen_id() == id:
			await process_frame
			await process_frame
			return true
		await create_timer(0.02).timeout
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
	print("Expected: ", EXPECTED)
	quit(0 if failed == 0 and passed == EXPECTED else 1)
