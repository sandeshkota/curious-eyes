
class_name TargetInputController
extends Node

signal tap_processed(
	viewport_position: Vector2,
	selected_id: String
)

@export_group("Adaptive Touch")

@export var adaptive_touch_enabled: bool = true

@export_range(24.0, 96.0, 1.0)
var minimum_touch_target: float = 48.0

@export_range(0.0, 48.0, 1.0)
var maximum_touch_padding: float = 24.0

@export var enable_mouse_tolerance: bool = false

var play_area: Control
var target_layer: Node2D

const DECORATIONS = preload("res://scripts/core/decoration_layout.gd")
var occlusion_scene: Node2D
var foreground_masks: Array = []
var visibility_samples: Dictionary = {}

const CONFIG = preload("res://resources/game_config.tres")

var zoom_controller: RefCounted
# Temporary lifecycle blocking is orthogonal to a game's logical input
# request (memory preview, completion, pause menu, loading errors).
var _input_requested: bool = true
var lifecycle_blocked: bool = false:
	set(value):
		lifecycle_blocked = value
		if value:
			cancel_gesture()
var input_enabled: bool:
	get:
		return _input_requested and not lifecycle_blocked
	set(value):
		_input_requested = value
		if not value:
			cancel_gesture()

var _touches: Dictionary = {}
var _observed_touches: Dictionary = {}
var _touch_origin := Vector2.ZERO
var _touch_gesture := false
var _mouse_active := false
var _mouse_drag := false
var _mouse_origin := Vector2.ZERO
var _mouse_last := Vector2.ZERO


func configure(area: Control, layer: Node2D, zoom: RefCounted = null) -> void:
	play_area = area
	target_layer = layer
	zoom_controller = zoom
	cancel_gesture()


func configure_occlusion(scene: Node2D, masks: Array, samples: Dictionary) -> void:
	occlusion_scene = scene
	foreground_masks = masks
	visibility_samples = samples


func is_occluded(viewport_position: Vector2) -> bool:
	if foreground_masks.is_empty() or not is_instance_valid(occlusion_scene):
		return false
	return DECORATIONS.blocked(foreground_masks, occlusion_scene.get_global_transform_with_canvas().affine_inverse() * viewport_position)


func visible_screen_points(target: Node2D) -> PackedVector2Array:
	var row: Dictionary = visibility_samples.get(str(target.object_id), {})
	if not row.get("affected", false) or not is_instance_valid(occlusion_scene):
		return PackedVector2Array()
	var transform := get_viewport().get_final_transform() * occlusion_scene.get_global_transform_with_canvas()
	return _map_points(row["points"], transform)


func _map_points(points: PackedVector2Array, transform: Transform2D) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in points:
		result.append(transform * p)
	return result


func is_gesture_active() -> bool:
	return _mouse_active or not _touches.is_empty() or not _observed_touches.is_empty()


func cancel_gesture() -> void:
	_touches.clear()
	_observed_touches.clear()
	_touch_gesture = false
	_mouse_active = false
	_mouse_drag = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_gesture()


# Start gameplay gestures only after GUI controls have had a chance to
# consume input. Once captured, receive motion/releases even over the HUD.
func _input(event: InputEvent) -> void:
	if lifecycle_blocked:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_observed_touches[event.index] = true
		else:
			_observed_touches.erase(event.index)
	if not _ready_for_input():
		return
	if event is InputEventScreenTouch and not _touches.is_empty():
		if event.pressed or _touches.has(event.index):
			_handle_event(event)
	elif event is InputEventScreenDrag and _touches.has(event.index):
		_handle_event(event)
	elif _mouse_active and (event is InputEventMouseMotion or event is InputEventMouseButton):
		_handle_event(event)


func _unhandled_input(event: InputEvent) -> void:
	if _ready_for_input():
		_handle_event(event)


func _ready_for_input() -> bool:
	return input_enabled and is_instance_valid(play_area) and is_instance_valid(target_layer)


func _slop_exceeded(origin: Vector2, position: Vector2) -> bool:
	var transform := get_viewport().get_final_transform()
	var threshold := clampf(float(CONFIG.gesture_tap_slop_px), 4.0, 40.0)
	return (transform * origin).distance_to(transform * position) > threshold


func _handle_event(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_handle_touch(event)
	elif event is InputEventScreenDrag:
		_handle_touch_drag(event)
	elif event is InputEventMouseButton:
		if event.device != InputEvent.DEVICE_ID_EMULATION and _touches.is_empty() and _observed_touches.is_empty():
			_handle_mouse_button(event)
	elif event is InputEventMouseMotion:
		if _mouse_active and event.device != InputEvent.DEVICE_ID_EMULATION:
			_handle_mouse_drag(event.position)
	elif event is InputEventMagnifyGesture:
		if _is_inside_play_area(event.position):
			_touch_gesture = true
			_mouse_drag = true
			if zoom_controller != null and _touches.size() < 2:
				zoom_controller.zoom_by(event.factor, event.position, event.position)
			_consume()


func _handle_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		if _touches.is_empty():
			if not _is_inside_play_area(event.position):
				return
			_touch_origin = event.position
			_touch_gesture = _observed_touches.size() > 1
			_mouse_active = false
		else:
			_touch_gesture = true
		_touches[event.index] = event.position
		_consume()
		return
	if not _touches.has(event.index):
		return
	var was_tap := _touches.size() == 1 and not _touch_gesture and not event.canceled and not _slop_exceeded(_touch_origin, event.position)
	_touches.erase(event.index)
	if _touches.is_empty():
		_touch_gesture = false
	_consume()
	if was_tap and _is_inside_play_area(event.position):
		_resolve_tap(event.position, true)


func _handle_touch_drag(event: InputEventScreenDrag) -> void:
	if not _touches.has(event.index):
		return
	var last: Vector2 = _touches[event.index]
	if _touches.size() == 2:
		var indices: Array = _touches.keys()
		var other_index: int = indices[1] if indices[0] == event.index else indices[0]
		var other: Vector2 = _touches[other_index]
		var previous_distance := last.distance_to(other)
		var next_distance := event.position.distance_to(other)
		_touch_gesture = true
		if zoom_controller != null and previous_distance > 1.0 and next_distance > 1.0:
			zoom_controller.zoom_by(next_distance / previous_distance, (last + other) / 2.0, (event.position + other) / 2.0)
	elif _touches.size() == 1:
		if _slop_exceeded(_touch_origin, event.position):
			_touch_gesture = true
		if _touch_gesture and zoom_controller != null:
			zoom_controller.pan(last, event.position)
	else:
		_touch_gesture = true
	_touches[event.index] = event.position
	_consume()


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		if event.pressed and _is_inside_play_area(event.position):
			_mouse_drag = true
			if zoom_controller != null:
				var factor: float = zoom_controller.zoom_step()
				if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					factor = 1.0 / factor
				zoom_controller.zoom_by(factor, event.position, event.position)
			_consume()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		if not _is_inside_play_area(event.position):
			return
		_mouse_active = true
		_mouse_drag = false
		_mouse_origin = event.position
		_mouse_last = event.position
		_consume()
	elif _mouse_active:
		var was_tap := not _mouse_drag and not event.canceled and not _slop_exceeded(_mouse_origin, event.position)
		_mouse_active = false
		_consume()
		if was_tap and _is_inside_play_area(event.position):
			_resolve_tap(event.position, false)


func _handle_mouse_drag(position: Vector2) -> void:
	if _slop_exceeded(_mouse_origin, position):
		_mouse_drag = true
	if _mouse_drag and zoom_controller != null:
		zoom_controller.pan(_mouse_last, position)
	_mouse_last = position
	_consume()


func _consume() -> void:
	get_viewport().set_input_as_handled()


var allowed_target_id: String = ""

func _resolve_tap(tap_position: Vector2, is_touch: bool) -> void:
	if lifecycle_blocked:
		return
	var target = _find_exact_target(tap_position)
	if target == null and adaptive_touch_enabled and (is_touch or enable_mouse_tolerance):
		target = _find_adaptive_target(tap_position)
	var selected_id: String = ""
	if target != null and (not target.has_method("can_discover") or target.can_discover()) and (allowed_target_id.is_empty() or target.object_id == allowed_target_id):
		selected_id = str(target.object_id)
		target.find_object()
	tap_processed.emit(tap_position, selected_id)


func _is_inside_play_area(
	tap_position: Vector2
) -> bool:
	var local_position := (
		play_area.get_global_transform_with_canvas()
		.affine_inverse() * tap_position
	)

	return Rect2(
		Vector2.ZERO,
		play_area.size
	).has_point(local_position)


func _is_eligible_target(target: Node) -> bool:
	if not target.has_method("contains_point"):
		return false

	if target.is_found:
		return false

	if not target.hitbox_valid:
		return false

	if not target.is_visible_in_tree():
		return false

	return true


func _find_exact_target(
	tap_position: Vector2
) -> Node2D:
	if is_occluded(tap_position):
		return null
	var selected_target: Node2D = null
	var nearest_distance: float = INF

	for target in target_layer.get_children():
		if not _is_eligible_target(target):
			continue

		if not target.contains_point(tap_position):
			continue

		var target_center: Vector2 = (
			target.get_global_transform_with_canvas().origin
		)

		var distance := tap_position.distance_squared_to(
			target_center
		)

		if distance < nearest_distance:
			nearest_distance = distance
			selected_target = target

	return selected_target


func _find_adaptive_target(
	tap_position: Vector2
) -> Node2D:
	if is_occluded(tap_position):
		return null
	var selected_target: Node2D = null
	var nearest_distance: float = INF

	var viewport_to_screen := get_viewport().get_final_transform()
	var screen_position := viewport_to_screen * tap_position
	
	for target in target_layer.get_children():
		if not _is_eligible_target(target):
			continue

		var polygon: PackedVector2Array = (
			target.get_hitbox_screen_polygon()
		)

		if polygon.size() < 3:
			continue

		var bounds := _get_polygon_bounds(polygon)

		var smallest_dimension := minf(
			bounds.size.x,
			bounds.size.y
		)

		var padding := clampf(
			(minimum_touch_target - smallest_dimension) / 2.0,
			0.0,
			maximum_touch_padding
		)

		if padding <= 0.0:
			continue

		# Quick rejection before checking polygon edges.
		if not bounds.grow(padding).has_point(screen_position):
			continue

		var distance := _distance_to_polygon(
			screen_position,
			polygon
		)

		if distance > padding:
			continue
		var sampled: Dictionary = visibility_samples.get(str(target.object_id), {})
		if sampled.get("affected", false):
			# An adaptive hit must be near a visible portion, not a concealed
			# edge. No GPU/image reads occur per target here.
			var points := visible_screen_points(target)
			var visible_distance := INF
			for p in points:
				visible_distance = minf(visible_distance, screen_position.distance_to(p))
			if visible_distance > padding:
				continue
			distance = visible_distance

		if distance < nearest_distance:
			nearest_distance = distance
			selected_target = target

	return selected_target


func _get_polygon_bounds(
	polygon: PackedVector2Array
) -> Rect2:
	var bounds := Rect2(
		polygon[0],
		Vector2.ZERO
	)

	for point in polygon:
		bounds = bounds.expand(point)

	return bounds


func _distance_to_polygon(
	point: Vector2,
	polygon: PackedVector2Array
) -> float:
	if Geometry2D.is_point_in_polygon(point, polygon):
		return 0.0

	var nearest_distance: float = INF

	for i in range(polygon.size()):
		var start := polygon[i]
		var end := polygon[(i + 1) % polygon.size()]

		var closest_point := (
			Geometry2D.get_closest_point_to_segment(
				point,
				start,
				end
			)
		)

		var distance := point.distance_to(closest_point)

		nearest_distance = minf(
			nearest_distance,
			distance
		)

	return nearest_distance
