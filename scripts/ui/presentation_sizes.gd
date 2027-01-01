extends RefCounted
## Logical pixels at the existing 1080-wide portrait design resolution.
const IDS = ["small", "medium", "large"]

static func profile(id: String, large_icon: int = 152, large_font: int = 30) -> Dictionary:
	match id:
		"small":
			return {"icon": 116, "clue_font": 26, "title": 32, "subtitle": 24, "progress": 26, "status": 26, "back": 30}
		"large":
			return {"icon": maxi(152, clampi(large_icon, 120, 200)), "clue_font": maxi(36, clampi(large_font, 24, 40)), "title": 42, "subtitle": 32, "progress": 34, "status": 34, "back": 36}
		_:
			return {"icon": 136, "clue_font": 30, "title": 37, "subtitle": 28, "progress": 30, "status": 30, "back": 32}
