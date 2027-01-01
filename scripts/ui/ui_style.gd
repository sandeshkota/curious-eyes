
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


# Dark mode translates the existing warm light palette into muted dark green
# and charcoal. Original styles are retained per instance so switching back
# restores exactly the previous light-mode styles. Textures and gameplay
# sprites are never recolored.
const DARK_PALETTE := {
	"f5f1e8": "#202824", "fffcf4": "#303A34", "fffdf6": "#39463E",
	"faf6ed": "#303A34", "e5dccb": "#354039", "e9dfc8": "#39473E",
	"f0e7d4": "#45554A", "d8cbae": "#2B3730", "e5e0d5": "#343D38",
	"eee9df": "#414D44", "d8d1c3": "#28342D", "ded9cf": "#343D38",
	"e9e4d9": "#424B42", "e4ded2": "#46544B", "ded6c6": "#46544B",
	"dce9c9": "#364B39", "d2c4a5": "#617163", "d8d0c2": "#536358",
	"ded7ca": "#536358", "d8cdb9": "#536358", "bfb6a7": "#617163",
	"695b48": "#B2C8AB", "51483c": "#F1F2E8", "817568": "#BCCABD",
	"938b7d": "#A0ADA1", "302821": "#FFFFFF", "4a663b": "#BED9AE",
	"a66b45": "#F0B795", "9c4d43": "#F2B6AA", "43804b": "#A5D9A6",
	"637e4b": "#B7D8A4", "57764a": "#B7D8A4", "72965d": "#47683D",
	"80a66b": "#567A49", "587849": "#35512D", "648950": "#406037",
	"567a45": "#35512D", "b5bdae": "#445048", "c5d4b9": "#648063",
	"f4dfaa": "#6B5835", "f7e7bc": "#7A6743", "e6c986": "#594729",
	"d7be80": "#AB9058", "f6e5de": "#503A36", "edd6cb": "#634640",
	"c58c7c": "#A47267"
}


static func is_dark() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var settings := tree.root.get_node_or_null("SettingsManager")
	return settings != null and settings.enabled("dark_mode")


static func dark_color(light: Color, surface: bool = false) -> Color:
	if light.a < 0.999:
		return light
	var key := light.to_html(false).to_lower()
	if DARK_PALETTE.has(key):
		return Color(DARK_PALETTE[key])
	# Uncatalogued, user-configured achievement accent fills stay recognizable
	# but are subdued on a dark background.
	if surface and light.get_luminance() > 0.55:
		return Color("#28332D").lerp(light, 0.24)
	return light


static func _flat(bg: Color, border: Color, radius: int = 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	return style


static func _base_theme(dark: bool) -> Theme:
	var skin := Theme.new()
	var text := dark_color(TEXT_PRIMARY) if dark else TEXT_PRIMARY
	var muted := dark_color(TEXT_SECONDARY) if dark else TEXT_SECONDARY
	var panel := Color("#303A34") if dark else Color("#FFFCF4")
	var border := Color("#536358") if dark else Color("#D8D0C2")
	var track := Color("#46544B") if dark else Color("#DED6C6")
	var fill := Color("#789C69") if dark else PRIMARY
	skin.set_color("font_color", "Label", text)
	skin.set_color("font_color", "PopupMenu", text)
	skin.set_color("font_hover_color", "PopupMenu", text)
	skin.set_color("font_disabled_color", "PopupMenu", muted)
	skin.set_stylebox("panel", "PopupMenu", _flat(panel, border, 16))
	skin.set_stylebox("hover", "PopupMenu", _flat(track, border))
	for bar in ["HScrollBar", "VScrollBar", "HSlider", "VSlider"]:
		var groove := _flat(track, track, 8)
		groove.set_content_margin_all(8)
		var handle := _flat(fill, fill, 10)
		handle.set_content_margin_all(10)
		for name in ["scroll", "slider"]:
			skin.set_stylebox(name, bar, groove)
		for name in ["grabber", "grabber_highlight", "grabber_pressed", "grabber_area", "grabber_area_highlight"]:
			skin.set_stylebox(name, bar, handle)
	return skin


static func apply_theme(screen: Control) -> void:
	var dark := is_dark()
	# Build a root theme only on a mode change, not during every settings refresh.
	if not screen.has_meta("_ce_theme_mode") or screen.get_meta("_ce_theme_mode") != dark:
		screen.theme = _base_theme(dark)
		screen.set_meta("_ce_theme_mode", dark)
	apply_branch(screen, dark)


static var _blank_radio_icon: ImageTexture

static func style_dropdown(button: OptionButton) -> void:
	if _blank_radio_icon == null:
		_blank_radio_icon = ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
	var popup := button.get_popup()
	for name in ["radio_checked", "radio_unchecked", "radio_checked_disabled", "radio_unchecked_disabled"]:
		popup.add_theme_icon_override(name, _blank_radio_icon)

static func apply_branch(node: Node, dark: bool) -> void:
	if node is OptionButton:
		style_dropdown(node)
	if node is Control and not node.has_meta("_ce_fixed_palette"):
		var saved: Dictionary = node.get_meta("_ce_theme_originals", {})
		if node is ColorRect and node.name == "Background":
			_apply_color_property(node, "color", node.color, saved, dark)
		for property in node.get_property_list():
			var key: String = property.name
			if key.begins_with("theme_override_colors/"):
				var item := key.get_slice("/", 1)
				if node.has_theme_color_override(item):
					_apply_color_property(node, key, node.get(key), saved, dark)
			elif key.begins_with("theme_override_styles/"):
				var item := key.get_slice("/", 1)
				if not node.has_theme_stylebox_override(item):
					continue
				var current: Variant = node.get(key)
				if not current is StyleBoxFlat:
					continue
				var original: StyleBoxFlat = current
				if saved.has(key) and saved[key][1] == current:
					original = saved[key][0]
				if dark:
					var themed := original.duplicate() as StyleBoxFlat
					themed.bg_color = dark_color(original.bg_color, true)
					themed.border_color = dark_color(original.border_color, true)
					node.set(key, themed)
					saved[key] = [original, themed]
				elif saved.has(key):
					node.set(key, original)
					saved.erase(key)
		if saved.is_empty():
			if node.has_meta("_ce_theme_originals"):
				node.remove_meta("_ce_theme_originals")
		else:
			node.set_meta("_ce_theme_originals", saved)
	for child in node.get_children():
		# Skip the art/target layers, even if they contain custom game nodes.
		if child is Node2D:
			continue
		apply_branch(child, dark)


static func _apply_color_property(node: Control, key: String, current: Color, saved: Dictionary, dark: bool) -> void:
	var original: Color = saved[key][0] if saved.has(key) and saved[key][1] == current else current
	if dark:
		var themed := dark_color(original)
		node.set(key, themed)
		saved[key] = [original, themed]
	elif saved.has(key):
		node.set(key, original)
		saved.erase(key)
