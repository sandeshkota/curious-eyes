extends RefCounted
## Public aliases identify worlds; they are never used to authorize access.
const ALPHABET := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"

static func valid(value: Variant) -> bool:
	if not value is String or value.length() != 6:
		return false
	for c in value:
		if not ALPHABET.contains(c):
			return false
	return true

static func normalize(value: String) -> String:
	return value.strip_edges().to_upper().replace("-", "").replace(" ", "")

static func formatted(value: String) -> String:
	return value.substr(0, 3) + "-" + value.substr(3, 3) if valid(value) else ""

static func candidate(category_id: String, probe: int = 0) -> String:
	var raw := ("curious-eyes-world-v1:%s:%d" % [category_id, probe]).sha256_buffer()
	var number := raw.decode_u32(0) & 0x3fffffff
	var result := ""
	for shift in [25, 20, 15, 10, 5, 0]:
		result += ALPHABET[(number >> shift) & 31]
	return result

static func assign_missing(categories: Array, reserved: Dictionary = {}) -> void:
	var used := reserved.duplicate()
	for category in categories:
		var code: Variant = category.get("share_id")
		if valid(code):
			used[code] = true
	var sorted := categories.duplicate()
	sorted.sort_custom(func(a, b): return str(a["id"]) < str(b["id"]))
	for category in sorted:
		if valid(category.get("share_id")):
			continue
		for probe in 100000:
			var code := candidate(str(category["id"]), probe)
			if not used.has(code):
				category["share_id"] = code
				used[code] = true
				break
