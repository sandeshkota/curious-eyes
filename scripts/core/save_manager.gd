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
	if not data is Dictionary or data.get("schema_version") != 1:
		return null
	var ids: Variant = data.get("completed")
	if not ids is Array:
		return null
	for id in ids:
		if not id is String or id.is_empty():
			return null
	return data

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
	return {"schema_version": 1, "completed": []}

func save_progress(ids: Array) -> bool:
	last_error = ""
	var temp := save_path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return _fail("Unable to open temporary save")
	file.store_string(JSON.stringify({"schema_version": 1, "completed": ids}))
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
