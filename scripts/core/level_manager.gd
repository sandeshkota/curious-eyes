
extends Node

signal registry_loaded
signal level_selected(category_id: String, level_id: String)

const REGISTRY_PATH: String = "res://levels/level_registry.json"
const LEVEL_VALIDATOR = preload("res://scripts/core/level_validator.gd")

var _categories: Array[Dictionary] = []
var _current_category_id: String = ""
var _current_level_id: String = ""
var _is_loaded: bool = false


# --------------------------------------------------
# INITIALISATION
# --------------------------------------------------

func _ready() -> void:
	load_registry()


func load_registry() -> bool:
	_is_loaded = false
	_categories.clear()
	_current_category_id = ""
	_current_level_id = ""

	if not FileAccess.file_exists(REGISTRY_PATH):
		push_error("Level registry not found: " + REGISTRY_PATH)
		return false

	var file := FileAccess.open(
		REGISTRY_PATH,
		FileAccess.READ
	)

	if file == null:
		push_error("Unable to open level registry")
		return false

	var json := JSON.new()
	var result := json.parse(file.get_as_text())

	file.close()

	if result != OK:
		push_error(
			"Invalid level registry JSON at line %d: %s" % [
				json.get_error_line(),
				json.get_error_message()
			]
		)
		return false

	
	var validation_errors := LEVEL_VALIDATOR.validate_registry(
		json.data
	)

	if not validation_errors.is_empty():
		for error in validation_errors:
			push_error("Registry validation: " + error)

		return false

	var data: Dictionary = json.data
	var parsed_categories: Array[Dictionary] = []

	for category in data["categories"]:
		parsed_categories.append(category)

	_categories = parsed_categories

	_is_loaded = true

	registry_loaded.emit()

	return true


func is_registry_loaded() -> bool:
	return _is_loaded


# --------------------------------------------------
# CATEGORY QUERIES
# --------------------------------------------------

func get_categories(
	enabled_only: bool = true
) -> Array[Dictionary]:

	var result: Array[Dictionary] = []

	for category in _categories:
		if enabled_only and not category.get("enabled", true):
			continue

		result.append(category.duplicate(true))

	return result


func get_category(category_id: String) -> Dictionary:
	for category in _categories:
		if str(category.get("id", "")) == category_id:
			return category.duplicate(true)

	return {}


func get_category_count(
	enabled_only: bool = true
) -> int:

	return get_categories(enabled_only).size()


# --------------------------------------------------
# LEVEL QUERIES
# --------------------------------------------------

func get_levels(
	category_id: String,
	enabled_only: bool = true
) -> Array[Dictionary]:

	var result: Array[Dictionary] = []

	var category := get_category(category_id)

	if category.is_empty():
		return result

	if enabled_only and not category.get("enabled", true):
		return result

	for level in category.get("levels", []):
		if enabled_only and not level.get("enabled", true):
			continue

		result.append(level.duplicate(true))

	return result


func get_level(
	category_id: String,
	level_id: String
) -> Dictionary:

	var levels := get_levels(category_id, false)

	for level in levels:
		if str(level.get("id", "")) == level_id:
			return level

	return {}


func get_level_count(
	category_id: String,
	enabled_only: bool = true
) -> int:

	return get_levels(category_id, enabled_only).size()


# --------------------------------------------------
# LEVEL SELECTION
# --------------------------------------------------

func select_level(
	category_id: String,
	level_id: String
) -> bool:

	if not _is_loaded:
		push_warning("Level registry is not loaded")
		return false

	var category := get_category(category_id)

	if category.is_empty():
		push_warning("Category not found: " + category_id)
		return false

	if not category.get("enabled", true):
		push_warning("Category is disabled: " + category_id)
		return false

	var level := get_level(category_id, level_id)

	if level.is_empty():
		push_warning("Level not found: " + level_id)
		return false

	if not level.get("enabled", true):
		push_warning("Level is disabled: " + level_id)
		return false

	var level_path := str(level.get("path", ""))

	if level_path.is_empty():
		push_error("Level path is empty: " + level_id)
		return false

	if not FileAccess.file_exists(level_path):
		push_error("Level file not found: " + level_path)
		return false

	_current_category_id = category_id
	_current_level_id = level_id

	level_selected.emit(
		_current_category_id,
		_current_level_id
	)

	return true


func select_first_level(category_id: String) -> bool:
	var levels := get_levels(category_id)

	if levels.is_empty():
		return false

	return select_level(
		category_id,
		str(levels[0].get("id", ""))
	)


func select_first_available_level() -> bool:
	for category in get_categories():
		var category_id := str(category.get("id", ""))

		if select_first_level(category_id):
			return true

	return false


# --------------------------------------------------
# CURRENT SELECTION
# --------------------------------------------------

func get_current_category_id() -> String:
	return _current_category_id


func get_current_level_id() -> String:
	return _current_level_id


func get_current_category() -> Dictionary:
	return get_category(_current_category_id)


func get_current_level() -> Dictionary:
	return get_level(
		_current_category_id,
		_current_level_id
	)


func get_current_level_path() -> String:
	var level := get_current_level()

	return str(level.get("path", ""))


# --------------------------------------------------
# LEVEL PROGRESSION
# --------------------------------------------------

func get_current_level_index() -> int:
	var levels := get_levels(_current_category_id)

	for i in range(levels.size()):
		if str(levels[i].get("id", "")) == _current_level_id:
			return i

	return -1


func get_next_level() -> Dictionary:
	var levels := get_levels(_current_category_id)
	var current_index := get_current_level_index()

	if current_index < 0:
		return {}

	var next_index := current_index + 1

	if next_index >= levels.size():
		return {}

	return levels[next_index]


func has_next_level() -> bool:
	return not get_next_level().is_empty()


func select_next_level() -> bool:
	var next_level := get_next_level()

	if next_level.is_empty():
		return false

	return select_level(
		_current_category_id,
		str(next_level.get("id", ""))
	)


func is_last_level_in_category() -> bool:
	if get_current_level_index() < 0:
		return false

	return not has_next_level()


func display_level_number(category_id: String, level_id: String, fallback: int = 1) -> int:
	var entries := get_levels(category_id, true)
	for index in range(entries.size()):
		if entries[index].get("id") == level_id:
			return index + 1
	return fallback
