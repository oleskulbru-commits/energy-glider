shader_type spatial;
render_mode cull_disabled;

#include "rider_motion.gdshaderinc"
#include "portrait_pixels.gdshaderinc"

uniform sampler2D base_map : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D orm_map : filter_nearest_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_nearest_mipmap, repeat_enable;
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
	skin = mix(skin, vec3(0.121, 0.041, 0.033), 0.81 * edge(nostril));

	float seam = MOUTH_MM + 0.10 - max(0.0, x - 4.0) * 0.051 - max(0.0, x - 13.0) * 0.107;
	float upper = min(78.6 + 0.31 * x, min(83.3 - 0.50 * x, 81.85 - 0.33 * x));
	float lower = max(68.42 + 0.012 * x, 64.21 + 0.47 * x);
	float lips = min(min(y - lower, upper - y), 19.25 - x);
	float crease = min(19.85 - x, 0.80 - 0.025 * x - abs(y - seam));
	float shadow = min(9.2 - x, 1.27 - abs(y - 66.1 - 0.025 * x) - max(0.0, x - 5.0) * 0.21);
	float glint = min(8.3 - x, 1.26 - abs(y - seam + 1.99) - max(0.0, x - 3.0) * 0.17);
	vec3 lip = mix(vec3(0.481, 0.185, 0.129), vec3(0.338, 0.113, 0.093), edge(y - seam));
	skin = mix(skin, vec3(0.353, 0.125, 0.090), 0.27 * edge(shadow));
	skin = mix(skin, lip, 0.85 * edge(lips));
	skin = mix(skin, vec3(0.608, 0.245, 0.160), 0.53 * edge(glint));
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

// Follow the swept front locks and the rows wrapped around the bun.
// Group highlights into a few stepped tones, leaving the painted part visible.
float hair_locks(vec3 p) {
	vec3 q = round((p - vec3(0.0, MOUTH_MM, -276.0)) / CELL_MM) * CELL_MM;
	float sweep = length(vec2(q.x - 10.0, (q.y - 69.0) * 0.85)) + 0.125 * q.z;
	sweep += 2.8 * sin(0.054 * q.y + clamp((q.x - 10.0) * 0.11, -1.0, 1.0));
	float wrap = q.y - 0.33 * q.z + 0.008 * q.x * q.x;
	vec2 brush = vec2(sweep, wrap);
	vec2 run = vec2(q.y + 0.25 * q.x, q.x + 0.5 * q.z);
	brush += 1.35 * sin(0.16 * brush + 0.08 * run);
	vec2 ridge = sin(0.46 * brush);
	vec2 streak = smoothstep(vec2(0.45), vec2(1.0), sin(0.95 * brush + 0.044 * run));
	vec2 shine = smoothstep(vec2(-0.58), vec2(0.92), cos(0.072 * run + 0.12 * brush));
	vec2 tone = 1.15 * ridge + (1.6 * streak + 0.72 * ridge) * shine;
	// Blend the two tones after evaluating them to avoid striping at the knot.
	float bun = smoothstep(149.0, 169.0, q.y - 0.22 * q.z + 0.004 * q.x * q.x);
	return round(mix(tone.x, tone.y, bun));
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

	// The skin below the strap shares a few dark colours with the hair.
	// Tighten the cutoff near the crown to keep the painted locks intact.
	float crown = smoothstep(125.0, 137.0, p.y);
	float skin = smoothstep(0.030 + 0.044 * crown, 0.060 + 0.11 * crown, ALBEDO.r);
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
		ALBEDO = mix(ALBEDO, tint, skin * 0.92 * temple);

		float ear = smoothstep(90.0, 96.0, arc) * (1.0 - smoothstep(116.0, 120.0, arc));
		ear *= smoothstep(86.0, 95.0, p.y) * (1.0 - smoothstep(132.0, 142.0, p.y));
		ear *= smoothstep(51.0, 56.0, p.x) * skin;
		if (ear > 0.0) {
			ALBEDO = mix(ALBEDO, ear_colour(vec2(x, y)), 0.92 * ear);
		}
		float features = (1.0 - smoothstep(14.0, 24.0, p.x)) * face;
		ROUGHNESS = mix(ROUGHNESS, 0.89, coverage);
		NORMAL_MAP_DEPTH = 1.0 - 0.60 * coverage - 0.25 * features;
		SPECULAR = mix(0.5, 0.25, coverage);
	}
	if (face > 0.0) {
		ALBEDO = mix(ALBEDO, portrait_colour(x, y), 0.94 * face);
		float nose = (1.0 - smoothstep(9.0, 17.0, x)) * smoothstep(82.0, 93.0, y);
		NORMAL = normalize(mix(NORMAL, facet, face * 0.19 * (1.0 - nose)));

		// Emphasise the broad cheek and nose planes under the sunset key.
		float cheek = min(min(102.0 - y, y - 81.0 - 0.39 * (x - 24.0)),
				min(x - 17.0 + 0.35 * (y - 95.0), 40.0 - x + 0.60 * (y - 97.0)));
		float jaw = min(x - 26.0 - 0.63 * (y - 69.0), 55.0 + 0.98 * x - y);
		float bridge = min(min(122.0 - y, y - 102.0), 3.3 - x - 0.06 * (y - 104.0));
		float profile = min(min(14.5 - x, y - 99.0 - 0.09 * x), x - 4.7 + 0.26 * (y - 100.0));
		float far_side = min(sign(bind_mm.x) * x - 3.0 + 0.20 * (y - 80.0), 104.0 - y);
		ALBEDO *= 1.0 + 0.52 * face * (0.31 * edge(cheek) - 0.23 * edge(jaw)
				+ 0.22 * edge(bridge) - 0.18 * edge(profile));
		ALBEDO *= 1.0 - 0.52 * face * 0.17 * edge(far_side);
	}

	if (detail > 0.0) {
		float grain = portrait_grain(cell);
		ALBEDO *= 1.0 + vec3(0.015, 0.020, 0.019) * grain * detail * coverage;

		float hair = (1.0 - coverage) * (1.0 - smoothstep(0.07, 0.15, ALBEDO.r));
		hair *= smoothstep(65.0, 104.0, p.y);
		if (hair > 0.0) {
			float lock = hair_locks(bind_mm);
			float strength = hair * detail;
			ALBEDO *= 1.0 + (0.069 * grain + 0.143 * lock) * strength;
			ALBEDO += vec3(0.010, 0.0046, 0.0029) * max(lock, 0.0) * strength;
			ROUGHNESS = mix(ROUGHNESS, 0.79 - lock * 0.055, strength);
		}
	}
}
