class_name HorizonOverlay
extends Node3D

## Accepted Feature #1: Local Horizon, Altitude Rings, Cardinal Directions, Meridian Arc,
## and Ground Mask (automatically hides opaque ground when Quest 3 Passthrough is enabled).

const HORIZON_RADIUS := 91.0

var lines_mesh: MeshInstance3D
var ground_mesh: MeshInstance3D
var labels_root: Node3D
var _passthrough_active: bool = false
var _earth_ground_active: bool = false


func _ready() -> void:
	_build_horizon_lines()
	_build_cardinal_labels()
	_build_ground_skirt()


func set_passthrough_mode(enabled: bool) -> void:
	_passthrough_active = enabled
	_sync_ground_skirt_visibility()


func set_earth_ground_active(active: bool) -> void:
	## Hides the flat green horizon skirt while the expanded satellite Earth sphere forms the ground
	## (keeping crisp cardinal N/E/S/W labels, meridian arc, and altitude rings visible above the ground!).
	_earth_ground_active = active
	_sync_ground_skirt_visibility()


func _sync_ground_skirt_visibility() -> void:
	if ground_mesh != null:
		ground_mesh.visible = (not _passthrough_active) and (not _earth_ground_active)


func _build_horizon_lines() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)

	var col_horizon := Color(0.28, 0.88, 0.48, 0.85)
	var col_alt := Color(0.22, 0.60, 0.42, 0.30)
	var col_meridian := Color(0.95, 0.62, 0.25, 0.55)

	# Altitude rings: 0 (horizon), 15, 30, 60 deg
	for alt_deg in [0.0, 15.0, 30.0, 60.0]:
		var col := col_horizon if alt_deg == 0.0 else col_alt
		var alt_r := deg_to_rad(alt_deg)
		var cos_a := cos(alt_r)
		var sin_a := sin(alt_r)
		var segs := 128
		for s in range(segs):
			var az0 := (TAU * float(s)) / float(segs)
			var az1 := (TAU * float(s + 1)) / float(segs)
			var p0 := Vector3(cos_a * sin(az0), sin_a, -cos_a * cos(az0)) * HORIZON_RADIUS
			var p1 := Vector3(cos_a * sin(az1), sin_a, -cos_a * cos(az1)) * HORIZON_RADIUS
			st.set_color(col); st.add_vertex(p0)
			st.set_color(col); st.add_vertex(p1)

	# Local Meridian arc (North -Z -> Zenith +Y -> South +Z)
	var m_segs := 64
	for s in range(m_segs):
		var t0 := lerpf(0.0, PI, float(s) / float(m_segs))
		var t1 := lerpf(0.0, PI, float(s + 1) / float(m_segs))
		var p0 := Vector3(0.0, sin(t0), -cos(t0)) * HORIZON_RADIUS
		var p1 := Vector3(0.0, sin(t1), -cos(t1)) * HORIZON_RADIUS
		st.set_color(col_meridian); st.add_vertex(p0)
		st.set_color(col_meridian); st.add_vertex(p1)

	# Zenith crosshair
	var z_len := 2.4
	st.set_color(col_meridian)
	st.add_vertex(Vector3(-z_len, HORIZON_RADIUS, 0.0))
	st.set_color(col_meridian)
	st.add_vertex(Vector3(z_len, HORIZON_RADIUS, 0.0))
	st.set_color(col_meridian)
	st.add_vertex(Vector3(0.0, HORIZON_RADIUS, -z_len))
	st.set_color(col_meridian)
	st.add_vertex(Vector3(0.0, HORIZON_RADIUS, z_len))

	lines_mesh = MeshInstance3D.new()
	lines_mesh.name = "HorizonLines"
	lines_mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lines_mesh.material_override = mat
	add_child(lines_mesh)


func _build_cardinal_labels() -> void:
	labels_root = Node3D.new()
	labels_root.name = "CardinalLabels"
	add_child(labels_root)

	var dirs := [
		{ "t": "N", "az": 0.0, "c": Color(1.0, 0.42, 0.36, 0.95), "s": 42 },
		{ "t": "NE", "az": 45.0, "c": Color(0.55, 0.85, 0.65, 0.72), "s": 28 },
		{ "t": "E", "az": 90.0, "c": Color(0.45, 0.95, 0.65, 0.95), "s": 38 },
		{ "t": "SE", "az": 135.0, "c": Color(0.55, 0.85, 0.65, 0.72), "s": 28 },
		{ "t": "S", "az": 180.0, "c": Color(0.45, 0.95, 0.65, 0.95), "s": 38 },
		{ "t": "SW", "az": 225.0, "c": Color(0.55, 0.85, 0.65, 0.72), "s": 28 },
		{ "t": "W", "az": 270.0, "c": Color(0.45, 0.95, 0.65, 0.95), "s": 38 },
		{ "t": "NW", "az": 315.0, "c": Color(0.55, 0.85, 0.65, 0.72), "s": 28 },
	]
	for d in dirs:
		var az_r := deg_to_rad(float(d["az"]))
		var lbl := Label3D.new()
		lbl.text = str(d["t"])
		lbl.font_size = int(d["s"])
		lbl.pixel_size = 0.09
		lbl.modulate = d["c"]
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.position = Vector3(sin(az_r) * (HORIZON_RADIUS - 1.0), 2.4, -cos(az_r) * (HORIZON_RADIUS - 1.0))
		labels_root.add_child(lbl)


func _build_ground_skirt() -> void:
	## Translucent lower hemisphere below Alt = 0° (hidden when Quest 3 Passthrough is ON).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := HORIZON_RADIUS + 0.5
	var segs := 64
	var rings := 10
	for ri in range(rings):
		var a0 := lerpf(0.0, -PI * 0.5, float(ri) / float(rings))
		var a1 := lerpf(0.0, -PI * 0.5, float(ri + 1) / float(rings))
		for si in range(segs):
			var az0 := (TAU * float(si)) / float(segs)
			var az1 := (TAU * float(si + 1)) / float(segs)
			var p00 := Vector3(cos(a0) * sin(az0), sin(a0), -cos(a0) * cos(az0)) * r
			var p10 := Vector3(cos(a0) * sin(az1), sin(a0), -cos(a0) * cos(az1)) * r
			var p01 := Vector3(cos(a1) * sin(az0), sin(a1), -cos(a1) * cos(az0)) * r
			var p11 := Vector3(cos(a1) * sin(az1), sin(a1), -cos(a1) * cos(az1)) * r
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p10)
			st.add_vertex(p00); st.add_vertex(p01); st.add_vertex(p11)

	ground_mesh = MeshInstance3D.new()
	ground_mesh.name = "GroundHemisphere"
	ground_mesh.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.02, 0.05, 0.035, 0.72)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ground_mesh.material_override = mat
	ground_mesh.visible = not _passthrough_active
	add_child(ground_mesh)
