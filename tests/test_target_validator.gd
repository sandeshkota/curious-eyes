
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

	print("\n--- TARGET VALIDATION TESTS ---")

	_check("Valid targets", data, "")

	var test: Dictionary

	# Identity

	test = data.duplicate(true)
	test["targets"][0]["id"] = ""
	_check("Empty target ID", test, "Invalid target ID")

	test = data.duplicate(true)
	test["targets"][1]["id"] = test["targets"][0]["id"]
	_check("Duplicate target ID", test, "Duplicate target ID")

	test = data.duplicate(true)
	test["targets"][0]["name"] = ""
	_check("Empty target name", test, "Invalid target name")

	test = data.duplicate(true)
	test["targets"][0]["color"] = "invalid"
	_check("Invalid color", test, "Invalid target color")

	# Position

	test = data.duplicate(true)
	test["targets"][0]["position"] = null
	_check("Missing position", test, "Position must be a dictionary")

	test = data.duplicate(true)
	test["targets"][0]["position"]["x"] = -0.1
	_check("Negative position", test, "Position x must be between 0 and 1")

	test = data.duplicate(true)
	test["targets"][0]["position"]["y"] = 1.1
	_check("Position outside scene", test, "Position y must be between 0 and 1")

	test = data.duplicate(true)
	test["targets"][0]["position"]["x"] = "0.5"
	_check("Invalid position type", test, "Invalid position x")

	# Sprites

	test = data.duplicate(true)
	test["targets"][0].erase("sprite")
	_check("Optional sprite", test, "")

	test = data.duplicate(true)
	test["targets"][0]["sprite"] = null
	_check("Invalid sprite definition", test, "Sprite must be a dictionary")

	test = data.duplicate(true)
	test["targets"][0]["sprite"]["path"] = "res://missing.png"
	_check("Missing sprite", test, "Sprite texture not found")

	test = data.duplicate(true)
	test["targets"][0]["sprite"]["width"] = 0
	_check("Invalid sprite width", test, "Invalid sprite width")

	test = data.duplicate(true)
	test["targets"][0]["sprite"]["height"] = -10
	_check("Invalid sprite height", test, "Invalid sprite height")

	# Hitboxes

	test = data.duplicate(true)
	test["targets"][0].erase("hitbox")
	_check("Missing hitbox", test, "Hitbox must be a dictionary")

	test = data.duplicate(true)
	test["targets"][0]["hitbox"]["type"] = "triangle"
	_check("Unsupported hitbox", test, "Unsupported hitbox type")

	test = data.duplicate(true)
	test["targets"][0]["hitbox"]["radius"] = 0
	_check("Invalid circle", test, "Invalid hitbox radius")

	test = data.duplicate(true)
	test["targets"][1]["hitbox"]["width"] = -10
	_check("Invalid rectangle width", test, "Invalid hitbox width")

	test = data.duplicate(true)
	test["targets"][1]["hitbox"]["height"] = 0
	_check("Invalid rectangle height", test, "Invalid hitbox height")

	test = data.duplicate(true)
	test["targets"][2]["hitbox"]["radius_x"] = 0
	_check("Invalid ellipse X", test, "Invalid hitbox radius_x")

	test = data.duplicate(true)
	test["targets"][2]["hitbox"]["radius_y"] = -10
	_check("Invalid ellipse Y", test, "Invalid hitbox radius_y")

	# Polygon

	test = data.duplicate(true)
	test["targets"][3]["hitbox"]["points"] = []
	_check("Empty polygon", test, "Polygon requires at least 3 points")

	test = data.duplicate(true)
	test["targets"][3]["hitbox"]["points"][0] = null
	_check("Invalid polygon point", test, "Invalid polygon point")

	test = data.duplicate(true)
	test["targets"][3]["hitbox"]["points"][0]["x"] = "invalid"
	_check("Invalid polygon coordinate", test, "Invalid polygon coordinates")

	test = data.duplicate(true)
	test["targets"][3]["hitbox"]["points"] = [
		{"x": 0, "y": 0},
		{"x": 10, "y": 10},
		{"x": 0, "y": 0}
	]
	_check("Duplicate polygon point", test, "Duplicate polygon point")

	test = data.duplicate(true)
	test["targets"][3]["hitbox"]["points"] = [
		{"x": 0, "y": 0},
		{"x": 10, "y": 0},
		{"x": 20, "y": 0}
	]
	_check("Degenerate polygon", test, "Invalid polygon geometry")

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

	var errors := VALIDATOR.validate_level(data)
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
