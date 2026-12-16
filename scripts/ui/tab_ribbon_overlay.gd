class_name TabRibbonOverlay
extends Control

## Draws sleek, flowing ribbon-like translucent light conduits connecting the full width
## of each active BlueOrbButton sphere seamlessly down into the top edge of its respective
## open tab column, with swift animated unfurl/retract/glide transitions and zero idle overhead.

const CURVE_STEPS := 18

var accent_color: Color = Color(0.24, 0.82, 1.0, 1.0)
var rim_color: Color = Color(0.48, 0.94, 1.0, 1.0)

var _orb_buttons: Dictionary = {} # cid -> BlueOrbButton
var _component_cards: Dictionary = {} # cid -> Control
var _active_map: Dictionary = {} # cid -> bool
var _hovered_id: String = ""

# Per-tab animated ribbon geometry state
# cid -> { top_l, top_r, top_y, bot_l, bot_r, bot_y, alpha, unfurl, hover, initialized }
var _ribbons: Dictionary = {}

# Brief fading collapse silhouettes when a tab closes (keeps card.visible=false immediate while animating!)
var _closing_ghosts: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(false)


func bind_targets(orbs: Dictionary, cards: Dictionary) -> void:
	_orb_buttons = orbs
	_component_cards = cards


func set_palette(accent: Color, rim: Color) -> void:
	accent_color = accent
	rim_color = rim
	queue_redraw()


func set_hovered_tab(tab_id: String) -> void:
	if _hovered_id != tab_id:
		_hovered_id = tab_id
		set_process(true)


func notify_tab_closed(cid: String, last_global_rect: Rect2) -> void:
	if last_global_rect.size.x > 24.0 and last_global_rect.size.y > 24.0:
		var local_pos := last_global_rect.position - global_position
		_closing_ghosts.append({
			"rect": Rect2(local_pos, last_global_rect.size),
			"t": 0.0,
			"dur": 0.16,
		})
	set_process(true)


func sync_active_states(active_states: Dictionary) -> void:
	_active_map = active_states.duplicate()
	for cid in _active_map.keys():
		if not _ribbons.has(cid):
			_ribbons[cid] = {
				"top_l": 0.0, "top_r": 0.0, "top_y": 0.0,
				"bot_l": 0.0, "bot_r": 0.0, "bot_y": 0.0,
				"alpha": 0.0, "unfurl": 0.0, "hover": 0.0,
				"initialized": false,
			}
	set_process(true)
	queue_redraw()


func wake_animation() -> void:
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	var any_moving := false
	var k_pos := 1.0 - exp(-20.0 * delta)
	var k_anim := 1.0 - exp(-16.0 * delta)
	var my_gp := global_position

	for cid in _ribbons.keys():
		var st: Dictionary = _ribbons[cid]
		var is_on := bool(_active_map.get(cid, false))
		var orb := _orb_buttons.get(cid, null) as BlueOrbButton
		var card := _component_cards.get(cid, null) as Control

		var has_orb := (orb != null and orb.is_visible_in_tree())
		var has_card := (card != null and card.is_visible_in_tree() and card.size.x > 20.0)

		var target_alpha := 1.0 if (is_on and has_orb and has_card) else 0.0
		var target_unfurl := 1.0 if (is_on and has_orb and has_card) else 0.0
		var target_hover := 1.0 if (_hovered_id == str(cid) and is_on) else 0.0

		if has_orb:
			var orb_local := orb.global_position - my_gp
			var cx := orb_local.x + orb.size.x * 0.5
			var r := orb.orb_radius * 0.95
			# Emerge seamlessly from behind the sphere's full horizontal diameter
			var ty := orb_local.y + orb.orb_radius + 7.0 + orb.orb_radius * 0.10
			var tl := cx - r
			var tr := cx + r
			if not bool(st["initialized"]):
				st["top_l"] = tl
				st["top_r"] = tr
				st["top_y"] = ty
			else:
				if absf(float(st["top_l"]) - tl) > 0.35 or absf(float(st["top_r"]) - tr) > 0.35 or absf(float(st["top_y"]) - ty) > 0.35:
					any_moving = true
				st["top_l"] = lerpf(float(st["top_l"]), tl, k_pos)
				st["top_r"] = lerpf(float(st["top_r"]), tr, k_pos)
				st["top_y"] = lerpf(float(st["top_y"]), ty, k_pos)

		if has_card:
			var card_local := card.global_position - my_gp
			var inset := clampf(card.size.x * 0.06, 14.0, 26.0)
			var bl := card_local.x + inset
			var br := card_local.x + card.size.x - inset
			var by := card_local.y + 3.0
			if not bool(st["initialized"]) or float(st["alpha"]) < 0.03:
				st["bot_l"] = bl
				st["bot_r"] = br
				st["bot_y"] = by
				st["initialized"] = true
			else:
				if absf(float(st["bot_l"]) - bl) > 0.45 or absf(float(st["bot_r"]) - br) > 0.45 or absf(float(st["bot_y"]) - by) > 0.45:
					any_moving = true
				st["bot_l"] = lerpf(float(st["bot_l"]), bl, k_pos)
				st["bot_r"] = lerpf(float(st["bot_r"]), br, k_pos)
				st["bot_y"] = lerpf(float(st["bot_y"]), by, k_pos)

		var cur_a := float(st["alpha"])
		var cur_u := float(st["unfurl"])
		var cur_h := float(st["hover"])

		if absf(cur_a - target_alpha) > 0.005:
			st["alpha"] = lerpf(cur_a, target_alpha, k_anim)
			any_moving = true
		else:
			st["alpha"] = target_alpha

		if absf(cur_u - target_unfurl) > 0.005:
			st["unfurl"] = lerpf(cur_u, target_unfurl, k_anim)
			any_moving = true
		else:
			st["unfurl"] = target_unfurl

		if absf(cur_h - target_hover) > 0.005:
			st["hover"] = lerpf(cur_h, target_hover, k_anim)
			any_moving = true
		else:
			st["hover"] = target_hover

	# Step transient closing glass collapse ghosts
	for i in range(_closing_ghosts.size() - 1, -1, -1):
		var g: Dictionary = _closing_ghosts[i]
		g["t"] = float(g["t"]) + delta
		if float(g["t"]) >= float(g["dur"]):
			_closing_ghosts.remove_at(i)
		else:
			any_moving = true

	queue_redraw()
	if not any_moving:
		set_process(false)


func _draw() -> void:
	# 1. Draw brief fading collapse silhouettes for freshly minimized tabs
	for g in _closing_ghosts:
		var u := clampf(float(g["t"]) / maxf(0.01, float(g["dur"])), 0.0, 1.0)
		var e := 1.0 - pow(1.0 - u, 3.0)
		var r: Rect2 = g["rect"]
		var scale_y := lerpf(1.0, 0.18, e)
		var scale_x := lerpf(1.0, 0.88, e)
		var new_w := r.size.x * scale_x
		var new_h := r.size.y * scale_y
		var gr := Rect2(r.position.x + (r.size.x - new_w) * 0.5, r.position.y, new_w, new_h)
		var alpha := (1.0 - e) * 0.24
		draw_rect(gr, Color(accent_color.r, accent_color.g, accent_color.b, alpha * 0.55), true)
		draw_rect(gr, Color(rim_color.r, rim_color.g, rim_color.b, alpha * 1.4), false, 1.5)

	# 2. Draw flowing silk-light ribbons connecting each active sphere width -> top of its tab
	for cid in _ribbons.keys():
		var st: Dictionary = _ribbons[cid]
		var alpha := float(st["alpha"])
		var unfurl := float(st["unfurl"])
		if alpha <= 0.01 or unfurl <= 0.02 or not bool(st["initialized"]):
			continue
		_draw_flowing_ribbon(
			float(st["top_l"]),
			float(st["top_r"]),
			float(st["top_y"]),
			float(st["bot_l"]),
			float(st["bot_r"]),
			float(st["bot_y"]),
			alpha,
			unfurl,
			float(st["hover"])
		)


static func _cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var it := 1.0 - t
	return (
		p0 * (it * it * it)
		+ p1 * (3.0 * it * it * t)
		+ p2 * (3.0 * it * t * t)
		+ p3 * (t * t * t)
	)


func _draw_flowing_ribbon(
	top_l: float,
	top_r: float,
	top_y: float,
	bot_l: float,
	bot_r: float,
	bot_y: float,
	alpha: float,
	unfurl: float,
	hover: float
) -> void:
	var dy := bot_y - top_y
	if dy < 6.0:
		return

	var p0_l := Vector2(top_l, top_y)
	var p3_l := Vector2(bot_l, bot_y)
	var p1_l := Vector2(top_l, top_y + dy * 0.60)
	var p2_l := Vector2(bot_l, bot_y - dy * 0.42)

	var p0_r := Vector2(top_r, top_y)
	var p3_r := Vector2(bot_r, bot_y)
	var p1_r := Vector2(top_r, top_y + dy * 0.60)
	var p2_r := Vector2(bot_r, bot_y - dy * 0.42)

	var left_pts := PackedVector2Array()
	var right_pts := PackedVector2Array()
	var glow_l := PackedVector2Array()
	var glow_r := PackedVector2Array()
	var inner_l := PackedVector2Array()
	var inner_r := PackedVector2Array()

	var steps := maxi(6, int(round(float(CURVE_STEPS) * clampf(unfurl, 0.15, 1.0))))
	for i in range(steps + 1):
		var t := (float(i) / float(steps)) * clampf(unfurl, 0.02, 1.0)
		var lp := _cubic_bezier(p0_l, p1_l, p2_l, p3_l, t)
		var rp := _cubic_bezier(p0_r, p1_r, p2_r, p3_r, t)
		left_pts.append(lp)
		right_pts.append(rp)
		var glow_pad := lerpf(5.0, 9.0, t)
		glow_l.append(lp + Vector2(-glow_pad, 0.0))
		glow_r.append(rp + Vector2(glow_pad, 0.0))
		var mid := (lp + rp) * 0.5
		inner_l.append(mid.lerp(lp, 0.42))
		inner_r.append(mid.lerp(rp, 0.42))

	var h_boost := 1.0 + 0.35 * hover
	var base_c := accent_color
	var bright_c := rim_color.lerp(Color.WHITE, 0.28)

	# Pass 1: Soft outer atmospheric glow skirt
	_draw_ribbon_strip(
		glow_l, glow_r,
		Color(base_c.r, base_c.g, base_c.b, 0.13 * alpha * h_boost),
		Color(base_c.r, base_c.g, base_c.b, 0.05 * alpha * h_boost),
		Color(base_c.r, base_c.g, base_c.b, 0.14 * alpha * h_boost)
	)

	# Pass 2: Main translucent silk-glass ribbon body
	_draw_ribbon_strip(
		left_pts, right_pts,
		Color(bright_c.r, bright_c.g, bright_c.b, 0.34 * alpha * h_boost),
		Color(base_c.r, base_c.g, base_c.b, 0.18 * alpha * h_boost),
		Color(bright_c.r, bright_c.g, bright_c.b, 0.30 * alpha * h_boost)
	)

	# Pass 3: Luminous central sheen spine for sleek 3D silk curvature
	_draw_ribbon_strip(
		inner_l, inner_r,
		Color(1.0, 1.0, 1.0, 0.20 * alpha * h_boost),
		Color(bright_c.r, bright_c.g, bright_c.b, 0.10 * alpha * h_boost),
		Color(1.0, 1.0, 1.0, 0.16 * alpha * h_boost)
	)

	# Pass 4: Crisp glowing anti-aliased flowing edge borders
	var edge_c := Color(bright_c.r, bright_c.g, bright_c.b, clampf(0.76 * alpha * h_boost, 0.0, 0.96))
	var outer_edge_c := Color(base_c.r, base_c.g, base_c.b, clampf(0.32 * alpha * h_boost, 0.0, 0.65))
	draw_polyline(left_pts, outer_edge_c, 3.6, true)
	draw_polyline(right_pts, outer_edge_c, 3.6, true)
	draw_polyline(left_pts, edge_c, 1.6, true)
	draw_polyline(right_pts, edge_c, 1.6, true)

	# Pass 5: Luminous landing seam bar right where ribbon kisses the tab's top edge
	if unfurl > 0.72:
		var seam_a := ((unfurl - 0.72) / 0.28) * alpha * h_boost
		var bl_p := left_pts[left_pts.size() - 1]
		var br_p := right_pts[right_pts.size() - 1]
		var bm_p := (bl_p + br_p) * 0.5
		var seam_mid := Color(bright_c.r, bright_c.g, bright_c.b, clampf(0.72 * seam_a, 0.0, 0.95))
		var seam_end := Color(base_c.r, base_c.g, base_c.b, 0.0)
		draw_polygon(
			PackedVector2Array([
				bl_p + Vector2(0.0, -2.0), bm_p + Vector2(0.0, -2.0),
				bm_p + Vector2(0.0, 2.0), bl_p + Vector2(0.0, 2.0),
			]),
			PackedColorArray([seam_end, seam_mid, seam_mid, seam_end])
		)
		draw_polygon(
			PackedVector2Array([
				bm_p + Vector2(0.0, -2.0), br_p + Vector2(0.0, -2.0),
				br_p + Vector2(0.0, 2.0), bm_p + Vector2(0.0, 2.0),
			]),
			PackedColorArray([seam_mid, seam_end, seam_end, seam_mid])
		)


func _draw_ribbon_strip(
	l_pts: PackedVector2Array,
	r_pts: PackedVector2Array,
	col_top: Color,
	col_mid: Color,
	col_bot: Color
) -> void:
	var n := l_pts.size()
	if n < 2:
		return
	var poly := PackedVector2Array()
	var cols := PackedColorArray()
	poly.resize(n * 2)
	cols.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(n - 1)
		var c := col_top.lerp(col_mid, t * 2.0) if t < 0.5 else col_mid.lerp(col_bot, (t - 0.5) * 2.0)
		poly[i] = l_pts[i]
		cols[i] = c
		poly[n * 2 - 1 - i] = r_pts[i]
		cols[n * 2 - 1 - i] = c
	draw_polygon(poly, cols)
