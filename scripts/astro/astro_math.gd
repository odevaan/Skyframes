class_name AstroMath
extends RefCounted

## Core astrometry, spherical geometry, coordinate transforms, and time math.
##
## Coordinate Convention (Inside-Sphere Right-Handed J2000):
##   +Y = North Celestial Pole (Dec = +90 deg)
##   -Z = Vernal Equinox (RA = 0 deg, Dec = 0 deg)
##   -X = RA = 90 deg (6h), Dec = 0 deg  (East is to the LEFT when facing -Z from origin)
## This matches standard astronomical sky charts (North Up, East Left) with zero mirroring.

const DEG2RAD := PI / 180.0
const RAD2DEG := 180.0 / PI
const ARCSEC_PER_RAD := 206264.80624709636


static func wrap_deg_360(deg: float) -> float:
	var v := fmod(deg, 360.0)
	if v < 0.0:
		v += 360.0
	return v


static func wrap_deg_180(deg: float) -> float:
	var v := wrap_deg_360(deg + 180.0) - 180.0
	return v


static func ra_dec_to_vec(ra_deg: float, dec_deg: float) -> Vector3:
	var ra := deg_to_rad(ra_deg)
	var dec := deg_to_rad(dec_deg)
	var cos_dec := cos(dec)
	return Vector3(-cos_dec * sin(ra), sin(dec), -cos_dec * cos(ra))


static func vec_to_ra_dec(v: Vector3) -> Vector2:
	if v.length_squared() < 1e-14:
		return Vector2.ZERO
	var n := v.normalized()
	var dec_rad := asin(clampf(n.y, -1.0, 1.0))
	var ra_rad := atan2(-n.x, -n.z)
	if ra_rad < 0.0:
		ra_rad += TAU
	return Vector2(rad_to_deg(ra_rad), rad_to_deg(dec_rad))


static func angular_separation_deg(ra1_deg: float, dec1_deg: float, ra2_deg: float, dec2_deg: float) -> float:
	var u1 := ra_dec_to_vec(ra1_deg, dec1_deg)
	var u2 := ra_dec_to_vec(ra2_deg, dec2_deg)
	# Numerically stable for arbitrarily small angles (avoids float32 acos(1-eps) precision cliff)
	return rad_to_deg(atan2(u1.cross(u2).length(), clampf(u1.dot(u2), -1.0, 1.0)))


static func local_sky_basis(ra_deg: float, dec_deg: float, pa_deg: float = 0.0) -> Dictionary:
	## Returns orthonormal tangent basis at (ra_deg, dec_deg) on unit celestial sphere:
	##   forward : unit vector pointing to (ra, dec)
	##   north   : unit tangent vector pointing toward NCP  (d(forward)/d(dec))
	##   east    : unit tangent vector pointing toward increasing RA
	##   up      : sensor +Y direction rotated by Position Angle East-of-North
	##   right   : sensor +X direction (West at PA=0, keeping North Up / East Left)
	var ra := deg_to_rad(ra_deg)
	var dec := deg_to_rad(dec_deg)
	var sin_ra := sin(ra)
	var cos_ra := cos(ra)
	var sin_dec := sin(dec)
	var cos_dec := cos(dec)

	var forward := Vector3(-cos_dec * sin_ra, sin_dec, -cos_dec * cos_ra)
	var north := Vector3(sin_dec * sin_ra, cos_dec, sin_dec * cos_ra)
	var east := Vector3(-cos_ra, 0.0, sin_ra)

	var pa := deg_to_rad(pa_deg)
	var cos_pa := cos(pa)
	var sin_pa := sin(pa)
	# Position angle is measured East of North (counter-clockwise on sky looking out).
	var up := (north * cos_pa + east * sin_pa).normalized()
	var right := ((-east) * cos_pa + north * sin_pa).normalized()

	return {
		"forward": forward,
		"north": north,
		"east": east,
		"up": up,
		"right": right,
	}


static func gnomonic_unproject(center_ra_deg: float, center_dec_deg: float, pa_deg: float, xi_rad: float, eta_rad: float) -> Vector3:
	## Maps tangent-plane coordinates (xi = sensor right, eta = sensor up, in tangent radians)
	## onto the unit celestial sphere.
	var b := local_sky_basis(center_ra_deg, center_dec_deg, pa_deg)
	var p: Vector3 = b["forward"] + b["right"] * xi_rad + b["up"] * eta_rad
	return p.normalized()


static func gnomonic_project(center_ra_deg: float, center_dec_deg: float, pa_deg: float, sky_vec: Vector3) -> Dictionary:
	## Projects a unit sky vector onto the tangent plane at (center_ra_deg, center_dec_deg, pa_deg).
	## Returns { "valid": bool, "xi": float, "eta": float } (tangent radians).
	var b := local_sky_basis(center_ra_deg, center_dec_deg, pa_deg)
	var denom := sky_vec.dot(b["forward"])
	if denom <= 1e-6:
		return { "valid": false, "xi": 0.0, "eta": 0.0 }
	var xi := sky_vec.dot(b["right"]) / denom
	var eta := sky_vec.dot(b["up"]) / denom
	return { "valid": true, "xi": xi, "eta": eta }


static func azeq_unproject(center_ra_deg: float, center_dec_deg: float, pa_deg: float, x_rad: float, y_rad: float) -> Vector3:
	## Azimuthal Equidistant (Postel) unprojection from (x_rad, y_rad) angular offsets to unit sphere.
	## Works cleanly all the way to 180 degrees from center without tangent-plane blowup.
	var b := local_sky_basis(center_ra_deg, center_dec_deg, pa_deg)
	var rho := sqrt(x_rad * x_rad + y_rad * y_rad)
	if rho < 1e-10:
		return b["forward"]
	var dir_tangent: Vector3 = (b["right"] * (x_rad / rho) + b["up"] * (y_rad / rho))
	return (b["forward"] * cos(rho) + dir_tangent * sin(rho)).normalized()


static func rotated_spherical_unproject(center_ra_deg: float, center_dec_deg: float, pa_deg: float, lon_rad: float, lat_rad: float) -> Vector3:
	## Maps local spherical (lon_rad, lat_rad) centered on (center_ra_deg, center_dec_deg, pa_deg)
	## onto the unit celestial sphere. Eliminates polar pinch for wide mosaics anywhere on the sky.
	var b := local_sky_basis(center_ra_deg, center_dec_deg, pa_deg)
	var cos_lat := cos(lat_rad)
	var v: Vector3 = (
		b["forward"] * (cos_lat * cos(lon_rad))
		+ b["right"] * (cos_lat * sin(lon_rad))
		+ b["up"] * sin(lat_rad)
	)
	return v.normalized()


static func compute_local_pa_from_up(sky_vec: Vector3, desired_up: Vector3) -> float:
	## Computes the astronomical Position Angle (deg, East of North) at sky_vec
	## that aligns sensor +Y as closely as possible with desired_up.
	var rd := vec_to_ra_dec(sky_vec)
	var b := local_sky_basis(rd.x, rd.y, 0.0)
	var proj_up := (desired_up - sky_vec * desired_up.dot(sky_vec))
	if proj_up.length_squared() < 1e-12:
		return 0.0
	proj_up = proj_up.normalized()
	var c_north := proj_up.dot(b["north"])
	var c_east := proj_up.dot(b["east"])
	return wrap_deg_360(rad_to_deg(atan2(c_east, c_north)))


static func sample_frame_perimeter_3d(
	ra_deg: float,
	dec_deg: float,
	fov_x_deg: float,
	fov_y_deg: float,
	pa_deg: float,
	radius: float,
	segs_per_edge: int = 8
) -> PackedVector3Array:
	## Returns a closed loop of 3D points on a sphere of given radius representing the exact
	## gnomonic footprint of a rectangular camera sensor centered at (ra_deg, dec_deg) with PA.
	var pts := PackedVector3Array()
	var hx := tan(deg_to_rad(clampf(fov_x_deg, 0.01, 160.0) * 0.5))
	var hy := tan(deg_to_rad(clampf(fov_y_deg, 0.01, 160.0) * 0.5))
	var b := local_sky_basis(ra_deg, dec_deg, pa_deg)
	var fwd: Vector3 = b["forward"]
	var rgt: Vector3 = b["right"]
	var upv: Vector3 = b["up"]

	var corners := [
		Vector2(-hx, -hy),
		Vector2(hx, -hy),
		Vector2(hx, hy),
		Vector2(-hx, hy),
	]
	var n_seg := maxi(1, segs_per_edge)
	for edge_idx in range(4):
		var c0: Vector2 = corners[edge_idx]
		var c1: Vector2 = corners[(edge_idx + 1) % 4]
		for s in range(n_seg):
			var t := float(s) / float(n_seg)
			var p2 := c0.lerp(c1, t)
			var v := (fwd + rgt * p2.x + upv * p2.y).normalized()
			pts.append(v * radius)
	if pts.size() > 0:
		pts.append(pts[0])
	return pts


static func sample_frame_corners_radec(
	ra_deg: float,
	dec_deg: float,
	fov_x_deg: float,
	fov_y_deg: float,
	pa_deg: float
) -> Array[Vector2]:
	var hx := tan(deg_to_rad(clampf(fov_x_deg, 0.01, 160.0) * 0.5))
	var hy := tan(deg_to_rad(clampf(fov_y_deg, 0.01, 160.0) * 0.5))
	var b := local_sky_basis(ra_deg, dec_deg, pa_deg)
	var fwd: Vector3 = b["forward"]
	var rgt: Vector3 = b["right"]
	var upv: Vector3 = b["up"]
	var offsets := [
		Vector2(-hx, -hy),
		Vector2(hx, -hy),
		Vector2(hx, hy),
		Vector2(-hx, hy),
	]
	var out: Array[Vector2] = []
	for o: Vector2 in offsets:
		var v: Vector3 = (fwd + rgt * o.x + upv * o.y).normalized()
		out.append(vec_to_ra_dec(v))
	return out


static func ra_to_hms_dict(ra_deg: float) -> Dictionary:
	var h_total := wrap_deg_360(ra_deg) / 15.0
	var h := int(floor(h_total))
	var rem_m := (h_total - float(h)) * 60.0
	var m := int(floor(rem_m))
	var s := (rem_m - float(m)) * 60.0
	if s >= 59.995:
		s = 0.0
		m += 1
		if m >= 60:
			m = 0
			h = (h + 1) % 24
	return { "hours": h, "minutes": m, "seconds": s }


static func dec_to_dms_dict(dec_deg: float) -> Dictionary:
	var neg := dec_deg < 0.0
	var a := absf(clampf(dec_deg, -90.0, 90.0))
	var d := int(floor(a))
	var rem_m := (a - float(d)) * 60.0
	var m := int(floor(rem_m))
	var s := (rem_m - float(m)) * 60.0
	if s >= 59.995:
		s = 0.0
		m += 1
		if m >= 60:
			m = 0
			d += 1
	return { "negative": neg, "degrees": d, "minutes": m, "seconds": s }


static func format_ra_hms(ra_deg: float) -> String:
	var d := ra_to_hms_dict(ra_deg)
	return "%02dh %02dm %04.1fs" % [d["hours"], d["minutes"], d["seconds"]]


static func format_dec_dms(dec_deg: float) -> String:
	var d := dec_to_dms_dict(dec_deg)
	var sign_str := "-" if d["negative"] else "+"
	return "%s%02d° %02d' %04.1f\"" % [sign_str, d["degrees"], d["minutes"], d["seconds"]]


static func bv_to_color(bv: float) -> Color:
	## Converts stellar B-V color index (-0.4 blue O/B to +2.0 red M) to natural RGB color.
	var t := clampf(bv, -0.4, 2.0)
	var r := 1.0
	var g := 1.0
	var b := 1.0
	if t < 0.0:
		var k := (t + 0.4) / 0.4
		r = lerpf(0.62, 0.84, k)
		g = lerpf(0.75, 0.90, k)
		b = 1.0
	elif t < 0.4:
		var k := t / 0.4
		r = lerpf(0.84, 1.0, k)
		g = lerpf(0.90, 0.98, k)
		b = lerpf(1.0, 0.96, k)
	elif t < 0.8:
		var k := (t - 0.4) / 0.4
		r = 1.0
		g = lerpf(0.98, 0.88, k)
		b = lerpf(0.96, 0.72, k)
	elif t < 1.4:
		var k := (t - 0.8) / 0.6
		r = 1.0
		g = lerpf(0.88, 0.68, k)
		b = lerpf(0.72, 0.42, k)
	else:
		var k := (t - 1.4) / 0.6
		r = 1.0
		g = lerpf(0.68, 0.48, k)
		b = lerpf(0.42, 0.25, k)
	return Color(r, g, b, 1.0)


# --- Sidereal Time & Local Horizon (Alt/Az) ---

static func julian_date_from_unix(unix_time: float) -> float:
	return unix_time / 86400.0 + 2440587.5


static func gmst_deg_from_jd(jd: float) -> float:
	var d := jd - 2451545.0
	var t := d / 36525.0
	var gmst := 280.46061837 + 360.98564736629 * d + 0.000387933 * t * t - (t * t * t) / 38710000.0
	return wrap_deg_360(gmst)


static func lst_deg(unix_time: float, lon_deg: float) -> float:
	var jd := julian_date_from_unix(unix_time)
	return wrap_deg_360(gmst_deg_from_jd(jd) + lon_deg)


static func equatorial_to_altaz(ra_deg: float, dec_deg: float, lat_deg: float, lon_deg: float, unix_time: float) -> Vector2:
	## Returns Vector2(alt_deg, az_deg) where az_deg is 0=North, 90=East, 180=South, 270=West.
	var lst := lst_deg(unix_time, lon_deg)
	var ha := deg_to_rad(wrap_deg_180(lst - ra_deg))
	var dec := deg_to_rad(dec_deg)
	var lat := deg_to_rad(lat_deg)

	var sin_alt := sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(ha)
	var alt := asin(clampf(sin_alt, -1.0, 1.0))

	var north_comp := cos(lat) * sin(dec) - sin(lat) * cos(dec) * cos(ha)
	var east_comp := -cos(dec) * sin(ha)
	var az := atan2(east_comp, north_comp)
	if az < 0.0:
		az += TAU
	return Vector2(rad_to_deg(alt), rad_to_deg(az))


static func altaz_to_equatorial(alt_deg: float, az_deg: float, lat_deg: float, lon_deg: float, unix_time: float) -> Vector2:
	## Inverse of equatorial_to_altaz. Returns Vector2(ra_deg, dec_deg).
	var alt := deg_to_rad(alt_deg)
	var az := deg_to_rad(az_deg)
	var lat := deg_to_rad(lat_deg)

	var sin_dec := sin(alt) * sin(lat) + cos(alt) * cos(lat) * cos(az)
	var dec := asin(clampf(sin_dec, -1.0, 1.0))

	var sin_ha := -cos(alt) * sin(az)
	var cos_ha := sin(alt) * cos(lat) - cos(alt) * sin(lat) * cos(az)
	var ha_deg := rad_to_deg(atan2(sin_ha, cos_ha))
	var lst := lst_deg(unix_time, lon_deg)
	var ra_deg := wrap_deg_360(lst - ha_deg)
	return Vector2(ra_deg, rad_to_deg(dec))


static func airmass_from_alt(alt_deg: float) -> float:
	if alt_deg <= 0.0:
		return INF
	# Pickering (2002) formula — accurate down to the horizon
	var h := maxf(alt_deg, 0.5)
	var arg := deg_to_rad(h + 244.0 / (165.0 + 47.0 * pow(h, 1.1)))
	return 1.0 / sin(arg)


static func sky_dome_basis_for_local_horizon(lat_deg: float, lon_deg: float, unix_time: float) -> Basis:
	## Pure proper 3D rotation (det = +1) mapping J2000 sky vectors into local horizontal VR frame:
	##   +Y = Zenith, -Z = North, +X = East, +Z = South, -X = West.
	var lst := lst_deg(unix_time, lon_deg)
	var phi := deg_to_rad(lat_deg)
	var sin_p := sin(phi)
	var cos_p := cos(phi)

	# Transform each J2000 basis axis directly:
	# Axis +X in J2000 is (RA=270, Dec=0); +Y is (Dec=+90); +Z is (RA=180, Dec=0).
	var j_axes := [
		Vector2(270.0, 0.0),
		Vector2(0.0, 90.0),
		Vector2(180.0, 0.0),
	]
	var cols: Array[Vector3] = []
	for rd in j_axes:
		var ha := deg_to_rad(lst - rd.x)
		var dec := deg_to_rad(rd.y)
		var east := -cos(dec) * sin(ha)
		var up := sin_p * sin(dec) + cos_p * cos(dec) * cos(ha)
		var north := cos_p * sin(dec) - sin_p * cos(dec) * cos(ha)
		cols.append(Vector3(east, up, -north))
	return Basis(cols[0], cols[1], cols[2]).orthonormalized()


# --- Solar & Lunar Ephemeris (Day/Night Terminator, Moon Phase & Illumination) ---

static func sun_equatorial_radec(unix_time: float) -> Vector2:
	## Accurate low-precision USNO solar RA/Dec in degrees (~0.01 deg accuracy).
	var jd := julian_date_from_unix(unix_time)
	var d := jd - 2451545.0
	var g := deg_to_rad(wrap_deg_360(357.529 + 0.98560028 * d))
	var q := wrap_deg_360(280.459 + 0.98564736 * d)
	var l_rad := deg_to_rad(wrap_deg_360(q + 1.915 * sin(g) + 0.020 * sin(2.0 * g)))
	var eps := deg_to_rad(23.439 - 0.00000036 * d)
	var ra_deg := wrap_deg_360(rad_to_deg(atan2(cos(eps) * sin(l_rad), cos(l_rad))))
	var dec_deg := rad_to_deg(asin(clampf(sin(eps) * sin(l_rad), -1.0, 1.0)))
	return Vector2(ra_deg, dec_deg)


static func subsolar_latlon(unix_time: float) -> Vector2:
	## Returns Vector2(lat_deg, lon_deg) of the subsolar point on Earth at unix_time.
	var jd := julian_date_from_unix(unix_time)
	var sun_rd := sun_equatorial_radec(unix_time)
	var gmst := gmst_deg_from_jd(jd)
	var sub_lon := wrap_deg_180(sun_rd.x - gmst)
	return Vector2(sun_rd.y, sub_lon)


static func moon_equatorial_radec(unix_time: float) -> Vector2:
	## Simplified Meeus/Schlyter geocentric lunar RA/Dec in degrees (~0.3 deg accuracy).
	var jd := julian_date_from_unix(unix_time)
	var d := jd - 2451545.0
	var g_sun := deg_to_rad(wrap_deg_360(357.529 + 0.98560028 * d))
	var q_sun := wrap_deg_360(280.459 + 0.98564736 * d)
	var sun_l := deg_to_rad(wrap_deg_360(q_sun + 1.915 * sin(g_sun) + 0.020 * sin(2.0 * g_sun)))

	var l_moon := deg_to_rad(wrap_deg_360(218.316 + 13.176396 * d))
	var m_moon := deg_to_rad(wrap_deg_360(134.963 + 13.064993 * d))
	var f_moon := deg_to_rad(wrap_deg_360(93.272 + 13.229350 * d))
	var d_elong := l_moon - sun_l

	var lam := l_moon + deg_to_rad(
		6.289 * sin(m_moon)
		+ 1.274 * sin(2.0 * d_elong - m_moon)
		+ 0.658 * sin(2.0 * d_elong)
		+ 0.214 * sin(2.0 * m_moon)
		- 0.186 * sin(g_sun)
	)
	var bet := deg_to_rad(5.128 * sin(f_moon) + 0.280 * sin(m_moon + f_moon))
	var eps := deg_to_rad(23.439 - 0.00000036 * d)

	var sin_dec := sin(bet) * cos(eps) + cos(bet) * sin(eps) * sin(lam)
	var dec_deg := rad_to_deg(asin(clampf(sin_dec, -1.0, 1.0)))
	var y_ra := sin(lam) * cos(eps) - tan(bet) * sin(eps)
	var x_ra := cos(lam)
	var ra_deg := wrap_deg_360(rad_to_deg(atan2(y_ra, x_ra)))
	return Vector2(ra_deg, dec_deg)


static func sublunar_latlon(unix_time: float) -> Vector2:
	## Returns Vector2(lat_deg, lon_deg) of the sublunar point on Earth at unix_time.
	var jd := julian_date_from_unix(unix_time)
	var moon_rd := moon_equatorial_radec(unix_time)
	var gmst := gmst_deg_from_jd(jd)
	return Vector2(moon_rd.y, wrap_deg_180(moon_rd.x - gmst))


static func moon_phase_info(unix_time: float) -> Dictionary:
	## Returns illumination [0..1], elongation_deg [0..360], age_days [0..29.53], phase_name, ra_deg, dec_deg.
	var sun_rd := sun_equatorial_radec(unix_time)
	var moon_rd := moon_equatorial_radec(unix_time)
	var sep_deg := angular_separation_deg(sun_rd.x, sun_rd.y, moon_rd.x, moon_rd.y)
	var illum := 0.5 * (1.0 - cos(deg_to_rad(sep_deg)))
	var d_ra := wrap_deg_360(moon_rd.x - sun_rd.x)
	var waxing := d_ra < 180.0
	var cycle_deg := sep_deg if waxing else (360.0 - sep_deg)
	var age_days := (cycle_deg / 360.0) * 29.530588

	var pname := "Full Moon"
	if cycle_deg < 12.0 or cycle_deg > 348.0:
		pname = "New Moon"
	elif cycle_deg < 78.0:
		pname = "Waxing Crescent"
	elif cycle_deg < 102.0:
		pname = "First Quarter"
	elif cycle_deg < 168.0:
		pname = "Waxing Gibbous"
	elif cycle_deg < 192.0:
		pname = "Full Moon"
	elif cycle_deg < 258.0:
		pname = "Waning Gibbous"
	elif cycle_deg < 282.0:
		pname = "Last Quarter"
	else:
		pname = "Waning Crescent"

	return {
		"ra_deg": moon_rd.x,
		"dec_deg": moon_rd.y,
		"sun_ra_deg": sun_rd.x,
		"sun_dec_deg": sun_rd.y,
		"illumination": illum,
		"illumination_pct": int(round(illum * 100.0)),
		"elongation_deg": cycle_deg,
		"age_days": age_days,
		"waxing": waxing,
		"phase_name": pname,
	}


static func darkness_category(sun_alt_deg: float) -> String:
	if sun_alt_deg > 0.0:
		return "Daylight"
	elif sun_alt_deg > -6.0:
		return "Civil Twilight"
	elif sun_alt_deg > -12.0:
		return "Nautical Twilight"
	elif sun_alt_deg > -18.0:
		return "Astronomical Twilight"
	else:
		return "Astronomical Night"
