
extends PanelContainer

enum FoundDisplayMode {
	FADE,
	REMOVE
}

@export_group("Found Object Display")

@export var found_display_mode: FoundDisplayMode = FoundDisplayMode.FADE

@export_range(0.0, 1.0, 0.05)
var found_opacity: float = 0.20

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
var focused_id: String = ""
var _authored_order: Array[String] = []


func _ready() -> void:
	_base_minimum = custom_minimum_size
	tray_scroll.scroll_deadzone = 18
	tray_scroll.follow_focus = false
	tray_items.alignment = BoxContainer.ALIGNMENT_BEGIN


func populate(targets: Array) -> void:
	clear_items()

	for target_data in targets:
		var item = TRAY_ITEM_SCENE.instantiate()

		tray_items.add_child(item)
		item.configure(target_data)
		item.apply_comfort(_large_clues, _clearer_clues, _icon_size, _font_size)

		items[item.object_id] = item
		_authored_order.append(item.object_id)
		item.clue_pressed.connect(focus_clue)

	tray_scroll.set_deferred("scroll_horizontal", 0)


func mark_found(object_id: String) -> void:
	if not items.has(object_id):
		push_warning("Tray item not found: " + object_id)
		return

	var item = items[object_id]
	if item.is_found:
		return
	if focused_id == object_id:
		focused_id = ""

	item.set_found(
		found_display_mode == FoundDisplayMode.REMOVE,
		found_opacity,
		show_found_indicator
	)
	# Pending clues stay in authored order; completed ones accumulate at the far right.
	tray_items.move_child(item, tray_items.get_child_count() - 1)
	_keep_pending_in_view.call_deferred()


func reset_items() -> void:
	focused_id = ""
	for i in range(_authored_order.size()):
		var item = items[_authored_order[i]]
		item.reset_display()
		tray_items.move_child(item, i)

	tray_scroll.set_deferred("scroll_horizontal", 0)


func clear_items() -> void:
	for child in tray_items.get_children():
		tray_items.remove_child(child)
		child.queue_free()

	items.clear()
	_authored_order.clear()
	focused_id = ""
	mode_message = null

	
func apply_comfort(large: bool, clearer: bool, icon_size: int, font_size: int) -> void:
	_large_clues = large
	_clearer_clues = clearer
	_icon_size = clampi(icon_size, 100, 200)
	_font_size = clampi(font_size, 24, 40)
	# Keep one scrolling row, with enough height to fit enlarged thumbnails.
	custom_minimum_size = Vector2(_base_minimum.x, maxf(_base_minimum.y, _icon_size + ceilf(_font_size * 1.45) + 64))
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
		if not memorizing and not focused_id.is_empty():
			_clear_focus()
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


func _clear_focus() -> void:
	if items.has(focused_id):
		items[focused_id].set_clue_focused(false)
	focused_id = ""

func focus_clue(id: String) -> void:
	if not items.has(id) or items[id].is_found or not items[id].visible:
		return
	if id == focused_id:
		_clear_focus()
		return
	_clear_focus()
	focused_id = id
	items[id].set_clue_focused(true)
	_reveal_focused.call_deferred(id)

func _reveal_focused(id: String) -> void:
	if id == focused_id and items.has(id) and items[id].visible:
		tray_scroll.ensure_control_visible(items[id])

func _keep_pending_in_view() -> void:
	if gameplay_mode in ["memory", "sequential"]:
		return
	var end := 0.0
	for item in items.values():
		if not item.is_found and item.visible:
			end = maxf(end, item.position.x + item.size.x)
	if end > 0:
		tray_scroll.scroll_horizontal = mini(tray_scroll.scroll_horizontal, maxi(0, ceili(end - tray_scroll.size.x)))
