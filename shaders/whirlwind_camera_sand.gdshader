shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float elapsed;
uniform float intensity;
varying vec4 sand;
varying flat float cloud;

void vertex() {
	float id = float(INSTANCE_ID) + 1.0;
	vec4 seed = fract(sin(id * vec4(1.17, 7.37, 3.61, 5.43)) * 17391.23);
	cloud = float(INSTANCE_ID < 38);
	float age = fract(seed.x + elapsed * mix(1.7, 3.8, seed.y) * (1.0 - cloud * 0.52));
	// Camera-local trajectories sweep past the lens as the rider tumbles.
	float a = TAU * seed.z + age * (0.8 + 1.4 * seed.w);
	vec2 radial = vec2(cos(a), sin(a));
	float radius = mix(0.5, 3.8, seed.y);
	float depth = mix(7.0, 0.32, age);
	vec2 p = radial * radius + vec2(1.7 * (age - 0.5), age - 0.5);
	vec2 sweep = vec2(-radial.y, radial.x) * radius * (0.8 + 1.4 * seed.w);
	vec2 velocity = sweep + vec2(1.7, 1.0) + p * (6.68 / depth);
	vec2 axis = velocity / max(length(velocity), 0.001);
	vec2 size = vec2(0.05 + 0.014 * length(velocity), 0.012 + seed.w * 0.036);
	size = mix(size, vec2(3.8, 1.7) * (0.7 + seed.w), cloud);
	vec2 corner = mat2(axis, vec2(-axis.y, axis.x)) * (VERTEX.xy * size);
	VERTEX = vec3(p + corner, -depth);
	float fade = smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(0.83, 1.0, age));
	// Keep the centre readable even when the funnel fills the camera.
	float edge = smoothstep(0.04, 0.42, length(p) / depth);
	vec3 tint = mix(vec3(0.24, 0.069, 0.018), vec3(1.0, 0.71, 0.33), seed.w);
	sand = vec4(tint, intensity * fade * mix(0.25, 1.0, edge) * mix(0.95, 0.18, cloud));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = dot(p, p);
	float mask = 1.0 - smoothstep(0.04, 1.0, radius);
	ALBEDO = sand.rgb;
	ALPHA = sand.a * mix(mask, mask * mask, cloud);
}
