extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")
## Step 80 regression checks with real screen trees and isolated fixture saves.
var passed := 0
var failed := 0
var expected := 0
var settings
var nav
var levels

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	expected += 1
	if ok:
		passed += 1
		print("PASS: ", description)
	else:
		failed += 1
		print("FAIL: ", description)

func settle() -> void:
	for i in range(8):
		await process_frame

func open(id: String) -> bool:
	if not nav.navigate_to_root(id):
		return false
	await settle()
	return nav.get_current_screen_id() == id and current_scene != null

func order(tray) -> Array[String]:
	var ids: Array[String] = []
	for child in tray.tray_items.get_children():
		if child.has_signal("clue_pressed"):
			ids.append(child.object_id)
	return ids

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
	settings = root.get_node("SettingsManager")
	nav = root.get_node("NavigationManager")
	levels = root.get_node("LevelManager")
	settings.save_path = "user://step80_ui_settings.cfg"
	root.get_node("SaveManager").save_path = "user://step80_ui_progress.json"
	root.get_node("ProgressManager").reset_progress()
	settings.reset_defaults()
	var baseline_fps := Engine.max_fps
	check(settings.interface_size == "medium", "Medium is the new default")
	var malformed := ConfigFile.new()
	malformed.load(settings.save_path)
	malformed.set_value("developer", "unlocked", "yes")
	malformed.set_value("developer", "fps_cap", 120)
	malformed.set_value("appearance", "interface_size", 123)
	malformed.save(settings.save_path)
	settings.reload_settings()
	check(not settings.hidden_settings_unlocked and settings.fps_cap == 0 and settings.interface_size == "medium", "Malformed new settings fall back safely")
	check(not settings.hidden_settings_unlocked and not settings.set_fps_cap(30), "Hidden FPS requires unlock")
	check(settings.set_interface_size("large") and settings.enabled("large_clues"), "Large maintains legacy preference")
	settings.set_difficulty("expert")
	settings.reload_settings()
	check(settings.interface_size == "large" and settings.difficulty_mode == "expert", "Size and difficulty persist independently")
	check(settings.set_preference("large_clues", false) and settings.interface_size == "medium", "Legacy API updates size")
	check(await open("about"), "About opens")
	var about = current_scene
	for i in range(4):
		about.created_by_button.pressed.emit()
	check(not settings.hidden_settings_unlocked, "Four creator taps do not unlock")
	about._last_credit_tap = Time.get_ticks_msec() - 2000
	about.created_by_button.pressed.emit()
	check(not settings.hidden_settings_unlocked, "Delayed tap resets sequence")
	for i in range(4):
		about.created_by_button.pressed.emit()
	check(settings.hidden_settings_unlocked, "Five consecutive taps unlock")
	settings.reload_settings()
	check(settings.hidden_settings_unlocked, "Unlock persists")
	check(await open("settings"), "Settings opens")
	var screen = current_scene
	check(screen.groups["appearance"].visible and not screen.groups["gameplay"].visible and not screen.groups["audio"].visible, "Basic default sections simplified")
	check(not screen.groups["advanced"].visible and screen.hidden_section.visible and not screen.groups["hidden"].visible, "Advanced and unlocked Hidden start collapsed")
	screen.group_buttons["hidden"].pressed.emit()
	check(screen.groups["hidden"].visible, "Hidden group expands")
	check(settings.set_fps_cap(30) and Engine.max_fps == 30, "Hidden FPS setting applied")
	settings.set_hidden_settings_unlocked(false)
	check(not screen.hidden_section.visible and Engine.max_fps == baseline_fps, "Relock hides tools and restores automatic FPS")
	settings.reset_defaults()
	check(settings.interface_size == "medium" and not settings.hidden_settings_unlocked, "Reset restores simple defaults")
	screen._set_group_expanded("audio", true)
	screen._set_group_expanded("advanced", true)
	for id in screen.groups:
		if id != "hidden":
			screen._set_group_expanded(id, true)
	settings.set_volume("music", 0.55)
	await settle()
	var value: Label = screen.volume_labels["music"]
	check(value.text == "55%" and value.autowrap_mode == TextServer.AUTOWRAP_OFF and value.size.x >= 128, "Volume percentage stays on one line")
	for selector in [screen.interface_selector, screen.difficulty_selector, screen.fps_selector]:
		var texture: Texture2D = selector.get_popup().get_theme_icon("radio_checked")
		check(texture != null and texture.get_width() == 1 and texture.get_image().get_pixel(0, 0).a == 0, "Dropdown radio indicator hidden")
	var scroll = screen.options_scroll
	scroll.scroll_vertical = 0
	await settle()
	var point: Vector2 = scroll.get_global_rect().position + Vector2(40, 180)
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.position = point
	touch.pressed = true
	root.push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = point - Vector2(0, 180)
	drag.relative = Vector2(0, -180)
	root.push_input(drag, true)
	check(scroll.scroll_vertical >= 100, "Raw finger drag scrolls Settings content")
	touch.position = drag.position
	touch.pressed = false
	root.push_input(touch, true)
	var expanded: bool = screen.groups["audio"].visible
	screen.group_buttons["audio"].pressed.emit()
	check(screen.groups["audio"].visible == expanded, "Swipe release cannot toggle group")
	await create_timer(0.25).timeout
	screen.group_buttons["audio"].pressed.emit()
	check(screen.groups["audio"].visible != expanded, "Normal group tap works again")
	check(levels.display_level_number("everyday_world", "level_001") == 1 and levels.display_level_number("everyday_world", "level_003") == 3 and levels.display_level_number("nature_adventures", "level_004") == 1, "Level numbering restarts in each category")
	settings.set_difficulty("original")
	levels.select_level("everyday_world", "level_001")
	check(await open("game"), "Gameplay opens")
	var game = current_scene
	var tray = game.target_tray
	var authored := order(tray)
	var first: String = authored[0]
	var second: String = authored[1]
	var third: String = authored[2]
	var item = tray.items[first]
	check(item.icon_container.custom_minimum_size.x == 136 and item.object_name.get_theme_font_size("font_size") == 30, "Medium clues are larger")
	var tray_height: float = tray.size.y
	var icon_size: float = item.icon_container.custom_minimum_size.x
	mouse_tap(item.get_global_rect().get_center())
	await settle()
	check(tray.focused_id == first and item.clue_focused, "Real tray tap focuses the clue")
	check(item.icon_container.custom_minimum_size.x > icon_size and is_equal_approx(tray_height, tray.size.y), "Focus enlarges clue within fixed tray height")
	check(game.found_objects.is_empty(), "Tray tap does not discover an object")
	tray.focus_clue(second)
	await settle()
	check(not item.clue_focused and tray.items[second].clue_focused, "Only one clue focused at a time")
	game.target_objects[second].find_object()
	await create_timer(DISCOVERY_TIMING.tray_seconds() + 0.15).timeout
	await settle()
	check(order(tray)[-1] == second and tray.focused_id.is_empty(), "Found clue moves to far right and loses focus")
	check(is_equal_approx(tray.items[second].object_icon.modulate.a, 0.20) and is_equal_approx(tray.items[second].object_name.modulate.a, 0.20) and tray.items[second].found_indicator.modulate.a == 1, "Found clues dim, checkmarks remain visible")
	game.target_objects[first].find_object()
	await create_timer(DISCOVERY_TIMING.tray_seconds() + 0.15).timeout
	await settle()
	check(order(tray)[0] == third and order(tray)[-2] == second and order(tray)[-1] == first, "Pending order preserved, found items accumulate at end")
	tray.reset_items()
	await settle()
	check(order(tray) == authored and not item.is_found and item.object_icon.modulate.a == 1, "Tray reset restores authored order and opacity")
	settings.set_interface_size("small")
	await settle()
	check(item.icon_container.custom_minimum_size.x == 116 and game.top_bar.progress_label.get_theme_font_size("font_size") == 26, "Small scales HUD and tray")
	settings.set_interface_size("large")
	await settle()
	check(item.icon_container.custom_minimum_size.x >= 152 and game.top_bar.progress_label.get_theme_font_size("font_size") == 34, "Large scales HUD and tray")
	settings.set_preference("dark_mode", true)
	await settle()
	var hint: Button = game.hint_button
	var style: StyleBoxFlat = hint.get_theme_stylebox("normal")
	check(is_equal_approx(hint.size.x, hint.size.y) and style.corner_radius_top_left == 72 and hint.icon != null, "Circular hint button in dark mode")
	check(style.bg_color.get_luminance() > 0.5, "Hint retains contrasting warm surface")
	for window in [Vector2i(540, 960), Vector2i(360, 800), Vector2i(960, 540)]:
		root.size = window
		await settle()
		var art_rect := Rect2(game.scene_content.global_position, game.scene_size * game.scene_content.scale)
		var header: Rect2 = game.top_bar.get_parent().get_global_rect()
		var play: Rect2 = game.play_area.get_global_rect()
		var clue: Rect2 = tray.get_global_rect()
		print("LAYOUT ", window, " / ", header, " / ", play, " / ", clue, " / ", art_rect)
		check(play.position.y >= header.end.y - 1 and clue.position.y >= play.end.y - 1, "HUD, art and tray do not overlap")
		check(play.position.y - header.end.y <= 7 and clue.position.y - play.end.y <= 7, "Compact gaps around play area")
		check(game.get_global_rect().encloses(clue), "Tray remains inside screen")
	root.size = Vector2i(540, 960)
	await settle()
	check(game.back_button.text == "Back", "Gameplay Back label")
	game.back_button.pressed.emit()
	await settle()
	check(game.exit_confirmation.visible and game.exit_stay_button.text == "×" and game.exit_stay_button.get_parent().name == "PopupHeader" and not game.target_input_controller.input_enabled, "Back popup has top-right close and blocks taps")
	game.exit_stay_button.pressed.emit()
	await settle()
	check(not game.exit_confirmation.visible and game.target_input_controller.input_enabled, "Close returns to gameplay")
	check(game.switch_level("nature_adventures", "level_004"), "Open single-level second category")
	await settle()
	check(game.top_bar.level_number.text == "Level 1", "Second category HUD starts at level 1")
	for target in game.target_objects.values():
		target.find_object()
	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout
	check(game.is_level_completed and game.completion_overlay.categories_button.visible and game.completion_overlay.replay_button.visible, "Final level offers Explore Worlds and Replay")
	game.completion_overlay.categories_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "categories" and not nav.can_go_back(), "Explore Worlds leaves completed game history")
	check(nav.navigate_to_tutorial(false), "Practice opens")
	await settle()
	var practice = current_scene
	check(practice.current_level.get("background") == "res://assets/tutorial/practice_kitchen.png" and practice.scene_size.y > practice.scene_size.x, "Practice uses independent portrait kitchen")
	check(practice.target_objects.size() == 3 and practice.background_layer.texture != null, "Kitchen and all practice clues load")
	_finish()

func _finish() -> void:
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", expected)
	quit(1 if failed else 0)
