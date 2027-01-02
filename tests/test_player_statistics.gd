extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")
const STATS = preload("res://scripts/core/player_statistics.gd")
const DAILY = preload("res://scripts/core/daily_challenge.gd")
var modes = load("res://resources/gameplay_modes.tres")
var config = load("res://resources/statistics_config.tres")
const PATH = "user://test_step7172_statistics85.json"
const SETTINGS_PATH = "user://test_step7172_statistics85_settings.json"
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
	for path in [PATH, SETTINGS_PATH]:
		for suffix in ["", ".bak", ".tmp", ".reset.tmp", ".reset.bak.tmp", ".reset.rollback"]:
			if FileAccess.file_exists(path + suffix):
				DirAccess.remove_absolute(path + suffix)

func finish() -> void:
	clean()
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", passed + failed)
	quit(1 if failed else 0)

func sample() -> Dictionary:
	return {"mode": "classic", "level_id": "level_001", "name": "The Garden", "difficulty": "Explorer", "signature": "example".sha256_text(), "targets": 4, "day": "", "found": 4, "elapsed": 30.0, "search_seconds": 30.0, "misses": 2, "hints": 1}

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
	settings.save_path = SETTINGS_PATH
	settings.reset_defaults()
	progress._test_session_disk_writes = true
	progress.reload_progress()
	var data := STATS.empty()
	var row := sample()
	var key := STATS.record_key(row)
	check(config.enabled and config.records_enabled, "Statistics enabled by default")
	check(STATS.accuracy_text(STATS.empty_totals()) == "—", "No taps has no fabricated accuracy")
	check(STATS.add_attempt(data, row, true)["first_record"], "First win establishes record")
	check(data["records"][key]["best_elapsed"] == 30.0 and data["records"][key]["best_misses"] == 2, "Initial personal record")
	row.merge({"elapsed": 40.0, "search_seconds": 40.0, "misses": 3, "hints": 2}, true)
	check(not STATS.add_attempt(data, row, true)["personal_best"], "Slower, less accurate run does not replace best")
	row.merge({"elapsed": 20.0, "search_seconds": 20.0, "misses": 0, "hints": 0}, true)
	check(STATS.add_attempt(data, row, true)["personal_best"], "Faster perfect run improves record")
	check(data["records"][key]["wins"] == 3 and data["records"][key]["perfect"] == 1, "Record keeps wins and perfect runs")
	check(STATS.totals(data)["found"] == 12 and STATS.totals(data)["hints"] == 3, "Replays contribute to lifetime totals")
	check(STATS.accuracy_text(STATS.totals(data)) == "70.6%", "Accuracy weighted across taps")
	row.merge({"found": 2, "misses": 4, "hints": 1}, true)
	check(STATS.add_attempt(data, row, false)["recorded"], "Failed finished attempt counted")
	check(STATS.totals(data)["failures"] == 1 and data["records"][key]["wins"] == 3, "Failure cannot update personal record")
	check(STATS.totals(data)["search_seconds"] == 110.0, "Time includes finished failed attempts")
	row = sample()
	row["mode"] = "word"
	STATS.add_attempt(data, row, true)
	check(data["records"].size() == 2 and STATS.totals(data, "word")["wins"] == 1, "Mode records and aggregates separated")
	row["difficulty"] = "Expert"
	STATS.add_attempt(data, row, true)
	check(data["records"].size() == 3, "Difficulty separated")
	row["signature"] = "changed layout".sha256_text()
	STATS.add_attempt(data, row, true)
	check(data["records"].size() == 4, "Changed authoring/rules separated")
	row["targets"] = 3
	row["found"] = 3
	STATS.add_attempt(data, row, true)
	check(data["records"].size() == 5, "Different target count separated")
	check(STATS.normalize(JSON.parse_string(JSON.stringify(data))) == data, "JSON round trip normalized")
	var bad := data.duplicate(true)
	bad["modes"]["classic"]["misses"] = "wrong"
	bad["records"][key]["best_elapsed"] = -1
	var recovered := STATS.normalize(bad)
	check(not recovered["modes"].has("classic") and recovered["modes"].has("word"), "Malformed counters isolated")
	check(not recovered["records"].has(key) and recovered["records"].size() == 4, "Malformed record isolated")
	for invalid in [null, [], {"version": 2}, {"version": "1"}, {"version": 1, "records": 123}]:
		check(STATS.normalize(invalid) == STATS.empty(), "Invalid/unsupported stats normalized")
	for field in ["found", "hints", "misses", "elapsed", "search_seconds", "signature", "targets", "mode", "difficulty", "name", "level_id", "day"]:
		var malformed := sample()
		malformed[field] = []
		check(STATS.add_attempt(data, malformed, true).is_empty(), "Invalid attempt rejected: " + field)
	var old := data.duplicate(true)
	config.enabled = false
	check(STATS.add_attempt(data, sample(), true).is_empty() and data == old, "Master switch retains existing data")
	config.enabled = true
	config.records_enabled = false
	STATS.add_attempt(data, sample(), true)
	check(data["records"] == old["records"] and STATS.totals(data)["wins"] == STATS.totals(old)["wins"] + 1, "Record switch permits counters")
	config.records_enabled = true
	var limit: int = config.max_records
	config.max_records = 2
	var before_cap: int = STATS.totals(data)["wins"]
	STATS.add_attempt(data, sample(), true)
	check(data["records"].size() == 2 and STATS.totals(data)["wins"] == before_cap + 1, "Record cap preserves lifetime totals")
	config.max_records = limit

	# Upgrade an actual old-format file, and then a malformed optional field.
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify({"schema_version": 1, "completed": ["level_002"], "earned_badges": ["first_find"]}))
	file.close()
	progress.reload_progress()
	check(progress.completed.has("level_002") and progress.statistics == STATS.empty(), "Old saves retain completion without inventing historical stats")
	file = FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify({"schema_version": 1, "completed": ["level_002"], "statistics": {"version": 1, "modes": "invalid"}}))
	file.close()
	check(save.load_progress()["completed"] == ["level_002"] and save.load_progress()["statistics"] == STATS.empty(), "Bad optional statistics cannot wipe progress")
	check(progress.reset_progress(), "Start clean gameplay fixture")
	check(levels.select_level("everyday_world", "level_001"), "Select Garden")
	check(await open("game"), "Play campaign")
	var game = current_scene
	game.set_process(false)
	game.elapsed_seconds = 0.0
	var level: Dictionary = game._source_level.duplicate(true)
	var first: String = str(level["targets"][0]["id"])
	game._process(10)
	game._on_tap_feedback_processed(Vector2.ZERO, "")
	game._on_hint_pressed()
	game.target_objects[first].find_object()
	check(progress.statistics == STATS.empty(), "Checkpoint does not count unfinished attempt")
	check(game._checkpoint_session(true), "Save partial attempt")
	progress.reload_progress()
	check(game._load_selected_level(true) and game.found_objects.has(first), "Resume partial attempt")
	game.set_process(false)
	check(is_equal_approx(game.elapsed_seconds, 10.0) and game.misses == 1 and game.hint_controller.hints_used == 1, "Resume restores statistics inputs")
	game._process(5)
	game._on_back_pressed()
	game._process(60)
	check(is_equal_approx(game.elapsed_seconds, 15.0), "Pause excluded from search time")
	game._on_exit_stay_pressed()
	for id in game.target_objects.keys():
		if not game.found_objects.has(id):
			game.target_objects[id].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	var totals := STATS.totals(progress.statistics, "classic")
	check(totals["wins"] == 1 and totals["found"] == 4 and totals["misses"] == 1 and totals["hints"] == 1, "Confirmed completion records resumed run once")
	check(is_equal_approx(totals["search_seconds"], 15.0) and STATS.accuracy_text(totals) == "80.0%", "Resume and pause time correct")
	check(game.completion_overlay.personal_record_label.visible, "Personal record feedback visible")
	game._complete_level()
	check(STATS.totals(progress.statistics)["wins"] == 1, "Duplicate completion ignored")
	var stars: int = progress.star_count()
	game._on_replay_requested()
	check(not game.completion_overlay.personal_record_label.visible, "Replay clears previous record message")
	game.elapsed_seconds = 8
	for id in game.target_objects.keys():
		game.target_objects[id].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(progress.star_count() == stars and STATS.totals(progress.statistics)["wins"] == 2, "Replay counts run, not additional stars")
	check(progress.statistics["records"].size() == 1 and progress.statistics["records"].values()[0]["best_elapsed"] == 8.0, "Replay improves same record")
	check(game.completion_overlay.personal_record_label.text == "New personal best!", "Personal best toast")
	var original_profiles: Dictionary = modes.profiles.duplicate(true)
	modes.profiles["timed"]["time_limit_seconds"] = 5
	modes.profiles["timed"]["miss_penalty_seconds"] = 2
	game._apply_validated_level(level, {}, "timed")
	game.target_objects[first].find_object()
	game._process(1.0)
	game._on_tap_feedback_processed(Vector2.ZERO, "")
	game._process(2.0)
	check(game.mode_failed, "Timed attempt fails")
	var timed := STATS.totals(progress.statistics, "timed")
	check(timed["failures"] == 1 and timed["found"] == 1 and timed["misses"] == 1, "Timeout totals count discoveries and misses")
	check(timed["search_seconds"] == 3.0, "Penalty excluded from actual search time")
	check(not progress.unfinished.has("timed::level_001"), "Failure clears unfinished session")
	game._fail_mode("Duplicate")
	check(STATS.totals(progress.statistics, "timed")["failures"] == 1, "Duplicate failure ignored")
	modes.profiles = original_profiles
	var persisted: Dictionary = progress.statistics.duplicate(true)
	progress.reload_progress()
	check(progress.statistics == persisted, "Campaign and failed attempt persist together")
	check(await open("home"), "Home opens")
	var home = current_scene
	check(home.statistics_button.visible, "My Stats home entry visible")
	check(home.statistics_button.get_global_rect().end.x <= root.get_visible_rect().end.x and home.close_app_button.get_global_rect().end.y <= root.get_visible_rect().end.y, "Home controls fit portrait viewport")
	home.statistics_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "statistics", "My Stats navigation")
	if nav.get_current_screen_id() != "statistics":
		finish()
		return
	var screen = current_scene
	check(screen.tiles["wins"].text == "2" and screen.tiles["failures"].text == "1", "Dashboard shows total wins and failures")
	check(screen.tiles["found"].text == "9" and screen.tiles["hints"].text == "1", "Dashboard shows aggregate counters")
	check(screen.tiles["accuracy"].text == "81.8%", "Dashboard weighted accuracy")
	check(screen.records_list.get_child_count() == 1, "Records show successful runs only")
	screen.filter.select(screen.filter_ids.find("timed"))
	screen.filter.item_selected.emit(screen.filter.selected)
	check(screen.tiles["wins"].text == "0" and screen.tiles["failures"].text == "1", "Mode filter updates dashboard")
	check(screen.tiles["accuracy"].text == "50.0%", "Mode-filtered accuracy")
	check(screen.back_button.get_global_rect().end.y <= root.get_visible_rect().end.y, "Bottom Back fits portrait")
	nav.handle_back_request()
	await settle()
	check(nav.get_current_screen_id() == "home", "System Back returns to home")
	check(await open("daily"), "Daily screen opens")
	var daily_screen = current_scene
	check(not daily_screen.context.is_empty(), "Daily fixture available")
	daily_screen.play_button.pressed.emit()
	await settle()
	if nav.get_current_screen_id() != "game":
		check(false, "Daily gameplay opens")
		finish()
		return
	game = current_scene
	game.set_process(false)
	game.elapsed_seconds = 12.0
	for id in game.target_objects.keys():
		game.target_objects[id].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(STATS.totals(progress.statistics, "daily")["wins"] == 1 and progress.daily_data["history"].size() == 1, "Daily completion counted separately")
	game._on_replay_requested()
	game.elapsed_seconds = 9.0
	for id in game.target_objects.keys():
		game.target_objects[id].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(STATS.totals(progress.statistics, "daily")["wins"] == 2 and progress.daily_data["history"].size() == 1, "Daily replay counts run but not extra day")
	check(STATS.totals(progress.statistics, "classic")["wins"] == 2, "Daily does not pollute classic")
	var daily_rows: Array = progress.statistics["records"].values().filter(func(r): return r["mode"] == "daily")
	check(daily_rows.size() == 1 and daily_rows[0]["best_elapsed"] == 9.0 and daily_rows[0]["day"] == DAILY.today(), "Daily records pinned to date")
	persisted = progress.statistics.duplicate(true)
	check(await open("tutorial"), "Practice opens")
	var tutorial = current_scene
	for id in tutorial.target_objects.keys():
		tutorial.target_objects[id].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(progress.statistics == persisted, "Practice does not count")
	check(progress.reset_progress() and progress.statistics == STATS.empty(), "Reset clears in-memory stats")
	check(save.load_progress()["statistics"] == STATS.empty() and save._read(PATH + ".bak")["statistics"] == STATS.empty(), "Reset clears primary and backup statistics")
	config.enabled = false
	check(await open("home"), "Home opens when disabled")
	check(not current_scene.statistics_button.visible, "Feature disabled hides menu entry")
	config.enabled = true
	finish()
