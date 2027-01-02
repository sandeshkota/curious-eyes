extends Node
## One request at a time. The content server is read-only; no player data sent.
signal changed
signal status_changed(message: String)
signal download_progress(received: int, total: int)
const PACKAGE = preload("res://scripts/core/content_package.gd")
const PATHS = preload("res://scripts/core/content_paths.gd")
const CONFIG = preload("res://resources/content_config.tres")
const WORLD_CODES = preload("res://scripts/core/world_codes.gd")
const SHARE_IDS = preload("res://scripts/core/world_share_ids.gd")
const ROOT := PACKAGE.ROOT
const CATALOG_LIMIT := 1048576
var catalog: Array[Dictionary] = []
var saved_worlds: Array[Dictionary] = []
var installed := {}
var previous := {}
var manager: Node
var request: HTTPRequest
var pending: Array[Dictionary] = []
var active: Dictionary = {}
var catalog_request := false
var last_refresh := 0.0
var attempt := 0
var message := ""
var allowed := true

func supported() -> bool:
	return CONFIG.enabled

func network_available() -> bool:
	return supported() and allowed and CONFIG.catalog_url.begins_with("https://") and CONFIG.catalog_url.ends_with("/catalog.json") and not CONFIG.catalog_url.contains("?") and not CONFIG.catalog_url.contains("#")

func initialize(owner_manager: Node) -> void:
	manager = owner_manager
	if not supported():
		return
	DirAccess.make_dir_recursive_absolute(ROOT)
	var prefs: Variant = PACKAGE.read_json(ROOT + "/preferences.json", 1024)
	if prefs is Dictionary and prefs.get("allowed") is bool:
		allowed = prefs["allowed"]
	var saved: Variant = PACKAGE.read_json(ROOT + "/catalog.json", CATALOG_LIMIT)
	var checked := parse_catalog(saved)
	if checked.get("ok", false):
		catalog.assign(checked["categories"])
		last_refresh = float(FileAccess.get_modified_time(ROOT + "/catalog.json"))
	var snapshot := parse_catalog(PACKAGE.read_json(ROOT + "/library.json", 4194304), true)
	if snapshot.get("ok", false):
		saved_worlds.assign(snapshot["categories"])
	var old: Variant = PACKAGE.read_json(ROOT + "/previous.json")
	if old is Dictionary:
		for id in old:
			if PATHS.ident(id) and PATHS.digest(old[id]):
				previous[id] = old[id]
	var state: Variant = PACKAGE.read_json(ROOT + "/installed.json")
	if state is Dictionary:
		for id in state:
			if PATHS.ident(id) and PATHS.digest(state[id]) and not PACKAGE.read_installed(id, state[id]).is_empty():
				installed[id] = state[id]
			elif PATHS.ident(id) and previous.has(id) and not PACKAGE.read_installed(id, previous[id]).is_empty():
				installed[id] = previous[id]
	# Clean interrupted installations without deleting committed revisions.
	var dir := DirAccess.open(ROOT)
	if dir != null:
		for id in dir.get_directories():
			if not PATHS.ident(id):
				continue
			var versions := DirAccess.open(ROOT + "/" + id)
			if versions == null:
				continue
			for hash in versions.get_directories():
				if PATHS.digest(hash) and not FileAccess.file_exists(ROOT + "/" + id + "/" + hash + "/ready.json"):
					PACKAGE.remove_tree(ROOT + "/" + id + "/" + hash)
	publish_registry()

static func parse_catalog(value: Variant, library: bool = false) -> Dictionary:
	if not value is Dictionary or not PATHS.whole(value.get("schema_version"), 1, 1) or not PATHS.whole(value.get("protocol"), 1, PACKAGE.PROTOCOL):
		return {}
	var worlds: Variant = value.get("categories")
	if not worlds is Array or worlds.size() > (500 if library else 100):
		return {}
	var result: Array[Dictionary] = []
	var ids := {}
	var codes := {}
	var aliases := {}
	var total := 0
	for raw in worlds:
		if not raw is Dictionary or not PATHS.ident(raw.get("id")) or not PATHS.short_text(raw.get("name"), 100) or ids.has(raw["id"]):
			return {}
		if not raw.get("enabled", true) is bool or not raw.get("description", "") is String or raw.get("description", "").length() > 1000:
			return {}
		ids[raw["id"]] = true
		var levels: Variant = raw.get("levels")
		if not levels is Array or levels.is_empty() or levels.size() > (500 if library else 100):
			return {}
		var cat := {"id": raw["id"], "name": raw["name"], "description": raw.get("description", ""), "enabled": raw.get("enabled", true), "remote_content": true, "daily_challenge_enabled": false, "levels": []}
		if raw.has("share_id"):
			if not SHARE_IDS.valid(raw["share_id"]) or aliases.has(raw["share_id"]):
				return {}
			aliases[raw["share_id"]] = true
			cat["share_id"] = raw["share_id"]
		if raw.has("unlock_code_hash"):
			if not WORLD_CODES.valid_digest(raw["unlock_code_hash"]) or codes.has(raw["unlock_code_hash"]):
				return {}
			codes[raw["unlock_code_hash"]] = true
			cat["unlock_code_hash"] = raw["unlock_code_hash"]
		for row in levels:
			total += 1
			if total > (10000 if library else 2000) or not row is Dictionary or not PATHS.ident(row.get("id")) or ids.has(row["id"]):
				return {}
			if not PATHS.short_text(row.get("name"), 100) or not PATHS.digest(row.get("sha256")) or not PATHS.whole(row.get("bytes"), 1, 134217728) or not row.get("enabled", true) is bool:
				return {}
			ids[row["id"]] = true
			var entry := {"id": row["id"], "name": row["name"], "sha256": row["sha256"], "bytes": int(row["bytes"]), "enabled": row.get("enabled", true), "remote_content": true, "daily_challenge_enabled": false, "path": ""}
			var thumb: Variant = row.get("thumbnail", "")
			if thumb is String and not thumb.is_empty() and thumb.length() <= 12000:
				var raw_thumb := Marshalls.base64_to_raw(thumb)
				if PATHS.png_ok(raw_thumb, 96, 9216):
					entry["thumbnail"] = thumb
			entry["package"] = "worlds/%s/levels/%s_%s.zip" % [cat["id"], entry["id"], entry["sha256"]]
			cat["levels"].append(entry)
		result.append(cat)
	return {"ok": true, "categories": result}

# My Worlds membership is determined by at least one verified installed level.
# Catalog membership is independent; a refresh must never add uninstalled worlds.
func has_downloaded_world(cat: Dictionary) -> bool:
	for row in cat.get("levels", []):
		if not str(row.get("path", "")).is_empty() and installed.has(row.get("id", "")):
			return true
	return false

func world_download_info(category_id: String) -> Dictionary:
	var cat: Dictionary = manager.get_category(category_id)
	var count := 0
	var installed_count := 0
	var missing := 0
	var bytes := 0
	var stored := 0
	for row in cat.get("levels", []):
		if not row.get("enabled", true):
			continue
		count += 1
		var ready := not str(row.get("path", "")).is_empty()
		if ready:
			installed_count += 1
			stored += storage_bytes(ROOT + "/" + str(row["id"]))
		if not row.get("retired", false) and (not ready or row.get("update_available", false)):
			missing += 1
			bytes += int(row.get("bytes", 0))
	return {"count": count, "installed": installed_count, "missing": missing, "bytes": bytes, "stored": stored}

func publish_registry() -> void:
	if not is_instance_valid(manager):
		return
	var taken := {}
	var codes := {}
	var aliases := {}
	for cat in manager._categories:
		taken[cat["id"]] = true
		if cat.has("unlock_code_hash"):
			codes[cat["unlock_code_hash"]] = true
		if SHARE_IDS.valid(cat.get("share_id")):
			aliases[cat["share_id"]] = true
		for row in cat["levels"]:
			taken[row["id"]] = true
	var candidates: Array[Dictionary] = []
	var by_id := {}
	var current_level_ids := {}
	for raw in catalog:
		for row in raw["levels"]:
			current_level_ids[row["id"]] = true
		var copy := raw.duplicate(true)
		candidates.append(copy)
		by_id[copy["id"]] = copy
	# Retain installed, unpublished levels for offline use and deletion.
	# Never advertise retired entries as downloadable; a moved level follows
	# its current catalog owner. Progress continues to use internal level IDs.
	for old in saved_worlds:
		var retired: Array = []
		for row in old["levels"]:
			if installed.has(row["id"]) and not current_level_ids.has(row["id"]):
				var item: Dictionary = row.duplicate(true)
				item["retired"] = true
				retired.append(item)
		if retired.is_empty():
			continue
		if by_id.has(old["id"]):
			by_id[old["id"]]["levels"].append_array(retired)
		else:
			var copy := old.duplicate(true)
			copy["levels"] = retired
			copy["catalog_retired"] = true
			candidates.append(copy)
			by_id[copy["id"]] = copy
	var remote: Array[Dictionary] = []
	# Explicit aliases in a valid publisher catalog are reserved before
	# legacy fallback IDs. Never overwrite a bundled identifier.
	var accepted_aliases := aliases.duplicate()
	for cat in candidates:
		var collision := taken.has(cat["id"]) or codes.has(cat.get("unlock_code_hash", ""))
		var alias: Variant = cat.get("share_id")
		collision = collision or (SHARE_IDS.valid(alias) and accepted_aliases.has(alias))
		for row in cat["levels"]:
			collision = collision or taken.has(row["id"])
		if collision:
			continue
		if SHARE_IDS.valid(alias):
			accepted_aliases[alias] = true
		taken[cat["id"]] = true
		if cat.has("unlock_code_hash"):
			codes[cat["unlock_code_hash"]] = true
		for row in cat["levels"]:
			taken[row["id"]] = true
			var id: String = row["id"]
			row["path"] = PACKAGE.read_installed(id, str(installed.get(id, "")))
			row["update_available"] = not row.get("retired", false) and not row["path"].is_empty() and installed.get(id) != row["sha256"]
		remote.append(cat)
	SHARE_IDS.assign_missing(remote, aliases)
	manager._remote_categories = remote
	# Store only installed world metadata (not duplicate thumbnail images).
	# The normal catalog and installed indexes remain separate.
	var snapshots: Array[Dictionary] = []
	for cat in remote:
		if not has_downloaded_world(cat):
			continue
		var saved := cat.duplicate(true)
		saved.erase("catalog_retired")
		for row in saved["levels"]:
			row.erase("thumbnail")
			row.erase("retired")
			row.erase("update_available")
			row.erase("path")
		snapshots.append(saved)
	if snapshots != saved_worlds:
		var value := {"schema_version": 1, "protocol": 1, "categories": snapshots}
		if PACKAGE.atomic_json(ROOT + "/library.json", value):
			saved_worlds = snapshots
		else:
			push_warning("Curious Eyes could not save downloaded world metadata.")
	changed.emit()

func set_allowed(value: bool) -> void:
	if not supported() or not PACKAGE.atomic_json(ROOT + "/preferences.json", {"allowed": value}):
		return
	allowed = value
	if not allowed:
		cancel()
	changed.emit()

func say(value: String) -> void:
	message = value
	status_changed.emit(message)

func busy() -> bool:
	return is_instance_valid(request) or not active.is_empty() or catalog_request

func refresh(force: bool = false) -> void:
	if not network_available() or busy():
		return
	if not force and (DisplayServer.get_name() == "headless" or (Time.get_unix_time_from_system() >= last_refresh and Time.get_unix_time_from_system() - last_refresh < CONFIG.refresh_hours * 3600)):
		return
	catalog_request = true
	say("Checking for new worlds…")
	_start_request(CONFIG.catalog_url, CATALOG_LIMIT)

func _start_request(url: String, limit: int) -> void:
	request = HTTPRequest.new()
	request.timeout = 45.0
	request.max_redirects = 0
	request.body_size_limit = limit
	request.accept_gzip = false
	add_child(request)
	var source := request
	request.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, body: PackedByteArray):
		if request == source:
			_received(result, code, headers, body))
	set_process(true)
	if request.request(url, PackedStringArray(["Accept: application/octet-stream, application/json"])) != OK:
		_received(HTTPRequest.RESULT_REQUEST_FAILED, 0, [], PackedByteArray())

func _process(_delta: float) -> void:
	if is_instance_valid(request) and not active.is_empty():
		download_progress.emit(request.get_downloaded_bytes(), int(active["bytes"]))

func _received(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if is_instance_valid(request):
		request.queue_free()
	request = null
	set_process(false)
	var ok := result == HTTPRequest.RESULT_SUCCESS and code == 200
	if catalog_request:
		catalog_request = false
		var value: Variant = JSON.parse_string(body.get_string_from_utf8()) if ok else null
		var checked := parse_catalog(value)
		if not ok:
			push_warning("Content catalog HTTP failure: result=%d HTTP=%d bytes=%d" % [result, code, body.size()])
			say("Couldn't refresh worlds (network error). Downloaded content is still available.")
			changed.emit()
			return
		if not checked.get("ok", false):
			push_warning("Content catalog invalid: bytes=%d" % body.size())
			say("Couldn't refresh worlds (invalid catalog). Downloaded content is still available.")
			changed.emit()
			return
		if not PACKAGE.atomic_json(ROOT + "/catalog.json", value):
			say("Couldn't save the world list. Check storage.")
			changed.emit()
			return
		catalog.assign(checked["categories"])
		last_refresh = Time.get_unix_time_from_system()
		say("World list is up to date.")
		publish_registry()
		manager.registry_loaded.emit()
		return
	if active.is_empty():
		return
	if not ok and attempt < CONFIG.retries:
		attempt += 1
		say("Retrying download…")
		_start_download()
		return
	var path := PACKAGE.install(body, active, package_limit()) if ok else ""
	if path.is_empty():
		pending.clear()
		active.clear()
		say("Download failed or package is invalid. Try again.")
		changed.emit()
		return
	var next := installed.duplicate()
	next[active["id"]] = active["sha256"]
	var backups := previous.duplicate()
	if installed.has(active["id"]) and installed[active["id"]] != active["sha256"]:
		backups[active["id"]] = installed[active["id"]]
	if not PACKAGE.atomic_json(ROOT + "/previous.json", backups) or not PACKAGE.atomic_json(ROOT + "/installed.json", next):
		pending.clear()
		active.clear()
		say("Couldn't save the download. Check free storage.")
		changed.emit()
		return
	installed = next
	previous = backups
	active.clear()
	publish_registry()
	if pending.is_empty():
		say("Download complete. Ready to play!")
		changed.emit()
	else:
		_next()

func package_limit() -> int:
	return clampi(CONFIG.max_package_mb, 1, 128) * 1048576

func storage_bytes(path: String = ROOT) -> int:
	var dir := DirAccess.open(path)
	if dir == null:
		return 0
	var total := 0
	for file in dir.get_files():
		var f := FileAccess.open(path + "/" + file, FileAccess.READ)
		if f != null:
			total += f.get_length()
	for sub in dir.get_directories():
		if not dir.is_link(sub):
			total += storage_bytes(path + "/" + sub)
	return total

func download(category_id: String, level_id: String = "") -> void:
	if not network_available() or busy():
		say("Downloads are unavailable or already running.")
		return
	var cat: Dictionary = manager.get_category(category_id)
	if not cat.get("remote_content", false) or not manager.is_category_available(cat):
		return
	for row in cat["levels"]:
		if row.get("enabled", true) and not row.get("retired", false) and (level_id.is_empty() or row["id"] == level_id) and (row["path"].is_empty() or row.get("update_available", false)):
			pending.append(row)
	if pending.is_empty():
		say("All selected levels are downloaded.")
		return
	_next()

func _next() -> void:
	if pending.is_empty():
		return
	active = pending.pop_front()
	attempt = 0
	var bytes := int(active["bytes"])
	var directory := DirAccess.open(ROOT)
	var free := directory.get_space_left() if directory != null and not OS.has_feature("web") else 0
	if bytes > package_limit() or storage_bytes() + bytes * 2 > CONFIG.storage_limit_mb * 1048576 or (free > 0 and free < bytes * 2 + 10485760):
		cancel()
		say("Not enough download storage, or package exceeds the size limit.")
		return
	say("Downloading " + str(active["name"]) + "…")
	_start_download()
	changed.emit()

func _start_download() -> void:
	_start_request(CONFIG.catalog_url.trim_suffix("catalog.json") + str(active["package"]), mini(package_limit(), int(active["bytes"])))

func cancel() -> void:
	if is_instance_valid(request):
		request.cancel_request()
		request.queue_free()
	request = null
	pending.clear()
	active.clear()
	catalog_request = false
	set_process(false)
	say("Download/check cancelled.")
	changed.emit()

func delete_world(category_id: String) -> bool:
	if busy() or not supported():
		return false
	var cat: Dictionary = manager.get_category(category_id)
	if not cat.get("remote_content", false):
		return false
	var next := installed.duplicate()
	for row in cat["levels"]:
		next.erase(row["id"])
	var backups := previous.duplicate()
	for row in cat["levels"]:
		backups.erase(row["id"])
	if not PACKAGE.atomic_json(ROOT + "/installed.json", next):
		return false
	installed = next
	previous = backups
	PACKAGE.atomic_json(ROOT + "/previous.json", previous)
	for row in cat["levels"]:
		PACKAGE.remove_tree(ROOT + "/" + str(row["id"]))
	preload("res://scripts/core/texture_service.gd").clear_previews()
	publish_registry()
	if OS.has_feature("web"):
		JavaScriptBridge.force_fs_sync()
	return true

func delete_all() -> bool:
	if busy() or not supported() or not PACKAGE.atomic_json(ROOT + "/installed.json", {}):
		return false
	installed.clear()
	previous.clear()
	PACKAGE.atomic_json(ROOT + "/previous.json", previous)
	var dir := DirAccess.open(ROOT)
	if dir != null:
		for id in dir.get_directories():
			if PATHS.ident(id):
				PACKAGE.remove_tree(ROOT + "/" + id)
	preload("res://scripts/core/texture_service.gd").clear_previews()
	publish_registry()
	if OS.has_feature("web"):
		JavaScriptBridge.force_fs_sync()
	return true
