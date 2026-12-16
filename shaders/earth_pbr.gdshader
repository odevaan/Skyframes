shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

// Physically-inspired Planetary Earth Shader with:
// - Exact datetime-driven Day/Night solar illumination & warm twilight terminator
// - NASA Black Marble glowing city lights on the night hemisphere
// - Ocean specular glint vs. matte continents (from NASA land/water mask)
// - Terrain mountain relief bump shading (Andes, Rockies, Himalayas, Alps)
// - Toggleable Bortle Light Pollution false-color overlay
// - Toggleable live NOAA OVATION Current Aurora Oval with animated curtains
// - Subtle terrain cloud-shadow tinting when live clouds are enabled

uniform sampler2D day_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D night_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D mask_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D relief_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D aurora_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D clouds_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 sun_dir_local = vec3(0.0, 0.0, 1.0);
uniform float show_day_night : hint_range(0.0, 1.0) = 1.0;
uniform float show_light_pollution : hint_range(0.0, 1.0) = 0.0;
uniform float show_aurora : hint_range(0.0, 1.0) = 1.0;
uniform float show_clouds : hint_range(0.0, 1.0) = 0.0;
uniform float has_clouds_tex : hint_range(0.0, 1.0) = 0.0;
uniform float surface_alpha : hint_range(0.0, 1.0) = 1.0;

varying vec3 local_nrm;
varying vec3 world_nrm;
varying vec3 world_pos;

vec3 bortle_colormap(float v) {
	// Classic World Atlas of Artificial Night Sky Brightness (Bortle 1..9)
	vec3 c0 = vec3(0.03, 0.06, 0.18); // Bortle 1-2 dark indigo
	vec3 c1 = vec3(0.04, 0.36, 0.58); // Bortle 3 teal
	vec3 c2 = vec3(0.14, 0.80, 0.32); // Bortle 4 green
	vec3 c3 = vec3(0.98, 0.90, 0.16); // Bortle 5-6 yellow
	vec3 c4 = vec3(1.00, 0.44, 0.06); // Bortle 7 orange
	vec3 c5 = vec3(1.00, 0.10, 0.14); // Bortle 8 red
	vec3 c6 = vec3(1.00, 0.96, 0.90); // Bortle 9 white core
	if (v < 0.16) return mix(c0, c1, v / 0.16);
	if (v < 0.34) return mix(c1, c2, (v - 0.16) / 0.18);
	if (v < 0.52) return mix(c2, c3, (v - 0.34) / 0.18);
	if (v < 0.70) return mix(c3, c4, (v - 0.52) / 0.18);
	if (v < 0.86) return mix(c4, c5, (v - 0.70) / 0.16);
	return mix(c5, c6, clamp((v - 0.86) / 0.14, 0.0, 1.0));
}

float sample_city_radiance(vec2 uv) {
	// NASA GIBS VIIRS Black Marble (raw gamma space):
	// dark indigo background has low R/G (~0.02..0.06) and higher B; cities glow warm white/gold!
	vec3 n = texture(night_tex, uv).rgb;
	float warm = max(0.0, (n.r * 0.62 + n.g * 0.38) - n.b * 0.36);
	float bright = max(0.0, min(n.r, n.g) - 0.18) * 1.45;
	return clamp(smoothstep(0.035, 0.44, warm + bright), 0.0, 1.0);
}

void vertex() {
	local_nrm = normalize(NORMAL);
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 day_col = texture(day_tex, UV).rgb;
	vec3 night_raw = texture(night_tex, UV).rgb;
	float mask_val = texture(mask_tex, UV).r;
	// NASA OSM_Land_Water_Map: ocean ~0.50, land ~0.30
	float water_mask = smoothstep(0.37, 0.44, mask_val);
	float land_mask = 1.0 - water_mask;

	// Compute subtle tangent-space mountain relief perturbation from NASA ASTER GDEM shaded relief
	vec2 texel = vec2(1.0 / 2048.0, 1.0 / 1024.0);
	float h_l = texture(relief_tex, UV - vec2(texel.x, 0.0)).r;
	float h_r = texture(relief_tex, UV + vec2(texel.x, 0.0)).r;
	float h_u = texture(relief_tex, UV - vec2(0.0, texel.y)).r;
	float h_d = texture(relief_tex, UV + vec2(0.0, texel.y)).r;
	float dh_du = (h_r - h_l) * land_mask * 3.8;
	float dh_dv = (h_d - h_u) * land_mask * 3.8;

	vec3 n_base = normalize(local_nrm);
	vec3 east_t = normalize(vec3(n_base.z, 0.0, -n_base.x) + vec3(1e-5, 0.0, 0.0));
	vec3 north_t = normalize(cross(n_base, east_t));
	vec3 n_bumped = normalize(n_base - east_t * dh_du + north_t * dh_dv);

	vec3 s_dir = normalize(sun_dir_local);
	float ndotl_smooth = dot(n_base, s_dir);
	float ndotl_bump = dot(n_bumped, s_dir);

	// Smooth physical twilight terminator (Civil/Nautical/Astronomical twilight spans ~ -0.18..+0.12)
	float day_factor = smoothstep(-0.14, 0.16, ndotl_smooth);
	float night_factor = 1.0 - smoothstep(-0.20, 0.08, ndotl_smooth);
	float twilight_band = exp(-pow((ndotl_smooth + 0.02) / 0.11, 2.0));

	// View direction in local space for compact, crisp ocean solar glint
	vec3 view_world = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec3 view_local = normalize((inverse(MODEL_MATRIX) * vec4(view_world, 0.0)).xyz);
	vec3 half_vec = normalize(s_dir + view_local);
	float spec_ocean = pow(max(dot(n_base, half_vec), 0.0), 240.0) * water_mask * day_factor;

	// Sunlit surface color with realistic mountain grazing shade & delicate dense-cloud shadow only
	float cloud_shadow = 1.0;
	if (show_clouds > 0.5 && has_clouds_tex > 0.5) {
		vec4 cs = texture(clouds_tex, UV + vec2(0.0018, 0.0012));
		float c_d = smoothstep(0.38, 0.95, cs.a * max(cs.r, max(cs.g, cs.b)));
		cloud_shadow = 1.0 - c_d * 0.12;
	}

	float sun_diff = max(ndotl_bump, 0.0);
	// Boost natural terrestrial & marine saturation so land colors and rich oceans dominate crisply
	float day_luma = dot(day_col, vec3(0.2126, 0.7152, 0.0722));
	vec3 vivid_day = max(mix(vec3(day_luma), day_col, mix(1.28, 1.14, water_mask)), vec3(0.0));
	// Pure MODIS satellite ocean has very dark deep-marine tone; give sunlit ocean a natural orbital sapphire scatter (zero bathymetry)
	vec3 sat_day_col = vivid_day + vec3(0.010, 0.046, 0.115) * water_mask;
	vec3 lit_day = sat_day_col * (0.16 + 1.12 * pow(sun_diff, 0.84)) * cloud_shadow;
	// Warm golden-amber sunset scattering right along the terminator
	lit_day += vec3(0.45, 0.18, 0.05) * twilight_band * (0.45 + 0.55 * land_mask);
	// Compact solar ocean specular reflection
	lit_day += vec3(1.0, 0.95, 0.86) * spec_ocean * 0.52;

	// Night hemisphere: dark indigo earth + glowing warm NASA Black Marble city lights
	float city_glow = sample_city_radiance(UV);
	vec3 night_base = sat_day_col * vec3(0.06, 0.09, 0.16) + pow(night_raw, vec3(2.2)) * vec3(0.16, 0.20, 0.28);
	vec3 city_lights = vec3(1.55, 1.08, 0.46) * pow(city_glow, 0.78) * 1.65;
	vec3 night_col = night_base + city_lights * night_factor;

	// Blend between full Day/Night globe and bright uniformly-lit reference globe (no hazy limb overlay!)
	vec3 day_night_col = mix(night_col, lit_day, day_factor);
	vec3 uniform_col = sat_day_col * 1.02;
	vec3 final_col = mix(uniform_col, day_night_col, show_day_night);

	// Optional Light Pollution Map (World Atlas Bortle 1..9 false-color radiance + atmospheric light domes)
	if (show_light_pollution > 0.01) {
		// Multi-radius sampling creates realistic skyglow domes spreading out from cities
		float r1x = 0.0028; float r1y = 0.0052;
		float r2x = 0.0068; float r2y = 0.0125;
		float near_ring = (
			sample_city_radiance(UV + vec2(r1x, 0.0)) +
			sample_city_radiance(UV - vec2(r1x, 0.0)) +
			sample_city_radiance(UV + vec2(0.0, r1y)) +
			sample_city_radiance(UV - vec2(0.0, r1y))
		) * 0.25;
		float far_ring = (
			sample_city_radiance(UV + vec2(r2x, r2y)) +
			sample_city_radiance(UV + vec2(-r2x, r2y)) +
			sample_city_radiance(UV + vec2(r2x, -r2y)) +
			sample_city_radiance(UV + vec2(-r2x, -r2y))
		) * 0.25;
		float lp_raw = max(city_glow, max(near_ring * 0.92, far_ring * 0.74));
		float lp_val = pow(clamp(lp_raw * 1.38, 0.0, 1.0), 0.58);
		vec3 bortle_col = bortle_colormap(lp_val);
		// Dim bright daytime continents slightly so Bortle 1 dark sites read dark indigo & metro corridors pop!
		vec3 lp_base = mix(final_col * vec3(0.32, 0.38, 0.52), bortle_col * (0.95 + 0.55 * lp_val), 0.35 + 0.65 * smoothstep(0.02, 0.45, lp_val));
		final_col = mix(final_col, lp_base, show_light_pollution * 0.92);
	}

	// Optional Live NOAA OVATION Current Aurora Oval (emerald green -> violet curtains with HDR glow!)
	if (show_aurora > 0.01) {
		float aur = texture(aurora_tex, UV).r;
		if (aur > 0.02) {
			float aur_boost = pow(aur, 0.72);
			float shimmer = 0.80 + 0.20 * sin(UV.x * 85.0 + TIME * 1.8) * cos(UV.y * 42.0 - TIME * 1.1);
			vec3 aur_col = mix(vec3(0.08, 1.45, 0.56), vec3(0.78, 0.28, 1.50), smoothstep(0.55, 0.92, aur_boost));
			float vis_boost = mix(0.75, 1.45, night_factor * show_day_night + (1.0 - show_day_night) * 0.85);
			final_col += aur_col * aur_boost * shimmer * vis_boost * show_aurora;
		}
	}

	if (surface_alpha < 0.005) {
		discard;
	}
	ALBEDO = final_col;
	ALPHA = surface_alpha;
}
