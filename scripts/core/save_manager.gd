extends Node

# A validated snapshot, with a previous-generation backup.
const STATS = preload("res://scripts/core/player_statistics.gd")
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const SESSION_CODEC = preload("res://scripts/core/session_codec.gd")
const MODES = preload("res://resources/gameplay_modes.tres")
const BACKUP_CONFIG = preload("res://resources/backup_config.tres")
const WORLD_CODES = preload("res://scripts/core/world_codes.gd")
const BACKUP_FORMAT = "curious_eyes_backup"
var last_backup_error: String = ""
var recovered_source: String = ""
var save_path: String = "user://progress_v1.json"
var last_error: String = ""
var recovered_backup: bool = false

func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var parser := JSON.new()
	var result := parser.parse(file.get_as_text())
	file.close()
	return normalize_snapshot(parser.data) if result == OK else null

func normalize_snapshot(data: Variant) -> Variant:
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
	data = data.duplicate(true)
	data["schema_version"] = 1
	data["earned_worlds"] = _valid_reward_ids(data.get("earned_worlds", []))
	data["earned_badges"] = _valid_reward_ids(data.get("earned_badges", []))
	data["unfinished"] = SESSION_CODEC.normalize(data.get("unfinished", {}))
	data["mode_results"] = _valid_mode_results(data.get("mode_results", {}))
	data["daily"] = DAILY.normalize(data.get("daily", {}))
	data["statistics"] = STATS.normalize(data.get("statistics", {}))
	data["world_unlocks"] = valid_unlocks(data.get("world_unlocks", {}))
	return data


func valid_unlocks(value: Variant) -> Dictionary:
	var grants := {}
	if value is Dictionary:
		for id in value:
			if id is String and not id.is_empty() and WORLD_CODES.valid_digest(value[id]):
				grants[id] = value[id]
	return grants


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
	recovered_source = ""
	var data: Variant = _read(save_path)
	if data != null:
		return data
	data = _read(save_path + ".bak")
	if data != null:
		recovered_backup = true
		recovered_source = "previous save"
		return data
	for key in _history_keys():
		var point := inspect_recovery(key)
		if point["ok"]:
			recovered_backup = true
			recovered_source = "automatic recovery history"
			return point["snapshot"]
	if FileAccess.file_exists(save_path) or FileAccess.file_exists(save_path + ".bak"):
		last_error = "Progress file invalid; starting with empty progress."
		push_warning(last_error)
	return {"schema_version": 1, "completed": [], "earned_worlds": [], "earned_badges": [], "unfinished": {}, "mode_results": {}, "daily": DAILY.normalize({}), "statistics": STATS.empty(), "world_unlocks": {}}

func save_progress(ids: Array, world_ids: Array = [], badge_ids: Array = [], sessions: Dictionary = {}, mode_results: Dictionary = {}, daily: Dictionary = {}, statistics: Dictionary = {}, world_unlocks: Dictionary = {}) -> bool:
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
		"statistics": STATS.normalize(statistics),
		"world_unlocks": valid_unlocks(world_unlocks)
	}, "", true, true))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK or _read(temp) == null:
		return _fail("Unable to write valid save")
	# Never overwrite a valid backup with a corrupt primary.
	if _read(save_path) != null:
		var backup_stage := save_path + ".bak.stage"
		if DirAccess.copy_absolute(save_path, backup_stage) != OK or _read(backup_stage) == null or DirAccess.rename_absolute(backup_stage, save_path + ".bak") != OK:
			_cleanup_reset_stages([backup_stage])
			return _fail("Unable to back up progress")
	if DirAccess.rename_absolute(temp, save_path) != OK:
		return _fail("Unable to replace progress file")
	if BACKUP_CONFIG.get("enabled") and BACKUP_CONFIG.get("automatic_backups_enabled"):
		var committed: Variant = _read(save_path)
		if committed != null:
			record_recovery(committed, false)
	return true

func _fail(message: String) -> bool:
	last_error = message
	push_warning(message)
	return false


# Explicit reset is deliberately distinct from save_progress(): its recovery
# generation must be empty too, so old progress cannot be recovered later.
func reset_progress(world_unlocks: Dictionary = {}) -> bool:
	return _replace_generations({"schema_version": 1, "completed": [], "earned_worlds": [], "earned_badges": [], "unfinished": {}, "mode_results": {}, "daily": DAILY.normalize({}), "statistics": STATS.empty(), "world_unlocks": valid_unlocks(world_unlocks)}, true)


# Stage both generations and protect the previous backup until commit.
func _replace_generations(snapshot: Dictionary, clear_history: bool) -> bool:
	last_error = ""
	var empty := JSON.stringify(snapshot, "", true, true)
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
			return _fail("Unable to prepare progress replacement")
		file.store_string(empty)
		file.flush()
		var error := file.get_error()
		file.close()
		if error != OK or _read(stage) == null:
			_cleanup_reset_stages([primary_stage, backup_stage, rollback])
			return _fail("Unable to prepare valid progress")

	if had_backup and DirAccess.copy_absolute(backup_path, rollback) != OK:
		_cleanup_reset_stages([primary_stage, backup_stage, rollback])
		return _fail("Unable to protect progress backup during reset")
	var quarantine := ""
	if clear_history and DirAccess.dir_exists_absolute(_history_dir()):
		quarantine = _history_dir() + ".reset." + str(Time.get_ticks_usec())
		if DirAccess.rename_absolute(_history_dir(), quarantine) != OK:
			_cleanup_reset_stages([primary_stage, backup_stage, rollback])
			return _fail("Unable to clear recovery history")
	if DirAccess.rename_absolute(backup_stage, backup_path) != OK:
		_restore_history(quarantine)
		_cleanup_reset_stages([primary_stage, backup_stage, rollback])
		return _fail("Unable to replace progress backup")
	if DirAccess.rename_absolute(primary_stage, save_path) != OK:
		# Primary was not replaced; restore its previous recovery generation.
		_restore_history(quarantine)
		var restore_error: Error = DirAccess.rename_absolute(rollback, backup_path) if had_backup else DirAccess.remove_absolute(backup_path)
		_cleanup_reset_stages([primary_stage, backup_stage])
		if restore_error != OK:
			return _fail("Unable to reset progress; backup recovery requires attention")
		_cleanup_reset_stages([rollback])
		return _fail("Unable to replace progress file")

	_cleanup_reset_stages([primary_stage, backup_stage, rollback, save_path + ".tmp", save_path + ".bak.stage"])
	recovered_backup = false
	recovered_source = ""
	if not quarantine.is_empty():
		_purge_history(quarantine)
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
			levels[id]["wins"] = int(row["wins"])
			levels[id]["best_elapsed"] = float(row["best_elapsed"])
			levels[id]["best_misses"] = int(row["best_misses"])
		result[mode] = {"levels": levels, "badge_earned": data.get("badge_earned") is bool and data["badge_earned"]}
	return result


# Portable backups contain a checksummed JSON payload. The checksum detects
# corruption, not malicious alteration or entitlement authentication.
func backup_byte_limit() -> int:
	return clampi(BACKUP_CONFIG.get("max_backup_bytes"), 65536, 8388608)


func format_backup(snapshot: Dictionary) -> String:
	if not BACKUP_CONFIG.get("enabled"):
		return ""
	var clean: Variant = normalize_snapshot(snapshot)
	if clean == null:
		return ""
	var payload := JSON.stringify(clean, "", true, true)
	var text := JSON.stringify({"format": BACKUP_FORMAT, "version": 1, "created_at": int(Time.get_unix_time_from_system()), "payload": payload, "sha256": payload.sha256_text()}, "", true, true)
	return text if text.to_utf8_buffer().size() <= backup_byte_limit() else ""


func _invalid_backup(message: String) -> Dictionary:
	return {"ok": false, "message": message}


# Accept old snapshots with missing newly introduced fields, but never silently
# discard malformed data that was actually present in an imported backup.
func _preserves(raw: Variant, clean: Variant, depth: int = 0) -> bool:
	if depth > 32:
		return false
	if raw is Dictionary:
		if not clean is Dictionary:
			return false
		for key in raw:
			if not clean.has(key) or not _preserves(raw[key], clean[key], depth + 1):
				return false
		return true
	if raw is Array:
		if not clean is Array or raw.size() != clean.size():
			return false
		for i in raw.size():
			if not _preserves(raw[i], clean[i], depth + 1):
				return false
		return true
	if raw is int or raw is float:
		return (clean is int or clean is float) and float(raw) == float(clean)
	return typeof(raw) == typeof(clean) and raw == clean


func inspect_backup(text: String) -> Dictionary:
	if not BACKUP_CONFIG.get("enabled"):
		return _invalid_backup("Backup and restore is disabled.")
	if text.is_empty() or text.to_utf8_buffer().size() > backup_byte_limit():
		return _invalid_backup("Backup is empty or exceeds the configured size limit.")
	var parser := JSON.new()
	if parser.parse(text) != OK or not parser.data is Dictionary:
		return _invalid_backup("Invalid backup JSON.")
	var raw: Variant = parser.data
	var legacy: bool = not raw.has("format")
	var created_at := 0
	if not legacy:
		if not raw.get("format") is String or raw["format"] != BACKUP_FORMAT or not SESSION_CODEC.number(raw.get("version"), 1, 1, true):
			return _invalid_backup("Unsupported Curious Eyes backup format or version.")
		if not raw.get("payload") is String or not raw.get("sha256") is String or raw["payload"].sha256_text() != raw["sha256"]:
			return _invalid_backup("Backup checksum does not match. The file may be damaged.")
		if not SESSION_CODEC.number(raw.get("created_at"), 0, 253402300799, true):
			return _invalid_backup("Invalid backup creation date.")
		created_at = int(raw["created_at"])
		if parser.parse(raw["payload"]) != OK:
			return _invalid_backup("Invalid backup payload.")
		raw = parser.data
	else:
		if not SESSION_CODEC.number(raw.get("schema_version"), 1, 1, true):
			return _invalid_backup("Unsupported progress version.")
	var normalized: Variant = normalize_snapshot(raw)
	if normalized == null or not SESSION_CODEC.ids(raw.get("completed")):
		return _invalid_backup("Invalid progress data or unsupported save version.")
	for key in raw:
		if not key in ["schema_version", "completed", "earned_worlds", "earned_badges", "unfinished", "mode_results", "daily", "statistics", "world_unlocks"] or not _preserves(raw[key], normalized[key]):
			return _invalid_backup("Backup contains invalid or unsupported data: " + str(key))
	return {"ok": true, "message": "", "snapshot": normalized, "created_at": created_at, "legacy": legacy, "summary": summarize(normalized)}


func summarize(data: Dictionary) -> Dictionary:
	return {"levels": data.get("completed", []).size(), "worlds": data.get("earned_worlds", []).size(), "badges": data.get("earned_badges", []).size(), "sessions": data.get("unfinished", {}).size(), "daily": data.get("daily", {}).get("history", {}).size(), "runs": STATS.totals(STATS.normalize(data.get("statistics", {})))["wins"], "unlocks": data.get("world_unlocks", {}).size()}


func _history_dir() -> String:
	return save_path + ".recovery"


func _valid_history_key(key: String) -> bool:
	return key.length() == 31 and key.begins_with("point-") and key.ends_with(".json") and key.substr(6, 20).is_valid_int() and not key.substr(6, 20).begins_with("-") and not key.substr(6, 20).begins_with("+")


func _history_keys() -> Array[String]:
	var keys: Array[String] = []
	if DirAccess.dir_exists_absolute(_history_dir()):
		for file in DirAccess.get_files_at(_history_dir()):
			if _valid_history_key(file):
				keys.append(file)
	keys.sort()
	keys.reverse()
	return keys


func inspect_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _invalid_backup("Couldn't read the backup file.")
	if file.get_length() > backup_byte_limit():
		file.close()
		return _invalid_backup("Backup exceeds the configured size limit.")
	var text := file.get_as_text()
	file.close()
	return inspect_backup(text)


func inspect_recovery(key: String) -> Dictionary:
	if not _valid_history_key(key):
		return _invalid_backup("Invalid recovery point.")
	return inspect_file(_history_dir().path_join(key))


func list_recovery_points() -> Array[Dictionary]:
	var points: Array[Dictionary] = []
	for key in _history_keys():
		var point := inspect_recovery(key)
		if point["ok"]:
			points.append({"key": key, "created_at": point["created_at"], "summary": point["summary"]})
	return points


func record_recovery(snapshot: Dictionary, force: bool = true) -> bool:
	last_backup_error = ""
	if not BACKUP_CONFIG.get("enabled"):
		last_backup_error = "Backup and restore is disabled."
		return false
	var keys := _history_keys()
	var now := int(Time.get_unix_time_from_system())
	if not force and not keys.is_empty():
		var latest := inspect_recovery(keys[0])
		if latest["ok"]:
			var elapsed: int = now - int(latest["created_at"])
			if latest["snapshot"] == snapshot or (elapsed >= 0 and elapsed < clampi(BACKUP_CONFIG.get("automatic_interval_minutes"), 0, 1440) * 60):
				return true
	var text := format_backup(snapshot)
	if text.is_empty() or not inspect_backup(text)["ok"]:
		last_backup_error = "Couldn't create a valid recovery point."
		return false
	if not DirAccess.dir_exists_absolute(_history_dir()) and DirAccess.make_dir_absolute(_history_dir()) != OK:
		last_backup_error = "Couldn't create the recovery directory."
		return false
	var sequence := int(Time.get_unix_time_from_system() * 1000.0)
	if not keys.is_empty():
		sequence = maxi(sequence, int(keys[0].substr(6, 20)) + 1)
	var path := _history_dir().path_join("point-%020d.json" % sequence)
	var stage := path + ".tmp"
	var file := FileAccess.open(stage, FileAccess.WRITE)
	if file == null:
		last_backup_error = "Couldn't write a recovery point."
		return false
	file.store_string(text)
	file.flush()
	var result := file.get_error()
	file.close()
	if result != OK or not inspect_file(stage)["ok"] or DirAccess.rename_absolute(stage, path) != OK:
		_cleanup_reset_stages([stage])
		last_backup_error = "Couldn't commit the recovery point."
		return false
	keys = _history_keys()
	for key in keys.slice(clampi(BACKUP_CONFIG.get("max_recovery_points"), 1, 20)):
		if DirAccess.remove_absolute(_history_dir().path_join(key)) != OK:
			last_backup_error = "An old recovery point couldn't be removed."
	return true


func restore_snapshot(incoming: Dictionary, current: Dictionary) -> bool:
	var reviewed := inspect_backup(JSON.stringify(incoming, "", true, true))
	if not reviewed["ok"]:
		return _fail("Invalid restore snapshot")
	# The current in-memory snapshot is protected even if not yet auto-saved.
	if not record_recovery(current):
		return _fail("Restore cancelled: " + last_backup_error)
	return _replace_generations(reviewed["snapshot"], false)


func _restore_history(quarantine: String) -> void:
	if not quarantine.is_empty() and DirAccess.rename_absolute(quarantine, _history_dir()) != OK:
		push_warning("Could not restore previous recovery history after a failed reset.")


func _purge_history(quarantine: String) -> void:
	for file in DirAccess.get_files_at(quarantine):
		if _valid_history_key(file) or (file.ends_with(".tmp") and _valid_history_key(file.trim_suffix(".tmp"))):
			DirAccess.remove_absolute(quarantine.path_join(file))
	DirAccess.remove_absolute(quarantine)
