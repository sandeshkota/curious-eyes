extends SceneTree
## Step 60G: Level list, card behavior and gameplay launch.
const EXPECTED = 38
const LEVELS_PATH = "res://scenes/menus/level_selection_screen.tscn"
const CARD_PATH = "res://scenes/components/level_card.tscn"
const GARDEN = "res://assets/backgrounds/garden_001.png"
var passed := 0
var failed := 0
var nav: Node
var manager: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- LEVEL SELECTION TESTS ---")
	await process_frame
	nav = root.get_node_or_null("NavigationManager")
	manager = root.get_node_or_null("LevelManager")
	_check(nav != null and manager != null, "Managers available")
	if nav == null or manager == null:
		_finish()
		return
	_check(nav.is_screen_registered(nav.SCREEN_LEVELS) and nav.get_screen_path(nav.SCREEN_LEVELS) == LEVELS_PATH,
		"Level selection registered")
	_check(manager.is_registry_loaded(), "Registry loaded")
	var original_category: String = manager.get_current_category_id()
	var original_level: String = manager.get_current_level_id()

	_check(nav.navigate_to_root(nav.SCREEN_CATEGORIES), "Open categories accepted")
	var categories_ready: bool = await _wait_screen(nav.SCREEN_CATEGORIES)
	_check(categories_ready, "Categories opened")
	if not categories_ready:
		_finish()
		return
	_check(nav.navigate_to_levels("everyday_world"), "Open Everyday World accepted")
	var levels_ready: bool = await _wait_screen(nav.SCREEN_LEVELS)
	_check(levels_ready, "Level selection opened")
	if not levels_ready:
		_finish()
		return

	var screen = current_scene
	var entries: Array[Dictionary] = manager.get_levels("everyday_world", true)
	_check(screen.category_id == "everyday_world" and nav.get_level_category_id() == "everyday_world",
		"Selected category context preserved")
	_check(screen.category_name_label.text == manager.get_category("everyday_world").get("name"), "Category name displayed")
	_check(screen.level_list.get_child_count() == entries.size() and not entries.is_empty(), "One card per enabled level")
	_check(not screen.status_label.visible, "Valid category has no error status")
	_check(manager.get_current_category_id() == original_category and manager.get_current_level_id() == original_level,
		"Browsing leaves gameplay selection unchanged")

	var ids_ok := true
	var metadata_ok := true
	var garden_card = null
	for index in range(mini(screen.level_list.get_child_count(), entries.size())):
		var card = screen.level_list.get_child(index)
		var entry: Dictionary = entries[index]
		var id: String = str(entry.get("id"))
		ids_ok = ids_ok and card.level_id == id
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(entry.get("path"))))
		if data is Dictionary:
			metadata_ok = metadata_ok and card.level_name == data.get("name") and card.level_number == int(data.get("level_number", 0))
		else:
			metadata_ok = false
		if id == "level_001":
			garden_card = card
	_check(ids_ok and not entries.is_empty(), "Level IDs match registry order")
	_check(metadata_ok and not entries.is_empty(), "Names and numbers match level JSON")
	_check(garden_card != null and garden_card.thumbnail.texture is Texture2D and not garden_card.placeholder_label.visible,
		"Garden thumbnail loaded")
	_check(garden_card != null and not garden_card.play_button.disabled, "Garden is playable")

	var old_cards: Array = []
	for child in screen.level_list.get_children():
		old_cards.append(weakref(child))
	screen.populate_levels()
	screen.populate_levels()
	await process_frame
	await process_frame
	_check(screen.level_list.get_child_count() == entries.size(), "Repopulation prevents duplicate cards")
	var released := true
	for ref in old_cards:
		released = released and ref.get_ref() == null
	_check(released, "Old cards freed")

	screen.configure("nature_adventures")
	_check(screen.category_id == "nature_adventures" and screen.level_list.get_child_count() == manager.get_level_count("nature_adventures", true),
		"Category reconfiguration displays correct levels")
	screen.configure("missing_category_for_test")
	_check(screen.status_label.visible and screen.level_list.get_child_count() == 0, "Unknown category handled safely")
	screen.configure("everyday_world")
	_check(not screen.status_label.visible and screen.level_list.get_child_count() == entries.size(), "Valid category recovers after invalid category")
	_check(screen._read_level_metadata("res://missing_level_for_test.json", "missing").is_empty(), "Missing level metadata rejected")

	print("Standalone level card")
	var card_scene := load(CARD_PATH) as PackedScene
	if card_scene == null:
		_finish()
		return
	var card = card_scene.instantiate()
	card.configure("test_level", 7, "Test Level", GARDEN)
	root.add_child(card)
	_check(card.level_number_label.text == "Level 7" and card.level_name_label.text == "Test Level", "Configure before ready")
	_check(card.thumbnail.texture is Texture2D and card.thumbnail.visible and not card.placeholder_label.visible, "Valid thumbnail displayed")
	var card_ids: Array[String] = []
	card.level_selected.connect(func(id: String): card_ids.append(id))
	card.play_button.pressed.emit()
	_check(card_ids == ["test_level"], "Play emits correct ID")
	card.configure("test_level", 7, "Test Level", "res://missing_thumbnail_for_test.png", false)
	_check(card.thumbnail.texture == null and card.placeholder_label.visible, "Missing thumbnail fallback")
	_check(card.play_button.disabled and card.play_button.text == "Coming Soon", "Unavailable card disabled")
	card.play_button.pressed.emit()
	_check(card_ids.size() == 1, "Unavailable card cannot emit")
	card.configure("", 7, "Test Level")
	_check(card.play_button.disabled, "Empty ID cannot be played")
	card.configure("test_level", 8, "Updated Level")
	_check(not card.play_button.disabled and card.level_name_label.text == "Updated Level", "Reconfiguration restores Play")
	card.queue_free()
	await process_frame

	print("Launch and failure recovery")
	var first = null
	for child in screen.level_list.get_children():
		if child.level_id == "level_001":
			first = child
			break
	if first == null:
		_finish()
		return
	screen._on_level_selected("missing_level_for_test")
	_check(screen.status_label.visible and not first.play_button.disabled and not screen.back_button.disabled, "Invalid selection restores controls")
	var game_path: String = nav.get_screen_path(nav.SCREEN_GAME)
	nav._screen_paths[nav.SCREEN_GAME] = "res://missing_game_for_test.tscn"
	first.play_button.pressed.emit()
	nav._screen_paths[nav.SCREEN_GAME] = game_path
	_check(current_scene == screen and screen.status_label.visible, "Navigation failure stays on level list")
	_check(not first.play_button.disabled and not screen.back_button.disabled, "Navigation failure permits retry")
	var selected: Array = []
	screen.level_selected.connect(func(cat: String, id: String): selected.append([cat, id]))
	first.play_button.pressed.emit()
	first.play_button.pressed.emit()
	_check(selected == [["everyday_world", "level_001"]], "Rapid duplicate Play emits once")
	var game_ready: bool = await _wait_screen(nav.SCREEN_GAME)
	_check(game_ready, "Play navigates to game")
	if not game_ready:
		_finish()
		return
	_check(manager.get_current_category_id() == "everyday_world" and manager.get_current_level_id() == "level_001", "Exact gameplay selection")
	_check(current_scene.current_level.get("id") == "level_001", "Game loaded selected level")
	_check(nav.get_history() == [nav.SCREEN_CATEGORIES, nav.SCREEN_LEVELS], "Navigation history preserved")
	_finish()


func _wait_screen(id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not nav.is_navigating() and current_scene != null and nav.get_current_screen_id() == id:
			await process_frame
			await process_frame
			return true
		await create_timer(0.02).timeout
	return false


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)


func _finish() -> void:
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED)
	quit(0 if failed == 0 and passed == EXPECTED else 1)
