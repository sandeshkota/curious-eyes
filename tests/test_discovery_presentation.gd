extends SceneTree
const CONFIG = preload("res://resources/discovery_config.tres")
const GAME = preload("res://resources/game_config.tres")
var passed := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func check(value: bool, description: String) -> void:
	if value:
		passed += 1
		print("PASS: ", description)
	else:
		failed += 1
		print("FAIL: ", description)

func frames(count: int = 8) -> void:
	for i in range(count):
		await process_frame

func open(nav: Node, screen: String) -> bool:
	if not nav.navigate_to_root(screen):
		return false
	for i in range(50):
		await process_frame
		if not nav.is_navigating() and nav.get_current_screen_id() == screen:
			return true
	return false

func _run() -> void:
	await process_frame
	var nav = root.get_node("NavigationManager")
	var settings = root.get_node("SettingsManager")
	var level = root.get_node("LevelManager")
	var progress = root.get_node("ProgressManager")
	settings.reset_defaults()
	progress.reset_progress()
	root.size = Vector2i(540, 960)
	check(await open(nav, "home"), "Home opens")
	check(current_scene.find_child("ModeSelector", true, false) != null, "Mode selector available at Home")
	settings.set_gameplay_mode("word")
	check(await open(nav, "categories"), "Explore Worlds opens")
	check(current_scene.find_child("ModeSelector", true, false) == null and settings.gameplay_mode == "word", "Worlds have no mode picker and retain selected mode")
	check(await open(nav, "levels"), "Level list opens")
	check(current_scene.find_child("ModeSelector", true, false) == null and settings.gameplay_mode == "word", "Level list has no mode picker")
	settings.set_gameplay_mode("classic")
	level.select_level("everyday_world", "level_001")
	check(await open(nav, "game"), "Game opens")
	var game = current_scene
	await frames()
	check(game.switch_level("everyday_world", "level_003"), "Eight-clue level loads")
	await frames()
	game.set_process(false)
	var tray = game.target_tray
	var id: String = tray._authored_order[6]
	var target = game.target_objects[id]
	var item = tray.items[id]
	# The frozen Farm uses geometry-only targets. Exercise sprite rendering
	# using an existing imported original without altering fixture files.
	var garden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/level_001.json"))
	target._configure_sprite({"sprite": garden["targets"][0]["sprite"]})
	item.object_icon.texture = target.get_node("Sprite").texture
	var starting_scale: Vector2 = target.scale
	tray.tray_scroll.scroll_horizontal = 0
	await frames()
	check(tray.tray_scroll.get_h_scroll_bar().max_value > tray.tray_scroll.size.x, "Fixture has offscreen clues")
	var hint = game.hint_controller
	var a: float = hint.get_halo_radius(Rect2(0,0,180,30))
	var b: float = hint.get_halo_radius(Rect2(0,0,30,180))
	check(is_equal_approx(a,b) and a > 90.0, "Elongated objects use the same circular halo radius")
	check(hint.get_halo_radius(Rect2(0,0,1,1)) >= GAME.hint_min_radius, "Tiny objects get a minimum halo")
	target.find_object()
	check(target.is_found and not target.can_discover() and game.found_objects.has(id), "Discovery commits immediately and disables repeat taps")
	check(target.visible and target._found_tween != null and target._discovery_outline, "Found object stays visible with outline")
	check(target.get_node("Sprite").material is ShaderMaterial, "Sprite receives alpha silhouette outline shader")
	check(tray.active_discovery_id == id and item.is_found and item.discovery_highlight, "Tray logically marks and highlights immediately")
	check(item.get_index() == 6 and item.found_indicator.modulate.a == 0.0, "Tray item stays in place before checkmark")
	await create_timer(0.23).timeout
	check(target.scale.length() > starting_scale.length() and target.visible, "Discovery grows before fading")
	check(tray.tray_scroll.scroll_horizontal > 0, "Offscreen discovered clue is revealed")
	check(item.found_indicator.modulate.a > 0.0 and item.found_indicator.modulate.a < 1.0, "Checkmark gradually fades in")
	var scroll_before: int = tray.tray_scroll.scroll_horizontal
	await create_timer(CONFIG.tray_seconds() + 0.15).timeout
	check(not target.visible and target._found_tween == null and target.get_node("Sprite").material == null, "Found object disappears and releases effect")
	check(tray.active_discovery_id.is_empty() and item.get_index() == tray.tray_items.get_child_count() - 1, "Checkmark finishes before clue moves to end")
	check(is_equal_approx(item.found_indicator.modulate.a, 1.0) and is_equal_approx(item.object_icon.modulate.a, tray.found_opacity), "Final checkmark and faded thumbnail retained")
	check(tray.tray_scroll.scroll_horizontal == scroll_before, "Reordering does not auto-scroll")
	var first: String = tray._authored_order[0]
	var second: String = tray._authored_order[1]
	game.target_objects[first].find_object()
	game.target_objects[second].find_object()
	check(tray.items[first].is_found and not tray.items[first].discovery_highlight and tray.active_discovery_id == second, "Rapid discovery settles old animation without competing scrolls")
	settings.set_preference("reduced_motion", true)
	check(tray.active_discovery_id.is_empty() and not game.target_objects[second].visible, "Reduced motion settles active effects")
	var third: String = tray._authored_order[2]
	game.target_objects[third].find_object()
	check(not game.target_objects[third].visible and tray.items[third].get_index() == tray.tray_items.get_child_count() - 1, "Reduced-motion discoveries settle immediately")
	settings.set_preference("reduced_motion", false)
	var next: String = tray._authored_order[3]
	game.target_objects[next].find_object()
	nav.lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(tray.active_discovery_id.is_empty() and not game.target_objects[next].visible, "Backgrounding settles celebration without duplicate scoring")
	nav.lifecycle.handle_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(game.switch_level("everyday_world", "level_001"), "Level switch after animation works")
	await frames()
	check(game.found_objects.is_empty() and game.target_tray.active_discovery_id.is_empty(), "New gameplay session has no stale cues")
	var final_id := ""
	for key in game.target_objects:
		final_id = key
		game.target_objects[key].find_object()
	check(game.is_level_completed and not game.completion_overlay.visible, "Completion commits before celebration")
	await create_timer(CONFIG.completion_delay(false) + 0.15).timeout
	check(game.completion_overlay.visible and game.target_tray.active_discovery_id.is_empty() and not game.target_objects[final_id].visible, "Completion overlay waits for final celebration")
	check(await open(nav, "home"), "Leaving animated gameplay is safe")
	settings.reset_defaults()
	progress.reset_progress()
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: 32")
	quit(0 if failed == 0 and passed == 32 else 1)
