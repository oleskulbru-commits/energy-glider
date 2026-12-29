shader_type spatial;

#include "glider_dust.gdshaderinc"

// Local pixels on a virtual display just behind the curved mirror.
uniform vec4 phosphor : source_color = vec4(0.54, 1.0, 0.83, 1.0);

varying vec2 field;
varying vec2 attitude;
varying float side;

void vertex() {
	side = sign(VERTEX.x);
	vec3 view_pos = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 eye = normalize(-view_pos * mat3(MODELVIEW_MATRIX));
	field = (VERTEX.xy - vec2(side * 0.183, 9.772)) * 282.0 - eye.xy * 5.0;
	vec3 up = normalize(vec3(0.0, 1.0, 0.0) * mat3(MODEL_MATRIX));
	attitude = up.xz;
}

float bar(vec2 p, vec2 extent) {
	vec2 d = abs(p) - extent;
	return 1.0 - smoothstep(-0.28, 0.73, max(d.x, d.y));
}

float instruments(vec2 xy) {
	vec2 p = floor(xy + 0.5);
	vec2 a = abs(p);
	float ink;
	if (side > 0.0) {
		// Match the sight's open diamond, centre dot and inward chevrons.
		float diamond = step(abs(a.x + a.y - 6.0), 0.45) * step(1.9, abs(a.x - a.y));
		float arrows = step(abs(a.x - a.y - 10.0), 0.45) * step(a.y, 3.0);
		ink = max(diamond, arrows) + 1.6 * step(max(a.x, a.y), 0.55);
	} else {
		// The pitch ladder stays level as the rider banks.
		vec2 ladder = vec2(xy.x, xy.y + attitude.x * xy.x + attitude.y * 16.0);
		vec2 r = abs(floor(ladder + 0.5));
		ink = 0.88 * bar(r - vec2(11.0, 0.0), vec2(5.0, 0.18));
		ink += 0.8 * bar(r - vec2(6.0, 1.0), vec2(0.3, 1.0));
		ink += 0.48 * bar(r - vec2(8.0, 6.0), vec2(2.0, 0.22));
		ink += step(abs(a.x - p.y - 2.0), 0.4) * step(a.x, 2.0);
	}

	float ticks = bar(vec2(a.x - 22.0, mod(p.y + 2.0, 4.0) - 2.0), vec2(1.2, 0.16));
	float sweep = 0.5 + 0.5 * sin(p.y * 0.25 - TIME * 2.25);
	ink += ticks * step(a.y, 10.0) * (0.16 + 0.4 * sweep);
	ink += 0.34 * bar(p - vec2(0.0, 15.0), vec2(15.0, 0.12)) * step(mod(p.x + 1.0, 4.0), 1.0);
	ink += 0.83 * bar(p - vec2(-4.0 * side, 15.0), vec2(0.15, 1.25));
	ink += bar(p - vec2(13.0 * side, -14.0), vec2(6.0, 0.48)) * step(mod(p.x, 3.0), 1.0) * (0.3 + 0.13 * sweep);
	return ink;
}

void fragment() {
	// The existing sky provides the mirror lighting. Shape the reflection
	// with a low dune silhouette in world space, without a second camera.
	vec3 ray = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, normalize(NORMAL));
	float ridge = 0.029 * sin(7.0 * ray.x + 5.0 * ray.z) + 0.012 * sin(16.0 * ray.z - 11.0 * ray.x)
			+ 0.007 * sin(29.0 * ray.x + 17.0 * ray.z);
	float h = ray.y - ridge;
	float land = 0.065 + 0.084 * smoothstep(-0.32, 0.0, h);
	float sky = 0.22 + 0.32 * (1.0 - smoothstep(0.0, 0.38, h));
	float light = mix(land, sky, smoothstep(-0.006, 0.009, h));
	light += 0.23 * (1.0 - smoothstep(0.002, 0.023, abs(h - 0.016)));

	float edge = smoothstep(0.77, 1.04, UV.x);
	float dust = exposure * edge;
	ALBEDO = mix(vec3(0.72, 0.5, 0.33) * light * (1.0 - 0.74 * edge), settled_sand(), dust * 0.35);
	METALLIC = 0.98 - dust * 0.55;
	ROUGHNESS = 0.11 + 0.13 * edge + 0.47 * dust;

	// Fade the markings before they turn into flickering subpixel dots.
	float detail = 1.0 - smoothstep(0.95, 3.6, length(fwidth(field)));
	float ink = detail > 0.0 ? instruments(field) * detail : 0.0;
	float glow = mix(0.034, 0.012, detail);
	EMISSION = phosphor.rgb * (0.82 * ink + glow) * (1.0 - smoothstep(0.70, 1.0, UV.x));
}
