extends Node3D

## Skyframes VR — Main Application Coordinator

signal startup_completed()
signal profile_picker_opened()
signal user_profile_activated(user_id: String)

@export var splash_min_duration_sec: float = 2.2

var startup_finished: bool = false
var loading_card: VrLoadingCard

var user_profile_manager: UserProfileManager
var profile_screen: UserProfileScreen
var _profile_gate_open: bool = false

var catalog: CatalogLoader
var settings_manager: SettingsManager
var audio_manager: AudioManager
var location_manager: LocationManager
var optics_manager: OpticsManager
var optics: OpticsCalculator
var mosaic_params: Dictionary
var active_plan: Dictionary
var saved_layers: Array[Dictionary] = []
var selected_panel_id: String = ""

# Active ASTAP plate-solving state (for live progress UI & clean cancellation)
var _astap_solving: bool = false
var _astap_solve_file: String = ""
var _astap_solve_start_ms: int = 0
var _astap_cancel_state: Dictionary = {}
var _astap_timer_accum: float = 0.0
var _astap_task_id: int = -1

var sky_dome: CelestialDome
var horizon_overlay: HorizonOverlay
var xr_rig: XrRigController
var framing_loupe: FramingLoupe
var earth_globe: EarthGlobePicker
var vr_ui_panel: VrUiPanel
var planner_ui: PlannerUI

# Desktop companion UI elements
var _desktop_canvas: CanvasLayer
var _desktop_top_bar: HBoxContainer
var _desktop_profile_backdrop: ColorRect
var _desktop_hud_lbl: Label
var _desktop_toggle_btn: Button
var _desktop_resize_tween: Tween = null
var _desktop_initial_layout_done: bool = false

# Interactive state
var _paint_active: bool = false
var _paint_start_j2000: Vector3 = Vector3.FORWARD
var _last_aim_world_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _show_panel_coords: bool = true

# Feature #1: Horizon / Sidereal time state
var _local_horizon_mode: bool = false
var _observer_lat_deg: float = 60.17
var _observer_lon_deg: float = 24.94
var _local_min_alt_deg: float = 15.0
var _sim_unix_time: float = 0.0
var _play_time: bool = false
var _horizon_ui_accum: float = 0.0

# Feature #5: Framing Loupe state (mounted as rightmost 2x-wide square Main UI column)
var _loupe_enabled: bool = false
var _loupe_aim_mode: int = 0 # 0 = Active Mosaic Center, 1 = Selected Panel, 2 = Follow Aim

# Smooth slew animation (seated equatorial sky dome / globe rotation — preserves scale!)
var _slew_active: bool = false
var _slew_target_quat: Quaternion = Quaternion.IDENTITY
var _globe_mode: bool = false


func _ready() -> void:
	_sim_unix_time = float(Time.get_unix_time_from_system())
	get_tree().set_auto_accept_quit(false)

	# 1. Fast first-frame setup: WorldEnvironment, XR/Desktop Rig & 3D Beholder Loading Card!
	# Displays Beholder_load_card.png immediately inside the VR headset (and Desktop view) while loading.
	_setup_world_environment()

	xr_rig = XrRigController.new()
	xr_rig.name = "XrRigController"
	add_child(xr_rig)

	loading_card = VrLoadingCard.new()
	loading_card.name = "VrLoadingCard"
	add_child(loading_card)
	loading_card.attach_to_camera(xr_rig.get_active_camera(), xr_rig.xr_active)
	loading_card.set_progress(0.08, "Opening Beholder Observatory...")
	if xr_rig.xr_active and xr_rig.xr_interface != null:
		if xr_rig.xr_interface.has_signal("session_begun"):
			xr_rig.xr_interface.session_begun.connect(func():
				if is_instance_valid(loading_card):
					loading_card.snap_to_camera()
			)
		if xr_rig.xr_interface.has_signal("pose_recentered"):
			xr_rig.xr_interface.pose_recentered.connect(func():
				if is_instance_valid(loading_card):
					loading_card.snap_to_camera()
			)

	call_deferred("_run_staged_startup")


func _run_staged_startup() -> void:
	var start_ms := Time.get_ticks_msec()

	# Allow 2 GPU frames so Beholder_load_card.png renders cleanly in VR/Desktop before heavy loading
	await get_tree().process_frame
	await get_tree().process_frame

	# 2. Load astronomical catalogs (15,598 HYG stars, 1,427 OpenNGC DSOs, 89 constellations)
	if is_instance_valid(loading_card):
		loading_card.set_progress(0.22, "Loading HYG stars, OpenNGC deep-sky objects & constellations...")
	await get_tree().process_frame
	catalog = CatalogLoader.new()
	catalog.load_all()

	# 3. Load local User Profile registry + default managers (strictly isolated once a user logs in)
	if is_instance_valid(loading_card):
		loading_card.set_progress(0.42, "Loading local user profiles, observatories & optical presets...")
	await get_tree().process_frame
	user_profile_manager = UserProfileManager.new()
	user_profile_manager.load_registry()

	# Pre-load last active user's display language so the startup Profile Picker matches their preference
	if user_profile_manager.last_active_user_id != "":
		var peek_p := user_profile_manager.get_settings_path(user_profile_manager.last_active_user_id)
		if FileAccess.file_exists(peek_p):
			var peek_parsed = JSON.parse_string(FileAccess.get_file_as_string(peek_p))
			if typeof(peek_parsed) == TYPE_DICTIONARY:
				I18n.set_language(str((peek_parsed as Dictionary).get("language", "en")))

	settings_manager = SettingsManager.new()
	audio_manager = AudioManager.new()
	audio_manager.name = "AudioManager"
	add_child(audio_manager)
	audio_manager.apply_audio_settings(settings_manager.data.get("audio", {}))

	location_manager = LocationManager.new()
	location_manager.load_bundled_defaults()
	var init_loc := location_manager.get_location_by_id(location_manager.active_location_id)
	if not init_loc.is_empty():
		_observer_lat_deg = float(init_loc["lat_deg"])
		_observer_lon_deg = float(init_loc["lon_deg"])
	optics_manager = OpticsManager.new()
	optics_manager.load_bundled_defaults()
	optics = OpticsCalculator.new()
	optics_manager.apply_active_to_optics(optics)
	mosaic_params = MosaicSolver.default_params()
	mosaic_params["observer_lat_deg"] = _observer_lat_deg
	mosaic_params["observer_lon_deg"] = _observer_lon_deg
	mosaic_params["local_min_alt_deg"] = _local_min_alt_deg
	mosaic_params["unix_time"] = _sim_unix_time
	saved_layers = []

	# 4. Build Celestial Dome & Horizon Overlay (private photo sky maps stay unloaded until user login!)
	if is_instance_valid(loading_card):
		loading_card.set_progress(0.62, "Populating 360° celestial sphere & local horizon...")
	await get_tree().process_frame
	sky_dome = CelestialDome.new()
	sky_dome.name = "CelestialDome"
	add_child(sky_dome)
	sky_dome.user_skymap_layer.unload_tiles()
	sky_dome.populate_from_catalog(catalog)
	sky_dome.user_skymap_layer.import_progress.connect(func(msg: String):
		if planner_ui != null:
			planner_ui.set_status(msg)
	)
	sky_dome.user_skymap_layer.import_finished.connect(_on_skymap_import_finished)

	horizon_overlay = HorizonOverlay.new()
	horizon_overlay.name = "HorizonOverlay"
	horizon_overlay.visible = _local_horizon_mode
	add_child(horizon_overlay)

	# 5. Build Framing Loupe, PBR Earth/Moon Globe, Spatial UI & Startup Profile Gate
	if is_instance_valid(loading_card):
		loading_card.set_progress(0.82, "Preparing PBR Earth & Moon globes and spatial cockpit...")
	await get_tree().process_frame
	framing_loupe = FramingLoupe.new()
	framing_loupe.name = "FramingLoupe"
	add_child(framing_loupe)
	framing_loupe.bind_shared_world(get_viewport().world_3d)

	earth_globe = EarthGlobePicker.new()
	earth_globe.name = "EarthGlobePicker"
	add_child(earth_globe)
	earth_globe.set_saved_locations(location_manager.locations)
	earth_globe.set_active_location(_observer_lat_deg, _observer_lon_deg, false)
	earth_globe.set_unix_time(_sim_unix_time)
	earth_globe.location_picked.connect(_on_earth_globe_location_picked)
	earth_globe.ground_mode_changed.connect(_on_earth_ground_mode_changed)
	xr_rig.earth_globe = earth_globe

	planner_ui = PlannerUI.new()
	planner_ui.name = "PlannerUI"
	_connect_ui_signals()
	earth_globe.live_data_status_changed.connect(planner_ui.set_globe_live_status)

	profile_screen = UserProfileScreen.new()
	profile_screen.profile_selected.connect(activate_user_profile)
	profile_screen.profile_created_and_selected.connect(activate_user_profile)
	profile_screen.close_requested.connect(_close_profile_picker)
	profile_screen.exit_requested.connect(_on_exit_requested)

	if xr_rig.xr_active:
		vr_ui_panel = VrUiPanel.new()
		vr_ui_panel.name = "VrUiPanel"
		vr_ui_panel.visible = false # Revealed cleanly once Beholder load card finishes
		add_child(vr_ui_panel)
		vr_ui_panel.mount_control(planner_ui)
		vr_ui_panel.orb_clicked.connect(planner_ui.on_external_orb_clicked)
		planner_ui.set_vr_mode(true)
		xr_rig.vr_ui_panel = vr_ui_panel
		xr_rig.framing_loupe = framing_loupe
	else:
		_build_desktop_overlay()
		_desktop_canvas.visible = false # Revealed cleanly once Beholder load card finishes
		planner_ui.set_vr_mode(false)

	# Connect rig input signals now that sky_dome & UI are ready
	xr_rig.sky_clicked.connect(_on_sky_clicked)
	xr_rig.paint_started.connect(_on_paint_started)
	xr_rig.paint_updated.connect(_on_paint_updated)
	xr_rig.paint_finished.connect(_on_paint_finished)
	xr_rig.sky_drag_rotated.connect(_on_sky_drag_rotated)
	xr_rig.loupe_zoom_delta.connect(_on_loupe_zoom_delta)
	xr_rig.photo_place_drag_updated.connect(_on_photo_place_drag_updated)
	xr_rig.photo_place_scale_delta.connect(_on_photo_place_scale_delta)
	xr_rig.photo_place_rotate_delta.connect(_on_photo_place_rotate_delta)
	xr_rig.toggle_loupe_requested.connect(_on_toggle_loupe)
	xr_rig.toggle_ui_requested.connect(_on_toggle_vr_ui)
	xr_rig.aim_ray_updated.connect(func(d: Vector3): _last_aim_world_dir = d)

	# Mount live 768x768 1:1 square Framing Loupe texture inside Main UI's rightmost 2x-wide column
	framing_loupe.visible = false
	planner_ui.set_loupe_texture(framing_loupe.get_viewport_texture())
	_loupe_enabled = planner_ui.is_component_active("loupe")
	framing_loupe.set_active(_loupe_enabled)

	# 6. Solve initial backdrop mosaic around Orion Nebula (M42) and orient comfortably in front of user
	if is_instance_valid(loading_card):
		loading_card.set_progress(0.95, "Calibrating sky dome & preparing User Profile login...")
	await get_tree().process_frame
	_recompute_active_mosaic()
	sky_dome.mosaic_renderer.render_saved_layers(saved_layers, _show_panel_coords)
	planner_ui.setup_initial_data(catalog, optics, active_plan, optics_manager.to_presets_dict())
	planner_ui.sync_locations(location_manager.locations, location_manager.active_location_id, _observer_lat_deg, _observer_lon_deg)
	planner_ui.sync_saved_layers(saved_layers)
	planner_ui.sync_skymap_photos([], 0, AstapSolver.find_astap_executable())
	_slew_sky_to_radec(float(mosaic_params["center_ra_deg"]), float(mosaic_params["center_dec_deg"]), true)
	_update_horizon_readout(true)

	if is_instance_valid(loading_card):
		loading_card.set_progress(1.0, "Ready — Select or Create Local User Profile")

	# Hold Beholder_load_card.png briefly so the user sees it cleanly even on ultra-fast PCs
	var elapsed_sec := float(Time.get_ticks_msec() - start_ms) / 1000.0
	var rem_sec := splash_min_duration_sec - elapsed_sec
	if rem_sec > 0.05:
		await get_tree().create_timer(rem_sec).timeout

	# Unveil the Startup User Profile Picker (in VR or Desktop) and smoothly dock
	# the 3D Beholder load card + floating SkyFrames logo directly above it!
	_open_profile_picker(false)
	if xr_rig.xr_active:
		call_deferred("_deferred_vr_cockpit_setup")

	startup_finished = true
	startup_completed.emit()


func _deferred_vr_cockpit_setup() -> void:
	xr_rig.recenter_vr_cockpit()
	# Re-center once more after HMD tracking pose settles (~0.6s)
	await get_tree().create_timer(0.6).timeout
	xr_rig.recenter_vr_cockpit()


var _world_env: WorldEnvironment
var _ui_key_light: DirectionalLight3D
var _ui_rim_light: DirectionalLight3D


func _setup_world_environment() -> void:
	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.018, 0.036, 1.0)
	# Subtle cool-space ambient fill so PBR glass orbs, brushed aluminum grab bars,
	# anodized controllers, and metallic site pins have natural reflections
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.40, 0.62)
	env.ambient_light_energy = 0.55
	# Modern ACES Filmic tonemapping + selective HDR bloom (stars, active orbs, city lights, aurora)
	# Automatically disabled during Quest 3 AR Passthrough so alpha transparency stays razor-crisp!
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.12
	env.glow_hdr_scale = 2.0
	env.glow_intensity = 0.55
	env.glow_strength = 0.72
	env.glow_bloom = 0.14
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_world_env.environment = env
	add_child(_world_env)

	# Layer-2-ONLY studio key + cool orbital rim directional lights for PBR UI & controller artefacts
	# (light_cull_mask = 2 guarantees Layer-1 astronomical sky map & stars are completely untouched!)
	_ui_key_light = DirectionalLight3D.new()
	_ui_key_light.name = "StudioKeyLightLayer2"
	_ui_key_light.light_cull_mask = 2
	_ui_key_light.light_color = Color(1.0, 0.97, 0.92)
	_ui_key_light.light_energy = 1.45
	_ui_key_light.rotation_degrees = Vector3(-34.0, -32.0, 0.0)
	add_child(_ui_key_light)

	_ui_rim_light = DirectionalLight3D.new()
	_ui_rim_light.name = "OrbitalRimLightLayer2"
	_ui_rim_light.light_cull_mask = 2
	_ui_rim_light.light_color = Color(0.38, 0.76, 1.0)
	_ui_rim_light.light_energy = 0.85
	_ui_rim_light.rotation_degrees = Vector3(24.0, 142.0, 0.0)
	add_child(_ui_rim_light)


func _build_desktop_overlay() -> void:
	_desktop_canvas = CanvasLayer.new()
	_desktop_canvas.name = "DesktopOverlay"
	add_child(_desktop_canvas)

	# Movable floating sticky PlannerUI (orbs + grab lines + spread-out open columns incl. 2x square Loupe)
	planner_ui.anchor_left = 0.0
	planner_ui.anchor_right = 0.0
	planner_ui.anchor_top = 0.0
	planner_ui.anchor_bottom = 0.0
	planner_ui.offset_left = 14
	planner_ui.offset_top = 12
	planner_ui.offset_right = 670
	planner_ui.offset_bottom = 860
	_desktop_canvas.add_child(planner_ui)
	get_viewport().size_changed.connect(func():
		if planner_ui != null:
			_on_ui_preferred_size_changed(planner_ui.compute_preferred_size_px())
		if _profile_gate_open:
			_layout_desktop_profile_screen()
	)

	# Top-right compact HUD bar + Panel Hide/Show toggle
	_desktop_top_bar = HBoxContainer.new()
	_desktop_top_bar.anchor_left = 1.0; _desktop_top_bar.anchor_right = 1.0
	_desktop_top_bar.offset_left = -660; _desktop_top_bar.offset_right = -12
	_desktop_top_bar.offset_top = 12; _desktop_top_bar.offset_bottom = 44
	_desktop_top_bar.add_theme_constant_override("separation", 12)
	_desktop_top_bar.alignment = BoxContainer.ALIGNMENT_END
	_desktop_canvas.add_child(_desktop_top_bar)

	_desktop_hud_lbl = Label.new()
	_desktop_hud_lbl.text = "RA 00h 00m  Dec +00° 00'"
	_desktop_hud_lbl.add_theme_color_override("font_color", Color(0.75, 0.92, 1.0))
	_desktop_top_bar.add_child(_desktop_hud_lbl)

	_desktop_toggle_btn = Button.new()
	_desktop_toggle_btn.text = "Hide Panel [Tab]"
	var tb_n := StyleBoxFlat.new()
	tb_n.bg_color = Color(0.04, 0.08, 0.16, 0.90)
	tb_n.border_color = Color(0.32, 0.78, 1.0, 0.85)
	tb_n.border_width_top = 1; tb_n.border_width_left = 1
	tb_n.border_width_right = 1; tb_n.border_width_bottom = 3
	tb_n.set_corner_radius_all(8)
	tb_n.content_margin_left = 10; tb_n.content_margin_right = 10
	tb_n.content_margin_top = 4; tb_n.content_margin_bottom = 5
	tb_n.shadow_color = Color(0.0, 0.03, 0.10, 0.55)
	tb_n.shadow_size = 8
	tb_n.shadow_offset = Vector2(0.0, 3.0)
	var tb_h := tb_n.duplicate()
	tb_h.bg_color = Color(0.10, 0.22, 0.38, 0.96)
	tb_h.border_color = Color(0.42, 0.94, 1.0, 1.0)
	tb_h.shadow_color = Color(0.32, 0.86, 1.0, 0.35)
	tb_h.shadow_offset = Vector2.ZERO
	_desktop_toggle_btn.add_theme_stylebox_override("normal", tb_n)
	_desktop_toggle_btn.add_theme_stylebox_override("hover", tb_h)
	_desktop_toggle_btn.add_theme_stylebox_override("pressed", tb_h)
	_desktop_toggle_btn.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0))
	_desktop_toggle_btn.pressed.connect(func():
		if _profile_gate_open:
			return
		planner_ui.visible = not planner_ui.visible
		if planner_ui.visible:
			planner_ui.modulate.a = 0.0
			var ft := create_tween()
			ft.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			ft.tween_property(planner_ui, "modulate:a", 1.0, 0.15)
		_desktop_toggle_btn.text = (I18n.t("desktop.hide_panel") if planner_ui.visible else I18n.t("desktop.show_panel"))
	)
	_desktop_top_bar.add_child(_desktop_toggle_btn)

	# Centered User Profile Gate backdrop (Desktop mode)
	_desktop_profile_backdrop = ColorRect.new()
	_desktop_profile_backdrop.name = "DesktopProfileBackdrop"
	_desktop_profile_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_desktop_profile_backdrop.color = Color(0.01, 0.02, 0.05, 0.50)
	_desktop_profile_backdrop.visible = false
	_desktop_canvas.add_child(_desktop_profile_backdrop)

	if profile_screen != null:
		profile_screen.visible = false
		_desktop_profile_backdrop.add_child(profile_screen)
		_layout_desktop_profile_screen()


func _has_active_startup_header() -> bool:
	return is_instance_valid(loading_card) and not loading_card._fading_out


func _layout_desktop_profile_screen() -> void:
	if profile_screen == null or xr_rig.xr_active:
		return
	var vp := get_viewport().get_visible_rect().size
	var w := clampf(vp.x - 64.0, 620.0, 960.0)
	if _profile_gate_open and _has_active_startup_header():
		# Leave crisp 3D space above Account Selection for the docked Beholder load card + floating SkyFrames logo
		var top_pad := clampf(vp.y * 0.018, 10.0, 22.0)
		var bot_pad := clampf(vp.y * 0.020, 12.0, 26.0)
		var gap := clampf(vp.y * 0.018, 12.0, 22.0)
		var profile_h := clampf(vp.y * 0.565, 450.0, 610.0)
		var banner_h := maxf(160.0, vp.y - top_pad - gap - profile_h - bot_pad)
		var profile_top := top_pad + banner_h + gap
		profile_screen.anchor_left = 0.5
		profile_screen.anchor_right = 0.5
		profile_screen.anchor_top = 0.0
		profile_screen.anchor_bottom = 0.0
		profile_screen.offset_left = -w * 0.5
		profile_screen.offset_right = w * 0.5
		profile_screen.offset_top = profile_top
		profile_screen.offset_bottom = profile_top + profile_h
		if _desktop_profile_backdrop != null:
			# Keep backdrop crystal-clear so the 3D Beholder card & floating SkyFrames logo are never dimmed
			_desktop_profile_backdrop.color = Color(0.0, 0.0, 0.0, 0.0)
		var header_rect := Rect2((vp.x - w) * 0.5, top_pad, w, banner_h)
		if loading_card.is_docked():
			loading_card.update_desktop_header_rect(header_rect)
		else:
			loading_card.dock_above_desktop_rect(header_rect, 0.38)
	else:
		var h := clampf(vp.y - 64.0, 480.0, 650.0)
		profile_screen.anchor_left = 0.5
		profile_screen.anchor_right = 0.5
		profile_screen.anchor_top = 0.5
		profile_screen.anchor_bottom = 0.5
		profile_screen.offset_left = -w * 0.5
		profile_screen.offset_right = w * 0.5
		profile_screen.offset_top = -h * 0.5
		profile_screen.offset_bottom = h * 0.5
		if _desktop_profile_backdrop != null:
			_desktop_profile_backdrop.color = Color(0.01, 0.02, 0.05, 0.50)


func is_profile_picker_open() -> bool:
	return _profile_gate_open


func open_profile_picker(allow_cancel: bool = true) -> void:
	_open_profile_picker(allow_cancel)


func _open_profile_picker(allow_cancel: bool) -> void:
	if _astap_solving:
		_on_astap_cancel_requested()
	_exit_photo_placement_mode()
	if earth_globe != null and earth_globe.is_interactive_globe():
		earth_globe.hide_completely()
	_profile_gate_open = true
	if profile_screen != null:
		profile_screen.setup(user_profile_manager, allow_cancel)
		profile_screen.apply_localization()
	var with_startup_header := (not allow_cancel and _has_active_startup_header())
	if xr_rig.xr_active and vr_ui_panel != null:
		vr_ui_panel.set_profile_gate_mode(true, profile_screen, with_startup_header)
		vr_ui_panel.visible = true
		xr_rig.recenter_vr_cockpit()
		if with_startup_header:
			loading_card.dock_above_vr_panel(
				vr_ui_panel,
				vr_ui_panel.get_profile_gate_header_anchor_y(),
				vr_ui_panel.panel_size_meters.x,
				0.42
			)
	elif _desktop_canvas != null:
		_desktop_canvas.visible = true
		_layout_desktop_profile_screen()
		if _desktop_profile_backdrop != null:
			_desktop_profile_backdrop.visible = true
		if profile_screen != null:
			profile_screen.visible = true
			profile_screen.modulate.a = 0.0
			var pt := create_tween()
			pt.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			pt.tween_property(profile_screen, "modulate:a", 1.0, 0.22)
		if planner_ui != null:
			planner_ui.visible = false
		if _desktop_top_bar != null:
			_desktop_top_bar.visible = false
	profile_picker_opened.emit()


func _close_profile_picker() -> void:
	if user_profile_manager == null or user_profile_manager.active_user_id == "":
		return
	_profile_gate_open = false
	if is_instance_valid(loading_card):
		loading_card.fade_out_and_free(0.45)
	if xr_rig.xr_active and vr_ui_panel != null:
		vr_ui_panel.set_profile_gate_mode(false)
		vr_ui_panel.visible = true
		xr_rig.recenter_vr_cockpit()
	elif _desktop_canvas != null:
		if _desktop_profile_backdrop != null:
			_desktop_profile_backdrop.visible = false
		if profile_screen != null:
			profile_screen.visible = false
		if planner_ui != null:
			planner_ui.visible = true
			_on_ui_preferred_size_changed(planner_ui.compute_preferred_size_px())
		if _desktop_top_bar != null:
			_desktop_top_bar.visible = true


func activate_user_profile(uid: String) -> bool:
	## Activates a local user profile and switches ALL isolated per-user stores live:
	## 1) Settings + 2) Separate 3rd-party Credentials + 3) Observation Sites +
	## 4) Optical Train + 5) Saved Canvas Mosaics + 6) Private HEALPix Sky Map!
	if user_profile_manager == null:
		return false
	if _astap_solving:
		_on_astap_cancel_requested()
	_exit_photo_placement_mode()

	# Save previous active user's state cleanly before switching away
	var prev_uid := user_profile_manager.active_user_id
	if prev_uid != "" and prev_uid != uid:
		MosaicSerializer.save_canvas_layers(saved_layers)
		location_manager.save_locations()
		optics_manager.save_presets()
		settings_manager.save_settings()

	if not user_profile_manager.set_active_user(uid):
		return false

	# 1. Per-user Settings & strictly isolated 3rd-Party Credentials (credentials.json)
	var settings_p := user_profile_manager.get_settings_path(uid)
	var creds_p := user_profile_manager.get_credentials_path(uid)
	var is_brand_new_settings := not FileAccess.file_exists(settings_p)
	var pre_login_lang := I18n.get_language()
	settings_manager.set_storage_paths(settings_p, creds_p)
	settings_manager.load_settings()
	if is_brand_new_settings:
		settings_manager.data["language"] = pre_login_lang
		settings_manager.save_settings()

	# 2. Per-user Observation Locations
	location_manager.set_storage_path(user_profile_manager.get_locations_path(uid))
	location_manager.load_locations()
	var loc := location_manager.get_location_by_id(location_manager.active_location_id)
	if not loc.is_empty():
		_observer_lat_deg = float(loc["lat_deg"])
		_observer_lon_deg = float(loc["lon_deg"])
	if earth_globe != null:
		earth_globe.set_saved_locations(location_manager.locations)
		earth_globe.set_active_location(_observer_lat_deg, _observer_lon_deg, false)
	planner_ui.sync_locations(location_manager.locations, location_manager.active_location_id, _observer_lat_deg, _observer_lon_deg)

	# 3. Per-user Optical Train Presets
	optics_manager.set_storage_path(user_profile_manager.get_optics_path(uid))
	optics_manager.load_presets()
	optics_manager.apply_active_to_optics(optics)
	planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
	planner_ui.sync_optics(optics)

	# 4. Per-user Private Saved Canvas Mosaic Layers & Export Dir
	MosaicSerializer.set_user_paths(
		user_profile_manager.get_canvas_layers_path(uid),
		user_profile_manager.get_exports_dir(uid)
	)
	saved_layers = MosaicSerializer.load_canvas_layers()
	sky_dome.mosaic_renderer.render_saved_layers(saved_layers, _show_panel_coords)
	planner_ui.sync_saved_layers(saved_layers)

	# 5. Per-user Private HEALPix Photographic Sky Map (unloads previous user's tiles immediately!)
	sky_dome.user_skymap_layer.set_storage_root(user_profile_manager.get_skymap_dir(uid))
	var astap_p := str((settings_manager.data.get("integrations", {}) as Dictionary).get("astap_path", "")).strip_edges()
	if astap_p == "":
		astap_p = AstapSolver.find_astap_executable()
	planner_ui.sync_skymap_photos(
		sky_dome.user_skymap_layer.get_imported_photos(),
		sky_dome.user_skymap_layer.get_tile_count(),
		astap_p
	)

	# 6. Sync UI profile badge, apply all user settings, close Profile Gate!
	var user_dict := user_profile_manager.get_active_user()
	var avatar_tex := user_profile_manager.load_user_avatar_texture(uid)
	planner_ui.sync_active_user_profile(user_dict, avatar_tex)
	_recompute_active_mosaic()
	_update_horizon_readout(false)
	_apply_all_settings()
	_close_profile_picker()

	if audio_manager != null and startup_finished:
		audio_manager.play_orb_toggle()
	planner_ui.set_status("Active profile: %s" % str(user_dict.get("name", "Observer")))
	user_profile_activated.emit(uid)
	return true


func _connect_ui_signals() -> void:
	planner_ui.optics_changed.connect(_on_optics_changed)
	planner_ui.optics_component_action_requested.connect(_on_optics_component_action)
	planner_ui.mosaic_params_changed.connect(_on_mosaic_params_changed)
	planner_ui.panel_override_changed.connect(_on_panel_override_changed)
	planner_ui.panel_overrides_reset.connect(_on_panel_overrides_reset)
	planner_ui.selected_panel_changed.connect(_on_selected_panel_changed)
	planner_ui.paint_mode_toggled.connect(func(on: bool):
		if on and sky_dome != null and sky_dome.photo_placement_overlay.active:
			_exit_photo_placement_mode()
		xr_rig.paint_mode_enabled = on
		planner_ui.set_status("Paint Mode ON: drag on sky to paint a target rectangle." if on else "Select Mode: click sky to center mosaic or pick DSO.")
	)
	planner_ui.save_to_canvas_requested.connect(_on_save_to_canvas)
	planner_ui.export_skyframes_requested.connect(_on_export_skyframes)
	planner_ui.export_nina_requested.connect(_on_export_nina)
	planner_ui.export_nina_tree_requested.connect(_on_export_nina_tree)
	planner_ui.import_json_requested.connect(_on_import_json)
	planner_ui.layer_action_requested.connect(_on_layer_action)
	planner_ui.catalog_target_selected.connect(_on_catalog_target_selected)
	planner_ui.astap_import_requested.connect(_on_astap_import_requested)
	planner_ui.astap_cancel_requested.connect(_on_astap_cancel_requested)
	planner_ui.astap_placement_begin_requested.connect(_on_astap_placement_begin)
	planner_ui.astap_placement_changed.connect(_on_astap_placement_changed)
	planner_ui.astap_placement_solve_requested.connect(_on_astap_placement_solve_requested)
	planner_ui.astap_placement_cancelled.connect(_exit_photo_placement_mode)
	planner_ui.skymap_layer_toggled.connect(func(vis: bool, op: float):
		sky_dome.user_skymap_layer.set_layer_visible(vis)
		sky_dome.user_skymap_layer.set_layer_opacity(op)
	)
	planner_ui.skymap_clear_requested.connect(func():
		sky_dome.user_skymap_layer.clear_all_tiles()
		planner_ui.sync_skymap_photos([], 0, AstapSolver.find_astap_executable())
		planner_ui.set_status("Cleared all custom HEALPix sky map photo tiles.")
	)
	planner_ui.slew_to_radec_requested.connect(func(ra: float, dec: float): _slew_sky_to_radec(ra, dec, false))
	planner_ui.horizon_settings_changed.connect(_on_horizon_settings_changed)
	planner_ui.datetime_set_requested.connect(_on_datetime_set_requested)
	planner_ui.location_action_requested.connect(_on_location_action_requested)
	planner_ui.earth_globe_toggled.connect(_on_earth_globe_toggled)
	planner_ui.globe_layers_changed.connect(func(layers: Dictionary):
		if earth_globe != null:
			earth_globe.set_layer_options(layers)
	)
	planner_ui.globe_live_refresh_requested.connect(func():
		if earth_globe != null:
			earth_globe.refresh_live_data(true)
			planner_ui.set_status("Refreshing live global satellite clouds, NOAA aurora oval & local weather...")
	)
	planner_ui.ground_transparency_changed.connect(_on_ground_transparency_changed)
	planner_ui.passthrough_changed.connect(_on_passthrough_changed)
	planner_ui.loupe_settings_changed.connect(_on_loupe_settings_changed)
	planner_ui.loupe_pan_requested.connect(_on_loupe_pan_requested)
	planner_ui.loupe_pa_nudge_requested.connect(_on_loupe_pa_nudge_requested)
	planner_ui.loupe_drag_state_changed.connect(func(d: bool):
		if framing_loupe != null:
			framing_loupe.set_dragging_visual(d)
	)
	planner_ui.display_settings_changed.connect(_on_display_settings_changed)
	planner_ui.settings_patch_requested.connect(_on_settings_patch_requested)
	planner_ui.audio_test_requested.connect(func():
		if audio_manager != null:
			audio_manager.play_test_chime()
	)
	planner_ui.connections_test_requested.connect(_on_test_third_party_connections)
	planner_ui.reset_defaults_requested.connect(_on_reset_settings_defaults)
	planner_ui.switch_user_requested.connect(func(): _open_profile_picker(true))
	planner_ui.recenter_vr_requested.connect(func(): xr_rig.recenter_vr_cockpit())
	planner_ui.preferred_size_changed.connect(_on_ui_preferred_size_changed)
	planner_ui.component_states_changed.connect(_on_ui_component_states_changed)
	planner_ui.desktop_drag_delta.connect(_on_desktop_ui_dragged)
	planner_ui.exit_requested.connect(_on_exit_requested)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_exit_requested()


func _on_ui_component_states_changed(states: Dictionary) -> void:
	_loupe_enabled = bool(states.get("loupe", false))
	if framing_loupe != null:
		framing_loupe.set_active(_loupe_enabled)
		framing_loupe.visible = false # Always rendered inside Main UI's rightmost square 2x-wide column
	if vr_ui_panel != null:
		vr_ui_panel.set_component_states(states)
	if audio_manager != null and startup_finished:
		audio_manager.play_orb_toggle()


func _on_ui_preferred_size_changed(size_px: Vector2i) -> void:
	if vr_ui_panel != null:
		vr_ui_panel.set_dynamic_size_px(size_px)
	elif planner_ui != null and not xr_rig.xr_active:
		var vp := get_viewport().get_visible_rect().size
		var max_w := maxf(460.0, vp.x - 24.0)
		var max_h := maxf(130.0, vp.y - 24.0)
		var clamped_w := minf(float(size_px.x), max_w)
		var clamped_h := minf(float(size_px.y), max_h)
		var x0 := clampf(planner_ui.offset_left, 8.0, maxf(8.0, vp.x - clamped_w - 8.0))
		var y0 := clampf(planner_ui.offset_top, 8.0, maxf(8.0, vp.y - clamped_h - 8.0))
		var target_r := x0 + clamped_w
		var target_b := y0 + clamped_h

		if _desktop_resize_tween != null and _desktop_resize_tween.is_valid():
			_desktop_resize_tween.kill()

		if not _desktop_initial_layout_done or not planner_ui.visible or not startup_finished:
			_desktop_initial_layout_done = true
			planner_ui.offset_left = x0
			planner_ui.offset_top = y0
			planner_ui.offset_right = target_r
			planner_ui.offset_bottom = target_b
			if planner_ui._ribbon_overlay != null:
				planner_ui._ribbon_overlay.wake_animation()
			return

		# Swift, fluid animated window resize on Desktop while keeping ribbons synced every frame
		_desktop_resize_tween = create_tween()
		_desktop_resize_tween.set_parallel(true)
		_desktop_resize_tween.set_trans(Tween.TRANS_QUART)
		_desktop_resize_tween.set_ease(Tween.EASE_OUT)
		_desktop_resize_tween.tween_property(planner_ui, "offset_left", x0, 0.18)
		_desktop_resize_tween.tween_property(planner_ui, "offset_top", y0, 0.18)
		_desktop_resize_tween.tween_property(planner_ui, "offset_right", target_r, 0.18)
		_desktop_resize_tween.tween_property(planner_ui, "offset_bottom", target_b, 0.18)
		_desktop_resize_tween.tween_method(func(_t: float):
			if planner_ui != null and planner_ui._ribbon_overlay != null:
				planner_ui._ribbon_overlay.wake_animation()
		, 0.0, 1.0, 0.18)


func _on_desktop_ui_dragged(delta: Vector2) -> void:
	if planner_ui == null or xr_rig.xr_active:
		return
	if _desktop_resize_tween != null and _desktop_resize_tween.is_valid():
		_desktop_resize_tween.kill()
	var vp := get_viewport().get_visible_rect().size
	var w := planner_ui.offset_right - planner_ui.offset_left
	var h := planner_ui.offset_bottom - planner_ui.offset_top
	var x0 := clampf(planner_ui.offset_left + delta.x, 4.0, maxf(4.0, vp.x - w - 4.0))
	var y0 := clampf(planner_ui.offset_top + delta.y, 4.0, maxf(4.0, vp.y - h - 4.0))
	planner_ui.offset_left = x0
	planner_ui.offset_top = y0
	planner_ui.offset_right = x0 + w
	planner_ui.offset_bottom = y0 + h


func _on_exit_requested() -> void:
	_on_astap_cancel_requested()
	if _astap_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_astap_task_id)
		_astap_task_id = -1
	var has_active_user := (user_profile_manager != null and user_profile_manager.active_user_id != "")
	if has_active_user:
		if saved_layers != null:
			MosaicSerializer.save_canvas_layers(saved_layers)
		if location_manager != null:
			location_manager.save_locations()
		if optics_manager != null:
			optics_manager.save_presets()
		if settings_manager != null:
			settings_manager.save_settings()
	if xr_rig != null and xr_rig.passthrough_enabled:
		xr_rig.set_passthrough(false)
	print("Skyframes: Exiting gracefully.")
	get_tree().quit(0)


func _process(delta: float) -> void:
	if not startup_finished:
		return

	# Sidereal time playback when enabled
	if _play_time:
		_sim_unix_time += delta * 600.0 # 10 min/sec sidereal preview
		if _local_horizon_mode:
			_apply_local_horizon_orientation()
		if earth_globe != null and earth_globe.visible:
			earth_globe.set_unix_time(_sim_unix_time)

	# Smooth slew animation in Equatorial mode (using quaternion preserves Globe scale!)
	if _slew_active and not _local_horizon_mode:
		var cur_q := sky_dome.quaternion
		var nxt_q := cur_q.slerp(_slew_target_quat, clampf(delta * 5.5, 0.0, 1.0)).normalized()
		sky_dome.quaternion = nxt_q
		if cur_q.angle_to(_slew_target_quat) < 0.002:
			sky_dome.quaternion = _slew_target_quat
			_slew_active = false

	# Update Framing Loupe aim live
	if _loupe_enabled:
		_update_loupe_aim()

	# Update live elapsed ASTAP solving indicator so the user sees immediate active feedback
	if _astap_solving:
		_astap_timer_accum += delta
		if _astap_timer_accum >= 0.25:
			_astap_timer_accum = 0.0
			var sec := float(Time.get_ticks_msec() - _astap_solve_start_ms) / 1000.0
			var msg := "⏳ ASTAP plate-solving %s (%.1fs)..." % [_astap_solve_file, sec]
			planner_ui.set_astap_solving_state(true, msg, Color(1.0, 0.86, 0.34))
			planner_ui.set_status(msg)

	# Update cursor/aim HUD & horizon readout periodically
	_horizon_ui_accum += delta
	if _horizon_ui_accum >= 0.25:
		_horizon_ui_accum = 0.0
		_update_horizon_readout()
		if _desktop_hud_lbl != null:
			var jv := sky_dome.world_dir_to_j2000_vec(_last_aim_world_dir)
			var rd := AstroMath.vec_to_ra_dec(jv)
			var extra := ""
			if _local_horizon_mode:
				var aa := AstroMath.equatorial_to_altaz(rd.x, rd.y, _observer_lat_deg, _observer_lon_deg, _sim_unix_time)
				extra = "  |  Alt %.1f° Az %.1f°" % [aa.x, aa.y]
			_desktop_hud_lbl.text = "Aim: %s  %s%s" % [AstroMath.format_ra_hms(rd.x), AstroMath.format_dec_dms(rd.y), extra]


func _unhandled_key_input(event: InputEvent) -> void:
	if not startup_finished or _profile_gate_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_TAB and not xr_rig.xr_active:
			planner_ui.visible = not planner_ui.visible
			if planner_ui.visible:
				planner_ui.modulate.a = 0.0
				var ft := create_tween()
				ft.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				ft.tween_property(planner_ui, "modulate:a", 1.0, 0.15)
			if _desktop_toggle_btn != null:
				_desktop_toggle_btn.text = (I18n.t("desktop.hide_panel") if planner_ui.visible else I18n.t("desktop.show_panel"))
		elif ke.keycode == KEY_P:
			var next_paint := not xr_rig.paint_mode_enabled
			xr_rig.paint_mode_enabled = next_paint
			planner_ui.set_paint_mode_visual(next_paint)
		elif ke.keycode == KEY_L:
			_on_toggle_loupe()
		elif ke.keycode == KEY_ESCAPE:
			if planner_ui != null and planner_ui.close_top_nina_popup():
				pass
			elif sky_dome != null and sky_dome.photo_placement_overlay.active:
				_exit_photo_placement_mode()


func _recompute_active_mosaic() -> void:
	mosaic_params["observer_lat_deg"] = _observer_lat_deg
	mosaic_params["observer_lon_deg"] = _observer_lon_deg
	mosaic_params["local_min_alt_deg"] = _local_min_alt_deg
	mosaic_params["unix_time"] = _sim_unix_time
	active_plan = MosaicSolver.solve(optics, mosaic_params)
	sky_dome.mosaic_renderer.render_active_plan(active_plan, selected_panel_id, _show_panel_coords)
	if planner_ui != null and planner_ui.is_inside_tree():
		planner_ui.sync_plan(active_plan, selected_panel_id)


func _on_optics_changed(d: Dictionary) -> void:
	optics.from_dict(d)
	planner_ui.sync_optics(optics)
	_recompute_active_mosaic()


func _on_optics_component_action(component_type: String, action: String, comp_id: String, payload: Dictionary) -> void:
	match component_type:
		"camera":
			match action:
				"select":
					if not optics_manager.get_camera_by_id(comp_id).is_empty():
						optics_manager.active_camera_id = comp_id
						optics_manager.save_presets()
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Selected camera: %s" % optics.camera_name)
				"save_new":
					var added := optics_manager.add_camera(
						str(payload.get("name", "")),
						float(payload.get("sensor_width_mm", optics.sensor_width_mm)),
						float(payload.get("sensor_height_mm", optics.sensor_height_mm)),
						float(payload.get("pixel_pitch_um", optics.pixel_pitch_um))
					)
					optics_manager.apply_active_to_optics(optics)
					planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
					planner_ui.sync_optics(optics)
					_recompute_active_mosaic()
					planner_ui.set_status("Saved new camera preset: '%s'" % str(added["name"]))
				"update":
					if optics_manager.update_camera(
						comp_id,
						str(payload.get("name", "")),
						float(payload.get("sensor_width_mm", optics.sensor_width_mm)),
						float(payload.get("sensor_height_mm", optics.sensor_height_mm)),
						float(payload.get("pixel_pitch_um", optics.pixel_pitch_um))
					):
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Updated camera preset: '%s'" % optics.camera_name)
				"remove":
					if optics_manager.remove_camera(comp_id):
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Removed camera preset. Active: '%s'" % optics.camera_name)
					else:
						planner_ui.set_status("Cannot remove the last remaining camera preset.")
		"lens":
			match action:
				"select":
					var l_dict := optics_manager.get_lens_by_id(comp_id)
					if not l_dict.is_empty():
						optics_manager.active_lens_id = comp_id
						var rec_red := str(l_dict.get("recommended_reducer_id", ""))
						if rec_red != "" and not optics_manager.get_reducer_by_id(rec_red).is_empty():
							optics_manager.active_reducer_id = rec_red
						optics_manager.save_presets()
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Selected lens: %s" % optics.lens_name)
				"save_new":
					var added := optics_manager.add_lens(
						str(payload.get("name", "")),
						float(payload.get("focal_length_mm", optics.focal_length_mm)),
						float(payload.get("f_number", optics.f_number)),
						str(payload.get("recommended_reducer_id", ""))
					)
					optics_manager.apply_active_to_optics(optics)
					planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
					planner_ui.sync_optics(optics)
					_recompute_active_mosaic()
					planner_ui.set_status("Saved new lens preset: '%s'" % str(added["name"]))
				"update":
					if optics_manager.update_lens(
						comp_id,
						str(payload.get("name", "")),
						float(payload.get("focal_length_mm", optics.focal_length_mm)),
						float(payload.get("f_number", optics.f_number)),
						str(payload.get("recommended_reducer_id", ""))
					):
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Updated lens preset: '%s'" % optics.lens_name)
				"remove":
					if optics_manager.remove_lens(comp_id):
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Removed lens preset. Active: '%s'" % optics.lens_name)
					else:
						planner_ui.set_status("Cannot remove the last remaining lens preset.")
		"reducer":
			match action:
				"select":
					if not optics_manager.get_reducer_by_id(comp_id).is_empty():
						optics_manager.active_reducer_id = comp_id
						optics_manager.save_presets()
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Selected reducer/extender: %s" % optics.reducer_name)
				"save_new":
					var added := optics_manager.add_reducer(
						str(payload.get("name", "")),
						float(payload.get("factor", optics.reducer_factor))
					)
					optics_manager.apply_active_to_optics(optics)
					planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
					planner_ui.sync_optics(optics)
					_recompute_active_mosaic()
					planner_ui.set_status("Saved new reducer/extender: '%s'" % str(added["name"]))
				"update":
					if optics_manager.update_reducer(
						comp_id,
						str(payload.get("name", "")),
						float(payload.get("factor", optics.reducer_factor))
					):
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Updated reducer/extender: '%s'" % optics.reducer_name)
				"remove":
					if optics_manager.remove_reducer(comp_id):
						optics_manager.apply_active_to_optics(optics)
						planner_ui.sync_optics_presets(optics_manager.to_presets_dict())
						planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
						planner_ui.set_status("Removed reducer/extender. Active: '%s'" % optics.reducer_name)
					else:
						planner_ui.set_status("Cannot remove the last remaining reducer/extender preset.")


func _on_mosaic_params_changed(patch: Dictionary) -> void:
	for k in patch.keys():
		mosaic_params[k] = patch[k]
	_recompute_active_mosaic()


func _on_panel_override_changed(panel_id: String, ov: Dictionary) -> void:
	var overrides: Dictionary = mosaic_params.get("panel_overrides", {})
	overrides[panel_id] = ov
	mosaic_params["panel_overrides"] = overrides
	selected_panel_id = panel_id
	_recompute_active_mosaic()


func _on_panel_overrides_reset() -> void:
	mosaic_params["panel_overrides"] = {}
	_recompute_active_mosaic()
	planner_ui.set_status("Reset all per-panel custom coordinate/PA overrides.")


func _on_selected_panel_changed(panel_id: String) -> void:
	selected_panel_id = panel_id
	sky_dome.mosaic_renderer.render_active_plan(active_plan, selected_panel_id, _show_panel_coords)


func _on_sky_clicked(ray_origin: Vector3, world_dir: Vector3) -> void:
	var hit := sky_dome.ray_to_j2000_vec(ray_origin, world_dir, _globe_mode)
	if not bool(hit["hit"]):
		return
	var j_vec: Vector3 = hit["vec"]
	var hit_dso := sky_dome.pick_nearest_dso(j_vec, 2.2)
	if not hit_dso.is_empty():
		mosaic_params["center_ra_deg"] = float(hit_dso["ra_deg"])
		mosaic_params["center_dec_deg"] = float(hit_dso["dec_deg"])
		mosaic_params["name"] = str(hit_dso.get("name", hit_dso.get("id", "Target")))
		mosaic_params["panel_overrides"] = {}
		_recompute_active_mosaic()
		planner_ui.set_status("Centered mosaic on %s (RA %s, Dec %s)." % [
			str(hit_dso["name"]),
			AstroMath.format_ra_hms(float(hit_dso["ra_deg"])),
			AstroMath.format_dec_dms(float(hit_dso["dec_deg"])),
		])
	else:
		var rd := AstroMath.vec_to_ra_dec(j_vec)
		mosaic_params["center_ra_deg"] = rd.x
		mosaic_params["center_dec_deg"] = rd.y
		mosaic_params["panel_overrides"] = {}
		_recompute_active_mosaic()
		planner_ui.set_status("Centered mosaic at RA %s, Dec %s." % [
			AstroMath.format_ra_hms(rd.x),
			AstroMath.format_dec_dms(rd.y),
		])


func _on_paint_started(ray_origin: Vector3, world_dir: Vector3) -> void:
	var hit := sky_dome.ray_to_j2000_vec(ray_origin, world_dir, _globe_mode)
	if not bool(hit["hit"]):
		return
	_paint_active = true
	_paint_start_j2000 = hit["vec"]


func _on_paint_updated(ray_origin: Vector3, world_dir: Vector3) -> void:
	if not _paint_active:
		return
	var hit := sky_dome.ray_to_j2000_vec(ray_origin, world_dir, _globe_mode)
	if not bool(hit["hit"]):
		return
	var cur_j: Vector3 = hit["vec"]
	var ref_up := sky_dome.world_dir_to_j2000_vec(Vector3.UP)
	sky_dome.mosaic_renderer.update_paint_preview(true, _paint_start_j2000, cur_j, ref_up)


func _on_paint_finished(ray_origin: Vector3, world_dir: Vector3) -> void:
	if not _paint_active:
		return
	_paint_active = false
	var hit := sky_dome.ray_to_j2000_vec(ray_origin, world_dir, _globe_mode)
	sky_dome.mosaic_renderer.update_paint_preview(false)
	if not bool(hit["hit"]):
		return
	var end_j: Vector3 = hit["vec"]
	var ref_up := sky_dome.world_dir_to_j2000_vec(Vector3.UP)

	active_plan = MosaicSolver.solve_painted_rectangle(_paint_start_j2000, end_j, optics, mosaic_params, ref_up)
	mosaic_params = active_plan["params"]
	sky_dome.mosaic_renderer.render_active_plan(active_plan, selected_panel_id, _show_panel_coords)
	planner_ui.sync_plan(active_plan, selected_panel_id)
	planner_ui.set_status("Painted %.1f° × %.1f° sky region -> proposed %d frames (%s). Edit any parameter freely." % [
		float(active_plan["desired_width_deg"]),
		float(active_plan["desired_height_deg"]),
		int(active_plan["panel_count"]),
		str(active_plan["projection_name"]),
	])


func _on_sky_drag_rotated(rot_delta: Quaternion) -> void:
	if _local_horizon_mode:
		return
	_slew_active = false
	# Using quaternion preserves sky_dome.scale (keeps Miniature Sky Globe scaled!)
	sky_dome.quaternion = (rot_delta * sky_dome.quaternion).normalized()


func _on_save_to_canvas(layer_name: String, color_hex: String, notes: String) -> void:
	var lname := layer_name.strip_edges()
	if lname == "":
		lname = str(active_plan.get("name", "Mosaic %d" % (saved_layers.size() + 1)))
	var plan_copy := active_plan.duplicate(true)
	plan_copy["name"] = lname
	var layer := {
		"id": "layer_%d" % Time.get_ticks_usec(),
		"name": lname,
		"color": color_hex,
		"notes": notes,
		"visible": true,
		"locked": false,
		"created_utc": Time.get_datetime_string_from_system(true, true),
		"plan": plan_copy,
	}
	saved_layers.append(layer)
	MosaicSerializer.save_canvas_layers(saved_layers)
	sky_dome.mosaic_renderer.render_saved_layers(saved_layers, _show_panel_coords)
	planner_ui.sync_saved_layers(saved_layers)
	planner_ui.set_status("Saved '%s' (%d frames with central coordinates) onto sky map canvas." % [lname, int(plan_copy["panel_count"])])


func _on_export_skyframes(plan_override: Dictionary) -> void:
	var plan_to_export := active_plan if plan_override.is_empty() else plan_override
	var res := MosaicSerializer.export_skyframes_json(plan_to_export)
	if bool(res["ok"]):
		planner_ui.set_status("Exported Skyframes .json -> " + ", ".join(res["paths"]))
	else:
		planner_ui.set_status("Failed to export Skyframes .json.")


func _on_export_nina(plan_override: Dictionary) -> void:
	var plan_to_export := active_plan if plan_override.is_empty() else plan_override
	var res := MosaicSerializer.export_nina_json(plan_to_export)
	if bool(res["ok"]):
		planner_ui.set_status("Saved Simple N.I.N.A. Sequence (.nina.json) -> " + ", ".join(res["paths"]))
	else:
		planner_ui.set_status("Failed to save N.I.N.A. .json.")
	planner_ui.notify_nina_export_result(res)


func _on_export_nina_tree(tree_root: Dictionary, base_name: String, custom_path: String) -> void:
	var res := MosaicSerializer.export_nina_sequence_tree(tree_root, base_name, custom_path)
	if bool(res["ok"]):
		planner_ui.set_status("Saved Edited N.I.N.A. Advanced Sequence (.nina.json) -> " + ", ".join(res["paths"]))
	else:
		planner_ui.set_status("Failed to save N.I.N.A. Advanced Sequence .json.")
	planner_ui.notify_nina_export_result(res)


func _on_import_json(path: String) -> void:
	var res := MosaicSerializer.import_mosaic_json(path, optics)
	if not bool(res["ok"]):
		planner_ui.set_status("Import failed: " + str(res.get("error", "")))
		return
	var imported_plan: Dictionary = res["plan"]
	var lname := str(imported_plan.get("name", path.get_file().get_basename()))
	var layer := {
		"id": "import_%d" % Time.get_ticks_usec(),
		"name": lname + " [" + str(res.get("source", "json")).to_upper() + "]",
		"color": "#70a1ff",
		"notes": "Imported from " + path.get_file(),
		"visible": true,
		"locked": false,
		"created_utc": Time.get_datetime_string_from_system(true, true),
		"plan": imported_plan,
	}
	saved_layers.append(layer)
	MosaicSerializer.save_canvas_layers(saved_layers)
	sky_dome.mosaic_renderer.render_saved_layers(saved_layers, _show_panel_coords)
	planner_ui.sync_saved_layers(saved_layers)
	_slew_sky_to_radec(float(imported_plan["center_ra_deg"]), float(imported_plan["center_dec_deg"]), false)
	planner_ui.set_status("Imported %d frames from %s onto sky map canvas." % [int(imported_plan["panel_count"]), path.get_file()])


func _on_layer_action(layer_id: String, action: String) -> void:
	for i in range(saved_layers.size()):
		var layer := saved_layers[i]
		if str(layer["id"]) != layer_id:
			continue
		var plan: Dictionary = layer.get("plan", {})
		match action:
			"toggle_visible":
				layer["visible"] = not bool(layer.get("visible", true))
			"toggle_lock":
				layer["locked"] = not bool(layer.get("locked", false))
			"load":
				if not bool(layer.get("locked", false)):
					if plan.has("params") and typeof(plan["params"]) == TYPE_DICTIONARY:
						mosaic_params = (plan["params"] as Dictionary).duplicate(true)
						if plan.has("optics") and typeof(plan["optics"]) == TYPE_DICTIONARY:
							optics.from_dict(plan["optics"])
							planner_ui.sync_optics(optics)
						_recompute_active_mosaic()
					else:
						active_plan = plan.duplicate(true)
						sky_dome.mosaic_renderer.render_active_plan(active_plan, "", _show_panel_coords)
						planner_ui.sync_plan(active_plan)
					planner_ui.set_status("Loaded canvas layer '%s' into active editor." % str(layer["name"]))
			"slew":
				_slew_sky_to_radec(float(plan.get("center_ra_deg", 0.0)), float(plan.get("center_dec_deg", 0.0)), false)
			"export_skyframes":
				_on_export_skyframes(plan)
			"export_nina":
				_on_export_nina(plan)
			"delete":
				if not bool(layer.get("locked", false)):
					saved_layers.remove_at(i)
					planner_ui.set_status("Deleted canvas layer.")
		MosaicSerializer.save_canvas_layers(saved_layers)
		sky_dome.mosaic_renderer.render_saved_layers(saved_layers, _show_panel_coords)
		planner_ui.sync_saved_layers(saved_layers)
		return


func _on_catalog_target_selected(obj: Dictionary, center_mosaic: bool) -> void:
	var ra := float(obj.get("ra_deg", 0.0))
	var dec := float(obj.get("dec_deg", 0.0))
	var tname := str(obj.get("name", obj.get("id", "Target")))
	if center_mosaic:
		mosaic_params["center_ra_deg"] = ra
		mosaic_params["center_dec_deg"] = dec
		mosaic_params["name"] = tname
		mosaic_params["panel_overrides"] = {}
		_recompute_active_mosaic()
	_slew_sky_to_radec(ra, dec, false)
	planner_ui.set_status("Slewed to %s (%s, %s)." % [tname, AstroMath.format_ra_hms(ra), AstroMath.format_dec_dms(dec)])


func _get_current_view_center_radec() -> Vector2:
	## Returns J2000 (ra_deg, dec_deg) at the center of the user's current view on the sky dome.
	var cam := xr_rig.get_active_camera() if xr_rig != null else null
	var world_fwd := (-cam.global_transform.basis.z).normalized() if cam != null else Vector3(0.0, 0.0, -1.0)
	if sky_dome == null:
		return Vector2.ZERO
	var j_vec := sky_dome.world_dir_to_j2000_vec(world_fwd)
	return AstroMath.vec_to_ra_dec(j_vec)


func _on_astap_placement_begin(image_path: String) -> void:
	if sky_dome == null or sky_dome.photo_placement_overlay == null:
		return
	if _astap_solving:
		planner_ui.set_status("ASTAP is currently solving — click Cancel before placing a new photo.")
		return
	# Exit Paint Mode if active so sky dragging moves the photo cleanly
	if xr_rig.paint_mode_enabled:
		xr_rig.paint_mode_enabled = false
		planner_ui.set_paint_mode_visual(false)

	var view_rd := _get_current_view_center_radec()
	var init_fov := float(planner_ui._astap_fov_sb.value) if (planner_ui != null and planner_ui._astap_fov_sb != null) else 0.0
	if init_fov <= 0.1:
		var ext_l := image_path.get_extension().to_lower()
		if ext_l in ["jpg", "jpeg"]:
			var probe := AstapSolver.load_astro_image(image_path)
			if probe != null:
				var exif := AstapSolver.estimate_jpeg_fov_y_deg(image_path, probe.get_width(), probe.get_height(), optics.sensor_height_mm)
				init_fov = float(exif.get("fov_y_deg", 0.0))
	if init_fov <= 0.1:
		init_fov = 5.0

	var res := sky_dome.photo_placement_overlay.begin_placement(image_path, view_rd.x, view_rd.y, init_fov, 0.0, 25.0)
	if not bool(res.get("ok", false)):
		planner_ui.set_status("Could not open photo for sky placement: " + str(res.get("error", "")))
		return

	xr_rig.photo_placement_mode = true
	planner_ui.sync_astap_placement_state(sky_dome.photo_placement_overlay.get_hint_dict())
	planner_ui.set_astap_solving_state(
		false,
		"◎ Place & scale %s roughly over its sky region, then click 'Solve Placed Region'." % image_path.get_file(),
		Color(1.0, 0.88, 0.36),
		image_path
	)
	planner_ui.set_status("Guided Placement active: drag photo on sky dome, scale FoV, then click 'Solve Placed Region (ASTAP)'.")


func _on_astap_placement_changed(patch: Dictionary) -> void:
	if sky_dome == null or not sky_dome.photo_placement_overlay.active:
		return
	var ov := sky_dome.photo_placement_overlay
	var ra := ov.center_ra_deg
	var dec := ov.center_dec_deg
	var fov := ov.fov_y_deg
	var pa := ov.pa_deg
	var rad := ov.search_radius_deg

	if bool(patch.get("snap_to_view", false)):
		var vrd := _get_current_view_center_radec()
		ra = vrd.x
		dec = vrd.y
	if bool(patch.get("snap_to_target", false)):
		ra = float(active_plan.get("center_ra_deg", mosaic_params.get("center_ra_deg", ra)))
		dec = float(active_plan.get("center_dec_deg", mosaic_params.get("center_dec_deg", dec)))
		_slew_sky_to_radec(ra, dec, false)
	if patch.has("fov_y_deg"):
		fov = float(patch["fov_y_deg"])
	if patch.has("fov_scale_mult"):
		fov = clampf(fov * float(patch["fov_scale_mult"]), 0.25, 75.0)
	if patch.has("pa_deg"):
		pa = float(patch["pa_deg"])
	if patch.has("pa_delta_deg"):
		pa = AstroMath.wrap_deg_360(pa + float(patch["pa_delta_deg"]))
	if patch.has("search_radius_deg"):
		rad = float(patch["search_radius_deg"])
	if patch.has("opacity"):
		ov.set_preview_opacity(float(patch["opacity"]))

	ov.set_pose(ra, dec, fov, pa, rad)
	planner_ui.sync_astap_placement_state(ov.get_hint_dict())


func _on_photo_place_drag_updated(ray_origin: Vector3, world_dir: Vector3) -> void:
	if sky_dome == null or not sky_dome.photo_placement_overlay.active:
		return
	var hit := sky_dome.ray_to_j2000_vec(ray_origin, world_dir, _globe_mode)
	if not bool(hit["hit"]):
		return
	var rd := AstroMath.vec_to_ra_dec(hit["vec"] as Vector3)
	sky_dome.photo_placement_overlay.set_pose(rd.x, rd.y)
	planner_ui.sync_astap_placement_state(sky_dome.photo_placement_overlay.get_hint_dict())


func _on_photo_place_scale_delta(scale_mult: float) -> void:
	if sky_dome == null or not sky_dome.photo_placement_overlay.active:
		return
	var ov := sky_dome.photo_placement_overlay
	ov.set_pose(ov.center_ra_deg, ov.center_dec_deg, clampf(ov.fov_y_deg * scale_mult, 0.25, 75.0))
	planner_ui.sync_astap_placement_state(ov.get_hint_dict())


func _on_photo_place_rotate_delta(delta_pa_deg: float) -> void:
	if sky_dome == null or not sky_dome.photo_placement_overlay.active:
		return
	var ov := sky_dome.photo_placement_overlay
	ov.set_pose(ov.center_ra_deg, ov.center_dec_deg, -1.0, AstroMath.wrap_deg_360(ov.pa_deg + delta_pa_deg))
	planner_ui.sync_astap_placement_state(ov.get_hint_dict())


func _on_astap_placement_solve_requested(astap_path: String) -> void:
	if sky_dome == null or not sky_dome.photo_placement_overlay.active:
		return
	var hint := sky_dome.photo_placement_overlay.get_hint_dict()
	var img_p := str(hint.get("image_path", ""))
	if img_p == "":
		return
	_on_astap_import_requested(
		img_p,
		float(hint.get("fov_y_deg", 0.0)),
		astap_path,
		{
			"search_mode": "region",
			"hint_ra_deg": float(hint["ra_deg"]),
			"hint_dec_deg": float(hint["dec_deg"]),
			"hint_radius_deg": float(hint.get("search_radius_deg", 25.0)),
			"from_placement": true,
		}
	)


func _exit_photo_placement_mode() -> void:
	if xr_rig != null:
		xr_rig.photo_placement_mode = false
	if sky_dome != null and sky_dome.photo_placement_overlay != null:
		sky_dome.photo_placement_overlay.end_placement()
	if planner_ui != null:
		planner_ui.sync_astap_placement_state({ "active": false })


func _on_astap_import_requested(image_path: String, fov_hint_deg: float, astap_path: String, search_opts: Dictionary = {}) -> void:
	if _astap_solving:
		planner_ui.set_status("ASTAP is already solving %s — click Cancel first." % _astap_solve_file)
		return
	_astap_solving = true
	_astap_solve_file = image_path.get_file()
	_astap_solve_start_ms = Time.get_ticks_msec()
	_astap_timer_accum = 0.0
	_astap_cancel_state = { "cancelled": false, "pid": -1 }

	var start_msg := "⏳ ASTAP plate-solving %s (starting)..." % _astap_solve_file
	planner_ui.clear_astap_log("Starting ASTAP solve on: " + image_path)
	planner_ui.set_astap_solving_state(true, start_msg, Color(1.0, 0.86, 0.34), image_path)
	planner_ui.set_status(start_msg)

	var opt_fov_y := optics.fov_y_deg()
	var sens_h := optics.sensor_height_mm
	var cancel_ref := _astap_cancel_state
	var opts := {
		"optics_fov_y_deg": opt_fov_y,
		"sensor_height_mm": sens_h,
		"cancel_state": cancel_ref,
		"log_cb": func(line: String): call_deferred("_on_astap_log_line", line),
	}

	# Translate UI Search Region selection or Guided Placement pose into AstapSolver options
	var search_radius := 180.0
	if str(search_opts.get("search_mode", "")) == "region" and search_opts.has("hint_ra_deg"):
		opts["search_mode"] = "region"
		opts["hint_ra_deg"] = float(search_opts["hint_ra_deg"])
		opts["hint_dec_deg"] = float(search_opts["hint_dec_deg"])
		search_radius = float(search_opts.get("hint_radius_deg", 25.0))
		opts["hint_radius_deg"] = search_radius
	else:
		var reg_choice := str(search_opts.get("region_choice", "all_sky"))
		match reg_choice:
			"view":
				var vrd := _get_current_view_center_radec()
				opts["search_mode"] = "region"
				opts["hint_ra_deg"] = vrd.x
				opts["hint_dec_deg"] = vrd.y
				search_radius = 35.0
				opts["hint_radius_deg"] = search_radius
			"target":
				var tra := float(active_plan.get("center_ra_deg", mosaic_params.get("center_ra_deg", 0.0)))
				var tdec := float(active_plan.get("center_dec_deg", mosaic_params.get("center_dec_deg", 0.0)))
				opts["search_mode"] = "region"
				opts["hint_ra_deg"] = tra
				opts["hint_dec_deg"] = tdec
				search_radius = 25.0
				opts["hint_radius_deg"] = search_radius
			"north":
				opts["search_mode"] = "north"
				search_radius = 95.0
			"south":
				opts["search_mode"] = "south"
				search_radius = 95.0
			_:
				opts["search_mode"] = "all_sky"
				search_radius = 180.0

	if _astap_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_astap_task_id)
		_astap_task_id = -1
	_astap_task_id = WorkerThreadPool.add_task(func():
		var wcs := AstapSolver.solve_image_sync(image_path, fov_hint_deg, astap_path, search_radius, opts)
		call_deferred("_on_astap_solve_complete", image_path, wcs)
	)


func _on_astap_log_line(line: String) -> void:
	if planner_ui != null:
		planner_ui.append_astap_log(line)


func _on_astap_cancel_requested() -> void:
	if not _astap_solving:
		return
	_astap_cancel_state["cancelled"] = true
	var pid: int = int(_astap_cancel_state.get("pid", -1))
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
	if planner_ui != null:
		planner_ui.append_astap_log("Cancel requested — terminating ASTAP process...")
		planner_ui.set_astap_solving_state(false, "Cancelled ASTAP solve of %s." % _astap_solve_file, Color(1.0, 0.68, 0.35))
		planner_ui.set_status("Cancelled ASTAP solve.")
	_astap_solving = false


func _on_astap_solve_complete(image_path: String, wcs: Dictionary) -> void:
	if _astap_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_astap_task_id)
		_astap_task_id = -1
	_astap_solving = false
	if bool(wcs.get("cancelled", false)):
		planner_ui.set_astap_solving_state(false, "ASTAP solve cancelled.", Color(1.0, 0.68, 0.35), image_path)
		planner_ui.set_status("ASTAP solve cancelled.")
		return
	if not bool(wcs.get("ok", false)):
		var err_txt := str(wcs.get("error", "Unknown error"))
		planner_ui.set_astap_solving_state(false, "✕ Solve Failed: " + err_txt, Color(1.0, 0.45, 0.45), image_path)
		planner_ui.set_status("ASTAP solve failed: " + err_txt)
		return
	# Plate solve succeeded — dismiss any temporary placement overlay before baking the exact HEALPix tiles!
	if sky_dome != null and sky_dome.photo_placement_overlay.active:
		_exit_photo_placement_mode()
	var solved_msg := "✓ Solved %s (RA %s, Dec %s, %.2f\"/px). Baking HEALPix equal-area tiles..." % [
		image_path.get_file(),
		AstroMath.format_ra_hms(float(wcs["crval1"])),
		AstroMath.format_dec_dms(float(wcs["crval2"])),
		float(wcs["pixel_scale_arcsec"]),
	]
	planner_ui.set_astap_solving_state(false, solved_msg, Color(0.42, 0.96, 0.65), image_path)
	planner_ui.set_status(solved_msg)
	sky_dome.user_skymap_layer.import_solved_photo(image_path, wcs)


func _on_skymap_import_finished(ok: bool, summary: String) -> void:
	planner_ui.set_status(summary)
	planner_ui.set_astap_solving_state(
		false,
		("✓ " if ok else "✕ ") + summary,
		Color(0.42, 0.96, 0.65) if ok else Color(1.0, 0.45, 0.45)
	)
	planner_ui.append_astap_log(summary)
	var photos := sky_dome.user_skymap_layer.get_imported_photos()
	planner_ui.sync_skymap_photos(photos, sky_dome.user_skymap_layer.get_tile_count(), AstapSolver.find_astap_executable())
	if ok and photos.size() > 0:
		var last_p: Dictionary = photos[photos.size() - 1]
		_slew_sky_to_radec(float(last_p["ra_deg"]), float(last_p["dec_deg"]), false)


func _on_horizon_settings_changed(s: Dictionary) -> void:
	var time_changed := false
	if s.has("reset_now") and bool(s["reset_now"]):
		_sim_unix_time = float(Time.get_unix_time_from_system())
		time_changed = true
	elif s.has("time_delta_sec"):
		_sim_unix_time += float(s["time_delta_sec"])
		time_changed = true
	if s.has("local_horizon_mode"):
		_local_horizon_mode = bool(s["local_horizon_mode"])
		horizon_overlay.visible = _local_horizon_mode
		xr_rig.allow_free_sky_rotation = not _local_horizon_mode
	if s.has("observer_lat_deg"):
		_observer_lat_deg = float(s["observer_lat_deg"])
		if earth_globe != null:
			earth_globe.set_active_location(_observer_lat_deg, _observer_lon_deg, false)
	if s.has("observer_lon_deg"):
		_observer_lon_deg = float(s["observer_lon_deg"])
		if earth_globe != null:
			earth_globe.set_active_location(_observer_lat_deg, _observer_lon_deg, false)
	if s.has("local_min_alt_deg"):
		_local_min_alt_deg = float(s["local_min_alt_deg"])
	if s.has("play_time"):
		_play_time = bool(s["play_time"])

	if time_changed and earth_globe != null:
		earth_globe.set_unix_time(_sim_unix_time)
	if _local_horizon_mode:
		_apply_local_horizon_orientation()
	if int(mosaic_params.get("sizing_mode", 0)) == MosaicSolver.SizingMode.HEMISPHERE_LOCAL:
		_recompute_active_mosaic()
	_update_horizon_readout(time_changed)


func _on_datetime_set_requested(unix_time: float) -> void:
	## Arbitrary UTC date & time picked from the Horizon calendar:
	## switches sky dome & local horizon to exact sidereal alignment and updates Earth/Moon lighting!
	_sim_unix_time = unix_time
	_play_time = false
	if not _local_horizon_mode:
		_local_horizon_mode = true
		horizon_overlay.visible = true
		xr_rig.allow_free_sky_rotation = false
		planner_ui.set_horizon_mode_visual(true)
	_apply_local_horizon_orientation()
	if earth_globe != null:
		earth_globe.set_unix_time(_sim_unix_time)
	if int(mosaic_params.get("sizing_mode", 0)) == MosaicSolver.SizingMode.HEMISPHERE_LOCAL:
		_recompute_active_mosaic()
	_update_horizon_readout(false)
	var dt := Time.get_datetime_dict_from_unix_time(int(_sim_unix_time))
	planner_ui.set_status("Sky, Horizon & Earth/Moon set to %04d-%02d-%02d %02d:%02d UTC." % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"]
	])


func _on_location_action_requested(action: String, loc_id: String, loc_name: String, lat_deg: float, lon_deg: float) -> void:
	match action:
		"select":
			var loc := location_manager.get_location_by_id(loc_id)
			if not loc.is_empty():
				location_manager.active_location_id = loc_id
				location_manager.save_locations()
				_apply_observer_coordinates(float(loc["lat_deg"]), float(loc["lon_deg"]), true)
				planner_ui.sync_locations(location_manager.locations, location_manager.active_location_id, _observer_lat_deg, _observer_lon_deg)
				planner_ui.set_status("Observation location set to %s (%.2f°, %.2f°)." % [str(loc["name"]), _observer_lat_deg, _observer_lon_deg])
		"save_new":
			var added := location_manager.add_location(loc_name, lat_deg, lon_deg, "Custom")
			_apply_observer_coordinates(float(added["lat_deg"]), float(added["lon_deg"]), false)
			earth_globe.set_saved_locations(location_manager.locations)
			planner_ui.sync_locations(location_manager.locations, location_manager.active_location_id, _observer_lat_deg, _observer_lon_deg)
			planner_ui.set_status("Saved new location '%s' (%.2f°, %.2f°)." % [str(added["name"]), _observer_lat_deg, _observer_lon_deg])
		"update":
			if location_manager.update_location(loc_id, loc_name, lat_deg, lon_deg):
				_apply_observer_coordinates(lat_deg, lon_deg, false)
				earth_globe.set_saved_locations(location_manager.locations)
				planner_ui.sync_locations(location_manager.locations, location_manager.active_location_id, _observer_lat_deg, _observer_lon_deg)
				planner_ui.set_status("Updated location '%s' (%.2f°, %.2f°)." % [loc_name, _observer_lat_deg, _observer_lon_deg])
		"remove":
			if location_manager.remove_location(loc_id):
				var nxt := location_manager.get_location_by_id(location_manager.active_location_id)
				if not nxt.is_empty():
					_apply_observer_coordinates(float(nxt["lat_deg"]), float(nxt["lon_deg"]), false)
				earth_globe.set_saved_locations(location_manager.locations)
				planner_ui.sync_locations(location_manager.locations, location_manager.active_location_id, _observer_lat_deg, _observer_lon_deg)
				planner_ui.set_status("Removed selected observation location.")


func _on_earth_globe_toggled(show_on: bool) -> void:
	earth_globe.set_saved_locations(location_manager.locations)
	earth_globe.set_active_location(_observer_lat_deg, _observer_lon_deg, false)
	earth_globe.set_unix_time(_sim_unix_time)
	earth_globe.set_globe_visible(show_on, xr_rig.get_active_camera(), xr_rig.xr_active)
	if show_on:
		planner_ui.set_status("Earth & Moon Globe open: point at Earth for Site Info Cards & click to select (Grip/Stick or Right-Drag to spin).")
	else:
		planner_ui.set_status("Descending to observation site (%.2f°, %.2f°) — adjust Ground Transparency in Horizon menu." % [
			_observer_lat_deg, _observer_lon_deg
		])


func _on_earth_ground_mode_changed(ground_active: bool) -> void:
	if horizon_overlay != null:
		horizon_overlay.set_earth_ground_active(ground_active)
	if ground_active:
		# Align the sky dome & local horizon with the actual observation site below our feet!
		if not _local_horizon_mode:
			_local_horizon_mode = true
			if horizon_overlay != null:
				horizon_overlay.visible = true
			if xr_rig != null:
				xr_rig.allow_free_sky_rotation = false
			if planner_ui != null:
				planner_ui.set_horizon_mode_visual(true)
		_apply_local_horizon_orientation()
		if int(mosaic_params.get("sizing_mode", 0)) == MosaicSolver.SizingMode.HEMISPHERE_LOCAL:
			_recompute_active_mosaic()
		_update_horizon_readout()


func _on_ground_transparency_changed(transparency: float) -> void:
	if earth_globe != null:
		earth_globe.set_ground_transparency(transparency)
	if planner_ui != null:
		planner_ui.set_status("Observation Ground transparency: %d%%." % int(round(clampf(transparency, 0.0, 1.0) * 100.0)))


func _on_earth_globe_location_picked(lat_deg: float, lon_deg: float, nearest_site: Dictionary) -> void:
	_apply_observer_coordinates(lat_deg, lon_deg, false)
	var suggested_name := ""
	if not nearest_site.is_empty():
		suggested_name = str(nearest_site["name"])
		location_manager.active_location_id = str(nearest_site["id"])
	else:
		suggested_name = "Picked (%.2f°, %.2f°)" % [lat_deg, lon_deg]
	planner_ui.sync_locations(location_manager.locations, location_manager.active_location_id, _observer_lat_deg, _observer_lon_deg, suggested_name)
	var ns := "N" if lat_deg >= 0.0 else "S"
	var ew := "E" if lon_deg >= 0.0 else "W"
	planner_ui.set_status("Picked on Earth Globe: %.2f° %s, %.2f° %s%s" % [
		absf(lat_deg), ns, absf(lon_deg), ew,
		(" (near " + str(nearest_site["name"]) + ")") if not nearest_site.is_empty() else "",
	])


func _apply_observer_coordinates(lat_deg: float, lon_deg: float, spin_globe: bool) -> void:
	_observer_lat_deg = clampf(lat_deg, -90.0, 90.0)
	_observer_lon_deg = clampf(lon_deg, -180.0, 180.0)
	if earth_globe != null:
		earth_globe.set_active_location(_observer_lat_deg, _observer_lon_deg, spin_globe)
	if _local_horizon_mode:
		_apply_local_horizon_orientation()
	if int(mosaic_params.get("sizing_mode", 0)) == MosaicSolver.SizingMode.HEMISPHERE_LOCAL:
		_recompute_active_mosaic()
	_update_horizon_readout()


func _apply_local_horizon_orientation() -> void:
	_slew_active = false
	sky_dome.quaternion = AstroMath.sky_dome_basis_for_local_horizon(_observer_lat_deg, _observer_lon_deg, _sim_unix_time).get_rotation_quaternion()


func _update_horizon_readout(sync_calendar: bool = false) -> void:
	var panels: Array = active_plan.get("panels", [])
	var above_cnt := 0
	var min_alt := 90.0
	var max_alt := -90.0
	var min_airmass := INF
	for p in panels:
		if not bool(p.get("enabled", true)):
			continue
		var aa := AstroMath.equatorial_to_altaz(float(p["ra_deg"]), float(p["dec_deg"]), _observer_lat_deg, _observer_lon_deg, _sim_unix_time)
		min_alt = minf(min_alt, aa.x)
		max_alt = maxf(max_alt, aa.x)
		if aa.x >= _local_min_alt_deg:
			above_cnt += 1
		if aa.x > 0.0:
			min_airmass = minf(min_airmass, AstroMath.airmass_from_alt(aa.x))

	var am_str := ("%.2f" % min_airmass) if is_finite(min_airmass) else "Below Horizon"
	var rep := "Mosaic Visibility: %d/%d panels >= %.0f° alt  |  Alt range: %.1f°..%.1f°  |  Best Airmass: %s" % [
		above_cnt, panels.size(), _local_min_alt_deg, min_alt, max_alt, am_str,
	]
	planner_ui.sync_horizon_readout(_sim_unix_time, _observer_lat_deg, _observer_lon_deg, rep, sync_calendar)


func _on_passthrough_changed(enabled: bool, opacity: float) -> void:
	var ok := xr_rig.set_passthrough(enabled, opacity)
	var hw_opacity := xr_rig.has_meta_fb_passthrough()
	sky_dome.set_passthrough_mode(enabled, opacity, hw_opacity)
	horizon_overlay.set_passthrough_mode(enabled)
	if _world_env != null and _world_env.environment != null:
		# Disable HDR bloom during Quest 3 AR Passthrough so alpha transparency remains crisp!
		var want_bloom := true
		if settings_manager != null:
			want_bloom = bool((settings_manager.data.get("appearance", {}) as Dictionary).get("hdr_bloom_enabled", true))
		_world_env.environment.glow_enabled = (not enabled) and want_bloom
		if enabled:
			RenderingServer.set_default_clear_color(Color(0.0, 0.0, 0.0, 0.0))
			_world_env.environment.background_mode = Environment.BG_CLEAR_COLOR
		else:
			var space_bg := Color(0.012, 0.018, 0.036, 1.0)
			RenderingServer.set_default_clear_color(space_bg)
			_world_env.environment.background_mode = Environment.BG_COLOR
			_world_env.environment.background_color = space_bg
	var pct := int(round(clampf(opacity, 0.0, 1.0) * 100.0))
	if not enabled:
		planner_ui.set_status("Map Passthrough OFF (opaque night sky).")
	elif hw_opacity:
		planner_ui.set_status("Map Passthrough ON — Quest 3 hardware opacity: %d%%." % pct)
	elif not xr_rig.xr_active:
		planner_ui.set_status("Map Passthrough preview: %d%% (full AR camera activates in Quest 3 VR)." % pct)
	elif not ok:
		planner_ui.set_status("OpenXR passthrough unavailable; check Meta Horizon Link Beta -> Passthrough over Link.")
	else:
		planner_ui.set_status("Map Passthrough ON — alpha-blend opacity: %d%%." % pct)


func _on_loupe_settings_changed(enabled: bool, zoom: float, aim_mode: int) -> void:
	_loupe_enabled = enabled
	_loupe_aim_mode = aim_mode
	framing_loupe.set_zoom(zoom)
	framing_loupe.set_active(enabled)
	framing_loupe.visible = false # Mounted inside Main UI rightmost 2x-wide square column


func _on_loupe_zoom_delta(delta_z: float) -> void:
	framing_loupe.set_zoom(framing_loupe.zoom_factor + delta_z)
	planner_ui.sync_loupe_zoom(framing_loupe.zoom_factor)


func _on_loupe_pan_requested(norm_drag: Vector2) -> void:
	## Fine-tunes the mosaic grid position (or selected panel override when Aim Mode == Selected Panel)
	## by dragging the skymap directly inside the Framing Loupe viewport!
	if framing_loupe == null or sky_dome == null:
		return

	if _loupe_aim_mode == 1 and selected_panel_id != "":
		for p in active_plan.get("panels", []):
			if str(p["id"]) == selected_panel_id:
				var w_cur := sky_dome.j2000_vec_to_world_dir(AstroMath.ra_dec_to_vec(float(p["ra_deg"]), float(p["dec_deg"])))
				var w_new := framing_loupe.drag_delta_to_world_dir(w_cur, norm_drag)
				var rd_new := AstroMath.vec_to_ra_dec(sky_dome.world_dir_to_j2000_vec(w_new))
				var overrides: Dictionary = mosaic_params.get("panel_overrides", {})
				overrides[selected_panel_id] = {
					"ra_deg": rd_new.x,
					"dec_deg": rd_new.y,
					"pa_deg": float(p.get("pa_deg", 0.0)),
					"enabled": bool(p.get("enabled", true)),
				}
				mosaic_params["panel_overrides"] = overrides
				_recompute_active_mosaic()
				_update_loupe_aim()
				planner_ui.set_status(I18n.tf("loupe.dragging_panel_status", [
					selected_panel_id,
					AstroMath.format_ra_hms(rd_new.x),
					AstroMath.format_dec_dms(rd_new.y),
				]))
				return

	# Default: reposition the entire active mosaic grid smoothly with sub-arcminute precision
	var cra := float(mosaic_params.get("center_ra_deg", active_plan.get("center_ra_deg", 0.0)))
	var cdec := float(mosaic_params.get("center_dec_deg", active_plan.get("center_dec_deg", 0.0)))
	var w_cur_c := sky_dome.j2000_vec_to_world_dir(AstroMath.ra_dec_to_vec(cra, cdec))
	var w_new_c := framing_loupe.drag_delta_to_world_dir(w_cur_c, norm_drag)
	var rd_new_c := AstroMath.vec_to_ra_dec(sky_dome.world_dir_to_j2000_vec(w_new_c))
	mosaic_params["center_ra_deg"] = rd_new_c.x
	mosaic_params["center_dec_deg"] = rd_new_c.y
	_recompute_active_mosaic()
	_update_loupe_aim()
	planner_ui.set_status(I18n.tf("loupe.dragging_status", [
		AstroMath.format_ra_hms(rd_new_c.x),
		AstroMath.format_dec_dms(rd_new_c.y),
	]))


func _on_loupe_pa_nudge_requested(delta_pa_deg: float) -> void:
	if _loupe_aim_mode == 1 and selected_panel_id != "":
		for p in active_plan.get("panels", []):
			if str(p["id"]) == selected_panel_id:
				var new_pa := fposmod(float(p.get("pa_deg", 0.0)) + delta_pa_deg, 360.0)
				var overrides: Dictionary = mosaic_params.get("panel_overrides", {})
				overrides[selected_panel_id] = {
					"ra_deg": float(p["ra_deg"]),
					"dec_deg": float(p["dec_deg"]),
					"pa_deg": new_pa,
					"enabled": bool(p.get("enabled", true)),
				}
				mosaic_params["panel_overrides"] = overrides
				_recompute_active_mosaic()
				return
	mosaic_params["pa_deg"] = fposmod(float(mosaic_params.get("pa_deg", 0.0)) + delta_pa_deg, 360.0)
	_recompute_active_mosaic()


func _on_settings_patch_requested(patch: Dictionary) -> void:
	if settings_manager == null:
		return
	settings_manager.apply_patch(patch)
	_apply_all_settings()
	if planner_ui != null:
		planner_ui.set_status(I18n.tf("settings.saved_status", [I18n.get_language().to_upper()]))


func _on_reset_settings_defaults() -> void:
	if settings_manager == null:
		return
	settings_manager.reset_to_defaults()
	_apply_all_settings()
	if planner_ui != null:
		planner_ui.set_status(I18n.t("settings.reset_defaults"))


func _apply_all_settings() -> void:
	if settings_manager == null:
		return
	var cfg: Dictionary = settings_manager.data
	var pal: Dictionary = settings_manager.get_scheme_palette()
	I18n.set_language(str(cfg.get("language", "en")))

	# 1. Audio
	if audio_manager != null:
		audio_manager.apply_audio_settings(cfg.get("audio", {}))

	# 2. Appearance -> HDR bloom (respecting Quest 3 Passthrough guard)
	var ap: Dictionary = cfg.get("appearance", {})
	var want_bloom := bool(ap.get("hdr_bloom_enabled", true))
	if _world_env != null and _world_env.environment != null:
		_world_env.environment.glow_enabled = want_bloom and not (xr_rig != null and xr_rig.passthrough_enabled)

	# 3. Display Objects
	var dsp: Dictionary = cfg.get("display", {})
	if not dsp.is_empty():
		_on_display_settings_changed(dsp, false)

	# 4. Optional Modules (Earth/Moon Globe, Live Weather/Aurora feeds)
	var mods: Dictionary = cfg.get("modules", {})
	if not bool(mods.get("earth_moon_globe", true)) and earth_globe != null and earth_globe.visible:
		earth_globe.hide_completely()
	var live_on := bool(mods.get("live_weather_aurora", true)) and bool((cfg.get("integrations", {}) as Dictionary).get("live_feeds_enabled", true))
	if earth_globe != null and not live_on:
		earth_globe.set_layer_options({ "clouds": false })

	# 5. Spatial UI (Desktop + 3D VR orbs & columns)
	if planner_ui != null:
		planner_ui.apply_settings_visuals(cfg, pal)
	if vr_ui_panel != null:
		vr_ui_panel.apply_theme_palette(pal)
		vr_ui_panel.apply_localization()
		vr_ui_panel.set_enabled_modules(mods)
	if _desktop_toggle_btn != null and planner_ui != null:
		_desktop_toggle_btn.text = I18n.t("desktop.hide_panel") if planner_ui.visible else I18n.t("desktop.show_panel")


func _on_test_third_party_connections() -> void:
	if settings_manager == null or planner_ui == null or planner_ui.settings_panel == null:
		return
	var in_cfg: Dictionary = settings_manager.data.get("integrations", {})
	var parts: Array[String] = []

	var astap_p := str(in_cfg.get("astap_path", "")).strip_edges()
	if astap_p == "":
		astap_p = AstapSolver.find_astap_executable()
	if astap_p != "" and FileAccess.file_exists(astap_p):
		parts.append("ASTAP: OK (%s)" % astap_p.get_file())
	else:
		parts.append("ASTAP: Not found")

	if bool(in_cfg.get("nina_api_enabled", false)):
		var has_tok := str(in_cfg.get("nina_api_token", "")).strip_edges() != ""
		parts.append("N.I.N.A.: %s%s" % [str(in_cfg.get("nina_api_url", "")), " (auth token set)" if has_tok else ""])
	else:
		parts.append("N.I.N.A.: Off")

	parts.append("Live Weather/Aurora: %s" % ("Enabled" if bool(in_cfg.get("live_feeds_enabled", true)) else "Offline"))

	if bool(in_cfg.get("astrometry_enabled", false)):
		var has_k := str(in_cfg.get("astrometry_api_key", "")).strip_edges() != ""
		parts.append("Astrometry.net: %s" % ("API key set" if has_k else "Key missing"))

	if bool(in_cfg.get("simbad_enabled", false)):
		parts.append("SIMBAD/CDS: Ready")

	if bool(in_cfg.get("google_drive_enabled", false)):
		var gacc := str(in_cfg.get("google_drive_account", "")).strip_edges()
		var gacc_tag := (gacc + " / ") if gacc != "" else ""
		parts.append("Google Drive: %s'%s'" % [gacc_tag, str(in_cfg.get("google_drive_folder", ""))])

	var summary := "  |  ".join(parts)
	planner_ui.settings_panel.set_connection_status(summary)
	planner_ui.set_status(summary)


func _on_toggle_loupe() -> void:
	if _profile_gate_open:
		return
	if planner_ui != null:
		planner_ui.toggle_component("loupe")


func _on_toggle_vr_ui() -> void:
	if _profile_gate_open:
		return
	if vr_ui_panel != null:
		vr_ui_panel.visible = not vr_ui_panel.visible


func _update_loupe_aim() -> void:
	var target_dir := Vector3(0.0, 0.0, -1.0)
	var lbl := ""
	if _loupe_aim_mode == 2:
		target_dir = _last_aim_world_dir
		var rd := AstroMath.vec_to_ra_dec(sky_dome.world_dir_to_j2000_vec(target_dir))
		lbl = "Aim %s %s" % [AstroMath.format_ra_hms(rd.x), AstroMath.format_dec_dms(rd.y)]
	elif _loupe_aim_mode == 1 and selected_panel_id != "":
		for p in active_plan.get("panels", []):
			if str(p["id"]) == selected_panel_id:
				target_dir = sky_dome.j2000_vec_to_world_dir(AstroMath.ra_dec_to_vec(float(p["ra_deg"]), float(p["dec_deg"])))
				lbl = "%s (%s)" % [selected_panel_id, str(p["ra_hms"])]
				break
	else:
		var cra := float(active_plan.get("center_ra_deg", 0.0))
		var cdec := float(active_plan.get("center_dec_deg", 0.0))
		target_dir = sky_dome.j2000_vec_to_world_dir(AstroMath.ra_dec_to_vec(cra, cdec))
		lbl = str(active_plan.get("name", "Mosaic"))

	framing_loupe.aim_at_world_direction(target_dir, lbl, Vector3.UP, sky_dome.global_position, _globe_mode)


func _on_display_settings_changed(s: Dictionary, persist_to_settings: bool = true) -> void:
	if persist_to_settings and settings_manager != null:
		settings_manager.apply_patch({ "display": s })
		if planner_ui != null and planner_ui.settings_panel != null:
			planner_ui.settings_panel.sync_from_settings(settings_manager.data)
	if s.has("globe_mode"):
		_globe_mode = bool(s["globe_mode"])
		if _globe_mode:
			var cam := xr_rig.get_active_camera()
			var fwd := -cam.global_transform.basis.z
			fwd.y = 0.0
			fwd = fwd.normalized() if fwd.length_squared() > 1e-4 else Vector3(0.0, 0.0, -1.0)
			sky_dome.scale = Vector3.ONE * 0.0052
			sky_dome.position = cam.global_position + fwd * 1.15 + Vector3(0.0, -0.05, 0.0)
		else:
			sky_dome.scale = Vector3.ONE
			sky_dome.position = Vector3.ZERO
	if s.has("star_mag_limit"):
		sky_dome.set_star_mag_limit(float(s["star_mag_limit"]))
	if s.has("show_constellations"):
		sky_dome.set_show_constellations(bool(s["show_constellations"]))
	if s.has("show_eq_grid"):
		sky_dome.set_show_eq_grid(bool(s["show_eq_grid"]))
	if s.has("show_dsos"):
		sky_dome.set_show_dsos(bool(s["show_dsos"]))
	if s.has("show_dso_labels"):
		sky_dome.set_show_dso_labels(bool(s["show_dso_labels"]))
	if s.has("show_panel_coords"):
		_show_panel_coords = bool(s["show_panel_coords"])
		sky_dome.mosaic_renderer.render_active_plan(active_plan, selected_panel_id, _show_panel_coords)
		sky_dome.mosaic_renderer.render_saved_layers(saved_layers, _show_panel_coords)


func _slew_sky_to_radec(ra_deg: float, dec_deg: float, instant: bool = false) -> void:
	var target_j := AstroMath.ra_dec_to_vec(ra_deg, dec_deg)
	if _local_horizon_mode:
		# In Local Horizon mode stars stay anchored to real horizon; turn Desktop camera toward target
		var world_dir := sky_dome.j2000_vec_to_world_dir(target_j)
		if not xr_rig.xr_active:
			xr_rig.set_desktop_look_direction(world_dir)
		return

	# Rotate the seated CelestialDome so target_j lands cleanly ahead (-Z, +8° elevation) with North Up
	var desired_dir := Vector3(0.0, sin(deg_to_rad(8.0)), -cos(deg_to_rad(8.0))).normalized()
	var b_src := AstroMath.local_sky_basis(ra_deg, dec_deg, 0.0)
	var src_basis := Basis(b_src["right"], b_src["north"], -b_src["forward"]).orthonormalized()

	var dst_right := Vector3.UP.cross(-desired_dir).normalized()
	var dst_up := (-desired_dir).cross(dst_right).normalized()
	var dst_basis := Basis(dst_right, dst_up, -desired_dir).orthonormalized()

	var target_basis := (dst_basis * src_basis.transposed()).orthonormalized()
	_slew_target_quat = target_basis.get_rotation_quaternion().normalized()
	if instant:
		sky_dome.quaternion = _slew_target_quat
		_slew_active = false
	else:
		_slew_active = true
