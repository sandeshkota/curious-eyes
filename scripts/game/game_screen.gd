
extends Control

const TARGET_OBJECT_SCENE = preload(
	"res://scenes/components/target_object.tscn"
)

const LEVEL_LOADER = preload(
	"res://scripts/core/level_loader.gd"
)
const DEFAULT_SCENE_SIZE = Vector2(1920, 800)

@onready var play_area: Control = $MainLayout/PlayArea
@onready var scene_content: Node2D = $MainLayout/PlayArea/SceneContent
@onready var background_layer: Sprite2D = $MainLayout/PlayArea/SceneContent/BackgroundLayer
@onready var target_layer: Node2D = $MainLayout/PlayArea/SceneContent/TargetLayer
@onready var target_tray = $MainLayout/TargetTray
@onready var top_bar = $MainLayout/TopBarMargin/TopBar
@onready var completion_overlay = $LevelCompleteOverlay
@onready var target_input_controller: TargetInputController = $TargetInputController
@onready var hitbox_debug_overlay: HitboxDebugOverlay = $HitboxDebugOverlay
@onready var error_overlay = $LevelErrorOverlay

var current_level: Dictionary = {}
var target_objects: Dictionary = {}
var found_objects: Dictionary = {}

var total_targets: int = 0
var scene_size: Vector2 = DEFAULT_SCENE_SIZE
var is_level_completed: bool = false
var level_session_id: int = 0

func _ready() -> void:
	print("Game Screen initialised: ", get_instance_id())
	play_area.resized.connect(_fit_scene)

	completion_overlay.replay_requested.connect(
		_on_replay_requested
	)

	target_input_controller.configure(
		play_area,
		target_layer
	)

	hitbox_debug_overlay.configure(
		target_layer,
		target_input_controller
	)

	target_input_controller.tap_processed.connect(
		hitbox_debug_overlay.record_tap
	)

	target_input_controller.input_enabled = false

	error_overlay.retry_requested.connect(
		_on_retry_requested
	)
	
	_load_selected_level.call_deferred()
	

func load_level(
	file_path: String,
	expected_level_id: String = ""
) -> bool:

	# Load and validate before modifying
	# the existing gameplay state.

	var new_level := LEVEL_LOADER.load_level(
		file_path,
		expected_level_id
	)

	if new_level.is_empty():
		push_error("Unable to load requested level: " + file_path)
		return false

	# Remove the previous level and reset state.

	_unload_level()

	# Assign validated level data.

	current_level = new_level

	# Configure scene dimensions.

	var size_data: Dictionary = current_level["scene_size"]

	scene_size = Vector2(
		float(size_data["width"]),
		float(size_data["height"])
	)

	# Load background.

	_load_background()

	# Configure targets.

	var targets: Array = current_level["targets"]

	total_targets = targets.size()

	# Configure reusable UI.

	top_bar.configure(
		str(current_level["name"]),
		int(current_level["level_number"]),
		total_targets
	)

	target_tray.populate(targets)

	# Create new target instances.

	for target_data in targets:
		create_target(target_data)

	# Fit the scene into the available play area.

	_fit_scene()

	# Enable gameplay.

	target_input_controller.input_enabled = true

	print("Level loaded: ", current_level["name"])
	print("Scene dimensions: ", scene_size)
	print("Total targets: ", total_targets)
	print("Level session: ", level_session_id)
	print("Active target nodes: ", target_layer.get_child_count())
	print("Target references: ", target_objects.size())
	print("Found objects: ", found_objects.size())

	return true


func create_target(data: Dictionary) -> void:
	var target = TARGET_OBJECT_SCENE.instantiate()

	target.configure(data)

	var normalized_position := Vector2(
		float(data["position"]["x"]),
		float(data["position"]["y"])
	)

	target.position = normalized_position * scene_size

	target.object_found.connect(_on_object_found)

	target_objects[target.object_id] = target

	target_layer.add_child(target)


func _fit_scene() -> void:
	if play_area.size.x <= 0 or play_area.size.y <= 0:
		return

	if scene_size.x <= 0 or scene_size.y <= 0:
		return

	var scale_x := play_area.size.x / scene_size.x
	var scale_y := play_area.size.y / scene_size.y

	var scale_factor := minf(scale_x, scale_y)

	scene_content.scale = Vector2.ONE * scale_factor

	var scaled_size := scene_size * scale_factor

	scene_content.position = (
		play_area.size - scaled_size
	) / 2.0



func _on_object_found(object_id: String) -> void:
	if is_level_completed:
		return

	if found_objects.has(object_id):
		return

	found_objects[object_id] = true

	target_tray.mark_found(object_id)

	top_bar.update_progress(
		found_objects.size()
	)

	print(
		"Progress: ",
		found_objects.size(),
		"/",
		total_targets
	)

	if total_targets > 0 and found_objects.size() == total_targets:
		_complete_level()


func _load_background() -> void:
	background_layer.texture = null
	background_layer.scale = Vector2.ONE

	var background_path = current_level.get(
		"background", null
	)

	if background_path == null:
		return

	if not background_path is String:
		push_error("Invalid background path")
		return

	if not ResourceLoader.exists(background_path):
		push_error(
			"Background not found: " + background_path
		)
		return

	var texture := ResourceLoader.load(
		background_path
	) as Texture2D

	if texture == null:
		push_error("Invalid background texture")
		return

	var texture_size := texture.get_size()

	if texture_size.x <= 0 or texture_size.y <= 0:
		push_error("Invalid background dimensions")
		return

	var texture_ratio := texture_size.x / texture_size.y
	var scene_ratio := scene_size.x / scene_size.y

	if absf(texture_ratio - scene_ratio) > 0.001:
		push_error(
			"Background aspect ratio does not match scene"
		)
		return

	background_layer.texture = texture
	background_layer.centered = false
	background_layer.position = Vector2.ZERO

	var scale_factor := scene_size.x / texture_size.x
	background_layer.scale = Vector2.ONE * scale_factor

	print("Background loaded: ", background_path)


func _complete_level() -> void:

	if is_level_completed:
		return

	is_level_completed = true
	target_input_controller.input_enabled = false

	var completed_session := level_session_id

	print("Level completed!")

	await get_tree().create_timer(0.35).timeout

	if completed_session != level_session_id:
		return

	if not is_level_completed:
		return

	completion_overlay.show_completion(
		total_targets,
		false
	)


func _on_replay_requested() -> void:

	print("Replay requested")

	_load_selected_level()

func _load_selected_level() -> bool:

	if not LevelManager.is_registry_loaded():

		if not LevelManager.load_registry():

			push_error("Level registry is not available")

			_show_loading_error()
			return false

	if LevelManager.get_current_level_id().is_empty():

		if not LevelManager.select_first_available_level():

			push_error("No available levels")

			_show_loading_error()
			return false

	var level_path := LevelManager.get_current_level_path()
	var level_id := LevelManager.get_current_level_id()

	if level_path.is_empty():

		push_error("Selected level path is empty")

		_show_loading_error()
		return false

	if not load_level(level_path, level_id):

		_show_loading_error()
		return false

	error_overlay.reset_overlay()

	return true

func _clear_target_objects() -> void:

	for target in target_layer.get_children():

		target_layer.remove_child(target)
		target.queue_free()

	target_objects.clear()


func _clear_background() -> void:

	background_layer.texture = null
	background_layer.scale = Vector2.ONE
	background_layer.position = Vector2.ZERO



func _unload_level() -> void:

	# Reset gameplay state and invalidate callbacks.

	_reset_gameplay_state()

	# Remove level-specific nodes.

	_clear_target_objects()
	_clear_background()

	# Clear target tray.

	target_tray.clear_items()

	# Release level configuration.

	current_level = {}

	print("Level unloaded")


func _reset_gameplay_state() -> void:

	# Invalidate callbacks from the previous session.

	level_session_id += 1

	# Disable gameplay input.

	target_input_controller.input_enabled = false

	# Reset progress.

	found_objects.clear()
	total_targets = 0
	is_level_completed = false

	# Reset scene dimensions.

	scene_size = DEFAULT_SCENE_SIZE

	# Reset reusable UI.

	top_bar.configure("", 0, 0)

	completion_overlay.reset_overlay()
	
	error_overlay.reset_overlay()

	# Clear previous debug information.

	hitbox_debug_overlay.reset_debug_state()

	print("Gameplay state reset")


func _show_loading_error() -> void:

	target_input_controller.input_enabled = false

	completion_overlay.reset_overlay()

	error_overlay.show_error()


func _on_retry_requested() -> void:

	print("Level loading retry requested")

	_load_selected_level()
