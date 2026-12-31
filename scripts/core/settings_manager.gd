extends Node

signal settings_changed
const DEFAULTS = {"tap_feedback": true, "adaptive_touch": true, "music": true, "sound_effects": true}
var settings: Dictionary = DEFAULTS.duplicate()
var save_path: String = "user://settings_v1.cfg"
var last_error: String = ""

func _ready() -> void:
	if not OS.get_cmdline_args().has("--script"):
		reload_settings()

func enabled(key: String) -> bool:
	return settings.get(key, false) == true

func reload_settings() -> void:
	settings = DEFAULTS.duplicate()
	last_error = ""
	var cfg := ConfigFile.new()
	var err := cfg.load(save_path)
	if err == OK and cfg.get_value("meta", "version", 0) == 1:
		for key in DEFAULTS:
			var value: Variant = cfg.get_value("preferences", key, DEFAULTS[key])
			if value is bool:
				settings[key] = value
	elif err != ERR_FILE_NOT_FOUND:
		last_error = "Settings could not be read. Defaults restored."
	settings_changed.emit()

func set_preference(key: String, value: bool) -> bool:
	if not DEFAULTS.has(key):
		return false
	var next := settings.duplicate()
	next[key] = value
	return _commit(next)

func reset_defaults() -> bool:
	return _commit(DEFAULTS.duplicate())

func _commit(next: Dictionary) -> bool:
	last_error = ""
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	for key in DEFAULTS:
		cfg.set_value("preferences", key, next[key])
	var temp := save_path + ".tmp"
	if cfg.save(temp) != OK or DirAccess.rename_absolute(temp, save_path) != OK:
		last_error = "Couldn't save settings. Please try again."
		return false
	settings = next
	settings_changed.emit()
	return true
