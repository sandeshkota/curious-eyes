extends Resource
## Developer settings. Persisted player preferences still take precedence.
@export var pause_on_focus_loss: bool = true
@export var checkpoint_on_background: bool = true
@export var trim_previews_on_background: bool = true
@export var trim_previews_on_memory_pressure: bool = true
@export var android_memory_callbacks: bool = true
@export var web_visibility_tracking: bool = true
@export var repair_recovered_progress: bool = true
@export_range(1.0, 30.0, 0.5) var save_retry_seconds: float = 3.0
