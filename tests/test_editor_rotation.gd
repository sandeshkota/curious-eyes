extends SceneTree
const REPLAY = preload("res://scripts/core/replay_layout.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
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
	await process_frame
	var level: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/level_001.json"))
	check(VALIDATOR.validate_level(level).is_empty(), "Existing level without rotation remains valid")
	var t: Dictionary = level["targets"][0]
	t["hitbox"] = {"type": "rectangle", "width": 30.0, "height": 100.0}
	t.erase("sprite")
	t["rotation_degrees"] = 90.0
	check(VALIDATOR.validate_level(level).is_empty(), "Authored original rotation is accepted")
	for bad in [181, -181, "90", true, null]:
		t["rotation_degrees"] = bad
		check(not VALIDATOR.validate_level(level).is_empty(), "Invalid original rotation rejected: " + str(bad))
	t["rotation_degrees"] = 90.0
	var slot := REPLAY.slot(t, 0)
	check(slot["rotation_degrees"] == 90.0, "Original replay slot retains angle")
	var size := Vector2(level["scene_size"]["width"], level["scene_size"]["height"])
	var bounds := REPLAY.bounds(t, slot, size)
	check(bounds.size.is_equal_approx(Vector2(100, 30)), "Rotated bounds account for original angle")
	var alternate := {"position": {"x": 0.5, "y": 0.5}, "rotation_degrees": -45.0, "scale": 1.0}
	t["placements"] = [alternate]
	check(REPLAY.slot(t, 1)["rotation_degrees"] == -45.0, "Alternative keeps its own absolute angle")
	var randomized := level.duplicate(true)
	randomized["randomization"] = {"enabled": true, "target_count": 1}
	var materialized := REPLAY.materialize(randomized, {t["id"]: 0})
	check(materialized["targets"][0]["_placement_rotation"] == 90.0, "Original replay angle materialized")
	materialized = REPLAY.materialize(randomized, {t["id"]: 1})
	check(materialized["targets"][0]["_placement_rotation"] == -45.0, "Alternative runtime angle overrides original")
	var manager: Node = root.get_node("LevelManager")
	var nav: Node = root.get_node("NavigationManager")
	check(manager.select_level("everyday_world", "level_001"), "Select Garden regression fixture")
	check(nav.navigate_to_root(nav.SCREEN_GAME), "Navigate to game")
	var deadline := Time.get_ticks_msec() + 5000
	while (nav.is_navigating() or current_scene == null or nav.get_current_screen_id() != nav.SCREEN_GAME) and Time.get_ticks_msec() < deadline:
		await process_frame
		await create_timer(0.02).timeout
	if current_scene == null or nav.get_current_screen_id() != nav.SCREEN_GAME:
		check(false, "Game loaded")
		_finish()
		return
	var game = current_scene
	check(game._apply_validated_level(level), "Load rotated non-randomized level")
	var target = game.target_objects.get(t["id"])
	if is_instance_valid(target):
		check(is_equal_approx(target.rotation_degrees, 90.0), "Gameplay node uses authored rotation")
		var transform: Transform2D = target.get_global_transform_with_canvas()
		check(target.contains_point(transform * Vector2(0, 40)), "Rotated long hitbox axis responds")
		check(not target.contains_point(transform * Vector2(40, 0)), "Outside rotated hitbox is not selected")
	else:
		check(false, "Rotated gameplay target exists")
	_finish()

func _finish() -> void:
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
