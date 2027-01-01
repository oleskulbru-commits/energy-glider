shader_type spatial;

#include "res://shaders/texel_density.gdshaderinc"
#include "res://shaders/test/fractured_haze.gdshaderinc"

uniform sampler2D steel : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D weathering : repeat_enable, filter_nearest;
varying vec3 position;
varying vec4 indirect;

void vertex() {
	position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Flat faces keep an orthonormal projection even on the tilted deck.
	vec3 axis = abs(NORMAL.x) < 0.9 ? vec3(1., 0., 0.) : vec3(0., 0., 1.);
	vec3 v = normalize(cross(NORMAL, axis));
	vec3 u = cross(v, NORMAL);
	UV = vec2(dot(VERTEX, u), dot(VERTEX, v)) * (PROP_TEXELS_PER_M / float(textureSize(steel, 0).x));

	// Sky, retaining wall, opposite bank and the deep cut. The two exposed
	// faces of a fissure catch the sun at different times of day.
	vec4 transfer = CUSTOM0 * CUSTOM0;
	// The clock reuses the sun above the horizon for cool moonlight.
	float day = smoothstep(-0.065, 0.24, fault_sun.y) * smoothstep(0.16, 0.48, atmosphere.r);
	float facing = dot(fault_sun, MODEL_MATRIX[2].xyz);
	float rock = transfer.g * (0.55 + 0.62 * max(-facing, 0.0))
			+ transfer.b * (0.72 + 0.54 * max(facing, 0.0)) + transfer.a * 0.38;
	indirect.rgb = vec3(0.48, 0.65, 0.91) * transfer.r * mix(0.032, 0.235, day);
	indirect.rgb += vec3(0.94, 0.235, 0.073) * rock * day;
	indirect.a = clamp(0.09 + transfer.r + 0.32 * rock, 0.09, 1.0);
}

void fragment() {
	vec3 grain = texture(steel, UV).rgb;
	float rust = smoothstep(0.04, 0.19, grain.r - grain.b) * min(COLOR.a * 1.8, 1.0);
	float upward = max(0.0, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y);
	float grit = upward * smoothstep(0.22, 0.68, grain.r);
	vec3 paint = mix(COLOR.rgb, vec3(0.29, 0.069, 0.022), rust);
	ALBEDO = mix(paint * (0.53 + 0.84 * grain), vec3(0.44, 0.16, 0.071), 0.43 * grit);
	ROUGHNESS = 0.59 + 0.32 * max(rust, grit);
	METALLIC = COLOR.a * 0.56 * (1.0 - max(rust, grit));
	AO = indirect.a;
	EMISSION = ALBEDO * indirect.rgb;
	// Only the recessed glass on surviving route gauges has zero metal.
	// A passive light strip needs no omni lights or extra material passes.
	if (COLOR.a < 0.002) {
		EMISSION += COLOR.rgb * mix(1.65, 3.2, smoothstep(0.09, 0.50, atmosphere.r));
	}
	FOG = fault_dust(CAMERA_POSITION_WORLD, position, max(0.0, MODEL_MATRIX[3].y - position.y), weathering);
}
