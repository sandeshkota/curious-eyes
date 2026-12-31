extends Node
## Persistent session audio; created by SettingsManager, so no project.godot changes.
## One music player and one effects player: never stack repeated taps.
signal effect_played(event_id: String)
const CONFIG_PATH = "res://resources/audio_config.tres"

var config: Resource
var settings_manager: Node
var music_player: AudioStreamPlayer
var effect_player: AudioStreamPlayer
var unlocked: bool = false
var _focused: bool = true
var _paused: bool = false
var _music_source: AudioStream
var _last_effect_time: int = -1000000


func _ready() -> void:
	if config == null and ResourceLoader.exists(CONFIG_PATH):
		config = load(CONFIG_PATH)
	music_player = AudioStreamPlayer.new()
	music_player.name = "BackgroundMusic"
	add_child(music_player)
	effect_player = AudioStreamPlayer.new()
	effect_player.name = "GameEffects"
	add_child(effect_player)
	settings_manager.settings_changed.connect(refresh)
	var nav := get_node_or_null("/root/NavigationManager")
	if nav != null:
		nav.screen_changed.connect(_screen_changed)
	refresh()


# Wait for an actual player interaction before starting sound (important on Web).
func _input(event: InputEvent) -> void:
	if unlocked or OS.get_cmdline_args().has("--script"):
		return
	if (event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey) and event.is_pressed() and not event.is_echo():
		unlock_audio()


func unlock_audio() -> void:
	if unlocked:
		return
	unlocked = true
	refresh()


func _screen_changed(_old: String, _new: String) -> void:
	level_started()


func level_started() -> void:
	if is_instance_valid(effect_player):
		effect_player.stop()
	refresh()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_focused = false
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_focused = true
		NOTIFICATION_APPLICATION_PAUSED:
			_paused = true
		NOTIFICATION_APPLICATION_RESUMED:
			_paused = false
		_:
			return
	if is_instance_valid(music_player):
		refresh()


func _active() -> bool:
	return unlocked and _focused and not _paused and config != null and bool(config.get("enabled"))


func _selected_music() -> AudioStream:
	if config == null:
		return null
	var nav := get_node_or_null("/root/NavigationManager")
	var levels := get_node_or_null("/root/LevelManager")
	if nav != null and levels != null and nav.get_current_screen_id() == "game":
		var tracks: Dictionary = config.get("category_music")
		var selected: Variant = tracks.get(levels.get_current_category_id())
		if selected is AudioStream:
			return selected
	return config.get("default_music") as AudioStream


func _looping_copy(source: AudioStream) -> AudioStream:
	var stream := source.duplicate() as AudioStream
	if stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = true
	elif stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	return stream


func _gain(volume: float, offset: float) -> float:
	return -80.0 if volume <= 0.0 else clampf(linear_to_db(volume) + offset, -80.0, 0.0)


func refresh() -> void:
	if not is_instance_valid(music_player) or settings_manager == null:
		return
	var music_volume: float = settings_manager.volume("music")
	var effects_volume: float = settings_manager.volume("sound_effects")
	var music_gain: float = float(config.get("music_gain_db")) if config != null else 0.0
	var effects_gain: float = float(config.get("effects_gain_db")) if config != null else 0.0
	music_player.volume_db = _gain(music_volume, music_gain)
	effect_player.volume_db = _gain(effects_volume, effects_gain)

	if config == null or not bool(config.get("enabled")) or not settings_manager.enabled("music") or music_volume <= 0.0:
		music_player.stop()
		music_player.stream_paused = false
		_music_source = null
	elif not _active():
		music_player.stream_paused = music_player.playing
	else:
		var source := _selected_music()
		if source == null:
			music_player.stop()
			_music_source = null
		else:
			if source != _music_source:
				music_player.stop()
				music_player.stream = _looping_copy(source)
				_music_source = source
			music_player.stream_paused = false
			if not music_player.playing:
				music_player.play()
	if not _active() or not settings_manager.enabled("sound_effects") or effects_volume <= 0.0:
		effect_player.stop()


func play_effect(event_id: String) -> bool:
	if not _active() or not settings_manager.enabled("sound_effects") or settings_manager.volume("sound_effects") <= 0.0:
		return false
	if event_id == "miss" and not settings_manager.enabled("miss_sound"):
		return false
	var assets: Dictionary = config.get("effects")
	var source: Variant = assets.get(event_id)
	if not source is AudioStream:
		return false
	var now := Time.get_ticks_msec()
	var gap := clampf(float(config.get("minimum_effect_gap")), 0.0, 1.0) * 1000.0
	# Completion and rewards always take precedence over a rapid tap.
	if event_id in ["found", "miss", "hint"] and now - _last_effect_time < gap:
		return false
	_last_effect_time = now
	effect_player.stop()
	effect_player.stream = source
	effect_player.play()
	effect_played.emit(event_id)
	return true


func _exit_tree() -> void:
	if is_instance_valid(music_player):
		music_player.stop()
		music_player.stream = null
	if is_instance_valid(effect_player):
		effect_player.stop()
		effect_player.stream = null
	_music_source = null
