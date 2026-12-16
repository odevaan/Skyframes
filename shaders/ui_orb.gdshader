shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// True Godot PBR Frosted Glass / Crystal Orb Shader for Floating Blue Spatial UI Icons.
// Responds to Layer-2 studio IBL & directional rim lights with clearcoat, Fresnel glass edge,
// inner volumetric caustic glow, and HDR emission on active/hovered orbs.

uniform vec4 base_color : source_color = vec4(0.08, 0.28, 0.68, 0.94);
uniform vec4 rim_color : source_color = vec4(0.38, 0.88, 1.0, 1.0);
uniform vec4 active_color : source_color = vec4(0.18, 0.68, 1.0, 0.98);
uniform float is_active : hint_range(0.0, 1.0) = 0.0;
uniform float is_hovered : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndotv = clamp(dot(n, v), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.85);
	float rim_edge = pow(1.0 - ndotv, 3.6);

	// Subtle animated inner caustic/subsurface sapphire core (kept <0.85 so white glyph inside stays 100% legible!)
	float pulse = 0.5 + 0.5 * sin(TIME * 2.6);
	float caustic = 0.5 + 0.5 * sin((n.x * 5.0 + TIME * 0.9)) * cos((n.y * 5.0 - TIME * 0.7));
	float core_glow = pow(ndotv, 1.8) * (0.14 + 0.08 * caustic);

	vec3 col = mix(base_color.rgb, active_color.rgb * 0.72, is_active);
	col = mix(col, col * 1.15 + vec3(0.03, 0.08, 0.14), is_hovered);

	ALBEDO = col;
	METALLIC = mix(0.22, 0.36, is_active);
	ROUGHNESS = mix(0.18, 0.11, max(is_active, is_hovered));
	SPECULAR = 0.65;
	CLEARCOAT = 0.85;
	CLEARCOAT_ROUGHNESS = 0.09;

	// Concentrate selective HDR bloom strictly on the crisp Fresnel glass rim halo
	vec3 em = col * core_glow * (0.35 + 0.35 * is_active + 0.25 * is_hovered);
	em += rim_color.rgb * fresnel * (0.38 + 0.52 * is_active + 0.36 * is_hovered);
	em += rim_color.rgb * rim_edge * (0.45 * is_active + 0.32 * is_hovered + 0.14 * is_active * pulse);
	EMISSION = em;
	ALPHA = clamp(mix(base_color.a, 0.96, max(is_active, is_hovered)) + fresnel * 0.08, 0.0, 1.0);
}
