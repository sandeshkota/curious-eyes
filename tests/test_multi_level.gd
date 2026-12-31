
extends SceneTree

const GAME_SCREEN_PATH = \
	"res://scenes/game/game_screen.tscn"

const EXPECTED_TESTS: int = 68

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
		push_error("LevelManager autoload not found")
		quit(1)
		return

	if not manager.is_registry_loaded():
		push_error("Level registry not loaded")
		quit(1)
		return

	var game_scene := load(
		GAME_SCREEN_PATH
	) as PackedScene

	if game_scene == null:
		push_error("Game Screen could not be loaded")
		quit(1)
		return

	game = game_scene.instantiate()

	if not game.has_method("switch_level"):
		push_error("switch_level() is unavailable")
		game.free()
		quit(1)
		return

	root.add_child(game)

	await process_frame
	await process_frame

	if game.current_level.is_empty():
		push_error("Initial level loading failed")
		game.queue_free()
		quit(1)
		return

	print("\n========================================")
	print("MULTI-LEVEL AND CATEGORY TESTS")
	print("========================================")

	_test_registry()
	await _test_all_levels()
	await _test_state_isolation()
	await _test_invalid_selections()
	_test_category_progression()
	await _test_scene_dimensions()
	await _test_repeated_switching()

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


func _get_tray_count() -> int:

	var tray_items: HBoxContainer = \
		game.get_node_or_null(
			"MainLayout/TargetTray/TrayScroll/TrayItems"
		) as HBoxContainer

	if tray_items == null:
		return -1

	return tray_items.get_child_count()


# ----------------------------------------
# GROUP 1: Registry structure (8)
# ----------------------------------------

func _test_registry() -> void:

	print("\n--- Registry structure ---")

	_check(
		manager.is_registry_loaded(),
		"Registry is loaded"
	)

	_check(
		manager.get_category_count() == 2,
		"Two enabled categories"
	)

	_check(
		not manager.get_category(
			"everyday_world"
		).is_empty(),
		"Everyday World exists"
	)

	_check(
		not manager.get_category(
			"nature_adventures"
		).is_empty(),
		"Nature Adventures exists"
	)

	_check(
		manager.get_level_count(
			"everyday_world"
		) == 3,
		"Everyday World contains three levels"
	)

	_check(
		manager.get_level_count(
			"nature_adventures"
		) == 1,
		"Nature Adventures contains one level"
	)

	_check(
		manager.get_category(
			"invalid_category"
		).is_empty(),
		"Unknown category returns empty data"
	)

	_check(
		manager.get_level(
			"everyday_world",
			"level_004"
		).is_empty(),
		"Level lookup respects category boundaries"
	)


# ----------------------------------------
# GROUP 2: All four levels (24)
# ----------------------------------------

func _test_all_levels() -> void:

	print("\n--- Loading all levels ---")

	await _verify_level(
		"everyday_world",
		"level_001",
		4
	)

	await _verify_level(
		"everyday_world",
		"level_002",
		6
	)

	await _verify_level(
		"everyday_world",
		"level_003",
		8
	)

	await _verify_level(
		"nature_adventures",
		"level_004",
		5
	)


func _verify_level(
	category_id: String,
	level_id: String,
	expected_targets: int
) -> void:

	var success: bool = game.switch_level(
		category_id,
		level_id
	)

	await process_frame
	await process_frame

	_check(
		success,
		level_id + ": switching succeeds"
	)

	_check(
		game.current_level.get("id", "") == level_id,
		level_id + ": correct active level"
	)

	_check(
		game.total_targets == expected_targets,
		level_id + ": correct target count"
	)

	_check(
		game.target_layer.get_child_count()
			== expected_targets,
		level_id + ": correct target nodes"
	)

	_check(
		_get_tray_count() == expected_targets,
		level_id + ": correct tray items"
	)

	_check(
		manager.get_current_category_id()
			== category_id
		and manager.get_current_level_id()
			== level_id,
		level_id + ": manager selection matches"
	)


# ----------------------------------------
# GROUP 3: State isolation (8)
# ----------------------------------------

func _test_state_isolation() -> void:

	print("\n--- Gameplay state isolation ---")

	game.switch_level(
		"everyday_world",
		"level_001"
	)

	await process_frame

	var old_target = game.target_objects.get(
		"apple_01"
	)

	if is_instance_valid(old_target):
		old_target.find_object()

	_check(
		game.found_objects.size() == 1,
		"Garden progress recorded"
	)

	var old_session: int = game.level_session_id

	var old_instance: int = game.get_instance_id()

	game.switch_level(
		"everyday_world",
		"level_003"
	)

	await process_frame
	await process_frame

	_check(
		game.found_objects.is_empty(),
		"Farm starts with clean progress"
	)

	_check(
		game.level_session_id == old_session + 1,
		"New gameplay session created"
	)

	_check(
		not is_instance_valid(old_target),
		"Previous target instance freed"
	)

	_check(
		game.get_instance_id() == old_instance,
		"Game Screen instance reused"
	)

	_check(
		game.background_layer.texture == null,
		"Previous background cleared"
	)

	var farm_apple = game.target_objects.get(
		"apple_01"
	)

	_check(
		is_instance_valid(farm_apple)
		and not farm_apple.is_found,
		"Repeated object ID has independent state"
	)

	_check(
		not game.is_level_completed
		and not game.completion_overlay.visible
		and game.target_input_controller.input_enabled,
		"New level is ready for gameplay"
	)


# ----------------------------------------
# GROUP 4: Invalid selections (8)
# ----------------------------------------

func _test_invalid_selections() -> void:

	print("\n--- Invalid level selections ---")

	game.switch_level(
		"nature_adventures",
		"level_004"
	)

	await process_frame

	var target = game.target_objects.get(
		"beach_ball_01"
	)

	if is_instance_valid(target):
		target.find_object()

	var previous_session: int = \
		game.level_session_id

	var invalid_category: bool = game.switch_level(
		"invalid_category",
		"level_004"
	)

	_check(
		not invalid_category,
		"Invalid category rejected"
	)

	var invalid_level: bool = game.switch_level(
		"nature_adventures",
		"invalid_level"
	)

	_check(
		not invalid_level,
		"Invalid level rejected"
	)

	var wrong_category: bool = game.switch_level(
		"everyday_world",
		"level_004"
	)

	_check(
		not wrong_category,
		"Incorrect category-level combination rejected"
	)

	_check(
		game.current_level.get("id", "") == "level_004",
		"Active level preserved"
	)

	_check(
		game.found_objects.size() == 1,
		"Existing progress preserved"
	)

	_check(
		game.level_session_id == previous_session,
		"Gameplay session unchanged"
	)

	_check(
		manager.get_current_category_id()
			== "nature_adventures"
		and manager.get_current_level_id()
			== "level_004",
		"Manager selection preserved"
	)

	_check(
		game.target_input_controller.input_enabled,
		"Gameplay input remains enabled"
	)


# ----------------------------------------
# GROUP 5: Category progression (8)
# ----------------------------------------

func _test_category_progression() -> void:

	print("\n--- Category progression ---")

	game.switch_level(
		"everyday_world",
		"level_001"
	)

	_check(
		manager.has_next_level(),
		"Garden has a next level"
	)

	var next_level: Dictionary = \
		manager.get_next_level()

	_check(
		next_level.get("id", "") == "level_002",
		"Garden progresses to Toy Room"
	)

	game.switch_level(
		"everyday_world",
		"level_002"
	)

	next_level = manager.get_next_level()

	_check(
		next_level.get("id", "") == "level_003",
		"Toy Room progresses to Farm"
	)

	game.switch_level(
		"everyday_world",
		"level_003"
	)

	_check(
		not manager.has_next_level(),
		"Farm has no next level in category"
	)

	_check(
		manager.is_last_level_in_category(),
		"Farm is the final Everyday World level"
	)

	_check(
		manager.get_next_level().is_empty(),
		"Progression does not cross categories"
	)

	game.switch_level(
		"nature_adventures",
		"level_004"
	)

	_check(
		manager.get_current_level_index() == 0,
		"Beach is first in its category"
	)

	_check(
		manager.is_last_level_in_category()
		and not manager.has_next_level(),
		"Single-level category ends correctly"
	)


# ----------------------------------------
# GROUP 6: Scene dimensions (6)
# ----------------------------------------

func _test_scene_dimensions() -> void:

	print("\n--- Scene dimensions and scaling ---")

	game.switch_level(
		"everyday_world",
		"level_001"
	)

	await process_frame

	_check(
		game.scene_size == Vector2(1920, 800),
		"Garden scene dimensions correct"
	)

	game.switch_level(
		"nature_adventures",
		"level_004"
	)

	await process_frame

	_check(
		game.scene_size == Vector2(1600, 900),
		"Beach scene dimensions correct"
	)

	var scene_scale: Vector2 = \
		game.scene_content.scale

	_check(
		is_equal_approx(
			scene_scale.x,
			scene_scale.y
		) and scene_scale.x > 0.0,
		"Scene uses uniform positive scaling"
	)

	var beach_ball = game.target_objects.get(
		"beach_ball_01"
	)

	var position_valid: bool = false

	if is_instance_valid(beach_ball):
		var expected_position := Vector2(
			0.18 * 1600,
			0.30 * 900
		)

		position_valid = \
			beach_ball.position.is_equal_approx(
				expected_position
			)

	_check(
		position_valid,
		"Normalized target positioning correct"
	)

	var scaled_size: Vector2 = \
		game.scene_size * scene_scale

	var available_size: Vector2 = \
		game.play_area.size

	_check(
		scaled_size.x <= available_size.x + 0.01
		and scaled_size.y <= available_size.y + 0.01,
		"Scene fits within play area"
	)

	game.switch_level(
		"everyday_world",
		"level_001"
	)

	await process_frame

	_check(
		game.scene_size == Vector2(1920, 800),
		"Original scene dimensions restored"
	)


# ----------------------------------------
# GROUP 7: Repeated switching (6)
# ----------------------------------------

func _test_repeated_switching() -> void:

	print("\n--- Repeated cross-level switching ---")
	# This stress test specifically exercises empty, freshly loaded sessions.
	# Resume and cross-level session preservation are covered by Step 72 tests.
	game._on_replay_requested()
	root.get_node("ProgressManager").unfinished.clear()

	var level_configs: Array = [
		["everyday_world", "level_001", 4],
		["everyday_world", "level_002", 6],
		["everyday_world", "level_003", 8],
		["nature_adventures", "level_004", 5]
	]

	var original_instance: int = \
		game.get_instance_id()

	var original_session: int = \
		game.level_session_id

	var switches_successful: bool = true
	var target_counts_correct: bool = true
	var tray_counts_correct: bool = true
	var states_clean: bool = true

	var switch_count: int = 0

	for cycle in range(10):

		for config in level_configs:

			var success: bool = game.switch_level(
				config[0],
				config[1]
			)

			switch_count += 1

			await process_frame
			await process_frame

			if not success:
				switches_successful = false

			if game.target_objects.size() != config[2] \
				or game.target_layer.get_child_count() \
					!= config[2]:
				target_counts_correct = false

			if _get_tray_count() != config[2]:
				tray_counts_correct = false

			if not game.found_objects.is_empty() \
				or game.is_level_completed \
				or game.completion_overlay.visible \
				or not game.target_input_controller.input_enabled:
				states_clean = false

	_check(
		switches_successful and switch_count == 40,
		"All 40 level switches succeed"
	)

	_check(
		target_counts_correct,
		"Target counts remain correct"
	)

	_check(
		tray_counts_correct,
		"Tray counts remain correct"
	)

	_check(
		states_clean,
		"Gameplay state remains clean"
	)

	_check(
		game.get_instance_id() == original_instance,
		"Same Game Screen throughout stress test"
	)

	_check(
		game.level_session_id
			== original_session + 40,
		"All 40 gameplay sessions accounted for"
	)


func _print_summary() -> void:

	print("\n========================================")
	print("MULTI-LEVEL TEST SUMMARY")
	print("========================================")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED_TESTS)
	print("========================================")
