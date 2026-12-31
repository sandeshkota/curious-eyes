extends Resource
## Canonical profiles are opt-in. Legacy labels retain prior game settings.
@export var profiles: Dictionary = {
	"relaxed": {"label": "Relaxed", "hints": 5, "touch_target": 64.0, "touch_padding": 32.0, "recommended_min": 8, "recommended_max": 12},
	"explorer": {"label": "Explorer", "hints": 3, "touch_target": 48.0, "touch_padding": 24.0, "recommended_min": 15, "recommended_max": 20},
	"expert": {"label": "Expert", "hints": 1, "touch_target": 40.0, "touch_padding": 16.0, "recommended_min": 20, "recommended_max": 30}
}

func profile_id(level: Dictionary) -> String:
	var id := str(level.get("difficulty", "")).strip_edges().to_lower()
	return id if profiles.get(id) is Dictionary else "classic"

func display_name(level: Dictionary) -> String:
	var id := profile_id(level)
	if id == "classic":
		var legacy := str(level.get("difficulty", "")).strip_edges()
		return legacy.capitalize() if not legacy.is_empty() else "Classic"
	return str(profiles[id].get("label", id.capitalize()))

func valid_mode(mode: Variant) -> bool:
	return mode is String and (mode == "original" or profiles.get(mode) is Dictionary)

func resolve(level: Dictionary, fallback_hints: int, fallback_target: float = 48.0, fallback_padding: float = 24.0, mode: String = "original") -> Dictionary:
	if mode != "original" and valid_mode(mode):
		level = {"difficulty": mode}
	var id := profile_id(level)
	var profile: Dictionary = profiles.get(id, {})
	return {
		"id": id,
		"label": display_name(level),
		"hints": int(_number(level.get("hint_limit", profile.get("hints")), fallback_hints, 0, 20, true)),
		"touch_target": _number(level.get("touch_target", profile.get("touch_target")), fallback_target, 24, 96),
		"touch_padding": _number(level.get("touch_padding", profile.get("touch_padding")), fallback_padding, 0, 48)
	}

func _number(value: Variant, fallback: float, minimum: float, maximum: float, whole: bool = false) -> float:
	if (value is int or value is float) and is_finite(float(value)) and float(value) >= minimum and float(value) <= maximum:
		if not whole or floor(float(value)) == float(value):
			return float(value)
	return clampf(fallback, minimum, maximum)
