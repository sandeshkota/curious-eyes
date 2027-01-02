extends Control

const PERF_CONFIG = preload("res://resources/performance_config.tres")
const PERF_METRICS = preload("res://scripts/core/performance_metrics.gd")
const PERF_TEXTURES = preload("res://scripts/core/texture_service.gd")
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const DANGER_COLOR = Color("#9C4D43")
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const TOUCH_SCROLL = preload("res://scripts/ui/settings_touch_scroll.gd")
var options_scroll: ScrollContainer
var groups: Dictionary = {}
var group_buttons: Dictionary = {}
var interface_selector: OptionButton
var fps_selector: OptionButton
var hidden_section: VBoxContainer
var difficulty_selector: OptionButton
var difficulty_description: Label
var toggles: Dictionary = {}
var volume_sliders: Dictionary = {}
var volume_labels: Dictionary = {}
var _volume_dragging: Dictionary = {}
var status: Label
var back: Button
var restore_defaults_button: Button
var backup_button: Button
var reset_progress_button: Button
var reset_confirmation: Control
var reset_cancel_button: Button
var reset_confirm_button: Button
var reset_message: Label
var _reset_panel: PanelContainer
var _reset_in_progress: bool = false
var storage_confirmation: Control
var storage_rows: VBoxContainer
var performance_button: Button
var performance_panel: VBoxContainer
var performance_report: Label
var performance_refresh_button: Button
var performance_cache_button: Button


func _ready() -> void:
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.color = UI_STYLE.BACKGROUND
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SAFE_LAYOUT.bind(self, margin)
	var layout := VBoxContainer.new()
	layout.name = "SettingsLayout"
	layout.add_theme_constant_override("separation", 20)
	margin.add_child(layout)
	var heading := _label("Settings", 60)
	layout.add_child(heading)

	var scroll := TOUCH_SCROLL.new()
	options_scroll = scroll
	scroll.name = "OptionsScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 18)
	scroll.add_child(content)

	# Basic options are immediately accessible. Expand only the section needed.
	var appearance := _group(content, "appearance", "Appearance", true)
	_add_toggle(appearance, "dark_mode", "Dark mode", "Use a darker interface. Pictures retain their original colors.")
	_add_interface_size(appearance)
	var gameplay := _group(content, "gameplay", "Gameplay")
	_add_difficulty(gameplay)
	var audio := _group(content, "audio", "Audio")
	_add_toggle(audio, "music", "Music", "Play gentle background music.")
	_add_volume(audio, "music", "Music volume")
	_add_toggle(audio, "sound_effects", "Sound effects", "Hear discovery, hint, completion and reward cues.")
	_add_volume(audio, "sound_effects", "Effects volume")

	if is_instance_valid(LevelManager.content) and LevelManager.content.supported():
		_add_storage(_group(content, "storage", "Storage & downloads"))
	var advanced := _group(content, "advanced", "Advanced settings")
	var touch := _group(advanced, "touch", "Touch & feedback")
	_add_toggle(touch, "tap_feedback", "Tap feedback", "Show gentle visual feedback when tapping objects.")
	_add_toggle(touch, "adaptive_touch", "Touch assistance", "Make small objects easier to select on touchscreens.")
	_add_toggle(touch, "miss_feedback", "Wrong-tap feedback", "Show feedback for taps that miss an object. Requires tap feedback.")
	_add_toggle(touch, "miss_sound", "Wrong-tap sound", "Optional soft sound for missed taps. Requires sound effects.")
	var comfort := _group(advanced, "comfort", "Accessibility & comfort")
	_add_toggle(comfort, "reduced_motion", "Reduce motion", "Replace animated ripples, object disappearance and completion effects with still visuals.")
	_add_toggle(comfort, "clearer_clues", "Clearer clues", "Use stronger contrast on tray labels and hint outlines.")
	_add_toggle(comfort, "soft_scene", "Softer scene lighting", "Slightly soften the brightness and colors of the picture.")
	_add_toggle(comfort, "break_reminders", "Break reminders", "Show an occasional, dismissible reminder to rest during play.")
	var data := _group(advanced, "data", "Saved data")
	restore_defaults_button = _action_button("Restore default settings")
	data.add_child(restore_defaults_button)
	restore_defaults_button.pressed.connect(_reset)
	backup_button = _action_button("Backup & restore")
	backup_button.name = "BackupButton"
	data.add_child(backup_button)
	backup_button.visible = ProgressManager.backup_available()
	backup_button.pressed.connect(func():
		if not _action_blocked() and not NavigationManager.is_navigating():
			if not NavigationManager.navigate_to(NavigationManager.SCREEN_BACKUP):
				_set_status("Couldn't open backups. Try again."))
	reset_progress_button = _action_button("Reset all progress")
	_style_danger(reset_progress_button)
	data.add_child(reset_progress_button)
	data.add_child(_label("Clear completed and unfinished levels and rewards. Your settings stay the same.", 28, true))
	reset_progress_button.pressed.connect(_request_progress_reset)

	hidden_section = VBoxContainer.new()
	hidden_section.name = "HiddenSettingsSection"
	content.add_child(hidden_section)
	var hidden := _group(hidden_section, "hidden", "Hidden settings")
	_add_fps_selector(hidden)
	if PERF_CONFIG.diagnostics_enabled:
		_add_performance_diagnostics(hidden)
	var relock := _action_button("Hide hidden settings")
	hidden.add_child(relock)
	relock.pressed.connect(func():
		if not _action_blocked() and SettingsManager.set_hidden_settings_unlocked(false):
			_set_status("Hidden settings disabled.")
	)
	_make_touch_friendly(content)

	status = _label("", 28, true)
	status.name = "SettingsStatus"
	status.visible = false
	layout.add_child(status)

	# A dedicated footer stays visible below the scrollable options.
	back = _action_button("Back")
	back.custom_minimum_size.y = 96
	layout.add_child(back)
	back.pressed.connect(_go_back)

	_build_reset_confirmation()
	SettingsManager.settings_changed.connect(_refresh)
	_refresh()
	_set_status(SettingsManager.last_error)


func _group(parent: VBoxContainer, id: String, title: String, expanded: bool = false) -> VBoxContainer:
	var shell := VBoxContainer.new()
	shell.name = id.capitalize() + "Group"
	shell.add_theme_constant_override("separation", 10)
	parent.add_child(shell)
	var button := _action_button("")
	button.name = id.capitalize() + "Header"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 90
	shell.add_child(button)
	var body := VBoxContainer.new()
	body.name = id.capitalize() + "Content"
	body.add_theme_constant_override("separation", 10)
	shell.add_child(body)
	groups[id] = body
	group_buttons[id] = button
	button.set_meta("group_title", title)
	_set_group_expanded(id, expanded)
	button.pressed.connect(func():
		if not _action_blocked():
			_set_group_expanded(id, not body.visible)
	)
	return body

func _set_group_expanded(id: String, expanded: bool) -> void:
	groups[id].visible = expanded
	var button: Button = group_buttons[id]
	button.text = ("−  " if expanded else "+  ") + str(button.get_meta("group_title"))
	button.accessibility_name = str(button.get_meta("group_title")) + (" expanded" if expanded else " collapsed")

func _action_blocked() -> bool:
	return (is_instance_valid(storage_confirmation) and storage_confirmation.visible) or (is_instance_valid(reset_confirmation) and reset_confirmation.visible) or (is_instance_valid(options_scroll) and options_scroll.blocks_action())

func _make_touch_friendly(node: Node) -> void:
	# Allow ScrollContainer to receive the drag from cards and buttons rather
	# than forcing the user to grab the narrow scrollbar. Sliders remain native.
	if node is Control and not node is HSlider:
		node.mouse_filter = Control.MOUSE_FILTER_PASS
	if node is BaseButton:
		node.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	for child in node.get_children():
		if child is Control:
			_make_touch_friendly(child)

func _add_interface_size(parent: VBoxContainer) -> void:
	parent.add_child(_label("Game text & clue size", 32))
	interface_selector = OptionButton.new()
	interface_selector.name = "InterfaceSize"
	interface_selector.custom_minimum_size.y = 104
	interface_selector.add_theme_font_size_override("font_size", 36)
	interface_selector.accessibility_name = "Game text and clue size"
	UI_STYLE.apply_secondary_button(interface_selector)
	for id in ["small", "medium", "large"]:
		interface_selector.add_item(id.capitalize())
		interface_selector.set_item_metadata(interface_selector.item_count - 1, id)
	interface_selector.get_popup().add_theme_font_size_override("font_size", 36)
	interface_selector.get_popup().add_theme_constant_override("v_separation", 28)
	parent.add_child(interface_selector)
	interface_selector.item_selected.connect(func(index: int):
		if _action_blocked():
			_refresh()
			return
		if SettingsManager.set_interface_size(str(interface_selector.get_item_metadata(index))):
			_set_status("Size saved.")
		else:
			_refresh()
			_set_status(SettingsManager.last_error)
	)

func _add_fps_selector(parent: VBoxContainer) -> void:
	parent.add_child(_label("Frame rate limit", 32))
	fps_selector = OptionButton.new()
	fps_selector.name = "FrameRateLimit"
	fps_selector.custom_minimum_size.y = 104
	fps_selector.add_theme_font_size_override("font_size", 34)
	UI_STYLE.apply_secondary_button(fps_selector)
	for value in SettingsManager.FPS_OPTIONS:
		fps_selector.add_item("Automatic" if value == 0 else "%d FPS" % value)
		fps_selector.set_item_metadata(fps_selector.item_count - 1, value)
	fps_selector.get_popup().add_theme_font_size_override("font_size", 34)
	parent.add_child(fps_selector)
	parent.add_child(_label("Automatic uses the normal device limit. Higher FPS may use more battery.", 26, true))
	fps_selector.item_selected.connect(func(index: int):
		if _action_blocked():
			_refresh()
			return
		if SettingsManager.set_fps_cap(int(fps_selector.get_item_metadata(index))):
			_set_status("Frame rate saved.")
		else:
			_refresh()
			_set_status(SettingsManager.last_error)
	)

func _label(text: String, font_size: int, secondary: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY if secondary else UI_STYLE.TEXT_PRIMARY)
	return label


func _action_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 104
	button.add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(button)
	return button


func _add_difficulty(parent: VBoxContainer) -> void:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#DED7CA"), 24))
	parent.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	card.add_child(column)
	column.add_child(_label("Difficulty", 36))
	difficulty_selector = OptionButton.new()
	difficulty_selector.name = "DifficultySelector"
	difficulty_selector.custom_minimum_size.y = 104
	difficulty_selector.add_theme_font_size_override("font_size", 36)
	difficulty_selector.accessibility_name = "Game difficulty"
	UI_STYLE.apply_secondary_button(difficulty_selector)
	difficulty_selector.add_item("Original")
	difficulty_selector.set_item_metadata(0, "original")
	for id in DIFFICULTY.profiles:
		if DIFFICULTY.profiles[id] is Dictionary:
			difficulty_selector.add_item(str(DIFFICULTY.profiles[id].get("label", id)))
			difficulty_selector.set_item_metadata(difficulty_selector.item_count - 1, str(id))
	var popup := difficulty_selector.get_popup()
	popup.add_theme_font_size_override("font_size", 36)
	popup.add_theme_constant_override("v_separation", 32)
	column.add_child(difficulty_selector)
	difficulty_description = _label("", 28, true)
	column.add_child(difficulty_description)
	difficulty_selector.item_selected.connect(_difficulty_changed)

func _difficulty_changed(index: int) -> void:
	if _action_blocked():
		_refresh()
		return
	if SettingsManager.set_difficulty(str(difficulty_selector.get_item_metadata(index))):
		_set_status("Difficulty saved for new games. Resuming keeps its original difficulty.")
	else:
		_refresh()
		_set_status(SettingsManager.last_error)

func _add_toggle(parent: VBoxContainer, key: String, title: String, description: String) -> void:
	var card := PanelContainer.new()
	var style := UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#DED7CA"), 24)
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	style.content_margin_left = 24
	style.content_margin_right = 24
	card.add_theme_stylebox_override("panel", style)
	parent.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	card.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 6)
	words.add_child(_label(title, 36))
	words.add_child(_label(description, 28, true))
	row.add_child(words)
	var button := Button.new()
	button.toggle_mode = true
	button.custom_minimum_size = Vector2(218, 112)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 36)
	button.accessibility_name = title
	button.tooltip_text = title
	row.add_child(button)
	toggles[key] = button
	button.toggled.connect(_changed.bind(key))


func _add_volume(parent: VBoxContainer, key: String, title: String) -> void:
	var card := PanelContainer.new()
	var style := UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#DED7CA"), 24)
	card.add_theme_stylebox_override("panel", style)
	parent.add_child(card)
	var column := VBoxContainer.new()
	card.add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	var heading := _label(title, 32)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(heading)
	var value := _label("", 32, true)
	value.autowrap_mode = TextServer.AUTOWRAP_OFF
	value.custom_minimum_size.x = 128
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.custom_minimum_size.y = 88
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.accessibility_name = title
	column.add_child(slider)
	volume_sliders[key] = slider
	volume_labels[key] = value
	# Only write once a drag ends; keyboard adjustments save on value_changed.
	slider.value_changed.connect(_volume_changed.bind(key))
	slider.drag_started.connect(func(): _volume_dragging[key] = true)
	slider.drag_ended.connect(_volume_drag_ended.bind(key))


func _volume_changed(value: float, key: String) -> void:
	volume_labels[key].text = "%d%%" % roundi(value * 100.0)
	# Godot reports dragging through mouse/touch state; defer commit during drag.
	if not _volume_dragging.get(key, false):
		_save_volume(value, key)


func _volume_drag_ended(changed: bool, key: String) -> void:
	_volume_dragging[key] = false
	if changed:
		_save_volume(volume_sliders[key].value, key)


func _save_volume(value: float, key: String) -> void:
	if _action_blocked():
		_refresh()
		return
	if SettingsManager.set_volume(key, value):
		_set_status("Settings saved.")
	else:
		_refresh()
		_set_status(SettingsManager.last_error)


func _style_toggle(button: Button, active: bool) -> void:
	# Large pill with an explicit state label, not a tiny CheckButton icon.
	if active:
		UI_STYLE.apply_primary_button(button)
	else:
		UI_STYLE.apply_secondary_button(button)
	button.text = "ON" if active else "OFF"
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var background: Color = UI_STYLE.PRIMARY if active else Color("#E5E0D5")
		if state == "hover" or state == "hover_pressed":
			background = UI_STYLE.PRIMARY_HOVER if active else Color("#EEE9DF")
		elif state == "pressed":
			background = UI_STYLE.PRIMARY_PRESSED if active else Color("#D8D1C3")
		elif state == "disabled":
			background = UI_STYLE.DISABLED_BACKGROUND
		var border: Color = UI_STYLE.PRIMARY_PRESSED if active else Color("#BFB6A7")
		button.add_theme_stylebox_override(state, UI_STYLE.create_button_style(background, border, 56))
	button.add_theme_stylebox_override("focus", UI_STYLE.create_focus_style())


func _style_danger(button: Button) -> void:
	for state in ["normal", "hover", "pressed"]:
		var background := Color("#F6E5DE") if state == "normal" else Color("#EDD6CB")
		button.add_theme_stylebox_override(state, UI_STYLE.create_button_style(background, Color("#C58C7C"), 28))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, DANGER_COLOR)


func _refresh() -> void:
	for i in interface_selector.item_count:
		if interface_selector.get_item_metadata(i) == SettingsManager.interface_size:
			interface_selector.select(i)
	for i in fps_selector.item_count:
		if fps_selector.get_item_metadata(i) == SettingsManager.fps_cap:
			fps_selector.select(i)
	hidden_section.visible = SettingsManager.hidden_settings_unlocked
	if not hidden_section.visible:
		_set_group_expanded("hidden", false)
	for i in difficulty_selector.item_count:
		if difficulty_selector.get_item_metadata(i) == SettingsManager.difficulty_mode:
			difficulty_selector.select(i)
	var mode: String = SettingsManager.difficulty_mode
	if mode == "original":
		difficulty_description.text = "Use each scene's original rules. Changes apply to new games, not unfinished ones."
	else:
		var rules: Dictionary = DIFFICULTY.resolve({}, 3, 48.0, 24.0, mode)
		difficulty_description.text = "%d hints per game · %s touch assistance. Applies to new games." % [rules["hints"], "Generous" if mode == "relaxed" else ("Standard" if mode == "explorer" else "Precise")]
	for key in toggles:
		var active: bool = SettingsManager.enabled(key)
		toggles[key].set_pressed_no_signal(active)
		_style_toggle(toggles[key], active)
	for key in volume_sliders:
		var value: float = SettingsManager.volume(key)
		volume_sliders[key].set_value_no_signal(value)
		volume_labels[key].text = "%d%%" % roundi(value * 100.0)
	UI_STYLE.apply_theme(self)


func _set_status(message: String) -> void:
	status.text = message
	status.visible = not message.is_empty()


func _changed(value: bool, key: String) -> void:
	if _action_blocked():
		_refresh()
		return
	if SettingsManager.set_preference(key, value):
		_set_status("Settings saved.")
	else:
		_refresh()
		_set_status(SettingsManager.last_error)


func _reset() -> void:
	if _action_blocked():
		return
	if SettingsManager.reset_defaults():
		_set_status("Default settings restored.")
	else:
		_set_status(SettingsManager.last_error)


func _build_reset_confirmation() -> void:
	reset_confirmation = Control.new()
	reset_confirmation.name = "ResetProgressConfirmation"
	reset_confirmation.z_index = 30
	reset_confirmation.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(reset_confirmation)
	reset_confirmation.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.17, 0.16, 0.14, 0.48)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	reset_confirmation.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	reset_confirmation.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reset_panel = PanelContainer.new()
	_reset_panel.add_theme_stylebox_override("panel", UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#D8D0C2"), 28))
	center.add_child(_reset_panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 24)
	_reset_panel.add_child(content)
	var title := _label("Reset all progress?", 46)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)
	reset_message = _label("", 32, true)
	content.add_child(reset_message)
	reset_cancel_button = _action_button("Cancel")
	UI_STYLE.apply_primary_button(reset_cancel_button)
	content.add_child(reset_cancel_button)
	reset_cancel_button.pressed.connect(_cancel_progress_reset)
	reset_confirm_button = _action_button("Reset progress")
	_style_danger(reset_confirm_button)
	content.add_child(reset_confirm_button)
	reset_confirm_button.pressed.connect(_confirm_progress_reset)
	resized.connect(_fit_reset_panel)
	_fit_reset_panel()
	reset_confirmation.hide()


func _fit_reset_panel() -> void:
	_reset_panel.custom_minimum_size.x = clampf(size.x - 80.0, 280.0, 800.0)


func _set_options_disabled(disabled: bool) -> void:
	difficulty_selector.disabled = disabled
	interface_selector.disabled = disabled
	fps_selector.disabled = disabled
	options_scroll.guarded = disabled
	for button in group_buttons.values():
		button.disabled = disabled
	for key in toggles:
		toggles[key].disabled = disabled
	for key in volume_sliders:
		volume_sliders[key].editable = not disabled
	back.disabled = disabled
	restore_defaults_button.disabled = disabled
	reset_progress_button.disabled = disabled
	backup_button.disabled = disabled


func _request_progress_reset() -> void:
	if _reset_in_progress or _action_blocked() or NavigationManager.is_navigating():
		return
	reset_message.text = "All completed and unfinished levels, daily challenges, streaks, stars, trophies, achievements and personal statistics and local recovery points will be cleared. Settings, unlocked worlds and exported backup files stay unchanged. This cannot be undone."
	_set_options_disabled(true)
	reset_confirmation.show()
	reset_cancel_button.grab_focus()


func _cancel_progress_reset() -> void:
	if _reset_in_progress or not reset_confirmation.visible:
		return
	reset_confirmation.hide()
	_set_options_disabled(false)
	reset_progress_button.grab_focus()


func _confirm_progress_reset() -> void:
	if _reset_in_progress or not reset_confirmation.visible:
		return
	_reset_in_progress = true
	reset_confirm_button.disabled = true
	reset_cancel_button.disabled = true
	var success: bool = ProgressManager.reset_progress()
	_reset_in_progress = false
	reset_confirm_button.disabled = false
	reset_cancel_button.disabled = false
	if success:
		_cancel_progress_reset()
		_set_status("All progress and rewards cleared.")
	else:
		reset_message.text = "Couldn't reset progress. Your current progress has been kept. Please try again."
		reset_cancel_button.grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	if reset_confirmation.visible and event.is_action_pressed("ui_cancel"):
		_cancel_progress_reset()
		get_viewport().set_input_as_handled()


func _go_back() -> void:
	if reset_confirmation.visible or NavigationManager.is_navigating():
		return
	var accepted: bool = NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)
	if not accepted:
		_set_status("Couldn't return home. Try again!")


func _add_performance_diagnostics(content: VBoxContainer) -> void:
	performance_button = _action_button("Performance details")
	content.add_child(performance_button)
	performance_panel = VBoxContainer.new()
	performance_panel.add_theme_constant_override("separation", 12)
	content.add_child(performance_panel)
	performance_report = _label("", 28, true)
	performance_report.name = "PerformanceReport"
	performance_panel.add_child(performance_report)
	performance_refresh_button = _action_button("Refresh report")
	performance_panel.add_child(performance_refresh_button)
	performance_refresh_button.pressed.connect(func():
		if not _action_blocked() and SettingsManager.hidden_settings_unlocked:
			_refresh_performance_report()
	)
	performance_cache_button = _action_button("Clear preview cache")
	performance_panel.add_child(performance_cache_button)
	performance_cache_button.pressed.connect(func():
		if not _action_blocked() and SettingsManager.hidden_settings_unlocked:
			PERF_TEXTURES.clear_previews()
			_refresh_performance_report()
	)
	performance_panel.hide()
	performance_button.pressed.connect(func():
		if _action_blocked() or not SettingsManager.hidden_settings_unlocked:
			return
		performance_panel.visible = not performance_panel.visible
		if performance_panel.visible:
			_refresh_performance_report()
	)


func _refresh_performance_report() -> void:
	var sample := PERF_METRICS.runtime_snapshot()
	var timing := PERF_METRICS.snapshot()
	var cache := PERF_TEXTURES.stats()
	var counts: Dictionary = timing.counts
	var lines := PackedStringArray()
	lines.append("%s · %s · %d FPS (now)" % [sample.platform, sample.renderer, sample.fps])
	lines.append("Engine static memory: %.1f MB" % sample.static_mb)
	if sample.texture_mb > 0.0:
		lines.append("Reported render texture memory: %.1f MB" % sample.texture_mb)
	else:
		lines.append("Render texture memory: unavailable")
	lines.append("Preview cache: %d images · approximately %.1f MB" % [cache.preview_entries, cache.preview_bytes / 1048576.0])
	lines.append("Preview hits: %d · prepared: %d · fallback: %d" % [counts.get("preview_hits", 0), counts.get("generated_previews", 0), counts.get("fallback_previews", 0)])
	if timing.first_home_ms >= 0.0:
		lines.append("Engine start to Home setup: %.0f ms" % timing.first_home_ms)
	for key in ["level_load", "navigation", "world_cards", "preview_load"]:
		if timing.timings.has(key):
			var row: Dictionary = timing.timings[key]
			lines.append("%s: last %.1f ms · avg %.1f ms" % [key.replace("_", " ").capitalize(), row.last_ms, row.total_ms / maxi(row.count, 1)])
	var lifecycle := NavigationManager.lifecycle
	if is_instance_valid(lifecycle):
		lines.append("Lifecycle: %s · %d checkpoint attempts · %d memory trims" % ["active" if lifecycle.is_active() else "inactive", lifecycle.checkpoint_attempts, lifecycle.memory_trim_count])
		if lifecycle.checkpoint_attempts > 0:
			lines.append("Last lifecycle checkpoint: %s" % ("saved / no change" if lifecycle.last_checkpoint_ok else "retry pending"))
		if OS.has_feature("android"):
			lines.append("Android memory callbacks: %s" % ("registered" if lifecycle.android_callbacks_registered else "unavailable; background trimming supported"))
		elif OS.has_feature("web"):
			lines.append("Browser visibility tracking: %s" % ("registered" if lifecycle.web_callbacks_registered else "unavailable"))
	lines.append("Snapshot only; memory and FPS vary by device. Nothing is uploaded or saved.")
	performance_report.text = "\n".join(lines)

func handle_system_back() -> void:
	if is_instance_valid(storage_confirmation) and storage_confirmation.visible:
		storage_confirmation.dismiss()
	elif reset_confirmation.visible:
		_cancel_progress_reset()
	else:
		_go_back()

func _add_storage(parent: VBoxContainer) -> void:
	storage_rows = VBoxContainer.new()
	parent.add_child(storage_rows)
	storage_confirmation = preload("res://scripts/ui/modal_card.gd").new()
	add_child(storage_confirmation)
	storage_confirmation.title_label.text = "Remove downloaded content?"
	storage_confirmation.action_button.text = "Remove"
	storage_confirmation.add_content(_label("Downloaded artwork will be removed. Completed levels and rewards stay saved.", 32, true))
	storage_confirmation.action_button.pressed.connect(func():
		storage_confirmation.dismiss()
		var id := str(storage_confirmation.get_meta("world", ""))
		var ok: bool = LevelManager.content.delete_all() if id.is_empty() else LevelManager.content.delete_world(id)
		_set_status("Downloaded content removed." if ok else "Couldn't remove downloads. Cancel active downloads first.")
		_refresh_storage())
	LevelManager.content.changed.connect(_refresh_storage)
	_refresh_storage()

func _refresh_storage() -> void:
	if not is_instance_valid(storage_rows):
		return
	for child in storage_rows.get_children():
		storage_rows.remove_child(child)
		child.queue_free()
	var content: Node = LevelManager.content
	var toggle := _action_button("Online downloads: " + ("On" if content.allowed else "Off"))
	storage_rows.add_child(toggle)
	toggle.pressed.connect(func():
		if not _action_blocked():
			content.set_allowed(not content.allowed))
	storage_rows.add_child(_label("%.1f MB used · %d MB limit" % [content.storage_bytes() / 1048576.0, content.CONFIG.storage_limit_mb], 28, true))
	for category in LevelManager.get_categories(false):
		if not category.get("remote_content", false):
			continue
		var count := 0
		for entry in category["levels"]:
			if not str(entry.get("path", "")).is_empty():
				count += 1
		if count == 0:
			continue
		var button := _action_button("Remove %s (%d)" % [category["name"], count])
		button.disabled = content.busy()
		storage_rows.add_child(button)
		button.pressed.connect(_confirm_storage_removal.bind(str(category["id"])))
	var all := _action_button("Remove all downloads")
	all.disabled = content.busy() or content.storage_bytes() <= 0
	storage_rows.add_child(all)
	all.pressed.connect(_confirm_storage_removal.bind(""))
	_make_touch_friendly(storage_rows)
	UI_STYLE.apply_branch(storage_rows, UI_STYLE.is_dark())

func _confirm_storage_removal(id: String) -> void:
	if _action_blocked():
		return
	storage_confirmation.set_meta("world", id)
	storage_confirmation.show_card()
