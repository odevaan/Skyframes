class_name GlassPanelCard
extends PanelContainer

## Modern 3D-beveled translucent glass window / tab panel.
## Draws lightweight native vector bevels, subtle vertical depth shading,
## top specular catchlight, header gloss band, and refined hover/open rim glow
## with zero expensive blur passes so 90Hz/120Hz VR & Desktop stay silky smooth.

var accent_color: Color = Color(0.32, 0.84, 1.0, 1.0)
var border_tint: Color = Color(0.36, 0.78, 1.0, 0.90)
var panel_bg_color: Color = Color(0.025, 0.052, 0.105, 0.92)
var corner_radius: float = 14.0
var show_header_band: bool = true
var header_band_height: float = 40.0

var _style: StyleBoxFlat
var _hover_glow: float = 0.0
var _target_hover_glow: float = 0.0
var _open_flash: float = 0.0
var _open_tween: Tween = null


func _init() -> void:
	_build_base_style()
	set_process(false)


func _ready() -> void:
	resized.connect(_sync_pivot)
	_sync_pivot()


func _sync_pivot() -> void:
	pivot_offset = Vector2(size.x * 0.5, 0.0)


func _build_base_style() -> void:
	_style = StyleBoxFlat.new()
	_style.bg_color = panel_bg_color
	_style.border_color = border_tint
	# Sculpted 3D glass slab: crisp luminous top rim + substantial dark bottom lip
	_style.border_width_top = 2
	_style.border_width_left = 1
	_style.border_width_right = 2
	_style.border_width_bottom = 5
	var cr := int(round(corner_radius))
	_style.set_corner_radius_all(cr)
	_style.set_content_margin_all(11)
	_style.content_margin_top = 10
	_style.content_margin_bottom = 13
	_style.shadow_color = Color(0.0, 0.03, 0.10, 0.74)
	_style.shadow_size = 16
	_style.shadow_offset = Vector2(0.0, 7.0)
	_style.anti_aliasing = true
	_style.anti_aliasing_size = 1.0
	add_theme_stylebox_override("panel", _style)


func configure_palette(bg: Color, border: Color, accent: Color) -> void:
	panel_bg_color = bg
	border_tint = border
	accent_color = accent
	if _style != null:
		_style.bg_color = bg
		_style.border_color = border
		_style.shadow_color = Color(0.0, 0.02, 0.08, clampf(bg.a * 0.78, 0.45, 0.80))
	queue_redraw()


func set_content_margins(left: float, top: float, right: float, bottom: float) -> void:
	if _style != null:
		_style.content_margin_left = left
		_style.content_margin_top = top
		_style.content_margin_right = right
		_style.content_margin_bottom = bottom


func set_hover_glow(on: bool) -> void:
	var target := 1.0 if on else 0.0
	if not is_equal_approx(_target_hover_glow, target):
		_target_hover_glow = target
		set_process(true)


func play_open_animation() -> void:
	if not is_inside_tree():
		return
	if _open_tween != null and _open_tween.is_valid():
		_open_tween.kill()
	_sync_pivot()
	modulate.a = 0.0
	scale = Vector2(0.965, 0.945)
	_open_flash = 1.0
	set_process(true)

	_open_tween = create_tween()
	_open_tween.set_parallel(true)
	_open_tween.set_trans(Tween.TRANS_CUBIC)
	_open_tween.set_ease(Tween.EASE_OUT)
	_open_tween.tween_property(self, "modulate:a", 1.0, 0.17)
	_open_tween.tween_property(self, "scale", Vector2.ONE, 0.20)
	queue_redraw()


func _process(delta: float) -> void:
	var dirty := false
	var k := 1.0 - exp(-15.0 * delta)
	if absf(_hover_glow - _target_hover_glow) > 0.004:
		_hover_glow = lerpf(_hover_glow, _target_hover_glow, k)
		dirty = true
	else:
		_hover_glow = _target_hover_glow

	if _open_flash > 0.005:
		_open_flash = maxf(0.0, _open_flash - delta * 3.1)
		dirty = true
	else:
		_open_flash = 0.0

	if dirty:
		if _style != null:
			var boost := clampf(_hover_glow * 0.45 + _open_flash * 0.65, 0.0, 1.0)
			_style.border_color = border_tint.lerp(accent_color.lightened(0.28), boost)
		queue_redraw()
	else:
		set_process(false)


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 24.0 or h < 24.0:
		return

	var pad := 3.0
	var cr := minf(corner_radius, minf(w, h) * 0.25)
	var boost := clampf(_hover_glow * 0.55 + _open_flash * 0.85, 0.0, 1.25)

	# 1. Subtle 3D curved-glass depth gradient across card body (top subtle lift -> deeper bottom)
	var top_sheen := Color(accent_color.r, accent_color.g, accent_color.b, 0.055 + 0.045 * boost)
	var mid_clear := Color(accent_color.r, accent_color.g, accent_color.b, 0.0)
	var bot_depth := Color(0.0, 0.01, 0.035, 0.22)
	var mid_y := minf(h * 0.42, 140.0)
	var body_l := pad
	var body_r := w - pad
	var body_t := pad
	var body_b := h - 6.0

	if mid_y > body_t + 4.0:
		draw_polygon(
			PackedVector2Array([
				Vector2(body_l, body_t),
				Vector2(body_r, body_t),
				Vector2(body_r, mid_y),
				Vector2(body_l, mid_y),
			]),
			PackedColorArray([top_sheen, top_sheen, mid_clear, mid_clear])
		)
	if body_b > mid_y + 4.0:
		draw_polygon(
			PackedVector2Array([
				Vector2(body_l, mid_y),
				Vector2(body_r, mid_y),
				Vector2(body_r, body_b),
				Vector2(body_l, body_b),
			]),
			PackedColorArray([mid_clear, mid_clear, bot_depth, bot_depth])
		)

	# 2. Architectural translucent header gloss band for tab columns
	if show_header_band and h > header_band_height + 16.0:
		var hb := minf(header_band_height, h * 0.35)
		var hdr_top := Color(accent_color.r, accent_color.g, accent_color.b, 0.13 + 0.07 * boost)
		var hdr_bot := Color(accent_color.r, accent_color.g, accent_color.b, 0.02 + 0.03 * boost)
		draw_polygon(
			PackedVector2Array([
				Vector2(body_l + 2.0, body_t + 1.0),
				Vector2(body_r - 2.0, body_t + 1.0),
				Vector2(body_r - 2.0, hb),
				Vector2(body_l + 2.0, hb),
			]),
			PackedColorArray([hdr_top, hdr_top, hdr_bot, hdr_bot])
		)
		# Crisp glowing hairline beneath header bar
		var line_c := Color(accent_color.r, accent_color.g, accent_color.b, 0.28 + 0.22 * boost)
		var line_fade := Color(accent_color.r, accent_color.g, accent_color.b, 0.04)
		draw_polygon(
			PackedVector2Array([
				Vector2(body_l + 6.0, hb),
				Vector2(w * 0.5, hb),
				Vector2(w * 0.5, hb + 1.5),
				Vector2(body_l + 6.0, hb + 1.5),
			]),
			PackedColorArray([line_fade, line_c, line_c, line_fade])
		)
		draw_polygon(
			PackedVector2Array([
				Vector2(w * 0.5, hb),
				Vector2(body_r - 6.0, hb),
				Vector2(body_r - 6.0, hb + 1.5),
				Vector2(w * 0.5, hb + 1.5),
			]),
			PackedColorArray([line_c, line_fade, line_fade, line_c])
		)

	# 3. Sculpted 3D top glass bevel specular catchlight (fades gently at corners)
	var spec_l := cr * 0.85
	var spec_r := w - cr * 0.85
	if spec_r > spec_l + 12.0:
		var spec_mid := Color(
			lerpf(accent_color.r, 1.0, 0.58),
			lerpf(accent_color.g, 1.0, 0.58),
			lerpf(accent_color.b, 1.0, 0.58),
			clampf(0.46 + 0.34 * boost, 0.0, 0.92)
		)
		var spec_end := Color(accent_color.r, accent_color.g, accent_color.b, 0.0)
		var spec_y := 2.0
		var spec_h := 2.0
		var mx := w * 0.5
		draw_polygon(
			PackedVector2Array([
				Vector2(spec_l, spec_y),
				Vector2(mx, spec_y),
				Vector2(mx, spec_y + spec_h),
				Vector2(spec_l, spec_y + spec_h),
			]),
			PackedColorArray([spec_end, spec_mid, spec_mid, spec_end])
		)
		draw_polygon(
			PackedVector2Array([
				Vector2(mx, spec_y),
				Vector2(spec_r, spec_y),
				Vector2(spec_r, spec_y + spec_h),
				Vector2(mx, spec_y + spec_h),
			]),
			PackedColorArray([spec_mid, spec_end, spec_end, spec_mid])
		)

		# Refined soft top-edge inner aura glow
		var glow_mid := Color(accent_color.r, accent_color.g, accent_color.b, 0.16 + 0.14 * boost)
		var glow_zero := Color(accent_color.r, accent_color.g, accent_color.b, 0.0)
		var glow_h := 11.0
		draw_polygon(
			PackedVector2Array([
				Vector2(spec_l, spec_y + 1.0),
				Vector2(mx, spec_y + 1.0),
				Vector2(mx, spec_y + glow_h),
				Vector2(spec_l, spec_y + glow_h),
			]),
			PackedColorArray([glow_zero, glow_mid, glow_zero, glow_zero])
		)
		draw_polygon(
			PackedVector2Array([
				Vector2(mx, spec_y + 1.0),
				Vector2(spec_r, spec_y + 1.0),
				Vector2(spec_r, spec_y + glow_h),
				Vector2(mx, spec_y + glow_h),
			]),
			PackedColorArray([glow_mid, glow_zero, glow_zero, glow_zero])
		)

	# 4. Subtle 3D side bevel highlights (left subtle light rim, bottom dark inner bevel lip)
	var left_rim := Color(accent_color.r, accent_color.g, accent_color.b, 0.16 + 0.10 * boost)
	draw_line(Vector2(2.0, cr), Vector2(2.0, h - cr - 3.0), left_rim, 1.0, true)

	var bot_lip_y := h - 5.5
	draw_line(Vector2(cr * 0.7, bot_lip_y), Vector2(w - cr * 0.7, bot_lip_y), Color(0.0, 0.01, 0.04, 0.55), 1.5, true)
	draw_line(Vector2(cr, bot_lip_y + 2.5), Vector2(w - cr, bot_lip_y + 2.5), Color(accent_color.r, accent_color.g, accent_color.b, 0.22 + 0.12 * boost), 1.0, true)
