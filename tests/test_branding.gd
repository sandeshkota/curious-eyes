extends SceneTree
## Verifies every in-game brand surface uses the same art and stays decorative.
const BASE = "res://assets/ui/icons/"
var passed := 0
var failed := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS: ", label)
	else:
		failed += 1
		print("FAIL: ", label)

func settle() -> void:
	for i in 8:
		await process_frame

func adaptive_safe(path: String) -> bool:
	var texture := load(path) as Texture2D
	if texture == null:
		return false
	var img := texture.get_image()
	if img.is_compressed():
		img.decompress()
	var center := Vector2(215.5, 215.5)
	var visible := 0
	for y in 432:
		for x in 432:
			if img.get_pixel(x, y).a >= 0.125:
				visible += 1
				if Vector2(x, y).distance_to(center) > 132.0:
					return false
	return visible > 1000 and img.get_pixel(0, 0).a < 0.01

func _run() -> void:
	var expected_sizes := {
		"brand_mark.png": 512, "brand_app_icon.png": 512,
		"brand_splash.png": 256, "android_launcher.png": 192,
		"android_adaptive_foreground.png": 432, "android_adaptive_background.png": 432,
		"android_adaptive_monochrome.png": 432, "brand_web_144.png": 144, "brand_web_180.png": 180,
	}
	for name in expected_sizes:
		var texture := load(BASE + name) as Texture2D
		check(texture != null and texture.get_width() == expected_sizes[name] and texture.get_height() == expected_sizes[name], "Brand asset size " + name)
	check(adaptive_safe(BASE + "android_adaptive_foreground.png"), "Color foreground fits the central 264px safe circle")
	check(adaptive_safe(BASE + "android_adaptive_monochrome.png"), "Themed foreground fits the central 264px safe circle")
	var background := (load(BASE + "android_adaptive_background.png") as Texture2D).get_image()
	check(background.get_pixel(0, 0).a > 0.99 and background.get_pixel(431, 431).a > 0.99, "Adaptive background covers all edges")
	check(ProjectSettings.get_setting("application/config/icon") == BASE + "brand_app_icon.png", "Project icon configured")
	check(ProjectSettings.get_setting("application/boot_splash/image") == BASE + "brand_splash.png" and ProjectSettings.get_setting("application/boot_splash/show_image"), "Custom branded splash configured")
	var settings = root.get_node("SettingsManager")
	settings.save_path = "user://branding_settings.cfg"
	settings.reset_defaults()
	var nav = root.get_node("NavigationManager")
	check(nav.navigate_to_root("home"), "Open Home")
	await settle()
	var home = current_scene
	var logo := home.find_child("BrandLogo", true, false) as TextureRect
	check(logo != null and logo.texture.resource_path == BASE + "brand_mark.png", "Home uses shared brand mark")
	for dims in [Vector2i(540, 960), Vector2i(360, 800), Vector2i(960, 540), Vector2i(390, 844)]:
		root.size = dims
		await settle()
		var logo_rect := logo.get_global_rect()
		check(logo.is_visible_in_tree() and home.get_global_rect().encloses(logo_rect) and not logo_rect.intersects(home.play_button.get_global_rect()) and home.get_global_rect().encloses(home.play_button.get_global_rect()), "Home mark and Play remain visible at " + str(dims))
	check(logo.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Home logo never intercepts taps")
	settings.set_preference("dark_mode", true)
	check(nav.navigate_to_root("about"), "Open About in dark mode")
	await settle()
	var about = current_scene
	var about_logo := about.find_child("BrandLogo", true, false) as TextureRect
	check(about_logo != null and about_logo.texture.resource_path == BASE + "brand_mark.png", "About uses shared brand mark")
	check(about_logo != null and about_logo.mouse_filter == Control.MOUSE_FILTER_IGNORE and about_logo.is_visible_in_tree(), "About mark is decorative and visible")
	check(nav.navigate_to_root("home"), "Return Home")
	await settle()
	check(current_scene.find_child("BrandLogo", true, false) != null, "Home logo survives navigation")
	print("--- TEST SUMMARY ---")
	print("Passed: ", passed)
	print("Failed: ", failed)
	print("Total: ", passed + failed)
	print("Expected: 26")
	quit(1 if failed else 0)
