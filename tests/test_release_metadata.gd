extends SceneTree
const INFO = preload("res://scripts/core/release_info.gd")
const UPDATE = preload("res://scripts/core/release_update.gd")
const APP_INFO = preload("res://scripts/core/app_info.gd")
const TEST_PATH = "user://test_step88_seen.cfg"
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

func _run() -> void:
	await process_frame
	var older := {"version": "1.2.3", "build": 12}
	var newer := {"version": "1.2.4", "build": 13, "channel":"production", "show_whats_new":true, "notes":["New halo", "Better tray"]}
	check(not INFO.manifest().is_empty() and INFO.build_number(INFO.manifest().get("build")) > 0, "Bundled metadata is present")
	check(APP_INFO.version_text().begins_with("Version "), "App version uses release metadata or explicit project override")
	check(INFO.version_parts("1.0.0") == [1,0,0,""], "Numeric stable version parsed")
	check(INFO.version_parts("0.1.0-dev") == [0,1,0,"dev"], "Development version parsed")
	check(INFO.version_parts("1.02.3").is_empty() and INFO.version_parts("../1.2.3").is_empty(), "Invalid versions rejected")
	check(INFO.compare_version("1.10.0", "1.9.9") == 1, "Semantic numbers compared rather than lexical strings")
	check(INFO.compare_version("1.0.0", "1.0.0-dev") == 1, "Stable release newer than prerelease")
	check(INFO.compare_version("1.0.0", "2.0.0") == -1, "Downgrade ordered correctly")
	check(INFO.build_number(true) == 0 and INFO.build_number(1.5) == 0 and INFO.build_number(-1) == 0, "Invalid build numbers rejected")
	check(INFO.remote_is_newer(newer, older), "Stable version and build advance")
	check(not INFO.remote_is_newer(older, newer), "Older release cannot notify")
	check(not INFO.remote_is_newer({"version":"1.2.5","build":12}, older), "Non-increasing build rejected")
	check(INFO.remote_is_newer({"version":"1.2.3","build":13}, older), "Same-version hotfix can advance build")
	check(not INFO.remote_is_newer({"version":"1.2.5-dev","build":13}, older), "Development update not offered")
	check(not INFO.remote_is_newer("invalid", older), "Malformed remote data ignored")
	check(not INFO.should_show(newer, {}), "First install quietly establishes baseline")
	check(INFO.should_show(newer, older), "Existing player sees one notice for a newer release")
	check(not INFO.should_show(newer, newer), "Already acknowledged release is not repeated")
	var disabled := newer.duplicate()
	disabled["show_whats_new"] = false
	check(not INFO.should_show(disabled, older), "Notice can be disabled")
	check(INFO.notes_text(newer) == "• New halo\n• Better tray", "Release notes rendered as plain text")
	DirAccess.remove_absolute(TEST_PATH)
	check(INFO.load_seen(TEST_PATH).is_empty(), "No stale acknowledgement")
	check(INFO.record_seen(older, TEST_PATH) and INFO.load_seen(TEST_PATH) == older, "Atomic acknowledgement persisted")
	check(INFO.record_seen(newer, TEST_PATH) and INFO.load_seen(TEST_PATH) == {"version":"1.2.4","build":13}, "New acknowledgement replaces previous")
	check(not INFO.record_seen({"version":"bad","build":0}, TEST_PATH), "Malformed acknowledgement blocked")
	check(INFO.https_url("https://example.com/latest.json") and not INFO.https_url("http://example.com/latest.json") and not INFO.https_url("https://user@example.com/x"), "Only HTTPS trusted publisher URLs accepted")
	var node := UPDATE.new()
	root.add_child(node)
	var results: Array = []
	node.completed.connect(func(message: String, available: bool): results.append([message, available]))
	node._on_result(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), '{"version":"999.0.0","build":999999}'.to_utf8_buffer())
	check(results.size() == 1 and results[0][1] == true, "Successful update manifest yields available notice")
	node._on_result(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), "not-json".to_utf8_buffer())
	check(results.size() == 2 and results[1][1] == false, "Malformed update manifest fails safely")
	node._on_result(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(results.size() == 3 and results[2][1] == false, "Offline update check fails without interrupting play")
	node.queue_free()
	DirAccess.remove_absolute(TEST_PATH)
	DirAccess.remove_absolute(TEST_PATH + ".tmp")
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: 28")
	quit(0 if failed == 0 and passed == 28 else 1)
