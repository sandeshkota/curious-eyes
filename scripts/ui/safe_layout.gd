extends RefCounted
## Keep artwork/background full bleed; inset interactive content in logical units.
## Insets use the mobile OS's safe rectangle, converted from real window pixels.
## Vector4 components are left, top, right, bottom.

static func calculate(logical_size: Vector2, pixel_size: Vector2, window_origin: Vector2, safe: Rect2, base: Vector4, mobile: bool) -> Vector4:
	if not mobile:
		return base
	var result := Vector4(base.x, maxf(base.y, 96), base.z, maxf(base.w, 64))
	if pixel_size.x <= 0 or pixel_size.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return result
	var window := Rect2(window_origin, pixel_size)
	var clipped := window.intersection(safe)
	if not clipped.has_area():
		return result
	var scale := logical_size / pixel_size
	var unsafe := Vector4((clipped.position.x - window.position.x) * scale.x,
		(clipped.position.y - window.position.y) * scale.y,
		(window.end.x - clipped.end.x) * scale.x,
		(window.end.y - clipped.end.y) * scale.y)
	return Vector4(maxf(result.x, unsafe.x + base.x), maxf(result.y, unsafe.y + base.y),
		maxf(result.z, unsafe.z + base.z), maxf(result.w, unsafe.w + base.w))


static func insets(screen: Control, base: Vector4) -> Vector4:
	var mobile := OS.has_feature("android") or OS.has_feature("ios")
	if not mobile:
		return base
	var window := screen.get_window()
	return calculate(screen.get_viewport_rect().size, Vector2(window.size), Vector2(window.position),
		Rect2(DisplayServer.get_display_safe_area()), base, true)


static func apply(screen: Control, content: Control, base: Vector4) -> void:
	var p := insets(screen, base)
	if content is MarginContainer:
		content.add_theme_constant_override("margin_left", ceili(p.x))
		content.add_theme_constant_override("margin_top", ceili(p.y))
		content.add_theme_constant_override("margin_right", ceili(p.z))
		content.add_theme_constant_override("margin_bottom", ceili(p.w))
	else:
		content.offset_left = p.x
		content.offset_top = p.y
		content.offset_right = -p.z
		content.offset_bottom = -p.w


static func bind(screen: Control, content: Control, base: Vector4 = Vector4(40, 40, 40, 40)) -> void:
	var update := func(): apply(screen, content, base)
	screen.resized.connect(update)
	update.call()
	update.call_deferred()
