extends SceneTree
## Regression for a Back control that became detached from the responsive header.
var passed := 0
var failed := 0
var expected := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	expected += 1
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)

func settle() -> void:
	for i in range(8):
		await process_frame

func mouse_tap(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)

func _run() -> void:
	root.size = Vector2i(540, 960)
	await settle()
	var nav = root.get_node("NavigationManager")
	var levels = root.get_node("LevelManager")
	var settings = root.get_node("SettingsManager")
	settings.save_path = "user://back_layout_settings.cfg"
	root.get_node("SaveManager").save_path = "user://back_layout_progress.json"
	root.get_node("ProgressManager").reset_progress()
	settings.reset_defaults()
	levels.select_level("everyday_world", "level_001")
	check(nav.navigate_to_root("game"), "Open gameplay")
	await settle()
	var game = current_scene
	var button: Button = game.back_button
	for dims in [Vector2i(540, 960), Vector2i(360, 800), Vector2i(960, 540), Vector2i(390, 844)]:
		root.size = dims
		await settle()
		var header: Rect2 = game.top_bar.get_global_rect()
		var back: Rect2 = button.get_global_rect()
		print("LAYOUT ", dims, " header=", header, " back=", back)
		check(button.is_visible_in_tree() and not button.disabled and game.get_global_rect().encloses(back), "Back visible and within viewport at " + str(dims))
		check(header.grow(1.0).encloses(back) and absf(back.position.x - header.position.x) <= 1.0, "Back stays at left of gameplay header at " + str(dims))
		check(not back.intersects(game.play_area.get_global_rect()), "Back never overlaps artwork at " + str(dims))
		check(not back.intersects(game.hint_button.get_global_rect()), "Back does not overlap hint at " + str(dims))
	# Real pointer dispatch, rather than emitting pressed directly.
	mouse_tap(button.get_global_rect().get_center())
	await settle()
	check(game.exit_confirmation.visible and not game.target_input_controller.input_enabled, "Actual tap on Back opens exit popup")
	if game.exit_confirmation.visible:
		game.exit_stay_button.pressed.emit()
	await settle()
	check(not game.exit_confirmation.visible and game.target_input_controller.input_enabled, "Close restores gameplay")
	settings.set_preference("dark_mode", true)
	settings.set_interface_size("large")
	await settle()
	check(game.top_bar.get_global_rect().grow(1.0).encloses(button.get_global_rect()) and button.text == "Back", "Back remains visible with Large size and dark theme")
	check(nav.navigate_to_root("tutorial"), "Open practice")
	await settle()
	var practice = current_scene
	check(practice.top_bar.get_global_rect().grow(1.0).encloses(practice.back_button.get_global_rect()), "Practice Back shares responsive header")
	mouse_tap(practice.back_button.get_global_rect().get_center())
	await settle()
	check(nav.get_current_screen_id() != "tutorial", "Practice Back works via actual tap")
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", expected)
	quit(1 if failed else 0)
