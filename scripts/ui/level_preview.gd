extends RefCounted
## Shared lightweight registry preview metadata.

static func read(path: String, expected_id: String) -> Dictionary:
	if path.is_empty() or expected_id.is_empty() or not FileAccess.file_exists(path):
		push_warning("Level preview file unavailable: " + path)
		return {}

	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("Unable to open level preview: " + path)
		return {}

	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	file.close()

	if error != OK or not json.data is Dictionary:
		push_warning("Invalid level preview JSON: " + path)
		return {}

	var data: Dictionary = json.data
	var number: Variant = data.get("level_number", null)
	var title: Variant = data.get("name", null)
	if data.get("id") != expected_id:
		push_warning("Level preview ID mismatch: " + path)
		return {}
	if not (number is int or number is float) or number < 1 or number != floor(number):
		push_warning("Invalid level preview number: " + path)
		return {}
	if not title is String or title.strip_edges().is_empty():
		push_warning("Invalid level preview name: " + path)
		return {}

	var modes = preload("res://resources/gameplay_modes.tres")
	var mode: String = modes.selected(SettingsManager.gameplay_mode)
	var session: Dictionary = ProgressManager.session_for(data, mode)
	var effective: Dictionary = modes.effective_level(data, mode) if data.get("targets") is Array else {}
	var background: Variant = data.get("background", "")
	return {
		"level_number": int(number),
		"name": title,
		"background": background if background is String else "",
		"session": session,
		"target_count": session["layout"].size() if not session.is_empty() and not session["layout"].is_empty() else (preload("res://scripts/core/replay_layout.gd").count(effective) if not effective.is_empty() else 0)
	}

