
extends Control

const TARGET_OBJECT_SCENE = preload(
	"res://scenes/components/target_object.tscn"
)

const LEVEL_PATH = "res://levels/level_001.json"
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

var current_level: Dictionary = {}
var target_objects: Dictionary = {}
var found_objects: Dictionary = {}

var total_targets: int = 0
var scene_size: Vector2 = DEFAULT_SCENE_SIZE
var is_level_completed: bool = false

func _ready() -> void:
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

	load_level.call_deferred(LEVEL_PATH)
	
func load_level(file_path: String) -> void:
	current_level = LevelLoader.load_level(file_path)

	if current_level.is_empty():
		return

	var size_data: Dictionary = current_level.get(
		"scene_size", {}
	)

	scene_size = Vector2(
		float(size_data.get("width", DEFAULT_SCENE_SIZE.x)),
		float(size_data.get("height", DEFAULT_SCENE_SIZE.y))
	)

	if scene_size.x <= 0 or scene_size.y <= 0:
		push_error("Invalid scene dimensions")
		return

	_load_background()

	var targets: Array = current_level["targets"]
	total_targets = targets.size()

	top_bar.configure(
		str(current_level.get("name", "Unknown Level")),
		int(current_level.get("level_number", 1)),
		total_targets
	)

	target_tray.populate(targets)

	for target_data in targets:
		create_target(target_data)

	_fit_scene()

	print("Level loaded: ", current_level["name"])
	print("Scene dimensions: ", scene_size)
	print("Total targets: ", total_targets)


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

	print("Level completed!")

	await get_tree().create_timer(0.35).timeout

	completion_overlay.show_completion(
		total_targets,
		false
	)
	
func _on_replay_requested() -> void:
	var result := get_tree().reload_current_scene()

	if result != OK:
		push_error("Unable to restart level: " + str(result))
