extends SceneTree
## Check actual packaged Godot launcher bitmaps, not only export settings.
## Usage: godot --headless --path . --script tools/level_editor/verify_android_branding.gd -- build/android/CuriousEyes.apk
const ICONS := {
	"icon": "android_launcher.png",
	"icon_foreground": "android_adaptive_foreground.png",
	"icon_background": "android_adaptive_background.png",
	"icon_monochrome": "android_adaptive_monochrome.png"
}
const BASE := "res://assets/ui/icons/"
const SAMPLE_SIZE := 48
const MAX_ERROR := 0.055


func _initialize() -> void:
	_run.call_deferred()


func _image_error(actual: Image, expected: Image) -> float:
	# Images may have been resized or lossily re-encoded by the exporter.
	# Compare premultiplied RGBA at a common size, ignoring hidden RGB.
	actual.convert(Image.FORMAT_RGBA8)
	expected.convert(Image.FORMAT_RGBA8)
	actual.resize(SAMPLE_SIZE, SAMPLE_SIZE, Image.INTERPOLATE_LANCZOS)
	expected.resize(SAMPLE_SIZE, SAMPLE_SIZE, Image.INTERPOLATE_LANCZOS)
	var total := 0.0
	for y in SAMPLE_SIZE:
		for x in SAMPLE_SIZE:
			var a := actual.get_pixel(x, y)
			var b := expected.get_pixel(x, y)
			total += absf(a.r * a.a - b.r * b.a)
			total += absf(a.g * a.a - b.g * b.a)
			total += absf(a.b * a.a - b.b * b.a)
			total += absf(a.a - b.a)
	return total / float(SAMPLE_SIZE * SAMPLE_SIZE * 4)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Provide the exported APK path after --")
		quit(1)
		return
	var zip := ZIPReader.new()
	if zip.open(args[0]) != OK:
		printerr("Cannot read APK: ", args[0])
		quit(1)
		return
	var valid := true
	var filenames := zip.get_files()
	for id in ICONS:
		var expected := Image.new()
		var source_bytes := FileAccess.get_file_as_bytes(BASE + ICONS[id])
		if expected.load_png_from_buffer(source_bytes) != OK or expected.is_empty():
			printerr("Missing source artwork: ", ICONS[id])
			valid = false
			continue
		var count := 0
		for name in filenames:
			var folder := name.get_base_dir().get_file()
			if not name.begins_with("res/") or not folder.begins_with("mipmap"):
				continue
			if name.get_file().get_basename() != id or name.get_extension() not in ["png", "webp"]:
				continue
			count += 1
			var actual := Image.new()
			var bytes := zip.read_file(name)
			var err := actual.load_png_from_buffer(bytes) if name.ends_with(".png") else actual.load_webp_from_buffer(bytes)
			if err != OK or actual.is_empty():
				printerr("Unreadable packaged icon: ", name)
				valid = false
				continue
			var difference := _image_error(actual, expected.duplicate())
			if difference > MAX_ERROR:
				printerr("Incorrect packaged artwork: ", name, " (difference ", difference, ")")
				valid = false
			else:
				print("Brand verified: ", name)
		if count == 0:
			printerr("No packaged Godot mipmap found for ", id)
			valid = false
	zip.close()
	print("APK branding ", "PASS" if valid else "FAIL")
	quit(0 if valid else 1)
