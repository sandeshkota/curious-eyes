extends SceneTree
## Step 75: safe margins, appearance persistence, inline worlds and practice exit.
const SAFE = preload("res://scripts/ui/safe_layout.gd")
const STYLE = preload("res://scripts/ui/ui_style.gd")
const APP_INFO = preload("res://scripts/core/app_info.gd")
const CONFIG = preload("res://resources/game_config.tres")
var passed := 0
var failed := 0
var settings: Node
var nav: Node
var levels: Node
var progress: Node
var settings_path := "user://step75_test_settings.cfg"
const EXPECTED := 42


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, description: String) -> void:
	if value:
		passed += 1
		print("PASS: ", description)
	else:
		failed += 1
		print("FAIL: ", description)


func settle() -> void:
	for i in 8:
		await process_frame
		await create_timer(0.01).timeout


func open_screen(id: String) -> bool:
	if not nav.navigate_to_root(id):
		return false
	await settle()
	return nav.get_current_screen_id() == id


func safe_child(child: Control, screen: Control) -> bool:
	var r := child.get_global_rect()
	var s := screen.get_global_rect()
	return r.position.x >= s.position.x + 1 and r.position.y >= s.position.y + 1 and r.end.x <= s.end.x - 1 and r.end.y <= s.end.y - 1


func footer_ok(button: Control, screen: Control) -> bool:
	return safe_child(button, screen) and button.get_global_rect().get_center().y > screen.get_global_rect().get_center().y


func bg_color(screen: Control) -> Color:
	return screen.get_node("Background").color


func _run() -> void:
	await process_frame
	settings = root.get_node("SettingsManager")
	nav = root.get_node("NavigationManager")
	levels = root.get_node("LevelManager")
	progress = root.get_node("ProgressManager")
	settings.save_path = settings_path
	if FileAccess.file_exists(settings_path):
		DirAccess.remove_absolute(settings_path)
	settings.reload_settings()
	check(not settings.enabled("dark_mode"), "Existing installs default to light mode")
	var base := Vector4(24, 24, 24, 32)
	var portrait := SAFE.calculate(Vector2(1080, 1920), Vector2(360, 640), Vector2.ZERO, Rect2(0, 30, 360, 590), base, true)
	check(portrait == Vector4(24, 114, 24, 92), "Portrait camera and gesture area convert to logical insets")
	var landscape := SAFE.calculate(Vector2(1920, 1080), Vector2(640, 360), Vector2(10, 20), Rect2(40, 20, 590, 360), base, true)
	check(landscape.x == 114 and landscape.z == 84 and landscape.y >= 96, "Landscape cutouts at left and right handled")
	check(SAFE.calculate(Vector2(1080, 1920), Vector2.ZERO, Vector2.ZERO, Rect2(), base, true) == Vector4(24, 96, 24, 64), "Unavailable platform safe area uses conservative mobile margins")
	check(SAFE.calculate(Vector2.ONE, Vector2.ONE, Vector2.ZERO, Rect2(), base, false) == base, "Desktop normal padding")
	check(APP_INFO.team_name() == "Sandesh Kota", "Updated About creator")
	if not await open_screen("home"):
		check(false, "Home opens")
		_finish()
		return
	var home = current_scene
	check(home.home_art is TextureRect and home.home_art.texture != null, "Home reuses subtle original art")
	check(home.home_art.mouse_filter == Control.MOUSE_FILTER_IGNORE and safe_child(home.play_button, home), "Background does not intercept safe menu buttons")
	check(bg_color(home).is_equal_approx(STYLE.BACKGROUND), "Home starts in light palette")
	home.settings_button.pressed.emit()
	await settle()
	var menu = current_scene
	check(nav.get_current_screen_id() == "settings" and footer_ok(menu.back, menu), "Settings Back fixed at bottom")
	var light_toggle: Color = menu.toggles["dark_mode"].get_theme_stylebox("normal").bg_color
	menu.toggles["dark_mode"].button_pressed = true
	await settle()
	check(settings.enabled("dark_mode") and bg_color(menu).is_equal_approx(STYLE.dark_color(STYLE.BACKGROUND)), "Toggle updates Settings immediately")
	check(menu.toggles["tap_feedback"].get_theme_stylebox("normal").bg_color.is_equal_approx(STYLE.dark_color(STYLE.PRIMARY)), "Dark appearance updates active buttons")
	settings.reload_settings()
	check(settings.enabled("dark_mode"), "Dark mode survives reload")
	menu.toggles["dark_mode"].button_pressed = false
	await settle()
	check(not settings.enabled("dark_mode") and bg_color(menu).is_equal_approx(STYLE.BACKGROUND), "Live switch restores light background")
	check(menu.toggles["dark_mode"].get_theme_stylebox("normal").bg_color.is_equal_approx(light_toggle), "Light toggle style restored")
	menu.toggles["dark_mode"].button_pressed = true
	await settle()
	menu.back.pressed.emit()
	await settle()
	home = current_scene
	check(nav.get_current_screen_id() == "home" and bg_color(home).is_equal_approx(STYLE.dark_color(STYLE.BACKGROUND)), "Returning Home preserves selected dark palette")
	check(home.game_title.get_theme_color("font_color").is_equal_approx(STYLE.dark_color(STYLE.TEXT_PRIMARY)), "Home title has light text on dark canvas")
	home.explore_button.pressed.emit()
	await settle()
	var worlds = current_scene
	check(nav.get_current_screen_id() == "categories" and footer_ok(worlds.back_button, worlds), "Worlds Back at bottom")
	var card = worlds.category_list.get_child(0)
	check(card.level_scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_AUTO and card.level_scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "World level row scrolls horizontally")
	check(not card.explore_button.visible and card.level_tiles.get_child_count() == levels.get_level_count(card.category_id, true), "All enabled levels displayed inline; no extra navigation")
	# Force overflow with repeated preview entries in a local UI fixture. No files
	# or registry entries are modified. Restore the genuine row before launching.
	var entries: Array[Dictionary] = levels.get_levels(card.category_id, true)
	var many: Array[Dictionary] = []
	for i in 9:
		many.append(entries[i % entries.size()])
	card.show_levels(many)
	await settle()
	card.level_scroll.scroll_horizontal = 200
	await settle()
	check(card.level_scroll.get_h_scroll_bar().max_value > card.level_scroll.get_h_scroll_bar().page and card.level_scroll.scroll_horizontal > 0, "Overflowing row can scroll horizontally")
	card.show_levels(entries)
	await settle()
	var tile = card.level_tiles.get_child(0)
	check(tile.size.x >= 216 and tile.size.y >= 216 and tile.level_number > 0 and tile.preview.texture != null, "Tile has large square image and number")
	if card.level_tiles.get_child_count() > 1:
		check(card.level_tiles.get_child(1).disabled == not progress.is_unlocked(card.category_id, card.level_tiles.get_child(1).level_id), "Locked level policy preserved")
	else:
		check(true, "Single-level world supported")
	var selected: String = tile.level_id
	tile.pressed.emit()
	await settle()
	var game = current_scene
	check(nav.get_current_screen_id() == "game" and game.current_level.get("id") == selected, "Tile opens selected game directly")
	if nav.get_current_screen_id() != "game":
		_finish()
		return
	check(nav.get_history() == ["home", "categories"], "No intermediate level screen in history")
	check(safe_child(game.back_button, game) and game.top_bar.get_global_rect().grow(1.0).encloses(game.back_button.get_global_rect()) and absf(game.back_button.get_global_rect().position.x - game.top_bar.get_global_rect().position.x) <= 1.0, "Gameplay Back stays inset at top left")
	check(safe_child(game.play_area, game) and safe_child(game.target_tray, game), "Artwork and tray inset from edges")
	check(game.scene_content.modulate == Color.WHITE, "Dark UI does not recolor game art")
	check(bg_color(game).is_equal_approx(STYLE.dark_color(STYLE.BACKGROUND)), "Gameplay background uses dark mode")
	var item = game.target_tray.items.values()[0]
	check(item.object_name.get_theme_color("font_color").is_equal_approx(STYLE.dark_color(STYLE.TEXT_PRIMARY)), "Freshly populated tray uses dark palette")
	check(game.exit_title.get_theme_color("font_color").is_equal_approx(STYLE.dark_color(STYLE.TEXT_PRIMARY)), "Pause modal uses dark palette")
	game.back_button.pressed.emit()
	game.exit_leave_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "categories", "Game Back returns directly to world list")
	if not await open_screen("rewards"):
		check(false, "Rewards opens")
		_finish()
		return
	check(footer_ok(current_scene.back_button, current_scene) and bg_color(current_scene).is_equal_approx(STYLE.dark_color(STYLE.BACKGROUND)), "Rewards bottom Back and dark theme")
	if not await open_screen("about"):
		check(false, "About opens")
		_finish()
		return
	check(footer_ok(current_scene.back_button, current_scene) and current_scene.team_label.text == "Sandesh Kota", "About creator and footer")
	check(bg_color(current_scene).is_equal_approx(STYLE.dark_color(STYLE.BACKGROUND)), "About follows dark mode")
	check(await open_screen("home"), "Home reopens")
	# Test exact reported sequence on a genuinely fresh installation.
	progress.unfinished.clear()
	progress.completed.clear()
	DirAccess.remove_absolute(settings_path)
	settings.reload_settings()
	current_scene.tutorial_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "tutorial", "Manual How to play available")
	current_scene.back_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "home" and settings.has_seen_tutorial(int(CONFIG.tutorial_revision)), "Back from manual practice acknowledges tutorial")
	current_scene.play_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "game", "Play after manual practice opens real game, not tutorial")
	# Legacy screen retained for internal use.
	check(await open_screen("categories"), "Worlds can be re-opened")
	check(nav.navigate_to_levels("everyday_world"), "Legacy level route remains available")
	await settle()
	check(nav.get_current_screen_id() == "levels" and footer_ok(current_scene.back_button, current_scene), "Legacy Explore Levels bottom Back")
	_finish()


func _finish() -> void:
	if FileAccess.file_exists(settings_path):
		DirAccess.remove_absolute(settings_path)
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED)
	quit(0 if failed == 0 and passed == EXPECTED else 1)
