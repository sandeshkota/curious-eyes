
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

var input_enabled: bool = true


func configure(
	area: Control,
	layer: Node2D
) -> void:
	play_area = area
	target_layer = layer


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return

	if not is_instance_valid(play_area):
		return

	if not is_instance_valid(target_layer):
		return

	var tap_position: Vector2
	var is_touch: bool = false

	if event is InputEventScreenTouch:
		if not event.pressed:
			return

		tap_position = event.position
		is_touch = true

	elif event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return

		if not event.pressed:
			return

		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return

		tap_position = event.position

	else:
		return

	if not _is_inside_play_area(tap_position):
		return

	var target = _find_exact_target(tap_position)

	if target == null and adaptive_touch_enabled:
		if is_touch or enable_mouse_tolerance:
			target = _find_adaptive_target(tap_position)
	
	var selected_id: String = ""

	if target != null:
		selected_id = str(target.object_id)
		target.find_object()

	tap_processed.emit(tap_position, selected_id)

	get_viewport().set_input_as_handled()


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
