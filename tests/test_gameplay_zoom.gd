extends SceneTree

var passed := 0
var failed := 0
var events: Array[String] = []
var game: Control


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, text: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", text)
	else:
		failed += 1
		print("FAIL: ", text)


func mouse(position: Vector2, pressed: bool, button_index: int = MOUSE_BUTTON_LEFT, device: int = 0) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	event.position = position
	event.device = device
	root.push_input(event, true)


func motion(position: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	root.push_input(event, true)


func touch(index: int, position: Vector2, pressed: bool, canceled: bool = false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)


func drag(index: int, position: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = position
	root.push_input(event, true)


func at_area(local: Vector2) -> Vector2:
	return game.play_area.get_global_transform_with_canvas() * local


func view_bounds_ok() -> bool:
	var size: Vector2 = game.play_area.size
	var extent: Vector2 = game.scene_size * game.scene_content.scale.x
	var origin: Vector2 = game.scene_content.position
	for axis in [0, 1]:
		if extent[axis] <= size[axis]:
			if not is_equal_approx(origin[axis], (size[axis] - extent[axis]) / 2.0):
				return false
		elif origin[axis] > 0.01 or origin[axis] < size[axis] - extent[axis] - 0.01:
			return false
	return true


func _run() -> void:
	root.size = Vector2i(540, 960)
	await process_frame
	var nav = root.get_node("NavigationManager")
	var levels = root.get_node("LevelManager")
	levels.select_level("everyday_world", "level_001")
	check(nav.navigate_to_root(nav.SCREEN_GAME), "Gameplay navigation")
	var deadline := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not nav.is_navigating() and current_scene != null and nav.get_current_screen_id() == nav.SCREEN_GAME:
			break
	await process_frame
	await process_frame
	game = current_scene as Control
	if game == null or not "scene_zoom" in game:
		check(false, "Game loaded")
		_finish()
		return
	var zoom = game.scene_zoom
	var input = game.target_input_controller
	zoom.config = load("res://scripts/core/game_config.gd").new()
	zoom.config.scene_zoom_buttons_visible = true
	game._refresh_zoom_controls()
	await process_frame
	await process_frame
	input.tap_processed.connect(func(_point: Vector2, id: String): events.append(id))
	check(game.current_level.get("id") == "level_001", "Garden loaded")
	check(is_equal_approx(zoom.zoom_factor, 1.0) and view_bounds_ok(), "Initial fit")
	check(game.zoom_bar.visible and not game.zoom_bar.get_global_rect().intersects(game.play_area.get_global_rect()) and not game.zoom_bar.get_global_rect().intersects(game.target_tray.get_global_rect()), "Zoom controls outside artwork and tray")
	check(game.zoom_out_button.disabled and game.zoom_reset_button.disabled and not game.zoom_in_button.disabled, "Button availability at fit")

	# Two fingers begin over actual objects; neither contact is a tap.
	var center: Vector2 = zoom.center_in_viewport()
	var apple: Vector2 = game.target_objects["apple_01"].get_global_transform_with_canvas().origin
	touch(0, apple, true)
	check(events.is_empty() and game.found_objects.is_empty(), "Touch down does not select")
	touch(1, center, true)
	check(events.is_empty(), "Second finger does not select")
	var spread := (center - apple).normalized() * 140.0
	drag(1, center + spread)
	check(zoom.zoom_factor > 1.0, "Pinch increases zoom")
	touch(1, center + spread, false)
	touch(0, apple, false)
	check(events.is_empty() and game.found_objects.is_empty(), "Pinch releases produce no tap or miss")
	check(not game.tap_feedback_controller.is_feedback_active(), "Pinch creates no feedback")
	check(view_bounds_ok(), "Pinch view clamped")
	# A touch dragged out over the tray remains captured and cannot become a tap.
	center = zoom.center_in_viewport()
	touch(4, center, true)
	drag(4, center + Vector2(150, 150))
	touch(4, game.target_tray.get_global_rect().get_center(), false)
	check(events.is_empty(), "Drag across HUD produces no invalid tap")
	check(view_bounds_ok(), "Pan cannot expose out-of-bounds artwork")

	# On-screen and desktop zoom controls do not generate gameplay feedback.
	game.zoom_reset_button.pressed.emit()
	check(is_equal_approx(zoom.zoom_factor, 1.0) and view_bounds_ok(), "Reset returns fitted view")
	center = zoom.center_in_viewport()
	mouse(center, true, MOUSE_BUTTON_WHEEL_UP)
	check(zoom.zoom_factor > 1.0 and events.is_empty(), "Mouse wheel zoom has no tap")
	mouse(center, true, MOUSE_BUTTON_WHEEL_DOWN)
	check(is_equal_approx(zoom.zoom_factor, 1.0), "Wheel zoom out returns to fit")
	var zoom_button_center: Vector2 = game.zoom_in_button.get_global_rect().get_center()
	motion(zoom_button_center)
	mouse(zoom_button_center, true)
	mouse(zoom_button_center, false)
	check(zoom.zoom_factor > 1.0 and events.is_empty(), "Zoom button changes only view")
	for i in range(20):
		game._zoom_from_center(true)
	check(is_equal_approx(zoom.zoom_factor, zoom.maximum_zoom()) and game.zoom_in_button.disabled, "Maximum zoom clamped")
	zoom.pan(center, center + Vector2(100000, 100000))
	check(view_bounds_ok(), "Pan positive extreme clamped")
	zoom.pan(center, center - Vector2(200000, 200000))
	check(view_bounds_ok(), "Pan negative extreme clamped")

	# A real tap still uses the transformed target geometry after zoom/pan.
	zoom.reset_zoom()
	apple = game.target_objects["apple_01"].get_global_transform_with_canvas().origin
	zoom.zoom_by(2.0, apple, center)
	apple = game.target_objects["apple_01"].get_global_transform_with_canvas().origin
	check(game.play_area.get_global_rect().has_point(apple), "Target is visible at zoom")
	touch(0, apple, true)
	check(events.is_empty(), "Zoomed target press deferred")
	touch(0, apple, false)
	check(events == ["apple_01"] and game.found_objects.has("apple_01"), "Zoomed touch resolves correct target once")
	mouse(apple, true, MOUSE_BUTTON_LEFT, InputEvent.DEVICE_ID_EMULATION)
	mouse(apple, false, MOUSE_BUTTON_LEFT, InputEvent.DEVICE_ID_EMULATION)
	check(events.size() == 1, "Emulated mouse does not duplicate touch")
	center = zoom.center_in_viewport()
	touch(0, center, true)
	touch(0, center, false, true)
	check(events.size() == 1, "Canceled touch ignored")
	mouse(center, true)
	motion(center + Vector2(130, 0))
	mouse(center + Vector2(130, 0), false)
	check(events.size() == 1, "Mouse drag is not a tap")
	# Disabled input clears any ongoing contact.
	touch(1, center, true)
	input.input_enabled = false
	input.input_enabled = true
	touch(1, center, false)
	check(events.size() == 1, "Disable cancels pending gesture")
	var factor: float = zoom.zoom_factor
	var old_size := root.size
	root.size = Vector2i(720, 405)
	await process_frame
	await process_frame
	check(is_equal_approx(zoom.zoom_factor, factor) and view_bounds_ok(), "Resize preserves zoom with safe bounds")
	root.size = old_size
	await process_frame
	await process_frame
	game._load_selected_level()
	check(is_equal_approx(zoom.zoom_factor, 1.0) and game.found_objects.is_empty(), "Replay resets zoom and progress")
	game.zoom_in_button.pressed.emit()
	check(zoom.zoom_factor > 1.0, "Zoom resumes after replay")
	game._show_loading_error()
	check(game.zoom_in_button.disabled and game.zoom_out_button.disabled, "Error disables zoom controls")
	game._load_selected_level()
	zoom.config.scene_zoom_enabled = false
	game._fit_scene()
	check(not game.zoom_bar.visible and is_equal_approx(zoom.zoom_factor, 1.0), "Config can disable zoom")
	center = zoom.center_in_viewport()
	touch(0, center, true)
	touch(1, center + Vector2(80, 0), true)
	drag(1, center + Vector2(150, 0))
	touch(1, center + Vector2(150, 0), false)
	touch(0, center, false)
	check(events.size() == 1 and is_equal_approx(zoom.zoom_factor, 1.0), "Disabled zoom still suppresses multitouch taps")
	# Even in disabled zoom mode, a normal mouse click resolves once.
	apple = game.target_objects["apple_01"].get_global_transform_with_canvas().origin
	mouse(apple, true)
	check(events.size() == 1, "Mouse press alone is deferred")
	mouse(apple, false)
	check(events.size() == 2 and events.back() == "apple_01", "Mouse click still finds object")
	# A true tap at blank space still reports a miss (not all misses are suppressed).
	var blank := at_area(Vector2(4, 4))
	touch(0, blank, true)
	touch(0, blank, false)
	check(events.size() == 3 and events.back() == "", "True miss still reported")
	_finish()


func _finish() -> void:
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
