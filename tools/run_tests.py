
import argparse
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
TEST_DIR = PROJECT_ROOT / "tests"
LOG_DIR = PROJECT_ROOT / "build" / "test_logs"

GODOT = (
    shutil.which("godot")
    or shutil.which("godot4")
    or "/Applications/Godot.app/Contents/MacOS/Godot"
)


def run_test(test_file):
    start = time.monotonic()

    relative_path = test_file.relative_to(
        PROJECT_ROOT
    ).as_posix()

    command = [
        GODOT,
        "--headless",
        "--path", str(PROJECT_ROOT),
        "--script", f"res://{relative_path}",
    ]

    timed_out = False

    try:
        result = subprocess.run(
            command,
            capture_output=True,
            text=True,
            timeout=180,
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


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Run all test suites or select specific suites."
    )
    parser.add_argument(
        "-s",
        "--suite",
        nargs="+",
        metavar="NAME",
        help=(
            "suite name(s) to run (for example: home_screen gameplay_back); "
            "the test_ prefix is optional"
        ),
    )
    args = parser.parse_args(argv)

    LOG_DIR.mkdir(parents=True, exist_ok=True)

    test_files = sorted(TEST_DIR.glob("test_*.gd"))

    if not test_files:
        print("ERROR: No test scripts found.")
        return 1

    if args.suite:
        suites_by_name = {
            test_file.stem.removeprefix("test_"): test_file
            for test_file in test_files
        }
        selected_names = {
            name.removeprefix("test_")
            for name in args.suite
        }
        unknown_names = selected_names - suites_by_name.keys()

        if unknown_names:
            print(
                "ERROR: Unknown test suite(s): "
                + ", ".join(sorted(unknown_names))
            )
            print(
                "Available suites: "
                + ", ".join(sorted(suites_by_name))
            )
            return 1

        test_files = [
            test_file
            for test_file in test_files
            if test_file.stem.removeprefix("test_") in selected_names
        ]

    if not Path(GODOT).is_file():
        print("ERROR: Godot executable not found.")
        return 1

    results = []
    start = time.monotonic()

    print("\n" + "=" * 78)
    print("CURIOUS EYES - AUTOMATED TEST SUITE")
    print("=" * 78)

    print(f"\nTest scripts discovered: {len(test_files)}\n")

    for index, test_file in enumerate(test_files, 1):

        print(
            f"[{index}/{len(test_files)}] "
            f"Running {test_file.stem}...",
            end=" ",
            flush=True,
        )

        result = run_test(test_file)
        results.append(result)

        status = "PASS" if result["success"] else "FAIL"

        print(
            f"{status} "
            f"({result['passed']}/{result['total']})"
        )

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
