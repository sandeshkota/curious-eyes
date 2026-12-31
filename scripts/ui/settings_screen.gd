extends Control
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
var toggles: Dictionary = {}
var status: Label
var back: Button

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = UI_STYLE.BACKGROUND
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 24)
	margin.add_child(layout)
	back = Button.new()
	back.text = "Back"
	back.custom_minimum_size.y = 88
	back.add_theme_font_size_override("font_size", 34)
	UI_STYLE.apply_secondary_button(back)
	layout.add_child(back)
	back.pressed.connect(_go_back)
	var heading := Label.new()
	heading.text = "Settings"
	heading.add_theme_font_size_override("font_size", 64)
	heading.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	layout.add_child(heading)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 24)
	scroll.add_child(content)
	_add_toggle(content, "tap_feedback", "Tap feedback", "Show gentle ripples when tapping objects.")
	_add_toggle(content, "adaptive_touch", "Touch assistance", "Make small objects easier to select on touchscreens.")
	_add_toggle(content, "music", "Music", "Preference saved for the upcoming audio feature.")
	_add_toggle(content, "sound_effects", "Sound effects", "Preference saved for the upcoming audio feature.")
	var reset := Button.new()
	reset.text = "Restore default settings"
	reset.custom_minimum_size.y = 100
	reset.add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(reset)
	content.add_child(reset)
	reset.pressed.connect(_reset)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_font_size_override("font_size", 28)
	status.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	content.add_child(status)
	SettingsManager.settings_changed.connect(_refresh)
	_refresh()
	status.text = SettingsManager.last_error

func _add_toggle(parent: VBoxContainer, key: String, title: String, description: String) -> void:
	var button := CheckButton.new()
	button.text = title
	button.custom_minimum_size.y = 100
	button.add_theme_font_size_override("font_size", 36)
	for state in ["font_color", "font_pressed_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(state, UI_STYLE.TEXT_PRIMARY)
	parent.add_child(button)
	toggles[key] = button
	button.toggled.connect(_changed.bind(key))
	var label := Label.new()
	label.text = description
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	parent.add_child(label)

func _refresh() -> void:
	for key in toggles:
		toggles[key].set_pressed_no_signal(SettingsManager.enabled(key))

func _changed(value: bool, key: String) -> void:
	if SettingsManager.set_preference(key, value):
		status.text = "Settings saved."
	else:
		_refresh()
		status.text = SettingsManager.last_error

func _reset() -> void:
	if SettingsManager.reset_defaults():
		status.text = "Default settings restored."
	else:
		status.text = SettingsManager.last_error

func _go_back() -> void:
	if NavigationManager.is_navigating():
		return
	var accepted: bool = NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)
	if not accepted:
		status.text = "Couldn't return home. Try again!"
