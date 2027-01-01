extends RefCounted
## Stable achievement IDs. New goals can be added without changing save format.
## An earned achievement is never revoked if its threshold changes later.

const CONFIG = preload("res://resources/game_config.tres")
const STARS_PER_LEVEL: int = 3
const ACHIEVEMENTS := [
	{"id": "first_adventure", "title": "First Adventure", "metric": "levels", "goal": 1, "description": "Complete your first level!", "accent": "#F4DFAA"},
	{"id": "curious_explorer", "title": "Curious Explorer", "metric": "levels", "goal": 3, "description": "Complete 3 different levels.", "accent": "#DCE5CD"},
	{"id": "keen_eyes", "title": "Keen Eyes", "metric": "levels", "goal": 5, "description": "Complete 5 different levels.", "accent": "#E5DCEB"},
	{"id": "super_explorer", "title": "Super Explorer", "metric": "levels", "goal": 10, "description": "Complete 10 different levels.", "accent": "#EBDCC8"},
	{"id": "master_explorer", "title": "Master Explorer", "metric": "levels", "goal": 20, "description": "Complete 20 different levels.", "accent": "#D5E4E9"},
	{"id": "world_explorer", "title": "World Explorer", "metric": "worlds", "goal": 1, "description": "Complete an entire world.", "accent": "#F4DFAA"},
	{"id": "world_wanderer", "title": "World Wanderer", "metric": "worlds", "goal": 2, "description": "Collect trophies from 2 worlds.", "accent": "#DCE5CD"},
	{"id": "world_champion", "title": "World Champion", "metric": "worlds", "goal": 5, "description": "Collect trophies from 5 worlds.", "accent": "#E5DCEB"}
]


static func enabled() -> bool:
	return bool(CONFIG.get("rewards_enabled"))


static func completion_summary_enabled() -> bool:
	return enabled() and bool(CONFIG.get("reward_completion_summary_enabled"))


static func get_definitions() -> Array:
	return ACHIEVEMENTS.duplicate(true)


static func get_definition(id: String) -> Dictionary:
	for definition in ACHIEVEMENTS:
		if definition["id"] == id:
			return definition.duplicate(true)
	return {}


static func eligible_badges(levels: int, worlds: int) -> Array[String]:
	var result: Array[String] = []
	for definition in ACHIEVEMENTS:
		var count := levels if definition["metric"] == "levels" else worlds
		if count >= int(definition["goal"]):
			result.append(str(definition["id"]))
	return result


static func completion_message(delta: Dictionary) -> String:
	if not completion_summary_enabled() or not delta.get("accepted", false):
		return ""
	var lines: PackedStringArray = []
	var star_count := int(delta.get("stars_earned", 0))
	if star_count > 0:
		lines.append("%d stars earned!" % star_count)
	var worlds: Array = delta.get("worlds_earned", [])
	if not worlds.is_empty():
		lines.append("New world trophy!" if worlds.size() == 1 else "%d world trophies earned!" % worlds.size())
	var badge_titles: PackedStringArray = []
	for id in delta.get("badges_earned", []):
		var definition := get_definition(str(id))
		if not definition.is_empty():
			badge_titles.append(str(definition["title"]))
	if not badge_titles.is_empty():
		lines.append(("New badge: " if badge_titles.size() == 1 else "New badges: ") + ", ".join(badge_titles))
	if delta.has("mode_badge"):
		lines.append("New badge: " + str(delta["mode_badge"]))
	return "\n".join(lines)
