class_name AstapSolver
extends RefCounted

## Local ASTAP plate-solving wrapper, FITS WCS parser/evaluator, and image/FITS loader.

const DEFAULT_ASTAP_PATHS := [
	"C:/Program Files/astap/astap_cli.exe",
	"C:/Program Files/astap/astap.exe",
	"C:/Program Files (x86)/astap/astap_cli.exe",
]


static func find_astap_executable(custom_path: String = "") -> String:
	if custom_path != "" and FileAccess.file_exists(custom_path):
		return custom_path
	for p in DEFAULT_ASTAP_PATHS:
		if FileAccess.file_exists(p):
			return p
	return ""


static func detect_installed_databases(astap_exe: String) -> Array[String]:
	## Detects installed ASTAP star databases (D80, D50, D20, D05, G05, W08) next to astap_cli.exe.
	var found: Array[String] = []
	if astap_exe == "":
		return found
	var dir_path := astap_exe.get_base_dir()
	var d := DirAccess.open(dir_path)
	if d == null:
		return found
	var prefixes := ["d80", "d50", "d20", "d05", "g05", "w08"]
	var seen := {}
	d.list_dir_begin()
	while true:
		var fn := d.get_next()
		if fn == "":
			break
		if d.current_is_dir():
			continue
		var fl := fn.to_lower()
		for pref in prefixes:
			if not seen.has(pref) and fl.begins_with(pref + "_"):
				seen[pref] = true
				found.append(pref)
				break
		if seen.size() == prefixes.size():
			break
	d.list_dir_end()
	# Return in canonical order
	var ordered: Array[String] = []
	for pref in prefixes:
		if seen.has(pref):
			ordered.append(pref)
	return ordered


static func _pick_db_for_fov(fov_deg: float, installed_dbs: Array[String], prefer_wide_window: bool = true) -> String:
	## Picks the optimal installed ASTAP database for a given vertical FoV (degrees).
	## Crucial insight: D80 caps its search square at 5.14 deg, hurting overlap for 2.3-9.5 deg
	## telephoto/cropped lenses, whereas G05 supports up to 9.5 deg search windows (Oversize 2.0)!
	if fov_deg <= 0.01:
		return ""
	if fov_deg >= 2.3 and fov_deg <= 10.5:
		if prefer_wide_window and installed_dbs.has("g05"):
			return "g05"
	if fov_deg < 2.3:
		for db in ["d80", "d50", "d20", "d05"]:
			if installed_dbs.has(db):
				return db
	return ""


static func _build_solve_passes(
	fov_hint_deg: float,
	exif_fov_y: float,
	optics_fov_y: float,
	img_w: int,
	img_h: int,
	search_mode: String,
	ra_hours: float,
	spd_deg: float,
	radius_deg: float,
	installed_dbs: Array[String]
) -> Array[Dictionary]:
	## Builds a deduplicated, empirically tuned multi-stage ASTAP CLI pass plan.
	## Works across BOTH hemispheres, handles cropped/unknown lenses, and solves stretched
	## processed astrophotography JPEGs/PNGs as well as linear FITS frames.
	var passes: Array[Dictionary] = []
	var seen_keys := {}
	var min_dim := mini(img_w, img_h) if (img_w > 0 and img_h > 0) else 1200
	var base_z := "1" if min_dim < 1600 else "0"
	var alt_z := "2" if base_z == "1" else "1"
	var deep_z := "2" if min_dim >= 900 else "1"

	var add_pass := func(
		f_deg: float,
		lbl: String,
		db: String,
		z_val: String,
		stars: int,
		tol: float,
		speed: String,
		rad_override: float = -1.0
	) -> void:
		if f_deg < 0.0 or f_deg > 110.0:
			return
		var use_r := rad_override if rad_override > 0.0 else radius_deg
		var key := "%.2f|%s|%s|%d|%.3f|%s|%.0f" % [f_deg, db, z_val, stars, tol, speed, use_r]
		if seen_keys.has(key):
			return
		seen_keys[key] = true
		passes.append({
			"fov": f_deg,
			"label": lbl,
			"db": db,
			"z": z_val,
			"stars": stars,
			"tol": tol,
			"speed": speed,
			"ra_hours": ra_hours,
			"spd_deg": spd_deg,
			"radius_deg": clampf(use_r, 1.0, 180.0),
		})

	var is_region := (search_mode == "region" and radius_deg < 90.0)

	if is_region:
		# === GUIDED REGION SOLVE (0.2s - 0.9s per pass!) ===
		if fov_hint_deg > 0.01:
			var db0 := _pick_db_for_fov(fov_hint_deg, installed_dbs, true)
			var z0 := deep_z if fov_hint_deg < 2.3 else base_z
			var z0_alt := "1" if z0 == "2" else "2"
			# Exact rough FoV first (primary + alternate binning so both pinpoint & softer stars solve immediately!)
			add_pass.call(fov_hint_deg, "Guided FoV %.2f° (primary)" % fov_hint_deg, db0, z0, 1000, 0.01, "slow")
			add_pass.call(fov_hint_deg, "Guided FoV %.2f° (z=%s)" % [fov_hint_deg, z0_alt], db0, z0_alt, 1000, 0.01, "slow")
			if db0 == "g05" and installed_dbs.has("d80"):
				add_pass.call(fov_hint_deg, "Guided FoV %.2f° (D80)" % fov_hint_deg, "d80", z0, 1000, 0.01, "slow")

			# Bracket around rough FoV (+-45..80% tolerance for approximate manual scaling!)
			for mult in [0.82, 1.22, 0.68, 1.48, 0.55, 1.80]:
				var bf := clampf(fov_hint_deg * mult, 0.15, 95.0)
				if absf(bf - fov_hint_deg) / maxf(0.1, fov_hint_deg) < 0.08:
					continue
				var bdb := _pick_db_for_fov(bf, installed_dbs, true)
				var bz := deep_z if bf < 2.3 else base_z
				add_pass.call(bf, "Guided Bracket %.2f° (%.0f%%)" % [bf, mult * 100.0], bdb, bz, 1000, 0.01, "slow")
				if bf < 2.8:
					var bz_alt := "1" if bz == "2" else "2"
					add_pass.call(bf, "Guided Bracket %.2f° (z=%s)" % [bf, bz_alt], bdb, bz_alt, 1000, 0.01, "slow")

			# Local auto-scale catch-all in case rough scale was >2x off
			var catch_r := maxf(radius_deg, 25.0)
			add_pass.call(0.0, "Guided Auto-Scale Catch-All (z=%s)" % deep_z, "", deep_z, 1000, 0.01, "slow", catch_r)
			add_pass.call(0.0, "Guided Auto-Scale Catch-All (z=%s)" % base_z, "", base_z, 1000, 0.01, "slow", catch_r)
		else:
			# Guided region WITHOUT FoV hint (cropped / unknown lens in a known sky region!)
			if exif_fov_y > 0.1:
				var edb := _pick_db_for_fov(exif_fov_y, installed_dbs, true)
				add_pass.call(exif_fov_y, "Guided EXIF FoV (%.2f°)" % exif_fov_y, edb, base_z, 1000, 0.01, "slow")
			if optics_fov_y > 0.1:
				var odb := _pick_db_for_fov(optics_fov_y, installed_dbs, true)
				add_pass.call(optics_fov_y, "Guided Lens FoV (%.2f°)" % optics_fov_y, odb, base_z, 1000, 0.01, "slow")
			# Fast medium / telephoto G05 ladder (covers ~2.4°..10.5°)
			for tf in [4.7, 6.2, 3.6, 8.2, 2.8]:
				var tdb := _pick_db_for_fov(tf, installed_dbs, true)
				add_pass.call(tf, "Guided Telephoto Sweep (%.1f°)" % tf, tdb, base_z, 1000, 0.01, "slow")
			# Deep-sky D80 ladder (covers ~0.45°..2.5°) with z=2 first, then z=1
			for df in [2.15, 1.75, 1.40, 1.10, 0.85, 0.65, 0.50]:
				var ddb := _pick_db_for_fov(df, installed_dbs, false)
				add_pass.call(df, "Guided Deep-Sky Sweep (%.2f°)" % df, ddb, deep_z, 1000, 0.01, "slow")
			# Wide-field ladder (>10.5°)
			for wf in [11.5, 14.2, 17.5, 22.0, 28.0, 36.0, 48.0]:
				add_pass.call(wf, "Guided Wide-Field Sweep (%.1f°)" % wf, "", base_z, 500, 0.01, "auto")
			# Local auto catch-all
			add_pass.call(0.0, "Guided Auto-Scale Sweep (z=1)", "", "1", 1000, 0.01, "slow")
			add_pass.call(0.0, "Guided Auto-Scale Sweep (z=2)", "", "2", 1000, 0.01, "slow")
		return passes

	# === BLIND ALL-SKY OR HEMISPHERE SOLVE ===
	if fov_hint_deg > 0.01:
		var db_h := _pick_db_for_fov(fov_hint_deg, installed_dbs, true)
		if fov_hint_deg > 10.5:
			# Wide-field: fast normal pass first (sub-second on clean/synthetic), then tolerant slow pass + bracket
			add_pass.call(fov_hint_deg, "FoV Hint %.2f° (fast)" % fov_hint_deg, "", base_z, 500, 0.007, "auto")
			add_pass.call(fov_hint_deg, "FoV Hint %.2f° (deep)" % fov_hint_deg, "", base_z, 1000, 0.01, "slow")
			for mult in [0.84, 1.18]:
				var bf := clampf(fov_hint_deg * mult, 10.0, 95.0)
				add_pass.call(bf, "FoV Bracket %.2f°" % bf, "", base_z, 1000, 0.01, "slow")
		elif fov_hint_deg >= 2.3:
			add_pass.call(fov_hint_deg, "FoV Hint %.2f° (%s)" % [fov_hint_deg, db_h.to_upper() if db_h != "" else "Auto"], db_h, base_z, 1000, 0.01, "slow")
			add_pass.call(fov_hint_deg, "FoV Hint %.2f° (z=%s)" % [fov_hint_deg, alt_z], db_h, alt_z, 1000, 0.01, "slow")
			for mult in [0.82, 1.22]:
				var bf := clampf(fov_hint_deg * mult, 0.2, 95.0)
				var bdb := _pick_db_for_fov(bf, installed_dbs, true)
				add_pass.call(bf, "FoV Bracket %.2f°" % bf, bdb, base_z, 1000, 0.01, "slow")
			if db_h == "g05" and installed_dbs.has("d80"):
				add_pass.call(fov_hint_deg, "FoV Hint %.2f° (D80 fallback)" % fov_hint_deg, "d80", base_z, 1000, 0.01, "slow")
		else:
			add_pass.call(fov_hint_deg, "FoV Hint %.2f° (z=%s fast)" % [fov_hint_deg, deep_z], db_h, deep_z, 1000, 0.01, "auto")
			add_pass.call(fov_hint_deg, "FoV Hint %.2f° (z=%s slow)" % [fov_hint_deg, deep_z], db_h, deep_z, 1000, 0.01, "slow")
			var z_other := "1" if deep_z == "2" else "2"
			add_pass.call(fov_hint_deg, "FoV Hint %.2f° (z=%s slow)" % [fov_hint_deg, z_other], db_h, z_other, 1000, 0.01, "slow")
			for mult in [0.85, 1.18]:
				var bf := clampf(fov_hint_deg * mult, 0.15, 10.0)
				add_pass.call(bf, "FoV Bracket %.2f°" % bf, db_h, deep_z, 1000, 0.01, "slow")
		return passes

	# 100% Blind Auto-FoV cascade (ordered fastest -> deepest across wide-field, telephoto, and telescope!)
	var tried_fast: Array[float] = []
	var add_fast_hint := func(f_deg: float, lbl: String) -> void:
		if f_deg < 1.2 or f_deg > 95.0:
			return
		for pf in tried_fast:
			if absf(f_deg - pf) / maxf(0.1, pf) < 0.14:
				return
		tried_fast.append(f_deg)
		var fdb := _pick_db_for_fov(f_deg, installed_dbs, true)
		var fz := deep_z if f_deg < 2.3 else base_z
		add_pass.call(f_deg, lbl, fdb, fz, 1000, 0.01, "auto")

	if exif_fov_y > 0.1:
		add_fast_hint.call(exif_fov_y, "EXIF FoV (%.2f°)" % exif_fov_y)
	if optics_fov_y > 0.1:
		add_fast_hint.call(optics_fov_y, "Active Lens FoV (%.2f°)" % optics_fov_y)

	# Stage 1: Ultra-fast G05 Wide-Field Sweep (11.5°-17.5° -> only ~0.5s per pass, ~1.5s total!)
	# (Note: W08 >=20° uses slow small-step mode, so we defer ultra-wide 23°-56° until Stage 4!)
	for wf in [11.5, 14.0, 17.5]:
		var wdb := "g05" if installed_dbs.has("g05") else ""
		add_pass.call(wf, "Wide-Field Blind Sweep (%.1f°)" % wf, wdb, base_z, 500, 0.01, "auto")

	# Stage 2: Telephoto / Medium-Field G05 Sweep (3.0°..8.5°, ~1.24x geometric ratio, solves stretched nebula JPEGs in both hemispheres!)
	for tf in [8.0, 6.2, 4.8, 3.9, 3.1]:
		var tdb := _pick_db_for_fov(tf, installed_dbs, true)
		add_pass.call(tf, "Telephoto Blind Sweep (%.1f°, %s)" % [tf, tdb.to_upper() if tdb != "" else "Auto"], tdb, base_z, 1000, 0.01, "slow")

	# Stage 3: Deep-Sky / Telescope D80 Sweep (0.95°..2.25°, z=2 for fast star matching!)
	for df in [2.25, 1.85, 1.50, 1.20, 0.95]:
		var ddb := _pick_db_for_fov(df, installed_dbs, false)
		add_pass.call(df, "Deep-Sky Blind Sweep (%.2f°, z=%s)" % [df, deep_z], ddb, deep_z, 1000, 0.01, "slow")

	# Stage 4: Ultra-Wide W08 (23°-56°) & Final ASTAP native auto-scale sweep (<0.9°)
	for uwf in [23.0, 31.0, 42.0, 56.0]:
		add_pass.call(uwf, "Ultra-Wide Blind Sweep (%.1f°)" % uwf, "", base_z, 250, 0.007, "auto")
	add_pass.call(0.0, "ASTAP Auto Blind Sweep (z=%s)" % base_z, "", base_z, 1000, 0.01, "auto")
	add_pass.call(0.0, "ASTAP Auto Blind Sweep (z=%s)" % alt_z, "", alt_z, 1000, 0.01, "auto")
	return passes


static func solve_image_sync(
	image_path: String,
	fov_hint_deg: float = 0.0,
	astap_exe_override: String = "",
	search_radius_deg: float = 180.0,
	options: Dictionary = {}
) -> Dictionary:
	## Runs local ASTAP CLI (call from WorkerThreadPool for non-blocking VR).
	## Supports:
	## - Live log streaming via options["log_cb"] (Callable(line: String))
	## - Cancellation via options["cancel_state"] (Dictionary with "cancelled": bool, "pid": int)
	## - Hemisphere-neutral blind solving ("all_sky", "north", "south") or guided local region ("region")
	##   via options["search_mode"], options["hint_ra_deg"], options["hint_dec_deg"], options["hint_radius_deg"]
	## - Multi-DB (G05/D80/W08) & processed-JPEG-friendly solving (-s 1000, -t 0.01, -speed slow, z=1/2)
	var log_cb: Callable = options.get("log_cb", Callable()) as Callable
	var cancel_state: Dictionary = options.get("cancel_state", {}) as Dictionary
	var optics_fov_y: float = float(options.get("optics_fov_y_deg", 0.0))
	var sensor_h_mm: float = float(options.get("sensor_height_mm", 15.6))
	var search_mode: String = str(options.get("search_mode", "all_sky")).to_lower()
	var t_start := Time.get_ticks_msec()
	var full_log: Array[String] = []

	var emit_log := func(msg: String) -> void:
		full_log.append(msg)
		print("Skyframes ASTAP: ", msg)
		if log_cb.is_valid():
			log_cb.call(msg)

	var global_img := ProjectSettings.globalize_path(image_path)
	if not FileAccess.file_exists(global_img):
		var err_msg := "Image file not found: " + global_img
		emit_log.call("ERROR: " + err_msg)
		return { "ok": false, "error": err_msg, "log": "\n".join(full_log) }

	var base_no_ext := global_img.get_basename()
	var existing_wcs := base_no_ext + ".wcs"
	var exe := find_astap_executable(astap_exe_override)
	emit_log.call("File: %s" % global_img)

	if exe == "":
		if FileAccess.file_exists(existing_wcs):
			emit_log.call("ASTAP not found; using companion WCS: " + existing_wcs)
			var wcs := parse_wcs_text(FileAccess.get_file_as_string(existing_wcs))
			wcs["source_image"] = global_img
			wcs["solved_by"] = "companion_wcs"
			wcs["log"] = "\n".join(full_log)
			return wcs
		var no_exe := "ASTAP executable not found and no companion .wcs file exists."
		emit_log.call("ERROR: " + no_exe)
		return { "ok": false, "error": no_exe, "log": "\n".join(full_log) }

	var installed_dbs := detect_installed_databases(exe)
	var db_list_str := ", ".join(installed_dbs).to_upper() if not installed_dbs.is_empty() else "default"
	emit_log.call("Solver: %s  (Databases: %s)" % [exe, db_list_str])

	# Resolve explicit hemisphere-neutral or user-guided start coordinates (-ra in hours, -spd = dec + 90)
	var start_ra_deg := 0.0
	var start_dec_deg := 0.0
	var eff_radius := clampf(search_radius_deg, 1.0, 180.0)
	if search_mode == "region" and options.has("hint_ra_deg") and options.has("hint_dec_deg"):
		start_ra_deg = AstroMath.wrap_deg_360(float(options["hint_ra_deg"]))
		start_dec_deg = clampf(float(options["hint_dec_deg"]), -90.0, 90.0)
		eff_radius = clampf(float(options.get("hint_radius_deg", 25.0)), 3.0, 180.0)
		emit_log.call("Search Region: Guided around RA %s, Dec %s (radius ±%.0f°)" % [
			AstroMath.format_ra_hms(start_ra_deg),
			AstroMath.format_dec_dms(start_dec_deg),
			eff_radius,
		])
	elif search_mode == "north":
		start_ra_deg = 0.0
		start_dec_deg = 90.0
		eff_radius = 95.0
		emit_log.call("Search Region: Northern Hemisphere (Dec >= -5°, radius 95° from NCP)")
	elif search_mode == "south":
		start_ra_deg = 0.0
		start_dec_deg = -90.0
		eff_radius = 95.0
		emit_log.call("Search Region: Southern Hemisphere (Dec <= +5°, radius 95° from SCP)")
	else:
		search_mode = "all_sky"
		start_ra_deg = 0.0
		start_dec_deg = 0.0
		eff_radius = 180.0
		emit_log.call("Search Region: All-Sky Both Hemispheres (equatorial start RA 0h, Dec 0°, radius 180°)")

	var start_ra_hours := AstroMath.wrap_deg_360(start_ra_deg) / 15.0
	var start_spd_deg := clampf(start_dec_deg + 90.0, 0.0, 180.0)

	var tmp_dir := ProjectSettings.globalize_path("user://astap_tmp")
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	# Probe image dimensions & check readability
	var img_w := 0
	var img_h := 0
	var probe_img := load_astro_image(global_img)
	if probe_img != null:
		img_w = probe_img.get_width()
		img_h = probe_img.get_height()
		emit_log.call("Image loaded: %d x %d px (%s)" % [img_w, img_h, global_img.get_extension().to_upper()])
	else:
		emit_log.call("Note: Godot image probe skipped or failed for %s; passing directly to ASTAP." % global_img.get_file())

	# Check EXIF metadata in JPEG files (treated only as a fast initial guess since images may be cropped)
	var exif_fov_y := 0.0
	var ext_l := global_img.get_extension().to_lower()
	if ext_l in ["jpg", "jpeg"] and fov_hint_deg <= 0.01:
		var exif := estimate_jpeg_fov_y_deg(global_img, img_w, img_h, sensor_h_mm)
		if float(exif.get("fov_y_deg", 0.0)) > 0.1:
			exif_fov_y = float(exif["fov_y_deg"])
			emit_log.call("EXIF metadata detected: %s -> est. FoV height %.2f° (will still sweep if cropped)" % [str(exif.get("desc", "")), exif_fov_y])

	var passes := _build_solve_passes(
		fov_hint_deg,
		exif_fov_y,
		optics_fov_y,
		img_w,
		img_h,
		search_mode,
		start_ra_hours,
		start_spd_deg,
		eff_radius,
		installed_dbs
	)

	var solve_input_path := global_img.replace("/", "\\") if OS.get_name() == "Windows" else global_img
	var staged_png_path := ""
	var last_error := "No astrometric solution found."
	var last_exit := -1

	var pass_idx := 0
	while pass_idx < passes.size():
		if bool(cancel_state.get("cancelled", false)):
			_cleanup_file(staged_png_path)
			emit_log.call("Cancelled by user.")
			return { "ok": false, "cancelled": true, "error": "ASTAP solve cancelled by user.", "log": "\n".join(full_log) }

		var p_info: Dictionary = passes[pass_idx]
		var p_fov: float = float(p_info["fov"])
		var p_lbl: String = str(p_info["label"])
		var p_db: String = str(p_info["db"])
		var p_z: String = str(p_info["z"])
		var p_stars: int = int(p_info["stars"])
		var p_tol: float = float(p_info["tol"])
		var p_speed: String = str(p_info["speed"])
		var p_ra_h: float = float(p_info["ra_hours"])
		var p_spd: float = float(p_info["spd_deg"])
		var p_rad: float = float(p_info["radius_deg"])

		var out_base := tmp_dir.path_join("solve_%d_%d" % [Time.get_ticks_usec(), pass_idx])
		var out_base_native := out_base.replace("/", "\\") if OS.get_name() == "Windows" else out_base

		var args := PackedStringArray([
			"-f", solve_input_path,
			"-ra", "%.4f" % p_ra_h,
			"-spd", "%.4f" % p_spd,
			"-r", "%.1f" % p_rad,
			"-fov", "%.4f" % maxf(0.0, p_fov),
			"-z", p_z,
			"-s", str(p_stars),
			"-t", "%.4f" % p_tol,
		])
		if p_db != "":
			args.append("-D")
			args.append(p_db)
		if p_speed == "slow":
			args.append("-speed")
			args.append("slow")
		args.append("-wcs")
		args.append("-o")
		args.append(out_base_native)

		emit_log.call("--- Pass %d/%d: %s ---" % [pass_idx + 1, passes.size(), p_lbl])
		emit_log.call("CMD: \"%s\" %s" % [exe, " ".join(args)])

		var run_res := _run_astap_piped(exe, args, emit_log, cancel_state)
		last_exit = int(run_res.get("exit_code", -1))
		var out_text := str(run_res.get("output", ""))

		if bool(run_res.get("cancelled", false)):
			_cleanup_file(out_base + ".wcs")
			_cleanup_file(out_base + ".ini")
			_cleanup_file(staged_png_path)
			emit_log.call("Cancelled by user.")
			return { "ok": false, "cancelled": true, "error": "ASTAP solve cancelled by user.", "log": "\n".join(full_log) }

		# Check if ASTAP failed to decode an exotic JPEG/image format; if so, stage via Godot PNG once and retry this pass!
		var lower_out := out_text.to_lower()
		var decode_failed := (
			staged_png_path == ""
			and probe_img != null
			and (
				lower_out.contains("error loading")
				or lower_out.contains("could not load")
				or lower_out.contains("not a valid")
				or lower_out.contains("unsupported")
				or lower_out.contains("image dimensions: 0x0")
				or (last_exit != 0 and not FileAccess.file_exists(out_base + ".wcs") and not FileAccess.file_exists(out_base + ".ini") and out_text.strip_edges() == "")
			)
		)
		if decode_failed:
			staged_png_path = tmp_dir.path_join("staged_%d.png" % Time.get_ticks_usec())
			if probe_img.save_png(staged_png_path) == OK:
				emit_log.call("ASTAP had trouble decoding original file; staged clean PNG copy and retrying...")
				solve_input_path = staged_png_path.replace("/", "\\") if OS.get_name() == "Windows" else staged_png_path
				_cleanup_file(out_base + ".wcs")
				_cleanup_file(out_base + ".ini")
				continue

		var out_wcs := out_base + ".wcs"
		var out_ini := out_base + ".ini"
		var wcs_text := ""
		if FileAccess.file_exists(out_wcs):
			wcs_text = FileAccess.get_file_as_string(out_wcs)
		elif FileAccess.file_exists(out_ini):
			wcs_text = FileAccess.get_file_as_string(out_ini)
		var ini_text := FileAccess.get_file_as_string(out_ini) if FileAccess.file_exists(out_ini) else ""

		_cleanup_file(out_wcs)
		_cleanup_file(out_ini)

		if wcs_text != "":
			var wcs := parse_wcs_text(wcs_text + "\n" + ini_text, img_w, img_h)
			if bool(wcs.get("ok", false)):
				# Sanity-check region match if user guided a specific sky region
				var region_ok := true
				if search_mode == "region" and p_rad < 150.0:
					var sep_deg := AstroMath.angular_separation_deg(
						start_ra_deg, start_dec_deg,
						float(wcs["crval1"]), float(wcs["crval2"])
					)
					if sep_deg > p_rad + 15.0:
						region_ok = false
						last_error = "Rejected out-of-region match (%.1f° away from hint)" % sep_deg
						emit_log.call("  [WARN] " + last_error)
				if region_ok:
					_cleanup_file(staged_png_path)
					var elapsed := float(Time.get_ticks_msec() - t_start) / 1000.0
					wcs["source_image"] = global_img
					wcs["solved_by"] = exe
					wcs["elapsed_sec"] = elapsed
					wcs["pass_label"] = p_lbl
					wcs["log"] = "\n".join(full_log)
					emit_log.call("SOLVED in %.2fs (%s)! Center RA %.4f°, Dec %.4f°, Scale %.2f\"/px, FoV %.2f°×%.2f°, Skew %.2f°" % [
						elapsed,
						p_lbl,
						float(wcs["crval1"]),
						float(wcs["crval2"]),
						float(wcs["pixel_scale_arcsec"]),
						float(wcs["fov_x_deg"]),
						float(wcs["fov_y_deg"]),
						float(wcs.get("skew_deg", 0.0)),
					])
					return wcs
			else:
				last_error = str(wcs.get("error", "No solution found"))
				if last_error.begins_with("Rejected"):
					emit_log.call("  [WARN] " + last_error)
		else:
			var snippet := out_text.strip_edges()
			if snippet.length() > 260:
				snippet = snippet.right(260)
			last_error = "ASTAP exit %d: %s" % [last_exit, snippet if snippet != "" else "No .wcs output produced."]

		pass_idx += 1

	_cleanup_file(staged_png_path)

	# Companion .wcs fallback if ASTAP failed to solve
	if FileAccess.file_exists(existing_wcs):
		emit_log.call("Falling back to existing companion .wcs: " + existing_wcs)
		var wcs_c := parse_wcs_text(FileAccess.get_file_as_string(existing_wcs), img_w, img_h)
		if bool(wcs_c.get("ok", false)):
			wcs_c["source_image"] = global_img
			wcs_c["solved_by"] = "companion_wcs"
			wcs_c["log"] = "\n".join(full_log)
			return wcs_c

	var elapsed_fail := float(Time.get_ticks_msec() - t_start) / 1000.0
	var fail_summary := "ASTAP could not solve %s (%.1fs): %s — Tip: use 'Place & Scale on Sky' to roughly position/size the photo on the sky dome for a ~1s guided solve." % [
		global_img.get_file(),
		elapsed_fail,
		last_error,
	]
	emit_log.call("FAILED: " + fail_summary)
	return {
		"ok": false,
		"error": fail_summary,
		"exit_code": last_exit,
		"elapsed_sec": elapsed_fail,
		"log": "\n".join(full_log),
	}


static func _run_astap_piped(
	exe: String,
	args: PackedStringArray,
	emit_log: Callable,
	cancel_state: Dictionary
) -> Dictionary:
	## Runs ASTAP with non-blocking pipe streaming and clean cancellation support.
	var info := OS.execute_with_pipe(exe, args, false)
	if info.is_empty() or int(info.get("pid", -1)) <= 0:
		# Fallback to synchronous OS.execute if pipe creation fails
		var output := []
		var ec := OS.execute(exe, args, output, true)
		var joined := "\n".join(output)
		for ln in joined.split("\n", false):
			emit_log.call("  " + ln.strip_edges())
		return { "exit_code": ec, "output": joined, "cancelled": false }

	var pid: int = int(info["pid"])
	cancel_state["pid"] = pid
	var stdio: FileAccess = info.get("stdio", null) as FileAccess
	var stderr_p: FileAccess = info.get("stderr", null) as FileAccess
	var all_text := ""
	var line_buf := ""
	var cancelled := false

	while true:
		if bool(cancel_state.get("cancelled", false)):
			cancelled = true
			if OS.is_process_running(pid):
				OS.kill(pid)
			break

		var alive := OS.is_process_running(pid)
		var got_bytes := false

		if stdio != null and stdio.is_open():
			var b := stdio.get_buffer(4096)
			if b.size() > 0:
				got_bytes = true
				var s := b.get_string_from_utf8().replace("\r\n", "\n").replace("\r", "\n")
				all_text += s
				line_buf += s
				while line_buf.contains("\n"):
					var nl := line_buf.find("\n")
					var ln := line_buf.substr(0, nl).strip_edges()
					line_buf = line_buf.substr(nl + 1)
					if ln != "":
						emit_log.call("  " + ln)

		if stderr_p != null and stderr_p.is_open():
			var be := stderr_p.get_buffer(4096)
			if be.size() > 0:
				got_bytes = true
				var se := be.get_string_from_utf8().replace("\r\n", "\n").replace("\r", "\n")
				all_text += se
				for ln in se.split("\n", false):
					var cl := ln.strip_edges()
					if cl != "":
						emit_log.call("  [stderr] " + cl)

		if not alive and not got_bytes:
			break
		if not got_bytes:
			OS.delay_msec(30)

	if line_buf.strip_edges() != "":
		emit_log.call("  " + line_buf.strip_edges())

	if stdio != null and stdio.is_open():
		stdio.close()
	if stderr_p != null and stderr_p.is_open():
		stderr_p.close()

	var exit_code := OS.get_process_exit_code(pid)
	cancel_state["pid"] = -1
	return { "exit_code": exit_code, "output": all_text, "cancelled": cancelled }


static func _cleanup_file(path: String) -> void:
	if path != "" and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func estimate_jpeg_fov_y_deg(path: String, img_w: int, img_h: int, fallback_sensor_h_mm: float = 15.6) -> Dictionary:
	## Lightweight EXIF reader for JPEG files: extracts FocalLength (0x920A) and
	## FocalLengthIn35mmFilm (0xA405) to estimate vertical FoV in degrees for fast ASTAP solving.
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var head := f.get_buffer(mini(f.get_length(), 65536))
	f.close()
	if head.size() < 16 or head[0] != 0xFF or head[1] != 0xD8:
		return {}

	var pos := 2
	while pos + 4 < head.size():
		if head[pos] != 0xFF:
			break
		while pos < head.size() and head[pos] == 0xFF:
			pos += 1
		if pos >= head.size():
			break
		var marker := int(head[pos])
		pos += 1
		if marker == 0xD9 or marker == 0xDA:
			break
		if pos + 2 > head.size():
			break
		var seg_len := (int(head[pos]) << 8) | int(head[pos + 1])
		if seg_len < 2 or pos + seg_len > head.size():
			break
		if marker == 0xE1 and seg_len >= 16:
			# Check "Exif\0\0"
			if head[pos + 2] == 0x45 and head[pos + 3] == 0x78 and head[pos + 4] == 0x69 and head[pos + 5] == 0x66 and head[pos + 6] == 0x00 and head[pos + 7] == 0x00:
				var tiff := pos + 8
				var tiff_end := pos + seg_len
				return _parse_exif_tiff_fov(head, tiff, tiff_end, img_w, img_h, fallback_sensor_h_mm)
		pos += seg_len
	return {}


static func _parse_exif_tiff_fov(buf: PackedByteArray, tiff: int, tiff_end: int, img_w: int, img_h: int, fallback_sensor_h_mm: float) -> Dictionary:
	if tiff + 8 > tiff_end:
		return {}
	var little := (buf[tiff] == 0x49 and buf[tiff + 1] == 0x49) # "II"
	var big := (buf[tiff] == 0x4D and buf[tiff + 1] == 0x4D) # "MM"
	if not little and not big:
		return {}

	var u16 := func(o: int) -> int:
		if o + 2 > tiff_end:
			return 0
		return (int(buf[o]) | (int(buf[o + 1]) << 8)) if little else ((int(buf[o]) << 8) | int(buf[o + 1]))

	var u32 := func(o: int) -> int:
		if o + 4 > tiff_end:
			return 0
		if little:
			return int(buf[o]) | (int(buf[o + 1]) << 8) | (int(buf[o + 2]) << 16) | (int(buf[o + 3]) << 24)
		return (int(buf[o]) << 24) | (int(buf[o + 1]) << 16) | (int(buf[o + 2]) << 8) | int(buf[o + 3])

	var ifd0_off: int = u32.call(tiff + 4)
	var exif_ifd_off := -1
	var ifd0 := tiff + ifd0_off
	if ifd0 + 2 <= tiff_end:
		var count0: int = u16.call(ifd0)
		for i in range(mini(count0, 128)):
			var e := ifd0 + 2 + i * 12
			if e + 12 > tiff_end:
				break
			if int(u16.call(e)) == 0x8769:
				exif_ifd_off = int(u32.call(e + 8))
				break

	if exif_ifd_off <= 0:
		return {}

	var exif_ifd := tiff + exif_ifd_off
	if exif_ifd + 2 > tiff_end:
		return {}

	var focal_mm := 0.0
	var focal_35mm := 0.0
	var count_e: int = u16.call(exif_ifd)
	for i in range(mini(count_e, 160)):
		var e := exif_ifd + 2 + i * 12
		if e + 12 > tiff_end:
			break
		var tag: int = u16.call(e)
		if tag == 0x920A: # FocalLength (RATIONAL)
			var val_off: int = tiff + int(u32.call(e + 8))
			if val_off + 8 <= tiff_end:
				var num := float(u32.call(val_off))
				var den := float(u32.call(val_off + 4))
				if den > 0.0:
					focal_mm = num / den
		elif tag == 0xA405: # FocalLengthIn35mmFilm (SHORT)
			focal_35mm = float(u16.call(e + 8))

	var portrait := (img_h > img_w and img_w > 0)
	if focal_35mm > 1.0:
		var h35 := 36.0 if portrait else 24.0
		var fov_y := rad_to_deg(2.0 * atan((0.5 * h35) / focal_35mm))
		return { "fov_y_deg": fov_y, "focal_35mm": focal_35mm, "desc": "%.0fmm (35mm eq)" % focal_35mm }
	elif focal_mm > 1.0:
		var sh := maxf(2.0, fallback_sensor_h_mm)
		if portrait and img_w > 0 and img_h > 0:
			sh = sh * (float(img_h) / float(img_w))
		var fov_y := rad_to_deg(2.0 * atan((0.5 * sh) / focal_mm))
		return { "fov_y_deg": fov_y, "focal_mm": focal_mm, "desc": "%.1fmm lens" % focal_mm }
	return {}


static func parse_wcs_text(text: String, fallback_w: int = 0, fallback_h: int = 0) -> Dictionary:
	## Parses FITS-style .wcs and/or ASTAP .ini key=value headers into a WCS dictionary.
	var kv := {}
	var raw := text.replace("\r\n", "\n").replace("\r", "\n")

	# Handle fixed 80-char FITS WCS without newlines if present
	var lines: PackedStringArray
	if not raw.contains("\n") and raw.length() >= 80:
		var split_lines: Array[String] = []
		var pos := 0
		while pos < raw.length():
			split_lines.append(raw.substr(pos, mini(80, raw.length() - pos)))
			pos += 80
		lines = PackedStringArray(split_lines)
	else:
		lines = raw.split("\n", false)

	for line in lines:
		var eq := line.find("=")
		if eq <= 0:
			continue
		var key := line.substr(0, eq).strip_edges().to_upper()
		var val_part := line.substr(eq + 1)
		# Strip FITS comment after '/' (outside quotes)
		var slash := val_part.find("/")
		if slash >= 0 and not val_part.strip_edges().begins_with("'"):
			val_part = val_part.substr(0, slash)
		var val := val_part.strip_edges().trim_prefix("'").trim_suffix("'").strip_edges()
		if key != "" and not kv.has(key):
			kv[key] = val

	if kv.has("PLTSOLVD") and str(kv["PLTSOLVD"]).to_upper() in ["F", "FALSE", "0"]:
		return { "ok": false, "error": "PLTSOLVD=F: " + str(kv.get("WARNING", "No astrometric solution found.")) }

	var required := ["CRPIX1", "CRPIX2", "CRVAL1", "CRVAL2", "CD1_1", "CD1_2", "CD2_1", "CD2_2"]
	for rk in required:
		if not kv.has(rk):
			return { "ok": false, "error": "Missing required WCS keyword: " + rk }

	var crpix1 := float(kv["CRPIX1"])
	var crpix2 := float(kv["CRPIX2"])
	var crval1 := AstroMath.wrap_deg_360(float(kv["CRVAL1"]))
	var crval2 := clampf(float(kv["CRVAL2"]), -90.0, 90.0)
	var cd11 := float(kv["CD1_1"])
	var cd12 := float(kv["CD1_2"])
	var cd21 := float(kv["CD2_1"])
	var cd22 := float(kv["CD2_2"])
	var det := cd11 * cd22 - cd12 * cd21
	if absf(det) < 1e-18:
		return { "ok": false, "error": "Singular WCS CD matrix (det ~ 0)." }

	var width := int(float(kv.get("NAXIS1", kv.get("IMAGEW", fallback_w))))
	var height := int(float(kv.get("NAXIS2", kv.get("IMAGEH", fallback_h))))

	var scale_x_deg := sqrt(cd11 * cd11 + cd21 * cd21)
	var scale_y_deg := sqrt(cd12 * cd12 + cd22 * cd22)
	if scale_x_deg < 1e-12 or scale_y_deg < 1e-12:
		return { "ok": false, "error": "Degenerate WCS pixel scale." }

	# Geometric orthogonality & square-pixel sanity check (rejects bogus false-positive 3-quad solves!)
	var vx := Vector2(cd11, cd21) / scale_x_deg
	var vy := Vector2(cd12, cd22) / scale_y_deg
	var skew_deg := absf(rad_to_deg(asin(clampf(vx.dot(vy), -1.0, 1.0))))
	var pixel_aspect := minf(scale_x_deg, scale_y_deg) / maxf(scale_x_deg, scale_y_deg)
	if skew_deg > 3.5:
		return { "ok": false, "error": "Rejected sheared false-positive WCS (axis skew %.1f° > 3.5°)." % skew_deg }
	if pixel_aspect < 0.90:
		return { "ok": false, "error": "Rejected distorted false-positive WCS (pixel aspect %.2f < 0.90)." % pixel_aspect }

	var pixel_scale_arcsec := 0.5 * (scale_x_deg + scale_y_deg) * 3600.0
	var pa_deg := AstroMath.wrap_deg_360(rad_to_deg(atan2(cd12, cd22)))

	return {
		"ok": true,
		"crpix1": crpix1,
		"crpix2": crpix2,
		"crval1": crval1,
		"crval2": crval2,
		"cd1_1": cd11,
		"cd1_2": cd12,
		"cd2_1": cd21,
		"cd2_2": cd22,
		"det": det,
		"width": width,
		"height": height,
		"pixel_scale_arcsec": pixel_scale_arcsec,
		"fov_x_deg": scale_x_deg * float(width) if width > 0 else 0.0,
		"fov_y_deg": scale_y_deg * float(height) if height > 0 else 0.0,
		"pa_deg": pa_deg,
		"skew_deg": skew_deg,
		"pixel_aspect": pixel_aspect,
		"y_origin_bottom": true,
	}


static func wcs_pixel_to_vec(wcs: Dictionary, x_fits: float, y_fits: float) -> Vector3:
	## Maps 1-indexed FITS pixel (x_fits, y_fits) to unit J2000 celestial sphere vector.
	var dx := x_fits - float(wcs["crpix1"])
	var dy := y_fits - float(wcs["crpix2"])
	var xi_deg := float(wcs["cd1_1"]) * dx + float(wcs["cd1_2"]) * dy
	var eta_deg := float(wcs["cd2_1"]) * dx + float(wcs["cd2_2"]) * dy
	var b := AstroMath.local_sky_basis(float(wcs["crval1"]), float(wcs["crval2"]), 0.0)
	var v: Vector3 = b["forward"] + b["east"] * deg_to_rad(xi_deg) + b["north"] * deg_to_rad(eta_deg)
	return v.normalized()


static func wcs_vec_to_pixel(wcs: Dictionary, sky_vec: Vector3) -> Dictionary:
	## Maps unit J2000 celestial sphere vector to 1-indexed FITS pixel (x_fits, y_fits).
	var b := AstroMath.local_sky_basis(float(wcs["crval1"]), float(wcs["crval2"]), 0.0)
	var denom := sky_vec.dot(b["forward"])
	if denom <= 1e-6:
		return { "valid": false, "x": -1.0, "y": -1.0 }
	var xi_deg := rad_to_deg(sky_vec.dot(b["east"]) / denom)
	var eta_deg := rad_to_deg(sky_vec.dot(b["north"]) / denom)
	var det := float(wcs["det"])
	var dx := (float(wcs["cd2_2"]) * xi_deg - float(wcs["cd1_2"]) * eta_deg) / det
	var dy := (-float(wcs["cd2_1"]) * xi_deg + float(wcs["cd1_1"]) * eta_deg) / det
	var xf := float(wcs["crpix1"]) + dx
	var yf := float(wcs["crpix2"]) + dy
	var w := float(wcs["width"])
	var h := float(wcs["height"])
	var inside := (xf >= 0.5 and xf <= w + 0.5 and yf >= 0.5 and yf <= h + 0.5)
	return { "valid": inside, "x": xf, "y": yf }


static func load_astro_image(path: String) -> Image:
	## Loads PNG/JPG/WebP/BMP/TGA directly, or decodes basic uncompressed FITS (.fit/.fits) with auto-stretch.
	var global_p := ProjectSettings.globalize_path(path)
	var ext := global_p.get_extension().to_lower()
	if ext in ["fit", "fits", "fts"]:
		return _load_fits_image(global_p)
	var img := Image.new()
	var err := img.load(global_p)
	if err != OK:
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


static func _load_fits_image(path: String) -> Image:
	## Lightweight reader for standard uncompressed 2D mono or 3D RGB FITS (BITPIX 8, 16, -32).
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var kv := {}
	var header_end := false
	while not header_end and f.get_position() < f.get_length():
		var block := f.get_buffer(2880)
		if block.size() < 2880:
			break
		for card_i in range(36):
			var card := block.slice(card_i * 80, (card_i + 1) * 80).get_string_from_ascii()
			if card.begins_with("END     ") or card.strip_edges() == "END":
				header_end = true
				break
			var eq := card.find("=")
			if eq == 8:
				var k := card.substr(0, 8).strip_edges()
				var vp := card.substr(9)
				var sl := vp.find("/")
				if sl >= 0:
					vp = vp.substr(0, sl)
				kv[k] = vp.strip_edges()

	var bitpix := int(float(kv.get("BITPIX", 0)))
	var naxis := int(float(kv.get("NAXIS", 0)))
	var w := int(float(kv.get("NAXIS1", 0)))
	var h := int(float(kv.get("NAXIS2", 0)))
	var planes := int(float(kv.get("NAXIS3", 1))) if naxis >= 3 else 1
	var bzero := float(kv.get("BZERO", 0.0))
	var bscale := float(kv.get("BSCALE", 1.0))

	if w <= 0 or h <= 0 or not (bitpix in [8, 16, -32]):
		f.close()
		return null

	var n_pix := w * h
	var bytes_per_sample: int = absi(bitpix) / 8
	var raw := f.get_buffer(n_pix * mini(planes, 3) * bytes_per_sample)
	f.close()

	var ch_count := 3 if planes >= 3 else 1
	var floats := PackedFloat32Array()
	floats.resize(n_pix * ch_count)

	# Decode big-endian FITS samples
	for p_i in range(ch_count):
		var base_byte := p_i * n_pix * bytes_per_sample
		for i in range(n_pix):
			var off := base_byte + i * bytes_per_sample
			var v := 0.0
			if bitpix == 8:
				v = float(raw[off])
			elif bitpix == 16:
				var s16 := (int(raw[off]) << 8) | int(raw[off + 1])
				if s16 >= 32768:
					s16 -= 65536
				v = float(s16) * bscale + bzero
			elif bitpix == -32:
				var spb := PackedByteArray([raw[off + 3], raw[off + 2], raw[off + 1], raw[off]])
				v = spb.decode_float(0) * bscale + bzero
			floats[p_i * n_pix + i] = v

	# Estimate robust background median and high percentile for auto-STF stretch
	var sample_vals: Array[float] = []
	var stride := maxi(1, n_pix / 4000)
	var i_s := 0
	while i_s < n_pix:
		sample_vals.append(floats[i_s])
		i_s += stride
	sample_vals.sort()
	var low := sample_vals[int(sample_vals.size() * 0.15)]
	var med := sample_vals[int(sample_vals.size() * 0.50)]
	var hi := sample_vals[int(sample_vals.size() * 0.995)]
	var span := maxf(1e-6, hi - low)
	var m_norm := clampf((med - low) / span, 0.02, 0.5)

	# FITS row 0 is bottom -> flip vertically into top-left Godot Image so y_origin_bottom=true matches identically!
	var out_bytes := PackedByteArray()
	out_bytes.resize(n_pix * 4)
	for y in range(h):
		var dst_y := h - 1 - y
		for x in range(w):
			var src_i := y * w + x
			var dst_o := (dst_y * w + x) * 4
			for c in range(3):
				var val := floats[src_i] if ch_count == 1 else floats[c * n_pix + src_i]
				var t := clampf((val - low) / span, 0.0, 1.0)
				# Gentle midtone transfer function (STF)
				var s := ((m_norm - 1.0) * t) / ((2.0 * m_norm - 1.0) * t - m_norm) if t > 0.0 else 0.0
				out_bytes[dst_o + c] = clampi(int(round(clampf(s, 0.0, 1.0) * 255.0)), 0, 255)
			out_bytes[dst_o + 3] = 255

	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out_bytes)
