extends RefCounted
## Transform only the artwork and targets, in PlayArea-local coordinates.
## The HUD, target tray, and tap feedback remain at their normal sizes.

signal view_changed

const DEFAULT_CONFIG = preload("res://resources/game_config.tres")
var config: Resource = DEFAULT_CONFIG
var play_area: Control
var content: Node2D
var scene_size := Vector2.ZERO
var zoom_factor: float = 1.0
var fit_scale: float = 1.0
var _last_area_size := Vector2.ZERO
var _fitted: bool = false


func configure(area: Control, layer: Node2D) -> void:
	play_area = area
	content = layer
	_fitted = false
	zoom_factor = 1.0


func enabled() -> bool:
	return config != null and bool(config.scene_zoom_enabled) and maximum_zoom() > 1.0


func maximum_zoom() -> float:
	if config == null:
		return 1.0
	var value := float(config.scene_zoom_max)
	return clampf(value, 1.0, 5.0) if is_finite(value) else 1.0


func zoom_step() -> float:
	if config == null:
		return 1.25
	var value := float(config.scene_zoom_step)
	return clampf(value, 1.05, 2.0) if is_finite(value) else 1.25


func _valid() -> bool:
	return is_instance_valid(play_area) and is_instance_valid(content) and (
		play_area.size.x > 0 and play_area.size.y > 0
		and scene_size.x > 0 and scene_size.y > 0
	)


func fit(size: Vector2) -> void:
	var previous_size := scene_size
	scene_size = size
	if not _valid():
		return
	var focus := scene_size / 2.0
	if _fitted and previous_size == size and zoom_factor > 1.0 and enabled():
		focus = (_last_area_size / 2.0 - content.position) / maxf(content.scale.x, 0.00001)
	else:
		zoom_factor = 1.0
	fit_scale = minf(play_area.size.x / scene_size.x, play_area.size.y / scene_size.y)
	zoom_factor = clampf(zoom_factor, 1.0, maximum_zoom()) if enabled() else 1.0
	_last_area_size = play_area.size
	_fitted = true
	_apply(play_area.size / 2.0 - focus * fit_scale * zoom_factor)


func reset_zoom() -> void:
	zoom_factor = 1.0
	_fitted = false
	if _valid():
		fit(scene_size)
	else:
		view_changed.emit()


func center_in_viewport() -> Vector2:
	if not _valid():
		return Vector2.ZERO
	return play_area.get_global_transform_with_canvas() * (play_area.size / 2.0)


func zoom_by(multiplier: float, previous_viewport: Vector2, current_viewport: Vector2) -> void:
	if not enabled() or not _fitted or not _valid() or not is_finite(multiplier) or multiplier <= 0.0:
		return
	if not previous_viewport.is_finite() or not current_viewport.is_finite():
		return
	var to_local := play_area.get_global_transform_with_canvas().affine_inverse()
	var previous := to_local * previous_viewport
	var current := to_local * current_viewport
	var focus := (previous - content.position) / maxf(content.scale.x, 0.00001)
	zoom_factor = clampf(zoom_factor * multiplier, 1.0, maximum_zoom())
	_apply(current - focus * fit_scale * zoom_factor)


func pan(previous_viewport: Vector2, current_viewport: Vector2) -> void:
	if zoom_factor > 1.0:
		zoom_by(1.0, previous_viewport, current_viewport)


func _apply(position: Vector2) -> void:
	content.scale = Vector2.ONE * fit_scale * zoom_factor
	var extent := scene_size * content.scale.x
	for axis in [0, 1]:
		if extent[axis] <= play_area.size[axis]:
			position[axis] = (play_area.size[axis] - extent[axis]) / 2.0
		else:
			position[axis] = clampf(position[axis], play_area.size[axis] - extent[axis], 0.0)
	content.position = position
	view_changed.emit()


# Store scene-relative center, not pixels tied to one viewport size.
func snapshot_view() -> Dictionary:
	var focus := Vector2(0.5, 0.5)
	if _fitted and _valid():
		focus = (play_area.size / 2.0 - content.position) / maxf(content.scale.x, 0.00001) / scene_size
		focus = focus.clamp(Vector2.ZERO, Vector2.ONE)
	return {"zoom": zoom_factor, "center": [focus.x, focus.y]}


func restore_view(factor: float, center: Array) -> void:
	if not _valid():
		return
	if not enabled():
		reset_zoom()
		return
	zoom_factor = clampf(factor, 1.0, maximum_zoom())
	var focus := Vector2(float(center[0]), float(center[1])) * scene_size
	_apply(play_area.size / 2.0 - focus * fit_scale * zoom_factor)
