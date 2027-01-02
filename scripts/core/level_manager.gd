
extends Node

signal registry_loaded
signal world_unlocked(category_id: String)
const WORLD_CODES = preload("res://scripts/core/world_codes.gd")
const SHARE_IDS = preload("res://scripts/core/world_share_ids.gd")
var unlock_save_path := "user://world_unlocks_v1.cfg"
var _world_unlocks: Dictionary = {}
signal level_selected(category_id: String, level_id: String)

const REGISTRY_PATH: String = "res://levels/level_registry.json"
const LEVEL_VALIDATOR = preload("res://scripts/core/level_validator.gd")

var _categories: Array[Dictionary] = []
var _remote_categories: Array[Dictionary] = []
var content: Node
const CONTENT = preload("res://scripts/core/content_manager.gd")
var _current_category_id: String = ""
var _current_level_id: String = ""
var _is_loaded: bool = false


# --------------------------------------------------
# INITIALISATION
# --------------------------------------------------

func _ready() -> void:
	reload_world_unlocks()
	load_registry()
	content = CONTENT.new()
	add_child(content)
	content.initialize(self)


func load_registry() -> bool:
	_is_loaded = false
	_categories.clear()
	_remote_categories.clear()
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

	var reserved := {}
	for alias in data.get("retired_world_share_ids", []):
		reserved[alias] = true
	SHARE_IDS.assign_missing(parsed_categories, reserved)
	_categories = parsed_categories

	_is_loaded = true

	if is_instance_valid(content):
		content.publish_registry()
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

	for category in _categories + _remote_categories:
		if enabled_only and not is_category_available(category):
			continue
		if enabled_only and category.get("remote_content", false) and (not is_instance_valid(content) or not content.has_downloaded_world(category)):
			continue

		result.append(category.duplicate(true))

	return result


func discover_worlds(query: String = "", filter: String = "all") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var text := query.strip_edges()
	var normalized := SHARE_IDS.normalize(text)
	for category in _categories + _remote_categories:
		if not is_category_available(category) or category.get("catalog_retired", false):
			continue
		var remote: bool = category.get("remote_content", false)
		# Ordinary catalog browsing shows downloadable worlds. A name or ID
		# query may also identify a bundled world already in My Worlds.
		if not remote and text.is_empty():
			continue
		var alias := str(category.get("share_id", ""))
		if not text.is_empty() and normalized != alias and not str(category["name"]).to_lower().contains(text.to_lower()):
			continue
		var downloaded: bool = not remote or (is_instance_valid(content) and content.has_downloaded_world(category))
		if (filter == "new" and downloaded) or (filter == "downloaded" and not downloaded):
			continue
		result.append(category.duplicate(true))
	return result

func get_category(category_id: String) -> Dictionary:
	for category in _categories + _remote_categories:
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

	if enabled_only and not is_category_available(category):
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

	if not is_category_available(category):
		push_warning("Category is disabled or locked: " + category_id)
		return false

	var level := get_level(category_id, level_id)

	if level.is_empty():
		push_warning("Level not found: " + level_id)
		return false

	if not level.get("enabled", true):
		push_warning("Level is disabled: " + level_id)
		return false

	var level_path := str(level.get("path", ""))

	if level.get("remote_content", false) and (not is_instance_valid(content) or content.PACKAGE.read_installed(level_id, str(content.installed.get(level_id, ""))).is_empty()):
		return false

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

		for entry in get_levels(category_id):
			if FileAccess.file_exists(str(entry.get("path", ""))) and select_level(category_id, str(entry["id"])):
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

# Locked categories are excluded from all playable queries, including Continue.
func is_category_available(category: Dictionary) -> bool:
	if category.is_empty() or not bool(category.get("enabled", true)):
		return false
	var digest := str(category.get("unlock_code_hash", ""))
	return digest.is_empty() or _world_unlocks.get(str(category.get("id", "")), "") == digest

func reload_world_unlocks() -> void:
	_world_unlocks.clear()
	var file := ConfigFile.new()
	if file.load(unlock_save_path) != OK:
		return
	var version: Variant = file.get_value("meta", "version", 0)
	if not version is int or version != 1 or not file.has_section("worlds"):
		return
	for id in file.get_section_keys("worlds"):
		var value: Variant = file.get_value("worlds", id)
		if WORLD_CODES.valid_digest(value):
			_world_unlocks[id] = value

## Return a structured result without exposing hashes or hidden world names.
func redeem_world_code(code: String) -> Dictionary:
	var digest := WORLD_CODES.code_digest(code)
	if digest.is_empty():
		return {"ok": false, "message": "Enter a valid world code."}
	for category in _categories + _remote_categories:
		if not bool(category.get("enabled", true)) or category.get("unlock_code_hash", "") != digest:
			continue
		var id := str(category["id"])
		if is_category_available(category):
			return {"ok": true, "already": true, "category_id": id, "message": "This world is already unlocked."}
		var next := _world_unlocks.duplicate()
		next[id] = digest
		var file := ConfigFile.new()
		file.set_value("meta", "version", 1)
		for key in next:
			file.set_value("worlds", key, next[key])
		var temp := unlock_save_path + ".tmp"
		if file.save(temp) != OK or DirAccess.rename_absolute(temp, unlock_save_path) != OK:
			return {"ok": false, "message": "Couldn't save the unlocked world. Try again."}
		_world_unlocks = next
		world_unlocked.emit(id)
		return {"ok": true, "category_id": id, "message": "Unlocked: " + str(category["name"])}
	return {"ok": false, "message": "Code not recognized. Check it and try again."}


# Portable grants are checked against installed content; importing older data
# cannot revoke a code already redeemed on this device.
func backup_world_unlocks() -> Dictionary:
	return _world_unlocks.duplicate(true)


func merge_backup_unlocks(grants: Dictionary) -> Dictionary:
	var merged := backup_world_unlocks()
	for id in grants:
		var category := get_category(str(id))
		if WORLD_CODES.valid_digest(grants[id]) and category.get("unlock_code_hash", "") == grants[id]:
			merged[id] = grants[id]
	return merged


func apply_backup_unlocks(grants: Dictionary) -> void:
	var merged := merge_backup_unlocks(grants)
	var previous := _world_unlocks
	_world_unlocks = merged
	for id in merged:
		if previous.get(id) != merged[id]:
			world_unlocked.emit(id)
