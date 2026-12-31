extends SceneTree

const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const REPLAY = preload("res://scripts/core/replay_layout.gd")
const Validator = preload("res://scripts/core/level_validator.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 1 and args[0] == "profiles":
		print("CE_EDITOR_PROFILES " + JSON.stringify(DIFFICULTY.profiles))
		quit()
		return
	var errors := PackedStringArray()
	if args.size() != 2:
		errors.append("Expected validation mode and JSON file")
	else:
		var file := FileAccess.open(args[1], FileAccess.READ)
		if file == null:
			errors.append("Cannot read candidate JSON")
		else:
			var parser := JSON.new()
			if parser.parse(file.get_as_text()) != OK:
				errors.append(parser.get_error_message())
			elif args[0] == "level":
				errors = Validator.validate_level(parser.data)
			elif args[0] == "preview":
				var data: Dictionary = parser.data["data"]
				errors = Validator.validate_level(data)
				if errors.is_empty():
					var previous: Variant = parser.data.get("previous", {})
					var layout: Dictionary = REPLAY.generate(data, randi(), previous if previous is Dictionary else {})
					if REPLAY.valid_layout(data, layout):
						print("CE_EDITOR_PREVIEW " + JSON.stringify({"data": REPLAY.materialize(data, layout), "layout": layout}))
						quit()
						return
					errors.append("Could not generate a safe arrangement")
			elif args[0] == "registry":
				errors = Validator.validate_registry(parser.data)
			else:
				errors.append("Unknown validation mode")
	print("CE_EDITOR_VALIDATION " + JSON.stringify(Array(errors)))
	quit(0 if errors.is_empty() else 1)
