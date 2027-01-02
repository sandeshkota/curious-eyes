extends SceneTree
## Step 81: real scene navigation, Android notification routing, offline redemption.
const CODES = preload("res://scripts/core/world_codes.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
var passed := 0
var failed := 0
var expected := 0
var nav
var levels
var settings
var progress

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

func open(id: String) -> bool:
	if not nav.navigate_to_root(id):
		return false
	await settle()
	return nav.get_current_screen_id() == id

func system_back() -> void:
	nav.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await settle()

func _run() -> void:
	root.size = Vector2i(540, 960)
	await settle()
	nav = root.get_node("NavigationManager")
	levels = root.get_node("LevelManager")
	settings = root.get_node("SettingsManager")
	progress = root.get_node("ProgressManager")
	levels.unlock_save_path = "user://step81_world_codes.cfg"
	root.get_node("SaveManager").save_path = "user://step81_progress.json"
	settings.save_path = "user://step81_settings.cfg"
	if FileAccess.file_exists(levels.unlock_save_path):
		DirAccess.remove_absolute(levels.unlock_save_path)
	levels.reload_world_unlocks()
	settings.reset_defaults()
	progress.reset_progress()
	check(not quit_on_go_back, "System Back does not automatically quit")
	check(CODES.code_digest(" garden-81 ") == "GARDEN-81".sha256_text(), "Code trim and case normalization")
	check(CODES.code_digest("too short!") == "" and CODES.code_digest("abc") == "" and CODES.code_digest("ßabc") == "", "Invalid codes rejected")
	var data: Dictionary = {"schema_version": 1, "categories": levels.get_categories(false)}
	var secret_index := -1
	for i in range(data.categories.size()):
		if data.categories[i].id == "nature_adventures":
			secret_index = i
	check(secret_index >= 0, "Fixture has second category")
	if secret_index < 0:
		_finish()
		return
	data.categories[secret_index]["unlock_code_hash"] = CODES.code_digest("NATURE-81")
	var initial: Dictionary = data.duplicate(true)
	check(VALIDATOR.validate_registry(data).is_empty(), "Optional code hash validates")
	data.categories[0]["unlock_code_hash"] = data.categories[secret_index]["unlock_code_hash"]
	check(not VALIDATOR.validate_registry(data).is_empty(), "Duplicate code rejected")
	data.categories[0]["unlock_code_hash"] = "not a hash"
	check(not VALIDATOR.validate_registry(data).is_empty(), "Malformed hash rejected")
	levels._categories.assign(initial.categories)
	check(levels.get_category_count(true) == 1 and levels.get_category_count(false) >= 2, "Locked world hidden from playable category queries")
	check(levels.get_levels("nature_adventures", true).is_empty() and levels.get_levels("nature_adventures", false).size() == 1, "Locked levels unavailable but registry metadata preserved")
	check(not levels.select_level("nature_adventures", "level_004") and not nav.navigate_to_levels("nature_adventures"), "Direct navigation cannot bypass lock")
	check(not progress.is_unlocked("nature_adventures", "level_004"), "Continue/progression cannot expose locked levels")
	check(await open("home"), "Home opens")
	var home = current_scene
	check(home.close_app_button.visible and home.close_app_button.text == "Close App", "Close App action visible")
	await system_back()
	check(current_scene == home and home.close_popup.visible, "Android Back on home opens confirmation")
	await system_back()
	check(not home.close_popup.visible and current_scene == home, "Android Back cancels close confirmation")
	home.close_app_button.pressed.emit()
	check(home.close_popup.visible, "Close App button opens same confirmation")
	home.close_popup.cancel_button.pressed.emit()
	home.explore_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "categories", "Home Explore opens worlds")
	var screen = current_scene
	check(screen.category_list.get_child_count() == 1, "Locked world is absent from Explore")
	var card = screen.category_list.get_child(0)
	check(card.progress_bar.visible and not card.description_label.visible and not card.level_count_label.is_visible_in_tree(), "Inline world uses progress bar without subtitles")
	check(not screen.get_node("MainMargin/MainLayout/TitleContainer/Subtitle").visible, "Explore page subtitle removed")
	check(card.progress_bar.get_global_rect().position.x > card.category_name.get_global_rect().position.x, "Progress bar is beside world name")
	screen.discover_button.pressed.emit()
	await settle()
	screen = current_scene
	check(nav.get_current_screen_id() == "discover" and screen.code_button != null, "Discover contains the unlock-code action")
	screen.code_button.pressed.emit()
	check(screen.code_popup.visible, "Enter world code opens modal")
	screen.code_entry.text = "wrong"
	screen.code_popup.action_button.pressed.emit()
	check(screen.code_popup.visible and not screen.code_status.text.is_empty() and levels.get_category_count(true) == 1, "Wrong code is rejected in popup")
	await system_back()
	check(not screen.code_popup.visible and current_scene == screen, "System Back closes code modal before navigating")
	screen.code_button.pressed.emit()
	screen.code_entry.text = " nature-81 "
	screen.code_popup.action_button.pressed.emit()
	await settle()
	check(not screen.code_popup.visible and levels.get_category_count(true) == 2 and screen.status_label.visible, "Correct code grants the bundled world")
	await system_back()
	screen = current_scene
	check(nav.get_current_screen_id() == "categories" and screen.category_list.get_child_count() == 2, "Back returns to My Worlds with unlocked world")
	check(levels.get_level_count("nature_adventures") == 1 and progress.is_unlocked("nature_adventures", "level_004"), "Unlocked world is playable")
	check(levels.redeem_world_code("NATURE-81").get("already", false), "Repeated code is idempotent")
	levels.reload_world_unlocks()
	check(levels.get_category_count(true) == 2, "Unlock survives save reload")
	progress.reset_progress()
	levels.reload_world_unlocks()
	check(levels.get_category_count(true) == 2, "Reset progress does not revoke redeemed world")
	var original_worlds: Dictionary = levels._world_unlocks.duplicate()
	var bad_path: String = levels.unlock_save_path
	levels._world_unlocks.clear()
	levels.unlock_save_path = "user://missing-directory/code.cfg"
	check(not levels.redeem_world_code("NATURE-81").ok and levels.get_category_count(true) == 1, "Save failure does not grant temporary access")
	levels.unlock_save_path = bad_path
	levels.reload_world_unlocks()
	check(levels._world_unlocks == original_worlds, "Failed write leaves persistent unlock intact")
	# Disabled worlds stay disabled even with a valid prior code.
	levels._categories[secret_index]["enabled"] = false
	check(not levels.redeem_world_code("NATURE-81").ok and levels.get_level_count("nature_adventures") == 0, "Disabled category cannot be redeemed")
	levels._categories[secret_index]["enabled"] = true
	levels._categories[secret_index]["unlock_code_hash"] = CODES.code_digest("NEW-81")
	check(levels.get_level_count("nature_adventures") == 0, "Changed code invalidates old redemption")
	levels._categories.assign(initial.categories)
	await system_back()
	check(nav.get_current_screen_id() == "home", "Android Back follows Explore to Home")
	home = current_scene
	home.settings_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() == "settings", "Settings opens")
	var menu = current_scene
	menu._request_progress_reset()
	await system_back()
	check(not menu.reset_confirmation.visible and current_scene == menu, "System Back dismisses reset confirmation")
	await system_back()
	check(nav.get_current_screen_id() == "home", "System Back follows Settings to Home")
	levels.select_level("everyday_world", "level_001")
	check(await open("game"), "Game opens")
	var game = current_scene
	game.target_objects["apple_01"].find_object()
	await settle()
	await system_back()
	check(game.exit_confirmation.visible and not game.target_input_controller.input_enabled, "System Back invokes save/exit popup during play")
	await system_back()
	check(not game.exit_confirmation.visible and game.target_input_controller.input_enabled and game.found_objects.has("apple_01"), "Second Back closes popup preserving game")
	game.hint_button.pressed.emit()
	await settle()
	check(game.hint_controller.is_hint_active() and game.hint_controller.get_highlight_bounds().has_area(), "Enhanced hint draws on valid target bounds")
	game.hint_controller.apply_comfort(true,true)
	game.hint_controller.queue_redraw()
	await settle()
	check(game.hint_controller._current_alpha() == 1.0, "Reduced-motion hint stays fully visible")
	await system_back()
	game.exit_leave_button.pressed.emit()
	await settle()
	check(nav.get_current_screen_id() != "game", "Save and exit works after native Back")
	_finish()

func _finish() -> void:
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", expected)
	quit(1 if failed else 0)
