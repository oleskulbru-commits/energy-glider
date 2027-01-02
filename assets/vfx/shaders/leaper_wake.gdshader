shader_type spatial;
render_mode vertex_lighting, specular_disabled, shadows_disabled, blend_mix, cull_disabled, depth_draw_never, skip_vertex_transform;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
varying float half_width;

// UV runs from body to tail and -1 to 1 across. UV2 carries strand index and strength.
void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 tangent = mat3(MODELVIEW_MATRIX) * NORMAL;
	vec3 side = cross(center, tangent);
	side /= max(length(side), 0.0001);
	// Allow a few pixels for the wake even at the far end of a leap.
	float pixel_size = -2.0 * center.z / (VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1]);
	bool main_trail = UV2.x < 0.5;
	float width = main_trail ? 0.46 : 0.30;
	width = max(width, min(0.85, pixel_size * 4.0));
	// Collapse the transparent tail, especially on the shorter claw trails.
	UV.x *= main_trail ? 1.18 : 1.62;
	width *= 1.0 - smoothstep(0.86, 1.0, UV.x);
	half_width = width;
	VERTEX = center + side * UV.y * width;

	// Take the sky fill on both faces, independent of ribbon orientation.
	NORMAL = VIEW_MATRIX[1].xyz;
}

void fragment() {
	bool main_trail = UV2.x < 0.5;
	float along = UV.x;
	float phase = along * 14.0 - TIME * 12.0 + UV2.x * 2.4;
	float curl = sin(phase) + 0.40 * sin(phase * 2.3);
	float spread = smoothstep(0.0, 0.85, along);
	float across = UV.y + curl * (0.025 + 0.14 * spread);
	float cell = vfx_offset(vec2(across), vec2(half_width), VFX_FINE_TEXELS_PER_M).x;

	// Two sheets of condensation peel apart and break up as the wake disperses.
	float gap = 0.075 + spread * 0.31;
	float aa = min(0.20, fwidth(across) * 0.5);
	float rim = 1.0 - smoothstep(0.0, 0.15 + aa, abs(cell - gap));
	float slip = 1.0 - smoothstep(0.0, 0.11 + aa, abs(cell + gap + 0.07 * curl));
	float haze = 1.0 - smoothstep(0.0, 0.36 + 0.32 * spread, abs(across));
	float drift = 0.5 + 0.5 * sin(phase * 1.6 + curl);
	float density = rim * (0.36 + 0.24 * drift) + slip * (0.42 - 0.26 * drift) + haze * 0.13;
	float fade = smoothstep(0.0, 0.08, along) * (1.0 - smoothstep(0.04, 1.0, along));

	// A shaded inner edge keeps the wake readable against pale sky.
	ALBEDO = mix(vec3(0.72, 0.82, 0.86), vec3(0.09, 0.15, 0.19), slip * (1.0 - rim));
	// Retain a faint cue against the night sky, well below the bloom threshold.
	EMISSION = ALBEDO * 0.065;
	ALPHA = VFX_TRAIL * UV2.y * (main_trail ? 1.0 : 0.73) * fade * density;
}
