extends SceneTree
## Optional authoring/content validation; independent of fixed regression tests.
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const REGISTRY = "res://levels/level_registry.json"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGISTRY))
	var errors := VALIDATOR.validate_registry(parsed)
	if not errors.is_empty():
		for error in errors:
			print("FAIL: registry: ", error)
		quit(1)
		return
	var checked := 0
	var failed := 0
	for category in parsed["categories"]:
		if not category.get("enabled", true):
			continue
		for entry in category["levels"]:
			if not entry.get("enabled", true):
				continue
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(entry["path"]))
			var level_errors := VALIDATOR.validate_level(data, str(entry["id"]))
			checked += 1
			if level_errors.is_empty():
				print("PASS: ", category["id"], " / ", entry["id"])
			else:
				failed += 1
				for error in level_errors:
					print("FAIL: ", entry["id"], ": ", error)
	print("Live enabled levels checked: ", checked, " | Failed: ", failed)
	quit(0 if failed == 0 else 1)
