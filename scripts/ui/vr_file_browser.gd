class_name VrFileBrowser
extends PanelContainer

## VR-friendly single-click File & Folder Explorer (works identically in VR SubViewport & Desktop).
## Clicking any folder opens it immediately (no tricky VR double-click required!),
## with quick Drive & User Folder shortcuts and extension filtering.

signal file_selected(full_path: String)
signal canceled()

var _current_dir: String = ""
var _allowed_exts: PackedStringArray = PackedStringArray()
var _show_all_files: bool = false
var _selected_file_path: String = ""
var _save_mode: bool = false

var _title_lbl: Label
var _path_lbl: Label
var _status_lbl: Label
var _show_all_cb: CheckBox
var _save_row: HBoxContainer
var _save_name_le: LineEdit
var _open_btn: Button
var _entries_vbox: VBoxContainer
var _scroll: ScrollContainer
var _file_buttons: Dictionary = {} # full_path -> Button


func _ready() -> void:
	visible = false
	z_index = 220
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_style()
	_build_ui()


func open_browser(title: String, extensions: PackedStringArray, start_dir: String = "") -> void:
	_save_mode = false
	if _save_row != null:
		_save_row.visible = false
	_title_lbl.text = title
	_allowed_exts = extensions
	_show_all_files = false
	_show_all_cb.button_pressed = false
	_selected_file_path = ""
	_open_btn.text = "✓ Open Selected File"
	_open_btn.disabled = true

	var init_dir := _resolve_start_dir(start_dir)
	_navigate_to(init_dir)
	visible = true
	_play_pop_in()


func open_save_browser(title: String, default_filename: String, extensions: PackedStringArray, start_dir: String = "") -> void:
	_save_mode = true
	if _save_row != null:
		_save_row.visible = true
	if _save_name_le != null:
		_save_name_le.text = default_filename
	_title_lbl.text = title
	_allowed_exts = extensions
	_show_all_files = false
	_show_all_cb.button_pressed = false
	_selected_file_path = ""
	_open_btn.text = "💾 Save in Current Folder"
	_open_btn.disabled = false

	var init_dir := _resolve_start_dir(start_dir)
	_navigate_to(init_dir)
	visible = true
	_play_pop_in()


func _play_pop_in() -> void:
	if not is_inside_tree():
		return
	pivot_offset = Vector2(size.x * 0.5, 0.0)
	modulate.a = 0.0
	scale = Vector2(0.96, 0.95)
	var tw := create_tween()
	tw.set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.15)
	tw.tween_property(self, "scale", Vector2.ONE, 0.17)


func _resolve_start_dir(start_dir: String) -> String:
	var init_dir := start_dir
	if init_dir == "" or not DirAccess.dir_exists_absolute(init_dir):
		init_dir = _current_dir
	if init_dir == "" or not DirAccess.dir_exists_absolute(init_dir):
		init_dir = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if init_dir == "" or not DirAccess.dir_exists_absolute(init_dir):
		init_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if init_dir == "" or not DirAccess.dir_exists_absolute(init_dir):
		init_dir = "C:/"
	return init_dir


func _apply_style() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.024, 0.050, 0.098, 0.97)
	sb.border_color = Color(0.34, 0.86, 1.0, 0.96)
	sb.border_width_top = 2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 5
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(14)
	sb.shadow_color = Color(0.0, 0.04, 0.14, 0.78)
	sb.shadow_size = 20
	sb.shadow_offset = Vector2(0.0, 8.0)
	add_theme_stylebox_override("panel", sb)


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	# Header
	var hdr := HBoxContainer.new()
	_title_lbl = Label.new()
	_title_lbl.text = "Select File"
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.add_theme_font_size_override("font_size", 18)
	_title_lbl.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0))
	hdr.add_child(_title_lbl)

	var close_btn := Button.new()
	close_btn.text = "✕ Cancel"
	close_btn.custom_minimum_size = Vector2(96, 34)
	close_btn.pressed.connect(func():
		visible = false
		canceled.emit()
	)
	hdr.add_child(close_btn)
	root.add_child(hdr)

	# Quick Navigation & Drives bar (wraps cleanly on narrow panels, single row in VR)
	var nav := HFlowContainer.new()
	nav.add_theme_constant_override("h_separation", 5)
	nav.add_theme_constant_override("v_separation", 4)

	var up_btn := Button.new()
	up_btn.text = "⬆ Up"
	up_btn.custom_minimum_size = Vector2(72, 34)
	up_btn.pressed.connect(_go_up)
	nav.add_child(up_btn)

	var docs_root := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	for shortcut in [
		{ "lbl": "Skyframes", "dir": docs_root.path_join("Skyframes") if docs_root != "" else "" },
		{ "lbl": "N.I.N.A.", "dir": docs_root.path_join("N.I.N.A.").path_join("Sequences") if docs_root != "" else "" },
		{ "lbl": "Pictures", "dir": OS.get_system_dir(OS.SYSTEM_DIR_PICTURES) },
		{ "lbl": "Documents", "dir": docs_root },
		{ "lbl": "Desktop", "dir": OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP) },
		{ "lbl": "Downloads", "dir": OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS) },
	]:
		var sdir := str(shortcut["dir"])
		if sdir != "" and DirAccess.dir_exists_absolute(sdir):
			var b := Button.new()
			b.text = str(shortcut["lbl"])
			b.custom_minimum_size = Vector2(0, 34)
			b.pressed.connect(func(): _navigate_to(sdir))
			nav.add_child(b)

	# Mounted Windows drive buttons (C:\, D:\, ...)
	var d_count := DirAccess.get_drive_count()
	for di in range(mini(d_count, 6)):
		var drv := DirAccess.get_drive_name(di)
		if drv != "":
			var drv_root := drv + "/" if not drv.ends_with("/") and not drv.ends_with("\\") else drv
			var b := Button.new()
			b.text = drv
			b.custom_minimum_size = Vector2(46, 34)
			b.pressed.connect(func(): _navigate_to(drv_root))
			nav.add_child(b)

	root.add_child(nav)

	# Current path display + filter toggle
	var path_row := HBoxContainer.new()
	_path_lbl = Label.new()
	_path_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_path_lbl.clip_text = true
	_path_lbl.add_theme_font_size_override("font_size", 14)
	_path_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.42))
	path_row.add_child(_path_lbl)

	_show_all_cb = CheckBox.new()
	_show_all_cb.text = "Show All"
	_show_all_cb.toggled.connect(func(on: bool):
		_show_all_files = on
		_refresh_entries()
	)
	path_row.add_child(_show_all_cb)
	root.add_child(path_row)

	# Scrollable single-click entries list
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_entries_vbox = VBoxContainer.new()
	_entries_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entries_vbox.add_theme_constant_override("separation", 4)
	_scroll.add_child(_entries_vbox)
	root.add_child(_scroll)

	# Optional Save-As filename bar
	_save_row = HBoxContainer.new()
	_save_row.add_theme_constant_override("separation", 8)
	_save_row.visible = false
	var fn_lbl := Label.new()
	fn_lbl.text = "File Name:"
	fn_lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.38))
	_save_row.add_child(fn_lbl)
	_save_name_le = LineEdit.new()
	_save_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_name_le.placeholder_text = "mosaic_sequence.nina.json"
	_save_row.add_child(_save_name_le)
	root.add_child(_save_row)

	# Footer bar
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	_status_lbl = Label.new()
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.clip_text = true
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.75, 0.90, 0.98))
	foot.add_child(_status_lbl)

	_open_btn = Button.new()
	_open_btn.text = "✓ Open Selected File"
	_open_btn.custom_minimum_size = Vector2(210, 44)
	_open_btn.disabled = true
	var open_n := StyleBoxFlat.new()
	open_n.bg_color = Color(0.10, 0.42, 0.30, 0.96)
	open_n.border_color = Color(0.35, 0.96, 0.70, 1.0)
	open_n.set_border_width_all(2)
	open_n.set_corner_radius_all(6)
	open_n.set_content_margin_all(6)
	var open_h := open_n.duplicate()
	open_h.bg_color = Color(0.14, 0.56, 0.40, 1.0)
	_open_btn.add_theme_stylebox_override("normal", open_n)
	_open_btn.add_theme_stylebox_override("hover", open_h)
	_open_btn.add_theme_stylebox_override("pressed", open_h)
	_open_btn.pressed.connect(func():
		if _save_mode:
			var raw_fn := _save_name_le.text.strip_edges() if _save_name_le != null else ""
			if raw_fn == "":
				raw_fn = "mosaic.nina.json"
			var dst_path := _current_dir.path_join(raw_fn)
			visible = false
			file_selected.emit(dst_path)
		elif _selected_file_path != "":
			var chosen := _selected_file_path
			visible = false
			file_selected.emit(chosen)
	)
	foot.add_child(_open_btn)
	root.add_child(foot)


func _go_up() -> void:
	if _current_dir == "":
		return
	var clean := _current_dir.replace("\\", "/")
	if clean.ends_with("/") and clean.length() > 3:
		clean = clean.left(clean.length() - 1)
	var parent := clean.get_base_dir()
	if parent != "" and parent != clean:
		if parent.length() == 2 and parent.ends_with(":"):
			parent += "/"
		_navigate_to(parent)


func _navigate_to(dir_path: String) -> void:
	var normalized := dir_path.replace("\\", "/")
	if normalized.length() == 2 and normalized.ends_with(":"):
		normalized += "/"
	if not DirAccess.dir_exists_absolute(normalized):
		_status_lbl.text = "Folder not accessible: " + normalized
		return
	_current_dir = normalized
	_selected_file_path = ""
	_open_btn.disabled = not _save_mode
	_path_lbl.text = "Folder: " + _current_dir
	_scroll.scroll_vertical = 0
	_refresh_entries()


func _refresh_entries() -> void:
	_file_buttons.clear()
	for ch in _entries_vbox.get_children():
		ch.queue_free()

	var da := DirAccess.open(_current_dir)
	if da == null:
		_status_lbl.text = "Cannot read directory: " + _current_dir
		return

	var folders: Array[String] = []
	var files: Array[String] = []

	da.list_dir_begin()
	var item := da.get_next()
	while item != "":
		if item != "." and item != "..":
			if da.current_is_dir():
				folders.append(item)
			else:
				if _show_all_files or _matches_extension(item):
					files.append(item)
		item = da.get_next()
	da.list_dir_end()

	folders.sort_custom(func(a: String, b: String) -> bool: return a.nocasecmp_to(b) < 0)
	files.sort_custom(func(a: String, b: String) -> bool: return a.nocasecmp_to(b) < 0)

	# Render clickable folder rows (SINGLE CLICK opens the folder immediately!)
	for fname in folders:
		var full_dir := _current_dir.path_join(fname)
		var btn := _make_entry_button("📁  " + fname + "/", true, false)
		btn.pressed.connect(func(): _navigate_to(full_dir))
		_entries_vbox.add_child(btn)

	# Render clickable file rows (First click selects in-place; second click or Open confirms!)
	for fname in files:
		var full_file := _current_dir.path_join(fname)
		var is_sel := (full_file == _selected_file_path)
		var btn := _make_entry_button("📄  " + fname, false, is_sel)
		_file_buttons[full_file] = btn
		btn.pressed.connect(func():
			if _selected_file_path == full_file:
				visible = false
				file_selected.emit(full_file)
			else:
				var prev := _selected_file_path
				_selected_file_path = full_file
				_open_btn.disabled = false
				if _save_mode and _save_name_le != null:
					_save_name_le.text = fname
					_status_lbl.text = "Overwrite: " + fname + "  (click again or press 💾 Save in Current Folder)"
				else:
					_status_lbl.text = "Selected: " + fname + "  (click again or press ✓ Open Selected File)"
				if prev != "" and _file_buttons.has(prev):
					_apply_entry_style(_file_buttons[prev] as Button, false, false)
				_apply_entry_style(btn, false, true)
		)
		_entries_vbox.add_child(btn)

	if folders.is_empty() and files.is_empty():
		var empty := Label.new()
		empty.text = "(No matching files or subfolders here — toggle 'Show All' or navigate Up)"
		empty.add_theme_color_override("font_color", Color(0.65, 0.72, 0.82))
		_entries_vbox.add_child(empty)

	if _selected_file_path == "":
		_status_lbl.text = "%d folders, %d matching files  |  Single-click any folder to open it" % [folders.size(), files.size()]


func _matches_extension(fname: String) -> bool:
	if _allowed_exts.is_empty():
		return true
	var ext := fname.get_extension().to_lower()
	for allowed in _allowed_exts:
		if ext == allowed.to_lower().trim_prefix("."):
			return true
	return false


func _make_entry_button(label_text: String, is_dir: bool, is_selected: bool) -> Button:
	var b := Button.new()
	b.text = label_text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 15)
	_apply_entry_style(b, is_dir, is_selected)
	return b


func _apply_entry_style(b: Button, is_dir: bool, is_selected: bool) -> void:
	var col_text := Color(1.0, 0.86, 0.42) if is_dir else (Color(1.0, 1.0, 1.0) if is_selected else Color(0.75, 0.94, 1.0))
	b.add_theme_color_override("font_color", col_text)
	b.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))

	var bg := Color(0.16, 0.42, 0.62, 0.98) if is_selected else (Color(0.10, 0.14, 0.22, 0.9) if is_dir else Color(0.07, 0.11, 0.18, 0.85))
	var st_n := StyleBoxFlat.new()
	st_n.bg_color = bg
	st_n.border_color = Color(0.35, 0.96, 1.0, 1.0) if is_selected else Color(0.20, 0.34, 0.50, 0.6)
	st_n.set_border_width_all(2 if is_selected else 1)
	st_n.set_corner_radius_all(5)
	st_n.set_content_margin_all(6)

	var st_h := StyleBoxFlat.new()
	st_h.bg_color = Color(0.18, 0.38, 0.58, 0.98)
	st_h.border_color = Color(0.40, 0.96, 1.0, 1.0)
	st_h.set_border_width_all(2)
	st_h.set_corner_radius_all(5)
	st_h.set_content_margin_all(6)

	b.add_theme_stylebox_override("normal", st_n)
	b.add_theme_stylebox_override("hover", st_h)
	b.add_theme_stylebox_override("pressed", st_h)
