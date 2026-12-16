class_name VrLoadingCard
extends Node3D

## Floating 3D VR & Desktop Loading Splash displaying Beholder_load_card.png
## with SkyFrames_Beholder.png floating in 3D in front of it (cast shadow + 3D relief + gentle hover).
## On startup completion, smoothly docks above the Account Selection panel in both Desktop and VR,
## and fades out cleanly once the user enters their observatory.

enum DisplayMode { CENTERED_LOADING, DOCKED_DESKTOP_HEADER, DOCKED_VR_HEADER }

const LOAD_CARD_PATH := "res://images/Beholder_load_card.png"
const TITLE_LOGO_PATH := "res://images/SkyFrames_Beholder.png"
const SHADOW_SHADER_PATH := "res://shaders/floating_logo_shadow.gdshader"

const CARD_WIDTH_M := 1.92
const CARD_HEIGHT_M := 1.0716 # Exact 2752:1536 (1.7917:1) aspect ratio of Beholder_load_card.png
const FRAME_PAD_M := 0.052
const LOGO_WIDTH_M := 1.18 # ~61% of card width (fits cleanly inside the open parchment clearing)
const LOGO_HEIGHT_M := 0.66375 # Exact 2720:1530 (16:9) aspect ratio of SkyFrames_Beholder.png
const LOGO_BASE_OFFSET := Vector3(0.155, -0.172, 0.140) # Floats proudly in front of the open cloud clearing
const LOGO_SHADOW_OFFSET := Vector2(0.028, -0.036)

const VR_DISTANCE_M := 2.15
const DESKTOP_DISTANCE_M := 1.52
const DESKTOP_DOCK_DISTANCE_M := 1.45

var _camera: Camera3D = null
var _is_vr: bool = false
var _card_mat: StandardMaterial3D
var _frame_mat: StandardMaterial3D
var _title_pivot: Node3D
var _title_logo_mesh: MeshInstance3D
var _title_logo_mat: StandardMaterial3D
var _title_depth_mesh: MeshInstance3D
var _title_depth_mat: StandardMaterial3D
var _title_shadow_mesh: MeshInstance3D
var _title_shadow_mat: ShaderMaterial
var _track_mesh: MeshInstance3D
var _track_mat: StandardMaterial3D
var _fill_mat: StandardMaterial3D
var _fill_mesh: MeshInstance3D
var _status_label: Label3D

var _display_mode: int = DisplayMode.CENTERED_LOADING
var _desktop_target_rect: Rect2 = Rect2()
var _vr_anchor_panel: Node3D = null
var _vr_anchor_top_y: float = 0.04
var _vr_anchor_width_m: float = 1.29

var _dock_start_pos: Vector3 = Vector3.ZERO
var _dock_start_quat: Quaternion = Quaternion.IDENTITY
var _dock_start_scale: Vector3 = Vector3.ONE
var _dock_elapsed: float = 0.0
var _dock_duration: float = 0.38
var _hide_progress: bool = false
var _progress_alpha: float = 1.0

var _progress_target: float = 0.05
var _progress_visual: float = 0.05
var _fade_alpha: float = 1.0
var _fading_out: bool = false
var _fade_duration: float = 0.55
var _follow_initialized: bool = false
var _anim_time: float = 0.0
var _mouse_parallax: Vector2 = Vector2.ZERO
var _mouse_target_parallax: Vector2 = Vector2.ZERO
var _mouse_moved: bool = false

signal fade_finished()


func _ready() -> void:
	_build_card_geometry()
	_apply_alpha(1.0)


func _build_card_geometry() -> void:
	# 1. Subtle antique-brass PBR backing bezel slightly behind artwork (Layer 2)
	var frame := MeshInstance3D.new()
	frame.name = "BrassBackingFrame"
	frame.layers = 2
	var fbox := BoxMesh.new()
	fbox.size = Vector3(CARD_WIDTH_M + FRAME_PAD_M, CARD_HEIGHT_M + FRAME_PAD_M, 0.018)
	_frame_mat = StandardMaterial3D.new()
	_frame_mat.albedo_color = Color(0.56, 0.44, 0.22, 1.0)
	_frame_mat.metallic = 0.60
	_frame_mat.roughness = 0.46
	_frame_mat.metallic_specular = 0.35
	_frame_mat.emission_enabled = true
	_frame_mat.emission = Color(0.24, 0.18, 0.08)
	_frame_mat.emission_energy_multiplier = 0.25
	_frame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_frame_mat.render_priority = 18
	frame.mesh = fbox
	frame.material_override = _frame_mat
	frame.position = Vector3(0.0, 0.0, -0.013)
	add_child(frame)

	# 2. High-res Beholder_load_card.png artwork quad (unshaded for exact color fidelity!)
	var card_mi := MeshInstance3D.new()
	card_mi.name = "BeholderLoadCardQuad"
	card_mi.layers = 2
	var quad := QuadMesh.new()
	quad.size = Vector2(CARD_WIDTH_M, CARD_HEIGHT_M)
	_card_mat = StandardMaterial3D.new()
	_card_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_card_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_card_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_card_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_card_mat.render_priority = 19
	var tex := _load_texture_path(LOAD_CARD_PATH)
	if tex != null:
		_card_mat.albedo_texture = tex
	else:
		_card_mat.albedo_color = Color(0.06, 0.10, 0.20, 1.0)
	card_mi.mesh = quad
	card_mi.material_override = _card_mat
	add_child(card_mi)

	# 2b. Floating 3D SkyFrames_Beholder.png logo hovering in front of the load card
	#     with soft Gaussian cast drop shadow on the card surface + antique bronze 3D relief backing!
	var logo_tex := _load_texture_path(TITLE_LOGO_PATH)
	if logo_tex != null:
		_title_shadow_mesh = MeshInstance3D.new()
		_title_shadow_mesh.name = "SkyFramesLogoShadow"
		_title_shadow_mesh.layers = 2
		var sh_quad := QuadMesh.new()
		sh_quad.size = Vector2(LOGO_WIDTH_M * 1.025, LOGO_HEIGHT_M * 1.025)
		_title_shadow_mesh.mesh = sh_quad
		var sh_shader := load(SHADOW_SHADER_PATH) as Shader
		if sh_shader != null:
			_title_shadow_mat = ShaderMaterial.new()
			_title_shadow_mat.shader = sh_shader
			_title_shadow_mat.set_shader_parameter("logo_tex", logo_tex)
			_title_shadow_mat.set_shader_parameter("shadow_color", Color(0.025, 0.018, 0.045, 0.66))
			_title_shadow_mat.set_shader_parameter("blur_radius", 0.0072)
			_title_shadow_mat.set_shader_parameter("fade_alpha", 1.0)
			_title_shadow_mat.render_priority = 20
			_title_shadow_mesh.material_override = _title_shadow_mat
		_title_shadow_mesh.position = Vector3(
			LOGO_BASE_OFFSET.x + LOGO_SHADOW_OFFSET.x,
			LOGO_BASE_OFFSET.y + LOGO_SHADOW_OFFSET.y,
			0.006
		)
		add_child(_title_shadow_mesh)

		_title_pivot = Node3D.new()
		_title_pivot.name = "SkyFramesFloatingLogoPivot"
		_title_pivot.position = LOGO_BASE_OFFSET
		add_child(_title_pivot)

		# Subtle antique-bronze 3D extrusion/thickness layer immediately behind the front logo
		_title_depth_mesh = MeshInstance3D.new()
		_title_depth_mesh.name = "SkyFramesLogoReliefBack"
		_title_depth_mesh.layers = 2
		var d_quad := QuadMesh.new()
		d_quad.size = Vector2(LOGO_WIDTH_M, LOGO_HEIGHT_M)
		_title_depth_mat = StandardMaterial3D.new()
		_title_depth_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_title_depth_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_title_depth_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_title_depth_mat.no_depth_test = false
		_title_depth_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_title_depth_mat.albedo_texture = logo_tex
		_title_depth_mat.albedo_color = Color(0.24, 0.13, 0.06, 0.94)
		_title_depth_mat.render_priority = 21
		_title_depth_mesh.mesh = d_quad
		_title_depth_mesh.material_override = _title_depth_mat
		_title_depth_mesh.position = Vector3(0.004, -0.005, -0.012)
		_title_pivot.add_child(_title_depth_mesh)

		# Crisp front-facing SkyFrames_Beholder.png artwork quad
		_title_logo_mesh = MeshInstance3D.new()
		_title_logo_mesh.name = "SkyFramesLogoQuad"
		_title_logo_mesh.layers = 2
		var l_quad := QuadMesh.new()
		l_quad.size = Vector2(LOGO_WIDTH_M, LOGO_HEIGHT_M)
		_title_logo_mat = StandardMaterial3D.new()
		_title_logo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_title_logo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_title_logo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_title_logo_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_title_logo_mat.albedo_texture = logo_tex
		_title_logo_mat.render_priority = 22
		_title_logo_mesh.mesh = l_quad
		_title_logo_mesh.material_override = _title_logo_mat
		_title_pivot.add_child(_title_logo_mesh)

	# 3. Antique-brass loading progress bar directly below the card
	var bar_y := -(CARD_HEIGHT_M * 0.5) - 0.072
	var bar_w := 1.28
	_track_mesh = MeshInstance3D.new()
	_track_mesh.name = "ProgressTrack"
	_track_mesh.layers = 2
	var tmesh := BoxMesh.new()
	tmesh.size = Vector3(bar_w, 0.018, 0.008)
	_track_mat = StandardMaterial3D.new()
	_track_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_track_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_track_mat.albedo_color = Color(0.11, 0.15, 0.25, 0.90)
	_track_mat.render_priority = 19
	_track_mesh.mesh = tmesh
	_track_mesh.material_override = _track_mat
	_track_mesh.position = Vector3(0.0, bar_y, 0.004)
	add_child(_track_mesh)

	_fill_mesh = MeshInstance3D.new()
	_fill_mesh.name = "ProgressFill"
	_fill_mesh.layers = 2
	var fmesh := BoxMesh.new()
	fmesh.size = Vector3(bar_w, 0.014, 0.010)
	_fill_mat = StandardMaterial3D.new()
	_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mat.albedo_color = Color(0.92, 0.76, 0.42, 0.98)
	_fill_mat.render_priority = 20
	_fill_mesh.mesh = fmesh
	_fill_mesh.material_override = _fill_mat
	_fill_mesh.position = Vector3(-bar_w * 0.5, bar_y, 0.006)
	add_child(_fill_mesh)

	# 4. Warm parchment loading stage label underneath the progress bar
	_status_label = Label3D.new()
	_status_label.name = "LoadingStatusLabel"
	_status_label.layers = 2
	_status_label.text = "Initializing Beholder Observatory..."
	_status_label.font_size = 38
	_status_label.pixel_size = 0.00125
	_status_label.modulate = Color(0.95, 0.89, 0.74, 1.0)
	_status_label.outline_size = 10
	_status_label.outline_modulate = Color(0.03, 0.05, 0.11, 0.95)
	_status_label.position = Vector3(0.0, bar_y - 0.058, 0.008)
	_status_label.render_priority = 21
	add_child(_status_label)

	_update_progress_bar_mesh()


func _load_texture_path(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var res := load(res_path)
		if res is Texture2D:
			return res as Texture2D
	var abs_p := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_p):
		var img := Image.load_from_file(abs_p)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


func attach_to_camera(cam: Camera3D, is_vr: bool) -> void:
	_camera = cam
	_is_vr = is_vr
	snap_to_camera()


func snap_to_camera() -> void:
	if _display_mode != DisplayMode.CENTERED_LOADING:
		return
	if _camera == null or not is_instance_valid(_camera):
		return
	var dist := VR_DISTANCE_M if _is_vr else DESKTOP_DISTANCE_M
	var fwd := -_camera.global_transform.basis.z
	if _is_vr:
		fwd.y = 0.0
	if fwd.length_squared() < 1e-4:
		fwd = Vector3(0.0, 0.0, -1.0)
	else:
		fwd = fwd.normalized()
	var target_pos := _camera.global_position + fwd * dist + Vector3(0.0, 0.02 if _is_vr else 0.03, 0.0)
	global_position = target_pos
	look_at(_camera.global_position + Vector3(0.0, 0.02 if _is_vr else 0.03, 0.0), Vector3.UP)
	rotate_object_local(Vector3.UP, PI)
	scale = Vector3.ONE
	_follow_initialized = true


func dock_above_desktop_rect(target_rect_px: Rect2, duration_sec: float = 0.38) -> void:
	## Smoothly transitions the 3D Beholder card + floating SkyFrames logo from center loading
	## into an exact 3D header banner above the Desktop Account Selection panel.
	_dock_start_pos = global_position
	_dock_start_quat = quaternion
	_dock_start_scale = scale
	_desktop_target_rect = target_rect_px
	_display_mode = DisplayMode.DOCKED_DESKTOP_HEADER
	_dock_duration = maxf(0.05, duration_sec)
	_dock_elapsed = 0.0
	_hide_progress = true
	_progress_target = 1.0


func update_desktop_header_rect(target_rect_px: Rect2) -> void:
	_desktop_target_rect = target_rect_px


func dock_above_vr_panel(panel: Node3D, panel_top_local_y: float, panel_width_m: float, duration_sec: float = 0.42) -> void:
	## Smoothly docks the 3D Beholder card + floating SkyFrames logo directly above the
	## VR User Profile Gate panel and anchors it rigidly to the panel's 3D transform.
	_dock_start_pos = global_position
	_dock_start_quat = quaternion
	_dock_start_scale = scale
	_vr_anchor_panel = panel
	_vr_anchor_top_y = panel_top_local_y
	_vr_anchor_width_m = panel_width_m
	_display_mode = DisplayMode.DOCKED_VR_HEADER
	_dock_duration = maxf(0.05, duration_sec)
	_dock_elapsed = 0.0
	_hide_progress = true
	_progress_target = 1.0


func snap_docked_immediately() -> void:
	if _display_mode == DisplayMode.CENTERED_LOADING:
		return
	_dock_elapsed = _dock_duration
	_hide_progress = true
	_progress_alpha = 0.0
	_apply_alpha(_fade_alpha)
	if _display_mode == DisplayMode.DOCKED_DESKTOP_HEADER:
		var target := _compute_desktop_dock_target()
		global_position = target["pos"]
		quaternion = target["quat"]
		scale = target["scale"]
	elif _display_mode == DisplayMode.DOCKED_VR_HEADER:
		var target := _compute_vr_dock_target()
		global_position = target["pos"]
		quaternion = target["quat"]
		scale = target["scale"]


func is_docked() -> bool:
	return _display_mode != DisplayMode.CENTERED_LOADING


func is_dock_settled() -> bool:
	return _display_mode != DisplayMode.CENTERED_LOADING and _dock_elapsed >= _dock_duration


func set_progress(fraction: float, status_text: String = "") -> void:
	_progress_target = clampf(fraction, 0.0, 1.0)
	if status_text != "" and _status_label != null:
		_status_label.text = status_text


func fade_out_and_free(duration_sec: float = 0.45) -> void:
	if _fading_out:
		return
	_fading_out = true
	_fade_duration = maxf(0.1, duration_sec)
	_progress_target = 1.0


func _compute_desktop_dock_target() -> Dictionary:
	if _camera == null or not is_instance_valid(_camera):
		return { "pos": global_position, "quat": quaternion, "scale": scale }
	var vp_node := _camera.get_viewport()
	if vp_node == null:
		return { "pos": global_position, "quat": quaternion, "scale": scale }
	var vp := vp_node.get_visible_rect().size
	if vp.x < 1.0 or vp.y < 1.0:
		return { "pos": global_position, "quat": quaternion, "scale": scale }

	var d := DESKTOP_DOCK_DISTANCE_M
	var half_h := d * tan(deg_to_rad(_camera.fov) * 0.5)
	var half_w := half_h * (vp.x / vp.y)

	var rect := _desktop_target_rect
	if rect.size.x < 10.0 or rect.size.y < 10.0:
		rect = Rect2(vp.x * 0.25, 16.0, vp.x * 0.50, vp.y * 0.34)

	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	var ndc_x := (cx / vp.x) * 2.0 - 1.0
	var ndc_y := 1.0 - (cy / vp.y) * 2.0
	var local_pos := Vector3(ndc_x * half_w, ndc_y * half_h, -d)
	var world_pos := _camera.global_transform * local_pos

	var avail_w_m := (rect.size.x / vp.x) * (half_w * 2.0)
	var avail_h_m := (rect.size.y / vp.y) * (half_h * 2.0)
	var s := minf(avail_w_m / (CARD_WIDTH_M + FRAME_PAD_M), avail_h_m / (CARD_HEIGHT_M + FRAME_PAD_M))
	s = clampf(s, 0.18, 1.15)

	# Subtle interactive 3D tilt driven by mouse pointer position so brass bezel & floating logo catch depth
	var yaw_rad := deg_to_rad(_mouse_parallax.x * 3.8)
	var pitch_rad := deg_to_rad(-_mouse_parallax.y * 2.2 + 2.5) # Slight gentle downward tilt toward viewer
	var tilt_basis := Basis(Vector3.UP, yaw_rad) * Basis(Vector3.RIGHT, pitch_rad)
	var target_basis := (_camera.global_transform.basis * tilt_basis).orthonormalized()
	return {
		"pos": world_pos,
		"quat": target_basis.get_rotation_quaternion().normalized(),
		"scale": Vector3(s, s, s)
	}


func _compute_vr_dock_target() -> Dictionary:
	if _vr_anchor_panel == null or not is_instance_valid(_vr_anchor_panel):
		return { "pos": global_position, "quat": quaternion, "scale": scale }
	var s := clampf((_vr_anchor_width_m * 0.90) / (CARD_WIDTH_M + FRAME_PAD_M), 0.42, 0.72)
	var card_half_h := (CARD_HEIGHT_M + FRAME_PAD_M) * 0.5 * s
	var local_pos := Vector3(0.0, _vr_anchor_top_y + card_half_h, 0.018)
	var world_pos := _vr_anchor_panel.global_transform * local_pos
	# Tilt front face (+Z) slightly downward (+6.5 deg around +X) toward the user's eyes
	var tilt_basis := Basis(Vector3.RIGHT, deg_to_rad(6.5))
	var target_basis := (_vr_anchor_panel.global_transform.basis * tilt_basis).orthonormalized()
	return {
		"pos": world_pos,
		"quat": target_basis.get_rotation_quaternion().normalized(),
		"scale": Vector3(s, s, s)
	}


func _input(event: InputEvent) -> void:
	if _is_vr or _display_mode != DisplayMode.DOCKED_DESKTOP_HEADER:
		return
	if event is InputEventMouseMotion and _camera != null and is_instance_valid(_camera):
		var vp_node := _camera.get_viewport()
		if vp_node != null:
			var vp_sz := vp_node.get_visible_rect().size
			if vp_sz.x > 1.0 and vp_sz.y > 1.0:
				var mpos := (event as InputEventMouseMotion).position
				_mouse_target_parallax = Vector2(
					clampf((mpos.x / vp_sz.x) * 2.0 - 1.0, -1.0, 1.0),
					clampf((mpos.y / vp_sz.y) * 2.0 - 1.0, -1.0, 1.0)
				)
				_mouse_moved = true


func _process(delta: float) -> void:
	_anim_time += delta

	# Smooth progress bar animation (and fade out progress elements once docked above account selection)
	_progress_visual = lerpf(_progress_visual, _progress_target, clampf(delta * 10.0, 0.0, 1.0))
	_update_progress_bar_mesh()
	if _hide_progress and _progress_alpha > 0.0:
		_progress_alpha = maxf(0.0, _progress_alpha - delta / 0.18)
		_apply_progress_alpha(_progress_alpha * _fade_alpha)

	# Update Desktop cursor parallax smoothly once the user moves the pointer
	if not _is_vr and _display_mode == DisplayMode.DOCKED_DESKTOP_HEADER and _mouse_moved:
		_mouse_parallax = _mouse_parallax.lerp(_mouse_target_parallax, clampf(delta * 5.5, 0.0, 1.0))
	else:
		_mouse_parallax = _mouse_parallax.lerp(Vector2.ZERO, clampf(delta * 5.0, 0.0, 1.0))

	# Animate the floating 3D SkyFrames_Beholder.png logo & synced soft drop shadow
	_update_floating_logo_motion()

	# Positioning according to display mode
	if _display_mode == DisplayMode.CENTERED_LOADING:
		if not _fading_out and _camera != null and is_instance_valid(_camera):
			if not _follow_initialized:
				snap_to_camera()
			elif _is_vr:
				var fwd := -_camera.global_transform.basis.z
				fwd.y = 0.0
				fwd = fwd.normalized() if fwd.length_squared() > 1e-4 else Vector3(0.0, 0.0, -1.0)
				var desired_pos := _camera.global_position + fwd * VR_DISTANCE_M + Vector3(0.0, 0.02, 0.0)
				global_position = global_position.lerp(desired_pos, clampf(delta * 4.5, 0.0, 1.0))
				var target_xform := global_transform.looking_at(_camera.global_position + Vector3(0.0, 0.02, 0.0), Vector3.UP)
				target_xform.basis = target_xform.basis.rotated(target_xform.basis.y.normalized(), PI)
				quaternion = quaternion.slerp(target_xform.basis.get_rotation_quaternion(), clampf(delta * 5.0, 0.0, 1.0)).normalized()
	elif _display_mode == DisplayMode.DOCKED_DESKTOP_HEADER:
		_dock_elapsed = minf(_dock_elapsed + delta, _dock_duration)
		var t := clampf(_dock_elapsed / _dock_duration, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 3.0)
		var target := _compute_desktop_dock_target()
		global_position = _dock_start_pos.lerp(target["pos"], e)
		quaternion = _dock_start_quat.slerp(target["quat"], e).normalized()
		scale = _dock_start_scale.lerp(target["scale"], e)
	elif _display_mode == DisplayMode.DOCKED_VR_HEADER:
		_dock_elapsed = minf(_dock_elapsed + delta, _dock_duration)
		var t := clampf(_dock_elapsed / _dock_duration, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - t, 3.0)
		var target := _compute_vr_dock_target()
		global_position = _dock_start_pos.lerp(target["pos"], e)
		quaternion = _dock_start_quat.slerp(target["quat"], e).normalized()
		scale = _dock_start_scale.lerp(target["scale"], e)

	# Smooth fade-out once user enters the Observatory
	if _fading_out:
		_fade_alpha = maxf(0.0, _fade_alpha - delta / _fade_duration)
		_apply_alpha(_fade_alpha)
		if _fade_alpha <= 0.001:
			fade_finished.emit()
			queue_free()


func _update_floating_logo_motion() -> void:
	if _title_pivot == null:
		return
	var bob_y := sin(_anim_time * 1.45) * 0.011
	var bob_z := cos(_anim_time * 1.05) * 0.009
	var p_x := _mouse_parallax.x * 0.016
	var p_y := -_mouse_parallax.y * 0.010
	_title_pivot.position = Vector3(
		LOGO_BASE_OFFSET.x + p_x,
		LOGO_BASE_OFFSET.y + bob_y + p_y,
		LOGO_BASE_OFFSET.z + bob_z
	)
	_title_pivot.rotation = Vector3(
		cos(_anim_time * 0.78) * 0.018 - _mouse_parallax.y * 0.025,
		sin(_anim_time * 0.92) * 0.030 + _mouse_parallax.x * 0.035,
		sin(_anim_time * 0.60) * 0.006
	)
	if _title_shadow_mesh != null:
		_title_shadow_mesh.position = Vector3(
			LOGO_BASE_OFFSET.x + LOGO_SHADOW_OFFSET.x - p_x * 0.55,
			LOGO_BASE_OFFSET.y + LOGO_SHADOW_OFFSET.y + bob_y * 0.45 - p_y * 0.55,
			0.006
		)
		var sh_s := 1.0 + bob_z * 0.65
		_title_shadow_mesh.scale = Vector3(sh_s, sh_s, 1.0)


func _update_progress_bar_mesh() -> void:
	if _fill_mesh == null:
		return
	var bar_w := 1.28
	var f := clampf(_progress_visual, 0.015, 1.0)
	_fill_mesh.scale.x = f
	_fill_mesh.position.x = -bar_w * 0.5 + (bar_w * f) * 0.5


func _apply_progress_alpha(pa: float) -> void:
	var cpa := clampf(pa, 0.0, 1.0)
	var show_prog := cpa > 0.005
	if _track_mesh != null:
		_track_mesh.visible = show_prog
	if _fill_mesh != null:
		_fill_mesh.visible = show_prog
	if _status_label != null:
		_status_label.visible = show_prog
	if _track_mat != null:
		_track_mat.albedo_color = Color(0.11, 0.15, 0.25, 0.90 * cpa)
	if _fill_mat != null:
		_fill_mat.albedo_color = Color(0.92, 0.76, 0.42, 0.98 * cpa)
	if _status_label != null:
		_status_label.modulate = Color(0.95, 0.89, 0.74, cpa)
		_status_label.outline_modulate = Color(0.03, 0.05, 0.11, 0.95 * cpa)


func _apply_alpha(a: float) -> void:
	var ca := clampf(a, 0.0, 1.0)
	if _card_mat != null:
		_card_mat.albedo_color = Color(1.0, 1.0, 1.0, ca)
	if _frame_mat != null:
		_frame_mat.albedo_color = Color(0.56, 0.44, 0.22, ca)
		_frame_mat.emission_energy_multiplier = 0.25 * ca
	if _title_logo_mat != null:
		_title_logo_mat.albedo_color = Color(1.0, 1.0, 1.0, ca)
	if _title_depth_mat != null:
		_title_depth_mat.albedo_color = Color(0.24, 0.13, 0.06, 0.94 * ca)
	if _title_shadow_mat != null:
		_title_shadow_mat.set_shader_parameter("fade_alpha", ca)
	_apply_progress_alpha(_progress_alpha * ca)
