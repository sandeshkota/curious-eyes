extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const REPLAY = preload("res://scripts/core/replay_layout.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const PATH = "user://test_step7172_daily83.json"
var passed := 0
var failed := 0
var nav: Node
var progress: Node
var levels: Node
var save: Node
var settings: Node

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", message)
	else:
		failed += 1
		print("FAIL: ", message)

func settle() -> void:
	for i in range(10):
		await process_frame

func open(id: String) -> bool:
	if not nav.navigate_to_root(id):
		return false
	await settle()
	return nav.get_current_screen_id() == id

func clean() -> void:
	for suffix in ["", ".bak", ".tmp", ".reset.tmp", ".reset.bak.tmp", ".reset.rollback"]:
		if FileAccess.file_exists(PATH + suffix):
			DirAccess.remove_absolute(PATH + suffix)

func finish() -> void:
	clean()
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", passed + failed)
	quit(1 if failed else 0)

func _run() -> void:
	root.size = Vector2i(540, 960)
	await settle()
	nav = root.get_node("NavigationManager")
	progress = root.get_node("ProgressManager")
	levels = root.get_node("LevelManager")
	save = root.get_node("SaveManager")
	settings = root.get_node("SettingsManager")
	clean()
	save.save_path = PATH
	progress._test_session_disk_writes = true
	progress.reload_progress()
	var cfg: Resource = DAILY.CONFIG.duplicate(true)
	check(DAILY.valid_day("2028-02-29"), "Leap day valid")
	for invalid in ["2027-02-29", "2027-04-31", "2027-00-01", "2027-01-00", "2027-1-01", "bad", null, 20270101]:
		check(not DAILY.valid_day(invalid), "Reject malformed date: " + str(invalid))
	check(DAILY.day_index("2027-01-01") - DAILY.day_index("2026-12-31") == 1, "Year rollover")
	check(DAILY.day_index("2028-03-01") - DAILY.day_index("2028-02-28") == 2, "Leap calendar math")
	var categories: Array = levels.get_categories(false)
	var entries := DAILY.eligible_entries(categories, cfg)
	check(entries.size() == 4, "All four public fixture levels initially eligible")
	var day := DAILY.today()
	var context := DAILY.choose(day, categories, {}, cfg)
	if context.is_empty():
		check(false, "Daily fixture selected")
		finish()
		return
	check(true, "Daily fixture selected")
	var reordered := categories.duplicate(true)
	reordered.reverse()
	for c in reordered:
		c["levels"].reverse()
	check(DAILY.choose(day, reordered, {}, cfg) == context, "Same day independent of registry order")
	check(DAILY.choose(day, categories, context, cfg) == context, "Pinned challenge reproducible")
	# The frozen regression library intentionally has three development scenes
	# without backgrounds. Build two valid isolated illustrated candidates
	# for the rotation assertion without changing the frozen or live levels.
	var rotation_entries: Array = []
	var rotation_source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/level_001.json"))
	for id in ["daily_fixture_a", "daily_fixture_b"]:
		var fixture := rotation_source.duplicate(true)
		fixture["id"] = id
		var path: String = "user://test_step7172_" + str(id) + ".json"
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(fixture))
		file.close()
		rotation_entries.append({"id": id, "path": path, "enabled": true})
	var rotation_pool := [{"id": "rotation_fixture", "enabled": true, "levels": rotation_entries}]
	var d1 := DAILY.choose("2027-01-01", rotation_pool, {}, cfg)
	var d2 := DAILY.choose("2027-01-02", rotation_pool, {}, cfg)
	check(not d1.is_empty() and not d2.is_empty() and d1["level_id"] != d2["level_id"], "Consecutive days rotate across stable eligible illustrated pool")
	for entry in rotation_entries:
		DirAccess.remove_absolute(entry["path"])
	var changed := categories.duplicate(true)
	changed[0]["daily_challenge_enabled"] = false
	check(DAILY.eligible_entries(changed, cfg).size() == 1, "Category opted out")
	changed = categories.duplicate(true)
	changed[0]["levels"][0]["daily_challenge_enabled"] = false
	check(DAILY.eligible_entries(changed, cfg).size() == 3, "Level opted out")
	changed[0]["levels"][1]["enabled"] = false
	check(DAILY.eligible_entries(changed, cfg).size() == 2, "Disabled level excluded")
	changed[1]["unlock_code_hash"] = "abc".sha256_text()
	check(DAILY.eligible_entries(changed, cfg).size() == 1, "Code-gated world excluded")
	changed[0]["enabled"] = false
	check(DAILY.choose(day, changed, {}, cfg).is_empty(), "No eligible public level")
	cfg.eligible_categories = PackedStringArray(["nature_adventures"])
	check(DAILY.eligible_entries(categories, cfg).size() == 1, "Allowlist supported")
	cfg.eligible_categories = PackedStringArray()
	cfg.enabled = false
	check(DAILY.choose(day, categories, {}, cfg).is_empty(), "Feature master toggle")
	cfg.enabled = true
	cfg.target_count = 2
	cfg.minimum_targets = 1
	cfg.hint_limit = 1
	cfg.difficulty = "expert"
	var small := DAILY.choose(day, categories, {}, cfg)
	check(small["targets"] == 2 and small["level"]["targets"].size() == 2, "Configurable target count")
	check(small["level"]["hint_limit"] == 1 and small["level"]["touch_target"] == 40, "Daily difficulty and hints")
	check(DAILY.choose(day, categories, context, cfg).is_empty(), "Changed rules invalidate existing pin, not silently replace")
	var replay_source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/level_editor/examples/randomized_garden.json"))
	var replay_entry := {"category_id": "everyday_world", "level_id": replay_source["id"]}
	var seeded := DAILY.build(day, replay_entry, replay_source, cfg)
	check(not seeded.is_empty() and seeded["targets"] == 2 and not REPLAY.enabled(seeded["level"]), "Randomized source prepared as an exact daily layout")
	check(DAILY.build(day, replay_entry, replay_source, cfg) == seeded, "Daily randomization stable on re-entry")
	var layout_varies := false
	for alternate_day in ["2027-01-02", "2027-01-03", "2027-01-04", "2027-01-05"]:
		var alternate := DAILY.build(alternate_day, replay_entry, replay_source, cfg)
		if alternate["level"]["targets"] != seeded["level"]["targets"]:
			layout_varies = true
	check(layout_varies, "Authored alternate placements provide variation across dates")
	var no_art := replay_source.duplicate(true)
	no_art.erase("background")
	check(DAILY.build(day, replay_entry, no_art, cfg).is_empty(), "Development-only levels without artwork skipped")
	cfg.minimum_targets = 3
	check(DAILY.choose(day, categories, {}, cfg).is_empty(), "Minimum target count enforced after cap")
	var registry := {"schema_version": 1, "categories": categories.duplicate(true)}
	registry["categories"][0]["daily_challenge_enabled"] = "false"
	check(not VALIDATOR.validate_registry(registry).is_empty(), "Invalid category eligibility rejected")
	registry["categories"][0]["daily_challenge_enabled"] = true
	registry["categories"][0]["levels"][0]["daily_challenge_enabled"] = 1
	check(not VALIDATOR.validate_registry(registry).is_empty(), "Invalid level eligibility rejected")

	var stats := DAILY.statistics({"2026-12-30": {}, "2026-12-31": {}, "2027-01-01": {}, "2027-01-03": {}}, "2027-01-01")
	check(stats == {"days": 3, "streak": 3, "best_streak": 3}, "Streak across year, ignores future device dates")
	check(DAILY.statistics({"2027-01-01": {}}, "2027-01-02")["streak"] == 1, "Yesterday preserves ongoing streak")
	check(DAILY.statistics({"2027-01-01": {}}, "2027-01-03")["streak"] == 0, "Gap resets current streak")
	check(DAILY.statistics({"2027-01-01": {}, "2027-01-02": {}, "2027-01-04": {}}, "2027-01-04")["best_streak"] == 2, "Best streak retained")
	check(DAILY.normalize({"history": {"bad": {}}, "active": "bad", "badges": [1, "b", "b"]}) == {"active": {}, "history": {}, "badges": ["b"]}, "Malformed saved data normalized independently")

	check(levels.select_level("everyday_world", "level_001"), "Select campaign level")
	progress.completed["level_002"] = true
	progress.dirty = true
	check(progress.flush_progress(), "Existing campaign progress saved")
	var campaign_before: Dictionary = progress.completed.duplicate(true)
	var mode_before: Dictionary = progress.mode_results.duplicate(true)
	settings.gameplay_mode = "memory"
	settings.difficulty_mode = "expert"
	check(await open("home"), "Home opens")
	var home = current_scene
	check(home.daily_button.visible and home.daily_button.get_index() == home.play_button.get_index() + 1, "Daily entry immediately after Play")
	check(home.close_app_button.get_global_rect().end.y <= root.get_visible_rect().end.y, "Home buttons fit portrait viewport")
	home.daily_button.pressed.emit()
	await settle()
	if nav.get_current_screen_id() != "daily":
		check(false, "Daily screen navigation")
		finish()
		return
	var screen = current_scene
	check(screen.context["signature"] == context["signature"] and not screen.play_button.disabled, "Daily screen shows selected puzzle")
	check(screen.back_button.get_global_rect().end.y <= root.get_visible_rect().end.y, "Bottom Back within viewport")
	screen.play_button.pressed.emit()
	await settle()
	if nav.get_current_screen_id() != "game":
		check(false, "Daily gameplay opens")
		finish()
		return
	var game = current_scene
	check(not game.daily_context.is_empty() and game.current_level["id"] == context["level_id"], "Daily gameplay opens shared scene")
	check(game.gameplay_mode == "classic" and game.hint_controller.hint_limit == DAILY.CONFIG.hint_limit, "Daily ignores selected campaign mode and difficulty")
	check(game.total_targets == context["targets"] and game.session_layout.is_empty(), "Prepared target arrangement applied once")
	check(not game._mode_has_next(), "No campaign Next Level")
	check(levels.get_current_level_id() == "level_001", "Campaign selection unchanged")
	var first: String = game.current_level["targets"][0]["id"]
	game._on_hint_pressed()
	check(game.hint_controller.hints_used == 1, "Daily hint use is recorded")
	game.target_objects[first].find_object()
	check(progress.daily_session(context)["found"] == [first], "Daily discoveries checkpoint separately")
	check(progress.unfinished.is_empty(), "Campaign session not overwritten")
	game._on_back_pressed()
	check(game.exit_confirmation.visible, "Daily Back opens pause confirmation")
	game._on_exit_leave_pressed()
	await settle()
	check(nav.get_current_screen_id() == "daily", "Save and exit returns to daily screen")
	progress.reload_progress()
	check(progress.daily_session(context)["found"] == [first], "Daily partial progress survives disk reload")
	screen = current_scene
	screen.refresh()
	check(screen.play_button.text == "Continue Challenge", "Resume option shown")
	screen.play_button.pressed.emit()
	await settle()
	game = current_scene
	check(game.found_objects.has(first), "Resume restores discovered target")
	check(game.hint_controller.hints_used == 1 and game.hint_controller.remaining_hints() == DAILY.CONFIG.hint_limit - 1, "Resume restores remaining daily hints")
	check(game._session_fingerprint == context["signature"], "Resume remains pinned to same arrangement")
	game._on_back_pressed()
	game._request_restart()
	game._confirm_restart()
	check(game.found_objects.is_empty(), "Restart clears only daily discoveries")
	check(game.hint_controller.hints_used == 0, "Daily restart resets hint budget")
	check(progress.daily_session(context).is_empty(), "Restart clears daily saved snapshot")
	for t in game.current_level["targets"]:
		game.target_objects[t["id"]].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(game.is_level_completed and game.completion_overlay.visible, "Daily completion displayed")
	check(not game.completion_overlay.next_level_button.visible and not game.completion_overlay.categories_button.visible and game.completion_overlay.mode_leave_button.visible, "Daily overlay has replay and Back only")
	check(progress.completed == campaign_before and progress.mode_results == mode_before, "Daily completion does not change campaign or game modes")
	check(progress.daily_data["history"].has(day), "Daily completion recorded")
	var wrong := context.duplicate(true)
	wrong["signature"] = "wrong puzzle".sha256_text()
	check(not progress.complete_daily(wrong, {})["accepted"], "Different puzzle cannot replace a completed day")
	check(progress.daily_data["active"].is_empty(), "Completed daily session cleared")
	check("daily_first" in progress.daily_data["badges"], "Daily achievement awarded")
	var history: Dictionary = progress.daily_data["history"].duplicate(true)
	var badges: Array = progress.daily_data["badges"].duplicate()
	check(save.load_progress()["daily"]["history"] == history, "History persisted in main progress snapshot")
	game._on_replay_requested()
	check(game.found_objects.is_empty() and game.current_level == context["level"], "Replay uses exactly same puzzle")
	for t in game.current_level["targets"]:
		game.target_objects[t["id"]].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(progress.daily_data["history"] == history and progress.daily_data["badges"] == badges, "Replay cannot farm daily rewards")
	game.completion_overlay.mode_leave_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "daily" and current_scene.play_button.text == "Replay Challenge", "Completion Back returns to completed daily screen")
	nav.handle_back_request()
	await settle()
	check(nav.get_current_screen_id() == "home" and current_scene.daily_button.text.contains("Done"), "System Back goes home; today's status shown")
	check(await open("game"), "Normal game opens after daily challenge")
	check(current_scene.daily_context.is_empty() and current_scene.gameplay_mode == "memory", "No daily context leaks to normal game")
	check(progress.reset_progress(), "Confirmed reset operation succeeds")
	check(progress.daily_data == DAILY.normalize({}) and save.load_progress()["daily"] == DAILY.normalize({}), "Reset clears daily history, badges, sessions")
	check(save._read(PATH + ".bak")["daily"] == DAILY.normalize({}), "Reset clears backup generation too")
	finish()
