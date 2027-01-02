extends Control

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const SCROLL = preload("res://scripts/ui/settings_touch_scroll.gd")
const MODAL = preload("res://scripts/ui/modal_card.gd")
var scroll: ScrollContainer
var recovery_list: VBoxContainer
var status: Label
var current_summary: Label
var transfer_text: TextEdit
var modal: Control
var preview_label: Label
var back_button: Button
var file_dialog: FileDialog
var pending_snapshot: Dictionary = {}
var actions: Array[Button] = []
var _export_text := ""
var _busy := false
var _web_callback: JavaScriptObject
var _web_input: JavaScriptObject

func _ready() -> void:
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.color = UI_STYLE.BACKGROUND
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SAFE_LAYOUT.bind(self, margin)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 16)
	margin.add_child(main)
	var title := _label("Backup & restore", 52)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main.add_child(title)
	scroll = SCROLL.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	scroll.add_child(body)
	body.add_child(_label("Your progress", 40))
	current_summary = _label("", 30)
	body.add_child(current_summary)
	body.add_child(_label("Transfer to another device", 40))
	body.add_child(_label("Save a backup file, then open it on another device. Progress stays offline. App preferences are not transferred.", 29))
	_add_action(body, "Export backup file", _export_file)
	_add_action(body, "Import backup file", _import_file)
	var transfer_group := VBoxContainer.new()
	body.add_child(transfer_group)
	var toggle := _button("Copy or paste backup text")
	body.add_child(toggle)
	body.move_child(toggle, transfer_group.get_index())
	toggle.pressed.connect(func():
		if not _blocked():
			transfer_group.visible = not transfer_group.visible)
	var copy := _button("Copy my backup")
	transfer_group.add_child(copy)
	copy.pressed.connect(_copy_text)
	transfer_text = TextEdit.new()
	transfer_text.custom_minimum_size.y = 220
	transfer_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	transfer_text.placeholder_text = "Paste backup text here"
	transfer_text.add_theme_font_size_override("font_size", 24)
	transfer_group.add_child(transfer_text)
	_add_action(transfer_group, "Paste from clipboard", _paste_text)
	_add_action(transfer_group, "Review pasted backup", func(): review_backup(SaveManager.inspect_backup(transfer_text.text)))
	transfer_group.hide()
	body.add_child(_label("Local recovery points", 40))
	body.add_child(_label("Automatic copies stay on this device. Export a file for protection if you uninstall the app or lose your device.", 28))
	_add_action(body, "Create recovery point", _create_point)
	recovery_list = VBoxContainer.new()
	recovery_list.add_theme_constant_override("separation", 12)
	body.add_child(recovery_list)
	status = _label("", 29)
	status.hide()
	main.add_child(status)
	back_button = _button("Back")
	main.add_child(back_button)
	back_button.pressed.connect(handle_system_back)
	modal = MODAL.new()
	add_child(modal)
	modal.title_label.text = "Restore progress?"
	modal.action_button.text = "Restore"
	preview_label = _label("", 30)
	modal.add_content(preview_label)
	modal.action_button.pressed.connect(_confirm_restore)
	modal.dismissed.connect(_cancel_restore)
	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.filters = PackedStringArray(["*.json ; Curious Eyes backup"])
	file_dialog.file_selected.connect(_on_file_selected)
	file_dialog.canceled.connect(func(): _export_text = "")
	add_child(file_dialog)
	refresh()

func _label(value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _button(value: String) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 92
	button.add_theme_font_size_override("font_size", 32)
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UI_STYLE.apply_secondary_button(button)
	return button

func _add_action(parent: Container, value: String, callback: Callable) -> Button:
	var button := _button(value)
	parent.add_child(button)
	actions.append(button)
	button.pressed.connect(func():
		if not _blocked():
			callback.call())
	return button

func _blocked() -> bool:
	return _busy or modal.visible or scroll.blocks_action() or NavigationManager.is_navigating() or not ProgressManager.backup_available()

func _set_status(message: String) -> void:
	status.text = message
	status.visible = not message.is_empty()

func _summary(row: Dictionary) -> String:
	return "%d levels · %d unfinished · %d awards\n%d daily challenges · %d completed runs" % [row["levels"], row["sessions"], row["badges"] + row["worlds"], row["daily"], row["runs"]]

func _date(timestamp: int) -> String:
	return Time.get_datetime_string_from_unix_time(timestamp, true).substr(0, 16) + " UTC" if timestamp > 0 else "Older save"

func refresh() -> void:
	current_summary.text = _summary(SaveManager.summarize(ProgressManager.backup_snapshot()))
	for child in recovery_list.get_children():
		recovery_list.remove_child(child)
		child.queue_free()
	var points: Array = SaveManager.list_recovery_points()
	if points.is_empty():
		recovery_list.add_child(_label("No recovery points yet.", 29))
	for point in points:
		var key: String = point["key"]
		var card := VBoxContainer.new()
		recovery_list.add_child(card)
		card.add_child(_label(_date(point["created_at"]), 32))
		card.add_child(_label(_summary(point["summary"]), 27))
		var button := _button("Review recovery point")
		card.add_child(button)
		button.pressed.connect(func():
			if not _blocked():
				review_backup(SaveManager.inspect_recovery(key)))
	UI_STYLE.apply_theme(self)
	if not ProgressManager.backup_available():
		_set_status("Backup and restore is disabled.")
	for action in actions:
		action.disabled = not ProgressManager.backup_available()

func _create_point() -> void:
	if ProgressManager.create_recovery_point():
		_set_status("Recovery point created.")
		refresh()
	else:
		_set_status(SaveManager.last_backup_error)

func _copy_text() -> void:
	if _blocked():
		return
	var text := ProgressManager.export_backup_text()
	if text.is_empty():
		_set_status("Couldn't create backup. It may exceed the size limit.")
		return
	# Also place it in the visible text field for manual selection if clipboard
	# permissions aren't available on a platform.
	transfer_text.text = text
	DisplayServer.clipboard_set(text)
	_set_status("Backup text prepared. Copy it to a safe location.")

func _paste_text() -> void:
	var text := DisplayServer.clipboard_get()
	if text.to_utf8_buffer().size() > SaveManager.backup_byte_limit():
		_set_status("Clipboard backup is too large.")
		return
	if text.is_empty():
		_set_status("Clipboard is empty. You can paste directly into the text field.")
	else:
		transfer_text.text = text

func _export_file() -> void:
	var text := ProgressManager.export_backup_text()
	if text.is_empty():
		_set_status("Couldn't create a valid backup file.")
		return
	var filename := "curious-eyes-" + Time.get_date_string_from_system() + ".json"
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), filename, "application/json")
		_set_status("Backup download requested.")
		return
	_export_text = text
	file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	file_dialog.current_file = filename
	file_dialog.popup_centered_ratio(0.85)

func _import_file() -> void:
	if OS.has_feature("web"):
		_open_web_picker()
		return
	_export_text = ""
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.popup_centered_ratio(0.85)

func _on_file_selected(path: String) -> void:
	if not _export_text.is_empty():
		var text := _export_text
		_export_text = ""
		if not path.ends_with(".json") and not path.begins_with("content://"):
			path += ".json"
		# Do not let a desktop file picker accidentally overwrite the live save
		# or any other internal game file.
		if not path.is_absolute_path() and not path.begins_with("content://"):
			_set_status("Choose a location outside the game's data directory.")
			return
		var absolute := ProjectSettings.globalize_path(path).simplify_path()
		var user_dir := ProjectSettings.globalize_path("user://").simplify_path().trim_suffix("/")
		if absolute == user_dir or absolute.begins_with(user_dir + "/"):
			_set_status("Choose a location outside the game's data directory.")
			return
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			_set_status("Couldn't write there. Try another folder or copy backup text.")
			return
		file.store_string(text)
		file.flush()
		var result := file.get_error()
		file.close()
		_set_status("Backup file saved." if result == OK else "Couldn't finish writing the backup file.")
	else:
		review_backup(SaveManager.inspect_file(path))

func _open_web_picker() -> void:
	# Browser file selection stays local. A retained callback receives text
	# only after checking the file's byte length, with no network requests.
	_clear_web_picker()
	var document := JavaScriptBridge.get_interface("document")
	if document == null:
		_set_status("File picker unavailable. Paste backup text instead.")
		return
	_web_callback = JavaScriptBridge.create_callback(_on_web_file)
	_web_input = JavaScriptBridge.eval("""(function() {
		var input = document.createElement('input');
		var active = true;
		input.type = 'file'; input.accept = '.json,application/json';
		input.style.display = 'none'; document.body.appendChild(input);
		return {
			open: function(callback,limit) {
				input.onchange = function() {
					var file = input.files[0];
					if (!file) { input.remove(); return; }
					if (file.size > limit) { if(active) callback(false, 'Backup exceeds the configured size limit.'); input.remove(); return; }
					file.text().then(function(text) { if(active) callback(true, text); }).catch(function() { if(active) callback(false, 'Could not read the file.'); }).finally(function() { input.remove(); });
				};
				input.oncancel = function() { input.remove(); };
				input.click();
			},
			dispose: function() { active = false; input.onchange = null; input.oncancel = null; input.remove(); }
		};
	})()""", true)
	if _web_input == null:
		_set_status("File picker unavailable. Paste backup text instead.")
		return
	_web_input.open(_web_callback, SaveManager.backup_byte_limit())

func _on_web_file(args: Array) -> void:
	if not is_inside_tree() or args.size() < 2:
		return
	if args[0] == true:
		review_backup(SaveManager.inspect_backup(str(args[1])))
	else:
		_set_status(str(args[1]))

func _clear_web_picker() -> void:
	if _web_input != null:
		_web_input.dispose()
		_web_input = null
	_web_callback = null

func review_backup(review: Dictionary) -> void:
	if _blocked():
		return
	if not review.get("ok", false):
		_set_status(str(review.get("message", "Invalid backup.")))
		return
	pending_snapshot = review["snapshot"].duplicate(true)
	preview_label.text = "%s\n%s\n\nCurrent: %d completed levels. Restore replaces progress and keeps existing world codes and settings. A recovery point is saved first." % [_date(review["created_at"]), _summary(review["summary"]), ProgressManager.completed.size()]
	if review["legacy"]:
		preview_label.text += "\nOlder save (no checksum)."
	scroll.guarded = true
	for action in actions:
		action.disabled = true
	back_button.disabled = true
	modal.show_card()

func _cancel_restore() -> void:
	pending_snapshot.clear()
	scroll.guarded = false
	for action in actions:
		action.disabled = not ProgressManager.backup_available()
	back_button.disabled = false

func _confirm_restore() -> void:
	if _busy or not modal.visible or pending_snapshot.is_empty():
		return
	_busy = true
	var success := ProgressManager.restore_backup_snapshot(pending_snapshot)
	_busy = false
	if success:
		modal.dismiss()
		_set_status("Progress restored. Previous progress is in local recovery points.")
		refresh()
	else:
		modal.dismiss()
		_set_status("Restore failed. Current progress was kept. " + SaveManager.last_error)

func handle_system_back() -> void:
	if _busy:
		return
	if modal.visible:
		modal.dismiss()
		return
	if file_dialog.visible:
		file_dialog.hide()
		_export_text = ""
		return
	if not NavigationManager.is_navigating():
		if not (NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_SETTINGS)):
			_set_status("Couldn't go back. Try again.")

func _exit_tree() -> void:
	_clear_web_picker()
