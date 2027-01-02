extends SceneTree
const CONTENT = preload("res://scripts/core/content_manager.gd")
const PKG = preload("res://scripts/core/content_package.gd")
const IDS = preload("res://scripts/core/world_share_ids.gd")
const CODES = preload("res://scripts/core/world_codes.gd")
var passed := 0
var failed := 0
var total := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	total += 1
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)

func frames() -> void:
	for i in 10:
		await process_frame

func fetch_fixture(cm: Node, data: Dictionary) -> void:
	cm.catalog_request = true
	cm._received(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), JSON.stringify(data).to_utf8_buffer())

func _run() -> void:
	var lm = root.get_node("LevelManager")
	var cm = lm.content
	var nav = root.get_node("NavigationManager")
	var progress = root.get_node("ProgressManager")
	var base_count: int = lm.get_category_count(true)
	var body := FileAccess.get_file_as_bytes("res://tests/fixtures/content/garden.zip")
	var sha := PKG.hash_bytes(body)
	var level := {"id": "remote_test_90", "name": "Garden download", "sha256": sha, "bytes": body.size()}
	var second := level.duplicate()
	second["id"] = "remote_second_91b"
	var world := {"id": "remote_world_91b", "name": "Coral Adventure", "share_id": "K7M4XP", "levels": [level, second]}
	var secret := {"id": "remote_secret_91b", "name": "Secret Adventure", "share_id": "R8N6TY", "unlock_code_hash": CODES.code_digest("SECRET-91B"), "levels": [{"id":"secret_level_91b", "name":"Secret level", "sha256":sha, "bytes":body.size()}]}
	var data := {"schema_version": 1, "protocol": 1, "categories": [world, secret]}
	check(IDS.candidate("everyday_world") == "FJUZHK", "Python and Godot alias generation agree")
	check(IDS.normalize(" k7m-4xp ") == "K7M4XP" and IDS.formatted("K7M4XP") == "K7M-4XP", "Share IDs are easy to normalize and display")
	check(not IDS.valid("O0I1AA"), "Ambiguous characters excluded")
	check(lm.get_category("everyday_world").has("share_id"), "Legacy bundled world receives a stable alias")
	var bad := data.duplicate(true)
	bad["categories"][1]["share_id"] = "K7M4XP"
	check(CONTENT.parse_catalog(bad).is_empty(), "Duplicate public share ID rejected")
	fetch_fixture(cm, data)
	check(lm.get_category_count(true) == base_count, "Downloaded catalog does not add worlds to My Worlds")
	check(lm.get_level_count(world["id"]) == 2, "Catalog metadata remains queryable for downloading")
	check(lm.discover_worlds().size() == 1, "Only public downloadable worlds appear in Discover")
	check(lm.discover_worlds("k7m-4xp").size() == 1, "Exact case-insensitive share ID search works")
	check(lm.discover_worlds("coral").size() == 1, "Name search works")
	check(lm.discover_worlds("R8N-6TY").is_empty(), "Public ID never bypasses lock")
	check(lm.discover_worlds(IDS.formatted(lm.get_category("everyday_world")["share_id"])).size() == 1, "Search identifies a bundled world")
	check(lm.discover_worlds("K7M-4XP", "downloaded").is_empty(), "Downloaded filter excludes uninstalled worlds")
	check(nav.navigate_to_root("categories"), "My Worlds opens")
	await frames()
	var screen = current_scene
	check(screen.category_list.get_child_count() == base_count and not is_instance_valid(screen.code_button), "My Worlds only includes personal library, no code search")
	screen.discover_button.pressed.emit()
	await frames()
	screen = current_scene
	check(nav.get_current_screen_id() == "discover" and screen.discover_mode, "Separate Discover route opens")
	check(screen.category_list.get_child_count() == 1 and screen.content_refresh.visible, "Discover offers manual catalog refresh")
	screen.search_entry.text = "not a match"
	screen.search_entry.text_changed.emit(screen.search_entry.text)
	check(screen.page_label.text == "1 of 1", "Empty search stays on valid page")
	screen.search_entry.text = "K7M-4XP"
	screen.search_entry.text_changed.emit(screen.search_entry.text)
	check(screen.category_list.get_child(0) is PanelContainer, "Search displays matching world")
	screen._request_download(world["id"], "")
	check(screen.content_confirmation.visible and screen.content_confirmation_text.text.contains("MB"), "Download prompts for size confirmation")
	screen.content_confirmation.dismiss()
	# Real package bytes through the ordinary HTTP result/installation path.
	cm.active = lm.get_level(world["id"], level["id"])
	cm._received(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), body)
	check(cm.installed.has(level["id"]), "Verified package installed")
	check(lm.get_category_count(true) == base_count + 1, "First successful download adds world to library")
	check(cm.world_download_info(world["id"])["installed"] == 1 and cm.world_download_info(world["id"])["missing"] == 1, "Partial world state and pending bytes")
	check(lm.discover_worlds("K7M-4XP", "downloaded").size() == 1, "Partial world shown in downloaded filter")
	screen.handle_system_back()
	await frames()
	screen = current_scene
	check(nav.get_current_screen_id() == "categories" and screen.category_list.get_child_count() == base_count + 1, "Returning from Discover displays newly installed world")
	# Unpublishing does not delete verified content from the player's library.
	fetch_fixture(cm, {"schema_version":1,"protocol":1,"categories":[]})
	check(lm.get_category_count(true) == base_count + 1 and lm.get_category(world["id"]).get("catalog_retired", false), "Unpublished installed world preserved")
	check(lm.discover_worlds("K7M-4XP").is_empty(), "Unpublished world no longer advertised for download")
	check(cm.world_download_info(world["id"])["missing"] == 0, "Retired levels are not requested")
	var restored = CONTENT.new()
	root.add_child(restored)
	restored.initialize(lm)
	check(restored.has_downloaded_world(lm.get_category(world["id"])), "Installed world metadata reloads offline after unpublish")
	restored.free()
	cm.publish_registry()
	check(lm.select_level(world["id"], level["id"]), "Preserved retired download playable")
	progress.completed[level["id"]] = true
	screen._request_remove(world["id"])
	check(screen.remove_confirmation.visible, "World removal requires confirmation")
	screen.handle_system_back()
	check(not screen.remove_confirmation.visible and cm.installed.has(level["id"]), "Back cancels deletion")
	screen._request_remove(world["id"])
	screen.remove_confirmation.action_button.pressed.emit()
	check(not cm.installed.has(level["id"]) and lm.get_category_count(true) == base_count, "Confirmed removal frees library membership")
	check(progress.is_completed(level["id"]), "Deleting world preserves completion")
	check(not FileAccess.file_exists(PKG.ROOT + "/" + level["id"] + "/" + sha + "/ready.json"), "Stored package revision removed")
	# New public catalog allows redownload and unlocked secret remains explicit.
	fetch_fixture(cm, data)
	check(lm.discover_worlds("K7M-4XP", "new").size() == 1, "Deleted world available for redownload")
	check(lm.redeem_world_code("secret-91b").get("ok", false), "Existing unlock code works separately")
	check(lm.discover_worlds("R8N-6TY").size() == 1, "Redeemed secret becomes discoverable")
	check(lm.get_category_count(true) == base_count, "Unlocked but uninstalled world stays out of library")
	cm.delete_all()
	PKG.remove_tree(PKG.ROOT)
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", total)
	print("Expected: ", total)
	quit(1 if failed else 0)
