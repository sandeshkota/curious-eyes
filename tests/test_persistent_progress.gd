extends SceneTree

var passed := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)

func _run() -> void:
	await process_frame
	var progress = root.get_node("ProgressManager")
	var save = root.get_node("SaveManager")
	save.save_path = "user://test_step61_progress.json"
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(save.save_path + suffix):
			DirAccess.remove_absolute(save.save_path + suffix)
	progress.reload_progress()
	check(progress.completed.is_empty(), "Fresh progress")
	check(progress.is_unlocked("everyday_world", "level_001"), "First unlocked")
	check(not progress.is_unlocked("everyday_world", "level_002"), "Second locked")
	check(progress.is_unlocked("nature_adventures", "level_004"), "Independent world")
	check(not progress.mark_completed("everyday_world", "unknown"), "Unknown rejected")
	check(progress.mark_completed("everyday_world", "level_001"), "Completion")
	check(progress.is_unlocked("everyday_world", "level_002"), "Next unlocked")
	check(progress.next_adventure().get("level_id") == "level_002", "Continue")
	check(save.save_progress(progress.completed.keys()), "Write")
	progress.reload_progress()
	check(progress.is_completed("level_001"), "Reload")
	check(progress.mark_completed("everyday_world", "level_001") and progress.completed_count("everyday_world") == 1, "Idempotent")
	check(progress.mark_completed("everyday_world", "level_002"), "Second complete")
	check(save.save_progress(progress.completed.keys()), "Backup write")
	var file := FileAccess.open(save.save_path, FileAccess.WRITE)
	file.store_string("broken")
	file.close()
	progress.reload_progress()
	check(save.recovered_backup and progress.is_completed("level_001") and not progress.is_completed("level_002"), "Backup recovery")
	progress.mark_completed("everyday_world", "level_002")
	progress.mark_completed("everyday_world", "level_003")
	check(progress.is_world_completed("everyday_world"), "World completed")
	check(progress.next_adventure().get("level_id") == "level_004", "Next world")
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(save.save_path + suffix):
			DirAccess.remove_absolute(save.save_path + suffix)
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 and passed == 16 else 1)
