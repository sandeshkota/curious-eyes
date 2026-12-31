extends Node

signal progress_changed
const CONFIG = preload("res://resources/game_config.tres")
const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")
var completed: Dictionary = {}
# Rewards share the same atomic snapshot and backup as level progress.
# Historical trophies and badges are retained even when content expands.
var earned_worlds: Dictionary = {}
var earned_badges: Dictionary = {}
var dirty: bool = false

func _ready() -> void:
	LevelManager.registry_loaded.connect(_on_registry_loaded)
	# Standalone regression suites must never read or write player progress.
	if not OS.get_cmdline_args().has("--script"):
		reload_progress()

func reload_progress() -> void:
	completed.clear()
	earned_worlds.clear()
	earned_badges.clear()
	dirty = false
	if bool(CONFIG.get("persistent_progress_enabled")):
		var saved: Dictionary = SaveManager.load_progress()
		for id in saved.get("completed", []):
			completed[id] = true
		for id in saved.get("earned_worlds", []):
			earned_worlds[id] = true
		for id in saved.get("earned_badges", []):
			earned_badges[id] = true
	# Backfill rewards for players upgrading from the old v1 format.
	_reconcile_rewards()
	progress_changed.emit()
	if bool(CONFIG.get("automatic_progress_save")):
		flush_progress()


func _on_registry_loaded() -> void:
	_reconcile_rewards()
	progress_changed.emit()
	if bool(CONFIG.get("automatic_progress_save")):
		flush_progress()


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
			return not bool(CONFIG.get("sequential_level_unlocking")) or previous.is_empty() or is_completed(previous) or is_completed(id)
		previous = id
	return false

func mark_completed(category_id: String, level_id: String) -> bool:
	return bool(mark_completed_with_rewards(category_id, level_id).get("save_ok", false))


# Atomic logical completion; the returned delta is unique to this call.
# Replaying an already-completed level cannot farm stars, trophies or badges.
func mark_completed_with_rewards(category_id: String, level_id: String) -> Dictionary:
	var result := {
		"accepted": false,
		"save_ok": false,
		"new_level": false,
		"stars_earned": 0,
		"worlds_earned": [],
		"badges_earned": []
	}
	var valid := false
	for entry in LevelManager.get_levels(category_id, true):
		if entry.get("id") == level_id:
			valid = true
			break
	if not valid:
		return result

	result["accepted"] = true
	if not is_completed(level_id):
		completed[level_id] = true
		dirty = true
		result["new_level"] = true
		result["stars_earned"] = REWARD_CATALOG.STARS_PER_LEVEL

	var delta := _reconcile_rewards()
	result["worlds_earned"] = delta["worlds_earned"]
	result["badges_earned"] = delta["badges_earned"]
	if result["new_level"] or not delta["worlds_earned"].is_empty() or not delta["badges_earned"].is_empty():
		progress_changed.emit()
	result["save_ok"] = flush_progress() if bool(CONFIG.get("automatic_progress_save")) else true
	return result


func _reconcile_rewards() -> Dictionary:
	var new_worlds: Array[String] = []
	var new_badges: Array[String] = []
	# No trophy for empty/disabled worlds. A trophy already earned is a
	# permanent collectible even if more levels are added later.
	for category in LevelManager.get_categories(true):
		var id := str(category.get("id", ""))
		if not earned_worlds.has(id) and is_world_completed(id):
			earned_worlds[id] = true
			new_worlds.append(id)
	for id in REWARD_CATALOG.eligible_badges(completed.size(), earned_worlds.size()):
		if not earned_badges.has(id):
			earned_badges[id] = true
			new_badges.append(id)
	if not new_worlds.is_empty() or not new_badges.is_empty():
		dirty = true
	return {"worlds_earned": new_worlds, "badges_earned": new_badges}


func flush_progress() -> bool:
	if not dirty or not bool(CONFIG.get("persistent_progress_enabled")) or OS.get_cmdline_args().has("--script"):
		return true
	if SaveManager.save_progress(completed.keys(), earned_worlds.keys(), earned_badges.keys()):
		dirty = false
		return true
	return false


func star_count() -> int:
	return completed.size() * REWARD_CATALOG.STARS_PER_LEVEL


func trophy_count() -> int:
	return earned_worlds.size()


func has_world_trophy(category_id: String) -> bool:
	return earned_worlds.has(category_id)


func has_achievement(id: String) -> bool:
	return earned_badges.has(id)


func get_achievement_rows() -> Array[Dictionary]:
	# Do not tease impossible goals before their content exists. Retain all
	# previously earned badges, and surface future goals as levels are added.
	var possible_levels: Dictionary = completed.duplicate()
	var possible_worlds: Dictionary = earned_worlds.duplicate()
	for category in LevelManager.get_categories(true):
		var category_id := str(category.get("id", ""))
		var levels := LevelManager.get_levels(category_id, true)
		if not levels.is_empty():
			possible_worlds[category_id] = true
		for level in levels:
			possible_levels[str(level.get("id", ""))] = true

	var rows: Array[Dictionary] = []
	for definition in REWARD_CATALOG.get_definitions():
		var id := str(definition["id"])
		var is_levels: bool = definition["metric"] == "levels"
		var goal := int(definition["goal"])
		var earned := has_achievement(id)
		var capacity := possible_levels.size() if is_levels else possible_worlds.size()
		if not earned and capacity < goal:
			continue
		var count := completed.size() if is_levels else earned_worlds.size()
		var row: Dictionary = definition.duplicate(true)
		row["earned"] = earned
		row["progress"] = goal if earned else mini(count, goal)
		rows.append(row)
	return rows


func achievement_count() -> int:
	var count := 0
	for definition in REWARD_CATALOG.get_definitions():
		if has_achievement(str(definition["id"])):
			count += 1
	return count


func get_world_reward_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var seen: Dictionary = {}
	for category in LevelManager.get_categories(true):
		var id := str(category.get("id", ""))
		var count := LevelManager.get_level_count(id, true)
		if count == 0 and not has_world_trophy(id):
			continue
		seen[id] = true
		rows.append({
			"id": id, "title": str(category.get("name", id.capitalize())),
			"goal": count, "progress": completed_count(id),
			"earned": has_world_trophy(id), "archived": count == 0
		})
	# An older trophy should not disappear just because a category is
	# temporarily disabled or no longer in the current registry.
	for id in earned_worlds:
		if seen.has(id):
			continue
		var previous := LevelManager.get_category(str(id))
		rows.append({
			"id": str(id), "title": str(previous.get("name", str(id).capitalize())),
			"goal": 0, "progress": 0, "earned": true, "archived": true
		})
	return rows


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
		if bool(CONFIG.get("automatic_progress_save")):
			flush_progress()


# Only the explicit confirmed settings action calls this. Keep the in-memory
# snapshot untouched until the primary and recovery saves are durably cleared.
func reset_progress() -> bool:
	if not SaveManager.reset_progress():
		return false
	completed.clear()
	earned_worlds.clear()
	earned_badges.clear()
	dirty = false
	LevelManager.select_first_available_level()
	progress_changed.emit()
	return true
