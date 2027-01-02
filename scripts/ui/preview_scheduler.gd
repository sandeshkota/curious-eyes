extends Node
## One scheduler per browsing screen. Only clipped, visible tiles request art.
## Scroll and layout changes wake the scheduler; it sleeps when work is done.
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const CONFIG = preload("res://resources/performance_config.tres")

var _items: Dictionary = {}
var _watched: Dictionary = {}
var _lifecycle: Node

func _ready() -> void:
	add_to_group("ce_preview_schedulers")
	_lifecycle = get_node_or_null("/root/NavigationManager/AppLifecycle")
	if is_instance_valid(_lifecycle):
		_lifecycle.activity_changed.connect(_on_activity_changed)
	get_viewport().size_changed.connect(wake)
	set_process(false)

func watch(owner: Control, image: TextureRect, source: String, placeholder: Label = null) -> void:
	if source.is_empty():
		return
	var id := owner.get_instance_id()
	_items[id] = {"owner": weakref(owner), "image": weakref(image), "placeholder": weakref(placeholder) if placeholder != null else null, "source": source, "attempted": false}
	var node: Node = owner
	while node != null:
		if node is Control and not _watched.has(node.get_instance_id()):
			_watched[node.get_instance_id()] = weakref(node)
			node.item_rect_changed.connect(wake)
			node.visibility_changed.connect(wake)
			if node is ScrollContainer:
				node.get_h_scroll_bar().value_changed.connect(_on_scroll)
				node.get_v_scroll_bar().value_changed.connect(_on_scroll)
		node = node.get_parent()
	var exit_callback := _unwatch.bind(id)
	if not owner.tree_exiting.is_connected(exit_callback):
		owner.tree_exiting.connect(exit_callback, CONNECT_ONE_SHOT)
	wake()

func forget(owner: Control) -> void:
	_items.erase(owner.get_instance_id())

func _unwatch(id: int) -> void:
	_items.erase(id)
	# Remove stale tracking entries, with no retained references to cards.
	for key in _watched.keys():
		if _watched[key].get_ref() == null or key == id:
			_watched.erase(key)

func _on_scroll(_value: float) -> void:
	wake()

func wake() -> void:
	if not is_instance_valid(_lifecycle) or _lifecycle.is_active():
		set_process(true)


func _on_activity_changed(value: bool) -> void:
	if value:
		wake()
	else:
		set_process(false)


func trim_previews(background: bool) -> void:
	for key in _items.keys():
		var entry: Dictionary = _items[key]
		var owner := entry.owner.get_ref() as Control
		var image := entry.image.get_ref() as TextureRect
		if owner == null or image == null:
			continue
		if not background and is_near_view(owner):
			continue
		image.texture = null
		entry.attempted = false
		var placeholder := entry.placeholder.get_ref() as Label if entry.placeholder != null else null
		if placeholder != null:
			image.hide()
			placeholder.show()
	if not background:
		wake()

static func is_near_view(owner: Control, overscan: float = 0.0) -> bool:
	if not owner.is_visible_in_tree() or owner.size.x <= 0 or owner.size.y <= 0:
		return false
	var rect := owner.get_global_rect()
	var visible := owner.get_viewport_rect().grow(overscan)
	var node := owner.get_parent()
	while node != null:
		if node is Control and (node is ScrollContainer or node.clip_contents):
			visible = visible.intersection(node.get_global_rect().grow(overscan))
		node = node.get_parent()
	return visible.has_area() and visible.intersects(rect)

func _process(_delta: float) -> void:
	if is_instance_valid(_lifecycle) and not _lifecycle.is_active():
		set_process(false)
		return
	var budget := clampi(int(CONFIG.previews_per_frame), 1, 8)
	var overscan := float(clampi(int(CONFIG.preview_overscan), 0, 256))
	var pending := false
	for key in _watched.keys():
		if _watched[key].get_ref() == null:
			_watched.erase(key)
	for key in _items.keys():
		var entry: Dictionary = _items[key]
		var owner := entry.owner.get_ref() as Control
		var image := entry.image.get_ref() as TextureRect
		var placeholder: Label = entry.placeholder.get_ref() as Label if entry.placeholder != null else null
		if owner == null or image == null or not owner.is_inside_tree():
			_items.erase(key)
			continue
		if not is_near_view(owner, overscan):
			if image.texture != null:
				image.texture = null
				if placeholder != null:
					image.hide()
					placeholder.show()
			entry.attempted = false
			continue
		if image.texture != null or entry.attempted:
			continue
		if budget <= 0:
			pending = true
			continue
		budget -= 1
		entry.attempted = true
		image.texture = TEXTURES.preview(entry.source, int(CONFIG.tile_preview_edge))
		if placeholder != null:
			image.visible = image.texture != null
			placeholder.visible = image.texture == null
	# Layout changes can be deferred by Godot. Rect/scroll signals wake us.
	set_process(pending)
