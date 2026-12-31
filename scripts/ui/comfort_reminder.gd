extends PanelContainer
## Optional, non-modal reminder. Time accrues only during foreground gameplay.
## No score, level completion, pause, or forced break is affected.
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")

var enabled: bool = false
var interval_seconds: float = 900.0
var elapsed_seconds: float = 0.0
var dismiss_button: Button


func _ready() -> void:
	var style := UI_STYLE.create_button_style(Color("#FFFCF4"), Color("#DED7CA"), 20)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 24
	style.content_margin_right = 24
	add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	add_child(row)
	var message := Label.new()
	message.text = "Enjoying the search? Take a short break whenever you like."
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.add_theme_font_size_override("font_size", 30)
	message.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	row.add_child(message)
	dismiss_button = Button.new()
	dismiss_button.text = "Dismiss"
	dismiss_button.custom_minimum_size = Vector2(180, 88)
	dismiss_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dismiss_button.add_theme_font_size_override("font_size", 28)
	UI_STYLE.apply_secondary_button(dismiss_button)
	row.add_child(dismiss_button)
	dismiss_button.pressed.connect(dismiss)
	hide()


func configure(active: bool, seconds: float) -> void:
	interval_seconds = clampf(seconds, 60.0, 3600.0) if is_finite(seconds) else 900.0
	if enabled != active:
		elapsed_seconds = 0.0
		dismiss()
	enabled = active


func advance(delta: float, playing: bool, gesture_active: bool) -> void:
	if not enabled or not playing or visible or not is_finite(delta):
		return
	elapsed_seconds = minf(interval_seconds, elapsed_seconds + maxf(delta, 0.0))
	# Do not shift the layout underneath a pressed finger or mouse gesture.
	if elapsed_seconds >= interval_seconds and not gesture_active:
		elapsed_seconds = 0.0
		show()


func dismiss() -> void:
	hide()
