class_name VrKeyboard
extends PanelContainer

## Pop-up VR On-Screen Keyboard & Numeric Keypad for entering text and numbers
## into any LineEdit or SpinBox inside VrUiPanel (and optionally Desktop).

signal closed()

enum Mode { TEXT, NUMERIC }

var _mode: int = Mode.TEXT
var _shift: bool = false
var _target_line_edit: LineEdit = null
var _target_spinbox: SpinBox = null
var _original_text: String = ""
var _buffer: String = ""

var _title_lbl: Label
var _preview_lbl: Label
var _mode_btn: Button
var _keys_host: VBoxContainer


func _ready() -> void:
	visible = false
	z_index = 260
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_style()
	_build_shell()


func open_for_line_edit(le: LineEdit, field_label: String = "Text Field") -> void:
	_target_line_edit = le
	_target_spinbox = null
	_original_text = le.text
	_buffer = le.text
	_mode = Mode.TEXT
	_shift = false
	_title_lbl.text = "Editing: " + field_label
	_mode_btn.text = "123 Numpad"
	_rebuild_keys()
	_update_preview()
	visible = true
	_play_pop_in()


func open_for_spinbox(sb: SpinBox, field_label: String = "Number") -> void:
	_target_spinbox = sb
	_target_line_edit = sb.get_line_edit()
	_original_text = str(sb.value)
	# Trim trailing .0 for clean editing if integer step
	if sb.step >= 1.0 and is_equal_approx(sb.value, round(sb.value)):
		_buffer = str(int(round(sb.value)))
	else:
		_buffer = String.num(sb.value, 4)
	_mode = Mode.NUMERIC
	_title_lbl.text = "Editing: %s  (%.2f .. %.2f)" % [field_label, sb.min_value, sb.max_value]
	_mode_btn.text = "ABC Keys"
	_rebuild_keys()
	_update_preview()
	visible = true
	_play_pop_in()


func _play_pop_in() -> void:
	if not is_inside_tree():
		return
	pivot_offset = Vector2(size.x * 0.5, size.y)
	modulate.a = 0.0
	scale = Vector2(0.96, 0.94)
	var tw := create_tween()
	tw.set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.14)
	tw.tween_property(self, "scale", Vector2.ONE, 0.16)


func close_keyboard(commit: bool) -> void:
	if commit:
		_commit_value()
	elif _target_line_edit != null and _target_spinbox == null:
		_target_line_edit.text = _original_text
		_target_line_edit.text_changed.emit(_original_text)
	visible = false
	_target_line_edit = null
	_target_spinbox = null
	closed.emit()


func _commit_value() -> void:
	if _target_spinbox != null:
		var clean := _buffer.strip_edges()
		if clean.is_valid_float():
			var v := clampf(clean.to_float(), _target_spinbox.min_value, _target_spinbox.max_value)
			_target_spinbox.get_line_edit().text = String.num(v, 4)
			_target_spinbox.value = v
			_target_spinbox.get_line_edit().release_focus()
	elif _target_line_edit != null:
		_target_line_edit.text = _buffer
		_target_line_edit.text_submitted.emit(_buffer)
		_target_line_edit.release_focus()


func _sync_live_text() -> void:
	# For plain text LineEdits (e.g. Catalog Search), push live updates on every keystroke!
	if _target_spinbox == null and _target_line_edit != null:
		_target_line_edit.text = _buffer
		_target_line_edit.caret_column = _buffer.length()
		_target_line_edit.text_changed.emit(_buffer)
	_update_preview()


func _update_preview() -> void:
	if _preview_lbl != null:
		_preview_lbl.text = _buffer + "▌"


func _apply_style() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.026, 0.055, 0.105, 0.97)
	sb.border_color = Color(0.36, 0.88, 1.0, 0.96)
	sb.border_width_top = 2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 5
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(12)
	sb.shadow_color = Color(0.0, 0.04, 0.14, 0.78)
	sb.shadow_size = 20
	sb.shadow_offset = Vector2(0.0, 8.0)
	add_theme_stylebox_override("panel", sb)


func _build_shell() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	_title_lbl = Label.new()
	_title_lbl.text = "VR Keyboard"
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.add_theme_font_size_override("font_size", 15)
	_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.35))
	top.add_child(_title_lbl)

	_mode_btn = _make_key_btn("123 Numpad", Vector2(115, 34), Color(0.14, 0.24, 0.38))
	_mode_btn.pressed.connect(func():
		_mode = Mode.TEXT if _mode == Mode.NUMERIC else Mode.NUMERIC
		_mode_btn.text = "ABC Keys" if _mode == Mode.NUMERIC else "123 Numpad"
		_rebuild_keys()
	)
	top.add_child(_mode_btn)

	var cancel_btn := _make_key_btn("Cancel", Vector2(88, 34), Color(0.38, 0.14, 0.18))
	cancel_btn.pressed.connect(func(): close_keyboard(false))
	top.add_child(cancel_btn)
	root.add_child(top)

	# Large high-contrast live buffer display
	var prev_box := PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.015, 0.03, 0.06, 1.0)
	psb.border_color = Color(1.0, 0.80, 0.28, 0.95)
	psb.set_border_width_all(2)
	psb.set_corner_radius_all(6)
	psb.set_content_margin_all(8)
	prev_box.add_theme_stylebox_override("panel", psb)
	_preview_lbl = Label.new()
	_preview_lbl.add_theme_font_size_override("font_size", 22)
	_preview_lbl.add_theme_color_override("font_color", Color(0.95, 0.99, 1.0))
	prev_box.add_child(_preview_lbl)
	root.add_child(prev_box)

	_keys_host = VBoxContainer.new()
	_keys_host.add_theme_constant_override("separation", 5)
	root.add_child(_keys_host)


func _rebuild_keys() -> void:
	for ch in _keys_host.get_children():
		ch.queue_free()

	if _mode == Mode.NUMERIC:
		_build_numeric_keys()
	else:
		_build_qwerty_keys()


func _build_numeric_keys() -> void:
	var rows := [
		["7", "8", "9", "BKSP", "-10"],
		["4", "5", "6", "CLR", "-1"],
		["1", "2", "3", "+/-", "+1"],
		["0", ".", "-", "APPLY", "+10"],
	]
	for r in rows:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		for tok: String in r:
			var col := Color(0.11, 0.18, 0.29)
			if tok == "APPLY":
				col = Color(0.12, 0.48, 0.28)
			elif tok in ["BKSP", "CLR"]:
				col = Color(0.38, 0.18, 0.16)
			elif tok in ["-10", "-1", "+1", "+10", "+/-"]:
				col = Color(0.16, 0.25, 0.40)

			var lbl := "⌫ Back" if tok == "BKSP" else ("✓ Apply" if tok == "APPLY" else tok)
			var b := _make_key_btn(lbl, Vector2(48, 48), col)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.pressed.connect(_on_num_key.bind(tok))
			hb.add_child(b)
		_keys_host.add_child(hb)


func _on_num_key(tok: String) -> void:
	match tok:
		"BKSP":
			if _buffer.length() > 0:
				_buffer = _buffer.left(_buffer.length() - 1)
		"CLR":
			_buffer = ""
		"+/-":
			if _buffer.begins_with("-"):
				_buffer = _buffer.substr(1)
			else:
				_buffer = "-" + _buffer
		"-10", "-1", "+1", "+10":
			var cur := _buffer.to_float() if _buffer.is_valid_float() else 0.0
			var delta := float(tok)
			if _target_spinbox != null:
				cur = clampf(cur + delta, _target_spinbox.min_value, _target_spinbox.max_value)
			else:
				cur += delta
			_buffer = String.num(cur, 4)
		"APPLY":
			close_keyboard(true)
			return
		".":
			if not _buffer.contains("."):
				_buffer += ("0." if (_buffer == "" or _buffer == "-") else ".")
		"-":
			if _buffer == "":
				_buffer = "-"
			elif _buffer.begins_with("-"):
				_buffer = _buffer.substr(1)
			else:
				_buffer = "-" + _buffer
		_:
			_buffer += tok
	_sync_live_text()


func _build_qwerty_keys() -> void:
	var rows := [
		["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "_", "BKSP"],
		["q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "/", ":"],
		["SHIFT", "a", "s", "d", "f", "g", "h", "j", "k", "l", ".", "CLR"],
		["z", "x", "c", "v", "b", "n", "m", "SPACE", "ENTER"],
	]
	for r in rows:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 4)
		for tok: String in r:
			var col := Color(0.11, 0.18, 0.29)
			var disp := tok
			var stretch := 1.0
			if tok == "BKSP":
				disp = "⌫"; stretch = 1.6; col = Color(0.38, 0.18, 0.16)
			elif tok == "CLR":
				disp = "Clear"; stretch = 1.6; col = Color(0.38, 0.18, 0.16)
			elif tok == "SHIFT":
				disp = "SHIFT" if _shift else "Shift"
				stretch = 1.6
				col = Color(0.22, 0.45, 0.72) if _shift else Color(0.15, 0.24, 0.36)
			elif tok == "SPACE":
				disp = "SPACE"; stretch = 3.6; col = Color(0.15, 0.24, 0.36)
			elif tok == "ENTER":
				disp = "✓ Done"; stretch = 2.4; col = Color(0.12, 0.48, 0.28)
			elif tok.length() == 1 and tok >= "a" and tok <= "z":
				disp = tok.to_upper() if _shift else tok

			var b := _make_key_btn(disp, Vector2(24, 46), col)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.size_flags_stretch_ratio = stretch
			b.pressed.connect(_on_text_key.bind(tok))
			hb.add_child(b)
		_keys_host.add_child(hb)


func _on_text_key(tok: String) -> void:
	match tok:
		"BKSP":
			if _buffer.length() > 0:
				_buffer = _buffer.left(_buffer.length() - 1)
		"CLR":
			_buffer = ""
		"SHIFT":
			_shift = not _shift
			_rebuild_keys()
			return
		"SPACE":
			_buffer += " "
		"ENTER":
			close_keyboard(true)
			return
		_:
			if tok.length() == 1 and tok >= "a" and tok <= "z" and _shift:
				_buffer += tok.to_upper()
				_shift = false
				_rebuild_keys()
			else:
				_buffer += tok
	_sync_live_text()


func _make_key_btn(lbl: String, min_sz: Vector2, bg: Color) -> Button:
	var b := Button.new()
	b.text = lbl
	b.custom_minimum_size = min_sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)

	var st_norm := StyleBoxFlat.new()
	st_norm.bg_color = bg
	st_norm.border_color = Color(0.32, 0.56, 0.78, 0.85)
	st_norm.set_border_width_all(1)
	st_norm.set_corner_radius_all(5)

	var st_hov := StyleBoxFlat.new()
	st_hov.bg_color = bg.lightened(0.28)
	st_hov.border_color = Color(0.38, 0.94, 1.0, 1.0)
	st_hov.set_border_width_all(2)
	st_hov.set_corner_radius_all(5)

	var st_prs := StyleBoxFlat.new()
	st_prs.bg_color = Color(0.22, 0.70, 0.92)
	st_prs.border_color = Color(1.0, 1.0, 1.0, 1.0)
	st_prs.set_border_width_all(2)
	st_prs.set_corner_radius_all(5)

	b.add_theme_stylebox_override("normal", st_norm)
	b.add_theme_stylebox_override("hover", st_hov)
	b.add_theme_stylebox_override("pressed", st_prs)
	return b
