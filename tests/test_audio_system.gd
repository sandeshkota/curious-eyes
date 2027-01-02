extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")

var passed := 0
var failed := 0
var events: Array[String] = []
var settings
var manager
var nav
var levels
var path: String
var progress_path: String


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, name: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", name)
	else:
		failed += 1
		print("FAIL: ", name)


func settle() -> void:
	for i in range(6):
		await process_frame


func cleanup(path_value: String) -> void:
	for suffix in ["", ".tmp", ".bak"]:
		if FileAccess.file_exists(path_value + suffix):
			DirAccess.remove_absolute(path_value + suffix)


func _run() -> void:
	root.size = Vector2i(540, 960)
	await process_frame
	settings = root.get_node("SettingsManager")
	manager = settings.audio_manager
	nav = root.get_node("NavigationManager")
	levels = root.get_node("LevelManager")
	path = "user://test_audio_%d.cfg" % OS.get_process_id()
	progress_path = "user://test_audio_%d.json" % OS.get_process_id()
	settings.save_path = path
	root.get_node("SaveManager").save_path = progress_path
	cleanup(path)
	cleanup(progress_path)
	settings.reload_settings()
	check(is_instance_valid(manager) and manager.get_child_count() == 2, "One persistent music and effects player")
	check(manager.config != null and manager.config.get("default_music") is AudioStream, "Music asset imported")
	check(manager.config.get("effects").size() == 5, "Five effects configured")
	for id in ["found", "miss", "hint", "complete", "reward"]:
		var stream: AudioStream = manager.config.get("effects")[id]
		check(stream.get_length() > 0 and stream.get_length() < 3.0, "Short audio: " + id)
	check(not manager.unlocked and not manager.music_player.playing, "Silent before interaction")
	check(not settings.enabled("miss_sound"), "Incorrect sound defaults off")
	check(is_equal_approx(settings.volume("music"), 0.35) and is_equal_approx(settings.volume("sound_effects"), 0.55), "Comfortable default volumes")
	check(not settings.set_volume("bad", 0.3) and not settings.set_volume("music", -1.0) and not settings.set_volume("music", NAN), "Invalid volumes rejected")
	manager.effect_played.connect(func(id: String): events.append(id))
	manager.unlock_audio()
	check(manager.music_player.playing and manager.music_player.stream.loop, "Music starts on interaction and loops")
	var source: AudioStream = manager.music_player.stream
	check(settings.set_volume("music", 0.25) and is_equal_approx(manager.music_player.volume_db, linear_to_db(0.25) - 8.0), "Music volume applied")
	check(settings.set_volume("sound_effects", 0.45) and is_equal_approx(manager.effect_player.volume_db, linear_to_db(0.45) - 6.0), "Independent effects volume applied")
	check(manager.music_player.stream == source, "Volume change does not restart track")
	settings.reload_settings()
	check(is_equal_approx(settings.volume("music"), 0.25) and is_equal_approx(settings.volume("sound_effects"), 0.45), "Volumes persist")
	check(settings.set_preference("music", false) and not manager.music_player.playing, "Music toggle stops music")
	check(manager.play_effect("found"), "Music toggle leaves effects available")
	check(not manager.play_effect("miss"), "Miss sound suppressed independently")
	check(not manager.play_effect("found"), "Rapid effect spam throttled")
	manager._last_effect_time = Time.get_ticks_msec() - 100
	check(settings.set_preference("miss_sound", true) and manager.play_effect("miss"), "Optional miss sound plays")
	check(settings.set_preference("sound_effects", false) and not manager.effect_player.playing and not manager.play_effect("reward"), "Effects master stops and blocks cues")
	check(settings.set_preference("music", true) and manager.music_player.playing, "Music remains independent")
	settings.set_preference("sound_effects", true)
	check(settings.set_volume("music", 0.0) and not manager.music_player.playing, "Zero music volume is silent")
	check(settings.set_volume("sound_effects", 0.0) and not manager.play_effect("reward"), "Zero effects volume is silent")
	settings.set_volume("music", 0.25)
	settings.set_volume("sound_effects", 0.45)
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(manager.music_player.stream_paused and not manager.play_effect("reward"), "Background pauses audio and blocks effects")
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(manager.music_player.playing and not manager.music_player.stream_paused, "Foreground resumes music")
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(manager.music_player.stream_paused, "App pause pauses music")
	root.get_node("NavigationManager").lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(not manager.music_player.stream_paused, "App resume restores music")
	var old_track: AudioStream = manager.music_player.stream
	check(nav.navigate_to_root("home"), "Home navigation")
	await settle()
	check(manager.music_player.stream == old_track, "Music continues across screens")
	check(nav.navigate_to("settings"), "Settings navigation")
	await settle()
	var screen = current_scene
	check(screen.volume_sliders.size() == 2 and screen.toggles.has("miss_sound"), "Audio controls available")
	screen.volume_sliders["music"].value = 0.5
	check(is_equal_approx(settings.volume("music"), 0.5) and screen.volume_labels["music"].text == "50%", "Volume slider saves and shows percentage")
	check(settings.reset_defaults() and settings.volumes == settings.VOLUME_DEFAULTS, "Restore defaults resets volumes")
	check(not settings.enabled("miss_sound"), "Restore defaults resets optional miss cue")
	var original_volume: float = settings.volume("music")
	settings.save_path = path.path_join("missing/settings.cfg")
	check(not settings.set_volume("music", 0.8) and is_equal_approx(settings.volume("music"), original_volume), "Write failure retains saved volume")
	settings.save_path = path

	levels.select_level("everyday_world", "level_001")
	check(nav.navigate_to_root("game"), "Game opens")
	await settle()
	var game = current_scene
	check(manager.music_player.stream == old_track, "Default soundtrack remains across game transition")
	events.clear()
	manager._last_effect_time = Time.get_ticks_msec() - 100
	game.hint_button.pressed.emit()
	check(events == ["hint"], "Successful hint routes audio")
	game.hint_button.pressed.emit()
	check(events == ["hint"], "Rejected duplicate hint is silent")
	manager._last_effect_time = Time.get_ticks_msec() - 100
	game.target_objects["apple_01"].find_object()
	check(events == ["hint", "found"], "Object discovery routes audio")
	game._on_tap_feedback_processed(Vector2.ZERO, "")
	check(events == ["hint", "found"], "Incorrect taps silent by default")
	manager._last_effect_time = Time.get_ticks_msec() - 100
	for id in ["book_01", "egg_01", "spoon_01"]:
		game.target_objects[id].find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(events.has("complete") or events.has("reward"), "Completion routes appropriate milestone cue")
	check(not (events.has("complete") and events.has("reward")), "Completion and reward never layered")
	# Optional category-specific soundtrack selection; preserve default on other screens.
	var original_tracks: Dictionary[String, AudioStream] = manager.config.get("category_music").duplicate()
	var alternate: Dictionary[String, AudioStream] = {"everyday_world": manager.config.get("effects")["reward"]}
	manager.config.set("category_music", alternate)
	manager.refresh()
	check(manager._music_source == manager.config.get("effects")["reward"], "Category-specific music override supported")
	manager.config.set("category_music", original_tracks)
	manager.refresh()
	check(manager._music_source == manager.config.get("default_music"), "Default soundtrack fallback")

	settings.mark_tutorial_seen(1)
	check(settings.set_volume("music", 0.4) and settings.has_seen_tutorial(1), "Volume write preserves onboarding")
	var before_reset: Dictionary = settings.volumes.duplicate()
	check(root.get_node("ProgressManager").reset_progress() and settings.volumes == before_reset, "Progress reset preserves volume preferences")
	settings.set_preference("music", false)
	settings.set_preference("sound_effects", false)
	await create_timer(0.15).timeout
	cleanup(path)
	cleanup(progress_path)
	print("--- AUDIO TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: 50")
	quit(0 if failed == 0 and passed == 50 else 1)
