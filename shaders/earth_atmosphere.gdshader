shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;

// Volumetric-look Rayleigh atmosphere limb glow + warm sunset terminator tint around Earth.

uniform vec3 sun_dir_local = vec3(0.0, 0.0, 1.0);
uniform float day_night_enabled : hint_range(0.0, 1.0) = 1.0;

varying vec3 local_nrm;
varying vec3 world_pos;

void vertex() {
	local_nrm = normalize(NORMAL);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(local_nrm);
	vec3 view_world = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec3 v_local = normalize((inverse(MODEL_MATRIX) * vec4(view_world, 0.0)).xyz);
	float ndotv = clamp(dot(n, v_local), 0.0, 1.0);

	// Crisp thin atmospheric shell glowing most intensely at grazing horizon angles
	float rim = pow(1.0 - ndotv, 3.6);
	float ndotl = dot(n, normalize(sun_dir_local));
	float sun_vis = mix(0.85, smoothstep(-0.26, 0.35, ndotl), day_night_enabled);
	float sunset = exp(-pow((ndotl + 0.04) / 0.16, 2.0)) * day_night_enabled;

	vec3 rayleigh_blue = vec3(0.24, 0.62, 1.35);
	vec3 sunset_amber = vec3(1.25, 0.44, 0.15);
	vec3 col = mix(rayleigh_blue, sunset_amber, sunset * 0.58) * rim * (0.14 + 1.05 * sun_vis);

	ALBEDO = col;
	ALPHA = clamp(rim * (0.20 + 0.80 * sun_vis), 0.0, 1.0);
}
