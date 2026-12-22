shader_type spatial;
render_mode unshaded, depth_draw_never;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"
instance uniform float length_m = 1.05;
// The capsule's -Y end leads. Keep a small hot tip at the game's pixel scale.
void vertex() {
	float metres_per_pixel = -2.0 * MODELVIEW_MATRIX[3].z / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float width = clamp(metres_per_pixel / 0.045, 1.0, 2.0);
	VERTEX.xz *= width * mix(0.22, 1.0, smoothstep(0.14, 0.64, UV.y));
}

void fragment() {
	float y = vfx_uv(UV, vec2(length_m), VFX_FINE_TEXELS_PER_M).y;
	float tip = smoothstep(0.57, 0.77, y);
	ALBEDO = mix(VFX_TRAIL * vec3(1.55, 0.44, 0.055), vec3(3.4, 2.45, 1.05), tip);
	ALPHA = smoothstep(0.12, 0.54, y);
}
