shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

uniform sampler3D billows : repeat_enable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec3 bounds;
uniform float wake;
uniform float age;
uniform float immersion;
uniform float core_tint = 0.0;
uniform float intensity = 1.0;
uniform bool wrath = false;
uniform float opening = 0.0;
uniform float opening_z;
uniform float passage_clear = 0.0;
uniform vec3 discharge;
uniform float flash;

void vertex() {
	// The back faces only provide ray coverage. Keep them inside clip depth
	// even when the far side of a long storm exceeds the camera's far plane.
	// The fragment shader still clips dust against real terrain depth.
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z = 0.5 * POSITION.w;
}

// Local +X is the advancing face. Wind scours the ground, curls upward
// against the front, and rolls over the crest into the storm's wake.
float dust_field(vec3 p) {
	float y = p.y + 255.0;
	float foot = 1.0 - smoothstep(20.0, 190.0, y);
	float crown = smoothstep(230.0, 520.0, y);
	vec3 q = p + vec3(age * 6.0, -age * 16.0, age * 5.0);
	q.x += 43.0 * sin(y * 0.018 - age * 0.34 + p.z * 0.007);
	float broad = textureLod(billows, q * vec3(0.00115, 0.00095, 0.00072), 0.0).r - 0.5;
	q += vec3(46.0, 105.0, 64.0) * broad;
	float curl = textureLod(billows, q * 0.0032 + vec3(0.0, -age * 0.018, 0.0), 0.0).r - 0.5;
	float grit = textureLod(billows, q * 0.0105 + curl * 0.14, 0.0).r - 0.5;
	float turbulence = broad * 325.0 + curl * 116.0 + grit * 39.0;
	float front = 125.0 + foot * 116.0 - crown * 134.0 + turbulence - p.x;
	float top = 439.0 + 42.0 * sin(p.z * 0.006 + 0.6) + turbulence * 0.89 - y;
	float edge = min(front, top);
	edge = min(edge, p.x + wake + turbulence * 0.45);
	edge = min(edge, bounds.z - abs(p.z) - 80.0 + turbulence * 0.32);
	return smoothstep(-42.0, 72.0, edge) * clamp(0.64 + broad + curl * 0.65 + grit * 0.6, 0.08, 1.0);
}

// A hairline of light races up the wall before the two edges pull apart.
vec3 grace_light(vec3 p, float density) {
	float height = max(0.0, p.y + 255.0);
	float tip = smoothstep(0.0, 0.55, opening) * 365.0;
	float reach = smoothstep(height - 12.0, height + 42.0, tip) * (1.0 - smoothstep(215.0, 360.0, height));
	float spread = smoothstep(0.12, 1.0, opening - height * 0.00055);
	float taper = 1.0 - smoothstep(60.0, 360.0, height);
	float drift = sin(height * 0.039 - age * 1.6) * 2.4 + sin(height * 0.013 + age) * 3.2;
	float z = abs(p.z - opening_z - drift * (1.0 - taper * 0.75));
	float width = 2.0 + spread * taper * (25.0 + 4.0 * sin(height * 0.022 - age));
	float edge = abs(z - width + (density - 0.5) * 7.0);
	float silk = 0.5 + 0.5 * sin(edge * 0.75 + height * 0.11 - age * 6.0);
	float rim = exp(-edge * 0.18) * (2.0 + silk * 3.0);
	float glow = exp(-edge * 0.035) * (0.55 + density);
	float core = 1.0 - smoothstep(width - 3.0, width + 3.0, z);
	return reach * smoothstep(0.0, 0.12, opening) * smoothstep(-85.0, 100.0, p.x)
		* (vec3(1.0, 0.96, 0.86) * (core * 2.2 + rim) + vec3(1.0, 0.56, 0.16) * glow);
}

float grace_sparks(vec2 uv, float seed) {
	uv += vec2(sin(uv.y * 0.35 + age + seed) * 0.6, -age * seed);
	vec2 cell = floor(uv);
	vec2 offset = fract(sin(vec2(dot(cell, vec2(13.1, 71.7)), dot(cell, vec2(89.2, 17.3)))) * 4375.3);
	vec2 d = fract(uv) - (0.2 + 0.6 * offset);
	d.x *= 1.8;
	float twinkle = smoothstep(0.05, 0.98, sin(age * 4.0 + offset.x * 38.0));
	return twinkle * (1.0 - smoothstep(0.02, 0.19, length(d)));
}

void fragment() {
	// Clip each view ray against both the moving volume and opaque dunes.
	mat3 to_local = transpose(mat3(MODEL_MATRIX));
	vec3 origin = to_local * (CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
	vec3 ray = to_local * (mat3(INV_VIEW_MATRIX) * normalize(VERTEX));
	vec3 inv_ray = 1.0 / (ray + vec3(0.000001));
	vec3 a = (-bounds - origin) * inv_ray;
	// Extra storm depth extends behind the front. Skip empty space ahead of it.
	vec3 b = (vec3(620.0, bounds.yz) - origin) * inv_ray;
	vec3 entry = min(a, b);
	vec3 exit_at = max(a, b);
	float start = max(0.0, max(entry.x, max(entry.y, entry.z)));
	float end = min(exit_at.x, min(exit_at.y, exit_at.z));
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_distance = length(scene.xyz) / max(scene.w, 0.000001);
	// Distant dunes rise to camera height and fade into the sky at the rim.
	// Let dust show through that haze, retaining full depth occlusion nearby.
	float rim = smoothstep(1150.0, 1750.0, scene_distance);
	float horizon = rim * smoothstep(1050.0, 1800.0, start);
	float behind = smoothstep(0.0, 180.0, start - scene_distance);
	if (depth > 0.0) {
		end = min(end, scene_distance + horizon * 4800.0);
	}
	if (end <= start) { discard; }

	float jitter = fract(52.982 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711, 0.00584))));
	float stride = clamp((end - start) / 38.0, 4.0, 60.0);
	float t = start + stride * (0.25 + 0.5 * jitter);
	float transmittance = 1.0;
	vec3 color = vec3(0.0);
	for (int i = 0; i < 46; i++) {
		if (immersion >= 1.0) { break; }
		if (t >= end || transmittance < 0.015) { break; }
		vec3 p = origin + ray * t;
		float density = dust_field(p);
		float step_m = stride * (density > 0.001 ? 0.54 : 1.0);
		if (density > 0.001) {
			float h = smoothstep(-245.0, 275.0, p.y);
			float light = dust_field(p + vec3(22.0, 50.0, -25.0));
			float sun = clamp(0.06 + 0.42 * h + 0.87 * (density - light), 0.0, 1.0);
			vec3 shade = mix(vec3(0.061, 0.018, 0.018), vec3(0.23, 0.059, 0.023), h);
			vec3 dust = mix(shade, vec3(0.98, 0.32, 0.092), sun * sun);
			dust += vec3(0.54, 0.26, 0.097) * h * h * (1.0 - density) * (1.0 - light);
			if (wrath) {
				dust = dust * vec3(0.22, 0.29, 0.41) + vec3(0.011, 0.012, 0.019);
				vec3 d = (p - discharge) / vec3(310.0, 180.0, 250.0);
				dust += vec3(0.42, 0.52, 1.0) * flash * exp(-dot(d,d)) * (1.2 - density);
				if (opening > 0.0 && abs(p.z - opening_z) < 175.0 && p.x > -85.0) {
					dust += grace_light(p, density);
				}
			}
			float opacity = 1.0 - exp(-density * min(step_m, end - t) * 0.028);
			color += transmittance * opacity * dust;
			transmittance *= 1.0 - opacity;
		}
		t += step_m;
	}
	float alpha = 1.0 - transmittance;
	vec3 lit = color / max(alpha, 0.001);
	vec3 outer = mix(lit, vec3(0.52, 0.29, 0.23), 0.42 * smoothstep(50.0, 2200.0, start));
	// Inside, lose contrast with distance in every direction. Leave nearby grit visible.
	vec3 haze = mix(vec3(0.56, 0.32, 0.13), vec3(0.46, 0.12, 0.028), core_tint) * (1.0 + 0.14 * ray.y);
	float veil = smoothstep(6.0, 38.0, scene_distance);
	if (wrath) {
		outer = mix(lit, vec3(0.21, 0.155, 0.15), 0.32 * smoothstep(50.0, 2200.0, start));
		if (opening > 0.0 && ray.x < -0.01) {
			float t_face = (310.0 - origin.x) / ray.x;
			vec2 face = origin.zy + ray.zy * t_face - vec2(opening_z, -255.0);
			if (t_face > 0.0 && t_face < scene_distance && abs(face.x) < 125.0) {
				float band = 1.0 - smoothstep(0.0, 90.0, abs(abs(face.x) - 36.0));
				float sparks = grace_sparks(face / 8.0, 2.2) + grace_sparks(face / 13.0, 1.1);
				outer += vec3(5.0, 3.2, 1.1) * sparks * band * smoothstep(0.2, 0.8, opening)
					* (1.0 - smoothstep(60.0, 260.0, face.y)) * smoothstep(0.0, 90.0, t_face);
			}
		}
		haze = mix(vec3(0.30, 0.17, 0.075), vec3(0.245, 0.06, 0.016), core_tint) * (1.0 + 0.16 * ray.y);
		float facing = max(0.0, dot(ray, normalize(discharge - origin)));
		haze += vec3(0.23, 0.29, 0.5) * flash * (0.12 + facing * facing);
		veil = smoothstep(5.0, 24.0, scene_distance);
		veil = mix(veil, smoothstep(20.0, 210.0, scene_distance), passage_clear);
		haze = mix(haze, vec3(0.135, 0.125, 0.12), passage_clear);
		alpha *= 1.0 - passage_clear;
	}
	ALPHA = mix(alpha, veil, immersion);
	ALBEDO = mix(outer * alpha, haze * veil, immersion) / max(ALPHA, 0.001);
	float ground_fade = smoothstep(-0.088, -0.035, ray.y);
	ALPHA *= intensity * mix(1.0, ground_fade, horizon) * mix(1.0, rim, behind);
}
