// Each ground mark or targeting texel spans two terrain texels per axis.
const float VFX_TEXELS_PER_M = 12.8;
// Smoke, fire, liquid and exhaust share the coarser grid. Use the fine
// grid for thin emissive details such as sparks and tracer cores.
const float VFX_SOFT_TEXELS_PER_M = 24.0;
const float VFX_FINE_TEXELS_PER_M = 48.0;

// A centre sample keeps the tip of a tracer or a tiny puff from vanishing.
// Scale around it so expanding effects don't jump by half a cell.
vec2 vfx_offset(vec2 offset, vec2 metres_per_unit, float texels_per_m) {
	vec2 density = max(metres_per_unit * texels_per_m, vec2(5.0));
	return round(offset * density) / density;
}

vec2 vfx_uv(vec2 uv, vec2 size_m, float texels_per_m) {
	return clamp(0.5 + vfx_offset(uv - 0.5, size_m, texels_per_m), vec2(0.0), vec2(1.0));
}

vec2 vfx_offset(vec2 offset, vec2 metres_per_unit) {
	return vfx_offset(offset, metres_per_unit, VFX_TEXELS_PER_M);
}

vec2 vfx_uv(vec2 uv, vec2 size_m) {
	return vfx_uv(uv, size_m, VFX_TEXELS_PER_M);
}
