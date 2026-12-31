
extends SceneTree

const VALIDATOR = preload(
	"res://scripts/core/level_validator.gd"
)

const LEVEL_PATH = "res://levels/level_001.json"

var passed: int = 0
var failed: int = 0


func _initialize() -> void:

	var file := FileAccess.open(
		LEVEL_PATH,
		FileAccess.READ
	)

	if file == null:
		push_error("Unable to open test level")
		quit(1)
		return

	var data = JSON.parse_string(file.get_as_text())
	file.close()

	if not data is Dictionary:
		push_error("Invalid level JSON")
		quit(1)
		return

	print("\n--- LEVEL VALIDATION TESTS ---")

	_check("Valid level", data, "")

	var test: Dictionary

	test = data.duplicate(true)
	test["schema_version"] = 99
	_check("Unsupported schema", test,
		"Unsupported level schema version")

	test = data.duplicate(true)
	test["id"] = ""
	_check("Empty level ID", test,
		"Invalid level ID")

	test = data.duplicate(true)
	test["name"] = ""
	_check("Empty level name", test,
		"Invalid level name")

	test = data.duplicate(true)
	test["level_number"] = 0
	_check("Invalid level number", test,
		"Invalid level number")

	test = data.duplicate(true)
	test["level_number"] = 1.5
	_check("Fractional level number", test,
		"Level number must be a whole number")

	test = data.duplicate(true)
	test["difficulty"] = ""
	_check("Invalid difficulty", test,
		"Invalid difficulty")

	test = data.duplicate(true)
	test["scene_size"] = null
	_check("Missing scene size", test,
		"Scene size must be a dictionary")

	test = data.duplicate(true)
	test["scene_size"]["width"] = 0
	_check("Invalid scene width", test,
		"Invalid scene width")

	test = data.duplicate(true)
	test["scene_size"]["height"] = -100
	_check("Invalid scene height", test,
		"Invalid scene height")

	test = data.duplicate(true)
	test["scene_size"]["width"] = "1920"
	_check("Invalid dimension type", test,
		"Invalid scene width")

	test = data.duplicate(true)
	test["background"] = "res://missing.png"
	_check("Missing background", test,
		"Background texture not found")

	test = data.duplicate(true)
	test["background"] = null
	_check("Optional background", test, "")

	test = data.duplicate(true)
	test["scene_size"]["width"] = 100
	_check("Background aspect ratio mismatch", test,
		"Background aspect ratio does not match scene")

	test = data.duplicate(true)
	test["targets"] = []
	_check("Empty target collection", test,
		"Level must contain at least one target")

	test = data.duplicate(true)
	test["targets"] = null
	_check("Invalid target collection", test,
		"Targets must be an array")

	test = data.duplicate(true)
	test["targets"][0] = "invalid"
	_check("Invalid target entry", test,
		"Must be a dictionary")

	_check("Matching registry ID", data, "",
		"level_001")

	_check("Mismatched registry ID", data,
		"Level ID does not match registry",
		"level_999")

	print("\n--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)

	quit(0 if failed == 0 else 1)


func _check(
	test_name: String,
	data: Variant,
	expected_error: String,
	expected_level_id: String = ""
) -> void:

	var errors := VALIDATOR.validate_level(
		data,
		expected_level_id
	)

	var success: bool = false

	if expected_error.is_empty():
		success = errors.is_empty()
	else:
		for error in errors:
			if expected_error in error:
				success = true
				break

	if success:
		passed += 1
		print("PASS: ", test_name)
	else:
		failed += 1
		print("FAIL: ", test_name)
		print("  Expected: ", expected_error)
		print("  Actual: ", errors)
