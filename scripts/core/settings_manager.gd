extends Node

signal settings_changed
const PERFORMANCE_CONFIG = preload("res://resources/performance_config.tres")
const AUDIO_MANAGER = preload("res://scripts/core/audio_manager.gd")
const VOLUME_DEFAULTS = {"music": 0.35, "sound_effects": 0.55}
const DEFAULTS = {
	"dark_mode": false,
	"tap_feedback": true,
	"adaptive_touch": true,
	"music": true,
	"sound_effects": true,
	"miss_sound": false,
	"miss_feedback": true,
	"reduced_motion": false,
	"large_clues": false,
	"clearer_clues": false,
	"soft_scene": false,
	"break_reminders": false
}
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const MODES = preload("res://resources/gameplay_modes.tres")
const PRESENTATION = preload("res://scripts/ui/presentation_sizes.gd")
const FPS_OPTIONS = [0, 30, 60, 90, 120]
var interface_size: String = "medium"
var hidden_settings_unlocked: bool = false
var fps_cap: int = 0
var _normal_max_fps: int = 0
var gameplay_mode: String = "classic"
var difficulty_mode: String = "original"
var settings: Dictionary = DEFAULTS.duplicate()
var volumes: Dictionary = VOLUME_DEFAULTS.duplicate()
var audio_manager: Node
var save_path: String = "user://settings_v1.cfg"
var last_error: String = ""
# Stored beside preferences, not in level progress. Older v1 files default to unseen.
var tutorial_seen_revision: int = 0
var _session_tutorial_revision: int = 0

func _ready() -> void:
	_normal_max_fps = Engine.max_fps
	if not OS.get_cmdline_args().has("--script"):
		reload_settings()
	_apply_fps_cap()
	audio_manager = AUDIO_MANAGER.new()
	audio_manager.name = "AudioManager"
	audio_manager.settings_manager = self
	add_child(audio_manager)

func enabled(key: String) -> bool:
	return settings.get(key, false) == true

func volume(key: String) -> float:
	return float(volumes.get(key, 0.0))


func set_volume(key: String, value: float) -> bool:
	if not VOLUME_DEFAULTS.has(key) or not is_finite(value) or value < 0.0 or value > 1.0:
		return false
	var next := volumes.duplicate()
	next[key] = value
	return _commit(settings.duplicate(), -1, next)


func play_effect(event_id: String) -> bool:
	return audio_manager.play_effect(event_id) if is_instance_valid(audio_manager) else false


func set_difficulty(mode: String) -> bool:
	if not DIFFICULTY.valid_mode(mode):
		return false
	return _commit(settings.duplicate(), -1, {}, mode)

func set_gameplay_mode(mode: String) -> bool:
	if not mode in MODES.available_ids():
		return false
	return _commit(settings.duplicate(), -1, {}, "", mode)

func set_interface_size(value: String) -> bool:
	if not value in PRESENTATION.IDS:
		return false
	var next := settings.duplicate()
	next["large_clues"] = value == "large"
	return _commit(next, -1, {}, "", "", {"size": value})

func set_hidden_settings_unlocked(value: bool) -> bool:
	# Relocking also returns experimental preferences to the regular defaults.
	var extra := {"hidden": value}
	if not value:
		extra["fps"] = 0
	return _commit(settings.duplicate(), -1, {}, "", "", extra)

func set_fps_cap(value: int) -> bool:
	if not hidden_settings_unlocked or not value in FPS_OPTIONS:
		return false
	return _commit(settings.duplicate(), -1, {}, "", "", {"fps": value})

func _apply_fps_cap() -> void:
	if hidden_settings_unlocked and fps_cap > 0:
		Engine.max_fps = fps_cap
	else:
		var mobile_cap := clampi(int(PERFORMANCE_CONFIG.mobile_max_fps), 0, 120)
		Engine.max_fps = mini(_normal_max_fps, mobile_cap) if OS.has_feature("mobile") and mobile_cap > 0 and _normal_max_fps > 0 else (mobile_cap if OS.has_feature("mobile") and mobile_cap > 0 else _normal_max_fps)

func reload_settings() -> void:
	interface_size = "medium"
	hidden_settings_unlocked = false
	fps_cap = 0
	gameplay_mode = MODES.selected("classic")
	difficulty_mode = "original"
	settings = DEFAULTS.duplicate()
	volumes = VOLUME_DEFAULTS.duplicate()
	tutorial_seen_revision = 0
	_session_tutorial_revision = 0
	last_error = ""
	var cfg := ConfigFile.new()
	var err := cfg.load(save_path)
	if err == OK and cfg.get_value("meta", "version", 0) == 1:
		gameplay_mode = MODES.selected(cfg.get_value("gameplay", "mode", "classic"))
		var mode: Variant = cfg.get_value("gameplay", "difficulty", "original")
		if DIFFICULTY.valid_mode(mode):
			difficulty_mode = mode
		for key in DEFAULTS:
			var value: Variant = cfg.get_value("preferences", key, DEFAULTS[key])
			if value is bool:
				settings[key] = value
		var stored_size: Variant = cfg.get_value("appearance", "interface_size", "large" if settings["large_clues"] else "medium")
		if stored_size is String and stored_size in PRESENTATION.IDS:
			interface_size = stored_size
		settings["large_clues"] = interface_size == "large"
		var stored_unlock: Variant = cfg.get_value("developer", "unlocked", false)
		hidden_settings_unlocked = stored_unlock is bool and stored_unlock
		var stored_fps: Variant = cfg.get_value("developer", "fps_cap", 0)
		if hidden_settings_unlocked and stored_fps is int and stored_fps in FPS_OPTIONS:
			fps_cap = stored_fps
		for key in VOLUME_DEFAULTS:
			var value: Variant = cfg.get_value("audio", key, VOLUME_DEFAULTS[key])
			if (value is int or value is float) and is_finite(float(value)) and float(value) >= 0.0 and float(value) <= 1.0:
				volumes[key] = float(value)
		var revision: Variant = cfg.get_value("onboarding", "seen_revision", 0)
		if revision is int and revision >= 0 and revision <= 1000:
			tutorial_seen_revision = revision
			_session_tutorial_revision = revision
	elif err != ERR_FILE_NOT_FOUND:
		last_error = "Settings could not be read. Defaults restored."
	_apply_fps_cap()
	settings_changed.emit()

func set_preference(key: String, value: bool) -> bool:
	if not DEFAULTS.has(key):
		return false
	if key == "large_clues":
		return set_interface_size("large" if value else "medium")
	var next := settings.duplicate()
	next[key] = value
	return _commit(next)

func reset_defaults() -> bool:
	return _commit(DEFAULTS.duplicate(), -1, VOLUME_DEFAULTS.duplicate(), "original", MODES.selected("classic"), {"size": "medium", "hidden": false, "fps": 0})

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


func _commit(next: Dictionary, seen_revision: int = -1, next_volumes: Dictionary = {}, next_mode: String = "", next_gameplay_mode: String = "", extra: Dictionary = {}) -> bool:
	last_error = ""
	var cfg := ConfigFile.new()
	var saved_size: String = extra.get("size", interface_size)
	var saved_hidden: bool = extra.get("hidden", hidden_settings_unlocked)
	var saved_fps: int = extra.get("fps", fps_cap) if saved_hidden else 0
	cfg.set_value("appearance", "interface_size", saved_size)
	cfg.set_value("developer", "unlocked", saved_hidden)
	cfg.set_value("developer", "fps_cap", saved_fps)
	var revision := tutorial_seen_revision if seen_revision < 0 else maxi(tutorial_seen_revision, seen_revision)
	var saved_mode := difficulty_mode if next_mode.is_empty() else next_mode
	var saved_gameplay := MODES.selected(gameplay_mode if next_gameplay_mode.is_empty() else next_gameplay_mode)
	cfg.set_value("gameplay", "mode", saved_gameplay)
	cfg.set_value("gameplay", "difficulty", saved_mode)
	cfg.set_value("meta", "version", 1)
	cfg.set_value("onboarding", "seen_revision", revision)
	for key in DEFAULTS:
		cfg.set_value("preferences", key, next[key])
	var saved_volumes := volumes if next_volumes.is_empty() else next_volumes
	for key in VOLUME_DEFAULTS:
		cfg.set_value("audio", key, saved_volumes[key])
	var temp := save_path + ".tmp"
	if cfg.save(temp) != OK or DirAccess.rename_absolute(temp, save_path) != OK:
		last_error = "Couldn't save settings. Please try again."
		return false
	settings = next
	interface_size = saved_size
	hidden_settings_unlocked = saved_hidden
	fps_cap = saved_fps
	_apply_fps_cap()
	difficulty_mode = saved_mode
	gameplay_mode = saved_gameplay
	volumes = saved_volumes.duplicate()
	tutorial_seen_revision = revision
	_session_tutorial_revision = maxi(_session_tutorial_revision, revision)
	settings_changed.emit()
	return true
