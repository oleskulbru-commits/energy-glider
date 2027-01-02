shader_type spatial;
render_mode cull_disabled;

#include "rider_motion.gdshaderinc"
#include "portrait_pixels.gdshaderinc"

#define RIDER_HEAD
const float PORTRAIT_WEIGHT = 0.55;
varying vec3 bind_mm;

void vertex() {
	// Project in the unanimated pose so the colour boundaries follow the rig.
	bind_mm = CUSTOM0.xyz;
	VERTEX += rider_offset(VERTEX_ID, mat3(MODEL_MATRIX), false);
}

float edge(float inside) {
	return smoothstep(-0.6 * CELL_MM, 0.6 * CELL_MM, inside);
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
			1.10 - abs(y - 96.44 - 0.22 * (x - 7.65)) - 0.24 * abs(x - 7.65));
	skin = mix(skin, vec3(0.337, 0.136, 0.092), 0.59 * edge(underside));
	skin = mix(skin, vec3(0.701, 0.357, 0.193), 0.51 * edge(tip));
	skin = mix(skin, vec3(0.091, 0.035, 0.028), 0.98 * edge(nostril));

	float seam = MOUTH_MM + 0.10 - max(0.0, x - 4.0) * 0.051 - max(0.0, x - 13.0) * 0.107;
	float upper = min(78.6 + 0.31 * x, min(83.3 - 0.50 * x, 81.85 - 0.33 * x));
	float lower = max(68.42 + 0.012 * x, 64.21 + 0.47 * x);
	float lips = min(min(y - lower, upper - y), 19.25 - x);
	float crease = min(19.85 - x, 0.89 - 0.020 * x - abs(y - seam));
	float shadow = min(9.2 - x, 1.27 - abs(y - 66.1 - 0.025 * x) - max(0.0, x - 5.0) * 0.21);
	float glint = min(8.3 - x, 1.26 - abs(y - seam + 1.99) - max(0.0, x - 3.0) * 0.17);
	vec3 lip = mix(vec3(0.481, 0.185, 0.129), vec3(0.338, 0.113, 0.093), edge(y - seam));
	skin = mix(skin, vec3(0.353, 0.125, 0.090), 0.27 * edge(shadow));
	skin = mix(skin, lip, 0.85 * edge(lips));
	skin = mix(skin, vec3(0.608, 0.245, 0.160), 0.67 * edge(glint));
	return mix(skin, vec3(0.109, 0.035, 0.023), 0.90 * edge(crease));
}

// The rim curls over the central fold. A narrower shadow below it
// separates the lobe from the jaw on both sides of the head.
vec3 ear_colour(vec2 p) {
	float v = p.y - 115.0;
	float u = p.x - 104.0 - 0.28 * v;
	float radius = length(vec2(u, (v - 1.5) * 0.47)) - 0.084 * v;
	float rim = smoothstep(6.4, 8.6, radius);
	float curl = u - 2.4 + 0.57 * max(v - 3.0, 0.0) - 0.11 * min(v, 0.0);
	float fold = min(1.46 - abs(curl), min(10.6 - v, v + 8.8));
	float bowl = length(vec2(u + 2.6, (v + 2.2) * 0.79));
	float notch = min(3.6 - bowl, 0.6 - (v + 0.43 * u));
	vec3 tone = mix(vec3(0.261, 0.094, 0.060), vec3(0.563, 0.251, 0.149), rim);
	tone = mix(tone, vec3(0.126, 0.043, 0.032), edge(notch));
	tone = mix(tone, vec3(0.484, 0.203, 0.115), edge(fold));
	return mix(vec3(0.494, 0.217, 0.125), tone, smoothstep(-15.0, -10.0, v));
}

// The mesh carries the blended normals and painted hairline. Only the skin
// needs the projected colour blocks, with the wind and coating still in one pass.
void head_finish(vec3 position, inout vec3 normal, inout vec3 colour, inout float roughness,
		inout vec2 finish) {
	// Compute derivatives outside the face mask, including at its boundary.
	vec3 facet = normalize(cross(dFdx(position), dFdy(position)));
	if (dot(facet, normal) < 0.0) {
		facet = -facet;
	}

	// Keep the nose and mouth on a flat grid, wrapping the same spacing
	// onto the temples and ears as the surface turns away from the front.
	vec3 p = vec3(abs(bind_mm.x), bind_mm.yz);
	float arc = length(vec2(p.x, max(-208.0 - p.z, 0.0)));
	vec2 cell = round(vec2(arc, p.y - MOUTH_MM) / CELL_MM);
	float detail = portrait_detail(vec2(arc, p.y));
	float x = cell.x * CELL_MM;
	float y = cell.y * CELL_MM + MOUTH_MM;
	float face = smoothstep(-241.0, -222.0, p.z) * (1.0 - smoothstep(46.0, 56.0, p.x));
	face *= smoothstep(39.0, 50.0, p.y) * (1.0 - smoothstep(112.0, 123.0, p.y));

	// Even the brightest riding lock is below the skin cutoff.
	float crown = smoothstep(125.0, 137.0, p.y);
	float skin = smoothstep(0.030 + 0.044 * crown, 0.060 + 0.11 * crown, colour.r);
	skin *= smoothstep(0.066, 0.125, colour.r);
	skin *= smoothstep(-323.0, -298.0, p.z);
	skin *= smoothstep(31.0, 55.0, p.y) * (1.0 - smoothstep(177.0, 190.0, p.y));

	// The ear folds can cross a hair texel on a shared UV edge.
	float inner = smoothstep(97.0, 102.0, arc) * (1.0 - smoothstep(112.0, 116.0, arc));
	inner *= smoothstep(95.0, 104.0, p.y) * (1.0 - smoothstep(124.0, 132.0, p.y));
	skin = max(skin, inner * smoothstep(55.0, 59.0, p.x));
	float coverage = max(face, skin);
	if (coverage > 0.0) {
		float temple = smoothstep(47.0, 74.0, arc) * smoothstep(-308.0, -284.0, p.z);
		float hollow = smoothstep(67.0, 101.0, y) * (1.0 - smoothstep(115.0, 135.0, y));
		vec3 tint = mix(vec3(0.405, 0.189, 0.110), vec3(0.352, 0.146, 0.085), hollow);
		colour = mix(colour, tint, skin * 0.92 * temple);

		float ear = smoothstep(90.0, 96.0, arc) * (1.0 - smoothstep(116.0, 120.0, arc));
		ear *= smoothstep(86.0, 95.0, p.y) * (1.0 - smoothstep(132.0, 142.0, p.y));
		ear *= smoothstep(51.0, 56.0, p.x) * skin;
		if (ear > 0.0) {
			colour = mix(colour, ear_colour(vec2(x, y)), 0.92 * ear);
		}
		float features = (1.0 - smoothstep(14.0, 24.0, p.x)) * face;
		roughness = mix(roughness, 0.89, coverage * PORTRAIT_WEIGHT);
		finish.x *= 1.0 - (0.60 * coverage + 0.25 * features) * PORTRAIT_WEIGHT;
		finish.y = mix(finish.y, 0.25, coverage * PORTRAIT_WEIGHT);
	}
	if (face > 0.0) {
		float mouth_corners = smoothstep(11.0, 20.0, x) * (1.0 - smoothstep(20.0, 28.0, x))
				* (1.0 - smoothstep(3.0, 10.0, abs(y - 72.0)));
		float upper_lip = (1.0 - smoothstep(6.0, 13.0, x)) * (1.0 - smoothstep(7.0, 11.0, abs(y - 75.0)));
		float edge_tint = PORTRAIT_WEIGHT + (0.35 * mouth_corners - 0.06 * upper_lip) * (1.0 - PORTRAIT_WEIGHT);
		colour = mix(colour, portrait_colour(x, y), 0.94 * face * edge_tint);
		float nose = (1.0 - smoothstep(9.0, 17.0, x)) * smoothstep(82.0, 93.0, y);
		normal = normalize(mix(normal, facet, face * 0.14 * PORTRAIT_WEIGHT * (1.0 - nose)));

		// Emphasise the broad cheek and nose planes under the sunset key.
		float cheek = min(min(102.0 - y, y - 81.0 - 0.39 * (x - 24.0)),
				min(x - 17.0 + 0.35 * (y - 95.0), 40.0 - x + 0.60 * (y - 97.0)));
		float jaw = min(x - 26.0 - 0.63 * (y - 69.0), 55.0 + 0.98 * x - y);
		float bridge = min(min(122.0 - y, y - 102.0), 3.3 - x - 0.06 * (y - 104.0));
		float profile = min(min(14.5 - x, y - 99.0 - 0.09 * x), x - 4.7 + 0.26 * (y - 100.0));
		float far_side = min(sign(bind_mm.x) * x - 3.0 + 0.20 * (y - 80.0), 104.0 - y);
		colour *= 1.0 + 0.52 * face * (0.31 * edge(cheek) - 0.23 * edge(jaw)
				+ 0.22 * edge(bridge) - 0.18 * edge(profile));
		colour *= 1.0 - 0.52 * face * 0.17 * edge(far_side);
	}

	if (detail > 0.0 && coverage > 0.0) {
		float grain = portrait_grain(cell);
		colour *= 1.0 + vec3(0.015, 0.020, 0.019) * grain * detail * coverage;
	}
}

#include "glider_sand.gdshaderinc"
