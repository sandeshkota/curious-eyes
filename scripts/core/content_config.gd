extends Resource
## Configure in resources/content_config.tres; no runtime credentials required.
@export var enabled := true
@export var catalog_url := "https://sandeshkota.github.io/curious-eyes-content/catalog.json"
@export_range(1, 168) var refresh_hours := 24
@export_range(1, 128) var max_package_mb := 32
@export_range(32, 2048) var storage_limit_mb := 512
@export_range(0, 5) var retries := 2
