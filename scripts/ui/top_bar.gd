
extends HBoxContainer

@onready var level_info: VBoxContainer = $LevelInfo
@onready var level_title: Label = $LevelInfo/LevelTitle
@onready var level_number: Label = $LevelInfo/LevelNumber

@onready var spacer: Control = $Spacer

@onready var progress_info: VBoxContainer = $ProgressInfo
@onready var progress_label: Label = $ProgressInfo/ProgressLabel
@onready var progress_bar: ProgressBar = $ProgressInfo/ProgressBar

var total_targets: int = 0


func _ready() -> void:
	_configure_layout()
	_configure_styles()


func _configure_layout() -> void:
	custom_minimum_size.y = 0

	add_theme_constant_override("separation", 24)

	level_info.alignment = BoxContainer.ALIGNMENT_CENTER
	level_info.add_theme_constant_override("separation", 2)

	# LevelInfo already expands. A second expanding spacer would compete
	# with longer titles and push the compact hint control off-screen.
	spacer.hide()
	level_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	level_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	level_title.clip_text = true

	progress_info.custom_minimum_size.x = 300
	progress_info.alignment = BoxContainer.ALIGNMENT_CENTER
	progress_info.add_theme_constant_override("separation", 6)

	progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	progress_bar.custom_minimum_size.y = 14
	progress_bar.show_percentage = false
	progress_bar.min_value = 0
	progress_bar.step = 1

	mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	level_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _configure_styles() -> void:
	level_title.add_theme_font_size_override(
		"font_size", 30
	)

	level_title.add_theme_color_override(
		"font_color", Color("#51483C")
	)

	level_number.add_theme_font_size_override(
		"font_size", 18
	)

	level_number.add_theme_color_override(
		"font_color", Color("#817568")
	)

	progress_label.add_theme_font_size_override(
		"font_size", 22
	)

	progress_label.add_theme_color_override(
		"font_color", Color("#51483C")
	)

	var background_style := StyleBoxFlat.new()
	background_style.bg_color = Color("#DED6C6")
	background_style.set_corner_radius_all(7)

	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = Color("#72965D")
	fill_style.set_corner_radius_all(7)

	progress_bar.add_theme_stylebox_override(
		"background", background_style
	)

	progress_bar.add_theme_stylebox_override(
		"fill", fill_style
	)


func configure(
	title_text: String,
	number: int,
	target_count: int
) -> void:
	level_title.text = title_text
	level_number.text = "Level %d" % number

	total_targets = maxi(target_count, 0)

	progress_bar.max_value = maxi(total_targets, 1)

	update_progress(0)


func update_progress(found_count: int) -> void:
	var safe_count := clampi(
		found_count, 0, total_targets
	)

	progress_label.text = "Found %d/%d" % [
		safe_count,
		total_targets
	]

	progress_bar.value = safe_count


func apply_presentation(profile: Dictionary) -> void:
	level_title.add_theme_font_size_override("font_size", profile["title"])
	level_number.add_theme_font_size_override("font_size", profile["subtitle"])
	progress_label.add_theme_font_size_override("font_size", profile["progress"])
	# Hold enough space for two-digit counts without starving the level title.
	progress_info.custom_minimum_size.x = maxf(174, progress_label.get_theme_font("font").get_string_size("Found 99/99", HORIZONTAL_ALIGNMENT_LEFT, -1, profile["progress"]).x + 12)
	add_theme_constant_override("separation", 16)
