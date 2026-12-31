
extends SceneTree

const GAME_SCREEN_PATH = \
	"res://scenes/game/game_screen.tscn"

const EXPECTED_TESTS: int = 32

var passed: int = 0
var failed: int = 0

var game
var manager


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

	if game.current_level.is_empty():
		push_error("Initial level loading failed")
		game.queue_free()
		quit(1)
		return

	print("\n========================================")
	print("CATEGORY COMPLETION TESTS")
	print("========================================")

	await _test_completion_states()
	await _test_replay_reset()
	await _test_switch_reset()
	await _test_partial_progress()
	await _test_completion_overlay()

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

	await create_timer(0.85).timeout

	await process_frame


# ----------------------------------------
# GROUP 1: Completion states (12)
# ----------------------------------------

func _test_completion_states() -> void:

	print("\n--- Completion states ---")

	var configs: Array = [
		["everyday_world", "level_001", false],
		["everyday_world", "level_002", false],
		["everyday_world", "level_003", true],
		["nature_adventures", "level_004", true]
	]

	for config in configs:

		await _switch_to(config[0], config[1])

		_check(
			game.get_completion_state()
				== game.CompletionState.IN_PROGRESS,
			config[1] + ": starts in progress"
		)

		await _complete_current_level()

		var expected_state: int = \
			game.CompletionState.CATEGORY_COMPLETED \
			if config[2] \
			else game.CompletionState.LEVEL_COMPLETED

		_check(
			game.get_completion_state()
				== expected_state,
			config[1] + ": correct completion state"
		)

		_check(
			game.is_category_completed() == config[2]
			and game.is_level_completed,
			config[1] + ": completion flags correct"
		)


# ----------------------------------------
# GROUP 2: Replay reset (3)
# ----------------------------------------

func _test_replay_reset() -> void:

	print("\n--- Replay reset ---")

	await _switch_to(
		"everyday_world",
		"level_003"
	)

	await _complete_current_level()

	game.completion_overlay._on_replay_pressed()

	await process_frame
	await process_frame

	_check(
		game.get_completion_state()
			== game.CompletionState.IN_PROGRESS,
		"Replay resets completion state"
	)

	_check(
		not game.is_category_completed()
		and not game.is_level_completed,
		"Replay clears completion flags"
	)

	_check(
		game.found_objects.is_empty()
		and game.target_input_controller.input_enabled,
		"Replay restores gameplay"
	)


# ----------------------------------------
# GROUP 3: Cross-category reset (3)
# ----------------------------------------

func _test_switch_reset() -> void:

	print("\n--- Cross-category reset ---")

	await _switch_to(
		"nature_adventures",
		"level_004"
	)

	await _complete_current_level()

	await _switch_to(
		"everyday_world",
		"level_001"
	)

	_check(
		game.get_completion_state()
			== game.CompletionState.IN_PROGRESS,
		"Cross-category switch resets state"
	)

	_check(
		not game.is_category_completed()
		and not game.is_level_completed,
		"Previous completion flags cleared"
	)

	_check(
		not game.completion_overlay.visible
		and game.found_objects.is_empty(),
		"Previous completion UI and progress cleared"
	)


# ----------------------------------------
# GROUP 4: Partial progress (2)
# ----------------------------------------

func _test_partial_progress() -> void:

	print("\n--- Partial progress ---")

	await _switch_to(
		"everyday_world",
		"level_003"
	)

	var target = game.target_objects.get(
		"carrot_01"
	)

	if is_instance_valid(target):
		target.find_object()

	_check(
		game.found_objects.size() == 1
		and game.get_completion_state()
			== game.CompletionState.IN_PROGRESS,
		"Partial progress does not complete category"
	)

	_check(
		not game.is_category_completed()
		and not game.is_level_completed
		and not game.completion_overlay.visible,
		"Completion remains inactive"
	)


func _print_summary() -> void:

	print("\n========================================")
	print("CATEGORY COMPLETION TEST SUMMARY")
	print("========================================")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED_TESTS)
	print("========================================")



func _test_completion_overlay() -> void:

	print("\n--- Category completion overlay ---")

	await _switch_to(
		"everyday_world",
		"level_003"
	)

	await _complete_current_level()

	var overlay = game.completion_overlay

	_check(
		overlay.visible,
		"Category completion overlay visible"
	)

	_check(
		overlay.title_label.text == "World Complete!",
		"Category completion title correct"
	)

	_check(
		overlay.stars.texture
			== overlay.TROPHY_TEXTURE,
		"Trophy texture displayed"
	)

	_check(
		overlay.status_label.visible
		and overlay.status_label.text
			== "Everyday World",
		"Correct category name displayed"
	)

	_check(
		not overlay.next_level_button.visible
		and overlay.next_level_button.disabled,
		"Next Level hidden and disabled"
	)

	_check(
		overlay.replay_button.text == "Replay Level"
		and not overlay.replay_button.disabled,
		"Category replay available"
	)

	await _switch_to(
		"nature_adventures",
		"level_004"
	)

	await _complete_current_level()

	_check(
		overlay.status_label.text
			== "Nature Adventures",
		"Second category name displayed correctly"
	)

	_check(
		overlay.title_label.text == "World Complete!"
		and not overlay.next_level_button.visible,
		"Single-level category celebration correct"
	)

	await _switch_to(
		"everyday_world",
		"level_001"
	)

	await _complete_current_level()

	_check(
		overlay.title_label.text == "Level Complete!",
		"Normal completion title restored"
	)

	_check(
		overlay.stars.texture
			== overlay.original_stars_texture,
		"Original stars texture restored"
	)

	_check(
		overlay.next_level_button.visible
		and not overlay.next_level_button.disabled,
		"Next Level visibility and availability restored"
	)

	_check(
		not overlay.status_label.visible
		and overlay.replay_button.text == "Replay",
		"Category-specific UI state cleared"
	)
