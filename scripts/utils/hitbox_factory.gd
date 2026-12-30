
class_name HitboxFactory
extends RefCounted

const ELLIPSE_SEGMENTS: int = 32


static func create_shape(data: Dictionary) -> Shape2D:
	var type := str(data.get("type", ""))

	match type:
		"circle":
			var radius := float(data.get("radius", 0))

			if radius <= 0:
				push_error("Invalid circle radius")
				return null

			var shape := CircleShape2D.new()
			shape.radius = radius
			return shape

		"rectangle":
			var width := float(data.get("width", 0))
			var height := float(data.get("height", 0))

			if width <= 0 or height <= 0:
				push_error("Invalid rectangle dimensions")
				return null

			var shape := RectangleShape2D.new()
			shape.size = Vector2(width, height)
			return shape

		_:
			push_error("Unsupported shape type: " + type)
			return null


static func create_polygon(data: Dictionary) -> PackedVector2Array:
	var type := str(data.get("type", ""))

	match type:
		"ellipse":
			return _create_ellipse(
				float(data.get("radius_x", 0)),
				float(data.get("radius_y", 0))
			)

		"polygon":
			return _create_custom_polygon(
				data.get("points", [])
			)

		_:
			push_error("Unsupported polygon type: " + type)
			return PackedVector2Array()


static func _create_ellipse(
	radius_x: float,
	radius_y: float
) -> PackedVector2Array:

	var points := PackedVector2Array()

	if radius_x <= 0 or radius_y <= 0:
		push_error("Invalid ellipse dimensions")
		return points

	for i in range(ELLIPSE_SEGMENTS):
		var angle := TAU * float(i) / ELLIPSE_SEGMENTS

		points.append(
			Vector2(
				cos(angle) * radius_x,
				sin(angle) * radius_y
			)
		)

	return points


static func _create_custom_polygon(
	raw_points: Array
) -> PackedVector2Array:

	var points := PackedVector2Array()

	if raw_points.size() < 3:
		push_error("Polygon requires at least 3 points")
		return points

	for point in raw_points:
		if not point is Dictionary:
			push_error("Invalid polygon point")
			return PackedVector2Array()

		if not point.has("x") or not point.has("y"):
			push_error("Polygon point requires x and y")
			return PackedVector2Array()

		points.append(
			Vector2(
				float(point["x"]),
				float(point["y"])
			)
		)

	if Geometry2D.triangulate_polygon(points).is_empty():
		push_error("Invalid polygon geometry")
		return PackedVector2Array()

	return points
