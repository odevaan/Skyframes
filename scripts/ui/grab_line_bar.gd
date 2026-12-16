class_name GrabLineBar
extends Control

## Quest-3-style rounded pill grab line bar (placed above and below the Main UI unit).
## Dragging either bar smoothly moves the icons and all open containers below them as one unit.

signal dragged(delta: Vector2)

var _hovered: bool = false
var _dragging: bool = false
var _last_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	custom_minimum_size = Vector2(180.0, 16.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_DRAG


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovered = true
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = false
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
			queue_redraw()
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var delta := mm.global_position - _last_pos
		_last_pos = mm.global_position
		dragged.emit(delta)
		accept_event()


func _draw() -> void:
	var bar_w := clampf(size.x * 0.44, 130.0, 340.0)
	var bar_h := 7.0 if (_hovered or _dragging) else 5.5
	var x0 := (size.x - bar_w) * 0.5
	var y0 := (size.y - bar_h) * 0.5
	var r := bar_h * 0.5

	var col := Color(0.55, 0.92, 1.0, 0.98) if _dragging else (
		Color(0.45, 0.85, 1.0, 0.90) if _hovered else Color(0.55, 0.78, 0.96, 0.58)
	)
	if _hovered or _dragging:
		# Subtle Quest-3 outer glow halo
		var glow := Color(0.35, 0.86, 1.0, 0.24)
		draw_rect(Rect2(x0 - 2.0, y0 - 2.0, bar_w + 4.0, bar_h + 4.0), glow, true)

	# Pill capsule shape: rounded left & right endcaps + center bar
	draw_circle(Vector2(x0 + r, y0 + r), r, col)
	draw_circle(Vector2(x0 + bar_w - r, y0 + r), r, col)
	draw_rect(Rect2(x0 + r, y0, maxf(1.0, bar_w - bar_h), bar_h), col, true)
