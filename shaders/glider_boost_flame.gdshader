shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, skip_vertex_transform;
#include "res://shaders/vfx_pixels.gdshaderinc"

const float FLAME_TEXELS_PER_M = VFX_FINE_TEXELS_PER_M * 1.25;
const float CORE_AT = 0.18;
const float AXIAL_SCALE = 0.65;
const float NOZZLE_DEPTH = 0.10;
const float SURGE_TRAVEL_SEC = 0.11;

uniform sampler2D turbulence : filter_nearest, repeat_enable;
uniform sampler2D boost_frame : filter_nearest, repeat_enable;
// Extension, ignition pulse, presentation and elapsed seconds.
uniform vec4 drive = vec4(1.0, 0.0, 1.0, 0.0);
uniform float instability : hint_range(0.0, 1.0) = 1.0;

varying flat vec2 size_m;
varying flat vec2 flow_axis;
varying flat float core_scale;
varying float surge;
varying vec3 ray;
varying vec3 core_offset;

// Offset the two beats so the jet alternates between short spits and longer flares.
float pressure(float t) {
	return 0.64 * sin(23.0 * t + 1.3 * sin(9.0 * t)) + 0.36 * sin(47.0 * t + 0.7);
}

void vertex() {
	// The unit cylinder runs along local +Y. Keep the authored dimensions in metres.
	float along = VERTEX.y + 0.5;
	vec3 mount = MODELVIEW_MATRIX[3].xyz;
	mat3 frame = mat3(normalize(MODELVIEW_MATRIX[0].xyz),
			normalize(MODELVIEW_MATRIX[1].xyz), normalize(MODELVIEW_MATRIX[2].xyz));
	vec3 eye = -mount * frame;
	float lateral = length(eye.xz);
	float distance_m = length(eye);
	float facing = lateral / max(distance_m, 0.001);
	// Looking down the jet stacks the hot gas along the line of sight.
	// Broaden that core inside the sleeve without enlarging the nozzle.
	core_scale = mix(0.65, 1.0, smoothstep(0.02, 0.29, facing));
	float t = drive.w;
	// Let ignition lead, then vary the reach as each pressure wave arrives at the tip.
	float burn = instability * drive.x * (1.0 - drive.y);
	float flutter = 0.033 * (sin(t * 22.0) + 0.46 * sin(t * 37.0));
	float reach = 2.95 * (0.17 + 0.83 * drive.x)
			* (1.0 + mix(flutter, 0.175 * pressure(t - SURGE_TRAVEL_SEC), burn) + 0.20 * drive.y);
	float width = 0.29 * (0.57 + 0.43 * drive.x + 0.15 * drive.y);
	// Keep the near camera outside the envelope even at the closest chase zoom.
	float chase = (1.0 - smoothstep(0.13, 0.32, facing)) * step(0.0, eye.y);
	reach = mix(reach, min(reach, max(0.1, distance_m - 1.1)), chase);
	size_m = vec2(width, reach);

	// Pin the first of the cylinder's 14 segments inside the housing.
	// Even a short boost must clear the lip before it can flare or bend.
	float lip = min(NOZZLE_DEPTH / reach, 1.0);
	float segment = along * 14.0;
	along = min(segment, 1.0) * lip + max(segment - 1.0, 0.0) * (1.0 - lip) / 13.0;
	float expansion = smoothstep(NOZZLE_DEPTH, 0.30, along * reach);
	surge = burn * pressure(t - SURGE_TRAVEL_SEC * along) * expansion;
	float throat = max(0.0, 1.0 - along / 0.22);
	float span = mix(width * 1.1, 0.112, throat * throat) * (1.0 - 0.73 * along * along);
	vec2 rim = VERTEX.xz * mix(0.076, span, expansion);
	vec2 bend = vec2(sin(14.0 * along - t * 19.0),
			sin(9.0 * along - t * 13.0) + 0.48 * sin(22.0 * along - t * 25.0));
	vec2 offset = rim * (1.0 + 0.14 * surge);
	offset += bend * width * along * along * (0.095 + 0.15 * burn) * (1.0 - chase) * expansion;
	VERTEX = mount + frame * vec3(offset.x, along * reach, offset.y);

	// Use a fixed texture direction straight down the nozzle, where the
	// projected axis has no direction. This never controls opacity.
	flow_axis = mix(vec2(1.0, 0.0), vec2(eye.z, -eye.x) / max(lateral, 0.0001),
			smoothstep(0.015, 0.11, facing));
	vec3 p = vec3(rim.x / width, along * AXIAL_SCALE, rim.y / width);
	ray = p - eye * vec3(1.0 / width, AXIAL_SCALE / reach, 1.0 / width);
	core_offset = p - vec3(0.0, CORE_AT * AXIAL_SCALE, 0.0);
}

void fragment() {
	// Sample once at the ray's closest approach to the elongated hot core.
	// This gives the tapered profile from the side and a round jet from behind.
	vec3 point = core_offset - ray * (dot(core_offset, ray) / max(dot(ray, ray), 0.00001));
	float along = point.y / AXIAL_SCALE + CORE_AT;
	float span = mix(0.105 / size_m.x, 1.0, smoothstep(0.0, CORE_AT, along));
	span *= max(0.33, 1.0 - 0.66 * along * along);
	span = mix(0.070 / size_m.x, span, smoothstep(NOZZLE_DEPTH, 0.30, along * size_m.y));
	vec2 section = point.xz / span;
	vec2 cell = vfx_offset(vec2(dot(section, flow_axis), along), size_m, FLAME_TEXELS_PER_M);
	vec2 fine = vfx_offset(vec2(length(section), along), size_m, FLAME_TEXELS_PER_M * 2.0);
	float t = drive.w;
	vec2 flow = vec2(cell.x * 0.54, cell.y * 1.25 - t * 1.68);
	float noise = texture(turbulence, flow).r - 0.5;
	float grit = texture(turbulence, flow * vec2(2.1, 1.6) - vec2(0.37, t * 0.8)).r - 0.5;
	float s = clamp(cell.y, 0.0, 1.0);
	float shear = instability * drive.x * smoothstep(0.14, 0.54, s);
	float distortion = (noise + 0.55 * grit) * (0.045 + 0.65 * s + 0.29 * shear);
	float breakup = s + distortion * 0.66 - 0.08 * s * surge;
	float radius = fine.x * 2.0;
	// Keep the boost's blue sleeve translucent over the amber core.
	float root = 1.0 - smoothstep(0.11, 0.49, breakup);
	float edge = radius + distortion;
	float sleeve = (1.0 - smoothstep(0.61, 0.98, edge)) * (1.0 - smoothstep(0.15, 0.60, breakup));
	float rim = 1.0 - smoothstep(0.015, 0.22, abs(edge - 0.745));
	float collar = (1.0 - smoothstep(0.014, 0.085, abs(s - 0.161))) * root;
	vec3 blue = vec3(0.095, 0.395, 0.98) * (sleeve * (0.095 + 0.10 * root) + rim * (0.52 + 0.55 * collar) * root);

	// Pinch the core between shock diamonds. Let the last one break up in the tail.
	float phase = (s - CORE_AT) * 5.25 + 0.055 * noise - (0.09 + 0.25 * s) * surge;
	float pinch = 1.0 - abs(fract(phase + 0.5) * 2.0 - 1.0);
	float compression = (1.0 - smoothstep(0.24, 0.74, s)) * smoothstep(0.012, 0.12, s);
	float core_r = radius * core_scale + distortion * 0.53 + 0.38 * s;
	float hot = (1.0 - smoothstep(0.04, 0.43, core_r + 0.23 * pinch * compression))
			* (1.0 - smoothstep(0.31, 0.77, breakup));
	float diamond = (1.0 - smoothstep(0.05, 0.48, core_r * 1.12 + pinch * 0.61)) * compression;
	float flare = smoothstep(-0.25, 0.85, surge);
	float cone = (1.0 - smoothstep(0.09, 0.61, edge * core_scale + 0.23 * s - 0.13 * shear * flare))
			* (1.0 - smoothstep(0.31, 0.98, breakup));
	// Thin strands of hot gas peel off the core and travel with the existing noise.
	float strand = shear * (1.0 - smoothstep(0.04, 0.21, abs(radius - 0.46 - 0.42 * noise)));
	strand *= smoothstep(0.02, 0.34, noise + 0.75 * grit) * (0.18 + 0.69 * flare);

	// Sample opposite sides of the authored flipbook to retain its original pulses.
	float dist = max(0.09, size_m.y * (s * 0.785 + distortion * 0.075) + 0.07);
	vec2 uv = vec2(0.3 + cell.x * 0.44, 0.005 - 0.1875 * dist);
	float density = (texture(boost_frame, uv).a + texture(boost_frame, uv + vec2(0.5, 0.0)).a) * 0.5;
	float flow_gain = min(1.15, 0.67 + 0.60 * density) * (1.0 - smoothstep(0.59, 0.96, breakup));
	vec3 warm = vec3(0.94, 0.15, 0.013) * cone * (0.90 + 0.68 * noise)
			+ vec3(1.87, 0.53, 0.04) * hot + vec3(4.10, 2.05, 0.81) * diamond * (1.0 + 0.32 * surge)
			+ vec3(1.70, 0.38, 0.025) * strand;
	ALBEDO = blue * (1.53 + 0.82 * drive.y) + warm * flow_gain * (1.42 + 0.83 * drive.y);
	ALPHA = drive.z * smoothstep(-0.02, 0.0, along) * smoothstep(0.35, 1.15, -VERTEX.z);
}
