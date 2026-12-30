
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


func populate(targets: Array) -> void:
	clear_items()

	for target_data in targets:
		var item = TRAY_ITEM_SCENE.instantiate()

		tray_items.add_child(item)
		item.configure(target_data)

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
