shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Front-hemisphere-only latitude/longitude graticule shader for EarthGlobePicker.
// Strictly discards the far side of the globe (dot(normal, view_dir) <= 0) and
// softly feathers lines right at the planetary horizon limb.

varying vec3 world_nrm;
varying vec3 world_pos;
varying vec4 line_col;

void vertex() {
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	line_col = COLOR;
}

void fragment() {
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - world_pos);
	float ndotv = dot(normalize(world_nrm), view_dir);
	if (ndotv <= 0.02) {
		discard;
	}
	float limb_fade = smoothstep(0.02, 0.16, ndotv);
	ALBEDO = line_col.rgb;
	ALPHA = line_col.a * limb_fade;
}
