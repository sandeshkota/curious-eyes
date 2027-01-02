extends Resource
## Developer configuration. No network or account is required.
@export var enabled: bool = true
@export var automatic_backups_enabled: bool = true
@export_range(1, 20, 1) var max_recovery_points: int = 5
@export_range(0, 1440, 1) var automatic_interval_minutes: int = 60
@export_range(65536, 8388608, 65536) var max_backup_bytes: int = 4194304
