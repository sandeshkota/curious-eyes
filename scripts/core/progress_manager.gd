extends Node

signal progress_changed
const CONFIG = preload("res://resources/game_config.tres")
var completed: Dictionary = {}
var dirty: bool = false

func _ready() -> void:
	# Standalone regression suites must never read or write player progress.
	if not OS.get_cmdline_args().has("--script"):
		reload_progress()

func reload_progress() -> void:
	completed.clear()
	dirty = false
	if CONFIG.persistent_progress_enabled:
		for id in SaveManager.load_progress().get("completed", []):
			completed[id] = true
	progress_changed.emit()

func is_completed(level_id: String) -> bool:
	return completed.has(level_id)

func completed_count(category_id: String) -> int:
	var count := 0
	for entry in LevelManager.get_levels(category_id, true):
		if is_completed(str(entry.get("id", ""))):
			count += 1
	return count

func is_world_completed(category_id: String) -> bool:
	var count := LevelManager.get_level_count(category_id, true)
	return count > 0 and completed_count(category_id) == count

func is_unlocked(category_id: String, level_id: String) -> bool:
	var previous := ""
	for entry in LevelManager.get_levels(category_id, true):
		var id := str(entry.get("id", ""))
		if id == level_id:
			return not CONFIG.sequential_level_unlocking or previous.is_empty() or is_completed(previous) or is_completed(id)
		previous = id
	return false

func mark_completed(category_id: String, level_id: String) -> bool:
	var valid := false
	for entry in LevelManager.get_levels(category_id, true):
		if entry.get("id") == level_id:
			valid = true
			break
	if not valid:
		return false
	if not is_completed(level_id):
		completed[level_id] = true
		dirty = true
		progress_changed.emit()
	if CONFIG.automatic_progress_save:
		return flush_progress()
	return true

func flush_progress() -> bool:
	if not dirty or not CONFIG.persistent_progress_enabled or OS.get_cmdline_args().has("--script"):
		return true
	if SaveManager.save_progress(completed.keys()):
		dirty = false
		return true
	return false

func next_adventure() -> Dictionary:
	for category in LevelManager.get_categories(true):
		var cid := str(category.get("id", ""))
		for entry in LevelManager.get_levels(cid, true):
			var id := str(entry.get("id", ""))
			if not is_completed(id) and is_unlocked(cid, id):
				return {"category_id": cid, "level_id": id}
	return {}

func select_continue() -> bool:
	var next := next_adventure()
	if next.is_empty():
		return LevelManager.select_first_available_level()
	return LevelManager.select_level(next["category_id"], next["level_id"])

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if CONFIG.automatic_progress_save:
			flush_progress()
