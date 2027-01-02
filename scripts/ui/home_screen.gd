
extends Control
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const METRICS = preload("res://scripts/core/performance_metrics.gd")
const PERFORMANCE_CONFIG = preload("res://resources/performance_config.tres")

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
var home_art: TextureRect
const DAILY = preload("res://scripts/core/daily_challenge.gd")
var daily_button: Button
var statistics_button: Button
const STATS = preload("res://scripts/core/player_statistics.gd")
var _daily_label_day: String = ""
var _daily_clock_age := 0.0
var close_app_button: Button
var close_popup: Control
const MODAL_CARD = preload("res://scripts/ui/modal_card.gd")
@export_file("*.png", "*.webp", "*.jpg", "*.jpeg") var home_background_path: String = "res://assets/backgrounds/garden_001.png"
const LEVEL_PREVIEW = preload("res://scripts/ui/level_preview.gd")
const CONFIG = preload("res://resources/game_config.tres")
const RELEASE = preload("res://scripts/core/release_info.gd")
const UPDATE = preload("res://scripts/core/release_update.gd")
var release_popup: Control
var update_button: Button
const APP_INFO = preload("res://scripts/core/app_info.gd")
const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")

@onready var play_button: Button = \
	$CenterContainer/MainContent/ButtonContainer/PlayButton

@onready var explore_button: Button = \
	$CenterContainer/MainContent/ButtonContainer/ExploreButton

@onready var settings_button: Button = \
	$CenterContainer/MainContent/ButtonContainer/SettingsButton

@onready var rewards_button: Button = $CenterContainer/MainContent/ButtonContainer/RewardsButton

@onready var tutorial_button: Button = $CenterContainer/MainContent/ButtonContainer/HelpLinks/TutorialButton
@onready var about_button: Button = $CenterContainer/MainContent/ButtonContainer/HelpLinks/AboutButton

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

const MODE_SELECTOR = preload("res://scripts/ui/mode_selector.gd")
var mode_selector: VBoxContainer
var _is_starting_game: bool = false



func _ready() -> void:
	METRICS.home_ready.call_deferred()

	_configure_buttons()
	mode_selector = MODE_SELECTOR.new()
	play_button.get_parent().add_child(mode_selector)
	play_button.get_parent().move_child(mode_selector, 0)
	mode_selector.mode_changed.connect(func(): play_button.text = _play_label())

	_build_daily_option()
	_build_statistics_option()
	_build_exit_option()
	_configure_footer()

	_clear_status()

	_apply_visual_style()
	_build_home_art()
	_fit_home()
	resized.connect(_fit_home)
	UI_STYLE.apply_theme(self)

	play_button.pressed.connect(
		_on_play_pressed
	)
	explore_button.pressed.connect(_on_explore_pressed)
	settings_button.pressed.connect(_on_settings_pressed)
	rewards_button.pressed.connect(_on_rewards_pressed)
	tutorial_button.pressed.connect(_on_tutorial_pressed)
	about_button.pressed.connect(_on_about_pressed)

	_release_ready.call_deferred()
	print("Home Screen initialized")


func _configure_buttons() -> void:

	play_button.text = _play_label()

	play_button.disabled = false

	explore_button.disabled = false

	settings_button.disabled = false
	rewards_button.visible = REWARD_CATALOG.enabled()
	rewards_button.disabled = not rewards_button.visible
	tutorial_button.visible = bool(CONFIG.get("tutorial_enabled"))
	tutorial_button.disabled = not tutorial_button.visible
	about_button.disabled = false


func _configure_footer() -> void:

	version_label.visible = OS.is_debug_build() or RELEASE.is_production()
	version_label.text = APP_INFO.version_text()


func _on_play_pressed() -> void:

	if _is_starting_game or close_popup.visible or _release_notice_open():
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

	var needs_tutorial: bool = bool(CONFIG.get("tutorial_enabled")) and ProgressManager.latest_unfinished().is_empty() and ProgressManager.completed.is_empty() and not SettingsManager.has_seen_tutorial(clampi(int(CONFIG.get("tutorial_revision")), 1, 1000))
	var accepted: bool
	if needs_tutorial:
		accepted = NavigationManager.navigate_to_tutorial(true)
	else:
		accepted = NavigationManager.navigate_to(NavigationManager.SCREEN_GAME)
	if not accepted:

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

	play_button.text = _play_label()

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
	UI_STYLE.apply_secondary_button(tutorial_button)
	UI_STYLE.apply_secondary_button(about_button)


func _on_explore_pressed() -> void:

	if _is_starting_game or close_popup.visible or _release_notice_open():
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
	if _release_notice_open() or close_popup.visible or _is_starting_game or NavigationManager.is_navigating():
		return
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_SETTINGS):
		status_label.text = "Couldn't open settings. Try again!"
		status_label.show()


func _on_rewards_pressed() -> void:
	if _release_notice_open() or close_popup.visible or _is_starting_game or NavigationManager.is_navigating() or not REWARD_CATALOG.enabled():
		return
	_clear_status()
	rewards_button.disabled = true
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_REWARDS):
		rewards_button.disabled = false
		status_label.text = "Couldn't open your rewards. Try again!"
		status_label.show()


func _on_tutorial_pressed() -> void:
	if _release_notice_open() or close_popup.visible or _is_starting_game or NavigationManager.is_navigating() or not bool(CONFIG.get("tutorial_enabled")):
		return
	_clear_status()
	if not NavigationManager.navigate_to_tutorial(false):
		status_label.text = "Couldn't open practice. Try again!"
		status_label.show()


func _on_about_pressed() -> void:
	if _release_notice_open() or close_popup.visible or _is_starting_game or NavigationManager.is_navigating():
		return
	_clear_status()
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_ABOUT):
		status_label.text = "Couldn't open About. Try again!"
		status_label.show()


func _play_label() -> String:
	if not ProgressManager.latest_unfinished().is_empty():
		return "Continue Game"
	return "Continue Playing" if not ProgressManager.completed.is_empty() and not ProgressManager.next_adventure().is_empty() else "Play"


func _build_home_art() -> void:
	# Reuse existing original storybook artwork; optional if the art was moved.
	var path := home_background_path
	if path.is_empty() or not ResourceLoader.exists(path, "Texture2D"):
		path = _fallback_home_art()
	if path.is_empty():
		return
	home_art = TextureRect.new()
	home_art.name = "HomeArtwork"
	home_art.texture = TEXTURES.preview(path, int(PERFORMANCE_CONFIG.home_preview_edge))
	home_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	home_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	home_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(home_art)
	move_child(home_art, background.get_index() + 1)
	home_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	home_art.self_modulate.a = 0.12 if UI_STYLE.is_dark() else 0.19


func _fit_home() -> void:
	SAFE_LAYOUT.apply(self, $CenterContainer, Vector4(40, 40, 40, 56))
	var p := SAFE_LAYOUT.insets(self, Vector4(40, 40, 40, 32))
	var footer: MarginContainer = $Footer
	footer.offset_bottom = -p.w
	footer.offset_top = -p.w - 34
	footer.offset_left = p.x
	footer.offset_right = -p.z


func _fallback_home_art() -> String:
	if not LevelManager.is_registry_loaded():
		LevelManager.load_registry()
	for category in LevelManager.get_categories(true):
		for entry in LevelManager.get_levels(str(category.get("id", "")), true):
			var metadata := LEVEL_PREVIEW.read(str(entry.get("path", "")), str(entry.get("id", "")))
			var path := str(metadata.get("background", ""))
			if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
				return path
	return ""

func _build_exit_option() -> void:
	close_app_button = Button.new()
	close_app_button.name = "CloseAppButton"
	close_app_button.text = "Close App"
	close_app_button.custom_minimum_size.y = 88
	close_app_button.add_theme_font_size_override("font_size", 30)
	UI_STYLE.apply_secondary_button(close_app_button)
	play_button.get_parent().add_child(close_app_button)
	close_app_button.pressed.connect(_request_close)
	close_popup = MODAL_CARD.new()
	add_child(close_popup)
	close_popup.title_label.text = "Close Curious Eyes?"
	close_popup.action_button.text = "Close App"
	var message := Label.new()
	message.text = "Are you sure you want to exit?"
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_font_size_override("font_size", 30)
	message.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	close_popup.add_content(message)
	close_popup.action_button.pressed.connect(_confirm_close)
	close_popup.dismissed.connect(func(): close_app_button.grab_focus())

func _request_close() -> void:
	if _release_notice_open() or NavigationManager.is_navigating() or _is_starting_game:
		return
	if OS.has_feature("web"):
		# A browser cannot reliably close a tab it did not create.
		close_popup.action_button.text = "OK"
		close_popup.title_label.text = "Close the browser tab to exit"
	close_popup.show_card()

func _confirm_close() -> void:
	if not close_popup.visible:
		return
	if OS.has_feature("web"):
		close_popup.dismiss()
		return
	if is_instance_valid(NavigationManager.lifecycle) and not NavigationManager.lifecycle.save_before_exit():
		close_popup.title_label.text = "Couldn't save. Please try again."
		return
	get_tree().quit()

func handle_system_back() -> void:
	if is_instance_valid(release_popup) and release_popup.visible:
		release_popup.dismiss()
		return
	if close_popup.visible:
		close_popup.dismiss()
	else:
		_request_close()

func _build_daily_option() -> void:
	daily_button = Button.new()
	daily_button.name = "DailyChallengeButton"
	daily_button.custom_minimum_size.y = 100
	daily_button.add_theme_font_size_override("font_size", 34)
	UI_STYLE.apply_secondary_button(daily_button)
	play_button.get_parent().add_child(daily_button)
	play_button.get_parent().move_child(daily_button, play_button.get_index() + 1)
	daily_button.visible = DAILY.CONFIG.enabled
	_refresh_daily_button()
	daily_button.pressed.connect(_on_daily_pressed)


func _refresh_daily_button() -> void:
	_daily_label_day = DAILY.today()
	var completed: bool = ProgressManager.daily_data["history"].has(_daily_label_day)
	daily_button.text = "Daily Challenge · Done" if completed else "Daily Challenge"
	daily_button.accessibility_name = daily_button.text


func _on_daily_pressed() -> void:
	if _release_notice_open() or not DAILY.CONFIG.enabled or close_popup.visible or _is_starting_game or NavigationManager.is_navigating():
		return
	_clear_status()
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_DAILY):
		status_label.text = "Couldn't open Daily Challenge. Try again!"
		status_label.show()


func _process(delta: float) -> void:
	_daily_clock_age += delta
	if _daily_clock_age >= 2.0:
		_daily_clock_age = 0.0
		if is_instance_valid(daily_button) and _daily_label_day != DAILY.today():
			_refresh_daily_button()

func _build_statistics_option() -> void:
	statistics_button = Button.new()
	statistics_button.name = "StatisticsButton"
	statistics_button.text = "My Stats"
	statistics_button.accessibility_name = "My statistics and personal records"
	statistics_button.custom_minimum_size = Vector2(270, 96)
	statistics_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	statistics_button.add_theme_font_size_override("font_size", 30)
	UI_STYLE.apply_secondary_button(statistics_button)
	about_button.get_parent().add_child(statistics_button)
	about_button.get_parent().move_child(statistics_button, about_button.get_index())
	statistics_button.visible = STATS.CONFIG.get("enabled")
	statistics_button.pressed.connect(_on_statistics_pressed)


func _on_statistics_pressed() -> void:
	if _release_notice_open() or not STATS.CONFIG.get("enabled") or close_popup.visible or _is_starting_game or NavigationManager.is_navigating():
		return
	_clear_status()
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_STATISTICS):
		status_label.text = "Couldn't open My Stats. Try again!"
		status_label.show()

# Release metadata is independent of player progress and backup files.
func _release_ready() -> void:
	if not is_inside_tree():
		return
	var data := RELEASE.manifest()
	if RELEASE.is_production() and not RELEASE.notice_shown:
		var previous := RELEASE.load_seen()
		if RELEASE.should_show(data, previous):
			RELEASE.notice_shown = true
			release_popup = MODAL_CARD.new()
			add_child(release_popup)
			release_popup.title_label.text = "What's new · " + str(data["version"])
			var notes := Label.new()
			notes.text = RELEASE.notes_text(data)
			notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			notes.add_theme_font_size_override("font_size", 32)
			var scroll := ScrollContainer.new()
			scroll.custom_minimum_size.y = minf(420.0, maxf(180.0, get_viewport_rect().size.y * 0.30))
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			notes.custom_minimum_size.x = minf(680.0, maxf(300.0, get_viewport_rect().size.x - 200))
			notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			scroll.add_child(notes)
			release_popup.add_content(scroll)
			release_popup.cancel_button.hide()
			release_popup.action_button.text = "Got it"
			release_popup.action_button.pressed.connect(release_popup.dismiss)
			release_popup.dismissed.connect(func(): RELEASE.record_seen(data))
			release_popup.show_card()
			release_popup.action_button.grab_focus()
		elif previous.is_empty() or RELEASE.remote_is_newer(data, previous):
			RELEASE.record_seen(data)
	if not RELEASE.https_url(data.get("update_manifest_url", "")):
		return
	if UPDATE.latest_available:
		_show_update_notice(UPDATE.latest_message, true)
	if data.get("auto_check_updates", false) and not UPDATE.auto_attempted and RELEASE.is_production():
		UPDATE.auto_attempted = true
		var checker := UPDATE.new()
		add_child(checker)
		checker.completed.connect(_show_update_notice)
		checker.check()


func _show_update_notice(message: String, available: bool) -> void:
	if not available:
		return
	# A non-blocking link to the existing About page, never an auto-download.
	if not is_instance_valid(update_button):
		update_button = Button.new()
		update_button.flat = true
		update_button.add_theme_font_size_override("font_size", 24)
		update_button.pressed.connect(_on_about_pressed)
		version_label.get_parent().add_child(update_button)
	version_label.hide()
	update_button.text = message
	update_button.accessibility_name = message + " Open About"

func _release_notice_open() -> bool:
	return is_instance_valid(release_popup) and release_popup.visible
