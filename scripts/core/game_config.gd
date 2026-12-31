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


@export_group("Hints")
@export var hints_enabled: bool = true
@export_range(0, 20, 1) var hints_per_level: int = 3
@export_range(0.5, 10.0, 0.1) var hint_duration: float = 3.0
@export_range(0.0, 1.0, 0.05) var hint_fade_duration: float = 0.35
@export_range(0.0, 60.0, 1.0) var hint_padding: float = 12.0
@export_range(8.0, 100.0, 1.0) var hint_min_radius: float = 28.0
@export_range(1.0, 12.0, 0.5) var hint_border_width: float = 4.0
@export var hint_color: Color = Color(0.92, 0.71, 0.30, 0.92)


@export_group("Rewards")
@export var rewards_enabled: bool = true
@export var reward_completion_summary_enabled: bool = true


@export_group("Scene Zoom")
@export var scene_zoom_enabled: bool = true
@export var scene_zoom_buttons_visible: bool = false
@export_range(1.0, 5.0, 0.25) var scene_zoom_max: float = 3.0
@export_range(1.05, 2.0, 0.05) var scene_zoom_step: float = 1.25
@export_range(4.0, 40.0, 1.0) var gesture_tap_slop_px: float = 12.0


@export_group("Onboarding")
@export var tutorial_enabled: bool = true
@export_range(1, 1000, 1) var tutorial_revision: int = 1

@export_group("About")
@export var about_team_name: String = "Curious Eyes Team"
@export_multiline var about_credits: String = ""
@export var about_version_fallback: String = "0.1.0-dev"


@export_group("Accessibility and Comfort")
@export_range(120, 200, 4) var large_clue_icon_size: int = 152
@export_range(24, 40, 1) var large_clue_font_size: int = 30
@export var soft_scene_tint: Color = Color(0.93, 0.91, 0.88, 1.0)
@export_range(1, 60, 1) var break_reminder_minutes: int = 15

@export_group("Unfinished Sessions")
@export var unfinished_sessions_enabled: bool = true
@export_range(2.0, 60.0, 1.0) var session_checkpoint_seconds: float = 10.0
