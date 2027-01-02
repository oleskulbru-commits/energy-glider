#include "res://shaders/vfx_pixels.gdshaderinc"

// Pattern resolution is independent of the world-space grid. Large wind
// sheets need the full 512px pattern even at the normal gameplay spacing.
uniform sampler2D sand_noise : hint_default_black, repeat_enable, filter_nearest_mipmap;
uniform bool full_resolution_noise = false;
uniform float close_up_texels_per_m = 0.0;

float sand_noise_at(vec2 uv) {
	return textureLod(sand_noise, uv, full_resolution_noise ? 0.0 : 2.0).r;
}

// A growing cloud gains cells instead of stretching them.
const float SAND_TEXELS_PER_M = 48.0;

float sand_texels_per_m() {
	return max(SAND_TEXELS_PER_M, close_up_texels_per_m);
}

vec2 sand_flow_uv(vec2 metres) {
	float grid = sand_texels_per_m();
	return round(metres * grid) / grid;
}

// Snap around the centre so even a grain smaller than one cell survives.
// The epsilon only guards zero-sized quads at birth and during culling.
vec2 sand_particle_uv(vec2 uv, vec2 size_m) {
	vec2 metres = sand_flow_uv((uv - 0.5) * size_m);
	return clamp(0.5 + metres / max(size_m, vec2(0.00001)), vec2(0.0), vec2(1.0));
}
