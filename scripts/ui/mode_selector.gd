extends VBoxContainer

signal mode_changed
const MODES = preload("res://resources/gameplay_modes.tres")
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
var picker: OptionButton
var description: Label
var ids: Array[String] = []

func _ready() -> void:
	name = "ModeSelector"
	add_theme_constant_override("separation", 4)
	picker = OptionButton.new()
	picker.name = "ModePicker"
	picker.accessibility_name = "Game mode"
	picker.custom_minimum_size.y = 76
	picker.add_theme_font_size_override("font_size", 30)
	picker.get_popup().add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(picker)
	add_child(picker)
	description = Label.new()
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_size_override("font_size", 24)
	add_child(description)
	ids = MODES.available_ids()
	for id in ids:
		picker.add_item("Mode: " + str(MODES.rules(id)["label"]))
	picker.item_selected.connect(_select_mode)
	_refresh()
	visible = ids.size() > 1 or ids[0] != "classic"

func _refresh() -> void:
	var mode: String = MODES.selected(SettingsManager.gameplay_mode)
	picker.select(ids.find(mode))
	description.text = str(MODES.rules(mode)["description"])
	picker.tooltip_text = description.text

func _select_mode(index: int) -> void:
	if index < 0 or index >= ids.size():
		return
	if SettingsManager.set_gameplay_mode(ids[index]):
		_refresh()
		mode_changed.emit()
	else:
		_refresh()
		description.text = "Couldn't save mode. Please try again."
