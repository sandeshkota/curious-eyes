extends RefCounted
## Full textures are retained only during a synchronous level-load batch.
## The separate preview LRU stores small textures, never full-size scenery.

const CONTENT_PATHS = preload("res://scripts/core/content_paths.gd")
const CONFIG = preload("res://resources/performance_config.tres")
const METRICS = preload("res://scripts/core/performance_metrics.gd")
static var _batch_depth: int = 0
static var _batch: Dictionary = {}
static var _batch_bytes: int = 0
static var _previews: Dictionary = {}
static var _lru: Array[String] = []
static var _preview_bytes: int = 0

static func estimate_bytes(texture: Texture2D) -> int:
	return int(texture.get_width()) * int(texture.get_height()) * 4

static func begin_level_batch() -> void:
	_batch_depth += 1

static func end_level_batch() -> void:
	_batch_depth = maxi(0, _batch_depth - 1)
	if _batch_depth == 0:
		_batch.clear()
		_batch_bytes = 0

static func exists(path: String, type_hint: String = "Texture2D") -> bool:
	if CONTENT_PATHS.managed(path):
		return FileAccess.file_exists(path)
	return path.begins_with("res://") and ResourceLoader.exists(path, type_hint)

static func full(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _batch.has(path):
		METRICS.count("level_batch_hits")
		return _batch[path]
	if not exists(path):
		return null
	var start := METRICS.begin()
	var texture: Texture2D
	if CONTENT_PATHS.managed(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > 33554432:
			return null
		var bytes := file.get_buffer(file.get_length())
		if not CONTENT_PATHS.png_ok(bytes):
			return null
		var img := Image.new()
		if img.load_png_from_buffer(bytes) != OK:
			return null
		texture = ImageTexture.create_from_image(img)
	else:
		texture = ResourceLoader.load(path, "Texture2D") as Texture2D
	METRICS.record("full_texture", start)
	if texture != null and _batch_depth > 0:
		var bytes := estimate_bytes(texture)
		if _batch_bytes + bytes <= clampi(int(CONFIG.get("level_batch_mb")), 1, 128) * 1048576:
			_batch[path] = texture
			_batch_bytes += bytes
	return texture

static func preview_path(source: String, edge: int) -> String:
	if not source.begins_with("res://assets/") or source.contains("..") or source.begins_with("res://assets/previews/"):
		return ""
	return "res://assets/previews/%s.%d.webp" % [source.trim_prefix("res://assets/"), edge]

static func preview(source: String, requested_edge: int = 384) -> Texture2D:
	if source.is_empty() or not exists(source):
		return null
	var edge := clampi(requested_edge, 128, 1536)
	var key := "%s|%d" % [source, edge]
	if _previews.has(key):
		_lru.erase(key)
		_lru.append(key)
		METRICS.count("preview_hits")
		return _previews[key]
	var start := METRICS.begin()
	var result: Texture2D
	var generated := preview_path(source, edge)
	# In an editor/dev run, prefer a runtime fallback after the source is
	# changed but previews have not been regenerated/reimported yet.
	var fresh := not generated.is_empty()
	if fresh and FileAccess.file_exists(source) and FileAccess.file_exists(generated):
		fresh = FileAccess.get_modified_time(generated) >= FileAccess.get_modified_time(source)
	if fresh and ResourceLoader.exists(generated, "Texture2D"):
		result = ResourceLoader.load(generated, "Texture2D") as Texture2D
		if result != null and maxi(result.get_width(), result.get_height()) > edge:
			result = null
		if result != null:
			METRICS.count("generated_previews")
	if result == null:
		# One visible preview at a time is decoded from the original if there
		# is no offline thumbnail. Do not cache the oversized source.
		var original := full(source)
		if original != null:
			var width := original.get_width()
			var height := original.get_height()
			if maxi(width, height) <= edge:
				result = original
			elif width > 0 and height > 0:
				var img := original.get_image()
				if img != null and not img.is_empty():
					if not img.is_compressed() or img.decompress() == OK:
						var factor := float(edge) / maxi(width, height)
						img.resize(maxi(1, roundi(width * factor)), maxi(1, roundi(height * factor)), Image.INTERPOLATE_LANCZOS)
						result = ImageTexture.create_from_image(img)
			METRICS.count("fallback_previews")
	METRICS.record("preview_load", start)
	if result == null:
		return null
	var bytes := estimate_bytes(result)
	var max_bytes := clampi(int(CONFIG.get("preview_cache_mb")), 1, 64) * 1048576
	var max_entries := clampi(int(CONFIG.get("preview_cache_entries")), 1, 128)
	while not _lru.is_empty() and (_preview_bytes + bytes > max_bytes or _lru.size() >= max_entries):
		var victim: String = _lru.pop_front()
		_preview_bytes -= estimate_bytes(_previews[victim])
		_previews.erase(victim)
		METRICS.count("preview_evictions")
	if bytes <= max_bytes:
		_previews[key] = result
		_lru.append(key)
		_preview_bytes += bytes
	return result

static func clear_previews() -> void:
	_previews.clear()
	_lru.clear()
	_preview_bytes = 0

static func stats() -> Dictionary:
	return {"preview_entries": _previews.size(), "preview_bytes": _preview_bytes,
		"batch_entries": _batch.size(), "batch_bytes": _batch_bytes, "batch_depth": _batch_depth}
