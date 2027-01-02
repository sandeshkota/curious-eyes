
class_name LevelValidator
extends RefCounted
const WORLD_CODES = preload("res://scripts/core/world_codes.gd")
const SHARE_IDS = preload("res://scripts/core/world_share_ids.gd")
const TEXTURES = preload("res://scripts/core/texture_service.gd")

const REPLAY = preload("res://scripts/core/replay_layout.gd")
const REGISTRY_SCHEMA_VERSION: int = 1
const LEVEL_SCHEMA_VERSION: int = 1

# --------------------------------------------------
# REGISTRY VALIDATION
# --------------------------------------------------

static func validate_registry(
	data: Variant
) -> PackedStringArray:

	var errors := PackedStringArray()

	if not data is Dictionary:
		errors.append("Registry must be a dictionary")
		return errors

	var version = data.get("schema_version", null)

	if not (version is int or version is float):
		errors.append("Invalid registry schema version")
	elif version != REGISTRY_SCHEMA_VERSION:
		errors.append("Unsupported registry schema version")

	var categories = data.get("categories", null)

	if not categories is Array:
		errors.append("Registry categories must be an array")
		return errors

	var category_ids: Dictionary = {}
	var code_hashes: Dictionary = {}
	var public_ids: Dictionary = {}
	var retired: Variant = data.get("retired_world_share_ids", [])
	if not retired is Array:
		errors.append("Invalid retired public World IDs")
	else:
		for alias in retired:
			if not SHARE_IDS.valid(alias) or public_ids.has(alias):
				errors.append("Invalid or duplicate retired public World ID")
			else:
				public_ids[alias] = true
	var level_ids: Dictionary = {}

	for i in range(categories.size()):
		var category = categories[i]

		var context := "categories[%d]" % i

		if not category is Dictionary:
			errors.append(context + ": Must be a dictionary")
			continue

		if category.has("share_id"):
			var alias: Variant = category["share_id"]
			if not SHARE_IDS.valid(alias) or public_ids.has(alias):
				errors.append(context + ": Invalid or duplicate public World ID")
			else:
				public_ids[alias] = true
		if category.has("unlock_code_hash"):
			var digest: Variant = category["unlock_code_hash"]
			if not WORLD_CODES.valid_digest(digest):
				errors.append(context + ": Invalid unlock code hash")
			elif code_hashes.has(digest):
				errors.append(context + ": Duplicate world unlock code")
			else:
				code_hashes[digest] = true

		_validate_category(
			category,
			context,
			category_ids,
			level_ids,
			errors
		)

	return errors


# --------------------------------------------------
# CATEGORY VALIDATION
# --------------------------------------------------

static func _validate_category(
	category: Dictionary,
	context: String,
	category_ids: Dictionary,
	level_ids: Dictionary,
	errors: PackedStringArray
) -> void:

	var category_id = category.get("id", null)

	if not _is_non_empty_string(category_id):
		errors.append(context + ": Invalid category ID")
	else:
		context += " (" + category_id + ")"

		if category_ids.has(category_id):
			errors.append(context + ": Duplicate category ID")
		else:
			category_ids[category_id] = true

	if not _is_non_empty_string(category.get("name", null)):
		errors.append(context + ": Invalid category name")

	var enabled_value = category.get("enabled", true)
	var enabled: bool = false

	if enabled_value is bool:
		enabled = enabled_value
	else:
		errors.append(context + ": Enabled must be a boolean")

	if category.has("daily_challenge_enabled") and not category["daily_challenge_enabled"] is bool:
		errors.append(context + ": Daily challenge eligibility must be a boolean")

	if category.has("description"):
		if not category["description"] is String:
			errors.append(context + ": Invalid description")

	var thumbnail = category.get("thumbnail", null)

	if thumbnail != null:
		if not _is_non_empty_string(thumbnail):
			errors.append(context + ": Invalid thumbnail path")
		elif enabled == true:
			if not ResourceLoader.exists(thumbnail, "Texture2D"):
				errors.append(context + ": Thumbnail not found")

	if category.has("distribution") and category["distribution"] not in ["bundled", "downloadable"]:
		errors.append(context + ": Invalid world distribution")
	var levels = category.get("levels", null)

	if not levels is Array:
		errors.append(context + ": Levels must be an array")
		return

	for i in range(levels.size()):
		var level = levels[i]

		var level_context := context + ".levels[%d]" % i

		if not level is Dictionary:
			errors.append(level_context + ": Must be a dictionary")
			continue

		_validate_level_entry(
			level,
			level_context,
			enabled == true,
			level_ids,
			errors
		)


# --------------------------------------------------
# LEVEL ENTRY VALIDATION
# --------------------------------------------------

static func _validate_level_entry(
	level: Dictionary,
	context: String,
	category_enabled: bool,
	level_ids: Dictionary,
	errors: PackedStringArray
) -> void:

	var level_id = level.get("id", null)

	if not _is_non_empty_string(level_id):
		errors.append(context + ": Invalid level ID")
	else:
		context += " (" + level_id + ")"

		if level_ids.has(level_id):
			errors.append(context + ": Duplicate level ID")
		else:
			level_ids[level_id] = true

	var enabled_value = level.get("enabled", true)
	var enabled: bool = false

	if enabled_value is bool:
		enabled = enabled_value
	else:
		errors.append(context + ": Enabled must be a boolean")

	if level.has("daily_challenge_enabled") and not level["daily_challenge_enabled"] is bool:
		errors.append(context + ": Daily challenge eligibility must be a boolean")

	var path = level.get("path", null)

	if not _is_non_empty_string(path):
		errors.append(context + ": Invalid level path")
		return

	if not path.begins_with("res://"):
		errors.append(context + ": Path must begin with res://")
		return

	if not path.ends_with(".json"):
		errors.append(context + ": Level must be a JSON file")
		return

	if category_enabled and enabled == true:
		if not FileAccess.file_exists(path):
			errors.append(context + ": Level file not found: " + path)


# --------------------------------------------------
# SHARED VALIDATION HELPERS
# --------------------------------------------------

static func _is_non_empty_string(value: Variant) -> bool:
	if not value is String:
		return false

	return not value.strip_edges().is_empty()


# --------------------------------------------------
# INDIVIDUAL LEVEL VALIDATION
# --------------------------------------------------

const DECORATIONS = preload("res://scripts/core/decoration_layout.gd")

static func validate_level(
	data: Variant,
	expected_level_id: String = ""
) -> PackedStringArray:

	var errors := PackedStringArray()

	if not data is Dictionary:
		errors.append("Level must be a dictionary")
		return errors

	# Schema version

	var version = data.get("schema_version", null)

	if not (version is int or version is float):
		errors.append("Invalid level schema version")
	elif version != LEVEL_SCHEMA_VERSION:
		errors.append("Unsupported level schema version")

	# Level identity

	var level_id = data.get("id", null)

	if not _is_non_empty_string(level_id):
		errors.append("Invalid level ID")
	elif not expected_level_id.is_empty():
		if level_id != expected_level_id:
			errors.append("Level ID does not match registry")

	# Level metadata

	var level_number = data.get("level_number", null)

	if not _is_positive_number(level_number):
		errors.append("Invalid level number")
	elif floor(float(level_number)) != float(level_number):
		errors.append("Level number must be a whole number")

	if not _is_non_empty_string(data.get("name", null)):
		errors.append("Invalid level name")

	if not _is_non_empty_string(data.get("difficulty", null)):
		errors.append("Invalid difficulty")

	# Optional per-level hint budget. JSON numbers are floats, so accept
	# only finite whole values in the supported range.
	# Optional per-level physical-screen adaptive-touch overrides.
	for key in ["touch_target", "touch_padding"]:
		if data.has(key):
			var value: Variant = data[key]
			var lower := 24.0 if key == "touch_target" else 0.0
			var upper := 96.0 if key == "touch_target" else 48.0
			if not (value is int or value is float) or not is_finite(float(value)) or float(value) < lower or float(value) > upper:
				errors.append("Invalid " + key + " override")
	if data.has("hint_limit"):
		var hint_limit: Variant = data["hint_limit"]
		if not (hint_limit is int or hint_limit is float):
			errors.append("Invalid hint limit: expected a whole number from 0 to 20")
		elif not is_finite(float(hint_limit)) or floor(float(hint_limit)) != float(hint_limit) or hint_limit < 0 or hint_limit > 20:
			errors.append("Invalid hint limit: expected a whole number from 0 to 20")

	# Scene dimensions

	var scene_size := _validate_scene_size(
		data.get("scene_size", null),
		errors
	)

	# Background

	_validate_background(
		data.get("background", null),
		scene_size,
		errors
	)

	# Target collection

	# Target collection

	var targets = data.get("targets", null)

	if not targets is Array:
		errors.append("Targets must be an array")

	elif targets.is_empty():
		errors.append("Level must contain at least one target")

	else:
		_validate_targets(targets, errors)

	_validate_decorations(data.get("decorations", []), targets, errors)

	if errors.is_empty():
		for target in targets:
			if target.has("_placement_scale") or target.has("_placement_rotation"):
				errors.append("Reserved runtime placement properties are not allowed in authored levels")
		errors.append_array(REPLAY.validate(data))
		if errors.is_empty():
			errors.append_array(DECORATIONS.validate_visibility(data))
	return errors

	return errors


# Decorations have artwork only, no hitbox, progress, or alternative slots.
static func _validate_decorations(value: Variant, targets: Variant, errors: PackedStringArray) -> void:
	if not value is Array or value.size() > DECORATIONS.MAX_DECORATIONS:
		errors.append("Decorations must be an array of at most " + str(DECORATIONS.MAX_DECORATIONS) + " images")
		return
	var ids := {}
	if targets is Array:
		for t in targets:
			if t is Dictionary and t.get("id") is String:
				ids[t["id"]] = true
	for i in value.size():
		var d = value[i]
		var context := "decorations[" + str(i) + "]"
		if not d is Dictionary:
			errors.append(context + ": Must be a dictionary")
			continue
		var id = d.get("id")
		if not _is_non_empty_string(id):
			errors.append(context + ": Invalid decoration ID")
		elif ids.has(id):
			errors.append(context + ": Duplicate scene object ID")
		else:
			ids[id] = true
		_validate_target_position(d.get("position"), context, errors)
		_validate_target_sprite(d.get("sprite"), context, errors)
		if not d.get("layer", "foreground") is String or d.get("layer", "foreground") not in ["foreground", "background"]:
			errors.append(context + ": Invalid decoration layer")
		if not DECORATIONS.number(d.get("rotation_degrees", 0), -180, 180):
			errors.append(context + ": Invalid decoration rotation")
		if not DECORATIONS.number(d.get("opacity", 1), 0, 1):
			errors.append(context + ": Invalid decoration opacity")
		var order = d.get("draw_order", 0)
		if not DECORATIONS.number(order, -10000, 10000) or floor(float(order)) != float(order):
			errors.append(context + ": Invalid decoration draw order")
		for field in ["hitbox", "placements", "_placement_scale", "_placement_rotation"]:
			if d.has(field):
				errors.append(context + ": Decorations cannot contain " + field)


# --------------------------------------------------
# SCENE SIZE VALIDATION
# --------------------------------------------------

static func _validate_scene_size(
	data: Variant,
	errors: PackedStringArray
) -> Vector2:

	if not data is Dictionary:
		errors.append("Scene size must be a dictionary")
		return Vector2.ZERO

	var width = data.get("width", null)
	var height = data.get("height", null)

	var valid: bool = true

	if not _is_positive_number(width):
		errors.append("Invalid scene width")
		valid = false

	if not _is_positive_number(height):
		errors.append("Invalid scene height")
		valid = false

	if not valid:
		return Vector2.ZERO

	var size := Vector2(float(width), float(height))

	if not size.is_finite():
		errors.append("Scene dimensions must be finite")
		return Vector2.ZERO

	return size


# --------------------------------------------------
# BACKGROUND VALIDATION
# --------------------------------------------------

static func _validate_background(
	path: Variant,
	scene_size: Vector2,
	errors: PackedStringArray
) -> void:

	# Background is optional during development.

	if path == null:
		return

	if not _is_non_empty_string(path):
		errors.append("Invalid background path")
		return

	if not path.begins_with("res://") and not TEXTURES.CONTENT_PATHS.managed(path):
		errors.append("Background path must begin with res://")
		return

	if not TEXTURES.exists(path):
		errors.append("Background texture not found: " + path)
		return

	var texture := TEXTURES.full(path)

	if texture == null:
		errors.append("Invalid background texture")
		return

	var texture_size := texture.get_size()

	if texture_size.x <= 0 or texture_size.y <= 0:
		errors.append("Invalid background dimensions")
		return

	if scene_size.x <= 0 or scene_size.y <= 0:
		return

	var scene_ratio := scene_size.x / scene_size.y
	var texture_ratio := texture_size.x / texture_size.y

	if absf(scene_ratio - texture_ratio) > 0.001:
		errors.append(
			"Background aspect ratio does not match scene"
		)


# --------------------------------------------------
# NUMERIC VALIDATION HELPER
# --------------------------------------------------

static func _is_positive_number(value: Variant) -> bool:

	if not (value is int or value is float):
		return false

	var number := float(value)

	return is_finite(number) and number > 0.0


# --------------------------------------------------
# TARGET COLLECTION VALIDATION
# --------------------------------------------------

static func _validate_targets(
	targets: Array,
	errors: PackedStringArray
) -> void:

	var target_ids: Dictionary = {}

	for i in range(targets.size()):
		var target = targets[i]
		var context := "targets[%d]" % i

		if not target is Dictionary:
			errors.append(context + ": Must be a dictionary")
			continue

		var target_id = target.get("id", null)

		if not _is_non_empty_string(target_id):
			errors.append(context + ": Invalid target ID")
		else:
			context += " (" + target_id + ")"

			if target_ids.has(target_id):
				errors.append(context + ": Duplicate target ID")
			else:
				target_ids[target_id] = true

		_validate_target(target, context, errors)


# --------------------------------------------------
# INDIVIDUAL TARGET VALIDATION
# --------------------------------------------------

static func _validate_target(
	target: Dictionary,
	context: String,
	errors: PackedStringArray
) -> void:

	if not _is_non_empty_string(target.get("name", null)):
		errors.append(context + ": Invalid target name")

	var color = target.get("color", null)

	if not color is String:
		errors.append(context + ": Invalid target color")
	elif not Color.html_is_valid(color):
		errors.append(context + ": Invalid target color")

	_validate_target_position(
		target.get("position", null),
		context,
		errors
	)

	if target.has("sprite"):
		_validate_target_sprite(
			target["sprite"],
			context,
			errors
		)

	_validate_target_hitbox(
		target.get("hitbox", null),
		context,
		errors
	)


# --------------------------------------------------
# POSITION VALIDATION
# --------------------------------------------------

static func _validate_target_position(
	position: Variant,
	context: String,
	errors: PackedStringArray
) -> void:

	if not position is Dictionary:
		errors.append(context + ": Position must be a dictionary")
		return

	for axis in ["x", "y"]:
		var value = position.get(axis, null)

		if not _is_finite_number(value):
			errors.append(
				context + ": Invalid position " + axis
			)
			continue

		if float(value) < 0.0 or float(value) > 1.0:
			errors.append(
				context + ": Position " + axis
				+ " must be between 0 and 1"
			)


# --------------------------------------------------
# SPRITE VALIDATION
# --------------------------------------------------

static func _validate_target_sprite(
	sprite: Variant,
	context: String,
	errors: PackedStringArray
) -> void:

	if not sprite is Dictionary:
		errors.append(context + ": Sprite must be a dictionary")
		return

	var path = sprite.get("path", null)

	if not _is_non_empty_string(path):
		errors.append(context + ": Invalid sprite path")

	elif not path.begins_with("res://") and not TEXTURES.CONTENT_PATHS.managed(path):
		errors.append(
			context + ": Sprite path must begin with res://"
		)

	elif not TEXTURES.exists(path):
		errors.append(
			context + ": Sprite texture not found: " + path
		)

	else:
		var texture := TEXTURES.full(path)

		if texture == null:
			errors.append(context + ": Invalid sprite texture")
		elif texture.get_width() <= 0 or texture.get_height() <= 0:
			errors.append(context + ": Invalid sprite texture size")

	for dimension in ["width", "height"]:
		if sprite.has(dimension):
			if not _is_positive_number(sprite[dimension]):
				errors.append(
					context + ": Invalid sprite " + dimension
				)


# --------------------------------------------------
# HITBOX VALIDATION
# --------------------------------------------------

static func _validate_target_hitbox(
	hitbox: Variant,
	context: String,
	errors: PackedStringArray
) -> void:

	if not hitbox is Dictionary:
		errors.append(context + ": Hitbox must be a dictionary")
		return

	var type = hitbox.get("type", null)

	if not _is_non_empty_string(type):
		errors.append(context + ": Invalid hitbox type")
		return

	match type:

		"circle":
			_validate_hitbox_dimensions(
				hitbox,
				["radius"],
				context,
				errors
			)

		"rectangle":
			_validate_hitbox_dimensions(
				hitbox,
				["width", "height"],
				context,
				errors
			)

		"ellipse":
			_validate_hitbox_dimensions(
				hitbox,
				["radius_x", "radius_y"],
				context,
				errors
			)

		"polygon":
			_validate_polygon(
				hitbox.get("points", null),
				context,
				errors
			)

		_:
			errors.append(
				context + ": Unsupported hitbox type: " + type
			)


static func _validate_hitbox_dimensions(
	hitbox: Dictionary,
	dimensions: Array,
	context: String,
	errors: PackedStringArray
) -> void:

	for dimension in dimensions:
		if not _is_positive_number(hitbox.get(dimension, null)):
			errors.append(
				context + ": Invalid hitbox " + dimension
			)


# --------------------------------------------------
# POLYGON VALIDATION
# --------------------------------------------------

static func _validate_polygon(
	data: Variant,
	context: String,
	errors: PackedStringArray
) -> void:

	if not data is Array:
		errors.append(context + ": Polygon points must be an array")
		return

	if data.size() < 3:
		errors.append(context + ": Polygon requires at least 3 points")
		return

	var points := PackedVector2Array()
	var unique_points: Dictionary = {}

	for i in range(data.size()):
		var point = data[i]

		if not point is Dictionary:
			errors.append(
				context + ": Invalid polygon point %d" % i
			)
			return

		var x = point.get("x", null)
		var y = point.get("y", null)

		if not _is_finite_number(x) or not _is_finite_number(y):
			errors.append(
				context + ": Invalid polygon coordinates at point %d" % i
			)
			return

		var vertex := Vector2(float(x), float(y))

		if not vertex.is_finite():
			errors.append(context + ": Non-finite polygon vertex")
			return

		if unique_points.has(vertex):
			errors.append(context + ": Duplicate polygon point")
			return

		unique_points[vertex] = true
		points.append(vertex)

	
	var area := _calculate_polygon_area(points)

	if not is_finite(area) or area <= 0.000001:
		errors.append(context + ": Invalid polygon geometry")
		return

	if Geometry2D.triangulate_polygon(points).is_empty():
		errors.append(context + ": Invalid polygon geometry")



# --------------------------------------------------
# SHARED NUMERIC HELPER
# --------------------------------------------------

static func _is_finite_number(value: Variant) -> bool:

	if not (value is int or value is float):
		return false

	return is_finite(float(value))


static func _calculate_polygon_area(
	points: PackedVector2Array
) -> float:

	if points.size() < 3:
		return 0.0

	var area: float = 0.0

	for i in range(points.size()):
		var current := points[i]
		var next := points[(i + 1) % points.size()]

		area += (
			float(current.x) * float(next.y)
			- float(next.x) * float(current.y)
		)

	return absf(area) * 0.5
