extends PanelContainer
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const PERFORMANCE_CONFIG = preload("res://resources/performance_config.tres")

signal category_selected(category_id: String)
signal level_selected(category_id: String, level_id: String)
signal download_requested(category_id: String, level_id: String)
signal remove_requested(category_id: String)
signal share_requested(category_id: String)

const LEVEL_TILE = preload("res://scripts/ui/level_tile.gd")
const SHARE_IDS = preload("res://scripts/core/world_share_ids.gd")
var progress_bar: ProgressBar
var progress_header: HBoxContainer
var level_tiles: HBoxContainer
var level_scroll: ScrollContainer
var _inline := false
var preview_scheduler: Node

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")

@onready var thumbnail: TextureRect = $Content/ThumbnailContainer/Thumbnail
@onready var placeholder_label: Label = $Content/ThumbnailContainer/PlaceholderLabel
@onready var category_name: Label = $Content/CategoryName
@onready var description_label: Label = $Content/Description
@onready var level_count_label: Label = $Content/BottomRow/LevelCount
@onready var explore_button: Button = $Content/BottomRow/ExploreButton

var category_id: String = ""
var level_count: int = 0
var completed_count: int = 0
var trophy_earned: bool = false
var _category_data: Dictionary = {}


func _ready() -> void:
	_apply_visual_style()
	explore_button.pressed.connect(_on_explore_pressed)
	_refresh_display()
	UI_STYLE.apply_branch(self, UI_STYLE.is_dark())


func configure(data: Dictionary, available_level_count: int) -> void:
	_category_data = data.duplicate(true)
	category_id = str(_category_data.get("id", ""))
	level_count = maxi(available_level_count, 0)
	if is_node_ready():
		_refresh_display()


func _refresh_display() -> void:
	category_name.text = str(_category_data.get("name", "Category Name"))
	description_label.text = str(_category_data.get("description", ""))
	description_label.visible = not description_label.text.is_empty()
	level_count_label.text = "1 level" if level_count == 1 else "%d levels" % level_count
	if completed_count > 0:
		level_count_label.text = "%d/%d completed" % [completed_count, level_count]
	if trophy_earned and REWARD_CATALOG.enabled():
		level_count_label.text += "\nTrophy earned"
	if not _inline:
		_configure_thumbnail()
	if _inline:
		$Content/ThumbnailContainer.hide()
		explore_button.hide()
		_configure_progress_header()
	var category_enabled: bool = bool(_category_data.get("enabled", true))
	var can_explore: bool = not category_id.is_empty() and category_enabled and level_count > 0
	explore_button.disabled = not can_explore
	explore_button.text = "Explore" if can_explore else "Coming Soon"


func _configure_thumbnail() -> void:
	thumbnail.texture = null
	thumbnail.hide()
	placeholder_label.text = "World Preview"
	placeholder_label.show()
	var thumbnail_path: Variant = _category_data.get("thumbnail", null)
	if not thumbnail_path is String:
		return
	var path: String = str(thumbnail_path)
	if path.is_empty() or not ResourceLoader.exists(path, "Texture2D"):
		return
	var texture := TEXTURES.preview(path, int(PERFORMANCE_CONFIG.tile_preview_edge))
	if texture == null:
		return
	thumbnail.texture = texture
	thumbnail.show()
	placeholder_label.hide()


func _apply_visual_style() -> void:
	category_name.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	description_label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	level_count_label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	UI_STYLE.apply_primary_button(explore_button)


func _on_explore_pressed() -> void:
	if explore_button.disabled or category_id.is_empty():
		return
	category_selected.emit(category_id)


# Inline browsing mode retains the standalone card API for older screens.
func show_levels(entries: Array[Dictionary]) -> void:
	_inline = true
	thumbnail.texture = null
	custom_minimum_size.y = 0
	$Content/ThumbnailContainer.hide()
	explore_button.hide()
	if is_instance_valid(level_scroll):
		level_scroll.free()
	level_scroll = ScrollContainer.new()
	level_scroll.name = "LevelScroll"
	level_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	level_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	level_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_scroll.follow_focus = true
	level_scroll.scroll_deadzone = 16
	level_scroll.custom_minimum_size.y = 244
	$Content.add_child(level_scroll)
	level_tiles = HBoxContainer.new()
	level_tiles.name = "LevelTiles"
	level_tiles.add_theme_constant_override("separation", 18)
	level_scroll.add_child(level_tiles)
	if _category_data.get("remote_content", false):
		var download := Button.new()
		download.custom_minimum_size.y = 72
		download.add_theme_font_size_override("font_size", 30)
		UI_STYLE.apply_secondary_button(download)
		var count := 0
		var bytes := 0
		for entry in entries:
			if not entry.get("retired", false) and (str(entry.get("path", "")).is_empty() or entry.get("update_available", false)):
				count += 1
				bytes += int(entry.get("bytes", 0))
		download.text = "Download / update %d · %.1f MB" % [count, bytes / 1048576.0] if count > 0 else "Downloaded · offline ready"
		download.disabled = count == 0 or not LevelManager.content.network_available() or LevelManager.content.busy()
		$Content.add_child(download)
		download.pressed.connect(func(): download_requested.emit(category_id, ""))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	$Content.add_child(actions)
	var code := SHARE_IDS.formatted(str(_category_data.get("share_id", "")))
	if not code.is_empty():
		var share := Button.new()
		share.text = "ID: " + code + " · Copy"
		share.custom_minimum_size.y = 68
		share.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		share.add_theme_font_size_override("font_size", 27)
		UI_STYLE.apply_secondary_button(share)
		actions.add_child(share)
		share.pressed.connect(func(): share_requested.emit(category_id))
	if _category_data.get("remote_content", false):
		var remove := Button.new()
		remove.text = "Remove"
		remove.custom_minimum_size.y = 68
		remove.add_theme_font_size_override("font_size", 27)
		UI_STYLE.apply_secondary_button(remove)
		remove.disabled = LevelManager.content.busy()
		actions.add_child(remove)
		remove.pressed.connect(func(): remove_requested.emit(category_id))
	var unlocked := ProgressManager.unlocked_levels(category_id)
	for i in entries.size():
		var tile := LEVEL_TILE.new()
		level_tiles.add_child(tile)
		tile.configure(category_id, entries[i], i, preview_scheduler, unlocked.get(str(entries[i].get("id", "")), false))
		tile.pressed.connect(_on_level_tile_pressed.bind(tile))
	if entries.is_empty():
		var empty := Label.new()
		empty.text = "New levels are coming soon!"
		empty.add_theme_font_size_override("font_size", 30)
		level_tiles.add_child(empty)
	UI_STYLE.apply_branch(self, UI_STYLE.is_dark())


func _on_level_tile_pressed(tile: Button) -> void:
	if not tile.disabled:
		if tile.remote_download:
			download_requested.emit(category_id, tile.level_id)
		else:
			level_selected.emit(category_id, tile.level_id)

func _configure_progress_header() -> void:
	description_label.hide()
	$Content/BottomRow.hide()
	if not is_instance_valid(progress_bar):
		progress_header = HBoxContainer.new()
		progress_header.name = "WorldHeader"
		progress_header.add_theme_constant_override("separation", 24)
		$Content.add_child(progress_header)
		$Content.move_child(progress_header, category_name.get_index())
		category_name.reparent(progress_header)
		category_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		category_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		progress_bar = ProgressBar.new()
		progress_bar.name = "WorldProgress"
		progress_bar.custom_minimum_size = Vector2(220, 32)
		progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		progress_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		progress_bar.show_percentage = false
		var track := StyleBoxFlat.new()
		track.bg_color = Color("#DED6C6")
		track.set_corner_radius_all(16)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color("#72965D")
		fill.set_corner_radius_all(16)
		progress_bar.add_theme_stylebox_override("background", track)
		progress_bar.add_theme_stylebox_override("fill", fill)
		progress_header.add_child(progress_bar)
	progress_bar.max_value = maxi(1, level_count)
	progress_bar.value = clampi(completed_count, 0, level_count)
	progress_bar.tooltip_text = "%d of %d completed" % [completed_count, level_count]
	progress_bar.accessibility_name = progress_bar.tooltip_text
