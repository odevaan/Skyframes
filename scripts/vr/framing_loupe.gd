class_name FramingLoupe
extends Node3D

## Accepted Feature #5: VR Magnifying Framing Loupe (adjustable zoom 1.0x to 5.0x+).
## Uses a secondary SubViewport Camera3D sharing the main World3D (cull_mask = layer 1 only)
## so it renders crisp zoomed stars, DSOs, HEALPix photos, and mosaic wireframes without
## duplicating geometry or seeing UI panels.

const BASE_FOV_DEG := 50.0

var loupe_viewport: SubViewport
var loupe_camera: Camera3D
var screen_mesh: MeshInstance3D
var reticle_overlay: Control
var info_label: Label

var zoom_factor: float = 2.5
var follow_aim: bool = false # false = lock onto active mosaic center; true = follow pointer/camera aim
var _target_world_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _target_up: Vector3 = Vector3.UP
var _dragging_active: bool = false


func _ready() -> void:
	_build_loupe_viewport()
	_build_3d_frame()
	# Loupe now displays inside the Main UI's rightmost square 2x-wide column; hide standalone 3D slab
	visible = false
	set_zoom(zoom_factor)


func _build_loupe_viewport() -> void:
	loupe_viewport = SubViewport.new()
	loupe_viewport.name = "LoupeSubViewport"
	loupe_viewport.size = Vector2i(768, 768) # 1:1 Square high-res viewport for Main UI Loupe column!
	loupe_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	loupe_viewport.msaa_3d = Viewport.MSAA_4X
	loupe_viewport.transparent_bg = false
	add_child(loupe_viewport)

	loupe_camera = Camera3D.new()
	loupe_camera.name = "LoupeCamera"
	loupe_camera.cull_mask = 1 # Only layer 1 (Sky + Mosaics + Horizon), excludes UI/Loupe on layer 2
	loupe_camera.near = 0.2
	loupe_camera.far = 300.0
	loupe_camera.fov = BASE_FOV_DEG / zoom_factor
	loupe_viewport.add_child(loupe_camera)

	# 2D HUD Reticle + Info Banner drawn directly on top of the zoomed view
	reticle_overlay = Control.new()
	reticle_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	reticle_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle_overlay.draw.connect(_draw_reticle)
	loupe_viewport.add_child(reticle_overlay)

	info_label = Label.new()
	info_label.position = Vector2(12, 8)
	info_label.add_theme_font_size_override("font_size", 16)
	info_label.add_theme_color_override("font_color", Color(0.70, 0.95, 1.0, 0.95))
	info_label.text = "FRAMING LOUPE 2.5x"
	loupe_viewport.add_child(info_label)


func _build_3d_frame() -> void:
	# Outer bezel + live texture plane (placed on visual layer 2 so LoupeCamera never sees it)
	var bezel := MeshInstance3D.new()
	bezel.name = "LoupeBezel"
	bezel.layers = 2
	var box := BoxMesh.new()
	box.size = Vector3(0.76, 0.54, 0.018)
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(0.06, 0.11, 0.18, 0.96)
	bezel.mesh = box
	bezel.material_override = bmat
	bezel.position = Vector3(0.0, 0.0, -0.012)
	add_child(bezel)

	screen_mesh = MeshInstance3D.new()
	screen_mesh.name = "LoupeScreen"
	screen_mesh.layers = 2
	var quad := QuadMesh.new()
	quad.size = Vector2(0.72, 0.495)
	var smat := StandardMaterial3D.new()
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.albedo_texture = loupe_viewport.get_texture()
	screen_mesh.mesh = quad
	screen_mesh.material_override = smat
	add_child(screen_mesh)


func bind_shared_world(main_world: World3D) -> void:
	if loupe_viewport != null and main_world != null:
		loupe_viewport.world_3d = main_world


func set_active(enabled: bool) -> void:
	## Enables/disables SubViewport rendering when the Main UI Loupe column is opened or minimized.
	if loupe_viewport != null:
		loupe_viewport.render_target_update_mode = (
			SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
		)


func set_zoom(z: float) -> void:
	zoom_factor = clampf(z, 1.0, 6.0)
	if loupe_camera != null:
		loupe_camera.fov = BASE_FOV_DEG / zoom_factor
	if reticle_overlay != null:
		reticle_overlay.queue_redraw()


func get_fov_deg() -> float:
	return BASE_FOV_DEG / maxf(zoom_factor, 0.5)


func set_dragging_visual(active: bool) -> void:
	if _dragging_active == active:
		return
	_dragging_active = active
	if reticle_overlay != null:
		reticle_overlay.queue_redraw()


func drag_delta_to_world_dir(current_world_dir: Vector3, norm_drag: Vector2) -> Vector3:
	## Maps a normalized screen-space drag inside the square Loupe viewport
	## (norm_drag = delta_px / square_side_px, where +X = drag sky right, +Y = drag sky down)
	## to the exact new sky world direction for repositioning the mosaic grid or panel!
	if current_world_dir.length_squared() < 1e-8 or norm_drag.length_squared() < 1e-12:
		return current_world_dir.normalized()
	var basis := loupe_camera.global_transform.basis if loupe_camera != null else Basis.IDENTITY
	var cam_r := basis.x.normalized()
	var cam_u := basis.y.normalized()
	var half_tan := tan(deg_to_rad(get_fov_deg()) * 0.5)
	# Dragging the skymap RIGHT (+x) pulls the sky right -> shifts mosaic center LEFT (-cam_r).
	# Dragging the skymap DOWN (+y) pulls the sky down -> shifts mosaic center UP (+cam_u).
	var pan_x := -norm_drag.x * 2.0 * half_tan
	var pan_y := norm_drag.y * 2.0 * half_tan
	return (current_world_dir.normalized() + cam_r * pan_x + cam_u * pan_y).normalized()


func aim_at_world_direction(
	world_dir: Vector3,
	label_text: String = "",
	up_hint: Vector3 = Vector3.UP,
	cam_origin: Vector3 = Vector3.ZERO,
	is_globe_mode: bool = false
) -> void:
	if world_dir.length_squared() < 1e-8:
		return
	_target_world_dir = world_dir.normalized()
	_target_up = up_hint
	if loupe_camera != null:
		var use_up := _target_up
		if absf(_target_world_dir.dot(use_up)) > 0.99:
			use_up = Vector3.FORWARD
		loupe_camera.near = 0.01 if is_globe_mode else 0.2
		loupe_camera.far = 10.0 if is_globe_mode else 300.0
		loupe_camera.global_position = cam_origin
		loupe_camera.look_at(cam_origin + _target_world_dir * 5.0, use_up)
	if info_label != null:
		var fov_now := BASE_FOV_DEG / zoom_factor
		info_label.text = "LOUPE %.1fx  (FoV %.1f°)  %s" % [zoom_factor, fov_now, label_text]


func get_viewport_texture() -> ViewportTexture:
	return loupe_viewport.get_texture()


func _draw_reticle() -> void:
	var sz := reticle_overlay.size
	var cx := sz.x * 0.5
	var cy := sz.y * 0.5
	var col_grid := Color(0.45, 0.92, 1.0, 0.34 if _dragging_active else 0.22)
	var col_cross := Color(0.32, 1.0, 0.88, 0.92) if _dragging_active else Color(1.0, 0.88, 0.35, 0.65)
	# Rule-of-thirds guides
	reticle_overlay.draw_line(Vector2(sz.x / 3.0, 0), Vector2(sz.x / 3.0, sz.y), col_grid, 1.0)
	reticle_overlay.draw_line(Vector2(2.0 * sz.x / 3.0, 0), Vector2(2.0 * sz.x / 3.0, sz.y), col_grid, 1.0)
	reticle_overlay.draw_line(Vector2(0, sz.y / 3.0), Vector2(sz.x, sz.y / 3.0), col_grid, 1.0)
	reticle_overlay.draw_line(Vector2(0, 2.0 * sz.y / 3.0), Vector2(sz.x, 2.0 * sz.y / 3.0), col_grid, 1.0)
	# Center framing reticle
	reticle_overlay.draw_line(Vector2(cx - 18, cy), Vector2(cx - 5, cy), col_cross, 1.5)
	reticle_overlay.draw_line(Vector2(cx + 5, cy), Vector2(cx + 18, cy), col_cross, 1.5)
	reticle_overlay.draw_line(Vector2(cx, cy - 18), Vector2(cx, cy - 5), col_cross, 1.5)
	reticle_overlay.draw_line(Vector2(cx, cy + 5), Vector2(cx, cy + 18), col_cross, 1.5)
	reticle_overlay.draw_arc(Vector2(cx, cy), 24.0, 0.0, TAU, 32, col_cross, 1.0)
