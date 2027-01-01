#!/usr/bin/env python3
"""Curious Eyes: local authoring, optimization and release preparation."""
from __future__ import annotations

import argparse
import contextlib
import datetime as dt
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
import webbrowser

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
CONFIG = TOOLS / "level_editor/editor_config.json"
PIPELINE = TOOLS / "asset_pipeline.py"
REQUIREMENTS = TOOLS / "performance/requirements.txt"
BUILD = ROOT / "build"


class TaskError(RuntimeError):
    pass


def editor_config():
    data = json.loads(CONFIG.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise TaskError("Invalid editor_config.json: expected an object")
    return data


def find_godot(config):
    # Same precedence as the editor server itself.
    configured = config.get("godot_executable") or os.environ.get("GODOT_BIN")
    candidates = [configured] if configured else [
        shutil.which("godot"), shutil.which("godot4"),
        "/Applications/Godot.app/Contents/MacOS/Godot",
        str(Path.home() / "Applications/Godot.app/Contents/MacOS/Godot"),
    ]
    for candidate in candidates:
        if candidate:
            exe = shutil.which(str(candidate)) or os.path.expanduser(str(candidate))
            if not Path(exe).is_absolute():
                exe = str(ROOT / exe)
            if Path(exe).is_file() and os.access(exe, os.X_OK):
                return str(Path(exe).resolve())
    raise TaskError("Godot executable not found. Set godot_executable in tools/level_editor/editor_config.json or GODOT_BIN to your Godot executable.")


def resolve_port(config, override=None):
    port = config.get("port", 8765) if override is None else override
    if isinstance(port, bool) or not isinstance(port, int) or not 1 <= port <= 65535:
        raise TaskError("Editor port must be an integer between 1 and 65535.")
    return port


def assert_port_free(port):
    # Check the actual loopback socket the editor will use; never kill processes.
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            sock.bind(("127.0.0.1", port))
        except OSError as exc:
            raise TaskError(f"Port {port} is busy. Stop the existing editor or choose --port <free-port>. No process was stopped.") from exc


@contextlib.contextmanager
def project_lock():
    BUILD.mkdir(exist_ok=True)
    with (BUILD / "project_tasks.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise TaskError("Another Curious Eyes launcher is running. Stop it before starting this task.") from exc
        yield


def supported_python(python, pillow=False):
    code = "import sys; assert sys.version_info >= (3, 10)"
    if pillow:
        code += "; import PIL; assert 10 <= int(PIL.__version__.split('.')[0]) < 15"
    try:
        return subprocess.run([str(python), "-c", code], stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL).returncode == 0
    except OSError:
        return False


def preset_sections(text):
    return re.findall(r"(?ms)^\[preset\.\d+\][ \t]*\n(.*?)(?=^\[|\Z)", text)


def validate_export_presets():
    path = ROOT / "export_presets.cfg"
    if not path.is_file():
        raise TaskError("export_presets.cfg missing. Create export presets in Godot first.")
    sections = preset_sections(path.read_text(encoding="utf-8"))
    if not sections:
        raise TaskError("No export presets found. Create a Web or Android preset in Godot.")
    for section in sections:
        name = re.search(r'(?m)^name\s*=\s*"([^"]+)"', section)
        label = name.group(1) if name else "(unnamed preset)"
        if not re.search(r'(?m)^export_filter\s*=\s*"all_resources"\s*$', section):
            raise TaskError(f"Preset {label}: select Export all resources in Godot before preparation. Runtime JSON and artwork are loaded by path.")
    return sections


def require_playable_content():
    registry = json.loads((ROOT / "levels/level_registry.json").read_text(encoding="utf-8"))
    categories = registry.get("categories") if isinstance(registry, dict) else None
    if not isinstance(categories, list):
        raise TaskError("Invalid level registry. Validate the registry in the editor.")
    for category in categories:
        if not isinstance(category, dict) or category.get("enabled", True) is not True:
            continue
        levels = category.get("levels")
        if isinstance(levels, list) and any(isinstance(level, dict) and level.get("enabled", True) is True for level in levels):
            return
    raise TaskError("No enabled registered levels. Enable or register at least one level before release preparation.")


class Workflow:
    def __init__(self, args, godot, env, log_dir):
        self.args = args
        self.godot = godot
        self.env = env
        self.log_dir = log_dir
        self.python = sys.executable
        self.completed = []

    def step(self, label, argv, cwd=ROOT, env=None, check_import=False):
        argv = [str(arg) for arg in argv]
        path = self.log_dir / f"{len(self.completed)+1:02d}_{re.sub(r'[^a-z0-9]+', '_', label.lower()).strip('_')}.log"
        print(f"\n=== {label} ===\n", flush=True)
        has_import_error = False
        with path.open("w", encoding="utf-8") as log:
            with subprocess.Popen(argv, cwd=cwd, env=env or self.env,
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, encoding="utf-8", errors="replace", bufsize=1) as child:
                try:
                    for line in child.stdout:
                        print(line, end="", flush=True)
                        log.write(line)
                        if check_import and re.search(r"SCRIPT ERROR:|Parse Error:|(?:^|\s)ERROR:", line):
                            has_import_error = True
                    rc = child.wait()
                except KeyboardInterrupt:
                    # Stop only the process we launched (not unrelated editors).
                    if child.poll() is None:
                        child.terminate()
                    raise
        if rc or has_import_error:
            raise TaskError(f"{label} failed. See {path}")
        self.completed.append(label)
        print(f"PASS: {label}", flush=True)

    def choose_python(self):
        """Reuse existing compatible Python/Pillow. Install only into .venv."""
        venv_dir = ROOT / ".venv"
        venv = venv_dir / "bin/python"
        for candidate in (venv, Path(sys.executable)):
            if supported_python(candidate, pillow=True):
                self.python = str(candidate)
                print(f"Optimization Python: {candidate} (Pillow available)", flush=True)
                return
        if not venv_dir.exists():
            self.step("Create local Python environment", [sys.executable, "-m", "venv", str(venv_dir)])
        if not supported_python(venv):
            raise TaskError("Existing .venv is missing a compatible Python 3.10+ interpreter. Repair or rename it, then retry.")
        self.step("Install optimization dependency in .venv",
                  [venv, "-m", "pip", "install", "-r", REQUIREMENTS])
        if not supported_python(venv, pillow=True):
            raise TaskError("Pillow installation did not produce a supported version (10–14).")
        self.python = str(venv)

    def pipeline(self, label, *args):
        self.step(label, [self.python, PIPELINE, *args])

    def import_assets(self, project=ROOT, env=None, label="Import Godot assets"):
        command = [self.godot, "--headless", "--path", project, "--editor", "--import", "--quit"]
        cold = not (Path(project) / ".godot/uid_cache.bin").is_file()
        try:
            self.step(label, command, cwd=project, env=env, check_import=True)
        except TaskError:
            # A fresh checkout can emit transient autoload compile errors
            # before Godot finishes generating the UID cache. Retry once only
            # if this import produced the previously missing cache; persistent
            # script/import errors still block startup or the release.
            if not cold or not (Path(project) / ".godot/uid_cache.bin").is_file():
                raise
            print("First import generated the UID cache; retrying once to verify clean compilation.", flush=True)
            self.step(label + " (UID cache retry)", command, cwd=project, env=env, check_import=True)

    def generate_assets(self):
        self.pipeline("Generate prepared previews", "previews", "--quality", str(self.args.preview_quality))
        # First import includes newly authored source art and generated thumbnails.
        self.import_assets()
        self.pipeline("Review background compression", "imports", "--quality", str(self.args.background_quality))
        if self.args.compress_backgrounds:
            self.pipeline("Apply optional background compression", "imports",
                          "--quality", str(self.args.background_quality), "--apply")
            self.import_assets(label="Reimport compressed background textures")
        report = BUILD / "asset_audit.json"
        self.pipeline("Audit final asset sizes", "audit", "--json", report)
        data = json.loads(report.read_text(encoding="utf-8"))
        invalid = [entry["path"] for entry in data.get("assets", []) if entry.get("error")]
        if invalid:
            raise TaskError("Unreadable raster assets reported in build/asset_audit.json: " + ", ".join(invalid[:10]))
        print(f"Asset audit: {report}", flush=True)
        if self.args.prune_plan:
            self.pipeline("Review possible unused assets (read-only)", "prune-plan")

    def prepare_presets(self):
        validate_export_presets()
        self.pipeline("Configure production export filters", "configure-exports", "--apply")
        if self.args.android_icons:
            self.step("Configure Android launcher icons",
                      [self.python, TOOLS / "configure_android_icons.py"])
        self.step("Check level editor excluded from exports",
                  [self.python, TOOLS / "level_editor/server.py", "--check-exports"])

    def checks(self, node):
        self.step("Validate actual enabled game levels",
                  [self.python, TOOLS / "run_tests.py", "--validate-content"])
        self.step("Godot regression suite (isolated fixtures)",
                  [self.python, TOOLS / "run_tests.py"])
        self.step("Launcher unit tests",
                  [self.python, "-m", "unittest", "discover", "-s", "tools/launchers/tests", "-v"])
        self.step("Offline Python asset pipeline tests",
                  [self.python, "-m", "unittest", "discover", "-s", "tools/performance/tests", "-v"])

        # RealGodotTests in the editor suite assume garden/level_001 exists.
        # Run against the same frozen fixtures as the consolidated Godot runner,
        # not potentially changed production IDs or drafts.
        import run_tests
        with tempfile.TemporaryDirectory(prefix="ce-editor-checks-") as temp:
            base = Path(temp)
            stage = base / "project"
            token = run_tests.stage_project(stage)
            # Fixture assets live under the standard roots, irrespective of
            # custom authoring folders configured in the production editor.
            config_file = stage / "tools/level_editor/editor_config.json"
            config = json.loads(config_file.read_text(encoding="utf-8"))
            config.update(background_directories=["assets/backgrounds"],
                          object_directories=["assets/objects"], godot_executable=self.godot)
            config_file.write_text(json.dumps(config, indent=2) + "\n", encoding="utf-8")
            stage_env = run_tests.prepare_environment(base)
            stage_env.update({"PATH": self.env["PATH"], "GODOT_BIN": self.godot})
            self.import_assets(stage, stage_env, label="Import isolated editor test fixture")
            # Guard macOS user:// as the existing regression harness does.
            run_tests.GODOT = self.godot
            user_dir = run_tests.confirm_user_data(stage, stage_env, token)
            try:
                self.step("Python editor tests (isolated fixtures)",
                          [self.python, "-m", "unittest", "discover", "-s", "tools/level_editor/tests", "-v"],
                          cwd=stage, env=stage_env)
            finally:
                if user_dir.name == token and user_dir.exists():
                    shutil.rmtree(user_dir)
        js_tests = sorted((TOOLS / "level_editor/tests").glob("*.test.js"))
        if not js_tests:
            raise TaskError("No JavaScript editor tests found.")
        self.step("JavaScript editor tests", [node, "--test", *js_tests])

    def summary(self):
        print("\n=== Completed workflow ===")
        for label in self.completed:
            print("  PASS  " + label)
        print("Logs:", self.log_dir, flush=True)

    def serve(self, port):
        assert_port_free(port)
        url = f"http://127.0.0.1:{port}/"
        print(f"\nStarting local authoring editor: {url}\nPress Ctrl+C to stop. Do not expose this editor publicly.", flush=True)
        child = subprocess.Popen([self.python, str(TOOLS / "level_editor/server.py"), "--port", str(port)],
                                 cwd=ROOT, env=self.env)
        try:
            deadline = time.monotonic() + 20
            while time.monotonic() < deadline:
                if child.poll() is not None:
                    raise TaskError(f"Editor exited during startup (code {child.returncode}).")
                try:
                    with urllib.request.urlopen(url, timeout=0.5) as response:
                        if response.status == 200 and b"Curious Eyes" in response.read(32768):
                            break
                except (OSError, ValueError):
                    pass
                time.sleep(0.2)
            else:
                raise TaskError("Editor did not respond on loopback within 20 seconds.")
            if not self.args.no_browser:
                try:
                    webbrowser.open(url)
                except Exception:
                    print("Open the local URL manually in your browser.")
            rc = child.wait()
            if rc:
                raise TaskError(f"Editor stopped with code {rc}.")
        except KeyboardInterrupt:
            print("\nStopping editor…", flush=True)
            if child.poll() is None:
                child.send_signal(signal.SIGINT)
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.terminate()
            raise
        finally:
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()


def parser():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("task", choices=["start", "optimize", "check", "prepare", "prepare-and-start"])
    p.add_argument("--port", type=int, help="Override local editor port")
    p.add_argument("--no-browser", action="store_true", help="Do not open the browser on startup")
    p.add_argument("--skip-import", action="store_true", help="Start only; use already-imported assets")
    p.add_argument("--preview-quality", type=int, choices=range(75, 101), default=88, metavar="75–100")
    p.add_argument("--compress-backgrounds", action="store_true", help="Opt in to lossy compression of eligible backgrounds only")
    p.add_argument("--background-quality", type=float, default=0.90, help="Optional background compression quality (0.85–1.0)")
    p.add_argument("--prune-plan", action="store_true", help="List potentially unused assets; never remove them")
    p.add_argument("--android-icons", action="store_true", help="Prepare only: apply the project's launcher icon paths to Android preset(s)")
    return p


def main(argv=None):
    p = parser()
    args = p.parse_args(argv)
    optimize = args.task in {"optimize", "prepare", "prepare-and-start"}
    prepare = args.task in {"prepare", "prepare-and-start"}
    check = prepare or args.task == "check"
    start = args.task in {"start", "prepare-and-start"}
    if not 0.85 <= args.background_quality <= 1.0:
        p.error("--background-quality must be between 0.85 and 1.0")
    if args.skip_import and args.task != "start":
        p.error("--skip-import is only available for daily start")
    if (args.compress_backgrounds or args.prune_plan) and not optimize:
        p.error("Compression and prune planning require optimize or prepare")
    if args.android_icons and not prepare:
        p.error("--android-icons requires prepare or prepare-and-start")
    try:
        if sys.version_info < (3, 10):
            raise TaskError("Python 3.10 or newer is required.")
        if not (ROOT / "project.godot").is_file():
            raise TaskError("Place the launchers inside the Curious Eyes project.")
        config = editor_config()
        port = resolve_port(config, args.port)
        godot = find_godot(config)
        node = shutil.which("node") if check else None
        if check and not node:
            raise TaskError("Node.js is required for the JavaScript editor tests. Install Node.js 18+ before running all checks.")
        if check:
            version = subprocess.check_output([node, "--version"], text=True).strip()
            if int(version.lstrip("v").split(".")[0]) < 18:
                raise TaskError("Node.js 18 or newer is required.")
        if prepare:
            validate_export_presets()
            require_playable_content()
        print(f"Curious Eyes · {args.task}\nProject: {ROOT}\nGodot: {godot}", flush=True)
        print("Close the Godot GUI and save/stop any other level editor before imports or production preparation.", flush=True)
        with project_lock(), tempfile.TemporaryDirectory(prefix="ce-godot-bin-") as temp:
            # Existing run_tests.py looks up 'godot' with shutil.which. Ensure
            # every child uses the exact same configured binary.
            Path(temp, "godot").symlink_to(godot)
            env = dict(os.environ, GODOT_BIN=godot, PATH=temp + os.pathsep + os.environ.get("PATH", ""))
            assert_port_free(port)
            stamp = dt.datetime.now().strftime("%Y%m%d_%H%M%S_%f")
            log_dir = BUILD / "startup_logs" / f"{stamp}_{args.task}"
            log_dir.mkdir(parents=True)
            print(f"Task logs: {log_dir}", flush=True)
            flow = Workflow(args, godot, env, log_dir)
            if optimize or check:
                flow.choose_python()
            if optimize:
                flow.generate_assets()
            elif not args.skip_import:
                flow.import_assets()
            if prepare:
                flow.prepare_presets()
            if check:
                flow.checks(node)
            flow.summary()
            if prepare:
                print("\nRelease preparation passed. Review Git changes, then build/publish through your existing CI and test on devices. No build was published.", flush=True)
            if start:
                flow.serve(port)
        return 0
    except KeyboardInterrupt:
        print("\nStopped.", flush=True)
        return 130
    except (TaskError, OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        print(f"\nFAILED: {exc}", file=sys.stderr, flush=True)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
