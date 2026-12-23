shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
varying float half_width;
// UV runs from body to tail and -1 to 1 across. UV2 carries strand index and strength.
void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 tangent = mat3(MODELVIEW_MATRIX) * NORMAL;
	vec3 side = cross(center, tangent);
	side /= max(length(side), 0.0001);
	// Keep the narrow core legible as a leaper approaches from across the dunes.
	float pixel_size = -2.0 * center.z / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]);
	float width = UV2.x < 0.5 ? 0.38 : 0.23;
	width = max(width, min(0.85, pixel_size * 4.0));
	half_width = width;
	VERTEX = center + side * UV.y * width;
}

void fragment() {
	bool main_trail = UV2.x < 0.5;
	float along = UV.x * (main_trail ? 1.0 : 1.45);
	float flow = 16.0 * along - 9.0 * TIME + UV2.x * 2.4;
	float curl = sin(flow) + 0.42 * sin(flow * 2.7);
	float across = UV.y + curl * along * 0.17;
	float taper = 1.0 - smoothstep(0.0, 1.0, along);
	float radius = abs(across) / (0.16 + 0.84 * taper);
	float aa = min(0.24, fwidth(radius) * 0.5);
	float snapped_across = vfx_offset(vec2(across), vec2(half_width), VFX_FINE_TEXELS_PER_M).x;
	float core = 1.0 - smoothstep(0.025 - aa, 0.16 + aa, abs(snapped_across) / (0.16 + 0.84 * taper));
	float glow = 1.0 - smoothstep(0.0, 0.8, radius);
	float edge = abs(abs(across) - (0.3 + 0.12 * curl));
	float wisp = (1.0 - smoothstep(0.0, 0.055, edge)) * smoothstep(0.05, 0.28, along);

	// Short drifting flecks in the outer wake, without a second particle system.
	float cell = along * 12.0 - TIME * 5.0 + UV2.x;
	float seed = fract(sin(floor(cell) * 78.23 + UV2.x) * 423.17);
	float offset = (0.38 + 0.43 * seed) * sign(seed - 0.5);
	float fleck = length(vec2((fract(cell) - 0.5) * 0.42, UV.y - offset));
	float spark = (1.0 - smoothstep(0.0, 0.06, fleck)) * smoothstep(0.02, 0.24, along);

	vec3 ember = mix(vec3(2.5, 0.50, 0.045), vec3(1.0, 0.085, 0.02), min(along, 1.0));
	vec3 gold = vec3(5.0, 2.35, 0.66);
	ALBEDO = mix(ember, gold, max(core * taper, spark));
	float strength = UV2.y * (main_trail ? 1.0 : 0.75);
	ALPHA = strength * taper * smoothstep(0.0, 0.025, along)
		* min(1.0, core + VFX_TRAIL * (glow * glow * 0.5 + wisp * 0.7) + VFX_IMPACT * spark);
}
