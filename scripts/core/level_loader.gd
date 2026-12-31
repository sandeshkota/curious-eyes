
class_name LevelLoader
extends RefCounted

const LEVEL_VALIDATOR = preload(
	"res://scripts/core/level_validator.gd"
)


static func load_level(
	file_path: String,
	expected_level_id: String = ""
) -> Dictionary:

	# Validate file path.

	if file_path.strip_edges().is_empty():
		push_error("Level path is empty")
		return {}

	if not FileAccess.file_exists(file_path):
		push_error("Level file not found: " + file_path)
		return {}

	# Read level file.

	var file := FileAccess.open(
		file_path,
		FileAccess.READ
	)

	if file == null:
		push_error("Unable to open level file: " + file_path)
		return {}

	var content := file.get_as_text()
	file.close()

	# Parse JSON.

	var json := JSON.new()
	var result := json.parse(content)

	if result != OK:
		push_error(
			"Invalid level JSON in %s at line %d: %s" % [
				file_path,
				json.get_error_line(),
				json.get_error_message()
			]
		)
		return {}

	# Validate complete level configuration.

	var validation_errors := LEVEL_VALIDATOR.validate_level(
		json.data,
		expected_level_id
	)

	if not validation_errors.is_empty():

		push_error(
			"Level validation failed: " + file_path
		)

		for error in validation_errors:
			push_error("  " + error)

		return {}

	# Return validated level data.

	var level_data: Dictionary = json.data

	return level_data
