shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_back;

// Physically-inspired NASA LRO Moon Shader:
// - Real LRO 2K albedo + smooth LRO DEM crater bump relief along the lunar terminator
// - Matte Lommel-Seeliger lunar regolith reflectance (zero glossy plastic shine)
// - Illuminated by the exact same Sun direction as Earth (real Moon phase!)
// - Subtle cool blue-grey Earthshine illuminating the night hemisphere

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D bump_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir_local = vec3(1.0, 0.0, 0.0);

varying vec3 local_nrm;
varying vec3 world_pos;

void vertex() {
	local_nrm = normalize(NORMAL);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 alb = texture(albedo_tex, UV).rgb;

	// Finite-difference crater rim normal perturbation from NASA LRO DEM
	vec2 texel = vec2(1.0 / 1440.0, 1.0 / 720.0);
	float h_l = texture(bump_tex, UV - vec2(texel.x, 0.0)).r;
	float h_r = texture(bump_tex, UV + vec2(texel.x, 0.0)).r;
	float h_u = texture(bump_tex, UV - vec2(0.0, texel.y)).r;
	float h_d = texture(bump_tex, UV + vec2(0.0, texel.y)).r;
	float dh_du = (h_r - h_l) * 5.2;
	float dh_dv = (h_d - h_u) * 5.2;

	vec3 n_base = normalize(local_nrm);
	vec3 east_t = normalize(vec3(n_base.z, 0.0, -n_base.x) + vec3(1e-5, 0.0, 0.0));
	vec3 north_t = normalize(cross(n_base, east_t));
	vec3 n_bumped = normalize(n_base - east_t * dh_du + north_t * dh_dv);

	vec3 s_dir = normalize(sun_dir_local);
	vec3 view_world = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec3 v_local = normalize((inverse(MODEL_MATRIX) * vec4(view_world, 0.0)).xyz);

	float ndotl_base = dot(n_base, s_dir);
	float ndotl = max(dot(n_bumped, s_dir), 0.0);
	float ndotv = max(dot(n_bumped, v_local), 0.05);

	// Lommel-Seeliger matte dusty regolith shading (keeps sunlit lunar limb bright like real photos!)
	float ls = ndotl / max(ndotl + ndotv * 0.45, 0.12);
	float term_mask = smoothstep(-0.04, 0.06, ndotl_base);
	vec3 sunlit = alb * vec3(1.04, 1.02, 0.98) * ls * term_mask * 1.45;

	// Subtle cool blue-grey Earthshine on the unlit lunar hemisphere
	vec3 earthshine = alb * vec3(0.06, 0.09, 0.15) * (1.0 - term_mask * 0.75);

	ALBEDO = sunlit + earthshine;
}
