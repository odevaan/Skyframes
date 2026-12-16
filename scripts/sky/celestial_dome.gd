class_name CelestialDome
extends Node3D

## Modular 3D celestial sphere holding:
## - 15,598 HYG stars (single MultiMeshInstance3D)
## - 1,427 OpenNGC DSO true-scale ellipses + color-coded markers + labels
## - 89 IAU constellation stick figures + names
## - J2000 equatorial RA/Dec grid
## - User equal-area HEALPix photographic sky map layer (UserSkymapLayer)
## - Active + saved mosaic overlays (MosaicRenderer)
##
## Works identically in Seated 360° mode (user inside dome) or scaled Globe mode.

const SKY_RADIUS := 100.0
const STAR_RADIUS := 94.5
const DSO_RADIUS := 93.5
const CONSTELLATION_RADIUS := 96.0
const GRID_RADIUS := 97.0

var star_multimesh: MultiMeshInstance3D
var dso_lines_mesh: MeshInstance3D
var dso_labels_root: Node3D
var constellation_lines_mesh: MeshInstance3D
var constellation_labels_root: Node3D
var eq_grid_mesh: MeshInstance3D
var bg_sphere: MeshInstance3D
var _veil_mat: ShaderMaterial
var user_skymap_layer: UserSkymapLayer
var mosaic_renderer: MosaicRenderer
var photo_placement_overlay: PhotoPlacementOverlay

var _catalog: CatalogLoader
var _show_constellations: bool = true
var _show_eq_grid: bool = true
var _show_dso_labels: bool = true
var _show_dsos: bool = true
var _star_mag_limit: float = 7.0
var _passthrough_active: bool = false


func _ready() -> void:
	_build_passthrough_veil()
	_build_equatorial_grid()

	user_skymap_layer = UserSkymapLayer.new()
	user_skymap_layer.name = "UserSkymapLayer"
	add_child(user_skymap_layer)

	mosaic_renderer = MosaicRenderer.new()
	mosaic_renderer.name = "MosaicRenderer"
	add_child(mosaic_renderer)

	photo_placement_overlay = PhotoPlacementOverlay.new()
	photo_placement_overlay.name = "PhotoPlacementOverlay"
	add_child(photo_placement_overlay)


func populate_from_catalog(catalog: CatalogLoader) -> void:
	_catalog = catalog
	_build_stars_multimesh()
	_build_constellations()
	_build_dsos()


func set_passthrough_mode(enabled: bool, opacity: float = 0.85, use_hardware_opacity: bool = false) -> void:
	_passthrough_active = enabled
	if bg_sphere != null and _veil_mat != null:
		if not enabled or use_hardware_opacity or opacity >= 0.995:
			bg_sphere.visible = false
		else:
			# Fallback dimming veil when hardware Meta texture_opacity_factor isn't driving opacity
			bg_sphere.visible = true
			_veil_mat.set_shader_parameter("veil_alpha", clampf(1.0 - opacity, 0.0, 1.0))


func _build_passthrough_veil() -> void:
	bg_sphere = MeshInstance3D.new()
	bg_sphere.name = "PassthroughVeil"
	var sphere := SphereMesh.new()
	sphere.radius = SKY_RADIUS - 1.0
	sphere.height = (SKY_RADIUS - 1.0) * 2.0
	sphere.radial_segments = 32
	sphere.rings = 16
	_veil_mat = ShaderMaterial.new()
	_veil_mat.shader = load("res://shaders/passthrough_veil.gdshader")
	_veil_mat.render_priority = -100
	bg_sphere.mesh = sphere
	bg_sphere.material_override = _veil_mat
	bg_sphere.visible = false
	add_child(bg_sphere)


func set_show_constellations(show: bool) -> void:
	_show_constellations = show
	if constellation_lines_mesh != null:
		constellation_lines_mesh.visible = show
	if constellation_labels_root != null:
		constellation_labels_root.visible = show


func set_show_eq_grid(show: bool) -> void:
	_show_eq_grid = show
	if eq_grid_mesh != null:
		eq_grid_mesh.visible = show


func set_show_dsos(show: bool) -> void:
	_show_dsos = show
	if dso_lines_mesh != null:
		dso_lines_mesh.visible = show
	if dso_labels_root != null:
		dso_labels_root.visible = show and _show_dso_labels


func set_show_dso_labels(show: bool) -> void:
	_show_dso_labels = show
	if dso_labels_root != null:
		dso_labels_root.visible = show and _show_dsos


func set_star_mag_limit(mag_limit: float) -> void:
	_star_mag_limit = clampf(mag_limit, 2.0, 8.5)
	if _catalog != null:
		_build_stars_multimesh()


func world_dir_to_j2000_vec(world_dir: Vector3) -> Vector3:
	## Scale-independent transform from world direction to J2000 unit sky vector.
	return (global_transform.basis.get_rotation_quaternion().inverse() * world_dir).normalized()


func j2000_vec_to_world_dir(j2000_vec: Vector3) -> Vector3:
	return (global_transform.basis.get_rotation_quaternion() * j2000_vec).normalized()


func ray_to_j2000_vec(ray_origin: Vector3, ray_dir: Vector3, is_globe_mode: bool) -> Dictionary:
	## In Seated 360° Dome mode, maps ray direction directly to J2000.
	## In Miniature Sky Globe mode, intersects the ray with the globe surface sphere.
	var d := ray_dir.normalized()
	if not is_globe_mode:
		return { "hit": true, "vec": world_dir_to_j2000_vec(d) }
	var center := global_position
	var r := STAR_RADIUS * scale.x
	var oc := ray_origin - center
	var b_coef := oc.dot(d)
	var c_coef := oc.dot(oc) - r * r
	var disc := b_coef * b_coef - c_coef
	if disc < 0.0:
		return { "hit": false, "vec": Vector3.ZERO }
	var sqrt_d := sqrt(disc)
	var t := -b_coef - sqrt_d
	if t <= 0.0:
		t = -b_coef + sqrt_d
	if t <= 0.0:
		return { "hit": false, "vec": Vector3.ZERO }
	var hit_pt := ray_origin + d * t
	var radial := (hit_pt - center).normalized()
	return { "hit": true, "vec": world_dir_to_j2000_vec(radial) }


func pick_nearest_dso(j2000_vec: Vector3, max_angle_deg: float = 2.5) -> Dictionary:
	if _catalog == null:
		return {}
	var best := {}
	var best_dot := cos(deg_to_rad(max_angle_deg))
	for obj in _catalog.dsos:
		var v := AstroMath.ra_dec_to_vec(float(obj["ra_deg"]), float(obj["dec_deg"]))
		var d := j2000_vec.dot(v)
		if d > best_dot:
			best_dot = d
			best = obj
	return best


func _build_background_sphere() -> void:
	bg_sphere = MeshInstance3D.new()
	bg_sphere.name = "SkyBackdrop"
	var sphere := SphereMesh.new()
	sphere.radius = SKY_RADIUS
	sphere.height = SKY_RADIUS * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	sphere.flip_faces = true
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.012, 0.017, 0.032, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	bg_sphere.mesh = sphere
	bg_sphere.material_override = mat
	add_child(bg_sphere)


func _build_equatorial_grid() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)

	var col_regular := Color(0.14, 0.24, 0.38, 0.32)
	var col_equator := Color(0.24, 0.45, 0.65, 0.55)

	# Declination parallels every 15 deg (-75 to +75)
	for dec_i in range(-75, 76, 15):
		var col := col_equator if dec_i == 0 else col_regular
		var segs := 96
		for s in range(segs):
			var ra0 := (360.0 * float(s)) / float(segs)
			var ra1 := (360.0 * float(s + 1)) / float(segs)
			st.set_color(col)
			st.add_vertex(AstroMath.ra_dec_to_vec(ra0, float(dec_i)) * GRID_RADIUS)
			st.set_color(col)
			st.add_vertex(AstroMath.ra_dec_to_vec(ra1, float(dec_i)) * GRID_RADIUS)

	# Right Ascension hour circles every 1h (15 deg)
	for h in range(24):
		var ra := float(h) * 15.0
		var col := col_equator if h == 0 else col_regular
		var segs := 48
		for s in range(segs):
			var dec0 := lerpf(-85.0, 85.0, float(s) / float(segs))
			var dec1 := lerpf(-85.0, 85.0, float(s + 1) / float(segs))
			st.set_color(col)
			st.add_vertex(AstroMath.ra_dec_to_vec(ra, dec0) * GRID_RADIUS)
			st.set_color(col)
			st.add_vertex(AstroMath.ra_dec_to_vec(ra, dec1) * GRID_RADIUS)

	eq_grid_mesh = MeshInstance3D.new()
	eq_grid_mesh.name = "EquatorialGrid"
	eq_grid_mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.render_priority = -10
	eq_grid_mesh.material_override = mat
	eq_grid_mesh.visible = _show_eq_grid
	add_child(eq_grid_mesh)


func _build_stars_multimesh() -> void:
	if star_multimesh != null:
		star_multimesh.queue_free()

	var visible_stars: Array = []
	for s in _catalog.stars:
		if float(s[2]) <= _star_mag_limit:
			visible_stars.append(s)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = visible_stars.size()

	for i in range(visible_stars.size()):
		var s: Array = visible_stars[i]
		var ra_deg := float(s[0])
		var dec_deg := float(s[1])
		var mag := float(s[2])
		var bv := float(s[3])

		var pos := AstroMath.ra_dec_to_vec(ra_deg, dec_deg) * STAR_RADIUS
		# Smooth apparent size & brightness curve from Sirius (-1.46) to mag 7.0
		var size_val := clampf(pow(10.0, -0.145 * (mag - 1.5)) * 0.85, 0.16, 2.35)
		var alpha_val := clampf(1.05 - (mag + 1.5) * 0.095, 0.22, 1.0)
		var col := AstroMath.bv_to_color(bv)
		col.a = alpha_val

		var xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size_val), pos)
		mm.set_instance_transform(i, xf)
		mm.set_instance_color(i, col)

	star_multimesh = MultiMeshInstance3D.new()
	star_multimesh.name = "StarsMultiMesh"
	star_multimesh.multimesh = mm
	star_multimesh.extra_cull_margin = SKY_RADIUS * 2.0
	var smat := ShaderMaterial.new()
	smat.shader = load("res://shaders/star_billboard.gdshader")
	star_multimesh.material_override = smat
	add_child(star_multimesh)


func _build_constellations() -> void:
	if constellation_lines_mesh != null:
		constellation_lines_mesh.queue_free()
	if constellation_labels_root != null:
		constellation_labels_root.queue_free()

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var line_col := Color(0.28, 0.50, 0.78, 0.42)

	constellation_labels_root = Node3D.new()
	constellation_labels_root.name = "ConstellationLabels"
	add_child(constellation_labels_root)

	for c in _catalog.constellations:
		var lines: Array = c.get("lines", [])
		for poly in lines:
			if typeof(poly) != TYPE_ARRAY or poly.size() < 2:
				continue
			for i in range(poly.size() - 1):
				var p0: Array = poly[i]
				var p1: Array = poly[i + 1]
				var v0 := AstroMath.ra_dec_to_vec(float(p0[0]), float(p0[1])) * CONSTELLATION_RADIUS
				var v1 := AstroMath.ra_dec_to_vec(float(p1[0]), float(p1[1])) * CONSTELLATION_RADIUS
				st.set_color(line_col)
				st.add_vertex(v0)
				st.set_color(line_col)
				st.add_vertex(v1)

		var lra := float(c.get("label_ra_deg", 0.0))
		var ldec := float(c.get("label_dec_deg", 0.0))
		var cname := str(c.get("name", c.get("id", "")))
		if cname != "":
			var lbl := Label3D.new()
			lbl.text = cname.to_upper()
			lbl.font_size = 24
			lbl.pixel_size = 0.065
			lbl.modulate = Color(0.42, 0.66, 0.92, 0.52)
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.no_depth_test = false
			lbl.position = AstroMath.ra_dec_to_vec(lra, ldec) * (CONSTELLATION_RADIUS - 0.3)
			constellation_labels_root.add_child(lbl)

	constellation_lines_mesh = MeshInstance3D.new()
	constellation_lines_mesh.name = "ConstellationLines"
	constellation_lines_mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	constellation_lines_mesh.material_override = mat
	constellation_lines_mesh.visible = _show_constellations
	constellation_labels_root.visible = _show_constellations
	add_child(constellation_lines_mesh)


func _build_dsos() -> void:
	if dso_lines_mesh != null:
		dso_lines_mesh.queue_free()
	if dso_labels_root != null:
		dso_labels_root.queue_free()

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)

	dso_labels_root = Node3D.new()
	dso_labels_root.name = "DSOLabels"
	add_child(dso_labels_root)

	var label_budget := 0
	for obj in _catalog.dsos:
		var ra := float(obj.get("ra_deg", 0.0))
		var dec := float(obj.get("dec_deg", 0.0))
		var maj_deg := maxf(0.18, float(obj.get("maj_ax_arcmin", 4.0)) / 60.0)
		var min_deg := maxf(0.14, float(obj.get("min_ax_arcmin", maj_deg * 60.0)) / 60.0)
		var pa := float(obj.get("pos_ang_deg", 0.0))
		var otype := str(obj.get("type", ""))
		var col := _dso_color(otype)

		var b := AstroMath.local_sky_basis(ra, dec, pa)
		var fwd: Vector3 = b["forward"]
		var rgt: Vector3 = b["right"]
		var upv: Vector3 = b["up"]
		var rx := tan(deg_to_rad(minf(min_deg, 60.0) * 0.5))
		var ry := tan(deg_to_rad(minf(maj_deg, 60.0) * 0.5))

		var segs := 20 if maj_deg >= 0.8 else 12
		for s in range(segs):
			var a0 := (TAU * float(s)) / float(segs)
			var a1 := (TAU * float(s + 1)) / float(segs)
			var p0 := (fwd + rgt * (cos(a0) * rx) + upv * (sin(a0) * ry)).normalized() * DSO_RADIUS
			var p1 := (fwd + rgt * (cos(a1) * rx) + upv * (sin(a1) * ry)).normalized() * DSO_RADIUS
			st.set_color(col)
			st.add_vertex(p0)
			st.set_color(col)
			st.add_vertex(p1)

		# Add clean labels for Messier objects + famous common-named nebulae/galaxies (avoid clutter)
		var is_messier := str(obj.get("messier", "")) != ""
		var has_common := str(obj.get("common_name", "")) != ""
		if (is_messier or (has_common and (maj_deg >= 0.35 or float(obj.get("mag", 15.0)) <= 9.0))) and label_budget < 220:
			label_budget += 1
			var lbl := Label3D.new()
			lbl.text = str(obj.get("id", "")) + ((" · " + str(obj["common_name"])) if has_common else "")
			lbl.font_size = 22 if is_messier else 19
			lbl.pixel_size = 0.045
			lbl.modulate = Color(col.r, col.g, col.b, 0.88)
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.position = (fwd + upv * (ry + 0.008)).normalized() * (DSO_RADIUS - 0.25)
			dso_labels_root.add_child(lbl)

	dso_lines_mesh = MeshInstance3D.new()
	dso_lines_mesh.name = "DSOEllipses"
	dso_lines_mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dso_lines_mesh.material_override = mat
	dso_lines_mesh.visible = _show_dsos
	dso_labels_root.visible = _show_dsos and _show_dso_labels
	add_child(dso_lines_mesh)


static func _dso_color(otype: String) -> Color:
	if otype in ["G", "GPair", "GTrpl", "GGroup"]:
		return Color(1.0, 0.78, 0.30, 0.85)    # Warm gold — Galaxies
	elif otype in ["EmN", "HII", "Neb", "Cl+N"]:
		return Color(1.0, 0.36, 0.54, 0.85)    # H-alpha rose — Emission Nebulae
	elif otype in ["RfN"]:
		return Color(0.35, 0.78, 1.0, 0.85)    # Reflection blue
	elif otype in ["DrkN"]:
		return Color(0.62, 0.56, 0.72, 0.75)   # Subtle violet — Dark Nebulae
	elif otype in ["PN", "SNR"]:
		return Color(0.30, 0.96, 0.74, 0.90)   # OIII teal — Planetary / SNR
	else:
		return Color(0.95, 0.92, 0.52, 0.80)   # Pale yellow — Open/Globular Clusters
