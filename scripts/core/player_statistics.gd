extends RefCounted
## Versioned, bounded local counters and comparable personal records.
## Only resolved attempts are added. No checkpoint or navigation counts twice.
const CONFIG = preload("res://resources/statistics_config.tres")
const CODEC = preload("res://scripts/core/session_codec.gd")
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const MODES = preload("res://resources/gameplay_modes.tres")
const MAX_COUNT = 1000000000
const MAX_TIME = 1.0e12
const FIELDS = ["wins", "failures", "found", "misses", "hints", "perfect"]
const RECORD_FIELDS = ["best_misses", "best_hints", "wins", "perfect"]

static func empty_totals() -> Dictionary:
	return {"wins": 0, "failures": 0, "found": 0, "misses": 0, "hints": 0, "perfect": 0, "search_seconds": 0.0}

static func empty() -> Dictionary:
	return {"version": 1, "modes": {}, "records": {}}

static func valid_mode(mode: Variant) -> bool:
	return MODES.valid_mode(mode) or (mode is String and mode == "daily")

static func _string(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

static func _metadata(row: Dictionary) -> bool:
	return valid_mode(row.get("mode")) and _string(row.get("level_id"), 256) and _string(row.get("name"), 256) and _string(row.get("difficulty"), 100) and DAILY.valid_signature(row.get("signature")) and CODEC.number(row.get("targets"), 1, 100, true) and (DAILY.valid_day(row.get("day")) if row.get("mode") == "daily" else row.get("day") is String and row["day"].is_empty())

static func record_key(row: Dictionary) -> String:
	return JSON.stringify([row["mode"], row["level_id"], row["difficulty"], row["signature"], int(row["targets"]), row["day"]]).sha256_text()

static func _copy_metadata(row: Dictionary) -> Dictionary:
	return {"mode": row["mode"], "level_id": row["level_id"], "name": row["name"], "difficulty": row["difficulty"], "signature": row["signature"], "targets": int(row["targets"]), "day": row["day"]}

static func _totals(row: Variant) -> Dictionary:
	if not row is Dictionary:
		return {}
	var result := empty_totals()
	for field in FIELDS:
		if not CODEC.number(row.get(field), 0, MAX_COUNT, true):
			return {}
		result[field] = int(row[field])
	if result["perfect"] > result["wins"] or not CODEC.number(row.get("search_seconds"), 0, MAX_TIME):
		return {}
	result["search_seconds"] = float(row["search_seconds"])
	return result

static func normalize(value: Variant) -> Dictionary:
	var result := empty()
	if not value is Dictionary or not CODEC.number(value.get("version"), 1, 1, true):
		return result
	var modes: Variant = value.get("modes")
	if modes is Dictionary:
		for mode in modes:
			if not valid_mode(mode):
				continue
			var row := _totals(modes[mode])
			if not row.is_empty():
				result["modes"][mode] = row
	var records: Variant = value.get("records")
	if records is Dictionary:
		for key in records:
			var row: Variant = records[key]
			if not key is String or not row is Dictionary or not _metadata(row) or key != record_key(row):
				continue
			var valid := CODEC.number(row.get("best_elapsed"), 0, MAX_TIME) and CODEC.number(row.get("updated"), 0, 1.0e15, true)
			for field in RECORD_FIELDS:
				valid = valid and CODEC.number(row.get(field), 0, MAX_COUNT, true)
			if not valid or row["wins"] < 1 or row["perfect"] > row["wins"] or row["best_hints"] > 20:
				continue
			var clean := _copy_metadata(row)
			for field in RECORD_FIELDS:
				clean[field] = int(row[field])
			clean["best_elapsed"] = float(row["best_elapsed"])
			clean["updated"] = int(row["updated"])
			result["records"][key] = clean
	_prune(result["records"])
	return result

static func _prune(records: Dictionary) -> void:
	var limit := clampi(CONFIG.get("max_records"), 1, 2000)
	if records.size() <= limit:
		return
	var keys := records.keys()
	keys.sort_custom(func(a, b):
		var ta: float = records[a]["updated"]
		var tb: float = records[b]["updated"]
		return ta < tb if ta != tb else str(a) < str(b))
	for key in keys.slice(0, keys.size() - limit):
		records.erase(key)

static func valid_attempt(row: Dictionary, won: bool) -> bool:
	if not _metadata(row) or not CODEC.number(row.get("found"), 0, row["targets"], true):
		return false
	if (row["found"] == row["targets"]) != won:
		return false
	return CODEC.number(row.get("elapsed"), 0, MAX_TIME) and CODEC.number(row.get("search_seconds"), 0, row["elapsed"]) and CODEC.number(row.get("misses"), 0, MAX_COUNT, true) and CODEC.number(row.get("hints"), 0, 20, true)

# The caller owns the snapshot and commits it alongside rewards/session removal.
static func add_attempt(data: Dictionary, row: Dictionary, won: bool) -> Dictionary:
	if not CONFIG.get("enabled") or not valid_attempt(row, won):
		return {}
	var mode: String = row["mode"]
	var totals: Dictionary = data["modes"].get(mode, empty_totals())
	var perfect: bool = won and row["misses"] == 0 and row["hints"] == 0
	var outcome := "wins" if won else "failures"
	totals[outcome] = mini(MAX_COUNT, int(totals[outcome]) + 1)
	for field in ["found", "misses", "hints"]:
		totals[field] = mini(MAX_COUNT, int(totals[field]) + int(row[field]))
	totals["perfect"] = mini(MAX_COUNT, int(totals["perfect"]) + int(perfect))
	totals["search_seconds"] = minf(MAX_TIME, float(totals["search_seconds"]) + float(row["search_seconds"]))
	data["modes"][mode] = totals
	var result := {"recorded": true, "personal_best": false, "first_record": false}
	if not won or not CONFIG.get("records_enabled"):
		return result
	var key := record_key(row)
	var old: Dictionary = data["records"].get(key, {})
	var record := _copy_metadata(row)
	record["wins"] = mini(MAX_COUNT, int(old.get("wins", 0)) + 1)
	record["perfect"] = mini(MAX_COUNT, int(old.get("perfect", 0)) + int(perfect))
	record["best_elapsed"] = minf(float(row["elapsed"]), float(old.get("best_elapsed", row["elapsed"])))
	record["best_misses"] = mini(int(row["misses"]), int(old.get("best_misses", row["misses"])))
	record["best_hints"] = mini(int(row["hints"]), int(old.get("best_hints", row["hints"])))
	record["updated"] = floori(Time.get_unix_time_from_system() * 1000.0)
	result["first_record"] = old.is_empty()
	result["personal_best"] = not old.is_empty() and (record["best_elapsed"] < old["best_elapsed"] or record["best_misses"] < old["best_misses"] or record["best_hints"] < old["best_hints"])
	data["records"][key] = record
	_prune(data["records"])
	return result

static func totals(data: Dictionary, mode: String = "") -> Dictionary:
	var result := empty_totals()
	for id in data["modes"]:
		if not mode.is_empty() and id != mode:
			continue
		for field in result:
			result[field] += data["modes"][id][field]
	return result

static func accuracy_text(row: Dictionary) -> String:
	var taps: int = row["found"] + row["misses"]
	return "%.1f%%" % (100.0 * float(row["found"]) / float(taps)) if taps > 0 else "—"

static func mode_label(mode: String) -> String:
	return "Daily Challenge" if mode == "daily" else str(MODES.rules(mode)["label"])

static func duration_text(seconds: float) -> String:
	var whole := maxi(0, floori(seconds))
	if whole >= 3600:
		return "%dh %02dm" % [floori(whole / 3600.0), floori(whole / 60.0) % 60]
	return "%dm %02ds" % [floori(whole / 60.0), whole % 60]
