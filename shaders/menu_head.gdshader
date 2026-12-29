shader_type spatial;
render_mode cull_disabled;

#include "rider_motion.gdshaderinc"

uniform sampler2D base_map : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D orm_map : filter_nearest_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_nearest_mipmap, repeat_enable;
varying vec3 bind_mm;

void vertex() {
	// Project in the unanimated pose so the colour boundaries follow the rig.
	bind_mm = CUSTOM0.xyz;
	VERTEX += rider_offset(VERTEX_ID, mat3(MODEL_MATRIX), false);
}

// The same narrow edge on all the painted shapes keeps the mouth legible
// without following the small, disconnected UV islands around the lips.
float edge(float inside) {
	return smoothstep(-0.36, 0.36, inside);
}

vec3 portrait_colour(float x, float y) {
	vec3 skin = vec3(0.568, 0.274, 0.166);
	float cheek = min(min(y - 88.0 + 0.18 * x, 109.0 - y - 0.1 * x),
			min(x - 17.0 + 0.56 * (y - 95.0), 46.0 - x));
	float jaw = min(50.0 + x * 0.62 - y, 61.0 + 0.12 * x - y);
	float side = max(x - 28.0 - (y - 66.0) * 0.51, x - 39.0 + (y - 88.0) * 0.36);
	skin = mix(skin, vec3(0.639, 0.295, 0.142), 0.47 * edge(cheek));
	skin = mix(skin, vec3(0.423, 0.195, 0.102), 0.48 * edge(jaw));
	skin = mix(skin, vec3(0.419, 0.178, 0.103), 0.44 * edge(side));

	float underside = min(min(y - 92.6 - 0.14 * x, 100.0 + 0.12 * x - y),
			min(13.75 - x, (y - 92.0) * 0.86 + 6.5 - x));
	float tip = min(106.3 - y, min(y - 99.95 - x * 0.12, 5.5 - x - 0.26 * (y - 102.0)));
	float nostril = min(min(x - 4.55, 10.62 - x),
			1.12 - abs(y - 96.44 - 0.22 * (x - 7.65)) - 0.24 * abs(x - 7.65));
	skin = mix(skin, vec3(0.337, 0.136, 0.092), 0.59 * edge(underside));
	skin = mix(skin, vec3(0.701, 0.357, 0.193), 0.51 * edge(tip));
	skin = mix(skin, vec3(0.121, 0.041, 0.033), 0.69 * edge(nostril));

	float seam = 74.15 - max(0.0, x - 4.0) * 0.051 - max(0.0, x - 13.0) * 0.107;
	float upper = min(78.6 + 0.31 * x, min(83.3 - 0.50 * x, 81.85 - 0.33 * x));
	float lower = max(68.42 + 0.012 * x, 64.21 + 0.47 * x);
	float lips = min(min(y - lower, upper - y), 19.25 - x);
	float crease = min(20.25 - x, 0.89 - 0.026 * x - abs(y - seam));
	float shadow = min(9.2 - x, 1.27 - abs(y - 66.1 - 0.025 * x) - max(0.0, x - 5.0) * 0.21);
	float glint = min(8.3 - x, 1.26 - abs(y - seam + 1.99) - max(0.0, x - 3.0) * 0.17);
	vec3 lip = mix(vec3(0.481, 0.185, 0.129), vec3(0.338, 0.113, 0.093), edge(y - seam));
	skin = mix(skin, vec3(0.353, 0.125, 0.090), 0.27 * edge(shadow));
	skin = mix(skin, lip, 0.85 * edge(lips));
	skin = mix(skin, vec3(0.608, 0.245, 0.160), 0.53 * edge(glint));
	return mix(skin, vec3(0.109, 0.035, 0.023), 0.86 * edge(crease));
}

void fragment() {
	vec2 rm = texture(orm_map, UV).gb;
	ALBEDO = texture(base_map, UV).rgb;
	METALLIC = rm.y;
	ROUGHNESS = rm.x;
	NORMAL_MAP = texture(normal_map, UV).rgb;

	// Compute derivatives outside the face mask, including at its boundary.
	vec3 facet = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(facet, NORMAL) < 0.0) {
		facet = -facet;
	}
	float x = abs(bind_mm.x);
	float y = bind_mm.y;
	float weight = smoothstep(-241.0, -222.0, bind_mm.z) * (1.0 - smoothstep(46.0, 56.0, x));
	weight *= smoothstep(39.0, 50.0, y) * (1.0 - smoothstep(112.0, 123.0, y));
	if (weight > 0.0) {
		ALBEDO = mix(ALBEDO, portrait_colour(x, y), 0.96 * weight);
		ROUGHNESS = mix(ROUGHNESS, 0.89, weight);
		NORMAL_MAP_DEPTH = 1.0 - 0.9 * weight;
		SPECULAR = mix(0.5, 0.25, weight);
		float nose = (1.0 - smoothstep(9.0, 17.0, x)) * smoothstep(82.0, 93.0, y);
		NORMAL = normalize(mix(NORMAL, facet, weight * 0.163 * (1.0 - nose)));

		// Emphasise the broad cheek and nose planes under the sunset key.
		float cheek = min(min(102.0 - y, y - 81.0 - 0.39 * (x - 24.0)),
				min(x - 17.0 + 0.35 * (y - 95.0), 40.0 - x + 0.60 * (y - 97.0)));
		float jaw = min(x - 26.0 - 0.63 * (y - 69.0), 55.0 + 0.98 * x - y);
		float bridge = min(min(122.0 - y, y - 102.0), 3.3 - x - 0.06 * (y - 104.0));
		float profile = min(min(14.5 - x, y - 99.0 - 0.09 * x), x - 4.7 + 0.26 * (y - 100.0));
		float far_side = min(bind_mm.x - 3.0 + 0.20 * (y - 80.0), 104.0 - y);
		ALBEDO *= 1.0 + 0.52 * weight * (0.23 * edge(cheek) - 0.23 * edge(jaw)
				+ 0.22 * edge(bridge) - 0.18 * edge(profile));
		ALBEDO *= 1.0 - 0.52 * weight * 0.17 * edge(far_side);
	}
}
