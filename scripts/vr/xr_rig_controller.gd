class_name XrRigController
extends Node3D

## Manages both:
## - Quest 3 / Quest Link OpenXR rig (seated 360° dome + Touch controllers + Passthrough toggle)
## - Seamless Windows Desktop fallback rig (orbit camera, mouse select/paint, scroll zoom)
##
## Controller Mapping (Quest 3 Touch):
##   Right Trigger : Click VR UI / Select Sky or Paint Mosaic Rectangle on Sky
##   Left/Right Grip : Grab & smoothly rotate celestial sphere (in Equatorial mode)
##   Right Thumbstick Y : Adjust Framing Loupe zoom (or scroll UI when pointing at panel)
##   Left Thumbstick X/Y : Smooth seated sky rotation (yaw/pitch)
##   Button B / Y : Toggle VR Control Panel visibility / re-center panel in front of gaze
##   Button A / X : Toggle Framing Loupe visibility

signal sky_clicked(ray_origin: Vector3, world_dir: Vector3)
signal paint_started(ray_origin: Vector3, world_dir: Vector3)
signal paint_updated(ray_origin: Vector3, world_dir: Vector3)
signal paint_finished(ray_origin: Vector3, world_dir: Vector3)
signal sky_drag_rotated(rot_delta: Quaternion)
signal loupe_zoom_delta(delta: float)
signal photo_place_drag_updated(ray_origin: Vector3, world_dir: Vector3)
signal photo_place_scale_delta(scale_mult: float)
signal photo_place_rotate_delta(delta_pa_deg: float)
signal toggle_loupe_requested()
signal toggle_ui_requested()
signal aim_ray_updated(world_dir: Vector3)

var xr_active: bool = false
var xr_interface: XRInterface
var fb_passthrough: Object = null
var passthrough_supported: bool = false
var passthrough_enabled: bool = false
var passthrough_opacity: float = 0.85

var xr_origin: XROrigin3D
var xr_camera: XRCamera3D
var left_controller: XRController3D
var right_controller: XRController3D
var right_laser: MeshInstance3D
var right_laser_dot: MeshInstance3D

var desktop_camera: Camera3D
var vr_ui_panel: VrUiPanel
var framing_loupe: FramingLoupe
var earth_globe: EarthGlobePicker

var paint_mode_enabled: bool = false
var photo_placement_mode: bool = false
var allow_free_sky_rotation: bool = true

var _desktop_yaw: float = 0.0
var _desktop_pitch: float = 0.0
var _desktop_fov: float = 65.0
var _desktop_orbiting: bool = false
var _desktop_spinning_globe: bool = false
var _desktop_painting: bool = false
var _desktop_placing_photo: bool = false

var _vr_painting: bool = false
var _vr_placing_photo: bool = false
var _vr_ui_captured: bool = false
var _vr_ui_grabbing: bool = false
var _vr_ui_grab_by_trigger: bool = false
var _vr_ui_grab_hand: XRController3D = null
var _vr_ui_grab_dist: float = 1.45
var _vr_ui_grab_local_hit: Vector3 = Vector3.ZERO
var _vr_ui_yaw_offset_rad: float = 0.0
var _vr_ui_pitch_offset_rad: float = 0.0
var _vr_orb_pending_click: String = ""
var _vr_orb_press_world: Vector3 = Vector3.ZERO
var _vr_grip_active: bool = false
var _vr_grip_spinning_globe: bool = false
var _vr_grip_last_dir: Vector3 = Vector3.FORWARD
var _vr_last_ui_hit: Vector3 = Vector3.ZERO
var _vr_right_trigger_prev: bool = false
var _vr_right_grip_prev: bool = false
var _vr_left_grip_prev: bool = false


func _ready() -> void:
	_build_xr_nodes()
	_build_desktop_camera()
	_init_openxr()


func _build_xr_nodes() -> void:
	xr_origin = XROrigin3D.new()
	xr_origin.name = "XROrigin3D"
	add_child(xr_origin)

	xr_camera = XRCamera3D.new()
	xr_camera.name = "XRCamera3D"
	xr_camera.near = 0.05
	xr_camera.far = 300.0
	xr_origin.add_child(xr_camera)

	left_controller = XRController3D.new()
	left_controller.name = "LeftController"
	left_controller.tracker = &"left_hand"
	left_controller.pose = &"aim"
	left_controller.button_pressed.connect(_on_left_button_pressed)
	xr_origin.add_child(left_controller)
	_attach_controller_visual(left_controller, Color(0.25, 0.72, 1.0, 0.9))

	right_controller = XRController3D.new()
	right_controller.name = "RightController"
	right_controller.tracker = &"right_hand"
	right_controller.pose = &"aim"
	right_controller.button_pressed.connect(_on_right_button_pressed)
	xr_origin.add_child(right_controller)
	_attach_controller_visual(right_controller, Color(0.35, 1.0, 0.75, 0.95))

	# Crisp laser pointer beam on right Touch controller (layer 2 so FramingLoupe hides it)
	right_laser = MeshInstance3D.new()
	right_laser.name = "PointerLaser"
	right_laser.layers = 2
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0022
	cyl.bottom_radius = 0.0022
	cyl.height = 8.0
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lmat.albedo_color = Color(0.35, 0.95, 1.0, 0.75)
	right_laser.mesh = cyl
	right_laser.material_override = lmat
	right_laser.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	right_laser.position = Vector3(0.0, 0.0, -4.0)
	right_controller.add_child(right_laser)

	# Glowing 3D tip sphere at UI intersection point for crisp VR stereo depth
	right_laser_dot = MeshInstance3D.new()
	right_laser_dot.name = "PointerTipDot"
	right_laser_dot.layers = 2
	var dot_s := SphereMesh.new()
	dot_s.radius = 0.0085
	dot_s.height = 0.017
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.albedo_color = Color(0.45, 1.0, 1.0, 1.0)
	dmat.render_priority = 12
	right_laser_dot.mesh = dot_s
	right_laser_dot.material_override = dmat
	right_laser_dot.visible = false
	add_child(right_laser_dot)


func _attach_controller_visual(ctrl: XRController3D, accent: Color) -> void:
	# Tactile PBR anodized graphite body + luminous cyan/emerald accent ring
	var mi := MeshInstance3D.new()
	mi.layers = 2
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.017
	mesh.height = 0.11
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.11, 0.14, 0.19, 1.0)
	mat.metallic = 0.72
	mat.roughness = 0.28
	mat.clearcoat = 0.55
	mat.clearcoat_roughness = 0.15
	mi.mesh = mesh
	mi.material_override = mat
	mi.rotation_degrees = Vector3(65.0, 0.0, 0.0)
	ctrl.add_child(mi)

	var ring := MeshInstance3D.new()
	ring.layers = 2
	var tm := TorusMesh.new()
	tm.inner_radius = 0.018
	tm.outer_radius = 0.022
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = accent
	rmat.emission_enabled = true
	rmat.emission = accent
	rmat.emission_energy_multiplier = 1.65
	rmat.roughness = 0.18
	ring.mesh = tm
	ring.material_override = rmat
	ring.position = Vector3(0.0, 0.012, -0.028)
	ring.rotation_degrees = Vector3(65.0, 0.0, 0.0)
	ctrl.add_child(ring)


func _build_desktop_camera() -> void:
	desktop_camera = Camera3D.new()
	desktop_camera.name = "DesktopCamera3D"
	desktop_camera.near = 0.05
	desktop_camera.far = 300.0
	desktop_camera.fov = _desktop_fov
	add_child(desktop_camera)


var _vr_first_focus_done: bool = false


func _init_openxr() -> void:
	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface != null and (xr_interface.is_initialized() or xr_interface.initialize()):
		xr_active = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.physics_ticks_per_second = 90
		get_viewport().use_xr = true
		xr_camera.current = true
		desktop_camera.current = false
		if xr_interface.has_signal("pose_recentered"):
			xr_interface.pose_recentered.connect(recenter_vr_cockpit)
		if xr_interface.has_signal("session_begun"):
			xr_interface.session_begun.connect(recenter_vr_cockpit)
		if xr_interface.has_signal("session_focussed"):
			xr_interface.session_focussed.connect(func():
				if not _vr_first_focus_done:
					_vr_first_focus_done = true
					recenter_vr_cockpit()
			)
		if Engine.has_singleton("OpenXRFbPassthroughExtension"):
			fb_passthrough = Engine.get_singleton("OpenXRFbPassthroughExtension")
		var modes := xr_interface.get_supported_environment_blend_modes()
		passthrough_supported = modes.has(XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND) or fb_passthrough != null
		print("Skyframes: OpenXR initialized (Quest Link / PCVR). Passthrough supported: ", passthrough_supported, " (Meta FB ext: ", fb_passthrough != null, ")")
	else:
		xr_active = false
		xr_origin.visible = false
		desktop_camera.current = true
		print("Skyframes: OpenXR runtime not active — running in Desktop 3D mode (Right-drag orbit, Left-click/drag select or paint, Scroll zoom).")


func get_active_camera() -> Camera3D:
	return xr_camera if xr_active else desktop_camera


func has_meta_fb_passthrough() -> bool:
	return xr_active and fb_passthrough != null and fb_passthrough.has_method("set_texture_opacity_factor")


func set_passthrough(enabled: bool, opacity: float = -1.0) -> bool:
	passthrough_enabled = enabled
	if opacity >= 0.0:
		passthrough_opacity = clampf(opacity, 0.0, 1.0)
	if xr_active and xr_interface != null:
		if enabled and passthrough_supported:
			get_viewport().transparent_bg = true
			var modes := xr_interface.get_supported_environment_blend_modes()
			if modes.has(XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND):
				xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
			if fb_passthrough != null:
				if fb_passthrough.has_method("set_passthrough_filter"):
					fb_passthrough.call("set_passthrough_filter", 0)
				if fb_passthrough.has_method("set_texture_opacity_factor"):
					fb_passthrough.call("set_texture_opacity_factor", passthrough_opacity)
			return true
		else:
			xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
			get_viewport().transparent_bg = false
	return enabled and passthrough_supported


func set_passthrough_opacity(opacity: float) -> void:
	passthrough_opacity = clampf(opacity, 0.0, 1.0)
	if passthrough_enabled and has_meta_fb_passthrough():
		fb_passthrough.call("set_texture_opacity_factor", passthrough_opacity)


func recenter_vr_cockpit() -> void:
	## Places the VR control slate and Framing Loupe ergonomically in front of the seated user.
	var cam := get_active_camera()
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 1e-4:
		fwd = Vector3(0.0, 0.0, -1.0)
	else:
		fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var origin_pt := cam.global_position

	if vr_ui_panel != null:
		# Reset custom pitch/yaw offsets when explicitly recentering cockpit in front of gaze
		_vr_ui_yaw_offset_rad = 0.0
		_vr_ui_pitch_offset_rad = 0.0
		# Place the floating spherical icons slightly above center gaze so open columns below sit ergonomically
		var ui_pos := origin_pt + fwd * 1.48 + Vector3(0.0, 0.28, 0.0)
		vr_ui_panel.global_position = ui_pos
		vr_ui_panel.look_at(origin_pt + Vector3(0.0, 0.22, 0.0), Vector3.UP)
		vr_ui_panel.rotate_object_local(Vector3.UP, PI)

	if framing_loupe != null:
		var loupe_pos := origin_pt + fwd * 1.42 + right * 0.78 + Vector3(0.0, -0.08, 0.0)
		framing_loupe.global_position = loupe_pos
		framing_loupe.look_at(origin_pt, Vector3.UP)
		framing_loupe.rotate_object_local(Vector3.UP, PI)

	if earth_globe != null and earth_globe.is_interactive_globe():
		earth_globe.set_globe_visible(true, cam, xr_active)


func set_desktop_look_direction(world_dir: Vector3) -> void:
	if world_dir.length_squared() < 1e-8:
		return
	var d := world_dir.normalized()
	_desktop_pitch = clampf(asin(clampf(d.y, -0.999, 0.999)), deg_to_rad(-89.0), deg_to_rad(89.0))
	_desktop_yaw = atan2(-d.x, -d.z)
	_apply_desktop_camera_rotation()


func _apply_desktop_camera_rotation() -> void:
	if desktop_camera != null:
		desktop_camera.basis = Basis(Vector3.UP, _desktop_yaw) * Basis(Vector3.RIGHT, _desktop_pitch)


func _process(delta: float) -> void:
	if xr_active:
		_process_vr_controllers(delta)
	else:
		_process_desktop_keys(delta)


func _process_vr_controllers(delta: float) -> void:
	var ray_origin := right_controller.global_position
	var ray_dir := (-right_controller.global_transform.basis.z).normalized()
	aim_ray_updated.emit(ray_dir)

	var r_trig := right_controller.get_float(&"trigger") > 0.65 or right_controller.is_button_pressed(&"trigger_click")
	var r_grip := right_controller.get_float(&"grip") > 0.65 or right_controller.is_button_pressed(&"grip_click")
	var l_grip := left_controller.get_float(&"grip") > 0.65 or left_controller.is_button_pressed(&"grip_click")
	var l_stick := left_controller.get_vector2(&"primary")
	var r_stick := right_controller.get_vector2(&"primary")

	# Raycast against VR UI unit (layer 4: Top/Bottom Grab Lines, 3D Blue Spherical Icons, and Open Columns Quad)
	var hit_ui := false
	var ui_hit_pos := Vector3.ZERO
	var ui_hit_role := ""
	var ui_hit_orb := ""
	if vr_ui_panel != null and vr_ui_panel.visible:
		var space := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * 6.0, 4)
		var res := space.intersect_ray(query)
		if not res.is_empty():
			hit_ui = true
			ui_hit_pos = res["position"]
			_vr_last_ui_hit = ui_hit_pos
			var col_obj: Object = res.get("collider", null)
			if col_obj != null:
				ui_hit_role = str(col_obj.get_meta("vr_ui_role", "panel_quad"))
				ui_hit_orb = str(col_obj.get_meta("vr_ui_orb_id", ""))
			if ui_hit_role == "orb":
				vr_ui_panel.set_hovered_orb(ui_hit_orb)
				vr_ui_panel.set_grab_bar_visual(false, _vr_ui_grabbing)
			elif ui_hit_role == "grab_bar":
				vr_ui_panel.set_hovered_orb("")
				vr_ui_panel.set_grab_bar_visual(true, _vr_ui_grabbing)
			else:
				vr_ui_panel.set_hovered_orb("")
				vr_ui_panel.set_grab_bar_visual(false, _vr_ui_grabbing)
				vr_ui_panel.send_pointer_move(ui_hit_pos)
				if absf(r_stick.y) > 0.15 and not _vr_ui_grabbing:
					vr_ui_panel.send_pointer_scroll(ui_hit_pos, r_stick.y * delta * 820.0)
		else:
			vr_ui_panel.send_pointer_exit()
	elif vr_ui_panel != null:
		vr_ui_panel.send_pointer_exit()

	# Raycast against Earth Globe Picker (layer 8) only when floating interactively (never when expanded as ground!)
	var hit_globe := false
	var globe_hit_pos := Vector3.ZERO
	if not hit_ui and not _vr_ui_grabbing and earth_globe != null and earth_globe.is_interactive_globe():
		var space_g := get_world_3d().direct_space_state
		var q_g := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * 6.0, 8)
		var res_g := space_g.intersect_ray(q_g)
		if not res_g.is_empty():
			hit_globe = true
			globe_hit_pos = res_g["position"]
			earth_globe.update_hover(globe_hit_pos)
			if r_stick.length() > 0.18:
				earth_globe.spin_by(r_stick.x * delta * 110.0, -r_stick.y * delta * 80.0)
		else:
			earth_globe.clear_hover()
	elif earth_globe != null:
		earth_globe.clear_hover()

	# Adjust laser length & 3D hit dot visually
	var any_hit := hit_ui or hit_globe
	var any_hit_pos := ui_hit_pos if hit_ui else globe_hit_pos
	if _vr_ui_grabbing and _vr_ui_grab_hand == right_controller:
		any_hit = true
		any_hit_pos = ray_origin + ray_dir * _vr_ui_grab_dist
	if right_laser != null:
		var beam_len := ray_origin.distance_to(any_hit_pos) if any_hit else 25.0
		right_laser.scale = Vector3(1.0, beam_len / 8.0, 1.0)
		right_laser.position = Vector3(0.0, 0.0, -beam_len * 0.5)
	if right_laser_dot != null:
		right_laser_dot.visible = any_hit
		if any_hit:
			right_laser_dot.global_position = any_hit_pos - ray_dir * 0.004

	# Right Trigger handling (Grab Lines drag, Orb click-toggle or drag, Column UI click, Globe pick, Sky select/paint)
	if r_trig and not _vr_right_trigger_prev:
		if hit_ui and ui_hit_role == "grab_bar":
			_start_vr_ui_grab(right_controller, ui_hit_pos, true)
			_vr_ui_captured = false
			_vr_orb_pending_click = ""
		elif hit_ui and ui_hit_role == "orb":
			_vr_orb_pending_click = ui_hit_orb
			_vr_orb_press_world = ui_hit_pos
			_vr_ui_captured = false
		elif hit_ui:
			_vr_ui_captured = true
			_vr_orb_pending_click = ""
			vr_ui_panel.send_pointer_button(ui_hit_pos, true)
		elif hit_globe:
			_vr_ui_captured = false
			_vr_orb_pending_click = ""
			earth_globe.pick_at_world_point(globe_hit_pos)
		else:
			_vr_ui_captured = false
			_vr_orb_pending_click = ""
			if photo_placement_mode:
				_vr_placing_photo = true
				photo_place_drag_updated.emit(ray_origin, ray_dir)
			elif paint_mode_enabled:
				_vr_painting = true
				paint_started.emit(ray_origin, ray_dir)
			else:
				sky_clicked.emit(ray_origin, ray_dir)
	elif r_trig and _vr_right_trigger_prev:
		if _vr_orb_pending_click != "" and not _vr_ui_grabbing:
			# If user holds trigger on an orb and drags > 5.5cm, seamlessly move the whole UI unit!
			var cur_pt := ray_origin + ray_dir * ray_origin.distance_to(_vr_orb_press_world)
			if cur_pt.distance_to(_vr_orb_press_world) > 0.055:
				_start_vr_ui_grab(right_controller, _vr_orb_press_world, true)
				_vr_orb_pending_click = ""
		elif _vr_ui_captured and vr_ui_panel != null:
			vr_ui_panel.send_pointer_move(_vr_last_ui_hit)
		elif _vr_placing_photo:
			photo_place_drag_updated.emit(ray_origin, ray_dir)
		elif _vr_painting:
			paint_updated.emit(ray_origin, ray_dir)
	elif not r_trig and _vr_right_trigger_prev:
		if _vr_ui_grabbing and _vr_ui_grab_by_trigger:
			_stop_vr_ui_grab()
		elif _vr_orb_pending_click != "" and vr_ui_panel != null:
			vr_ui_panel.emit_orb_click(_vr_orb_pending_click)
			_vr_orb_pending_click = ""
		elif _vr_ui_captured and vr_ui_panel != null:
			vr_ui_panel.send_pointer_button(_vr_last_ui_hit, false)
			_vr_ui_captured = false
		elif _vr_placing_photo:
			_vr_placing_photo = false
		elif _vr_painting:
			_vr_painting = false
			paint_finished.emit(ray_origin, ray_dir)

	# Grip handling:
	# - If pointing at ANY 3D sphere orb or Top/Bottom Grab Line -> grab & move the entire Main UI as ONE unit!
	# - Else if pointing at Earth Globe -> spin Earth Globe
	# - Else -> smoothly rotate celestial sphere
	var r_grip_just := r_grip and not _vr_right_grip_prev
	var l_grip_just := l_grip and not _vr_left_grip_prev
	if not _vr_ui_grabbing and vr_ui_panel != null and vr_ui_panel.visible:
		if r_grip_just and hit_ui and (ui_hit_role == "orb" or ui_hit_role == "grab_bar"):
			_start_vr_ui_grab(right_controller, ui_hit_pos, false)
		elif l_grip_just:
			var l_orig := left_controller.global_position
			var l_dir := (-left_controller.global_transform.basis.z).normalized()
			var l_res := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(l_orig, l_orig + l_dir * 6.0, 4))
			if not l_res.is_empty():
				var l_col: Object = l_res.get("collider", null)
				var l_role := str(l_col.get_meta("vr_ui_role", "")) if l_col != null else ""
				if l_role == "orb" or l_role == "grab_bar":
					_start_vr_ui_grab(left_controller, l_res["position"], false)

	if _vr_ui_grabbing:
		var hold_ok := false
		if _vr_ui_grab_by_trigger:
			hold_ok = r_trig
		else:
			hold_ok = (r_grip if _vr_ui_grab_hand == right_controller else l_grip)
		if hold_ok:
			var grab_stick := r_stick if _vr_ui_grab_hand == right_controller else l_stick
			# Opposite hand's thumbstick (left stick when holding with right controller!) adjusts Menu Pitch & Yaw!
			var orient_stick := l_stick if _vr_ui_grab_hand == right_controller else r_stick
			_update_vr_ui_grab(delta, grab_stick.y, orient_stick)
		else:
			_stop_vr_ui_grab()
	else:
		var any_grip := r_grip or l_grip
		var grip_ctrl := right_controller if r_grip else left_controller
		var cur_grip_dir := (-grip_ctrl.global_transform.basis.z).normalized()
		if any_grip and not _vr_grip_active:
			_vr_grip_active = true
			_vr_grip_spinning_globe = hit_globe and earth_globe != null and earth_globe.is_interactive_globe()
			_vr_grip_last_dir = cur_grip_dir
		elif any_grip and _vr_grip_active:
			if _vr_grip_spinning_globe and earth_globe != null and earth_globe.is_interactive_globe():
				var d_vec := cur_grip_dir - _vr_grip_last_dir
				var cam_r := xr_camera.global_transform.basis.x
				var cam_u := xr_camera.global_transform.basis.y
				earth_globe.spin_by(d_vec.dot(cam_r) * 240.0, -d_vec.dot(cam_u) * 180.0)
			elif allow_free_sky_rotation:
				var q := Quaternion(_vr_grip_last_dir, cur_grip_dir)
				if q.get_angle() > 0.0005:
					sky_drag_rotated.emit(q)
			_vr_grip_last_dir = cur_grip_dir
		else:
			_vr_grip_active = false
			_vr_grip_spinning_globe = false

	# Left thumbstick spins Earth Globe if visible and pointing at it, else smooth seated sky turn
	if not _vr_ui_grabbing and l_stick.length() > 0.15:
		if hit_globe and earth_globe != null and earth_globe.is_interactive_globe():
			earth_globe.spin_by(l_stick.x * delta * 110.0, -l_stick.y * delta * 80.0)
		elif allow_free_sky_rotation:
			var q_yaw := Quaternion(Vector3.UP, -l_stick.x * delta * 1.1)
			var cam_right := xr_camera.global_transform.basis.x
			var q_pitch := Quaternion(cam_right, l_stick.y * delta * 0.9)
			sky_drag_rotated.emit(q_yaw * q_pitch)

	# Right thumbstick adjusts Guided Photo scale/rotation in photo placement mode, else Framing Loupe zoom
	if not hit_ui and not hit_globe and not _vr_ui_grabbing:
		if photo_placement_mode:
			if absf(r_stick.y) > 0.2:
				photo_place_scale_delta.emit(pow(2.0, r_stick.y * delta * 1.15))
			if absf(r_stick.x) > 0.2:
				photo_place_rotate_delta.emit(r_stick.x * delta * 75.0)
		elif absf(r_stick.y) > 0.2:
			loupe_zoom_delta.emit(r_stick.y * delta * 2.2)

	_vr_right_trigger_prev = r_trig
	_vr_right_grip_prev = r_grip
	_vr_left_grip_prev = l_grip


func _start_vr_ui_grab(hand: XRController3D, hit_pos: Vector3, by_trigger: bool) -> void:
	if vr_ui_panel == null or hand == null:
		return
	_vr_ui_grabbing = true
	_vr_ui_grab_by_trigger = by_trigger
	_vr_ui_grab_hand = hand
	_vr_ui_grab_dist = clampf(hand.global_position.distance_to(hit_pos), 0.55, 3.4)
	_vr_ui_grab_local_hit = vr_ui_panel.to_local(hit_pos)
	vr_ui_panel.set_grab_bar_visual(true, true)


func _update_vr_ui_grab(delta: float, stick_y: float, orient_stick: Vector2 = Vector2.ZERO) -> void:
	if vr_ui_panel == null or _vr_ui_grab_hand == null:
		return
	if absf(stick_y) > 0.2:
		_vr_ui_grab_dist = clampf(_vr_ui_grab_dist + stick_y * delta * 1.25, 0.65, 3.2)

	# Adjust Menu Yaw (left/right) and Pitch (up/down) using the left controller thumbstick while holding with right hand
	if absf(orient_stick.x) > 0.14:
		_vr_ui_yaw_offset_rad = clampf(
			_vr_ui_yaw_offset_rad + orient_stick.x * delta * 1.55,
			deg_to_rad(-110.0),
			deg_to_rad(110.0)
		)
	if absf(orient_stick.y) > 0.14:
		_vr_ui_pitch_offset_rad = clampf(
			_vr_ui_pitch_offset_rad + orient_stick.y * delta * 1.35,
			deg_to_rad(-72.0),
			deg_to_rad(72.0)
		)

	var ctrl_orig := _vr_ui_grab_hand.global_position
	var ctrl_dir := (-_vr_ui_grab_hand.global_transform.basis.z).normalized()
	var desired_hit_world := ctrl_orig + ctrl_dir * _vr_ui_grab_dist

	# Smoothly orient the unified UI assembly toward the user's head, then apply custom Yaw & Pitch tilt!
	var cam_pos := get_active_camera().global_position
	var to_user := cam_pos - desired_hit_world
	if to_user.length_squared() < 1e-4:
		to_user = Vector3(0.0, 0.0, 1.0)
	else:
		to_user = to_user.normalized()
	var right_x := Vector3.UP.cross(to_user)
	if right_x.length_squared() < 1e-4:
		right_x = Vector3.RIGHT
	else:
		right_x = right_x.normalized()
	var up_y := to_user.cross(right_x).normalized()
	var base_q := Basis(right_x, up_y, to_user).orthonormalized().get_rotation_quaternion()
	var tilt_q := (
		Quaternion(Vector3.UP, _vr_ui_yaw_offset_rad)
		* Quaternion(Vector3.RIGHT, -_vr_ui_pitch_offset_rad)
	).normalized()
	var target_q := (base_q * tilt_q).normalized()
	var cur_q := vr_ui_panel.global_basis.get_rotation_quaternion()
	var blended_q := cur_q.slerp(target_q, clampf(delta * 14.0, 0.0, 1.0)).normalized()

	vr_ui_panel.global_basis = Basis(blended_q)
	vr_ui_panel.global_position = desired_hit_world - (vr_ui_panel.global_basis * _vr_ui_grab_local_hit)


func _stop_vr_ui_grab() -> void:
	_vr_ui_grabbing = false
	_vr_ui_grab_by_trigger = false
	_vr_ui_grab_hand = null
	if vr_ui_panel != null:
		vr_ui_panel.set_grab_bar_visual(false, false)


func _on_left_button_pressed(btn_name: String) -> void:
	if btn_name == "by_button" or btn_name == "menu_button":
		toggle_ui_requested.emit()
	elif btn_name == "ax_button":
		toggle_loupe_requested.emit()


func _on_right_button_pressed(btn_name: String) -> void:
	if btn_name == "by_button":
		recenter_vr_cockpit()
	elif btn_name == "ax_button":
		toggle_loupe_requested.emit()


func _process_desktop_keys(delta: float) -> void:
	var yaw_in := 0.0
	var pitch_in := 0.0
	if Input.is_key_pressed(KEY_LEFT): yaw_in += 1.0
	if Input.is_key_pressed(KEY_RIGHT): yaw_in -= 1.0
	if Input.is_key_pressed(KEY_UP): pitch_in += 1.0
	if Input.is_key_pressed(KEY_DOWN): pitch_in -= 1.0
	if yaw_in != 0.0 or pitch_in != 0.0:
		_desktop_yaw += yaw_in * delta * 1.1
		_desktop_pitch = clampf(_desktop_pitch + pitch_in * delta * 0.9, deg_to_rad(-89.0), deg_to_rad(89.0))
		_apply_desktop_camera_rotation()

	if photo_placement_mode:
		if Input.is_key_pressed(KEY_Q):
			photo_place_rotate_delta.emit(-65.0 * delta)
		if Input.is_key_pressed(KEY_E):
			photo_place_rotate_delta.emit(65.0 * delta)
		if Input.is_key_pressed(KEY_BRACKETLEFT):
			photo_place_scale_delta.emit(pow(0.55, delta))
		if Input.is_key_pressed(KEY_BRACKETRIGHT):
			photo_place_scale_delta.emit(pow(1.80, delta))


func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var ray_origin := desktop_camera.project_ray_origin(mb.position)
		var ray_dir := desktop_camera.project_ray_normal(mb.position).normalized()
		var globe_res := _raycast_earth_globe(ray_origin, ray_dir)

		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				if not globe_res.is_empty():
					_desktop_spinning_globe = true
					_desktop_orbiting = false
				else:
					_desktop_orbiting = true
					_desktop_spinning_globe = false
			else:
				_desktop_orbiting = false
				_desktop_spinning_globe = false
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if not globe_res.is_empty():
					earth_globe.pick_at_world_point(globe_res["position"])
				elif photo_placement_mode:
					_desktop_placing_photo = true
					photo_place_drag_updated.emit(ray_origin, ray_dir)
				elif paint_mode_enabled:
					_desktop_painting = true
					paint_started.emit(ray_origin, ray_dir)
				else:
					sky_clicked.emit(ray_origin, ray_dir)
			else:
				if _desktop_placing_photo:
					_desktop_placing_photo = false
				if _desktop_painting:
					_desktop_painting = false
					paint_finished.emit(ray_origin, ray_dir)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if photo_placement_mode and mb.shift_pressed:
				photo_place_scale_delta.emit(1.10)
			else:
				_desktop_fov = clampf(_desktop_fov * 0.88, 8.0, 105.0)
				desktop_camera.fov = _desktop_fov
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if photo_placement_mode and mb.shift_pressed:
				photo_place_scale_delta.emit(0.91)
			else:
				_desktop_fov = clampf(_desktop_fov * 1.14, 8.0, 105.0)
				desktop_camera.fov = _desktop_fov

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var ray_origin := desktop_camera.project_ray_origin(mm.position)
		var ray_dir := desktop_camera.project_ray_normal(mm.position).normalized()
		aim_ray_updated.emit(ray_dir)
		var globe_res := _raycast_earth_globe(ray_origin, ray_dir)
		if not globe_res.is_empty():
			earth_globe.update_hover(globe_res["position"])
		elif earth_globe != null:
			earth_globe.clear_hover()

		if _desktop_spinning_globe and earth_globe != null and earth_globe.is_interactive_globe():
			earth_globe.spin_by(mm.relative.x * 0.45, mm.relative.y * 0.35)
		elif _desktop_orbiting:
			var sens := 0.0032 * (_desktop_fov / 65.0)
			_desktop_yaw += mm.relative.x * sens
			_desktop_pitch = clampf(_desktop_pitch + mm.relative.y * sens, deg_to_rad(-89.0), deg_to_rad(89.0))
			_apply_desktop_camera_rotation()
		elif _desktop_placing_photo:
			photo_place_drag_updated.emit(ray_origin, ray_dir)
		elif _desktop_painting:
			paint_updated.emit(ray_origin, ray_dir)


func _raycast_earth_globe(ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	if earth_globe == null or not earth_globe.is_interactive_globe():
		return {}
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * 8.0, 8)
	return space.intersect_ray(q)
