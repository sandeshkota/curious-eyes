
extends Control
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const METRICS = preload("res://scripts/core/performance_metrics.gd")

const TARGET_OBJECT_SCENE = preload(
	"res://scenes/components/target_object.tscn"
)

const LEVEL_LOADER = preload(
	"res://scripts/core/level_loader.gd"
)
const DEFAULT_SCENE_SIZE = Vector2(1920, 800)
const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const PRESENTATION = preload("res://scripts/ui/presentation_sizes.gd")
const GAME_INSETS = Vector4(20, 20, 20, 24)
var _layout_update_pending: bool = false
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const SCENE_ZOOM = preload("res://scripts/game/scene_zoom_controller.gd")
const DISCOVERY = preload("res://resources/discovery_config.tres")
const LIFECYCLE_CONFIG = preload("res://resources/lifecycle_config.tres")
const COMFORT_CONFIG = preload("res://resources/game_config.tres")
const STATS = preload("res://scripts/core/player_statistics.gd")
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const REPLAY = preload("res://scripts/core/replay_layout.gd")
const DECORATIONS = preload("res://scripts/core/decoration_layout.gd")
var decoration_background: Node2D
var decoration_foreground: Node2D
var _source_level: Dictionary = {}
var session_layout: Dictionary = {}
var session_mode: String = "original"
const MODES = preload("res://resources/gameplay_modes.tres")
var gameplay_mode: String = "classic"
var mode_rules: Dictionary = {}
var misses: int = 0
var memory_remaining: float = 0.0
var mode_failed: bool = false
var mode_status: Label
var _last_layouts: Dictionary = {}
var daily_context: Dictionary = {}
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const SESSION_CODEC = preload("res://scripts/core/session_codec.gd")
const COMFORT_REMINDER = preload("res://scripts/ui/comfort_reminder.gd")

enum CompletionState {
	IN_PROGRESS,
	LEVEL_COMPLETED,
	CATEGORY_COMPLETED
}

@onready var play_area: Control = $MainLayout/PlayArea
@onready var scene_content: Node2D = $MainLayout/PlayArea/SceneContent
@onready var background_layer: Sprite2D = $MainLayout/PlayArea/SceneContent/BackgroundLayer
@onready var target_layer: Node2D = $MainLayout/PlayArea/SceneContent/TargetLayer
@onready var target_tray = $MainLayout/TargetTray
@onready var top_bar = $MainLayout/TopBarMargin/TopBar
@onready var completion_overlay = $LevelCompleteOverlay
@onready var target_input_controller: TargetInputController = $TargetInputController
@onready var tap_feedback_controller = $MainLayout/PlayArea/TapFeedbackController
@onready var hint_controller = $MainLayout/PlayArea/HintController
@onready var hint_button: Button = $MainLayout/TopBarMargin/TopBar/HintButton
@onready var hitbox_debug_overlay: HitboxDebugOverlay = $HitboxDebugOverlay
@onready var error_overlay = $LevelErrorOverlay
@onready var back_button: Button = $MainLayout/TopBarMargin/TopBar/BackButton
@onready var exit_confirmation: Control = $ExitConfirmation
@onready var exit_title: Label = $ExitConfirmation/Center/Panel/Content/Title
@onready var exit_message: Label = $ExitConfirmation/Center/Panel/Content/Message
@onready var exit_stay_button: Button = $ExitConfirmation/Center/Panel/Content/Buttons/StayButton
@onready var exit_leave_button: Button = $ExitConfirmation/Center/Panel/Content/Buttons/LeaveButton

var current_level: Dictionary = {}
var target_objects: Dictionary = {}
var found_objects: Dictionary = {}

var total_targets: int = 0
var scene_size: Vector2 = DEFAULT_SCENE_SIZE
var is_level_completed: bool = false
var level_session_id: int = 0
var completion_state: CompletionState = CompletionState.IN_PROGRESS
var scene_zoom = SCENE_ZOOM.new()
var zoom_bar: HBoxContainer
var zoom_in_button: Button
var zoom_out_button: Button
var zoom_reset_button: Button
var break_reminder: PanelContainer
var _lifecycle_active: bool = true
var _skip_resume_tick: bool = false
var _checkpoint_retry_pending: bool = false
var _exit_pending: bool = false
var difficulty: Dictionary = {}
var elapsed_seconds: float = 0.0
var restart_button: Button
var _restart_confirming := false
var _session_enabled := false
var _session_fingerprint := ""
var _checkpoint_age := 0.0
var _view_dirty := false
var _view_idle := 0.0
var _restoring_session := false
var _base_touch_target := 48.0
var _base_touch_padding := 24.0
var _exit_input_was_enabled: bool = false
	
func _ready() -> void:
	print("Game Screen initialised: ", get_instance_id())
	if scene_file_path == NavigationManager.GAME_SCREEN_PATH:
		daily_context = NavigationManager.take_daily_context()
	_base_touch_target = target_input_controller.minimum_touch_target
	_base_touch_padding = target_input_controller.maximum_touch_padding
	_configure_exit_controls()
	SAFE_LAYOUT.bind(self, $MainLayout, GAME_INSETS)
	scene_zoom.configure(play_area, scene_content)
	decoration_background = Node2D.new()
	decoration_background.name = "BackgroundDecorations"
	scene_content.add_child(decoration_background)
	scene_content.move_child(decoration_background, target_layer.get_index())
	decoration_foreground = Node2D.new()
	decoration_foreground.name = "ForegroundDecorations"
	scene_content.add_child(decoration_foreground)
	hint_controller.occlusion_input = target_input_controller
	_configure_zoom_controls()
	_build_break_reminder()
	mode_status = Label.new()
	mode_status.name = "ModeStatus"
	mode_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mode_status.add_theme_font_size_override("font_size", 30)
	mode_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mode_status.hide()
	$MainLayout.add_child(mode_status)
	$MainLayout.move_child(mode_status, play_area.get_index())
	completion_overlay.leave_requested.connect(_leave_game)
	completion_overlay.categories_requested.connect(_open_worlds)
	_configure_compact_game_layout()
	_configure_hint_button()
	hint_button.pressed.connect(_on_hint_pressed)
	hint_controller.state_changed.connect(_refresh_hint_button)
	NavigationManager.screen_changed.connect(_on_hint_navigation_changed)
	_refresh_hint_button()
	_apply_player_preferences()
	SettingsManager.settings_changed.connect(_apply_player_preferences)
	play_area.resized.connect(_fit_scene)

	completion_overlay.replay_requested.connect(
		_on_replay_requested
	)
	completion_overlay.next_level_requested.connect(
		_on_next_level_requested
	)

	target_input_controller.configure(
		play_area,
		target_layer,
		scene_zoom
	)

	hitbox_debug_overlay.configure(
		target_layer,
		target_input_controller
	)

	target_input_controller.tap_processed.connect(
		hitbox_debug_overlay.record_tap
	)

	target_input_controller.tap_processed.connect(
		_on_tap_feedback_processed
	)

	target_input_controller.input_enabled = false
	_refresh_zoom_controls()

	error_overlay.retry_requested.connect(
		_on_retry_requested
	)
	
	if is_instance_valid(NavigationManager.lifecycle):
		NavigationManager.lifecycle.activity_changed.connect(_on_lifecycle_activity_changed)
		_on_lifecycle_activity_changed(NavigationManager.lifecycle.is_active())
	_load_selected_level.call_deferred()
	

func load_level(
	file_path: String,
	expected_level_id: String = "",
	resume_saved: bool = false,
	requested_mode: String = ""
) -> bool:

	var timing := METRICS.begin()
	TEXTURES.begin_level_batch()
	var result := _load_level_in_batch(file_path, expected_level_id, resume_saved, requested_mode)
	TEXTURES.end_level_batch()
	METRICS.record("level_load" if result else "level_load_failed", timing)
	return result


func _load_level_in_batch(file_path: String, expected_level_id: String = "", resume_saved: bool = false, requested_mode: String = "") -> bool:

	# Load and validate before modifying
	# the existing gameplay state.

	var new_level := LEVEL_LOADER.load_level(
		file_path,
		expected_level_id
	)

	if new_level.is_empty():
		push_error("Unable to load requested level: " + file_path)
		return false

	var selected_mode: String = _resolve_gameplay_mode(requested_mode)
	var saved: Dictionary = ProgressManager.session_for(new_level, selected_mode) if resume_saved and _supports_sessions() else {}
	if not _apply_validated_level(new_level, saved, selected_mode):
		return false
	if resume_saved:
		_restore_saved_session(saved)
	return true


# Shared setup for regular levels and the isolated, validated practice session.
func _apply_validated_level(new_level: Dictionary, saved: Dictionary = {}, requested_mode: String = "") -> bool:
	TEXTURES.begin_level_batch()
	var result := _apply_level_in_batch(new_level, saved, requested_mode)
	TEXTURES.end_level_batch()
	return result


func _apply_level_in_batch(new_level: Dictionary, saved: Dictionary = {}, requested_mode: String = "") -> bool:
	var selected_mode := _resolve_gameplay_mode(requested_mode)
	var original_level := new_level
	if _uses_player_difficulty() and daily_context.is_empty():
		new_level = MODES.effective_level(new_level, selected_mode)
	var layout: Dictionary = saved.get("layout", {})
	if REPLAY.enabled(new_level):
		if saved.is_empty():
			layout = REPLAY.generate(new_level, randi(), _last_layouts.get(new_level["id"], {}))
		if not REPLAY.valid_layout(new_level, layout):
			return false
	var mode: String = saved.get("mode", SettingsManager.difficulty_mode if _uses_player_difficulty() and daily_context.is_empty() else "original")
	# Remove the previous level and reset state.

	_unload_level()

	# Assign validated level data.

	_source_level = original_level
	gameplay_mode = selected_mode
	mode_rules = MODES.rules(gameplay_mode)
	if not _uses_player_difficulty():
		mode_rules.merge({"target_count": 0, "hint_limit": -1, "time_limit_seconds": 0, "memory_seconds": 0, "miss_penalty_seconds": 0, "miss_limit": 0}, true)
	if not daily_context.is_empty():
		mode_rules.merge({"label": "Daily Challenge", "campaign_credit": false, "target_count": 0, "hint_limit": int(new_level["hint_limit"]), "time_limit_seconds": 0, "memory_seconds": 0, "miss_penalty_seconds": 0, "miss_limit": 0}, true)
	memory_remaining = float(mode_rules["memory_seconds"])
	session_layout = layout
	session_mode = mode
	if REPLAY.enabled(new_level):
		_last_layouts[new_level["id"]] = layout.duplicate()
	current_level = REPLAY.materialize(new_level, layout)
	difficulty = DIFFICULTY.resolve(current_level, int(hint_controller.config.hints_per_level), _base_touch_target, _base_touch_padding, mode)
	target_input_controller.minimum_touch_target = float(difficulty["touch_target"])
	target_input_controller.maximum_touch_padding = float(difficulty["touch_padding"])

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
		LevelManager.display_level_number(LevelManager.get_current_category_id(), str(current_level["id"]), int(current_level["level_number"])),
		total_targets
	)

	if not daily_context.is_empty():
		top_bar.level_number.text = "Daily · " + str(daily_context["day"])

	target_tray.populate(targets)
	target_tray.configure_mode(gameplay_mode, targets)

	# Create new target instances.

	for target_data in targets:
		create_target(target_data)

	_load_decorations()
	# Fit the scene into the available play area.

	_queue_compact_layout()
	_fit_scene()

	# Enable gameplay.

	target_input_controller.input_enabled = true
	_refresh_zoom_controls()
	hint_controller.reset_session(current_level, session_mode, int(mode_rules["hint_limit"]))
	_session_enabled = _supports_sessions() and current_level.get("id") == LevelManager.get_current_level_id()
	_session_fingerprint = SESSION_CODEC.fingerprint(_source_level, session_mode, gameplay_mode) if _session_enabled else ""
	if not daily_context.is_empty():
		_session_enabled = _supports_sessions() and not ProgressManager.daily_data["history"].has(daily_context["day"])
		_session_fingerprint = str(daily_context["signature"]) if _session_enabled else ""
	back_button.text = "Back"
	_sync_mode_ui()
	UI_STYLE.apply_theme(self)
	target_tray.refresh_mode_contrast()
	if is_instance_valid(SettingsManager.audio_manager):
		SettingsManager.audio_manager.level_started()

	#print("Level loaded: ", current_level["name"])
	#print("Scene dimensions: ", scene_size)
	#print("Total targets: ", total_targets)
	#print("Level session: ", level_session_id)
	#print("Active target nodes: ", target_layer.get_child_count())
	#print("Target references: ", target_objects.size())
	#print("Found objects: ", found_objects.size())

	return true


func _load_decorations() -> void:
	var layers := DECORATIONS.build(current_level)
	for row in layers["background"]:
		decoration_background.add_child(DECORATIONS.create_sprite(row))
	for row in layers["foreground"]:
		decoration_foreground.add_child(DECORATIONS.create_sprite(row))
	var samples := {}
	var target_cache := {}
	if not layers["foreground"].is_empty():
		for t in current_level["targets"]:
			samples[t["id"]] = DECORATIONS.visibility(t, DECORATIONS.runtime_slot(t), scene_size, layers["foreground"], target_cache)
	target_input_controller.configure_occlusion(scene_content, layers["foreground"], samples)


func _clear_decorations() -> void:
	target_input_controller.configure_occlusion(null, [], {})
	for layer in [decoration_background, decoration_foreground]:
		if is_instance_valid(layer):
			for child in layer.get_children():
				layer.remove_child(child)
				child.queue_free()


func create_target(data: Dictionary) -> void:
	var target = TARGET_OBJECT_SCENE.instantiate()

	target.configure(data)
	target.scale = Vector2.ONE * float(data.get("_placement_scale", 1.0))
	target.rotation_degrees = float(data.get("_placement_rotation", data.get("rotation_degrees", 0.0)))
	target.set_reduced_motion(SettingsManager.enabled("reduced_motion"))

	var normalized_position := Vector2(
		float(data["position"]["x"]),
		float(data["position"]["y"])
	)

	target.position = normalized_position * scene_size

	target.object_found.connect(_on_object_found)

	target_objects[target.object_id] = target

	target_layer.add_child(target)


func _fit_scene() -> void:
	scene_zoom.fit(scene_size)


# Compact controls above the target tray, never floating over hidden objects.
func _configure_zoom_controls() -> void:
	zoom_bar = HBoxContainer.new()
	zoom_bar.name = "ZoomBar"
	zoom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	zoom_bar.add_theme_constant_override("separation", 12)
	zoom_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var layout := $MainLayout
	layout.add_child(zoom_bar)
	layout.move_child(zoom_bar, target_tray.get_index())
	zoom_out_button = _create_zoom_button("−", "Zoom out")
	zoom_reset_button = _create_zoom_button("100%", "Reset zoom")
	zoom_in_button = _create_zoom_button("+", "Zoom in")
	zoom_out_button.pressed.connect(func(): _zoom_from_center(false))
	zoom_in_button.pressed.connect(func(): _zoom_from_center(true))
	zoom_reset_button.pressed.connect(func():
		if _can_use_zoom():
			target_input_controller.cancel_gesture()
			scene_zoom.reset_zoom()
	)
	scene_zoom.view_changed.connect(_on_zoom_view_changed)
	_refresh_zoom_controls()


func _create_zoom_button(text: String, description: String) -> Button:
	var button := Button.new()
	button.text = text
	button.accessibility_name = description
	button.tooltip_text = description
	button.custom_minimum_size = Vector2(104, 88)
	button.add_theme_font_size_override("font_size", 34)
	UI_STYLE.apply_secondary_button(button)
	for style_name in ["normal", "hover", "pressed", "disabled"]:
		var style := button.get_theme_stylebox(style_name).duplicate() as StyleBoxFlat
		style.content_margin_left = 16
		style.content_margin_right = 16
		style.content_margin_top = 8
		style.content_margin_bottom = 8
		button.add_theme_stylebox_override(style_name, style)
	zoom_bar.add_child(button)
	return button


func _can_use_zoom() -> bool:
	return scene_zoom.enabled() and not current_level.is_empty() and target_input_controller.input_enabled and (
		not _exit_pending and not exit_confirmation.visible and not error_overlay.visible and not is_level_completed
	)


func _zoom_from_center(increase: bool) -> void:
	if not _can_use_zoom():
		return
	target_input_controller.cancel_gesture()
	var anchor: Vector2 = scene_zoom.center_in_viewport()
	var factor: float = scene_zoom.zoom_step()
	scene_zoom.zoom_by(factor if increase else 1.0 / factor, anchor, anchor)


func _on_zoom_view_changed() -> void:
	# The visible artwork changed, so an old tap marker must not linger.
	tap_feedback_controller.clear_feedback()
	_refresh_zoom_controls()
	if _session_enabled and not _restoring_session and not current_level.is_empty() and target_input_controller.input_enabled:
		_view_dirty = true
		_view_idle = 0.0


func _refresh_zoom_controls() -> void:
	if not is_instance_valid(zoom_bar):
		return
	zoom_bar.visible = scene_zoom.enabled() and bool(scene_zoom.config.get("scene_zoom_buttons_visible"))
	var active := _can_use_zoom()
	zoom_out_button.disabled = not active or scene_zoom.zoom_factor <= 1.0001
	zoom_in_button.disabled = not active or scene_zoom.zoom_factor >= scene_zoom.maximum_zoom() - 0.0001
	zoom_reset_button.disabled = not active or scene_zoom.zoom_factor <= 1.0001
	zoom_reset_button.text = "%d%%" % roundi(scene_zoom.zoom_factor * 100.0)


func _on_object_found(object_id: String) -> void:
	if not _lifecycle_active or _exit_pending or exit_confirmation.visible or is_level_completed or mode_failed or memory_remaining > 0:
		return

	if found_objects.has(object_id) or not target_objects.has(object_id):
		return

	if gameplay_mode == "sequential" and object_id != _next_target_id():
		return

	found_objects[object_id] = true
	SettingsManager.play_effect("found")
	hint_controller.notify_object_found(object_id)

	target_tray.mark_found(object_id, true)
	_sync_mode_ui()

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
	else:
		_checkpoint_session()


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

	if not TEXTURES.exists(background_path):
		push_error(
			"Background not found: " + background_path
		)
		return

	var texture := TEXTURES.full(background_path)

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



func _complete_level() -> void:

	if is_level_completed:
		return

	is_level_completed = true
	back_button.text = "Back"
	hint_controller.clear_hint()
	_refresh_hint_button()

	# Capture this completion's reward delta before asynchronous UI effects.
	# The session guard below prevents rewards appearing on a later replay.
	var rewards: Dictionary = {}
	var attempt := _terminal_statistics()
	if not daily_context.is_empty():
		rewards = ProgressManager.complete_daily(daily_context, {"elapsed": elapsed_seconds, "misses": misses, "hints": hint_controller.hints_used, "attempt": attempt})
	elif current_level.get("id") == LevelManager.get_current_level_id():
		rewards = ProgressManager.mark_completed_with_rewards(
			LevelManager.get_current_category_id(), LevelManager.get_current_level_id(), gameplay_mode, {"elapsed": elapsed_seconds, "misses": misses, "attempt": attempt}
		)

	completion_state = _determine_completion_state()

	target_input_controller.input_enabled = false
	_refresh_zoom_controls()

	var completed_session := level_session_id


	if is_category_completed():

		print(
			"Category completed: ",
			LevelManager.get_current_category_id()
		)

	await get_tree().create_timer(DISCOVERY.completion_delay(SettingsManager.enabled("reduced_motion"))).timeout

	if completed_session != level_session_id:
		return

	if not is_level_completed:
		return

	if error_overlay.visible:
		return

	tap_feedback_controller.clear_feedback()
	# A newly earned achievement or trophy uses the special reward cue instead
	# of layering it over the ordinary completion sound.
	var earned_reward: bool = not rewards.get("badges_earned", []).is_empty() or not rewards.get("worlds_earned", []).is_empty() or rewards.has("mode_badge") or not rewards.get("daily_badges", []).is_empty()
	SettingsManager.play_effect("reward" if earned_reward else "complete")

	if not daily_context.is_empty():
		completion_overlay.show_daily_completion(total_targets, daily_context["day"], MODES.time_text(elapsed_seconds), rewards)
		completion_overlay.show_personal_record(rewards)
		return

	if is_category_completed():

		var category: Dictionary = \
			LevelManager.get_current_category()

		var category_name: String = \
			str(category.get("name", "Adventure"))

		completion_overlay.show_category_completion(
			category_name,
			total_targets,
			rewards
		)

	else:

		completion_overlay.show_completion(
			total_targets,
			_mode_has_next(),
			rewards
		)

	if gameplay_mode != "classic":
		completion_overlay.show_mode_result(str(mode_rules["label"]), MODES.time_text(elapsed_seconds), misses)
	completion_overlay.show_personal_record(rewards)


func _on_replay_requested() -> void:
	if not _lifecycle_active:
		return

	print("Replay requested")
	if (is_level_completed or mode_failed) and not _flush_finished_attempt():
		completion_overlay.replay_button.disabled = false
		completion_overlay.next_level_button.disabled = not _mode_has_next() or mode_failed
		return
	if not daily_context.is_empty():
		if not ProgressManager.discard_daily_session(daily_context):
			completion_overlay.replay_button.disabled = false
			completion_overlay.status_label.text = "Couldn't save. Try again."
			return
		_load_selected_level(false, "classic")
		return

	if not ProgressManager.discard_session(str(current_level.get("id", "")), gameplay_mode):
		completion_overlay.replay_button.disabled = false
		completion_overlay.status_label.text = "Could not reset the saved game. Please try again."
		completion_overlay.status_label.show()
		return
	_load_selected_level(false, gameplay_mode)

func _load_selected_level(resume_saved: bool = true, requested_mode: String = "") -> bool:
	if not daily_context.is_empty():
		var daily_saved: Dictionary = ProgressManager.daily_session(daily_context) if resume_saved else {}
		if not _apply_validated_level(daily_context["level"], daily_saved, "classic"):
			_show_loading_error()
			return false
		_restore_saved_session(daily_saved)
		error_overlay.reset_overlay()
		return true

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

	if not load_level(level_path, level_id, resume_saved, requested_mode):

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

	_session_enabled = false
	# Reset gameplay state and invalidate callbacks.

	_reset_gameplay_state()

	# Remove level-specific nodes.

	_clear_target_objects()
	_clear_decorations()
	_clear_background()

	# Clear target tray.

	target_tray.clear_items()

	# Release level configuration.

	current_level = {}
	_source_level = {}
	session_layout = {}
	session_mode = "original"
	gameplay_mode = "classic"
	mode_rules = {}


func _reset_gameplay_state() -> void:
	_settle_discovery_effects()

	if is_instance_valid(break_reminder):
		break_reminder.dismiss()
	hint_controller.reset_session()
	tap_feedback_controller.clear_feedback()

	_reset_exit_controls()

	# Invalidate callbacks from the previous session.

	level_session_id += 1

	# Disable gameplay input.

	target_input_controller.input_enabled = false
	_refresh_zoom_controls()

	elapsed_seconds = 0.0
	misses = 0
	memory_remaining = 0.0
	mode_failed = false
	mode_status.hide()
	_checkpoint_age = 0.0
	_checkpoint_retry_pending = false
	_view_dirty = false
	_view_idle = 0.0
	_session_fingerprint = ""
	difficulty.clear()
	# Reset progress and scene view.

	scene_zoom.reset_zoom()
	found_objects.clear()
	total_targets = 0
	is_level_completed = false
	completion_state = CompletionState.IN_PROGRESS

	# Reset scene dimensions.

	scene_size = DEFAULT_SCENE_SIZE

	# Reset reusable UI.

	top_bar.configure("", 0, 0)

	completion_overlay.reset_overlay()
	
	error_overlay.reset_overlay()

	# Clear previous debug information.

	hitbox_debug_overlay.reset_debug_state()



func _show_loading_error() -> void:
	_settle_discovery_effects()

	if is_instance_valid(break_reminder):
		break_reminder.dismiss()
	tap_feedback_controller.clear_feedback()

	target_input_controller.input_enabled = false
	_refresh_zoom_controls()
	hint_controller.clear_hint()
	_refresh_hint_button()

	completion_overlay.reset_overlay()

	back_button.text = "Back"
	error_overlay.show_error()


func _on_retry_requested() -> void:
	if _lifecycle_active:
		_load_selected_level()


func switch_level(
	category_id: String,
	level_id: String,
	requested_mode: String = ""
) -> bool:

	if not daily_context.is_empty():
		return false
	var previous_category_id: String = \
		LevelManager.get_current_category_id()

	var previous_level_id: String = \
		LevelManager.get_current_level_id()

	_checkpoint_session()
	if not LevelManager.select_level(
		category_id,
		level_id
	):
		push_error(
			"Unable to select level: "
			+ category_id
			+ " / "
			+ level_id
		)
		return false

	var level_path: String = \
		LevelManager.get_current_level_path()

	if not load_level(level_path, level_id, true, requested_mode):

		# Restore the previous selection.

		if not previous_category_id.is_empty() \
			and not previous_level_id.is_empty():

			if not LevelManager.select_level(
				previous_category_id,
				previous_level_id
			):
				push_error(
					"Unable to restore previous level selection"
				)

		return false

	print(
		"Level switched successfully: ",
		category_id,
		" / ",
		level_id
	)

	return true



func _on_next_level_requested() -> void:
	if not _lifecycle_active:
		return

	if not is_level_completed or mode_failed or not _mode_has_next():
		return

	if not completion_overlay.visible:
		return

	if error_overlay.visible:
		return

	if not _flush_finished_attempt():
		completion_overlay.next_level_button.disabled = false
		completion_overlay.replay_button.disabled = false
		return
	var category_id: String = \
		LevelManager.get_current_category_id()

	var next_level: Dictionary = \
		LevelManager.get_next_level()

	if next_level.is_empty():

		completion_overlay.show_completion(
			total_targets,
			false
		)

		return

	if next_level.get("remote_content", false) and str(next_level.get("path", "")).is_empty():
		_open_worlds()
		return

	var next_level_id: String = \
		str(next_level.get("id", ""))

	if next_level_id.is_empty():

		push_error("Next level ID is empty")

		completion_overlay.show_transition_error(
			false
		)

		return

	print(
		"Next Level requested: ",
		category_id,
		" / ",
		next_level_id
	)

	if not switch_level(
		category_id,
		next_level_id,
		gameplay_mode
	):

		push_error(
			"Unable to transition to next level"
		)

		completion_overlay.show_transition_error(
			LevelManager.has_next_level()
		)


func _determine_completion_state() -> CompletionState:
	if not daily_context.is_empty():
		return CompletionState.LEVEL_COMPLETED

	# A previously completed world must not suppress Next Level on replay.
	if (bool(mode_rules.get("campaign_credit", true)) and current_level.get("id") == LevelManager.get_current_level_id()
		and LevelManager.is_last_level_in_category()
		and ProgressManager.mode_completed_count(LevelManager.get_current_category_id(), gameplay_mode) == LevelManager.get_level_count(LevelManager.get_current_category_id(), true)):
		return CompletionState.CATEGORY_COMPLETED

	return CompletionState.LEVEL_COMPLETED


func is_category_completed() -> bool:

	return completion_state == \
		CompletionState.CATEGORY_COMPLETED


func get_completion_state() -> CompletionState:

	return completion_state


# --------------------------------------------------
# GAMEPLAY BACK NAVIGATION
# --------------------------------------------------

func _configure_exit_controls() -> void:
	UI_STYLE.apply_secondary_button(back_button)
	var popup_content := exit_title.get_parent() as VBoxContainer
	var header := HBoxContainer.new()
	header.name = "PopupHeader"
	header.add_theme_constant_override("separation", 12)
	popup_content.add_child(header)
	popup_content.move_child(header, 0)
	exit_title.reparent(header)
	exit_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exit_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	exit_stay_button.reparent(header)
	exit_stay_button.custom_minimum_size = Vector2(84, 84)
	exit_stay_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	exit_stay_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	exit_stay_button.add_theme_font_size_override("font_size", 48)
	exit_stay_button.text = "×"
	exit_stay_button.tooltip_text = "Close — keep playing"
	exit_stay_button.accessibility_name = "Close popup and keep playing"
	UI_STYLE.apply_secondary_button(exit_stay_button)
	UI_STYLE.apply_secondary_button(exit_leave_button)
	exit_title.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	exit_message.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	back_button.pressed.connect(_on_back_pressed)
	exit_stay_button.pressed.connect(_on_exit_stay_pressed)
	exit_leave_button.pressed.connect(_on_exit_leave_pressed)
	restart_button = Button.new()
	restart_button.name = "RestartButton"
	restart_button.text = "Restart level"
	restart_button.custom_minimum_size.y = 96
	restart_button.add_theme_font_size_override("font_size", 32)
	UI_STYLE.apply_secondary_button(restart_button)
	popup_content.add_child(restart_button)
	restart_button.pressed.connect(_request_restart)
	_reset_exit_controls()


func _reset_exit_controls() -> void:
	_exit_pending = false
	_restart_confirming = false
	_exit_input_was_enabled = false
	if is_instance_valid(restart_button):
		restart_button.hide()
	back_button.disabled = false
	exit_stay_button.disabled = false
	exit_leave_button.disabled = false
	exit_confirmation.hide()


func _settle_discovery_effects() -> void:
	if is_instance_valid(target_tray):
		target_tray.settle_discovery()
	for target in target_objects.values():
		if is_instance_valid(target):
			target.settle_discovery()


func _on_back_pressed() -> void:
	if not _lifecycle_active or _exit_pending or exit_confirmation.visible or NavigationManager.is_navigating():
		return

	_settle_discovery_effects()
	_exit_input_was_enabled = target_input_controller.input_enabled
	target_input_controller.input_enabled = false
	_refresh_zoom_controls()
	tap_feedback_controller.clear_feedback()
	hint_controller.clear_hint()
	_refresh_hint_button()

	# The existing top-left button doubles as Pause during an active level.
	if not is_level_completed and not mode_failed and not error_overlay.visible and not current_level.is_empty() and (_session_enabled or not found_objects.is_empty() or hint_controller.hints_used > 0):
		_checkpoint_session()
		_show_pause_menu()
		return

	_leave_game()


func _on_exit_stay_pressed() -> void:
	if not _lifecycle_active or _exit_pending or not exit_confirmation.visible:
		return

	if _restart_confirming:
		_show_pause_menu()
		return
	exit_confirmation.hide()
	restart_button.hide()
	back_button.disabled = false
	target_input_controller.input_enabled = (
		_exit_input_was_enabled
		and not is_level_completed
		and not error_overlay.visible
		and not current_level.is_empty()
	)
	_exit_input_was_enabled = false
	_refresh_hint_button()
	_refresh_zoom_controls()
	back_button.grab_focus()


func _on_exit_leave_pressed() -> void:
	if not _lifecycle_active or _exit_pending or NavigationManager.is_navigating() or not exit_confirmation.visible:
		return

	if _restart_confirming:
		_confirm_restart()
		return
	if _session_enabled and not _checkpoint_session(true):
		exit_title.text = "Couldn't save"
		exit_message.text = "Your progress is still here. Try again or resume."
		return
	_leave_game()


func _leave_game() -> void:
	if not _lifecycle_active or _exit_pending or NavigationManager.is_navigating():
		return
	if (is_level_completed or mode_failed or not daily_context.is_empty()) and not _flush_finished_attempt():
		return
	if mode_failed and _session_enabled and not ProgressManager.discard_session(str(current_level.get("id", "")), gameplay_mode):
		completion_overlay.status_label.text = "Could not clear saved progress. Please try again."
		return

	_exit_pending = true
	hint_controller.clear_hint()
	_refresh_hint_button()
	back_button.disabled = true
	exit_stay_button.disabled = true
	exit_leave_button.disabled = true
	restart_button.disabled = true
	target_input_controller.input_enabled = false
	_refresh_zoom_controls()

	var accepted: bool = false
	if NavigationManager.can_go_back():
		accepted = NavigationManager.go_back()
	else:
		accepted = NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)

	if accepted:
		# The current scene is released by SceneTree; don't reset gameplay early.
		return

	# Keep the current session and allow the player to retry or stay.
	_exit_pending = false
	back_button.disabled = false
	exit_stay_button.disabled = false
	exit_leave_button.disabled = false
	restart_button.disabled = false
	exit_title.text = "Couldn't go back"
	exit_message.text = "Please try again."
	exit_stay_button.text = "×"
	exit_leave_button.text = "Try Again"
	exit_confirmation.show()
	exit_stay_button.grab_focus()


# Only resolved gameplay taps reach this handler. The last successful
# tap still receives feedback even when completion has disabled input.
func _on_tap_feedback_processed(viewport_position: Vector2, selected_id: String) -> void:
	if not _lifecycle_active or _exit_pending or exit_confirmation.visible or error_overlay.visible:
		return
	if is_level_completed and selected_id.is_empty():
		return
	if selected_id.is_empty():
		if mode_failed or memory_remaining > 0 or not target_input_controller.input_enabled:
			return
		SettingsManager.play_effect("miss")
		misses += 1
		if int(mode_rules.get("time_limit_seconds", 0)) > 0:
			elapsed_seconds += float(mode_rules.get("miss_penalty_seconds", 0))
		_refresh_mode_status()
		if _check_mode_failure():
			return
		if gameplay_mode != "classic" or int(mode_rules.get("time_limit_seconds", 0)) > 0 or int(mode_rules.get("miss_limit", 0)) > 0:
			_checkpoint_session()
	if SettingsManager.enabled("tap_feedback"):
		tap_feedback_controller.show_feedback(viewport_position, not selected_id.is_empty())

func _apply_player_preferences() -> void:
	target_input_controller.adaptive_touch_enabled = SettingsManager.enabled("adaptive_touch")
	var reduce: bool = SettingsManager.enabled("reduced_motion")
	var clearer: bool = SettingsManager.enabled("clearer_clues")
	tap_feedback_controller.apply_comfort(reduce, SettingsManager.enabled("miss_feedback"))
	hint_controller.apply_comfort(reduce, clearer)
	completion_overlay.set_reduced_motion(reduce)
	var profile := PRESENTATION.profile(SettingsManager.interface_size, int(COMFORT_CONFIG.get("large_clue_icon_size")), int(COMFORT_CONFIG.get("large_clue_font_size")))
	top_bar.apply_presentation(profile)
	back_button.add_theme_font_size_override("font_size", profile["back"])
	mode_status.add_theme_font_size_override("font_size", profile["status"])
	hint_button.add_theme_font_size_override("font_size", profile["subtitle"])
	target_tray.set_reduced_motion(reduce)
	target_tray.apply_comfort(SettingsManager.enabled("large_clues"), clearer, int(profile["icon"]), int(profile["clue_font"]))
	_queue_compact_layout()
	for target in target_objects.values():
		if is_instance_valid(target):
			target.set_reduced_motion(reduce)
	# Tint only the game artwork; UI, hitboxes and cues are unchanged.
	var tint: Color = COMFORT_CONFIG.get("soft_scene_tint")
	tint.a = 1.0
	scene_content.modulate = tint if SettingsManager.enabled("soft_scene") else Color.WHITE
	if not SettingsManager.enabled("tap_feedback"):
		tap_feedback_controller.clear_feedback()
	if is_instance_valid(break_reminder):
		var enabled: bool = SettingsManager.enabled("break_reminders")
		break_reminder.configure(enabled, clampi(int(COMFORT_CONFIG.get("break_reminder_minutes")), 1, 60) * 60.0)
		set_process(true)
	UI_STYLE.apply_theme(self)
	target_tray.refresh_mode_contrast()


func _build_break_reminder() -> void:
	break_reminder = COMFORT_REMINDER.new()
	break_reminder.name = "ComfortReminder"
	var layout := $MainLayout
	layout.add_child(break_reminder)
	layout.move_child(break_reminder, play_area.get_index())


func _process(delta: float) -> void:
	if not is_instance_valid(break_reminder):
		return
	if _skip_resume_tick:
		# The first engine frame after an interruption can contain a large
		# delta. Neither countdown nor search time may include that gap.
		_skip_resume_tick = false
		return
	var available: bool = _lifecycle_active and not mode_failed and (
		not current_level.is_empty() and not _exit_pending and not is_level_completed
		and not exit_confirmation.visible and not completion_overlay.visible
		and not error_overlay.visible and not NavigationManager.is_navigating()
	)
	var memorizing := available and memory_remaining > 0.0
	var active := available and target_input_controller.input_enabled
	break_reminder.advance(delta, active or memorizing, target_input_controller.is_gesture_active())
	if memorizing:
		memory_remaining = maxf(0.0, memory_remaining - maxf(delta, 0.0))
		_refresh_mode_status()
		if memory_remaining <= 0:
			target_input_controller.input_enabled = true
			_sync_mode_ui()
			_checkpoint_session()
	if active:
		elapsed_seconds += maxf(delta, 0.0)
		_refresh_mode_status()
		if _check_mode_failure():
			return
	if (active or memorizing) and _session_enabled:
		_checkpoint_age += maxf(delta, 0.0)
		if _view_dirty:
			_view_idle += maxf(delta, 0.0)
		var interval := clampf(float(COMFORT_CONFIG.get("session_checkpoint_seconds")), 2.0, 60.0)
		if _checkpoint_retry_pending:
			interval = minf(interval, clampf(float(LIFECYCLE_CONFIG.get("save_retry_seconds")), 1.0, 30.0))
		if (_view_dirty and not _checkpoint_retry_pending and _view_idle >= 0.5 and not target_input_controller.is_gesture_active()) or _checkpoint_age >= interval:
			_checkpoint_session(false, true)


func _on_lifecycle_activity_changed(value: bool) -> void:
	if _lifecycle_active == value:
		return
	_lifecycle_active = value
	target_input_controller.lifecycle_blocked = not value
	if not value:
		_settle_discovery_effects()
		tap_feedback_controller.clear_feedback()
		hint_controller.clear_hint()
		target_input_controller.cancel_gesture()
	else:
		_skip_resume_tick = true
	_sync_mode_ui()


func checkpoint_for_lifecycle() -> bool:
	# Include elapsed-only attempts and misses, but do not invent a fresh
	# session for a level that never started. Existing disk-save policy wins.
	return _checkpoint_session(false, true)


func _input(_event: InputEvent) -> void:
	if not _lifecycle_active:
		get_viewport().set_input_as_handled()


# --------------------------------------------------
# OPTIONAL PER-LEVEL HINTS
# --------------------------------------------------

func _configure_hint_button() -> void:
	# The warm amber circle has the same readable palette in light and dark themes.
	hint_button.set_meta("_ce_fixed_palette", true)
	hint_button.icon = preload("res://assets/ui/icons/hint_bulb_round.svg")
	hint_button.custom_minimum_size = Vector2(144, 144)
	hint_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	hint_button.expand_icon = true
	hint_button.add_theme_constant_override("icon_max_width", 66)
	hint_button.add_theme_constant_override("h_separation", 2)
	var palette := {"normal": Color("#F4DFAA"), "hover": Color("#F9EAC4"), "pressed": Color("#E9C77D"), "disabled": Color("#D8D0BC")}
	for state in palette:
		var style := UI_STYLE.create_button_style(palette[state], Color("#B99A55"), 72)
		style.set_content_margin_all(8)
		hint_button.add_theme_stylebox_override(state, style)
	var focus := UI_STYLE.create_focus_style()
	focus.set_corner_radius_all(72)
	hint_button.add_theme_stylebox_override("focus", focus)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		hint_button.add_theme_color_override(state, Color("#493516"))
	hint_button.add_theme_color_override("font_disabled_color", Color("#706553"))
	hint_button.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 0.6))


func _can_use_hint() -> bool:
	return (
		not current_level.is_empty()
		and not is_level_completed
		and not _exit_pending
		and not exit_confirmation.visible
		and not error_overlay.visible
		and not completion_overlay.visible
		and target_input_controller.input_enabled
		and not NavigationManager.is_navigating()
	)


func _refresh_hint_button() -> void:
	hint_button.visible = hint_controller.feature_enabled()
	var remaining: int = hint_controller.remaining_hints()
	hint_button.text = str(remaining)
	hint_button.tooltip_text = "Hint: %d remaining" % remaining
	hint_button.accessibility_name = hint_button.tooltip_text
	hint_button.disabled = not _can_use_hint() or not hint_controller.can_request_hint()


func _on_hint_pressed() -> void:
	if not _can_use_hint():
		return
	var options: Dictionary = target_objects
	if gameplay_mode == "sequential":
		var id := _next_target_id()
		options = {id: target_objects[id]} if target_objects.has(id) else {}
	var requested: bool = hint_controller.request_hint(options, found_objects)
	if requested:
		SettingsManager.play_effect("hint")
	if requested and scene_zoom.zoom_factor > 1.0:
		# A hint can select an object outside the current zoomed viewport.
		# Recenter if needed without spending another hint or changing zoom.
		var target = target_objects.get(hint_controller.active_target_id)
		if is_instance_valid(target):
			var center: Vector2 = target.get_global_transform_with_canvas().origin
			var bounds: Rect2 = hint_controller.get_highlight_bounds()
			if not Rect2(Vector2.ZERO, play_area.size).encloses(bounds):
				scene_zoom.pan(center, scene_zoom.center_in_viewport())
	if requested:
		_checkpoint_session()
	_refresh_hint_button()


func _on_hint_navigation_changed(_previous: String, _current: String) -> void:
	_refresh_hint_button.call_deferred()

	
func _uses_player_difficulty() -> bool:
	return true

func _supports_sessions() -> bool:
	return bool(COMFORT_CONFIG.unfinished_sessions_enabled)


func _checkpoint_session(force: bool = false, capture_elapsed: bool = false) -> bool:
	if not _session_enabled or _restoring_session or current_level.is_empty() or is_level_completed or mode_failed or error_overlay.visible:
		return true
	# Avoid creating an unfinished session for a level merely opened and
	# immediately abandoned. Explicit Save & exit can save even a fresh level.
	if daily_context.is_empty() and gameplay_mode == "classic" and int(mode_rules.get("time_limit_seconds", 0)) == 0 and int(mode_rules.get("miss_limit", 0)) == 0 and not force and (not capture_elapsed or elapsed_seconds <= 0.0) and misses == 0 and found_objects.is_empty() and hint_controller.hints_used == 0 and scene_zoom.zoom_factor <= 1.0001 and not ProgressManager.unfinished.has(current_level["id"]):
		_checkpoint_age = 0.0
		_view_dirty = false
		return true
	var view: Dictionary = scene_zoom.snapshot_view()
	var row := {"mode": session_mode, "gameplay_mode": gameplay_mode, "level_id": str(current_level["id"]), "misses": misses, "memory_remaining": memory_remaining, "layout": session_layout.duplicate(), "fingerprint": _session_fingerprint, "found": found_objects.keys(),
		"hinted": hint_controller.hinted_ids(), "hints_used": hint_controller.hints_used,
		"elapsed": elapsed_seconds, "zoom": view["zoom"], "center": view["center"],
		"updated": Time.get_unix_time_from_system()}
	var ok: bool = ProgressManager.record_daily_session(daily_context, row) if not daily_context.is_empty() else ProgressManager.record_session(_source_level, row)
	if force and ok:
		ok = ProgressManager.flush_progress()
	_checkpoint_age = 0.0
	_checkpoint_retry_pending = not ok
	_view_idle = 0.0
	_view_dirty = false
	return ok


func _restore_saved_session(row: Dictionary = {}) -> void:
	if not _session_enabled:
		return
	if row.is_empty():
		row = ProgressManager.daily_session(daily_context) if not daily_context.is_empty() else ProgressManager.session_for(_source_level, gameplay_mode)
	if row.is_empty():
		return
	_restoring_session = true
	for id in row["found"]:
		target_objects[id].restore_found()
		found_objects[id] = true
		target_tray.mark_found(id)
	top_bar.update_progress(found_objects.size())
	hint_controller.restore_budget(int(row["hints_used"]), row["hinted"])
	elapsed_seconds = float(row["elapsed"])
	misses = int(row.get("misses", 0))
	memory_remaining = float(row.get("memory_remaining", 0))
	target_input_controller.input_enabled = memory_remaining <= 0
	_sync_mode_ui()
	scene_zoom.restore_view(float(row["zoom"]), row["center"])
	_restoring_session = false
	_view_dirty = false
	_checkpoint_age = 0.0
	_refresh_hint_button()
	_refresh_zoom_controls()


func _show_pause_menu() -> void:
	_restart_confirming = false
	exit_title.text = "Game paused"
	var summary := "%d/%d objects found · %d hints left" % [found_objects.size(), total_targets, hint_controller.remaining_hints()]
	var save_notice := "Your discoveries and remaining hints will be saved." if bool(COMFORT_CONFIG.persistent_progress_enabled) else "Your progress is kept until you close the game."
	exit_message.text = summary + "\n" + save_notice if _session_enabled else "You will start this level again."
	back_button.disabled = true
	exit_stay_button.text = "×"
	exit_leave_button.text = "Save & exit" if _session_enabled else "Leave"
	restart_button.visible = _session_enabled
	restart_button.disabled = false
	exit_confirmation.show()
	exit_stay_button.grab_focus()


func _request_restart() -> void:
	if not _lifecycle_active or not exit_confirmation.visible or _exit_pending or not _session_enabled:
		return
	_restart_confirming = true
	exit_title.text = "Restart this level?"
	exit_message.text = "Your unfinished discoveries and used hints will be reset."
	exit_stay_button.text = "×"
	exit_leave_button.text = "Restart"
	restart_button.hide()
	exit_stay_button.grab_focus()


func _confirm_restart() -> void:
	if not daily_context.is_empty():
		if not ProgressManager.discard_daily_session(daily_context):
			exit_message.text = "Couldn't clear the saved challenge. Cancel or try again."
			return
		_load_selected_level(false, "classic")
		return
	# Validate first. Do not discard recoverable progress if loading fails.
	var path: String = LevelManager.get_current_level_path()
	var id := str(current_level.get("id", ""))
	var data := LEVEL_LOADER.load_level(path, id)
	if data.is_empty():
		exit_message.text = "Couldn't reload this level. Cancel to return."
		return
	if not ProgressManager.discard_session(id, gameplay_mode):
		exit_message.text = "Couldn't clear the saved session. Cancel or try again."
		return
	_apply_validated_level(data, {}, gameplay_mode)


func _unhandled_key_input(event: InputEvent) -> void:
	if not _supports_sessions() or not event.is_action_pressed("ui_cancel") or event.is_echo():
		return
	handle_system_back()
	get_viewport().set_input_as_handled()


func _resolve_gameplay_mode(requested: String = "") -> String:
	if not daily_context.is_empty() or not _uses_player_difficulty():
		return "classic"
	return MODES.selected(SettingsManager.gameplay_mode if requested.is_empty() else requested)

func _next_target_id() -> String:
	for target in current_level.get("targets", []):
		if not found_objects.has(target["id"]):
			return str(target["id"])
	return ""

func _sync_mode_ui() -> void:
	var next := _next_target_id() if gameplay_mode == "sequential" else ""
	var memorizing := memory_remaining > 0.0
	target_input_controller.allowed_target_id = next
	if memorizing:
		target_input_controller.input_enabled = false
	for id in target_objects:
		target_objects[id].discovery_enabled = _lifecycle_active and not memorizing and not mode_failed and (gameplay_mode != "sequential" or next == id)
	target_tray.update_mode_clues(next, memorizing)
	_refresh_mode_status()
	_refresh_hint_button()
	_refresh_zoom_controls()

func _refresh_mode_status() -> void:
	if not is_instance_valid(mode_status) or mode_rules.is_empty():
		return
	var limit: int = mode_rules["time_limit_seconds"]
	var miss_limit: int = mode_rules["miss_limit"]
	mode_status.visible = daily_context.is_empty() and (gameplay_mode != "classic" or limit > 0 or miss_limit > 0)
	if not mode_status.visible:
		return
	var parts: PackedStringArray = [str(mode_rules["label"])]
	if limit > 0:
		parts.append(MODES.time_text(float(limit) - elapsed_seconds))
	if miss_limit > 0:
		parts.append("%d mistakes left" % maxi(0, miss_limit - misses))
	if memory_remaining > 0:
		parts.append("Memorize the clues · %ds" % ceili(memory_remaining))
	elif gameplay_mode == "memory":
		parts.append("Find the remembered objects")
	elif gameplay_mode == "sequential":
		parts.append("Find the next clue")
	var value := "  ·  ".join(parts)
	if mode_status.text != value:
		mode_status.text = value

func _check_mode_failure() -> bool:
	if mode_failed or is_level_completed or mode_rules.is_empty():
		return mode_failed
	var limit: int = mode_rules["time_limit_seconds"]
	var miss_limit: int = mode_rules["miss_limit"]
	if limit > 0 and elapsed_seconds >= limit:
		_fail_mode("Time's up!")
	elif miss_limit > 0 and misses >= miss_limit:
		_fail_mode("Try again!")
	return mode_failed

func _fail_mode(message: String) -> void:
	if mode_failed or is_level_completed or current_level.is_empty():
		return
	mode_failed = true
	_settle_discovery_effects()
	target_input_controller.input_enabled = false
	target_input_controller.cancel_gesture()
	hint_controller.clear_hint()
	tap_feedback_controller.clear_feedback()
	back_button.text = "Back"
	_sync_mode_ui()
	var saved := true
	if current_level.get("id") == LevelManager.get_current_level_id() and _uses_player_difficulty() and daily_context.is_empty():
		saved = ProgressManager.record_failed_attempt(LevelManager.get_current_category_id(), str(current_level["id"]), gameplay_mode, {"attempt": _terminal_statistics()}, _session_enabled)
	elif _session_enabled:
		saved = ProgressManager.discard_session(str(current_level.get("id", "")), gameplay_mode)
	completion_overlay.show_mode_failure(message, found_objects.size(), total_targets, saved)

func _mode_has_next() -> bool:
	if not daily_context.is_empty():
		return false
	if not LevelManager.has_next_level():
		return false
	if bool(mode_rules.get("campaign_credit", true)):
		return true
	return ProgressManager.is_unlocked(LevelManager.get_current_category_id(), str(LevelManager.get_next_level().get("id", "")))


# Fit the gameplay group tightly around the artwork. Spare height is outside
# the group rather than blank strips between the picture, HUD and clues.
func _configure_compact_game_layout() -> void:
	var layout := $MainLayout as VBoxContainer
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_theme_constant_override("separation", 6)
	play_area.size_flags_vertical = Control.SIZE_FILL
	resized.connect(_queue_compact_layout)
	layout.child_entered_tree.connect(_watch_game_layout_child)
	for child in layout.get_children():
		_watch_game_layout_child(child)
	_queue_compact_layout()

func _watch_game_layout_child(child: Node) -> void:
	if child is Control and child != play_area:
		if not child.minimum_size_changed.is_connected(_queue_compact_layout):
			child.minimum_size_changed.connect(_queue_compact_layout)
			child.visibility_changed.connect(_queue_compact_layout)
		_queue_compact_layout()

func _queue_compact_layout() -> void:
	if _layout_update_pending or not is_inside_tree():
		return
	_layout_update_pending = true
	_update_compact_layout.call_deferred()

func _update_compact_layout() -> void:
	_layout_update_pending = false
	if not is_instance_valid(play_area):
		return
	var layout := $MainLayout as VBoxContainer
	var padding := SAFE_LAYOUT.insets(self, GAME_INSETS)
	var available := Vector2(maxf(1, size.x - padding.x - padding.z), maxf(1, size.y - padding.y - padding.w))
	var reserved := 0.0
	var visible_count := 0
	for child in layout.get_children():
		if child is Control and child.visible:
			visible_count += 1
			if child != play_area:
				reserved += child.get_combined_minimum_size().y
	reserved += maxi(visible_count - 1, 0) * layout.get_theme_constant("separation")
	var desired := available.x * scene_size.y / maxf(scene_size.x, 1.0)
	var height := maxf(1.0, minf(desired, available.y - reserved))
	if not is_equal_approx(play_area.custom_minimum_size.y, height):
		play_area.custom_minimum_size.y = height
	SAFE_LAYOUT.apply(self, layout, GAME_INSETS)
	_fit_scene.call_deferred()

func _open_worlds() -> void:
	if not _lifecycle_active or not is_level_completed or _exit_pending or NavigationManager.is_navigating():
		return
	if not _flush_finished_attempt():
		return
	_exit_pending = true
	if not NavigationManager.navigate_to_root(NavigationManager.SCREEN_CATEGORIES):
		_exit_pending = false
		completion_overlay.status_label.text = "Couldn't open Explore Worlds. Try again."
		completion_overlay.status_label.show()

func handle_system_back() -> void:
	if exit_confirmation.visible:
		_on_exit_stay_pressed()
	else:
		_on_back_pressed()


func _flush_finished_attempt() -> bool:
	if ProgressManager.flush_progress():
		return true
	completion_overlay.status_label.text = "Couldn't save your progress. Please try again."
	completion_overlay.status_label.show()
	return false


func _terminal_statistics() -> Dictionary:
	if not STATS.CONFIG.get("enabled") or not _uses_player_difficulty() or _source_level.is_empty():
		return {}
	var daily := not daily_context.is_empty()
	var rules := mode_rules.duplicate(true)
	for field in ["label", "description", "enabled", "achievement_goal", "campaign_credit"]:
		rules.erase(field)
	var effective := difficulty.duplicate(true)
	effective.erase("label")
	# Randomized layouts share records only within the same authored puzzle
	# pool and effective rules. Daily challenges use their fixed-day signature.
	var signature := str(daily_context["signature"]) if daily else JSON.stringify([_source_level, rules, effective, hint_controller.hint_limit, hint_controller.feature_enabled()], "", true, true).sha256_text()
	var penalty := float(mode_rules.get("miss_penalty_seconds", 0)) if int(mode_rules.get("time_limit_seconds", 0)) > 0 else 0.0
	return {"mode": "daily" if daily else gameplay_mode, "level_id": str(daily_context.get("level_id", current_level.get("id", ""))), "name": str(current_level.get("name", "Adventure")).left(256),
		"day": str(daily_context.get("day", "")), "difficulty": str(difficulty.get("label", session_mode.capitalize())).left(100), "signature": signature, "targets": total_targets,
		"found": found_objects.size(), "misses": misses, "hints": hint_controller.hints_used, "elapsed": elapsed_seconds, "search_seconds": maxf(0.0, elapsed_seconds - misses * penalty)}
