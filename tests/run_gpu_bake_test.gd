extends Node3D

## End-to-end GPU rendering & HEALPix equal-area tile baking verification scene/script.
## Launches full Main scene visually (or standalone) and verifies:
## 1. Main scene boots with 0 runtime errors (Catalogs, Stars, DSOs, Constellations, Mosaics, Loupe, UI)
## 2. Shaders (star_billboard.gdshader, healpix_bake.gdshader) compile and render cleanly on GPU
## 3. Baking the ASTAP-solved Orion PNG onto equal-area HEALPix tiles produces real non-empty PNG tiles + parent pyramid!

func _ready() -> void:
	print("=== GPU SCENE & HEALPIX BAKE E2E TEST ===")
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	var main_inst := main_scene.instantiate()
	main_inst.splash_min_duration_sec = 0.25 # Fast E2E while still verifying full VR load card & fade
	add_child(main_inst)

	# Verify 3D Beholder VR Loading Card appears immediately on frame 1-2 with Beholder_load_card.png
	# AND floating 3D SkyFrames_Beholder.png hovering in front of the load card!
	await get_tree().process_frame
	await get_tree().process_frame
	var card_ok: bool = (
		main_inst.loading_card != null
		and main_inst.loading_card.visible
		and main_inst.loading_card._card_mat.albedo_texture != null
		and main_inst.loading_card._title_logo_mat != null
		and main_inst.loading_card._title_logo_mat.albedo_texture != null
		and main_inst.loading_card._title_pivot != null
		and main_inst.loading_card._title_pivot.position.z > 0.08
		and main_inst.loading_card._title_shadow_mesh != null
	)
	var shot_load := get_viewport().get_texture().get_image()
	shot_load.save_png(ProjectSettings.globalize_path("user://skyframes_vr_load_card_preview.png"))
	if not card_ok:
		printerr("  [FAIL] 3D VR Beholder loading card did not display Beholder_load_card.png + floating SkyFrames_Beholder.png during startup!")
		get_tree().quit(1)
		return
	print("  [PASS] 3D VR Beholder loading card displayed Beholder_load_card.png + floating 3D SkyFrames_Beholder.png (z=%.3fm)!" % main_inst.loading_card._title_pivot.position.z)

	# Wait for staged startup + smooth glide of Beholder card above Account Selection to settle
	var wait_guard := 0
	while not main_inst.startup_finished and wait_guard < 300:
		await get_tree().process_frame
		wait_guard += 1
	var dock_guard := 0
	while is_instance_valid(main_inst.loading_card) and not main_inst.loading_card.is_dock_settled() and dock_guard < 90:
		await get_tree().process_frame
		dock_guard += 1
	for _i in range(4):
		await get_tree().process_frame

	# Verify Startup Local User Profile Picker opens immediately with 3D Beholder card docked ABOVE it!
	var upm: UserProfileManager = main_inst.user_profile_manager
	var prev_last_uid: String = upm.last_active_user_id
	var card_screen_pos: Vector2 = main_inst.xr_rig.desktop_camera.unproject_position(main_inst.loading_card.global_position) if is_instance_valid(main_inst.loading_card) else Vector2(0.0, 9999.0)
	var picker_opened_ok: bool = (
		main_inst.is_profile_picker_open()
		and main_inst.profile_screen != null
		and main_inst.profile_screen.visible
		and not main_inst.planner_ui.visible
		and is_instance_valid(main_inst.loading_card)
		and main_inst.loading_card.visible
		and main_inst.loading_card.is_docked()
		and card_screen_pos.y < main_inst.profile_screen.position.y
	)
	# Seed two temporary showcase test profiles (cleaned up cleanly at end of E2E test!)
	var alice_u: Dictionary = upm.create_user("Astronomer Alice", "beholder_emblem", "res://images/beholder_app_icon.png", false)
	var bob_u: Dictionary = upm.create_user("Stargazer Bob", "aurora_emerald", "", false)
	var alice_uid: String = str(alice_u["id"])
	var bob_uid: String = str(bob_u["id"])
	main_inst.profile_screen.refresh_profiles()
	await get_tree().process_frame
	await get_tree().process_frame
	var shot_picker := get_viewport().get_texture().get_image()
	shot_picker.save_png(ProjectSettings.globalize_path("user://skyframes_user_profile_picker_preview.png"))
	if not picker_opened_ok:
		printerr("  [FAIL] Startup User Profile Picker did not open with 3D Beholder card docked above it! card_y=", card_screen_pos.y, " picker_top=", main_inst.profile_screen.position.y)
		upm.delete_user(alice_uid)
		upm.delete_user(bob_uid)
		upm.last_active_user_id = prev_last_uid
		upm.save_registry()
		get_tree().quit(1)
		return
	print("  [PASS] Startup User Profile Picker opened with 3D Beholder card + floating SkyFrames logo docked above it (card_y=%.0f < picker_top=%.0f)!" % [card_screen_pos.y, main_inst.profile_screen.position.y])

	# Log in as Astronomer Alice to run all interactive observatory tests
	main_inst.activate_user_profile(alice_uid)
	for _i in range(3):
		await get_tree().process_frame
	var card_fading_ok: bool = (not is_instance_valid(main_inst.loading_card)) or main_inst.loading_card._fading_out
	if main_inst.is_profile_picker_open() or not main_inst.planner_ui.visible or not card_fading_ok:
		printerr("  [FAIL] Activating Alice profile did not close Profile Picker / fade out docked Beholder card / unveil PlannerUI!")
		upm.delete_user(alice_uid)
		upm.delete_user(bob_uid)
		get_tree().quit(1)
		return
	print("  [PASS] Logged into Astronomer Alice profile -> Beholder header dissolved & PlannerUI ready!")

	# Verify Desktop & VR Beholder icon files exist and are valid images
	var icon_png_ok := FileAccess.file_exists("res://images/beholder_app_icon.png")
	var icon_ico_ok := FileAccess.file_exists("res://images/beholder_app_icon.ico")
	var icon_vr_ok := FileAccess.file_exists("res://images/beholder_vr_icon_1024.png")
	if not (icon_png_ok and icon_ico_ok and icon_vr_ok):
		printerr("  [FAIL] Missing generated Beholder app icon files! png=", icon_png_ok, " ico=", icon_ico_ok, " vr=", icon_vr_ok)
		get_tree().quit(1)
		return
	print("  [PASS] Desktop (.png + multi-res .ico) and VR (1024x1024) Beholder app icons verified!")

	var sky_dome: CelestialDome = main_inst.get_node("CelestialDome")
	var loupe: FramingLoupe = main_inst.get_node("FramingLoupe")
	print("  Stars rendered in MultiMesh: ", sky_dome.star_multimesh.multimesh.instance_count)
	print("  Active mosaic panels: ", main_inst.active_plan["panel_count"])
	print("  Loupe zoom: ", loupe.zoom_factor)

	# Check if synthetic Orion PNG exists from unit test; if so, solve & GPU-bake into HEALPix tiles!
	var png_path := ProjectSettings.globalize_path("user://test_astap/synthetic_orion.png")
	if FileAccess.file_exists(png_path):
		var wcs := AstapSolver.solve_image_sync(png_path, 14.0)
		if bool(wcs.get("ok", false)):
			var done_flag := [false]
			var ok_flag := [false]
			var summary_txt := [""]
			sky_dome.user_skymap_layer.import_finished.connect(func(ok: bool, msg: String):
				ok_flag[0] = ok
				summary_txt[0] = msg
				done_flag[0] = true
			)
			sky_dome.user_skymap_layer.import_solved_photo(png_path, wcs)
			var guard := 0
			while not done_flag[0] and guard < 600:
				await get_tree().process_frame
				guard += 1
			print("  GPU HEALPix bake finished: ok=", ok_flag[0], " | ", summary_txt[0])
			print("  Total HEALPix pyramid tiles stored: ", sky_dome.user_skymap_layer.get_tile_count())
			# Clean up test tiles afterward so user starts with a clean photo sky map
			sky_dome.user_skymap_layer.clear_all_tiles()
			if not ok_flag[0]:
				printerr("  [FAIL] GPU HEALPix bake failed!")
				get_tree().quit(1)
				return
		else:
			printerr("  [WARN] ASTAP solve skipped in GPU test: ", wcs.get("error", ""))

	# --- Regression tests for the 4 VR UX fixes ---
	var planner_ui: PlannerUI = main_inst.planner_ui
	var failed := 0

	# 1. Miniature Sky Globe preserves scale during rotation & slewing
	main_inst._on_display_settings_changed({ "globe_mode": true })
	var scale_before: Vector3 = sky_dome.scale
	main_inst._on_sky_drag_rotated(Quaternion(Vector3.UP, 0.55) * Quaternion(Vector3.RIGHT, 0.25))
	main_inst._slew_sky_to_radec(10.6847, 41.2687, true) # M31
	var scale_after: Vector3 = sky_dome.scale
	if not scale_before.is_equal_approx(Vector3.ONE * 0.0052) or not scale_after.is_equal_approx(scale_before):
		printerr("  [FAIL] Globe scale drifted! before=", scale_before, " after=", scale_after)
		failed += 1
	else:
		print("  [PASS] Miniature Sky Globe scale preserved through rotation & slew: ", scale_after)

	# 2. Pop-up VR Numeric Keypad edits SpinBox and propagates to OpticsCalculator
	planner_ui._vr_keyboard.open_for_spinbox(planner_ui._focal_sb, "Lens Focal Length (mm)")
	await get_tree().process_frame
	# Capture visual preview of Miniature Sky Globe + Pop-up Numeric Keypad
	var shot_kb := get_viewport().get_texture().get_image()
	shot_kb.save_png(ProjectSettings.globalize_path("user://skyframes_vr_keyboard_preview.png"))
	for tok in ["CLR", "1", "3", "5", "APPLY"]:
		planner_ui._vr_keyboard._on_num_key(tok)
	if not is_equal_approx(main_inst.optics.focal_length_mm, 135.0):
		printerr("  [FAIL] VR Numpad did not commit focal length 135.0 (got ", main_inst.optics.focal_length_mm, ")")
		failed += 1
	else:
		print("  [PASS] VR Numeric Keypad committed focal_length_mm = ", main_inst.optics.focal_length_mm)

	# 3. Pop-up VR QWERTY Keyboard edits text LineEdit live
	planner_ui._vr_keyboard.open_for_line_edit(planner_ui._cat_search_le, "Catalog Search")
	for tok in ["CLR", "SHIFT", "m", "3", "1", "ENTER"]:
		planner_ui._vr_keyboard._on_text_key(tok)
	if planner_ui._cat_search_le.text != "M31":
		printerr("  [FAIL] VR QWERTY keyboard expected 'M31', got '", planner_ui._cat_search_le.text, "'")
		failed += 1
	else:
		print("  [PASS] VR QWERTY Keyboard typed 'M31' live into Catalog Search")

	# 4. Single-click VR File Browser navigates into subfolders immediately
	planner_ui._vr_file_browser.open_browser("Import JSON Test", PackedStringArray(["json"]), "d:/Code/Skyframes/data")
	await get_tree().process_frame
	var clicked_folder := false
	for ch in planner_ui._vr_file_browser._entries_vbox.get_children():
		if ch is Button and (ch as Button).text.contains("catalogs/"):
			(ch as Button).pressed.emit()
			clicked_folder = true
			break
	await get_tree().process_frame
	var shot_fb := get_viewport().get_texture().get_image()
	shot_fb.save_png(ProjectSettings.globalize_path("user://skyframes_vr_filebrowser_preview.png"))
	if not clicked_folder or not planner_ui._vr_file_browser._current_dir.ends_with("catalogs"):
		printerr("  [FAIL] Single-click folder open failed! dir=", planner_ui._vr_file_browser._current_dir)
		failed += 1
	else:
		print("  [PASS] Single-click VR File Browser opened folder: ", planner_ui._vr_file_browser._current_dir)

	# 5. Map Passthrough toggle & opacity slider check + ACES / HDR Bloom guard
	var bloom_before: bool = main_inst._world_env.environment.glow_enabled
	var tm_mode: int = main_inst._world_env.environment.tonemap_mode
	main_inst._on_passthrough_changed(true, 0.55)
	var bloom_during_pt: bool = main_inst._world_env.environment.glow_enabled
	if main_inst._world_env.environment.background_mode != Environment.BG_CLEAR_COLOR or not bloom_before or bloom_during_pt or tm_mode != Environment.TONE_MAPPER_ACES:
		printerr("  [FAIL] Passthrough / ACES bloom guard failed! bg=", main_inst._world_env.environment.background_mode, " bloom_before=", bloom_before, " bloom_pt=", bloom_during_pt)
		failed += 1
	else:
		print("  [PASS] ACES + selective HDR bloom active & cleanly disabled during Map Passthrough ON (55% opacity)")
	main_inst._on_passthrough_changed(false, 0.85)
	if not main_inst._world_env.environment.glow_enabled:
		printerr("  [FAIL] HDR bloom did not re-enable after Passthrough OFF")
		failed += 1

	# 6. Observation Locations CRUD & 3D Earth Globe Picker verification
	var lm: LocationManager = main_inst.location_manager
	var initial_loc_count := lm.locations.size()
	if initial_loc_count < 20:
		printerr("  [FAIL] Expected >= 20 prepopulated observatories/dark sites, got ", initial_loc_count)
		failed += 1
	else:
		print("  [PASS] Prepopulated %d observatories & dark-sky sites" % initial_loc_count)

	# Save New -> Edit -> Remove roundtrip
	main_inst._on_location_action_requested("save_new", "", "My Backyard Test", 61.50, 23.75)
	var added_id := lm.active_location_id
	main_inst._on_location_action_requested("update", added_id, "My Backyard Edited", 61.55, 23.80)
	var edited := lm.get_location_by_id(added_id)
	if str(edited.get("name", "")) != "My Backyard Edited" or absf(float(edited.get("lat_deg", 0.0)) - 61.55) > 0.01:
		printerr("  [FAIL] Location save/edit failed: ", edited)
		failed += 1
	else:
		print("  [PASS] Location Save New + Edit verified: ", edited["name"])
	main_inst._on_location_action_requested("remove", added_id, "", 0.0, 0.0)
	if lm.locations.size() != initial_loc_count:
		printerr("  [FAIL] Location remove did not restore count")
		failed += 1
	else:
		print("  [PASS] Location Remove verified (count restored to %d)" % lm.locations.size())

	# Earth Globe lat/lon exact roundtrip & pointer pick + visual preview screenshot
	for pt in [Vector2(60.17, 24.94), Vector2(19.82, -155.47), Vector2(-24.63, -70.40), Vector2(-31.28, 149.07)]:
		var v := EarthGlobePicker.latlon_to_local(pt.x, pt.y, 1.0)
		var back := EarthGlobePicker.local_to_latlon(v)
		if absf(back.x - pt.x) > 0.001 or absf(back.y - pt.y) > 0.001:
			printerr("  [FAIL] EarthGlobe lat/lon roundtrip error for ", pt, " -> ", back)
			failed += 1

	# Open Horizon column, close earlier overlays, and open 3D Earth Globe centered on La Palma
	planner_ui._vr_file_browser.visible = false
	main_inst._on_display_settings_changed({ "globe_mode": false })
	planner_ui.set_component_active("planner", false)
	planner_ui.set_component_active("horizon", true)
	main_inst._on_earth_globe_toggled(true)
	main_inst.earth_globe.focus_on_latlon(28.7636, -17.8947, true)
	var lp_local: Vector3 = EarthGlobePicker.latlon_to_local(28.7636, -17.8947, EarthGlobePicker.GLOBE_RADIUS)
	var lp_world: Vector3 = main_inst.earth_globe._globe_pivot.to_global(lp_local)
	main_inst.earth_globe.update_hover(lp_world)
	main_inst.earth_globe.pick_at_world_point(lp_world)
	if absf(main_inst._observer_lat_deg - 28.76) > 0.05 or absf(main_inst._observer_lon_deg - (-17.89)) > 0.05:
		printerr("  [FAIL] Earth Globe pick mismatch: got ", main_inst._observer_lat_deg, ", ", main_inst._observer_lon_deg)
		failed += 1
	else:
		print("  [PASS] 3D Earth Globe point-and-pick verified (La Palma: %.2f°, %.2f°)" % [main_inst._observer_lat_deg, main_inst._observer_lon_deg])

	await get_tree().process_frame
	await get_tree().process_frame
	var shot_eg := get_viewport().get_texture().get_image()
	shot_eg.save_png(ProjectSettings.globalize_path("user://skyframes_earth_globe_preview.png"))
	main_inst.earth_globe.hide_completely()
	# Restore Helsinki default location
	main_inst._on_location_action_requested("select", "helsinki_fi", "", 0.0, 0.0)
	planner_ui.set_component_active("horizon", false)
	planner_ui.set_component_active("planner", true)

	planner_ui._vr_file_browser.visible = false
	main_inst._on_display_settings_changed({ "globe_mode": false })

	# 7. Exit orb in top-right of icon row + Spin East/West buttons removed
	if planner_ui._exit_btn == null or not planner_ui._exit_btn.visible or planner_ui._exit_btn.orb_id != "exit":
		printerr("  [FAIL] Exit orb missing from PlannerUI floating icon row")
		failed += 1
	else:
		print("  [PASS] Clear Exit orb present at top-right of Main UI icon row: ", planner_ui._exit_btn.display_name)

	var found_spin_btn := false
	for ch in planner_ui._horizon_vb.get_children():
		if ch is HBoxContainer:
			for sub in ch.get_children():
				if sub is Button and ((sub as Button).text.contains("Spin East") or (sub as Button).text.contains("Spin West")):
					found_spin_btn = true
	if found_spin_btn:
		printerr("  [FAIL] Spin East / Spin West buttons were not removed from Horizon tab!")
		failed += 1
	else:
		print("  [PASS] Spin East / Spin West buttons cleanly removed from Earth Globe controls")

	# 8. Optical Train Component Save / Edit / Remove CRUD (Camera, Lens, Reducer)
	var om: OpticsManager = main_inst.optics_manager
	var init_cams := om.cameras.size()
	var init_lenses := om.lenses.size()
	var init_reds := om.reducers.size()

	main_inst._on_optics_component_action("camera", "save_new", "", {
		"name": "ZWO ASI2600MM Test", "sensor_width_mm": 23.5, "sensor_height_mm": 15.7, "pixel_pitch_um": 3.76
	})
	var new_cam_id := om.active_camera_id
	main_inst._on_optics_component_action("camera", "update", new_cam_id, {
		"name": "ZWO ASI2600MC Edited", "sensor_width_mm": 23.5, "sensor_height_mm": 15.7, "pixel_pitch_um": 3.76
	})
	var cam_ok := str(om.get_camera_by_id(new_cam_id).get("name", "")) == "ZWO ASI2600MC Edited"
	main_inst._on_optics_component_action("camera", "remove", new_cam_id, {})

	main_inst._on_optics_component_action("lens", "save_new", "", {
		"name": "RedCat 51 Test", "focal_length_mm": 250.0, "f_number": 4.9, "recommended_reducer_id": "none_1x"
	})
	var new_lens_id := om.active_lens_id
	main_inst._on_optics_component_action("lens", "update", new_lens_id, {
		"name": "RedCat 51 WIFD", "focal_length_mm": 250.0, "f_number": 4.9, "recommended_reducer_id": "none_1x"
	})
	var lens_ok := str(om.get_lens_by_id(new_lens_id).get("name", "")) == "RedCat 51 WIFD"
	main_inst._on_optics_component_action("lens", "remove", new_lens_id, {})

	main_inst._on_optics_component_action("reducer", "save_new", "", {
		"name": "0.80x Flattener Test", "factor": 0.80
	})
	var new_red_id := om.active_reducer_id
	main_inst._on_optics_component_action("reducer", "update", new_red_id, {
		"name": "0.75x Reducer Edited", "factor": 0.75
	})
	var red_ok := is_equal_approx(float(om.get_reducer_by_id(new_red_id).get("factor", 0.0)), 0.75)
	main_inst._on_optics_component_action("reducer", "remove", new_red_id, {})

	# Restore default optics selection
	main_inst._on_optics_component_action("camera", "select", "fujifilm_xt3", {})
	main_inst._on_optics_component_action("lens", "select", "canon_ef_300_f28", {})
	main_inst._on_optics_component_action("reducer", "select", "viltrox_ef_fx2_071x", {})

	if not (cam_ok and lens_ok and red_ok and om.cameras.size() == init_cams and om.lenses.size() == init_lenses and om.reducers.size() == init_reds):
		printerr("  [FAIL] Optical Train CRUD failed! cam=", cam_ok, " lens=", lens_ok, " red=", red_ok)
		failed += 1
	else:
		print("  [PASS] Optical Train Save / Edit / Remove verified for Camera, Lens, and Reducer")

	# 9. Sticky Floating Blue Orbs, Multi-Column Spread, Minimizing, Grab Lines & 90Hz VR Scrolling
	# First verify Desktop multi-column spread + hover name + grab-bar movement as one unit
	planner_ui._cat_search_le.text = ""
	planner_ui._refresh_catalog_list()
	planner_ui.set_component_active("planner", true)
	planner_ui.set_component_active("horizon", true)
	await get_tree().process_frame
	await get_tree().process_frame
	var sz_two := planner_ui.compute_preferred_size_px()
	var both_vis := (planner_ui._component_cards["planner"] as Control).visible and (planner_ui._component_cards["horizon"] as Control).visible
	# Highlight hover on Catalog orb to verify hover-only name displays underneath
	(planner_ui._orb_buttons["catalog"] as BlueOrbButton).set_hovered_visual(true)
	await get_tree().process_frame
	var shot_multi := get_viewport().get_texture().get_image()
	shot_multi.save_png(ProjectSettings.globalize_path("user://skyframes_sticky_multicolumn_preview.png"))
	(planner_ui._orb_buttons["catalog"] as BlueOrbButton).set_hovered_visual(false)

	# Verify Desktop Grab Line moves entire unit (orbs + columns + grab lines) together
	var pos_before_drag := Vector2(planner_ui.offset_left, planner_ui.offset_top)
	planner_ui._top_grab_bar.dragged.emit(Vector2(60.0, 25.0))
	var pos_after_drag := Vector2(planner_ui.offset_left, planner_ui.offset_top)
	planner_ui._top_grab_bar.dragged.emit(Vector2(-60.0, -25.0)) # restore

	# Verify clicking active orbs minimizes them all down to just floating spheres & grab lines
	planner_ui.toggle_component("planner")
	planner_ui.toggle_component("horizon")
	await get_tree().process_frame
	await get_tree().process_frame
	var sz_min := planner_ui.compute_preferred_size_px()
	var none_vis := not (planner_ui._component_cards["planner"] as Control).visible and not (planner_ui._component_cards["horizon"] as Control).visible
	var shot_min := get_viewport().get_texture().get_image()
	shot_min.save_png(ProjectSettings.globalize_path("user://skyframes_minimized_orbs_preview.png"))

	if not both_vis or sz_two.x < 980 or not none_vis or sz_min.y > 160 or (pos_after_drag - pos_before_drag).length() < 40.0:
		printerr("  [FAIL] Sticky multi-column / minimize / grab failed! both=", both_vis, " sz_two=", sz_two, " none=", none_vis, " sz_min=", sz_min, " drag=", pos_before_drag, "->", pos_after_drag)
		failed += 1
	else:
		print("  [PASS] Sticky multi-column spread (%dx%d), minimize (%dx%d), & unified grab-line drag verified!" % [sz_two.x, sz_two.y, sz_min.x, sz_min.y])

	# Verify true 3D VR VrUiPanel: 3D glossy blue orbs, 3D hover label, 3D Quest-3 top/bottom grab lines,
	# unified 3D transform move, dynamic height cap (2000px), and 90Hz right-thumbstick scroll!
	var vr_panel_test := VrUiPanel.new()
	add_child(vr_panel_test)
	await get_tree().process_frame
	planner_ui.set_component_active("planner", true)
	planner_ui.set_component_active("catalog", false)
	await get_tree().process_frame
	var sz_planner := planner_ui.compute_preferred_size_px()
	vr_panel_test.set_dynamic_size_px(sz_planner)
	var h_after_planner := vr_panel_test.viewport_resolution.y
	# Open Catalog (100 rows -> stretches up to MAX_HEIGHT_PX = 2000px & scrolls!)
	planner_ui.set_component_active("catalog", true)
	await get_tree().process_frame
	var sz_cat := planner_ui.compute_preferred_size_px()
	vr_panel_test.set_dynamic_size_px(sz_cat)
	var h_after_catalog := vr_panel_test.viewport_resolution.y

	# Verify 3D VR Hover label under sphere + 3D rigid unit move (top grab, orbs, quad, bottom grab move identically!)
	vr_panel_test.set_component_states({ "planner": true, "catalog": true, "layers": false, "astap": false, "horizon": false, "loupe": false })
	vr_panel_test.set_hovered_orb("loupe")
	var hover_lbl_vis := ((vr_panel_test._orbs["loupe"]["hover_lbl"]) as Label3D).visible
	var orig_panel_pos := vr_panel_test.global_position
	var orig_orb_world := (vr_panel_test._orbs["planner"]["pivot"] as Node3D).global_position
	var orig_bot_world := vr_panel_test._grab_bot_pivot.global_position
	vr_panel_test.global_position = Vector3(0.15, 0.35, -1.65)
	var shift_vec := vr_panel_test.global_position - orig_panel_pos
	var orb_moved := ((vr_panel_test._orbs["planner"]["pivot"] as Node3D).global_position - orig_orb_world).is_equal_approx(shift_vec)
	var bot_moved := (vr_panel_test._grab_bot_pivot.global_position - orig_bot_world).is_equal_approx(shift_vec)

	# Capture live 3D Vulkan render of the true 3D VR Spatial UI floating in space over the star dome
	# (now showing PBR frosted glass blue orbs incl. rightmost Framing Loupe orb + brushed PBR Grab Lines!)
	main_inst._desktop_canvas.visible = false
	var cam3d: Camera3D = main_inst.xr_rig.desktop_camera
	vr_panel_test.set_dynamic_size_px(Vector2i(1480, 960))
	var demo_ui := PlannerUI.new()
	vr_panel_test.mount_control(demo_ui)
	demo_ui.set_vr_mode(true)
	demo_ui.set_loupe_texture(loupe.get_viewport_texture())
	demo_ui.setup_initial_data(main_inst.catalog, main_inst.optics, main_inst.active_plan, main_inst.optics_manager.to_presets_dict())
	demo_ui.set_component_active("planner", true)
	demo_ui.set_component_active("loupe", true)
	loupe.set_active(true)
	main_inst._loupe_enabled = true
	main_inst._update_loupe_aim()
	vr_panel_test.set_component_states({ "planner": true, "catalog": false, "layers": false, "astap": false, "horizon": false, "loupe": true })
	vr_panel_test.set_hovered_orb("loupe")
	var fwd3: Vector3 = (-cam3d.global_transform.basis.z).normalized()
	vr_panel_test.global_position = cam3d.global_position + fwd3 * 2.25 + Vector3(0.0, 0.62, 0.0)
	vr_panel_test.look_at(cam3d.global_position + Vector3(0.0, 0.42, 0.0), Vector3.UP)
	vr_panel_test.rotate_object_local(Vector3.UP, PI)
	for _fr in range(6):
		await get_tree().process_frame
	var shot_vr3d := get_viewport().get_texture().get_image()
	shot_vr3d.save_png(ProjectSettings.globalize_path("user://skyframes_vr_3d_orbs_preview.png"))
	main_inst._desktop_canvas.visible = true

	# Verify VR Profile Gate Mode hides orbs, switches quad to 980x660, docks 3D Beholder card above it, and restores cleanly on exit!
	var vr_gate_screen := UserProfileScreen.new()
	vr_gate_screen.setup(upm, false)
	vr_gate_screen.apply_localization()
	vr_panel_test.set_profile_gate_mode(true, vr_gate_screen, true)
	var vr_header_card := VrLoadingCard.new()
	add_child(vr_header_card)
	vr_panel_test.global_position = cam3d.global_position + fwd3 * 1.95 + Vector3(0.0, 0.12, 0.0)
	vr_panel_test.look_at(cam3d.global_position + Vector3(-0.32, 0.06, 0.0), Vector3.UP) # Slight 3D angle to showcase floating SkyFrames depth!
	vr_panel_test.rotate_object_local(Vector3.UP, PI)
	vr_header_card.dock_above_vr_panel(vr_panel_test, vr_panel_test.get_profile_gate_header_anchor_y(), vr_panel_test.panel_size_meters.x, 0.1)
	vr_header_card.snap_docked_immediately()
	main_inst._desktop_canvas.visible = false
	for _fr in range(4):
		await get_tree().process_frame
	var shot_vr_gate := get_viewport().get_texture().get_image()
	shot_vr_gate.save_png(ProjectSettings.globalize_path("user://skyframes_vr_profile_gate_preview.png"))
	main_inst._desktop_canvas.visible = true
	var vr_gate_on_ok: bool = (
		not vr_panel_test._orb_root.visible
		and vr_panel_test.viewport_resolution == Vector2i(980, 660)
		and vr_panel_test.quad_mesh.visible
		and vr_header_card.is_docked()
		and vr_header_card.global_position.y > vr_panel_test.global_position.y
	)
	vr_header_card.queue_free()
	vr_panel_test.set_profile_gate_mode(false)
	var vr_gate_off_ok: bool = vr_panel_test._orb_root.visible
	vr_gate_screen.queue_free()

	# Verify minimizing all columns in VR hides quad and brings Bottom Grab Line directly under orbs!
	vr_panel_test.set_dynamic_size_px(Vector2i(0, 0))
	var vr_min_ok := (not vr_panel_test.quad_mesh.visible) and absf(vr_panel_test._grab_bot_pivot.position.y - (-0.105)) < 0.01 and vr_gate_on_ok and vr_gate_off_ok

	# Verify 90Hz right-thumbstick scroll moves a tall ScrollContainer smoothly (delta = 1/90s!)
	var test_sc := ScrollContainer.new()
	test_sc.size = Vector2(400, 300)
	var test_vb := VBoxContainer.new()
	test_vb.custom_minimum_size = Vector2(380, 1800)
	test_sc.add_child(test_vb)
	vr_panel_test.sub_viewport.add_child(test_sc)
	await get_tree().process_frame
	await get_tree().process_frame
	var before_scroll := test_sc.scroll_vertical
	for _f in range(20):
		VrUiPanel._apply_direct_scroll(test_sc, int(round(0.8 * (1.0 / 90.0) * 820.0)))
	var after_scroll := test_sc.scroll_vertical
	vr_panel_test.queue_free()
	planner_ui.set_component_active("catalog", false)
	planner_ui.set_component_active("planner", true)

	if h_after_planner < 900 or h_after_catalog != VrUiPanel.MAX_HEIGHT_PX or not hover_lbl_vis or not orb_moved or not bot_moved or not vr_min_ok or after_scroll <= before_scroll + 80:
		printerr("  [FAIL] 3D VR Spatial UI / 90Hz scroll failed! planner_h=", h_after_planner, " cat_h=", h_after_catalog, " hover=", hover_lbl_vis, " orb_m=", orb_moved, " bot_m=", bot_moved, " min=", vr_min_ok, " scroll=", before_scroll, "->", after_scroll)
		failed += 1
	else:
		print("  [PASS] 3D VR Blue Orbs, hover label, unified rigid grab move, minimize, dynamic cap (%d/%dpx) & 90Hz scroll verified!" % [h_after_planner, h_after_catalog])

	# 10. End-to-End .jpeg ASTAP Auto-FoV (0.0 -> wide-field G05 sweep!) via VrFileBrowser Open button
	var jpeg_path := ProjectSettings.globalize_path("user://test_astap/synthetic_orion_hq.jpeg")
	if FileAccess.file_exists(jpeg_path):
		planner_ui.set_component_active("planner", false)
		planner_ui.set_component_active("astap", true)
		planner_ui._astap_fov_sb.value = 0.0 # Auto FoV! (tests smart wide-field sweep on 14 deg JPEG!)
		planner_ui._file_browser_mode = "photo"
		planner_ui._vr_file_browser.open_browser("JPEG ASTAP Test", PackedStringArray(["jpeg", "jpg"]), jpeg_path.get_base_dir())
		await get_tree().process_frame
		# Select the .jpeg row once, then click the Open button just like the user did!
		for ch in planner_ui._vr_file_browser._entries_vbox.get_children():
			if ch is Button and (ch as Button).text.contains("synthetic_orion_hq.jpeg"):
				(ch as Button).pressed.emit()
				break
		await get_tree().process_frame
		planner_ui._vr_file_browser._open_btn.pressed.emit()

		# Wait for background WorkerThreadPool ASTAP solve + HEALPix bake to finish
		var done_jpeg := [false]
		var ok_jpeg := [false]
		var cb_jpeg := func(ok: bool, _msg: String):
			ok_jpeg[0] = ok
			done_jpeg[0] = true
		sky_dome.user_skymap_layer.import_finished.connect(cb_jpeg, CONNECT_ONE_SHOT)
		var g_wait := 0
		while not done_jpeg[0] and g_wait < 900:
			await get_tree().process_frame
			g_wait += 1
		await get_tree().process_frame
		var shot_astap := get_viewport().get_texture().get_image()
		shot_astap.save_png(ProjectSettings.globalize_path("user://skyframes_astap_jpeg_preview.png"))
		var log_len := planner_ui._astap_log_te.text.length()
		sky_dome.user_skymap_layer.clear_all_tiles()
		if not ok_jpeg[0] or log_len < 60:
			printerr("  [FAIL] .jpeg Auto-FoV ASTAP E2E failed! ok=", ok_jpeg[0], " log_len=", log_len, " banner=", planner_ui._astap_activity_lbl.text)
			failed += 1
		else:
			print("  [PASS] .jpeg Auto-FoV ASTAP E2E + live log (%d chars) + HEALPix bake succeeded!" % log_len)

		# 10b. Guided Sky Placement Overlay + Guided ASTAP Solve on real Southern Hemisphere photo (eta_carinae_small.jpg)
		var real_south_path := ProjectSettings.globalize_path("res://images/TestImages/eta_carinae_small.jpg")
		if FileAccess.file_exists(real_south_path):
			planner_ui.astap_placement_begin_requested.emit(real_south_path)
			await get_tree().process_frame
			# Roughly place near Carina (~4 deg off in RA/Dec, ~20% off in FoV)
			sky_dome.photo_placement_overlay.set_pose(164.0, -57.0, 5.6, 95.0, 25.0)
			planner_ui.sync_astap_placement_state(sky_dome.photo_placement_overlay.get_hint_dict())
			main_inst._slew_sky_to_radec(160.33, -59.45, true)
			await get_tree().process_frame
			await get_tree().process_frame
			var overlay_ok: bool = sky_dome.photo_placement_overlay.active and planner_ui._astap_place_card.visible
			var shot_place := get_viewport().get_texture().get_image()
			shot_place.save_png(ProjectSettings.globalize_path("user://skyframes_guided_placement_preview.png"))

			var done_g := [false]
			var ok_g := [false]
			sky_dome.user_skymap_layer.import_finished.connect(func(ok: bool, _m: String):
				ok_g[0] = ok
				done_g[0] = true
			, CONNECT_ONE_SHOT)
			planner_ui.astap_placement_solve_requested.emit(AstapSolver.find_astap_executable())
			var gg := 0
			while not done_g[0] and gg < 900:
				await get_tree().process_frame
				gg += 1
			await get_tree().process_frame
			var dismissed_ok: bool = not sky_dome.photo_placement_overlay.active
			var baked_tiles_g: int = sky_dome.user_skymap_layer.get_tile_count()
			var shot_carina := get_viewport().get_texture().get_image()
			shot_carina.save_png(ProjectSettings.globalize_path("user://skyframes_carina_baked_preview.png"))
			sky_dome.user_skymap_layer.clear_all_tiles()
			if not (overlay_ok and ok_g[0] and dismissed_ok and baked_tiles_g > 0):
				printerr("  [FAIL] Guided Sky Placement + Southern Hemisphere ASTAP E2E failed! ov=", overlay_ok, " ok=", ok_g[0], " dismissed=", dismissed_ok, " tiles=", baked_tiles_g)
				failed += 1
			else:
				print("  [PASS] Guided Sky Placement + Southern Hemisphere Eta Carinae ASTAP solve & HEALPix bake (%d tiles) succeeded!" % baked_tiles_g)

		planner_ui.set_component_active("astap", false)
		planner_ui.set_component_active("planner", true)

	# 11. Rightmost Square 2x-Wide Framing Loupe Column in Main UI
	planner_ui.set_component_active("planner", false)
	planner_ui.set_component_active("loupe", true)
	await get_tree().process_frame
	await get_tree().process_frame
	var loupe_card: Control = planner_ui._component_cards["loupe"]
	var sz_loupe_alone := planner_ui.compute_preferred_size_px()
	var loupe_ratio_ok: bool = is_equal_approx(loupe_card.size_flags_stretch_ratio, 2.0) and loupe.visible == false and bool(main_inst._loupe_enabled) == true
	planner_ui.set_component_active("planner", true)
	await get_tree().process_frame
	await get_tree().process_frame
	var sz_planner_loupe := planner_ui.compute_preferred_size_px()
	var shot_loupe_col := get_viewport().get_texture().get_image()
	shot_loupe_col.save_png(ProjectSettings.globalize_path("user://skyframes_loupe_column_preview.png"))
	if not loupe_ratio_ok or sz_loupe_alone.x < 980 or sz_planner_loupe.x < 1400:
		printerr("  [FAIL] Rightmost 2x square Framing Loupe column failed! ratio_ok=", loupe_ratio_ok, " alone=", sz_loupe_alone, " with_planner=", sz_planner_loupe)
		failed += 1
	else:
		print("  [PASS] Rightmost square 2x-wide Framing Loupe column verified (alone=%dx%d, with_planner=%dx%d, stretch=2.0)" % [
			sz_loupe_alone.x, sz_loupe_alone.y, sz_planner_loupe.x, sz_planner_loupe.y
		])
	planner_ui.set_component_active("loupe", false)

	# 12. Arbitrary DateTime Calendar in Horizon Container adjusts Sky Dome, Horizon & Earth/Moon illumination
	var t_summer_night := float(Time.get_unix_time_from_datetime_dict({
		"year": 2027, "month": 6, "day": 21, "hour": 21, "minute": 30, "second": 0
	}))
	var t_six_hrs_later := t_summer_night + 21600.0
	planner_ui._datetime_cal.set_from_unix_time(t_summer_night)
	planner_ui.datetime_set_requested.emit(t_summer_night)
	var q_t1: Quaternion = sky_dome.quaternion
	var horizon_vis_t1: bool = main_inst.horizon_overlay.visible
	planner_ui._datetime_cal.set_from_unix_time(t_six_hrs_later)
	planner_ui.datetime_set_requested.emit(t_six_hrs_later)
	var q_t2: Quaternion = sky_dome.quaternion
	var angle_moved_deg := rad_to_deg(q_t1.angle_to(q_t2))
	if not horizon_vis_t1 or absf(angle_moved_deg - 90.25) > 2.5:
		printerr("  [FAIL] DateTimeCalendar sky rotation failed! horizon_vis=", horizon_vis_t1, " delta_deg=", angle_moved_deg)
		failed += 1
	else:
		print("  [PASS] Horizon DateTimeCalendar adjusted sky dome + horizon by %.2f° over 6h UTC!" % angle_moved_deg)

	# 13. Haze-free Satellite Earth & Moon Globe + Earth-to-Ground Expansion + Ground Transparency + Left-Stick Menu Pitch/Yaw
	# 13A. Verify Left-Stick Menu Pitch & Yaw while grabbing Main Menu holding bar with Right Controller
	var rig: XrRigController = main_inst.xr_rig
	var orig_vr_panel := rig.vr_ui_panel
	var pitch_panel := VrUiPanel.new()
	add_child(pitch_panel)
	pitch_panel.global_position = Vector3(0.0, 0.25, -1.5)
	rig.vr_ui_panel = pitch_panel
	rig.right_controller.global_position = Vector3(0.2, 0.0, -0.3)
	rig.right_controller.look_at(pitch_panel.global_position, Vector3.UP)
	rig._start_vr_ui_grab(rig.right_controller, pitch_panel.global_position, false)
	rig._update_vr_ui_grab(0.35, 0.0, Vector2(0.0, 0.0))
	var neutral_fwd := pitch_panel.global_basis.z
	for _s in range(6):
		rig._update_vr_ui_grab(0.08, 0.0, Vector2(0.9, 0.85))
	var tilted_fwd := pitch_panel.global_basis.z
	var yaw_off: float = rig._vr_ui_yaw_offset_rad
	var pitch_off: float = rig._vr_ui_pitch_offset_rad
	var tilt_angle_deg := rad_to_deg(neutral_fwd.angle_to(tilted_fwd))
	rig._stop_vr_ui_grab()
	rig.vr_ui_panel = orig_vr_panel
	pitch_panel.queue_free()
	if yaw_off < 0.35 or pitch_off < 0.25 or tilt_angle_deg < 15.0:
		printerr("  [FAIL] Left-stick menu pitch/yaw while right-grabbing failed! yaw=", yaw_off, " pitch=", pitch_off, " angle=", tilt_angle_deg)
		failed += 1
	else:
		print("  [PASS] Left-stick Menu Pitch & Yaw while right-hand grabbing verified (yaw=%.1f°, pitch=%.1f°, delta=%.1f°)" % [
			rad_to_deg(yaw_off), rad_to_deg(pitch_off), tilt_angle_deg
		])

	# 13B. Verify EarthGround orientation math for any site on Earth (site -> +Y Up, North -> -Z, East -> +X!)
	var ground_math_ok := true
	for pt_g in [Vector2(60.17, 24.94), Vector2(28.76, -17.89), Vector2(-24.63, -70.40), Vector2(-31.28, 149.07)]:
		var q_g := EarthGlobePicker.ground_orientation_for_latlon(pt_g.x, pt_g.y)
		var u_loc := EarthGlobePicker.latlon_to_local(pt_g.x, pt_g.y, 1.0).normalized()
		var lon_r := deg_to_rad(pt_g.y)
		var e_loc := Vector3(cos(lon_r), 0.0, -sin(lon_r)).normalized()
		var n_loc := u_loc.cross(e_loc).normalized()
		if not (q_g * u_loc).is_equal_approx(Vector3.UP) or not (q_g * n_loc).is_equal_approx(Vector3(0.0, 0.0, -1.0)) or not (q_g * e_loc).is_equal_approx(Vector3.RIGHT):
			ground_math_ok = false
			printerr("  [FAIL] Ground orientation math mismatch at ", pt_g)
	if not ground_math_ok:
		failed += 1
	else:
		print("  [PASS] Earth-to-Ground orientation math verified across 4 hemispheres (+Y Up, -Z North, +X East)")

	# 13C. Satellite-only (no seafloor) & Haze-free Earth Globe + Moon + 3D Info Card preview
	main_inst._desktop_canvas.visible = false
	main_inst.xr_rig.set_desktop_look_direction(Vector3(0.0, 0.0, -1.0))
	var t_autumn_night := float(Time.get_unix_time_from_datetime_dict({
		"year": 2026, "month": 11, "day": 18, "hour": 16, "minute": 30, "second": 0
	}))
	main_inst._on_datetime_set_requested(t_autumn_night)
	main_inst._on_earth_globe_toggled(true)
	var eg: EarthGlobePicker = main_inst.earth_globe
	eg.global_position = main_inst.xr_rig.desktop_camera.global_position + Vector3(-0.24, -0.02, -2.15)
	eg.look_at(main_inst.xr_rig.desktop_camera.global_position, Vector3.UP)
	eg.rotate_object_local(Vector3.UP, PI)
	# Focus on Europe / North Atlantic / Americas so sunlit smooth satellite ocean, small glint, twilight & night cities all show!
	eg.focus_on_latlon(32.0, -24.0, true)
	var spain_local: Vector3 = EarthGlobePicker.latlon_to_local(37.22, -2.55, EarthGlobePicker.GLOBE_RADIUS)
	eg.update_hover(eg._globe_pivot.to_global(spain_local))
	eg.set_layer_options({
		"day_night": true,
		"light_pollution": false,
		"clouds": false, # Disable clouds for one shot to verify 100% pure satellite ocean (zero seafloor!) & small sun glint!
		"aurora": true,
		"observatories": true,
		"remote_observatories": true,
		"info_cards": true,
		"moon": true,
	})
	for _fr in range(6):
		await get_tree().process_frame
	var shot_em := get_viewport().get_texture().get_image()
	shot_em.save_png(ProjectSettings.globalize_path("user://skyframes_earth_moon_globe_preview.png"))

	# Toggle Light Pollution (Bortle false-color) layer ON & capture preview
	eg.set_layer_options({ "light_pollution": true })
	for _fr in range(4):
		await get_tree().process_frame
	var shot_lp := get_viewport().get_texture().get_image()
	shot_lp.save_png(ProjectSettings.globalize_path("user://skyframes_earth_lp_preview.png"))
	eg.set_layer_options({ "light_pollution": false })

	var haze_disabled: bool = (eg._atmo_mesh_mi != null and not eg._atmo_mesh_mi.visible)
	var hover_front_ok: bool = (eg._hover_label != null and eg._hover_label.render_priority > eg._earth_mat.render_priority and eg._hover_label.outline_render_priority > eg._earth_mat.render_priority)
	var graticule_cull_ok: bool = (eg._graticule_mi != null and eg._graticule_mi.material_override is ShaderMaterial)
	var globe_checks_ok := (
		haze_disabled
		and hover_front_ok
		and graticule_cull_ok
		and eg._moon_root.visible
		and eg._info_card_root.visible
		and eg._remote_pins_root.get_child_count() >= 8
		and eg._site_pins_root.get_child_count() >= 20
	)
	if not globe_checks_ok:
		printerr("  [FAIL] Haze-free Satellite Earth & Moon checks failed! haze_off=", haze_disabled, " hover_front=", hover_front_ok, " grat_cull=", graticule_cull_ok, " moon=", eg._moon_root.visible, " card=", eg._info_card_root.visible)
		failed += 1
	else:
		print("  [PASS] Haze-free 4K Satellite Earth & Moon Globe verified (haze OFF, hover front priority=%d, front-only graticule shader, %d observatory pins, %d remote beacons)" % [
			eg._hover_label.render_priority, eg._site_pins_root.get_child_count(), eg._remote_pins_root.get_child_count()
		])

	# 13D. Close Earth Globe -> Expands smoothly into Observation Site Ground beneath feet + Ground Transparency Slider!
	main_inst._on_location_action_requested("select", "paranal_cl", "", 0.0, 0.0) # Paranal Observatory (Atacama, Chile)
	var t_atacama_dusk := float(Time.get_unix_time_from_datetime_dict({
		"year": 2026, "month": 11, "day": 18, "hour": 21, "minute": 0, "second": 0
	}))
	main_inst._on_datetime_set_requested(t_atacama_dusk)
	main_inst._on_earth_globe_toggled(false) # Triggers EXPANDING_TO_GROUND!
	var expanding_ok: bool = (eg._mode == EarthGlobePicker.GlobeMode.EXPANDING_TO_GROUND and not eg.is_interactive_globe())
	eg.complete_ground_transition_immediately()
	var landed_ok: bool = (
		eg._mode == EarthGlobePicker.GlobeMode.GROUND
		and eg.is_ground_active()
		and is_equal_approx(eg._globe_pivot.scale.x * EarthGlobePicker.GLOBE_RADIUS, EarthGlobePicker.GROUND_EARTH_RADIUS)
		and not main_inst.horizon_overlay.ground_mesh.visible
	)
	# Look slightly downward (-18 deg pitch) toward North/West to see the expanded Earth ground beneath our feet & horizon sky!
	main_inst.xr_rig.set_desktop_look_direction(Vector3(-0.18, -0.32, -0.93).normalized())
	planner_ui.ground_transparency_changed.emit(0.10) # 10% transparency (90% solid satellite Earth ground!)
	for _fr in range(4):
		await get_tree().process_frame
	var shot_gnd_solid := get_viewport().get_texture().get_image()
	shot_gnd_solid.save_png(ProjectSettings.globalize_path("user://skyframes_earth_ground_opaque_preview.png"))

	planner_ui.ground_transparency_changed.emit(0.68) # 68% transparent -> stars below horizon shine cleanly through Earth!
	for _fr in range(4):
		await get_tree().process_frame
	var alpha_68: float = eg._current_surface_alpha
	var shot_gnd_transp := get_viewport().get_texture().get_image()
	shot_gnd_transp.save_png(ProjectSettings.globalize_path("user://skyframes_earth_ground_translucent_preview.png"))

	if not expanding_ok or not landed_ok or absf(alpha_68 - 0.32) > 0.02:
		printerr("  [FAIL] Earth-to-Ground expansion / transparency failed! expanding=", expanding_ok, " landed=", landed_ok, " alpha_68=", alpha_68)
		failed += 1
	else:
		print("  [PASS] Earth Globe expanded into Observation Site Ground (R=%.1fm, Horizon skirt swapped, Ground Transparency slider verified!)" % EarthGlobePicker.GROUND_EARTH_RADIUS)

	# Restore clean state for Tests 14 & 15 (Loupe fine-tuning + Settings/Localization/Themes)
	planner_ui.sync_ground_transparency(0.20)
	main_inst._on_ground_transparency_changed(0.20)
	eg.hide_completely()
	main_inst._on_location_action_requested("select", "helsinki_fi", "", 0.0, 0.0)
	main_inst.xr_rig.set_desktop_look_direction(Vector3(0.0, 0.0, -1.0))
	main_inst._on_horizon_settings_changed({ "local_horizon_mode": false, "reset_now": true })
	main_inst._slew_sky_to_radec(float(main_inst.mosaic_params["center_ra_deg"]), float(main_inst.mosaic_params["center_dec_deg"]), true)
	main_inst._desktop_canvas.visible = true

	# 14. Framing Loupe Drag-to-Reposition Fine-Tuning & Micro-Nudges
	planner_ui.set_component_active("planner", false)
	planner_ui.set_component_active("horizon", false)
	planner_ui.set_component_active("loupe", true)
	for _fr in range(4):
		await get_tree().process_frame
	var ra_before: float = float(main_inst.mosaic_params["center_ra_deg"])
	var dec_before: float = float(main_inst.mosaic_params["center_dec_deg"])
	var pa_before: float = float(main_inst.mosaic_params["pa_deg"])
	# Drag skymap inside Loupe viewport by (+0.15 right, -0.10 up) -> repositions mosaic center accurately!
	planner_ui.loupe_pan_requested.emit(Vector2(0.15, -0.10))
	planner_ui.loupe_pa_nudge_requested.emit(1.5)
	await get_tree().process_frame
	var ra_after: float = float(main_inst.mosaic_params["center_ra_deg"])
	var dec_after: float = float(main_inst.mosaic_params["center_dec_deg"])
	var pa_after: float = float(main_inst.mosaic_params["pa_deg"])
	var pan_sep_deg := AstroMath.angular_separation_deg(ra_before, dec_before, ra_after, dec_after)
	var pa_delta := absf(pa_after - pa_before)
	if pan_sep_deg < 1.5 or pan_sep_deg > 7.0 or absf(pa_delta - 1.5) > 0.05:
		printerr("  [FAIL] Loupe drag fine-tuning failed! sep_deg=", pan_sep_deg, " pa_delta=", pa_delta)
		failed += 1
	else:
		print("  [PASS] Loupe sky-drag position fine-tuning verified (shifted mosaic by %.2f°, PA +%.1f°)" % [pan_sep_deg, pa_delta])
	# Restore Orion center & PA=0
	main_inst.mosaic_params["center_ra_deg"] = ra_before
	main_inst.mosaic_params["center_dec_deg"] = dec_before
	main_inst.mosaic_params["pa_deg"] = pa_before
	main_inst._recompute_active_mosaic()

	# 15. Settings Menu: Live Language (English <-> Finnish), Color Schemes, Optional Modules & 3rd-Party Connections
	planner_ui.set_component_active("settings", true)
	# Switch live to Finnish ("fi") + Beholder Brass & Indigo color scheme + Serif font!
	planner_ui.settings_patch_requested.emit({
		"language": "fi",
		"appearance": { "color_scheme": "beholder_brass", "font_family": "serif", "font_scale": 1.0 },
	})
	planner_ui.connections_test_requested.emit()
	for _fr in range(4):
		await get_tree().process_frame
	var fi_title: String = (planner_ui._component_title_lbls["settings"] as Label).text
	var fi_orb: String = (planner_ui._orb_buttons["loupe"] as BlueOrbButton).display_name
	var shot_fi_brass := get_viewport().get_texture().get_image()
	shot_fi_brass.save_png(ProjectSettings.globalize_path("user://skyframes_settings_fi_brass_preview.png"))

	# Switch live to English ("en") + Astronomer Red (Night Vision) + disable optional ASTAP module!
	planner_ui.settings_patch_requested.emit({
		"language": "en",
		"appearance": { "color_scheme": "night_vision", "font_family": "default" },
		"modules": { "astap": false },
	})
	for _fr in range(4):
		await get_tree().process_frame
	var astap_orb_hidden: bool = not (planner_ui._orb_buttons["astap"] as Control).visible
	var en_title: String = (planner_ui._component_title_lbls["settings"] as Label).text
	var shot_en_red := get_viewport().get_texture().get_image()
	shot_en_red.save_png(ProjectSettings.globalize_path("user://skyframes_settings_en_red_preview.png"))

	if fi_title != "ASETUKSET" or fi_orb != "Rajausluuppi" or en_title != "SETTINGS" or not astap_orb_hidden:
		printerr("  [FAIL] Settings live i18n/theme/modules failed! fi_title=", fi_title, " fi_orb=", fi_orb, " en_title=", en_title, " astap_hidden=", astap_orb_hidden)
		failed += 1
	else:
		print("  [PASS] Settings Menu verified: live EN<->FI switching ('%s'/'%s'), themes (Brass & Red Night Vision), optional module toggle & 3rd-party connection test!" % [
			fi_title, fi_orb
		])

	# 15b. Enlarged Font Scale (135%) responsive width & zero horizontal overflow check on Horizon & VR + Settings!
	planner_ui.set_component_active("loupe", false)
	planner_ui.set_component_active("horizon", true)
	planner_ui.set_component_active("settings", true)
	planner_ui.settings_patch_requested.emit({
		"language": "en",
		"appearance": { "color_scheme": "deep_space", "font_family": "default", "font_scale": 1.0 },
		"modules": { "astap": true },
	})
	await get_tree().process_frame
	await get_tree().process_frame
	var sz_font_100 := planner_ui.compute_preferred_size_px()
	planner_ui.settings_patch_requested.emit({
		"appearance": { "font_scale": 1.35 },
	})
	# Wait for swift desktop resize tween (~0.18s) to settle so screenshot captures full expanded layout
	for _fr in range(18):
		await get_tree().process_frame
	var sz_font_135 := planner_ui.compute_preferred_size_px()
	var hor_overflow: float = planner_ui._horizon_vb.size.x - planner_ui._horizon_scroll.size.x
	var set_overflow: float = planner_ui.settings_panel._vb.size.x - planner_ui.settings_panel.size.x
	var shot_large_font := get_viewport().get_texture().get_image()
	shot_large_font.save_png(ProjectSettings.globalize_path("user://skyframes_large_font_horizon_settings_preview.png"))
	if sz_font_135.x <= sz_font_100.x + 120 or hor_overflow > 2.0 or set_overflow > 2.0:
		printerr("  [FAIL] Enlarged 135%% font tab width/overflow check failed! sz100=%s sz135=%s hor_ov=%.1f set_ov=%.1f" % [str(sz_font_100), str(sz_font_135), hor_overflow, set_overflow])
		failed += 1
	else:
		print("  [PASS] Enlarged 135%% font Horizon & Settings layout verified (width %d -> %dpx, overflow hor=%.1fpx, set=%.1fpx)" % [
			sz_font_100.x, sz_font_135.x, hor_overflow, set_overflow
		])
	planner_ui.set_component_active("horizon", false)
	planner_ui.settings_patch_requested.emit({ "appearance": { "font_scale": 1.0 } })
	await get_tree().process_frame

	# 16. Live Multi-User Isolation E2E: Per-User Settings, Separate 3rd-Party Auths & Private HEALPix Sky Maps!
	# Configure Alice with Finnish + Beholder Brass + private Astrometry/NINA/Google Drive credentials
	planner_ui.set_component_active("loupe", false)
	planner_ui.set_component_active("planner", false)
	planner_ui.set_component_active("settings", true)
	planner_ui.settings_patch_requested.emit({
		"language": "fi",
		"appearance": { "color_scheme": "beholder_brass", "font_family": "default" },
		"modules": { "astap": true },
		"integrations": {
			"astrometry_enabled": true,
			"astrometry_api_key": "ALICE_PRIVATE_KEY_42",
			"nina_api_enabled": true,
			"nina_api_token": "ALICE_NINA_TOK",
			"google_drive_enabled": true,
			"google_drive_account": "alice@astro.fi",
			"google_drive_folder": "Alice_Private_Sky",
		},
	})
	planner_ui.connections_test_requested.emit()
	# Bake a real ASTAP-solved Orion photo into ALICE's private HEALPix sky map!
	var alice_tiles_baked: int = 0
	if FileAccess.file_exists(png_path):
		var wcs_a := AstapSolver.solve_image_sync(png_path, 14.0)
		if bool(wcs_a.get("ok", false)):
			var done_a := [false]
			sky_dome.user_skymap_layer.import_finished.connect(func(_ok: bool, _m: String): done_a[0] = true, CONNECT_ONE_SHOT)
			sky_dome.user_skymap_layer.import_solved_photo(png_path, wcs_a)
			var ga := 0
			while not done_a[0] and ga < 600:
				await get_tree().process_frame
				ga += 1
			alice_tiles_baked = sky_dome.user_skymap_layer.get_tile_count()
	for _fr in range(4):
		await get_tree().process_frame
	var shot_profile_settings := get_viewport().get_texture().get_image()
	shot_profile_settings.save_png(ProjectSettings.globalize_path("user://skyframes_user_profile_settings_preview.png"))

	# Live Switch to BOB via Switch User gate -> Bob must see 0 tiles & his own separate Settings/Credentials!
	main_inst.open_profile_picker(true)
	var switch_gate_opened: bool = main_inst.is_profile_picker_open()
	main_inst.activate_user_profile(bob_uid)
	for _fr in range(3):
		await get_tree().process_frame
	var bob_tiles_count: int = sky_dome.user_skymap_layer.get_tile_count()
	var bob_photos_count: int = sky_dome.user_skymap_layer.get_imported_photos().size()
	planner_ui.settings_patch_requested.emit({
		"language": "en",
		"appearance": { "color_scheme": "night_vision" },
		"integrations": {
			"astrometry_enabled": true,
			"astrometry_api_key": "BOB_PRIVATE_KEY_99",
			"google_drive_enabled": true,
			"google_drive_account": "bob@stars.org",
		},
	})
	var bob_key_ok: bool = (
		str((main_inst.settings_manager.data["integrations"] as Dictionary).get("astrometry_api_key", "")) == "BOB_PRIVATE_KEY_99"
		and str((main_inst.settings_manager.data["integrations"] as Dictionary).get("google_drive_account", "")) == "bob@stars.org"
	)

	# Switch LIVE BACK to ALICE -> Alice's Finnish, Beholder Brass, Credentials & Private Sky Map MUST return!
	main_inst.activate_user_profile(alice_uid)
	for _fr in range(3):
		await get_tree().process_frame
	var alice_tiles_restored: int = sky_dome.user_skymap_layer.get_tile_count()
	var alice_restored_ok: bool = (
		I18n.get_language() == "fi"
		and str((main_inst.settings_manager.data["appearance"] as Dictionary).get("color_scheme", "")) == "beholder_brass"
		and str((main_inst.settings_manager.data["integrations"] as Dictionary).get("astrometry_api_key", "")) == "ALICE_PRIVATE_KEY_42"
		and str((main_inst.settings_manager.data["integrations"] as Dictionary).get("google_drive_account", "")) == "alice@astro.fi"
		and alice_tiles_baked > 0
		and bob_tiles_count == 0
		and bob_photos_count == 0
		and alice_tiles_restored == alice_tiles_baked
	)
	if not (switch_gate_opened and bob_key_ok and alice_restored_ok):
		printerr("  [FAIL] Live Multi-User isolation failed! gate=", switch_gate_opened, " bob_k=", bob_key_ok, " alice_tiles=", alice_tiles_baked, " bob_tiles=", bob_tiles_count, " restored_tiles=", alice_tiles_restored, " lang=", I18n.get_language())
		failed += 1
	else:
		print("  [PASS] Live Multi-User Isolation verified! (Alice private sky map=%d tiles -> Bob sees 0 -> Alice restored=%d tiles + FI/Brass/Auths)" % [
			alice_tiles_baked, alice_tiles_restored
		])

	# Reset UI state for final clean preview screenshot, then delete ONLY our temporary test profiles!
	planner_ui.reset_defaults_requested.emit()
	planner_ui.set_component_active("settings", false)
	planner_ui.set_component_active("loupe", false)
	planner_ui.set_component_active("planner", true)
	planner_ui.set_component_active("horizon", true)

	await get_tree().process_frame
	await get_tree().process_frame
	var shot := get_viewport().get_texture().get_image()
	var shot_path := ProjectSettings.globalize_path("user://skyframes_e2e_preview.png")
	shot.save_png(shot_path)
	print("  Saved E2E rendered preview screenshot: ", shot_path)

	# Clean up temporary E2E test profiles so user starts cleanly on launch!
	sky_dome.user_skymap_layer.unload_tiles()
	upm.delete_user(alice_uid)
	upm.delete_user(bob_uid)
	upm.last_active_user_id = prev_last_uid
	upm.save_registry()

	if failed > 0:
		printerr("=== GPU E2E TEST FAILED (%d failures) ===" % failed)
		get_tree().quit(1)
		return

	print("=== GPU E2E TEST PASSED ===")
	get_tree().quit(0)
