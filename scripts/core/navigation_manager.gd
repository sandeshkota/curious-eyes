
extends Node
const METRICS = preload("res://scripts/core/performance_metrics.gd")

enum NavigationMode {
	FORWARD,
	BACK,
	ROOT,
	REPLACE
}
enum NavigationError {
	NONE,
	NAVIGATION_BUSY,
	SCREEN_NOT_REGISTERED,
	SCENE_NOT_FOUND,
	SCENE_LOAD_FAILED,
	TRANSITION_FAILED,
	UNEXPECTED_DESTINATION,
	NO_HISTORY
}

signal screen_changed(
	previous_screen: String,
	current_screen: String
)

signal navigation_failed(
	screen_id: String,
	reason: String
)

signal history_changed

const SCREEN_HOME: String = "home"
const SCREEN_CATEGORIES: String = "categories"
const SCREEN_DISCOVER: String = "discover"
const SCREEN_LEVELS: String = "levels"
const SCREEN_GAME: String = "game"
const SCREEN_SETTINGS: String = "settings"
const SCREEN_REWARDS: String = "rewards"
const SCREEN_TUTORIAL: String = "tutorial"
const SCREEN_ABOUT: String = "about"
const SCREEN_BACKUP: String = "backup"
const SCREEN_STATISTICS: String = "statistics"
const SCREEN_DAILY: String = "daily"
var _daily_request: Dictionary = {}


const GAME_SCREEN_PATH: String = "res://scenes/game/game_screen.tscn"
const HOME_SCREEN_PATH: String = "res://scenes/menus/home_screen.tscn"
const CATEGORY_SCREEN_PATH: String = "res://scenes/menus/category_selection_screen.tscn"
const LEVEL_SCREEN_PATH: String = "res://scenes/menus/level_selection_screen.tscn"

var _last_error: NavigationError = NavigationError.NONE
var _last_error_message: String = ""
var _last_failed_screen_id: String = ""

var _screen_paths: Dictionary = {
	SCREEN_HOME: HOME_SCREEN_PATH,
	SCREEN_CATEGORIES: CATEGORY_SCREEN_PATH,
	SCREEN_DISCOVER: "res://scenes/menus/world_discovery_screen.tscn",
	SCREEN_LEVELS: LEVEL_SCREEN_PATH,
	SCREEN_GAME: GAME_SCREEN_PATH,
	SCREEN_SETTINGS: "res://scenes/menus/settings_screen.tscn",
	SCREEN_REWARDS: "res://scenes/menus/rewards_screen.tscn",
	SCREEN_TUTORIAL: "res://scenes/game/tutorial_screen.tscn",
	SCREEN_ABOUT: "res://scenes/menus/about_screen.tscn",
	SCREEN_DAILY: "res://scenes/menus/daily_challenge_screen.tscn",
	SCREEN_STATISTICS: "res://scenes/menus/statistics_screen.tscn",
	SCREEN_BACKUP: "res://scenes/menus/backup_screen.tscn"
}

var _current_screen_id: String = ""
# Browsing context is separate from LevelManager gameplay selection.
var _level_category_id: String = ""
var _tutorial_continue_to_game: bool = false
var _is_navigating: bool = false

var _history: Array[String] = []
var _pending_screen_id: String = ""
var _navigation_started: int = -1
var _pending_mode: NavigationMode = NavigationMode.FORWARD

const LIFECYCLE = preload("res://scripts/core/app_lifecycle.gd")
var lifecycle: Node

func _ready() -> void:
	lifecycle = LIFECYCLE.new()
	lifecycle.name = "AppLifecycle"
	add_child(lifecycle)
	# Android system Back must never bypass our gameplay/exit confirmation.
	get_tree().quit_on_go_back = false

	get_tree().scene_changed.connect(
		_on_scene_changed
	)

	_sync_current_screen.call_deferred()


func get_current_screen_id() -> String:

	return _current_screen_id


func is_navigating() -> bool:

	return _is_navigating


func is_screen_registered(
	screen_id: String
) -> bool:

	return _screen_paths.has(screen_id)


func get_screen_path(
	screen_id: String
) -> String:

	return str(
		_screen_paths.get(screen_id, "")
	)


func navigate_to(screen_id: String) -> bool:

	return _request_navigation(
		screen_id,
		NavigationMode.FORWARD
	)



# Enter practice with explicit context, independent of the gameplay level.
func navigate_to_tutorial(continue_to_game: bool = false) -> bool:
	if _is_navigating or _current_screen_id == SCREEN_TUTORIAL:
		return false
	var previous := _tutorial_continue_to_game
	_tutorial_continue_to_game = continue_to_game
	if not navigate_to(SCREEN_TUTORIAL):
		_tutorial_continue_to_game = previous
		return false
	return true


func tutorial_continues_to_game() -> bool:
	return _tutorial_continue_to_game if _current_screen_id == SCREEN_TUTORIAL or _pending_screen_id == SCREEN_TUTORIAL else false


# Tutorial completion replaces practice in the history so game Back returns Home.
func replace_current(screen_id: String) -> bool:
	return _request_navigation(screen_id, NavigationMode.REPLACE)


func get_level_category_id() -> String:
	return _level_category_id


func navigate_to_levels(category_id: String) -> bool:
	if _is_navigating or category_id.strip_edges().is_empty() or not LevelManager.is_category_available(LevelManager.get_category(category_id)):
		return false

	# Do not silently replace context if the same screen is already open.
	if _current_screen_id == SCREEN_LEVELS:
		return _level_category_id == category_id

	var previous_category_id: String = _level_category_id
	_level_category_id = category_id
	if not navigate_to(SCREEN_LEVELS):
		_level_category_id = previous_category_id
		return false

	return true


# One-shot launch context. It is consumed by GameScreen, not LevelManager.
func navigate_to_daily_game(context: Dictionary) -> bool:
	if _is_navigating or _current_screen_id != SCREEN_DAILY or context.is_empty():
		return false
	_daily_request = context.duplicate(true)
	if not navigate_to(SCREEN_GAME):
		_daily_request.clear()
		return false
	return true


func take_daily_context() -> Dictionary:
	var result := _daily_request
	_daily_request = {}
	return result


func _request_navigation(
	screen_id: String,
	mode: NavigationMode
) -> bool:

	if _is_navigating:
		return false

	_clear_navigation_error()

	if not is_screen_registered(screen_id):

		return _fail_navigation(
			screen_id,
			"Screen is not registered",
			NavigationError.SCREEN_NOT_REGISTERED
		)

	if screen_id == _current_screen_id:

		if mode == NavigationMode.ROOT:
			clear_history()

		return true

	var scene_path: String = \
		get_screen_path(screen_id)

	if not ResourceLoader.exists(
		scene_path,
		"PackedScene"
	):

		return _fail_navigation(
			screen_id,
			"Screen scene does not exist",
			NavigationError.SCENE_NOT_FOUND
		)

	_navigation_started = METRICS.begin()
	var packed_scene := ResourceLoader.load(
		scene_path
	) as PackedScene

	if packed_scene == null:

		return _fail_navigation(
			screen_id,
			"Unable to load screen scene",
			NavigationError.SCENE_LOAD_FAILED
		)

	_pending_screen_id = screen_id

	_pending_mode = mode

	_is_navigating = true

	var result: Error = \
		get_tree().change_scene_to_packed(
			packed_scene
		)

	if result != OK:

		_reset_pending_navigation()

		return _fail_navigation(
			screen_id,
			"Scene transition failed: "
				+ str(result),
			NavigationError.TRANSITION_FAILED
		)

	return true


func _reset_pending_navigation() -> void:
	_navigation_started = -1

	_pending_screen_id = ""

	_pending_mode = NavigationMode.FORWARD

	_is_navigating = false

func _on_scene_changed() -> void:

	_sync_current_screen()




func _sync_current_screen() -> void:

	var current_scene := get_tree().current_scene

	if current_scene == null:
		return

	var previous_screen: String = \
		_current_screen_id

	var detected_screen: String = ""

	var scene_path: String = \
		current_scene.scene_file_path

	for screen_id in _screen_paths:

		if _screen_paths[screen_id] == scene_path:

			detected_screen = str(screen_id)
			break

	var previous_history: Array[String] = \
		_history.duplicate()

	var unexpected_destination: bool = false

	var requested_screen: String = \
		_pending_screen_id

	if _is_navigating:

		if detected_screen == _pending_screen_id:
			if _navigation_started >= 0:
				METRICS.record("navigation", _navigation_started)

			_commit_navigation_history(
				previous_screen
			)

			_clear_navigation_error()

		else:

			unexpected_destination = true

			_history.clear()

	elif previous_screen != detected_screen:

		_history.clear()

	_current_screen_id = detected_screen
	if detected_screen != SCREEN_GAME:
		_daily_request.clear()
	if detected_screen != SCREEN_TUTORIAL:
		_tutorial_continue_to_game = false

	_reset_pending_navigation()

	if unexpected_destination:

		_fail_navigation(
			requested_screen,
			"Unexpected destination: "
				+ detected_screen,
			NavigationError.UNEXPECTED_DESTINATION
		)

	if previous_history != _history:

		history_changed.emit()

	if previous_screen != detected_screen:

		print(
			"Screen changed: ",
			previous_screen,
			" -> ",
			detected_screen
		)

		screen_changed.emit(
			previous_screen,
			detected_screen
		)


func _fail_navigation(
	screen_id: String,
	reason: String,
	error_code: NavigationError
) -> bool:

	_last_error = error_code

	_last_error_message = reason

	_last_failed_screen_id = screen_id

	push_warning(
		"Navigation failed: "
		+ screen_id
		+ " / "
		+ reason
	)

	navigation_failed.emit(
		screen_id,
		reason
	)

	return false


func register_screen(
	screen_id: String,
	scene_path: String
) -> bool:

	if _is_navigating:
		return false

	if screen_id.strip_edges().is_empty():
		push_warning("Screen ID cannot be empty")
		return false

	if not scene_path.begins_with("res://"):
		push_warning("Invalid screen resource path")
		return false

	if not scene_path.ends_with(".tscn"):
		push_warning("Screen must be a scene file")
		return false

	if not ResourceLoader.exists(
		scene_path,
		"PackedScene"
	):
		push_warning(
			"Screen scene not found: " + scene_path
		)
		return false

	if _screen_paths.has(screen_id):

		if _screen_paths[screen_id] == scene_path:
			return true

		push_warning(
			"Screen ID already registered: "
			+ screen_id
		)

		return false

	for registered_path in _screen_paths.values():

		if registered_path == scene_path:

			push_warning(
				"Scene path already registered: "
				+ scene_path
			)

			return false

	_screen_paths[screen_id] = scene_path

	print(
		"Screen registered: ",
		screen_id,
		" / ",
		scene_path
	)

	return true


func get_registered_screens() -> Dictionary:

	return _screen_paths.duplicate(true)


func _commit_navigation_history(
	previous_screen: String
) -> void:

	match _pending_mode:

		NavigationMode.FORWARD:

			if not previous_screen.is_empty():

				_history.append(
					previous_screen
				)

		NavigationMode.BACK:

			if not _history.is_empty():

				_history.pop_back()

		NavigationMode.ROOT:

			_history.clear()

		NavigationMode.REPLACE:
			pass


func get_history() -> Array[String]:

	return _history.duplicate()


func get_history_depth() -> int:

	return _history.size()


func can_go_back() -> bool:

	return not _history.is_empty() \
		and not _is_navigating


func clear_history() -> void:

	if _is_navigating:
		return

	if _history.is_empty():
		return

	_history.clear()

	history_changed.emit()



func go_back() -> bool:

	if _is_navigating:
		return false

	if _history.is_empty():

		return _fail_navigation(
			_current_screen_id,
			"No previous screen available",
			NavigationError.NO_HISTORY
		)

	var previous_screen: String = \
		_history.back()

	return _request_navigation(
		previous_screen,
		NavigationMode.BACK
	)


func navigate_to_root(
	screen_id: String
) -> bool:

	return _request_navigation(
		screen_id,
		NavigationMode.ROOT
	)


func get_last_error() -> NavigationError:

	return _last_error


func get_last_error_message() -> String:

	return _last_error_message


func get_last_failed_screen_id() -> String:

	return _last_failed_screen_id


func has_navigation_error() -> bool:

	return _last_error != NavigationError.NONE


func _clear_navigation_error() -> void:

	_last_error = NavigationError.NONE

	_last_error_message = ""

	_last_failed_screen_id = ""

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree():
		handle_back_request()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		if handle_back_request():
			get_viewport().set_input_as_handled()

func handle_back_request() -> bool:
	if (is_instance_valid(lifecycle) and not lifecycle.is_active()) or _is_navigating:
		return true
	var screen := get_tree().current_scene
	if screen == null:
		return true
	if _dismiss_open_dropdown(screen):
		return true
	# Each modal-aware screen owns its own Back behaviour.
	if screen.has_method("handle_system_back"):
		screen.call("handle_system_back")
		return true
	match _current_screen_id:
		SCREEN_CATEGORIES, SCREEN_LEVELS, SCREEN_REWARDS:
			screen.call("_on_back_pressed")
			return true
		SCREEN_ABOUT:
			screen.call("_go_back")
			return true
	return false

func _dismiss_open_dropdown(node: Node) -> bool:
	if node is OptionButton and node.get_popup().visible:
		node.get_popup().hide()
		return true
	for child in node.get_children():
		if _dismiss_open_dropdown(child):
			return true
	return false
