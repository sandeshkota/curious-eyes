
extends Area2D

signal object_found(object_id: String)

const HITBOX_FACTORY = preload(
	"res://scripts/utils/hitbox_factory.gd"
)

@export var object_id: String = "test_object"
@export var object_color: Color = Color("#E9A64B")
@export var object_radius: float = 60.0

var is_found: bool = false
var hitbox_type: String = "circle"
var hitbox_valid: bool = true
var has_sprite: bool = false

func _ready() -> void:
	input_pickable = hitbox_valid


func configure(data: Dictionary) -> void:
	object_id = str(data["id"])
	object_color = Color(str(data["color"]))

	var hitbox_data: Dictionary = data["hitbox"]
	hitbox_type = str(hitbox_data.get("type", ""))

	_configure_hitbox(hitbox_data)
	_configure_sprite(data)
	
	queue_redraw()


func _configure_hitbox(data: Dictionary) -> void:
	var shape_node := $Hitbox as CollisionShape2D
	var polygon_node := $PolygonHitbox as CollisionPolygon2D

	shape_node.disabled = true
	polygon_node.disabled = true
	hitbox_valid = false

	match hitbox_type:
		"circle", "rectangle":
			var shape := HITBOX_FACTORY.create_shape(data)

			if shape == null:
				return

			shape_node.shape = shape
			shape_node.disabled = false
			hitbox_valid = true

		"ellipse", "polygon":
			var points := HITBOX_FACTORY.create_polygon(data)

			if points.size() < 3:
				return

			polygon_node.polygon = points
			polygon_node.disabled = false
			hitbox_valid = true

		_:
			push_error("Unknown hitbox type: " + hitbox_type)


func _draw() -> void:
	if not hitbox_valid or has_sprite:
		return

	match hitbox_type:
		"circle":
			var shape := $Hitbox.shape as CircleShape2D

			if shape != null:
				draw_circle(
					Vector2.ZERO,
					shape.radius,
					object_color
				)

		"rectangle":
			var shape := $Hitbox.shape as RectangleShape2D

			if shape != null:
				draw_rect(
					Rect2(-shape.size / 2.0, shape.size),
					object_color
				)

		"ellipse", "polygon":
			var points: PackedVector2Array = $PolygonHitbox.polygon

			if points.size() >= 3:
				draw_colored_polygon(points, object_color)


func _input_event(
	_viewport: Viewport,
	event: InputEvent,
	_shape_idx: int
) -> void:
	if is_found or not hitbox_valid:
		return

	if event is InputEventScreenTouch and event.pressed:
		find_object()

	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			find_object()


func find_object() -> void:
	if is_found or not hitbox_valid:
		return

	is_found = true
	input_pickable = false

	print("Object found: ", object_id)
	object_found.emit(object_id)

	var tween := create_tween()
	tween.set_parallel(true)

	tween.tween_property(self, "modulate:a", 0.0, 0.25)
	tween.tween_property(self, "scale", Vector2(0.8, 0.8), 0.25)

	await tween.finished

	hide()


func _configure_sprite(data: Dictionary) -> void:
	var sprite := $Sprite as Sprite2D

	has_sprite = false
	sprite.texture = null
	sprite.scale = Vector2.ONE
	sprite.position = Vector2.ZERO
	sprite.centered = true
	sprite.hide()

	if not data.has("sprite"):
		return

	var sprite_data: Dictionary = data["sprite"]
	var texture_path := str(sprite_data.get("path", ""))

	if not ResourceLoader.exists(texture_path):
		push_error("Sprite not found: " + texture_path)
		return

	var texture := ResourceLoader.load(
		texture_path
	) as Texture2D

	if texture == null:
		push_error("Invalid sprite texture: " + texture_path)
		return

	var texture_size := texture.get_size()

	var desired_size := Vector2(
		float(sprite_data.get("width", texture_size.x)),
		float(sprite_data.get("height", texture_size.y))
	)

	if desired_size.x <= 0 or desired_size.y <= 0:
		push_error("Invalid sprite dimensions")
		return

	var scale_factor := minf(
		desired_size.x / texture_size.x,
		desired_size.y / texture_size.y
	)

	sprite.texture = texture
	sprite.scale = Vector2.ONE * scale_factor

	has_sprite = true
	sprite.show()
