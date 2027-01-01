extends Resource
## Game modes are independent of difficulty and use existing level assets.
const IDS = ["classic", "timed", "word", "silhouette", "memory", "sequential"]
const REPLAY = preload("res://scripts/core/replay_layout.gd")

@export var profiles: Dictionary = {
	"classic": {"label": "Classic", "description": "Find objects using picture clues."},
	"timed": {"label": "Time Challenge", "description": "Find every object before time runs out.", "time_limit_seconds": 120},
	"word": {"label": "Word Hunt", "description": "Find objects by their names."},
	"silhouette": {"label": "Silhouette", "description": "Match the outline of each object."},
	"memory": {"label": "Memory", "description": "Remember the clues before they disappear.", "memory_seconds": 12},
	"sequential": {"label": "Sequential", "description": "Find the objects one at a time, in order."}
}

func valid_mode(mode: Variant) -> bool:
	return mode is String and mode in IDS

func available_ids() -> Array[String]:
	var result: Array[String] = []
	for id in IDS:
		if rules(id)["enabled"]:
			result.append(id)
	if result.is_empty():
		result.append("classic")
	return result

func selected(mode: Variant) -> String:
	var ids := available_ids()
	return str(mode) if valid_mode(mode) and mode in ids else ("classic" if "classic" in ids else ids[0])

func _number(value: Variant, fallback: int, low: int, high: int) -> int:
	if (value is int or value is float) and is_finite(float(value)):
		return clampi(int(clampf(float(value), low, high)), low, high)
	return fallback

func rules(mode: String) -> Dictionary:
	var id := mode if valid_mode(mode) else "classic"
	var raw: Variant = profiles.get(id, {})
	var p: Dictionary = raw if raw is Dictionary else {}
	var enabled: Variant = p.get("enabled", true)
	var credit: Variant = p.get("campaign_credit", true)
	return {
		"enabled": enabled if enabled is bool else true,
		"label": str(p.get("label", id.capitalize())),
		"description": str(p.get("description", "")),
		"target_count": _number(p.get("target_count"), 0, 0, 100),
		"hint_limit": _number(p.get("hint_limit"), -1, -1, 20),
		"time_limit_seconds": _number(p.get("time_limit_seconds"), 120 if id == "timed" else 0, 1 if id == "timed" else 0, 3600),
		"memory_seconds": _number(p.get("memory_seconds"), 12, 1, 120) if id == "memory" else 0,
		"miss_penalty_seconds": _number(p.get("miss_penalty_seconds"), 0, 0, 120),
		"miss_limit": _number(p.get("miss_limit"), 0, 0, 1000),
		"campaign_credit": credit if credit is bool else true,
		"achievement_goal": _number(p.get("achievement_goal"), 0 if id == "classic" else 3, 0, 1000)
	}

func effective_level(level: Dictionary, mode: String) -> Dictionary:
	var cap: int = rules(mode)["target_count"]
	if cap <= 0 or not level.get("targets") is Array or cap >= REPLAY.count(level):
		return level
	var result := level.duplicate(true)
	if REPLAY.enabled(level):
		result["randomization"]["target_count"] = cap
	else:
		result["targets"] = result["targets"].slice(0, cap)
	return result

func time_text(seconds: float) -> String:
	var rounded := maxi(0, ceili(seconds))
	return "%02d:%02d" % [floori(rounded / 60.0), rounded % 60]
