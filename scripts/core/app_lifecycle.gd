extends Node
## One app-lifetime coordinator. Scenes subscribe to activity changes; only
## the current gameplay scene is checkpointed. No global SceneTree pause.
signal activity_changed(active: bool)

const CONFIG = preload("res://resources/lifecycle_config.tres")
const GAME_CONFIG = preload("res://resources/game_config.tres")
const TEXTURES = preload("res://scripts/core/texture_service.gd")
const METRICS = preload("res://scripts/core/performance_metrics.gd")

var focused := true
var backgrounded := false
var web_hidden := false
var picture_in_picture := false
var active := true
var last_checkpoint_ok := true
var checkpoint_attempts := 0
var memory_trim_count := 0
var last_memory_reason := ""
var android_callbacks_registered := false
var web_callbacks_registered := false
var _retry_pending := false
var _retry_age := 0.0
var _closing := false
var _android_context: Variant
var _android_proxy: Variant
var _android_listener: RefCounted
var _web_window: Variant
var _web_document: Variant
var _web_callback: JavaScriptObject
var _web_hide_callback: JavaScriptObject

# Android may invoke this proxy on its UI thread. Only schedule a deferred
# Godot call here: texture, save and scene operations stay on the game thread.
class AndroidMemoryListener extends RefCounted:
	var notify: Callable
	func onTrimMemory(level: int) -> void:
		if level >= 10 and notify.is_valid():
			notify.call_deferred("android_trim_%d" % level)
	func onLowMemory() -> void:
		if notify.is_valid():
			notify.call_deferred("android_low_memory")
	func onConfigurationChanged(_configuration: Variant) -> void:
		pass


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_install_platform_hooks.call_deferred()


func _notification(what: int) -> void:
	if is_inside_tree():
		handle_notification(what)


func handle_notification(what: int) -> void:
	var was_backgrounded := backgrounded
	var was_active := active
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			focused = false
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			focused = true
		NOTIFICATION_APPLICATION_PAUSED:
			backgrounded = true
		NOTIFICATION_APPLICATION_RESUMED:
			backgrounded = false
		NOTIFICATION_APPLICATION_PIP_MODE_ENTERED:
			picture_in_picture = true
		NOTIFICATION_APPLICATION_PIP_MODE_EXITED:
			picture_in_picture = false
		NOTIFICATION_WM_CLOSE_REQUEST:
			# Close can arrive without a preceding focus-out notification.
			_shutdown_checkpoint()
			return
		NOTIFICATION_OS_MEMORY_WARNING:
			handle_memory_pressure("godot_memory_warning")
			return
		_:
			return
	_update_activity()
	# If focus loss already attempted a save and it failed, the distinct
	# background notification is one last chance before Android suspends us.
	if what == NOTIFICATION_APPLICATION_PAUSED and not was_backgrounded and not was_active and _retry_pending and CONFIG.get("checkpoint_on_background"):
		_checkpoint_current()


func update_web_visibility(hidden: bool, has_focus: bool) -> void:
	web_hidden = hidden
	focused = has_focus
	_update_activity()


func is_active() -> bool:
	return active


func _update_activity() -> void:
	var next := not _closing and not backgrounded and not web_hidden and not picture_in_picture and (focused or not bool(CONFIG.get("pause_on_focus_loss")))
	if next == active:
		# Focus loss and OS pause can describe the same interruption.
		# Do not write or trim a second time unless a previous save failed.
		return
	active = next
	if not active:
		activity_changed.emit(false)
		if CONFIG.get("checkpoint_on_background"):
			_checkpoint_current()
		if CONFIG.get("trim_previews_on_background"):
			_trim_previews("inactive")
		return
	# Retry before gameplay resumes, but a storage error must never trap the
	# player on a frozen screen. Further retries are spaced out.
	if _retry_pending:
		_checkpoint_current()
	activity_changed.emit(true)


func _checkpoint_current() -> bool:
	checkpoint_attempts += 1
	var ok := true
	var scene := get_tree().current_scene
	if is_instance_valid(scene) and scene.has_method("checkpoint_for_lifecycle"):
		ok = bool(scene.call("checkpoint_for_lifecycle"))
	# record_session may already have committed; flush is then a no-op.
	var progress := get_node_or_null("/root/ProgressManager")
	if ok and progress != null and GAME_CONFIG.get("automatic_progress_save"):
		ok = bool(progress.flush_progress())
	last_checkpoint_ok = ok
	_retry_pending = not ok
	_retry_age = 0.0
	set_process(_retry_pending and active)
	METRICS.count("lifecycle_checkpoint_attempts")
	if not ok:
		METRICS.count("lifecycle_checkpoint_failures")
	return ok


func save_before_exit() -> bool:
	if not CONFIG.get("checkpoint_on_background"):
		return true
	return _checkpoint_current()


func _shutdown_checkpoint() -> void:
	if _closing:
		if _retry_pending and CONFIG.get("checkpoint_on_background"):
			_checkpoint_current()
		return
	_closing = true
	if active:
		_update_activity()
	elif _retry_pending and CONFIG.get("checkpoint_on_background"):
		_checkpoint_current()


func _process(delta: float) -> void:
	if not active or not _retry_pending:
		return
	_retry_age += maxf(delta, 0.0)
	if _retry_age >= clampf(float(CONFIG.get("save_retry_seconds")), 1.0, 30.0):
		_checkpoint_current()


func handle_memory_pressure(reason: String = "manual") -> void:
	if CONFIG.get("trim_previews_on_memory_pressure"):
		_trim_previews(reason)


func _trim_previews(reason: String) -> void:
	# Never destroy full gameplay textures, or interfere with an in-progress
	# synchronous texture batch. Scene owners retain their active artwork.
	TEXTURES.clear_previews()
	get_tree().call_group("ce_preview_schedulers", "trim_previews", not active)
	memory_trim_count += 1
	last_memory_reason = reason
	METRICS.count("lifecycle_memory_trims")


func _install_platform_hooks() -> void:
	if OS.has_feature("android") and CONFIG.get("android_memory_callbacks"):
		_install_android_memory()
	elif OS.has_feature("web") and CONFIG.get("web_visibility_tracking"):
		_install_web_visibility()


func _install_android_memory() -> void:
	if android_callbacks_registered or not Engine.has_singleton("AndroidRuntime") or not Engine.has_singleton("JavaClassWrapper"):
		return
	var runtime: Object = Engine.get_singleton("AndroidRuntime")
	var bridge: Object = Engine.get_singleton("JavaClassWrapper")
	_android_context = runtime.getApplicationContext()
	if _android_context == null:
		return
	_android_listener = AndroidMemoryListener.new()
	_android_listener.notify = handle_memory_pressure
	_android_proxy = bridge.create_proxy(_android_listener, PackedStringArray(["android.content.ComponentCallbacks2"]))
	if _android_proxy == null or bridge.get_exception() != null:
		_android_listener = null
		_android_context = null
		_android_proxy = null
		return
	_android_context.registerComponentCallbacks(_android_proxy)
	android_callbacks_registered = bridge.get_exception() == null
	if not android_callbacks_registered:
		push_warning("Android memory callback unavailable; background cache trimming remains enabled.")


func _install_web_visibility() -> void:
	_web_window = JavaScriptBridge.get_interface("window")
	_web_document = JavaScriptBridge.get_interface("document")
	if _web_window == null or _web_document == null:
		return
	_web_callback = JavaScriptBridge.create_callback(_on_web_activity)
	_web_hide_callback = JavaScriptBridge.create_callback(_on_web_pagehide)
	_web_document.addEventListener("visibilitychange", _web_callback)
	for event in ["focus", "blur", "pageshow"]:
		_web_window.addEventListener(event, _web_callback)
	_web_window.addEventListener("pagehide", _web_hide_callback)
	web_callbacks_registered = true
	_on_web_activity([])


func _on_web_activity(_args: Array) -> void:
	if _web_document != null:
		update_web_visibility(bool(_web_document.hidden), bool(_web_document.hasFocus()))


func _on_web_pagehide(_args: Array) -> void:
	update_web_visibility(true, false)


func _exit_tree() -> void:
	if android_callbacks_registered and _android_context != null and _android_proxy != null:
		_android_context.unregisterComponentCallbacks(_android_proxy)
		if Engine.has_singleton("JavaClassWrapper"):
			Engine.get_singleton("JavaClassWrapper").get_exception()
	android_callbacks_registered = false
	_android_proxy = null
	_android_listener = null
	_android_context = null
	if web_callbacks_registered:
		_web_document.removeEventListener("visibilitychange", _web_callback)
		for event in ["focus", "blur", "pageshow"]:
			_web_window.removeEventListener(event, _web_callback)
		_web_window.removeEventListener("pagehide", _web_hide_callback)
	web_callbacks_registered = false
	_web_callback = null
	_web_hide_callback = null
