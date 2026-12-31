extends RefCounted
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const CONFIG = preload("res://resources/game_config.tres")

# Canonical serialized level contents (not category/path) plus effective
# difficulty. Formatting-only changes and category moves do not invalidate it.
static func fingerprint(level: Dictionary) -> String:
	var rules: Dictionary = DIFFICULTY.resolve(level, int(CONFIG.hints_per_level))
	rules.erase("label")
	return JSON.stringify([level, rules], "", true, true).sha256_text()

static func number(value: Variant, low: float, high: float, whole: bool = false) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= low and float(value) <= high and (not whole or floor(float(value)) == float(value))

static func ids(value: Variant) -> bool:
	if not value is Array:
		return false
	var seen := {}
	for id in value:
		if not id is String or id.is_empty() or seen.has(id):
			return false
		seen[id] = true
	return true

static func normalize(value: Variant) -> Dictionary:
	var result := {}
	if not value is Dictionary:
		return result
	for id in value:
		if not id is String or id.is_empty():
			continue
		var row: Variant = value[id]
		if not row is Dictionary:
			continue
		var signature: Variant = row.get("fingerprint")
		if not signature is String or signature.length() != 64 or not signature.is_valid_hex_number(false):
			continue
		var found: Variant = row.get("found")
		var hinted: Variant = row.get("hinted", [])
		if not ids(found) or not ids(hinted) or not number(row.get("hints_used"), 0, 20, true):
			continue
		if hinted.size() > int(row["hints_used"]):
			continue
		if not number(row.get("elapsed"), 0, 1.0e12) or not number(row.get("zoom"), 1, 5):
			continue
		var center: Variant = row.get("center")
		if not center is Array or center.size() != 2 or not number(center[0], 0, 1) or not number(center[1], 0, 1):
			continue
		if not number(row.get("updated"), 0, 1.0e15):
			continue
		result[id] = {"fingerprint": signature, "found": found.duplicate(), "hinted": hinted.duplicate(),
			"hints_used": int(row["hints_used"]), "elapsed": float(row["elapsed"]), "zoom": float(row["zoom"]),
			"center": [float(center[0]), float(center[1])], "updated": float(row["updated"])}
	return result

static func matching(sessions: Dictionary, level: Dictionary) -> Dictionary:
	var id := str(level.get("id", ""))
	var row: Dictionary = normalize({id: sessions.get(id)}).get(id, {})
	if row.is_empty() or row["fingerprint"] != fingerprint(level):
		return {}
	var targets: Variant = level.get("targets")
	if not targets is Array or targets.is_empty() or row["found"].size() >= targets.size():
		return {}
	var allowed := {}
	for target in targets:
		if not target is Dictionary or not target.get("id") is String:
			return {}
		allowed[target["id"]] = true
	for target_id in row["found"] + row["hinted"]:
		if not allowed.has(target_id):
			return {}
	var rules: Dictionary = DIFFICULTY.resolve(level, int(CONFIG.hints_per_level))
	if row["hints_used"] > rules["hints"]:
		return {}
	return row
