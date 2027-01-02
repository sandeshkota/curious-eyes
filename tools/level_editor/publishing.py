"""Step 91: editor-only reviewed, immutable content releases using a dedicated Git clone."""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import content_publish as cp
from asset_pipeline import sha, atomic_write
from world_ids import valid as valid_share_id

REMOTE = "https://github.com/sandeshkota/curious-eyes-content.git"
REMOTES = {
    REMOTE, REMOTE[:-4],
    "git@github.com:sandeshkota/curious-eyes-content.git",
    "ssh://git@github.com/sandeshkota/curious-eyes-content.git",
}
PAGES = "https://sandeshkota.github.io/curious-eyes-content/catalog.json"
HEX = re.compile(r"[0-9a-f]{64}\Z")
COMMIT = re.compile(r"[0-9a-f]{40,64}\Z")
EMPTY = {"schema_version": 1, "protocol": 1, "categories": []}


class PublishError(ValueError):
    pass


def stamp():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def read_json(path, default=None):
    return cp.read(path) if path.is_file() else default


def write_json(path, data):
    atomic_write(path, cp.encode(data))


def managed_path(root, name):
    """Do not follow symlinks, even if they point inside the checkout."""
    root = Path(root).resolve()
    result = root
    for part in name.split("/"):
        if part in ("", ".", "..") or "\\" in part:
            raise PublishError("Invalid managed path.")
        result = result / part
        if result.is_symlink():
            raise PublishError(f"Symbolic link not allowed: {name}")
    return result


def catalog_files(catalog):
    """Validate the public catalog schema and derive paths, never accept supplied URLs."""
    if not isinstance(catalog, dict) or catalog.get("schema_version") != 1 or catalog.get("protocol") != 1:
        raise PublishError("Unsupported content catalog.")
    if len(cp.encode(catalog)) > 1048576:
        raise PublishError("Catalog exceeds 1 MiB.")
    worlds = catalog.get("categories")
    if not isinstance(worlds, list) or len(worlds) > 100:
        raise PublishError("Invalid world list.")
    ids, codes, aliases, files = set(), set(), set(), {}
    count = 0
    for world in worlds:
        cid = cp.ident(world["id"])
        if cid.lower() in ids or not isinstance(world.get("name"), str) or not world["name"].strip() or len(world["name"]) > 100:
            raise PublishError("Duplicate world ID or invalid world name.")
        ids.add(cid.lower())
        if "share_id" in world:
            alias = world["share_id"]
            if not valid_share_id(alias) or alias in aliases:
                raise PublishError("Invalid or duplicate public World ID.")
            aliases.add(alias)
        description = world.get("description", "")
        if not isinstance(description, str) or len(description) > 1000 or type(world.get("enabled", True)) is not bool:
            raise PublishError("Invalid world metadata.")
        if "unlock_code_hash" in world:
            code = world["unlock_code_hash"]
            if not isinstance(code, str) or not HEX.fullmatch(code) or code in codes:
                raise PublishError("Invalid or repeated world unlock code digest.")
            codes.add(code)
        levels = world.get("levels")
        if not isinstance(levels, list) or not 1 <= len(levels) <= 100:
            raise PublishError("Invalid level list.")
        for row in levels:
            lid = cp.ident(row["id"])
            if lid.lower() in ids:
                raise PublishError("Duplicate content ID.")
            ids.add(lid.lower())
            count += 1
            h, size = row.get("sha256"), row.get("bytes")
            if (count > 2000 or not isinstance(h, str) or not HEX.fullmatch(h)
                    or type(size) is not int or not 1 <= size <= 128 * 1048576
                    or not isinstance(row.get("name"), str) or not row["name"].strip()
                    or len(row["name"]) > 100 or type(row.get("enabled", True)) is not bool):
                raise PublishError("Invalid level revision.")
            files[f"worlds/{cid}/levels/{lid}_{h}.zip"] = (h, size)
    return files


def changes(old, new):
    """Compare a complete catalog; moving a level changes both world paths."""
    before, after = ({w["id"]: w for w in c["categories"]} for c in (old, new))
    rows = []
    for cid in dict.fromkeys([*after, *before]):
        a, b = before.get(cid), after.get(cid)
        old_levels = {r["id"]: r for r in (a or {}).get("levels", [])}
        new_levels = {r["id"]: r for r in (b or {}).get("levels", [])}
        added = len(new_levels.keys() - old_levels.keys())
        removed = len(old_levels.keys() - new_levels.keys())
        updated = sum(old_levels[k]["sha256"] != new_levels[k]["sha256"] for k in old_levels.keys() & new_levels.keys())
        level_changes = []
        for lid in dict.fromkeys([*new_levels, *old_levels]):
            prior, current = old_levels.get(lid), new_levels.get(lid)
            change = "New" if prior is None else "Removed" if current is None else "Updated" if prior != current else "Unchanged"
            level_changes.append({"id": lid, "name": (current or prior)["name"], "status": change,
                                  "old_revision": prior["sha256"][:12] if prior else None,
                                  "new_revision": current["sha256"][:12] if current else None,
                                  "bytes": current["bytes"] if current else 0})
        rows.append({"id": cid, "name": (b or a)["name"],
                     "status": "New" if a is None else "Unpublish" if b is None else "Updated" if a != b else "Unchanged",
                     "levels": len(new_levels), "added": added, "updated": updated, "removed": removed,
                     "bytes": sum(r["bytes"] for r in new_levels.values()), "level_changes": level_changes})
    old_files, new_files = catalog_files(old), catalog_files(new)
    return {"worlds": rows, "changed": old != new, "order_changed": list(before) != list(after),
            "levels": len(new_files), "bytes": sum(s for _, s in new_files.values()),
            "new_packages": len(new_files.keys() - old_files.keys()),
            "new_bytes": sum(new_files[k][1] for k in new_files.keys() - old_files.keys()),
            "reused": len(new_files.keys() & old_files.keys())}


class Dashboard:
    def __init__(self, project, allowed_remotes=REMOTES):
        self.project = project
        self.root = project.root
        self.store = self.root / ".godot/level_editor/publishing"
        self.config_file = self.store / "connection.json"
        self.review_file = self.store / "review.json"
        self.pending_file = self.store / "pending.json"
        self.receipt_file = self.store / "last_push.json"
        self.allowed_remotes = allowed_remotes

    def git(self, repo, *args, timeout=25, check=True):
        # Never invoke a shell, inherit caller's Git authentication, and do not
        # display Git stderr (which can contain credentials/remote URLs).
        env = dict(os.environ, GIT_TERMINAL_PROMPT="0", GCM_INTERACTIVE="Never")
        for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR"):
            env.pop(key, None)
        command = ["git", "-C", str(repo), "-c", "core.hooksPath=/dev/null", *args]
        try:
            result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, timeout=timeout)
        except (OSError, subprocess.TimeoutExpired) as e:
            raise PublishError("Git is unavailable or timed out. Check Git, network and authentication.") from e
        if check and result.returncode:
            raise PublishError(f"Git {args[0]} failed. Check the clone, Git identity, credentials or network in Terminal.")
        return result

    def git_text(self, repo, *args, **kw):
        return self.git(repo, *args, **kw).stdout.decode("utf-8", errors="replace").strip()

    def inspect(self, path, branch, clean=False):
        if not isinstance(path, str) or not path.strip() or not isinstance(branch, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._/-]{0,99}", branch):
            raise PublishError("Enter a separate Git clone and its publishing branch (usually main).")
        repo = Path(path).expanduser().resolve()
        if repo == self.root or repo.is_relative_to(self.root) or self.root.is_relative_to(repo) or (repo / "project.godot").exists():
            raise PublishError("The content clone must be separate from the game project.")
        if not repo.is_dir() or Path(self.git_text(repo, "rev-parse", "--show-toplevel")).resolve() != repo:
            raise PublishError("Choose the root of the dedicated content repository.")
        if (self.git_text(repo, "remote", "get-url", "--all", "origin") not in self.allowed_remotes
                or self.git_text(repo, "remote", "get-url", "--push", "--all", "origin") not in self.allowed_remotes):
            raise PublishError("Origin must be sandeshkota/curious-eyes-content (HTTPS or SSH).")
        if self.git_text(repo, "branch", "--show-current") != branch:
            raise PublishError("Switch the content clone to the selected publishing branch first.")
        if self.git(repo, "check-ref-format", "refs/heads/" + branch, check=False).returncode:
            raise PublishError("Invalid branch name.")
        # No merge, rebase or cherry-pick in progress.
        for item in ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply"):
            p = Path(self.git_text(repo, "rev-parse", "--git-path", item))
            if (repo / p).exists():
                raise PublishError("Finish the in-progress Git operation in Terminal.")
        head = self.git_text(repo, "rev-parse", "HEAD")
        if not COMMIT.fullmatch(head):
            raise PublishError("The content repository needs an initial committed catalog.")
        dirty = bool(self.git_text(repo, "status", "--porcelain", "--untracked-files=all"))
        if dirty and clean:
            raise PublishError("Content clone has local changes. Commit or resolve them in Terminal; no files were overwritten.")
        return {"path": str(repo), "branch": branch, "head": head, "dirty": dirty}

    def connection(self, clean=False):
        config = read_json(self.config_file)
        if not config:
            raise PublishError("Connect the separate content repository first.")
        result = self.inspect(config["path"], config["branch"], clean)
        return Path(result["path"]), result

    def connect(self, request):
        if self.pending_file.exists():
            raise PublishError("Resolve the pending push before changing the connected repository.")
        info = self.inspect(request.get("path"), request.get("branch", "main"), clean=True)
        self.read_catalog(Path(info["path"]), info["head"])
        write_json(self.config_file, {k: info[k] for k in ("path", "branch")})
        return {"ok": True, **info}

    def blob(self, repo, ref, name, limit):
        if not COMMIT.fullmatch(ref):
            raise PublishError("Invalid history reference.")
        spec = ref + ":" + name
        try:
            size = int(self.git_text(repo, "cat-file", "-s", spec))
        except (ValueError, PublishError) as e:
            raise PublishError(f"Missing required committed file: {name}") from e
        if size > limit:
            raise PublishError(f"Committed file exceeds size limit: {name}")
        raw = self.git(repo, "show", spec).stdout
        if len(raw) != size:
            raise PublishError(f"Invalid committed file: {name}")
        return raw

    def read_catalog(self, repo, ref):
        data = json.loads(self.blob(repo, ref, "catalog.json", 1048576))
        catalog_files(data)
        return data

    def history(self, repo):
        raw = self.git_text(repo, "log", "-n", "30", "--format=%H%x00%aI%x00%s", "--", "catalog.json")
        result = []
        for line in raw.splitlines():
            bits = line.split("\0", 2)
            if len(bits) == 3 and COMMIT.fullmatch(bits[0]):
                result.append(dict(commit=bits[0], date=bits[1], message=bits[2]))
        return result

    def fingerprint(self):
        """Detect edits to the registry, active remote levels, source art and protocol config."""
        files = {self.root / "levels/level_registry.json"}
        registry = cp.read(next(iter(files)))
        config = self.root / "resources/content_config.tres"
        if config.is_file():
            files.add(config)
        for c in registry["categories"]:
            if c.get("distribution") != "downloadable" or not c.get("enabled", True):
                continue
            for entry in c["levels"]:
                if not entry.get("enabled", True):
                    continue
                path = cp.source_path(self.root, entry["path"], "levels/")
                files.add(path)
                for row, field in cp.references(cp.read(path)):
                    files.add(cp.source_path(self.root, row[field], "assets/"))
        return cp.digest(cp.encode({p.relative_to(self.root).as_posix(): sha(p) for p in sorted(files)}))

    def draft(self):
        record = read_json(self.review_file)
        if not record or not re.fullmatch(r"[0-9a-f]{32}", record.get("token", "")):
            raise PublishError("Build and review a release first.")
        return record, self.store / ("draft-" + record["token"])

    def build(self, request, rollback=None):
        repo, info = self.connection(clean=True)
        if self.pending_file.exists():
            raise PublishError("Push the existing release before preparing another.")
        old = self.read_catalog(repo, info["head"])
        token = uuid.uuid4().hex
        self.store.mkdir(parents=True, exist_ok=True)
        folder = self.store / ("draft-" + token)
        folder.mkdir()
        warnings = []
        try:
            if rollback:
                if rollback not in {h["commit"] for h in self.history(repo)}:
                    raise PublishError("Choose a revision from the displayed release history.")
                new = self.read_catalog(repo, rollback)
                for path, (h, size) in catalog_files(new).items():
                    data = self.blob(repo, rollback, path, size)
                    if len(data) != size or cp.digest(data) != h:
                        raise PublishError(f"Corrupt historical package: {path}")
                    atomic_write(managed_path(folder, path), data)
                write_json(folder / "catalog.json", new)
                fingerprint = None
            else:
                # The dashboard uses saved data, validates the full registry and
                # checks that one starter level remains in the Android build.
                registry = self.project.checked_registry(request)["data"]
                errors = self.project.validator("registry", registry)
                if errors:
                    raise PublishError("Registry validation failed: " + "; ".join(errors))
                if not any(c.get("distribution", "bundled") != "downloadable" and c.get("enabled", True)
                           and any(l.get("enabled", True) for l in c["levels"]) for c in registry["categories"]):
                    raise PublishError("Keep at least one enabled bundled starter level.")
                fingerprint = self.fingerprint()
                self.project.checked_registry(request)
                def validate(data):
                    result = self.project.verify_level(data)
                    warnings.extend(f"{data['id']}: {w}" for w in result.get("warnings", []))
                # The existing Step 90 CLI refuses output into game source.
                # Build in temporary external staging, then move into Godot's
                # ignored cache; never relax that protection.
                with tempfile.TemporaryDirectory(prefix="ce-release-") as temp:
                    generated = Path(temp) / "packages"
                    cp.publish(self.root, generated, validator=validate)
                    folder.rmdir()
                    shutil.move(str(generated), str(folder))
                if fingerprint != self.fingerprint():
                    raise PublishError("Saved content changed during packaging. Build a fresh review.")
                new = cp.read(folder / "catalog.json")
            diff = changes(old, new)
            # Verify all referenced package bytes, including rollback files.
            for path, (h, size) in catalog_files(new).items():
                file = managed_path(folder, path)
                if not file.is_file() or file.stat().st_size != size or sha(file) != h:
                    raise PublishError(f"Draft package verification failed: {path}")
            record = {"token": token, "created": stamp(), "connection": {k: info[k] for k in ("path", "branch", "head")},
                      "fingerprint": fingerprint, "rollback": rollback, "catalog_sha": sha(folder / "catalog.json"),
                      "diff": diff, "warnings": warnings}
            # Only flip the review pointer after successful validation.
            write_json(self.review_file, record)
        except Exception:
            shutil.rmtree(folder, ignore_errors=True)
            raise
        for stale in self.store.glob("draft-*"):
            if stale != folder and stale.is_dir() and not stale.is_symlink():
                shutil.rmtree(stale, ignore_errors=True)
        return {"ok": True, "review": record}

    def remote_head(self, repo, branch):
        ref = "refs/heads/" + branch
        raw = self.git_text(repo, "ls-remote", "--exit-code", "origin", ref, timeout=60)
        parts = raw.split()
        if len(parts) != 2 or parts[1] != ref or not COMMIT.fullmatch(parts[0]):
            raise PublishError("Publishing branch not found on origin. Push the initial catalog in Terminal.")
        return parts[0]

    def push_pending(self, request):
        pending = read_json(self.pending_file)
        if not pending or request.get("confirm_commit") != pending["commit"]:
            raise PublishError("Confirm the exact pending release commit.")
        repo, info = self.connection(clean=True)
        if any(info[k] != pending[k] for k in ("path", "branch")) or info["head"] != pending["commit"]:
            raise PublishError("The pending commit is no longer the checkout HEAD. Resolve in Terminal.")
        remote = self.remote_head(repo, info["branch"])
        if remote != pending["commit"]:
            if remote != pending["parent"]:
                raise PublishError("Origin changed since this release was committed. Do not force-push; resolve in Terminal.")
            self.git(repo, "push", "--no-follow-tags", "--recurse-submodules=no", "origin", pending["commit"] + ":refs/heads/" + info["branch"], timeout=180)
            if self.remote_head(repo, info["branch"]) != pending["commit"]:
                raise PublishError("Push not confirmed. Retry the pending release; never force-push.")
        receipt = {**pending, "pushed_at": stamp()}
        write_json(self.receipt_file, receipt)
        self.pending_file.unlink()
        return {"ok": True, "message": "GitHub branch updated. Wait for Pages deployment before refreshing the game.", "receipt": receipt}

    def publish(self, request):
        if self.pending_file.exists():
            raise PublishError("There is already a pending release. Retry its push first.")
        record, folder = self.draft()
        if request.get("confirm_token") != record["token"]:
            raise PublishError("Review changed. Confirm the latest draft.")
        repo, info = self.connection(clean=True)
        if any(info[k] != record["connection"][k] for k in ("path", "branch", "head")):
            raise PublishError("Checkout changed since review. Prepare another draft.")
        if record["fingerprint"] is not None and self.fingerprint() != record["fingerprint"]:
            raise PublishError("Saved levels, registry or artwork changed. Prepare another draft.")
        if not record["diff"]["changed"]:
            raise PublishError("No catalog changes to publish.")
        if sha(folder / "catalog.json") != record["catalog_sha"]:
            raise PublishError("Draft catalog changed after review.")
        new = cp.read(folder / "catalog.json")
        packages = catalog_files(new)
        old = self.read_catalog(repo, info["head"])
        # Recheck all bytes and all destination paths before writing anything.
        paths = {name: managed_path(repo, name) for name in packages}
        for name, file in paths.items():
            h, size = packages[name]
            source = managed_path(folder, name)
            if not source.is_file() or source.stat().st_size != size or sha(source) != h:
                raise PublishError(f"Draft package changed: {name}")
            if file.exists() and (not file.is_file() or file.stat().st_size != size or sha(file) != h):
                raise PublishError(f"Existing immutable package conflicts: {name}")
        metadata = {"catalog.json": cp.encode(new), ".nojekyll": b""}
        for world in new["categories"]:
            metadata[f"worlds/{world['id']}/manifest.json"] = cp.encode(world)
        removed = {f"worlds/{w['id']}/manifest.json" for w in old["categories"]} - metadata.keys()
        for name in (*metadata, *removed):
            file = managed_path(repo, name)
            if file.exists() and not file.is_file():
                raise PublishError(f"Expected a regular file: {name}")
        if self.remote_head(repo, info["branch"]) != info["head"]:
            raise PublishError("Local branch is not at the remote HEAD. Pull/reconcile in Terminal and review again.")
        # No writes until the reviewed snapshot and remote tip agree. A failed
        # local operation leaves the clone for inspection, never resets user data.
        _, latest = self.connection(clean=True)
        if latest["head"] != info["head"]:
            raise PublishError("Checkout changed while checking origin. Review again.")
        if record["fingerprint"] is not None and self.fingerprint() != record["fingerprint"]:
            raise PublishError("Saved content changed while checking origin. Review again.")
        touched = []
        for name, file in paths.items():
            if not file.exists():
                atomic_write(file, managed_path(folder, name).read_bytes())
            # Include existing ignored files in the explicit Git add.
            touched.append(name)
        for name in removed:
            file = managed_path(repo, name)
            if file.exists():
                file.unlink()
                touched.append(name)
        for name, body in metadata.items():
            atomic_write(managed_path(repo, name), body)
            touched.append(name)
        # Batch arguments for macOS and Windows command-size limits.
        for i in range(0, len(touched), 40):
            self.git(repo, "add", "-f", "-A", "--", *touched[i:i+40])
        staged = set(self.git(repo, "diff", "--cached", "--no-renames", "--name-only", "-z").stdout.decode().strip("\0").split("\0"))
        if not staged <= set(touched) or staged == {""}:
            raise PublishError("Unexpected staged changes; inspect the clone in Terminal before committing.")
        for name in set(packages) | staged:
            if name in removed:
                continue
            body = self.git(repo, "show", ":" + name).stdout
            if name in packages:
                h, size = packages[name]
                if len(body) != size or cp.digest(body) != h:
                    raise PublishError("Git modified an immutable package while staging. Check Git filters/LFS.")
            elif body != metadata[name]:
                raise PublishError("Git modified reviewed catalog metadata while staging. Check Git filters/line endings.")
        message = ("Rollback Curious Eyes catalog to " + record["rollback"][:12] if record["rollback"]
                   else "Publish Curious Eyes content " + record["catalog_sha"][:12])
        self.git(repo, "commit", "-m", message, timeout=60)
        commit = self.git_text(repo, "rev-parse", "HEAD")
        if self.git_text(repo, "rev-parse", "HEAD^") != info["head"]:
            raise PublishError("Unexpected commit parent; inspect the clone in Terminal.")
        committed = set(self.git(repo, "diff-tree", "--no-commit-id", "--no-renames", "--name-only", "-r", "-z", commit).stdout.decode().strip("\0").split("\0"))
        if committed != staged:
            raise PublishError("Unexpected files in local commit; inspect in Terminal before pushing.")
        pending = {**{k: info[k] for k in ("path", "branch")}, "commit": commit, "parent": info["head"], "created": stamp(), "message": message}
        write_json(self.pending_file, pending)
        self.review_file.unlink(missing_ok=True)
        shutil.rmtree(folder, ignore_errors=True)
        try:
            return self.push_pending({"confirm_commit": commit})
        except PublishError as exc:
            return {"ok": True, "pending": pending, "message": "Release committed locally; push is not confirmed. " + str(exc)}

    def status(self):
        config = read_json(self.config_file, {})
        pending = read_json(self.pending_file)
        record = read_json(self.review_file)
        result = {"ok": True, "config": config, "pending": pending, "review": record, "pages": PAGES,
                  "last_push": read_json(self.receipt_file), "history": [], "worlds": [], "repo": None}
        baseline = EMPTY
        if config:
            try:
                repo, info = self.connection()
                result["repo"] = info
                baseline = self.read_catalog(repo, info["head"])
                result["history"] = self.history(repo)
                if record:
                    result["review_stale"] = any(info[k] != record["connection"][k] for k in ("path", "branch", "head"))
                    if not result["review_stale"] and record["fingerprint"] is not None:
                        try:
                            result["review_stale"] = self.fingerprint() != record["fingerprint"]
                        except (ValueError, OSError, KeyError, TypeError):
                            result["review_stale"] = True
            except (PublishError, ValueError, OSError, KeyError) as e:
                result["repo_error"] = str(e)
                result["repo"] = None
        known = {c["id"]: c for c in baseline["categories"]}
        for c in self.project.registry_data()["data"]["categories"]:
            previous = known.pop(c["id"], None)
            count = sum(l.get("enabled", True) for l in c["levels"])
            remote = c.get("distribution") == "downloadable"
            eligible = remote and c.get("enabled", True) and count > 0
            label = ("In catalog — review changes" if previous else "Draft") if eligible else ("Will unpublish" if previous else "Bundled" if not remote else "Unpublished")
            result["worlds"].append(dict(id=c["id"], name=c["name"], levels=count, status=label,
                                         committed=len(previous["levels"]) if previous else 0))
        for c in known.values():
            result["worlds"].append(dict(id=c["id"], name=c["name"], levels=0, status="Will unpublish", committed=len(c["levels"])))
        if record and not result.get("review_stale", True) and not record.get("rollback"):
            reviewed = {w["id"]: w["status"] for w in record["diff"]["worlds"]}
            for w in result["worlds"]:
                if w["id"] in reviewed:
                    w["status"] = {"Unchanged": "Published (checkout)", "New": "Draft — in review", "Updated": "Update in review", "Unpublish": "Will unpublish"}[reviewed[w["id"]]]
        return result
