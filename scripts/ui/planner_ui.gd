class_name PlannerUI
extends PanelContainer

## Unified VR & Desktop spatial UI for Skyframes.
## Emits high-level signals to Main coordinator so state stays cleanly decoupled from widgets.

signal optics_changed(optics_dict: Dictionary)
signal optics_component_action_requested(component_type: String, action: String, comp_id: String, payload: Dictionary)
signal mosaic_params_changed(params_patch: Dictionary)
signal panel_override_changed(panel_id: String, override_dict: Dictionary)
signal panel_overrides_reset()
signal selected_panel_changed(panel_id: String)
signal paint_mode_toggled(enabled: bool)
signal save_to_canvas_requested(layer_name: String, color_hex: String, notes: String)
signal export_skyframes_requested(plan_override: Dictionary)
signal export_nina_requested(plan_override: Dictionary)
signal export_nina_tree_requested(tree_root: Dictionary, base_name: String, custom_path: String)
signal import_json_requested(path: String)
signal layer_action_requested(layer_id: String, action: String)
signal catalog_target_selected(obj: Dictionary, center_mosaic: bool)
signal astap_import_requested(image_path: String, fov_hint_deg: float, astap_path: String, search_opts: Dictionary)
signal astap_cancel_requested()
signal astap_placement_begin_requested(image_path: String)
signal astap_placement_changed(patch: Dictionary)
signal astap_placement_solve_requested(astap_path: String)
signal astap_placement_cancelled()
signal skymap_layer_toggled(visible_on: bool, opacity: float)
signal skymap_clear_requested()
signal slew_to_radec_requested(ra_deg: float, dec_deg: float)
signal horizon_settings_changed(settings: Dictionary)
signal datetime_set_requested(unix_time: float)
signal location_action_requested(action: String, loc_id: String, loc_name: String, lat_deg: float, lon_deg: float)
signal earth_globe_toggled(show_on: bool)
signal globe_layers_changed(layers: Dictionary)
signal globe_live_refresh_requested()
signal ground_transparency_changed(transparency: float)
signal passthrough_changed(enabled: bool, opacity: float)
signal loupe_settings_changed(enabled: bool, zoom: float, aim_mode: int)
signal loupe_pan_requested(norm_drag: Vector2)
signal loupe_pa_nudge_requested(delta_pa_deg: float)
signal loupe_drag_state_changed(dragging: bool)
signal display_settings_changed(settings: Dictionary)
signal settings_patch_requested(patch: Dictionary)
signal audio_test_requested()
signal connections_test_requested()
signal reset_defaults_requested()
signal switch_user_requested()
signal recenter_vr_requested()
signal preferred_height_changed(height_px: int)
signal preferred_size_changed(size_px: Vector2i)
signal component_states_changed(states: Dictionary)
signal desktop_drag_delta(delta: Vector2)
signal exit_requested()

const MIN_WINDOW_HEIGHT_PX := 420
const MAX_WINDOW_HEIGHT_PX := 2000 # ~100 text rows; taller content scrolls via right thumbstick

const COMPONENT_ORDER := ["planner", "catalog", "layers", "astap", "horizon", "settings", "loupe"]
const ORB_SPECS := [
	{ "id": "planner", "name": "Mosaic Planner", "glyph": "⊞", "base": Color(0.08, 0.28, 0.68, 0.94), "active": Color(0.18, 0.68, 1.0, 0.98), "util": false },
	{ "id": "catalog", "name": "Target Catalog", "glyph": "★", "base": Color(0.11, 0.24, 0.64, 0.94), "active": Color(0.24, 0.72, 1.0, 0.98), "util": false },
	{ "id": "layers", "name": "Sky Layers", "glyph": "▤", "base": Color(0.07, 0.34, 0.68, 0.94), "active": Color(0.20, 0.80, 1.0, 0.98), "util": false },
	{ "id": "astap", "name": "ASTAP Map", "glyph": "◎", "base": Color(0.10, 0.26, 0.60, 0.94), "active": Color(0.26, 0.68, 1.0, 0.98), "util": false },
	{ "id": "horizon", "name": "Horizon & VR", "glyph": "⊕", "base": Color(0.06, 0.32, 0.58, 0.94), "active": Color(0.18, 0.84, 1.0, 0.98), "util": false },
	{ "id": "settings", "name": "Settings", "glyph": "⚙", "base": Color(0.09, 0.28, 0.56, 0.94), "active": Color(0.22, 0.78, 1.0, 0.98), "util": false },
	{ "id": "loupe", "name": "Framing Loupe", "glyph": "⌖", "base": Color(0.06, 0.38, 0.68, 0.94), "active": Color(0.22, 0.90, 1.0, 0.98), "util": false },
	{ "id": "keys", "name": "Keyboard", "glyph": "⌨", "base": Color(0.14, 0.26, 0.44, 0.94), "active": Color(0.28, 0.68, 0.96, 0.98), "util": true },
	{ "id": "exit", "name": "Exit App", "glyph": "✕", "base": Color(0.54, 0.11, 0.17, 0.95), "active": Color(0.86, 0.20, 0.26, 0.98), "util": true },
]

const LAYER_PALETTE := [
	"#ff9f43", "#2ed573", "#ff6b81", "#70a1ff",
	"#eccc68", "#a29bfe", "#1e90ff", "#ff4757",
]

var _suppress_signals: bool = false
var _vr_mode: bool = false
var _auto_popup_keyboard: bool = true
var _catalog: CatalogLoader
var _presets: Dictionary = {}
var _current_plan: Dictionary = {}
var _current_catalog_results: Array[Dictionary] = []
var _selected_layer_color: String = "#ff9f43"
var _hover_le_style: StyleBoxFlat
var _normal_le_style: StyleBoxFlat

# Sticky multi-column dock & layout containers
var _top_grab_bar: GrabLineBar
var _bot_grab_bar: GrabLineBar
var _desktop_orb_row: HBoxContainer
var _ribbon_overlay: TabRibbonOverlay
var _ribbon_spacer: Control
var _orb_buttons: Dictionary = {} # id -> BlueOrbButton
var _columns_hbox: HBoxContainer
var _component_cards: Dictionary = {} # id -> GlassPanelCard
var _component_title_lbls: Dictionary = {} # id -> Label
var _section_lbls: Array[Label] = []
var _small_lbls: Array[Label] = []
var _current_font_scale: float = 1.0
var _initialized_visibility: bool = false
var _active_components: Dictionary = {
	"planner": true,
	"catalog": false,
	"layers": false,
	"astap": false,
	"horizon": false,
	"settings": false,
	"loupe": false,
}
var _enabled_modules: Dictionary = {
	"catalog": true,
	"layers": true,
	"astap": true,
	"horizon": true,
	"loupe": true,
	"earth_moon_globe": true,
	"live_weather_aurora": true,
	"auto_popup_keyboard": true,
}
var settings_panel: SettingsPanel
var _footer_panel: PanelContainer
var _footer_user_avatar: TextureRect
var _footer_user_btn: Button
var _planner_scroll: ScrollContainer
var _planner_vb: VBoxContainer
var _layers_scroll: ScrollContainer
var _astap_scroll: ScrollContainer
var _astap_vb: VBoxContainer
var _horizon_scroll: ScrollContainer
var _horizon_vb: VBoxContainer
var _height_update_pending: bool = false
var _last_emitted_size_px: Vector2i = Vector2i(-1, -1)

var _status_label: Label
var _optics_summary_lbl: Label
var _mosaic_summary_lbl: Label
var _overlap_warn_lbl: Label
var _paint_btn: Button
var _save_canvas_btn: Button
var _export_json_btn: Button
var _save_nina_btn: Button
var _exit_btn: BlueOrbButton

# Pop-up VR & Sequence Editor overlays
var _overlay_root: Control
var _vr_keyboard: VrKeyboard
var _vr_file_browser: VrFileBrowser
var _nina_choice_popup: PanelContainer
var _nina_choice_title_lbl: Label
var _nina_choice_sub_lbl: Label
var _nina_simple_btn: Button
var _nina_simple_desc_lbl: Label
var _nina_edit_btn: Button
var _nina_edit_desc_lbl: Label
var _nina_choice_cancel_btn: Button
var _nina_editor: NinaSequenceEditor
var _pending_nina_plan: Dictionary = {}
var _file_browser_mode: String = "" # "photo", "photo_place", "json", "nina_save_as", "nina_load_editor"
var _last_focused_le: LineEdit = null
var _last_focused_sb: SpinBox = null
var _last_focused_label: String = "Text Field"

# Optics controls
var _cam_opt: OptionButton
var _cam_name_le: LineEdit
var _sensor_w_sb: SpinBox
var _sensor_h_sb: SpinBox
var _pitch_sb: SpinBox
var _lens_opt: OptionButton
var _lens_name_le: LineEdit
var _focal_sb: SpinBox
var _fnum_sb: SpinBox
var _red_opt: OptionButton
var _red_name_le: LineEdit
var _red_sb: SpinBox

# Mosaic controls
var _sizing_opt: OptionButton
var _proj_opt: OptionButton
var _cols_sb: SpinBox
var _rows_sb: SpinBox
var _area_w_sb: SpinBox
var _area_h_sb: SpinBox
var _pa_slider: HSlider
var _pa_sb: SpinBox
var _ov_unit_opt: OptionButton
var _ov_min_sb: SpinBox
var _ov_tgt_sb: SpinBox
var _ov_max_sb: SpinBox

# Individual panel editor
var _panel_opt: OptionButton
var _panel_info_lbl: Label
var _panel_ra_sb: SpinBox
var _panel_dec_sb: SpinBox
var _panel_pa_sb: SpinBox
var _panel_en_cb: CheckBox

# Catalog tab (Feature #8)
var _cat_search_le: LineEdit
var _cat_type_opt: OptionButton
var _cat_con_opt: OptionButton
var _cat_mag_sb: SpinBox
var _cat_size_sb: SpinBox
var _cat_list: ItemList

# Layers tab (Feature #9 & #4)
var _layer_name_le: LineEdit
var _layer_notes_le: LineEdit
var _layers_vbox: VBoxContainer

# Sky Map / ASTAP tab
var _astap_path_le: LineEdit
var _astap_status_lbl: Label
var _astap_activity_lbl: Label
var _astap_import_btn: Button
var _astap_place_btn: Button
var _astap_place_last_btn: Button
var _astap_cancel_btn: Button
var _astap_region_opt: OptionButton
var _astap_log_te: TextEdit
var _astap_fov_sb: SpinBox
var _astap_last_photo_path: String = ""
var _astap_place_card: PanelContainer
var _astap_place_file_lbl: Label
var _astap_place_pos_lbl: Label
var _astap_place_fov_sl: HSlider
var _astap_place_fov_sb: SpinBox
var _astap_place_pa_sl: HSlider
var _astap_place_pa_lbl: Label
var _astap_place_alpha_sl: HSlider
var _astap_place_rad_opt: OptionButton
var _astap_place_solve_btn: Button
var _astap_place_cancel_btn: Button
var _photo_vis_cb: CheckBox
var _photo_alpha_sl: HSlider
var _photo_stats_lbl: Label
var _photo_list: ItemList

# Horizon / Globe / Calendar tab
var _horizon_mode_cb: CheckBox
var _loc_opt: OptionButton
var _loc_name_le: LineEdit
var _earth_globe_btn: Button
var _globe_day_night_cb: CheckBox
var _globe_lp_cb: CheckBox
var _globe_clouds_cb: CheckBox
var _globe_aurora_cb: CheckBox
var _globe_obs_cb: CheckBox
var _globe_remote_cb: CheckBox
var _globe_cards_cb: CheckBox
var _globe_moon_cb: CheckBox
var _globe_live_status_lbl: Label
var _ground_transp_sl: HSlider
var _ground_transp_lbl: Label
var _datetime_cal: DateTimeCalendar
var _lat_sb: SpinBox
var _lon_sb: SpinBox
var _min_alt_sb: SpinBox
var _time_lbl: Label
var _moon_phase_lbl: Label
var _alt_report_lbl: Label
var _time_play_cb: CheckBox
var _passthrough_cb: CheckBox
var _passthrough_quick_cb: CheckBox
var _passthrough_opacity_sl: HSlider
var _passthrough_quick_sl: HSlider
var _passthrough_opacity_lbl: Label
var _passthrough_quick_lbl: Label

# Rightmost Square 2x-Wide Framing Loupe column
var _loupe_view_frame: PanelContainer
var _loupe_frame_style: StyleBoxFlat
var _loupe_tex_rect: TextureRect
var _loupe_zoom_sl: HSlider
var _loupe_zoom_lbl: Label
var _loupe_aim_opt: OptionButton
var _loupe_hint_lbl: Label
var _loupe_dragging: bool = false

var _view_scale_opt: OptionButton
var _star_mag_sl: HSlider
var _show_con_cb: CheckBox
var _show_grid_cb: CheckBox
var _show_dso_cb: CheckBox
var _show_dso_lbl_cb: CheckBox
var _show_panel_lbl_cb: CheckBox

func _ready() -> void:
	_apply_astro_theme()
	_build_ui()
	_build_overlays()
	_wire_all_vr_inputs()
	resized.connect(func():
		if size.x > 64.0 and size.y > 64.0:
			_layout_overlays_for_size(Vector2i(int(round(size.x)), int(round(size.y))))
		if _ribbon_overlay != null:
			_ribbon_overlay.wake_animation()
	)


func set_vr_mode(enabled: bool) -> void:
	_vr_mode = enabled
	_auto_popup_keyboard = enabled
	# In VR mode, VrUiPanel renders true 3D blue spheres, 3D flowing ribbons & 3D Quest-3 grab lines;
	# in Desktop mode, PlannerUI renders 2D shaded spheres, flowing Bezier ribbons & draggable grab lines.
	if _top_grab_bar != null:
		_top_grab_bar.visible = not enabled
	if _bot_grab_bar != null:
		_bot_grab_bar.visible = not enabled
	if _desktop_orb_row != null:
		_desktop_orb_row.visible = not enabled
	if _ribbon_overlay != null:
		_ribbon_overlay.visible = not enabled
	if _ribbon_spacer != null:
		_ribbon_spacer.visible = (not enabled) and (not get_active_component_ids().is_empty())
	_emit_component_states()
	_request_height_update()


func setup_initial_data(catalog: CatalogLoader, optics: OpticsCalculator, plan: Dictionary, presets_override: Dictionary = {}) -> void:
	_catalog = catalog
	_presets = presets_override if not presets_override.is_empty() else catalog.optics_presets
	_populate_presets()
	_populate_constellation_filter()
	sync_optics(optics)
	sync_plan(plan)
	_refresh_catalog_list()
	_apply_component_visibility()
	_emit_component_states()
	_request_height_update()


func is_component_active(comp_id: String) -> bool:
	return bool(_active_components.get(comp_id, false))


func get_active_component_ids() -> Array[String]:
	var out: Array[String] = []
	for cid in COMPONENT_ORDER:
		if bool(_active_components.get(cid, false)):
			out.append(cid)
	return out


func toggle_component(comp_id: String) -> void:
	if not _active_components.has(comp_id):
		return
	set_component_active(comp_id, not bool(_active_components[comp_id]))


func set_component_active(comp_id: String, active: bool) -> void:
	if not _active_components.has(comp_id):
		return
	if bool(_active_components[comp_id]) == active:
		return
	_active_components[comp_id] = active
	_apply_component_visibility()
	_emit_component_states()
	_request_height_update()


func on_external_orb_clicked(orb_id: String) -> void:
	match orb_id:
		"keys":
			_on_header_keyboard_clicked()
		"exit":
			exit_requested.emit()
		_:
			toggle_component(orb_id)


func _apply_component_visibility() -> void:
	var any_open := false
	var can_animate := _initialized_visibility and is_inside_tree()
	for cid in COMPONENT_ORDER:
		var on := bool(_active_components.get(cid, false))
		if on:
			any_open = true
		if _component_cards.has(cid):
			var card := _component_cards[cid] as Control
			var was_on := card.visible
			if on and not was_on:
				card.visible = true
				if can_animate and card is GlassPanelCard:
					(card as GlassPanelCard).play_open_animation()
			elif not on and was_on:
				if can_animate and not _vr_mode and _ribbon_overlay != null:
					_ribbon_overlay.notify_tab_closed(cid, card.get_global_rect())
				card.visible = false
			else:
				card.visible = on
		if _orb_buttons.has(cid):
			(_orb_buttons[cid] as BlueOrbButton).set_active(on)
	if _ribbon_spacer != null:
		_ribbon_spacer.visible = (not _vr_mode) and any_open
	if _columns_hbox != null:
		_columns_hbox.visible = any_open
	if _footer_panel != null:
		var f_was := _footer_panel.visible
		_footer_panel.visible = any_open
		if can_animate and any_open and not f_was and _footer_panel is GlassPanelCard:
			(_footer_panel as GlassPanelCard).play_open_animation()
	if _ribbon_overlay != null:
		_ribbon_overlay.sync_active_states(_active_components)
		call_deferred("_wake_ribbons_deferred")
	_initialized_visibility = true


func _wake_ribbons_deferred() -> void:
	if _ribbon_overlay != null:
		_ribbon_overlay.wake_animation()


func _emit_component_states() -> void:
	var states := _active_components.duplicate()
	states["keys"] = (_vr_keyboard != null and _vr_keyboard.visible)
	states["exit"] = false
	if _orb_buttons.has("keys"):
		(_orb_buttons["keys"] as BlueOrbButton).set_active(bool(states["keys"]))
	component_states_changed.emit(states)


func sync_optics_presets(presets_dict: Dictionary) -> void:
	_presets = presets_dict
	_populate_presets()
	_request_height_update()


func set_astap_solving_state(active: bool, banner_text: String, accent: Color = Color(1.0, 0.85, 0.35), last_photo_path: String = "") -> void:
	if last_photo_path != "":
		_astap_last_photo_path = last_photo_path
	if _astap_import_btn != null:
		_astap_import_btn.disabled = active
		_astap_import_btn.text = I18n.t("astap.solving_btn") if active else I18n.t("astap.import_btn")
	if _astap_place_btn != null:
		_astap_place_btn.disabled = active
	if _astap_place_solve_btn != null:
		_astap_place_solve_btn.disabled = active
	if _astap_cancel_btn != null:
		_astap_cancel_btn.visible = active
	if _astap_place_last_btn != null:
		var has_last := _astap_last_photo_path != "" and FileAccess.file_exists(_astap_last_photo_path)
		var card_open := _astap_place_card != null and _astap_place_card.visible
		_astap_place_last_btn.visible = (not active) and has_last and (not card_open)
	if _astap_activity_lbl != null:
		_astap_activity_lbl.text = banner_text
		_astap_activity_lbl.add_theme_color_override("font_color", accent)
	_request_height_update()


func sync_astap_placement_state(hint: Dictionary) -> void:
	## Synchronizes the Guided Sky Placement card with the live 3D PhotoPlacementOverlay pose.
	var is_active := bool(hint.get("active", false))
	if _astap_place_card != null:
		_astap_place_card.visible = is_active
	if _astap_place_last_btn != null:
		var has_last := _astap_last_photo_path != "" and FileAccess.file_exists(_astap_last_photo_path)
		_astap_place_last_btn.visible = (not is_active) and has_last and (_astap_import_btn == null or not _astap_import_btn.disabled)
	if not is_active:
		_request_height_update()
		return

	_suppress_signals = true
	var img_p := str(hint.get("image_path", ""))
	if img_p != "":
		_astap_last_photo_path = img_p
	var ra := float(hint.get("ra_deg", 0.0))
	var dec := float(hint.get("dec_deg", 0.0))
	var fov_y := clampf(float(hint.get("fov_y_deg", 5.0)), 0.25, 75.0)
	var fov_x := float(hint.get("fov_x_deg", fov_y * 1.5))
	var pa := AstroMath.wrap_deg_360(float(hint.get("pa_deg", 0.0)))
	var rad := float(hint.get("search_radius_deg", 25.0))
	var op := float(hint.get("opacity", 0.60))

	if _astap_place_file_lbl != null:
		_astap_place_file_lbl.text = img_p.get_file()
	if _astap_place_pos_lbl != null:
		_astap_place_pos_lbl.text = "Center: %s  %s  |  FoV %.1f°×%.1f°" % [
			AstroMath.format_ra_hms(ra),
			AstroMath.format_dec_dms(dec),
			fov_x,
			fov_y,
		]
	if _astap_place_fov_sb != null:
		_astap_place_fov_sb.value = fov_y
	if _astap_place_fov_sl != null:
		_astap_place_fov_sl.value = _fov_deg_to_log_slider(fov_y)
	if _astap_place_pa_sl != null:
		_astap_place_pa_sl.value = pa
	if _astap_place_pa_lbl != null:
		_astap_place_pa_lbl.text = "%.0f°" % pa
	if _astap_place_alpha_sl != null:
		_astap_place_alpha_sl.value = op
	if _astap_place_rad_opt != null:
		if rad <= 14.0:
			_astap_place_rad_opt.select(0)
		elif rad <= 32.0:
			_astap_place_rad_opt.select(1)
		else:
			_astap_place_rad_opt.select(2)
	_suppress_signals = false
	_request_height_update()


static func _fov_deg_to_log_slider(fov_deg: float) -> float:
	# Maps 0.3°..60° logarithmically onto slider 0..100 for smooth control at both 1° and 40°
	var clamped := clampf(fov_deg, 0.3, 60.0)
	return clampf((log(clamped / 0.3) / log(60.0 / 0.3)) * 100.0, 0.0, 100.0)


static func _log_slider_to_fov_deg(slider_val: float) -> float:
	var t := clampf(slider_val / 100.0, 0.0, 1.0)
	return clampf(0.3 * pow(60.0 / 0.3, t), 0.25, 75.0)


func get_selected_astap_search_opts() -> Dictionary:
	var mode_id := "all_sky"
	if _astap_region_opt != null:
		var idx := _astap_region_opt.selected
		match idx:
			1: mode_id = "view"
			2: mode_id = "target"
			3: mode_id = "north"
			4: mode_id = "south"
			_: mode_id = "all_sky"
	return { "region_choice": mode_id }


func clear_astap_log(header: String = "") -> void:
	if _astap_log_te != null:
		_astap_log_te.text = header


func append_astap_log(line: String) -> void:
	if _astap_log_te == null:
		return
	if _astap_log_te.text == "":
		_astap_log_te.text = line
	else:
		_astap_log_te.text += "\n" + line
	# Auto-scroll log to latest line
	_astap_log_te.scroll_vertical = float(maxi(0, _astap_log_te.get_line_count() - 1))


func get_active_scroll_target() -> Control:
	## Fallback scrollable Control when right-thumbstick scrolls without hovering an inner ScrollContainer.
	if _vr_file_browser != null and _vr_file_browser.visible:
		return _vr_file_browser._scroll
	if _nina_editor != null and _nina_editor.visible:
		return _nina_editor.get_scroll_target()
	for cid in COMPONENT_ORDER:
		if not bool(_active_components.get(cid, false)):
			continue
		match cid:
			"planner": return _planner_scroll
			"catalog": return _cat_list
			"layers": return _layers_scroll
			"astap": return _astap_scroll
			"horizon": return _horizon_scroll
			"settings": return settings_panel
	return null


func set_loupe_texture(tex: Texture2D) -> void:
	if _loupe_tex_rect != null:
		_loupe_tex_rect.texture = tex


func set_globe_live_status(text: String) -> void:
	if _globe_live_status_lbl != null:
		_globe_live_status_lbl.text = text


func sync_ground_transparency(transparency: float) -> void:
	var t := clampf(transparency, 0.0, 1.0)
	_suppress_signals = true
	if _ground_transp_sl != null:
		_ground_transp_sl.value = t
	if _ground_transp_lbl != null:
		_ground_transp_lbl.text = I18n.tf("horizon.ground_transp", [int(round(t * 100.0))])
	_suppress_signals = false


func set_horizon_mode_visual(enabled: bool) -> void:
	if _horizon_mode_cb != null:
		_suppress_signals = true
		_horizon_mode_cb.button_pressed = enabled
		_suppress_signals = false


func _component_natural_height(cid: String, std_col_w: float = 510.0) -> float:
	var card_chrome := 56.0 # column header + panel padding
	match cid:
		"planner":
			return (_planner_vb.get_combined_minimum_size().y if _planner_vb != null else 920.0) + card_chrome
		"catalog":
			var rows_h := float(maxi(10, _cat_list.item_count if _cat_list != null else 10)) * 26.0
			return 190.0 + rows_h + card_chrome
		"layers":
			var layers_h := _layers_vbox.get_combined_minimum_size().y if _layers_vbox != null else 160.0
			return 250.0 + maxf(140.0, layers_h + 24.0) + card_chrome
		"astap":
			var base_h := _astap_vb.get_combined_minimum_size().y if _astap_vb != null else 640.0
			var extra_photos := float(maxi(0, (_photo_list.item_count if _photo_list != null else 0) - 4)) * 26.0
			return base_h + extra_photos + card_chrome
		"horizon":
			return (_horizon_vb.get_combined_minimum_size().y if _horizon_vb != null else 920.0) + card_chrome
		"settings":
			return (settings_panel.get_natural_height() if settings_panel != null else 980.0) + card_chrome
		"loupe":
			# Square window, twice as wide as standard components (2x std_col_w square!)
			return std_col_w * 2.0
	return 560.0


func compute_preferred_height_px() -> int:
	return compute_preferred_size_px().y


func compute_preferred_size_px() -> Vector2i:
	## Computes spread-out width & stretched height for all currently open component columns.
	## Loupe column is rightmost, square, and exactly 2x as wide as standard columns!
	var active_ids := get_active_component_ids()
	var kb_open := (_vr_keyboard != null and _vr_keyboard.visible)
	var fb_open := (_vr_file_browser != null and _vr_file_browser.visible)
	var nina_choice_open := (_nina_choice_popup != null and _nina_choice_popup.visible)
	var nina_ed_open := (_nina_editor != null and _nina_editor.visible)
	var overlay_open := kb_open or fb_open or nina_choice_open or nina_ed_open

	var dock_h := 0 if _vr_mode else 128 # Top grab bar + Blue spherical orbs row + Bottom grab bar
	if active_ids.is_empty() and not overlay_open:
		if _vr_mode:
			return Vector2i(0, 0)
		return Vector2i(744, dock_h)

	var total_units := 0
	for cid in active_ids:
		total_units += 2 if cid == "loupe" else 1
	var n_open := active_ids.size()
	var ribbon_h := 34 if (not _vr_mode and n_open > 0) else 0
	# Scale column widths comfortably with active font_scale so large fonts & Finnish strings never clip!
	var base_col_w := 568.0 if total_units <= 2 else (536.0 if total_units == 3 else (504.0 if total_units == 4 else 472.0))
	var col_w := int(round(base_col_w * maxf(1.0, _current_font_scale)))
	var cols_w := total_units * col_w + maxi(0, n_open - 1) * 12
	var footer_h := int(round(82.0 * lerpf(1.0, maxf(1.0, _current_font_scale), 0.5))) if n_open > 0 else 0
	var max_col_cap := float(MAX_WINDOW_HEIGHT_PX - dock_h - ribbon_h - footer_h - 10)

	var max_col_h := 0.0
	for cid in active_ids:
		var is_loupe := (cid == "loupe")
		var nat_h := clampf(_component_natural_height(cid, float(col_w)), 380.0, max_col_cap)
		max_col_h = maxf(max_col_h, nat_h)
		if _component_cards.has(cid):
			var card := _component_cards[cid] as Control
			var desk_std_min := clampf(float(col_w) * 0.72, 340.0, 560.0) if total_units <= 3 else 280.0
			var c_min_w := float(col_w * 2 if is_loupe else col_w) if _vr_mode else (maxf(440.0, desk_std_min * 1.35) if is_loupe else desk_std_min)
			card.custom_minimum_size = Vector2(c_min_w, 0.0)
			card.size_flags_stretch_ratio = 2.0 if is_loupe else 1.0

	var total_w := maxi(cols_w, 744 if not _vr_mode else 0)
	var total_h := int(ceil(float(dock_h + ribbon_h) + max_col_h + float(footer_h) + 10.0))

	if kb_open or fb_open:
		total_w = maxi(total_w, 760)
		total_h = maxi(total_h, 660 if fb_open else 500)
	if nina_choice_open:
		total_w = maxi(total_w, 600)
		total_h = maxi(total_h, 430)
	if nina_ed_open:
		total_w = maxi(total_w, _nina_editor.get_preferred_width_px() + 24)
		total_h = maxi(total_h, _nina_editor.compute_desired_height_px() + (32 if _vr_mode else 88))

	total_h = clampi(total_h, MIN_WINDOW_HEIGHT_PX if (n_open > 0 or overlay_open) else dock_h, MAX_WINDOW_HEIGHT_PX)
	return Vector2i(total_w, total_h)


func _request_height_update() -> void:
	if _height_update_pending:
		return
	_height_update_pending = true
	call_deferred("_flush_height_update")


func _flush_height_update() -> void:
	_height_update_pending = false
	var target_sz := compute_preferred_size_px()
	_layout_overlays_for_size(target_sz)
	if target_sz != _last_emitted_size_px:
		_last_emitted_size_px = target_sz
		preferred_size_changed.emit(target_sz)
		preferred_height_changed.emit(target_sz.y)


func _layout_overlays_for_size(panel_sz: Vector2i) -> void:
	## Keep pop-up VR Keyboard, File Browser, Save N.I.N.A. Choice, and tall N.I.N.A. Sequence Editor sized cleanly.
	var avail_w := maxi(panel_sz.x, 560)
	var avail_h := maxi(panel_sz.y, 440)
	if is_inside_tree() and not _vr_mode:
		var vp_sz := get_viewport_rect().size
		if vp_sz.x > 200.0 and vp_sz.y > 200.0:
			avail_w = mini(avail_w, maxi(480, int(vp_sz.x) - 24))
			avail_h = mini(avail_h, maxi(400, int(vp_sz.y) - 24))

	if _vr_keyboard != null:
		var kb_w := clampi(avail_w - 20, 480, 840)
		var kb_h := clampi(int(float(avail_h) * 0.48), 340, 400)
		_vr_keyboard.anchor_left = 0.5
		_vr_keyboard.anchor_right = 0.5
		_vr_keyboard.anchor_top = 1.0
		_vr_keyboard.anchor_bottom = 1.0
		_vr_keyboard.offset_left = -float(kb_w) * 0.5
		_vr_keyboard.offset_right = float(kb_w) * 0.5
		_vr_keyboard.offset_top = -float(kb_h) - 20.0
		_vr_keyboard.offset_bottom = -20.0
	if _vr_file_browser != null:
		var fb_w := clampi(avail_w - 24, 520, 860)
		var fb_h := clampi(avail_h - 60, 460, 780)
		_vr_file_browser.anchor_left = 0.5
		_vr_file_browser.anchor_right = 0.5
		_vr_file_browser.anchor_top = 0.0
		_vr_file_browser.anchor_bottom = 0.0
		_vr_file_browser.offset_left = -float(fb_w) * 0.5
		_vr_file_browser.offset_right = float(fb_w) * 0.5
		_vr_file_browser.offset_top = 24.0
		_vr_file_browser.offset_bottom = 24.0 + float(fb_h)
	if _nina_choice_popup != null:
		var cw := clampi(avail_w - 32, 460, 560)
		var ch := 315
		_nina_choice_popup.anchor_left = 0.5
		_nina_choice_popup.anchor_right = 0.5
		_nina_choice_popup.anchor_top = 0.5
		_nina_choice_popup.anchor_bottom = 0.5
		_nina_choice_popup.offset_left = -float(cw) * 0.5
		_nina_choice_popup.offset_right = float(cw) * 0.5
		_nina_choice_popup.offset_top = -float(ch) * 0.5
		_nina_choice_popup.offset_bottom = float(ch) * 0.5
	if _nina_editor != null:
		var top_pad := 10 if _vr_mode else 64
		var ed_w := clampi(_nina_editor.get_preferred_width_px(), 520, maxi(520, avail_w - 12))
		var max_ed_h := maxi(360, avail_h - top_pad - 10)
		var desired_h := _nina_editor.compute_desired_height_px()
		var ed_h := clampi(desired_h, mini(520, max_ed_h), max_ed_h)
		var m_off := _nina_editor.get_manual_offset()
		_nina_editor.anchor_left = 0.5
		_nina_editor.anchor_right = 0.5
		_nina_editor.anchor_top = 0.0
		_nina_editor.anchor_bottom = 0.0
		_nina_editor.offset_left = -float(ed_w) * 0.5 + m_off.x
		_nina_editor.offset_right = float(ed_w) * 0.5 + m_off.x
		_nina_editor.offset_top = float(top_pad) + m_off.y
		_nina_editor.offset_bottom = float(top_pad + ed_h) + m_off.y


func set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


func sync_optics(optics: OpticsCalculator) -> void:
	_suppress_signals = true
	_sensor_w_sb.value = optics.sensor_width_mm
	_sensor_h_sb.value = optics.sensor_height_mm
	_pitch_sb.value = optics.pixel_pitch_um
	_focal_sb.value = optics.focal_length_mm
	_fnum_sb.value = optics.f_number
	_red_sb.value = optics.reducer_factor
	_optics_summary_lbl.text = "Eff: %.1f mm  |  f/%.2f  |  %.2f\"/px  |  FoV: %.2f° × %.2f°  |  %d×%d px" % [
		optics.effective_focal_length_mm(),
		optics.effective_f_number(),
		optics.pixel_scale_arcsec(),
		optics.fov_x_deg(),
		optics.fov_y_deg(),
		optics.resolution_x(),
		optics.resolution_y(),
	]
	_suppress_signals = false


func sync_plan(plan: Dictionary, selected_panel_id: String = "") -> void:
	_current_plan = plan
	_suppress_signals = true

	_sizing_opt.selected = clampi(int(plan.get("sizing_mode", 2)), 0, _sizing_opt.item_count - 1)
	_proj_opt.selected = clampi(int(plan.get("projection", 0)), 0, _proj_opt.item_count - 1)
	if int(plan.get("cols", 0)) > 0:
		_cols_sb.value = int(plan["cols"])
	if int(plan.get("rows", 0)) > 0:
		_rows_sb.value = int(plan["rows"])
	_area_w_sb.value = float(plan.get("desired_width_deg", 12.0))
	_area_h_sb.value = float(plan.get("desired_height_deg", 8.0))
	_pa_sb.value = float(plan.get("pa_deg", 0.0))
	_pa_slider.value = float(plan.get("pa_deg", 0.0))

	var is_px := str(plan.get("overlap_unit", "percent")) == "pixels"
	_ov_unit_opt.selected = 1 if is_px else 0
	_configure_overlap_spinboxes(is_px, plan)

	var p_count := int(plan.get("panel_count", 0))
	_mosaic_summary_lbl.text = "%d frames  |  Center: %s, %s  |  Ov: %.1f%%×%.1f%% (%d×%d px)  |  %s" % [
		p_count,
		AstroMath.format_ra_hms(float(plan.get("center_ra_deg", 0.0))),
		AstroMath.format_dec_dms(float(plan.get("center_dec_deg", 0.0))),
		float(plan.get("actual_overlap_x_pct", 0.0)),
		float(plan.get("actual_overlap_y_pct", 0.0)),
		int(round(float(plan.get("actual_overlap_x_px", 0.0)))),
		int(round(float(plan.get("actual_overlap_y_px", 0.0)))),
		str(plan.get("projection_name", "")),
	]

	var warns: Array = plan.get("warnings", [])
	if warns.is_empty():
		_overlap_warn_lbl.text = "Overlap & projection status: OK"
		_overlap_warn_lbl.add_theme_color_override("font_color", Color(0.42, 0.95, 0.62))
	else:
		_overlap_warn_lbl.text = "Warning: " + " | ".join(warns)
		_overlap_warn_lbl.add_theme_color_override("font_color", Color(1.0, 0.68, 0.25))

	# Populate individual panel editor selector
	_panel_opt.clear()
	var panels: Array = plan.get("panels", [])
	var sel_idx := 0
	var max_drop := mini(panels.size(), 250)
	for i in range(max_drop):
		var p: Dictionary = panels[i]
		var pid := str(p["id"])
		var tag := "" if bool(p.get("enabled", true)) else " [OFF]"
		_panel_opt.add_item("%s (%s, %s)%s" % [pid, str(p["ra_hms"]), str(p["dec_dms"]), tag], i)
		_panel_opt.set_item_metadata(i, pid)
		if pid == selected_panel_id:
			sel_idx = i
	if max_drop > 0:
		_panel_opt.selected = sel_idx
		_sync_selected_panel_fields(panels[sel_idx])

	_suppress_signals = false


func _sync_selected_panel_fields(p: Dictionary) -> void:
	_panel_ra_sb.value = float(p.get("ra_deg", 0.0))
	_panel_dec_sb.value = float(p.get("dec_deg", 0.0))
	_panel_pa_sb.value = float(p.get("pa_deg", 0.0))
	_panel_en_cb.button_pressed = bool(p.get("enabled", true))
	_panel_info_lbl.text = "%s  |  RA %s  |  Dec %s  |  PA %.1f°%s" % [
		str(p.get("id", "")),
		str(p.get("ra_hms", "")),
		str(p.get("dec_dms", "")),
		float(p.get("pa_deg", 0.0)),
		"  [EDITED]" if bool(p.get("custom_override", false)) else "",
	]


func sync_saved_layers(layers: Array[Dictionary]) -> void:
	for ch in _layers_vbox.get_children():
		ch.queue_free()

	if layers.is_empty():
		var empty := Label.new()
		empty.text = "No saved mosaic layers on canvas yet. Save the active mosaic above."
		empty.add_theme_color_override("font_color", Color(0.62, 0.72, 0.84))
		_layers_vbox.add_child(empty)
		_request_height_update()
		return

	for layer in layers:
		var lid := str(layer.get("id", ""))
		var card := PanelContainer.new()
		var vb := VBoxContainer.new()
		card.add_child(vb)

		var top := HBoxContainer.new()
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(16, 16)
		swatch.color = Color.from_string(str(layer.get("color", "#ff9f43")), Color.ORANGE)
		top.add_child(swatch)

		var plan: Dictionary = layer.get("plan", {})
		var title := Label.new()
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.text = " %s (%d frames)%s" % [
			str(layer.get("name", "Layer")),
			int(plan.get("panel_count", 0)),
			" [LOCKED]" if bool(layer.get("locked", false)) else "",
		]
		top.add_child(title)
		vb.add_child(top)

		var notes_txt := str(layer.get("notes", "")).strip_edges()
		if notes_txt != "":
			var nl := Label.new()
			nl.text = "Notes: " + notes_txt
			nl.add_theme_font_size_override("font_size", 12)
			nl.add_theme_color_override("font_color", Color(0.70, 0.80, 0.90))
			vb.add_child(nl)

		var btns := _make_flow_row(5, 4)
		var vis_btn := Button.new()
		vis_btn.text = "Hide" if bool(layer.get("visible", true)) else "Show"
		vis_btn.pressed.connect(func(): layer_action_requested.emit(lid, "toggle_visible"))
		btns.add_child(vis_btn)

		var lock_btn := Button.new()
		lock_btn.text = "Unlock" if bool(layer.get("locked", false)) else "Lock"
		lock_btn.pressed.connect(func(): layer_action_requested.emit(lid, "toggle_lock"))
		btns.add_child(lock_btn)

		var load_btn := Button.new()
		load_btn.text = "Edit"
		load_btn.disabled = bool(layer.get("locked", false))
		load_btn.pressed.connect(func(): layer_action_requested.emit(lid, "load"))
		btns.add_child(load_btn)

		var slew_btn := Button.new()
		slew_btn.text = "Slew"
		slew_btn.pressed.connect(func(): layer_action_requested.emit(lid, "slew"))
		btns.add_child(slew_btn)

		var exp_btn := Button.new()
		exp_btn.text = ".json"
		exp_btn.pressed.connect(func(): layer_action_requested.emit(lid, "export_skyframes"))
		btns.add_child(exp_btn)

		var nina_btn := Button.new()
		nina_btn.text = "NINA"
		nina_btn.pressed.connect(func(): open_nina_save_options(plan))
		btns.add_child(nina_btn)

		var del_btn := Button.new()
		del_btn.text = "Del"
		del_btn.disabled = bool(layer.get("locked", false))
		del_btn.pressed.connect(func(): layer_action_requested.emit(lid, "delete"))
		btns.add_child(del_btn)

		vb.add_child(btns)
		_layers_vbox.add_child(card)
	_request_height_update()


func sync_skymap_photos(photos: Array, tile_count: int, astap_exe: String) -> void:
	if astap_exe != "":
		_astap_path_le.text = astap_exe
		var dbs := AstapSolver.detect_installed_databases(astap_exe)
		var db_tag := (" [" + ", ".join(dbs).to_upper() + "]") if not dbs.is_empty() else ""
		_astap_status_lbl.text = "Local ASTAP Ready%s: %s" % [db_tag, astap_exe]
		_astap_status_lbl.add_theme_color_override("font_color", Color(0.40, 0.95, 0.62))
	else:
		_astap_status_lbl.text = "ASTAP not auto-detected — enter path to astap_cli.exe above."
		_astap_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.68, 0.30))

	_photo_stats_lbl.text = "HEALPix Equal-Area Pyramid  |  Max Res: 2.00\"/px  |  %d photos  |  %d tiles" % [
		photos.size(),
		tile_count,
	]
	_photo_list.clear()
	for ph in photos:
		var lbl := "%s  |  RA %.2f° Dec %.2f°  |  %.2f\"/px (Ord %d)" % [
			str(ph.get("file", "")),
			float(ph.get("ra_deg", 0.0)),
			float(ph.get("dec_deg", 0.0)),
			float(ph.get("pixel_scale_arcsec", 0.0)),
			int(ph.get("order", 0)),
		]
		var idx := _photo_list.add_item(lbl)
		_photo_list.set_item_metadata(idx, ph)
	_request_height_update()


func sync_locations(locations: Array[Dictionary], active_id: String, lat_deg: float, lon_deg: float, custom_name: String = "") -> void:
	_suppress_signals = true
	_loc_opt.clear()
	var sel_idx := -1
	for i in range(locations.size()):
		var loc: Dictionary = locations[i]
		var cat := str(loc.get("category", ""))
		var cat_tag := "[Rem]" if (bool(loc.get("remote_hosting", false)) or cat == "Remote Observatory") else ("[Obs]" if cat == "Observatory" else ("[Dark]" if cat == "Dark Site" else "[User]"))
		_loc_opt.add_item("%s %s (%.1f°, %.1f°)" % [cat_tag, str(loc["name"]), float(loc["lat_deg"]), float(loc["lon_deg"])])
		_loc_opt.set_item_metadata(i, loc)
		if str(loc["id"]) == active_id:
			sel_idx = i
	if sel_idx >= 0:
		_loc_opt.selected = sel_idx
		_loc_name_le.text = str(locations[sel_idx]["name"]) if custom_name == "" else custom_name
	elif custom_name != "":
		_loc_name_le.text = custom_name
	_lat_sb.value = lat_deg
	_lon_sb.value = lon_deg
	_suppress_signals = false


func _selected_location_id() -> String:
	if _loc_opt == null or _loc_opt.selected < 0:
		return ""
	var meta = _loc_opt.get_item_metadata(_loc_opt.selected)
	return str(meta["id"]) if typeof(meta) == TYPE_DICTIONARY else ""


func sync_horizon_readout(unix_time: float, lat_deg: float, lon_deg: float, alt_report: String, sync_calendar: bool = false) -> void:
	var dt := Time.get_datetime_dict_from_unix_time(int(unix_time))
	var lst := AstroMath.lst_deg(unix_time, lon_deg)
	_time_lbl.text = "UTC %04d-%02d-%02d %02d:%02d  |  LST %s  |  Lat %.2f° Lon %.2f°" % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"],
		AstroMath.format_ra_hms(lst),
		lat_deg, lon_deg,
	]
	if _moon_phase_lbl != null:
		var sun_rd := AstroMath.sun_equatorial_radec(unix_time)
		var sun_aa := AstroMath.equatorial_to_altaz(sun_rd.x, sun_rd.y, lat_deg, lon_deg, unix_time)
		var mi := AstroMath.moon_phase_info(unix_time)
		var moon_aa := AstroMath.equatorial_to_altaz(float(mi["ra_deg"]), float(mi["dec_deg"]), lat_deg, lon_deg, unix_time)
		_moon_phase_lbl.text = "Sun: %+.1f° (%s)  |  Moon: %s %d%% (Alt %+.1f°)" % [
			sun_aa.x,
			AstroMath.darkness_category(sun_aa.x),
			str(mi["phase_name"]),
			int(mi["illumination_pct"]),
			moon_aa.x,
		]
	if sync_calendar and _datetime_cal != null:
		_datetime_cal.set_from_unix_time(unix_time)
	_alt_report_lbl.text = alt_report


func sync_loupe_zoom(zoom: float) -> void:
	_suppress_signals = true
	_loupe_zoom_sl.value = zoom
	_loupe_zoom_lbl.text = "Loupe Zoom: %.1fx" % zoom
	_suppress_signals = false


func set_paint_mode_visual(enabled: bool) -> void:
	_suppress_signals = true
	_paint_btn.button_pressed = enabled
	_paint_btn.text = I18n.t("planner.paint_active") if enabled else I18n.t("planner.paint_rect")
	_suppress_signals = false


func _apply_astro_theme() -> void:
	# Outer shell is transparent so floating blue spheres, flowing ribbons, Quest-3 grab bars,
	# and sculpted 3D glass column cards float cleanly over the night sky without a bulky box.
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	var t := Theme.new()
	_build_modern_theme_styles(t, SettingsManager.COLOR_SCHEMES["deep_space"])
	theme = t


func _build_modern_theme_styles(t: Theme, palette: Dictionary) -> void:
	var panel_bd: Color = palette.get("panel_border", Color(0.28, 0.72, 0.96, 0.88))
	var accent: Color = palette.get("accent", Color(0.32, 0.84, 1.0, 1.0))
	var sec_hdr: Color = palette.get("section_hdr", Color(0.95, 0.78, 0.36, 1.0))
	var text_col: Color = palette.get("text_main", Color(0.90, 0.95, 1.0, 1.0))
	var in_bg: Color = palette.get("input_bg", Color(0.06, 0.10, 0.17, 0.96))
	var in_bd: Color = palette.get("input_border", Color(0.26, 0.50, 0.74, 0.80))
	var btn_bg: Color = palette.get("btn_bg", Color(0.09, 0.16, 0.27, 0.95))
	var btn_hv: Color = palette.get("btn_hover", Color(0.14, 0.27, 0.44, 0.98))
	var orb_a: Color = palette.get("orb_active", Color(0.20, 0.76, 1.0, 0.98))

	# 1. Sculpted 3D raised keycap Buttons & OptionButtons with refined hover glow halo
	var btn_n := StyleBoxFlat.new()
	btn_n.bg_color = btn_bg
	btn_n.border_color = Color(in_bd.r, in_bd.g, in_bd.b, 0.82)
	btn_n.border_width_top = 1
	btn_n.border_width_left = 1
	btn_n.border_width_right = 1
	btn_n.border_width_bottom = 3
	btn_n.set_corner_radius_all(7)
	btn_n.content_margin_left = 8; btn_n.content_margin_right = 8
	btn_n.content_margin_top = 5; btn_n.content_margin_bottom = 6
	btn_n.shadow_color = Color(0.0, 0.02, 0.07, 0.46)
	btn_n.shadow_size = 5
	btn_n.shadow_offset = Vector2(0.0, 2.0)

	var btn_h := StyleBoxFlat.new()
	btn_h.bg_color = btn_hv.lightened(0.05)
	btn_h.border_color = accent
	btn_h.border_width_top = 2
	btn_h.border_width_left = 1
	btn_h.border_width_right = 1
	btn_h.border_width_bottom = 3
	btn_h.set_corner_radius_all(7)
	btn_h.content_margin_left = 8; btn_h.content_margin_right = 8
	btn_h.content_margin_top = 5; btn_h.content_margin_bottom = 6
	btn_h.shadow_color = Color(accent.r, accent.g, accent.b, 0.34)
	btn_h.shadow_size = 9
	btn_h.shadow_offset = Vector2.ZERO

	var btn_p := StyleBoxFlat.new()
	btn_p.bg_color = orb_a.darkened(0.32)
	btn_p.border_color = sec_hdr
	btn_p.border_width_top = 2
	btn_p.border_width_left = 1
	btn_p.border_width_right = 1
	btn_p.border_width_bottom = 1
	btn_p.set_corner_radius_all(7)
	btn_p.content_margin_left = 8; btn_p.content_margin_right = 8
	btn_p.content_margin_top = 6; btn_p.content_margin_bottom = 5
	btn_p.shadow_color = Color(sec_hdr.r, sec_hdr.g, sec_hdr.b, 0.28)
	btn_p.shadow_size = 7
	btn_p.shadow_offset = Vector2.ZERO

	var btn_f := btn_h.duplicate()
	btn_f.border_color = sec_hdr
	btn_f.shadow_color = Color(sec_hdr.r, sec_hdr.g, sec_hdr.b, 0.30)

	var btn_d := btn_n.duplicate()
	btn_d.bg_color = btn_bg.darkened(0.30)
	btn_d.border_color = Color(in_bd.r, in_bd.g, in_bd.b, 0.32)
	btn_d.shadow_size = 0

	for cls in ["Button", "OptionButton"]:
		t.set_stylebox("normal", cls, btn_n)
		t.set_stylebox("hover", cls, btn_h)
		t.set_stylebox("pressed", cls, btn_p)
		t.set_stylebox("focus", cls, btn_f)
		t.set_stylebox("disabled", cls, btn_d)
		t.set_color("font_color", cls, text_col)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_focus_color", cls, Color.WHITE)

	# 2. Dedicated sleek glass toggle-pill styling for CheckBox (no glaring neon solid fills!)
	var cb_n := StyleBoxFlat.new()
	cb_n.bg_color = Color(in_bg.r, in_bg.g, in_bg.b, 0.72)
	cb_n.border_color = Color(in_bd.r, in_bd.g, in_bd.b, 0.50)
	cb_n.border_width_top = 1; cb_n.border_width_left = 1
	cb_n.border_width_right = 1; cb_n.border_width_bottom = 2
	cb_n.set_corner_radius_all(7)
	cb_n.content_margin_left = 7; cb_n.content_margin_right = 8
	cb_n.content_margin_top = 4; cb_n.content_margin_bottom = 5

	var cb_p := StyleBoxFlat.new()
	cb_p.bg_color = btn_bg.lerp(orb_a.darkened(0.38), 0.36)
	cb_p.bg_color.a = 0.90
	cb_p.border_color = Color(accent.r, accent.g, accent.b, 0.86)
	cb_p.border_width_top = 1; cb_p.border_width_left = 2
	cb_p.border_width_right = 1; cb_p.border_width_bottom = 2
	cb_p.set_corner_radius_all(7)
	cb_p.content_margin_left = 7; cb_p.content_margin_right = 8
	cb_p.content_margin_top = 4; cb_p.content_margin_bottom = 5
	cb_p.shadow_color = Color(accent.r, accent.g, accent.b, 0.20)
	cb_p.shadow_size = 6
	cb_p.shadow_offset = Vector2.ZERO

	var cb_h := cb_p.duplicate()
	cb_h.bg_color = btn_hv.lerp(orb_a.darkened(0.28), 0.26)
	cb_h.border_color = accent.lightened(0.15)
	cb_h.shadow_color = Color(accent.r, accent.g, accent.b, 0.32)
	cb_h.shadow_size = 8

	t.set_stylebox("normal", "CheckBox", cb_n)
	t.set_stylebox("pressed", "CheckBox", cb_p)
	t.set_stylebox("hover", "CheckBox", cb_h)
	t.set_stylebox("hover_pressed", "CheckBox", cb_h)
	t.set_stylebox("focus", "CheckBox", cb_h)
	t.set_color("font_color", "CheckBox", text_col)
	t.set_color("font_pressed_color", "CheckBox", Color.WHITE)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_hover_pressed_color", "CheckBox", Color.WHITE)

	# 3. Recessed 3D input wells for LineEdit, SpinBox & TextEdit
	if _normal_le_style == null:
		_normal_le_style = StyleBoxFlat.new()
	_normal_le_style.bg_color = in_bg.darkened(0.16)
	_normal_le_style.border_color = Color(in_bd.r, in_bd.g, in_bd.b, 0.85)
	_normal_le_style.border_width_top = 2
	_normal_le_style.border_width_left = 1
	_normal_le_style.border_width_right = 1
	_normal_le_style.border_width_bottom = 1
	_normal_le_style.set_corner_radius_all(6)
	_normal_le_style.content_margin_left = 7; _normal_le_style.content_margin_right = 7
	_normal_le_style.content_margin_top = 4; _normal_le_style.content_margin_bottom = 4

	if _hover_le_style == null:
		_hover_le_style = StyleBoxFlat.new()
	_hover_le_style.bg_color = btn_hv.darkened(0.22)
	_hover_le_style.border_color = accent
	_hover_le_style.set_border_width_all(2)
	_hover_le_style.set_corner_radius_all(6)
	_hover_le_style.content_margin_left = 7; _hover_le_style.content_margin_right = 7
	_hover_le_style.content_margin_top = 4; _hover_le_style.content_margin_bottom = 4
	_hover_le_style.shadow_color = Color(accent.r, accent.g, accent.b, 0.28)
	_hover_le_style.shadow_size = 7
	_hover_le_style.shadow_offset = Vector2.ZERO

	var le_focus := _hover_le_style.duplicate()
	le_focus.border_color = sec_hdr
	le_focus.shadow_color = Color(sec_hdr.r, sec_hdr.g, sec_hdr.b, 0.34)

	t.set_stylebox("normal", "LineEdit", _normal_le_style)
	t.set_stylebox("focus", "LineEdit", le_focus)
	t.set_color("font_color", "LineEdit", text_col)
	t.set_stylebox("normal", "TextEdit", _normal_le_style)
	t.set_stylebox("read_only", "TextEdit", _normal_le_style)
	t.set_stylebox("focus", "TextEdit", le_focus)
	t.set_color("font_color", "TextEdit", text_col)
	t.set_color("font_readonly_color", "TextEdit", Color(text_col.r, text_col.g, text_col.b, 0.90))

	# 4. Sleek glowing HSlider track + filled luminous progress bar
	var sl_bg := StyleBoxFlat.new()
	sl_bg.bg_color = in_bg.darkened(0.28)
	sl_bg.border_color = Color(in_bd.r, in_bd.g, in_bd.b, 0.55)
	sl_bg.set_border_width_all(1)
	sl_bg.set_corner_radius_all(4)
	sl_bg.content_margin_top = 3; sl_bg.content_margin_bottom = 3

	var sl_fill := StyleBoxFlat.new()
	sl_fill.bg_color = Color(accent.r, accent.g, accent.b, 0.78)
	sl_fill.set_corner_radius_all(4)
	sl_fill.shadow_color = Color(accent.r, accent.g, accent.b, 0.36)
	sl_fill.shadow_size = 6

	var sl_fill_h := sl_fill.duplicate()
	sl_fill_h.bg_color = accent.lightened(0.16)
	sl_fill_h.shadow_size = 9

	t.set_stylebox("slider", "HSlider", sl_bg)
	t.set_stylebox("grabber_area", "HSlider", sl_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", sl_fill_h)

	# 5. Slim translucent modern VScrollBar & HScrollBar pills
	var sb_track := StyleBoxFlat.new()
	sb_track.bg_color = Color(in_bg.r, in_bg.g, in_bg.b, 0.28)
	sb_track.set_corner_radius_all(4)
	sb_track.content_margin_left = 3; sb_track.content_margin_right = 3
	sb_track.content_margin_top = 3; sb_track.content_margin_bottom = 3

	var sb_grab := StyleBoxFlat.new()
	sb_grab.bg_color = Color(panel_bd.r, panel_bd.g, panel_bd.b, 0.45)
	sb_grab.set_corner_radius_all(4)
	var sb_grab_h := StyleBoxFlat.new()
	sb_grab_h.bg_color = Color(accent.r, accent.g, accent.b, 0.85)
	sb_grab_h.set_corner_radius_all(4)

	for scls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", scls, sb_track)
		t.set_stylebox("grabber", scls, sb_grab)
		t.set_stylebox("grabber_highlight", scls, sb_grab_h)
		t.set_stylebox("grabber_pressed", scls, sb_grab_h)

	# 6. Recessed ItemList & sleek PopupMenu dropdowns
	var list_panel := StyleBoxFlat.new()
	list_panel.bg_color = in_bg.darkened(0.18)
	list_panel.border_color = Color(in_bd.r, in_bd.g, in_bd.b, 0.65)
	list_panel.border_width_top = 2; list_panel.border_width_left = 1
	list_panel.border_width_right = 1; list_panel.border_width_bottom = 1
	list_panel.set_corner_radius_all(7)
	list_panel.set_content_margin_all(4)
	var list_sel := StyleBoxFlat.new()
	list_sel.bg_color = Color(accent.r, accent.g, accent.b, 0.28)
	list_sel.border_color = accent
	list_sel.set_border_width_all(1)
	list_sel.set_corner_radius_all(5)
	t.set_stylebox("panel", "ItemList", list_panel)
	t.set_stylebox("selected", "ItemList", list_sel)
	t.set_stylebox("selected_focus", "ItemList", list_sel)
	t.set_color("font_color", "ItemList", text_col)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)

	var pop_panel := StyleBoxFlat.new()
	pop_panel.bg_color = Color(in_bg.r * 0.72, in_bg.g * 0.72, in_bg.b * 0.78, 0.97)
	pop_panel.border_color = panel_bd
	pop_panel.border_width_top = 2; pop_panel.border_width_left = 1
	pop_panel.border_width_right = 1; pop_panel.border_width_bottom = 3
	pop_panel.set_corner_radius_all(8)
	pop_panel.set_content_margin_all(5)
	pop_panel.shadow_color = Color(0.0, 0.02, 0.08, 0.70)
	pop_panel.shadow_size = 12
	t.set_stylebox("panel", "PopupMenu", pop_panel)
	t.set_stylebox("hover", "PopupMenu", list_sel)
	t.set_color("font_color", "PopupMenu", text_col)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)

	# 7. Delicate theme-tinted HSeparator & Labels
	var sep := StyleBoxLine.new()
	sep.color = Color(panel_bd.r, panel_bd.g, panel_bd.b, 0.30)
	sep.thickness = 1
	sep.grow_begin = -4.0
	sep.grow_end = -4.0
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_color("font_color", "Label", text_col)

	# 8. TabContainer crisp 3D tabs
	var tab_sel := StyleBoxFlat.new()
	tab_sel.bg_color = btn_hv
	tab_sel.border_color = accent
	tab_sel.border_width_top = 2; tab_sel.border_width_left = 1
	tab_sel.border_width_right = 1; tab_sel.border_width_bottom = 2
	tab_sel.set_corner_radius_all(6)
	tab_sel.set_content_margin_all(6)
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	t.set_stylebox("tab_hovered", "TabContainer", btn_h)
	t.set_stylebox("tab_unselected", "TabContainer", btn_n)


func _build_ui() -> void:
	# Wrapper Control inside PanelContainer so flowing ribbons & pop-up overlays layer cleanly
	_overlay_root = Control.new()
	_overlay_root.name = "UiOverlayWrapper"
	_overlay_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay_root)

	# Flowing translucent Bezier ribbons drawn behind the glossy orbs & docking into open tab tops
	_ribbon_overlay = TabRibbonOverlay.new()
	_ribbon_overlay.name = "TabRibbonOverlay"
	_overlay_root.add_child(_ribbon_overlay)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 6)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(root)

	# 1. Top Quest-3 style Grab Line (Desktop mode; VR renders a true 3D capsule grab bar)
	_top_grab_bar = GrabLineBar.new()
	_top_grab_bar.name = "TopGrabLine"
	_top_grab_bar.dragged.connect(func(d: Vector2): desktop_drag_delta.emit(d))
	root.add_child(_top_grab_bar)

	# 2. Floating row of blue spherical component icons (Desktop mode; VR renders true 3D glossy spheres)
	_desktop_orb_row = HBoxContainer.new()
	_desktop_orb_row.name = "FloatingBlueOrbRow"
	_desktop_orb_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_desktop_orb_row.add_theme_constant_override("separation", 4)
	_desktop_orb_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for spec in ORB_SPECS:
		var oid := str(spec["id"])
		var is_util := bool(spec["util"])
		if oid == "keys":
			var spacer := Control.new()
			spacer.custom_minimum_size = Vector2(14.0, 1.0)
			spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_desktop_orb_row.add_child(spacer)
		var orb := BlueOrbButton.new()
		orb.name = "OrbBtn_" + oid
		orb.show_active_dot = is_util
		orb.setup(
			oid,
			str(spec["name"]),
			str(spec["glyph"]),
			spec["base"] as Color,
			spec["active"] as Color,
			19.0 if is_util else 24.0
		)
		orb.orb_clicked.connect(on_external_orb_clicked)
		orb.orb_dragged.connect(func(d: Vector2): desktop_drag_delta.emit(d))
		orb.orb_hover_changed.connect(_on_orb_hover_changed)
		_desktop_orb_row.add_child(orb)
		_orb_buttons[oid] = orb
		if oid == "exit":
			_exit_btn = orb
	root.add_child(_desktop_orb_row)

	# Graceful breathing channel for flowing orb->tab light ribbons (hidden when minimized or in VR)
	_ribbon_spacer = Control.new()
	_ribbon_spacer.name = "RibbonFlowChannel"
	_ribbon_spacer.custom_minimum_size = Vector2(0.0, 28.0)
	_ribbon_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_ribbon_spacer)

	# 3. Spread-out multi-column container row: every active component opens side-by-side underneath!
	_columns_hbox = HBoxContainer.new()
	_columns_hbox.name = "ActiveColumnsRow"
	_columns_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_columns_hbox.add_theme_constant_override("separation", 12)
	_columns_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_columns_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_columns_hbox)

	var col_defs := [
		["planner", I18n.t("col.planner"), _build_tab_optics_mosaic()],
		["catalog", I18n.t("col.catalog"), _build_tab_catalog()],
		["layers", I18n.t("col.layers"), _build_tab_layers()],
		["astap", I18n.t("col.astap"), _build_tab_skymap_astap()],
		["horizon", I18n.t("col.horizon"), _build_tab_horizon_vr()],
		["settings", I18n.t("col.settings"), _build_tab_settings()],
		["loupe", I18n.t("col.loupe"), _build_tab_loupe()],
	]
	for cd in col_defs:
		var cid := str(cd[0])
		var card := _wrap_component_column(cid, str(cd[1]), cd[2] as Control)
		_component_cards[cid] = card
		_columns_hbox.add_child(card)

	_ribbon_overlay.bind_targets(_orb_buttons, _component_cards)

	# 4. Sculpted 3D frosted glass footer bar (Map Passthrough + Opacity + User Chip + Status)
	var footer_card := GlassPanelCard.new()
	footer_card.name = "FloatingFooterBar"
	footer_card.show_header_band = false
	footer_card.corner_radius = 12.0
	footer_card.configure_palette(
		Color(0.024, 0.050, 0.102, 0.92),
		Color(0.32, 0.74, 1.0, 0.86),
		Color(0.32, 0.84, 1.0, 1.0)
	)
	footer_card.set_content_margins(11.0, 8.0, 11.0, 10.0)
	_footer_panel = footer_card

	var f_vb := VBoxContainer.new()
	f_vb.add_theme_constant_override("separation", 4)
	_footer_panel.add_child(f_vb)

	var pt_bar := HBoxContainer.new()
	pt_bar.add_theme_constant_override("separation", 8)
	_passthrough_quick_cb = CheckBox.new()
	_passthrough_quick_cb.text = "Map Passthrough"
	_passthrough_quick_cb.toggled.connect(func(on: bool):
		if not _suppress_signals:
			_sync_passthrough_ui(on, _passthrough_quick_sl.value)
			passthrough_changed.emit(on, _passthrough_quick_sl.value)
	)
	pt_bar.add_child(_passthrough_quick_cb)

	_passthrough_quick_lbl = _small_label("Opacity: 85%")
	pt_bar.add_child(_passthrough_quick_lbl)

	_passthrough_quick_sl = HSlider.new()
	_passthrough_quick_sl.min_value = 0.0; _passthrough_quick_sl.max_value = 1.0; _passthrough_quick_sl.step = 0.02; _passthrough_quick_sl.value = 0.85
	_passthrough_quick_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_passthrough_quick_sl.custom_minimum_size = Vector2(80, 0)
	_passthrough_quick_sl.value_changed.connect(func(v: float):
		if not _suppress_signals:
			_sync_passthrough_ui(_passthrough_quick_cb.button_pressed, v)
			passthrough_changed.emit(_passthrough_quick_cb.button_pressed, v)
	)
	pt_bar.add_child(_passthrough_quick_sl)

	# Compact Active User chip (avatar + name) in footer for instant 1-click user switching
	var usr_sep := VSeparator.new()
	pt_bar.add_child(usr_sep)
	_footer_user_avatar = TextureRect.new()
	_footer_user_avatar.custom_minimum_size = Vector2(26, 26)
	_footer_user_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_footer_user_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pt_bar.add_child(_footer_user_avatar)
	_footer_user_btn = Button.new()
	_footer_user_btn.text = "Observer"
	_footer_user_btn.tooltip_text = "Switch / Manage User Profile"
	_footer_user_btn.pressed.connect(func(): switch_user_requested.emit())
	pt_bar.add_child(_footer_user_btn)

	f_vb.add_child(pt_bar)

	_status_label = Label.new()
	_status_label.text = "Ready. Click blue orbs to open/minimize panels; drag top/bottom grab lines to move UI."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.74, 0.90, 0.98))
	f_vb.add_child(_status_label)
	root.add_child(_footer_panel)

	# 5. Bottom Quest-3 style Grab Line (Desktop mode; VR renders a true 3D capsule grab bar)
	_bot_grab_bar = GrabLineBar.new()
	_bot_grab_bar.name = "BottomGrabLine"
	_bot_grab_bar.dragged.connect(func(d: Vector2): desktop_drag_delta.emit(d))
	root.add_child(_bot_grab_bar)


func _on_orb_hover_changed(oid: String, hovered: bool) -> void:
	if _ribbon_overlay != null:
		_ribbon_overlay.set_hovered_tab(oid if hovered else "")
	if _component_cards.has(oid) and _component_cards[oid] is GlassPanelCard:
		(_component_cards[oid] as GlassPanelCard).set_hover_glow(hovered)


func _wrap_component_column(comp_id: String, title_text: String, content_ctrl: Control) -> PanelContainer:
	var card := GlassPanelCard.new()
	card.name = "Column_" + comp_id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 2.0 if comp_id == "loupe" else 1.0
	card.show_header_band = true
	card.header_band_height = 42.0
	card.corner_radius = 14.0
	card.configure_palette(
		Color(0.025, 0.052, 0.105, 0.92),
		Color(0.34, 0.78, 1.0, 0.90),
		Color(0.32, 0.84, 1.0, 1.0)
	)
	card.mouse_entered.connect(func():
		card.set_hover_glow(true)
		if _ribbon_overlay != null:
			_ribbon_overlay.set_hovered_tab(comp_id)
	)
	card.mouse_exited.connect(func():
		card.set_hover_glow(false)
		if _ribbon_overlay != null:
			_ribbon_overlay.set_hovered_tab("")
	)
	card.resized.connect(func():
		if _ribbon_overlay != null:
			_ribbon_overlay.wake_animation()
	)

	var cvb := VBoxContainer.new()
	cvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cvb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cvb.add_theme_constant_override("separation", 7)
	card.add_child(cvb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	var title := Label.new()
	title.text = title_text
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.52, 0.90, 1.0))
	_component_title_lbls[comp_id] = title
	hdr.add_child(title)

	var min_btn := Button.new()
	min_btn.text = "—"
	min_btn.custom_minimum_size = Vector2(30, 24)
	min_btn.focus_mode = Control.FOCUS_NONE
	min_btn.tooltip_text = "Minimize " + title_text
	min_btn.pressed.connect(func(): set_component_active(comp_id, false))
	hdr.add_child(min_btn)
	cvb.add_child(hdr)

	var hdr_gap := Control.new()
	hdr_gap.custom_minimum_size = Vector2(0.0, 2.0)
	hdr_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cvb.add_child(hdr_gap)

	content_ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_ctrl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cvb.add_child(content_ctrl)
	return card


func _build_tab_optics_mosaic() -> Control:
	_planner_scroll = ScrollContainer.new()
	_planner_scroll.name = "Planner"
	_planner_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_planner_vb = VBoxContainer.new()
	_planner_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_planner_vb.add_theme_constant_override("separation", 6)
	_planner_scroll.add_child(_planner_vb)
	var vb := _planner_vb

	# --- Optical Train (with Save / Edit / Remove for Camera, Lens, Reducer) ---
	vb.add_child(_section_label("OPTICAL TRAIN (SAVE / EDIT / REMOVE COMPONENTS)"))

	var cam_row := HBoxContainer.new()
	cam_row.add_child(_small_label("Camera:", 64))
	_cam_opt = OptionButton.new()
	_cam_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cam_opt.fit_to_longest_item = false
	_cam_opt.clip_text = true
	_cam_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_cam_opt.item_selected.connect(_on_cam_preset_selected)
	cam_row.add_child(_cam_opt)
	vb.add_child(cam_row)

	var sens_row := _make_flow_row(6, 4)
	sens_row.add_child(_small_label("Sensor W/H(mm):"))
	_sensor_w_sb = _make_spinbox(1.0, 100.0, 0.1, 23.5, _emit_optics)
	_sensor_h_sb = _make_spinbox(1.0, 100.0, 0.1, 15.6, _emit_optics)
	sens_row.add_child(_sensor_w_sb)
	sens_row.add_child(_sensor_h_sb)
	sens_row.add_child(_small_label("Pitch(µm):"))
	_pitch_sb = _make_spinbox(0.5, 25.0, 0.01, 3.76, _emit_optics)
	sens_row.add_child(_pitch_sb)
	vb.add_child(sens_row)

	var cam_crud := HBoxContainer.new()
	cam_crud.add_child(_small_label("Name:", 44))
	_cam_name_le = LineEdit.new()
	_cam_name_le.placeholder_text = "Camera preset name..."
	_cam_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cam_crud.add_child(_cam_name_le)
	var cam_save := Button.new(); cam_save.text = "+ Save"
	cam_save.pressed.connect(func():
		optics_component_action_requested.emit("camera", "save_new", "", {
			"name": _cam_name_le.text.strip_edges(),
			"sensor_width_mm": _sensor_w_sb.value,
			"sensor_height_mm": _sensor_h_sb.value,
			"pixel_pitch_um": _pitch_sb.value,
		})
	)
	var cam_upd := Button.new(); cam_upd.text = "Update"
	cam_upd.pressed.connect(func():
		var cid := _selected_opt_id(_cam_opt)
		if cid != "":
			optics_component_action_requested.emit("camera", "update", cid, {
				"name": _cam_name_le.text.strip_edges(),
				"sensor_width_mm": _sensor_w_sb.value,
				"sensor_height_mm": _sensor_h_sb.value,
				"pixel_pitch_um": _pitch_sb.value,
			})
	)
	var cam_del := Button.new(); cam_del.text = "Remove"
	cam_del.pressed.connect(func():
		var cid := _selected_opt_id(_cam_opt)
		if cid != "":
			optics_component_action_requested.emit("camera", "remove", cid, {})
	)
	cam_crud.add_child(cam_save); cam_crud.add_child(cam_upd); cam_crud.add_child(cam_del)
	vb.add_child(cam_crud)

	var lens_row := HBoxContainer.new()
	lens_row.add_child(_small_label("Lens:", 64))
	_lens_opt = OptionButton.new()
	_lens_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lens_opt.fit_to_longest_item = false
	_lens_opt.clip_text = true
	_lens_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lens_opt.item_selected.connect(_on_lens_preset_selected)
	lens_row.add_child(_lens_opt)
	vb.add_child(lens_row)

	var opt_row := HBoxContainer.new()
	opt_row.add_child(_small_label("Focal(mm):"))
	_focal_sb = _make_spinbox(4.0, 5000.0, 1.0, 300.0, _emit_optics)
	opt_row.add_child(_focal_sb)
	opt_row.add_child(_small_label("f/:"))
	_fnum_sb = _make_spinbox(0.5, 32.0, 0.1, 2.8, _emit_optics)
	opt_row.add_child(_fnum_sb)
	vb.add_child(opt_row)

	var lens_crud := HBoxContainer.new()
	lens_crud.add_child(_small_label("Name:", 44))
	_lens_name_le = LineEdit.new()
	_lens_name_le.placeholder_text = "Lens / telescope name..."
	_lens_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lens_crud.add_child(_lens_name_le)
	var lens_save := Button.new(); lens_save.text = "+ Save"
	lens_save.pressed.connect(func():
		optics_component_action_requested.emit("lens", "save_new", "", {
			"name": _lens_name_le.text.strip_edges(),
			"focal_length_mm": _focal_sb.value,
			"f_number": _fnum_sb.value,
			"recommended_reducer_id": _selected_opt_id(_red_opt),
		})
	)
	var lens_upd := Button.new(); lens_upd.text = "Update"
	lens_upd.pressed.connect(func():
		var lid := _selected_opt_id(_lens_opt)
		if lid != "":
			optics_component_action_requested.emit("lens", "update", lid, {
				"name": _lens_name_le.text.strip_edges(),
				"focal_length_mm": _focal_sb.value,
				"f_number": _fnum_sb.value,
				"recommended_reducer_id": _selected_opt_id(_red_opt),
			})
	)
	var lens_del := Button.new(); lens_del.text = "Remove"
	lens_del.pressed.connect(func():
		var lid := _selected_opt_id(_lens_opt)
		if lid != "":
			optics_component_action_requested.emit("lens", "remove", lid, {})
	)
	lens_crud.add_child(lens_save); lens_crud.add_child(lens_upd); lens_crud.add_child(lens_del)
	vb.add_child(lens_crud)

	var red_row := HBoxContainer.new()
	red_row.add_child(_small_label("Reducer:", 64))
	_red_opt = OptionButton.new()
	_red_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_red_opt.fit_to_longest_item = false
	_red_opt.clip_text = true
	_red_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_red_opt.item_selected.connect(_on_reducer_preset_selected)
	red_row.add_child(_red_opt)
	_red_sb = _make_spinbox(0.25, 5.0, 0.01, 0.71, _emit_optics)
	red_row.add_child(_red_sb)
	vb.add_child(red_row)

	var red_crud := HBoxContainer.new()
	red_crud.add_child(_small_label("Name:", 44))
	_red_name_le = LineEdit.new()
	_red_name_le.placeholder_text = "Reducer / extender name..."
	_red_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	red_crud.add_child(_red_name_le)
	var red_save := Button.new(); red_save.text = "+ Save"
	red_save.pressed.connect(func():
		optics_component_action_requested.emit("reducer", "save_new", "", {
			"name": _red_name_le.text.strip_edges(),
			"factor": _red_sb.value,
		})
	)
	var red_upd := Button.new(); red_upd.text = "Update"
	red_upd.pressed.connect(func():
		var rid := _selected_opt_id(_red_opt)
		if rid != "":
			optics_component_action_requested.emit("reducer", "update", rid, {
				"name": _red_name_le.text.strip_edges(),
				"factor": _red_sb.value,
			})
	)
	var red_del := Button.new(); red_del.text = "Remove"
	red_del.pressed.connect(func():
		var rid := _selected_opt_id(_red_opt)
		if rid != "":
			optics_component_action_requested.emit("reducer", "remove", rid, {})
	)
	red_crud.add_child(red_save); red_crud.add_child(red_upd); red_crud.add_child(red_del)
	vb.add_child(red_crud)

	_optics_summary_lbl = Label.new()
	_optics_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_optics_summary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_optics_summary_lbl.add_theme_color_override("font_color", Color(0.50, 0.94, 0.88))
	_optics_summary_lbl.add_theme_font_size_override("font_size", 13)
	_small_lbls.append(_optics_summary_lbl)
	vb.add_child(_optics_summary_lbl)

	vb.add_child(HSeparator.new())
	vb.add_child(_section_label("MOSAIC PLANNING, PROJECTION & OVERLAP"))

	# Paint Mode toggle + quick full-sky/hemisphere
	var tool_row := HBoxContainer.new()
	_paint_btn = Button.new()
	_paint_btn.toggle_mode = true
	_paint_btn.text = "Paint Rectangle on Sky"
	_paint_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_btn.toggled.connect(func(on: bool):
		if not _suppress_signals:
			set_paint_mode_visual(on)
			paint_mode_toggled.emit(on)
	)
	tool_row.add_child(_paint_btn)
	vb.add_child(tool_row)

	var mode_row := HBoxContainer.new()
	mode_row.add_child(_small_label("Mode:", 55))
	_sizing_opt = OptionButton.new()
	_configure_opt(_sizing_opt)
	for sname in MosaicSolver.SIZING_NAMES:
		_sizing_opt.add_item(sname)
	_sizing_opt.item_selected.connect(func(i: int):
		if not _suppress_signals:
			mosaic_params_changed.emit({ "sizing_mode": i })
	)
	mode_row.add_child(_sizing_opt)
	vb.add_child(mode_row)

	var proj_row := HBoxContainer.new()
	proj_row.add_child(_small_label("Proj:", 55))
	_proj_opt = OptionButton.new()
	_configure_opt(_proj_opt)
	for pname in MosaicSolver.PROJECTION_NAMES:
		_proj_opt.add_item(pname)
	_proj_opt.item_selected.connect(func(i: int):
		if not _suppress_signals:
			mosaic_params_changed.emit({ "projection": i })
	)
	proj_row.add_child(_proj_opt)
	vb.add_child(proj_row)

	var grid_row := HBoxContainer.new()
	grid_row.add_child(_small_label("Cols(X):"))
	_cols_sb = _make_spinbox(1, 80, 1, 2, func():
		mosaic_params_changed.emit({ "sizing_mode": MosaicSolver.SizingMode.MANUAL_GRID, "cols": int(_cols_sb.value) })
	)
	grid_row.add_child(_cols_sb)
	grid_row.add_child(_small_label("Rows(Y):"))
	_rows_sb = _make_spinbox(1, 80, 1, 2, func():
		mosaic_params_changed.emit({ "sizing_mode": MosaicSolver.SizingMode.MANUAL_GRID, "rows": int(_rows_sb.value) })
	)
	grid_row.add_child(_rows_sb)
	vb.add_child(grid_row)

	var area_row := HBoxContainer.new()
	area_row.add_child(_small_label("Area W°:"))
	_area_w_sb = _make_spinbox(0.5, 360.0, 0.5, 12.0, func():
		mosaic_params_changed.emit({ "sizing_mode": MosaicSolver.SizingMode.ANGULAR_AREA, "desired_width_deg": _area_w_sb.value })
	)
	area_row.add_child(_area_w_sb)
	area_row.add_child(_small_label("Area H°:"))
	_area_h_sb = _make_spinbox(0.5, 180.0, 0.5, 8.0, func():
		mosaic_params_changed.emit({ "sizing_mode": MosaicSolver.SizingMode.ANGULAR_AREA, "desired_height_deg": _area_h_sb.value })
	)
	area_row.add_child(_area_h_sb)
	vb.add_child(area_row)

	var pa_row := HBoxContainer.new()
	pa_row.add_child(_small_label("Rot PA°:"))
	_pa_slider = HSlider.new()
	_pa_slider.min_value = 0.0; _pa_slider.max_value = 360.0; _pa_slider.step = 0.5
	_pa_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pa_slider.value_changed.connect(func(v: float):
		if not _suppress_signals:
			_suppress_signals = true; _pa_sb.value = v; _suppress_signals = false
			mosaic_params_changed.emit({ "pa_deg": v })
	)
	pa_row.add_child(_pa_slider)
	_pa_sb = _make_spinbox(0.0, 360.0, 0.5, 0.0, func():
		_suppress_signals = true; _pa_slider.value = _pa_sb.value; _suppress_signals = false
		mosaic_params_changed.emit({ "pa_deg": _pa_sb.value })
	)
	pa_row.add_child(_pa_sb)
	vb.add_child(pa_row)

	var ov_row1 := HBoxContainer.new()
	ov_row1.add_child(_small_label("Overlap:"))
	_ov_unit_opt = OptionButton.new()
	_configure_opt(_ov_unit_opt)
	_ov_unit_opt.add_item("Percent (%)")
	_ov_unit_opt.add_item("Pixels (px)")
	_ov_unit_opt.item_selected.connect(func(i: int):
		if not _suppress_signals:
			mosaic_params_changed.emit({ "overlap_unit": "pixels" if i == 1 else "percent" })
	)
	ov_row1.add_child(_ov_unit_opt)
	vb.add_child(ov_row1)

	var ov_row2 := _make_flow_row(6, 4)
	ov_row2.add_child(_small_label("Min:"))
	_ov_min_sb = _make_spinbox(0.0, 90.0, 1.0, 10.0, _emit_overlap_values)
	ov_row2.add_child(_ov_min_sb)
	ov_row2.add_child(_small_label("Target:"))
	_ov_tgt_sb = _make_spinbox(0.0, 90.0, 1.0, 15.0, _emit_overlap_values)
	ov_row2.add_child(_ov_tgt_sb)
	ov_row2.add_child(_small_label("Max:"))
	_ov_max_sb = _make_spinbox(0.0, 95.0, 1.0, 30.0, _emit_overlap_values)
	ov_row2.add_child(_ov_max_sb)
	vb.add_child(ov_row2)

	_mosaic_summary_lbl = Label.new()
	_mosaic_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mosaic_summary_lbl.add_theme_font_size_override("font_size", 12)
	vb.add_child(_mosaic_summary_lbl)

	_overlap_warn_lbl = Label.new()
	_overlap_warn_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_overlap_warn_lbl.add_theme_font_size_override("font_size", 12)
	vb.add_child(_overlap_warn_lbl)

	# --- Individual Frame Editor ---
	vb.add_child(HSeparator.new())
	vb.add_child(_section_label("INDIVIDUAL PANEL EDITOR (ANY GRID)"))

	var p_sel_row := HBoxContainer.new()
	_panel_opt = OptionButton.new()
	_panel_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_opt.fit_to_longest_item = false
	_panel_opt.clip_text = true
	_panel_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_panel_opt.item_selected.connect(_on_panel_dropdown_selected)
	p_sel_row.add_child(_panel_opt)
	var rst_btn := Button.new()
	rst_btn.text = "Reset Edits"
	rst_btn.pressed.connect(func(): panel_overrides_reset.emit())
	p_sel_row.add_child(rst_btn)
	vb.add_child(p_sel_row)

	_panel_info_lbl = Label.new()
	_panel_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel_info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_info_lbl.add_theme_font_size_override("font_size", 12)
	_small_lbls.append(_panel_info_lbl)
	vb.add_child(_panel_info_lbl)

	var p_edit_row1 := _make_flow_row(6, 4)
	p_edit_row1.add_child(_small_label("RA°:", 38))
	_panel_ra_sb = _make_spinbox(0.0, 360.0, 0.05, 0.0, _emit_panel_override)
	p_edit_row1.add_child(_panel_ra_sb)
	p_edit_row1.add_child(_small_label("Dec°:", 42))
	_panel_dec_sb = _make_spinbox(-90.0, 90.0, 0.05, 0.0, _emit_panel_override)
	p_edit_row1.add_child(_panel_dec_sb)
	vb.add_child(p_edit_row1)

	var p_edit_row2 := HBoxContainer.new()
	p_edit_row2.add_child(_small_label("PA°:", 38))
	_panel_pa_sb = _make_spinbox(0.0, 360.0, 0.5, 0.0, _emit_panel_override)
	p_edit_row2.add_child(_panel_pa_sb)
	_panel_en_cb = CheckBox.new()
	_panel_en_cb.text = "Panel Enabled"
	_panel_en_cb.button_pressed = true
	_panel_en_cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_en_cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel_en_cb.toggled.connect(func(_v): _emit_panel_override())
	p_edit_row2.add_child(_panel_en_cb)
	vb.add_child(p_edit_row2)

	# Quick save / export bar
	vb.add_child(HSeparator.new())
	var act_row := _make_flow_row(6, 5)
	_save_canvas_btn = Button.new()
	_save_canvas_btn.text = I18n.t("planner.save_canvas", "Save to Sky Canvas")
	_save_canvas_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_canvas_btn.pressed.connect(func():
		save_to_canvas_requested.emit(
			_layer_name_le.text if _layer_name_le != null and _layer_name_le.text.strip_edges() != "" else str(_current_plan.get("name", "Mosaic")),
			_selected_layer_color,
			_layer_notes_le.text if _layer_notes_le != null else ""
		)
	)
	act_row.add_child(_save_canvas_btn)

	_export_json_btn = Button.new()
	_export_json_btn.text = I18n.t("planner.export_json", "Export .json")
	_export_json_btn.pressed.connect(func(): export_skyframes_requested.emit({}))
	act_row.add_child(_export_json_btn)

	_save_nina_btn = Button.new()
	_save_nina_btn.text = I18n.t("planner.export_nina", "Save N.I.N.A.")
	_save_nina_btn.pressed.connect(func(): open_nina_save_options({}))
	act_row.add_child(_save_nina_btn)
	vb.add_child(act_row)

	return _planner_scroll


func _build_tab_catalog() -> Control:
	var vb := VBoxContainer.new()
	vb.name = "Catalog"
	vb.add_theme_constant_override("separation", 6)

	var s_row := HBoxContainer.new()
	_cat_search_le = LineEdit.new()
	_cat_search_le.placeholder_text = "Search M31, Orion, Veil, NGC7000, Sirius..."
	_cat_search_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cat_search_le.text_changed.connect(func(_t): _refresh_catalog_list())
	s_row.add_child(_cat_search_le)

	var kb_open := Button.new()
	kb_open.text = "⌨ Type"
	kb_open.focus_mode = Control.FOCUS_NONE
	kb_open.pressed.connect(func():
		_vr_keyboard.open_for_line_edit(_cat_search_le, "Search Catalog")
	)
	s_row.add_child(kb_open)
	vb.add_child(s_row)

	var f_row1 := HBoxContainer.new()
	f_row1.add_child(_small_label("Type:"))
	_cat_type_opt = OptionButton.new()
	_configure_opt(_cat_type_opt)
	for t in ["All", "Nebulae", "Galaxies", "Planetary / SNR", "Clusters", "Stars"]:
		_cat_type_opt.add_item(t)
	_cat_type_opt.item_selected.connect(func(_i): _refresh_catalog_list())
	f_row1.add_child(_cat_type_opt)

	f_row1.add_child(_small_label("Const:"))
	_cat_con_opt = OptionButton.new()
	_configure_opt(_cat_con_opt)
	_cat_con_opt.item_selected.connect(func(_i): _refresh_catalog_list())
	f_row1.add_child(_cat_con_opt)
	vb.add_child(f_row1)

	var f_row2 := _make_flow_row(6, 4)
	f_row2.add_child(_small_label("Max Mag:"))
	_cat_mag_sb = _make_spinbox(1.0, 20.0, 0.5, 16.0, _refresh_catalog_list)
	f_row2.add_child(_cat_mag_sb)
	f_row2.add_child(_small_label("Min Size('):"))
	_cat_size_sb = _make_spinbox(0.0, 600.0, 5.0, 0.0, _refresh_catalog_list)
	f_row2.add_child(_cat_size_sb)
	vb.add_child(f_row2)

	_cat_list = ItemList.new()
	_cat_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cat_list.item_activated.connect(func(idx: int):
		if idx >= 0 and idx < _current_catalog_results.size():
			catalog_target_selected.emit(_current_catalog_results[idx], true)
	)
	vb.add_child(_cat_list)

	var btn_row := HBoxContainer.new()
	var slew_center := Button.new()
	slew_center.text = "Slew & Center Mosaic"
	slew_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slew_center.pressed.connect(func():
		var sel := _cat_list.get_selected_items()
		if sel.size() > 0 and sel[0] < _current_catalog_results.size():
			catalog_target_selected.emit(_current_catalog_results[sel[0]], true)
	)
	btn_row.add_child(slew_center)

	var slew_only := Button.new()
	slew_only.text = "Slew Sky Only"
	slew_only.pressed.connect(func():
		var sel := _cat_list.get_selected_items()
		if sel.size() > 0 and sel[0] < _current_catalog_results.size():
			catalog_target_selected.emit(_current_catalog_results[sel[0]], false)
	)
	btn_row.add_child(slew_only)
	vb.add_child(btn_row)

	return vb


func _build_tab_layers() -> Control:
	var vb := VBoxContainer.new()
	vb.name = "Layers"
	vb.add_theme_constant_override("separation", 6)

	vb.add_child(_section_label("SAVE ACTIVE MOSAIC TO SKY CANVAS"))

	var n_row := HBoxContainer.new()
	n_row.add_child(_small_label("Name:", 55))
	_layer_name_le = LineEdit.new()
	_layer_name_le.text = "Orion Mosaic"
	_layer_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n_row.add_child(_layer_name_le)
	vb.add_child(n_row)

	var nt_row := HBoxContainer.new()
	nt_row.add_child(_small_label("Notes:", 55))
	_layer_notes_le = LineEdit.new()
	_layer_notes_le.placeholder_text = "e.g., 213mm f/2, 2h/panel, Moon < 20%"
	_layer_notes_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nt_row.add_child(_layer_notes_le)
	vb.add_child(nt_row)

	var col_row := _make_flow_row(5, 4)
	col_row.add_child(_small_label("Color:", 55))
	for hex_c in LAYER_PALETTE:
		var b := Button.new()
		b.custom_minimum_size = Vector2(28, 24)
		var st := StyleBoxFlat.new()
		st.bg_color = Color.from_string(hex_c, Color.ORANGE)
		st.set_corner_radius_all(4)
		b.add_theme_stylebox_override("normal", st)
		b.add_theme_stylebox_override("hover", st)
		b.pressed.connect(func():
			_selected_layer_color = hex_c
			set_status("Selected canvas layer color: " + hex_c)
		)
		col_row.add_child(b)
	vb.add_child(col_row)

	var sv_row := HBoxContainer.new()
	var save_btn := Button.new()
	save_btn.text = "Save Grid to Sky Canvas"
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	save_btn.pressed.connect(func():
		save_to_canvas_requested.emit(_layer_name_le.text.strip_edges(), _selected_layer_color, _layer_notes_le.text.strip_edges())
	)
	sv_row.add_child(save_btn)

	var imp_btn := Button.new()
	imp_btn.text = "Import .json / N.I.N.A."
	imp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	imp_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	imp_btn.pressed.connect(func():
		_file_browser_mode = "json"
		var docs := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
		var sky_docs := docs.path_join("Skyframes") if docs != "" else ""
		var start_d := sky_docs if DirAccess.dir_exists_absolute(sky_docs) else docs
		_vr_file_browser.open_browser("Import Skyframes / N.I.N.A. JSON", PackedStringArray(["json"]), start_d)
	)
	sv_row.add_child(imp_btn)
	vb.add_child(sv_row)

	vb.add_child(HSeparator.new())
	vb.add_child(_section_label("SAVED CANVAS LAYERS (MULTI-MOSAIC)"))

	_layers_scroll = ScrollContainer.new()
	_layers_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_layers_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_layers_vbox = VBoxContainer.new()
	_layers_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layers_vbox.add_theme_constant_override("separation", 6)
	_layers_scroll.add_child(_layers_vbox)
	vb.add_child(_layers_scroll)

	return vb


func _build_tab_skymap_astap() -> Control:
	_astap_scroll = ScrollContainer.new()
	_astap_scroll.name = "ASTAP Map"
	_astap_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_astap_vb = VBoxContainer.new()
	_astap_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_vb.add_theme_constant_override("separation", 6)
	_astap_scroll.add_child(_astap_vb)
	var vb := _astap_vb

	vb.add_child(_section_label("EQUAL-AREA HEALPIX PHOTO SKY MAP (MAX 2\"/PX)"))

	_photo_stats_lbl = Label.new()
	_photo_stats_lbl.text = "HEALPix Equal-Area Pyramid  |  Max Res: 2.00\"/px  |  0 photos  |  0 tiles"
	_photo_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_photo_stats_lbl.add_theme_color_override("font_color", Color(0.55, 0.92, 0.96))
	vb.add_child(_photo_stats_lbl)

	var vis_row := HBoxContainer.new()
	_photo_vis_cb = CheckBox.new()
	_photo_vis_cb.text = "Show Photo Layer"
	_photo_vis_cb.button_pressed = true
	_photo_vis_cb.toggled.connect(func(_v): skymap_layer_toggled.emit(_photo_vis_cb.button_pressed, _photo_alpha_sl.value))
	vis_row.add_child(_photo_vis_cb)
	vis_row.add_child(_small_label("Opacity:"))
	_photo_alpha_sl = HSlider.new()
	_photo_alpha_sl.min_value = 0.1; _photo_alpha_sl.max_value = 1.0; _photo_alpha_sl.step = 0.05; _photo_alpha_sl.value = 0.88
	_photo_alpha_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_photo_alpha_sl.value_changed.connect(func(_v): skymap_layer_toggled.emit(_photo_vis_cb.button_pressed, _photo_alpha_sl.value))
	vis_row.add_child(_photo_alpha_sl)
	vb.add_child(vis_row)

	vb.add_child(HSeparator.new())
	vb.add_child(_section_label("LOCAL ASTAP PLATE SOLVER"))

	var p_row := HBoxContainer.new()
	p_row.add_child(_small_label("ASTAP:"))
	_astap_path_le = LineEdit.new()
	_astap_path_le.text = "C:/Program Files/astap/astap_cli.exe"
	_astap_path_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_row.add_child(_astap_path_le)
	vb.add_child(p_row)

	_astap_status_lbl = Label.new()
	_astap_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_astap_status_lbl.add_theme_font_size_override("font_size", 12)
	vb.add_child(_astap_status_lbl)

	var reg_row := HBoxContainer.new()
	reg_row.add_child(_small_label("Search Sky:", 78))
	_astap_region_opt = OptionButton.new()
	_configure_opt(_astap_region_opt)
	_astap_region_opt.add_item("All-Sky (Both Hemispheres)")
	_astap_region_opt.add_item("Around Current Sky View (±35°)")
	_astap_region_opt.add_item("Around Mosaic Target (±25°)")
	_astap_region_opt.add_item("Northern Hemisphere (Dec >= -5°)")
	_astap_region_opt.add_item("Southern Hemisphere (Dec <= +5°)")
	_astap_region_opt.select(0)
	_astap_region_opt.tooltip_text = "Choose All-Sky for any hemisphere, or restrict to current sky view / mosaic target for ~1s solving."
	reg_row.add_child(_astap_region_opt)
	vb.add_child(reg_row)

	var fov_row := _make_flow_row(6, 4)
	fov_row.add_child(_small_label("FoV Hint (°; 0=Auto):"))
	_astap_fov_sb = _make_spinbox(0.0, 90.0, 0.1, 0.0, func(): pass)
	_astap_fov_sb.tooltip_text = "0 = Auto sweep across wide-field, telephoto & deep-sky (works for cropped photos). Any rough value is auto-bracketed."
	fov_row.add_child(_astap_fov_sb)
	var use_opt_fov := Button.new()
	use_opt_fov.text = "Use Lens FoV"
	use_opt_fov.pressed.connect(func():
		var od: Dictionary = _current_plan.get("optics", {})
		_astap_fov_sb.value = float(od.get("fov_y_deg", 0.0))
	)
	fov_row.add_child(use_opt_fov)
	vb.add_child(fov_row)

	var imp_row := HBoxContainer.new()
	_astap_import_btn = Button.new()
	_astap_import_btn.text = "Import Photo & Solve (ASTAP)"
	_astap_import_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_import_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_astap_import_btn.pressed.connect(func():
		_file_browser_mode = "photo"
		_vr_file_browser.open_browser(
			"Select Astrophotograph for ASTAP Plate Solve",
			PackedStringArray(["png", "jpg", "jpeg", "tif", "tiff", "fit", "fits", "fts"])
		)
	)
	imp_row.add_child(_astap_import_btn)

	_astap_place_btn = Button.new()
	_astap_place_btn.text = "◎ Place & Scale on Sky..."
	_astap_place_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_place_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_astap_place_btn.tooltip_text = "Overlay a translucent preview of your photo on the sky dome to roughly position & scale it for an instant ~1s ASTAP solve."
	_astap_place_btn.pressed.connect(func():
		_file_browser_mode = "photo_place"
		_vr_file_browser.open_browser(
			"Select Photo to Roughly Place & Scale on Sky",
			PackedStringArray(["png", "jpg", "jpeg", "tif", "tiff", "fit", "fits", "fts"])
		)
	)
	imp_row.add_child(_astap_place_btn)
	vb.add_child(imp_row)

	var imp_row2 := HBoxContainer.new()
	_astap_cancel_btn = Button.new()
	_astap_cancel_btn.text = "■ Cancel"
	_astap_cancel_btn.visible = false
	_astap_cancel_btn.pressed.connect(func(): astap_cancel_requested.emit())
	imp_row2.add_child(_astap_cancel_btn)

	_astap_place_last_btn = Button.new()
	_astap_place_last_btn.text = "◎ Place Last Photo on Sky"
	_astap_place_last_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_place_last_btn.visible = false
	_astap_place_last_btn.pressed.connect(func():
		if _astap_last_photo_path != "" and FileAccess.file_exists(_astap_last_photo_path):
			astap_placement_begin_requested.emit(_astap_last_photo_path)
	)
	imp_row2.add_child(_astap_place_last_btn)

	var clr_btn := Button.new()
	clr_btn.text = "Clear Tiles"
	clr_btn.pressed.connect(func(): skymap_clear_requested.emit())
	imp_row2.add_child(clr_btn)
	vb.add_child(imp_row2)

	# Interactive Guided Sky Placement Helper Card (visible when user places/scales a photo on the sky dome)
	_astap_place_card = PanelContainer.new()
	var pc_sb := StyleBoxFlat.new()
	pc_sb.bg_color = Color(0.08, 0.14, 0.24, 0.95)
	pc_sb.border_color = Color(0.95, 0.80, 0.28, 0.88)
	pc_sb.set_border_width_all(2)
	pc_sb.set_corner_radius_all(8)
	pc_sb.content_margin_left = 8; pc_sb.content_margin_right = 8
	pc_sb.content_margin_top = 6; pc_sb.content_margin_bottom = 6
	_astap_place_card.add_theme_stylebox_override("panel", pc_sb)
	_astap_place_card.visible = false

	var pvb := VBoxContainer.new()
	pvb.add_theme_constant_override("separation", 5)
	_astap_place_card.add_child(pvb)

	var hdr_r := HBoxContainer.new()
	var hdr_t := Label.new()
	hdr_t.text = "GUIDED SKY PLACEMENT"
	hdr_t.add_theme_font_size_override("font_size", 13)
	hdr_t.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36))
	hdr_r.add_child(hdr_t)
	_astap_place_file_lbl = Label.new()
	_astap_place_file_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_place_file_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_astap_place_file_lbl.clip_text = true
	_astap_place_file_lbl.add_theme_font_size_override("font_size", 12)
	_astap_place_file_lbl.add_theme_color_override("font_color", Color(0.75, 0.92, 1.0))
	hdr_r.add_child(_astap_place_file_lbl)
	pvb.add_child(hdr_r)

	var guide_hint := Label.new()
	guide_hint.text = "Click/drag on sky dome to move photo • Shift+Scroll or sliders to scale • Rotate to match stars"
	guide_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_hint.add_theme_font_size_override("font_size", 11)
	guide_hint.add_theme_color_override("font_color", Color(0.74, 0.86, 0.96))
	pvb.add_child(guide_hint)

	_astap_place_pos_lbl = Label.new()
	_astap_place_pos_lbl.text = "Center: 00h 00m  +00° 00'  |  FoV 7.5°×5.0°"
	_astap_place_pos_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_astap_place_pos_lbl.add_theme_font_size_override("font_size", 12)
	_astap_place_pos_lbl.add_theme_color_override("font_color", Color(0.46, 0.96, 0.88))
	pvb.add_child(_astap_place_pos_lbl)

	var snap_r := _make_flow_row(5, 4)
	var snap_view_btn := Button.new()
	snap_view_btn.text = "Snap to Sky View"
	snap_view_btn.pressed.connect(func(): astap_placement_changed.emit({ "snap_to_view": true }))
	snap_r.add_child(snap_view_btn)

	var snap_tgt_btn := Button.new()
	snap_tgt_btn.text = "Snap to Target"
	snap_tgt_btn.pressed.connect(func(): astap_placement_changed.emit({ "snap_to_target": true }))
	snap_r.add_child(snap_tgt_btn)

	_astap_place_rad_opt = OptionButton.new()
	_astap_place_rad_opt.fit_to_longest_item = false
	_astap_place_rad_opt.clip_text = true
	_astap_place_rad_opt.custom_minimum_size = Vector2(102, 0)
	_astap_place_rad_opt.add_item("±10° Tight")
	_astap_place_rad_opt.add_item("±25° Med")
	_astap_place_rad_opt.add_item("±45° Wide")
	_astap_place_rad_opt.select(1)
	_astap_place_rad_opt.item_selected.connect(func(idx: int):
		if _suppress_signals: return
		var r_deg := 10.0 if idx == 0 else (25.0 if idx == 1 else 45.0)
		astap_placement_changed.emit({ "search_radius_deg": r_deg })
	)
	snap_r.add_child(_astap_place_rad_opt)
	pvb.add_child(snap_r)

	var pfov_r := HBoxContainer.new()
	pfov_r.add_child(_small_label("Scale FoV:", 68))
	var fov_dn_btn := Button.new()
	fov_dn_btn.text = "−"
	fov_dn_btn.custom_minimum_size = Vector2(28, 0)
	fov_dn_btn.pressed.connect(func(): astap_placement_changed.emit({ "fov_scale_mult": 0.85 }))
	pfov_r.add_child(fov_dn_btn)

	_astap_place_fov_sl = HSlider.new()
	_astap_place_fov_sl.min_value = 0.0; _astap_place_fov_sl.max_value = 100.0; _astap_place_fov_sl.step = 0.5; _astap_place_fov_sl.value = _fov_deg_to_log_slider(5.0)
	_astap_place_fov_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_place_fov_sl.value_changed.connect(func(v: float):
		if _suppress_signals: return
		astap_placement_changed.emit({ "fov_y_deg": _log_slider_to_fov_deg(v) })
	)
	pfov_r.add_child(_astap_place_fov_sl)

	var fov_up_btn := Button.new()
	fov_up_btn.text = "+"
	fov_up_btn.custom_minimum_size = Vector2(28, 0)
	fov_up_btn.pressed.connect(func(): astap_placement_changed.emit({ "fov_scale_mult": 1.18 }))
	pfov_r.add_child(fov_up_btn)

	_astap_place_fov_sb = _make_spinbox(0.25, 75.0, 0.1, 5.0, func():
		if _suppress_signals: return
		astap_placement_changed.emit({ "fov_y_deg": _astap_place_fov_sb.value })
	)
	_astap_place_fov_sb.custom_minimum_size = Vector2(72, 0)
	pfov_r.add_child(_astap_place_fov_sb)
	pvb.add_child(pfov_r)

	var ppa_r := HBoxContainer.new()
	ppa_r.add_child(_small_label("Rotate PA:", 68))
	var pa_m15 := Button.new()
	pa_m15.text = "-15°"
	pa_m15.pressed.connect(func(): astap_placement_changed.emit({ "pa_delta_deg": -15.0 }))
	ppa_r.add_child(pa_m15)

	_astap_place_pa_sl = HSlider.new()
	_astap_place_pa_sl.min_value = 0.0; _astap_place_pa_sl.max_value = 360.0; _astap_place_pa_sl.step = 1.0; _astap_place_pa_sl.value = 0.0
	_astap_place_pa_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_place_pa_sl.value_changed.connect(func(v: float):
		if _suppress_signals: return
		astap_placement_changed.emit({ "pa_deg": v })
	)
	ppa_r.add_child(_astap_place_pa_sl)

	var pa_p15 := Button.new()
	pa_p15.text = "+15°"
	pa_p15.pressed.connect(func(): astap_placement_changed.emit({ "pa_delta_deg": 15.0 }))
	ppa_r.add_child(pa_p15)

	var pa_p90 := Button.new()
	pa_p90.text = "+90°"
	pa_p90.pressed.connect(func(): astap_placement_changed.emit({ "pa_delta_deg": 90.0 }))
	ppa_r.add_child(pa_p90)

	_astap_place_pa_lbl = _small_label("0°", 36)
	ppa_r.add_child(_astap_place_pa_lbl)
	pvb.add_child(ppa_r)

	var pal_r := HBoxContainer.new()
	pal_r.add_child(_small_label("Preview α:", 68))
	_astap_place_alpha_sl = HSlider.new()
	_astap_place_alpha_sl.min_value = 0.15; _astap_place_alpha_sl.max_value = 0.95; _astap_place_alpha_sl.step = 0.05; _astap_place_alpha_sl.value = 0.60
	_astap_place_alpha_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_place_alpha_sl.value_changed.connect(func(v: float):
		if _suppress_signals: return
		astap_placement_changed.emit({ "opacity": v })
	)
	pal_r.add_child(_astap_place_alpha_sl)
	pvb.add_child(pal_r)

	var pact_r := HBoxContainer.new()
	_astap_place_solve_btn = Button.new()
	_astap_place_solve_btn.text = "✓ Solve Placed Region (ASTAP)"
	_astap_place_solve_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_astap_place_solve_btn.add_theme_color_override("font_color", Color(0.46, 1.0, 0.72))
	_astap_place_solve_btn.pressed.connect(func():
		astap_placement_solve_requested.emit(_astap_path_le.text.strip_edges())
	)
	pact_r.add_child(_astap_place_solve_btn)

	_astap_place_cancel_btn = Button.new()
	_astap_place_cancel_btn.text = "✕ Exit"
	_astap_place_cancel_btn.pressed.connect(func(): astap_placement_cancelled.emit())
	pact_r.add_child(_astap_place_cancel_btn)
	pvb.add_child(pact_r)

	vb.add_child(_astap_place_card)

	# Live ASTAP activity banner & real-time solver output log
	_astap_activity_lbl = Label.new()
	_astap_activity_lbl.text = "Idle — select a photo (JPG/JPEG/PNG/TIFF/FITS) to plate-solve and project onto the sky."
	_astap_activity_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_astap_activity_lbl.add_theme_font_size_override("font_size", 13)
	_astap_activity_lbl.add_theme_color_override("font_color", Color(0.75, 0.90, 1.0))
	vb.add_child(_astap_activity_lbl)

	_astap_log_te = TextEdit.new()
	_astap_log_te.editable = false
	_astap_log_te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_astap_log_te.custom_minimum_size = Vector2(0, 155)
	_astap_log_te.placeholder_text = "ASTAP live solver command, star detections, and results appear here..."
	_astap_log_te.add_theme_font_size_override("font_size", 12)
	vb.add_child(_astap_log_te)

	vb.add_child(_section_label("IMPORTED SKY MAP PHOTOS"))

	_photo_list = ItemList.new()
	_photo_list.custom_minimum_size = Vector2(0, 140)
	_photo_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_photo_list.item_activated.connect(func(idx: int):
		var ph = _photo_list.get_item_metadata(idx)
		if typeof(ph) == TYPE_DICTIONARY:
			slew_to_radec_requested.emit(float(ph["ra_deg"]), float(ph["dec_deg"]))
	)
	vb.add_child(_photo_list)

	return _astap_scroll


func _build_tab_horizon_vr() -> Control:
	_horizon_scroll = ScrollContainer.new()
	_horizon_scroll.name = "Horizon/VR"
	_horizon_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_horizon_vb = VBoxContainer.new()
	_horizon_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_horizon_vb.add_theme_constant_override("separation", 6)
	_horizon_scroll.add_child(_horizon_vb)
	var vb := _horizon_vb

	# --- Feature #1: Horizon, Alt/Az & Passthrough ---
	vb.add_child(_section_label("LOCAL HORIZON, ALT/AZ & QUEST 3 PASSTHROUGH"))

	var h_row1 := HBoxContainer.new()
	h_row1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h_row1.add_theme_constant_override("separation", 6)
	_horizon_mode_cb = CheckBox.new()
	_horizon_mode_cb.text = "Local Horizon / Alt-Az Mode"
	_horizon_mode_cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_horizon_mode_cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_horizon_mode_cb.toggled.connect(func(_v): _emit_horizon())
	h_row1.add_child(_horizon_mode_cb)

	_passthrough_cb = CheckBox.new()
	_passthrough_cb.text = "Quest 3 Passthrough (AR)"
	_passthrough_cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_passthrough_cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_passthrough_cb.toggled.connect(func(on: bool):
		if not _suppress_signals:
			_sync_passthrough_ui(on, _passthrough_opacity_sl.value)
			passthrough_changed.emit(on, _passthrough_opacity_sl.value)
	)
	h_row1.add_child(_passthrough_cb)
	vb.add_child(h_row1)

	var pt_row := HBoxContainer.new()
	_passthrough_opacity_lbl = _small_label("Passthrough Opacity: 85%", 155)
	_passthrough_opacity_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pt_row.add_child(_passthrough_opacity_lbl)
	_passthrough_opacity_sl = HSlider.new()
	_passthrough_opacity_sl.min_value = 0.0; _passthrough_opacity_sl.max_value = 1.0; _passthrough_opacity_sl.step = 0.02; _passthrough_opacity_sl.value = 0.85
	_passthrough_opacity_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_passthrough_opacity_sl.custom_minimum_size = Vector2(100, 0)
	_passthrough_opacity_sl.value_changed.connect(func(v: float):
		if not _suppress_signals:
			_sync_passthrough_ui(_passthrough_cb.button_pressed, v)
			passthrough_changed.emit(_passthrough_cb.button_pressed, v)
	)
	pt_row.add_child(_passthrough_opacity_sl)
	vb.add_child(pt_row)

	# --- Observation Location Selector, CRUD & 3D Earth Globe Picker ---
	vb.add_child(HSeparator.new())
	vb.add_child(_section_label("OBSERVATION LOCATION (OBSERVATORIES, DARK SITES & EARTH GLOBE)"))

	var site_row := HBoxContainer.new()
	site_row.add_child(_small_label("Site:", 42))
	_loc_opt = OptionButton.new()
	_loc_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loc_opt.fit_to_longest_item = false
	_loc_opt.clip_text = true
	_loc_opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_loc_opt.item_selected.connect(func(idx: int):
		if _suppress_signals:
			return
		var meta = _loc_opt.get_item_metadata(idx)
		if typeof(meta) == TYPE_DICTIONARY:
			location_action_requested.emit(
				"select",
				str(meta["id"]),
				str(meta["name"]),
				float(meta["lat_deg"]),
				float(meta["lon_deg"])
			)
	)
	site_row.add_child(_loc_opt)
	vb.add_child(site_row)

	var name_row := HBoxContainer.new()
	name_row.add_child(_small_label("Name:", 42))
	_loc_name_le = LineEdit.new()
	_loc_name_le.placeholder_text = "Enter custom location name..."
	_loc_name_le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(_loc_name_le)
	vb.add_child(name_row)

	var crud_row := HBoxContainer.new()
	var save_new_btn := Button.new()
	save_new_btn.text = "+ Save New"
	save_new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_new_btn.pressed.connect(func():
		location_action_requested.emit("save_new", "", _loc_name_le.text.strip_edges(), _lat_sb.value, _lon_sb.value)
	)
	crud_row.add_child(save_new_btn)

	var edit_loc_btn := Button.new()
	edit_loc_btn.text = "Update"
	edit_loc_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_loc_btn.pressed.connect(func():
		var lid := _selected_location_id()
		if lid != "":
			location_action_requested.emit("update", lid, _loc_name_le.text.strip_edges(), _lat_sb.value, _lon_sb.value)
	)
	crud_row.add_child(edit_loc_btn)

	var rem_loc_btn := Button.new()
	rem_loc_btn.text = "Remove"
	rem_loc_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rem_loc_btn.pressed.connect(func():
		var lid := _selected_location_id()
		if lid != "":
			location_action_requested.emit("remove", lid, "", 0.0, 0.0)
	)
	crud_row.add_child(rem_loc_btn)
	vb.add_child(crud_row)

	var globe_row := HBoxContainer.new()
	globe_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_earth_globe_btn = Button.new()
	_earth_globe_btn.toggle_mode = true
	_earth_globe_btn.text = "🌍 Open Earth & Moon Globe"
	_earth_globe_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_earth_globe_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_earth_globe_btn.toggled.connect(func(on: bool):
		_earth_globe_btn.text = I18n.t("horizon.close_globe") if on else I18n.t("horizon.open_globe")
		if not _suppress_signals:
			earth_globe_toggled.emit(on)
	)
	globe_row.add_child(_earth_globe_btn)

	var ref_live_btn := Button.new()
	ref_live_btn.text = "↻ Live Data"
	ref_live_btn.pressed.connect(func(): globe_live_refresh_requested.emit())
	globe_row.add_child(ref_live_btn)
	vb.add_child(globe_row)

	var gnd_row := HBoxContainer.new()
	_ground_transp_lbl = _small_label(I18n.tf("horizon.ground_transp", [20]), 164)
	_ground_transp_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gnd_row.add_child(_ground_transp_lbl)
	_ground_transp_sl = HSlider.new()
	_ground_transp_sl.min_value = 0.0
	_ground_transp_sl.max_value = 1.0
	_ground_transp_sl.step = 0.02
	_ground_transp_sl.value = 0.20
	_ground_transp_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ground_transp_sl.custom_minimum_size = Vector2(100, 0)
	_ground_transp_sl.value_changed.connect(func(v: float):
		_ground_transp_lbl.text = I18n.tf("horizon.ground_transp", [int(round(v * 100.0))])
		if not _suppress_signals:
			ground_transparency_changed.emit(v)
	)
	gnd_row.add_child(_ground_transp_sl)
	vb.add_child(gnd_row)

	# Interactive Earth & Moon Globe Layers
	var gl_grid := GridContainer.new()
	gl_grid.columns = 2
	gl_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gl_grid.add_theme_constant_override("h_separation", 6)
	gl_grid.add_theme_constant_override("v_separation", 5)
	_globe_day_night_cb = _make_check("Day/Night & City Lights", true, _emit_globe_layers)
	_globe_lp_cb = _make_check("Light Pollution (Bortle)", false, _emit_globe_layers)
	_globe_clouds_cb = _make_check("Live Weather / Clouds", true, _emit_globe_layers)
	_globe_aurora_cb = _make_check("Current Aurora Oval", true, _emit_globe_layers)
	_globe_obs_cb = _make_check("Observation Sites", true, _emit_globe_layers)
	_globe_remote_cb = _make_check("Remote Observatories", true, _emit_globe_layers)
	_globe_cards_cb = _make_check("Site Info Cards", true, _emit_globe_layers)
	_globe_moon_cb = _make_check("Illuminated Moon Globe", true, _emit_globe_layers)
	for gcb in [_globe_day_night_cb, _globe_lp_cb, _globe_clouds_cb, _globe_aurora_cb, _globe_obs_cb, _globe_remote_cb, _globe_cards_cb, _globe_moon_cb]:
		gl_grid.add_child(gcb)
	vb.add_child(gl_grid)

	_globe_live_status_lbl = Label.new()
	_globe_live_status_lbl.text = "Globe Layers: NASA Black Marble + LRO Moon + live Clouds/Aurora ready"
	_globe_live_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_globe_live_status_lbl.add_theme_font_size_override("font_size", 11)
	_globe_live_status_lbl.add_theme_color_override("font_color", Color(0.66, 0.86, 0.98))
	vb.add_child(_globe_live_status_lbl)

	var loc_row := _make_flow_row(6, 4)
	loc_row.add_child(_small_label("Lat°:"))
	_lat_sb = _make_spinbox(-90.0, 90.0, 0.1, 60.17, _emit_horizon)
	loc_row.add_child(_lat_sb)
	loc_row.add_child(_small_label("Lon°:"))
	_lon_sb = _make_spinbox(-180.0, 180.0, 0.1, 24.94, _emit_horizon)
	loc_row.add_child(_lon_sb)
	loc_row.add_child(_small_label("MinAlt°:"))
	_min_alt_sb = _make_spinbox(0.0, 75.0, 1.0, 15.0, _emit_horizon)
	loc_row.add_child(_min_alt_sb)
	vb.add_child(loc_row)

	# --- Arbitrary Date & Time Calendar Picker ---
	vb.add_child(HSeparator.new())
	vb.add_child(_section_label("DATE & TIME CALENDAR (ADJUSTS SKY, HORIZON, EARTH & MOON)"))

	_datetime_cal = DateTimeCalendar.new()
	_datetime_cal.name = "HorizonDateTimeCalendar"
	_datetime_cal.datetime_selected.connect(func(u: float):
		if not _suppress_signals:
			datetime_set_requested.emit(u)
	)
	vb.add_child(_datetime_cal)

	_time_lbl = Label.new()
	_time_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_time_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_lbl.add_theme_font_size_override("font_size", 12)
	_small_lbls.append(_time_lbl)
	vb.add_child(_time_lbl)

	_moon_phase_lbl = Label.new()
	_moon_phase_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_moon_phase_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_moon_phase_lbl.add_theme_font_size_override("font_size", 12)
	_moon_phase_lbl.add_theme_color_override("font_color", Color(0.86, 0.90, 1.0))
	_small_lbls.append(_moon_phase_lbl)
	vb.add_child(_moon_phase_lbl)

	var t_row := _make_flow_row(5, 4)
	for step_d in [
		{ "t": "-3h", "sec": -10800 },
		{ "t": "-1h", "sec": -3600 },
		{ "t": "-15m", "sec": -900 },
		{ "t": "Now", "sec": 0 },
		{ "t": "+15m", "sec": 900 },
		{ "t": "+1h", "sec": 3600 },
		{ "t": "+3h", "sec": 10800 },
	]:
		var b := Button.new()
		b.text = str(step_d["t"])
		var delta_s: int = int(step_d["sec"])
		b.pressed.connect(func():
			horizon_settings_changed.emit({ "time_delta_sec": delta_s, "reset_now": delta_s == 0 })
		)
		t_row.add_child(b)
	_time_play_cb = CheckBox.new()
	_time_play_cb.text = "Play"
	_time_play_cb.toggled.connect(func(_v): _emit_horizon())
	t_row.add_child(_time_play_cb)
	vb.add_child(t_row)

	_alt_report_lbl = Label.new()
	_alt_report_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_alt_report_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_alt_report_lbl.add_theme_font_size_override("font_size", 12)
	_alt_report_lbl.add_theme_color_override("font_color", Color(0.55, 0.94, 0.72))
	_small_lbls.append(_alt_report_lbl)
	vb.add_child(_alt_report_lbl)

	# --- Sky Display & View Mode ---
	vb.add_child(HSeparator.new())
	vb.add_child(_section_label("SKY DISPLAY & SEATED / GLOBE MODE"))

	var v_row := HBoxContainer.new()
	v_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v_row.add_child(_small_label("View Mode:"))
	_view_scale_opt = OptionButton.new()
	_configure_opt(_view_scale_opt)
	_view_scale_opt.add_item("Seated 360° Celestial Dome")
	_view_scale_opt.add_item("Miniature 3D Sky Globe")
	_view_scale_opt.item_selected.connect(func(_i): _emit_display())
	v_row.add_child(_view_scale_opt)

	var rc_btn := Button.new()
	rc_btn.text = "Re-center VR UI"
	rc_btn.pressed.connect(func(): recenter_vr_requested.emit())
	v_row.add_child(rc_btn)
	vb.add_child(v_row)

	var mag_row := HBoxContainer.new()
	mag_row.add_child(_small_label("Star Limit Mag:"))
	_star_mag_sl = HSlider.new()
	_star_mag_sl.min_value = 3.0; _star_mag_sl.max_value = 7.0; _star_mag_sl.step = 0.25; _star_mag_sl.value = 7.0
	_star_mag_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_star_mag_sl.custom_minimum_size = Vector2(100, 0)
	_star_mag_sl.value_changed.connect(func(_v): _emit_display())
	mag_row.add_child(_star_mag_sl)
	vb.add_child(mag_row)

	var t_grid := GridContainer.new()
	t_grid.columns = 2
	t_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_grid.add_theme_constant_override("h_separation", 6)
	t_grid.add_theme_constant_override("v_separation", 5)
	_show_con_cb = _make_check("Constellations", true, _emit_display)
	_show_grid_cb = _make_check("RA/Dec Grid", true, _emit_display)
	_show_dso_cb = _make_check("DSO Ellipses", true, _emit_display)
	_show_dso_lbl_cb = _make_check("DSO Labels", true, _emit_display)
	_show_panel_lbl_cb = _make_check("Panel Coordinates", true, _emit_display)
	for cb in [_show_con_cb, _show_grid_cb, _show_dso_cb, _show_dso_lbl_cb, _show_panel_lbl_cb]:
		t_grid.add_child(cb)
	vb.add_child(t_grid)

	return _horizon_scroll


func _build_tab_settings() -> Control:
	settings_panel = SettingsPanel.new()
	settings_panel.settings_patch_requested.connect(func(patch: Dictionary):
		settings_patch_requested.emit(patch)
	)
	settings_panel.audio_test_requested.connect(func(): audio_test_requested.emit())
	settings_panel.connections_test_requested.connect(func(): connections_test_requested.emit())
	settings_panel.reset_defaults_requested.connect(func(): reset_defaults_requested.emit())
	settings_panel.switch_user_requested.connect(func(): switch_user_requested.emit())
	return settings_panel


func sync_active_user_profile(user_dict: Dictionary, avatar_tex: Texture2D) -> void:
	if settings_panel != null:
		settings_panel.set_active_user_profile(user_dict, avatar_tex)
	if _footer_user_avatar != null:
		_footer_user_avatar.texture = avatar_tex
	if _footer_user_btn != null:
		_footer_user_btn.text = str(user_dict.get("name", "Observer"))


func _build_tab_loupe() -> Control:
	## Rightmost Main UI component: 1:1 square Framing Loupe window (2x width of standard columns)
	## Supports direct skymap dragging inside the viewport (VR trigger drag & Desktop mouse drag)
	## plus micro-nudge & PA fine-tuning buttons for exact mosaic positioning!
	var vb := VBoxContainer.new()
	vb.name = "LoupeColumn"
	vb.add_theme_constant_override("separation", 6)

	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 8)
	_loupe_aim_opt = OptionButton.new()
	_configure_opt(_loupe_aim_opt)
	_loupe_aim_opt.add_item(I18n.t("loupe.aim_center"))
	_loupe_aim_opt.add_item(I18n.t("loupe.aim_panel"))
	_loupe_aim_opt.add_item(I18n.t("loupe.aim_pointer"))
	_loupe_aim_opt.item_selected.connect(func(_i): _emit_loupe())
	ctrl_row.add_child(_loupe_aim_opt)

	_loupe_zoom_lbl = _small_label(I18n.tf("loupe.zoom", [2.5]))
	ctrl_row.add_child(_loupe_zoom_lbl)

	_loupe_zoom_sl = HSlider.new()
	_loupe_zoom_sl.min_value = 1.0; _loupe_zoom_sl.max_value = 6.0; _loupe_zoom_sl.step = 0.1; _loupe_zoom_sl.value = 2.5
	_loupe_zoom_sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loupe_zoom_sl.custom_minimum_size = Vector2(96, 0)
	_loupe_zoom_sl.value_changed.connect(func(v: float):
		_loupe_zoom_lbl.text = I18n.tf("loupe.zoom", [v])
		if not _suppress_signals:
			_emit_loupe()
	)
	ctrl_row.add_child(_loupe_zoom_sl)
	vb.add_child(ctrl_row)

	# Compact Fine-Tune Toolbar: Drag hint + micro-nudge arrows + PA fine-rotation buttons
	var tune_row := _make_flow_row(4, 4)
	_loupe_hint_lbl = Label.new()
	_loupe_hint_lbl.text = "✥ " + I18n.t("loupe.drag_hint")
	_loupe_hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loupe_hint_lbl.add_theme_font_size_override("font_size", 11)
	_loupe_hint_lbl.add_theme_color_override("font_color", Color(0.66, 0.90, 1.0))
	tune_row.add_child(_loupe_hint_lbl)

	var nudge_specs := [
		["◀", Vector2(0.025, 0.0)],
		["▲", Vector2(0.0, 0.025)],
		["▼", Vector2(0.0, -0.025)],
		["▶", Vector2(-0.025, 0.0)],
	]
	for ns in nudge_specs:
		var nb := Button.new()
		nb.text = str(ns[0])
		nb.custom_minimum_size = Vector2(28, 22)
		nb.focus_mode = Control.FOCUS_NONE
		var nv: Vector2 = ns[1]
		nb.pressed.connect(func(): loupe_pan_requested.emit(nv))
		tune_row.add_child(nb)

	var pa_l := Button.new()
	pa_l.text = "↺ -1°"
	pa_l.focus_mode = Control.FOCUS_NONE
	pa_l.pressed.connect(func(): loupe_pa_nudge_requested.emit(-1.0))
	tune_row.add_child(pa_l)

	var pa_r := Button.new()
	pa_r.text = "↻ +1°"
	pa_r.focus_mode = Control.FOCUS_NONE
	pa_r.pressed.connect(func(): loupe_pa_nudge_requested.emit(1.0))
	tune_row.add_child(pa_r)
	vb.add_child(tune_row)

	_loupe_view_frame = PanelContainer.new()
	_loupe_view_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loupe_view_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_loupe_frame_style = StyleBoxFlat.new()
	_loupe_frame_style.bg_color = Color(0.01, 0.015, 0.03, 1.0)
	_loupe_frame_style.border_color = Color(0.32, 0.82, 1.0, 0.88)
	_loupe_frame_style.set_border_width_all(2)
	_loupe_frame_style.set_corner_radius_all(6)
	_loupe_frame_style.set_content_margin_all(2)
	_loupe_view_frame.add_theme_stylebox_override("panel", _loupe_frame_style)

	_loupe_tex_rect = TextureRect.new()
	_loupe_tex_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loupe_tex_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_loupe_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loupe_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_loupe_tex_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_loupe_tex_rect.mouse_default_cursor_shape = Control.CURSOR_MOVE
	_loupe_tex_rect.gui_input.connect(_on_loupe_tex_gui_input)
	_loupe_view_frame.add_child(_loupe_tex_rect)
	vb.add_child(_loupe_view_frame)

	return vb


func _on_loupe_tex_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_loupe_dragging = mb.pressed
			if _loupe_frame_style != null:
				_loupe_frame_style.border_color = Color(0.35, 1.0, 0.88, 1.0) if _loupe_dragging else Color(0.32, 0.82, 1.0, 0.88)
				_loupe_frame_style.set_border_width_all(3 if _loupe_dragging else 2)
			loupe_drag_state_changed.emit(_loupe_dragging)
			_loupe_tex_rect.accept_event()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var dz := 0.35 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -0.35
			_loupe_zoom_sl.value = clampf(_loupe_zoom_sl.value + dz, 1.0, 6.0)
			_loupe_tex_rect.accept_event()
	elif event is InputEventMouseMotion and _loupe_dragging:
		var mm := event as InputEventMouseMotion
		var side := maxf(32.0, minf(_loupe_tex_rect.size.x, _loupe_tex_rect.size.y))
		var norm_drag := mm.relative / side
		if norm_drag.length_squared() > 1e-10:
			loupe_pan_requested.emit(norm_drag)
		_loupe_tex_rect.accept_event()


func _build_overlays() -> void:
	# 1. Tall Stretching Scrollable N.I.N.A. 3.x Advanced Sequence Editor Pop-up Window
	_nina_editor = NinaSequenceEditor.new()
	_nina_editor.name = "NinaSequenceEditorPopup"
	_nina_editor.visibility_changed.connect(func(): _request_height_update())
	_nina_editor.preferred_height_updated.connect(func(): _request_height_update())
	_nina_editor.save_quick_requested.connect(func(tree_root: Dictionary, base_name: String):
		export_nina_tree_requested.emit(tree_root, base_name, "")
	)
	_nina_editor.save_as_requested.connect(func(_tree_root: Dictionary, default_filename: String):
		_file_browser_mode = "nina_save_as"
		_vr_file_browser.open_save_browser(
			I18n.t("nina.save_as_title", "Save N.I.N.A. Sequence (.nina.json)"),
			default_filename,
			PackedStringArray(["json"]),
			MosaicSerializer.get_default_nina_sequences_dir()
		)
	)
	_nina_editor.load_json_requested.connect(func():
		_file_browser_mode = "nina_load_editor"
		_vr_file_browser.open_browser(
			I18n.t("nina.load_file_title", "Open N.I.N.A. Sequence JSON into Editor"),
			PackedStringArray(["json"]),
			MosaicSerializer.get_default_nina_sequences_dir()
		)
	)
	_nina_editor.field_clicked_for_vr_keyboard.connect(func(le: LineEdit, owner_sb: SpinBox, lbl: String):
		_last_focused_le = le
		_last_focused_sb = owner_sb
		_last_focused_label = lbl
		if _auto_popup_keyboard and _vr_keyboard != null:
			if owner_sb != null:
				_vr_keyboard.open_for_spinbox(owner_sb, lbl)
			elif le != null:
				_vr_keyboard.open_for_line_edit(le, lbl)
	)
	_overlay_root.add_child(_nina_editor)

	# 2. Save N.I.N.A. Choice Pop-up ("Save Simple" vs "Edit N.I.N.A. Sequence")
	_build_nina_choice_popup()
	_overlay_root.add_child(_nina_choice_popup)

	# 3. Embedded Single-Click VR File & Folder Explorer (sits above Sequence Editor for Save-As / Load)
	_vr_file_browser = VrFileBrowser.new()
	_vr_file_browser.name = "VrFileBrowserPopup"
	_vr_file_browser.file_selected.connect(_on_vr_browser_file_selected)
	_vr_file_browser.visibility_changed.connect(func(): _request_height_update())
	_overlay_root.add_child(_vr_file_browser)

	# 4. Embedded Pop-up VR Keyboard & Numeric Keypad (topmost z_index=260 so it works over every popup!)
	_vr_keyboard = VrKeyboard.new()
	_vr_keyboard.name = "VrKeyboardPopup"
	_vr_keyboard.visibility_changed.connect(func():
		_emit_component_states()
		_request_height_update()
	)
	_overlay_root.add_child(_vr_keyboard)
	_layout_overlays_for_size(Vector2i(760, 720))


func _build_nina_choice_popup() -> void:
	var choice_card := GlassPanelCard.new()
	choice_card.name = "NinaSaveChoicePopup"
	choice_card.visible = false
	choice_card.z_index = 185
	choice_card.mouse_filter = Control.MOUSE_FILTER_STOP
	choice_card.show_header_band = true
	choice_card.header_band_height = 46.0
	choice_card.corner_radius = 14.0
	choice_card.configure_palette(
		Color(0.024, 0.050, 0.100, 0.98),
		Color(0.32, 0.90, 0.80, 0.96),
		Color(0.36, 0.96, 0.84, 1.0)
	)
	choice_card.set_content_margins(15.0, 14.0, 15.0, 16.0)
	choice_card.visibility_changed.connect(func():
		_request_height_update()
		if choice_card.visible:
			choice_card.play_open_animation()
	)
	_nina_choice_popup = choice_card

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_nina_choice_popup.add_child(vb)

	var hdr := HBoxContainer.new()
	_nina_choice_title_lbl = Label.new()
	_nina_choice_title_lbl.text = "✦ " + I18n.t("nina.choice_title", "SAVE N.I.N.A. SEQUENCE")
	_nina_choice_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nina_choice_title_lbl.add_theme_font_size_override("font_size", 17)
	_nina_choice_title_lbl.add_theme_color_override("font_color", Color(0.42, 0.96, 0.84))
	hdr.add_child(_nina_choice_title_lbl)

	_nina_choice_cancel_btn = Button.new()
	_nina_choice_cancel_btn.text = "✕ " + I18n.t("common.cancel", "Cancel")
	_nina_choice_cancel_btn.custom_minimum_size = Vector2(88, 30)
	_nina_choice_cancel_btn.pressed.connect(func(): _nina_choice_popup.visible = false)
	hdr.add_child(_nina_choice_cancel_btn)
	vb.add_child(hdr)

	_nina_choice_sub_lbl = Label.new()
	_nina_choice_sub_lbl.text = "Choose how to prepare your N.I.N.A. 3.x imaging sequence:"
	_nina_choice_sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_nina_choice_sub_lbl.add_theme_font_size_override("font_size", 12)
	_nina_choice_sub_lbl.add_theme_color_override("font_color", Color(0.76, 0.89, 0.98))
	vb.add_child(_nina_choice_sub_lbl)

	vb.add_child(HSeparator.new())

	# Option 1: Save Simple N.I.N.A. Sequence
	var simple_box := VBoxContainer.new()
	simple_box.add_theme_constant_override("separation", 3)
	_nina_simple_btn = Button.new()
	_nina_simple_btn.text = "💾  " + I18n.t("nina.save_simple_btn", "Save Simple N.I.N.A. Sequence")
	_nina_simple_btn.custom_minimum_size = Vector2(0, 42)
	_nina_simple_btn.add_theme_font_size_override("font_size", 15)
	_nina_simple_btn.pressed.connect(func():
		_nina_choice_popup.visible = false
		export_nina_requested.emit(_pending_nina_plan)
	)
	simple_box.add_child(_nina_simple_btn)

	_nina_simple_desc_lbl = Label.new()
	_nina_simple_desc_lbl.text = I18n.t("nina.save_simple_desc", "Quick-export ready-to-run mosaic panel targets (Center & Rotate + Smart Exposure) directly to Documents/Skyframes.")
	_nina_simple_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_nina_simple_desc_lbl.add_theme_font_size_override("font_size", 11)
	_nina_simple_desc_lbl.add_theme_color_override("font_color", Color(0.64, 0.82, 0.94))
	simple_box.add_child(_nina_simple_desc_lbl)
	vb.add_child(simple_box)

	# Option 2: Edit N.I.N.A. Sequence in Pop-up Window
	var edit_box := VBoxContainer.new()
	edit_box.add_theme_constant_override("separation", 3)
	_nina_edit_btn = Button.new()
	_nina_edit_btn.text = "⚙  " + I18n.t("nina.edit_seq_btn", "Edit N.I.N.A. Sequence...")
	_nina_edit_btn.custom_minimum_size = Vector2(0, 44)
	_nina_edit_btn.add_theme_font_size_override("font_size", 15)
	var ed_n := StyleBoxFlat.new()
	ed_n.bg_color = Color(0.09, 0.38, 0.30, 0.98)
	ed_n.border_color = Color(0.36, 0.98, 0.76, 1.0)
	ed_n.set_border_width_all(2)
	ed_n.set_corner_radius_all(6)
	ed_n.set_content_margin_all(6)
	var ed_h := ed_n.duplicate()
	ed_h.bg_color = Color(0.14, 0.52, 0.40, 1.0)
	_nina_edit_btn.add_theme_stylebox_override("normal", ed_n)
	_nina_edit_btn.add_theme_stylebox_override("hover", ed_h)
	_nina_edit_btn.add_theme_stylebox_override("pressed", ed_h)
	_nina_edit_btn.pressed.connect(func():
		_nina_choice_popup.visible = false
		var target_plan := _current_plan if _pending_nina_plan.is_empty() else _pending_nina_plan
		open_nina_sequence_editor(target_plan)
	)
	edit_box.add_child(_nina_edit_btn)

	_nina_edit_desc_lbl = Label.new()
	_nina_edit_desc_lbl.text = I18n.t("nina.edit_seq_desc", "Open the full N.I.N.A. Advanced Sequence Editor pop-up with Start/Target/End areas, all N.I.N.A. & plugin blocks, triggers, loop conditions & bulk mosaic sync.")
	_nina_edit_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_nina_edit_desc_lbl.add_theme_font_size_override("font_size", 11)
	_nina_edit_desc_lbl.add_theme_color_override("font_color", Color(0.58, 0.94, 0.80))
	edit_box.add_child(_nina_edit_desc_lbl)
	vb.add_child(edit_box)


func open_nina_save_options(plan_override: Dictionary = {}) -> void:
	_pending_nina_plan = plan_override
	var target_plan := _current_plan if plan_override.is_empty() else plan_override
	var p_name := str(target_plan.get("name", "Mosaic Plan"))
	var p_cnt := 0
	for p in target_plan.get("panels", []):
		if typeof(p) == TYPE_DICTIONARY and bool(p.get("enabled", true)):
			p_cnt += 1
	if _nina_choice_sub_lbl != null:
		_nina_choice_sub_lbl.text = "%s  •  %d active mosaic panels" % [p_name, maxi(1, p_cnt)]
	if _nina_choice_popup != null:
		_nina_choice_popup.visible = true
		_request_height_update()


func open_nina_sequence_editor(plan_to_edit: Dictionary = {}) -> void:
	var target_plan := _current_plan if plan_to_edit.is_empty() else plan_to_edit
	if _nina_editor != null:
		_nina_editor.open_for_plan(target_plan, "full_osc")
		_request_height_update()


func is_nina_popup_open() -> bool:
	return (_nina_choice_popup != null and _nina_choice_popup.visible) or (_nina_editor != null and _nina_editor.visible)


func close_top_nina_popup() -> bool:
	if _nina_choice_popup != null and _nina_choice_popup.visible:
		_nina_choice_popup.visible = false
		return true
	if _nina_editor != null and _nina_editor.visible:
		_nina_editor.visible = false
		return true
	return false


func notify_nina_export_result(res: Dictionary) -> void:
	if _nina_editor != null and _nina_editor.visible:
		if bool(res.get("ok", false)):
			var paths: Array = res.get("paths", [])
			_nina_editor.set_editor_status("✓ Saved N.I.N.A. sequence -> " + ", ".join(paths))
		else:
			_nina_editor.set_editor_status("✕ Failed to save N.I.N.A. sequence.")


func _on_vr_browser_file_selected(full_path: String) -> void:
	if _file_browser_mode == "photo":
		_astap_last_photo_path = full_path
		astap_import_requested.emit(full_path, _astap_fov_sb.value, _astap_path_le.text.strip_edges(), get_selected_astap_search_opts())
	elif _file_browser_mode == "photo_place":
		_astap_last_photo_path = full_path
		astap_placement_begin_requested.emit(full_path)
	elif _file_browser_mode == "json":
		import_json_requested.emit(full_path)
	elif _file_browser_mode == "nina_save_as":
		if _nina_editor != null:
			export_nina_tree_requested.emit(
				_nina_editor.get_sequence_tree(),
				str(_nina_editor._plan.get("name", "mosaic")),
				full_path
			)
	elif _file_browser_mode == "nina_load_editor":
		if _nina_editor != null:
			_nina_editor.load_external_nina_json(full_path)


func _on_header_keyboard_clicked() -> void:
	if _vr_keyboard.visible:
		_vr_keyboard.close_keyboard(false)
		return
	if _last_focused_sb != null:
		_vr_keyboard.open_for_spinbox(_last_focused_sb, _last_focused_label)
	elif _last_focused_le != null:
		_vr_keyboard.open_for_line_edit(_last_focused_le, _last_focused_label)
	else:
		_vr_keyboard.open_for_line_edit(_cat_search_le, "Catalog Search")


func _wire_all_vr_inputs() -> void:
	# Bind clear field labels, hover borders, and pop-up VR keyboard/numpad to EVERY text & numeric field
	var text_fields := [
		[_cam_name_le, "Camera Preset Name"],
		[_lens_name_le, "Lens / Telescope Name"],
		[_red_name_le, "Reducer / Extender Name"],
		[_cat_search_le, "Catalog Search"],
		[_layer_name_le, "Layer Name"],
		[_layer_notes_le, "Layer Notes"],
		[_astap_path_le, "ASTAP Executable Path"],
		[_loc_name_le, "Observation Location Name"],
	]
	for pair in text_fields:
		_attach_line_edit_hooks(pair[0] as LineEdit, null, str(pair[1]))
	if settings_panel != null:
		for sp in settings_panel.get_vr_line_edits():
			_attach_line_edit_hooks(sp[0] as LineEdit, null, str(sp[1]))
	if _vr_file_browser != null and _vr_file_browser._save_name_le != null:
		_attach_line_edit_hooks(_vr_file_browser._save_name_le, null, "Save File Name")

	var num_fields := [
		[_sensor_w_sb, "Sensor Width (mm)"],
		[_sensor_h_sb, "Sensor Height (mm)"],
		[_pitch_sb, "Pixel Pitch (µm)"],
		[_focal_sb, "Lens Focal Length (mm)"],
		[_fnum_sb, "Lens f/-value"],
		[_red_sb, "Reducer / Extender Factor"],
		[_cols_sb, "Grid Columns (X)"],
		[_rows_sb, "Grid Rows (Y)"],
		[_area_w_sb, "Desired Area Width (°)"],
		[_area_h_sb, "Desired Area Height (°)"],
		[_pa_sb, "Mosaic Rotation PA (°)"],
		[_ov_min_sb, "Min Overlap"],
		[_ov_tgt_sb, "Target Overlap"],
		[_ov_max_sb, "Max Overlap"],
		[_panel_ra_sb, "Panel Center RA (°)"],
		[_panel_dec_sb, "Panel Center Dec (°)"],
		[_panel_pa_sb, "Panel Rotation PA (°)"],
		[_cat_mag_sb, "Catalog Max Magnitude"],
		[_cat_size_sb, "Catalog Min Size (')"],
		[_astap_fov_sb, "ASTAP FoV Hint (°)"],
		[_astap_place_fov_sb, "Guided Photo FoV Height (°)"],
		[_lat_sb, "Observer Latitude (°)"],
		[_lon_sb, "Observer Longitude (°)"],
		[_min_alt_sb, "Minimum Altitude (°)"],
		[_datetime_cal.year_sb if _datetime_cal != null else null, "Calendar Year (UTC)"],
		[_datetime_cal.hour_sb if _datetime_cal != null else null, "UTC Hour (0-23)"],
		[_datetime_cal.min_sb if _datetime_cal != null else null, "UTC Minute (0-59)"],
	]
	for pair in num_fields:
		var sb := pair[0] as SpinBox
		if sb != null:
			_attach_line_edit_hooks(sb.get_line_edit(), sb, str(pair[1]))


func _attach_line_edit_hooks(le: LineEdit, owner_sb: SpinBox, field_label: String) -> void:
	if le == null:
		return
	# Clear luminous hover border directly on every text/number field
	le.mouse_entered.connect(func():
		if not le.has_focus():
			le.add_theme_stylebox_override("normal", _hover_le_style)
	)
	le.mouse_exited.connect(func():
		le.remove_theme_stylebox_override("normal")
	)
	le.focus_entered.connect(func():
		_last_focused_le = le
		_last_focused_sb = owner_sb
		_last_focused_label = field_label
	)
	# Open pop-up VR Keyboard / Numpad on direct click inside the field (not on SpinBox stepper arrows!)
	le.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				_last_focused_le = le
				_last_focused_sb = owner_sb
				_last_focused_label = field_label
				if _auto_popup_keyboard:
					if owner_sb != null:
						_vr_keyboard.open_for_spinbox(owner_sb, field_label)
					else:
						_vr_keyboard.open_for_line_edit(le, field_label)
	)


func _selected_opt_id(opt: OptionButton) -> String:
	if opt == null or opt.selected < 0:
		return ""
	var meta = opt.get_item_metadata(opt.selected)
	return str(meta.get("id", "")) if typeof(meta) == TYPE_DICTIONARY else ""


func _populate_presets() -> void:
	_suppress_signals = true
	var active_cam_id := str(_presets.get("active_camera_id", _presets.get("default_camera_id", "")))
	var active_lens_id := str(_presets.get("active_lens_id", _presets.get("default_lens_id", "")))
	var active_red_id := str(_presets.get("active_reducer_id", _presets.get("default_reducer_id", "")))

	_cam_opt.clear()
	var cam_sel := 0
	for c in _presets.get("cameras", []):
		_cam_opt.add_item(str(c["name"]))
		var idx := _cam_opt.item_count - 1
		_cam_opt.set_item_metadata(idx, c)
		if str(c.get("id", "")) == active_cam_id:
			cam_sel = idx
	if _cam_opt.item_count > 0:
		_cam_opt.selected = cam_sel
		var cm = _cam_opt.get_item_metadata(cam_sel)
		if typeof(cm) == TYPE_DICTIONARY and _cam_name_le != null:
			_cam_name_le.text = str(cm["name"])

	_lens_opt.clear()
	var lens_sel := 0
	for l in _presets.get("lenses", []):
		_lens_opt.add_item(str(l["name"]))
		var idx := _lens_opt.item_count - 1
		_lens_opt.set_item_metadata(idx, l)
		if str(l.get("id", "")) == active_lens_id:
			lens_sel = idx
	if _lens_opt.item_count > 0:
		_lens_opt.selected = lens_sel
		var lm = _lens_opt.get_item_metadata(lens_sel)
		if typeof(lm) == TYPE_DICTIONARY and _lens_name_le != null:
			_lens_name_le.text = str(lm["name"])

	_red_opt.clear()
	var red_sel := 0
	for r in _presets.get("reducers", []):
		_red_opt.add_item(str(r["name"]))
		var idx := _red_opt.item_count - 1
		_red_opt.set_item_metadata(idx, r)
		if str(r.get("id", "")) == active_red_id:
			red_sel = idx
	if _red_opt.item_count > 0:
		_red_opt.selected = red_sel
		var rm = _red_opt.get_item_metadata(red_sel)
		if typeof(rm) == TYPE_DICTIONARY and _red_name_le != null:
			_red_name_le.text = str(rm["name"])

	_suppress_signals = false


func _populate_constellation_filter() -> void:
	_cat_con_opt.clear()
	if _catalog == null:
		return
	for code in _catalog.get_constellation_codes():
		_cat_con_opt.add_item(code)


func _refresh_catalog_list() -> void:
	if _catalog == null:
		return
	var t_filter := _cat_type_opt.get_item_text(_cat_type_opt.selected) if _cat_type_opt.selected >= 0 else "All"
	var c_filter := _cat_con_opt.get_item_text(_cat_con_opt.selected) if _cat_con_opt.selected >= 0 else "All"
	_current_catalog_results = _catalog.search_objects(
		_cat_search_le.text,
		t_filter,
		c_filter,
		_cat_mag_sb.value,
		_cat_size_sb.value,
		100
	)
	_cat_list.clear()
	var fov_x := float((_current_plan.get("optics", {}) as Dictionary).get("fov_x_deg", 6.0))
	for obj in _current_catalog_results:
		var maj_arcmin := float(obj.get("maj_ax_arcmin", 1.0))
		var maj_deg := maj_arcmin / 60.0
		var fit_tag := "1-frame" if maj_deg <= fov_x * 0.85 else ("~%.1fx FoV" % (maj_deg / maxf(0.1, fov_x)))
		var row_txt := "%-28s [%s | %s]  mag %.1f  %.0f'  (%s)" % [
			str(obj.get("name", obj.get("id", ""))).left(28),
			str(obj.get("type", "")),
			str(obj.get("constellation", "")),
			float(obj.get("mag", 0.0)),
			maj_arcmin,
			fit_tag,
		]
		_cat_list.add_item(row_txt)
	_request_height_update()


func _configure_overlap_spinboxes(is_px: bool, plan: Dictionary) -> void:
	if is_px:
		_ov_min_sb.max_value = 4000.0; _ov_tgt_sb.max_value = 4000.0; _ov_max_sb.max_value = 5000.0
		_ov_min_sb.step = 25.0; _ov_tgt_sb.step = 25.0; _ov_max_sb.step = 25.0
		_ov_min_sb.value = float(plan.get("min_overlap_px", 500.0))
		_ov_tgt_sb.value = float((plan.get("params", {}) as Dictionary).get("target_overlap_px", 750.0))
		_ov_max_sb.value = float(plan.get("max_overlap_px", 1500.0))
	else:
		_ov_min_sb.max_value = 90.0; _ov_tgt_sb.max_value = 90.0; _ov_max_value_safe(_ov_max_sb, 95.0)
		_ov_min_sb.step = 1.0; _ov_tgt_sb.step = 1.0; _ov_max_sb.step = 1.0
		_ov_min_sb.value = float(plan.get("min_overlap_pct", 10.0))
		_ov_tgt_sb.value = float((plan.get("params", {}) as Dictionary).get("target_overlap_pct", 15.0))
		_ov_max_sb.value = float(plan.get("max_overlap_pct", 30.0))


func _ov_max_value_safe(sb: SpinBox, val: float) -> void:
	sb.max_value = val


func _on_cam_preset_selected(idx: int) -> void:
	var meta = _cam_opt.get_item_metadata(idx)
	if typeof(meta) == TYPE_DICTIONARY:
		_suppress_signals = true
		_sensor_w_sb.value = float(meta["sensor_width_mm"])
		_sensor_h_sb.value = float(meta["sensor_height_mm"])
		_pitch_sb.value = float(meta["pixel_pitch_um"])
		if _cam_name_le != null:
			_cam_name_le.text = str(meta["name"])
		_suppress_signals = false
		optics_component_action_requested.emit("camera", "select", str(meta.get("id", "")), meta)


func _on_lens_preset_selected(idx: int) -> void:
	var meta = _lens_opt.get_item_metadata(idx)
	if typeof(meta) == TYPE_DICTIONARY:
		_suppress_signals = true
		_focal_sb.value = float(meta["focal_length_mm"])
		_fnum_sb.value = float(meta["f_number"])
		if _lens_name_le != null:
			_lens_name_le.text = str(meta["name"])
		# Auto-select recommended reducer when switching lenses (e.g., Canon 300mm -> 0.71x, Fuji 56mm -> 1.0x)
		var rec_id := str(meta.get("recommended_reducer_id", ""))
		if rec_id != "":
			for r_i in range(_red_opt.item_count):
				var r_meta = _red_opt.get_item_metadata(r_i)
				if typeof(r_meta) == TYPE_DICTIONARY and str(r_meta.get("id", "")) == rec_id:
					_red_opt.selected = r_i
					_red_sb.value = float(r_meta["factor"])
					if _red_name_le != null:
						_red_name_le.text = str(r_meta["name"])
					break
		_suppress_signals = false
		optics_component_action_requested.emit("lens", "select", str(meta.get("id", "")), meta)


func _on_reducer_preset_selected(idx: int) -> void:
	var meta = _red_opt.get_item_metadata(idx)
	if typeof(meta) == TYPE_DICTIONARY:
		_suppress_signals = true
		_red_sb.value = float(meta["factor"])
		if _red_name_le != null:
			_red_name_le.text = str(meta["name"])
		_suppress_signals = false
		optics_component_action_requested.emit("reducer", "select", str(meta.get("id", "")), meta)


func _emit_optics() -> void:
	if _suppress_signals:
		return
	optics_changed.emit({
		"camera_name": _cam_opt.get_item_text(_cam_opt.selected) if _cam_opt.selected >= 0 else "Custom",
		"sensor_width_mm": _sensor_w_sb.value,
		"sensor_height_mm": _sensor_h_sb.value,
		"pixel_pitch_um": _pitch_sb.value,
		"lens_name": _lens_opt.get_item_text(_lens_opt.selected) if _lens_opt.selected >= 0 else "Custom",
		"focal_length_mm": _focal_sb.value,
		"f_number": _fnum_sb.value,
		"reducer_name": _red_opt.get_item_text(_red_opt.selected) if _red_opt.selected >= 0 else "Custom",
		"reducer_factor": _red_sb.value,
	})


func _emit_overlap_values() -> void:
	if _suppress_signals:
		return
	if _ov_unit_opt.selected == 1:
		mosaic_params_changed.emit({
			"overlap_unit": "pixels",
			"min_overlap_px": _ov_min_sb.value,
			"target_overlap_px": _ov_tgt_sb.value,
			"max_overlap_px": maxf(_ov_min_sb.value, _ov_max_sb.value),
		})
	else:
		mosaic_params_changed.emit({
			"overlap_unit": "percent",
			"min_overlap_pct": _ov_min_sb.value,
			"target_overlap_pct": _ov_tgt_sb.value,
			"max_overlap_pct": maxf(_ov_min_sb.value, _ov_max_sb.value),
		})


func _on_panel_dropdown_selected(idx: int) -> void:
	var pid := str(_panel_opt.get_item_metadata(idx))
	if pid == "":
		return
	for p in _current_plan.get("panels", []):
		if str(p["id"]) == pid:
			_suppress_signals = true
			_sync_selected_panel_fields(p)
			_suppress_signals = false
			selected_panel_changed.emit(pid)
			break


func _emit_panel_override() -> void:
	if _suppress_signals or _panel_opt.selected < 0:
		return
	var pid := str(_panel_opt.get_item_metadata(_panel_opt.selected))
	if pid == "":
		return
	panel_override_changed.emit(pid, {
		"ra_deg": _panel_ra_sb.value,
		"dec_deg": _panel_dec_sb.value,
		"pa_deg": _panel_pa_sb.value,
		"enabled": _panel_en_cb.button_pressed,
	})


func _sync_passthrough_ui(enabled: bool, opacity: float) -> void:
	_suppress_signals = true
	var pct := int(round(clampf(opacity, 0.0, 1.0) * 100.0))
	if _passthrough_cb != null:
		_passthrough_cb.button_pressed = enabled
	if _passthrough_quick_cb != null:
		_passthrough_quick_cb.button_pressed = enabled
	if _passthrough_opacity_sl != null:
		_passthrough_opacity_sl.value = opacity
	if _passthrough_quick_sl != null:
		_passthrough_quick_sl.value = opacity
	if _passthrough_opacity_lbl != null:
		_passthrough_opacity_lbl.text = "Passthrough Opacity: %d%%" % pct
	if _passthrough_quick_lbl != null:
		_passthrough_quick_lbl.text = "Opacity: %d%%" % pct
	_suppress_signals = false


func _emit_horizon() -> void:
	if _suppress_signals:
		return
	horizon_settings_changed.emit({
		"local_horizon_mode": _horizon_mode_cb.button_pressed,
		"observer_lat_deg": _lat_sb.value,
		"observer_lon_deg": _lon_sb.value,
		"local_min_alt_deg": _min_alt_sb.value,
		"play_time": _time_play_cb.button_pressed,
	})


func _emit_globe_layers() -> void:
	if _suppress_signals:
		return
	globe_layers_changed.emit({
		"day_night": _globe_day_night_cb.button_pressed,
		"light_pollution": _globe_lp_cb.button_pressed,
		"clouds": _globe_clouds_cb.button_pressed,
		"aurora": _globe_aurora_cb.button_pressed,
		"observatories": _globe_obs_cb.button_pressed,
		"remote_observatories": _globe_remote_cb.button_pressed,
		"info_cards": _globe_cards_cb.button_pressed,
		"moon": _globe_moon_cb.button_pressed,
	})


func _emit_loupe() -> void:
	if _suppress_signals:
		return
	loupe_settings_changed.emit(is_component_active("loupe"), _loupe_zoom_sl.value, _loupe_aim_opt.selected)


func _emit_display() -> void:
	if _suppress_signals:
		return
	display_settings_changed.emit({
		"globe_mode": _view_scale_opt.selected == 1,
		"star_mag_limit": _star_mag_sl.value,
		"show_constellations": _show_con_cb.button_pressed,
		"show_eq_grid": _show_grid_cb.button_pressed,
		"show_dsos": _show_dso_cb.button_pressed,
		"show_dso_labels": _show_dso_lbl_cb.button_pressed,
		"show_panel_coords": _show_panel_lbl_cb.button_pressed,
	})


func _section_label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.95, 0.78, 0.36))
	_section_lbls.append(l)
	return l


static func _configure_opt(opt: OptionButton) -> void:
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.fit_to_longest_item = false
	opt.clip_text = true
	opt.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opt.custom_minimum_size = Vector2(100, 0)


static func _make_flow_row(h_sep: int = 6, v_sep: int = 5) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f.add_theme_constant_override("h_separation", h_sep)
	f.add_theme_constant_override("v_separation", v_sep)
	return f


func apply_settings_visuals(cfg: Dictionary, palette: Dictionary) -> void:
	## Applies live Settings changes (Language, Color Scheme, Font Family, Text Scale,
	## Panel Opacity, Optional Modules, and Displayed Sky Objects) instantaneously without restart!
	if settings_panel != null:
		settings_panel.sync_from_settings(cfg)
		settings_panel.apply_palette(palette)

	# 1. Appearance: Color Scheme + Font Family + Font Scale + Panel Opacity
	var ap: Dictionary = cfg.get("appearance", {})
	var font_fam := str(ap.get("font_family", "default"))
	var font_scale := clampf(float(ap.get("font_scale", 1.0)), 0.85, 1.35)
	var ui_op := clampf(float(ap.get("ui_opacity", 0.92)), 0.60, 1.00)
	_apply_palette_and_font(palette, font_fam, font_scale, ui_op)

	# 2. Optional Modules: show/hide optional component orbs & features cleanly
	var mods: Dictionary = cfg.get("modules", {})
	_enabled_modules = mods.duplicate()
	_auto_popup_keyboard = bool(mods.get("auto_popup_keyboard", true))
	var any_closed := false
	for cid in ["catalog", "layers", "astap", "horizon", "loupe"]:
		var en := bool(mods.get(cid, true))
		if _orb_buttons.has(cid):
			(_orb_buttons[cid] as Control).visible = en
		if not en and bool(_active_components.get(cid, false)):
			_active_components[cid] = false
			any_closed = true
	if _earth_globe_btn != null:
		_earth_globe_btn.visible = bool(mods.get("earth_moon_globe", true))
	if any_closed:
		_apply_component_visibility()
		_emit_component_states()
		_request_height_update()

	# 3. Keep Horizon display checkboxes synced with Settings -> Displayed Objects
	var dsp: Dictionary = cfg.get("display", {})
	_suppress_signals = true
	if _view_scale_opt != null:
		_view_scale_opt.selected = 1 if bool(dsp.get("globe_mode", false)) else 0
	if _star_mag_sl != null:
		_star_mag_sl.value = float(dsp.get("star_mag_limit", 7.0))
	if _show_con_cb != null: _show_con_cb.button_pressed = bool(dsp.get("show_constellations", true))
	if _show_grid_cb != null: _show_grid_cb.button_pressed = bool(dsp.get("show_eq_grid", true))
	if _show_dso_cb != null: _show_dso_cb.button_pressed = bool(dsp.get("show_dsos", true))
	if _show_dso_lbl_cb != null: _show_dso_lbl_cb.button_pressed = bool(dsp.get("show_dso_labels", true))
	if _show_panel_lbl_cb != null: _show_panel_lbl_cb.button_pressed = bool(dsp.get("show_panel_coords", true))
	var in_cfg: Dictionary = cfg.get("integrations", {})
	if _astap_path_le != null and str(in_cfg.get("astap_path", "")) != "":
		_astap_path_le.text = str(in_cfg["astap_path"])
	_suppress_signals = false

	# 4. Live localization update (EN / FI / extra locales)
	apply_localization()


func _apply_palette_and_font(palette: Dictionary, font_fam: String, font_scale: float, ui_op: float) -> void:
	var prev_font_scale := _current_font_scale
	_current_font_scale = font_scale

	var panel_bg: Color = palette.get("panel_bg", Color(0.025, 0.052, 0.105, 0.92))
	panel_bg.a = ui_op
	var panel_bd: Color = palette.get("panel_border", Color(0.28, 0.72, 0.96, 0.88))
	var footer_bg: Color = palette.get("footer_bg", Color(0.024, 0.048, 0.098, 0.92))
	footer_bg.a = ui_op
	var accent: Color = palette.get("accent", Color(0.32, 0.84, 1.0, 1.0))
	var sec_hdr: Color = palette.get("section_hdr", Color(0.95, 0.78, 0.36, 1.0))
	var orb_b: Color = palette.get("orb_base", Color(0.08, 0.30, 0.68, 0.94))
	var orb_a: Color = palette.get("orb_active", Color(0.20, 0.76, 1.0, 0.98))
	var orb_r: Color = palette.get("orb_rim", Color(0.38, 0.88, 1.0, 1.0))

	if theme != null:
		# Typography: SystemFont with cross-platform fallback names + scaled base font size
		if font_fam == "serif":
			var sf := SystemFont.new()
			sf.font_names = PackedStringArray(["Georgia", "Times New Roman", "Liberation Serif", "serif"])
			theme.default_font = sf
		elif font_fam == "monospace":
			var mf := SystemFont.new()
			mf.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Courier New", "monospace"])
			theme.default_font = mf
		else:
			theme.default_font = null
		theme.default_font_size = int(round(14.0 * font_scale))
		_build_modern_theme_styles(theme, palette)

	var fs_title := int(round(14.0 * font_scale))
	var fs_sec := int(round(13.0 * font_scale))
	var fs_small := int(round(12.0 * font_scale))
	for cid in _component_cards.keys():
		var card: Control = _component_cards[cid]
		if card is GlassPanelCard:
			(card as GlassPanelCard).configure_palette(panel_bg, panel_bd, accent)
		else:
			var sb := (card as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat
			if sb != null:
				sb.bg_color = panel_bg
				sb.border_color = panel_bd
	for cid in _component_title_lbls.keys():
		var tlbl := _component_title_lbls[cid] as Label
		tlbl.add_theme_color_override("font_color", accent)
		tlbl.add_theme_font_size_override("font_size", fs_title)
	for sl in _section_lbls:
		if is_instance_valid(sl):
			sl.add_theme_color_override("font_color", sec_hdr)
			sl.add_theme_font_size_override("font_size", fs_sec)
	for sml in _small_lbls:
		if is_instance_valid(sml):
			sml.add_theme_font_size_override("font_size", fs_small)
	if settings_panel != null:
		settings_panel.apply_font_scale(font_scale)
	if _status_label != null:
		_status_label.add_theme_font_size_override("font_size", fs_small)
	if _footer_panel != null:
		if _footer_panel is GlassPanelCard:
			(_footer_panel as GlassPanelCard).configure_palette(footer_bg, panel_bd, accent)
		else:
			var fsb := _footer_panel.get_theme_stylebox("panel") as StyleBoxFlat
			if fsb != null:
				fsb.bg_color = footer_bg
				fsb.border_color = panel_bd
	if _top_grab_bar != null:
		_top_grab_bar.set_accent_color(accent)
	if _bot_grab_bar != null:
		_bot_grab_bar.set_accent_color(accent)
	if _ribbon_overlay != null:
		_ribbon_overlay.set_palette(orb_a, orb_r)
	if _loupe_frame_style != null and not _loupe_dragging:
		_loupe_frame_style.border_color = panel_bd
	if _loupe_hint_lbl != null:
		_loupe_hint_lbl.add_theme_color_override("font_color", accent)
	for oid in _orb_buttons.keys():
		if str(oid) == "exit":
			continue
		(_orb_buttons[oid] as BlueOrbButton).set_orb_colors(orb_b, orb_a, orb_r)

	if not is_equal_approx(prev_font_scale, font_scale):
		_request_height_update()


func apply_localization() -> void:
	## Refreshes every localized string instantaneously when switching English <-> Finnish!
	for oid in _orb_buttons.keys():
		(_orb_buttons[oid] as BlueOrbButton).set_display_name(I18n.t("orb." + str(oid)))
	for cid in _component_title_lbls.keys():
		(_component_title_lbls[cid] as Label).text = I18n.t("col." + str(cid))
	if settings_panel != null:
		settings_panel.apply_localization()

	if _passthrough_quick_cb != null:
		_passthrough_quick_cb.text = I18n.t("footer.map_passthrough")
	if _passthrough_cb != null:
		_passthrough_cb.text = I18n.t("horizon.passthrough_ar")
	if _horizon_mode_cb != null:
		_horizon_mode_cb.text = I18n.t("horizon.local_mode")
	if _earth_globe_btn != null:
		_earth_globe_btn.text = I18n.t("horizon.close_globe") if _earth_globe_btn.button_pressed else I18n.t("horizon.open_globe")
	if _ground_transp_lbl != null and _ground_transp_sl != null:
		_ground_transp_lbl.text = I18n.tf("horizon.ground_transp", [int(round(_ground_transp_sl.value * 100.0))])
	if _globe_day_night_cb != null: _globe_day_night_cb.text = I18n.t("horizon.layer_day_night")
	if _globe_lp_cb != null: _globe_lp_cb.text = I18n.t("horizon.layer_lp")
	if _globe_clouds_cb != null: _globe_clouds_cb.text = I18n.t("horizon.layer_clouds")
	if _globe_aurora_cb != null: _globe_aurora_cb.text = I18n.t("horizon.layer_aurora")
	if _globe_obs_cb != null: _globe_obs_cb.text = I18n.t("horizon.layer_obs")
	if _globe_remote_cb != null: _globe_remote_cb.text = I18n.t("horizon.layer_remote")
	if _globe_cards_cb != null: _globe_cards_cb.text = I18n.t("horizon.layer_cards")
	if _globe_moon_cb != null: _globe_moon_cb.text = I18n.t("horizon.layer_moon")
	if _time_play_cb != null: _time_play_cb.text = I18n.t("horizon.play_time")
	if _view_scale_opt != null and _view_scale_opt.item_count >= 2:
		_view_scale_opt.set_item_text(0, I18n.t("horizon.view_dome"))
		_view_scale_opt.set_item_text(1, I18n.t("horizon.view_globe"))
	if _show_con_cb != null: _show_con_cb.text = I18n.t("horizon.show_con")
	if _show_grid_cb != null: _show_grid_cb.text = I18n.t("horizon.show_grid")
	if _show_dso_cb != null: _show_dso_cb.text = I18n.t("horizon.show_dso")
	if _show_dso_lbl_cb != null: _show_dso_lbl_cb.text = I18n.t("horizon.show_dso_lbl")
	if _show_panel_lbl_cb != null: _show_panel_lbl_cb.text = I18n.t("horizon.show_panel_lbl")

	if _paint_btn != null:
		_paint_btn.text = I18n.t("planner.paint_active") if _paint_btn.button_pressed else I18n.t("planner.paint_rect")
	if _panel_en_cb != null: _panel_en_cb.text = I18n.t("planner.panel_enabled")
	if _save_canvas_btn != null: _save_canvas_btn.text = I18n.t("planner.save_canvas")
	if _export_json_btn != null: _export_json_btn.text = I18n.t("planner.export_json")
	if _save_nina_btn != null: _save_nina_btn.text = I18n.t("planner.export_nina")
	if _nina_choice_title_lbl != null: _nina_choice_title_lbl.text = "✦ " + I18n.t("nina.choice_title")
	if _nina_choice_cancel_btn != null: _nina_choice_cancel_btn.text = "✕ " + I18n.t("common.cancel")
	if _nina_simple_btn != null: _nina_simple_btn.text = "💾  " + I18n.t("nina.save_simple_btn")
	if _nina_simple_desc_lbl != null: _nina_simple_desc_lbl.text = I18n.t("nina.save_simple_desc")
	if _nina_edit_btn != null: _nina_edit_btn.text = "⚙  " + I18n.t("nina.edit_seq_btn")
	if _nina_edit_desc_lbl != null: _nina_edit_desc_lbl.text = I18n.t("nina.edit_seq_desc")
	if _nina_editor != null: _nina_editor.apply_localization()
	if _cat_search_le != null: _cat_search_le.placeholder_text = I18n.t("catalog.search_ph")
	if _photo_vis_cb != null: _photo_vis_cb.text = I18n.t("astap.show_layer")
	if _astap_import_btn != null and not _astap_import_btn.disabled:
		_astap_import_btn.text = I18n.t("astap.import_btn")
	if _astap_place_btn != null:
		_astap_place_btn.text = I18n.t("astap.place_btn")
	if _astap_place_last_btn != null:
		_astap_place_last_btn.text = I18n.t("astap.place_last_btn")

	if _loupe_aim_opt != null and _loupe_aim_opt.item_count >= 3:
		_loupe_aim_opt.set_item_text(0, I18n.t("loupe.aim_center"))
		_loupe_aim_opt.set_item_text(1, I18n.t("loupe.aim_panel"))
		_loupe_aim_opt.set_item_text(2, I18n.t("loupe.aim_pointer"))
	if _loupe_zoom_lbl != null and _loupe_zoom_sl != null:
		_loupe_zoom_lbl.text = I18n.tf("loupe.zoom", [_loupe_zoom_sl.value])
	if _loupe_hint_lbl != null:
		_loupe_hint_lbl.text = "✥ " + I18n.t("loupe.drag_hint")
	if _passthrough_opacity_lbl != null and _passthrough_opacity_sl != null:
		_passthrough_opacity_lbl.text = I18n.tf("horizon.passthrough_opacity", [int(round(_passthrough_opacity_sl.value * 100.0))])
	if _passthrough_quick_lbl != null and _passthrough_quick_sl != null:
		_passthrough_quick_lbl.text = "%s %d%%" % [I18n.t("common.opacity"), int(round(_passthrough_quick_sl.value * 100.0))]

	# Update key section headings in order
	var sec_keys := [
		"planner.sec_optics", "planner.sec_mosaic", "planner.sec_panel_editor",
		"layers.sec_save", "layers.sec_saved",
		"astap.sec_title", "astap.sec_log", "astap.sec_photos",
		"horizon.sec_local", "horizon.sec_location", "horizon.sec_calendar", "horizon.sec_display",
	]
	for i in range(mini(sec_keys.size(), _section_lbls.size())):
		if is_instance_valid(_section_lbls[i]):
			_section_lbls[i].text = I18n.t(sec_keys[i])
	if is_inside_tree():
		_request_height_update()


func _small_label(t: String, min_w: int = 0) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 12)
	if min_w > 0:
		l.custom_minimum_size = Vector2(min_w, 0)
	_small_lbls.append(l)
	return l


func _make_spinbox(mn: float, mx: float, stp: float, val: float, cb: Callable) -> SpinBox:
	var sb := SpinBox.new()
	sb.min_value = mn
	sb.max_value = mx
	sb.step = stp
	sb.value = val
	sb.custom_minimum_size = Vector2(82, 0)
	sb.value_changed.connect(func(_v):
		if not _suppress_signals:
			cb.call()
	)
	return sb


func _make_check(t: String, pressed: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = t
	c.button_pressed = pressed
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.toggled.connect(func(_v):
		if not _suppress_signals:
			cb.call()
	)
	return c
