extends Control
signal dismissed
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
var body: VBoxContainer
var title_label: Label
var cancel_button: Button
var action_button: Button

func _ready() -> void:
	name = "ModalCard"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 150
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var style := UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#D8D0BD"), 28)
	style.set_content_margin_all(32)
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size.x = minf(800, maxf(400, get_viewport_rect().size.x - 96))
	center.add_child(panel)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 20)
	panel.add_child(body)
	title_label = Label.new()
	title_label.add_theme_font_size_override("font_size", 44)
	title_label.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(title_label)
	cancel_button = Button.new()
	cancel_button.text = "Cancel"
	cancel_button.custom_minimum_size.y = 96
	cancel_button.add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(cancel_button)
	action_button = Button.new()
	action_button.custom_minimum_size.y = 96
	action_button.add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_primary_button(action_button)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	body.add_child(buttons)
	for btn in [cancel_button, action_button]:
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(btn)
	cancel_button.pressed.connect(dismiss)
	hide()

func add_content(control: Control) -> void:
	body.add_child(control)
	body.move_child(control, body.get_child_count() - 2)

func show_card() -> void:
	UI_STYLE.apply_branch(self, UI_STYLE.is_dark())
	show()
	cancel_button.grab_focus()

func dismiss() -> void:
	hide()
	dismissed.emit()
