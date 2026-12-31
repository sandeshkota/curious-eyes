
extends SceneTree


const GAME_PATH: String = \
	"res://scenes/game/game_screen.tscn"

const TEST_PATH: String = \
	"res://tests/navigation_test_screen.tscn"

const TEST_ID: String = "navigation_test"

const EXPECTED_ASSERTIONS: int = 56


var manager

var passed: int = 0

var failed: int = 0


func _initialize() -> void:

	_run.call_deferred()


func _run() -> void:

	await process_frame

	manager = root.get_node_or_null(
		"NavigationManager"
	)

	if manager == null:

		push_error("NavigationManager not found")

		quit(1)
		return

	var result := change_scene_to_file(GAME_PATH)

	if result != OK:

		push_error("Unable to load Game Screen")

		quit(1)
		return

	await _settle()

	await _test_initial_state()
	await _test_registration()
	await _test_forward_navigation()
	await _test_back_navigation()
	await _test_multiple_history()
	await _test_root_navigation()
	await _test_same_screen()
	await _test_failure_recovery()
	await _test_duplicate_navigation()
	await _test_failed_back_and_root()

	_print_summary()


func _settle() -> void:

	await process_frame
	await process_frame
	await process_frame


func _check(
	condition: bool,
	description: String
) -> void:

	if condition:

		passed += 1
		print("PASS: ", description)

	else:

		failed += 1
		print("FAIL: ", description)


func _section(title: String) -> void:

	print("\n--- ", title, " ---")


func _test_initial_state() -> void:

	_section("Initial navigation state")

	_check(
		manager.get_current_screen_id() == "game",
		"Initial screen is game"
	)

	_check(
		manager.is_screen_registered("game"),
		"Game screen is registered"
	)

	_check(
		manager.get_screen_path("game") == GAME_PATH,
		"Game scene path is correct"
	)

	_check(
		not manager.is_navigating(),
		"Navigation lock is clear"
	)

	_check(
		manager.get_history_depth() == 0,
		"Initial history is empty"
	)

	_check(
		not manager.has_navigation_error(),
		"No initial navigation error"
	)


func _test_registration() -> void:

	_section("Screen registration")

	_check(
		manager.register_screen(TEST_ID, TEST_PATH),
		"Valid screen registration succeeds"
	)

	_check(
		manager.is_screen_registered(TEST_ID),
		"Test screen is registered"
	)

	_check(
		manager.get_screen_path(TEST_ID) == TEST_PATH,
		"Registered scene path is correct"
	)

	_check(
		manager.register_screen(TEST_ID, TEST_PATH),
		"Identical registration is safe"
	)

	_check(
		not manager.register_screen(TEST_ID, GAME_PATH),
		"Conflicting registration is rejected"
	)

	_check(
		not manager.register_screen("duplicate", TEST_PATH),
		"Duplicate scene path is rejected"
	)

	_check(
		not manager.register_screen(
			"missing",
			"res://tests/nonexistent.tscn"
		),
		"Missing scene registration is rejected"
	)

	var registered: Dictionary = \
		manager.get_registered_screens()

	registered.clear()

	_check(
		manager.is_screen_registered(TEST_ID),
		"Registration dictionary is isolated"
	)


func _test_forward_navigation() -> void:

	_section("Forward navigation")

	var old_scene := current_scene

	_check(
		manager.navigate_to(TEST_ID),
		"Forward navigation accepted"
	)

	_check(
		manager.is_navigating(),
		"Navigation lock enabled"
	)

	await _settle()

	_check(
		manager.get_current_screen_id() == TEST_ID,
		"Destination screen is active"
	)

	_check(
		manager.get_history() == ["game"],
		"Previous screen recorded in history"
	)

	_check(
		not manager.is_navigating(),
		"Navigation lock released"
	)

	_check(
		not is_instance_valid(old_scene),
		"Previous Game Screen freed"
	)


func _test_back_navigation() -> void:

	_section("Back navigation")

	_check(
		manager.can_go_back(),
		"Back navigation available"
	)

	_check(
		manager.go_back(),
		"Back navigation accepted"
	)

	await _settle()

	_check(
		manager.get_current_screen_id() == "game",
		"Back returns to Game Screen"
	)

	_check(
		manager.get_history_depth() == 0,
		"Back removes history entry"
	)

	_check(
		not manager.can_go_back(),
		"Back unavailable with empty history"
	)


func _test_multiple_history() -> void:

	_section("Multiple history entries")

	manager.navigate_to(TEST_ID)
	await _settle()

	manager.navigate_to("game")
	await _settle()

	manager.navigate_to(TEST_ID)
	await _settle()

	_check(
		manager.get_history_depth() == 3,
		"Three history entries recorded"
	)

	_check(
		manager.get_history() == [
			"game",
			TEST_ID,
			"game"
		],
		"History order is correct"
	)

	var history_copy: Array[String] = \
		manager.get_history()

	history_copy.clear()

	_check(
		manager.get_history_depth() == 3,
		"History copy cannot mutate manager state"
	)

	manager.go_back()
	await _settle()

	_check(
		manager.get_history() == ["game", TEST_ID],
		"Back removes only the latest entry"
	)


func _test_root_navigation() -> void:

	_section("Root navigation")

	manager.navigate_to(TEST_ID)
	await _settle()

	_check(
		manager.navigate_to_root("game"),
		"Root navigation accepted"
	)

	await _settle()

	_check(
		manager.get_current_screen_id() == "game",
		"Root destination is active"
	)

	_check(
		manager.get_history_depth() == 0,
		"Root navigation clears history"
	)

	_check(
		not manager.can_go_back(),
		"Back unavailable after root navigation"
	)


func _test_same_screen() -> void:

	_section("Same-screen navigation")

	var original_scene := current_scene

	var original_history: Array[String] = \
		manager.get_history()

	_check(
		manager.navigate_to("game"),
		"Same-screen request accepted"
	)

	_check(
		current_scene == original_scene,
		"Same-screen request preserves scene"
	)

	_check(
		manager.get_history() == original_history,
		"Same-screen request preserves history"
	)

	_check(
		not manager.is_navigating(),
		"Same-screen request does not lock navigation"
	)


func _test_failure_recovery() -> void:

	_section("Failure and recovery")

	var original_scene := current_scene

	_check(
		not manager.navigate_to("unknown_screen"),
		"Unknown screen rejected"
	)

	_check(
		manager.has_navigation_error(),
		"Navigation error recorded"
	)

	_check(
		manager.get_last_error() ==
			manager.NavigationError.SCREEN_NOT_REGISTERED,
		"Unknown screen error code is correct"
	)

	_check(
		manager.get_last_failed_screen_id() ==
			"unknown_screen",
		"Failed destination recorded"
	)

	_check(
		current_scene == original_scene,
		"Failed navigation preserves active scene"
	)

	_check(
		not manager.is_navigating(),
		"Failure leaves navigation unlocked"
	)

	manager.navigate_to(TEST_ID)
	await _settle()

	_check(
		manager.get_current_screen_id() == TEST_ID,
		"Navigation recovers after failure"
	)

	_check(
		not manager.has_navigation_error(),
		"Successful navigation clears error"
	)

	manager.navigate_to_root("game")
	await _settle()


func _test_duplicate_navigation() -> void:

	_section("Duplicate navigation")

	_check(
		manager.navigate_to(TEST_ID),
		"First navigation request accepted"
	)

	_check(
		not manager.navigate_to(TEST_ID),
		"Duplicate navigation request rejected"
	)

	await _settle()

	_check(
		manager.get_current_screen_id() == TEST_ID,
		"Original transition completes"
	)

	_check(
		manager.get_history() == ["game"],
		"Duplicate request does not duplicate history"
	)

	_check(
		not manager.has_navigation_error(),
		"Duplicate request does not create an error"
	)


func _test_failed_back_and_root() -> void:

	_section("Failed Back and root navigation")

	var original_history: Array[String] = \
		manager.get_history()

	var original_scene := current_scene

	var original_path: String = \
		manager.get_screen_path("game")

	# Inject a missing scene path in memory.
	manager._screen_paths["game"] = \
		"res://tests/nonexistent.tscn"

	_check(
		not manager.go_back(),
		"Back rejects missing destination"
	)

	_check(
		manager.get_history() == original_history,
		"Failed Back preserves history"
	)

	_check(
		not manager.navigate_to_root("game"),
		"Root rejects missing destination"
	)

	_check(
		manager.get_history() == original_history,
		"Failed root preserves history"
	)

	_check(
		current_scene == original_scene,
		"Failed transitions preserve active scene"
	)

	# Restore the original registration.
	manager._screen_paths["game"] = original_path

	manager.go_back()
	await _settle()

	_check(
		manager.get_current_screen_id() == "game"
			and manager.get_history_depth() == 0
			and not manager.has_navigation_error(),
		"Back succeeds after destination is restored"
	)


func _print_summary() -> void:

	print("\n================================")
	print("Navigation Manager Test Summary")
	print("================================")

	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED_ASSERTIONS)

	var success: bool = \
		failed == 0 \
		and passed == EXPECTED_ASSERTIONS

	if success:

		print("ALL NAVIGATION TESTS PASSED")
		quit(0)

	else:

		print("NAVIGATION TESTS FAILED")
		quit(1)
