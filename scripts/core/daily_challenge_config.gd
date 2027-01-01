extends Resource
## Shared challenge rules. Never use player progression or local mode as a seed.
@export var enabled: bool = true
@export_range(1, 100000, 1) var revision: int = 1
@export_range(0, 100, 1) var target_count: int = 20
@export_range(1, 100, 1) var minimum_targets: int = 1
@export_range(0, 20, 1) var hint_limit: int = 3
@export_enum("original", "relaxed", "explorer", "expert") var difficulty: String = "explorer"
@export var eligible_categories: PackedStringArray = []
@export var rewards_enabled: bool = true
@export var achievements: Array[Dictionary] = [
	{"id": "daily_first", "title": "Daily Explorer", "metric": "days", "goal": 1},
	{"id": "daily_week", "title": "Seven Discoveries", "metric": "days", "goal": 7},
	{"id": "daily_streak_3", "title": "Curious Trio", "metric": "streak", "goal": 3},
	{"id": "daily_streak_7", "title": "Week of Wonder", "metric": "streak", "goal": 7},
	{"id": "daily_month", "title": "Daily Master", "metric": "days", "goal": 30}
]
