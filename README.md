# Curious Eyes

**Look closer. Discover more.**

Curious Eyes is a mobile-first 2D hidden-object game for players of all ages. Players explore illustrated scenes, tap hidden objects and watch them disappear as they complete their collection.

## Project status

Early playable prototype. The current test level contains three coloured circles loaded from JSON. Tapping each circle removes it with a short fade-and-shrink animation. Discovery and completion are reported in the Godot Output panel. Final artwork, target tray integration and mobile exports are not yet implemented.

## Technology

- Godot Engine 4.x (standard edition)
- GDScript
- Compatibility renderer
- JSON-driven level definitions
- Android first; iOS planned; browser export optional

## Getting started

1. Install a stable Godot 4 standard edition from https://godotengine.org/download/.
2. Clone this repository and import `project.godot` in Godot Project Manager.
3. Open the project and press F5 (Run Project). If prompted, select `scenes/game/game_screen.tscn` as the main scene.
4. Click the three circles in any order. Check the Output panel for discovery progress and level completion.

Android Studio is not required for desktop prototype development. Mobile export tooling will be configured later.

## Project structure

```text
assets/                  Artwork, audio and UI assets
scenes/
  game/game_screen.tscn  Gameplay screen
  components/
    target_object.tscn   Reusable target component
  menus/                 Future menus
scripts/
  core/level_loader.gd   JSON loading and basic validation
  game/
    game_screen.gd       Level orchestration and progress
    target_object.gd     Rendering, tap detection and removal
  ui/                    Future UI controllers
  utils/                 Shared helpers
levels/level_001.json    Prototype level
resources/               Shared Godot resources
tools/                  Future authoring and validation tools
tests/                  Future automated tests
project.godot            Project configuration
```

Empty directories may not appear in Git until they contain tracked files.

## Gameplay and architecture

- Production levels are planned to contain 20 distinct target objects in a single illustrated scene.
- Targets are independently rendered so they can disappear without altering the background.
- Level definitions are separate from runtime discovery state.
- Target positions use normalized coordinates relative to the scene; the prototype currently maps them to the play area.
- Circular hitboxes are implemented. Rectangular, elliptical and polygonal hitboxes are planned.
- A shared scene transform will keep artwork and hitboxes aligned across screen sizes.
- The initial logical viewport is 1920 × 1080, with a landscape layout and a 960 × 540 desktop test window.

### Example level definition

```json
{
  "schema_version": 1,
  "id": "level_001",
  "name": "The Garden",
  "difficulty": "beginner",
  "background": null,
  "targets": [
    {
      "id": "apple_01",
      "name": "Apple",
      "position": { "x": 0.2, "y": 0.3 },
      "color": "#D97065",
      "hitbox": { "type": "circle", "radius": 60 }
    }
  ]
}
```

This is an illustrative one-target configuration; the current prototype uses three targets. Radii are currently in design-space pixels.

## Roadmap

- [x] Project setup and responsive layout foundation
- [x] Reusable target component and circular hit detection
- [x] JSON-driven target creation
- [x] Object disappearance and internal progress tracking
- [ ] Rectangle, ellipse and polygon hitboxes
- [ ] Aspect-ratio-preserving scene rendering and image assets
- [ ] Target tray, visible progress and restart
- [ ] Level validation and automated tests
- [ ] First illustrated 20-target level and device testing
- [ ] Ten introductory levels and more challenging worlds
- [ ] Local progress persistence and accessibility and comfort settings
- [ ] Android and iOS exports; optional browser export

## Design principles

Use warm 2D storybook illustrations, readable silhouettes, balanced contrast and subtle feedback. Difficulty should come from observation rather than tiny targets or poor contrast. Avoid punitive feedback, flashing effects and unnecessary motion. Plan for no ads, unnecessary permissions or collection of personal data. Review applicable child-safety and store requirements before release.

## License

No license has been specified yet. Confirm licensing for code, artwork and audio before public distribution.
