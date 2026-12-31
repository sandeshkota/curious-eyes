
extends Control

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")

@onready var play_button: Button = \
	$CenterContainer/MainContent/ButtonContainer/PlayButton

@onready var explore_button: Button = \
	$CenterContainer/MainContent/ButtonContainer/ExploreButton

@onready var settings_button: Button = \
	$CenterContainer/MainContent/ButtonContainer/SettingsButton

@onready var rewards_button: Button = $CenterContainer/MainContent/ButtonContainer/RewardsButton

@onready var status_label: Label = \
	$CenterContainer/MainContent/StatusLabel

@onready var version_label: Label = \
	$Footer/VersionLabel

@onready var background: ColorRect = \
	$Background

@onready var game_title: Label = \
	$CenterContainer/MainContent/TitleContainer/GameTitle

@onready var tagline: Label = \
	$CenterContainer/MainContent/TitleContainer/Tagline

var _is_starting_game: bool = false



func _ready() -> void:

	_configure_buttons()

	_configure_footer()

	_clear_status()

	_apply_visual_style()

	play_button.pressed.connect(
		_on_play_pressed
	)
	explore_button.pressed.connect(_on_explore_pressed)
	settings_button.pressed.connect(_on_settings_pressed)
	rewards_button.pressed.connect(_on_rewards_pressed)

	print("Home Screen initialized")


func _configure_buttons() -> void:

	play_button.text = "Continue Playing" if not ProgressManager.completed.is_empty() and not ProgressManager.next_adventure().is_empty() else "Play"

	play_button.disabled = false

	explore_button.disabled = false

	settings_button.disabled = false
	rewards_button.visible = REWARD_CATALOG.enabled()
	rewards_button.disabled = not rewards_button.visible


func _configure_footer() -> void:

	version_label.visible = OS.is_debug_build()


func _on_play_pressed() -> void:

	if _is_starting_game:
		return

	if NavigationManager.is_navigating():
		return

	_is_starting_game = true

	play_button.disabled = true

	play_button.text = "Starting..."

	_clear_status()

	if not _prepare_gameplay():

		_show_start_error(
			"We couldn't open an adventure. Try again!"
		)

		return

	print("Play requested")

	if not NavigationManager.navigate_to(
		NavigationManager.SCREEN_GAME
	):

		_show_start_error(
			"We couldn't start the game. Try again!"
		)

		return


func _prepare_gameplay() -> bool:

	if not LevelManager.is_registry_loaded():

		if not LevelManager.load_registry():

			push_warning(
				"Unable to load level registry"
			)

			return false

	if not ProgressManager.select_continue():

		push_warning(
			"No available levels"
		)

		return false

	return true


func _show_start_error(message: String) -> void:

	_is_starting_game = false

	play_button.disabled = false

	play_button.text = "Continue Playing" if not ProgressManager.completed.is_empty() and not ProgressManager.next_adventure().is_empty() else "Play"

	status_label.text = message

	status_label.show()


func _clear_status() -> void:

	status_label.text = ""

	status_label.hide()


func _apply_visual_style() -> void:

	background.color = UI_STYLE.BACKGROUND

	game_title.add_theme_color_override(
		"font_color",
		UI_STYLE.TEXT_PRIMARY
	)

	tagline.add_theme_color_override(
		"font_color",
		UI_STYLE.TEXT_SECONDARY
	)

	version_label.add_theme_color_override(
		"font_color",
		UI_STYLE.TEXT_SECONDARY
	)

	status_label.add_theme_color_override(
		"font_color",
		UI_STYLE.ERROR_TEXT
	)

	UI_STYLE.apply_primary_button(
		play_button
	)

	UI_STYLE.apply_secondary_button(
		explore_button
	)

	UI_STYLE.apply_secondary_button(
		settings_button
	)
	UI_STYLE.apply_secondary_button(rewards_button)


func _on_explore_pressed() -> void:

	if _is_starting_game:
		return

	if NavigationManager.is_navigating():
		return

	_is_starting_game = true

	play_button.disabled = true
	explore_button.disabled = true
	explore_button.text = "Opening..."

	_clear_status()

	var accepted: bool = NavigationManager.navigate_to(
		NavigationManager.SCREEN_CATEGORIES
	)

	if not accepted:

		_is_starting_game = false

		play_button.disabled = false
		explore_button.disabled = false
		explore_button.text = "Explore Worlds"

		status_label.text = \
			"We couldn't open the worlds. Try again!"

		status_label.show()

func _on_settings_pressed() -> void:
	if _is_starting_game or NavigationManager.is_navigating():
		return
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_SETTINGS):
		status_label.text = "Couldn't open settings. Try again!"
		status_label.show()


func _on_rewards_pressed() -> void:
	if _is_starting_game or NavigationManager.is_navigating() or not REWARD_CATALOG.enabled():
		return
	_clear_status()
	rewards_button.disabled = true
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_REWARDS):
		rewards_button.disabled = false
		status_label.text = "Couldn't open your rewards. Try again!"
		status_label.show()
