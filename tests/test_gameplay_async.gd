
extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")

const GAME_SCREEN_PATH = \
	"res://scenes/game/game_screen.tscn"

const LEVEL_PATH = "res://levels/level_001.json"
const LEVEL_ID = "level_001"
const INVALID_PATH = "res://levels/missing_test_level.json"

const EXPECTED_TESTS = 36

var passed: int = 0
var failed: int = 0

var game


func _initialize() -> void:

	_run_tests.call_deferred()


func _run_tests() -> void:

	print("\n--- ASYNC AND ERROR RECOVERY TESTS ---")

	await process_frame

	var level_manager := root.get_node_or_null(
		"LevelManager"
	)

	if level_manager == null:
		push_error("TEST ABORTED: LevelManager unavailable")
		quit(1)
		return

	if not level_manager.is_registry_loaded():
		push_error("TEST ABORTED: Registry not loaded")
		quit(1)
		return

	var game_scene := load(GAME_SCREEN_PATH) as PackedScene

	if game_scene == null:
		push_error("TEST ABORTED: Scene loading failed")
		quit(1)
		return

	game = game_scene.instantiate()

	if not game.has_method("load_level"):
		push_error("TEST ABORTED: Gameplay script unavailable")
		game.free()
		quit(1)
		return

	root.add_child(game)

	await process_frame
	await process_frame

	if game.current_level.is_empty():
		push_error("TEST ABORTED: Initial loading failed")
		game.queue_free()
		quit(1)
		return

	await _test_invalid_loading()

	await _test_pending_completion()

	await _test_overlay_initialisation()

	await _test_overlay_animation()

	await _test_error_recovery()

	game.queue_free()

	await process_frame
	await process_frame

	print("\n--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED_TESTS)

	quit(
		0 if failed == 0 and passed == EXPECTED_TESTS
		else 1
	)


func _test_invalid_loading() -> void:

	print("\nInvalid loading")

	game.load_level(LEVEL_PATH, LEVEL_ID)

	var target = game.target_objects.get("apple_01")

	target.find_object()

	var previous_session: int = game.level_session_id
	var previous_level: Dictionary = game.current_level.duplicate(true)

	var loaded: bool = game.load_level(
		INVALID_PATH,
		LEVEL_ID
	)

	_check(
		not loaded,
		"Missing level rejected"
	)

	_check(
		game.current_level == previous_level,
		"Existing level data preserved"
	)

	_check(
		game.level_session_id == previous_session,
		"Existing session preserved"
	)

	_check(
		game.found_objects.size() == 1,
		"Partial progress preserved"
	)

	_check(
		game.target_layer.get_child_count() == 4,
		"Existing target nodes preserved"
	)

	_check(
		is_instance_valid(target),
		"Existing target instance preserved"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Existing gameplay input preserved"
	)

	loaded = game.load_level(
		LEVEL_PATH,
		"incorrect_level_id"
	)

	_check(
		not loaded,
		"Incorrect level ID rejected"
	)

	_check(
		game.level_session_id == previous_session,
		"ID mismatch does not reset session"
	)

	await process_frame


func _test_pending_completion() -> void:

	print("\nPending completion callback")

	game.load_level(LEVEL_PATH, LEVEL_ID)

	_find_all_targets()

	_check(
		game.is_level_completed,
		"Completion triggered"
	)

	_check(
		not game.completion_overlay.visible,
		"Completion overlay initially delayed"
	)

	var previous_session: int = game.level_session_id

	var loaded: bool = game.load_level(
		LEVEL_PATH,
		LEVEL_ID
	)

	_check(
		loaded,
		"Reload during completion delay succeeds"
	)

	# Wait longer than the original completion delay.

	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout

	_check(
		not game.completion_overlay.visible,
		"Outdated completion callback ignored"
	)

	_check(
		not game.is_level_completed,
		"New level remains incomplete"
	)

	_check(
		game.found_objects.is_empty(),
		"New level progress remains clean"
	)

	_check(
		game.target_input_controller.input_enabled,
		"New level input remains enabled"
	)

	_check(
		game.level_session_id == previous_session + 1,
		"New session remains valid"
	)


func _test_overlay_initialisation() -> void:

	print("\nInterrupted overlay initialisation")

	game.load_level(LEVEL_PATH, LEVEL_ID)

	# show_completion awaits the next process frame.

	game.completion_overlay.show_completion(4, false)

	_check(
		game.completion_overlay.visible,
		"Overlay initialisation started"
	)

	var loaded: bool = game.load_level(
		LEVEL_PATH,
		LEVEL_ID
	)

	await process_frame
	await process_frame
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout

	_check(
		loaded,
		"Reload during overlay initialisation succeeds"
	)

	_check(
		not game.completion_overlay.visible,
		"Interrupted overlay remains hidden"
	)

	_check(
		game.completion_overlay.completion_tween == null,
		"Outdated overlay tween not created"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Gameplay input remains enabled"
	)


func _test_overlay_animation() -> void:

	print("\nInterrupted overlay animation")

	game.load_level(LEVEL_PATH, LEVEL_ID)

	game.completion_overlay.show_completion(4, false)

	await process_frame
	await process_frame

	_check(
		game.completion_overlay.visible,
		"Completion overlay visible"
	)

	var old_tween: Tween = \
		game.completion_overlay.completion_tween

	_check(
		old_tween != null and old_tween.is_valid(),
		"Completion animation started"
	)

	var loaded: bool = game.load_level(
		LEVEL_PATH,
		LEVEL_ID
	)

	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout

	_check(
		loaded,
		"Reload during animation succeeds"
	)

	_check(
		not game.completion_overlay.visible,
		"Completion overlay hidden after reload"
	)

	_check(
		old_tween != null and not old_tween.is_valid(),
		"Previous animation cancelled"
	)

	_check(
		game.completion_overlay.completion_tween == null,
		"Animation reference cleared"
	)


func _test_error_recovery() -> void:

	print("\nError recovery")

	game.load_level(LEVEL_PATH, LEVEL_ID)

	# Simulate the failure-handling branch.

	var loaded: bool = game.load_level(
		INVALID_PATH,
		LEVEL_ID
	)

	if not loaded:
		game._show_loading_error()

	_check(
		game.error_overlay.visible,
		"Error overlay displayed"
	)

	_check(
		not game.target_input_controller.input_enabled,
		"Gameplay input blocked"
	)

	_check(
		not game.completion_overlay.visible,
		"Completion overlay hidden during error"
	)

	# Simulate a second failed attempt.

	loaded = game.load_level(
		INVALID_PATH,
		LEVEL_ID
	)

	if not loaded:
		game._show_loading_error()

	_check(
		game.error_overlay.visible,
		"Repeated failure keeps error visible"
	)

	_check(
		not game.error_overlay.retry_button.disabled,
		"Retry remains available"
	)

	# Exercise the actual Retry button handler.

	game.error_overlay._on_retry_pressed()

	await process_frame
	await process_frame

	_check(
		not game.error_overlay.visible,
		"Successful Retry hides error overlay"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Successful Retry restores input"
	)

	_check(
		game.current_level.get("id", "") == LEVEL_ID
		and game.target_layer.get_child_count() == 4
		and game.found_objects.is_empty(),
		"Valid gameplay restored"
	)


func _find_all_targets() -> void:

	for target in game.target_objects.values():
		target.find_object()


func _check(condition: bool, description: String) -> void:

	if condition:
		passed += 1
		print("PASS: ", description)

	else:
		failed += 1
		print("FAIL: ", description)
