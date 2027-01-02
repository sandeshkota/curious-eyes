extends RefCounted
const ROOT := "user://downloaded_content"
const MAX_IMAGE_EDGE := 4096
const MAX_IMAGE_PIXELS := 8388608

static func ident(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 100:
		return false
	for c in value:
		if c not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-":
			return false
	return true

static func digest(value: Variant) -> bool:
	if not value is String or value.length() != 64:
		return false
	for character in value:
		if character not in "0123456789abcdef":
			return false
	return true

static func whole(value: Variant, lo: int, hi: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value == floor(float(value)) and value >= lo and value <= hi

static func short_text(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

static func asset_name(name: Variant) -> bool:
	return name is String and name.begins_with("assets/") and name.ends_with(".png") and name.length() == 75 and digest(name.trim_prefix("assets/").trim_suffix(".png"))

static func managed(path: String) -> bool:
	if not path.begins_with(ROOT + "/"):
		return false
	var parts := path.trim_prefix(ROOT + "/").split("/")
	return parts.size() == 4 and ident(parts[0]) and digest(parts[1]) and asset_name(parts[2] + "/" + parts[3])

static func png_ok(bytes: PackedByteArray, max_edge: int = MAX_IMAGE_EDGE, max_pixels: int = MAX_IMAGE_PIXELS) -> bool:
	if bytes.size() < 33 or bytes.slice(0, 8).hex_encode() != "89504e470d0a1a0a" or bytes.slice(12, 16).get_string_from_ascii() != "IHDR":
		return false
	var w := 0
	var h := 0
	for i in range(16, 20):
		w = (w << 8) | bytes[i]
		h = (h << 8) | bytes[i + 4]
	return w > 0 and h > 0 and w <= max_edge and h <= max_edge and w * h <= max_pixels

