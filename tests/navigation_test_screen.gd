
extends Control


func _ready() -> void:

	$CenterContainer/VBoxContainer/BackButton \
		.pressed.connect(_on_back_pressed)

	$CenterContainer/VBoxContainer/GameButton \
		.pressed.connect(_on_game_pressed)


func _on_back_pressed() -> void:

	NavigationManager.go_back()


func _on_game_pressed() -> void:

	NavigationManager.navigate_to(
		NavigationManager.SCREEN_GAME
	)
