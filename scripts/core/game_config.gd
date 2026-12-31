extends Resource

@export_group("Tap Feedback")
@export var tap_feedback_enabled: bool = true
@export var correct_feedback_enabled: bool = true
@export var incorrect_feedback_enabled: bool = true
@export_range(0.0, 100.0) var initial_radius: float = 10.0
@export_range(1.0, 150.0) var maximum_radius: float = 40.0
@export_range(0.0, 10.0) var border_width: float = 2.0
@export_range(0.0, 5.0) var expansion_duration: float = 0.2
@export_range(0.0, 10.0) var hold_duration: float = 1.5
@export_range(0.0, 5.0) var fade_duration: float = 0.3
@export var correct_fill: Color = Color("DCE5CD")
@export var correct_border: Color = Color("B9CBA6")
@export var incorrect_fill: Color = Color("EDDDD3")
@export var incorrect_border: Color = Color("D6BCAF")

@export_group("Ripple")
@export var ripple_enabled: bool = true
@export_range(1, 8, 1) var ripple_ring_count: int = 3
@export_range(0.0, 30.0) var ripple_ring_spacing: float = 6.0
@export_range(0.0, 1.0) var ripple_ring_opacity: float = 0.6
@export_range(0.0, 10.0) var ripple_ring_thickness: float = 1.5
@export_range(0.0, 1.0) var ripple_ring_opacity_decay: float = 0.18

@export_group("Progression")
@export var persistent_progress_enabled: bool = true
@export var sequential_level_unlocking: bool = true
@export var automatic_progress_save: bool = true
