extends RefCounted

const RELEASE = preload("res://scripts/core/release_info.gd")
const CONFIG = preload("res://resources/game_config.tres")


static func version_text() -> String:
	var version := RELEASE.installed_version().strip_edges()
	if version.is_empty():
		version = str(CONFIG.get("about_version_fallback")).strip_edges()
	return "Version " + version if not version.is_empty() else "Development build"


static func team_name() -> String:
	var team := str(CONFIG.get("about_team_name")).strip_edges()
	return team if not team.is_empty() and team != "Curious Eyes Team" else "Sandesh Kota"
