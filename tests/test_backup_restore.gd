extends SceneTree

const PATH := "user://test_step7172_backup86.json"
const SETTINGS := "user://test_step7172_backup86_settings.cfg"
const UNLOCKS := "user://test_step7172_backup86_unlocks.cfg"
const STATS = preload("res://scripts/core/player_statistics.gd")
var config = load("res://resources/backup_config.tres")
var save
var progress
var levels
var settings
var nav
var passed := 0
var failed := 0
var expected := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	expected += 1
	if ok:
		passed += 1
		print("PASS: ", message)
	else:
		failed += 1
		print("FAIL: ", message)

func settle() -> void:
	for i in range(12):
		await process_frame

func write(path: String, data: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(data)
		file.close()

func clean() -> void:
	var dir := PATH + ".recovery"
	if DirAccess.dir_exists_absolute(dir):
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
	for base in [PATH, SETTINGS, UNLOCKS]:
		for suffix in ["", ".bak", ".tmp", ".reset.tmp", ".reset.bak.tmp", ".reset.rollback"]:
			if FileAccess.file_exists(base + suffix):
				DirAccess.remove_absolute(base + suffix)

func _run() -> void:
	root.size = Vector2i(540, 960)
	await settle()
	save = root.get_node("SaveManager")
	progress = root.get_node("ProgressManager")
	levels = root.get_node("LevelManager")
	settings = root.get_node("SettingsManager")
	nav = root.get_node("NavigationManager")
	clean()
	save.save_path = PATH
	settings.save_path = SETTINGS
	levels.unlock_save_path = UNLOCKS
	levels.reload_world_unlocks()
	settings.reset_defaults()
	progress._test_session_disk_writes = true
	progress.reload_progress()
	check(progress.backup_available(), "Backup feature enabled")
	check(save.reset_progress(), "Empty fixture")
	check(save.save_progress(["level_001"]), "Initial progress committed")
	check(save.list_recovery_points().size() == 1, "First save creates automatic recovery point")
	check(save.save_progress(["level_001", "level_002"]), "Second progress committed")
	check(save.list_recovery_points().size() == 1, "Automatic interval prevents excessive copies")
	progress.reload_progress()
	var original: Dictionary = progress.backup_snapshot()
	var path_before := FileAccess.get_file_as_string(PATH)
	var text: String = progress.export_backup_text()
	check(not text.is_empty(), "Portable file generated")
	var reviewed: Dictionary = save.inspect_backup(text)
	check(reviewed["ok"] and not reviewed["legacy"], "Versioned file validates")
	check(reviewed.get("snapshot", {}) == original, "Round trip includes every progress field")
	check(reviewed["summary"]["levels"] == 2, "Preview reports incoming progress")
	check(FileAccess.get_file_as_string(PATH) == path_before, "Preview never writes progress")
	var envelope: Dictionary = JSON.parse_string(text)
	envelope["version"] = 99
	check(not save.inspect_backup(JSON.stringify(envelope))["ok"], "Future backup version rejected")
	envelope["version"] = 1
	envelope["payload"] += " "
	check(not save.inspect_backup(JSON.stringify(envelope))["ok"], "Checksum mismatch rejected")
	check(not save.inspect_backup("garbage")["ok"], "Invalid JSON rejected")
	check(not save.inspect_backup("")["ok"], "Empty input rejected")
	check(not save.inspect_backup("x".repeat(save.backup_byte_limit() + 1))["ok"], "Oversize input rejected before parsing")
	for bad in [
		{"schema_version": 2, "completed": []},
		{"schema_version": 1, "completed": [1]},
		{"schema_version": 1, "completed": ["a", "a"]},
		{"schema_version": 1, "completed": [], "unfinished": {"bad": {}}},
		{"schema_version": 1, "completed": [], "earned_badges": [false]},
		{"schema_version": 1, "completed": [], "statistics": {"version": 3}},
		{"schema_version": 1, "completed": [], "world_unlocks": {"x": "bad"}},
		{"schema_version": 1, "completed": [], "mode_results": {"classic": {"levels": {}, "badge_earned": "bad"}}},
		{"schema_version": 1, "completed": [], "daily": {"history": "bad"}}
	]:
		check(not save.inspect_backup(JSON.stringify(bad))["ok"], "Malformed field rejected: " + str(bad.keys()))
	var legacy: Dictionary = save.inspect_backup('{"schema_version":1,"completed":["level_001"]}')
	check(legacy["ok"] and legacy["legacy"] and legacy["snapshot"]["statistics"] == STATS.empty(), "Legacy raw v1 snapshot migrates")
	check(not save.inspect_recovery("../progress_v1.json")["ok"], "History path traversal rejected")
	# Valid portable snapshot with real stats, sessions, daily and mode history.
	var rich: Dictionary = original.duplicate(true)
	rich["unfinished"] = {"level_001": {"fingerprint": "a".sha256_text(), "found": ["apple_01"], "hinted": [], "hints_used": 0, "elapsed": 1.5, "zoom": 1.25, "center": [0.4, 0.5], "updated": 100.0}}
	rich["mode_results"] = {"classic": {"levels": {"level_001": {"wins": 2, "best_elapsed": 3.125, "best_misses": 0}}, "badge_earned": false}}
	rich["daily"] = {"active": {}, "history": {"2026-12-31": {"day": "2026-12-31", "category_id": "everyday_world", "level_id": "level_001", "name": "Garden", "signature": "garden".sha256_text(), "targets": 4, "elapsed": 2.5, "misses": 0, "hints": 0}}, "badges": []}
	STATS.add_attempt(rich["statistics"], {"mode": "classic", "level_id": "level_001", "name": "Garden", "difficulty": "Explorer", "signature": "garden".sha256_text(), "targets": 4, "day": "", "found": 4, "elapsed": 3.125, "search_seconds": 3.125, "misses": 0, "hints": 0}, true)
	var rich_review: Dictionary = save.inspect_backup(save.format_backup(rich))
	check(rich_review["ok"] and rich_review["summary"]["sessions"] == 1 and rich_review["summary"]["daily"] == 1 and rich_review["summary"]["runs"] == 1, "Sessions, records, modes and daily data survive transport")
	# Modify fixture categories in memory only.
	var categories: Array = levels.get_categories(false)
	var code_hash := "BACKUP86".sha256_text()
	var category_id: String = categories[0]["id"]
	categories[0]["unlock_code_hash"] = code_hash
	levels._categories.assign(categories)
	rich["world_unlocks"] = {category_id: code_hash, "unknown_world": "a".sha256_text()}
	rich_review = save.inspect_backup(save.format_backup(rich))
	var preferences_before: String = FileAccess.get_file_as_string(SETTINGS)
	check(progress.restore_backup_snapshot(rich_review["snapshot"]), "Confirmed restore commits a valid rich snapshot")
	check(progress.unfinished.size() == 1 and progress.daily_data["history"].size() == 1 and progress.statistics["records"].size() == 1 and progress.mode_results.size() == 1, "Restored state visible in memory")
	check(save._read(PATH)["completed"] == save._read(PATH + ".bak")["completed"] and save._read(PATH)["statistics"] == save._read(PATH + ".bak")["statistics"] and save._read(PATH)["daily"]["history"] == save._read(PATH + ".bak")["daily"]["history"], "Both live generations contain restored state (new rewards may be reconciled)")
	check(levels.is_category_available(levels.get_category(category_id)) and not levels.backup_world_unlocks().has("unknown_world"), "Only matching world code grants applied")
	levels.reload_world_unlocks()
	progress.reload_progress()
	check(levels.is_category_available(levels.get_category(category_id)), "Imported grant survives progress reload")
	check(FileAccess.get_file_as_string(SETTINGS) == preferences_before, "Restore preserves settings")
	check(save.list_recovery_points().size() >= 2, "Pre-restore snapshot protected in history")
	var before_failure: Dictionary = progress.backup_snapshot()
	var before_disk := FileAccess.get_file_as_string(PATH)
	DirAccess.make_dir_absolute(PATH + ".reset.tmp")
	check(not progress.restore_backup_snapshot(legacy["snapshot"]), "Injected write failure rejects restore")
	DirAccess.remove_absolute(PATH + ".reset.tmp")
	check(progress.backup_snapshot() == before_failure and FileAccess.get_file_as_string(PATH) == before_disk, "Failed restore preserves memory and primary")
	check(progress.restore_backup_snapshot(legacy["snapshot"]), "Older snapshot restores")
	check(progress.completed.size() == 1 and progress.statistics["records"].is_empty(), "Restore replaces rather than merges play progress")
	check(levels.is_category_available(levels.get_category(category_id)), "Older backup does not revoke local grant")
	config.max_recovery_points = 3
	for i in range(5):
		check(progress.create_recovery_point(), "Manual point " + str(i + 1))
	check(save.list_recovery_points().size() == 3, "Retention prunes oldest points")
	var newest: String = save.list_recovery_points()[0]["key"]
	var latest: Dictionary = save.inspect_recovery(newest)["snapshot"]
	write(PATH + ".recovery/" + newest, "invalid")
	write(PATH, "invalid")
	write(PATH + ".bak", "invalid")
	check(save.load_progress()["completed"] == latest["completed"] and save.recovered_backup and save.recovered_source == "automatic recovery history", "Corrupt generations and newest point fall back to valid older point")
	check(save.list_recovery_points().size() == 2, "Corrupt point omitted from history")
	check(progress.reset_progress(), "Reset clears both generations and history")
	check(save.list_recovery_points().is_empty() and not DirAccess.dir_exists_absolute(PATH + ".recovery"), "Reset removes active recovery directory")
	check(save.load_progress()["completed"].is_empty() and save._read(PATH + ".bak")["completed"].is_empty(), "Reset cannot resurrect previous play progress")
	check(levels.is_category_available(levels.get_category(category_id)), "Reset preserves imported code grants")
	config.automatic_backups_enabled = false
	check(save.save_progress(["level_001"], [], [], {}, {}, {}, {}, levels.backup_world_unlocks()) and save.list_recovery_points().is_empty(), "Automatic backups independently configurable")
	progress.reload_progress()
	check(progress.create_recovery_point(), "Manual recovery available when automation disabled")
	config.automatic_backups_enabled = true
	check(nav.navigate_to_root("home"), "Home opened")
	await settle()
	check(nav.navigate_to("settings"), "Settings opened")
	await settle()
	var menu = current_scene
	menu._set_group_expanded("advanced", true)
	menu._set_group_expanded("data", true)
	check(menu.backup_button.is_visible_in_tree(), "Backup entry is nested under Advanced Saved data")
	menu.backup_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "backup", "Settings opens backup screen")
	if nav.get_current_screen_id() != "backup":
		finish()
		return
	var screen = current_scene
	check(screen.back_button.is_visible_in_tree() and screen.recovery_list.get_child_count() > 0, "Backup screen has history and bottom back button")
	check(screen.get_rect().size.x >= 540, "Portrait layout initialized")
	screen.review_backup(save.inspect_backup("invalid"))
	check(not screen.modal.visible and screen.status.visible, "Invalid input displays error without confirmation")
	screen.review_backup(save.inspect_backup(text))
	check(screen.modal.visible and not screen.pending_snapshot.is_empty(), "Valid backup shows confirmation")
	nav.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await settle()
	check(not screen.modal.visible and screen.pending_snapshot.is_empty() and progress.completed.size() == 1, "Android Back cancels restore without changes")
	screen.review_backup(save.inspect_backup(text))
	screen.modal.action_button.pressed.emit()
	await settle()
	check(not screen.modal.visible and progress.completed.size() == 2, "Confirmation restores and refreshes screen")
	screen.handle_system_back()
	await settle()
	check(nav.get_current_screen_id() == "settings", "Back returns to Settings")
	finish()

func finish() -> void:
	config.max_recovery_points = 5
	config.automatic_backups_enabled = true
	clean()
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", expected)
	quit(0 if failed == 0 else 1)
