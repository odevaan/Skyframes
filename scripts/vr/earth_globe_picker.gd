class_name EarthGlobePicker
extends Node3D

## Interactive PBR 3D Earth & Moon Globe System for Astrophotography Site Selection.
##
## Features:
## - Large detailed 3D Earth Globe (R = 0.54 m) with NASA Blue Marble, NASA VIIRS Black Marble
##   night city lights, NASA ocean specular vs. matte continents, NASA ASTER GDEM terrain relief,
##   and outer Rayleigh atmosphere scattering shell with sunset terminator glow
## - Exact datetime-driven Day/Night terminator & twilight bands synchronized with selected UTC time
## - Toggleable planetary data layers:
##     * Day/Night & City Lights
##     * Bortle Light Pollution Map (World Atlas false-color sky brightness)
##     * Live Global Satellite Cloud Cover (clouds.matteason.co.uk, auto-parts under pointer)
##     * Current Aurora Oval (live NOAA SWPC OVATION + geomagnetic dipole fallback)
##     * Observation Sites (Observatories & Dark Sites)
##     * Available Remote Observatories (distinct hosting/rental beacons)
##     * Floating 3D Site Info Card (Bortle, elevation, Sun/Moon alt, remote rigs, live Open-Meteo weather)
## - Illuminated NASA LRO 3D Moon Globe positioned ~1 Earth diameter out with real crater bump relief,
##   Lommel-Seeliger matte regolith shading, Earthshine, and exact solar lunar phase matching datetime!

signal location_picked(lat_deg: float, lon_deg: float, nearest_site: Dictionary)
signal live_data_status_changed(status_text: String)
signal ground_mode_changed(ground_active: bool)

enum GlobeMode {
	HIDDEN,
	FLOATING,
	EXPANDING_TO_GROUND,
	GROUND,
	SHRINKING_TO_FLOAT,
}

const GLOBE_RADIUS := 0.54
const GROUND_EARTH_RADIUS := 120.0 # Broad planetary ground beneath feet (visible horizon limb at ~18.7m, cleanly inside 91m HorizonOverlay!)
const EYE_ABOVE_GROUND := 1.45     # Natural human VR eye height above the observation site surface
const EXPAND_DURATION_SEC := 1.15 # Quick cinematic dive from floating globe down to observation site
const SHRINK_DURATION_SEC := 0.72 # Smooth lift from ground back to floating interactive globe

const MOON_RADIUS := 0.148 # True Moon/Earth diameter ratio (0.273x)
const MOON_ORBIT_OFFSET := Vector3(1.18, 0.18, -0.08) # ~1 Earth diameter clear beside Earth
const CLOUD_OPACITY_NORMAL := 0.34
const CLOUD_OPACITY_LP := 0.14

const EARTH_DAY_PATH := "res://data/textures/earth_satellite_4k.jpg"
const EARTH_DAY_FALLBACK_PATH := "res://data/textures/earth_blue_marble.jpg"
const EARTH_NIGHT_PATH := "res://data/textures/earth_night_lights.jpg"
const EARTH_MASK_PATH := "res://data/textures/earth_land_mask.png"
const EARTH_RELIEF_PATH := "res://data/textures/earth_relief.jpg"
const MOON_ALBEDO_PATH := "res://data/textures/moon_albedo.jpg"
const MOON_BUMP_PATH := "res://data/textures/moon_bump.png"

var _globe_pivot: Node3D
var _earth_mesh_mi: MeshInstance3D
var _earth_mat: ShaderMaterial
var _atmo_mesh_mi: MeshInstance3D
var _atmo_mat: ShaderMaterial
var _clouds_mesh_mi: MeshInstance3D
var _clouds_mat: ShaderMaterial
var _graticule_mi: MeshInstance3D
var _site_pins_root: Node3D
var _remote_pins_root: Node3D
var _active_pin: Node3D
var _hover_pin: MeshInstance3D
var _hover_label: Label3D
var _title_label: Label3D
var _hit_body: StaticBody3D
var _hit_shape: CollisionShape3D

# Illuminated 3D Moon Globe next to Earth
var _moon_root: Node3D
var _moon_mesh_mi: MeshInstance3D
var _moon_mat: ShaderMaterial
var _moon_label: Label3D

# Floating 3D Observation Site Info Card
var _info_card_root: Node3D
var _info_card_vp: SubViewport
var _info_card_quad: MeshInstance3D
var _card_title_lbl: Label
var _card_badge_lbl: Label
var _card_meta_lbl: Label
var _card_astro_lbl: Label
var _card_weather_lbl: Label
var _card_desc_lbl: Label

# Live async keyless data fetcher (clouds, NOAA aurora, Open-Meteo site weather)
var data_fetcher: GlobeDataFetcher

var _locations: Array[Dictionary] = []
var _active_lat: float = 60.17
var _active_lon: float = 24.94
var _sim_unix_time: float = 0.0
var _spin_yaw_deg: float = 0.0
var _spin_pitch_deg: float = 22.0
var _target_yaw_deg: float = 0.0
var _target_pitch_deg: float = 22.0
var _animating_spin: bool = false

# Toggleable layer states
var layer_day_night: bool = true
var layer_light_pollution: bool = false
var layer_clouds: bool = true
var layer_aurora: bool = true
var layer_observatories: bool = true
var layer_remote_observatories: bool = true
var layer_info_cards: bool = true
var layer_moon: bool = true

var _has_clouds_tex: bool = false
var _last_card_site: Dictionary = {}
var _last_card_lat: float = 60.17
var _last_card_lon: float = 24.94
var _last_weather: Dictionary = {}
var _clouds_status: String = "Clouds: loading..."
var _aurora_status: String = "Aurora: modeled oval"

# Earth-to-Ground expansion & transparency state
var _mode: GlobeMode = GlobeMode.HIDDEN
var ground_transparency: float = 0.20 # 0.0 = opaque solid Earth ground, 1.0 = fully transparent
var _current_surface_alpha: float = 1.0
var _transition_t: float = 0.0
var _transition_dur: float = EXPAND_DURATION_SEC
var _anim_cam: Camera3D = null
var _anim_is_vr: bool = false
var _anim_start_surf_world: Vector3 = Vector3.ZERO
var _anim_end_surf_world: Vector3 = Vector3.ZERO
var _anim_start_q: Quaternion = Quaternion.IDENTITY
var _anim_end_q: Quaternion = Quaternion.IDENTITY
var _anim_start_scale: float = 1.0
var _anim_end_scale: float = 1.0
var _anim_start_alpha: float = 1.0
var _anim_end_alpha: float = 1.0
var _anim_site_u_local: Vector3 = Vector3.UP
var _float_target_pos: Vector3 = Vector3.ZERO
var _float_target_node_q: Quaternion = Quaternion.IDENTITY
var _ground_target_q: Quaternion = Quaternion.IDENTITY
var _ground_gliding_site: bool = false


func _ready() -> void:
	visible = false
	_sim_unix_time = float(Time.get_unix_time_from_system())

	data_fetcher = GlobeDataFetcher.new()
	data_fetcher.name = "GlobeDataFetcher"
	add_child(data_fetcher)
	data_fetcher.clouds_texture_ready.connect(_on_clouds_texture_ready)
	data_fetcher.aurora_texture_ready.connect(_on_aurora_texture_ready)
	data_fetcher.site_weather_ready.connect(_on_site_weather_ready)

	_globe_pivot = Node3D.new()
	_globe_pivot.name = "GlobePivot"
	add_child(_globe_pivot)

	_build_earth_sphere()
	_build_clouds_shell()
	_build_atmosphere_shell()
	_build_graticule()
	_build_pins()
	_build_collider()
	_build_moon_globe()
	_build_info_card_3d()
	_build_labels()
	_set_collision_enabled(false)
	_apply_layer_uniforms()
	set_unix_time(_sim_unix_time)


func _process(delta: float) -> void:
	if not visible:
		return

	if _mode == GlobeMode.EXPANDING_TO_GROUND or _mode == GlobeMode.SHRINKING_TO_FLOAT:
		_step_mode_transition(delta)
		return

	if _mode == GlobeMode.GROUND:
		# Keep expanded Earth planet anchored cleanly below the user's feet even if they shift in VR
		if _anim_cam != null and is_instance_valid(_anim_cam):
			var eye := _anim_cam.global_position
			global_position = Vector3(eye.x, eye.y - (GROUND_EARTH_RADIUS + EYE_ABOVE_GROUND), eye.z)
		if _ground_gliding_site:
			var cur_q := _globe_pivot.quaternion
			var nxt_q := cur_q.slerp(_ground_target_q, clampf(delta * 4.5, 0.0, 1.0)).normalized()
			_globe_pivot.quaternion = nxt_q
			if cur_q.angle_to(_ground_target_q) < 0.0015:
				_globe_pivot.quaternion = _ground_target_q
				_ground_gliding_site = false
		return

	if _mode == GlobeMode.FLOATING and _animating_spin:
		var dy := AstroMath.wrap_deg_180(_target_yaw_deg - _spin_yaw_deg)
		var dp := _target_pitch_deg - _spin_pitch_deg
		var k := clampf(delta * 6.0, 0.0, 1.0)
		_spin_yaw_deg = AstroMath.wrap_deg_180(_spin_yaw_deg + dy * k)
		_spin_pitch_deg += dp * k
		if absf(dy) < 0.25 and absf(dp) < 0.25:
			_spin_yaw_deg = _target_yaw_deg
			_spin_pitch_deg = _target_pitch_deg
			_animating_spin = false
		_apply_globe_rotation()


func is_interactive_globe() -> bool:
	return _mode == GlobeMode.FLOATING


func is_ground_active() -> bool:
	return _mode == GlobeMode.GROUND or _mode == GlobeMode.EXPANDING_TO_GROUND


func hide_completely() -> void:
	## Hides both the floating globe and the expanded Earth ground immediately.
	var was_ground := is_ground_active()
	_mode = GlobeMode.HIDDEN
	visible = false
	_set_collision_enabled(false)
	clear_hover()
	if was_ground:
		ground_mode_changed.emit(false)


func set_ground_transparency(t: float) -> void:
	## 0.0 = solid opaque Earth ground, 1.0 = completely transparent / invisible.
	ground_transparency = clampf(t, 0.0, 1.0)
	if _mode == GlobeMode.GROUND:
		_apply_surface_alpha(1.0 - ground_transparency)
	elif _mode == GlobeMode.EXPANDING_TO_GROUND:
		_anim_end_alpha = 1.0 - ground_transparency


func _apply_surface_alpha(alpha_val: float) -> void:
	_current_surface_alpha = clampf(alpha_val, 0.0, 1.0)
	if _earth_mat != null:
		_earth_mat.set_shader_parameter("surface_alpha", _current_surface_alpha)
	if _earth_mesh_mi != null:
		_earth_mesh_mi.visible = _current_surface_alpha > 0.005


func _compute_floating_pose(cam: Camera3D, is_vr: bool) -> Dictionary:
	if cam == null or not is_instance_valid(cam):
		return { "pos": Vector3(0.0, 0.0, -1.9), "quat": Quaternion.IDENTITY }
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1e-4 else Vector3(0.0, 0.0, -1.0)
	var right := fwd.cross(Vector3.UP).normalized()
	var pos := (
		cam.global_position + fwd * 1.55 + right * 0.45 + Vector3(0.0, -0.02, 0.0)
		if is_vr else
		cam.global_position + fwd * 1.95 + right * 0.34 + Vector3(0.0, -0.04, 0.0)
	)
	var look_dir := (cam.global_position - pos).normalized()
	var rx := Vector3.UP.cross(look_dir)
	rx = rx.normalized() if rx.length_squared() > 1e-4 else Vector3.RIGHT
	var uy := look_dir.cross(rx).normalized()
	var q := Basis(rx, uy, look_dir).orthonormalized().get_rotation_quaternion()
	return { "pos": pos, "quat": q }


func _set_floating_accessories_visible(show_on: bool) -> void:
	if _title_label != null:
		_title_label.visible = show_on
	if _graticule_mi != null:
		_graticule_mi.visible = show_on
	if _active_pin != null:
		_active_pin.visible = show_on
	if _site_pins_root != null:
		_site_pins_root.visible = show_on and layer_observatories
	if _remote_pins_root != null:
		_remote_pins_root.visible = show_on and layer_remote_observatories
	if _info_card_root != null:
		_info_card_root.visible = show_on and layer_info_cards
	if _moon_root != null:
		_moon_root.visible = show_on and layer_moon
	if not show_on:
		clear_hover()


func set_globe_visible(show_on: bool, cam: Camera3D = null, is_vr: bool = false, expand_to_ground_on_close: bool = true) -> void:
	_anim_cam = cam
	_anim_is_vr = is_vr

	if show_on:
		if _mode == GlobeMode.GROUND or _mode == GlobeMode.EXPANDING_TO_GROUND:
			# Smoothly lift & shrink the Earth ground back into the floating interactive globe!
			var pose := _compute_floating_pose(cam, is_vr)
			_float_target_pos = pose["pos"]
			_float_target_node_q = pose["quat"]
			_anim_site_u_local = latlon_to_local(_active_lat, _active_lon, 1.0).normalized()
			_anim_start_q = _globe_pivot.global_basis.get_rotation_quaternion().normalized()
			_anim_start_scale = _globe_pivot.scale.x
			_anim_start_surf_world = global_position + (_anim_start_q * _anim_site_u_local) * (GLOBE_RADIUS * _anim_start_scale)
			_anim_start_alpha = _current_surface_alpha

			# Target world rotation of Earth sphere when floating and facing (_active_lat, _active_lon)
			_spin_yaw_deg = AstroMath.wrap_deg_180(-_active_lon)
			_spin_pitch_deg = clampf(_active_lat * 0.65, -55.0, 55.0)
			_target_yaw_deg = _spin_yaw_deg
			_target_pitch_deg = _spin_pitch_deg
			_animating_spin = false
			var local_float_q := (Basis(Vector3.RIGHT, deg_to_rad(_spin_pitch_deg)) * Basis(Vector3.UP, deg_to_rad(_spin_yaw_deg))).get_rotation_quaternion()
			_anim_end_q = (_float_target_node_q * local_float_q).normalized()
			_anim_end_scale = 1.0
			_anim_end_surf_world = _float_target_pos + (_anim_end_q * _anim_site_u_local) * GLOBE_RADIUS
			_anim_end_alpha = 1.0

			# Perform transition with parent unrotated so _globe_pivot holds pure world rotation
			quaternion = Quaternion.IDENTITY
			_globe_pivot.quaternion = _anim_start_q
			_transition_t = 0.0
			_transition_dur = SHRINK_DURATION_SEC
			_mode = GlobeMode.SHRINKING_TO_FLOAT
			visible = true
			_set_collision_enabled(false)
			_set_floating_accessories_visible(false)
			ground_mode_changed.emit(false)
			return

		# Standard opening from HIDDEN into FLOATING interactive globe
		visible = true
		_mode = GlobeMode.FLOATING
		var pose_open := _compute_floating_pose(cam, is_vr)
		global_position = pose_open["pos"]
		quaternion = pose_open["quat"]
		_globe_pivot.scale = Vector3.ONE
		_set_collision_enabled(true)
		_apply_surface_alpha(1.0)
		_set_floating_accessories_visible(true)
		_apply_layer_uniforms()
		focus_on_latlon(_active_lat, _active_lon, true)
		refresh_live_data(false)
		_show_info_card_for(_active_lat, _active_lon, _find_nearest_saved(_active_lat, _active_lon, 3.0))
		return

	# Closing the Earth Globe!
	clear_hover()
	_set_collision_enabled(false)
	if not expand_to_ground_on_close or _mode == GlobeMode.HIDDEN:
		hide_completely()
		return

	# Cinematic expansion: quickly sweep down onto the actual observation site with Earth below our feet!
	var world_pivot_q := _globe_pivot.global_basis.get_rotation_quaternion().normalized()
	_anim_site_u_local = latlon_to_local(_active_lat, _active_lon, 1.0).normalized()
	_anim_start_q = world_pivot_q
	_anim_start_scale = _globe_pivot.scale.x
	_anim_start_surf_world = global_position + (_anim_start_q * _anim_site_u_local) * (GLOBE_RADIUS * _anim_start_scale)
	_anim_start_alpha = _current_surface_alpha

	var eye := cam.global_position if (cam != null and is_instance_valid(cam)) else Vector3.ZERO
	_anim_end_q = ground_orientation_for_latlon(_active_lat, _active_lon)
	_anim_end_scale = GROUND_EARTH_RADIUS / GLOBE_RADIUS
	_anim_end_surf_world = Vector3(eye.x, eye.y - EYE_ABOVE_GROUND, eye.z)
	_anim_end_alpha = 1.0 - ground_transparency

	# Move root to world-aligned orientation so _globe_pivot carries exact world rotation smoothly
	quaternion = Quaternion.IDENTITY
	_globe_pivot.quaternion = _anim_start_q
	_set_floating_accessories_visible(false)
	_transition_t = 0.0
	_transition_dur = EXPAND_DURATION_SEC
	_mode = GlobeMode.EXPANDING_TO_GROUND
	visible = true
	ground_mode_changed.emit(true)


func complete_ground_transition_immediately() -> void:
	## Utility (and test helper) to jump straight to the landed observation-site ground pose.
	if _mode == GlobeMode.EXPANDING_TO_GROUND:
		_transition_t = _transition_dur
		_step_mode_transition(0.016)
	elif _mode == GlobeMode.SHRINKING_TO_FLOAT:
		_transition_t = _transition_dur
		_step_mode_transition(0.016)


func _step_mode_transition(delta: float) -> void:
	_transition_t = minf(_transition_t + delta, _transition_dur)
	var u := clampf(_transition_t / maxf(_transition_dur, 0.01), 0.0, 1.0)
	# Smooth cinematic cubic ease-in-out
	var e := u * u * (3.0 - 2.0 * u)

	# Exponential radius scaling produces thrilling, natural orbital-descent velocity!
	var cur_scale := _anim_start_scale * pow(_anim_end_scale / maxf(_anim_start_scale, 0.001), e)
	var cur_q := _anim_start_q.slerp(_anim_end_q, e).normalized()
	var end_surf := _anim_end_surf_world
	if _mode == GlobeMode.EXPANDING_TO_GROUND and _anim_cam != null and is_instance_valid(_anim_cam):
		var eye := _anim_cam.global_position
		end_surf = Vector3(eye.x, eye.y - EYE_ABOVE_GROUND, eye.z)
	var cur_surf := _anim_start_surf_world.lerp(end_surf, e)

	# Keep Earth centered directly underneath the smoothly gliding observation-site point (zero face-clipping!)
	_globe_pivot.scale = Vector3.ONE * cur_scale
	_globe_pivot.quaternion = cur_q
	global_position = cur_surf - (cur_q * _anim_site_u_local) * (GLOBE_RADIUS * cur_scale)
	_apply_surface_alpha(lerpf(_anim_start_alpha, _anim_end_alpha, e))

	# Gently fade satellite cloud shell out during descent through the atmosphere so clouds never sit at knee height
	if _clouds_mat != null and _clouds_mesh_mi != null:
		var base_cloud_op := CLOUD_OPACITY_LP if layer_light_pollution else CLOUD_OPACITY_NORMAL
		if _mode == GlobeMode.EXPANDING_TO_GROUND:
			var cloud_fade := clampf(1.0 - u * 2.2, 0.0, 1.0)
			_clouds_mat.set_shader_parameter("cloud_opacity", base_cloud_op * cloud_fade)
			_clouds_mesh_mi.visible = layer_clouds and _has_clouds_tex and cloud_fade > 0.02
		else:
			var cloud_in := clampf((u - 0.55) / 0.45, 0.0, 1.0)
			_clouds_mat.set_shader_parameter("cloud_opacity", base_cloud_op * cloud_in)
			_clouds_mesh_mi.visible = layer_clouds and _has_clouds_tex and cloud_in > 0.02

	if u >= 1.0:
		if _mode == GlobeMode.EXPANDING_TO_GROUND:
			_mode = GlobeMode.GROUND
			_ground_target_q = _anim_end_q
			_ground_gliding_site = false
			if _clouds_mesh_mi != null:
				_clouds_mesh_mi.visible = false
			_apply_surface_alpha(1.0 - ground_transparency)
		else:
			# Landed cleanly back in FLOATING interactive globe mode!
			_mode = GlobeMode.FLOATING
			global_position = _float_target_pos
			quaternion = _float_target_node_q
			_globe_pivot.scale = Vector3.ONE
			_apply_globe_rotation()
			_apply_surface_alpha(1.0)
			_set_collision_enabled(true)
			_set_floating_accessories_visible(true)
			_apply_layer_uniforms()
			refresh_live_data(false)
			_show_info_card_for(_active_lat, _active_lon, _find_nearest_saved(_active_lat, _active_lon, 3.0))


static func ground_orientation_for_latlon(lat_deg: float, lon_deg: float) -> Quaternion:
	## Exact world-space orientation placing (lat_deg, lon_deg) straight UP (+Y, under the observer's feet)
	## with geographic North aligned to HorizonOverlay's North (-Z) and East aligned to +X!
	var u_local := latlon_to_local(lat_deg, lon_deg, 1.0).normalized()
	var lon_r := deg_to_rad(lon_deg)
	var e_local := Vector3(cos(lon_r), 0.0, -sin(lon_r)).normalized()
	var n_local := u_local.cross(e_local).normalized()
	# Orthonormal basis mapping (e_local, u_local, -n_local) -> (+X East, +Y Up, +Z South / -Z North)
	var b := Basis(e_local, u_local, -n_local).transposed().orthonormalized()
	return b.get_rotation_quaternion().normalized()


func refresh_live_data(force: bool = true) -> void:
	if data_fetcher == null:
		return
	if layer_clouds or force:
		data_fetcher.request_clouds(force)
	if layer_aurora or force:
		data_fetcher.request_aurora(force)
	data_fetcher.request_site_weather(_active_lat, _active_lon)


func set_layer_options(opts: Dictionary) -> void:
	if opts.has("day_night"): layer_day_night = bool(opts["day_night"])
	if opts.has("light_pollution"): layer_light_pollution = bool(opts["light_pollution"])
	if opts.has("clouds"): layer_clouds = bool(opts["clouds"])
	if opts.has("aurora"): layer_aurora = bool(opts["aurora"])
	if opts.has("observatories"): layer_observatories = bool(opts["observatories"])
	if opts.has("remote_observatories"): layer_remote_observatories = bool(opts["remote_observatories"])
	if opts.has("info_cards"): layer_info_cards = bool(opts["info_cards"])
	if opts.has("moon"): layer_moon = bool(opts["moon"])
	_apply_layer_uniforms()
	if visible:
		if layer_clouds and not _has_clouds_tex:
			data_fetcher.request_clouds(false)
		if layer_aurora:
			data_fetcher.request_aurora(false)


func _apply_layer_uniforms() -> void:
	var is_floating := (_mode == GlobeMode.FLOATING)
	if _earth_mat != null:
		_earth_mat.set_shader_parameter("show_day_night", 1.0 if layer_day_night else 0.0)
		_earth_mat.set_shader_parameter("show_light_pollution", 1.0 if layer_light_pollution else 0.0)
		_earth_mat.set_shader_parameter("show_aurora", 1.0 if layer_aurora else 0.0)
		_earth_mat.set_shader_parameter("show_clouds", 1.0 if (is_floating and layer_clouds and _has_clouds_tex) else 0.0)
		_earth_mat.set_shader_parameter("has_clouds_tex", 1.0 if _has_clouds_tex else 0.0)
	if _atmo_mat != null:
		_atmo_mat.set_shader_parameter("day_night_enabled", 1.0 if layer_day_night else 0.0)
	if _atmo_mesh_mi != null:
		_atmo_mesh_mi.visible = false # Outer haze shell disabled for crisp satellite clarity
	if _clouds_mat != null:
		_clouds_mat.set_shader_parameter("day_night_enabled", 1.0 if layer_day_night else 0.0)
		_clouds_mat.set_shader_parameter("cloud_opacity", CLOUD_OPACITY_LP if layer_light_pollution else CLOUD_OPACITY_NORMAL)
	if _clouds_mesh_mi != null:
		_clouds_mesh_mi.visible = is_floating and layer_clouds and _has_clouds_tex
	if _site_pins_root != null:
		_site_pins_root.visible = is_floating and layer_observatories
	if _remote_pins_root != null:
		_remote_pins_root.visible = is_floating and layer_remote_observatories
	if _info_card_root != null:
		_info_card_root.visible = is_floating and layer_info_cards
	if _moon_root != null:
		_moon_root.visible = is_floating and layer_moon


func set_unix_time(unix_time: float) -> void:
	_sim_unix_time = unix_time
	# 1. Exact Sun direction in Earth's local geographic frame -> real Day/Night terminator!
	var subsolar := AstroMath.subsolar_latlon(unix_time)
	var sun_local := latlon_to_local(subsolar.x, subsolar.y, 1.0).normalized()
	if _earth_mat != null:
		_earth_mat.set_shader_parameter("sun_dir_local", sun_local)
	if _atmo_mat != null:
		_atmo_mat.set_shader_parameter("sun_dir_local", sun_local)
	if _clouds_mat != null:
		_clouds_mat.set_shader_parameter("sun_dir_local", sun_local)

	# 2. Exact Moon phase solar illumination & phase label matching selected datetime!
	var m_info := AstroMath.moon_phase_info(unix_time)
	var elong_rad := deg_to_rad(float(m_info["elongation_deg"]))
	var sun_dec_rad := deg_to_rad(float(m_info["sun_dec_deg"]))
	var moon_sun_local := Vector3(sin(elong_rad), sin(sun_dec_rad) * 0.24, -cos(elong_rad)).normalized()
	if _moon_mat != null:
		_moon_mat.set_shader_parameter("sun_dir_local", moon_sun_local)
	if _moon_label != null:
		_moon_label.text = "MOON\n%s (%d%%)\nAge %.1fd" % [
			str(m_info["phase_name"]),
			int(m_info["illumination_pct"]),
			float(m_info["age_days"]),
		]

	# 3. Refresh floating Site Info Card astronomical Sun/Moon altitude readout
	if visible and layer_info_cards:
		_refresh_info_card_text()


func set_saved_locations(locs: Array[Dictionary]) -> void:
	_locations = locs
	if _site_pins_root != null:
		_rebuild_site_pins()


func set_active_location(lat_deg: float, lon_deg: float, spin_to_face: bool = false) -> void:
	_active_lat = clampf(lat_deg, -90.0, 90.0)
	_active_lon = clampf(lon_deg, -180.0, 180.0)
	_update_active_pin_transform()
	if _mode == GlobeMode.GROUND:
		_ground_target_q = ground_orientation_for_latlon(_active_lat, _active_lon)
		_ground_gliding_site = true
	elif _mode == GlobeMode.FLOATING:
		if spin_to_face:
			focus_on_latlon(_active_lat, _active_lon, false)
		_show_info_card_for(_active_lat, _active_lon, _find_nearest_saved(_active_lat, _active_lon, 3.0))
		data_fetcher.request_site_weather(_active_lat, _active_lon)


func focus_on_latlon(lat_deg: float, lon_deg: float, instant: bool = false) -> void:
	## Spins the globe so (lat_deg, lon_deg) faces +Z (directly toward the user).
	_target_yaw_deg = AstroMath.wrap_deg_180(-lon_deg)
	_target_pitch_deg = clampf(lat_deg * 0.65, -55.0, 55.0)
	if instant:
		_spin_yaw_deg = _target_yaw_deg
		_spin_pitch_deg = _target_pitch_deg
		_animating_spin = false
		_apply_globe_rotation()
	else:
		_animating_spin = true


func spin_by(delta_yaw_deg: float, delta_pitch_deg: float) -> void:
	_animating_spin = false
	_spin_yaw_deg = AstroMath.wrap_deg_180(_spin_yaw_deg + delta_yaw_deg)
	_spin_pitch_deg = clampf(_spin_pitch_deg + delta_pitch_deg, -75.0, 75.0)
	_apply_globe_rotation()


func world_hit_to_latlon(world_pt: Vector3) -> Vector2:
	var local_pt := _globe_pivot.to_local(world_pt)
	return local_to_latlon(local_pt)


func update_hover(world_hit_pt: Vector3) -> void:
	if not visible or _mode != GlobeMode.FLOATING:
		return
	var ll := world_hit_to_latlon(world_hit_pt)
	var lat := ll.x
	var lon := ll.y
	var surf_dir := latlon_to_local(lat, lon, 1.0).normalized()
	_hover_pin.position = surf_dir * (GLOBE_RADIUS + 0.011)
	_hover_pin.visible = true

	if _clouds_mat != null:
		_clouds_mat.set_shader_parameter("hover_dir_local", surf_dir)
		_clouds_mat.set_shader_parameter("hover_active", 1.0)

	var ns := "N" if lat >= 0.0 else "S"
	var ew := "E" if lon >= 0.0 else "W"
	var nearest := _find_nearest_saved(lat, lon, 4.5)
	var near_txt := ""
	if not nearest.is_empty():
		var tag := "[REMOTE] " if bool(nearest.get("remote_hosting", false)) else ""
		near_txt = "\n" + tag + str(nearest["name"])
		if layer_info_cards and str(nearest.get("id", "")) != str(_last_card_site.get("id", "")):
			_show_info_card_for(float(nearest["lat_deg"]), float(nearest["lon_deg"]), nearest)
	_hover_label.text = "%.2f° %s, %.2f° %s%s" % [absf(lat), ns, absf(lon), ew, near_txt]
	_hover_label.position = surf_dir * (GLOBE_RADIUS + 0.085)
	_hover_label.visible = true


func clear_hover() -> void:
	if _hover_pin != null:
		_hover_pin.visible = false
	if _hover_label != null:
		_hover_label.visible = false
	if _clouds_mat != null:
		_clouds_mat.set_shader_parameter("hover_active", 0.0)


func pick_at_world_point(world_hit_pt: Vector3) -> Dictionary:
	var ll := world_hit_to_latlon(world_hit_pt)
	var lat := snappedf(ll.x, 0.01)
	var lon := snappedf(ll.y, 0.01)
	var nearest := _find_nearest_saved(lat, lon, 3.5)
	if not nearest.is_empty():
		lat = float(nearest["lat_deg"])
		lon = float(nearest["lon_deg"])
	set_active_location(lat, lon, false)
	_show_info_card_for(lat, lon, nearest)
	data_fetcher.request_site_weather(lat, lon)
	location_picked.emit(lat, lon, nearest)
	return { "lat_deg": lat, "lon_deg": lon, "nearest": nearest }


static func latlon_to_local(lat_deg: float, lon_deg: float, r: float) -> Vector3:
	## Exact geographic sphere mapping:
	## +Y = North Pole, +Z = Prime Meridian (0°, 0°), +X = 90°E (East right when facing 0°).
	var lat := deg_to_rad(clampf(lat_deg, -90.0, 90.0))
	var lon := deg_to_rad(lon_deg)
	var c_lat := cos(lat)
	return Vector3(c_lat * sin(lon), sin(lat), c_lat * cos(lon)) * r


static func local_to_latlon(local_pt: Vector3) -> Vector2:
	if local_pt.length_squared() < 1e-12:
		return Vector2.ZERO
	var n := local_pt.normalized()
	var lat_deg := rad_to_deg(asin(clampf(n.y, -1.0, 1.0)))
	var lon_deg := rad_to_deg(atan2(n.x, n.z))
	return Vector2(lat_deg, lon_deg)


func _apply_globe_rotation() -> void:
	if _globe_pivot != null:
		_globe_pivot.quaternion = (Basis(Vector3.RIGHT, deg_to_rad(_spin_pitch_deg)) * Basis(Vector3.UP, deg_to_rad(_spin_yaw_deg))).get_rotation_quaternion().normalized()


func _set_collision_enabled(on: bool) -> void:
	if _hit_body != null:
		_hit_body.collision_layer = 8 if on else 0
	if _hit_shape != null:
		_hit_shape.disabled = not on


static func _build_uv_sphere_mesh(radius: float, seg_lon: int = 72, seg_lat: int = 36) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var stride := seg_lon + 1
	verts.resize((seg_lat + 1) * stride)
	uvs.resize((seg_lat + 1) * stride)

	for iy in range(seg_lat + 1):
		var v := float(iy) / float(seg_lat)
		var lat_deg := (0.5 - v) * 180.0
		for ix in range(seg_lon + 1):
			var u := float(ix) / float(seg_lon)
			var lon_deg := (u - 0.5) * 360.0
			var idx := iy * stride + ix
			verts[idx] = latlon_to_local(lat_deg, lon_deg, radius)
			uvs[idx] = Vector2(u, v)

	for iy in range(seg_lat):
		for ix in range(seg_lon):
			var i00 := iy * stride + ix
			var i10 := i00 + 1
			var i01 := i00 + stride
			var i11 := i01 + 1
			var n00 := verts[i00].normalized()
			var n10 := verts[i10].normalized()
			var n01 := verts[i01].normalized()
			var n11 := verts[i11].normalized()
			st.set_normal(n00); st.set_uv(uvs[i00]); st.add_vertex(verts[i00])
			st.set_normal(n10); st.set_uv(uvs[i10]); st.add_vertex(verts[i10])
			st.set_normal(n11); st.set_uv(uvs[i11]); st.add_vertex(verts[i11])

			st.set_normal(n00); st.set_uv(uvs[i00]); st.add_vertex(verts[i00])
			st.set_normal(n11); st.set_uv(uvs[i11]); st.add_vertex(verts[i11])
			st.set_normal(n01); st.set_uv(uvs[i01]); st.add_vertex(verts[i01])

	return st.commit()


static func _load_tex(res_path: String) -> ImageTexture:
	var gp := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(gp):
		return null
	var img := Image.new()
	if img.load(gp) != OK:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _make_solid_tex(col: Color) -> ImageTexture:
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


func _build_earth_sphere() -> void:
	_earth_mesh_mi = MeshInstance3D.new()
	_earth_mesh_mi.name = "EarthMesh"
	_earth_mesh_mi.layers = 2
	# High-density 128x64 sphere ensures a smooth curved horizon even when expanded to R = 58 m ground!
	_earth_mesh_mi.mesh = _build_uv_sphere_mesh(GLOBE_RADIUS, 128, 64)

	_earth_mat = ShaderMaterial.new()
	_earth_mat.shader = load("res://shaders/earth_pbr.gdshader")
	_earth_mat.render_priority = 8

	var day_t := _load_tex(EARTH_DAY_PATH)
	if day_t == null:
		day_t = _load_tex(EARTH_DAY_FALLBACK_PATH)
	var night_t := _load_tex(EARTH_NIGHT_PATH)
	var mask_t := _load_tex(EARTH_MASK_PATH)
	var rel_t := _load_tex(EARTH_RELIEF_PATH)
	var aur_t := GlobeDataFetcher.build_fallback_aurora_texture(3.5)

	_earth_mat.set_shader_parameter("day_tex", day_t if day_t != null else _make_solid_tex(Color(0.12, 0.28, 0.50)))
	_earth_mat.set_shader_parameter("night_tex", night_t if night_t != null else _make_solid_tex(Color(0.01, 0.02, 0.04)))
	_earth_mat.set_shader_parameter("mask_tex", mask_t if mask_t != null else _make_solid_tex(Color(0.35, 0.35, 0.35)))
	_earth_mat.set_shader_parameter("relief_tex", rel_t if rel_t != null else _make_solid_tex(Color(0.5, 0.5, 0.5)))
	_earth_mat.set_shader_parameter("aurora_tex", aur_t)
	_earth_mat.set_shader_parameter("clouds_tex", _make_solid_tex(Color(0.0, 0.0, 0.0, 0.0)))
	_earth_mat.set_shader_parameter("surface_alpha", 1.0)

	_earth_mesh_mi.material_override = _earth_mat
	_globe_pivot.add_child(_earth_mesh_mi)


func _build_clouds_shell() -> void:
	_clouds_mesh_mi = MeshInstance3D.new()
	_clouds_mesh_mi.name = "EarthCloudsShell"
	_clouds_mesh_mi.layers = 2
	_clouds_mesh_mi.mesh = _build_uv_sphere_mesh(GLOBE_RADIUS * 1.012, 64, 32)

	_clouds_mat = ShaderMaterial.new()
	_clouds_mat.shader = load("res://shaders/earth_clouds.gdshader")
	_clouds_mat.render_priority = 9
	_clouds_mat.set_shader_parameter("clouds_tex", _make_solid_tex(Color(0.0, 0.0, 0.0, 0.0)))
	_clouds_mesh_mi.material_override = _clouds_mat
	_clouds_mesh_mi.visible = false
	_globe_pivot.add_child(_clouds_mesh_mi)


func _build_atmosphere_shell() -> void:
	# Haze atmosphere shell omitted from rendering for now (too opaque over satellite imagery)
	_atmo_mesh_mi = MeshInstance3D.new()
	_atmo_mesh_mi.name = "EarthAtmosphereHalo"
	_atmo_mesh_mi.layers = 2
	_atmo_mesh_mi.mesh = _build_uv_sphere_mesh(GLOBE_RADIUS * 1.045, 64, 32)

	_atmo_mat = ShaderMaterial.new()
	_atmo_mat.shader = load("res://shaders/earth_atmosphere.gdshader")
	_atmo_mat.render_priority = 10
	_atmo_mesh_mi.material_override = _atmo_mat
	_atmo_mesh_mi.visible = false
	_globe_pivot.add_child(_atmo_mesh_mi)


func _build_moon_globe() -> void:
	_moon_root = Node3D.new()
	_moon_root.name = "MoonGlobeAssembly"
	_moon_root.position = MOON_ORBIT_OFFSET
	add_child(_moon_root)

	_moon_mesh_mi = MeshInstance3D.new()
	_moon_mesh_mi.name = "MoonMesh"
	_moon_mesh_mi.layers = 2
	_moon_mesh_mi.mesh = _build_uv_sphere_mesh(MOON_RADIUS, 48, 24)

	_moon_mat = ShaderMaterial.new()
	_moon_mat.shader = load("res://shaders/moon_pbr.gdshader")
	_moon_mat.render_priority = 8
	var alb := _load_tex(MOON_ALBEDO_PATH)
	var bmp := _load_tex(MOON_BUMP_PATH)
	_moon_mat.set_shader_parameter("albedo_tex", alb if alb != null else _make_solid_tex(Color(0.62, 0.62, 0.60)))
	_moon_mat.set_shader_parameter("bump_tex", bmp if bmp != null else _make_solid_tex(Color(0.5, 0.5, 0.5)))
	_moon_mesh_mi.material_override = _moon_mat
	_moon_root.add_child(_moon_mesh_mi)

	_moon_label = Label3D.new()
	_moon_label.name = "MoonPhaseLabel"
	_moon_label.layers = 2
	_moon_label.text = "MOON"
	_moon_label.font_size = 24
	_moon_label.pixel_size = 0.0012
	_moon_label.modulate = Color(0.86, 0.93, 1.0, 0.96)
	_moon_label.outline_size = 6
	_moon_label.outline_modulate = Color(0.02, 0.05, 0.12, 0.95)
	_moon_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_moon_label.render_priority = 14
	_moon_label.outline_render_priority = 13
	_moon_label.position = Vector3(0.0, MOON_RADIUS + 0.065, 0.0)
	_moon_root.add_child(_moon_label)


func _build_info_card_3d() -> void:
	_info_card_root = Node3D.new()
	_info_card_root.name = "SiteInfoCard3D"
	# Floats cleanly below the Moon Globe on the right of Earth (never overlapping Earth's clickable face!)
	_info_card_root.position = Vector3(MOON_ORBIT_OFFSET.x, -0.34, 0.02)
	add_child(_info_card_root)

	_info_card_vp = SubViewport.new()
	_info_card_vp.name = "SiteInfoCardVP"
	_info_card_vp.size = Vector2i(520, 310)
	_info_card_vp.transparent_bg = true
	_info_card_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_info_card_root.add_child(_info_card_vp)

	var card := PanelContainer.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.024, 0.050, 0.098, 0.94)
	sb.border_color = Color(0.36, 0.84, 1.0, 0.92)
	sb.border_width_top = 3
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 5
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(16)
	sb.shadow_color = Color(0.0, 0.05, 0.16, 0.72)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0.0, 5.0)
	card.add_theme_stylebox_override("panel", sb)
	_info_card_vp.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	var hdr := HBoxContainer.new()
	_card_title_lbl = Label.new()
	_card_title_lbl.text = "Observation Site"
	_card_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_title_lbl.clip_text = true
	_card_title_lbl.add_theme_font_size_override("font_size", 19)
	_card_title_lbl.add_theme_color_override("font_color", Color(0.65, 0.94, 1.0))
	hdr.add_child(_card_title_lbl)

	_card_badge_lbl = Label.new()
	_card_badge_lbl.text = "[SITE]"
	_card_badge_lbl.add_theme_font_size_override("font_size", 14)
	_card_badge_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.36))
	hdr.add_child(_card_badge_lbl)
	vb.add_child(hdr)

	vb.add_child(HSeparator.new())

	_card_meta_lbl = Label.new()
	_card_meta_lbl.add_theme_font_size_override("font_size", 15)
	_card_meta_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	vb.add_child(_card_meta_lbl)

	_card_astro_lbl = Label.new()
	_card_astro_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_astro_lbl.add_theme_font_size_override("font_size", 14)
	_card_astro_lbl.add_theme_color_override("font_color", Color(0.50, 0.96, 0.74))
	vb.add_child(_card_astro_lbl)

	_card_weather_lbl = Label.new()
	_card_weather_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_weather_lbl.add_theme_font_size_override("font_size", 14)
	_card_weather_lbl.add_theme_color_override("font_color", Color(0.70, 0.88, 1.0))
	vb.add_child(_card_weather_lbl)

	_card_desc_lbl = Label.new()
	_card_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_desc_lbl.add_theme_font_size_override("font_size", 13)
	_card_desc_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94))
	vb.add_child(_card_desc_lbl)

	_info_card_quad = MeshInstance3D.new()
	_info_card_quad.name = "InfoCardQuad"
	_info_card_quad.layers = 2
	var q := QuadMesh.new()
	q.size = Vector2(0.78, 0.465)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _info_card_vp.get_texture()
	mat.render_priority = 11
	_info_card_quad.mesh = q
	_info_card_quad.material_override = mat
	_info_card_root.add_child(_info_card_quad)


func _show_info_card_for(lat_deg: float, lon_deg: float, site: Dictionary) -> void:
	_last_card_lat = lat_deg
	_last_card_lon = lon_deg
	_last_card_site = site
	_refresh_info_card_text()


func _refresh_info_card_text() -> void:
	if _card_title_lbl == null:
		return
	var lat := _last_card_lat
	var lon := _last_card_lon
	var ns := "N" if lat >= 0.0 else "S"
	var ew := "E" if lon >= 0.0 else "W"
	var has_site := not _last_card_site.is_empty()
	var is_remote := has_site and bool(_last_card_site.get("remote_hosting", false))

	_card_title_lbl.text = str(_last_card_site["name"]) if has_site else ("Custom Point (%.2f°%s, %.2f°%s)" % [absf(lat), ns, absf(lon), ew])
	if is_remote:
		_card_badge_lbl.text = "★ REMOTE HOSTING"
		_card_badge_lbl.add_theme_color_override("font_color", Color(0.95, 0.50, 1.0))
	elif has_site:
		_card_badge_lbl.text = "[%s]" % str(_last_card_site.get("category", "Site")).to_upper()
		_card_badge_lbl.add_theme_color_override("font_color", Color(0.42, 0.94, 1.0))
	else:
		_card_badge_lbl.text = "[CUSTOM]"
		_card_badge_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.36))

	var elev := int(_last_card_site.get("elevation_m", 0)) if has_site else 0
	var bortle := int(_last_card_site.get("bortle", 0)) if has_site else 0
	var clr_n := int(_last_card_site.get("clear_nights", 0)) if has_site else 0
	var meta_parts: Array[String] = ["%.2f°%s, %.2f°%s" % [absf(lat), ns, absf(lon), ew]]
	if elev > 0: meta_parts.append("%d m" % elev)
	if bortle > 0: meta_parts.append("Bortle %d" % bortle)
	if clr_n > 0: meta_parts.append("~%d clear nights/yr" % clr_n)
	_card_meta_lbl.text = "  |  ".join(meta_parts)

	var sun_rd := AstroMath.sun_equatorial_radec(_sim_unix_time)
	var sun_aa := AstroMath.equatorial_to_altaz(sun_rd.x, sun_rd.y, lat, lon, _sim_unix_time)
	var moon_i := AstroMath.moon_phase_info(_sim_unix_time)
	var moon_aa := AstroMath.equatorial_to_altaz(float(moon_i["ra_deg"]), float(moon_i["dec_deg"]), lat, lon, _sim_unix_time)
	_card_astro_lbl.text = "Sun: %+.1f° (%s)  |  Moon: %+.1f° (%s %d%%)" % [
		sun_aa.x,
		AstroMath.darkness_category(sun_aa.x),
		moon_aa.x,
		str(moon_i["phase_name"]),
		int(moon_i["illumination_pct"]),
	]

	if not _last_weather.is_empty():
		_card_weather_lbl.text = "Live Weather: Clouds %d%% (L:%d%% M:%d%% H:%d%%)  |  %.1f°C  |  RH %d%%  |  %.0f km/h" % [
			int(_last_weather.get("cloud_cover", 0)),
			int(_last_weather.get("cloud_low", 0)),
			int(_last_weather.get("cloud_mid", 0)),
			int(_last_weather.get("cloud_high", 0)),
			float(_last_weather.get("temp_c", 0.0)),
			int(_last_weather.get("humidity", 0)),
			float(_last_weather.get("wind_kmh", 0.0)),
		]
	else:
		_card_weather_lbl.text = "Live Weather: fetching Open-Meteo cloud cover..."

	var desc := str(_last_card_site.get("description", "")) if has_site else "Click anywhere on Earth to inspect sky darkness, weather, and set location."
	var rigs := str(_last_card_site.get("telescopes", "")) if has_site else ""
	var web := str(_last_card_site.get("website", "")) if has_site else ""
	if rigs != "":
		desc += "\nRigs: " + rigs
	if web != "":
		desc += "  (" + web + ")"
	_card_desc_lbl.text = desc


func _on_clouds_texture_ready(tex: ImageTexture, status_text: String) -> void:
	_has_clouds_tex = (tex != null)
	_clouds_status = status_text
	if _clouds_mat != null and tex != null:
		_clouds_mat.set_shader_parameter("clouds_tex", tex)
	if _earth_mat != null and tex != null:
		_earth_mat.set_shader_parameter("clouds_tex", tex)
	_apply_layer_uniforms()
	live_data_status_changed.emit(_clouds_status + "  |  " + _aurora_status)


func _on_aurora_texture_ready(tex: ImageTexture, status_text: String) -> void:
	_aurora_status = status_text
	if _earth_mat != null and tex != null:
		_earth_mat.set_shader_parameter("aurora_tex", tex)
	live_data_status_changed.emit(_clouds_status + "  |  " + _aurora_status)


func _on_site_weather_ready(lat_deg: float, lon_deg: float, weather: Dictionary) -> void:
	if absf(lat_deg - _last_card_lat) < 1.5 and absf(lon_deg - _last_card_lon) < 1.5:
		_last_weather = weather
		_refresh_info_card_text()


func _build_graticule() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var r := GLOBE_RADIUS + 0.003
	var col_grid := Color(0.45, 0.80, 1.0, 0.13)
	var col_eq := Color(1.0, 0.85, 0.35, 0.28)
	var col_pm := Color(0.42, 1.0, 0.72, 0.25)

	for lat_i in [-60, -30, 0, 30, 60]:
		var col := col_eq if lat_i == 0 else col_grid
		var segs := 64
		for s in range(segs):
			var lon0 := -180.0 + 360.0 * float(s) / float(segs)
			var lon1 := -180.0 + 360.0 * float(s + 1) / float(segs)
			var p0 := latlon_to_local(float(lat_i), lon0, r)
			var p1 := latlon_to_local(float(lat_i), lon1, r)
			st.set_normal(p0.normalized()); st.set_color(col); st.add_vertex(p0)
			st.set_normal(p1.normalized()); st.set_color(col); st.add_vertex(p1)

	for lon_i in range(-180, 180, 30):
		var col := col_pm if lon_i == 0 else col_grid
		var segs := 36
		for s in range(segs):
			var lat0 := -90.0 + 180.0 * float(s) / float(segs)
			var lat1 := -90.0 + 180.0 * float(s + 1) / float(segs)
			var p0 := latlon_to_local(lat0, float(lon_i), r)
			var p1 := latlon_to_local(lat1, float(lon_i), r)
			st.set_normal(p0.normalized()); st.set_color(col); st.add_vertex(p0)
			st.set_normal(p1.normalized()); st.set_color(col); st.add_vertex(p1)

	_graticule_mi = MeshInstance3D.new()
	_graticule_mi.name = "EarthGraticule"
	_graticule_mi.layers = 2
	_graticule_mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/earth_graticule.gdshader")
	mat.render_priority = 10
	_graticule_mi.material_override = mat
	_globe_pivot.add_child(_graticule_mi)


func _build_pins() -> void:
	_site_pins_root = Node3D.new()
	_site_pins_root.name = "SavedSitePins"
	_globe_pivot.add_child(_site_pins_root)

	_remote_pins_root = Node3D.new()
	_remote_pins_root.name = "RemoteObservatoryPins"
	_globe_pivot.add_child(_remote_pins_root)

	# Glowing metallic PBR crimson/gold beacon pin for active observation location
	_active_pin = Node3D.new()
	_active_pin.name = "ActiveObserverPin"
	var head := MeshInstance3D.new()
	head.layers = 2
	var hs := SphereMesh.new(); hs.radius = 0.015; hs.height = 0.030
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(1.0, 0.24, 0.28, 1.0)
	hmat.emission_enabled = true
	hmat.emission = Color(1.0, 0.26, 0.30)
	hmat.emission_energy_multiplier = 1.6
	hmat.roughness = 0.15
	hmat.render_priority = 11
	head.mesh = hs; head.material_override = hmat
	head.position = Vector3(0.0, 0.036, 0.0)
	_active_pin.add_child(head)

	var stem := MeshInstance3D.new()
	stem.layers = 2
	var cs := CylinderMesh.new(); cs.top_radius = 0.003; cs.bottom_radius = 0.005; cs.height = 0.036
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.95, 0.85, 0.38, 1.0)
	smat.metallic = 0.85
	smat.roughness = 0.22
	smat.render_priority = 11
	stem.mesh = cs; stem.material_override = smat
	stem.position = Vector3(0.0, 0.018, 0.0)
	_active_pin.add_child(stem)
	_globe_pivot.add_child(_active_pin)
	_update_active_pin_transform()

	# Live hover cursor sphere on globe surface
	_hover_pin = MeshInstance3D.new()
	_hover_pin.name = "HoverPin"
	_hover_pin.layers = 2
	var hov_s := SphereMesh.new(); hov_s.radius = 0.011; hov_s.height = 0.022
	var hov_m := StandardMaterial3D.new()
	hov_m.albedo_color = Color(0.32, 1.0, 0.65, 1.0)
	hov_m.emission_enabled = true
	hov_m.emission = Color(0.32, 1.0, 0.65)
	hov_m.emission_energy_multiplier = 1.8
	hov_m.render_priority = 12
	_hover_pin.mesh = hov_s
	_hover_pin.material_override = hov_m
	_hover_pin.visible = false
	_globe_pivot.add_child(_hover_pin)


func _rebuild_site_pins() -> void:
	for ch in _site_pins_root.get_children():
		ch.queue_free()
	for ch in _remote_pins_root.get_children():
		ch.queue_free()

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.0085
	dot_mesh.height = 0.017

	var rem_mesh := SphereMesh.new()
	rem_mesh.radius = 0.0105
	rem_mesh.height = 0.021

	var obs_mat := StandardMaterial3D.new()
	obs_mat.albedo_color = Color(0.35, 0.92, 1.0, 1.0)
	obs_mat.emission_enabled = true; obs_mat.emission = Color(0.30, 0.88, 1.0); obs_mat.emission_energy_multiplier = 1.25
	obs_mat.render_priority = 11

	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.98, 0.84, 0.34, 1.0)
	dark_mat.emission_enabled = true; dark_mat.emission = Color(0.95, 0.80, 0.28); dark_mat.emission_energy_multiplier = 1.15
	dark_mat.render_priority = 11

	var remote_mat := StandardMaterial3D.new()
	remote_mat.albedo_color = Color(0.92, 0.36, 1.0, 1.0)
	remote_mat.emission_enabled = true; remote_mat.emission = Color(0.95, 0.38, 1.0); remote_mat.emission_energy_multiplier = 1.65
	remote_mat.render_priority = 11

	for loc in _locations:
		var is_rem := bool(loc.get("remote_hosting", false)) or str(loc.get("category", "")) == "Remote Observatory"
		var mi := MeshInstance3D.new()
		mi.layers = 2
		mi.mesh = rem_mesh if is_rem else dot_mesh
		mi.material_override = remote_mat if is_rem else (obs_mat if str(loc.get("category", "")) == "Observatory" else dark_mat)
		mi.position = latlon_to_local(float(loc["lat_deg"]), float(loc["lon_deg"]), GLOBE_RADIUS + (0.012 if is_rem else 0.008))
		if is_rem:
			_remote_pins_root.add_child(mi)
		else:
			_site_pins_root.add_child(mi)


func _update_active_pin_transform() -> void:
	if _active_pin == null:
		return
	var pos := latlon_to_local(_active_lat, _active_lon, GLOBE_RADIUS)
	var up_dir := pos.normalized()
	var ref := Vector3.UP if absf(up_dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	var x_ax := ref.cross(up_dir).normalized()
	var z_ax := x_ax.cross(up_dir).normalized()
	_active_pin.transform = Transform3D(Basis(x_ax, up_dir, z_ax), pos)


func _build_collider() -> void:
	_hit_body = StaticBody3D.new()
	_hit_body.name = "EarthGlobeCollider"
	_hit_body.collision_layer = 8
	_hit_body.collision_mask = 0
	_hit_shape = CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = GLOBE_RADIUS
	_hit_shape.shape = s
	_hit_body.add_child(_hit_shape)
	_globe_pivot.add_child(_hit_body)


func _build_labels() -> void:
	_hover_label = Label3D.new()
	_hover_label.name = "HoverCoordLabel"
	_hover_label.layers = 2
	_hover_label.font_size = 24
	_hover_label.pixel_size = 0.0012
	_hover_label.modulate = Color(0.52, 1.0, 0.82, 1.0)
	_hover_label.outline_size = 10
	_hover_label.outline_modulate = Color(0.01, 0.04, 0.10, 0.96)
	_hover_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hover_label.no_depth_test = true
	# Strictly above Earth (8), Clouds (9), Graticule (10), and Pins (11-12) so hover text NEVER renders behind the globe
	_hover_label.render_priority = 16
	_hover_label.outline_render_priority = 15
	_hover_label.offset = Vector2(0.0, 26.0)
	_hover_label.visible = false
	_globe_pivot.add_child(_hover_label)

	_title_label = Label3D.new()
	_title_label.name = "EarthGlobeHeader"
	_title_label.layers = 2
	_title_label.text = "EARTH & MOON — Point & Click Site (Grip/Stick to Spin)"
	_title_label.font_size = 24
	_title_label.pixel_size = 0.00125
	_title_label.modulate = Color(0.65, 0.94, 1.0, 0.96)
	_title_label.outline_size = 8
	_title_label.outline_modulate = Color(0.01, 0.04, 0.10, 0.95)
	_title_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_title_label.render_priority = 14
	_title_label.outline_render_priority = 13
	_title_label.position = Vector3(0.0, GLOBE_RADIUS + 0.085, 0.0)
	add_child(_title_label)


func _find_nearest_saved(lat_deg: float, lon_deg: float, max_sep_deg: float) -> Dictionary:
	var best := {}
	var best_sep := max_sep_deg
	var v_q := latlon_to_local(lat_deg, lon_deg, 1.0)
	for loc in _locations:
		var is_rem := bool(loc.get("remote_hosting", false)) or str(loc.get("category", "")) == "Remote Observatory"
		if is_rem and not layer_remote_observatories:
			continue
		if not is_rem and not layer_observatories:
			continue
		var v_l := latlon_to_local(float(loc["lat_deg"]), float(loc["lon_deg"]), 1.0)
		var sep := rad_to_deg(atan2(v_q.cross(v_l).length(), clampf(v_q.dot(v_l), -1.0, 1.0)))
		if sep < best_sep:
			best_sep = sep
			best = loc
	return best
