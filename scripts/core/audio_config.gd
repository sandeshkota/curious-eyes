extends Resource
## Replace these assets in the Inspector without changing gameplay code.
@export var enabled: bool = true
@export var default_music: AudioStream
@export var category_music: Dictionary[String, AudioStream] = {}
@export var effects: Dictionary[String, AudioStream] = {}
@export var music_gain_db: float = -8.0
@export var effects_gain_db: float = -6.0
@export_range(0.0, 1.0, 0.01) var minimum_effect_gap: float = 0.08
