
class_name LevelLoader
extends RefCounted


static func load_level(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		push_error("Level file not found: " + file_path)
		return {}

	var file := FileAccess.open(file_path, FileAccess.READ)

	if file == null:
		push_error("Unable to open level: " + file_path)
		return {}

	var json := JSON.new()
	var result := json.parse(file.get_as_text())
	file.close()

	if result != OK:
		push_error(
			"Invalid JSON at line %d: %s" %
			[json.get_error_line(), json.get_error_message()]
		)
		return {}

	if not json.data is Dictionary:
		push_error("Level must contain a JSON object")
		return {}

	var level: Dictionary = json.data

	if not level.has("targets"):
		push_error("Level does not contain targets")
		return {}

	if not level["targets"] is Array:
		push_error("Targets must be an array")
		return {}

	return level
