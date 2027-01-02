extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")

const CONFIG = preload("res://resources/lifecycle_config.tres")
const GAME_CONFIG = preload("res://resources/game_config.tres")
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const LIFECYCLE = preload("res://scripts/core/app_lifecycle.gd")
const STATS = preload("res://scripts/core/player_statistics.gd")
const PATH = "user://test_step7172_lifecycle87.json"
const SETTINGS = "user://test_step7172_lifecycle87_settings.cfg"
const MISSING = "user://test_step7172_lifecycle87_missing/progress.json"
const GARDEN = "res://assets/backgrounds/garden_001.png"
var nav: Node
var life: Node
var save: Node
var progress: Node
var levels: Node
var settings: Node
var game: Node
var passed := 0
var failed := 0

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
	for i in 10:
		await process_frame

func open_screen(id: String) -> bool:
	if not nav.navigate_to_root(id):
		return false
	await settle()
	return nav.get_current_screen_id() == id

func clean() -> void:
	for base in [PATH, SETTINGS]:
		var dir: String = base + ".recovery"
		if DirAccess.dir_exists_absolute(dir):
			for file in DirAccess.get_files_at(dir):
				DirAccess.remove_absolute(dir.path_join(file))
			DirAccess.remove_absolute(dir)
		for suffix in ["", ".bak", ".tmp", ".bak.stage", ".reset.tmp", ".reset.bak.tmp", ".reset.rollback"]:
			if FileAccess.file_exists(base + suffix):
				DirAccess.remove_absolute(base + suffix)

func write(path: String, value: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(value)
		file.close()

func _run() -> void:
	root.size = Vector2i(540, 960)
	await settle()
	nav = root.get_node("NavigationManager")
	life = nav.lifecycle
	save = root.get_node("SaveManager")
	progress = root.get_node("ProgressManager")
	levels = root.get_node("LevelManager")
	settings = root.get_node("SettingsManager")
	clean()
	save.save_path = PATH
	settings.save_path = SETTINGS
	progress._test_session_disk_writes = true
	settings.reset_defaults()
	progress.reload_progress()
	check(life.is_active() and life.get_parent() == nav, "One active persistent lifecycle coordinator")
	check(CONFIG.checkpoint_on_background and CONFIG.trim_previews_on_background and CONFIG.android_memory_callbacks, "Production defaults enabled")
	check(levels.select_level("everyday_world", "level_001"), "Select registered Garden")
	if not await open_screen("game"):
		check(false, "Game opens")
		finish()
		return
	game = current_scene
	game.set_process(false)
	game._process(11.0)
	var elapsed_only: Dictionary = save.load_progress()["unfinished"].get("level_001", {})
	check(not elapsed_only.is_empty() and elapsed_only["found"].is_empty() and elapsed_only["elapsed"] >= 11.0, "Periodic checkpoint protects an active elapsed-only attempt")
	game.elapsed_seconds = 12.5
	game.target_objects["apple_01"].find_object()
	game._on_hint_pressed()
	game.scene_zoom.zoom_by(2.0, game.scene_zoom.center_in_viewport(), game.scene_zoom.center_in_viewport())
	game._on_tap_feedback_processed(Vector2.ZERO, "")
	var old_session: int = game.level_session_id
	var old_misses: int = game.misses
	var old_hints: int = game.hint_controller.hints_used
	var old_time: float = game.elapsed_seconds
	var old_texture: Texture2D = game.background_layer.texture
	var checkpoint_before: int = life.checkpoint_attempts
	TEXTURES.preview(GARDEN, 384)
	check(TEXTURES.stats()["preview_entries"] > 0, "Preview cache populated")
	# Begin a real gesture; focus loss must stop the eventual release.
	var pos: Vector2 = game.scene_zoom.center_in_viewport()
	var touch := InputEventScreenTouch.new()
	touch.index = 7
	touch.position = pos
	touch.pressed = true
	game.target_input_controller._handle_touch(touch)
	check(game.target_input_controller.is_gesture_active(), "Gesture captured")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not life.active and not game.target_input_controller.input_enabled, "Focus loss blocks gameplay input immediately")
	check(not game.target_input_controller.is_gesture_active() and not game.hint_controller.is_hint_active() and not game.tap_feedback_controller.is_feedback_active(), "Interrupted gestures and transient feedback cleared")
	check(life.checkpoint_attempts == checkpoint_before + 1 and life.last_checkpoint_ok, "One successful lifecycle checkpoint")
	var audio = settings.audio_manager
	check(not audio._app_active and not audio.play_effect("found"), "Audio activity gate shares lifecycle state")
	var row: Dictionary = save.load_progress()["unfinished"].get("level_001", {})
	check(row.get("found", []) == ["apple_01"] and row.get("hints_used") == old_hints and row.get("misses") == old_misses, "Checkpoint preserves discoveries, hints and misses")
	check(is_equal_approx(float(row.get("elapsed", 0)), old_time) and is_equal_approx(float(row.get("zoom", 0)), 2.0), "Checkpoint preserves timer and zoom")
	check(TEXTURES.stats()["preview_entries"] == 0 and is_instance_valid(old_texture) and game.background_layer.texture == old_texture, "Background trims cache, retains active scene art")
	var primary := FileAccess.get_file_as_string(PATH)
	var backup := FileAccess.get_file_as_string(PATH + ".bak")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	life.handle_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	check(life.checkpoint_attempts == checkpoint_before + 1 and FileAccess.get_file_as_string(PATH) == primary and FileAccess.get_file_as_string(PATH + ".bak") == backup, "Duplicate lifecycle notifications do not rewrite either generation")
	game._process(600.0)
	game._on_hint_pressed()
	game.target_objects["book_01"].find_object()
	game.target_input_controller._resolve_tap(pos, true)
	check(game.elapsed_seconds == old_time and game.misses == old_misses and game.hint_controller.hints_used == old_hints and game.found_objects.size() == 1, "Inactive timers and input cannot alter progress")
	check(nav.handle_back_request() and not game.exit_confirmation.visible, "Inactive Android Back does not navigate")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(not life.active and not game.target_input_controller.input_enabled, "Focus-in does not override outstanding OS pause")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(life.active and game.target_input_controller.input_enabled and game.level_session_id == old_session, "Resume keeps exact in-memory session")
	check(audio._app_active, "Audio resumes only after both focus and pause clear")
	game._process(600.0)
	check(game.elapsed_seconds == old_time, "First resumed frame cannot include suspended duration")
	game._process(1.25)
	check(is_equal_approx(game.elapsed_seconds, old_time + 1.25), "Next active frame advances normally")
	touch.pressed = false
	game.target_input_controller._handle_touch(touch)
	check(game.found_objects.size() == 1, "Stale finger release cannot discover target")
	# Pause modal is separate from the operating system and must remain closed
	# to gameplay after foregrounding.
	game._on_back_pressed()
	check(game.exit_confirmation.visible and not game.target_input_controller.input_enabled, "Player pause independently blocks input")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(game.exit_confirmation.visible and not game.target_input_controller.input_enabled, "System resume never dismisses player pause")
	game._on_exit_stay_pressed()
	check(game.target_input_controller.input_enabled, "Explicit resume restores gameplay")
	game._process(0)
	# Native bridge memory callbacks and engine warnings share a safe trim route.
	var listener = LIFECYCLE.AndroidMemoryListener.new()
	listener.notify = life.handle_memory_pressure
	var trims: int = life.memory_trim_count
	TEXTURES.preview(GARDEN, 384)
	listener.onTrimMemory(5)
	await settle()
	check(life.memory_trim_count == trims, "Noncritical trim notification skipped")
	listener.onTrimMemory(20)
	await settle()
	check(life.memory_trim_count == trims + 1 and life.last_memory_reason == "android_trim_20" and game.background_layer.texture == old_texture, "Android trim bridge safely drops cached preview refs")
	listener.onLowMemory()
	await settle()
	check(life.last_memory_reason == "android_low_memory", "Android low-memory callback routes to Godot thread")
	life.handle_notification(Node.NOTIFICATION_OS_MEMORY_WARNING)
	check(life.last_memory_reason == "godot_memory_warning", "Godot memory warning supported")
	CONFIG.set("trim_previews_on_memory_pressure", false)
	trims = life.memory_trim_count
	life.handle_memory_pressure("disabled")
	check(life.memory_trim_count == trims, "Memory pressure trimming configurable")
	CONFIG.set("trim_previews_on_memory_pressure", true)
	# Browser visibility is independent of OS pause.
	life.update_web_visibility(true, true)
	check(not life.active and not game.target_input_controller.input_enabled, "Hidden web document suspends even with focus")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(not life.active, "Focus change cannot unhide a web document")
	life.update_web_visibility(false, true)
	check(life.active and game.target_input_controller.input_enabled, "Visible focused web document resumes")
	game._process(0.0)
	# An unavailable destination must not replace the valid prior save.
	game.elapsed_seconds += 9.0
	save.save_path = MISSING
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(not life.last_checkpoint_ok and life._retry_pending and not game.target_input_controller.input_enabled, "Storage failure holds retry and freezes gameplay")
	check(game.found_objects.size() == 1 and progress.unfinished.has("level_001"), "Failed write preserves in-memory discoveries")
	save.save_path = PATH
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(life.last_checkpoint_ok and not life._retry_pending and game.target_input_controller.input_enabled, "Foreground retries save and resumes safely")
	check(is_equal_approx(float(save.load_progress()["unfinished"]["level_001"]["elapsed"]), game.elapsed_seconds), "Retry committed latest checkpoint")
	# Continued storage errors are retried at a bounded cadence, without
	# holding the foreground or creating multiple terminal attempts.
	save.save_path = MISSING
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(life.active and game.target_input_controller.input_enabled and life._retry_pending, "Persistent write error does not lock foreground input")
	var attempts: int = life.checkpoint_attempts
	save.save_path = PATH
	life._process(0.1)
	check(life.checkpoint_attempts == attempts, "Save retry is throttled")
	life._process(float(CONFIG.get("save_retry_seconds")))
	check(life.last_checkpoint_ok and not life._retry_pending and life.checkpoint_attempts == attempts + 1, "Bounded foreground retry repairs save")
	# Simulate abrupt process loss by removing the scene without Save & exit,
	# then reconstruct the managers from the durable snapshot.
	var expected_elapsed: float = game.elapsed_seconds
	var expected_hints: int = game.hint_controller.hints_used
	check(await open_screen("home"), "Abandon scene without explicit save")
	progress.reload_progress()
	check(progress.latest_unfinished().get("level_id") == "level_001" and progress.completed.is_empty(), "Restart can identify last interrupted adventure without rewards")
	check(await open_screen("game"), "Open saved adventure after reconstruction")
	game = current_scene
	game.set_process(false)
	check(game.found_objects.has("apple_01") and game.hint_controller.hints_used == expected_hints and game.elapsed_seconds >= expected_elapsed, "Crash reconstruction restores committed state")
	check(game.background_layer.texture != null and game.target_input_controller.input_enabled, "Reconstructed scene remains playable")
	# Completed attempt is durable once. Neither resume nor close rewrites
	# completion into an unfinished session or replays the terminal delta.
	for target in game.target_objects.values():
		target.find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(game.is_level_completed and progress.completed.has("level_001") and not progress.unfinished.has("level_001"), "Terminal completion removes checkpoint")
	var terminal: Dictionary = progress.backup_snapshot()
	var terminal_disk := FileAccess.get_file_as_string(PATH)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(progress.backup_snapshot() == terminal and FileAccess.get_file_as_string(PATH) == terminal_disk, "Lifecycle cannot duplicate terminal statistics or rewards")
	check(not game.target_input_controller.input_enabled and game.completion_overlay.visible, "Completion remains terminal after resume")
	# Memory mode preview time must also freeze, not turn into search time.
	check(game.switch_level("everyday_world", "level_001", "memory"), "Switch to memory mode")
	game.set_process(false)
	var memory: float = game.memory_remaining
	check(memory > 0 and not game.target_input_controller.input_enabled, "Memory preview active")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game._process(100.0)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	game._process(100.0)
	check(game.memory_remaining == memory and not game.target_input_controller.input_enabled, "Background plus resume gap never consumes memory countdown")
	game._process(memory + 0.1)
	check(game.memory_remaining == 0 and game.target_input_controller.input_enabled, "Memory input resumes only after real active countdown")
	# Timed mode cannot lose an attempt to a background delta.
	check(game.switch_level("everyday_world", "level_001", "timed"), "Switch to timed mode")
	game.set_process(false)
	var limit: float = float(game.mode_rules["time_limit_seconds"])
	check(limit > 0, "Timed countdown configured")
	game.elapsed_seconds = limit - 1.0
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	game._process(600.0)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	game._process(600.0)
	check(not game.mode_failed and game.elapsed_seconds == limit - 1.0, "Timed deadline survives background gap")
	game._process(1.1)
	check(game.mode_failed and not game.target_input_controller.input_enabled, "Timed failure still occurs after active time expires")
	var failure_snapshot: Dictionary = progress.backup_snapshot()
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(progress.backup_snapshot() == failure_snapshot and game.mode_failed, "Failed attempt cannot be duplicated by lifecycle")
	# Respect existing user/developer automatic and persistent save switches.
	check(game.switch_level("everyday_world", "level_001", "classic"), "Switch back to Classic")
	game.set_process(false)
	GAME_CONFIG.set("automatic_progress_save", false)
	var unchanged := FileAccess.get_file_as_string(PATH)
	game.elapsed_seconds += 4.0
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(FileAccess.get_file_as_string(PATH) == unchanged and progress.dirty, "Automatic disk saving disabled is respected")
	GAME_CONFIG.set("automatic_progress_save", true)
	check(progress.flush_progress(), "Explicit flush preserves pending progress")
	CONFIG.set("checkpoint_on_background", false)
	checkpoint_before = life.checkpoint_attempts
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(not game.target_input_controller.input_enabled and life.checkpoint_attempts == checkpoint_before, "Checkpoint toggle does not disable input safety")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	CONFIG.set("checkpoint_on_background", true)
	CONFIG.set("pause_on_focus_loss", false)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(life.active and game.target_input_controller.input_enabled, "Optional desktop focus-loss pause configurable")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(not life.active, "Real background always suspends regardless of focus setting")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	life.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	CONFIG.set("pause_on_focus_loss", true)
	# Cache owners in the level browser release their local preview refs
	# and cannot reload artwork until foregrounded.
	check(await open_screen("categories"), "Open world browser")
	await settle()
	var browser := current_scene
	var schedulers := get_nodes_in_group("ce_preview_schedulers")
	check(not schedulers.is_empty(), "Browser preview scheduler registered for trimming")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await settle()
	check(TEXTURES.stats()["preview_entries"] == 0, "Inactive preview scheduler does not repopulate cache")
	life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await settle()
	check(browser == current_scene and life.active, "Preview scheduler resumes on same browser scene")
	# Daily challenges share the same lifecycle checkpoint but use their own
	# non-campaign session storage.
	var context: Dictionary = progress.daily_context()
	check(not context.is_empty(), "Today's daily context available")
	if not context.is_empty():
		check(await open_screen("daily"), "Daily screen opened")
		check(progress.begin_daily(context), "Daily attempt initialized")
		check(nav.navigate_to_daily_game(context), "Daily gameplay navigation accepted")
		await settle()
		if nav.get_current_screen_id() == "game":
			game = current_scene
			game.set_process(false)
			var daily_id: String = str(game.current_level["targets"][0]["id"])
			game.target_objects[daily_id].find_object()
			life.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
			var daily_row: Dictionary = save.load_progress()["daily"]["active"].get("session", {})
			check(daily_row.get("found", []) == [daily_id], "Daily checkpoint goes into the daily session")
			life.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
			check(game.found_objects.has(daily_id) and game.target_input_controller.input_enabled, "Daily session continues in place")
		else:
			check(false, "Daily game loaded")
	# Verify backup repair without inventing data from an uncommitted temp.
	check(await open_screen("home"), "Return Home for crash-file checks")
	check(save.save_progress(["level_001"]), "Committed recovery seed")
	check(save.save_progress(["level_001", "level_002"]), "Second committed generation")
	write(PATH, "damaged")
	write(PATH + ".tmp", '{"schema_version":1,"completed":["fake_uncommitted"]}')
	progress.reload_progress()
	check(save.recovered_backup and progress.completed.has("level_001") and not progress.completed.has("fake_uncommitted"), "Corruption recovers only a committed generation, not staged temp")
	check(save._read(PATH) != null and save._read(PATH)["completed"] == ["level_001"], "Recovered primary repaired on startup")
	check(not FileAccess.file_exists(PATH + ".bak.stage"), "No temporary previous-generation backup left after success")
	# Closing while active performs one checkpoint; repeated close is safe.
	checkpoint_before = life.checkpoint_attempts
	life.handle_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	life.handle_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(not life.active and life.checkpoint_attempts == checkpoint_before + 1, "Close request checkpoints once")
	finish()

func finish() -> void:
	GAME_CONFIG.set("automatic_progress_save", true)
	CONFIG.set("checkpoint_on_background", true)
	CONFIG.set("pause_on_focus_loss", true)
	CONFIG.set("trim_previews_on_memory_pressure", true)
	clean()
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", passed + failed)
	quit(0 if failed == 0 else 1)
