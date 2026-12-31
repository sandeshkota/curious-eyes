
extends SceneTree

const LOADER = preload(
	"res://scripts/core/level_loader.gd"
)

const LEVEL_PATH = "res://levels/level_001.json"
const TEMP_PATH = "user://test_level_loader_temp.json"

var passed: int = 0
var failed: int = 0


func _initialize() -> void:

	print("\n--- LEVEL LOADER INTEGRATION TESTS ---")

	# Valid level.

	var data := LOADER.load_level(LEVEL_PATH)

	_check(
		"Load valid level",
		not data.is_empty()
	)

	if data.is_empty():
		push_error("Cannot continue without a valid test level")
		quit(1)
		return

	_check(
		"Correct level ID",
		data.get("id", "") == "level_001"
	)

	_check(
		"Target collection available",
		data.has("targets")
	)

	# Registry ID matching.

	_check(
		"Matching expected level ID",
		not LOADER.load_level(
			LEVEL_PATH,
			"level_001"
		).is_empty()
	)

	_check(
		"Reject mismatched level ID",
		LOADER.load_level(
			LEVEL_PATH,
			"level_999"
		).is_empty()
	)

	# Invalid file paths.

	_check(
		"Reject empty path",
		LOADER.load_level("").is_empty()
	)

	_check(
		"Reject missing file",
		LOADER.load_level(
			"res://levels/missing.json"
		).is_empty()
	)

	# Invalid JSON.

	_check_invalid_content(
		"Reject malformed JSON",
		"{ invalid json"
	)

	_check_invalid_content(
		"Reject empty file",
		""
	)

	_check_invalid_content(
		"Reject JSON array",
		"[]"
	)

	_check_invalid_content(
		"Reject empty dictionary",
		"{}"
	)

	# Invalid level configurations.

	var test: Dictionary

	test = data.duplicate(true)
	test["schema_version"] = 99

	_check_invalid_content(
		"Reject unsupported schema",
		JSON.stringify(test)
	)

	test = data.duplicate(true)
	test["targets"] = []

	_check_invalid_content(
		"Reject level without targets",
		JSON.stringify(test)
	)

	test = data.duplicate(true)
	test["targets"][0]["hitbox"]["radius"] = 0

	_check_invalid_content(
		"Reject invalid target hitbox",
		JSON.stringify(test)
	)

	test = data.duplicate(true)
	test["targets"][0]["sprite"]["path"] = \
		"res://missing.png"

	_check_invalid_content(
		"Reject missing sprite",
		JSON.stringify(test)
	)

	test = data.duplicate(true)
	test["targets"][1]["id"] = test["targets"][0]["id"]

	_check_invalid_content(
		"Reject duplicate target ID",
		JSON.stringify(test)
	)

	# Verify a valid level still loads.

	_check(
		"Valid level loads after failures",
		not LOADER.load_level(LEVEL_PATH).is_empty()
	)

	print("\n--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)

	quit(0 if failed == 0 else 1)


func _check_invalid_content(
	test_name: String,
	content: String
) -> void:

	var file := FileAccess.open(
		TEMP_PATH,
		FileAccess.WRITE
	)

	if file == null:
		_check(test_name + " (fixture creation failed)", false)
		return

	file.store_string(content)
	file.close()

	var result := LOADER.load_level(TEMP_PATH)

	var cleanup_result := DirAccess.remove_absolute(
		ProjectSettings.globalize_path(TEMP_PATH)
	)

	_check(
		test_name,
		result.is_empty() and cleanup_result == OK
	)


func _check(
	test_name: String,
	success: bool
) -> void:

	if success:
		passed += 1
		print("PASS: ", test_name)
	else:
		failed += 1
		print("FAIL: ", test_name)
