extends SceneTree
## Curious Eyes - Step 59F: Category selection regression tests.
## Run with the existing consolidated test runner.

const CATEGORY_PATH = "res://scenes/menus/category_selection_screen.tscn"
const CARD_PATH = "res://scenes/components/category_card.tscn"
const THUMBNAIL_PATH = "res://assets/backgrounds/garden_001.png"
const EXPECTED = 38

var passed := 0
var failed := 0
var navigation: Node
var manager: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- CATEGORY SELECTION TESTS ---")
	await process_frame
	navigation = root.get_node_or_null("NavigationManager")
	manager = root.get_node_or_null("LevelManager")
	_check(navigation != null, "NavigationManager available")
	_check(manager != null, "LevelManager available")
	if navigation == null or manager == null:
		_finish()
		return

	if not manager.is_registry_loaded():
		manager.load_registry()
	_check(manager.is_registry_loaded(), "Registry loaded")
	var categories: Array[Dictionary] = manager.get_categories(true)
	_check(not categories.is_empty(), "Enabled categories available")

	print("Home and category navigation")
	var accepted: bool = navigation.navigate_to_root(navigation.SCREEN_HOME)
	_check(accepted, "Home navigation accepted")
	var home_ready: bool = await _wait_for_screen(navigation.SCREEN_HOME)
	_check(home_ready, "Home screen loaded")
	if not home_ready:
		_finish()
		return

	var home = current_scene
	var explore = home.get("explore_button")
	_check(explore is Button and not explore.disabled, "Home Explore enabled")
	if not explore is Button:
		_finish()
		return
	explore.pressed.emit()
	var opened: bool = await _wait_for_screen(navigation.SCREEN_CATEGORIES)
	_check(opened, "Explore opens category screen")
	if not opened:
		_finish()
		return

	var screen = current_scene
	_check(screen.scene_file_path == CATEGORY_PATH, "Correct category scene")
	_check(navigation.can_go_back(), "Back history available")

	print("Category population")
	var category_list: VBoxContainer = screen.get("category_list")
	var status: Label = screen.get("status_label")
	_check(category_list != null and category_list.get_child_count() == categories.size(),
		"One card per enabled category")
	if category_list == null or status == null:
		_finish()
		return

	_check(not status.visible, "No status message for valid registry")
	var ids_ok := true
	var labels_ok := true
	var counts_ok := true
	var buttons_ok := true
	var unique_ids: Array[String] = []
	for index in range(mini(category_list.get_child_count(), categories.size())):
		var card = category_list.get_child(index)
		var data: Dictionary = categories[index]
		var id: String = str(data.get("id", ""))
		var count: int = manager.get_level_count(id, true)
		var expected_count: String = "1 level" if count == 1 else "%d levels" % count
		ids_ok = ids_ok and card.category_id == id and bool(data.get("enabled", true))
		labels_ok = labels_ok and card.category_name.text == str(data.get("name", "Category Name"))
		counts_ok = counts_ok and card.progress_bar.max_value == maxi(1, count) and not card.level_count_label.is_visible_in_tree()
		buttons_ok = buttons_ok and not card.explore_button.visible and card.level_tiles.get_child_count() == count
		if unique_ids.has(card.category_id):
			ids_ok = false
		unique_ids.append(card.category_id)

	_check(ids_ok and unique_ids.size() == categories.size(), "Enabled category IDs are unique and ordered")
	_check(labels_ok and not unique_ids.is_empty(), "Category names match registry")
	_check(counts_ok and not unique_ids.is_empty(), "Level counts match registry")
	_check(buttons_ok and not unique_ids.is_empty(), "Inline tile count matches levels; extra Explore step hidden")
	var old_cards: Array = []
	for child in category_list.get_children():
		old_cards.append(weakref(child))
	screen.populate_categories()
	screen.populate_categories()
	await process_frame
	await process_frame
	_check(category_list.get_child_count() == categories.size(), "Repopulation creates no duplicate cards")
	var freed := true
	for reference in old_cards:
		freed = freed and reference.get_ref() == null
	_check(freed, "Previous cards released")

	print("Direct level selection")
	var selected_ids: Array[String] = []
	screen.level_selected.connect(func(cid: String, lid: String): selected_ids.append(cid + "/" + lid))
	var playable_card = null
	var tile = null
	for child in category_list.get_children():
		for candidate in child.level_tiles.get_children():
			if candidate is Button and not candidate.disabled:
				playable_card = child
				tile = candidate
				break
		if tile != null:
			break
	_check(tile != null, "Playable level tile exists")
	var category_id: String = ""
	var level_id: String = ""
	if tile != null:
		category_id = playable_card.category_id
		level_id = tile.level_id
		tile.pressed.emit()
		_check(selected_ids == [category_id + "/" + level_id], "Tile emits exactly one correct selection")
	else:
		_check(false, "Tile emits exactly one correct selection")

	var game_open: bool = await _wait_for_screen(navigation.SCREEN_GAME)
	_check(game_open and current_scene.current_level.get("id") == level_id,
		"Tile opens gameplay directly")
	_check(manager.get_current_category_id() == category_id and manager.get_current_level_id() == level_id
		and navigation.get_history() == [navigation.SCREEN_HOME, navigation.SCREEN_CATEGORIES],
		"Gameplay selection and shortened history are correct")
	if not game_open:
		_finish()
		return
	current_scene.back_button.pressed.emit()
	current_scene.exit_leave_button.pressed.emit()
	var categories_open: bool = await _wait_for_screen(navigation.SCREEN_CATEGORIES)
	_check(categories_open, "Back from gameplay returns to worlds")
	if not categories_open:
		_finish()
		return
	screen = current_scene

	print("Standalone card behavior")
	var card_scene := load(CARD_PATH) as PackedScene
	if card_scene == null:
		_finish()
		return
	var card = card_scene.instantiate()
	var data := {"id": "test_world", "name": "Test World", "description": "Test description",
		"enabled": true, "thumbnail": null}
	card.configure(data, 1)
	root.add_child(card)
	_check(card.category_id == "test_world" and card.category_name.text == "Test World",
		"Configure before ready works")
	_check(card.description_label.text == "Test description" and card.description_label.visible,
		"Description rendered")
	_check(card.level_count_label.text == "1 level", "Singular level count")
	_check(not card.explore_button.disabled and card.explore_button.text == "Explore", "Playable card enabled")
	_check(card.thumbnail.texture == null and card.placeholder_label.visible and not card.thumbnail.visible,
		"Null thumbnail shows placeholder")

	var card_ids: Array[String] = []
	card.category_selected.connect(func(id: String): card_ids.append(id))
	card.configure(data, 0)
	_check(card.level_count_label.text == "0 levels", "Zero level count")
	_check(card.explore_button.disabled and card.explore_button.text == "Coming Soon",
		"Empty category marked Coming Soon")
	card.explore_button.pressed.emit()
	_check(card_ids.is_empty(), "Empty category emits no signal")
	data["enabled"] = false
	card.configure(data, 3)
	_check(card.explore_button.disabled and card.level_count_label.text == "3 levels",
		"Disabled category cannot be explored")
	card.explore_button.pressed.emit()
	_check(card_ids.is_empty(), "Disabled category emits no signal")

	data["enabled"] = true
	data["thumbnail"] = "res://missing_category_thumbnail_test.png"
	card.configure(data, 2)
	_check(card.placeholder_label.visible and card.thumbnail.texture == null, "Missing thumbnail fallback")
	data["thumbnail"] = THUMBNAIL_PATH
	card.configure(data, 2)
	_check(card.thumbnail.texture is Texture2D and card.thumbnail.visible and not card.placeholder_label.visible,
		"Valid thumbnail replaces placeholder")
	data["description"] = ""
	data["thumbnail"] = null
	card.configure(data, 2)
	_check(not card.description_label.visible and not card.explore_button.disabled,
		"Reconfiguration restores exploration and hides empty description")
	card.explore_button.pressed.emit()
	_check(card_ids == ["test_world"], "Reconfigured card emits exactly once")
	card.queue_free()
	await process_frame

	print("Back navigation")
	screen.back_button.pressed.emit()
	var returned: bool = await _wait_for_screen(navigation.SCREEN_HOME)
	_check(returned, "Back returns to Home")
	_finish()


func _wait_for_screen(screen_id: String) -> bool:
	# Bounded real-time polling also supports deferred scene changes and transitions.
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not navigation.is_navigating() and current_scene != null:
			if navigation.get_current_screen_id() == screen_id and current_scene.is_node_ready():
				await process_frame
				return true
		await create_timer(0.02).timeout
	return false


func _check(condition: bool, label: String) -> void:
	if condition:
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
