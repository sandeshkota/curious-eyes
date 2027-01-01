extends Control
const SCHEDULER = preload("res://scripts/ui/preview_scheduler.gd")

signal level_selected(category_id: String, level_id: String)

const LEVEL_PREVIEW = preload("res://scripts/ui/level_preview.gd")
const LEVEL_CARD_SCENE = preload("res://scenes/components/level_card.tscn")
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")

# Leave empty to preview the first enabled category when running this scene alone.
@export var category_id: String = ""

var _is_starting_game: bool = false
var preview_scheduler: Node

@onready var back_button: Button = $MainMargin/MainLayout/BackButton
@onready var category_name_label: Label = $MainMargin/MainLayout/TitleContainer/CategoryName
@onready var level_scroll: ScrollContainer = $MainMargin/MainLayout/LevelScroll
@onready var level_list: VBoxContainer = $MainMargin/MainLayout/LevelScroll/LevelList
@onready var status_label: Label = $MainMargin/MainLayout/StatusLabel


func _ready() -> void:
	var mode_selector = preload("res://scripts/ui/mode_selector.gd").new()
	$MainMargin/MainLayout.add_child(mode_selector)
	$MainMargin/MainLayout.move_child(mode_selector, $MainMargin/MainLayout/LevelScroll.get_index())
	mode_selector.mode_changed.connect(populate_levels)
	SAFE_LAYOUT.bind(self, $MainMargin)
	_apply_visual_style()
	back_button.pressed.connect(_on_back_pressed)
	# Context must already be set before the destination scene enters the tree.
	# Preserve the exported category ID for direct F6 preview when no context exists.
	var browsed_category_id: String = NavigationManager.get_level_category_id()
	if not browsed_category_id.is_empty():
		category_id = browsed_category_id
	preview_scheduler = SCHEDULER.new()
	add_child(preview_scheduler)
	populate_levels()
	UI_STYLE.apply_theme(self)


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

	var unlocked := ProgressManager.unlocked_levels(category_id)
	for index in range(levels.size()):
		var entry: Dictionary = levels[index]
		var level_id: String = str(entry.get("id", ""))
		var path: String = str(entry.get("path", ""))
		var metadata: Dictionary = _read_level_metadata(path, level_id)
		var card = LEVEL_CARD_SCENE.instantiate()
		card.preview_scheduler = preview_scheduler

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
			var session: Dictionary = metadata["session"]
			if not session.is_empty():
				card.set_unfinished(session["found"].size(), int(metadata["target_count"]))
		card.set_progress(not bool(unlocked.get(level_id, false)), ProgressManager.mode_completed(level_id, SettingsManager.gameplay_mode))
		card.level_selected.connect(_on_level_selected)
		level_list.add_child(card)

	UI_STYLE.apply_theme(self)
	print("Levels displayed: ", category_id, " / ", level_list.get_child_count())


# Read display metadata only; full gameplay validation remains in LevelLoader.
func _read_level_metadata(path: String, expected_id: String) -> Dictionary:
	return LEVEL_PREVIEW.read(path, expected_id)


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
