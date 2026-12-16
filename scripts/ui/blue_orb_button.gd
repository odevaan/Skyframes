class_name BlueOrbButton
extends Control

## Floating blue spherical icon button with glossy 3D shading, swift animated hover/active
## halo glow, smooth floating tooltip pill underneath, and drag-to-move detection.

signal orb_clicked(orb_id: String)
signal orb_dragged(delta: Vector2)
signal orb_hover_changed(orb_id: String, hovered: bool)

var orb_id: String = ""
var display_name: String = ""
var glyph: String = "●"
var base_blue: Color = Color(0.11, 0.34, 0.72, 0.95)
var active_blue: Color = Color(0.22, 0.74, 1.0, 1.0)
var rim_accent: Color = Color(0.38, 0.88, 1.0, 1.0)
var is_active: bool = false
var is_hovered: bool = false
var orb_radius: float = 24.0
var show_active_dot: bool = false

var _pressed: bool = false
var _dragging: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_drag_pos: Vector2 = Vector2.ZERO
var _icon_tex: Texture2D = null

# Smooth swift animation states (process sleeps automatically once settled!)
var _anim_hover: float = 0.0
var _anim_active: float = 0.0
var _anim_press: float = 0.0


func _ready() -> void:
	set_process(false)


func setup(p_id: String, p_name: String, p_glyph: String, p_base: Color, p_active: Color, p_radius: float = 24.0) -> void:
	orb_id = p_id
	display_name = p_name
	glyph = p_glyph
	base_blue = p_base
	active_blue = p_active
	orb_radius = p_radius
	_icon_tex = OrbIconRenderer.get_icon_texture(orb_id) if OrbIconRenderer.has_custom_icon(orb_id) else null
	custom_minimum_size = Vector2(maxf(86.0, p_radius * 2.0 + 34.0), p_radius * 2.0 + 30.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	queue_redraw()


func set_active(on: bool) -> void:
	if is_active != on:
		is_active = on
		set_process(true)
		queue_redraw()


func set_display_name(p_name: String) -> void:
	if display_name != p_name:
		display_name = p_name
		queue_redraw()


func set_orb_colors(p_base: Color, p_active: Color, p_rim: Color) -> void:
	base_blue = p_base
	active_blue = p_active
	rim_accent = p_rim
	queue_redraw()


func set_hovered_visual(on: bool) -> void:
	if is_hovered != on:
		is_hovered = on
		orb_hover_changed.emit(orb_id, on)
		set_process(true)
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		if not is_hovered:
			is_hovered = true
			orb_hover_changed.emit(orb_id, true)
			set_process(true)
			queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		if is_hovered:
			is_hovered = false
			orb_hover_changed.emit(orb_id, false)
			set_process(true)
			queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_pressed = true
				_dragging = false
				_press_pos = mb.global_position
				_last_drag_pos = mb.global_position
				set_process(true)
				queue_redraw()
			else:
				if _pressed and not _dragging:
					orb_clicked.emit(orb_id)
				_pressed = false
				_dragging = false
				set_process(true)
				queue_redraw()
			accept_event()
	elif event is InputEventMouseMotion and _pressed:
		var mm := event as InputEventMouseMotion
		if not _dragging and mm.global_position.distance_to(_press_pos) > 8.0:
			_dragging = true
		if _dragging:
			var delta := mm.global_position - _last_drag_pos
			_last_drag_pos = mm.global_position
			orb_dragged.emit(delta)
			accept_event()


func _process(delta: float) -> void:
	var k := 1.0 - exp(-18.0 * delta)
	var th := 1.0 if is_hovered else 0.0
	var ta := 1.0 if is_active else 0.0
	var tp := 1.0 if _pressed else 0.0
	var dirty := false

	if absf(_anim_hover - th) > 0.004:
		_anim_hover = lerpf(_anim_hover, th, k)
		dirty = true
	else:
		_anim_hover = th

	if absf(_anim_active - ta) > 0.004:
		_anim_active = lerpf(_anim_active, ta, k)
		dirty = true
	else:
		_anim_active = ta

	if absf(_anim_press - tp) > 0.004:
		_anim_press = lerpf(_anim_press, tp, k)
		dirty = true
	else:
		_anim_press = tp

	queue_redraw()
	if not dirty:
		set_process(false)


func _draw() -> void:
	var cx := size.x * 0.5
	var cy := orb_radius + 7.0
	var center := Vector2(cx, cy)

	var h := _anim_hover
	var a := _anim_active
	var p := _anim_press
	var scale_f := 1.0 + 0.06 * a + 0.09 * h - 0.05 * p
	var r := orb_radius * scale_f
	var glow_lvl := clampf(maxf(a, h * 0.85), 0.0, 1.0)

	# Multi-ring refined atmospheric glow aura (soft layered halo, zero shader cost)
	if glow_lvl > 0.01:
		var halo_c := rim_accent.lerp(active_blue, a * 0.5)
		draw_circle(center, r + 11.0, Color(halo_c.r, halo_c.g, halo_c.b, 0.07 * glow_lvl))
		draw_circle(center, r + 6.5, Color(halo_c.r, halo_c.g, halo_c.b, 0.16 * glow_lvl))
		draw_arc(center, r + 3.4, 0.0, TAU, 44, Color(halo_c.r, halo_c.g, halo_c.b, 0.88 * glow_lvl), 2.1, true)

	# Layered glossy 3D crystal-glass sphere shading
	var core_c := base_blue.lerp(active_blue.darkened(0.16), a)
	core_c = core_c.lightened(0.16 * h)

	# Soft floating 3D drop shadow
	draw_circle(center + Vector2(0.0, 3.5), r + 1.8, Color(0.0, 0.02, 0.08, 0.62))
	# Deep sphere base
	draw_circle(center, r, core_c.darkened(0.46))
	# Mid-tone offset sphere for realistic 3D curvature
	draw_circle(center + Vector2(-r * 0.10, -r * 0.12), r * 0.88, core_c)
	# Upper-left inner luminance
	draw_circle(center + Vector2(-r * 0.22, -r * 0.24), r * 0.58, core_c.lightened(0.32))
	# Subtle bottom reflected caustic bounce light (sells 3D glass!)
	draw_circle(center + Vector2(r * 0.12, r * 0.42), r * 0.34, Color(rim_accent.r, rim_accent.g, rim_accent.b, 0.20 + 0.16 * a))
	# Crisp specular glass glint
	draw_circle(center + Vector2(-r * 0.30, -r * 0.35), r * 0.23, Color(0.90, 0.98, 1.0, 0.68))
	draw_circle(center + Vector2(-r * 0.36, -r * 0.40), r * 0.09, Color(1.0, 1.0, 1.0, 0.88))
	# Refined Fresnel glass rim
	var rim_c := Color(rim_accent.r * 0.72, rim_accent.g * 0.82, rim_accent.b, 0.72).lerp(
		Color(rim_accent.r, rim_accent.g, rim_accent.b, 0.98),
		glow_lvl
	)
	draw_arc(center, r, 0.0, TAU, 48, rim_c, 1.9, true)

	# Crisp centered custom vector icon (or Unicode glyph fallback for Settings/Catalog/Keys/Exit)
	var font := get_theme_default_font()
	if _icon_tex != null:
		var icon_sz := r * 1.44
		var icon_rect := Rect2(center - Vector2(icon_sz, icon_sz) * 0.5, Vector2(icon_sz, icon_sz))
		draw_texture_rect(_icon_tex, icon_rect, false)
	else:
		var fsize := int(round(r * 0.90))
		var g_sz := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize)
		var g_pos := Vector2(cx - g_sz.x * 0.5, cy + g_sz.y * 0.28)
		draw_string(font, g_pos + Vector2(1.0, 1.6), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.0, 0.04, 0.12, 0.78))
		draw_string(font, g_pos, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.96, 0.99, 1.0, 1.0))

	# Optional subtle active dot (used for utility toggles like Keyboard that have no ribbon)
	if show_active_dot and a > 0.05 and h < 0.5:
		draw_circle(Vector2(cx, cy + r + 8.5), 3.0, Color(rim_accent.r, rim_accent.g, rim_accent.b, 0.92 * a))

	# Sleek floating beveled tooltip pill underneath sphere on hover (snappy & crisp!)
	if (is_hovered or h > 0.04) and display_name != "":
		var pill_alpha := clampf(1.0 if is_hovered and h < 0.08 else pow(clampf(h, 0.0, 1.0), 0.35), 0.0, 1.0)
		var slide_y := (1.0 - pill_alpha) * 3.0
		var lbl_fs := 12
		var t_sz := font.get_string_size(display_name, HORIZONTAL_ALIGNMENT_CENTER, -1, lbl_fs)
		var pill_w := t_sz.x + 14.0
		var pill_h := 20.0
		var pill_rect := Rect2(cx - pill_w * 0.5, cy + r + 5.0 + slide_y, pill_w, pill_h)
		# Soft drop shadow + rich dark glass capsule + luminous top catchlight border
		draw_rect(pill_rect.grow(2.0), Color(0.0, 0.02, 0.08, 0.65 * pill_alpha), true)
		draw_rect(pill_rect, Color(0.020, 0.055, 0.135, 0.97 * pill_alpha), true)
		draw_rect(pill_rect, Color(rim_accent.r, rim_accent.g, rim_accent.b, 0.92 * pill_alpha), false, 1.3)
		draw_line(
			pill_rect.position + Vector2(3.0, 1.0),
			pill_rect.position + Vector2(pill_w - 3.0, 1.0),
			Color(0.90, 0.98, 1.0, 0.45 * pill_alpha),
			1.0
		)
		draw_string(
			font,
			Vector2(cx - t_sz.x * 0.5, pill_rect.position.y + 14.5),
			display_name,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			lbl_fs,
			Color(0.92, 0.98, 1.0, pill_alpha)
		)
