extends RefCounted
## Local, in-memory measurements. No analytics or background sampling.

static var _timings: Dictionary = {}
static var _counts: Dictionary = {}
static var _first_home_ms: float = -1.0

static func begin() -> int:
	return Time.get_ticks_usec()

static func record(key: String, start: int) -> void:
	var elapsed := maxf(0.0, (Time.get_ticks_usec() - start) / 1000.0)
	var row: Dictionary = _timings.get(key, {"count": 0, "last_ms": 0.0, "max_ms": 0.0, "total_ms": 0.0})
	row.count += 1
	row.last_ms = elapsed
	row.max_ms = maxf(row.max_ms, elapsed)
	row.total_ms += elapsed
	_timings[key] = row

static func count(key: String, amount: int = 1) -> void:
	_counts[key] = int(_counts.get(key, 0)) + amount

static func home_ready() -> void:
	if _first_home_ms < 0:
		_first_home_ms = Time.get_ticks_usec() / 1000.0

static func snapshot() -> Dictionary:
	return {"first_home_ms": _first_home_ms, "timings": _timings.duplicate(true), "counts": _counts.duplicate(true)}

static func runtime_snapshot() -> Dictionary:
	# Rendering counters may be unsupported in headless/Web; they are estimates,
	# not total native/driver memory. Sample only on explicit request.
	return {"platform": OS.get_name(), "renderer": RenderingServer.get_current_rendering_method(),
		"fps": Engine.get_frames_per_second(),
		"static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"texture_mb": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))}

static func reset() -> void:
	_timings.clear()
	_counts.clear()
	_first_home_ms = -1.0
