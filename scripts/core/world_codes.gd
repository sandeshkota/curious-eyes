extends RefCounted
## Offline content unlocks, not authentication. No plaintext codes in the registry.
static func normalize(code: String) -> String:
	var result := code.strip_edges()
	if result.length() < 4 or result.length() > 64:
		return ""
	for character in result:
		if not character in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_":
			return ""
	return result.to_upper()

static func valid_digest(value: Variant) -> bool:
	if not value is String or value.length() != 64:
		return false
	for character in value:
		if not character in "0123456789abcdef":
			return false
	return true

static func code_digest(code: String) -> String:
	var clean := normalize(code)
	return "" if clean.is_empty() else clean.sha256_text()
