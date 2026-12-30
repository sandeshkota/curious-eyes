
extends Control

const TARGET_OBJECT_SCENE = preload(
	"res://scenes/components/target_object.tscn"
)

const LEVEL_PATH = "res://levels/level_001.json"

@onready var play_area: Control = $MainLayout/PlayArea

var current_level: Dictionary = {}
var target_objects: Dictionary = {}
var target_positions: Dictionary = {}
var found_objects: Dictionary = {}

var total_targets: int = 0


func _ready() -> void:
	play_area.resized.connect(_update_object_positions)
	load_level.call_deferred(LEVEL_PATH)


func load_level(file_path: String) -> void:
	current_level = LevelLoader.load_level(file_path)

	if current_level.is_empty():
		return

	var targets: Array = current_level["targets"]

	total_targets = targets.size()

	for target_data in targets:
		create_target(target_data)

	_update_object_positions()

	print("Level loaded: ", current_level["name"])
	print("Total targets: ", total_targets)


func create_target(data: Dictionary) -> void:
	var target = TARGET_OBJECT_SCENE.instantiate()

	target.configure(data)

	var normalized_position := Vector2(
		float(data["position"]["x"]),
		float(data["position"]["y"])
	)

	target.object_found.connect(_on_object_found)

	target_objects[target.object_id] = target
	target_positions[target.object_id] = normalized_position

	play_area.add_child(target)


func _update_object_positions() -> void:
	for object_id in target_objects:
		var target = target_objects[object_id]
		var normalized_position: Vector2 = target_positions[object_id]

		target.position = normalized_position * play_area.size


func _on_object_found(object_id: String) -> void:
	if found_objects.has(object_id):
		return

	found_objects[object_id] = true

	print(
		"Progress: ",
		found_objects.size(),
		"/",
		total_targets
	)

	if found_objects.size() == total_targets:
		print("Level completed!")
