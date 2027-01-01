extends Node

# A validated snapshot, with a previous-generation backup.
const STATS = preload("res://scripts/core/player_statistics.gd")
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const SESSION_CODEC = preload("res://scripts/core/session_codec.gd")
const MODES = preload("res://resources/gameplay_modes.tres")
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
	data["unfinished"] = SESSION_CODEC.normalize(data.get("unfinished", {}))
	data["mode_results"] = _valid_mode_results(data.get("mode_results", {}))
	data["daily"] = DAILY.normalize(data.get("daily", {}))
	data["statistics"] = STATS.normalize(data.get("statistics", {}))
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
	return {"schema_version": 1, "completed": [], "earned_worlds": [], "earned_badges": [], "unfinished": {}, "mode_results": {}, "daily": DAILY.normalize({}), "statistics": STATS.empty()}

func save_progress(ids: Array, world_ids: Array = [], badge_ids: Array = [], sessions: Dictionary = {}, mode_results: Dictionary = {}, daily: Dictionary = {}, statistics: Dictionary = {}) -> bool:
	last_error = ""
	var temp := save_path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return _fail("Unable to open temporary save")
	file.store_string(JSON.stringify({
		"schema_version": 1,
		"completed": ids,
		"earned_worlds": _valid_reward_ids(world_ids),
		"earned_badges": _valid_reward_ids(badge_ids),
		"unfinished": SESSION_CODEC.normalize(sessions),
		"mode_results": _valid_mode_results(mode_results),
		"daily": DAILY.normalize(daily),
		"statistics": STATS.normalize(statistics)
	}, "", true, true))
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


# Explicit reset is deliberately distinct from save_progress(): its recovery
# generation must be empty too, so old progress cannot be recovered later.
func reset_progress() -> bool:
	last_error = ""
	var empty := JSON.stringify({"schema_version": 1, "completed": [], "earned_worlds": [], "earned_badges": [], "unfinished": {}, "mode_results": {}, "daily": DAILY.normalize({}), "statistics": STATS.empty()})
	var primary_stage := save_path + ".reset.tmp"
	var backup_stage := save_path + ".reset.bak.tmp"
	var backup_path := save_path + ".bak"
	var rollback := save_path + ".reset.rollback"
	var had_backup := FileAccess.file_exists(backup_path)

	# Stage and validate both generations before changing either live file.
	for stage in [primary_stage, backup_stage]:
		var file := FileAccess.open(stage, FileAccess.WRITE)
		if file == null:
			_cleanup_reset_stages([primary_stage, backup_stage, rollback])
			return _fail("Unable to prepare progress reset")
		file.store_string(empty)
		file.flush()
		var error := file.get_error()
		file.close()
		if error != OK or _read(stage) == null:
			_cleanup_reset_stages([primary_stage, backup_stage, rollback])
			return _fail("Unable to prepare valid empty progress")

	if had_backup and DirAccess.copy_absolute(backup_path, rollback) != OK:
		_cleanup_reset_stages([primary_stage, backup_stage, rollback])
		return _fail("Unable to protect progress backup during reset")
	if DirAccess.rename_absolute(backup_stage, backup_path) != OK:
		_cleanup_reset_stages([primary_stage, backup_stage, rollback])
		return _fail("Unable to reset progress backup")
	if DirAccess.rename_absolute(primary_stage, save_path) != OK:
		# Primary was not replaced; restore its previous recovery generation.
		var restore_error: Error = DirAccess.rename_absolute(rollback, backup_path) if had_backup else DirAccess.remove_absolute(backup_path)
		_cleanup_reset_stages([primary_stage, backup_stage])
		if restore_error != OK:
			return _fail("Unable to reset progress; backup recovery requires attention")
		_cleanup_reset_stages([rollback])
		return _fail("Unable to reset progress file")

	_cleanup_reset_stages([primary_stage, backup_stage, rollback, save_path + ".tmp"])
	recovered_backup = false
	return true


func _cleanup_reset_stages(paths: Array) -> void:
	for path in paths:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

func _valid_mode_results(value: Variant) -> Dictionary:
	var result := {}
	if not value is Dictionary:
		return result
	for mode in value:
		var data: Variant = value[mode]
		if not MODES.valid_mode(mode) or not data is Dictionary or not data.get("levels") is Dictionary:
			continue
		var levels := {}
		for id in data["levels"]:
			var row: Variant = data["levels"][id]
			if not id is String or id.is_empty() or not row is Dictionary:
				continue
			if not SESSION_CODEC.number(row.get("wins"), 1, 1000000000, true) or not SESSION_CODEC.number(row.get("best_elapsed"), 0, 1.0e12) or not SESSION_CODEC.number(row.get("best_misses"), 0, 1000000000, true):
				continue
			levels[id] = row.duplicate()
		result[mode] = {"levels": levels, "badge_earned": data.get("badge_earned", false) == true}
	return result
