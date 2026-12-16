class_name BlueOrbButton
extends Control

## Floating blue spherical icon button with glossy 3D shading, active halo glow,
## pointer-hover component name text underneath, and drag-to-move detection.

signal orb_clicked(orb_id: String)
signal orb_dragged(delta: Vector2)

var orb_id: String = ""
var display_name: String = ""
var glyph: String = "●"
var base_blue: Color = Color(0.11, 0.34, 0.72, 0.95)
var active_blue: Color = Color(0.22, 0.74, 1.0, 1.0)
var rim_accent: Color = Color(0.38, 0.88, 1.0, 1.0)
var is_active: bool = false
var is_hovered: bool = false
var orb_radius: float = 24.0

var _pressed: bool = false
var _dragging: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_drag_pos: Vector2 = Vector2.ZERO


func setup(p_id: String, p_name: String, p_glyph: String, p_base: Color, p_active: Color, p_radius: float = 24.0) -> void:
	orb_id = p_id
	display_name = p_name
	glyph = p_glyph
	base_blue = p_base
	active_blue = p_active
	orb_radius = p_radius
	custom_minimum_size = Vector2(maxf(86.0, p_radius * 2.0 + 34.0), p_radius * 2.0 + 30.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	queue_redraw()


func set_active(on: bool) -> void:
	if is_active != on:
		is_active = on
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
		queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		is_hovered = true
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		is_hovered = false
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
				queue_redraw()
			else:
				if _pressed and not _dragging:
					orb_clicked.emit(orb_id)
				_pressed = false
				_dragging = false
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


func _draw() -> void:
	var cx := size.x * 0.5
	var cy := orb_radius + 7.0
	var center := Vector2(cx, cy)
	var r := orb_radius * (1.10 if is_hovered else (1.05 if is_active else 1.0))

	# Outer atmospheric halo when active or hovered
	if is_active or is_hovered:
		var halo_c := active_blue if is_active else rim_accent
		draw_circle(center, r + 6.5, Color(halo_c.r, halo_c.g, halo_c.b, 0.22 if is_active else 0.15))
		draw_arc(center, r + 3.5, 0.0, TAU, 40, Color(halo_c.r, halo_c.g, halo_c.b, 0.92), 2.2, true)

	# Layered glossy 3D spherical shading in blue tones
	var core_c := active_blue.darkened(0.18) if is_active else base_blue
	if is_hovered:
		core_c = core_c.lightened(0.18)

	# Soft drop shadow
	draw_circle(center + Vector2(0.0, 2.5), r + 1.0, Color(0.0, 0.02, 0.08, 0.55))
	# Deep sphere base
	draw_circle(center, r, core_c.darkened(0.42))
	# Mid-tone offset sphere for 3D curvature
	draw_circle(center + Vector2(-r * 0.10, -r * 0.12), r * 0.88, core_c)
	# Upper-left inner luminance
	draw_circle(center + Vector2(-r * 0.22, -r * 0.24), r * 0.58, core_c.lightened(0.32))
	# Specular glass glint
	draw_circle(center + Vector2(-r * 0.30, -r * 0.34), r * 0.24, Color(0.86, 0.97, 1.0, 0.62))
	# Subtle Fresnel glass rim
	var rim_c := Color(rim_accent.r, rim_accent.g, rim_accent.b, 0.98) if (is_active or is_hovered) else Color(rim_accent.r * 0.72, rim_accent.g * 0.82, rim_accent.b, 0.72)
	draw_arc(center, r, 0.0, TAU, 44, rim_c, 1.8, true)

	# Crisp centered icon glyph
	var font := get_theme_default_font()
	var fsize := int(round(r * 0.92))
	var g_sz := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize)
	var g_pos := Vector2(cx - g_sz.x * 0.5, cy + g_sz.y * 0.28)
	draw_string(font, g_pos + Vector2(1.0, 1.5), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.0, 0.04, 0.12, 0.75))
	draw_string(font, g_pos, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(0.95, 0.99, 1.0, 1.0))

	# Active indicator dot beneath sphere when open (subtle visual cue even when not hovered)
	if is_active and not is_hovered:
		draw_circle(Vector2(cx, cy + r + 8.5), 3.0, Color(0.45, 0.94, 1.0, 0.95))

	# Show component name text directly UNDER the icon on pointer hover!
	if is_hovered and display_name != "":
		var lbl_fs := 12
		var t_sz := font.get_string_size(display_name, HORIZONTAL_ALIGNMENT_CENTER, -1, lbl_fs)
		var pill_w := t_sz.x + 12.0
		var pill_h := 19.0
		var pill_rect := Rect2(cx - pill_w * 0.5, cy + r + 5.0, pill_w, pill_h)
		draw_rect(pill_rect, Color(0.03, 0.08, 0.18, 0.94), true)
		draw_rect(pill_rect, Color(0.36, 0.88, 1.0, 0.95), false, 1.2)
		draw_string(
			font,
			Vector2(cx - t_sz.x * 0.5, pill_rect.position.y + 14.0),
			display_name,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			lbl_fs,
			Color(0.90, 0.97, 1.0, 1.0)
		)
