extends Resource
## Local player statistics; not analytics or an online leaderboard.
@export var enabled: bool = true
@export var records_enabled: bool = true
@export var show_personal_best_on_completion: bool = true
@export_range(1, 2000, 1) var max_records: int = 500
