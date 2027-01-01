extends Control

const STATS = preload("res://scripts/core/player_statistics.gd")
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const MODES = preload("res://resources/gameplay_modes.tres")
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const SCROLL = preload("res://scripts/ui/settings_touch_scroll.gd")

var scroll: ScrollContainer
var back_button: Button
var filter: OptionButton
var filter_ids: Array[String] = [""]
var tiles: Dictionary = {}
var campaign_label: Label
var status_label: Label
var records_heading: Label
var records_list: VBoxContainer
var more_button: Button
var record_limit := 30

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
	main.add_theme_constant_override("separation", 20)
	margin.add_child(main)
	var title := _label("My Stats", 54)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main.add_child(title)
	scroll = SCROLL.new()
	scroll.name = "StatisticsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	scroll.add_child(body)
	campaign_label = _label("", 30)
	body.add_child(campaign_label)
	body.add_child(_label("Finished attempts", 39))
	filter = OptionButton.new()
	filter.name = "ModeFilter"
	filter.accessibility_name = "Filter statistics by game mode"
	filter.custom_minimum_size.y = 86
	filter.add_theme_font_size_override("font_size", 32)
	filter.get_popup().add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(filter)
	body.add_child(filter)
	filter.add_item("All modes")
	for mode in MODES.IDS:
		if mode in MODES.available_ids() or ProgressManager.statistics["modes"].has(mode):
			filter_ids.append(mode)
			filter.add_item(STATS.mode_label(mode))
	if DAILY.CONFIG.enabled or ProgressManager.statistics["modes"].has("daily"):
		filter_ids.append("daily")
		filter.add_item("Daily Challenge")
	filter.item_selected.connect(func(_index):
		record_limit = 30
		refresh())
	filter.select(0)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	body.add_child(grid)
	for pair in [["wins", "Completed runs"], ["failures", "Unsuccessful runs"], ["found", "Objects found"], ["accuracy", "Tap accuracy"], ["search_seconds", "Search time"], ["perfect", "Perfect runs"], ["misses", "Incorrect taps"], ["hints", "Hints used"]]:
		var card := _card(grid)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		card.add_child(v)
		var amount := _label("0", 40)
		v.add_child(amount)
		v.add_child(_label(pair[1], 28))
		tiles[pair[0]] = amount
	status_label = _label("", 28)
	body.add_child(status_label)
	records_heading = _label("Personal records", 39)
	body.add_child(records_heading)
	records_list = VBoxContainer.new()
	records_list.add_theme_constant_override("separation", 12)
	body.add_child(records_list)
	more_button = _button("Show more")
	more_button.pressed.connect(func():
		if not scroll.blocks_action():
			record_limit += 30
			_render_records())
	body.add_child(more_button)
	back_button = _button("Back")
	back_button.name = "BackButton"
	main.add_child(back_button)
	back_button.pressed.connect(handle_system_back)
	ProgressManager.progress_changed.connect(refresh)
	refresh()

func _label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _card(parent: Container) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#D8D0C2"), 22)
	style.content_margin_left = 24
	style.content_margin_right = 24
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel

func _button(value: String) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 96
	button.add_theme_font_size_override("font_size", 34)
	UI_STYLE.apply_secondary_button(button)
	return button

func _mode() -> String:
	return filter_ids[clampi(filter.selected, 0, filter_ids.size() - 1)]

func refresh() -> void:
	var daily := DAILY.statistics(ProgressManager.daily_data["history"], DAILY.today())
	campaign_label.text = "%d campaign levels completed\n%d daily challenges · %d-day best streak" % [ProgressManager.completed.size(), daily["days"], daily["best_streak"]]
	var totals := STATS.totals(ProgressManager.statistics, _mode())
	for key in tiles:
		var value: String
		match key:
			"accuracy": value = STATS.accuracy_text(totals)
			"search_seconds": value = STATS.duration_text(totals[key])
			_: value = str(totals[key])
		tiles[key].text = value
	status_label.text = "Statistics start with this update. Finished runs include timeouts; unfinished and practice runs are excluded. Perfect = no misses or hints."
	if not STATS.CONFIG.get("enabled"):
		status_label.text = "Statistics are disabled. Previously recorded data is kept."
	elif totals["wins"] + totals["failures"] == 0:
		status_label.text = "Finish a level to start tracking your stats. Previous campaign progress is kept."
	_render_records()
	UI_STYLE.apply_theme(self)

func _render_records() -> void:
	for child in records_list.get_children():
		records_list.remove_child(child)
		child.queue_free()
	records_heading.visible = STATS.CONFIG.get("records_enabled")
	records_list.visible = STATS.CONFIG.get("records_enabled")
	more_button.hide()
	if not STATS.CONFIG.get("records_enabled"):
		return
	var records: Array = ProgressManager.statistics["records"].values().filter(func(row): return _mode().is_empty() or row["mode"] == _mode())
	records.sort_custom(func(a, b): return a["updated"] > b["updated"] if a["updated"] != b["updated"] else STATS.record_key(a) < STATS.record_key(b))
	if records.is_empty():
		records_list.add_child(_label("Complete a run to establish a personal record.", 28))
	for row in records.slice(0, record_limit):
		var card := _card(records_list)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 7)
		card.add_child(v)
		v.add_child(_label(str(row["name"]), 35))
		var detail := "%s · %s · %d objects" % [STATS.mode_label(row["mode"]), row["difficulty"], row["targets"]]
		if not row["day"].is_empty():
			detail += " · " + row["day"]
		v.add_child(_label(detail, 28))
		v.add_child(_label("Best time  %s\nFewest misses  %d   ·   Fewest hints  %d" % [MODES.time_text(row["best_elapsed"]), row["best_misses"], row["best_hints"]], 31))
		v.add_child(_label("%d completed · %d perfect" % [row["wins"], row["perfect"]], 28))
	more_button.visible = records.size() > record_limit
	UI_STYLE.apply_branch(records_list, UI_STYLE.is_dark())

func handle_system_back() -> void:
	if NavigationManager.is_navigating():
		return
	if not (NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)):
		status_label.text = "Couldn't go back. Try again."
