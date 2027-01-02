extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")

const CATALOG = preload("res://scripts/core/reward_catalog.gd")
var config = preload("res://resources/game_config.tres")
const PATH = "user://test_step65_rewards.json"
const HOME = "home"
const REWARDS = "rewards"
var passed := 0
var failed := 0
var progress: Node
var save: Node
var manager: Node
var nav: Node
var old_save_path: String
var original_config: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("--- REWARDS AND ACHIEVEMENTS TESTS ---")
	await process_frame
	progress = root.get_node("ProgressManager")
	save = root.get_node("SaveManager")
	manager = root.get_node("LevelManager")
	nav = root.get_node("NavigationManager")
	old_save_path = save.save_path
	save.save_path = PATH
	for key in ["persistent_progress_enabled", "automatic_progress_save", "rewards_enabled", "reward_completion_summary_enabled", "hints_enabled", "hints_per_level", "hint_duration"]:
		original_config[key] = config.get(key)
	config.persistent_progress_enabled = true
	config.automatic_progress_save = true
	config.rewards_enabled = true
	config.reward_completion_summary_enabled = true
	config.hints_enabled = true
	config.hints_per_level = 3
	config.hint_duration = 3.0
	_reset_fixture()

	_test_catalog_and_rewards()
	_test_saves_and_migration()
	_test_future_content()
	_reset_fixture()
	await _test_ui_and_gameplay()
	_finish()


func _test_catalog_and_rewards() -> void:
	_check(CATALOG.STARS_PER_LEVEL == 3, "Three stars per unique level")
	_check(progress.star_count() == 0 and progress.trophy_count() == 0 and progress.achievement_count() == 0, "Fresh collection is empty")
	_check(progress.get_achievement_rows().size() == 4, "Only currently achievable badges shown")
	_check(_row(progress.get_achievement_rows(), "keen_eyes").is_empty(), "Future badge hidden until sufficient content")
	_check(progress.get_world_reward_rows().size() == 2, "Both populated worlds listed")
	_check(progress.get_world_reward_rows()[0]["progress"] == 0, "New world shows zero progress")
	_check(not progress.mark_completed_with_rewards("everyday_world", "missing")["accepted"], "Unknown level rejected")
	_check(not progress.mark_completed_with_rewards("nature_adventures", "level_001")["accepted"], "Wrong category rejected")
	_check(progress.star_count() == 0 and progress.earned_badges.is_empty(), "Invalid completions earn nothing")

	var first: Dictionary = progress.mark_completed_with_rewards("everyday_world", "level_001")
	_check(first["accepted"] and first["save_ok"] and first["new_level"], "First completion accepted")
	_check(first["stars_earned"] == 3 and progress.star_count() == 3, "First level earns three stars")
	_check(first["badges_earned"] == ["first_adventure"] and progress.has_achievement("first_adventure"), "First Adventure badge earned")
	_check(first["worlds_earned"].is_empty() and progress.trophy_count() == 0, "Partial world earns no trophy")
	_check(progress.is_unlocked("everyday_world", "level_002"), "Normal sequential unlock preserved")
	_check(CATALOG.completion_message(first).contains("First Adventure"), "Summary names new badge")
	var replay: Dictionary = progress.mark_completed_with_rewards("everyday_world", "level_001")
	_check(replay["accepted"] and not replay["new_level"] and replay["stars_earned"] == 0, "Replay earns no extra stars")
	_check(replay["worlds_earned"].is_empty() and replay["badges_earned"].is_empty() and CATALOG.completion_message(replay).is_empty(), "Replay has no duplicate award announcement")
	_check(progress.star_count() == 3 and progress.achievement_count() == 1, "Reward totals remain stable")

	var second: Dictionary = progress.mark_completed_with_rewards("everyday_world", "level_002")
	_check(second["stars_earned"] == 3 and second["badges_earned"].is_empty(), "Second distinct level earns stars only")
	_check(_row(progress.get_achievement_rows(), "curious_explorer")["progress"] == 2, "Badge progress increments")
	var third: Dictionary = progress.mark_completed_with_rewards("everyday_world", "level_003")
	_check(third["worlds_earned"] == ["everyday_world"] and progress.has_world_trophy("everyday_world"), "World trophy earned once")
	_check(third["badges_earned"].has("curious_explorer") and third["badges_earned"].has("world_explorer"), "Simultaneous badges awarded")
	_check(progress.star_count() == 9 and progress.trophy_count() == 1 and progress.achievement_count() == 3, "First world totals")
	_check(CATALOG.completion_message(third).contains("New world trophy") and CATALOG.completion_message(third).contains("Curious Explorer"), "Combined star/trophy/badge message")
	_check(progress.mark_completed_with_rewards("everyday_world", "level_003")["worlds_earned"].is_empty(), "World replay does not farm trophies")
	var fourth: Dictionary = progress.mark_completed_with_rewards("nature_adventures", "level_004")
	_check(fourth["worlds_earned"] == ["nature_adventures"] and fourth["badges_earned"] == ["world_wanderer"], "Second world unlocks World Wanderer")
	_check(progress.star_count() == 12 and progress.trophy_count() == 2 and progress.achievement_count() == 4, "All current levels collected")
	var catalog_copy := CATALOG.get_definitions()
	catalog_copy[0]["title"] = "changed"
	_check(CATALOG.get_definition("first_adventure")["title"] == "First Adventure", "Catalog returns independent data")
	var rows: Array[Dictionary] = progress.get_achievement_rows()
	rows[0]["title"] = "changed"
	_check(progress.get_achievement_rows()[0]["title"] == "First Adventure", "Reward rows cannot mutate catalog")

	config.reward_completion_summary_enabled = false
	_check(CATALOG.completion_message(first).is_empty(), "Completion summary can be switched off")
	config.reward_completion_summary_enabled = true
	config.rewards_enabled = false
	_check(not CATALOG.enabled() and CATALOG.completion_message(first).is_empty() and progress.star_count() == 12, "Master switch hides UI without erasing earned data")
	config.rewards_enabled = true


func _test_saves_and_migration() -> void:
	_check(_write_snapshot(), "Save full progress-and-rewards snapshot")
	var data: Dictionary = save.load_progress()
	_check(data["schema_version"] == 1 and data["completed"].size() == 4, "Compatible schema and completed IDs")
	_check(data["earned_worlds"].size() == 2 and data["earned_badges"].size() == 4, "Stable trophy and badge IDs persisted")
	progress.reload_progress()
	_check(progress.star_count() == 12 and progress.trophy_count() == 2 and progress.achievement_count() == 4, "Reload retains totals")
	_check(progress.mark_completed_with_rewards("everyday_world", "level_003")["stars_earned"] == 0, "No duplicate rewards after restart")

	_reset_fixture()
	_write_raw({"schema_version": 1, "completed": ["level_001", "level_001", "level_002", "level_003"]})
	data = save.load_progress()
	_check(data["earned_worlds"].is_empty() and data["earned_badges"].is_empty(), "Legacy file reads without reward fields")
	progress.reload_progress()
	_check(progress.star_count() == 9, "Legacy duplicate level IDs count only once")
	_check(progress.has_world_trophy("everyday_world") and progress.trophy_count() == 1, "Legacy world trophy backfilled")
	_check(progress.has_achievement("first_adventure") and progress.has_achievement("curious_explorer") and progress.has_achievement("world_explorer"), "Legacy milestones backfilled")
	_check(progress.dirty, "Migrated awards marked for persistence")
	_check(_write_snapshot(), "Migrated rewards saved")
	_check(progress.mark_completed_with_rewards("everyday_world", "level_003")["badges_earned"].is_empty(), "Migration does not replay award announcements")

	# Optional reward metadata is independently validated. Invalid entries
	# cannot discard valid completed levels or duplicate historical trophies.
	_write_raw({"schema_version": 1, "completed": ["level_001"], "earned_worlds": [1, false, "", "archived_world", "archived_world"], "earned_badges": "bad"})
	data = save.load_progress()
	_check(data["completed"] == ["level_001"] and data["earned_worlds"] == ["archived_world"] and data["earned_badges"].is_empty(), "Malformed optional reward fields sanitized")
	progress.reload_progress()
	_check(progress.star_count() == 3 and progress.has_world_trophy("archived_world"), "Valid progress and historical trophy preserved")
	_check(_row(progress.get_world_reward_rows(), "archived_world")["archived"], "Archived trophy remains visible")
	_check(progress.has_achievement("first_adventure") and progress.has_achievement("world_explorer"), "Eligible badges recovered from valid facts")

	_reset_fixture()
	for id in ["level_001", "level_002", "level_003"]:
		progress.mark_completed("everyday_world", id)
	_check(_write_snapshot(), "First snapshot available for backup")
	progress.mark_completed("nature_adventures", "level_004")
	_check(_write_snapshot(), "Second snapshot writes backup")
	_write_raw({"schema_version": "broken", "completed": []})
	progress.reload_progress()
	_check(save.recovered_backup and progress.star_count() == 9, "Invalid primary restores previous completed levels")
	_check(progress.trophy_count() == 1 and progress.achievement_count() == 3, "Backup restores matching reward snapshot")
	var good_path: String = save.save_path
	save.save_path = "user://nonexistent_step65_folder/progress.json"
	_check(not save.save_progress(progress.completed.keys(), progress.earned_worlds.keys(), progress.earned_badges.keys()), "Unavailable save path fails safely")
	_check(progress.star_count() == 9 and progress.trophy_count() == 1, "Write failure never clears earned rewards in memory")
	save.save_path = good_path


func _test_future_content() -> void:
	var original: Array[Dictionary] = manager._categories.duplicate(true)
	var world: Dictionary = manager._categories[0]
	world["levels"].append({"id": "reward_future_level", "path": "res://levels/level_001.json", "enabled": true})
	manager.registry_loaded.emit()
	_check(not progress.is_world_completed("everyday_world") and progress.has_world_trophy("everyday_world"), "Added level does not revoke an earned world trophy")
	_check(_row(progress.get_world_reward_rows(), "everyday_world")["goal"] == 4 and _row(progress.get_world_reward_rows(), "everyday_world")["earned"], "Expanded world displays current progress with historical trophy")
	_check(not _row(progress.get_achievement_rows(), "keen_eyes").is_empty(), "Future badge becomes visible with expanded content")
	var custom: Dictionary = progress.mark_completed_with_rewards("everyday_world", "reward_future_level")
	_check(custom["stars_earned"] == 3 and custom["worlds_earned"].is_empty(), "New level earns stars, not duplicate trophy")
	progress.mark_completed("nature_adventures", "level_004")
	_check(progress.star_count() == 15 and progress.has_achievement("keen_eyes"), "New threshold automatically unlocks")
	_check(_write_snapshot(), "Expanded-world rewards persisted")
	manager._categories = original.duplicate(true)
	manager._categories[0]["enabled"] = false
	manager.registry_loaded.emit()
	progress.reload_progress()
	_check(progress.has_world_trophy("everyday_world") and _row(progress.get_world_reward_rows(), "everyday_world")["archived"], "Disabled world's earned trophy survives reload")
	_check(progress.has_achievement("keen_eyes") and not _row(progress.get_achievement_rows(), "keen_eyes").is_empty(), "Earned future badge survives removed content")
	manager._categories = original
	manager.registry_loaded.emit()


func _test_ui_and_gameplay() -> void:
	_check(nav.is_screen_registered(REWARDS), "Rewards screen registered")
	_check(nav.navigate_to_root(HOME), "Navigate home")
	var ready: bool = await _wait_screen(HOME)
	_check(ready, "Home ready")
	if not ready:
		return
	var home = current_scene
	_check(home.rewards_button.visible and not home.rewards_button.disabled and home.rewards_button.text == "My Rewards", "Home offers My Rewards")
	# Missing scene fails gracefully and button can be retried.
	var rewards_path: String = nav.get_screen_path(REWARDS)
	nav._screen_paths[REWARDS] = "res://missing_rewards_test.tscn"
	home.rewards_button.pressed.emit()
	_check(home.status_label.visible and not home.rewards_button.disabled, "Rewards navigation failure recoverable")
	nav._screen_paths[REWARDS] = rewards_path
	home.rewards_button.pressed.emit()
	ready = await _wait_screen(REWARDS)
	_check(ready, "My Rewards opens from Home")
	if not ready:
		return
	var reward_screen = current_scene
	_check(reward_screen.summary_values["stars"].text == "0" and reward_screen.summary_values["trophies"].text == "0", "Empty collection shows zero stars and trophies")
	_check(reward_screen.summary_values["badges"].text == "0/4", "Badge count shows currently available milestones")
	_check(reward_screen.world_cards.size() == 2 and reward_screen.achievement_cards.size() == 4, "Correct collection cards")
	_check(not reward_screen.achievement_cards["first_adventure"]["earned"], "Unearned card shown in progress")
	var original_size := root.size
	for sz in [Vector2i(320, 568), Vector2i(540, 960), Vector2i(960, 540)]:
		root.size = sz
		await process_frame
		await process_frame
		var columns := 2 if reward_screen.scroll.size.x >= 1400.0 else 1
		_check(reward_screen.world_list.columns == columns and reward_screen.achievement_list.columns == columns, "Responsive reward grid at %s" % str(sz))
		_check(not reward_screen.back_button.get_global_rect().intersects(reward_screen.scroll.get_global_rect()) and reward_screen.get_global_rect().encloses(reward_screen.back_button.get_global_rect()), "Header and scrolling content separated at %s" % str(sz))
	root.size = original_size
	progress.mark_completed("everyday_world", "level_001")
	await process_frame
	_check(reward_screen.summary_values["stars"].text == "3" and reward_screen.achievement_cards["first_adventure"]["earned"], "Reward screen refreshes live")
	_check(reward_screen.achievement_list.get_child_count() == 4 and reward_screen.summary.get_child_count() == 3, "Refresh never duplicates cards")
	config.rewards_enabled = false
	reward_screen.refresh()
	_check(not reward_screen.scroll.visible and reward_screen.status_label.visible, "Disabled rewards screen is safe")
	config.rewards_enabled = true
	reward_screen.refresh()
	var reward_ref: WeakRef = weakref(reward_screen)
	reward_screen.back_button.pressed.emit()
	ready = await _wait_screen(HOME)
	_check(ready and reward_ref.get_ref() == null, "Back returns home and frees collection screen")
	if not ready:
		return

	_reset_fixture()
	home = current_scene
	_check(manager.select_level("everyday_world", "level_001"), "Garden selected for actual gameplay")
	_check(nav.navigate_to(nav.SCREEN_GAME), "Open gameplay")
	ready = await _wait_screen(nav.SCREEN_GAME)
	_check(ready, "Gameplay ready")
	if not ready:
		return
	var game = current_scene
	var overlay = game.completion_overlay
	_check(not overlay.reward_message_label.visible and progress.star_count() == 0, "No rewards before play")
	game.hint_button.pressed.emit()
	_check(game.hint_controller.hints_used == 1 and progress.star_count() == 0, "Hint use spends no stars and earns none")
	game.target_input_controller.tap_processed.emit(Vector2.ZERO, "")
	game.target_objects["apple_01"].find_object()
	_check(game.found_objects.size() == 1 and progress.star_count() == 0, "Partial progress earns nothing")
	_complete(game)
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	_check(game.is_level_completed and overlay.visible, "Actual level completion still works")
	_check(progress.star_count() == 3 and overlay.reward_message_label.visible and overlay.reward_message_label.text.contains("3 stars earned!"), "Completion displays earned stars despite hint and miss")
	_check(overlay.reward_message_label.text.contains("First Adventure"), "Completion displays new badge")
	_check(overlay.next_level_button.visible and not overlay.next_level_button.disabled, "Next Level unaffected")
	_check(game.get_global_rect().encloses(overlay.completion_panel.get_global_rect()), "Completion panel fits gameplay viewport")
	game._on_replay_requested()
	_check(not overlay.reward_message_label.visible and overlay.reward_message_label.text.is_empty(), "Replay resets reward summary")
	_complete(game)
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	_check(progress.star_count() == 3 and not overlay.reward_message_label.visible, "Actual replay cannot farm or re-announce rewards")
	_check(game.switch_level("everyday_world", "level_002"), "Switch to Toy Room")
	_complete(game)
	# Reset before the asynchronous completion overlay has a chance to open.
	game._on_replay_requested()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	_check(progress.star_count() == 6 and not overlay.visible and not overlay.reward_message_label.visible, "Stale completion cannot show rewards in new session")
	_check(game.switch_level("everyday_world", "level_003"), "Switch to Farm")
	_complete(game)
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	_check(progress.star_count() == 9 and progress.trophy_count() == 1 and progress.achievement_count() == 3, "Actual world completion earns unique rewards")
	_check(overlay.title_label.text == "World Complete!" and overlay.status_label.text == "Everyday World", "Existing world completion UI preserved")
	_check(overlay.reward_message_label.text.contains("New world trophy") and overlay.reward_message_label.text.contains("World Explorer"), "World summary includes trophies and badges")
	_check(not overlay.next_level_button.visible and not overlay.replay_button.disabled, "World boundary controls preserved")
	_check(_write_snapshot(), "Actual gameplay rewards saved")
	progress.reload_progress()
	_check(progress.star_count() == 9 and progress.trophy_count() == 1, "Actual gameplay rewards reload")
	game.back_button.pressed.emit()
	ready = await _wait_screen(HOME)
	_check(ready, "Back from completed gameplay reaches Home")
	if not ready:
		return
	current_scene.rewards_button.pressed.emit()
	ready = await _wait_screen(REWARDS)
	_check(ready, "Open populated rewards collection")
	if not ready:
		return
	reward_screen = current_scene
	_check(reward_screen.summary_values["stars"].text == "9" and reward_screen.summary_values["trophies"].text == "1" and reward_screen.summary_values["badges"].text == "3/4", "Reward summary matches actual gameplay")
	_check(reward_screen.world_cards["everyday_world"]["earned"] and reward_screen.world_cards["everyday_world"]["state_label"].text == "3/3 levels", "Earned world trophy in collection")
	_check(reward_screen.achievement_cards["curious_explorer"]["earned"] and not reward_screen.achievement_cards["world_wanderer"]["earned"], "Earned and progressing badge cards distinguished")
	reward_screen.back_button.pressed.emit()
	ready = await _wait_screen(HOME)
	_check(ready, "Back from populated collection")
	if not ready:
		return

	# Existing category and level browsing should also show earned rewards.
	current_scene.explore_button.pressed.emit()
	ready = await _wait_screen(nav.SCREEN_CATEGORIES)
	_check(ready, "Explore worlds navigation preserved")
	if not ready:
		return
	var category_screen = current_scene
	var card = category_screen.category_list.get_child(0)
	_check(card.trophy_earned and card.level_count_label.text.contains("Trophy earned"), "World card displays collected trophy")
	var level_card = card.level_tiles.get_child(0)
	_check(level_card.completed and level_card.caption.text.contains("Done") and not level_card.disabled, "Completed inline tile displays completion without blocking replay")
	level_card.pressed.emit()
	ready = await _wait_screen(nav.SCREEN_GAME)
	_check(ready, "Replay opens gameplay directly from the world")
	if not ready:
		return
	config.rewards_enabled = false
	_check(nav.navigate_to_root(HOME), "Return home with rewards disabled")
	ready = await _wait_screen(HOME)
	_check(ready and not current_scene.rewards_button.visible, "Disabled rewards button hidden on Home")
	if ready:
		current_scene._on_rewards_pressed()
		_check(not nav.is_navigating() and progress.star_count() == 9, "Disabled master switch blocks direct opening and preserves progress")


func _row(rows: Array, id: String) -> Dictionary:
	for row in rows:
		if row["id"] == id:
			return row
	return {}


func _complete(game: Control) -> void:
	for target in game.target_objects.values():
		target.find_object()


func _wait_screen(screen_id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not nav.is_navigating() and current_scene != null and nav.get_current_screen_id() == screen_id:
			await process_frame
			await process_frame
			return true
		await create_timer(0.02).timeout
	return false


func _write_snapshot() -> bool:
	return save.save_progress(progress.completed.keys(), progress.earned_worlds.keys(), progress.earned_badges.keys())


func _write_raw(data: Dictionary) -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _remove_files() -> void:
	# The Step 86 history intentionally recovers data when both generations
	# are missing. Each independent reward fixture must clear its own history
	# as well, otherwise an earlier fixture legitimately gets restored.
	var history := PATH + ".recovery"
	if DirAccess.dir_exists_absolute(history):
		for file in DirAccess.get_files_at(history):
			DirAccess.remove_absolute(history.path_join(file))
		DirAccess.remove_absolute(history)
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(PATH + suffix):
			DirAccess.remove_absolute(PATH + suffix)


func _reset_fixture() -> void:
	_remove_files()
	progress.reload_progress()


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)


func _finish() -> void:
	_remove_files()
	save.save_path = old_save_path
	for key in original_config:
		config.set(key, original_config[key])
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
