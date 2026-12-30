
extends Area2D

signal object_found(object_id: String)

@export var object_id: String = "test_object"
@export var object_color: Color = Color("#E9A64B")
@export var object_radius: float = 60.0

var is_found: bool = false


func _ready() -> void:
	input_pickable = true


func _draw() -> void:
	draw_circle(Vector2.ZERO, object_radius, object_color)


func _input_event(
	_viewport: Viewport,
	event: InputEvent,
	_shape_idx: int
) -> void:
	if is_found:
		return

	if event is InputEventScreenTouch and event.pressed:
		find_object()

	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			find_object()


func find_object() -> void:
	if is_found:
		return

	is_found = true
	input_pickable = false

	print("Object found: ", object_id)

	object_found.emit(object_id)

	var tween = create_tween()
	tween.set_parallel(true)

	tween.tween_property(self, "modulate:a", 0.0, 0.25)
	tween.tween_property(self, "scale", Vector2(0.8, 0.8), 0.25)

	await tween.finished

	hide()


func configure(data: Dictionary) -> void:
	object_id = str(data["id"])
	object_color = Color(str(data["color"]))

	var hitbox_data: Dictionary = data["hitbox"]
	object_radius = float(hitbox_data["radius"])

	var circle := CircleShape2D.new()
	circle.radius = object_radius

	$Hitbox.shape = circle

	queue_redraw()
