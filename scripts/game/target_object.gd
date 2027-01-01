
extends Area2D
const TEXTURES = preload("res://scripts/core/texture_service.gd")

signal object_found(object_id: String)

const HITBOX_FACTORY = preload(
	"res://scripts/utils/hitbox_factory.gd"
)

@export var object_id: String = "test_object"
@export var object_color: Color = Color("#E9A64B")
@export var object_radius: float = 60.0

var reduced_motion: bool = false
var _found_tween: Tween

var is_found: bool = false
var hitbox_type: String = "circle"
var hitbox_valid: bool = true
var has_sprite: bool = false

func _ready() -> void:
	input_pickable = false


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


var discovery_enabled: bool = true

func can_discover() -> bool:
	return discovery_enabled and not is_found and hitbox_valid

func find_object() -> void:
	if is_found or not hitbox_valid or not discovery_enabled:
		return

	is_found = true
	input_pickable = false

	print("Object found: ", object_id)
	object_found.emit(object_id)

	if reduced_motion:
		hide()
		return

	_found_tween = create_tween()
	_found_tween.set_parallel(true)
	_found_tween.tween_property(self, "modulate:a", 0.0, 0.25)
	_found_tween.tween_property(self, "scale", scale * 0.8, 0.25)
	_found_tween.finished.connect(_finish_discovery)


func _finish_discovery() -> void:
	_found_tween = null
	hide()


func set_reduced_motion(reduce: bool) -> void:
	reduced_motion = reduce
	if reduce and is_found:
		if _found_tween != null and _found_tween.is_valid():
			_found_tween.kill()
		_finish_discovery()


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

	var texture := TEXTURES.full(texture_path)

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


func contains_point(viewport_position: Vector2) -> bool:
	if is_found or not hitbox_valid:
		return false

	match hitbox_type:
		"circle":
			var shape_node := $Hitbox as CollisionShape2D
			var shape := shape_node.shape as CircleShape2D

			if shape == null or shape_node.disabled:
				return false

			var point := (
				shape_node.get_global_transform_with_canvas()
				.affine_inverse() * viewport_position
			)

			return point.length_squared() <= (
				shape.radius * shape.radius
			)

		"rectangle":
			var shape_node := $Hitbox as CollisionShape2D
			var shape := shape_node.shape as RectangleShape2D

			if shape == null or shape_node.disabled:
				return false

			var point := (
				shape_node.get_global_transform_with_canvas()
				.affine_inverse() * viewport_position
			)

			return Rect2(
				-shape.size / 2.0,
				shape.size
			).has_point(point)

		"ellipse", "polygon":
			var polygon_node := $PolygonHitbox as CollisionPolygon2D

			if polygon_node.disabled:
				return false

			var point := (
				polygon_node.get_global_transform_with_canvas()
				.affine_inverse() * viewport_position
			)

			return Geometry2D.is_point_in_polygon(
				point,
				polygon_node.polygon
			)

	return false


func get_hitbox_screen_polygon() -> PackedVector2Array:
	var points := PackedVector2Array()

	if is_found or not hitbox_valid:
		return points

	var hitbox_transform: Transform2D

	match hitbox_type:
		"circle":
			var node := $Hitbox as CollisionShape2D
			var shape := node.shape as CircleShape2D

			if shape == null or node.disabled:
				return points

			hitbox_transform = node.get_global_transform_with_canvas()

			for i in range(48):
				var angle := TAU * float(i) / 48.0
				var point := Vector2(
					cos(angle),
					sin(angle)
				) * shape.radius

				points.append(point)

		"rectangle":
			var node := $Hitbox as CollisionShape2D
			var shape := node.shape as RectangleShape2D

			if shape == null or node.disabled:
				return points

			hitbox_transform = node.get_global_transform_with_canvas()

			var half_size := shape.size / 2.0

			points = PackedVector2Array([
				Vector2(-half_size.x, -half_size.y),
				Vector2(half_size.x, -half_size.y),
				Vector2(half_size.x, half_size.y),
				Vector2(-half_size.x, half_size.y)
			])

		"ellipse", "polygon":
			var node := $PolygonHitbox as CollisionPolygon2D

			if node.disabled:
				return points

			hitbox_transform = node.get_global_transform_with_canvas()
			points = node.polygon

		_:
			return points

	var viewport_transform := get_viewport().get_final_transform()

	for i in range(points.size()):
		points[i] = viewport_transform * (
			hitbox_transform * points[i]
		)

	return points


func get_hitbox_screen_bounds() -> Rect2:
	var points := get_hitbox_screen_polygon()

	if points.is_empty():
		return Rect2()

	var bounds := Rect2(points[0], Vector2.ZERO)

	for point in points:
		bounds = bounds.expand(point)

	return bounds


# Restore without emitting discovery, animation, scoring or sound.
func restore_found() -> void:
	is_found = true
	input_pickable = false
	if _found_tween != null and _found_tween.is_valid():
		_found_tween.kill()
	_found_tween = null
	hide()
