extends RefCounted
## Data-only format v1: ordinary ZIP_STORED entries, no compression, encryption,
## descriptors, ZIP64, directories, scripts or path extraction via ZIPReader.
const ROOT := "user://downloaded_content"
const PROTOCOL := 1
const MAX_IMAGE_EDGE := 4096
const MAX_IMAGE_PIXELS := 8388608
const MAX_ENTRIES := 256
const VALIDATOR = preload("res://scripts/core/level_validator.gd")

const PATHS = preload("res://scripts/core/content_paths.gd")
static func hash_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()

static func entries(bytes: PackedByteArray, limit: int) -> Dictionary:
	if bytes.size() > limit or bytes.size() < 30:
		return {}
	var result := {}
	var pos := 0
	# Read only local entries with exact bounded stored sizes. Central directory
	# is never trusted for extraction or allocation.
	while pos + 4 <= bytes.size() and bytes.decode_u32(pos) == 0x04034b50:
		if pos + 30 > bytes.size() or result.size() >= MAX_ENTRIES:
			return {}
		var flags := bytes.decode_u16(pos + 6)
		var n := bytes.decode_u16(pos + 26)
		var extra := bytes.decode_u16(pos + 28)
		var size := bytes.decode_u32(pos + 18)
		if flags != 0 or bytes.decode_u16(pos + 8) != 0 or size != bytes.decode_u32(pos + 22) or n < 1 or n > 100 or extra != 0:
			return {}
		var start := pos + 30 + n
		if start > bytes.size() or size > bytes.size() - start or size == 0:
			return {}
		var name := bytes.slice(pos + 30, start).get_string_from_ascii()
		if result.has(name) or (name != "level.json" and not PATHS.asset_name(name)):
			return {}
		var body := bytes.slice(start, start + size)
		if name == "level.json":
			if size > 1048576:
				return {}
		elif not PATHS.png_ok(body) or hash_bytes(body) != name.trim_prefix("assets/").trim_suffix(".png"):
			return {}
		result[name] = body
		pos = start + size
	if not result.has("level.json") or pos + 4 > bytes.size() or bytes.decode_u32(pos) != 0x02014b50:
		return {}
	return result

static func referenced(data: Dictionary) -> Array:
	var refs: Array = []
	if data.get("background") != null:
		refs.append(data["background"])
	for key in ["targets", "decorations"]:
		var rows: Variant = data.get(key, [])
		if not rows is Array or rows.size() > 100:
			return [null]
		for row in rows:
			if not row is Dictionary:
				return [null]
			if row.has("sprite"):
				if not row["sprite"] is Dictionary:
					return [null]
				refs.append(row["sprite"].get("path"))
	return refs

static func rewrite(data: Dictionary, root: String) -> bool:
	for path in referenced(data):
		if not PATHS.asset_name(path) or not FileAccess.file_exists(root + "/" + path):
			return false
	if data.get("background") != null:
		data["background"] = root + "/" + data["background"]
	for key in ["targets", "decorations"]:
		for row in data.get(key, []):
			if row.has("sprite"):
				row["sprite"]["path"] = root + "/" + row["sprite"]["path"]
	return true

static func remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file in dir.get_files():
		dir.remove(file)
	for child in dir.get_directories():
		if not dir.is_link(child):
			remove_tree(path + "/" + child)
		else:
			dir.remove(child)
	DirAccess.remove_absolute(path)

static func write(path: String, bytes: PackedByteArray) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.flush()
	var ok := f.get_error() == OK
	f.close()
	return ok

static func atomic_json(path: String, value: Variant) -> bool:
	var temp := path + ".tmp"
	if not write(temp, JSON.stringify(value).to_utf8_buffer()):
		return false
	if DirAccess.rename_absolute(temp, path) != OK:
		return false
	if OS.has_feature("web"):
		JavaScriptBridge.force_fs_sync()
	return true

static func read_json(path: String, maximum: int = 1048576) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > maximum:
		return null
	return JSON.parse_string(f.get_as_text())

static func install(bytes: PackedByteArray, entry: Dictionary, limit: int) -> String:
	var id: Variant = entry.get("id")
	var hash: Variant = entry.get("sha256")
	if not PATHS.ident(id) or not PATHS.digest(hash) or bytes.size() != int(entry.get("bytes", 0)) or bytes.size() > limit or hash_bytes(bytes) != hash:
		return ""
	var files := entries(bytes, limit)
	if files.is_empty():
		return ""
	var data: Variant = JSON.parse_string(files["level.json"].get_string_from_utf8())
	if not data is Dictionary or data.get("id") != id:
		return ""
	var refs := referenced(data)
	var expected := {"level.json": true}
	for path in refs:
		if not PATHS.asset_name(path) or not files.has(path):
			return ""
		expected[path] = true
	if expected.size() != files.size():
		return ""
	var scene: Variant = data.get("scene_size")
	if not scene is Dictionary or not PATHS.whole(scene.get("width"), 1, 8192) or not PATHS.whole(scene.get("height"), 1, 8192):
		return ""
	var root: String = ROOT + "/" + str(id) + "/" + str(hash)
	# Never destroy an active installation; an identical package is reusable.
	if FileAccess.file_exists(root + "/ready.json"):
		if not read_installed(id, hash).is_empty():
			return root + "/level.json"
	remove_tree(root)
	if DirAccess.make_dir_recursive_absolute(root + "/assets") != OK:
		return ""
	for name in files:
		if name == "level.json":
			continue
		if not write(root + "/" + name, files[name]):
			remove_tree(root)
			return ""
	if not rewrite(data, root) or not VALIDATOR.validate_level(data, id).is_empty():
		remove_tree(root)
		return ""
	if not atomic_json(root + "/level.json", data) or not atomic_json(root + "/ready.json", {"id": id, "sha256": hash, "level_sha256": FileAccess.get_sha256(root + "/level.json")}):
		remove_tree(root)
		return ""
	return root + "/level.json"

static func read_installed(id: String, hash: String) -> String:
	if not PATHS.ident(id) or not PATHS.digest(hash):
		return ""
	var root: String = ROOT + "/" + str(id) + "/" + str(hash)
	var marker: Variant = read_json(root + "/ready.json", 1024)
	if not marker is Dictionary or marker.get("id") != id or marker.get("sha256") != hash:
		return ""
	if not PATHS.digest(marker.get("level_sha256")) or FileAccess.get_sha256(root + "/level.json") != marker["level_sha256"]:
		return ""
	var data: Variant = read_json(root + "/level.json")
	if not data is Dictionary or data.get("id") != id:
		return ""
	for path in referenced(data):
		if not path is String or not PATHS.managed(path) or not path.begins_with(root + "/assets/") or not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != path.get_file().trim_suffix(".png"):
			return ""
	return root + "/level.json"
