extends Control
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const MODES = preload("res://resources/gameplay_modes.tres")
const SCROLL = preload("res://scripts/ui/settings_touch_scroll.gd")
var day: String = ""
var context: Dictionary = {}
var play_button: Button
var back_button: Button
var date_label: Label
var summary_label: Label
var message_label: Label
var preview: TextureRect
var stats_label: Label
var history_list: VBoxContainer
var more_button: Button
var scroll: ScrollContainer
var history_limit := 30
var _clock_age := 0.0

func _ready() -> void:
	var background := ColorRect.new()
	background.name = "Background"
	background.color = UI_STYLE.BACKGROUND
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SAFE_LAYOUT.bind(self, margin)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 22)
	margin.add_child(main)
	var title := _label("Daily Challenge", 54)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main.add_child(title)
	date_label = _label("", 30)
	date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main.add_child(date_label)
	scroll = SCROLL.new()
	scroll.name = "DailyScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 22)
	scroll.add_child(content)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#D8D0C2"), 28))
	content.add_child(panel)
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 16)
	panel.add_child(card)
	preview = TextureRect.new()
	preview.custom_minimum_size = Vector2(0, 360)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(preview)
	summary_label = _label("", 36)
	card.add_child(summary_label)
	play_button = _button("Play Challenge", true)
	play_button.name = "PlayChallengeButton"
	card.add_child(play_button)
	play_button.pressed.connect(_play)
	message_label = _label("", 28)
	card.add_child(message_label)
	stats_label = _label("", 32)
	content.add_child(stats_label)
	content.add_child(_label("Challenge history", 40))
	history_list = VBoxContainer.new()
	history_list.add_theme_constant_override("separation", 12)
	content.add_child(history_list)
	more_button = _button("Show more", false)
	more_button.pressed.connect(func():
		if not scroll.blocks_action():
			history_limit += 30
			_render_history())
	content.add_child(more_button)
	back_button = _button("Back", false)
	main.add_child(back_button)
	back_button.pressed.connect(handle_system_back)
	refresh()
	UI_STYLE.apply_theme(self)


func _label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button(value: String, primary: bool) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 96
	button.add_theme_font_size_override("font_size", 34)
	if primary:
		UI_STYLE.apply_primary_button(button)
	else:
		UI_STYLE.apply_secondary_button(button)
	return button


func refresh() -> void:
	day = DAILY.today()
	date_label.text = day
	context = ProgressManager.daily_context(day)
	var completed: bool = ProgressManager.daily_data["history"].has(day)
	var saved := ProgressManager.daily_session(context)
	preview.texture = null
	preview.visible = not context.is_empty()
	play_button.disabled = context.is_empty()
	play_button.text = "Replay Challenge" if completed else ("Continue Challenge" if not saved.is_empty() else "Play Challenge")
	message_label.text = "Completed today. Replay anytime without earning another daily reward." if completed else "A new puzzle every day. Play at your own pace."
	if context.is_empty():
		summary_label.text = "Challenge unavailable"
		message_label.text = "This day's puzzle is no longer available. Your history is kept." if completed or ProgressManager.daily_data["active"].get("day") == day else "No eligible puzzle is available today. Explore Worlds to play another adventure."
	else:
		var hint_count: int = context["level"]["hint_limit"]
		summary_label.text = "%s\nFind %d objects · %d hints" % [context["name"], context["targets"], hint_count]
		if not saved.is_empty():
			message_label.text = "%d/%d objects found · %d hints left" % [saved["found"].size(), context["targets"], hint_count - saved["hints_used"]]
		var path: String = str(context["level"].get("background", ""))
		preview.texture = TEXTURES.preview(path, 720) if not path.is_empty() else null
		preview.visible = preview.texture != null
	var stats := DAILY.statistics(ProgressManager.daily_data["history"], day)
	stats_label.text = "%d completed · %d current streak · %d best streak" % [stats["days"], stats["streak"], stats["best_streak"]]
	_render_history()
	UI_STYLE.apply_theme(self)


func _render_history() -> void:
	for child in history_list.get_children():
		history_list.remove_child(child)
		child.queue_free()
	var history: Dictionary = ProgressManager.daily_data["history"]
	var dates := history.keys()
	dates.sort()
	dates.reverse()
	more_button.visible = dates.size() > history_limit
	if dates.is_empty():
		history_list.add_child(_label("Your first completed challenge will appear here.", 28))
	for date in dates.slice(0, history_limit):
		var row: Dictionary = history[date]
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#D8D0C2"), 20))
		history_list.add_child(panel)
		panel.add_child(_label("%s · %s\n%d objects · %s · %d hints used" % [date, row["name"], row["targets"], MODES.time_text(row["elapsed"]), row["hints"]], 28))
	UI_STYLE.apply_theme(history_list)


func _play() -> void:
	if scroll.blocks_action() or NavigationManager.is_navigating():
		return
	if day != DAILY.today():
		refresh()
		return
	if context.is_empty():
		return
	# Re-resolve before entry to avoid opening a removed/changed puzzle.
	var fresh: Dictionary = ProgressManager.daily_context(day)
	if fresh.is_empty() or fresh["signature"] != context["signature"]:
		refresh()
		return
	if not ProgressManager.begin_daily(fresh):
		message_label.text = "Couldn't save today's challenge. Please try again."
		return
	if not NavigationManager.navigate_to_daily_game(fresh):
		message_label.text = "Couldn't open the challenge. Please try again."


func handle_system_back() -> void:
	if NavigationManager.is_navigating():
		return
	if not (NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)):
		message_label.text = "Couldn't go back. Try again."


func _process(delta: float) -> void:
	_clock_age += delta
	if _clock_age >= 2.0:
		_clock_age = 0.0
		if day != DAILY.today():
			refresh()
