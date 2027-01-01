extends PanelContainer
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const PERFORMANCE_CONFIG = preload("res://resources/performance_config.tres")

signal level_selected(level_id: String)

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")

@onready var thumbnail: TextureRect = $Content/ThumbnailContainer/Thumbnail
@onready var placeholder_label: Label = $Content/ThumbnailContainer/PlaceholderLabel
@onready var level_number_label: Label = $Content/Details/LevelNumber
@onready var level_name_label: Label = $Content/Details/LevelName
@onready var play_button: Button = $Content/Details/PlayButton

var level_id: String = ""
var level_number: int = 1
var level_name: String = "The Garden"
var thumbnail_path: String = ""
var available: bool = true
var locked: bool = false
var completed: bool = false
var resume_label: Label
var preview_scheduler: Node
var unfinished_count: int = -1
var unfinished_total: int = 0

func set_unfinished(count: int, total: int) -> void:
	unfinished_count = count
	unfinished_total = total
	if is_node_ready():
		_refresh_display()

func set_progress(p_locked: bool, p_completed: bool) -> void:
	locked = p_locked
	completed = p_completed
	if is_node_ready():
		_refresh_display()


func _ready() -> void:
	UI_STYLE.apply_primary_button(play_button)
	level_number_label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	level_name_label.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	resume_label = Label.new()
	resume_label.name = "ResumeProgress"
	resume_label.add_theme_font_size_override("font_size", 27)
	resume_label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	resume_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	resume_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	level_number_label.get_parent().add_child(resume_label)
	level_number_label.get_parent().move_child(resume_label, level_number_label.get_index() + 1)
	play_button.pressed.connect(_on_play_pressed)
	_refresh_display()


# Explicit values keep this component independent of the level registry schema.
# May be called before or after the card enters the scene tree.
func configure(
	p_level_id: String,
	p_level_number: int,
	p_level_name: String,
	p_thumbnail_path: String = "",
	p_available: bool = true
) -> void:
	level_id = p_level_id
	level_number = p_level_number
	level_name = p_level_name
	thumbnail_path = p_thumbnail_path
	available = p_available

	if is_node_ready():
		_refresh_display()


func _refresh_display() -> void:
	level_number_label.text = "Level %d" % level_number
	level_name_label.text = level_name
	play_button.text = "Play" if available else "Coming Soon"
	if available and locked:
		play_button.text = "Locked"
	elif available and completed:
		play_button.text = "Replay"
		level_number_label.text += " - Completed"
		if REWARD_CATALOG.enabled():
			level_number_label.text += " · %d stars" % REWARD_CATALOG.STARS_PER_LEVEL
	if available and not locked and unfinished_count >= 0:
		play_button.text = "Resume"
		resume_label.text = "%d/%d found" % [unfinished_count, unfinished_total]
	else:
		resume_label.text = ""
	resume_label.visible = available and not resume_label.text.is_empty()
	play_button.disabled = not available or locked or level_id.is_empty()
	_configure_thumbnail()
	UI_STYLE.apply_branch(self, UI_STYLE.is_dark())


func _configure_thumbnail() -> void:
	if preview_scheduler != null:
		preview_scheduler.forget(self)
	thumbnail.texture = null
	thumbnail.hide()
	placeholder_label.show()

	if thumbnail_path.is_empty() or not ResourceLoader.exists(thumbnail_path, "Texture2D"):
		return

	if preview_scheduler != null:
		preview_scheduler.watch(self, thumbnail, thumbnail_path, placeholder_label)
		return
	var texture := TEXTURES.preview(thumbnail_path, int(PERFORMANCE_CONFIG.tile_preview_edge))
	if texture == null:
		return

	thumbnail.texture = texture
	thumbnail.show()
	placeholder_label.hide()


func _on_play_pressed() -> void:
	if play_button.disabled or not available or level_id.is_empty():
		return

	level_selected.emit(level_id)
