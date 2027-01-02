extends Node

signal progress_changed
const LIFECYCLE_CONFIG = preload("res://resources/lifecycle_config.tres")
const STATS = preload("res://scripts/core/player_statistics.gd")
var statistics: Dictionary = STATS.empty()
const DAILY_TEXTURES = preload("res://scripts/core/texture_service.gd")
const DAILY = preload("res://scripts/core/daily_challenge.gd")
var daily_data: Dictionary = DAILY.normalize({})
const CONFIG = preload("res://resources/game_config.tres")
const SESSION_CODEC = preload("res://scripts/core/session_codec.gd")
const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")
const MODES = preload("res://resources/gameplay_modes.tres")
var mode_results: Dictionary = {}
var completed: Dictionary = {}
var unfinished: Dictionary = {}
# Rewards share the same atomic snapshot and backup as level progress.
# Historical trophies and badges are retained even when content expands.
var earned_worlds: Dictionary = {}
var earned_badges: Dictionary = {}
var dirty: bool = false
var _test_session_disk_writes: bool = false

func _ready() -> void:
	LevelManager.registry_loaded.connect(_on_registry_loaded)
	# Standalone regression suites must never read or write player progress.
	if not OS.get_cmdline_args().has("--script"):
		reload_progress()

func reload_progress() -> void:
	completed.clear()
	unfinished.clear()
	mode_results.clear()
	daily_data = DAILY.normalize({})
	statistics = STATS.empty()
	earned_worlds.clear()
	earned_badges.clear()
	dirty = false
	if bool(CONFIG.get("persistent_progress_enabled")):
		var saved: Dictionary = SaveManager.load_progress()
		# Schedule a fresh primary from the last valid committed generation.
		# Never reload over a live session on app resume.
		dirty = SaveManager.recovered_backup and bool(LIFECYCLE_CONFIG.get("repair_recovered_progress"))
		LevelManager.apply_backup_unlocks(saved.get("world_unlocks", {}))
		unfinished = saved.get("unfinished", {}).duplicate(true)
		mode_results = saved.get("mode_results", {}).duplicate(true)
		daily_data = DAILY.normalize(saved.get("daily", {}))
		statistics = STATS.normalize(saved.get("statistics", {}))
		for id in saved.get("completed", []):
			completed[id] = true
		for id in saved.get("earned_worlds", []):
			earned_worlds[id] = true
		for id in saved.get("earned_badges", []):
			earned_badges[id] = true
	# Backfill rewards for players upgrading from the old v1 format.
	_reconcile_rewards()
	_reconcile_daily_rewards()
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

# Compute the same sequential policy once for a whole row rather than
# copying the entire category for every tile (quadratic with long worlds).
func unlocked_levels(category_id: String) -> Dictionary:
	var result := {}
	var previous := ""
	var sequential := bool(CONFIG.get("sequential_level_unlocking"))
	for entry in LevelManager.get_levels(category_id, true):
		var id := str(entry.get("id", ""))
		result[id] = not sequential or previous.is_empty() or is_completed(previous) or is_completed(id)
		previous = id
	return result


func mark_completed(category_id: String, level_id: String) -> bool:
	return bool(mark_completed_with_rewards(category_id, level_id).get("save_ok", false))


# Atomic logical completion; the returned delta is unique to this call.
# Replaying an already-completed level cannot farm stars, trophies or badges.
func mark_completed_with_rewards(category_id: String, level_id: String, gameplay_mode: String = "classic", stats: Dictionary = {}) -> Dictionary:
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
	if not valid or not MODES.valid_mode(gameplay_mode):
		return result

	result["accepted"] = true
	if unfinished.erase(SESSION_CODEC.key(level_id, gameplay_mode)):
		dirty = true
	if MODES.rules(gameplay_mode)["campaign_credit"] and not is_completed(level_id):
		completed[level_id] = true
		dirty = true
		result["new_level"] = true
		result["stars_earned"] = REWARD_CATALOG.STARS_PER_LEVEL

	if not stats.is_empty():
		var data: Dictionary = mode_results.get(gameplay_mode, {"levels": {}, "badge_earned": false})
		var levels: Dictionary = data["levels"]
		var previous: Dictionary = levels.get(level_id, {})
		var elapsed := maxf(0.0, float(stats.get("elapsed", 0)))
		var misses := maxi(0, int(stats.get("misses", 0)))
		levels[level_id] = {"wins": mini(1000000000, int(previous.get("wins", 0)) + 1), "best_elapsed": minf(elapsed, float(previous.get("best_elapsed", elapsed))), "best_misses": mini(misses, int(previous.get("best_misses", misses)))}
		var goal: int = MODES.rules(gameplay_mode)["achievement_goal"]
		if goal > 0 and levels.size() >= goal and not data["badge_earned"]:
			data["badge_earned"] = true
			result["mode_badge"] = MODES.rules(gameplay_mode)["label"] + " Master"
		mode_results[gameplay_mode] = data
		dirty = true
	result["statistics"] = _record_attempt(stats, level_id, gameplay_mode, true)
	var delta := _reconcile_rewards()
	result["worlds_earned"] = delta["worlds_earned"]
	result["badges_earned"] = delta["badges_earned"]
	if not stats.is_empty() or result["new_level"] or not delta["worlds_earned"].is_empty() or not delta["badges_earned"].is_empty():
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
	if not dirty or not bool(CONFIG.get("persistent_progress_enabled")):
		return true
	# Opt in only from the isolated Step 72 test fixture; other suites retain
	# their original in-memory behavior and cannot write the real player save.
	if OS.get_cmdline_args().has("--script") and (not _test_session_disk_writes or not SaveManager.save_path.begins_with("user://test_step7172_")):
		return true
	if SaveManager.save_progress(completed.keys(), earned_worlds.keys(), earned_badges.keys(), unfinished, mode_results, daily_data, statistics, LevelManager.backup_world_unlocks()):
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


func mode_completed(level_id: String, mode: String) -> bool:
	return is_completed(level_id) if mode == "classic" else mode_results.get(mode, {}).get("levels", {}).has(level_id)

func mode_completed_count(category_id: String, mode: String) -> int:
	var count := 0
	for entry in LevelManager.get_levels(category_id, true):
		if mode_completed(str(entry["id"]), mode):
			count += 1
	return count

func next_adventure() -> Dictionary:
	var mode: String = MODES.selected(SettingsManager.gameplay_mode)
	for category in LevelManager.get_categories(true):
		var cid := str(category.get("id", ""))
		for entry in LevelManager.get_levels(cid, true):
			var id := str(entry.get("id", ""))
			if not mode_completed(id, mode) and is_unlocked(cid, id) and (not entry.get("remote_content", false) or FileAccess.file_exists(str(entry.get("path", "")))):
				return {"category_id": cid, "level_id": id}
	return {}

func select_continue() -> bool:
	var next := latest_unfinished()
	if next.is_empty():
		next = next_adventure()
	if next.is_empty():
		return LevelManager.select_first_available_level()
	return LevelManager.select_level(next["category_id"], next["level_id"])

# Only the explicit confirmed settings action calls this. Keep the in-memory
# snapshot untouched until the primary and recovery saves are durably cleared.
func reset_progress() -> bool:
	if not SaveManager.reset_progress(LevelManager.backup_world_unlocks()):
		return false
	completed.clear()
	unfinished.clear()
	mode_results.clear()
	daily_data = DAILY.normalize({})
	statistics = STATS.empty()
	earned_worlds.clear()
	earned_badges.clear()
	dirty = false
	LevelManager.select_first_available_level()
	progress_changed.emit()
	return true


# Unfinished sessions are stored with the same atomic progress generation.
# Script-based regression tests use the normal in-memory behavior, never
# the player's real save. Practice/standalone levels are excluded by gameplay.
func session_for(level: Dictionary, gameplay_mode: String = "classic") -> Dictionary:
	if not bool(CONFIG.get("unfinished_sessions_enabled")):
		return {}
	return SESSION_CODEC.matching(unfinished, level, gameplay_mode)


func record_session(level: Dictionary, snapshot: Dictionary) -> bool:
	if not bool(CONFIG.get("unfinished_sessions_enabled")):
		return true
	var mode := str(snapshot.get("gameplay_mode", "classic"))
	var id := SESSION_CODEC.key(str(level.get("id", "")), mode)
	var checked: Dictionary = SESSION_CODEC.matching({id: snapshot}, level, mode)
	if checked.is_empty():
		return false
	unfinished[id] = checked
	dirty = true
	return flush_progress() if bool(CONFIG.get("automatic_progress_save")) else true


func discard_session(id: String, gameplay_mode: String = "classic") -> bool:
	id = SESSION_CODEC.key(id, gameplay_mode)
	if not unfinished.has(id):
		return true
	var previous: Dictionary = unfinished[id]
	var was_dirty := dirty
	unfinished.erase(id)
	dirty = true
	if not flush_progress():
		unfinished[id] = previous
		dirty = was_dirty
		return false
	return true


# Find the most recent still playable session, without changing selection
# or exposing disabled/binned levels. An unchanged restored/moved level
# retains its session because the canonical content is independent of category.
func latest_unfinished() -> Dictionary:
	var mode: String = MODES.selected(SettingsManager.gameplay_mode)
	if not bool(CONFIG.get("unfinished_sessions_enabled")) or unfinished.is_empty():
		return {}
	var best := {}
	var newest := -1.0
	for category in LevelManager.get_categories(true):
		var cid := str(category.get("id", ""))
		for entry in LevelManager.get_levels(cid, true):
			var id := str(entry.get("id", ""))
			if not unfinished.has(SESSION_CODEC.key(id, mode)) or not is_unlocked(cid, id):
				continue
			# Parse only entries that have saved sessions, without noisy errors
			# for missing/binned or modified level files.
			var path := str(entry.get("path", ""))
			if not FileAccess.file_exists(path):
				continue
			var level: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if not level is Dictionary or level.get("id") != id:
				continue
			var row := session_for(level, mode)
			if not row.is_empty() and float(row["updated"]) > newest:
				newest = float(row["updated"])
				best = {"category_id": cid, "level_id": id}
	return best


# Daily challenges share atomic storage and reset, but never campaign credit,
# level selection, world trophies, ordinary sessions or gameplay mode records.
func daily_context(day: String = "") -> Dictionary:
	day = DAILY.today() if day.is_empty() else day
	var pinned: Dictionary = daily_data["history"].get(day, {})
	if pinned.is_empty() and daily_data["active"].get("day") == day:
		pinned = daily_data["active"]
	DAILY_TEXTURES.begin_level_batch()
	var result := DAILY.choose(day, LevelManager.get_categories(false), pinned)
	DAILY_TEXTURES.end_level_batch()
	return result


func begin_daily(context: Dictionary) -> bool:
	var meta := DAILY.metadata(context)
	if meta.is_empty() or not DAILY.CONFIG.enabled:
		return false
	if daily_data["history"].has(meta["day"]):
		return daily_data["history"][meta["day"]]["signature"] == meta["signature"]
	var active: Dictionary = daily_data["active"]
	if active.get("day") == meta["day"]:
		return active.get("signature") == meta["signature"] and flush_progress()
	var previous := active.duplicate(true)
	var was_dirty := dirty
	meta["session"] = {}
	daily_data["active"] = meta
	dirty = true
	if not flush_progress():
		daily_data["active"] = previous
		dirty = was_dirty
		return false
	progress_changed.emit()
	return true


func daily_session(context: Dictionary) -> Dictionary:
	var active: Dictionary = daily_data["active"]
	if active.get("day") != context.get("day") or active.get("signature") != context.get("signature"):
		return {}
	return DAILY.matching_session(context, active.get("session", {}))


func record_daily_session(context: Dictionary, row: Dictionary) -> bool:
	var active: Dictionary = daily_data["active"]
	if active.get("day") != context.get("day") or active.get("signature") != context.get("signature"):
		return false
	var checked := DAILY.matching_session(context, row)
	if checked.is_empty():
		return false
	active["session"] = checked
	dirty = true
	return flush_progress() if bool(CONFIG.get("automatic_progress_save")) else true


func discard_daily_session(context: Dictionary) -> bool:
	var active: Dictionary = daily_data["active"]
	if active.get("day") != context.get("day") or active.get("signature") != context.get("signature"):
		return true
	var old: Dictionary = active.get("session", {})
	var was_dirty := dirty
	active["session"] = {}
	dirty = true
	if not flush_progress():
		active["session"] = old
		dirty = was_dirty
		return false
	return true


func complete_daily(context: Dictionary, stats: Dictionary) -> Dictionary:
	var meta := DAILY.metadata(context)
	if meta.is_empty():
		return {"accepted": false, "save_ok": false}
	var day: String = meta["day"]
	var history: Dictionary = daily_data["history"]
	if history.has(day):
		if history[day]["signature"] != meta["signature"]:
			return {"accepted": false, "save_ok": false}
		var recorded := _record_attempt(stats, meta["level_id"], "daily", true, day, meta["signature"])
		if not recorded.is_empty():
			progress_changed.emit()
		return {"accepted": true, "new_day": false, "save_ok": flush_progress(), "daily_badges": [], "statistics": recorded}
	var active: Dictionary = daily_data["active"]
	if active.get("day") != day or active.get("signature") != meta["signature"]:
		return {"accepted": false, "save_ok": false}
	meta.merge({"elapsed": clampf(float(stats.get("elapsed", 0)), 0, 1.0e12), "misses": clampi(int(stats.get("misses", 0)), 0, 1000000000), "hints": clampi(int(stats.get("hints", 0)), 0, 20)})
	history[day] = meta
	daily_data["active"] = {}
	var recorded := _record_attempt(stats, meta["level_id"], "daily", true, day, meta["signature"])
	var earned := _reconcile_daily_rewards()
	dirty = true
	progress_changed.emit()
	return {"accepted": true, "new_day": true, "save_ok": flush_progress(), "daily_badges": earned, "statistics": recorded}


func _reconcile_daily_rewards() -> Array[String]:
	var earned: Array[String] = []
	if DAILY.CONFIG.rewards_enabled and REWARD_CATALOG.enabled():
		for badge in DAILY.badge_rows(daily_data, DAILY.today()):
			if not badge["earned"] and badge["progress"] >= badge["goal"]:
				daily_data["badges"].append(badge["id"])
				earned.append(badge["title"])
	if not earned.is_empty():
		dirty = true
	return earned


# Explicit terminal gameplay data only. Legacy progress APIs never invent
# discoveries, accuracy, elapsed time or hints for historical completions.
func _record_attempt(stats: Dictionary, level_id: String, mode: String, won: bool, day: String = "", signature: String = "") -> Dictionary:
	var row: Variant = stats.get("attempt")
	if not row is Dictionary or not STATS.valid_attempt(row, won) or row["level_id"] != level_id or row["mode"] != mode or row["day"] != day:
		return {}
	if not signature.is_empty() and row.get("signature") != signature:
		return {}
	var result := STATS.add_attempt(statistics, row, won)
	if not result.is_empty():
		dirty = true
	return result


func record_failed_attempt(category_id: String, level_id: String, mode: String, stats: Dictionary, clear_session: bool) -> bool:
	var valid := false
	for entry in LevelManager.get_levels(category_id, true):
		if entry.get("id") == level_id:
			valid = true
			break
	if valid and MODES.valid_mode(mode):
		var recorded := _record_attempt(stats, level_id, mode, false)
		if not recorded.is_empty():
			progress_changed.emit()
	if clear_session and unfinished.erase(SESSION_CODEC.key(level_id, mode)):
		dirty = true
	# Keep the finished run and removed session pending in memory if saving
	# fails. Retrying the flush never adds a second attempt.
	return flush_progress()

 
func backup_available() -> bool:
	return bool(SaveManager.BACKUP_CONFIG.get("enabled")) and bool(CONFIG.get("persistent_progress_enabled"))


func backup_snapshot() -> Dictionary:
	return {"schema_version": 1, "completed": completed.keys(), "earned_worlds": earned_worlds.keys(), "earned_badges": earned_badges.keys(), "unfinished": unfinished.duplicate(true), "mode_results": mode_results.duplicate(true), "daily": daily_data.duplicate(true), "statistics": statistics.duplicate(true), "world_unlocks": LevelManager.backup_world_unlocks()}


func export_backup_text() -> String:
	return SaveManager.format_backup(backup_snapshot()) if backup_available() else ""


func create_recovery_point() -> bool:
	return backup_available() and SaveManager.record_recovery(backup_snapshot())


# Only confirmed restore actions call this. Revalidate the actual snapshot
# before disk writes; don't trust a caller's earlier preview or summary.
func restore_backup_snapshot(snapshot: Dictionary) -> bool:
	if not backup_available():
		return false
	var reviewed: Dictionary = SaveManager.inspect_backup(JSON.stringify(snapshot, "", true, true))
	if not reviewed["ok"]:
		SaveManager.last_error = reviewed["message"]
		return false
	var incoming: Dictionary = reviewed["snapshot"]
	incoming["world_unlocks"] = LevelManager.merge_backup_unlocks(incoming["world_unlocks"])
	if not SaveManager.restore_snapshot(incoming, backup_snapshot()):
		return false
	reload_progress()
	LevelManager.select_first_available_level()
	return true
