extends RefCounted
## Local version metadata and one independent, atomic acknowledgement marker.
const PATH := "res://resources/release_manifest.json"
const SEEN_PATH := "user://release_seen_v1.cfg"
static var notice_shown := false

static func manifest() -> Dictionary:
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return value if value is Dictionary else {}

static func version_parts(value: String) -> Array:
	var pattern := RegEx.new()
	pattern.compile("^(0|[1-9][0-9]{0,5})\\.(0|[1-9][0-9]{0,5})\\.(0|[1-9][0-9]{0,5})(?:-([A-Za-z0-9.-]{1,32}))?$")
	var result := pattern.search(value)
	if result == null:
		return []
	return [int(result.get_string(1)), int(result.get_string(2)), int(result.get_string(3)), result.get_string(4)]

static func compare_version(a: String, b: String) -> int:
	var av := version_parts(a)
	var bv := version_parts(b)
	if av.is_empty() or bv.is_empty():
		return 0
	for i in range(3):
		if av[i] != bv[i]:
			return 1 if av[i] > bv[i] else -1
	if av[3] == bv[3]:
		return 0
	if str(av[3]).is_empty():
		return 1
	if str(bv[3]).is_empty():
		return -1
	# Development suffixes are not a release ordering protocol.
	return 0

static func build_number(value: Variant) -> int:
	if not (value is int or value is float):
		return 0
	if not is_finite(float(value)) or float(value) != floorf(float(value)) or float(value) < 1.0 or float(value) > 2100000000.0:
		return 0
	return int(value)

static func installed_version() -> String:
	var project := str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	return project if not project.is_empty() else str(manifest().get("version", ""))

static func is_production() -> bool:
	return manifest().get("channel") == "production" and not OS.is_debug_build()

static func remote_is_newer(remote: Variant, local: Dictionary) -> bool:
	if not remote is Dictionary:
		return false
	var version: Variant = remote.get("version")
	if not version is String:
		return false
	var parts := version_parts(version)
	var own := str(local.get("version", ""))
	if parts.is_empty() or not str(parts[3]).is_empty() or version_parts(own).is_empty():
		return false
	var build := build_number(remote.get("build"))
	var previous := build_number(local.get("build"))
	var comparison := compare_version(version, own)
	# A release must also advance Android's monotonically increasing code.
	return build > 0 and previous > 0 and build > previous and comparison >= 0

static func load_seen(path: String = SEEN_PATH) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return {}
	var version := str(cfg.get_value("release", "version", ""))
	var build := build_number(cfg.get_value("release", "build", 0))
	return {"version": version, "build": build} if not version_parts(version).is_empty() and build > 0 else {}

static func record_seen(data: Dictionary, path: String = SEEN_PATH) -> bool:
	var version := str(data.get("version", ""))
	var build := build_number(data.get("build"))
	if version_parts(version).is_empty() or build <= 0:
		return false
	var cfg := ConfigFile.new()
	cfg.set_value("release", "version", version)
	cfg.set_value("release", "build", build)
	var temp := path + ".tmp"
	if cfg.save(temp) != OK:
		return false
	if DirAccess.rename_absolute(temp, path) != OK:
		DirAccess.remove_absolute(temp)
		return false
	return true

static func should_show(data: Dictionary, previous: Dictionary) -> bool:
	if not data.get("show_whats_new", false) or data.get("channel") != "production" or previous.is_empty():
		return false
	var notes: Variant = data.get("notes")
	return notes is Array and not notes.is_empty() and remote_is_newer(data, previous)

static func notes_text(data: Dictionary) -> String:
	var lines: PackedStringArray = []
	var notes: Variant = data.get("notes", [])
	if notes is Array:
		for value in notes.slice(0, 8):
			if value is String and not value.strip_edges().is_empty():
				lines.append("• " + value.substr(0, 180))
	return "\n".join(lines)

static func https_url(value: Variant) -> bool:
	if not value is String or value.length() > 2048:
		return false
	var pattern := RegEx.new()
	pattern.compile("^https://[A-Za-z0-9][A-Za-z0-9.-]*(?::[0-9]{1,5})?(?:[/?#][^\\s]*)?$")
	return pattern.search(value) != null
