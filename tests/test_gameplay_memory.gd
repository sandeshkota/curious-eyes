
extends SceneTree
const DISCOVERY_TIMING = preload("res://resources/discovery_config.tres")

const GAME_SCREEN_PATH = \
	"res://scenes/game/game_screen.tscn"

const LEVEL_PATH = "res://levels/level_001.json"
const LEVEL_ID = "level_001"

const WARMUP_RELOADS = 10
const STRESS_RELOADS = 100
const EXPECTED_TARGETS = 4
const EXPECTED_TESTS = 12

const MB = 1024.0 * 1024.0

var passed: int = 0
var failed: int = 0

var game


func _initialize() -> void:

	_run_tests.call_deferred()


func _run_tests() -> void:

	print("\n--- MEMORY AND RESOURCE STABILITY TESTS ---")

	await process_frame

	var level_manager := root.get_node_or_null(
		"LevelManager"
	)

	if level_manager == null:
		_abort("LevelManager unavailable")
		return

	if not level_manager.is_registry_loaded():
		_abort("Registry not loaded")
		return

	var game_scene := load(GAME_SCREEN_PATH) as PackedScene

	if game_scene == null:
		_abort("Game Screen loading failed")
		return

	game = game_scene.instantiate()

	if not game.has_method("load_level"):
		game.free()
		_abort("Gameplay script unavailable")
		return

	root.add_child(game)

	await process_frame
	await process_frame

	if game.current_level.is_empty():
		_abort("Initial level loading failed")
		return

	var tray_items: HBoxContainer = game.get_node_or_null(
		"MainLayout/TargetTray/TrayScroll/TrayItems"
	) as HBoxContainer

	if tray_items == null:
		_abort("Target tray container unavailable")
		return

	# Warm-up.

	print("\n--- WARM-UP ---")

	for i in range(WARMUP_RELOADS):

		if not game.load_level(LEVEL_PATH, LEVEL_ID):
			_abort("Warm-up loading failed")
			return

		await process_frame
		await process_frame

	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout

	var baseline := _capture_metrics()

	_print_metrics("Baseline", baseline)

	# Stress test.

	print("\n--- STRESS TEST ---")

	var original_instance: int = game.get_instance_id()
	var initial_session: int = game.level_session_id

	var all_loads_successful := true
	var stable_targets := true
	var stable_references := true
	var stable_tray := true
	var old_targets_freed := true
	var old_tray_items_freed := true
	var clean_progress := true

	var peak_memory: float = baseline["memory_mb"]

	for i in range(STRESS_RELOADS):

		var old_targets: Array = \
			game.target_layer.get_children()

		var old_tray_items: Array = \
			tray_items.get_children()

		# Exercise active disappearance animations.

		var target = game.target_objects.get("apple_01")

		if is_instance_valid(target):
			target.find_object()

		var loaded: bool = game.load_level(
			LEVEL_PATH,
			LEVEL_ID
		)

		if not loaded:
			all_loads_successful = false
			break

		await process_frame
		await process_frame

		if game.target_layer.get_child_count() != EXPECTED_TARGETS:
			stable_targets = false

		if game.target_objects.size() != EXPECTED_TARGETS:
			stable_references = false

		if tray_items.get_child_count() != EXPECTED_TARGETS:
			stable_tray = false

		if not game.found_objects.is_empty():
			clean_progress = false

		for old_target in old_targets:

			if is_instance_valid(old_target):
				old_targets_freed = false

		for old_item in old_tray_items:

			if is_instance_valid(old_item):
				old_tray_items_freed = false

		var metrics := _capture_metrics()

		peak_memory = maxf(
			peak_memory,
			metrics["memory_mb"]
		)

		if (i + 1) % 10 == 0:

			_print_metrics(
				"Reload %d" % (i + 1),
				metrics
			)

	# Allow pending callbacks and deletion to settle.

	await create_timer(DISCOVERY_TIMING.completion_delay(false) + 0.15).timeout

	await process_frame
	await process_frame

	var final_metrics := _capture_metrics()

	_print_metrics("Final", final_metrics)

	# Assertions.

	print("\n--- STABILITY ASSERTIONS ---")

	_check(
		all_loads_successful,
		"100 consecutive reloads successful"
	)

	_check(
		stable_targets,
		"Target node count remains stable"
	)

	_check(
		stable_references,
		"Target reference count remains stable"
	)

	_check(
		stable_tray,
		"Tray item count remains stable"
	)

	_check(
		old_targets_freed,
		"Previous target instances freed"
	)

	_check(
		old_tray_items_freed,
		"Previous tray instances freed"
	)

	_check(
		clean_progress,
		"Progress resets after every reload"
	)

	_check(
		game.get_instance_id() == original_instance,
		"Game Screen instance retained"
	)

	_check(
		game.level_session_id == initial_session + STRESS_RELOADS,
		"Session increments correctly"
	)

	_check(
		final_metrics["nodes"] == baseline["nodes"],
		"No live node accumulation"
	)

	_check(
		final_metrics["orphans"] <= baseline["orphans"],
		"No orphan node accumulation"
	)

	_check(
		not game.completion_overlay.visible
		and not game.error_overlay.visible
		and game.target_input_controller.input_enabled,
		"Final gameplay state is healthy"
	)

	# Memory report.

	print("\n--- MEMORY REPORT ---")

	print(
		"Baseline memory: %.3f MB"
		% baseline["memory_mb"]
	)

	print(
		"Final memory: %.3f MB"
		% final_metrics["memory_mb"]
	)

	print(
		"Peak sampled memory: %.3f MB"
		% peak_memory
	)

	print(
		"Memory change: %+.3f MB"
		% (
			final_metrics["memory_mb"]
			- baseline["memory_mb"]
		)
	)

	print(
		"Node change: ",
		final_metrics["nodes"] - baseline["nodes"]
	)

	print(
		"Orphan change: ",
		final_metrics["orphans"] - baseline["orphans"]
	)

	print(
		"Resource change: ",
		final_metrics["resources"] - baseline["resources"]
	)

	print(
		"Object change: ",
		final_metrics["objects"] - baseline["objects"]
	)

	# Final cleanup.

	game.queue_free()

	await process_frame
	await process_frame

	print("\n--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: ", EXPECTED_TESTS)

	quit(
		0 if failed == 0 and passed == EXPECTED_TESTS
		else 1
	)


func _capture_metrics() -> Dictionary:

	return {
		"memory_mb": Performance.get_monitor(
			Performance.MEMORY_STATIC
		) / MB,

		"objects": int(Performance.get_monitor(
			Performance.OBJECT_COUNT
		)),

		"nodes": int(Performance.get_monitor(
			Performance.OBJECT_NODE_COUNT
		)),

		"orphans": int(Performance.get_monitor(
			Performance.OBJECT_ORPHAN_NODE_COUNT
		)),

		"resources": int(Performance.get_monitor(
			Performance.OBJECT_RESOURCE_COUNT
		))
	}


func _print_metrics(
	label: String,
	metrics: Dictionary
) -> void:

	print(
		"%s | Memory: %.3f MB | Objects: %d | Nodes: %d | Orphans: %d | Resources: %d"
		% [
			label,
			metrics["memory_mb"],
			metrics["objects"],
			metrics["nodes"],
			metrics["orphans"],
			metrics["resources"]
		]
	)


func _check(condition: bool, description: String) -> void:

	if condition:
		passed += 1
		print("PASS: ", description)

	else:
		failed += 1
		print("FAIL: ", description)


func _abort(message: String) -> void:

	push_error("TEST ABORTED: " + message)

	quit(1)
