#!/usr/bin/env python3
"""Step 88: validated, staged release artifacts. Never changes source presets."""
from __future__ import annotations
import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from urllib.parse import urlsplit

import asset_pipeline as assets
import configure_android_icons as android_icons
import finalize_web_branding as web_branding

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = "resources/release_manifest.json"
BUILD_CONFIG = "resources/release_build.json"
SEMVER = re.compile(r"(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})(?:-([A-Za-z0-9.-]{1,32}))?")
HEADER = re.compile(r"(?m)^\[([^\]\r\n]+)\][ \t]*$")
DEV_EXCLUDES = assets.DEV_EXCLUDES
SIGNING_ENV = ("GODOT_ANDROID_KEYSTORE_RELEASE_PATH", "GODOT_ANDROID_KEYSTORE_RELEASE_USER", "GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD")


def read_json(path: Path) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"Expected a JSON object: {path}")
    return data


def https_url(value):
    if not isinstance(value, str) or len(value) > 2048 or any(c.isspace() for c in value):
        return False
    parsed = urlsplit(value)
    return parsed.scheme == "https" and bool(parsed.hostname) and parsed.username is None and parsed.password is None


def validate_manifest(data, production=False):
    version = data.get("version")
    match = SEMVER.fullmatch(version) if isinstance(version, str) else None
    if not match:
        raise ValueError("version must be MAJOR.MINOR.PATCH (optional -dev suffix)")
    if production and match.group(4):
        raise ValueError("Set a stable release version in resources/release_manifest.json before building.")
    build = data.get("build")
    if type(build) is not int or not 1 <= build <= 2_100_000_000:
        raise ValueError("build must be a positive Android versionCode <= 2100000000")
    date = data.get("release_date", "")
    if not isinstance(date, str) or (production and not date):
        raise ValueError("Set an explicit ISO release_date (YYYY-MM-DD) before production export.")
    if date and dt.date.fromisoformat(date).isoformat() != date:
        raise ValueError("release_date must be YYYY-MM-DD")
    if data.get("channel") not in ("development", "production"):
        raise ValueError("channel must be development or production")
    notes = data.get("notes")
    if not isinstance(notes, list) or not 1 <= len(notes) <= 8 or any(not isinstance(x, str) or not x.strip() or len(x) > 180 or "\n" in x or "\r" in x for x in notes):
        raise ValueError("Provide 1–8 single-line changelog notes of <=180 characters.")
    for key in ("show_whats_new", "auto_check_updates"):
        if type(data.get(key)) is not bool:
            raise ValueError(f"{key} must be true or false")
    for key in ("update_manifest_url", "download_url"):
        if not isinstance(data.get(key), str) or (data[key] and not https_url(data[key])):
            raise ValueError(f"{key} must be an HTTPS URL or an empty string")
    if data["auto_check_updates"] and not data["update_manifest_url"]:
        raise ValueError("Automatic update checking needs update_manifest_url.")
    return data


def validate_config(data):
    for key in ("godot_version", "web_preset", "android_preset"):
        if not isinstance(data.get(key), str):
            raise ValueError(f"Invalid release build config: {key}")
    if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?\.stable", data["godot_version"]):
        raise ValueError("godot_version must identify a stable Godot release.")
    if type(data.get("prune_unused_art")) is not bool:
        raise ValueError("prune_unused_art must be true or false.")
    return data


def sections(text):
    matches = list(HEADER.finditer(text))
    return {
        m.group(1): text[m.end():matches[i+1].start() if i+1 < len(matches) else len(text)]
        for i, m in enumerate(matches)
    }


def field(content, key, default=""):
    match = re.search(r"(?m)^" + re.escape(key) + r"\s*=\s*([^\r\n]+)", content)
    return match.group(1).strip().strip('"') if match else default


def set_field(content, key, value):
    line = f"{key}={value}"
    pattern = r"(?m)^" + re.escape(key) + r"[ \t]*=.*$"
    if re.search(pattern, content):
        return re.sub(pattern, lambda _: line, content)
    return content.rstrip() + "\n" + line + "\n\n"


def replace_section(text, name, transform):
    pattern = r"(?ms)^\[" + re.escape(name) + r"\][ \t]*\n(.*?)(?=^\[|\Z)"
    result, count = re.subn(pattern, lambda m: f"[{name}]\n" + transform(m.group(1)), text)
    if count != 1:
        raise ValueError(f"Expected exactly one section [{name}]")
    return result


def select_preset(text, platform, name=""):
    matches = [(key, field(content, "name")) for key, content in sections(text).items()
               if re.fullmatch(r"preset\.\d+", key) and field(content, "platform") == platform
               and (not name or field(content, "name") == name)]
    if len(matches) != 1:
        raise ValueError(f"Expected one {platform} preset; configure its exact name in {BUILD_CONFIG}. Found {len(matches)}.")
    if not matches[0][1]:
        raise ValueError(f"Unnamed {platform} export preset.")
    return matches[0]


def prepare_preset(text, data, platform, name="", aab=False):
    key, preset = select_preset(text, platform, name)
    def filters(content):
        content = set_field(content, "export_filter", '"all_resources"')
        # Preserve existing filters; only add known development exclusions.
        old = [v for v in field(content, "exclude_filter").split(",") if v]
        return set_field(content, "exclude_filter", json.dumps(",".join(dict.fromkeys(old + list(DEV_EXCLUDES)))))
    text = replace_section(text, key, filters)
    if platform == "Android":
        def opts(content):
            content = set_field(content, "version/code", str(data["build"]))
            content = set_field(content, "version/name", json.dumps(data["version"]))
            content = set_field(content, "gradle_build/export_format", "1" if aab else "0")
            if aab:
                content = set_field(content, "gradle_build/use_gradle_build", "true")
            content = set_field(content, "package/signed", "true")
            content = set_field(content, "permissions/internet", "true")
            return content
        text = replace_section(text, key + ".options", opts)
        text, _ = android_icons.update(text)
    return text, preset


def stamp_stage(stage, data):
    data = dict(data, channel="production")
    file = stage / MANIFEST
    file.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    path = stage / "project.godot"
    content = path.read_text(encoding="utf-8")
    content = replace_section(content, "application", lambda section: set_field(section, "config/version", json.dumps(data["version"])))
    path.write_text(content, encoding="utf-8")


def run(command, env=None, cwd=ROOT, strict=False):
    print(">", " ".join(map(str, command)), flush=True)
    result = subprocess.run([str(x) for x in command], cwd=cwd, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(result.stdout, end="", flush=True)
    if result.returncode or (strict and re.search(r"SCRIPT ERROR:|Parse Error:|(?:^|\s)ERROR:", result.stdout)):
        raise RuntimeError(f"Command failed ({result.returncode}): {command[0]}")


def require_signing():
    if any(not os.environ.get(key) for key in SIGNING_ENV):
        raise ValueError("Android production export needs all three GODOT_ANDROID_KEYSTORE_RELEASE_* environment variables. Reuse your existing signing key.")
    if not Path(os.environ[SIGNING_ENV[0]]).is_file():
        raise ValueError("Release keystore not found.")


def validate_playable(stage):
    data = read_json(stage / "levels/level_registry.json")
    enabled = [level for cat in data.get("categories", []) if cat.get("enabled", True)
               for level in cat.get("levels", []) if level.get("enabled", True)]
    if not enabled:
        raise ValueError("No enabled game levels. Register at least one level before release.")


def verify_output(path):
    if not path.is_file() or path.stat().st_size == 0:
        raise RuntimeError(f"Missing expected export artifact {path.name}")


def verify_android(path):
    with zipfile.ZipFile(path) as archive:
        if archive.testzip():
            raise RuntimeError(f"Corrupt Android artifact: {path.name}")
        if path.suffix == ".aab":
            names = archive.namelist()
            if not any(n.startswith("META-INF/") and n.upper().endswith((".RSA", ".DSA", ".EC")) for n in names):
                raise RuntimeError("AAB has no signing certificate.")
    if path.suffix == ".apk":
        sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
        sign = shutil.which("apksigner")
        if not sign and sdk:
            candidates = sorted(Path(sdk).glob("build-tools/*/apksigner"), reverse=True)
            sign = str(candidates[0]) if candidates else None
        if not sign:
            raise RuntimeError("Android apksigner not found; cannot verify signed APK.")
        run([sign, "verify", path])
    else:
        java = shutil.which("jarsigner")
        if not java:
            raise RuntimeError("jarsigner not found; cannot verify signed AAB.")
        run([java, "-verify", path])


def archive_web(web, target):
    for name in ("index.html", "index.pck", "index.wasm", "index.js"):
        verify_output(web / name)
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for path in sorted(web.rglob("*")):
            if path.is_file():
                archive.write(path, path.relative_to(web).as_posix())
    with zipfile.ZipFile(target) as archive:
        if archive.testzip():
            raise RuntimeError("Web archive failed integrity check.")


def release_metadata(destination, data, files):
    public = {"version": data["version"], "build": data["build"], "release_date": data["release_date"]}
    (destination / "latest.json").write_text(json.dumps(public, indent=2) + "\n", encoding="utf-8")
    notes = f"# Curious Eyes {data['version']} (build {data['build']})\n\n" + "\n".join("- " + s for s in data["notes"]) + "\n"
    (destination / "release_notes.md").write_text(notes, encoding="utf-8")
    listed = [*files, destination / "latest.json", destination / "release_notes.md"]
    (destination / "SHA256SUMS.txt").write_text("".join(f"{assets.sha(path)}  {path.name}\n" for path in sorted(listed)), encoding="utf-8")


def build(targets, data, config, output):
    binary = assets.godot_command()
    version = subprocess.check_output([binary, "--version"], text=True).strip()
    if not version.startswith(config["godot_version"] + "."):
        raise ValueError(f"Godot version mismatch: expected {config['godot_version']}, got {version}")
    if any(t in ("apk", "aab") for t in targets):
        require_signing()
    presets = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")
    for platform, target in [("Web", "web"), ("Android", "apk"), ("Android", "aab")]:
        if target in targets:
            select_preset(presets, platform, config["web_preset" if platform == "Web" else "android_preset"])
    if output.exists():
        raise ValueError(f"Release destination already exists: {output}. Choose a new output.")
    # No release artifact is produced until the full isolated regression passes.
    run([sys.executable, ROOT / "tools/run_tests.py"], env=dict(os.environ, GODOT_BIN=binary))
    for suite in ("release_tests", "performance/tests", "launchers/tests", "content_tests"):
        run([sys.executable, "-m", "unittest", "discover", "-s", ROOT / "tools" / suite, "-v"])
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ce-release-stage-") as tmp, tempfile.TemporaryDirectory(prefix=".ce-release-output-", dir=output.parent) as staging_out:
        stage = Path(tmp) / "project"
        destination = Path(staging_out) / "release"
        destination.mkdir()
        omit = assets.prune_candidates(ROOT) if config["prune_unused_art"] else []
        print(f"Pruning {len(omit)} literal-unreferenced artwork files from temporary export only.", flush=True)
        assets.stage_export(ROOT, stage, omit, downloadable=True)
        stamp_stage(stage, data)
        validate_playable(stage)
        run([binary, "--headless", "--path", stage, "--editor", "--import", "--quit"], strict=True)
        run([binary, "--headless", "--path", stage, "--script", "res://tests/validate_live_content.gd"], strict=True)
        original = (stage / "export_presets.cfg").read_text(encoding="utf-8")
        files = []
        prefix = f"curious-eyes-{data['version']}"
        android_staged = False
        for target in sorted(targets, key=lambda t: t != "web"):
            if target != "web" and not android_staged:
                stage = Path(tmp) / "android-project"
                assets.stage_export(ROOT, stage, omit, downloadable=True)
                stamp_stage(stage, data)
                validate_playable(stage)
                run([binary, "--headless", "--path", stage, "--editor", "--import", "--quit"], strict=True)
                run([binary, "--headless", "--path", stage, "--script", "res://tests/validate_live_content.gd"], strict=True)
                original = (stage / "export_presets.cfg").read_text(encoding="utf-8")
                android_staged = True
            platform = "Web" if target == "web" else "Android"
            changed, name = prepare_preset(original, data, platform, config["web_preset" if target == "web" else "android_preset"], target == "aab")
            (stage / "export_presets.cfg").write_text(changed, encoding="utf-8")
            cmd = [binary, "--headless", "--path", stage]
            if target == "web":
                web = Path(tmp) / "web"
                web.mkdir()
                raw = web / "index.html"
                run(cmd + ["--export-release", name, raw], strict=True)
                web_branding.finalize(ROOT, raw)
                (web / "latest.json").write_text(json.dumps({"version": data["version"], "build": data["build"], "release_date": data["release_date"]}, indent=2) + "\n")
                path = destination / f"{prefix}-web.zip"
                archive_web(web, path)
            else:
                path = destination / f"{prefix}.{target}"
                if field(sections(changed)[select_preset(changed, "Android", name)[0] + ".options"], "gradle_build/use_gradle_build") == "true" and not (stage / "android/build/build.gradle").is_file():
                    cmd += ["--install-android-build-template"]
                run(cmd + ["--export-release", name, path], strict=True)
                verify_output(path)
                verify_android(path)
            verify_output(path)
            files.append(path)
        release_metadata(destination, data, files)
        # Move only after *all* requested artifacts, metadata, and hashes succeed.
        destination.rename(output)
    print(f"Release ready: {output}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("task", choices=("check", "build", "version"))
    parser.add_argument("--target", action="append", choices=("web", "apk", "aab"))
    parser.add_argument("--output", type=Path)
    parser.add_argument("--production", action="store_true", help="Require stable version and release date during check.")
    args = parser.parse_args()
    try:
        data = validate_manifest(read_json(ROOT / MANIFEST), args.production or args.task == "build")
        config = validate_config(read_json(ROOT / BUILD_CONFIG))
        if args.task == "version":
            print(data["version"])
        elif args.task == "check":
            print(f"Release metadata valid: {data['version']} (build {data['build']})")
        else:
            targets = list(dict.fromkeys(args.target or ["web", "apk", "aab"]))
            output = (args.output or ROOT / "build/releases" / ("v" + data["version"])).resolve()
            build(targets, data, config, output)
        return 0
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        print(f"RELEASE BLOCKED: {exc}", file=sys.stderr)
        return 1
if __name__ == "__main__":
    raise SystemExit(main())
