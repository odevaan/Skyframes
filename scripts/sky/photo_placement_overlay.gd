class_name PhotoPlacementOverlay
extends Node3D

## Interactive 3D translucent photo preview rendered directly on the celestial dome.
## Lets the user roughly position, scale (FoV height), and rotate an un-solved astrophotograph
## against Skyframes' HYG stars, constellations, and OpenNGC DSO outlines to guide ASTAP
## into an instant (~0.4-3s) local plate solve regardless of hemisphere, lens, or cropping.

const OVERLAY_RADIUS := 93.1
const BORDER_RADIUS := 92.95
const GRID_SUBDIV := 12

var active: bool = false
var image_path: String = ""
var img_width: int = 0
var img_height: int = 0
var aspect_ratio: float = 1.5

var center_ra_deg: float = 0.0
var center_dec_deg: float = 0.0
var fov_y_deg: float = 5.0
var pa_deg: float = 0.0
var preview_opacity: float = 0.60
var search_radius_deg: float = 25.0

var _photo_mi: MeshInstance3D
var _photo_mat: StandardMaterial3D
var _border_mi: MeshInstance3D
var _border_mat: StandardMaterial3D
var _badge_lbl: Label3D


func _ready() -> void:
	_photo_mat = StandardMaterial3D.new()
	_photo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_photo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_photo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_photo_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_photo_mat.albedo_color = Color(1.0, 1.0, 1.0, preview_opacity)
	_photo_mat.render_priority = 4

	_photo_mi = MeshInstance3D.new()
	_photo_mi.name = "PhotoGhostMesh"
	_photo_mi.material_override = _photo_mat
	add_child(_photo_mi)

	_border_mat = StandardMaterial3D.new()
	_border_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_border_mat.vertex_color_use_as_albedo = true
	_border_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_border_mat.render_priority = 6

	_border_mi = MeshInstance3D.new()
	_border_mi.name = "PhotoGhostBorder"
	_border_mi.material_override = _border_mat
	add_child(_border_mi)

	_badge_lbl = Label3D.new()
	_badge_lbl.name = "PhotoGhostBadge"
	_badge_lbl.font_size = 24
	_badge_lbl.pixel_size = 0.052
	_badge_lbl.modulate = Color(1.0, 0.88, 0.36, 0.96)
	_badge_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_badge_lbl.visible = false
	add_child(_badge_lbl)

	visible = false


func begin_placement(
	path: String,
	init_ra_deg: float,
	init_dec_deg: float,
	init_fov_y_deg: float = 5.0,
	init_pa_deg: float = 0.0,
	init_radius_deg: float = 25.0
) -> Dictionary:
	## Loads the photo into a lightweight preview texture and displays it on the celestial sphere.
	var img := AstapSolver.load_astro_image(path)
	if img == null:
		return { "ok": false, "error": "Could not load image preview: " + path }

	img_width = img.get_width()
	img_height = img.get_height()
	aspect_ratio = float(img_width) / maxf(1.0, float(img_height))
	image_path = path

	# Downsample preview copy to <= 1024px wide for instant 90Hz VR rendering (ASTAP still solves full-res file!)
	var preview_img := img
	var max_side := maxi(img_width, img_height)
	if max_side > 1024:
		var scale_f := 1024.0 / float(max_side)
		preview_img = img.duplicate() as Image
		preview_img.resize(maxi(64, int(round(float(img_width) * scale_f))), maxi(64, int(round(float(img_height) * scale_f))), Image.INTERPOLATE_BILINEAR)
	preview_img.generate_mipmaps()
	_photo_mat.albedo_texture = ImageTexture.create_from_image(preview_img)

	center_ra_deg = AstroMath.wrap_deg_360(init_ra_deg)
	center_dec_deg = clampf(init_dec_deg, -89.8, 89.8)
	fov_y_deg = clampf(init_fov_y_deg, 0.25, 75.0)
	pa_deg = AstroMath.wrap_deg_360(init_pa_deg)
	search_radius_deg = clampf(init_radius_deg, 5.0, 90.0)
	active = true
	visible = true
	_rebuild_geometry()

	return {
		"ok": true,
		"width": img_width,
		"height": img_height,
		"aspect": aspect_ratio,
		"ra_deg": center_ra_deg,
		"dec_deg": center_dec_deg,
		"fov_y_deg": fov_y_deg,
		"pa_deg": pa_deg,
		"search_radius_deg": search_radius_deg,
	}


func end_placement() -> void:
	active = false
	visible = false
	image_path = ""
	if _photo_mi != null:
		_photo_mi.mesh = null
	if _border_mi != null:
		_border_mi.mesh = null
	if _badge_lbl != null:
		_badge_lbl.visible = false
	if _photo_mat != null:
		_photo_mat.albedo_texture = null


func set_pose(ra_deg: float, dec_deg: float, new_fov_y_deg: float = -1.0, new_pa_deg: float = -999.0, new_radius_deg: float = -1.0) -> void:
	center_ra_deg = AstroMath.wrap_deg_360(ra_deg)
	center_dec_deg = clampf(dec_deg, -89.8, 89.8)
	if new_fov_y_deg > 0.0:
		fov_y_deg = clampf(new_fov_y_deg, 0.25, 75.0)
	if new_pa_deg > -900.0:
		pa_deg = AstroMath.wrap_deg_360(new_pa_deg)
	if new_radius_deg > 0.0:
		search_radius_deg = clampf(new_radius_deg, 5.0, 90.0)
	if active:
		_rebuild_geometry()


func set_preview_opacity(alpha: float) -> void:
	preview_opacity = clampf(alpha, 0.15, 0.95)
	if _photo_mat != null:
		_photo_mat.albedo_color = Color(1.0, 1.0, 1.0, preview_opacity)


func get_fov_x_deg() -> float:
	var hy := tan(deg_to_rad(clampf(fov_y_deg, 0.25, 75.0) * 0.5))
	var hx := minf(hy * aspect_ratio, 2.4)
	return rad_to_deg(2.0 * atan(hx))


func get_hint_dict() -> Dictionary:
	return {
		"active": active,
		"image_path": image_path,
		"ra_deg": center_ra_deg,
		"dec_deg": center_dec_deg,
		"fov_y_deg": fov_y_deg,
		"fov_x_deg": get_fov_x_deg(),
		"pa_deg": pa_deg,
		"search_radius_deg": search_radius_deg,
		"opacity": preview_opacity,
	}


func _rebuild_geometry() -> void:
	if not active or _photo_mi == null or _border_mi == null:
		return

	var b := AstroMath.local_sky_basis(center_ra_deg, center_dec_deg, pa_deg)
	var fwd: Vector3 = b["forward"]
	var rgt: Vector3 = b["right"]
	var upv: Vector3 = b["up"]

	var hy := tan(deg_to_rad(clampf(fov_y_deg, 0.25, 75.0) * 0.5))
	var hx := minf(hy * aspect_ratio, 2.4)

	# 1. Curved spherical gnomonic textured quad
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := GRID_SUBDIV
	for iy in range(n):
		var v0 := float(iy) / float(n)
		var v1 := float(iy + 1) / float(n)
		# v=0 is top of photo (+hy along upv), v=1 is bottom (-hy along upv)
		var eta0 := lerpf(hy, -hy, v0)
		var eta1 := lerpf(hy, -hy, v1)
		for ix in range(n):
			var u0 := float(ix) / float(n)
			var u1 := float(ix + 1) / float(n)
			var xi0 := lerpf(-hx, hx, u0)
			var xi1 := lerpf(-hx, hx, u1)

			var p00 := (fwd + rgt * xi0 + upv * eta0).normalized() * OVERLAY_RADIUS
			var p10 := (fwd + rgt * xi1 + upv * eta0).normalized() * OVERLAY_RADIUS
			var p11 := (fwd + rgt * xi1 + upv * eta1).normalized() * OVERLAY_RADIUS
			var p01 := (fwd + rgt * xi0 + upv * eta1).normalized() * OVERLAY_RADIUS

			st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
			st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
			st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)

			st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
			st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
			st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)

	_photo_mi.mesh = st.commit()
	_photo_mat.albedo_color = Color(1.0, 1.0, 1.0, preview_opacity)

	# 2. Glowing framing border + corner brackets + center crosshair + subtle search-radius ring
	var lst := SurfaceTool.new()
	lst.begin(Mesh.PRIMITIVE_LINES)
	var col_border := Color(1.0, 0.84, 0.28, 0.96)
	var col_cross := Color(0.32, 0.96, 1.0, 0.92)
	var col_ring := Color(0.35, 0.86, 1.0, 0.34)

	var corners := [
		Vector2(-hx, -hy),
		Vector2(hx, -hy),
		Vector2(hx, hy),
		Vector2(-hx, hy),
	]
	for e in range(4):
		var c0: Vector2 = corners[e]
		var c1: Vector2 = corners[(e + 1) % 4]
		for s in range(10):
			var q0 := c0.lerp(c1, float(s) / 10.0)
			var q1 := c0.lerp(c1, float(s + 1) / 10.0)
			var w0 := (fwd + rgt * q0.x + upv * q0.y).normalized() * BORDER_RADIUS
			var w1 := (fwd + rgt * q1.x + upv * q1.y).normalized() * BORDER_RADIUS
			lst.set_color(col_border); lst.add_vertex(w0)
			lst.set_color(col_border); lst.add_vertex(w1)

	# Center crosshair
	var cr := minf(hx, hy) * 0.14
	lst.set_color(col_cross); lst.add_vertex((fwd - rgt * cr).normalized() * BORDER_RADIUS)
	lst.set_color(col_cross); lst.add_vertex((fwd + rgt * cr).normalized() * BORDER_RADIUS)
	lst.set_color(col_cross); lst.add_vertex((fwd - upv * cr).normalized() * BORDER_RADIUS)
	lst.set_color(col_cross); lst.add_vertex((fwd + upv * cr).normalized() * BORDER_RADIUS)

	# Dashed ASTAP search-radius circle on the sphere around (center_ra, center_dec)
	var r_rad := deg_to_rad(clampf(search_radius_deg, 5.0, 88.0))
	var cos_r := cos(r_rad)
	var sin_r := sin(r_rad)
	var ring_segs := 64
	for i in range(0, ring_segs, 2):
		var a0 := (TAU * float(i)) / float(ring_segs)
		var a1 := (TAU * float(i + 1)) / float(ring_segs)
		var v0 := (fwd * cos_r + (rgt * cos(a0) + upv * sin(a0)) * sin_r).normalized() * BORDER_RADIUS
		var v1 := (fwd * cos_r + (rgt * cos(a1) + upv * sin(a1)) * sin_r).normalized() * BORDER_RADIUS
		lst.set_color(col_ring); lst.add_vertex(v0)
		lst.set_color(col_ring); lst.add_vertex(v1)

	_border_mi.mesh = lst.commit()

	# 3. Info badge floating above top edge of photo
	_badge_lbl.visible = true
	_badge_lbl.text = "GUIDE: %s\nFoV %.1f°×%.1f°  |  PA %.0f°  |  Search ±%.0f°" % [
		image_path.get_file(),
		get_fov_x_deg(),
		fov_y_deg,
		pa_deg,
		search_radius_deg,
	]
	_badge_lbl.position = (fwd + upv * (hy * 1.12 + 0.012)).normalized() * (BORDER_RADIUS - 0.3)
