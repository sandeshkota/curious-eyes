extends "res://scripts/game/game_screen.gd"
## Real gameplay controls in a separate, non-rewarding practice scene.

const CONFIG = preload("res://resources/game_config.tres")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const CONTENT_SCRIPT = preload("res://scripts/core/tutorial_content.gd")
const DEFAULT_CONTENT = preload("res://resources/tutorial_content.tres")
const PRACTICE_ID = "tutorial_practice"

@export var tutorial_content: CONTENT_SCRIPT = DEFAULT_CONTENT
var guide_panel: PanelContainer
var guide_label: Label
var guide_progress: Label
var skip_button: Button
var _continue_to_game: bool = false
var _leaving: bool = false
var _finished: bool = false
var _unavailable: bool = false
var _acknowledged: bool = false
var _save_warning: bool = false


func _ready() -> void:
	_continue_to_game = NavigationManager.tutorial_continues_to_game()
	super._ready()
	_build_guide()
	UI_STYLE.apply_theme(self)
	target_input_controller.tap_processed.connect(_on_practice_tap)
	hint_controller.state_changed.connect(_on_practice_hint_changed)


func _build_guide() -> void:
	guide_panel = PanelContainer.new()
	guide_panel.name = "TutorialGuide"
	var style := UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#DED7CA"), 20)
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	style.content_margin_left = 24.0
	style.content_margin_right = 24.0
	guide_panel.add_theme_stylebox_override("panel", style)
	var layout := $MainLayout
	layout.add_child(guide_panel)
	layout.move_child(guide_panel, play_area.get_index())

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	guide_panel.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 4)
	row.add_child(words)
	guide_progress = Label.new()
	guide_progress.text = "Practice"
	guide_progress.add_theme_font_size_override("font_size", 26)
	guide_progress.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	words.add_child(guide_progress)
	guide_label = Label.new()
	guide_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_label.add_theme_font_size_override("font_size", 32)
	guide_label.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	guide_label.text = "Get ready to explore."
	words.add_child(guide_label)
	skip_button = Button.new()
	skip_button.name = "SkipOrFinishButton"
	skip_button.text = "Skip"
	skip_button.custom_minimum_size = Vector2(176, 100)
	skip_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	skip_button.add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(skip_button)
	row.add_child(skip_button)
	skip_button.pressed.connect(_on_skip_or_finish)


# This scene never calls LevelManager.select_level or loads a normal level.
func _uses_player_difficulty() -> bool:
	return false

func _load_selected_level(_resume_saved: bool = true, _requested_mode: String = "") -> bool:
	_finished = false
	_unavailable = false
	_leaving = false
	_acknowledged = false
	_save_warning = false
	if not bool(CONFIG.get("tutorial_enabled")) or tutorial_content == null:
		return _show_practice_unavailable()
	var data: Dictionary = tutorial_content.practice_level.duplicate(true)
	var errors := VALIDATOR.validate_level(data, PRACTICE_ID)
	if not errors.is_empty():
		push_warning("Practice level is unavailable: " + str(errors))
		return _show_practice_unavailable()
	if not _apply_validated_level(data):
		return _show_practice_unavailable()
	error_overlay.reset_overlay()
	top_bar.level_number.text = "How to play"
	skip_button.text = "Skip"
	skip_button.disabled = false
	_refresh_guide()
	return true


func _show_practice_unavailable() -> bool:
	_unavailable = true
	target_input_controller.input_enabled = false
	_refresh_zoom_controls()
	_refresh_hint_button()
	guide_progress.text = "Practice"
	guide_label.text = "Practice couldn't open. You can still play the game."
	skip_button.text = "Continue" if _continue_to_game else "Done"
	skip_button.disabled = false
	return false


func _next_name() -> String:
	for target in current_level.get("targets", []):
		if not found_objects.has(target["id"]):
			return str(target["name"]).to_lower()
	return "object"


func _named_message(template: String) -> String:
	# Named substitution without format exceptions for customized copy.
	return template.replace("%s", _next_name())


func _refresh_guide() -> void:
	if not is_instance_valid(guide_label) or _unavailable or _finished or current_level.is_empty():
		return
	var count := found_objects.size()
	guide_progress.text = "Practice · %d/%d found" % [count, total_targets]
	var message: String
	if count == 0:
		message = _named_message(str(tutorial_content.welcome_message))
	else:
		message = _named_message(str(tutorial_content.search_message))
		if count == 1 and hint_controller.feature_enabled() and hint_controller.remaining_hints() > 0:
			message += " " + str(tutorial_content.hint_message)
		elif count >= 2 and scene_zoom.enabled():
			message += " " + str(tutorial_content.zoom_message)
	guide_label.text = message


func _on_object_found(object_id: String) -> void:
	if _leaving or _unavailable:
		return
	super._on_object_found(object_id)
	_refresh_guide()


func _on_practice_tap(_position: Vector2, selected_id: String) -> void:
	if selected_id.is_empty() and not _finished and not _leaving and not _unavailable:
		guide_label.text = _named_message(str(tutorial_content.miss_message))


func _on_practice_hint_changed() -> void:
	if not is_instance_valid(guide_label) or _finished or _unavailable or _leaving or current_level.is_empty():
		return
	if hint_controller.is_hint_active():
		guide_label.text = "Look for the gentle ring and tap the object inside it."
	else:
		_refresh_guide()


# Deliberately do not call the regular completion path or reward popup.
func _complete_level() -> void:
	if _finished or is_level_completed:
		return
	_finished = true
	SettingsManager.play_effect("complete")
	is_level_completed = true
	completion_state = CompletionState.LEVEL_COMPLETED
	target_input_controller.input_enabled = false
	hint_controller.clear_hint()
	_refresh_hint_button()
	_refresh_zoom_controls()
	completion_overlay.reset_overlay()
	_acknowledge_tutorial()
	guide_progress.text = "Practice complete!"
	guide_label.text = str(tutorial_content.completion_message)
	if _save_warning:
		guide_label.text += " Your tutorial preference couldn't be saved."
	skip_button.text = "Play" if _continue_to_game else "Done"
	UI_STYLE.apply_primary_button(skip_button)
	UI_STYLE.apply_branch(skip_button, UI_STYLE.is_dark())
	skip_button.grab_focus()


func _acknowledge_tutorial() -> void:
	if _acknowledged:
		return
	_acknowledged = true
	_save_warning = not SettingsManager.mark_tutorial_seen(clampi(int(CONFIG.get("tutorial_revision")), 1, 1000))


func _on_skip_or_finish() -> void:
	if not _lifecycle_active or _leaving or NavigationManager.is_navigating():
		return
	_acknowledge_tutorial()
	_leave_practice(_continue_to_game)


# Back dismisses practice; the next Play should start the real game.
func _on_back_pressed() -> void:
	if not _lifecycle_active or _leaving or NavigationManager.is_navigating():
		return
	_acknowledge_tutorial()
	_leave_practice(false)


func _leave_practice(start_game: bool) -> void:
	_leaving = true
	var was_enabled: bool = target_input_controller.input_enabled
	target_input_controller.input_enabled = false
	tap_feedback_controller.clear_feedback()
	hint_controller.clear_hint()
	_refresh_zoom_controls()
	_refresh_hint_button()
	skip_button.disabled = true
	back_button.disabled = true
	var accepted := false
	if start_game:
		if (LevelManager.is_registry_loaded() or LevelManager.load_registry()) and ProgressManager.select_continue():
			accepted = NavigationManager.replace_current(NavigationManager.SCREEN_GAME)
	else:
		accepted = NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)
	if not accepted:
		_leaving = false
		skip_button.disabled = false
		back_button.disabled = false
		target_input_controller.input_enabled = was_enabled and not _finished and not _unavailable
		_refresh_zoom_controls()
		_refresh_hint_button()
		guide_label.text = "Couldn't open the next screen. Please try again."


# Defend against accidentally requesting a normal level within practice.
func load_level(_file_path: String, _expected_level_id: String = "", _resume_saved: bool = false, _requested_mode: String = "") -> bool:
	return false


func switch_level(_category_id: String, _level_id: String, _requested_mode: String = "") -> bool:
	return false


func _on_next_level_requested() -> void:
	pass


func _supports_sessions() -> bool:
	return false
