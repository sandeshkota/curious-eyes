extends SceneTree

const REPLAY = preload("res://scripts/core/replay_layout.gd")
const VALIDATOR = preload("res://scripts/core/level_validator.gd")
const CODEC = preload("res://scripts/core/session_codec.gd")
const DIFFICULTY = preload("res://resources/difficulty_profiles.tres")
const CONFIG = preload("res://resources/game_config.tres")
const PROGRESS_PATH = "user://test_step73_progress.json"
const SETTINGS_PATH = "user://test_step73_settings.cfg"
var passed := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, title: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", title)
	else:
		failed += 1
		print("FAIL: ", title)

func fixture(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _run() -> void:
	await process_frame
	var data := fixture("res://tools/level_editor/examples/randomized_garden.json")
	var garden := fixture("res://levels/level_001.json")
	data["id"] = garden["id"]
	data["level_number"] = garden["level_number"]
	check(VALIDATOR.validate_level(data).is_empty(), "Randomized demo valid")
	check(REPLAY.generate(garden, 1).is_empty() and REPLAY.materialize(garden, {}) == garden, "Legacy levels keep authored scene")
	var first := REPLAY.generate(data, 73)
	check(first.size() == 3 and REPLAY.valid_layout(data, first), "Choose three safe objects from four")
	check(first == REPLAY.generate(data, 73), "Seed repeatable")
	var second := REPLAY.generate(data, 73, first)
	check(second != first and REPLAY.valid_layout(data, second), "Avoid repeating previous layout")
	var all_safe := true
	var seen := {}
	for i in 40:
		var layout := REPLAY.generate(data, i)
		all_safe = all_safe and REPLAY.valid_layout(data, layout)
		seen[JSON.stringify(layout, "", true)] = true
	check(all_safe and seen.size() > 1, "Forty randomized arrangements safe and varied")
	var runtime := REPLAY.materialize(data, first)
	check(runtime["targets"].size() == 3 and data["targets"].size() == 4, "Source pool unchanged")
	var transforms := true
	for t in runtime["targets"]:
		var original: Dictionary = {}
		for source in data["targets"]:
			if source["id"] == t["id"]:
				original = source
		var p := REPLAY.slot(original, first[t["id"]])
		transforms = transforms and t["position"] == p["position"] and t["_placement_scale"] == p.get("scale", 1) and t["_placement_rotation"] == p.get("rotation_degrees", 0)
	check(transforms, "Placement size and angle materialized")
	for bad in [0, 5, 1.5, "3"]:
		var broken := data.duplicate(true)
		broken["randomization"]["target_count"] = bad
		check(not VALIDATOR.validate_level(broken).is_empty(), "Invalid pool count rejected")
	var bad_pos := data.duplicate(true)
	bad_pos["targets"][0]["placements"][0]["position"] = {"x": 0, "y": 0}
	check(not VALIDATOR.validate_level(bad_pos).is_empty(), "Off-scene placement rejected")
	var bad_scale := data.duplicate(true)
	bad_scale["targets"][0]["placements"][0]["scale"] = 0
	check(not VALIDATOR.validate_level(bad_scale).is_empty(), "Zero size rejected")
	var bad_rotation := data.duplicate(true)
	bad_rotation["targets"][0]["placements"][0]["rotation_degrees"] = 181
	check(not VALIDATOR.validate_level(bad_rotation).is_empty(), "Invalid rotation rejected")
	var impossible := data.duplicate(true)
	for t in impossible["targets"]:
		t["position"] = {"x": 0.5, "y": 0.5}
		t.erase("placements")
	check(not VALIDATOR.validate_level(impossible).is_empty(), "Impossible overlapping layout rejected")
	var one := garden.duplicate(true)
	one["randomization"] = {"enabled": true}
	var only := REPLAY.generate(one, 1)
	check(only.size() == 4 and REPLAY.generate(one, 2, only) == only, "Single possible layout remains playable")
	var config := garden.duplicate(true)
	config["hint_limit"] = 7
	config["touch_target"] = 80
	check(DIFFICULTY.resolve(config, 3, 48, 24, "original").hints == 7, "Original mode retains overrides")
	check(DIFFICULTY.resolve(config, 3, 48, 24, "expert").hints == 1 and DIFFICULTY.resolve(config, 3, 48, 24, "expert").touch_target == 40, "Expert overrides authored hints and touch")
	var old_rules: Dictionary = DIFFICULTY.resolve(garden, int(CONFIG.hints_per_level))
	old_rules.erase("label")
	check(CODEC.fingerprint(garden) == JSON.stringify([garden, old_rules], "", true, true).sha256_text(), "Legacy fingerprint unchanged")
	var id: String = runtime["targets"][0]["id"]
	var row := {"mode": "expert", "layout": first, "fingerprint": CODEC.fingerprint(data, "expert"), "found": [id], "hinted": [], "hints_used": 0, "elapsed": 20, "zoom": 1, "center": [0.5, 0.5], "updated": 1}
	var normalized := CODEC.matching({data["id"]: row}, data)
	check(not normalized.is_empty() and normalized["layout"] == first, "Exact arrangement saved in session")
	var save: Node = root.get_node("SaveManager")
	save.save_path = PROGRESS_PATH
	for suffix in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(PROGRESS_PATH + suffix)
	check(save.save_progress([], [], [], {data["id"]: row}), "Write randomized session to disk")
	var disk: Dictionary = save.load_progress()
	var disk_row := CODEC.matching(disk["unfinished"], data)
	check(not disk_row.is_empty() and disk_row["layout"] == first and disk_row["mode"] == "expert", "Read layout and difficulty through real save codec")
	var corrupt := row.duplicate(true)
	corrupt["layout"][id] = 99
	check(CODEC.matching({data["id"]: corrupt}, data).is_empty(), "Invalid saved slot rejected")
	var absent := ""
	for t in data["targets"]:
		if not first.has(t["id"]):
			absent = t["id"]
	corrupt = row.duplicate(true)
	corrupt["found"] = [absent]
	check(CODEC.matching({data["id"]: corrupt}, data).is_empty(), "Discovery outside chosen pool rejected")
	corrupt = row.duplicate(true)
	corrupt["mode"] = "relaxed"
	check(CODEC.matching({data["id"]: corrupt}, data).is_empty(), "Tampered mode invalidates signature")
	var settings: Node = root.get_node("SettingsManager")
	settings.save_path = SETTINGS_PATH
	DirAccess.remove_absolute(SETTINGS_PATH)
	settings.reload_settings()
	check(settings.difficulty_mode == "original", "Default difficulty is original")
	check(settings.set_difficulty("expert"), "Expert preference saved")
	settings.reload_settings()
	check(settings.difficulty_mode == "expert", "Difficulty preference reloads")
	check(not settings.set_difficulty("bogus") and settings.difficulty_mode == "expert", "Invalid preference refused")
	var levels: Node = root.get_node("LevelManager")
	var nav: Node = root.get_node("NavigationManager")
	var progress: Node = root.get_node("ProgressManager")
	check(levels.select_level("everyday_world", "level_001"), "Select Garden for gameplay")
	check(nav.navigate_to_root(nav.SCREEN_GAME), "Open game")
	var deadline := Time.get_ticks_msec() + 5000
	while (nav.is_navigating() or current_scene == null or nav.get_current_screen_id() != nav.SCREEN_GAME) and Time.get_ticks_msec() < deadline:
		await process_frame
		await create_timer(0.02).timeout
	if current_scene == null or nav.get_current_screen_id() != nav.SCREEN_GAME:
		check(false, "Game opened")
		_finish()
		return
	var game = current_scene
	check(game._apply_validated_level(data), "Load randomized game")
	check(game.total_targets == 3 and game.target_objects.size() == 3 and game.session_mode == "expert" and game.hint_controller.hint_limit == 1, "Gameplay applies selection and global difficulty")
	var active_layout: Dictionary = game.session_layout.duplicate()
	var object_id: String = game.target_objects.keys()[0]
	game.target_objects[object_id].find_object()
	check(game._checkpoint_session(true), "Checkpoint randomized gameplay")
	var saved: Dictionary = progress.session_for(data)
	check(not saved.is_empty() and saved.get("layout") == active_layout and saved.get("found") == [object_id], "Checkpoint exact arrangement and discovery")
	check(settings.set_difficulty("relaxed"), "Change global preference")
	check(game.session_mode == "expert" and game.hint_controller.hint_limit == 1, "Active game's difficulty does not change")
	check(game._apply_validated_level(data, saved), "Reopen exact saved layout")
	game._restore_saved_session(saved)
	check(game.session_layout == active_layout and game.session_mode == "expert" and game.found_objects.has(object_id), "Resume preserves layout, mode and found object")
	var same_transforms := true
	for t in game.current_level["targets"]:
		var object: Node2D = game.target_objects[t["id"]]
		# Found objects may have disappeared, but retain their original transform.
		same_transforms = same_transforms and is_equal_approx(object.rotation_degrees, float(t["_placement_rotation"])) and object.position.is_equal_approx(Vector2(t["position"]["x"], t["position"]["y"]) * game.scene_size)
	check(same_transforms, "Runtime positions and angles match saved slots")
	check(game._apply_validated_level(data) and game.session_mode == "relaxed" and game.hint_controller.hint_limit == 5 and game.session_layout != active_layout, "Fresh game uses new preference and different layout")
	check(settings.reset_defaults() and settings.difficulty_mode == "original", "Restore defaults resets difficulty")
	_finish()

func _finish() -> void:
	DirAccess.remove_absolute(SETTINGS_PATH)
	DirAccess.remove_absolute(SETTINGS_PATH + ".tmp")
	for suffix in ["", ".tmp", ".bak"]:
		DirAccess.remove_absolute(PROGRESS_PATH + suffix)
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	quit(0 if failed == 0 else 1)
