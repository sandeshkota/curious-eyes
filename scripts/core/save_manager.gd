extends Node

# A validated snapshot, with a previous-generation backup.
var save_path: String = "user://progress_v1.json"
var last_error: String = ""
var recovered_backup: bool = false

func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var data: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not data is Dictionary:
		return null
	var version: Variant = data.get("schema_version")
	if not (version is int or version is float) or version != 1:
		return null
	var ids: Variant = data.get("completed")
	if not ids is Array:
		return null
	for id in ids:
		if not id is String or id.is_empty():
			return null
	# Old v1 saves contain only completed. Optional reward fields are
	# normalized independently so a malformed reward entry never discards
	# otherwise-valid level completion data.
	data["earned_worlds"] = _valid_reward_ids(data.get("earned_worlds", []))
	data["earned_badges"] = _valid_reward_ids(data.get("earned_badges", []))
	return data


func _valid_reward_ids(value: Variant) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	if value is Array:
		for id in value:
			if id is String and not id.strip_edges().is_empty() and not seen.has(id):
				result.append(id)
				seen[id] = true
	return result


func load_progress() -> Dictionary:
	last_error = ""
	recovered_backup = false
	var data: Variant = _read(save_path)
	if data != null:
		return data
	data = _read(save_path + ".bak")
	if data != null:
		recovered_backup = true
		return data
	if FileAccess.file_exists(save_path) or FileAccess.file_exists(save_path + ".bak"):
		last_error = "Progress file invalid; starting with empty progress."
		push_warning(last_error)
	return {"schema_version": 1, "completed": [], "earned_worlds": [], "earned_badges": []}

func save_progress(ids: Array, world_ids: Array = [], badge_ids: Array = []) -> bool:
	last_error = ""
	var temp := save_path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return _fail("Unable to open temporary save")
	file.store_string(JSON.stringify({
		"schema_version": 1,
		"completed": ids,
		"earned_worlds": _valid_reward_ids(world_ids),
		"earned_badges": _valid_reward_ids(badge_ids)
	}))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK or _read(temp) == null:
		return _fail("Unable to write valid save")
	# Never overwrite a valid backup with a corrupt primary.
	if _read(save_path) != null:
		if DirAccess.copy_absolute(save_path, save_path + ".bak") != OK:
			return _fail("Unable to back up progress")
	if DirAccess.rename_absolute(temp, save_path) != OK:
		return _fail("Unable to replace progress file")
	return true

func _fail(message: String) -> bool:
	last_error = message
	push_warning(message)
	return false
