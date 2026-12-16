shader_type spatial;
render_mode unshaded, depth_draw_never, cull_front;

// Fallback sky veil for non-Meta OpenXR alpha-blend runtimes / Desktop preview.
// Drawn strictly behind all sky dome layers (render_priority = -100).

uniform vec3 sky_color : source_color = vec3(0.012, 0.018, 0.036);
uniform float veil_alpha : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = sky_color;
	ALPHA = veil_alpha;
}
