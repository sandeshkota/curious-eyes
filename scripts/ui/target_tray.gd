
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
const DISCOVERY = preload("res://resources/discovery_config.tres")
var reduced_motion := false
var active_discovery_id := ""
var _discovery_tween: Tween
var _discovery_generation := 0
var _mode_next := ""
var _mode_memorizing := false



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


# Restore paths and direct setup calls remain instantaneous. The live game
# opts into the presentation. A second rapid discovery settles the previous
# cue, rather than allowing competing scrolls or a long queue of animations.
func mark_found(object_id: String, animate: bool = false) -> void:
	if not items.has(object_id):
		push_warning("Tray item not found: " + object_id)
		return
	var item = items[object_id]
	if item.is_found:
		return
	settle_discovery()
	_clear_focus()
	var animate_item: bool = animate and DISCOVERY.enabled and DISCOVERY.tray_animation and not reduced_motion and item.visible and gameplay_mode != "memory" and DISCOVERY.tray_seconds() > 0.0
	if not animate_item:
		_finalize_found(object_id)
		return
	active_discovery_id = object_id
	item.begin_discovery()
	_discovery_generation += 1
	_animate_discovery.call_deferred(object_id, _discovery_generation)


func _animate_discovery(id: String, generation: int) -> void:
	if not is_inside_tree() or generation != _discovery_generation or id != active_discovery_id:
		return
	# Allow a previously focused card to settle to its normal size first.
	await get_tree().process_frame
	if not is_inside_tree() or generation != _discovery_generation or id != active_discovery_id or not items.has(id):
		return
	var item = items[id]
	if not is_instance_valid(item):
		return
	if DISCOVERY.tray_auto_reveal and item.visible:
		tray_scroll.ensure_control_visible(item)
	var seconds := maxf(0.0, float(DISCOVERY.checkmark_seconds))
	var opacity := clampf(found_opacity, 0.0, 1.0)
	_discovery_tween = create_tween()
	_discovery_tween.set_parallel(true)
	_discovery_tween.tween_property(item.object_icon, "modulate:a", opacity, seconds)
	_discovery_tween.tween_property(item.object_name, "modulate:a", opacity, seconds)
	if show_found_indicator:
		_discovery_tween.tween_property(item.found_indicator, "modulate:a", 1.0, seconds)
		_discovery_tween.tween_property(item.found_indicator, "scale", Vector2.ONE, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_discovery_tween.chain().tween_interval(maxf(0.0, float(DISCOVERY.checkmark_hold)))
	_discovery_tween.finished.connect(func():
		if generation == _discovery_generation and id == active_discovery_id:
			_discovery_tween = null
			active_discovery_id = ""
			_finalize_found(id)
	)


func _finalize_found(id: String) -> void:
	if not items.has(id):
		return
	var item = items[id]
	item.set_found(found_display_mode == FoundDisplayMode.REMOVE, found_opacity, show_found_indicator)
	# Only move after the cue has finished. Never programmatically scroll
	# after reordering; normal scrollbar clamping on a shorter row is OK.
	tray_items.move_child(item, tray_items.get_child_count() - 1)
	if gameplay_mode == "memory":
		item.visible = _mode_memorizing
	elif gameplay_mode == "sequential":
		item.visible = id == _mode_next


func settle_discovery() -> void:
	_discovery_generation += 1
	if _discovery_tween != null and _discovery_tween.is_valid():
		_discovery_tween.kill()
	_discovery_tween = null
	var id := active_discovery_id
	active_discovery_id = ""
	if not id.is_empty():
		_finalize_found(id)


func set_reduced_motion(value: bool) -> void:
	reduced_motion = value
	if value:
		settle_discovery()


func reset_items() -> void:
	settle_discovery()
	focused_id = ""
	for i in range(_authored_order.size()):
		var item = items[_authored_order[i]]
		item.reset_display()
		tray_items.move_child(item, i)

	tray_scroll.set_deferred("scroll_horizontal", 0)


func clear_items() -> void:
	settle_discovery()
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
	_mode_next = next
	_mode_memorizing = memorizing
	if gameplay_mode == "memory":
		if not memorizing and not focused_id.is_empty():
			_clear_focus()
		for item in items.values():
			item.visible = memorizing
		if is_instance_valid(mode_message):
			mode_message.visible = not memorizing
	elif gameplay_mode == "sequential":
		for id in items:
			items[id].visible = id == next or id == active_discovery_id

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

