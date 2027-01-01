extends SceneTree

const TEXTURES = preload("res://scripts/core/texture_service.gd")
const CONFIG = preload("res://resources/performance_config.tres")
const METRICS = preload("res://scripts/core/performance_metrics.gd")
const SCHEDULER = preload("res://scripts/ui/preview_scheduler.gd")
const GARDEN = "res://assets/backgrounds/garden_001.png"
const LEVEL = "res://levels/level_001.json"
var passed := 0
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, description: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", description)
	else:
		failed += 1
		print("FAIL: ", description)

func settle() -> void:
	for i in 8:
		await process_frame

func _run() -> void:
	await process_frame
	TEXTURES.clear_previews()
	METRICS.reset()
	check(TEXTURES.preview_path(GARDEN, 384) == "res://assets/previews/backgrounds/garden_001.png.384.webp", "Nested prepared thumbnail path is deterministic")
	check(TEXTURES.preview_path("user://garden.png", 384).is_empty(), "Non-asset paths never escape prepared preview root")
	check(TEXTURES.preview("res://missing_performance.png") == null, "Missing original safely produces placeholder")
	var full := TEXTURES.full(GARDEN)
	var small := TEXTURES.preview(GARDEN, 384)
	check(full != null and small != null and maxi(small.get_width(), small.get_height()) <= 384, "Generated thumbnail is bounded")
	check(METRICS.snapshot().counts.get("generated_previews", 0) == 1, "Prepared thumbnail is selected instead of full source")
	check(full.get_width() > small.get_width(), "Gameplay source retains its full original dimensions")
	check(absf(full.get_size().aspect() - small.get_size().aspect()) < 0.02, "Preview aspect ratio preserved")
	check(TEXTURES.preview(GARDEN, 384) == small, "Second request returns cached texture")
	check(METRICS.snapshot().counts.get("preview_hits", 0) == 1, "Cache hit measured")
	var fallback := TEXTURES.preview(GARDEN, 256)
	check(fallback != null and maxi(fallback.get_width(), fallback.get_height()) <= 256, "Missing prepared size falls back to runtime downsample")
	check(METRICS.snapshot().counts.get("fallback_previews", 0) == 1, "Fallback measured")
	var entries: int = TEXTURES.CONFIG.get("preview_cache_entries")
	TEXTURES.CONFIG.set("preview_cache_entries", 2)
	TEXTURES.preview(GARDEN, 192)
	check(TEXTURES.stats().preview_entries == 2 and METRICS.snapshot().counts.get("preview_evictions", 0) >= 1, "LRU entry cap evicts oldest")
	TEXTURES.CONFIG.set("preview_cache_entries", entries)
	TEXTURES.clear_previews()
	check(TEXTURES.stats().preview_entries == 0 and TEXTURES.stats().preview_bytes == 0 and small.get_width() > 0, "Clearing cache drops cache references, not existing texture owners")
	var max_mb: int = TEXTURES.CONFIG.get("preview_cache_mb")
	TEXTURES.CONFIG.set("preview_cache_mb", 1)
	TEXTURES.preview(GARDEN, 800)
	TEXTURES.preview(GARDEN, 768)
	check(TEXTURES.stats().preview_bytes <= 1048576, "Cache respects estimated byte budget")
	TEXTURES.CONFIG.set("preview_cache_mb", max_mb)
	TEXTURES.clear_previews()
	TEXTURES.begin_level_batch()
	TEXTURES.begin_level_batch()
	var a := TEXTURES.full(GARDEN)
	var b := TEXTURES.full(GARDEN)
	check(a == b and TEXTURES.stats().batch_entries == 1, "Full texture shared during validation/render batch")
	TEXTURES.end_level_batch()
	check(TEXTURES.stats().batch_depth == 1 and TEXTURES.stats().batch_entries == 1, "Nested batch retains textures until outer completion")
	TEXTURES.end_level_batch()
	check(TEXTURES.stats().batch_entries == 0 and TEXTURES.stats().batch_depth == 0, "Full texture batch releases all references")
	# A wide/long list, with only a few children in view.
	var container := Control.new()
	root.add_child(container)
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(500, 250)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	container.add_child(scroll)
	var row := HBoxContainer.new()
	scroll.add_child(row)
	var queue := SCHEDULER.new()
	container.add_child(queue)
	var images: Array[TextureRect] = []
	for i in 20:
		var tile := Control.new()
		tile.custom_minimum_size = Vector2(216, 216)
		row.add_child(tile)
		var image := TextureRect.new()
		tile.add_child(image)
		images.append(image)
		queue.watch(tile, image, GARDEN)
	await settle()
	check(images[0].texture != null and images[19].texture == null, "Only visible/nearby previews initially receive textures")
	var loaded := 0
	for image in images:
		if image.texture != null:
			loaded += 1
	check(loaded > 0 and loaded < 6, "Long row does not retain offscreen textures")
	scroll.scroll_horizontal = 1700
	await settle()
	check(images[0].texture == null and images[8].texture != null, "Horizontal scrolling drops old images and loads new")
	scroll.scroll_horizontal = 0
	await settle()
	check(images[0].texture != null and images[8].texture == null, "Scrolling back restores previews")
	container.queue_free()
	await process_frame
	check(not is_instance_valid(queue), "Scheduler disposed with browser screen")
	var levels = root.get_node("LevelManager")
	var progress = root.get_node("ProgressManager")
	var matches := true
	for category in levels.get_categories(true):
		var id: String = category["id"]
		var map: Dictionary = progress.unlocked_levels(id)
		for entry in levels.get_levels(id, true):
			matches = matches and map.get(entry["id"]) == progress.is_unlocked(id, entry["id"])
	check(matches, "Bulk unlocked map matches original progression policy")
	var nav = root.get_node("NavigationManager")
	check(nav.navigate_to_root("game"), "Open game")
	await settle()
	var game = current_scene
	check(game != null and game.load_level(LEVEL, "level_001"), "Valid level loads with texture service")
	check(TEXTURES.stats().batch_entries == 0 and TEXTURES.stats().batch_depth == 0, "Gameplay success releases transient textures")
	var target = game.target_objects.get("apple_01")
	var tray_item = game.target_tray.items.get("apple_01")
	check(target.get_node("Sprite").texture == tray_item.object_icon.texture, "Target and tray share one original texture resource")
	check(not game.load_level("res://levels/missing_performance.json") and TEXTURES.stats().batch_depth == 0 and TEXTURES.stats().batch_entries == 0, "Failed load releases batch without destroying existing game")
	check(game.current_level.get("id") == "level_001" and game.target_objects.size() == 4, "Rollback keeps playable level")
	check(METRICS.snapshot().timings.has("level_load") and METRICS.snapshot().timings.has("level_load_failed"), "Load success and failure timings tracked")
	check(nav.navigate_to_root("settings"), "Open Settings diagnostics")
	await settle()
	var settings = current_scene
	check(settings.performance_button != null and not settings.performance_panel.visible and not settings.hidden_section.visible, "Diagnostics collapsed by default")
	root.get_node("SettingsManager").set_hidden_settings_unlocked(true)
	settings._set_group_expanded("hidden", true)
	settings.performance_button.pressed.emit()
	check(settings.performance_panel.visible and settings.performance_report.text.contains("Preview cache"), "Local report displays cache and device snapshot")
	settings.performance_cache_button.pressed.emit()
	check(TEXTURES.stats().preview_entries == 0, "Clear preview cache action is functional")
	var snapshot := METRICS.snapshot()
	snapshot.counts.clear()
	check(not METRICS.snapshot().counts.is_empty(), "Diagnostic snapshots cannot mutate counters")
	print("--- PERFORMANCE TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: 35")
	quit(0 if failed == 0 and passed == 35 else 1)
