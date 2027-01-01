"""Tests of the launcher orchestration, with no production file writes."""
import contextlib
import io
import json
from pathlib import Path
import socket
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import project_tasks as tasks


class LauncherTests(unittest.TestCase):
    def test_port_validation_and_override(self):
        self.assertEqual(tasks.resolve_port({}), 8765)
        self.assertEqual(tasks.resolve_port({"port": 8765}, 9999), 9999)
        for port in [True, 0, -1, 65536, "8765"]:
            with self.assertRaises(tasks.TaskError):
                tasks.resolve_port({"port": port})

    def test_occupied_port_reports_without_stopping_owner(self):
        with socket.socket() as owner:
            owner.bind(("127.0.0.1", 0))
            owner.listen()
            port = owner.getsockname()[1]
            with self.assertRaisesRegex(tasks.TaskError, "busy"):
                tasks.assert_port_free(port)
            self.assertEqual(owner.getsockname()[1], port)
        tasks.assert_port_free(port)

    def test_lock_rejects_concurrent_job_and_releases(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(tasks, "BUILD", Path(tmp)):
            with tasks.project_lock():
                with self.assertRaises(tasks.TaskError):
                    with tasks.project_lock():
                        self.fail("Second launcher obtained the lock")
            with tasks.project_lock():
                pass

    def test_presets_validation_is_read_only(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(tasks, "ROOT", Path(tmp)):
            p = Path(tmp) / "export_presets.cfg"
            good = '[preset.0]\nname="Android"\nexport_filter="all_resources"\n[preset.0.options]\nprivate="keep"\n'
            p.write_text(good)
            self.assertEqual(len(tasks.validate_export_presets()), 1)
            self.assertEqual(p.read_text(), good)
            p.write_text(good.replace("all_resources", "resources"))
            with self.assertRaisesRegex(tasks.TaskError, "Export all resources"):
                tasks.validate_export_presets()

    def test_prepare_requires_an_enabled_registered_level(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(tasks, "ROOT", Path(tmp)):
            p = Path(tmp) / "levels/level_registry.json"
            p.parent.mkdir()
            category = {"enabled": False, "levels": [{"id": "level_001"}]}
            p.write_text(json.dumps({"categories": [category]}))
            with self.assertRaisesRegex(tasks.TaskError, "No enabled registered levels"):
                tasks.require_playable_content()
            category["enabled"] = True
            p.write_text(json.dumps({"categories": [category]}))
            tasks.require_playable_content()

    def test_import_retry_only_when_new_cache_appears(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            flow = tasks.Workflow(None, "/godot", {}, root)
            calls = []
            def first_fails_then_works(label, argv, **kwargs):
                calls.append(label)
                if len(calls) == 1:
                    cache = root / ".godot/uid_cache.bin"
                    cache.parent.mkdir()
                    cache.touch()
                    raise tasks.TaskError("transient")
            with patch.object(flow, "step", side_effect=first_fails_then_works):
                flow.import_assets(root)
            self.assertEqual(len(calls), 2)
            with patch.object(flow, "step", side_effect=tasks.TaskError("persistent")) as step:
                with self.assertRaises(tasks.TaskError):
                    flow.import_assets(root)
                self.assertEqual(step.call_count, 1)

    def test_step_exit_and_import_errors_fail_closed(self):
        with tempfile.TemporaryDirectory() as tmp, contextlib.redirect_stdout(io.StringIO()):
            root = Path(tmp)
            flow = tasks.Workflow(None, "/godot", {}, root)
            flow.step("success", [sys.executable, "-c", "print('ok')"], cwd=root)
            self.assertEqual(flow.completed, ["success"])
            with self.assertRaisesRegex(tasks.TaskError, "failure failed"):
                flow.step("failure", [sys.executable, "-c", "raise SystemExit(1)"], cwd=root)
            with self.assertRaisesRegex(tasks.TaskError, "import failed"):
                flow.step("import", [sys.executable, "-c", "print('SCRIPT ERROR: bad script')"],
                          cwd=root, check_import=True)
            self.assertEqual(flow.completed, ["success"])

    def test_configured_godot_resolves_relative_to_project(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(tasks, "ROOT", Path(tmp)):
            executable = Path(tmp) / "custom-godot"
            executable.write_text("#!/bin/sh\n")
            executable.chmod(0o755)
            self.assertEqual(tasks.find_godot({"godot_executable": "custom-godot"}), str(executable.resolve()))
            with self.assertRaises(tasks.TaskError):
                tasks.find_godot({"godot_executable": "no-such-godot"})


if __name__ == "__main__":
    unittest.main()
