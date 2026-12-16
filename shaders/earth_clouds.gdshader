shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back;

// Live global satellite cloud cover shell (equirectangular clouds-alpha.png)
// Lit accurately by the real solar terminator + softly parts right under the user's laser pointer!

uniform sampler2D clouds_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir_local = vec3(0.0, 0.0, 1.0);
uniform float day_night_enabled : hint_range(0.0, 1.0) = 1.0;
uniform float cloud_opacity : hint_range(0.0, 1.0) = 0.64;
uniform vec3 hover_dir_local = vec3(0.0, 0.0, 0.0);
uniform float hover_active : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_nrm;

void vertex() {
	local_nrm = normalize(NORMAL);
}

void fragment() {
	vec4 c = texture(clouds_tex, UV);
	float a = c.a * cloud_opacity;
	if (a < 0.01) {
		discard;
	}

	vec3 n = normalize(local_nrm);
	float ndotl = dot(n, normalize(sun_dir_local));
	float day_f = mix(0.92, smoothstep(-0.14, 0.22, ndotl), day_night_enabled);
	float sunset = exp(-pow((ndotl + 0.02) / 0.12, 2.0)) * day_night_enabled;

	vec3 day_cloud = vec3(0.98, 0.99, 1.0) * (0.35 + 0.72 * max(ndotl, 0.0));
	vec3 night_cloud = vec3(0.07, 0.11, 0.20);
	vec3 col = mix(night_cloud, day_cloud, day_f) + vec3(0.55, 0.22, 0.08) * sunset * 0.55;

	// Auto-part clouds softly in a small radius around the pointer reticle for effortless site picking
	if (hover_active > 0.5) {
		float d_hov = dot(n, normalize(hover_dir_local));
		float clear_mask = smoothstep(0.996, 0.978, d_hov);
		a *= mix(0.22, 1.0, clear_mask);
	}

	ALBEDO = col;
	ALPHA = clamp(a * mix(0.42, 1.0, day_f), 0.0, 0.92);
}
