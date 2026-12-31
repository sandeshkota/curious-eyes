
extends Control

signal retry_requested

const ERROR_ICON = preload(
	"res://assets/ui/icons/level_error.svg"
)

@onready var panel: PanelContainer = \
	$CenterContainer/ErrorPanel

@onready var content: VBoxContainer = \
	$CenterContainer/ErrorPanel/Content

@onready var error_icon: TextureRect = \
	$CenterContainer/ErrorPanel/Content/ErrorIcon

@onready var title_label: Label = \
	$CenterContainer/ErrorPanel/Content/Title

@onready var message_label: Label = \
	$CenterContainer/ErrorPanel/Content/Message

@onready var retry_button: Button = \
	$CenterContainer/ErrorPanel/Content/RetryButton



func _ready() -> void:

	set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	$DimBackground.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	$CenterContainer.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	$CenterContainer.use_top_left = false

	_configure_style()

	retry_button.pressed.connect(
		_on_retry_pressed
	)

	reset_overlay()



func _configure_style() -> void:

	# Panel.

	var panel_style := StyleBoxFlat.new()

	panel_style.bg_color = Color("#FAF6ED")
	panel_style.set_corner_radius_all(28)

	panel_style.content_margin_left = 40
	panel_style.content_margin_right = 40
	panel_style.content_margin_top = 32
	panel_style.content_margin_bottom = 32

	panel_style.shadow_color = Color(0, 0, 0, 0.18)
	panel_style.shadow_size = 12
	panel_style.shadow_offset = Vector2(0, 6)

	panel.add_theme_stylebox_override(
		"panel",
		panel_style
	)

	content.add_theme_constant_override(
		"separation",
		16
	)

	# Icon.

	error_icon.texture = ERROR_ICON

	# Title.

	title_label.text = "Oops! Something went wrong!"

	title_label.horizontal_alignment = \
		HORIZONTAL_ALIGNMENT_CENTER

	title_label.autowrap_mode = \
		TextServer.AUTOWRAP_WORD_SMART

	title_label.add_theme_font_size_override(
		"font_size",
		38
	)

	title_label.add_theme_color_override(
		"font_color",
		Color("#51483C")
	)

	# Message.

	message_label.horizontal_alignment = \
		HORIZONTAL_ALIGNMENT_CENTER

	message_label.autowrap_mode = \
		TextServer.AUTOWRAP_WORD_SMART

	message_label.add_theme_font_size_override(
		"font_size",
		26
	)

	message_label.add_theme_color_override(
		"font_color",
		Color("#817568")
	)

	# Retry button.

	retry_button.text = "Try Again"
	retry_button.focus_mode = Control.FOCUS_NONE

	retry_button.add_theme_font_size_override(
		"font_size",
		28
	)

	retry_button.add_theme_color_override(
		"font_color",
		Color.WHITE
	)

	retry_button.add_theme_stylebox_override(
		"normal",
		_create_button_style(Color("#72965D"))
	)

	retry_button.add_theme_stylebox_override(
		"hover",
		_create_button_style(Color("#648950"))
	)

	retry_button.add_theme_stylebox_override(
		"pressed",
		_create_button_style(Color("#567A45"))
	)

	retry_button.add_theme_stylebox_override(
		"disabled",
		_create_button_style(Color("#B5BDAE"))
	)


func _create_button_style(color: Color) -> StyleBoxFlat:

	var style := StyleBoxFlat.new()

	style.bg_color = color
	style.set_corner_radius_all(16)

	return style


func show_error(
	message: String = "We couldn't open this adventure. Let's try again!"
) -> void:

	message_label.text = message

	retry_button.text = "Try Again"
	retry_button.disabled = false

	show()


func reset_overlay() -> void:

	hide()

	retry_button.disabled = false
	retry_button.text = "Try Again"


func _on_retry_pressed() -> void:

	retry_button.disabled = true
	retry_button.text = "Trying again..."

	retry_requested.emit()
