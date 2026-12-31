
extends SceneTree

const GAME_SCREEN_PATH = \
	"res://scenes/game/game_screen.tscn"

const LEVEL_PATH = "res://levels/level_001.json"
const LEVEL_ID = "level_001"
const EXPECTED_TARGETS = 4

var passed: int = 0
var failed: int = 0

var game


func _initialize() -> void:

	_run_tests.call_deferred()



func _run_tests() -> void:

	print("\n--- GAMEPLAY LIFECYCLE TESTS ---")

	# Allow Autoload initialisation.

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

	# Load the Game Screen at runtime.

	var game_scene := load(GAME_SCREEN_PATH) as PackedScene

	if game_scene == null:
		push_error("TEST ABORTED: Game Screen loading failed")
		quit(1)
		return

	game = game_scene.instantiate()

	# Ensure the gameplay script compiled successfully.

	if not game.has_method("load_level"):
		push_error("TEST ABORTED: Game Screen script unavailable")
		game.free()
		quit(1)
		return

	root.add_child(game)

	await process_frame
	await process_frame

	# Ensure initial gameplay loading succeeded.

	if game.current_level.is_empty():
		push_error("TEST ABORTED: Initial level loading failed")
		game.queue_free()
		quit(1)
		return

	_test_initial_load()

	await _test_repeated_loading()

	await _test_partial_progress_reset()

	await _test_unloading()

	await _test_reload_after_unloading()

	game.queue_free()

	await process_frame
	await process_frame

	print("\n--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)

	# Prevent incomplete test runs from reporting success.

	quit(0 if failed == 0 and passed == 42 else 1)


func _test_initial_load() -> void:

	print("\nInitial loading")

	_check(
		game.current_level.get("id", "") == LEVEL_ID,
		"Correct level loaded"
	)

	_check(
		game.total_targets == EXPECTED_TARGETS,
		"Correct total target count"
	)

	_check(
		game.target_layer.get_child_count() == EXPECTED_TARGETS,
		"Correct target node count"
	)

	_check(
		game.target_objects.size() == EXPECTED_TARGETS,
		"Correct target reference count"
	)

	_check(
		game.found_objects.is_empty(),
		"No objects initially found"
	)

	_check(
		not game.is_level_completed,
		"Level initially incomplete"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Gameplay input enabled"
	)

	_check(
		game.background_layer.texture != null,
		"Background loaded"
	)

	_check(
		not game.completion_overlay.visible,
		"Completion overlay hidden"
	)

	_check(
		not game.error_overlay.visible,
		"Error overlay hidden"
	)


func _test_repeated_loading() -> void:

	print("\nRepeated loading")

	var instance_id: int = game.get_instance_id()
	var previous_session: int = game.level_session_id

	var all_loads_successful := true
	var stable_node_count := true
	var stable_reference_count := true
	var correct_session_increment := true
	var stable_instance := true
	var old_targets_freed := true
	var progress_reset := true

	for i in range(20):

		var old_targets: Array = \
			game.target_layer.get_children()

		var loaded: bool = game.load_level(
			LEVEL_PATH,
			LEVEL_ID
		)

		if not loaded:
			all_loads_successful = false
			break

		await process_frame
		await process_frame

		if game.target_layer.get_child_count() != EXPECTED_TARGETS:
			stable_node_count = false

		if game.target_objects.size() != EXPECTED_TARGETS:
			stable_reference_count = false

		if game.level_session_id != previous_session + 1:
			correct_session_increment = false

		if game.get_instance_id() != instance_id:
			stable_instance = false

		if not game.found_objects.is_empty():
			progress_reset = false

		for old_target in old_targets:

			if is_instance_valid(old_target):
				old_targets_freed = false

		previous_session = game.level_session_id

	_check(
		all_loads_successful,
		"20 consecutive level loads successful"
	)

	_check(
		stable_node_count,
		"No target node accumulation"
	)

	_check(
		stable_reference_count,
		"No target reference accumulation"
	)

	_check(
		correct_session_increment,
		"Session increments correctly"
	)

	_check(
		stable_instance,
		"Game Screen instance retained"
	)

	_check(
		old_targets_freed,
		"Previous target instances freed"
	)

	_check(
		progress_reset,
		"Progress reset on every load"
	)


func _test_partial_progress_reset() -> void:

	print("\nPartial progress reset")

	var target = game.target_objects.get("apple_01")

	_check(
		is_instance_valid(target),
		"Apple target available"
	)

	if not is_instance_valid(target):
		return

	target.find_object()

	_check(
		game.found_objects.size() == 1,
		"Object discovery registered"
	)

	_check(
		target.is_found,
		"Target marked as found"
	)

	var loaded: bool = game.load_level(
		LEVEL_PATH,
		LEVEL_ID
	)

	await process_frame
	await process_frame

	_check(
		loaded,
		"Reload during partial progress succeeds"
	)

	_check(
		game.found_objects.is_empty(),
		"Partial progress cleared"
	)

	_check(
		not is_instance_valid(target),
		"Previous animated target freed"
	)

	var new_target = game.target_objects.get("apple_01")

	_check(
		is_instance_valid(new_target),
		"Replacement target created"
	)

	_check(
		is_instance_valid(new_target) and not new_target.is_found,
		"Replacement target is undiscovered"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Gameplay input restored"
	)


func _test_unloading() -> void:

	print("\nLevel unloading")

	var previous_session: int = game.level_session_id

	game._unload_level()

	await process_frame
	await process_frame

	_check(
		game.target_layer.get_child_count() == 0,
		"All target nodes removed"
	)

	_check(
		game.target_objects.is_empty(),
		"All target references cleared"
	)

	_check(
		game.found_objects.is_empty(),
		"Found objects cleared"
	)

	_check(
		game.total_targets == 0,
		"Total target count reset"
	)

	_check(
		game.current_level.is_empty(),
		"Level configuration cleared"
	)

	_check(
		game.background_layer.texture == null,
		"Background reference cleared"
	)

	_check(
		not game.target_input_controller.input_enabled,
		"Gameplay input disabled"
	)

	_check(
		not game.is_level_completed,
		"Completion state cleared"
	)

	_check(
		not game.completion_overlay.visible,
		"Completion overlay hidden"
	)

	_check(
		game.level_session_id == previous_session + 1,
		"Previous session invalidated"
	)


func _test_reload_after_unloading() -> void:

	print("\nReload after unloading")

	var loaded: bool = game.load_level(
		LEVEL_PATH,
		LEVEL_ID
	)

	await process_frame
	await process_frame

	_check(
		loaded,
		"Level reload successful"
	)

	_check(
		game.target_layer.get_child_count() == EXPECTED_TARGETS,
		"All targets restored"
	)

	_check(
		game.target_objects.size() == EXPECTED_TARGETS,
		"Target references restored"
	)

	_check(
		game.background_layer.texture != null,
		"Background restored"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Gameplay input restored"
	)

	_check(
		game.found_objects.is_empty(),
		"New gameplay state is clean"
	)


func _check(condition: bool, description: String) -> void:

	if condition:

		passed += 1
		print("PASS: ", description)

	else:

		failed += 1
		print("FAIL: ", description)
