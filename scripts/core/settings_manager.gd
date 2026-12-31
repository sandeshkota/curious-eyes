extends Node

signal settings_changed
const DEFAULTS = {
	"tap_feedback": true,
	"adaptive_touch": true,
	"music": true,
	"sound_effects": true,
	"miss_feedback": true,
	"reduced_motion": false,
	"large_clues": false,
	"clearer_clues": false,
	"soft_scene": false,
	"break_reminders": false
}
var settings: Dictionary = DEFAULTS.duplicate()
var save_path: String = "user://settings_v1.cfg"
var last_error: String = ""
# Stored beside preferences, not in level progress. Older v1 files default to unseen.
var tutorial_seen_revision: int = 0
var _session_tutorial_revision: int = 0

func _ready() -> void:
	if not OS.get_cmdline_args().has("--script"):
		reload_settings()

func enabled(key: String) -> bool:
	return settings.get(key, false) == true

func reload_settings() -> void:
	settings = DEFAULTS.duplicate()
	tutorial_seen_revision = 0
	_session_tutorial_revision = 0
	last_error = ""
	var cfg := ConfigFile.new()
	var err := cfg.load(save_path)
	if err == OK and cfg.get_value("meta", "version", 0) == 1:
		for key in DEFAULTS:
			var value: Variant = cfg.get_value("preferences", key, DEFAULTS[key])
			if value is bool:
				settings[key] = value
		var revision: Variant = cfg.get_value("onboarding", "seen_revision", 0)
		if revision is int and revision >= 0 and revision <= 1000:
			tutorial_seen_revision = revision
			_session_tutorial_revision = revision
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

func has_seen_tutorial(revision: int) -> bool:
	return maxi(tutorial_seen_revision, _session_tutorial_revision) >= revision


func mark_tutorial_seen(revision: int) -> bool:
	if revision < 1 or revision > 1000:
		return false
	_session_tutorial_revision = maxi(_session_tutorial_revision, revision)
	if tutorial_seen_revision >= revision:
		last_error = ""
		return true
	# On a read-only installation, the session acknowledgement still allows
	# playing; the tutorial may return on a later launch.
	return _commit(settings.duplicate(), revision)


func _commit(next: Dictionary, seen_revision: int = -1) -> bool:
	last_error = ""
	var cfg := ConfigFile.new()
	var revision := tutorial_seen_revision if seen_revision < 0 else maxi(tutorial_seen_revision, seen_revision)
	cfg.set_value("meta", "version", 1)
	cfg.set_value("onboarding", "seen_revision", revision)
	for key in DEFAULTS:
		cfg.set_value("preferences", key, next[key])
	var temp := save_path + ".tmp"
	if cfg.save(temp) != OK or DirAccess.rename_absolute(temp, save_path) != OK:
		last_error = "Couldn't save settings. Please try again."
		return false
	settings = next
	tutorial_seen_revision = revision
	_session_tutorial_revision = maxi(_session_tutorial_revision, revision)
	settings_changed.emit()
	return true
