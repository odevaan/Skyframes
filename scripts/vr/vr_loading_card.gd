class_name VrLoadingCard
extends Node3D

## Floating 3D VR & Desktop Loading Splash displaying Beholder_load_card.png
## in front of the active camera (XRCamera3D in Quest 3 VR, DesktopCamera3D on Desktop)
## while catalogs, celestial dome, globes, and UI initialize asynchronously.

const LOAD_CARD_PATH := "res://images/Beholder_load_card.png"
const CARD_WIDTH_M := 1.92
const CARD_HEIGHT_M := 1.0716 # Exact 2752:1536 (1.7917:1) aspect ratio of Beholder_load_card.png
const VR_DISTANCE_M := 2.15
const DESKTOP_DISTANCE_M := 1.52

var _camera: Camera3D = null
var _is_vr: bool = false
var _card_mat: StandardMaterial3D
var _frame_mat: StandardMaterial3D
var _track_mat: StandardMaterial3D
var _fill_mat: StandardMaterial3D
var _fill_mesh: MeshInstance3D
var _status_label: Label3D

var _progress_target: float = 0.05
var _progress_visual: float = 0.05
var _fade_alpha: float = 1.0
var _fading_out: bool = false
var _fade_duration: float = 0.55
var _follow_initialized: bool = false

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
	fbox.size = Vector3(CARD_WIDTH_M + 0.052, CARD_HEIGHT_M + 0.052, 0.016)
	_frame_mat = StandardMaterial3D.new()
	_frame_mat.albedo_color = Color(0.58, 0.46, 0.24, 1.0)
	_frame_mat.metallic = 0.78
	_frame_mat.roughness = 0.30
	_frame_mat.emission_enabled = true
	_frame_mat.emission = Color(0.28, 0.21, 0.09)
	_frame_mat.emission_energy_multiplier = 0.35
	_frame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_frame_mat.render_priority = 18
	frame.mesh = fbox
	frame.material_override = _frame_mat
	frame.position = Vector3(0.0, 0.0, -0.012)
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
	var tex := _load_card_texture()
	if tex != null:
		_card_mat.albedo_texture = tex
	else:
		_card_mat.albedo_color = Color(0.06, 0.10, 0.20, 1.0)
	card_mi.mesh = quad
	card_mi.material_override = _card_mat
	add_child(card_mi)

	# 3. Antique-brass loading progress bar directly below the card
	var bar_y := -(CARD_HEIGHT_M * 0.5) - 0.072
	var bar_w := 1.28
	var track := MeshInstance3D.new()
	track.name = "ProgressTrack"
	track.layers = 2
	var tmesh := BoxMesh.new()
	tmesh.size = Vector3(bar_w, 0.018, 0.008)
	_track_mat = StandardMaterial3D.new()
	_track_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_track_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_track_mat.albedo_color = Color(0.11, 0.15, 0.25, 0.90)
	_track_mat.render_priority = 19
	track.mesh = tmesh
	track.material_override = _track_mat
	track.position = Vector3(0.0, bar_y, 0.004)
	add_child(track)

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


func _load_card_texture() -> Texture2D:
	if ResourceLoader.exists(LOAD_CARD_PATH):
		var res := load(LOAD_CARD_PATH)
		if res is Texture2D:
			return res as Texture2D
	var abs_p := ProjectSettings.globalize_path(LOAD_CARD_PATH)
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
	_follow_initialized = true


func set_progress(fraction: float, status_text: String = "") -> void:
	_progress_target = clampf(fraction, 0.0, 1.0)
	if status_text != "" and _status_label != null:
		_status_label.text = status_text


func fade_out_and_free(duration_sec: float = 0.55) -> void:
	if _fading_out:
		return
	_fading_out = true
	_fade_duration = maxf(0.1, duration_sec)
	_progress_target = 1.0


func _process(delta: float) -> void:
	# Smooth progress bar animation
	_progress_visual = lerpf(_progress_visual, _progress_target, clampf(delta * 10.0, 0.0, 1.0))
	_update_progress_bar_mesh()

	# In VR, gently follow head pose while loading (handles delayed OpenXR tracking initialization cleanly)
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

	# Smooth fade-out once startup finishes
	if _fading_out:
		_fade_alpha = maxf(0.0, _fade_alpha - delta / _fade_duration)
		_apply_alpha(_fade_alpha)
		if _fade_alpha <= 0.001:
			fade_finished.emit()
			queue_free()


func _update_progress_bar_mesh() -> void:
	if _fill_mesh == null:
		return
	var bar_w := 1.28
	var f := clampf(_progress_visual, 0.015, 1.0)
	_fill_mesh.scale.x = f
	_fill_mesh.position.x = -bar_w * 0.5 + (bar_w * f) * 0.5


func _apply_alpha(a: float) -> void:
	var ca := clampf(a, 0.0, 1.0)
	if _card_mat != null:
		_card_mat.albedo_color = Color(1.0, 1.0, 1.0, ca)
	if _frame_mat != null:
		_frame_mat.albedo_color = Color(0.58, 0.46, 0.24, ca)
		_frame_mat.emission_energy_multiplier = 0.35 * ca
	if _track_mat != null:
		_track_mat.albedo_color = Color(0.11, 0.15, 0.25, 0.90 * ca)
	if _fill_mat != null:
		_fill_mat.albedo_color = Color(0.92, 0.76, 0.42, 0.98 * ca)
	if _status_label != null:
		_status_label.modulate = Color(0.95, 0.89, 0.74, ca)
		_status_label.outline_modulate = Color(0.03, 0.05, 0.11, 0.95 * ca)
