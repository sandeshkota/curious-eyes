"""Step 76 offline asset pipeline. Always use an isolated fake project."""
import importlib.util
import tempfile
import unittest
from pathlib import Path
import json

SPEC = importlib.util.spec_from_file_location("asset_pipeline", Path(__file__).resolve().parents[2] / "asset_pipeline.py")
pipeline = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pipeline)
try:
    from PIL import Image
except ImportError:
    Image = None

PRESETS = '''[preset.0]
name="Web"
platform="Web"
export_filter="all_resources"
include_filter="custom/*.txt"
exclude_filter="tools/level_editor/*"
export_path="build/web/index.html"

[preset.0.options]
variant/thread_support=false

[preset.1]
name="Android"
platform="Android"
export_filter="all_resources"
include_filter=""
exclude_filter="some/custom/*"
export_path="build/android/Game.apk"

[preset.1.options]
package/unique_name="com.example.game"
keystore/debug="debug.keystore"
version/code=99
'''

class ExportTests(unittest.TestCase):
    def test_patch_preserves_options_and_is_idempotent(self):
        text, count = pipeline.patch_presets(PRESETS)
        self.assertEqual(count, 2)
        self.assertEqual(text, pipeline.patch_presets(text)[0])
        self.assertIn('include_filter="custom/*.txt,*.json"', text)
        self.assertIn('exclude_filter="some/custom/*,tools/level_editor/*,tools/*,tests/*,docs/*,build/*,assets/previews/manifest.json,resources/release_build.json,.github/*,android/*,*.keystore,*.jks,*.p12,*.pem,*.key,.env,.env.*,export_credentials.cfg"', text)
        self.assertIn('package/unique_name="com.example.game"\nkeystore/debug="debug.keystore"\nversion/code=99', text)
        self.assertIn("variant/thread_support=false", text)

    def test_no_preset_fails(self):
        with self.assertRaises(ValueError):
            pipeline.patch_presets("[unknown]\nfoo=1\n")

    def test_malformed_filter_fails_without_mutating(self):
        with self.assertRaises(ValueError):
            pipeline.patch_presets('[preset.0]\ninclude_filter=123\n')

    def test_dry_run_and_backup(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            f = root / "export_presets.cfg"
            f.write_text(PRESETS)
            self.assertEqual(pipeline.patch_exports(root, False), (2, True))
            self.assertEqual(f.read_text(), PRESETS)
            self.assertEqual(pipeline.patch_exports(root, True), (2, True))
            backups = list((root / ".godot/step76_backups").rglob("export_presets.cfg"))
            self.assertEqual(len(backups), 1)
            self.assertEqual(backups[0].read_text(), PRESETS)
            self.assertEqual(pipeline.patch_exports(root, True), (2, False))

    def test_staging_prunes_only_requested_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "src"
            stage = Path(tmp) / "stage"
            root.mkdir()
            (root / "export_presets.cfg").write_text(PRESETS)
            (root / "project.godot").write_text('[autoload]\nExample="*uid://test"\n')
            for filename in ("scripts/core/a.gd", "scripts/core/a.gd.uid", "tools/editor.py", "docs/doc.txt",
                             "assets/objects/tools/keep.png", "assets/objects/remove.png",
                             "assets/objects/remove.png.import", "levels/level.json", "export_credentials.cfg"):
                p = root / filename
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text("uid://test" if filename.endswith(".uid") else "example")
            before=(root / "project.godot").read_text()
            pipeline.stage_export(root, stage, ["assets/objects/remove.png"])
            self.assertTrue((stage / "assets/objects/tools/keep.png").exists())
            self.assertTrue((stage / "levels/level.json").exists())
            for name in ("assets/objects/remove.png", "assets/objects/remove.png.import", "tools", "docs", "export_credentials.cfg"):
                self.assertFalse((stage / name).exists(), name)
            self.assertIn('Example="*res://scripts/core/a.gd"', (stage / "project.godot").read_text())
            self.assertEqual((root / "project.godot").read_text(), before)
            self.assertTrue((root / "assets/objects/remove.png").exists())


@unittest.skipUnless(Image is not None, "Install optional Pillow for image pipeline tests")
class ImageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        for name in ("assets/backgrounds", "assets/objects", "scripts/core", "scripts/ui", "resources", "levels"):
            (self.root / name).mkdir(parents=True)
        (self.root / "scripts/core/performance_config.gd").write_text('var tile_preview_edge: int = 384\nvar home_preview_edge: int = 768\n')
        (self.root / "resources/performance_config.tres").write_text("[resource]\n")
        (self.root / "scripts/ui/home_screen.gd").write_text('var home_background_path: String = "res://assets/backgrounds/garden.png"\n')
        (self.root / "levels/one.json").write_text('{"background":"res://assets/backgrounds/garden.png","targets":[{"sprite":{"path":"res://assets/objects/keep.png"}}]}')
        (self.root / "levels/level_registry.json").write_text('{"categories":[{"levels":[{"path":"res://levels/one.json"}]}]}')
        for name, mode, color in [
            ("backgrounds/garden.png", "RGB", (80, 100, 60)),
            ("backgrounds/unused.png", "RGB", (120, 50, 70)),
            ("backgrounds/translucent.png", "RGBA", (0, 255, 255, 180)),
            ("objects/keep.png", "RGBA", (200, 10, 90, 128)),
            ("objects/unused.png", "RGBA", (200, 20, 90, 128)),
        ]:
            Image.new(mode, (1200, 600), color).save(self.root / "assets" / name)

    def tearDown(self):
        self.temp.cleanup()

    def test_previews_preserve_sources_sizes_and_incremental_generation(self):
        before = {p: pipeline.sha(p) for p in pipeline.raster_assets(self.root)}
        self.assertEqual(pipeline.create_previews(self.root), (4, 0))
        self.assertEqual(pipeline.create_previews(self.root), (0, 4))
        for edge, size in ((384, (384, 192)), (768, (768, 384))):
            file = self.root / pipeline.preview_rel("assets/backgrounds/garden.png", edge)
            with Image.open(file) as im:
                self.assertEqual(im.size, size)
        self.assertFalse((self.root / pipeline.preview_rel("assets/backgrounds/unused.png", 768)).exists())
        with Image.open(self.root / pipeline.preview_rel("assets/backgrounds/translucent.png", 384)) as im:
            self.assertEqual(im.getchannel("A").getextrema(), (180, 180))
        self.assertEqual(before, {p: pipeline.sha(p) for p in before})
        Image.new("RGB", (1200, 600), (1, 2, 3)).save(self.root / "assets/backgrounds/garden.png")
        self.assertEqual(pipeline.create_previews(self.root), (2, 2))

    def test_audit_and_prune_never_remove_live_assets(self):
        pipeline.create_previews(self.root)
        audit = pipeline.audit(self.root)
        self.assertEqual(audit["counts"]["objects"], 2)
        self.assertEqual(audit["counts"]["previews"], 4)
        self.assertGreater(audit["rgba_estimate_bytes_all"], audit["source_bytes"])
        candidates = pipeline.prune_candidates(self.root)
        self.assertIn("assets/objects/unused.png", candidates)
        self.assertIn("assets/backgrounds/unused.png", candidates)
        self.assertIn(pipeline.preview_rel("assets/backgrounds/unused.png", 384), candidates)
        self.assertNotIn("assets/objects/keep.png", candidates)
        self.assertNotIn("assets/backgrounds/garden.png", candidates)
        self.assertTrue((self.root / "assets/backgrounds/unused.png").is_file())
        # UID references also keep artwork.
        sidecar = self.root / "assets/objects/unused.png.import"
        sidecar.write_text('uid="uid://unique"\n')
        (self.root / "resources/a.tres").write_text('uid://unique')
        self.assertNotIn("assets/objects/unused.png", pipeline.prune_candidates(self.root))

    def test_opaque_import_opt_in_does_not_resize_or_touch_alpha(self):
        template = "compress/mode=0\ncompress/lossy_quality=0.7\nprocess/size_limit=0\n"
        for p in pipeline.raster_assets(self.root):
            p.with_name(p.name + ".import").write_text(template)
        source = self.root / "assets/backgrounds/garden.png"
        checksum = pipeline.sha(source)
        self.assertEqual(pipeline.update_imports(self.root, 0.90, False), 2)
        self.assertEqual(source.with_name(source.name + ".import").read_text(), template)
        self.assertEqual(pipeline.update_imports(self.root, 0.90, True), 2)
        self.assertEqual(pipeline.sha(source), checksum)
        text = source.with_name(source.name + ".import").read_text()
        self.assertIn("compress/mode=1", text)
        self.assertIn("compress/lossy_quality=0.900", text)
        self.assertIn("process/size_limit=0", text)
        self.assertEqual((self.root / "assets/backgrounds/translucent.png.import").read_text(), template)
        self.assertEqual((self.root / "assets/objects/keep.png.import").read_text(), template)
        self.assertEqual(pipeline.update_imports(self.root, 0.90, True), 0)


if __name__ == "__main__":
    unittest.main()
