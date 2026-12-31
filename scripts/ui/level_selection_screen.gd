extends Control

signal level_selected(category_id: String, level_id: String)

const LEVEL_CARD_SCENE = preload("res://scenes/components/level_card.tscn")
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")

# Leave empty to preview the first enabled category when running this scene alone.
@export var category_id: String = ""

var _is_starting_game: bool = false
var difficulty_filter: OptionButton
var filter_id: String = ""

@onready var back_button: Button = $MainMargin/MainLayout/Header/BackButton
@onready var category_name_label: Label = $MainMargin/MainLayout/TitleContainer/CategoryName
@onready var level_scroll: ScrollContainer = $MainMargin/MainLayout/LevelScroll
@onready var level_list: VBoxContainer = $MainMargin/MainLayout/LevelScroll/LevelList
@onready var status_label: Label = $MainMargin/MainLayout/StatusLabel


func _ready() -> void:
	_apply_visual_style()
	_build_filter()
	back_button.pressed.connect(_on_back_pressed)
	# Context must already be set before the destination scene enters the tree.
	# Preserve the exported category ID for direct F6 preview when no context exists.
	var browsed_category_id: String = NavigationManager.get_level_category_id()
	if not browsed_category_id.is_empty():
		category_id = browsed_category_id
	populate_levels()


# May be called before or after the scene enters the tree.
func configure(p_category_id: String) -> void:
	category_id = p_category_id
	if is_node_ready():
		populate_levels()


func populate_levels() -> void:
	_clear_levels()
	level_scroll.scroll_vertical = 0
	category_name_label.text = ""
	status_label.text = ""
	status_label.hide()

	if not LevelManager.is_registry_loaded():
		LevelManager.load_registry()

	if not LevelManager.is_registry_loaded():
		_show_status("We couldn't open the levels. Please try again.")
		return

	# Standalone preview fallback; explicit invalid IDs do not silently switch worlds.
	if category_id.is_empty():
		var categories: Array[Dictionary] = LevelManager.get_categories(true)
		if categories.is_empty():
			_show_status("New worlds are coming soon!")
			return
		category_id = str(categories[0].get("id", ""))

	var category: Dictionary = LevelManager.get_category(category_id)
	if category.is_empty() or not bool(category.get("enabled", true)):
		_show_status("This world is not available.")
		return

	category_name_label.text = str(category.get("name", ""))
	var levels: Array[Dictionary] = LevelManager.get_levels(category_id, true)

	if levels.is_empty():
		_show_status("New levels are coming soon!")
		return

	for index in range(levels.size()):
		var entry: Dictionary = levels[index]
		var level_id: String = str(entry.get("id", ""))
		var path: String = str(entry.get("path", ""))
		var metadata: Dictionary = _read_level_metadata(path, level_id)
		if not filter_id.is_empty() and (metadata.is_empty() or metadata["profile"] != filter_id):
			continue
		var card = LEVEL_CARD_SCENE.instantiate()

		if metadata.is_empty():
			# A broken file does not prevent the other levels from appearing.
			card.configure(level_id, index + 1, "Level unavailable", "", false)
		else:
			card.configure(
				level_id,
				int(metadata["level_number"]),
				str(metadata["name"]),
				str(metadata["background"]),
				true
			)

		if not metadata.is_empty():
			card.set_difficulty(str(metadata["difficulty_label"]))
			var session: Dictionary = metadata["session"]
			if not session.is_empty():
				card.set_unfinished(session["found"].size(), int(metadata["target_count"]))
		card.set_progress(not ProgressManager.is_unlocked(category_id, level_id), ProgressManager.is_completed(level_id))
		card.level_selected.connect(_on_level_selected)
		level_list.add_child(card)

	if level_list.get_child_count() == 0:
		_show_status("No levels match this difficulty.")
	print("Levels displayed: ", category_id, " / ", level_list.get_child_count())


# Read display metadata only; full gameplay validation remains in LevelLoader.
func _read_level_metadata(path: String, expected_id: String) -> Dictionary:
	if path.is_empty() or expected_id.is_empty() or not FileAccess.file_exists(path):
		push_warning("Level preview file unavailable: " + path)
		return {}

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("Unable to open level preview: " + path)
		return {}

	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	file.close()

	if error != OK or not json.data is Dictionary:
		push_warning("Invalid level preview JSON: " + path)
		return {}

	var data: Dictionary = json.data
	var number: Variant = data.get("level_number", null)
	var title: Variant = data.get("name", null)
	if data.get("id") != expected_id:
		push_warning("Level preview ID mismatch: " + path)
		return {}
	if not (number is int or number is float) or number < 1 or number != floor(number):
		push_warning("Invalid level preview number: " + path)
		return {}
	if not title is String or title.strip_edges().is_empty():
		push_warning("Invalid level preview name: " + path)
		return {}

	var background: Variant = data.get("background", "")
	return {
		"level_number": int(number),
		"name": title,
		"background": background if background is String else "",
		"profile": DIFFICULTY.profile_id(data),
		"difficulty_label": DIFFICULTY.display_name(data),
		"session": ProgressManager.session_for(data),
		"target_count": data["targets"].size() if data.get("targets") is Array else 0
	}


func _clear_levels() -> void:
	for child in level_list.get_children():
		level_list.remove_child(child)
		child.queue_free()


func _show_status(message: String) -> void:
	status_label.text = message
	status_label.show()


func _on_level_selected(level_id: String) -> void:
	if _is_starting_game or NavigationManager.is_navigating() or back_button.disabled:
		return
	if category_id.is_empty() or level_id.is_empty():
		return

	if not ProgressManager.is_unlocked(category_id, level_id):
		_show_status("Complete the previous level first.")
		return

	_set_launch_pending(true)
	status_label.text = ""
	status_label.hide()

	# Only Play changes the current gameplay selection. GameScreen remains
	# responsible for loading and validating the selected level's content.
	if not LevelManager.select_level(category_id, level_id):
		_set_launch_pending(false)
		_show_status("This level is not available. Please try another one.")
		return

	print("Level selected: ", category_id, " / ", level_id)
	level_selected.emit(category_id, level_id)

	if not NavigationManager.navigate_to(NavigationManager.SCREEN_GAME):
		_set_launch_pending(false)
		_show_status("We couldn't open this level. Please try again.")


func _set_launch_pending(pending: bool) -> void:
	_is_starting_game = pending
	back_button.disabled = pending
	difficulty_filter.disabled = pending
	for card in level_list.get_children():
		card.play_button.disabled = pending or not card.available or card.locked or card.level_id.is_empty()


func _on_back_pressed() -> void:
	if _is_starting_game or NavigationManager.is_navigating() or back_button.disabled:
		return

	back_button.disabled = true
	var accepted: bool = false
	if NavigationManager.can_go_back():
		accepted = NavigationManager.go_back()
	else:
		accepted = NavigationManager.navigate_to_root(NavigationManager.SCREEN_CATEGORIES)

	if not accepted:
		back_button.disabled = false
		_show_status("We couldn't go back. Please try again.")


func _apply_visual_style() -> void:
	UI_STYLE.apply_secondary_button(back_button)
	$Background.color = UI_STYLE.BACKGROUND
	$MainMargin/MainLayout/TitleContainer/Title.add_theme_color_override(
		"font_color", UI_STYLE.TEXT_PRIMARY
	)
	category_name_label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	status_label.add_theme_color_override("font_color", UI_STYLE.ERROR_TEXT)


func _build_filter() -> void:
	difficulty_filter = OptionButton.new()
	difficulty_filter.name = "DifficultyFilter"
	difficulty_filter.custom_minimum_size = Vector2(300, 96)
	difficulty_filter.add_theme_font_size_override("font_size", 28)
	difficulty_filter.tooltip_text = "Filter levels by difficulty"
	difficulty_filter.accessibility_name = difficulty_filter.tooltip_text
	UI_STYLE.apply_secondary_button(difficulty_filter)
	difficulty_filter.add_item("All difficulties")
	difficulty_filter.set_item_metadata(0, "")
	for id in DIFFICULTY.profiles:
		if DIFFICULTY.profiles[id] is Dictionary:
			difficulty_filter.add_item(str(DIFFICULTY.profiles[id].get("label", str(id).capitalize())))
			difficulty_filter.set_item_metadata(difficulty_filter.item_count - 1, str(id))
	difficulty_filter.add_item("Classic")
	difficulty_filter.set_item_metadata(difficulty_filter.item_count - 1, "classic")
	difficulty_filter.get_popup().add_theme_font_size_override("font_size", 30)
	back_button.get_parent().add_child(difficulty_filter)
	difficulty_filter.item_selected.connect(func(index: int):
		if not _is_starting_game:
			filter_id = str(difficulty_filter.get_item_metadata(index))
			populate_levels()
	)
