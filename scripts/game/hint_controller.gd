extends Node2D
## Session-local hint budget and non-interactive, resize-aware visual cue.
## All coordinates used for drawing are local to this layer, not physical pixels.

signal state_changed

const DEFAULT_CONFIG = preload("res://resources/game_config.tres")
const MAX_HINTS: int = 20
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
@export var config: Resource = DEFAULT_CONFIG

var occlusion_input: Node
var reduced_motion: bool = false
var clearer_clues: bool = false

var hint_limit: int = 0
var hints_used: int = 0
var active_target_id: String = ""
var _active_target: Node2D
var _hinted_ids: Dictionary = {}
var _elapsed: float = 0.0


func _ready() -> void:
	set_process(false)


func reset_session(level: Dictionary = {}, mode: String = "original", override_limit: int = -1) -> void:
	_clear_active()
	hints_used = 0
	_hinted_ids.clear()
	hint_limit = 0
	if not level.is_empty() and config != null:
		hint_limit = int(DIFFICULTY.resolve(level, int(config.hints_per_level), 48.0, 24.0, mode)["hints"])
		if override_limit >= 0:
			hint_limit = clampi(override_limit, 0, 20)
	state_changed.emit()


func feature_enabled() -> bool:
	return config != null and config.hints_enabled and hint_limit > 0


func remaining_hints() -> int:
	return maxi(hint_limit - hints_used, 0) if feature_enabled() else 0


func is_hint_active() -> bool:
	return not active_target_id.is_empty() and _is_eligible(_active_target) and feature_enabled()


func can_request_hint() -> bool:
	return feature_enabled() and remaining_hints() > 0 and active_target_id.is_empty() and _duration() > 0.0


func request_hint(targets: Dictionary, found: Dictionary) -> bool:
	if not can_request_hint():
		return false

	# Prefer a different object on each use. If all remaining objects have
	# already been hinted, allow another hint for one of them.
	var selected: Node2D
	var fallback: Node2D
	for id in targets:
		var candidate: Variant = targets[id]
		if found.has(id) or not _is_eligible(candidate):
			continue
		if _target_bounds(candidate).size == Vector2.ZERO:
			continue
		if fallback == null:
			fallback = candidate
		if not _hinted_ids.has(id):
			selected = candidate
			break
	if selected == null:
		selected = fallback
	if selected == null:
		return false

	_active_target = selected
	active_target_id = str(selected.object_id)
	_hinted_ids[active_target_id] = true
	hints_used += 1
	_elapsed = 0.0
	set_process(true)
	queue_redraw()
	state_changed.emit()
	return true


func notify_object_found(object_id: String) -> void:
	if object_id == active_target_id:
		clear_hint()


func clear_hint() -> void:
	if active_target_id.is_empty():
		return
	_clear_active()
	state_changed.emit()


func _clear_active() -> void:
	_active_target = null
	active_target_id = ""
	_elapsed = 0.0
	set_process(false)
	queue_redraw()


func _is_eligible(target: Variant) -> bool:
	return is_instance_valid(target) and target is Node2D and (
		not target.is_queued_for_deletion()
		and target.is_inside_tree()
		and target.is_visible_in_tree()
		and target.has_method("get_hitbox_screen_polygon")
		and not target.is_found
		and target.hitbox_valid
	)


func _duration() -> float:
	if config == null:
		return 0.0
	var duration: float = config.hint_duration
	return clampf(duration, 0.0, 10.0) if is_finite(duration) else 0.0


func _process(delta: float) -> void:
	if not is_hint_active() or _duration() <= 0.0:
		clear_hint()
		return
	_elapsed += maxf(delta, 0.0)
	if _elapsed >= _duration():
		clear_hint()
		return
	# Recalculate bounds during drawing, so viewport/scene changes and
	# different aspect ratios never leave a stale highlight position.
	queue_redraw()


func _target_bounds(target: Node2D) -> Rect2:
	if not _is_eligible(target) or not is_inside_tree():
		return Rect2()
	var polygon: PackedVector2Array = target.get_hitbox_screen_polygon()
	if is_instance_valid(occlusion_input):
		var visible: PackedVector2Array = occlusion_input.visible_screen_points(target)
		if not visible.is_empty():
			# Center the clue on a discovered visible sample, even if there
			# are disconnected visible fragments around a foreground prop.
			var mean := Vector2.ZERO
			for point in visible:
				mean += point
			mean /= float(visible.size())
			var anchor := visible[0]
			var nearest := INF
			for point in visible:
				var distance := point.distance_squared_to(mean)
				if distance < nearest:
					nearest = distance
					anchor = point
			var visible_bounds := Rect2(visible[0], Vector2.ZERO)
			for point in visible:
				visible_bounds = visible_bounds.expand(point)
			var radius := maxf(4.0, minf(visible_bounds.size.x, visible_bounds.size.y) * 0.3)
			polygon = PackedVector2Array([anchor - Vector2.ONE, anchor + Vector2.ONE])
			for point in visible:
				if anchor.distance_to(point) <= radius:
					polygon.append(point)
	if polygon.size() < 2:
		return Rect2()
	# TargetObject supplies physical-screen points. Undo the viewport's
	# final transform as well as this layer's canvas transform.
	var screen_to_local := (get_viewport().get_final_transform() * get_global_transform_with_canvas()).affine_inverse()
	var bounds := Rect2(screen_to_local * polygon[0], Vector2.ZERO)
	for p in polygon:
		bounds = bounds.expand(screen_to_local * p)
	if not bounds.position.is_finite() or not bounds.size.is_finite():
		return Rect2()
	return bounds


func get_highlight_bounds() -> Rect2:
	if not is_hint_active():
		return Rect2()
	return _target_bounds(_active_target)


func apply_comfort(reduce: bool, clearer: bool) -> void:
	reduced_motion = reduce
	clearer_clues = clearer
	queue_redraw()


func _current_alpha() -> float:
	if reduced_motion:
		return 1.0
	var fade: float = clampf(config.hint_fade_duration, 0.0, _duration() / 2.0)
	if fade <= 0.0:
		return 1.0
	return clampf(minf(_elapsed / fade, (_duration() - _elapsed) / fade), 0.0, 1.0)


func _draw() -> void:
	if not is_hint_active():
		return
	var bounds := get_highlight_bounds()
	if bounds.size == Vector2.ZERO:
		return
	var padding: float = maxf(config.hint_padding, 0.0)
	var floor_radius: float = maxf(config.hint_min_radius, 1.0)
	# Circumscribed ellipse: encompasses even the corners of a rectangle.
	var radius := bounds.size * (sqrt(2.0) * 0.5) + Vector2.ONE * padding
	radius.x = maxf(radius.x, floor_radius)
	radius.y = maxf(radius.y, floor_radius)
	var center := bounds.get_center()
	var points := PackedVector2Array()
	for i in range(65):
		var angle := TAU * float(i) / 64.0
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	var color: Color = config.hint_color
	color.a *= _current_alpha()
	var width: float = maxf(config.hint_border_width, 1.0)
	if clearer_clues:
		# Dark outer stroke and light inner stroke work over light and dark artwork.
		var dark := Color("#40372C")
		var light := Color("#FFF3CC")
		dark.a *= _current_alpha()
		light.a *= _current_alpha()
		draw_polyline(points, dark, maxf(width + 6.0, 8.0), true)
		draw_polyline(points, light, maxf(width, 3.0), true)
	else:
		draw_polyline(points, color, width, true)


func hinted_ids() -> Array:
	return _hinted_ids.keys()


func restore_budget(used: int, hinted: Array) -> void:
	_clear_active()
	hints_used = clampi(used, 0, hint_limit)
	_hinted_ids.clear()
	for id in hinted:
		_hinted_ids[id] = true
	state_changed.emit()
