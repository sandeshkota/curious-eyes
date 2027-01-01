
extends PanelContainer

enum FoundDisplayMode {
	FADE,
	REMOVE
}

@export_group("Found Object Display")

@export var found_display_mode: FoundDisplayMode = FoundDisplayMode.FADE

@export_range(0.0, 1.0, 0.05)
var found_opacity: float = 0.45

@export var show_found_indicator: bool = true


const TRAY_ITEM_SCENE = preload(
	"res://scenes/components/target_tray_item.tscn"
)

@onready var tray_items: HBoxContainer = $TrayScroll/TrayItems
@onready var tray_scroll: ScrollContainer = $TrayScroll

var items: Dictionary = {}
var gameplay_mode: String = "classic"
var mode_message: Label
var _base_minimum: Vector2
var _large_clues: bool = false
var _clearer_clues: bool = false
var _icon_size: int = 152
var _font_size: int = 30


func _ready() -> void:
	_base_minimum = custom_minimum_size


func populate(targets: Array) -> void:
	clear_items()

	for target_data in targets:
		var item = TRAY_ITEM_SCENE.instantiate()

		tray_items.add_child(item)
		item.configure(target_data)
		item.apply_comfort(_large_clues, _clearer_clues, _icon_size, _font_size)

		items[item.object_id] = item

	tray_scroll.set_deferred("scroll_horizontal", 0)


func mark_found(object_id: String) -> void:
	if not items.has(object_id):
		push_warning("Tray item not found: " + object_id)
		return

	var item = items[object_id]

	item.set_found(
		found_display_mode == FoundDisplayMode.REMOVE,
		found_opacity,
		show_found_indicator
	)


func reset_items() -> void:
	for item in items.values():
		item.reset_display()

	tray_scroll.set_deferred("scroll_horizontal", 0)


func clear_items() -> void:
	for child in tray_items.get_children():
		tray_items.remove_child(child)
		child.queue_free()

	items.clear()
	mode_message = null

	
func apply_comfort(large: bool, clearer: bool, icon_size: int, font_size: int) -> void:
	_large_clues = large
	_clearer_clues = clearer
	_icon_size = clampi(icon_size, 120, 200)
	_font_size = clampi(font_size, 24, 40)
	# Keep one scrolling row, with enough height to fit enlarged thumbnails.
	custom_minimum_size = Vector2(_base_minimum.x, maxf(_base_minimum.y, _icon_size + _font_size + 76)) if large else _base_minimum
	for item in items.values():
		if is_instance_valid(item):
			item.apply_comfort(large, clearer, _icon_size, _font_size)

func configure_mode(mode: String, targets: Array) -> void:
	gameplay_mode = mode
	for data in targets:
		if items.has(data["id"]):
			items[data["id"]].configure_mode(mode, data)
	if mode == "memory":
		mode_message = Label.new()
		mode_message.text = "Clues hidden — trust your memory!"
		mode_message.add_theme_font_size_override("font_size", 32)
		mode_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mode_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mode_message.hide()
		tray_items.add_child(mode_message)

func update_mode_clues(next: String, memorizing: bool) -> void:
	if gameplay_mode == "memory":
		for item in items.values():
			item.visible = memorizing
		if is_instance_valid(mode_message):
			mode_message.visible = not memorizing
	elif gameplay_mode == "sequential":
		for id in items:
			items[id].visible = id == next
		tray_scroll.set_deferred("scroll_horizontal", 0)

func refresh_mode_contrast() -> void:
	if gameplay_mode == "silhouette":
		for item in items.values():
			item.refresh_silhouette_contrast()
