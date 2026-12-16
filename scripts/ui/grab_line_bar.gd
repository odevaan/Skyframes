class_name GrabLineBar
extends Control

## Quest-3-style sculpted 3D pill grab line bar (placed above and below the Main UI unit).
## Features swift animated hover/drag glow expansion and palette-synced rim highlight.

signal dragged(delta: Vector2)

var accent_color: Color = Color(0.42, 0.88, 1.0, 1.0)

var _hovered: bool = false
var _dragging: bool = false
var _last_pos: Vector2 = Vector2.ZERO
var _anim_energy: float = 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(180.0, 16.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	set_process(false)


func set_accent_color(col: Color) -> void:
	accent_color = col
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovered = true
		set_process(true)
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = false
		set_process(true)
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_last_pos = mb.global_position
			else:
				_dragging = false
			set_process(true)
			queue_redraw()
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var delta := mm.global_position - _last_pos
		_last_pos = mm.global_position
		dragged.emit(delta)
		accept_event()


func _process(delta: float) -> void:
	var target := 1.0 if _dragging else (0.65 if _hovered else 0.0)
	var k := 1.0 - exp(-18.0 * delta)
	if absf(_anim_energy - target) > 0.005:
		_anim_energy = lerpf(_anim_energy, target, k)
		queue_redraw()
	else:
		_anim_energy = target
		queue_redraw()
		set_process(false)


func _draw() -> void:
	var e := _anim_energy
	var base_w := clampf(size.x * 0.44, 130.0, 340.0)
	var bar_w := base_w + 22.0 * e
	var bar_h := lerpf(5.5, 7.6, e)
	var x0 := (size.x - bar_w) * 0.5
	var y0 := (size.y - bar_h) * 0.5
	var r := bar_h * 0.5

	# Soft outer elevation shadow
	var sh_y := y0 + 2.0
	var sh_c := Color(0.0, 0.02, 0.08, 0.48)
	draw_circle(Vector2(x0 + r, sh_y + r), r + 0.8, sh_c)
	draw_circle(Vector2(x0 + bar_w - r, sh_y + r), r + 0.8, sh_c)
	draw_rect(Rect2(x0 + r, sh_y - 0.5, maxf(1.0, bar_w - bar_h), bar_h + 1.2), sh_c, true)

	# Refined animated outer glow halo
	if e > 0.02:
		var gx := x0 - 4.0
		var gy := y0 - 3.0
		var gw := bar_w + 8.0
		var gh := bar_h + 6.0
		var gr := gh * 0.5
		var glow_c := Color(accent_color.r, accent_color.g, accent_color.b, 0.24 * e)
		draw_circle(Vector2(gx + gr, gy + gr), gr, glow_c)
		draw_circle(Vector2(gx + gw - gr, gy + gr), gr, glow_c)
		draw_rect(Rect2(gx + gr, gy, maxf(1.0, gw - gh), gh), glow_c, true)

	# Sculpted 3D translucent glass pill body
	var base_col := Color(
		lerpf(accent_color.r * 0.85, 0.92, e * 0.35),
		lerpf(accent_color.g * 0.88, 0.97, e * 0.35),
		lerpf(accent_color.b * 0.95, 1.0, e * 0.35),
		lerpf(0.58, 0.98, e)
	)
	draw_circle(Vector2(x0 + r, y0 + r), r, base_col)
	draw_circle(Vector2(x0 + bar_w - r, y0 + r), r, base_col)
	draw_rect(Rect2(x0 + r, y0, maxf(1.0, bar_w - bar_h), bar_h), base_col, true)

	# Crisp top specular highlight ridge for 3D pill volume
	var hi_c := Color(1.0, 1.0, 1.0, lerpf(0.28, 0.62, e))
	draw_line(
		Vector2(x0 + r + 2.0, y0 + 1.2),
		Vector2(x0 + bar_w - r - 2.0, y0 + 1.2),
		hi_c,
		1.2,
		true
	)
