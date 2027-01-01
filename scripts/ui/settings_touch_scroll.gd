extends ScrollContainer
## A raw-touch fallback for native scroll containers whose child controls
## consume the mouse-emulated drag. Do not intercept taps or slider drags.
var gesture_finger: int = -1
var gesture_start := Vector2.ZERO
var start_scroll: int = 0
var gesture_dragging: bool = false
var _last_swipe: int = -10000
var guarded: bool = false

func _ready() -> void:
	scroll_deadzone = 18
	follow_focus = false
	mouse_filter = Control.MOUSE_FILTER_PASS

func blocks_action() -> bool:
	return gesture_dragging or Time.get_ticks_msec() - _last_swipe < 220

func release_gesture() -> void:
	if gesture_dragging:
		_last_swipe = Time.get_ticks_msec()
		propagate_notification(NOTIFICATION_SCROLL_END)
	gesture_finger = -1
	gesture_dragging = false

func _input(event: InputEvent) -> void:
	if guarded or not is_visible_in_tree():
		release_gesture()
		return
	if event is InputEventScreenTouch:
		if event.pressed and gesture_finger == -1 and get_global_rect().has_point(event.position):
			_last_swipe = -10000
			if not _over_slider(self, event.position):
				gesture_finger = event.index
				gesture_start = event.position
				start_scroll = scroll_vertical
		elif not event.pressed and event.index == gesture_finger:
			release_gesture()
	elif event is InputEventScreenDrag and event.index == gesture_finger:
		var diff: Vector2 = event.position - gesture_start
		if not gesture_dragging and absf(diff.y) >= scroll_deadzone and absf(diff.y) > absf(diff.x):
			gesture_dragging = true
			# Native controls cancel a press when their scroll owner starts dragging.
			propagate_notification(NOTIFICATION_SCROLL_BEGIN)
		if gesture_dragging:
			scroll_vertical = roundi(start_scroll - diff.y)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and gesture_dragging and event.device == InputEvent.DEVICE_ID_EMULATION:
		# The matching raw touch already adjusted the absolute scroll position.
		get_viewport().set_input_as_handled()

func _over_slider(node: Node, point: Vector2) -> bool:
	if node is Control and not node.is_visible_in_tree():
		return false
	if node is HSlider and node.get_global_rect().has_point(point):
		return true
	for child in node.get_children():
		if _over_slider(child, point):
			return true
	return false
