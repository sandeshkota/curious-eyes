extends Resource
## Independent of gameplay/comfort configuration. Previews never alter the scene textures.

@export_range(128, 1024, 1) var tile_preview_edge: int = 384
@export_range(256, 1536, 1) var home_preview_edge: int = 768
@export_range(1, 128, 1) var preview_cache_entries: int = 32
@export_range(1, 64, 1) var preview_cache_mb: int = 12
@export_range(1, 8, 1) var previews_per_frame: int = 2
@export_range(0, 256, 1) var preview_overscan: int = 48
@export_range(1, 128, 1) var level_batch_mb: int = 48
@export_range(0, 120, 1) var mobile_max_fps: int = 60
@export var diagnostics_enabled: bool = true
