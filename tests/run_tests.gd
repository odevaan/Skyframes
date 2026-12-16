extends SceneTree

## Comprehensive automated verification suite for Skyframes VR.
## Run via: godot_console.exe --path d:\Code\Skyframes --headless --script res://tests/run_tests.gd

var _passed := 0
var _failed := 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] ", msg)
	else:
		_failed += 1
		printerr("  [FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== SKYFRAMES VERIFICATION SUITE ===")
	_test_astro_math()
	_test_optics()
	_test_catalogs()
	_test_mosaic_solver()
	_test_healpix_equal_area()
	_test_serializer_and_nina()
	_test_live_astap_plate_solve()
	_test_solar_lunar_and_locations()
	_test_i18n_and_settings()
	_test_user_profiles_isolation()
	await _test_nina_sequence_editor_and_plugins()
	print("====================================")
	print("Results: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_astro_math() -> void:
	print("\n[1] AstroMath & Horizon Transforms")
	var v0 := AstroMath.ra_dec_to_vec(0.0, 0.0)
	_assert(v0.is_equal_approx(Vector3(0, 0, -1)), "RA=0 Dec=0 maps to -Z")
	var v90 := AstroMath.ra_dec_to_vec(90.0, 0.0)
	_assert(v90.is_equal_approx(Vector3(-1, 0, 0)), "RA=90 Dec=0 maps to -X (East Left unmirrored)")
	var vnp := AstroMath.ra_dec_to_vec(123.0, 90.0)
	_assert(vnp.is_equal_approx(Vector3(0, 1, 0)), "Dec=+90 maps to +Y (NCP)")

	for pt in [Vector2(0.0, 0.0), Vector2(83.822, -5.391), Vector2(359.5, 89.2), Vector2(210.4, -72.8)]:
		var v := AstroMath.ra_dec_to_vec(pt.x, pt.y)
		var back := AstroMath.vec_to_ra_dec(v)
		var sep := AstroMath.angular_separation_deg(pt.x, pt.y, back.x, back.y)
		_assert(sep < 1e-4, "RA/Dec roundtrip (%.2f, %.2f) err=%.6f deg" % [pt.x, pt.y, sep])

	# Local horizon Alt/Az roundtrip & 3D basis agreement
	var lat := 60.17
	var lon := 24.94
	var ut := 1732000000.0
	var aa := AstroMath.equatorial_to_altaz(83.822, -5.391, lat, lon, ut)
	var eq_back := AstroMath.altaz_to_equatorial(aa.x, aa.y, lat, lon, ut)
	var sep_aa := AstroMath.angular_separation_deg(83.822, -5.391, eq_back.x, eq_back.y)
	_assert(sep_aa < 1e-3, "Equatorial <-> Alt/Az roundtrip err=%.6f deg" % sep_aa)

	var h_basis := AstroMath.sky_dome_basis_for_local_horizon(lat, lon, ut)
	_assert(absf(h_basis.determinant() - 1.0) < 1e-4, "Local horizon 3D Basis is pure proper rotation (det=+1)")
	var j_m42 := AstroMath.ra_dec_to_vec(83.822, -5.391)
	var h_m42 := h_basis * j_m42
	var alt_from_basis := rad_to_deg(asin(clampf(h_m42.y, -1.0, 1.0)))
	var az_from_basis := AstroMath.wrap_deg_360(rad_to_deg(atan2(h_m42.x, -h_m42.z)))
	_assert(absf(alt_from_basis - aa.x) < 1e-3 and absf(AstroMath.wrap_deg_180(az_from_basis - aa.y)) < 1e-3,
		"3D Horizon Basis matches Alt/Az formula (Alt=%.2f, Az=%.2f)" % [alt_from_basis, az_from_basis])


func _test_optics() -> void:
	print("\n[2] OpticsCalculator (Fujifilm X-T3 + Canon 300mm f/2.8 + Viltrox 0.71x + Fuji 56mm)")
	var opt := OpticsCalculator.new()
	_assert(absf(opt.effective_focal_length_mm() - 213.0) < 0.01, "Default eff focal length = 213.0 mm")
	_assert(absf(opt.effective_f_number() - 1.988) < 0.01, "Default eff f-number = f/1.99")
	_assert(absf(opt.pixel_scale_arcsec() - 3.64) < 0.05, "Default pixel scale = %.2f\"/px" % opt.pixel_scale_arcsec())
	_assert(absf(opt.fov_x_deg() - 6.31) < 0.05 and absf(opt.fov_y_deg() - 4.19) < 0.05,
		"Default FoV = %.2f x %.2f deg" % [opt.fov_x_deg(), opt.fov_y_deg()])

	var px := opt.overlap_pct_to_px_x(20.0)
	var pct_back := opt.overlap_px_to_pct_x(px)
	_assert(absf(pct_back - 20.0) < 1e-3, "Overlap percent <-> pixel conversion roundtrip")

	# Switch to Fujifilm 56mm f/1.2 native (1.0x)
	opt.focal_length_mm = 56.0
	opt.f_number = 1.2
	opt.reducer_factor = 1.0
	_assert(absf(opt.fov_x_deg() - 23.70) < 0.15, "Fuji 56mm f/1.2 FoV X = %.2f deg" % opt.fov_x_deg())


func _test_catalogs() -> void:
	print("\n[3] CatalogLoader (HYG Stars + OpenNGC DSOs + Constellations)")
	var cat := CatalogLoader.new()
	cat.load_all()
	_assert(cat.stars.size() > 10000, "Loaded %d HYG stars" % cat.stars.size())
	_assert(cat.dsos.size() > 1000, "Loaded %d OpenNGC DSOs" % cat.dsos.size())
	_assert(cat.constellations.size() >= 88, "Loaded %d constellations" % cat.constellations.size())

	var r_m31 := cat.search_objects("M31", "Galaxies")
	_assert(r_m31.size() > 0 and str(r_m31[0]["id"]) == "M31", "Catalog search finds M31 Andromeda Galaxy")
	var r_sirius := cat.search_objects("Sirius", "Stars")
	_assert(r_sirius.size() > 0, "Catalog search finds Sirius")


func _test_mosaic_solver() -> void:
	print("\n[4] MosaicSolver (Paint, Angular Area, Manual, Projections, Hemisphere & Full Sky)")
	var opt := OpticsCalculator.new() # X-T3 + 300mm + 0.71x -> 6.31 x 4.19 deg

	# 4a. Painted 2D rectangle crossing the North Celestial Pole!
	var p_base := MosaicSolver.default_params()
	var s_vec := AstroMath.ra_dec_to_vec(30.0, 81.0)
	var e_vec := AstroMath.ra_dec_to_vec(225.0, 80.0)
	var painted := MosaicSolver.solve_painted_rectangle(s_vec, e_vec, opt, p_base, AstroMath.ra_dec_to_vec(120.0, 0.0))
	_assert(int(painted["panel_count"]) >= 4, "Painted polar rectangle produces %d panels without NaN" % int(painted["panel_count"]))
	for pn in painted["panels"]:
		_assert(not is_nan(float(pn["ra_deg"])) and not is_nan(float(pn["dec_deg"])), "Polar panel %s valid" % str(pn["id"]))
		break

	# 4b. Desired Angular Area 45 x 45 deg across projections
	var p45 := MosaicSolver.default_params()
	p45["sizing_mode"] = MosaicSolver.SizingMode.ANGULAR_AREA
	p45["desired_width_deg"] = 45.0
	p45["desired_height_deg"] = 45.0
	p45["projection"] = MosaicSolver.ProjectionMode.ROTATED_SPHERICAL
	var sol45 := MosaicSolver.solve(opt, p45)
	_assert(int(sol45["panel_count"]) > 50 and str(sol45["overlap_status"]) == "ok",
		"45x45 deg Rotated Spherical mosaic solved cleanly: %d panels" % int(sol45["panel_count"]))

	p45["projection"] = MosaicSolver.ProjectionMode.AZIMUTHAL_EQUIDISTANT
	var sol45_az := MosaicSolver.solve(opt, p45)
	_assert(int(sol45_az["panel_count"]) > 50, "45x45 deg Azimuthal Equidistant solved: %d panels" % int(sol45_az["panel_count"]))

	# 4c. Manual 3x4 grid with pixel overlap and individual panel override
	var pm := MosaicSolver.default_params()
	pm["sizing_mode"] = MosaicSolver.SizingMode.MANUAL_GRID
	pm["cols"] = 3
	pm["rows"] = 4
	pm["overlap_unit"] = "pixels"
	pm["min_overlap_px"] = 600.0
	pm["target_overlap_px"] = 800.0
	pm["max_overlap_px"] = 1400.0
	pm["panel_overrides"] = { "R2_C2": { "ra_deg": 85.0, "dec_deg": -4.0, "pa_deg": 25.0, "enabled": true } }
	var sol_m := MosaicSolver.solve(opt, pm)
	_assert(int(sol_m["panel_count"]) == 12, "Manual 3x4 grid has 12 panels")
	var found_ov := false
	for pn in sol_m["panels"]:
		if str(pn["id"]) == "R2_C2" and absf(float(pn["ra_deg"]) - 85.0) < 0.01 and bool(pn["custom_override"]):
			found_ov = true
	_assert(found_ov, "Individual panel override applied cleanly on R2_C2")

	# 4d. Full-Sky & Northern Hemisphere tiling with 56mm lens -> verify 100% spherical coverage!
	var opt56 := OpticsCalculator.new()
	opt56.focal_length_mm = 56.0
	opt56.f_number = 1.2
	opt56.reducer_factor = 1.0

	var p_hemi := MosaicSolver.default_params()
	p_hemi["sizing_mode"] = MosaicSolver.SizingMode.HEMISPHERE_NORTH
	p_hemi["min_overlap_pct"] = 12.0
	var sol_hemi := MosaicSolver.solve(opt56, p_hemi)
	var hemi_cov := _measure_sphere_coverage(sol_hemi["panels"], 0.0, 90.0)
	_assert(hemi_cov >= 0.995, "Northern Hemisphere (56mm, %d panels) coverage = %.2f%%" % [int(sol_hemi["panel_count"]), hemi_cov * 100.0])

	var p_full := MosaicSolver.default_params()
	p_full["sizing_mode"] = MosaicSolver.SizingMode.FULL_SKY
	p_full["min_overlap_pct"] = 12.0
	var sol_full := MosaicSolver.solve(opt56, p_full)
	var full_cov := _measure_sphere_coverage(sol_full["panels"], -90.0, 90.0)
	_assert(full_cov >= 0.995, "Full Sky 360x180 (56mm, %d panels) coverage = %.2f%%" % [int(sol_full["panel_count"]), full_cov * 100.0])


func _measure_sphere_coverage(panels: Array, dec_min: float, dec_max: float) -> float:
	## Deterministic Fibonacci-sphere sample test checking exact gnomonic containment in panels.
	var bases: Array[Dictionary] = []
	for p in panels:
		var b := AstroMath.local_sky_basis(float(p["ra_deg"]), float(p["dec_deg"]), float(p["pa_deg"]))
		b["hx"] = tan(deg_to_rad(float(p["fov_x_deg"]) * 0.5))
		b["hy"] = tan(deg_to_rad(float(p["fov_y_deg"]) * 0.5))
		bases.append(b)

	var total := 0
	var covered := 0
	var n_samples := 1200
	var golden := PI * (3.0 - sqrt(5.0))
	for i in range(n_samples):
		var z := 1.0 - (2.0 * float(i) + 1.0) / float(n_samples)
		var dec_d := rad_to_deg(asin(clampf(z, -1.0, 1.0)))
		if dec_d < dec_min or dec_d > dec_max:
			continue
		total += 1
		var ra_d := AstroMath.wrap_deg_360(rad_to_deg(float(i) * golden))
		var v := AstroMath.ra_dec_to_vec(ra_d, dec_d)
		var hit := false
		for b in bases:
			var denom := v.dot(b["forward"])
			if denom <= 0.0:
				continue
			var xi := v.dot(b["right"]) / denom
			var eta := v.dot(b["up"]) / denom
			if absf(xi) <= float(b["hx"]) and absf(eta) <= float(b["hy"]):
				hit = true
				break
		if hit:
			covered += 1
	return float(covered) / float(maxi(1, total))


func _test_healpix_equal_area() -> void:
	print("\n[5] HEALPix Equal-Area Sky Map Projection (Max 2\"/px & Zero Polar Narrowing)")
	var s8 := Healpix.pixel_scale_arcsec_for_order(Healpix.MAX_ORDER)
	_assert(absf(s8 - 2.0) < 0.01, "HEALPix Order 8 native scale = %.4f\"/px (exact 2\" cap)" % s8)

	# Forward <-> Inverse roundtrip across equator, RA=0 seam, and poles
	var test_pts := [
		Vector2(0.1, 0.0), Vector2(359.9, 0.0), Vector2(83.82, -5.39),
		Vector2(45.0, 41.8), Vector2(180.0, 85.0), Vector2(275.0, 89.5),
		Vector2(15.0, -88.0), Vector2(310.0, -45.0),
	]
	for pt in test_pts:
		var fuv := Healpix.radec_to_face_uv(pt.x, pt.y)
		var back := Healpix.face_uv_to_radec(int(fuv["face"]), float(fuv["u"]), float(fuv["v"]))
		var err_arcsec := AstroMath.angular_separation_deg(pt.x, pt.y, back.x, back.y) * 3600.0
		_assert(err_arcsec < 0.2, "HEALPix roundtrip (%.1f, %.1f) face=%d err=%.4f\"" % [pt.x, pt.y, int(fuv["face"]), err_arcsec])

	# Empirically prove EQUAL SOLID AREA from Equator (face 4) to North Pole (face 0, u=0.95, v=0.95)!
	var du := 0.002
	var area_eq := _healpix_patch_area_sr(4, 0.5, 0.5, du)
	var area_mid := _healpix_patch_area_sr(0, 0.5, 0.5, du)
	var area_pole := _healpix_patch_area_sr(0, 0.96, 0.96, du) # Dec ~ +88 deg!
	var ratio_mid := area_mid / area_eq
	var ratio_pole := area_pole / area_eq
	_assert(absf(ratio_mid - 1.0) < 0.005 and absf(ratio_pole - 1.0) < 0.005,
		"Equal-Area check: Mid/Eq=%.5f, Pole(+88°)/Eq=%.5f (zero polar pixel narrowing!)" % [ratio_mid, ratio_pole])


func _healpix_patch_area_sr(face: int, u: float, v: float, du: float) -> float:
	var p00 := Healpix.face_uv_to_vec(face, u, v)
	var p10 := Healpix.face_uv_to_vec(face, u + du, v)
	var p01 := Healpix.face_uv_to_vec(face, u, v + du)
	var p11 := Healpix.face_uv_to_vec(face, u + du, v + du)
	return 0.5 * (p10 - p00).cross(p11 - p00).length() + 0.5 * (p11 - p00).cross(p01 - p00).length()


func _test_serializer_and_nina() -> void:
	print("\n[6] Skyframes .json + N.I.N.A. Advanced Sequencer .json Export & Roundtrip Import")
	var opt := OpticsCalculator.new()
	var p := MosaicSolver.default_params()
	p["name"] = "Orion M42 Test"
	p["cols"] = 2
	p["rows"] = 2
	var plan := MosaicSolver.solve(opt, p)

	var tmp_dir := ProjectSettings.globalize_path("user://test_exports")
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	# Native Skyframes JSON roundtrip
	var sf_path := tmp_dir.path_join("orion_test.skyframes.json")
	var res_sf := MosaicSerializer.export_skyframes_json(plan, sf_path)
	_assert(bool(res_sf["ok"]) and FileAccess.file_exists(sf_path), "Exported Skyframes .json")
	var imp_sf := MosaicSerializer.import_mosaic_json(sf_path, opt)
	_assert(bool(imp_sf["ok"]) and int(imp_sf["plan"]["panel_count"]) == 4, "Imported Skyframes .json roundtrip (4 panels)")

	# N.I.N.A. Advanced Sequencer JSON export + negative declination check + roundtrip import
	var nina_path := tmp_dir.path_join("orion_test.nina.json")
	var res_nina := MosaicSerializer.export_nina_json(plan, nina_path)
	_assert(bool(res_nina["ok"]) and FileAccess.file_exists(nina_path), "Exported N.I.N.A. Advanced Sequencer .json")
	var nina_raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(nina_path))
	var first_item: Dictionary = nina_raw["Items"]["$values"][0]
	var ic: Dictionary = first_item["Target"]["InputCoordinates"]
	_assert(bool(ic["NegativeDec"]) == true and int(ic["DecDegrees"]) >= 0,
		"N.I.N.A. NegativeDec=true with non-negative DecDegrees=%d for southern M42" % int(ic["DecDegrees"]))
	var imp_nina := MosaicSerializer.import_mosaic_json(nina_path, opt)
	_assert(bool(imp_nina["ok"]) and int(imp_nina["plan"]["panel_count"]) == 4,
		"Imported N.I.N.A. Advanced Sequencer .json roundtrip (4 panels)")
	var orig_p0: Dictionary = plan["panels"][0]
	var imp_p0: Dictionary = imp_nina["plan"]["panels"][0]
	var sep := AstroMath.angular_separation_deg(orig_p0["ra_deg"], orig_p0["dec_deg"], imp_p0["ra_deg"], imp_p0["dec_deg"])
	_assert(sep < 0.002, "N.I.N.A. panel 0 coordinate roundtrip accuracy = %.5f deg" % sep)


func _test_live_astap_plate_solve() -> void:
	print("\n[7] Live Local ASTAP Plate Solve & WCS Orientation Empirical Test")
	var exe := AstapSolver.find_astap_executable()
	if exe == "":
		print("  [SKIP] ASTAP executable not found on this machine.")
		return
	print("  Found ASTAP: ", exe)

	# Synthesize a crisp 1200x800 starfield PNG of Orion (center RA=83.82, Dec=-5.39, 18x12 deg)
	# using real HYG stars so local ASTAP solves it quickly against its real star database!
	var cat := CatalogLoader.new()
	cat.load_all()
	var w := 1600
	var h := 1200
	var fov_y_deg := 14.0
	var deg_per_px := fov_y_deg / float(h)
	var center_ra := 83.82
	var center_dec := -5.39
	var b := AstroMath.local_sky_basis(center_ra, center_dec, 0.0) # North Up, East Left

	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.02, 0.02, 0.03))
	var test_bright_stars: Array[Dictionary] = []

	for s in cat.stars:
		var ra := float(s[0])
		var dec := float(s[1])
		var mag := float(s[2])
		var v := AstroMath.ra_dec_to_vec(ra, dec)
		var denom := v.dot(b["forward"])
		if denom <= 0.5:
			continue
		# Standard camera image: +X right (West = -East), +Y down (South = -North)
		var xi_east_deg := rad_to_deg(v.dot(b["east"]) / denom)
		var eta_north_deg := rad_to_deg(v.dot(b["north"]) / denom)
		var px_x := float(w) * 0.5 - xi_east_deg / deg_per_px # East is LEFT (-x)
		var px_y := float(h) * 0.5 - eta_north_deg / deg_per_px # North is UP (-y in top-down PNG)
		if px_x < 10.0 or px_x >= float(w - 10) or px_y < 10.0 or px_y >= float(h - 10):
			continue

		var peak := clampf(pow(10.0, -0.25 * (mag - 2.0)), 0.18, 1.0)
		var sigma := clampf(2.4 - mag * 0.16, 1.15, 2.5)
		var r_i := int(ceil(sigma * 3.5))
		var cx := int(round(px_x))
		var cy := int(round(px_y))
		for dy in range(-r_i, r_i + 1):
			for dx in range(-r_i, r_i + 1):
				var ix := cx + dx
				var iy := cy + dy
				if ix >= 0 and ix < w and iy >= 0 and iy < h:
					var d2 := (float(ix) - px_x) * (float(ix) - px_x) + (float(iy) - px_y) * (float(iy) - px_y)
					var val := peak * exp(-d2 / (2.0 * sigma * sigma))
					var prev := img.get_pixel(ix, iy)
					var nv := clampf(prev.r + val, 0.0, 1.0)
					img.set_pixel(ix, iy, Color(nv, nv, nv))

		if mag < 4.5:
			test_bright_stars.append({ "ra": ra, "dec": dec, "px_x": px_x, "px_y_top": px_y, "name": str(s[4]) })

	var tmp_dir := ProjectSettings.globalize_path("user://test_astap")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var png_path := tmp_dir.path_join("synthetic_orion.png")
	img.save_png(png_path)

	var wcs := AstapSolver.solve_image_sync(png_path, fov_y_deg, exe, 180.0)
	_assert(bool(wcs.get("ok", false)), "Live ASTAP solved synthetic Orion PNG! (%s)" % str(wcs.get("error", "OK")))
	if not bool(wcs.get("ok", false)):
		return

	var center_sep := AstroMath.angular_separation_deg(center_ra, center_dec, float(wcs["crval1"]), float(wcs["crval2"]))
	_assert(center_sep < 0.15, "ASTAP solved center RA=%.3f Dec=%.3f (err=%.4f deg)" % [float(wcs["crval1"]), float(wcs["crval2"]), center_sep])

	# Empirically verify Y-axis orientation using bright stars in the PNG!
	wcs["width"] = w
	wcs["height"] = h
	var max_err_bottom := 0.0
	var max_err_top := 0.0
	for bs in test_bright_stars:
		var x_f := float(bs["px_x"]) + 1.0
		var y_f_bottom := float(h) - float(bs["px_y_top"]) # Bottom-left FITS convention
		var y_f_top := float(bs["px_y_top"]) + 1.0         # Top-left convention
		var v_bot := AstapSolver.wcs_pixel_to_vec(wcs, x_f, y_f_bottom)
		var v_top := AstapSolver.wcs_pixel_to_vec(wcs, x_f, y_f_top)
		var rd_bot := AstroMath.vec_to_ra_dec(v_bot)
		var rd_top := AstroMath.vec_to_ra_dec(v_top)
		max_err_bottom = maxf(max_err_bottom, AstroMath.angular_separation_deg(bs["ra"], bs["dec"], rd_bot.x, rd_bot.y))
		max_err_top = maxf(max_err_top, AstroMath.angular_separation_deg(bs["ra"], bs["dec"], rd_top.x, rd_top.y))

	print("  Empirical PNG star alignment check (%d bright stars): y_bottom_err=%.4f deg, y_top_err=%.4f deg" % [
		test_bright_stars.size(), max_err_bottom, max_err_top
	])
	_assert(max_err_bottom < 0.05, "ASTAP FITS bottom-left Y convention aligns every PNG star within <0.05 deg (actual=%.4f deg)" % max_err_bottom)

	# Verify installed star database detection & false-positive sheared WCS rejection
	var dbs := AstapSolver.detect_installed_databases(exe)
	_assert(dbs.size() >= 1, "Detected ASTAP star databases: %s" % ", ".join(dbs).to_upper())

	var bogus_sheared := "PLTSOLVD=T\nCRPIX1=500\nCRPIX2=500\nCRVAL1=120.0\nCRVAL2=-30.0\nCD1_1=0.004\nCD1_2=0.0038\nCD2_1=0.001\nCD2_2=0.002\n"
	var bogus_res := AstapSolver.parse_wcs_text(bogus_sheared, 1000, 1000)
	_assert(not bool(bogus_res.get("ok", false)), "parse_wcs_text rejects false-positive sheared WCS matrix (%s)" % str(bogus_res.get("error", "")))

	# Verify all 5 real astrophotography test images across BOTH hemispheres (rough guided placement: +4..5 deg off, +25% FoV off!)
	var real_cases := [
		{ "file": "antares_region_overdrive_small.jpg", "ra": 246.65, "dec": -25.99, "fov": 4.74 },
		{ "file": "eta_carinae_small.jpg",              "ra": 160.33, "dec": -59.45, "fov": 4.72 },
		{ "file": "LMC.jpg",                            "ra":  81.63, "dec": -69.12, "fov": 4.73 },
		{ "file": "m45_r2.jpg",                         "ra":  56.62, "dec":  24.13, "fov": 1.81 },
		{ "file": "pazoom3a.jpg",                       "ra": 312.92, "dec":  44.93, "fov": 4.62 },
	]
	for rc in real_cases:
		var rp := ProjectSettings.globalize_path("res://images/TestImages/" + str(rc["file"]))
		if not FileAccess.file_exists(rp):
			continue
		var rough_opts := {
			"search_mode": "region",
			"hint_ra_deg": AstroMath.wrap_deg_360(float(rc["ra"]) + 3.5),
			"hint_dec_deg": clampf(float(rc["dec"]) + 2.5, -89.0, 89.0),
			"hint_radius_deg": 25.0,
		}
		var rwcs := AstapSolver.solve_image_sync(rp, float(rc["fov"]) * 1.25, exe, 25.0, rough_opts)
		var rok := bool(rwcs.get("ok", false))
		var rsep := AstroMath.angular_separation_deg(float(rc["ra"]), float(rc["dec"]), float(rwcs.get("crval1", 0.0)), float(rwcs.get("crval2", 0.0))) if rok else 999.0
		_assert(rok and rsep < 0.5, "Real image %s solved via rough guided hint (err=%.3f deg, %.2fs)" % [
			str(rc["file"]), rsep, float(rwcs.get("elapsed_sec", 0.0))
		])


func _test_solar_lunar_and_locations() -> void:
	print("\n[8] Solar/Lunar Ephemeris & Enriched Remote Observatories")
	# June Solstice 2026-06-21 12:00 UTC -> subsolar lat near +23.4 deg, lon near 0 deg
	var t_solstice := float(Time.get_unix_time_from_datetime_dict({
		"year": 2026, "month": 6, "day": 21, "hour": 12, "minute": 0, "second": 0
	}))
	var sub_sol := AstroMath.subsolar_latlon(t_solstice)
	_assert(absf(sub_sol.x - 23.44) < 0.35 and absf(sub_sol.y) < 3.0,
		"June Solstice 12:00 UTC subsolar point = (%.2f°, %.2f°)" % [sub_sol.x, sub_sol.y])

	# March Equinox 2026-03-20 12:00 UTC -> subsolar lat near 0 deg
	var t_eq := float(Time.get_unix_time_from_datetime_dict({
		"year": 2026, "month": 3, "day": 20, "hour": 12, "minute": 0, "second": 0
	}))
	var sub_eq := AstroMath.subsolar_latlon(t_eq)
	_assert(absf(sub_eq.x) < 0.8, "March Equinox subsolar lat = %.2f° (near 0°)" % sub_eq.x)

	# Lunar phase info validity
	var m_info := AstroMath.moon_phase_info(t_solstice)
	var illum := float(m_info["illumination"])
	var age := float(m_info["age_days"])
	_assert(illum >= 0.0 and illum <= 1.0 and age >= 0.0 and age <= 29.6 and str(m_info["phase_name"]) != "",
		"Moon ephemeris valid: %s (%d%%, age %.1fd)" % [str(m_info["phase_name"]), int(m_info["illumination_pct"]), age])

	# Enriched observatories & Remote Observatories dataset
	var lm := LocationManager.new()
	lm.load_locations()
	var remote_cnt := 0
	var enriched_cnt := 0
	for loc in lm.locations:
		if bool(loc.get("remote_hosting", false)):
			remote_cnt += 1
		if int(loc.get("bortle", 0)) > 0 and str(loc.get("description", "")) != "":
			enriched_cnt += 1
	_assert(lm.locations.size() >= 30 and remote_cnt >= 8 and enriched_cnt >= 30,
		"Locations enriched: %d total (%d remote observatories, %d with Bortle/description)" % [
			lm.locations.size(), remote_cnt, enriched_cnt
		])


func _test_i18n_and_settings() -> void:
	print("\n[9] Localization (English & Finnish) & SettingsManager Persistence")
	var langs := I18n.get_available_languages()
	var codes: Array[String] = []
	for l in langs:
		codes.append(str(l["code"]))
	_assert(codes.has("en") and codes.has("fi"), "Available locales include English ('en') & Finnish ('fi'): " + str(codes))

	I18n.set_language("fi")
	_assert(I18n.t("orb.settings") == "Asetukset" and I18n.t("orb.loupe") == "Rajausluuppi" and I18n.t("orb.planner") == "Mosaiikkisuunnittelija",
		"Finnish localization active (%s / %s / %s)" % [I18n.t("orb.planner"), I18n.t("orb.settings"), I18n.t("orb.loupe")])

	I18n.set_language("en")
	_assert(I18n.t("orb.settings") == "Settings" and I18n.t("orb.loupe") == "Framing Loupe",
		"English localization restored (%s / %s)" % [I18n.t("orb.settings"), I18n.t("orb.loupe")])

	var sm := SettingsManager.new()
	sm.reset_to_defaults()
	sm.apply_patch({
		"language": "fi",
		"appearance": { "color_scheme": "beholder_brass", "font_family": "serif", "font_scale": 1.15 },
		"modules": { "astap": false },
		"integrations": { "google_drive_enabled": true, "google_drive_folder": "MyAstroSync" },
	})
	var sm2 := SettingsManager.new()
	sm2.load_settings()
	var roundtrip_ok := (
		str(sm2.data["language"]) == "fi"
		and str((sm2.data["appearance"] as Dictionary)["color_scheme"]) == "beholder_brass"
		and str((sm2.data["appearance"] as Dictionary)["font_family"]) == "serif"
		and bool((sm2.data["modules"] as Dictionary)["astap"]) == false
		and bool((sm2.data["integrations"] as Dictionary)["google_drive_enabled"]) == true
	)
	_assert(roundtrip_ok, "SettingsManager JSON persistence roundtrip verified across language/theme/modules/integrations")
	# Restore clean defaults so user starts fresh in English/Deep Space
	sm2.reset_to_defaults()


func _test_user_profiles_isolation() -> void:
	print("\n[10] Local User Profiles & Strict Per-User Settings / Auth / Skymap Isolation")
	var mgr := UserProfileManager.new()
	mgr.load_registry()
	var prev_last_id := mgr.last_active_user_id

	# Create two separate local users: Alice (custom uploaded avatar) & Bob (preset avatar)
	var custom_icon := "res://images/beholder_app_icon.png"
	var alice := mgr.create_user("Test Alice", "beholder_emblem", custom_icon, false)
	var bob := mgr.create_user("Test Bob", "aurora_emerald", "", false)
	var alice_id := str(alice["id"])
	var bob_id := str(bob["id"])

	# Verify both profile avatars were saved as crisp 256x256 circular PNGs
	var alice_av := Image.new()
	var bob_av := Image.new()
	var av_ok := (
		alice_av.load(ProjectSettings.globalize_path(mgr.get_avatar_path(alice_id))) == OK
		and bob_av.load(ProjectSettings.globalize_path(mgr.get_avatar_path(bob_id))) == OK
		and alice_av.get_width() == 256 and alice_av.get_height() == 256
		and bob_av.get_width() == 256 and bob_av.get_height() == 256
		and alice_av.get_pixel(0, 0).a < 0.05 # Transparent circular corner mask!
	)
	_assert(av_ok and bool(alice["has_custom_avatar"]) == true,
		"Profile pictures generated & masked cleanly (256x256 circular PNG for custom & preset avatars)")

	# Save completely distinct settings AND 3rd-party credentials for Alice vs Bob
	var sm_a := SettingsManager.new()
	sm_a.set_storage_paths(mgr.get_settings_path(alice_id), mgr.get_credentials_path(alice_id))
	sm_a.load_settings()
	sm_a.apply_patch({
		"language": "fi",
		"appearance": { "color_scheme": "beholder_brass" },
		"integrations": {
			"astrometry_enabled": true,
			"astrometry_api_key": "ALICE_ASTRO_SECRET_KEY",
			"nina_api_enabled": true,
			"nina_api_token": "ALICE_NINA_TOKEN_123",
			"google_drive_enabled": true,
			"google_drive_account": "alice@astro.fi",
			"google_drive_folder": "Alice_Astro_Backup",
		},
	})

	var sm_b := SettingsManager.new()
	sm_b.set_storage_paths(mgr.get_settings_path(bob_id), mgr.get_credentials_path(bob_id))
	sm_b.load_settings()
	sm_b.apply_patch({
		"language": "en",
		"appearance": { "color_scheme": "night_vision" },
		"integrations": {
			"astrometry_enabled": true,
			"astrometry_api_key": "BOB_ASTRO_SECRET_KEY",
			"nina_api_enabled": true,
			"nina_api_token": "BOB_NINA_TOKEN_999",
			"google_drive_enabled": true,
			"google_drive_account": "bob@stars.org",
			"google_drive_folder": "Bob_Mosaics",
		},
	})

	# Verify secrets are NEVER stored in settings.json — strictly inside each user's credentials.json!
	var alice_settings_raw := FileAccess.get_file_as_string(mgr.get_settings_path(alice_id))
	var alice_creds_raw := FileAccess.get_file_as_string(mgr.get_credentials_path(alice_id))
	var secrets_split_ok := (
		not alice_settings_raw.contains("ALICE_ASTRO_SECRET_KEY")
		and not alice_settings_raw.contains("ALICE_NINA_TOKEN_123")
		and not alice_settings_raw.contains("alice@astro.fi")
		and alice_creds_raw.contains("ALICE_ASTRO_SECRET_KEY")
		and alice_creds_raw.contains("ALICE_NINA_TOKEN_123")
		and alice_creds_raw.contains("alice@astro.fi")
	)
	_assert(secrets_split_ok, "Sensitive 3rd-party API keys & Google Drive account stored strictly in isolated credentials.json (not settings.json)")

	# Reload both users fresh and confirm zero cross-contamination
	var sm_a2 := SettingsManager.new()
	sm_a2.set_storage_paths(mgr.get_settings_path(alice_id), mgr.get_credentials_path(alice_id))
	sm_a2.load_settings()
	var sm_b2 := SettingsManager.new()
	sm_b2.set_storage_paths(mgr.get_settings_path(bob_id), mgr.get_credentials_path(bob_id))
	sm_b2.load_settings()
	var isolated_cfg_ok := (
		str(sm_a2.data["language"]) == "fi"
		and str((sm_a2.data["integrations"] as Dictionary)["astrometry_api_key"]) == "ALICE_ASTRO_SECRET_KEY"
		and str((sm_a2.data["integrations"] as Dictionary)["google_drive_account"]) == "alice@astro.fi"
		and str(sm_b2.data["language"]) == "en"
		and str((sm_b2.data["integrations"] as Dictionary)["astrometry_api_key"]) == "BOB_ASTRO_SECRET_KEY"
		and str((sm_b2.data["integrations"] as Dictionary)["google_drive_account"]) == "bob@stars.org"
	)
	_assert(isolated_cfg_ok, "Per-user Settings & 3rd-party Auths strictly isolated between Alice and Bob")

	# Verify Observation Locations, Optics, Canvas Layers & Skymap tile roots are strictly per-user
	var lm_a := LocationManager.new()
	lm_a.set_storage_path(mgr.get_locations_path(alice_id))
	lm_a.load_locations()
	lm_a.add_location("Alice Secret Dark Ridge", 68.90, 27.02, "Custom")

	var lm_b := LocationManager.new()
	lm_b.set_storage_path(mgr.get_locations_path(bob_id))
	lm_b.load_locations()
	var bob_sees_alice_loc := false
	for loc in lm_b.locations:
		if str(loc["name"]) == "Alice Secret Dark Ridge":
			bob_sees_alice_loc = true
	_assert(not bob_sees_alice_loc and mgr.get_skymap_dir(alice_id) != mgr.get_skymap_dir(bob_id),
		"Observation locations & private HEALPix sky map directories strictly isolated per user")

	# Verify profile rename & clean deletion removes user directory
	mgr.update_user(alice_id, "Alice Renamed")
	_assert(str(mgr.get_user_by_id(alice_id).get("name", "")) == "Alice Renamed", "User profile rename persisted cleanly")
	var alice_dir_abs := ProjectSettings.globalize_path(mgr.get_user_dir(alice_id))
	mgr.delete_user(alice_id)
	mgr.delete_user(bob_id)
	mgr.last_active_user_id = prev_last_id
	mgr.save_registry()
	_assert(not DirAccess.dir_exists_absolute(alice_dir_abs), "Deleting user profile cleanly removes isolated profile directory")


func _test_nina_sequence_editor_and_plugins() -> void:
	print("\n[11] N.I.N.A. 3.x Sequence Builder, Plugins, Bulk Sync & Tall Stretching Editor Popup")
	var opt := OpticsCalculator.new()
	var p := MosaicSolver.default_params()
	p["name"] = "Cygnus Loop Mosaic"
	p["center_ra_deg"] = 312.9
	p["center_dec_deg"] = 30.7
	p["pa_deg"] = 37.5
	p["cols"] = 2
	p["rows"] = 2
	var plan := MosaicSolver.solve(opt, p)

	# 1. Verify "Save Simple" produces N.I.N.A. 3.x ready-to-run DSO containers (Annotation + CenterAndRotate + SmartExposure)
	var simple_json := MosaicSerializer.build_nina_advanced_sequencer_dict(plan, "simple")
	_assert(str(simple_json.get("$type", "")) == "NINA.Sequencer.Container.SequentialContainer, NINA.Sequencer",
		"Save Simple root uses N.I.N.A. 3.x SequentialContainer assembly type")
	var simple_panels: Array = simple_json["Items"]["$values"]
	_assert(simple_panels.size() == 4, "Save Simple has 4 DeepSkyObjectContainer panels")
	var dso0: Dictionary = simple_panels[0]
	var tgt0: Dictionary = dso0["Target"]
	_assert(
		str(tgt0.get("$type", "")) == "NINA.Astrometry.InputTarget, NINA.Astrometry"
		and not tgt0.has("Rotation")
		and absf(float(tgt0["PositionAngle"]) - float(plan["panels"][0]["pa_deg"])) < 0.11,
		"DSO InputTarget uses NINA.Astrometry + PositionAngle (no deprecated Rotation inversion)"
	)
	var dso0_items: Array = dso0["Items"]["$values"]
	_assert(
		dso0_items.size() == 3
		and str(dso0_items[1]["$type"]).contains("CenterAndRotate")
		and str(dso0_items[2]["$type"]).contains("SmartExposure"),
		"Save Simple panel includes Annotation + CenterAndRotate + SmartExposure"
	)
	# Verify SmartExposure has mandatory N.I.N.A. 3.x 4-part internal layout (SwitchFilter, TakeExposure, LoopCondition, DitherAfterExposures)
	var se0: Dictionary = dso0_items[2]
	var se_items: Array = se0["Items"]["$values"]
	var se_conds: Array = se0["Conditions"]["$values"]
	var se_trigs: Array = se0["Triggers"]["$values"]
	_assert(
		se_items.size() == 2
		and str(se_items[0]["$type"]).contains("SwitchFilter")
		and str(se_items[1]["$type"]).contains("TakeExposure")
		and se_conds.size() == 1 and str(se_conds[0]["$type"]).contains("LoopCondition")
		and se_trigs.size() == 1 and str(se_trigs[0]["$type"]).contains("DitherAfterExposures"),
		"SmartExposure compiles with mandatory N.I.N.A. 3.x SwitchFilter + TakeExposure + LoopCondition + DitherAfterExposures"
	)

	# 2. Verify EVERY addable block, condition, and trigger (including Sequencer Powerups, Hocus Focus, Ground Station) compiles & parses
	var full_tree := NinaSequenceBuilder.build_sequence_from_plan(plan, "full_sho")
	var start_area: Dictionary = full_tree["items"][0]
	var target_area: Dictionary = full_tree["items"][1]
	var end_area: Dictionary = full_tree["items"][2]
	_assert(
		str(full_tree["type_id"]) == "SequenceRootContainer"
		and str(start_area["type_id"]) == "StartAreaContainer"
		and str(target_area["type_id"]) == "TargetAreaContainer"
		and str(end_area["type_id"]) == "EndAreaContainer",
		"Full sequence builds SequenceRootContainer -> Start / Target / End areas"
	)

	var all_block_ids := NinaSequenceBuilder.get_addable_block_ids("all")
	var all_cond_ids := NinaSequenceBuilder.get_all_condition_ids()
	var all_trig_ids := NinaSequenceBuilder.get_all_trigger_ids()
	var sandbox_cont := NinaSequenceBuilder.create_block("SequentialContainer", {}, "All Blocks Sandbox")
	for bid in all_block_ids:
		(sandbox_cont["items"] as Array).append(NinaSequenceBuilder.create_block(bid))
	for cid in all_cond_ids:
		(sandbox_cont["conditions"] as Array).append(NinaSequenceBuilder.create_condition(cid))
	for tid in all_trig_ids:
		(sandbox_cont["triggers"] as Array).append(NinaSequenceBuilder.create_trigger(tid))
	(end_area["items"] as Array).append(sandbox_cont)

	var compiled_all := NinaSequenceBuilder.compile_to_nina_dict(full_tree)
	var json_str := JSON.stringify(compiled_all, "  ")
	var reparsed = JSON.parse_string(json_str)
	_assert(
		typeof(reparsed) == TYPE_DICTIONARY
		and json_str.contains("WhenPlugin.When.OnceSafe, WhenPlugin")
		and json_str.contains("Joko.NINA.Plugins.HocusFocus")
		and json_str.contains("DaleGhent.NINA.GroundStation.SendToPushover.SendToPushover"),
		"Compiled all %d blocks + %d conditions + %d triggers (incl. Powerups, Hocus Focus & Ground Station) to valid JSON" % [
			all_block_ids.size(), all_cond_ids.size(), all_trig_ids.size()
		]
	)
	var tree_roundtrip := NinaSequenceBuilder.parse_nina_dict_to_tree(reparsed as Dictionary)
	_assert(str(tree_roundtrip.get("type_id", "")) == "SequenceRootContainer", "Parsed full N.I.N.A. 3.x JSON back into editable tree")

	# 3. Verify "Apply to All Panels" bulk sync propagates customized blocks/conditions/triggers while preserving per-panel RA/Dec/PA
	var sync_tree := NinaSequenceBuilder.build_sequence_from_plan(plan, "full_osc")
	var dso_list: Array = sync_tree["items"][1]["items"]
	var p0_node: Dictionary = dso_list[0]
	var p3_node: Dictionary = dso_list[3]
	var p3_orig_ra := float(p3_node["target"]["ra_deg"])
	var p3_orig_dec := float(p3_node["target"]["dec_deg"])
	(p0_node["conditions"] as Array).append(NinaSequenceBuilder.create_condition("AltitudeCondition", { "Offset": 24.0 }))
	(p0_node["triggers"] as Array).append(NinaSequenceBuilder.create_trigger("CenterAfterDriftTrigger", { "DistanceArcMinutes": 1.5 }))
	(p0_node["items"] as Array).append(NinaSequenceBuilder.create_block("GS_SendToPushover", { "Message": "Panel finished!" }))
	var synced_cnt := NinaSequenceBuilder.apply_panel_to_all_dso_panels(sync_tree, str(p0_node["uid"]))
	var p3_items: Array = p3_node["items"]
	var p3_last_tid := str((p3_items[p3_items.size() - 1] as Dictionary).get("type_id", ""))
	var p3_cr_ra := float((p3_items[1] as Dictionary)["params"]["RA_deg"])
	_assert(
		synced_cnt == 3
		and (p3_node["conditions"] as Array).size() == (p0_node["conditions"] as Array).size()
		and p3_last_tid == "GS_SendToPushover"
		and absf(float(p3_node["target"]["ra_deg"]) - p3_orig_ra) < 1e-4
		and absf(float(p3_node["target"]["dec_deg"]) - p3_orig_dec) < 1e-4
		and absf(p3_cr_ra - p3_orig_ra) < 1e-4,
		"Apply to All Panels synced blocks/conditions/triggers across 3 sibling panels while preserving per-panel sky coordinates"
	)

	# Verify exported full sequence also roundtrip-imports into Skyframes canvas via MosaicSerializer.import_mosaic_json
	var tmp_dir := ProjectSettings.globalize_path("user://test_exports")
	var full_export_p := tmp_dir.path_join("cygnus_full_edited.nina.json")
	var exp_res := MosaicSerializer.export_nina_sequence_tree(sync_tree, "Cygnus_Edited", full_export_p)
	var imp_full := MosaicSerializer.import_mosaic_json(full_export_p, opt)
	_assert(
		bool(exp_res["ok"]) and bool(imp_full["ok"]) and int(imp_full["plan"]["panel_count"]) == 4,
		"Full edited Start/Target/End N.I.N.A. sequence exports and imports 4 mosaic panels cleanly"
	)

	# 4. Verify UI: "Save N.I.N.A." button -> Choice Popup ("Save Simple" / "Edit N.I.N.A. Sequence") -> Stretching Editor Popup
	I18n.set_language("en")
	var ui := PlannerUI.new()
	root.add_child(ui)
	await process_frame
	ui.sync_plan(plan)
	ui.apply_localization()
	_assert(ui._save_nina_btn != null and ui._save_nina_btn.text == "Save N.I.N.A.",
		"Mosaic Planner button displays 'Save N.I.N.A.'")
	ui.open_nina_save_options({})
	await process_frame
	_assert(
		ui._nina_choice_popup != null and ui._nina_choice_popup.visible
		and ui._nina_simple_btn.text.contains("Save Simple")
		and ui._nina_edit_btn.text.contains("Edit N.I.N.A. Sequence"),
		"Clicking Save N.I.N.A. opens choice popup with 'Save Simple' and 'Edit N.I.N.A. Sequence'"
	)
	ui._nina_choice_popup.visible = false
	ui.open_nina_sequence_editor(plan)
	await process_frame
	await process_frame
	var expanded_h := ui._nina_editor.compute_desired_height_px()
	ui._nina_editor._set_expanded_recursive(ui._nina_editor.get_sequence_tree(), false, true)
	ui._nina_editor._rebuild_tree_ui()
	await process_frame
	await process_frame
	var collapsed_h := ui._nina_editor.compute_desired_height_px()
	_assert(
		ui._nina_editor.visible and expanded_h > collapsed_h and expanded_h >= 900,
		"N.I.N.A. Sequence Editor popup stretches vertically with sequence length (expanded=%dpx > collapsed=%dpx)" % [expanded_h, collapsed_h]
	)
	root.remove_child(ui)
	ui.free()
