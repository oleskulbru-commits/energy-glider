shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, skip_vertex_transform;
#include "res://shaders/vfx_pixels.gdshaderinc"

const float FLAME_TEXELS_PER_M = VFX_FINE_TEXELS_PER_M * 1.25;
const float CORE_AT = 0.18;
const float AXIAL_SCALE = 0.65;

uniform sampler2D turbulence : filter_nearest, repeat_enable;
uniform sampler2D boost_frame : filter_nearest, repeat_enable;
// Extension, ignition pulse, presentation and elapsed seconds.
uniform vec4 drive = vec4(1.0, 0.0, 1.0, 0.0);

varying flat vec2 size_m;
varying flat vec2 flow_axis;
varying vec3 ray;
varying vec3 core_offset;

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
	float t = drive.w;
	float flutter = sin(t * 22.0) + 0.46 * sin(t * 37.0);
	float reach = 3.02 * (0.23 + 0.77 * drive.x) * (1.0 + 0.026 * flutter + 0.10 * drive.y);
	float width = 0.46 * (0.68 + 0.32 * drive.x + 0.10 * drive.y);
	// Keep the near camera outside the envelope even at the closest chase zoom.
	float chase = (1.0 - smoothstep(0.13, 0.32, facing)) * step(0.0, eye.y);
	reach = mix(reach, min(reach, max(0.1, distance_m - 1.1)), chase);
	size_m = vec2(width, reach);

	float throat = max(0.0, 1.0 - along / 0.22);
	float span = mix(width * 1.1, 0.112, throat * throat) * (1.0 - 0.73 * along * along);
	vec2 rim = VERTEX.xz * span;
	vec2 bend = vec2(sin(14.0 * along - t * 19.0),
			sin(9.0 * along - t * 13.0) + 0.48 * sin(22.0 * along - t * 25.0));
	vec2 offset = rim + bend * width * along * along * 0.105 * (1.0 - chase);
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
	vec2 section = point.xz / span;
	vec2 cell = vfx_offset(vec2(dot(section, flow_axis), along), size_m, FLAME_TEXELS_PER_M);
	vec2 fine = vfx_offset(vec2(length(section), along), size_m, FLAME_TEXELS_PER_M * 2.0);
	float t = drive.w;
	vec2 flow = vec2(cell.x * 0.54, cell.y * 1.25 - t * 1.68);
	float noise = texture(turbulence, flow).r - 0.5;
	float grit = texture(turbulence, flow * vec2(2.1, 1.6) - vec2(0.37, t * 0.8)).r - 0.5;
	float s = clamp(cell.y, 0.0, 1.0);
	float distortion = (noise + 0.55 * grit) * (0.075 + 0.65 * s);
	float breakup = s + distortion * 0.66;
	float radius = fine.x * 2.0;
	float edge = radius + distortion + 0.21 * s;
	float veil = (1.0 - smoothstep(0.20, 1.0, edge)) * (1.0 - smoothstep(0.32, 0.98, breakup));

	// Bright compression diamonds inside the softer envelope.
	float hot = 1.0 - smoothstep(0.06, 0.62, radius + 0.42 * fine.y + 0.26 * distortion);
	hot *= 1.0 - smoothstep(0.13, 0.76, breakup);
	float band = abs(fract(fine.y * 4.15 + 0.23 + noise * 0.035) * 2.0 - 1.0);
	float contour = abs(radius - 0.50 * band);
	float diamond = (1.0 - smoothstep(0.02, 0.19, contour)) * (1.0 - smoothstep(0.36, 0.80, breakup));
	hot = max(hot * (1.0 - band * 0.84), diamond * (1.0 - 0.56 * band));

	// Sample opposite sides of the authored flipbook to retain its original pulses.
	float dist = max(0.09, size_m.y * (s * 0.785 + distortion * 0.075) + 0.07);
	vec2 uv = vec2(0.3 + cell.x * 0.44, 0.005 - 0.1875 * dist);
	float density = (texture(boost_frame, uv).a + texture(boost_frame, uv + vec2(0.5, 0.0)).a) * 0.5;
	float coverage = (veil * (0.54 + 0.225 * veil * veil) + hot * 0.40) * pow(density, 0.88)
		+ hot * 0.346 * sqrt(density);
	ALBEDO = vec3(2.49, 1.015, 0.977) * mix(vec3(1.08, 0.89, 0.87), vec3(1.0), smoothstep(0.0, 0.13, s));
	ALPHA = coverage * drive.z * smoothstep(-0.02, 0.0, along) * smoothstep(0.35, 1.15, -VERTEX.z);
}
