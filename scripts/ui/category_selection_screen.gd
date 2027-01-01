extends Control
const SCHEDULER = preload("res://scripts/ui/preview_scheduler.gd")
const METRICS = preload("res://scripts/core/performance_metrics.gd")

signal category_selected(category_id: String)
signal level_selected(category_id: String, level_id: String)
var _launch_pending := false
var preview_scheduler: Node
var code_button: Button
var code_popup: Control
var code_entry: LineEdit
var code_status: Label
const MODAL_CARD = preload("res://scripts/ui/modal_card.gd")

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const CATEGORY_CARD_SCENE = preload("res://scenes/components/category_card.tscn")

@onready var back_button: Button = $MainMargin/MainLayout/BackButton
@onready var category_list: VBoxContainer = $MainMargin/MainLayout/CategoryScroll/CategoryList
@onready var status_label: Label = $MainMargin/MainLayout/StatusLabel


func _ready() -> void:
	var mode_selector = preload("res://scripts/ui/mode_selector.gd").new()
	$MainMargin/MainLayout.add_child(mode_selector)
	$MainMargin/MainLayout.move_child(mode_selector, $MainMargin/MainLayout/CategoryScroll.get_index())
	mode_selector.mode_changed.connect(populate_categories)
	SAFE_LAYOUT.bind(self, $MainMargin)
	_apply_visual_style()
	_build_code_entry()
	$MainMargin/MainLayout/TitleContainer/Subtitle.hide()
	back_button.pressed.connect(_on_back_pressed)
	preview_scheduler = SCHEDULER.new()
	add_child(preview_scheduler)
	populate_categories()
	UI_STYLE.apply_theme(self)


func populate_categories() -> void:
	var timing := METRICS.begin()
	_clear_categories()
	status_label.text = ""
	status_label.hide()

	if not LevelManager.is_registry_loaded():
		LevelManager.load_registry()

	if not LevelManager.is_registry_loaded():
		_show_status("We couldn't open the worlds. Please try again.")
		return

	var categories: Array[Dictionary] = LevelManager.get_categories(true)
	if categories.is_empty():
		_show_status("New worlds are coming soon!")
		return

	for category in categories:
		var category_id: String = str(category.get("id", ""))
		var level_count: int = LevelManager.get_level_count(category_id, true)
		var card = CATEGORY_CARD_SCENE.instantiate()
		card._inline = true
		card.preview_scheduler = preview_scheduler
		card.completed_count = ProgressManager.mode_completed_count(category_id, SettingsManager.gameplay_mode)
		card.trophy_earned = ProgressManager.has_world_trophy(category_id)
		card.configure(category, level_count)
		card.category_selected.connect(_on_category_selected)
		card.level_selected.connect(_on_level_selected)
		category_list.add_child(card)
		card.show_levels(LevelManager.get_levels(category_id, true))
	UI_STYLE.apply_theme(self)
	METRICS.record("world_cards", timing)


func _clear_categories() -> void:
	for child in category_list.get_children():
		category_list.remove_child(child)
		child.queue_free()


func _show_status(message: String) -> void:
	status_label.text = message
	status_label.show()


func _on_category_selected(category_id: String) -> void:
	if NavigationManager.is_navigating() or back_button.disabled:
		return

	var category: Dictionary = LevelManager.get_category(category_id)
	if not LevelManager.is_category_available(category):
		return
	if LevelManager.get_level_count(category_id, true) == 0:
		return

	status_label.hide()
	print("Category selected: ", category_id)
	category_selected.emit(category_id)

	if not NavigationManager.navigate_to_levels(category_id):
		_show_status("We couldn't open this world. Please try again.")


func _on_back_pressed() -> void:
	if NavigationManager.is_navigating() or back_button.disabled:
		return

	back_button.disabled = true
	var accepted: bool = false
	if NavigationManager.can_go_back():
		accepted = NavigationManager.go_back()
	else:
		accepted = NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)

	if not accepted:
		back_button.disabled = false
		_show_status("We couldn't go back. Please try again.")


func _apply_visual_style() -> void:
	UI_STYLE.apply_secondary_button(back_button)
	$Background.color = UI_STYLE.BACKGROUND
	$MainMargin/MainLayout/TitleContainer/Title.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	$MainMargin/MainLayout/TitleContainer/Subtitle.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	status_label.add_theme_color_override("font_color", UI_STYLE.ERROR_TEXT)


func _on_level_selected(category_id: String, level_id: String) -> void:
	if _launch_pending or NavigationManager.is_navigating() or back_button.disabled:
		return
	if not ProgressManager.is_unlocked(category_id, level_id):
		_show_status("Complete the previous level first.")
		return
	_launch_pending = true
	back_button.disabled = true
	status_label.hide()
	if not LevelManager.select_level(category_id, level_id):
		_launch_pending = false
		back_button.disabled = false
		_show_status("This level is not available.")
		return
	level_selected.emit(category_id, level_id)
	if not NavigationManager.navigate_to(NavigationManager.SCREEN_GAME):
		_launch_pending = false
		back_button.disabled = false
		_show_status("We couldn't open this level. Please try again.")

func _build_code_entry() -> void:
	code_button = Button.new()
	code_button.name = "EnterWorldCode"
	code_button.text = "Enter world code"
	code_button.custom_minimum_size.y = 92
	code_button.add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(code_button)
	var layout := $MainMargin/MainLayout
	layout.add_child(code_button)
	layout.move_child(code_button, $MainMargin/MainLayout/CategoryScroll.get_index())
	code_popup = MODAL_CARD.new()
	add_child(code_popup)
	code_popup.title_label.text = "Unlock a world"
	code_popup.action_button.text = "Unlock"
	code_entry = LineEdit.new()
	code_entry.placeholder_text = "World code"
	code_entry.max_length = 64
	code_entry.custom_minimum_size.y = 100
	code_entry.add_theme_font_size_override("font_size", 36)
	code_popup.add_content(code_entry)
	code_status = Label.new()
	code_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	code_status.add_theme_font_size_override("font_size", 28)
	code_status.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	code_popup.add_content(code_status)
	code_button.pressed.connect(func():
		if NavigationManager.is_navigating() or _launch_pending:
			return
		code_entry.clear()
		code_status.text = ""
		code_popup.show_card()
		code_entry.grab_focus()
	)
	code_entry.text_submitted.connect(func(_text): _redeem_code())
	code_popup.action_button.pressed.connect(_redeem_code)
	code_popup.dismissed.connect(func(): code_button.grab_focus())

func _redeem_code() -> void:
	if not code_popup.visible:
		return
	var result := LevelManager.redeem_world_code(code_entry.text)
	if result.get("ok", false):
		code_entry.release_focus()
		code_popup.dismiss()
		populate_categories()
		_show_status(str(result["message"]))
	else:
		code_status.text = str(result["message"])

func handle_system_back() -> void:
	if code_popup.visible:
		code_entry.release_focus()
		code_popup.dismiss()
	else:
		_on_back_pressed()
