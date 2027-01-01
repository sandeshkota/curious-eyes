extends RefCounted
## Scene-space decoration rendering data and alpha-aware hitbox visibility.
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const BLOCK_ALPHA := 0.55
const MASK_EDGE := 384
const SAMPLE_EDGE := 24
const MAX_DECORATIONS := 80

static func scene_size(level: Dictionary) -> Vector2:
	return Vector2(float(level["scene_size"]["width"]), float(level["scene_size"]["height"]))

static func center(position: Dictionary, size: Vector2) -> Vector2:
	return Vector2(float(position["x"]), float(position["y"])) * size

static func fit_sprite(sprite: Dictionary, tex: Texture2D) -> Vector2:
	var natural := tex.get_size()
	var desired := Vector2(float(sprite.get("width", natural.x)), float(sprite.get("height", natural.y)))
	return natural * minf(desired.x / natural.x, desired.y / natural.y)

static func number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum

static func read_mask(tex: Texture2D) -> Image:
	var img := tex.get_image()
	if img == null or img.is_empty():
		return null
	if img.is_compressed() and img.decompress() != OK:
		return null
	var factor := minf(1.0, float(MASK_EDGE) / maxi(img.get_width(), img.get_height()))
	if factor < 1.0:
		img.resize(maxi(1, roundi(img.get_width() * factor)), maxi(1, roundi(img.get_height() * factor)), Image.INTERPOLATE_BILINEAR)
	return img


static func alpha_at(mask: Image, dim: Vector2, local: Vector2) -> float:
	var uv := local / dim + Vector2(0.5, 0.5)
	if uv.x < 0.0 or uv.y < 0.0 or uv.x >= 1.0 or uv.y >= 1.0:
		return 0.0
	if mask == null or mask.is_empty():
		return 1.0
	return mask.get_pixel(mini(mask.get_width() - 1, int(uv.x * mask.get_width())), mini(mask.get_height() - 1, int(uv.y * mask.get_height()))).a


static func build(level: Dictionary) -> Dictionary:
	var layers := {"background": [], "foreground": []}
	var cache := {}
	var size := scene_size(level)
	for d in level.get("decorations", []):
		var tex := TEXTURES.full(str(d["sprite"]["path"]))
		if tex == null:
			continue
		var dim := fit_sprite(d["sprite"], tex)
		var transform := Transform2D(deg_to_rad(float(d.get("rotation_degrees", 0))), center(d["position"], size))
		var half := dim * 0.5
		var a := transform.get_rotation()
		var extent := Vector2(absf(cos(a)) * half.x + absf(sin(a)) * half.y, absf(sin(a)) * half.x + absf(cos(a)) * half.y)
		var row := {"id": d["id"], "texture": tex, "size": dim, "transform": transform,
			"bounds": Rect2(transform.origin - extent, extent * 2.0),
			"inverse": transform.affine_inverse(), "opacity": float(d.get("opacity", 1)),
			"draw_order": int(d.get("draw_order", 0))}
		var layer: String = d.get("layer", "foreground")
		if layer == "foreground" and row["opacity"] > 0.0:
			var path: String = d["sprite"]["path"]
			if not cache.has(path):
				cache[path] = read_mask(tex)
			row["mask"] = cache[path]
		layers[layer].append(row)
	for layer in layers:
		# Stable order for ties: original JSON order.
		var rows: Array = layers[layer]
		for i in rows.size():
			rows[i]["index"] = i
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a["index"] < b["index"] if a["draw_order"] == b["draw_order"] else a["draw_order"] < b["draw_order"])
	return layers

static func blocked(foreground: Array, point: Vector2) -> bool:
	var transmission := 1.0
	for row in foreground:
		if float(row["opacity"]) <= 0.0:
			continue
		if row.has("bounds") and not row["bounds"].has_point(point):
			continue
		var dim: Vector2 = row["size"]
		var local: Vector2 = row["inverse"] * point
		var alpha := alpha_at(row.get("mask"), dim, local)
		# Multiple translucent overlays compose instead of testing each alone.
		transmission *= 1.0 - alpha * float(row["opacity"])
		if 1.0 - transmission >= BLOCK_ALPHA:
			return true
	return false

static func shape_bounds(h: Dictionary) -> Rect2:
	var half := Vector2.ZERO
	match h["type"]:
		"circle": half = Vector2.ONE * float(h["radius"])
		"rectangle": half = Vector2(float(h["width"]), float(h["height"])) / 2.0
		"ellipse": half = Vector2(float(h["radius_x"]), float(h["radius_y"]))
		"polygon":
			var points: Array = h["points"]
			var bounds := Rect2(Vector2(float(points[0]["x"]), float(points[0]["y"])), Vector2.ZERO)
			for p in points:
				bounds = bounds.expand(Vector2(float(p["x"]), float(p["y"])))
			return bounds
	return Rect2(-half, half * 2.0)

static func contains(h: Dictionary, p: Vector2, polygon: PackedVector2Array) -> bool:
	match h["type"]:
		"circle": return p.length_squared() <= pow(float(h["radius"]), 2)
		"rectangle": return absf(p.x) <= float(h["width"]) / 2 and absf(p.y) <= float(h["height"]) / 2
		"ellipse": return Vector2(p.x / float(h["radius_x"]), p.y / float(h["radius_y"])).length_squared() <= 1.0
		"polygon": return Geometry2D.is_point_in_polygon(p, polygon)
	return false

static func original_slot(target: Dictionary) -> Dictionary:
	return {"position": target["position"], "scale": 1.0, "rotation_degrees": target.get("rotation_degrees", 0)}

static func runtime_slot(target: Dictionary) -> Dictionary:
	return {"position": target["position"], "scale": target.get("_placement_scale", 1.0), "rotation_degrees": target.get("_placement_rotation", target.get("rotation_degrees", 0))}

static func visibility(target: Dictionary, slot: Dictionary, size: Vector2, foreground: Array, target_cache: Dictionary = {}) -> Dictionary:
	if foreground.is_empty():
		return {"fraction": 1.0, "affected": false, "points": PackedVector2Array()}
	var h: Dictionary = target["hitbox"]
	var bounds := shape_bounds(h)
	var polygon := PackedVector2Array()
	if h["type"] == "polygon":
		for p in h["points"]:
			polygon.append(Vector2(float(p["x"]), float(p["y"])))
	var angle := deg_to_rad(float(slot.get("rotation_degrees", 0)))
	var scale := float(slot.get("scale", 1))
	var origin := center(slot["position"], size)
	var rectangle := Rect2(origin + (bounds.position * scale).rotated(angle), Vector2.ZERO)
	for vertex in [Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]:
		rectangle = rectangle.expand(origin + (vertex * scale).rotated(angle))
	var nearby := []
	for row in foreground:
		if float(row["opacity"]) > 0.0 and (not row.has("bounds") or rectangle.intersects(row["bounds"], true)):
			nearby.append(row)
	if nearby.is_empty():
		return {"fraction": 1.0, "affected": false, "points": PackedVector2Array()}
	var sprite_mask: Image
	var sprite_dim := Vector2.ZERO
	if target.has("sprite"):
		var path: String = target["sprite"]["path"]
		var tex := TEXTURES.full(path)
		if tex != null:
			sprite_dim = fit_sprite(target["sprite"], tex)
			if not target_cache.has(path):
				target_cache[path] = read_mask(tex)
			sprite_mask = target_cache[path]
	var points := PackedVector2Array()
	var geometric_points := PackedVector2Array()
	var total := 0
	var geometric_total := 0
	for y in SAMPLE_EDGE:
		for x in SAMPLE_EDGE:
			var local := bounds.position + bounds.size * Vector2((float(x) + 0.5) / SAMPLE_EDGE, (float(y) + 0.5) / SAMPLE_EDGE)
			if not contains(h, local, polygon):
				continue
			var p := origin + (local * scale).rotated(angle)
			var open := not blocked(nearby, p)
			geometric_total += 1
			if open:
				geometric_points.append(p)
			if sprite_mask != null and alpha_at(sprite_mask, sprite_dim, local) < 0.1:
				continue
			total += 1
			if open:
				points.append(p)
	# If thin/transparent artwork has no sampled opaque pixel, fall back to
	# authored hitbox samples instead of claiming the object is invisible.
	if total == 0:
		total = geometric_total
		points = geometric_points
	if total == 0:
		return {"fraction": 1.0, "affected": false, "points": PackedVector2Array()}
	var fraction := float(points.size()) / float(total)
	return {"fraction": fraction, "affected": points.size() != total, "points": points if points.size() != total else PackedVector2Array()}

static func validate_visibility(level: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	if level.get("decorations", []).is_empty():
		return errors
	var foreground: Array = build(level)["foreground"]
	if foreground.is_empty():
		return errors
	var size := scene_size(level)
	var replay: bool = level.get("randomization", {}).get("enabled", false)
	var target_cache := {}
	for t in level["targets"]:
		var slots := [original_slot(t)]
		if replay:
			slots.append_array(t.get("placements", []))
		for i in slots.size():
			if visibility(t, slots[i], size, foreground, target_cache)["fraction"] == 0.0:
				errors.append(str(t["id"]) + " spot " + str(i + 1) + ": no visible hitbox samples; move the target or foreground decoration")
	return errors

static func create_sprite(row: Dictionary) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = row["texture"]
	var transform: Transform2D = row["transform"]
	sprite.position = transform.origin
	sprite.rotation = transform.get_rotation()
	sprite.scale = Vector2(row["size"]) / sprite.texture.get_size()
	sprite.modulate.a = row["opacity"]
	return sprite
