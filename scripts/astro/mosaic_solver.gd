class_name MosaicSolver
extends RefCounted

## Solves astrophotography mosaic grids with multiple spherical projections,
## painted/angular/manual/hemisphere/full-sky modes, min/max overlap (% or px),
## and per-panel editable overrides.

enum ProjectionMode {
	GNOMONIC = 0,              # Flat tangent plane (ideal for narrow to ~60 deg fields)
	ROTATED_SPHERICAL = 1,     # Local spherical bands (zero polar pinch anywhere on sky)
	AZIMUTHAL_EQUIDISTANT = 2, # Postel polar-friendly XxY grid (clean up to hemisphere)
	SPHERICAL_RINGS = 3,       # Cosine-adapted latitude rings + polar cap (hemisphere / full sky)
}

enum SizingMode {
	PAINTED_REGION = 0,
	ANGULAR_AREA = 1,
	MANUAL_GRID = 2,
	HEMISPHERE_NORTH = 3,
	HEMISPHERE_SOUTH = 4,
	HEMISPHERE_LOCAL = 5,
	FULL_SKY = 6,
}

const PROJECTION_NAMES := [
	"Gnomonic (Tangent Plane)",
	"Rotated Spherical Bands",
	"Azimuthal Equidistant",
	"Spherical Rings (Full/Hemi)",
]

const SIZING_NAMES := [
	"Painted Sky Region",
	"Desired Angular Area",
	"Manual X × Y Grid",
	"Northern Hemisphere",
	"Southern Hemisphere",
	"Local Visible Hemisphere",
	"Full Sky (360° × 180°)",
]


static func default_params() -> Dictionary:
	return {
		"name": "Mosaic Plan",
		"center_ra_deg": 83.8221,    # Orion Nebula M42 default showcase target
		"center_dec_deg": -5.3911,
		"pa_deg": 0.0,
		"projection": ProjectionMode.GNOMONIC,
		"sizing_mode": SizingMode.MANUAL_GRID,
		"cols": 2,
		"rows": 2,
		"desired_width_deg": 12.0,
		"desired_height_deg": 8.0,
		"overlap_unit": "percent",   # "percent" or "pixels"
		"min_overlap_pct": 10.0,
		"max_overlap_pct": 30.0,
		"target_overlap_pct": 15.0,
		"min_overlap_px": 500.0,
		"max_overlap_px": 1500.0,
		"target_overlap_px": 750.0,
		"local_min_alt_deg": 15.0,   # Used when sizing_mode == HEMISPHERE_LOCAL
		"observer_lat_deg": 40.0,
		"observer_lon_deg": 0.0,
		"unix_time": Time.get_unix_time_from_system(),
		"panel_overrides": {},       # panel_id -> { ra_deg, dec_deg, pa_deg, enabled }
	}


static func solve_painted_rectangle(
	start_vec: Vector3,
	end_vec: Vector3,
	optics: OpticsCalculator,
	base_params: Dictionary,
	reference_up: Vector3 = Vector3.UP
) -> Dictionary:
	## Converts a user-painted drag (start_vec -> end_vec on unit celestial sphere)
	## into an angular bounding rectangle and solves an optimal mosaic grid for it.
	var p := base_params.duplicate(true)
	var u0 := start_vec.normalized()
	var u1 := end_vec.normalized()
	var mid := (u0 + u1)
	if mid.length_squared() < 1e-8:
		mid = u0
	else:
		mid = mid.normalized()

	var center_rd := AstroMath.vec_to_ra_dec(mid)
	var pa_deg := AstroMath.compute_local_pa_from_up(mid, reference_up)
	var b := AstroMath.local_sky_basis(center_rd.x, center_rd.y, pa_deg)

	# Project both drag endpoints onto the local spherical frame around mid
	var lon0 := atan2(u0.dot(b["right"]), u0.dot(b["forward"]))
	var lat0 := asin(clampf(u0.dot(b["up"]), -1.0, 1.0))
	var lon1 := atan2(u1.dot(b["right"]), u1.dot(b["forward"]))
	var lat1 := asin(clampf(u1.dot(b["up"]), -1.0, 1.0))

	var width_deg := clampf(rad_to_deg(absf(lon1 - lon0)), optics.fov_x_deg() * 0.5, 355.0)
	var height_deg := clampf(rad_to_deg(absf(lat1 - lat0)), optics.fov_y_deg() * 0.5, 175.0)

	p["center_ra_deg"] = center_rd.x
	p["center_dec_deg"] = center_rd.y
	p["pa_deg"] = snapped(pa_deg, 0.1)
	p["desired_width_deg"] = snapped(width_deg, 0.05)
	p["desired_height_deg"] = snapped(height_deg, 0.05)
	p["sizing_mode"] = SizingMode.PAINTED_REGION
	p["panel_overrides"] = {}

	# Suggest non-singular projection automatically if painted region is wide or polar
	if width_deg > 70.0 or height_deg > 70.0 or absf(center_rd.y) > 75.0:
		if int(p["projection"]) == ProjectionMode.GNOMONIC:
			p["projection"] = ProjectionMode.ROTATED_SPHERICAL

	return solve(optics, p)


static func _get_overlap_fractions(optics: OpticsCalculator, params: Dictionary) -> Dictionary:
	var unit: String = str(params.get("overlap_unit", "percent"))
	var min_x := 0.10
	var max_x := 0.30
	var tgt_x := 0.15
	var min_y := 0.10
	var max_y := 0.30
	var tgt_y := 0.15

	if unit == "pixels":
		var min_px := maxf(0.0, float(params.get("min_overlap_px", 500.0)))
		var max_px := maxf(min_px, float(params.get("max_overlap_px", 1500.0)))
		var tgt_px := clampf(float(params.get("target_overlap_px", 750.0)), 0.0, float(optics.resolution_y()) * 0.9)
		min_x = clampf(min_px / float(optics.resolution_x()), 0.0, 0.90)
		max_x = clampf(max_px / float(optics.resolution_x()), min_x, 0.95)
		tgt_x = clampf(tgt_px / float(optics.resolution_x()), 0.0, 0.95)
		min_y = clampf(min_px / float(optics.resolution_y()), 0.0, 0.90)
		max_y = clampf(max_px / float(optics.resolution_y()), min_y, 0.95)
		tgt_y = clampf(tgt_px / float(optics.resolution_y()), 0.0, 0.95)
	else:
		var min_p := clampf(float(params.get("min_overlap_pct", 10.0)), 0.0, 90.0) * 0.01
		var max_p := clampf(float(params.get("max_overlap_pct", 30.0)), min_p * 100.0, 95.0) * 0.01
		var tgt_p := clampf(float(params.get("target_overlap_pct", 15.0)), 0.0, 95.0) * 0.01
		min_x = min_p; max_x = max_p; tgt_x = tgt_p
		min_y = min_p; max_y = max_p; tgt_y = tgt_p

	return {
		"unit": unit,
		"min_x": min_x, "max_x": max_x, "tgt_x": tgt_x,
		"min_y": min_y, "max_y": max_y, "tgt_y": tgt_y,
	}


static func _auto_count_and_overlap(desired_deg: float, fov_deg: float, o_min: float, o_max: float, o_tgt: float) -> Dictionary:
	if desired_deg <= fov_deg + 1e-6:
		return { "count": 1, "overlap": o_tgt, "covered_deg": fov_deg }
	var max_step := maxf(0.01, fov_deg * (1.0 - o_min))
	var n := 1 + int(ceil((desired_deg - fov_deg) / max_step - 1e-9))
	n = maxi(1, n)
	var fit_overlap := 1.0 - (desired_deg - fov_deg) / (float(n - 1) * fov_deg)
	var used_overlap := clampf(fit_overlap, o_min, o_max)
	var covered := fov_deg + float(n - 1) * fov_deg * (1.0 - used_overlap)
	return { "count": n, "overlap": used_overlap, "covered_deg": covered }


static func solve(optics: OpticsCalculator, params: Dictionary) -> Dictionary:
	var p := default_params()
	for k in params.keys():
		p[k] = params[k]

	var fov_x := optics.fov_x_deg()
	var fov_y := optics.fov_y_deg()
	var ov := _get_overlap_fractions(optics, p)
	var sizing: int = int(p["sizing_mode"])
	var proj: int = int(p["projection"])
	var center_ra := AstroMath.wrap_deg_360(float(p["center_ra_deg"]))
	var center_dec := clampf(float(p["center_dec_deg"]), -90.0, 90.0)
	var pa_deg := AstroMath.wrap_deg_360(float(p["pa_deg"]))

	# Full-sky and hemisphere modes always use Spherical Rings geometry
	if sizing in [SizingMode.HEMISPHERE_NORTH, SizingMode.HEMISPHERE_SOUTH, SizingMode.HEMISPHERE_LOCAL, SizingMode.FULL_SKY]:
		return _solve_spherical_rings(optics, p, ov, sizing)

	if proj == ProjectionMode.SPHERICAL_RINGS:
		return _solve_spherical_rings(optics, p, ov, sizing)

	var cols := maxi(1, int(p["cols"]))
	var rows := maxi(1, int(p["rows"]))
	var used_ox: float = ov["tgt_x"]
	var used_oy: float = ov["tgt_y"]
	var desired_w := maxf(0.05, float(p["desired_width_deg"]))
	var desired_h := maxf(0.05, float(p["desired_height_deg"]))

	if sizing == SizingMode.PAINTED_REGION or sizing == SizingMode.ANGULAR_AREA:
		var sol_x := _auto_count_and_overlap(desired_w, fov_x, ov["min_x"], ov["max_x"], ov["tgt_x"])
		var sol_y := _auto_count_and_overlap(desired_h, fov_y, ov["min_y"], ov["max_y"], ov["tgt_y"])
		cols = sol_x["count"]
		rows = sol_y["count"]
		used_ox = sol_x["overlap"]
		used_oy = sol_y["overlap"]

	# Clamp giant grids safely so extreme focal lengths cannot freeze UI
	var warnings: Array[String] = []
	if cols * rows > 4000:
		warnings.append("Panel count capped at 4000 for interactive performance.")
		var ratio := sqrt(4000.0 / float(cols * rows))
		cols = maxi(1, int(floor(float(cols) * ratio)))
		rows = maxi(1, int(floor(float(rows) * ratio)))

	var step_x_deg := fov_x * (1.0 - used_ox)
	var step_y_deg := fov_y * (1.0 - used_oy)
	var total_w_deg := fov_x + float(maxi(0, cols - 1)) * step_x_deg
	var total_h_deg := fov_y + float(maxi(0, rows - 1)) * step_y_deg

	# Validate overlap bounds
	var overlap_status := "ok"
	if cols > 1 or rows > 1:
		if used_ox + 1e-4 < ov["min_x"] or used_oy + 1e-4 < ov["min_y"]:
			overlap_status = "below_min"
			warnings.append("Overlap is below the minimum overlap limit.")
		elif used_ox - 1e-4 > ov["max_x"] or used_oy - 1e-4 > ov["max_y"]:
			overlap_status = "above_max"
			warnings.append("Overlap exceeds the maximum overlap limit.")

	if proj == ProjectionMode.GNOMONIC and maxf(total_w_deg, total_h_deg) > 105.0:
		warnings.append("Field > 105° in Gnomonic projection causes severe corner distortion; switch to Rotated Spherical Bands or Azimuthal Equidistant.")

	var master_basis := AstroMath.local_sky_basis(center_ra, center_dec, pa_deg)
	var panels: Array[Dictionary] = []
	var overrides: Dictionary = p.get("panel_overrides", {})

	if proj == ProjectionMode.ROTATED_SPHERICAL and (sizing == SizingMode.PAINTED_REGION or sizing == SizingMode.ANGULAR_AREA):
		# Adaptive columns per latitude band in local rotated frame (prevents excess polar overlap on wide bands)
		var panel_idx := 0
		for r in range(rows):
			var lat_deg := (float(r) - float(rows - 1) * 0.5) * step_y_deg
			lat_deg = clampf(lat_deg, -89.5, 89.5)
			var wide_lat := maxf(0.0, absf(lat_deg) - fov_y * 0.5)
			var cos_wide := maxf(0.08, cos(deg_to_rad(wide_lat)))
			var band_w_deg := minf(360.0, desired_w)
			var row_fov_lon := rad_to_deg(2.0 * atan(tan(deg_to_rad(fov_x * 0.5)) / cos_wide))
			var row_sol := _auto_count_and_overlap(band_w_deg, row_fov_lon, ov["min_x"], ov["max_x"], used_ox)
			var row_cols: int = maxi(1, row_sol["count"])
			var row_step_lon: float = row_fov_lon * (1.0 - float(row_sol["overlap"]))
			for c in range(row_cols):
				panel_idx += 1
				var lon_deg := (float(c) - float(row_cols - 1) * 0.5) * row_step_lon
				var sky_v := AstroMath.rotated_spherical_unproject(center_ra, center_dec, pa_deg, deg_to_rad(lon_deg), deg_to_rad(lat_deg))
				var m_up: Vector3 = master_basis["up"]
				var local_up: Vector3 = m_up - sky_v * m_up.dot(sky_v)
				if local_up.length_squared() < 1e-8:
					local_up = master_basis["forward"]
				var local_pa := AstroMath.compute_local_pa_from_up(sky_v, local_up.normalized())
				var rd := AstroMath.vec_to_ra_dec(sky_v)
				panels.append(_make_panel(panel_idx, r, c, rd.x, rd.y, local_pa, fov_x, fov_y, float(row_sol["overlap"]) * 100.0, used_oy * 100.0, optics, overrides))
	else:
		# Regular X x Y grid in Gnomonic, Azimuthal Equidistant, or Manual Rotated Spherical
		var panel_idx := 0
		var tan_step_x := 2.0 * tan(deg_to_rad(fov_x * 0.5)) * (1.0 - used_ox)
		var tan_step_y := 2.0 * tan(deg_to_rad(fov_y * 0.5)) * (1.0 - used_oy)

		for r in range(rows):
			for c in range(cols):
				panel_idx += 1
				var ox_i := float(c) - float(cols - 1) * 0.5
				var oy_i := float(r) - float(rows - 1) * 0.5
				var sky_v: Vector3

				if proj == ProjectionMode.GNOMONIC:
					var xi := ox_i * tan_step_x
					var eta := oy_i * tan_step_y
					sky_v = AstroMath.gnomonic_unproject(center_ra, center_dec, pa_deg, xi, eta)
				elif proj == ProjectionMode.AZIMUTHAL_EQUIDISTANT:
					var x_rad := deg_to_rad(ox_i * step_x_deg)
					var y_rad := deg_to_rad(oy_i * step_y_deg)
					sky_v = AstroMath.azeq_unproject(center_ra, center_dec, pa_deg, x_rad, y_rad)
				else:
					# Manual Rotated Spherical X x Y
					var lon_rad := deg_to_rad(ox_i * step_x_deg)
					var lat_rad := deg_to_rad(clampf(oy_i * step_y_deg, -89.5, 89.5))
					sky_v = AstroMath.rotated_spherical_unproject(center_ra, center_dec, pa_deg, lon_rad, lat_rad)

				var local_pa := AstroMath.compute_local_pa_from_up(sky_v, master_basis["up"])
				var rd := AstroMath.vec_to_ra_dec(sky_v)
				panels.append(_make_panel(panel_idx, r, c, rd.x, rd.y, local_pa, fov_x, fov_y, used_ox * 100.0, used_oy * 100.0, optics, overrides))

	return {
		"name": str(p["name"]),
		"epoch": "J2000",
		"center_ra_deg": center_ra,
		"center_dec_deg": center_dec,
		"pa_deg": pa_deg,
		"projection": proj,
		"projection_name": PROJECTION_NAMES[clampi(proj, 0, PROJECTION_NAMES.size() - 1)],
		"sizing_mode": sizing,
		"sizing_name": SIZING_NAMES[clampi(sizing, 0, SIZING_NAMES.size() - 1)],
		"cols": cols,
		"rows": rows,
		"desired_width_deg": desired_w,
		"desired_height_deg": desired_h,
		"covered_width_deg": snapped(total_w_deg, 0.01),
		"covered_height_deg": snapped(total_h_deg, 0.01),
		"overlap_unit": ov["unit"],
		"actual_overlap_x_pct": snapped(used_ox * 100.0, 0.1),
		"actual_overlap_y_pct": snapped(used_oy * 100.0, 0.1),
		"actual_overlap_x_px": snapped(used_ox * float(optics.resolution_x()), 1.0),
		"actual_overlap_y_px": snapped(used_oy * float(optics.resolution_y()), 1.0),
		"min_overlap_pct": float(p["min_overlap_pct"]),
		"max_overlap_pct": float(p["max_overlap_pct"]),
		"min_overlap_px": float(p["min_overlap_px"]),
		"max_overlap_px": float(p["max_overlap_px"]),
		"overlap_status": overlap_status,
		"warnings": warnings,
		"optics": optics.to_dict(),
		"panel_count": panels.size(),
		"panels": panels,
		"params": p,
	}


static func _solve_spherical_rings(optics: OpticsCalculator, p: Dictionary, ov: Dictionary, sizing: int) -> Dictionary:
	## Cosine-adapted spherical ring tiling for Full Sky, Northern/Southern Hemisphere,
	## Local Visible Hemisphere, or wide Spherical Rings regions with guaranteed >= min_overlap.
	var fov_x := optics.fov_x_deg()
	var fov_y := optics.fov_y_deg()
	var ox_min: float = ov["min_x"]
	var oy_min: float = ov["min_y"]
	var overrides: Dictionary = p.get("panel_overrides", {})
	var warnings: Array[String] = []

	var lat_min := -90.0
	var lat_max := 90.0
	var use_local_zenith := false

	if sizing == SizingMode.HEMISPHERE_NORTH:
		lat_min = 0.0; lat_max = 90.0
	elif sizing == SizingMode.HEMISPHERE_SOUTH:
		lat_min = -90.0; lat_max = 0.0
	elif sizing == SizingMode.HEMISPHERE_LOCAL:
		lat_min = clampf(float(p.get("local_min_alt_deg", 15.0)), 0.0, 80.0)
		lat_max = 90.0
		use_local_zenith = true
	elif sizing == SizingMode.FULL_SKY:
		lat_min = -90.0; lat_max = 90.0
	else:
		# Custom angular height band around center_dec
		var half_h := clampf(float(p["desired_height_deg"]) * 0.5, fov_y * 0.5, 90.0)
		var cdec := clampf(float(p["center_dec_deg"]), -90.0, 90.0)
		lat_min = maxf(-90.0, cdec - half_h)
		lat_max = minf(90.0, cdec + half_h)

	var include_north_cap := lat_max >= 89.9
	var include_south_cap := lat_min <= -89.9
	var cap_radius := minf(fov_x, fov_y) * 0.5

	var band_top := (90.0 - cap_radius * (1.0 - oy_min)) if include_north_cap else (lat_max - fov_y * 0.5)
	var band_bot := (-90.0 + cap_radius * (1.0 - oy_min)) if include_south_cap else (lat_min + fov_y * 0.5)

	var ring_lats: Array[float] = []
	if band_top >= band_bot:
		var span := band_top - band_bot
		var max_step_y := maxf(0.1, fov_y * (1.0 - oy_min))
		var n_rings := 1 + int(ceil(span / max_step_y - 1e-9))
		if n_rings == 1:
			ring_lats.append(0.5 * (band_bot + band_top))
		else:
			for r in range(n_rings):
				ring_lats.append(lerpf(band_bot, band_top, float(r) / float(n_rings - 1)))

	# If covering Local Visible Hemisphere, compute inverse of local horizon basis so +Y_local -> J2000 Zenith
	var local_to_j2000 := Basis.IDENTITY
	if use_local_zenith:
		var j2000_to_local := AstroMath.sky_dome_basis_for_local_horizon(
			float(p["observer_lat_deg"]),
			float(p["observer_lon_deg"]),
			float(p["unix_time"])
		)
		local_to_j2000 = j2000_to_local.transposed()

	var panels: Array[Dictionary] = []
	var panel_idx := 0
	var max_panels := 4000
	var actual_oy := oy_min
	if ring_lats.size() >= 2:
		var actual_dy := absf(ring_lats[1] - ring_lats[0])
		actual_oy = clampf(1.0 - actual_dy / fov_y, 0.0, 0.95)

	var min_actual_ox := 1.0
	var pa_offset := float(p.get("pa_deg", 0.0))

	if include_south_cap:
		panel_idx += 1
		var v_cap := local_to_j2000 * Vector3(0.0, -1.0, 0.0) if use_local_zenith else Vector3(0.0, -1.0, 0.0)
		var rd := AstroMath.vec_to_ra_dec(v_cap)
		panels.append(_make_panel(panel_idx, 0, 0, rd.x, rd.y, AstroMath.wrap_deg_360(pa_offset), fov_x, fov_y, ox_min * 100.0, actual_oy * 100.0, optics, overrides))

	var row_num := 1 if include_south_cap else 0
	for lat_deg in ring_lats:
		var wide_lat := 0.0
		if lat_deg - fov_y * 0.5 > 0.0:
			wide_lat = lat_deg - fov_y * 0.5
		elif lat_deg + fov_y * 0.5 < 0.0:
			wide_lat = -(lat_deg + fov_y * 0.5)
		else:
			wide_lat = 0.0

		var cos_wide := maxf(0.04, cos(deg_to_rad(wide_lat)))
		var frame_lon_span := rad_to_deg(2.0 * atan(tan(deg_to_rad(fov_x * 0.5)) / cos_wide))
		var max_step_lon := maxf(0.1, frame_lon_span * (1.0 - ox_min))
		var n_cols := maxi(1, int(ceil(360.0 / max_step_lon - 1e-9)))
		var step_lon := 360.0 / float(n_cols)
		var ring_ox := clampf(1.0 - step_lon / frame_lon_span, 0.0, 0.95)
		min_actual_ox = minf(min_actual_ox, ring_ox)

		for c in range(n_cols):
			if panels.size() >= max_panels:
				if warnings.is_empty():
					warnings.append("Full-sky/hemisphere panel count exceeded %d with current focal length; truncated for VR performance." % max_panels)
				break
			panel_idx += 1
			var lon_deg := AstroMath.wrap_deg_360(float(c) * step_lon + pa_offset)
			var ra_out := lon_deg
			var dec_out := lat_deg
			var pa_out := 0.0

			if use_local_zenith:
				# Local alt=lat_deg, az=lon_deg -> horizontal vector -> J2000
				var alt_r := deg_to_rad(lat_deg)
				var az_r := deg_to_rad(lon_deg)
				var h_vec := Vector3(cos(alt_r) * sin(az_r), sin(alt_r), -cos(alt_r) * cos(az_r))
				var j_vec := (local_to_j2000 * h_vec).normalized()
				var zenith_j := (local_to_j2000 * Vector3.UP).normalized()
				var rd := AstroMath.vec_to_ra_dec(j_vec)
				ra_out = rd.x
				dec_out = rd.y
				pa_out = AstroMath.compute_local_pa_from_up(j_vec, zenith_j)
			panels.append(_make_panel(panel_idx, row_num, c, ra_out, dec_out, pa_out, fov_x, fov_y, ring_ox * 100.0, actual_oy * 100.0, optics, overrides))
		row_num += 1
		if panels.size() >= max_panels:
			break

	if include_north_cap and panels.size() < max_panels:
		panel_idx += 1
		var v_cap := local_to_j2000 * Vector3(0.0, 1.0, 0.0) if use_local_zenith else Vector3(0.0, 1.0, 0.0)
		var rd := AstroMath.vec_to_ra_dec(v_cap)
		panels.append(_make_panel(panel_idx, row_num, 0, rd.x, rd.y, AstroMath.wrap_deg_360(pa_offset), fov_x, fov_y, ox_min * 100.0, actual_oy * 100.0, optics, overrides))

	if min_actual_ox > 0.999:
		min_actual_ox = ox_min

	var center_dec_out := 0.5 * (lat_min + lat_max)
	var center_ra_out := float(p["center_ra_deg"])
	if use_local_zenith:
		var z_rd := AstroMath.vec_to_ra_dec((local_to_j2000 * Vector3.UP).normalized())
		center_ra_out = z_rd.x
		center_dec_out = z_rd.y

	return {
		"name": str(p["name"]),
		"epoch": "J2000",
		"center_ra_deg": center_ra_out,
		"center_dec_deg": center_dec_out,
		"pa_deg": pa_offset,
		"projection": ProjectionMode.SPHERICAL_RINGS,
		"projection_name": PROJECTION_NAMES[ProjectionMode.SPHERICAL_RINGS],
		"sizing_mode": sizing,
		"sizing_name": SIZING_NAMES[clampi(sizing, 0, SIZING_NAMES.size() - 1)],
		"cols": 0,
		"rows": row_num + (1 if include_north_cap else 0),
		"desired_width_deg": 360.0,
		"desired_height_deg": lat_max - lat_min,
		"covered_width_deg": 360.0,
		"covered_height_deg": lat_max - lat_min,
		"overlap_unit": ov["unit"],
		"actual_overlap_x_pct": snapped(min_actual_ox * 100.0, 0.1),
		"actual_overlap_y_pct": snapped(actual_oy * 100.0, 0.1),
		"actual_overlap_x_px": snapped(min_actual_ox * float(optics.resolution_x()), 1.0),
		"actual_overlap_y_px": snapped(actual_oy * float(optics.resolution_y()), 1.0),
		"min_overlap_pct": float(p["min_overlap_pct"]),
		"max_overlap_pct": float(p["max_overlap_pct"]),
		"min_overlap_px": float(p["min_overlap_px"]),
		"max_overlap_px": float(p["max_overlap_px"]),
		"overlap_status": "ok",
		"warnings": warnings,
		"optics": optics.to_dict(),
		"panel_count": panels.size(),
		"panels": panels,
		"params": p,
	}


static func _make_panel(
	index: int,
	row: int,
	col: int,
	ra_deg: float,
	dec_deg: float,
	pa_deg: float,
	fov_x: float,
	fov_y: float,
	ov_x_pct: float,
	ov_y_pct: float,
	optics: OpticsCalculator,
	overrides: Dictionary
) -> Dictionary:
	var pid := "R%d_C%d" % [row + 1, col + 1]
	var final_ra := AstroMath.wrap_deg_360(ra_deg)
	var final_dec := clampf(dec_deg, -90.0, 90.0)
	var final_pa := AstroMath.wrap_deg_360(pa_deg)
	var enabled := true
	var custom := false

	if overrides.has(pid):
		var ov_d: Dictionary = overrides[pid]
		if ov_d.has("ra_deg"):
			final_ra = AstroMath.wrap_deg_360(float(ov_d["ra_deg"]))
			custom = true
		if ov_d.has("dec_deg"):
			final_dec = clampf(float(ov_d["dec_deg"]), -90.0, 90.0)
			custom = true
		if ov_d.has("pa_deg"):
			final_pa = AstroMath.wrap_deg_360(float(ov_d["pa_deg"]))
			custom = true
		if ov_d.has("enabled"):
			enabled = bool(ov_d["enabled"])

	return {
		"index": index,
		"id": pid,
		"label": "Panel %d (%s)" % [index, pid],
		"row": row,
		"col": col,
		"ra_deg": snapped(final_ra, 0.0001),
		"dec_deg": snapped(final_dec, 0.0001),
		"ra_hms": AstroMath.format_ra_hms(final_ra),
		"dec_dms": AstroMath.format_dec_dms(final_dec),
		"pa_deg": snapped(final_pa, 0.1),
		"fov_x_deg": snapped(fov_x, 0.0001),
		"fov_y_deg": snapped(fov_y, 0.0001),
		"overlap_x_pct": snapped(ov_x_pct, 0.1),
		"overlap_y_pct": snapped(ov_y_pct, 0.1),
		"overlap_x_px": snapped(ov_x_pct * 0.01 * float(optics.resolution_x()), 1.0),
		"overlap_y_px": snapped(ov_y_pct * 0.01 * float(optics.resolution_y()), 1.0),
		"enabled": enabled,
		"custom_override": custom,
	}
