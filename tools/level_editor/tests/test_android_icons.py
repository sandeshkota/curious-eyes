import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from configure_android_icons import update, ICONS


class AndroidIconTests(unittest.TestCase):
    def test_existing_android_and_web_presets(self):
        src = '[preset.0]\nplatform="Web"\n\n[preset.0.options]\nfoo="web"\n\n[preset.1]\nname="Android"\nplatform="Android"\n\n[preset.1.options]\nkeystore/release="private.jks"\nlauncher_icons/main_192x192="old.png"\n'
        changed, count = update(src)
        self.assertEqual(count, 1)
        self.assertIn('foo="web"', changed)
        self.assertIn('keystore/release="private.jks"', changed)
        self.assertNotIn('old.png', changed)
        for k, v in ICONS.items():
            self.assertIn(f'{k}="{v}"', changed)
        self.assertEqual(update(changed), (changed, 1))

    def test_web_only_unchanged(self):
        src = '[preset.0]\nplatform="Web"\n'
        self.assertEqual(update(src), (src, 0))

    def test_multiple_android_presets_and_missing_options(self):
        src = '[preset.0]\nplatform="Android"\n\n[preset.1]\nplatform="Android"\n\n[preset.1.options]\nfoo=1\n'
        changed, count = update(src)
        self.assertEqual(count, 2)
        self.assertIn('[preset.0.options]', changed)
        self.assertIn('foo=1', changed)
        for k, v in ICONS.items():
            self.assertEqual(changed.count(f'{k}="{v}"'), 2)
        self.assertEqual(update(changed), (changed, 2))
