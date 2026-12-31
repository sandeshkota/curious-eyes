# Curious Eyes — gameplay zoom and settings update

## Gameplay
- Pinch with two fingers within the play area to zoom around the gesture center.
- Drag one finger (or drag with the mouse) to explore the enlarged scene.
- Mouse wheel or trackpad magnify events also zoom.
- The compact controls above the tray are minus, the current zoom percentage
  (tap to restore the fitted view), and plus.
- Zoom is relative to fitted size (100%). Limits and scene pan are clamped.
- Tap selection occurs on release only for an uncanceled single pointer that
  stayed within the configured movement slop. Pinch, pan, cancelled touches,
  and emulated mouse events do not emit tap feedback.
- The target tray, top bar and feedback layer do not scale with the artwork.
  Hint bounds continue following the targets; requesting an off-screen hint
  recenters the zoomed view if needed.
- Replay, level switch, and unloading reset the view. Resizing preserves the
  zoom ratio and clamps the view.

Zoom options appear in the existing GameConfig resource Inspector under
**Scene Zoom**. These are defaults added in the script; existing resource values
are not overwritten.

| Property | Default |
|---|---|
| scene_zoom_enabled | true |
| scene_zoom_max | 3.0 |
| scene_zoom_step | 1.25 |
| gesture_tap_slop_px | 12.0 (physical screen pixels) |

The web game uses Godot input events. If a customized web shell allows native
browser pinch/scroll instead of forwarding gestures to the canvas, apply
`touch-action: none;` on the game canvas only and test on a physical phone.

## Settings
- Large, explicitly labeled ON/OFF controls maintain the same four saved
  preferences. The scrollable settings are above a fixed Back footer.
- Restore default settings still resets preferences only.
- Reset all progress opens a modal confirmation. Cancel is the safe default.
  Confirm clears completed levels, stars, trophies, and achievements from both
  the primary and backup saves before updating memory. Continue starts from the
  first available level. Preferences remain unchanged.
- The reset stages valid empty snapshots and preserves the previous backup
  during the commit. A failed write does not clear in-memory progress.

## Regression
From the project root:
```bash
python3 tools/run_tests.py
```
Two additional suites test gesture routing, viewport transforms, controls,
confirmed/cancelled reset, save errors, recovery, new progress, and settings
layout. Existing tap tests send both down and up events because taps now resolve
on release, which is necessary to distinguish them from a drag or pinch.

## Manual checks on phone
1. Open Garden, pinch in/out, drag the scene, then tap an object. Only the final
   tap should produce feedback. Test pinch with the first finger over a target.
2. Tap plus/minus and the percentage to fit; confirm the tray and header stay
   still. Replay or open another level to verify zoom returns to fit.
3. In Settings, check ON/OFF labels and that Back remains below the scrollable
   options. Test portrait and landscape layouts.
4. With disposable progress, open Reset all progress and cancel. Reopen and
   confirm, then return home and restart the game; all levels/rewards should
   be reset, while preferences remain. Do not confirm if you want to keep data.
5. Re-export the actual Web/APK build and test touch gestures on the device.
