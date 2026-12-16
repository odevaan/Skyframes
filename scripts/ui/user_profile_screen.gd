class_name UserProfileScreen
extends PanelContainer

## VR & Desktop Local User Profile Selector & Creator.
## Appears on startup (after the Beholder load card) and anytime the user clicks "Switch User" in Settings.
## Supports choosing an existing profile, creating a new profile with Name + custom or preset Profile Picture,
## editing/deleting profiles, instant EN/FI switching, and built-in VR QWERTY Keyboard + VR File Browser.

signal profile_selected(user_id: String)
signal profile_created_and_selected(user_id: String)
signal close_requested()
signal exit_requested()

var _profile_mgr: UserProfileManager
var _allow_cancel: bool = false
var _editing_user_id: String = ""
var _selected_preset: String = "beholder_emblem"
var _selected_custom_pic_path: String = ""

var _overlay_root: Control
var _vr_keyboard: VrKeyboard
var _vr_file_browser: VrFileBrowser
var _hover_le_style: StyleBoxFlat

var _title_lbl: Label
var _subtitle_lbl: Label
var _existing_hdr: Label
var _profiles_vbox: VBoxContainer
var _back_btn: Button
var _exit_btn: Button
var _en_btn: Button
var _fi_btn: Button

var _form_hdr: Label
var _avatar_preview: TextureRect
var _name_lbl: Label
var _name_le: LineEdit
var _pic_lbl: Label
var _choose_pic_btn: Button
var _preset_btns: Dictionary = {} # preset_id -> Button
var _legacy_cb: CheckBox
var _submit_btn: Button
var _cancel_edit_btn: Button
var _form_status_lbl: Label


func _init() -> void:
	name = "UserProfileScreen"
	_apply_theme()
	_build_ui()
	_build_overlays()
	apply_localization()


func setup(mgr: UserProfileManager, allow_cancel: bool = false) -> void:
	_profile_mgr = mgr
	_allow_cancel = allow_cancel
	if _back_btn != null:
		_back_btn.visible = allow_cancel
	_reset_form()


func refresh_profiles() -> void:
	if _profiles_vbox == null or _profile_mgr == null:
		return
	for ch in _profiles_vbox.get_children():
		_profiles_vbox.remove_child(ch)
		ch.queue_free()

	if _profile_mgr.users.is_empty():
		var empty := Label.new()
		empty.text = I18n.t("profile.empty_hint")
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", Color(0.74, 0.86, 0.96))
		empty.add_theme_font_size_override("font_size", 14)
		_profiles_vbox.add_child(empty)
		if _legacy_cb != null:
			_legacy_cb.visible = _profile_mgr.has_legacy_data()
			_legacy_cb.button_pressed = _legacy_cb.visible
		return

	if _legacy_cb != null:
		_legacy_cb.visible = false
		_legacy_cb.button_pressed = false

	for u in _profile_mgr.users:
		var uid := str(u["id"])
		var uname := str(u["name"])
		var is_active := (uid == _profile_mgr.active_user_id)

		var card := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.058, 0.115, 0.215, 0.95) if is_active else Color(0.036, 0.072, 0.145, 0.92)
		csb.border_color = Color(0.95, 0.78, 0.36, 0.96) if is_active else Color(0.30, 0.66, 0.92, 0.78)
		csb.border_width_top = 2
		csb.border_width_left = 2 if is_active else 1
		csb.border_width_right = 2 if is_active else 1
		csb.border_width_bottom = 4
		csb.set_corner_radius_all(12)
		csb.set_content_margin_all(11)
		csb.shadow_color = Color(0.95, 0.78, 0.36, 0.22) if is_active else Color(0.0, 0.03, 0.10, 0.52)
		csb.shadow_size = 10 if is_active else 8
		csb.shadow_offset = Vector2(0.0, 3.0)
		card.add_theme_stylebox_override("panel", csb)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)

		var av := TextureRect.new()
		av.custom_minimum_size = Vector2(68, 68)
		av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		av.texture = _profile_mgr.load_user_avatar_texture(uid)
		row.add_child(av)

		var mid := VBoxContainer.new()
		mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mid.alignment = BoxContainer.ALIGNMENT_CENTER
		mid.add_theme_constant_override("separation", 3)

		var n_lbl := Label.new()
		n_lbl.text = uname + ("  ★" if is_active else "")
		n_lbl.add_theme_font_size_override("font_size", 16)
		n_lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
		mid.add_child(n_lbl)

		var tag_lbl := Label.new()
		tag_lbl.text = I18n.t("profile.private_tag")
		tag_lbl.add_theme_font_size_override("font_size", 11)
		tag_lbl.add_theme_color_override("font_color", Color(0.58, 0.82, 0.96))
		mid.add_child(tag_lbl)
		row.add_child(mid)

		var btns := VBoxContainer.new()
		btns.alignment = BoxContainer.ALIGNMENT_CENTER
		btns.add_theme_constant_override("separation", 4)

		var enter_b := Button.new()
		enter_b.text = I18n.t("profile.enter_btn")
		enter_b.custom_minimum_size = Vector2(142, 30)
		enter_b.pressed.connect(func(): profile_selected.emit(uid))
		btns.add_child(enter_b)

		var sub_row := HBoxContainer.new()
		sub_row.add_theme_constant_override("separation", 4)
		var ed_b := Button.new()
		ed_b.text = "✎ " + I18n.t("profile.edit_btn")
		ed_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ed_b.pressed.connect(func(): _begin_edit_user(uid))
		sub_row.add_child(ed_b)

		var del_b := Button.new()
		del_b.text = "✕"
		del_b.tooltip_text = I18n.t("profile.delete_btn")
		del_b.custom_minimum_size = Vector2(30, 24)
		del_b.pressed.connect(func():
			if _profile_mgr != null:
				_profile_mgr.delete_user(uid)
				if _editing_user_id == uid:
					_reset_form()
				if _back_btn != null:
					_back_btn.visible = _allow_cancel and _profile_mgr.active_user_id != ""
				refresh_profiles()
		)
		sub_row.add_child(del_b)
		btns.add_child(sub_row)
		row.add_child(btns)

		_profiles_vbox.add_child(card)


func _begin_edit_user(uid: String) -> void:
	if _profile_mgr == null:
		return
	var u := _profile_mgr.get_user_by_id(uid)
	if u.is_empty():
		return
	_editing_user_id = uid
	_selected_preset = str(u.get("avatar_preset", "nebula_cyan"))
	_selected_custom_pic_path = ""
	_name_le.text = str(u["name"])
	_avatar_preview.texture = _profile_mgr.load_user_avatar_texture(uid)
	_cancel_edit_btn.visible = true
	apply_localization()


func _reset_form() -> void:
	_editing_user_id = ""
	_selected_preset = "beholder_emblem"
	_selected_custom_pic_path = ""
	if _name_le != null:
		_name_le.text = ""
	if _cancel_edit_btn != null:
		_cancel_edit_btn.visible = false
	_refresh_avatar_preview()
	apply_localization()


func _refresh_avatar_preview() -> void:
	if _avatar_preview == null:
		return
	if _selected_custom_pic_path != "" and FileAccess.file_exists(_selected_custom_pic_path):
		var img := Image.new()
		if img.load(_selected_custom_pic_path) == OK and not img.is_empty():
			if img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			var side := mini(img.get_width(), img.get_height())
			var sq := img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))
			sq.resize(192, 192, Image.INTERPOLATE_LANCZOS)
			UserProfileManager._apply_circular_mask_and_ring(sq, Color(0.42, 0.86, 1.0, 0.94))
			_avatar_preview.texture = ImageTexture.create_from_image(sq)
			return
	var preview_name := _name_le.text.strip_edges() if _name_le != null else "Observer"
	if preview_name == "":
		preview_name = "Observer"
	_avatar_preview.texture = UserProfileManager.build_preset_avatar_texture(_selected_preset, preview_name)


func _on_submit_pressed() -> void:
	if _profile_mgr == null:
		return
	var uname := _name_le.text.strip_edges()
	if uname == "":
		uname = "Observer %d" % (_profile_mgr.users.size() + 1)
	if _editing_user_id != "":
		_profile_mgr.update_user(_editing_user_id, uname, _selected_preset if _selected_custom_pic_path == "" else "", _selected_custom_pic_path)
		var edited_id := _editing_user_id
		_reset_form()
		refresh_profiles()
		if _form_status_lbl != null:
			_form_status_lbl.text = "✓ " + uname
		if edited_id == _profile_mgr.active_user_id:
			profile_selected.emit(edited_id)
	else:
		var do_legacy := (_legacy_cb != null and _legacy_cb.visible and _legacy_cb.button_pressed)
		var created := _profile_mgr.create_user(uname, _selected_preset, _selected_custom_pic_path, do_legacy)
		_reset_form()
		refresh_profiles()
		profile_created_and_selected.emit(str(created["id"]))


func apply_localization() -> void:
	if _title_lbl != null: _title_lbl.text = I18n.t("profile.title")
	if _subtitle_lbl != null: _subtitle_lbl.text = I18n.t("profile.subtitle")
	if _existing_hdr != null: _existing_hdr.text = I18n.t("profile.existing_hdr")
	if _back_btn != null: _back_btn.text = I18n.t("profile.back_btn")
	if _exit_btn != null: _exit_btn.text = "✕ " + I18n.t("orb.exit")
	if _form_hdr != null:
		_form_hdr.text = I18n.t("profile.edit_hdr") if _editing_user_id != "" else I18n.t("profile.create_hdr")
	if _name_lbl != null: _name_lbl.text = I18n.t("profile.name_lbl")
	if _name_le != null: _name_le.placeholder_text = I18n.t("profile.name_ph")
	if _pic_lbl != null: _pic_lbl.text = I18n.t("profile.picture_lbl")
	if _choose_pic_btn != null: _choose_pic_btn.text = I18n.t("profile.choose_pic")
	if _legacy_cb != null: _legacy_cb.text = I18n.t("profile.import_legacy")
	if _submit_btn != null:
		_submit_btn.text = I18n.t("profile.save_edit_btn") if _editing_user_id != "" else I18n.t("profile.create_enter_btn")
	if _cancel_edit_btn != null: _cancel_edit_btn.text = I18n.t("profile.cancel_edit_btn")
	refresh_profiles()


func _apply_theme() -> void:
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.025, 0.048, 0.098, 0.95)
	panel_sb.border_color = Color(0.86, 0.70, 0.38, 0.94)
	panel_sb.border_width_top = 2
	panel_sb.border_width_left = 2
	panel_sb.border_width_right = 2
	panel_sb.border_width_bottom = 6
	panel_sb.set_corner_radius_all(16)
	panel_sb.content_margin_left = 18
	panel_sb.content_margin_right = 18
	panel_sb.content_margin_top = 14
	panel_sb.content_margin_bottom = 14
	panel_sb.shadow_color = Color(0.0, 0.03, 0.12, 0.78)
	panel_sb.shadow_size = 24
	panel_sb.shadow_offset = Vector2(0.0, 10.0)
	add_theme_stylebox_override("panel", panel_sb)

	var t := Theme.new()
	var btn_n := StyleBoxFlat.new()
	btn_n.bg_color = Color(0.09, 0.16, 0.28, 0.96); btn_n.border_color = Color(0.32, 0.56, 0.80, 0.85)
	btn_n.border_width_top = 1; btn_n.border_width_left = 1; btn_n.border_width_right = 1; btn_n.border_width_bottom = 3
	btn_n.set_corner_radius_all(7); btn_n.set_content_margin_all(7)
	btn_n.shadow_color = Color(0.0, 0.02, 0.08, 0.45); btn_n.shadow_size = 5; btn_n.shadow_offset = Vector2(0.0, 2.0)
	var btn_h := StyleBoxFlat.new()
	btn_h.bg_color = Color(0.16, 0.34, 0.54, 1.0); btn_h.border_color = Color(0.42, 0.94, 1.0, 1.0)
	btn_h.border_width_top = 2; btn_h.border_width_left = 1; btn_h.border_width_right = 1; btn_h.border_width_bottom = 3
	btn_h.set_corner_radius_all(7); btn_h.set_content_margin_all(7)
	btn_h.shadow_color = Color(0.38, 0.90, 1.0, 0.35); btn_h.shadow_size = 9; btn_h.shadow_offset = Vector2.ZERO
	var btn_p := StyleBoxFlat.new()
	btn_p.bg_color = Color(0.22, 0.54, 0.76, 1.0); btn_p.border_color = Color(0.98, 0.84, 0.38, 1.0)
	btn_p.border_width_top = 2; btn_p.border_width_left = 1; btn_p.border_width_right = 1; btn_p.border_width_bottom = 1
	btn_p.set_corner_radius_all(7); btn_p.set_content_margin_all(7)
	t.set_stylebox("normal", "Button", btn_n)
	t.set_stylebox("hover", "Button", btn_h)
	t.set_stylebox("pressed", "Button", btn_p)
	t.set_color("font_color", "Button", Color(0.94, 0.97, 1.0))
	t.set_color("font_hover_color", "Button", Color.WHITE)

	var le_n := StyleBoxFlat.new()
	le_n.bg_color = Color(0.04, 0.075, 0.14, 1.0); le_n.border_color = Color(0.30, 0.54, 0.78, 0.90)
	le_n.border_width_top = 2; le_n.border_width_left = 1; le_n.border_width_right = 1; le_n.border_width_bottom = 1
	le_n.set_corner_radius_all(6); le_n.set_content_margin_all(7)
	_hover_le_style = StyleBoxFlat.new()
	_hover_le_style.bg_color = Color(0.10, 0.20, 0.36, 1.0); _hover_le_style.border_color = Color(0.40, 0.96, 1.0, 1.0)
	_hover_le_style.set_border_width_all(2); _hover_le_style.set_corner_radius_all(6); _hover_le_style.set_content_margin_all(7)
	_hover_le_style.shadow_color = Color(0.38, 0.92, 1.0, 0.30); _hover_le_style.shadow_size = 7
	var le_f := _hover_le_style.duplicate()
	le_f.border_color = Color(0.98, 0.84, 0.34, 1.0)
	le_f.shadow_color = Color(0.98, 0.84, 0.34, 0.32)
	t.set_stylebox("normal", "LineEdit", le_n)
	t.set_stylebox("focus", "LineEdit", le_f)
	t.set_color("font_color", "LineEdit", Color(0.95, 0.98, 1.0))
	t.set_color("font_color", "Label", Color(0.90, 0.95, 1.0))
	t.set_color("font_color", "CheckBox", Color(0.90, 0.95, 1.0))

	var sb_track := StyleBoxFlat.new()
	sb_track.bg_color = Color(0.04, 0.08, 0.15, 0.32)
	sb_track.set_corner_radius_all(4)
	sb_track.content_margin_left = 3; sb_track.content_margin_right = 3
	var sb_grab := StyleBoxFlat.new()
	sb_grab.bg_color = Color(0.36, 0.72, 0.96, 0.48)
	sb_grab.set_corner_radius_all(4)
	var sb_grab_h := StyleBoxFlat.new()
	sb_grab_h.bg_color = Color(0.42, 0.92, 1.0, 0.85)
	sb_grab_h.set_corner_radius_all(4)
	t.set_stylebox("scroll", "VScrollBar", sb_track)
	t.set_stylebox("grabber", "VScrollBar", sb_grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", sb_grab_h)
	t.set_stylebox("grabber_pressed", "VScrollBar", sb_grab_h)
	theme = t


func _build_ui() -> void:
	_overlay_root = Control.new()
	_overlay_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_overlay_root)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 10)
	_overlay_root.add_child(root)

	# Top Header Bar
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)

	var logo := TextureRect.new()
	logo.custom_minimum_size = Vector2(46, 46)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists("res://images/beholder_app_icon.png"):
		logo.texture = load("res://images/beholder_app_icon.png")
	hdr.add_child(logo)

	var title_vb := VBoxContainer.new()
	title_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vb.add_theme_constant_override("separation", 2)
	_title_lbl = Label.new()
	_title_lbl.add_theme_font_size_override("font_size", 20)
	_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.44))
	title_vb.add_child(_title_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.add_theme_font_size_override("font_size", 12)
	_subtitle_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.96))
	title_vb.add_child(_subtitle_lbl)
	hdr.add_child(title_vb)

	# Quick EN | Suomi switcher right on the login gate!
	_en_btn = Button.new()
	_en_btn.text = "EN"
	_en_btn.custom_minimum_size = Vector2(44, 30)
	_en_btn.pressed.connect(func():
		I18n.set_language("en")
		apply_localization()
	)
	hdr.add_child(_en_btn)

	_fi_btn = Button.new()
	_fi_btn.text = "Suomi"
	_fi_btn.custom_minimum_size = Vector2(62, 30)
	_fi_btn.pressed.connect(func():
		I18n.set_language("fi")
		apply_localization()
	)
	hdr.add_child(_fi_btn)

	_back_btn = Button.new()
	_back_btn.visible = false
	_back_btn.pressed.connect(func(): close_requested.emit())
	hdr.add_child(_back_btn)

	_exit_btn = Button.new()
	_exit_btn.pressed.connect(func(): exit_requested.emit())
	hdr.add_child(_exit_btn)
	root.add_child(hdr)

	root.add_child(HSeparator.new())

	# Two-column body: Left = Existing Local Profiles, Right = Create / Edit Profile
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)

	# Left Column
	var left_vb := VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_stretch_ratio = 1.18
	left_vb.add_theme_constant_override("separation", 8)
	_existing_hdr = Label.new()
	_existing_hdr.add_theme_font_size_override("font_size", 13)
	_existing_hdr.add_theme_color_override("font_color", Color(0.45, 0.88, 1.0))
	left_vb.add_child(_existing_hdr)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_profiles_vbox = VBoxContainer.new()
	_profiles_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profiles_vbox.add_theme_constant_override("separation", 8)
	sc.add_child(_profiles_vbox)
	left_vb.add_child(sc)
	body.add_child(left_vb)

	body.add_child(VSeparator.new())

	# Right Column: Create / Edit Profile Form
	var right_vb := VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_stretch_ratio = 0.92
	right_vb.add_theme_constant_override("separation", 6)

	_form_hdr = Label.new()
	_form_hdr.add_theme_font_size_override("font_size", 13)
	_form_hdr.add_theme_color_override("font_color", Color(0.95, 0.78, 0.36))
	right_vb.add_child(_form_hdr)

	var av_center := HBoxContainer.new()
	av_center.alignment = BoxContainer.ALIGNMENT_CENTER
	_avatar_preview = TextureRect.new()
	_avatar_preview.custom_minimum_size = Vector2(100, 100)
	_avatar_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_avatar_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	av_center.add_child(_avatar_preview)
	right_vb.add_child(av_center)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	_name_lbl = Label.new()
	_name_lbl.custom_minimum_size = Vector2(96, 0)
	name_row.add_child(_name_lbl)
	_name_le = LineEdit.new()
	_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_le.text_changed.connect(func(_t: String):
		if _selected_custom_pic_path == "":
			_refresh_avatar_preview()
	)
	_name_le.mouse_entered.connect(func():
		if not _name_le.has_focus():
			_name_le.add_theme_stylebox_override("normal", _hover_le_style)
	)
	_name_le.mouse_exited.connect(func(): _name_le.remove_theme_stylebox_override("normal"))
	_name_le.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).pressed:
			if _vr_keyboard != null:
				_vr_keyboard.open_for_line_edit(_name_le, I18n.t("profile.name_lbl"))
	)
	name_row.add_child(_name_le)

	var kb_btn := Button.new()
	kb_btn.text = "⌨"
	kb_btn.custom_minimum_size = Vector2(36, 30)
	kb_btn.focus_mode = Control.FOCUS_NONE
	kb_btn.pressed.connect(func():
		if _vr_keyboard != null:
			_vr_keyboard.open_for_line_edit(_name_le, I18n.t("profile.name_lbl"))
	)
	name_row.add_child(kb_btn)
	right_vb.add_child(name_row)

	var pic_hdr_row := HBoxContainer.new()
	_pic_lbl = Label.new()
	_pic_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pic_hdr_row.add_child(_pic_lbl)
	_choose_pic_btn = Button.new()
	_choose_pic_btn.pressed.connect(func():
		if _vr_file_browser != null:
			var pics_dir := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
			_vr_file_browser.open_browser(
				I18n.t("profile.choose_pic"),
				PackedStringArray(["png", "jpg", "jpeg", "webp"]),
				pics_dir
			)
	)
	pic_hdr_row.add_child(_choose_pic_btn)
	right_vb.add_child(pic_hdr_row)

	var p_grid := GridContainer.new()
	p_grid.columns = 3
	p_grid.add_theme_constant_override("h_separation", 6)
	p_grid.add_theme_constant_override("v_separation", 6)
	for pr in UserProfileManager.AVATAR_PRESETS:
		var pid := str(pr["id"])
		var b := Button.new()
		b.text = str(pr["label"])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			_selected_preset = pid
			_selected_custom_pic_path = ""
			_refresh_avatar_preview()
		)
		_preset_btns[pid] = b
		p_grid.add_child(b)
	right_vb.add_child(p_grid)

	_legacy_cb = CheckBox.new()
	_legacy_cb.visible = false
	right_vb.add_child(_legacy_cb)

	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 8)
	_submit_btn = Button.new()
	_submit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_submit_btn.custom_minimum_size = Vector2(0, 38)
	_submit_btn.pressed.connect(_on_submit_pressed)
	sub_row.add_child(_submit_btn)

	_cancel_edit_btn = Button.new()
	_cancel_edit_btn.visible = false
	_cancel_edit_btn.pressed.connect(_reset_form)
	sub_row.add_child(_cancel_edit_btn)
	right_vb.add_child(sub_row)

	_form_status_lbl = Label.new()
	_form_status_lbl.add_theme_font_size_override("font_size", 12)
	_form_status_lbl.add_theme_color_override("font_color", Color(0.48, 0.96, 0.72))
	right_vb.add_child(_form_status_lbl)

	body.add_child(right_vb)
	_refresh_avatar_preview()


func _build_overlays() -> void:
	_vr_keyboard = VrKeyboard.new()
	_vr_keyboard.name = "ProfileVrKeyboard"
	_vr_keyboard.anchor_left = 0.5; _vr_keyboard.anchor_right = 0.5
	_vr_keyboard.anchor_top = 1.0; _vr_keyboard.anchor_bottom = 1.0
	_vr_keyboard.offset_left = -380; _vr_keyboard.offset_right = 380
	_vr_keyboard.offset_top = -340; _vr_keyboard.offset_bottom = -8
	_overlay_root.add_child(_vr_keyboard)

	_vr_file_browser = VrFileBrowser.new()
	_vr_file_browser.name = "ProfileVrFileBrowser"
	_vr_file_browser.anchor_left = 0.5; _vr_file_browser.anchor_right = 0.5
	_vr_file_browser.anchor_top = 0.5; _vr_file_browser.anchor_bottom = 0.5
	_vr_file_browser.offset_left = -390; _vr_file_browser.offset_right = 390
	_vr_file_browser.offset_top = -275; _vr_file_browser.offset_bottom = 275
	_vr_file_browser.file_selected.connect(func(full_path: String):
		_selected_custom_pic_path = full_path
		_refresh_avatar_preview()
		if _form_status_lbl != null:
			_form_status_lbl.text = "✓ " + full_path.get_file()
	)
	_overlay_root.add_child(_vr_file_browser)
