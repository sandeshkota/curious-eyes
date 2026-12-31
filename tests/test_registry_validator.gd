
extends SceneTree

const VALIDATOR = preload("res://scripts/core/level_validator.gd")

var passed: int = 0
var failed: int = 0


func _initialize() -> void:
	var file := FileAccess.open(
		"res://levels/level_registry.json",
		FileAccess.READ
	)

	if file == null:
		push_error("Unable to open registry")
		quit(1)
		return

	var data = JSON.parse_string(file.get_as_text())
	file.close()

	if not data is Dictionary:
		push_error("Invalid registry JSON")
		quit(1)
		return

	print("\n--- REGISTRY VALIDATION TESTS ---")

	_check("Valid registry", data, "")

	var test: Dictionary

	test = data.duplicate(true)
	test["schema_version"] = 99
	_check("Unsupported schema", test, "Unsupported registry schema version")

	test = data.duplicate(true)
	test["categories"][0]["id"] = ""
	_check("Empty category ID", test, "Invalid category ID")

	test = data.duplicate(true)
	test["categories"][0]["name"] = ""
	_check("Empty category name", test, "Invalid category name")

	test = data.duplicate(true)
	test["categories"][0]["enabled"] = "true"
	_check("Invalid enabled type", test, "Enabled must be a boolean")

	test = data.duplicate(true)
	test["categories"].append(
		test["categories"][0].duplicate(true)
	)
	_check("Duplicate category ID", test, "Duplicate category ID")

	test = data.duplicate(true)
	test["categories"][0]["levels"].append(
		test["categories"][0]["levels"][0].duplicate(true)
	)
	_check("Duplicate level ID", test, "Duplicate level ID")

	test = data.duplicate(true)
	test["categories"][0]["levels"][0]["path"] = \
		"res://levels/missing.json"
	_check("Missing level file", test, "Level file not found")

	test = data.duplicate(true)
	test["categories"][0]["thumbnail"] = "res://missing.png"
	_check("Missing thumbnail", test, "Thumbnail not found")

	test = data.duplicate(true)
	test["categories"] = null
	_check("Invalid categories array", test, "Registry categories must be an array")

	test = data.duplicate(true)
	test["categories"][0]["levels"][0]["enabled"] = false
	test["categories"][0]["levels"][0]["path"] = \
		"res://levels/missing.json"
	_check("Disabled missing level", test, "")

	test = data.duplicate(true)
	test["categories"][0]["enabled"] = false
	test["categories"][0]["levels"][0]["path"] = \
		"res://levels/missing.json"
	_check("Disabled category", test, "")
	
	
	test = data.duplicate(true)
	test["categories"][0]["levels"][0]["enabled"] = "true"
	_check(
		"Invalid level enabled type",
		test,
		"Enabled must be a boolean"
	)

	test = data.duplicate(true)
	test["categories"][0]["enabled"] = null
	_check(
		"Null category enabled value",
		test,
		"Enabled must be a boolean"
	)


	print("\n--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)

	quit(0 if failed == 0 else 1)


func _check(
	test_name: String,
	data: Variant,
	expected_error: String
) -> void:

	var errors := VALIDATOR.validate_registry(data)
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
