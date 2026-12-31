
class_name UIStyle
extends RefCounted


const BACKGROUND: Color = Color("#F5F1E8")

const PRIMARY: Color = Color("#72965D")
const PRIMARY_HOVER: Color = Color("#80A66B")
const PRIMARY_PRESSED: Color = Color("#587849")

const SECONDARY: Color = Color("#E9DFC8")
const SECONDARY_HOVER: Color = Color("#F0E7D4")
const SECONDARY_PRESSED: Color = Color("#D8CBAE")

const TEXT_PRIMARY: Color = Color("#51483C")
const TEXT_SECONDARY: Color = Color("#817568")

const DISABLED_BACKGROUND: Color = Color("#E5E0D5")
const DISABLED_TEXT: Color = Color("#938B7D")

const ERROR_TEXT: Color = Color("#A66B45")


static func create_button_style(
	background_color: Color,
	border_color: Color,
	corner_radius: int = 28,
	shadow_enabled: bool = false
) -> StyleBoxFlat:

	var style := StyleBoxFlat.new()

	style.bg_color = background_color

	style.border_color = border_color

	style.set_border_width_all(2)

	style.set_corner_radius_all(corner_radius)

	style.content_margin_left = 32.0
	style.content_margin_right = 32.0
	style.content_margin_top = 16.0
	style.content_margin_bottom = 16.0

	style.anti_aliasing = true

	if shadow_enabled:

		style.shadow_color = Color(
			0.0, 0.0, 0.0, 0.16
		)

		style.shadow_size = 6

		style.shadow_offset = Vector2(0, 5)

	return style


static func create_focus_style() -> StyleBoxFlat:

	var style := StyleBoxFlat.new()

	style.draw_center = false

	style.border_color = Color("#51483C")

	style.set_border_width_all(4)

	style.set_corner_radius_all(28)

	return style


static func apply_primary_button(
	button: Button
) -> void:

	button.add_theme_stylebox_override(
		"normal",
		create_button_style(
			PRIMARY,
			PRIMARY_PRESSED,
			28,
			true
		)
	)

	button.add_theme_stylebox_override(
		"hover",
		create_button_style(
			PRIMARY_HOVER,
			PRIMARY_PRESSED,
			28,
			true
		)
	)

	button.add_theme_stylebox_override(
		"pressed",
		create_button_style(
			PRIMARY_PRESSED,
			PRIMARY_PRESSED
		)
	)

	_apply_common_button_styles(
		button,
		Color.WHITE
	)


static func apply_secondary_button(
	button: Button
) -> void:

	button.add_theme_stylebox_override(
		"normal",
		create_button_style(
			SECONDARY,
			Color("#D2C4A5"),
			28,
			true
		)
	)

	button.add_theme_stylebox_override(
		"hover",
		create_button_style(
			SECONDARY_HOVER,
			Color("#D2C4A5"),
			28,
			true
		)
	)

	button.add_theme_stylebox_override(
		"pressed",
		create_button_style(
			SECONDARY_PRESSED,
			Color("#D2C4A5")
		)
	)

	_apply_common_button_styles(
		button,
		TEXT_PRIMARY
	)


static func _apply_common_button_styles(
	button: Button,
	font_color: Color
) -> void:

	button.add_theme_stylebox_override(
		"disabled",
		create_button_style(
			DISABLED_BACKGROUND,
			Color("#D8D0C2")
		)
	)

	button.add_theme_stylebox_override(
		"focus",
		create_focus_style()
	)

	button.add_theme_color_override(
		"font_color",
		font_color
	)

	button.add_theme_color_override(
		"font_hover_color",
		font_color
	)

	button.add_theme_color_override(
		"font_pressed_color",
		font_color
	)

	button.add_theme_color_override(
		"font_focus_color",
		font_color
	)

	button.add_theme_color_override(
		"font_hover_pressed_color",
		font_color
	)

	button.add_theme_color_override(
		"font_disabled_color",
		DISABLED_TEXT
	)

	button.mouse_default_cursor_shape = \
		Control.CURSOR_POINTING_HAND
