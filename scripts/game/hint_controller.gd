extends Node2D
## Session-local hint budget and non-interactive, resize-aware visual cue.
## All coordinates used for drawing are local to this layer, not physical pixels.

signal state_changed

const DEFAULT_CONFIG = preload("res://resources/game_config.tres")
const MAX_HINTS: int = 20
const DISCOVERY = preload("res://resources/discovery_config.tres")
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


func get_halo_radius(bounds: Rect2) -> float:
	# A round, moderately generous halo around the visible clue fragment.
	return maxf(maxf(float(config.hint_min_radius), 1.0), bounds.size.length() * 0.5 + maxf(float(config.hint_padding), 0.0))


func _draw() -> void:
	if not is_hint_active():
		return
	var bounds := get_highlight_bounds()
	if bounds.size == Vector2.ZERO:
		return
	# One scalar radius for both axes: never trace an elongated target shape.
	var radius := get_halo_radius(bounds)
	var center := bounds.get_center()
	var alpha := _current_alpha()
	var phase := 0.0 if reduced_motion else _elapsed * 1.05
	var width: float = maxf(float(config.hint_border_width) * 2.8, 10.0)
	if clearer_clues:
		width += 3.0
	var points := PackedVector2Array()
	# A soft, irregular band, not a thin circle. The dark edge provides
	# contrast over pale or gold artwork; gold and cream remain distinct.
	for i in range(97):
		var angle := TAU * float(i) / 96.0
		var wobble := 1.0 + float(DISCOVERY.halo_wobble) * (sin(angle * 5.0 + phase) + 0.45 * cos(angle * 9.0 - phase))
		points.append(center + Vector2(cos(angle), sin(angle)) * radius * wobble)
	var dark := Color("#57401D")
	dark.a = alpha * 0.94
	var glow := Color("#E7AD38")
	glow.a = alpha * 0.24
	var gold: Color = Color("#F5C652").lerp(config.hint_color, 0.25)
	gold.a = alpha
	var light := Color("#FFF4C5")
	light.a = alpha * 0.94
	draw_polyline(points, glow, width + 22.0, true)
	draw_polyline(points, dark, width + 7.0, true)
	draw_polyline(points, gold, width, true)
	draw_polyline(points, light, maxf(3.0, width * 0.37), true)
	# Stable, unevenly spaced four-point stars. Slow drift and gentle
	# brightness variation only; reduced motion is a completely still cue.
	var sparkle_count := clampi(int(DISCOVERY.halo_sparkles), 3, 16)
	for i in range(sparkle_count):
		var angle := float(i) * TAU / float(sparkle_count) + sin(float(i) * 2.31) * 0.22
		var offset := width + 8.0 + float(i % 3) * 8.0
		var point := center + Vector2(cos(angle), sin(angle)) * (radius + offset)
		var size := 5.5 + float(i % 3) * 2.8
		if not reduced_motion:
			size *= 0.91 + 0.09 * sin(phase * 2.0 + float(i))
		var outer := PackedVector2Array()
		for k in range(8):
			var a := float(k) * TAU / 8.0
			var r := size if k % 2 == 0 else size * 0.30
			outer.append(point + Vector2(cos(a), sin(a)) * r)
		draw_circle(point, size * 0.82, Color(0.38, 0.25, 0.08, alpha * 0.43), true, -1.0, true)
		draw_colored_polygon(outer, light)


func hinted_ids() -> Array:
	return _hinted_ids.keys()


func restore_budget(used: int, hinted: Array) -> void:
	_clear_active()
	hints_used = clampi(used, 0, hint_limit)
	_hinted_ids.clear()
	for id in hinted:
		_hinted_ids[id] = true
	state_changed.emit()
