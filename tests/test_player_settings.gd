extends SceneTree
var passed := 0
var failed := 0
func _initialize() -> void:
	_run.call_deferred()
func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)
func _run() -> void:
	await process_frame
	var manager = root.get_node("SettingsManager")
	manager.save_path = "user://test_step62_settings.cfg"
	for suffix in ["", ".tmp"]:
		if FileAccess.file_exists(manager.save_path + suffix):
			DirAccess.remove_absolute(manager.save_path + suffix)
	manager.reload_settings()
	check(manager.enabled("tap_feedback"), "Feedback default")
	check(manager.enabled("adaptive_touch"), "Assistance default")
	check(manager.enabled("music") and manager.enabled("sound_effects"), "Audio defaults")
	check(not manager.set_preference("unknown", false), "Unknown rejected")
	check(manager.set_preference("tap_feedback", false), "Save feedback")
	check(not manager.enabled("tap_feedback"), "Feedback disabled")
	check(manager.set_preference("adaptive_touch", false), "Save assistance")
	check(manager.set_preference("music", false), "Save music")
	check(manager.set_preference("sound_effects", false), "Save effects")
	manager.reload_settings()
	check(not manager.enabled("tap_feedback") and not manager.enabled("adaptive_touch"), "Gameplay preferences persist")
	check(not manager.enabled("music") and not manager.enabled("sound_effects"), "Audio preferences persist")
	var screen = load("res://scenes/menus/settings_screen.tscn").instantiate()
	root.add_child(screen)
	check(screen.toggles.size() == manager.DEFAULTS.size() - 1 and screen.interface_selector.item_count == 3, "All preference controls available")
	check(not screen.toggles["tap_feedback"].button_pressed, "UI reflects saved value")
	screen.toggles["tap_feedback"].button_pressed = true
	check(manager.enabled("tap_feedback"), "UI updates preference")
	screen._reset()
	check(manager.enabled("adaptive_touch") and screen.toggles["adaptive_touch"].button_pressed, "Reset refreshes UI")
	manager.reload_settings()
	check(manager.settings == manager.DEFAULTS, "Reset persists")
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	cfg.set_value("preferences", "music", "invalid")
	cfg.set_value("preferences", "tap_feedback", false)
	cfg.save(manager.save_path)
	manager.reload_settings()
	check(manager.enabled("music") and not manager.enabled("tap_feedback"), "Invalid field defaults independently")
	var f := FileAccess.open(manager.save_path, FileAccess.WRITE)
	f.store_string("broken")
	f.close()
	manager.reload_settings()
	check(manager.settings == manager.DEFAULTS, "Corrupt file defaults")
	var path: String = manager.save_path
	manager.save_path = "user://missing_step62_directory/settings.cfg"
	check(not manager.set_preference("music", false) and manager.enabled("music"), "Write failure preserves state")
	manager.save_path = path
	check(root.get_node("NavigationManager").is_screen_registered("settings"), "Settings registered")
	screen.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 and passed == 20 else 1)
