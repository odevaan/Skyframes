class_name VrUiPanel
extends Node3D

## Spatial Quest-3-style Sticky & Minimizable VR UI Unit.
## Moves as ONE unified 3D assembly containing:
## - Top Quest-3 translucent pill Grab Line
## - Floating horizontal row of glossy 3D blue spherical component icons (hover reveals name underneath)
## - Dynamic multi-column SubViewport glass panels spreading out below the icons (all active visible at once)
## - Bottom Quest-3 translucent pill Grab Line hugging below the open columns (or below the orbs when minimized)

signal orb_clicked(orb_id: String)

@export var panel_size_meters: Vector2 = Vector2(0.72, 1.32)
@export var viewport_resolution: Vector2i = Vector2i(540, 1000)

const MIN_HEIGHT_PX := 260
const MAX_HEIGHT_PX := 2000 # ~100 text rows cap; taller content scrolls via right thumbstick
const MAX_WIDTH_PX := 4200 # Room for enlarged-font columns + 2x-wide square Loupe column
const DOUBLE_CLICK_MS := 500
const DOUBLE_CLICK_MAX_DIST := 32.0

const ORB_RADIUS := 0.050
const UTIL_ORB_RADIUS := 0.036
const ORB_SPACING := 0.142
const PANEL_TOP_Y := -0.118

const ORB_SPECS := [
	{ "id": "planner", "name": "Mosaic Planner", "glyph": "⊞", "base": Color(0.08, 0.28, 0.68, 0.94), "active": Color(0.18, 0.68, 1.0, 0.98), "util": false },
	{ "id": "catalog", "name": "Target Catalog", "glyph": "★", "base": Color(0.11, 0.24, 0.64, 0.94), "active": Color(0.24, 0.72, 1.0, 0.98), "util": false },
	{ "id": "layers", "name": "Sky Layers", "glyph": "▤", "base": Color(0.07, 0.34, 0.68, 0.94), "active": Color(0.20, 0.80, 1.0, 0.98), "util": false },
	{ "id": "astap", "name": "ASTAP Map", "glyph": "◎", "base": Color(0.10, 0.26, 0.60, 0.94), "active": Color(0.26, 0.68, 1.0, 0.98), "util": false },
	{ "id": "horizon", "name": "Horizon & VR", "glyph": "⊕", "base": Color(0.06, 0.32, 0.58, 0.94), "active": Color(0.18, 0.84, 1.0, 0.98), "util": false },
	{ "id": "settings", "name": "Settings", "glyph": "⚙", "base": Color(0.09, 0.28, 0.56, 0.94), "active": Color(0.22, 0.78, 1.0, 0.98), "util": false },
	{ "id": "loupe", "name": "Framing Loupe", "glyph": "⌖", "base": Color(0.06, 0.38, 0.68, 0.94), "active": Color(0.22, 0.90, 1.0, 0.98), "util": false },
	{ "id": "keys", "name": "Keyboard", "glyph": "⌨", "base": Color(0.14, 0.26, 0.44, 0.94), "active": Color(0.28, 0.68, 0.96, 0.98), "util": true },
	{ "id": "exit", "name": "Exit App", "glyph": "✕", "base": Color(0.54, 0.11, 0.17, 0.95), "active": Color(0.86, 0.20, 0.26, 0.98), "util": true },
]

var sub_viewport: SubViewport
var quad_mesh: MeshInstance3D
var _panel_backing_mesh: MeshInstance3D
var _panel_backing_mat: StandardMaterial3D
var hit_body: StaticBody3D
var _hit_col: CollisionShape3D
var _mounted_ctrl: Control = null
var _profile_gate_mode: bool = false
var _profile_gate_has_header: bool = false
var _profile_gate_ctrl: Control = null

var _orb_root: Node3D
var _orbs: Dictionary = {} # id -> { pivot, mesh, mat, ring, hover_lbl, connector, ribbon_mat, ... }
var _hovered_orb_id: String = ""
var _ribbon_shader: Shader

var _grab_top_pivot: Node3D
var _grab_top_mesh: MeshInstance3D
var _grab_top_col: CollisionShape3D
var _grab_bot_pivot: Node3D
var _grab_bot_mesh: MeshInstance3D
var _grab_bot_col: CollisionShape3D
var _grab_mat: StandardMaterial3D
var _grab_hovered: bool = false
var _grab_active: bool = false
var _grab_anim_energy: float = 0.0
var _grab_base_color: Color = Color(0.55, 0.78, 0.96, 0.76)
var _grab_accent_color: Color = Color(0.28, 0.72, 1.0, 1.0)

var _overlay: _VrPointerOverlay
var _last_pos: Vector2 = Vector2.ZERO
var _is_pressed: bool = false
var _pointer_inside: bool = false
var _last_click_time_ms: int = 0
var _last_click_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _panel_visible_open: bool = true
var _was_panel_open: bool = false
var _panel_center_y: float = -0.60
var _vis_panel_size: Vector2 = Vector2(0.72, 1.32)
var _scroll_accum_px: float = 0.0
var _active_component_order: Array[String] = ["planner"]


func _ready() -> void:
	_build_subviewport_and_quad()
	_build_3d_grab_bars()
	_build_3d_blue_orbs()
	_update_layout_geometry()


func _process(delta: float) -> void:
	var k := 1.0 - exp(-18.0 * delta)
	var k_pos := 1.0 - exp(-20.0 * delta)

	# 1. Swift animated resizing of 3D panel quad + beveled physical glass backing chassis
	if _panel_visible_open and quad_mesh != null:
		if _vis_panel_size.distance_to(panel_size_meters) > 0.0015:
			_vis_panel_size = _vis_panel_size.lerp(panel_size_meters, k)
			_apply_visual_panel_geometry()
		elif _vis_panel_size != panel_size_meters:
			_vis_panel_size = panel_size_meters
			_apply_visual_panel_geometry()

	# 2. Smooth grab bar glow transition
	var tgt_grab := 1.0 if _grab_active else (0.58 if _grab_hovered else 0.0)
	if absf(_grab_anim_energy - tgt_grab) > 0.004:
		_grab_anim_energy = lerpf(_grab_anim_energy, tgt_grab, k)
		if _grab_mat != null:
			_grab_mat.albedo_color = _grab_base_color.lerp(Color(0.55, 0.96, 1.0, 0.98), _grab_anim_energy)
			_grab_mat.emission_energy_multiplier = lerpf(0.45, 1.65, _grab_anim_energy)

	# 3. Smooth animated scale, hover/active glow, rotating orbital rings & flowing 3D tab ribbons
	for oid in _orbs.keys():
		var entry: Dictionary = _orbs[oid]
		var piv := entry["pivot"] as Node3D
		var target_sc := float(entry.get("target_scale", 1.0))
		var cur_sc := piv.scale.x
		if absf(cur_sc - target_sc) > 0.002:
			piv.scale = Vector3.ONE * lerpf(cur_sc, target_sc, k)
		var mat := entry["mat"] as ShaderMaterial
		var target_a := 1.0 if bool(entry["is_active"]) else 0.0
		var target_h := 1.0 if (oid == _hovered_orb_id) else 0.0
		var cur_a := float(entry.get("anim_active", 0.0))
		var cur_h := float(entry.get("anim_hover", 0.0))
		if absf(cur_a - target_a) > 0.004:
			cur_a = lerpf(cur_a, target_a, k)
			entry["anim_active"] = cur_a
			mat.set_shader_parameter("is_active", cur_a)
		if absf(cur_h - target_h) > 0.004:
			cur_h = lerpf(cur_h, target_h, k)
			entry["anim_hover"] = cur_h
			mat.set_shader_parameter("is_hovered", cur_h)

		# Smooth animated orbital ring pop & gentle rotation
		var ring := entry["ring"] as MeshInstance3D
		if ring != null:
			var r_tgt := 1.0 if bool(entry["is_active"]) else 0.0
			var r_cur := float(entry.get("ring_anim", 0.0))
			if absf(r_cur - r_tgt) > 0.004:
				r_cur = lerpf(r_cur, r_tgt, k)
				entry["ring_anim"] = r_cur
				ring.scale = Vector3.ONE * maxf(0.05, r_cur)
				ring.visible = r_cur > 0.04
			if ring.visible:
				ring.rotate_z(delta * 0.42)

		# Flowing 3D ribbon unfurl / retract / horizontal glide animation
		var conn := entry["connector"] as MeshInstance3D
		var rmat := entry.get("ribbon_mat", null) as ShaderMaterial
		if conn == null or rmat == null:
			continue
		var rib_on := bool(entry.get("rib_active", false))
		var tgt_ra := 1.0 if rib_on else 0.0
		var tgt_ru := 1.0 if rib_on else 0.0
		var cur_ra := float(entry.get("rib_alpha", 0.0))
		var cur_ru := float(entry.get("rib_unfurl", 0.0))
		var cur_rh := float(entry.get("rib_hover", 0.0))

		if absf(cur_ra - tgt_ra) > 0.004:
			cur_ra = lerpf(cur_ra, tgt_ra, k)
			entry["rib_alpha"] = cur_ra
			rmat.set_shader_parameter("ribbon_alpha", cur_ra)
		elif cur_ra != tgt_ra:
			entry["rib_alpha"] = tgt_ra
			rmat.set_shader_parameter("ribbon_alpha", tgt_ra)

		if absf(cur_ru - tgt_ru) > 0.004:
			cur_ru = lerpf(cur_ru, tgt_ru, k)
			entry["rib_unfurl"] = cur_ru
			rmat.set_shader_parameter("unfurl", cur_ru)
		elif cur_ru != tgt_ru:
			entry["rib_unfurl"] = tgt_ru
			rmat.set_shader_parameter("unfurl", tgt_ru)

		if absf(cur_rh - target_h) > 0.004:
			cur_rh = lerpf(cur_rh, target_h, k)
			entry["rib_hover"] = cur_rh
			rmat.set_shader_parameter("hover_boost", cur_rh)

		var want_vis := (float(entry.get("rib_alpha", 0.0)) > 0.015 and float(entry.get("rib_unfurl", 0.0)) > 0.02 and not _profile_gate_mode)
		conn.visible = want_vis
		if want_vis:
			var rad := float(entry["base_radius"])
			var tgt_tl := piv.position.x - rad * 0.95
			var tgt_tr := piv.position.x + rad * 0.95
			var tgt_bl := float(entry.get("rib_tgt_bl", tgt_tl))
			var tgt_br := float(entry.get("rib_tgt_br", tgt_tr))
			var c_tl := float(entry.get("rib_cur_tl", tgt_tl))
			var c_tr := float(entry.get("rib_cur_tr", tgt_tr))
			var c_bl := float(entry.get("rib_cur_bl", tgt_bl))
			var c_br := float(entry.get("rib_cur_br", tgt_br))
			var moved := (
				absf(c_tl - tgt_tl) > 0.0006
				or absf(c_tr - tgt_tr) > 0.0006
				or absf(c_bl - tgt_bl) > 0.0006
				or absf(c_br - tgt_br) > 0.0006
				or not bool(entry.get("rib_mesh_built", false))
			)
			if moved:
				c_tl = lerpf(c_tl, tgt_tl, k_pos)
				c_tr = lerpf(c_tr, tgt_tr, k_pos)
				c_bl = lerpf(c_bl, tgt_bl, k_pos)
				c_br = lerpf(c_br, tgt_br, k_pos)
				entry["rib_cur_tl"] = c_tl
				entry["rib_cur_tr"] = c_tr
				entry["rib_cur_bl"] = c_bl
				entry["rib_cur_br"] = c_br
				entry["rib_mesh_built"] = true
				conn.mesh = _build_3d_ribbon_mesh(c_tl, c_tr, -rad * 0.12, c_bl, c_br, PANEL_TOP_Y + 0.002)


func _build_subviewport_and_quad() -> void:
	sub_viewport = SubViewport.new()
	sub_viewport.name = "VrUiViewport"
	sub_viewport.size = viewport_resolution
	sub_viewport.transparent_bg = true
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sub_viewport.gui_embed_subwindows = true
	add_child(sub_viewport)

	_overlay = _VrPointerOverlay.new()
	_overlay.name = "VrPointerOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.z_index = 4096
	sub_viewport.add_child(_overlay)

	quad_mesh = MeshInstance3D.new()
	quad_mesh.name = "VrUiQuad"
	quad_mesh.layers = 2 # Layer 2 excluded from FramingLoupe camera
	var q := QuadMesh.new()
	q.size = panel_size_meters
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = sub_viewport.get_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.render_priority = 10
	quad_mesh.mesh = q
	quad_mesh.material_override = mat
	add_child(quad_mesh)

	# Sleek physical 3D beveled smoked-glass backing slab behind the UI quad for true VR depth
	_panel_backing_mesh = MeshInstance3D.new()
	_panel_backing_mesh.name = "VrUiGlassChassis"
	_panel_backing_mesh.layers = 2
	var bq := BoxMesh.new()
	bq.size = Vector3(panel_size_meters.x + 0.016, panel_size_meters.y + 0.016, 0.016)
	_panel_backing_mat = StandardMaterial3D.new()
	_panel_backing_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_panel_backing_mat.albedo_color = Color(0.024, 0.058, 0.13, 0.74)
	_panel_backing_mat.metallic = 0.52
	_panel_backing_mat.roughness = 0.20
	_panel_backing_mat.clearcoat = 0.90
	_panel_backing_mat.clearcoat_roughness = 0.09
	_panel_backing_mat.emission_enabled = true
	_panel_backing_mat.emission = Color(0.18, 0.54, 0.86)
	_panel_backing_mat.emission_energy_multiplier = 0.34
	_panel_backing_mat.render_priority = 8
	_panel_backing_mesh.mesh = bq
	_panel_backing_mesh.material_override = _panel_backing_mat
	add_child(_panel_backing_mesh)

	hit_body = StaticBody3D.new()
	hit_body.name = "VrUiCollider"
	hit_body.collision_layer = 4
	hit_body.collision_mask = 0
	hit_body.set_meta("vr_ui_role", "panel_quad")
	_hit_col = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(panel_size_meters.x, panel_size_meters.y, 0.02)
	_hit_col.shape = box
	hit_body.add_child(_hit_col)
	add_child(hit_body)


func _build_3d_grab_bars() -> void:
	# Tactile PBR frosted anodized glass/aluminum Quest-3 pill grab lines
	_grab_mat = StandardMaterial3D.new()
	_grab_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grab_mat.albedo_color = Color(0.55, 0.78, 0.96, 0.76)
	_grab_mat.metallic = 0.55
	_grab_mat.roughness = 0.22
	_grab_mat.clearcoat = 0.85
	_grab_mat.clearcoat_roughness = 0.12
	_grab_mat.emission_enabled = true
	_grab_mat.emission = Color(0.28, 0.72, 1.0)
	_grab_mat.emission_energy_multiplier = 0.45
	_grab_mat.render_priority = 11

	var top_built := _make_grab_bar_node("GrabBarTop")
	_grab_top_pivot = top_built["pivot"] as Node3D
	_grab_top_mesh = top_built["mesh"] as MeshInstance3D
	_grab_top_col = top_built["col"] as CollisionShape3D
	add_child(_grab_top_pivot)

	var bot_built := _make_grab_bar_node("GrabBarBottom")
	_grab_bot_pivot = bot_built["pivot"] as Node3D
	_grab_bot_mesh = bot_built["mesh"] as MeshInstance3D
	_grab_bot_col = bot_built["col"] as CollisionShape3D
	add_child(_grab_bot_pivot)


func _make_grab_bar_node(node_name: String) -> Dictionary:
	var pivot := Node3D.new()
	pivot.name = node_name

	var mi := MeshInstance3D.new()
	mi.layers = 2
	var cap := CapsuleMesh.new()
	cap.radius = 0.010
	cap.height = 0.62
	cap.radial_segments = 16
	cap.rings = 6
	mi.mesh = cap
	mi.material_override = _grab_mat
	mi.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	pivot.add_child(mi)

	var body := StaticBody3D.new()
	body.name = node_name + "Body"
	body.collision_layer = 4
	body.collision_mask = 0
	body.set_meta("vr_ui_role", "grab_bar")
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(0.68, 0.060, 0.055) # Generous ergonomic VR grab hitbox
	cs.shape = bx
	body.add_child(cs)
	pivot.add_child(body)

	return { "pivot": pivot, "mesh": mi, "col": cs }


func _build_3d_blue_orbs() -> void:
	_orb_root = Node3D.new()
	_orb_root.name = "FloatingSphereIcons"
	add_child(_orb_root)

	var orb_shader: Shader = load("res://shaders/ui_orb.gdshader")
	_ribbon_shader = load("res://shaders/ui_ribbon.gdshader")
	var n_total := ORB_SPECS.size()
	for idx in range(n_total):
		var spec: Dictionary = ORB_SPECS[idx]
		var oid := str(spec["id"])
		var is_util := bool(spec["util"])
		var rad := UTIL_ORB_RADIUS if is_util else ORB_RADIUS

		var pivot := Node3D.new()
		pivot.name = "Orb_" + oid
		_orb_root.add_child(pivot)

		var mi := MeshInstance3D.new()
		mi.layers = 2
		var sm := SphereMesh.new()
		sm.radius = rad
		sm.height = rad * 2.0
		sm.radial_segments = 28
		sm.rings = 16
		var mat := ShaderMaterial.new()
		mat.shader = orb_shader
		mat.set_shader_parameter("base_color", spec["base"])
		mat.set_shader_parameter("active_color", spec["active"])
		mat.set_shader_parameter("rim_color", Color(1.0, 0.52, 0.56, 1.0) if oid == "exit" else Color(0.40, 0.90, 1.0, 1.0))
		mat.set_shader_parameter("is_active", 0.0)
		mat.set_shader_parameter("is_hovered", 0.0)
		mat.render_priority = 11
		mi.mesh = sm
		mi.material_override = mat
		pivot.add_child(mi)

		# Glowing orbital ring shown when the component is active (open)
		var ring := MeshInstance3D.new()
		ring.layers = 2
		var tm := TorusMesh.new()
		tm.inner_radius = rad * 1.18
		tm.outer_radius = rad * 1.32
		tm.rings = 28
		tm.ring_segments = 12
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(0.38, 0.94, 1.0, 0.92)
		rmat.emission_enabled = true
		rmat.emission = Color(0.28, 0.88, 1.0)
		rmat.emission_energy_multiplier = 1.15
		rmat.roughness = 0.15
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.render_priority = 11
		ring.mesh = tm
		ring.material_override = rmat
		ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		ring.visible = false
		pivot.add_child(ring)

		# Crisp custom vector icon quad (or Label3D glyph for Settings/Catalog/Keys/Exit) on front face of 3D sphere
		if OrbIconRenderer.has_custom_icon(oid):
			var icon_tex := OrbIconRenderer.get_icon_texture(oid)
			if icon_tex != null:
				var icon_mi := MeshInstance3D.new()
				icon_mi.name = "IconQuad_" + oid
				icon_mi.layers = 2
				var iq := QuadMesh.new()
				var icon_side := rad * 1.44
				iq.size = Vector2(icon_side, icon_side)
				var imat := StandardMaterial3D.new()
				imat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				imat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				imat.albedo_texture = icon_tex
				imat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				imat.render_priority = 12
				icon_mi.mesh = iq
				icon_mi.material_override = imat
				icon_mi.position = Vector3(0.0, 0.0, rad + 0.006)
				pivot.add_child(icon_mi)
		else:
			var glyph_lbl := Label3D.new()
			glyph_lbl.layers = 2
			glyph_lbl.text = str(spec["glyph"])
			glyph_lbl.font_size = 54 if not is_util else 40
			glyph_lbl.pixel_size = 0.00085
			glyph_lbl.position = Vector3(0.0, 0.0, rad + 0.006)
			glyph_lbl.modulate = Color(0.96, 0.99, 1.0, 1.0)
			glyph_lbl.outline_size = 8
			glyph_lbl.outline_modulate = Color(0.02, 0.06, 0.16, 0.85)
			glyph_lbl.render_priority = 12
			pivot.add_child(glyph_lbl)

		# Component name text shown directly UNDER the spherical icon on pointer hover!
		var hover_lbl := Label3D.new()
		hover_lbl.layers = 2
		hover_lbl.text = str(spec["name"])
		hover_lbl.font_size = 36
		hover_lbl.pixel_size = 0.00082
		hover_lbl.position = Vector3(0.0, -(rad + 0.032), 0.018)
		hover_lbl.modulate = Color(0.86, 0.97, 1.0, 1.0)
		hover_lbl.outline_size = 10
		hover_lbl.outline_modulate = Color(0.02, 0.08, 0.20, 0.95)
		hover_lbl.render_priority = 13
		hover_lbl.visible = false
		pivot.add_child(hover_lbl)

		# Flowing translucent 3D curved light-ribbon connecting sphere width -> top of respective tab
		var conn := MeshInstance3D.new()
		conn.name = "Ribbon_" + oid
		conn.layers = 2
		var rib_mat := ShaderMaterial.new()
		rib_mat.shader = _ribbon_shader
		rib_mat.set_shader_parameter("ribbon_color", spec["active"])
		rib_mat.set_shader_parameter("edge_color", Color(0.56, 0.96, 1.0, 1.0))
		rib_mat.set_shader_parameter("ribbon_alpha", 0.0)
		rib_mat.set_shader_parameter("unfurl", 0.0)
		rib_mat.set_shader_parameter("hover_boost", 0.0)
		rib_mat.render_priority = 9
		conn.material_override = rib_mat
		conn.visible = false
		_orb_root.add_child(conn)

		# Raycast collider for VR laser pointer hover, click-toggle, and grab-to-move
		var body := StaticBody3D.new()
		body.name = "OrbBody_" + oid
		body.collision_layer = 4
		body.collision_mask = 0
		body.set_meta("vr_ui_role", "orb")
		body.set_meta("vr_ui_orb_id", oid)
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = rad * 1.28
		cs.shape = sh
		body.add_child(cs)
		pivot.add_child(body)

		_orbs[oid] = {
			"pivot": pivot,
			"mesh": mi,
			"mat": mat,
			"ring": ring,
			"hover_lbl": hover_lbl,
			"connector": conn,
			"ribbon_mat": rib_mat,
			"base_radius": rad,
			"is_active": false,
			"is_util": is_util,
			"ring_anim": 0.0,
			"rib_active": false,
			"rib_alpha": 0.0,
			"rib_unfurl": 0.0,
			"rib_hover": 0.0,
			"rib_mesh_built": false,
		}
	_reposition_3d_orbs()


func _reposition_3d_orbs() -> void:
	## Dynamically centers all currently visible component orbs + utility orbs symmetrically around x = 0.
	var vis_main: Array[Node3D] = []
	var vis_util: Array[Node3D] = []
	for spec in ORB_SPECS:
		var oid := str(spec["id"])
		if not _orbs.has(oid):
			continue
		var entry: Dictionary = _orbs[oid]
		var piv := entry["pivot"] as Node3D
		if piv == null or not piv.visible:
			continue
		if bool(entry["is_util"]):
			vis_util.append(piv)
		else:
			vis_main.append(piv)

	var xs: Array[float] = []
	var ordered: Array[Node3D] = []
	var cur_x := 0.0
	for i in range(vis_main.size()):
		xs.append(cur_x)
		ordered.append(vis_main[i])
		cur_x += ORB_SPACING
	if vis_util.size() > 0:
		cur_x += ORB_SPACING * 0.25
		for j in range(vis_util.size()):
			xs.append(cur_x)
			ordered.append(vis_util[j])
			cur_x += ORB_SPACING * 0.72

	if ordered.is_empty():
		return
	var mid_x := 0.5 * (xs[0] + xs[xs.size() - 1])
	for k in range(ordered.size()):
		ordered[k].position = Vector3(xs[k] - mid_x, 0.0, 0.0)


func mount_control(ctrl: Control) -> void:
	if ctrl.get_parent() != null:
		ctrl.get_parent().remove_child(ctrl)
	_mounted_ctrl = ctrl
	sub_viewport.add_child(ctrl)
	ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Keep pointer & hover highlight overlay strictly on top of all UI and pop-ups
	sub_viewport.move_child(_overlay, sub_viewport.get_child_count() - 1)


func set_profile_gate_mode(active: bool, gate_ctrl: Control = null, has_top_header: bool = false) -> void:
	## Switches VrUiPanel between normal multi-column cockpit and the full-focus VR User Profile Gate.
	## Preserves full Quest 3 laser raycasting, hover highlight, scrolling, VR keyboard & file browser!
	_profile_gate_mode = active
	_profile_gate_has_header = active and has_top_header
	if active:
		set_hovered_orb("")
		if _orb_root != null:
			_orb_root.visible = false
		for oid in _orbs.keys():
			var entry: Dictionary = _orbs[oid]
			var piv := entry["pivot"] as Node3D
			if piv != null:
				for ch in piv.get_children():
					if ch is StaticBody3D:
						(ch as StaticBody3D).collision_layer = 0
		if _mounted_ctrl != null:
			_mounted_ctrl.visible = false
		if gate_ctrl != null:
			_profile_gate_ctrl = gate_ctrl
			if gate_ctrl.get_parent() != sub_viewport:
				if gate_ctrl.get_parent() != null:
					gate_ctrl.get_parent().remove_child(gate_ctrl)
				sub_viewport.add_child(gate_ctrl)
			gate_ctrl.visible = true
			gate_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			sub_viewport.move_child(_overlay, sub_viewport.get_child_count() - 1)
		_panel_visible_open = true
		viewport_resolution = Vector2i(980, 660)
		panel_size_meters = Vector2(float(viewport_resolution.x) / 760.0, float(viewport_resolution.y) / 760.0)
		if sub_viewport != null:
			sub_viewport.size = viewport_resolution
		if _profile_gate_ctrl != null:
			_profile_gate_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if _overlay != null:
			_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_update_layout_geometry()
	else:
		if _profile_gate_ctrl != null:
			_profile_gate_ctrl.visible = false
			if _profile_gate_ctrl.get_parent() == sub_viewport:
				sub_viewport.remove_child(_profile_gate_ctrl)
		if _orb_root != null:
			_orb_root.visible = true
		for oid in _orbs.keys():
			var entry: Dictionary = _orbs[oid]
			var piv := entry["pivot"] as Node3D
			if piv != null:
				for ch in piv.get_children():
					if ch is StaticBody3D:
						(ch as StaticBody3D).collision_layer = 4 if piv.visible else 0
		if _mounted_ctrl != null:
			_mounted_ctrl.visible = true
			if _mounted_ctrl.has_method("compute_preferred_size_px"):
				set_dynamic_size_px(_mounted_ctrl.call("compute_preferred_size_px") as Vector2i)
			else:
				_update_layout_geometry()
		else:
			_update_layout_geometry()


func set_component_states(states: Dictionary) -> void:
	_active_component_order.clear()
	for spec in ORB_SPECS:
		var oid := str(spec["id"])
		if not _orbs.has(oid):
			continue
		var entry: Dictionary = _orbs[oid]
		var on := bool(states.get(oid, false))
		entry["is_active"] = on
		if on and not bool(entry["is_util"]):
			_active_component_order.append(oid)
		var ring := entry["ring"] as MeshInstance3D
		if ring != null and on:
			ring.visible = true
		_refresh_orb_scale(oid)
	_update_layout_geometry()


func set_hovered_orb(orb_id: String) -> void:
	if _hovered_orb_id == orb_id:
		return
	var prev := _hovered_orb_id
	_hovered_orb_id = orb_id
	if prev != "" and _orbs.has(prev):
		var pe: Dictionary = _orbs[prev]
		(pe["mat"] as ShaderMaterial).set_shader_parameter("is_hovered", 0.0)
		(pe["hover_lbl"] as Label3D).visible = false
		_refresh_orb_scale(prev)
	if orb_id != "" and _orbs.has(orb_id):
		var ne: Dictionary = _orbs[orb_id]
		(ne["mat"] as ShaderMaterial).set_shader_parameter("is_hovered", 1.0)
		(ne["hover_lbl"] as Label3D).visible = true
		_refresh_orb_scale(orb_id)


func set_grab_bar_visual(hovered: bool, grabbed: bool) -> void:
	if _grab_hovered == hovered and _grab_active == grabbed:
		return
	_grab_hovered = hovered
	_grab_active = grabbed


func emit_orb_click(orb_id: String) -> void:
	orb_clicked.emit(orb_id)


func apply_localization() -> void:
	for oid in _orbs.keys():
		var entry: Dictionary = _orbs[oid]
		var lbl := entry["hover_lbl"] as Label3D
		if lbl != null:
			lbl.text = I18n.t("orb." + str(oid))


func apply_theme_palette(palette: Dictionary) -> void:
	var ob: Color = palette.get("orb_base", Color(0.08, 0.30, 0.68, 0.94))
	var oa: Color = palette.get("orb_active", Color(0.20, 0.76, 1.0, 0.98))
	var orim: Color = palette.get("orb_rim", Color(0.38, 0.88, 1.0, 1.0))
	var pbg: Color = palette.get("panel_bg", Color(0.025, 0.052, 0.105, 0.92))
	var pbd: Color = palette.get("panel_border", Color(0.28, 0.72, 0.96, 0.88))
	_grab_accent_color = orim
	_grab_base_color = Color(orim.r * 0.78, orim.g * 0.85, orim.b * 0.96, 0.76)
	if _grab_mat != null:
		_grab_mat.emission = orim
		_grab_mat.albedo_color = _grab_base_color
	if _panel_backing_mat != null:
		_panel_backing_mat.albedo_color = Color(pbg.r, pbg.g, pbg.b, 0.68)
		_panel_backing_mat.emission = pbd * 0.55
	for oid in _orbs.keys():
		if str(oid) == "exit":
			continue
		var entry: Dictionary = _orbs[oid]
		var mat := entry["mat"] as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("base_color", ob)
			mat.set_shader_parameter("active_color", oa)
			mat.set_shader_parameter("rim_color", orim)
		var ring := entry["ring"] as MeshInstance3D
		if ring != null and ring.material_override is StandardMaterial3D:
			var rmat := ring.material_override as StandardMaterial3D
			rmat.albedo_color = Color(orim.r, orim.g, orim.b, 0.92)
			rmat.emission = orim
		var rib_mat := entry.get("ribbon_mat", null) as ShaderMaterial
		if rib_mat != null:
			rib_mat.set_shader_parameter("ribbon_color", oa)
			rib_mat.set_shader_parameter("edge_color", orim.lerp(Color.WHITE, 0.25))


func set_enabled_modules(mods: Dictionary) -> void:
	for oid in _orbs.keys():
		var os := str(oid)
		if os in ["planner", "settings", "keys", "exit"]:
			continue
		var en := bool(mods.get(os, true))
		var entry: Dictionary = _orbs[os]
		var piv := entry["pivot"] as Node3D
		if piv != null:
			piv.visible = en
			for ch in piv.get_children():
				if ch is StaticBody3D:
					(ch as StaticBody3D).collision_layer = 4 if en else 0
		if not en:
			var conn := entry["connector"] as MeshInstance3D
			if conn != null:
				conn.visible = false
	_reposition_3d_orbs()
	_update_layout_geometry()


func _refresh_orb_scale(oid: String) -> void:
	if not _orbs.has(oid):
		return
	var entry: Dictionary = _orbs[oid]
	var on := bool(entry["is_active"])
	var hov := (oid == _hovered_orb_id)
	entry["target_scale"] = 1.16 if hov else (1.10 if on else 1.0)


func set_dynamic_height_px(target_height_px: int) -> void:
	set_dynamic_size_px(Vector2i(viewport_resolution.x, target_height_px))


func set_dynamic_size_px(target_size_px: Vector2i) -> void:
	## Resizes the multi-column glass panel quad dynamically below the floating 3D spheres.
	## When target_size_px.y <= 0 (all columns minimized & no pop-up open), cleanly hides the quad
	## and brings the Bottom Grab Line right under the floating blue spheres.
	if _profile_gate_mode:
		return
	if target_size_px.x <= 0 or target_size_px.y <= 0:
		_panel_visible_open = false
		_update_layout_geometry()
		return

	_panel_visible_open = true
	var w_px := clampi(target_size_px.x, 420, MAX_WIDTH_PX)
	var h_px := clampi(target_size_px.y, MIN_HEIGHT_PX, MAX_HEIGHT_PX)

	# Keep text razor-sharp and comfortably scaled whether 1 column or all columns + 2x Loupe are open
	var px_per_m := 760.0 if w_px <= 1150 else lerpf(760.0, 980.0, clampf(float(w_px - 1150) / 2250.0, 0.0, 1.0))
	viewport_resolution = Vector2i(w_px, h_px)
	panel_size_meters = Vector2(float(w_px) / px_per_m, float(h_px) / px_per_m)

	if sub_viewport != null:
		sub_viewport.size = viewport_resolution
	if _mounted_ctrl != null:
		_mounted_ctrl.size = Vector2(viewport_resolution)
	if _overlay != null:
		_overlay.size = Vector2(viewport_resolution)

	_update_layout_geometry()


func _get_profile_gate_top_y() -> float:
	return -0.05 if _profile_gate_has_header else 0.18


func get_profile_gate_header_anchor_y() -> float:
	## Returns the local Y anchor directly above the VR Profile Gate top grab line for the 3D Beholder header card.
	return _get_profile_gate_top_y() + 0.115


func _apply_visual_panel_geometry() -> void:
	var top_anchor_y := _get_profile_gate_top_y() if _profile_gate_mode else PANEL_TOP_Y
	var vis_center_y := top_anchor_y - _vis_panel_size.y * 0.5
	if quad_mesh != null:
		var q := quad_mesh.mesh as QuadMesh
		if q != null:
			q.size = _vis_panel_size
		quad_mesh.position = Vector3(0.0, vis_center_y, 0.0)
	if _panel_backing_mesh != null:
		var bq := _panel_backing_mesh.mesh as BoxMesh
		if bq != null:
			bq.size = Vector3(_vis_panel_size.x + 0.016, _vis_panel_size.y + 0.016, 0.016)
		_panel_backing_mesh.position = Vector3(0.0, vis_center_y, -0.010)
	if _grab_bot_pivot != null and _panel_visible_open:
		var vis_bot_y := top_anchor_y - _vis_panel_size.y - 0.055
		_grab_bot_pivot.position = Vector3(0.0, vis_bot_y, 0.0)


func _update_layout_geometry() -> void:
	if quad_mesh == null or hit_body == null:
		return

	var opening_now := _panel_visible_open and not _was_panel_open
	_was_panel_open = _panel_visible_open

	quad_mesh.visible = _panel_visible_open
	if _panel_backing_mesh != null:
		_panel_backing_mesh.visible = _panel_visible_open
	if _hit_col != null:
		_hit_col.disabled = not _panel_visible_open

	if _panel_visible_open:
		var top_anchor_y := _get_profile_gate_top_y() if _profile_gate_mode else PANEL_TOP_Y
		_panel_center_y = top_anchor_y - panel_size_meters.y * 0.5
		if _profile_gate_mode:
			_vis_panel_size = panel_size_meters
		elif opening_now:
			_vis_panel_size = Vector2(panel_size_meters.x * 0.94, panel_size_meters.y * 0.88)
		_apply_visual_panel_geometry()
		if _hit_col != null and _hit_col.shape is BoxShape3D:
			(_hit_col.shape as BoxShape3D).size = Vector3(panel_size_meters.x, panel_size_meters.y, 0.02)
		hit_body.position = Vector3(0.0, _panel_center_y, 0.0)

	# Position Top & Bottom Quest-3 Grab Lines above the spheres (or profile slate) and below the active containers
	var bar_len := clampf(maxf(0.58, (panel_size_meters.x if _panel_visible_open else 0.72) * 0.44), 0.54, 1.08)
	var gate_top_y := _get_profile_gate_top_y()
	var top_y := (gate_top_y + 0.055) if _profile_gate_mode else 0.105
	var bot_y := ((gate_top_y if _profile_gate_mode else PANEL_TOP_Y) - panel_size_meters.y - 0.055) if _panel_visible_open else -0.105

	if _grab_top_pivot != null:
		_grab_top_pivot.position = Vector3(0.0, top_y, 0.0)
		(_grab_top_mesh.mesh as CapsuleMesh).height = bar_len
		(_grab_top_col.shape as BoxShape3D).size = Vector3(bar_len + 0.08, 0.062, 0.055)
	if _grab_bot_pivot != null:
		if not _panel_visible_open or _profile_gate_mode:
			_grab_bot_pivot.position = Vector3(0.0, bot_y, 0.0)
		(_grab_bot_mesh.mesh as CapsuleMesh).height = bar_len
		(_grab_bot_col.shape as BoxShape3D).size = Vector3(bar_len + 0.08, 0.062, 0.055)

	# Update flowing 3D ribbon targets connecting each active sphere's full width -> top of its open column
	if _profile_gate_mode:
		for oid in _orbs.keys():
			var entry: Dictionary = _orbs[oid]
			entry["rib_active"] = false
			entry["rib_alpha"] = 0.0
			entry["rib_unfurl"] = 0.0
			var conn := entry["connector"] as MeshInstance3D
			if conn != null:
				conn.visible = false
		return

	var total_weight := 0.0
	for cid in _active_component_order:
		total_weight += 2.0 if cid == "loupe" else 1.0
	var accum_w := 0.0
	var col_span: Dictionary = {} # cid -> Vector2(left_x, right_x)
	for cid in _active_component_order:
		var cw := 2.0 if cid == "loupe" else 1.0
		var f0 := (accum_w / maxf(1.0, total_weight)) - 0.5
		var f1 := ((accum_w + cw) / maxf(1.0, total_weight)) - 0.5
		var col_w_m := (f1 - f0) * panel_size_meters.x
		var inset_m := clampf(col_w_m * 0.07, 0.018, 0.042)
		col_span[cid] = Vector2(f0 * panel_size_meters.x + inset_m, f1 * panel_size_meters.x - inset_m)
		accum_w += cw

	for oid in _orbs.keys():
		var entry: Dictionary = _orbs[oid]
		var conn := entry["connector"] as MeshInstance3D
		if conn == null:
			continue
		var is_open := _panel_visible_open and col_span.has(oid)
		var was_open := bool(entry.get("rib_active", false))
		entry["rib_active"] = is_open
		if not is_open:
			continue
		var piv := entry["pivot"] as Node3D
		var rad := float(entry["base_radius"])
		var sp: Vector2 = col_span[oid]
		var tl := piv.position.x - rad * 0.95
		var tr := piv.position.x + rad * 0.95
		entry["rib_tgt_bl"] = sp.x
		entry["rib_tgt_br"] = sp.y
		if not was_open or float(entry.get("rib_alpha", 0.0)) < 0.05:
			entry["rib_cur_tl"] = tl
			entry["rib_cur_tr"] = tr
			entry["rib_cur_bl"] = sp.x
			entry["rib_cur_br"] = sp.y
			entry["rib_unfurl"] = maxf(float(entry.get("rib_unfurl", 0.0)), 0.18)
			entry["rib_alpha"] = maxf(float(entry.get("rib_alpha", 0.0)), 0.35)
			entry["rib_mesh_built"] = true
			conn.mesh = _build_3d_ribbon_mesh(tl, tr, -rad * 0.12, sp.x, sp.y, PANEL_TOP_Y + 0.002)
			var rmat := entry.get("ribbon_mat", null) as ShaderMaterial
			if rmat != null:
				rmat.set_shader_parameter("ribbon_alpha", float(entry["rib_alpha"]))
				rmat.set_shader_parameter("unfurl", float(entry["rib_unfurl"]))
			conn.visible = true


static func _build_3d_ribbon_mesh(
	top_l: float,
	top_r: float,
	top_y: float,
	bot_l: float,
	bot_r: float,
	bot_y: float
) -> ArrayMesh:
	## Builds a sleek 16-segment curved 3D cubic Bezier ribbon connecting the sphere's width
	## gracefully downward (with subtle 3D Z curvature) into the top edge of its tab column.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var dy := top_y - bot_y
	var p0_l := Vector3(top_l, top_y, -0.008)
	var p3_l := Vector3(bot_l, bot_y, -0.001)
	var p1_l := Vector3(top_l, top_y - dy * 0.58, -0.014)
	var p2_l := Vector3(bot_l, bot_y + dy * 0.44, -0.008)

	var p0_r := Vector3(top_r, top_y, -0.008)
	var p3_r := Vector3(bot_r, bot_y, -0.001)
	var p1_r := Vector3(top_r, top_y - dy * 0.58, -0.014)
	var p2_r := Vector3(bot_r, bot_y + dy * 0.44, -0.008)

	var steps := 16
	var prev_l := p0_l
	var prev_r := p0_r
	var prev_v := 0.0
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var it := 1.0 - t
		var cur_l := (
			p0_l * (it * it * it)
			+ p1_l * (3.0 * it * it * t)
			+ p2_l * (3.0 * it * t * t)
			+ p3_l * (t * t * t)
		)
		var cur_r := (
			p0_r * (it * it * it)
			+ p1_r * (3.0 * it * it * t)
			+ p2_r * (3.0 * it * t * t)
			+ p3_r * (t * t * t)
		)
		st.set_uv(Vector2(0.0, prev_v)); st.add_vertex(prev_l)
		st.set_uv(Vector2(1.0, prev_v)); st.add_vertex(prev_r)
		st.set_uv(Vector2(1.0, t)); st.add_vertex(cur_r)

		st.set_uv(Vector2(0.0, prev_v)); st.add_vertex(prev_l)
		st.set_uv(Vector2(1.0, t)); st.add_vertex(cur_r)
		st.set_uv(Vector2(0.0, t)); st.add_vertex(cur_l)

		prev_l = cur_l
		prev_r = cur_r
		prev_v = t

	return st.commit()


func world_point_to_viewport_pos(world_pt: Vector3) -> Vector2:
	var local_pt := to_local(world_pt)
	var u := (local_pt.x / maxf(0.01, panel_size_meters.x)) + 0.5
	var v := 0.5 - ((local_pt.y - _panel_center_y) / maxf(0.01, panel_size_meters.y))
	return Vector2(
		clampf(u * float(viewport_resolution.x), 0.0, float(viewport_resolution.x - 1)),
		clampf(v * float(viewport_resolution.y), 0.0, float(viewport_resolution.y - 1))
	)


func send_pointer_move(world_pt: Vector3) -> void:
	if not _panel_visible_open:
		return
	var vp_pos := world_point_to_viewport_pos(world_pt)
	_pointer_inside = true
	var ev := InputEventMouseMotion.new()
	ev.position = vp_pos
	ev.global_position = vp_pos
	ev.relative = vp_pos - _last_pos
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if _is_pressed else 0
	_last_pos = vp_pos
	sub_viewport.push_input(ev)
	_update_overlay_state(vp_pos)


func send_pointer_exit() -> void:
	set_hovered_orb("")
	set_grab_bar_visual(false, _grab_active)
	if not _pointer_inside:
		return
	_pointer_inside = false
	_overlay.update_pointer(false, Vector2.ZERO, false, Rect2(), false)


func send_pointer_button(world_pt: Vector3, pressed: bool) -> void:
	if not _panel_visible_open:
		return
	var vp_pos := world_point_to_viewport_pos(world_pt)
	_pointer_inside = true
	_is_pressed = pressed
	_last_pos = vp_pos

	var is_double := false
	if pressed:
		var now := Time.get_ticks_msec()
		if (now - _last_click_time_ms) <= DOUBLE_CLICK_MS and vp_pos.distance_to(_last_click_pos) <= DOUBLE_CLICK_MAX_DIST:
			is_double = true
			_last_click_time_ms = 0
		else:
			_last_click_time_ms = now
			_last_click_pos = vp_pos

	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.double_click = is_double
	ev.position = vp_pos
	ev.global_position = vp_pos
	sub_viewport.push_input(ev)
	_update_overlay_state(vp_pos)


func send_pointer_scroll(world_pt: Vector3, scroll_px_up: float) -> void:
	## Smoothly scrolls whichever ScrollContainer, ItemList, or TextEdit is under the VR pointer
	## (including per-column scrolling when multiple columns are open!), reliable at 90Hz/120Hz.
	if not _panel_visible_open or absf(scroll_px_up) < 0.001:
		return
	_scroll_accum_px += scroll_px_up
	var step_px := int(_scroll_accum_px)
	if step_px == 0:
		return
	_scroll_accum_px -= float(step_px)

	var target: Control = null
	var hov := sub_viewport.gui_get_hovered_control()
	if hov != null and hov != _overlay and hov.is_visible_in_tree():
		target = _find_scrollable_ancestor(hov)

	if target == null and _mounted_ctrl != null and _mounted_ctrl.has_method("get_active_scroll_target"):
		target = _mounted_ctrl.call("get_active_scroll_target") as Control

	if target != null and _apply_direct_scroll(target, -step_px):
		return

	var vp_pos := world_point_to_viewport_pos(world_pt)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP if step_px > 0 else MOUSE_BUTTON_WHEEL_DOWN
	ev.pressed = true
	ev.factor = maxf(0.5, absf(float(step_px)) / 24.0)
	ev.position = vp_pos
	ev.global_position = vp_pos
	sub_viewport.push_input(ev)
	var ev_rel := ev.duplicate()
	ev_rel.pressed = false
	sub_viewport.push_input(ev_rel)


static func _find_scrollable_ancestor(c: Control) -> Control:
	var cur: Node = c
	while cur != null and cur is Control:
		if cur is ScrollContainer:
			var sc := cur as ScrollContainer
			var vb := sc.get_v_scroll_bar()
			if vb != null and vb.max_value > vb.page + 1.0:
				return sc
		elif cur is ItemList:
			var il := cur as ItemList
			var vb := il.get_v_scroll_bar()
			if vb != null and vb.max_value > vb.page + 1.0:
				return il
		elif cur is TextEdit:
			return cur as Control
		cur = cur.get_parent()
	return null


static func _apply_direct_scroll(target: Control, delta_down_px: int) -> bool:
	if target is ScrollContainer:
		var sc := target as ScrollContainer
		var vb := sc.get_v_scroll_bar()
		var max_scroll := int(maxf(0.0, vb.max_value - vb.page)) if vb != null else 100000
		if max_scroll <= 0:
			return false
		sc.scroll_vertical = clampi(sc.scroll_vertical + delta_down_px, 0, max_scroll)
		return true
	elif target is ItemList:
		var il := target as ItemList
		var vb := il.get_v_scroll_bar()
		if vb == null or vb.max_value <= vb.page + 1.0:
			return false
		vb.value = clampf(vb.value + float(delta_down_px), 0.0, maxf(0.0, vb.max_value - vb.page))
		return true
	elif target is TextEdit:
		var te := target as TextEdit
		te.scroll_vertical = maxf(0.0, te.scroll_vertical + float(delta_down_px) / 18.0)
		return true
	return false


func _update_overlay_state(vp_pos: Vector2) -> void:
	var hov := sub_viewport.gui_get_hovered_control()
	var highlight_rect := Rect2()
	var is_input_field := false
	if hov != null and hov != _overlay and hov.is_visible_in_tree():
		var target := _resolve_interactive_control(hov)
		if target != null:
			highlight_rect = target.get_global_rect()
			is_input_field = (target is LineEdit) or (target is SpinBox) or (target is TextEdit)
	_overlay.update_pointer(true, vp_pos, _is_pressed, highlight_rect, is_input_field)


static func _resolve_interactive_control(c: Control) -> Control:
	var cur: Node = c
	while cur != null and cur is Control:
		if cur is SpinBox:
			return cur as Control
		if cur is LineEdit:
			if cur.get_parent() is SpinBox:
				return cur.get_parent() as Control
			return cur as Control
		if cur is BaseButton or cur is Slider or cur is TabBar or cur is ItemList or cur is Tree or cur is TextEdit:
			return cur as Control
		cur = cur.get_parent()
	return null


class _VrPointerOverlay extends Control:
	var _active: bool = false
	var _pos: Vector2 = Vector2.ZERO
	var _pressed: bool = false
	var _hover_rect: Rect2 = Rect2()
	var _is_input: bool = false

	func update_pointer(active: bool, pos: Vector2, pressed: bool, hover_rect: Rect2, is_input: bool) -> void:
		_active = active
		_pos = pos
		_pressed = pressed
		_hover_rect = hover_rect
		_is_input = is_input
		queue_redraw()

	func _draw() -> void:
		if not _active:
			return
		if _hover_rect.size.x > 4.0 and _hover_rect.size.y > 4.0:
			var r := _hover_rect.grow(2.0)
			var fill_c := Color(1.0, 0.82, 0.25, 0.20) if _is_input else Color(0.28, 0.88, 1.0, 0.14)
			var border_c := Color(1.0, 0.86, 0.30, 1.0) if _is_input else Color(0.38, 0.96, 1.0, 0.98)
			draw_rect(r, fill_c, true)
			draw_rect(r, border_c, false, 3.0)

		var ring_col := Color(0.35, 1.0, 0.55, 1.0) if _pressed else Color(0.38, 0.96, 1.0, 0.98)
		var ring_r := 7.0 if _pressed else 10.0
		draw_circle(_pos, ring_r + 3.0, Color(0.0, 0.0, 0.0, 0.45))
		draw_arc(_pos, ring_r, 0.0, TAU, 24, ring_col, 2.5, true)
		draw_circle(_pos, 3.5, Color(1.0, 1.0, 1.0, 1.0))
