
extends PanelContainer

@onready var content: VBoxContainer = $Content
@onready var icon_container: Control = $Content/IconContainer
@onready var object_icon: TextureRect = $Content/IconContainer/ObjectIcon
@onready var object_name: Label = $Content/ObjectName
@onready var found_indicator: TextureRect = $Content/IconContainer/FoundIndicator

var object_id: String = ""
var is_found: bool = false


func _ready() -> void:
	_configure_layout()
	reset_display()


func _configure_layout() -> void:
	# Ensure the image appears before the name.
	content.move_child(icon_container, 0)

	# Reserve space for the thumbnail.
	icon_container.custom_minimum_size = Vector2(100, 100)
	icon_container.size_flags_horizontal = Control.SIZE_FILL
	icon_container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Make the image fill the icon container.
	object_icon.custom_minimum_size = Vector2.ZERO
	object_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	object_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	object_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE

	object_icon.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	
	# Overlay the checkmark on the image.
	found_indicator.texture = preload(
		"res://assets/ui/icons/checkmark.svg"
	)

	found_indicator.custom_minimum_size = Vector2.ZERO
	found_indicator.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	found_indicator.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	found_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE

	found_indicator.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	# Keep the checkmark slightly smaller than the image.
	found_indicator.offset_left = 18
	found_indicator.offset_top = 18
	found_indicator.offset_right = -18
	found_indicator.offset_bottom = -18

	found_indicator.z_index = 1
	found_indicator.show()

	# Centre the object name.
	object_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	object_name.mouse_filter = Control.MOUSE_FILTER_IGNORE


func configure(data: Dictionary) -> void:
	object_id = str(data["id"])
	object_name.text = str(data.get("name", object_id))

	var sprite_data: Dictionary = data.get("sprite", {})
	var texture_path := str(sprite_data.get("path", ""))

	object_icon.texture = null

	if not texture_path.is_empty():
		if ResourceLoader.exists(texture_path):
			object_icon.texture = ResourceLoader.load(
				texture_path
			) as Texture2D
		else:
			push_warning("Tray sprite not found: " + texture_path)

	reset_display()


func set_found(
	remove_item: bool,
	found_opacity: float,
	show_indicator: bool
) -> void:
	is_found = true

	if remove_item:
		hide()
		return

	show()

	var opacity := clampf(found_opacity, 0.0, 1.0)

	object_icon.modulate = Color(
		1.0, 1.0, 1.0, opacity
	)

	object_name.modulate.a = opacity

	if show_indicator:
		found_indicator.modulate = Color.WHITE
	else:
		found_indicator.modulate.a = 0.0


func reset_display() -> void:
	is_found = false

	show()

	object_icon.modulate = Color.WHITE
	object_name.modulate = Color.WHITE
	found_indicator.modulate = Color(1.0, 1.0, 1.0, 0.0)
