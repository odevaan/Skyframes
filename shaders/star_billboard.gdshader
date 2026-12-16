shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

// Anti-aliased star billboard shader for single-draw-call MultiMeshInstance3D (15,000+ stars).
// Uses camera-facing spherical billboarding and soft Gaussian/Airy falloff to prevent VR shimmer.

uniform float global_brightness = 1.9;
uniform float size_multiplier = 1.45;

varying vec4 star_col;

void vertex() {
	star_col = COLOR;
	// Extract world-space instance position and uniform scale from MODEL_MATRIX
	vec3 world_pos = MODEL_MATRIX[3].xyz;
	float scale_val = length(MODEL_MATRIX[0].xyz) * size_multiplier;

	// Build view-aligned billboard basis in view space
	vec4 view_center = VIEW_MATRIX * vec4(world_pos, 1.0);
	vec3 offset = vec3(VERTEX.x * scale_val, VERTEX.y * scale_val, 0.0);
	POSITION = PROJECTION_MATRIX * vec4(view_center.xyz + offset, 1.0);
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r2 = dot(p, p);
	if (r2 > 1.0) {
		discard;
	}
	// Crisp Airy-like core + soft halo (bright stars exceed 1.0 HDR for subtle selective ACES bloom)
	float core = exp(-r2 * 8.5);
	float halo = exp(-r2 * 2.6) * 0.42;
	float intensity = (core + halo) * global_brightness * star_col.a;
	float hdr_boost = 1.0 + smoothstep(0.62, 1.0, star_col.a) * 0.75 * core;
	vec3 rgb = mix(star_col.rgb, vec3(1.0), core * 0.52);
	ALBEDO = rgb * intensity * hdr_boost;
	ALPHA = clamp(intensity, 0.0, 1.0);
}
