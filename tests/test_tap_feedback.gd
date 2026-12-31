extends SceneTree
## Step 60I: animation lifecycle, tap routing and gameplay integration.

const FEEDBACK_SCRIPT = "res://scripts/game/tap_feedback_controller.gd"
const INPUT_SCRIPT = "res://scripts/game/target_input_controller.gd"
const EXPECTED = 55
var passed := 0
var failed := 0


# A deterministic tiny target to exercise real exact/adaptive hit detection.
class TinyTarget extends Node2D:
	var object_id: String = "tiny_target"
	var is_found: bool = false
	var hitbox_valid: bool = true

	func contains_point(viewport_position: Vector2) -> bool:
		var local_pos := get_global_transform_with_canvas().affine_inverse() * viewport_position
		return Rect2(Vector2(-2, -2), Vector2(4, 4)).has_point(local_pos)

	func get_hitbox_screen_polygon() -> PackedVector2Array:
		var transform := get_viewport().get_final_transform() * get_global_transform_with_canvas()
		var result := PackedVector2Array()
		for point in [Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2)]:
			result.append(transform * point)
		return result

	func find_object() -> void:
		is_found = true


func _send_click(controller: Node, event: InputEvent) -> void:
	controller._unhandled_input(event)
	var release = event.duplicate()
	release.pressed = false
	controller._unhandled_input(release)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- TAP FEEDBACK TESTS ---")
	await process_frame
	var feedback_script = load(FEEDBACK_SCRIPT)
	var input_script = load(INPUT_SCRIPT)
	_check(feedback_script != null and input_script != null, "Feedback and input scripts load")
	if feedback_script == null or input_script == null:
		_finish()
		return

	print("Configurable animation")
	var area := Control.new()
	area.position = Vector2(20, 40)
	area.size = Vector2(300, 300)
	root.add_child(area)
	var feedback = feedback_script.new()
	area.add_child(feedback)
	feedback.config = load("res://scripts/core/game_config.gd").new()
	var config = feedback.config
	_check(config.tap_feedback_enabled and config.correct_feedback_enabled and config.incorrect_feedback_enabled, "All feedback enabled in script defaults")
	_check(is_equal_approx(config.maximum_radius, 40.0) and is_equal_approx(config.border_width, 2.0), "Default radius and subtle border")
	_check(config.correct_fill == Color("DCE5CD") and config.incorrect_fill == Color("EDDDD3"), "Approved pastel fill colors")
	_check(config.correct_border == Color("B9CBA6") and config.incorrect_border == Color("D6BCAF"), "Approved subtle border colors")
	_check(is_equal_approx(feedback._total_duration(), 2.0), "Default duration two seconds")
	_check(not feedback.is_feedback_active() and not feedback.is_processing(), "Initially idle")

	var tap := area.get_global_transform_with_canvas() * Vector2(100, 100)
	feedback.show_feedback(tap, true)
	_check(feedback.is_feedback_active() and feedback._correct and feedback.is_processing(), "Correct feedback starts")
	_check(feedback._center.is_equal_approx(Vector2(100, 100)), "Viewport position converted into local layer")
	_check(is_equal_approx(feedback._current_radius(), 10.0), "Initial radius")
	feedback._process(0.1)
	_check(feedback._current_radius() > 10.0 and feedback._current_radius() < 40.0, "Smooth intermediate expansion")
	feedback._process(0.1)
	_check(is_equal_approx(feedback._current_radius(), 40.0), "Maximum radius after expansion")
	feedback._process(1.0)
	_check(is_equal_approx(feedback._current_alpha(), 1.0), "Full opacity during hold")
	feedback._process(0.65)
	_check(feedback._current_alpha() > 0.0 and feedback._current_alpha() < 1.0, "Fade reduces opacity")
	feedback._process(0.2)
	_check(not feedback.is_feedback_active() and not feedback.is_processing(), "Expired animation stops processing")

	feedback.show_feedback(tap, true)
	feedback.show_feedback(tap + Vector2(25, 0), false)
	_check(feedback.is_feedback_active() and not feedback._correct and feedback._center.is_equal_approx(Vector2(125, 100)),
		"New tap replaces previous circle and outcome")
	config.tap_feedback_enabled = false
	feedback._process(0.01)
	_check(not feedback.is_feedback_active() and not feedback.is_processing(), "Master toggle clears active feedback")
	feedback.show_feedback(tap, true)
	_check(not feedback.is_feedback_active(), "Master toggle blocks new feedback")
	config.tap_feedback_enabled = true
	config.correct_feedback_enabled = false
	feedback.show_feedback(tap, true)
	_check(not feedback.is_feedback_active(), "Correct toggle blocks correct feedback")
	feedback.show_feedback(tap, false)
	_check(feedback.is_feedback_active(), "Incorrect feedback still works")
	config.correct_feedback_enabled = true
	config.incorrect_feedback_enabled = false
	feedback.show_feedback(tap, false)
	_check(not feedback.is_feedback_active(), "Incorrect toggle blocks misses")
	feedback.show_feedback(tap, true)
	_check(feedback.is_feedback_active(), "Correct feedback still works")
	config.incorrect_feedback_enabled = true
	config.maximum_radius = 25.0
	config.expansion_duration = 0.0
	feedback.show_feedback(tap, false)
	_check(is_equal_approx(feedback._current_radius(), 25.0), "Configurable radius and zero expansion supported")
	feedback.clear_feedback()
	_check(not feedback.is_feedback_active() and not feedback.is_processing(), "Explicit cleanup")
	config.hold_duration = 0.0
	config.fade_duration = 0.0
	feedback.show_feedback(tap, true)
	_check(not feedback.is_feedback_active(), "Zero total duration remains idle")
	feedback.config = null
	feedback.show_feedback(tap, true)
	_check(not feedback.is_feedback_active(), "Null configuration handled safely")
	feedback.config = load("res://scripts/core/game_config.gd").new()
	config = feedback.config
	print("Ripple configuration")
	_check(config.ripple_enabled and config.ripple_ring_count == 3, "Ripple defaults enabled with three rings")
	_check(is_equal_approx(config.ripple_ring_spacing, 6.0) and is_equal_approx(config.ripple_ring_thickness, 1.5), "Ripple geometry defaults")
	_check(is_equal_approx(config.ripple_ring_opacity, 0.6) and is_equal_approx(config.ripple_ring_opacity_decay, 0.18), "Ripple opacity defaults")
	config.ripple_ring_count = 2
	feedback.show_feedback(tap, true)
	await process_frame
	await process_frame
	_check(feedback.is_feedback_active() and config.ripple_ring_count == 2, "Two-ring configuration supports active feedback")
	config.ripple_ring_count = 4
	await process_frame
	await process_frame
	_check(feedback.is_feedback_active() and config.ripple_ring_count == 4, "Four-ring configuration supports active feedback")
	config.ripple_enabled = false
	await process_frame
	await process_frame
	_check(feedback.is_feedback_active(), "Disabling outer rings preserves base feedback")
	feedback.clear_feedback()
	config.ripple_enabled = true

	print("Exact and adaptive routing")
	var targets := Node2D.new()
	area.add_child(targets)
	var target := TinyTarget.new()
	target.position = Vector2(100, 100)
	targets.add_child(target)
	var input = input_script.new()
	root.add_child(input)
	input.configure(area, targets)
	input.minimum_touch_target = 96.0
	input.maximum_touch_padding = 48.0
	var events: Array = []
	input.tap_processed.connect(func(pos: Vector2, id: String):
		events.append(id)
		feedback.show_feedback(pos, not id.is_empty())
	)
	var center := target.get_global_transform_with_canvas().origin
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = center
	_send_click(input, mouse)
	_check(target.is_found and events == ["tiny_target"] and feedback._correct, "Exact mouse hit reports correct feedback")
	target.is_found = false
	var polygon := target.get_hitbox_screen_polygon()
	var screen_point := polygon[1] + Vector2(5, 0)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = root.get_final_transform().affine_inverse() * screen_point
	_check(not target.contains_point(touch.position), "Adaptive fixture tap is outside exact hitbox")
	_send_click(input, touch)
	_check(target.is_found and events.size() == 2 and events.back() == "tiny_target" and feedback._correct, "Adaptive touch hit reports correct feedback")
	mouse.position = area.get_global_transform_with_canvas() * Vector2(250, 250)
	_send_click(input, mouse)
	_check(events.size() == 3 and events.back() == "" and not feedback._correct, "Miss reports incorrect feedback")
	feedback.clear_feedback()
	mouse.position = area.get_global_transform_with_canvas() * Vector2(-5, -5)
	_send_click(input, mouse)
	_check(events.size() == 3 and not feedback.is_feedback_active(), "Outside play area ignored")
	mouse.position = center
	input.input_enabled = false
	_send_click(input, mouse)
	_check(events.size() == 3 and not feedback.is_feedback_active(), "Disabled gameplay input ignored")
	input.queue_free()
	area.queue_free()
	await process_frame

	print("Gameplay lifecycle integration")
	var nav = root.get_node_or_null("NavigationManager")
	var manager = root.get_node_or_null("LevelManager")
	_check(nav != null and manager != null, "Gameplay managers available")
	if nav == null or manager == null:
		_finish()
		return
	_check(manager.select_level("everyday_world", "level_001"), "Garden selected")
	_check(nav.navigate_to_root(nav.SCREEN_GAME), "Open gameplay")
	var ready: bool = await _wait_screen(nav, nav.SCREEN_GAME)
	_check(ready, "Gameplay loaded")
	if not ready:
		_finish()
		return
	var game = current_scene
	var effects = game.get_node_or_null("MainLayout/PlayArea/TapFeedbackController")
	_check(effects != null and game.current_level.get("id") == "level_001", "Feedback layer and level available")
	if effects == null:
		_finish()
		return
	# Isolate integration checks from developer-customized production timings/toggles.
	effects.config = load("res://scripts/core/game_config.gd").new()
	var pos: Vector2 = game.play_area.get_global_transform_with_canvas() * (game.play_area.size / 2.0)
	game.target_input_controller.tap_processed.emit(pos, "")
	_check(effects.is_feedback_active() and not effects._correct, "Gameplay miss signal reaches indicator")
	game.target_input_controller.tap_processed.emit(pos, "apple_01")
	_check(effects.is_feedback_active() and effects._correct, "Gameplay correct signal reaches indicator")
	game._on_object_found("apple_01")
	game.back_button.pressed.emit()
	_check(game.exit_confirmation.visible and not effects.is_feedback_active(), "Exit confirmation clears feedback")
	game.target_input_controller.tap_processed.emit(pos, "")
	_check(not effects.is_feedback_active(), "Confirmation blocks feedback")
	game.exit_stay_button.pressed.emit()
	game.target_input_controller.tap_processed.emit(pos, "")
	_check(effects.is_feedback_active(), "Feedback resumes after cancelling exit")
	game._load_selected_level()
	_check(not effects.is_feedback_active(), "Replay clears feedback")
	game.target_input_controller.tap_processed.emit(pos, "")
	game.switch_level("everyday_world", "level_001")
	_check(not effects.is_feedback_active(), "Level switch clears feedback")
	game.target_input_controller.tap_processed.emit(pos, "")
	game._show_loading_error()
	_check(not effects.is_feedback_active(), "Loading error clears feedback")
	game.target_input_controller.tap_processed.emit(pos, "")
	_check(not effects.is_feedback_active(), "Error overlay blocks feedback")
	game._load_selected_level()
	for id in game.target_objects:
		game._on_object_found(id)
	game.target_input_controller.tap_processed.emit(pos, "spoon_01")
	_check(game.is_level_completed and effects.is_feedback_active() and effects._correct, "Final successful tap still gives feedback")
	var deadline := Time.get_ticks_msec() + 3000
	while not game.completion_overlay.visible and Time.get_ticks_msec() < deadline:
		await process_frame
		await create_timer(0.02).timeout
	_check(game.completion_overlay.visible and not effects.is_feedback_active(), "Completion overlay clears feedback")
	var reference: WeakRef = weakref(effects)
	game.back_button.pressed.emit()
	ready = await _wait_screen(nav, nav.SCREEN_HOME)
	_check(ready and reference.get_ref() == null, "Leaving gameplay releases feedback layer")
	_finish()


func _wait_screen(nav: Node, screen_id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not nav.is_navigating() and current_scene != null and nav.get_current_screen_id() == screen_id:
			await process_frame
			await process_frame
			return true
		await create_timer(0.02).timeout
	return false


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)


func _finish() -> void:
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED)
	quit(0 if failed == 0 and passed == EXPECTED else 1)
