
import argparse
import os
import re
import shutil
import subprocess
import sys
import time
import tempfile
import uuid
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
TEST_DIR = PROJECT_ROOT / "tests"
LOG_DIR = PROJECT_ROOT / "build" / "test_logs"
FIXTURES = PROJECT_ROOT / "tools" / "level_editor" / "test_fixtures"

GODOT = (
    os.environ.get("GODOT_BIN")
    or shutil.which("godot")
    or shutil.which("godot4")
    or "/Applications/Godot.app/Contents/MacOS/Godot"
)


def stage_project(destination):
    """Copy actual code/resources, but substitute only frozen test content.

    Never write to the real levels, registry, artwork, export presets or saves.
    Unlike swapping registry files in-place, interruption is safe.
    """
    if not (FIXTURES / "levels" / "level_registry.json").is_file():
        raise FileNotFoundError(f"Missing regression fixtures: {FIXTURES}")

    ignored = {
        "levels", "assets/backgrounds", "assets/objects", "assets/decorations", "assets/previews",
        "tools/level_editor/examples", "tools/level_editor/test_fixtures",
        "tools/level_editor/bin", "build", ".godot", ".git",
        "export_presets.cfg", "export_credentials.cfg", "override.cfg",
    }

    def ignore(directory, names):
        relative = Path(directory).relative_to(PROJECT_ROOT)
        return [
            name for name in names
            if (relative / name).as_posix() in ignored
            or name in {"__pycache__", ".DS_Store", ".venv", "node_modules"}
        ]

    shutil.copytree(PROJECT_ROOT, destination, ignore=ignore)
    shutil.copytree(FIXTURES / "levels", destination / "levels")
    shutil.copytree(FIXTURES / "assets", destination / "assets", dirs_exist_ok=True)
    shutil.copytree(FIXTURES / "examples", destination / "tools" / "level_editor" / "examples")

    # Fresh projects have no UID cache until the editor scans scripts. Resolve
    # autoload UID references from the .gd.uid sidecars in the staged copy so
    # dependent autoloads can compile during the very first import.
    config_path = destination / "project.godot"
    config = config_path.read_text(encoding="utf-8")
    uid_paths = {
        file.read_text(encoding="utf-8").strip():
            "res://" + file.relative_to(destination).as_posix().removesuffix(".uid")
        for file in destination.rglob("*.gd.uid")
    }
    def resolve_autoload(match):
        uid = match.group(1)
        if uid not in uid_paths:
            raise RuntimeError(f"Cannot resolve autoload UID {uid} in the test copy")
        return '"*' + uid_paths[uid] + '"'
    config = re.sub(r'"\*(uid://[^"]+)"', resolve_autoload, config)
    config_path.write_text(config, encoding="utf-8")

    # A unique custom user directory prevents tests touching real player data,
    # even on platforms that do not honor HOME/XDG environment overrides.
    token = "CuriousEyesRegression-" + uuid.uuid4().hex
    (destination / "override.cfg").write_text(
        '[application]\nconfig/use_custom_user_dir=true\n'
        f'config/custom_user_dir_name="{token}"\n', encoding="utf-8"
    )
    return token


def prepare_environment(temp):
    env = os.environ.copy()
    for name, suffix in [
        ("HOME", "home"), ("XDG_DATA_HOME", "data"),
        ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")
    ]:
        path = temp / suffix
        path.mkdir(parents=True, exist_ok=True)
        env[name] = str(path)
    return env


def import_project(project, env):
    result = subprocess.run(
        [GODOT, "--headless", "--path", str(project), "--editor", "--import", "--quit"],
        capture_output=True, text=True, timeout=300, env=env,
    )
    output = result.stdout + "\n" + result.stderr
    log = LOG_DIR / "fixture_import.log"
    log.write_text(output, encoding="utf-8")
    if result.returncode != 0 or "SCRIPT ERROR:" in output or "Parse Error:" in output:
        raise RuntimeError(f"Fixture project import failed. See {log}")


def confirm_user_data(project, env, token):
    # Ask Godot where user:// actually points, rather than assuming OS rules.
    result = subprocess.run(
        [GODOT, "--headless", "--path", str(project), "--script",
         "res://tests/harness_user_dir.gd"],
        capture_output=True, text=True, timeout=30, env=env,
    )
    for line in result.stdout.splitlines():
        if line.startswith("CE_TEST_USER_DIR "):
            path = Path(line.removeprefix("CE_TEST_USER_DIR ")).resolve()
            if result.returncode == 0 and path.name == token:
                return path
    raise RuntimeError("Godot did not confirm an isolated user directory; refusing to run tests.")


def run_test(test_file, project, env):
    start = time.monotonic()

    relative_path = test_file.relative_to(
        PROJECT_ROOT
    ).as_posix()

    command = [
        GODOT,
        "--headless",
        "--path", str(project),
        "--script", f"res://{relative_path}",
    ]

    timed_out = False

    try:
        result = subprocess.run(
            command,
            capture_output=True,
            text=True,
            timeout=180,
            env=env,
        )

        output = result.stdout + "\n" + result.stderr
        return_code = result.returncode

    except subprocess.TimeoutExpired as error:
        timed_out = True
        return_code = 1

        stdout = error.stdout or b""
        stderr = error.stderr or b""

        if isinstance(stdout, bytes):
            stdout = stdout.decode(errors="replace")

        if isinstance(stderr, bytes):
            stderr = stderr.decode(errors="replace")

        output = stdout + "\n" + stderr
        output += "\nTEST RUNNER: Timeout exceeded"

    duration = time.monotonic() - start

    log_file = LOG_DIR / f"{test_file.stem}.log"
    log_file.write_text(output, encoding="utf-8")

    passed_matches = re.findall(
        r"^\s*Passed:\s*(\d+)", output, re.MULTILINE
    )

    failed_matches = re.findall(
        r"^\s*Failed:\s*(\d+)", output, re.MULTILINE
    )

    total_matches = re.findall(
        r"^\s*Total:\s*(\d+)", output, re.MULTILINE
    )

    summary_found = bool(
        passed_matches and failed_matches
    )

    passed = (
        int(passed_matches[-1])
        if passed_matches else 0
    )

    failed = (
        int(failed_matches[-1])
        if failed_matches else 0
    )

    total = (
        int(total_matches[-1])
        if total_matches else passed + failed
    )

    script_errors = len(
        re.findall(r"SCRIPT ERROR:", output)
    )

    success = (
        return_code == 0
        and summary_found
        and failed == 0
        and passed > 0
        and total == passed + failed
        and script_errors == 0
        and not timed_out
    )

    return {
        "name": test_file.stem.removeprefix("test_"),
        "passed": passed,
        "failed": failed,
        "total": total,
        "duration": duration,
        "success": success,
        "script_errors": script_errors,
        "summary_found": summary_found,
        "log": log_file,
    }


def main():
    parser = argparse.ArgumentParser(description="Run Curious Eyes regression tests in isolation.")
    parser.add_argument("--suite", action="append", help="Run one suite (e.g. category_completion); repeat for multiple.")
    parser.add_argument("--validate-content", action="store_true", help="Validate actual registered game content instead of running fixed regression tests.")
    args = parser.parse_args()
    LOG_DIR.mkdir(parents=True, exist_ok=True)

    if not Path(GODOT).is_file():
        print("ERROR: Godot executable not found.")
        return 1
    if args.validate_content:
        if args.suite:
            parser.error("--validate-content cannot be combined with --suite")
        result = subprocess.run(
            [GODOT, "--headless", "--path", str(PROJECT_ROOT), "--script",
             "res://tests/validate_live_content.gd"], capture_output=True, text=True, timeout=300
        )
        output = result.stdout + "\n" + result.stderr
        print(output)
        (LOG_DIR / "live_content_validation.log").write_text(output, encoding="utf-8")
        return 1 if "SCRIPT ERROR:" in output else result.returncode
    test_files = sorted(TEST_DIR.glob("test_*.gd"))
    if args.suite:
        requested = {name.removeprefix("test_").removesuffix(".gd") for name in args.suite}
        found = {file.stem.removeprefix("test_") for file in test_files}
        missing = sorted(requested - found)
        if missing:
            parser.error("Unknown test suite(s): " + ", ".join(missing))
        test_files = [file for file in test_files if file.stem.removeprefix("test_") in requested]

    if not test_files:
        print("ERROR: No test scripts found.")
        return 1

    results = []
    start = time.monotonic()

    print("\n" + "=" * 78)
    print("CURIOUS EYES - AUTOMATED TEST SUITE")
    print("=" * 78)

    print(f"\nTest scripts discovered: {len(test_files)}\n")

    try:
        with tempfile.TemporaryDirectory(prefix="curious-eyes-regression-") as d:
            temp = Path(d)
            staged = temp / "project"
            print("Preparing isolated project with fixed regression content...", flush=True)
            token = stage_project(staged)
            env = prepare_environment(temp)
            import_project(staged, env)
            user_dir = confirm_user_data(staged, env, token)
            print("Fixture ready. Live content and player data are not used.\n", flush=True)
            try:
                for index, test_file in enumerate(test_files, 1):

                    print(
                        f"[{index}/{len(test_files)}] "
                        f"Running {test_file.stem}...",
                        end=" ",
                        flush=True,
                    )

                    result = run_test(test_file, staged, env)
                    results.append(result)

                    status = "PASS" if result["success"] else "FAIL"

                    print(
                        f"{status} "
                        f"({result['passed']}/{result['total']})"
                    )
            finally:
                # Only delete the uniquely named, Godot-confirmed directory.
                if user_dir.name == token and user_dir.exists():
                    shutil.rmtree(user_dir)
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        print("ERROR: " + str(error))
        return 1

    total_passed = sum(r["passed"] for r in results)
    total_failed = sum(r["failed"] for r in results)
    total_tests = sum(r["total"] for r in results)

    suites_passed = sum(r["success"] for r in results)
    suites_failed = len(results) - suites_passed

    total_script_errors = sum(
        r["script_errors"] for r in results
    )

    duration = time.monotonic() - start

    lines = [
        "",
        "=" * 78,
        "CONSOLIDATED TEST REPORT",
        "=" * 78,
        "",
        f"{'Test Suite':<30}"
        f"{'Passed':>8}"
        f"{'Failed':>8}"
        f"{'Total':>8}"
        f"{'Time':>10}"
        f"{'Status':>10}",
        "-" * 74,
    ]

    for r in results:

        status = "PASS" if r["success"] else "FAIL"

        lines.append(
            f"{r['name']:<30}"
            f"{r['passed']:>8}"
            f"{r['failed']:>8}"
            f"{r['total']:>8}"
            f"{r['duration']:>9.2f}s"
            f"{status:>10}"
        )

    lines.extend([
        "-" * 74,
        f"{'TOTAL':<30}"
        f"{total_passed:>8}"
        f"{total_failed:>8}"
        f"{total_tests:>8}",
        "",
        f"Test suites passed : {suites_passed}/{len(results)}",
        f"Test suites failed : {suites_failed}",
        f"Assertions passed  : {total_passed}",
        f"Assertions failed  : {total_failed}",
        f"Assertions reported: {total_tests}",
        f"Script errors      : {total_script_errors}",
        f"Execution time     : {duration:.2f} seconds",
    ])

    if total_tests > 0:
        success_rate = total_passed / total_tests * 100

        lines.append(
            f"Assertion pass rate: {success_rate:.2f}%"
        )

    if suites_failed:
        lines.append("\nFAILED TEST SUITES:")

        for r in results:
            if not r["success"]:
                lines.append(
                    f"  {r['name']}: {r['log']}"
                )

                if not r["summary_found"]:
                    lines.append(
                        "    Test summary missing"
                    )

    overall = "PASS" if suites_failed == 0 else "FAIL"

    lines.extend([
        "",
        f"OVERALL RESULT: {overall}",
        "=" * 78,
        "",
        f"Detailed logs: {LOG_DIR}",
    ])

    report = "\n".join(lines)

    print(report)

    report_file = LOG_DIR / "summary.txt"
    report_file.write_text(report, encoding="utf-8")

    return 0 if suites_failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
