extends RefCounted
const TEXTURES = preload("res://scripts/core/texture_service.gd")
## Authored candidate slots: slot zero is the original position.
const MAX_SLOTS = 16
const MAX_TARGETS = 100
const SEARCH_BUDGET = 25000

static func enabled(level: Dictionary) -> bool:
	return level.get("randomization") is Dictionary and level["randomization"].get("enabled", false) == true

static func count(level: Dictionary) -> int:
	return int(level.get("randomization", {}).get("target_count", level["targets"].size())) if enabled(level) else level["targets"].size()

static func number(v: Variant, lo: float, hi: float, whole: bool = false) -> bool:
	return (v is int or v is float) and is_finite(float(v)) and float(v) >= lo and float(v) <= hi and (not whole or floor(float(v)) == float(v))

static func slot(target: Dictionary, index: int) -> Dictionary:
	return {"position": target["position"], "scale": 1.0, "rotation_degrees": target.get("rotation_degrees", 0.0)} if index == 0 else target["placements"][index - 1]

static func bounds(target: Dictionary, placement: Dictionary, size: Vector2) -> Rect2:
	var h: Dictionary = target["hitbox"]
	var half := Vector2.ZERO
	match h["type"]:
		"circle": half = Vector2.ONE * float(h["radius"])
		"ellipse": half = Vector2(float(h["radius_x"]), float(h["radius_y"]))
		"rectangle": half = Vector2(float(h["width"]), float(h["height"])) / 2
		"polygon":
			for p in h["points"]:
				half = half.max(Vector2(absf(float(p["x"])), absf(float(p["y"]))))
	if target.has("sprite"):
		var sprite: Dictionary = target["sprite"]
		# The actual aspect-fit sprite is never larger than its declared box.
		# Avoid decoding textures per slot when both dimensions are authored.
		if sprite.has("width") and sprite.has("height"):
			half = half.max(Vector2(float(sprite["width"]), float(sprite["height"])) / 2)
		else:
			var tex := TEXTURES.full(str(sprite["path"]))
			if tex != null:
				var ts := tex.get_size()
				var ds := Vector2(float(sprite.get("width", ts.x)), float(sprite.get("height", ts.y)))
				half = half.max(ts * minf(ds.x / ts.x, ds.y / ts.y) / 2)
	half *= float(placement.get("scale", 1))
	var angle := deg_to_rad(float(placement.get("rotation_degrees", 0)))
	var rotated := Vector2(absf(cos(angle)) * half.x + absf(sin(angle)) * half.y, absf(sin(angle)) * half.x + absf(cos(angle)) * half.y)
	var pos: Dictionary = placement["position"]
	var center := Vector2(float(pos["x"]), float(pos["y"])) * size
	return Rect2(center - rotated, rotated * 2)

static func candidates(level: Dictionary) -> Array:
	var result := []
	var size := Vector2(float(level["scene_size"]["width"]), float(level["scene_size"]["height"]))
	var scene := Rect2(Vector2.ZERO, size)
	for t in level["targets"]:
		var entries := []
		for i in range(1 + t.get("placements", []).size()):
			var rect := bounds(t, slot(t, i), size)
			if scene.encloses(rect):
				entries.append({"id": t["id"], "slot": i, "rect": rect})
		result.append(entries)
	return result

static func validate(level: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	var config: Variant = level.get("randomization", {})
	if not config is Dictionary or not config.get("enabled", false) is bool:
		errors.append("Randomization must contain a boolean enabled flag")
		return errors
	if config.has("target_count") and not number(config["target_count"], 1, level["targets"].size(), true):
		errors.append("Randomization target_count must be between 1 and the target pool size")
	for t in level["targets"]:
		if not number(t.get("rotation_degrees", 0), -180, 180):
			errors.append(str(t["id"]) + ": invalid original rotation (expected -180 to 180 degrees)")
		var placements: Variant = t.get("placements", [])
		if not placements is Array or placements.size() >= MAX_SLOTS:
			errors.append(str(t["id"]) + ": placements must be an array of at most 15 alternative slots")
			continue
		for p in placements:
			if not p is Dictionary or not p.get("position") is Dictionary:
				errors.append(str(t["id"]) + ": placement needs a position")
				continue
			var pos: Dictionary = p["position"]
			if not number(pos.get("x"), 0, 1) or not number(pos.get("y"), 0, 1) or not number(p.get("scale", 1), 0.5, 2) or not number(p.get("rotation_degrees", 0), -180, 180):
				errors.append(str(t["id"]) + ": invalid placement position, scale or rotation")
	if enabled(level):
		if level["targets"].size() > MAX_TARGETS:
			errors.append("Randomized target pool may contain at most 100 objects")
		if errors.is_empty():
			var groups := candidates(level)
			for i in groups.size():
				if groups[i].size() != 1 + level["targets"][i].get("placements", []).size():
					errors.append(str(level["targets"][i]["id"]) + ": placement extends outside scene")
			if errors.is_empty() and generate(level, 0).is_empty():
				errors.append("No non-overlapping arrangement found; add safe placements or reduce target count")
	return errors

static func _shuffle(values: Array, rng: RandomNumberGenerator) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = values[i]
		values[i] = values[j]
		values[j] = tmp

static func _search(groups: Array, index: int, wanted: int, chosen: Dictionary, rects: Array, budget: Array, previous: Dictionary) -> bool:
	budget[0] -= 1
	if budget[0] < 0:
		return false
	if chosen.size() == wanted:
		return chosen != previous
	if groups.size() - index < wanted - chosen.size():
		return false
	for candidate in groups[index]:
		if budget[0] < 0:
			return false
		var safe := true
		for rect in rects:
			if candidate["rect"].intersects(rect):
				safe = false
				break
		if not safe:
			continue
		chosen[candidate["id"]] = candidate["slot"]
		rects.append(candidate["rect"])
		if _search(groups, index + 1, wanted, chosen, rects, budget, previous):
			return true
		rects.pop_back()
		chosen.erase(candidate["id"])
	return _search(groups, index + 1, wanted, chosen, rects, budget, previous)

static func generate(level: Dictionary, seed_value: int, previous: Dictionary = {}) -> Dictionary:
	if not enabled(level):
		return {}
	var groups := candidates(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_shuffle(groups, rng)
	for group in groups:
		_shuffle(group, rng)
	var chosen := {}
	if _search(groups, 0, count(level), chosen, [], [SEARCH_BUDGET], previous):
		return chosen
	# Deterministic fallback uses the very same search as author validation.
	if not previous.is_empty() and valid_layout(level, previous):
		return previous.duplicate()
	if seed_value != 0:
		return generate(level, 0)
	return {}

static func valid_layout(level: Dictionary, layout: Dictionary) -> bool:
	if not enabled(level):
		return layout.is_empty()
	if layout.size() != count(level):
		return false
	var rects := []
	var seen := 0
	for group in candidates(level):
		for candidate in group:
			var id: String = candidate["id"]
			if not layout.has(id) or not number(layout[id], 0, MAX_SLOTS - 1, true) or int(layout[id]) != candidate["slot"]:
				continue
			for rect in rects:
				if candidate["rect"].intersects(rect):
					return false
			rects.append(candidate["rect"])
			seen += 1
	return seen == layout.size()

static func materialize(level: Dictionary, layout: Dictionary) -> Dictionary:
	if not enabled(level):
		return level
	var result := level.duplicate(true)
	var chosen := []
	for target in result["targets"]:
		if not layout.has(target["id"]):
			continue
		var p := slot(target, int(layout[target["id"]]))
		target["position"] = p["position"].duplicate()
		target["_placement_scale"] = float(p.get("scale", 1))
		target["_placement_rotation"] = float(p.get("rotation_degrees", 0))
		chosen.append(target)
	result["targets"] = chosen
	return result
