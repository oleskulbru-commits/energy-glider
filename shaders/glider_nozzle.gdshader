shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, skip_vertex_transform;
#include "res://shaders/vfx_pixels.gdshaderinc"
#include "res://shaders/vfx_intensity.gdshaderinc"

uniform sampler2D turbulence : filter_nearest, repeat_enable;
// Throttle, ignition pulse, visibility, unpaused time.
uniform vec4 drive = vec4(0.0, 0.0, 1.0, 0.0);
// Time of throttle engagement and motion strength. The pilot keeps its own clock.
uniform vec2 cruise = vec2(0.0);
varying vec3 local;
varying vec3 ray;
varying flat vec2 size_m;
varying float surge;

float pressure(vec2 phase, float along) {
	return dot(sin(phase - vec2(2.1, 3.4) * along), vec2(0.66, 0.34));
}

void vertex() {
	// Work in metres along the same +Y axis as the boost jet. The socket
	// inherits the imported glider's centimetre scale and its banking.
	vec3 mount = MODELVIEW_MATRIX[3].xyz;
	mat3 frame = mat3(normalize(MODELVIEW_MATRIX[0].xyz),
		normalize(MODELVIEW_MATRIX[1].xyz), normalize(MODELVIEW_MATRIX[2].xyz));
	float t = drive.w;
	float breath = sin(t * 3.4) * 0.15 + sin(t * 7.7) * 0.06;
	float flutter = sin(t * 24.0) * 0.043 + sin(t * 35.0) * 0.025;
	// Ease into a slower, smaller pressure wave once the ignition pulse has finished.
	float burn = drive.x * cruise.y * smoothstep(0.30, 0.45, t - cruise.x);
	vec2 phase = vec2(17.0 * t + 1.15 * sin(t * 6.5), 33.0 * t);
	flutter = mix(flutter, 0.083 * pressure(phase, 1.0), burn);
	float width = 0.054 + 0.014 * drive.x + 0.004 * drive.y;
	float reach = 0.056 * (1.0 + breath) + 0.42 * drive.x * (1.0 + flutter) + 0.21 * drive.y;
	size_m = vec2(width, reach);
	float along = VERTEX.y + 0.5;
	// Pin the first 10 cm inside the ring. Only the hot tail can move within the sleeve.
	local = vec3(VERTEX.x * 0.072, along * reach, VERTEX.z * 0.072);
	ray = local + mount * frame;
	float free_jet = burn * smoothstep(0.10, 0.30, local.y);
	surge = free_jet * pressure(phase, along);
	vec2 drift = sin(vec2(phase.x + 1.3, 11.0 * t) - vec2(2.1, 4.2) * along);
	drift *= 0.009 * free_jet * along * along;
	VERTEX = mount + frame * (local + vec3(drift.x, 0.0, drift.y));
}

void fragment() {
	// The hot gas stays round even when looking straight down the nozzle.
	// Sample the closest point in a stretched volume once per pixel.
	vec3 stretch = vec3(1.0, size_m.x / size_m.y, 1.0);
	vec3 axis = ray * stretch;
	vec3 origin = vec3(0.0, size_m.y * 0.10, 0.0);
	vec3 p = local - ray * (dot((local - origin) * stretch, axis) / max(dot(axis, axis), 0.000001));
	vec2 cell = vfx_offset(vec2(length(p.xz), p.y), vec2(1.0), VFX_FINE_TEXELS_PER_M * 2.0);
	float s = cell.y / size_m.y;
	float t = drive.w;
	float noise = texture(turbulence, vec2(p.x + p.z, cell.y - t * 1.75) * vec2(3.1, 1.35)).r - 0.5;
	float radius = 2.0 * cell.x / size_m.x;
	float taper = smoothstep(0.16, 0.92, s);
	float edge = radius + taper * (0.72 + 1.20 * noise - 0.26 * surge);
	float tip = s + taper * (noise * 0.4 - 0.09 * surge);
	float gas = (1.0 - smoothstep(0.14, 1.0, edge)) * (1.0 - smoothstep(0.30, 0.92, tip));
	gas *= smoothstep(-0.025, 0.012, p.y);
	// One faint moving compression band. Boost has a full train of shock diamonds.
	float band = 1.0 - smoothstep(0.0, 0.105, abs(s - 0.41 + noise * 0.05 - 0.045 * surge) + 0.10 * radius);
	float heat = (1.0 - smoothstep(0.04, 0.48, radius + s)) + band * (0.16 + drive.y + 0.13 * surge);
	vec3 colour = mix(vec3(1.65, 0.23, 0.033), vec3(2.65, 1.44, 0.68), clamp(heat, 0.0, 1.0));
	float ember = 0.46 + 0.14 * sin(t * 3.4) + 0.052 * sin(t * 7.7);
	colour *= gas * (mix(ember, 0.86, drive.x) + 0.48 * drive.y) * VFX_TRAIL;

	// Local amber spill dies inside the lip. No idle light or ground pool.
	vec3 source = local - vec3(0.0, 0.021, 0.0);
	vec3 closest = source - ray * (dot(source, ray) / max(dot(ray, ray), 0.000001));
	float r = length(closest);
	float glow = 1.0 - smoothstep(0.012, 0.035, r);
	colour += vec3(1.0, 0.19, 0.016) * glow * (ember + 0.74 * drive.y) * VFX_RESIDUAL;
	ALBEDO = colour;
	ALPHA = drive.z * smoothstep(0.18, 0.60, -VERTEX.z);
}
