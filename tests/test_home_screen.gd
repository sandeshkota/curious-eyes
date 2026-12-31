
extends SceneTree


const HOME_PATH: String = \
	"res://scenes/menus/home_screen.tscn"

const GAME_PATH: String = \
	"res://scenes/game/game_screen.tscn"

const EXPECTED_ASSERTIONS: int = 48


var navigation
var level_manager
var home

var passed: int = 0
var failed: int = 0


func _initialize() -> void:

	_run.call_deferred()


func _run() -> void:

	await process_frame

	navigation = root.get_node_or_null(
		"NavigationManager"
	)

	level_manager = root.get_node_or_null(
		"LevelManager"
	)

	if navigation == null or level_manager == null:

		push_error("Required Autoloads not found")
		quit(1)
		return

	# This suite covers the normal Play route; onboarding has its own suite.
	root.get_node("SettingsManager").tutorial_seen_revision = 1000
	var result := change_scene_to_file(HOME_PATH)

	if result != OK:

		push_error("Unable to load Home Screen")
		quit(1)
		return

	await _settle()

	home = current_scene

	if home == null or not home.has_method(
		"_on_play_pressed"
	):

		push_error("Invalid Home Screen")
		quit(1)
		return

	_test_initialization()
	_test_button_configuration()
	_test_visual_styling()

	await _test_play_navigation()
	await _test_navigation_failure()
	await _test_level_availability()
	await _test_repeated_navigation()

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


func _return_home() -> void:

	if not navigation.navigate_to_root("home"):

		push_error("Unable to return Home")
		quit(1)
		return

	await _settle()

	home = current_scene


func _test_initialization() -> void:

	_section("Home Screen initialization")

	_check(
		home.scene_file_path == HOME_PATH,
		"Correct Home Screen scene loaded"
	)

	_check(
		navigation.get_current_screen_id() == "home",
		"NavigationManager detects Home"
	)

	_check(
		navigation.is_screen_registered("home"),
		"Home Screen is registered"
	)

	_check(
		navigation.get_screen_path("home") == HOME_PATH,
		"Home Screen path is correct"
	)

	_check(
		home.game_title.text == "Curious Eyes",
		"Game title is correct"
	)

	_check(
		home.tagline.text ==
			"Look closer. Discover more.",
		"Tagline is correct"
	)

	_check(
		not home.status_label.visible,
		"Status label initially hidden"
	)

	_check(
		navigation.get_history_depth() == 0,
		"Initial navigation history is empty"
	)


func _test_button_configuration() -> void:

	_section("Button configuration")

	_check(
		home.play_button.text == "Play",
		"Play button text is correct"
	)

	_check(
		not home.play_button.disabled,
		"Play button enabled"
	)

	_check(
		not home.explore_button.disabled,
		"Explore Worlds initially disabled"
	)

	_check(
		not home.settings_button.disabled,
		"Settings initially enabled"
	)

	_check(
		home.play_button.pressed.is_connected(
			home._on_play_pressed
		),
		"Play signal connected"
	)

	_check(
		home.version_label.visible ==
			OS.is_debug_build(),
		"Development footer visibility correct"
	)


func _test_visual_styling() -> void:

	_section("Visual styling")

	var normal_style: StyleBoxFlat = \
		home.play_button.get_theme_stylebox(
			"normal"
		) as StyleBoxFlat

	var hover_style: StyleBoxFlat = \
		home.play_button.get_theme_stylebox(
			"hover"
		) as StyleBoxFlat

	var pressed_style: StyleBoxFlat = \
		home.play_button.get_theme_stylebox(
			"pressed"
		) as StyleBoxFlat

	var disabled_style: StyleBoxFlat = \
		home.explore_button.get_theme_stylebox(
			"disabled"
		) as StyleBoxFlat

	_check(
		normal_style != null and
			normal_style.bg_color.is_equal_approx(
				Color("#72965D")
			),
		"Play button uses primary green"
	)

	_check(
		hover_style != null and
			hover_style.bg_color.is_equal_approx(
				Color("#80A66B")
			),
		"Play hover colour correct"
	)

	_check(
		pressed_style != null and
			pressed_style.bg_color.is_equal_approx(
				Color("#587849")
			),
		"Play pressed colour correct"
	)

	_check(
		disabled_style != null and
			disabled_style.bg_color.is_equal_approx(
				Color("#E5E0D5")
			),
		"Disabled button colour correct"
	)

	_check(
		normal_style != null and
			normal_style.corner_radius_top_left == 28,
		"Rounded button corners configured"
	)

	_check(
		home.background.color.is_equal_approx(
			Color("#F5F1E8")
		),
		"Home background colour correct"
	)


func _test_play_navigation() -> void:

	_section("Play navigation")

	var old_home = home

	home.play_button.pressed.emit()

	_check(
		navigation.is_navigating(),
		"Play initiates navigation"
	)

	_check(
		old_home.play_button.disabled,
		"Play disabled during transition"
	)

	await _settle()

	var game = current_scene

	_check(
		navigation.get_current_screen_id() == "game",
		"Game Screen becomes active"
	)

	_check(
		game.scene_file_path == GAME_PATH,
		"Correct Game Screen loaded"
	)

	_check(
		level_manager.get_current_level_id() ==
			"level_001",
		"First available level selected"
	)

	_check(
		game.total_targets == 4 and
			game.found_objects.is_empty(),
		"Garden starts with fresh gameplay state"
	)

	_check(
		navigation.get_history() == ["home"],
		"Home recorded in navigation history"
	)

	_check(
		not is_instance_valid(old_home),
		"Previous Home Screen freed"
	)

	await _return_home()


func _test_navigation_failure() -> void:

	_section("Navigation failure and recovery")

	var original_path: String = \
		navigation.get_screen_path("game")

	var original_home = home

	navigation._screen_paths["game"] = \
		"res://scenes/game/nonexistent.tscn"

	home.play_button.pressed.emit()

	_check(
		current_scene == original_home,
		"Home preserved after navigation failure"
	)

	_check(
		home.status_label.visible,
		"Friendly error displayed"
	)

	_check(
		not home.status_label.text.is_empty(),
		"Error message is not empty"
	)

	_check(
		not home.play_button.disabled,
		"Play re-enabled after failure"
	)

	_check(
		home.play_button.text == "Play",
		"Play button text restored"
	)

	_check(
		not navigation.is_navigating(),
		"Navigation lock released"
	)

	navigation._screen_paths["game"] = original_path

	home.play_button.pressed.emit()

	await _settle()

	_check(
		navigation.get_current_screen_id() == "game",
		"Play succeeds after scene path restored"
	)

	_check(
		not navigation.has_navigation_error(),
		"Successful retry clears navigation error"
	)

	await _return_home()


func _test_level_availability() -> void:

	_section("Level availability failure")

	var original_registry: Array[Dictionary] = []

	original_registry.assign(
		level_manager._categories.duplicate(true)
	)

	# Disable all categories in memory.
	for category in level_manager._categories:

		category["enabled"] = false

	var original_home = home

	home.play_button.pressed.emit()

	_check(
		current_scene == original_home,
		"Home preserved when no levels available"
	)

	_check(
		home.status_label.visible,
		"Level availability error displayed"
	)

	_check(
		not home.play_button.disabled,
		"Play remains available for retry"
	)

	_check(
		not navigation.is_navigating(),
		"No navigation started without a level"
	)

	# Restore original registry.
	level_manager._categories.assign(
		original_registry.duplicate(true)
	)

	home.play_button.pressed.emit()

	await _settle()

	_check(
		navigation.get_current_screen_id() == "game",
		"Play recovers after registry restoration"
	)

	_check(
		level_manager.get_current_level_id() ==
			"level_001",
		"Correct level selected after recovery"
	)

	await _return_home()


func _test_repeated_navigation() -> void:

	_section("Repeated navigation and lifecycle")

	var successful_cycles: int = 0
	var freed_home_count: int = 0
	var freed_game_count: int = 0

	var history_valid: bool = true

	for i in range(10):

		var old_home = home

		home.play_button.pressed.emit()

		await _settle()

		if not is_instance_valid(old_home):

			freed_home_count += 1

		if navigation.get_current_screen_id() != "game":

			break

		if navigation.get_history() != ["home"]:

			history_valid = false

		var old_game = current_scene

		await _return_home()

		if not is_instance_valid(old_game):

			freed_game_count += 1

		if navigation.get_history_depth() != 0:

			history_valid = false

		if navigation.get_current_screen_id() == "home":

			successful_cycles += 1

	_check(
		successful_cycles == 10,
		"Ten Home and Game navigation cycles completed"
	)

	_check(
		freed_home_count == 10,
		"All previous Home Screens freed"
	)

	_check(
		freed_game_count == 10,
		"All previous Game Screens freed"
	)

	_check(
		history_valid,
		"Navigation history remains consistent"
	)

	_check(
		not home.play_button.disabled and
			home.play_button.text == "Play",
		"Final Home Screen ready for interaction"
	)

	_check(
		not home.status_label.visible and
			not navigation.is_navigating(),
		"No stale status or navigation lock"
	)


func _print_summary() -> void:

	print("\n================================")
	print("Home Screen Test Summary")
	print("================================")

	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED_ASSERTIONS)

	var success: bool = \
		failed == 0 and \
		passed == EXPECTED_ASSERTIONS

	if success:

		print("ALL HOME SCREEN TESTS PASSED")
		quit(0)

	else:

		print("HOME SCREEN TESTS FAILED")
		quit(1)
