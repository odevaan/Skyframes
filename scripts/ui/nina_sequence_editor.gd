class_name NinaSequenceEditor
extends PanelContainer

## Full-featured N.I.N.A. 3.x Advanced Sequence Editor pop-up window for Skyframes (VR & Desktop).
## Features:
## - Tall, scrollable window that dynamically stretches vertically according to sequence length
## - Full editing of Start Area, Target Area, Mosaic DSO Panels, End Area, and nested containers
## - All built-in N.I.N.A. 3.x instructions, loop conditions, and triggers + Sequencer Powerups,
##   Hocus Focus, Ground Station, and custom raw JSON blocks
## - 1-click "Apply to All Panels" bulk mosaic synchronization
## - Live exposure count & integration time telemetry + live N.I.N.A. 3.x JSON preview

signal save_quick_requested(tree_root: Dictionary, base_name: String)
signal save_as_requested(tree_root: Dictionary, default_filename: String)
signal load_json_requested()
signal preferred_height_updated()
signal field_clicked_for_vr_keyboard(le: LineEdit, owner_sb: SpinBox, label_text: String)
signal closed()

const MIN_POPUP_HEIGHT_PX := 540
const MAX_POPUP_HEIGHT_PX := 1960
const PREFERRED_WIDTH_PX := 1080

var _plan: Dictionary = {}
var _tree: Dictionary = {}
var _current_preset_id: String = "full_osc"
var _last_category_id: String = "camera"
var _json_preview_mode: bool = false
var _suppress_ui: bool = false
var _saved_scroll_y: int = 0
var _drag_active: bool = false
var _manual_offset: Vector2 = Vector2.ZERO

# Header & Toolbar widgets
var _hdr_title_lbl: Label
var _seq_name_le: LineEdit
var _close_btn: Button
var _telemetry_lbl: Label
var _preset_opt: OptionButton
var _apply_preset_btn: Button
var _expand_all_btn: Button
var _collapse_all_btn: Button
var _import_btn: Button
var _json_toggle_btn: Button
var _copy_json_btn: Button

# Main tall scrollable canvas + JSON preview
var _scroll: ScrollContainer
var _tree_vbox: VBoxContainer
var _json_preview_te: TextEdit

# Footer widgets
var _status_lbl: Label
var _reset_btn: Button
var _save_as_btn: Button
var _save_btn: Button


func _ready() -> void:
	visible = false
	z_index = 165
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_window_style()
	_build_shell()


func open_for_plan(plan: Dictionary, preset_id: String = "full_osc") -> void:
	_plan = plan.duplicate(true)
	_current_preset_id = preset_id
	_manual_offset = Vector2.ZERO
	_json_preview_mode = false
	_tree = NinaSequenceBuilder.build_sequence_from_plan(_plan, _current_preset_id)
	_sync_preset_selector()
	_saved_scroll_y = 0
	visible = true
	if is_inside_tree():
		pivot_offset = Vector2(size.x * 0.5, 0.0)
		modulate.a = 0.0
		scale = Vector2(0.97, 0.96)
		var tw := create_tween()
		tw.set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "modulate:a", 1.0, 0.16)
		tw.tween_property(self, "scale", Vector2.ONE, 0.18)
	_rebuild_tree_ui()
	set_editor_status(I18n.tf("nina.status_ready", [int(NinaSequenceBuilder.compute_sequence_stats(_tree)["dso_count"])]))


func load_external_nina_json(path: String) -> bool:
	if not FileAccess.file_exists(path):
		set_editor_status("File not found: " + path)
		return false
	var raw := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		set_editor_status("Invalid JSON file: " + path.get_file())
		return false
	var imported_tree := NinaSequenceBuilder.parse_nina_dict_to_tree(parsed as Dictionary)
	if imported_tree.is_empty():
		set_editor_status("Unrecognized N.I.N.A. sequence structure in " + path.get_file())
		return false
	_tree = imported_tree
	_saved_scroll_y = 0
	_rebuild_tree_ui()
	set_editor_status("Loaded N.I.N.A. sequence from %s" % path.get_file())
	return true


func get_sequence_tree() -> Dictionary:
	return _tree


func get_scroll_target() -> Control:
	if _json_preview_mode and _json_preview_te != null:
		return _json_preview_te
	return _scroll


func get_manual_offset() -> Vector2:
	return _manual_offset


func get_preferred_width_px() -> int:
	return PREFERRED_WIDTH_PX


func compute_desired_height_px() -> int:
	## Computes the dynamic stretched height of the popup window based on actual sequence content length!
	var chrome_h := 204
	if _json_preview_mode:
		return clampi(980, MIN_POPUP_HEIGHT_PX, MAX_POPUP_HEIGHT_PX)
	var content_h := 0.0
	if _tree_vbox != null and _tree_vbox.get_child_count() > 0:
		content_h = _tree_vbox.get_combined_minimum_size().y
	if content_h < 80.0 and not _tree.is_empty():
		var st := NinaSequenceBuilder.compute_sequence_stats(_tree)
		content_h = float(int(st["visible_rows"])) * 44.0
	return clampi(int(ceil(content_h)) + chrome_h, MIN_POPUP_HEIGHT_PX, MAX_POPUP_HEIGHT_PX)


func set_editor_status(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg


func apply_localization() -> void:
	if _hdr_title_lbl != null:
		_hdr_title_lbl.text = "✦ " + I18n.t("nina.editor_title", "N.I.N.A. ADVANCED SEQUENCE EDITOR")
	if _close_btn != null:
		_close_btn.text = "✕ " + I18n.t("nina.close_btn", "Close")
	if _apply_preset_btn != null:
		_apply_preset_btn.text = I18n.t("nina.load_preset", "↻ Apply Template")
	if _expand_all_btn != null:
		_expand_all_btn.text = I18n.t("nina.expand_all", "▼ Expand All")
	if _collapse_all_btn != null:
		_collapse_all_btn.text = I18n.t("nina.collapse_all", "▶ Collapse All")
	if _import_btn != null:
		_import_btn.text = I18n.t("nina.load_file", "📂 Load .json")
	if _reset_btn != null:
		_reset_btn.text = I18n.t("nina.reset_mosaic", "↺ Reset from Mosaic")
	if _save_as_btn != null:
		_save_as_btn.text = I18n.t("nina.save_as", "📁 Save As...")
	if _save_btn != null:
		_save_btn.text = I18n.t("nina.save_seq", "💾 Save N.I.N.A. Sequence")
	_refresh_telemetry_and_json_preview()


func _apply_window_style() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.018, 0.040, 0.084, 0.98)
	sb.border_color = Color(0.32, 0.90, 0.80, 0.96)
	sb.border_width_top = 2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 6
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(14)
	sb.shadow_color = Color(0.0, 0.03, 0.12, 0.80)
	sb.shadow_size = 22
	sb.shadow_offset = Vector2(0.0, 9.0)
	add_theme_stylebox_override("panel", sb)


func _build_shell() -> void:
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	# 1. Draggable Title & Sequence Name Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	hdr.mouse_filter = Control.MOUSE_FILTER_STOP
	hdr.mouse_default_cursor_shape = Control.CURSOR_MOVE
	hdr.gui_input.connect(_on_header_gui_input)

	_hdr_title_lbl = Label.new()
	_hdr_title_lbl.text = "✦ " + I18n.t("nina.editor_title", "N.I.N.A. ADVANCED SEQUENCE EDITOR")
	_hdr_title_lbl.add_theme_font_size_override("font_size", 16)
	_hdr_title_lbl.add_theme_color_override("font_color", Color(0.36, 0.96, 0.84))
	hdr.add_child(_hdr_title_lbl)

	var seq_lbl := Label.new()
	seq_lbl.text = I18n.t("nina.seq_title_lbl", "Title:")
	seq_lbl.add_theme_font_size_override("font_size", 13)
	seq_lbl.add_theme_color_override("font_color", Color(0.75, 0.88, 0.98))
	hdr.add_child(seq_lbl)

	_seq_name_le = LineEdit.new()
	_seq_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seq_name_le.placeholder_text = "Sequence Title..."
	_seq_name_le.text_changed.connect(func(txt: String):
		if not _suppress_ui and not _tree.is_empty():
			_tree["name"] = txt
			if _json_preview_mode:
				_refresh_json_preview_text()
	)
	_wire_vr_le(_seq_name_le, null, "N.I.N.A. Sequence Title")
	hdr.add_child(_seq_name_le)

	_close_btn = Button.new()
	_close_btn.text = "✕ Close"
	_close_btn.custom_minimum_size = Vector2(92, 32)
	_close_btn.pressed.connect(func():
		visible = false
		closed.emit()
	)
	hdr.add_child(_close_btn)
	root.add_child(hdr)

	# 2. Workflow Preset & View Toolbar
	var tbar := HFlowContainer.new()
	tbar.add_theme_constant_override("h_separation", 6)
	tbar.add_theme_constant_override("v_separation", 5)

	var tmpl_lbl := Label.new()
	tmpl_lbl.text = I18n.t("nina.template_lbl", "Template:")
	tmpl_lbl.add_theme_font_size_override("font_size", 12)
	tmpl_lbl.add_theme_color_override("font_color", Color(0.95, 0.80, 0.36))
	tbar.add_child(tmpl_lbl)

	_preset_opt = OptionButton.new()
	_preset_opt.custom_minimum_size = Vector2(290, 30)
	for pr in NinaSequenceBuilder.PRESETS:
		_preset_opt.add_item(str(pr["label"]))
		_preset_opt.set_item_metadata(_preset_opt.item_count - 1, str(pr["id"]))
	tbar.add_child(_preset_opt)

	_apply_preset_btn = Button.new()
	_apply_preset_btn.text = I18n.t("nina.load_preset", "↻ Apply Template")
	_apply_preset_btn.tooltip_text = "Rebuild sequence structure using the selected N.I.N.A. workflow template and current mosaic panels."
	_apply_preset_btn.pressed.connect(func():
		var idx := _preset_opt.selected
		if idx >= 0:
			_current_preset_id = str(_preset_opt.get_item_metadata(idx))
			_tree = NinaSequenceBuilder.build_sequence_from_plan(_plan, _current_preset_id)
			_saved_scroll_y = 0
			_rebuild_tree_ui()
			set_editor_status("Applied template: " + _preset_opt.get_item_text(idx))
	)
	tbar.add_child(_apply_preset_btn)

	_expand_all_btn = Button.new()
	_expand_all_btn.text = I18n.t("nina.expand_all", "▼ Expand All")
	_expand_all_btn.pressed.connect(func():
		_set_expanded_recursive(_tree, true)
		_rebuild_tree_ui()
	)
	tbar.add_child(_expand_all_btn)

	_collapse_all_btn = Button.new()
	_collapse_all_btn.text = I18n.t("nina.collapse_all", "▶ Collapse All")
	_collapse_all_btn.pressed.connect(func():
		_set_expanded_recursive(_tree, false, true)
		_saved_scroll_y = 0
		_rebuild_tree_ui()
	)
	tbar.add_child(_collapse_all_btn)

	_import_btn = Button.new()
	_import_btn.text = I18n.t("nina.load_file", "📂 Load .json")
	_import_btn.tooltip_text = "Open an existing N.I.N.A. .json sequence file into the visual editor."
	_import_btn.pressed.connect(func(): load_json_requested.emit())
	tbar.add_child(_import_btn)

	_json_toggle_btn = Button.new()
	_json_toggle_btn.toggle_mode = true
	_json_toggle_btn.text = "{ } JSON Preview"
	_json_toggle_btn.toggled.connect(func(on: bool):
		_json_preview_mode = on
		_scroll.visible = not on
		_json_preview_te.visible = on
		_copy_json_btn.visible = on
		if on:
			_refresh_json_preview_text()
		_notify_height_changed()
	)
	tbar.add_child(_json_toggle_btn)

	_copy_json_btn = Button.new()
	_copy_json_btn.text = "📋 Copy JSON"
	_copy_json_btn.visible = false
	_copy_json_btn.pressed.connect(func():
		_refresh_json_preview_text()
		DisplayServer.clipboard_set(_json_preview_te.text)
		set_editor_status("Copied N.I.N.A. 3.x JSON to clipboard (%d chars)." % _json_preview_te.text.length())
	)
	tbar.add_child(_copy_json_btn)

	root.add_child(tbar)

	# 3. Live Sequence Telemetry Strip
	var tele_panel := PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color(0.04, 0.09, 0.16, 0.92)
	tsb.border_color = Color(0.24, 0.62, 0.86, 0.70)
	tsb.set_border_width_all(1)
	tsb.set_corner_radius_all(6)
	tsb.content_margin_left = 10; tsb.content_margin_right = 10
	tsb.content_margin_top = 4; tsb.content_margin_bottom = 4
	tele_panel.add_theme_stylebox_override("panel", tsb)

	_telemetry_lbl = Label.new()
	_telemetry_lbl.add_theme_font_size_override("font_size", 12)
	_telemetry_lbl.add_theme_color_override("font_color", Color(0.56, 0.96, 0.88))
	tele_panel.add_child(_telemetry_lbl)
	root.add_child(tele_panel)

	# 4. Tall Stretching Scrollable Sequence Canvas
	_scroll = ScrollContainer.new()
	_scroll.name = "NinaSequenceScroll"
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	_tree_vbox = VBoxContainer.new()
	_tree_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree_vbox.add_theme_constant_override("separation", 8)
	_scroll.add_child(_tree_vbox)
	root.add_child(_scroll)

	_json_preview_te = TextEdit.new()
	_json_preview_te.visible = false
	_json_preview_te.editable = false
	_json_preview_te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_json_preview_te.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_json_preview_te.add_theme_font_size_override("font_size", 12)
	root.add_child(_json_preview_te)

	# 5. Footer Action Bar
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)

	_status_lbl = Label.new()
	_status_lbl.text = "Ready."
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.clip_text = true
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	foot.add_child(_status_lbl)

	_reset_btn = Button.new()
	_reset_btn.text = I18n.t("nina.reset_mosaic", "↺ Reset from Mosaic")
	_reset_btn.custom_minimum_size = Vector2(148, 38)
	_reset_btn.pressed.connect(func():
		_tree = NinaSequenceBuilder.build_sequence_from_plan(_plan, _current_preset_id)
		_saved_scroll_y = 0
		_rebuild_tree_ui()
		set_editor_status("Reset sequence from active mosaic plan.")
	)
	foot.add_child(_reset_btn)

	_save_as_btn = Button.new()
	_save_as_btn.text = I18n.t("nina.save_as", "📁 Save As...")
	_save_as_btn.custom_minimum_size = Vector2(132, 38)
	_save_as_btn.pressed.connect(func():
		var base := MosaicSerializer.sanitize_filename(str(_plan.get("name", _tree.get("name", "mosaic"))))
		save_as_requested.emit(_tree, "%s.nina.json" % base)
	)
	foot.add_child(_save_as_btn)

	_save_btn = Button.new()
	_save_btn.text = I18n.t("nina.save_seq", "💾 Save N.I.N.A. Sequence")
	_save_btn.custom_minimum_size = Vector2(215, 38)
	var sv_n := StyleBoxFlat.new()
	sv_n.bg_color = Color(0.09, 0.44, 0.32, 0.98)
	sv_n.border_color = Color(0.36, 0.98, 0.74, 1.0)
	sv_n.set_border_width_all(2)
	sv_n.set_corner_radius_all(6)
	sv_n.set_content_margin_all(6)
	var sv_h := sv_n.duplicate()
	sv_h.bg_color = Color(0.14, 0.58, 0.42, 1.0)
	_save_btn.add_theme_stylebox_override("normal", sv_n)
	_save_btn.add_theme_stylebox_override("hover", sv_h)
	_save_btn.add_theme_stylebox_override("pressed", sv_h)
	_save_btn.pressed.connect(func():
		var base := str(_plan.get("name", _tree.get("name", "mosaic")))
		save_quick_requested.emit(_tree, base)
	)
	foot.add_child(_save_btn)

	root.add_child(foot)


func _on_header_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_drag_active = mb.pressed
	elif ev is InputEventMouseMotion and _drag_active:
		var mm := ev as InputEventMouseMotion
		_manual_offset += mm.relative
		position += mm.relative


func _sync_preset_selector() -> void:
	if _preset_opt == null:
		return
	for i in range(_preset_opt.item_count):
		if str(_preset_opt.get_item_metadata(i)) == _current_preset_id:
			_preset_opt.selected = i
			return


func _set_expanded_recursive(node: Dictionary, exp_on: bool, keep_root_areas_open: bool = false) -> void:
	var tid := str(node.get("type_id", ""))
	if keep_root_areas_open and tid in ["SequenceRootContainer", "TargetAreaContainer"]:
		node["expanded"] = true
	else:
		node["expanded"] = exp_on
	for child in node.get("items", []):
		if typeof(child) == TYPE_DICTIONARY and str(child.get("kind", "")) == "container":
			_set_expanded_recursive(child, exp_on, keep_root_areas_open)


# --- Dynamic Sequence Tree UI Builder ---

func _rebuild_tree_ui() -> void:
	if _tree_vbox == null:
		return
	if _scroll != null and _tree_vbox.get_child_count() > 0:
		_saved_scroll_y = _scroll.scroll_vertical

	for ch in _tree_vbox.get_children():
		_tree_vbox.remove_child(ch)
		ch.queue_free()

	if _tree.is_empty():
		return

	_suppress_ui = true
	if _seq_name_le != null:
		_seq_name_le.text = str(_tree.get("name", "Skyframes Sequence"))
	_suppress_ui = false

	var root_tid := str(_tree.get("type_id", ""))
	if root_tid == "SequenceRootContainer":
		# Render root-level global Triggers / Conditions strip if any + Start/Target/End areas cleanly
		_tree_vbox.add_child(_build_container_card(_tree, [], -1, 0, true))
	else:
		_tree_vbox.add_child(_build_container_card(_tree, [], -1, 0, true))

	_refresh_telemetry_and_json_preview()
	call_deferred("_post_rebuild_adjust")


func _post_rebuild_adjust() -> void:
	if _scroll != null:
		_scroll.scroll_vertical = maxi(0, _saved_scroll_y)
	_notify_height_changed()


func _notify_height_changed() -> void:
	preferred_height_updated.emit()


func _refresh_telemetry_and_json_preview() -> void:
	if _telemetry_lbl != null and not _tree.is_empty():
		var st := NinaSequenceBuilder.compute_sequence_stats(_tree)
		_telemetry_lbl.text = "%d DSO Panels  |  %d Total Exposures  |  Est. Shutter Time: %s  |  %d Instructions • %d Loop Conditions • %d Triggers" % [
			int(st["dso_count"]),
			int(st["total_exposures"]),
			NinaSequenceBuilder.format_duration_hms(float(st["total_exposure_sec"])),
			int(st["block_count"]),
			int(st["condition_count"]),
			int(st["trigger_count"]),
		]
	if _json_preview_mode:
		_refresh_json_preview_text()


func _refresh_json_preview_text() -> void:
	if _json_preview_te != null and not _tree.is_empty():
		var compiled := NinaSequenceBuilder.compile_to_nina_dict(_tree)
		_json_preview_te.text = JSON.stringify(compiled, "  ")


func _container_accent_color(type_id: String) -> Color:
	match type_id:
		"StartAreaContainer": return Color(0.96, 0.72, 0.26)
		"TargetAreaContainer": return Color(0.28, 0.80, 1.00)
		"DeepSkyObjectContainer": return Color(0.24, 0.92, 0.68)
		"EndAreaContainer": return Color(0.76, 0.52, 0.98)
		"ParallelContainer": return Color(0.36, 0.86, 0.96)
		"ConditionalContainer", "PU_IfContainer", "PU_OnceSafe": return Color(0.98, 0.60, 0.34)
		"SequenceRootContainer": return Color(0.30, 0.64, 0.90)
	return Color(0.42, 0.68, 0.96)


func _build_container_card(node: Dictionary, parent_arr: Array, idx_in_parent: int, depth: int, is_root: bool = false) -> Control:
	var tid := str(node.get("type_id", "SequentialContainer"))
	var spec := NinaSequenceBuilder.get_block_spec(tid)
	var accent := _container_accent_color(tid)
	var is_exp := bool(node.get("expanded", true))
	var is_en := bool(node.get("enabled", true))
	var is_fixed_area := is_root or (tid in ["StartAreaContainer", "TargetAreaContainer", "EndAreaContainer"])

	var card := PanelContainer.new()
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.028 + float(mini(depth, 3)) * 0.008, 0.056 + float(mini(depth, 3)) * 0.010, 0.110 + float(mini(depth, 3)) * 0.012, 0.94)
	csb.border_color = Color(accent.r, accent.g, accent.b, 0.88 if is_en else 0.35)
	csb.border_width_left = 4 if not is_root else 2
	csb.border_width_top = 2 if not is_root else 1
	csb.border_width_right = 1
	csb.border_width_bottom = 1
	csb.set_corner_radius_all(8)
	csb.content_margin_left = 10 if depth > 0 else 8
	csb.content_margin_right = 8
	csb.content_margin_top = 7
	csb.content_margin_bottom = 7
	card.add_theme_stylebox_override("panel", csb)
	card.modulate = Color(1, 1, 1, 1.0 if is_en else 0.58)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	# --- Container Header Bar ---
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)

	var exp_btn := Button.new()
	exp_btn.text = "▼" if is_exp else "▶"
	exp_btn.custom_minimum_size = Vector2(28, 26)
	exp_btn.tooltip_text = "Expand / Collapse container"
	exp_btn.pressed.connect(func():
		node["expanded"] = not bool(node.get("expanded", true))
		_rebuild_tree_ui()
	)
	hdr.add_child(exp_btn)

	if not is_fixed_area:
		var en_cb := CheckBox.new()
		en_cb.button_pressed = is_en
		en_cb.tooltip_text = "Enable / Include container in exported N.I.N.A. sequence"
		en_cb.toggled.connect(func(on: bool):
			node["enabled"] = on
			card.modulate = Color(1, 1, 1, 1.0 if on else 0.58)
			_refresh_telemetry_and_json_preview()
		)
		hdr.add_child(en_cb)

	var icon_lbl := Label.new()
	icon_lbl.text = str(spec.get("icon", "▤"))
	icon_lbl.add_theme_font_size_override("font_size", 15)
	icon_lbl.add_theme_color_override("font_color", accent)
	hdr.add_child(icon_lbl)

	if is_fixed_area:
		var fixed_lbl := Label.new()
		var item_cnt := (node.get("items", []) as Array).size()
		fixed_lbl.text = "%s  (%d)" % [str(node.get("name", spec.get("label", tid))).to_upper(), item_cnt]
		fixed_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fixed_lbl.add_theme_font_size_override("font_size", 14)
		fixed_lbl.add_theme_color_override("font_color", accent)
		hdr.add_child(fixed_lbl)
	else:
		var name_le := LineEdit.new()
		name_le.text = str(node.get("name", spec.get("label", tid)))
		name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_le.custom_minimum_size = Vector2(150, 26)
		name_le.text_changed.connect(func(txt: String):
			node["name"] = txt
			if tid == "DeepSkyObjectContainer" and typeof(node.get("target", null)) == TYPE_DICTIONARY:
				(node["target"] as Dictionary)["target_name"] = txt
			if _json_preview_mode:
				_refresh_json_preview_text()
		)
		_wire_vr_le(name_le, null, "Container Name")
		hdr.add_child(name_le)

	# Inline container fields (e.g. ConditionalContainer Predicate, LinkedTemplateContainer path)
	var c_fields: Array = spec.get("fields", [])
	if not c_fields.is_empty():
		var cf_box := HBoxContainer.new()
		cf_box.add_theme_constant_override("separation", 4)
		_populate_param_controls(cf_box, node, c_fields)
		hdr.add_child(cf_box)

	# Strategy toggle for generic containers
	if tid in ["SequentialContainer", "ParallelContainer"]:
		var strat_opt := OptionButton.new()
		strat_opt.add_item("Sequential")
		strat_opt.add_item("Parallel")
		strat_opt.selected = 1 if str(node.get("strategy", "Sequential")) == "Parallel" else 0
		strat_opt.item_selected.connect(func(si: int):
			node["strategy"] = "Parallel" if si == 1 else "Sequential"
			node["type_id"] = "ParallelContainer" if si == 1 else "SequentialContainer"
			_refresh_telemetry_and_json_preview()
		)
		hdr.add_child(strat_opt)

	# Bulk Sync button on every DeepSkyObjectContainer!
	if tid == "DeepSkyObjectContainer":
		var sync_btn := Button.new()
		sync_btn.text = I18n.t("nina.apply_all_panels", "⇄ Apply to All Panels")
		sync_btn.tooltip_text = "Copy this panel's Loop Conditions, Triggers, and Instructions to all other mosaic panels (keeping each panel's own RA/Dec/PA)."
		sync_btn.add_theme_color_override("font_color", Color(0.42, 1.0, 0.78))
		sync_btn.pressed.connect(func():
			var n_upd := NinaSequenceBuilder.apply_panel_to_all_dso_panels(_tree, str(node.get("uid", "")))
			_rebuild_tree_ui()
			set_editor_status(I18n.tf("nina.synced_panels_status", [n_upd]))
		)
		hdr.add_child(sync_btn)

	# Container Move / Duplicate / Delete buttons
	if not is_fixed_area and idx_in_parent >= 0:
		_append_list_manipulation_buttons(hdr, parent_arr, idx_in_parent, true)

	vb.add_child(hdr)

	# Collapsed summary badge
	if not is_exp:
		if tid == "DeepSkyObjectContainer" and typeof(node.get("target", null)) == TYPE_DICTIONARY:
			var ctgt: Dictionary = node["target"]
			var sum_lbl := Label.new()
			sum_lbl.text = "    RA %s  |  Dec %s  |  PA %.1f°  |  %d blocks, %d loops, %d triggers" % [
				AstroMath.format_ra_hms(float(ctgt.get("ra_deg", 0.0))),
				AstroMath.format_dec_dms(float(ctgt.get("dec_deg", 0.0))),
				float(ctgt.get("pa_deg", 0.0)),
				(node.get("items", []) as Array).size(),
				(node.get("conditions", []) as Array).size(),
				(node.get("triggers", []) as Array).size(),
			]
			sum_lbl.add_theme_font_size_override("font_size", 11)
			sum_lbl.add_theme_color_override("font_color", Color(0.64, 0.86, 0.94))
			vb.add_child(sum_lbl)
		return card

	# --- DSO Target Coordinates Editor Bar ---
	if tid == "DeepSkyObjectContainer":
		vb.add_child(_build_dso_target_bar(node))

	# --- Loop Conditions & Triggers Sub-Strips (shown on non-root containers, or root if populated) ---
	var show_cond_trig := (not is_root) or (tid == "SequentialContainer") or not (node.get("conditions", []) as Array).is_empty() or not (node.get("triggers", []) as Array).is_empty()
	if show_cond_trig and tid != "SequenceRootContainer":
		vb.add_child(_build_conditions_section(node))
		vb.add_child(_build_triggers_section(node))
	elif tid == "SequenceRootContainer":
		# Root global triggers (e.g. safety / failure notifications)
		vb.add_child(_build_triggers_section(node, "Global Triggers:"))

	# --- Child Instructions & Nested Containers ---
	var items_arr: Array = node.get("items", [])
	var items_vb := VBoxContainer.new()
	items_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	items_vb.add_theme_constant_override("separation", 5)

	for i in range(items_arr.size()):
		var child = items_arr[i]
		if typeof(child) != TYPE_DICTIONARY:
			continue
		var cdict := child as Dictionary
		if str(cdict.get("kind", "item")) == "container":
			items_vb.add_child(_build_container_card(cdict, items_arr, i, depth + 1, false))
		else:
			items_vb.add_child(_build_instruction_row(cdict, items_arr, i))

	vb.add_child(items_vb)

	# --- Add Block Bar at Bottom of Container ---
	if tid != "SequenceRootContainer":
		vb.add_child(_build_add_block_bar(node))

	return card


func _build_dso_target_bar(dso_node: Dictionary) -> Control:
	if not dso_node.has("target") or typeof(dso_node["target"]) != TYPE_DICTIONARY:
		dso_node["target"] = { "target_name": str(dso_node.get("name", "Target")), "ra_deg": 0.0, "dec_deg": 0.0, "pa_deg": 0.0 }
	var tgt: Dictionary = dso_node["target"]

	var bar := PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.02, 0.11, 0.12, 0.90)
	bsb.border_color = Color(0.22, 0.72, 0.58, 0.65)
	bsb.set_border_width_all(1)
	bsb.set_corner_radius_all(5)
	bsb.set_content_margin_all(5)
	bar.add_theme_stylebox_override("panel", bsb)

	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 4)
	bar.add_child(row)

	var hms_lbl := Label.new()
	var update_hms_lbl := func():
		hms_lbl.text = "🎯 %s  |  %s" % [
			AstroMath.format_ra_hms(float(tgt.get("ra_deg", 0.0))),
			AstroMath.format_dec_dms(float(tgt.get("dec_deg", 0.0))),
		]
	update_hms_lbl.call()
	hms_lbl.add_theme_font_size_override("font_size", 12)
	hms_lbl.add_theme_color_override("font_color", Color(0.46, 0.98, 0.82))
	row.add_child(hms_lbl)

	var sync_inherited_children := func():
		NinaSequenceBuilder._adapt_cloned_item_to_target(
			dso_node,
			str(dso_node.get("panel_id", "")),
			float(tgt.get("ra_deg", 0.0)),
			float(tgt.get("dec_deg", 0.0)),
			float(tgt.get("pa_deg", 0.0))
		)
		update_hms_lbl.call()
		_refresh_telemetry_and_json_preview()

	row.add_child(_tiny_lbl("RA°:"))
	var ra_sb := _make_num_sb(0.0, 360.0, 0.01, float(tgt.get("ra_deg", 0.0)), "Target RA (°)")
	ra_sb.value_changed.connect(func(v: float):
		tgt["ra_deg"] = v
		sync_inherited_children.call()
	)
	row.add_child(ra_sb)

	row.add_child(_tiny_lbl("Dec°:"))
	var dec_sb := _make_num_sb(-90.0, 90.0, 0.01, float(tgt.get("dec_deg", 0.0)), "Target Dec (°)")
	dec_sb.value_changed.connect(func(v: float):
		tgt["dec_deg"] = v
		sync_inherited_children.call()
	)
	row.add_child(dec_sb)

	row.add_child(_tiny_lbl("PA°:"))
	var pa_sb := _make_num_sb(0.0, 360.0, 0.1, float(tgt.get("pa_deg", 0.0)), "Target Position Angle (°)")
	pa_sb.value_changed.connect(func(v: float):
		tgt["pa_deg"] = v
		sync_inherited_children.call()
	)
	row.add_child(pa_sb)

	return bar


func _build_conditions_section(cont_node: Dictionary) -> Control:
	var conds: Array = cont_node.get("conditions", [])
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)

	for i in range(conds.size()):
		var c = conds[i]
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var cdict := c as Dictionary
		var spec := NinaSequenceBuilder.get_condition_spec(str(cdict.get("type_id", "")))
		vb.add_child(_build_subentity_row(cdict, spec, conds, i, Color(0.96, 0.78, 0.30), "LOOP"))

	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 5)
	var lbl := _tiny_lbl("🔁 Loop Conditions:")
	lbl.add_theme_color_override("font_color", Color(0.95, 0.80, 0.38))
	add_row.add_child(lbl)

	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(230, 25)
	for cid in NinaSequenceBuilder.get_all_condition_ids():
		var cs := NinaSequenceBuilder.get_condition_spec(cid)
		opt.add_item("%s %s" % [str(cs.get("icon", "🔁")), str(cs.get("label", cid))])
		opt.set_item_metadata(opt.item_count - 1, cid)
	add_row.add_child(opt)

	var add_btn := Button.new()
	add_btn.text = "+ Condition"
	add_btn.pressed.connect(func():
		if opt.selected >= 0:
			var cid := str(opt.get_item_metadata(opt.selected))
			conds.append(NinaSequenceBuilder.create_condition(cid))
			_rebuild_tree_ui()
	)
	add_row.add_child(add_btn)
	vb.add_child(add_row)
	return vb


func _build_triggers_section(cont_node: Dictionary, custom_prefix: String = "⚡ Triggers:") -> Control:
	var trigs: Array = cont_node.get("triggers", [])
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)

	for i in range(trigs.size()):
		var tr = trigs[i]
		if typeof(tr) != TYPE_DICTIONARY:
			continue
		var tdict := tr as Dictionary
		var spec := NinaSequenceBuilder.get_trigger_spec(str(tdict.get("type_id", "")))
		vb.add_child(_build_subentity_row(tdict, spec, trigs, i, Color(0.46, 0.84, 1.0), "TRIG"))

	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 5)
	var lbl := _tiny_lbl(custom_prefix)
	lbl.add_theme_color_override("font_color", Color(0.52, 0.86, 1.0))
	add_row.add_child(lbl)

	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(230, 25)
	for tid in NinaSequenceBuilder.get_all_trigger_ids():
		var ts := NinaSequenceBuilder.get_trigger_spec(tid)
		opt.add_item("%s %s" % [str(ts.get("icon", "⚡")), str(ts.get("label", tid))])
		opt.set_item_metadata(opt.item_count - 1, tid)
	add_row.add_child(opt)

	var add_btn := Button.new()
	add_btn.text = "+ Trigger"
	add_btn.pressed.connect(func():
		if opt.selected >= 0:
			var tid := str(opt.get_item_metadata(opt.selected))
			trigs.append(NinaSequenceBuilder.create_trigger(tid))
			_rebuild_tree_ui()
	)
	add_row.add_child(add_btn)
	vb.add_child(add_row)
	return vb


func _build_subentity_row(entity: Dictionary, spec: Dictionary, parent_arr: Array, idx: int, accent: Color, badge_txt: String) -> Control:
	var panel := PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.045, 0.082, 0.145, 0.90)
	psb.border_color = Color(accent.r, accent.g, accent.b, 0.65)
	psb.border_width_left = 3
	psb.border_width_top = 1; psb.border_width_right = 1; psb.border_width_bottom = 1
	psb.set_corner_radius_all(5)
	psb.content_margin_left = 7; psb.content_margin_right = 6
	psb.content_margin_top = 3; psb.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", psb)
	panel.modulate = Color(1, 1, 1, 1.0 if bool(entity.get("enabled", true)) else 0.52)

	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 4)
	panel.add_child(row)

	var en_cb := CheckBox.new()
	en_cb.button_pressed = bool(entity.get("enabled", true))
	en_cb.toggled.connect(func(on: bool):
		entity["enabled"] = on
		panel.modulate = Color(1, 1, 1, 1.0 if on else 0.52)
		_refresh_telemetry_and_json_preview()
	)
	row.add_child(en_cb)

	var title_lbl := Label.new()
	title_lbl.text = "[%s] %s %s" % [badge_txt, str(spec.get("icon", "•")), str(spec.get("label", entity.get("type_id", "")))]
	title_lbl.add_theme_font_size_override("font_size", 12)
	title_lbl.add_theme_color_override("font_color", accent)
	row.add_child(title_lbl)

	_populate_param_controls(row, entity, spec.get("fields", []))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.custom_minimum_size = Vector2(8, 1)
	row.add_child(spacer)

	_append_list_manipulation_buttons(row, parent_arr, idx, false)
	return panel


func _build_instruction_row(item: Dictionary, parent_arr: Array, idx: int) -> Control:
	var tid := str(item.get("type_id", "Annotation"))
	var spec := NinaSequenceBuilder.get_block_spec(tid)
	var is_en := bool(item.get("enabled", true))

	var panel := PanelContainer.new()
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.052, 0.096, 0.168, 0.93)
	psb.border_color = Color(0.26, 0.56, 0.82, 0.72)
	psb.border_width_left = 3
	psb.border_width_top = 1; psb.border_width_right = 1; psb.border_width_bottom = 1
	psb.set_corner_radius_all(5)
	psb.content_margin_left = 8; psb.content_margin_right = 6
	psb.content_margin_top = 4; psb.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", psb)
	panel.modulate = Color(1, 1, 1, 1.0 if is_en else 0.52)

	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 4)
	panel.add_child(row)

	var en_cb := CheckBox.new()
	en_cb.button_pressed = is_en
	en_cb.tooltip_text = "Enable / Include instruction"
	en_cb.toggled.connect(func(on: bool):
		item["enabled"] = on
		panel.modulate = Color(1, 1, 1, 1.0 if on else 0.52)
		_refresh_telemetry_and_json_preview()
	)
	row.add_child(en_cb)

	var lbl := Label.new()
	lbl.text = "%s %s" % [str(spec.get("icon", "▶")), str(spec.get("label", tid))]
	lbl.custom_minimum_size = Vector2(165, 0)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.95, 1.0))
	row.add_child(lbl)

	_populate_param_controls(row, item, spec.get("fields", []))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.custom_minimum_size = Vector2(8, 1)
	row.add_child(spacer)

	# Error Behavior & Retries compact controls
	var err_opt := OptionButton.new()
	err_opt.tooltip_text = "Instruction Error Behavior"
	for eb in NinaSequenceBuilder.ERROR_BEHAVIORS:
		err_opt.add_item(eb)
	err_opt.selected = clampi(int(item.get("error_behavior", 0)), 0, err_opt.item_count - 1)
	err_opt.item_selected.connect(func(ei: int):
		item["error_behavior"] = ei
		if _json_preview_mode:
			_refresh_json_preview_text()
	)
	row.add_child(err_opt)

	_append_list_manipulation_buttons(row, parent_arr, idx, true)
	return panel


func _populate_param_controls(host: Control, entity: Dictionary, fields: Array) -> void:
	if not entity.has("params") or typeof(entity["params"]) != TYPE_DICTIONARY:
		entity["params"] = {}
	var params: Dictionary = entity["params"]

	for f in fields:
		if typeof(f) != TYPE_DICTIONARY:
			continue
		var key := str(f["key"])
		var flbl := str(f.get("label", key))
		var ftype := str(f.get("type", "string"))
		var cur_val = params.get(key, f.get("default", ""))

		if ftype == "bool":
			var cb := CheckBox.new()
			cb.text = flbl
			cb.button_pressed = bool(cur_val)
			cb.add_theme_font_size_override("font_size", 11)
			cb.toggled.connect(func(on: bool):
				params[key] = on
				_refresh_telemetry_and_json_preview()
			)
			host.add_child(cb)
		elif ftype == "enum":
			host.add_child(_tiny_lbl(flbl))
			var opt := OptionButton.new()
			var opts: Array = f.get("options", [])
			var sel_i := 0
			for oi in range(opts.size()):
				var o_str := str(opts[oi])
				opt.add_item(o_str)
				if o_str == str(cur_val):
					sel_i = oi
			if opt.item_count > 0:
				opt.selected = sel_i
			opt.item_selected.connect(func(ni: int):
				params[key] = opt.get_item_text(ni)
				_refresh_telemetry_and_json_preview()
			)
			host.add_child(opt)
		elif ftype == "int":
			host.add_child(_tiny_lbl(flbl))
			var sb := _make_num_sb(
				float(f.get("min", 0)),
				float(f.get("max", 99999)),
				float(f.get("step", 1)),
				float(cur_val),
				"%s (%s)" % [str(entity.get("name", "")), flbl]
			)
			sb.value_changed.connect(func(v: float):
				params[key] = int(round(v))
				_refresh_telemetry_and_json_preview()
			)
			host.add_child(sb)
		elif ftype == "float":
			host.add_child(_tiny_lbl(flbl))
			var sb_f := _make_num_sb(
				float(f.get("min", -99999.0)),
				float(f.get("max", 99999.0)),
				float(f.get("step", 0.5)),
				float(cur_val),
				"%s (%s)" % [str(entity.get("name", "")), flbl]
			)
			sb_f.value_changed.connect(func(v: float):
				params[key] = v
				_refresh_telemetry_and_json_preview()
			)
			host.add_child(sb_f)
		else:
			host.add_child(_tiny_lbl(flbl))
			var le := LineEdit.new()
			le.text = str(cur_val)
			le.custom_minimum_size = Vector2(float(f.get("width", 160)), 25)
			le.text_changed.connect(func(txt: String):
				params[key] = txt
				if _json_preview_mode:
					_refresh_json_preview_text()
			)
			_wire_vr_le(le, null, "%s %s" % [str(entity.get("name", "")), flbl])
			host.add_child(le)


func _build_add_block_bar(cont_node: Dictionary) -> Control:
	var items_arr: Array = cont_node.get("items", [])
	var tid := str(cont_node.get("type_id", ""))

	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 6)
	bar.add_theme_constant_override("v_separation", 4)

	var add_lbl := _tiny_lbl("+ Add N.I.N.A. Block:")
	add_lbl.add_theme_color_override("font_color", Color(0.46, 0.96, 0.78))
	bar.add_child(add_lbl)

	var cat_opt := OptionButton.new()
	cat_opt.custom_minimum_size = Vector2(185, 26)
	var cat_sel := 0
	for ci in range(NinaSequenceBuilder.CATEGORIES.size()):
		var cat: Dictionary = NinaSequenceBuilder.CATEGORIES[ci]
		cat_opt.add_item(str(cat["label"]))
		cat_opt.set_item_metadata(ci, str(cat["id"]))
		if str(cat["id"]) == _last_category_id:
			cat_sel = ci
	cat_opt.selected = cat_sel
	bar.add_child(cat_opt)

	var blk_opt := OptionButton.new()
	blk_opt.custom_minimum_size = Vector2(245, 26)
	bar.add_child(blk_opt)

	var populate_blocks := func(cat_id: String):
		blk_opt.clear()
		for bid in NinaSequenceBuilder.get_addable_block_ids(cat_id):
			var bs := NinaSequenceBuilder.get_block_spec(bid)
			blk_opt.add_item("%s %s" % [str(bs.get("icon", "▶")), str(bs.get("label", bid))])
			blk_opt.set_item_metadata(blk_opt.item_count - 1, bid)
	populate_blocks.call(_last_category_id)

	cat_opt.item_selected.connect(func(ci: int):
		var cid := str(cat_opt.get_item_metadata(ci))
		_last_category_id = cid
		populate_blocks.call(cid)
	)

	var add_btn := Button.new()
	add_btn.text = I18n.t("nina.add_block_btn", "+ Insert Block")
	add_btn.pressed.connect(func():
		if blk_opt.selected >= 0:
			var bid := str(blk_opt.get_item_metadata(blk_opt.selected))
			var created := NinaSequenceBuilder.create_block(bid)
			if bid == "DeepSkyObjectContainer":
				created["target"] = {
					"target_name": "New DSO Target",
					"ra_deg": float(_plan.get("center_ra_deg", 0.0)),
					"dec_deg": float(_plan.get("center_dec_deg", 0.0)),
					"pa_deg": float(_plan.get("pa_deg", 0.0)),
				}
			items_arr.append(created)
			_rebuild_tree_ui()
			set_editor_status("Added block: " + str(created.get("name", bid)))
	)
	bar.add_child(add_btn)

	if tid in ["TargetAreaContainer", "SequentialContainer"]:
		var add_dso_btn := Button.new()
		add_dso_btn.text = "+ DSO Target"
		add_dso_btn.tooltip_text = "Append a new Deep Sky Object Target container"
		add_dso_btn.pressed.connect(func():
			var dso := NinaSequenceBuilder.create_block("DeepSkyObjectContainer", {}, "Extra DSO Target")
			dso["target"] = {
				"target_name": "Extra DSO Target",
				"ra_deg": float(_plan.get("center_ra_deg", 0.0)),
				"dec_deg": float(_plan.get("center_dec_deg", 0.0)),
				"pa_deg": float(_plan.get("pa_deg", 0.0)),
			}
			(dso["items"] as Array).append(NinaSequenceBuilder.create_block("CenterAndRotate", { "Inherited": true }))
			(dso["items"] as Array).append(NinaSequenceBuilder.create_block("SmartExposure"))
			items_arr.append(dso)
			_rebuild_tree_ui()
		)
		bar.add_child(add_dso_btn)

	return bar


func _append_list_manipulation_buttons(host: Control, arr: Array, idx: int, allow_dup: bool) -> void:
	var up_b := Button.new()
	up_b.text = "▲"
	up_b.custom_minimum_size = Vector2(26, 24)
	up_b.disabled = (idx <= 0)
	up_b.tooltip_text = "Move Up"
	up_b.pressed.connect(func():
		if idx > 0 and idx < arr.size():
			var tmp = arr[idx - 1]
			arr[idx - 1] = arr[idx]
			arr[idx] = tmp
			_rebuild_tree_ui()
	)
	host.add_child(up_b)

	var dn_b := Button.new()
	dn_b.text = "▼"
	dn_b.custom_minimum_size = Vector2(26, 24)
	dn_b.disabled = (idx >= arr.size() - 1)
	dn_b.tooltip_text = "Move Down"
	dn_b.pressed.connect(func():
		if idx >= 0 and idx < arr.size() - 1:
			var tmp = arr[idx + 1]
			arr[idx + 1] = arr[idx]
			arr[idx] = tmp
			_rebuild_tree_ui()
	)
	host.add_child(dn_b)

	if allow_dup:
		var dup_b := Button.new()
		dup_b.text = "⧉"
		dup_b.custom_minimum_size = Vector2(28, 24)
		dup_b.tooltip_text = "Duplicate Block"
		dup_b.pressed.connect(func():
			if idx >= 0 and idx < arr.size() and typeof(arr[idx]) == TYPE_DICTIONARY:
				var cloned := NinaSequenceBuilder.clone_node_with_fresh_uids(arr[idx] as Dictionary)
				arr.insert(idx + 1, cloned)
				_rebuild_tree_ui()
		)
		host.add_child(dup_b)

	var del_b := Button.new()
	del_b.text = "✕"
	del_b.custom_minimum_size = Vector2(28, 24)
	del_b.tooltip_text = "Remove Block"
	del_b.add_theme_color_override("font_color", Color(1.0, 0.50, 0.52))
	del_b.pressed.connect(func():
		if idx >= 0 and idx < arr.size():
			arr.remove_at(idx)
			_rebuild_tree_ui()
	)
	host.add_child(del_b)


func _tiny_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.72, 0.86, 0.98))
	return l


func _make_num_sb(mn: float, mx: float, stp: float, val: float, field_title: String) -> SpinBox:
	var sb := SpinBox.new()
	sb.min_value = mn
	sb.max_value = mx
	sb.step = stp
	sb.value = val
	sb.custom_minimum_size = Vector2(76, 25)
	_wire_vr_le(sb.get_line_edit(), sb, field_title)
	return sb


func _wire_vr_le(le: LineEdit, owner_sb: SpinBox, field_title: String) -> void:
	if le == null:
		return
	le.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				field_clicked_for_vr_keyboard.emit(le, owner_sb, field_title)
	)
