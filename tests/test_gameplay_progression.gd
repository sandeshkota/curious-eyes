
extends SceneTree

const GAME_SCREEN_PATH = \
	"res://scenes/game/game_screen.tscn"

const INVALID_LEVEL_PATH = \
	"user://test_progression_invalid.json"

const EXPECTED_TESTS: int = 48

var passed: int = 0
var failed: int = 0

var game
var manager
var overlay

var next_button: Button
var replay_button: Button
var status_label: Label

var original_registry: Array[Dictionary] = []


func _initialize() -> void:
	_run_tests.call_deferred()


func _run_tests() -> void:

	await process_frame

	manager = root.get_node_or_null("LevelManager")

	if manager == null:
		push_error("LevelManager not found")
		quit(1)
		return

	if not manager.is_registry_loaded():
		push_error("Registry not loaded")
		quit(1)
		return

	var game_scene := load(
		GAME_SCREEN_PATH
	) as PackedScene

	if game_scene == null:
		push_error("Game Screen not found")
		quit(1)
		return

	game = game_scene.instantiate()
	root.add_child(game)

	await process_frame
	await process_frame

	overlay = game.completion_overlay

	next_button = overlay.next_level_button
	replay_button = overlay.replay_button
	status_label = overlay.status_label

	original_registry.assign(
		manager._categories.duplicate(true)
	)

	print("\n========================================")
	print("GAMEPLAY PROGRESSION TESTS")
	print("========================================")

	await _test_availability()
	await _test_successful_progression()
	await _test_category_boundaries()
	await _test_duplicate_navigation()
	await _test_failed_transition()
	await _test_retry_recovery()
	await _test_replay()

	_restore_registry()
	_remove_test_file()

	game.queue_free()

	await process_frame
	await process_frame

	_print_summary()

	if failed == 0 and passed == EXPECTED_TESTS:
		quit(0)
	else:
		quit(1)


func _check(condition: bool, message: String) -> void:

	if condition:
		passed += 1
		print("PASS: ", message)
	else:
		failed += 1
		print("FAIL: ", message)


func _switch_to(
	category_id: String,
	level_id: String
) -> void:

	game.switch_level(category_id, level_id)

	await process_frame
	await process_frame


func _complete_current_level() -> void:

	for target in game.target_objects.values():

		if is_instance_valid(target):
			target.find_object()

	# Allow completion delay and animation to finish.
	await create_timer(0.85).timeout

	await process_frame


func _press_next() -> void:

	overlay._on_next_level_pressed()

	await process_frame
	await process_frame


func _restore_registry() -> void:

	manager._categories.assign(
		original_registry.duplicate(true)
	)


func _remove_test_file() -> void:

	if FileAccess.file_exists(INVALID_LEVEL_PATH):

		DirAccess.remove_absolute(
			ProjectSettings.globalize_path(
				INVALID_LEVEL_PATH
			)
		)


func _inject_invalid_next_level() -> bool:

	var file := FileAccess.open(
		INVALID_LEVEL_PATH,
		FileAccess.WRITE
	)

	if file == null:
		return false

	file.store_string(
		JSON.stringify({
			"schema_version": 999,
			"id": "level_002"
		})
	)

	file.close()

	# Modify only the in-memory registry.
	# Production JSON files remain untouched.

	for category in manager._categories:

		if category.get("id", "") != "everyday_world":
			continue

		for level in category["levels"]:

			if level.get("id", "") == "level_002":

				level["path"] = INVALID_LEVEL_PATH
				return true

	return false


# ----------------------------------------
# GROUP 1: Button availability (8)
# ----------------------------------------

func _test_availability() -> void:

	print("\n--- Next Level availability ---")

	var configs: Array = [
		["everyday_world", "level_001", true],
		["everyday_world", "level_002", true],
		["everyday_world", "level_003", false],
		["nature_adventures", "level_004", false]
	]

	for config in configs:

		await _switch_to(config[0], config[1])

		await _complete_current_level()

		_check(
			overlay.visible
			and game.is_level_completed,
			config[1] + ": completion displayed"
		)

		_check(
			next_button.disabled == not config[2],
			config[1] + ": correct button availability"
		)


# ----------------------------------------
# GROUP 2: Successful progression (10)
# ----------------------------------------

func _test_successful_progression() -> void:

	print("\n--- Successful progression ---")

	await _switch_to(
		"everyday_world",
		"level_001"
	)

	await _complete_current_level()

	var previous_session: int = game.level_session_id

	await _press_next()

	_check(
		game.current_level.get("id", "") == "level_002",
		"Garden progresses to Toy Room"
	)

	_check(
		manager.get_current_level_id() == "level_002",
		"Manager selection updated"
	)

	_check(
		game.total_targets == 6
		and game.target_objects.size() == 6,
		"Toy Room targets loaded"
	)

	_check(
		game.found_objects.is_empty(),
		"Toy Room progress reset"
	)

	_check(
		game.level_session_id == previous_session + 1,
		"Exactly one new gameplay session"
	)

	_check(
		not overlay.visible,
		"Completion overlay hidden"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Gameplay input enabled"
	)

	await _complete_current_level()

	await _press_next()

	_check(
		game.current_level.get("id", "") == "level_003",
		"Toy Room progresses to Farm"
	)

	_check(
		game.total_targets == 8
		and game.found_objects.is_empty(),
		"Farm starts with eight undiscovered targets"
	)

	_check(
		manager.get_current_category_id()
			== "everyday_world",
		"Category remains unchanged"
	)


# ----------------------------------------
# GROUP 3: Category boundaries (4)
# ----------------------------------------

func _test_category_boundaries() -> void:

	print("\n--- Category boundaries ---")

	await _switch_to(
		"everyday_world",
		"level_003"
	)

	await _complete_current_level()

	_check(
		next_button.disabled,
		"Farm Next Level disabled"
	)

	await _press_next()

	_check(
		game.current_level.get("id", "") == "level_003"
		and game.is_level_completed,
		"Farm cannot progress beyond category"
	)

	await _switch_to(
		"nature_adventures",
		"level_004"
	)

	await _complete_current_level()

	_check(
		next_button.disabled,
		"Beach Next Level disabled"
	)

	await _press_next()

	_check(
		game.current_level.get("id", "") == "level_004"
		and manager.get_current_category_id()
			== "nature_adventures",
		"Beach cannot cross category boundary"
	)


# ----------------------------------------
# GROUP 4: Duplicate navigation (4)
# ----------------------------------------

func _test_duplicate_navigation() -> void:

	print("\n--- Duplicate navigation ---")

	await _switch_to(
		"everyday_world",
		"level_001"
	)

	await _complete_current_level()

	var previous_session: int = game.level_session_id

	# Simulate repeated button handler calls
	# within the same frame.

	overlay._on_next_level_pressed()
	overlay._on_next_level_pressed()
	overlay._on_next_level_pressed()

	await process_frame
	await process_frame

	_check(
		game.current_level.get("id", "") == "level_002",
		"Repeated requests do not skip Toy Room"
	)

	_check(
		game.level_session_id == previous_session + 1,
		"Only one gameplay session created"
	)

	_check(
		game.target_layer.get_child_count() == 6,
		"No duplicate target nodes"
	)

	_check(
		game.found_objects.is_empty()
		and not game.is_level_completed,
		"New gameplay state remains clean"
	)


# ----------------------------------------
# GROUP 5: Failed transition (10)
# ----------------------------------------

func _test_failed_transition() -> void:

	print("\n--- Failed transition and rollback ---")

	await _switch_to(
		"everyday_world",
		"level_001"
	)

	await _complete_current_level()

	var previous_session: int = game.level_session_id

	var injected: bool = _inject_invalid_next_level()

	_check(
		injected,
		"Invalid test level successfully injected"
	)

	await _press_next()

	_check(
		game.current_level.get("id", "") == "level_001",
		"Garden remains active"
	)

	_check(
		manager.get_current_level_id() == "level_001",
		"Manager selection rolled back"
	)

	_check(
		manager.get_current_category_id()
			== "everyday_world",
		"Original category preserved"
	)

	_check(
		game.found_objects.size() == 4,
		"Completed progress preserved"
	)

	_check(
		game.level_session_id == previous_session,
		"Gameplay session unchanged"
	)

	_check(
		game.is_level_completed and overlay.visible,
		"Completion overlay remains visible"
	)

	_check(
		status_label.visible
		and not status_label.text.is_empty(),
		"Recovery message displayed"
	)

	_check(
		next_button.text == "Try Again"
		and not next_button.disabled
		and not replay_button.disabled,
		"Recovery buttons available"
	)

	_check(
		not game.target_input_controller.input_enabled,
		"Completed gameplay input remains disabled"
	)


# ----------------------------------------
# GROUP 6: Retry and recovery (6)
# ----------------------------------------

func _test_retry_recovery() -> void:

	print("\n--- Retry and error recovery ---")

	_restore_registry()

	await _press_next()

	_check(
		game.current_level.get("id", "") == "level_002",
		"Retry successfully loads Toy Room"
	)

	_check(
		game.found_objects.is_empty(),
		"Retry starts with clean progress"
	)

	_check(
		not overlay.visible,
		"Completion overlay hidden after retry"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Gameplay input restored"
	)

	await _complete_current_level()

	_check(
		next_button.text == "Next Level"
		and not next_button.disabled,
		"Normal Next Level button restored"
	)

	_check(
		not status_label.visible,
		"Previous error message cleared"
	)


# ----------------------------------------
# GROUP 7: Replay after progression (6)
# ----------------------------------------

func _test_replay() -> void:

	print("\n--- Replay after progression ---")

	await _switch_to(
		"everyday_world",
		"level_001"
	)

	await _complete_current_level()

	await _press_next()

	await _complete_current_level()

	var previous_session: int = game.level_session_id

	overlay._on_replay_pressed()

	await process_frame
	await process_frame

	_check(
		game.current_level.get("id", "") == "level_002",
		"Replay stays on progressed level"
	)

	_check(
		manager.get_current_level_id() == "level_002",
		"Manager selection preserved during replay"
	)

	_check(
		game.found_objects.is_empty(),
		"Replay clears discovered objects"
	)

	_check(
		game.total_targets == 6
		and game.target_layer.get_child_count() == 6,
		"Replay recreates correct targets"
	)

	_check(
		game.level_session_id == previous_session + 1,
		"Replay creates exactly one new session"
	)

	_check(
		not overlay.visible
		and not game.is_level_completed
		and game.target_input_controller.input_enabled,
		"Replay restores playable state"
	)


func _print_summary() -> void:

	print("\n========================================")
	print("GAMEPLAY PROGRESSION TEST SUMMARY")
	print("========================================")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED_TESTS)
	print("========================================")
