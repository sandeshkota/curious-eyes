#!/usr/bin/env python3
"""Permanent public aliases for Curious Eyes categories (not access codes)."""
import argparse
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from asset_pipeline import atomic_write

ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
ROOT = Path(__file__).resolve().parents[1]

def valid(value):
    return isinstance(value, str) and len(value) == 6 and all(c in ALPHABET for c in value)

def normalize(value):
    return value.strip().upper().replace("-", "") if isinstance(value, str) else ""

def candidate(category_id, probe=0):
    raw = hashlib.sha256(f"curious-eyes-world-v1:{category_id}:{probe}".encode()).digest()
    n = int.from_bytes(raw[:4], "little") & 0x3fffffff
    return "".join(ALPHABET[(n >> shift) & 31] for shift in (25, 20, 15, 10, 5, 0))

def assignments(categories, reserved=()):
    """Reserve explicit aliases first, assign missing aliases in stable ID order."""
    used = set(reserved)
    if len(used) != len(reserved) or any(not valid(v) for v in used):
        raise ValueError("Invalid retired public World ID.")
    result = {}
    seen = set()
    for category in categories:
        cid = category["id"]
        if cid in seen:
            raise ValueError("Duplicate world ID: " + cid)
        seen.add(cid)
        if "share_id" in category:
            alias = category["share_id"]
            if not valid(alias) or alias in used:
                raise ValueError("Invalid or duplicate public World ID: " + str(alias))
            result[cid] = alias
            used.add(alias)
    for category in sorted(categories, key=lambda c: c["id"]):
        cid = category["id"]
        if cid in result:
            continue
        for probe in range(100000):
            alias = candidate(cid, probe)
            if alias not in used:
                result[cid] = alias
                used.add(alias)
                break
        else:
            raise ValueError("Unable to assign a unique World ID.")
    return result

def assign_missing(registry):
    values = assignments(registry["categories"], registry.get("retired_world_share_ids", []))
    count = 0
    for category in registry["categories"]:
        if "share_id" not in category:
            category["share_id"] = values[category["id"]]
            count += 1
    return count

def migrate(root=ROOT):
    path = Path(root) / "levels/level_registry.json"
    original = path.read_bytes()
    registry = json.loads(original)
    count = assign_missing(registry)
    if not count:
        return 0
    backup = Path(root) / ".godot/level_editor/backups" / ("world_ids_" + datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f") + ".json")
    atomic_write(backup, original)
    if path.read_bytes() != original:
        raise ValueError("Registry changed during migration; retry.")
    atomic_write(path, (json.dumps(registry, ensure_ascii=False, indent=2) + "\n").encode())
    return count

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    print(f"Assigned permanent World IDs to {migrate()} existing world(s).")
