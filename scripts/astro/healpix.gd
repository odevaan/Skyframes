class_name Healpix
extends RefCounted

## Strictly equal-area HEALPix spherical pixelization (12 base diamond faces, Górski et al. 2005).
##
## Every pixel across the entire celestial sphere (equator to poles) covers the EXACT SAME solid
## angle, completely eliminating polar pixel narrowing.
##
## Tile pyramid geometry:
##   TILE_SIZE = 412 px (divisible by 2 for 2x2 parent aggregation: 206 px quadrants)
##   MAX_ORDER = 8  -> 2^8 = 256 tiles per base face side -> Nside = 105,472
##   Base face equal-area side = sqrt(pi/3) * 206264.806" = 211,076.3"
##   Order 8 native pixel scale = 211,076.3" / 105,472 = 2.00125 arcsec/px (exact 2" ceiling!)
##   Order 7 = 4.00"/px, Order 6 = 8.00"/px, Order 5 = 16.0"/px, ..., Order 0 = 512.3"/px.

const NUM_FACES := 12
const TILE_SIZE := 412
const MAX_ORDER := 8
const MAX_RESOLUTION_ARCSEC := 2.0
const FACE_SIDE_ARCSEC := 211076.303754  # sqrt(PI / 3.0) * 206264.806247


static func pixel_scale_arcsec_for_order(order: int) -> float:
	var n_tiles := float(1 << clampi(order, 0, MAX_ORDER))
	return FACE_SIDE_ARCSEC / (n_tiles * float(TILE_SIZE))


static func choose_order_for_scale(photo_arcsec_per_px: float) -> int:
	## Picks the HEALPix order matching photo_arcsec_per_px without exceeding 2.0"/px ceiling.
	var effective_scale := maxf(photo_arcsec_per_px, MAX_RESOLUTION_ARCSEC)
	for o in range(0, MAX_ORDER + 1):
		if pixel_scale_arcsec_for_order(o) <= effective_scale * 1.12:
			return o
	return MAX_ORDER


static func face_center_ts(face: int) -> Vector2:
	if face < 4:
		return Vector2(float(face) + 0.5, 0.5)
	elif face < 8:
		return Vector2(float(face - 4), 0.0)
	else:
		return Vector2(float(face - 8) + 0.5, -0.5)


static func face_uv_to_radec(face: int, u: float, v: float) -> Vector2:
	## Exact inverse HEALPix mapping: (face in 0..11, u in [0,1], v in [0,1]) -> Vector2(ra_deg, dec_deg).
	var fc := face_center_ts(face)
	var t := fc.x + 0.5 * (u - v)
	var s := fc.y + 0.5 * (u + v - 1.0)

	var z := 0.0
	var phi := 0.0

	if absf(s) <= 0.5:
		z = (4.0 / 3.0) * s
		phi = (PI * 0.5) * fposmod(t, 4.0)
	elif s > 0.5:
		var k := float(face)  # 0..3
		var sigma := clampf(2.0 * (1.0 - s), 0.0, 1.0)
		z = 1.0 - (sigma * sigma) / 3.0
		if sigma > 1e-9:
			var t_local := 0.5 + (t - (k + 0.5)) / sigma
			phi = (PI * 0.5) * fposmod(k + clampf(t_local, 0.0, 1.0), 4.0)
		else:
			phi = (PI * 0.5) * (k + 0.5)
	else:
		var k := float(face - 8)  # 0..3
		var sigma := clampf(2.0 * (1.0 + s), 0.0, 1.0)
		z = -1.0 + (sigma * sigma) / 3.0
		if sigma > 1e-9:
			var t_local := 0.5 + (t - (k + 0.5)) / sigma
			phi = (PI * 0.5) * fposmod(k + clampf(t_local, 0.0, 1.0), 4.0)
		else:
			phi = (PI * 0.5) * (k + 0.5)

	var ra_deg := AstroMath.wrap_deg_360(rad_to_deg(phi))
	var dec_deg := rad_to_deg(asin(clampf(z, -1.0, 1.0)))
	return Vector2(ra_deg, dec_deg)


static func face_uv_to_vec(face: int, u: float, v: float) -> Vector3:
	var rd := face_uv_to_radec(face, u, v)
	return AstroMath.ra_dec_to_vec(rd.x, rd.y)


static func radec_to_face_uv(ra_deg: float, dec_deg: float) -> Dictionary:
	## Exact forward HEALPix mapping: (ra_deg, dec_deg) -> { "face": int, "u": float, "v": float }.
	var phi := deg_to_rad(AstroMath.wrap_deg_360(ra_deg))
	var z := sin(deg_to_rad(clampf(dec_deg, -90.0, 90.0)))
	var tt := (2.0 / PI) * phi  # in [0, 4)

	var t := 0.0
	var s := 0.0
	var face := 0

	if absf(z) <= (2.0 / 3.0):
		t = tt
		s = 0.75 * z
		# Determine which diamond contains (t, s) via rotated diamond indices.
		var jp := int(floor(t + s + 0.5))  # diagonals slope -1
		var jm := int(floor(t - s + 0.5))  # diagonals slope +1
		var band := jp - jm  # +1 = north, 0 = equator, -1 = south
		if band > 0:
			face = posmod(jm, 4)
		elif band < 0:
			face = 8 + posmod(jp, 4)
		else:
			face = 4 + posmod(jp, 4)
	elif z > (2.0 / 3.0):
		var k := clampi(int(floor(tt)), 0, 3)
		var t_local := tt - float(k)
		var sigma := sqrt(maxf(0.0, 3.0 * (1.0 - z)))
		s = 1.0 - 0.5 * sigma
		t = float(k) + 0.5 + sigma * (t_local - 0.5)
		face = k
	else:
		var k := clampi(int(floor(tt)), 0, 3)
		var t_local := tt - float(k)
		var sigma := sqrt(maxf(0.0, 3.0 * (1.0 + z)))
		s = -1.0 + 0.5 * sigma
		t = float(k) + 0.5 + sigma * (t_local - 0.5)
		face = 8 + k

	var fc := face_center_ts(face)
	var dt := t - fc.x
	# Handle periodic wrap on equatorial face 4 (centered at t=0, spans [-0.5, +0.5])
	if dt > 2.0:
		dt -= 4.0
	elif dt < -2.0:
		dt += 4.0
	var ds := s - fc.y

	var u := clampf(dt + ds + 0.5, 0.0, 1.0)
	var v := clampf(-dt + ds + 0.5, 0.0, 1.0)
	return { "face": face, "u": u, "v": v }


static func vec_to_face_uv(v: Vector3) -> Dictionary:
	var rd := AstroMath.vec_to_ra_dec(v)
	return radec_to_face_uv(rd.x, rd.y)


static func radec_to_tile(ra_deg: float, dec_deg: float, order: int) -> Dictionary:
	var fuv := radec_to_face_uv(ra_deg, dec_deg)
	var n := 1 << clampi(order, 0, MAX_ORDER)
	var tx := clampi(int(floor(fuv["u"] * float(n))), 0, n - 1)
	var ty := clampi(int(floor(fuv["v"] * float(n))), 0, n - 1)
	return {
		"order": order,
		"face": int(fuv["face"]),
		"tx": tx,
		"ty": ty,
	}


static func tile_key(order: int, face: int, tx: int, ty: int) -> String:
	return "%d_%d_%d_%d" % [order, face, tx, ty]


static func tile_center_vec(order: int, face: int, tx: int, ty: int) -> Vector3:
	var n := float(1 << clampi(order, 0, MAX_ORDER))
	var u := (float(tx) + 0.5) / n
	var v := (float(ty) + 0.5) / n
	return face_uv_to_vec(face, u, v)


static func build_tile_sphere_mesh(order: int, face: int, tx: int, ty: int, radius: float, subdiv: int = 8) -> ArrayMesh:
	## Builds a smooth curved spherical patch ArrayMesh for a single HEALPix tile,
	## facing inward toward the origin (visible from inside the celestial dome).
	var n := float(1 << clampi(order, 0, MAX_ORDER))
	var u0 := float(tx) / n
	var u1 := float(tx + 1) / n
	var v0 := float(ty) / n
	var v1 := float(ty + 1) / n

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var grid_n := subdiv + 1
	verts.resize(grid_n * grid_n)
	uvs.resize(grid_n * grid_n)

	for iy in range(grid_n):
		var fy := float(iy) / float(subdiv)
		var hv := lerpf(v0, v1, fy)
		for ix in range(grid_n):
			var fx := float(ix) / float(subdiv)
			var hu := lerpf(u0, u1, fx)
			var idx := iy * grid_n + ix
			verts[idx] = face_uv_to_vec(face, hu, hv) * radius
			uvs[idx] = Vector2(fx, fy)

	for iy in range(subdiv):
		for ix in range(subdiv):
			var i00 := iy * grid_n + ix
			var i10 := i00 + 1
			var i01 := i00 + grid_n
			var i11 := i01 + 1
			# Verify winding faces inward toward origin
			var nrm := (verts[i10] - verts[i00]).cross(verts[i01] - verts[i00])
			var inward := nrm.dot(-verts[i00]) > 0.0
			if inward:
				st.set_uv(uvs[i00]); st.add_vertex(verts[i00])
				st.set_uv(uvs[i10]); st.add_vertex(verts[i10])
				st.set_uv(uvs[i11]); st.add_vertex(verts[i11])
				st.set_uv(uvs[i00]); st.add_vertex(verts[i00])
				st.set_uv(uvs[i11]); st.add_vertex(verts[i11])
				st.set_uv(uvs[i01]); st.add_vertex(verts[i01])
			else:
				st.set_uv(uvs[i00]); st.add_vertex(verts[i00])
				st.set_uv(uvs[i11]); st.add_vertex(verts[i11])
				st.set_uv(uvs[i10]); st.add_vertex(verts[i10])
				st.set_uv(uvs[i00]); st.add_vertex(verts[i00])
				st.set_uv(uvs[i01]); st.add_vertex(verts[i01])
				st.set_uv(uvs[i11]); st.add_vertex(verts[i11])

	return st.commit()
