extends Control

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const RELEASE = preload("res://scripts/core/release_info.gd")
const UPDATE = preload("res://scripts/core/release_update.gd")
const APP_INFO = preload("res://scripts/core/app_info.gd")
const CONFIG = preload("res://resources/game_config.tres")
const BRAND_MARK = preload("res://assets/ui/icons/brand_mark.png")

var version_label: Label
var team_label: Label
var created_by_button: Button
var _credit_taps: int = 0
var _last_credit_tap: int = -10000
var credits_label: Label
var tutorial_button: Button
var back_button: Button
var status_label: Label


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
	layout.add_theme_constant_override("separation", 24)
	margin.add_child(layout)
	layout.add_child(_label("About", 60))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 24)
	scroll.add_child(outer)

	var intro := _card(outer)
	var brand_header := HBoxContainer.new()
	brand_header.add_theme_constant_override("separation", 20)
	intro.add_child(brand_header)
	var brand_logo := TextureRect.new()
	brand_logo.name = "BrandLogo"
	brand_logo.texture = BRAND_MARK
	brand_logo.custom_minimum_size = Vector2(120, 120)
	brand_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	brand_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	brand_logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_header.add_child(brand_logo)
	var brand_title := _label("Curious Eyes", 64)
	brand_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_header.add_child(brand_title)
	intro.add_child(_label("Look closer. Discover more.", 32, true))
	version_label = _label(APP_INFO.version_text(), 28, true)
	intro.add_child(version_label)
	var release := RELEASE.manifest()
	if RELEASE.installed_version() == str(release.get("version", "")):
		var details := "Build " + str(RELEASE.build_number(release.get("build")))
		if not str(release.get("release_date", "")).is_empty():
			details += " · " + str(release["release_date"])
		intro.add_child(_label(details, 26, true))
	var release_notes := RELEASE.notes_text(release)
	if not release_notes.is_empty():
		var news := _card(outer)
		news.add_child(_label("What's new", 38))
		news.add_child(_label(release_notes, 29))
	_build_updates(outer, release)
	intro.add_child(_label("A calm hidden-object game for all ages. Find different objects in illustrated scenes, discover new worlds and play at your own pace.", 32))

	var play := _card(outer)
	play.add_child(_label("How to play", 40))
	play.add_child(_label("Look at the objects in the tray, then tap matching objects in the picture. Take your time. There is no countdown.", 32))
	tutorial_button = _button("Try practice")
	tutorial_button.visible = bool(CONFIG.get("tutorial_enabled"))
	play.add_child(_label("Adjust visual feedback, clue size and comfort options in Settings.", 28, true))
	play.add_child(tutorial_button)
	tutorial_button.pressed.connect(_open_tutorial)

	var team := _card(outer)
	created_by_button = Button.new()
	created_by_button.name = "CreatedBy"
	created_by_button.text = "Created by"
	created_by_button.flat = true
	created_by_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	created_by_button.custom_minimum_size.y = 60
	created_by_button.add_theme_font_size_override("font_size", 40)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		created_by_button.add_theme_color_override(state, UI_STYLE.TEXT_PRIMARY)
	team.add_child(created_by_button)
	created_by_button.pressed.connect(_on_created_by_pressed)
	team_label = _label(APP_INFO.team_name(), 36)
	team.add_child(team_label)
	credits_label = _label(str(CONFIG.get("about_credits")).strip_edges(), 28, true)
	credits_label.visible = not credits_label.text.is_empty()
	team.add_child(credits_label)

	status_label = _label("", 28, true)
	status_label.hide()
	layout.add_child(status_label)
	back_button = _button("Back")
	layout.add_child(back_button)
	back_button.pressed.connect(_go_back)
	UI_STYLE.apply_theme(self)


func _label(message: String, font_size: int, secondary: bool = false) -> Label:
	var label := Label.new()
	label.text = message
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY if secondary else UI_STYLE.TEXT_PRIMARY)
	return label


func _card(parent: VBoxContainer) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#DED7CA"), 24)
	style.content_margin_top = 28
	style.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 16)
	panel.add_child(content)
	return content


func _button(message: String) -> Button:
	var button := Button.new()
	button.text = message
	button.custom_minimum_size.y = 104
	button.add_theme_font_size_override("font_size", 34)
	UI_STYLE.apply_secondary_button(button)
	return button


func _open_tutorial() -> void:
	if NavigationManager.is_navigating() or not bool(CONFIG.get("tutorial_enabled")):
		return
	status_label.hide()
	if not NavigationManager.navigate_to_tutorial(false):
		_show_error("Couldn't open practice. Try again!")


func _go_back() -> void:
	if NavigationManager.is_navigating():
		return
	status_label.hide()
	var accepted: bool = NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)
	if not accepted:
		_show_error("Couldn't go back. Try again!")


func _show_error(message: String) -> void:
	status_label.text = message
	status_label.show()


func _on_created_by_pressed() -> void:
	var now := Time.get_ticks_msec()
	_credit_taps = 1 if now - _last_credit_tap > 1800 else _credit_taps + 1
	_last_credit_tap = now
	if _credit_taps != 5:
		return
	_credit_taps = 0
	if SettingsManager.hidden_settings_unlocked:
		_show_error("Hidden settings already enabled.")
	elif SettingsManager.set_hidden_settings_unlocked(true):
		_show_error("Hidden settings enabled.")
	else:
		_show_error("Couldn't enable hidden settings. Try again.")

func _build_updates(parent: VBoxContainer, data: Dictionary) -> void:
	if not RELEASE.https_url(data.get("update_manifest_url", "")):
		return
	var card := _card(parent)
	card.add_child(_label("Updates", 38))
	var state := _label(UPDATE.latest_message, 28, true)
	state.visible = not state.text.is_empty()
	card.add_child(state)
	var check := _button("Check for updates")
	card.add_child(check)
	var open_download := _button("Open download page")
	var download: Variant = data.get("download_url", "")
	open_download.visible = UPDATE.latest_available and RELEASE.https_url(download)
	card.add_child(open_download)
	open_download.pressed.connect(func():
		if RELEASE.https_url(download):
			OS.shell_open(str(download))
	)
	var checker := UPDATE.new()
	add_child(checker)
	check.pressed.connect(func():
		check.disabled = true
		state.text = "Checking…"
		state.show()
		checker.check()
	)
	checker.completed.connect(func(message: String, available: bool):
		check.disabled = false
		state.text = message
		state.show()
		open_download.visible = available and RELEASE.https_url(download)
	)
