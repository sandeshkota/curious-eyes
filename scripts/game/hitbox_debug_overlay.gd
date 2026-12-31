
class_name HitboxDebugOverlay
extends Node2D

@export_group("Debug Settings")

@export var debug_enabled: bool = false
@export var show_original_hitboxes: bool = true
@export var show_adaptive_hitboxes: bool = true
@export var show_object_ids: bool = true
@export var show_dimensions: bool = true
@export var show_last_tap: bool = true

const ORIGINAL_COLOR = Color("#43804B")
const ADAPTIVE_COLOR = Color("#E9B64D")
const TAP_COLOR = Color("#D97065")
const SELECTED_COLOR = Color("#43804B")

var target_layer: Node2D
var input_controller: TargetInputController

var last_tap_position: Vector2 = Vector2.ZERO
var has_last_tap: bool = false
var last_selected_id: String = ""


func _ready() -> void:
	z_index = 90

	if not OS.is_debug_build():
		debug_enabled = false
		set_process(false)
		set_process_input(false)


func configure(
	layer: Node2D,
	controller: TargetInputController
) -> void:
	target_layer = layer
	input_controller = controller
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return

	if event is InputEventKey:
		if event.pressed and not event.echo:
			if event.keycode == KEY_F3:
				debug_enabled = not debug_enabled
				queue_redraw()

				get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if debug_enabled:
		queue_redraw()


func record_tap(
	viewport_position: Vector2,
	selected_id: String
) -> void:
	last_tap_position = viewport_position
	last_selected_id = selected_id
	has_last_tap = true

	if debug_enabled:
		queue_redraw()


func _draw() -> void:
	if not debug_enabled:
		return

	if not is_instance_valid(target_layer):
		return

	if not is_instance_valid(input_controller):
		return

	var window_to_local := (
		get_viewport().get_final_transform()
		* get_global_transform_with_canvas()
	).affine_inverse()

	for target in target_layer.get_children():
		if not target.has_method("get_hitbox_screen_polygon"):
			continue

		if target.is_found or not target.hitbox_valid:
			continue

		var polygon: PackedVector2Array = (
			target.get_hitbox_screen_polygon()
		)

		if polygon.size() < 3:
			continue

		var bounds := _get_bounds(polygon)

		var padding := _get_padding(bounds)

		if show_adaptive_hitboxes and padding > 0.0:
			var expanded_polygons := Geometry2D.offset_polygon(
				polygon,
				padding,
				Geometry2D.JOIN_ROUND
			)

			for expanded_polygon in expanded_polygons:
				_draw_outline(
					expanded_polygon,
					window_to_local,
					ADAPTIVE_COLOR
				)

		if show_original_hitboxes:
			_draw_outline(
				polygon,
				window_to_local,
				ORIGINAL_COLOR
			)

		_draw_object_label(
			target,
			bounds,
			padding,
			window_to_local
		)

	if show_last_tap and has_last_tap:
		_draw_last_tap()


func _get_bounds(
	polygon: PackedVector2Array
) -> Rect2:
	var bounds := Rect2(polygon[0], Vector2.ZERO)

	for point in polygon:
		bounds = bounds.expand(point)

	return bounds


func _get_padding(bounds: Rect2) -> float:
	if not input_controller.adaptive_touch_enabled:
		return 0.0

	var smallest_dimension := minf(
		bounds.size.x,
		bounds.size.y
	)

	return clampf(
		(
			input_controller.minimum_touch_target
			- smallest_dimension
		) / 2.0,
		0.0,
		input_controller.maximum_touch_padding
	)


func _draw_outline(
	polygon: PackedVector2Array,
	transform: Transform2D,
	color: Color
) -> void:
	var points := PackedVector2Array()

	for point in polygon:
		points.append(transform * point)

	points.append(points[0])

	draw_polyline(
		points,
		color,
		3.0,
		true
	)


func _draw_object_label(
	target: Node,
	bounds: Rect2,
	padding: float,
	transform: Transform2D
) -> void:
	var label_text: String = ""

	if show_object_ids:
		label_text = str(target.object_id)

	if show_dimensions:
		if not label_text.is_empty():
			label_text += " | "

		label_text += "%.0fx%.0f + %.1f" % [
			bounds.size.x,
			bounds.size.y,
			padding
		]

	if label_text.is_empty():
		return

	var label_position := transform * Vector2(
		bounds.position.x,
		bounds.end.y + padding + 14.0
	)

	var font := ThemeDB.fallback_font

	draw_string_outline(
		font,
		label_position,
		label_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		20,
		6,
		Color.WHITE
	)

	draw_string(
		font,
		label_position,
		label_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		20,
		Color("#51483C")
	)


func _draw_last_tap() -> void:
	var point := (
		get_global_transform_with_canvas()
		.affine_inverse() * last_tap_position
	)

	var color := TAP_COLOR
	var result_text := "Miss"

	if not last_selected_id.is_empty():
		color = SELECTED_COLOR
		result_text = "Selected: " + last_selected_id

	draw_circle(point, 10.0, color)

	draw_arc(
		point,
		18.0,
		0.0,
		TAU,
		32,
		color,
		3.0,
		true
	)

	draw_string_outline(
		ThemeDB.fallback_font,
		point + Vector2(22.0, -12.0),
		result_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		22,
		6,
		Color.WHITE
	)

	draw_string(
		ThemeDB.fallback_font,
		point + Vector2(22.0, -12.0),
		result_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		22,
		color
	)

func reset_debug_state() -> void:

	last_tap_position = Vector2.ZERO
	last_selected_id = ""
	has_last_tap = false

	queue_redraw()
