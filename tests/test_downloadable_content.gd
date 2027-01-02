extends SceneTree
const CONTENT = preload("res://scripts/core/content_manager.gd")
const PKG = preload("res://scripts/core/content_package.gd")
const PATHS = preload("res://scripts/core/content_paths.gd")
const LOADER = preload("res://scripts/core/level_loader.gd")
const TEX = preload("res://scripts/core/texture_service.gd")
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
	var lm = root.get_node("LevelManager")
	var pm = root.get_node("ProgressManager")
	var cm = lm.content
	var nav = root.get_node("NavigationManager")
	var bytes := FileAccess.get_file_as_bytes("res://tests/fixtures/content/garden.zip")
	var sha := PKG.hash_bytes(bytes)
	var row := {"id": "remote_test_90", "name": "Remote Garden", "bytes": bytes.size(), "sha256": sha}
	var second := row.duplicate()
	second["id"] = "remote_second_90"
	var cat := {"id": "remote_world_90", "name": "Remote test world", "levels": [row, second]}
	var data := {"schema_version": 1, "protocol": 1, "categories": [cat]}
	check(cm != null and cm.supported(), "Native content manager initialized")
	check(not PATHS.ident("../outside") and not PATHS.asset_name("assets/../outside.png"), "Unsafe paths rejected")
	check(not PATHS.digest("-" + "a".repeat(63)), "Only strict hex digest")
	check(CONTENT.parse_catalog(data).get("ok", false), "Catalog accepted")
	var bad := data.duplicate(true)
	bad["protocol"] = 2
	check(CONTENT.parse_catalog(bad).is_empty(), "Future protocol rejected")
	bad = data.duplicate(true)
	bad["categories"][0]["levels"][1]["id"] = row["id"]
	check(CONTENT.parse_catalog(bad).is_empty(), "Duplicate IDs rejected")
	bad = data.duplicate(true)
	bad["categories"][0]["levels"][0]["sha256"] = "bad"
	check(CONTENT.parse_catalog(bad).is_empty(), "Invalid package digest rejected")
	check(not PKG.entries(bytes, bytes.size()).is_empty(), "Publisher ZIP parsed")
	check(PKG.entries(bytes, 100).is_empty(), "Archive size cap enforced")
	var malicious := bytes.duplicate()
	malicious.encode_u16(8, 8)
	check(PKG.entries(malicious, bytes.size()).is_empty(), "Compressed entry rejected before decode")
	malicious = bytes.duplicate()
	malicious.encode_u32(18, 0xffffffff)
	check(PKG.entries(malicious, bytes.size()).is_empty(), "Oversized entry rejected before allocation")
	check(PKG.install(bytes, second, bytes.size()).is_empty(), "Incorrect level identity refused")
	malicious = bytes.duplicate()
	malicious[40] ^= 1
	check(PKG.install(malicious, row, bytes.size()).is_empty(), "Tampered archive refused")
	cm.catalog.assign(CONTENT.parse_catalog(data)["categories"])
	cm.publish_registry()
	check(lm.get_level_count(cat["id"]) == 2, "Undownloaded levels remain in campaign order")
	check(not lm.select_level(cat["id"], row["id"]), "Undownloaded level cannot be opened")
	check(not pm.is_unlocked(cat["id"], second["id"]), "Unavailable earlier level does not unlock next level")
	# Simulate HTTP success using exact real package bytes, without contacting
	# a public server or depending on connectivity in the test harness.
	cm.active = cm.catalog[0]["levels"][0].duplicate()
	cm._received(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), bytes)
	var path := PKG.read_installed(row["id"], sha)
	check(not path.is_empty(), "Package validated and installed")
	if path.is_empty():
		_finish()
		return
	check(PKG.read_installed(row["id"], sha) == path, "Committed installation verifies")
	var level := LOADER.load_level(path, row["id"])
	check(not level.is_empty(), "Existing loader accepts installed level")
	if level.is_empty():
		_finish()
		return
	check(PATHS.managed(level["background"]) and TEX.full(level["background"]) != null, "Raw downloaded background texture loaded")
	check(TEX.preview(level["background"], 216) != null, "Downloaded preview generated")
	check(cm.installed.get(row["id"]) == sha, "HTTP result commits installed index")
	PKG.atomic_json(PKG.ROOT + "/catalog.json", data)
	var offline = CONTENT.new()
	root.add_child(offline)
	offline.initialize(lm)
	check(offline.installed.get(row["id"]) == sha and lm.get_level(cat["id"], row["id"])["path"] == path, "Fresh manager restores offline catalog and installation")
	offline.free()
	cm.publish_registry()
	check(lm.select_level(cat["id"], row["id"]), "Installed level selectable")
	check(lm.has_next_level() and lm.get_next_level()["id"] == second["id"], "Next level is not skipped")
	check(nav.navigate_to_root("categories"), "Explore opens")
	for i in 8:
		await process_frame
	var screen = current_scene
	check(screen.category_list.get_child_count() >= 3, "Downloaded world appears on Explore")
	check(nav.navigate_to_root("game"), "Game opens downloaded level")
	for i in 8:
		await process_frame
	var game = current_scene
	check(game.current_level.get("id") == row["id"] and game.total_targets > 0, "Remote level gameplay and targets loaded")
	check(game.background_layer.texture != null, "Gameplay has download background")
	check(nav.navigate_to_root("categories"), "Return to Explore")
	for i in 8:
		await process_frame
	var new_row := row.duplicate()
	new_row["sha256"] = "a".repeat(64)
	data["categories"][0]["levels"][0] = new_row
	cm.catalog.assign(CONTENT.parse_catalog(data)["categories"])
	cm.publish_registry()
	check(lm.get_level(cat["id"], row["id"]).get("update_available", false), "Changed revision announced")
	check(lm.get_level(cat["id"], row["id"])["path"] == path, "Previous download stays playable")
	cm.active = cm.catalog[0]["levels"][0].duplicate()
	cm.pending.append(cm.catalog[0]["levels"][1])
	cm.cancel()
	check(not cm.busy() and cm.pending.is_empty(), "Cancel clears download queue")
	check(PKG.read_installed(row["id"], sha) == path, "Cancellation does not remove previous installation")
	pm.completed[row["id"]] = true
	check(cm.delete_world(cat["id"]), "World removal succeeds")
	check(pm.is_completed(row["id"]), "Removing downloaded world preserves progress")
	check(not FileAccess.file_exists(path) and lm.get_level(cat["id"], row["id"])["path"].is_empty(), "Deleted world retains catalog but clears playable path")
	cm.catalog.clear()
	cm.publish_registry()
	PKG.remove_tree(PKG.ROOT)
	_finish()

func _finish() -> void:
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", passed + failed)
	quit(0 if failed == 0 else 1)
