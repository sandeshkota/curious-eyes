extends SceneTree

func _initialize() -> void:
	print("CE_TEST_USER_DIR " + OS.get_user_data_dir())
	quit(0)
