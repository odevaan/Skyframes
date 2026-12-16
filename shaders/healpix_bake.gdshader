shader_type canvas_item;

// GPU Equal-Area HEALPix Tile Reprojector & Compositor.
// Maps every pixel of a target HEALPix tile (order, face, tx, ty) onto the unit celestial sphere,
// projects it through the ASTAP-solved FITS TAN WCS matrix into the imported astrophotograph,
// and composites with smooth edge feathering onto any existing tile content.

uniform sampler2D source_photo : filter_linear_mipmap, repeat_disable;
uniform sampler2D existing_tile : filter_linear, repeat_disable;
uniform bool has_existing = false;

uniform int hp_face = 0;
uniform float hp_u0 = 0.0;
uniform float hp_u1 = 1.0;
uniform float hp_v0 = 0.0;
uniform float hp_v1 = 1.0;

// ASTAP WCS parameters (TAN gnomonic)
uniform vec3 wcs_forward = vec3(0.0, 0.0, -1.0);
uniform vec3 wcs_east = vec3(-1.0, 0.0, 0.0);
uniform vec3 wcs_north = vec3(0.0, 1.0, 0.0);
uniform vec2 wcs_crpix = vec2(1.0, 1.0);
uniform vec4 wcs_inv_cd = vec4(1.0, 0.0, 0.0, 1.0); // (inv_cd11, inv_cd12, inv_cd21, inv_cd22) in px/deg
uniform vec2 img_size = vec2(100.0, 100.0);
uniform bool y_origin_bottom = true;
uniform float feather_px = 16.0;

const float PI_VAL = 3.14159265358979323846;
const float RAD2DEG_VAL = 57.29577951308232;

vec2 face_center_ts(int face) {
	if (face < 4) {
		return vec2(float(face) + 0.5, 0.5);
	} else if (face < 8) {
		return vec2(float(face - 4), 0.0);
	} else {
		return vec2(float(face - 8) + 0.5, -0.5);
	}
}

float posmod_f(float x, float m) {
	return x - m * floor(x / m);
}

vec3 healpix_face_uv_to_vec(int face, float u, float v) {
	vec2 fc = face_center_ts(face);
	float t = fc.x + 0.5 * (u - v);
	float s = fc.y + 0.5 * (u + v - 1.0);

	float z = 0.0;
	float phi = 0.0;

	if (abs(s) <= 0.5) {
		z = (4.0 / 3.0) * s;
		phi = (PI_VAL * 0.5) * posmod_f(t, 4.0);
	} else if (s > 0.5) {
		float k = float(face);
		float sigma = clamp(2.0 * (1.0 - s), 0.0, 1.0);
		z = 1.0 - (sigma * sigma) / 3.0;
		if (sigma > 1e-6) {
			float t_local = clamp(0.5 + (t - (k + 0.5)) / sigma, 0.0, 1.0);
			phi = (PI_VAL * 0.5) * posmod_f(k + t_local, 4.0);
		} else {
			phi = (PI_VAL * 0.5) * (k + 0.5);
		}
	} else {
		float k = float(face - 8);
		float sigma = clamp(2.0 * (1.0 + s), 0.0, 1.0);
		z = -1.0 + (sigma * sigma) / 3.0;
		if (sigma > 1e-6) {
			float t_local = clamp(0.5 + (t - (k + 0.5)) / sigma, 0.0, 1.0);
			phi = (PI_VAL * 0.5) * posmod_f(k + t_local, 4.0);
		} else {
			phi = (PI_VAL * 0.5) * (k + 0.5);
		}
	}

	float cos_dec = sqrt(max(0.0, 1.0 - z * z));
	return vec3(-cos_dec * sin(phi), z, -cos_dec * cos(phi));
}

void fragment() {
	vec4 base_col = has_existing ? texture(existing_tile, UV) : vec4(0.0, 0.0, 0.0, 0.0);

	float hu = mix(hp_u0, hp_u1, UV.x);
	float hv = mix(hp_v0, hp_v1, UV.y);
	vec3 sky_v = healpix_face_uv_to_vec(hp_face, hu, hv);

	float denom = dot(sky_v, wcs_forward);
	if (denom <= 1e-4) {
		COLOR = base_col;
	} else {
		float xi_deg = (dot(sky_v, wcs_east) / denom) * RAD2DEG_VAL;
		float eta_deg = (dot(sky_v, wcs_north) / denom) * RAD2DEG_VAL;

		float dx = wcs_inv_cd.x * xi_deg + wcs_inv_cd.y * eta_deg;
		float dy = wcs_inv_cd.z * xi_deg + wcs_inv_cd.w * eta_deg;

		float xf = wcs_crpix.x + dx;
		float yf = wcs_crpix.y + dy;

		if (xf < 0.5 || xf > img_size.x + 0.5 || yf < 0.5 || yf > img_size.y + 0.5) {
			COLOR = base_col;
		} else {
			float tex_u = (xf - 0.5) / img_size.x;
			float tex_v = y_origin_bottom
				? (1.0 - (yf - 0.5) / img_size.y)
				: ((yf - 0.5) / img_size.y);

			vec4 src = texture(source_photo, vec2(tex_u, tex_v));

			// Smooth feathered alpha near photo edges for clean multi-photo sky mosaics
			float edge_x = min(xf - 0.5, (img_size.x + 0.5) - xf);
			float edge_y = min(yf - 0.5, (img_size.y + 0.5) - yf);
			float edge_dist = min(edge_x, edge_y);
			float feather = clamp(edge_dist / max(1.0, feather_px), 0.0, 1.0);

			float new_a = src.a * feather;
			if (base_col.a < 0.001) {
				COLOR = vec4(src.rgb, new_a);
			} else {
				float out_a = max(base_col.a, new_a);
				vec3 out_rgb = mix(base_col.rgb, src.rgb, new_a);
				COLOR = vec4(out_rgb, out_a);
			}
		}
	}
}
