shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled;
#include "res://shaders/sand_scattering.gdshaderinc"

uniform sampler2D puff : repeat_disable, filter_nearest;
uniform bool align_to_motion = false;
instance uniform float density_scale : hint_range(0.0, 10.0) = 1.0;
instance uniform float camera_clearance = 0.0;
instance uniform bool expanding_wake = false;

varying flat vec2 cloud_offset;
varying flat vec2 sprite_size;
varying flat float wake_blend;

void vertex() {
	// Preserve the emitter's spin, scale curve and world position. Narrow
	// flecks on the hull already have an orientation from their velocity.
	if (!align_to_motion) {
		float c = cos(INSTANCE_CUSTOM.x);
		float s = sin(INSTANCE_CUSTOM.x);
		MODELVIEW_MATRIX[0] = vec4(c, -s, 0.0, 0.0) * length(MODEL_MATRIX[0].xyz);
		MODELVIEW_MATRIX[1] = vec4(s, c, 0.0, 0.0) * length(MODEL_MATRIX[1].xyz);
		MODELVIEW_MATRIX[2] = vec4(0.0, 0.0, 1.0, 0.0);
	}
	cloud_offset = fract(float(INSTANCE_ID) * vec2(0.618034, 0.414214));
	COLOR.rgb = spray_tint(INSTANCE_ID, INSTANCE_CUSTOM.y);
	// The chase camera travels through the lingering wake. Collapse nearby
	// quads before rasterization so they cannot cover the rider or the lens.
	if (camera_clearance > 0.0) {
		float fade = smoothstep(camera_clearance, camera_clearance + 2.0, -MODELVIEW_MATRIX[3].z);
		COLOR.a *= fade;
		VERTEX.xy *= min(1.0, fade * 2.0);
	}
	sprite_size = 2.0 * abs(VERTEX.xy) * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	// Fade off the authored mask as the wake outgrows its 64 texels.
	wake_blend = 0.0;
	if (expanding_wake) {
		float width = float(textureSize(puff, 0).x);
		wake_blend = smoothstep(width, 2.0 * width, sprite_size.x * sand_texels_per_m());
	}
}

float puff_mask(vec2 uv) {
	if (wake_blend <= 0.0) {
		return texture(puff, uv).a;
	}
	// The outline expands, but the turbulence stays at a fixed scale on
	// the snapped sand grid. Keep the centre dense and the rim irregular.
	vec2 p = uv - 0.5;
	float curl = textureLod(sand_noise, cloud_offset.yx + p * sprite_size * 0.065 + vec2(0.37, 0.73), 0.0).r;
	float edge = max(1.0 - 4.0 * dot(p, p), 0.0);
	edge += edge * (1.0 - edge) * (2.0 * smoothstep(0.15, 0.85, curl) - 1.0);
	float mask = 0.81 * edge * edge * edge;
	if (wake_blend >= 1.0) {
		return mask;
	}
	return mix(texture(puff, uv).a, mask, wake_blend);
}

void fragment() {
	// Particle color ramps supply intensity and lifetime fade. The sand
	// itself takes its color from the same palette as airborne dust.
	NORMAL = sand_ambient_normal(VIEW_MATRIX);
	vec2 uv = sand_particle_uv(UV, sprite_size);
	float mask = puff_mask(uv);
	if (align_to_motion) {
		ALBEDO = sand_grain(0.62);
	} else {
		vec4 cloud = sand_cloud(cloud_offset, (uv - 0.5) * sprite_size, COLOR.rgb);
		ALBEDO = cloud.rgb;
		// Fill the shoulders of the authored puff without lifting empty texels.
		mask += 0.32 * (1.0 - wake_blend) * mask * (1.0 - mask);
		mask *= mix(0.30, 1.08, cloud.a);
	}
	float opacity = mask * COLOR.a * density_scale;
	opacity *= soft_depth(SCREEN_UV, VERTEX.z, INV_PROJECTION_MATRIX, align_to_motion ? 0.07 : 0.78);
	ALPHA = sand_opacity * min(opacity, 1.0);
	if (ALPHA <= 0.0) {
		discard;
	}
}
