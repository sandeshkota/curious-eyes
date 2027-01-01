
extends Control

signal replay_requested
signal next_level_requested
signal leave_requested
signal categories_requested
var categories_button: Button
var mode_leave_button: Button
var personal_record_label: Label
const STATS = preload("res://scripts/core/player_statistics.gd")

const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")

const TROPHY_TEXTURE = preload(
	"res://assets/ui/trophy.svg"
)

@onready var dim_background: ColorRect = $DimBackground
@onready var center_container: CenterContainer = $CenterContainer
@onready var completion_panel: PanelContainer = $CenterContainer/CompletionPanel
@onready var content: VBoxContainer = $CenterContainer/CompletionPanel/Content

@onready var stars: TextureRect = $CenterContainer/CompletionPanel/Content/Stars
@onready var title_label: Label = $CenterContainer/CompletionPanel/Content/Title
@onready var message_label: Label = $CenterContainer/CompletionPanel/Content/Message
@onready var status_label: Label = $CenterContainer/CompletionPanel/Content/Status
@onready var reward_message_label: Label = $CenterContainer/CompletionPanel/Content/RewardMessage
@onready var button_spacer: Control = $CenterContainer/CompletionPanel/Content/ButtonSpacer

@onready var next_level_button: Button = $CenterContainer/CompletionPanel/Content/NextLevelButton
@onready var replay_button: Button = $CenterContainer/CompletionPanel/Content/ReplayButton

var reduced_motion: bool = false
var completion_tween: Tween
var overlay_session_id: int = 0
var original_stars_texture: Texture2D

func _ready() -> void:
	original_stars_texture = stars.texture
	
	_configure_layout()
	_configure_styles()
	personal_record_label = Label.new()
	personal_record_label.name = "PersonalRecordLabel"
	personal_record_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	personal_record_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	personal_record_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(personal_record_label, 26, Color("#637E4B"))
	content.add_child(personal_record_label)
	content.move_child(personal_record_label, reward_message_label.get_index() + 1)
	personal_record_label.hide()

	replay_button.pressed.connect(_on_replay_pressed)
	next_level_button.pressed.connect(_on_next_level_pressed)
	mode_leave_button = Button.new()
	mode_leave_button.name = "ModeLeaveButton"
	mode_leave_button.text = "Back"
	mode_leave_button.custom_minimum_size.y = 68
	_style_button(mode_leave_button, Color("#E5DCCB"), Color("#51483C"))
	content.add_child(mode_leave_button)
	mode_leave_button.pressed.connect(func(): leave_requested.emit())
	mode_leave_button.hide()
	categories_button = Button.new()
	categories_button.name = "ExploreWorldsButton"
	categories_button.text = "Explore Worlds"
	categories_button.custom_minimum_size.y = 72
	_style_button(categories_button, Color("#72965D"), Color.WHITE)
	content.add_child(categories_button)
	content.move_child(categories_button, replay_button.get_index())
	categories_button.pressed.connect(func(): categories_requested.emit())
	categories_button.hide()
	
	hide()


func _configure_layout() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	z_index = 100
	mouse_filter = Control.MOUSE_FILTER_STOP

	dim_background.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	dim_background.color = Color(0.0, 0.0, 0.0, 0.45)
	dim_background.mouse_filter = Control.MOUSE_FILTER_STOP

	center_container.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	center_container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	completion_panel.custom_minimum_size = Vector2(560, 0)
	completion_panel.mouse_filter = Control.MOUSE_FILTER_STOP

	content.add_theme_constant_override("separation", 16)

	button_spacer.custom_minimum_size.y = 12

	for label in [title_label, message_label, status_label, reward_message_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	next_level_button.custom_minimum_size.y = 68
	replay_button.custom_minimum_size.y = 68

	next_level_button.focus_mode = Control.FOCUS_NONE
	replay_button.focus_mode = Control.FOCUS_NONE


func _configure_styles() -> void:
	var panel_style := StyleBoxFlat.new()

	panel_style.bg_color = Color("#FAF6ED")
	panel_style.set_corner_radius_all(28)

	panel_style.content_margin_left = 40
	panel_style.content_margin_right = 40
	panel_style.content_margin_top = 32
	panel_style.content_margin_bottom = 32

	panel_style.shadow_color = Color(0.0, 0.0, 0.0, 0.18)
	panel_style.shadow_size = 12
	panel_style.shadow_offset = Vector2(0, 6)

	completion_panel.add_theme_stylebox_override(
		"panel", panel_style
	)

	stars.texture = preload(
		"res://assets/ui/icons/completion_stars.svg"
	)
	stars.custom_minimum_size = Vector2(240, 80)
	stars.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stars.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	stars.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stars.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_style_label(title_label, 46, Color("#51483C"))
	_style_label(message_label, 28, Color("#817568"))
	_style_label(status_label, 24, Color("#43804B"))
	_style_label(reward_message_label, 30, Color("#637E4B"))

	_style_button(
		next_level_button,
		Color("#72965D"),
		Color.WHITE
	)

	_style_button(
		replay_button,
		Color("#E5DCCB"),
		Color("#51483C")
	)


func _style_label(
	label: Label,
	font_size: int,
	font_color: Color
) -> void:
	label.add_theme_font_size_override(
		"font_size", font_size
	)

	label.add_theme_color_override(
		"font_color", font_color
	)


func _style_button(
	button: Button,
	background_color: Color,
	font_color: Color
) -> void:
	button.add_theme_font_size_override("font_size", 28)

	button.add_theme_color_override("font_color", font_color)
	button.add_theme_color_override("font_hover_color", font_color)
	button.add_theme_color_override("font_pressed_color", font_color)
	button.add_theme_color_override(
		"font_disabled_color", Color("#817568")
	)

	var normal_style := StyleBoxFlat.new()
	normal_style.bg_color = background_color
	normal_style.set_corner_radius_all(14)

	var hover_style := normal_style.duplicate() as StyleBoxFlat
	hover_style.bg_color = background_color.lightened(0.08)

	var pressed_style := normal_style.duplicate() as StyleBoxFlat
	pressed_style.bg_color = background_color.darkened(0.12)

	var disabled_style := normal_style.duplicate() as StyleBoxFlat
	disabled_style.bg_color = Color("#DED9CF")

	button.add_theme_stylebox_override("normal", normal_style)
	button.add_theme_stylebox_override("hover", hover_style)
	button.add_theme_stylebox_override("pressed", pressed_style)
	button.add_theme_stylebox_override("disabled", disabled_style)



func show_completion(
	target_count: int,
	has_next_level: bool = false,
	rewards: Dictionary = {}
) -> void:

	reset_overlay()
	categories_button.visible = not has_next_level
	reward_message_label.text = REWARD_CATALOG.completion_message(rewards)
	reward_message_label.visible = not reward_message_label.text.is_empty()

	var active_session := overlay_session_id

	$CenterContainer/CompletionPanel/Content/Message.text = \
		"You found all %d objects!" % target_count

	$CenterContainer/CompletionPanel/Content/NextLevelButton.disabled = \
		not has_next_level

	$CenterContainer/CompletionPanel/Content/ReplayButton.disabled = false

	var panel := $CenterContainer/CompletionPanel as Control

	if reduced_motion:
		modulate.a = 1.0
		panel.scale = Vector2.ONE
		show()
		return

	modulate.a = 0.0

	show()

	await get_tree().process_frame

	if active_session != overlay_session_id:
		return
	if reduced_motion:
		modulate.a = 1.0
		panel.scale = Vector2.ONE
		return

	panel.pivot_offset = panel.size / 2.0
	panel.scale = Vector2(0.94, 0.94)

	completion_tween = create_tween()
	completion_tween.set_parallel(true)

	completion_tween.tween_property(
		self,
		"modulate:a",
		1.0,
		0.25
	)

	completion_tween.tween_property(
		panel,
		"scale",
		Vector2.ONE,
		0.30
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	
	next_level_button.disabled = not has_next_level
	replay_button.disabled = false

func set_reduced_motion(reduce: bool) -> void:
	reduced_motion = reduce
	if reduce and visible:
		if completion_tween != null and completion_tween.is_valid():
			completion_tween.kill()
		completion_tween = null
		modulate.a = 1.0
		completion_panel.scale = Vector2.ONE


func _on_replay_pressed() -> void:
	replay_button.disabled = true
	next_level_button.disabled = true

	replay_requested.emit()




func _on_next_level_pressed() -> void:

	if not visible:
		return

	if not next_level_button.visible:
		return

	if next_level_button.disabled:
		return

	next_level_button.disabled = true
	replay_button.disabled = true

	next_level_requested.emit()



func reset_overlay() -> void:
	if is_instance_valid(personal_record_label):
		personal_record_label.hide()
		personal_record_label.text = ""
	stars.show()
	if is_instance_valid(categories_button):
		categories_button.hide()
	if is_instance_valid(mode_leave_button):
		mode_leave_button.hide()
	stars.texture = original_stars_texture
	title_label.text = "Level Complete!"
	title_label.add_theme_font_size_override("font_size", 46)
	title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	
	status_label.text = ""
	status_label.hide()
	reward_message_label.text = ""
	reward_message_label.hide()

	next_level_button.show()
	next_level_button.text = "Next Level"

	replay_button.text = "Replay"
	if is_instance_valid(mode_leave_button):
		mode_leave_button.text = "Back"
	
	overlay_session_id += 1

	if completion_tween != null:
		if completion_tween.is_valid():
			completion_tween.kill()

	completion_tween = null

	hide()

	modulate.a = 1.0

	var panel := $CenterContainer/CompletionPanel as Control
	panel.scale = Vector2.ONE

	$CenterContainer/CompletionPanel/Content/NextLevelButton.disabled = true
	$CenterContainer/CompletionPanel/Content/ReplayButton.disabled = false
	
	

func show_transition_error(
	can_retry: bool = true
) -> void:

	status_label.text = \
		"We couldn't open the next adventure. Let's try again!"

	status_label.show()

	next_level_button.text = \
		"Try Again" if can_retry else "Next Level"

	next_level_button.disabled = not can_retry

	replay_button.disabled = false


func show_category_completion(
	category_name: String,
	target_count: int,
	rewards: Dictionary = {}
) -> void:

	show_completion(target_count, false, rewards)

	stars.texture = TROPHY_TEXTURE

	title_label.text = "World Complete!"

	message_label.text = \
		"Amazing work, explorer!"

	status_label.text = category_name
	status_label.show()

	next_level_button.hide()

	replay_button.text = "Replay Level"
	replay_button.disabled = false


func show_mode_result(label: String, elapsed: String, misses: int) -> void:
	status_label.text = (status_label.text + "\n" if not status_label.text.is_empty() else "") + "%s · %s · %d misses" % [label, elapsed, misses]
	status_label.show()
	mode_leave_button.visible = not categories_button.visible

func show_mode_failure(title: String, found: int, total: int, saved: bool) -> void:
	reset_overlay()
	stars.hide()
	title_label.text = title
	message_label.text = "You found %d of %d objects." % [found, total]
	status_label.text = "Take another look when you're ready." if saved else "Couldn't clear saved progress. Try again to restart."
	status_label.show()
	next_level_button.hide()
	replay_button.text = "Try again"
	mode_leave_button.show()
	show()

func show_daily_completion(target_count: int, day: String, elapsed: String, result: Dictionary) -> void:
	show_completion(target_count, false)
	title_label.text = "Daily Challenge\nComplete!"
	title_label.add_theme_font_size_override("font_size", 38)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.text = day + " · " + elapsed
	status_label.show()
	next_level_button.hide()
	categories_button.hide()
	mode_leave_button.text = "Back to Daily Challenge"
	mode_leave_button.show()
	replay_button.text = "Replay Challenge"
	var lines: PackedStringArray = []
	if not result.get("save_ok", false):
		lines.append("Couldn't save yet. Try again before leaving.")
	elif result.get("new_day", false):
		lines.append("Daily completion recorded!")
	else:
		lines.append("Today's reward was already collected.")
	for badge in result.get("daily_badges", []):
		lines.append("New badge: " + str(badge))
	reward_message_label.text = "\n".join(lines)
	reward_message_label.show()


func show_personal_record(result: Dictionary) -> void:
	if not STATS.CONFIG.get("enabled") or not STATS.CONFIG.get("show_personal_best_on_completion") or not result.get("save_ok", false):
		return
	var record: Dictionary = result.get("statistics", {})
	if record.get("first_record", false) or record.get("personal_best", false):
		personal_record_label.text = "Personal record set!" if record.get("first_record", false) else "New personal best!"
		personal_record_label.show()
		preload("res://scripts/ui/ui_style.gd").apply_theme(self)
