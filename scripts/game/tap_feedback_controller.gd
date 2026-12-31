extends Node2D

const DEFAULT_CONFIG = preload("res://resources/game_config.tres")
@export var config: Resource = DEFAULT_CONFIG

var reduced_motion: bool = false
var miss_feedback_enabled: bool = true

var _active: bool = false
var _elapsed: float = 0.0
var _center: Vector2 = Vector2.ZERO
var _correct: bool = false


func _ready() -> void:
	set_process(_active)


func show_feedback(viewport_position: Vector2, correct: bool) -> void:
	# At most one indicator, even when a player taps repeatedly.
	clear_feedback()
	if not _enabled(correct) or _total_duration() <= 0.0:
		return

	_center = get_global_transform_with_canvas().affine_inverse() * viewport_position
	_correct = correct
	_elapsed = 0.0
	_active = true
	set_process(true)
	queue_redraw()


func clear_feedback() -> void:
	_active = false
	set_process(false)
	queue_redraw()


func is_feedback_active() -> bool:
	return _active and _enabled(_correct)


func apply_comfort(reduce: bool, show_misses: bool) -> void:
	if reduced_motion != reduce or miss_feedback_enabled != show_misses:
		clear_feedback()
	reduced_motion = reduce
	miss_feedback_enabled = show_misses


func _enabled(correct: bool) -> bool:
	return (correct or miss_feedback_enabled) and config != null and config.tap_feedback_enabled and (
		config.correct_feedback_enabled if correct else config.incorrect_feedback_enabled
	)


func _total_duration() -> float:
	if config == null:
		return 0.0
	return maxf(config.expansion_duration, 0.0) + maxf(config.hold_duration, 0.0) + maxf(config.fade_duration, 0.0)


func _process(delta: float) -> void:
	if not _active or not _enabled(_correct):
		clear_feedback()
		return
	_elapsed += delta
	if _elapsed >= _total_duration():
		clear_feedback()
		return
	queue_redraw()


func _current_radius() -> float:
	if reduced_motion:
		return maxf(config.maximum_radius, 0.0)
	var expand_time: float = maxf(config.expansion_duration, 0.0)
	var maximum: float = maxf(config.maximum_radius, 0.0)
	var initial: float = clampf(config.initial_radius, 0.0, maximum)
	var progress: float = 1.0 if expand_time == 0.0 else clampf(_elapsed / expand_time, 0.0, 1.0)
	return lerpf(initial, maximum, sin(progress * PI / 2.0))


func _current_alpha() -> float:
	if reduced_motion:
		return 1.0
	var fade_start: float = maxf(config.expansion_duration, 0.0) + maxf(config.hold_duration, 0.0)
	var fade_time: float = maxf(config.fade_duration, 0.0)
	if _elapsed <= fade_start:
		return 1.0
	return 0.0 if fade_time == 0.0 else 1.0 - clampf((_elapsed - fade_start) / fade_time, 0.0, 1.0)


func _draw() -> void:
	if not is_feedback_active():
		return
	var radius := _current_radius()
	var alpha := _current_alpha()
	var fill: Color = config.correct_fill if _correct else config.incorrect_fill
	var border: Color = config.correct_border if _correct else config.incorrect_border
	fill.a *= alpha
	border.a *= alpha
	draw_circle(_center, radius, fill, true, -1.0, true)
	if config.border_width > 0.0:
		draw_arc(_center, radius, 0.0, TAU, 64, border, config.border_width, true)

	# Ring count includes the existing circle border. Outer rings share its timing.
	if reduced_motion or not config.ripple_enabled or config.ripple_ring_thickness <= 0.0:
		return
	var growth: float = radius / maxf(config.maximum_radius, 0.001)
	for i in range(1, clampi(config.ripple_ring_count, 1, 8)):
		var ring_radius: float = radius + i * maxf(config.ripple_ring_spacing, 0.0) * growth
		var ring_color: Color = border
		ring_color.a *= clampf(config.ripple_ring_opacity, 0.0, 1.0) * clampf(1.0 - (i - 1) * config.ripple_ring_opacity_decay, 0.0, 1.0)
		draw_arc(_center, ring_radius, 0.0, TAU, 64, ring_color, config.ripple_ring_thickness, true)
