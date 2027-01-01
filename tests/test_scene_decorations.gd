extends SceneTree
const DECOR = preload("res://scripts/core/decoration_layout.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const REPLAY = preload("res://scripts/core/replay_layout.gd")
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
	check(VALIDATOR.validate_level(level).is_empty(), "Legacy level without decorations")
	var t: Dictionary = level["targets"][0]
	t.erase("sprite")
	t["position"] = {"x": 0.5, "y": 0.5}
	t["hitbox"] = {"type": "rectangle", "width": 120.0, "height": 120.0}
	level["targets"] = [t]
	var size := DECOR.scene_size(level)
	var center := size * 0.5
	var d := {"id": "prop", "position": {"x": 0.5, "y": 0.5}, "sprite": {"path": level["background"], "width": 65, "height": 65}, "layer": "foreground", "opacity": 1.0}
	var back := d.duplicate(true)
	back["id"] = "behind"
	back["layer"] = "background"
	back["sprite"]["width"] = 500
	back["sprite"]["height"] = 500
	level["decorations"] = [d, back]
	check(VALIDATOR.validate_level(level).is_empty(), "Partial hiding and behind-target decoration allowed")
	var layers := DECOR.build(level)
	check(layers["background"].size() == 1 and layers["foreground"].size() == 1, "Separate draw layers")
	var masks: Array = layers["foreground"]
	check(DECOR.blocked(masks, center), "Opaque decoration blocks covered point")
	check(not DECOR.blocked(masks, center + Vector2(52, 0)), "Visible target end remains unblocked")
	var report := DECOR.visibility(t, DECOR.original_slot(t), size, masks)
	check(report["fraction"] > 0 and report["fraction"] < 1 and report["affected"], "Covered hitbox samples excluded")
	for bad in [{"id": t["id"]}, {"layer": "wrong"}, {"opacity": 2}, {"rotation_degrees": "90"}, {"draw_order": 1.2}, {"hitbox": t["hitbox"]}, {"sprite": {"path": "res://missing.png"}}]:
		var invalid := level.duplicate(true)
		invalid["decorations"][0].merge(bad, true)
		check(not VALIDATOR.validate_level(invalid).is_empty(), "Reject invalid decoration " + str(bad.keys()))
	var covered := level.duplicate(true)
	covered["decorations"][0]["sprite"]["width"] = 1000
	covered["decorations"][0]["sprite"]["height"] = 1000
	check(not VALIDATOR.validate_level(covered).is_empty(), "Completely concealed target rejected")
	var alternative := level.duplicate(true)
	alternative["targets"][0]["position"] = {"x": 0.2, "y": 0.2}
	alternative["targets"][0]["placements"] = [{"position": {"x": 0.5, "y": 0.5}}]
	alternative["decorations"][0]["sprite"]["width"] = 500
	alternative["decorations"][0]["sprite"]["height"] = 500
	alternative["randomization"] = {"enabled": true, "target_count": 1}
	check(not VALIDATOR.validate_level(alternative).is_empty(), "Fully covered active replay slot rejected")
	var randomized := level.duplicate(true)
	randomized["randomization"] = {"enabled": true, "target_count": 1}
	check(REPLAY.materialize(randomized, {t["id"]: 0})["decorations"] == level["decorations"], "Replay preserves static decorations")
	# Synthetic alpha texture: transparent right half, solid left half;
	# rotation must change which scene points the image blocks.
	var alpha := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	alpha.fill(Color.TRANSPARENT)
	alpha.set_pixel(0, 0, Color.WHITE)
	alpha.set_pixel(0, 1, Color.WHITE)
	var tr := Transform2D(PI / 2, center)
	var mask := {"size": Vector2(100, 100), "inverse": tr.affine_inverse(), "opacity": 1.0, "mask": alpha}
	check(DECOR.blocked([mask], tr * Vector2(-25, 0)), "Rotated solid image pixel blocks")
	check(not DECOR.blocked([mask], tr * Vector2(25, 0)), "Rotated transparent image pixel passes")
	mask["opacity"] = 0.4
	check(not DECOR.blocked([mask], tr * Vector2(-25, 0)), "Translucent pixel below threshold passes")
	check(DECOR.blocked([mask, mask], tr * Vector2(-25, 0)), "Stacked translucent pixels compose")
	var sprite_target := t.duplicate(true)
	sprite_target["sprite"] = {"path": level["background"], "width": 120, "height": 120}
	var cover_left := {"size": Vector2(120, 120), "inverse": Transform2D(0.0, center).affine_inverse(), "opacity": 1.0, "mask": alpha}
	var sprite_report := DECOR.visibility(sprite_target, DECOR.original_slot(sprite_target), size, [cover_left], {level["background"]: alpha})
	check(sprite_report["fraction"] == 0.0, "Visibility checks only opaque selectable target pixels")

	var manager: Node = root.get_node("LevelManager")
	var nav: Node = root.get_node("NavigationManager")
	check(manager.select_level("everyday_world", "level_001"), "Select Garden fixture")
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
	check(game._apply_validated_level(level), "Gameplay decoration level loads")
	await process_frame
	check(game.total_targets == 1 and game.target_objects.size() == 1 and game.target_layer.get_child_count() == 1, "Only real targets count")
	check(game.decoration_background.get_child_count() == 1 and game.decoration_foreground.get_child_count() == 1, "Decorations rendered separately")
	check(game.decoration_background.get_index() < game.target_layer.get_index() and game.decoration_foreground.get_index() > game.target_layer.get_index(), "Correct scene draw order")
	var input = game.target_input_controller
	var transform: Transform2D = game.scene_content.get_global_transform_with_canvas()
	check(input._find_exact_target(transform * center) == null, "Covered target cannot be tapped")
	check(input._find_adaptive_target(transform * center) == null, "Adaptive tap cannot cheat through cover")
	check(input._find_exact_target(transform * (center + Vector2(52, 0))) == game.target_objects[t["id"]], "Uncovered portion selects target")
	check(input.visible_screen_points(game.target_objects[t["id"]]).size() > 0, "Visible hint/adaptive sample points exist")
	game.scene_zoom.zoom_by(1.5, transform * center, transform * center)
	transform = game.scene_content.get_global_transform_with_canvas()
	check(input.is_occluded(transform * center), "Occlusion follows zoom transform")
	game.target_objects[t["id"]].find_object()
	check(game.decoration_foreground.get_child_count() == 1 and game.decoration_background.get_child_count() == 1, "Discovery keeps decorations")
	game._unload_level()
	check(game.decoration_foreground.get_child_count() == 0 and game.decoration_background.get_child_count() == 0 and input.foreground_masks.is_empty(), "Unload clears decoration and mask state")
	_finish()

func _finish() -> void:
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
