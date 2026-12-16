shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Soft 9-tap Gaussian cast shadow silhouette for the floating 3D SkyFrames_Beholder.png logo
// projected onto Beholder_load_card.png behind it.
uniform sampler2D logo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 shadow_color : source_color = vec4(0.03, 0.02, 0.05, 0.56);
uniform float blur_radius = 0.0055;
uniform float fade_alpha = 1.0;

void fragment() {
	vec2 r = vec2(blur_radius, blur_radius * 1.7778);
	float a = 0.0;
	a += texture(logo_tex, UV).a * 0.24;
	a += texture(logo_tex, UV + vec2( r.x,  0.0)).a * 0.12;
	a += texture(logo_tex, UV + vec2(-r.x,  0.0)).a * 0.12;
	a += texture(logo_tex, UV + vec2( 0.0,  r.y)).a * 0.12;
	a += texture(logo_tex, UV + vec2( 0.0, -r.y)).a * 0.12;
	a += texture(logo_tex, UV + vec2( r.x,  r.y) * 0.85).a * 0.07;
	a += texture(logo_tex, UV + vec2(-r.x,  r.y) * 0.85).a * 0.07;
	a += texture(logo_tex, UV + vec2( r.x, -r.y) * 0.85).a * 0.07;
	a += texture(logo_tex, UV + vec2(-r.x, -r.y) * 0.85).a * 0.07;
	float out_a = smoothstep(0.02, 0.88, a) * shadow_color.a * fade_alpha;
	if (out_a < 0.005) {
		discard;
	}
	ALBEDO = shadow_color.rgb;
	ALPHA = out_a;
}
