extends SceneTree

const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const REPLAY = preload("res://scripts/core/replay_layout.gd")
const Validator = preload("res://scripts/core/level_validator.gd")
const DECORATIONS = preload("res://scripts/core/decoration_layout.gd")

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
			elif args[0] == "stress":
				var data: Variant = parser.data["data"]
				errors = Validator.validate_level(data)
				if errors.is_empty():
					if not REPLAY.enabled(data):
						errors.append("Replay randomization is disabled")
					else:
						print("CE_EDITOR_RESULT " + JSON.stringify(_stress(data, int(parser.data["trials"]), int(parser.data["seed"]))))
						quit()
						return
			elif args[0] == "bulk":
				print("CE_EDITOR_RESULT " + JSON.stringify(_bulk(parser.data)))
				quit()
				return
			elif args[0] == "registry":
				errors = Validator.validate_registry(parser.data)
			else:
				errors.append("Unknown validation mode")
	print("CE_EDITOR_VALIDATION " + JSON.stringify(Array(errors)))
	quit(0 if errors.is_empty() else 1)

# No runtime changes: call the same solver and validator used by the game.
func _stress(data: Dictionary, trials: int, seed_value: int) -> Dictionary:
	var previous := {}
	var signatures := {}
	var frequency := {}
	var used_slots := {}
	var failures := []
	var repeats := 0
	var valid := 0
	var max_us := 0
	for t in data["targets"]:
		frequency[t["id"]] = 0
		used_slots[t["id"]] = {}
	for i in range(clampi(trials, 1, 200)):
		var current_seed := seed_value + i
		var start := Time.get_ticks_usec()
		var layout: Dictionary = REPLAY.generate(data, current_seed, previous)
		max_us = maxi(max_us, Time.get_ticks_usec() - start)
		if layout.is_empty() or not REPLAY.valid_layout(data, layout):
			failures.append({"seed": current_seed, "error": "No valid non-overlapping layout returned"})
			continue
		valid += 1
		if not previous.is_empty() and previous == layout:
			repeats += 1
		# Canonical ordering makes layout signature independent of key insertion.
		signatures[JSON.stringify(layout, "", true)] = true
		for id in layout:
			frequency[id] += 1
			used_slots[id][layout[id]] = true
		previous = layout
	var report := []
	for t in data["targets"]:
		report.append({"id": t["id"], "name": t["name"], "appearances": frequency[t["id"]], "slots": used_slots[t["id"]].size()})
	return {"trials": trials, "valid": valid, "unique": signatures.size(), "repeats": repeats,
		"max_ms": snappedf(float(max_us) / 1000.0, 0.01), "failures": failures, "frequency": report}


func _bulk(request: Dictionary) -> Dictionary:
	var registry_errors := Validator.validate_registry(request["registry"])
	var items := []
	for item in request["items"]:
		var data: Dictionary = item["data"]
		var errors := Validator.validate_level(data, str(item["expected_id"]))
		var warnings := PackedStringArray()
		if errors.is_empty():
			# Original arrangements can be authored to overlap on static scenes.
			# Flag conservatively, never change the established gameplay rules.
			var size := Vector2(data["scene_size"]["width"], data["scene_size"]["height"])
			var scene := Rect2(Vector2.ZERO, size)
			var rects: Array[Rect2] = []
			var outside_count := 0
			var overlap_count := 0
			for t in data["targets"]:
				var box: Rect2 = REPLAY.bounds(t, REPLAY.slot(t, 0), size)
				if not scene.encloses(box):
					outside_count += 1
				for other in rects:
					if box.intersects(other):
						overlap_count += 1
				rects.append(box)
			var strict: bool = request.get("strict_generation", false) == true
			if outside_count > 0:
				var msg := "%d original object(s) extend outside the scene." % outside_count
				if strict:
					errors.append(msg)
				else:
					warnings.append(msg)
			if overlap_count > 0:
				var msg := "%d original slot overlap pair(s); review conservative bounds in the editor." % overlap_count
				if strict:
					errors.append(msg)
				else:
					warnings.append(msg)
			if strict:
				var paths := {}
				for t in data["targets"]:
					var sprite_path: String = t.get("sprite", {}).get("path", "")
					if sprite_path.is_empty():
						errors.append(str(t["id"]) + ": generated targets require artwork")
					elif paths.has(sprite_path):
						errors.append("Duplicate generated target image: " + sprite_path)
					paths[sprite_path] = true
				var layers := DECORATIONS.build(data)
				for d in data.get("decorations", []):
					if paths.has(str(d["sprite"]["path"])):
						errors.append("Generated target reused as decoration: " + str(d["sprite"]["path"]))
				for layer in layers:
					for row in layers[layer]:
						if not scene.encloses(row["bounds"]):
							errors.append(str(row["id"]) + ": generated decoration extends outside scene")
		items.append({"index": int(item["index"]), "errors": Array(errors), "warnings": Array(warnings)})
	return {"registry_errors": Array(registry_errors), "items": items}
