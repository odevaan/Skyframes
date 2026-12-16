class_name MosaicRenderer
extends Node3D

## Renders on the celestial sphere:
## 1. Active editable mosaic plan (all panel curved footprints in 1 draw call + center crosshairs + coordinate labels)
## 2. Saved canvas mosaic layers (multi-layer color-coded persistent grids with central coordinates — Feature #9)
## 3. Live painted target rectangle preview while dragging on the sky dome

const ACTIVE_RADIUS := 92.2
const SAVED_RADIUS := 92.6
const PAINT_RADIUS := 91.8
const MAX_ALL_LABELS := 64

var _active_lines_mi: MeshInstance3D
var _active_labels_root: Node3D
var _saved_layers_root: Node3D
var _paint_preview_mi: MeshInstance3D
var _paint_label: Label3D

var _line_mat: StandardMaterial3D


func _ready() -> void:
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.vertex_color_use_as_albedo = true
	_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_mat.render_priority = 5

	_active_lines_mi = MeshInstance3D.new()
	_active_lines_mi.name = "ActiveMosaicLines"
	_active_lines_mi.material_override = _line_mat
	add_child(_active_lines_mi)

	_active_labels_root = Node3D.new()
	_active_labels_root.name = "ActiveMosaicLabels"
	add_child(_active_labels_root)

	_saved_layers_root = Node3D.new()
	_saved_layers_root.name = "SavedCanvasLayers"
	add_child(_saved_layers_root)

	_paint_preview_mi = MeshInstance3D.new()
	_paint_preview_mi.name = "PaintPreview"
	_paint_preview_mi.material_override = _line_mat
	add_child(_paint_preview_mi)

	_paint_label = Label3D.new()
	_paint_label.name = "PaintPreviewLabel"
	_paint_label.font_size = 28
	_paint_label.pixel_size = 0.055
	_paint_label.modulate = Color(0.45, 1.0, 0.72, 1.0)
	_paint_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_paint_label.visible = false
	add_child(_paint_label)


func render_active_plan(plan: Dictionary, selected_panel_id: String = "", show_coords: bool = true) -> void:
	for ch in _active_labels_root.get_children():
		ch.queue_free()

	var panels: Array = plan.get("panels", [])
	if panels.is_empty():
		_active_lines_mi.mesh = null
		return

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)

	var col_normal := Color(0.22, 0.90, 1.0, 0.95)
	var col_warn := Color(1.0, 0.65, 0.18, 0.95)
	var col_selected := Color(1.0, 0.38, 0.85, 1.0)
	var col_disabled := Color(0.45, 0.48, 0.55, 0.35)
	var col_cross := Color(1.0, 0.95, 0.55, 0.90)
	var col_area := Color(0.42, 1.0, 0.58, 0.65)

	var ov_status := str(plan.get("overlap_status", "ok"))
	var base_frame_col := col_normal if ov_status == "ok" else col_warn
	var segs := 6 if panels.size() <= 120 else 3

	# Draw desired target angular box if in Painted Region or Angular Area mode
	var sizing := int(plan.get("sizing_mode", MosaicSolver.SizingMode.MANUAL_GRID))
	if sizing == MosaicSolver.SizingMode.PAINTED_REGION or sizing == MosaicSolver.SizingMode.ANGULAR_AREA:
		var dw := float(plan.get("desired_width_deg", 0.0))
		var dh := float(plan.get("desired_height_deg", 0.0))
		if dw > 0.1 and dh > 0.1 and dw < 175.0 and dh < 175.0:
			_add_spherical_rect_to_st(
				st,
				float(plan.get("center_ra_deg", 0.0)),
				float(plan.get("center_dec_deg", 0.0)),
				dw,
				dh,
				float(plan.get("pa_deg", 0.0)),
				ACTIVE_RADIUS - 0.15,
				col_area,
				16
			)

	var show_all_labels := show_coords and panels.size() <= MAX_ALL_LABELS
	var label_stride := maxi(1, panels.size() / 36)

	for i in range(panels.size()):
		var p: Dictionary = panels[i]
		var pid := str(p.get("id", ""))
		var enabled := bool(p.get("enabled", true))
		var is_sel := (pid == selected_panel_id and selected_panel_id != "")
		var fcol := col_selected if is_sel else (base_frame_col if enabled else col_disabled)

		var ra := float(p["ra_deg"])
		var dec := float(p["dec_deg"])
		var fov_x := float(p["fov_x_deg"])
		var fov_y := float(p["fov_y_deg"])
		var pa := float(p["pa_deg"])

		var loop := AstroMath.sample_frame_perimeter_3d(ra, dec, fov_x, fov_y, pa, ACTIVE_RADIUS, segs)
		for k in range(loop.size() - 1):
			st.set_color(fcol); st.add_vertex(loop[k])
			st.set_color(fcol); st.add_vertex(loop[k + 1])

		# Central coordinate crosshair (+) on every enabled panel
		if enabled:
			var b := AstroMath.local_sky_basis(ra, dec, pa)
			var b_fwd: Vector3 = b["forward"]
			var b_rgt: Vector3 = b["right"]
			var b_up: Vector3 = b["up"]
			var cross_r := deg_to_rad(minf(fov_x, fov_y) * 0.08)
			var c_col := col_selected if is_sel else col_cross
			var p_l: Vector3 = (b_fwd - b_rgt * cross_r).normalized() * ACTIVE_RADIUS
			var p_r: Vector3 = (b_fwd + b_rgt * cross_r).normalized() * ACTIVE_RADIUS
			var p_d: Vector3 = (b_fwd - b_up * cross_r).normalized() * ACTIVE_RADIUS
			var p_u: Vector3 = (b_fwd + b_up * cross_r).normalized() * ACTIVE_RADIUS
			st.set_color(c_col); st.add_vertex(p_l); st.set_color(c_col); st.add_vertex(p_r)
			st.set_color(c_col); st.add_vertex(p_d); st.set_color(c_col); st.add_vertex(p_u)

		if show_coords and (show_all_labels or is_sel or (i % label_stride == 0)):
			var lbl := Label3D.new()
			lbl.text = "%s\n%s\n%s" % [pid, str(p["ra_hms"]), str(p["dec_dms"])]
			lbl.font_size = 22 if is_sel else 17
			lbl.pixel_size = clampf(minf(fov_x, fov_y) * 0.0085, 0.015, 0.048)
			lbl.modulate = col_selected if is_sel else (Color(0.82, 0.96, 1.0, 0.92) if enabled else col_disabled)
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.position = AstroMath.ra_dec_to_vec(ra, dec) * (ACTIVE_RADIUS - 0.25)
			_active_labels_root.add_child(lbl)

	_active_lines_mi.mesh = st.commit()


func render_saved_layers(layers: Array[Dictionary], show_coords: bool = true) -> void:
	## Renders all visible saved canvas mosaic layers with custom color coding & central coordinates.
	for ch in _saved_layers_root.get_children():
		ch.queue_free()

	for layer in layers:
		if not bool(layer.get("visible", true)):
			continue
		var plan: Dictionary = layer.get("plan", {})
		var panels: Array = plan.get("panels", [])
		if panels.is_empty():
			continue

		var layer_col := Color.from_string(str(layer.get("color", "#ffaa44")), Color(1.0, 0.67, 0.27, 0.85))
		layer_col.a = 0.85

		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_LINES)
		var segs := 5 if panels.size() <= 100 else 2

		for p in panels:
			if not bool(p.get("enabled", true)):
				continue
			var ra := float(p["ra_deg"])
			var dec := float(p["dec_deg"])
			var fov_x := float(p["fov_x_deg"])
			var fov_y := float(p["fov_y_deg"])
			var pa := float(p["pa_deg"])

			var loop := AstroMath.sample_frame_perimeter_3d(ra, dec, fov_x, fov_y, pa, SAVED_RADIUS, segs)
			for k in range(loop.size() - 1):
				st.set_color(layer_col); st.add_vertex(loop[k])
				st.set_color(layer_col); st.add_vertex(loop[k + 1])

			# Center cross
			var b := AstroMath.local_sky_basis(ra, dec, pa)
			var cr := deg_to_rad(minf(fov_x, fov_y) * 0.06)
			st.set_color(layer_col)
			st.add_vertex((b["forward"] - b["right"] * cr).normalized() * SAVED_RADIUS)
			st.set_color(layer_col)
			st.add_vertex((b["forward"] + b["right"] * cr).normalized() * SAVED_RADIUS)
			st.set_color(layer_col)
			st.add_vertex((b["forward"] - b["up"] * cr).normalized() * SAVED_RADIUS)
			st.set_color(layer_col)
			st.add_vertex((b["forward"] + b["up"] * cr).normalized() * SAVED_RADIUS)

			if show_coords and panels.size() <= 36:
				var lbl := Label3D.new()
				lbl.text = "%s\n%s / %s" % [str(p.get("id", "")), str(p.get("ra_hms", "")), str(p.get("dec_dms", ""))]
				lbl.font_size = 15
				lbl.pixel_size = clampf(minf(fov_x, fov_y) * 0.007, 0.014, 0.04)
				lbl.modulate = Color(layer_col.r, layer_col.g, layer_col.b, 0.85)
				lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				lbl.position = AstroMath.ra_dec_to_vec(ra, dec) * (SAVED_RADIUS - 0.15)
				_saved_layers_root.add_child(lbl)

		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = _line_mat
		_saved_layers_root.add_child(mi)

		# Layer title badge at mosaic center
		var title := Label3D.new()
		var lock_tag := " [LOCKED]" if bool(layer.get("locked", false)) else ""
		title.text = "%s (%d frames)%s" % [str(layer.get("name", "Saved Mosaic")), panels.size(), lock_tag]
		title.font_size = 24
		title.pixel_size = 0.055
		title.modulate = layer_col
		title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		var cra := float(plan.get("center_ra_deg", 0.0))
		var cdec := float(plan.get("center_dec_deg", 0.0))
		title.position = AstroMath.ra_dec_to_vec(cra, cdec) * (SAVED_RADIUS - 0.5)
		_saved_layers_root.add_child(title)


func update_paint_preview(active: bool, start_vec: Vector3 = Vector3.ZERO, end_vec: Vector3 = Vector3.ZERO, ref_up: Vector3 = Vector3.UP) -> void:
	if not active:
		_paint_preview_mi.mesh = null
		_paint_label.visible = false
		return

	var u0 := start_vec.normalized()
	var u1 := end_vec.normalized()
	var mid := u0 + u1
	if mid.length_squared() < 1e-8:
		return
	mid = mid.normalized()
	var rd := AstroMath.vec_to_ra_dec(mid)
	var pa := AstroMath.compute_local_pa_from_up(mid, ref_up)
	var b := AstroMath.local_sky_basis(rd.x, rd.y, pa)
	var lon0 := atan2(u0.dot(b["right"]), u0.dot(b["forward"]))
	var lat0 := asin(clampf(u0.dot(b["up"]), -1.0, 1.0))
	var lon1 := atan2(u1.dot(b["right"]), u1.dot(b["forward"]))
	var lat1 := asin(clampf(u1.dot(b["up"]), -1.0, 1.0))
	var w_deg := clampf(rad_to_deg(absf(lon1 - lon0)), 0.2, 175.0)
	var h_deg := clampf(rad_to_deg(absf(lat1 - lat0)), 0.2, 175.0)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	_add_spherical_rect_to_st(st, rd.x, rd.y, w_deg, h_deg, pa, PAINT_RADIUS, Color(0.35, 1.0, 0.65, 1.0), 16)
	_paint_preview_mi.mesh = st.commit()

	_paint_label.visible = true
	_paint_label.text = "Painted Region: %.1f° × %.1f°" % [w_deg, h_deg]
	_paint_label.position = mid * (PAINT_RADIUS - 0.4)


static func _add_spherical_rect_to_st(
	st: SurfaceTool,
	center_ra: float,
	center_dec: float,
	w_deg: float,
	h_deg: float,
	pa_deg: float,
	radius: float,
	col: Color,
	segs: int
) -> void:
	var hw := deg_to_rad(w_deg * 0.5)
	var hh := deg_to_rad(h_deg * 0.5)
	var corners := [
		Vector2(-hw, -hh),
		Vector2(hw, -hh),
		Vector2(hw, hh),
		Vector2(-hw, hh),
	]
	for e in range(4):
		var c0: Vector2 = corners[e]
		var c1: Vector2 = corners[(e + 1) % 4]
		for s in range(segs):
			var p0 := c0.lerp(c1, float(s) / float(segs))
			var p1 := c0.lerp(c1, float(s + 1) / float(segs))
			var v0 := AstroMath.rotated_spherical_unproject(center_ra, center_dec, pa_deg, p0.x, p0.y) * radius
			var v1 := AstroMath.rotated_spherical_unproject(center_ra, center_dec, pa_deg, p1.x, p1.y) * radius
			st.set_color(col); st.add_vertex(v0)
			st.set_color(col); st.add_vertex(v1)
