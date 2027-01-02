extends Button
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const PERFORMANCE_CONFIG = preload("res://resources/performance_config.tres")
## A single tap opens the selected adventure. ScrollContainer owns drag gestures.
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const PREVIEW = preload("res://scripts/ui/level_preview.gd")
var level_id := ""
var level_number := 0
var level_name := ""
var available := false
var locked := false
var completed := false
var unfinished := false
var remote_download := false
var caption: Label
var preview: TextureRect


func configure(category_id: String, entry: Dictionary, index: int, scheduler: Node = null, unlocked: Variant = null) -> void:
	level_id = str(entry.get("id", ""))
	remote_download = bool(entry.get("remote_content", false)) and str(entry.get("path", "")).is_empty()
	var data := {} if remote_download else PREVIEW.read(str(entry.get("path", "")), level_id)
	available = not data.is_empty()
	level_number = index + 1
	level_name = str(data.get("name", entry.get("name", "Level unavailable")))
	locked = not ProgressManager.is_unlocked(category_id, level_id) if unlocked == null else not bool(unlocked)
	completed = ProgressManager.mode_completed(level_id, SettingsManager.gameplay_mode)
	unfinished = not data.get("session", {}).is_empty()
	custom_minimum_size = Vector2(216, 216)
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	UI_STYLE.apply_secondary_button(self)
	# Make the card square with no oversized button content margins.
	for key in ["normal", "hover", "pressed", "disabled"]:
		var style := get_theme_stylebox(key).duplicate() as StyleBoxFlat
		style.set_content_margin_all(0.0)
		style.set_corner_radius_all(20)
		add_theme_stylebox_override(key, style)
	clip_contents = true
	preview = TextureRect.new()
	preview.name = "LevelImage"
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(preview)
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview.offset_left = 6
	preview.offset_top = 6
	preview.offset_right = -6
	preview.offset_bottom = -6
	if remote_download and not str(entry.get("thumbnail", "")).is_empty():
		var image := Image.new()
		var raw := Marshalls.base64_to_raw(str(entry["thumbnail"]))
		if TEXTURES.CONTENT_PATHS.png_ok(raw, 96, 9216) and image.load_png_from_buffer(raw) == OK:
			preview.texture = ImageTexture.create_from_image(image)
	var path := str(data.get("background", ""))
	if not path.is_empty():
		if scheduler != null:
			scheduler.watch(self, preview, path)
		else:
			preview.texture = TEXTURES.preview(path, int(PERFORMANCE_CONFIG.tile_preview_edge))
	var strip := ColorRect.new()
	strip.name = "CaptionBackground"
	strip.color = Color("#263329")
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(strip)
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -68
	strip.offset_left = 6
	strip.offset_right = -6
	strip.offset_bottom = -6
	caption = Label.new()
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 28)
	caption.add_theme_color_override("font_color", Color.WHITE)
	var state := "Download" if remote_download else ("Unavailable" if not available else ("Locked" if locked else ("Update" if entry.get("update_available", false) else ("Resume" if unfinished else ("Done" if completed else "")))))
	caption.text = "%d" % level_number if state.is_empty() else "%d · %s" % [level_number, state]
	strip.add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tooltip_text = "Level %d: %s" % [level_number, level_name]
	if not state.is_empty():
		tooltip_text += " — " + state
	accessibility_name = tooltip_text
	disabled = (not available or locked or level_id.is_empty()) and not remote_download
	if disabled:
		preview.self_modulate = Color(0.7, 0.7, 0.7, 0.75)
