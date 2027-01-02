extends Node
## Optional read-only HTTPS manifest. No account, credentials or player data.
signal completed(message: String, available: bool)
const INFO = preload("res://scripts/core/release_info.gd")
static var auto_attempted := false
static var latest_message := ""
static var latest_available := false
var _request: HTTPRequest

func check() -> void:
	var data := INFO.manifest()
	var url: Variant = data.get("update_manifest_url", "")
	if not INFO.https_url(url):
		completed.emit("Update checks are not configured.", false)
		return
	if is_instance_valid(_request):
		return
	_request = HTTPRequest.new()
	_request.timeout = 7.0
	_request.body_size_limit = 16384
	_request.max_redirects = 0
	add_child(_request)
	_request.request_completed.connect(_on_result)
	if _request.request(str(url), PackedStringArray(["Accept: application/json"])) != OK:
		_finish("Couldn't check for updates. Try again later.", false)

func _on_result(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_finish("Couldn't check for updates. Try again later.", false)
		return
	var remote: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not remote is Dictionary or not remote.get("version") is String or INFO.version_parts(str(remote.get("version"))).is_empty() or INFO.build_number(remote.get("build")) <= 0:
		_finish("Update information is unavailable.", false)
		return
	var local := INFO.manifest()
	local["version"] = INFO.installed_version()
	if INFO.remote_is_newer(remote, local):
		_finish("Version %s is available." % remote["version"], true)
	else:
		_finish("You're up to date.", false)

func _finish(message: String, available: bool) -> void:
	if is_instance_valid(_request):
		_request.queue_free()
		_request = null
	latest_message = message
	latest_available = available
	completed.emit(message, available)
