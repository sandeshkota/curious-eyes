extends Resource
## Presentation only: never changes scoring, hit testing or saved discoveries.
@export_group("Discovery")
@export var enabled := true
@export_range(1.0, 1.6, 0.05) var object_grow := 1.25
@export_range(0.0, 1.0, 0.01) var grow_seconds := 0.16
@export_range(0.0, 1.0, 0.01) var hold_seconds := 0.24
@export_range(0.0, 1.0, 0.01) var fade_seconds := 0.22
@export var object_outline := Color("#FFF5CF")
@export var outline_shadow := Color("#49634B")
@export_group("Tray")
@export var tray_animation := true
@export var tray_auto_reveal := true
@export_range(0.0, 1.0, 0.01) var checkmark_seconds := 0.40
@export_range(0.0, 1.0, 0.01) var checkmark_hold := 0.22
@export var tray_highlight := Color("#83C18A")
@export_group("Hint Halo")
@export_range(3, 16, 1) var halo_sparkles := 10
@export_range(0.0, 0.1, 0.005) var halo_wobble := 0.045

func object_seconds() -> float:
	return maxf(0.0, grow_seconds) + maxf(0.0, hold_seconds) + maxf(0.0, fade_seconds)
func tray_seconds() -> float:
	return maxf(0.0, checkmark_seconds) + maxf(0.0, checkmark_hold)
func completion_delay(reduce: bool) -> float:
	if reduce or not enabled:
		return 0.35
	return maxf(0.35, maxf(object_seconds(), tray_seconds() if tray_animation else 0.0) + 0.08)
