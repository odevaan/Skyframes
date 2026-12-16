class_name SettingsPanel
extends ScrollContainer

## Centralized Settings column for Skyframes / Beholder VR.
## Controls: Display Language (EN / FI + extensible locales), Color Scheme, Font & Text Scale,
## Optional Modules, Sound/Audio Feedback, Displayed Sky Objects, and 3rd-Party API / Cloud Connections.

signal settings_patch_requested(patch: Dictionary)
signal audio_test_requested()
signal connections_test_requested()
signal reset_defaults_requested()
signal switch_user_requested()

const SCHEME_IDS := ["deep_space", "night_vision", "beholder_brass", "obsidian_mono"]
const FONT_IDS := ["default", "serif", "monospace"]

var _suppress: bool = false
var _vb: VBoxContainer
var _section_labels: Array[Label] = []
var _body_labels: Array[Label] = []
var _row_labels: Array[Array] = [] # [Label, base_min_w]
var _i18n_pairs: Array[Array] = [] # [Control, key]

# Active User Profile
var _profile_card_panel: PanelContainer
var _profile_avatar_rect: TextureRect
var _profile_name_lbl: Label
var _profile_meta_lbl: Label
var _switch_user_btn: Button

# Language
var _lang_opt: OptionButton
var _lang_codes: Array[String] = []
var _lang_note_lbl: Label

# Appearance
var _scheme_opt: OptionButton
var _font_opt: OptionButton
var _font_scale_lbl: Label
var _font_scale_sl: HSlider
var _ui_op_lbl: Label
var _ui_op_sl: HSlider
var _hdr_bloom_cb: CheckBox

# Optional Modules
var _mod_cbs: Dictionary = {} # module_key -> CheckBox

# Audio
var _mute_cb: CheckBox
var _ui_snd_cb: CheckBox
var _amb_cb: CheckBox
var _vol_lbl: Label
var _vol_sl: HSlider
var _test_snd_btn: Button

# Displayed Sky Objects
var _view_opt: OptionButton
var _star_mag_lbl: Label
var _star_mag_sl: HSlider
var _show_con_cb: CheckBox
var _show_grid_cb: CheckBox
var _show_dso_cb: CheckBox
var _show_dso_lbl_cb: CheckBox
var _show_panel_lbl_cb: CheckBox

# 3rd-Party Integrations / APIs (per-user isolated credentials)
var _astap_le: LineEdit
var _astap_detect_btn: Button
var _nina_cb: CheckBox
var _nina_url_le: LineEdit
var _nina_token_le: LineEdit
var _online_feeds_cb: CheckBox
var _astro_cb: CheckBox
var _astro_key_le: LineEdit
var _simbad_cb: CheckBox
var _gdrive_cb: CheckBox
var _gdrive_account_le: LineEdit
var _gdrive_folder_le: LineEdit
var _conn_test_btn: Button
var _conn_status_lbl: Label
var _reset_btn: Button


func _init() -> void:
	name = "SettingsColumn"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_vb = VBoxContainer.new()
	_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vb.add_theme_constant_override("separation", 6)
	add_child(_vb)

	_build_profile_section()
	_build_language_section()
	_build_appearance_section()
	_build_modules_section()
	_build_audio_section()
	_build_objects_section()
	_build_integrations_section()
	apply_localization()


func _build_profile_section() -> void:
	_add_section("settings.sec_profile")

	_profile_card_panel = PanelContainer.new()
	var pcsb := StyleBoxFlat.new()
	pcsb.bg_color = Color(0.042, 0.088, 0.175, 0.92)
	pcsb.border_color = Color(0.36, 0.78, 1.0, 0.84)
	pcsb.border_width_top = 2
	pcsb.border_width_left = 1
	pcsb.border_width_right = 1
	pcsb.border_width_bottom = 4
	pcsb.set_corner_radius_all(10)
	pcsb.set_content_margin_all(10)
	pcsb.shadow_color = Color(0.0, 0.03, 0.10, 0.48)
	pcsb.shadow_size = 8
	pcsb.shadow_offset = Vector2(0.0, 3.0)
	_profile_card_panel.add_theme_stylebox_override("panel", pcsb)

	var card_vb := VBoxContainer.new()
	card_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_vb.add_theme_constant_override("separation", 8)
	_profile_card_panel.add_child(card_vb)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	card_vb.add_child(row)

	_profile_avatar_rect = TextureRect.new()
	_profile_avatar_rect.custom_minimum_size = Vector2(52, 52)
	_profile_avatar_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_avatar_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(_profile_avatar_rect)

	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 2)

	_profile_name_lbl = Label.new()
	_profile_name_lbl.text = "Observer"
	_profile_name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_profile_name_lbl.add_theme_font_size_override("font_size", 15)
	_profile_name_lbl.add_theme_color_override("font_color", Color(0.98, 0.88, 0.50))
	mid.add_child(_profile_name_lbl)

	_profile_meta_lbl = Label.new()
	_profile_meta_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_profile_meta_lbl.add_theme_font_size_override("font_size", 11)
	_profile_meta_lbl.add_theme_color_override("font_color", Color(0.66, 0.86, 0.98))
	_i18n_pairs.append([_profile_meta_lbl, "settings.profile_meta"])
	mid.add_child(_profile_meta_lbl)
	row.add_child(mid)

	_switch_user_btn = Button.new()
	_switch_user_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_switch_user_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_switch_user_btn.custom_minimum_size = Vector2(0, 32)
	_switch_user_btn.pressed.connect(func(): switch_user_requested.emit())
	_i18n_pairs.append([_switch_user_btn, "settings.switch_user"])
	card_vb.add_child(_switch_user_btn)

	_vb.add_child(_profile_card_panel)


func set_active_user_profile(user_dict: Dictionary, avatar_tex: Texture2D) -> void:
	if _profile_name_lbl != null:
		_profile_name_lbl.text = str(user_dict.get("name", "Observer"))
	if _profile_avatar_rect != null:
		_profile_avatar_rect.texture = avatar_tex


func _add_section(key: String) -> Label:
	if _vb.get_child_count() > 0:
		_vb.add_child(HSeparator.new())
	var l := Label.new()
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.95, 0.78, 0.36))
	_vb.add_child(l)
	_section_labels.append(l)
	_i18n_pairs.append([l, key])
	return l


func _mk_lbl(key: String, min_w: int = 0) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 12)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if min_w > 0:
		l.custom_minimum_size = Vector2(min_w, 0)
		_row_labels.append([l, min_w])
	_body_labels.append(l)
	_i18n_pairs.append([l, key])
	return l


func _mk_cb(key: String, pressed: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.button_pressed = pressed
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.toggled.connect(func(_v: bool):
		if not _suppress:
			cb.call()
	)
	_i18n_pairs.append([c, key])
	return c


static func _setup_opt(opt: OptionButton) -> void:
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.fit_to_longest_item = false
	opt.clip_text = true
	opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opt.custom_minimum_size = Vector2(120, 0)


func _build_language_section() -> void:
	_add_section("settings.sec_language")

	var row := HBoxContainer.new()
	row.add_child(_mk_lbl("settings.language", 138))
	_lang_opt = OptionButton.new()
	_setup_opt(_lang_opt)
	_rebuild_language_options()
	_lang_opt.item_selected.connect(func(idx: int):
		if not _suppress and idx >= 0 and idx < _lang_codes.size():
			settings_patch_requested.emit({ "language": _lang_codes[idx] })
	)
	row.add_child(_lang_opt)
	_vb.add_child(row)

	_lang_note_lbl = Label.new()
	_lang_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lang_note_lbl.add_theme_font_size_override("font_size", 11)
	_lang_note_lbl.add_theme_color_override("font_color", Color(0.68, 0.82, 0.94))
	_i18n_pairs.append([_lang_note_lbl, "settings.language_note"])
	_vb.add_child(_lang_note_lbl)


func _rebuild_language_options() -> void:
	_lang_opt.clear()
	_lang_codes.clear()
	for lang in I18n.get_available_languages():
		var code := str(lang["code"])
		var nat := str(lang["native_name"])
		var eng := str(lang["name"])
		var label := nat if nat == eng else ("%s (%s)" % [nat, eng])
		_lang_opt.add_item(label)
		_lang_codes.append(code)


func _build_appearance_section() -> void:
	_add_section("settings.sec_appearance")

	var s_row := HBoxContainer.new()
	s_row.add_child(_mk_lbl("settings.color_scheme", 138))
	_scheme_opt = OptionButton.new()
	_setup_opt(_scheme_opt)
	for _sid in SCHEME_IDS:
		_scheme_opt.add_item("")
	_scheme_opt.item_selected.connect(func(i: int):
		if not _suppress and i >= 0 and i < SCHEME_IDS.size():
			settings_patch_requested.emit({ "appearance": { "color_scheme": SCHEME_IDS[i] } })
	)
	s_row.add_child(_scheme_opt)
	_vb.add_child(s_row)

	var f_row := HBoxContainer.new()
	f_row.add_child(_mk_lbl("settings.font_family", 138))
	_font_opt = OptionButton.new()
	_setup_opt(_font_opt)
	for _fid in FONT_IDS:
		_font_opt.add_item("")
	_font_opt.item_selected.connect(func(i: int):
		if not _suppress and i >= 0 and i < FONT_IDS.size():
			settings_patch_requested.emit({ "appearance": { "font_family": FONT_IDS[i] } })
	)
	f_row.add_child(_font_opt)
	_vb.add_child(f_row)

	var fs_row := HBoxContainer.new()
	_font_scale_lbl = Label.new()
	_font_scale_lbl.add_theme_font_size_override("font_size", 12)
	_font_scale_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_font_scale_lbl.custom_minimum_size = Vector2(138, 0)
	_row_labels.append([_font_scale_lbl, 138])
	_body_labels.append(_font_scale_lbl)
	fs_row.add_child(_font_scale_lbl)
	_font_scale_sl = HSlider.new()
	_font_scale_sl.min_value = 0.85; _font_scale_sl.max_value = 1.35; _font_scale_sl.step = 0.05; _font_scale_sl.value = 1.0
	_font_scale_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_font_scale_sl.custom_minimum_size = Vector2(100, 0)
	_font_scale_sl.value_changed.connect(func(v: float):
		_font_scale_lbl.text = I18n.tf("settings.font_scale", [int(round(v * 100.0))])
		if not _suppress:
			settings_patch_requested.emit({ "appearance": { "font_scale": v } })
	)
	fs_row.add_child(_font_scale_sl)
	_vb.add_child(fs_row)

	var op_row := HBoxContainer.new()
	_ui_op_lbl = Label.new()
	_ui_op_lbl.add_theme_font_size_override("font_size", 12)
	_ui_op_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ui_op_lbl.custom_minimum_size = Vector2(138, 0)
	_row_labels.append([_ui_op_lbl, 138])
	_body_labels.append(_ui_op_lbl)
	op_row.add_child(_ui_op_lbl)
	_ui_op_sl = HSlider.new()
	_ui_op_sl.min_value = 0.60; _ui_op_sl.max_value = 1.00; _ui_op_sl.step = 0.02; _ui_op_sl.value = 0.92
	_ui_op_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ui_op_sl.custom_minimum_size = Vector2(100, 0)
	_ui_op_sl.value_changed.connect(func(v: float):
		_ui_op_lbl.text = I18n.tf("settings.ui_opacity", [int(round(v * 100.0))])
		if not _suppress:
			settings_patch_requested.emit({ "appearance": { "ui_opacity": v } })
	)
	op_row.add_child(_ui_op_sl)
	_vb.add_child(op_row)

	_hdr_bloom_cb = _mk_cb("settings.hdr_bloom", true, func():
		settings_patch_requested.emit({ "appearance": { "hdr_bloom_enabled": _hdr_bloom_cb.button_pressed } })
	)
	_vb.add_child(_hdr_bloom_cb)


func _build_modules_section() -> void:
	_add_section("settings.sec_modules")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 5)
	var specs := [
		["catalog", "settings.mod_catalog"],
		["layers", "settings.mod_layers"],
		["astap", "settings.mod_astap"],
		["horizon", "settings.mod_horizon"],
		["loupe", "settings.mod_loupe"],
		["earth_moon_globe", "settings.mod_earth_moon"],
		["live_weather_aurora", "settings.mod_live_feeds"],
		["auto_popup_keyboard", "settings.mod_auto_kb"],
	]
	for sp in specs:
		var mk := str(sp[0])
		var lk := str(sp[1])
		var cb := _mk_cb(lk, true, func():
			settings_patch_requested.emit({ "modules": { mk: (_mod_cbs[mk] as CheckBox).button_pressed } })
		)
		_mod_cbs[mk] = cb
		grid.add_child(cb)
	_vb.add_child(grid)


func _build_audio_section() -> void:
	_add_section("settings.sec_audio")

	var row1 := HBoxContainer.new()
	_mute_cb = _mk_cb("settings.mute_all", false, _emit_audio)
	_ui_snd_cb = _mk_cb("settings.ui_sounds", true, _emit_audio)
	row1.add_child(_mute_cb)
	row1.add_child(_ui_snd_cb)
	_vb.add_child(row1)

	var row2 := HBoxContainer.new()
	row2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_amb_cb = _mk_cb("settings.ambient_hum", false, _emit_audio)
	_amb_cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(_amb_cb)
	_test_snd_btn = Button.new()
	_test_snd_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_test_snd_btn.custom_minimum_size = Vector2(92, 0)
	_test_snd_btn.pressed.connect(func(): audio_test_requested.emit())
	_i18n_pairs.append([_test_snd_btn, "settings.test_sound"])
	row2.add_child(_test_snd_btn)
	_vb.add_child(row2)

	var vol_row := HBoxContainer.new()
	_vol_lbl = Label.new()
	_vol_lbl.add_theme_font_size_override("font_size", 12)
	_vol_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_vol_lbl.custom_minimum_size = Vector2(138, 0)
	_row_labels.append([_vol_lbl, 138])
	_body_labels.append(_vol_lbl)
	vol_row.add_child(_vol_lbl)
	_vol_sl = HSlider.new()
	_vol_sl.min_value = 0.0; _vol_sl.max_value = 1.0; _vol_sl.step = 0.05; _vol_sl.value = 0.70
	_vol_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vol_sl.custom_minimum_size = Vector2(100, 0)
	_vol_sl.value_changed.connect(func(v: float):
		_vol_lbl.text = I18n.tf("settings.master_vol", [int(round(v * 100.0))])
		if not _suppress:
			_emit_audio()
	)
	vol_row.add_child(_vol_sl)
	_vb.add_child(vol_row)


func _build_objects_section() -> void:
	_add_section("settings.sec_objects")

	var v_row := HBoxContainer.new()
	v_row.add_child(_mk_lbl("horizon.view_mode", 112))
	_view_opt = OptionButton.new()
	_setup_opt(_view_opt)
	_view_opt.add_item("")
	_view_opt.add_item("")
	_view_opt.item_selected.connect(func(_i: int): _emit_display())
	v_row.add_child(_view_opt)
	_vb.add_child(v_row)

	var mag_row := HBoxContainer.new()
	_star_mag_lbl = Label.new()
	_star_mag_lbl.add_theme_font_size_override("font_size", 12)
	_star_mag_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_star_mag_lbl.custom_minimum_size = Vector2(138, 0)
	_row_labels.append([_star_mag_lbl, 138])
	_body_labels.append(_star_mag_lbl)
	mag_row.add_child(_star_mag_lbl)
	_star_mag_sl = HSlider.new()
	_star_mag_sl.min_value = 3.0; _star_mag_sl.max_value = 7.0; _star_mag_sl.step = 0.25; _star_mag_sl.value = 7.0
	_star_mag_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_star_mag_sl.custom_minimum_size = Vector2(100, 0)
	_star_mag_sl.value_changed.connect(func(v: float):
		_star_mag_lbl.text = "%s %.2f" % [I18n.t("horizon.star_mag"), v]
		if not _suppress:
			_emit_display()
	)
	mag_row.add_child(_star_mag_sl)
	_vb.add_child(mag_row)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 5)
	_show_con_cb = _mk_cb("horizon.show_con", true, _emit_display)
	_show_grid_cb = _mk_cb("horizon.show_grid", true, _emit_display)
	_show_dso_cb = _mk_cb("horizon.show_dso", true, _emit_display)
	_show_dso_lbl_cb = _mk_cb("horizon.show_dso_lbl", true, _emit_display)
	_show_panel_lbl_cb = _mk_cb("horizon.show_panel_lbl", true, _emit_display)
	for cb in [_show_con_cb, _show_grid_cb, _show_dso_cb, _show_dso_lbl_cb, _show_panel_lbl_cb]:
		grid.add_child(cb)
	_vb.add_child(grid)


func _build_integrations_section() -> void:
	_add_section("settings.sec_integrations")

	# ASTAP local path
	var a_row := HBoxContainer.new()
	a_row.add_child(_mk_lbl("settings.int_astap", 128))
	_astap_le = LineEdit.new()
	_astap_le.placeholder_text = "C:/Program Files/astap/astap_cli.exe"
	_astap_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_le.text_submitted.connect(func(_t: String): _emit_integrations())
	_astap_le.focus_exited.connect(func(): _emit_integrations())
	a_row.add_child(_astap_le)
	_astap_detect_btn = Button.new()
	_astap_detect_btn.pressed.connect(func():
		var found := AstapSolver.find_astap_executable()
		if found != "":
			_astap_le.text = found
		_emit_integrations()
		connections_test_requested.emit()
	)
	_i18n_pairs.append([_astap_detect_btn, "settings.int_astap_detect"])
	a_row.add_child(_astap_detect_btn)
	_vb.add_child(a_row)

	# N.I.N.A. API Bridge
	_nina_cb = _mk_cb("settings.int_nina_en", false, _emit_integrations)
	_vb.add_child(_nina_cb)
	var n_row := HBoxContainer.new()
	n_row.add_child(_mk_lbl("settings.int_nina_url", 128))
	_nina_url_le = LineEdit.new()
	_nina_url_le.text = "http://localhost:1888/v2/api"
	_nina_url_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nina_url_le.text_submitted.connect(func(_t: String): _emit_integrations())
	_nina_url_le.focus_exited.connect(func(): _emit_integrations())
	n_row.add_child(_nina_url_le)
	_vb.add_child(n_row)

	var nt_row := HBoxContainer.new()
	nt_row.add_child(_mk_lbl("settings.int_nina_token", 128))
	_nina_token_le = LineEdit.new()
	_nina_token_le.placeholder_text = "Auth token (per-user)..."
	_nina_token_le.secret = true
	_nina_token_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nina_token_le.text_submitted.connect(func(_t: String): _emit_integrations())
	_nina_token_le.focus_exited.connect(func(): _emit_integrations())
	nt_row.add_child(_nina_token_le)
	_vb.add_child(nt_row)

	# Live Space Weather / Clouds / Open-Meteo
	_online_feeds_cb = _mk_cb("settings.int_online_feeds", true, _emit_integrations)
	_vb.add_child(_online_feeds_cb)

	# Astrometry.net Cloud Solver API
	_astro_cb = _mk_cb("settings.int_astrometry_en", false, _emit_integrations)
	_vb.add_child(_astro_cb)
	var k_row := HBoxContainer.new()
	k_row.add_child(_mk_lbl("settings.int_astrometry_key", 128))
	_astro_key_le = LineEdit.new()
	_astro_key_le.placeholder_text = "API key (per-user)..."
	_astro_key_le.secret = true
	_astro_key_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astro_key_le.text_submitted.connect(func(_t: String): _emit_integrations())
	_astro_key_le.focus_exited.connect(func(): _emit_integrations())
	k_row.add_child(_astro_key_le)
	_vb.add_child(k_row)

	# SIMBAD / CDS
	_simbad_cb = _mk_cb("settings.int_simbad_en", false, _emit_integrations)
	_vb.add_child(_simbad_cb)

	# Google Drive Cloud Sync (per-user account & folder)
	_gdrive_cb = _mk_cb("settings.int_gdrive_en", false, _emit_integrations)
	_vb.add_child(_gdrive_cb)
	var gda_row := HBoxContainer.new()
	gda_row.add_child(_mk_lbl("settings.int_gdrive_account", 128))
	_gdrive_account_le = LineEdit.new()
	_gdrive_account_le.placeholder_text = "user@gmail.com (per-user)..."
	_gdrive_account_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gdrive_account_le.text_submitted.connect(func(_t: String): _emit_integrations())
	_gdrive_account_le.focus_exited.connect(func(): _emit_integrations())
	gda_row.add_child(_gdrive_account_le)
	_vb.add_child(gda_row)

	var gd_row := HBoxContainer.new()
	gd_row.add_child(_mk_lbl("settings.int_gdrive_folder", 128))
	_gdrive_folder_le = LineEdit.new()
	_gdrive_folder_le.text = "Skyframes_Cloud_Backup"
	_gdrive_folder_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gdrive_folder_le.text_submitted.connect(func(_t: String): _emit_integrations())
	_gdrive_folder_le.focus_exited.connect(func(): _emit_integrations())
	gd_row.add_child(_gdrive_folder_le)
	_vb.add_child(gd_row)

	var act_row := HBoxContainer.new()
	act_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conn_test_btn = Button.new()
	_conn_test_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conn_test_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_conn_test_btn.pressed.connect(func():
		_emit_integrations()
		connections_test_requested.emit()
	)
	_i18n_pairs.append([_conn_test_btn, "settings.int_test_btn"])
	act_row.add_child(_conn_test_btn)

	_reset_btn = Button.new()
	_reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reset_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reset_btn.pressed.connect(func(): reset_defaults_requested.emit())
	_i18n_pairs.append([_reset_btn, "settings.reset_defaults"])
	act_row.add_child(_reset_btn)
	_vb.add_child(act_row)

	_conn_status_lbl = Label.new()
	_conn_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_conn_status_lbl.add_theme_font_size_override("font_size", 11)
	_conn_status_lbl.add_theme_color_override("font_color", Color(0.55, 0.94, 0.78))
	_vb.add_child(_conn_status_lbl)


func _emit_audio() -> void:
	if _suppress:
		return
	settings_patch_requested.emit({
		"audio": {
			"mute_all": _mute_cb.button_pressed,
			"ui_sounds_enabled": _ui_snd_cb.button_pressed,
			"ambient_space_enabled": _amb_cb.button_pressed,
			"master_volume": _vol_sl.value,
		}
	})


func _emit_display() -> void:
	if _suppress:
		return
	settings_patch_requested.emit({
		"display": {
			"globe_mode": _view_opt.selected == 1,
			"star_mag_limit": _star_mag_sl.value,
			"show_constellations": _show_con_cb.button_pressed,
			"show_eq_grid": _show_grid_cb.button_pressed,
			"show_dsos": _show_dso_cb.button_pressed,
			"show_dso_labels": _show_dso_lbl_cb.button_pressed,
			"show_panel_coords": _show_panel_lbl_cb.button_pressed,
		}
	})


func _emit_integrations() -> void:
	if _suppress:
		return
	settings_patch_requested.emit({
		"integrations": {
			"astap_path": _astap_le.text.strip_edges(),
			"nina_api_enabled": _nina_cb.button_pressed,
			"nina_api_url": _nina_url_le.text.strip_edges(),
			"nina_api_token": _nina_token_le.text.strip_edges(),
			"live_feeds_enabled": _online_feeds_cb.button_pressed,
			"astrometry_enabled": _astro_cb.button_pressed,
			"astrometry_api_key": _astro_key_le.text.strip_edges(),
			"simbad_enabled": _simbad_cb.button_pressed,
			"google_drive_enabled": _gdrive_cb.button_pressed,
			"google_drive_account": _gdrive_account_le.text.strip_edges(),
			"google_drive_folder": _gdrive_folder_le.text.strip_edges(),
		}
	})


func sync_from_settings(cfg: Dictionary) -> void:
	_suppress = true
	var lang := str(cfg.get("language", "en"))
	var li := _lang_codes.find(lang)
	if li >= 0:
		_lang_opt.selected = li

	var ap: Dictionary = cfg.get("appearance", {})
	var si := SCHEME_IDS.find(str(ap.get("color_scheme", "deep_space")))
	_scheme_opt.selected = maxi(0, si)
	var fi := FONT_IDS.find(str(ap.get("font_family", "default")))
	_font_opt.selected = maxi(0, fi)
	_font_scale_sl.value = float(ap.get("font_scale", 1.0))
	_ui_op_sl.value = float(ap.get("ui_opacity", 0.92))
	_hdr_bloom_cb.button_pressed = bool(ap.get("hdr_bloom_enabled", true))

	var mods: Dictionary = cfg.get("modules", {})
	for mk in _mod_cbs.keys():
		(_mod_cbs[mk] as CheckBox).button_pressed = bool(mods.get(mk, true))

	var aud: Dictionary = cfg.get("audio", {})
	_mute_cb.button_pressed = bool(aud.get("mute_all", false))
	_ui_snd_cb.button_pressed = bool(aud.get("ui_sounds_enabled", true))
	_amb_cb.button_pressed = bool(aud.get("ambient_space_enabled", false))
	_vol_sl.value = float(aud.get("master_volume", 0.70))

	var dsp: Dictionary = cfg.get("display", {})
	_view_opt.selected = 1 if bool(dsp.get("globe_mode", false)) else 0
	_star_mag_sl.value = float(dsp.get("star_mag_limit", 7.0))
	_show_con_cb.button_pressed = bool(dsp.get("show_constellations", true))
	_show_grid_cb.button_pressed = bool(dsp.get("show_eq_grid", true))
	_show_dso_cb.button_pressed = bool(dsp.get("show_dsos", true))
	_show_dso_lbl_cb.button_pressed = bool(dsp.get("show_dso_labels", true))
	_show_panel_lbl_cb.button_pressed = bool(dsp.get("show_panel_coords", true))

	var in_cfg: Dictionary = cfg.get("integrations", {})
	_astap_le.text = str(in_cfg.get("astap_path", ""))
	_nina_cb.button_pressed = bool(in_cfg.get("nina_api_enabled", false))
	_nina_url_le.text = str(in_cfg.get("nina_api_url", "http://localhost:1888/v2/api"))
	_nina_token_le.text = str(in_cfg.get("nina_api_token", ""))
	_online_feeds_cb.button_pressed = bool(in_cfg.get("live_feeds_enabled", true))
	_astro_cb.button_pressed = bool(in_cfg.get("astrometry_enabled", false))
	_astro_key_le.text = str(in_cfg.get("astrometry_api_key", ""))
	_simbad_cb.button_pressed = bool(in_cfg.get("simbad_enabled", false))
	_gdrive_cb.button_pressed = bool(in_cfg.get("google_drive_enabled", false))
	_gdrive_account_le.text = str(in_cfg.get("google_drive_account", ""))
	_gdrive_folder_le.text = str(in_cfg.get("google_drive_folder", "Skyframes_Cloud_Backup"))

	apply_localization()
	_suppress = false


func apply_localization() -> void:
	for pair in _i18n_pairs:
		var ctrl: Object = pair[0]
		var key := str(pair[1])
		var txt := I18n.t(key)
		if ctrl is Label:
			(ctrl as Label).text = txt
		elif ctrl is Button:
			(ctrl as Button).text = txt

	for i in range(SCHEME_IDS.size()):
		_scheme_opt.set_item_text(i, I18n.t("settings.scheme." + SCHEME_IDS[i]))
	for i in range(FONT_IDS.size()):
		_font_opt.set_item_text(i, I18n.t("settings.font." + FONT_IDS[i]))
	_view_opt.set_item_text(0, I18n.t("horizon.view_dome"))
	_view_opt.set_item_text(1, I18n.t("horizon.view_globe"))

	_font_scale_lbl.text = I18n.tf("settings.font_scale", [int(round(_font_scale_sl.value * 100.0))])
	_ui_op_lbl.text = I18n.tf("settings.ui_opacity", [int(round(_ui_op_sl.value * 100.0))])
	_vol_lbl.text = I18n.tf("settings.master_vol", [int(round(_vol_sl.value * 100.0))])
	_star_mag_lbl.text = "%s %.2f" % [I18n.t("horizon.star_mag"), _star_mag_sl.value]


func apply_palette(palette: Dictionary) -> void:
	var sec_col: Color = palette.get("section_hdr", Color(0.95, 0.78, 0.36))
	var acc_col: Color = palette.get("accent", Color(0.36, 0.78, 1.0))
	for l in _section_labels:
		l.add_theme_color_override("font_color", sec_col)
	if _profile_card_panel != null:
		var pcsb := _profile_card_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if pcsb != null:
			pcsb.border_color = acc_col
	if _profile_name_lbl != null:
		_profile_name_lbl.add_theme_color_override("font_color", sec_col)


func apply_font_scale(font_scale: float) -> void:
	var fs_sec := int(round(13.0 * font_scale))
	var fs_body := int(round(12.0 * font_scale))
	var fs_meta := int(round(11.0 * font_scale))
	for l in _section_labels:
		if is_instance_valid(l):
			l.add_theme_font_size_override("font_size", fs_sec)
	for bl in _body_labels:
		if is_instance_valid(bl):
			bl.add_theme_font_size_override("font_size", fs_body)
	for pair in _row_labels:
		var rl := pair[0] as Label
		var bw := float(pair[1])
		if is_instance_valid(rl):
			rl.custom_minimum_size = Vector2(clampf(bw * lerpf(1.0, font_scale, 0.65), bw * 0.9, 185.0), 0.0)
	if _profile_name_lbl != null:
		_profile_name_lbl.add_theme_font_size_override("font_size", int(round(15.0 * font_scale)))
	if _profile_meta_lbl != null:
		_profile_meta_lbl.add_theme_font_size_override("font_size", fs_meta)
	if _lang_note_lbl != null:
		_lang_note_lbl.add_theme_font_size_override("font_size", fs_meta)
	if _conn_status_lbl != null:
		_conn_status_lbl.add_theme_font_size_override("font_size", fs_meta)


func set_connection_status(msg: String) -> void:
	if _conn_status_lbl != null:
		_conn_status_lbl.text = msg


func get_natural_height() -> float:
	return _vb.get_combined_minimum_size().y if _vb != null else 1080.0


func get_vr_line_edits() -> Array:
	return [
		[_astap_le, "ASTAP Local Solver Path"],
		[_nina_url_le, "N.I.N.A. Advanced API URL"],
		[_nina_token_le, "N.I.N.A. Auth Token"],
		[_astro_key_le, "Astrometry.net API Key"],
		[_gdrive_account_le, "Google Drive Account"],
		[_gdrive_folder_le, "Google Drive Sync Folder"],
	]
