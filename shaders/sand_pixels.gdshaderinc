#include "res://shaders/vfx_pixels.gdshaderinc"

// Sand uses the 128x128 mip of the shared 512x512 noise. An integer LOD
// keeps nearest samples crisp without changing the source used by smoke.
uniform sampler2D sand_noise : hint_default_black, repeat_enable, filter_nearest_mipmap;

float sand_noise_at(vec2 uv) {
	return textureLod(sand_noise, uv, 2.0).r;
}

// One grid for all sand. A growing cloud gains cells instead of stretching
// them. This finer spacing is specific to sand, including wind ribbons.
const float SAND_TEXELS_PER_M = 48.0;

vec2 sand_flow_uv(vec2 metres) {
	return round(metres * SAND_TEXELS_PER_M) / SAND_TEXELS_PER_M;
}

// Snap around the centre so even a grain smaller than one cell survives.
// The epsilon only guards zero-sized quads at birth and during culling.
vec2 sand_particle_uv(vec2 uv, vec2 size_m) {
	vec2 metres = sand_flow_uv((uv - 0.5) * size_m);
	return clamp(0.5 + metres / max(size_m, vec2(0.00001)), vec2(0.0), vec2(1.0));
}
