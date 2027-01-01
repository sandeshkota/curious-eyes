extends RefCounted
## Pure date, selection, and save validation helpers. Date is the device's
## local calendar day; calendar math deliberately ignores DST/time zones.
const CONFIG = preload("res://resources/daily_challenge_config.tres")
const GAME_CONFIG = preload("res://resources/game_config.tres")
const REPLAY = preload("res://scripts/core/replay_layout.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const CODEC = preload("res://scripts/core/session_codec.gd")

static func today() -> String:
	return Time.get_date_string_from_system()

static func valid_day(value: Variant) -> bool:
	if not value is String or value.length() != 10 or value[4] != "-" or value[7] != "-":
		return false
	var parts: PackedStringArray = value.split("-")
	if parts.size() != 3 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		return false
	var y := int(parts[0])
	var m := int(parts[1])
	var d := int(parts[2])
	if y < 1970 or y > 9999 or m < 1 or m > 12 or d < 1:
		return false
	var days := [31, 28 + int(y % 4 == 0 and (y % 100 != 0 or y % 400 == 0)), 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	return d <= days[m - 1] and value == "%04d-%02d-%02d" % [y, m, d]

static func day_index(day: String) -> int:
	return floori(Time.get_unix_time_from_datetime_string(day + "T00:00:00") / 86400.0) if valid_day(day) else -1

static func seed_for(value: String) -> int:
	return value.sha256_text().substr(0, 8).hex_to_int()

static func eligible_entries(categories: Array, config: Resource = CONFIG) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for category in categories:
		var id := str(category.get("id", ""))
		# Code-gated worlds are never included, even after local redemption.
		if not category.get("enabled", true) or category.get("daily_challenge_enabled", true) != true or not str(category.get("unlock_code_hash", "")).is_empty() or id == "bin":
			continue
		if not config.eligible_categories.is_empty() and not id in config.eligible_categories:
			continue
		for entry in category.get("levels", []):
			if entry.get("enabled", true) and entry.get("daily_challenge_enabled", true) == true:
				result.append({"category_id": id, "level_id": str(entry["id"]), "path": str(entry["path"])})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["level_id"] < b["level_id"])
	return result

static func build(day: String, entry: Dictionary, source: Dictionary, config: Resource = CONFIG) -> Dictionary:
	if not valid_day(day) or source.is_empty() or not VALIDATOR.validate_level(source, str(entry["level_id"])).is_empty():
		return {}
	if not source.get("background") is String or str(source["background"]).is_empty():
		return {}
	var level := source.duplicate(true)
	var count := mini(REPLAY.count(level), 100)
	if count < clampi(config.minimum_targets, 1, 100):
		return {}
	var cap := clampi(config.target_count, 0, 100)
	if cap > 0:
		count = mini(count, cap)
	if count < clampi(config.minimum_targets, 1, 100):
		return {}
	var seed := seed_for("ce-daily-v1|%s|%d|%s" % [day, config.revision, entry["level_id"]])
	if REPLAY.enabled(level):
		level["randomization"]["target_count"] = count
		var layout := REPLAY.generate(level, seed)
		if not REPLAY.valid_layout(level, layout):
			return {}
		level = REPLAY.materialize(level, layout)
	else:
		# Deterministically choose a subset, but retain authored target order.
		var indices: Array = range(level["targets"].size())
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		REPLAY._shuffle(indices, rng)
		indices = indices.slice(0, count)
		indices.sort()
		var selected: Array = []
		for i in indices:
			selected.append(level["targets"][i])
		level["targets"] = selected
	# Materialized placement scale/rotation fields are consumed by the existing
	# target loader. Do not invoke ordinary replay randomization a second time.
	level.erase("randomization")
	var rules: Dictionary = DIFFICULTY.resolve(level, int(GAME_CONFIG.hints_per_level), 48.0, 24.0, str(config.difficulty))
	level["touch_target"] = rules["touch_target"]
	level["touch_padding"] = rules["touch_padding"]
	level["hint_limit"] = clampi(config.hint_limit, 0, 20) if GAME_CONFIG.hints_enabled else 0
	var signature := JSON.stringify([day, config.revision, level], "", true, true).sha256_text()
	return {"day": day, "category_id": entry["category_id"], "level_id": entry["level_id"], "name": level["name"], "targets": count, "signature": signature, "level": level}

static func choose(day: String, categories: Array, pinned: Dictionary = {}, config: Resource = CONFIG) -> Dictionary:
	if not config.enabled or not valid_day(day):
		return {}
	var entries := eligible_entries(categories, config)
	if entries.is_empty():
		return {}
	var start := (day_index(day) + seed_for("ce-daily-pick-v1|%d" % config.revision)) % entries.size()
	for i in entries.size():
		var entry := entries[(start + i) % entries.size()]
		if not pinned.is_empty() and entry["level_id"] != pinned.get("level_id"):
			continue
		if not FileAccess.file_exists(entry["path"]):
			continue
		var source: Variant = JSON.parse_string(FileAccess.get_file_as_string(entry["path"]))
		if not source is Dictionary:
			continue
		var context := build(day, entry, source, config)
		if not context.is_empty() and (pinned.is_empty() or context["signature"] == pinned.get("signature")):
			return context
	return {}

static func valid_signature(value: Variant) -> bool:
	return value is String and value.length() == 64 and value.is_valid_hex_number(false)

static func _meta(value: Variant) -> Dictionary:
	if not value is Dictionary or not valid_day(value.get("day")) or not valid_signature(value.get("signature")):
		return {}
	for key in ["category_id", "level_id", "name"]:
		if not value.get(key) is String or value[key].is_empty() or value[key].length() > 1000:
			return {}
	if not CODEC.number(value.get("targets"), 1, 100, true):
		return {}
	return {"day": value["day"], "category_id": value["category_id"], "level_id": value["level_id"], "name": value["name"], "signature": value["signature"], "targets": int(value["targets"])}

static func normalize(value: Variant) -> Dictionary:
	var result := {"active": {}, "history": {}, "badges": []}
	if not value is Dictionary:
		return result
	var history: Variant = value.get("history", {})
	if history is Dictionary:
		for day in history:
			var raw: Variant = history[day]
			var row := _meta(raw)
			if row.is_empty() or row["day"] != day:
				continue
			if not CODEC.number(raw.get("elapsed"), 0, 1.0e12) or not CODEC.number(raw.get("misses"), 0, 1000000000, true) or not CODEC.number(raw.get("hints"), 0, 20, true):
				continue
			row.merge({"elapsed": float(raw["elapsed"]), "misses": int(raw["misses"]), "hints": int(raw["hints"])})
			result["history"][day] = row
	var active_raw: Variant = value.get("active", {})
	var active := _meta(active_raw)
	if not active.is_empty() and not result["history"].has(active["day"]):
		var id: String = active["level_id"]
		active["session"] = CODEC.normalize({id: active_raw.get("session")}).get(id, {})
		result["active"] = active
	if value.get("badges") is Array:
		for id in value["badges"]:
			if id is String and not id.is_empty() and not id in result["badges"]:
				result["badges"].append(id)
	return result

static func metadata(context: Dictionary) -> Dictionary:
	return _meta(context)

static func matching_session(context: Dictionary, row: Dictionary) -> Dictionary:
	if context.is_empty():
		return {}
	var id: String = context["level_id"]
	var checked: Dictionary = CODEC.normalize({id: row}).get(id, {})
	if checked.is_empty() or checked["fingerprint"] != context["signature"] or checked["mode"] != "original" or checked["gameplay_mode"] != "classic" or not checked["layout"].is_empty() or checked["memory_remaining"] != 0:
		return {}
	var level: Dictionary = context["level"]
	if checked["found"].size() >= level["targets"].size() or checked["hints_used"] > level["hint_limit"]:
		return {}
	var ids: Array = level["targets"].map(func(t): return t["id"])
	for target in checked["found"] + checked["hinted"]:
		if not target in ids:
			return {}
	return checked

static func statistics(history: Dictionary, day: String) -> Dictionary:
	var days: Array[int] = []
	var today_index := day_index(day)
	for date in history:
		var index := day_index(str(date))
		if index >= 0 and index <= today_index:
			days.append(index)
	days.sort()
	var current := 0
	var best := 0
	var previous := -2
	for index in days:
		current = current + 1 if index == previous + 1 else 1
		best = maxi(best, current)
		previous = index
	if previous != today_index and previous != today_index - 1:
		current = 0
	return {"days": days.size(), "streak": current, "best_streak": best}

static func badge_rows(data: Dictionary, day: String, config: Resource = CONFIG) -> Array[Dictionary]:
	var stats := statistics(data.get("history", {}), day)
	var rows: Array[Dictionary] = []
	var seen := {}
	for definition in config.achievements:
		var id: Variant = definition.get("id")
		var metric: Variant = definition.get("metric")
		var goal: Variant = definition.get("goal")
		if not id is String or id.is_empty() or seen.has(id) or not metric in ["days", "streak"] or not CODEC.number(goal, 1, 100000, true):
			continue
		seen[id] = true
		var progress: int = stats["days"] if metric == "days" else stats["best_streak"]
		var earned: bool = id in data.get("badges", [])
		rows.append({"id": id, "title": str(definition.get("title", id)), "goal": int(goal), "progress": int(goal) if earned else mini(progress, int(goal)), "earned": earned, "metric": metric})
	return rows
