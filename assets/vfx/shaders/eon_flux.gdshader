shader_type spatial;
render_mode unshaded;

#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://assets/vfx/shaders/eon_pulse.gdshaderinc"

uniform sampler2D grain : filter_nearest, repeat_enable;
const float HEART_RADIANCE = 2.0;
instance uniform float integrity : instance_index(0) = 1.0;
instance uniform float harvest : instance_index(1) = 0.0;
varying vec3 local;
varying vec2 heart_plane;
varying float pulse;
varying float sheen;
varying flat float tissue;

void vertex() {
	// The GLB stores separate face groups for pearl, gold and the upper vessels.
	tissue = floor(UV.x);
	local = VERTEX;
	pulse = eon_beat(TIME - VERTEX.y * 0.085);
	vec3 eye = normalize(CAMERA_POSITION_WORLD - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	vec3 sky = reflect(-eye, mat3(MODEL_MATRIX) * NORMAL);
	sheen = 0.5 + 0.5 * sky.y;
	heart_plane = (mat3(MODELVIEW_MATRIX) * VERTEX).xy;
	float beat = eon_beat(TIME);
	VERTEX *= vec3(1.0 + beat * 0.065, 1.0 - beat * 0.045, 1.0 + beat * 0.065);
	VERTEX.y += 0.058 * sin(TIME * 2.29) + beat * 0.043;
	VERTEX *= 1.0 - smoothstep(0.14, 1.0, harvest);
}

void fragment() {
	vec3 p = round(local * VFX_FINE_TEXELS_PER_M) / VFX_FINE_TEXELS_PER_M;
	vec2 pos = vec2(p.x + p.z * 0.71, p.y - p.z * 0.31);
	float n = texture(grain, pos * 0.39).r;
	float edge = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.0);
	vec3 gold = vec3(1.0, 0.45, 0.05);
	vec3 light;
	if (tissue == 2.0) {
		// Dark amber edges separate the raised gold veins from the nacre.
		float flow = (0.28 + 0.72 * integrity) * (0.36 + 2.65 * pulse);
		light = COLOR.rgb * vec3(1.0, 0.64, 0.32) * (0.08 + 0.44 * sheen * sheen + flow * (0.67 - UV.y * 0.50));
		light += gold * smoothstep(0.93, 1.0, sheen) * 0.94;
	} else {
		float strata = texture(grain, pos * 0.88 + n * 0.17).r;
		float cell = smoothstep(0.67, 0.85, strata) + 0.4 * smoothstep(0.45, 0.72, n);
		vec2 q = heart_plane;
		q.x += 0.20 * q.y;
		q += (vec2(n, strata) - 0.5) * 0.13;
		float r = length(q * vec2(1.28, 0.84));
		float fire = exp(-r * 5.7) * (1.0 - edge) * (0.4 + 0.6 * integrity + 1.45 * pulse);
		float seed = exp(-length(q * vec2(2.4, 0.98)) * 7.0);
		vec3 pearl = mix(vec3(0.115, 0.14, 0.225), vec3(1.5, 1.57, 1.69), sheen * sheen);
		light = COLOR.rgb * pearl * (0.56 + n * 0.56 + 0.41 * cell);
		light += vec3(0.65, 0.715, 0.79) * smoothstep(0.86, 1.0, sheen);
		light += gold * (edge * 0.61 + pulse * 0.16);
		light += vec3(1.0, 0.30, 0.005) * fire * (5.0 + cell) + vec3(8.0, 5.6, 1.8) * seed;
	}
	ALBEDO = HEART_RADIANCE * light + vec3(4.7, 2.92, 0.66) * harvest * harvest;
}
