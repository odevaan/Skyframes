shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Sleek flowing translucent light-ribbon shader connecting active 3D VR spheres
// smoothly across their width down into the top edge of their open tab columns.

uniform vec4 ribbon_color : source_color = vec4(0.18, 0.74, 1.0, 1.0);
uniform vec4 edge_color : source_color = vec4(0.54, 0.95, 1.0, 1.0);
uniform float ribbon_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float unfurl : hint_range(0.0, 1.0) = 1.0;
uniform float hover_boost : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// Smooth animated unfurl sweep from orb (UV.y = 0) down to tab top (UV.y = 1)
	if (UV.y > unfurl) {
		discard;
	}
	float lead_edge = smoothstep(unfurl - 0.10, unfurl, UV.y) * (1.0 - smoothstep(0.96, 1.0, unfurl));

	// Edge distance across ribbon width: 0 at center spine, 1 at flowing outer borders
	float x_abs = abs(UV.x * 2.0 - 1.0);
	float border_pipe = pow(clamp(x_abs, 0.0, 1.0), 4.2);
	float center_sheen = exp(-pow(x_abs / 0.34, 2.0)) * 0.38;

	// Vertical profile: luminous exit under sphere & landing glow at tab top, silky translucent middle
	float end_glow = smoothstep(0.45, 0.0, UV.y) * 0.55 + smoothstep(0.55, 1.0, UV.y) * 0.55;
	float flow_wave = 0.5 + 0.5 * sin(UV.y * 7.5 - TIME * 2.6);

	float boost = 1.0 + hover_boost * 0.45;
	vec3 body_col = mix(ribbon_color.rgb, edge_color.rgb, border_pipe * 0.85 + center_sheen * 0.65);
	// Slight HDR lift strictly along crisp borders & landing edge so selective bloom catches them tastefully
	vec3 final_col = body_col * (0.85 + 0.25 * flow_wave + 0.45 * border_pipe + 0.40 * lead_edge) * boost;

	float base_a = 0.16 + 0.18 * end_glow + 0.08 * center_sheen + 0.52 * border_pipe + 0.35 * lead_edge;
	// Gently feather outermost 3% for silky anti-aliased edges in VR
	float edge_aa = smoothstep(1.0, 0.94, x_abs);
	float alpha = clamp(base_a * edge_aa * ribbon_alpha * boost, 0.0, 0.86);

	ALBEDO = final_col;
	ALPHA = alpha;
}
